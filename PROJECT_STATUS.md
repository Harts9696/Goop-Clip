# GoopClip — project status and handoff

## Goal
A lightweight Windows game clipping application written in Rust, with an independently configurable display name (currently GoopClip), low resource use, local clips, configurable capture resolution (360p–4K), 30/60/120 FPS, and export compression to a user-selected maximum file size for Discord sharing without Nitro. Preserve original clips. Eventually support drag-and-drop of compressed exports directly into Discord. Original dark/green UI direction.

## Working baseline (user-confirmed)
Windows 11, RTX 4070 Super, 240 Hz primary monitor, three monitors, HyperX QuadCast S. Rust/MSVC toolchain and FFmpeg installed. CLI prototype records only primary monitor (index 0), gameplay feels smooth, game and Discord friends' audio works. Test 9 video was fantastic/smooth; Test 10 microphone worked great. User noticed keyboard/mouse clicks in mic; optional noise suppression is a future enhancement, not a prerequisite for replay work. Exact A/V sync, long recordings, resource measurements, other monitors/resolutions and other PCs still need validation.

Known best video configuration: Windows Graphics Capture (FFmpeg gfxcapture), capture cap 240 FPS, output 120 FPS, native resolution, 40 Mbps H.264 NVENC, preset p1, no B frames/lookahead, fps filter for pacing. Capture cap is not guaranteed actual delivered FPS. Test 8 (240 capture / 60 output / 25 Mbps) was much better than legacy methods but had a few stutters. Test 9 (240/120/40) was smooth. Do not assume every resolution/FPS is equally validated.

Reproduction in PowerShell from repo:
```powershell
git pull
cargo test
cargo build --release
$env:GOOPCLIP_CAPTURE = "wgc"
$env:GOOPCLIP_CAPTURE_FPS = "240"
$env:GOOPCLIP_MIC = "Microphone (HyperX QuadCast S)"
cargo run --release -- record test11.mp4 native 120 40 20 0 system
ii test11.mp4
```
Use a unique output filename. Microphone env var can be "default" or exact input name; unset it to disable microphone. System audio uses default playback device; mic is optional.

## Architecture today
- src/main.rs: CLI record, export, audio-devices, check; configurable capture backend and capture cap via environment variables. WGC is default, defaults to twice output rate capped at 240. Primary index 0. Native capture keeps GPU surfaces for NVENC; explicit resolution currently uses CPU download/scaling, not yet performance validated.
- src/loopback.rs: Windows CPAL 0.15.3 WASAPI loopback plus optional separate microphone capture; PCM temporary files mixed with FFmpeg after recording, limiter and AAC, video stream copied. No microphone noise suppression yet. Audio timing uses independent streams without precise shared timestamps; synchronization, silence/gaps, and drift need further validation. Diagnostic temp files retained on failure.
- Export: size-budget calculation and retry, H.264 NVENC/AAC, original preserved, explicit max MB, output height and FPS. Prototype reported working; test exact Discord upload cap as user-selected value, not a hardcoded permanent platform limit.
- Standard recording priorities 30/60/120 FPS; experimental 240 FPS accepted with warning (untested, low priority), no optimization effort until core features completed.
- Phase 2 replay CLI and global hotkeys are implemented in src/replay.rs; Test 11 confirmed smooth gameplay/video, A/V alignment and no clipping stutter. Test 12 confirmed crackling resolved and in-game hotkey working; user reports everything working as intended. The earlier scratch folder was present because replay was still running, not a confirmed cleanup bug. No GUI, clip browser, or drag/drop yet. App name currently a constant, eventual branding configurable. No claims of measured memory overhead.

## Avoid repeating failed experiments
Original GDI capture recorded all three screens and made gameplay feel like 60 FPS. DXGI ddagrab fixed monitor selection and gameplay impact but produced very choppy recordings at 60 or 120. Fresh-frame DXGI still inferior to WGC. A lavfi input thread_queue_size option caused FFmpeg option parsing failure and was removed. DirectShow device listing found microphones but not playback loopback; CPAL fixed that. Do not change working WGC/NVENC settings without a reason and controlled test.

