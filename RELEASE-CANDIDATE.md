# GoopClip 1.0.0-rc.1

Source release candidate based on the owner-verified beta.33. Capture engine, default monitor capture and UI behavior unchanged.

## Local preview
Close the installed or preview app completely, then run:
```powershell
git pull
.\Build-GoopClip.cmd -Fast -SmokeTest
.\dist\GoopClip-preview\GoopClip.exe
```

## Full installer
```powershell
.\Build-GoopClip.cmd -Installer
.\dist\GoopClip-Setup-1.0.0-rc.1.exe
```

## Tester release
Use `-TesterInstaller` for the separate FFmpeg prerequisite variant. Do not distribute the bundled FFmpeg build until distribution terms, licenses and corresponding source requirements are reviewed. A signed installer needs a valid publisher certificate and signtool. A private source repository is not a publicly accessible update feed.

## Release gate
- Windows CI Rust tests, production build, PowerShell parsing, launcher compilation, version ordering.
- Smoke test and install over beta.33; confirm settings, favorites, sounds and media survive.
- Test 120 FPS NVENC capture, audio, replay, manual recording, screenshots, export and recovery.
- Test at least one AMD and Intel GPU; unsupported codecs remain experimental.
- Test trusted folder update from beta to RC, RC to higher RC and RC to stable, reject invalid checksums.
- Review dependency inventory, bundled sound notices, FFmpeg licensing and source obligations, certificate signing and verification.
- Confirm no user media or credentials enter the distribution package.

Status: candidate source prepared; Windows hardware, installer, licensing and signing gates remain open until independently verified.
