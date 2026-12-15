use super::{number, Result};
use std::env;
#[cfg(any(windows, test))]
mod pcm;
#[cfg(windows)]
use std::{fs, path::{Path, PathBuf}, process::{Command, Stdio}, time::{Duration, Instant, SystemTime, UNIX_EPOCH}};

const HELP: &str = "replay <clip directory> <native|height> <fps> <Mbps> <seconds:15-1200> [hotkey] [monitor index]";
const SEGMENT: u32 = 2;

#[derive(Clone, Copy, Debug, PartialEq)]
struct Hotkey { modifiers: u32, key: u32 }
fn hotkey(value: &str) -> Result<Hotkey> {
    let mut modifiers = 0;
    let mut key = None;
    for part in value.split('+').map(|s| s.trim().to_ascii_uppercase()) {
        let bit = match part.as_str() { "ALT" => 1, "CTRL" | "CONTROL" => 2, "SHIFT" => 4, "WIN" => 8, _ => 0 };
        if bit != 0 {
            if modifiers & bit != 0 { return Err("Duplicate hotkey modifier".into()); }
            modifiers |= bit;
        } else {
            let code = if part.len() == 1 && part.as_bytes()[0].is_ascii_alphanumeric() {
                Some(u32::from(part.as_bytes()[0]))
            } else if let Some(n) = part.strip_prefix('F').and_then(|v| v.parse::<u32>().ok()) {
                (1..=11).contains(&n).then_some(0x6f + n)
            } else { None };
            if key.is_some() || code.is_none() { return Err("Use F1-F11 alone, or a letter/digit/function key with modifiers".into()); }
            key = code;
        }
    }
    if modifiers == 0 && !key.is_some_and(|k| (0x70..=0x7a).contains(&k)) { return Err("Letters and digits need a modifier; F1-F11 may be used alone".into()); }
    Ok(Hotkey { modifiers, key: key.ok_or("Missing hotkey key")? })
}

fn replay_bindings(primary: Hotkey, seconds: u32, extra: &str) -> Result<Vec<(Hotkey,u32)>> {
    let mut bindings=vec![(primary,seconds)];
    for entry in extra.split(';').map(str::trim).filter(|s|!s.is_empty()) {
        if bindings.len() >= 5 { return Err("At most four additional replay shortcuts".into()); }
        let (key, duration)=entry.split_once('=').ok_or("Use key=seconds, separated by semicolons")?;
        let key=hotkey(key)?;
        if bindings.iter().any(|(k,_)|*k==key) || key==(Hotkey{modifiers:6,key:0x7a}) {
            return Err("Duplicate or reserved replay shortcut".into());
        }
        bindings.push((key,number(duration.trim(),15,1200)?));
    }
    Ok(bindings)
}

#[derive(Clone, Debug)]
struct Segment { index: u64, start: f64, end: f64 }
fn parse_row(row: &str) -> Option<Segment> {
    let mut fields = row.split(',');
    let index = fields.next()?.strip_prefix("part-")?.strip_suffix(".mp4")?.parse().ok()?;
    let start: f64 = fields.next()?.parse().ok()?;
    let end: f64 = fields.next()?.parse().ok()?;
    if fields.next().is_some() || !start.is_finite() || !end.is_finite() || start < 0.0 || end <= start { return None; }
    Some(Segment { index, start, end })
}
fn segment_name(index: u64) -> String { format!("part-{index:09}.mp4") }
// A partial final line means the engine stopped mid-append. Never trust
// journal paths, only use durations for matching, complete files on disk.
fn recovery_durations(journal: &str) -> std::collections::HashMap<u64, (u64, f64)> {
    let mut entries = std::collections::HashMap::new();
    for line in journal.split_inclusive('\n').filter_map(|row| row.strip_suffix('\n')) {
        let mut fields = line.split(',');
        let Some(index) = fields.next().and_then(|v| v.parse::<u64>().ok()) else { continue };
        let Some(bytes) = fields.next().and_then(|v| v.parse::<u64>().ok()) else { continue };
        let Some(seconds) = fields.next().and_then(|v| v.parse::<f64>().ok()) else { continue };
        if fields.next().is_none() && bytes > 0 && seconds > 0.0 && seconds <= 10.0 {
            entries.insert(index, (bytes, seconds));
        }
    }
    entries
}

// Pick a keyframe-aligned start at or just after the desired start. Waiting
// until start + duration is closed lets stream-copy end exactly at the
// requested duration without dropping the hotkey moment or re-encoding.
fn exact_clip_plan(segments:&[Segment], press:f64, before:u32, post:u32)->Option<(u64,f64,u32)> {
    let first=segments.first()?;
    let cutoff=press-f64::from(before);
    let start=segments.iter().find(|s|s.start>=cutoff).unwrap_or(first);
    let available=(press-first.start).ceil().max(1.0) as u32;
    let target=before.min(available)+post;
    Some((start.index,start.start,target))
}
// FFmpeg maintains an ordered sliding list. Ignore a torn final line and
// stop parsing at the first part we've already seen, even on a 20 min ring.
fn newly_closed(csv: &str, last_seen: Option<u64>) -> Vec<Segment> {
    let Some((complete, _)) = csv.rsplit_once('\n') else { return Vec::new() };
    let mut fresh: Vec<_> = complete.lines().rev()
        .filter_map(|line| parse_row(line.trim()))
        .take_while(|part| last_seen.map_or(true, |last| part.index > last))
        .collect();
    fresh.reverse();
    fresh
}

#[cfg(test)]
fn select_window(segments: &[Segment], seconds: u32) -> &[Segment] {
    let Some(last) = segments.last() else { return segments; };
    let cutoff = last.end - f64::from(seconds);
    let start = segments.iter().position(|s| s.end > cutoff).unwrap_or(segments.len()-1);
    &segments[start..]
}

// Timestamp gaps over 100 ms indicate a separate run (e.g. WASAPI silence).
// Within each run, sample counts determine spacing; anchor to the final callback.
fn packet_starts(packets: &[(i64, usize)], rate: u32) -> Vec<i64> {
    let mut starts = vec![0; packets.len()];
    let mut begin = 0;
    while begin < packets.len() {
        let mut end = begin+1;
        while end < packets.len() {
            let gap = packets[end].0 - packets[end-1].0 - packets[end].1 as i64;
            if gap > i64::from(rate)/10 { break; }
            end += 1;
        }
        let mut cursor = packets[end-1].0;
        for i in (begin..end).rev() {
            cursor -= packets[i].1 as i64;
            starts[i] = cursor;
        }
        begin = end;
    }
    starts
}

#[cfg(any(windows, test))]
fn pcm_peak(pcm: &[u8]) -> f32 {
    pcm.chunks_exact(4).map(|b| f32::from_le_bytes([b[0], b[1], b[2], b[3]]).abs())
        .filter(|v| v.is_finite()).fold(0.0f32, f32::max)
}

#[test]
fn peak_detects_quiet_and_brief_audio() {
    let mut pcm = vec![0u8; 1024];
    assert_eq!(pcm_peak(&pcm), 0.0);
    pcm[12..16].copy_from_slice(&(-0.00001f32).to_le_bytes());
    assert_eq!(pcm_peak(&pcm), 0.00001);
}

pub fn command(args: &[String]) -> Result<()> {
    if !cfg!(windows) { return Err("Replay requires Windows.".into()); }
    if !(5..=7).contains(&args.len()) { return Err(HELP.into()); }
    let height = if args[1] == "native" { None } else { Some(number(&args[1], 360, 2160)?) };
    let fps = number(&args[2], 30, 120)?;
    let mbps = number(&args[3], 1, 100)?;
    let seconds = number(&args[4], 15, 1200)?;
    let key = hotkey(args.get(5).map(String::as_str).unwrap_or("Ctrl+Shift+F10"))?;
    if key == (Hotkey { modifiers: 6, key: 0x7a }) { return Err("Ctrl+Shift+F11 is reserved for stopping replay".into()); }
    let bindings=replay_bindings(key,seconds,&env::var("GOOPCLIP_EXTRA_HOTKEYS").unwrap_or_default())?;
    let post=number(&env::var("GOOPCLIP_POST_ROLL").unwrap_or_else(|_|"0".into()),0,30)?;
    let manual_key=env::var("GOOPCLIP_RECORD_HOTKEY").ok().filter(|s|!s.trim().is_empty()).map(|s|hotkey(&s)).transpose()?;
    if manual_key.is_some_and(|k|k==(Hotkey{modifiers:6,key:0x7a}) || bindings.iter().any(|(b,_)|*b==k)){return Err("Recording shortcut conflicts with a replay shortcut".into());}
    let buffer=bindings.iter().map(|(_,s)|*s).max().unwrap_or(seconds)+post+4;
    let monitor = args.get(6).map(|v| number(v,0,31)).transpose()?.unwrap_or(0);
    let cap = match env::var("GOOPCLIP_CAPTURE_FPS") { Ok(v) => number(&v,fps,240)?, Err(_) => (fps*2).min(240) };
    let source = match env::var("GOOPCLIP_GAME_HWND") {
        Ok(value) if !value.is_empty() => {
            let hwnd = value.parse::<u64>().map_err(|_| "Invalid game window handle")?;
            if hwnd == 0 { return Err("Invalid game window handle".into()); }
            format!("hwnd={hwnd}:monitor_idx=window")
        }
        _ => format!("monitor_idx={monitor}"),
    };
    let mut graph = format!("gfxcapture={source}:max_framerate={cap},fps={fps}");
    if let Some(h) = height { graph.push_str(&format!(",hwdownload,format=bgra,scale=-2:{h},format=yuv420p")); }
    else if super::encoder()? != "h264_nvenc" { graph.push_str(",hwdownload,format=bgra,format=nv12"); }
    #[cfg(windows)]
    { windows::capture(Path::new(&args[0]), graph, fps, mbps, buffer, bindings, post, manual_key) }
    #[cfg(not(windows))]
    { let _ = (graph, mbps, buffer, bindings, post, manual_key); Err("Replay requires Windows.".into()) }
}

