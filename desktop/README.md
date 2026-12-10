# GoopClip desktop preview

On the existing Windows development setup, double-click **GoopClip.cmd**. It builds the Rust CLI and opens the Windows desktop UI. Requires Windows PowerShell 5.1, the Rust MSVC toolchain, FFmpeg with gfxcapture and NVENC, and ffprobe on PATH.

Choose Settings, confirm the primary monitor and audio devices, and save. Start replay, minimize to the tray, then press the configured save hotkey while playing. Double-click the tray icon to restore the window. Quit waits for active saves. Clips use the foreground executable at hotkey time for a filename label. Known games have friendly names and unsupported games use the executable name. Overlays and launchers can affect the label.

Select a clip to watch, seek to each trim boundary and mark it, then save a trimmed copy. For sharing, select a clip, drag the handles to the portion you want, open Share, set the target MB and choose Export selection. More options controls the output height and FPS. Once ready, drag the export button into a Discord conversation and send it there. Exports live in the Exports subfolder. Trims and exports run in background processes and use the GPU, so compare gameplay performance if exporting while playing.

Settings are local to the Windows account in %LOCALAPPDATA%\\GoopClip. Minimize keeps the taskbar button. X hides to the tray; explicit Quit GoopClip exits. Choose Forest, Midnight or Light and optionally set a custom accent. Capture settings take effect on the next replay session.

## Windows validation

Run cargo test and cargo build --release. For a quick UI initialization check run powershell.exe -NoProfile -STA -ExecutionPolicy Bypass -File .\\desktop\\GoopClip.ps1 -SmokeTest. Test two in-game saves while minimized, playback with game/Discord/mic, a trimmed copy, a size-limited export and drag into Discord. Compare smoothness and audio with Test 12. Check tray restore, clean stop and persisted settings after relaunch.

The library groups clips by date and shows cached previews. The latest clip is selected at launch. Right-click a clip to open its file location or move it to the Recycle Bin. Share selection exports the marked range directly and shows the finished MP4 size on the Discord drag button.

## Phase 4: private packaged preview
On the existing development PC, close GoopClip and run ` .\Build-GoopClip.cmd -SmokeTest ` from the repository. It runs Rust tests, builds the existing engine, validates the FFmpeg build for gfxcapture/NVENC, and compiles a Windows GUI launcher. Open the printed dist folder and double-click GoopClip.exe. Keep its sibling directories intact. The launcher hides the console, logs startup failures, and uses a per-session mutex to avoid duplicate packaged instances. The UI still uses Windows PowerShell 5.1 internally, so this is an incremental packaging milestone rather than the final compiled UI migration.

To build an optional per-user installer, install Inno Setup 6 and use ` .\Build-GoopClip.cmd -SmokeTest -InnoCompiler "C:\Program Files (x86)\Inno Setup 6\ISCC.exe" `. This installer creates a Start menu shortcut and optional desktop shortcut. It leaves user settings and clips intact. Close the app before reinstalling.

Only use the FFmpeg build already validated with GoopClip; specify its directory with -FfmpegDirectory if needed. This is a private test build, not a redistributable release: review FFmpeg licensing, source availability, notices, GPU/OS support and signing first. Test on a clean PC without developer tools. No automatic updater yet.

## Private beta local installer (beta.2)
Install Inno Setup 6 on the build PC, quit GoopClip, and run ` .\Build-GoopClip.cmd -Installer -SmokeTest `. The build discovers the compiler or accepts `-InnoCompiler`, validates an isolated clean installer stage and writes the versioned setup EXE plus its SHA256 file in `dist`. The normal preview folder remains available. Install and upgrade locally before sharing. See `packaging/BETA-TEST.md` for the test checklist and distribution gates. No signed installer or public update channel yet.

## Quiet startup (beta.3)
In Settings > Automation set Launch GoopClip with Windows = On and Automatic replay = On launch, then save. For unattended startup, use System audio or Auto separate active apps; explicitly selected audio apps must already be active. Turn Review clips after game exits off if you do not want the library to open automatically. The registered per-user logon command uses `--startup`, so no window or taskbar button appears. The tray icon indicates replay status; double-click it or open GoopClip normally from Start to restore the existing instance. Minimize keeps the taskbar button; X hides to the tray, both without stopping replay; use Quit GoopClip in the top toolbar or tray to exit. To simulate logon, quit and run `GoopClip.exe --startup`, then wait for the buffer and test the hotkey. Save settings again after upgrading from beta.2 to update the old startup entry.

Beta.4 adds startup timing markers in `%LOCALAPPDATA%\GoopClip\startup-timing.log` (launcher invoked, desktop initialization, replay engine launch and first observed buffering); short clips immediately after logon are expected if the buffer is not yet full. The log measures app startup, not time spent before Windows invokes the launcher.

## Private tester installer (beta.6)
Run ` .\Build-GoopClip.cmd -TesterInstaller -SmokeTest ` to build a separate candidate that does not bundle FFmpeg. It writes the tester setup, checksum, dependency inventory and quick-start guide in `dist`. The standard `-Installer` build stays bundled for local testing. Review dependency licensing and release terms before sharing, and use a clean Windows PC to verify the tester package and its independently installed FFmpeg. See packaging/TESTER-START.md.

Beta.7: Settings > Notifications and controls > Custom banner text defaults to Goop Clipped, supports up to 120 characters, and applies to all four styles. Test banner previews the edited text before saving; blank restores the default.

Beta.9 tester installer automatically discovers compatible FFmpeg or downloads the pinned 9.1 full archive directly from its provider and checks SHA-256 before extraction. No WinGet, PATH edits, sign-out or manual setup required. Existing compatible tools are reused; repair errors are logged in `%LOCALAPPDATA%\GoopClip\dependency-install.log`. First install without FFmpeg needs internet. Standard bundled local installer is unchanged.
