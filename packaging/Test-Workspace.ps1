# The unpackaged Windows smoke test has already created a disposable profile.
if(!$SmokeTest){throw 'Requires a disposable smoke profile.'}

function Test-EditorLayout {
 $w.UpdateLayout()
 $center=$Play.TranslatePoint([Windows.Point]::new(($Play.ActualWidth/2),0),$TransportRow)
 if([math]::Abs($center.X-$TransportRow.ActualWidth/2) -gt 2){throw 'Play button shifted off center'}
 if([Windows.Controls.Grid]::GetRow($EditorTools) -eq 0){
  $nextEdge=$NextFrame.TranslatePoint([Windows.Point]::new($NextFrame.ActualWidth,0),$TransportRow)
  $toolsEdge=$AddBookmark.TranslatePoint([Windows.Point]::new(0,0),$TransportRow)
  if($nextEdge.X -gt $toolsEdge.X){throw 'Playback and bookmark controls overlap'}
 }
 if($PlaybackSpeed.TranslatePoint([Windows.Point]::new(0,0),$TransportRow).X -le $SetThumbnail.TranslatePoint([Windows.Point]::new(0,0),$TransportRow).X){throw 'Speed must follow Set thumbnail'}
 if(!$VideoShell.IsVisible -or $VideoShell.ActualHeight -lt 64 -or !$Timeline.IsVisible){throw 'Video or timeline crowded out'}
 if($InHandle.ActualHeight -lt 24 -or $OutHandle.ActualHeight -ne $InHandle.ActualHeight){throw 'Trim handles lost their hit area'}
 if(!$Share.IsVisible -or $Share.ActualWidth -lt 60){throw 'Share action clipped'}
 Write-Output "Editor $($w.ActualWidth) x $($w.ActualHeight) / media $($VideoShell.ActualWidth) x $($VideoShell.ActualHeight)"
}

$fieldsMap.CalendarTheme.SelectedItem='Off'
paint 'Evergreen' ''
$JobStatus.Text=''
$Workspace.Visibility='Visible'
$SettingsPane.Visibility='Collapsed'
Update-LibrarySurface
$w.UpdateLayout()
if(!$EmptyStage.IsVisible -or $VideoShell.IsVisible -or $EmptyAction.Content -ne 'Start replay'){throw 'Welcome screen mismatch'}
$winter=$w.FindName('SearchWinter')
$man=$w.FindName('SearchSnowman')
if(!$winter.IsVisible -or $winter.IsHitTestVisible -or $man.ActualHeight -lt 20){throw 'Search snowman not visible'}
$manTop=$man.TranslatePoint([Windows.Point]::new(0,0),$ClipSearch)
if($manTop.Y -ge 0 -or $manTop.Y+$man.ActualHeight -gt 8){throw 'Snowman must perch on the search bar'}
if($fall.IsHitTestVisible){throw 'Snowfall blocks library input'}
if($w.IsActive -and [Windows.SystemParameters]::ClientAreaAnimation){
 Sync-HolidayFall
 $w.UpdateLayout()
 if($fall.Children.Count -ne 24){throw 'Snowfall did not create the bounded particle set'}
}
Set-FallingSnow $false
if($fall.Children.Count -or $fall.Visibility -ne 'Collapsed'){throw 'Snowfall failed to stop'}

$ClipSearch.Text='no matches'
$searchDelay.Stop()
Update-LibrarySurface
if($EmptyAction.Content -ne 'Clear filters'){throw 'Empty search must offer to clear filters'}
$EmptyAction.RaiseEvent([Windows.RoutedEventArgs]::new([Windows.Controls.Button]::ClickEvent))
$searchDelay.Stop()
if($ClipSearch.Text -or $EmptyAction.Content -ne 'Start replay'){throw 'Reset filters failed'}