## Roadmap (in priority order)
1. Instant replay buffer and global configurable save hotkey (15/30/60/120 seconds). Design bounded memory/disk, avoid raw frame retention, save recent encoded data without interrupting capture, handle keyframes, audio synchronization, cleanup and failure gracefully. Keep existing record command intact and test on Windows. Consider encoded rolling segments with explicit retention and robust muxing; don't assume the current post-mux audio design supports continuous replay unchanged.
2. Lightweight native desktop GUI, settings for monitor, resolution, FPS, bitrate, buffer duration, hotkey, audio devices, configurable app name. Main priority low RAM/CPU/GPU impact. 240 FPS explicitly experimental, not a focus.
3. Clip library, playback, trimming, separate original/export lifecycle.
4. Compression target in MB and drag-and-drop into Discord.
5. Optional mic-only noise suppression (keyboard and mouse clicks), adjustable microphone/system volumes; consider separate editable tracks plus compatible mixed output. Keep suppression opt-in and avoid modifying game/Discord audio.
6. Performance measurements, stability, wider hardware compatibility, installer.

## Handoff notes
Repository Harts9696/Goop-Clip, main branch. Last functional milestones: WGC pacing commit 97fc5874902f36176a311d24b88314ad0d57f9d4; mic mix commit 3262cf5a2364e4788624efb97bc1bf7be6e8db2b; experimental 240 FPS commit e4d001b89ed7eab0c692358d2329a1e59b794803. User tests Windows locally; don't claim Windows runtime testing from a non-Windows environment. Read actual repo code before edits. Provide concise PowerShell commands and push authorized updates to repository; preserve confirmed baseline.

## Phase 2 prototype (Test 11 feedback and Test 12 fixes)
- Separate replay command; existing record and export paths unchanged. Uses WGC/NVENC p1, no B frames/lookahead, forced IDR every two seconds, rolling closed MP4 segments; saved clips stream-copy video and encode audio once. Save runs in a background worker. Only one save in flight.
- System audio and optional GOOPCLIP_MIC use bounded PCM rings. Audio alignment estimates callback and segment completion times; exact A/V sync and dropouts are not yet verified. Test 11 exposed crackling even with mic muted; Test 12 places consecutive PCM packets by sample count within runs, avoiding scheduler-jitter gaps and overlaps; long gaps remain zero-filled.
- Save hotkey defaults to Ctrl+Shift+F10 (customizable at launch); Ctrl+Shift+F11 stops and cleans up. Windows RegisterHotKey conflicts are explicit; fallback checks only the two configured chords every 25 ms and debounces duplicate triggers. In-game behavior confirmed working in Test 12. Save covers the latest completed segments, so the newest ~0–2 seconds may be absent and duration rounds outward to keyframe boundaries. Startup clips may be shorter. Use an NTFS output drive (hard links required); buffer now lives beside the output directory and is removed on normal stop; Ctrl+C also requests graceful shutdown. Failure diagnostics may remain.
- Synthetic FFmpeg segment/concat/audio mux smoke test passed on Linux; Rust compiler unavailable here, Windows build and performance must be checked locally.

```powershell
git pull
cargo test
cargo build --release
$env:GOOPCLIP_CAPTURE_FPS = "240"
$env:GOOPCLIP_MIC = "Microphone (HyperX QuadCast S)"
cargo run --release -- replay clips native 120 40 30 "Ctrl+Shift+F10" 0
```
Wait 35 seconds, press the save hotkey while gaming, wait for Saved, repeat, then stop with Ctrl+Shift+F11. Check clip playback, audio sync, game stutter, buffer growth and cleanup. Try alternate key and 15/60/120 second windows after the baseline passes.

Test 12: use same command above (or `Ctrl+Alt+F9` as alternate save key). Verify audio crackle, in-game hotkey receipt, saved MP4 and clean shutdown including Ctrl+C. Normal recording and WGC/NVENC settings remain unchanged. Existing orphaned scratch is not automatically removed. Failed save scratch is preserved for recovery; video-only segments cannot reconstruct previous in-memory audio unless a save worker wrote PCM. Test 12 passed on the user's Windows PC: audio crackling gone, hotkey works in-game, and overall behavior reported working as intended. Longer sessions, alternative durations/hardware and resource measurements remain unverified.

## Public Windows releases and updates

GoopClip is intended for friends and other Windows players. The release milestone is a single download link and a normal install, launch and update experience on a PC without a development environment.

