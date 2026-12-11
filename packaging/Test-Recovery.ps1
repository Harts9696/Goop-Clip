# Exercise the real release engine without a GPU, microphone or user clips.
param([string]$Engine=(Join-Path $PSScriptRoot '..\target\release\goopclip.exe'))
$ErrorActionPreference='Stop'
$root=Join-Path ([IO.Path]::GetTempPath()) ('GoopClip recovery '+[guid]::NewGuid().ToString('N'))
$clips=Join-Path $root 'Clips'
$work=Join-Path $root '.goopclip-buffer-123-1\recording-123-2'
try{
 [void][IO.Directory]::CreateDirectory($clips)
 [void][IO.Directory]::CreateDirectory($work)
 $first=Join-Path $work 'part-000000010.mp4'
 $second=Join-Path $work 'part-000000011.mp4'
 & ffmpeg.exe -v error -f lavfi -i 'testsrc2=size=320x180:rate=30:duration=2' -c:v libx264 -preset ultrafast -an $first
 if($LASTEXITCODE){throw 'Failed to prepare synthetic segment'}
 Copy-Item -LiteralPath $first -Destination $second
 & ffmpeg.exe -v error -f lavfi -i 'sine=frequency=440:sample_rate=48000:duration=4' -ac 2 -f s16le (Join-Path $work 'audio-0.pcm')
 if($LASTEXITCODE){throw 'Failed to prepare synthetic audio'}
 [IO.File]::WriteAllText((Join-Path $work 'audio-0.format'),"s16le`t48000`t2`tGame")
 # Simulate a process crash during append. Only the first duration is complete.
 $bytes=(Get-Item -LiteralPath $first).Length
 [IO.File]::WriteAllText((Join-Path $work 'segments.csv'),"10,$bytes,2`n11,$bytes,1")
 foreach($attempt in 1,2){
  & $Engine recover-recording $work $clips
  if($LASTEXITCODE){throw "Recovery failed on attempt $attempt"}
 }
 $files=@(Get-ChildItem -LiteralPath $clips -File -Filter '*.mp4')
 if($files.Count -ne 1 -or !(Test-Path -LiteralPath (Join-Path $work 'recovered.ok'))){throw 'Recovery was not idempotent'}
 if(!(Test-Path -LiteralPath $first) -or !(Test-Path -LiteralPath $second)){throw 'Source segments lost'}
 $probe=(& ffprobe.exe -v error -show_entries 'stream=codec_type,duration' -of json $files[0].FullName | Out-String)|ConvertFrom-Json
 if($LASTEXITCODE){throw 'Cannot read recovered file'}
 $types=@($probe.streams|ForEach-Object {$_.codec_type})
 if(($types -join ',') -ne 'video,audio,audio'){throw 'Missing video, mix or source stem'}
 foreach($stream in $probe.streams){
  if([math]::Abs([double]$stream.duration-4.0) -gt 0.1){throw "Unexpected $($stream.codec_type) duration $($stream.duration)"}
 }
 Write-Output 'Verified recovered video, mix, audio stem, duration, original parts and duplicate protection.'
}finally{if(Test-Path -LiteralPath $root){Remove-Item -LiteralPath $root -Recurse -Force}}
