param([string]$FfmpegDirectory, [string]$InnoCompiler, [switch]$SmokeTest, [switch]$Installer)
$ErrorActionPreference='Stop'
$root=Split-Path $PSScriptRoot
Set-Location -LiteralPath $root
function checked($exe, [string[]]$arguments) {
 & $exe @arguments
 if($LASTEXITCODE -ne 0){throw "$exe failed (exit $LASTEXITCODE)"}
}
# Existing -InnoCompiler builds still work; -Installer discovers common installations.
if($Installer -and !$InnoCompiler){
 $command=Get-Command ISCC.exe -ErrorAction SilentlyContinue
 if($command){$InnoCompiler=$command.Source}
 else{
  foreach($base in @("$env:ProgramFiles", "${env:ProgramFiles(x86)}", "$env:LOCALAPPDATA\Programs")){
   if(!$base){continue}
   $candidate=Join-Path $base 'Inno Setup 6\ISCC.exe'
   if(Test-Path -LiteralPath $candidate -PathType Leaf){$InnoCompiler=$candidate;break}
  }
 }
 if(!$InnoCompiler){throw 'Inno Setup 6 is required to build an installer. Install it or supply -InnoCompiler with the full path to ISCC.exe.'}
}
if($InnoCompiler){
 if(!(Test-Path -LiteralPath $InnoCompiler -PathType Leaf)){throw 'Inno Setup compiler not found. Supply the full path to ISCC.exe.'}
 $InnoCompiler=(Resolve-Path -LiteralPath $InnoCompiler).Path
}
if(!$FfmpegDirectory){$FfmpegDirectory=Split-Path (Get-Command ffmpeg.exe -ErrorAction Stop).Source}
$ff=Join-Path $FfmpegDirectory 'ffmpeg.exe'
$probe=Join-Path $FfmpegDirectory 'ffprobe.exe'
if(!(Test-Path -LiteralPath $ff -PathType Leaf) -or !(Test-Path -LiteralPath $probe -PathType Leaf)){throw 'Supply a directory containing both ffmpeg.exe and ffprobe.exe.'}
$filters=(& $ff -hide_banner -filters | Out-String)
if($LASTEXITCODE -ne 0 -or $filters -notmatch '\bgfxcapture\b'){throw 'FFmpeg must support gfxcapture (use the same build that passed capture testing).'}
$encoders=(& $ff -hide_banner -encoders | Out-String)
if($LASTEXITCODE -ne 0 -or $encoders -notmatch '\bh264_nvenc\b'){throw 'FFmpeg must support h264_nvenc.'}
checked $probe @('-version')
checked 'cargo' @('test')
checked 'cargo' @('build','--release')
$csc=Join-Path $env:WINDIR 'Microsoft.NET\Framework64\v4.0.30319\csc.exe'
if(!(Test-Path -LiteralPath $csc)){throw 'The Windows .NET Framework 4.x compiler is missing.'}
$version=(Get-Content -LiteralPath (Join-Path $root 'VERSION.txt') -Raw).Trim()
if($version -notmatch '^\d+\.\d+\.\d+(?:-beta\.\d+)?$'){throw 'VERSION.txt must contain a GoopClip release version.'}
$dist=Join-Path $root 'dist'
$stage=Join-Path $dist 'GoopClip-preview'
$mutex=New-Object Threading.Mutex($false,'Local\GoopClip.Desktop')
$acquired=$false
try{try{$acquired=$mutex.WaitOne(0)}catch [Threading.AbandonedMutexException]{$acquired=$true};if(!$acquired){throw 'Fully close GoopClip before rebuilding the preview.'}}finally{if($acquired){$mutex.ReleaseMutex()};$mutex.Dispose()}
$tokens=$null;$parseErrors=$null
$null=[System.Management.Automation.Language.Parser]::ParseFile((Join-Path $root 'desktop\GoopClip.ps1'),[ref]$tokens,[ref]$parseErrors)
if($parseErrors){$parseErrors|Format-List;throw 'Desktop script failed syntax validation.'}

