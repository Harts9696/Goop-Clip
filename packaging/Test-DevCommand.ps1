# Exercise the actual batch entry point with a disposable local Git remote.
$ErrorActionPreference='Stop'
$root=Split-Path -Parent $PSScriptRoot
$fixture=Join-Path $env:TEMP ('GoopClip Dev test '+[Guid]::NewGuid().ToString('N'))
$remote=Join-Path $fixture 'remote'
$checkout=Join-Path $fixture 'checkout'
function Invoke-TestGit {
 & git @args
 if($LASTEXITCODE -ne 0){throw "Git fixture operation failed: $args"}
}
try{
 [void][IO.Directory]::CreateDirectory($remote)
 Invoke-TestGit -C $remote init -b ongoing-changes
 Invoke-TestGit -C $remote config user.name 'GoopClip Test'
 Invoke-TestGit -C $remote config user.email 'test@example.invalid'
 [void][IO.Directory]::CreateDirectory((Join-Path $remote 'packaging'))
 Copy-Item -LiteralPath (Join-Path $root 'Dev.cmd') -Destination $remote
 # The build stub makes sure we execute the newly pulled script with the original arguments.
 @'
param([switch]$Local,[switch]$SmokeTest)
if(!$SmokeTest){exit 2}
Set-Content -LiteralPath (Join-Path (Split-Path -Parent $PSScriptRoot) 'build-marker.txt') -Value 'old'
'@ | Set-Content -LiteralPath (Join-Path $remote 'packaging\Run-Dev.ps1') -Encoding ASCII
 Invoke-TestGit -C $remote add .
 Invoke-TestGit -C $remote commit -m 'Initial Dev fixture'
 Invoke-TestGit clone --branch ongoing-changes $remote $checkout
 $script=Join-Path $remote 'packaging\Run-Dev.ps1'
 (Get-Content -LiteralPath $script -Raw).Replace("'old'","'new'") | Set-Content -LiteralPath $script -Encoding ASCII
 Invoke-TestGit -C $remote add .
 Invoke-TestGit -C $remote commit -m 'Updated Dev fixture'
 $cmd=Join-Path $checkout 'Dev.cmd'
 $marker=Join-Path $checkout 'build-marker.txt'
 & $cmd -SmokeTest
 if($LASTEXITCODE -ne 0 -or !(Test-Path -LiteralPath $marker)){throw 'Dev.cmd rejected the correct branch or failed to run the build'}
 if((Get-Content -LiteralPath $marker -Raw).Trim() -ne 'new'){throw 'Dev.cmd did not run the freshly pulled build'}
 Remove-Item -LiteralPath $marker
 Invoke-TestGit -C $checkout switch -c wrong-branch
 & $cmd -SmokeTest
 if($LASTEXITCODE -eq 0 -or (Test-Path -LiteralPath $marker)){throw 'Dev.cmd accepted the wrong branch'}
 & $cmd -Local -SmokeTest
 if($LASTEXITCODE -ne 0 -or !(Test-Path -LiteralPath $marker)){throw 'Dev.cmd -Local failed'}
 Write-Host 'Dev command branch detection, pull and local mode passed.'
}finally{
 if(Test-Path -LiteralPath $fixture){Remove-Item -LiteralPath $fixture -Recurse -Force}
}
