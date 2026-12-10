# GoopClip private tester candidate

This is an unsigned local beta candidate, not a public release. This installer contains the GoopClip application but no FFmpeg binaries. Review the generated ThirdParty dependency notices and release terms before sharing it. Test on a clean Windows 11 x64 PC first.

## Setup

1. Install the full Windows FFmpeg build directly from its provider: https://www.gyan.dev/ffmpeg/builds/ (the provider also documents `winget install ffmpeg`). The tested build is Gyan full 9.1. Both ffmpeg.exe and ffprobe.exe must be in the same PATH directory. Sign out and back in after changing PATH.
2. Verify `ffmpeg -version` and `ffmpeg -hide_banner -filters | findstr gfxcapture` in PowerShell. If gfxcapture is absent, obtain a suitable full build before proceeding.
3. Verify the setup checksum supplied by the builder using `Get-FileHash -Algorithm SHA256 <installer-path>`. A checksum is not a digital signature; only run an installer from someone you trust.
4. Close GoopClip if running and install the tester setup. Open GoopClip via Start. No Git, Rust, Inno Setup, or other developer tool is required on the target.
5. Run Diagnostics and pick the recommended encoder. NVIDIA NVENC is the tested baseline; other hardware is experimental. Start at 720p/30 FPS on untested PCs.

## Feedback

Test two hotkey saves, game and Discord sound, optional microphone, replay while minimized and hidden via X, playback/trim/export, and startup if enabled. Report Windows version, graphics card, selected encoder, settings, exact error and whether it affected gameplay. Diagnostics and launcher logs are in %LOCALAPPDATA%\GoopClip. Review them for personal information before sharing. Do not send recordings without permission.

## Builder

The separate `-TesterInstaller` build excludes FFmpeg binaries even though the local bundled preview is also built. It generates resolved Windows Rust dependency inventory and copies available license/notice files into ThirdParty. Review each license and missing notice before distribution. This is not a legal clearance or a signed release. No public release channel is configured.

Beta.8 packaging supplies the upstream MIT notice for dasp_sample 0.11.0 and the build toolchain's standard-library copyright report. It fails on missing crate notices or unreviewed license expressions. Keep the ThirdParty directory with the installed application.