function stagePackage([string]$destination){
 foreach($dir in @($destination,(Join-Path $destination 'engine'),(Join-Path $destination 'desktop'),(Join-Path $destination 'tools'))){[void][IO.Directory]::CreateDirectory($dir)}
 Copy-Item -LiteralPath (Join-Path $root 'target\release\goopclip.exe') -Destination (Join-Path $destination 'engine') -Force
 Copy-Item -LiteralPath (Join-Path $root 'desktop\GoopClip.ps1') -Destination (Join-Path $destination 'desktop') -Force
 Copy-Item -LiteralPath $ff,$probe -Destination (Join-Path $destination 'tools') -Force
 Get-ChildItem -LiteralPath $FfmpegDirectory -Filter '*.dll' -File | Copy-Item -Destination (Join-Path $destination 'tools') -Force
 $launcher=Join-Path $destination 'GoopClip.exe'
 checked $csc @('/nologo','/target:winexe','/platform:x64','/optimize+','/reference:System.Windows.Forms.dll',("/out:"+$launcher),(Join-Path $PSScriptRoot 'Launcher.cs'))
 Copy-Item -LiteralPath (Join-Path $PSScriptRoot 'PREVIEW.txt'),(Join-Path $PSScriptRoot 'BETA-TEST.md'),(Join-Path $root 'VERSION.txt') -Destination $destination -Force
 # Record exactly which third-party build is packaged. This is build evidence only,
 # not a substitute for license notices, corresponding source, or distribution review.
 $stageFF=Join-Path $destination 'tools\ffmpeg.exe'
 $stageProbe=Join-Path $destination 'tools\ffprobe.exe'
 $buildInfo=@("GoopClip $version","FFmpeg SHA256: $((Get-FileHash -LiteralPath $stageFF -Algorithm SHA256).Hash)","ffprobe SHA256: $((Get-FileHash -LiteralPath $stageProbe -Algorithm SHA256).Hash)")
 $buildInfo+=@(& $stageFF -version)
 if($LASTEXITCODE -ne 0){throw 'FFmpeg version probe failed.'}
 $buildInfo+=@(& $stageFF -L)
 if($LASTEXITCODE -ne 0){throw 'FFmpeg license probe failed.'}
 $buildInfo|Set-Content -LiteralPath (Join-Path $destination 'FFmpeg-build-info.txt') -Encoding UTF8
}
function smokePackage([string]$destination){
 $launcher=Join-Path $destination 'GoopClip.exe'
 $p=Start-Process -FilePath $launcher -ArgumentList '--smoke-test' -Wait -PassThru
 if($p.ExitCode -ne 0){throw 'Packaged UI smoke test failed. Check %LOCALAPPDATA%\GoopClip\launcher.log.'}
}
stagePackage $stage
if($SmokeTest){smokePackage $stage}
Write-Host "Preview application: $(Join-Path $stage 'GoopClip.exe')"

if($InnoCompiler){
 # Never package the reused preview directory: it could contain personal clips,
 # stale DLLs or unrelated test artifacts. Only package files from this clean stage.
 $installerStage=Join-Path $dist ('installer-stage-'+[guid]::NewGuid().ToString('N'))
 try{
  stagePackage $installerStage
  # A smoke test is mandatory for every installer build, even without -SmokeTest.
  smokePackage $installerStage
  checked $InnoCompiler @(('/DStageDir='+$installerStage),('/DAppVersion='+$version),('/O'+$dist),(Join-Path $PSScriptRoot 'GoopClip.iss'))
  $setup=Join-Path $dist "GoopClip-Setup-$version.exe"
  if(!(Test-Path -LiteralPath $setup -PathType Leaf)){throw 'Inno Setup did not produce the expected installer.'}
  $hash=(Get-FileHash -LiteralPath $setup -Algorithm SHA256).Hash.ToLowerInvariant()
  "$hash  $([IO.Path]::GetFileName($setup))"|Set-Content -LiteralPath ($setup+'.sha256') -Encoding ASCII
  Write-Host "Local test installer: $setup"
  Write-Host "SHA256: $hash"
  Write-Host 'Unsigned local test build. Do not redistribute until dependency and release terms are reviewed.'
 }finally{if(Test-Path -LiteralPath $installerStage){Remove-Item -LiteralPath $installerStage -Recurse -Force}}
}