// WASAPI includes descendants. Capture the outermost active session only,
// but keep unrelated processes (including same-named instances) separate.
#[cfg(any(windows, test))]
const MAX_APP_TRACKS: usize = 16;
#[cfg(any(windows, test))]
fn choose_auto_apps(mut sessions: Vec<(u32, String, bool)>, current: &[u32], parents: &std::collections::BTreeMap<u32,u32>) -> (Vec<(u32, String)>, Vec<String>) {
    let active: std::collections::BTreeSet<_> = sessions.iter().map(|s| s.0).collect();
    let mut roots = std::collections::BTreeMap::new();
    for (pid, name, audible) in sessions.drain(..) {
        let mut root = pid;
        let mut cursor = pid;
        for _ in 0..64 {
            let Some(&next) = parents.get(&cursor) else { break };
            if next == 0 || next == pid || next == cursor { break; }
            if active.contains(&next) { root = next; }
            cursor = next;
        }
        let item = roots.entry(root).or_insert((root, String::new(), false));
        if pid == root { item.1 = name; }
        item.2 |= audible;
    }
    sessions.extend(roots.into_values());
    sessions.sort_by_key(|(pid, _, audible)| (!*audible, !current.contains(pid), *pid));
    let mut wanted = Vec::new();
    let mut waiting = Vec::new();
    for (pid, name, _) in sessions {
        if wanted.len() < MAX_APP_TRACKS { wanted.push((pid, name)); } else { waiting.push(name); }
    }
    (wanted, waiting)
}

pub fn recover_command(args:&[String])->Result<()>{
    if args.len()!=2{return Err("recover-recording <retained recording directory> <clip directory>".into());}
    #[cfg(windows)]
    {windows::recover(Path::new(&args[0]),Path::new(&args[1]))}
    #[cfg(not(windows))]
    {Err("Recording recovery requires Windows.".into())}
}

#[cfg(windows)]
mod windows {
    use super::*;
    use cpal::traits::{DeviceTrait, HostTrait, StreamTrait};
    use super::pcm::{Chunk, Ring, Snapshot};
    use std::{io::Write, sync::{Arc, Mutex, atomic::{AtomicBool, Ordering}}, thread};

    // OS hotkeys plus a low-frequency fallback that checks only configured chords.
    #[repr(C)]
    struct Msg { hwnd: isize, message: u32, wparam: usize, lparam: isize, time: u32, x: i32, y: i32, private: u32 }
    #[link(name="user32")]
    extern "system" {
        fn RegisterHotKey(hwnd: isize, id: i32, modifiers: u32, vk: u32) -> i32;
        fn UnregisterHotKey(hwnd: isize, id: i32) -> i32;
        fn PeekMessageW(msg: *mut Msg, hwnd: isize, min: u32, max: u32, remove: u32) -> i32;
        fn GetAsyncKeyState(vk: i32) -> i16;
    }
    struct Registration(i32);
    impl Registration {
        fn new(id: i32, key: Hotkey) -> Result<Self> {
            if unsafe { RegisterHotKey(0,id,key.modifiers | 0x4000,key.key) } == 0 {
                return Err(format!("Cannot register global hotkey: {}", std::io::Error::last_os_error()));
            }
            Ok(Self(id))
        }
    }
    impl Drop for Registration { fn drop(&mut self) { unsafe { UnregisterHotKey(0,self.0); } } }
    fn next_key() -> Option<usize> {
        let mut msg: Msg = unsafe { std::mem::zeroed() };
        if unsafe { PeekMessageW(&mut msg,0,0x312,0x312,1) } != 0 { Some(msg.wparam) } else { None }
    }

