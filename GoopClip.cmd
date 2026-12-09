@echo off
setlocal
cd /d "%~dp0"
cargo build --release
if errorlevel 1 goto failed
powershell.exe -NoProfile -STA -ExecutionPolicy Bypass -File "%~dp0desktop\GoopClip.ps1"
if errorlevel 1 goto failed
exit /b 0
:failed
pause
exit /b 1
