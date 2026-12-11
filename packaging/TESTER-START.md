# GoopClip private tester candidate

This is an unsigned private beta candidate. The one-file installer contains GoopClip, its Rust notices and a prerequisite helper, but does not bundle FFmpeg binaries. The setup wizard downloads verified FFmpeg 9.1 directly from its provider if no compatible installation is found. First installation requires an internet connection if FFmpeg is missing. Keep the ThirdParty directory with the installed application.

## Setup

1. Obtain the installer from the trusted GoopClip builder. Ask for its SHA-256 checksum if you want to verify the installer before opening it. A checksum is not a publisher signature.
2. Close GoopClip if it is running, run the installer and follow the wizard. Existing compatible FFmpeg is reused; otherwise setup downloads the full Gyan 9.1 archive, checks its pinned SHA-256, extracts the provider's archive with its notices and validates gfxcapture. No separate commands, sign-out or developer tools are required.
3. Open GoopClip from Start, run Diagnostics and select the suggested encoder. Start with 720p/30 FPS on untested hardware. NVIDIA NVENC is the tested baseline; other hardware remains experimental.
4. The app's dependency selection is stored in %LOCALAPPDATA%\GoopClip\ffmpeg-location.txt. Downloaded FFmpeg lives under the same state directory in dependencies. It is kept between updates and uninstall; no global PATH changes or unrelated FFmpeg removals occur.

If setup fails, retry with an internet connection. The error log is %LOCALAPPDATA%\GoopClip\dependency-install.log. The provider's download is https://github.com/GyanD/codexffmpeg/releases/download/9.1/ffmpeg-9.1-full_build.zip; the SHA-256 is pinned to the 9.1 manifest at https://github.com/microsoft/winget-pkgs/blob/master/manifests/g/Gyan/FFmpeg/9.1/Gyan.FFmpeg.installer.yaml. No automatic download from an unverified location is allowed.

## Feedback

Test two hotkey saves, game and Discord sound, optional microphone, replay while minimized and hidden via X, playback/trim/export, and startup if enabled. Report Windows version, graphics card, selected encoder, settings, exact error and whether it affected gameplay. Diagnostics and launcher logs are in %LOCALAPPDATA%\GoopClip. Review them for personal information before sharing. Do not send recordings without permission.

## Builder

The separate `-TesterInstaller` build uses a development FFmpeg only for local checks; the candidate downloads it directly when required. It generates a resolved Windows Rust dependency inventory and copies available license/notice files into ThirdParty, including the upstream MIT notice for dasp_sample 0.11.0 and the build toolchain's standard-library copyright report. It fails on missing crate notices or unreviewed license expressions. Validate clean-PC installation and the dependency download before inviting testers. This is not a signed or legally certified release.

## Private beta updates (beta.23 and later)
The source repository can remain private. The maintainer places the genuine `GoopClip-Tester-Setup-<version>.exe` and its generated `.exe.sha256` together in a trusted shared/synced folder (testers should have read-only access). In Settings > Updates, enter the absolute local or UNC folder path and enable check on launch. Check for updates, stop replay/exports, and select Install verified update. The app copies and checks the installer, exits, then opens Setup. A checksum detects corruption but does not authenticate an untrusted publisher; only use a folder controlled by the maintainer. The installer is unsigned. The first beta.23 installation is manual.

## Interrupted recordings
After an interruption, stop replay and open Settings > Storage > Recover interrupted recording. Select the retained recording folder. The app reconstructs the contiguous readable video segments and any usable audio tracks from beta.23 onward. Older recordings may recover video only. Unfinished segments may be lost. The resulting recovered MP4 appears in the clip library; original scratch files remain until you explicitly remove them. Do not delete them before verifying playback.

Beta.25 restores manual recovery. On launch, GoopClip can indicate that interrupted recordings exist, but does not reconstruct them until you choose Settings > Storage > Recover interrupted recording. Successful recovery is marked to prevent repeated recovery; original files remain available. Hover over settings headings, labels, and controls for explanations. A recording already recovered by beta.23 may be recovered once more because older versions did not record a success marker.

## Beta.26 features
- Import a WAV or MP3 in Notifications and controls, name it, choose a start/end range of up to five seconds, preview and save. Multiple named sounds are stored locally; select a custom sound to rename it.
- Under Capture, add or edit game profiles by executable name, then choose Match running game. Profiles apply when replay starts; an active replay never restarts to change profiles. If multiple profiles match, the alphabetically first matching executable wins. Recommend capture settings tests available encoders and offers conservative defaults; it does not benchmark gameplay.
- The clip library supports sorting, comma-separated custom tags, tag filters and search. Select one clip and click Tags to edit.
- Settings > Storage reports logical usage (hard links can share physical space). Optional automatic cleanup is OFF by default; enabling it confirms age-based recycling of ordinary non-favorited clips on a fixed local drive while idle. Recordings, exports, recovery files and currently selected clips are excluded. Check Recycle Bin settings and back up important files before enabling.

Beta.27 also uses themed app dialogs for tags, names, confirmations and errors. Native file/folder selection dialogs remain Windows dialogs. The bookmark list is next to Favorite; Add bookmark remains above the timeline.

Beta.28: drag the notification sound trim handles or enter precise seconds; click the waveform to relocate the selected range. Playback speed affects preview only. Share opens presets; choose Discord (10 MB), YouTube (up to 1000 MB) or Original quality (full source streams, no trim or mixer edits). Set thumbnail offers current frame, first bookmark or loudest audio moment. Find duplicates hashes files with matching sizes and can select extras for review; no files are automatically deleted. Default mixer levels apply on clip selection for separate stems and never change original recordings.