# Populate the list without starting media decoding or touching real clips.
$script:restoringSelection=$true
$demoRows=@(foreach($name in 'Last second save','Into the valley','Best of three','Night shift','Overtime','Race finish'){
 $sample=[GoopClipRow]::new()
 $sample.Title=$name
 $sample.FullName=Join-Path $defaultFolder ($name+'.mp4')
 $sample.Subtitle='Sample game'
 $sample.Group='Today'
 $sample.Detail='8:42 PM    1:00'
 $sample
})
$Library.ItemsSource=$demoRows
$view=[Windows.Data.CollectionViewSource]::GetDefaultView($demoRows)
$view.GroupDescriptions.Add([Windows.Data.PropertyGroupDescription]::new('Group'))
$Library.SelectedIndex=0
Update-LibrarySurface
updateClipHeading $demoRows[0]
if($EmptyStage.IsVisible -or $ClipCount.Text -ne '6'){throw 'Library count mismatch'}
$w.UpdateLayout()
if($ClipTitle.Cursor -ne [Windows.Input.Cursors]::Hand -or $ClipTitle.ToolTip -notmatch 'Double-click to rename'){throw 'Missing clip title rename affordance'}
if(Invoke-ClipTitleRename 1){throw 'Single click opened rename'}
$Library.SelectedItems.Add($demoRows[1])|Out-Null
updateClipHeading $Library.SelectedItem
if(Invoke-ClipTitleRename 2){throw 'Multiple selected clips opened rename'}
$Library.SelectedItems.Remove($demoRows[1])
updateClipHeading $demoRows[0]
$script:titleRenamePromptSeen=$false
[void]$w.Dispatcher.BeginInvoke([Windows.Threading.DispatcherPriority]::Loaded,[Action]{
 $popup=$w.OwnedWindows|Where-Object Title -eq 'Rename clip'|Select-Object -First 1
 if(!$popup){return}
 try{
  $inputField=$popup.Content.Content.Children|Where-Object {$_ -is [Windows.Controls.TextBox]}|Select-Object -First 1
  $script:titleRenamePromptSeen=($inputField.Text -eq 'Last second save')
  $popup.DialogResult=$false
 }finally{if($popup.IsVisible){$popup.Close()}}
})
if(!(Invoke-ClipTitleRename 2) -or !$script:titleRenamePromptSeen -or $ClipTitle.Text -ne 'Last second save'){throw 'Double click did not open the existing rename prompt with the title or cancel safely'}
$Library.SelectedItems.Clear()
updateClipHeading $null
if(Invoke-ClipTitleRename 2){throw 'Empty selection opened rename'}
$Library.SelectedIndex=0
updateClipHeading $demoRows[0]


$evergreenScene=$w.Resources['SceneLake'].Color
paint 'Ocean' ''
if($w.Resources['SceneLake'].Color -eq $evergreenScene -or $winter.Visibility -ne 'Collapsed'){throw 'Theme did not refresh artwork or holiday state'}
paint 'Forest' ''
$Mixer.Visibility='Visible'
$script:length=60.0
$script:point=24.0
$script:begin=6.0
$script:end=51.0
$Timeline.IsEnabled=$true
$Filmstrip.Visibility='Visible'
$peaks=@(for($j=0;$j -lt 1280;$j++){($j*43)%32000})
$tracks=@(foreach($channel in 'Game','Discord','Microphone','Music'){
 [pscustomobject]@{Name=$channel;Peaks=$peaks}
 $slider=New-Object Windows.Controls.Slider
 $slider.Style=$w.Resources['MixerSlider']
 [void]$MixerRows.Children.Add($slider)
})
renderWaveforms $tracks
renderFullscreenWave
if($FullWaveShape.Points.Count -ne 2560 -or !$FullWaveShape.Points.IsFrozen){throw 'Fullscreen waveform geometry changed'}
if($timelineTimer.IsEnabled -or $previewTimer.IsEnabled -or $eventTimer.IsEnabled){throw 'Idle desktop left a fast timer running'}
setPlaybackState $true
if(!$timelineTimer.IsEnabled){throw 'Playback timer did not restart'}
setPlaybackState $false
if($timelineTimer.IsEnabled){throw 'Playback timer ran while paused'}
$oldShotKey=$prefs.ScreenshotHotkey
$prefs.ScreenshotHotkey='F9'
Sync-ReplayEventTimer
if(!$eventTimer.IsEnabled){throw 'Screenshot binding failed to start the event timer'}
$prefs.ScreenshotHotkey=$oldShotKey
Sync-ReplayEventTimer
Test-EditorLayout
$gameShape=$Waveforms.Children[0].Children[0].Child.Children[1]
if(!$gameShape.Fill -or $gameShape.Fill.Color -ne $w.Resources['WaveGreen'].Color){throw 'Dark waveform palette failed'}
$w.Width=900
$w.Height=580
$Drawer.Visibility='Visible'
paint 'Light' ''
$Mixer.IsExpanded=$true
$JobStatus.Text='Clip saved'
Test-EditorLayout
if(!$gameShape.Fill -or $gameShape.Fill.Color -ne $w.Resources['WaveGreen'].Color){throw 'Light waveform palette failed'}
if($LibraryPane.IsVisible -or !$Drawer.IsVisible -or !$MixerBody.IsVisible){throw 'Compact mixer and Share layout failed'}
$Drawer.Visibility='Collapsed'
$Mixer.IsExpanded=$false
$FilterToggle.RaiseEvent([Windows.RoutedEventArgs]::new([Windows.Controls.Button]::ClickEvent))
Test-EditorLayout
if(!$LibraryPane.IsVisible -or !$FilterOptions.IsVisible -or $Library.ActualHeight -lt 90 -or $MixerBody.IsVisible){throw 'Library did not return with accessible filters'}
if($script:begin -ne 6.0 -or $script:end -ne 51.0 -or $Library.SelectedIndex -ne 0){throw 'Layout changed selection or trim'}

# Instantiate the real themed library menu on the same dispatcher.
$popupMenu=$Library.ContextMenu
$popupMenu.PlacementTarget=$Library
try{
 $popupMenu.IsOpen=$true
 $popupMenu.UpdateLayout()
 if(!$popupMenu.Items[1].Template.FindName('Item',$popupMenu.Items[1])){throw 'The library menu lost its theme'}
}finally{$popupMenu.IsOpen=$false}

