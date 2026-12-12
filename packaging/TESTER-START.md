# GoopClip for Windows

## Install

Download the single GoopClip-Tester-Setup executable from [GitHub Releases](https://github.com/Harts9696/Goop-Clip/releases). Exit any previous version from the tray before the initial upgrade. These release candidates are unsigned. A SHA-256 checksum helps detect damage and does not establish publisher identity.

Setup looks for compatible FFmpeg. When necessary it downloads FFmpeg 9.1 directly from Gyan, verifies the pinned SHA-256 and checks capture support. Keep the ThirdParty notices with GoopClip. The dependency lives under %LOCALAPPDATA%\GoopClip and is reused across updates. Setup problems are logged in dependency-install.log in that folder.

## Update

RC.5 and later offer **Update** or **Later** in the foreground. Update verifies the matching GitHub installer before stopping replay, then runs setup and reopens GoopClip. Finish manual recordings, exports and recovery first. Restart manual replay if needed. Later leaves GoopClip running. Open Settings > Updates to check again. RC.6 checks every six hours and suppresses repeat prompts for a deferred version until restart or a manual check.

Leave the shared folder empty for GitHub. For offline updates use only a trusted folder containing the matching setup file and .exe.sha256. Local bundled builds require the bundled setup flavor.

## Capture setup

On first launch the guide tests a few synthetic frames on the available encoders. It never captures your desktop during setup. Hardware encoding starts at 1080p, 60 FPS and 25 Mbps. Software encoding starts at 720p, 30 FPS and 10 Mbps. The probe checks that an encoder can start. Game performance and audio sync need a real recording.

Skip to keep your current defaults. Apply saves only the encoder, resolution, frame rate and bitrate. Existing users can open the guide from Settings > Capture > Run capture setup with replay stopped. Review your monitor, microphone, desktop audio and clip folder before recording. Read installed notes in Settings > Updates.

## First test

1. Open Diagnostics with replay stopped to test available encoders. AMD and Intel support are experimental.
2. Start replay and save a clip from a game. Check gameplay and video smoothness, game sound, Discord and microphone sync. Try saving while minimized.
3. Verify custom thumbnails, the audio mixer, fullscreen seeking, Discord export and a screenshot. Try Settings > Appearance to change the automatic theme.
4. To report a problem, open Diagnostics > Copy test summary and add the steps to reproduce. Review the text before sharing. Nothing is sent automatically.
5. If a recording was interrupted, check Settings > Storage before deleting anything. Only completed segments can be recovered. Originals remain available after recovery.
