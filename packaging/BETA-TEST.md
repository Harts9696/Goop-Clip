# GoopClip private beta — local installation gate

This package is an **unsigned local test build**. No public release or update server is configured. Do not send the installer to other people until the bundled FFmpeg build, its distribution terms and accompanying materials have been reviewed.

## Build on the development PC

1. Quit GoopClip completely (including the tray).
2. Install Inno Setup 6 on the development PC. It is not required on the target PC.
3. From the repository, run:

```powershell
git pull
.\Build-GoopClip.cmd -Installer -SmokeTest
```

Use `-InnoCompiler "C:\Program Files (x86)\Inno Setup 6\ISCC.exe"` if it is not discovered automatically. The installer and its SHA256 checksum appear in `dist`. This checksum detects accidental/download corruption, but is not a publisher signature. Only install builds you independently trust.

## Local installation and upgrade test

- [ ] Install on the development PC, or preferably a separate clean Windows account/PC without Rust, Git, FFmpeg or Inno Setup. No administrator access should be necessary.
- [ ] Launch using the Start menu. Confirm Settings > Updates shows the expected version and Diagnostics identifies your GPU and an available encoder.
- [ ] Save a short replay using the hotkey in a game. Check the picture, system/Discord audio, microphone and video/audio sync.
- [ ] Trim, export and play the saved clip; drag a size-limited export into the intended chat.
- [ ] Change a theme or hotkey and save a favorite/title. Quit via the tray, run the installer again, reopen and ensure settings, original clips and metadata remain.
- [ ] Uninstall using Windows Settings (Apps > Installed apps) after quitting. Confirm personal clips and settings are still present. Reinstall and verify that the library and preferences return.
- [ ] For another GPU, start with 720p / 30 FPS and use the Diagnostics recommendation. Encoder initialization alone does not establish replay support or performance.

New profiles store clips in Videos\GoopClip and settings in %LOCALAPPDATA%\GoopClip. Existing profiles keep the selected clip folder. Never put personal clips in the program installation directory.

For failures: note the app version, Windows build, GPU, encoder, what you were doing and exact error. Diagnostics writes %LOCALAPPDATA%\GoopClip\diagnostics.log; the GUI launcher writes launcher.log in the same directory. Review logs for private details before sharing. Do not share clips or device names without consent.

## Before inviting private testers

- Confirm this checklist on a clean Windows environment.
- Review redistributable dependencies, source/notice arrangements and application distribution terms; the FFmpeg-build-info.txt file records the exact build but is not a completed compliance package.
- Decide on a trusted installer delivery channel; the source repository is private and a public visitor cannot rely on its Releases page.
- Verify integrity and publisher identity. No automatic download/install has been enabled.

## Startup regression (beta.3)
- [ ] Enable Launch GoopClip with Windows and set Automatic replay to On launch, then save. Turn Review clips after game exits off for a fully quiet experience; use System audio for the initial test.
- [ ] Quit, run the installed executable with `--startup`; confirm no taskbar window, tray indicates replay active, hotkey saves without opening the library, and Start menu or tray restores the same instance.
- [ ] Repeat after signing out and back in or rebooting. Test Minimize (taskbar) and X (tray only; replay continues in both cases), explicit toolbar/tray Quit (replay stops), and disabling startup (then restart to confirm it stays off).

- [ ] Beta.4: compare `%LOCALAPPDATA%\GoopClip\startup-timing.log` with approximate logon time; save once during warm-up and again after the full configured replay duration.
