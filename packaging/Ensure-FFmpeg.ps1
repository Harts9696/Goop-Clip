param(
 [Parameter(Mandatory=$true)][ValidateSet('Check','Install')][string]$Mode,
 [string]$ArchivePath,
 [string]$StateDirectory=(Join-Path $env:LOCALAPPDATA 'GoopClip')
)
$ErrorActionPreference='Stop'
$expectedHash='F9A83BE8F97B8989A223A15E4AF234ACCD0842BACF7C126AF5A3AAE759785E48'
[void][IO.Directory]::CreateDirectory($StateDirectory)
$locationFile=Join-Path $StateDirectory 'ffmpeg-location.txt'
$dependencyRoot=Join-Path $StateDirectory 'dependencies'
$log=Join-Path $StateDirectory 'dependency-install.log'
function logMessage([string]$message){
 try{Add-Content -LiteralPath $log -Value ("{0:o} {1}" -f [DateTimeOffset]::Now,$message) -Encoding UTF8}catch{}
}
function testTools([string]$directory){
 try{
  if(!$directory -or ![IO.Path]::IsPathRooted($directory)){return $false}
  $ff=Join-Path $directory 'ffmpeg.exe'
  $probe=Join-Path $directory 'ffprobe.exe'
  if(!(Test-Path -LiteralPath $ff -PathType Leaf) -or !(Test-Path -LiteralPath $probe -PathType Leaf)){return $false}
  $filters=(& $ff -hide_banner -filters | Out-String)
  if($LASTEXITCODE -ne 0 -or $filters -notmatch '\bgfxcapture\b'){return $false}
  $encoders=(& $ff -hide_banner -encoders | Out-String)
  if($LASTEXITCODE -ne 0 -or $encoders -notmatch '\b(h264_nvenc|h264_amf|h264_qsv|libx264)\b'){return $false}
  & $probe -version | Out-Null
  return ($LASTEXITCODE -eq 0)
 }catch{return $false}
}
function setLocation([string]$directory){
 $tmp=Join-Path $StateDirectory ('ffmpeg-location-'+[guid]::NewGuid().ToString('N')+'.tmp')
 try{
  $directory|Set-Content -LiteralPath $tmp -Encoding UTF8
  Move-Item -LiteralPath $tmp -Destination $locationFile -Force
 }finally{if(Test-Path -LiteralPath $tmp){Remove-Item -LiteralPath $tmp -Force -ErrorAction SilentlyContinue}}
 logMessage "Compatible FFmpeg selected: $directory"
}
function findTools {
 $candidates=@()
 if(Test-Path -LiteralPath $locationFile -PathType Leaf){
  try{$candidates+=((Get-Content -LiteralPath $locationFile -Raw).Trim())}catch{}
 }
 if(Test-Path -LiteralPath $dependencyRoot -PathType Container){
  $candidates+=@(Get-ChildItem -LiteralPath $dependencyRoot -Directory -Filter 'ffmpeg-9.1*'|ForEach-Object {Join-Path $_.FullName 'bin'})
 }
 $candidates+=@($env:PATH -split ';')
 $candidates+=@([Environment]::GetEnvironmentVariable('Path','User') -split ';')
 $candidates+=@([Environment]::GetEnvironmentVariable('Path','Machine') -split ';')
 $candidates+=Join-Path $env:LOCALAPPDATA 'Microsoft\WinGet\Links'
 foreach($candidate in @($candidates|Where-Object {$_}|ForEach-Object {[Environment]::ExpandEnvironmentVariables($_.Trim().Trim('"'))}|Select-Object -Unique)){
  if(testTools $candidate){return $candidate}
 }
 return $null
}
try{
 if($Mode -eq 'Check'){
  $existing=findTools
  if($existing){setLocation $existing;exit 0}
  logMessage 'No compatible FFmpeg found; download required.'
  exit 10
 }
 if(!$ArchivePath -or !(Test-Path -LiteralPath $ArchivePath -PathType Leaf)){throw 'Verified FFmpeg archive was not supplied.'}
 if((Get-FileHash -LiteralPath $ArchivePath -Algorithm SHA256).Hash -ne $expectedHash){throw 'FFmpeg archive SHA-256 verification failed.'}
 [void][IO.Directory]::CreateDirectory($dependencyRoot)
 $stage=Join-Path $dependencyRoot ('download-stage-'+[guid]::NewGuid().ToString('N'))
 try{
  Expand-Archive -LiteralPath $ArchivePath -DestinationPath $stage
  $extracted=Join-Path $stage 'ffmpeg-9.1-full_build'
  if(!(testTools (Join-Path $extracted 'bin'))){throw 'Downloaded FFmpeg failed the capture capability check.'}
  $destination=Join-Path $dependencyRoot 'ffmpeg-9.1'
  if(Test-Path -LiteralPath $destination){$destination=Join-Path $dependencyRoot ('ffmpeg-9.1-'+[guid]::NewGuid().ToString('N'))}
  # Keep the provider's complete extracted archive, including its notices.
  Move-Item -LiteralPath $extracted -Destination $destination
  setLocation (Join-Path $destination 'bin')
  logMessage 'FFmpeg downloaded archive verified and installed.'
 }finally{if(Test-Path -LiteralPath $stage){Remove-Item -LiteralPath $stage -Recurse -Force -ErrorAction SilentlyContinue}}
 exit 0
}catch{
 logMessage $_.Exception.Message
 exit 1
}
