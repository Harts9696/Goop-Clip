param([switch]$SmokeTest)
$ErrorActionPreference='Stop'
$root=Split-Path $PSScriptRoot
$preview=Join-Path $root 'dist\GoopClip-preview'
$stage=Join-Path $root 'dist\GoopClip-classic'
$engine=Join-Path $preview 'engine\goopclip.exe'
if(!(Test-Path -LiteralPath $engine)){throw 'Build the regular GoopClip preview first.'}
$mutex=New-Object Threading.Mutex($false,'Local\GoopClip.Classic')
$acquired=$false
try{
 try{$acquired=$mutex.WaitOne(0)}catch [Threading.AbandonedMutexException]{$acquired=$true}
 if(!$acquired){throw 'Close GoopClip Classic before rebuilding it.'}
 $source=Join-Path $root 'classic\GoopClip.ps1'
 $tokens=$null;$errors=$null
 $null=[System.Management.Automation.Language.Parser]::ParseFile($source,[ref]$tokens,[ref]$errors)
 if($errors){$errors|Format-List;throw 'Classic UI script failed syntax validation.'}
 foreach($folder in @($stage,(Join-Path $stage 'engine'),(Join-Path $stage 'desktop'),(Join-Path $stage 'tools'))){[void][IO.Directory]::CreateDirectory($folder)}
 Copy-Item -LiteralPath $engine -Destination (Join-Path $stage 'engine') -Force
 Copy-Item -LiteralPath $source -Destination (Join-Path $stage 'desktop\GoopClip.ps1') -Force
 Get-ChildItem -LiteralPath (Join-Path $preview 'tools') -File | Copy-Item -Destination (Join-Path $stage 'tools') -Force
 $csc=Join-Path $env:WINDIR 'Microsoft.NET\Framework64\v4.0.30319\csc.exe'
 $launcher=Join-Path $stage 'GoopClip-Classic.exe'
 & $csc '/nologo' '/target:winexe' '/platform:x64' '/optimize+' '/reference:System.Windows.Forms.dll' ("/out:"+$launcher) (Join-Path $root 'classic\Launcher.cs')
 if($LASTEXITCODE -ne 0){throw 'Classic launcher compilation failed.'}
}finally{if($acquired){$mutex.ReleaseMutex()};$mutex.Dispose()}
if($SmokeTest){
 $p=Start-Process -FilePath $launcher -ArgumentList '--smoke-test' -Wait -PassThru
 if($p.ExitCode -ne 0){throw 'Classic smoke test failed. See %LOCALAPPDATA%\GoopClip-Classic\launcher.log.'}
}
Write-Host "Classic comparison application: $launcher"
