# RC.15 release batch

See [release notes](RELEASE-NOTES.txt) for RC.15. This batch is approved for the gated Windows release workflow; publication depends on CI success.

- Use the sidebar button beside the GoopClip logo to hide or show the library. The editor uses the extra space and remembers the layout across launches.

- When a game exits after successful replay saves, New clips shows that session in a two-column overlay above the dimmed editor. Open a clip or choose Continue to return. Settings > Notifications controls this behavior.

- Share offers 10, 25, 50, 100 and 500 MB shortcuts plus Custom (1-1000 MB). Export and copy file puts a successful, still-current export on the clipboard for Ctrl+V. Original quality retains its separate behavior.

- Use the magnifying glass or Ctrl+K to find actions and settings. The Share panel has a themed droplet, live output summary and clearer completion feedback. Empty states and the saved time in the status bar have been refreshed.

- Right-click any numeric Share shortcut to save a different target size. Custom remains available for one-off exports.

- The Goop base theme adds lime drips, glossy controls and a bubbling slime pool in the empty editor. Turn automatic themes off to keep it visible during holidays.

- Previous and next frame use recorded video timestamps, queue rapid clicks while indexing and reuse four recent previews. The first step may take longer on long recordings. Check reverse stepping, scrubbing and playback resume on native high-FPS clips.

- Game and audio labels hide trailing process IDs. Same-name tracks get separate numbered labels in the mixer and waveforms. The recorder keeps its original process identifiers and independent tracks.

- Repository housekeeping: ignore local clips, replay scratch directories and generated video files to prevent accidental Git staging. Existing recordings and recovery behavior are unaffected.

Keep development on ongoing-changes. Batch tested changes and wait for explicit approval before publishing another update.