# A repeatable large-library measurement on the Windows runner only. The
# desktop is using a disposable profile, and no actual video is decoded.
if($env:GITHUB_ACTIONS -eq 'true'){
 $imageFile=Join-Path $state 'sample-320.jpg'
 $sourceImage=[Drawing.Bitmap]::new(320,180)
 try{$sourceImage.Save($imageFile,[Drawing.Imaging.ImageFormat]::Jpeg)}finally{$sourceImage.Dispose()}
 $samples=600
 $Library.ItemsSource=$null
 $w.UpdateLayout()
 $appProcess=[Diagnostics.Process]::GetCurrentProcess()
 try{
  [GC]::Collect();[GC]::WaitForPendingFinalizers();[GC]::Collect()
  $appProcess.Refresh()
  $beforeBytes=$appProcess.PrivateMemorySize64
  $benchClock=[Diagnostics.Stopwatch]::StartNew()
  $sampleRows=@(for($i=0;$i -lt $samples;$i++){
   $sample=[GoopClipRow]::new()
   $sample.Title="Clip $i"
   $sample.Group="Day $([math]::Floor($i/20))"
   $sample.Jpg=$imageFile
   $sample.SecondsFile=$imageFile+'.duration'
   $sample.FullName=Join-Path $defaultFolder ("clip-$i.mp4")
   updatePreview $sample
   $sample
  })
  $Library.ItemsSource=$sampleRows
  $grouped=[Windows.Data.CollectionViewSource]::GetDefaultView($sampleRows)
  $grouped.GroupDescriptions.Add([Windows.Data.PropertyGroupDescription]::new('Group'))
  $w.UpdateLayout()
  $benchClock.Stop()
  [GC]::Collect();[GC]::WaitForPendingFinalizers();[GC]::Collect()
  $appProcess.Refresh()
  $addedMB=[math]::Round(($appProcess.PrivateMemorySize64-$beforeBytes)/1MB,1)
  Write-Output "Library benchmark | $samples grouped 320x180 previews | private memory delta $addedMB MiB | load and layout $($benchClock.ElapsedMilliseconds) ms"
  $decoded=@($sampleRows|Where-Object HasDecodedPreview).Count
  Write-Output "Library benchmark | decoded thumbnails kept alive $decoded / $samples"
  if($decoded -lt 1 -or $decoded -gt 80){throw 'Grouped library should only decode nearby thumbnails'}
  if($Library.Items.Count -ne $samples -or !$sampleRows[0].Thumb){throw 'Sample library lost its previews'}
  $Library.ScrollIntoView($sampleRows[-1])
  $w.UpdateLayout()
  if(!$sampleRows[-1].Thumb){throw 'Last thumbnail unavailable after scroll'}
  $customPath=$imageFile+'.custom.jpg'
  [IO.File]::Copy($imageFile,$customPath)
  $oldImage=$sampleRows[0].Thumb
  updatePreview $sampleRows[0] -ReloadImage
  if($sampleRows[0].PreviewPath -ne $customPath -or $oldImage -eq $sampleRows[0].Thumb){throw 'Custom thumbnail did not invalidate cached preview'}
  [IO.File]::Delete($customPath)
  updatePreview $sampleRows[0]
  if($sampleRows[0].PreviewPath -ne $imageFile){throw 'Original thumbnail fallback failed'}
 }finally{
  $Library.ItemsSource=$null
  $appProcess.Dispose()
 }
}

if($env:GITHUB_ACTIONS -eq 'true'){
 . (Join-Path $root 'packaging\Test-EditorResources.ps1')
}

# Dev defaults to the installed app's real library, but keeps disposable
# smoke data independent even when the packaged Dev marker is present.
if($libraryState -ne $state){throw 'Smoke test used the installed library'}
$mainFixture=Join-Path $state 'regular clips on another drive'
$oldFixture=Join-Path $state 'previous Dev clips'
$customFixture=Join-Path $state 'custom clips'
if((Resolve-DevLibraryFolder $mainFixture $oldFixture $oldFixture '') -ne $mainFixture){throw 'Dev did not migrate its old default'}
if((Resolve-DevLibraryFolder $mainFixture $oldFixture $customFixture '') -ne $customFixture){throw 'Dev discarded a custom clip folder'}
if((Resolve-DevLibraryFolder $mainFixture $oldFixture $customFixture $customFixture) -ne $mainFixture){throw 'Dev did not follow a moved regular library'}
if((Resolve-DevLibraryFolder $mainFixture $oldFixture $oldFixture $mainFixture) -ne $oldFixture){throw 'Cannot return to previous Dev folder'}
Write-Output 'Dev library migration preserves custom folders and isolates smoke tests.'

