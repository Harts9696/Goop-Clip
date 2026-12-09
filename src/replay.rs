use super::{number, Result};
use std::env;
#[cfg(windows)]
use std::{fs, path::{Path, PathBuf}, process::{Command, Stdio}, time::{Duration, Instant, SystemTime, UNIX_EPOCH}};

const HELP: &str = "replay <clip directory> <native|height> <fps> <Mbps> <15|30|60|120> [hotkey] [monitor index]";
const SEGMENT: u32 = 2;

#[derive(Debug, PartialEq)]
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
            if key.is_some() || code.is_none() { return Err("Use one letter, digit or F1-F11 with modifiers".into()); }
            key = code;
        }
    }
    if modifiers == 0 { return Err("Hotkey needs at least one modifier".into()); }
    Ok(Hotkey { modifiers, key: key.ok_or("Missing hotkey key")? })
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
fn select_window(segments: &[Segment], seconds: u32) -> &[Segment] {
    let Some(last) = segments.last() else { return segments; };
    let cutoff = last.end - f64::from(seconds);
    let start = segments.iter().position(|s| s.end > cutoff).unwrap_or(segments.len()-1);
    &segments[start..]
}

pub fn command(args: &[String]) -> Result<()> {
    if !cfg!(windows) { return Err("Replay requires Windows.".into()); }
    if !(5..=7).contains(&args.len()) { return Err(HELP.into()); }
    let height = if args[1] == "native" { None } else { Some(number(&args[1], 360, 2160)?) };
    let fps = number(&args[2], 30, 120)?;
    let mbps = number(&args[3], 1, 100)?;
    let seconds = number(&args[4], 15, 120)?;
    if ![15,30,60,120].contains(&seconds) { return Err("Replay duration must be 15, 30, 60 or 120 seconds".into()); }
    let key = hotkey(args.get(5).map(String::as_str).unwrap_or("Ctrl+Shift+F10"))?;
    if key == (Hotkey { modifiers: 6, key: 0x7a }) { return Err("Ctrl+Shift+F11 is reserved for stopping replay".into()); }
    let monitor = args.get(6).map(|v| number(v,0,31)).transpose()?.unwrap_or(0);
    let cap = match env::var("GOOPCLIP_CAPTURE_FPS") { Ok(v) => number(&v,fps,240)?, Err(_) => (fps*2).min(240) };
    let mut graph = format!("gfxcapture=monitor_idx={monitor}:max_framerate={cap},fps={fps}");
    if let Some(h) = height { graph.push_str(&format!(",hwdownload,format=bgra,scale=-2:{h},format=yuv420p")); }
    #[cfg(windows)]
    { windows::capture(Path::new(&args[0]), graph, fps, mbps, seconds, key) }
    #[cfg(not(windows))]
    { let _ = (graph, mbps, seconds, key); Err("Replay requires Windows.".into()) }
}

#[cfg(windows)]
mod windows {
    use super::*;
    use cpal::traits::{DeviceTrait, HostTrait, StreamTrait};
    use std::{collections::VecDeque, io::Write, sync::{Arc, Mutex, atomic::{AtomicBool, Ordering}}, thread};

