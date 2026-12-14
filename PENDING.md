# Pending changes after RC.13

RC.13 includes the completed winter theme, all 31 refreshed palettes, visual workspace, fullscreen controls, recycle bin and first-run defaults. See [release notes](RELEASE-NOTES.txt) for details.

Keep future changes on ongoing-changes. Recommend a batch when several improvements are tested together, or sooner for a serious bug. Wait for release approval before publishing to users.

- Double-click the selected clip title above the video to open the existing rename dialog with the title prefilled. The gesture is disabled for an empty or multiple selection.

## Local Dev loop

Use the existing Windows source checkout with Git, Rust, the Windows build tools and the tester installation's FFmpeg (or compatible ffmpeg and ffprobe on PATH). Switch to ongoing-changes once. Quit GoopClip completely before each run.

- Run `.\Dev.cmd` to fast-forward from origin/ongoing-changes, build incrementally, smoke test and launch Dev. A failed pull, build or test stops the launch.
- Run `.\Dev.cmd -Local` to use the checkout as-is, including local edits. Put -Local first to skip the pull.
- Append `-SmokeTest` to either command to test without launching. The first build can take longer while Cargo fills its cache.
- Reopen the last build directly with `.\target\GoopClip-Dev\GoopClip-Dev.exe`. It uses the same separate settings and clips as the ZIP preview. No installer or release is created.
