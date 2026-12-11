# Beta.32

- Build local preview with Build-GoopClip.cmd -Fast; test with -Fast -SmokeTest. Full installer: -Installer. Note stage timings and compare installer size/time.
- Kill capture engine during a recording; confirm retained closed segments are recovered when possible and replay retries. Verify intentional stops do not trigger recovery.
- Hover replay status for live encoder metrics; test stability of 120 FPS monitor capture.
- Settings > Storage: calculate storage breakdown, inspect game statistics and screenshot gallery; copy/open PNG.
- Discord export: test a short clip, warning and recommended settings for longer clip; verify H.264 remains default. Experimental NVIDIA HEVC and AV1 export may require compatible hardware and Windows playback codec support.
- Profile editor pre-fills detected game. Check automatic settings and update polling. The private beta update path requires trusted folder and checksum; public releases and signing certificate are not supplied.
- Optional installer signing: -SigningThumbprint <certificate thumbprint> -SignTool <path to signtool.exe>. Do not distribute unsigned builds or until dependency terms have been reviewed.
