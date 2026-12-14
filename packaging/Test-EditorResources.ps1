# Called from the real Windows UI smoke test after FFmpeg is available.
if(!$SmokeTest -or $env:GITHUB_ACTIONS -ne 'true'){throw 'Requires the isolated desktop CI profile.'}
$timer.Stop()
$clipFile=Join-Path $state 'editor sample.mp4'
& ffmpeg.exe -nostdin -loglevel error -f lavfi -i 'testsrc2=size=320x180:rate=30:duration=3' -f lavfi -i 'sine=frequency=330:duration=3' -f lavfi -i 'sine=frequency=440:duration=3' -map 0:v -map 1:a -map 2:a -c:v libx264 -preset ultrafast -c:a aac -metadata:s:a:0 'handler_name=GoopClip Stem: Game' -metadata:s:a:1 'handler_name=GoopClip Stem: Chat' $clipFile
if($LASTEXITCODE -ne 0){throw 'Could not create editor test media'}

# Queue two warmups through the real thumbnail worker and its shared runspace.
$sampleFile=Get-Item -LiteralPath $clipFile
cacheClipRow $sampleFile 'test-a' -urgent
cacheClipRow $sampleFile 'test-b' -urgent
if(!$previewTimer.IsEnabled){throw 'Queued previews did not restart the timer'}
$deadline=[datetime]::UtcNow.AddSeconds(20)
do{
 pumpPreviews
 Sync-PreviewTimer
 if([datetime]::UtcNow -gt $deadline){throw 'Preview worker did not drain'}
 Start-Sleep -Milliseconds 30
}while($previewTimer.IsEnabled)
$row=$known['test-b']
if($script:previewPool -or !$known['test-a'].Thumb -or !$row.Thumb -or !$row.DurationSeconds){throw 'Thumbnail batch or worker cleanup failed'}
Write-Output 'Preview worker created both cached thumbnails and released its runspace.'

# Check the new batched waveform reader against the old per-stream output.
$script:activeClip=$clipFile
$script:activeRevision=$row.SecondsFile
$script:length=3.0
$script:mixerClip=''
updateMixer $row
pumpWaveforms
$deadline=[datetime]::UtcNow.AddSeconds(20)
while($script:waveTask){
 if([datetime]::UtcNow -gt $deadline){throw 'Waveform worker did not finish'}
 Start-Sleep -Milliseconds 30
 pumpWaveforms
}
if($script:activeWavePeaks.Count -ne 2 -or $Waveforms.Children.Count -ne 2){throw 'Batched waveform worker lost a track'}
foreach($index in 0,1){
 $pcmPath=Join-Path $state "reference-$index.pcm"
 & ffmpeg.exe -nostdin -loglevel error -threads 1 -i $clipFile -map "0:a:$index" -vn -ac 1 -ar 8000 -f s16le $pcmPath
 if($LASTEXITCODE -ne 0){throw 'Reference audio decode failed'}
 $reference=[GoopMediaHelpers]::Peaks($pcmPath,1280,3.0)
 if(($reference -join ',') -ne ($script:activeWavePeaks[$index].Peaks -join ',')){throw "Waveform changed on track $index"}
}
if(Get-ChildItem -LiteralPath $state -Filter 'wave-*.pcm'){throw 'Waveform scratch files leaked'}
Write-Output 'All 1280 peaks per audio track match the separate reference decodes.'

# Cancel a stale filmstrip between frame requests. Explicit thumbnail jobs
# retain priority and are never cancelled by a change of selection.
$cancel=[Threading.CancellationTokenSource]::new()
try{
 $cancel.Cancel()
 & $stripWorker $clipFile 3 $state -1 $cancel.Token
 if(Test-Path -LiteralPath (Join-Path $state '0.jpg')){throw 'Obsolete filmstrip still decoded a frame'}
}finally{$cancel.Dispose()}

# Check both the output path with spaces and cancellation during a long read.
$stillFolder=Join-Path $state 'thumbnail test'
[void][IO.Directory]::CreateDirectory($stillFolder)
& $stripWorker $clipFile 3 $stillFolder .5 ([Threading.CancellationToken]::None)
$still=readPreview (Join-Path $stillFolder '0.jpg')
if(!$still -or $still.PixelWidth -ne 320){throw 'Custom thumbnail preview lost resolution'}
$ffmpegPath=(Get-Command ffmpeg.exe -CommandType Application|Select-Object -First 1).Source
$slowArgs=@('-re','-stream_loop','-1','-i',$clipFile,'-t','12','-f','null','-')
$cancel=[Threading.CancellationTokenSource]::new()
try{
 $elapsed=[Diagnostics.Stopwatch]::StartNew()
 $cancel.CancelAfter(400)
 $completed=[GoopMediaHelpers]::DecodePreview($ffmpegPath,$slowArgs,$cancel.Token)
 if($completed -or !$cancel.IsCancellationRequested -or $elapsed.Elapsed.TotalSeconds -gt 6){throw 'Stale preview decode was not interrupted'}
}finally{$cancel.Dispose()}
$script:audioOutputs=@{}
$script:mixPending=$null
$script:audioTask=launch $ffmpegPath (@('-nostdin','-loglevel','error')+$slowArgs) 'AudioPreview'
Stop-ObsoleteAudioPreview
if(!$script:audioTask.Process.WaitForExit(5000)){throw 'Stale audio preview is still running'}
pumpLiveMix
if($script:audioTask -or $script:discardAudioPreview -or $script:stemPlayers.Count){throw 'Cancelled audio preview was attached to another clip'}
Write-Output 'Custom thumbnail decoded and stale FFmpeg preview jobs were stopped.'

# Exercise real media elements without relying on server audio hardware.
$Library.ItemsSource=@($row)
$Library.SelectedIndex=0
$script:restoringSelection=$true
$script:point=1.25
$script:begin=.5
$script:end=2.5
$Timeline.IsEnabled=$true
$script:mixPending=$null
$Player.IsMuted=$true
$Player.Source=[uri]$clipFile
$Player.Play();$Player.Pause()
$stem=[Windows.Controls.MediaElement]::new()
$stem.LoadedBehavior='Manual'
$stem.IsMuted=$true
$stem.Source=[uri]$clipFile
$script:stemPlayers[1]=$stem
[void]$AudioPlayers.Children.Add($stem)
$stem.Play();$stem.Pause()
$MixerRows.Children[0].Children[2].Value=43
$script:previewSwitch=$false
$w.Hide()
Suspend-EditorMedia
if(!$Player.Source){throw 'Brief window switch closed the decoder'}
$script:editorHiddenAt=[datetime]::UtcNow.AddSeconds(-10)
Suspend-EditorMedia
if($Player.Source -or $stem.Source -or !$script:parkedPlayback){throw 'Hidden editor retained media sources'}
$w.Show()
if(!$Player.Source -or !$stem.Source -or $script:parkedPlayback -or !$Player.IsMuted -or $script:playing){throw 'Editor did not return paused with its sources'}
if($script:begin -ne .5 -or $script:end -ne 2.5 -or $script:point -ne 1.25 -or $MixerRows.Children[0].Children[2].Value -ne 43){throw 'Suspending playback changed the edit'}
Write-Output 'Hidden editor dropped and restored its video and audio sources without changing trim, position or mixer.'
closeLiveMix
$Player.Close();$Player.Source=$null
