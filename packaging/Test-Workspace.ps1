# Called from the desktop smoke test, after profile and command checks.
if(!$SmokeTest){throw 'Requires a disposable smoke profile.'}
function Test-WorkspaceView([string]$viewName){
 $w.UpdateLayout()
 $width=[int]$w.Content.ActualWidth
 $height=[int]$w.Content.ActualHeight
 Write-Output "Layout $viewName - $width x $height / list $($Library.ActualHeight) / media $($VideoShell.ActualWidth) x $($VideoShell.ActualHeight)"
 if($env:GITHUB_ACTIONS -eq 'true'){
  $bmp=[Windows.Media.Imaging.RenderTargetBitmap]::new($width,$height,96,96,[Windows.Media.PixelFormats]::Pbgra32)
  $visual=[Windows.Media.DrawingVisual]::new()
  $ctx=$visual.RenderOpen()
  $rect=[Windows.Rect]::new(0,0,$width,$height)
  $ctx.DrawRectangle($w.Background,$null,$rect)
  $ctx.DrawRectangle([Windows.Media.VisualBrush]::new($w.Content),$null,$rect)
  $ctx.Close()
  $bmp.Render($visual)
  $encoder=[Windows.Media.Imaging.JpegBitmapEncoder]::new();$encoder.QualityLevel=77
  $encoder.Frames.Add([Windows.Media.Imaging.BitmapFrame]::Create($bmp))
  $ms=[IO.MemoryStream]::new()
  $encoder.Save($ms)
  $encoded=[Convert]::ToBase64String($ms.ToArray());$ms.Dispose()
  for($k=0;$k -lt $encoded.Length;$k+=4000){Write-Output ("VIEW-"+$viewName+" "+$encoded.Substring($k,[math]::Min(4000,$encoded.Length-$k)))}
 }
}
$fieldsMap.CalendarTheme.SelectedItem='Off'
paint 'Evergreen' ''
$JobStatus.Text=''
$Workspace.Visibility='Visible';$SettingsPane.Visibility='Collapsed'
Update-LibrarySurface
Test-WorkspaceView 'welcome'
$SettingsPane.Visibility='Visible';$Workspace.Visibility='Collapsed'
selectSettingsPage 'Capture';$SettingsButton.Content='Back to clips'
paint 'Forest' ''
Test-WorkspaceView 'settings'
$SettingsPane.Visibility='Collapsed';$Workspace.Visibility='Visible';$SettingsButton.Content='Settings'
$script:restoringSelection=$true
$demoRows=@(foreach($name in 'Last second save','Into the valley','Best of three','Night shift','Overtime','Race finish'){
 $sample=[GoopClipRow]::new();$sample.Title=$name;$sample.Subtitle='Sample game';$sample.Group='Today';$sample.Detail='8:42 PM    1:00';$sample
})
$Library.ItemsSource=$demoRows
$view=[Windows.Data.CollectionViewSource]::GetDefaultView($demoRows)
$view.GroupDescriptions.Add([Windows.Data.PropertyGroupDescription]::new('Group'))
$Library.SelectedIndex=0
Update-LibrarySurface
updateClipHeading $demoRows[0]
$DragSelected.IsEnabled=$true;$DeleteSelected.IsEnabled=$true;$Mixer.Visibility='Visible'
$script:length=60.0;$script:point=24.0;$script:begin=6.0;$script:end=51.0
$Timeline.IsEnabled=$true
$peaks=@(for($j=0;$j -lt 1280;$j++){[int](200+20000*[math]::Pow([math]::Cos($j/76),2)*[math]::Pow([math]::Sin($j*2.7),2))})
renderWaveforms @([pscustomobject]@{Name='Game';Peaks=$peaks},[pscustomobject]@{Name='Mic';Peaks=$peaks})
$w.UpdateLayout();resizeEditorTimeline;drawTimeline
Test-WorkspaceView 'editor'
$w.Width=900;$w.Height=580
$Drawer.Visibility='Visible';paint 'Light' ''
$w.UpdateLayout();resizeEditorTimeline;drawTimeline
Test-WorkspaceView 'compact'