if($env:GITHUB_ACTIONS -eq 'true'){
 # Verify live CPU activity and descendant tracking, even if the Windows
 # GPU provider fails. A ready file makes the busy child deterministic.
 if([math]::Abs([GoopResourceProbe]::CpuPercent(.125,1,8)-1.5625) -gt .0001){throw 'CPU calculation lost fractional seconds'}
 $readyFile=Join-Path $state 'resource-child-ready'
 $childCode="[IO.File]::WriteAllText('"+$readyFile.Replace("'","''")+"','ready');"+'while($true){[void][math]::Sqrt(12345)}'
 $encoded=[Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes($childCode))
 $child=Start-Process -FilePath (Join-Path $PSHOME 'powershell.exe') -ArgumentList "-NoProfile -NonInteractive -EncodedCommand $encoded" -WindowStyle Hidden -PassThru
 $testWorker=[PowerShell]::Create()
 try{
  $readyClock=[Diagnostics.Stopwatch]::StartNew()
  while(!(Test-Path -LiteralPath $readyFile) -and $readyClock.Elapsed.TotalSeconds -lt 10){Start-Sleep -Milliseconds 100}
  if(!(Test-Path -LiteralPath $readyFile)){throw 'Resource test child did not start'}
  $probe=[GoopResourceProbe]::Read($PID)
  if(!$probe.Has($child.Id) -or !$probe.Has($PID)){throw 'Native process tree missed desktop or child'}
  # Mock only GPU reads, leaving the real process tree and CPU counters intact.
  $mockGpu="function Get-CimInstance { throw 'Synthetic GPU provider unavailable' }`n"
  $sampleText=$resourceSampler.ToString()
  $insert=$sampleText.IndexOf(' $ErrorActionPreference=''Stop''')
  if($insert -lt 0){throw 'Cannot inject GPU test provider'}
  [void]$testWorker.AddScript($sampleText.Insert($insert,$mockGpu)).AddArgument($PID).AddArgument(0).AddArgument(900).AddArgument($child.Id)
  $readings=$testWorker.Invoke() -join "`n"
  $readingMatch=[regex]::Match($readings,'RAM working set .+private memory .+CPU ([0-9.,]+)% .+?([0-9]+) processes')
  if(!$readingMatch.Success -or [double]::Parse($readingMatch.Groups[1].Value,[Globalization.CultureInfo]::CurrentCulture) -le 0 -or [int]$readingMatch.Groups[2].Value -lt 2 -or $readings -notmatch 'GPU engine counters unavailable' -or $readings -notmatch 'Synthetic GPU provider unavailable' -or $readings -match 'capture engine not measured'){throw "Busy child or optional GPU failure was not measured correctly: $readings $($testWorker.Streams.Error)"}
  Write-Output "Resource sampler measured busy descendant despite GPU failure: $readings"
 }finally{
  $testWorker.Dispose()
  if(!$child.HasExited){$child.Kill();$child.WaitForExit()};$child.Dispose()
 }
 # Exercise the actual GPU query path too; unsupported runner GPUs must
 # yield an explicit status rather than failing the entire measurement.
 $testWorker=[PowerShell]::Create()
 try{
  [void]$testWorker.AddScript($resourceSampler).AddArgument($PID).AddArgument(0).AddArgument(250)
  $readings=$testWorker.Invoke() -join "`n"
  if($readings -notmatch 'RAM working set .+private memory .+CPU .+processes' -or $readings -notmatch 'GPU'){throw "Resource sampler failed with actual Windows counters: $readings $($testWorker.Streams.Error)"}
  Write-Output "Resource sampler actual GPU status: $readings"
 }finally{$testWorker.Dispose()}
 # Exercise the full UI transition sequence with a fake capture ID and fast,
 # deterministic readings; never start, stop or alter a real capture process.
 $originalSampler=$resourceSampler
 $resourceSampler={param($uiPid) Write-Error 'Transient counter failure' -ErrorAction Continue; 'Synthetic RAM / CPU / GPU sample'}
 $timer.Stop();$eventTimer.Stop()
 $fakeProcess=[Diagnostics.Process]::GetCurrentProcess()
 try{
  $script:rec=[pscustomobject]@{Process=$fakeProcess}
  $script:resourceIdleReport='Replay off / Open baseline'
  $script:resourceRun=[pscustomobject]@{ReplayId=$fakeProcess.Id;Index=0;Phases=@('Open','Minimized','Tray');Lines=@('Resource test');Invalid=$false;WindowState=$w.WindowState}
  Start-ResourcePhase
  foreach($phase in 'Open','Minimized','Tray'){
   if(!$script:diagAsync.AsyncWaitHandle.WaitOne(5000)){throw "Resource phase $phase timed out"}
   if($phase -eq 'Minimized' -and $w.WindowState -ne 'Minimized'){throw 'Resource test did not minimize'}
   if($phase -eq 'Tray' -and $w.IsVisible){throw 'Resource test did not hide to tray'}
   Pump-ResourceTest
  }
  $result=Get-Content -LiteralPath (Join-Path $state 'resource-usage.log') -Raw
  foreach($name in 'Replay off / Open','Replay on / Open','Replay on / Minimized','Replay on / Tray','Counter warning: Transient counter failure'){if(!$result.Contains($name)){throw "Missing resource scenario $name"}}
  if(!$w.IsVisible -or $w.WindowState -eq 'Minimized' -or $script:resourceRun -or $script:diagWorker -or !$Diagnostics.IsEnabled){throw 'Resource test did not restore the editor'}
  Write-Output 'Resource comparison collected all four scenarios and restored the editor.'
 }finally{
  if($script:diagWindow){$script:diagWindow.Close()}
  if($script:diagWorker){$script:diagWorker.Dispose();$script:diagWorker=$null}
  $script:rec=$null;$script:resourceRun=$null;$fakeProcess.Dispose();$resourceSampler=$originalSampler
  $timer.Start()
 }
}

