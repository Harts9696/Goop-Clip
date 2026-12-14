@echo off
setlocal
cd /d "%~dp0" || exit /b 1
if /i "%~1"=="-Local" goto build
git branch --show-current | findstr /x /c:"ongoing-changes" >nul
if errorlevel 1 (
  echo Switch to the Dev branch first with git switch ongoing-changes.
  exit /b 1
)
git pull --ff-only origin ongoing-changes || exit /b 1
:build
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0packaging\Run-Dev.ps1" %*
exit /b %errorlevel%
