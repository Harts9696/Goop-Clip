# GoopClip prototype — Windows smoke tests

Install Rust with MSVC Build Tools and FFmpeg (Gyan.FFmpeg).
Run from the repository directory:

```powershell
cargo test
cargo build --release
cargo run --release -- record dxgi-test.mp4 native 60 25 20 0
cargo run --release -- export dxgi-test.mp4 dxgi-share.mp4 10 720 30
```

DXGI monitor index defaults to 0 (normally primary); try 1 or 2 with a different output filename if needed. These indices are not necessarily Windows display numbers.
Native resolution avoids downloading the GPU frames for resizing. Numeric heights still use CPU resizing in this prototype.
Use a non-sensitive screen for tests. If the capture fails, send FFmpeg's error output.

## Optional audio test
```powershell
cargo run --release -- audio-devices
```
DirectShow may exit nonzero after listing devices. If a Stereo Mix or playback loopback device exists, use its exact name as the final argument to record. A microphone alone does not capture Discord playback. Native WASAPI loopback and separate tracks remain planned.

## Limitations
This is a CLI prototype. Replay buffer, hotkeys, native audio loopback, GUI, drag-and-drop and performance benchmarks remain outstanding. Windows capture changes require hardware testing.