1. **Package a player build.** Produce a versioned Windows installer containing the prebuilt Rust engine, desktop interface and required runtime components. Launch from the Start menu. Resolve FFmpeg and ffprobe packaging, redistribution terms and support for the required gfxcapture and NVENC features before shipping. Detect unsupported systems with an actionable message. Test on a clean Windows account without Git, Cargo or a separate FFmpeg installation.
2. **Publish releases.** Proposed distribution channel: GitHub Releases with a stable latest-release link, versioned installers and release notes. Verify that a signed-out visitor can download the installer. Use a public release destination if the source stays private. Set up publisher signing and keep signing credentials outside the repository.
3. **Deliver updates to installed copies.** Publishing a stable release should make it discoverable in the app. Provide automatic checks and a manual Check for updates action. Show the version and notes, verify the update's publisher and integrity, and offer installation when replay is stopped and pending saves and exports have finished. Preserve clips, exports and preferences. A failed download or verification must leave the installed version usable.
4. **Prove the end-to-end upgrade.** Have a tester install version A from the public link, save a clip, customize settings, then receive version B through GoopClip. Confirm recordings and settings survive, capture still works, and an offline launch or interrupted update does not prevent use.

The repository launcher is for development testing. Installer, signing, release automation and in-app updates are planned release work.

## Phase 3 desktop validation

After launcher fix `03e3d28`, the user confirmed that the desktop app opened, recorded a clip, and successfully exported it to Discord on their Windows PC. This is the first confirmed end-to-end desktop capture and Discord export.

The user confirmed the trim starts and ends at the marked times. After timeline update `6aeab63`, the user reported that the desktop workflow, including seeking, draggable trim handles and clip deletion, worked as intended on their Windows PC. Use this version as the reference for future desktop regression tests.


## Replay duration and themes

Desktop settings now default to 60 seconds for new profiles and offer 30 seconds, 1–5 minutes, 10/15/20 minutes, and custom 15–1200 seconds. Existing saved durations remain unchanged. The engine accepts the full range without changing capture or encoder settings. Longer windows increase disk usage and uncompressed audio memory; validate long sessions on Windows before public release. Ten themes and custom accent overrides are available. Windows runtime validation remains pending.


## Phase 4: private Windows application preview
User confirmed the expanded replay/theme settings and persisted hotkey fix work. First packaging milestone adds a compiled Windows GUI launcher, local build script, optional per-user Inno Setup installer, and Windows CI source validation. The tested WPF UI still runs internally using Windows PowerShell 5.1; no visible console or developer tools are required on the target. The Rust engine and capture parameters are unchanged. Packaged defaults use Videos/GoopClip for new profiles; existing preferences are retained. Build and runtime testing on Windows, FFmpeg redistribution review, public release/signing, compiled UI migration and safe update delivery remain pending. Do not publish preview binaries yet.


## Phase 5.1–5.2: beta readiness, first pass
- User confirmed the silent-track and trim-style mixer updates work, including Spotifast resuming during replay.
- NVIDIA remains the default; WGC/NVENC recording parameters unchanged. Added selectable experimental AMD AMF, Intel QSV and CPU H.264 paths for replay, trim and export. Non-NVIDIA native capture downloads frames to system memory; performance and segment correctness are not yet verified on those GPUs. The legacy record CLI is unchanged.
- On-demand Diagnostics reports Windows/GPU/driver, available storage, sampled app/engine CPU and working set, optional GPU engine counters and actual synthetic encoder initialization. It recommends an available encoder, does not automatically switch the user's settings, and skips encoding probes during active replay or export. Report saved to LOCALAPPDATA/GoopClip/diagnostics.log.
- Replay checks free disk space before allocating buffers and periodically during capture. Low disk stops capture without deleting clips. An open desktop-owner process handle lets the replay engine stop normally if the UI dies. Unexpected engine termination itself, orphan cleanup, automatic restart, and user-configured storage management are still pending; failed replay scratch is preserved for recovery.
- Windows compile, smoke test, NVIDIA regression and alternate hardware tests are required. No public release yet.

### Windows diagnostic baseline (2026-12-10)
User confirmed the new build launched and diagnostics ran. Windows 11 Home build 26300, 31.1 GB RAM, AMD Radeon integrated graphics and NVIDIA RTX 4070 SUPER. Selected NVENC. Synthetic encoder probe initialized NVENC, AMF and libx264; QSV unavailable. This is initialization only, not AMD replay validation.

| Sample | CPU (% of whole system) | Working set | GPU |
|---|---|---|---|
| Idle | UI 0.1% | UI 331.6 MB | no active engines reported |
| Replay | UI 0.3%, FFmpeg 0.4%, engine 0.0%, conhost 0.0% | UI 339.0 MB, FFmpeg 135.3 MB, engine 150.2 MB, conhost 10.2 MB (634.7 MB total; shared pages may be counted twice) | 3D 3%, compute 1%, video encode 20% (peak reported per engine, not total GPU load) |

