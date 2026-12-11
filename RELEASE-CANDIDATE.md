# GoopClip 1.0.0-rc.4

Private Windows candidate based on the owner-tested RC.3 layout. Monitor capture remains the default.

[RC.4 Windows build and checks](https://github.com/Harts9696/Goop-Clip/actions/runs/48890964553) passed for commit a0e07c2. [Private installer archive](https://github.com/Harts9696/Goop-Clip/actions/runs/48890964553/artifacts/16577925531) expires December 25, 2026. The extracted setup SHA-256 for this build is `aac732122350fb169cf3a248713ed2fe1cb9489da45e3f05b4f50069752fc829`.

## Install from GitHub Actions

Open [Windows preview checks](https://github.com/Harts9696/Goop-Clip/actions/workflows/windows-preview.yml), choose the successful private main run for the desired commit, then download **GoopClip-Windows-Tester** from Artifacts. Extract the ZIP. The single setup executable uses compatible external FFmpeg or downloads a hash-checked build on first install. Close GoopClip from the tray first. The installer is unsigned.

To verify and run from the extracted directory in Windows PowerShell:

```powershell
$setup = Get-Item -LiteralPath '.\GoopClip-Tester-Setup-1.0.0-rc.4.exe' -ErrorAction Stop
$expected = (Get-Content -LiteralPath ($setup.FullName + '.sha256') -Raw).Split(' ')[0]
if ((Get-FileHash -LiteralPath $setup.FullName -Algorithm SHA256).Hash -ne $expected) { throw 'Installer checksum mismatch' }
Start-Process -FilePath $setup.FullName
```

The checksum detects a damaged download. Only use artifacts from a trusted run. Artifacts expire after 14 days.

## Local builds

For a quick preview on the development PC, exit the existing app and run:

```powershell
Set-Location "$HOME\Goop-Clip"
git pull --ff-only
if ($LASTEXITCODE) { throw 'Pull failed' }
.\Build-GoopClip.cmd -Fast -SmokeTest
if (!$LASTEXITCODE) { .\dist\GoopClip-preview\GoopClip.exe }
```

For the original local bundled installer, use the same checkout with Inno Setup 6:

```powershell
.\Build-GoopClip.cmd -Installer
if (!$LASTEXITCODE) { .\dist\GoopClip-Setup-1.0.0-rc.4.exe }
```

Use `-TesterInstaller` for the external FFmpeg flavor. Do not redistribute bundled FFmpeg without completing the licensing and corresponding source review.

## What changed

- The library watches for changes while visible, checks for missed events every minute, and releases removed entries from its row cache. Search waits for a brief typing pause.
- Settings writes keep the previous generation. If the profile cannot be parsed, GoopClip retains the damaged file and attempts to load the backup with automatic cleanup, replay and update checks disabled. Unreadable clip metadata blocks cleanup and metadata writes.
- Settings > Automation controls automatic replay restart and recovery of closed manual recording segments from that engine. Recovery retains originals, skips previously saved recordings and runs before replay retries. It cannot restore the unfinished tail or resume manual recording. Use Settings > Storage for interrupted app sessions, concurrent exports or failed recovery.
- The Share codec selector supports H.264, experimental NVIDIA HEVC and AV1. Discord resets to H.264. Original preserves the source. Hover over replay status with hover help on for buffer and encoder readings.

## Release checks

- Windows automation checks Rust, version ordering, both launchers, WPF controls, backup restore, recovery selection, library notifications, real FFmpeg recovery and the private tester package. Run `.\packaging\Test-Recovery.ps1` locally after a release build with FFmpeg on PATH.
- Upgrade from RC.3. Confirm settings, favorites, custom sounds and original media survive.
- Play for an hour at 120 FPS NVENC. Check gameplay, frame pacing, microphone and Discord sync near the start and end. Try sleep/wake and monitor changes.
- Use only a disposable recording for an interruption test. After 20 seconds end the capture engine in Task Manager, leaving the desktop open. Verify a recovered video and replay restart. Check Ctrl+Shift+F11 stays stopped.
- Save clips and screenshots, change folders and search a large library. Check fullscreen waveform seeking, frame stepping and speed. Confirm a Discord export fits 10 MB or gives the quality warning.
- Before public release, verify clean installations and upgrades on additional hardware including AMD and Intel, low disk space, trusted update ordering and checksum rejection, signing, notices and distribution rights. No public release is created by this workflow.
