# GoopClip release candidates

[Windows checks for RC.6](https://github.com/Harts9696/Goop-Clip/actions/runs/48894474454) passed. The previous build's update workers discovered and verified the public release. In a separate installation test, Windows installed RC.5, upgraded to RC.6, preserved a sample profile and started the upgraded launcher in smoke-test mode. The complete user-driven restart during a gaming session still needs hands-on verification.

## Test the updater

1. Exit GoopClip from the tray. Install the [RC.5 tester](https://github.com/Harts9696/Goop-Clip/releases/tag/v1.0.0-rc.5) on a machine running RC.4 or earlier. Do not downgrade a newer installation for this test.
2. Open the desktop window. Leave the trusted folder empty and automatic checks on. An update prompt should show the newer version. A tray start waits for the foreground window.
3. Choose Later. Verify replay still saves a clip. Select Settings > Updates > Check for updates. Choose Update after finishing any manual recording, export or recovery.
4. Confirm GoopClip restarts with the new version. Check your clips, favorites, theme, shortcuts and audio devices. Start replay again if using manual mode. A same-version check should not offer another installation.
5. On RC.6 leave the app open across the six-hour check interval. Later should suppress the same version until a manual check or restart.

## Gameplay checks

- Save a new clip with GoopClip minimized and a large existing library. Open the window and verify it has an image. Set a custom thumbnail and reopen to check persistence.
- Check mixer and waveform names, including a lowercase app like spotifast.exe. Verify volumes and the exported mix.
- In Appearance try Holidays, Holidays and seasons, and Off. Confirm the base palette returns. The calendar covers New Year, Valentine's Day, St. Patrick's Day, Independence Day, Halloween, late November and Christmas. Seasons follow the Northern Hemisphere.
- Try 120 FPS NVENC on tested hardware and lower settings on new hardware. Check frame pacing, audio sync, sleep and resume, screenshots, Discord export and recovery using a disposable recording.
- Test a clean PC and AMD and Intel encoders before a stable release. Include a Diagnostics summary with feedback.

## Build locally

From the repository root in Windows PowerShell, with Rust MSVC, FFmpeg with gfxcapture and ffprobe on PATH, run:

```powershell
.\Build-GoopClip.cmd -Fast -SmokeTest
if (!$LASTEXITCODE) { .\dist\GoopClip-preview\GoopClip.exe }
```

Inno Setup 6 is required for installers. Use `.\Build-GoopClip.cmd -TesterInstaller` for the one-file tester that checks for external FFmpeg. The local `-Installer` option bundles FFmpeg and is for local testing pending distribution review.

## Publishing

The Windows preview workflow tests Rust, both launchers, WPF initialization and settings, FFmpeg recovery, thumbnails and installer verification. Only explicit main pushes beginning with `[publish-rc]` publish a tested, versioned tester package as a GitHub prerelease. Keep existing tags immutable. Use a fresh version for corrections. The public updater compares version order, flavor and the official release asset URL, then checks GitHub's SHA-256 digest and verifies the cached package again in the launcher. Signing, additional hardware testing and distribution review remain open before stable release.
