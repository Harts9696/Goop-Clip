# Pending changes after RC.13

RC.13 includes the completed winter theme, all 31 refreshed palettes, visual workspace, fullscreen controls, recycle bin and first-run defaults. See [release notes](RELEASE-NOTES.txt) for details.

Keep future changes on ongoing-changes. Recommend a batch when several improvements are tested together, or sooner for a serious bug. Wait for release approval before publishing to users.

- Double-click the selected clip title above the video to open the existing rename dialog with the title prefilled. The gesture is disabled for an empty or multiple selection.

## Performance

- The library decodes thumbnails for visible and nearby rows, reuses list controls and releases the thumbnail worker after a batch. New saves still get priority in the tray.
- Replay keeps exact silence as timing and length metadata. Saving streams audio to the existing PCM files in bounded blocks. Capture resolution, frame pacing, encoding, buffer duration and audio precision stay unchanged.
- After eight seconds minimized or in the tray, the paused editor releases its playback decoders. Returning reopens the same sources with the playhead, trim and mixer settings intact.
- Idle timers stop when unused. Playback moves the cursor without rebuilding the selection. Holiday decorations use a lower animation cadence independent of video playback.
- The editor reads up to four audio tracks together for waveforms on clips up to ten minutes, and stops obsolete preview jobs when switching clips.
- Before publishing, check a long gameplay session with replay running, save from the tray, and reopen after at least ten seconds. Verify playback and audio sync, rapid selection changes, seeking, trim, custom thumbnails and export. Compare GPU usage with the same resolution, capture FPS, encoder and game scene.

## Local Dev loop

Use the existing Windows source checkout with Git, Rust, the Windows build tools and the tester installation's FFmpeg (or compatible ffmpeg and ffprobe on PATH). Switch to ongoing-changes once. Quit GoopClip completely before each run.

- Run `.\Dev.cmd` to fast-forward from origin/ongoing-changes, build incrementally, smoke test and launch Dev. A failed pull, build or test stops the launch.
- Run `.\Dev.cmd -Local` to use the checkout as-is, including local edits. Put -Local first to skip the pull.
- Append `-SmokeTest` to either command to test without launching. The first build can take longer while Cargo fills its cache.
- Reopen the last build directly with `.\target\GoopClip-Dev\GoopClip-Dev.exe`. It uses the same separate settings and clips as the ZIP preview. No installer or release is created.
