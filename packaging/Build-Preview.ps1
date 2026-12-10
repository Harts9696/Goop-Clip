param([string]$FfmpegDirectory, [string]$InnoCompiler, [switch]$SmokeTest)
$ErrorActionPreference='Stop'
$root=Split-Path $PSScriptRoot
Set-Location -LiteralPath $root
function checked($exe, [string[]]$arguments) {
 & $exe @arguments
 if($LASTEXITCODE -ne 0){throw "$exe failed (exit $LASTEXITCODE)"}
}
if(!$FfmpegDirectory){$FfmpegDirectory=Split-Path (Get-Command ffmpeg.exe -ErrorAction Stop).Source}
$ff=Join-Path $FfmpegDirectory 'ffmpeg.exe'
$probe=Join-Path $FfmpegDirectory 'ffprobe.exe'
if(!(Test-Path -LiteralPath $ff) -or !(Test-Path -LiteralPath $probe)){throw 'Supply a directory containing both ffmpeg.exe and ffprobe.exe.'}
$filters=(& $ff -hide_banner -filters | Out-String)
if($LASTEXITCODE -ne 0 -or $filters -notmatch '\bgfxcapture\b'){throw 'FFmpeg must support gfxcapture (use the same build that passed capture testing).'}
$encoders=(& $ff -hide_banner -encoders | Out-String)
if($LASTEXITCODE -ne 0 -or $encoders -notmatch '\bh264_nvenc\b'){throw 'FFmpeg must support h264_nvenc.'}
checked $probe @('-version')
checked 'cargo' @('test')
checked 'cargo' @('build','--release')
$csc=Join-Path $env:WINDIR 'Microsoft.NET\Framework64\v4.0.30319\csc.exe'
if(!(Test-Path -LiteralPath $csc)){throw 'The Windows .NET Framework 4.x compiler is missing.'}
$dist=Join-Path $root 'dist'
$stage=Join-Path $dist ('GoopClip-preview-'+(Get-Date -Format 'yyyyMMdd-HHmmss')+'-'+[guid]::NewGuid().ToString('N').Substring(0,6))
foreach($dir in @($stage,(Join-Path $stage 'engine'),(Join-Path $stage 'desktop'),(Join-Path $stage 'tools'))){[void][IO.Directory]::CreateDirectory($dir)}
Copy-Item -LiteralPath (Join-Path $root 'target\release\goopclip.exe') -Destination (Join-Path $stage 'engine')
Copy-Item -LiteralPath (Join-Path $root 'desktop\GoopClip.ps1') -Destination (Join-Path $stage 'desktop')
Copy-Item -LiteralPath $ff,$probe -Destination (Join-Path $stage 'tools')
Get-ChildItem -LiteralPath $FfmpegDirectory -Filter '*.dll' -File | Copy-Item -Destination (Join-Path $stage 'tools')
$launcher=Join-Path $stage 'GoopClip.exe'
checked $csc @('/nologo','/target:winexe','/platform:x64','/optimize+','/reference:System.Windows.Forms.dll',("/out:"+$launcher),(Join-Path $PSScriptRoot 'Launcher.cs'))
Copy-Item -LiteralPath (Join-Path $PSScriptRoot 'PREVIEW.txt') -Destination $stage
if($SmokeTest){
 $p=Start-Process -FilePath $launcher -ArgumentList '--smoke-test' -Wait -PassThru
 if($p.ExitCode -ne 0){throw 'Packaged UI smoke test failed. Check %LOCALAPPDATA%\GoopClip\launcher.log.'}
}
if($InnoCompiler){
 checked $InnoCompiler @(('/DStageDir='+$stage),('/O'+$dist),(Join-Path $PSScriptRoot 'GoopClip.iss'))
}
Write-Host "Preview application: $launcher"