    // RegisterHotKey uses the OS message queue; no keyboard hook or busy polling.
    #[repr(C)]
    struct Msg { hwnd: isize, message: u32, wparam: usize, lparam: isize, time: u32, x: i32, y: i32, private: u32 }
    #[link(name="user32")]
    extern "system" {
        fn RegisterHotKey(hwnd: isize, id: i32, modifiers: u32, vk: u32) -> i32;
        fn UnregisterHotKey(hwnd: isize, id: i32) -> i32;
        fn PeekMessageW(msg: *mut Msg, hwnd: isize, min: u32, max: u32, remove: u32) -> i32;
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

    #[derive(Clone)]
    struct Chunk { end: Instant, bytes: Arc<[u8]> }
    struct Ring { chunks: VecDeque<Chunk>, bytes: usize }
    struct Audio {
        _stream: cpal::Stream,
        ring: Arc<Mutex<Ring>>,
        failed: Arc<AtomicBool>,
        encoding: &'static str,
        rate: u32,
        channels: u16,
        frame_bytes: usize,
    }
    struct Snapshot { encoding: &'static str, rate: u32, channels: u16, frame_bytes: usize, start: Instant, frames: usize, chunks: Vec<Chunk> }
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
            let ring = Arc::new(Mutex::new(Ring { chunks: VecDeque::new(), bytes: 0 }));
            let failed = Arc::new(AtomicBool::new(false));
            let r = ring.clone();
            let error = failed.clone();
            let callback_error = failed.clone();
            let stream = device.build_input_stream_raw(&cfg, format, move |data, _| {
                let end = Instant::now();
                if let Ok(mut ring) = r.lock() {
                    let bytes = data.bytes();
                    if bytes.len() > max { callback_error.store(true,Ordering::Relaxed); return; }
                    ring.bytes += bytes.len();
                    ring.chunks.push_back(Chunk { end, bytes: Arc::from(bytes) });
                    while ring.bytes > max || ring.chunks.front().map(|c| end.duration_since(c.end) > Duration::from_secs(u64::from(seconds)+8)).unwrap_or(false) {
                        if let Some(old) = ring.chunks.pop_front() { ring.bytes -= old.bytes.len(); } else { break; }
                    }
                } else { callback_error.store(true,Ordering::Relaxed); }
            }, move |e| { eprintln!("Replay audio: {e}"); error.store(true,Ordering::Relaxed); }, None).map_err(|e| e.to_string())?;
            stream.play().map_err(|e| e.to_string())?;
            println!("Replay audio: {}", device.name().unwrap_or_default());
            Ok(Self { _stream: stream, ring, failed, encoding, rate, channels, frame_bytes })
        }
        fn snapshot(&self, end: Instant, length: f64) -> Result<Snapshot> {
            if self.failed.load(Ordering::Relaxed) { return Err("Replay audio stream failed".into()); }
            let start = end.checked_sub(Duration::from_secs_f64(length)).ok_or("Invalid audio window")?;
            let frames = (length*f64::from(self.rate)).round() as usize;
            let ring = self.ring.lock().map_err(|_| "Replay audio ring poisoned")?;
            let chunks = ring.chunks.iter().filter(|c| c.end >= start && c.end <= end + Duration::from_secs(1)).cloned().collect();
            Ok(Snapshot { encoding: self.encoding, rate: self.rate, channels: self.channels, frame_bytes: self.frame_bytes, start, frames, chunks })
        }
    }
    impl Snapshot {
        fn pcm(&self) -> Vec<u8> {
            let mut bytes = vec![0; self.frames*self.frame_bytes];
            // Approximate alignment using callback arrival times; gaps remain silent.
            for chunk in &self.chunks {
                let count = chunk.bytes.len()/self.frame_bytes;
                let offset = if chunk.end >= self.start { chunk.end.duration_since(self.start).as_secs_f64() } else { -self.start.duration_since(chunk.end).as_secs_f64() };
                let first = (offset*f64::from(self.rate)).round() as i64 - count as i64;
                let src = (-first).max(0) as usize;
                let dst = first.max(0) as usize;
                if src >= count || dst >= self.frames { continue; }
                let n = (count-src).min(self.frames-dst)*self.frame_bytes;
                bytes[dst*self.frame_bytes..dst*self.frame_bytes+n].copy_from_slice(&chunk.bytes[src*self.frame_bytes..src*self.frame_bytes+n]);
            }
            bytes
        }
    }
    fn open_audio(seconds: u32) -> Result<Vec<Audio>> {
        let host = cpal::default_host();
        let device = host.default_output_device().ok_or("No default playback device")?;
        let cfg = device.default_output_config().map_err(|e| e.to_string())?;
        let mut audio = vec![Audio::open(device,cfg,seconds)?];
        if let Ok(name) = env::var("GOOPCLIP_MIC") {
            let device = if name == "default" { host.default_input_device() } else {
                host.input_devices().map_err(|e| e.to_string())?.find(|d| d.name().ok().as_deref() == Some(name.as_str()))
            }.ok_or_else(|| format!("Microphone not found: {name}"))?;
            let cfg = device.default_input_config().map_err(|e| e.to_string())?;
            audio.push(Audio::open(device,cfg,seconds)?);
        }
        Ok(audio)
    }
    fn unique() -> Result<String> {
        Ok(format!("{}-{}",std::process::id(),SystemTime::now().duration_since(UNIX_EPOCH).map_err(|e| e.to_string())?.as_nanos()))
    }
    fn save(folder: &Path, output: PathBuf, segments: &[Segment], audio: Vec<Snapshot>, work: PathBuf) -> Result<()> {
        let list = segments.iter().map(|s| format!("file '{}'",segment_name(s.index))).collect::<Vec<_>>().join("\n");
        fs::write(work.join("concat.txt"),list).map_err(|e| e.to_string())?;
        let mut cmd = Command::new("ffmpeg");
        cmd.current_dir(&work).args(["-hide_banner","-loglevel","warning","-n","-f","concat","-safe","1","-i","concat.txt"]);
        for (i, a) in audio.iter().enumerate() {
            let name = format!("audio-{i}.pcm");
            fs::write(work.join(&name),a.pcm()).map_err(|e| e.to_string())?;
            cmd.args(["-f",a.encoding,"-ar",&a.rate.to_string(),"-ac",&a.channels.to_string(),"-i",&name]);
        }
        cmd.args(["-map","0:v:0"]);
        if audio.len() == 2 {
            cmd.args(["-filter_complex","[1:a]aformat=sample_rates=48000:channel_layouts=stereo[sys];[2:a]aformat=sample_rates=48000:channel_layouts=stereo[mic];[sys][mic]amix=inputs=2:duration=longest:normalize=0,alimiter=limit=0.95,apad[mix]","-map","[mix]"]);
        } else { cmd.args(["-map","1:a:0","-af","apad"]); }
        let temp = folder.join(format!("{}.tmp.mp4",unique()?));
        let status = cmd.args(["-c:v","copy","-c:a","aac","-b:a","192k","-shortest","-movflags","+faststart"]).arg(&temp).status().map_err(|e| e.to_string())?;
        if !status.success() { let _ = fs::remove_file(&temp); return Err(format!("Replay mux failed: {status}")); }
        let published = fs::hard_link(&temp,&output).map_err(|e| e.to_string());
        let _ = fs::remove_file(&temp);
        published?;
        println!("Saved {}", output.display());
        Ok(())
    }

