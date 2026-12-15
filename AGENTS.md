# GoopClip development instructions

Read [CODEX-HANDOFF.md](CODEX-HANDOFF.md) and [PENDING.md](PENDING.md) at the start of a new session. Check the current code and Git history rather than treating historical documents as implementation truth.

## Branches and releases

- This is a Windows-native game recorder and single-clip editor. The product's existing behavior matters more than a rewrite or speculative new features.
- Normal development belongs on `ongoing-changes`. Inspect `git status`, the current branch and local changes before editing. Preserve other work. Never force-push, reset away local changes, or silently switch to a conflicting branch.
- Prefer local edits and incremental Dev builds for rapid iteration. Avoid pushing for every cosmetic adjustment; commit tested batches and push Dev when requested or agreed. Keep `PENDING.md` up to date and recommend a release batch after acceptance testing.
- **Do not publish, tag, merge/push to `main`, change the public updater feed, or bump the public version without explicit release approval.** A main push with a commit message starting `[publish-rc]` can publish an installer automatically. A request to push Dev is not release approval.
- Keep releases immutable. Never republish an existing tag. Preserve the single-file Windows tester installer and in-app Update/Later workflow.

## Non-negotiable product behavior

- Preserve smooth gameplay, capture resolution/FPS/bitrate and audio quality. Monitor capture remains the default; game-window capture is optional/experimental. Do not silently lower capture settings or add capture overhead.
- Independent audio tracks are a core selling point. Preserve separate per-app/process and microphone tracks, existing mixer controls, app detection, timestamps, and audio/video sync. Waveform batching or preview optimizations must never merge the recorded editable tracks. A combined recording cannot be separated afterward.
- Keep editor changes non-destructive; save/export new files. Retain per-app stems for edited saves that support separate tracks. Do not leak removed or muted content into edited exports or send unedited originals when extra edits are active.
- Keep automatic settings saving, existing profiles and migration/backup behavior, reversible edits, and windowed/fullscreen editing parity.
- Maintain modern themed WPF controls (including custom dropdowns; no native white boxes), accessible contrast, compact categorized settings, clean layout at small sizes and display scaling. Avoid unnecessary visual clutter, constant GPU work or distracting animation. Respect reduced motion.
- Keep screenshot/hotkey, game detection/profiles, replay recovery, export/history, recycle bin, thumbnail, notification, theme, and updater functionality. No push-to-talk or multi-clip editing. Multiple kept/masked/muted regions of **one clip** are intended and supported.

## Test and data safety

- GoopClip runs on native Windows with PowerShell **5.1** STA, WPF/.NET Framework, Rust MSVC and a compatible FFmpeg/ffprobe build. Use native Windows, not WSL, for desktop, WASAPI and GPU integration testing. Don't introduce a new runtime or framework without agreement.
- Run relevant tests for every functional change: `cargo test`, `cargo build --release`, and the Windows smoke test. Quit running GoopClip (including the tray) before staged builds. `.\Dev.cmd -Local -SmokeTest` tests the local checkout without pulling or launching the interactive editor. `.\Dev.cmd -Local` builds/smoke-tests/launches it for the owner.
- Smoke tests use disposable profiles and generated media; never use real clips, capture the user's desktop, modify startup, stop a live capture, or delete profile data as a test without explicit approval. Dev shares the regular clip library by default, so destructive UI tests require a disposable folder/clip.
- Add a focused regression test when fixing a bug. Run the full Windows Actions checks for release candidates; CI-only fixtures are not all run in the portable smoke test. Inspect actual logs and distinguish automation evidence from hardware/manual testing. Report any skipped or failing checks.
- Use existing worker cancellation and disposal patterns; don't leave FFmpeg, timers, output handles or processes alive. Scope environment variables to child processes and clear temporary export settings after launching.
- Do not commit real recordings, personal profiles, machine-local paths, diagnostics containing personal data, binaries, generated installer output, or credentials into this public repository.
- Summarize changes, tests, limitations and the simple next manual test; do not claim successful behavior on gaming hardware without testing it.
