# GoopClip

GoopClip is a Windows game recorder with instant replay. Capture a monitor, save the last few minutes with a shortcut, and trim or export the clip without changing the original. Clips stay on your PC.

**[Download for Windows x64](https://github.com/Harts9696/Goop-Clip/releases)** · [Setup and troubleshooting](packaging/TESTER-START.md) · [Testing and builds](RELEASE-CANDIDATE.md)

## Getting started

1. Download the **GoopClip-Tester-Setup** executable under Assets. Exit any running copy from the tray before installing. The current builds are unsigned release candidates.
2. Run setup. It reuses a compatible FFmpeg or downloads a verified build from its provider. You do not need Git, Rust or a GitHub account.
3. Open Settings > Capture and confirm your monitor and encoder. Monitor capture is the default and can include desktop notifications or other windows. Game-window capture is experimental.
4. Check Settings > Audio, then start replay. Press **Ctrl+Shift+F10** to save a clip and **Ctrl+Shift+F11** to stop replay. The default buffer is 60 seconds.
5. Select a clip to play it. Use the waveform to seek, adjust separately recorded audio tracks, or choose Share > Discord for a size-limited copy.

## Updates

On RC.5 or later, choose **Update** to download and verify the matching Windows installer. GoopClip closes after verification and reopens after installation. Finish any manual recording or export first. Choose **Later** to keep working. Settings > Updates lets you check again or disable automatic checks.

Use the tester installer for online updates. The local bundled development flavor uses its own installer format. Checksums help detect damaged files and do not replace code signing.

## Personalization

Settings > Appearance offers automatic holiday themes, holidays with seasonal colors, or Off. Your base theme and accent remain saved. The calendar follows Windows local time. Set thumbnail still overrides the automatically generated image.

## Feedback

Please include the GoopClip version, Windows version, GPU, capture settings and steps to reproduce. **Diagnostics > Copy test summary** in RC.6 collects these technical details without attaching clips. Review anything you post to a public issue. Avoid including account details, private file paths, or personal recordings.
