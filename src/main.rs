use std::{env, fs, path::{Path, PathBuf}, process::{Command, ExitCode}};

const APP_NAME: &str = "GoopClip";
type Result<T> = std::result::Result<T, String>;

fn number(s: &str, min: u32, max: u32) -> Result<u32> {
    s.parse::<u32>().ok().filter(|n| (min..=max).contains(n))
        .ok_or_else(|| format!("Expected a number between {min} and {max}: {s}"))
}
fn run(args: &[String]) -> Result<()> {
    let status = Command::new("ffmpeg").args(args).status()
        .map_err(|e| format!("Cannot launch ffmpeg: {e}"))?;
    if status.success() { Ok(()) } else { Err(format!("FFmpeg failed: {status}")) }
}
// Encoder selection is shared by replay and export. Keep the validated NVENC default.
fn encoder() -> Result<&'static str> {
    match env::var("GOOPCLIP_ENCODER").as_deref() {
        Ok("h264_amf") => Ok("h264_amf"),
        Ok("h264_qsv") => Ok("h264_qsv"),
        Ok("libx264") => Ok("libx264"),
        Ok("h264_nvenc") | Err(_) => Ok("h264_nvenc"),
        _ => Err("Unknown video encoder".into()),
    }
}
fn encoder_probe() -> Result<()> {
    for name in ["h264_nvenc","h264_amf","h264_qsv","libx264"] {
        use std::process::Stdio;
        use std::time::{Duration, Instant};
        let mut command = Command::new("ffmpeg");
        #[cfg(windows)]
        {
            use std::os::windows::process::CommandExt;
            command.creation_flags(0x08000000);
        }
        let mut child = command.args(["-hide_banner","-loglevel","error","-nostdin",
            "-f","lavfi","-i","color=size=640x360:rate=30","-frames:v","3",
            "-pix_fmt","nv12","-c:v",name,"-f","null","-"])
            .stdin(Stdio::null()).stdout(Stdio::null()).stderr(Stdio::null())
            .spawn().map_err(|e| format!("Cannot launch ffmpeg: {e}"))?;
        let start = Instant::now();
        let available = loop {
            match child.try_wait() {
                Ok(Some(status)) => break status.success(),
                Ok(None) if start.elapsed() < Duration::from_secs(8) => std::thread::sleep(Duration::from_millis(50)),
                _ => { let _ = child.kill(); let _ = child.wait(); break false; }
            }
        };
        println!("{name}|{}", if available {"available"} else {"unavailable"});
    }
    Ok(())
}
fn scale(height: u32) -> String {
    format!("scale=-2:{height}")
}
fn record(args: &[String]) -> Result<()> {
    if !cfg!(windows) { return Err("Desktop recording requires Windows.".into()); }
    if !(5..=7).contains(&args.len()) { return Err("record <output.mp4> <native|height> <fps> <Mbps> <seconds> [monitor index] [audio device]".into()); }
    let height = if args[1] == "native" { None } else { Some(number(&args[1], 360, 2160)?) };
    let fps = number(&args[2], 30, 240)?;
    if fps > 120 { eprintln!("Experimental high-FPS recording: performance and frame delivery are not guaranteed."); }
    let mbps = number(&args[3], 1, 100)?;
    let seconds = number(&args[4], 1, 600)?;
    let monitor = match args.get(5) { Some(v) => number(v, 0, 31)?, None => 0 };
    let backend = env::var("GOOPCLIP_CAPTURE").unwrap_or_else(|_| "wgc".into());
    let capture_fps = match env::var("GOOPCLIP_CAPTURE_FPS") {
        Ok(value) => number(&value, fps, 240)?,
        Err(_) => (fps * 2).min(240),
    };
    let mut graph = match backend.as_str() {
        "dxgi" => format!("ddagrab=output_idx={monitor}:framerate={fps}"),
        "dxgi-fresh" => format!("ddagrab=output_idx={monitor}:framerate={fps}:dup_frames=0"),
        "wgc" => format!("gfxcapture=monitor_idx={monitor}:max_framerate={capture_fps},fps={fps}"),
        _ => return Err("GOOPCLIP_CAPTURE must be dxgi, dxgi-fresh or wgc".into()),
    };
    // Native capture keeps D3D11 surfaces on the GPU for NVENC.
    // Resizing currently uses CPU filters; native is recommended for testing.
    if let Some(h) = height { graph.push_str(&format!(",hwdownload,format=bgra,scale=-2:{h},format=yuv420p")); }
    let mut cmd = vec!["-hide_banner".into(), "-n".into(), "-f".into(), "lavfi".into(), "-i".into(), graph];
    if let Some(device) = args.get(6).filter(|d| d.as_str() != "system") {
        cmd.extend(["-thread_queue_size".into(), "128".into(), "-f".into(), "dshow".into(),
            "-i".into(), format!("audio={device}"), "-map".into(), "0:v:0".into(),
            "-map".into(), "1:a:0".into(), "-c:a".into(), "aac".into(), "-b:a".into(), "160k".into()]);
    }
    cmd.extend(["-t".into(), seconds.to_string(), "-c:v".into(), "h264_nvenc".into(),
        "-preset".into(), "p1".into(), "-bf".into(), "0".into(), "-rc-lookahead".into(), "0".into(), "-r".into(), fps.to_string(), "-fps_mode".into(), "cfr".into(), "-b:v".into(), format!("{mbps}M"),
        "-movflags".into(), "+faststart".into(), args[0].clone()]);
    if args.get(6).map(String::as_str) == Some("system") {
        #[cfg(windows)]
        { return loopback::record(&cmd, &args[0]); }
        #[cfg(not(windows))]
        { return Err("System audio requires Windows.".into()); }
    }
    run(&cmd)
}
#[cfg(windows)]
mod loopback;
mod replay;
fn duration(path: &Path) -> Result<f64> {
    let out = Command::new("ffprobe").args(["-v","error","-show_entries","format=duration",
        "-of","default=noprint_wrappers=1:nokey=1"]).arg(path).output()
        .map_err(|e| format!("Cannot launch ffprobe: {e}"))?;
    if !out.status.success() { return Err("Cannot read clip duration.".into()); }
    String::from_utf8_lossy(&out.stdout).trim().parse::<f64>().ok()
        .filter(|v| v.is_finite() && *v > 0.0).ok_or_else(|| "Invalid duration.".into())
}
fn video_bitrate(bytes: u64, seconds: f64) -> Result<u64> {
    let total = (bytes as f64 * 8.0 * 0.94 / seconds) as u64;
    total.checked_sub(96_000).filter(|v| *v >= 50_000)
        .ok_or_else(|| "Target too small; trim the clip or increase its file limit.".into())
}
fn export(args: &[String]) -> Result<()> {
    if args.len() != 5 && args.len() != 7 { return Err("export <input> <output.mp4> <max MB> <height> <fps> [start end]".into()); }
    let source = Path::new(&args[0]);
    let dest = Path::new(&args[1]);
    if dest.exists() { return Err("Output already exists; choose a different filename.".into()); }
    let cap = u64::from(number(&args[2], 1, 1000)?) * 1_000_000;
    let height = number(&args[3], 360, 2160)?;
    let fps = number(&args[4], 1, 120)?;
    let full = duration(source)?;
    let (start, length) = if args.len() == 7 {
        let start = args[5].parse::<f64>().map_err(|_| "Invalid trim start")?;
        let end = args[6].parse::<f64>().map_err(|_| "Invalid trim end")?;
        if !start.is_finite() || !end.is_finite() || start < 0.0 || end.min(full) <= start {
            return Err("Empty or invalid export range".into());
        }
        (start, end.min(full) - start)
    } else { (0.0, full) };
    let edits = env::var("GOOPCLIP_EDIT_VIDEO").ok();
    let length = if edits.is_some() {
        let kept = env::var("GOOPCLIP_EDIT_LENGTH").ok().and_then(|s| s.parse::<f64>().ok())
            .filter(|n| n.is_finite() && *n > 0.0 && *n <= full + 1.0)
            .ok_or("Invalid edited duration")?;
        if args.len() != 5 { return Err("Cannot combine edit timeline and input seek".into()); }
        kept
    } else { length };
    let mut bitrate = video_bitrate(cap, length)?;
    let temp = PathBuf::from(format!("{}.goopclip-{}.mp4", dest.display(), std::process::id()));
    if temp.exists() { return Err("Temporary output already exists.".into()); }
    for attempt in 1..=4 {
        println!("export_attempt={attempt}");
        let mut cmd = vec!["-hide_banner".into(), "-nostdin".into(), "-nostats".into(), "-progress".into(), "pipe:1".into(), "-n".into()];
        if args.len() == 7 { cmd.extend(["-ss".into(), start.to_string()]); }
        cmd.extend(["-i".into(), args[0].clone()]);
        if args.len() == 7 || edits.is_some() { cmd.extend(["-t".into(), length.to_string()]); }
        cmd.extend(["-map".into(),"0:v:0".into()]);
        if let Ok(mix)=env::var("GOOPCLIP_MIX_FILTER") {
            cmd.extend(["-filter_complex".into(),mix,"-map".into(),"[mix]".into()]);
        } else {cmd.extend(["-map".into(),"0:a:0?".into()]);}
        let enc = match env::var("GOOPCLIP_EXPORT_CODEC").as_deref() { Ok("hevc_nvenc") => "hevc_nvenc", Ok("av1_nvenc") => "av1_nvenc", _ => encoder()? };
        let preset = match enc { "h264_nvenc" | "hevc_nvenc" | "av1_nvenc" => ["-preset","p2"], "h264_amf" => ["-quality","speed"], "h264_qsv" => ["-preset","veryfast"], _ => ["-preset","veryfast"] };
        cmd.extend(preset.into_iter().map(String::from));
        cmd.extend([
            "-vf".into(), match &edits {
                Some(graph) => format!("{graph},fps={fps},{}",scale(height)),
                None => format!("fps={fps},{}",scale(height)),
            },
            "-c:v".into(), enc.into(), "-b:v".into(), bitrate.to_string(),
            "-pix_fmt".into(), "yuv420p".into(), "-c:a".into(), "aac".into(),
            "-b:a".into(), "96k".into(), "-movflags".into(), "+faststart".into(),
            temp.to_string_lossy().into_owned()]);
        let result = run(&cmd);
        if let Err(e) = result { let _ = fs::remove_file(&temp); return Err(e); }
        let size = fs::metadata(&temp).map_err(|e| e.to_string())?.len();
        if size < cap {
            // Hard link publishes atomically without overwriting an existing destination.
            let result = fs::hard_link(&temp, dest).map_err(|e| e.to_string());
            let _ = fs::remove_file(&temp);
            result?;
            println!("Exported {:.2} MB: {}", size as f64 / 1e6, dest.display());
            return Ok(());
        }
        fs::remove_file(&temp).map_err(|e| e.to_string())?;
        bitrate = ((bitrate as f64 * cap as f64 / size as f64 * 0.9) as u64).max(50_000);
    }
    Err("Could not meet file size limit; try lower resolution or a shorter clip.".into())
}
fn main() -> ExitCode {
    let args: Vec<String> = env::args().skip(1).collect();
    let result = match args.first().map(String::as_str) {
        #[cfg(windows)]
        Some("desktop-audio-sessions") => (|| -> Result<()> {
            use wasapi::{initialize_mta,DeviceEnumerator,Direction,SessionState};
            initialize_mta().ok().map_err(|e| e.to_string())?;
            let enumerator=DeviceEnumerator::new().map_err(|e|e.to_string())?;
            let devices=enumerator.get_device_collection(Direction::Render).map_err(|e|e.to_string())?;
            for device in &devices {
                let Ok(device)=device else {continue};
                let Ok(manager)=device.get_iaudiosessionmanager() else {continue};
                let Ok(sessions)=manager.get_audiosessionenumerator() else {continue};
                for control in &sessions {
                    let Ok(control)=control else {continue};
                    if !matches!(control.get_state(),Ok(SessionState::Active)){continue}
                    if let Ok(pid)=control.get_process_id(){
                        let peak=control.get_audiometerinformation().and_then(|m|m.get_peak_value()).unwrap_or(0.0);
                        if pid>0 {println!("{pid}|{peak:.4}");}
                    }
                }
            }
            Ok(())
        })(),
        #[cfg(windows)]
        Some("desktop-devices") => {
            use cpal::traits::{DeviceTrait,HostTrait};
            let host=cpal::default_host();
            if let Ok(devices)=host.input_devices(){ for device in devices { if let Ok(name)=device.name(){ println!("mic|{name}"); } } }
            if let Ok(devices)=host.output_devices(){ for device in devices { if let Ok(name)=device.name(){ println!("out|{name}"); } } }
            Ok(())
        }
        Some("record") => record(&args[1..]),
        Some("replay") => replay::command(&args[1..]),
        Some("recover-recording") => replay::recover_command(&args[1..]),
        Some("export") => export(&args[1..]),
        Some("audio-devices") => run(&["-hide_banner".into(), "-list_devices".into(), "true".into(), "-f".into(), "dshow".into(), "-i".into(), "dummy".into()]),
        Some("encoder-probe") => encoder_probe(),
        Some("check") => run(&["-hide_banner".into(), "-encoders".into()]),
        _ => { println!("{APP_NAME} 0.1 prototype\ncheck\nrecord <output.mp4> <native|height> <fps> <Mbps> <seconds> [monitor index] [audio device]\nreplay <clip directory> <native|height> <fps> <Mbps> <seconds:15-1200> [hotkey] [monitor index]\naudio-devices\nexport <input> <output.mp4> <max MB> <height> <fps>"); Ok(()) }
    };
    match result { Ok(()) => ExitCode::SUCCESS, Err(e) => { eprintln!("{e}"); ExitCode::FAILURE } }
}
#[cfg(test)]
mod tests {
    use super::*;
    #[test] fn bitrate_budget() { assert_eq!(video_bitrate(10_000_000, 60.0).unwrap(), 1_157_333); }
    #[test] fn impossible_budget() { assert!(video_bitrate(1_000_000, 600.0).is_err()); }
    #[test] fn range_validation() { assert!(number("241",30,240).is_err()); assert_eq!(number("240",30,240).unwrap(),240); }
}
