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

## Diagnostics and Dev library

- Diagnostics now offers Measure resources separately from the hardware/encoder report. First measure with replay off, then repeat with replay on. The second pass automatically samples the visible, minimized and tray states, allowing paused decoders to release. It restores the editor and combines readings with the other pass in the same session. Replay is never stopped by the resource test.
- The test collects combined process working set and private memory, CPU normalized to the whole machine, and Windows GPU engine readings, including capture and preview child processes. It does not run an encoder benchmark. A native process-tree snapshot avoids WMI process-enumeration delays; fractional CPU time is retained. Three GPU counter queries per phase report observed peaks and explicit warnings when Windows cannot measure an engine. Optional counter errors do not discard valid CPU/RAM readings.
- Dev follows the installed app's configured clip folder by default, even when it is on another drive. Titles, favorites, bookmarks and preview caches are shared; settings, updates and runtime files remain independent. The shared launcher mutex permits only one instance. Dev disables automatic deletion; manual edits and deletes affect the actual library. The previous Dev folder remains intact and can be selected again in Storage.

## Local Dev loop

Use the existing Windows source checkout with Git, Rust, the Windows build tools and the tester installation's FFmpeg (or compatible ffmpeg and ffprobe on PATH). Switch to ongoing-changes once. Quit GoopClip completely before each run.

- Run `.\Dev.cmd` to fast-forward from origin/ongoing-changes, build incrementally, smoke test and launch Dev. A failed pull, build or test stops the launch.
- Run `.\Dev.cmd -Local` to use the checkout as-is, including local edits. Put -Local first to skip the pull.
- Append `-SmokeTest` to either command to test without launching. The first build can take longer while Cargo fills its cache.
- Reopen the last build directly with `.\target\GoopClip-Dev\GoopClip-Dev.exe`. It uses the separate Dev settings and the regular clip library by default. No installer or release is created.

## Independent app audio and replay sleep

- New profiles default to Auto separate active apps. Existing audio choices and game overrides remain intact. Choose this mode under Audio before recording to get per-app controls; a previously combined system track cannot be split retrospectively.
- Auto follows up to 16 concurrent capturable Windows app trees, prioritizing audible sessions. Independent same-name processes can get separate sliders; repeated sessions on one process and nested process trees are not captured twice. The microphone remains separate. Missing or brief sounds before detection, protected streams and apps over the limit are not guaranteed. Additional tracks consume RAM and disk space.
- Waveform batching is analysis only. Original clips retain a playback mix and independent named tracks. Sharing renders the selected levels.
- While replay runs, minimize sends GoopClip to the tray. Settings > Automation > Sleep to tray after inactivity defaults to five minutes; Off disables the timer. Playback, fullscreen, dragging, dialogs, diagnostics and active jobs prevent automatic hiding. Replay and hotkeys continue. With replay off, minimize uses the taskbar.

## Single-clip timeline edits

- Right-click the timeline to add a trim bar. Inside kept footage it splits the selection around a small removable gap. In an excluded gap it restores a new adjustable section. Kept sections render in chronological order.
- Add black screen creates a warm-colored handle pair for a video-only mask on the source timeline. Audio continues. Right-click inside a section to remove it or reset edits. Undo and redo include both kinds of range.
- Edits are temporary until rendered. The editor retains the full source timeline for seeking. Save trimmed copy keeps the editable stems. Share renders the selected mix. With extra ranges, Original renders at source resolution rather than copying unmasked frames. Dragging originals is disabled while extra ranges are active.

- Timeline range pairs have matching color-coded handles, shaded bands and numbered labels. Trim uses cool colors, black screen uses warm colors in a separate lane. Identities survive splitting, deletion and undo/redo; colors repeat after eight pairs of each type, with labels remaining distinct. The original single-trim view retains its theme accent.

- Trim, Black and Mute labels use continuous active numbering while remaining pairs retain their colors. Right-click the video thumbnail strip for trim and blackout; right-click the waveform area for audio mute. Both rows remain available in fullscreen. Audio mute silences all tracks in a source-time range without changing clip length or mixer levels, including each retained stem in saved copies and the mix in exports. Original clips remain untouched.
