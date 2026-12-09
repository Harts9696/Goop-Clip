param([switch]$SmokeTest)
# Windows PowerShell 5.1, STA. The UI runs separately from the Rust capture engine.
$ErrorActionPreference='Stop'
Add-Type -AssemblyName PresentationFramework,PresentationCore,WindowsBase,System.Windows.Forms,System.Drawing
$root=Split-Path $PSScriptRoot
$engine=Join-Path $root 'target\release\goopclip.exe'
$state=Join-Path $env:LOCALAPPDATA 'GoopClip'
[void][IO.Directory]::CreateDirectory($state)
$config=Join-Path $state 'desktop.json'
$prefs=@{Folder=(Join-Path $root 'clips');Theme='Forest';Accent='';Height='native';Fps='120';Mbps='40';Seconds='30';Hotkey='Ctrl+Shift+F10';Monitor='0';Mic='default';Playback='';Limit='10';ExportHeight='720';ExportFps='60'}
if(Test-Path $config){try{$saved=Get-Content $config -Raw | ConvertFrom-Json;foreach($k in @($prefs.Keys)){if($null -ne $saved.$k){$prefs[$k]=[string]$saved.$k}}}catch{}}
[xml]$xml=@'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation" xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml" Title="GoopClip" Width="960" Height="710" MinWidth="760" MinHeight="570" WindowStartupLocation="CenterScreen">
<Window.Resources><Style TargetType="Button"><Setter Property="Padding" Value="12,6"/><Setter Property="Margin" Value="3"/></Style><Style TargetType="TextBox"><Setter Property="Padding" Value="5"/><Setter Property="Margin" Value="3"/></Style><Style TargetType="ComboBox"><Setter Property="Margin" Value="3"/><Setter Property="MinWidth" Value="70"/></Style></Window.Resources>
<DockPanel Margin="18"><StackPanel DockPanel.Dock="Top"><DockPanel><Button x:Name="Toggle" DockPanel.Dock="Right" Content="Start replay"/><TextBlock FontSize="28" FontWeight="SemiBold" Text="GoopClip"/></DockPanel><TextBlock x:Name="Status" Margin="0,4,0,12" Text="Replay stopped" TextWrapping="Wrap"/></StackPanel>
<TabControl x:Name="Tabs"><TabItem Header="Clips"><Grid Margin="8"><Grid.ColumnDefinitions><ColumnDefinition Width="2*"/><ColumnDefinition Width="5*"/></Grid.ColumnDefinitions><ListBox x:Name="Library" DisplayMemberPath="BaseName" ScrollViewer.HorizontalScrollBarVisibility="Disabled"/><DockPanel Grid.Column="1" Margin="12,0,0,0">
<StackPanel DockPanel.Dock="Bottom"><Slider x:Name="Seek" Minimum="0" Maximum="1"/><WrapPanel><Button x:Name="Play" Content="Play / Pause"/><Button x:Name="MarkIn" Content="Set trim start"/><Button x:Name="MarkOut" Content="Set trim end"/><Button x:Name="Trim" Content="Save trimmed copy"/></WrapPanel><TextBlock x:Name="Range" Margin="4"/>
<WrapPanel VerticalAlignment="Center"><TextBlock VerticalAlignment="Center" Text="Target MB"/><TextBox x:Name="Limit" Width="45"/><TextBlock VerticalAlignment="Center" Text="Height"/><ComboBox x:Name="ExportHeight"/><TextBlock VerticalAlignment="Center" Text="FPS"/><ComboBox x:Name="ExportFps"/><Button x:Name="Export" Content="Share / Export"/></WrapPanel><Button x:Name="Drag" Content="Drag exported MP4 to Discord" IsEnabled="False"/><TextBlock x:Name="JobStatus" TextWrapping="Wrap"/></StackPanel>
<Border Background="Black"><MediaElement x:Name="Player" LoadedBehavior="Manual" UnloadedBehavior="Stop" Stretch="Uniform"/></Border></DockPanel></Grid></TabItem>
<TabItem Header="Settings"><ScrollViewer><StackPanel x:Name="Fields" Margin="14"/></ScrollViewer></TabItem></TabControl></DockPanel></Window>
'@
$w=[Windows.Markup.XamlReader]::Load((New-Object Xml.XmlNodeReader $xml))
foreach($n in 'Toggle Status Tabs Library Seek Play MarkIn MarkOut Trim Range Limit ExportHeight ExportFps Export Drag JobStatus Player Fields'.Split()){Set-Variable -Name $n -Value $w.FindName($n)}
function options($c,$values,$value){foreach($v in $values){[void]$c.Items.Add([string]$v)};$c.SelectedItem=[string]$value}
$devices=@(& $engine desktop-devices 2>$null)
$micNames=@('','default')+@($devices|Where-Object {$_ -like 'mic|*'}|ForEach-Object {$_.Substring(4)})
$outNames=@('')+@($devices|Where-Object {$_ -like 'out|*'}|ForEach-Object {$_.Substring(4)})
$choices=@{Mic=$micNames;Playback=$outNames;Theme=@('Forest','Midnight','Light');Height=@('native','360','720','1080','1440','2160');Fps=@('30','60','120');Seconds=@('15','30','60','120')}
$fieldsMap=@{}
foreach($pair in @('Folder|Clip folder','Theme|Theme','Accent|Custom accent (optional #RRGGBB)','Height|Recording height','Fps|Recording FPS','Mbps|Video bitrate (Mbps)','Seconds|Replay seconds','Monitor|Monitor index (primary = 0)','Hotkey|Save hotkey','Mic|Microphone (default, exact device name, or blank for off)','Playback|Playback device (blank for Windows default, or exact device name)')){
 $k,$label=$pair.Split('|');$row=New-Object Windows.Controls.DockPanel;$lab=New-Object Windows.Controls.TextBlock;$lab.Text=$label;$lab.Width=375;$lab.VerticalAlignment='Center';[void]$row.Children.Add($lab)
 if($choices.ContainsKey($k)){$c=New-Object Windows.Controls.ComboBox;options $c $choices[$k] $prefs[$k];if($k -in 'Mic','Playback'){$c.IsEditable=$true;$c.Text=$prefs[$k]}}else{$c=New-Object Windows.Controls.TextBox;$c.Text=$prefs[$k]}
 [void]$row.Children.Add($c);[void]$Fields.Children.Add($row);$fieldsMap[$k]=$c
}
$browse=New-Object Windows.Controls.Button;$browse.Content='Choose clip folder...'
$browse.Add_Click({$d=New-Object Windows.Forms.FolderBrowserDialog;try{if($d.ShowDialog() -eq 'OK'){$fieldsMap.Folder.Text=$d.SelectedPath}}finally{$d.Dispose()}})
[void]$Fields.Children.Add($browse)
$apply=New-Object Windows.Controls.Button;$apply.Content='Save settings';[void]$Fields.Children.Add($apply)
$Limit.Text=$prefs.Limit;options $ExportHeight @('360','720','1080','1440','2160') $prefs.ExportHeight;options $ExportFps @('30','60','120') $prefs.ExportFps
function saveSettings {
 foreach($k in $fieldsMap.Keys){$c=$fieldsMap[$k];$prefs[$k]=if($k -in 'Mic','Playback'){$c.Text.Trim()}elseif($choices.ContainsKey($k)){[string]$c.SelectedItem}else{$c.Text.Trim()}}
 if(![IO.Path]::IsPathRooted($prefs.Folder)){throw 'Use an absolute clip folder path.'}
 if($prefs.Accent -and $prefs.Accent -notmatch '^#[0-9a-fA-F]{6}$prefs.ExportHeight=[string]$ExportHeight.SelectedItem;$prefs.ExportFps=[string]$ExportFps.SelectedItem
 $prefs|ConvertTo-Json|Set-Content -LiteralPath $config -Encoding UTF8
}
function paint {
 $bg,$fg,$accent=switch($prefs.Theme){'Midnight'{'#171B28';'#E8EEFF';'#A7B9FF'} 'Light'{'#F5F6F3';'#202822';'#A2DDB0'} default{'#16231E';'#EDF6EF';'#83D6A0'}}
 if($prefs.Accent -match '^#[0-9a-fA-F]{6}$w.Foreground=$fg;$Toggle.Background=$accent;$Toggle.Foreground='Black'
}
function refresh {
 $prev=$Library.SelectedItem.FullName
 $items=@(Get-ChildItem -LiteralPath $prefs.Folder -Filter '*.mp4' -File -ErrorAction SilentlyContinue|Where-Object {$_.Name -notlike '*.tmp.mp4'}|Sort-Object LastWriteTime -Descending)
 $sig=($items.FullName -join '|')
 if($sig -ne $script:signature){$script:signature=$sig;$Library.ItemsSource=$items;if($prev){$Library.SelectedItem=$items|Where-Object FullName -eq $prev|Select-Object -First 1}}
}
function guard([scriptblock]$action){try{& $action}catch{$JobStatus.Text=$_.Exception.Message;[void][Windows.MessageBox]::Show($_.Exception.Message,'GoopClip')}}
function launch($exe,$arguments,$tag){
 $uid=[guid]::NewGuid().ToString('N');$out=Join-Path $state "$uid.out";$err=Join-Path $state "$uid.err"
 $quoted=foreach($v in $arguments){$v=[string]$v;if($v.Contains('"')){throw 'A setting contains an unsupported quotation mark.'};'"'+($v -replace '(\\+)$','$1$1')+'"'}
 $proc=Start-Process -FilePath $exe -ArgumentList ($quoted -join ' ') -WorkingDirectory $root -WindowStyle Hidden -RedirectStandardOutput $out -RedirectStandardError $err -PassThru
 $null=$proc.Handle
 [pscustomobject]@{Process=$proc;Out=$out;Err=$err;Tag=$tag}
}
function finish($task){
 $task.Process.WaitForExit();$code=$task.Process.ExitCode
 $message=(Get-Content -LiteralPath $task.Err -Tail 4 -ErrorAction SilentlyContinue) -join ' '
 if($null -eq $code){throw "Could not read exit status for $($task.Tag). Logs: $($task.Err)"}
 if(!$code){Remove-Item -LiteralPath $task.Out,$task.Err -ErrorAction SilentlyContinue}
 $task.Process.Dispose()
 if($code){throw "$($task.Tag) failed. $message (log: $($task.Err))"}
}
function startReplay {
 saveSettings
 $env:GOOPCLIP_MIC=if($prefs.Mic){$prefs.Mic}else{$null}
 $env:GOOPCLIP_OUTPUT_DEVICE=if($prefs.Playback){$prefs.Playback}else{$null}
 $env:GOOPCLIP_CAPTURE_FPS='240'
 $script:stopPath=Join-Path $state ("stop-"+[guid]::NewGuid());$env:GOOPCLIP_STOP_FILE=$stopPath
 $script:rec=launch $engine @('replay',$prefs.Folder,$prefs.Height,$prefs.Fps,$prefs.Mbps,$prefs.Seconds,$prefs.Hotkey,$prefs.Monitor) 'Replay'
 $script:lastSaved='';$Toggle.Content='Stop replay';$Status.Text="Starting replay  |  $($prefs.Hotkey) saves a clip";$Fields.IsEnabled=$false
}
function stopReplay {if($script:rec){[IO.File]::WriteAllText($script:stopPath,'stop');$Status.Text='Stopping replay and finishing saves';$Toggle.IsEnabled=$false}}
$Toggle.Add_Click({guard {if($script:rec){stopReplay}else{startReplay}}})
$apply.Add_Click({guard {saveSettings;paint;refresh;$Status.Text='Settings saved'}})
function rangeText {$Range.Text=('Trim  {0:N2} s  to  {1}' -f $script:begin,$(if($null -eq $script:end){'end'}else{"$($script:end) s"}))}
$Library.Add_SelectionChanged({$f=$Library.SelectedItem;if($f){$Player.Source=[uri]$f.FullName;$Player.Play();$Player.Pause();$script:playing=$false;$script:begin=0;$script:end=$null;rangeText}})
$Player.Add_MediaFailed({$JobStatus.Text='Windows could not play this clip.'})
$Player.Add_MediaEnded({$Player.Position=[timespan]::Zero;$Player.Pause();$script:playing=$false})
$Play.Add_Click({if($Player.Source){if($script:playing){$Player.Pause()}else{$Player.Play()};$script:playing=!$script:playing}})
$Seek.Add_ValueChanged({if(!$script:syncSeek -and $Player.Source){$Player.Position=[timespan]::FromSeconds($Seek.Value)}})
$MarkIn.Add_Click({$script:begin=[math]::Round($Player.Position.TotalSeconds,3);rangeText})
$MarkOut.Add_Click({$script:end=[math]::Round($Player.Position.TotalSeconds,3);rangeText})
function decimalArg($n){$n.ToString('0.###',[Globalization.CultureInfo]::InvariantCulture)}
function newJob($kind){
 if($script:jobTask){throw 'Another clip job is running.'}
 $f=$Library.SelectedItem;if(!$f){throw 'Select a clip first.'}
 $uid=[guid]::NewGuid().ToString('N').Substring(0,8)
 if($kind -eq 'Trim'){
 if(!$Player.NaturalDuration.HasTimeSpan){throw 'Wait for playback to load.'}
 $endPos=if($null -eq $script:end){$Player.NaturalDuration.TimeSpan.TotalSeconds}else{$script:end}
 if($endPos -le $script:begin){throw 'Set the end after the start.'}
 $dest=Join-Path $prefs.Folder "$($f.BaseName)-trim-$uid.mp4"
 $script:tempTrim=Join-Path $prefs.Folder "$uid.tmp.mp4"
 $argsList=@('-hide_banner','-loglevel','error','-nostdin','-n','-ss',(decimalArg $script:begin),'-i',$f.FullName,'-t',(decimalArg ($endPos-$script:begin)),'-map','0:v:0','-map','0:a:0?','-c:v','h264_nvenc','-preset','p1','-cq','19','-c:a','aac','-b:a','192k','-movflags','+faststart',$script:tempTrim)
 $script:jobTask=launch 'ffmpeg.exe' $argsList 'Trim'
 }else{
 $cap=0;if(![int]::TryParse($Limit.Text,[ref]$cap) -or $cap -lt 1 -or $cap -gt 1000){throw 'Choose a target from 1 to 1000 MB.'}
 $dir=Join-Path $prefs.Folder 'Exports';[void][IO.Directory]::CreateDirectory($dir)
 $dest=Join-Path $dir "$($f.BaseName)-$uid.mp4"
 $script:jobTask=launch $engine @('export',$f.FullName,$dest,$cap,$ExportHeight.SelectedItem,$ExportFps.SelectedItem) 'Export'
 $Drag.IsEnabled=$false
 }
 $script:destination=$dest;$JobStatus.Text="$kind in progress..."
}
$Trim.Add_Click({guard {newJob 'Trim'}});$Export.Add_Click({guard {newJob 'Export'}})
$Drag.Add_PreviewMouseLeftButtonDown({if($script:exported -and (Test-Path -LiteralPath $script:exported)){
 $data=New-Object Windows.DataObject;$data.SetData([Windows.DataFormats]::FileDrop,[string[]]@($script:exported));[void][Windows.DragDrop]::DoDragDrop($Drag,$data,[Windows.DragDropEffects]::Copy)
}})
$tray=New-Object Windows.Forms.NotifyIcon;$tray.Icon=[Drawing.SystemIcons]::Application;$tray.Text='GoopClip';$tray.Visible=$true
$menu=New-Object Windows.Forms.ContextMenuStrip
[void]$menu.Items.Add('Open GoopClip',$null,{ $w.Show();$w.WindowState='Normal';[void]$w.Activate() })
[void]$menu.Items.Add('Start / stop replay',$null,{guard {if($script:rec){stopReplay}else{startReplay}}})
[void]$menu.Items.Add('Quit',$null,{$w.Close()});$tray.ContextMenuStrip=$menu
$tray.Add_DoubleClick({$w.Show();$w.WindowState='Normal';[void]$w.Activate()})
$w.Add_StateChanged({if($w.WindowState -eq 'Minimized'){$w.Hide()}})
$w.Add_Closing({param($sender,$eventArgs)
 if($script:jobTask -or $script:rec){$eventArgs.Cancel=$true;$script:quit=$true;stopReplay;$JobStatus.Text='Finishing background work before exit'}
})
$timer=New-Object Windows.Threading.DispatcherTimer;$timer.Interval=[timespan]::FromMilliseconds(400);$tick=0
$timer.Add_Tick({
 try{
 if($w.IsVisible -and $Player.NaturalDuration.HasTimeSpan){$script:syncSeek=$true;$Seek.Maximum=$Player.NaturalDuration.TimeSpan.TotalSeconds;$Seek.Value=$Player.Position.TotalSeconds;$script:syncSeek=$false}
 $script:tick++;if(($script:tick % 5) -eq 0 -and $w.IsVisible){refresh}
 if($script:rec){
 if($rec.Process.HasExited){$old=$script:rec;$script:rec=$null;$Fields.IsEnabled=$true;$Toggle.IsEnabled=$true;$Toggle.Content='Start replay';$Status.Text='Replay stopped';Remove-Item -LiteralPath $stopPath -ErrorAction SilentlyContinue;finish $old}
 elseif(($script:tick % 3) -eq 0){
 $lines=@(Get-Content -LiteralPath $rec.Out -Tail 10 -ErrorAction SilentlyContinue)
 if($Toggle.IsEnabled -and ($lines -match '^Replay buffering')){$Status.Text="Replay active  |  $($prefs.Seconds) seconds  |  $($prefs.Hotkey)"}
 $savedLine=$lines|Where-Object {$_ -like 'Saved *'}|Select-Object -Last 1
 if($savedLine -and $savedLine -ne $script:lastSaved){$script:lastSaved=$savedLine;$tray.ShowBalloonTip(1800,'Clip saved',[IO.Path]::GetFileName($savedLine.Substring(6)),[Windows.Forms.ToolTipIcon]::Info);refresh}
 }}
 if($script:jobTask -and $jobTask.Process.HasExited){$old=$script:jobTask;$script:jobTask=$null;try{finish $old;if($old.Tag -eq 'Trim'){[IO.File]::Move($tempTrim,$destination);refresh}else{$script:exported=$destination;$Drag.IsEnabled=$true};$JobStatus.Text="Ready: $destination"}finally{if($old.Tag -eq 'Trim'){Remove-Item -LiteralPath $tempTrim -ErrorAction SilentlyContinue}}}
 if($script:quit -and !$script:rec -and !$script:jobTask){$w.Close()}
 }catch{$JobStatus.Text=$_.Exception.Message;$Status.Text=$_.Exception.Message}
})
paint;refresh;$timer.Start()
try{if($SmokeTest){$w.Show();$w.UpdateLayout();$w.Close();Write-Output 'Desktop controls initialized'}else{[void]$w.ShowDialog()}}finally{$timer.Stop();$tray.Dispose();$Player.Close()}
){$accent=$prefs.Accent}
 $w.Background=$bg;$w.Foreground=$fg;$Toggle.Background=$accent;$Toggle.Foreground='Black'
}
function refresh {
 $prev=$Library.SelectedItem.FullName
 $items=@(Get-ChildItem -LiteralPath $prefs.Folder -Filter '*.mp4' -File -ErrorAction SilentlyContinue|Where-Object {$_.Name -notlike '*.tmp.mp4'}|Sort-Object LastWriteTime -Descending)
 $sig=($items.FullName -join '|')
 if($sig -ne $script:signature){$script:signature=$sig;$Library.ItemsSource=$items;if($prev){$Library.SelectedItem=$items|Where-Object FullName -eq $prev|Select-Object -First 1}}
}
function guard([scriptblock]$action){try{& $action}catch{$JobStatus.Text=$_.Exception.Message;[void][Windows.MessageBox]::Show($_.Exception.Message,'GoopClip')}}
function launch($exe,$arguments,$tag){
 $uid=[guid]::NewGuid().ToString('N');$out=Join-Path $state "$uid.out";$err=Join-Path $state "$uid.err"
 $quoted=foreach($v in $arguments){$v=[string]$v;if($v.Contains('"')){throw 'A setting contains an unsupported quotation mark.'};'"'+($v -replace '(\\+)$','$1$1')+'"'}
 $proc=Start-Process -FilePath $exe -ArgumentList ($quoted -join ' ') -WorkingDirectory $root -WindowStyle Hidden -RedirectStandardOutput $out -RedirectStandardError $err -PassThru
 [pscustomobject]@{Process=$proc;Out=$out;Err=$err;Tag=$tag}
}
function finish($task){
 $task.Process.WaitForExit();$code=$task.Process.ExitCode
 $message=(Get-Content -LiteralPath $task.Err -Tail 4 -ErrorAction SilentlyContinue) -join ' '
 if(!$code){Remove-Item -LiteralPath $task.Out,$task.Err -ErrorAction SilentlyContinue}
 $task.Process.Dispose()
 if($code){throw "$($task.Tag) failed. $message (log: $($task.Err))"}
}
function startReplay {
 saveSettings
 $env:GOOPCLIP_MIC=if($prefs.Mic){$prefs.Mic}else{$null}
 $env:GOOPCLIP_OUTPUT_DEVICE=if($prefs.Playback){$prefs.Playback}else{$null}
 $env:GOOPCLIP_CAPTURE_FPS='240'
 $script:stopPath=Join-Path $state ("stop-"+[guid]::NewGuid());$env:GOOPCLIP_STOP_FILE=$stopPath
 $script:rec=launch $engine @('replay',$prefs.Folder,$prefs.Height,$prefs.Fps,$prefs.Mbps,$prefs.Seconds,$prefs.Hotkey,$prefs.Monitor) 'Replay'
 $script:lastSaved='';$Toggle.Content='Stop replay';$Status.Text="Starting replay  |  $($prefs.Hotkey) saves a clip";$Fields.IsEnabled=$false
}
function stopReplay {if($script:rec){[IO.File]::WriteAllText($script:stopPath,'stop');$Status.Text='Stopping replay and finishing saves';$Toggle.IsEnabled=$false}}
$Toggle.Add_Click({guard {if($script:rec){stopReplay}else{startReplay}}})
$apply.Add_Click({guard {saveSettings;paint;refresh;$Status.Text='Settings saved'}})
function rangeText {$Range.Text=('Trim  {0:N2} s  to  {1}' -f $script:begin,$(if($null -eq $script:end){'end'}else{"$($script:end) s"}))}
$Library.Add_SelectionChanged({$f=$Library.SelectedItem;if($f){$Player.Source=[uri]$f.FullName;$Player.Play();$Player.Pause();$script:playing=$false;$script:begin=0;$script:end=$null;rangeText}})
$Player.Add_MediaFailed({$JobStatus.Text='Windows could not play this clip.'})
$Player.Add_MediaEnded({$Player.Position=[timespan]::Zero;$Player.Pause();$script:playing=$false})
$Play.Add_Click({if($Player.Source){if($script:playing){$Player.Pause()}else{$Player.Play()};$script:playing=!$script:playing}})
$Seek.Add_ValueChanged({if(!$script:syncSeek -and $Player.Source){$Player.Position=[timespan]::FromSeconds($Seek.Value)}})
$MarkIn.Add_Click({$script:begin=[math]::Round($Player.Position.TotalSeconds,3);rangeText})
$MarkOut.Add_Click({$script:end=[math]::Round($Player.Position.TotalSeconds,3);rangeText})
function decimalArg($n){$n.ToString('0.###',[Globalization.CultureInfo]::InvariantCulture)}
function newJob($kind){
 if($script:jobTask){throw 'Another clip job is running.'}
 $f=$Library.SelectedItem;if(!$f){throw 'Select a clip first.'}
 $uid=[guid]::NewGuid().ToString('N').Substring(0,8)
 if($kind -eq 'Trim'){
 if(!$Player.NaturalDuration.HasTimeSpan){throw 'Wait for playback to load.'}
 $endPos=if($null -eq $script:end){$Player.NaturalDuration.TimeSpan.TotalSeconds}else{$script:end}
 if($endPos -le $script:begin){throw 'Set the end after the start.'}
 $dest=Join-Path $prefs.Folder "$($f.BaseName)-trim-$uid.mp4"
 $script:tempTrim=Join-Path $prefs.Folder "$uid.tmp.mp4"
 $argsList=@('-hide_banner','-loglevel','error','-nostdin','-n','-ss',(decimalArg $script:begin),'-i',$f.FullName,'-t',(decimalArg ($endPos-$script:begin)),'-map','0:v:0','-map','0:a:0?','-c:v','h264_nvenc','-preset','p1','-cq','19','-c:a','aac','-b:a','192k','-movflags','+faststart',$script:tempTrim)
 $script:jobTask=launch 'ffmpeg.exe' $argsList 'Trim'
 }else{
 $cap=0;if(![int]::TryParse($Limit.Text,[ref]$cap) -or $cap -lt 1 -or $cap -gt 1000){throw 'Choose a target from 1 to 1000 MB.'}
 $dir=Join-Path $prefs.Folder 'Exports';[void][IO.Directory]::CreateDirectory($dir)
 $dest=Join-Path $dir "$($f.BaseName)-$uid.mp4"
 $script:jobTask=launch $engine @('export',$f.FullName,$dest,$cap,$ExportHeight.SelectedItem,$ExportFps.SelectedItem) 'Export'
 $Drag.IsEnabled=$false
 }
 $script:destination=$dest;$JobStatus.Text="$kind in progress..."
}
$Trim.Add_Click({guard {newJob 'Trim'}});$Export.Add_Click({guard {newJob 'Export'}})
$Drag.Add_PreviewMouseLeftButtonDown({if($script:exported -and (Test-Path -LiteralPath $script:exported)){
 $data=New-Object Windows.DataObject;$data.SetData([Windows.DataFormats]::FileDrop,[string[]]@($script:exported));[void][Windows.DragDrop]::DoDragDrop($Drag,$data,[Windows.DragDropEffects]::Copy)
}})
$tray=New-Object Windows.Forms.NotifyIcon;$tray.Icon=[Drawing.SystemIcons]::Application;$tray.Text='GoopClip';$tray.Visible=$true
$menu=New-Object Windows.Forms.ContextMenuStrip
[void]$menu.Items.Add('Open GoopClip',$null,{ $w.Show();$w.WindowState='Normal';[void]$w.Activate() })
[void]$menu.Items.Add('Start / stop replay',$null,{guard {if($script:rec){stopReplay}else{startReplay}}})
[void]$menu.Items.Add('Quit',$null,{$w.Close()});$tray.ContextMenuStrip=$menu
$tray.Add_DoubleClick({$w.Show();$w.WindowState='Normal';[void]$w.Activate()})
$w.Add_StateChanged({if($w.WindowState -eq 'Minimized'){$w.Hide()}})
$w.Add_Closing({param($sender,$eventArgs)
 if($script:jobTask -or $script:rec){$eventArgs.Cancel=$true;$script:quit=$true;stopReplay;$JobStatus.Text='Finishing background work before exit'}
})
$timer=New-Object Windows.Threading.DispatcherTimer;$timer.Interval=[timespan]::FromMilliseconds(400);$tick=0
$timer.Add_Tick({
 try{
 if($w.IsVisible -and $Player.NaturalDuration.HasTimeSpan){$script:syncSeek=$true;$Seek.Maximum=$Player.NaturalDuration.TimeSpan.TotalSeconds;$Seek.Value=$Player.Position.TotalSeconds;$script:syncSeek=$false}
 $script:tick++;if(($script:tick % 5) -eq 0 -and $w.IsVisible){refresh}
 if($script:rec){
 if($rec.Process.HasExited){$old=$script:rec;$script:rec=$null;$Fields.IsEnabled=$true;$Toggle.IsEnabled=$true;$Toggle.Content='Start replay';$Status.Text='Replay stopped';Remove-Item -LiteralPath $stopPath -ErrorAction SilentlyContinue;finish $old}
 elseif(($script:tick % 3) -eq 0){
 $lines=@(Get-Content -LiteralPath $rec.Out -Tail 10 -ErrorAction SilentlyContinue)
 if($Toggle.IsEnabled -and ($lines -match '^Replay buffering')){$Status.Text="Replay active  |  $($prefs.Seconds) seconds  |  $($prefs.Hotkey)"}
 $savedLine=$lines|Where-Object {$_ -like 'Saved *'}|Select-Object -Last 1
 if($savedLine -and $savedLine -ne $script:lastSaved){$script:lastSaved=$savedLine;$tray.ShowBalloonTip(1800,'Clip saved',[IO.Path]::GetFileName($savedLine.Substring(6)),[Windows.Forms.ToolTipIcon]::Info);refresh}
 }}
 if($script:jobTask -and $jobTask.Process.HasExited){$old=$script:jobTask;$script:jobTask=$null;try{finish $old;if($old.Tag -eq 'Trim'){[IO.File]::Move($tempTrim,$destination);refresh}else{$script:exported=$destination;$Drag.IsEnabled=$true};$JobStatus.Text="Ready: $destination"}finally{if($old.Tag -eq 'Trim'){Remove-Item -LiteralPath $tempTrim -ErrorAction SilentlyContinue}}}
 if($script:quit -and !$script:rec -and !$script:jobTask){$w.Close()}
 }catch{$JobStatus.Text=$_.Exception.Message;$Status.Text=$_.Exception.Message}
})
paint;refresh;$timer.Start()
try{[void]$w.ShowDialog()}finally{$timer.Stop();$tray.Dispose();$Player.Close()}
){throw 'Enter an accent as #RRGGBB or leave it blank.'}
 $prefs.Limit=$Limit.Text;$prefs.ExportHeight=[string]$ExportHeight.SelectedItem;$prefs.ExportFps=[string]$ExportFps.SelectedItem
 $prefs|ConvertTo-Json|Set-Content -LiteralPath $config -Encoding UTF8
}
function paint {
 $bg,$fg,$accent=switch($prefs.Theme){'Midnight'{'#171B28';'#E8EEFF';'#A7B9FF'} 'Light'{'#F5F6F3';'#202822';'#A2DDB0'} default{'#16231E';'#EDF6EF';'#83D6A0'}}
 if($prefs.Accent -match '^#[0-9a-fA-F]{6}$w.Foreground=$fg;$Toggle.Background=$accent;$Toggle.Foreground='Black'
}
function refresh {
 $prev=$Library.SelectedItem.FullName
 $items=@(Get-ChildItem -LiteralPath $prefs.Folder -Filter '*.mp4' -File -ErrorAction SilentlyContinue|Where-Object {$_.Name -notlike '*.tmp.mp4'}|Sort-Object LastWriteTime -Descending)
 $sig=($items.FullName -join '|')
 if($sig -ne $script:signature){$script:signature=$sig;$Library.ItemsSource=$items;if($prev){$Library.SelectedItem=$items|Where-Object FullName -eq $prev|Select-Object -First 1}}
}
function guard([scriptblock]$action){try{& $action}catch{$JobStatus.Text=$_.Exception.Message;[void][Windows.MessageBox]::Show($_.Exception.Message,'GoopClip')}}
function launch($exe,$arguments,$tag){
 $uid=[guid]::NewGuid().ToString('N');$out=Join-Path $state "$uid.out";$err=Join-Path $state "$uid.err"
 $quoted=foreach($v in $arguments){$v=[string]$v;if($v.Contains('"')){throw 'A setting contains an unsupported quotation mark.'};'"'+($v -replace '(\\+)$','$1$1')+'"'}
 $proc=Start-Process -FilePath $exe -ArgumentList ($quoted -join ' ') -WorkingDirectory $root -WindowStyle Hidden -RedirectStandardOutput $out -RedirectStandardError $err -PassThru
 [pscustomobject]@{Process=$proc;Out=$out;Err=$err;Tag=$tag}
}
function finish($task){
 $task.Process.WaitForExit();$code=$task.Process.ExitCode
 $message=(Get-Content -LiteralPath $task.Err -Tail 4 -ErrorAction SilentlyContinue) -join ' '
 if(!$code){Remove-Item -LiteralPath $task.Out,$task.Err -ErrorAction SilentlyContinue}
 $task.Process.Dispose()
 if($code){throw "$($task.Tag) failed. $message (log: $($task.Err))"}
}
function startReplay {
 saveSettings
 $env:GOOPCLIP_MIC=if($prefs.Mic){$prefs.Mic}else{$null}
 $env:GOOPCLIP_OUTPUT_DEVICE=if($prefs.Playback){$prefs.Playback}else{$null}
 $env:GOOPCLIP_CAPTURE_FPS='240'
 $script:stopPath=Join-Path $state ("stop-"+[guid]::NewGuid());$env:GOOPCLIP_STOP_FILE=$stopPath
 $script:rec=launch $engine @('replay',$prefs.Folder,$prefs.Height,$prefs.Fps,$prefs.Mbps,$prefs.Seconds,$prefs.Hotkey,$prefs.Monitor) 'Replay'
 $script:lastSaved='';$Toggle.Content='Stop replay';$Status.Text="Starting replay  |  $($prefs.Hotkey) saves a clip";$Fields.IsEnabled=$false
}
function stopReplay {if($script:rec){[IO.File]::WriteAllText($script:stopPath,'stop');$Status.Text='Stopping replay and finishing saves';$Toggle.IsEnabled=$false}}
$Toggle.Add_Click({guard {if($script:rec){stopReplay}else{startReplay}}})
$apply.Add_Click({guard {saveSettings;paint;refresh;$Status.Text='Settings saved'}})
function rangeText {$Range.Text=('Trim  {0:N2} s  to  {1}' -f $script:begin,$(if($null -eq $script:end){'end'}else{"$($script:end) s"}))}
$Library.Add_SelectionChanged({$f=$Library.SelectedItem;if($f){$Player.Source=[uri]$f.FullName;$Player.Play();$Player.Pause();$script:playing=$false;$script:begin=0;$script:end=$null;rangeText}})
$Player.Add_MediaFailed({$JobStatus.Text='Windows could not play this clip.'})
$Player.Add_MediaEnded({$Player.Position=[timespan]::Zero;$Player.Pause();$script:playing=$false})
$Play.Add_Click({if($Player.Source){if($script:playing){$Player.Pause()}else{$Player.Play()};$script:playing=!$script:playing}})
$Seek.Add_ValueChanged({if(!$script:syncSeek -and $Player.Source){$Player.Position=[timespan]::FromSeconds($Seek.Value)}})
$MarkIn.Add_Click({$script:begin=[math]::Round($Player.Position.TotalSeconds,3);rangeText})
$MarkOut.Add_Click({$script:end=[math]::Round($Player.Position.TotalSeconds,3);rangeText})
function decimalArg($n){$n.ToString('0.###',[Globalization.CultureInfo]::InvariantCulture)}
function newJob($kind){
 if($script:jobTask){throw 'Another clip job is running.'}
 $f=$Library.SelectedItem;if(!$f){throw 'Select a clip first.'}
 $uid=[guid]::NewGuid().ToString('N').Substring(0,8)
 if($kind -eq 'Trim'){
 if(!$Player.NaturalDuration.HasTimeSpan){throw 'Wait for playback to load.'}
 $endPos=if($null -eq $script:end){$Player.NaturalDuration.TimeSpan.TotalSeconds}else{$script:end}
 if($endPos -le $script:begin){throw 'Set the end after the start.'}
 $dest=Join-Path $prefs.Folder "$($f.BaseName)-trim-$uid.mp4"
 $script:tempTrim=Join-Path $prefs.Folder "$uid.tmp.mp4"
 $argsList=@('-hide_banner','-loglevel','error','-nostdin','-n','-ss',(decimalArg $script:begin),'-i',$f.FullName,'-t',(decimalArg ($endPos-$script:begin)),'-map','0:v:0','-map','0:a:0?','-c:v','h264_nvenc','-preset','p1','-cq','19','-c:a','aac','-b:a','192k','-movflags','+faststart',$script:tempTrim)
 $script:jobTask=launch 'ffmpeg.exe' $argsList 'Trim'
 }else{
 $cap=0;if(![int]::TryParse($Limit.Text,[ref]$cap) -or $cap -lt 1 -or $cap -gt 1000){throw 'Choose a target from 1 to 1000 MB.'}
 $dir=Join-Path $prefs.Folder 'Exports';[void][IO.Directory]::CreateDirectory($dir)
 $dest=Join-Path $dir "$($f.BaseName)-$uid.mp4"
 $script:jobTask=launch $engine @('export',$f.FullName,$dest,$cap,$ExportHeight.SelectedItem,$ExportFps.SelectedItem) 'Export'
 $Drag.IsEnabled=$false
 }
 $script:destination=$dest;$JobStatus.Text="$kind in progress..."
}
$Trim.Add_Click({guard {newJob 'Trim'}});$Export.Add_Click({guard {newJob 'Export'}})
$Drag.Add_PreviewMouseLeftButtonDown({if($script:exported -and (Test-Path -LiteralPath $script:exported)){
 $data=New-Object Windows.DataObject;$data.SetData([Windows.DataFormats]::FileDrop,[string[]]@($script:exported));[void][Windows.DragDrop]::DoDragDrop($Drag,$data,[Windows.DragDropEffects]::Copy)
}})
$tray=New-Object Windows.Forms.NotifyIcon;$tray.Icon=[Drawing.SystemIcons]::Application;$tray.Text='GoopClip';$tray.Visible=$true
$menu=New-Object Windows.Forms.ContextMenuStrip
[void]$menu.Items.Add('Open GoopClip',$null,{ $w.Show();$w.WindowState='Normal';[void]$w.Activate() })
[void]$menu.Items.Add('Start / stop replay',$null,{guard {if($script:rec){stopReplay}else{startReplay}}})
[void]$menu.Items.Add('Quit',$null,{$w.Close()});$tray.ContextMenuStrip=$menu
$tray.Add_DoubleClick({$w.Show();$w.WindowState='Normal';[void]$w.Activate()})
$w.Add_StateChanged({if($w.WindowState -eq 'Minimized'){$w.Hide()}})
$w.Add_Closing({param($sender,$eventArgs)
 if($script:jobTask -or $script:rec){$eventArgs.Cancel=$true;$script:quit=$true;stopReplay;$JobStatus.Text='Finishing background work before exit'}
})
$timer=New-Object Windows.Threading.DispatcherTimer;$timer.Interval=[timespan]::FromMilliseconds(400);$tick=0
$timer.Add_Tick({
 try{
 if($w.IsVisible -and $Player.NaturalDuration.HasTimeSpan){$script:syncSeek=$true;$Seek.Maximum=$Player.NaturalDuration.TimeSpan.TotalSeconds;$Seek.Value=$Player.Position.TotalSeconds;$script:syncSeek=$false}
 $script:tick++;if(($script:tick % 5) -eq 0 -and $w.IsVisible){refresh}
 if($script:rec){
 if($rec.Process.HasExited){$old=$script:rec;$script:rec=$null;$Fields.IsEnabled=$true;$Toggle.IsEnabled=$true;$Toggle.Content='Start replay';$Status.Text='Replay stopped';Remove-Item -LiteralPath $stopPath -ErrorAction SilentlyContinue;finish $old}
 elseif(($script:tick % 3) -eq 0){
 $lines=@(Get-Content -LiteralPath $rec.Out -Tail 10 -ErrorAction SilentlyContinue)
 if($Toggle.IsEnabled -and ($lines -match '^Replay buffering')){$Status.Text="Replay active  |  $($prefs.Seconds) seconds  |  $($prefs.Hotkey)"}
 $savedLine=$lines|Where-Object {$_ -like 'Saved *'}|Select-Object -Last 1
 if($savedLine -and $savedLine -ne $script:lastSaved){$script:lastSaved=$savedLine;$tray.ShowBalloonTip(1800,'Clip saved',[IO.Path]::GetFileName($savedLine.Substring(6)),[Windows.Forms.ToolTipIcon]::Info);refresh}
 }}
 if($script:jobTask -and $jobTask.Process.HasExited){$old=$script:jobTask;$script:jobTask=$null;try{finish $old;if($old.Tag -eq 'Trim'){[IO.File]::Move($tempTrim,$destination);refresh}else{$script:exported=$destination;$Drag.IsEnabled=$true};$JobStatus.Text="Ready: $destination"}finally{if($old.Tag -eq 'Trim'){Remove-Item -LiteralPath $tempTrim -ErrorAction SilentlyContinue}}}
 if($script:quit -and !$script:rec -and !$script:jobTask){$w.Close()}
 }catch{$JobStatus.Text=$_.Exception.Message;$Status.Text=$_.Exception.Message}
})
paint;refresh;$timer.Start()
try{[void]$w.ShowDialog()}finally{$timer.Stop();$tray.Dispose();$Player.Close()}
){$accent=$prefs.Accent}
 $w.Background=$bg;$w.Foreground=$fg;$Toggle.Background=$accent;$Toggle.Foreground='Black'
}
function refresh {
 $prev=$Library.SelectedItem.FullName
 $items=@(Get-ChildItem -LiteralPath $prefs.Folder -Filter '*.mp4' -File -ErrorAction SilentlyContinue|Where-Object {$_.Name -notlike '*.tmp.mp4'}|Sort-Object LastWriteTime -Descending)
 $sig=($items.FullName -join '|')
 if($sig -ne $script:signature){$script:signature=$sig;$Library.ItemsSource=$items;if($prev){$Library.SelectedItem=$items|Where-Object FullName -eq $prev|Select-Object -First 1}}
}
function guard([scriptblock]$action){try{& $action}catch{$JobStatus.Text=$_.Exception.Message;[void][Windows.MessageBox]::Show($_.Exception.Message,'GoopClip')}}
function launch($exe,$arguments,$tag){
 $uid=[guid]::NewGuid().ToString('N');$out=Join-Path $state "$uid.out";$err=Join-Path $state "$uid.err"
 $quoted=foreach($v in $arguments){$v=[string]$v;if($v.Contains('"')){throw 'A setting contains an unsupported quotation mark.'};'"'+($v -replace '(\\+)$','$1$1')+'"'}
 $proc=Start-Process -FilePath $exe -ArgumentList ($quoted -join ' ') -WorkingDirectory $root -WindowStyle Hidden -RedirectStandardOutput $out -RedirectStandardError $err -PassThru
 [pscustomobject]@{Process=$proc;Out=$out;Err=$err;Tag=$tag}
}
function finish($task){
 $task.Process.WaitForExit();$code=$task.Process.ExitCode
 $message=(Get-Content -LiteralPath $task.Err -Tail 4 -ErrorAction SilentlyContinue) -join ' '
 if(!$code){Remove-Item -LiteralPath $task.Out,$task.Err -ErrorAction SilentlyContinue}
 $task.Process.Dispose()
 if($code){throw "$($task.Tag) failed. $message (log: $($task.Err))"}
}
function startReplay {
 saveSettings
 $env:GOOPCLIP_MIC=if($prefs.Mic){$prefs.Mic}else{$null}
 $env:GOOPCLIP_OUTPUT_DEVICE=if($prefs.Playback){$prefs.Playback}else{$null}
 $env:GOOPCLIP_CAPTURE_FPS='240'
 $script:stopPath=Join-Path $state ("stop-"+[guid]::NewGuid());$env:GOOPCLIP_STOP_FILE=$stopPath
 $script:rec=launch $engine @('replay',$prefs.Folder,$prefs.Height,$prefs.Fps,$prefs.Mbps,$prefs.Seconds,$prefs.Hotkey,$prefs.Monitor) 'Replay'
 $script:lastSaved='';$Toggle.Content='Stop replay';$Status.Text="Starting replay  |  $($prefs.Hotkey) saves a clip";$Fields.IsEnabled=$false
}
function stopReplay {if($script:rec){[IO.File]::WriteAllText($script:stopPath,'stop');$Status.Text='Stopping replay and finishing saves';$Toggle.IsEnabled=$false}}
$Toggle.Add_Click({guard {if($script:rec){stopReplay}else{startReplay}}})
$apply.Add_Click({guard {saveSettings;paint;refresh;$Status.Text='Settings saved'}})
function rangeText {$Range.Text=('Trim  {0:N2} s  to  {1}' -f $script:begin,$(if($null -eq $script:end){'end'}else{"$($script:end) s"}))}
$Library.Add_SelectionChanged({$f=$Library.SelectedItem;if($f){$Player.Source=[uri]$f.FullName;$Player.Play();$Player.Pause();$script:playing=$false;$script:begin=0;$script:end=$null;rangeText}})
$Player.Add_MediaFailed({$JobStatus.Text='Windows could not play this clip.'})
$Player.Add_MediaEnded({$Player.Position=[timespan]::Zero;$Player.Pause();$script:playing=$false})
$Play.Add_Click({if($Player.Source){if($script:playing){$Player.Pause()}else{$Player.Play()};$script:playing=!$script:playing}})
$Seek.Add_ValueChanged({if(!$script:syncSeek -and $Player.Source){$Player.Position=[timespan]::FromSeconds($Seek.Value)}})
$MarkIn.Add_Click({$script:begin=[math]::Round($Player.Position.TotalSeconds,3);rangeText})
$MarkOut.Add_Click({$script:end=[math]::Round($Player.Position.TotalSeconds,3);rangeText})
function decimalArg($n){$n.ToString('0.###',[Globalization.CultureInfo]::InvariantCulture)}
function newJob($kind){
 if($script:jobTask){throw 'Another clip job is running.'}
 $f=$Library.SelectedItem;if(!$f){throw 'Select a clip first.'}
 $uid=[guid]::NewGuid().ToString('N').Substring(0,8)
 if($kind -eq 'Trim'){
 if(!$Player.NaturalDuration.HasTimeSpan){throw 'Wait for playback to load.'}
 $endPos=if($null -eq $script:end){$Player.NaturalDuration.TimeSpan.TotalSeconds}else{$script:end}
 if($endPos -le $script:begin){throw 'Set the end after the start.'}
 $dest=Join-Path $prefs.Folder "$($f.BaseName)-trim-$uid.mp4"
 $script:tempTrim=Join-Path $prefs.Folder "$uid.tmp.mp4"
 $argsList=@('-hide_banner','-loglevel','error','-nostdin','-n','-ss',(decimalArg $script:begin),'-i',$f.FullName,'-t',(decimalArg ($endPos-$script:begin)),'-map','0:v:0','-map','0:a:0?','-c:v','h264_nvenc','-preset','p1','-cq','19','-c:a','aac','-b:a','192k','-movflags','+faststart',$script:tempTrim)
 $script:jobTask=launch 'ffmpeg.exe' $argsList 'Trim'
 }else{
 $cap=0;if(![int]::TryParse($Limit.Text,[ref]$cap) -or $cap -lt 1 -or $cap -gt 1000){throw 'Choose a target from 1 to 1000 MB.'}
 $dir=Join-Path $prefs.Folder 'Exports';[void][IO.Directory]::CreateDirectory($dir)
 $dest=Join-Path $dir "$($f.BaseName)-$uid.mp4"
 $script:jobTask=launch $engine @('export',$f.FullName,$dest,$cap,$ExportHeight.SelectedItem,$ExportFps.SelectedItem) 'Export'
 $Drag.IsEnabled=$false
 }
 $script:destination=$dest;$JobStatus.Text="$kind in progress..."
}
$Trim.Add_Click({guard {newJob 'Trim'}});$Export.Add_Click({guard {newJob 'Export'}})
$Drag.Add_PreviewMouseLeftButtonDown({if($script:exported -and (Test-Path -LiteralPath $script:exported)){
 $data=New-Object Windows.DataObject;$data.SetData([Windows.DataFormats]::FileDrop,[string[]]@($script:exported));[void][Windows.DragDrop]::DoDragDrop($Drag,$data,[Windows.DragDropEffects]::Copy)
}})
$tray=New-Object Windows.Forms.NotifyIcon;$tray.Icon=[Drawing.SystemIcons]::Application;$tray.Text='GoopClip';$tray.Visible=$true
$menu=New-Object Windows.Forms.ContextMenuStrip
[void]$menu.Items.Add('Open GoopClip',$null,{ $w.Show();$w.WindowState='Normal';[void]$w.Activate() })
[void]$menu.Items.Add('Start / stop replay',$null,{guard {if($script:rec){stopReplay}else{startReplay}}})
[void]$menu.Items.Add('Quit',$null,{$w.Close()});$tray.ContextMenuStrip=$menu
$tray.Add_DoubleClick({$w.Show();$w.WindowState='Normal';[void]$w.Activate()})
$w.Add_StateChanged({if($w.WindowState -eq 'Minimized'){$w.Hide()}})
$w.Add_Closing({param($sender,$eventArgs)
 if($script:jobTask -or $script:rec){$eventArgs.Cancel=$true;$script:quit=$true;stopReplay;$JobStatus.Text='Finishing background work before exit'}
})
$timer=New-Object Windows.Threading.DispatcherTimer;$timer.Interval=[timespan]::FromMilliseconds(400);$tick=0
$timer.Add_Tick({
 try{
 if($w.IsVisible -and $Player.NaturalDuration.HasTimeSpan){$script:syncSeek=$true;$Seek.Maximum=$Player.NaturalDuration.TimeSpan.TotalSeconds;$Seek.Value=$Player.Position.TotalSeconds;$script:syncSeek=$false}
 $script:tick++;if(($script:tick % 5) -eq 0 -and $w.IsVisible){refresh}
 if($script:rec){
 if($rec.Process.HasExited){$old=$script:rec;$script:rec=$null;$Fields.IsEnabled=$true;$Toggle.IsEnabled=$true;$Toggle.Content='Start replay';$Status.Text='Replay stopped';Remove-Item -LiteralPath $stopPath -ErrorAction SilentlyContinue;finish $old}
 elseif(($script:tick % 3) -eq 0){
 $lines=@(Get-Content -LiteralPath $rec.Out -Tail 10 -ErrorAction SilentlyContinue)
 if($Toggle.IsEnabled -and ($lines -match '^Replay buffering')){$Status.Text="Replay active  |  $($prefs.Seconds) seconds  |  $($prefs.Hotkey)"}
 $savedLine=$lines|Where-Object {$_ -like 'Saved *'}|Select-Object -Last 1
 if($savedLine -and $savedLine -ne $script:lastSaved){$script:lastSaved=$savedLine;$tray.ShowBalloonTip(1800,'Clip saved',[IO.Path]::GetFileName($savedLine.Substring(6)),[Windows.Forms.ToolTipIcon]::Info);refresh}
 }}
 if($script:jobTask -and $jobTask.Process.HasExited){$old=$script:jobTask;$script:jobTask=$null;try{finish $old;if($old.Tag -eq 'Trim'){[IO.File]::Move($tempTrim,$destination);refresh}else{$script:exported=$destination;$Drag.IsEnabled=$true};$JobStatus.Text="Ready: $destination"}finally{if($old.Tag -eq 'Trim'){Remove-Item -LiteralPath $tempTrim -ErrorAction SilentlyContinue}}}
 if($script:quit -and !$script:rec -and !$script:jobTask){$w.Close()}
 }catch{$JobStatus.Text=$_.Exception.Message;$Status.Text=$_.Exception.Message}
})
paint;refresh;$timer.Start()
try{[void]$w.ShowDialog()}finally{$timer.Stop();$tray.Dispose();$Player.Close()}