if($fieldsMap.TraySleep.SelectedItem -ne '5 minutes' -or !$fieldsMap.TraySleep.Items.Contains('Off')){throw 'Tray timer default missing'}
if((Test-TraySleep 'Off' 600 $true $false) -or (Test-TraySleep '5 minutes' 299 $true $false) -or (Test-TraySleep '5 minutes' 300 $false $false) -or (Test-TraySleep '5 minutes' 300 $true $true)){throw 'Tray timer ignored replay, activity or timeout'}
if(!(Test-TraySleep '5 minutes' 300 $true $false) -or !(Test-TraySleep '1 minute' 60 $true $false)){throw 'Tray timer did not expire'}
Write-Output 'Tray sleep follows replay state, activity, Off and the configured delay.'

if($env:GITHUB_ACTIONS -eq 'true'){
 # Make a default mix plus six unique app tones. Solo the sixth through
 # the actual slider -> export graph and verify its frequency in the output.
 $multi=Join-Path $state 'six sources.mp4'
 $toneArgs=@('-nostdin','-loglevel','error')
 foreach($n in 0..6){$toneArgs+=@('-f','lavfi','-i',"sine=frequency=$((2+$n)*100):duration=1")}
 foreach($n in 0..6){$toneArgs+=@('-map',"${n}:a")}
 $toneArgs+=@('-metadata:s:a:0','handler_name=GoopClip Mix')
 foreach($n in 1..6){$toneArgs+=@("-metadata:s:a:$n","handler_name=GoopClip Stem: App$n.exe")}
 & ffmpeg.exe @toneArgs -c:a aac $multi
 if($LASTEXITCODE){throw 'Failed to prepare six-track fixture'}
 $fixture=New-Object GoopClipRow;$fixture.FullName=$multi;$fixture.TracksFile=$multi+'.tracks';$fixture.SecondsFile=$multi+'.duration'
 & ffprobe.exe -v error -select_streams a -show_entries 'stream_tags=handler_name' -of json $multi|Set-Content -LiteralPath $fixture.TracksFile -Encoding UTF8
 $script:restoringSelection=$true;$Library.ItemsSource=@($fixture);$Library.SelectedIndex=0
 updateMixer $fixture
 if($MixerRows.Children.Count -ne 6){throw 'Expected six independent sliders excluding the playback mix'}
 $waveTracks=@(& $waveWorker $multi $script:wavePending.Tracks 1 $state ([Threading.CancellationToken]::None))
 if($waveTracks.Count -ne 6){throw 'Waveform batch lost a track'}
 $script:mixPending=$null;$script:wavePending=$null
 foreach($channel in $MixerRows.Children){$channel.Children[2].Value=0}
 $MixerRows.Children[5].Children[2].Value=100
 $graph=mixFilter
 if(!$graph -or $graph.Contains('[0:a:0]')){throw 'Playback mix leaked into editable tracks'}
 $solo=$multi+'.pcm'
 & ffmpeg.exe -nostdin -loglevel error -i $multi -filter_complex $graph -map '[mix]' -ac 1 -ar 8000 -f s16le $solo
 if($LASTEXITCODE){throw 'Could not render isolated sixth track'}
 $samples=[IO.File]::ReadAllBytes($solo)
 $crossings=0
 for($n=2000;$n -lt 14000;$n+=2){
  if([BitConverter]::ToInt16($samples,$n-2) -lt 0 -and [BitConverter]::ToInt16($samples,$n) -ge 0){$crossings++}
 }
 if([math]::Abs($crossings-600) -gt 5){throw "Solo slider did not preserve the sixth tone: $crossings"}
 Write-Output 'Six separate waveforms and mixer sliders: isolated sixth tone verified through export filter.'
}

