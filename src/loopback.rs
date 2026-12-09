use super::{run, Result};
use cpal::traits::{DeviceTrait, HostTrait, StreamTrait};
use std::{fs::{self, File}, io::{BufWriter, Write}, path::Path, sync::{Arc, Mutex, atomic::{AtomicBool, Ordering}}, time::{SystemTime, UNIX_EPOCH}};

pub fn record(cmd: &[String], output: &str) -> Result<()> {
    if Path::new(output).exists() { return Err("Output exists; use a new filename.".into()); }
    let host = cpal::default_host();
    let device = host.default_output_device().ok_or("No default audio playback device")?;
    let supported = device.default_output_config().map_err(|e| e.to_string())?;
    let format = supported.sample_format();
    let pcm = match format {
        cpal::SampleFormat::F32 => "f32le",
        cpal::SampleFormat::I16 => "s16le",
        cpal::SampleFormat::I32 => "s32le",
        _ => return Err(format!("Unsupported playback sample format: {format:?}")),
    };
    let config = supported.config();
    let id = SystemTime::now().duration_since(UNIX_EPOCH).map_err(|e| e.to_string())?.as_nanos();
    let folder = std::env::temp_dir().join(format!("goopclip-{}-{id}", std::process::id()));
    fs::create_dir(&folder).map_err(|e| e.to_string())?;
    let raw = folder.join("audio.pcm");
    let video = folder.join("video.mp4");
    let result = (|| {
        let writer = Arc::new(Mutex::new(BufWriter::new(File::create(&raw).map_err(|e| e.to_string())?)));
        let failed = Arc::new(AtomicBool::new(false));
        let w = writer.clone();
        let f = failed.clone();
        let err = failed.clone();
        let stream = device.build_input_stream_raw(&config, format, move |data, _| {
            if let Ok(mut out) = w.lock() {
                if out.write_all(data.bytes()).is_err() { f.store(true, Ordering::Relaxed); }
            } else { f.store(true, Ordering::Relaxed); }
        }, move |e| { eprintln!("Audio capture: {e}"); err.store(true, Ordering::Relaxed); }, None)
            .map_err(|e| e.to_string())?;
        println!("System audio: {}", device.name().unwrap_or_else(|_| "default output".into()));
        // Optional microphone: separate capture stream, mixed after recording.
        let mic_name = std::env::var("GOOPCLIP_MIC").ok();
        let mic_raw = folder.join("mic.pcm");
        let mic = if let Some(name) = mic_name.as_deref() {
            let input = if name == "default" {
                host.default_input_device().ok_or("No default microphone")?
            } else {
                host.input_devices().map_err(|e| e.to_string())?
                    .find(|d| d.name().ok().as_deref() == Some(name))
                    .ok_or_else(|| format!("Microphone not found: {name}"))?
            };
            let supported = input.default_input_config().map_err(|e| e.to_string())?;
            let fmt = supported.sample_format();
            let encoding = match fmt {
                cpal::SampleFormat::F32 => "f32le",
                cpal::SampleFormat::I16 => "s16le",
                cpal::SampleFormat::I32 => "s32le",
                _ => return Err(format!("Unsupported microphone sample format: {fmt:?}")),
            };
            let cfg = supported.config();
            let writer = Arc::new(Mutex::new(BufWriter::new(File::create(&mic_raw).map_err(|e| e.to_string())?)));
            let w = writer.clone();
            let f = failed.clone();
            let err = failed.clone();
            let mic_stream = input.build_input_stream_raw(&cfg, fmt, move |data, _| {
                if let Ok(mut out) = w.lock() {
                    if out.write_all(data.bytes()).is_err() { f.store(true, Ordering::Relaxed); }
                } else { f.store(true, Ordering::Relaxed); }
            }, move |e| { eprintln!("Microphone capture: {e}"); err.store(true, Ordering::Relaxed); }, None)
                .map_err(|e| e.to_string())?;
            println!("Microphone: {}", input.name().unwrap_or_else(|_| name.into()));
            Some((mic_stream, writer, encoding, cfg))
        } else { None };
        stream.play().map_err(|e| e.to_string())?;
        if let Some((ref mic_stream, ..)) = mic { mic_stream.play().map_err(|e| e.to_string())?; }
        let mut capture = cmd.to_vec();
        *capture.last_mut().ok_or("Missing recording filename")? = video.to_string_lossy().into_owned();
        let capture_result = run(&capture);
        drop(stream);
        let mic_config = if let Some((mic_stream, mic_writer, encoding, cfg)) = mic {
            drop(mic_stream);
            mic_writer.lock().map_err(|_| "Microphone buffer poisoned")?.flush().map_err(|e| e.to_string())?;
            Some((encoding, cfg))
        } else { None };
        writer.lock().map_err(|_| "Audio buffer poisoned")?.flush().map_err(|e| e.to_string())?;
        drop(writer);
        capture_result?;
        if failed.load(Ordering::Relaxed) || fs::metadata(&raw).map_err(|e| e.to_string())?.len() == 0 {
            return Err("No reliable system audio captured.".into());
        }
        let mut mux = vec!["-hide_banner".into(), "-n".into(), "-i".into(), video.to_string_lossy().into_owned(),
            "-f".into(), pcm.into(), "-ar".into(), config.sample_rate.0.to_string(),
            "-ac".into(), config.channels.to_string(), "-i".into(), raw.to_string_lossy().into_owned(),
        ];
        if let Some((encoding, cfg)) = mic_config {
            if fs::metadata(&mic_raw).map_err(|e| e.to_string())?.len() == 0 {
                return Err("No microphone samples captured.".into());
            }
            mux.extend(["-f".into(), encoding.into(), "-ar".into(), cfg.sample_rate.0.to_string(),
                "-ac".into(), cfg.channels.to_string(), "-i".into(), mic_raw.to_string_lossy().into_owned(),
                "-filter_complex".into(), "[1:a]aformat=sample_rates=48000:channel_layouts=stereo[sys];[2:a]aformat=sample_rates=48000:channel_layouts=stereo[mic];[sys][mic]amix=inputs=2:duration=longest:normalize=0,alimiter=limit=0.95,apad[mix]".into(),
                "-map".into(), "0:v:0".into(), "-map".into(), "[mix]".into()]);
        } else {
            mux.extend(["-map".into(), "0:v:0".into(), "-map".into(), "1:a:0".into(), "-af".into(), "apad".into()]);
        }
        mux.extend(["-c:v".into(), "copy".into(), "-c:a".into(), "aac".into(), "-b:a".into(), "192k".into(),
            "-shortest".into(), "-movflags".into(), "+faststart".into(), output.into()]);
        run(&mux)
    })();
    if result.is_ok() { let _ = fs::remove_dir_all(&folder); }
    else { eprintln!("Diagnostic files retained in {}", folder.display()); }
    result
}