Free space 297.67 GB idle and 297.37 GB during replay. CPU and GPU observations are brief samples, not rigorous gameplay benchmarks. Next measure before/during gameplay FPS and frame-time, long replay, and repeated saves. WPF/PowerShell idle working set is a future optimization target.

### Historical comparison
Classic comparison app preserves the first working desktop UI from commit 03e3d28 in `classic/`. Separate executable, config, clips and launcher logs; uses current preview engine and tools. Build with `Build-GoopClip-Classic.cmd -SmokeTest`. Not included in production packaging. Windows runtime test pending.

## Phase 5 follow-up: first implementation of six beta priorities
- Added nested Windows kill-on-close job objects to replay capture and save FFmpeg processes. Existing launcher job still protects the full desktop process tree; normal graceful shutdown remains. Recovery button opens retained scratch for inspection without automatic deletion. Windows failure-injection test required.
- Optional clip storage quota in decimal GB (0 disables). Replay checks quota before publishing; trim/export perform preflight and trim checks final size. No automatic deletion; simultaneous operations and preexisting temporary files can affect quota accounting. Favorites are metadata only, not deletion permissions.
- Optional microphone-only FFT denoise at save time, off by default; both playback mix and mic stem receive processed audio. Synthetic FFmpeg test produced three audio streams; verify actual voice quality, timing and keyboard noise on Windows. No change to capture callback or video path.
- Optional Windows per-user startup and replay automation (on launch or configurable running executable list). Manual stop prevents repeated restart until game exits or settings are reapplied. Automation disabled by default.
- Search, custom display titles, and favorites stored separately from original media filenames. Existing date/game filter remains.
- Versioned local Inno installer and opt-in automatic release checks on launch, plus manual check and official release page. No binaries published; signing, dependency redistribution review, safe verified installer downloads/automatic installation, clean-PC installation and upgrade tests remain release gates.

## Phase 5.3: local beta installer gate (beta.2)
User confirmed multi-select, range selection, bulk Recycle Bin and drag/drop worked. Balanced/Strong microphone suppression retained; neural model removed. Next agreed milestone is private beta distribution, beginning with local installation and upgrade validation. Added `Build-GoopClip.cmd -Installer -SmokeTest`, Inno Setup discovery, clean installer-only staging (never packages existing preview clips or artifacts), mandatory isolated package smoke test, FFmpeg build provenance, versioned installer checksum, and beta checklist. Existing recording, replay, audio, export and selection logic unchanged. Smoke tests use temporary profile/clip paths and validate bundled executables without developer PATH. Diagnostics includes version. No binaries distributed; Windows install/reinstall/uninstall validation, clean-PC test, dependency distribution review, signing and release channel still pending.

## Beta.3: quiet Windows logon and automatic replay
User confirmed beta.2 installer passed installation, launch, preservation and capture tests. User wants unattended background startup and a working global clip hotkey without a taskbar window. Added packaged --startup argument, per-user opt-in Run registration, hidden main window, tray status and restore via Start menu or tray, minimize-to-tray, and dispatcher invocation of previously disconnected automatic replay tick. Automatic capture uses saved settings, existing engine and hotkey. Explicit app audio modes can fail until the chosen app is running; System audio or Auto separate active apps is recommended for logon. Keep review-after-game independently configurable. Windows logon/restart and hidden UI behavior require user validation.

## Beta.4: close to tray, explicit Quit and startup timing
User confirmed beta.3 quiet startup and hotkey worked. An early save about 34–44 seconds after logon contained four seconds, suggesting the buffer had only recently begun; cause not yet measured. Added timestamped local startup markers, first dispatcher tick automation, and X/minimize hide-to-tray while keeping replay active. Explicit Quit GoopClip in top toolbar and tray uses the existing graceful shutdown path. Smoke tests still close normally. Validate early and full-duration saves after logon and X/explicit Quit behavior on Windows.

## Beta.5: normal taskbar minimize
User confirmed beta.4 close-to-tray, explicit Quit and startup tests passed. Minimize now keeps the normal taskbar button and pauses library playback only; X hides to tray and replay continues in both cases. Installer retains the same AppId and default install directory, upgrading the installed application in place; versioned local setup packages in dist remain separate files. Next milestone: private beta dependency/distribution review and clean Windows hardware tests.

