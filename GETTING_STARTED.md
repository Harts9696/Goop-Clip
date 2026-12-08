# GoopClip 0.1 — recording and export smoke test

This is a dependency-free Rust CLI prototype, not the final GUI or replay engine.
It invokes FFmpeg for desktop capture and NVIDIA hardware encoding. GDI desktop
capture is a temporary Windows compatibility path, not the planned low-overhead
Windows Graphics Capture/DXGI engine. It records video only; system audio,
microphone, background replay, hotkeys, library and drag/drop remain upcoming.
The display name is centralized in APP_NAME.

## Windows setup

Install an FFmpeg build with NVENC and ffprobe:
```powershell
winget install --id Gyan.FFmpeg -e
```
Reopen PowerShell and run:
```powershell
ffmpeg -version
ffprobe -version
cargo test
cargo run --release -- check
cargo run --release -- record test.mp4 1440 60 25 10
cargo run --release -- export test.mp4 share.mp4 10 720 30
```
Record captures the desktop (including visible private material) only while
explicitly running. Use a non-sensitive window for the first test. The recorded
file is never overwritten; the export is a separate H.264 MP4 checked against
the selected decimal MB limit. It may fail if that limit is too restrictive.
The export currently requires an NTFS or other hard-link-capable output filesystem.

## Next milestones
- Native GPU capture, audio, replay buffer and global hotkey.
- Native dark/green desktop UI, tray, library, player and editable display name.
- Trim controls, export progress, audio selection and Windows file drag/drop.
- Benchmark the complete application on actual gaming hardware.