if($env:GITHUB_ACTIONS -eq 'true'){
 $timer.Stop()
 $script:length=4.0;$script:begin=0.0;$script:end=4.0;$script:point=.7
 $Timeline.IsEnabled=$true;$script:dragMode=''
 Add-EditRange 1.5 $false
 Add-EditRange 3 $false
 Add-EditRange .7 $true
 Add-EditRange 2.5 $true
 if($script:keeps.Count -ne 2 -or $script:masks.Count -ne 2 -or $blackPreview.Visibility -ne 'Visible'){throw 'Timeline did not split or preview black'}
 function Get-TestRangeColors {
  Paint-Ranges 200 80 40
  $pairs=@{}
  $label='keep-'+$script:primaryRangeId
  if($InHandle.Background.Color -ne $OutHandle.Background.Color){throw 'Primary handle colors differ'}
  $pairs[$label]=$InHandle.Background.Color.ToString()
  foreach($group in @($editLayer.Children|Where-Object {$_.Tag.Region}|Group-Object {$_.Tag.Label})){
   if($group.Count -ne 2 -or $group.Group[0].Background.Color -ne $group.Group[1].Background.Color){throw "Unmatched handle colors: $($group.Name)"}
   $tag=$group.Group[0].Tag
   $pairs[($tag.Type+'-'+$tag.Region.Id)]=$group.Group[0].Background.Color.ToString()
   $expectedTop=switch($tag.Type){'mask' {20} 'mute' {40} default {0}}
   $expectedHeight=if($tag.Type -eq 'mute'){40}else{20}
   if($group.Group[0].Height -ne $expectedHeight){throw 'Range extends outside its media row'}
   if([Windows.Controls.Canvas]::GetTop($group.Group[0]) -ne $expectedTop){throw 'Incorrect range lane'}
  }
  return $pairs
 }
 $colors=Get-TestRangeColors
 if($colors.Count -ne 5 -or @($colors.Values|Sort-Object -Unique).Count -ne 5){throw 'Expected five distinguishable range colors'}
 if(!($editLayer.Children|Where-Object {$_.Tag -is [string] -and $_.Tag -eq 'Black 1'})){throw 'Missing blackout label'}
 restoreTrim $script:trimUndo $script:trimRedo
 if($script:masks.Count -ne 1){throw 'Mask undo failed'}
 restoreTrim $script:trimRedo $script:trimUndo
 if($script:masks.Count -ne 2){throw 'Mask redo failed'}
 $after=Get-TestRangeColors
 foreach($key in $colors.Keys){if($colors[$key] -ne $after[$key]){throw "Redo changed color $key"}}
 Remove-EditRange ([pscustomobject]@{Type='keep';Index=0})
 $after=Get-TestRangeColors
 if($after.Count -ne 4 -or $script:primaryRangeId -ne 2 -or $InHandle.ToolTip -ne 'Trim 1 start'){throw 'Primary promotion or renumbering failed'}
 foreach($key in $after.Keys){if($colors[$key] -ne $after[$key]){throw "Removal changed color $key"}}
 restoreTrim $script:trimUndo $script:trimRedo
 $after=Get-TestRangeColors
 foreach($key in $colors.Keys){if($colors[$key] -ne $after[$key]){throw "Undo changed color $key"}}
 Remove-EditRange ([pscustomobject]@{Type='mask';Region=$script:masks[0]})
 if((Get-RangeStyle 'mask' $script:masks[0].Id).Label -ne 'Black 1'){throw 'Black range did not renumber'}
 Remove-EditRange ([pscustomobject]@{Type='mask';Region=$script:masks[0]})
 Add-EditRange .7 $true
 if((Get-RangeStyle 'mask' $script:masks[0].Id).Label -ne 'Black 1' -or $script:masks[0].Id -ne 1){throw 'Empty blackout list did not restart'}
 Add-EditRange .7 $false -Mute
 Add-EditRange 2.5 $false -Mute
 $muteColors=Get-TestRangeColors
 if($muteColors.Count -ne 6 -or @($muteColors.Values|Sort-Object -Unique).Count -ne 6 -or !(Test-AudioRangeMute .7) -or (Test-AudioRangeMute 1.2)){throw 'Audio mute creation, colors or preview interval failed'}
 restoreTrim $script:trimUndo $script:trimRedo
 if($script:mutes.Count -ne 1){throw 'Audio mute undo failed'}
 restoreTrim $script:trimRedo $script:trimUndo
 if($script:mutes.Count -ne 2){throw 'Audio mute redo failed'}
 Remove-EditRange ([pscustomobject]@{Type='mute';Region=$script:mutes[0]})
 if((Get-RangeStyle 'mute' $script:mutes[0].Id).Label -ne 'Mute 1'){throw 'Mute range did not renumber'}
 Remove-EditRange ([pscustomobject]@{Type='reset'})
 if($script:rangeColorActive -or $script:masks.Count -or $script:keeps.Count -or $script:mutes.Count){throw 'Reset did not restore single trim styling'}
 restoreTrim $script:trimUndo $script:trimRedo
 Write-Output 'Range colors passed: unique matched pairs, contiguous numbering, media lanes and stable colors across undo, redo, removal and reset.'

 $script:end=1.0;$script:keeps=@([pscustomobject]@{A=2.0;B=3.0})
 $script:masks=@([pscustomobject]@{A=.5;B=2.25},[pscustomobject]@{A=2.5;B=2.75})
 $script:mutes=@([pscustomobject]@{A=.15;B=.45},[pscustomobject]@{A=2.2;B=2.6},[pscustomobject]@{A=2.4;B=2.65})
 $fixture.FullName=Join-Path $state 'range test.mp4'
 & ffmpeg.exe -nostdin -loglevel error -f lavfi -i 'color=white:s=160x90:d=4:r=30' -f lavfi -i 'sine=frequency=440:duration=4' -map 0:v -map 1:a -map 1:a -metadata:s:a:0 'handler_name=GoopClip Mix' -metadata:s:a:1 'handler_name=GoopClip Stem: Game' -c:v libx264 -c:a aac $fixture.FullName
 if($LASTEXITCODE){throw 'Edit fixture creation failed'}
 & ffprobe.exe -v error -select_streams a -show_entries 'stream_tags=handler_name' -of json $fixture.FullName|Set-Content -LiteralPath $fixture.TracksFile -Encoding UTF8
 updateMixer $fixture
 $script:mixPending=$null;$script:wavePending=$null
 $MixerRows.Children[0].Children[2].Value=55
 $copy=Join-Path $state 'trim edit.mp4';$share=Join-Path $state 'share edit.mp4'
 [IO.File]::WriteAllText(($fixture.SecondsFile+'.fps'),'30/1')
 $render=@(Get-RenderArguments $fixture @('-c:v','libx264','-preset','ultrafast') $copy -KeepStems)
 & ffmpeg.exe @render
 if($LASTEXITCODE){throw "Trim render failed: $render"}
 $savedEncoder=$env:GOOPCLIP_ENCODER
 try{
  $env:GOOPCLIP_ENCODER='libx264'
  $env:GOOPCLIP_EDIT_VIDEO=Get-VideoEdits
  $env:GOOPCLIP_EDIT_LENGTH=Edit-Time (Get-EditLength)
  $env:GOOPCLIP_MIX_FILTER=(Get-EditAudio $fixture).Graph
  & $engine export $fixture.FullName $share 2 360 30
  if($LASTEXITCODE){throw 'Compressed timeline export failed'}
 }finally{$env:GOOPCLIP_EDIT_VIDEO=$null;$env:GOOPCLIP_EDIT_LENGTH=$null;$env:GOOPCLIP_MIX_FILTER=$null;$env:GOOPCLIP_ENCODER=$savedEncoder}
 foreach($rendered in $copy,$share){
  $check=(& ffprobe.exe -v error -show_entries 'stream=codec_type,duration:stream_tags=handler_name' -of json $rendered|Out-String)|ConvertFrom-Json
  $audioStreams=@($check.streams|Where-Object codec_type -eq 'audio')
  if(!$audioStreams.Count -or ($rendered -eq $copy -and $audioStreams[1].tags.handler_name -ne 'GoopClip Stem: Game')){throw 'Trim lost audio tracks'}
  foreach($track in $check.streams){if([math]::Abs([double]$track.duration-2) -gt .08){throw "Wrong track duration $($track.duration)"}}
  for($i=0;$i -lt $audioStreams.Count;$i++){
   $pcm=$rendered+".mute-$i.pcm"
   & ffmpeg.exe -nostdin -v error -i $rendered -map "0:a:$i" -ac 1 -ar 8000 -f s16le $pcm
   if($LASTEXITCODE){throw 'Could not decode mute verification audio'}
   $bytes=[IO.File]::ReadAllBytes($pcm)
   foreach($window in @(@(.25,.35,$true),@(.60,.80,$false),@(1.30,1.50,$true),@(1.75,1.85,$false))){
    $sum=0.0;$count=0
    for($sample=[int]($window[0]*8000);$sample -lt [int]($window[1]*8000);$sample++){
     $v=[double][BitConverter]::ToInt16($bytes,$sample*2);$sum+=$v*$v;$count++
    }
    $rms=[math]::Sqrt($sum/$count)
    if(($window[2] -and $rms -gt 20) -or (!$window[2] -and $rms -lt 100)){throw "Mute/sound mismatch: $rendered audio $i at $($window[0])s RMS $rms"}
   }
  }
  $raw=$rendered+'.gray'
  & ffmpeg.exe -nostdin -v error -i $rendered -vf 'scale=1:1' -pix_fmt gray -f rawvideo $raw
  $gray=[IO.File]::ReadAllBytes($raw)
  if($gray.Length -ne 60 -or $gray[6] -lt 220 -or $gray[21] -gt 20 -or $gray[34] -gt 20 -or $gray[41] -lt 220 -or $gray[49] -gt 20 -or $gray[57] -lt 220){throw "Black frame or join mismatch: $gray"}
 }
 Write-Output 'Timeline edits passed: repeated splits, mask undo/redo, joined video, audio duration, saved stems, muted intervals and compressed black frames.'
 $timer.Start()
}