## Beta.6: Goop Clipped banner and first tester candidate
All four save banners now say Goop Clipped. Separate -TesterInstaller packaging excludes FFmpeg binaries; tester installs compatible full FFmpeg independently. The launcher locates both tools on PATH, checks gfxcapture and keeps the bundled local installer unchanged. Resolved Windows Rust dependency inventory and available notices are included for review. No installer uploaded or sent, no claim of license clearance. Build locally, verify both installer variants, review dependencies and test clean Windows before sharing.

## Beta.7: customizable save notification
Default Goop Clipped retained; users can edit banner text (120-character limit), preview unsaved changes and save their preference; all four styles wrap text and expand vertically. Blank resets default. Windows visual and persistence test pending. Private repository can remain private; distribute reviewed installer through a private trusted channel, not a source repo release link.

## Beta.8: private tester license packaging
User supplied beta.7 resolved Windows crate inventory. The only missing root notice was dasp_sample 0.11.0 (MIT OR Apache-2.0); repository-level MIT text and source reference verified against upstream 0.11.0 release-preparation commit and vendored for tester packaging. Include installed toolchain standard library copyright report, and block tester packaging on missing crate notices or unreviewed license expressions. FFmpeg remains external. Verify fresh build inventory, clean-PC installation, and publisher/channel trust; this is a technical review, not legal clearance or public release.

## Beta.9: single-file online tester installer
User confirmed beta.8 build and requested one installer file. Inno preinstall checks compatible FFmpeg and records selected directory; if absent, downloads exact provider Gyan 9.1 full zip with pinned SHA-256 from Winget manifest, verifies again before extracting, preserves provider notices in per-user dependency folder, and aborts before changing app files on failure. Launcher resolves recorded location without PATH changes; build tests helper check path in temporary state. Normal bundled local build remains unchanged. Clean PC download, cancellation, offline existing dependency and upgrade tests pending. No binaries uploaded, unsigned private beta.

## Beta.10: first tester feedback
Allow F1-F11 without modifiers; letters/digits still require one. Existing stop chord remains reserved. Replace last-10-lines polling with incremental UTF-8 complete-line reader and 100 ms dispatcher event timer: accepted request plays configured tone and Saving clip banner, successful save shows custom message and invalidates library, rejected/failed request shows reason. No changes to capture settings. Center play/pause and nominal-frame stepping (WPF seeks by timestamp, not guaranteed exact frame on variable-rate video); per-recorded-stem peak waveforms are decoded only for selected clip in background, combined audio cannot distinguish uncaptured individual apps. Original mint G/play icon in toolbar, Explorer, installer and tray. Windows validation required. SmartScreen remains unsigned; verified code signing identity and reputation needed, no security bypass or public distribution.

### Beta.11
- Pending replay saves wait for the next closed video segment; immediate accepted feedback remains. Mux length follows video rather than shortest audio.
- Decoded paused frame previews, clickable waveforms and collapsible mixer, explicit taskbar identity and icon.
- Successful installer builds prune older versioned installers and associated generated sidecars, retaining one per flavor.
- Eight original vector icon concepts in branding/icon-concepts.svg; current icon retained pending selection.
- Windows smoke and replay regression tests pending.

### Beta.12
- Integrated seek/trim overlay across audio waveforms, compact ASCII mixer heading, display-only executable suffix removal, and fullscreen playback using the existing media element. Windows validation pending.

### Beta.13
- Fix case-insensitive fullscreen button/state collision that disabled trim and caused fullscreen failures; explicit coordinate hit-testing, continuous waveform baseline, video-corner fullscreen glyph and guarded transition. Windows runtime testing pending.

### Beta.14
- 1x–8x shared timeline zoom and horizontal navigation; 1280-bin waveform resolution; eight-frame thumbnail strip and custom library thumbnail; persistent per-clip bookmarks; per-selection trim undo/redo. Background decoding; no capture engine changes. Windows runtime tests pending.

### Beta.15 (editor polish)
- Pointer-centered timeline wheel zoom; refresh library immediately after custom thumbnail generation; compact trim history controls and Ctrl+Z/Ctrl+Y shortcuts. Replay feature milestone deferred to next beta. Windows runtime validation pending.

### Beta.16 (editor polish)
- Named and renameable bookmarks with migration of old timestamp-only bookmarks; linear 0.1x wheel zoom and 1x button steps; stretch timeline/waveforms on maximize and resize. Windows runtime testing pending.

