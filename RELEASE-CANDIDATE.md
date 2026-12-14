# GoopClip release candidates

## RC.13 acceptance checks

- Upgrade from RC.12 through Settings > Updates. Confirm the installed version, settings, clip library and shortcuts survive.
- Open Appearance and switch between light, dark, seasonal and custom palettes. Verify text, dropdowns, the title bar and welcome artwork stay readable. In Evergreen, check the snowman, snow caps and falling snow. With Windows animation disabled, check the static decoration.
- Resize the editor, try 100%, 125% and 150% display scaling, filter/search clips, open Share, and verify the playback and mixer controls remain accessible.
- Toggle fullscreen with F, click the video to pause/resume and adjust trim handles. Verify editor and fullscreen trim selections match.
- Recycle a disposable clip and restore it from Open Recycle Bin. Right-click Delete should affect only the selected clip; use Delete selected for bulk deletion.
- Test a fresh isolated profile for native resolution, 120 FPS, 40 Mbps and Minimal banner. Check that upgrades retain tuned capture settings.

See [RC.13 release notes](RELEASE-NOTES.txt).

## Earlier release checks

[RC.7 Windows checks](https://github.com/Harts9696/Goop-Clip/actions/runs/48902159603) passed all 14 Rust tests and verified setup with simulated encoder results, interrupted recording recovery, cache exclusions, an in-place upgrade with a preserved profile and release discovery using RC.6. The downloaded [RC.7 installer](https://github.com/Harts9696/Goop-Clip/releases/tag/v1.0.0-rc.7) SHA-256 is `9161ac30c4349d3e343dc46b1d93526601c34bf08d5e28c79f3289bd55aed5ce`.

## RC.7 acceptance checks

- **Upgrade** from the confirmed RC.6 baseline through Settings > Updates. Finish recordings and exports before accepting. Verify shortcuts, capture settings, themes and favorites survive. Open the release notes offline.
- **First launch** on a fresh profile should show the guide only when the main window is active. Skip it, reopen the app and verify it stays dismissed. Use Settings > Capture > Run capture setup to repeat the check. Do not remove a real profile for testing.
- **Review** the recommendation with replay stopped. Apply on a test profile and verify only the four listed capture settings change. Skip on an existing machine to keep a tuned recording profile.
- **Troubleshooting** should point to the right settings page for a busy shortcut, missing device or encoder problem. Read the detailed error in Diagnostics and verify the short summary excludes the raw log.
- **Performance** needs a long gameplay session on actual hardware. Try the longest buffer, save consecutive clips, and check that timestamps and audio stay aligned. Run Diagnostics while capturing to sample CPU, memory and encoder metrics.
- **Cleanup** runs in the app state directory on launch. It targets already installed or older cached installers, plus known abandoned preview files and partial downloads over seven days old. The separate optional clip recycling setting is unchanged.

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

