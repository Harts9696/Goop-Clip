# Dev.cmd handles the pull before loading this script so the latest build logic runs.
[CmdletBinding()]
param([switch]$Local, [switch]$SmokeTest)
$ErrorActionPreference='Stop'
$root=Split-Path -Parent $PSScriptRoot
Set-Location -LiteralPath $root

$mutex=[Threading.Mutex]::new($false,'Local\GoopClip.Desktop')
$acquired=$false
try{
 try{$acquired=$mutex.WaitOne(0)}catch [Threading.AbandonedMutexException]{$acquired=$true}
 if(!$acquired){throw 'Use Quit GoopClip (including the tray icon), then run Dev.cmd again.'}
}finally{
 if($acquired){$mutex.ReleaseMutex()}
 $mutex.Dispose()
}

# Match the installer's external FFmpeg selection for the smoke test as well.
$location=Join-Path $env:LOCALAPPDATA 'GoopClip\ffmpeg-location.txt'
if(Test-Path -LiteralPath $location -PathType Leaf){
 $bin=([IO.File]::ReadAllText($location)).Trim()
 if([IO.Path]::IsPathRooted($bin) -and (Test-Path -LiteralPath (Join-Path $bin 'ffmpeg.exe') -PathType Leaf) -and (Test-Path -LiteralPath (Join-Path $bin 'ffprobe.exe') -PathType Leaf)){
  $env:PATH="$bin;$env:PATH"
 }
}
$revision=git rev-parse --short=8 HEAD
if($LASTEXITCODE -ne 0){throw 'Could not identify the Dev revision.'}
Write-Host "Building GoopClip Dev $revision"
$target=Join-Path $root 'target'
cargo build --release --target-dir $target
if($LASTEXITCODE -ne 0){throw 'Engine build failed.'}

# Only stage the portable Dev files. Never run installer or release packaging.
$dir=Join-Path $target 'GoopClip-Dev'
foreach($part in 'engine','desktop','sounds'){
 [void][IO.Directory]::CreateDirectory((Join-Path $dir $part))
}
$exe=Join-Path $dir 'GoopClip-Dev.exe'
$csc=Join-Path $env:WINDIR 'Microsoft.NET\Framework64\v4.0.30319\csc.exe'
& $csc /nologo /target:winexe /platform:x64 /reference:System.Windows.Forms.dll /define:EXTERNAL_FFMPEG /win32icon:packaging\GoopClip.ico "/out:$exe" packaging\Launcher.cs
if($LASTEXITCODE -ne 0){throw 'Dev launcher compilation failed.'}
Copy-Item -LiteralPath 'target\release\goopclip.exe' -Destination "$dir\engine" -Force
Copy-Item -LiteralPath 'desktop\GoopClip.ps1' -Destination "$dir\desktop" -Force
Copy-Item -Path 'sounds\*' -Destination "$dir\sounds" -Recurse -Force
Copy-Item -LiteralPath 'packaging\GoopClip.ico','VERSION.txt','RELEASE-NOTES.txt','PENDING.md' -Destination $dir -Force
$revision | Set-Content -LiteralPath "$dir\GOOPCLIP-DEV.txt" -Encoding ASCII

Write-Host 'Testing the Dev launcher in a disposable profile...'
$test=Start-Process -FilePath $exe -WorkingDirectory $dir -ArgumentList '--smoke-test' -Wait -PassThru
if($test.ExitCode -ne 0){
 $log=Join-Path $env:LOCALAPPDATA 'GoopClip-Dev\launcher.log'
 if(Test-Path -LiteralPath $log){Get-Content -LiteralPath $log -Tail 30}
 throw 'Dev smoke test failed. Check that GoopClip is closed and FFmpeg is installed.'
}
Write-Host "GoopClip Dev $revision passed."
if(!$SmokeTest){Start-Process -FilePath $exe -WorkingDirectory $dir}
