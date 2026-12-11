param([switch]$SmokeTest, [switch]$StartInTray)
# Windows PowerShell 5.1, STA. The UI runs separately from the Rust capture engine.
$ErrorActionPreference='Stop'
Add-Type -AssemblyName PresentationFramework,PresentationCore,WindowsBase,System.Windows.Forms,System.Drawing
$root=Split-Path $PSScriptRoot
$engine=Join-Path $root 'target\release\goopclip.exe'
$packagedEngine=Join-Path $root 'engine\goopclip.exe'
$defaultFolder=Join-Path $root 'clips'
if(Test-Path -LiteralPath $packagedEngine){
 $engine=$packagedEngine
 $defaultFolder=Join-Path ([Environment]::GetFolderPath('MyVideos')) 'GoopClip'
}
$state=Join-Path $env:LOCALAPPDATA 'GoopClip'
# Smoke tests must not touch a real profile, thumbnail cache or clip folder.
# The tester package expects independently installed FFmpeg on PATH.
if($env:GOOPCLIP_EXTERNAL_FFMPEG -eq '1'){
 $externalFF=(Get-Command ffmpeg.exe -ErrorAction Stop).Source
 $externalProbe=(Get-Command ffprobe.exe -ErrorAction Stop).Source
 $externalFilters=(& $externalFF -hide_banner -filters | Out-String)
 if($LASTEXITCODE -ne 0 -or $externalFilters -notmatch '\bgfxcapture\b'){throw 'GoopClip needs FFmpeg with gfxcapture. Run the GoopClip tester installer again to repair FFmpeg.'}
 & $externalProbe -version | Out-Null
 if($LASTEXITCODE -ne 0){throw 'The installed ffprobe executable could not start.'}
}
if($SmokeTest){
 $state=Join-Path ([IO.Path]::GetTempPath()) ('GoopClip-smoke-'+[guid]::NewGuid().ToString('N'))
 $defaultFolder=Join-Path $state 'Clips'
 if((Test-Path -LiteralPath $packagedEngine) -and $env:GOOPCLIP_EXTERNAL_FFMPEG -ne '1'){
  foreach($tool in 'ffmpeg.exe','ffprobe.exe'){
   & (Join-Path (Join-Path $root 'tools') $tool) -version | Out-Null
   if($LASTEXITCODE -ne 0){throw "Bundled $tool failed to start (exit $LASTEXITCODE)."}
  }
 }
}
[void][IO.Directory]::CreateDirectory($state)
function startupMark([string]$message){
 if($StartInTray -and !$SmokeTest){
  try{Add-Content -LiteralPath (Join-Path $state 'startup-timing.log') -Value ("{0:o} {1}" -f [DateTimeOffset]::Now,$message) -Encoding UTF8}catch{}
 }
}
startupMark 'Desktop initialization started'
$config=Join-Path $state 'desktop.json'
$metadataPath=Join-Path $state 'clip-metadata.json'
$script:clipMetadata=@{};$script:metadataReadOk=$true
if(Test-Path -LiteralPath $metadataPath){try{$data=Get-Content -LiteralPath $metadataPath -Raw|ConvertFrom-Json;foreach($entry in $data.PSObject.Properties){$script:clipMetadata[$entry.Name]=$entry.Value}}catch{$script:metadataReadOk=$false}}
function writeClipMetadata {
 $tmp=$metadataPath+'.tmp'
 $script:clipMetadata|ConvertTo-Json -Depth 4|Set-Content -LiteralPath $tmp -Encoding UTF8
 Move-Item -LiteralPath $tmp -Destination $metadataPath -Force
}

$prefs=@{Folder=$defaultFolder;Theme='Forest';Accent='';Height='native';Encoder='h264_nvenc';Fps='120';Mbps='40';Seconds='60';Hotkey='Ctrl+Shift+F10';ExtraHotkeys='';PostRoll='0';Monitor='0';Mic='default';Playback='';Limit='10';ExportHeight='720';ExportFps='60';ExportCodec='H.264';SaveBanner='On';SaveSound='On';SoundChoice='Soft chime';BannerStyle='Rounded card';BannerText='Goop Clipped';BannerPreset='Goop Clipped';RecordHotkey='';RecordNotify='On';ReviewAfterGame='On';AudioExclude='';AudioTracks='';AudioMode='System audio';MicNoise='Off';StorageGB='0';Startup='Off';ReplayAuto='Manual';GameApps='Wow.exe, RobloxPlayerBeta.exe, League of Legends.exe';UpdateChecks='Off';UpdateFolder='';Cleanup='Off';CleanupDays='30';ProfileMode='Default';CaptureMode='Monitor';ReplayRecovery='On';BannerPosition='Top right';ScreenshotHotkey='';LibrarySort='Newest first';MicMix='100';GameMix='100';DiscordMix='100'}
if(Test-Path $config){try{$saved=Get-Content $config -Raw | ConvertFrom-Json;foreach($k in @($prefs.Keys)){if($null -ne $saved.$k){$prefs[$k]=[string]$saved.$k}}}catch{}}
if($saved -and !$saved.PSObject.Properties['BannerPreset'] -and $prefs.BannerText -ne 'Goop Clipped'){$prefs.BannerPreset='Custom'}
if($prefs.SoundChoice -in 'Mechanical shutter','Digital shutter'){$prefs.SoundChoice='Camera shutter'}
if($prefs.SoundChoice -in 'Windows notification','Windows exclamation'){$prefs.SoundChoice='Windows chime'}
if($prefs.MicNoise -in 'On','Neural (AI)'){$prefs.MicNoise='Balanced'}
if($saved -and !$saved.PSObject.Properties['AudioMode']){
 if($prefs.AudioTracks){$prefs.AudioMode='Selected apps only'}elseif($prefs.AudioExclude){$prefs.AudioMode='Exclude one app'}
}
[xml]$xml=@'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation" xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml" Title="GoopClip" Width="1180" Height="750" MinWidth="900" MinHeight="580" FontFamily="Segoe UI" FontSize="14" WindowStartupLocation="CenterScreen" UseLayoutRounding="True">
<Window.Resources>
<SolidColorBrush x:Key="Panel" Color="#212827"/><SolidColorBrush x:Key="Surface" Color="#303936"/><SolidColorBrush x:Key="Accent" Color="#92D9AC"/><SolidColorBrush x:Key="Text" Color="#EDF3EF"/><SolidColorBrush x:Key="Ink" Color="#111714"/>
<Style TargetType="Button"><Setter Property="Padding" Value="15,8"/><Setter Property="Margin" Value="3"/><Setter Property="Cursor" Value="Hand"/><Setter Property="Foreground" Value="{DynamicResource Text}"/><Setter Property="Background" Value="{DynamicResource Surface}"/><Setter Property="Template"><Setter.Value><ControlTemplate TargetType="Button"><Border x:Name="Face" Background="{TemplateBinding Background}" CornerRadius="8" Padding="{TemplateBinding Padding}"><ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/></Border><ControlTemplate.Triggers><Trigger Property="IsMouseOver" Value="True"><Setter TargetName="Face" Property="Opacity" Value=".84"/></Trigger><Trigger Property="IsPressed" Value="True"><Setter TargetName="Face" Property="Opacity" Value=".65"/></Trigger><Trigger Property="IsEnabled" Value="False"><Setter TargetName="Face" Property="Opacity" Value=".5"/></Trigger></ControlTemplate.Triggers></ControlTemplate></Setter.Value></Setter></Style>
<Style TargetType="TextBox"><Setter Property="Padding" Value="12,8"/><Setter Property="Margin" Value="3"/><Setter Property="Foreground" Value="{DynamicResource Text}"/><Setter Property="Background" Value="{DynamicResource Surface}"/><Setter Property="CaretBrush" Value="{DynamicResource Text}"/><Setter Property="Template"><Setter.Value><ControlTemplate TargetType="TextBox"><Border Background="{TemplateBinding Background}" CornerRadius="7" Padding="{TemplateBinding Padding}"><ScrollViewer x:Name="PART_ContentHost"/></Border></ControlTemplate></Setter.Value></Setter></Style>
<Style x:Key="ModernSelect" TargetType="ComboBox"><Setter Property="Margin" Value="3"/><Setter Property="Foreground" Value="{DynamicResource Text}"/><Setter Property="Background" Value="{DynamicResource Surface}"/><Setter Property="MinHeight" Value="36"/><Setter Property="Template"><Setter.Value><ControlTemplate TargetType="ComboBox"><Grid><ToggleButton Focusable="False" IsChecked="{Binding IsDropDownOpen,Mode=TwoWay,RelativeSource={RelativeSource TemplatedParent}}"><ToggleButton.Template><ControlTemplate TargetType="ToggleButton"><Border Background="{DynamicResource Surface}" CornerRadius="7" Padding="12,8"><DockPanel><TextBlock DockPanel.Dock="Right" Text="v" Foreground="{DynamicResource Text}" Margin="12,0,0,0"/><ContentPresenter/></DockPanel></Border></ControlTemplate></ToggleButton.Template><ContentPresenter Content="{TemplateBinding SelectionBoxItem}" ContentTemplate="{TemplateBinding SelectionBoxItemTemplate}" TextElement.Foreground="{DynamicResource Text}"/></ToggleButton><Popup x:Name="PART_Popup" IsOpen="{TemplateBinding IsDropDownOpen}" Placement="Bottom" AllowsTransparency="True" Focusable="False"><Border Background="{DynamicResource Panel}" BorderBrush="{DynamicResource Surface}" BorderThickness="1" CornerRadius="7" MinWidth="{TemplateBinding ActualWidth}" MaxHeight="320"><ScrollViewer><ItemsPresenter/></ScrollViewer></Border></Popup></Grid></ControlTemplate></Setter.Value></Setter><Setter Property="ItemContainerStyle"><Setter.Value><Style TargetType="ComboBoxItem"><Setter Property="Foreground" Value="{DynamicResource Text}"/><Setter Property="Padding" Value="12,8"/><Setter Property="Template"><Setter.Value><ControlTemplate TargetType="ComboBoxItem"><Border x:Name="Item" Background="Transparent" Padding="{TemplateBinding Padding}" CornerRadius="5"><ContentPresenter/></Border><ControlTemplate.Triggers><Trigger Property="IsHighlighted" Value="True"><Setter TargetName="Item" Property="Background" Value="{DynamicResource Surface}"/></Trigger><Trigger Property="IsSelected" Value="True"><Setter TargetName="Item" Property="Background" Value="{DynamicResource Surface}"/></Trigger></ControlTemplate.Triggers></ControlTemplate></Setter.Value></Setter></Style></Setter.Value></Setter></Style>
<Style TargetType="ContextMenu"><Setter Property="Background" Value="{DynamicResource Panel}"/><Setter Property="Foreground" Value="{DynamicResource Text}"/><Setter Property="BorderBrush" Value="{DynamicResource Surface}"/><Setter Property="Padding" Value="6"/><Setter Property="Template"><Setter.Value><ControlTemplate TargetType="ContextMenu"><Border Background="{TemplateBinding Background}" BorderBrush="{TemplateBinding BorderBrush}" BorderThickness="1" CornerRadius="9" Padding="{TemplateBinding Padding}"><ScrollViewer MaxHeight="360"><ItemsPresenter/></ScrollViewer></Border></ControlTemplate></Setter.Value></Setter></Style><Style TargetType="MenuItem"><Setter Property="Foreground" Value="{DynamicResource Text}"/><Setter Property="Background" Value="{DynamicResource Panel}"/><Setter Property="Padding" Value="10,7"/></Style><Style TargetType="ComboBox"><Setter Property="Margin" Value="3"/><Setter Property="MinWidth" Value="74"/></Style>
<Style x:Key="SliderFill" TargetType="RepeatButton"><Setter Property="Focusable" Value="False"/><Setter Property="Template"><Setter.Value><ControlTemplate TargetType="RepeatButton"><Border Background="{TemplateBinding Background}" Height="6" CornerRadius="3" VerticalAlignment="Center"/></ControlTemplate></Setter.Value></Setter></Style>
<Style TargetType="Slider"><Setter Property="Height" Value="22"/><Setter Property="Margin" Value="6,0"/><Setter Property="IsMoveToPointEnabled" Value="True"/><Setter Property="Template"><Setter.Value><ControlTemplate TargetType="Slider"><Grid Background="Transparent"><Track x:Name="PART_Track" VerticalAlignment="Center"><Track.DecreaseRepeatButton><RepeatButton Style="{StaticResource SliderFill}" Background="{DynamicResource Accent}" Command="Slider.DecreaseLarge"/></Track.DecreaseRepeatButton><Track.IncreaseRepeatButton><RepeatButton Style="{StaticResource SliderFill}" Background="{DynamicResource Surface}" Command="Slider.IncreaseLarge"/></Track.IncreaseRepeatButton><Track.Thumb><Thumb Width="18" Height="18" Cursor="Hand"><Thumb.Template><ControlTemplate TargetType="Thumb"><Ellipse x:Name="Knob" Fill="{DynamicResource Accent}" Stroke="{DynamicResource Panel}" StrokeThickness="2"/><ControlTemplate.Triggers><Trigger Property="IsMouseOver" Value="True"><Setter TargetName="Knob" Property="Opacity" Value=".8"/></Trigger><Trigger Property="IsDragging" Value="True"><Setter TargetName="Knob" Property="StrokeThickness" Value="3"/></Trigger></ControlTemplate.Triggers></ControlTemplate></Thumb.Template></Thumb></Track.Thumb></Track></Grid></ControlTemplate></Setter.Value></Setter></Style>
<Style x:Key="MixerSlider" TargetType="Slider"><Setter Property="Height" Value="28"/><Setter Property="Margin" Value="6,0"/><Setter Property="IsMoveToPointEnabled" Value="True"/><Setter Property="Template"><Setter.Value><ControlTemplate TargetType="Slider"><Grid Background="Transparent"><Track x:Name="PART_Track" VerticalAlignment="Center"><Track.DecreaseRepeatButton><RepeatButton Style="{StaticResource SliderFill}" Background="{DynamicResource Accent}" Command="Slider.DecreaseLarge"/></Track.DecreaseRepeatButton><Track.IncreaseRepeatButton><RepeatButton Style="{StaticResource SliderFill}" Background="{DynamicResource Surface}" Command="Slider.IncreaseLarge"/></Track.IncreaseRepeatButton><Track.Thumb><Thumb Width="14" Height="22" Cursor="SizeWE"><Thumb.Template><ControlTemplate TargetType="Thumb"><Border x:Name="Knob" Background="{DynamicResource Accent}" CornerRadius="5"><Border Width="2" Height="10" Background="{DynamicResource Ink}" CornerRadius="1"/></Border><ControlTemplate.Triggers><Trigger Property="IsMouseOver" Value="True"><Setter TargetName="Knob" Property="Opacity" Value=".8"/></Trigger><Trigger Property="IsDragging" Value="True"><Setter TargetName="Knob" Property="Opacity" Value=".65"/></Trigger></ControlTemplate.Triggers></ControlTemplate></Thumb.Template></Thumb></Track.Thumb></Track></Grid></ControlTemplate></Setter.Value></Setter></Style>
</Window.Resources>
<DockPanel x:Name="RootLayout" Margin="20"><DockPanel x:Name="TopBar" DockPanel.Dock="Top" Margin="0,0,0,16"><StackPanel Orientation="Horizontal" DockPanel.Dock="Right"><Ellipse x:Name="Dot" Width="8" Height="8" Fill="Gray" Margin="8"/><TextBlock x:Name="Status" VerticalAlignment="Center" Text="Replay off" Margin="0,0,12,0"/><Button x:Name="Toggle" Content="Start replay"/><Button x:Name="ManualRecord" Content="Record"/><Button x:Name="Diagnostics" Content="Diagnostics"/><Button x:Name="SettingsButton" Content="Settings"/><Button x:Name="QuitButton" Content="Quit GoopClip" ToolTip="Stop replay, finish pending work and exit GoopClip"/></StackPanel><TextBlock FontSize="27" FontWeight="SemiBold" Text="GoopClip"/></DockPanel>
<Grid><Grid x:Name="Workspace"><Grid.ColumnDefinitions><ColumnDefinition x:Name="LibraryColumn" Width="245"/><ColumnDefinition Width="*"/><ColumnDefinition Width="Auto"/></Grid.ColumnDefinitions>
<Border x:Name="LibraryPane" Background="{DynamicResource Panel}" CornerRadius="12" Padding="12"><DockPanel><TextBlock DockPanel.Dock="Top" FontSize="18" FontWeight="SemiBold" Text="Clip library" Margin="3,0,0,12"/>
<StackPanel DockPanel.Dock="Top" Margin="0,0,0,8"><TextBlock Text="Search" Margin="5,0,0,2" FontSize="12" Opacity=".78"/><TextBox x:Name="ClipSearch" ToolTip="Search clip titles and games" Padding="10,5" MinHeight="30" VerticalContentAlignment="Center"/><Button x:Name="FavoritesFilter" Content="&#9734; Show favorites" ToolTip="Toggle favorite clips"/><Button x:Name="GameFilter" Content="All games  v" ToolTip="Filter by game"/><Button x:Name="FindDuplicates" Content="Find duplicates"/><ComboBox x:Name="LibrarySort" Style="{StaticResource ModernSelect}" Margin="3"/><ComboBox x:Name="TagFilter" Style="{StaticResource ModernSelect}" Margin="3"/><WrapPanel><Button x:Name="DeleteSelected" Content="Delete selected" IsEnabled="False"/><Button x:Name="DragSelected" Content="Drag files" IsEnabled="False" ToolTip="Drag selected original MP4 files into another app"/></WrapPanel><TextBlock x:Name="SelectionCount" Text="Shift: range | Ctrl: add clips" FontSize="11" Opacity=".75" Margin="5,2"/><TextBlock x:Name="SortHint" Text="Newest first - grouped by date" Opacity=".68" FontSize="11" Margin="5,4,0,0"/></StackPanel>
<ListBox x:Name="Library" Background="Transparent" BorderThickness="0" Foreground="{DynamicResource Text}" ScrollViewer.HorizontalScrollBarVisibility="Disabled" HorizontalContentAlignment="Stretch" SelectionMode="Extended">
<ListBox.ContextMenu><ContextMenu><MenuItem Header="Open file location"/><MenuItem Header="Delete selected clips"/><MenuItem Header="Rename clip title"/><MenuItem Header="Toggle favorite"/></ContextMenu></ListBox.ContextMenu>
<ListBox.GroupStyle><GroupStyle><GroupStyle.HeaderTemplate><DataTemplate><TextBlock Text="{Binding Name}" Foreground="{DynamicResource Text}" Opacity=".7" Margin="3,12,0,5"/></DataTemplate></GroupStyle.HeaderTemplate></GroupStyle></ListBox.GroupStyle>
<ListBox.ItemContainerStyle><Style TargetType="ListBoxItem"><Setter Property="Template"><Setter.Value><ControlTemplate TargetType="ListBoxItem"><Border x:Name="Row" CornerRadius="7" Background="Transparent" BorderBrush="Transparent" BorderThickness="3,0,0,0" Padding="6,8"><ContentPresenter/></Border><ControlTemplate.Triggers><Trigger Property="IsSelected" Value="True"><Setter TargetName="Row" Property="BorderBrush" Value="{DynamicResource Accent}"/><Setter TargetName="Row" Property="Background" Value="{DynamicResource Surface}"/></Trigger></ControlTemplate.Triggers></ControlTemplate></Setter.Value></Setter></Style></ListBox.ItemContainerStyle>
<ListBox.ItemTemplate><DataTemplate><DockPanel><Border Width="80" Height="50" Background="#131716" CornerRadius="4" Margin="0,0,9,0"><Image Source="{Binding Thumb}" Stretch="UniformToFill"/></Border><StackPanel><TextBlock Text="{Binding Title}" Foreground="{DynamicResource Text}" FontWeight="SemiBold" TextTrimming="CharacterEllipsis"/><TextBlock Text="{Binding Subtitle}" Foreground="{DynamicResource Text}" Opacity=".82" FontSize="11" TextTrimming="CharacterEllipsis"><TextBlock.Style><Style TargetType="TextBlock"><Style.Triggers><DataTrigger Binding="{Binding Subtitle}" Value=""><Setter Property="Visibility" Value="Collapsed"/></DataTrigger></Style.Triggers></Style></TextBlock.Style></TextBlock><TextBlock Text="{Binding Detail}" Foreground="{DynamicResource Text}" Opacity=".72" FontSize="11"/></StackPanel></DockPanel></DataTemplate></ListBox.ItemTemplate></ListBox></DockPanel></Border>
<DockPanel x:Name="EditorPane" Grid.Column="1" Margin="16,0,0,0"><DockPanel x:Name="ClipHeading" DockPanel.Dock="Top" Margin="0,0,0,10"><Button x:Name="EditTags" DockPanel.Dock="Right" Content="Tags" IsEnabled="False"/><Button x:Name="RenameClip" DockPanel.Dock="Right" Content="Rename" IsEnabled="False" ToolTip="Rename selected clip"/><Button x:Name="BookmarkList" DockPanel.Dock="Right" Content="Bookmarks" IsEnabled="False"/><Button x:Name="FavoriteClip" DockPanel.Dock="Right" Content="&#9734; Favorite" IsEnabled="False" ToolTip="Add or remove selected clip from favorites"/><StackPanel><TextBlock x:Name="ClipTitle" Text="Select a clip" FontSize="21" FontWeight="SemiBold" TextTrimming="CharacterEllipsis"/><TextBlock x:Name="ClipGame" FontSize="13" Opacity=".75" TextTrimming="CharacterEllipsis"/></StackPanel></DockPanel>
<StackPanel DockPanel.Dock="Bottom" Margin="0,10,0,0"><StackPanel Orientation="Horizontal" HorizontalAlignment="Center"><Button x:Name="PrevFrame" Content="&#x23EE;" ToolTip="Previous frame"/><Button x:Name="Play" Content="Play / Pause"/><Button x:Name="NextFrame" Content="&#x23ED;" ToolTip="Next frame"/><ComboBox x:Name="PlaybackSpeed" Width="78" Style="{StaticResource ModernSelect}" Margin="3"/></StackPanel><WrapPanel x:Name="EditorTools" HorizontalAlignment="Center"><Button x:Name="ZoomOut" Content="-" ToolTip="Zoom out"/><Button x:Name="ZoomReset" Content="1x" ToolTip="Reset zoom"/><Button x:Name="ZoomIn" Content="+" ToolTip="Zoom in"/><Button x:Name="AddBookmark" Content="Add bookmark" ToolTip="Mark current time"/><Button x:Name="SetThumbnail" Content="Set thumbnail"/></WrapPanel><ScrollViewer x:Name="TimelineScroll" HorizontalScrollBarVisibility="Auto" VerticalScrollBarVisibility="Disabled" HorizontalContentAlignment="Stretch" Margin="10,4"><Grid x:Name="TimelineHost" MinHeight="34"><StackPanel><UniformGrid x:Name="Filmstrip" Rows="1" Height="38" Margin="7,0" Visibility="Collapsed"/>
<ScrollViewer x:Name="WaveScroll" MaxHeight="240" VerticalScrollBarVisibility="Disabled" HorizontalScrollBarVisibility="Disabled" HorizontalContentAlignment="Stretch"><StackPanel x:Name="Waveforms" Margin="7,0,7,0"/></ScrollViewer></StackPanel>
<Canvas x:Name="Timeline" Background="Transparent" ClipToBounds="False" IsEnabled="False">
<Canvas x:Name="BookmarkMarks" IsHitTestVisible="False"/><Border x:Name="Rail" Height="4" Canvas.Top="0" CornerRadius="2" Background="{DynamicResource Surface}" IsHitTestVisible="False"/>
<Border x:Name="Selection" Canvas.Top="0" BorderThickness="1" BorderBrush="{DynamicResource Accent}" Background="#1855EFAE" IsHitTestVisible="False"/>
<Border x:Name="Cursor" Width="10" Canvas.Top="0" Background="Transparent" IsHitTestVisible="False"><Border Width="2" Background="{DynamicResource Text}" HorizontalAlignment="Center"/></Border>
<Border x:Name="InHandle" Width="14" Canvas.Top="0" Background="{DynamicResource Accent}" CornerRadius="3" Cursor="SizeWE" ToolTip="Trim start"><Border Width="2" Height="10" Background="{DynamicResource Ink}" CornerRadius="1"/></Border>
<Border x:Name="OutHandle" Width="14" Canvas.Top="0" Background="{DynamicResource Accent}" CornerRadius="3" Cursor="SizeWE" ToolTip="Trim end"><Border Width="2" Height="10" Background="{DynamicResource Ink}" CornerRadius="1"/></Border>
</Canvas></Grid></ScrollViewer><DockPanel Margin="8,2"><StackPanel x:Name="TrimHistoryTools" DockPanel.Dock="Right" Orientation="Horizontal"><TextBlock Text="Trim history" FontSize="11" Opacity=".75" VerticalAlignment="Center" Margin="0,0,5,0"/><Button x:Name="UndoTrim" IsEnabled="False" Padding="5" Margin="2,0" Width="28" Height="26" ToolTip="Undo last trim adjustment (Ctrl+Z)" AutomationProperties.Name="Undo trim" Content="&#x21B6;"/><Button x:Name="RedoTrim" IsEnabled="False" Padding="5" Margin="2,0" Width="28" Height="26" ToolTip="Redo last trim adjustment (Ctrl+Y)" AutomationProperties.Name="Redo trim" Content="&#x21B7;"/></StackPanel><TextBlock x:Name="Range" FontSize="11" VerticalAlignment="Center"/></DockPanel><Expander x:Name="Mixer" Header="Audio mixer" Margin="8,2" Foreground="{DynamicResource Text}" IsExpanded="False" Visibility="Collapsed"><Border Background="{DynamicResource Panel}" CornerRadius="6" Padding="6" Margin="0,2,0,0"><StackPanel><StackPanel x:Name="MixerRows"/><TextBlock x:Name="MixStatus" Text="Preparing live audio..." FontSize="11" Opacity=".7" Margin="0,4"/></StackPanel></Border></Expander><WrapPanel x:Name="EditActions" HorizontalAlignment="Right"><Button x:Name="Trim" Content="Save trimmed copy"/><Button x:Name="Share" Content="Share" Background="{DynamicResource Accent}" Foreground="{DynamicResource Ink}"/></WrapPanel><TextBlock x:Name="JobStatus" TextWrapping="Wrap" Margin="5"/></StackPanel>
<Border Background="#0C0F0E" CornerRadius="12" Padding="3"><Grid><MediaElement x:Name="Player" LoadedBehavior="Manual" UnloadedBehavior="Stop" Stretch="Uniform"/><Image x:Name="FramePreview" Stretch="Uniform" Visibility="Collapsed" IsHitTestVisible="False"/><Grid x:Name="AudioPlayers" Width="1" Height="1" HorizontalAlignment="Left" VerticalAlignment="Top" Opacity="0" IsHitTestVisible="False"/><Button x:Name="FullScreen" HorizontalAlignment="Right" VerticalAlignment="Bottom" Margin="0,0,10,10" Width="38" Height="34" Padding="7" Background="#E0202925" Foreground="White" ToolTip="Fullscreen (F11)"><Path x:Name="FullScreenGlyph" Data="M 1,7 L 1,1 7,1 M 13,1 L 19,1 19,7 M 19,13 L 19,19 13,19 M 7,19 L 1,19 1,13" Stroke="White" StrokeThickness="2" StrokeStartLineCap="Square" StrokeEndLineCap="Square" Width="20" Height="20" Stretch="Uniform" IsHitTestVisible="False"/></Button></Grid></Border></DockPanel>
<Border x:Name="Drawer" Grid.Column="2" Visibility="Collapsed" Width="218" Padding="14" Margin="12,0,0,0" CornerRadius="12" Background="{DynamicResource Panel}"><StackPanel><DockPanel><Button x:Name="CloseShare" Content="Close" DockPanel.Dock="Right"/><TextBlock Text="Share" FontSize="20" VerticalAlignment="Center"/></DockPanel><TextBlock Text="Export preset" Margin="3,14,0,3"/><Button x:Name="DiscordPreset" Content="&#x1F4AC; Discord"/><Button x:Name="YoutubePreset" Content="&#x25B6; YouTube"/><Button x:Name="OriginalPreset" Content="&#x1F4C4; Original quality"/><TextBlock x:Name="PresetHint" Text="Custom compression" TextWrapping="Wrap" FontSize="11" Margin="3,4"/><TextBlock Text="Target size (MB)" Margin="3,18,0,3"/><TextBox x:Name="Limit"/><Expander Header="More options" Foreground="{DynamicResource Text}" Margin="2,12"><StackPanel><TextBlock Text="Output height"/><ComboBox x:Name="ExportHeight" Style="{StaticResource ModernSelect}"/><TextBlock Text="Frames per second"/><ComboBox x:Name="ExportFps" Style="{StaticResource ModernSelect}"/><TextBlock Text="Video codec (HEVC / AV1 experimental)"/><ComboBox x:Name="ExportCodec" Style="{StaticResource ModernSelect}"/></StackPanel></Expander><Button x:Name="Export" Content="Export with these settings"/><TextBlock x:Name="ExportStatus" Text="Ready to export" TextWrapping="Wrap" FontSize="12" Margin="3,8,3,4"/><ProgressBar x:Name="ExportProgress" Height="8" Margin="3,0,3,6" Maximum="100" Foreground="{DynamicResource Accent}" Background="{DynamicResource Surface}"/><Border x:Name="Drag" Visibility="Collapsed" Background="{DynamicResource Surface}" CornerRadius="8" Padding="8" Margin="3,12,3,3" Cursor="Hand" ToolTip="Drag this exported video into Discord"><StackPanel><Image x:Name="ExportPreview" Height="110" Stretch="Uniform"/><TextBlock x:Name="DragLabel" Text="Drag video to Discord" TextWrapping="Wrap" HorizontalAlignment="Center" Margin="0,5,0,0"/></StackPanel></Border></StackPanel></Border></Grid>
<Border x:Name="SettingsPane" Visibility="Collapsed" Padding="12" CornerRadius="12"><ScrollViewer VerticalScrollBarVisibility="Auto"><StackPanel x:Name="Fields" MaxWidth="920"><TextBlock Text="Settings" FontSize="30" FontWeight="SemiBold" Margin="6,0,0,4"/><TextBlock Text="Make GoopClip work the way you play." Opacity=".72" Margin="6,0,0,20"/></StackPanel></ScrollViewer></Border></Grid></DockPanel></Window>
'@
# The WPF window belongs to PowerShell, so give its process a GoopClip identity
# before creating any native windows and set both HWND icon sizes.
Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
public static class GoopTaskbar {
 [DllImport("shell32.dll", CharSet=CharSet.Unicode)] static extern int SetCurrentProcessExplicitAppUserModelID(string appId);
 [DllImport("user32.dll", CharSet=CharSet.Unicode)] static extern IntPtr LoadImage(IntPtr h,string name,uint type,int x,int y,uint flags);
 [DllImport("user32.dll")] static extern IntPtr SendMessage(IntPtr h,uint msg,IntPtr w,IntPtr l);
 [DllImport("user32.dll")] static extern bool DestroyIcon(IntPtr h);
 static IntPtr small, large;
 public static void SetIdentity(){SetCurrentProcessExplicitAppUserModelID("GoopClip.Desktop.Preview");}
 public static void SetIcons(IntPtr hwnd,string path){
  small=LoadImage(IntPtr.Zero,path,1,16,16,0x10);
  large=LoadImage(IntPtr.Zero,path,1,32,32,0x10);
  if(small!=IntPtr.Zero)SendMessage(hwnd,0x80,IntPtr.Zero,small);
  if(large!=IntPtr.Zero)SendMessage(hwnd,0x80,new IntPtr(1),large);
 }
 public static void Release(){if(small!=IntPtr.Zero)DestroyIcon(small);if(large!=IntPtr.Zero)DestroyIcon(large);}
}
'@
[GoopTaskbar]::SetIdentity()
$w=[Windows.Markup.XamlReader]::Load((New-Object Xml.XmlNodeReader $xml))
$iconFile=Join-Path $root 'GoopClip.ico'
if(!(Test-Path -LiteralPath $iconFile)){$iconFile=Join-Path $root 'packaging\GoopClip.ico'}
if(Test-Path -LiteralPath $iconFile){try{$w.Icon=[Windows.Media.Imaging.BitmapFrame]::Create([uri]$iconFile)}catch{};$w.Add_SourceInitialized({try{[GoopTaskbar]::SetIcons(([Windows.Interop.WindowInteropHelper]::new($w)).Handle,$iconFile)}catch{}})}
foreach($n in 'RootLayout TopBar LibraryPane EditorPane ClipHeading TimelineHost TimelineScroll Filmstrip BookmarkMarks EditorTools ZoomOut ZoomReset ZoomIn TrimHistoryTools UndoTrim RedoTrim AddBookmark BookmarkList SetThumbnail WaveScroll FullScreen FullScreenGlyph EditActions Toggle ManualRecord Status Dot Workspace SettingsPane SettingsButton Diagnostics QuitButton Drawer CloseShare Share ClipTitle ClipGame FavoriteClip RenameClip GameFilter FindDuplicates LibrarySort TagFilter SortHint EditTags Library ClipSearch FavoritesFilter DeleteSelected DragSelected SelectionCount Timeline Rail Selection Cursor InHandle OutHandle Play PrevFrame NextFrame PlaybackSpeed Trim Range Waveforms Mixer MixerRows MixStatus DiscordPreset YoutubePreset OriginalPreset PresetHint Limit ExportHeight ExportFps ExportCodec Export ExportStatus ExportProgress Drag ExportPreview DragLabel JobStatus Player FramePreview AudioPlayers Fields'.Split()){Set-Variable -Name $n -Value $w.FindName($n)}
# Shared app-themed modal windows. OS file/folder pickers retain their native appearance.
function themeDialog($dialog){
 $dialog.Background=$w.Resources['Panel'];$dialog.Foreground=$w.Resources['Text'];$dialog.FontFamily=$w.FontFamily;$dialog.FontSize=$w.FontSize
 $dialog.ShowInTaskbar=$false
 foreach($key in $w.Resources.Keys){$dialog.Resources[$key]=$w.Resources[$key]}
}
function newThemedDialog([string]$title,[double]$width=460){
 $dialog=New-Object Windows.Window
 if($w.IsVisible){$dialog.Owner=$w;$dialog.WindowStartupLocation='CenterOwner'}else{$dialog.WindowStartupLocation='CenterScreen'}
 $dialog.Title=$title;$dialog.SizeToContent='Height';$dialog.Width=$width;$dialog.MaxHeight=([Windows.SystemParameters]::WorkArea).Height;$dialog.ResizeMode='NoResize'
 themeDialog $dialog
 $scroll=New-Object Windows.Controls.ScrollViewer;$scroll.VerticalScrollBarVisibility='Auto';$dialog.Content=$scroll
 $panel=New-Object Windows.Controls.StackPanel;$panel.Margin='22';$scroll.Content=$panel
 $heading=New-Object Windows.Controls.TextBlock;$heading.Text=$title;$heading.FontSize=21;$heading.FontWeight='SemiBold';$heading.TextWrapping='Wrap';$heading.Margin='0,0,0,12';[void]$panel.Children.Add($heading)
 return [pscustomobject]@{Window=$dialog;Panel=$panel}
}
function dialogLabel($panel,[string]$message){
 $label=New-Object Windows.Controls.TextBlock;$label.Text=$message;$label.TextWrapping='Wrap';$label.Margin='3,5,3,6';[void]$panel.Children.Add($label)
}
function dialogActions($modal,[string]$accept='Save',[switch]$Confirm){
 $row=New-Object Windows.Controls.StackPanel;$row.Orientation='Horizontal';$row.HorizontalAlignment='Right';$row.Margin='0,12,0,0'
 $cancel=New-Object Windows.Controls.Button;$cancel.Content='Cancel';$cancel.IsCancel=$true;$cancel.MinWidth=90
 $ok=New-Object Windows.Controls.Button;$ok.Content=$accept;$ok.MinWidth=90;$ok.Background=$w.Resources['Accent'];$ok.Foreground=$w.Resources['Ink'];$ok.IsDefault=(!$Confirm)
 [void]$row.Children.Add($cancel);[void]$row.Children.Add($ok);[void]$modal.Panel.Children.Add($row)
 return $ok
}
function showTextPrompt([string]$message,[string]$title,[string]$initial=''){
 $modal=newThemedDialog $title;dialogLabel $modal.Panel $message
 $inputBox=New-Object Windows.Controls.TextBox;$inputBox.Text=$initial;$inputBox.Margin='3,8';$inputBox.MinHeight=36;[void]$modal.Panel.Children.Add($inputBox)
 $dialog=$modal.Window;$ok=dialogActions $modal
 $ok.Add_Click({$dialog.DialogResult=$true}.GetNewClosure())
 $dialog.Add_ContentRendered({[void]$inputBox.Focus();$inputBox.SelectAll()}.GetNewClosure())
 if($dialog.ShowDialog() -eq $true){return [string]$inputBox.Text}
 return ''
}
function showAppMessage([string]$message,[string]$title='GoopClip',[switch]$Confirm){
 $modal=newThemedDialog $title 500;dialogLabel $modal.Panel $message;$dialog=$modal.Window
 if($Confirm){$ok=dialogActions $modal 'Confirm' -Confirm}
 else{$ok=New-Object Windows.Controls.Button;$ok.Content='OK';$ok.IsDefault=$true;$ok.IsCancel=$true;$ok.HorizontalAlignment='Right';$ok.MinWidth=90;[void]$modal.Panel.Children.Add($ok)}
 $ok.Add_Click({$dialog.DialogResult=$true}.GetNewClosure())
 if($dialog.ShowDialog() -eq $true){return 'Yes'}
 return 'No'
}
function options($c,$values,$value){foreach($v in $values){[void]$c.Items.Add([string]$v)};$c.SelectedItem=[string]$value}
$devices=@(& $engine desktop-devices 2>$null)
if($SmokeTest -and $LASTEXITCODE -ne 0){throw 'The bundled GoopClip engine failed the audio-device initialization check.'}
$micNames=@('','default')+@($devices|Where-Object {$_ -like 'mic|*'}|ForEach-Object {$_.Substring(4)})
$outNames=@('')+@($devices|Where-Object {$_ -like 'out|*'}|ForEach-Object {$_.Substring(4)})
$rates=[ordered]@{'Compact (10 Mbps)'=10;'Balanced (25 Mbps)'=25;'High (40 Mbps)'=40;'Ultra (60 Mbps)'=60}
$rateLabel=$rates.Keys|Where-Object {$rates[$_] -eq $prefs.Mbps}|Select-Object -First 1
if(!$rateLabel){$rateLabel="Custom ($($prefs.Mbps) Mbps)";$rates[$rateLabel]=[int]$prefs.Mbps}
$durations=[ordered]@{'30 sec'=30;'1 min'=60;'2 min'=120;'3 min'=180;'4 min'=240;'5 min'=300;'10 min'=600;'15 min'=900;'20 min'=1200}
$durationLabel=$durations.Keys|Where-Object {$durations[$_] -eq $prefs.Seconds}|Select-Object -First 1
if(!$durationLabel){$durationLabel='Custom'}
$customSound=Join-Path $state 'custom-notification.wav'
$customSoundCatalog=Join-Path $state 'custom-notifications.json'
$script:customSounds=@{}
if(Test-Path -LiteralPath $customSoundCatalog){
 try{$data=Get-Content -LiteralPath $customSoundCatalog -Raw|ConvertFrom-Json;foreach($entry in $data.PSObject.Properties){
  if($entry.Name -like 'Custom: *' -and [string]$entry.Value -match '^(?:custom-notification|notification-[a-f0-9]{32})\.wav$' -and (Test-Path -LiteralPath (Join-Path $state ([string]$entry.Value)) -PathType Leaf)){$script:customSounds[$entry.Name]=[string]$entry.Value}
 }}catch{Write-Warning 'Custom sound catalog could not be read.'}
}
if((Test-Path -LiteralPath $customSound -PathType Leaf) -and 'custom-notification.wav' -notin $script:customSounds.Values){$script:customSounds['Custom: Imported sound']='custom-notification.wav'}
if($prefs.SoundChoice -eq 'Custom sound'){$prefs.SoundChoice=if($script:customSounds.Count){@($script:customSounds.Keys|Sort-Object)[0]}else{'Soft chime'}}
if($prefs.SoundChoice -like 'Custom: *' -and !$script:customSounds.ContainsKey($prefs.SoundChoice)){$prefs.SoundChoice='Soft chime'}
function saveCustomSoundCatalog {
 $tmp=$customSoundCatalog+'.tmp'
 $script:customSounds|ConvertTo-Json -Depth 3|Set-Content -LiteralPath $tmp -Encoding UTF8
 Move-Item -LiteralPath $tmp -Destination $customSoundCatalog -Force
}
$choices=@{CaptureMode=@('Monitor','Game window (experimental)');ReplayRecovery=@('On','Off');BannerPosition=@('Top left','Top center','Top right','Bottom left','Bottom center','Bottom right');Cleanup=@('Off','On');ProfileMode=@('Default','Match running game');UpdateChecks=@('Off','On');MicNoise=@('Off','Balanced','Strong');Startup=@('Off','On');ReplayAuto=@('Manual','On launch','When listed game runs');Encoder=@('h264_nvenc','h264_amf','h264_qsv','libx264');Mbps=@($rates.Keys);Mic=$micNames;Playback=$outNames;SaveBanner=@('On','Off');BannerStyle=@('Rounded card','Compact','Accent strip','Minimal');BannerPreset=@('Goop Clipped','Gooped','Glipped','Clip Saved','Custom');RecordNotify=@('On','Off');SaveSound=@('On','Off');AudioMode=@('System audio','Exclude one app','Separate one app','Selected apps only','Auto separate active apps');SoundChoice=@('Soft chime','Double tap','Bright ping','Low tone','Camera shutter','Retro beep','Success chord','Glass bell','Coin pickup','Arcade level up','Woodblock','Soft pop','Bubble','Laser blip','Gentle bell','Deep bass','Windows chime','Interface confirmation','Interface success','Interface click','Interface bong','Interface glass','Interface pluck','Interface toggle','Interface select','Interface tick','Interface glitch')+@($script:customSounds.Keys|Sort-Object);ReviewAfterGame=@('On','Off');Theme=@('Forest','Midnight','Light','Obsidian','Ocean','Amethyst','Rose','Ember','Arctic','Slate','Cyberpunk','Crimson','Royal','Copper','Moss','Lavender','Sandstone','Glacier','Graphite','Neon Mint');Height=@('native','360','720','1080','1440','2160');Fps=@('30','60','120');Seconds=@($durations.Keys)+@('Custom')}
$fieldsMap=@{}
$cards=@{}
# Hover help is available on labels and controls, even when replay locks settings.
function hoverHelp($control,[string]$description){
 if(!$control -or !$description){return}
 $tipText=New-Object Windows.Controls.TextBlock
 $tipText.Text=$description;$tipText.TextWrapping='Wrap';$tipText.MaxWidth=350
 $control.ToolTip=$tipText
 [Windows.Controls.ToolTipService]::SetInitialShowDelay($control,500)
 [Windows.Controls.ToolTipService]::SetShowDuration($control,15000)
 [Windows.Controls.ToolTipService]::SetShowOnDisabled($control,$true)
}
$settingHelp=@{
 'ProfileMode'='Default uses normal capture settings. Match running game selects a saved profile when replay starts; it never restarts an active buffer.'
 'Cleanup'='Optional cleanup moves old, non-favorited GoopClip clips to the Recycle Bin when replay and other work are stopped. Off by default.'
 'CleanupDays'='Minimum age in days before automatic cleanup can recycle an eligible clip. Favorites and selected clips are protected.'
 'Seconds'='How far back the primary clipping shortcut saves. Custom accepts 15 to 1200 seconds; optional shortcuts can use their own durations.'
 'Height'='Video resolution. Native preserves the selected monitor''s resolution; lower values reduce file size and encoding load.'
 'Fps'='Frames per second in saved clips. 60 is a good balance; 120 is smoother but requires more encoding and storage.'
 'Mbps'='Target video bitrate in megabits per second. Higher quality uses more disk space; actual size can vary.'
 'Encoder'='Hardware encoder used for recording. NVENC is for NVIDIA, AMF for AMD, QSV for Intel, and libx264 uses the CPU. Non-NVIDIA options are experimental.'
 'Monitor'='Which monitor to capture. Index 0 is normally the primary monitor; other indexes select other displays.'
 'AudioMode'='System audio captures the normal output mix. Exclude removes one app; Separate isolates one app; Selected records only listed apps; Auto separates up to four active apps.'
 'AudioExclude'='Name of the running application to omit from system audio (for example, Spotify). Excluded sound cannot be restored later.'
 'AudioTracks'='Application names to record on independent tracks, separated by commas. Include your game if using Selected apps only. Use Find running audio apps to choose.'
 'MicMix'='Initial playback and export volume for separate microphone stems (0-100). Does not modify source clips.'
 'GameMix'='Initial playback and export volume for separate game/system stems (0-100). Combined audio is unchanged.'
 'DiscordMix'='Initial playback and export volume for separately captured Discord audio (0-100).'
 'Mic'='Microphone input device. Default follows the Windows default recording device.'
 'MicNoise'='Reduces background noise like keyboard clicks. Balanced is gentler; Strong may also suppress quieter speech. Off preserves the original microphone sound.'
 'Playback'='Output device whose system audio is captured. Leave blank or use the default if you want your normal Windows playback device.'
 'Hotkey'='Global shortcut that saves the most recent replay. Function keys F1-F11 can be used alone; letters and numbers require a modifier.'
 'ExtraHotkeys'='Additional optional clipping shortcuts with individual durations. They share the same replay buffer.'
 'PostRoll'='Seconds of footage captured after pressing a clip shortcut, in addition to the selected replay duration. Set to 0 for no extra footage.'
 'SaveBanner'='Show an on-screen confirmation when a replay clip is accepted.'
 'BannerStyle'='Visual layout of the clip confirmation banner. Use Test banner to preview it.'
 'BannerPreset'='Text shown in the clip confirmation. Choose Custom to enter your own message; the duration is appended automatically.'
 'BannerText'='Custom confirmation text, up to 120 characters. Select Custom in Clip notification text to use it.'
 'RecordHotkey'='Optional global shortcut to start and stop a continuous manual recording. It must differ from replay shortcuts.'
 'RecordNotify'='Show notifications when a manual recording starts or stops.'
 'SaveSound'='Play the selected notification sound when a clip is accepted.'
 'SoundChoice'='Select a clip notification sound. Test notification sound previews it without saving a clip.'
 'ReviewAfterGame'='Open the clip library for a game after that game exits, if GoopClip saved clips associated with it.'
 'Startup'='Launch GoopClip in the system tray when you sign into Windows. Automatic replay is controlled separately below.'
 'ReplayAuto'='Manual waits for you to start replay. On launch starts replay when GoopClip opens. When listed game runs starts replay when a configured game is detected.'
 'GameApps'='Comma-separated executable names used by the game-based automatic replay option, such as Wow.exe.'
 'Theme'='Change the application''s color palette without changing capture or export settings.'
 'Accent'='Override the theme''s accent color using a six-digit hexadecimal value such as #92D9AC. Leave blank to use the theme default.'
 'Folder'='Absolute folder where GoopClip saves clips and recordings. Retained recovery buffers are stored alongside it.'
 'StorageGB'='Maximum clip storage in gigabytes. Zero means unlimited. GoopClip stops accepting new saves when the limit is reached rather than deleting existing clips.'
 'UpdateChecks'='Check for a newer release on launch. Installation still requires your confirmation and replay must be stopped.'
 'UpdateFolder'='Absolute local or shared folder controlled by the GoopClip maintainer. It must contain the installer and matching SHA-256 file. Only use a trusted folder; a checksum is not proof of publisher identity.'
}
$sectionHelp=@{
 'Capture'='Configure the replay buffer, recording resolution, frame rate, quality, encoder and screen.'
 'Audio'='Choose which game, application and microphone audio GoopClip captures.'
 'Notifications and controls'='Set clipping shortcuts, confirmation banners and sounds, and manual recording controls.'
 'Automation'='Control when GoopClip launches and starts replay automatically.'
 'Appearance'='Customize the look of GoopClip.'
 'Storage'='Choose where clips are saved, manage storage limits and manually recover interrupted recordings.'
 'Updates'='Check for and install available versions from a trusted distribution location.'
}
$controlHelp=@{
 'Toggle'='Start or stop the rolling replay buffer. Stopping finishes pending saves.'
 'ManualRecord'='Start or stop a continuous recording. This is independent of replay clip duration.'
 'Diagnostics'='Collect hardware and live capture diagnostics to help troubleshoot recording problems.'
 'SettingsButton'='Open settings or return to the clip library.'
 'QuitButton'='Fully exit GoopClip and finish pending work. Closing the window with X only hides it to the tray.'
 'Timeline'='Click to seek; drag the trim handles to select a range. Scroll to zoom in or out.'
 'ZoomIn'='Zoom into the timeline for more precise editing.'
 'ZoomOut'='Zoom out to see more of the clip.'
 'ZoomReset'='Return the timeline to its original 1x zoom.'
 'AddBookmark'='Mark the current playback time so you can return to it later.'
 'BookmarkList'='View, rename or jump to saved bookmarks.'
 'SetThumbnail'='Use the current video frame as the clip''s thumbnail.'
 'Mixer'='Adjust the volume of individual recorded audio tracks.'
 'Trim'='Save the selected time range as a trimmed clip.'
 'Share'='Open export options for a smaller shareable video.'
 'Limit'='Target export file size in megabytes, useful for Discord upload limits.'
 'ExportHeight'='Output resolution of the exported copy.'
 'ExportFps'='Frame rate of the exported copy.'
 'Export'='Create a new compressed copy using the chosen export settings. The original clip is preserved.'
 'DeleteSelected'='Delete selected clips from the library.'
 'DragSelected'='Drag selected clips into another application.'
}
foreach($name in $controlHelp.Keys){hoverHelp ($w.FindName($name)) $controlHelp[$name]}
$sections=[ordered]@{
 'Capture'=@('CaptureMode|Capture source','ProfileMode|Game profile selection','Seconds|Replay duration','Height|Resolution','Fps|Frames per second','Mbps|Video quality','Encoder|Video encoder (non-NVIDIA experimental)','Monitor|Monitor index (primary = 0)')
 'Audio'=@('AudioMode|Audio capture mode','AudioExclude|Application to exclude','AudioTracks|Applications to separate','Mic|Microphone','MicNoise|Microphone noise suppression (Strong may affect quiet speech)','Playback|Playback device','MicMix|Default microphone mixer (%)','GameMix|Default game / system mixer (%)','DiscordMix|Default Discord mixer (%)')
 'Notifications and controls'=@('Hotkey|Primary clipping shortcut','ExtraHotkeys|Optional replay shortcuts','PostRoll|Post-clip recording (0-30 seconds)','SaveBanner|Clip saved banner','BannerStyle|Banner appearance','BannerPosition|Banner position','ScreenshotHotkey|Screenshot shortcut (optional)','BannerPreset|Clip notification text','BannerText|Custom banner text (120 characters)','RecordHotkey|Manual recording shortcut (optional)','RecordNotify|Manual recording notifications','SaveSound|Clip saved sound','SoundChoice|Notification tone','ReviewAfterGame|Review clips after game exits')
 'Automation'=@('ReplayRecovery|Restart replay after failure','Startup|Launch GoopClip with Windows','ReplayAuto|Automatic replay','GameApps|Game executable names (comma separated)')
 'Appearance'=@('Theme|Color theme','Accent|Custom accent (optional #RRGGBB)')
 'Storage'=@('Folder|Clip folder','StorageGB|Clip storage limit in GB (0 = unlimited)','Cleanup|Automatically recycle old clips','CleanupDays|Keep clips for at least (days)')
 'Updates'=@('UpdateChecks|Check for updates on launch','UpdateFolder|Trusted shared update folder (optional)')
}
foreach($section in $sections.Keys){
 $border=New-Object Windows.Controls.Border;$border.CornerRadius='12';$border.Padding='20';$border.Margin='0,0,0,14';$border.SetResourceReference([Windows.Controls.Border]::BackgroundProperty,'Panel')
 $card=New-Object Windows.Controls.StackPanel;$border.Child=$card;$cards[$section]=$card
 $heading=New-Object Windows.Controls.TextBlock;$heading.Text=$section;$heading.FontSize=20;$heading.FontWeight='SemiBold';$heading.Margin='0,0,0,12'
 hoverHelp $heading $sectionHelp[$section]
 [void]$card.Children.Add($heading);[void]$Fields.Children.Add($border)
 foreach($pair in $sections[$section]){
 $k,$label=$pair.Split('|');$row=New-Object Windows.Controls.DockPanel;$row.Margin='0,5';$lab=New-Object Windows.Controls.TextBlock;$lab.Text=$label;$lab.Width=290;$lab.TextWrapping='Wrap';$lab.VerticalAlignment='Center';[void]$row.Children.Add($lab)
 if($choices.ContainsKey($k)){$c=New-Object Windows.Controls.ComboBox;options $c $choices[$k] $prefs[$k];if($k -eq 'Mbps'){$c.SelectedItem=$rateLabel};if($k -in 'Mic','Playback'){$c.IsEditable=$true;$c.Text=$prefs[$k]}}else{$c=New-Object Windows.Controls.TextBox;$c.Text=$prefs[$k]}
 if($c -is [Windows.Controls.ComboBox] -and !$c.IsEditable){$c.Style=$w.Resources['ModernSelect']}
 if($k -eq 'Seconds'){$c.SelectedItem=$durationLabel}
 if($k -eq 'BannerText'){$c.MaxLength=120}
 if($k -eq 'ScreenshotHotkey'){
  $c.IsReadOnly=$true;$screenshotKeyButton=New-Object Windows.Controls.Button;$screenshotKeyButton.Content='Set keybind';[Windows.Controls.DockPanel]::SetDock($screenshotKeyButton,'Right');[void]$row.Children.Add($screenshotKeyButton)
  $screenshotClearButton=New-Object Windows.Controls.Button;$screenshotClearButton.Content='Clear';[Windows.Controls.DockPanel]::SetDock($screenshotClearButton,'Right');[void]$row.Children.Add($screenshotClearButton)
 }
 if($k -eq 'RecordHotkey'){
  $c.IsReadOnly=$true;$recordKeyButton=New-Object Windows.Controls.Button;$recordKeyButton.Content='Set keybind';[Windows.Controls.DockPanel]::SetDock($recordKeyButton,'Right');[void]$row.Children.Add($recordKeyButton)
  $recordClearButton=New-Object Windows.Controls.Button;$recordClearButton.Content='Clear';[Windows.Controls.DockPanel]::SetDock($recordClearButton,'Right');[void]$row.Children.Add($recordClearButton)
 }
 if($k -eq 'Hotkey'){
     $c.IsReadOnly=$true
     $change=New-Object Windows.Controls.Button
     $change.Content='Change keybind'
     [Windows.Controls.DockPanel]::SetDock($change,'Right')
     [void]$row.Children.Add($change)
 }
 if($k -in 'AudioExclude','AudioTracks'){$c.Text=($c.Text -replace '\.exe(?=\s*(,|$))','')}
 hoverHelp $lab $settingHelp[$k]
 [void]$row.Children.Add($c);[void]$card.Children.Add($row);$fieldsMap[$k]=$c
 }
}
$audioHelp=New-Object Windows.Controls.TextBlock;$audioHelp.TextWrapping='Wrap';$audioHelp.Margin='4,6,4,8';$audioHelp.Opacity=.8
[void]$cards['Audio'].Children.Add($audioHelp)
function audioModeChanged {
 $mode=[string]$fieldsMap.AudioMode.SelectedItem
 $fieldsMap.AudioExclude.Parent.Visibility=if($mode -eq 'Exclude one app'){'Visible'}else{'Collapsed'}
 $fieldsMap.AudioTracks.Parent.Visibility=if($mode -in 'Separate one app','Selected apps only'){'Visible'}else{'Collapsed'}
 $audioHelp.Text=switch($mode){
   'Exclude one app' {'Keep all system sound except the named app. It cannot be restored later.'}
   'Separate one app' {'Keep all other system sound and put one app on its own editable track. Recommended for music.'}
   'Auto separate active apps' {'Automatically follow up to four audio applications throughout replay. Paused apps can resume and new apps can join; audio before detection is silent.'}
   'Selected apps only' {'Record only the listed apps, each on a separate track. Add your game as well as Discord and music; unlisted audio is not recorded.'}
   default {'Record your normal system mix and microphone. No application selection needed.'}
 }
}
$fieldsMap.AudioMode.Add_SelectionChanged({audioModeChanged})
audioModeChanged
function getAudioSessions {
 $lines=@(& $engine desktop-audio-sessions 2>$null)
 foreach($line in $lines){
   if($line -match '^(\d+)\|([0-9.]+)$'){
     $id=[int]$Matches[1];$peak=$Matches[2]
     $proc=Get-Process -Id $id -ErrorAction SilentlyContinue
     if($proc){[pscustomobject]@{Id=$id;Name=($proc.ProcessName+'.exe');Peak=$peak}}
   }
 }
}
$scanAudio=New-Object Windows.Controls.Button;$scanAudio.Content='Find running audio apps';hoverHelp $scanAudio 'List applications with active Windows audio sessions and select one for separate capture or exclusion.'
$scanAudio.Add_Click({guard {
 $sessions=@(getAudioSessions|Sort-Object Name,Id -Unique)
 if(!$sessions.Count){throw 'No active audio sessions. Start playing audio and try again.'}
 $menu=New-Object Windows.Controls.ContextMenu;$menu.Background=$w.Resources['Panel']
 foreach($session in $sessions){
   $item=New-Object Windows.Controls.MenuItem;$item.Header="$(($session.Name -replace '\.exe$',''))  (PID $($session.Id), level $($session.Peak))";$item.Tag=($session.Name -replace '\.exe$','');$item.Foreground=$w.Resources['Text']
   $item.Add_Click({param($sender,$e)
     $mode=[string]$fieldsMap.AudioMode.SelectedItem
     if($mode -eq 'Exclude one app'){$fieldsMap.AudioExclude.Text=$sender.Tag}
     elseif($mode -eq 'Selected apps only'){$fieldsMap.AudioTracks.Text=(@($fieldsMap.AudioTracks.Text.Split(',')|ForEach-Object {$_.Trim()}|Where-Object {$_})+@($sender.Tag)|Sort-Object -Unique) -join ', '}
     else{if($mode -eq 'System audio'){$fieldsMap.AudioMode.SelectedItem='Separate one app'};$fieldsMap.AudioTracks.Text=$sender.Tag}
   })
   [void]$menu.Items.Add($item)
 }
 $scanAudio.ContextMenu=$menu;$menu.PlacementTarget=$scanAudio;$menu.Placement='Bottom';$menu.IsOpen=$true
}})
[void]$cards['Audio'].Children.Add($scanAudio)
$customDuration=New-Object Windows.Controls.TextBox
$customDuration.Text=$prefs.Seconds
$customRow=New-Object Windows.Controls.DockPanel
$customLabel=New-Object Windows.Controls.TextBlock;$customLabel.Text='Custom duration (15-1200 seconds)';$customLabel.Width=290
[void]$customRow.Children.Add($customLabel);[void]$customRow.Children.Add($customDuration);[void]$cards['Capture'].Children.Add($customRow)
function replaySeconds {
 if($fieldsMap.Seconds.SelectedItem -eq 'Custom'){$n=0;if(![int]::TryParse($customDuration.Text,[ref]$n) -or $n -lt 15 -or $n -gt 1200){throw 'Enter a custom replay duration from 15 to 1200 seconds.'};return $n}
 return [int]$durations[[string]$fieldsMap.Seconds.SelectedItem]
}
$bundledSounds=@{'Interface confirmation'='confirmation_001.wav';'Interface success'='confirmation_004.wav';'Interface click'='click_001.wav';'Interface bong'='bong_001.wav';'Interface glass'='glass_001.wav';'Interface pluck'='pluck_001.wav';'Interface toggle'='toggle_001.wav';'Interface select'='select_003.wav';'Interface tick'='tick_001.wav';'Interface glitch'='glitch_001.wav';'Camera shutter'='camera-shutter.wav'}
$importSound=New-Object Windows.Controls.Button;$importSound.Content='Import and trim notification sound (WAV / MP3)'
$renameSound=New-Object Windows.Controls.Button;$renameSound.Content='Rename selected custom sound'
function refreshSoundChoices([string]$selected){
 $builtins=@($choices.SoundChoice|Where-Object {$_ -notlike 'Custom: *'})
 $choices.SoundChoice=$builtins+@($script:customSounds.Keys|Sort-Object)
 $fieldsMap.SoundChoice.Items.Clear();options $fieldsMap.SoundChoice $choices.SoundChoice $selected
 queueSettingsSave
}
$importSound.Add_Click({guard {
 $filePicker=New-Object Windows.Forms.OpenFileDialog;$filePicker.Filter='Audio files (*.wav;*.mp3)|*.wav;*.mp3';$filePicker.CheckFileExists=$true
 try{if($filePicker.ShowDialog() -ne [Windows.Forms.DialogResult]::OK){return};$source=$filePicker.FileName}finally{$filePicker.Dispose()}
 $raw=& ffprobe.exe -v error -select_streams a:0 -show_entries format=duration -of default=noprint_wrappers=1:nokey=1 $source 2>$null
 $length=0.0
 $culture=[Globalization.CultureInfo]::InvariantCulture
 if($LASTEXITCODE -ne 0 -or ![double]::TryParse([string]($raw|Select-Object -First 1),[Globalization.NumberStyles]::Float,$culture,[ref]$length) -or [double]::IsNaN($length) -or [double]::IsInfinity($length) -or $length -le 0){throw 'Unable to read the audio duration.'}
 $modal=newThemedDialog 'Import notification sound' 500;$dialog=$modal.Window;$panel=$modal.Panel
 dialogLabel $panel ("Source: "+[IO.Path]::GetFileName($source)+" | "+$length.ToString('0.###',$culture)+" seconds")
 dialogLabel $panel 'Name the sound'
 $nameBox=New-Object Windows.Controls.TextBox;$nameBox.MaxLength=60;$defaultName=[IO.Path]::GetFileNameWithoutExtension($source);$nameBox.Text=$defaultName.Substring(0,[math]::Min(60,$defaultName.Length));$nameBox.Margin='3,0,3,8';[void]$panel.Children.Add($nameBox)
 dialogLabel $panel 'Drag either trim handle. Enter precise times below the waveform.'
 $canvas=New-Object Windows.Controls.Canvas;$canvas.Height=68;$canvas.Width=424;$canvas.Background=$w.Resources['Surface'];$canvas.Margin='3,4,3,8';$canvas.ClipToBounds=$true;[void]$panel.Children.Add($canvas)
 $waveTemp=Join-Path $state ('sound-wave-'+[guid]::NewGuid().ToString('N')+'.pcm')
 try{
  & ffmpeg.exe -hide_banner -loglevel error -nostdin -y -i $source -vn -map 0:a:0 -ac 1 -ar 8000 -f s16le $waveTemp 2>$null
  if($LASTEXITCODE -eq 0 -and (Test-Path -LiteralPath $waveTemp)){
   $peaks=[GoopMediaHelpers]::Peaks($waveTemp,400,$length)
   $peakMax=[math]::Max(1,($peaks|Measure-Object -Maximum).Maximum)
   for($n=0;$n -lt $peaks.Count;$n++){
    $bar=New-Object Windows.Shapes.Rectangle;$bar.Width=1.15;$bar.Height=[math]::Max(1,60*[math]::Sqrt([math]::Min(1,[double]$peaks[$n]/$peakMax)));$bar.Fill=$w.Resources['Accent'];$bar.Opacity=.65;$bar.IsHitTestVisible=$false
    [Windows.Controls.Canvas]::SetLeft($bar,(12+$n));[Windows.Controls.Canvas]::SetTop($bar,(34-$bar.Height/2));[void]$canvas.Children.Add($bar)
   }
  }
 }finally{Remove-Item -LiteralPath $waveTemp -ErrorAction SilentlyContinue}
 $selected=New-Object Windows.Shapes.Rectangle;$selected.Height=66;$selected.Fill=$w.Resources['Accent'];$selected.Opacity=.18;$selected.IsHitTestVisible=$false;[void]$canvas.Children.Add($selected)
 $inHandle=New-Object Windows.Controls.Primitives.Thumb;$outHandle=New-Object Windows.Controls.Primitives.Thumb
 foreach($handle in @($inHandle,$outHandle)){$handle.Width=12;$handle.Height=66;$handle.Cursor='SizeWE';$handle.Background=$w.Resources['Accent'];$handle.Template=[Windows.Markup.XamlReader]::Parse('<ControlTemplate xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation" TargetType="Thumb"><Border Background="{TemplateBinding Background}" CornerRadius="3"><Border Width="2" Height="18" Background="#333333" CornerRadius="1"/></Border></ControlTemplate>');[void]$canvas.Children.Add($handle)}
 dialogLabel $panel 'Start time (seconds)'
 $startBox=New-Object Windows.Controls.TextBox;$startBox.Text='0';$startBox.Margin='3,0,3,8';[void]$panel.Children.Add($startBox)
 dialogLabel $panel 'End time (seconds)'
 $endBox=New-Object Windows.Controls.TextBox;$endBox.Text=$length.ToString('0.#########',$culture);$endBox.Margin='3,0,3,8';[void]$panel.Children.Add($endBox)
 $range=@{Start=0.0;End=$length}
 $drawRange={
  $x=12+400*$range.Start/$length;$y=12+400*$range.End/$length
  [Windows.Controls.Canvas]::SetLeft($inHandle,($x-12));[Windows.Controls.Canvas]::SetLeft($outHandle,$y);[Windows.Controls.Canvas]::SetLeft($selected,$x);$selected.Width=[math]::Max(1.0,$y-$x)
  $startBox.Text=$range.Start.ToString('0.#########',$culture);$endBox.Text=$range.End.ToString('0.#########',$culture)
 }.GetNewClosure()
 $inHandle.Add_DragDelta({param($sender,$e) $delta=[double]$e.HorizontalChange*$length/400.0;$range.Start=[math]::Max(0.0,[math]::Min($range.End-[math]::Min(1.0/44100,$length),$range.Start+$delta));& $drawRange}.GetNewClosure())
 $outHandle.Add_DragDelta({param($sender,$e) $delta=[double]$e.HorizontalChange*$length/400.0;$range.End=[math]::Min($length,[math]::Max($range.Start+[math]::Min(1.0/44100,$length),$range.End+$delta));& $drawRange}.GetNewClosure())
 $syncRange={
  $from=0.0;$to=0.0
  if([double]::TryParse($startBox.Text,[Globalization.NumberStyles]::Float,$culture,[ref]$from) -and [double]::TryParse($endBox.Text,[Globalization.NumberStyles]::Float,$culture,[ref]$to) -and $from -ge 0 -and $to -gt $from -and $to -le $length+.001){$range.Start=$from;$range.End=[math]::Min($length,$to);& $drawRange}
 }.GetNewClosure()
 $startBox.Add_LostFocus($syncRange);$endBox.Add_LostFocus($syncRange);& $drawRange
 dialogLabel $panel 'Select any duration, or leave the entire sound selected. Preview before saving.'
 $preview=New-Object Windows.Controls.Button;$preview.Content='Preview selected sound';[void]$panel.Children.Add($preview)
 $errorText=New-Object Windows.Controls.TextBlock;$errorText.TextWrapping='Wrap';$errorText.Margin='3,6';[void]$panel.Children.Add($errorText)
 $ok=dialogActions $modal 'Import sound'
 $previewState=@{Player=$null;Path=(Join-Path $state ('notification-preview-'+[guid]::NewGuid().ToString('N')+'.wav'))}
 $existingNames=$script:customSounds
 $render={
  $from=0.0;$to=0.0
  if(![double]::TryParse($startBox.Text,[Globalization.NumberStyles]::Float,$culture,[ref]$from) -or ![double]::TryParse($endBox.Text,[Globalization.NumberStyles]::Float,$culture,[ref]$to) -or [double]::IsNaN($from) -or [double]::IsNaN($to) -or [double]::IsInfinity($from) -or [double]::IsInfinity($to) -or $from -lt 0 -or $to -le $from -or $to -gt ($length+0.001)){throw 'Enter a valid start and end within the source duration.'}
  if($previewState.Player){$previewState.Player.Stop();$previewState.Player.Dispose();$previewState.Player=$null}
  & ffmpeg.exe -hide_banner -loglevel error -nostdin -y -ss ($from.ToString('0.#########',$culture)) -i $source -t (($to-$from).ToString('0.#########',$culture)) -vn -map 0:a:0 -ac 1 -ar 44100 -c:a pcm_s16le $previewState.Path 2>$null
  if($LASTEXITCODE -ne 0 -or !(Test-Path -LiteralPath $previewState.Path -PathType Leaf) -or (Get-Item -LiteralPath $previewState.Path).Length -le 44){throw 'Unable to render this audio range.'}
 }.GetNewClosure()
 $preview.Add_Click({try{& $render;$errorText.Text='';$previewState.Player=New-Object System.Media.SoundPlayer($previewState.Path);$previewState.Player.Play()}catch{$errorText.Text=$_.Exception.Message}}.GetNewClosure())
 $ok.Add_Click({try{
  $label=$nameBox.Text.Trim();if(!$label -or $label.Length -gt 60 -or $label -match '[\r\n\t]'){throw 'Enter a name of 1 to 60 characters.'}
  $choice='Custom: '+$label;if($existingNames.ContainsKey($choice)){throw 'A sound with that name already exists. Choose another name.'}
  & $render;$dialog.Tag=$choice;$dialog.DialogResult=$true
 }catch{$errorText.Text=$_.Exception.Message}}.GetNewClosure())
 try{
  if($dialog.ShowDialog() -ne $true){return}
  $filename='notification-'+[guid]::NewGuid().ToString('N')+'.wav'
  Move-Item -LiteralPath $previewState.Path -Destination (Join-Path $state $filename)
  $choice=[string]$dialog.Tag;$script:customSounds[$choice]=$filename;saveCustomSoundCatalog;refreshSoundChoices $choice;playSaveTone $choice
 }finally{
  if($previewState.Player){$previewState.Player.Stop();$previewState.Player.Dispose()}
  Remove-Item -LiteralPath $previewState.Path -ErrorAction SilentlyContinue
 }
}})
$renameSound.Add_Click({guard {
 $old=[string]$fieldsMap.SoundChoice.SelectedItem
 if(!$script:customSounds.ContainsKey($old)){throw 'Select a custom sound first.'}
 $label=(showTextPrompt 'Enter a new display name for this sound.' 'Rename sound' ($old.Substring(8))).Trim()
 if(!$label){return}
 if($label.Length -gt 60 -or $label -match '[\r\n\t]'){throw 'Enter a name of 1 to 60 characters.'}
 $choice='Custom: '+$label;if($choice -eq $old){return};if($script:customSounds.ContainsKey($choice)){throw 'A sound with that name already exists.'}
 $script:customSounds[$choice]=$script:customSounds[$old];[void]$script:customSounds.Remove($old);saveCustomSoundCatalog;refreshSoundChoices $choice
}})
[void]$cards['Notifications and controls'].Children.Add($importSound);[void]$cards['Notifications and controls'].Children.Add($renameSound)
function playSaveTone($choice){
 try{
   if($choice -eq 'Windows chime'){[System.Media.SystemSounds]::Asterisk.Play();return}
   if($script:customSounds.ContainsKey([string]$choice) -or $bundledSounds.ContainsKey([string]$choice)){
     $path=if($script:customSounds.ContainsKey([string]$choice)){Join-Path $state $script:customSounds[[string]$choice]}else{Join-Path (Join-Path $root 'sounds') $bundledSounds[[string]$choice]}
     if(!(Test-Path -LiteralPath $path -PathType Leaf)){throw "Missing notification file: $path"}
     if($script:tonePlayer){$script:tonePlayer.Stop();$script:tonePlayer.Dispose()}
     if($script:toneStream){$script:toneStream.Dispose();$script:toneStream=$null}
     $script:tonePlayer=New-Object System.Media.SoundPlayer($path)
     $script:tonePlayer.Play();return
   }
   $tones=switch($choice){
     'Double tap' {,@(660,660)}
     'Bright ping' {,@(1047,1319)}
     'Low tone' {,@(392,523)}
     'Retro beep' {,@(784,784,1047)}
     'Success chord' {,@(523,659,784)}
     'Glass bell' {,@(1568,2093)}
     'Coin pickup' {,@(988,1976)}
     'Arcade level up' {,@(523,659,784,1047)}
     'Woodblock' {,@(-4)}
     'Soft pop' {,@(-5)}
     'Bubble' {,@(-6)}
     'Laser blip' {,@(-7)}
     'Gentle bell' {,@(880,1175)}
     'Deep bass' {,@(196,294)}
     default {,@(659,880)}
   }
   $mem=[GoopMediaHelpers]::MakeTone([int[]]$tones)
   if($script:tonePlayer){$script:tonePlayer.Stop();$script:tonePlayer.Dispose()}
   if($script:toneStream){$script:toneStream.Dispose()}
   $script:toneStream=$mem;$script:tonePlayer=New-Object System.Media.SoundPlayer($mem)
   $script:tonePlayer.Play()
 }catch{[System.Media.SystemSounds]::Asterisk.Play()}
}
$testTone=New-Object Windows.Controls.Button;$testTone.Content='Test notification sound';hoverHelp $testTone 'Preview the selected notification sound without saving a clip.'
$testTone.Add_Click({guard {playSaveTone ([string]$fieldsMap.SoundChoice.SelectedItem)}})
[void]$cards['Notifications and controls'].Children.Add($testTone)
$testBanner=New-Object Windows.Controls.Button;$testBanner.Content='Test banner';hoverHelp $testBanner 'Preview the selected confirmation banner without saving a clip.';$testBanner.Add_Click({showSaveBanner ([string]$fieldsMap.BannerStyle.SelectedItem) ("$(selectedBannerText) - $($prefs.Seconds)s")});[void]$cards['Notifications and controls'].Children.Add($testBanner)
$profilePath=Join-Path $state 'game-profiles.json'
$script:gameProfiles=@{}
if(Test-Path -LiteralPath $profilePath){try{$data=Get-Content -LiteralPath $profilePath -Raw|ConvertFrom-Json;foreach($entry in $data.PSObject.Properties){$script:gameProfiles[$entry.Name]=$entry.Value}}catch{Write-Warning 'Game profile file could not be read.'}}
$profileFields=@('Height','Fps','Mbps','Encoder','Seconds','Monitor','AudioMode','AudioExclude','AudioTracks','Mic','MicNoise','Playback')
function persistGameProfiles {
 $tmp=$profilePath+'.tmp';$script:gameProfiles|ConvertTo-Json -Depth 4|Set-Content -LiteralPath $tmp -Encoding UTF8
 Move-Item -LiteralPath $tmp -Destination $profilePath -Force
}
$profileSummary=New-Object Windows.Controls.TextBlock;$profileSummary.TextWrapping='Wrap';$profileSummary.Margin='4,6'
function updateProfileSummary {
 $profileSummary.Text=if($script:gameProfiles.Count){'Saved profiles: '+(($script:gameProfiles.Keys|Sort-Object) -join ', ')}else{'No game profiles yet.'}
}
$profileSave=New-Object Windows.Controls.Button;$profileSave.Content='Add / edit game capture profile'
$profileSave.Add_Click({guard {
 if($script:rec){throw 'Stop replay before editing profiles.'}
 Add-Type -AssemblyName Microsoft.VisualBasic
 $detected=detectedGame;$initialName=if($detected){$detected.ProcessName}else{''}
 $name=(showTextPrompt 'Game executable name (e.g. Wow.exe). Existing names edit that profile.' 'Game capture profile' $initialName).Trim() -replace '\.exe$',''
 if(!$name){return}
 if($name -notmatch '^[a-zA-Z0-9_. -]{1,100}$'){throw 'Enter an executable name, not a path.'}
 if(!(flushSettingsSave)){throw 'Correct invalid capture settings first.'}
 $initial=if($script:gameProfiles.ContainsKey($name)){$script:gameProfiles[$name]}else{[pscustomobject]($prefs.Clone())}
 $dialog=New-Object Windows.Window;themeDialog $dialog;$dialog.Title="Capture profile - $name";$dialog.Owner=$w;$dialog.WindowStartupLocation='CenterOwner';$dialog.SizeToContent='WidthAndHeight';$dialog.ResizeMode='NoResize';$dialog.Background=$w.Resources['Panel'];$dialog.Foreground=$w.Resources['Text']
 $panel=New-Object Windows.Controls.StackPanel;$panel.Margin='20';$panel.Width=440;$scroll=New-Object Windows.Controls.ScrollViewer;$scroll.VerticalScrollBarVisibility='Auto';$scroll.Content=$panel;$dialog.Content=$scroll;$dialog.MaxHeight=([Windows.SystemParameters]::WorkArea).Height
 $inputs=@{};$fieldNames=@($profileFields);$allowed=$choices
 foreach($key in $fieldNames){
  $label=New-Object Windows.Controls.TextBlock;$label.Text=switch($key){'Height'{'Resolution'} 'Fps'{'Frames per second'} 'Mbps'{'Bitrate (Mbps)'} 'Encoder'{'Encoder'} 'Seconds'{'Replay duration (seconds)'} 'Monitor'{'Monitor index'} default{$key}};$label.Margin='3,8,3,2';[void]$panel.Children.Add($label)
  $value=if($initial.PSObject.Properties[$key]){[string]$initial.$key}else{$prefs[$key]}
  if($key -in 'Height','Fps','Encoder','AudioMode','MicNoise'){$c=New-Object Windows.Controls.ComboBox;$c.Style=$w.Resources['ModernSelect'];options $c $choices[$key] $value}
  else{$c=New-Object Windows.Controls.TextBox;$c.Text=$value}
  $c.Margin='3';$inputs[$key]=$c;[void]$panel.Children.Add($c)
 }
 $errorText=New-Object Windows.Controls.TextBlock;$errorText.TextWrapping='Wrap';$errorText.Margin='3,6';[void]$panel.Children.Add($errorText)
 $ok=New-Object Windows.Controls.Button;$ok.Content='Save profile';$ok.Margin='3,8';$ok.IsDefault=$true;[void]$panel.Children.Add($ok)
 $ok.Add_Click({
  try{
   $gameConfig=@{}
   foreach($key in $fieldNames){$c=$inputs[$key];$gameConfig[$key]=if($c -is [Windows.Controls.ComboBox]){[string]$c.SelectedItem}else{$c.Text.Trim()}}
   foreach($key in 'Height','Fps','Encoder','AudioMode','MicNoise'){if($gameConfig[$key] -notin $allowed[$key]){throw "Choose a valid $key."}}
   foreach($range in @(@('Mbps',1,100),@('Seconds',15,1200),@('Monitor',0,31))){$key=$range[0];$n=0;if(![int]::TryParse($gameConfig[$key],[ref]$n) -or $n -lt $range[1] -or $n -gt $range[2]){throw "$key must be between $($range[1]) and $($range[2])."}}
   $dialog.Tag=[pscustomobject]$gameConfig;$dialog.DialogResult=$true
  }catch{$errorText.Text=$_.Exception.Message}
 }.GetNewClosure())
 if($dialog.ShowDialog() -eq $true){$script:gameProfiles[$name]=$dialog.Tag;persistGameProfiles;updateProfileSummary}
}})
$profileRemove=New-Object Windows.Controls.Button;$profileRemove.Content='Remove game profile'
$profileRemove.Add_Click({guard {
 Add-Type -AssemblyName Microsoft.VisualBasic
 $name=(showTextPrompt 'Enter the saved game executable name to remove.' 'Remove profile').Trim() -replace '\.exe$',''
 if($name -and $script:gameProfiles.ContainsKey($name)){if((showAppMessage "Remove profile for $name?" 'GoopClip' -Confirm) -eq 'Yes'){[void]$script:gameProfiles.Remove($name);persistGameProfiles;updateProfileSummary}}
}})
[void]$cards['Capture'].Children.Add($profileSummary);[void]$cards['Capture'].Children.Add($profileSave);[void]$cards['Capture'].Children.Add($profileRemove);updateProfileSummary
Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
public static class GoopForeground {
 [DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow();
 [DllImport("user32.dll")] public static extern uint GetWindowThreadProcessId(IntPtr h, out uint pid);
 [DllImport("user32.dll")] public static extern short GetAsyncKeyState(int key);
}
'@
function detectedGame {
 $hwnd=[GoopForeground]::GetForegroundWindow();$gamePid=[uint32]0
 [void][GoopForeground]::GetWindowThreadProcessId($hwnd,[ref]$gamePid)
 $names=@($prefs.GameApps.Split(',')|ForEach-Object {$_.Trim() -replace '\.exe$',''})+@($script:gameProfiles.Keys)+@('Wow','WowClassic','WowClassicT','WowClassicEra','RobloxPlayerBeta','League of Legends','r5apex','EscapeFromTarkov','etg','cs2','dota2','VALORANT-Win64-Shipping','FortniteClient-Win64-Shipping','factorio')
 $process=Get-Process -Id $gamePid -ErrorAction SilentlyContinue
 if($process -and $process.ProcessName -in $names){return $process}
 foreach($name in $names){if(!$name){continue};$process=Get-Process -Name ([System.Management.Automation.WildcardPattern]::Escape($name)) -ErrorAction SilentlyContinue|Where-Object {$_.MainWindowHandle -ne 0}|Select-Object -First 1;if($process){return $process}}
}
function effectiveCapture {
 $capture=$prefs.Clone();$script:activeProfile=''
 if($prefs.ProfileMode -eq 'Match running game'){
  $game=detectedGame
  foreach($name in @($script:gameProfiles.Keys|Sort-Object)){
   if($game -and $game.ProcessName -eq $name){
    $gameConfig=$script:gameProfiles[$name]
    foreach($key in $profileFields){if($gameConfig.PSObject.Properties[$key]){$capture[$key]=[string]$gameConfig.$key}}
    $script:activeProfile=$name;break
   }
  }
 }
 return $capture
}
$recommend=New-Object Windows.Controls.Button;$recommend.Content='Recommend capture settings'
$recommend.Add_Click({guard {
 if($script:rec -or $script:jobTask -or $script:diagWorker){throw 'Stop replay and background work before testing encoders.'}
 $gpus=@(Get-CimInstance Win32_VideoController -ErrorAction SilentlyContinue|ForEach-Object Name)
 $available=@(& $engine encoder-probe 2>$null)
 $encoder=if($available -contains 'h264_nvenc|available'){'h264_nvenc'}elseif($available -contains 'h264_amf|available'){'h264_amf'}elseif($available -contains 'h264_qsv|available'){'h264_qsv'}elseif($available -contains 'libx264|available'){'libx264'}else{throw 'No compatible encoder passed the test.'}
 $height=if($encoder -eq 'libx264'){'720'}else{'1080'}
 $rate=if($encoder -eq 'libx264'){'Compact (10 Mbps)'}else{'Balanced (25 Mbps)'}
 $fps=if($encoder -eq 'libx264'){'30'}else{'60'}
 $msg="Detected: $($gpus -join ', ')`nSuggested starting point: $height p, $fps FPS, $rate, $encoder. This is not a gaming performance benchmark. Apply to default settings?"
 if((showAppMessage $msg 'Recommended capture settings' -Confirm) -eq 'Yes'){
  $fieldsMap.Height.SelectedItem=$height;$fieldsMap.Fps.SelectedItem=$fps;$fieldsMap.Mbps.SelectedItem=$rate;$fieldsMap.Encoder.SelectedItem=$encoder
 }
}})
[void]$cards['Capture'].Children.Add($recommend)
$estimate=New-Object Windows.Controls.TextBlock
$estimate.Margin='3,10'
[void]$cards['Capture'].Children.Add($estimate)
# Keep the existing serialized engine configuration behind three optional visual slots.
$extraBacking=$fieldsMap.ExtraHotkeys
$extraRow=$extraBacking.Parent
$extraRow.Visibility='Collapsed'
$extraCard=$cards['Notifications and controls']
$extraPanel=New-Object Windows.Controls.StackPanel;$extraPanel.Margin='0,4,0,8'
$extraTitle=New-Object Windows.Controls.TextBlock;$extraTitle.Text='Optional replay shortcuts';hoverHelp $extraTitle 'Additional optional clipping shortcuts with individual durations. They share the same replay buffer.';$extraTitle.FontWeight='SemiBold';$extraTitle.Margin='0,6,0,4'
[void]$extraPanel.Children.Add($extraTitle)
$extraHelp=New-Object Windows.Controls.TextBlock;$extraHelp.Text='Choose a key and duration, or leave the key unset to disable the shortcut. All use one shared buffer.';$extraHelp.TextWrapping='Wrap';$extraHelp.Opacity=.75;$extraHelp.Margin='0,0,0,6'
[void]$extraPanel.Children.Add($extraHelp)
$extraPresets=[ordered]@{'15 sec'=15;'30 sec'=30;'1 min'=60;'2 min'=120;'3 min'=180;'5 min'=300;'10 min'=600;'20 min'=1200}
$existingExtra=@($prefs.ExtraHotkeys.Split(';')|Where-Object {$_.Trim()})
$script:extraSlots=@()
function syncExtraSlots {
 $entries=@(foreach($slot in $script:extraSlots){
  if($slot.Key.Tag){
   $duration=if($slot.Duration.SelectedItem -eq 'Custom'){$slot.Custom.Text.Trim()}else{[string]$extraPresets[[string]$slot.Duration.SelectedItem]}
   "$($slot.Key.Tag)=$duration"
  }
 })
 $fieldsMap.ExtraHotkeys.Text=$entries -join '; '
}
for($index=0;$index -lt [math]::Max(3,[math]::Min(4,$existingExtra.Count));$index++){
 $keyText='';$defaultSeconds=@(15,30,120,60)[$index]
 if($index -lt $existingExtra.Count){
  $pair=$existingExtra[$index].Split('=')
  if($pair.Count -eq 2){$keyText=$pair[0].Trim();$parsed=0;if([int]::TryParse($pair[1].Trim(),[ref]$parsed)){$defaultSeconds=$parsed}}
 }
 $slotRow=New-Object Windows.Controls.StackPanel;$slotRow.Orientation='Horizontal';$slotRow.Margin='0,3'
 $slotLabel=New-Object Windows.Controls.TextBlock;$slotLabel.Text="Shortcut $($index+1)";$slotLabel.Width=120;$slotLabel.VerticalAlignment='Center';hoverHelp $slotLabel 'Set an optional shortcut and its own replay duration. Clear disables the shortcut.'
 $keyButton=New-Object Windows.Controls.Button;$keyButton.Width=156;$keyButton.Tag=$keyText;$keyButton.Content=if($keyText){$keyText}else{'Set keybind'}
 $clearButton=New-Object Windows.Controls.Button;$clearButton.Content='Clear';$clearButton.Tag=$keyButton;$clearButton.IsEnabled=[bool]$keyText
 $durationBox=New-Object Windows.Controls.ComboBox;$durationBox.Width=112;$durationBox.Style=$w.Resources['ModernSelect']
 $label=@($extraPresets.Keys|Where-Object {$extraPresets[$_] -eq $defaultSeconds}|Select-Object -First 1)
 options $durationBox (@($extraPresets.Keys)+@('Custom')) $(if($label.Count){$label[0]}else{'Custom'})
 $customBox=New-Object Windows.Controls.TextBox;$customBox.Width=80;$customBox.Text=[string]$defaultSeconds;$customBox.Visibility=if($durationBox.SelectedItem -eq 'Custom'){'Visible'}else{'Collapsed'}
 $customUnit=New-Object Windows.Controls.TextBlock;$customUnit.Text='seconds';$customUnit.VerticalAlignment='Center';$customUnit.Margin='4,0,0,0';$customUnit.Visibility=$customBox.Visibility
 $customGroup=New-Object Windows.Controls.StackPanel;$customGroup.Orientation='Horizontal';$customGroup.Margin='6,0,0,0';$customGroup.Visibility=$customBox.Visibility;$customBox.Visibility='Visible';$customUnit.Visibility='Visible'
 [void]$customGroup.Children.Add($customBox);[void]$customGroup.Children.Add($customUnit)
 $durationBox.Tag=$customGroup
 $slot=[pscustomobject]@{Key=$keyButton;Duration=$durationBox;Custom=$customBox;Clear=$clearButton}
 $script:extraSlots+=@($slot)
 $keyButton.Add_Click({param($sender,$e) guard {
  $binding=pickReplayKey;if(!$binding){return}
  $slot=@($script:extraSlots|Where-Object {$_.Key -eq $sender})[0]
  assertAvailableReplayKey $binding $sender
  $previous=$sender.Tag;$sender.Tag=$binding;syncExtraSlots
  try{validateReplayShortcuts $fieldsMap.Hotkey.Text $fieldsMap.ExtraHotkeys.Text $fieldsMap.PostRoll.Text}catch{$sender.Tag=$previous;syncExtraSlots;throw}
  $sender.Content=$binding;$slot.Clear.IsEnabled=$true
 }})
 $clearButton.Add_Click({param($sender,$e) $sender.Tag.Tag='';$sender.Tag.Content='Set keybind';$sender.IsEnabled=$false;syncExtraSlots})
 $durationBox.Add_SelectionChanged({param($sender,$e) $sender.Tag.Visibility=if($sender.SelectedItem -eq 'Custom'){'Visible'}else{'Collapsed'};syncExtraSlots})
 $customBox.Add_TextChanged({syncExtraSlots})
 [void]$slotRow.Children.Add($slotLabel);[void]$slotRow.Children.Add($keyButton);[void]$slotRow.Children.Add($clearButton);[void]$slotRow.Children.Add($durationBox);[void]$slotRow.Children.Add($customGroup)
 [void]$extraPanel.Children.Add($slotRow)
}
$extraCard.Children.Insert($extraCard.Children.IndexOf($extraRow)+1,$extraPanel)
syncExtraSlots
function showEstimate {
 $rate=$rates[[string]$fieldsMap.Mbps.SelectedItem]
 $customRow.Visibility=if($fieldsMap.Seconds.SelectedItem -eq 'Custom'){'Visible'}else{'Collapsed'}
 try{$seconds=replaySeconds}catch{$estimate.Text=$_.Exception.Message;return}
 $maxSeconds=$seconds
 foreach($entry in $fieldsMap.ExtraHotkeys.Text.Split(';')){
  if($entry -match '=\s*(\d{1,4})\s*$'){$maxSeconds=[math]::Max($maxSeconds,[math]::Min(1200,[int]$Matches[1]))}
 }
 $post=0;if([int]::TryParse($fieldsMap.PostRoll.Text,[ref]$post)){$maxSeconds+=[math]::Min(30,[math]::Max(0,$post))}
 $estimate.Text=('Estimated shared buffer: {0:N1} MB ({1} seconds, including audio)' -f (($rate+0.192)*$maxSeconds/8),$maxSeconds)
 if($seconds -ge 300){$estimate.Text += "`nLong buffers use more disk space and audio memory."}
}
$fieldsMap.Mbps.Add_SelectionChanged({showEstimate})
$fieldsMap.Seconds.Add_SelectionChanged({showEstimate})
$customDuration.Add_TextChanged({showEstimate})
$fieldsMap.ExtraHotkeys.Add_TextChanged({showEstimate})
$fieldsMap.PostRoll.Add_TextChanged({showEstimate})
showEstimate
function pickReplayKey {
 $dialog=New-Object Windows.Window
 themeDialog $dialog
 $dialog.Owner=$w
 $dialog.Title='Change clipping keybind'
 $dialog.SizeToContent='WidthAndHeight'
 $dialog.WindowStartupLocation='CenterOwner'
 $prompt=New-Object Windows.Controls.TextBlock
 $prompt.Margin='24'
 $prompt.Text="Press F1-F11 or a modified shortcut, e.g. Shift+F10. Esc cancels."
 $dialog.Content=$prompt
 $dialog.Add_PreviewKeyDown({param($sender,$e)
     $e.Handled=$true
     $key=if($e.Key -eq 'System'){$e.SystemKey}else{$e.Key}
     if($key -eq 'Escape'){$sender.DialogResult=$false;return}
     $name=[string]$key
     if($name -match '^D([0-9])$'){$name=$Matches[1]}
     if($name -match '^(Left|Right)(Ctrl|Shift|Alt)$|^(LWin|RWin)$'){return}
     $mods=[Windows.Input.Keyboard]::Modifiers
     $parts=@(foreach($entry in @('Control|Ctrl','Alt|Alt','Shift|Shift','Windows|Win')){
         $flag,$label=$entry.Split('|')
         if($mods.HasFlag([Windows.Input.ModifierKeys]$flag)){$label}
     })
     if($name -notmatch '^([A-Z0-9]|F([1-9]|10|11))$' -or (!$parts.Count -and $name -notmatch '^F([1-9]|10|11)$')){
         $sender.Content.Text='Press F1-F11 alone, or use a modifier with a letter/digit. Esc cancels.'
         return
     }
     $binding=($parts+@($name)) -join '+'
     if($binding -eq 'Ctrl+Shift+F11'){$sender.Content.Text='That shortcut stops replay. Choose another.';return}
     $sender.Tag=$binding
     $sender.DialogResult=$true
 })
 if($dialog.ShowDialog()){return [string]$dialog.Tag}
 return $null
}
$change.Add_Click({guard {
 if($script:rec){throw 'Stop replay before changing the clipping keybind.'}
 $binding=pickReplayKey
 if(!$binding){return}
 assertAvailableReplayKey $binding $null
 $fieldsMap.Hotkey.Text=$binding
}})
$recordKeyButton.Add_Click({guard {
 $binding=pickReplayKey;if(!$binding){return}
 $key=canonicalReplayKey $binding
 if($key -eq 'CTRL+SHIFT+F11' -or $key -eq (canonicalReplayKey $fieldsMap.Hotkey.Text)){throw 'That shortcut is already assigned.'}
 foreach($slot in $script:extraSlots){if($slot.Key.Tag -and $key -eq (canonicalReplayKey ([string]$slot.Key.Tag))){throw 'That shortcut is already assigned.'}}
 $fieldsMap.RecordHotkey.Text=$binding
}})
$recordClearButton.Add_Click({$fieldsMap.RecordHotkey.Text=''})
$screenshotKeyButton.Add_Click({guard {$binding=pickReplayKey;if($binding){$fieldsMap.ScreenshotHotkey.Text=$binding}}})
$screenshotClearButton.Add_Click({$fieldsMap.ScreenshotHotkey.Text=''})
function bannerPresetChanged {
 $fieldsMap.BannerText.Parent.Visibility=if($fieldsMap.BannerPreset.SelectedItem -eq 'Custom'){'Visible'}else{'Collapsed'}
}
$fieldsMap.BannerPreset.Add_SelectionChanged({bannerPresetChanged})
bannerPresetChanged
function selectedBannerText {if($fieldsMap.BannerPreset.SelectedItem -eq 'Custom'){$fieldsMap.BannerText.Text}else{[string]$fieldsMap.BannerPreset.SelectedItem}}
$browse=New-Object Windows.Controls.Button;$browse.Content='Choose clip folder...'
# Native Explorer-style IFileDialog folder picker (Windows PowerShell 5.1 compatible).
$browse.Add_Click({guard {
 if(!('GoopFolderPicker' -as [type])){
 Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
public static class GoopFolderPicker {
 [ComImport,Guid("42f85136-db7e-439c-85f1-e4075d135fc8"),InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
 interface IFileDialog {
  [PreserveSig] int Show(IntPtr parent);
  void SetFileTypes(uint count,IntPtr specs); void SetFileTypeIndex(uint index); void GetFileTypeIndex(out uint index);
  void Advise(IntPtr events,out uint cookie); void Unadvise(uint cookie);
  void SetOptions(uint options); void GetOptions(out uint options);
  void SetDefaultFolder(IShellItem item); void SetFolder(IShellItem item); void GetFolder(out IShellItem item);
  void GetCurrentSelection(out IShellItem item);
  void SetFileName([MarshalAs(UnmanagedType.LPWStr)] string name); void GetFileName(out IntPtr name);
  void SetTitle([MarshalAs(UnmanagedType.LPWStr)] string title); void SetOkButtonLabel([MarshalAs(UnmanagedType.LPWStr)] string label);
  void SetFileNameLabel([MarshalAs(UnmanagedType.LPWStr)] string label); void GetResult(out IShellItem item);
 }
 [ComImport,Guid("43826d1e-e718-42ee-bc55-a1e261c37bfe"),InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
 interface IShellItem {
  void BindToHandler(IntPtr ctx,ref Guid handler,ref Guid iid,out IntPtr result);
  void GetParent(out IShellItem item); void GetDisplayName(uint kind,out IntPtr name);
  void GetAttributes(uint mask,out uint attrs); void Compare(IShellItem other,uint hint,out int order);
 }
 [DllImport("shell32.dll",CharSet=CharSet.Unicode,PreserveSig=true)]
 static extern int SHCreateItemFromParsingName(string path,IntPtr ctx,ref Guid iid,out IShellItem item);
 public static string Choose(IntPtr owner,string initial) {
  var d=(IFileDialog)Activator.CreateInstance(Type.GetTypeFromCLSID(new Guid("dc1c5a9c-e88a-4dde-a5a1-60f82a20aef7")));
  try {
   uint opts;d.GetOptions(out opts);d.SetOptions(opts|0x20|0x40|0x800);d.SetTitle("Choose GoopClip folder");d.SetOkButtonLabel("Select folder");
   IShellItem folder;Guid iid=typeof(IShellItem).GUID;
   if(!String.IsNullOrEmpty(initial)&&SHCreateItemFromParsingName(initial,IntPtr.Zero,ref iid,out folder)==0){try{d.SetFolder(folder);}finally{Marshal.ReleaseComObject(folder);}}
   int hr=d.Show(owner);if(hr==unchecked((int)0x800704C7))return null;Marshal.ThrowExceptionForHR(hr);
   IShellItem item;d.GetResult(out item);
   try{IntPtr ptr;item.GetDisplayName(0x80058000,out ptr);try{return Marshal.PtrToStringUni(ptr);}finally{Marshal.FreeCoTaskMem(ptr);}}finally{Marshal.ReleaseComObject(item);}
  }finally{Marshal.ReleaseComObject(d);}
 }
}
'@
 }
 $owner=(New-Object Windows.Interop.WindowInteropHelper($w)).Handle
 $chosen=[GoopFolderPicker]::Choose($owner,$fieldsMap.Folder.Text)
 if($chosen){$fieldsMap.Folder.Text=$chosen}
}})
[void]$cards['Storage'].Children.Add($browse)
$recovery=New-Object Windows.Controls.Button;$recovery.Content='Inspect retained replay buffers';hoverHelp $recovery 'Open the folder containing retained replay buffers and diagnostics. This does not recover or delete footage.'
$recovery.Add_Click({guard {
 if($script:rec){throw 'Stop replay before reviewing old buffers.'}
 $parent=Split-Path -Parent $prefs.Folder
 if(!$parent -or !(Test-Path -LiteralPath $parent)){throw 'Clip folder parent is not available.'}
 $buffers=@(Get-ChildItem -LiteralPath $parent -Directory -Force -Filter '.goopclip-buffer-*' -ErrorAction SilentlyContinue)
 if(!$buffers.Count){[void](showAppMessage 'No retained replay buffers found beside your clip folder.');return}
 $answer=(showAppMessage "Found $($buffers.Count) retained buffer folder(s). They may contain recoverable clips or diagnostics. Open their parent folder? Nothing will be deleted." 'Replay recovery' -Confirm)
 if($answer -eq 'Yes'){Start-Process explorer.exe -ArgumentList ('"'+$parent+'"')}
}})
[void]$cards['Storage'].Children.Add($recovery)
$recoverRecording=New-Object Windows.Controls.Button;$recoverRecording.Content='Recover interrupted recording';hoverHelp $recoverRecording 'Manually reconstruct a recording interrupted by a crash. Stop replay first. Original recovery files are kept.'
function retainedRecordings {
 $parent=Split-Path -Parent $prefs.Folder
 if(!$parent -or !(Test-Path -LiteralPath $parent -PathType Container)){return}
 Get-ChildItem -LiteralPath $parent -Directory -Force -Filter '.goopclip-buffer-*' -ErrorAction SilentlyContinue|ForEach-Object {
  Get-ChildItem -LiteralPath $_.FullName -Directory -Filter 'recording-*' -ErrorAction SilentlyContinue
 }|Where-Object {
  !(Test-Path -LiteralPath (Join-Path $_.FullName 'recovered.ok')) -and
  (Get-ChildItem -LiteralPath $_.FullName -File -Filter 'part-*.mp4' -ErrorAction SilentlyContinue|Select-Object -First 1)
 }|Sort-Object LastWriteTime
}
function startRecordingRecovery([string]$chosen){
 $script:recoveryTask=launch $engine @('recover-recording',$chosen,$prefs.Folder) 'Recording recovery'
 $recoverRecording.IsEnabled=$false;$JobStatus.Text='Recovering closed recording segments...'
}
$recoverRecording.Add_Click({guard {
 if($script:rec -or $script:jobTask -or $script:recoveryTask -or ($script:updateMode -eq 'Install' -and $script:updateWorker)){throw 'Stop replay and wait for background work before recovering a recording.'}
 $folders=@(retainedRecordings)
 if(!$folders.Count){[void](showAppMessage 'No unrecovered recordings with closed segments found beside your clip folder.');return}
 $dialog=New-Object Windows.Forms.FolderBrowserDialog
 $dialog.Description='Select a retained recording folder. Recovery keeps the original files.'
 $dialog.SelectedPath=($folders|Select-Object -Last 1).FullName
 try{if($dialog.ShowDialog() -ne [Windows.Forms.DialogResult]::OK){return};$chosen=$dialog.SelectedPath}finally{$dialog.Dispose()}
 if($chosen -notin @($folders.FullName)){throw 'Choose one of the retained recording folders.'}
 startRecordingRecovery $chosen
}})
[void]$cards['Storage'].Children.Add($recoverRecording)
function pumpRecovery {
 if(!$script:recoveryTask -or !$script:recoveryTask.Process.HasExited){return}
 $task=$script:recoveryTask;$script:recoveryTask=$null;$recoverRecording.IsEnabled=$true
 try{
  $output=Get-Content -LiteralPath $task.Out -ErrorAction SilentlyContinue|Out-String
  finish $task;$script:signature=$null;refresh;$JobStatus.Text=$output.Trim()
  $remaining=@(retainedRecordings).Count
  $recoverRecording.Content=if($remaining){"Recover interrupted recording ($remaining found)"}else{'Recover interrupted recording'}
  if(!$script:autoRecoveryRunning){[void](showAppMessage ($output.Trim()) 'Recording recovered')}
 }catch{
  $JobStatus.Text=$_.Exception.Message
  if(!$script:autoRecoveryRunning){[void](showAppMessage $_.Exception.Message 'Recovery failed - originals retained')}
 }finally{$script:autoRecoveryRunning=$false}
}
$storageReport=New-Object Windows.Controls.TextBlock;$storageReport.TextWrapping='Wrap';$storageReport.Margin='4,6';$storageReport.Text='Click Calculate storage usage to inspect files.'
$storageScan=New-Object Windows.Controls.Button;$storageScan.Content='Calculate storage usage'
$storageScan.Add_Click({guard {
 $clipBytes=0L;$recordBytes=0L;$exportBytes=0L;$recoveryBytes=0L
 foreach($file in @(Get-ChildItem -LiteralPath $prefs.Folder -File -Filter '*.mp4' -ErrorAction SilentlyContinue)){
  if($file.Name -like '*.tmp.mp4'){continue}
  if($file.Name -like '*-recording.mp4'){$recordBytes+=$file.Length}else{$clipBytes+=$file.Length}
 }
 foreach($file in @(Get-ChildItem -LiteralPath (Join-Path $prefs.Folder 'Exports') -File -Filter '*.mp4' -ErrorAction SilentlyContinue)){$exportBytes+=$file.Length}
 $parent=Split-Path -Parent $prefs.Folder
 foreach($scratch in @(Get-ChildItem -LiteralPath $parent -Directory -Force -Filter '.goopclip-buffer-*' -ErrorAction SilentlyContinue)){
  foreach($file in @(Get-ChildItem -LiteralPath $scratch.FullName -File -Recurse -Force -ErrorAction SilentlyContinue)){$recoveryBytes+=$file.Length}
 }
 $storageReport.Text=('Clips: {0:N2} GB | Recordings: {1:N2} GB | Exports: {2:N2} GB | Buffer / recovery files: {3:N2} GB (logical size; hard links may share disk space)' -f ($clipBytes/1e9),($recordBytes/1e9),($exportBytes/1e9),($recoveryBytes/1e9))
}})
[void]$cards['Storage'].Children.Add($storageScan);[void]$cards['Storage'].Children.Add($storageReport)
$storageBars=New-Object Windows.Controls.StackPanel
[void]$cards['Storage'].Children.Add($storageBars)
$storageScan.Add_Click({guard {
 $storageBars.Children.Clear()
 $groups=[ordered]@{Clips=0L;Recordings=0L;Exports=0L;Screenshots=0L}
 foreach($f in @(Get-ChildItem -LiteralPath $prefs.Folder -File -Filter '*.mp4' -ErrorAction SilentlyContinue)){if($f.Name -like '*.tmp.mp4'){continue};if($f.Name -like '*-recording.mp4'){$groups.Recordings+=$f.Length}else{$groups.Clips+=$f.Length}}
 foreach($pair in @('Exports|*.mp4','Screenshots|*.png')){$name,$pattern=$pair.Split('|');foreach($f in @(Get-ChildItem -LiteralPath (Join-Path $prefs.Folder $name) -File -Filter $pattern -ErrorAction SilentlyContinue)){$groups[$name]+=$f.Length}}
 $total=[math]::Max(1,($groups.Values|Measure-Object -Sum).Sum)
 foreach($name in $groups.Keys){
  dialogLabel $storageBars ("{0}: {1:N2} GB" -f $name,($groups[$name]/1e9))
  $bar=New-Object Windows.Controls.ProgressBar;$bar.Height=8;$bar.Maximum=100;$bar.Value=100*$groups[$name]/$total;$bar.Foreground=$w.Resources['Accent'];$bar.Background=$w.Resources['Surface'];[void]$storageBars.Children.Add($bar)
 }
}})
$statsButton=New-Object Windows.Controls.Button;$statsButton.Content='Game recording statistics'
$statsButton.Add_Click({guard {
 $modal=newThemedDialog 'Game recording statistics' 540
 $files=@(Get-ChildItem -LiteralPath $prefs.Folder -File -Filter '*.mp4' -ErrorAction SilentlyContinue|Where-Object {$_.Name -notlike '*.tmp.mp4'})
 foreach($group in @($files|Group-Object {$_.BaseName -replace '-clip-\d+-\d+.*
$script:lastCleanup=[datetime]::MinValue
function autoCleanupTick {
 if($SmokeTest -or $script:quit -or $prefs.Cleanup -ne 'On' -or !$script:metadataReadOk -or $script:rec -or $script:jobTask -or $script:recoveryTask -or $script:audioTask -or $script:settingsDirty -or $script:diagWorker){return}
 if(([datetime]::Now-$script:lastCleanup).TotalMinutes -lt 30){return}
 $script:lastCleanup=[datetime]::Now
 # Recycle only ordinary app-generated clips on a local fixed drive. Never touch recordings, exports, recovery or favorites.
 $driveRoot=[IO.Path]::GetPathRoot($prefs.Folder)
 if(!$driveRoot -or $driveRoot.StartsWith('\\') -or ([IO.DriveInfo]::new($driveRoot)).DriveType -ne [IO.DriveType]::Fixed){return}
 $days=0;if(![int]::TryParse($prefs.CleanupDays,[ref]$days) -or $days -lt 1 -or $days -gt 3650){return}
 $cutoff=[datetime]::Now.AddDays(-$days)
 $protected=@($Library.SelectedItems|ForEach-Object {$_.FullName})+@($script:activeClip)
 Add-Type -AssemblyName Microsoft.VisualBasic
 $count=0
 foreach($file in @(Get-ChildItem -LiteralPath $prefs.Folder -File -Filter '*.mp4' -ErrorAction SilentlyContinue)){
  if($file.Name -notmatch '^(?:.+-)?clip-\d+-\d+\.mp4$' -or $file.LastWriteTime -ge $cutoff -or $file.FullName -in $protected){continue}
  if($file.Attributes -band [IO.FileAttributes]::ReparsePoint){continue}
  $meta=$script:clipMetadata[$file.FullName]
  if($meta -and $meta.Favorite){continue}
  try{[Microsoft.VisualBasic.FileIO.FileSystem]::DeleteFile($file.FullName,'OnlyErrorDialogs','SendToRecycleBin','ThrowException');$count++}catch{Write-Warning $_.Exception.Message}
 }
 if($count){$script:signature=$null;$JobStatus.Text="Recycled $count old non-favorited clips."}
}
$versionFile=Join-Path $root 'VERSION.txt'
$appVersion=if(Test-Path -LiteralPath $versionFile){(Get-Content -LiteralPath $versionFile -Raw).Trim()}else{'0.1.0-beta.32'}
$versionText=New-Object Windows.Controls.TextBlock;$versionText.Text="Installed version: $appVersion";$versionText.Margin='4,8'
[void]$cards['Updates'].Children.Add($versionText)
$updateButton=New-Object Windows.Controls.Button;$updateButton.Content='Check for updates';hoverHelp $updateButton 'Check the trusted update folder or official releases for a newer version.'
[void]$cards['Updates'].Children.Add($updateButton)
$updateStatus=New-Object Windows.Controls.TextBlock;$updateStatus.TextWrapping='Wrap';$updateStatus.Margin='4,6';[void]$cards['Updates'].Children.Add($updateStatus)
$releaseButton=New-Object Windows.Controls.Button;$releaseButton.Content='Open official release page';hoverHelp $releaseButton 'Open the official GoopClip GitHub releases page.';$releaseButton.Visibility='Collapsed'
$releaseButton.Add_Click({Start-Process 'https://github.com/Harts9696/Goop-Clip/releases'})
[void]$cards['Updates'].Children.Add($releaseButton)
$installUpdate=New-Object Windows.Controls.Button;$installUpdate.Content='Install verified update';hoverHelp $installUpdate 'Verify the installer checksum, close GoopClip and launch Setup after confirmation.';$installUpdate.Visibility='Collapsed'
[void]$cards['Updates'].Children.Add($installUpdate)
$script:updateCandidate=$null
$script:lastUpdateCheck=[datetime]::MinValue
function checkUpdates {
 if($script:updateWorker){return}
 $script:lastUpdateCheck=[datetime]::Now
 $script:updateCandidate=$null;$installUpdate.Visibility='Collapsed';$releaseButton.Visibility='Collapsed'
 $updateButton.IsEnabled=$false;$updateStatus.Text='Checking for updates...'
 $script:updateWorker=[PowerShell]::Create()
 $null=$script:updateWorker.AddScript({
  param($current,$folder,$flavor)
  function rank($tag){
   if($tag -match '^v?(\d+)\.(\d+)\.(\d+)(?:-beta\.(\d+))?$'){
    $pre=if($Matches[4]){[int]$Matches[4]}else{999999}
    return [version]::new([int]$Matches[1],[int]$Matches[2],[int]$Matches[3],$pre)
   }
  }
  try{
   if($folder){
    if(!(Test-Path -LiteralPath $folder -PathType Container)){throw 'The trusted update folder is unavailable.'}
    $best=$null;$bestRank=rank $current
    foreach($file in Get-ChildItem -LiteralPath $folder -File -Filter "$flavor*.exe" -ErrorAction Stop){
     if(!$file.Name.StartsWith($flavor,[StringComparison]::OrdinalIgnoreCase)){continue}
     $version=$file.BaseName.Substring($flavor.Length);$candidate=rank $version
     if(!$candidate -or $candidate -le $bestRank){continue}
     $sidecar=$file.FullName+'.sha256'
     if(!(Test-Path -LiteralPath $sidecar -PathType Leaf)){continue}
     $line=(Get-Content -LiteralPath $sidecar -Raw -ErrorAction Stop).Trim()
     if($line -notmatch '^([a-fA-F0-9]{64})\s+(.+)$' -or $Matches[2] -ne $file.Name){continue}
     $best=[pscustomobject]@{Path=$file.FullName;Name=$file.Name;Hash=$Matches[1].ToLowerInvariant();Version=$version};$bestRank=$candidate
    }
    if($best){return [pscustomobject]@{Message="Update available: $($best.Version). Install when ready.";Candidate=$best;Public=$false}}
    return [pscustomobject]@{Message='No newer complete installer and checksum found in the trusted folder.'}
   }
   $releases=Invoke-RestMethod -Uri 'https://api.github.com/repos/Harts9696/Goop-Clip/releases' -Headers @{'User-Agent'='GoopClip';Accept='application/vnd.github+json'} -TimeoutSec 12 -ErrorAction Stop
   $latest=$null;$latestRank=rank $current
   foreach($release in $releases){if($release.draft){continue};$candidate=rank $release.tag_name;if($candidate -and $candidate -gt $latestRank){$latest=$release;$latestRank=$candidate}}
   if($latest){return [pscustomobject]@{Message="Update available: $($latest.tag_name). Open the official release page.";Public=$true}}
   return [pscustomobject]@{Message='No newer published GoopClip release found.'}
  }catch{return [pscustomobject]@{Message="Update check unavailable: $($_.Exception.Message). For private beta use a trusted shared update folder."}}
 }).AddArgument($appVersion).AddArgument($prefs.UpdateFolder).AddArgument($(if($env:GOOPCLIP_EXTERNAL_FFMPEG -eq '1'){'GoopClip-Tester-Setup-'}else{'GoopClip-Setup-'}))
 $script:updateMode='Check';$script:updateAsync=$script:updateWorker.BeginInvoke()
}
$updateButton.Add_Click({guard {if(!(flushSettingsSave)){throw 'Correct settings before checking updates.'};checkUpdates}})
$installUpdate.Add_Click({guard {
 if(!$script:updateCandidate -or $script:updateWorker){return}
 if(!$env:GOOPCLIP_UPDATE_REQUEST){throw 'Install updates from the packaged GoopClip app.'}
 if($script:rec -or $script:jobTask -or $script:recoveryTask -or $script:audioTask){throw 'Stop replay and finish exports or recovery before installing.'}
 if(!(flushSettingsSave)){throw 'Correct settings before installing.'}
 if((showAppMessage "Install GoopClip $($script:updateCandidate.Version) from your trusted folder? GoopClip will close after verification." 'GoopClip update' -Confirm) -ne 'Yes'){return}
 $installUpdate.IsEnabled=$false;$updateButton.IsEnabled=$false;$updateStatus.Text='Copying and verifying installer...'
 $script:updateWorker=[PowerShell]::Create()
 $null=$script:updateWorker.AddScript({
  param($candidate,$directory)
  $ErrorActionPreference='Stop'
  $target=$null
  try{
   [void][IO.Directory]::CreateDirectory($directory)
   $target=Join-Path $directory $candidate.Name
   $tmp=$target+'.'+[guid]::NewGuid().ToString('N')+'.partial'
   Copy-Item -LiteralPath $candidate.Path -Destination $tmp
   if((Get-FileHash -LiteralPath $tmp -Algorithm SHA256).Hash -ne $candidate.Hash){throw 'The installer does not match its SHA256 checksum.'}
   Move-Item -LiteralPath $tmp -Destination $target -Force
   return [pscustomobject]@{Message='Installer verified.';Name=$candidate.Name;Hash=$candidate.Hash}
  }catch{return [pscustomobject]@{Message="Update not installed: $($_.Exception.Message)"}}
  finally{if($tmp){Remove-Item -LiteralPath $tmp -ErrorAction SilentlyContinue}}
 }).AddArgument($script:updateCandidate).AddArgument((Join-Path $state 'updates'))
 $script:updateMode='Install';$script:updateAsync=$script:updateWorker.BeginInvoke()
}})
function pumpUpdates {
 if(!$script:updateWorker -or !$script:updateAsync.IsCompleted){return}
 try{
  $result=$script:updateWorker.EndInvoke($script:updateAsync)|Select-Object -Last 1
  $updateStatus.Text=$result.Message
  if($script:updateMode -eq 'Check'){
   $script:updateCandidate=$result.Candidate
   if($result.Candidate){$installUpdate.Visibility='Visible';$Status.Text=$result.Message}
   if($result.Public){$releaseButton.Visibility='Visible';$Status.Text=$result.Message}
  }elseif($result.Name){
   if($script:rec -or $script:jobTask -or $script:recoveryTask -or $script:audioTask){$updateStatus.Text='Installer verified; stop background work and click Install again.';return}
   [IO.File]::WriteAllLines($env:GOOPCLIP_UPDATE_REQUEST,[string[]]@($result.Name,$result.Hash))
   $script:quit=$true;$w.Close()
  }
 }finally{$script:updateWorker.Dispose();$script:updateWorker=$null;$updateButton.IsEnabled=$true;$installUpdate.IsEnabled=$true}
}
$settingsSaveStatus=New-Object Windows.Controls.TextBlock;$settingsSaveStatus.Text='Settings save automatically';$settingsSaveStatus.Margin='6,2,6,10';$settingsSaveStatus.TextWrapping='Wrap';$settingsSaveStatus.Opacity=.85
$Fields.Children.Insert(2,$settingsSaveStatus)
$Limit.Text=$prefs.Limit;options $ExportHeight @('360','720','1080','1440','2160') $prefs.ExportHeight;options $ExportFps @('30','60','120') $prefs.ExportFps;options $ExportCodec @('H.264','HEVC (NVIDIA)','AV1 (NVIDIA)') $prefs.ExportCodec
function canonicalReplayKey([string]$value){
 $parts=@($value.ToUpperInvariant().Split('+')|ForEach-Object {$_.Trim() -replace '^CONTROL$','CTRL'})
 $mods=@($parts|Where-Object {$_ -in 'CTRL','ALT','SHIFT','WIN'})
 $key=@($parts|Where-Object {$_ -notin 'CTRL','ALT','SHIFT','WIN'})
 if($key.Count -ne 1 -or @($mods|Sort-Object -Unique).Count -ne $mods.Count -or $key[0] -notmatch '^([A-Z0-9]|F([1-9]|10|11))$' -or (!$mods.Count -and $key[0] -notmatch '^F([1-9]|10|11)$')){throw 'Use F1-F11 alone or modifiers with a letter, digit or function key.'}
 return ((@($mods|Sort-Object)+@($key[0])) -join '+')
}
function assertAvailableReplayKey([string]$binding,$except){
 $canonical=canonicalReplayKey $binding
 if($canonical -eq 'CTRL+SHIFT+F11'){throw 'Ctrl+Shift+F11 is reserved for stopping replay.'}
 if($fieldsMap.RecordHotkey.Text -and $canonical -eq (canonicalReplayKey $fieldsMap.RecordHotkey.Text)){throw 'That shortcut is already assigned to manual recording.'}
 if($null -ne $except -and $canonical -eq (canonicalReplayKey $fieldsMap.Hotkey.Text)){throw 'That shortcut is already assigned to the primary replay.'}
 foreach($slot in $script:extraSlots){
  if($slot.Key -ne $except -and $slot.Key.Tag -and $canonical -eq (canonicalReplayKey ([string]$slot.Key.Tag))){throw 'That shortcut is already assigned to another replay duration.'}
 }
}
function validateReplayShortcuts([string]$primary,[string]$extra,[string]$postText){
 $post=0
 if(![int]::TryParse($postText,[ref]$post) -or $post -lt 0 -or $post -gt 30){throw 'Post-clip recording must be a whole number from 0 to 30 seconds.'}
 $primaryKey=canonicalReplayKey $primary
 if($primaryKey -eq 'CTRL+SHIFT+F11'){throw 'Ctrl+Shift+F11 is reserved for stopping replay.'}
 $seen=@{};$seen[$primaryKey]=$true
 $entries=@($extra.Split(';')|Where-Object {$_.Trim()})
 if($entries.Count -gt 4){throw 'Use at most four additional replay shortcuts.'}
 foreach($entry in $entries){
  $pair=$entry.Split('=');$n=0
  if($pair.Count -ne 2 -or ![int]::TryParse($pair[1].Trim(),[ref]$n) -or $n -lt 15 -or $n -gt 1200){throw 'Custom replay duration must be 15-1200 seconds.'}
  $canonical=canonicalReplayKey $pair[0]
  if($canonical -eq 'CTRL+SHIFT+F11' -or $seen.ContainsKey($canonical)){throw 'Duplicate shortcut or Ctrl+Shift+F11 (reserved for stopping replay).'}
  $seen[$canonical]=$true
 }
}
function validateRecordShortcut($settings){
 if(!$settings.RecordHotkey){return}
 $key=canonicalReplayKey $settings.RecordHotkey
 if($key -eq 'CTRL+SHIFT+F11' -or $key -eq (canonicalReplayKey $settings.Hotkey)){throw 'Manual recording shortcut conflicts with replay.'}
 foreach($entry in $settings.ExtraHotkeys.Split(';')){if($entry.Trim() -and $key -eq (canonicalReplayKey ($entry.Split('=')[0]))){throw 'Manual recording shortcut conflicts with a replay shortcut.'}}
}
function saveSettings {
 $seconds=replaySeconds
 $next=$prefs.Clone()
 foreach($k in $fieldsMap.Keys){$c=$fieldsMap[$k];$next[$k]=if($k -eq 'Seconds'){[string]$seconds}elseif($k -eq 'Mbps'){[string]$rates[[string]$c.SelectedItem]}elseif($k -in 'Mic','Playback'){$c.Text.Trim()}elseif($choices.ContainsKey($k)){[string]$c.SelectedItem}else{$c.Text.Trim()}}
 validateReplayShortcuts $next.Hotkey $next.ExtraHotkeys $next.PostRoll
 validateRecordShortcut $next
 if($next.ScreenshotHotkey){$key=canonicalReplayKey $next.ScreenshotHotkey;if($key -eq 'CTRL+SHIFT+F11' -or $key -eq (canonicalReplayKey $next.Hotkey) -or ($next.RecordHotkey -and $key -eq (canonicalReplayKey $next.RecordHotkey))){throw 'Screenshot shortcut conflicts with another shortcut.'};foreach($entry in $next.ExtraHotkeys.Split(';')){if($entry -and $key -eq (canonicalReplayKey ($entry.Split('=')[0]))){throw 'Screenshot shortcut conflicts with replay.'}}}
 $gb=0;if(![int]::TryParse($next.StorageGB,[ref]$gb) -or $gb -lt 0 -or $gb -gt 100000){throw 'Storage limit must be a whole number from 0 to 100000 GB.'}
 if(![IO.Path]::IsPathRooted($next.Folder)){throw 'Use an absolute clip folder path.'}
 foreach($key in 'MicMix','GameMix','DiscordMix'){$volume=0;if(![int]::TryParse($next[$key],[ref]$volume) -or $volume -lt 0 -or $volume -gt 100){throw 'Default mixer volumes must be whole percentages from 0 to 100.'}}
 $days=0;if(![int]::TryParse($next.CleanupDays,[ref]$days) -or $days -lt 1 -or $days -gt 3650){throw 'Cleanup age must be between 1 and 3650 days.'}
 if($next.UpdateFolder -and ![IO.Path]::IsPathRooted($next.UpdateFolder)){throw 'Use an absolute trusted update folder path.'}
 if($next.Accent -and $next.Accent -notmatch '^#[0-9a-fA-F]{6}$'){throw 'Enter an accent as #RRGGBB or leave it blank.'}
 if([string]::IsNullOrWhiteSpace($next.BannerText)){$next.BannerText='Goop Clipped'}
 $next.Limit=$Limit.Text;$next.ExportHeight=[string]$ExportHeight.SelectedItem;$next.ExportFps=[string]$ExportFps.SelectedItem;$next.ExportCodec=[string]$ExportCodec.SelectedItem
 $tmp=$config+'.tmp';$next|ConvertTo-Json|Set-Content -LiteralPath $tmp -Encoding UTF8
 Move-Item -LiteralPath $tmp -Destination $config -Force
 foreach($k in $next.Keys){$prefs[$k]=$next[$k]}
}
function paint($theme=$prefs.Theme,$customAccent=$prefs.Accent) {
 $bg, $fg, $accent = switch ($theme) {
     'Midnight' { '#171B28'; '#E8EEFF'; '#A7B9FF' }
     'Light'    { '#F5F6F3'; '#202822'; '#A2DDB0' }
     'Obsidian' { '#121215'; '#F1F0F3'; '#C4C4D2' }
     'Ocean' { '#10232E'; '#E5F5FF'; '#69C7F2' }
     'Amethyst' { '#21182F'; '#F5ECFF'; '#C2A0FF' }
     'Rose' { '#2C1924'; '#FFF0F6'; '#FFA9CB' }
     'Ember' { '#2A1C17'; '#FFF0E4'; '#FFAD70' }
     'Arctic' { '#E9F2F7'; '#203440'; '#80CAE8' }
     'Slate' { '#20262D'; '#F0F4F8'; '#99B9D4' }
     'Cyberpunk' { '#191221'; '#F9E9FF'; '#FF5FD1' }
     'Crimson' { '#251719'; '#FFE9EB'; '#F27785' }
     'Royal' { '#171C39'; '#EFF0FF'; '#A3A9FF' }
     'Copper' { '#2D201B'; '#FFF0D8'; '#DFA46C' }
     'Moss' { '#20291B'; '#EBF2DA'; '#B6CC7D' }
     'Lavender' { '#F1EBFA'; '#352B4B'; '#BBA4E8' }
     'Sandstone' { '#F2E9DA'; '#443526'; '#D4AC7B' }
     'Glacier' { '#112B36'; '#DCF8FF'; '#62D7EC' }
     'Graphite' { '#202020'; '#F2F2F2'; '#AEB7C1' }
     'Neon Mint' { '#101C1A'; '#E5FFF7'; '#64FFD1' }
     default    { '#16231E'; '#EDF6EF'; '#83D6A0' }
 }
 if ($customAccent -match '^#[0-9a-fA-F]{6}$') {
     $accent = $customAccent
 }
 $w.Background = $bg
 $w.Foreground = $fg
 if(!$script:rec){$Status.Text="Replay off  |  $($prefs.Hotkey)"}
 $Toggle.Background = $accent
 $w.Resources['Text']=[Windows.Media.BrushConverter]::new().ConvertFromString($fg)
 $w.Resources['Accent']=[Windows.Media.BrushConverter]::new().ConvertFromString($accent)
 $color=[Windows.Media.ColorConverter]::ConvertFromString($accent)
 $ink=if((0.299*$color.R+0.587*$color.G+0.114*$color.B) -gt 145){'Black'}else{'White'}
 $w.Resources['Ink']=[Windows.Media.BrushConverter]::new().ConvertFromString($ink)
 $Toggle.Foreground=$ink
 $panel,$surface=switch($theme){
 'Light' {'#FDFDFC';'#E2E7E3'}
 'Midnight' {'#222637';'#34394E'}
 'Obsidian' {'#202026';'#303039'}
 'Ocean' {'#193440';'#284956'}
 'Amethyst' {'#30243F';'#493760'}
 'Rose' {'#3B2532';'#553746'}
 'Ember' {'#3C2A21';'#58402F'}
 'Arctic' {'#F8FCFF';'#D1E3EE'}
 'Slate' {'#2C363F';'#404D59'}
 'Cyberpunk' {'#261A32';'#38244A'}
 'Crimson' {'#382126';'#4D2B34'}
 'Royal' {'#22284D';'#353D69'}
 'Copper' {'#3E2D23';'#574032'}
 'Moss' {'#2F3928';'#414E34'}
 'Lavender' {'#FBF7FF';'#E0D6F0'}
 'Sandstone' {'#FFF9EF';'#E7D7C5'}
 'Glacier' {'#1A3946';'#254E5C'}
 'Graphite' {'#2D2D2D';'#404040'}
 'Neon Mint' {'#20322E';'#2C4840'}
 default {'#202A26';'#303C36'}
 }
 $w.Resources['Panel']=[Windows.Media.BrushConverter]::new().ConvertFromString($panel)
 $w.Resources['Surface']=[Windows.Media.BrushConverter]::new().ConvertFromString($surface)
}
$fieldsMap.Theme.Add_SelectionChanged({paint ([string]$fieldsMap.Theme.SelectedItem) $fieldsMap.Accent.Text})
$fieldsMap.Accent.Add_TextChanged({paint ([string]$fieldsMap.Theme.SelectedItem) $fieldsMap.Accent.Text})
Add-Type -TypeDefinition @'
using System.ComponentModel;
public sealed class GoopReplayLog {
    private long offset;
    private readonly System.Collections.Generic.List<byte> partial = new System.Collections.Generic.List<byte>();
    public string[] Read(string path) {
        var output = new System.Collections.Generic.List<string>();
        try {
            using (var f = new System.IO.FileStream(path,System.IO.FileMode.Open,System.IO.FileAccess.Read,System.IO.FileShare.ReadWrite|System.IO.FileShare.Delete)) {
                if (f.Length < offset) { offset=0; partial.Clear(); }
                f.Position=offset;
                var data=new byte[16384];
                int n, budget=262144;
                while (budget>0 && (n=f.Read(data,0,System.Math.Min(data.Length,budget)))>0) {
                    offset+=n; budget-=n;
                    for(int i=0;i<n;i++) {
                        if(data[i]==10) {
                            output.Add(System.Text.Encoding.UTF8.GetString(partial.ToArray()).TrimEnd('\r'));
                            partial.Clear();
                        } else { partial.Add(data[i]); }
                    }
                }
            }
        } catch(System.IO.IOException) { }
        return output.ToArray();
    }
}
public static class GoopMediaHelpers {
    public static System.IO.MemoryStream MakeTone(int[] tones) {
        int rate=44100, samples=(int)(rate*.22), count=samples*tones.Length;
        var mem=new System.IO.MemoryStream();
        var w=new System.IO.BinaryWriter(mem);
        w.Write(System.Text.Encoding.ASCII.GetBytes("RIFF")); w.Write(36+2*count);
        w.Write(System.Text.Encoding.ASCII.GetBytes("WAVEfmt ")); w.Write(16);
        w.Write((short)1);w.Write((short)1);w.Write(rate);w.Write(rate*2);w.Write((short)2);w.Write((short)16);
        w.Write(System.Text.Encoding.ASCII.GetBytes("data"));w.Write(count*2);
        var rng=new System.Random();
        foreach(int freq in tones) for(int i=0;i<samples;i++) {
            double env=System.Math.Min(1,i/100.0)*System.Math.Pow(1-i/(double)samples,2);
            double burst=System.Math.Exp(-i/260.0);
            double t=i/(double)rate;
            double sample;
            if(freq>=0) {
                sample=5000*env*(System.Math.Sin(2*System.Math.PI*freq*t)+.12*System.Math.Sin(2*System.Math.PI*freq*2*t));
            } else if(freq>=-3) {
                // Two closely spaced mechanical impacts: mirror/shutter opening and return.
                double gap=freq==-2?.085:freq==-3?.045:.065;
                double noise=2*rng.NextDouble()-1;
                double a=t, b=t-gap;
                double first=System.Math.Exp(-a*120)*(9000*noise+5000*System.Math.Sin(2*System.Math.PI*850*a)+3000*System.Math.Sin(2*System.Math.PI*1820*a));
                double second=b<0?0:System.Math.Exp(-b*150)*(11000*noise+4500*System.Math.Sin(2*System.Math.PI*620*b)+2500*System.Math.Sin(2*System.Math.PI*2400*b));
                double tick=t<.012?System.Math.Exp(-t*420)*4500*System.Math.Sin(2*System.Math.PI*3200*t):0;
                sample=first+second+tick;
            } else if(freq==-4) {
                sample=11000*System.Math.Exp(-t*85)*(System.Math.Sin(2*System.Math.PI*820*t)+.35*System.Math.Sin(2*System.Math.PI*1230*t));
            } else if(freq==-5) {
                sample=10000*System.Math.Exp(-t*54)*System.Math.Sin(2*System.Math.PI*(320*t+1100*t*t));
            } else if(freq==-6) {
                sample=9000*System.Math.Exp(-t*18)*System.Math.Sin(2*System.Math.PI*(300*t+2400*t*t));
            } else {
                sample=8000*System.Math.Exp(-t*20)*System.Math.Sin(2*System.Math.PI*(1700*t-3000*t*t));
            }
            sample=System.Math.Max(-30000,System.Math.Min(30000,sample));
            w.Write((short)sample);
        }
        w.Flush();mem.Position=0;return mem;
    }
    public static int[] Peaks(string file,int bins,double duration) {
        var peaks=new int[bins];
        using(var f=new System.IO.FileStream(file,System.IO.FileMode.Open,System.IO.FileAccess.Read,System.IO.FileShare.Read)) {
            long total=System.Math.Max(f.Length/2,(long)(duration*8000));
            if(total<=0)return peaks;
            var data=new byte[32768];long pos=0;int n;
            while((n=f.Read(data,0,data.Length))>0) {
                for(int i=0;i+1<n;i+=2) {
                    int v=System.Math.Abs((int)(short)(data[i]|(data[i+1]<<8)));
                    int bin=(int)System.Math.Min(bins-1,pos*bins/total);
                    if(v>peaks[bin])peaks[bin]=v;pos++;
                }
            }
        }
        return peaks;
    }
}
public sealed class GoopClipRow : INotifyPropertyChanged {
    public string FullName {get;set;}
    public string Name {get;set;}
    public string BaseName {get;set;}
    public string Game {get;set;}
    private string title;
    public string Title {get{return title;} set{title=value; Changed("Title");}}
    public bool Favorite {get;set;}
    public double DurationSeconds {get;set;}
    public long FileBytes {get;set;}
    public System.DateTime Modified {get;set;}
    public string Tags {get;set;}
    public string SortTitle {get;set;}
    public string GameKey {get;set;}
    private string subtitle;
    public string Subtitle {get{return subtitle;} set{subtitle=value; Changed("Subtitle");}}
    public string Clock {get;set;}
    public string Group {get;set;}
    public string Jpg {get;set;}
    public string SecondsFile {get;set;}
    public string TracksFile {get;set;}
    private object thumb;
    private string detail;
    public object Thumb {get{return thumb;} set{thumb=value; Changed("Thumb");}}
    public string Detail {get{return detail;} set{detail=value; Changed("Detail");}}
    public event PropertyChangedEventHandler PropertyChanged;
    private void Changed(string name) { var h=PropertyChanged; if(h!=null) h(this,new PropertyChangedEventArgs(name)); }
}
'@
$cacheDir=Join-Path $state 'previews-v3'
[void][IO.Directory]::CreateDirectory($cacheDir)
$pending=New-Object System.Collections.Queue
$known=@{}
$previewWorker={
 param($file,$jpg,$secondsFile)
 $ErrorActionPreference='Stop'
 $ErrorActionPreference='Continue'
 $fpsRaw=& ffprobe.exe -v error -select_streams v:0 -show_entries stream=avg_frame_rate -of default=noprint_wrappers=1:nokey=1 $file 2>$null
 if($LASTEXITCODE -eq 0 -and $fpsRaw){[IO.File]::WriteAllText(($secondsFile+'.fps'),[string]($fpsRaw|Select-Object -First 1))}
 $raw=& ffprobe.exe -v error -select_streams a -show_entries format=duration:stream_tags=handler_name -of json $file 2>$null
 $probe=$null
 try{$probe=($raw -join "`n")|ConvertFrom-Json}catch{}
 if($probe){[IO.File]::WriteAllText(($secondsFile+'.tracks'),($raw -join "`n"));$raw=$probe.format.duration}else{$raw=$null}
 $duration=0.0
 if($LASTEXITCODE -eq 0 -and $raw){
   [IO.File]::WriteAllText($secondsFile,[string]$raw)
   [void][double]::TryParse([string]$raw,[Globalization.NumberStyles]::Float,[Globalization.CultureInfo]::InvariantCulture,[ref]$duration)
 }
 if(Test-Path -LiteralPath $jpg){return}
 $seek=[math]::Max(0,[math]::Min($duration*0.1,1))
 $tmp=$jpg+'.tmp.jpg'
 foreach($at in @($seek,0)){
   $position=$at.ToString('0.###',[Globalization.CultureInfo]::InvariantCulture)
   & ffmpeg.exe -nostdin -loglevel error -y -ss $position -threads 1 -i $file -map 0:v:0 -frames:v 1 -vf 'scale=320:-2' -threads 1 -f image2 $tmp 2>$null
   if($LASTEXITCODE -eq 0 -and (Test-Path -LiteralPath $tmp)){
     Move-Item -LiteralPath $tmp -Destination $jpg -Force
     break
   }
 }
}
function readPreview($path){
 if(!(Test-Path -LiteralPath $path)){return}
 try{
   $bitmap=New-Object Windows.Media.Imaging.BitmapImage
   $bitmap.BeginInit()
   $bitmap.CacheOption=[Windows.Media.Imaging.BitmapCacheOption]::OnLoad
   $stream=[IO.File]::OpenRead($path)
   $bitmap.StreamSource=$stream
   try{$bitmap.EndInit()}finally{$stream.Dispose()}
   $bitmap.Freeze()
   return $bitmap
 }catch{}
}
function updatePreview($row){
 $custom=$row.Jpg+'.custom.jpg'
 $row.Thumb=if(Test-Path -LiteralPath $custom){readPreview $custom}else{readPreview $row.Jpg}
 if(Test-Path -LiteralPath $row.SecondsFile){
 $n=0.0
 if([double]::TryParse([IO.File]::ReadAllText($row.SecondsFile),[Globalization.NumberStyles]::Float,[Globalization.CultureInfo]::InvariantCulture,[ref]$n)){
 if($row -is [GoopClipRow]){$row.DurationSeconds=$n}
 $row.Detail=('{0}   {1}:{2:00}' -f $row.Clock,[math]::Floor($n/60),([int][math]::Floor($n)%60))
 }}
}
function pumpPreviews {
 if($script:worker){
 if(!$script:async.IsCompleted){return}
 try{$null=$script:worker.EndInvoke($script:async)}catch{}finally{$script:worker.Dispose();$script:worker=$null}
 updatePreview $script:inFlight
 if($prefs.LibrarySort -in 'Longest first','Shortest first'){$script:signature=$null}
 if($script:inFlight.FullName -eq $script:exported){$ExportPreview.Source=$script:inFlight.Thumb}
 if($Library.SelectedItem.FullName -eq $script:inFlight.FullName){updateMixer $Library.SelectedItem}

 }
 if($pending.Count -gt 0 -and !$script:quit ){
 $script:inFlight=$pending.Dequeue()
 $script:worker=[PowerShell]::Create()
 $null=$script:worker.AddScript($previewWorker.ToString()).AddArgument($inFlight.FullName).AddArgument($inFlight.Jpg).AddArgument($inFlight.SecondsFile)
 $script:async=$worker.BeginInvoke()
 }
}
function refresh {
 $prev=$Library.SelectedItem.FullName
 $previousPaths=@($Library.SelectedItems|ForEach-Object {$_.FullName})
 $items=@(Get-ChildItem -LiteralPath $prefs.Folder -Filter '*.mp4' -File -ErrorAction SilentlyContinue|Where-Object {$_.Name -notlike '*.tmp.mp4'}|Sort-Object LastWriteTime -Descending)
 $sig=(([datetime]::Today).Ticks.ToString()+'|'+($items.FullName -join '|'))
 if($sig -eq $script:signature){return}
 $script:signature=$sig
 $rows=@(foreach($f in $items){
 $key="$($f.FullName)|$($f.Length)|$($f.LastWriteTimeUtc.Ticks)"
 if(!$known.ContainsKey($key)){
 $hash=[Security.Cryptography.SHA256]::Create()
 try{$id=[BitConverter]::ToString($hash.ComputeHash([Text.Encoding]::UTF8.GetBytes($key))).Replace('-','')}finally{$hash.Dispose()}
 $game=$f.BaseName -replace '-clip-\d+-\d+.*$','' -replace '^clip-\d+-\d+.*$','Gameplay'
 $game=$game -replace '\.exe$',''
 $gameKey=$game
 if($f.BaseName -match '-trim-[a-f0-9]+$'){$game+=' (trim)'}
 $clock=$f.LastWriteTime.ToString('t')
 $row=New-Object GoopClipRow
 $row.FullName=$f.FullName;$row.Name=$f.Name;$row.BaseName=$f.BaseName;$row.Game=$game;$row.GameKey=$gameKey;$row.Clock=$clock;$row.Detail=$clock;$row.Group=''
 $row.Jpg=Join-Path $cacheDir "$id.jpg";$row.SecondsFile=Join-Path $cacheDir "$id.duration";$row.TracksFile=$row.SecondsFile+'.tracks'
 updatePreview $row
 $known[$key]=$row
 if(!$row.Thumb -or !(Test-Path -LiteralPath $row.SecondsFile) -or !(Test-Path -LiteralPath $row.TracksFile) -or !(Test-Path -LiteralPath ($row.SecondsFile+'.fps'))){$pending.Enqueue($row)}
 }
 $row=$known[$key];$row.FileBytes=$f.Length;$row.Modified=$f.LastWriteTime
 $meta=$script:clipMetadata[$f.FullName]
 $row.Favorite=($null -ne $meta -and [bool]$meta.Favorite)
 $title=if($meta -and $meta.Title){[string]$meta.Title}else{$row.Game}
 $row.SortTitle=$title;$row.Tags=if($meta -and $meta.PSObject.Properties['Tags']){(@($meta.Tags) -join ', ')}else{''}
 $row.Subtitle=(@(if($meta -and $meta.Title){$row.GameKey};if($row.Tags){$row.Tags}) -join ' | ')
 $row.Title=if($row.Favorite){[string][char]0x2605+' '+$title}else{$title}
 $row.Group=if($f.LastWriteTime.Date -eq [datetime]::Today){'Today'}elseif($f.LastWriteTime.Date -eq [datetime]::Today.AddDays(-1)){'Yesterday'}else{$f.LastWriteTime.ToString('MMM d, yyyy')}
 $row
 })
 if((!$w.IsVisible -or $w.WindowState -eq 'Minimized') -and !$SmokeTest){$script:signature=$null;return}
 $games=@('All games')+@($rows|ForEach-Object {$_.GameKey}|Sort-Object -Unique)
 if($games -notcontains $script:selectedGame){$script:selectedGame='All games'}
 $GameFilter.Content="$($script:selectedGame)  v"
 $menuFilter=New-Object Windows.Controls.ContextMenu
 $menuFilter.Background=$w.Resources['Panel'];$menuFilter.Foreground=$w.Resources['Text']
 foreach($gameName in $games){
   $item=New-Object Windows.Controls.MenuItem
   $item.Header=$gameName;$item.Tag=$gameName;$item.Foreground=$w.Resources['Text'];$item.Padding='12,8'
   $item.Add_Click({param($sender,$e) $script:selectedGame=[string]$sender.Tag;$script:signature=$null;refresh})
   [void]$menuFilter.Items.Add($item)
 }
 $GameFilter.ContextMenu=$menuFilter
 if($script:selectedGame -ne 'All games'){$rows=@($rows|Where-Object GameKey -eq $script:selectedGame)}
 if($script:favoritesOnly){$rows=@($rows|Where-Object Favorite)}
 $tags=@('All tags')+@($rows|ForEach-Object {$_.Tags -split ',\s*'}|Where-Object {$_}|Sort-Object -Unique)
 $tag=[string]$TagFilter.SelectedItem;if($tag -notin $tags){$tag='All tags'}
 $script:refreshingTags=$true;try{$TagFilter.Items.Clear();options $TagFilter $tags $tag}finally{$script:refreshingTags=$false}
 if($tag -ne 'All tags'){$rows=@($rows|Where-Object {$tag -in ($_.Tags -split ',\s*')})}
 $query=$ClipSearch.Text.Trim();if($query){$rows=@($rows|Where-Object {$_.Title.IndexOf($query,[StringComparison]::OrdinalIgnoreCase) -ge 0 -or $_.GameKey.IndexOf($query,[StringComparison]::OrdinalIgnoreCase) -ge 0 -or $_.Tags.IndexOf($query,[StringComparison]::OrdinalIgnoreCase) -ge 0})}
 $order=[string]$prefs.LibrarySort
 $rows=@(switch($order){'Oldest first'{$rows|Sort-Object Modified} 'Longest first'{$rows|Sort-Object DurationSeconds -Descending} 'Shortest first'{$rows|Sort-Object DurationSeconds} 'Largest first'{$rows|Sort-Object FileBytes -Descending} 'Smallest first'{$rows|Sort-Object FileBytes} 'Name A-Z'{$rows|Sort-Object SortTitle,Modified} 'Game A-Z'{$rows|Sort-Object GameKey,SortTitle} default{$rows|Sort-Object Modified -Descending}})
 $SortHint.Text=if($order -in 'Newest first','Oldest first'){"$order - grouped by date"}else{$order}
 $script:restoringSelection=$true
 try{$Library.ItemsSource=$rows
 $view=[Windows.Data.CollectionViewSource]::GetDefaultView($rows)
 if($view){$view.GroupDescriptions.Clear();if($order -in 'Newest first','Oldest first'){$view.GroupDescriptions.Add([Windows.Data.PropertyGroupDescription]::new('Group'))}}
 $chosen=$rows|Where-Object FullName -eq $prev|Select-Object -First 1
 if(!$chosen){$chosen=$rows|Where-Object {$previousPaths -contains $_.FullName}|Select-Object -First 1}
 if($chosen){$Library.SelectedItem=$chosen}elseif($rows.Count){$Library.SelectedIndex=0}else{closeLiveMix;$script:activeClip='';$script:mixPending=$null;$Player.Close();$Player.Source=$null;$ClipTitle.Text='Select a clip';$ClipGame.Text='';$FavoriteClip.IsEnabled=$false;$RenameClip.IsEnabled=$false;$EditTags.IsEnabled=$false;$BookmarkList.IsEnabled=$false;$FavoriteClip.Content=([string][char]0x2606+' Favorite');$Timeline.IsEnabled=$false;$script:length=$script:begin=$script:end=$script:point=0;$script:wavePending=$null;$script:waveCursors=@();$script:activeWavePeaks=@();$Waveforms.Children.Clear();drawTimeline}
 foreach($row in $rows){if($previousPaths -contains $row.FullName -and !$Library.SelectedItems.Contains($row)){[void]$Library.SelectedItems.Add($row)}}
 }finally{$script:restoringSelection=$false}
 updateSelection
}
$script:selectedGame='All games'
$script:favoritesOnly=$false
$sortChoices=@('Newest first','Oldest first','Longest first','Shortest first','Largest first','Smallest first','Name A-Z','Game A-Z')
if($prefs.LibrarySort -notin $sortChoices){$prefs.LibrarySort='Newest first'}
options $LibrarySort $sortChoices $prefs.LibrarySort
options $TagFilter @('All tags') 'All tags'
$LibrarySort.Add_SelectionChanged({if($LibrarySort.SelectedItem){$prefs.LibrarySort=[string]$LibrarySort.SelectedItem;persistLibrarySort;$script:signature=$null;refresh}})
$TagFilter.Add_SelectionChanged({if(!$script:refreshingTags){$script:signature=$null;refresh}})
function persistLibrarySort {
 if($SmokeTest){return}
 try{
  # Only change the persisted library sort; do not save unsaved capture controls.
  $saved=if(Test-Path -LiteralPath $config){Get-Content -LiteralPath $config -Raw|ConvertFrom-Json}else{[pscustomobject]($prefs.Clone())}
  $saved|Add-Member -NotePropertyName LibrarySort -NotePropertyValue $prefs.LibrarySort -Force
  $tmp=$config+'.tmp';$saved|ConvertTo-Json|Set-Content -LiteralPath $tmp -Encoding UTF8;Move-Item -LiteralPath $tmp -Destination $config -Force
 }catch{Write-Warning $_.Exception.Message}
}
$ClipSearch.Add_TextChanged({$script:signature=$null;refresh})
$FavoritesFilter.Add_Click({$script:favoritesOnly=!$script:favoritesOnly;$FavoritesFilter.Content=if($script:favoritesOnly){([string][char]0x2605+' Favorites only')}else{([string][char]0x2606+' Show favorites')};$script:signature=$null;refresh})
$GameFilter.Add_Click({$GameFilter.ContextMenu.PlacementTarget=$GameFilter;$GameFilter.ContextMenu.Placement='Bottom';$GameFilter.ContextMenu.IsOpen=$true})
$FindDuplicates.Add_Click({guard {
 if($script:duplicateWorker){return}
 $FindDuplicates.IsEnabled=$false;$FindDuplicates.Content='Scanning duplicates...'
 $script:duplicateWorker=[PowerShell]::Create()
 $null=$script:duplicateWorker.AddScript({
  param($folder)
  $files=@(Get-ChildItem -LiteralPath $folder -File -Filter '*.mp4' -ErrorAction SilentlyContinue|Where-Object {$_.Name -notlike '*.tmp.mp4'})
  foreach($size in @($files|Group-Object Length|Where-Object Count -gt 1)){
   $hashes=@(foreach($file in $size.Group){
    try{$hash=(Get-FileHash -LiteralPath $file.FullName -Algorithm SHA256 -ErrorAction Stop).Hash;[pscustomobject]@{Path=$file.FullName;Name=$file.Name;Hash=$hash;Modified=$file.LastWriteTime}}catch{}
   })
   foreach($group in @($hashes|Group-Object Hash|Where-Object Count -gt 1)){[pscustomobject]@{Files=@($group.Group|Sort-Object Modified,Path)}}
  }
 }).AddArgument($prefs.Folder)
 $script:duplicateAsync=$script:duplicateWorker.BeginInvoke()
}})
function pumpDuplicateScan {
 if(!$script:duplicateWorker -or !$script:duplicateAsync.IsCompleted){return}
 try{$groups=@($script:duplicateWorker.EndInvoke($script:duplicateAsync))}
 finally{$script:duplicateWorker.Dispose();$script:duplicateWorker=$null;$FindDuplicates.IsEnabled=$true;$FindDuplicates.Content='Find duplicates'}
 if(!$groups.Count){[void](showAppMessage 'No byte-identical clips found.' 'Duplicate scan');return}
 $lines=@();$extras=@()
 foreach($group in $groups){
  $files=@($group.Files)
  $favorites=@($files|Where-Object {$m=$script:clipMetadata[$_.Path];$m -and $m.Favorite})
  $keep=if($favorites.Count){$favorites[0]}else{$files[0]}
  $lines+="Keep: $($keep.Name)"
  foreach($file in $files){
   if($file.Path -eq $keep.Path){continue}
   $m=$script:clipMetadata[$file.Path]
   if($m -and $m.Favorite){$lines+="Protected favorite: $($file.Name)";continue}
   $lines+="Extra: $($file.Name)";$extras+=$file.Path
  }
  $lines+=''
 }
 $message="Found $($groups.Count) matching group(s). No files have been deleted. Favorites are protected.`n`n"+($lines -join "`n")
 if(!$extras.Count){[void](showAppMessage $message 'Duplicate scan');return}
 if((showAppMessage ($message+"`nSelect the extra copies in your library for review? You must delete them manually.") 'Duplicate scan' -Confirm) -ne 'Yes'){return}
 $script:selectedGame='All games';$script:favoritesOnly=$false;$FavoritesFilter.Content=([string][char]0x2606+' Show favorites');$ClipSearch.Text='';$TagFilter.SelectedItem='All tags';$script:signature=$null;refresh
 $script:restoringSelection=$true
 try{$Library.SelectedItems.Clear();foreach($row in $Library.Items){if($row.FullName -in $extras){[void]$Library.SelectedItems.Add($row)}}}finally{$script:restoringSelection=$false}
 updateSelection;$JobStatus.Text='Extra duplicate copies selected. Review before deleting.'
}
function guard([scriptblock]$action){try{& $action}catch{$JobStatus.Text=$_.Exception.Message;[void](showAppMessage $_.Exception.Message)}}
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
 if($task.Tag -eq 'Replay' -and $env:GOOPCLIP_AUTO_AUDIO){
   try{
     $report=@('Auto audio replay diagnostics')
     $report+=@(Get-Content -LiteralPath $task.Out -ErrorAction SilentlyContinue |
       Where-Object {$_ -match '^(Auto audio|Audio peak|Clip hotkey received)'} | Select-Object -Last 120)
     $report+=@(Get-Content -LiteralPath $task.Err -ErrorAction SilentlyContinue |
       Where-Object {$_ -match '^(Auto audio|Application audio)'} | Select-Object -Last 20)
     $report|Set-Content -LiteralPath (Join-Path $state 'last-auto-audio.log') -Encoding UTF8
   }catch{}
 }
 if(!$code){Remove-Item -LiteralPath $task.Out,$task.Err -ErrorAction SilentlyContinue}
 $task.Process.Dispose()
 if($code){throw "$($task.Tag) failed. $message (log: $($task.Err))"}
}
# Collect only on request, outside the UI thread. Probes briefly use the GPU
# and are skipped while replay or an export is active.
$Diagnostics.Add_Click({
 if($script:diagWorker){return}
 $Diagnostics.IsEnabled=$false;$Diagnostics.Content='Checking...'
 $script:diagWorker=[PowerShell]::Create()
 $null=$script:diagWorker.AddScript({
 param($enginePath,$clipFolder,$uiPid,$capturePid,$busy,$encoder,$version)
 $ErrorActionPreference='Continue'
 $lines=@("GoopClip diagnostics - $(Get-Date -Format s)","GoopClip version: $version","Selected encoder: $encoder")
 try{
   $os=Get-CimInstance Win32_OperatingSystem -ErrorAction Stop
   $lines+="Windows: $($os.Caption) ($($os.BuildNumber))"
   $lines+="RAM: $([math]::Round($os.TotalVisibleMemorySize/1MB,1)) GB total"
   $lines+=@(Get-CimInstance Win32_VideoController -ErrorAction Stop|ForEach-Object {"GPU: $($_.Name) | driver $($_.DriverVersion)"})
 }catch{$lines+="Hardware details unavailable: $($_.Exception.Message)"}
 try{
   $drive=New-Object IO.DriveInfo([IO.Path]::GetPathRoot($clipFolder))
   $lines+="Clip drive free: $([math]::Round($drive.AvailableFreeSpace/1GB,2)) GB"
 }catch{$lines+='Clip drive free: unavailable'}
 try{
   $ids=@($uiPid)
   if($capturePid){$ids+=@($capturePid);$ids+=@(Get-CimInstance Win32_Process -Filter ("ParentProcessId="+$capturePid)|ForEach-Object {$_.ProcessId})}
   $first=@{};foreach($p in @(Get-Process -Id $ids -ErrorAction SilentlyContinue)){$first[$p.Id]=$p.TotalProcessorTime.TotalSeconds}
   $watch=[Diagnostics.Stopwatch]::StartNew();Start-Sleep -Milliseconds 750
   foreach($p in @(Get-Process -Id $ids -ErrorAction SilentlyContinue)){
     if($first.ContainsKey($p.Id)){
       $cpu=100*($p.TotalProcessorTime.TotalSeconds-$first[$p.Id])/($watch.Elapsed.TotalSeconds*[Environment]::ProcessorCount)
       $lines+=('{0} ({1}): CPU {2:N1}% | working set {3:N1} MB' -f $p.ProcessName,$p.Id,$cpu,($p.WorkingSet64/1MB))
     }
   }
 }catch{$lines+='Process statistics unavailable'}
 try{
   $gpu=@(Get-CimInstance Win32_PerfFormattedData_GPUPerformanceCounters_GPUEngine -ErrorAction Stop|Where-Object {$_.Name -match '^pid_(\d+)_' -and $ids -contains [int]$Matches[1] -and $_.UtilizationPercentage -gt 0})
   foreach($group in @($gpu|Group-Object {($_.Name -split 'engtype_',2)[-1]})){
     $peak=($group.Group|Measure-Object UtilizationPercentage -Maximum).Maximum
     $lines+="GPU engine $($group.Name): peak reported busy $peak%"
   }
   if(!$gpu.Count){$lines+='GPU engine activity: no active GoopClip engines reported in sample'}
 }catch{$lines+='GPU engine counters unavailable'}
 if($busy){$lines+='Encoder test skipped during capture/export. Stop replay and retry.'}else{
   $lines+='Encoder initialization test (synthetic video; not a gameplay benchmark):'
   $probe=@(& $enginePath encoder-probe 2>$null)
   $lines+=$probe
   $recommended=@('h264_nvenc','h264_amf','h264_qsv','libx264')|Where-Object {$probe -contains "$_|available"}|Select-Object -First 1
   if($recommended){$lines+="Suggested encoder: $recommended (start with 720p/30 FPS for untested hardware)"}else{$lines+='No tested encoder could initialize.'}
 }
 $lines
 }).AddArgument($engine).AddArgument($prefs.Folder).AddArgument($PID).AddArgument($(if($script:rec){$script:rec.Process.Id}else{0})).AddArgument([bool]($script:rec -or $script:jobTask)).AddArgument($prefs.Encoder).AddArgument($appVersion)
 $script:diagAsync=$script:diagWorker.BeginInvoke()
})
function pumpDiagnostics {
 if(!$script:diagWorker -or !$script:diagAsync.IsCompleted){return}
 try{
   $report=($script:diagWorker.EndInvoke($script:diagAsync) -join [Environment]::NewLine)
   $report+="`n`nLive capture metrics:`n$($script:replayMetrics)`n$($script:encoderMetrics)"
   $report|Set-Content -LiteralPath (Join-Path $state 'diagnostics.log') -Encoding UTF8
   # Non-modal report permits stopping replay and repeating diagnostics.
   if($script:diagWindow){$script:diagWindow.Close()}
   $dialog=New-Object Windows.Window
 themeDialog $dialog
   $dialog.Title='GoopClip diagnostics';$dialog.Owner=$w
   $dialog.Width=660;$dialog.Height=480;$dialog.MinWidth=420;$dialog.MinHeight=260
   $dialog.WindowStartupLocation='CenterOwner'
   $dialog.Background=$w.Resources['Panel'];$dialog.Foreground=$w.Resources['Text']
   $layout=New-Object Windows.Controls.DockPanel;$layout.Margin='16'
   $buttons=New-Object Windows.Controls.StackPanel;$buttons.Orientation='Horizontal';$buttons.HorizontalAlignment='Right'
   [Windows.Controls.DockPanel]::SetDock($buttons,'Bottom')
   $copy=New-Object Windows.Controls.Button;$copy.Content='Copy report';$copy.Padding='16,8';$copy.Margin='4'
   $close=New-Object Windows.Controls.Button;$close.Content='Close';$close.Padding='16,8';$close.Margin='4'
   $box=New-Object Windows.Controls.TextBox;$box.Text=$report;$box.IsReadOnly=$true;$box.AcceptsReturn=$true
   $box.TextWrapping='Wrap';$box.VerticalScrollBarVisibility='Auto';$box.Padding='10'
   $box.FontFamily='Consolas';$box.Background=$w.Resources['Surface'];$box.Foreground=$w.Resources['Text']
   $copy.Tag=$box
   $copy.Add_Click({param($sender,$e) try{[Windows.Clipboard]::SetText($sender.Tag.Text);$sender.Content='Copied!'}catch{$sender.Content='Copy failed - select text manually'}})
   $close.Tag=$dialog;$close.Add_Click({param($sender,$e) $sender.Tag.Close()})
   [void]$buttons.Children.Add($copy);[void]$buttons.Children.Add($close)
   [void]$layout.Children.Add($buttons);[void]$layout.Children.Add($box)
   $dialog.Content=$layout;$script:diagWindow=$dialog
   $dialog.Add_Closed({$script:diagWindow=$null})
   $dialog.Show()
 }finally{$script:diagWorker.Dispose();$script:diagWorker=$null;$Diagnostics.IsEnabled=$true;$Diagnostics.Content='Diagnostics'}
}
function resolveAudioApp($name,$sessions,$requireSession){
 if($name -and $name -notmatch '\.exe$'){$name+='.exe'}
 if($name -notmatch '^[a-zA-Z0-9_. -]+\.exe$'){throw 'Choose an executable name from Find running audio apps.'}
 $matchesApp=@(Get-CimInstance Win32_Process -Filter ("Name='"+$name+"'"))
 if(!$matchesApp.Count){throw "Start $name before starting replay."}
 $ids=@($matchesApp|ForEach-Object {$_.ProcessId})
 $active=@($sessions|Where-Object {$ids -contains $_.Id}|Sort-Object Id -Unique)
 if($requireSession -and $active.Count -eq 1){return $active[0].Id}
 $roots=@($matchesApp|Where-Object {$ids -notcontains $_.ParentProcessId})
 if($roots.Count -ne 1){throw "Multiple independent instances of $name; choose the actual audio process from the list."}
 if($requireSession -and !$active.Count){throw "No active audio session for $name. Play sound and choose its actual executable from Find running audio apps."}
 return $roots[0].ProcessId
}
function startReplay([switch]$Automatic) {
 if($script:rec){return}
 $script:replayMetrics='';$script:encoderMetrics='';$Status.ToolTip=$null
 if($Automatic -and $script:settingsDirty){return}
 if($script:diagWorker -or $script:recoveryTask -or ($script:updateMode -eq 'Install' -and $script:updateWorker)){throw 'Wait for diagnostics, recovery, or update verification before starting replay.'}
 if(!$Automatic){$script:replayRetries=0;$script:replayRetryAt=$null;if(!(flushSettingsSave)){throw 'Correct the invalid settings before starting replay.'};saveSettings}
 validateReplayShortcuts $prefs.Hotkey $prefs.ExtraHotkeys $prefs.PostRoll
 validateRecordShortcut $prefs
 $capture=effectiveCapture
 $env:GOOPCLIP_GAME_HWND=$null
 $env:GOOPCLIP_GAME_EXE=$null;$env:GOOPCLIP_GAME_PID=$null;$env:GOOPCLIP_GAME_PATH=$null
 $game=detectedGame
 if($game){$env:GOOPCLIP_GAME_EXE=$game.ProcessName;$env:GOOPCLIP_GAME_PID=[string]$game.Id;try{$env:GOOPCLIP_GAME_PATH=$game.Path}catch{}}
 if($capture.CaptureMode -ne 'Monitor'){
  if(!$game -or $game.MainWindowHandle -eq 0){throw 'Start a listed game before starting game-window capture.'}
  $env:GOOPCLIP_GAME_HWND=[string]($game.MainWindowHandle.ToInt64())
 }
 $env:GOOPCLIP_GAME_APPS=$prefs.GameApps+','+($script:gameProfiles.Keys -join ',')
 $script:activeMonitor=[int]$capture.Monitor
 $script:manualStopped=$false
 $script:activeCaptureSeconds=$capture.Seconds
 $env:GOOPCLIP_RECORD_HOTKEY=$prefs.RecordHotkey
 $script:recordPath=Join-Path $state ('record-'+[guid]::NewGuid());$env:GOOPCLIP_RECORD_FILE=$script:recordPath
 $env:GOOPCLIP_EXTRA_HOTKEYS=$prefs.ExtraHotkeys
 $env:GOOPCLIP_POST_ROLL=$prefs.PostRoll
 $env:GOOPCLIP_EXCLUDE_PID=$null
 $env:GOOPCLIP_AUDIO_TRACKS=$null
 $env:GOOPCLIP_SPLIT_APP=$null
 $env:GOOPCLIP_AUTO_AUDIO=$null
 if($capture.AudioMode -eq 'Auto separate active apps'){$env:GOOPCLIP_AUTO_AUDIO='1'}elseif($capture.AudioMode -ne 'System audio'){
   $sessions=@(getAudioSessions)
   if($capture.AudioMode -eq 'Exclude one app'){
     $env:GOOPCLIP_EXCLUDE_PID=[string](resolveAudioApp $capture.AudioExclude $sessions $false)
   }else{
     $apps=@($capture.AudioTracks.Split(',')|ForEach-Object {$_.Trim()}|Where-Object {$_}|Sort-Object -Unique)
   $apps=@($apps)
     if(!$apps.Count -or $apps.Count -gt 4){throw 'Choose one to four running audio applications.'}
     if($capture.AudioMode -eq 'Separate one app' -and $apps.Count -ne 1){throw 'Choose exactly one app to separate from the rest of the system mix.'}
     $targets=@(foreach($app in $apps){$target=resolveAudioApp $app $sessions $true;$exeName=if($app -match '\.exe$'){$app}else{$app+'.exe'};"${target}:$exeName"})
     if($capture.AudioMode -eq 'Separate one app'){$env:GOOPCLIP_SPLIT_APP=$targets[0]}else{$env:GOOPCLIP_AUDIO_TRACKS=$targets -join ';'}
   }
 }
 $env:GOOPCLIP_MIC=if($capture.Mic){$capture.Mic}else{$null}
 $env:GOOPCLIP_OUTPUT_DEVICE=if($capture.Playback){$capture.Playback}else{$null}
 $env:GOOPCLIP_ENCODER=$capture.Encoder
 $env:GOOPCLIP_MIC_DENOISE=if($capture.MicNoise -ne 'Off'){$capture.MicNoise.ToLowerInvariant()}else{$null}
 $env:GOOPCLIP_STORAGE_GB=$prefs.StorageGB
 $env:GOOPCLIP_OWNER_PID=[string]$PID
 $env:GOOPCLIP_CAPTURE_FPS='240'
 $script:stopPath=Join-Path $state ("stop-"+[guid]::NewGuid());$env:GOOPCLIP_STOP_FILE=$stopPath
 startupMark 'Starting replay engine'
 $script:rec=launch $engine @('replay',$prefs.Folder,$capture.Height,$capture.Fps,$capture.Mbps,$capture.Seconds,$prefs.Hotkey,$capture.Monitor) 'Replay'
 $script:replayStartedAt=[datetime]::Now;$script:replayLog=New-Object GoopReplayLog;$tray.Text='GoopClip - Starting replay';$Toggle.Content='Stop replay';$Status.Text="Starting replay  |  $($prefs.Hotkey) saves a clip";$Fields.IsEnabled=$false
}
function stopReplay {$script:manualStopped=$true;$script:replayRetryAt=$null;if($script:rec){[IO.File]::WriteAllText($script:stopPath,'stop');$Status.Text='Stopping replay and finishing saves';$Toggle.IsEnabled=$false}}
$Toggle.Add_Click({guard {if($script:rec){stopReplay}else{startReplay}}})
function toggleManualRecording {
 if(!$script:rec){startReplay}
 if(!$script:rec -or !$Toggle.IsEnabled){return}
 if($script:recordPath -and !(Test-Path -LiteralPath $script:recordPath)){[IO.File]::WriteAllText($script:recordPath,'toggle')}
}
$ManualRecord.Add_Click({guard {toggleManualRecording}})
function applyStartup {
 $launcher=Join-Path $root 'GoopClip.exe'
 $key='HKCU:\Software\Microsoft\Windows\CurrentVersion\Run'
 if($prefs.Startup -eq 'On'){
   if(!(Test-Path -LiteralPath $launcher)){throw 'Windows startup requires the packaged GoopClip executable.'}
   [void](New-ItemProperty -Path $key -Name 'GoopClip' -Value ('"'+$launcher+'" --startup') -PropertyType String -Force)
 }else{Remove-ItemProperty -Path $key -Name 'GoopClip' -ErrorAction SilentlyContinue}
}
$settingsSaveTimer=New-Object Windows.Threading.DispatcherTimer;$settingsSaveTimer.Interval=[timespan]::FromMilliseconds(500)
$script:settingsDirty=$false
function queueSettingsSave {
 if($script:rec -or $SmokeTest){return}
 $script:settingsDirty=$true;$settingsSaveStatus.Text='Saving settings...';$settingsSaveTimer.Stop();$settingsSaveTimer.Start()
}
function flushSettingsSave {
 $settingsSaveTimer.Stop()
 if(!$script:settingsDirty){return $true}
 if($script:rec){return $false}
 try{
  $oldStartup=$prefs.Startup;$oldAuto=$prefs.ReplayAuto;$oldGames=$prefs.GameApps;$oldFolder=$prefs.Folder;$oldCleanup=$prefs.Cleanup
  if($oldCleanup -ne 'On' -and $fieldsMap.Cleanup.SelectedItem -eq 'On'){
   if((showAppMessage 'Enable automatic recycling of old non-favorited clips? This runs only when replay is stopped. Recordings, exports and recovery files are excluded.' 'Automatic cleanup' -Confirm) -ne 'Yes'){$fieldsMap.Cleanup.SelectedItem='Off'}
  }
  saveSettings
  if($oldStartup -ne $prefs.Startup){applyStartup}
  if($oldAuto -ne $prefs.ReplayAuto -or $oldGames -ne $prefs.GameApps){$script:manualStopped=$false;$script:autoLaunchDone=$false;$script:autoGameAttempted=$false}
  paint
  if($oldFolder -ne $prefs.Folder){$script:signature=$null;refresh}
  $script:settingsDirty=$false;$settingsSaveStatus.Text='Settings saved automatically'
  return $true
 }catch{$settingsSaveStatus.Text="Not saved: $($_.Exception.Message)";return $false}
}
$settingsSaveTimer.Add_Tick({[void](flushSettingsSave)})
foreach($control in $fieldsMap.Values){
 if($control -is [Windows.Controls.TextBox]){$control.Add_TextChanged({queueSettingsSave})}
 elseif($control -is [Windows.Controls.ComboBox]){
  $control.Add_SelectionChanged({queueSettingsSave})
  if($control.IsEditable){$control.Add_LostKeyboardFocus({queueSettingsSave})}
 }
}
$customDuration.Add_TextChanged({queueSettingsSave})
$script:length=0.0
$script:begin=0.0
$script:end=0.0
$script:point=0.0
$script:editorZoom=1;$script:trimUndo=New-Object Collections.Stack;$script:trimRedo=New-Object Collections.Stack;$script:marks=@();$script:isFullscreen=$false
$script:dragMode=''
function resizeEditorTimeline {
 $width=$TimelineScroll.ActualWidth
 if($width -gt 0 -and ![double]::IsInfinity($width)){
  $target=[math]::Max(20,$width*$(if($script:isFullscreen){1}else{$script:editorZoom}))
  if([double]::IsNaN($TimelineHost.Width) -or [math]::Abs($TimelineHost.Width-$target) -gt .5){$TimelineHost.Width=$target}
 }
}
function setEditorZoom([double]$value,[double]$anchor=-1,[double]$viewportX=-1){
 if(!$Timeline.IsEnabled -or $script:isFullscreen -or $script:dragMode){return}
 $script:editorZoom=[math]::Round([math]::Max(1.0,[math]::Min(8.0,$value)),1)
 $ZoomReset.Content=$script:editorZoom.ToString("0.#",[Globalization.CultureInfo]::InvariantCulture)+"x"
 resizeEditorTimeline
 $TimelineScroll.UpdateLayout()
 $fraction=if($anchor -ge 0){$anchor}else{if($script:length -gt 0){$script:point/$script:length}else{0}}
 $screenX=if($viewportX -ge 0){$viewportX}else{$TimelineScroll.ViewportWidth/2}
 $TimelineScroll.ScrollToHorizontalOffset([math]::Max(0,7+$fraction*[math]::Max(1,$TimelineHost.Width-14)-$screenX))
}
function redrawBookmarks {
 $BookmarkMarks.Children.Clear()
 if($script:isFullscreen -or $script:length -le 0){return}
 $span=[math]::Max(1,$Timeline.ActualWidth-14)
 foreach($mark in $script:marks){
  $line=New-Object Windows.Controls.Border;$line.Width=2;$line.Height=[math]::Max(24,$Timeline.ActualHeight);$line.Background='Gold';$line.Opacity=.8
  [Windows.Controls.Canvas]::SetLeft($line,7+$span*[double]$mark.Time/$script:length);[void]$BookmarkMarks.Children.Add($line)
 }
}
function drawTimeline {
 $span=[math]::Max(1.0,$Timeline.ActualWidth-14.0)
 $scale=if($script:length -gt 0){$span/$script:length}else{0}
 $left=7+$script:begin*$scale
 $right=7+$script:end*$scale
 [Windows.Controls.Canvas]::SetLeft($Rail,7)
 $Rail.Width=$span
 [Windows.Controls.Canvas]::SetTop($Rail,([math]::Max(0,($Timeline.ActualHeight-4)/2)))
 $h=[math]::Max(24,$Timeline.ActualHeight)
 $Selection.Height=$h;$Cursor.Height=$h;$InHandle.Height=$h;$OutHandle.Height=$h
 $Rail.Visibility=if(($Waveforms.Children.Count -or $Filmstrip.Children.Count) -and !$script:isFullscreen){'Collapsed'}else{'Visible'}
 [Windows.Controls.Canvas]::SetLeft($Selection,$left)
 $Selection.Width=[math]::Max(0,$right-$left)
 $Selection.Visibility=if($script:isFullscreen){'Collapsed'}else{'Visible'}
 [Windows.Controls.Canvas]::SetLeft($InHandle,$left-7)
 [Windows.Controls.Canvas]::SetLeft($OutHandle,$right-7)
 [Windows.Controls.Canvas]::SetLeft($Cursor,2+$script:point*$scale)
 foreach($cursorInfo in @($script:waveCursors)){
  if($cursorInfo -and $cursorInfo.Grid.ActualWidth -gt 0){
   $fraction=if($script:length -gt 0){[math]::Min(1.0,[math]::Max(0.0,$script:point/$script:length))}else{0}
   $cursorInfo.Cursor.Margin=[Windows.Thickness]::new(($fraction*[math]::Max(0,$cursorInfo.Grid.ActualWidth-1)),0,0,0)
  }
 }
 $Range.Text=if($script:isFullscreen){('{0:N2} / {1:N2} s' -f $script:point,$script:length)}else{('Position {0:N2} s     |     Selection {1:N2} - {2:N2} s     ({3:N2} s)' -f $script:point,$script:begin,$script:end,($script:end-$script:begin))}
}
function moveMarker($eventData){
 $x=$eventData.GetPosition($Timeline).X-$script:dragOffset
 $fraction=[math]::Max(0.0,[math]::Min(1.0,($x-7)/[math]::Max(1.0,$Timeline.ActualWidth-14)))
 $at=$fraction*$script:length
 switch($script:dragMode){
 'start' {$script:begin=[math]::Min($at,[math]::Max(0.0,$script:end-0.01))}
 'end' {$script:end=[math]::Max($at,[math]::Min($script:length,$script:begin+0.01))}
 'seek' {$script:point=$at}
 }
 drawTimeline
}
$Timeline.Add_SizeChanged({drawTimeline;redrawBookmarks})
$TimelineScroll.Add_SizeChanged({resizeEditorTimeline})
$TimelineScroll.Add_ScrollChanged({param($sender,$e) if($e.ViewportWidthChange -ne 0){resizeEditorTimeline}})
$ZoomIn.Add_Click({guard {setEditorZoom ($script:editorZoom+1)}})
$ZoomOut.Add_Click({guard {setEditorZoom ($script:editorZoom-1)}})
$ZoomReset.Add_Click({guard {setEditorZoom 1}})
$Timeline.Add_PreviewMouseWheel({param($sender,$e)
 if(!$Timeline.IsEnabled -or $script:isFullscreen -or $script:dragMode){return}
 $x=$e.GetPosition($Timeline).X
 $fraction=[math]::Max(0,[math]::Min(1,($x-7)/[math]::Max(1,$Timeline.ActualWidth-14)))
 $screenX=[math]::Max(0,$x-$TimelineScroll.HorizontalOffset)
 $value=$script:editorZoom+0.1*[math]::Sign($e.Delta)
 guard {setEditorZoom $value $fraction $screenX};$e.Handled=$true
})
function updateTrimHistoryButtons {
 $UndoTrim.IsEnabled=$Timeline.IsEnabled -and $script:trimUndo.Count -gt 0
 $RedoTrim.IsEnabled=$Timeline.IsEnabled -and $script:trimRedo.Count -gt 0
}
function trimSnapshot { [pscustomobject]@{Begin=$script:begin;End=$script:end} }
function recordTrim {
 if($script:trimBefore -and ($script:begin -ne $script:trimBefore.Begin -or $script:end -ne $script:trimBefore.End)){
  $script:trimUndo.Push($script:trimBefore);$script:trimRedo.Clear()
 }
 $script:trimBefore=$null;updateTrimHistoryButtons
}
function restoreTrim($from,$to){
 if(!$Timeline.IsEnabled -or !$from.Count){return}
 $to.Push((trimSnapshot));$s=$from.Pop();$script:begin=$s.Begin;$script:end=$s.End;drawTimeline;updateTrimHistoryButtons
}
$UndoTrim.Add_Click({guard {restoreTrim $script:trimUndo $script:trimRedo}})
$RedoTrim.Add_Click({guard {restoreTrim $script:trimRedo $script:trimUndo}})
$Timeline.Add_PreviewMouseLeftButtonDown({param($sender,$e)
 if($script:length -le 0){return}
 $x=$e.GetPosition($Timeline).X
 $span=[math]::Max(1.0,$Timeline.ActualWidth-14)
 $startX=7+$span*$script:begin/$script:length
 $endX=7+$span*$script:end/$script:length
 $startDistance=[math]::Abs($x-$startX);$endDistance=[math]::Abs($x-$endX)
 $script:dragMode=if(!$script:isFullscreen -and $startDistance -le 10 -and $startDistance -le $endDistance){'start'}elseif(!$script:isFullscreen -and $endDistance -le 10){'end'}else{'seek'}
 if($script:dragMode -in "start","end"){$script:trimBefore=trimSnapshot}
 $script:dragOffset=if($script:dragMode -eq 'start'){$x-$startX}elseif($script:dragMode -eq 'end'){$x-$endX}else{0.0}
 if($script:playing){$Player.Pause();syncLiveMix -Seek}
 [void]$Timeline.CaptureMouse()
 moveMarker $e
 $e.Handled=$true
})
$Timeline.Add_PreviewMouseMove({param($sender,$e)
 if($script:dragMode){moveMarker $e}
})
$Timeline.Add_PreviewMouseLeftButtonUp({param($sender,$e)
 if(!$script:dragMode){return}
 moveMarker $e
 $mode=$script:dragMode
 recordTrim
 $script:dragMode=''
 $Timeline.ReleaseMouseCapture()
 if($mode -in 'seek','start','end'){
     if($mode -eq 'start'){$script:point=$script:begin}elseif($mode -eq 'end'){$script:point=$script:end}
     clearFramePreview
     $Player.Position=[timespan]::FromSeconds($script:point)
     if($script:playing){$Player.Play()};syncLiveMix -Seek
 }
 $e.Handled=$true
})
$Timeline.Add_LostMouseCapture({
 recordTrim
 if($script:dragMode -and $script:playing){$Player.Play();syncLiveMix -Seek}
 $script:dragMode=''
})
$script:stemPlayers=@{}
$script:stemReady=$false
$script:stemFiles=@()
$script:mixerClip=''
$script:activeClip=''
function updateMixer($row){
 if(!$row -or $script:mixerClip -eq $row.FullName){return}
 $MixerRows.Children.Clear();$Mixer.Visibility='Collapsed'
 if(!$row.TracksFile -or !(Test-Path -LiteralPath $row.TracksFile)){return}
 try{$metadata=Get-Content -LiteralPath $row.TracksFile -Raw|ConvertFrom-Json}catch{return}
 $tracks=@($metadata.streams)
 $stems=@(for($i=0;$i -lt $tracks.Count;$i++){
   $tag=[string]$tracks[$i].tags.handler_name
   if($tag.StartsWith('GoopClip Stem: ')){[pscustomobject]@{Index=$i;Name=$tag.Substring(15)}}
 })
 if(!$stems.Count -and $tracks.Count){$stems=@([pscustomobject]@{Index=0;Name='Combined audio (original)'})}
 if(!$stems.Count){return}
 foreach($stem in $stems){
   $line=New-Object Windows.Controls.DockPanel;$line.Margin='0,0'
   $label=New-Object Windows.Controls.TextBlock;$label.Text=($stem.Name -replace '\.exe\b','');$label.Width=145;$label.VerticalAlignment='Center';$label.TextTrimming='CharacterEllipsis'
   $value=New-Object Windows.Controls.TextBlock;$initialVolume=if($stem.Name -match '(?i)discord'){[int]$prefs.DiscordMix}elseif($stem.Name -match '(?i)microphone|\bmic\b'){[int]$prefs.MicMix}elseif($stem.Index -eq 0){100}else{[int]$prefs.GameMix}
   $value.Text="$initialVolume%";$value.Width=48;$value.VerticalAlignment='Center';$value.TextAlignment='Right'
   [Windows.Controls.DockPanel]::SetDock($value,'Right')
   $slider=New-Object Windows.Controls.Slider;$slider.Style=$w.Resources['MixerSlider'];$slider.Minimum=0;$slider.Maximum=100;$slider.Value=$initialVolume;$slider.TickFrequency=1;$slider.IsSnapToTickEnabled=$false;$slider.Tag=$stem.Index
   $slider.Add_ValueChanged({param($sender,$e)
     $sender.Parent.Children[1].Text=('{0}%' -f [int]$sender.Value)
     if($script:stemPlayers.ContainsKey([int]$sender.Tag)){$script:stemPlayers[[int]$sender.Tag].Volume=$sender.Value/100}
     elseif($MixerRows.Children.Count -eq 1 -and [int]$sender.Tag -eq 0){$Player.Volume=$sender.Value/100}
     $Drag.Visibility='Collapsed';$script:exported=$null
   })
   [void]$line.Children.Add($label);[void]$line.Children.Add($value);[void]$line.Children.Add($slider);[void]$MixerRows.Children.Add($line)
 }
 $script:mixerClip=$row.FullName;$Mixer.Visibility=if($script:isFullscreen){'Collapsed'}else{'Visible'};$Mixer.IsExpanded=$false;$script:mixPending=$row.FullName
 $script:wavePending=[pscustomobject]@{Source=$row.FullName;Tracks=$stems;Duration=$script:length}
 $MixStatus.Text=if($stems.Count -eq 1 -and $stems[0].Index -eq 0){'Live volume'}else{'Preparing live audio...'}
}
# Decode only the selected clip, outside the UI/capture thread. Preserve
# individual recorded stems; combined audio stays a single waveform.
$waveWorker={
 param($file,$tracks,$duration,$folder)
 foreach($track in $tracks){
  $temp=Join-Path $folder ('wave-'+[guid]::NewGuid().ToString('N')+'.pcm')
  try{
   & ffmpeg.exe -hide_banner -loglevel error -nostdin -threads 1 -i $file -map "0:a:$($track.Index)" -vn -ac 1 -ar 8000 -f s16le $temp 2>$null
   if($LASTEXITCODE -eq 0 -and (Test-Path -LiteralPath $temp)){
    [pscustomobject]@{Name=$track.Name;Peaks=([GoopMediaHelpers]::Peaks($temp,1280,$duration))}
   }
  }finally{Remove-Item -LiteralPath $temp -ErrorAction SilentlyContinue}
 }
}
function renderWaveforms($tracks){
 $Waveforms.Children.Clear();$script:waveCursors=@();$script:activeWavePeaks=@($tracks)
 $colors=@('#53D3AE','#F1B968','#82A9FF','#E99CE0','#BCD876','#81CEDF')
 $i=0
 foreach($track in $tracks){
  $label=New-Object Windows.Controls.TextBlock;$label.Text=($track.Name -replace '\.exe\b','');$label.FontSize=11;$label.Margin='0,2,0,1'
  $label.Foreground=$w.Resources['Text'];$label.IsHitTestVisible=$false
  $grid=New-Object Windows.Controls.Grid;$grid.Height=26;$grid.HorizontalAlignment='Stretch';$grid.Margin='0,1';$grid.Background=$w.Resources['Surface'];$grid.ClipToBounds=$true
  $view=New-Object Windows.Controls.Viewbox;$view.Stretch='Fill';$view.HorizontalAlignment='Stretch';$view.VerticalAlignment='Stretch'
  $canvas=New-Object Windows.Controls.Canvas;$canvas.Width=1280;$canvas.Height=24
  $shape=New-Object Windows.Shapes.Polygon;$shape.FillRule='Nonzero';$shape.Fill=[Windows.Media.BrushConverter]::new().ConvertFromString($colors[$i % $colors.Count])
  $points=New-Object Windows.Media.PointCollection
  $baseline=New-Object Windows.Shapes.Rectangle;$baseline.Width=1280;$baseline.Height=1.7;$baseline.Fill=$shape.Fill;[Windows.Controls.Canvas]::SetTop($baseline,11.15);[void]$canvas.Children.Add($baseline)
  for($j=0;$j -lt $track.Peaks.Count;$j++){
   $height=[math]::Max(0.85,11.0*[math]::Sqrt([math]::Min(1.0,[double]$track.Peaks[$j]/32768.0)))
   [void]$points.Add(([Windows.Point]::new($j,(12-$height))))
  }
  for($j=$track.Peaks.Count-1;$j -ge 0;$j--){
   $height=[math]::Max(0.85,11.0*[math]::Sqrt([math]::Min(1.0,[double]$track.Peaks[$j]/32768.0)))
   [void]$points.Add(([Windows.Point]::new($j,(12+$height))))
  }
  $shape.Points=$points;[void]$canvas.Children.Add($shape);$view.Child=$canvas;[void]$grid.Children.Add($view)
  $cursor=New-Object Windows.Controls.Border;$cursor.Width=1;$cursor.Background=$w.Resources['Text'];$cursor.HorizontalAlignment='Left'
  $label.VerticalAlignment='Top';$label.HorizontalAlignment='Left';$label.Margin='4,0,0,0';$label.Background=$w.Resources['Panel'];[void]$grid.Children.Add($label);[void]$Waveforms.Children.Add($grid)
  $grid.Cursor='Hand';$grid.ToolTip='Click the waveform to seek'
  $grid.Add_MouseLeftButtonDown({param($sender,$e)
   if(!$Timeline.IsEnabled -or $sender.ActualWidth -le 0){return}
   clearFramePreview
   $at=[math]::Min(1.0,[math]::Max(0.0,$e.GetPosition($sender).X/$sender.ActualWidth))
   $script:point=$at*$script:length
   $Player.Position=[timespan]::FromSeconds($script:point)
   syncLiveMix -Seek;drawTimeline;$e.Handled=$true
  })
  $i++
 }
 drawTimeline
}
function pumpWaveforms {
 if($script:waveTask -and $script:waveAsync.IsCompleted){
  try{
   $data=@($script:waveTask.EndInvoke($script:waveAsync))
   if($script:waveSource -eq $script:activeClip -and !$script:quit){renderWaveforms $data}
  }catch{Write-Warning $_.Exception.Message}finally{$script:waveTask.Dispose();$script:waveTask=$null}
 }
 if($script:wavePending -and !$script:waveTask -and !$script:quit -and $w.IsVisible -and $w.WindowState -ne 'Minimized'){
  $request=$script:wavePending;$script:wavePending=$null
  if($request.Source -ne $script:activeClip){return}
  $duration=$script:length
  $script:waveSource=$request.Source
  $script:waveTask=[PowerShell]::Create()
  $null=$script:waveTask.AddScript($waveWorker.ToString()).AddArgument($request.Source).AddArgument($request.Tracks).AddArgument($duration).AddArgument($state)
  $script:waveAsync=$script:waveTask.BeginInvoke()
 }
}
function closeLiveMix {
 foreach($media in $script:stemPlayers.Values){try{$media.Close()}catch{}}
 $AudioPlayers.Children.Clear();$script:stemPlayers=@{};$script:stemReady=$false;$script:stemPlaying=$false
 foreach($file in $script:stemFiles){Remove-Item -LiteralPath $file -ErrorAction SilentlyContinue}
 $script:stemFiles=@();$Player.IsMuted=$false;$Player.Volume=1
}
function syncLiveMix([switch]$Seek){
 if(!$script:stemReady){return}
 $playing=$script:playing -and !$script:dragMode -and $w.IsVisible
 foreach($media in $script:stemPlayers.Values){
   $media.SpeedRatio=$Player.SpeedRatio
   if($Seek -or [math]::Abs(($media.Position-$Player.Position).TotalSeconds) -gt .35){$media.Position=$Player.Position}
   if($playing -ne $script:stemPlaying){if($playing){$media.Play()}else{$media.Pause()}}
 }
 $script:stemPlaying=$playing
}
function pumpLiveMix {
 if($script:audioTask -and $script:audioTask.Process.HasExited){
   $task=$script:audioTask;$script:audioTask=$null
   try{
     finish $task
     if($script:audioSource -eq $script:activeClip -and !$script:quit){
       $script:stemFiles=@($script:audioOutputs.Values)
       foreach($index in $script:audioOutputs.Keys){
         $media=New-Object Windows.Controls.MediaElement;$media.LoadedBehavior='Manual';$media.UnloadedBehavior='Stop'
         $media.Source=[uri]$script:audioOutputs[$index];$media.Volume=0;$media.SpeedRatio=$Player.SpeedRatio
         [void]$AudioPlayers.Children.Add($media);$script:stemPlayers[[int]$index]=$media
         $media.Play();$media.Pause()
       }
     }else{foreach($file in $script:audioOutputs.Values){Remove-Item -LiteralPath $file -ErrorAction SilentlyContinue}}
   }catch{$MixStatus.Text='Live audio preparation failed; original playback remains available.';foreach($file in $script:audioOutputs.Values){Remove-Item -LiteralPath $file -ErrorAction SilentlyContinue}}
 }
 if($script:stemPlayers.Count -and !$script:stemReady){
   $ready=$true;foreach($media in $script:stemPlayers.Values){if(!$media.NaturalDuration.HasTimeSpan){$ready=$false}}
   if($ready){
     foreach($row in $MixerRows.Children){$slider=$row.Children[2];$media=$script:stemPlayers[[int]$slider.Tag];if($media){$media.Volume=$slider.Value/100}}
     $Player.IsMuted=$true;$script:stemReady=$true;$MixStatus.Text='Live audio mixer';syncLiveMix -Seek
   }
 }
 if($script:mixPending -and !$script:audioTask -and !$script:quit -and $w.IsVisible){
   $source=$script:mixPending;$script:mixPending=$null
   if($source -ne $script:activeClip){return}
   $sliders=@($MixerRows.Children|ForEach-Object {$_.Children[2]})
   if(!$sliders.Count -or ($sliders.Count -eq 1 -and [int]$sliders[0].Tag -eq 0)){return}
   $argsList=@('-hide_banner','-loglevel','error','-nostdin','-n','-i',$source)
   $script:audioOutputs=@{};$script:audioSource=$source
   foreach($slider in $sliders){
     $index=[int]$slider.Tag;$file=Join-Path $state ('audio-preview-'+[guid]::NewGuid().ToString('N')+'.m4a')
     $script:audioOutputs[$index]=$file;$argsList+=@('-map',"0:a:$index",'-c:a','copy',$file)
   }
   $script:audioTask=launch 'ffmpeg.exe' $argsList 'AudioPreview'
 }
 syncLiveMix
}
function mixFilter {
 if($script:mixerClip -ne $Library.SelectedItem.FullName){return}
 $sliders=@($MixerRows.Children|ForEach-Object {$_.Children[2]})
 if(!$sliders.Count -or !($sliders|Where-Object {$_.Value -ne 100})){return}
 $parts=@();$inputs=''
 for($i=0;$i -lt $sliders.Count;$i++){
   $slider=$sliders[$i];$gain=($slider.Value/100).ToString('0.00',[Globalization.CultureInfo]::InvariantCulture)
   $parts+="[0:a:$($slider.Tag)]aformat=sample_rates=48000:channel_layouts=stereo,volume=$gain[a$i]"
   $inputs+="[a$i]"
 }
 $parts+=if($sliders.Count -eq 1){"${inputs}anull[mix]"}else{"${inputs}amix=inputs=$($sliders.Count):duration=longest:normalize=0,alimiter=limit=0.95[mix]"}
 return ($parts -join ';')
}
function updateSelection {
 $count=$Library.SelectedItems.Count
 $DeleteSelected.IsEnabled=$count -gt 0;$DragSelected.IsEnabled=$count -gt 0
 $SelectionCount.Text=if($count){"$count selected | Shift/Ctrl to select more"}else{"Shift: range | Ctrl: add clips"}
 $f=$Library.SelectedItem
 if(!$f){updateClipHeading $null;return}
 if($script:activeClip -eq $f.FullName){updateClipHeading $f;return}
 clearFramePreview
 closeLiveMix;$script:mixPending=$null;$script:wavePending=$null;$script:waveCursors=@();$script:activeWavePeaks=@();$Waveforms.Children.Clear()
 $script:activeClip=$f.FullName;resetEditorExtras $f;$script:mixerClip='';$script:previewSwitch=$false;updateMixer $f
 updateClipHeading $f
 $Drag.Visibility='Collapsed'
 $script:exported=$null
 $ExportPreview.Source=$null
 $Timeline.IsEnabled=$false
 $script:length=0.0
 $script:point=0.0
 $script:begin=0.0
 $script:end=0.0
 $script:playing=$false
 $Player.Close();if($script:mixPreviewFile){Remove-Item -LiteralPath $script:mixPreviewFile -ErrorAction SilentlyContinue;$script:mixPreviewFile=$null}
 $Player.Source=[uri]$f.FullName
 $Player.ScrubbingEnabled=$true
 $Player.Play()
 $Player.Pause()
 drawTimeline
}
$Library.Add_SelectionChanged({if(!$script:restoringSelection){updateSelection}})
$Player.Add_MediaOpened({
 if($PlaybackSpeed.SelectedItem){$Player.SpeedRatio=[double]::Parse(([string]$PlaybackSpeed.SelectedItem).TrimEnd([char]'x'),[Globalization.CultureInfo]::InvariantCulture)}
 if($Player.NaturalDuration.HasTimeSpan){
     $script:length=$Player.NaturalDuration.TimeSpan.TotalSeconds
     if($script:previewSwitch){$script:previewSwitch=$false;$Player.Position=[timespan]::FromSeconds($script:point)}else{$script:end=$script:length}
     $Timeline.IsEnabled=$script:length -gt 0
     if($Timeline.IsEnabled){queueFilmstrip $Library.SelectedItem};resizeEditorTimeline;redrawBookmarks
     drawTimeline
 }
})
$Player.Add_MediaFailed({$JobStatus.Text='Windows could not play this clip.'})
$Player.Add_MediaEnded({$Player.Pause();$script:playing=$false;$Player.Position=[timespan]::Zero;syncLiveMix -Seek})
options $PlaybackSpeed @('0.25x','0.5x','1x','1.5x','2x') '1x'
$PlaybackSpeed.Add_SelectionChanged({guard {
 if(!$PlaybackSpeed.SelectedItem){return}
 $rate=[double]::Parse(([string]$PlaybackSpeed.SelectedItem).TrimEnd('x'),[Globalization.CultureInfo]::InvariantCulture)
 $Player.SpeedRatio=$rate;foreach($media in $script:stemPlayers.Values){$media.SpeedRatio=$rate};syncLiveMix -Seek
}})
$Play.Add_Click({if($Player.Source){if($script:playing){$Player.Pause()}else{clearFramePreview;$Player.Play()};$script:playing=!$script:playing;syncLiveMix -Seek}})
# Keep the same media element and audio stems alive during fullscreen playback.
function setFullscreen([bool]$enabled){
 if($enabled -eq [bool]$script:isFullscreen){return}
 if($enabled){
  if(!$Player.Source -or $SettingsPane.Visibility -eq 'Visible'){return}
  $script:fullscreenRestore=@{State=$w.WindowState;Style=$w.WindowStyle;Resize=$w.ResizeMode;Drawer=$Drawer.Visibility;Mixer=$Mixer.Visibility}
  $script:isFullscreen=$true
  $TopBar.Visibility='Collapsed';$LibraryPane.Visibility='Collapsed';$Workspace.ColumnDefinitions[0].Width=[Windows.GridLength]::new(0)
  $ClipHeading.Visibility='Collapsed';$Drawer.Visibility='Collapsed';$Mixer.Visibility='Collapsed';$EditActions.Visibility='Collapsed';$JobStatus.Visibility='Collapsed'
  $EditorTools.Visibility='Collapsed';$TrimHistoryTools.Visibility='Collapsed';$Filmstrip.Visibility='Collapsed';$WaveScroll.Visibility='Collapsed';$InHandle.Visibility='Collapsed';$OutHandle.Visibility='Collapsed'
  $RootLayout.Margin=[Windows.Thickness]::new(0);$EditorPane.Margin=[Windows.Thickness]::new(0)
  $w.WindowState='Normal';$w.WindowStyle='None';$w.ResizeMode='NoResize';$w.WindowState='Maximized'
  $FullScreen.ToolTip='Exit fullscreen (Esc)';$FullScreenGlyph.Data=[Windows.Media.Geometry]::Parse('M 1,7 L 7,7 7,1 M 13,1 L 13,7 19,7 M 19,13 L 13,13 13,19 M 7,19 L 7,13 1,13')
 }else{
  $script:isFullscreen=$false
  $w.WindowState='Normal';$w.WindowStyle=$script:fullscreenRestore.Style;$w.ResizeMode=$script:fullscreenRestore.Resize;$w.WindowState=$script:fullscreenRestore.State
  $TopBar.Visibility='Visible';$LibraryPane.Visibility='Visible';$Workspace.ColumnDefinitions[0].Width=[Windows.GridLength]::new(245)
  $ClipHeading.Visibility='Visible';$Drawer.Visibility=$script:fullscreenRestore.Drawer;$Mixer.Visibility=$script:fullscreenRestore.Mixer;$EditActions.Visibility='Visible';$JobStatus.Visibility='Visible'
  $EditorTools.Visibility='Visible';$TrimHistoryTools.Visibility='Visible';if($Filmstrip.Children.Count){$Filmstrip.Visibility='Visible'};$WaveScroll.Visibility='Visible';$InHandle.Visibility='Visible';$OutHandle.Visibility='Visible'
  $RootLayout.Margin=[Windows.Thickness]::new(20);$EditorPane.Margin=[Windows.Thickness]::new(16,0,0,0);$FullScreen.ToolTip='Fullscreen (F11)';$FullScreenGlyph.Data=[Windows.Media.Geometry]::Parse('M 1,7 L 1,1 7,1 M 13,1 L 19,1 19,7 M 19,13 L 19,19 13,19 M 7,19 L 1,19 1,13')
 }
 resizeEditorTimeline;redrawBookmarks;drawTimeline
}
$FullScreen.Add_Click({guard {toggleFullscreen}})
function toggleFullscreen {
 try{setFullscreen (!$script:isFullscreen)}catch{
  $message=$_.Exception.Message
  if($script:isFullscreen){try{setFullscreen $false}catch{Write-Warning $_.Exception.Message}}
  throw "Fullscreen failed: $message"
 }
}
$w.Add_PreviewKeyDown({param($sender,$e)
 if(!$script:isFullscreen -and $Workspace.Visibility -eq 'Visible' -and $Timeline.IsEnabled -and !$script:dragMode -and $e.KeyboardDevice.Modifiers -eq 'Control' -and !($e.OriginalSource -is [Windows.Controls.Primitives.TextBoxBase])){
  if($e.Key -eq 'Z'){guard {restoreTrim $script:trimUndo $script:trimRedo};$e.Handled=$true;return}
  if($e.Key -eq 'Y'){guard {restoreTrim $script:trimRedo $script:trimUndo};$e.Handled=$true;return}
 }
 if($e.Key -eq 'Escape' -and $script:isFullscreen){guard {toggleFullscreen};$e.Handled=$true}
 elseif($e.Key -eq 'F11' -and $SettingsPane.Visibility -ne 'Visible'){guard {toggleFullscreen};$e.Handled=$true}
})

function clearFramePreview {
 $script:frameGeneration=1+[int]$script:frameGeneration
 $script:framePending=$null;$script:frameIndex=$null
 $FramePreview.Visibility='Collapsed';$FramePreview.Source=$null
}
$frameWorker={
 param($file,$timestamp,$output)
 & ffmpeg.exe -hide_banner -loglevel error -nostdin -y -ss $timestamp -threads 1 -i $file -map 0:v:0 -frames:v 1 -vf 'scale=1280:-2:force_original_aspect_ratio=decrease' -threads 1 -f image2 $output 2>$null
 if($LASTEXITCODE -ne 0){throw 'Frame decode failed'}
}
function pumpFramePreview {
 if($script:frameTask -and $script:frameAsync.IsCompleted){
  try{
   $null=$script:frameTask.EndInvoke($script:frameAsync)
   if($script:frameRunning.Generation -eq $script:frameGeneration -and $script:frameRunning.Source -eq $script:activeClip -and !$script:playing){
    $image=readPreview $script:frameOutput
    if($image){$FramePreview.Source=$image;$FramePreview.Visibility='Visible'}
   }
  }catch{Write-Warning $_.Exception.Message}finally{
   $script:frameTask.Dispose();$script:frameTask=$null
   Remove-Item -LiteralPath $script:frameOutput -Force -ErrorAction SilentlyContinue
  }
 }
 if($script:framePending -and !$script:frameTask -and !$script:quit){
  $script:frameRunning=$script:framePending;$script:framePending=$null
  $script:frameOutput=Join-Path $state ('frame-preview-'+[guid]::NewGuid().ToString('N')+'.png')
  $script:frameTask=[PowerShell]::Create()
  $null=$script:frameTask.AddScript($frameWorker.ToString()).AddArgument($script:frameRunning.Source).AddArgument($script:frameRunning.Timestamp).AddArgument($script:frameOutput)
  $script:frameAsync=$script:frameTask.BeginInvoke()
 }
}
function stepFrame([int]$direction){
 if(!$Player.Source -or !$Timeline.IsEnabled){return}
 $fps=[double]$prefs.Fps
 $file=$Library.SelectedItem.SecondsFile+'.fps'
 if(Test-Path -LiteralPath $file){
  $ratio=(Get-Content -LiteralPath $file -Raw).Trim()
  if($ratio -match '^(\d+)/(\d+)$' -and [double]$Matches[2] -gt 0){$fps=[double]$Matches[1]/[double]$Matches[2]}
 }
 if($fps -le 0){$fps=60}
 if($script:playing){$script:point=$Player.Position.TotalSeconds}
 $Player.Pause();$script:playing=$false
 if($null -eq $script:frameIndex){$script:frameIndex=[long][math]::Round($script:point*$fps)}
 $last=[long][math]::Max(0,[math]::Ceiling($script:length*$fps)-1)
 $script:frameIndex=[long][math]::Min($last,[math]::Max(0,$script:frameIndex+$direction))
 $script:point=$script:frameIndex/$fps
 $Player.Position=[timespan]::FromSeconds($script:point)
 syncLiveMix -Seek
 $script:frameGeneration=1+[int]$script:frameGeneration
 $timestamp=[math]::Max(0,($script:frameIndex-.25)/$fps).ToString('0.000000',[Globalization.CultureInfo]::InvariantCulture)
 $script:framePending=[pscustomobject]@{Source=$script:activeClip;Timestamp=$timestamp;Generation=$script:frameGeneration}
 pumpFramePreview;drawTimeline
}
$PrevFrame.Add_Click({stepFrame -1})
$NextFrame.Add_Click({stepFrame 1})
$Library.Add_PreviewMouseRightButtonDown({param($sender,$e)
 $item=[Windows.Controls.ItemsControl]::ContainerFromElement($Library,$e.OriginalSource)
 if($item -is [Windows.Controls.ListBoxItem]){if(!$item.IsSelected){$Library.SelectedItems.Clear();$item.IsSelected=$true}}else{$e.Handled=$true}
})
$Library.ContextMenu.Items[0].Add_Click({guard {
 $f=$Library.SelectedItem
 if($f){Start-Process explorer.exe -ArgumentList ('/select,"'+$f.FullName+'"')}
}})
function deleteSelectedClips {
 $selected=@($Library.SelectedItems)
 if(!$selected.Count){return}
 if($script:jobTask -or $script:audioTask){throw 'Wait for the current audio, trim or export job to finish.'}
 $count=$selected.Count
 $message=if($count -eq 1){"Move '$($selected[0].Name)' to the Recycle Bin?"}else{"Move $count selected clips to the Recycle Bin?"}
 $answer=(showAppMessage $message 'Delete selected clips' -Confirm)
 if($answer -ne 'Yes'){return}
 Add-Type -AssemblyName Microsoft.VisualBasic
 clearFramePreview;closeLiveMix;$script:activeClip='';$script:mixPending=$null
 $Player.Close();$Player.Source=$null;$script:playing=$false;$Timeline.IsEnabled=$false
 $script:length=$script:end=$script:begin=$script:point=0.0;drawTimeline
 $script:restoringSelection=$true
 try{$Library.SelectedItems.Clear()}finally{$script:restoringSelection=$false}
 $deleted=0;$failed=@()
 foreach($row in $selected){
   try{[Microsoft.VisualBasic.FileIO.FileSystem]::DeleteFile($row.FullName,'OnlyErrorDialogs','SendToRecycleBin','ThrowException');$deleted++}
   catch{$failed+=("$($row.Name): "+$_.Exception.Message)}
 }
 $script:signature=$null;refresh
 $JobStatus.Text="Deleted $deleted of $count selected clips."
 if($failed.Count){[void](showAppMessage ($failed -join [Environment]::NewLine) 'Some clips could not be deleted')}
}
$Library.ContextMenu.Items[1].Add_Click({guard {deleteSelectedClips}})
$DeleteSelected.Add_Click({guard {deleteSelectedClips}})
$Library.Add_PreviewKeyDown({param($sender,$e) if($e.Key -eq 'Delete'){$e.Handled=$true;guard {deleteSelectedClips}}})
function dragSelectedFiles($source){
 $paths=[string[]]@($Library.SelectedItems|ForEach-Object {$_.FullName}|Where-Object {Test-Path -LiteralPath $_ -PathType Leaf})
 if(!$paths.Count){return}
 $data=New-Object Windows.DataObject
 $data.SetData([Windows.DataFormats]::FileDrop,$paths)
 [void][Windows.DragDrop]::DoDragDrop($source,$data,[Windows.DragDropEffects]::Copy)
}
$DragSelected.Add_PreviewMouseLeftButtonDown({param($sender,$e) $e.Handled=$true;guard {dragSelectedFiles $sender}})
# Preserve a multi-selection if a selected row is pressed to start an external file drag.
$Library.Add_PreviewMouseLeftButtonDown({param($sender,$e)
 $script:libraryDragStart=$null;$script:libraryDeferredRow=$null
 $item=[Windows.Controls.ItemsControl]::ContainerFromElement($Library,$e.OriginalSource)
 if($item -isnot [Windows.Controls.ListBoxItem] -or [Windows.Input.Keyboard]::Modifiers -ne [Windows.Input.ModifierKeys]::None){return}
 $script:libraryDragStart=$e.GetPosition($Library)
 if($item.IsSelected -and $Library.SelectedItems.Count -gt 1){$script:libraryDeferredRow=$item;$e.Handled=$true}
})
$Library.Add_PreviewMouseMove({param($sender,$e)
 if($null -eq $script:libraryDragStart -or $e.LeftButton -ne 'Pressed'){return}
 $at=$e.GetPosition($Library)
 if([math]::Abs($at.X-$script:libraryDragStart.X) -lt [Windows.SystemParameters]::MinimumHorizontalDragDistance -and [math]::Abs($at.Y-$script:libraryDragStart.Y) -lt [Windows.SystemParameters]::MinimumVerticalDragDistance){return}
 $script:libraryDragStart=$null;$script:libraryDeferredRow=$null
 guard {dragSelectedFiles $Library}
})
$Library.Add_PreviewMouseLeftButtonUp({param($sender,$e)
 if($script:libraryDeferredRow){$row=$script:libraryDeferredRow;$script:libraryDeferredRow=$null;$Library.SelectedItems.Clear();$row.IsSelected=$true;$e.Handled=$true}
 $script:libraryDragStart=$null
})
function updateClipHeading($row){
 if(!$row){$ClipTitle.Text='Select a clip';$ClipGame.Text='';$FavoriteClip.IsEnabled=$false;$RenameClip.IsEnabled=$false;$EditTags.IsEnabled=$false;$BookmarkList.IsEnabled=$false;return}
 $ClipTitle.Text=$row.Title
 $ClipGame.Text=$row.Subtitle
 $ClipGame.Visibility=if($row.Subtitle){'Visible'}else{'Collapsed'}
 $FavoriteClip.IsEnabled=$Library.SelectedItems.Count -eq 1;$RenameClip.IsEnabled=$Library.SelectedItems.Count -eq 1;$EditTags.IsEnabled=$Library.SelectedItems.Count -eq 1;$BookmarkList.IsEnabled=$Library.SelectedItems.Count -eq 1
 $FavoriteClip.Content=if($row.Favorite){([string][char]0x2605+' Favorited')}else{([string][char]0x2606+' Favorite')}
}
function clipMeta($row){
 $m=$script:clipMetadata[$row.FullName]
 if(!$m){$m=[pscustomobject]@{Title='';Favorite=$false};$script:clipMetadata[$row.FullName]=$m}
 return $m
}
$EditTags.Add_Click({guard {
 $row=$Library.SelectedItem;if(!$row -or $Library.SelectedItems.Count -ne 1){return}
 $m=clipMeta $row
 Add-Type -AssemblyName Microsoft.VisualBasic
 $tagText=showTextPrompt 'Enter comma-separated tags (e.g. Funny, PvP, Highlights). Type - to clear all tags.' 'Edit clip tags' $row.Tags
 if(!$tagText.Trim()){return}
 $tags=if($tagText.Trim() -eq '-'){@()}else{@($tagText.Split(',')|ForEach-Object {$_.Trim()}|Where-Object {$_}|Sort-Object -Unique)}
 if('All tags' -in @($tags)){throw 'All tags is reserved for the library filter.'}
 if(@($tags).Count -gt 20 -or @($tags|Where-Object {$_.Length -gt 40}).Count){throw 'Use up to 20 tags of at most 40 characters each.'}
 $m|Add-Member -NotePropertyName Tags -NotePropertyValue @($tags) -Force;writeClipMetadata;$script:signature=$null;refresh
}})
function resetEditorExtras($row){
 $script:editorZoom=1;$ZoomReset.Content='1x';$TimelineScroll.ScrollToHorizontalOffset(0)
 $script:trimUndo.Clear();$script:trimRedo.Clear();$script:trimBefore=$null;updateTrimHistoryButtons
 $script:marks=@();$m=$script:clipMetadata[$row.FullName]
 if($m -and $m.PSObject.Properties['Bookmarks']){
  $script:marks=@(foreach($old in @($m.Bookmarks)){
   if($null -eq $old){continue}
   if($old.PSObject.Properties['Time']){[pscustomobject]@{Time=[double]$old.Time;Name=[string]$old.Name}}
   else{[pscustomobject]@{Time=[double]$old;Name=('Bookmark at {0:N2}s' -f [double]$old)}}
  })
 }
 $Filmstrip.Children.Clear();$Filmstrip.Visibility='Collapsed';$script:stripPending=$null;$script:stripRequested=$null
 resizeEditorTimeline;redrawBookmarks
}
function saveBookmarks {
 $m=clipMeta $Library.SelectedItem
 $m|Add-Member -NotePropertyName Bookmarks -NotePropertyValue @($script:marks) -Force
 writeClipMetadata;redrawBookmarks
}
$AddBookmark.Add_Click({guard {
 if(!$Timeline.IsEnabled){return}
 $at=[math]::Round($script:point,3)
 if(!(@($script:marks|Where-Object {[math]::Abs($_.Time-$at) -lt .1}).Count)){
  Add-Type -AssemblyName Microsoft.VisualBasic
  $name=showTextPrompt 'Name this bookmark:' 'Add bookmark' ('Bookmark at {0:N2}s' -f $at)
  if(!$name.Trim()){return}
  $script:marks=@(@($script:marks)+@([pscustomobject]@{Time=$at;Name=$name.Trim()})|Sort-Object Time);saveBookmarks
 }
}})
$BookmarkList.Add_Click({guard {
 if(!$Timeline.IsEnabled){return}
 $menu=New-Object Windows.Controls.ContextMenu
 foreach($mark in $script:marks){
  $item=New-Object Windows.Controls.MenuItem;$item.Header=('{0}  ({1:N2} s)' -f $mark.Name,$mark.Time);$item.Tag=$mark
  $jump=New-Object Windows.Controls.MenuItem;$jump.Header='Jump to bookmark';$jump.Tag=$mark
  $jump.Add_Click({param($sender,$e)
   clearFramePreview;$script:point=[double]$sender.Tag.Time;$Player.Position=[timespan]::FromSeconds($script:point);syncLiveMix -Seek;drawTimeline
   $TimelineScroll.ScrollToHorizontalOffset([math]::Max(0,$script:point/$script:length*$TimelineHost.Width-$TimelineScroll.ViewportWidth/2))
  })
  $remove=New-Object Windows.Controls.MenuItem;$remove.Header='Remove bookmark';$remove.Tag=$mark
  $remove.Add_Click({param($sender,$e) guard {$script:marks=@($script:marks|Where-Object {$_.Time -ne $sender.Tag.Time});saveBookmarks}})
  $rename=New-Object Windows.Controls.MenuItem;$rename.Header='Rename bookmark';$rename.Tag=$mark
  $rename.Add_Click({param($sender,$e) guard {
   Add-Type -AssemblyName Microsoft.VisualBasic
   $name=showTextPrompt 'Rename this bookmark:' 'Rename bookmark' $sender.Tag.Name
   if($name.Trim()){$sender.Tag.Name=$name.Trim();saveBookmarks}
  }})
  [void]$item.Items.Add($jump);[void]$item.Items.Add($rename);[void]$item.Items.Add($remove);[void]$menu.Items.Add($item)
 }
 if(!$menu.Items.Count){$item=New-Object Windows.Controls.MenuItem;$item.Header='No bookmarks yet';$item.IsEnabled=$false;[void]$menu.Items.Add($item)}
 $BookmarkList.ContextMenu=$menu;$menu.PlacementTarget=$BookmarkList;$menu.Placement='Bottom';$menu.IsOpen=$true
}})
# One single-threaded thumbnail job at a time, never on the UI thread.
$stripWorker={
 param($file,$duration,$folder,$customTime)
 $count=if($customTime -ge 0){1}else{8}
 for($i=0;$i -lt $count;$i++){
  $at=if($customTime -ge 0){$customTime}else{($i+.5)*$duration/$count}
  $time=[math]::Max(0,[math]::Min($at,[math]::Max(0,$duration-.05))).ToString('0.000000',[Globalization.CultureInfo]::InvariantCulture)
  $out=Join-Path $folder ("$i.jpg")
  & ffmpeg.exe -hide_banner -loglevel error -nostdin -y -ss $time -threads 1 -i $file -map 0:v:0 -frames:v 1 -vf 'scale=320:-2' -threads 1 -f image2 $out 2>$null
 }
}
function queueFilmstrip($row){
 if(!$row -or $script:stripRequested -eq $row.FullName){return}
 $script:stripRequested=$row.FullName
 $script:stripPending=[pscustomobject]@{Row=$row;Duration=$script:length;Time=-1}
}
$SetThumbnail.Add_Click({guard {
 if(!$Timeline.IsEnabled){return}
 $modal=newThemedDialog 'Set thumbnail' 390
 dialogLabel $modal.Panel 'Choose which moment to use as the clip preview.'
 $dialog=$modal.Window
 foreach($choice in @('Current frame','First bookmark','Loudest moment')){
  $item=New-Object Windows.Controls.Button;$item.Content=$choice;$item.Tag=$choice
  $item.Add_Click({param($sender,$e) $dialog.Tag=$sender.Tag;$dialog.DialogResult=$true}.GetNewClosure())
  [void]$modal.Panel.Children.Add($item)
 }
 $cancel=New-Object Windows.Controls.Button;$cancel.Content='Cancel';$cancel.IsCancel=$true;[void]$modal.Panel.Children.Add($cancel)
 if($dialog.ShowDialog() -ne $true){return}
 $choice=[string]$dialog.Tag
   $time=$script:point
   if($choice -eq 'First bookmark'){
    if(!$script:marks.Count){throw 'Add a bookmark first.'}
    $time=[double]($script:marks|Sort-Object Time|Select-Object -First 1).Time
   }elseif($choice -eq 'Loudest moment'){
    if(!$script:activeWavePeaks.Count){throw 'Wait for audio waveforms to finish loading.'}
    $best=-1;$time=0.0
    foreach($track in $script:activeWavePeaks){
     for($i=0;$i -lt $track.Peaks.Count;$i++){if($track.Peaks[$i] -gt $best){$best=$track.Peaks[$i];$time=($i+.5)*$script:length/$track.Peaks.Count}}
    }
    if($best -le 0){throw 'No audible moment found.'}
   }
   $script:customPending=[pscustomobject]@{Row=$Library.SelectedItem;Duration=$script:length;Time=[math]::Max(0,[math]::Min($script:length-.05,$time))}
   $JobStatus.Text='Preparing custom thumbnail...'

}})
function pumpEditorThumbnails {
 if($script:stripTask -and $script:stripAsync.IsCompleted){
  try{
   $null=$script:stripTask.EndInvoke($script:stripAsync)
   $req=$script:stripRunning
   if($req.Time -ge 0){
    $path=Join-Path $script:stripFolder '0.jpg'
    if(Test-Path -LiteralPath $path){
     Copy-Item -LiteralPath $path -Destination ($req.Row.Jpg+'.custom.jpg') -Force
     updatePreview $req.Row
     $script:signature=$null;refresh
     $JobStatus.Text='Custom thumbnail saved.'
    }else{$JobStatus.Text='Could not decode the selected thumbnail frame.'}
   }elseif($req.Row.FullName -eq $script:activeClip){
    $Filmstrip.Children.Clear()
    for($i=0;$i -lt 8;$i++){
     $img=New-Object Windows.Controls.Image;$img.Stretch='UniformToFill';$img.Source=readPreview (Join-Path $script:stripFolder "$i.jpg");[void]$Filmstrip.Children.Add($img)
    }
    if(!$script:isFullscreen){$Filmstrip.Visibility='Visible'}
   }
  }catch{Write-Warning $_.Exception.Message}finally{
   $script:stripTask.Dispose();$script:stripTask=$null;Remove-Item -LiteralPath $script:stripFolder -Recurse -Force -ErrorAction SilentlyContinue
  }
 }
 if(!$script:stripTask -and !$script:quit -and $w.IsVisible -and $w.WindowState -ne 'Minimized'){
  $req=if($script:customPending){$r=$script:customPending;$script:customPending=$null;$r}else{$r=$script:stripPending;$script:stripPending=$null;$r}
  if($req){
   $script:stripRunning=$req;$script:stripFolder=Join-Path $state ('strip-'+[guid]::NewGuid().ToString('N'));[void][IO.Directory]::CreateDirectory($script:stripFolder)
   $script:stripTask=[PowerShell]::Create()
   $null=$script:stripTask.AddScript($stripWorker.ToString()).AddArgument($req.Row.FullName).AddArgument($req.Duration).AddArgument($script:stripFolder).AddArgument($req.Time)
   $script:stripAsync=$script:stripTask.BeginInvoke()
  }
 }
}
function renameClip {
 if($Library.SelectedItems.Count -ne 1){throw 'Select one clip to rename.'}
 $f=$Library.SelectedItem;if(!$f){return}
 Add-Type -AssemblyName Microsoft.VisualBasic
 $m=clipMeta $f
 $title=showTextPrompt 'Enter a display title (the original filename remains unchanged).' 'Rename clip' $m.Title
 if(!$title.Trim()){return}
 $m.Title=$title.Trim();writeClipMetadata;$script:signature=$null;refresh;if($Library.SelectedItem){updateClipHeading $Library.SelectedItem}
}
$Library.ContextMenu.Items[2].Add_Click({guard {renameClip}})
$RenameClip.Add_Click({guard {renameClip}})
function toggleFavorite {
 if($Library.SelectedItems.Count -ne 1){throw 'Select one clip to favorite.'}
 $f=$Library.SelectedItem;if(!$f){return}
 $m=clipMeta $f;$m.Favorite=!$m.Favorite;writeClipMetadata;$script:signature=$null;refresh;if($Library.SelectedItem){updateClipHeading $Library.SelectedItem}
}
$Library.ContextMenu.Items[3].Add_Click({guard {toggleFavorite}})
$FavoriteClip.Add_Click({guard {toggleFavorite}})
function decimalArg($n){$n.ToString('0.###',[Globalization.CultureInfo]::InvariantCulture)}
function checkStorage($extra){
 $gb=[int]$prefs.StorageGB
 if(!$gb){return}
 $bytes=0L
 foreach($dir in @($prefs.Folder,(Join-Path $prefs.Folder 'Exports'))){
   foreach($file in @(Get-ChildItem -LiteralPath $dir -File -Filter '*.mp4' -ErrorAction SilentlyContinue)){$bytes+=$file.Length}
 }
 if(($bytes+$extra) -gt ($gb*1000000000L)){throw 'Clip storage limit reached. Free space or raise the limit in Settings. Existing clips are safe.'}
}
$script:exportOriginal=$false
$script:exportDuration=0.0
function setExportBusy([bool]$busy){
 foreach($control in @($Export,$DiscordPreset,$YoutubePreset,$OriginalPreset)){$control.IsEnabled=!$busy}
 foreach($control in @($Limit,$ExportHeight,$ExportFps,$ExportCodec)){$control.IsEnabled=(!$busy -and !$script:exportOriginal)}
}
function pumpExportProgress {
 if(!$script:jobTask -or $script:jobTask.Tag -ne 'Export'){return}
 $lines=@(Get-Content -LiteralPath $script:jobTask.Out -Tail 30 -ErrorAction SilentlyContinue)
 $stamp=$lines|Where-Object {$_ -match '^out_time_us=\d+$'}|Select-Object -Last 1
 if($stamp -and $script:exportDuration -gt 0){
  $pct=[math]::Min(99.0,[math]::Max(0.0,100*[double]($stamp.Split('=')[1])/1000000/$script:exportDuration))
  $ExportProgress.IsIndeterminate=$false;$ExportProgress.Value=$pct
  $ExportStatus.Text=('Exporting... {0:0}%' -f $pct)
 }else{$ExportProgress.IsIndeterminate=$true;$ExportStatus.Text='Preparing export...'}
}
function setExportPreset([string]$preset){
 $script:exportOriginal=$preset -eq 'Original'
 if($preset -eq 'Discord'){$ExportCodec.SelectedItem='H.264';$Limit.Text='10';$ExportHeight.SelectedItem='720';$ExportFps.SelectedItem='60';$PresetHint.Text='Discord: 10 MB, 720p, 60 FPS'}
 elseif($preset -eq 'YouTube'){$Limit.Text='1000';$ExportHeight.SelectedItem='1080';$ExportFps.SelectedItem='60';$PresetHint.Text='YouTube: up to 1000 MB, 1080p, 60 FPS'}
 else{$PresetHint.Text='Original quality: full clip, all original tracks; trim and mixer edits are not applied.'}
 $Limit.IsEnabled=!$script:exportOriginal;$ExportHeight.IsEnabled=!$script:exportOriginal;$ExportFps.IsEnabled=!$script:exportOriginal;$ExportCodec.IsEnabled=!$script:exportOriginal
}
$DiscordPreset.Add_Click({setExportPreset 'Discord'})
$YoutubePreset.Add_Click({setExportPreset 'YouTube'})
$OriginalPreset.Add_Click({setExportPreset 'Original'})
# Conservative gameplay quality estimate, not a guarantee of visual quality.
# Match the engine's 6% container reserve and 96 kbps audio allocation.
function confirmDiscordQuality([int]$cap,[double]$seconds,[int]$height,[int]$fps){
 if($cap -gt 10){return $true}
 $aspect=16.0/9.0
 if($Player.NaturalVideoWidth -gt 0 -and $Player.NaturalVideoHeight -gt 0){$aspect=[double]$Player.NaturalVideoWidth/$Player.NaturalVideoHeight}
 $width=[math]::Max(2,2*[math]::Round($height*$aspect/2))
 $budget=$cap*1000000.0*8*0.94/$seconds-96000
 $recommended=[double]($width*$height*$fps)*0.055
 if($budget -ge $recommended){return $true}
 $modal=newThemedDialog 'Discord export quality' 510
 $warning=New-Object Windows.Controls.Border;$warning.Background=$w.Resources['Surface'];$warning.BorderBrush='#E2AD58';$warning.BorderThickness='4,0,0,0';$warning.CornerRadius='8';$warning.Padding='12';$warning.Margin='3,4,3,12'
 $warningText=New-Object Windows.Controls.TextBlock;$warningText.TextWrapping='Wrap';$warningText.FontWeight='SemiBold'
 $warningText.Text=if($budget -lt 50000){'This clip is too long to fit the selected file size.'}else{'This clip may look blurry or blocky at the selected quality.'}
 $warning.Child=$warningText;[void]$modal.Panel.Children.Add($warning)
 dialogLabel $modal.Panel ("{0:N1} seconds | {1}p / {2} FPS | {3} MB limit" -f $seconds,$height,$fps,$cap)
 $suggested=[math]::Floor($cap*1000000.0*8*0.94/($recommended+96000))
 dialogLabel $modal.Panel ("For better quality, trim to about {0} seconds, reduce frame rate or resolution, or increase the file limit. This is an estimate; quality depends on the footage." -f $suggested)
 $dialog=$modal.Window
 if($budget -lt 50000){
  $ok=New-Object Windows.Controls.Button;$ok.Content='Back to export settings';$ok.IsDefault=$true;$ok.IsCancel=$true;[void]$modal.Panel.Children.Add($ok)
  [void]$dialog.ShowDialog()
  return $false
 }
 $candidate=$null
 foreach($h in @($height,1080,720,360)|Sort-Object -Descending -Unique){
  if($h -gt $height){continue}
  foreach($rate in @(120,60,30)){
   if($rate -gt $fps){continue}
   if($h*$h*$aspect*$rate*0.055 -le $budget){$candidate=@($h,$rate);break}
  }
  if($candidate){break}
 }
 if($candidate){
  $suggest=New-Object Windows.Controls.Button;$suggest.Content="Use recommended $($candidate[0])p / $($candidate[1]) FPS"
  $suggest.Add_Click({$ExportHeight.SelectedItem=[string]$candidate[0];$ExportFps.SelectedItem=[string]$candidate[1];$dialog.DialogResult=$false}.GetNewClosure())
  [void]$modal.Panel.Children.Add($suggest)
 }
 $ok=dialogActions $modal 'Export anyway' -Confirm
 $ok.Add_Click({$dialog.DialogResult=$true}.GetNewClosure())
 return ($dialog.ShowDialog() -eq $true)
}
function newJob($kind){
 if($Library.SelectedItems.Count -ne 1){throw 'Select one clip to trim or compress. Use Drag files for multiple original clips.'}
 if($script:diagWorker){throw 'Wait for diagnostics to finish before exporting or trimming.'}
 if($script:jobTask){throw 'Another clip job is running.'}
 $f=$Library.SelectedItem;if(!$f){throw 'Select a clip first.'}
 $uid=[guid]::NewGuid().ToString('N').Substring(0,8)
 if($kind -eq 'Trim'){
 checkStorage ((Get-Item -LiteralPath $f.FullName).Length)
 if(!$Player.NaturalDuration.HasTimeSpan){throw 'Wait for playback to load.'}
 $endPos=if($null -eq $script:end){$Player.NaturalDuration.TimeSpan.TotalSeconds}else{$script:end}
 if($endPos -le $script:begin){throw 'Set the end after the start.'}
 $dest=Join-Path $prefs.Folder "$($f.BaseName)-trim-$uid.mp4"
 $script:tempTrim=Join-Path $prefs.Folder "$uid.tmp.mp4"
 $encArgs=switch($prefs.Encoder){'h264_nvenc' {@('-c:v','h264_nvenc','-preset','p1','-cq','19')} 'h264_amf' {@('-c:v','h264_amf','-quality','speed','-b:v','25M')} 'h264_qsv' {@('-c:v','h264_qsv','-preset','veryfast','-b:v','25M')} default {@('-c:v','libx264','-preset','veryfast','-crf','19')}}
 $argsList=@('-hide_banner','-loglevel','error','-nostdin','-n','-ss',(decimalArg $script:begin),'-i',$f.FullName,'-t',(decimalArg ($endPos-$script:begin)),'-map','0:v:0','-map','0:a:0?')+@($encArgs)+@('-c:a','aac','-b:a','192k','-movflags','+faststart',$script:tempTrim)
 $filter=mixFilter
 if($filter){$idx=[array]::IndexOf($argsList,'0:a:0?')-1;$argsList=@($argsList[0..($idx-1)])+@('-filter_complex',$filter,'-map','[mix]')+@($argsList[($idx+2)..($argsList.Count-1)])}
 $script:jobTask=launch 'ffmpeg.exe' $argsList 'Trim'
 }elseif($script:exportOriginal){
 $bytes=(Get-Item -LiteralPath $f.FullName).Length;checkStorage $bytes
 $dir=Join-Path $prefs.Folder 'Exports';[void][IO.Directory]::CreateDirectory($dir)
 $dest=Join-Path $dir "$($f.GameKey)-original-$uid.mp4"
 $script:exportSource=$f.FullName;$script:exported=$null;$ExportPreview.Source=$null;$Drag.Visibility='Collapsed';$Drag.IsEnabled=$false
 $script:jobTask=launch 'ffmpeg.exe' @('-hide_banner','-loglevel','error','-nostdin','-n','-i',$f.FullName,'-map','0','-c','copy','-progress','pipe:1','-nostats','-movflags','+faststart',$dest) 'Export'
 }else{
 $cap=0;if(![int]::TryParse($Limit.Text,[ref]$cap) -or $cap -lt 1 -or $cap -gt 1000){throw 'Choose a target from 1 to 1000 MB.'}
 checkStorage ($cap*1000000L)
 $dir=Join-Path $prefs.Folder 'Exports';[void][IO.Directory]::CreateDirectory($dir)
 $dest=Join-Path $dir "$($f.GameKey)-$(Get-Date -Format yyyy-MM-dd)-$uid.mp4"
 if(!$Timeline.IsEnabled -or $script:end -le $script:begin){throw 'Wait for the clip to load and choose a range.'}
 if(!(confirmDiscordQuality $cap ($script:end-$script:begin) ([int]$ExportHeight.SelectedItem) ([int]$ExportFps.SelectedItem))){return}
 $exportArgs=@('export',$f.FullName,$dest,$cap,$ExportHeight.SelectedItem,$ExportFps.SelectedItem)
 if($script:begin -gt 0 -or $script:end -lt $script:length){$exportArgs+=@((decimalArg $script:begin),(decimalArg $script:end))}
 $prefs.Limit=$Limit.Text
 $prefs.ExportHeight=[string]$ExportHeight.SelectedItem
 $prefs.ExportFps=[string]$ExportFps.SelectedItem;$prefs.ExportCodec=[string]$ExportCodec.SelectedItem
 $prefs|ConvertTo-Json|Set-Content -LiteralPath $config -Encoding UTF8
 $Drag.Visibility='Collapsed'
 $script:exported=$null
 $ExportPreview.Source=$null
 $script:exportSource=$f.FullName
 $env:GOOPCLIP_ENCODER=$prefs.Encoder
 $env:GOOPCLIP_MIX_FILTER=mixFilter
 $env:GOOPCLIP_EXPORT_CODEC=switch($prefs.ExportCodec){'HEVC (NVIDIA)'{'hevc_nvenc'} 'AV1 (NVIDIA)'{'av1_nvenc'} default{$null}}
 try{$script:jobTask=launch $engine $exportArgs 'Export'}finally{$env:GOOPCLIP_MIX_FILTER=$null;$env:GOOPCLIP_EXPORT_CODEC=$null}
 $Drag.IsEnabled=$false
 }
 $script:destination=$dest;$JobStatus.Text="$kind in progress..."
 if($kind -eq 'Export'){$script:exportDuration=if($script:exportOriginal){$script:length}else{$script:end-$script:begin};$ExportProgress.Value=0;$ExportProgress.IsIndeterminate=$true;$ExportStatus.Text='Preparing export...';setExportBusy $true}
}
$SettingsButton.Add_Click({
 if($SettingsPane.Visibility -eq 'Visible'){if(!(flushSettingsSave)){return};$SettingsPane.Visibility='Collapsed';$Workspace.Visibility='Visible';$SettingsButton.Content='Settings'}
 else{$Workspace.Visibility='Collapsed';$SettingsPane.Visibility='Visible';$SettingsButton.Content='Back to clips'}
})
$Share.Add_Click({guard {
 $Drawer.Visibility='Visible'
}})
$historyButton=New-Object Windows.Controls.Button;$historyButton.Content='Export history';$historyButton.Add_Click({guard {
 $modal=newThemedDialog 'Export history' 600
 $files=@(Get-ChildItem -LiteralPath (Join-Path $prefs.Folder 'Exports') -Filter '*.mp4' -File -ErrorAction SilentlyContinue|Sort-Object LastWriteTime -Descending)
 if(!$files.Count){dialogLabel $modal.Panel 'No exports yet.'}
 foreach($file in $files){
  $button=New-Object Windows.Controls.Button;$button.Content=('{0} | {1:N2} MB | {2:g}' -f $file.Name,($file.Length/1MB),$file.LastWriteTime);$button.Tag=$file.FullName
  $button.Add_Click({param($sender,$e)if(Test-Path -LiteralPath $sender.Tag){Start-Process explorer.exe -ArgumentList ('/select,"'+$sender.Tag+'"')}})
  [void]$modal.Panel.Children.Add($button)
 }
 [void]$modal.Window.ShowDialog()
}})
[void]$cards['Storage'].Children.Add($historyButton)
$CloseShare.Add_Click({$Drawer.Visibility='Collapsed'})
$Trim.Add_Click({guard {newJob 'Trim'}});$Export.Add_Click({guard {newJob 'Export'}})
$dragVideo={param($sender,$e)
 if($Drawer.Visibility -eq 'Visible' -and $Drag.Visibility -eq 'Visible' -and $e.LeftButton -eq 'Pressed' -and $script:exported -and (Test-Path -LiteralPath $script:exported)){
 $data=New-Object Windows.DataObject;$data.SetData([Windows.DataFormats]::FileDrop,[string[]]@($script:exported));[void][Windows.DragDrop]::DoDragDrop($sender,$data,[Windows.DragDropEffects]::Copy)
}}
$Drag.Add_PreviewMouseMove($dragVideo)
$Player.Add_PreviewMouseMove($dragVideo)
# Non-activating, short-lived save banner. No change to the capture engine.
$banner=New-Object Windows.Window
$banner.WindowStyle='None';$banner.AllowsTransparency=$true;$banner.ResizeMode='NoResize';$banner.ShowInTaskbar=$false;$banner.ShowActivated=$false;$banner.Topmost=$true;$banner.IsHitTestVisible=$false;$banner.Background='Transparent'
$bannerCard=New-Object Windows.Controls.Border;$bannerCard.CornerRadius='12';$bannerCard.Padding='18,10'
$bannerText=New-Object Windows.Controls.TextBlock;$bannerText.FontSize=17;$bannerText.FontWeight='SemiBold';$bannerText.TextWrapping='Wrap';$bannerText.VerticalAlignment='Center';$bannerText.TextAlignment='Center';$bannerCard.Child=$bannerText;$banner.Content=$bannerCard
$bannerTimer=New-Object Windows.Threading.DispatcherTimer
$bannerTimer.Interval=[timespan]::FromSeconds(2.5)
$bannerTimer.Add_Tick({$bannerTimer.Stop();$banner.Hide()})
function showSaveBanner($style,$message=$(if($prefs.BannerPreset -eq 'Custom'){$prefs.BannerText}else{$prefs.BannerPreset})){
 $message=([string]$message).Trim()
 if(!$message){$message='Goop Clipped'}
 if($message.Length -gt 120){$message=$message.Substring(0,120)}
 $bannerCard.Background=$w.Resources['Panel'];$bannerText.Foreground=$w.Resources['Text'];$bannerCard.BorderBrush=$w.Resources['Accent'];$bannerCard.BorderThickness='0';$bannerCard.CornerRadius='12'
 $banner.Width=280;$banner.MinHeight=76;$banner.SizeToContent='Height';$bannerText.Text=$message;$bannerText.FontSize=17
 switch($style){
   'Compact' {$banner.Width=210;$banner.MinHeight=48}
   'Accent strip' {$bannerCard.BorderThickness='5,0,0,0';$bannerCard.CornerRadius='6'}
   'Minimal' {$banner.Width=175;$banner.MinHeight=42;$bannerText.FontSize=15}
 }
 $area=[Windows.SystemParameters]::WorkArea
 $position=[string]$fieldsMap.BannerPosition.SelectedItem
 $banner.Show();$banner.UpdateLayout()
 $banner.Left=if($position -like '*left'){$area.Left+18}elseif($position -like '*center'){$area.Left+($area.Width-$banner.ActualWidth)/2}else{$area.Right-$banner.ActualWidth-18}
 $banner.Top=if($position -like 'Bottom*'){$area.Bottom-$banner.ActualHeight-18}else{$area.Top+18}
 $bannerTimer.Stop();$bannerTimer.Start()
}
function pumpReplayEvents {
 if(!$script:rec -or !$script:replayLog){return}
 foreach($line in $script:replayLog.Read($script:rec.Out)){
  if($line -like 'Replay buffering*'){
   if(!$script:startupReadyLogged){$script:startupReadyLogged=$true;startupMark 'Replay buffering reported by engine'}
   if($Toggle.IsEnabled){$Dot.Fill='MediumSeaGreen';$Status.Text="Replay active  |  Last $($script:activeCaptureSeconds)s  |  $($prefs.Hotkey)$(if($script:activeProfile){"  |  $script:activeProfile"})";$tray.Text='GoopClip - Replay active'}
  }elseif($line -eq 'Recording started.'){
   $ManualRecord.Content='Stop recording';$JobStatus.Text='Manual recording started'
   if($prefs.RecordNotify -eq 'On'){showSaveBanner $prefs.BannerStyle 'Recording started';if($prefs.SaveSound -eq 'On'){playSaveTone $prefs.SoundChoice}}
  }elseif($line -like 'Recording stopping*'){
   $ManualRecord.Content='Finishing recording...';$ManualRecord.IsEnabled=$false
   if($prefs.RecordNotify -eq 'On'){showSaveBanner $prefs.BannerStyle 'Recording stopped - saving';if($prefs.SaveSound -eq 'On'){playSaveTone $prefs.SoundChoice}}
  }elseif($line -eq 'Recording saved.' -or $line -like 'Recording rejected:*' -or $line -like 'Recording failed:*'){
   $ManualRecord.Content='Record';$ManualRecord.IsEnabled=$true;$JobStatus.Text=$line
   if($prefs.RecordNotify -eq 'On'){showSaveBanner $prefs.BannerStyle $line}
  }elseif($line -like 'Replay metrics:*'){$script:replayMetrics=$line;$Status.ToolTip=$line
  }elseif($line -like 'Encoder metrics:*'){$script:encoderMetrics=$line;$Status.ToolTip="$($script:replayMetrics)\n$line";if($line -match 'speed=([0-9.]+)x' -and [double]$Matches[1] -lt 0.8){$Dot.Fill='Orange'}else{$Dot.Fill='MediumSeaGreen'}
  }elseif($line -match '^Clip accepted: (\d+)s$'){
   $seconds=$Matches[1]
   $message=if($prefs.BannerPreset -eq 'Custom'){$prefs.BannerText}else{$prefs.BannerPreset}
   if($prefs.SaveBanner -eq 'On'){$suffix=" - $($seconds)s";$message=[string]$message;if($message.Length -gt (120-$suffix.Length)){$message=$message.Substring(0,120-$suffix.Length)};showSaveBanner $prefs.BannerStyle ($message+$suffix)}
   if($prefs.SaveSound -eq 'On'){playSaveTone $prefs.SoundChoice}
   $JobStatus.Text='Saving clip...'
  }elseif($line -like 'Saved *'){
   $JobStatus.Text='Clip saved'
   $script:signature=$null
   if($w.IsVisible -and $w.WindowState -ne 'Minimized'){refresh}
  }elseif($line -like 'Clip rejected:*' -or $line -like 'Clip failed:*'){
   $JobStatus.Text=$line
   if($prefs.SaveBanner -eq 'On'){showSaveBanner $prefs.BannerStyle $line}
  }elseif($line -like 'Clip source *'){trackSource $line}
 }
}
$script:reviewGames=@{}
$script:seenSources=@{}
$script:replayRetryAt=$null;$script:replayRetries=0
function autoReplayTick {
 if($SmokeTest -or $script:quit -or $script:rec -or $script:diagWorker -or $script:jobTask -or $script:settingsDirty -or $script:recoveryTask -or ($script:updateMode -eq 'Install' -and $script:updateWorker)){return}
 if($script:replayRetryAt){
  if($script:manualStopped){$script:replayRetryAt=$null;return}
  if([datetime]::Now -lt $script:replayRetryAt){return}
  $script:replayRetryAt=$null
  try{startReplay -Automatic}catch{scheduleReplayRetry;throw}
  return
 }
 if($prefs.ReplayAuto -eq 'On launch'){
   if(!$script:autoLaunchDone -and !$script:manualStopped){$script:autoLaunchDone=$true;startReplay -Automatic}
 }elseif($prefs.ReplayAuto -eq 'When listed game runs'){
   $names=@($prefs.GameApps.Split(',')|ForEach-Object {$_.Trim() -replace '\.exe$',''}|Where-Object {$_})
   $running=$false
   foreach($name in $names){if(Get-Process -Name ([System.Management.Automation.WildcardPattern]::Escape($name)) -ErrorAction SilentlyContinue){$running=$true;break}}
   if(!$running){$script:manualStopped=$false;$script:autoGameAttempted=$false;return}
   if(!$script:manualStopped -and !$script:autoGameAttempted){$script:autoGameAttempted=$true;startReplay -Automatic}
 }
}
function scheduleReplayRetry {
 if($prefs.ReplayRecovery -ne 'On' -or $script:manualStopped -or $script:quit -or $script:replayRetries -ge 3){return}
 $script:replayRetries++;$script:replayRetryAt=[datetime]::Now.AddSeconds(3*$script:replayRetries)
 $Status.Text="Replay interrupted - retry $($script:replayRetries)/3 scheduled"
}
function trackSource($line){
 if($script:seenSources.ContainsKey($line)){return}
 $script:seenSources[$line]=$true
 if($prefs.ReviewAfterGame -ne 'On' -or $line -notmatch '^Clip source (\d+) (.+)$'){return}
 $sourcePid=[int]$Matches[1];$path=$Matches[2]
 if(!$sourcePid){return}
 $game=[IO.Path]::GetFileNameWithoutExtension($path) -replace '-clip-\d+-\d+.*$',''
 if($game -match '^(Desktop|Gameplay|chrome|msedge|firefox|brave|opera|discord|spotify|explorer|powershell|pwsh|GoopClip|steam|LeagueClient|RiotClientServices|WindowsTerminal|cmd|notepad|obs64)$'){return}
 if(!$script:reviewGames.ContainsKey($sourcePid)){
   $p=Get-Process -Id $sourcePid -ErrorAction SilentlyContinue
   if($p){try{$null=$p.Handle}catch{$p=$null}}
   $script:reviewGames[$sourcePid]=@{Process=$p;Game=$game;File=[IO.Path]::GetFileName($path)}
 }else{$script:reviewGames[$sourcePid].File=[IO.Path]::GetFileName($path)}
}
function reviewExitedGames {
 if($script:quit){return}
 foreach($key in @($script:reviewGames.Keys)){
   $entry=$script:reviewGames[$key]
   if($entry.Process -and !$entry.Process.HasExited){continue}
   [void]$script:reviewGames.Remove($key)
   if($entry.Process){$entry.Process.Dispose()}
   if($prefs.ReviewAfterGame -ne 'On'){continue}
   $script:selectedGame=$entry.Game
   $script:signature=$null
   showMainWindow
   $SettingsPane.Visibility='Collapsed';$Workspace.Visibility='Visible';$SettingsButton.Content='Settings'
   refresh
   $row=$Library.Items|Where-Object Name -eq $entry.File|Select-Object -First 1
   if($row){$Library.SelectedItem=$row}
   $JobStatus.Text="New clips from $($entry.Game)"
   [void]$w.Activate()
 }
}
# The launcher signals this event when the user opens an already-running app.
$script:showRequest=$null
try{$script:showRequest=[Threading.EventWaitHandle]::OpenExisting('Local\GoopClip.ShowWindow')}catch{}
function showMainWindow {
 if($script:quit){return}
 $w.ShowInTaskbar=$true
 $w.WindowState='Normal'
 $w.Show()
 $script:signature=$null
 refresh
 [void]$w.Activate()
}
$tray=New-Object Windows.Forms.NotifyIcon;$script:trayIcon=$null
if(Test-Path -LiteralPath $iconFile){try{$script:trayIcon=New-Object Drawing.Icon($iconFile)}catch{}}
$tray.Icon=if($script:trayIcon){$script:trayIcon}else{[Drawing.SystemIcons]::Application};$tray.Text='GoopClip - Replay off';$tray.Visible=$true
$menu=New-Object Windows.Forms.ContextMenuStrip
[void]$menu.Items.Add('Open GoopClip',$null,{guard {showMainWindow}})
[void]$menu.Items.Add('Start / stop replay',$null,{guard {if($script:rec){stopReplay}else{startReplay}}})
[void]$menu.Items.Add('Start / stop recording',$null,{guard {toggleManualRecording}})
function takeScreenshot {
 $screens=[Windows.Forms.Screen]::AllScreens
 $index=if($script:rec){$script:activeMonitor}else{[int]$prefs.Monitor}
 if($index -ge $screens.Count){throw 'Screenshot monitor is unavailable.'}
 $screen=$screens[$index].Bounds
 $dir=Join-Path $prefs.Folder 'Screenshots';[void][IO.Directory]::CreateDirectory($dir)
 $game=detectedGame;$label=if($game){$game.ProcessName}else{'Desktop'}
 $path=Join-Path $dir ("$label-"+[datetime]::Now.ToString('yyyyMMdd-HHmmss-fff')+'.png')
 $bitmap=New-Object Drawing.Bitmap($screen.Width,$screen.Height)
 try{$graphics=[Drawing.Graphics]::FromImage($bitmap);try{$graphics.CopyFromScreen($screen.Location,[Drawing.Point]::Empty,$screen.Size)}finally{$graphics.Dispose()};$bitmap.Save($path,[Drawing.Imaging.ImageFormat]::Png)}finally{$bitmap.Dispose()}
 $JobStatus.Text="Screenshot saved: $path"
 if($prefs.SaveBanner -eq 'On'){showSaveBanner $prefs.BannerStyle 'Screenshot saved'}
}
function screenshotTick {
 if(!$prefs.ScreenshotHotkey){$script:screenshotHeld=$false;return}
 $parts=(canonicalReplayKey $prefs.ScreenshotHotkey).Split('+');$key=$parts[-1]
 $vk=if($key -match '^F(\d+)$'){111+[int]$Matches[1]}else{[int][char]$key}
 $pressed=[GoopForeground]::GetAsyncKeyState($vk) -lt 0
 foreach($pair in @('CTRL|17','SHIFT|16','ALT|18','WIN|91')){
  $name,$code=$pair.Split('|');$down=[GoopForeground]::GetAsyncKeyState([int]$code) -lt 0
  if($name -eq 'WIN'){$down=$down -or [GoopForeground]::GetAsyncKeyState(92) -lt 0}
  if($down -ne ($parts -contains $name)){$pressed=$false}
 }
 if($pressed -and !$script:screenshotHeld){$script:screenshotHeld=$true;takeScreenshot}
 $script:screenshotHeld=$pressed
}
[void]$menu.Items.Add('Take screenshot',$null,{guard {takeScreenshot}})
function quitGoopClip {if(!(flushSettingsSave)){[void](showAppMessage $settingsSaveStatus.Text 'GoopClip settings');return};$script:quit=$true;$w.Close()}
$QuitButton.Add_Click({guard {quitGoopClip}})
[void]$menu.Items.Add('Quit GoopClip',$null,{guard {quitGoopClip}});$tray.ContextMenuStrip=$menu
$tray.Add_DoubleClick({guard {showMainWindow}})
function hideMainWindow {
 if($script:quit){return}
 try{$Player.Pause();$script:playing=$false;syncLiveMix -Seek}catch{Write-Warning $_.Exception.Message}
 $w.ShowInTaskbar=$false
 $w.Hide()
}
$w.ShowInTaskbar=(!$StartInTray -or $SmokeTest)
# Minimize is normal Windows taskbar behavior. Only X hides to the tray.
$w.Add_StateChanged({if($w.WindowState -eq 'Minimized'){
 try{$Player.Pause();$script:playing=$false;syncLiveMix -Seek}catch{Write-Warning $_.Exception.Message}
}})
$w.Add_Closed({[Windows.Threading.Dispatcher]::CurrentDispatcher.BeginInvokeShutdown([Windows.Threading.DispatcherPriority]::Background)})
$w.Add_Closing({param($sender,$eventArgs)
 # A normal window close is not an application exit. Defer hiding until
 # WPF has finished processing the canceled Closing event.
 if(!$SmokeTest -and !$script:quit){
  $eventArgs.Cancel=$true
  [void]$w.Dispatcher.BeginInvoke([Windows.Threading.DispatcherPriority]::Normal,[Action]{hideMainWindow})
  return
 }
 if($script:jobTask -or $script:rec -or $script:audioTask -or $script:recoveryTask){$eventArgs.Cancel=$true;$script:quit=$true;stopReplay;$JobStatus.Text='Finishing background work before exit'}
})
$timer=New-Object Windows.Threading.DispatcherTimer;$timer.Interval=[timespan]::FromMilliseconds(400);$tick=0
$timer.Add_Tick({
 try{
 pumpLiveMix
 pumpWaveforms
 pumpFramePreview
 pumpEditorThumbnails
 pumpDiagnostics
 pumpUpdates
 pumpRecovery
 pumpDuplicateScan

 if($script:showRequest -and $script:showRequest.WaitOne(0)){showMainWindow}
 $script:tick++
 if($script:tick -eq 1 -or ($script:tick % 5) -eq 0){
   if($w.IsVisible -and $w.WindowState -ne 'Minimized'){refresh}
   reviewExitedGames
   if($prefs.UpdateChecks -eq 'On' -and !$script:updateWorker -and !$script:updateCandidate -and !$script:quit -and ([datetime]::Now-$script:lastUpdateCheck).TotalHours -ge 6){checkUpdates}
   try{autoCleanupTick}catch{Write-Warning $_.Exception.Message}
   try{autoReplayTick}catch{
     $Status.Text="Automatic replay failed: $($_.Exception.Message)"
     $JobStatus.Text=$Status.Text
     $tray.Text='GoopClip - automatic replay failed'
     Write-Warning $Status.Text
   }
 }
 if($script:rec){
 pumpReplayEvents
 if(([datetime]::Now-$script:replayStartedAt).TotalMinutes -gt 2){$script:replayRetries=0}
 if($rec.Process.HasExited){$old=$script:rec;$script:rec=$null;$ManualRecord.Content='Record';$ManualRecord.IsEnabled=$true;Remove-Item -LiteralPath $script:recordPath -ErrorAction SilentlyContinue;$Fields.IsEnabled=$true;$Toggle.IsEnabled=$true;$Toggle.Content='Start replay';$Dot.Fill='Gray';$Status.Text="Replay off  |  $($prefs.Hotkey)";$tray.Text="GoopClip - Replay off";Remove-Item -LiteralPath $stopPath -ErrorAction SilentlyContinue;$failedPid=$old.Process.Id;try{finish $old}catch{$JobStatus.Text=$_.Exception.Message;scheduleReplayRetry;if($prefs.ReplayRecovery -eq 'On' -and !$script:manualStopped -and !$script:quit){$retained=@(retainedRecordings|Where-Object {$_.Parent.Name -like ".goopclip-buffer-$failedPid-*"});if($retained.Count){$script:autoRecoveryRunning=$true;try{startRecordingRecovery ($retained[-1].FullName)}catch{$script:autoRecoveryRunning=$false;Write-Warning $_.Exception.Message}}}}}
 }
 pumpExportProgress
 if($script:jobTask -and $jobTask.Process.HasExited){$old=$script:jobTask;$script:jobTask=$null;try{finish $old;if($old.Tag -eq 'Trim'){checkStorage 0;[IO.File]::Move($tempTrim,$destination);refresh}elseif($old.Tag -eq 'MixPreview'){if($Library.SelectedItem.FullName -eq $script:mixSource){$Player.Close();if($script:mixPreviewFile){Remove-Item -LiteralPath $script:mixPreviewFile -ErrorAction SilentlyContinue};$script:mixPreviewFile=$destination;$script:previewSwitch=$true;$script:playing=$false;$Player.Source=[uri]$destination;$Player.Play();$Player.Pause()}else{Remove-Item -LiteralPath $destination -ErrorAction SilentlyContinue}}else{if($Library.SelectedItem.FullName -eq $script:exportSource){$script:exported=$destination;$Drag.IsEnabled=$true;$DragLabel.Text=('Drag exported video - {0:N2} MB' -f ((Get-Item -LiteralPath $destination).Length/1000000));$Drag.ToolTip=$destination;$Drag.Visibility='Visible';$id=[guid]::NewGuid().ToString('N');$pending.Enqueue([pscustomobject]@{FullName=$destination;Thumb=$null;Jpg=(Join-Path $cacheDir "$id.jpg");SecondsFile=(Join-Path $cacheDir "$id.duration");Clock='';Detail=''})}};$JobStatus.Text="Ready: $destination";if($old.Tag -eq 'Export'){$ExportProgress.Value=100;$ExportStatus.Text='Export complete'}}catch{if($old.Tag -eq 'Export'){$ExportProgress.Value=0;$ExportStatus.Text=$_.Exception.Message;Remove-Item -LiteralPath $destination -ErrorAction SilentlyContinue;if($_.Exception.Message -match 'Could not meet file size limit|Target too small'){[void](showAppMessage 'The video could not fit the selected size limit. Try trimming the clip, reducing resolution or frame rate, or choosing a larger file limit.' 'Export size limit')}};throw}finally{if($old.Tag -eq 'Export'){$ExportProgress.IsIndeterminate=$false;setExportBusy $false};if($old.Tag -eq 'Trim'){Remove-Item -LiteralPath $tempTrim -ErrorAction SilentlyContinue}}}
 if($script:quit -and !$script:rec -and !$script:jobTask -and !$script:audioTask -and !$script:recoveryTask){$w.Close()}
 }catch{$JobStatus.Text=$_.Exception.Message;$Status.Text=$_.Exception.Message;Write-Warning $_.Exception.Message;if(!$script:rec){$tray.Text='GoopClip - check replay status'}}
})
$eventTimer=New-Object Windows.Threading.DispatcherTimer;$eventTimer.Interval=[timespan]::FromMilliseconds(100)
$eventTimer.Add_Tick({try{pumpReplayEvents;if(!$SmokeTest){screenshotTick}}catch{Write-Warning $_.Exception.Message}})
$previewTimer=New-Object Windows.Threading.DispatcherTimer;$previewTimer.Interval=[timespan]::FromMilliseconds(100)
$previewTimer.Add_Tick({try{pumpPreviews}catch{}})
$timelineTimer=New-Object Windows.Threading.DispatcherTimer;$timelineTimer.Interval=[timespan]::FromMilliseconds(33)
$timelineTimer.Add_Tick({if($w.IsVisible -and $Timeline.IsEnabled -and $script:playing -and !$script:dragMode){$script:point=$Player.Position.TotalSeconds;drawTimeline}})
paint;if(!$StartInTray -or $SmokeTest){refresh}
if(!$SmokeTest){try{
 $retained=@(retainedRecordings)
 if($retained.Count){$recoverRecording.Content="Recover interrupted recording ($($retained.Count) found)";$JobStatus.Text='Interrupted recording found. Use Settings > Storage to recover it when ready.'}
}catch{Write-Warning $_.Exception.Message}}
startupMark 'Desktop ready; starting dispatcher timers';if(!$SmokeTest -and $prefs.UpdateChecks -eq 'On'){checkUpdates};$timer.Start();$eventTimer.Start();$previewTimer.Start();$timelineTimer.Start()
try{if($SmokeTest){$w.Show();$w.UpdateLayout();$modalProbe=newThemedDialog 'UI smoke test';$modalProbe.Window.Close();$w.Close();Write-Output 'Desktop controls initialized'}else{if(!$StartInTray){$w.Show();refresh};[Windows.Threading.Dispatcher]::Run()}}finally{
 $settingsSaveTimer.Stop();$timer.Stop();$eventTimer.Stop();$previewTimer.Stop();$timelineTimer.Stop();$bannerTimer.Stop()
 $tray.Dispose()
 if($script:trayIcon){$script:trayIcon.Dispose()}
 [GoopTaskbar]::Release()
 if($script:showRequest){$script:showRequest.Dispose()}
 if($script:duplicateWorker){try{$script:duplicateWorker.Stop()}finally{$script:duplicateWorker.Dispose()}}
 if($script:updateWorker){try{$script:updateWorker.Stop()}finally{$script:updateWorker.Dispose()}}
 if($script:diagWorker){try{$script:diagWorker.Stop()}finally{$script:diagWorker.Dispose()}}
 try{closeLiveMix}catch{}
 if($script:rec){try{stopReplay;$null=$script:rec.Process.WaitForExit(8000)}catch{}}
 if($script:worker){try{$script:worker.Stop()}finally{$script:worker.Dispose()}}
 if($script:waveTask){try{$script:waveTask.Stop()}finally{$script:waveTask.Dispose()}}
 if($script:stripTask){try{$script:stripTask.Stop()}finally{$script:stripTask.Dispose()};Remove-Item -LiteralPath $script:stripFolder -Recurse -Force -ErrorAction SilentlyContinue}
 if($script:frameTask){try{$script:frameTask.Stop()}finally{$script:frameTask.Dispose()};Remove-Item -LiteralPath $script:frameOutput -ErrorAction SilentlyContinue}
 foreach($entry in $script:reviewGames.Values){if($entry.Process){$entry.Process.Dispose()}}
 try{$Player.Close()}catch{}
 if($script:mixPreviewFile){Remove-Item -LiteralPath $script:mixPreviewFile -ErrorAction SilentlyContinue}
 try{$banner.Close()}catch{}
 if($SmokeTest){Remove-Item -LiteralPath $state -Recurse -Force -ErrorAction SilentlyContinue}
}
,''}|Sort-Object Count -Descending)){
  $bytes=($group.Group|Measure-Object Length -Sum).Sum
  $recordings=@($group.Group|Where-Object {$_.Name -like '*-recording.mp4'}).Count
  $paths=@($group.Group.FullName);$cached=@($known.Values|Where-Object {$_.FullName -in $paths -and $_.DurationSeconds -gt 0}|Group-Object FullName|ForEach-Object {$_.Group[0]});$duration=($cached|Measure-Object DurationSeconds -Sum).Sum
  dialogLabel $modal.Panel ("{0} | {1} clips | {2} recordings | {3:N2} GB" -f $group.Name,($group.Count-$recordings),$recordings,($bytes/1e9))
  if($cached.Count){dialogLabel $modal.Panel ("Indexed footage: {0:N1} minutes ({1}/{2} videos)" -f ($duration/60),$cached.Count,$group.Count)}
 }
 if(!$files.Count){dialogLabel $modal.Panel 'No saved videos yet.'}
 [void]$modal.Window.ShowDialog()
}})
[void]$cards['Storage'].Children.Add($statsButton)
$screenshotGallery=New-Object Windows.Controls.Button;$screenshotGallery.Content='Screenshot gallery'
$screenshotGallery.Add_Click({guard {
 $modal=newThemedDialog 'Screenshots' 640
 $files=@(Get-ChildItem -LiteralPath (Join-Path $prefs.Folder 'Screenshots') -File -Filter '*.png' -ErrorAction SilentlyContinue|Sort-Object LastWriteTime -Descending)
 if(!$files.Count){dialogLabel $modal.Panel 'No screenshots yet.'}
 foreach($file in $files){
  $row=New-Object Windows.Controls.DockPanel;$row.Margin='0,3'
  $img=New-Object Windows.Controls.Image;$img.Width=100;$img.Height=58;$img.Margin='3,0,8,0'
  $bmp=New-Object Windows.Media.Imaging.BitmapImage;$bmp.BeginInit();$bmp.CacheOption='OnLoad';$bmp.DecodePixelWidth=200;$bmp.UriSource=[uri]$file.FullName;$bmp.EndInit();$img.Source=$bmp
  [void]$row.Children.Add($img)
  $copy=New-Object Windows.Controls.Button;$copy.Content='Copy file';$copy.Tag=$file.FullName;$copy.Add_Click({param($sender,$e)$list=New-Object Collections.Specialized.StringCollection;[void]$list.Add([string]$sender.Tag);[Windows.Clipboard]::SetFileDropList($list)})
  [Windows.Controls.DockPanel]::SetDock($copy,'Right');[void]$row.Children.Add($copy)
  $label=New-Object Windows.Controls.Button;$label.Content=$file.Name;$label.Tag=$file.FullName;$label.Add_Click({param($sender,$e)if(Test-Path -LiteralPath $sender.Tag){Start-Process -FilePath $sender.Tag}});[void]$row.Children.Add($label)
  [void]$modal.Panel.Children.Add($row)
 }
 [void]$modal.Window.ShowDialog()
}})
[void]$cards['Storage'].Children.Add($screenshotGallery)
$script:lastCleanup=[datetime]::MinValue
function autoCleanupTick {
 if($SmokeTest -or $script:quit -or $prefs.Cleanup -ne 'On' -or !$script:metadataReadOk -or $script:rec -or $script:jobTask -or $script:recoveryTask -or $script:audioTask -or $script:settingsDirty -or $script:diagWorker){return}
 if(([datetime]::Now-$script:lastCleanup).TotalMinutes -lt 30){return}
 $script:lastCleanup=[datetime]::Now
 # Recycle only ordinary app-generated clips on a local fixed drive. Never touch recordings, exports, recovery or favorites.
 $driveRoot=[IO.Path]::GetPathRoot($prefs.Folder)
 if(!$driveRoot -or $driveRoot.StartsWith('\\') -or ([IO.DriveInfo]::new($driveRoot)).DriveType -ne [IO.DriveType]::Fixed){return}
 $days=0;if(![int]::TryParse($prefs.CleanupDays,[ref]$days) -or $days -lt 1 -or $days -gt 3650){return}
 $cutoff=[datetime]::Now.AddDays(-$days)
 $protected=@($Library.SelectedItems|ForEach-Object {$_.FullName})+@($script:activeClip)
 Add-Type -AssemblyName Microsoft.VisualBasic
 $count=0
 foreach($file in @(Get-ChildItem -LiteralPath $prefs.Folder -File -Filter '*.mp4' -ErrorAction SilentlyContinue)){
  if($file.Name -notmatch '^(?:.+-)?clip-\d+-\d+\.mp4$' -or $file.LastWriteTime -ge $cutoff -or $file.FullName -in $protected){continue}
  if($file.Attributes -band [IO.FileAttributes]::ReparsePoint){continue}
  $meta=$script:clipMetadata[$file.FullName]
  if($meta -and $meta.Favorite){continue}
  try{[Microsoft.VisualBasic.FileIO.FileSystem]::DeleteFile($file.FullName,'OnlyErrorDialogs','SendToRecycleBin','ThrowException');$count++}catch{Write-Warning $_.Exception.Message}
 }
 if($count){$script:signature=$null;$JobStatus.Text="Recycled $count old non-favorited clips."}
}
$versionFile=Join-Path $root 'VERSION.txt'
$appVersion=if(Test-Path -LiteralPath $versionFile){(Get-Content -LiteralPath $versionFile -Raw).Trim()}else{'0.1.0-beta.31'}
$versionText=New-Object Windows.Controls.TextBlock;$versionText.Text="Installed version: $appVersion";$versionText.Margin='4,8'
[void]$cards['Updates'].Children.Add($versionText)
$updateButton=New-Object Windows.Controls.Button;$updateButton.Content='Check for updates';hoverHelp $updateButton 'Check the trusted update folder or official releases for a newer version.'
[void]$cards['Updates'].Children.Add($updateButton)
$updateStatus=New-Object Windows.Controls.TextBlock;$updateStatus.TextWrapping='Wrap';$updateStatus.Margin='4,6';[void]$cards['Updates'].Children.Add($updateStatus)
$releaseButton=New-Object Windows.Controls.Button;$releaseButton.Content='Open official release page';hoverHelp $releaseButton 'Open the official GoopClip GitHub releases page.';$releaseButton.Visibility='Collapsed'
$releaseButton.Add_Click({Start-Process 'https://github.com/Harts9696/Goop-Clip/releases'})
[void]$cards['Updates'].Children.Add($releaseButton)
$installUpdate=New-Object Windows.Controls.Button;$installUpdate.Content='Install verified update';hoverHelp $installUpdate 'Verify the installer checksum, close GoopClip and launch Setup after confirmation.';$installUpdate.Visibility='Collapsed'
[void]$cards['Updates'].Children.Add($installUpdate)
$script:updateCandidate=$null
function checkUpdates {
 if($script:updateWorker){return}
 $script:updateCandidate=$null;$installUpdate.Visibility='Collapsed';$releaseButton.Visibility='Collapsed'
 $updateButton.IsEnabled=$false;$updateStatus.Text='Checking for updates...'
 $script:updateWorker=[PowerShell]::Create()
 $null=$script:updateWorker.AddScript({
  param($current,$folder,$flavor)
  function rank($tag){
   if($tag -match '^v?(\d+)\.(\d+)\.(\d+)(?:-beta\.(\d+))?$'){
    $pre=if($Matches[4]){[int]$Matches[4]}else{999999}
    return [version]::new([int]$Matches[1],[int]$Matches[2],[int]$Matches[3],$pre)
   }
  }
  try{
   if($folder){
    if(!(Test-Path -LiteralPath $folder -PathType Container)){throw 'The trusted update folder is unavailable.'}
    $best=$null;$bestRank=rank $current
    foreach($file in Get-ChildItem -LiteralPath $folder -File -Filter "$flavor*.exe" -ErrorAction Stop){
     if(!$file.Name.StartsWith($flavor,[StringComparison]::OrdinalIgnoreCase)){continue}
     $version=$file.BaseName.Substring($flavor.Length);$candidate=rank $version
     if(!$candidate -or $candidate -le $bestRank){continue}
     $sidecar=$file.FullName+'.sha256'
     if(!(Test-Path -LiteralPath $sidecar -PathType Leaf)){continue}
     $line=(Get-Content -LiteralPath $sidecar -Raw -ErrorAction Stop).Trim()
     if($line -notmatch '^([a-fA-F0-9]{64})\s+(.+)$' -or $Matches[2] -ne $file.Name){continue}
     $best=[pscustomobject]@{Path=$file.FullName;Name=$file.Name;Hash=$Matches[1].ToLowerInvariant();Version=$version};$bestRank=$candidate
    }
    if($best){return [pscustomobject]@{Message="Update available: $($best.Version). Install when ready.";Candidate=$best;Public=$false}}
    return [pscustomobject]@{Message='No newer complete installer and checksum found in the trusted folder.'}
   }
   $releases=Invoke-RestMethod -Uri 'https://api.github.com/repos/Harts9696/Goop-Clip/releases' -Headers @{'User-Agent'='GoopClip';Accept='application/vnd.github+json'} -TimeoutSec 12 -ErrorAction Stop
   $latest=$null;$latestRank=rank $current
   foreach($release in $releases){if($release.draft){continue};$candidate=rank $release.tag_name;if($candidate -and $candidate -gt $latestRank){$latest=$release;$latestRank=$candidate}}
   if($latest){return [pscustomobject]@{Message="Update available: $($latest.tag_name). Open the official release page.";Public=$true}}
   return [pscustomobject]@{Message='No newer published GoopClip release found.'}
  }catch{return [pscustomobject]@{Message="Update check unavailable: $($_.Exception.Message). For private beta use a trusted shared update folder."}}
 }).AddArgument($appVersion).AddArgument($prefs.UpdateFolder).AddArgument($(if($env:GOOPCLIP_EXTERNAL_FFMPEG -eq '1'){'GoopClip-Tester-Setup-'}else{'GoopClip-Setup-'}))
 $script:updateMode='Check';$script:updateAsync=$script:updateWorker.BeginInvoke()
}
$updateButton.Add_Click({guard {if(!(flushSettingsSave)){throw 'Correct settings before checking updates.'};checkUpdates}})
$installUpdate.Add_Click({guard {
 if(!$script:updateCandidate -or $script:updateWorker){return}
 if(!$env:GOOPCLIP_UPDATE_REQUEST){throw 'Install updates from the packaged GoopClip app.'}
 if($script:rec -or $script:jobTask -or $script:recoveryTask -or $script:audioTask){throw 'Stop replay and finish exports or recovery before installing.'}
 if(!(flushSettingsSave)){throw 'Correct settings before installing.'}
 if((showAppMessage "Install GoopClip $($script:updateCandidate.Version) from your trusted folder? GoopClip will close after verification." 'GoopClip update' -Confirm) -ne 'Yes'){return}
 $installUpdate.IsEnabled=$false;$updateButton.IsEnabled=$false;$updateStatus.Text='Copying and verifying installer...'
 $script:updateWorker=[PowerShell]::Create()
 $null=$script:updateWorker.AddScript({
  param($candidate,$directory)
  $ErrorActionPreference='Stop'
  $target=$null
  try{
   [void][IO.Directory]::CreateDirectory($directory)
   $target=Join-Path $directory $candidate.Name
   $tmp=$target+'.'+[guid]::NewGuid().ToString('N')+'.partial'
   Copy-Item -LiteralPath $candidate.Path -Destination $tmp
   if((Get-FileHash -LiteralPath $tmp -Algorithm SHA256).Hash -ne $candidate.Hash){throw 'The installer does not match its SHA256 checksum.'}
   Move-Item -LiteralPath $tmp -Destination $target -Force
   return [pscustomobject]@{Message='Installer verified.';Name=$candidate.Name;Hash=$candidate.Hash}
  }catch{return [pscustomobject]@{Message="Update not installed: $($_.Exception.Message)"}}
  finally{if($tmp){Remove-Item -LiteralPath $tmp -ErrorAction SilentlyContinue}}
 }).AddArgument($script:updateCandidate).AddArgument((Join-Path $state 'updates'))
 $script:updateMode='Install';$script:updateAsync=$script:updateWorker.BeginInvoke()
}})
function pumpUpdates {
 if(!$script:updateWorker -or !$script:updateAsync.IsCompleted){return}
 try{
  $result=$script:updateWorker.EndInvoke($script:updateAsync)|Select-Object -Last 1
  $updateStatus.Text=$result.Message
  if($script:updateMode -eq 'Check'){
   $script:updateCandidate=$result.Candidate
   if($result.Candidate){$installUpdate.Visibility='Visible';$Status.Text=$result.Message}
   if($result.Public){$releaseButton.Visibility='Visible';$Status.Text=$result.Message}
  }elseif($result.Name){
   if($script:rec -or $script:jobTask -or $script:recoveryTask -or $script:audioTask){$updateStatus.Text='Installer verified; stop background work and click Install again.';return}
   [IO.File]::WriteAllLines($env:GOOPCLIP_UPDATE_REQUEST,[string[]]@($result.Name,$result.Hash))
   $script:quit=$true;$w.Close()
  }
 }finally{$script:updateWorker.Dispose();$script:updateWorker=$null;$updateButton.IsEnabled=$true;$installUpdate.IsEnabled=$true}
}
$settingsSaveStatus=New-Object Windows.Controls.TextBlock;$settingsSaveStatus.Text='Settings save automatically';$settingsSaveStatus.Margin='6,2,6,10';$settingsSaveStatus.TextWrapping='Wrap';$settingsSaveStatus.Opacity=.85
$Fields.Children.Insert(2,$settingsSaveStatus)
$Limit.Text=$prefs.Limit;options $ExportHeight @('360','720','1080','1440','2160') $prefs.ExportHeight;options $ExportFps @('30','60','120') $prefs.ExportFps
function canonicalReplayKey([string]$value){
 $parts=@($value.ToUpperInvariant().Split('+')|ForEach-Object {$_.Trim() -replace '^CONTROL$','CTRL'})
 $mods=@($parts|Where-Object {$_ -in 'CTRL','ALT','SHIFT','WIN'})
 $key=@($parts|Where-Object {$_ -notin 'CTRL','ALT','SHIFT','WIN'})
 if($key.Count -ne 1 -or @($mods|Sort-Object -Unique).Count -ne $mods.Count -or $key[0] -notmatch '^([A-Z0-9]|F([1-9]|10|11))$' -or (!$mods.Count -and $key[0] -notmatch '^F([1-9]|10|11)$')){throw 'Use F1-F11 alone or modifiers with a letter, digit or function key.'}
 return ((@($mods|Sort-Object)+@($key[0])) -join '+')
}
function assertAvailableReplayKey([string]$binding,$except){
 $canonical=canonicalReplayKey $binding
 if($canonical -eq 'CTRL+SHIFT+F11'){throw 'Ctrl+Shift+F11 is reserved for stopping replay.'}
 if($fieldsMap.RecordHotkey.Text -and $canonical -eq (canonicalReplayKey $fieldsMap.RecordHotkey.Text)){throw 'That shortcut is already assigned to manual recording.'}
 if($null -ne $except -and $canonical -eq (canonicalReplayKey $fieldsMap.Hotkey.Text)){throw 'That shortcut is already assigned to the primary replay.'}
 foreach($slot in $script:extraSlots){
  if($slot.Key -ne $except -and $slot.Key.Tag -and $canonical -eq (canonicalReplayKey ([string]$slot.Key.Tag))){throw 'That shortcut is already assigned to another replay duration.'}
 }
}
function validateReplayShortcuts([string]$primary,[string]$extra,[string]$postText){
 $post=0
 if(![int]::TryParse($postText,[ref]$post) -or $post -lt 0 -or $post -gt 30){throw 'Post-clip recording must be a whole number from 0 to 30 seconds.'}
 $primaryKey=canonicalReplayKey $primary
 if($primaryKey -eq 'CTRL+SHIFT+F11'){throw 'Ctrl+Shift+F11 is reserved for stopping replay.'}
 $seen=@{};$seen[$primaryKey]=$true
 $entries=@($extra.Split(';')|Where-Object {$_.Trim()})
 if($entries.Count -gt 4){throw 'Use at most four additional replay shortcuts.'}
 foreach($entry in $entries){
  $pair=$entry.Split('=');$n=0
  if($pair.Count -ne 2 -or ![int]::TryParse($pair[1].Trim(),[ref]$n) -or $n -lt 15 -or $n -gt 1200){throw 'Custom replay duration must be 15-1200 seconds.'}
  $canonical=canonicalReplayKey $pair[0]
  if($canonical -eq 'CTRL+SHIFT+F11' -or $seen.ContainsKey($canonical)){throw 'Duplicate shortcut or Ctrl+Shift+F11 (reserved for stopping replay).'}
  $seen[$canonical]=$true
 }
}
function validateRecordShortcut($settings){
 if(!$settings.RecordHotkey){return}
 $key=canonicalReplayKey $settings.RecordHotkey
 if($key -eq 'CTRL+SHIFT+F11' -or $key -eq (canonicalReplayKey $settings.Hotkey)){throw 'Manual recording shortcut conflicts with replay.'}
 foreach($entry in $settings.ExtraHotkeys.Split(';')){if($entry.Trim() -and $key -eq (canonicalReplayKey ($entry.Split('=')[0]))){throw 'Manual recording shortcut conflicts with a replay shortcut.'}}
}
function saveSettings {
 $seconds=replaySeconds
 $next=$prefs.Clone()
 foreach($k in $fieldsMap.Keys){$c=$fieldsMap[$k];$next[$k]=if($k -eq 'Seconds'){[string]$seconds}elseif($k -eq 'Mbps'){[string]$rates[[string]$c.SelectedItem]}elseif($k -in 'Mic','Playback'){$c.Text.Trim()}elseif($choices.ContainsKey($k)){[string]$c.SelectedItem}else{$c.Text.Trim()}}
 validateReplayShortcuts $next.Hotkey $next.ExtraHotkeys $next.PostRoll
 validateRecordShortcut $next
 if($next.ScreenshotHotkey){$key=canonicalReplayKey $next.ScreenshotHotkey;if($key -eq 'CTRL+SHIFT+F11' -or $key -eq (canonicalReplayKey $next.Hotkey) -or ($next.RecordHotkey -and $key -eq (canonicalReplayKey $next.RecordHotkey))){throw 'Screenshot shortcut conflicts with another shortcut.'};foreach($entry in $next.ExtraHotkeys.Split(';')){if($entry -and $key -eq (canonicalReplayKey ($entry.Split('=')[0]))){throw 'Screenshot shortcut conflicts with replay.'}}}
 $gb=0;if(![int]::TryParse($next.StorageGB,[ref]$gb) -or $gb -lt 0 -or $gb -gt 100000){throw 'Storage limit must be a whole number from 0 to 100000 GB.'}
 if(![IO.Path]::IsPathRooted($next.Folder)){throw 'Use an absolute clip folder path.'}
 foreach($key in 'MicMix','GameMix','DiscordMix'){$volume=0;if(![int]::TryParse($next[$key],[ref]$volume) -or $volume -lt 0 -or $volume -gt 100){throw 'Default mixer volumes must be whole percentages from 0 to 100.'}}
 $days=0;if(![int]::TryParse($next.CleanupDays,[ref]$days) -or $days -lt 1 -or $days -gt 3650){throw 'Cleanup age must be between 1 and 3650 days.'}
 if($next.UpdateFolder -and ![IO.Path]::IsPathRooted($next.UpdateFolder)){throw 'Use an absolute trusted update folder path.'}
 if($next.Accent -and $next.Accent -notmatch '^#[0-9a-fA-F]{6}$'){throw 'Enter an accent as #RRGGBB or leave it blank.'}
 if([string]::IsNullOrWhiteSpace($next.BannerText)){$next.BannerText='Goop Clipped'}
 $next.Limit=$Limit.Text;$next.ExportHeight=[string]$ExportHeight.SelectedItem;$next.ExportFps=[string]$ExportFps.SelectedItem
 $tmp=$config+'.tmp';$next|ConvertTo-Json|Set-Content -LiteralPath $tmp -Encoding UTF8
 Move-Item -LiteralPath $tmp -Destination $config -Force
 foreach($k in $next.Keys){$prefs[$k]=$next[$k]}
}
function paint($theme=$prefs.Theme,$customAccent=$prefs.Accent) {
 $bg, $fg, $accent = switch ($theme) {
     'Midnight' { '#171B28'; '#E8EEFF'; '#A7B9FF' }
     'Light'    { '#F5F6F3'; '#202822'; '#A2DDB0' }
     'Obsidian' { '#121215'; '#F1F0F3'; '#C4C4D2' }
     'Ocean' { '#10232E'; '#E5F5FF'; '#69C7F2' }
     'Amethyst' { '#21182F'; '#F5ECFF'; '#C2A0FF' }
     'Rose' { '#2C1924'; '#FFF0F6'; '#FFA9CB' }
     'Ember' { '#2A1C17'; '#FFF0E4'; '#FFAD70' }
     'Arctic' { '#E9F2F7'; '#203440'; '#80CAE8' }
     'Slate' { '#20262D'; '#F0F4F8'; '#99B9D4' }
     'Cyberpunk' { '#191221'; '#F9E9FF'; '#FF5FD1' }
     'Crimson' { '#251719'; '#FFE9EB'; '#F27785' }
     'Royal' { '#171C39'; '#EFF0FF'; '#A3A9FF' }
     'Copper' { '#2D201B'; '#FFF0D8'; '#DFA46C' }
     'Moss' { '#20291B'; '#EBF2DA'; '#B6CC7D' }
     'Lavender' { '#F1EBFA'; '#352B4B'; '#BBA4E8' }
     'Sandstone' { '#F2E9DA'; '#443526'; '#D4AC7B' }
     'Glacier' { '#112B36'; '#DCF8FF'; '#62D7EC' }
     'Graphite' { '#202020'; '#F2F2F2'; '#AEB7C1' }
     'Neon Mint' { '#101C1A'; '#E5FFF7'; '#64FFD1' }
     default    { '#16231E'; '#EDF6EF'; '#83D6A0' }
 }
 if ($customAccent -match '^#[0-9a-fA-F]{6}$') {
     $accent = $customAccent
 }
 $w.Background = $bg
 $w.Foreground = $fg
 if(!$script:rec){$Status.Text="Replay off  |  $($prefs.Hotkey)"}
 $Toggle.Background = $accent
 $w.Resources['Text']=[Windows.Media.BrushConverter]::new().ConvertFromString($fg)
 $w.Resources['Accent']=[Windows.Media.BrushConverter]::new().ConvertFromString($accent)
 $color=[Windows.Media.ColorConverter]::ConvertFromString($accent)
 $ink=if((0.299*$color.R+0.587*$color.G+0.114*$color.B) -gt 145){'Black'}else{'White'}
 $w.Resources['Ink']=[Windows.Media.BrushConverter]::new().ConvertFromString($ink)
 $Toggle.Foreground=$ink
 $panel,$surface=switch($theme){
 'Light' {'#FDFDFC';'#E2E7E3'}
 'Midnight' {'#222637';'#34394E'}
 'Obsidian' {'#202026';'#303039'}
 'Ocean' {'#193440';'#284956'}
 'Amethyst' {'#30243F';'#493760'}
 'Rose' {'#3B2532';'#553746'}
 'Ember' {'#3C2A21';'#58402F'}
 'Arctic' {'#F8FCFF';'#D1E3EE'}
 'Slate' {'#2C363F';'#404D59'}
 'Cyberpunk' {'#261A32';'#38244A'}
 'Crimson' {'#382126';'#4D2B34'}
 'Royal' {'#22284D';'#353D69'}
 'Copper' {'#3E2D23';'#574032'}
 'Moss' {'#2F3928';'#414E34'}
 'Lavender' {'#FBF7FF';'#E0D6F0'}
 'Sandstone' {'#FFF9EF';'#E7D7C5'}
 'Glacier' {'#1A3946';'#254E5C'}
 'Graphite' {'#2D2D2D';'#404040'}
 'Neon Mint' {'#20322E';'#2C4840'}
 default {'#202A26';'#303C36'}
 }
 $w.Resources['Panel']=[Windows.Media.BrushConverter]::new().ConvertFromString($panel)
 $w.Resources['Surface']=[Windows.Media.BrushConverter]::new().ConvertFromString($surface)
}
$fieldsMap.Theme.Add_SelectionChanged({paint ([string]$fieldsMap.Theme.SelectedItem) $fieldsMap.Accent.Text})
$fieldsMap.Accent.Add_TextChanged({paint ([string]$fieldsMap.Theme.SelectedItem) $fieldsMap.Accent.Text})
Add-Type -TypeDefinition @'
using System.ComponentModel;
public sealed class GoopReplayLog {
    private long offset;
    private readonly System.Collections.Generic.List<byte> partial = new System.Collections.Generic.List<byte>();
    public string[] Read(string path) {
        var output = new System.Collections.Generic.List<string>();
        try {
            using (var f = new System.IO.FileStream(path,System.IO.FileMode.Open,System.IO.FileAccess.Read,System.IO.FileShare.ReadWrite|System.IO.FileShare.Delete)) {
                if (f.Length < offset) { offset=0; partial.Clear(); }
                f.Position=offset;
                var data=new byte[16384];
                int n, budget=262144;
                while (budget>0 && (n=f.Read(data,0,System.Math.Min(data.Length,budget)))>0) {
                    offset+=n; budget-=n;
                    for(int i=0;i<n;i++) {
                        if(data[i]==10) {
                            output.Add(System.Text.Encoding.UTF8.GetString(partial.ToArray()).TrimEnd('\r'));
                            partial.Clear();
                        } else { partial.Add(data[i]); }
                    }
                }
            }
        } catch(System.IO.IOException) { }
        return output.ToArray();
    }
}
public static class GoopMediaHelpers {
    public static System.IO.MemoryStream MakeTone(int[] tones) {
        int rate=44100, samples=(int)(rate*.22), count=samples*tones.Length;
        var mem=new System.IO.MemoryStream();
        var w=new System.IO.BinaryWriter(mem);
        w.Write(System.Text.Encoding.ASCII.GetBytes("RIFF")); w.Write(36+2*count);
        w.Write(System.Text.Encoding.ASCII.GetBytes("WAVEfmt ")); w.Write(16);
        w.Write((short)1);w.Write((short)1);w.Write(rate);w.Write(rate*2);w.Write((short)2);w.Write((short)16);
        w.Write(System.Text.Encoding.ASCII.GetBytes("data"));w.Write(count*2);
        var rng=new System.Random();
        foreach(int freq in tones) for(int i=0;i<samples;i++) {
            double env=System.Math.Min(1,i/100.0)*System.Math.Pow(1-i/(double)samples,2);
            double burst=System.Math.Exp(-i/260.0);
            double t=i/(double)rate;
            double sample;
            if(freq>=0) {
                sample=5000*env*(System.Math.Sin(2*System.Math.PI*freq*t)+.12*System.Math.Sin(2*System.Math.PI*freq*2*t));
            } else if(freq>=-3) {
                // Two closely spaced mechanical impacts: mirror/shutter opening and return.
                double gap=freq==-2?.085:freq==-3?.045:.065;
                double noise=2*rng.NextDouble()-1;
                double a=t, b=t-gap;
                double first=System.Math.Exp(-a*120)*(9000*noise+5000*System.Math.Sin(2*System.Math.PI*850*a)+3000*System.Math.Sin(2*System.Math.PI*1820*a));
                double second=b<0?0:System.Math.Exp(-b*150)*(11000*noise+4500*System.Math.Sin(2*System.Math.PI*620*b)+2500*System.Math.Sin(2*System.Math.PI*2400*b));
                double tick=t<.012?System.Math.Exp(-t*420)*4500*System.Math.Sin(2*System.Math.PI*3200*t):0;
                sample=first+second+tick;
            } else if(freq==-4) {
                sample=11000*System.Math.Exp(-t*85)*(System.Math.Sin(2*System.Math.PI*820*t)+.35*System.Math.Sin(2*System.Math.PI*1230*t));
            } else if(freq==-5) {
                sample=10000*System.Math.Exp(-t*54)*System.Math.Sin(2*System.Math.PI*(320*t+1100*t*t));
            } else if(freq==-6) {
                sample=9000*System.Math.Exp(-t*18)*System.Math.Sin(2*System.Math.PI*(300*t+2400*t*t));
            } else {
                sample=8000*System.Math.Exp(-t*20)*System.Math.Sin(2*System.Math.PI*(1700*t-3000*t*t));
            }
            sample=System.Math.Max(-30000,System.Math.Min(30000,sample));
            w.Write((short)sample);
        }
        w.Flush();mem.Position=0;return mem;
    }
    public static int[] Peaks(string file,int bins,double duration) {
        var peaks=new int[bins];
        using(var f=new System.IO.FileStream(file,System.IO.FileMode.Open,System.IO.FileAccess.Read,System.IO.FileShare.Read)) {
            long total=System.Math.Max(f.Length/2,(long)(duration*8000));
            if(total<=0)return peaks;
            var data=new byte[32768];long pos=0;int n;
            while((n=f.Read(data,0,data.Length))>0) {
                for(int i=0;i+1<n;i+=2) {
                    int v=System.Math.Abs((int)(short)(data[i]|(data[i+1]<<8)));
                    int bin=(int)System.Math.Min(bins-1,pos*bins/total);
                    if(v>peaks[bin])peaks[bin]=v;pos++;
                }
            }
        }
        return peaks;
    }
}
public sealed class GoopClipRow : INotifyPropertyChanged {
    public string FullName {get;set;}
    public string Name {get;set;}
    public string BaseName {get;set;}
    public string Game {get;set;}
    private string title;
    public string Title {get{return title;} set{title=value; Changed("Title");}}
    public bool Favorite {get;set;}
    public double DurationSeconds {get;set;}
    public long FileBytes {get;set;}
    public System.DateTime Modified {get;set;}
    public string Tags {get;set;}
    public string SortTitle {get;set;}
    public string GameKey {get;set;}
    private string subtitle;
    public string Subtitle {get{return subtitle;} set{subtitle=value; Changed("Subtitle");}}
    public string Clock {get;set;}
    public string Group {get;set;}
    public string Jpg {get;set;}
    public string SecondsFile {get;set;}
    public string TracksFile {get;set;}
    private object thumb;
    private string detail;
    public object Thumb {get{return thumb;} set{thumb=value; Changed("Thumb");}}
    public string Detail {get{return detail;} set{detail=value; Changed("Detail");}}
    public event PropertyChangedEventHandler PropertyChanged;
    private void Changed(string name) { var h=PropertyChanged; if(h!=null) h(this,new PropertyChangedEventArgs(name)); }
}
'@
$cacheDir=Join-Path $state 'previews-v3'
[void][IO.Directory]::CreateDirectory($cacheDir)
$pending=New-Object System.Collections.Queue
$known=@{}
$previewWorker={
 param($file,$jpg,$secondsFile)
 $ErrorActionPreference='Stop'
 $ErrorActionPreference='Continue'
 $fpsRaw=& ffprobe.exe -v error -select_streams v:0 -show_entries stream=avg_frame_rate -of default=noprint_wrappers=1:nokey=1 $file 2>$null
 if($LASTEXITCODE -eq 0 -and $fpsRaw){[IO.File]::WriteAllText(($secondsFile+'.fps'),[string]($fpsRaw|Select-Object -First 1))}
 $raw=& ffprobe.exe -v error -select_streams a -show_entries format=duration:stream_tags=handler_name -of json $file 2>$null
 $probe=$null
 try{$probe=($raw -join "`n")|ConvertFrom-Json}catch{}
 if($probe){[IO.File]::WriteAllText(($secondsFile+'.tracks'),($raw -join "`n"));$raw=$probe.format.duration}else{$raw=$null}
 $duration=0.0
 if($LASTEXITCODE -eq 0 -and $raw){
   [IO.File]::WriteAllText($secondsFile,[string]$raw)
   [void][double]::TryParse([string]$raw,[Globalization.NumberStyles]::Float,[Globalization.CultureInfo]::InvariantCulture,[ref]$duration)
 }
 if(Test-Path -LiteralPath $jpg){return}
 $seek=[math]::Max(0,[math]::Min($duration*0.1,1))
 $tmp=$jpg+'.tmp.jpg'
 foreach($at in @($seek,0)){
   $position=$at.ToString('0.###',[Globalization.CultureInfo]::InvariantCulture)
   & ffmpeg.exe -nostdin -loglevel error -y -ss $position -threads 1 -i $file -map 0:v:0 -frames:v 1 -vf 'scale=320:-2' -threads 1 -f image2 $tmp 2>$null
   if($LASTEXITCODE -eq 0 -and (Test-Path -LiteralPath $tmp)){
     Move-Item -LiteralPath $tmp -Destination $jpg -Force
     break
   }
 }
}
function readPreview($path){
 if(!(Test-Path -LiteralPath $path)){return}
 try{
   $bitmap=New-Object Windows.Media.Imaging.BitmapImage
   $bitmap.BeginInit()
   $bitmap.CacheOption=[Windows.Media.Imaging.BitmapCacheOption]::OnLoad
   $stream=[IO.File]::OpenRead($path)
   $bitmap.StreamSource=$stream
   try{$bitmap.EndInit()}finally{$stream.Dispose()}
   $bitmap.Freeze()
   return $bitmap
 }catch{}
}
function updatePreview($row){
 $custom=$row.Jpg+'.custom.jpg'
 $row.Thumb=if(Test-Path -LiteralPath $custom){readPreview $custom}else{readPreview $row.Jpg}
 if(Test-Path -LiteralPath $row.SecondsFile){
 $n=0.0
 if([double]::TryParse([IO.File]::ReadAllText($row.SecondsFile),[Globalization.NumberStyles]::Float,[Globalization.CultureInfo]::InvariantCulture,[ref]$n)){
 if($row -is [GoopClipRow]){$row.DurationSeconds=$n}
 $row.Detail=('{0}   {1}:{2:00}' -f $row.Clock,[math]::Floor($n/60),([int][math]::Floor($n)%60))
 }}
}
function pumpPreviews {
 if($script:worker){
 if(!$script:async.IsCompleted){return}
 try{$null=$script:worker.EndInvoke($script:async)}catch{}finally{$script:worker.Dispose();$script:worker=$null}
 updatePreview $script:inFlight
 if($prefs.LibrarySort -in 'Longest first','Shortest first'){$script:signature=$null}
 if($script:inFlight.FullName -eq $script:exported){$ExportPreview.Source=$script:inFlight.Thumb}
 if($Library.SelectedItem.FullName -eq $script:inFlight.FullName){updateMixer $Library.SelectedItem}

 }
 if($pending.Count -gt 0 -and !$script:quit ){
 $script:inFlight=$pending.Dequeue()
 $script:worker=[PowerShell]::Create()
 $null=$script:worker.AddScript($previewWorker.ToString()).AddArgument($inFlight.FullName).AddArgument($inFlight.Jpg).AddArgument($inFlight.SecondsFile)
 $script:async=$worker.BeginInvoke()
 }
}
function refresh {
 $prev=$Library.SelectedItem.FullName
 $previousPaths=@($Library.SelectedItems|ForEach-Object {$_.FullName})
 $items=@(Get-ChildItem -LiteralPath $prefs.Folder -Filter '*.mp4' -File -ErrorAction SilentlyContinue|Where-Object {$_.Name -notlike '*.tmp.mp4'}|Sort-Object LastWriteTime -Descending)
 $sig=(([datetime]::Today).Ticks.ToString()+'|'+($items.FullName -join '|'))
 if($sig -eq $script:signature){return}
 $script:signature=$sig
 $rows=@(foreach($f in $items){
 $key="$($f.FullName)|$($f.Length)|$($f.LastWriteTimeUtc.Ticks)"
 if(!$known.ContainsKey($key)){
 $hash=[Security.Cryptography.SHA256]::Create()
 try{$id=[BitConverter]::ToString($hash.ComputeHash([Text.Encoding]::UTF8.GetBytes($key))).Replace('-','')}finally{$hash.Dispose()}
 $game=$f.BaseName -replace '-clip-\d+-\d+.*$','' -replace '^clip-\d+-\d+.*$','Gameplay'
 $game=$game -replace '\.exe$',''
 $gameKey=$game
 if($f.BaseName -match '-trim-[a-f0-9]+$'){$game+=' (trim)'}
 $clock=$f.LastWriteTime.ToString('t')
 $row=New-Object GoopClipRow
 $row.FullName=$f.FullName;$row.Name=$f.Name;$row.BaseName=$f.BaseName;$row.Game=$game;$row.GameKey=$gameKey;$row.Clock=$clock;$row.Detail=$clock;$row.Group=''
 $row.Jpg=Join-Path $cacheDir "$id.jpg";$row.SecondsFile=Join-Path $cacheDir "$id.duration";$row.TracksFile=$row.SecondsFile+'.tracks'
 updatePreview $row
 $known[$key]=$row
 if(!$row.Thumb -or !(Test-Path -LiteralPath $row.SecondsFile) -or !(Test-Path -LiteralPath $row.TracksFile) -or !(Test-Path -LiteralPath ($row.SecondsFile+'.fps'))){$pending.Enqueue($row)}
 }
 $row=$known[$key];$row.FileBytes=$f.Length;$row.Modified=$f.LastWriteTime
 $meta=$script:clipMetadata[$f.FullName]
 $row.Favorite=($null -ne $meta -and [bool]$meta.Favorite)
 $title=if($meta -and $meta.Title){[string]$meta.Title}else{$row.Game}
 $row.SortTitle=$title;$row.Tags=if($meta -and $meta.PSObject.Properties['Tags']){(@($meta.Tags) -join ', ')}else{''}
 $row.Subtitle=(@(if($meta -and $meta.Title){$row.GameKey};if($row.Tags){$row.Tags}) -join ' | ')
 $row.Title=if($row.Favorite){[string][char]0x2605+' '+$title}else{$title}
 $row.Group=if($f.LastWriteTime.Date -eq [datetime]::Today){'Today'}elseif($f.LastWriteTime.Date -eq [datetime]::Today.AddDays(-1)){'Yesterday'}else{$f.LastWriteTime.ToString('MMM d, yyyy')}
 $row
 })
 if((!$w.IsVisible -or $w.WindowState -eq 'Minimized') -and !$SmokeTest){$script:signature=$null;return}
 $games=@('All games')+@($rows|ForEach-Object {$_.GameKey}|Sort-Object -Unique)
 if($games -notcontains $script:selectedGame){$script:selectedGame='All games'}
 $GameFilter.Content="$($script:selectedGame)  v"
 $menuFilter=New-Object Windows.Controls.ContextMenu
 $menuFilter.Background=$w.Resources['Panel'];$menuFilter.Foreground=$w.Resources['Text']
 foreach($gameName in $games){
   $item=New-Object Windows.Controls.MenuItem
   $item.Header=$gameName;$item.Tag=$gameName;$item.Foreground=$w.Resources['Text'];$item.Padding='12,8'
   $item.Add_Click({param($sender,$e) $script:selectedGame=[string]$sender.Tag;$script:signature=$null;refresh})
   [void]$menuFilter.Items.Add($item)
 }
 $GameFilter.ContextMenu=$menuFilter
 if($script:selectedGame -ne 'All games'){$rows=@($rows|Where-Object GameKey -eq $script:selectedGame)}
 if($script:favoritesOnly){$rows=@($rows|Where-Object Favorite)}
 $tags=@('All tags')+@($rows|ForEach-Object {$_.Tags -split ',\s*'}|Where-Object {$_}|Sort-Object -Unique)
 $tag=[string]$TagFilter.SelectedItem;if($tag -notin $tags){$tag='All tags'}
 $script:refreshingTags=$true;try{$TagFilter.Items.Clear();options $TagFilter $tags $tag}finally{$script:refreshingTags=$false}
 if($tag -ne 'All tags'){$rows=@($rows|Where-Object {$tag -in ($_.Tags -split ',\s*')})}
 $query=$ClipSearch.Text.Trim();if($query){$rows=@($rows|Where-Object {$_.Title.IndexOf($query,[StringComparison]::OrdinalIgnoreCase) -ge 0 -or $_.GameKey.IndexOf($query,[StringComparison]::OrdinalIgnoreCase) -ge 0 -or $_.Tags.IndexOf($query,[StringComparison]::OrdinalIgnoreCase) -ge 0})}
 $order=[string]$prefs.LibrarySort
 $rows=@(switch($order){'Oldest first'{$rows|Sort-Object Modified} 'Longest first'{$rows|Sort-Object DurationSeconds -Descending} 'Shortest first'{$rows|Sort-Object DurationSeconds} 'Largest first'{$rows|Sort-Object FileBytes -Descending} 'Smallest first'{$rows|Sort-Object FileBytes} 'Name A-Z'{$rows|Sort-Object SortTitle,Modified} 'Game A-Z'{$rows|Sort-Object GameKey,SortTitle} default{$rows|Sort-Object Modified -Descending}})
 $SortHint.Text=if($order -in 'Newest first','Oldest first'){"$order - grouped by date"}else{$order}
 $script:restoringSelection=$true
 try{$Library.ItemsSource=$rows
 $view=[Windows.Data.CollectionViewSource]::GetDefaultView($rows)
 if($view){$view.GroupDescriptions.Clear();if($order -in 'Newest first','Oldest first'){$view.GroupDescriptions.Add([Windows.Data.PropertyGroupDescription]::new('Group'))}}
 $chosen=$rows|Where-Object FullName -eq $prev|Select-Object -First 1
 if(!$chosen){$chosen=$rows|Where-Object {$previousPaths -contains $_.FullName}|Select-Object -First 1}
 if($chosen){$Library.SelectedItem=$chosen}elseif($rows.Count){$Library.SelectedIndex=0}else{closeLiveMix;$script:activeClip='';$script:mixPending=$null;$Player.Close();$Player.Source=$null;$ClipTitle.Text='Select a clip';$ClipGame.Text='';$FavoriteClip.IsEnabled=$false;$RenameClip.IsEnabled=$false;$EditTags.IsEnabled=$false;$BookmarkList.IsEnabled=$false;$FavoriteClip.Content=([string][char]0x2606+' Favorite');$Timeline.IsEnabled=$false;$script:length=$script:begin=$script:end=$script:point=0;$script:wavePending=$null;$script:waveCursors=@();$script:activeWavePeaks=@();$Waveforms.Children.Clear();drawTimeline}
 foreach($row in $rows){if($previousPaths -contains $row.FullName -and !$Library.SelectedItems.Contains($row)){[void]$Library.SelectedItems.Add($row)}}
 }finally{$script:restoringSelection=$false}
 updateSelection
}
$script:selectedGame='All games'
$script:favoritesOnly=$false
$sortChoices=@('Newest first','Oldest first','Longest first','Shortest first','Largest first','Smallest first','Name A-Z','Game A-Z')
if($prefs.LibrarySort -notin $sortChoices){$prefs.LibrarySort='Newest first'}
options $LibrarySort $sortChoices $prefs.LibrarySort
options $TagFilter @('All tags') 'All tags'
$LibrarySort.Add_SelectionChanged({if($LibrarySort.SelectedItem){$prefs.LibrarySort=[string]$LibrarySort.SelectedItem;persistLibrarySort;$script:signature=$null;refresh}})
$TagFilter.Add_SelectionChanged({if(!$script:refreshingTags){$script:signature=$null;refresh}})
function persistLibrarySort {
 if($SmokeTest){return}
 try{
  # Only change the persisted library sort; do not save unsaved capture controls.
  $saved=if(Test-Path -LiteralPath $config){Get-Content -LiteralPath $config -Raw|ConvertFrom-Json}else{[pscustomobject]($prefs.Clone())}
  $saved|Add-Member -NotePropertyName LibrarySort -NotePropertyValue $prefs.LibrarySort -Force
  $tmp=$config+'.tmp';$saved|ConvertTo-Json|Set-Content -LiteralPath $tmp -Encoding UTF8;Move-Item -LiteralPath $tmp -Destination $config -Force
 }catch{Write-Warning $_.Exception.Message}
}
$ClipSearch.Add_TextChanged({$script:signature=$null;refresh})
$FavoritesFilter.Add_Click({$script:favoritesOnly=!$script:favoritesOnly;$FavoritesFilter.Content=if($script:favoritesOnly){([string][char]0x2605+' Favorites only')}else{([string][char]0x2606+' Show favorites')};$script:signature=$null;refresh})
$GameFilter.Add_Click({$GameFilter.ContextMenu.PlacementTarget=$GameFilter;$GameFilter.ContextMenu.Placement='Bottom';$GameFilter.ContextMenu.IsOpen=$true})
$FindDuplicates.Add_Click({guard {
 if($script:duplicateWorker){return}
 $FindDuplicates.IsEnabled=$false;$FindDuplicates.Content='Scanning duplicates...'
 $script:duplicateWorker=[PowerShell]::Create()
 $null=$script:duplicateWorker.AddScript({
  param($folder)
  $files=@(Get-ChildItem -LiteralPath $folder -File -Filter '*.mp4' -ErrorAction SilentlyContinue|Where-Object {$_.Name -notlike '*.tmp.mp4'})
  foreach($size in @($files|Group-Object Length|Where-Object Count -gt 1)){
   $hashes=@(foreach($file in $size.Group){
    try{$hash=(Get-FileHash -LiteralPath $file.FullName -Algorithm SHA256 -ErrorAction Stop).Hash;[pscustomobject]@{Path=$file.FullName;Name=$file.Name;Hash=$hash;Modified=$file.LastWriteTime}}catch{}
   })
   foreach($group in @($hashes|Group-Object Hash|Where-Object Count -gt 1)){[pscustomobject]@{Files=@($group.Group|Sort-Object Modified,Path)}}
  }
 }).AddArgument($prefs.Folder)
 $script:duplicateAsync=$script:duplicateWorker.BeginInvoke()
}})
function pumpDuplicateScan {
 if(!$script:duplicateWorker -or !$script:duplicateAsync.IsCompleted){return}
 try{$groups=@($script:duplicateWorker.EndInvoke($script:duplicateAsync))}
 finally{$script:duplicateWorker.Dispose();$script:duplicateWorker=$null;$FindDuplicates.IsEnabled=$true;$FindDuplicates.Content='Find duplicates'}
 if(!$groups.Count){[void](showAppMessage 'No byte-identical clips found.' 'Duplicate scan');return}
 $lines=@();$extras=@()
 foreach($group in $groups){
  $files=@($group.Files)
  $favorites=@($files|Where-Object {$m=$script:clipMetadata[$_.Path];$m -and $m.Favorite})
  $keep=if($favorites.Count){$favorites[0]}else{$files[0]}
  $lines+="Keep: $($keep.Name)"
  foreach($file in $files){
   if($file.Path -eq $keep.Path){continue}
   $m=$script:clipMetadata[$file.Path]
   if($m -and $m.Favorite){$lines+="Protected favorite: $($file.Name)";continue}
   $lines+="Extra: $($file.Name)";$extras+=$file.Path
  }
  $lines+=''
 }
 $message="Found $($groups.Count) matching group(s). No files have been deleted. Favorites are protected.`n`n"+($lines -join "`n")
 if(!$extras.Count){[void](showAppMessage $message 'Duplicate scan');return}
 if((showAppMessage ($message+"`nSelect the extra copies in your library for review? You must delete them manually.") 'Duplicate scan' -Confirm) -ne 'Yes'){return}
 $script:selectedGame='All games';$script:favoritesOnly=$false;$FavoritesFilter.Content=([string][char]0x2606+' Show favorites');$ClipSearch.Text='';$TagFilter.SelectedItem='All tags';$script:signature=$null;refresh
 $script:restoringSelection=$true
 try{$Library.SelectedItems.Clear();foreach($row in $Library.Items){if($row.FullName -in $extras){[void]$Library.SelectedItems.Add($row)}}}finally{$script:restoringSelection=$false}
 updateSelection;$JobStatus.Text='Extra duplicate copies selected. Review before deleting.'
}
function guard([scriptblock]$action){try{& $action}catch{$JobStatus.Text=$_.Exception.Message;[void](showAppMessage $_.Exception.Message)}}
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
 if($task.Tag -eq 'Replay' -and $env:GOOPCLIP_AUTO_AUDIO){
   try{
     $report=@('Auto audio replay diagnostics')
     $report+=@(Get-Content -LiteralPath $task.Out -ErrorAction SilentlyContinue |
       Where-Object {$_ -match '^(Auto audio|Audio peak|Clip hotkey received)'} | Select-Object -Last 120)
     $report+=@(Get-Content -LiteralPath $task.Err -ErrorAction SilentlyContinue |
       Where-Object {$_ -match '^(Auto audio|Application audio)'} | Select-Object -Last 20)
     $report|Set-Content -LiteralPath (Join-Path $state 'last-auto-audio.log') -Encoding UTF8
   }catch{}
 }
 if(!$code){Remove-Item -LiteralPath $task.Out,$task.Err -ErrorAction SilentlyContinue}
 $task.Process.Dispose()
 if($code){throw "$($task.Tag) failed. $message (log: $($task.Err))"}
}
# Collect only on request, outside the UI thread. Probes briefly use the GPU
# and are skipped while replay or an export is active.
$Diagnostics.Add_Click({
 if($script:diagWorker){return}
 $Diagnostics.IsEnabled=$false;$Diagnostics.Content='Checking...'
 $script:diagWorker=[PowerShell]::Create()
 $null=$script:diagWorker.AddScript({
 param($enginePath,$clipFolder,$uiPid,$capturePid,$busy,$encoder,$version)
 $ErrorActionPreference='Continue'
 $lines=@("GoopClip diagnostics - $(Get-Date -Format s)","GoopClip version: $version","Selected encoder: $encoder")
 try{
   $os=Get-CimInstance Win32_OperatingSystem -ErrorAction Stop
   $lines+="Windows: $($os.Caption) ($($os.BuildNumber))"
   $lines+="RAM: $([math]::Round($os.TotalVisibleMemorySize/1MB,1)) GB total"
   $lines+=@(Get-CimInstance Win32_VideoController -ErrorAction Stop|ForEach-Object {"GPU: $($_.Name) | driver $($_.DriverVersion)"})
 }catch{$lines+="Hardware details unavailable: $($_.Exception.Message)"}
 try{
   $drive=New-Object IO.DriveInfo([IO.Path]::GetPathRoot($clipFolder))
   $lines+="Clip drive free: $([math]::Round($drive.AvailableFreeSpace/1GB,2)) GB"
 }catch{$lines+='Clip drive free: unavailable'}
 try{
   $ids=@($uiPid)
   if($capturePid){$ids+=@($capturePid);$ids+=@(Get-CimInstance Win32_Process -Filter ("ParentProcessId="+$capturePid)|ForEach-Object {$_.ProcessId})}
   $first=@{};foreach($p in @(Get-Process -Id $ids -ErrorAction SilentlyContinue)){$first[$p.Id]=$p.TotalProcessorTime.TotalSeconds}
   $watch=[Diagnostics.Stopwatch]::StartNew();Start-Sleep -Milliseconds 750
   foreach($p in @(Get-Process -Id $ids -ErrorAction SilentlyContinue)){
     if($first.ContainsKey($p.Id)){
       $cpu=100*($p.TotalProcessorTime.TotalSeconds-$first[$p.Id])/($watch.Elapsed.TotalSeconds*[Environment]::ProcessorCount)
       $lines+=('{0} ({1}): CPU {2:N1}% | working set {3:N1} MB' -f $p.ProcessName,$p.Id,$cpu,($p.WorkingSet64/1MB))
     }
   }
 }catch{$lines+='Process statistics unavailable'}
 try{
   $gpu=@(Get-CimInstance Win32_PerfFormattedData_GPUPerformanceCounters_GPUEngine -ErrorAction Stop|Where-Object {$_.Name -match '^pid_(\d+)_' -and $ids -contains [int]$Matches[1] -and $_.UtilizationPercentage -gt 0})
   foreach($group in @($gpu|Group-Object {($_.Name -split 'engtype_',2)[-1]})){
     $peak=($group.Group|Measure-Object UtilizationPercentage -Maximum).Maximum
     $lines+="GPU engine $($group.Name): peak reported busy $peak%"
   }
   if(!$gpu.Count){$lines+='GPU engine activity: no active GoopClip engines reported in sample'}
 }catch{$lines+='GPU engine counters unavailable'}
 if($busy){$lines+='Encoder test skipped during capture/export. Stop replay and retry.'}else{
   $lines+='Encoder initialization test (synthetic video; not a gameplay benchmark):'
   $probe=@(& $enginePath encoder-probe 2>$null)
   $lines+=$probe
   $recommended=@('h264_nvenc','h264_amf','h264_qsv','libx264')|Where-Object {$probe -contains "$_|available"}|Select-Object -First 1
   if($recommended){$lines+="Suggested encoder: $recommended (start with 720p/30 FPS for untested hardware)"}else{$lines+='No tested encoder could initialize.'}
 }
 $lines
 }).AddArgument($engine).AddArgument($prefs.Folder).AddArgument($PID).AddArgument($(if($script:rec){$script:rec.Process.Id}else{0})).AddArgument([bool]($script:rec -or $script:jobTask)).AddArgument($prefs.Encoder).AddArgument($appVersion)
 $script:diagAsync=$script:diagWorker.BeginInvoke()
})
function pumpDiagnostics {
 if(!$script:diagWorker -or !$script:diagAsync.IsCompleted){return}
 try{
   $report=($script:diagWorker.EndInvoke($script:diagAsync) -join [Environment]::NewLine)
   $report+="`n`nLive capture metrics:`n$($script:replayMetrics)`n$($script:encoderMetrics)"
   $report|Set-Content -LiteralPath (Join-Path $state 'diagnostics.log') -Encoding UTF8
   # Non-modal report permits stopping replay and repeating diagnostics.
   if($script:diagWindow){$script:diagWindow.Close()}
   $dialog=New-Object Windows.Window
 themeDialog $dialog
   $dialog.Title='GoopClip diagnostics';$dialog.Owner=$w
   $dialog.Width=660;$dialog.Height=480;$dialog.MinWidth=420;$dialog.MinHeight=260
   $dialog.WindowStartupLocation='CenterOwner'
   $dialog.Background=$w.Resources['Panel'];$dialog.Foreground=$w.Resources['Text']
   $layout=New-Object Windows.Controls.DockPanel;$layout.Margin='16'
   $buttons=New-Object Windows.Controls.StackPanel;$buttons.Orientation='Horizontal';$buttons.HorizontalAlignment='Right'
   [Windows.Controls.DockPanel]::SetDock($buttons,'Bottom')
   $copy=New-Object Windows.Controls.Button;$copy.Content='Copy report';$copy.Padding='16,8';$copy.Margin='4'
   $close=New-Object Windows.Controls.Button;$close.Content='Close';$close.Padding='16,8';$close.Margin='4'
   $box=New-Object Windows.Controls.TextBox;$box.Text=$report;$box.IsReadOnly=$true;$box.AcceptsReturn=$true
   $box.TextWrapping='Wrap';$box.VerticalScrollBarVisibility='Auto';$box.Padding='10'
   $box.FontFamily='Consolas';$box.Background=$w.Resources['Surface'];$box.Foreground=$w.Resources['Text']
   $copy.Tag=$box
   $copy.Add_Click({param($sender,$e) try{[Windows.Clipboard]::SetText($sender.Tag.Text);$sender.Content='Copied!'}catch{$sender.Content='Copy failed - select text manually'}})
   $close.Tag=$dialog;$close.Add_Click({param($sender,$e) $sender.Tag.Close()})
   [void]$buttons.Children.Add($copy);[void]$buttons.Children.Add($close)
   [void]$layout.Children.Add($buttons);[void]$layout.Children.Add($box)
   $dialog.Content=$layout;$script:diagWindow=$dialog
   $dialog.Add_Closed({$script:diagWindow=$null})
   $dialog.Show()
 }finally{$script:diagWorker.Dispose();$script:diagWorker=$null;$Diagnostics.IsEnabled=$true;$Diagnostics.Content='Diagnostics'}
}
function resolveAudioApp($name,$sessions,$requireSession){
 if($name -and $name -notmatch '\.exe$'){$name+='.exe'}
 if($name -notmatch '^[a-zA-Z0-9_. -]+\.exe$'){throw 'Choose an executable name from Find running audio apps.'}
 $matchesApp=@(Get-CimInstance Win32_Process -Filter ("Name='"+$name+"'"))
 if(!$matchesApp.Count){throw "Start $name before starting replay."}
 $ids=@($matchesApp|ForEach-Object {$_.ProcessId})
 $active=@($sessions|Where-Object {$ids -contains $_.Id}|Sort-Object Id -Unique)
 if($requireSession -and $active.Count -eq 1){return $active[0].Id}
 $roots=@($matchesApp|Where-Object {$ids -notcontains $_.ParentProcessId})
 if($roots.Count -ne 1){throw "Multiple independent instances of $name; choose the actual audio process from the list."}
 if($requireSession -and !$active.Count){throw "No active audio session for $name. Play sound and choose its actual executable from Find running audio apps."}
 return $roots[0].ProcessId
}
function startReplay([switch]$Automatic) {
 if($script:rec){return}
 if($Automatic -and $script:settingsDirty){return}
 if($script:diagWorker -or $script:recoveryTask -or ($script:updateMode -eq 'Install' -and $script:updateWorker)){throw 'Wait for diagnostics, recovery, or update verification before starting replay.'}
 if(!$Automatic){$script:replayRetries=0;$script:replayRetryAt=$null;if(!(flushSettingsSave)){throw 'Correct the invalid settings before starting replay.'};saveSettings}
 validateReplayShortcuts $prefs.Hotkey $prefs.ExtraHotkeys $prefs.PostRoll
 validateRecordShortcut $prefs
 $capture=effectiveCapture
 $env:GOOPCLIP_GAME_HWND=$null
 $env:GOOPCLIP_GAME_EXE=$null;$env:GOOPCLIP_GAME_PID=$null;$env:GOOPCLIP_GAME_PATH=$null
 $game=detectedGame
 if($game){$env:GOOPCLIP_GAME_EXE=$game.ProcessName;$env:GOOPCLIP_GAME_PID=[string]$game.Id;try{$env:GOOPCLIP_GAME_PATH=$game.Path}catch{}}
 if($capture.CaptureMode -ne 'Monitor'){
  if(!$game -or $game.MainWindowHandle -eq 0){throw 'Start a listed game before starting game-window capture.'}
  $env:GOOPCLIP_GAME_HWND=[string]($game.MainWindowHandle.ToInt64())
 }
 $env:GOOPCLIP_GAME_APPS=$prefs.GameApps+','+($script:gameProfiles.Keys -join ',')
 $script:activeMonitor=[int]$capture.Monitor
 $script:manualStopped=$false
 $script:activeCaptureSeconds=$capture.Seconds
 $env:GOOPCLIP_RECORD_HOTKEY=$prefs.RecordHotkey
 $script:recordPath=Join-Path $state ('record-'+[guid]::NewGuid());$env:GOOPCLIP_RECORD_FILE=$script:recordPath
 $env:GOOPCLIP_EXTRA_HOTKEYS=$prefs.ExtraHotkeys
 $env:GOOPCLIP_POST_ROLL=$prefs.PostRoll
 $env:GOOPCLIP_EXCLUDE_PID=$null
 $env:GOOPCLIP_AUDIO_TRACKS=$null
 $env:GOOPCLIP_SPLIT_APP=$null
 $env:GOOPCLIP_AUTO_AUDIO=$null
 if($capture.AudioMode -eq 'Auto separate active apps'){$env:GOOPCLIP_AUTO_AUDIO='1'}elseif($capture.AudioMode -ne 'System audio'){
   $sessions=@(getAudioSessions)
   if($capture.AudioMode -eq 'Exclude one app'){
     $env:GOOPCLIP_EXCLUDE_PID=[string](resolveAudioApp $capture.AudioExclude $sessions $false)
   }else{
     $apps=@($capture.AudioTracks.Split(',')|ForEach-Object {$_.Trim()}|Where-Object {$_}|Sort-Object -Unique)
   $apps=@($apps)
     if(!$apps.Count -or $apps.Count -gt 4){throw 'Choose one to four running audio applications.'}
     if($capture.AudioMode -eq 'Separate one app' -and $apps.Count -ne 1){throw 'Choose exactly one app to separate from the rest of the system mix.'}
     $targets=@(foreach($app in $apps){$target=resolveAudioApp $app $sessions $true;$exeName=if($app -match '\.exe$'){$app}else{$app+'.exe'};"${target}:$exeName"})
     if($capture.AudioMode -eq 'Separate one app'){$env:GOOPCLIP_SPLIT_APP=$targets[0]}else{$env:GOOPCLIP_AUDIO_TRACKS=$targets -join ';'}
   }
 }
 $env:GOOPCLIP_MIC=if($capture.Mic){$capture.Mic}else{$null}
 $env:GOOPCLIP_OUTPUT_DEVICE=if($capture.Playback){$capture.Playback}else{$null}
 $env:GOOPCLIP_ENCODER=$capture.Encoder
 $env:GOOPCLIP_MIC_DENOISE=if($capture.MicNoise -ne 'Off'){$capture.MicNoise.ToLowerInvariant()}else{$null}
 $env:GOOPCLIP_STORAGE_GB=$prefs.StorageGB
 $env:GOOPCLIP_OWNER_PID=[string]$PID
 $env:GOOPCLIP_CAPTURE_FPS='240'
 $script:stopPath=Join-Path $state ("stop-"+[guid]::NewGuid());$env:GOOPCLIP_STOP_FILE=$stopPath
 startupMark 'Starting replay engine'
 $script:rec=launch $engine @('replay',$prefs.Folder,$capture.Height,$capture.Fps,$capture.Mbps,$capture.Seconds,$prefs.Hotkey,$capture.Monitor) 'Replay'
 $script:replayStartedAt=[datetime]::Now;$script:replayLog=New-Object GoopReplayLog;$tray.Text='GoopClip - Starting replay';$Toggle.Content='Stop replay';$Status.Text="Starting replay  |  $($prefs.Hotkey) saves a clip";$Fields.IsEnabled=$false
}
function stopReplay {$script:manualStopped=$true;$script:replayRetryAt=$null;if($script:rec){[IO.File]::WriteAllText($script:stopPath,'stop');$Status.Text='Stopping replay and finishing saves';$Toggle.IsEnabled=$false}}
$Toggle.Add_Click({guard {if($script:rec){stopReplay}else{startReplay}}})
function toggleManualRecording {
 if(!$script:rec){startReplay}
 if(!$script:rec -or !$Toggle.IsEnabled){return}
 if($script:recordPath -and !(Test-Path -LiteralPath $script:recordPath)){[IO.File]::WriteAllText($script:recordPath,'toggle')}
}
$ManualRecord.Add_Click({guard {toggleManualRecording}})
function applyStartup {
 $launcher=Join-Path $root 'GoopClip.exe'
 $key='HKCU:\Software\Microsoft\Windows\CurrentVersion\Run'
 if($prefs.Startup -eq 'On'){
   if(!(Test-Path -LiteralPath $launcher)){throw 'Windows startup requires the packaged GoopClip executable.'}
   [void](New-ItemProperty -Path $key -Name 'GoopClip' -Value ('"'+$launcher+'" --startup') -PropertyType String -Force)
 }else{Remove-ItemProperty -Path $key -Name 'GoopClip' -ErrorAction SilentlyContinue}
}
$settingsSaveTimer=New-Object Windows.Threading.DispatcherTimer;$settingsSaveTimer.Interval=[timespan]::FromMilliseconds(500)
$script:settingsDirty=$false
function queueSettingsSave {
 if($script:rec -or $SmokeTest){return}
 $script:settingsDirty=$true;$settingsSaveStatus.Text='Saving settings...';$settingsSaveTimer.Stop();$settingsSaveTimer.Start()
}
function flushSettingsSave {
 $settingsSaveTimer.Stop()
 if(!$script:settingsDirty){return $true}
 if($script:rec){return $false}
 try{
  $oldStartup=$prefs.Startup;$oldAuto=$prefs.ReplayAuto;$oldGames=$prefs.GameApps;$oldFolder=$prefs.Folder;$oldCleanup=$prefs.Cleanup
  if($oldCleanup -ne 'On' -and $fieldsMap.Cleanup.SelectedItem -eq 'On'){
   if((showAppMessage 'Enable automatic recycling of old non-favorited clips? This runs only when replay is stopped. Recordings, exports and recovery files are excluded.' 'Automatic cleanup' -Confirm) -ne 'Yes'){$fieldsMap.Cleanup.SelectedItem='Off'}
  }
  saveSettings
  if($oldStartup -ne $prefs.Startup){applyStartup}
  if($oldAuto -ne $prefs.ReplayAuto -or $oldGames -ne $prefs.GameApps){$script:manualStopped=$false;$script:autoLaunchDone=$false;$script:autoGameAttempted=$false}
  paint
  if($oldFolder -ne $prefs.Folder){$script:signature=$null;refresh}
  $script:settingsDirty=$false;$settingsSaveStatus.Text='Settings saved automatically'
  return $true
 }catch{$settingsSaveStatus.Text="Not saved: $($_.Exception.Message)";return $false}
}
$settingsSaveTimer.Add_Tick({[void](flushSettingsSave)})
foreach($control in $fieldsMap.Values){
 if($control -is [Windows.Controls.TextBox]){$control.Add_TextChanged({queueSettingsSave})}
 elseif($control -is [Windows.Controls.ComboBox]){
  $control.Add_SelectionChanged({queueSettingsSave})
  if($control.IsEditable){$control.Add_LostKeyboardFocus({queueSettingsSave})}
 }
}
$customDuration.Add_TextChanged({queueSettingsSave})
$script:length=0.0
$script:begin=0.0
$script:end=0.0
$script:point=0.0
$script:editorZoom=1;$script:trimUndo=New-Object Collections.Stack;$script:trimRedo=New-Object Collections.Stack;$script:marks=@();$script:isFullscreen=$false
$script:dragMode=''
function resizeEditorTimeline {
 $width=$TimelineScroll.ActualWidth
 if($width -gt 0 -and ![double]::IsInfinity($width)){
  $target=[math]::Max(20,$width*$(if($script:isFullscreen){1}else{$script:editorZoom}))
  if([double]::IsNaN($TimelineHost.Width) -or [math]::Abs($TimelineHost.Width-$target) -gt .5){$TimelineHost.Width=$target}
 }
}
function setEditorZoom([double]$value,[double]$anchor=-1,[double]$viewportX=-1){
 if(!$Timeline.IsEnabled -or $script:isFullscreen -or $script:dragMode){return}
 $script:editorZoom=[math]::Round([math]::Max(1.0,[math]::Min(8.0,$value)),1)
 $ZoomReset.Content=$script:editorZoom.ToString("0.#",[Globalization.CultureInfo]::InvariantCulture)+"x"
 resizeEditorTimeline
 $TimelineScroll.UpdateLayout()
 $fraction=if($anchor -ge 0){$anchor}else{if($script:length -gt 0){$script:point/$script:length}else{0}}
 $screenX=if($viewportX -ge 0){$viewportX}else{$TimelineScroll.ViewportWidth/2}
 $TimelineScroll.ScrollToHorizontalOffset([math]::Max(0,7+$fraction*[math]::Max(1,$TimelineHost.Width-14)-$screenX))
}
function redrawBookmarks {
 $BookmarkMarks.Children.Clear()
 if($script:isFullscreen -or $script:length -le 0){return}
 $span=[math]::Max(1,$Timeline.ActualWidth-14)
 foreach($mark in $script:marks){
  $line=New-Object Windows.Controls.Border;$line.Width=2;$line.Height=[math]::Max(24,$Timeline.ActualHeight);$line.Background='Gold';$line.Opacity=.8
  [Windows.Controls.Canvas]::SetLeft($line,7+$span*[double]$mark.Time/$script:length);[void]$BookmarkMarks.Children.Add($line)
 }
}
function drawTimeline {
 $span=[math]::Max(1.0,$Timeline.ActualWidth-14.0)
 $scale=if($script:length -gt 0){$span/$script:length}else{0}
 $left=7+$script:begin*$scale
 $right=7+$script:end*$scale
 [Windows.Controls.Canvas]::SetLeft($Rail,7)
 $Rail.Width=$span
 [Windows.Controls.Canvas]::SetTop($Rail,([math]::Max(0,($Timeline.ActualHeight-4)/2)))
 $h=[math]::Max(24,$Timeline.ActualHeight)
 $Selection.Height=$h;$Cursor.Height=$h;$InHandle.Height=$h;$OutHandle.Height=$h
 $Rail.Visibility=if(($Waveforms.Children.Count -or $Filmstrip.Children.Count) -and !$script:isFullscreen){'Collapsed'}else{'Visible'}
 [Windows.Controls.Canvas]::SetLeft($Selection,$left)
 $Selection.Width=[math]::Max(0,$right-$left)
 $Selection.Visibility=if($script:isFullscreen){'Collapsed'}else{'Visible'}
 [Windows.Controls.Canvas]::SetLeft($InHandle,$left-7)
 [Windows.Controls.Canvas]::SetLeft($OutHandle,$right-7)
 [Windows.Controls.Canvas]::SetLeft($Cursor,2+$script:point*$scale)
 foreach($cursorInfo in @($script:waveCursors)){
  if($cursorInfo -and $cursorInfo.Grid.ActualWidth -gt 0){
   $fraction=if($script:length -gt 0){[math]::Min(1.0,[math]::Max(0.0,$script:point/$script:length))}else{0}
   $cursorInfo.Cursor.Margin=[Windows.Thickness]::new(($fraction*[math]::Max(0,$cursorInfo.Grid.ActualWidth-1)),0,0,0)
  }
 }
 $Range.Text=if($script:isFullscreen){('{0:N2} / {1:N2} s' -f $script:point,$script:length)}else{('Position {0:N2} s     |     Selection {1:N2} - {2:N2} s     ({3:N2} s)' -f $script:point,$script:begin,$script:end,($script:end-$script:begin))}
}
function moveMarker($eventData){
 $x=$eventData.GetPosition($Timeline).X-$script:dragOffset
 $fraction=[math]::Max(0.0,[math]::Min(1.0,($x-7)/[math]::Max(1.0,$Timeline.ActualWidth-14)))
 $at=$fraction*$script:length
 switch($script:dragMode){
 'start' {$script:begin=[math]::Min($at,[math]::Max(0.0,$script:end-0.01))}
 'end' {$script:end=[math]::Max($at,[math]::Min($script:length,$script:begin+0.01))}
 'seek' {$script:point=$at}
 }
 drawTimeline
}
$Timeline.Add_SizeChanged({drawTimeline;redrawBookmarks})
$TimelineScroll.Add_SizeChanged({resizeEditorTimeline})
$TimelineScroll.Add_ScrollChanged({param($sender,$e) if($e.ViewportWidthChange -ne 0){resizeEditorTimeline}})
$ZoomIn.Add_Click({guard {setEditorZoom ($script:editorZoom+1)}})
$ZoomOut.Add_Click({guard {setEditorZoom ($script:editorZoom-1)}})
$ZoomReset.Add_Click({guard {setEditorZoom 1}})
$Timeline.Add_PreviewMouseWheel({param($sender,$e)
 if(!$Timeline.IsEnabled -or $script:isFullscreen -or $script:dragMode){return}
 $x=$e.GetPosition($Timeline).X
 $fraction=[math]::Max(0,[math]::Min(1,($x-7)/[math]::Max(1,$Timeline.ActualWidth-14)))
 $screenX=[math]::Max(0,$x-$TimelineScroll.HorizontalOffset)
 $value=$script:editorZoom+0.1*[math]::Sign($e.Delta)
 guard {setEditorZoom $value $fraction $screenX};$e.Handled=$true
})
function updateTrimHistoryButtons {
 $UndoTrim.IsEnabled=$Timeline.IsEnabled -and $script:trimUndo.Count -gt 0
 $RedoTrim.IsEnabled=$Timeline.IsEnabled -and $script:trimRedo.Count -gt 0
}
function trimSnapshot { [pscustomobject]@{Begin=$script:begin;End=$script:end} }
function recordTrim {
 if($script:trimBefore -and ($script:begin -ne $script:trimBefore.Begin -or $script:end -ne $script:trimBefore.End)){
  $script:trimUndo.Push($script:trimBefore);$script:trimRedo.Clear()
 }
 $script:trimBefore=$null;updateTrimHistoryButtons
}
function restoreTrim($from,$to){
 if(!$Timeline.IsEnabled -or !$from.Count){return}
 $to.Push((trimSnapshot));$s=$from.Pop();$script:begin=$s.Begin;$script:end=$s.End;drawTimeline;updateTrimHistoryButtons
}
$UndoTrim.Add_Click({guard {restoreTrim $script:trimUndo $script:trimRedo}})
$RedoTrim.Add_Click({guard {restoreTrim $script:trimRedo $script:trimUndo}})
$Timeline.Add_PreviewMouseLeftButtonDown({param($sender,$e)
 if($script:length -le 0){return}
 $x=$e.GetPosition($Timeline).X
 $span=[math]::Max(1.0,$Timeline.ActualWidth-14)
 $startX=7+$span*$script:begin/$script:length
 $endX=7+$span*$script:end/$script:length
 $startDistance=[math]::Abs($x-$startX);$endDistance=[math]::Abs($x-$endX)
 $script:dragMode=if(!$script:isFullscreen -and $startDistance -le 10 -and $startDistance -le $endDistance){'start'}elseif(!$script:isFullscreen -and $endDistance -le 10){'end'}else{'seek'}
 if($script:dragMode -in "start","end"){$script:trimBefore=trimSnapshot}
 $script:dragOffset=if($script:dragMode -eq 'start'){$x-$startX}elseif($script:dragMode -eq 'end'){$x-$endX}else{0.0}
 if($script:playing){$Player.Pause();syncLiveMix -Seek}
 [void]$Timeline.CaptureMouse()
 moveMarker $e
 $e.Handled=$true
})
$Timeline.Add_PreviewMouseMove({param($sender,$e)
 if($script:dragMode){moveMarker $e}
})
$Timeline.Add_PreviewMouseLeftButtonUp({param($sender,$e)
 if(!$script:dragMode){return}
 moveMarker $e
 $mode=$script:dragMode
 recordTrim
 $script:dragMode=''
 $Timeline.ReleaseMouseCapture()
 if($mode -in 'seek','start','end'){
     if($mode -eq 'start'){$script:point=$script:begin}elseif($mode -eq 'end'){$script:point=$script:end}
     clearFramePreview
     $Player.Position=[timespan]::FromSeconds($script:point)
     if($script:playing){$Player.Play()};syncLiveMix -Seek
 }
 $e.Handled=$true
})
$Timeline.Add_LostMouseCapture({
 recordTrim
 if($script:dragMode -and $script:playing){$Player.Play();syncLiveMix -Seek}
 $script:dragMode=''
})
$script:stemPlayers=@{}
$script:stemReady=$false
$script:stemFiles=@()
$script:mixerClip=''
$script:activeClip=''
function updateMixer($row){
 if(!$row -or $script:mixerClip -eq $row.FullName){return}
 $MixerRows.Children.Clear();$Mixer.Visibility='Collapsed'
 if(!$row.TracksFile -or !(Test-Path -LiteralPath $row.TracksFile)){return}
 try{$metadata=Get-Content -LiteralPath $row.TracksFile -Raw|ConvertFrom-Json}catch{return}
 $tracks=@($metadata.streams)
 $stems=@(for($i=0;$i -lt $tracks.Count;$i++){
   $tag=[string]$tracks[$i].tags.handler_name
   if($tag.StartsWith('GoopClip Stem: ')){[pscustomobject]@{Index=$i;Name=$tag.Substring(15)}}
 })
 if(!$stems.Count -and $tracks.Count){$stems=@([pscustomobject]@{Index=0;Name='Combined audio (original)'})}
 if(!$stems.Count){return}
 foreach($stem in $stems){
   $line=New-Object Windows.Controls.DockPanel;$line.Margin='0,0'
   $label=New-Object Windows.Controls.TextBlock;$label.Text=($stem.Name -replace '\.exe\b','');$label.Width=145;$label.VerticalAlignment='Center';$label.TextTrimming='CharacterEllipsis'
   $value=New-Object Windows.Controls.TextBlock;$initialVolume=if($stem.Name -match '(?i)discord'){[int]$prefs.DiscordMix}elseif($stem.Name -match '(?i)microphone|\bmic\b'){[int]$prefs.MicMix}elseif($stem.Index -eq 0){100}else{[int]$prefs.GameMix}
   $value.Text="$initialVolume%";$value.Width=48;$value.VerticalAlignment='Center';$value.TextAlignment='Right'
   [Windows.Controls.DockPanel]::SetDock($value,'Right')
   $slider=New-Object Windows.Controls.Slider;$slider.Style=$w.Resources['MixerSlider'];$slider.Minimum=0;$slider.Maximum=100;$slider.Value=$initialVolume;$slider.TickFrequency=1;$slider.IsSnapToTickEnabled=$false;$slider.Tag=$stem.Index
   $slider.Add_ValueChanged({param($sender,$e)
     $sender.Parent.Children[1].Text=('{0}%' -f [int]$sender.Value)
     if($script:stemPlayers.ContainsKey([int]$sender.Tag)){$script:stemPlayers[[int]$sender.Tag].Volume=$sender.Value/100}
     elseif($MixerRows.Children.Count -eq 1 -and [int]$sender.Tag -eq 0){$Player.Volume=$sender.Value/100}
     $Drag.Visibility='Collapsed';$script:exported=$null
   })
   [void]$line.Children.Add($label);[void]$line.Children.Add($value);[void]$line.Children.Add($slider);[void]$MixerRows.Children.Add($line)
 }
 $script:mixerClip=$row.FullName;$Mixer.Visibility=if($script:isFullscreen){'Collapsed'}else{'Visible'};$Mixer.IsExpanded=$false;$script:mixPending=$row.FullName
 $script:wavePending=[pscustomobject]@{Source=$row.FullName;Tracks=$stems;Duration=$script:length}
 $MixStatus.Text=if($stems.Count -eq 1 -and $stems[0].Index -eq 0){'Live volume'}else{'Preparing live audio...'}
}
# Decode only the selected clip, outside the UI/capture thread. Preserve
# individual recorded stems; combined audio stays a single waveform.
$waveWorker={
 param($file,$tracks,$duration,$folder)
 foreach($track in $tracks){
  $temp=Join-Path $folder ('wave-'+[guid]::NewGuid().ToString('N')+'.pcm')
  try{
   & ffmpeg.exe -hide_banner -loglevel error -nostdin -threads 1 -i $file -map "0:a:$($track.Index)" -vn -ac 1 -ar 8000 -f s16le $temp 2>$null
   if($LASTEXITCODE -eq 0 -and (Test-Path -LiteralPath $temp)){
    [pscustomobject]@{Name=$track.Name;Peaks=([GoopMediaHelpers]::Peaks($temp,1280,$duration))}
   }
  }finally{Remove-Item -LiteralPath $temp -ErrorAction SilentlyContinue}
 }
}
function renderWaveforms($tracks){
 $Waveforms.Children.Clear();$script:waveCursors=@();$script:activeWavePeaks=@($tracks)
 $colors=@('#53D3AE','#F1B968','#82A9FF','#E99CE0','#BCD876','#81CEDF')
 $i=0
 foreach($track in $tracks){
  $label=New-Object Windows.Controls.TextBlock;$label.Text=($track.Name -replace '\.exe\b','');$label.FontSize=11;$label.Margin='0,2,0,1'
  $label.Foreground=$w.Resources['Text'];$label.IsHitTestVisible=$false
  $grid=New-Object Windows.Controls.Grid;$grid.Height=26;$grid.HorizontalAlignment='Stretch';$grid.Margin='0,1';$grid.Background=$w.Resources['Surface'];$grid.ClipToBounds=$true
  $view=New-Object Windows.Controls.Viewbox;$view.Stretch='Fill';$view.HorizontalAlignment='Stretch';$view.VerticalAlignment='Stretch'
  $canvas=New-Object Windows.Controls.Canvas;$canvas.Width=1280;$canvas.Height=24
  $shape=New-Object Windows.Shapes.Polygon;$shape.FillRule='Nonzero';$shape.Fill=[Windows.Media.BrushConverter]::new().ConvertFromString($colors[$i % $colors.Count])
  $points=New-Object Windows.Media.PointCollection
  $baseline=New-Object Windows.Shapes.Rectangle;$baseline.Width=1280;$baseline.Height=1.7;$baseline.Fill=$shape.Fill;[Windows.Controls.Canvas]::SetTop($baseline,11.15);[void]$canvas.Children.Add($baseline)
  for($j=0;$j -lt $track.Peaks.Count;$j++){
   $height=[math]::Max(0.85,11.0*[math]::Sqrt([math]::Min(1.0,[double]$track.Peaks[$j]/32768.0)))
   [void]$points.Add(([Windows.Point]::new($j,(12-$height))))
  }
  for($j=$track.Peaks.Count-1;$j -ge 0;$j--){
   $height=[math]::Max(0.85,11.0*[math]::Sqrt([math]::Min(1.0,[double]$track.Peaks[$j]/32768.0)))
   [void]$points.Add(([Windows.Point]::new($j,(12+$height))))
  }
  $shape.Points=$points;[void]$canvas.Children.Add($shape);$view.Child=$canvas;[void]$grid.Children.Add($view)
  $cursor=New-Object Windows.Controls.Border;$cursor.Width=1;$cursor.Background=$w.Resources['Text'];$cursor.HorizontalAlignment='Left'
  $label.VerticalAlignment='Top';$label.HorizontalAlignment='Left';$label.Margin='4,0,0,0';$label.Background=$w.Resources['Panel'];[void]$grid.Children.Add($label);[void]$Waveforms.Children.Add($grid)
  $grid.Cursor='Hand';$grid.ToolTip='Click the waveform to seek'
  $grid.Add_MouseLeftButtonDown({param($sender,$e)
   if(!$Timeline.IsEnabled -or $sender.ActualWidth -le 0){return}
   clearFramePreview
   $at=[math]::Min(1.0,[math]::Max(0.0,$e.GetPosition($sender).X/$sender.ActualWidth))
   $script:point=$at*$script:length
   $Player.Position=[timespan]::FromSeconds($script:point)
   syncLiveMix -Seek;drawTimeline;$e.Handled=$true
  })
  $i++
 }
 drawTimeline
}
function pumpWaveforms {
 if($script:waveTask -and $script:waveAsync.IsCompleted){
  try{
   $data=@($script:waveTask.EndInvoke($script:waveAsync))
   if($script:waveSource -eq $script:activeClip -and !$script:quit){renderWaveforms $data}
  }catch{Write-Warning $_.Exception.Message}finally{$script:waveTask.Dispose();$script:waveTask=$null}
 }
 if($script:wavePending -and !$script:waveTask -and !$script:quit -and $w.IsVisible -and $w.WindowState -ne 'Minimized'){
  $request=$script:wavePending;$script:wavePending=$null
  if($request.Source -ne $script:activeClip){return}
  $duration=$script:length
  $script:waveSource=$request.Source
  $script:waveTask=[PowerShell]::Create()
  $null=$script:waveTask.AddScript($waveWorker.ToString()).AddArgument($request.Source).AddArgument($request.Tracks).AddArgument($duration).AddArgument($state)
  $script:waveAsync=$script:waveTask.BeginInvoke()
 }
}
function closeLiveMix {
 foreach($media in $script:stemPlayers.Values){try{$media.Close()}catch{}}
 $AudioPlayers.Children.Clear();$script:stemPlayers=@{};$script:stemReady=$false;$script:stemPlaying=$false
 foreach($file in $script:stemFiles){Remove-Item -LiteralPath $file -ErrorAction SilentlyContinue}
 $script:stemFiles=@();$Player.IsMuted=$false;$Player.Volume=1
}
function syncLiveMix([switch]$Seek){
 if(!$script:stemReady){return}
 $playing=$script:playing -and !$script:dragMode -and $w.IsVisible
 foreach($media in $script:stemPlayers.Values){
   $media.SpeedRatio=$Player.SpeedRatio
   if($Seek -or [math]::Abs(($media.Position-$Player.Position).TotalSeconds) -gt .35){$media.Position=$Player.Position}
   if($playing -ne $script:stemPlaying){if($playing){$media.Play()}else{$media.Pause()}}
 }
 $script:stemPlaying=$playing
}
function pumpLiveMix {
 if($script:audioTask -and $script:audioTask.Process.HasExited){
   $task=$script:audioTask;$script:audioTask=$null
   try{
     finish $task
     if($script:audioSource -eq $script:activeClip -and !$script:quit){
       $script:stemFiles=@($script:audioOutputs.Values)
       foreach($index in $script:audioOutputs.Keys){
         $media=New-Object Windows.Controls.MediaElement;$media.LoadedBehavior='Manual';$media.UnloadedBehavior='Stop'
         $media.Source=[uri]$script:audioOutputs[$index];$media.Volume=0;$media.SpeedRatio=$Player.SpeedRatio
         [void]$AudioPlayers.Children.Add($media);$script:stemPlayers[[int]$index]=$media
         $media.Play();$media.Pause()
       }
     }else{foreach($file in $script:audioOutputs.Values){Remove-Item -LiteralPath $file -ErrorAction SilentlyContinue}}
   }catch{$MixStatus.Text='Live audio preparation failed; original playback remains available.';foreach($file in $script:audioOutputs.Values){Remove-Item -LiteralPath $file -ErrorAction SilentlyContinue}}
 }
 if($script:stemPlayers.Count -and !$script:stemReady){
   $ready=$true;foreach($media in $script:stemPlayers.Values){if(!$media.NaturalDuration.HasTimeSpan){$ready=$false}}
   if($ready){
     foreach($row in $MixerRows.Children){$slider=$row.Children[2];$media=$script:stemPlayers[[int]$slider.Tag];if($media){$media.Volume=$slider.Value/100}}
     $Player.IsMuted=$true;$script:stemReady=$true;$MixStatus.Text='Live audio mixer';syncLiveMix -Seek
   }
 }
 if($script:mixPending -and !$script:audioTask -and !$script:quit -and $w.IsVisible){
   $source=$script:mixPending;$script:mixPending=$null
   if($source -ne $script:activeClip){return}
   $sliders=@($MixerRows.Children|ForEach-Object {$_.Children[2]})
   if(!$sliders.Count -or ($sliders.Count -eq 1 -and [int]$sliders[0].Tag -eq 0)){return}
   $argsList=@('-hide_banner','-loglevel','error','-nostdin','-n','-i',$source)
   $script:audioOutputs=@{};$script:audioSource=$source
   foreach($slider in $sliders){
     $index=[int]$slider.Tag;$file=Join-Path $state ('audio-preview-'+[guid]::NewGuid().ToString('N')+'.m4a')
     $script:audioOutputs[$index]=$file;$argsList+=@('-map',"0:a:$index",'-c:a','copy',$file)
   }
   $script:audioTask=launch 'ffmpeg.exe' $argsList 'AudioPreview'
 }
 syncLiveMix
}
function mixFilter {
 if($script:mixerClip -ne $Library.SelectedItem.FullName){return}
 $sliders=@($MixerRows.Children|ForEach-Object {$_.Children[2]})
 if(!$sliders.Count -or !($sliders|Where-Object {$_.Value -ne 100})){return}
 $parts=@();$inputs=''
 for($i=0;$i -lt $sliders.Count;$i++){
   $slider=$sliders[$i];$gain=($slider.Value/100).ToString('0.00',[Globalization.CultureInfo]::InvariantCulture)
   $parts+="[0:a:$($slider.Tag)]aformat=sample_rates=48000:channel_layouts=stereo,volume=$gain[a$i]"
   $inputs+="[a$i]"
 }
 $parts+=if($sliders.Count -eq 1){"${inputs}anull[mix]"}else{"${inputs}amix=inputs=$($sliders.Count):duration=longest:normalize=0,alimiter=limit=0.95[mix]"}
 return ($parts -join ';')
}
function updateSelection {
 $count=$Library.SelectedItems.Count
 $DeleteSelected.IsEnabled=$count -gt 0;$DragSelected.IsEnabled=$count -gt 0
 $SelectionCount.Text=if($count){"$count selected | Shift/Ctrl to select more"}else{"Shift: range | Ctrl: add clips"}
 $f=$Library.SelectedItem
 if(!$f){updateClipHeading $null;return}
 if($script:activeClip -eq $f.FullName){updateClipHeading $f;return}
 clearFramePreview
 closeLiveMix;$script:mixPending=$null;$script:wavePending=$null;$script:waveCursors=@();$script:activeWavePeaks=@();$Waveforms.Children.Clear()
 $script:activeClip=$f.FullName;resetEditorExtras $f;$script:mixerClip='';$script:previewSwitch=$false;updateMixer $f
 updateClipHeading $f
 $Drag.Visibility='Collapsed'
 $script:exported=$null
 $ExportPreview.Source=$null
 $Timeline.IsEnabled=$false
 $script:length=0.0
 $script:point=0.0
 $script:begin=0.0
 $script:end=0.0
 $script:playing=$false
 $Player.Close();if($script:mixPreviewFile){Remove-Item -LiteralPath $script:mixPreviewFile -ErrorAction SilentlyContinue;$script:mixPreviewFile=$null}
 $Player.Source=[uri]$f.FullName
 $Player.ScrubbingEnabled=$true
 $Player.Play()
 $Player.Pause()
 drawTimeline
}
$Library.Add_SelectionChanged({if(!$script:restoringSelection){updateSelection}})
$Player.Add_MediaOpened({
 if($PlaybackSpeed.SelectedItem){$Player.SpeedRatio=[double]::Parse(([string]$PlaybackSpeed.SelectedItem).TrimEnd([char]'x'),[Globalization.CultureInfo]::InvariantCulture)}
 if($Player.NaturalDuration.HasTimeSpan){
     $script:length=$Player.NaturalDuration.TimeSpan.TotalSeconds
     if($script:previewSwitch){$script:previewSwitch=$false;$Player.Position=[timespan]::FromSeconds($script:point)}else{$script:end=$script:length}
     $Timeline.IsEnabled=$script:length -gt 0
     if($Timeline.IsEnabled){queueFilmstrip $Library.SelectedItem};resizeEditorTimeline;redrawBookmarks
     drawTimeline
 }
})
$Player.Add_MediaFailed({$JobStatus.Text='Windows could not play this clip.'})
$Player.Add_MediaEnded({$Player.Pause();$script:playing=$false;$Player.Position=[timespan]::Zero;syncLiveMix -Seek})
options $PlaybackSpeed @('0.25x','0.5x','1x','1.5x','2x') '1x'
$PlaybackSpeed.Add_SelectionChanged({guard {
 if(!$PlaybackSpeed.SelectedItem){return}
 $rate=[double]::Parse(([string]$PlaybackSpeed.SelectedItem).TrimEnd('x'),[Globalization.CultureInfo]::InvariantCulture)
 $Player.SpeedRatio=$rate;foreach($media in $script:stemPlayers.Values){$media.SpeedRatio=$rate};syncLiveMix -Seek
}})
$Play.Add_Click({if($Player.Source){if($script:playing){$Player.Pause()}else{clearFramePreview;$Player.Play()};$script:playing=!$script:playing;syncLiveMix -Seek}})
# Keep the same media element and audio stems alive during fullscreen playback.
function setFullscreen([bool]$enabled){
 if($enabled -eq [bool]$script:isFullscreen){return}
 if($enabled){
  if(!$Player.Source -or $SettingsPane.Visibility -eq 'Visible'){return}
  $script:fullscreenRestore=@{State=$w.WindowState;Style=$w.WindowStyle;Resize=$w.ResizeMode;Drawer=$Drawer.Visibility;Mixer=$Mixer.Visibility}
  $script:isFullscreen=$true
  $TopBar.Visibility='Collapsed';$LibraryPane.Visibility='Collapsed';$Workspace.ColumnDefinitions[0].Width=[Windows.GridLength]::new(0)
  $ClipHeading.Visibility='Collapsed';$Drawer.Visibility='Collapsed';$Mixer.Visibility='Collapsed';$EditActions.Visibility='Collapsed';$JobStatus.Visibility='Collapsed'
  $EditorTools.Visibility='Collapsed';$TrimHistoryTools.Visibility='Collapsed';$Filmstrip.Visibility='Collapsed';$WaveScroll.Visibility='Collapsed';$InHandle.Visibility='Collapsed';$OutHandle.Visibility='Collapsed'
  $RootLayout.Margin=[Windows.Thickness]::new(0);$EditorPane.Margin=[Windows.Thickness]::new(0)
  $w.WindowState='Normal';$w.WindowStyle='None';$w.ResizeMode='NoResize';$w.WindowState='Maximized'
  $FullScreen.ToolTip='Exit fullscreen (Esc)';$FullScreenGlyph.Data=[Windows.Media.Geometry]::Parse('M 1,7 L 7,7 7,1 M 13,1 L 13,7 19,7 M 19,13 L 13,13 13,19 M 7,19 L 7,13 1,13')
 }else{
  $script:isFullscreen=$false
  $w.WindowState='Normal';$w.WindowStyle=$script:fullscreenRestore.Style;$w.ResizeMode=$script:fullscreenRestore.Resize;$w.WindowState=$script:fullscreenRestore.State
  $TopBar.Visibility='Visible';$LibraryPane.Visibility='Visible';$Workspace.ColumnDefinitions[0].Width=[Windows.GridLength]::new(245)
  $ClipHeading.Visibility='Visible';$Drawer.Visibility=$script:fullscreenRestore.Drawer;$Mixer.Visibility=$script:fullscreenRestore.Mixer;$EditActions.Visibility='Visible';$JobStatus.Visibility='Visible'
  $EditorTools.Visibility='Visible';$TrimHistoryTools.Visibility='Visible';if($Filmstrip.Children.Count){$Filmstrip.Visibility='Visible'};$WaveScroll.Visibility='Visible';$InHandle.Visibility='Visible';$OutHandle.Visibility='Visible'
  $RootLayout.Margin=[Windows.Thickness]::new(20);$EditorPane.Margin=[Windows.Thickness]::new(16,0,0,0);$FullScreen.ToolTip='Fullscreen (F11)';$FullScreenGlyph.Data=[Windows.Media.Geometry]::Parse('M 1,7 L 1,1 7,1 M 13,1 L 19,1 19,7 M 19,13 L 19,19 13,19 M 7,19 L 1,19 1,13')
 }
 resizeEditorTimeline;redrawBookmarks;drawTimeline
}
$FullScreen.Add_Click({guard {toggleFullscreen}})
function toggleFullscreen {
 try{setFullscreen (!$script:isFullscreen)}catch{
  $message=$_.Exception.Message
  if($script:isFullscreen){try{setFullscreen $false}catch{Write-Warning $_.Exception.Message}}
  throw "Fullscreen failed: $message"
 }
}
$w.Add_PreviewKeyDown({param($sender,$e)
 if(!$script:isFullscreen -and $Workspace.Visibility -eq 'Visible' -and $Timeline.IsEnabled -and !$script:dragMode -and $e.KeyboardDevice.Modifiers -eq 'Control' -and !($e.OriginalSource -is [Windows.Controls.Primitives.TextBoxBase])){
  if($e.Key -eq 'Z'){guard {restoreTrim $script:trimUndo $script:trimRedo};$e.Handled=$true;return}
  if($e.Key -eq 'Y'){guard {restoreTrim $script:trimRedo $script:trimUndo};$e.Handled=$true;return}
 }
 if($e.Key -eq 'Escape' -and $script:isFullscreen){guard {toggleFullscreen};$e.Handled=$true}
 elseif($e.Key -eq 'F11' -and $SettingsPane.Visibility -ne 'Visible'){guard {toggleFullscreen};$e.Handled=$true}
})

function clearFramePreview {
 $script:frameGeneration=1+[int]$script:frameGeneration
 $script:framePending=$null;$script:frameIndex=$null
 $FramePreview.Visibility='Collapsed';$FramePreview.Source=$null
}
$frameWorker={
 param($file,$timestamp,$output)
 & ffmpeg.exe -hide_banner -loglevel error -nostdin -y -ss $timestamp -threads 1 -i $file -map 0:v:0 -frames:v 1 -vf 'scale=1280:-2:force_original_aspect_ratio=decrease' -threads 1 -f image2 $output 2>$null
 if($LASTEXITCODE -ne 0){throw 'Frame decode failed'}
}
function pumpFramePreview {
 if($script:frameTask -and $script:frameAsync.IsCompleted){
  try{
   $null=$script:frameTask.EndInvoke($script:frameAsync)
   if($script:frameRunning.Generation -eq $script:frameGeneration -and $script:frameRunning.Source -eq $script:activeClip -and !$script:playing){
    $image=readPreview $script:frameOutput
    if($image){$FramePreview.Source=$image;$FramePreview.Visibility='Visible'}
   }
  }catch{Write-Warning $_.Exception.Message}finally{
   $script:frameTask.Dispose();$script:frameTask=$null
   Remove-Item -LiteralPath $script:frameOutput -Force -ErrorAction SilentlyContinue
  }
 }
 if($script:framePending -and !$script:frameTask -and !$script:quit){
  $script:frameRunning=$script:framePending;$script:framePending=$null
  $script:frameOutput=Join-Path $state ('frame-preview-'+[guid]::NewGuid().ToString('N')+'.png')
  $script:frameTask=[PowerShell]::Create()
  $null=$script:frameTask.AddScript($frameWorker.ToString()).AddArgument($script:frameRunning.Source).AddArgument($script:frameRunning.Timestamp).AddArgument($script:frameOutput)
  $script:frameAsync=$script:frameTask.BeginInvoke()
 }
}
function stepFrame([int]$direction){
 if(!$Player.Source -or !$Timeline.IsEnabled){return}
 $fps=[double]$prefs.Fps
 $file=$Library.SelectedItem.SecondsFile+'.fps'
 if(Test-Path -LiteralPath $file){
  $ratio=(Get-Content -LiteralPath $file -Raw).Trim()
  if($ratio -match '^(\d+)/(\d+)$' -and [double]$Matches[2] -gt 0){$fps=[double]$Matches[1]/[double]$Matches[2]}
 }
 if($fps -le 0){$fps=60}
 if($script:playing){$script:point=$Player.Position.TotalSeconds}
 $Player.Pause();$script:playing=$false
 if($null -eq $script:frameIndex){$script:frameIndex=[long][math]::Round($script:point*$fps)}
 $last=[long][math]::Max(0,[math]::Ceiling($script:length*$fps)-1)
 $script:frameIndex=[long][math]::Min($last,[math]::Max(0,$script:frameIndex+$direction))
 $script:point=$script:frameIndex/$fps
 $Player.Position=[timespan]::FromSeconds($script:point)
 syncLiveMix -Seek
 $script:frameGeneration=1+[int]$script:frameGeneration
 $timestamp=[math]::Max(0,($script:frameIndex-.25)/$fps).ToString('0.000000',[Globalization.CultureInfo]::InvariantCulture)
 $script:framePending=[pscustomobject]@{Source=$script:activeClip;Timestamp=$timestamp;Generation=$script:frameGeneration}
 pumpFramePreview;drawTimeline
}
$PrevFrame.Add_Click({stepFrame -1})
$NextFrame.Add_Click({stepFrame 1})
$Library.Add_PreviewMouseRightButtonDown({param($sender,$e)
 $item=[Windows.Controls.ItemsControl]::ContainerFromElement($Library,$e.OriginalSource)
 if($item -is [Windows.Controls.ListBoxItem]){if(!$item.IsSelected){$Library.SelectedItems.Clear();$item.IsSelected=$true}}else{$e.Handled=$true}
})
$Library.ContextMenu.Items[0].Add_Click({guard {
 $f=$Library.SelectedItem
 if($f){Start-Process explorer.exe -ArgumentList ('/select,"'+$f.FullName+'"')}
}})
function deleteSelectedClips {
 $selected=@($Library.SelectedItems)
 if(!$selected.Count){return}
 if($script:jobTask -or $script:audioTask){throw 'Wait for the current audio, trim or export job to finish.'}
 $count=$selected.Count
 $message=if($count -eq 1){"Move '$($selected[0].Name)' to the Recycle Bin?"}else{"Move $count selected clips to the Recycle Bin?"}
 $answer=(showAppMessage $message 'Delete selected clips' -Confirm)
 if($answer -ne 'Yes'){return}
 Add-Type -AssemblyName Microsoft.VisualBasic
 clearFramePreview;closeLiveMix;$script:activeClip='';$script:mixPending=$null
 $Player.Close();$Player.Source=$null;$script:playing=$false;$Timeline.IsEnabled=$false
 $script:length=$script:end=$script:begin=$script:point=0.0;drawTimeline
 $script:restoringSelection=$true
 try{$Library.SelectedItems.Clear()}finally{$script:restoringSelection=$false}
 $deleted=0;$failed=@()
 foreach($row in $selected){
   try{[Microsoft.VisualBasic.FileIO.FileSystem]::DeleteFile($row.FullName,'OnlyErrorDialogs','SendToRecycleBin','ThrowException');$deleted++}
   catch{$failed+=("$($row.Name): "+$_.Exception.Message)}
 }
 $script:signature=$null;refresh
 $JobStatus.Text="Deleted $deleted of $count selected clips."
 if($failed.Count){[void](showAppMessage ($failed -join [Environment]::NewLine) 'Some clips could not be deleted')}
}
$Library.ContextMenu.Items[1].Add_Click({guard {deleteSelectedClips}})
$DeleteSelected.Add_Click({guard {deleteSelectedClips}})
$Library.Add_PreviewKeyDown({param($sender,$e) if($e.Key -eq 'Delete'){$e.Handled=$true;guard {deleteSelectedClips}}})
function dragSelectedFiles($source){
 $paths=[string[]]@($Library.SelectedItems|ForEach-Object {$_.FullName}|Where-Object {Test-Path -LiteralPath $_ -PathType Leaf})
 if(!$paths.Count){return}
 $data=New-Object Windows.DataObject
 $data.SetData([Windows.DataFormats]::FileDrop,$paths)
 [void][Windows.DragDrop]::DoDragDrop($source,$data,[Windows.DragDropEffects]::Copy)
}
$DragSelected.Add_PreviewMouseLeftButtonDown({param($sender,$e) $e.Handled=$true;guard {dragSelectedFiles $sender}})
# Preserve a multi-selection if a selected row is pressed to start an external file drag.
$Library.Add_PreviewMouseLeftButtonDown({param($sender,$e)
 $script:libraryDragStart=$null;$script:libraryDeferredRow=$null
 $item=[Windows.Controls.ItemsControl]::ContainerFromElement($Library,$e.OriginalSource)
 if($item -isnot [Windows.Controls.ListBoxItem] -or [Windows.Input.Keyboard]::Modifiers -ne [Windows.Input.ModifierKeys]::None){return}
 $script:libraryDragStart=$e.GetPosition($Library)
 if($item.IsSelected -and $Library.SelectedItems.Count -gt 1){$script:libraryDeferredRow=$item;$e.Handled=$true}
})
$Library.Add_PreviewMouseMove({param($sender,$e)
 if($null -eq $script:libraryDragStart -or $e.LeftButton -ne 'Pressed'){return}
 $at=$e.GetPosition($Library)
 if([math]::Abs($at.X-$script:libraryDragStart.X) -lt [Windows.SystemParameters]::MinimumHorizontalDragDistance -and [math]::Abs($at.Y-$script:libraryDragStart.Y) -lt [Windows.SystemParameters]::MinimumVerticalDragDistance){return}
 $script:libraryDragStart=$null;$script:libraryDeferredRow=$null
 guard {dragSelectedFiles $Library}
})
$Library.Add_PreviewMouseLeftButtonUp({param($sender,$e)
 if($script:libraryDeferredRow){$row=$script:libraryDeferredRow;$script:libraryDeferredRow=$null;$Library.SelectedItems.Clear();$row.IsSelected=$true;$e.Handled=$true}
 $script:libraryDragStart=$null
})
function updateClipHeading($row){
 if(!$row){$ClipTitle.Text='Select a clip';$ClipGame.Text='';$FavoriteClip.IsEnabled=$false;$RenameClip.IsEnabled=$false;$EditTags.IsEnabled=$false;$BookmarkList.IsEnabled=$false;return}
 $ClipTitle.Text=$row.Title
 $ClipGame.Text=$row.Subtitle
 $ClipGame.Visibility=if($row.Subtitle){'Visible'}else{'Collapsed'}
 $FavoriteClip.IsEnabled=$Library.SelectedItems.Count -eq 1;$RenameClip.IsEnabled=$Library.SelectedItems.Count -eq 1;$EditTags.IsEnabled=$Library.SelectedItems.Count -eq 1;$BookmarkList.IsEnabled=$Library.SelectedItems.Count -eq 1
 $FavoriteClip.Content=if($row.Favorite){([string][char]0x2605+' Favorited')}else{([string][char]0x2606+' Favorite')}
}
function clipMeta($row){
 $m=$script:clipMetadata[$row.FullName]
 if(!$m){$m=[pscustomobject]@{Title='';Favorite=$false};$script:clipMetadata[$row.FullName]=$m}
 return $m
}
$EditTags.Add_Click({guard {
 $row=$Library.SelectedItem;if(!$row -or $Library.SelectedItems.Count -ne 1){return}
 $m=clipMeta $row
 Add-Type -AssemblyName Microsoft.VisualBasic
 $tagText=showTextPrompt 'Enter comma-separated tags (e.g. Funny, PvP, Highlights). Type - to clear all tags.' 'Edit clip tags' $row.Tags
 if(!$tagText.Trim()){return}
 $tags=if($tagText.Trim() -eq '-'){@()}else{@($tagText.Split(',')|ForEach-Object {$_.Trim()}|Where-Object {$_}|Sort-Object -Unique)}
 if('All tags' -in @($tags)){throw 'All tags is reserved for the library filter.'}
 if(@($tags).Count -gt 20 -or @($tags|Where-Object {$_.Length -gt 40}).Count){throw 'Use up to 20 tags of at most 40 characters each.'}
 $m|Add-Member -NotePropertyName Tags -NotePropertyValue @($tags) -Force;writeClipMetadata;$script:signature=$null;refresh
}})
function resetEditorExtras($row){
 $script:editorZoom=1;$ZoomReset.Content='1x';$TimelineScroll.ScrollToHorizontalOffset(0)
 $script:trimUndo.Clear();$script:trimRedo.Clear();$script:trimBefore=$null;updateTrimHistoryButtons
 $script:marks=@();$m=$script:clipMetadata[$row.FullName]
 if($m -and $m.PSObject.Properties['Bookmarks']){
  $script:marks=@(foreach($old in @($m.Bookmarks)){
   if($null -eq $old){continue}
   if($old.PSObject.Properties['Time']){[pscustomobject]@{Time=[double]$old.Time;Name=[string]$old.Name}}
   else{[pscustomobject]@{Time=[double]$old;Name=('Bookmark at {0:N2}s' -f [double]$old)}}
  })
 }
 $Filmstrip.Children.Clear();$Filmstrip.Visibility='Collapsed';$script:stripPending=$null;$script:stripRequested=$null
 resizeEditorTimeline;redrawBookmarks
}
function saveBookmarks {
 $m=clipMeta $Library.SelectedItem
 $m|Add-Member -NotePropertyName Bookmarks -NotePropertyValue @($script:marks) -Force
 writeClipMetadata;redrawBookmarks
}
$AddBookmark.Add_Click({guard {
 if(!$Timeline.IsEnabled){return}
 $at=[math]::Round($script:point,3)
 if(!(@($script:marks|Where-Object {[math]::Abs($_.Time-$at) -lt .1}).Count)){
  Add-Type -AssemblyName Microsoft.VisualBasic
  $name=showTextPrompt 'Name this bookmark:' 'Add bookmark' ('Bookmark at {0:N2}s' -f $at)
  if(!$name.Trim()){return}
  $script:marks=@(@($script:marks)+@([pscustomobject]@{Time=$at;Name=$name.Trim()})|Sort-Object Time);saveBookmarks
 }
}})
$BookmarkList.Add_Click({guard {
 if(!$Timeline.IsEnabled){return}
 $menu=New-Object Windows.Controls.ContextMenu
 foreach($mark in $script:marks){
  $item=New-Object Windows.Controls.MenuItem;$item.Header=('{0}  ({1:N2} s)' -f $mark.Name,$mark.Time);$item.Tag=$mark
  $jump=New-Object Windows.Controls.MenuItem;$jump.Header='Jump to bookmark';$jump.Tag=$mark
  $jump.Add_Click({param($sender,$e)
   clearFramePreview;$script:point=[double]$sender.Tag.Time;$Player.Position=[timespan]::FromSeconds($script:point);syncLiveMix -Seek;drawTimeline
   $TimelineScroll.ScrollToHorizontalOffset([math]::Max(0,$script:point/$script:length*$TimelineHost.Width-$TimelineScroll.ViewportWidth/2))
  })
  $remove=New-Object Windows.Controls.MenuItem;$remove.Header='Remove bookmark';$remove.Tag=$mark
  $remove.Add_Click({param($sender,$e) guard {$script:marks=@($script:marks|Where-Object {$_.Time -ne $sender.Tag.Time});saveBookmarks}})
  $rename=New-Object Windows.Controls.MenuItem;$rename.Header='Rename bookmark';$rename.Tag=$mark
  $rename.Add_Click({param($sender,$e) guard {
   Add-Type -AssemblyName Microsoft.VisualBasic
   $name=showTextPrompt 'Rename this bookmark:' 'Rename bookmark' $sender.Tag.Name
   if($name.Trim()){$sender.Tag.Name=$name.Trim();saveBookmarks}
  }})
  [void]$item.Items.Add($jump);[void]$item.Items.Add($rename);[void]$item.Items.Add($remove);[void]$menu.Items.Add($item)
 }
 if(!$menu.Items.Count){$item=New-Object Windows.Controls.MenuItem;$item.Header='No bookmarks yet';$item.IsEnabled=$false;[void]$menu.Items.Add($item)}
 $BookmarkList.ContextMenu=$menu;$menu.PlacementTarget=$BookmarkList;$menu.Placement='Bottom';$menu.IsOpen=$true
}})
# One single-threaded thumbnail job at a time, never on the UI thread.
$stripWorker={
 param($file,$duration,$folder,$customTime)
 $count=if($customTime -ge 0){1}else{8}
 for($i=0;$i -lt $count;$i++){
  $at=if($customTime -ge 0){$customTime}else{($i+.5)*$duration/$count}
  $time=[math]::Max(0,[math]::Min($at,[math]::Max(0,$duration-.05))).ToString('0.000000',[Globalization.CultureInfo]::InvariantCulture)
  $out=Join-Path $folder ("$i.jpg")
  & ffmpeg.exe -hide_banner -loglevel error -nostdin -y -ss $time -threads 1 -i $file -map 0:v:0 -frames:v 1 -vf 'scale=320:-2' -threads 1 -f image2 $out 2>$null
 }
}
function queueFilmstrip($row){
 if(!$row -or $script:stripRequested -eq $row.FullName){return}
 $script:stripRequested=$row.FullName
 $script:stripPending=[pscustomobject]@{Row=$row;Duration=$script:length;Time=-1}
}
$SetThumbnail.Add_Click({guard {
 if(!$Timeline.IsEnabled){return}
 $modal=newThemedDialog 'Set thumbnail' 390
 dialogLabel $modal.Panel 'Choose which moment to use as the clip preview.'
 $dialog=$modal.Window
 foreach($choice in @('Current frame','First bookmark','Loudest moment')){
  $item=New-Object Windows.Controls.Button;$item.Content=$choice;$item.Tag=$choice
  $item.Add_Click({param($sender,$e) $dialog.Tag=$sender.Tag;$dialog.DialogResult=$true}.GetNewClosure())
  [void]$modal.Panel.Children.Add($item)
 }
 $cancel=New-Object Windows.Controls.Button;$cancel.Content='Cancel';$cancel.IsCancel=$true;[void]$modal.Panel.Children.Add($cancel)
 if($dialog.ShowDialog() -ne $true){return}
 $choice=[string]$dialog.Tag
   $time=$script:point
   if($choice -eq 'First bookmark'){
    if(!$script:marks.Count){throw 'Add a bookmark first.'}
    $time=[double]($script:marks|Sort-Object Time|Select-Object -First 1).Time
   }elseif($choice -eq 'Loudest moment'){
    if(!$script:activeWavePeaks.Count){throw 'Wait for audio waveforms to finish loading.'}
    $best=-1;$time=0.0
    foreach($track in $script:activeWavePeaks){
     for($i=0;$i -lt $track.Peaks.Count;$i++){if($track.Peaks[$i] -gt $best){$best=$track.Peaks[$i];$time=($i+.5)*$script:length/$track.Peaks.Count}}
    }
    if($best -le 0){throw 'No audible moment found.'}
   }
   $script:customPending=[pscustomobject]@{Row=$Library.SelectedItem;Duration=$script:length;Time=[math]::Max(0,[math]::Min($script:length-.05,$time))}
   $JobStatus.Text='Preparing custom thumbnail...'

}})
function pumpEditorThumbnails {
 if($script:stripTask -and $script:stripAsync.IsCompleted){
  try{
   $null=$script:stripTask.EndInvoke($script:stripAsync)
   $req=$script:stripRunning
   if($req.Time -ge 0){
    $path=Join-Path $script:stripFolder '0.jpg'
    if(Test-Path -LiteralPath $path){
     Copy-Item -LiteralPath $path -Destination ($req.Row.Jpg+'.custom.jpg') -Force
     updatePreview $req.Row
     $script:signature=$null;refresh
     $JobStatus.Text='Custom thumbnail saved.'
    }else{$JobStatus.Text='Could not decode the selected thumbnail frame.'}
   }elseif($req.Row.FullName -eq $script:activeClip){
    $Filmstrip.Children.Clear()
    for($i=0;$i -lt 8;$i++){
     $img=New-Object Windows.Controls.Image;$img.Stretch='UniformToFill';$img.Source=readPreview (Join-Path $script:stripFolder "$i.jpg");[void]$Filmstrip.Children.Add($img)
    }
    if(!$script:isFullscreen){$Filmstrip.Visibility='Visible'}
   }
  }catch{Write-Warning $_.Exception.Message}finally{
   $script:stripTask.Dispose();$script:stripTask=$null;Remove-Item -LiteralPath $script:stripFolder -Recurse -Force -ErrorAction SilentlyContinue
  }
 }
 if(!$script:stripTask -and !$script:quit -and $w.IsVisible -and $w.WindowState -ne 'Minimized'){
  $req=if($script:customPending){$r=$script:customPending;$script:customPending=$null;$r}else{$r=$script:stripPending;$script:stripPending=$null;$r}
  if($req){
   $script:stripRunning=$req;$script:stripFolder=Join-Path $state ('strip-'+[guid]::NewGuid().ToString('N'));[void][IO.Directory]::CreateDirectory($script:stripFolder)
   $script:stripTask=[PowerShell]::Create()
   $null=$script:stripTask.AddScript($stripWorker.ToString()).AddArgument($req.Row.FullName).AddArgument($req.Duration).AddArgument($script:stripFolder).AddArgument($req.Time)
   $script:stripAsync=$script:stripTask.BeginInvoke()
  }
 }
}
function renameClip {
 if($Library.SelectedItems.Count -ne 1){throw 'Select one clip to rename.'}
 $f=$Library.SelectedItem;if(!$f){return}
 Add-Type -AssemblyName Microsoft.VisualBasic
 $m=clipMeta $f
 $title=showTextPrompt 'Enter a display title (the original filename remains unchanged).' 'Rename clip' $m.Title
 if(!$title.Trim()){return}
 $m.Title=$title.Trim();writeClipMetadata;$script:signature=$null;refresh;if($Library.SelectedItem){updateClipHeading $Library.SelectedItem}
}
$Library.ContextMenu.Items[2].Add_Click({guard {renameClip}})
$RenameClip.Add_Click({guard {renameClip}})
function toggleFavorite {
 if($Library.SelectedItems.Count -ne 1){throw 'Select one clip to favorite.'}
 $f=$Library.SelectedItem;if(!$f){return}
 $m=clipMeta $f;$m.Favorite=!$m.Favorite;writeClipMetadata;$script:signature=$null;refresh;if($Library.SelectedItem){updateClipHeading $Library.SelectedItem}
}
$Library.ContextMenu.Items[3].Add_Click({guard {toggleFavorite}})
$FavoriteClip.Add_Click({guard {toggleFavorite}})
function decimalArg($n){$n.ToString('0.###',[Globalization.CultureInfo]::InvariantCulture)}
function checkStorage($extra){
 $gb=[int]$prefs.StorageGB
 if(!$gb){return}
 $bytes=0L
 foreach($dir in @($prefs.Folder,(Join-Path $prefs.Folder 'Exports'))){
   foreach($file in @(Get-ChildItem -LiteralPath $dir -File -Filter '*.mp4' -ErrorAction SilentlyContinue)){$bytes+=$file.Length}
 }
 if(($bytes+$extra) -gt ($gb*1000000000L)){throw 'Clip storage limit reached. Free space or raise the limit in Settings. Existing clips are safe.'}
}
$script:exportOriginal=$false
$script:exportDuration=0.0
function setExportBusy([bool]$busy){
 foreach($control in @($Export,$DiscordPreset,$YoutubePreset,$OriginalPreset)){$control.IsEnabled=!$busy}
 foreach($control in @($Limit,$ExportHeight,$ExportFps)){$control.IsEnabled=(!$busy -and !$script:exportOriginal)}
}
function pumpExportProgress {
 if(!$script:jobTask -or $script:jobTask.Tag -ne 'Export'){return}
 $lines=@(Get-Content -LiteralPath $script:jobTask.Out -Tail 30 -ErrorAction SilentlyContinue)
 $stamp=$lines|Where-Object {$_ -match '^out_time_us=\d+$'}|Select-Object -Last 1
 if($stamp -and $script:exportDuration -gt 0){
  $pct=[math]::Min(99.0,[math]::Max(0.0,100*[double]($stamp.Split('=')[1])/1000000/$script:exportDuration))
  $ExportProgress.IsIndeterminate=$false;$ExportProgress.Value=$pct
  $ExportStatus.Text=('Exporting... {0:0}%' -f $pct)
 }else{$ExportProgress.IsIndeterminate=$true;$ExportStatus.Text='Preparing export...'}
}
function setExportPreset([string]$preset){
 $script:exportOriginal=$preset -eq 'Original'
 if($preset -eq 'Discord'){$Limit.Text='10';$ExportHeight.SelectedItem='720';$ExportFps.SelectedItem='60';$PresetHint.Text='Discord: 10 MB, 720p, 60 FPS'}
 elseif($preset -eq 'YouTube'){$Limit.Text='1000';$ExportHeight.SelectedItem='1080';$ExportFps.SelectedItem='60';$PresetHint.Text='YouTube: up to 1000 MB, 1080p, 60 FPS'}
 else{$PresetHint.Text='Original quality: full clip, all original tracks; trim and mixer edits are not applied.'}
 $Limit.IsEnabled=!$script:exportOriginal;$ExportHeight.IsEnabled=!$script:exportOriginal;$ExportFps.IsEnabled=!$script:exportOriginal
}
$DiscordPreset.Add_Click({setExportPreset 'Discord'})
$YoutubePreset.Add_Click({setExportPreset 'YouTube'})
$OriginalPreset.Add_Click({setExportPreset 'Original'})
# Conservative gameplay quality estimate, not a guarantee of visual quality.
# Match the engine's 6% container reserve and 96 kbps audio allocation.
function confirmDiscordQuality([int]$cap,[double]$seconds,[int]$height,[int]$fps){
 if($cap -gt 10){return $true}
 $aspect=16.0/9.0
 if($Player.NaturalVideoWidth -gt 0 -and $Player.NaturalVideoHeight -gt 0){$aspect=[double]$Player.NaturalVideoWidth/$Player.NaturalVideoHeight}
 $width=[math]::Max(2,2*[math]::Round($height*$aspect/2))
 $budget=$cap*1000000.0*8*0.94/$seconds-96000
 $recommended=[double]($width*$height*$fps)*0.055
 if($budget -ge $recommended){return $true}
 $modal=newThemedDialog 'Discord export quality' 510
 $warning=New-Object Windows.Controls.Border;$warning.Background=$w.Resources['Surface'];$warning.BorderBrush='#E2AD58';$warning.BorderThickness='4,0,0,0';$warning.CornerRadius='8';$warning.Padding='12';$warning.Margin='3,4,3,12'
 $warningText=New-Object Windows.Controls.TextBlock;$warningText.TextWrapping='Wrap';$warningText.FontWeight='SemiBold'
 $warningText.Text=if($budget -lt 50000){'This clip is too long to fit the selected file size.'}else{'This clip may look blurry or blocky at the selected quality.'}
 $warning.Child=$warningText;[void]$modal.Panel.Children.Add($warning)
 dialogLabel $modal.Panel ("{0:N1} seconds | {1}p / {2} FPS | {3} MB limit" -f $seconds,$height,$fps,$cap)
 $suggested=[math]::Floor($cap*1000000.0*8*0.94/($recommended+96000))
 dialogLabel $modal.Panel ("For better quality, trim to about {0} seconds, reduce frame rate or resolution, or increase the file limit. This is an estimate; quality depends on the footage." -f $suggested)
 $dialog=$modal.Window
 if($budget -lt 50000){
  $ok=New-Object Windows.Controls.Button;$ok.Content='Back to export settings';$ok.IsDefault=$true;$ok.IsCancel=$true;[void]$modal.Panel.Children.Add($ok)
  [void]$dialog.ShowDialog()
  return $false
 }
 $ok=dialogActions $modal 'Export anyway' -Confirm
 $ok.Add_Click({$dialog.DialogResult=$true}.GetNewClosure())
 return ($dialog.ShowDialog() -eq $true)
}
function newJob($kind){
 if($Library.SelectedItems.Count -ne 1){throw 'Select one clip to trim or compress. Use Drag files for multiple original clips.'}
 if($script:diagWorker){throw 'Wait for diagnostics to finish before exporting or trimming.'}
 if($script:jobTask){throw 'Another clip job is running.'}
 $f=$Library.SelectedItem;if(!$f){throw 'Select a clip first.'}
 $uid=[guid]::NewGuid().ToString('N').Substring(0,8)
 if($kind -eq 'Trim'){
 checkStorage ((Get-Item -LiteralPath $f.FullName).Length)
 if(!$Player.NaturalDuration.HasTimeSpan){throw 'Wait for playback to load.'}
 $endPos=if($null -eq $script:end){$Player.NaturalDuration.TimeSpan.TotalSeconds}else{$script:end}
 if($endPos -le $script:begin){throw 'Set the end after the start.'}
 $dest=Join-Path $prefs.Folder "$($f.BaseName)-trim-$uid.mp4"
 $script:tempTrim=Join-Path $prefs.Folder "$uid.tmp.mp4"
 $encArgs=switch($prefs.Encoder){'h264_nvenc' {@('-c:v','h264_nvenc','-preset','p1','-cq','19')} 'h264_amf' {@('-c:v','h264_amf','-quality','speed','-b:v','25M')} 'h264_qsv' {@('-c:v','h264_qsv','-preset','veryfast','-b:v','25M')} default {@('-c:v','libx264','-preset','veryfast','-crf','19')}}
 $argsList=@('-hide_banner','-loglevel','error','-nostdin','-n','-ss',(decimalArg $script:begin),'-i',$f.FullName,'-t',(decimalArg ($endPos-$script:begin)),'-map','0:v:0','-map','0:a:0?')+@($encArgs)+@('-c:a','aac','-b:a','192k','-movflags','+faststart',$script:tempTrim)
 $filter=mixFilter
 if($filter){$idx=[array]::IndexOf($argsList,'0:a:0?')-1;$argsList=@($argsList[0..($idx-1)])+@('-filter_complex',$filter,'-map','[mix]')+@($argsList[($idx+2)..($argsList.Count-1)])}
 $script:jobTask=launch 'ffmpeg.exe' $argsList 'Trim'
 }elseif($script:exportOriginal){
 $bytes=(Get-Item -LiteralPath $f.FullName).Length;checkStorage $bytes
 $dir=Join-Path $prefs.Folder 'Exports';[void][IO.Directory]::CreateDirectory($dir)
 $dest=Join-Path $dir "$($f.GameKey)-original-$uid.mp4"
 $script:exportSource=$f.FullName;$script:exported=$null;$ExportPreview.Source=$null;$Drag.Visibility='Collapsed';$Drag.IsEnabled=$false
 $script:jobTask=launch 'ffmpeg.exe' @('-hide_banner','-loglevel','error','-nostdin','-n','-i',$f.FullName,'-map','0','-c','copy','-progress','pipe:1','-nostats','-movflags','+faststart',$dest) 'Export'
 }else{
 $cap=0;if(![int]::TryParse($Limit.Text,[ref]$cap) -or $cap -lt 1 -or $cap -gt 1000){throw 'Choose a target from 1 to 1000 MB.'}
 checkStorage ($cap*1000000L)
 $dir=Join-Path $prefs.Folder 'Exports';[void][IO.Directory]::CreateDirectory($dir)
 $dest=Join-Path $dir "$($f.GameKey)-$(Get-Date -Format yyyy-MM-dd)-$uid.mp4"
 if(!$Timeline.IsEnabled -or $script:end -le $script:begin){throw 'Wait for the clip to load and choose a range.'}
 if(!(confirmDiscordQuality $cap ($script:end-$script:begin) ([int]$ExportHeight.SelectedItem) ([int]$ExportFps.SelectedItem))){return}
 $exportArgs=@('export',$f.FullName,$dest,$cap,$ExportHeight.SelectedItem,$ExportFps.SelectedItem)
 if($script:begin -gt 0 -or $script:end -lt $script:length){$exportArgs+=@((decimalArg $script:begin),(decimalArg $script:end))}
 $prefs.Limit=$Limit.Text
 $prefs.ExportHeight=[string]$ExportHeight.SelectedItem
 $prefs.ExportFps=[string]$ExportFps.SelectedItem
 $prefs|ConvertTo-Json|Set-Content -LiteralPath $config -Encoding UTF8
 $Drag.Visibility='Collapsed'
 $script:exported=$null
 $ExportPreview.Source=$null
 $script:exportSource=$f.FullName
 $env:GOOPCLIP_ENCODER=$prefs.Encoder
 $env:GOOPCLIP_MIX_FILTER=mixFilter
 try{$script:jobTask=launch $engine $exportArgs 'Export'}finally{$env:GOOPCLIP_MIX_FILTER=$null}
 $Drag.IsEnabled=$false
 }
 $script:destination=$dest;$JobStatus.Text="$kind in progress..."
 if($kind -eq 'Export'){$script:exportDuration=if($script:exportOriginal){$script:length}else{$script:end-$script:begin};$ExportProgress.Value=0;$ExportProgress.IsIndeterminate=$true;$ExportStatus.Text='Preparing export...';setExportBusy $true}
}
$SettingsButton.Add_Click({
 if($SettingsPane.Visibility -eq 'Visible'){if(!(flushSettingsSave)){return};$SettingsPane.Visibility='Collapsed';$Workspace.Visibility='Visible';$SettingsButton.Content='Settings'}
 else{$Workspace.Visibility='Collapsed';$SettingsPane.Visibility='Visible';$SettingsButton.Content='Back to clips'}
})
$Share.Add_Click({guard {
 $Drawer.Visibility='Visible'
}})
$historyButton=New-Object Windows.Controls.Button;$historyButton.Content='Export history';$historyButton.Add_Click({guard {
 $modal=newThemedDialog 'Export history' 600
 $files=@(Get-ChildItem -LiteralPath (Join-Path $prefs.Folder 'Exports') -Filter '*.mp4' -File -ErrorAction SilentlyContinue|Sort-Object LastWriteTime -Descending)
 if(!$files.Count){dialogLabel $modal.Panel 'No exports yet.'}
 foreach($file in $files){
  $button=New-Object Windows.Controls.Button;$button.Content=('{0} | {1:N2} MB | {2:g}' -f $file.Name,($file.Length/1MB),$file.LastWriteTime);$button.Tag=$file.FullName
  $button.Add_Click({param($sender,$e)if(Test-Path -LiteralPath $sender.Tag){Start-Process explorer.exe -ArgumentList ('/select,"'+$sender.Tag+'"')}})
  [void]$modal.Panel.Children.Add($button)
 }
 [void]$modal.Window.ShowDialog()
}})
[void]$cards['Storage'].Children.Add($historyButton)
$CloseShare.Add_Click({$Drawer.Visibility='Collapsed'})
$Trim.Add_Click({guard {newJob 'Trim'}});$Export.Add_Click({guard {newJob 'Export'}})
$dragVideo={param($sender,$e)
 if($Drawer.Visibility -eq 'Visible' -and $Drag.Visibility -eq 'Visible' -and $e.LeftButton -eq 'Pressed' -and $script:exported -and (Test-Path -LiteralPath $script:exported)){
 $data=New-Object Windows.DataObject;$data.SetData([Windows.DataFormats]::FileDrop,[string[]]@($script:exported));[void][Windows.DragDrop]::DoDragDrop($sender,$data,[Windows.DragDropEffects]::Copy)
}}
$Drag.Add_PreviewMouseMove($dragVideo)
$Player.Add_PreviewMouseMove($dragVideo)
# Non-activating, short-lived save banner. No change to the capture engine.
$banner=New-Object Windows.Window
$banner.WindowStyle='None';$banner.AllowsTransparency=$true;$banner.ResizeMode='NoResize';$banner.ShowInTaskbar=$false;$banner.ShowActivated=$false;$banner.Topmost=$true;$banner.IsHitTestVisible=$false;$banner.Background='Transparent'
$bannerCard=New-Object Windows.Controls.Border;$bannerCard.CornerRadius='12';$bannerCard.Padding='18,10'
$bannerText=New-Object Windows.Controls.TextBlock;$bannerText.FontSize=17;$bannerText.FontWeight='SemiBold';$bannerText.TextWrapping='Wrap';$bannerText.VerticalAlignment='Center';$bannerText.TextAlignment='Center';$bannerCard.Child=$bannerText;$banner.Content=$bannerCard
$bannerTimer=New-Object Windows.Threading.DispatcherTimer
$bannerTimer.Interval=[timespan]::FromSeconds(2.5)
$bannerTimer.Add_Tick({$bannerTimer.Stop();$banner.Hide()})
function showSaveBanner($style,$message=$(if($prefs.BannerPreset -eq 'Custom'){$prefs.BannerText}else{$prefs.BannerPreset})){
 $message=([string]$message).Trim()
 if(!$message){$message='Goop Clipped'}
 if($message.Length -gt 120){$message=$message.Substring(0,120)}
 $bannerCard.Background=$w.Resources['Panel'];$bannerText.Foreground=$w.Resources['Text'];$bannerCard.BorderBrush=$w.Resources['Accent'];$bannerCard.BorderThickness='0';$bannerCard.CornerRadius='12'
 $banner.Width=280;$banner.MinHeight=76;$banner.SizeToContent='Height';$bannerText.Text=$message;$bannerText.FontSize=17
 switch($style){
   'Compact' {$banner.Width=210;$banner.MinHeight=48}
   'Accent strip' {$bannerCard.BorderThickness='5,0,0,0';$bannerCard.CornerRadius='6'}
   'Minimal' {$banner.Width=175;$banner.MinHeight=42;$bannerText.FontSize=15}
 }
 $area=[Windows.SystemParameters]::WorkArea
 $position=[string]$fieldsMap.BannerPosition.SelectedItem
 $banner.Show();$banner.UpdateLayout()
 $banner.Left=if($position -like '*left'){$area.Left+18}elseif($position -like '*center'){$area.Left+($area.Width-$banner.ActualWidth)/2}else{$area.Right-$banner.ActualWidth-18}
 $banner.Top=if($position -like 'Bottom*'){$area.Bottom-$banner.ActualHeight-18}else{$area.Top+18}
 $bannerTimer.Stop();$bannerTimer.Start()
}
function pumpReplayEvents {
 if(!$script:rec -or !$script:replayLog){return}
 foreach($line in $script:replayLog.Read($script:rec.Out)){
  if($line -like 'Replay buffering*'){
   if(!$script:startupReadyLogged){$script:startupReadyLogged=$true;startupMark 'Replay buffering reported by engine'}
   if($Toggle.IsEnabled){$Dot.Fill='MediumSeaGreen';$Status.Text="Replay active  |  Last $($script:activeCaptureSeconds)s  |  $($prefs.Hotkey)$(if($script:activeProfile){"  |  $script:activeProfile"})";$tray.Text='GoopClip - Replay active'}
  }elseif($line -eq 'Recording started.'){
   $ManualRecord.Content='Stop recording';$JobStatus.Text='Manual recording started'
   if($prefs.RecordNotify -eq 'On'){showSaveBanner $prefs.BannerStyle 'Recording started';if($prefs.SaveSound -eq 'On'){playSaveTone $prefs.SoundChoice}}
  }elseif($line -like 'Recording stopping*'){
   $ManualRecord.Content='Finishing recording...';$ManualRecord.IsEnabled=$false
   if($prefs.RecordNotify -eq 'On'){showSaveBanner $prefs.BannerStyle 'Recording stopped - saving';if($prefs.SaveSound -eq 'On'){playSaveTone $prefs.SoundChoice}}
  }elseif($line -eq 'Recording saved.' -or $line -like 'Recording rejected:*' -or $line -like 'Recording failed:*'){
   $ManualRecord.Content='Record';$ManualRecord.IsEnabled=$true;$JobStatus.Text=$line
   if($prefs.RecordNotify -eq 'On'){showSaveBanner $prefs.BannerStyle $line}
  }elseif($line -like 'Replay metrics:*'){$script:replayMetrics=$line
  }elseif($line -like 'Encoder metrics:*'){$script:encoderMetrics=$line
  }elseif($line -match '^Clip accepted: (\d+)s$'){
   $seconds=$Matches[1]
   $message=if($prefs.BannerPreset -eq 'Custom'){$prefs.BannerText}else{$prefs.BannerPreset}
   if($prefs.SaveBanner -eq 'On'){$suffix=" - $($seconds)s";$message=[string]$message;if($message.Length -gt (120-$suffix.Length)){$message=$message.Substring(0,120-$suffix.Length)};showSaveBanner $prefs.BannerStyle ($message+$suffix)}
   if($prefs.SaveSound -eq 'On'){playSaveTone $prefs.SoundChoice}
   $JobStatus.Text='Saving clip...'
  }elseif($line -like 'Saved *'){
   $JobStatus.Text='Clip saved'
   $script:signature=$null
   if($w.IsVisible -and $w.WindowState -ne 'Minimized'){refresh}
  }elseif($line -like 'Clip rejected:*' -or $line -like 'Clip failed:*'){
   $JobStatus.Text=$line
   if($prefs.SaveBanner -eq 'On'){showSaveBanner $prefs.BannerStyle $line}
  }elseif($line -like 'Clip source *'){trackSource $line}
 }
}
$script:reviewGames=@{}
$script:seenSources=@{}
$script:replayRetryAt=$null;$script:replayRetries=0
function autoReplayTick {
 if($SmokeTest -or $script:quit -or $script:rec -or $script:diagWorker -or $script:jobTask -or $script:settingsDirty -or $script:recoveryTask -or ($script:updateMode -eq 'Install' -and $script:updateWorker)){return}
 if($script:replayRetryAt){
  if($script:manualStopped){$script:replayRetryAt=$null;return}
  if([datetime]::Now -lt $script:replayRetryAt){return}
  $script:replayRetryAt=$null
  try{startReplay -Automatic}catch{scheduleReplayRetry;throw}
  return
 }
 if($prefs.ReplayAuto -eq 'On launch'){
   if(!$script:autoLaunchDone -and !$script:manualStopped){$script:autoLaunchDone=$true;startReplay -Automatic}
 }elseif($prefs.ReplayAuto -eq 'When listed game runs'){
   $names=@($prefs.GameApps.Split(',')|ForEach-Object {$_.Trim() -replace '\.exe$',''}|Where-Object {$_})
   $running=$false
   foreach($name in $names){if(Get-Process -Name ([System.Management.Automation.WildcardPattern]::Escape($name)) -ErrorAction SilentlyContinue){$running=$true;break}}
   if(!$running){$script:manualStopped=$false;$script:autoGameAttempted=$false;return}
   if(!$script:manualStopped -and !$script:autoGameAttempted){$script:autoGameAttempted=$true;startReplay -Automatic}
 }
}
function scheduleReplayRetry {
 if($prefs.ReplayRecovery -ne 'On' -or $script:manualStopped -or $script:quit -or $script:replayRetries -ge 3){return}
 $script:replayRetries++;$script:replayRetryAt=[datetime]::Now.AddSeconds(3*$script:replayRetries)
 $Status.Text="Replay interrupted - retry $($script:replayRetries)/3 scheduled"
}
function trackSource($line){
 if($script:seenSources.ContainsKey($line)){return}
 $script:seenSources[$line]=$true
 if($prefs.ReviewAfterGame -ne 'On' -or $line -notmatch '^Clip source (\d+) (.+)$'){return}
 $sourcePid=[int]$Matches[1];$path=$Matches[2]
 if(!$sourcePid){return}
 $game=[IO.Path]::GetFileNameWithoutExtension($path) -replace '-clip-\d+-\d+.*$',''
 if($game -match '^(Desktop|Gameplay|chrome|msedge|firefox|brave|opera|discord|spotify|explorer|powershell|pwsh|GoopClip|steam|LeagueClient|RiotClientServices|WindowsTerminal|cmd|notepad|obs64)$'){return}
 if(!$script:reviewGames.ContainsKey($sourcePid)){
   $p=Get-Process -Id $sourcePid -ErrorAction SilentlyContinue
   if($p){try{$null=$p.Handle}catch{$p=$null}}
   $script:reviewGames[$sourcePid]=@{Process=$p;Game=$game;File=[IO.Path]::GetFileName($path)}
 }else{$script:reviewGames[$sourcePid].File=[IO.Path]::GetFileName($path)}
}
function reviewExitedGames {
 if($script:quit){return}
 foreach($key in @($script:reviewGames.Keys)){
   $entry=$script:reviewGames[$key]
   if($entry.Process -and !$entry.Process.HasExited){continue}
   [void]$script:reviewGames.Remove($key)
   if($entry.Process){$entry.Process.Dispose()}
   if($prefs.ReviewAfterGame -ne 'On'){continue}
   $script:selectedGame=$entry.Game
   $script:signature=$null
   showMainWindow
   $SettingsPane.Visibility='Collapsed';$Workspace.Visibility='Visible';$SettingsButton.Content='Settings'
   refresh
   $row=$Library.Items|Where-Object Name -eq $entry.File|Select-Object -First 1
   if($row){$Library.SelectedItem=$row}
   $JobStatus.Text="New clips from $($entry.Game)"
   [void]$w.Activate()
 }
}
# The launcher signals this event when the user opens an already-running app.
$script:showRequest=$null
try{$script:showRequest=[Threading.EventWaitHandle]::OpenExisting('Local\GoopClip.ShowWindow')}catch{}
function showMainWindow {
 if($script:quit){return}
 $w.ShowInTaskbar=$true
 $w.WindowState='Normal'
 $w.Show()
 $script:signature=$null
 refresh
 [void]$w.Activate()
}
$tray=New-Object Windows.Forms.NotifyIcon;$script:trayIcon=$null
if(Test-Path -LiteralPath $iconFile){try{$script:trayIcon=New-Object Drawing.Icon($iconFile)}catch{}}
$tray.Icon=if($script:trayIcon){$script:trayIcon}else{[Drawing.SystemIcons]::Application};$tray.Text='GoopClip - Replay off';$tray.Visible=$true
$menu=New-Object Windows.Forms.ContextMenuStrip
[void]$menu.Items.Add('Open GoopClip',$null,{guard {showMainWindow}})
[void]$menu.Items.Add('Start / stop replay',$null,{guard {if($script:rec){stopReplay}else{startReplay}}})
[void]$menu.Items.Add('Start / stop recording',$null,{guard {toggleManualRecording}})
function takeScreenshot {
 $screens=[Windows.Forms.Screen]::AllScreens
 $index=if($script:rec){$script:activeMonitor}else{[int]$prefs.Monitor}
 if($index -ge $screens.Count){throw 'Screenshot monitor is unavailable.'}
 $screen=$screens[$index].Bounds
 $dir=Join-Path $prefs.Folder 'Screenshots';[void][IO.Directory]::CreateDirectory($dir)
 $game=detectedGame;$label=if($game){$game.ProcessName}else{'Desktop'}
 $path=Join-Path $dir ("$label-"+[datetime]::Now.ToString('yyyyMMdd-HHmmss-fff')+'.png')
 $bitmap=New-Object Drawing.Bitmap($screen.Width,$screen.Height)
 try{$graphics=[Drawing.Graphics]::FromImage($bitmap);try{$graphics.CopyFromScreen($screen.Location,[Drawing.Point]::Empty,$screen.Size)}finally{$graphics.Dispose()};$bitmap.Save($path,[Drawing.Imaging.ImageFormat]::Png)}finally{$bitmap.Dispose()}
 $JobStatus.Text="Screenshot saved: $path"
 if($prefs.SaveBanner -eq 'On'){showSaveBanner $prefs.BannerStyle 'Screenshot saved'}
}
function screenshotTick {
 if(!$prefs.ScreenshotHotkey){$script:screenshotHeld=$false;return}
 $parts=(canonicalReplayKey $prefs.ScreenshotHotkey).Split('+');$key=$parts[-1]
 $vk=if($key -match '^F(\d+)$'){111+[int]$Matches[1]}else{[int][char]$key}
 $pressed=[GoopForeground]::GetAsyncKeyState($vk) -lt 0
 foreach($pair in @('CTRL|17','SHIFT|16','ALT|18','WIN|91')){
  $name,$code=$pair.Split('|');$down=[GoopForeground]::GetAsyncKeyState([int]$code) -lt 0
  if($name -eq 'WIN'){$down=$down -or [GoopForeground]::GetAsyncKeyState(92) -lt 0}
  if($down -ne ($parts -contains $name)){$pressed=$false}
 }
 if($pressed -and !$script:screenshotHeld){$script:screenshotHeld=$true;takeScreenshot}
 $script:screenshotHeld=$pressed
}
[void]$menu.Items.Add('Take screenshot',$null,{guard {takeScreenshot}})
function quitGoopClip {if(!(flushSettingsSave)){[void](showAppMessage $settingsSaveStatus.Text 'GoopClip settings');return};$script:quit=$true;$w.Close()}
$QuitButton.Add_Click({guard {quitGoopClip}})
[void]$menu.Items.Add('Quit GoopClip',$null,{guard {quitGoopClip}});$tray.ContextMenuStrip=$menu
$tray.Add_DoubleClick({guard {showMainWindow}})
function hideMainWindow {
 if($script:quit){return}
 try{$Player.Pause();$script:playing=$false;syncLiveMix -Seek}catch{Write-Warning $_.Exception.Message}
 $w.ShowInTaskbar=$false
 $w.Hide()
}
$w.ShowInTaskbar=(!$StartInTray -or $SmokeTest)
# Minimize is normal Windows taskbar behavior. Only X hides to the tray.
$w.Add_StateChanged({if($w.WindowState -eq 'Minimized'){
 try{$Player.Pause();$script:playing=$false;syncLiveMix -Seek}catch{Write-Warning $_.Exception.Message}
}})
$w.Add_Closed({[Windows.Threading.Dispatcher]::CurrentDispatcher.BeginInvokeShutdown([Windows.Threading.DispatcherPriority]::Background)})
$w.Add_Closing({param($sender,$eventArgs)
 # A normal window close is not an application exit. Defer hiding until
 # WPF has finished processing the canceled Closing event.
 if(!$SmokeTest -and !$script:quit){
  $eventArgs.Cancel=$true
  [void]$w.Dispatcher.BeginInvoke([Windows.Threading.DispatcherPriority]::Normal,[Action]{hideMainWindow})
  return
 }
 if($script:jobTask -or $script:rec -or $script:audioTask -or $script:recoveryTask){$eventArgs.Cancel=$true;$script:quit=$true;stopReplay;$JobStatus.Text='Finishing background work before exit'}
})
$timer=New-Object Windows.Threading.DispatcherTimer;$timer.Interval=[timespan]::FromMilliseconds(400);$tick=0
$timer.Add_Tick({
 try{
 pumpLiveMix
 pumpWaveforms
 pumpFramePreview
 pumpEditorThumbnails
 pumpDiagnostics
 pumpUpdates
 pumpRecovery
 pumpDuplicateScan

 if($script:showRequest -and $script:showRequest.WaitOne(0)){showMainWindow}
 $script:tick++
 if($script:tick -eq 1 -or ($script:tick % 5) -eq 0){
   if($w.IsVisible -and $w.WindowState -ne 'Minimized'){refresh}
   reviewExitedGames
   try{autoCleanupTick}catch{Write-Warning $_.Exception.Message}
   try{autoReplayTick}catch{
     $Status.Text="Automatic replay failed: $($_.Exception.Message)"
     $JobStatus.Text=$Status.Text
     $tray.Text='GoopClip - automatic replay failed'
     Write-Warning $Status.Text
   }
 }
 if($script:rec){
 pumpReplayEvents
 if(([datetime]::Now-$script:replayStartedAt).TotalMinutes -gt 2){$script:replayRetries=0}
 if($rec.Process.HasExited){$old=$script:rec;$script:rec=$null;$ManualRecord.Content='Record';$ManualRecord.IsEnabled=$true;Remove-Item -LiteralPath $script:recordPath -ErrorAction SilentlyContinue;$Fields.IsEnabled=$true;$Toggle.IsEnabled=$true;$Toggle.Content='Start replay';$Dot.Fill='Gray';$Status.Text="Replay off  |  $($prefs.Hotkey)";$tray.Text="GoopClip - Replay off";Remove-Item -LiteralPath $stopPath -ErrorAction SilentlyContinue;try{finish $old}catch{$JobStatus.Text=$_.Exception.Message;scheduleReplayRetry}}
 }
 pumpExportProgress
 if($script:jobTask -and $jobTask.Process.HasExited){$old=$script:jobTask;$script:jobTask=$null;try{finish $old;if($old.Tag -eq 'Trim'){checkStorage 0;[IO.File]::Move($tempTrim,$destination);refresh}elseif($old.Tag -eq 'MixPreview'){if($Library.SelectedItem.FullName -eq $script:mixSource){$Player.Close();if($script:mixPreviewFile){Remove-Item -LiteralPath $script:mixPreviewFile -ErrorAction SilentlyContinue};$script:mixPreviewFile=$destination;$script:previewSwitch=$true;$script:playing=$false;$Player.Source=[uri]$destination;$Player.Play();$Player.Pause()}else{Remove-Item -LiteralPath $destination -ErrorAction SilentlyContinue}}else{if($Library.SelectedItem.FullName -eq $script:exportSource){$script:exported=$destination;$Drag.IsEnabled=$true;$DragLabel.Text=('Drag exported video - {0:N2} MB' -f ((Get-Item -LiteralPath $destination).Length/1000000));$Drag.ToolTip=$destination;$Drag.Visibility='Visible';$id=[guid]::NewGuid().ToString('N');$pending.Enqueue([pscustomobject]@{FullName=$destination;Thumb=$null;Jpg=(Join-Path $cacheDir "$id.jpg");SecondsFile=(Join-Path $cacheDir "$id.duration");Clock='';Detail=''})}};$JobStatus.Text="Ready: $destination";if($old.Tag -eq 'Export'){$ExportProgress.Value=100;$ExportStatus.Text='Export complete'}}catch{if($old.Tag -eq 'Export'){$ExportProgress.Value=0;$ExportStatus.Text=$_.Exception.Message;Remove-Item -LiteralPath $destination -ErrorAction SilentlyContinue;if($_.Exception.Message -match 'Could not meet file size limit|Target too small'){[void](showAppMessage 'The video could not fit the selected size limit. Try trimming the clip, reducing resolution or frame rate, or choosing a larger file limit.' 'Export size limit')}};throw}finally{if($old.Tag -eq 'Export'){$ExportProgress.IsIndeterminate=$false;setExportBusy $false};if($old.Tag -eq 'Trim'){Remove-Item -LiteralPath $tempTrim -ErrorAction SilentlyContinue}}}
 if($script:quit -and !$script:rec -and !$script:jobTask -and !$script:audioTask -and !$script:recoveryTask){$w.Close()}
 }catch{$JobStatus.Text=$_.Exception.Message;$Status.Text=$_.Exception.Message;Write-Warning $_.Exception.Message;if(!$script:rec){$tray.Text='GoopClip - check replay status'}}
})
$eventTimer=New-Object Windows.Threading.DispatcherTimer;$eventTimer.Interval=[timespan]::FromMilliseconds(100)
$eventTimer.Add_Tick({try{pumpReplayEvents;if(!$SmokeTest){screenshotTick}}catch{Write-Warning $_.Exception.Message}})
$previewTimer=New-Object Windows.Threading.DispatcherTimer;$previewTimer.Interval=[timespan]::FromMilliseconds(100)
$previewTimer.Add_Tick({try{pumpPreviews}catch{}})
$timelineTimer=New-Object Windows.Threading.DispatcherTimer;$timelineTimer.Interval=[timespan]::FromMilliseconds(33)
$timelineTimer.Add_Tick({if($w.IsVisible -and $Timeline.IsEnabled -and $script:playing -and !$script:dragMode){$script:point=$Player.Position.TotalSeconds;drawTimeline}})
paint;if(!$StartInTray -or $SmokeTest){refresh}
if(!$SmokeTest){try{
 $retained=@(retainedRecordings)
 if($retained.Count){$recoverRecording.Content="Recover interrupted recording ($($retained.Count) found)";$JobStatus.Text='Interrupted recording found. Use Settings > Storage to recover it when ready.'}
}catch{Write-Warning $_.Exception.Message}}
startupMark 'Desktop ready; starting dispatcher timers';if(!$SmokeTest -and $prefs.UpdateChecks -eq 'On'){checkUpdates};$timer.Start();$eventTimer.Start();$previewTimer.Start();$timelineTimer.Start()
try{if($SmokeTest){$w.Show();$w.UpdateLayout();$modalProbe=newThemedDialog 'UI smoke test';$modalProbe.Window.Close();$w.Close();Write-Output 'Desktop controls initialized'}else{if(!$StartInTray){$w.Show();refresh};[Windows.Threading.Dispatcher]::Run()}}finally{
 $settingsSaveTimer.Stop();$timer.Stop();$eventTimer.Stop();$previewTimer.Stop();$timelineTimer.Stop();$bannerTimer.Stop()
 $tray.Dispose()
 if($script:trayIcon){$script:trayIcon.Dispose()}
 [GoopTaskbar]::Release()
 if($script:showRequest){$script:showRequest.Dispose()}
 if($script:duplicateWorker){try{$script:duplicateWorker.Stop()}finally{$script:duplicateWorker.Dispose()}}
 if($script:updateWorker){try{$script:updateWorker.Stop()}finally{$script:updateWorker.Dispose()}}
 if($script:diagWorker){try{$script:diagWorker.Stop()}finally{$script:diagWorker.Dispose()}}
 try{closeLiveMix}catch{}
 if($script:rec){try{stopReplay;$null=$script:rec.Process.WaitForExit(8000)}catch{}}
 if($script:worker){try{$script:worker.Stop()}finally{$script:worker.Dispose()}}
 if($script:waveTask){try{$script:waveTask.Stop()}finally{$script:waveTask.Dispose()}}
 if($script:stripTask){try{$script:stripTask.Stop()}finally{$script:stripTask.Dispose()};Remove-Item -LiteralPath $script:stripFolder -Recurse -Force -ErrorAction SilentlyContinue}
 if($script:frameTask){try{$script:frameTask.Stop()}finally{$script:frameTask.Dispose()};Remove-Item -LiteralPath $script:frameOutput -ErrorAction SilentlyContinue}
 foreach($entry in $script:reviewGames.Values){if($entry.Process){$entry.Process.Dispose()}}
 try{$Player.Close()}catch{}
 if($script:mixPreviewFile){Remove-Item -LiteralPath $script:mixPreviewFile -ErrorAction SilentlyContinue}
 try{$banner.Close()}catch{}
 if($SmokeTest){Remove-Item -LiteralPath $state -Recurse -Force -ErrorAction SilentlyContinue}
}