### Beta.17
- Multiple configurable replay shortcuts using one shared buffer, optional 0–30 seconds post-roll, validation for duplicate/reserved shortcuts and buffer sizing. Whole-segment boundaries can add a few seconds. Windows runtime tests pending.

### Beta.18 (shortcut settings polish)
- Three optional replay shortcut rows with interactive key capture, duration presets/custom seconds, clear buttons and migration of prior configured shortcuts (a fourth is retained if already configured). Engine unchanged. Windows runtime validation pending.

### Beta.19
- Inline custom shortcut duration with seconds label; debounced automatic settings persistence with validation and last valid configuration retained; duplicate shortcut validation across primary and all optional slots. Windows runtime tests pending.

### Beta.20
- Clip notification presets (Goop Clipped, Gooped, Glipped, Clip Saved, Custom); selected text appears on accepted request. No replay overlay.
- Manual recording reuses replay encoder and spools closed segments plus audio to disk; button/tray toggle starts replay if needed, optional global shortcut while replay is running; separate recording notices, storage reserve, and encoder/buffer diagnostics. Windows compile and runtime validation pending.

### Beta.21
- Ten new themes, twelve additional notification choices, improved synthesized mechanical/digital shutter sounds. Clip acceptance banner includes selected duration including post-roll. Replay selects keyframe-aligned start and waits for sufficient closed segments, then caps mux duration without re-encoding video. Manual recording unchanged. Windows compile/runtime tests pending.

### Beta.22
- Bundled ten Kenney CC0 interface WAVs and the Freedesktop Canon DSLR shutter (CC BY-SA 3.0); consolidated Windows sounds and migrated old shutter selections. Assets are included in preview and tester installer, not downloaded at runtime. Windows sound testing pending.

### Beta.23
- Private-beta update discovery via trusted local/shared folder, version ranking, SHA256-verified installer staging and launcher handoff after capture/UI exit. Public GitHub release link remains available; no credentials embedded. Installer not run without user confirmation.
- Manual recording recovery: persist PCM format descriptors, reconstruct contiguous closed video segments and usable audio stems with existing mux, retain original scratch, alert on startup. Older scratch may be video-only. Windows compilation/runtime and real next-version update pending.

### Beta.24
- Automatically queue interrupted manual recording recovery on app launch or replay engine failure. Process one at a time, defer capture until recovery completes, notify without a modal prompt, and retain originals. Stable destination plus success marker prevents duplicate recovery from beta.24 onward. Manual retry remains available. Windows runtime test pending.

### Beta.25
- Restore manual recording recovery; launch only reports retained recordings and no automatic recovery queue remains. Retain beta.24 duplicate prevention and original scratch files. Add wrapped delayed hover help to all settings labels/controls, section headings and selected editor/actions, including disabled settings. Windows smoke and hover verification pending.

### Beta.26
- Label-only settings hover help. Custom WAV/MP3 notification import (local PCM WAV, first five seconds). Per-game capture profiles applied at the next replay start; default settings unchanged. Hardware/encoder-probed conservative recommendations require confirmation. Library sort and custom tags/search/filter. Storage reporting and opt-in age-based recycling of ordinary non-favorited GoopClip clips only while idle, with manual recordings, exports, selected clips, and recovery excluded. XAML verified structurally; Windows smoke/runtime pending.

### Beta.27
- Named multiple custom notification sounds, selectable range (up to five seconds) from WAV/MP3 with preview, rename and legacy sound migration. Shared theme-aware dialog helpers replace application InputBox and MessageBox prompts; native Windows file/folder pickers remain. Bookmark list moved beside favorite; add bookmark stays in editor. Structural XAML validation passed; Windows smoke/runtime pending.

### Beta.28
- Notification sound waveform and independent trim handles, click to reposition up to five-second range, exact editable times. Playback speed 0.25x–2x with synchronized stems. Discord, YouTube and original-quality export presets; original is full stream copy without trim/mixer changes. Thumbnail choices current, first bookmark and loudest waveform moment. Background exact duplicate scan selects extra nonfavored copies for manual review, never deletes. Initial mixer defaults for microphone, Discord and other separated audio. Multi-clip editing deferred. XAML structure validated; Windows smoke/runtime pending.


### 1.0.0-rc.1
- Owner confirmed beta.33 stable. Support RC versions in packaging, update ordering and launcher verification. Added Windows CI version-ordering regression and release acceptance checklist. No capture-engine changes. Windows hardware, signing, licensing and public release gates remain open.