    fn down(vk: u32) -> bool { unsafe { GetAsyncKeyState(vk as i32) < 0 } }
    fn chord_down(key: Hotkey) -> bool {
        down(key.key) && [
            (1, down(0x12)), (2, down(0x11)), (4, down(0x10)),
            (8, down(0x5b) || down(0x5c)),
        ].iter().all(|(mask, pressed)| (*pressed) == (key.modifiers & *mask != 0))
    }
    struct Chord { key: Hotkey, held: bool, last: Option<Instant> }
    impl Chord {
        fn new(key: Hotkey) -> Self { Self { key, held: chord_down(key), last: None } }
        fn trigger(&mut self, message: bool) -> bool {
            let pressed = chord_down(self.key);
            let edge = pressed && !self.held;
            self.held = pressed;
            if (message || edge) && self.last.map(|t| t.elapsed() >= Duration::from_millis(350)).unwrap_or(true) {
                self.last = Some(Instant::now());
                true
            } else { false }
        }
    }
    static STOP_REQUESTED: AtomicBool = AtomicBool::new(false);
    #[link(name="kernel32")]
    extern "system" { fn SetConsoleCtrlHandler(handler: Option<extern "system" fn(u32) -> i32>, add: i32) -> i32; }
    extern "system" fn console_handler(event: u32) -> i32 {
        if event <= 1 { STOP_REQUESTED.store(true, Ordering::Relaxed); 1 } else { 0 }
    }
    struct ConsoleHandler;
    impl ConsoleHandler {
        fn install() -> Result<Self> {
            STOP_REQUESTED.store(false, Ordering::Relaxed);
            if unsafe { SetConsoleCtrlHandler(Some(console_handler),1) } == 0 {
                return Err(format!("Cannot install stop handler: {}",std::io::Error::last_os_error()));
            }
            Ok(Self)
        }
    }
    impl Drop for ConsoleHandler { fn drop(&mut self) { unsafe { SetConsoleCtrlHandler(Some(console_handler),0); } } }
    struct Audio {
        label: String,
        _stream: Option<cpal::Stream>,
        _process: Option<ProcessCapture>,
        ring: Arc<Mutex<Ring>>,
        failed: Arc<AtomicBool>,
        encoding: &'static str,
        rate: u32,
        channels: u16,
        frame_bytes: usize,
    }
    struct ProcessCapture { stop: Arc<AtomicBool>, thread: Option<thread::JoinHandle<()>> }
    impl Drop for ProcessCapture {
        fn drop(&mut self) {
            self.stop.store(true, Ordering::Relaxed);
            if let Some(worker) = self.thread.take() { let _ = worker.join(); }
        }
    }
    impl Audio {
        fn open(device: cpal::Device, supported: cpal::SupportedStreamConfig, seconds: u32) -> Result<Self> {
            let format = supported.sample_format();
            let (encoding, sample_bytes) = match format {
                cpal::SampleFormat::F32 => ("f32le",4),
                cpal::SampleFormat::I16 => ("s16le",2),
                cpal::SampleFormat::I32 => ("s32le",4),
                _ => return Err(format!("Unsupported replay audio format: {format:?}")),
            };
            let cfg = supported.config();
            let rate = cfg.sample_rate.0;
            let channels = cfg.channels;
            let frame_bytes = usize::from(channels)*sample_bytes;
            let max = rate as usize * frame_bytes * (seconds as usize + 8);
            let ring = Arc::new(Mutex::new(Ring::default()));
            let failed = Arc::new(AtomicBool::new(false));
            let r = ring.clone();
            let error = failed.clone();
            let callback_error = failed.clone();
            let stream = device.build_input_stream_raw(&cfg, format, move |data, _| {
                let end = Instant::now();
                let bytes = data.bytes();
                if bytes.len() > max { callback_error.store(true,Ordering::Relaxed); return; }
                let chunk = Chunk::new(end, bytes);
                if let Ok(mut ring) = r.lock() {
                    ring.push(chunk, max, Duration::from_secs(u64::from(seconds) + 8));
                } else { callback_error.store(true,Ordering::Relaxed); }
            }, move |e| { eprintln!("Replay audio: {e}"); error.store(true,Ordering::Relaxed); }, None).map_err(|e| e.to_string())?;
            stream.play().map_err(|e| e.to_string())?;
            println!("Replay audio: {}", device.name().unwrap_or_default());
            Ok(Self { label: device.name().unwrap_or_default(), _stream: Some(stream), _process: None, ring, failed, encoding, rate, channels, frame_bytes })
        }
        // Experimental Windows application loopback. False excludes the target process tree.
        fn process_audio(pid: u32, include: bool, label: String, seconds: u32) -> Result<Self> {
            let ring = Arc::new(Mutex::new(Ring::default()));
            let failed = Arc::new(AtomicBool::new(false));
            let stop = Arc::new(AtomicBool::new(false));
            let (r, f, quit) = (ring.clone(), failed.clone(), stop.clone());
            let (tx, rx) = std::sync::mpsc::sync_channel::<Result<()>>(1);
            let max = 48000usize * 8 * (seconds as usize + 8);
            let worker = thread::spawn(move || {
                let run = || -> Result<()> {
                    use wasapi::{AudioClient, Direction, SampleType, StreamMode, WaveFormat};
                    wasapi::initialize_mta().ok().map_err(|e| e.to_string())?;
                    let format = WaveFormat::new(32,32,SampleType::Float,48000,2,None);
                    let mut client = AudioClient::new_application_loopback_client(pid,include).map_err(|e| e.to_string())?;
                    client.initialize_client(&format,Direction::Capture,StreamMode::EventsShared {autoconvert:true,buffer_duration_hns:0},None).map_err(|e| e.to_string())?;
                    let event = client.set_get_eventhandle().map_err(|e| e.to_string())?;
                    let capture = client.get_audiocaptureclient().map_err(|e| e.to_string())?;
                    client.start_stream().map_err(|e| e.to_string())?;
                    let _ = tx.send(Ok(()));
                    let mut bytes = Vec::new();
                    while !quit.load(Ordering::Relaxed) {
                        let _ = event.wait_for_event(100);
                        loop {
                            let frames = capture.get_next_packet_size().map_err(|e| e.to_string())?.unwrap_or(0);
                            if frames == 0 { break; }
                            bytes.clear();
                            bytes.resize(frames as usize * 8, 0);
                            let (actual,_) = capture.read_from_device(&mut bytes).map_err(|e| e.to_string())?;
                            bytes.truncate(actual as usize*8);
                            if bytes.is_empty() { break; }
                            let chunk = Chunk::new(Instant::now(), &bytes);
                            let mut ring = r.lock().map_err(|_| "Application audio ring poisoned")?;
                            ring.push(chunk, max, Duration::from_secs(u64::from(seconds) + 8));
                        }
                    }
                    let _ = client.stop_stream();
                    Ok(())
                };
                if let Err(e)=run(){ f.store(true,Ordering::Relaxed);eprintln!("Application audio: {e}");let _=tx.try_send(Err(e)); }
            });
            match rx.recv_timeout(Duration::from_secs(10)) {
                Ok(Ok(())) => Ok(Self {label,_stream:None,_process:Some(ProcessCapture{stop,thread:Some(worker)}),ring,failed,encoding:"f32le",rate:48000,channels:2,frame_bytes:8}),
                Ok(Err(e)) => { let _=worker.join(); Err(e) },
                Err(_) => { stop.store(true,Ordering::Relaxed); Err("Application audio startup timed out".into()) }
            }
        }
        fn snapshot(&self, end: Instant, length: f64) -> Result<Snapshot> {
            if self.failed.load(Ordering::Relaxed) { return Err("Replay audio stream failed".into()); }
            let start = end.checked_sub(Duration::from_secs_f64(length)).ok_or("Invalid audio window")?;
            let frames = (length*f64::from(self.rate)).round() as usize;
            let ring = self.ring.lock().map_err(|_| "Replay audio ring poisoned")?;
            let earliest = start.checked_sub(Duration::from_secs(2)).unwrap_or(start);
            let chunks = ring.chunks.iter().filter(|c| c.end >= earliest && c.end <= end + Duration::from_secs(1)).cloned().collect();
            Ok(Snapshot { automatic:false, label:self.label.clone(), encoding: self.encoding, rate: self.rate, channels: self.channels, frame_bytes: self.frame_bytes, start, frames, chunks })
        }
    }
    fn open_audio(seconds: u32) -> Result<Vec<Audio>> {
        let host = cpal::default_host();
        let device = match env::var("GOOPCLIP_OUTPUT_DEVICE") {
            Ok(name) if !name.is_empty() => host.output_devices().map_err(|e| e.to_string())?
                .find(|d| d.name().ok().as_deref()==Some(name.as_str())).ok_or_else(||format!("Playback device unavailable: {name}"))?,
            _ => host.default_output_device().ok_or("No default playback device")?,
        };
        let cfg = device.default_output_config().map_err(|e| e.to_string())?;
        let mut audio = if env::var_os("GOOPCLIP_AUTO_AUDIO").is_some() { Vec::new() } else if let Ok(target) = env::var("GOOPCLIP_SPLIT_APP") {
            let (pid,label)=target.split_once(':').ok_or("Invalid split target")?;
            let pid=number(pid,1,u32::MAX)?;
            vec![Audio::process_audio(pid,false,"Other system audio".into(),seconds)?,Audio::process_audio(pid,true,label.into(),seconds)?]
        } else if let Ok(targets) = env::var("GOOPCLIP_AUDIO_TRACKS") {
            let mut streams = Vec::new();
            for target in targets.split(';') {
                let (pid,label) = target.split_once(':').ok_or("Invalid application audio target")?;
                streams.push(Audio::process_audio(number(pid,1,u32::MAX)?,true,label.into(),seconds)?);
            }
            if streams.is_empty() || streams.len()>MAX_APP_TRACKS { return Err("Choose 1-16 applications".into()); }
            streams
        } else if let Ok(pid) = env::var("GOOPCLIP_EXCLUDE_PID") {
            let pid = number(&pid,1,u32::MAX)?;
            println!("Experimental application audio: excluding process tree {pid}");
            vec![Audio::process_audio(pid,false,"System (excluded app)".into(),seconds)?]
        } else { let mut a=Audio::open(device,cfg,seconds)?;a.label="System audio".into();vec![a] };
        if let Ok(name) = env::var("GOOPCLIP_MIC") {
            let device = if name == "default" { host.default_input_device() } else {
                host.input_devices().map_err(|e| e.to_string())?.find(|d| d.name().ok().as_deref() == Some(name.as_str()))
            }.ok_or_else(|| format!("Microphone not found: {name}"))?;
            let cfg = device.default_input_config().map_err(|e| e.to_string())?;
            let mut mic=Audio::open(device,cfg,seconds)?;mic.label="Microphone".into();audio.push(mic);
        }
        Ok(audio)
    }
    #[derive(Clone)]
    struct AutoStem { pid:u32, label:String, ring:Arc<Mutex<Ring>> }
    struct AutoAudio { stop:Arc<AtomicBool>, stems:Arc<Mutex<Vec<AutoStem>>>, worker:Option<thread::JoinHandle<()>> }
    fn process_name(pid:u32)->Option<String>{
        #[link(name="kernel32")]
        extern "system" {
            fn OpenProcess(access:u32,inherit:i32,pid:u32)->isize;
            fn CloseHandle(handle:isize)->i32;
            fn QueryFullProcessImageNameW(handle:isize,flags:u32,name:*mut u16,len:*mut u32)->i32;
        }
        let mut buf=[0u16;1024];let mut len=buf.len() as u32;
        unsafe{
            let h=OpenProcess(0x1000,0,pid);if h==0{return None}
            let ok=QueryFullProcessImageNameW(h,0,buf.as_mut_ptr(),&mut len);CloseHandle(h);
            if ok==0{return None}
        }
        let path=String::from_utf16_lossy(&buf[..len as usize]);
        Path::new(&path).file_name()?.to_str().map(str::to_owned)
    }
    fn audio_parents() -> std::collections::BTreeMap<u32,u32> {
        #[repr(C)]
        struct Entry {
            size:u32, usage:u32, pid:u32, heap:usize, module:u32, threads:u32,
            parent:u32, priority:i32, flags:u32, name:[u16;260],
        }
        #[link(name="kernel32")]
        extern "system" {
            fn CreateToolhelp32Snapshot(flags:u32,pid:u32)->isize;
            fn Process32FirstW(h:isize,e:*mut Entry)->i32;
            fn Process32NextW(h:isize,e:*mut Entry)->i32;
            fn CloseHandle(h:isize)->i32;
        }
        let mut parents=std::collections::BTreeMap::new();
        unsafe {
            let h=CreateToolhelp32Snapshot(2,0);
            if h == -1 { return parents; }
            let mut e:Entry=std::mem::zeroed();
            e.size=std::mem::size_of::<Entry>() as u32;
            let mut ok=Process32FirstW(h,&mut e);
            while ok!=0 {
                parents.insert(e.pid,e.parent);
                ok=Process32NextW(h,&mut e);
            }
            CloseHandle(h);
        }
        parents
    }
    fn auto_sessions() -> Result<Vec<(u32, String, bool)>> {
        use wasapi::{DeviceEnumerator, Direction, SessionState};
        let enumerator = DeviceEnumerator::new().map_err(|e| e.to_string())?;
        let devices = enumerator.get_device_collection(Direction::Render).map_err(|e| e.to_string())?;
        let mut found = Vec::new();
        for device in &devices {
            let Ok(device) = device else { continue };
            let Ok(manager) = device.get_iaudiosessionmanager() else { continue };
            let Ok(sessions) = manager.get_audiosessionenumerator() else { continue };
            for session in &sessions {
                let Ok(session) = session else { continue };
                if !matches!(session.get_state(), Ok(SessionState::Active)) { continue; }
                let Ok(pid) = session.get_process_id() else { continue };
                if pid == 0 || pid == std::process::id() { continue; }
                let Some(name) = process_name(pid) else { continue };
                if matches!(name.to_ascii_lowercase().as_str(), "powershell.exe" | "pwsh.exe" | "goopclip.exe" | "ffmpeg.exe" | "ffprobe.exe") { continue; }
                let audible = session.get_audiometerinformation()
                    .and_then(|meter| meter.get_peak_value()).unwrap_or_default() > 0.0001;
                found.push((pid, name, audible));
            }
        }
        Ok(found)
    }

