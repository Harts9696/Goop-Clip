# GoopClip — project status and handoff

## Goal
A lightweight Windows game clipping application written in Rust, with an independently configurable display name (currently GoopClip), low resource use, local clips, configurable capture resolution (360p–4K), 30/60/120 FPS, and export compression to a user-selected maximum file size for Discord sharing without Nitro. Preserve original clips. Eventually support drag-and-drop of compressed exports directly into Discord. Original dark/green UI direction.

## Working baseline (user-confirmed)
Windows 11, RTX 4070 Super, 240 Hz primary monitor, three monitors, HyperX QuadCast S. Rust/MSVC toolchain and FFmpeg installed. CLI prototype records only primary monitor (index 0), gameplay feels smooth, game and Discord friends' audio works. Test 9 video was fantastic/smooth; Test 10 microphone worked great. User noticed keyboard/mouse clicks in mic; optional noise suppression is a future enhancement, not a prerequisite for replay work. Exact A/V sync, long recordings, resource measurements, other monitors/resolutions and other PCs still need validation.

Known best video configuration: Windows Graphics Capture (FFmpeg gfxcapture), capture cap 240 FPS, output 120 FPS, native resolution, 40 Mbps H.264 NVENC, preset p1, no B frames/lookahead, fps filter for pacing. Capture cap is not guaranteed actual delivered FPS. Test 8 (240 capture / 60 output / 25 Mbps) was much better than legacy methods but had a few stutters. Test 9 (240/120/40) was smooth. Do not assume every resolution/FPS is equally validated.

Reproduction in PowerShell from repo:
```powershell
git pull
cargo test
cargo build --release
$env:GOOPCLIP_CAPTURE = "wgc"
$env:GOOPCLIP_CAPTURE_FPS = "240"
$env:GOOPCLIP_MIC = "Microphone (HyperX QuadCast S)"
cargo run --release -- record test11.mp4 native 120 40 20 0 system
ii test11.mp4
```
Use a unique output filename. Microphone env var can be "default" or exact input name; unset it to disable microphone. System audio uses default playback device; mic is optional.

## Architecture today
- src/main.rs: CLI record, export, audio-devices, check; configurable capture backend and capture cap via environment variables. WGC is default, defaults to twice output rate capped at 240. Primary index 0. Native capture keeps GPU surfaces for NVENC; explicit resolution currently uses CPU download/scaling, not yet performance validated.
- src/loopback.rs: Windows CPAL 0.15.3 WASAPI loopback plus optional separate microphone capture; PCM temporary files mixed with FFmpeg after recording, limiter and AAC, video stream copied. No microphone noise suppression yet. Audio timing uses independent streams without precise shared timestamps; synchronization, silence/gaps, and drift need further validation. Diagnostic temp files retained on failure.
- Export: size-budget calculation and retry, H.264 NVENC/AAC, original preserved, explicit max MB, output height and FPS. Prototype reported working; test exact Discord upload cap as user-selected value, not a hardcoded permanent platform limit.
- Standard recording priorities 30/60/120 FPS; experimental 240 FPS accepted with warning (untested, low priority), no optimization effort until core features completed.
- No instant replay, global hotkey, GUI, clip browser, or drag/drop yet. App name currently a constant, eventual branding configurable. No claims of measured memory overhead.

## Avoid repeating failed experiments
Original GDI capture recorded all three screens and made gameplay feel like 60 FPS. DXGI ddagrab fixed monitor selection and gameplay impact but produced very choppy recordings at 60 or 120. Fresh-frame DXGI still inferior to WGC. A lavfi input thread_queue_size option caused FFmpeg option parsing failure and was removed. DirectShow device listing found microphones but not playback loopback; CPAL fixed that. Do not change working WGC/NVENC settings without a reason and controlled test.

## Roadmap (in priority order)
1. Instant replay buffer and global configurable save hotkey (15/30/60/120 seconds). Design bounded memory/disk, avoid raw frame retention, save recent encoded data without interrupting capture, handle keyframes, audio synchronization, cleanup and failure gracefully. Keep existing record command intact and test on Windows. Consider encoded rolling segments with explicit retention and robust muxing; don't assume the current post-mux audio design supports continuous replay unchanged.
2. Lightweight native desktop GUI, settings for monitor, resolution, FPS, bitrate, buffer duration, hotkey, audio devices, configurable app name. Main priority low RAM/CPU/GPU impact. 240 FPS explicitly experimental, not a focus.
3. Clip library, playback, trimming, separate original/export lifecycle.
4. Compression target in MB and drag-and-drop into Discord.
5. Optional mic-only noise suppression (keyboard and mouse clicks), adjustable microphone/system volumes; consider separate editable tracks plus compatible mixed output. Keep suppression opt-in and avoid modifying game/Discord audio.
6. Performance measurements, stability, wider hardware compatibility, installer.

## Handoff notes
Repository Harts9696/Goop-Clip, main branch. Last functional milestones: WGC pacing commit 97fc5874902f36176a311d24b88314ad0d57f9d4; mic mix commit 3262cf5a2364e4788624efb97bc1bf7be6e8db2b; experimental 240 FPS commit e4d001b89ed7eab0c692358d2329a1e59b794803. User tests Windows locally; don't claim Windows runtime testing from a non-Windows environment. Read actual repo code before edits. Provide concise PowerShell commands and push authorized updates to repository; preserve confirmed baseline.