# Simulate a game exit with two saves and an older clip from the same game.
$prefs.Folder=$defaultFolder
$prefs.ReviewAfterGame='On'
$reviewSample=Join-Path $defaultFolder 'Factorio-clip-12-1.mp4'
& ffmpeg.exe -nostdin -v error -f lavfi -i 'color=blue:s=160x90:d=1' -c:v libx264 $reviewSample
if($LASTEXITCODE){throw 'Review fixture failed'}
hideMainWindow
# A parked or closed preview may never deliver a pending MediaOpened event.
# Game-exit review must still restore the editor from the tray.
$script:previewSwitch=$true
reviewExitedGames
if($w.IsVisible){throw 'Review opened without a save'}
foreach($i in 2,3,4,5){
 $savedPath=Join-Path $defaultFolder "Factorio-clip-12-$i.mp4"
 Copy-Item -LiteralPath $reviewSample -Destination $savedPath
 trackSource "Clip source $PID $savedPath"
 trackSource "Clip source $PID $savedPath"
}
reviewExitedGames
if($w.IsVisible){throw 'Game still running'}
$script:reviewGames[$PID].Process.Dispose()
$script:reviewGames[$PID].Process=$null
reviewExitedGames
$w.UpdateLayout()
if(!$ReviewPane.IsVisible -or $ReviewRows.Items.Count -ne 4 -or ($ReviewRows.Items|Where-Object FullName -eq $reviewSample)){throw "Session clip isolation failed: visible=$($ReviewPane.IsVisible), rows=$($ReviewRows.Items.Count), previewSwitch=$($script:previewSwitch)"}
if(!$RootLayout.IsVisible -or $RootLayout.IsEnabled){throw 'Review must overlay and block the editor'}
$positions=foreach($i in 0..3){$ReviewRows.ItemContainerGenerator.ContainerFromIndex($i).TranslatePoint([Windows.Point]::new(0,0),$ReviewRows)}
if($positions[1].X -le $positions[0].X -or $positions[1].Y -ne $positions[0].Y -or $positions[2].Y -le $positions[0].Y -or $positions[2].X -ne $positions[0].X){throw 'Review grid layout failed'}
$ReviewContinue.RaiseEvent([Windows.RoutedEventArgs]::new([Windows.Controls.Button]::ClickEvent))
reviewExitedGames
if($ReviewPane.IsVisible -or !$RootLayout.IsVisible -or !$RootLayout.IsEnabled){throw 'Review did not dismiss'}
trackSource "Clip source 2147483647 $reviewSample"
reviewExitedGames
$w.UpdateLayout()
$container=$ReviewRows.ItemContainerGenerator.ContainerFromIndex(0)
$openButton=[Windows.Media.VisualTreeHelper]::GetChild($container,0)
$openButton.RaiseEvent([Windows.RoutedEventArgs]::new([Windows.Controls.Button]::ClickEvent))
if($ReviewPane.IsVisible -or $Library.SelectedItem.FullName -ne $reviewSample){throw 'Review clip did not open'}
Write-Output 'New clips review passed: tray restore, live session, deduplication, older clip exclusion, Continue and Open clip.'