    impl AutoAudio {
        fn start(seconds: u32) -> Self {
            use std::collections::BTreeMap;
            let stop = Arc::new(AtomicBool::new(false));
            let stems = Arc::new(Mutex::new(Vec::new()));
            let quit = stop.clone();
            let shared = stems.clone();
            let worker = thread::spawn(move || {
                if let Err(error) = wasapi::initialize_mta().ok() {
                    eprintln!("Auto audio discovery: {error}");
                    return;
                }
                let mut live: BTreeMap<u32, Audio> = BTreeMap::new();
                let mut history: Vec<AutoStem> = Vec::new();
                let mut previous_waiting = Vec::new();
                while !quit.load(Ordering::Relaxed) {
                    match auto_sessions() {
                        Ok(sessions) => {
                            let current: Vec<u32> = live.keys().copied().collect();
                            let parents=audio_parents();
                            let mut sources=sessions;
                            // Keep paused tracks warm only if they do not duplicate a
                            // currently active process tree or displace a new source.
                            let (mut wanted, waiting)=choose_auto_apps(sources.clone(), &current, &parents);
                            for (&pid,audio) in &live {
                                if wanted.len()>=MAX_APP_TRACKS { break; }
                                if sources.iter().any(|s|s.0==pid) { continue; }
                                if process_name(pid).as_deref()!=Some(audio.label.as_str()) { continue; }
                                sources.push((pid,audio.label.clone(),false));
                                let (next,_)=choose_auto_apps(sources.clone(),&current,&parents);
                                if next.len()>wanted.len() { wanted=next; } else { sources.pop(); }
                            }
                            if waiting != previous_waiting {
                                if !waiting.is_empty() { println!("Auto audio waiting (16 live apps): {}", waiting.join(", ")); }
                                previous_waiting = waiting;
                            }
                            live.retain(|pid, audio| {
                                let keep = wanted.iter().any(|(id, name)| id == pid && name.eq_ignore_ascii_case(&audio.label))
                                    && !audio.failed.load(Ordering::Relaxed);
                                if !keep { println!("Auto audio released: {} (PID {pid})", audio.label); }
                                keep
                            });
                            for (pid, label) in wanted {
                                if quit.load(Ordering::Relaxed) { break; }
                                if live.contains_key(&pid) { continue; }
                                match Audio::process_audio(pid, true, label.clone(), seconds) {
                                    Ok(audio) => {
                                        println!("Auto audio added: {label} (PID {pid})");
                                        let track_name = if history.iter().any(|s|s.pid!=pid && s.label.eq_ignore_ascii_case(&label)) {
                                            format!("{label} (PID {pid})")
                                        } else { label };
                                        history.push(AutoStem { pid, label:track_name, ring: audio.ring.clone() });
                                        live.insert(pid, audio);
                                    }
                                    Err(error) => println!("Auto audio attach failed for {label} (PID {pid}): {error}"),
                                }
                            }
                        }
                        Err(error) => eprintln!("Auto audio scan failed: {error}"),
                    }
                    // A past source still belongs in recent clips, but consumes no live capture slot.
                    history.retain(|stem| {
                        if live.values().any(|audio| Arc::ptr_eq(&audio.ring, &stem.ring)) { return true; }
                        let Ok(mut ring) = stem.ring.lock() else { return false };
                        ring.prune(Instant::now(), usize::MAX, Duration::from_secs(u64::from(seconds) + 8));
                        !ring.chunks.is_empty()
                    });
                    if let Ok(mut list) = shared.lock() { list.clone_from(&history); }
                    for _ in 0..10 {
                        if quit.load(Ordering::Relaxed) { break; }
                        thread::sleep(Duration::from_millis(100));
                    }
                }
            });
            Self { stop, stems, worker: Some(worker) }
        }
        fn snapshots(&self,end:Instant,length:f64)->Result<Vec<Snapshot>>{
            let start=end.checked_sub(Duration::from_secs_f64(length)).ok_or("Invalid auto audio window")?;
            let stems=self.stems.lock().map_err(|_|"Auto audio list poisoned")?.clone();
            let earliest = start.checked_sub(Duration::from_secs(2)).unwrap_or(start);
            let mut result: Vec<Snapshot> = Vec::new();
            for stem in stems {
                let ring = stem.ring.lock().map_err(|_| "Auto audio ring poisoned")?;
                let mut chunks: Vec<_> = ring.chunks.iter()
                    .filter(|c| c.end >= earliest && c.end <= end + Duration::from_secs(1)).cloned().collect();
                if chunks.is_empty() {
                    println!("Auto audio snapshot: no packets in clip window for {}", stem.label);
                    continue;
                }
                if let Some(track) = result.iter_mut().find(|t| t.label.eq_ignore_ascii_case(&stem.label)) {
                    track.chunks.append(&mut chunks);
                    track.chunks.sort_by_key(|c| c.end);
                } else {
                    result.push(Snapshot { automatic:true, label: stem.label, encoding: "f32le", rate: 48000, channels: 2,
                        frame_bytes: 8, start, frames: (length * 48000.0).round() as usize, chunks });
                }
            }
            Ok(result)
        }
    }
    impl Drop for AutoAudio{
        fn drop(&mut self){self.stop.store(true,Ordering::Relaxed);if let Some(w)=self.worker.take(){let _=w.join();}}
    }
    // Query the foreground executable only when the user saves a clip.
    fn foreground_label() -> (String,u32) {
        #[link(name="user32")]
        extern "system" { fn GetForegroundWindow() -> isize; fn GetWindowThreadProcessId(hwnd:isize, pid:*mut u32)->u32; }
        #[link(name="kernel32")]
        extern "system" {
            fn OpenProcess(access:u32, inherit:i32, pid:u32)->isize;
            fn CloseHandle(handle:isize)->i32;
            fn QueryFullProcessImageNameW(handle:isize,flags:u32,name:*mut u16,len:*mut u32)->i32;
        }
        let mut pid=0;
        let mut buf=[0u16;1024];
        let mut len=buf.len() as u32;
        unsafe {
            GetWindowThreadProcessId(GetForegroundWindow(), &mut pid);
            let h=OpenProcess(0x1000,0,pid);
            if h==0 { return ("Desktop".into(),0); }
            let ok=QueryFullProcessImageNameW(h,0,buf.as_mut_ptr(),&mut len);
            CloseHandle(h);
            if ok==0 { return ("Desktop".into(),0); }
        }
        let mut path=String::from_utf16_lossy(&buf[..len as usize]);
        if env::var_os("GOOPCLIP_GAME_HWND").is_some() {
            if let Ok(game)=env::var("GOOPCLIP_GAME_EXE") {
                if !game.is_empty() {
                    let actual=Path::new(&path).file_stem().and_then(|s|s.to_str()).unwrap_or("");
                    if !actual.eq_ignore_ascii_case(&game) { path=env::var("GOOPCLIP_GAME_PATH").unwrap_or_else(|_|format!("{game}.exe")); pid=env::var("GOOPCLIP_GAME_PID").ok().and_then(|v|v.parse().ok()).unwrap_or(0); }
                }
            }
        }
        let stem=Path::new(&path).file_stem().and_then(|s|s.to_str()).unwrap_or("Desktop");
        if path.replace('/', "\\").to_ascii_lowercase().contains("\\_forever_\\") && stem.to_ascii_lowercase().starts_with("wow") {
            return ("WoW Forever".into(),pid);
        }
        let label = match stem.to_ascii_lowercase().as_str() {
            "wow" | "wowclassic" | "wowclassict" | "wowclassicera" => "World of Warcraft".into(),
            "escapefromtarkov" => "Escape from Tarkov".into(),
            "r5apex" | "r5apex_dx12" => "Apex Legends".into(),
            "robloxplayerbeta" => "Roblox".into(),
            "league of legends" => "League of Legends".into(),
            "etg" => "Enter the Gungeon".into(),
            "cs2" => "Counter-Strike 2".into(),
            "dota2" => "Dota 2".into(),
            "valorant-win64-shipping" => "Valorant".into(),
            "fortniteclient-win64-shipping" => "Fortnite".into(),
            "factorio" => "Factorio".into(),
            _ => stem.chars().filter(|c|c.is_alphanumeric() || " -_".contains(*c)).take(80).collect(),
        };
        (label,pid)
    }
    fn unique() -> Result<String> {
        Ok(format!("{}-{}",std::process::id(),SystemTime::now().duration_since(UNIX_EPOCH).map_err(|e| e.to_string())?.as_nanos()))
    }
    fn save(folder: &Path, output: PathBuf, segments: &[Segment], audio: Vec<Snapshot>, work: PathBuf, target:f64) -> Result<()> {
        save_mux(folder,output,segments,audio,work,false,Some(target))
    }
    fn save_mux(folder: &Path, output: PathBuf, segments: &[Segment], audio: Vec<Snapshot>, work: PathBuf, prepared:bool, target:Option<f64>) -> Result<()> {
        if !storage_limit(folder,0)? {return Err("Clip storage limit reached; no clips were deleted. Free space or raise the limit.".into());}
        let list = segments.iter().map(|s| format!("file '{}'",segment_name(s.index))).collect::<Vec<_>>().join("\n");
        fs::write(work.join("concat.txt"),list).map_err(|e| e.to_string())?;
        use std::os::windows::process::CommandExt;
        let mut cmd = Command::new("ffmpeg");
        cmd.creation_flags(0x200).current_dir(&work).args(["-hide_banner","-loglevel","error","-nostdin","-n","-f","concat","-safe","1","-i","concat.txt"]);
        let denoise = env::var("GOOPCLIP_MIC_DENOISE").unwrap_or_default();
        let mut included = Vec::new();
        for mut a in audio {
            let name = format!("audio-{}.pcm", included.len());
            if !prepared {
                if a.automatic && a.silent() {
                    println!("Auto audio omitted silent track: {}", a.label);
                    continue;
                }
                let path = work.join(&name);
                let file = fs::File::create(&path).map_err(|e| e.to_string())?;
                let peak = a.write_pcm(file, a.encoding == "f32le").map_err(|e| e.to_string())?;
                // Release old ring packets before the external muxer starts.
                a.chunks = Vec::new();
                if a.encoding == "f32le" {
                    if a.automatic && peak == 0.0 {
                        println!("Auto audio omitted silent track: {}", a.label);
                        let _ = fs::remove_file(&path);
                        continue;
                    }
                    println!("Audio peak {}: {:.5}", a.label, peak);
                }
            }
            cmd.args(["-f",a.encoding,"-ar",&a.rate.to_string(),"-ac",&a.channels.to_string(),"-i",&name]);
            included.push(a);
        }
        let audio = included;
        cmd.args(["-map","0:v:0"]);
        let suppress = !denoise.is_empty() && audio.iter().any(|a| a.label == "Microphone");
        if suppress {
            let mut filters=Vec::new();
            for (i,a) in audio.iter().enumerate() {
                let noise = if a.label != "Microphone" { "" } else if denoise == "strong" {
                    ",afftdn=nr=22:nf=-40:tn=1,agate=threshold=0.012:ratio=3:attack=5:release=150"
                } else { ",afftdn=nr=12:nf=-40" };
                filters.push(format!("[{}:a]aformat=sample_rates=48000:channel_layouts=stereo{noise},asplit=2[a{i}][stem{i}]",i+1));
            }
            let inputs=(0..audio.len()).map(|i|format!("[a{i}]")).collect::<String>();
            if audio.len()==1 { filters.push(format!("{inputs}anull[mix]")); }
            else { filters.push(format!("{inputs}amix=inputs={}:duration=longest:normalize=0,alimiter=limit=0.95,apad[mix]",audio.len())); }
            cmd.args(["-filter_complex",&filters.join(";"),"-map","[mix]"]);
        } else if audio.len() == 2 {
            cmd.args(["-filter_complex","[1:a]aformat=sample_rates=48000:channel_layouts=stereo[sys];[2:a]aformat=sample_rates=48000:channel_layouts=stereo[mic];[sys][mic]amix=inputs=2:duration=longest:normalize=0,alimiter=limit=0.95,apad[mix]","-map","[mix]"]);
        } else if audio.len() > 2 {
            let mut filters=Vec::new();
            for i in 0..audio.len(){filters.push(format!("[{}:a]aformat=sample_rates=48000:channel_layouts=stereo[a{i}]",i+1));}
            let inputs=(0..audio.len()).map(|i|format!("[a{i}]")).collect::<String>();
            filters.push(format!("{inputs}amix=inputs={}:duration=longest:normalize=0,alimiter=limit=0.95,apad[mix]",audio.len()));
            cmd.args(["-filter_complex",&filters.join(";"),"-map","[mix]"]);
        } else if audio.len()==1 { cmd.args(["-map","1:a:0"]); }
        // Keep the normal playback mix as track zero. Additional named tracks are editable stems.
        if !audio.is_empty(){cmd.args(["-metadata:s:a:0","handler_name=GoopClip Mix","-disposition:a:0","default"]);}
        for (i,a) in audio.iter().enumerate() {
            let source = if suppress { format!("[stem{i}]") } else { format!("{}:a:0",i+1) };
            cmd.args(["-map",&source,&format!("-metadata:s:a:{}",i+1),&format!("handler_name=GoopClip Stem: {}",a.label),&format!("-disposition:a:{}",i+1),"0"]);
        }
        let temp = folder.join(format!("{}.tmp.mp4",unique()?));
        let video_length = segments.last().unwrap().end - segments[0].start;
        let output_length=target.unwrap_or(video_length).min(video_length);
        // Do not truncate the video because one audio stem ends early.
        let mut mux = cmd.args(["-c:v","copy","-c:a","aac","-b:a","192k","-t",&format!("{output_length:.6}"),"-movflags","+faststart"]).arg(&temp).spawn().map_err(|e| e.to_string())?;
        let _mux_job=match EncoderJob::attach(&mux){Ok(job)=>Some(job),Err(e)=>{if mux.try_wait().ok().flatten().is_some(){None}else{let _=mux.kill();let _=mux.wait();return Err(e);}}};
        let status=mux.wait().map_err(|e|e.to_string())?;
        if !status.success() { let _ = fs::remove_file(&temp); return Err(format!("Replay mux failed: {status}; source segments and PCM retained in {}",work.display())); }
        // The temporary MP4 is already counted by saved_bytes; do not double count.
        if !storage_limit(folder,0)? {let _=fs::remove_file(&temp);return Err("Clip would exceed storage limit; no saved clips were deleted.".into());}
        let published = fs::hard_link(&temp,&output).map_err(|e| e.to_string());
        let _ = fs::remove_file(&temp);
        published?;
        println!("Saved {}", output.display());
        Ok(())
    }

