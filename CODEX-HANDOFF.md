# GoopClip — Codex development handoff

**Snapshot: 2026-12-14 (local US date).** This is a source-controlled handoff for continuing development in native Windows Codex. It is not a new release. Start with [AGENTS.md](AGENTS.md), then [PENDING.md](PENDING.md) for the evolving Dev changelog. The repository is public; keep private test data outside the repo.

## 1. Current project and version

- Repository: [Harts9696/Goop-Clip](https://github.com/Harts9696/Goop-Clip)
- Active development: [ongoing-changes](https://github.com/Harts9696/Goop-Clip/tree/ongoing-changes).
- Stable/distributed branch: `main`, at snapshot `149dfe48b1fda5c1cc1735c68a648d50feb44266`.
- Latest published version: [v1.0.0-rc.13](https://github.com/Harts9696/Goop-Clip/releases/tag/v1.0.0-rc.13), a prerelease distributed to testers. `VERSION.txt` remains `1.0.0-rc.13` on Dev as well; Dev displays its commit identifier, not a new public release number. The Rust crate version in Cargo.toml is separately `0.1.0`.
- Last verified functional Dev revision before these handoff docs: `cf2c74875a23344d9a5ae4d6f26d11946231f093`. [Windows Actions run 49462838089](https://github.com/Harts9696/Goop-Clip/actions/runs/49462838089) completed successfully: 18 Rust tests, Windows script/launcher checks, synthetic recovery, UI smoke, range numbering/colors/lanes, undo/redo, joined video, audio duration, retained stems, muted intervals, compressed black frames and portable Dev staging. Do not equate that with a real gaming-hardware acceptance test.
- Beta.29 was a tested baseline, followed by beta.30 and further release candidates; RC.13 and the current Dev branch supersede that historical state. Do not restart from beta.29, the old classic UI, or a new repository.
- Current objective: a polished, low-overhead Windows recorder and clip editor which the owner and testers can use daily. The owner prefers an efficient back-and-forth Dev loop and grouped public updates rather than an installer or release for every iteration.

## 2. Development setup and workflow

Use the owner's existing native Windows Git checkout of Goop-Clip. No need to clone again if it already exists. Open that directory in Codex in **Local** mode, not a disconnected cloud environment or separate worktree for the routine feedback loop. Use workspace-scoped permissions; if an operation needs access to installed tools or starts a Windows GUI, ask to allow the specific operation rather than disable security globally.

From a clean checkout, after quitting any installed or Dev GoopClip instance through the explicit Quit button or tray menu:

```powershell
git status
git switch ongoing-changes
git pull --ff-only origin ongoing-changes
git log -1 --oneline
```

If there are local edits, inspect them first and reconcile without discarding anything.

Tools already used for the project:

- Windows PowerShell 5.1 (STA), WPF + .NET Framework, Windows x64, Git.
- Rust stable MSVC toolchain and Windows C++ build tools.
- FFmpeg with `gfxcapture`, compatible encoders (NVENC for the primary test system), and ffprobe. The tester installer pins/validates a compatible Gyan FFmpeg 9.1 build; do not assume a generic package manager binary has gfxcapture.
- .NET Framework 64-bit C# compiler used to build `Launcher.cs`.
- Inno Setup 6 for actual installer packaging only. Routine Dev builds do not require rebuilding the installer.

### Fast local loop

```powershell
# Build/smoke-test the current local source without a pull or interactive launch.
.\Dev.cmd -Local -SmokeTest

# Build/smoke-test and open the current local source for manual acceptance.
.\Dev.cmd -Local

# Open the previous staged build without rebuilding, when no files changed.
.\target\GoopClip-Dev\GoopClip-Dev.exe
```

`-Local` must be the first flag. With no `-Local`, `.\Dev.cmd` requires the ongoing-changes branch, fast-forwards from origin and builds/tests/launches; that is still useful for fetching a remotely pushed iteration. Do not run a pulling command over uncommitted local work. A failed pull/build/smoke test stops the launch. Cargo reuses cached dependencies and unchanged build outputs, keeping routine rebuilds faster. The app's Dev title includes the current Git revision; uncommitted changes won't change that hash, so use git diff to identify them.

Additional useful checks:

```powershell
cargo test
cargo build --release
powershell.exe -NoProfile -NonInteractive -STA -ExecutionPolicy Bypass -File .\desktop\GoopClip.ps1 -SmokeTest
```

The last command uses the unpackaged Rust binary under target/release and assumes compatible FFmpeg/ffprobe are on PATH. Dev.cmd locates the tester's configured FFmpeg directory automatically. Read the current workflow for CI-only regression checks and packaging; a portable staged smoke run is intentionally lighter.

### Files and state

- Installed configuration/runtime: `%LOCALAPPDATA%\GoopClip`, preferences in `desktop.json`, previous-generation backup, game profiles in `game-profiles.json`. Installed default clip folder is the Windows Videos folder's GoopClip subfolder; users may choose another drive/folder.
- Dev configuration/runtime: `%LOCALAPPDATA%\GoopClip-Dev`. It follows the installed app's configured clip folder by default and shares library metadata (titles, favorites, bookmarks, custom preview cache). Settings, startup/update policy and runtime scratch state are separate. Dev disables auto-updates, startup registration and automatic deletion.
- **Dev edits and deletes affect the actual shared clips.** Do not test deletion or migration against the owner's real library. Select a disposable clip folder for destructive tests. Never reset or remove the installed profile to simulate a fresh launch. `-SmokeTest` creates isolated temporary state and synthetic media.
- The launcher mutex `Local\GoopClip.Desktop` prevents simultaneous packaged Dev and regular app sessions. Merely clicking X often hides the app; explicitly quit before launching another build.
- Outputs: `target\GoopClip-Dev` (portable staged build), `target\release` (Rust), `dist` (installer/packaged preview). Keep these generated outputs out of Git. Clip exports normally live in the clip folder's Exports subfolder. Do not commit a user's media or profile.

## 3. Architecture map

| File / area | Responsibility |
|---|---|
| `desktop/GoopClip.ps1` | Main Windows PowerShell 5.1 WPF app; embedded XAML and C# helpers, theme resources, library, media playback, settings, timer/worker orchestration, tray, recovery, notification and update UI, diagnostics and FFmpeg jobs. |
| `src/main.rs` | Rust CLI entry, encoder probe, manual FFmpeg recording, size-limited export and argument validation. Environment contract with desktop; dispatches replay/recovery/audio commands. |
| `src/replay.rs` | Windows replay engine, gfxcapture/video segments, hotkeys, precise buffer windows, game metadata, automatic process audio selection, capture/recovery orchestration, tests. |
| `src/replay/pcm.rs` | Timestamped PCM ring/chunks and streaming snapshots. Exact silent chunks stored as timing/length rather than large zero-filled allocations. Preserve timing and bounded memory. |
| `src/loopback.rs` | Standalone Windows audio loopback recording. Actual replay app routing lives in replay.rs; Windows dependencies include CPAL and WASAPI. |
| `packaging/Launcher.cs` | Native x64 GUI launcher, mutex, FFmpeg discovery, startup, updater/package validation and relaunch machinery. |
| `Dev.cmd`, `packaging/Run-Dev.ps1` | Branch-aware Dev iteration and local build, portable staging, isolated smoke test and launch. No installer creation. |
| `packaging/Build-Preview.ps1`, `GoopClip.iss`, `Ensure-FFmpeg.ps1` | Preview and single-file tester installer; external verified FFmpeg resolution, installer verification, timing and cleanup. |
| `packaging/Test-Workspace.ps1`, `Test-EditorResources.ps1` | Synthetic WPF layout, playback, colors, editor/export/track invariants, preview-worker resource checks. Dot-sourced by desktop smoke test where applicable. |
| `packaging/Test-Recovery.ps1`, `Test-Update.ps1`, `Test-DevCommand.ps1` | Synthetic replay recovery, updater/installer validation and branch-aware Dev command testing. |
| `.github/workflows/windows-preview.yml` | Windows CI tests/builds; Dev artifacts; separate gated main distribution job. |
| `VERSION.txt`, `PENDING.md`, `RELEASE-NOTES.txt`, `RELEASE-CANDIDATE.md` | Public version, accumulated unreleased work, release notes shipped to users, acceptance procedures. |

Helpful search anchors in the large desktop script (line numbers drift):

- Settings: `$prefs`, `readProfile`, `writeProfile`, `saveSettings`, `flushSettingsSave`, `effectiveCapture`, `detectedGame`, `Update-CaptureNotice`.
- Replay lifecycle: `startReplay`, `stopReplay`, `pumpReplayEvents`, `Test-TraySleep`, `Invoke-TraySleep`.
- UI and library: `paint`, `newThemedDialog`, `Update-WorkspaceLayout`, `refresh`, `renderWaveforms`, `pumpWaveforms`, `pumpEditorThumbnails`.
- Playback/edit: `updateMixer`, `syncLiveMix`, `mixFilter`, `setFullscreen`, `Switch-ClipPlayback`, `Paint-Ranges`, `drawTimeline`, `Update-Playhead`, `trimSnapshot`, `restoreTrim`, `resetEditorExtras`.
- Rendering: `Get-Keeps`, `Get-VideoEdits`, `Get-AudioCuts`, `Get-EditAudio`, `Get-RenderArguments`, `newJob`, `confirmDiscordQuality`.
- Diagnostics: `Start-ResourceTest`, `Start-ResourcePhase`, `Pump-ResourceTest`, `Complete-ResourceTest`.
- Updates: `rank`, `checkUpdates`, `pumpUpdates`; native launcher and Test-Update are part of this contract.

## 4. Product decisions to preserve

### Capture and reliability

- Smooth gameplay is more important than chasing a high benchmark. Keep monitor capture default; optional game-window capture is experimental. Tested primary configuration is native resolution, 120 FPS, 40 Mbps, H.264 NVENC and a 60-second replay. 240 FPS is experimental, not the default. User-tuned existing settings survive upgrades.
- Initial defaults: native, 120 FPS, High 40 Mbps, Minimal banner, 60 seconds, Monitor, Auto separate active apps on current Dev. Setup may recommend lower defaults for weak encoders; no silent downshifting. AMD/Intel hardware encoders and software fallback need broader tests.
- Replay shortcut defaults to Ctrl+Shift+F10, stop Ctrl+Shift+F11. Customizable primary and optional quick-save duration shortcuts, post-roll, manual recording and screenshots must remain functional. Optional screenshot binding can remain unset. Validate shortcut collisions.
- Automatic game labels/detection and per-game capture/audio profiles; friendly game names with fallback for unrecognized apps. Maintain game name separately from a custom clip title. Game-window capture uses a suitable detected window.
- Settings save automatically even while replay is active. Changes that need a capture restart are saved, clearly staged, and offered Apply/Later; make it explicit that restart clears unsaved buffer footage, never restart a running recorder without the intended action.
- Recovery must find completed segments and avoid corrupting originals. Preserve the existing recovery/retry and manual recovery paths. Always test failed capture, clean shutdown and FFmpeg child cleanup. Never delete recovery files to fix launch issues.

### Audio — core selling point

- Independent app/process tracks and separate microphone are required. Use Windows audio session and process-tree detection in Auto separate active apps; prioritizes audible active sessions, tracks up to 16 concurrent capturable app trees and avoids double capture of nested/repeated sessions. A new app starting mid-clip should be picked up when supported. Process-tree routing limitations, protected streams, missed very short initial sounds and the upper track limit are genuine constraints. Do not promise every possible Windows sound is capturable.
- Keep system/selected-app/one-app-separate/exclude modes compatible and preserve existing settings. Previously combined tracks cannot be split retrospectively. Do not optimize by combining separately recorded audio. Waveform decoding may batch tracks for analysis, which is distinct from capture, editing and playback.
- The MP4 has a playback mix (handler `GoopClip Mix`) and named independent tracks (`GoopClip Stem: <name>`) when separately captured. Mixer sliders should show readable capitalized app names without .exe (e.g. Spotifast). Keep per-track gains functional for playback and rendered sharing. App sound, chat, music and microphone should be independently adjustable; stems should not inherently double the playback mix.
- Existing mic noise suppression modes: Off, Balanced, Strong. No experimental neural/Krisp dependency and no push-to-talk. Avoid click/pops when switching clips; stale audio/waveform workers must be cancelled/closed.
- Preview uses separate media elements when stems are ready and a mixed playback fallback otherwise. Mute toggles must not erase mixer gains or pause/reset unrelated stems. Saved edited copies containing stems must receive the same intended time edits on every stem; share/Discord exports render the selected mix. Check audio on actual media, not just slider UI.

### UI and editing

- Modern, consistent theme-aware WPF interface. Use existing brush resources and custom control templates rather than native white Windows-style dropdowns. Title bar uses selected theme. Settings divided into clear compact categories; don't turn settings back into one long list. Hover-expansion help is optional.
- Preserve 31 refreshed themes, custom accent and date-driven holiday/season themes, optional Off, base palette restore. Evergreen Christmas snow caps, small snowman on search bar and subtle snowfall; stop animation when hidden/inactive and respect reduced motion.
- Clip library: compact search, game/date filters, favorites, game/title metadata, fast automatic thumbnails, custom thumbnails, multi-select for bulk deletion (not editing), right-click Delete affects only the chosen clip, Delete selected for intentional bulk deletion, Open Recycle Bin near it. Double-click title above video renames selected clip. Original clip files aren't overwritten by edits.
- Center play/pause icon and frame-step buttons under video. Speed is to the right of Set Thumbnail, separated/labeled distinctly from Zoom. Resolution labels include p. Click displayed video to pause/resume; F or fullscreen button toggles full view. Fullscreen keeps a single combined waveform and synchronized editing/seek state. Wheel/zoom should be smooth and anchored. Fullscreen behavior must match windowed edits.
- Customizable notification banner position, Minimal default and smaller presets, notification text and sound import with waveform-based exact trim and custom name. High-quality custom or built-in sounds; avoid restoring disliked shutter defaults.
- Discord target size (default 10 MB) with a modern warning if meeting target would compromise quality. Preserve presets, export progress, drag-to-Discord, history, file-size verification, and Original behavior as documented below.
- Do not add multi-clip editing. Multiple segments of a **single** clip are supported and distinct from composing multiple source clips.

## 5. Pending Dev work already implemented

See [PENDING.md](PENDING.md). These are changes since RC.13, not features to implement a second time:

1. Double-click rename above video.
2. Resource improvements: visible/nearby thumbnail decoding, reuse controls, dispose batch workers, new saves prioritized; silent PCM storage and bounded-block streaming; park paused decoders after eight seconds hidden/minimized and restore editor state; idle timers stop, timeline cursor updates avoid recreating controls, holiday animation cadence reduced; waveform batches of up to four tracks on supported durations; cancel obsolete preview tasks.
3. Diagnostics **Measure resources** samples the app process tree and GPU engine counters. Measure replay off first, then replay on with open/minimized/tray phases, restoring window state. Warm-up allows preview-decoder parking. Working set may count shared pages twice; private bytes are committed memory; CPU normalized to entire machine; GPU counters are observed peak activity per engine type, not total GPU utilization. Missing/zero readings do not prove inactivity. Do not compare incompatible samples or promise a percentage saving independently of hardware/settings.
4. Dev follows the installed clip library by default, separate settings, no automatic deletion. Dev.cmd -Local supports existing local checkout iteration.
5. Auto per-app audio default and expanded tracking behavior (see audio policy above).
6. While replay runs, minimize to tray and adjustable inactivity sleep-to-tray under Settings > Automation, default five minutes, with Off option. Replay and hotkeys continue. Editing/playback, fullscreen, active jobs, dialogs, dragging and diagnostics prevent auto-hide. With replay off, minimize uses the taskbar. Explicit quit still exits.
7. Single-clip multi-region editor with trim, black screens, audio mutes, colors and numbered handles (details below).

### Current timeline implementation — important

- Right-click **video thumbnail strip** for Add trim bar or Add black screen. Trim splits a kept section into two around a gap, or adds a kept section in an excluded gap. Kept intervals render chronologically and concatenate without gaps. Black screen is a video-only mask; audio continues unless there's also a mute.
- Right-click **waveform area** for Add audio mute. Mute silences all audio in its source-time interval; it doesn't remove time or alter video. Multiple overlapping or separate intervals are supported, including overlaps with trims/blackouts. This is currently global across audio tracks, not per-track mute-region editing. The existing mixer is still per-app.
- Filmstrip holds video edits (two sublanes if blackouts exist), audio mute overlays the waveform area; both available in fullscreen. The playing preview remains clickable. Test actual layout with a loaded clip, zoom, narrow windows and full-screen.
- Cool trim colors, warm blackout colors, purple mute colors. Both handles match their pair and the shaded range. Numbering is contiguous among **active** pairs; delete Trim 1 and the next kept segment becomes Trim 1; when all blackouts/mutes are gone, new ones start at 1. Internal color IDs remain stable for surviving pairs and free IDs can be reused. Colors repeat after eight IDs per category. Tiny ranges may use short labels or tooltips, depending on width. Initial single-trim view uses the theme accent.
- In the desktop script, `$script:begin/end` are the primary kept range; `keeps`, `masks`, and `mutes` hold additional range objects with source offsets A/B and color Id. `Get-Keeps` returns ordered primary + extra kept ranges. Keep non-overlapping kept sections and never let trim/blackout/mute shift to output-time coordinates. `Get-RangeNumber` is separate from color identity. History snapshots include all three edit types and primary ID. Undo, redo, remove, reset and clip switching must all work.
- Preview: `Update-Playhead` shows the black overlay and calls audio sync on mute transitions; `syncLiveMix` uses `Test-AudioRangeMute` while leaving gains unchanged. Preview muting follows playback timer/decoder position, so it is not sample-exact at the GUI boundary.
- Rendering: `Get-VideoEdits` blackens original-time ranges and selects kept frames with adjusted PTS. `Get-AudioCuts` uses a sample-evaluated mute expression (aeval) **before** splitting/atrim/concat; overlap must remain silent, not cancel. `Get-EditAudio` applies it to mix and retained stems. `Get-RenderArguments` saves new MP4; size-target export uses Rust with `GOOPCLIP_EDIT_VIDEO`, `GOOPCLIP_EDIT_LENGTH`, `GOOPCLIP_MIX_FILTER`. Clear those environment values after launch. Do not bypass an active edit via Original or drag original; Original with extra ranges renders at source resolution. AAC encode/decode may have boundary artifacts, so verify interior silence and surrounding audio. Originals stay unchanged; edits are session state until saved/rendered.
- Prior automated check in `Test-Workspace.ps1` verifies numbered pair colors, undo/redo/removal/reset, bands in correct lanes, selected output length, frame pixel colors, track handler names, and decoded PCM RMS for muted and audible intervals in saved and compressed outputs. The latest code passed CI. Real PC layout, interaction and playback feedback is the next acceptance gate.

## 6. Manual acceptance before next release

Start with existing local Dev, not installer. Create disposable test recordings; use a separate test folder if deleting/recovering.

- Timeline: add several trim pairs; remove first, middle, last; confirm contiguous labels and consistent remaining colors. Remove all blackouts/mutes and re-add. Drag handles; undo/redo; reset; zoom; switch clips and ensure edits reset. Fullscreen F and click play/pause. Check strip/waveform overlay placement and readability at 100/125/150% display scaling and narrow window size.
- A/V editing: record distinct game, chat, music and mic tracks. Set different levels, trim out a middle region, add several overlapping mutes and blackouts, including a mask spanning removed footage. Verify preview sound resumes, no timeline drift, black-only region retains sound, mute-only retains picture. Save edited copy, reopen, verify separate stems still respond to independent sliders. Export Original and Discord size-target; inspect actual files for correct joins, duration, sound, black/muted intervals and size; ensure no unmodified original can be dragged accidentally while edits active. Verify normal unedited export still behaves as before.
- Audio capture: Auto separate active apps, start an app mid-replay, quiet and short sounds, multiple same-name processes, microphone and music. Inspect the actual resulting tracks (ffprobe or mix each stem) and absence of doubled audio. Repeat with manual system/selected/exclude mode as applicable. No need to intentionally record real private conversations.
- Capture performance: extended gameplay on the owner's Windows 11 / NVIDIA hardware using identical scene and native/120/40 settings. Verify frame pacing and sync, save several replays from tray. Test settings saved while replay is running, Apply/Later, capture restart, screenshot, optional game-window mode, recovery of a disposable interrupted buffer, manual record, and clean process shutdown. Watch actual CPU/GPU/working set/private memory; do not infer GPU state from zero counters.
- Resource test: Diagnostics > Measure resources with replay off, then on (open/minimized/tray). Wait for all phases. Compare like-for-like settings and repeat if samples unavailable. Check paused decoder releases and restoring same editor playhead/gains. Prior resource samples showed lower editor resource usage in the tray, but earlier counter sampling was unreliable. Establish a fresh, comparable baseline before making quantitative claims.
- Tray: replay running sends minimize to tray; short timer or five-minute default hides only while idle; Off works; playback/editing/modal/job prevents sleep; quick save while hidden; reopen; explicit Quit stops child processes. Verify normal minimize with replay off.
- Library/appearance: old clips visible, thumbnails quickly when newly saved, rapid clip switch no clicks, rename, search/filter/favorite/recycle+restore disposable clip, themed title bar/dropdowns/holiday effects and optional hover. Preferences persist.
- Public-release checks (only when approved): RC.13 upgrade via Update and Later, startup automatic replay doesn't block update, updater verifies package before stopping replay, installer launches app and automatic replay starts without argument failures. Validate clean Windows PC without Rust/Git, reinstall preserves settings/library; broader AMD/Intel and multiple display configurations remain open.

## 7. Publishing workflow (not authorized by this handoff)

1. Finish Dev changes and acceptance checks, update `PENDING.md`, run Windows CI. Recommend batching; only proceed after the owner explicitly approves publishing to testers.
2. Inspect latest main, current release tags and updater ranking logic. Merge the approved Dev batch intentionally; retain existing user profiles and data migrations. Choose the next unused, compatible RC number (RC.14 is the logical next **if still unused and approved**). Update VERSION.txt and release notes; the current workflow expects RC-style version strings. A stable v1.0 final release would need its own explicit review and any necessary workflow changes.
3. Build/check locally when appropriate: `.\Build-GoopClip.cmd -Fast -SmokeTest` for preview; `.\Build-GoopClip.cmd -TesterInstaller` for single-file tester with Inno Setup. `-Installer` is the local bundled flavor, not the public tester. Preserve SHA-256 and existing dependency verification; verify the published package and avoid redundant recompression. Unsigned installer warnings are an outstanding distribution limitation; do not bypass OS protections or claim signing is done.
4. Read actual `.github/workflows/windows-preview.yml`: only a push to main beginning with the release marker `[publish-rc]` triggers the gated prerelease publishing job, after validation. Do not run this trigger for Dev or handoff work. The workflow creates a fresh versioned tester EXE and SHA-256 asset. Never overwrite an existing release/tag. Verify Actions success, assets, checksum, and live updater compatibility. The test workflow includes an RC.13-specific live-feed step; ensure the next approved upgrade gets an appropriate equivalent test.
5. Existing tester installs use Settings > Updates; they can choose Update or Later, and should retain settings and library. New users download only the single GoopClip-Tester-Setup executable from GitHub Releases, not Dev, a repository ZIP, or the local bundled flavor. FFmpeg is reused or fetched by the installer with pinned validation. Signing and broader hardware acceptance remain pre-stable-release gates.
6. Keep ongoing-changes aligned with the published baseline after approval and start a fresh pending batch. Don't silently publish updates with each tweak.

## 8. First prompt for Codex

Open the existing Windows checkout in local mode after fetching ongoing-changes; paste:

> Continue development of GoopClip from the existing ongoing-changes branch. Read AGENTS.md, CODEX-HANDOFF.md and PENDING.md. Inspect git status and the current branch and preserve all local changes. Do not publish, merge to main, bump the version or create an installer. First verify the local development environment and current Dev baseline; run the isolated build/smoke test without fetching again. Then give me the short manual test checklist for the new trim/blackout/audio-mute tools. Do not redesign or add features until I give feedback. For future changes, work locally and use Dev.cmd -Local to stage/test, maintain pending notes, and recommend a release only when the tested batch is ready.

The ongoing conversation is not required to understand the project's main invariants. Keep this handoff and AGENTS.md accurate as architecture changes; maintain PENDING.md as the current status rather than accumulating conflicting instructions. The repository and recent test results are authoritative for implemented behavior. Ask the owner for new priorities when necessary, not for information already recorded here.
