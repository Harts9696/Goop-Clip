# Runs on an isolated Windows Actions runner. Exercise the actual worker
# blocks used by the app, without modifying a developer's installed profile.
param([switch]$Live)
$ErrorActionPreference='Stop'
$root=Split-Path -Parent $PSScriptRoot
$current=(Get-Content -LiteralPath (Join-Path $root 'VERSION.txt') -Raw).Trim()
$version='1.0.0-rc.14'
$previous='1.0.0-rc.13'
$prefix='GoopClip-Tester-Setup-'
$stage=Join-Path ([IO.Path]::GetTempPath()) ('GoopClip-update-'+[guid]::NewGuid().ToString('N'))
function workerBlock($path,$functionName){
 $ast=[Management.Automation.Language.Parser]::ParseFile($path,[ref]$null,[ref]$null)
 $fn=$ast.Find({param($n)$n -is [Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -eq $functionName},$true)
 $call=$fn.Find({param($n)$n -is [Management.Automation.Language.InvokeMemberExpressionAst] -and $n.Member.Value -eq 'AddScript'},$true)
 if(!$call){throw "Missing worker in $functionName"}
 return $call.Arguments[0].ScriptBlock.GetScriptBlock()
}
try{
 [void][IO.Directory]::CreateDirectory($stage)
 $source=Join-Path $root 'desktop\GoopClip.ps1'
 if($Live){
  if($env:GITHUB_ACTIONS -ne 'true' -or $env:RUNNER_ENVIRONMENT -ne 'github-hosted'){throw 'Live upgrade test requires an isolated GitHub runner'}
  # Use the exact desktop code shipped in RC.13 to discover the next release.
  $source=Join-Path $stage 'previous.ps1'
  Invoke-WebRequest -UseBasicParsing -Uri "https://raw.githubusercontent.com/Harts9696/Goop-Clip/v$previous/desktop/GoopClip.ps1" -OutFile $source
  if((Get-FileHash $source).Hash -ne 'cbcc4ca3e8edc278a0fa5259defd31d262ce4d65534412930e0c04975a80ce56'){throw 'Unexpected baseline script'}
 }
 $check=workerBlock $source 'checkUpdates'
 $install=workerBlock $source 'offerUpdate'
 if(!$Live){
  $assetName="$prefix$version.exe"
  $fake=[pscustomobject]@{tag_name="v$version";draft=$false;prerelease=$true;body='Update test';assets=@(
   [pscustomobject]@{state='uploaded';name=$assetName;digest=('sha256:'+('a'*64));browser_download_url="https://github.com/Harts9696/Goop-Clip/releases/download/v$version/$assetName"}
  )}
  function Invoke-RestMethod {return $fake}
  if((& $check $version '' $prefix).Candidate){throw 'Offered same version'}
  if((& $check '0.9.9' '' $prefix).Candidate){throw 'Offered RC to stable install'}
  if((& $check $previous '' 'GoopClip-Setup-').Candidate){throw 'Wrong installer flavor'}
  $fake.draft=$true
  if((& $check $previous '' $prefix).Candidate){throw 'Offered draft'}
  $fake.draft=$false
  $fake.assets[0].digest='invalid'
  if((& $check $previous '' $prefix).Candidate){throw 'Offered unverified installer'}
  $fake.assets[0].digest='sha256:'+('a'*64)
 }
 $result=& $check $previous '' $prefix
 if($result.Candidate.Version -ne $version){throw "Update not discovered. $($result.Message)"}
 $fileName=$result.Candidate.Name
 $badFile=Join-Path $stage 'corrupt.bin'
 [IO.File]::WriteAllText($badFile,'damaged')
 $bad=[pscustomobject]@{Path=$badFile;Name=$fileName;Hash=$result.Candidate.Hash}
 $rejected=& $install $bad $stage
 if($rejected.Name -or $rejected.Message -notmatch 'checksum' -or (Test-Path -LiteralPath (Join-Path $stage $fileName))){throw 'Corrupt update was not rejected'}
 if(Get-ChildItem -LiteralPath $stage -Filter '*.partial'){throw 'Partial download left behind'}
 if($Live){
  $verified=& $install $result.Candidate $stage
  if($verified.Name -ne $fileName){throw $verified.Message}
  $local=Join-Path (Join-Path $root 'dist') $fileName
  if((Get-FileHash $local).Hash -ne $verified.Hash){throw 'Published installer differs from tested build'}
  Write-Output "RC.13 found RC.14 on GitHub and downloaded the verified installer."
 }else{
  $dist=Join-Path $root 'dist'
  $folderResult=& $check $previous $dist $prefix
  if($current -eq $version -and $folderResult.Candidate.Version -ne $version){throw 'Folder update not found'}
  if($folderResult.Candidate){
   $verified=& $install $folderResult.Candidate $stage
   if(!$verified.Name){throw $verified.Message}
  }
  if($current -eq $version -and $env:GITHUB_ACTIONS -eq 'true' -and $env:RUNNER_ENVIRONMENT -eq 'github-hosted'){
   $oldSetup=Join-Path $stage 'previous.exe'
   $ProgressPreference='SilentlyContinue'
   Invoke-WebRequest -UseBasicParsing -Uri "https://github.com/Harts9696/Goop-Clip/releases/download/v$previous/$prefix$previous.exe" -OutFile $oldSetup
   if((Get-FileHash $oldSetup).Hash -ne '3c7173582b2441b2446ef3f5b8bfb4ac11ba3d29e6b0cac521d7c357c20cfe4e'){throw 'Wrong baseline installer'}
   $app=Join-Path $env:LOCALAPPDATA 'Programs\GoopClip'
   $profilePath=Join-Path $env:LOCALAPPDATA 'GoopClip\desktop.json'
   if((Test-Path -LiteralPath $app) -or (Test-Path -LiteralPath $profilePath)){throw 'Runner already contains an active installation'}
   foreach($expected in @($previous,$version)){
    $setup=if($expected -eq $previous){$oldSetup}else{Join-Path $stage $verified.Name}
    $process=Start-Process -FilePath $setup -ArgumentList '/SILENT /NORESTART /SUPPRESSMSGBOXES' -Wait -PassThru
    if($process.ExitCode -ne 0){throw "Install failed for $expected with exit $($process.ExitCode)"}
    if((Get-Content -LiteralPath (Join-Path $app 'VERSION.txt') -Raw).Trim() -ne $expected){throw 'In-place version check failed'}
    if($expected -eq $previous){
     [IO.File]::WriteAllText($profilePath,'{"Theme":"Midnight","Folder":"C:\\GoopClipTest"}')
     $before=(Get-FileHash $profilePath).Hash
    }
   }
   if((Get-FileHash $profilePath).Hash -ne $before){throw 'Installer modified profile'}
   $smoke=Start-Process -FilePath (Join-Path $app 'GoopClip.exe') -ArgumentList '--smoke-test' -Wait -PassThru
   if($smoke.ExitCode -ne 0){throw 'Updated app failed to start'}
   Write-Output 'Verified in-place RC.13 to RC.14 install, unchanged profile and upgraded launcher.'
  }
  Write-Output 'Verified update selection, flavor, channel, draft, digest, trusted folder and damaged file handling.'
 }
}finally{Remove-Item -LiteralPath $stage -Recurse -Force -ErrorAction SilentlyContinue}