    // Manual recordings spool closed video segments and short PCM windows to disk.
    // The normal replay ring stays bounded regardless of recording length.
    struct ManualRecording { work:PathBuf, dest:PathBuf, segments:Vec<Segment>, tracks:Vec<Snapshot>, video_bytes:u64, duration:f64 }
    impl ManualRecording {
        fn new(folder:&Path,output:&Path)->Result<Self>{
            let id=unique()?;let (label,_)=foreground_label();
            let work=folder.join(format!("recording-{id}"));
            fs::create_dir(&work).map_err(|e|e.to_string())?;
            println!("Recording session: {} {id}",folder.file_name().unwrap().to_string_lossy());
            Ok(Self{work,dest:output.join(format!("{label}-clip-{id}-recording.mp4")),segments:Vec::new(),tracks:Vec::new(),video_bytes:0,duration:0.0})
        }
        fn append(&mut self,folder:&Path,segment:&Segment,end:Instant,audio:&[Audio],auto:Option<&AutoAudio>)->Result<()>{
            if self.segments.last().is_some_and(|s|s.index+1!=segment.index){return Err("Manual recording segment gap".into());}
            let length=segment.end-segment.start;
            let mut snaps=audio.iter().map(|a|a.snapshot(end,length)).collect::<Result<Vec<_>>>()?;
            if let Some(auto)=auto{snaps.extend(auto.snapshots(end,length)?);}
            for snap in &snaps{
                if self.tracks.iter().any(|t|t.label.eq_ignore_ascii_case(&snap.label)){continue;}
                // Prevent an unbounded number of tracks if many applications rotate through a long recording.
                if self.tracks.len()>=32{continue;}
                self.tracks.push(Snapshot{automatic:snap.automatic,label:snap.label.clone(),encoding:snap.encoding,rate:snap.rate,channels:snap.channels,frame_bytes:snap.frame_bytes,start:snap.start,frames:0,chunks:Vec::new()});
            }
            for (i,track) in self.tracks.iter().enumerate(){
                // Persist format before writing PCM, so a crash leaves independently readable stems.
                let format=self.work.join(format!("audio-{i}.format"));
                if !format.exists(){
                    let label=track.label.replace(['\r','\n','\t']," ");
                    fs::write(&format,format!("{}\t{}\t{}\t{}",track.encoding,track.rate,track.channels,label)).map_err(|e|e.to_string())?;
                }
                let before=(self.duration*f64::from(track.rate)).round() as u64*track.frame_bytes as u64;
                let after=((self.duration+length)*f64::from(track.rate)).round() as u64*track.frame_bytes as u64;
                let path=self.work.join(format!("audio-{i}.pcm"));
                let mut file=fs::OpenOptions::new().create(true).write(true).open(path).map_err(|e|e.to_string())?;
                file.set_len(before).map_err(|e|e.to_string())?;
                use std::io::{Seek,SeekFrom};
                file.seek(SeekFrom::Start(before)).map_err(|e|e.to_string())?;
                if let Some(snap)=snaps.iter_mut().find(|s|s.label.eq_ignore_ascii_case(&track.label)&&s.encoding==track.encoding&&s.rate==track.rate&&s.channels==track.channels){
                    snap.frames=((after-before)/track.frame_bytes as u64) as usize;
                    snap.write_pcm(&mut file, false).map_err(|e|e.to_string())?;
                }
                file.set_len(after).map_err(|e|e.to_string())?;
            }
            let name=segment_name(segment.index);
            let bytes=fs::metadata(folder.join(&name)).map_err(|e|e.to_string())?.len();
            self.video_bytes+=bytes;
            fs::hard_link(folder.join(&name),self.work.join(&name)).map_err(|e|e.to_string())?;
            // This cache is optional. Recovery probes missing or changed parts.
            if let Ok(mut journal) = fs::OpenOptions::new().create(true).append(true).open(self.work.join("segments.csv")) {
                let _ = writeln!(journal, "{},{bytes},{length}", segment.index);
            }
            self.duration+=length;self.segments.push(segment.clone());Ok(())
        }
        fn finish(self,output:PathBuf)->Result<()>{
            if self.segments.is_empty(){let _=fs::remove_dir_all(&self.work);println!("Recording rejected: No completed video segments");return Ok(());}
            save_mux(&output,self.dest,&self.segments,self.tracks,self.work.clone(),true,None)?;
            let _=fs::remove_dir_all(&self.work);println!("Recording saved.");Ok(())
        }
    }
    pub fn recover(work:&Path, output:&Path)->Result<()>{
        use std::os::windows::process::CommandExt;
        let work=fs::canonicalize(work).map_err(|e|e.to_string())?;
        let output=fs::canonicalize(output).map_err(|e|e.to_string())?;
        if !work.file_name().and_then(|v|v.to_str()).is_some_and(|v|v.starts_with("recording-")) ||
           !work.parent().and_then(|v|v.file_name()).and_then(|v|v.to_str()).is_some_and(|v|v.starts_with(".goopclip-buffer-")) ||
           work.parent().and_then(|v|v.parent())!=output.parent(){return Err("Select a retained recording beside the clip folder".into());}
        let id=work.file_name().and_then(|v|v.to_str()).and_then(|v|v.strip_prefix("recording-")).ok_or("Invalid recording folder")?;
        let (pid,stamp)=id.split_once('-').ok_or("Invalid recording identifier")?;
        if pid.parse::<u32>().is_err() || stamp.parse::<u128>().is_err(){return Err("Invalid recording identifier".into());}
        let marker=work.join("recovered.ok");
        let dest=output.join(format!("Recovered-clip-{id}-recording.mp4"));
        // Stable destination closes the window between publishing and marking success.
        if marker.is_file() || dest.is_file(){
            if !marker.is_file(){fs::write(&marker,"Recovered\n").map_err(|e|e.to_string())?;}
            println!("Recording already recovered.");return Ok(());
        }
        let mut indexes=Vec::new();
        for item in fs::read_dir(&work).map_err(|e|e.to_string())?{
            let item=item.map_err(|e|e.to_string())?;
            if !item.file_type().map_err(|e|e.to_string())?.is_file(){continue;}
            if let Some(index)=item.file_name().to_str().and_then(|n|n.strip_prefix("part-")).and_then(|n|n.strip_suffix(".mp4")).and_then(|n|n.parse::<u64>().ok()){
                if item.file_name().to_str()==Some(segment_name(index).as_str()){indexes.push(index);}
            }
        }
        indexes.sort_unstable();
        let timings = recovery_durations(&fs::read_to_string(work.join("segments.csv")).unwrap_or_default());
        let mut segments:Vec<Segment>=Vec::new();
        let mut duration=0.0;
        for index in indexes{
            if segments.last().is_some_and(|s|s.index.checked_add(1)!=Some(index)){break;}
            if let Some(&(bytes, length)) = timings.get(&index) {
                if fs::metadata(work.join(segment_name(index))).is_ok_and(|meta| meta.len() == bytes) {
                    segments.push(Segment { index, start: duration, end: duration + length });
                    duration += length;
                    continue;
                }
            }
            let probe=Command::new("ffprobe").creation_flags(0x08000000).args(["-v","error","-show_entries","format=duration","-of","default=noprint_wrappers=1:nokey=1"]).arg(work.join(segment_name(index))).output().map_err(|e|e.to_string())?;
            let length=String::from_utf8_lossy(&probe.stdout).trim().parse::<f64>().unwrap_or(0.0);
            if !probe.status.success() || !length.is_finite() || length<=0.0 || length>10.0{break;}
            segments.push(Segment{index,start:duration,end:duration+length});duration+=length;
        }
        if segments.is_empty(){return Err("No readable closed video segments were found".into());}
        let mut tracks=Vec::new();
        for i in 0..32{
            let Ok(format)=fs::read_to_string(work.join(format!("audio-{i}.format"))) else {break;};
            let parts:Vec<_>=format.splitn(4,'\t').collect();
            if parts.len()!=4{break;}
            let encoding=match parts[0]{"f32le"=>"f32le","s16le"=>"s16le","s32le"=>"s32le",_=>break};
            let Ok(rate)=parts[1].parse::<u32>() else {break;};
            let Ok(channels)=parts[2].parse::<u16>() else {break;};
            if !(8000..=192000).contains(&rate)||!(1..=32).contains(&channels){break;}
            let frame_bytes=usize::from(channels)*if encoding=="s16le"{2}else{4};
            if !fs::metadata(work.join(format!("audio-{i}.pcm"))).is_ok_and(|m|m.len()>=frame_bytes as u64){break;}
            tracks.push(Snapshot{automatic:false,label:parts[3].to_string(),encoding,rate,channels,frame_bytes,start:Instant::now(),frames:0,chunks:Vec::new()});
        }
        if tracks.is_empty(){println!("Recovery: video only (no usable audio format metadata).");}
        save_mux(&output,dest,&segments,tracks,work,true,None)?;
        fs::write(marker,"Recovered\n").map_err(|e|e.to_string())?;
        Ok(())
    }
    // A nested job ties the encoder lifetime to this engine even if the UI
    // survives an engine crash. Windows 11 supports nested jobs.
    #[repr(C)]
    struct JobBasic { process_time:i64, job_time:i64, flags:u32, min_ws:usize, max_ws:usize, active_limit:u32, affinity:usize, priority:u32, scheduling:u32 }
    #[repr(C)]
    struct JobLimits { basic:JobBasic, io:[u64;6], process_mem:usize, job_mem:usize, peak_process:usize, peak_job:usize }
    #[link(name="kernel32")]
    extern "system" {
        fn CreateJobObjectW(attributes:*const std::ffi::c_void,name:*const u16)->isize;
        fn SetInformationJobObject(job:isize,class:i32,info:*const JobLimits,size:u32)->i32;
        fn AssignProcessToJobObject(job:isize,process:isize)->i32;
    }
    struct EncoderJob(isize);
    impl EncoderJob {
        fn attach(child:&std::process::Child)->Result<Self>{
            use std::os::windows::io::AsRawHandle;
            let handle=unsafe { CreateJobObjectW(std::ptr::null(),std::ptr::null()) };
            if handle==0 {return Err(format!("Cannot create encoder lifetime guard: {}",std::io::Error::last_os_error()));}
            let job=Self(handle);
            let mut limits:JobLimits=unsafe {std::mem::zeroed()};
            limits.basic.flags=0x2000;
            if unsafe {SetInformationJobObject(handle,9,&limits,std::mem::size_of::<JobLimits>() as u32)}==0 ||
                unsafe {AssignProcessToJobObject(handle,child.as_raw_handle() as isize)}==0 {
                return Err(format!("Cannot guard encoder lifetime: {}",std::io::Error::last_os_error()));
            }
            Ok(job)
        }
    }
    impl Drop for EncoderJob {fn drop(&mut self){unsafe{CloseHandle(self.0);}}}