    pub fn capture(output: &Path, graph: String, fps: u32, mbps: u32, seconds: u32, key: Hotkey) -> Result<()> {
        let _save = Registration::new(1,key)?;
        let _stop = Registration::new(2,Hotkey { modifiers:6,key:0x7a })?;
        fs::create_dir_all(output).map_err(|e| e.to_string())?;
        let output = fs::canonicalize(output).map_err(|e| e.to_string())?;
        let folder = output.join(format!(".goopclip-buffer-{}",unique()?));
        fs::create_dir(&folder).map_err(|e| e.to_string())?;
        let result = session(&folder,&output,graph,fps,mbps,seconds);
        if result.is_ok() { fs::remove_dir_all(&folder).map_err(|e| e.to_string())?; }
        else { eprintln!("Replay diagnostics retained in {}",folder.display()); }
        result
    }
    fn session(folder: &Path, output: &Path, graph: String, fps: u32, mbps: u32, seconds: u32) -> Result<()> {
        let audio = open_audio(seconds)?;
        let mut child = Command::new("ffmpeg").current_dir(folder).stdin(Stdio::piped())
            .args(["-hide_banner","-loglevel","warning","-n","-f","lavfi","-i",&graph,
                "-c:v","h264_nvenc","-preset","p1","-bf","0","-rc-lookahead","0",
                "-r",&fps.to_string(),"-fps_mode","cfr","-b:v",&format!("{mbps}M"),
                "-g",&(fps*SEGMENT).to_string(),"-forced-idr","1","-force_key_frames","expr:gte(t,n_forced*2)",
                "-f","segment","-segment_time","2","-segment_time_delta",&format!("{}",0.5/f64::from(fps)),
                "-reset_timestamps","1","-segment_list","closed.csv","-segment_list_type","csv",
                "-segment_list_size",&(seconds/SEGMENT+4).to_string(),"part-%09d.mp4"])
            .spawn().map_err(|e| e.to_string())?;
        println!("Replay buffering. Save with configured hotkey; stop with Ctrl+Shift+F11.");
        let mut worker: Option<thread::JoinHandle<()>> = None;
        let mut last_seen = None;
        let mut last_end = Instant::now();
        let mut retained = Vec::<Segment>::new();
        let result = (|| -> Result<()> {
            loop {
                if let Some(status) = child.try_wait().map_err(|e| e.to_string())? { return Err(format!("Replay encoder stopped: {status}")); }
                if worker.as_ref().map(|w| w.is_finished()).unwrap_or(false) {
                    if let Some(w) = worker.take() { w.join().map_err(|_| "Clip worker panicked")?; }
                }
                if let Ok(csv) = fs::read_to_string(folder.join("closed.csv")) {
                    // Segment muxer lists only completed files. Ignore an incomplete trailing row.
                    let rows: Vec<_> = csv.split_inclusive('\n').filter(|r| r.ends_with('\n')).filter_map(|r| parse_row(r.trim())).collect();
                    for segment in rows {
                        if last_seen.map(|n| segment.index > n).unwrap_or(true) {
                            last_seen = Some(segment.index);
                            last_end = Instant::now();
                            retained.push(segment);
                        }
                    }
                }
                if let Some(last) = retained.last() {
                    let cutoff = last.end - f64::from(seconds) - 4.0;
                    while retained.first().map(|s| s.end <= cutoff).unwrap_or(false) {
                        fs::remove_file(folder.join(segment_name(retained[0].index))).map_err(|e| e.to_string())?;
                        retained.remove(0);
                    }
                }
                // Guard against a stalled segment writer or unexpectedly large bitrate.
                let disk_limit = u64::from(mbps)*125_000*u64::from(seconds+12)*3 + 64_000_000;
                let mut disk = 0;
                for entry in fs::read_dir(folder).map_err(|e| e.to_string())? {
                    let entry = entry.map_err(|e| e.to_string())?;
                    if entry.file_name().to_string_lossy().starts_with("part-") {
                        disk += entry.metadata().map_err(|e| e.to_string())?.len();
                    }
                }
                if disk > disk_limit { return Err("Replay disk safety limit exceeded".into()); }
                while let Some(id) = next_key() {
                    if id == 2 { return Ok(()); }
                    if id != 1 { continue; }
                    if worker.is_some() { eprintln!("Previous clip still saving; try again shortly."); continue; }
                    let selected = select_window(&retained,seconds);
                    if selected.is_empty() { eprintln!("Replay warming up; try again in a few seconds."); continue; }
                    if selected.windows(2).any(|s| s[1].index != s[0].index+1) { eprintln!("Replay segment gap; wait for buffer to refill."); continue; }
                    let length = selected.last().unwrap().end - selected[0].start;
                    if length > f64::from(seconds+8) || last_end.elapsed() > Duration::from_secs(6) { eprintln!("Replay timing stalled; wait for fresh segments."); continue; }
                    let snapshot = match audio.iter().map(|a| a.snapshot(last_end,length)).collect::<Result<Vec<_>>>() {
                        Ok(a) => a, Err(e) => { eprintln!("{e}"); continue; }
                    };
                    let id = unique()?;
                    let work = folder.join(format!("save-{id}"));
                    fs::create_dir(&work).map_err(|e| e.to_string())?;
                    let linked = selected.iter().try_for_each(|s| {
                        let name = segment_name(s.index);
                        fs::hard_link(folder.join(&name),work.join(&name))
                    });
                    if let Err(e) = linked { let _ = fs::remove_dir_all(&work); eprintln!("Cannot snapshot replay: {e}"); continue; }
                    let segments = selected.to_vec();
                    let dest = output.join(format!("clip-{id}.mp4"));
                    let out = output.to_path_buf();
                    worker = Some(thread::spawn(move || {
                        if let Err(e) = save(&out,dest,&segments,snapshot,work.clone()) { eprintln!("Clip save failed: {e}"); }
                        if let Err(e) = fs::remove_dir_all(&work) { eprintln!("Clip scratch cleanup failed: {e}"); }
                    }));
                }
                thread::sleep(Duration::from_millis(100));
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
        if let Some(w) = worker { w.join().map_err(|_| "Clip worker panicked")?; }
        result
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test] fn hotkeys() {
        assert_eq!(hotkey("Ctrl+Shift+F10").unwrap(),Hotkey { modifiers:6,key:0x79 });
        assert!(hotkey("F10").is_err());
        assert!(hotkey("Ctrl+A+B").is_err());
        assert!(hotkey("Ctrl+Ctrl+A").is_err());
        assert!(hotkey("Alt+F12").is_err());
    }
    #[test] fn closed_segments() {
        assert!(parse_row("part-000000001.mp4,2.000,4.000").is_some());
        assert!(parse_row("part-000000001.mp4,2.000,NaN").is_none());
        assert!(parse_row("../part-000000001.mp4,2,4").is_none());
        let rows: Vec<_> = (0..20).map(|i| Segment { index:i,start:i as f64*2.0,end:(i+1) as f64*2.0 }).collect();
        assert_eq!(select_window(&rows,30).len(),15);
        assert_eq!(select_window(&rows,15).len(),8);
        assert_eq!(select_window(&rows,120).len(),20);
    }
}