function Wait-StepPreview {
 $deadline=[datetime]::UtcNow.AddSeconds(12)
 while($script:frameTask -or $script:framePending){
  if([datetime]::UtcNow -gt $deadline){throw 'Frame preview timed out'}
  Start-Sleep -Milliseconds 15
  pumpFramePreview
 }
 if(!$FramePreview.Source){throw 'Missing stepped frame'}
}
$sampleFrames=Join-Path $state 'uneven frames.mp4'
& ffmpeg.exe -nostdin -v error -y -f lavfi -i 'testsrc2=size=160x90:rate=10:duration=1' -vf 'select=eq(n\,0)+eq(n\,1)+eq(n\,4)+eq(n\,9)' -fps_mode vfr -c:v libx264 $sampleFrames
if($LASTEXITCODE){throw 'Frame fixture failed'}
clearFramePreview
$script:activeClip=$sampleFrames;$script:frameTimes=$null;$script:recentFrames.Clear()
$Player.Source=[uri]$sampleFrames;$Timeline.IsEnabled=$true;$script:length=1.0;$script:point=0.0
stepFrame -1;stepFrame 1;stepFrame 1
Wait-StepPreview
if($script:point -ne 0.4 -or $script:frameTimes.Length -ne 4){throw "Wrong VFR step $script:point"}
$savedFrame=$FramePreview.Source
$reference=Join-Path $state 'third-frame.png'
& ffmpeg.exe -nostdin -v error -y -threads 1 -i $sampleFrames -vf 'select=eq(n\,2),scale=1280:-2:force_original_aspect_ratio=decrease' -frames:v 1 -threads 1 $reference
if($LASTEXITCODE){throw 'Reference frame failed'}
$expectedFrame=readPreview $reference
function Get-StepPixels($image){
 $stride=[int][math]::Ceiling($image.PixelWidth*$image.Format.BitsPerPixel/8)
 $pixels=New-Object byte[] ($stride*$image.PixelHeight)
 $image.CopyPixels($pixels,$stride,0)
 return [Convert]::ToBase64String($pixels)
}
if((Get-StepPixels $savedFrame) -ne (Get-StepPixels $expectedFrame)){throw 'Preview pixels differ from third decoded frame'}
stepFrame 1;stepFrame 1
Wait-StepPreview
if($script:point -ne 0.9){throw 'Stepped beyond final frame'}
stepFrame -1
if($FramePreview.Source -ne $savedFrame -or $script:point -ne 0.4){throw 'Reverse step missed cached frame'}
clearFramePreview
$script:point=0.35
stepFrame 1
if($script:point -ne 0.4){throw 'Skipped frame after seek'}
clearFramePreview
Write-Output 'Frame stepping passed: VFR, click bursts, boundaries, reverse and seek.'