    fn saved_bytes(dir:&Path)->Result<u64>{
        if !dir.exists(){return Ok(0);}
        let mut bytes=0u64;
        for entry in fs::read_dir(dir).map_err(|e|e.to_string())? {
            let entry=entry.map_err(|e|e.to_string())?;
            let kind=entry.file_type().map_err(|e|e.to_string())?;
            if kind.is_file() && entry.path().extension().is_some_and(|e|e.eq_ignore_ascii_case("mp4")){
                match entry.metadata(){Ok(meta)=>bytes=bytes.saturating_add(meta.len()),Err(e) if e.kind()==std::io::ErrorKind::NotFound=>{},Err(e)=>return Err(e.to_string())}
            }
        }
        Ok(bytes)
    }
    fn storage_limit(output:&Path, additional:u64)->Result<bool>{
        let Ok(value)=env::var("GOOPCLIP_STORAGE_GB") else {return Ok(true);};
        let gb=number(&value,0,100000)?;
        if gb==0{return Ok(true);}
        let used=saved_bytes(output)?.saturating_add(saved_bytes(&output.join("Exports"))?);
        Ok(used.saturating_add(additional)<=u64::from(gb)*1_000_000_000)
    }

    fn free_bytes(path: &Path) -> Result<u64> {
        use std::os::windows::ffi::OsStrExt;
        #[link(name="kernel32")]
        extern "system" {
            fn GetDiskFreeSpaceExW(path: *const u16, available: *mut u64, total: *mut u64, free: *mut u64) -> i32;
        }
        let wide: Vec<u16> = path.as_os_str().encode_wide().chain(Some(0)).collect();
        let mut available = 0u64;
        if unsafe { GetDiskFreeSpaceExW(wide.as_ptr(), &mut available, std::ptr::null_mut(), std::ptr::null_mut()) } == 0 {
            return Err(format!("Cannot check clip drive space: {}", std::io::Error::last_os_error()));
        }
        Ok(available)
    }
    // The UI owns this replay session. Keep a process handle (not just a PID)
    // so an unexpected UI exit requests the same orderly shutdown as the hotkey.
    struct Owner(isize);
    #[link(name="kernel32")]
    extern "system" {
        fn OpenProcess(access:u32, inherit:i32, pid:u32)->isize;
        fn WaitForSingleObject(handle:isize, milliseconds:u32)->u32;
        fn CloseHandle(handle:isize)->i32;
    }
    impl Owner {
        fn open() -> Result<Option<Self>> {
            let Some(pid) = env::var_os("GOOPCLIP_OWNER_PID") else { return Ok(None); };
            let pid = pid.to_string_lossy().parse::<u32>().map_err(|_| "Invalid replay owner PID")?;
            let handle = unsafe { OpenProcess(0x00100000,0,pid) };
            if handle == 0 { return Err("GoopClip desktop owner is unavailable".into()); }
            Ok(Some(Self(handle)))
        }
        fn exited(&self) -> bool { (unsafe { WaitForSingleObject(self.0,0) }) != 258 }
    }
    impl Drop for Owner { fn drop(&mut self) { unsafe { CloseHandle(self.0); } } }

