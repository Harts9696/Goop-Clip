# Pending changes after RC.12

Keep ongoing changes on this branch. Recommend a batch when several improvements are tested together, or sooner for a serious bug. Wait for release approval before publishing to users.

- Evergreen theme adds gently accumulating snow on the clip library, search bar, share drawer and settings sidebar, with a tiny snowman perched on the search bar. Subtle library snowfall stops when GoopClip is inactive, minimized, hidden, in fullscreen or settings, or reduced motion is requested. Check resizing, search, playback, switching themes and reduced motion on Windows before release.
- All 31 built-in palettes are refreshed with coordinated window, panel, control, text and accent colors. The welcome landscape follows the active palette, Appearance shows live color swatches, and accent button text chooses black or white for better contrast. Existing theme names, custom accents and calendar selection are preserved.
- Native title bars follow the active theme on supported Windows versions, including holiday palettes and app dialogs. Check light and dark themes, fullscreen exit and Snap Layouts before release.
- Drag the same trim handles in fullscreen and the editor. F toggles fullscreen and clicking the video toggles playback. Check trim history, text input and exported file dragging before release.
- Fresh profiles and guided setup use native resolution, 120 FPS and High (40 Mbps). Minimal notifications by default, plus Mini pill, Slim accent and Tiny outline.
- Open Recycle Bin moved below Delete selected. Right-click Delete targets one clip. Only the Delete selected button can initiate bulk deletion. Verify a restored test clip returns to the library.

## Visual refresh

- A first-run landscape shows the current replay shortcut. Search results have their own empty state with a Clear filters action.
- The library keeps search, favorites and games visible. Open Filters for sorting, tags and duplicate detection. File actions stay together below the list.
- The editor groups playback, zoom, speed, trim, waveforms and audio controls. In narrower windows Share temporarily hides the library and closing it restores the list.
- Themed controls, section icons, and clearer selection states carry through the editor, settings and sharing. Capture defaults and existing profiles stay in place.

Before release, try 100%, 125% and 150% Windows display scaling. Check custom accents, long clip names, multiple audio tracks, keyboard focus, fullscreen trims and sharing during replay.

## Local Dev loop

Use the existing Windows source checkout with Git, Rust, the Windows build tools and the tester installation's FFmpeg (or compatible ffmpeg and ffprobe on PATH). Switch to ongoing-changes once. Quit GoopClip completely before each run.

- Run `.\Dev.cmd` to fast-forward from origin/ongoing-changes, build incrementally, smoke test and launch Dev. A failed pull, build or test stops the launch.
- Run `.\Dev.cmd -Local` to use the checkout as-is, including local edits. Put -Local first to skip the pull.
- Append `-SmokeTest` to either command to test without launching. The first build can take longer while Cargo fills its cache.
- Reopen the last build directly with `.\target\GoopClip-Dev\GoopClip-Dev.exe`. It uses the same separate settings and clips as the ZIP preview. No installer or release is created.
