# GoopClip desktop preview

On the existing Windows development setup, double-click **GoopClip.cmd**. It builds the Rust CLI and opens the Windows desktop UI. Requires Windows PowerShell 5.1, the Rust MSVC toolchain, FFmpeg with gfxcapture and NVENC, and ffprobe on PATH.

Choose Settings, confirm the primary monitor and audio devices, and save. Start replay, minimize to the tray, then press the configured save hotkey while playing. Double-click the tray icon to restore the window. Quit waits for active saves. Clips use the foreground executable at hotkey time for a filename label. Known games have friendly names and unsupported games use the executable name. Overlays and launchers can affect the label.

Select a clip to watch, seek to each trim boundary and mark it, then save a trimmed copy. For sharing, select a clip, drag the handles to the portion you want, open Share, set the target MB and choose Export selection. More options controls the output height and FPS. Once ready, drag the export button into a Discord conversation and send it there. Exports live in the Exports subfolder. Trims and exports run in background processes and use the GPU, so compare gameplay performance if exporting while playing.

Settings are local to the Windows account in %LOCALAPPDATA%\\GoopClip. Minimize hides the window in the tray. Closing quits. Choose Forest, Midnight or Light and optionally set a custom accent. Capture settings take effect on the next replay session.

## Windows validation

Run cargo test and cargo build --release. For a quick UI initialization check run powershell.exe -NoProfile -STA -ExecutionPolicy Bypass -File .\\desktop\\GoopClip.ps1 -SmokeTest. Test two in-game saves while minimized, playback with game/Discord/mic, a trimmed copy, a size-limited export and drag into Discord. Compare smoothness and audio with Test 12. Check tray restore, clean stop and persisted settings after relaunch.

The library groups clips by date and shows cached previews. The latest clip is selected at launch. Right-click a clip to open its file location or move it to the Recycle Bin. Share selection exports the marked range directly and shows the finished MP4 size on the Discord drag button.