    pub fn capture(output: &Path, graph: String, fps: u32, mbps: u32, seconds: u32, bindings: Vec<(Hotkey,u32)>, post:u32, manual_key:Option<Hotkey>) -> Result<()> {
        let _handler = ConsoleHandler::install()?;
        let _save=bindings.iter().enumerate().map(|(i,(key,_))|Registration::new(if i==0 {1}else{i as i32+2},*key)).collect::<Result<Vec<_>>>()?;
        let _stop = Registration::new(2,Hotkey { modifiers:6,key:0x7a })?;
        let _manual=manual_key.map(|k|Registration::new(9,k)).transpose()?;
        fs::create_dir_all(output).map_err(|e| e.to_string())?;
        let output = fs::canonicalize(output).map_err(|e| e.to_string())?;
        if !storage_limit(&output,0)? {return Err("Clip storage limit reached; free space or raise the limit.".into());}
        let reserve = 512_000_000 + u64::from(seconds+12)*(u64::from(mbps)*250_000+2_000_000);
        if free_bytes(&output)? < reserve { return Err(format!("Not enough free disk space for replay and save scratch (need approximately {:.1} GB). Free space or shorten replay.",reserve as f64/1e9)); }
        let folder = output.parent().unwrap_or(&output).join(format!(".goopclip-buffer-{}",unique()?));
        // Keep transient segments outside the clip browser directory, on the same volume.
        fs::create_dir(&folder).map_err(|e| e.to_string())?;
        let result = session(&folder,&output,graph,fps,mbps,seconds,bindings,post,manual_key);
        if result.is_ok() {
            let mut cleanup = fs::remove_dir_all(&folder);
            for _ in 0..10 {
                if cleanup.is_ok() { break; }
                thread::sleep(Duration::from_millis(100));
                cleanup = fs::remove_dir_all(&folder);
            }
            cleanup.map_err(|e| format!("Cannot clean replay scratch {}: {e}",folder.display()))?;
            println!("Replay stopped; temporary buffer removed.");
        }
        else { eprintln!("Replay diagnostics retained in {}",folder.display()); }
        result
    }
    fn session(folder: &Path, output: &Path, graph: String, fps: u32, mbps: u32, seconds: u32, bindings: Vec<(Hotkey,u32)>, post:u32, manual_key:Option<Hotkey>) -> Result<()> {
        use std::os::windows::process::CommandExt;
        let stop_file = env::var_os("GOOPCLIP_STOP_FILE").map(PathBuf::from);
        let manual_file=env::var_os("GOOPCLIP_RECORD_FILE").map(PathBuf::from);
        let owner = Owner::open()?;
        let audio = open_audio(seconds)?;
        let auto_audio=env::var_os("GOOPCLIP_AUTO_AUDIO").map(|_|AutoAudio::start(seconds));
        let encoder = crate::encoder()?;
        let mut command = Command::new("ffmpeg");
        command.current_dir(folder).stdin(Stdio::piped()).creation_flags(0x200)
            .args(["-hide_banner","-loglevel","warning","-progress","progress.txt","-stats_period","2","-n","-f","lavfi","-i",&graph,"-c:v",encoder]);
        match encoder {
            "h264_nvenc" => { command.args(["-preset","p1","-bf","0","-rc-lookahead","0"]); },
            "h264_amf" => { command.args(["-quality","speed","-bf","0"]); },
            "h264_qsv" => { command.args(["-preset","veryfast","-bf","0"]); },
            _ => { command.args(["-preset","ultrafast","-tune","zerolatency","-bf","0"]); },
        }
        command.args(["-r",&fps.to_string(),"-fps_mode","cfr","-b:v",&format!("{mbps}M"),"-g",&(fps*SEGMENT).to_string()]);
        if encoder == "h264_nvenc" { command.args(["-forced-idr","1"]); }
        let mut child = command.args(["-force_key_frames","expr:gte(t,n_forced*2)",
                "-f","segment","-segment_time","2","-segment_time_delta",&format!("{}",0.5/f64::from(fps)),
                "-reset_timestamps","1","-segment_list","closed.csv","-segment_list_type","csv",
                "-segment_list_size",&(seconds/SEGMENT+4).to_string(),"part-%09d.mp4"])
            .spawn().map_err(|e| e.to_string())?;
        let _encoder_job=match EncoderJob::attach(&child){Ok(job)=>job,Err(e)=>{let _=child.kill();let _=child.wait();return Err(e);}};
        println!("Replay encoder: {encoder}");
        println!("Replay buffering. Save with configured hotkey; stop with Ctrl+Shift+F11 or Ctrl+C. Scratch: {}",folder.display());
        let mut worker: Option<thread::JoinHandle<Result<()>>> = None;
        let mut save_failed = false;
        let mut manual:Option<ManualRecording>=None;
        let mut manual_worker:Option<thread::JoinHandle<Result<()>>>=None;
        let mut manual_stop:Option<Instant>=None;
        let mut manual_chord=manual_key.map(Chord::new);
        let mut last_metrics=Instant::now();
        // Keep the foreground label from the actual hotkey press, not the later segment boundary.
        let mut pending_save: Option<(Instant,u64,String,u32,u64,f64,u32)> = None;
        let mut shutdown_requested = false;
        let mut save_messages = vec![false; bindings.len()];
        let mut save_keys: Vec<_>=bindings.iter().map(|(key,_)|Chord::new(*key)).collect();
        let mut stop_key = Chord::new(Hotkey { modifiers:6,key:0x7a });
        let mut last_scan = Instant::now();
        let mut last_space = Instant::now();
        let mut last_refresh = Instant::now();
        let mut last_seen = None;
        let mut last_end = Instant::now();
        let mut retained = Vec::<Segment>::new();
        let result = (|| -> Result<()> {
            loop {
                if let Some(status) = child.try_wait().map_err(|e| e.to_string())? { return Err(format!("Replay encoder stopped: {status}")); }
                if worker.as_ref().map(|w| w.is_finished()).unwrap_or(false) {
                    if let Some(w) = worker.take() { if let Err(e) = w.join().map_err(|_| "Clip worker panicked")? { println!("Clip failed: {e}"); eprintln!("Clip save failed: {e}"); save_failed = true; } }
                }
                if manual_worker.as_ref().is_some_and(|w|w.is_finished()){
                    if let Some(w)=manual_worker.take(){if let Err(e)=w.join().map_err(|_|"Recording worker panicked")?{println!("Recording failed: {e}");save_failed=true;}}
                }
                if last_refresh.elapsed() >= Duration::from_millis(100) {
                last_refresh = Instant::now();
                if let Ok(csv) = fs::read_to_string(folder.join("closed.csv")) {
                    for segment in newly_closed(&csv, last_seen) {
                        if last_seen.map(|n| segment.index > n).unwrap_or(true) {
                            last_seen = Some(segment.index);
                            last_end = Instant::now();
                            if let Some(recording)=manual.as_mut(){recording.append(folder,&segment,last_end,&audio,auto_audio.as_ref())?;}
                            retained.push(segment);
                        }
                    }
                }
                if let Some(last) = retained.last() {
                    let cutoff = last.end - f64::from(seconds) - 4.0;
                    while retained.first().map(|s| s.end <= cutoff).unwrap_or(false) {
                        match fs::remove_file(folder.join(segment_name(retained[0].index))) {
                            Ok(()) => { retained.remove(0); }
                            Err(e) if e.kind() == std::io::ErrorKind::NotFound => { retained.remove(0); }
                            Err(_) => break, // Retry a transient Windows file lock next pass.
                        }
                    }
                }
                }
                // Guard against a stalled segment writer or unexpectedly large bitrate.
                if last_scan.elapsed() >= Duration::from_millis(250) {
                if !shutdown_requested && last_end.elapsed() >= Duration::from_secs(25) { return Err("Replay encoder stalled: no closed segment for 25 seconds".into()); }
                last_scan = Instant::now();
                if stop_file.as_ref().is_some_and(|path| path.is_file()) || owner.as_ref().is_some_and(Owner::exited) { shutdown_requested = true; }
                if last_space.elapsed() >= Duration::from_secs(5) {
                    last_space = Instant::now();
                    if free_bytes(output)? < 512_000_000 { return Err("Replay stopped: clip drive has less than 512 MB free; saved clips were not deleted.".into()); }
                }
                let disk_limit = u64::from(mbps)*125_000*u64::from(seconds+12)*3 + 64_000_000;
                let mut disk = 0;
                for entry in fs::read_dir(folder).map_err(|e| e.to_string())? {
                    let entry = entry.map_err(|e| e.to_string())?;
                    if entry.file_name().to_string_lossy().starts_with("part-") {
                        match entry.metadata() { Ok(meta) => disk += meta.len(), Err(e) if e.kind()==std::io::ErrorKind::NotFound => {}, Err(e) => return Err(e.to_string()) }
                    }
                }
                if disk > disk_limit { return Err("Replay disk safety limit exceeded".into()); }
                }
                save_messages.fill(false);
                let mut stop_message = false;
                let mut manual_message=false;
                while let Some(id) = next_key() { stop_message |= id == 2; manual_message |= id==9; if id==1 {save_messages[0]=true;} else if id>=3 && id-2<bindings.len(){save_messages[id-2]=true;} }
                let mut clip_duration=None;
                for (i,chord) in save_keys.iter_mut().enumerate(){if chord.trigger(save_messages[i]) && clip_duration.is_none(){clip_duration=Some(bindings[i].1);}}
                if !shutdown_requested && (STOP_REQUESTED.load(Ordering::Relaxed) || stop_key.trigger(stop_message)) {
                    println!("Replay stop requested.");
                    shutdown_requested = true;
                }
                let file_toggle=manual_file.as_ref().is_some_and(|p|p.is_file()&&fs::remove_file(p).is_ok());
                let chord_toggle=manual_chord.as_mut().is_some_and(|k|k.trigger(manual_message));
                if !shutdown_requested && (file_toggle||chord_toggle){
                    if manual.is_some(){if manual_stop.is_none(){manual_stop=Some(Instant::now());println!("Recording stopping.");}}
                    else if manual_worker.is_some(){println!("Recording rejected: Previous recording still saving");}
                    else{manual=Some(ManualRecording::new(folder,output)?);println!("Recording started.");}
                }
                if shutdown_requested && manual.is_some() && manual_stop.is_none(){manual_stop=Some(Instant::now());println!("Recording stopping.");}
                if let Some(stop)=manual_stop{
                    if last_end>=stop || stop.elapsed()>Duration::from_secs(6){
                        manual_stop=None;
                        if let Some(recording)=manual.take(){let out=output.to_path_buf();manual_worker=Some(thread::spawn(move||recording.finish(out)));}
                    }
                }
                if last_metrics.elapsed()>=Duration::from_secs(5){
                    last_metrics=Instant::now();
                    let buffered=retained.last().zip(retained.first()).map(|(a,b)|a.end-b.start).unwrap_or(0.0);
                    println!("Replay metrics: buffer {:.1}s / {}s; last segment {:.1}s ago; recording {:.1}s",buffered,seconds,last_end.elapsed().as_secs_f64(),manual.as_ref().map(|m|m.duration).unwrap_or(0.0));
                    if let Some(recording)=manual.as_ref(){
                        if free_bytes(output)? < recording.video_bytes.saturating_add(512_000_000) || !storage_limit(output,recording.video_bytes.saturating_add(64_000_000))?{
                            if manual_stop.is_none(){manual_stop=Some(Instant::now());println!("Recording stopping: storage reserve reached.");}
                        }
                    }
                    if let Ok(mut f)=fs::File::open(folder.join("progress.txt")){
                        use std::io::{Read,Seek,SeekFrom};
                        let len=f.metadata().map(|m|m.len()).unwrap_or(0);
                        if f.seek(SeekFrom::Start(len.saturating_sub(8192))).is_ok(){
                            let mut data=String::new();if f.read_to_string(&mut data).is_ok(){
                                let mut values=Vec::new();
                                for key in ["fps=","drop_frames=","dup_frames=","speed="]{if let Some(line)=data.lines().rev().find(|l|l.starts_with(key)){values.push(line);}}
                                println!("Encoder metrics: {}",values.join("; "));
                            }
                        }
                    }
                }
                if shutdown_requested && pending_save.is_none() && manual.is_none() { return Ok(()); }
                if let Some(duration)=clip_duration.filter(|_|!shutdown_requested) {
                    println!("Clip hotkey received.");
                    if save_failed { println!("Clip rejected: Previous save failed; restart replay"); eprintln!("A previous save failed; stop replay to retain diagnostics before retrying."); continue; }
                    if worker.is_some() || pending_save.is_some() { println!("Clip rejected: Previous clip still saving"); eprintln!("Previous clip still saving; try again shortly."); continue; }
                    if let Some(last) = retained.last() {
                        let (label,pid) = foreground_label();
                        let press=last.end+last_end.elapsed().as_secs_f64().min(f64::from(SEGMENT));
                        if let Some((start,start_time,target))=exact_clip_plan(&retained,press,duration,post){
                            pending_save = Some((Instant::now(),last.index,label,pid,start,start_time,target));
                            println!("Clip accepted: {target}s");
                        }
                    } else {
                        println!("Clip rejected: Replay warming up");
                        eprintln!("Replay warming up; try again in a few seconds.");
                    }
                }
                // A freshly CLOSED segment is safe to hard-link. Wait for the first
                // boundary observed after the key press instead of cutting off the action.
                if let Some((requested,index,_,_,_,start_time,target)) = pending_save.as_ref() {
                    if requested.elapsed() > Duration::from_secs(u64::from(post)+6) {
                        pending_save = None;
                        println!("Clip rejected: Replay timing stalled");
                    } else if !retained.last().is_some_and(|s| s.index > *index && s.end+0.000001>=*start_time+f64::from(*target)) || last_end.saturating_duration_since(*requested)<Duration::from_secs(u64::from(post)) {
                        thread::sleep(Duration::from_millis(25));
                        continue;
                    }
                }
                if let Some((_,_,label,pid,start_index,_,target)) = pending_save.take() {
                    let start=retained.iter().position(|s|s.index==start_index).unwrap_or(retained.len());
                    let selected=&retained[start..];
                    if selected.is_empty() { println!("Clip rejected: Replay warming up"); continue; }
                    if selected.windows(2).any(|s| s[1].index != s[0].index+1) { println!("Clip rejected: Replay buffer gap"); eprintln!("Replay segment gap; wait for buffer to refill."); continue; }
                    let length = selected.last().unwrap().end - selected[0].start;
                    if length > f64::from(target+8) || last_end.elapsed() > Duration::from_secs(6) { println!("Clip rejected: Replay timing stalled"); eprintln!("Replay timing stalled; wait for fresh segments."); continue; }
                    let mut snapshot = match audio.iter().map(|a| a.snapshot(last_end,length)).collect::<Result<Vec<_>>>() {
                        Ok(a) => a, Err(e) => { println!("Clip failed: {e}"); eprintln!("{e}"); continue; }
                    };
                    if let Some(auto)=&auto_audio { match auto.snapshots(last_end,length){Ok(stems)=>snapshot.extend(stems),Err(e)=>{println!("Clip failed: {e}");eprintln!("{e}");continue;}} }
                    let id = unique()?;
                    let work = folder.join(format!("save-{id}"));
                    fs::create_dir(&work).map_err(|e| e.to_string())?;
                    let linked = selected.iter().try_for_each(|s| {
                        let name = segment_name(s.index);
                        fs::hard_link(folder.join(&name),work.join(&name))
                    });
                    if let Err(e) = linked { let _ = fs::remove_dir_all(&work); println!("Clip failed: Cannot snapshot replay: {e}"); eprintln!("Cannot snapshot replay: {e}"); continue; }
                    let segments = selected.to_vec();
                    let dest = output.join(format!("{label}-clip-{id}.mp4"));
                    let saved_dest = dest.clone();
                    let out = output.to_path_buf();
                    worker = Some(thread::spawn(move || {
                        save(&out,dest,&segments,snapshot,work.clone(),f64::from(target))?;
                        println!("Clip source {pid} {}", saved_dest.display());
                        if let Err(e) = fs::remove_dir_all(&work) { eprintln!("Clip scratch cleanup will retry at shutdown: {e}"); }
                        Ok(())
                    }));
                }
                thread::sleep(Duration::from_millis(25));
            }
        })();
        if let Some(mut stdin) = child.stdin.take() { let _ = stdin.write_all(b"q\n"); }
        let deadline = Instant::now()+Duration::from_secs(5);
        loop {
            match child.try_wait() {
                Ok(Some(_)) => break,
                Ok(None) if Instant::now() < deadline => thread::sleep(Duration::from_millis(50)),
                _ => { let _ = child.kill(); let _ = child.wait(); break; }
            }
        }
        if let Some(w) = worker { if let Err(e) = w.join().map_err(|_| "Clip worker panicked")? { println!("Clip failed: {e}"); eprintln!("Clip save failed: {e}"); save_failed = true; } }
        if let Some(w)=manual_worker{if let Err(e)=w.join().map_err(|_|"Recording worker panicked")?{println!("Recording failed: {e}");save_failed=true;}}
        if let Some(recording)=manual{println!("Recording recovery files retained in {}",recording.work.display());save_failed=true;}
        result?;
        if save_failed { Err("One or more clips failed; replay diagnostics retained for recovery".into()) } else { Ok(()) }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn recovery_ignores_torn_and_invalid_timings() {
        let entries = recovery_durations("52,808,1.99\n53,900,NaN\n54,0,2\n55,4,11\n56,5,2.0");
        assert_eq!(entries.len(), 1);
        assert_eq!(entries.get(&52), Some(&(808, 1.99)));
        assert!(recovery_durations("").is_empty());
    }
    #[test] fn distinct_sessions_beyond_four_keep_separate_tracks() {
        let mut sessions: Vec<_> = (1..=9).map(|pid|(pid,"Music.exe".into(),true)).collect();
        sessions.push((1,"Music.exe".into(),false));
        let (wanted,waiting)=choose_auto_apps(sessions,&[1,2,3,4],&Default::default());
        assert_eq!(wanted.len(),9);
        assert!(waiting.is_empty());
    }
    #[test] fn parent_loopback_does_not_double_mix_children() {
        let parents=[(2,1),(3,2)].into_iter().collect();
        let (wanted,_)=choose_auto_apps(vec![(1,"Browser".into(),false),(3,"Audio".into(),true)],&[],&parents);
        assert_eq!(wanted,vec![(1,"Browser".into())]);
    }
    #[test] fn audible_process_gets_priority_when_full() {
        let mut sessions: Vec<_> = (1..=16).map(|pid|(pid,format!("App{pid}"),false)).collect();
        sessions.push((17,"Game".into(),true));
        let (wanted,waiting)=choose_auto_apps(sessions,&[],&Default::default());
        assert_eq!(wanted[0].0,17);
        assert_eq!(waiting,vec!["App16"]);
    }
    #[test] fn exact_duration_plan() {
        let segments:Vec<_>=(0..35).map(|i|Segment{index:i,start:i as f64*2.0,end:(i+1) as f64*2.0}).collect();
        assert_eq!(exact_clip_plan(&segments,70.7,15,0),Some((28,56.0,15)));
        assert_eq!(exact_clip_plan(&segments,70.7,60,5),Some((6,12.0,65)));
        assert_eq!(exact_clip_plan(&segments[..2],4.5,60,0),Some((0,0.0,5)));
    }
    #[test] fn additional_bindings() {
        let primary=hotkey("F10").unwrap();
        let b=replay_bindings(primary,60,"F8=15;F9=30;F11=120").unwrap();
        assert_eq!(b.len(),4);assert_eq!(b[3].1,120);
        assert!(replay_bindings(primary,60,"F10=15").is_err());
        assert!(replay_bindings(primary,60,"Ctrl+Shift+F11=30").is_err());
        assert!(replay_bindings(primary,60,"F9=0").is_err());
    }
    #[test] fn hotkeys() {
        assert_eq!(hotkey("Ctrl+Shift+F10").unwrap(),Hotkey { modifiers:6,key:0x79 });
        assert_eq!(hotkey("F10").unwrap(), Hotkey { modifiers:0,key:0x79 });
        assert!(hotkey("A").is_err());
        assert!(hotkey("1").is_err());
        assert!(hotkey("Ctrl+A+B").is_err());
        assert!(hotkey("Ctrl+Ctrl+A").is_err());
        assert!(hotkey("Alt+F12").is_err());
    }
    #[test] fn pcm_packets_ignore_callback_jitter() {
        let packets = [(480,480),(1010,480),(1400,480),(1920,480)];
        assert_eq!(packet_starts(&packets,48000),vec![0,480,960,1440]);
    }
    #[test] fn pcm_packets_preserve_long_silence() {
        let packets = [(480,480),(960,480),(12000,480),(12480,480)];
        assert_eq!(packet_starts(&packets,48000),vec![0,480,11520,12000]);
    }
    #[test]
    fn rolling_list_only_returns_new_complete_segments_in_order() {
        let csv="part-000000010.mp4,20,22\r\npart-000000011.mp4,22,24\npart-000000012.mp4,24,26\npart-000000013.mp4,26,2";
        assert_eq!(newly_closed(csv, None).len(), 3);
        assert_eq!(newly_closed(csv, Some(10)).iter().map(|part|part.index).collect::<Vec<_>>(), vec![11,12]);
        assert!(newly_closed(csv, Some(12)).is_empty());
        assert!(newly_closed("part-000000011.mp4,22,24", None).is_empty());
        assert_eq!(newly_closed(&format!("{csv}8\n"), Some(12))[0].index, 13);
    }
    #[test] fn closed_segments() {
        assert!(parse_row("part-000000001.mp4,2.000,4.000").is_some());
        assert!(parse_row("part-000000001.mp4,2.000,NaN").is_none());
        assert!(parse_row("../part-000000001.mp4,2,4").is_none());
        let rows: Vec<_> = (0..20).map(|i| Segment { index:i,start:i as f64*2.0,end:(i+1) as f64*2.0 }).collect();
        assert_eq!(select_window(&rows,30).len(),15);
        assert_eq!(select_window(&rows,15).len(),8);
        assert_eq!(select_window(&rows,120).len(),20);
        let long: Vec<_> = (0..700).map(|i| Segment { index:i,start:i as f64*2.0,end:(i+1) as f64*2.0 }).collect();
        assert_eq!(select_window(&long,1200).len(),600);
    }
}
