# GoopClip beta.30 testing

Build from main with `Build-GoopClip.cmd -Installer -SmokeTest`. Close the running tray app before installing the new setup executable.

- Verify monitor capture remains selected by default; test 120 FPS NVENC replay, mic and Discord audio, playback smoothness, and normal recording.
- Start WoW Forever, clip while focused, and confirm the game label; repeat with a different game. For new games, add the executable under Automation.
- Create a game profile under Capture, including audio mode and mic settings. Select Match running game and restart replay with that game running. Verify saved resolution, audio tracks and duration. Profiles apply at start, not mid-buffer.
- End the capture engine unexpectedly using Task Manager (not the Stop button). Verify a restart within the bounded retry interval; wait for replay to refill. Intentional stops must not restart. Interrupted files remain on disk; manual recording recovery is unchanged.
- Export a clip and visit Settings > Storage > Export history. Verify file, size, date and opening its location.
- Set a screenshot keybind and press it in a game; verify PNG under Screenshots in the clip folder. Clear it and check the tray Take screenshot action still works. Screenshots use monitor capture, even in game window mode.
- Test all six banner positions and restart the app to verify persistence.
- Stop replay, select Game window (experimental), start a listed game, then replay. Alt-tab and verify the clip contains the selected game only. If capture fails, switch back to Monitor. Window capture depends on Windows Graphics Capture and game compatibility.
- Regression: trim, export progress, sound imports, favorite/rename, multi-selection/delete/drag, automatic settings saving, tray and installer upgrade.
