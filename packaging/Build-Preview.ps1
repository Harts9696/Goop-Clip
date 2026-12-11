param([string]$FfmpegDirectory, [string]$InnoCompiler, [switch]$SmokeTest, [switch]$Installer, [switch]$TesterInstaller, [switch]$Fast, [string]$SignTool, [string]$SigningThumbprint)
$ErrorActionPreference='Stop'
$root=Split-Path $PSScriptRoot
Set-Location -LiteralPath $root
$buildClock=[Diagnostics.Stopwatch]::StartNew()
function stageTime([string]$label){Write-Host ('[{0:mm\:ss}] {1}' -f $buildClock.Elapsed,$label)}
if($Fast -and ($Installer -or $TesterInstaller -or $InnoCompiler)){throw '-Fast is for local preview builds only.'}
function checked($exe, [string[]]$arguments) {
 & $exe @arguments
 if($LASTEXITCODE -ne 0){throw "$exe failed (exit $LASTEXITCODE)"}
}
# Existing -InnoCompiler builds still work; -Installer discovers common installations.
if(($Installer -or $TesterInstaller) -and !$InnoCompiler){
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
$FfmpegDirectory=(Resolve-Path -LiteralPath $FfmpegDirectory).Path
$ff=Join-Path $FfmpegDirectory 'ffmpeg.exe'
$probe=Join-Path $FfmpegDirectory 'ffprobe.exe'
if(!(Test-Path -LiteralPath $ff -PathType Leaf) -or !(Test-Path -LiteralPath $probe -PathType Leaf)){throw 'Supply a directory containing both ffmpeg.exe and ffprobe.exe.'}
$filters=(& $ff -hide_banner -filters | Out-String)
if($LASTEXITCODE -ne 0 -or $filters -notmatch '\bgfxcapture\b'){throw 'FFmpeg must support gfxcapture (use the same build that passed capture testing).'}
$encoders=(& $ff -hide_banner -encoders | Out-String)
if($LASTEXITCODE -ne 0 -or $encoders -notmatch '\bh264_nvenc\b'){throw 'FFmpeg must support h264_nvenc.'}
checked $probe @('-version')
stageTime 'Rust validation';if(!$Fast){checked 'cargo' @('test')}
stageTime 'Compiling release engine';checked 'cargo' @('build','--release')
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
$tokens=$null;$parseErrors=$null
$null=[System.Management.Automation.Language.Parser]::ParseFile((Join-Path $PSScriptRoot 'Ensure-FFmpeg.ps1'),[ref]$tokens,[ref]$parseErrors)
if($parseErrors){$parseErrors|Format-List;throw 'FFmpeg prerequisite script failed syntax validation.'}

function collectRustNotices([string]$destination){
 # Inventory the actual resolved Windows dependency graph, not merely direct dependencies.
 $metadataJson=(& cargo metadata --locked --format-version 1 --filter-platform x86_64-pc-windows-msvc | Out-String)
 if($LASTEXITCODE -ne 0){throw 'Cargo dependency inventory failed.'}
 $metadata=$metadataJson|ConvertFrom-Json
 $resolved=@($metadata.resolve.nodes|ForEach-Object {$_.id})
 $noticeRoot=Join-Path $destination 'ThirdParty'
 [void][IO.Directory]::CreateDirectory($noticeRoot)
 $missingNotices=@()
 $report=@('GoopClip Windows dependency inventory','Generated from cargo metadata. Review license terms and missing notices before distribution.','')
 foreach($package in @($metadata.packages|Where-Object {$_.id -ne $metadata.resolve.root -and $resolved -contains $_.id}|Sort-Object name,version)){
  $label="$($package.name)-$($package.version)"
  $packageRoot=Split-Path -Parent $package.manifest_path
  $files=@(Get-ChildItem -LiteralPath $packageRoot -File -Force|Where-Object {$_.Name -match '^(LICENSE|LICENCE|COPYING|COPYRIGHT|NOTICE|UNLICENSE)([-_.].*|$)'})
  if($package.license_file){
   $explicit=Join-Path $packageRoot $package.license_file
   if(Test-Path -LiteralPath $explicit -PathType Leaf){$files+=Get-Item -LiteralPath $explicit}
  }
  # dasp_sample 0.11.0 omits repository-level license files from its crate archive.
  # Use the upstream MIT alternative from the verified 0.11.0 release-preparation revision.
  if(!$files.Count -and $package.name -eq 'dasp_sample' -and $package.version -eq '0.11.0' -and $package.license -eq 'MIT OR Apache-2.0'){
   $fallback=Join-Path $PSScriptRoot 'licenses\dasp_sample-0.11.0'
   $files=@(Get-ChildItem -LiteralPath $fallback -File)
  }
  $files=@($files|Sort-Object FullName -Unique)
  $report+="$label | $($package.license) | notices: $(($files|ForEach-Object {$_.Name}) -join ', ')"
  if(!$files.Count){$report+='  REVIEW: no root license/notice file found.';$missingNotices+=$label;continue}
  if($package.license -notin @('MIT','Apache-2.0','MIT OR Apache-2.0','Apache-2.0 OR MIT','(MIT OR Apache-2.0) AND Unicode-3.0')){
   $report+='  REVIEW: license expression needs review.';$missingNotices+=$label
  }
  $noticeDir=Join-Path $noticeRoot $label
  [void][IO.Directory]::CreateDirectory($noticeDir)
  foreach($file in $files){Copy-Item -LiteralPath $file.FullName -Destination $noticeDir -Force}
 }
 # Cargo metadata does not enumerate the linked Rust standard library itself.
 $sysroot=(& rustc --print sysroot | Out-String).Trim()
 if($LASTEXITCODE -ne 0 -or !$sysroot){throw 'Unable to locate the Rust toolchain license notices.'}
 $rustDocs=Join-Path $sysroot 'share\doc\rust'
 $rustNotice=Join-Path $rustDocs 'COPYRIGHT-library.html'
 if(!(Test-Path -LiteralPath $rustNotice -PathType Leaf)){$rustNotice=Join-Path $rustDocs 'COPYRIGHT.html'}
 if(!(Test-Path -LiteralPath $rustNotice -PathType Leaf)){
  throw 'Rust standard library copyright notice not found. Run rustup component add rust-docs using the build toolchain and retry.'
 }
 $stdDir=Join-Path $noticeRoot 'rust-standard-library'
 [void][IO.Directory]::CreateDirectory($stdDir)
 Copy-Item -LiteralPath $rustNotice -Destination $stdDir -Force
 foreach($name in 'LICENSE-MIT','LICENSE-APACHE','COPYRIGHT'){
  $candidate=Join-Path $rustDocs $name
  if(Test-Path -LiteralPath $candidate -PathType Leaf){Copy-Item -LiteralPath $candidate -Destination $stdDir -Force}
 }
 $rustVersion=(& rustc --version | Out-String).Trim()
 $report+="Rust standard library | $rustVersion | notices: $([IO.Path]::GetFileName($rustNotice))"
 $report|Set-Content -LiteralPath (Join-Path $noticeRoot 'dependency-inventory.txt') -Encoding UTF8
 if($missingNotices.Count){throw "Tester distribution blocked: review license notices for $($missingNotices -join ', ')."}

}
function stagePackage([string]$destination,[switch]$ExternalFfmpeg){
 foreach($dir in @($destination,(Join-Path $destination 'engine'),(Join-Path $destination 'desktop'))){[void][IO.Directory]::CreateDirectory($dir)}
 Copy-Item -LiteralPath (Join-Path $root 'target\release\goopclip.exe') -Destination (Join-Path $destination 'engine') -Force
 Copy-Item -LiteralPath (Join-Path $root 'desktop\GoopClip.ps1') -Destination (Join-Path $destination 'desktop') -Force
 $soundSource=Join-Path $root 'sounds'
 $soundDest=Join-Path $destination 'sounds'
 [void][IO.Directory]::CreateDirectory($soundDest)
 foreach($name in @('confirmation_001.wav','confirmation_004.wav','click_001.wav','bong_001.wav','glass_001.wav','pluck_001.wav','toggle_001.wav','select_003.wav','tick_001.wav','glitch_001.wav','camera-shutter.wav','NOTICE.txt')){
  $source=Join-Path $soundSource $name
  if(!(Test-Path -LiteralPath $source -PathType Leaf)){throw "Missing bundled notification asset: $name"}
  Copy-Item -LiteralPath $source -Destination $soundDest -Force
 }
 if(!$ExternalFfmpeg){
  [void][IO.Directory]::CreateDirectory((Join-Path $destination 'tools'))
  foreach($source in @((Get-Item -LiteralPath $ff),(Get-Item -LiteralPath $probe))+@(Get-ChildItem -LiteralPath $FfmpegDirectory -Filter '*.dll' -File)){
   $target=Join-Path (Join-Path $destination 'tools') $source.Name
   $existing=Get-Item -LiteralPath $target -ErrorAction SilentlyContinue
   if(!$Fast -or !$existing -or $existing.Length -ne $source.Length -or $existing.LastWriteTimeUtc -ne $source.LastWriteTimeUtc){Copy-Item -LiteralPath $source.FullName -Destination $target -Force}
  }
 }
 $launcher=Join-Path $destination 'GoopClip.exe'
 $icon=Join-Path $PSScriptRoot 'GoopClip.ico'
 Copy-Item -LiteralPath $icon -Destination $destination -Force
 $compilerArgs=@('/nologo','/target:winexe','/platform:x64','/optimize+','/reference:System.Windows.Forms.dll',('/win32icon:'+$icon),("/out:"+$launcher))
 if($ExternalFfmpeg){$compilerArgs+='/define:EXTERNAL_FFMPEG'}
 $compilerArgs+=(Join-Path $PSScriptRoot 'Launcher.cs')
 checked $csc $compilerArgs
 Copy-Item -LiteralPath (Join-Path $root 'VERSION.txt') -Destination $destination -Force
 if($ExternalFfmpeg){
  Copy-Item -LiteralPath (Join-Path $PSScriptRoot 'TESTER-START.md') -Destination $destination -Force
  collectRustNotices $destination
  # Do not include bundled FFmpeg, its DLLs, or its package-specific notices.
  return
 }
 Copy-Item -LiteralPath (Join-Path $PSScriptRoot 'PREVIEW.txt'),(Join-Path $PSScriptRoot 'BETA-TEST.md') -Destination $destination -Force
 # Record exactly which third-party build is packaged. This is build evidence only,
 # not a substitute for license notices, corresponding source, or distribution review.
 $stageFF=Join-Path $destination 'tools\ffmpeg.exe'
 $stageProbe=Join-Path $destination 'tools\ffprobe.exe'
 if($Fast){return}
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
if(!$InnoCompiler){stageTime 'Staging preview';stagePackage $stage;if($SmokeTest){stageTime 'Preview smoke test';smokePackage $stage};Write-Host "Preview application: $(Join-Path $stage 'GoopClip.exe')"}

if($InnoCompiler){
 # Never package the reused preview directory: it could contain personal clips,
 # stale DLLs or unrelated test artifacts. Only package files from this clean stage.
 $installerStage=Join-Path $dist ('installer-stage-'+[guid]::NewGuid().ToString('N'))
 try{
  stageTime 'Staging clean installer';stagePackage $installerStage -ExternalFfmpeg:$TesterInstaller
  if($TesterInstaller){
    if(Test-Path -LiteralPath (Join-Path $installerStage 'tools')){throw 'Tester stage unexpectedly contains bundled tools.'}
   $savedPath=$env:PATH
   $checkRoot=Join-Path ([IO.Path]::GetTempPath()) ('GoopClip-dependency-check-'+[guid]::NewGuid().ToString('N'))
   try{
    $env:PATH="$FfmpegDirectory;$savedPath"
    checked 'powershell.exe' @('-NoProfile','-NonInteractive','-ExecutionPolicy','Bypass','-File',(Join-Path $PSScriptRoot 'Ensure-FFmpeg.ps1'),'-Mode','Check','-StateDirectory',$checkRoot)
    if(!(Test-Path -LiteralPath (Join-Path $checkRoot 'ffmpeg-location.txt'))){throw 'Prerequisite check did not record FFmpeg location.'}
    smokePackage $installerStage
   }finally{
    $env:PATH=$savedPath
    if(Test-Path -LiteralPath $checkRoot){Remove-Item -LiteralPath $checkRoot -Recurse -Force}
   }
  }else{smokePackage $installerStage}
  # A smoke test is mandatory for every installer build, even without -SmokeTest.
  $setupName=if($TesterInstaller){"GoopClip-Tester-Setup-$version"}else{"GoopClip-Setup-$version"}
  $innoArgs=@(('/DStageDir='+$installerStage),('/DAppVersion='+$version),('/DSetupName='+$setupName),('/O'+$dist))
  if($TesterInstaller){$innoArgs+='/DTesterInstaller=1'}
  $innoArgs+=(Join-Path $PSScriptRoot 'GoopClip.iss')
  stageTime 'Compressing installer';checked $InnoCompiler $innoArgs
  $setup=Join-Path $dist ($setupName+'.exe')
  if(!(Test-Path -LiteralPath $setup -PathType Leaf)){throw 'Inno Setup did not produce the expected installer.'}
  if($TesterInstaller){
   Copy-Item -LiteralPath (Join-Path $installerStage 'ThirdParty\dependency-inventory.txt') -Destination (Join-Path $dist "GoopClip-Tester-Dependencies-$version.txt") -Force
   Copy-Item -LiteralPath (Join-Path $PSScriptRoot 'TESTER-START.md') -Destination (Join-Path $dist "GoopClip-Tester-Start-$version.md") -Force
  }
  if($SigningThumbprint){
   if(!$SignTool){$SignTool=(Get-Command signtool.exe -ErrorAction Stop).Source}
   if($SigningThumbprint -notmatch '^[a-fA-F0-9]{40} -Algorithm SHA256).Hash.ToLowerInvariant()
  "$hash  $([IO.Path]::GetFileName($setup))"|Set-Content -LiteralPath ($setup+'.sha256') -Encoding ASCII
  # Keep the newly verified installer and the newest installer of the other flavor.
  $installers=@(Get-ChildItem -LiteralPath $dist -File | Where-Object {$_.Name -match '^GoopClip-(Tester-)?Setup-\d+\.\d+\.\d+(?:-beta\.\d+)?\.exe$'})
  foreach($flavor in @('GoopClip-Setup-','GoopClip-Tester-Setup-')){
   $group=@($installers|Where-Object {$_.Name.StartsWith($flavor)}|Sort-Object LastWriteTimeUtc -Descending)
   if(!$group.Count){continue}
   $keep=if($setupName.StartsWith($flavor)){Get-Item -LiteralPath $setup}else{$group[0]}
   foreach($old in $group){
    if($old.FullName -eq $keep.FullName){continue}
    $oldVersion=$old.BaseName.Substring($flavor.Length)
    $paths=@($old.FullName,($old.FullName+'.sha256'))
    if($flavor -eq 'GoopClip-Tester-Setup-'){
     $paths+=@( (Join-Path $dist "GoopClip-Tester-Dependencies-$oldVersion.txt"),(Join-Path $dist "GoopClip-Tester-Start-$oldVersion.md") )
    }
    foreach($path in $paths){if(Test-Path -LiteralPath $path -PathType Leaf){try{Remove-Item -LiteralPath $path -Force -ErrorAction Stop;Write-Host "Pruned old build: $path"}catch{Write-Warning "Could not prune $path"}}}
   }
  }
  Write-Host "Local test installer: $setup"
  Write-Host "SHA256: $hash"
  if($SigningThumbprint){Write-Host 'Signed build. Review dependency and release terms before distributing.'}else{Write-Host 'Unsigned local test build. Do not redistribute until dependency and release terms are reviewed.'}
 }finally{if(Test-Path -LiteralPath $installerStage){Remove-Item -LiteralPath $installerStage -Recurse -Force}}
}

stageTime 'Build complete'
){throw 'Provide a valid certificate thumbprint.'}
   stageTime 'Signing installer';checked $SignTool @('sign','/sha1',$SigningThumbprint,'/fd','SHA256','/tr','http://timestamp.digicert.com','/td','SHA256',$setup)
   checked $SignTool @('verify','/pa',$setup)
  }
  $hash=(Get-FileHash -LiteralPath $setup -Algorithm SHA256).Hash.ToLowerInvariant()
  "$hash  $([IO.Path]::GetFileName($setup))"|Set-Content -LiteralPath ($setup+'.sha256') -Encoding ASCII
  # Keep the newly verified installer and the newest installer of the other flavor.
  $installers=@(Get-ChildItem -LiteralPath $dist -File | Where-Object {$_.Name -match '^GoopClip-(Tester-)?Setup-\d+\.\d+\.\d+(?:-beta\.\d+)?\.exe$'})
  foreach($flavor in @('GoopClip-Setup-','GoopClip-Tester-Setup-')){
   $group=@($installers|Where-Object {$_.Name.StartsWith($flavor)}|Sort-Object LastWriteTimeUtc -Descending)
   if(!$group.Count){continue}
   $keep=if($setupName.StartsWith($flavor)){Get-Item -LiteralPath $setup}else{$group[0]}
   foreach($old in $group){
    if($old.FullName -eq $keep.FullName){continue}
    $oldVersion=$old.BaseName.Substring($flavor.Length)
    $paths=@($old.FullName,($old.FullName+'.sha256'))
    if($flavor -eq 'GoopClip-Tester-Setup-'){
     $paths+=@( (Join-Path $dist "GoopClip-Tester-Dependencies-$oldVersion.txt"),(Join-Path $dist "GoopClip-Tester-Start-$oldVersion.md") )
    }
    foreach($path in $paths){if(Test-Path -LiteralPath $path -PathType Leaf){try{Remove-Item -LiteralPath $path -Force -ErrorAction Stop;Write-Host "Pruned old build: $path"}catch{Write-Warning "Could not prune $path"}}}
   }
  }
  Write-Host "Local test installer: $setup"
  Write-Host "SHA256: $hash"
  Write-Host 'Unsigned local test build. Do not redistribute until dependency and release terms are reviewed.'
 }finally{if(Test-Path -LiteralPath $installerStage){Remove-Item -LiteralPath $installerStage -Recurse -Force}}
}

stageTime 'Build complete'
