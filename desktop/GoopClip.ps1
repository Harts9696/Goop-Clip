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
$mainState=Join-Path $env:LOCALAPPDATA 'GoopClip'
$state=$mainState
$devPreview=Test-Path -LiteralPath (Join-Path $root 'GOOPCLIP-DEV.txt')
if($devPreview){
 $state=Join-Path $env:LOCALAPPDATA 'GoopClip-Dev'
 $defaultFolder=Join-Path ([Environment]::GetFolderPath('MyVideos')) 'GoopClip-Dev'
}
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
$libraryState=if($devPreview -and !$SmokeTest){$mainState}else{$state}
[void][IO.Directory]::CreateDirectory($libraryState)
$metadataPath=Join-Path $libraryState 'clip-metadata.json'
$script:clipMetadata=@{};$script:metadataReadOk=$true
if(Test-Path -LiteralPath $metadataPath){try{$raw=Get-Content -LiteralPath $metadataPath -Raw;if(!$raw -or !$raw.TrimStart().StartsWith('{')){throw 'Invalid metadata'};$data=$raw|ConvertFrom-Json;foreach($entry in $data.PSObject.Properties){$script:clipMetadata[$entry.Name]=$entry.Value}}catch{$script:metadataReadOk=$false}}
function writeClipMetadata {
 if(!$script:metadataReadOk){throw 'Clip metadata could not be read. To protect favorites, cleanup and metadata changes are disabled.'}
 $tmp=$metadataPath+'.tmp'
 $script:clipMetadata|ConvertTo-Json -Depth 4|Set-Content -LiteralPath $tmp -Encoding UTF8
 if([IO.File]::Exists($metadataPath)){[IO.File]::Replace($tmp,$metadataPath,($metadataPath+'.bak'))}else{[IO.File]::Move($tmp,$metadataPath)}
}

$prefs=@{Folder=$defaultFolder;DevMainFolder='';Theme='Forest';CalendarTheme='Holidays';HoverHelp='On';Accent='';Height='native';Encoder='h264_nvenc';Fps='120';Mbps='40';Seconds='60';Hotkey='Ctrl+Shift+F10';ExtraHotkeys='';PostRoll='0';Monitor='0';Mic='default';Playback='';Limit='10';ExportHeight='720';ExportFps='60';ExportCodec='H.264';SaveBanner='On';SaveSound='On';SoundChoice='Soft chime';BannerStyle='Minimal';BannerText='Goop Clipped';BannerPreset='Goop Clipped';RecordHotkey='';RecordNotify='On';ReviewAfterGame='On';AudioExclude='';AudioTracks='';AudioMode='Auto separate active apps';MicNoise='Off';StorageGB='0';Startup='Off';ReplayAuto='Manual';TraySleep='5 minutes';GameApps='Wow.exe, RobloxPlayerBeta.exe, League of Legends.exe';UpdateChecks='On';UpdatePromptVersion='1';UpdateFolder='';Cleanup='Off';CleanupDays='30';ProfileMode='Default';CaptureMode='Monitor';ReplayRecovery='On';BannerPosition='Top right';ScreenshotHotkey='';LibrarySort='Newest first';MicMix='100';GameMix='100';DiscordMix='100'}
# Keep a complete previous generation, including when an export or sort
# changes a preference outside the settings pane.
function readProfile([string]$path){
 $raw=Get-Content -LiteralPath $path -Raw -ErrorAction Stop
 if(!$raw -or !$raw.TrimStart().StartsWith('{')){throw 'Invalid profile'}
 $value=$raw|ConvertFrom-Json -ErrorAction Stop
 if(!$value -or !$value.PSObject.Properties['Folder'] -or ![IO.Path]::IsPathRooted([string]$value.Folder)){throw 'Invalid clip folder'}
 return $value
}
function writeProfile($value){
 $tmp=$config+'.tmp'
 try{
  $value|ConvertTo-Json -Depth 6|Set-Content -LiteralPath $tmp -Encoding UTF8 -ErrorAction Stop
  $null=readProfile $tmp
  if([IO.File]::Exists($config)){
   [IO.File]::Replace($tmp,$config,($config+'.bak'))
  }else{[IO.File]::Move($tmp,$config)}
 }finally{Remove-Item -LiteralPath $tmp -Force -ErrorAction SilentlyContinue}
}
function loadProfile {
 if(Test-Path -LiteralPath $config){
  try{return readProfile $config}catch{
   # Keep the broken file intact for diagnosis. Fail closed on a read-only disk.
   [IO.File]::Move($config,($config+'.invalid-'+[guid]::NewGuid().ToString('N')))
   $script:profileNotice='Settings unreadable. Defaults loaded. The original file was kept.'
  }
 }
 if(Test-Path -LiteralPath ($config+'.bak')){
  try{$previous=readProfile ($config+'.bak')}catch{return}
  $previous|Add-Member -NotePropertyName Cleanup -NotePropertyValue 'Off' -Force
  $previous|Add-Member -NotePropertyName ReplayAuto -NotePropertyValue 'Manual' -Force
  $previous|Add-Member -NotePropertyName UpdateChecks -NotePropertyValue 'Off' -Force
  writeProfile $previous
  $script:profileNotice='Restored previous settings. Review cleanup, automatic replay and update checks before re-enabling.'
  return $previous
 }
}
$saved=loadProfile
$prefs.LibraryHidden='Off'
$prefs.ShareSizes='10,25,50,100,500'
if($saved){foreach($k in @($prefs.Keys)){if($null -ne $saved.$k){$prefs[$k]=[string]$saved.$k}}}
# Dev and the installer use the same launcher mutex. Share the clip library
# (including titles, favorites, bookmarks and cached custom thumbnails), not
# capture settings, updater state or scratch files. Never touch real data in smoke tests.
function Resolve-DevLibraryFolder([string]$regular,[string]$legacy,[string]$selected,[string]$previousMain){
 if(!$selected -or ($previousMain -and $selected -eq $previousMain) -or (!$previousMain -and $selected -eq $legacy)){return $regular}
 return $selected
}
if($devPreview -and !$SmokeTest){
 $regularFolder=Join-Path ([Environment]::GetFolderPath('MyVideos')) 'GoopClip'
 $regularConfig=Join-Path $mainState 'desktop.json'
 foreach($candidate in @($regularConfig,($regularConfig+'.bak'))){
  if(Test-Path -LiteralPath $candidate){
   try{$regularFolder=[string](readProfile $candidate).Folder;break}catch{}
  }
 }
 $prefs.Folder=Resolve-DevLibraryFolder $regularFolder $defaultFolder $prefs.Folder $prefs.DevMainFolder
 $prefs.DevMainFolder=$regularFolder
 $prefs.Cleanup='Off'
}
# Earlier builds shipped with launch checks off and no in-app prompts.
if($saved -and !$saved.PSObject.Properties['UpdatePromptVersion'] -and !$prefs.UpdateFolder -and !$script:profileNotice){$prefs.UpdateChecks='On'}
if($saved -and !$saved.PSObject.Properties['BannerPreset'] -and $prefs.BannerText -ne 'Goop Clipped'){$prefs.BannerPreset='Custom'}
if($prefs.SoundChoice -in 'Mechanical shutter','Digital shutter'){$prefs.SoundChoice='Camera shutter'}
if($prefs.SoundChoice -in 'Windows notification','Windows exclamation'){$prefs.SoundChoice='Windows chime'}
if($prefs.MicNoise -in 'On','Neural (AI)'){$prefs.MicNoise='Balanced'}
if($saved -and !$saved.PSObject.Properties['AudioMode']){
 if($prefs.AudioTracks){$prefs.AudioMode='Selected apps only'}elseif($prefs.AudioExclude){$prefs.AudioMode='Exclude one app'}
}
[xml]$xml=@'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation" xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml" Title="GoopClip" Width="1180" Height="750" MinWidth="900" MinHeight="580" FontFamily="Segoe UI" FontSize="14" TextOptions.TextFormattingMode="Display" SnapsToDevicePixels="True" WindowStartupLocation="CenterScreen" UseLayoutRounding="True">
<Window.Resources>
<DrawingBrush x:Key="Slime" Stretch="Fill">
 <DrawingBrush.Drawing><DrawingGroup>
  <GeometryDrawing Geometry="M0,0 H500 V22 Q485,22 480,11 C457,4 467,37 449,37 C431,37 454,9 428,12 C391,20 420,62 400,62 C384,62 402,18 382,14 Q364,10 348,16 C325,25 335,6 307,8 Q276,10 268,16 C250,30 258,47 248,47 C234,47 253,10 227,12 Q207,16 190,10 C153,3 168,28 152,27 C138,26 148,8 129,10 C109,10 118,48 104,48 C88,48 112,7 79,14 C54,20 76,79 54,79 C35,79 63,17 36,16 C15,15 34,38 0,40 Z">
   <GeometryDrawing.Brush><LinearGradientBrush StartPoint="0,0" EndPoint="0,1">
    <GradientStop Color="#EEFF73" Offset="0"/><GradientStop Color="#ACED17" Offset=".12"/>
    <GradientStop Color="#59B916" Offset=".45"/><GradientStop Color="#268425" Offset="1"/>
   </LinearGradientBrush></GeometryDrawing.Brush>
   <GeometryDrawing.Pen><Pen Brush="#578B12" Thickness="1.4"/></GeometryDrawing.Pen>
  </GeometryDrawing>
  <GeometryDrawing Brush="#C9FFFFC1" Geometry="M5,6 Q22,0 40,6 Q24,5 5,9 Z M49,15 Q57,19 51,43 Z M48,66 A3,5 0 1 0 54,66 A3,5 0 1 0 48,66 M99,33 Q97,13 109,10 Q102,16 99,33 M153,7 Q178,0 196,7 L170,6 Z M242,15 Q250,17 245,33 Z M277,6 Q304,0 322,5 Z M394,20 Q400,25 395,46 Z M396,54 A2,3 0 1 0 400,54 A2,3 0 1 0 396,54 M444,21 Q447,10 455,10 Q448,12 444,21"/>
  <GeometryDrawing Brush="#AA85D627" Geometry="M103,56 C87,76 118,76 103,56 M401,67 C392,83 409,83 401,67 M453,44 A4,4 0 1 0 461,44 A4,4 0 1 0 453,44"/>
 </DrawingGroup></DrawingBrush.Drawing>
</DrawingBrush>
<LinearGradientBrush x:Key="Gel" StartPoint="0,0" EndPoint="0,1">
 <GradientStop Color="#58F6FF9B" Offset="0"/><GradientStop Color="#09BAFF2D" Offset=".34"/>
 <GradientStop Color="#00122D09" Offset=".7"/><GradientStop Color="#42093304" Offset="1"/>
</LinearGradientBrush>
<SolidColorBrush x:Key="Panel" Color="#212827"/><SolidColorBrush x:Key="Surface" Color="#303936"/><SolidColorBrush x:Key="Accent" Color="#92D9AC"/><SolidColorBrush x:Key="Text" Color="#EDF3EF"/><SolidColorBrush x:Key="Ink" Color="#111714"/>
<SolidColorBrush x:Key="Line" Color="#24FFFFFF"/>
<SolidColorBrush x:Key="Hover" Color="#16FFFFFF"/>
<SolidColorBrush x:Key="Wash" Color="#2283D6A0"/>
<Style TargetType="Button"><Setter Property="HorizontalContentAlignment" Value="Center"/><Setter Property="Padding" Value="11,6"/><Setter Property="FontSize" Value="13"/><Setter Property="FontWeight" Value="SemiBold"/><Setter Property="Margin" Value="3"/><Setter Property="Cursor" Value="Hand"/><Setter Property="Foreground" Value="{DynamicResource Text}"/><Setter Property="Background" Value="{DynamicResource Surface}"/><Setter Property="Template"><Setter.Value><ControlTemplate TargetType="Button"><Border x:Name="Face" Background="{TemplateBinding Background}" CornerRadius="8" BorderBrush="Transparent" BorderThickness="1"><Grid><Border CornerRadius="7" Background="{DynamicResource GoopGloss}" IsHitTestVisible="False"/><Border x:Name="Tint" CornerRadius="7"/><ContentPresenter Margin="{TemplateBinding Padding}" HorizontalAlignment="{TemplateBinding HorizontalContentAlignment}" VerticalAlignment="Center"/></Grid></Border><ControlTemplate.Triggers><Trigger Property="IsKeyboardFocused" Value="True"><Setter TargetName="Face" Property="BorderBrush" Value="{DynamicResource Text}"/></Trigger><Trigger Property="IsMouseOver" Value="True"><Setter TargetName="Tint" Property="Background" Value="{DynamicResource Hover}"/></Trigger><Trigger Property="IsPressed" Value="True"><Setter TargetName="Face" Property="Opacity" Value=".65"/></Trigger><Trigger Property="IsEnabled" Value="False"><Setter TargetName="Face" Property="Opacity" Value=".5"/></Trigger></ControlTemplate.Triggers></ControlTemplate></Setter.Value></Setter></Style>
<Style x:Key="GlyphButton" TargetType="Button" BasedOn="{StaticResource {x:Type Button}}">
 <Setter Property="Margin" Value="2"/><Setter Property="MinHeight" Value="30"/>
 <Setter Property="Template"><Setter.Value><ControlTemplate TargetType="Button">
 <Border x:Name="Plate" CornerRadius="8" BorderThickness="1" BorderBrush="Transparent" Background="{TemplateBinding Background}">
  <Grid><Border CornerRadius="7" Background="{DynamicResource GoopGloss}" IsHitTestVisible="False"/><Border x:Name="HoverLayer" CornerRadius="7"/>
   <DockPanel Margin="{TemplateBinding Padding}" HorizontalAlignment="{TemplateBinding HorizontalContentAlignment}" VerticalAlignment="Center">
    <Path x:Name="Glyph" Width="15" Height="15" Stretch="Uniform" Data="{Binding Tag, RelativeSource={RelativeSource TemplatedParent}}" Stroke="{TemplateBinding Foreground}" StrokeThickness="1.55" StrokeLineJoin="Round" StrokeStartLineCap="Round" StrokeEndLineCap="Round" VerticalAlignment="Center"/>
    <TextBlock x:Name="Label" Text="{TemplateBinding Content}" Margin="8,0,0,0" VerticalAlignment="Center" TextTrimming="CharacterEllipsis"/>
   </DockPanel>
  </Grid>
 </Border>
 <ControlTemplate.Triggers>
  <Trigger Property="Content" Value=""><Setter TargetName="Label" Property="Visibility" Value="Collapsed"/></Trigger>
  <Trigger Property="Content" Value="Stop recording"><Setter TargetName="Glyph" Property="Data" Value="M2,2 H14 V14 H2 Z"/><Setter TargetName="Glyph" Property="Fill" Value="#FF696D"/></Trigger>
  <Trigger Property="Content" Value="Stop replay"><Setter TargetName="Glyph" Property="Data" Value="M2,2 H14 V14 H2 Z"/><Setter TargetName="Glyph" Property="Fill" Value="{DynamicResource Ink}"/></Trigger>
  <Trigger Property="Name" Value="ManualRecord"><Setter TargetName="Glyph" Property="Stroke" Value="#FF696D"/></Trigger>
  <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="HoverLayer" Property="Background" Value="{DynamicResource Hover}"/></Trigger>
  <Trigger Property="IsKeyboardFocused" Value="True"><Setter TargetName="Plate" Property="BorderBrush" Value="{DynamicResource Text}"/></Trigger>
  <Trigger Property="IsPressed" Value="True"><Setter TargetName="Plate" Property="Opacity" Value=".64"/></Trigger>
  <Trigger Property="IsEnabled" Value="False"><Setter TargetName="Plate" Property="Opacity" Value=".46"/></Trigger>
 </ControlTemplate.Triggers>
 </ControlTemplate></Setter.Value></Setter>
</Style>
<Style TargetType="TextBox"><Setter Property="Padding" Value="12,8"/><Setter Property="Margin" Value="3"/><Setter Property="Foreground" Value="{DynamicResource Text}"/><Setter Property="Background" Value="{DynamicResource Surface}"/><Setter Property="CaretBrush" Value="{DynamicResource Text}"/><Setter Property="Template"><Setter.Value><ControlTemplate TargetType="TextBox"><Border x:Name="Field" Background="{TemplateBinding Background}" BorderBrush="{DynamicResource Line}" BorderThickness="{TemplateBinding BorderThickness}" CornerRadius="8"><ScrollViewer x:Name="PART_ContentHost"/></Border><ControlTemplate.Triggers><Trigger Property="IsKeyboardFocusWithin" Value="True"><Setter TargetName="Field" Property="BorderBrush" Value="{DynamicResource Accent}"/></Trigger></ControlTemplate.Triggers></ControlTemplate></Setter.Value></Setter></Style>
<Style x:Key="ModernSelect" TargetType="ComboBox"><Setter Property="Margin" Value="3"/><Setter Property="Foreground" Value="{DynamicResource Text}"/><Setter Property="Background" Value="{DynamicResource Surface}"/><Setter Property="MinHeight" Value="32"/><Setter Property="Template"><Setter.Value><ControlTemplate TargetType="ComboBox"><Grid><ToggleButton Focusable="False" IsChecked="{Binding IsDropDownOpen,Mode=TwoWay,RelativeSource={RelativeSource TemplatedParent}}"><ToggleButton.Template><ControlTemplate TargetType="ToggleButton"><Border x:Name="SelectFace" Background="{DynamicResource Surface}" BorderBrush="{DynamicResource Line}" BorderThickness="1" CornerRadius="8" Padding="10,6"><DockPanel><Path DockPanel.Dock="Right" Margin="9,0,1,0" VerticalAlignment="Center" Data="M0,0 L4,4 8,0" Stroke="{DynamicResource Text}" StrokeThickness="1.5" Opacity=".75"/><ContentPresenter/></DockPanel></Border><ControlTemplate.Triggers><Trigger Property="IsMouseOver" Value="True"><Setter TargetName="SelectFace" Property="BorderBrush" Value="{DynamicResource Accent}"/></Trigger><Trigger Property="IsChecked" Value="True"><Setter TargetName="SelectFace" Property="BorderBrush" Value="{DynamicResource Accent}"/></Trigger></ControlTemplate.Triggers></ControlTemplate></ToggleButton.Template><ContentPresenter x:Name="SelectedLabel" Content="{TemplateBinding SelectionBoxItem}" ContentTemplate="{TemplateBinding SelectionBoxItemTemplate}" TextElement.Foreground="{DynamicResource Text}"/></ToggleButton>
<TextBox x:Name="PART_EditableTextBox" BorderThickness="0" Visibility="Collapsed" Margin="8,0,30,0" Padding="2,0" VerticalAlignment="Center" Background="Transparent" Foreground="{DynamicResource Text}" CaretBrush="{DynamicResource Text}" IsReadOnly="{TemplateBinding IsReadOnly}"/>
<Popup x:Name="PART_Popup" IsOpen="{TemplateBinding IsDropDownOpen}" Placement="Bottom" AllowsTransparency="True" Focusable="False"><Border Background="{DynamicResource Panel}" BorderBrush="{DynamicResource Surface}" BorderThickness="1" CornerRadius="7" MinWidth="{TemplateBinding ActualWidth}" MaxHeight="320"><ScrollViewer Margin="4" VerticalScrollBarVisibility="Auto"><ItemsPresenter/></ScrollViewer></Border></Popup></Grid><ControlTemplate.Triggers>
<Trigger Property="IsEditable" Value="True"><Setter TargetName="SelectedLabel" Property="Visibility" Value="Collapsed"/><Setter TargetName="PART_EditableTextBox" Property="Visibility" Value="Visible"/></Trigger>
<Trigger Property="IsEnabled" Value="False"><Setter Property="Opacity" Value=".55"/></Trigger>
</ControlTemplate.Triggers></ControlTemplate></Setter.Value></Setter><Setter Property="ItemContainerStyle"><Setter.Value><Style TargetType="ComboBoxItem"><Setter Property="Foreground" Value="{DynamicResource Text}"/><Setter Property="Padding" Value="12,8"/><Setter Property="Template"><Setter.Value><ControlTemplate TargetType="ComboBoxItem"><Border x:Name="Item" Background="Transparent" Padding="{TemplateBinding Padding}" CornerRadius="5"><ContentPresenter/></Border><ControlTemplate.Triggers><Trigger Property="IsHighlighted" Value="True"><Setter TargetName="Item" Property="Background" Value="{DynamicResource Surface}"/></Trigger><Trigger Property="IsSelected" Value="True"><Setter TargetName="Item" Property="Background" Value="{DynamicResource Wash}"/></Trigger></ControlTemplate.Triggers></ControlTemplate></Setter.Value></Setter></Style></Setter.Value></Setter></Style>
<Style TargetType="ContextMenu"><Setter Property="Background" Value="{DynamicResource Panel}"/><Setter Property="Foreground" Value="{DynamicResource Text}"/><Setter Property="BorderBrush" Value="{DynamicResource Surface}"/><Setter Property="Padding" Value="6"/><Setter Property="Template"><Setter.Value><ControlTemplate TargetType="ContextMenu"><Border Background="{TemplateBinding Background}" BorderBrush="{TemplateBinding BorderBrush}" BorderThickness="1" CornerRadius="9" Padding="{TemplateBinding Padding}"><ScrollViewer MaxHeight="360" VerticalScrollBarVisibility="Auto"><ItemsPresenter/></ScrollViewer></Border></ControlTemplate></Setter.Value></Setter></Style>
<Style TargetType="MenuItem">
 <Setter Property="Foreground" Value="{DynamicResource Text}"/>
 <Setter Property="Padding" Value="11,8"/>
 <Setter Property="FontSize" Value="13"/>
 <Setter Property="Template"><Setter.Value><ControlTemplate TargetType="MenuItem">
  <Border x:Name="Item" CornerRadius="6" Padding="{TemplateBinding Padding}" Background="Transparent">
   <DockPanel>
    <Path x:Name="More" DockPanel.Dock="Right" Margin="14,0,1,0" VerticalAlignment="Center" Stroke="{TemplateBinding Foreground}" StrokeThickness="1.4" Data="M1,1 L5,5 1,9" Visibility="Collapsed"/>
    <Popup x:Name="PART_Popup" Placement="Right" IsOpen="{TemplateBinding IsSubmenuOpen}" AllowsTransparency="True" Focusable="False" PlacementTarget="{Binding RelativeSource={RelativeSource TemplatedParent}}">
     <Border CornerRadius="9" Padding="5" Background="{DynamicResource Panel}" BorderThickness="1" BorderBrush="{DynamicResource Line}">
      <ItemsPresenter/>
     </Border>
    </Popup>
    <ContentPresenter ContentSource="Header" VerticalAlignment="Center"/>
   </DockPanel>
  </Border>
  <ControlTemplate.Triggers>
   <Trigger Property="HasItems" Value="True"><Setter TargetName="More" Property="Visibility" Value="Visible"/></Trigger>
   <Trigger Property="IsHighlighted" Value="True"><Setter TargetName="Item" Property="Background" Value="{DynamicResource Surface}"/></Trigger>
   <Trigger Property="IsSubmenuOpen" Value="True"><Setter TargetName="Item" Property="Background" Value="{DynamicResource Wash}"/></Trigger>
   <Trigger Property="IsEnabled" Value="False"><Setter TargetName="Item" Property="Opacity" Value=".55"/></Trigger>
  </ControlTemplate.Triggers>
 </ControlTemplate></Setter.Value></Setter>
</Style>
<Style TargetType="ComboBox" BasedOn="{StaticResource ModernSelect}"><Setter Property="Margin" Value="3"/><Setter Property="MinWidth" Value="74"/></Style>
<Style TargetType="Expander">
 <Setter Property="Template"><Setter.Value><ControlTemplate TargetType="Expander">
  <StackPanel>
   <ToggleButton x:Name="HeaderSite" Foreground="{TemplateBinding Foreground}" HorizontalAlignment="Left" Cursor="Hand" Content="{TemplateBinding Header}" IsChecked="{Binding IsExpanded,RelativeSource={RelativeSource TemplatedParent},Mode=TwoWay}">
    <ToggleButton.Template><ControlTemplate TargetType="ToggleButton">
     <Border x:Name="Face" Background="Transparent" Padding="7,6" BorderThickness="1" BorderBrush="Transparent" CornerRadius="7">
      <StackPanel Orientation="Horizontal">
       <Path x:Name="Arrow" Margin="0,0,9,0" VerticalAlignment="Center" Stroke="{TemplateBinding Foreground}" StrokeThickness="1.6" StrokeLineJoin="Round" Data="M1,2 L6,7 11,2" RenderTransformOrigin=".5,.5"/>
       <ContentPresenter VerticalAlignment="Center"/>
      </StackPanel>
     </Border>
     <ControlTemplate.Triggers>
      <Trigger Property="IsChecked" Value="True"><Setter TargetName="Arrow" Property="RenderTransform"><Setter.Value><RotateTransform Angle="180"/></Setter.Value></Setter></Trigger>
      <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="Face" Property="Background" Value="{DynamicResource Hover}"/></Trigger>
      <Trigger Property="IsKeyboardFocused" Value="True"><Setter TargetName="Face" Property="BorderBrush" Value="{DynamicResource Accent}"/></Trigger>
     </ControlTemplate.Triggers>
    </ControlTemplate></ToggleButton.Template>
   </ToggleButton>
   <ContentPresenter x:Name="Details" Visibility="Collapsed"/>
  </StackPanel>
  <ControlTemplate.Triggers><Trigger Property="IsExpanded" Value="True"><Setter TargetName="Details" Property="Visibility" Value="Visible"/></Trigger></ControlTemplate.Triggers>
 </ControlTemplate></Setter.Value></Setter>
</Style>
<Style x:Key="SliderFill" TargetType="RepeatButton"><Setter Property="Focusable" Value="False"/><Setter Property="Template"><Setter.Value><ControlTemplate TargetType="RepeatButton"><Border Background="{TemplateBinding Background}" Height="6" CornerRadius="3" VerticalAlignment="Center"/></ControlTemplate></Setter.Value></Setter></Style>
<Style TargetType="Slider"><Setter Property="Height" Value="22"/><Setter Property="Margin" Value="6,0"/><Setter Property="IsMoveToPointEnabled" Value="True"/><Setter Property="Template"><Setter.Value><ControlTemplate TargetType="Slider"><Grid Background="Transparent"><Track x:Name="PART_Track" VerticalAlignment="Center"><Track.DecreaseRepeatButton><RepeatButton Style="{StaticResource SliderFill}" Background="{DynamicResource Accent}" Command="Slider.DecreaseLarge"/></Track.DecreaseRepeatButton><Track.IncreaseRepeatButton><RepeatButton Style="{StaticResource SliderFill}" Background="{DynamicResource Surface}" Command="Slider.IncreaseLarge"/></Track.IncreaseRepeatButton><Track.Thumb><Thumb Width="18" Height="18" Cursor="Hand"><Thumb.Template><ControlTemplate TargetType="Thumb"><Ellipse x:Name="Knob" Fill="{DynamicResource Accent}" Stroke="{DynamicResource Panel}" StrokeThickness="2"/><ControlTemplate.Triggers><Trigger Property="IsMouseOver" Value="True"><Setter TargetName="Knob" Property="Opacity" Value=".8"/></Trigger><Trigger Property="IsDragging" Value="True"><Setter TargetName="Knob" Property="StrokeThickness" Value="3"/></Trigger></ControlTemplate.Triggers></ControlTemplate></Thumb.Template></Thumb></Track.Thumb></Track></Grid></ControlTemplate></Setter.Value></Setter></Style>
<Style x:Key="MixerSlider" TargetType="Slider"><Setter Property="Height" Value="28"/><Setter Property="Margin" Value="6,0"/><Setter Property="IsMoveToPointEnabled" Value="True"/><Setter Property="Template"><Setter.Value><ControlTemplate TargetType="Slider"><Grid Background="Transparent"><Track x:Name="PART_Track" VerticalAlignment="Center"><Track.DecreaseRepeatButton><RepeatButton Style="{StaticResource SliderFill}" Background="{DynamicResource Accent}" Command="Slider.DecreaseLarge"/></Track.DecreaseRepeatButton><Track.IncreaseRepeatButton><RepeatButton Style="{StaticResource SliderFill}" Background="{DynamicResource Surface}" Command="Slider.IncreaseLarge"/></Track.IncreaseRepeatButton><Track.Thumb><Thumb Width="14" Height="22" Cursor="SizeWE"><Thumb.Template><ControlTemplate TargetType="Thumb"><Border x:Name="Knob" Background="{DynamicResource Accent}" CornerRadius="5"><Border Width="2" Height="10" Background="{DynamicResource Ink}" CornerRadius="1"/></Border><ControlTemplate.Triggers><Trigger Property="IsMouseOver" Value="True"><Setter TargetName="Knob" Property="Opacity" Value=".8"/></Trigger><Trigger Property="IsDragging" Value="True"><Setter TargetName="Knob" Property="Opacity" Value=".65"/></Trigger></ControlTemplate.Triggers></ControlTemplate></Thumb.Template></Thumb></Track.Thumb></Track></Grid></ControlTemplate></Setter.Value></Setter></Style>
<Style TargetType="ScrollBar">
 <Setter Property="Width" Value="13"/><Setter Property="Stylus.IsFlicksEnabled" Value="False"/>
 <Setter Property="Template"><Setter.Value><ControlTemplate TargetType="ScrollBar">
 <Grid Background="Transparent"><Track x:Name="PART_Track" IsDirectionReversed="True" Orientation="{TemplateBinding Orientation}" Focusable="False">
  <Track.DecreaseRepeatButton><RepeatButton x:Name="Up" Command="ScrollBar.PageUpCommand" Opacity="0" Focusable="False"/></Track.DecreaseRepeatButton>
  <Track.Thumb><Thumb><Thumb.Template><ControlTemplate TargetType="Thumb"><Border Background="Transparent" Padding="4"><Border x:Name="Grip" CornerRadius="4" Background="{DynamicResource Text}" Opacity=".26"/></Border><ControlTemplate.Triggers><Trigger Property="IsMouseOver" Value="True"><Setter TargetName="Grip" Property="Opacity" Value=".6"/></Trigger></ControlTemplate.Triggers></ControlTemplate></Thumb.Template></Thumb></Track.Thumb>
  <Track.IncreaseRepeatButton><RepeatButton x:Name="Down" Command="ScrollBar.PageDownCommand" Opacity="0" Focusable="False"/></Track.IncreaseRepeatButton>
 </Track></Grid>
 <ControlTemplate.Triggers><Trigger Property="Orientation" Value="Horizontal"><Setter TargetName="PART_Track" Property="IsDirectionReversed" Value="False"/><Setter TargetName="Up" Property="Command" Value="ScrollBar.PageLeftCommand"/><Setter TargetName="Down" Property="Command" Value="ScrollBar.PageRightCommand"/></Trigger></ControlTemplate.Triggers>
 </ControlTemplate></Setter.Value></Setter>
 <Style.Triggers><Trigger Property="Orientation" Value="Horizontal"><Setter Property="Width" Value="Auto"/><Setter Property="Height" Value="13"/></Trigger></Style.Triggers>
</Style>
<Style TargetType="ToolTip"><Setter Property="Background" Value="{DynamicResource Panel}"/><Setter Property="Foreground" Value="{DynamicResource Text}"/><Setter Property="FontSize" Value="12"/><Setter Property="Template"><Setter.Value><ControlTemplate TargetType="ToolTip"><Border Background="{TemplateBinding Background}" BorderBrush="{DynamicResource Line}" BorderThickness="1" CornerRadius="7" Padding="10,7"><ContentPresenter/></Border></ControlTemplate></Setter.Value></Setter></Style>
</Window.Resources>
<Grid>
<Grid x:Name="SlimeFrame" Visibility="Collapsed" ClipToBounds="True" IsHitTestVisible="False">
 <Rectangle Fill="{StaticResource Slime}" Height="19" VerticalAlignment="Top"/>
 <Rectangle Fill="{StaticResource Slime}" Height="30" VerticalAlignment="Bottom" RenderTransformOrigin=".5,.5"><Rectangle.RenderTransform><RotateTransform Angle="180"/></Rectangle.RenderTransform></Rectangle>
 <Rectangle Fill="{StaticResource Slime}" Height="31" HorizontalAlignment="Left"><Rectangle.LayoutTransform><RotateTransform Angle="-90"/></Rectangle.LayoutTransform></Rectangle>
 <Rectangle Fill="{StaticResource Slime}" Height="39" HorizontalAlignment="Right"><Rectangle.LayoutTransform><RotateTransform Angle="90"/></Rectangle.LayoutTransform></Rectangle>
</Grid>
<DockPanel x:Name="RootLayout" Margin="16">
<DockPanel x:Name="TopBar" DockPanel.Dock="Top" Margin="3,0,2,15">
 <StackPanel Orientation="Horizontal" DockPanel.Dock="Left" VerticalAlignment="Center">
  <Grid Width="34" Height="34"><Border Background="{DynamicResource Accent}" CornerRadius="11"/><Path Data="M23,11 A10,10 0 1 0 25,19 H19" Stroke="{DynamicResource Ink}" StrokeThickness="2.6" StrokeStartLineCap="Round" StrokeEndLineCap="Round"/><Path Data="M15,12 L23,17 15,22 Z" Fill="{DynamicResource Ink}"/></Grid>
  <TextBlock FontSize="21" FontWeight="Bold" Text="GoopClip" Margin="10,0,0,0" VerticalAlignment="Center"/>
  <Button x:Name="LibraryToggle" Style="{StaticResource GlyphButton}" Margin="18,0,0,0" Padding="8,6"
          Background="Transparent" Foreground="{DynamicResource Text}" Content="" ToolTip="Hide library"
          AutomationProperties.Name="{Binding ToolTip,RelativeSource={RelativeSource Self}}"
          Visibility="{Binding Visibility,ElementName=Workspace}"/>
  <Border Width="1" Height="20" Background="{DynamicResource Line}" Margin="20,0,12,0"/>
 </StackPanel>
 <StackPanel Orientation="Horizontal" DockPanel.Dock="Right">
 <Button x:Name="Toggle" Style="{StaticResource GlyphButton}" Content="Start replay" Tag="M4,7 A8,8 0 1 1 3,15 M4,2 V7 H9 M10,8 L16,12 10,16 Z" ToolTip="Start replay" AutomationProperties.Name="{Binding Content,RelativeSource={RelativeSource Self}}" Background="{DynamicResource Accent}" Foreground="{DynamicResource Ink}" Padding="14,8" /><Button x:Name="ManualRecord" Style="{StaticResource GlyphButton}" Content="Record" Tag="M4,12 A8,8 0 1 1 20,12 A8,8 0 1 1 4,12 M9,12 A3,3 0 1 1 15,12 A3,3 0 1 1 9,12" ToolTip="Record" AutomationProperties.Name="{Binding Content,RelativeSource={RelativeSource Self}}" Background="{DynamicResource Surface}" Foreground="{DynamicResource Text}" Padding="12,8" />
 <Border Width="1" Height="20" Margin="9,0" Background="{DynamicResource Line}"/>
 <Button x:Name="QuickFind" Style="{StaticResource GlyphButton}" Content="" Tag="M17,10 A7,7 0 1 1 3,10 A7,7 0 1 1 17,10 M15,15 L22,22" ToolTip="Find actions and settings (Ctrl+K)" AutomationProperties.Name="Find actions and settings" Background="Transparent" Foreground="{DynamicResource Text}" Padding="8,6"/>
 <Button x:Name="Diagnostics" Style="{StaticResource GlyphButton}" Content="" Tag="M2,12 H7 L10,3 14,21 17,12 H22" ToolTip="Diagnostics" AutomationProperties.Name="Diagnostics" Background="Transparent" Foreground="{DynamicResource Text}" Padding="9,6" /><Button x:Name="SettingsButton" Style="{StaticResource GlyphButton}" Content="Settings" Tag="M3,7 H7 M12,7 H21 M3,17 H13 M18,17 H21 M7,7 a2.5,2.5 0 1 0 5,0 a2.5,2.5 0 1 0 -5,0 M13,17 a2.5,2.5 0 1 0 5,0 a2.5,2.5 0 1 0 -5,0" ToolTip="Settings" AutomationProperties.Name="{Binding Content,RelativeSource={RelativeSource Self}}" Background="Transparent" Foreground="{DynamicResource Text}" Padding="9,6" /><Button x:Name="QuitButton" Style="{StaticResource GlyphButton}" Content="" Tag="M12,2 V11 M6,5 A9,9 0 1 0 18,5" ToolTip="Quit GoopClip" AutomationProperties.Name="Quit GoopClip" Background="Transparent" Foreground="{DynamicResource Text}" Padding="9,6" />
 </StackPanel>
 <DockPanel VerticalAlignment="Center" Margin="0,0,10,0">
 <Ellipse x:Name="Dot" Width="7" Height="7" Fill="Gray" Margin="6,0,9,0"/>
 <TextBlock x:Name="Status" FontSize="13" Opacity=".84" VerticalAlignment="Center" TextTrimming="CharacterEllipsis" Text="Replay off"/>
 </DockPanel>
</DockPanel>
<Grid><Grid x:Name="Workspace"><Grid.ColumnDefinitions><ColumnDefinition x:Name="LibraryColumn" Width="286"/><ColumnDefinition Width="*"/><ColumnDefinition Width="Auto"/></Grid.ColumnDefinitions>
<Border x:Name="LibraryPane" Background="{DynamicResource Panel}" BorderBrush="{DynamicResource Line}" BorderThickness="1" CornerRadius="15" Padding="11">
<DockPanel>
 <StackPanel DockPanel.Dock="Top">
  <DockPanel Margin="5,3,1,8">
   <Button x:Name="FilterToggle" Style="{StaticResource GlyphButton}" Content="Filters" Tag="M3,7 H7 M12,7 H21 M3,17 H13 M18,17 H21 M7,7 a2.5,2.5 0 1 0 5,0 a2.5,2.5 0 1 0 -5,0 M13,17 a2.5,2.5 0 1 0 5,0 a2.5,2.5 0 1 0 -5,0" ToolTip="Sort, filter by game or tag, and find duplicates" AutomationProperties.Name="Sort, filter by game or tag, and find duplicates" Background="Transparent" Foreground="{DynamicResource Text}" Padding="7,4" DockPanel.Dock="Right" FontSize="12"/>
   <StackPanel Orientation="Horizontal"><TextBlock FontSize="18" FontWeight="SemiBold" VerticalAlignment="Center" Text="Library"/><Border VerticalAlignment="Center" Background="{DynamicResource Surface}" Padding="7,2" CornerRadius="9" Margin="9,1,0,0"><TextBlock x:Name="ClipCount" Text="0" FontSize="11" FontWeight="SemiBold"/></Border></StackPanel>
  </DockPanel>
  <Grid><TextBox x:Name="ClipSearch" AutomationProperties.Name="Search clips" ToolTip="Search clip titles, games and tags" Padding="34,6,8,6" MinHeight="34" FontSize="13" VerticalContentAlignment="Center"/>
   <StackPanel Orientation="Horizontal" VerticalAlignment="Center" Margin="14,0,0,0" Opacity=".68" IsHitTestVisible="False">
    <Path Data="M3,10 A7,7 0 1 1 17,10 A7,7 0 1 1 3,10 M15,15 L21,21" Stroke="{DynamicResource Text}" StrokeThickness="1.6" Stretch="Uniform" Width="14" Height="14" StrokeStartLineCap="Round" StrokeEndLineCap="Round" StrokeLineJoin="Round" VerticalAlignment="Center"/><TextBlock Text="Search clips" FontSize="13" Margin="9,0,0,0"><TextBlock.Style><Style TargetType="TextBlock"><Setter Property="Visibility" Value="Collapsed"/><Style.Triggers><DataTrigger Binding="{Binding Text, ElementName=ClipSearch}" Value=""><Setter Property="Visibility" Value="Visible"/></DataTrigger></Style.Triggers></Style></TextBlock.Style></TextBlock>
   </StackPanel>
   <Grid x:Name="SearchWinter" Visibility="Collapsed" IsHitTestVisible="False" Height="25" VerticalAlignment="Top" Margin="5,-19,5,0" Panel.ZIndex="3">
    <Path x:Name="SearchSnow" Height="6" VerticalAlignment="Bottom" Stretch="Fill" RenderTransformOrigin="0.5,1" Data="M0,5 Q10,0 23,2 T56,3 Q68,0 84,2 T119,3 Q133,0 147,2 T180,3 Q197,1 215,5 L205,6 H146 Q142,9 139,6 H37 Q32,9 29,6 H4 Z"><Path.Fill><LinearGradientBrush StartPoint="0,0" EndPoint="0,1"><GradientStop Color="#FFFFFF" Offset="0"/><GradientStop Color="#D7EDF4" Offset="1"/></LinearGradientBrush></Path.Fill></Path>
    <Canvas x:Name="SearchSnowman" Width="28" Height="25" HorizontalAlignment="Center" Margin="28,0,0,0">
     <Ellipse Canvas.Left="4" Canvas.Top="21" Width="21" Height="4" Fill="#557FA8B9"/>
     <Path Data="M8,17 L3,12 M4,13 L1,14 M21,17 L26,12 M25,13 L27,10" Stroke="#AF8061" StrokeThickness="1.25" StrokeStartLineCap="Round" StrokeEndLineCap="Round"/>
     <Ellipse Canvas.Left="6" Canvas.Top="12" Width="17" Height="13" Fill="#D7E9F0" Stroke="#B6D4E0" StrokeThickness=".55"/>
     <Ellipse Canvas.Left="8" Canvas.Top="4" Width="13" Height="13" Fill="#F7FCFF" Stroke="#D3E6EF" StrokeThickness=".5"/>
     <Path Fill="#D7505B" Data="M8,14 Q14,16 21,13 L21,16 Q17,18 11,17 L10,22 7,21 9,16 Z"/>
     <Rectangle Canvas.Left="10" Canvas.Top="0" Width="10" Height="6" RadiusX="1" RadiusY="1" Fill="#22313B"/>
     <Rectangle Canvas.Left="10" Canvas.Top="4" Width="10" Height="2" Fill="#E26B6D"/>
     <Rectangle Canvas.Left="7" Canvas.Top="5" Width="16" Height="2.5" RadiusX="1" RadiusY="1" Fill="#18242C"/>
     <Ellipse Canvas.Left="11" Canvas.Top="9" Width="1.7" Height="1.7" Fill="#22313B"/><Ellipse Canvas.Left="17" Canvas.Top="9" Width="1.7" Height="1.7" Fill="#22313B"/>
     <Path Fill="#EE9352" Data="M14,11 L20,12 14,13 Z"/>
     <Ellipse Canvas.Left="15" Canvas.Top="18" Width="1.7" Height="1.7" Fill="#344A55"/><Ellipse Canvas.Left="15" Canvas.Top="21" Width="1.7" Height="1.7" Fill="#344A55"/>
    </Canvas>
   </Grid>
  </Grid>
  <UniformGrid Columns="2" Margin="0,4,0,3">
   <Button x:Name="FavoritesFilter" FontSize="12" Padding="3,6" Content="&#9734; Show favorites" ToolTip="Toggle favorite clips"/>
   <Button x:Name="GameFilter" FontSize="12" Padding="5,6" Content="All games" ToolTip="{Binding Content,RelativeSource={RelativeSource Self}}">
    <Button.ContentTemplate><DataTemplate><DockPanel>
     <Path DockPanel.Dock="Right" VerticalAlignment="Center" Margin="7,0,0,0" Stroke="{DynamicResource Text}" StrokeThickness="1.4" Data="M0,1 L4,5 8,1"/>
     <TextBlock Text="{Binding}" TextTrimming="CharacterEllipsis"/>
    </DockPanel></DataTemplate></Button.ContentTemplate>
   </Button>
  </UniformGrid>
  <StackPanel x:Name="FilterOptions" Visibility="Collapsed" Margin="0,0,0,4">
   <ComboBox x:Name="LibrarySort" Style="{StaticResource ModernSelect}" FontSize="13" AutomationProperties.Name="Sort clips"/>
   <ComboBox x:Name="TagFilter" Style="{StaticResource ModernSelect}" FontSize="13" AutomationProperties.Name="Filter by tag"/>
   <Button x:Name="FindDuplicates" Content="Find duplicates" FontSize="12"/>
  </StackPanel>
  <TextBlock x:Name="SortHint" Text="Newest first" Opacity=".7" FontSize="11" Margin="6,3,0,7" TextTrimming="CharacterEllipsis"/>
 </StackPanel>
 <StackPanel DockPanel.Dock="Bottom">
  <Border Height="1" Background="{DynamicResource Line}" Margin="3,7"/>
  <TextBlock x:Name="SelectionCount" Text="Shift: range | Ctrl: add clips" FontSize="11" Opacity=".76" Margin="5,0,0,5"/>
  <Grid><Grid.ColumnDefinitions><ColumnDefinition Width="1.3*"/><ColumnDefinition/></Grid.ColumnDefinitions>
  <Button x:Name="DeleteSelected" Style="{StaticResource GlyphButton}" Content="Delete selected" Tag="M4,6 H20 M9,6 V3 H15 V6 M6,6 L7,21 H17 L18,6 M10,12 L14,16 M14,12 L10,16" ToolTip="Delete selected" AutomationProperties.Name="Delete selected" Background="{DynamicResource Surface}" Foreground="{DynamicResource Text}" Padding="4,6" IsEnabled="False" FontSize="12"/><Button x:Name="DragSelected" Style="{StaticResource GlyphButton}" Content="Drag files" Tag="M4,4 H13 V9 M4,4 V14 H9 M11,11 L22,15 17,17 15,22 Z" ToolTip="Drag selected original MP4 files into another app" AutomationProperties.Name="Drag selected original MP4 files into another app" Background="{DynamicResource Surface}" Foreground="{DynamicResource Text}" Padding="4,6" Grid.Column="1" IsEnabled="False" FontSize="12"/>
  </Grid>
  <Button x:Name="OpenRecycleBin" Style="{StaticResource GlyphButton}" Content="Open Recycle Bin" Tag="M3,6 H21 M9,6 V3 H15 V6 M5,6 L6,21 H18 L19,6 M10,10 V17 M14,10 V17" ToolTip="Restore deleted clips from the Windows Recycle Bin" AutomationProperties.Name="Restore deleted clips from the Windows Recycle Bin" Background="Transparent" Foreground="{DynamicResource Text}" Padding="9,6" FontSize="12"/>
 </StackPanel>
 <Grid>
 <TextBlock x:Name="LibraryEmpty" IsHitTestVisible="False" Text="No clips yet" Opacity=".62" FontSize="13" HorizontalAlignment="Center" VerticalAlignment="Center"/>
<ListBox x:Name="Library" ScrollViewer.CanContentScroll="True" VirtualizingPanel.IsVirtualizing="True"
 VirtualizingPanel.IsVirtualizingWhenGrouping="True" VirtualizingPanel.VirtualizationMode="Recycling"
 VirtualizingPanel.ScrollUnit="Pixel" VirtualizingPanel.CacheLength="0.5,0.5" Background="Transparent" BorderThickness="0" Foreground="{DynamicResource Text}" ScrollViewer.HorizontalScrollBarVisibility="Disabled" HorizontalContentAlignment="Stretch" SelectionMode="Extended">
<ListBox.ContextMenu><ContextMenu><MenuItem Header="Open file location"/><MenuItem Header="Delete"/><MenuItem Header="Rename clip title"/><MenuItem Header="Toggle favorite"/></ContextMenu></ListBox.ContextMenu>
<ListBox.GroupStyle><GroupStyle><GroupStyle.HeaderTemplate><DataTemplate><TextBlock Text="{Binding Name}" Foreground="{DynamicResource Text}" Opacity=".78" FontSize="12" FontWeight="SemiBold" Margin="6,10,0,6"/></DataTemplate></GroupStyle.HeaderTemplate></GroupStyle></ListBox.GroupStyle>
<ListBox.ItemContainerStyle><Style TargetType="ListBoxItem"><Setter Property="Template"><Setter.Value><ControlTemplate TargetType="ListBoxItem"><Border x:Name="Row" CornerRadius="10" Background="Transparent" BorderBrush="Transparent" BorderThickness="1" Padding="7,8" Margin="1,2"><ContentPresenter/></Border><ControlTemplate.Triggers><Trigger Property="IsMouseOver" Value="True"><Setter TargetName="Row" Property="Background" Value="{DynamicResource Hover}"/></Trigger><Trigger Property="IsSelected" Value="True"><Setter TargetName="Row" Property="BorderBrush" Value="{DynamicResource Accent}"/><Setter TargetName="Row" Property="Background" Value="{DynamicResource Wash}"/></Trigger></ControlTemplate.Triggers></ControlTemplate></Setter.Value></Setter></Style></ListBox.ItemContainerStyle>
<ListBox.ItemTemplate><DataTemplate><DockPanel><Border Width="88" Height="52" Background="#101717" CornerRadius="6" Margin="0,0,10,0"><Image Source="{Binding Thumb}" Stretch="UniformToFill"><Image.Clip><RectangleGeometry Rect="0,0,88,52" RadiusX="6" RadiusY="6"/></Image.Clip></Image></Border><StackPanel VerticalAlignment="Center"><TextBlock Text="{Binding Title}" FontSize="13" ToolTip="{Binding Title}" Foreground="{DynamicResource Text}" FontWeight="SemiBold" TextTrimming="CharacterEllipsis"/><TextBlock Text="{Binding Subtitle}" Foreground="{DynamicResource Text}" Opacity=".82" FontSize="11" TextTrimming="CharacterEllipsis"><TextBlock.Style><Style TargetType="TextBlock"><Style.Triggers><DataTrigger Binding="{Binding Subtitle}" Value=""><Setter Property="Visibility" Value="Collapsed"/></DataTrigger></Style.Triggers></Style></TextBlock.Style></TextBlock><TextBlock Text="{Binding Detail}" Foreground="{DynamicResource Text}" Margin="0,3,0,0" Opacity=".7" FontSize="11" TextTrimming="CharacterEllipsis"/></StackPanel></DockPanel></DataTemplate></ListBox.ItemTemplate></ListBox></Grid></DockPanel></Border>
<DockPanel x:Name="EditorPane" Grid.Column="1" Margin="16,0,0,0">
 <DockPanel x:Name="ClipHeading" DockPanel.Dock="Top" Margin="1,1,0,10">
  <StackPanel Orientation="Horizontal" DockPanel.Dock="Right">
   <Button x:Name="FavoriteClip" Content="&#9734; Favorite" Padding="8,5" ToolTip="Add or remove selected clip from favorites" IsEnabled="False" Background="Transparent"/>
   <Button x:Name="RenameClip" Style="{StaticResource GlyphButton}" Content="" Tag="M3,21 L4,16 17,3 Q18,2 19,3 L21,5 Q22,6 21,7 L8,20 Z M15,5 L19,9" ToolTip="Rename selected clip" AutomationProperties.Name="Rename selected clip" Background="Transparent" Foreground="{DynamicResource Text}" Padding="9,6" IsEnabled="False"/><Button x:Name="EditTags" Style="{StaticResource GlyphButton}" Content="" Tag="M3,3 H12 L22,13 13,22 3,12 Z M8,7 a1,1 0 1 1 0,2 a1,1 0 1 1 0,-2" ToolTip="Edit tags" AutomationProperties.Name="Edit tags" Background="Transparent" Foreground="{DynamicResource Text}" Padding="9,6" IsEnabled="False"/><Button x:Name="BookmarkList" Style="{StaticResource GlyphButton}" Content="" Tag="M5,3 H19 V21 L12,16 5,21 Z" ToolTip="Bookmarks" AutomationProperties.Name="Bookmarks" Background="Transparent" Foreground="{DynamicResource Text}" Padding="9,6" IsEnabled="False"/>
  </StackPanel>
  <StackPanel VerticalAlignment="Center">
   <TextBlock x:Name="ClipTitle" FontSize="19" FontWeight="SemiBold" Text="Select a clip" TextTrimming="CharacterEllipsis" ToolTip="Select a clip">
    <TextBlock.Style><Style TargetType="TextBlock"><Style.Triggers><DataTrigger Binding="{Binding IsEnabled,ElementName=RenameClip}" Value="True"><Setter Property="Cursor" Value="Hand"/></DataTrigger></Style.Triggers></Style></TextBlock.Style>
   </TextBlock>
   <TextBlock x:Name="ClipGame" FontSize="12" Opacity=".75" TextTrimming="CharacterEllipsis"><TextBlock.Style><Style TargetType="TextBlock"><Style.Triggers><Trigger Property="Text" Value=""><Setter Property="Visibility" Value="Collapsed"/></Trigger></Style.Triggers></Style></TextBlock.Style></TextBlock>
  </StackPanel>
 </DockPanel>
 <TextBlock x:Name="JobStatus" DockPanel.Dock="Bottom" FontSize="12" Opacity=".84" Margin="4,3,4,0" TextWrapping="Wrap" MaxHeight="36" TextTrimming="CharacterEllipsis" ToolTip="{Binding Text, RelativeSource={RelativeSource Self}}">
  <TextBlock.Style><Style TargetType="TextBlock"><Style.Triggers><Trigger Property="Text" Value=""><Setter Property="Height" Value="0"/><Setter Property="Margin" Value="0"/></Trigger></Style.Triggers></Style></TextBlock.Style>
 </TextBlock>
 <Border x:Name="ControlDeck" DockPanel.Dock="Bottom" Margin="0,9,0,0" CornerRadius="14" BorderBrush="{DynamicResource Line}" BorderThickness="1" Background="{DynamicResource Panel}" Padding="8,4,8,6">
 <StackPanel>

 <Grid x:Name="TransportRow" Margin="1,1,1,3">
  <Grid.RowDefinitions><RowDefinition Height="Auto"/><RowDefinition Height="Auto"/></Grid.RowDefinitions>
  <Grid x:Name="EditorTools" VerticalAlignment="Center">
   <StackPanel Orientation="Horizontal" HorizontalAlignment="Left">
    <TextBlock Text="Zoom" VerticalAlignment="Center" Margin="7,0,5,0" FontSize="12" Opacity=".78"/>
    <Button x:Name="ZoomOut" Padding="6,3" Background="Transparent" Content="&#x2212;" ToolTip="Zoom out"/>
    <Button x:Name="ZoomReset" Padding="8,4" Content="1x" ToolTip="Reset zoom"/>
    <Button x:Name="ZoomIn" Padding="6,3" Background="Transparent" Content="+" ToolTip="Zoom in"/>
   </StackPanel>
   <StackPanel Orientation="Horizontal" HorizontalAlignment="Right" x:Name="PlaybackTools">
    <Button x:Name="AddBookmark" Style="{StaticResource GlyphButton}" Content="" Tag="M12,3 H5 V21 L12,16 19,21 V12 M18,2 V9 M14.5,5.5 H21.5" ToolTip="Add bookmark" AutomationProperties.Name="Add bookmark" Background="Transparent" Foreground="{DynamicResource Text}" Padding="7,5" /><Button x:Name="SetThumbnail" Style="{StaticResource GlyphButton}" Content="" Tag="M3,5 H21 V19 H3 Z M4,17 L10,11 14,15 16,13 21,18 M15,9 a1,1 0 1 1 2,0 a1,1 0 1 1 -2,0" ToolTip="Set thumbnail" AutomationProperties.Name="Set thumbnail" Background="Transparent" Foreground="{DynamicResource Text}" Padding="7,5" />
    <Border Width="1" Height="16" Background="{DynamicResource Line}" Margin="3,0,5,0"/>
    <TextBlock Text="Speed" VerticalAlignment="Center" FontSize="12" Opacity=".78" Margin="0,0,4,0"/>
    <ComboBox x:Name="PlaybackSpeed" FontSize="12" Width="77" VerticalAlignment="Center" Style="{StaticResource ModernSelect}"/>
   </StackPanel>
  </Grid>
  <StackPanel Orientation="Horizontal" HorizontalAlignment="Center"><Button x:Name="PrevFrame" Background="Transparent" ToolTip="Previous frame" AutomationProperties.Name="Previous frame"><Path Data="M0,0 H2 V14 H0 Z M14,0 L4,7 14,14 Z" Fill="{DynamicResource Text}"/></Button><Button x:Name="Play" Width="41" Height="36" Padding="0" Background="{DynamicResource Accent}" ToolTip="Play" AutomationProperties.Name="Play"><Path x:Name="TransportGlyph" Data="M1,0 L15,8 1,16 Z" Fill="{DynamicResource Ink}" IsHitTestVisible="False"/></Button><Button x:Name="NextFrame" Background="Transparent" ToolTip="Next frame" AutomationProperties.Name="Next frame"><Path Data="M12,0 H14 V14 H12 Z M0,0 L10,7 0,14 Z" Fill="{DynamicResource Text}"/></Button></StackPanel>
 </Grid>
 <ScrollViewer x:Name="TimelineScroll" HorizontalScrollBarVisibility="Auto" VerticalScrollBarVisibility="Disabled" HorizontalContentAlignment="Stretch" Margin="4,4"><Grid x:Name="TimelineHost" MinHeight="34"><StackPanel><UniformGrid x:Name="Filmstrip" Rows="1" Height="38" Margin="7,0" Background="{DynamicResource Surface}" Visibility="Visible"/>
<ScrollViewer x:Name="WaveScroll" MinHeight="34" MaxHeight="240" VerticalScrollBarVisibility="Disabled" HorizontalScrollBarVisibility="Disabled" HorizontalContentAlignment="Stretch"><StackPanel x:Name="Waveforms" Margin="7,0,7,0"/></ScrollViewer><Border x:Name="FullWave" Visibility="Collapsed" Height="52" Margin="7,0" Background="{DynamicResource Surface}" CornerRadius="4" ClipToBounds="True"><Viewbox Stretch="Fill"><Canvas Width="1280" Height="52"><Polygon x:Name="FullWaveShape" Fill="{DynamicResource Accent}" Opacity=".82"/></Canvas></Viewbox></Border></StackPanel>
<Canvas x:Name="Timeline" Background="Transparent" ClipToBounds="False" IsEnabled="False">
<Canvas x:Name="BookmarkMarks" IsHitTestVisible="False"/><Border x:Name="Rail" Height="4" Canvas.Top="0" CornerRadius="2" Background="{DynamicResource Surface}" IsHitTestVisible="False"/>
<Border x:Name="Selection" Canvas.Top="0" BorderThickness="1" BorderBrush="{DynamicResource Accent}" Background="{DynamicResource Wash}" IsHitTestVisible="False"/>
<Canvas x:Name="EditLayer" Panel.ZIndex="2"/><Border Panel.ZIndex="3" x:Name="Cursor" Width="10" Canvas.Top="0" Background="Transparent" IsHitTestVisible="False"><Border Width="2" Background="{DynamicResource Text}" HorizontalAlignment="Center"/></Border>
<Border x:Name="InHandle" Width="14" Canvas.Top="0" Background="{DynamicResource Accent}" CornerRadius="3" Cursor="SizeWE" ToolTip="Trim start"><Border Width="2" Height="10" Background="{DynamicResource Ink}" CornerRadius="1"/></Border>
<Border x:Name="OutHandle" Width="14" Canvas.Top="0" Background="{DynamicResource Accent}" CornerRadius="3" Cursor="SizeWE" ToolTip="Trim end"><Border Width="2" Height="10" Background="{DynamicResource Ink}" CornerRadius="1"/></Border>
</Canvas></Grid></ScrollViewer><DockPanel Margin="8,2"><StackPanel x:Name="TrimHistoryTools" DockPanel.Dock="Right" Orientation="Horizontal"><Button x:Name="UndoTrim" IsEnabled="False" Padding="5" Margin="2,0" Width="28" Height="26" ToolTip="Undo last trim adjustment (Ctrl+Z)" AutomationProperties.Name="Undo trim" Content="&#x21B6;"/><Button x:Name="RedoTrim" IsEnabled="False" Padding="5" Margin="2,0" Width="28" Height="26" ToolTip="Redo last trim adjustment (Ctrl+Y)" AutomationProperties.Name="Redo trim" Content="&#x21B7;"/></StackPanel><TextBlock x:Name="Range" FontSize="12" Opacity=".85" TextWrapping="Wrap" VerticalAlignment="Center"/></DockPanel><Border Height="1" Margin="6,5" Background="{DynamicResource Line}" Visibility="{Binding Visibility,ElementName=EditActions}"/>
 <DockPanel>
  <StackPanel x:Name="EditActions" DockPanel.Dock="Right" VerticalAlignment="Top" Orientation="Horizontal">
  <Button x:Name="Trim" Style="{StaticResource GlyphButton}" Content="Save trimmed copy" Tag="M4,4 V20 M8,4 H16 M20,4 V20 M8,20 H16 M9,10 V14 M15,10 V14" ToolTip="Save trimmed copy" AutomationProperties.Name="Save trimmed copy" Background="Transparent" Foreground="{DynamicResource Text}" Padding="8,7" /><Button x:Name="Share" Style="{StaticResource GlyphButton}" Content="Share" Tag="M12,15 V2 M6,8 L12,2 18,8 M3,13 V20 H21 V13" ToolTip="Share" AutomationProperties.Name="Share" Background="{DynamicResource Accent}" Foreground="{DynamicResource Ink}" Padding="16,7" />
  </StackPanel>
  <Expander x:Name="Mixer" Header="Audio mixer" Margin="1,2,0,0" VerticalAlignment="Center" Foreground="{DynamicResource Text}" IsExpanded="False" Visibility="Collapsed"/>
 </DockPanel>
 <ScrollViewer x:Name="MixerBody" VerticalScrollBarVisibility="Auto" HorizontalScrollBarVisibility="Disabled" MaxHeight="148" Margin="5,0">
  <ScrollViewer.Style><Style TargetType="ScrollViewer"><Setter Property="Visibility" Value="Collapsed"/><Style.Triggers><MultiDataTrigger><MultiDataTrigger.Conditions>
  <Condition Binding="{Binding IsExpanded,ElementName=Mixer}" Value="True"/><Condition Binding="{Binding IsVisible,ElementName=Mixer}" Value="True"/>
  </MultiDataTrigger.Conditions><Setter Property="Visibility" Value="Visible"/></MultiDataTrigger></Style.Triggers></Style></ScrollViewer.Style>
  <StackPanel Margin="4,3"><StackPanel x:Name="MixerRows"/><TextBlock x:Name="MixStatus" Text="Preparing live audio..." TextWrapping="Wrap" FontSize="11" Opacity=".76" Margin="0,4"/></StackPanel>
 </ScrollViewer>
 </StackPanel></Border>
<Grid><Border x:Name="EmptyStage" CornerRadius="16" Background="{DynamicResource Panel}" BorderBrush="{DynamicResource Line}" BorderThickness="1" Padding="1" ClipToBounds="True">
 <Grid><Grid.RowDefinitions><RowDefinition Height="2*"/><RowDefinition Height="3*"/></Grid.RowDefinitions>
 <Grid Grid.Row="1" Margin="0,-32,0,0"><Viewbox Stretch="Fill" IsHitTestVisible="False">
<Canvas Width="900" Height="400" ClipToBounds="True">
 <Rectangle Width="900" Height="400"><Rectangle.Fill><LinearGradientBrush StartPoint="0,0" EndPoint="0,1">
  <GradientStop Color="{DynamicResource SkyTop}" Offset="0"/><GradientStop Color="{DynamicResource SkyShade}" Offset=".22"/><GradientStop Color="{DynamicResource SkyHorizon}" Offset=".51"/><GradientStop Color="{DynamicResource SkyGlow}" Offset=".82"/>
 </LinearGradientBrush></Rectangle.Fill></Rectangle>
</Canvas></Viewbox>
 <Grid IsHitTestVisible="False"><Grid.RowDefinitions><RowDefinition Height="79*"/><RowDefinition Height="154*"/><RowDefinition Height="167*"/></Grid.RowDefinitions>
 <Viewbox Grid.Row="1" Stretch="Uniform"><Canvas Width="154" Height="154">
 <Ellipse Canvas.Left="0" Canvas.Top="0" Width="154" Height="154" Fill="{DynamicResource Accent}" Opacity=".08"/>
 <Ellipse Canvas.Left="19" Canvas.Top="19" Width="116" Height="116" Fill="{DynamicResource Accent}" Opacity=".15"/>
 <Ellipse Canvas.Left="36" Canvas.Top="36" Width="82" Height="82" Fill="{DynamicResource Accent}"/>
</Canvas></Viewbox></Grid>
 <Viewbox Stretch="Fill" IsHitTestVisible="False"><Canvas Width="900" Height="400" ClipToBounds="True">
 <Path Fill="#85FFFFFF" Data="M65,131 Q176,120 215,125 L271,132 Z M520,141 L582,135 680,140 Z M310,172 L374,168 459,173 Z M678,117 L730,108 872,118 Z"/>
 <Path Fill="{DynamicResource SceneFar}" Data="M0,114 L87,140 173,94 247,157 300,133 359,174 382,164 450,205 526,170 565,189 645,115 699,142 789,95 900,150 V400 H0 Z"/>
 <Path Fill="{DynamicResource ScenePeak}" Data="M123,121 L173,94 213,128 182,111 188,124 165,108 160,118 162,106 Z M613,145 L645,115 679,132 652,127 657,140 641,125 Z"/>
 <Path Fill="{DynamicResource SceneMiddle}" Data="M0,90 L62,130 95,120 178,168 203,160 295,195 389,216 464,242 526,231 609,194 707,172 799,120 880,103 900,85 V400 H0 Z"/>
 <Path Fill="{DynamicResource SceneRidge}" Data="M0,169 L100,176 200,217 365,244 462,266 504,261 594,238 686,193 742,186 802,160 900,131 V400 H0 Z"/>
 <Path Fill="{DynamicResource SceneLake}" Data="M294,252 L648,252 863,400 H23 Z"/>
 <Path Fill="{DynamicResource SceneRipple}" Data="M380,260 L554,260 485,265 512,268 410,270 468,264 Z M338,283 H549 L420,289 Z M435,302 H578 L510,306 Z M364,318 H486 L440,322 Z"/>
<Ellipse Canvas.Left="339" Canvas.Top="29" Width="3" Height="3" Fill="#B0FFFFFF"/><Ellipse Canvas.Left="674" Canvas.Top="16" Width="1" Height="1" Fill="#B0FFFFFF"/><Ellipse Canvas.Left="848" Canvas.Top="78" Width="1" Height="1" Fill="#B0FFFFFF"/><Ellipse Canvas.Left="382" Canvas.Top="84" Width="1" Height="1" Fill="#B0FFFFFF"/><Ellipse Canvas.Left="527" Canvas.Top="37" Width="1" Height="1" Fill="#B0FFFFFF"/><Ellipse Canvas.Left="96" Canvas.Top="65" Width="3" Height="3" Fill="#B0FFFFFF"/><Ellipse Canvas.Left="79" Canvas.Top="40" Width="1" Height="1" Fill="#B0FFFFFF"/><Ellipse Canvas.Left="572" Canvas.Top="64" Width="1" Height="1" Fill="#B0FFFFFF"/><Ellipse Canvas.Left="854" Canvas.Top="82" Width="1" Height="1" Fill="#B0FFFFFF"/><Ellipse Canvas.Left="236" Canvas.Top="90" Width="1" Height="1" Fill="#B0FFFFFF"/><Ellipse Canvas.Left="598" Canvas.Top="84" Width="3" Height="3" Fill="#B0FFFFFF"/><Ellipse Canvas.Left="58" Canvas.Top="38" Width="1" Height="1" Fill="#B0FFFFFF"/><Ellipse Canvas.Left="578" Canvas.Top="27" Width="2" Height="2" Fill="#B0FFFFFF"/><Ellipse Canvas.Left="437" Canvas.Top="28" Width="1" Height="1" Fill="#B0FFFFFF"/><Ellipse Canvas.Left="592" Canvas.Top="49" Width="1" Height="1" Fill="#B0FFFFFF"/><Ellipse Canvas.Left="113" Canvas.Top="84" Width="1" Height="1" Fill="#B0FFFFFF"/><Ellipse Canvas.Left="389" Canvas.Top="22" Width="1" Height="1" Fill="#B0FFFFFF"/><Ellipse Canvas.Left="585" Canvas.Top="17" Width="1" Height="1" Fill="#B0FFFFFF"/><Ellipse Canvas.Left="516" Canvas.Top="97" Width="3" Height="3" Fill="#B0FFFFFF"/><Ellipse Canvas.Left="803" Canvas.Top="50" Width="3" Height="3" Fill="#B0FFFFFF"/><Ellipse Canvas.Left="607" Canvas.Top="68" Width="2" Height="2" Fill="#B0FFFFFF"/><Ellipse Canvas.Left="314" Canvas.Top="41" Width="1" Height="1" Fill="#B0FFFFFF"/><Ellipse Canvas.Left="723" Canvas.Top="109" Width="1" Height="1" Fill="#B0FFFFFF"/><Ellipse Canvas.Left="91" Canvas.Top="83" Width="2" Height="2" Fill="#B0FFFFFF"/><Ellipse Canvas.Left="545" Canvas.Top="73" Width="2" Height="2" Fill="#B0FFFFFF"/><Ellipse Canvas.Left="754" Canvas.Top="67" Width="2" Height="2" Fill="#B0FFFFFF"/><Ellipse Canvas.Left="631" Canvas.Top="19" Width="1" Height="1" Fill="#B0FFFFFF"/><Ellipse Canvas.Left="532" Canvas.Top="63" Width="1" Height="1" Fill="#B0FFFFFF"/><Ellipse Canvas.Left="783" Canvas.Top="53" Width="1" Height="1" Fill="#B0FFFFFF"/><Ellipse Canvas.Left="508" Canvas.Top="63" Width="1" Height="1" Fill="#B0FFFFFF"/><Ellipse Canvas.Left="692" Canvas.Top="19" Width="2" Height="2" Fill="#B0FFFFFF"/><Ellipse Canvas.Left="356" Canvas.Top="98" Width="2" Height="2" Fill="#B0FFFFFF"/><Ellipse Canvas.Left="616" Canvas.Top="73" Width="3" Height="3" Fill="#B0FFFFFF"/><Ellipse Canvas.Left="78" Canvas.Top="21" Width="2" Height="2" Fill="#B0FFFFFF"/><Ellipse Canvas.Left="493" Canvas.Top="99" Width="1" Height="1" Fill="#B0FFFFFF"/><Ellipse Canvas.Left="70" Canvas.Top="103" Width="2" Height="2" Fill="#B0FFFFFF"/><Ellipse Canvas.Left="670" Canvas.Top="83" Width="3" Height="3" Fill="#B0FFFFFF"/><Ellipse Canvas.Left="299" Canvas.Top="101" Width="3" Height="3" Fill="#B0FFFFFF"/><Ellipse Canvas.Left="692" Canvas.Top="54" Width="1" Height="1" Fill="#B0FFFFFF"/><Ellipse Canvas.Left="480" Canvas.Top="55" Width="1" Height="1" Fill="#B0FFFFFF"/><Ellipse Canvas.Left="633" Canvas.Top="24" Width="3" Height="3" Fill="#B0FFFFFF"/><Ellipse Canvas.Left="68" Canvas.Top="37" Width="2" Height="2" Fill="#B0FFFFFF"/><Path Fill="{DynamicResource SceneTreeFar}" Data="M0,400 L0,199 16,205 32,211 48,216 64,220 80,222 96,224 112,226 128,227 144,230 160,233 176,238 192,243 208,249 224,255 240,261 256,265 272,268 288,269 304,270 320,271 336,272 352,273 368,275 441,303 481,400 Z"/><Path Fill="{DynamicResource SceneTreeFar}" Data="F1 M0,179 L-2,189 0,188 -3,194 -1,192 -3,198 -1,196 -4,202 -1,200 0,208 1,200 4,202 1,196 3,198 1,192 3,194 0,188 2,189 Z
 M6,176 L4,188 6,187 3,194 5,193 2,199 5,197 1,204 4,201 6,210 8,201 11,204 7,197 10,199 7,193 9,194 6,187 8,188 Z
M12,173 L10,187 12,186 8,194 11,193 7,201 10,198 6,206 10,203 12,212 14,203 18,206 14,198 17,201 13,193 16,194 12,186 14,187 Z
 M18,157 L14,180 17,178 12,191 16,188 10,201 15,197 8,209 14,204 18,215 22,204 28,209 21,197 26,201 20,188 24,191 19,178 22,180 Z
 M24,191 L22,200 24,199 22,204 24,203 21,208 23,206 20,211 23,209 24,217 25,209 28,211 25,206 27,208 24,203 26,204 24,199 26,200 Z
 M30,179 L27,194 29,193 26,201 29,199 25,207 28,205 24,213 28,210 30,219 32,210 36,213 32,205 35,207 31,199 34,201 31,193 33,194 Z
 M36,177 L33,194 35,192 31,202 34,200 30,209 34,206 29,215 34,211 36,221 38,211 43,215 38,206 42,209 38,200 41,202 37,192 39,194 Z
 M42,168 L38,190 41,188 36,200 40,197 34,209 39,206 33,217 39,213 42,223 45,213 51,217 45,206 50,209 44,197 48,200 43,188 46,190 Z
 M48,173 L44,193 47,192 42,203 46,200 41,212 46,208 39,219 45,215 48,225 51,215 57,219 50,208 55,212 50,200 54,203 49,192 52,193 Z
 M54,173 L50,194 53,192 48,204 52,201 47,212 52,209 45,220 51,216 54,226 57,216 63,220 56,209 61,212 56,201 60,204 55,192 58,194 Z
 M60,196 L58,207 60,206 57,213 59,211 56,218 59,216 55,222 58,219 60,228 62,219 65,222 61,216 64,218 61,211 63,213 60,206 62,207 Z
 M66,193 L64,206 66,205 63,212 65,211 61,218 64,216 60,223 64,220 66,229 68,220 72,223 68,216 71,218 67,211 69,212 66,205 68,206 Z
 M72,196 L70,208 72,207 69,214 71,213 68,219 71,217 67,224 70,221 72,230 74,221 77,224 73,217 76,219 73,213 75,214 72,207 74,208 Z
 M78,180 L74,200 77,198 73,209 76,207 71,218 76,215 69,225 75,221 78,231 81,221 87,225 80,215 85,218 80,207 83,209 79,198 82,200 Z
 M84,179 L80,200 83,198 78,210 82,207 77,218 82,215 75,226 81,222 84,232 87,222 93,226 86,215 91,218 86,207 90,210 85,198 88,200 Z
 M90,206 L88,215 90,214 88,219 90,218 87,223 89,221 86,226 89,224 90,232 91,224 94,226 91,221 93,223 90,218 92,219 90,214 92,215 Z
 M96,206 L94,215 96,214 94,219 96,218 93,223 95,222 92,227 95,225 96,233 97,225 100,227 97,222 99,223 96,218 98,219 96,214 98,215 Z
 M102,206 L100,215 102,215 100,220 102,219 99,224 101,223 98,228 101,226 102,234 103,226 106,228 103,223 105,224 102,219 104,220 102,215 104,215 Z
 M108,206 L106,215 108,215 106,220 108,219 105,224 107,223 104,228 107,226 108,234 109,226 112,228 109,223 111,224 108,219 110,220 108,215 110,215 Z
 M114,200 L112,213 114,212 111,219 113,217 110,224 113,222 109,229 112,226 114,235 116,226 119,229 115,222 118,224 115,217 117,219 114,212 116,213 Z
 M120,198 L118,211 120,210 116,218 119,216 115,224 118,222 114,229 118,226 120,235 122,226 126,229 122,222 125,224 121,216 124,218 120,210 122,211 Z
 M126,208 L124,217 126,217 124,222 126,221 123,226 125,225 122,230 125,228 126,236 127,228 130,230 127,225 129,226 126,221 128,222 126,217 128,217 Z
 M132,217 L130,223 132,222 130,226 132,225 130,228 132,227 130,231 132,229 132,237 132,229 134,231 132,227 134,228 132,225 134,226 132,222 134,223 Z
 M138,207 L136,218 138,217 135,223 137,222 134,228 137,226 133,232 136,230 138,238 140,230 143,232 139,226 142,228 139,222 141,223 138,217 140,218 Z
 M144,209 L142,219 144,218 141,224 143,223 140,229 143,227 140,233 143,231 144,239 145,231 148,233 145,227 148,229 145,223 147,224 144,218 146,219 Z
 M150,206 L148,218 150,217 147,224 149,223 146,229 149,227 145,234 148,231 150,240 152,231 155,234 151,227 154,229 151,223 153,224 150,217 152,218 Z
 M156,198 L153,214 155,213 152,222 155,220 150,229 154,226 149,235 154,232 156,241 158,232 163,235 158,226 162,229 157,220 160,222 157,213 159,214 Z
 M162,207 L160,220 162,219 159,226 161,225 157,232 160,230 156,237 160,234 162,243 164,234 168,237 164,230 167,232 163,225 165,226 162,219 164,220 Z
 M168,214 L166,225 168,224 165,230 167,229 164,235 167,233 163,239 166,237 168,245 170,237 173,239 169,233 172,235 169,229 171,230 168,224 170,225 Z
 M174,213 L172,225 174,224 171,230 173,229 170,235 173,234 169,240 172,237 174,246 176,237 179,240 175,234 178,235 175,229 177,230 174,224 176,225 Z
 M180,214 L178,226 180,225 177,232 179,231 176,237 179,235 175,242 178,239 180,248 182,239 185,242 181,235 184,237 181,231 183,232 180,225 182,226 Z
 M186,230 L184,236 186,235 184,239 186,238 184,241 186,240 184,244 186,242 186,250 186,242 188,244 186,240 188,241 186,238 188,239 186,235 188,236 Z
 M192,215 L190,228 192,227 188,235 191,233 187,241 190,239 186,246 190,243 192,252 194,243 198,246 194,239 197,241 193,233 196,235 192,227 194,228 Z
 M198,221 L196,233 198,232 195,239 197,238 194,244 197,242 193,249 196,246 198,255 200,246 203,249 199,242 202,244 199,238 201,239 198,232 200,233 Z
 M204,222 L202,235 204,234 201,241 203,239 200,246 203,244 199,251 202,248 204,257 206,248 209,251 205,244 208,246 205,239 207,241 204,234 206,235 Z
 M210,226 L208,238 210,237 207,243 209,242 206,248 209,247 205,253 208,250 210,259 212,250 215,253 211,247 214,248 211,242 213,243 210,237 212,238 Z
 M216,236 L214,244 216,243 214,248 216,247 213,252 215,250 213,255 215,253 216,261 217,253 219,255 217,250 219,252 216,247 218,248 216,243 218,244 Z
 M222,239 L220,247 222,246 220,251 222,250 219,255 221,253 219,258 221,256 222,264 223,256 225,258 223,253 225,255 222,250 224,251 222,246 224,247 Z
 M228,247 L226,252 228,252 226,255 228,254 226,258 228,257 226,260 228,258 228,266 228,258 230,260 228,257 230,258 228,254 230,255 228,252 230,252 Z
 M234,240 L232,249 234,249 232,254 234,253 231,258 233,257 230,262 233,260 234,268 235,260 238,262 235,257 237,258 234,253 236,254 234,249 236,249 Z
 M240,252 L238,257 240,256 238,259 240,259 238,262 240,261 238,264 240,263 240,270 240,263 242,264 240,261 242,262 240,259 242,259 240,256 242,257 Z
 M246,253 L244,258 246,257 244,260 246,260 244,263 246,262 244,265 246,264 246,271 246,264 248,265 246,262 248,263 246,260 248,260 246,257 248,258 Z
 M252,253 L250,259 252,258 250,262 252,261 250,264 252,263 250,267 252,265 252,273 252,265 254,267 252,263 254,264 252,261 254,262 252,258 254,259 Z
 M258,255 L256,260 258,260 256,263 258,262 256,266 258,265 256,268 258,266 258,274 258,266 260,268 258,265 260,266 258,262 260,263 258,260 260,260 Z
 M264,254 L262,260 264,260 262,263 264,263 262,266 264,265 261,269 263,267 264,275 265,267 267,269 264,265 266,266 264,263 266,263 264,260 266,260 Z
 M270,259 L268,263 270,263 268,266 270,265 268,268 270,267 268,270 270,269 270,276 270,269 272,270 270,267 272,268 270,265 272,266 270,263 272,263 Z
 M276,261 L274,265 276,265 274,267 276,267 274,269 276,268 274,271 276,270 276,277 276,270 278,271 276,268 278,269 276,267 278,267 276,265 278,265 Z
 M282,260 L280,265 282,264 280,267 282,267 280,270 282,269 280,272 282,271 282,278 282,271 284,272 282,269 284,270 282,267 284,267 282,264 284,265 Z
 M288,261 L286,265 288,265 286,268 288,267 286,270 288,269 286,272 288,271 288,278 288,271 290,272 288,269 290,270 288,267 290,268 288,265 290,265 Z
 M294,260 L292,265 294,265 292,268 294,267 292,271 294,270 292,273 294,271 294,279 294,271 296,273 294,270 296,271 294,267 296,268 294,265 296,265 Z
 M300,263 L298,267 300,267 298,269 300,269 298,271 300,270 298,273 300,272 300,279 300,272 302,273 300,270 302,271 300,269 302,269 300,267 302,267 Z
 M306,256 L304,263 306,263 304,267 306,266 304,270 306,269 303,273 305,271 306,279 307,271 309,273 306,269 308,270 306,266 308,267 306,263 308,263 Z
 M312,260 L310,266 312,265 310,269 312,268 310,271 312,270 310,274 312,272 312,280 312,272 314,274 312,270 314,271 312,268 314,269 312,265 314,266 Z
 M318,264 L316,268 318,268 316,270 318,270 316,272 318,271 316,274 318,273 318,280 318,273 320,274 318,271 320,272 318,270 320,270 318,268 320,268 Z
 M324,263 L322,267 324,267 322,270 324,269 322,272 324,271 322,274 324,273 324,280 324,273 326,274 324,271 326,272 324,269 326,270 324,267 326,267 Z
 M330,263 L328,267 330,267 328,270 330,269 328,272 330,271 328,274 330,273 330,280 330,273 332,274 330,271 332,272 330,269 332,270 330,267 332,267 Z
 M336,264 L334,268 336,268 334,271 336,270 334,273 336,272 334,275 336,274 336,281 336,274 338,275 336,272 338,273 336,270 338,271 336,268 338,268 Z
 M342,266 L340,270 342,269 340,271 342,271 340,273 342,273 340,275 342,274 342,281 342,274 344,275 342,273 344,273 342,271 344,271 342,269 344,270 Z
 M348,265 L346,269 348,269 346,272 348,271 346,274 348,273 346,276 348,275 348,282 348,275 350,276 348,273 350,274 348,271 350,272 348,269 350,269 Z
 M354,265 L352,269 354,269 352,272 354,271 352,274 354,273 352,276 354,275 354,282 354,275 356,276 354,273 356,274 354,271 356,272 354,269 356,269 Z
 M360,268 L358,272 360,271 358,273 360,273 358,275 360,275 358,277 360,276 360,283 360,276 362,277 360,275 362,275 360,273 362,273 360,271 362,272 Z "/>
<Path Fill="{DynamicResource SceneTreeFar}" Data="M900,400 L900,188 884,193 868,198 852,201 836,204 820,206 804,209 788,212 772,217 756,222 740,228 724,235 708,242 692,248 676,253 660,256 644,259 628,261 612,262 596,264 580,266 564,269 548,273 532,278 459,303 419,400 Z"/><Path Fill="{DynamicResource SceneTreeFar}" Data="F1 M900,153 L897,170 899,168 895,178 898,176 894,185 898,182 893,191 898,187 900,197 902,187 907,191 902,182 906,185 902,176 905,178 901,168 903,170 Z
 M894,172 L892,181 894,180 892,185 894,184 891,189 893,188 890,193 893,191 894,199 895,191 898,193 895,188 897,189 894,184 896,185 894,180 896,181 Z
M888,173 L886,182 888,182 886,187 888,186 885,191 887,190 884,195 887,193 888,201 889,193 892,195 889,190 891,191 888,186 890,187 888,182 890,182 Z
 M882,166 L880,179 882,178 878,186 881,184 877,192 880,190 876,197 880,194 882,203 884,194 888,197 884,190 887,192 883,184 886,186 882,178 884,179 Z
 M876,171 L874,183 876,182 873,189 875,188 872,194 875,192 871,199 874,196 876,205 878,196 881,199 877,192 880,194 877,188 879,189 876,182 878,183 Z
 M870,151 L866,173 869,171 864,183 868,180 862,192 867,189 861,200 867,196 870,206 873,196 879,200 873,189 878,192 872,180 876,183 871,171 874,173 Z
 M864,179 L862,189 864,188 861,194 863,192 861,198 863,196 860,202 863,200 864,208 865,200 868,202 865,196 867,198 865,192 867,194 864,188 866,189 Z
 M858,185 L856,193 858,192 856,196 858,195 855,200 857,199 855,203 857,201 858,209 859,201 861,203 859,199 861,200 858,195 860,196 858,192 860,193 Z
 M852,153 L848,175 851,174 846,186 850,183 844,196 849,192 842,204 848,199 852,210 856,199 862,204 855,192 860,196 854,183 858,186 853,174 856,175 Z
 M846,170 L843,185 845,184 842,193 845,191 841,199 844,197 839,205 844,202 846,211 848,202 853,205 848,197 851,199 847,191 850,193 847,184 849,185 Z
 M840,185 L838,194 840,193 838,198 840,197 837,202 839,201 836,206 839,204 840,212 841,204 844,206 841,201 843,202 840,197 842,198 840,193 842,194 Z
 M834,172 L831,187 833,186 830,195 833,193 829,201 832,199 827,207 832,204 834,213 836,204 841,207 836,199 839,201 835,193 838,195 835,186 837,187 Z
 M828,191 L826,198 828,198 826,202 828,201 826,205 828,204 825,208 827,206 828,214 829,206 831,208 828,204 830,205 828,201 830,202 828,198 830,198 Z
 M822,176 L820,190 822,189 818,197 821,196 817,204 820,201 816,209 820,206 822,215 824,206 828,209 824,201 827,204 823,196 826,197 822,189 824,190 Z
 M816,163 L812,184 815,182 810,194 814,191 809,202 814,199 807,210 813,206 816,216 819,206 825,210 818,199 823,202 818,191 822,194 817,182 820,184 Z
 M810,168 L807,187 809,185 805,196 808,194 803,204 808,201 802,211 807,207 810,217 813,207 818,211 812,201 817,204 812,194 815,196 811,185 813,187 Z
 M804,175 L801,191 803,190 800,199 803,197 798,206 802,203 797,212 802,209 804,218 806,209 811,212 806,203 810,206 805,197 808,199 805,190 807,191 Z
 M798,190 L796,200 798,199 795,205 797,203 795,209 797,207 794,213 797,211 798,219 799,211 802,213 799,207 801,209 799,203 801,205 798,199 800,200 Z
 M792,188 L790,199 792,198 789,205 791,203 788,210 791,208 787,214 790,211 792,220 794,211 797,214 793,208 796,210 793,203 795,205 792,198 794,199 Z
 M786,196 L784,205 786,204 784,209 786,208 783,213 785,211 782,216 785,214 786,222 787,214 790,216 787,211 789,213 786,208 788,209 786,204 788,205 Z
 M780,180 L777,196 779,195 776,204 779,202 774,211 778,208 773,217 778,214 780,223 782,214 787,217 782,208 786,211 781,202 784,204 781,195 783,196 Z
 M774,190 L772,203 774,202 771,209 773,207 770,214 773,212 769,219 772,216 774,225 776,216 779,219 775,212 778,214 775,207 777,209 774,202 776,203 Z
 M768,186 L765,201 767,200 764,209 767,207 763,215 766,213 761,221 766,218 768,227 770,218 775,221 770,213 773,215 769,207 772,209 769,200 771,201 Z
 M762,200 L760,210 762,209 759,215 761,213 759,219 761,217 758,223 761,221 762,229 763,221 766,223 763,217 765,219 763,213 765,215 762,209 764,210 Z
 M756,205 L754,214 756,213 754,218 756,217 753,222 755,220 752,225 755,223 756,231 757,223 760,225 757,220 759,222 756,217 758,218 756,213 758,214 Z
 M750,193 L747,208 749,207 746,215 749,213 745,221 748,219 744,227 748,224 750,233 752,224 756,227 752,219 755,221 751,213 754,215 751,207 753,208 Z
 M744,192 L741,209 743,207 739,217 742,215 738,224 742,221 737,230 742,226 744,236 746,226 751,230 746,221 750,224 746,215 749,217 745,207 747,209 Z
 M738,198 L735,213 737,212 734,220 737,218 733,226 736,224 732,232 736,229 738,238 740,229 744,232 740,224 743,226 739,218 742,220 739,212 741,213 Z
 M732,203 L730,217 732,216 728,224 731,222 727,230 730,228 726,235 730,232 732,241 734,232 738,235 734,228 737,230 733,222 736,224 732,216 734,217 Z
 M726,205 L724,219 726,218 722,226 725,224 721,232 724,230 720,237 724,234 726,243 728,234 732,237 728,230 731,232 727,224 730,226 726,218 728,219 Z
 M720,211 L718,224 720,223 717,230 719,228 716,235 719,233 715,240 718,237 720,246 722,237 725,240 721,233 724,235 721,228 723,230 720,223 722,224 Z
 M714,224 L712,232 714,231 712,235 714,234 711,239 713,238 711,242 713,240 714,248 715,240 717,242 715,238 717,239 714,234 716,235 714,231 716,232 Z
 M708,222 L706,232 708,231 705,237 707,235 705,241 707,239 704,245 707,243 708,251 709,243 712,245 709,239 711,241 709,235 711,237 708,231 710,232 Z
 M702,227 L700,236 702,235 700,240 702,239 699,244 701,242 698,247 701,245 702,253 703,245 706,247 703,242 705,244 702,239 704,240 702,235 704,236 Z
 M696,236 L694,241 696,241 694,244 696,243 694,247 696,246 694,249 696,247 696,255 696,247 698,249 696,246 698,247 696,243 698,244 696,241 698,241 Z
 M690,238 L688,243 690,243 688,246 690,245 688,249 690,248 688,251 690,249 690,257 690,249 692,251 690,248 692,249 690,245 692,246 690,243 692,243 Z
 M684,236 L682,243 684,243 682,247 684,246 682,250 684,249 681,253 683,251 684,259 685,251 687,253 684,249 686,250 684,246 686,247 684,243 686,243 Z
 M678,239 L676,246 678,245 676,249 678,248 676,252 678,251 675,255 677,253 678,261 679,253 681,255 678,251 680,252 678,248 680,249 678,245 680,246 Z
 M672,234 L670,244 672,243 669,249 671,247 669,253 671,251 668,257 671,255 672,263 673,255 676,257 673,251 675,253 673,247 675,249 672,243 674,244 Z
 M666,231 L664,243 666,242 663,248 665,247 662,253 665,252 661,258 664,255 666,264 668,255 671,258 667,252 670,253 667,247 669,248 666,242 668,243 Z
 M660,241 L658,249 660,248 658,252 660,251 657,256 659,255 657,259 659,257 660,265 661,257 663,259 661,255 663,256 660,251 662,252 660,248 662,249 Z
 M654,235 L652,246 654,245 651,251 653,250 650,256 653,254 649,260 652,258 654,266 656,258 659,260 655,254 658,256 655,250 657,251 654,245 656,246 Z
 M648,236 L646,247 648,246 645,252 647,251 644,257 647,255 643,261 646,259 648,267 650,259 653,261 649,255 652,257 649,251 651,252 648,246 650,247 Z
 M642,238 L640,248 642,247 639,253 641,252 638,258 641,256 638,262 641,260 642,268 643,260 646,262 643,256 646,258 643,252 645,253 642,247 644,248 Z
 M636,248 L634,254 636,254 634,257 636,257 634,260 636,259 633,263 635,261 636,269 637,261 639,263 636,259 638,260 636,257 638,257 636,254 638,254 Z
 M630,250 L628,255 630,255 628,258 630,257 628,261 630,260 628,263 630,261 630,269 630,261 632,263 630,260 632,261 630,257 632,258 630,255 632,255 Z
 M624,251 L622,256 624,256 622,259 624,258 622,262 624,261 622,264 624,262 624,270 624,262 626,264 624,261 626,262 624,258 626,259 624,256 626,256 Z
 M618,252 L616,257 618,256 616,259 618,259 616,262 618,261 616,264 618,263 618,270 618,263 620,264 618,261 620,262 618,259 620,259 618,256 620,257 Z
 M612,253 L610,258 612,257 610,260 612,260 610,263 612,262 610,265 612,264 612,271 612,264 614,265 612,262 614,263 612,260 614,260 612,257 614,258 Z
 M606,250 L604,257 606,256 604,260 606,259 604,263 606,262 603,266 605,264 606,272 607,264 609,266 606,262 608,263 606,259 608,260 606,256 608,257 Z
 M600,248 L598,256 600,255 598,259 600,258 597,263 599,262 597,266 599,264 600,272 601,264 603,266 601,262 603,263 600,258 602,259 600,255 602,256 Z
 M594,251 L592,258 594,257 592,261 594,260 592,264 594,263 591,267 593,265 594,273 595,265 597,267 594,263 596,264 594,260 596,261 594,257 596,258 Z
 M588,255 L586,260 588,260 586,263 588,262 586,266 588,265 586,268 588,266 588,274 588,266 590,268 588,265 590,266 588,262 590,263 588,260 590,260 Z
 M582,255 L580,261 582,260 580,264 582,263 580,266 582,265 580,269 582,267 582,275 582,267 584,269 582,265 584,266 582,263 584,264 582,260 584,261 Z
 M576,256 L574,262 576,261 574,265 576,264 574,267 576,266 574,270 576,268 576,276 576,268 578,270 576,266 578,267 576,264 578,265 576,261 578,262 Z
 M570,262 L568,266 570,265 568,267 570,267 568,269 570,269 568,271 570,270 570,277 570,270 572,271 570,269 572,269 570,267 572,267 570,265 572,266 Z
 M564,260 L562,265 564,264 562,267 564,267 562,270 564,269 562,272 564,271 564,278 564,271 566,272 564,269 566,270 564,267 566,267 564,264 566,265 Z
 M558,261 L556,266 558,265 556,268 558,268 556,271 558,270 556,273 558,272 558,279 558,272 560,273 558,270 560,271 558,268 560,268 558,265 560,266 Z
 M552,264 L550,268 552,268 550,271 552,270 550,273 552,272 550,275 552,274 552,281 552,274 554,275 552,272 554,273 552,270 554,271 552,268 554,268 Z
 M546,267 L544,271 546,271 544,273 546,273 544,275 546,274 544,277 546,276 546,283 546,276 548,277 546,274 548,275 546,273 548,273 546,271 548,271 Z
 M540,269 L538,273 540,272 538,274 540,274 538,276 540,276 538,278 540,277 540,284 540,277 542,278 540,276 542,276 540,274 542,274 540,272 542,273 Z "/>
<Path Fill="{DynamicResource SceneTreeMid}" Data="M0,400 L0,258 16,264 32,270 48,275 64,279 80,282 96,284 112,286 128,287 144,290 160,294 176,298 192,304 208,310 224,316 240,321 256,325 272,328 288,329 304,330 320,330 396,355 436,400 Z"/><Path Fill="{DynamicResource SceneTreeMid}" Data="F1 M0,219 L-3,237 -1,236 -5,246 -2,244 -7,254 -2,251 -8,261 -3,257 0,267 3,257 8,261 2,251 7,254 2,244 5,246 1,236 3,237 Z
 M11,175 L3,215 8,212 0,234 7,229 -4,251 5,245 -7,265 4,257 11,271 18,257 29,265 17,245 26,251 15,229 22,234 14,212 19,215 Z
M22,218 L18,241 21,239 16,252 20,249 14,262 19,258 12,270 18,265 22,276 26,265 32,270 25,258 30,262 24,249 28,252 23,239 26,241 Z
 M33,189 L26,227 31,224 22,245 29,240 19,261 28,255 16,274 26,267 33,280 40,267 50,274 38,255 47,261 37,240 44,245 35,224 40,227 Z
 M44,183 L36,225 41,221 32,245 39,240 29,262 38,256 26,277 37,269 44,283 51,269 62,277 50,256 59,262 49,240 56,245 47,221 52,225 Z
 M55,228 L51,251 54,249 49,262 53,259 47,272 52,268 45,280 51,275 55,286 59,275 65,280 58,268 63,272 57,259 61,262 56,249 59,251 Z
 M66,233 L62,255 65,253 60,266 64,263 58,275 63,272 56,283 62,279 66,289 70,279 76,283 69,272 74,275 68,263 72,266 67,253 70,255 Z
 M77,202 L70,239 75,236 67,256 73,252 63,272 72,266 61,285 71,278 77,291 83,278 93,285 82,266 91,272 81,252 87,256 79,236 84,239 Z
 M88,220 L83,249 86,247 80,263 85,260 77,276 84,271 75,286 83,280 88,292 93,280 101,286 92,271 99,276 91,260 96,263 90,247 93,249 Z
 M99,255 L97,269 99,268 95,276 98,274 94,282 97,280 93,287 97,284 99,293 101,284 105,287 101,280 104,282 100,274 103,276 99,268 101,269 Z
 M110,260 L108,272 110,271 107,278 109,277 106,283 109,281 105,288 108,285 110,294 112,285 115,288 111,281 114,283 111,277 113,278 110,271 112,272 Z
 M121,262 L119,274 121,273 118,280 120,279 117,285 120,283 116,290 119,287 121,296 123,287 126,290 122,283 125,285 122,279 124,280 121,273 123,274 Z
 M132,226 L127,255 130,252 124,268 129,265 121,281 128,276 119,291 127,285 132,297 137,285 145,291 136,276 143,281 135,265 140,268 134,252 137,255 Z
 M143,236 L138,261 141,259 136,273 141,270 134,284 140,280 132,293 139,288 143,299 147,288 154,293 146,280 152,284 145,270 150,273 145,259 148,261 Z
 M154,270 L152,281 154,280 151,286 153,285 150,291 153,289 149,295 152,293 154,301 156,293 159,295 155,289 158,291 155,285 157,286 154,280 156,281 Z
 M165,246 L161,269 164,267 159,280 163,277 157,290 162,286 155,298 161,293 165,304 169,293 175,298 168,286 173,290 167,277 171,280 166,267 169,269 Z
 M176,246 L172,270 175,268 169,282 174,279 167,292 173,289 165,301 172,296 176,307 180,296 187,301 179,289 185,292 178,279 183,282 177,268 180,270 Z
 M187,265 L184,283 186,281 182,291 185,289 181,299 185,296 179,305 184,301 187,311 190,301 195,305 189,296 193,299 189,289 192,291 188,281 190,283 Z
 M198,281 L196,293 198,292 195,299 197,298 194,304 197,302 193,309 196,306 198,315 200,306 203,309 199,302 202,304 199,298 201,299 198,292 200,293 Z
 M209,281 L207,295 209,294 205,302 208,300 204,308 207,306 203,313 207,310 209,319 211,310 215,313 211,306 214,308 210,300 213,302 209,294 211,295 Z
 M220,299 L218,307 220,306 218,310 220,309 217,314 219,313 217,317 219,315 220,323 221,315 223,317 221,313 223,314 220,309 222,310 220,306 222,307 Z
 M231,307 L229,313 231,312 229,316 231,315 229,318 231,317 229,321 231,319 231,327 231,319 233,321 231,317 233,318 231,315 233,316 231,312 233,313 Z
 M242,289 L239,304 241,303 238,312 241,310 237,318 240,316 235,324 240,321 242,330 244,321 249,324 244,316 247,318 243,310 246,312 243,303 245,304 Z
 M253,301 L251,312 253,311 250,318 252,316 249,323 252,321 248,327 251,324 253,333 255,324 258,327 254,321 257,323 254,316 256,318 253,311 255,312 Z
 M264,308 L262,317 264,316 262,321 264,320 261,325 263,324 260,329 263,327 264,335 265,327 268,329 265,324 267,325 264,320 266,321 264,316 266,317 Z
 M275,306 L273,317 275,316 272,322 274,321 271,327 274,325 270,331 273,329 275,337 277,329 280,331 276,325 279,327 276,321 278,322 275,316 277,317 Z
 M286,316 L284,323 286,322 284,326 286,325 284,329 286,328 283,332 285,330 286,338 287,330 289,332 286,328 288,329 286,325 288,326 286,322 288,323 Z
 M297,315 L295,323 297,322 295,326 297,325 294,330 296,329 294,333 296,331 297,339 298,331 300,333 298,329 300,330 297,325 299,326 297,322 299,323 Z
 M308,318 L306,324 308,324 306,327 308,327 306,330 308,329 305,333 307,331 308,339 309,331 311,333 308,329 310,330 308,327 310,327 308,324 310,324 Z
 M319,324 L317,328 319,327 317,329 319,329 317,331 319,331 317,333 319,332 319,339 319,332 321,333 319,331 321,331 319,329 321,329 319,327 321,328 Z "/>
<Path Fill="{DynamicResource SceneTreeMid}" Data="M900,400 L900,247 884,253 868,257 852,261 836,264 820,266 804,269 788,273 772,277 756,283 740,290 724,296 708,303 692,309 676,314 660,318 644,320 628,322 612,323 596,325 580,326 504,355 464,400 Z"/><Path Fill="{DynamicResource SceneTreeMid}" Data="F1 M900,202 L896,223 899,221 894,233 898,231 892,242 897,239 891,250 897,246 900,256 903,246 909,250 903,239 908,242 902,231 906,233 901,221 904,223 Z
 M889,204 L885,226 888,224 883,237 887,234 881,246 886,243 879,254 885,250 889,260 893,250 899,254 892,243 897,246 891,234 895,237 890,224 893,226 Z
M878,213 L874,233 877,231 873,242 876,240 871,251 876,248 869,258 875,254 878,264 881,254 887,258 880,248 885,251 880,240 883,242 879,231 882,233 Z
 M867,192 L861,223 865,220 858,237 864,233 856,250 863,245 854,261 862,255 867,267 872,255 880,261 871,245 878,250 870,233 876,237 869,220 873,223 Z
 M856,219 L853,238 855,237 851,248 854,245 849,256 854,253 848,263 853,259 856,269 859,259 864,263 858,253 863,256 858,245 861,248 857,237 859,238 Z
 M845,212 L841,235 844,233 839,246 843,244 836,257 842,253 835,265 841,260 845,271 849,260 855,265 848,253 854,257 847,244 851,246 846,233 849,235 Z
 M834,235 L832,249 834,248 830,256 833,254 829,262 832,260 828,267 832,264 834,273 836,264 840,267 836,260 839,262 835,254 838,256 834,248 836,249 Z
 M823,189 L816,225 821,222 813,241 819,237 810,257 818,251 807,269 817,262 823,275 829,262 839,269 828,251 836,257 827,237 833,241 825,222 830,225 Z
 M812,227 L809,246 811,245 807,256 810,253 805,264 810,261 804,271 809,267 812,277 815,267 820,271 814,261 819,264 814,253 817,256 813,245 815,246 Z
 M801,225 L797,246 800,244 795,256 799,254 793,265 798,262 792,273 798,269 801,279 804,269 810,273 804,262 809,265 803,254 807,256 802,244 805,246 Z
 M790,222 L786,245 789,243 784,256 788,254 781,267 787,263 780,275 786,270 790,281 794,270 800,275 793,263 799,267 792,254 796,256 791,243 794,245 Z
 M779,210 L773,240 777,238 771,254 776,251 768,267 775,263 766,278 774,272 779,284 784,272 792,278 783,263 790,267 782,251 787,254 781,238 785,240 Z
 M768,241 L765,259 767,257 763,268 766,265 762,275 766,273 760,282 765,278 768,288 771,278 776,282 770,273 774,275 770,265 773,268 769,257 771,259 Z
 M757,224 L752,251 755,249 749,264 754,261 747,276 753,272 745,286 752,281 757,292 762,281 769,286 761,272 767,276 760,261 765,264 759,249 762,251 Z
 M746,249 L743,267 745,265 741,276 744,273 740,283 744,281 738,290 743,286 746,296 749,286 754,290 748,281 752,283 748,273 751,276 747,265 749,267 Z
 M735,255 L732,273 734,271 730,281 733,279 729,289 733,286 727,295 732,291 735,301 738,291 743,295 737,286 741,289 737,279 740,281 736,271 738,273 Z
 M724,261 L721,278 723,276 719,286 722,284 718,293 722,290 717,299 722,295 724,305 726,295 731,299 726,290 730,293 726,284 729,286 725,276 727,278 Z
 M713,287 L711,294 713,294 711,298 713,297 711,301 713,300 710,304 712,302 713,310 714,302 716,304 713,300 715,301 713,297 715,298 713,294 715,294 Z
 M702,278 L700,291 702,290 698,298 701,296 697,304 700,302 696,309 700,306 702,315 704,306 708,309 704,302 707,304 703,296 706,298 702,290 704,291 Z
 M691,292 L689,301 691,300 689,305 691,304 688,309 690,308 687,313 690,311 691,319 692,311 695,313 692,308 694,309 691,304 693,305 691,300 693,301 Z
 M680,301 L678,307 680,307 678,310 680,310 678,313 680,312 677,316 679,314 680,322 681,314 683,316 680,312 682,313 680,310 682,310 680,307 682,307 Z
 M669,285 L666,300 668,299 665,307 668,305 664,313 667,311 663,319 667,316 669,325 671,316 675,319 671,311 674,313 670,305 673,307 670,299 672,300 Z
 M658,304 L656,311 658,311 656,315 658,314 656,318 658,317 655,321 657,319 658,327 659,319 661,321 658,317 660,318 658,314 660,315 658,311 660,311 Z
 M647,301 L645,310 647,310 645,315 647,314 644,319 646,318 643,323 646,321 647,329 648,321 651,323 648,318 650,319 647,314 649,315 647,310 649,310 Z
 M636,299 L634,310 636,309 633,315 635,314 632,320 635,318 631,324 634,322 636,330 638,322 641,324 637,318 640,320 637,314 639,315 636,309 638,310 Z
 M625,306 L623,314 625,313 623,318 625,317 622,322 624,320 622,325 624,323 625,331 626,323 628,325 626,320 628,322 625,317 627,318 625,313 627,314 Z
 M614,312 L612,318 614,317 612,321 614,320 612,323 614,322 612,326 614,324 614,332 614,324 616,326 614,322 616,323 614,320 616,321 614,317 616,318 Z
 M603,312 L601,318 603,318 601,321 603,321 601,324 603,323 600,327 602,325 603,333 604,325 606,327 603,323 605,324 603,321 605,321 603,318 605,318 Z
 M592,315 L590,320 592,320 590,323 592,322 590,326 592,325 590,328 592,326 592,334 592,326 594,328 592,325 594,326 592,322 594,323 592,320 594,320 Z
 M581,317 L579,322 581,321 579,324 581,324 579,327 581,326 579,329 581,328 581,335 581,328 583,329 581,326 583,327 581,324 583,324 581,321 583,322 Z "/>
<Path Fill="{DynamicResource SceneTreeNear}" Data="M0,400 L0,323 16,330 32,336 48,342 64,346 80,350 96,352 112,354 128,356 144,359 160,363 176,368 192,374 208,380 224,386 240,391 256,395 329,413 369,400 Z"/><Path Fill="{DynamicResource SceneTreeNear}" Data="F1 M0,126 L-18,216 -7,208 -26,258 -10,247 -34,296 -14,282 -40,326 -16,310 0,332 16,310 40,326 14,282 34,296 10,247 26,258 7,208 18,216 Z
 M16,233 L7,278 13,274 3,299 11,293 -1,318 9,311 -4,333 8,325 16,339 24,325 36,333 23,311 33,318 21,293 29,299 19,274 25,278 Z
M32,278 L27,305 30,303 24,318 29,315 22,329 28,325 20,339 27,334 32,345 37,334 44,339 36,325 42,329 35,315 40,318 34,303 37,305 Z
 M48,285 L43,312 46,309 41,324 46,321 38,336 44,331 36,345 43,340 48,351 53,340 60,345 52,331 58,336 50,321 55,324 50,309 53,312 Z
 M64,247 L55,292 61,289 51,314 59,308 47,333 57,326 44,349 56,340 64,355 72,340 84,349 71,326 81,333 69,308 77,314 67,289 73,292 Z
 M80,281 L74,313 78,310 71,328 77,324 68,342 75,337 66,353 75,347 80,359 85,347 94,353 85,337 92,342 83,324 89,328 82,310 86,313 Z
 M96,284 L90,315 94,313 87,330 93,327 84,344 91,339 82,355 91,349 96,361 101,349 110,355 101,339 108,344 99,327 105,330 98,313 102,315 Z
 M112,278 L105,313 110,310 102,330 108,325 99,345 107,339 97,357 106,350 112,363 118,350 127,357 117,339 125,345 116,325 122,330 114,310 119,313 Z
 M128,277 L121,313 126,310 118,331 124,326 115,346 123,341 112,359 122,352 128,365 134,352 144,359 133,341 141,346 132,326 138,331 130,310 135,313 Z
 M144,315 L140,336 143,334 138,346 142,343 137,354 142,351 135,362 141,358 144,368 147,358 153,362 146,351 151,354 146,343 150,346 145,334 148,336 Z
 M160,316 L156,338 159,336 154,349 158,346 152,358 157,355 150,366 156,362 160,372 164,362 170,366 163,355 168,358 162,346 166,349 161,336 164,338 Z
 M176,332 L173,349 175,348 171,357 174,355 170,365 174,362 169,371 174,367 176,377 178,367 183,371 178,362 182,365 178,355 181,357 177,348 179,349 Z
 M192,343 L189,358 191,357 188,365 191,363 187,371 190,369 186,377 190,374 192,383 194,374 198,377 194,369 197,371 193,363 196,365 193,357 195,358 Z
 M208,350 L206,364 208,363 204,371 207,370 203,378 206,375 202,383 206,380 208,389 210,380 214,383 210,375 213,378 209,370 212,371 208,363 210,364 Z
 M224,367 L222,376 224,376 222,381 224,380 221,385 223,384 220,389 223,387 224,395 225,387 228,389 225,384 227,385 224,380 226,381 224,376 226,376 Z
 M240,376 L238,384 240,383 238,387 240,386 237,391 239,390 237,394 239,392 240,400 241,392 243,394 241,390 243,391 240,386 242,387 240,383 242,384 Z "/>
<Path Fill="{DynamicResource SceneTreeNear}" Data="M900,400 L900,312 884,318 868,324 852,328 836,332 820,335 804,339 788,343 772,348 756,354 740,361 724,368 708,375 692,382 676,387 660,390 644,392 571,413 531,400 Z"/><Path Fill="{DynamicResource SceneTreeNear}" Data="F1 M900,115 L882,205 893,197 874,247 890,236 866,285 886,271 860,315 884,299 900,321 916,299 940,315 914,271 934,285 910,236 926,247 907,197 918,205 Z
 M884,177 L872,241 879,236 865,272 877,264 860,299 874,289 856,321 873,309 884,327 895,309 912,321 894,289 908,299 891,264 903,272 889,236 896,241 Z
M868,218 L859,267 865,263 854,289 863,284 850,310 861,303 847,327 860,318 868,333 876,318 889,327 875,303 886,310 873,284 882,289 871,263 877,267 Z
 M852,211 L842,265 848,260 837,290 846,283 832,313 844,304 828,331 842,321 852,337 862,321 876,331 860,304 872,313 858,283 867,290 856,260 862,265 Z
 M836,217 L826,270 832,265 821,294 830,288 816,317 828,309 813,335 827,325 836,341 845,325 859,335 844,309 856,317 842,288 851,294 840,265 846,270 Z
 M820,287 L816,309 819,308 814,320 818,317 812,330 817,326 810,338 816,333 820,344 824,333 830,338 823,326 828,330 822,317 826,320 821,308 824,309 Z
 M804,271 L798,302 802,300 795,317 801,314 792,331 799,326 790,342 799,336 804,348 809,336 818,342 809,326 816,331 807,314 813,317 806,300 810,302 Z
 M788,254 L780,295 785,292 776,314 783,309 773,332 782,325 770,346 781,338 788,352 795,338 806,346 794,325 803,332 793,309 800,314 791,292 796,295 Z
 M772,274 L766,308 770,305 762,324 768,320 759,339 767,334 757,351 766,344 772,357 778,344 787,351 777,334 785,339 776,320 782,324 774,305 778,308 Z
 M756,328 L754,341 756,340 753,347 755,345 752,352 755,350 751,357 754,354 756,363 758,354 761,357 757,350 760,352 757,345 759,347 756,340 758,341 Z
 M740,338 L738,349 740,348 737,355 739,353 736,360 739,358 735,364 738,361 740,370 742,361 745,364 741,358 744,360 741,353 743,355 740,348 742,349 Z
 M724,334 L721,350 723,349 720,358 723,356 718,365 722,362 717,371 722,368 724,377 726,368 731,371 726,362 730,365 725,356 728,358 725,349 727,350 Z
 M708,359 L706,367 708,366 706,371 708,370 705,375 707,373 705,378 707,376 708,384 709,376 711,378 709,373 711,375 708,370 710,371 708,366 710,367 Z
 M692,364 L690,373 692,372 690,377 692,376 689,381 691,380 688,385 691,383 692,391 693,383 696,385 693,380 695,381 692,376 694,377 692,372 694,373 Z
 M676,376 L674,382 676,381 674,385 676,384 674,387 676,386 674,390 676,388 676,396 676,388 678,390 676,386 678,387 676,384 678,385 676,381 678,382 Z
 M660,373 L658,382 660,381 658,386 660,385 657,390 659,388 656,393 659,391 660,399 661,391 664,393 661,388 663,390 660,385 662,386 660,381 662,382 Z "/>
<Path Fill="{DynamicResource SceneTreeNear}" Data="M0,337 Q124,315 235,361 T480,389 Q610,362 695,364 T900,302 V400 H0 Z"/>
</Canvas></Viewbox></Grid>
 <Grid x:Name="SlimeStage" Grid.RowSpan="2" Visibility="Collapsed" IsHitTestVisible="False" ClipToBounds="True">
  <Grid.Background><RadialGradientBrush RadiusX=".7" RadiusY=".75"><GradientStop Color="#112216" Offset="0"/><GradientStop Color="#223814" Offset=".63"/><GradientStop Color="#63931A" Offset="1"/></RadialGradientBrush></Grid.Background>
  <Viewbox Stretch="Fill"><Canvas Width="600" Height="300">
   <Rectangle Width="600" Height="78" Fill="{StaticResource Slime}"/>
   <Path Fill="#6DC013" Data="M0,230 Q25,207 41,242 C69,278 101,224 135,265 Q166,293 245,281 Q284,267 324,280 C374,298 415,242 469,256 C538,276 563,200 600,223 V300 H0Z"/>
   <Path Fill="#BEF32F" Data="M0,258 Q70,284 118,269 Q185,300 306,284 Q450,304 529,261 Q578,236 600,247 V300 H0Z"/>
   <Path Fill="#75A7DB24" Stroke="#A3DAFF68" StrokeThickness="2" Data="M26,194 A22,22 0 1 0 70,194 A22,22 0 1 0 26,194 M74,154 A8,8 0 1 0 90,154 A8,8 0 1 0 74,154 M510,230 A13,13 0 1 0 536,230 A13,13 0 1 0 510,230 M542,155 A17,17 0 1 0 576,155 A17,17 0 1 0 542,155"/>
   <Path Stroke="#ECFFAB" StrokeThickness="4" StrokeStartLineCap="Round" StrokeEndLineCap="Round" Data="M33,190 Q34,182 44,179 M79,152 L81,150 M515,228 Q516,223 521,223 M548,153 Q550,147 556,145 M16,231 Q25,225 34,238 M542,250 Q570,229 586,232"/>
  </Canvas></Viewbox>
 </Grid>
 <StackPanel x:Name="WelcomeMessage" VerticalAlignment="Center" Margin="15,4">
  <TextBlock x:Name="EmptyHeading" HorizontalAlignment="Center" FontSize="26" FontWeight="SemiBold" Text="Ready for your first highlight?" TextWrapping="Wrap" TextAlignment="Center"/>
  <TextBlock x:Name="EmptyHint" Text="Start replay, then use your shortcut to save a moment." FontSize="14" TextAlignment="Center" TextWrapping="Wrap" Margin="0,9,0,15" Opacity=".82"/>
  <Button x:Name="EmptyAction" HorizontalAlignment="Center" Style="{StaticResource GlyphButton}" Tag="M4,7 A8,8 0 1 1 3,15 M4,2 V7 H9 M10,8 L16,12 10,16 Z" Content="Start replay" Background="{DynamicResource Accent}" Foreground="{DynamicResource Ink}" Padding="18,9"/>
 </StackPanel>
 </Grid></Border>
<Border x:Name="VideoShell" Background="#070B0C" CornerRadius="13" Padding="3" BorderBrush="{DynamicResource Line}" BorderThickness="1"><Grid><MediaElement x:Name="Player" LoadedBehavior="Manual" UnloadedBehavior="Stop" Stretch="Uniform"/><Image x:Name="FramePreview" Stretch="Uniform" Visibility="Collapsed" IsHitTestVisible="False"/><Border x:Name="BlackPreview" Background="Black" IsHitTestVisible="False" Visibility="Collapsed"/><Grid x:Name="AudioPlayers" Width="1" Height="1" HorizontalAlignment="Left" VerticalAlignment="Top" Opacity="0" IsHitTestVisible="False"/><Button x:Name="FullScreen" HorizontalAlignment="Right" VerticalAlignment="Bottom" Margin="0,0,10,10" Width="38" Height="34" Padding="7" Background="#E0202925" Foreground="White" ToolTip="Fullscreen (F or F11)"><Path x:Name="FullScreenGlyph" Data="M 1,7 L 1,1 7,1 M 13,1 L 19,1 19,7 M 19,13 L 19,19 13,19 M 7,19 L 1,19 1,13" Stroke="White" StrokeThickness="2" StrokeStartLineCap="Square" StrokeEndLineCap="Square" Width="20" Height="20" Stretch="Uniform" IsHitTestVisible="False"/></Button></Grid></Border></Grid></DockPanel>
<Border x:Name="Drawer" Grid.Column="2" Visibility="Collapsed" Width="242" Padding="12" Margin="12,0,0,0" BorderBrush="{DynamicResource Line}" BorderThickness="1" CornerRadius="14" Background="{DynamicResource Panel}"><ScrollViewer VerticalScrollBarVisibility="Auto"><StackPanel><DockPanel><Button x:Name="CloseShare" Content="Close" DockPanel.Dock="Right"/><Path Width="17" Height="22" Margin="3,0,4,0" Stretch="Uniform" Fill="{DynamicResource Accent}" Data="M10,0 C9,5 1,11 1,16 A9,9 0 0 0 19,16 C19,11 11,5 10,0 Z M5,15 A1.4,1.8 0 1 0 7.8,15 A1.4,1.8 0 1 0 5,15 M12,15 A1.4,1.8 0 1 0 14.8,15 A1.4,1.8 0 1 0 12,15"/>
<TextBlock Text="Share" FontWeight="SemiBold" Margin="3,0" FontSize="20" VerticalAlignment="Center"/></DockPanel><TextBlock Text="Quick presets" FontWeight="SemiBold" Margin="3,12,0,3"/>
<UniformGrid Columns="2"><Button x:Name="DiscordPreset" Padding="4,6" Content="Discord"/><Button x:Name="YoutubePreset" Padding="4,6" Content="YouTube"/></UniformGrid><Button x:Name="OriginalPreset" Content="Original quality"/><TextBlock Text="Target size (MB)" FontWeight="SemiBold" Margin="3,12,0,3"/>
<UniformGrid x:Name="SizeChoices" Columns="3"/>
<TextBox x:Name="Limit" AutomationProperties.Name="Custom target size in MB" ToolTip="Enter 1 to 1000 MB"/><Border Background="{DynamicResource Surface}" CornerRadius="8" Padding="9" Margin="3,7,3,0"><TextBlock x:Name="PresetHint" TextWrapping="Wrap" FontSize="12"/></Border>
<Expander Header="More options" Foreground="{DynamicResource Text}" Margin="2,12"><StackPanel><TextBlock Text="Output height"/><ComboBox x:Name="ExportHeight" Style="{StaticResource ModernSelect}"/><TextBlock Text="Frames per second"/><ComboBox x:Name="ExportFps" Style="{StaticResource ModernSelect}"/><TextBlock Text="Video codec (HEVC / AV1 experimental)" TextWrapping="Wrap"/><ComboBox x:Name="ExportCodec" Style="{StaticResource ModernSelect}"/></StackPanel></Expander><Button x:Name="Export" Content="Export video" Background="{DynamicResource Accent}" Foreground="{DynamicResource Ink}"/><Button x:Name="CopyExport" Content="Export and copy file" ToolTip="Copy the finished video file for pasting with Ctrl+V"/>
<TextBlock x:Name="ExportStatus" Text="Ready to export" TextWrapping="Wrap" FontSize="12" Margin="3,8,3,4"/><ProgressBar x:Name="ExportProgress" BorderThickness="0" Height="5" Margin="3,0,3,6" Maximum="100" Foreground="{DynamicResource Accent}" Background="{DynamicResource Surface}"/><Border x:Name="Drag" Visibility="Collapsed" Background="{DynamicResource Surface}" CornerRadius="8" Padding="8" Margin="3,12,3,3" Cursor="Hand" ToolTip="Drag this exported video into Discord"><StackPanel><Image x:Name="ExportPreview" Height="110" Stretch="Uniform"/><TextBlock x:Name="DragLabel" Text="Drag video to Discord" TextWrapping="Wrap" HorizontalAlignment="Center" Margin="0,5,0,0"/></StackPanel></Border></StackPanel></ScrollViewer></Border>
<Canvas x:Name="HolidayFall" Grid.Column="0" Margin="6" ClipToBounds="True" IsHitTestVisible="False" Visibility="Collapsed" Panel.ZIndex="1"/>
<Grid Grid.Column="0" VerticalAlignment="Top" Height="12" Margin="7,-8,7,0" Panel.ZIndex="2" IsHitTestVisible="False" Visibility="{Binding Visibility, ElementName=LibraryPane}">
<Path x:Name="LibrarySnow" Stretch="Fill" Visibility="Collapsed" RenderTransformOrigin="0.5,0.75" Data="M0,9 Q6,3 19,5 C35,6 39,-2 58,2 S83,7 98,5 Q110,3 127,6 C149,9 160,0 177,3 S196,4 215,9 Q210,10 198,10 C193,10 195,14 189,12 Q185,10 176,10 H57 Q49,10 46,12 Q42,14 38,10 H9 Z">
<Path.Fill><LinearGradientBrush StartPoint="0,0" EndPoint="0,1"><GradientStop Offset="0" Color="#FFFFFF"/><GradientStop Offset="0.67" Color="#EFFBFF"/><GradientStop Offset="1" Color="#AACFDB"/></LinearGradientBrush></Path.Fill>
</Path></Grid>
<Grid Grid.Column="2" VerticalAlignment="Top" Height="12" Margin="19,-8,7,0" Panel.ZIndex="2" IsHitTestVisible="False" Visibility="{Binding Visibility, ElementName=Drawer}">
<Path x:Name="DrawerSnow" Stretch="Fill" Visibility="Collapsed" RenderTransformOrigin="0.5,0.75" Data="M0,9 Q14,0 29,3 T62,5 Q75,2 94,6 C114,9 137,-1 151,2 S183,2 207,9 L198,10 H154 Q149,14 144,10 H24 Q21,13 17,10 Z">
<Path.Fill><LinearGradientBrush StartPoint="0,0" EndPoint="0,1"><GradientStop Offset="0" Color="#FFFFFF"/><GradientStop Offset="0.67" Color="#EFFBFF"/><GradientStop Offset="1" Color="#AACFDB"/></LinearGradientBrush></Path.Fill>
</Path></Grid></Grid>
<Border x:Name="SettingsPane" Visibility="Collapsed" Padding="0,4"><Grid><Grid.ColumnDefinitions><ColumnDefinition Width="193"/><ColumnDefinition Width="*"/></Grid.ColumnDefinitions>
<Border Background="{DynamicResource Panel}" CornerRadius="14" BorderBrush="{DynamicResource Line}" BorderThickness="1" Padding="10"><DockPanel><TextBlock DockPanel.Dock="Top" Text="Settings" FontSize="19" FontWeight="SemiBold" Margin="11,8,0,17"/><ScrollViewer VerticalScrollBarVisibility="Auto"><StackPanel x:Name="SettingsNav"/></ScrollViewer></DockPanel></Border>
<DockPanel Grid.Column="1" Margin="16,0,0,0"><DockPanel x:Name="SettingsHeader" DockPanel.Dock="Top" Margin="4,0,0,8"><DockPanel x:Name="SettingsLock" DockPanel.Dock="Top" Visibility="Collapsed" Margin="4,4,4,8">
<Button x:Name="LaterCapture" DockPanel.Dock="Right" Content="Apply later"/>
<Button x:Name="ApplyCapture" DockPanel.Dock="Right" Content="Apply now"/>
<TextBlock x:Name="CaptureNotice" VerticalAlignment="Center" TextWrapping="Wrap" Margin="4"/>
</DockPanel></DockPanel>
<ScrollViewer x:Name="SettingsScroll" VerticalScrollBarVisibility="Auto"><StackPanel x:Name="Fields" MaxWidth="920"/></ScrollViewer></DockPanel>
<Grid Grid.Column="0" VerticalAlignment="Top" Height="12" Margin="7,-8,7,0" Panel.ZIndex="2" IsHitTestVisible="False" >
<Path x:Name="NavSnow" Stretch="Fill" Visibility="Collapsed" RenderTransformOrigin="0.5,0.75" Data="M0,9 Q12,2 30,5 T70,4 C89,-2 99,1 116,4 S154,2 174,9 L164,10 H97 Q93,15 88,10 H6 Z">
<Path.Fill><LinearGradientBrush StartPoint="0,0" EndPoint="0,1"><GradientStop Offset="0" Color="#FFFFFF"/><GradientStop Offset="0.67" Color="#EFFBFF"/><GradientStop Offset="1" Color="#AACFDB"/></LinearGradientBrush></Path.Fill>
</Path></Grid>
</Grid></Border></Grid></DockPanel>
<Grid x:Name="ReviewPane" Visibility="Collapsed" Background="#78000000" TextElement.Foreground="{DynamicResource Text}" KeyboardNavigation.TabNavigation="Cycle">
 <Border x:Name="ReviewCard" Margin="48,32" Padding="22,18" MaxWidth="900" VerticalAlignment="Center" CornerRadius="18" Background="{DynamicResource Panel}" BorderBrush="{DynamicResource Line}" BorderThickness="1">
  <DockPanel>
   <StackPanel DockPanel.Dock="Top" Margin="0,0,0,12">
    <TextBlock Text="New clips" HorizontalAlignment="Center" FontSize="26" FontWeight="Bold"/>
    <TextBlock x:Name="ReviewGame" TextAlignment="Center" FontSize="14" Opacity=".82" TextTrimming="CharacterEllipsis" Margin="0,4,0,0"/>
   </StackPanel>
   <Button x:Name="ReviewContinue" DockPanel.Dock="Bottom" HorizontalAlignment="Center" Margin="0,14,0,0" Content="Continue" Padding="32,10" Background="{DynamicResource Accent}" Foreground="{DynamicResource Ink}"/>
   <ScrollViewer x:Name="ReviewScroll" VerticalScrollBarVisibility="Auto" HorizontalScrollBarVisibility="Disabled">
    <ItemsControl x:Name="ReviewRows">
     <ItemsControl.ItemsPanel><ItemsPanelTemplate>
      <UniformGrid><UniformGrid.Style><Style TargetType="UniformGrid">
       <Setter Property="Columns" Value="2"/>
       <Style.Triggers><DataTrigger Binding="{Binding Items.Count,RelativeSource={RelativeSource AncestorType=ItemsControl}}" Value="1"><Setter Property="Columns" Value="1"/></DataTrigger></Style.Triggers>
      </Style></UniformGrid.Style></UniformGrid>
     </ItemsPanelTemplate></ItemsControl.ItemsPanel>
     <ItemsControl.ItemTemplate><DataTemplate>
      <Button HorizontalContentAlignment="Stretch" Background="{DynamicResource Surface}" Margin="6" Padding="7" ToolTip="{Binding Name}">
       <StackPanel>
        <Viewbox Stretch="Uniform">
         <Grid Width="400" Height="225">
          <Grid.Clip><RectangleGeometry Rect="0,0,400,225" RadiusX="6" RadiusY="6"/></Grid.Clip>
          <Rectangle Fill="#101317"/>
          <Image Source="{Binding Thumb}" Stretch="UniformToFill"/>
          <Border Background="#B0000000" CornerRadius="18" Width="36" Height="36">
           <Path Fill="White" Data="M0,0 L13,8 0,16 Z" Margin="3,0,0,0" VerticalAlignment="Center" HorizontalAlignment="Center"/>
          </Border>
         </Grid>
        </Viewbox>
        <DockPanel Margin="5,8,5,3">
         <TextBlock DockPanel.Dock="Right" Text="{Binding Detail}" Margin="10,0,0,0" Opacity=".82" FontWeight="Normal"/>
         <TextBlock Text="{Binding Title}" TextTrimming="CharacterEllipsis"/>
        </DockPanel>
       </StackPanel>
      </Button>
     </DataTemplate></ItemsControl.ItemTemplate>
    </ItemsControl>
   </ScrollViewer>
  </DockPanel>
 </Border>
</Grid></Grid></Window>
'@
# The WPF window belongs to PowerShell, so give its process a GoopClip identity
# before creating any native windows and set both HWND icon sizes.
Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
public static class GoopTaskbar {
 [DllImport("dwmapi.dll")] static extern int DwmSetWindowAttribute(IntPtr hwnd,int attribute,ref int value,int size);
 public static void ThemeCaption(IntPtr hwnd,int background,int foreground,int dark){
  // Keep native resizing, system buttons and Snap Layouts. Older DWM versions
  // may support only immersive dark mode (20 or the legacy attribute 19).
  if(DwmSetWindowAttribute(hwnd,20,ref dark,4)<0)
   DwmSetWindowAttribute(hwnd,19,ref dark,4);
  DwmSetWindowAttribute(hwnd,35,ref background,4);
  DwmSetWindowAttribute(hwnd,36,ref foreground,4);
 }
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
$markupReader=[Xml.XmlNodeReader]::new($xml)
try{$w=[Windows.Markup.XamlReader]::Load($markupReader)}finally{$markupReader.Dispose();$markupReader=$null;$xml=$null}
if($devPreview){$w.Title='GoopClip DEV - '+(Get-Content -LiteralPath (Join-Path $root 'GOOPCLIP-DEV.txt') -Raw).Trim()}
$iconFile=Join-Path $root 'GoopClip.ico'
if(!(Test-Path -LiteralPath $iconFile)){$iconFile=Join-Path $root 'packaging\GoopClip.ico'}
if(Test-Path -LiteralPath $iconFile){try{$w.Icon=[Windows.Media.Imaging.BitmapFrame]::Create([uri]$iconFile)}catch{};$w.Add_SourceInitialized({try{[GoopTaskbar]::SetIcons(([Windows.Interop.WindowInteropHelper]::new($w)).Handle,$iconFile)}catch{}})}
foreach($n in 'WelcomeMessage SlimeFrame SlimeStage QuickFind SizeChoices CopyExport ControlDeck VideoShell EmptyStage EmptyHint EmptyHeading EmptyAction FilterToggle FilterOptions LibraryEmpty ClipCount MixerBody TransportRow FullWave FullWaveShape SettingsNav SettingsHeader SettingsScroll SettingsLock LaterCapture ApplyCapture CaptureNotice TransportGlyph RootLayout TopBar LibraryPane EditorPane ClipHeading TimelineHost TimelineScroll Filmstrip BookmarkMarks EditorTools ZoomOut ZoomReset ZoomIn TrimHistoryTools UndoTrim RedoTrim AddBookmark BookmarkList SetThumbnail WaveScroll FullScreen FullScreenGlyph EditActions Toggle ManualRecord Status Dot Workspace SettingsPane SettingsButton OpenRecycleBin Diagnostics QuitButton Drawer CloseShare Share ClipTitle ClipGame FavoriteClip RenameClip GameFilter FindDuplicates LibrarySort TagFilter SortHint EditTags Library ClipSearch FavoritesFilter DeleteSelected DragSelected SelectionCount Timeline Rail Selection Cursor InHandle OutHandle Play PrevFrame NextFrame PlaybackSpeed Trim Range Waveforms Mixer MixerRows MixStatus DiscordPreset YoutubePreset OriginalPreset PresetHint Limit ExportHeight ExportFps ExportCodec Export ExportStatus ExportProgress Drag ExportPreview DragLabel JobStatus Player FramePreview AudioPlayers Fields'.Split()){Set-Variable -Name $n -Value $w.FindName($n)}
# Shared app-themed modal windows. OS file/folder pickers retain their native appearance.
function ConvertTo-CaptionColor([Windows.Media.Color]$color){
 return ([int]$color.R + 256 * $color.G + 65536 * $color.B)
}
function Set-GoopCaption($window){
 if([Windows.SystemParameters]::HighContrast){return}
 $hwnd=([Windows.Interop.WindowInteropHelper]::new($window)).Handle
 if($hwnd -eq [IntPtr]::Zero -or !$window.Background -or !$window.Foreground){return}
 $baseColor=$window.Background.Color
 $dark=[int]((299*$baseColor.R + 587*$baseColor.G + 114*$baseColor.B) -lt 128000)
 try{[GoopTaskbar]::ThemeCaption($hwnd,(ConvertTo-CaptionColor $baseColor),(ConvertTo-CaptionColor $window.Foreground.Color),$dark)}
 catch{Write-Verbose $_.Exception.Message}
}
$w.Add_SourceInitialized({param($sender,$eventArgs) Set-GoopCaption $sender})
function themeDialog($dialog){
 $dialog.Add_SourceInitialized({param($sender,$eventArgs) Set-GoopCaption $sender})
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
function options($c,$values,$value){
 if('1440' -in $values -and '2160' -in $values){
  $c.ItemTemplate=[Windows.Markup.XamlReader]::Parse('<DataTemplate xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"><TextBlock><TextBlock.Style><Style TargetType="TextBlock"><Setter Property="Text" Value="{Binding StringFormat={}{0}p}"/><Style.Triggers><DataTrigger Binding="{Binding}" Value="native"><Setter Property="Text" Value="Native"/></DataTrigger></Style.Triggers></Style></TextBlock.Style></TextBlock></DataTemplate>')
 }
 foreach($v in $values){[void]$c.Items.Add([string]$v)}
 $c.SelectedItem=[string]$value
}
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
$choices=@{TraySleep=@('Off','1 minute','2 minutes','5 minutes','10 minutes','15 minutes','30 minutes','60 minutes');CalendarTheme=@('Holidays','Holidays and seasons','Off');HoverHelp=@('On','Off');CaptureMode=@('Monitor','Game window (experimental)');ReplayRecovery=@('On','Off');BannerPosition=@('Top left','Top center','Top right','Bottom left','Bottom center','Bottom right');Cleanup=@('Off','On');ProfileMode=@('Default','Match running game');UpdateChecks=@('Off','On');MicNoise=@('Off','Balanced','Strong');Startup=@('Off','On');ReplayAuto=@('Manual','On launch','When listed game runs');Encoder=@('h264_nvenc','h264_amf','h264_qsv','libx264');Mbps=@($rates.Keys);Mic=$micNames;Playback=$outNames;SaveBanner=@('On','Off');BannerStyle=@('Rounded card','Compact','Accent strip','Minimal','Mini pill','Slim accent','Tiny outline');BannerPreset=@('Goop Clipped','Gooped','Glipped','Clip Saved','Custom');RecordNotify=@('On','Off');SaveSound=@('On','Off');AudioMode=@('System audio','Exclude one app','Separate one app','Selected apps only','Auto separate active apps');SoundChoice=@('Soft chime','Double tap','Bright ping','Low tone','Camera shutter','Retro beep','Success chord','Glass bell','Coin pickup','Arcade level up','Woodblock','Soft pop','Bubble','Laser blip','Gentle bell','Deep bass','Windows chime','Interface confirmation','Interface success','Interface click','Interface bong','Interface glass','Interface pluck','Interface toggle','Interface select','Interface tick','Interface glitch')+@($script:customSounds.Keys|Sort-Object);ReviewAfterGame=@('On','Off');Theme=@('Forest','Goop','Midnight','Light','Obsidian','Ocean','Amethyst','Rose','Ember','Arctic','Slate','Cyberpunk','Crimson','Royal','Copper','Moss','Lavender','Sandstone','Glacier','Graphite','Neon Mint','Evergreen','Midnight Gold','Sweetheart','Clover','Fireworks','Haunted','Harvest','Frost','Blossom','Lagoon','Maple');Height=@('native','360','720','1080','1440','2160');Fps=@('30','60','120');Seconds=@($durations.Keys)+@('Custom')}
$fieldsMap=@{}
$cards=@{}
# Hover help is available on labels and controls, even when replay locks settings.
$script:hoverHelpControls=New-Object 'System.Collections.Generic.List[System.Windows.DependencyObject]'
function applyHoverHelp {
 foreach($control in $script:hoverHelpControls){[Windows.Controls.ToolTipService]::SetIsEnabled($control,($prefs.HoverHelp -eq 'On'))}
}
function hoverHelp($control,[string]$description){
 if(!$control -or !$description){return}
 $tipText=New-Object Windows.Controls.TextBlock
 $tipText.Text=$description;$tipText.TextWrapping='Wrap';$tipText.MaxWidth=350
 $control.ToolTip=$tipText
 if(!$script:hoverHelpControls.Contains($control)){$script:hoverHelpControls.Add($control)}
 [Windows.Controls.ToolTipService]::SetIsEnabled($control,($prefs.HoverHelp -eq 'On'))
 [Windows.Controls.ToolTipService]::SetInitialShowDelay($control,500)
 [Windows.Controls.ToolTipService]::SetShowDuration($control,15000)
 [Windows.Controls.ToolTipService]::SetShowOnDisabled($control,$true)
}
$settingHelp=@{
 'HoverHelp'='Show expanded explanatory help when hovering over controls and settings. Turn off to hide it; ordinary short tooltips and capture metrics remain available.'
 'ReplayRecovery'='Restart replay after a capture failure and try to recover closed parts of the interrupted manual recording. Originals are kept.'
 'ProfileMode'='Default uses normal capture settings. Match running game selects a saved profile when replay starts; it never restarts an active buffer.'
 'Cleanup'='Optional cleanup moves old, non-favorited GoopClip clips to the Recycle Bin when replay and other work are stopped. Off by default.'
 'CleanupDays'='Minimum age in days before automatic cleanup can recycle an eligible clip. Favorites and selected clips are protected.'
 'Seconds'='How far back the primary clipping shortcut saves. Custom accepts 15 to 1200 seconds; optional shortcuts can use their own durations.'
 'Height'='Video resolution. Native preserves the selected monitor''s resolution; lower values reduce file size and encoding load.'
 'Fps'='Frames per second in saved clips. 60 is a good balance; 120 is smoother but requires more encoding and storage.'
 'Mbps'='Target video bitrate in megabits per second. Higher quality uses more disk space; actual size can vary.'
 'Encoder'='Hardware encoder used for recording. NVENC is for NVIDIA, AMF for AMD, QSV for Intel, and libx264 uses the CPU. Non-NVIDIA options are experimental.'
 'Monitor'='Which monitor to capture. Index 0 is normally the primary monitor; other indexes select other displays.'
 'AudioMode'='System audio captures the normal output mix. Exclude removes one app; Separate isolates one app; Selected records only listed apps; Auto separates up to 16 active app process trees.'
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
 'ReviewAfterGame'='Show New clips when a game closes, only if you saved replay clips during that session.'
 'Startup'='Launch GoopClip in the system tray when you sign into Windows. Automatic replay is controlled separately below.'
 'TraySleep'='While replay runs, hide to the tray after this much time without using GoopClip. Playback, edits and dialogs keep it awake. Off disables automatic sleep.'
 'ReplayAuto'='Manual waits for you to start replay. On launch starts replay when GoopClip opens. When listed game runs starts replay when a configured game is detected.'
 'GameApps'='Comma-separated executable names used by the game-based automatic replay option, such as Wow.exe.'
 'CalendarTheme'='Uses your local calendar. Holiday colors override the base theme temporarily. Seasons follow the Northern Hemisphere. Off restores the base theme.'
 'Theme'='Change the application''s color palette without changing capture or export settings.'
 'Accent'='Override the theme''s accent color using a six-digit hexadecimal value such as #92D9AC. Leave blank to use the theme default.'
 'Folder'='Absolute folder where GoopClip saves clips and recordings. Retained recovery buffers are stored alongside it.'
 'StorageGB'='Maximum clip storage in gigabytes. Zero means unlimited. GoopClip stops accepting new saves when the limit is reached rather than deleting existing clips.'
 'UpdateChecks'='Check at startup and every six hours. Later defers this version until restart or a manual check. Updates need your approval.'
 'UpdateFolder'='Absolute local or shared folder controlled by the GoopClip maintainer. It must contain the installer and matching SHA-256 file. Only use a trusted folder; a checksum is not proof of publisher identity.'
}
$sectionHelp=@{
 'Capture'='Configure the replay buffer, recording resolution, frame rate, quality, encoder and screen.'
 'Audio'='Choose which game, application and microphone audio GoopClip captures.'
 'Shortcuts'='Choose keyboard shortcuts and post-roll.'
 'Notifications'='Customize banners, sounds and post-game review.'
 'Automation'='Control when GoopClip launches and starts replay automatically.'
 'Appearance'='Customize the look of GoopClip.'
 'Storage'='Choose where clips are saved, manage storage limits and manually recover interrupted recordings.'
 'Updates'='Check for and install available versions from a trusted distribution location.'
}
$controlHelp=@{
 'Toggle'='Start or stop the rolling replay buffer. Stopping finishes pending saves.'
 'ManualRecord'='Start or stop a continuous recording. This is independent of replay clip duration.'
 'Diagnostics'='Collect hardware and capture diagnostics, or measure CPU, RAM and GPU usage automatically.'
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
 'Share'='Choose a size, export or copy a video file (Ctrl+K for actions).'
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
 'Shortcuts'=@('Hotkey|Primary clipping shortcut','RecordHotkey|Manual recording shortcut','ScreenshotHotkey|Screenshot shortcut','PostRoll|Post-clip recording (0-30 seconds)','ExtraHotkeys|Optional replay shortcuts')
 'Notifications'=@('SaveBanner|Clip saved banner','BannerStyle|Banner appearance','BannerPosition|Banner position','BannerPreset|Clip notification text','BannerText|Custom banner text (120 characters)','RecordNotify|Recording notifications','SaveSound|Clip saved sound','SoundChoice|Notification tone','ReviewAfterGame|Review clips after game exits')
 'Automation'=@('ReplayRecovery|Recover recording and restart replay','Startup|Launch GoopClip with Windows','ReplayAuto|Automatic replay','TraySleep|Sleep to tray after inactivity','GameApps|Game executable names (comma separated)')
 'Appearance'=@('CalendarTheme|Automatic themes','Theme|Base theme','HoverHelp|Expanded hover help','Accent|Custom accent (optional #RRGGBB)')
 'Storage'=@('Folder|Clip folder','StorageGB|Clip storage limit in GB (0 = unlimited)','Cleanup|Automatically recycle old clips','CleanupDays|Keep clips for at least (days)')
 'Updates'=@('UpdateChecks|Automatically check for updates','UpdateFolder|Trusted shared update folder (optional)')
}
$settingsPages=@{}
$sectionSymbols=@{
 Capture='M2,4 H22 V17 H2 Z M12,17 V21 M7,21 H17'
 Audio='M3,10 V14 M7,6 V18 M12,2 V22 M17,8 V16 M21,10 V14'
 Shortcuts='M2,5 H22 V19 H2 Z M6,9 H7 M11,9 H12 M16,9 H17 M8,15 H16'
 Notifications='M4,17 H20 L18,14 V10 A6,6 0 0 0 6,10 V14 Z M10,20 Q12,23 14,20 M12,2 V4'
 Automation='M14,2 L4,14 H11 L10,22 20,10 H13 Z'
 Appearance='M12,3 A9,9 0 1 0 12,21 A9,9 0 1 0 12,3 M12,3 V21 M16,7 V17 M19,10 V14'
 Storage='M2,14 L5,4 H19 L22,14 V20 H2 Z M2,14 H22 M6,17 H7 M10,17 H11'
 Updates='M4,10 A8,8 0 0 1 18,6 L20,9 M20,4 V9 H15 M20,14 A8,8 0 0 1 6,18 L4,15 M4,20 V15 H9'
}
function selectSettingsPage([string]$name){
 foreach($tab in $SettingsNav.Children){
  $active=$tab.Tag -eq $name
  $settingsPages[$tab.Tag].Visibility=if($active){'Visible'}else{'Collapsed'}
  if($active){
   $tab.SetResourceReference([Windows.Controls.Control]::BackgroundProperty,'Accent')
   $tab.SetResourceReference([Windows.Controls.Control]::ForegroundProperty,'Ink')
  }else{
   $tab.Background='Transparent'
   $tab.SetResourceReference([Windows.Controls.Control]::ForegroundProperty,'Text')
  }
 }
 $SettingsScroll.ScrollToTop()
}
foreach($section in $sections.Keys){
 $border=New-Object Windows.Controls.Border;$border.CornerRadius='14';$border.Padding='22,18';$border.BorderThickness='1';$border.SetResourceReference([Windows.Controls.Border]::BorderBrushProperty,'Line');$border.Margin='0,0,6,14';$border.SetResourceReference([Windows.Controls.Border]::BackgroundProperty,'Panel')
 $card=New-Object Windows.Controls.StackPanel;$border.Child=$card;$cards[$section]=$card
 $heading=New-Object Windows.Controls.TextBlock;$heading.Text=$section;$heading.FontSize=22;$heading.FontWeight='SemiBold';$heading.Margin='0,0,0,3'
 hoverHelp $heading $sectionHelp[$section]
 $intro=New-Object Windows.Controls.StackPanel
 [void]$intro.Children.Add($heading)
 $description=New-Object Windows.Controls.TextBlock;$description.Text=$sectionHelp[$section];$description.TextWrapping='Wrap';$description.FontSize=13;$description.Opacity=.76;$description.Margin='0,0,0,14'
 [void]$intro.Children.Add($description)
 [void]$card.Children.Add($intro);[void]$Fields.Children.Add($border)
 $settingsPages[$section]=$border
 $tab=New-Object Windows.Controls.Button
 $tab.Tag=$section;$tab.Padding='12,10';$tab.HorizontalContentAlignment='Left'
 $tabContent=New-Object Windows.Controls.StackPanel;$tabContent.Orientation='Horizontal'
 $symbol=New-Object Windows.Shapes.Path;$symbol.Data=[Windows.Media.Geometry]::Parse($sectionSymbols[$section])
 $symbol.Width=16;$symbol.Height=16;$symbol.Stretch='Uniform';$symbol.StrokeThickness=1.55;$symbol.StrokeLineJoin='Round';$symbol.VerticalAlignment='Center'
 $strokeBinding=[Windows.Data.Binding]::new('Foreground');$strokeBinding.Source=$tab
 [void]$symbol.SetBinding([Windows.Shapes.Shape]::StrokeProperty,$strokeBinding)
 $tabText=New-Object Windows.Controls.TextBlock;$tabText.Text=$section;$tabText.Margin='11,0,0,0'
 [void]$tabContent.Children.Add($symbol);[void]$tabContent.Children.Add($tabText);$tab.Content=$tabContent
 [Windows.Automation.AutomationProperties]::SetName($tab,$section)
 $tab.Add_Click({param($sender,$eventArgs)selectSettingsPage $sender.Tag})
 [void]$SettingsNav.Children.Add($tab)
 foreach($pair in $sections[$section]){
 $k,$label=$pair.Split('|');$row=New-Object Windows.Controls.DockPanel;$row.Margin='0,5';$lab=New-Object Windows.Controls.TextBlock;$lab.Text=$label;$lab.Width=246;$lab.Margin='1,0,12,0';$lab.FontSize=13;$lab.TextWrapping='Wrap';$lab.VerticalAlignment='Center';[void]$row.Children.Add($lab)
 if($choices.ContainsKey($k)){$c=New-Object Windows.Controls.ComboBox;options $c $choices[$k] $prefs[$k];if($k -eq 'Mbps'){$c.SelectedItem=$rateLabel};if($k -in 'Mic','Playback'){$c.IsEditable=$true;$c.Text=$prefs[$k]}}else{$c=New-Object Windows.Controls.TextBox;$c.Text=$prefs[$k]}
 if($c -is [Windows.Controls.ComboBox]){$c.Style=$w.Resources['ModernSelect']}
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
   'Auto separate active apps' {'Give each detected app its own mixer slider (up to 16 process trees). Child processes share their parent track. Sounds before detection or from inaccessible apps may be missing.'}
   'Selected apps only' {'Record only the listed apps, each on a separate track. Add your game as well as Discord and music; unlisted audio is not recorded.'}
   default {'One system track plus microphone. Choose Auto separate active apps for individual mixer sliders in new clips.'}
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
 $sessionLabels=@(Get-ProcessLabels $sessions)
 $sessionIndex=0
 foreach($session in $sessions){
   $item=New-Object Windows.Controls.MenuItem;$item.Header="$($sessionLabels[$sessionIndex])  (level $($session.Peak))";$item.Tag=($session.Name -replace '\.exe$','');$item.Foreground=$w.Resources['Text']
   $item.ToolTip="PID $($session.Id)";$sessionIndex++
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
[void]$cards['Notifications'].Children.Add($importSound);[void]$cards['Notifications'].Children.Add($renameSound)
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
[void]$cards['Notifications'].Children.Add($testTone)
$testBanner=New-Object Windows.Controls.Button;$testBanner.Content='Test banner';hoverHelp $testBanner 'Preview the selected confirmation banner without saving a clip.';$testBanner.Add_Click({showSaveBanner ([string]$fieldsMap.BannerStyle.SelectedItem) ("$(selectedBannerText) - $($prefs.Seconds)s")});[void]$cards['Notifications'].Children.Add($testBanner)
$profilePath=Join-Path $state 'game-profiles.json'
$script:gameProfiles=@{}
if(Test-Path -LiteralPath $profilePath){try{$data=Get-Content -LiteralPath $profilePath -Raw|ConvertFrom-Json;foreach($entry in $data.PSObject.Properties){$script:gameProfiles[$entry.Name]=$entry.Value}}catch{Write-Warning 'Game profile file could not be read.'}}
$profileFields=@('Height','Fps','Mbps','Encoder','Seconds','Monitor','AudioMode','AudioExclude','AudioTracks','Mic','MicNoise','Playback')
function persistGameProfiles {
 $tmp=$profilePath+'.tmp';$script:gameProfiles|ConvertTo-Json -Depth 4|Set-Content -LiteralPath $tmp -Encoding UTF8
 Move-Item -LiteralPath $tmp -Destination $profilePath -Force
 $script:profileRevision++;Update-CaptureNotice -Edited
}
$profileSummary=New-Object Windows.Controls.TextBlock;$profileSummary.TextWrapping='Wrap';$profileSummary.Margin='4,6'
function updateProfileSummary {
 $profileSummary.Text=if($script:gameProfiles.Count){'Saved profiles: '+(($script:gameProfiles.Keys|Sort-Object) -join ', ')}else{'No game profiles yet.'}
}
$profileSave=New-Object Windows.Controls.Button;$profileSave.Content='Add / edit game capture profile'
$profileSave.Add_Click({guard {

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
// Use a native process-tree snapshot instead of enumerating every process
// through WMI. Only open handles for the desktop, launcher and descendants.
public sealed class GoopResourceReading {
 public int Id;
 public long Start, Working, Private;
 public double Cpu;
}
public sealed class GoopResourceSnapshot {
 public GoopResourceReading[] Readings;
 public int[] Missing;
 public bool Has(int id) {
  foreach (GoopResourceReading r in Readings) if (r.Id == id) return true;
  return false;
 }
}
public static class GoopResourceProbe {
 [StructLayout(LayoutKind.Sequential, CharSet=CharSet.Unicode)]
 struct ProcessEntry {
  public uint Size, Usage, Id;
  public UIntPtr Heap;
  public uint Module, Threads, Parent;
  public int Priority;
  public uint Flags;
  [MarshalAs(UnmanagedType.ByValTStr, SizeConst=260)] public string Name;
 }
 [DllImport("kernel32.dll", SetLastError=true)]
 static extern IntPtr CreateToolhelp32Snapshot(uint flags,uint id);
 [DllImport("kernel32.dll", CharSet=CharSet.Unicode, ExactSpelling=true, SetLastError=true)]
 static extern bool Process32FirstW(IntPtr handle,ref ProcessEntry entry);
 [DllImport("kernel32.dll", CharSet=CharSet.Unicode, ExactSpelling=true, SetLastError=true)]
 static extern bool Process32NextW(IntPtr handle,ref ProcessEntry entry);
 [DllImport("kernel32.dll")] static extern bool CloseHandle(IntPtr handle);
 public static GoopResourceSnapshot Read(int root) {
  var entries=new System.Collections.Generic.List<ProcessEntry>();
  IntPtr handle=CreateToolhelp32Snapshot(2,0);
  if(handle==new IntPtr(-1)) throw new System.ComponentModel.Win32Exception(Marshal.GetLastWin32Error(),"Cannot enumerate GoopClip process tree");
  try {
   var e=new ProcessEntry(); e.Size=(uint)Marshal.SizeOf(typeof(ProcessEntry));
   if(!Process32FirstW(handle,ref e)) throw new System.ComponentModel.Win32Exception(Marshal.GetLastWin32Error(),"Cannot read GoopClip process tree");
   do { entries.Add(e); e.Size=(uint)Marshal.SizeOf(typeof(ProcessEntry)); } while(Process32NextW(handle,ref e));
   int error=Marshal.GetLastWin32Error();
   if(error!=18) throw new System.ComponentModel.Win32Exception(error,"Process tree enumeration interrupted");
  } finally { CloseHandle(handle); }
  var ids=new System.Collections.Generic.HashSet<int>();
  ids.Add(root);
  int count;
  do {
   count=ids.Count;
   foreach(var e in entries) if(ids.Contains((int)e.Parent)) ids.Add((int)e.Id);
  } while(count!=ids.Count);
  foreach(var e in entries) if(e.Id==(uint)root) {
   foreach(var parent in entries) if(parent.Id==e.Parent &&
    (String.Equals(parent.Name,"GoopClip.exe",StringComparison.OrdinalIgnoreCase) ||
     String.Equals(parent.Name,"GoopClip-Dev.exe",StringComparison.OrdinalIgnoreCase) ||
     String.Equals(parent.Name,"GoopClip-Tester.exe",StringComparison.OrdinalIgnoreCase))) {
    ids.Add((int)parent.Id); break;
   }
   break;
  }
  var result=new System.Collections.Generic.List<GoopResourceReading>();
  var missing=new System.Collections.Generic.List<int>();
  foreach(int id in ids) {
   try {
    using(var p=System.Diagnostics.Process.GetProcessById(id)) {
     result.Add(new GoopResourceReading {Id=id, Start=p.StartTime.Ticks,
       Cpu=p.TotalProcessorTime.TotalSeconds, Working=p.WorkingSet64, Private=p.PrivateMemorySize64});
    }
   } catch(System.ArgumentException) {missing.Add(id);}
     catch(System.InvalidOperationException) {missing.Add(id);}
     catch(System.ComponentModel.Win32Exception) {missing.Add(id);}
  }
  return new GoopResourceSnapshot {Readings=result.ToArray(),Missing=missing.ToArray()};
 }
 public static double CpuPercent(double seconds,double elapsed,int logicalProcessors) {
  return 100.0*Math.Max(0.0,seconds)/(Math.Max(0.001,elapsed)*Math.Max(1,logicalProcessors));
 }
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
# Show the guide once on a new profile. An upgrade never replaces capture preferences.
$setupMarker=Join-Path $state 'capture-setup-v1.done'
$script:setupPending=(!$SmokeTest -and !$saved -and !$script:profileNotice -and ![IO.File]::Exists($setupMarker) -and ![IO.File]::Exists($metadataPath) -and ![IO.File]::Exists($profilePath))
function captureSuggestion($available){
 foreach($encoderName in 'h264_nvenc','h264_amf','h264_qsv','libx264'){
  if($available -notcontains "$encoderName|available"){continue}
  return [pscustomobject]@{
   Encoder=$encoderName
   Device=@{h264_nvenc='NVIDIA NVENC';h264_amf='AMD AMF';h264_qsv='Intel Quick Sync';libx264='CPU (x264)'}[$encoderName]
   Height='native'
   Fps='120'
   Rate='High (40 Mbps)'
  }
 }
}
$inspectHardware={
 param($enginePath)
 $gpus=@(Get-CimInstance Win32_VideoController -OperationTimeoutSec 5 -ErrorAction SilentlyContinue|ForEach-Object Name)
 $available=@(& $enginePath encoder-probe 2>$null)
 [pscustomobject]@{Gpus=($gpus -join ', ');Available=$available}
}
function applyCaptureSuggestion($plan){
 if(!$plan -or $script:rec){throw 'Stop replay before applying a capture preset.'}
 $changes=@{Height=$plan.Height;Fps=$plan.Fps;Mbps=$plan.Rate;Encoder=$plan.Encoder}
 foreach($key in $changes.Keys){if(!$fieldsMap[$key].Items.Contains($changes[$key])){throw "Unsupported capture setting: $key"}}
 foreach($key in $changes.Keys){$fieldsMap[$key].SelectedItem=$changes[$key]}
 $script:settingsDirty=$true
 if(!(flushSettingsSave)){throw $settingsSaveStatus.Text}
}
function pumpSetup {
 if(!$script:setupWorker -or !$script:setupAsync.IsCompleted){return}
 try{$result=$script:setupWorker.EndInvoke($script:setupAsync)|Select-Object -Last 1}
 catch{$result=$null}
 finally{$script:setupWorker.Dispose();$script:setupWorker=$null;$script:setupAsync=$null}
 if(!$script:setupDialog){return}
 $plan=captureSuggestion $result.Available
 $script:setupProgress.Visibility='Collapsed'
 if(!$plan){
  $script:setupText.Text='No encoder could start. Update the graphics driver and run Diagnostics with replay off. You can retry setup in Settings > Capture.'
  return
 }
 $script:setupPlan=$plan
 $script:setupText.Text=(@($result.Gpus,"$($plan.Device)  |  Native  |  $($plan.Fps) FPS","$($plan.Rate)")|Where-Object {$_}) -join [Environment]::NewLine
 if($plan.Encoder -eq 'libx264'){$script:setupText.Text+="`nCPU encoding at 120 FPS can slow gameplay. Lower resolution or FPS in Capture if needed."}
 $script:setupAccept.IsEnabled=$true
}
function captureSetup {
 if($script:setupWorker -or $script:setupDialog){throw 'Finishing hardware checks. Try again shortly.'}
 if($script:rec -or $script:jobTask -or $script:diagWorker -or $script:recoveryTask -or ($script:updateWorker -and $script:updateMode -eq 'Install')){throw 'Finish recording and background tasks before checking hardware.'}
 if(!(flushSettingsSave)){throw $settingsSaveStatus.Text}
 $modal=newThemedDialog 'Set up capture' 490
 $script:setupDialog=$modal.Window
 $script:setupPlan=$null
 dialogLabel $modal.Panel 'Start with a tested encoder. GoopClip checks a few synthetic frames without recording your screen.'
 $card=New-Object Windows.Controls.Border
 $card.Background=$w.Resources['Surface'];$card.CornerRadius='10';$card.Margin='2,12';$card.Padding='15'
 $script:setupText=New-Object Windows.Controls.TextBlock
 $script:setupText.TextWrapping='Wrap';$script:setupText.FontSize=15;$script:setupText.Text='Checking graphics hardware...'
 $card.Child=$script:setupText;[void]$modal.Panel.Children.Add($card)
 $script:setupProgress=New-Object Windows.Controls.ProgressBar
 $script:setupProgress.Height=4;$script:setupProgress.Foreground=$w.Resources['Accent'];$script:setupProgress.IsIndeterminate=$true
 [void]$modal.Panel.Children.Add($script:setupProgress)
 dialogLabel $modal.Panel "$($prefs.CaptureMode)  |  $($prefs.Seconds)s replay  |  $($prefs.AudioMode)`nMicrophone: $($prefs.Mic)"
 dialogLabel $modal.Panel "Clips    $($prefs.Folder)"
 dialogLabel $modal.Panel "Select Start replay, then press $($prefs.Hotkey) to save a clip. Ctrl+Shift+F11 stops replay."
 dialogLabel $modal.Panel 'Apply sets video quality only. Review your monitor and audio in Settings. Check a short clip for private content before sharing.'
 $script:setupAccept=dialogActions $modal 'Apply settings' -Confirm
 $script:setupAccept.IsEnabled=$false;$script:setupAccept.Parent.Children[0].Content='Skip'
 $script:setupAccept.Add_Click({$script:setupDialog.DialogResult=$true})
 try{
  $script:setupWorker=[PowerShell]::Create()
  $null=$script:setupWorker.AddScript($inspectHardware.ToString()).AddArgument($engine)
  $script:setupAsync=$script:setupWorker.BeginInvoke()
  if($script:setupDialog.ShowDialog() -eq $true){applyCaptureSuggestion $script:setupPlan}
  [IO.File]::WriteAllText($setupMarker,'Reviewed')
 }finally{
  $script:setupDialog=$null;$script:setupText=$null;$script:setupAccept=$null;$script:setupProgress=$null
 }
}
$recommend=New-Object Windows.Controls.Button;$recommend.Content='Run capture setup';$recommend.HorizontalAlignment='Left';$recommend.Margin='0,0,0,10'
$recommend.Add_Click({guard {captureSetup}})
[void]$cards['Capture'].Children.Insert(1,$recommend)
$estimate=New-Object Windows.Controls.TextBlock
$estimate.Margin='3,10';$estimate.TextWrapping='Wrap'
[void]$cards['Capture'].Children.Add($estimate)
# Keep the existing serialized engine configuration behind three optional visual slots.
$extraBacking=$fieldsMap.ExtraHotkeys
$extraRow=$extraBacking.Parent
$extraRow.Visibility='Collapsed'
$extraCard=$cards['Shortcuts']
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
function interruptedRecording([string]$session,[int]$engineId){
 # Accept only the exact session announced by the engine that just exited.
 if($session -notmatch '^Recording session: (\.goopclip-buffer-(\d+)-\d+) ((\d+)-\d+)$'){return}
 if($Matches[2] -ne [string]$engineId -or $Matches[4] -ne [string]$engineId){return}
 $buffer=Join-Path (Split-Path -Parent $prefs.Folder) $Matches[1]
 $id=$Matches[3]
 $work=Join-Path $buffer "recording-$id"
 foreach($dir in @($buffer,$work)){
  if(![IO.Directory]::Exists($dir) -or ([IO.File]::GetAttributes($dir) -band [IO.FileAttributes]::ReparsePoint)){return}
 }
 if([IO.File]::Exists((Join-Path $work 'recovered.ok'))){return}
 if([IO.Directory]::GetFiles($prefs.Folder,"*-clip-$id-recording.mp4").Length){return}
 if(Get-ChildItem -LiteralPath $work -File -Filter 'part-*.mp4' | Select-Object -First 1){return $work}
}
function recoverAfterExit([int]$engineId){
 if(!$script:recordSession -or $script:quit -or $script:manualStopped -or $prefs.ReplayRecovery -ne 'On'){return}
 $work=interruptedRecording $script:recordSession $engineId
 if(!$work){return}
 if($script:jobTask -or $script:recoveryTask){
  $JobStatus.Text='Recording interrupted. Recover it in Settings > Storage after the current job finishes.'
  return
 }
 startRecordingRecovery $work
 $script:autoRecoveryRunning=$true
}
function startRecordingRecovery([string]$chosen){
 $env:GOOPCLIP_STORAGE_GB=$prefs.StorageGB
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
  if(!$script:autoRecoveryRunning){[void](showAppMessage $_.Exception.Message 'Recovery failed - originals retained')}else{$JobStatus.Text='Recovery failed. Original segments retained. Retry in Settings > Storage.'}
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
 foreach($group in @($files|Group-Object {$_.BaseName -replace '-clip-\d+-\d+.*$',''}|Sort-Object Count -Descending)){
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
 if($SmokeTest -or $devPreview -or $script:quit -or $prefs.Cleanup -ne 'On' -or !$script:metadataReadOk -or $script:rec -or $script:jobTask -or $script:recoveryTask -or $script:audioTask -or $script:settingsDirty -or $script:diagWorker){return}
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
$appVersion=if(Test-Path -LiteralPath $versionFile){(Get-Content -LiteralPath $versionFile -Raw).Trim()}else{'1.0.0-rc.12'}
$versionText=New-Object Windows.Controls.TextBlock;$versionText.Text="Installed version: $appVersion";$versionText.Margin='4,8'
[void]$cards['Updates'].Children.Add($versionText)
$notesButton=New-Object Windows.Controls.Button;$notesButton.Content="What's new in this version"
$notesButton.Add_Click({guard {
 $notesPath=Join-Path $root 'RELEASE-NOTES.txt'
 $modal=newThemedDialog "What's new in GoopClip $appVersion" 510
 if(Test-Path -LiteralPath $notesPath){
  foreach($entry in Get-Content -LiteralPath $notesPath -Encoding UTF8){if($entry.Trim()){dialogLabel $modal.Panel $entry}}
 }else{dialogLabel $modal.Panel 'Release notes are missing from this installation. Check the official release page.'}
 $close=New-Object Windows.Controls.Button;$close.Content='Done';$close.IsCancel=$true;$close.HorizontalAlignment='Right';$close.MinWidth=100
 [void]$modal.Panel.Children.Add($close);[void]$modal.Window.ShowDialog()
}})
[void]$cards['Updates'].Children.Add($notesButton)
$updateButton=New-Object Windows.Controls.Button;$updateButton.Content='Check for updates';hoverHelp $updateButton 'Check the trusted update folder or official releases for a newer version.'
[void]$cards['Updates'].Children.Add($updateButton)
$updateStatus=New-Object Windows.Controls.TextBlock;$updateStatus.TextWrapping='Wrap';$updateStatus.Margin='4,6';[void]$cards['Updates'].Children.Add($updateStatus)
$releaseButton=New-Object Windows.Controls.Button;$releaseButton.Content='Open official release page';hoverHelp $releaseButton 'Open the official GoopClip GitHub releases page.';$releaseButton.Visibility='Collapsed'
$releaseButton.Add_Click({Start-Process 'https://github.com/Harts9696/Goop-Clip/releases'})
[void]$cards['Updates'].Children.Add($releaseButton)
$installUpdate=New-Object Windows.Controls.Button;$installUpdate.Content='Review update';hoverHelp $installUpdate 'Review the new version and choose Update or Later.';$installUpdate.Visibility='Collapsed'
[void]$cards['Updates'].Children.Add($installUpdate)
$inviteButton=New-Object Windows.Controls.Button
$inviteButton.Content='Copy GoopClip invite'
$inviteButton.Tag="Try GoopClip for Windows x64: https://github.com/Harts9696/Goop-Clip/releases/tag/v$appVersion`nUnder Assets, download GoopClip-Tester-Setup-$appVersion.exe. Stay online during setup. Check your monitor and mic, select Start replay, then press Ctrl+Shift+F10 to save your first clip."
$inviteButton.Add_Click({param($sender,$eventArgs)
 try{[Windows.Clipboard]::SetText([string]$sender.Tag);$sender.Content='Invite copied'}
 catch{$sender.Content='Copy failed - retry'}
})
[void]$cards['Updates'].Children.Add($inviteButton)
# Work only inside the app's private cache. Never follow junctions or
# recursively delete directories. Compare versions to preserve pending upgrades.
$cleanCache={
 param($homeDir,$installed)
 $cutoff=[datetime]::UtcNow.AddDays(-7)
 function ordinary($entry){return ($entry -and !($entry.Attributes -band [IO.FileAttributes]::ReparsePoint))}
 function releaseOrder([string]$v){
  if($v -match '^(\d+)\.(\d+)\.(\d+)(?:-(rc|beta)\.(\d{1,6}))?$'){
   $pre=if($Matches[4] -eq 'beta'){[int]$Matches[5]}elseif($Matches[4] -eq 'rc'){1000000+[int]$Matches[5]}else{2000000}
   return [version]::new([int]$Matches[1],[int]$Matches[2],[int]$Matches[3],$pre)
  }
 }
 $current=releaseOrder $installed
 if(!(ordinary (Get-Item -LiteralPath $homeDir -Force -ErrorAction SilentlyContinue))){return}
 $updates=Join-Path $homeDir 'updates'
 if($current -and (ordinary (Get-Item -LiteralPath $updates -Force -ErrorAction SilentlyContinue))){
  foreach($file in Get-ChildItem -LiteralPath $updates -File -ErrorAction SilentlyContinue){
   if(!(ordinary $file) -or $file.Name -notmatch '^GoopClip-(?:Tester-)?Setup-(\d+\.\d+\.\d+(?:-(?:beta|rc)\.\d{1,6})?)\.exe(\.[a-f0-9]{32}\.partial)?$'){continue}
   $partial=$Matches[2];$candidate=releaseOrder $Matches[1]
   if(($partial -and $file.LastWriteTimeUtc -lt $cutoff) -or (!$partial -and $candidate -and $candidate -le $current)){
    Remove-Item -LiteralPath $file.FullName -ErrorAction SilentlyContinue
   }
  }
 }
 foreach($entry in Get-ChildItem -LiteralPath $homeDir -ErrorAction SilentlyContinue){
  if(!(ordinary $entry) -or $entry.LastWriteTimeUtc -ge $cutoff){continue}
  if(!$entry.PSIsContainer -and $entry.Name -match '^(?:(?:wave|sound-wave)-[a-f0-9]{32}\.pcm|frame-preview-[a-f0-9]{32}\.png|notification-preview-[a-f0-9]{32}\.wav|audio-preview-[a-f0-9]{32}\.m4a)$'){
   Remove-Item -LiteralPath $entry.FullName -ErrorAction SilentlyContinue
  }elseif($entry.PSIsContainer -and $entry.Name -match '^strip-[a-f0-9]{32}$'){
   foreach($image in Get-ChildItem -LiteralPath $entry.FullName -File -ErrorAction SilentlyContinue){
    if((ordinary $image) -and $image.Name -match '^[0-7]\.jpg$' -and $image.LastWriteTimeUtc -lt $cutoff){Remove-Item -LiteralPath $image.FullName -ErrorAction SilentlyContinue}
   }
   try{[IO.Directory]::Delete($entry.FullName,$false)}catch{}
  }
 }
}
$script:updateCandidate=$null
$script:lastUpdateCheck=[datetime]::MinValue
function checkUpdates {
 if($devPreview){return}
 if($script:queuedUpdate -or $script:updatePromptOpen){return}
 if($script:updateWorker){return}
 $script:lastUpdateCheck=[datetime]::UtcNow
 $script:offerPending=$false;$script:updateCandidate=$null;$installUpdate.Visibility='Collapsed';$releaseButton.Visibility='Collapsed'
 $updateButton.IsEnabled=$false;$updateStatus.Text='Checking for updates...'
 $script:updateWorker=[PowerShell]::Create()
 $null=$script:updateWorker.AddScript({
  param($current,$folder,$flavor)
  function rank($tag){
   if($tag -match '^v?(\d+)\.(\d+)\.(\d+)(?:-(beta|rc)\.(\d{1,6}))?$'){
    $pre=switch($Matches[4]){'beta'{[int]$Matches[5]} 'rc'{1000000+[int]$Matches[5]} default{2000000}}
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
   $releases=Invoke-RestMethod -Uri 'https://api.github.com/repos/Harts9696/Goop-Clip/releases?per_page=30' -Headers @{'User-Agent'='GoopClip';Accept='application/vnd.github+json'} -TimeoutSec 12 -ErrorAction Stop
   $best=$null;$bestRank=rank $current
   foreach($release in $releases){
    $tag=[string]$release.tag_name
    if($release.draft -or $tag -cnotmatch '^v\d+\.\d+\.\d+(?:-(?:rc|beta)\.\d{1,6})?$'){continue}
    $version=$tag.Substring(1)
    if($current -notmatch '-' -and ($release.prerelease -or $version.Contains('-'))){continue}
    $candidate=rank $version
    if(!$candidate -or $candidate -le $bestRank){continue}
    $name="$flavor$version.exe"
    $url="https://github.com/Harts9696/Goop-Clip/releases/download/$tag/$name"
    foreach($asset in $release.assets){
     if($asset.name -cne $name -or $asset.browser_download_url -cne $url -or $asset.state -ne 'uploaded'){continue}
     if($asset.digest -notmatch '^sha256:([a-f0-9]{64})$'){continue}
     $best=[pscustomobject]@{Version=$version;Name=$name;Url=$url;Hash=$Matches[1];Notes=[string]$release.body}
     $bestRank=$candidate
    }
   }
   if($best){return [pscustomobject]@{Message="Update available: $($best.Version)";Candidate=$best;Public=$true}}
   return [pscustomobject]@{Message='No newer compatible GoopClip release found.';Public=$true}
  }catch{return [pscustomobject]@{Message="Update check unavailable: $($_.Exception.Message)"}}
 }).AddArgument($appVersion).AddArgument($prefs.UpdateFolder).AddArgument($(if($env:GOOPCLIP_EXTERNAL_FFMPEG -eq '1'){'GoopClip-Tester-Setup-'}else{'GoopClip-Setup-'}))
 $script:updateMode='Check';$script:updateAsync=$script:updateWorker.BeginInvoke()
}
$updateButton.Add_Click({guard {if(!(flushSettingsSave)){throw 'Correct settings before checking updates.'};$script:deferredVersion=$null;checkUpdates}})
function offerUpdate {
 if(!$script:updateCandidate -or $script:updateWorker -or $script:queuedUpdate -or $script:quit -or !$w.IsVisible -or $w.WindowState -eq 'Minimized'){return}
 $script:offerPending=$false
 $script:updatePromptOpen=$true
 try{
 $modal=newThemedDialog 'Update available' 455
 $dialog=$modal.Window
 dialogLabel $modal.Panel "GoopClip $appVersion  >  $($script:updateCandidate.Version)"
 $notes=[string]$script:updateCandidate.Notes
 if($notes){dialogLabel $modal.Panel $notes.Substring(0,[math]::Min(420,$notes.Length))}
 $source=if($script:updateCandidate.Url){'GitHub Releases'}else{'your trusted folder'}
 dialogLabel $modal.Panel "GoopClip will verify the download from $source, stop replay and restart. Your settings and clips stay in place."
 $ok=dialogActions $modal 'Update' -Confirm
 $ok.Parent.Children[0].Content='Later'
 $ok.Add_Click({$dialog.DialogResult=$true}.GetNewClosure())
 if($dialog.ShowDialog() -ne $true){$script:deferredVersion=$script:updateCandidate.Version;return}
 if(!$env:GOOPCLIP_UPDATE_REQUEST){throw 'Install updates from the packaged GoopClip app.'}
 # Audio preview creation is routine startup work. Accept the update now and drain tasks after verification.
 if(!(flushSettingsSave)){throw 'Correct settings before installing.'}
 $installUpdate.IsEnabled=$false;$updateButton.IsEnabled=$false;$updateStatus.Text='Downloading and verifying update...'
 $JobStatus.Text=$updateStatus.Text
 $script:updateWorker=[PowerShell]::Create()
 $null=$script:updateWorker.AddScript({
  param($candidate,$directory)
  $ErrorActionPreference='Stop'
  $target=$null
  try{
   [void][IO.Directory]::CreateDirectory($directory)
   $target=Join-Path $directory $candidate.Name
   $tmp=$target+'.'+[guid]::NewGuid().ToString('N')+'.partial'
   if($candidate.Url){
    $ProgressPreference='SilentlyContinue'
    Invoke-WebRequest -UseBasicParsing -Uri $candidate.Url -OutFile $tmp -TimeoutSec 120 -UserAgent 'GoopClip'
   }else{Copy-Item -LiteralPath $candidate.Path -Destination $tmp}
   if((Get-FileHash -LiteralPath $tmp -Algorithm SHA256).Hash -ne $candidate.Hash){throw 'The installer does not match its SHA256 checksum.'}
   Move-Item -LiteralPath $tmp -Destination $target -Force
   return [pscustomobject]@{Message='Installer verified.';Name=$candidate.Name;Hash=$candidate.Hash}
  }catch{return [pscustomobject]@{Message="Update not installed: $($_.Exception.Message)"}}
  finally{if($tmp){Remove-Item -LiteralPath $tmp -ErrorAction SilentlyContinue}}
 }).AddArgument($script:updateCandidate).AddArgument((Join-Path $state 'updates'))
 $script:updateMode='Install';$script:updateAsync=$script:updateWorker.BeginInvoke()
 }finally{$script:updatePromptOpen=$false}
}
$installUpdate.Add_Click({guard {offerUpdate}})
function updateDrainReason($exportTask,$recoveryTask,$previewTask,[bool]$replayActive,[string]$recordLabel){
 if($exportTask -or $recoveryTask){return 'Waiting for export or recovery to finish...'}
 if($replayActive -and $recordLabel -ne 'Record'){return 'Update ready. Stop manual recording to install.'}
 if($previewTask){return 'Finishing audio preview...'}
}
function pumpQueuedUpdate {
 if(!$script:queuedUpdate -or $script:quit){return}
 $reason=updateDrainReason $script:jobTask $script:recoveryTask $script:audioTask ([bool]$script:rec) ([string]$ManualRecord.Content)
 if($reason){$updateStatus.Text=$reason;$JobStatus.Text=$reason;return}
 if(!(flushSettingsSave)){
  if($script:rec){stopReplay;return}
  $script:queuedUpdate=$null;$updateStatus.Text='Correct settings before installing.';$JobStatus.Text=$updateStatus.Text;return
 }
 if($script:rec){stopReplay}
 $script:verifiedUpdate=$script:queuedUpdate
 $script:queuedUpdate=$null
 $script:quit=$true;$w.Close()
}
function pumpUpdates {
 if(!$script:updateWorker -or !$script:updateAsync.IsCompleted){return}
 try{
  $result=$script:updateWorker.EndInvoke($script:updateAsync)|Select-Object -Last 1
  $updateStatus.Text=$result.Message
  if($script:updateMode -eq 'Check'){
   $script:updateCandidate=$result.Candidate
   if($result.Candidate){$installUpdate.Visibility='Visible';$script:offerPending=($script:deferredVersion -ne $result.Candidate.Version)}
   if($result.Public){$releaseButton.Visibility='Visible'}
  }elseif($result.Name){
   if($script:quit){return}
   $script:queuedUpdate=$result
   $script:mixPending=$null
   $updateStatus.Text='Update verified. Finishing background work...'
   $JobStatus.Text=$updateStatus.Text
  }else{$JobStatus.Text=$result.Message
  }
 }finally{$script:updateWorker.Dispose();$script:updateWorker=$null;$script:updateAsync=$null;$updateButton.IsEnabled=$true;$installUpdate.IsEnabled=$true}
}
$settingsSaveStatus=New-Object Windows.Controls.TextBlock;$settingsSaveStatus.Text='Settings save automatically';$settingsSaveStatus.Margin='6,2,6,4';$settingsSaveStatus.FontSize=12;$settingsSaveStatus.TextWrapping='Wrap';$settingsSaveStatus.Opacity=.85
[void]$SettingsHeader.Children.Add($settingsSaveStatus)
selectSettingsPage 'Capture'
$Limit.Text=$prefs.Limit;options $ExportHeight @('360','720','1080','1440','2160') $prefs.ExportHeight;options $ExportFps @('30','60','120') $prefs.ExportFps
$codecChoices=@('H.264','HEVC (NVENC)','AV1 (NVENC)')
if($prefs.ExportCodec -notin $codecChoices){$prefs.ExportCodec='H.264'}
options $ExportCodec $codecChoices $prefs.ExportCodec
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
 $validLimit=0
 if([int]::TryParse($Limit.Text,[ref]$validLimit) -and $validLimit -ge 1 -and $validLimit -le 1000){$next.Limit=$Limit.Text}else{$next.Limit=$prefs.Limit}
 $next.ExportHeight=[string]$ExportHeight.SelectedItem;$next.ExportFps=[string]$ExportFps.SelectedItem
 $next.ExportCodec=[string]$ExportCodec.SelectedItem
 writeProfile $next
 foreach($k in $next.Keys){$prefs[$k]=$next[$k]}
}
function calendarPalette([datetime]$date,[string]$mode){
 if($mode -notin 'Holidays','Holidays and seasons'){return}
 $day=100*$date.Month+$date.Day
 if($day -ge 1230 -or $day -le 103){return 'Midnight Gold'}
 if($day -ge 210 -and $day -le 214){return 'Sweetheart'}
 if($day -ge 314 -and $day -le 317){return 'Clover'}
 if($day -ge 701 -and $day -le 705){return 'Fireworks'}
 if($day -ge 1015 -and $day -le 1031){return 'Haunted'}
 if($day -ge 1120 -and $day -le 1130){return 'Harvest'}
 if($day -ge 1201 -and $day -le 1229){return 'Evergreen'}
 if($mode -eq 'Holidays and seasons'){return @('Frost','Blossom','Lagoon','Maple')[[int][math]::Floor(($date.Month%12)/3)]}
}
$calendarHint=New-Object Windows.Controls.TextBlock
$calendarHint.TextWrapping='Wrap';$calendarHint.Margin='4,10';$calendarHint.Opacity=.85
[void]$cards['Appearance'].Children.Add($calendarHint)
$swatches=[Windows.Controls.Primitives.UniformGrid]::new()
$swatches.Columns=4;$swatches.Margin='4,0,4,8'
foreach($key in 'ThemeBase','Panel','Surface','Accent'){
 $sample=[Windows.Controls.Border]::new()
 $sample.Height=24;$sample.Margin='2';$sample.CornerRadius=[Windows.CornerRadius]::new(6)
 $sample.BorderThickness=[Windows.Thickness]::new(1)
 $sample.SetResourceReference([Windows.Controls.Border]::BackgroundProperty,$key)
 $sample.SetResourceReference([Windows.Controls.Border]::BorderBrushProperty,'Line')
 $sample.ToolTip=if($key -eq 'ThemeBase'){'Window background'}else{$key}
 [void]$swatches.Children.Add($sample)
}
[void]$cards['Appearance'].Children.Add($swatches)
# A bounded set of compositor animations. Never run while the app is hidden,
# inactive, minimized, in fullscreen, or Windows asks for reduced motion.
$fall=$w.FindName('HolidayFall')
function Set-FallingSnow([bool]$animate){
 if(!$animate){
  foreach($flake in $fall.Children){
   $flake.RenderTransform.BeginAnimation([Windows.Media.TranslateTransform]::YProperty,$null)
  }
  $fall.Children.Clear()
  $fall.Visibility='Collapsed'
  return
 }
 $fall.Visibility='Visible'
 $width=$fall.ActualWidth;$height=$fall.ActualHeight
 if($width -lt 20 -or $height -lt 20){return}
 if($fall.Children.Count -and [math]::Abs($script:fallWidth-$width) -lt 12 -and [math]::Abs($script:fallHeight-$height) -lt 12){return}
 foreach($flake in $fall.Children){$flake.RenderTransform.BeginAnimation([Windows.Media.TranslateTransform]::YProperty,$null)}
 $fall.Children.Clear()
 $script:fallWidth=$width;$script:fallHeight=$height
 for($i=0;$i -lt 24;$i++){
  $flake=[Windows.Shapes.Ellipse]::new()
  $size=if($i%5 -eq 0){3.0}else{2.0}
  $flake.Width=$size;$flake.Height=$size
  $flake.Fill=[Windows.Media.Brushes]::White
  $flake.Opacity=.22+($i%5)*.075
  [Windows.Controls.Canvas]::SetLeft($flake,4+(($i*79)%251)/251.0*($width-10))
  $transform=[Windows.Media.TranslateTransform]::new()
  $flake.RenderTransform=$transform
  $animation=[Windows.Media.Animation.DoubleAnimationUsingKeyFrames]::new()
  $seconds=12.0+($i%7)*1.7
  $span=$height+8
  $phase=(($i*37)%101)/101.0
  $initial=-4+$span*$phase
  $cut=$seconds*(1-$phase)
  if($cut -gt 0){
   [void]$animation.KeyFrames.Add([Windows.Media.Animation.LinearDoubleKeyFrame]::new($initial,[Windows.Media.Animation.KeyTime]::FromTimeSpan([timespan]::Zero)))
   [void]$animation.KeyFrames.Add([Windows.Media.Animation.LinearDoubleKeyFrame]::new(($height+4),[Windows.Media.Animation.KeyTime]::FromTimeSpan([timespan]::FromSeconds($cut))))
  }
  if($phase -gt 0){
   [void]$animation.KeyFrames.Add([Windows.Media.Animation.DiscreteDoubleKeyFrame]::new(-4,[Windows.Media.Animation.KeyTime]::FromTimeSpan([timespan]::FromSeconds($cut+.001))))
   [void]$animation.KeyFrames.Add([Windows.Media.Animation.LinearDoubleKeyFrame]::new($initial,[Windows.Media.Animation.KeyTime]::FromTimeSpan([timespan]::FromSeconds($seconds))))
  }
  $animation.Duration=[Windows.Duration]::new([timespan]::FromSeconds($seconds))
  $animation.RepeatBehavior=[Windows.Media.Animation.RepeatBehavior]::Forever
  [Windows.Media.Animation.Timeline]::SetDesiredFrameRate($animation,24)
  [void]$fall.Children.Add($flake)
  $transform.BeginAnimation([Windows.Media.TranslateTransform]::YProperty,$animation)
 }
}
function Sync-HolidayFall {
 $animate=$script:snowVisible -and $w.IsActive -and $w.IsVisible -and $w.WindowState -ne 'Minimized' -and $LibraryPane.IsVisible -and [Windows.SystemParameters]::ClientAreaAnimation
 Set-FallingSnow ([bool]$animate)
}
$fall.Add_SizeChanged({if($script:snowVisible -and $fall.Visibility -eq 'Visible'){Sync-HolidayFall}})
$LibraryPane.Add_IsVisibleChanged({Sync-HolidayFall})
$w.Add_Activated({Sync-HolidayFall})
$w.Add_Deactivated({Sync-HolidayFall})
$w.Add_StateChanged({Sync-HolidayFall})
$w.Add_IsVisibleChanged({Sync-HolidayFall})

function Set-HolidaySnow([bool]$enabled){
 if($script:snowVisible -eq $enabled){return}
 $script:snowVisible=$enabled
 $w.FindName('SearchWinter').Visibility=if($enabled){'Visible'}else{'Collapsed'}
 foreach($name in 'LibrarySnow','DrawerSnow','NavSnow','SearchSnow'){
  $cap=$w.FindName($name)
  if(!$enabled){$cap.Visibility='Collapsed';$cap.RenderTransform=[Windows.Media.Transform]::Identity;continue}
  $cap.Visibility='Visible'
  $scale=[Windows.Media.ScaleTransform]::new(1,1)
  $cap.RenderTransform=$scale
  if([Windows.SystemParameters]::ClientAreaAnimation){
   $grow=[Windows.Media.Animation.DoubleAnimation]::new()
   $grow.From=0.22;$grow.To=1
   $grow.Duration=[Windows.Duration]::new([timespan]::FromSeconds(18))
   $grow.FillBehavior='Stop'
   [Windows.Media.Animation.Timeline]::SetDesiredFrameRate($grow,12)
   $scale.BeginAnimation([Windows.Media.ScaleTransform]::ScaleYProperty,$grow)
  }
 }
 Sync-HolidayFall
}
function Get-ThemeLuminance([Windows.Media.Color]$color){
 $values=@(foreach($channel in $color.R,$color.G,$color.B){
  $v=$channel/255.0
  if($v -le .04045){$v/12.92}else{[math]::Pow(($v+.055)/1.055,2.4)}
 })
 return (.2126*$values[0]+.7152*$values[1]+.0722*$values[2])
}
function Mix-ThemeColor([Windows.Media.Color]$base,[Windows.Media.Color]$tint,[double]$amount,[byte]$alpha=255){
 return [Windows.Media.Color]::FromArgb($alpha,[byte][math]::Round($base.R+($tint.R-$base.R)*$amount),[byte][math]::Round($base.G+($tint.G-$base.G)*$amount),[byte][math]::Round($base.B+($tint.B-$base.B)*$amount))
}
function paint($theme=$prefs.Theme,$customAccent=$prefs.Accent) {
 $script:paletteDay=[datetime]::Today
 $season=calendarPalette $script:paletteDay $fieldsMap.CalendarTheme.SelectedItem
 if($season){
  $calendarHint.Text="Active theme: $season. Switch automatic themes off to use $theme."
  $theme=$season
 }else{$calendarHint.Text="Active theme: $theme"}

 [Windows.Controls.Grid]::SetRowSpan($WelcomeMessage,$(if($theme -eq 'Goop'){2}else{1}))
 $SlimeFrame.Visibility=$SlimeStage.Visibility=if($theme -eq 'Goop'){'Visible'}else{'Collapsed'}
 $w.Resources['GoopGloss']=if($theme -eq 'Goop'){$w.Resources['Gel']}else{[Windows.Media.Brushes]::Transparent}
 Set-HolidaySnow ($theme -eq 'Evergreen')
 $bg,$panel,$surface,$fg,$accent = switch ($theme) {
     'Goop' { '#091509'; '#172813'; '#30481D'; '#F5FFDB'; '#C4FF32' }
     'Evergreen' { '#0B191A'; '#152D29'; '#244238'; '#FBF5E8'; '#F49C92' }
     'Midnight Gold' { '#0F1427'; '#1D2642'; '#303D5A'; '#FFF4DB'; '#FFD478' }
     'Sweetheart' { '#2A1220'; '#401D34'; '#583049'; '#FFF0F6'; '#FF9DC2' }
     'Clover' { '#0A1D19'; '#153323'; '#254A32'; '#F1FFEB'; '#92E69D' }
     'Fireworks' { '#10182E'; '#1D2C4D'; '#2D4168'; '#F2F6FF'; '#FF9395' }
     'Haunted' { '#1B1328'; '#2D2040'; '#443158'; '#F7EDFF'; '#FFAA5C' }
     'Harvest' { '#291A14'; '#3B281D'; '#563D2A'; '#FFF3DC'; '#F8C675' }
     'Frost' { '#111F32'; '#1D3249'; '#2C4862'; '#EAF8FF'; '#A3DFFF' }
     'Blossom' { '#15251F'; '#233B30'; '#355344'; '#F4FFF3'; '#F8BACC' }
     'Lagoon' { '#08232B'; '#113640'; '#21505B'; '#E9FFFD'; '#6BE9D3' }
     'Maple' { '#291B18'; '#3D2A23'; '#583B2D'; '#FFF0E1'; '#FFA879' }
     'Midnight' { '#13182A'; '#202A42'; '#303D58'; '#EAF0FF'; '#A8BAFF' }
     'Light' { '#EDF1EE'; '#FFFFFF'; '#DFE8E3'; '#192D27'; '#176B50' }
     'Obsidian' { '#101114'; '#1C1E24'; '#30333D'; '#F3F3F7'; '#CAD0E0' }
     'Ocean' { '#0E2331'; '#193849'; '#285168'; '#EBF7FF'; '#71D0FF' }
     'Amethyst' { '#20162F'; '#302341'; '#48355D'; '#F5EDFF'; '#C8ABFF' }
     'Rose' { '#291823'; '#3B2635'; '#55394A'; '#FFF1F6'; '#FFA9CC' }
     'Ember' { '#291A14'; '#402921'; '#5D3C29'; '#FFF0E4'; '#FFB174' }
     'Arctic' { '#E5EFF5'; '#F7FCFF'; '#D2E3EE'; '#193447'; '#176B94' }
     'Slate' { '#1A232D'; '#293644'; '#3A4C5D'; '#F0F5FA'; '#A7C8E5' }
     'Cyberpunk' { '#170F22'; '#251833'; '#3D2650'; '#FFECFF'; '#FF73DB' }
     'Crimson' { '#261519'; '#3B2128'; '#512E36'; '#FFEDEF'; '#FF8A94' }
     'Royal' { '#161A36'; '#232B50'; '#363E6D'; '#F0F2FF'; '#AEB5FF' }
     'Copper' { '#2A201A'; '#3B2D24'; '#554033'; '#FFF1DF'; '#E9AE79' }
     'Moss' { '#1D281C'; '#2D3A2A'; '#43543A'; '#F0F5E2'; '#C1DB8B' }
     'Lavender' { '#EFEAF7'; '#FCF9FF'; '#E3D9F1'; '#34264B'; '#6845A6' }
     'Sandstone' { '#F1E8DA'; '#FFFAF1'; '#E7D8C4'; '#463526'; '#955A2F' }
     'Glacier' { '#0E2934'; '#193B48'; '#275462'; '#E6FAFF'; '#73E0EF' }
     'Graphite' { '#1B1C1F'; '#292B2F'; '#3D4046'; '#F2F3F5'; '#BFC9D5' }
     'Neon Mint' { '#101D1B'; '#1C312C'; '#2C4B41'; '#EAFFF7'; '#6BFFD0' }
     default { '#0D1917'; '#172824'; '#253A32'; '#EFF9F4'; '#88E6B7' }
 }
 if ($customAccent -match '^#[0-9a-fA-F]{6}$') {
     $accent = $customAccent
 }
 $light=$theme -in 'Light','Arctic','Lavender','Sandstone'
 $lineColor=if($light){'#34091B1D'}else{'#29FFFFFF'}
 $hoverColor=if($light){'#14091B1D'}else{'#1DFFFFFF'}
 $brushConverter=[Windows.Media.BrushConverter]::new()
 $w.Resources['WaveGreen']=$brushConverter.ConvertFromString($(if($light){'#15876E'}else{'#53D3AE'}))
 $w.Resources['WaveOrange']=$brushConverter.ConvertFromString($(if($light){'#A66513'}else{'#F1B968'}))
 $w.Resources['WaveBlue']=$brushConverter.ConvertFromString($(if($light){'#4369C2'}else{'#82A9FF'}))
 $w.Resources['WaveRose']=$brushConverter.ConvertFromString($(if($light){'#AC478E'}else{'#E99CE0'}))
 $w.Resources['WaveLime']=$brushConverter.ConvertFromString($(if($light){'#607E1B'}else{'#BCD876'}))
 $w.Resources['WaveCyan']=$brushConverter.ConvertFromString($(if($light){'#287D96'}else{'#81CEDF'}))
 if($theme -eq 'Goop'){$lineColor='#787EBA2F';$hoverColor='#32CBFF41'}
 $w.Resources['Line']=$brushConverter.ConvertFromString($lineColor)
 $w.Resources['Hover']=$brushConverter.ConvertFromString($hoverColor)
 $w.Resources['Wash']=$brushConverter.ConvertFromString('#24'+$accent.Substring(1))
 $w.Background = $bg
 $w.Resources['ThemeBase']=$w.Background
 $w.Foreground = $fg
 Set-GoopCaption $w
 if(!$script:rec){$Status.Text="Replay off  |  $($prefs.Hotkey)"}
 $Toggle.Background = $accent
 $w.Resources['Text']=[Windows.Media.BrushConverter]::new().ConvertFromString($fg)
 $w.Resources['Accent']=[Windows.Media.BrushConverter]::new().ConvertFromString($accent)
 $color=[Windows.Media.ColorConverter]::ConvertFromString($accent)
 $luminance=Get-ThemeLuminance $color
 $ink=if(($luminance+.05)/.05 -ge 1.05/($luminance+.05)){'Black'}else{'White'}
 $w.Resources['Ink']=[Windows.Media.BrushConverter]::new().ConvertFromString($ink)
 $Toggle.Foreground=$ink
 $w.Resources['Panel']=[Windows.Media.BrushConverter]::new().ConvertFromString($panel)
 $w.Resources['Surface']=[Windows.Media.BrushConverter]::new().ConvertFromString($surface)
 # Landscape uses the selected palette, including custom highlights.
 $baseColor=[Windows.Media.ColorConverter]::ConvertFromString($bg)
 $accentColor=[Windows.Media.ColorConverter]::ConvertFromString($accent)
 $shadow=[Windows.Media.ColorConverter]::ConvertFromString('#101C26')
 $sceneBase=if($light){Mix-ThemeColor $shadow $accentColor .14}else{Mix-ThemeColor $baseColor $shadow .28}
 $glow=Mix-ThemeColor $accentColor ([Windows.Media.Colors]::White) .44
 $w.Resources['SkyTop']=Mix-ThemeColor $baseColor $accentColor .12 0
 $w.Resources['SkyShade']=Mix-ThemeColor $baseColor $accentColor .18 55
 $w.Resources['SkyHorizon']=Mix-ThemeColor $baseColor $accentColor .45 155
 $w.Resources['SkyGlow']=Mix-ThemeColor $glow $baseColor .10 219
 foreach($entry in @(
  @('SceneFar',.50),@('SceneMiddle',.32),@('SceneRidge',.18),@('SceneLake',.57),
  @('SceneTreeFar',.23),@('SceneTreeMid',.11),@('SceneTreeNear',.025))){
  $w.Resources[$entry[0]]=[Windows.Media.SolidColorBrush]::new((Mix-ThemeColor $sceneBase $accentColor $entry[1]))
 }
 $w.Resources['ScenePeak']=[Windows.Media.SolidColorBrush]::new((Mix-ThemeColor $glow $accentColor .08))
 $w.Resources['SceneRipple']=[Windows.Media.SolidColorBrush]::new((Mix-ThemeColor $glow $sceneBase .15 160))
}
$fieldsMap.CalendarTheme.Add_SelectionChanged({paint ([string]$fieldsMap.Theme.SelectedItem) $fieldsMap.Accent.Text})
$fieldsMap.Theme.Add_SelectionChanged({paint ([string]$fieldsMap.Theme.SelectedItem) $fieldsMap.Accent.Text})
$fieldsMap.Accent.Add_TextChanged({paint ([string]$fieldsMap.Theme.SelectedItem) $fieldsMap.Accent.Text})
Add-Type -ReferencedAssemblies @('System.dll','System.Core.dll','System.Xaml.dll',[Windows.DependencyObject].Assembly.Location,[Windows.Media.Imaging.BitmapImage].Assembly.Location) -TypeDefinition @'
using System.ComponentModel;
using System.Windows.Media.Imaging;
// The watcher never touches WPF objects. Coalesce bursts into one refresh
// on the dispatcher and keep a periodic scan for missed events.
public sealed class GoopLibraryWatch : System.IDisposable {
    readonly System.IO.FileSystemWatcher watcher;
    int dirty;
    public GoopLibraryWatch(string folder) {
        watcher = new System.IO.FileSystemWatcher(folder,"*.mp4");
        watcher.NotifyFilter = System.IO.NotifyFilters.FileName | System.IO.NotifyFilters.LastWrite | System.IO.NotifyFilters.Size;
        watcher.Created += Mark;
        watcher.Changed += Mark;
        watcher.Deleted += Mark;
        watcher.Renamed += Mark;
        watcher.Error += delegate { System.Threading.Interlocked.Exchange(ref dirty, 1); };
        try { watcher.EnableRaisingEvents = true; } catch { watcher.Dispose(); throw; }
    }
    void Mark(object sender, System.IO.FileSystemEventArgs e) {
        System.Threading.Interlocked.Exchange(ref dirty, 1);
    }
    public bool TakeChanges() { return System.Threading.Interlocked.Exchange(ref dirty, 0) != 0; }
    public void Dispose() { watcher.Dispose(); }
}
public sealed class GoopReplayLog {
    readonly byte[] data=new byte[16384];
    private static readonly string[] Empty = new string[0];
    private long offset;
    private readonly System.Collections.Generic.List<byte> partial = new System.Collections.Generic.List<byte>();
    public string[] Read(string path) {
        System.Collections.Generic.List<string> output = null;
        try {
            using (var f = new System.IO.FileStream(path,System.IO.FileMode.Open,System.IO.FileAccess.Read,System.IO.FileShare.ReadWrite|System.IO.FileShare.Delete)) {
                if (f.Length < offset) { offset=0; partial.Clear(); }
                f.Position=offset;
                if(f.Length==offset) return Empty;
                output = new System.Collections.Generic.List<string>();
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
        return output == null ? Empty : output.ToArray();
    }
}
public static class GoopMediaHelpers {
    // Only transient preview decodes use this path. Each cancellation is
    // registered on the process it started, never on the recorder or exports.
    public static bool DecodePreview(string ffmpeg, string[] args, System.Threading.CancellationToken cancel) {
        if (cancel.IsCancellationRequested) return false;
        foreach (string arg in args)
            if (arg.IndexOf('"') >= 0 || arg.EndsWith("\\"))
                throw new System.ArgumentException("Invalid preview argument.");
        using (var job = new System.Diagnostics.Process()) {
            job.StartInfo = new System.Diagnostics.ProcessStartInfo(ffmpeg,
                "-hide_banner -loglevel quiet -nostdin -y -threads 1 -filter_threads 1 \"" +
                string.Join("\" \"", args) + "\"") {
                UseShellExecute = false, CreateNoWindow = true
            };
            job.Start();
            using (cancel.Register(delegate {
                try { if (!job.HasExited) job.Kill(); }
                catch (System.InvalidOperationException) { }
                catch (Win32Exception) { }
            })) {
                job.WaitForExit();
                return !cancel.IsCancellationRequested && job.ExitCode == 0;
            }
        }
    }

    // WPF keeps the same 1,280 samples and peak envelope in both views.
    // Build each frozen geometry once rather than boxing thousands of points.
    public static void MergePeaks(int[] combined, int[] track) {
        if (track == null || track.Length == 0) return;
        for (int i=0; i<combined.Length; i++) {
            int index = i * (track.Length - 1) / (combined.Length - 1);
            combined[i] = System.Math.Max(combined[i], track[index]);
        }
    }
    public static System.Windows.Media.PointCollection WavePoints(int[] peaks, bool full) {
        var points = new System.Windows.Media.PointCollection(peaks.Length * 2);
        double center = full ? 26 : 12;
        double amplitude = full ? 24 : 11;
        double floor = full ? .6 : .85;
        for (int i=0; i<peaks.Length; i++) {
            double h = System.Math.Max(floor, amplitude * System.Math.Sqrt(System.Math.Min(1.0, peaks[i]/32768.0)));
            points.Add(new System.Windows.Point(i, center - h));
        }
        for (int i=peaks.Length-1; i>=0; i--)
            points.Add(new System.Windows.Point(i, 2 * center - points[i].Y));
        points.Freeze();
        return points;
    }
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
    // A row owns the path, not a decoded texture. WPF's visible images keep
    // their sources alive. Recycled items can be collected even in a huge list.
    private System.WeakReference thumb;
    public string PreviewPath { get; private set; }
    public bool HasDecodedPreview { get { return thumb != null && thumb.IsAlive; } }
    public void RefreshPreview(bool force) {
        string custom = Jpg + ".custom.jpg";
        string path = System.IO.File.Exists(custom) ? custom : (System.IO.File.Exists(Jpg) ? Jpg : null);
        if (!force && path == PreviewPath) return;
        PreviewPath = path;
        thumb = null;
        Changed("Thumb");
    }
    public object Thumb {
        get {
            if (PreviewPath == null) return null;
            object existing = thumb == null ? null : thumb.Target;
            if (existing != null) return existing;
            try {
                var bitmap = new BitmapImage();
                using (var file = System.IO.File.OpenRead(PreviewPath)) {
                    bitmap.BeginInit();
                    bitmap.CacheOption = BitmapCacheOption.OnLoad;
                    bitmap.StreamSource = file;
                    bitmap.EndInit();
                }
                bitmap.Freeze();
                thumb = new System.WeakReference(bitmap);
                return bitmap;
            } catch (System.IO.IOException) { return null; }
              catch (System.UnauthorizedAccessException) { return null; }
              catch (System.NotSupportedException) { return null; }
              catch (System.FormatException) { return null; }
              catch (System.Runtime.InteropServices.COMException) { return null; }
        }
    }
    private string detail;
    public string Detail {get{return detail;} set{detail=value; Changed("Detail");}}
    public event PropertyChangedEventHandler PropertyChanged;
    private void Changed(string name) { var h=PropertyChanged; if(h!=null) h(this,new PropertyChangedEventArgs(name)); }
}
'@
$cacheDir=Join-Path $libraryState 'previews-v3'
[void][IO.Directory]::CreateDirectory($cacheDir)
$pending=New-Object System.Collections.Queue
$known=@{}
$urgentPreviews=New-Object System.Collections.Queue
$previewWorker={
 param($file,$jpg,$secondsFile)
 $ErrorActionPreference='Continue'
 # Publish the first keyframe before probing metadata. No accurate seek
 # through a second of high-FPS frames, even for long recordings.
 if(![IO.File]::Exists($jpg) -and ![IO.File]::Exists($jpg+'.custom.jpg')){
  $tmp=$jpg+'.tmp.jpg'
  try{
   foreach($skip in 'nokey','default'){
    & ffmpeg.exe -nostdin -loglevel error -y -threads 1 -skip_frame $skip -i $file -map 0:v:0 -an -frames:v 1 -vf 'scale=320:-2:flags=fast_bilinear' -threads 1 -f image2 $tmp 2>$null
    if($LASTEXITCODE -eq 0 -and [IO.File]::Exists($tmp) -and (Get-Item -LiteralPath $tmp).Length){
     Move-Item -LiteralPath $tmp -Destination $jpg -Force
     break
    }
   }
  }finally{Remove-Item -LiteralPath $tmp -ErrorAction SilentlyContinue}
 }
 if([IO.File]::Exists($secondsFile) -and [IO.File]::Exists($secondsFile+'.fps') -and [IO.File]::Exists($secondsFile+'.tracks')){return}
 $raw=& ffprobe.exe -v error -show_entries 'format=duration:stream=codec_type,avg_frame_rate:stream_tags=handler_name' -of json $file 2>$null
 if($LASTEXITCODE -ne 0){return}
 $probe=($raw -join [Environment]::NewLine)|ConvertFrom-Json
 $video=$probe.streams|Where-Object codec_type -eq 'video'|Select-Object -First 1
 if($video.avg_frame_rate){[IO.File]::WriteAllText(($secondsFile+'.fps'),[string]$video.avg_frame_rate)}
 if($probe.format.duration){[IO.File]::WriteAllText($secondsFile,[string]$probe.format.duration)}
 # Stem indexes are relative to audio streams only.
 $probe.streams=@($probe.streams|Where-Object codec_type -eq 'audio')
 [IO.File]::WriteAllText(($secondsFile+'.tracks'),($probe|ConvertTo-Json -Depth 6 -Compress))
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
function updatePreview($row,[switch]$ReloadImage){
 if($row -is [GoopClipRow]){$row.RefreshPreview([bool]$ReloadImage)}
 else{$row.Thumb=readPreview $row.Jpg}
 if([IO.File]::Exists($row.SecondsFile)){
 $n=0.0
 if([double]::TryParse([IO.File]::ReadAllText($row.SecondsFile),[Globalization.NumberStyles]::Float,[Globalization.CultureInfo]::InvariantCulture,[ref]$n)){
 if($row -is [GoopClipRow]){$row.DurationSeconds=$n}
 $row.Detail=('{0}   {1}:{2:00}' -f $row.Clock,[math]::Floor($n/60),([int][math]::Floor($n)%60))
 }}
}
function Sync-PreviewTimer {
 if(!$previewTimer){return}
 $previewTimer.IsEnabled=[bool]($script:frameTask -or ($script:framePending -and $w.IsVisible -and $w.WindowState -ne 'Minimized') -or $script:worker -or $urgentPreviews.Count -or ($pending.Count -and $w.IsVisible -and $w.WindowState -ne 'Minimized'))
 if(!$previewTimer.IsEnabled -and $script:previewPool){
  $script:previewPool.Dispose()
  $script:previewPool=$null
 }
}
function pumpPreviews {
 if($script:worker){
 if(!$script:async.IsCompleted){
  if($script:inFlight -is [GoopClipRow]){
   if(!$script:inFlight.PreviewPath -and [IO.File]::Exists($script:inFlight.Jpg)){$script:inFlight.RefreshPreview($false)}
  }elseif(!$script:inFlight.Thumb -and [IO.File]::Exists($script:inFlight.Jpg)){$script:inFlight.Thumb=readPreview $script:inFlight.Jpg}
  return
 }
 try{$null=$script:worker.EndInvoke($script:async)}catch{}finally{$script:worker.Dispose();$script:worker=$null;$script:async=$null}
 updatePreview $script:inFlight
 if($prefs.LibrarySort -in 'Longest first','Shortest first'){$script:signature=$null}
 if($script:inFlight.FullName -eq $script:exported){$ExportPreview.Source=$script:inFlight.Thumb}
 if($Library.SelectedItem.FullName -eq $script:inFlight.FullName){updateMixer $Library.SelectedItem}
 $script:inFlight=$null

 }
 if($script:quit){return}
 $queue=if($urgentPreviews.Count){,$urgentPreviews}else{,$pending}
 if(!$urgentPreviews.Count -and (!$w.IsVisible -or $w.WindowState -eq 'Minimized')){return}
 while($queue.Count -gt 0 -and ![IO.File]::Exists($queue.Peek().FullName)){[void]$queue.Dequeue()}
 if($queue.Count -gt 0){
 $script:inFlight=$queue.Dequeue()
 if(!$script:previewPool -and $queue.Count -gt 0){
  $script:previewPool=[System.Management.Automation.Runspaces.RunspaceFactory]::CreateRunspacePool(1,1)
  $script:previewPool.Open()
 }
 $script:worker=[PowerShell]::Create()
 if($script:previewPool){$script:worker.RunspacePool=$script:previewPool}
 $null=$script:worker.AddScript($previewWorker.ToString(),$true).AddArgument($inFlight.FullName).AddArgument($inFlight.Jpg).AddArgument($inFlight.SecondsFile)
 $script:async=$worker.BeginInvoke()
 }
}
function cacheClipRow($f,[string]$key,[switch]$urgent){
 $hash=[Security.Cryptography.SHA256]::Create()
 try{$id=[BitConverter]::ToString($hash.ComputeHash([Text.Encoding]::UTF8.GetBytes($key))).Replace('-','')}finally{$hash.Dispose()}
 $game=$f.BaseName -replace '-clip-\d+-\d+.*$','' -replace '^clip-\d+-\d+.*$','Gameplay'
 $game=audioDisplayName $game 'Gameplay'
 $gameKey=$game
 if($f.BaseName -match '-trim-[a-f0-9]+$'){$game+=' (trim)'}
 $clock=$f.LastWriteTime.ToString('t')
 $row=New-Object GoopClipRow
 $row.FullName=$f.FullName;$row.Name=$f.Name;$row.BaseName=$f.BaseName;$row.Game=$game;$row.GameKey=$gameKey;$row.Clock=$clock;$row.Detail=$clock;$row.Group=''
 $row.Jpg=Join-Path $cacheDir "$id.jpg";$row.SecondsFile=Join-Path $cacheDir "$id.duration";$row.TracksFile=$row.SecondsFile+'.tracks'
 updatePreview $row
 $known[$key]=$row
 if(!$row.PreviewPath -or ![IO.File]::Exists($row.SecondsFile) -or ![IO.File]::Exists($row.TracksFile) -or ![IO.File]::Exists($row.SecondsFile+'.fps')){
  if($urgent){$urgentPreviews.Enqueue($row)}else{$pending.Enqueue($row)}
  if(!$previewTimer.IsEnabled){Sync-PreviewTimer}
 }
}
function warmSavedClip([string]$path){
 # Use the library's spelling of the directory, even for canonical Windows paths.
 $name=[IO.Path]::GetFileName($path)
 if(!$name -or $name -notlike '*.mp4'){return}
 $f=Get-Item -LiteralPath (Join-Path $prefs.Folder $name) -ErrorAction SilentlyContinue
 if(!$f){return}
 $key="$($f.FullName)|$($f.Length)|$($f.LastWriteTimeUtc.Ticks)"
 if(!$known.ContainsKey($key)){cacheClipRow $f $key -urgent}
 pumpPreviews
}
function pollLibrary {
 if($script:watchedFolder -ne $prefs.Folder -or !$script:libraryWatch){
  if($script:libraryWatch){$script:libraryWatch.Dispose();$script:libraryWatch=$null}
  $script:watchedFolder=$prefs.Folder
  if([IO.Directory]::Exists($prefs.Folder)){
   try{$script:libraryWatch=[GoopLibraryWatch]::new($prefs.Folder)}catch{Write-Verbose $_.Exception.Message}
  }
  $script:signature=$null
 }
 if(!$script:signature -or !$script:libraryWatch -or $script:libraryWatch.TakeChanges() -or ([datetime]::UtcNow -ge $script:nextLibraryScan)){refresh}
}
# Reserve space for video when the filmstrip, audio tracks and mixer are all visible.
function Fit-WaveformRows {
 $tracks=$Waveforms.Children.Count
 if(!$tracks){return}
 $budget=[math]::Min(240.0,[math]::Max(64.0,($w.ActualHeight-500)*.65))
 $height=[math]::Max(3.0,[math]::Min(26.0,[math]::Floor($budget/$tracks)-2))
 foreach($lane in $Waveforms.Children){
  $lane.Height=$height
  $lane.Children[1].Visibility=if($height -lt 14){'Collapsed'}else{'Visible'}
 }
}
$LibraryToggle=$w.FindName('LibraryToggle')
function Update-WorkspaceLayout {
 $compactShare=$Drawer.Visibility -eq 'Visible' -and $w.ActualWidth -lt 1130
 $hideLibrary=$script:isFullscreen -or $compactShare -or $prefs.LibraryHidden -eq 'On'
 $LibraryToggle.IsEnabled=!$compactShare
 $LibraryToggle.ToolTip=if($hideLibrary){'Show library'}else{'Hide library'}
 $LibraryToggle.Tag=if($hideLibrary){'M2,3 H22 V21 H2 Z M9,3 V21 M14,8 L18,12 14,16'}else{'M2,3 H22 V21 H2 Z M9,3 V21 M18,8 L14,12 18,16'}
 $LibraryPane.Visibility=if($hideLibrary){'Collapsed'}else{'Visible'}
 $Workspace.ColumnDefinitions[0].Width=[Windows.GridLength]::new($(if($hideLibrary){0}else{286}))
 $EditorPane.Margin=if($hideLibrary){[Windows.Thickness]::new(0)}else{[Windows.Thickness]::new(16,0,0,0)}
 $MixerBody.MaxHeight=[math]::Max(60.0,[math]::Min(148.0,$w.ActualHeight-620))
 $short=$w.ActualHeight -lt 660
 if(!$script:isFullscreen){
  $RootLayout.Margin=if($short){[Windows.Thickness]::new(12,9,12,9)}else{[Windows.Thickness]::new(16)}
 }
 $TopBar.Margin=if($short){[Windows.Thickness]::new(3,0,2,7)}else{[Windows.Thickness]::new(3,0,2,15)}
 $ClipHeading.Margin=if($short){[Windows.Thickness]::new(1,1,0,4)}else{[Windows.Thickness]::new(1,1,0,10)}
 $Filmstrip.Height=if($short -and !$script:masks.Count){26}else{38}
 Fit-WaveformRows
}
$LibraryToggle.Add_Click({guard {
 $next=$prefs.Clone()
 $next.LibraryHidden=if($prefs.LibraryHidden -eq 'On'){'Off'}else{'On'}
 writeProfile $next
 $prefs.LibraryHidden=$next.LibraryHidden
 Update-WorkspaceLayout
}})
$w.Add_SizeChanged({Update-WorkspaceLayout})
$Drawer.Add_IsVisibleChanged({Update-WorkspaceLayout})
$TransportRow.Add_SizeChanged({
 $narrow=$TransportRow.ActualWidth -lt 575
 $AddBookmark.Padding=$SetThumbnail.Padding=if($narrow){[Windows.Thickness]::new(3,5,3,5)}else{[Windows.Thickness]::new(7,5,7,5)}
 $PlaybackSpeed.Width=if($narrow){70}else{77}
 [Windows.Controls.Grid]::SetRow($EditorTools,$(if($TransportRow.ActualWidth -lt 490){1}else{0}))
})
function Update-LibrarySurface {
 $count=$Library.Items.Count
 $ClipCount.Text=[string]$count
 $LibraryEmpty.Visibility=if($count){'Collapsed'}else{'Visible'}
 $EmptyStage.Visibility=$LibraryEmpty.Visibility
 $ControlDeck.Visibility=if($count){'Visible'}else{'Collapsed'}
 $VideoShell.Visibility=$ControlDeck.Visibility
 if(!$script:isFullscreen){$ClipHeading.Visibility=$ControlDeck.Visibility}
 $SortHint.Visibility=if($FilterOptions.Visibility -eq 'Visible'){'Collapsed'}else{'Visible'}
 $FavoritesFilter.SetResourceReference([Windows.Controls.Control]::BackgroundProperty,$(if($script:favoritesOnly){'Wash'}else{'Surface'}))
 $GameFilter.SetResourceReference([Windows.Controls.Control]::BackgroundProperty,$(if($script:selectedGame -ne 'All games'){'Wash'}else{'Surface'}))
 $FilterToggle.SetResourceReference([Windows.Controls.Control]::BackgroundProperty,$(if($FilterOptions.Visibility -eq 'Visible' -or $TagFilter.SelectedItem -and $TagFilter.SelectedItem -ne 'All tags'){'Wash'}else{'Panel'}))
 if($count){return}
 $EmptyAction.Visibility='Visible'
 if($script:known.Count -or $ClipSearch.Text.Trim() -or $script:favoritesOnly){
  $LibraryEmpty.Text='No matching clips'
  $EmptyHeading.Text='No highlights found'
  $EmptyHint.Text='Clear the search and filters to see your full library.'
  $EmptyAction.Content='Clear filters'
  $EmptyAction.Tag=$FilterToggle.Tag
 }else{
  $LibraryEmpty.Text='No clips yet'
  $EmptyAction.Tag=$Toggle.Tag
  if($script:rec){
   $EmptyHeading.Text='Replay is rolling'
   $EmptyHint.Text="Press $($script:livePrefs.Hotkey) to save a clip. It will appear in your library."
   $EmptyAction.Visibility='Collapsed'
  }else{
   $EmptyHeading.Text='Ready for your first highlight?'
   $EmptyHint.Text="Start replay, then press $($prefs.Hotkey) to save a clip."
   $EmptyAction.Content='Start replay'
  }
 }
}
$FilterToggle.Add_Click({
 $FilterOptions.Visibility=if($FilterOptions.Visibility -eq 'Visible'){'Collapsed'}else{'Visible'}
 Update-LibrarySurface
})
$EmptyAction.Add_Click({guard {
 if($EmptyAction.Content -eq 'Clear filters'){
  $ClipSearch.Clear();$script:selectedGame='All games';$script:favoritesOnly=$false
  $FavoritesFilter.Content=([string][char]0x2606+' Show favorites')
  $TagFilter.SelectedItem='All tags';$script:signature=$null;refresh
 }elseif(!$script:rec -and $Toggle.IsEnabled){startReplay}
}})
function refresh {
 if((!$w.IsVisible -or $w.WindowState -eq 'Minimized') -and !$SmokeTest){$script:signature=$null;return}
 $script:nextLibraryScan=[datetime]::UtcNow.AddSeconds(60)
 $prev=$Library.SelectedItem.FullName
 $previousPaths=@($Library.SelectedItems|ForEach-Object {$_.FullName})
 $items=@(Get-ChildItem -LiteralPath $prefs.Folder -Filter '*.mp4' -File -ErrorAction SilentlyContinue|Where-Object {$_.Name -notlike '*.tmp.mp4'}|Sort-Object LastWriteTime -Descending)
 $keys=@(foreach($f in $items){"$($f.FullName)|$($f.Length)|$($f.LastWriteTimeUtc.Ticks)"})
 $sig=(([datetime]::Today).Ticks.ToString()+'|'+($keys -join '|'))
 if($sig -eq $script:signature){return}
 $nextKnown=@{}
 $rows=@(foreach($f in $items){
 $key="$($f.FullName)|$($f.Length)|$($f.LastWriteTimeUtc.Ticks)"
 if(!$known.ContainsKey($key)){cacheClipRow $f $key}
 $row=$known[$key];$nextKnown[$key]=$row;$row.FileBytes=$f.Length;$row.Modified=$f.LastWriteTime
 $meta=$script:clipMetadata[$f.FullName]
 $row.Favorite=($null -ne $meta -and [bool]$meta.Favorite)
 $title=if($meta -and $meta.Title){[string]$meta.Title}else{$row.Game}
 $row.SortTitle=$title;$row.Tags=if($meta -and $meta.PSObject.Properties['Tags']){(@($meta.Tags) -join ', ')}else{''}
 $row.Subtitle=(@(if($meta -and $meta.Title){$row.GameKey};if($row.Tags){$row.Tags}) -join ' | ')
 $row.Title=if($row.Favorite){[string][char]0x2605+' '+$title}else{$title}
 $row.Group=if($f.LastWriteTime.Date -eq [datetime]::Today){'Today'}elseif($f.LastWriteTime.Date -eq [datetime]::Today.AddDays(-1)){'Yesterday'}else{$f.LastWriteTime.ToString('MMM d, yyyy')}
 $row
 })
 $script:known=$nextKnown
 $script:signature=$sig
 $games=@('All games')+@($rows|ForEach-Object {$_.GameKey}|Sort-Object -Unique)
 if($games -notcontains $script:selectedGame){$script:selectedGame='All games'}
 $GameFilter.Content=$script:selectedGame
 $menuFilter=New-Object Windows.Controls.ContextMenu
 $menuFilter.SetResourceReference([Windows.Controls.Control]::BackgroundProperty,'Panel')
 $menuFilter.SetResourceReference([Windows.Controls.Control]::ForegroundProperty,'Text')
 foreach($gameName in $games){
   $item=New-Object Windows.Controls.MenuItem
   $item.Header=$gameName;$item.Tag=$gameName;$item.Padding='12,8'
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
 $SortHint.Text=if($tag -ne 'All tags'){"$order  /  $tag"}elseif($order -in 'Newest first','Oldest first'){"$order - grouped by date"}else{$order}
 $script:restoringSelection=$true
 try{$Library.ItemsSource=$rows
 Update-LibrarySurface
 $view=[Windows.Data.CollectionViewSource]::GetDefaultView($rows)
 if($view){$view.GroupDescriptions.Clear();if($order -in 'Newest first','Oldest first'){$view.GroupDescriptions.Add([Windows.Data.PropertyGroupDescription]::new('Group'))}}
 $chosen=$rows|Where-Object FullName -eq $prev|Select-Object -First 1
 if(!$chosen){$chosen=$rows|Where-Object {$previousPaths -contains $_.FullName}|Select-Object -First 1}
 if($chosen){$Library.SelectedItem=$chosen}elseif($rows.Count){$Library.SelectedIndex=0}else{Stop-ObsoleteStrip;clearFramePreview;$Filmstrip.Children.Clear();$Filmstrip.Visibility='Visible';$script:stripPending=$null;$script:stripRequested=$null;closeLiveMix;$script:activeClip='';$script:mixPending=$null;$Player.Close();setPlaybackState $false;$Player.Source=$null;$ClipTitle.Text='Select a clip';$ClipGame.Text='';$FavoriteClip.IsEnabled=$false;$RenameClip.IsEnabled=$false;$EditTags.IsEnabled=$false;$BookmarkList.IsEnabled=$false;$FavoriteClip.Content=([string][char]0x2606+' Favorite');$Timeline.IsEnabled=$false;$script:length=$script:begin=$script:end=$script:point=0;$script:wavePending=$null;$script:activeWavePeaks=@();$FullWaveShape.Points=New-Object Windows.Media.PointCollection;$Waveforms.Children.Clear();drawTimeline}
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
  writeProfile $saved
 }catch{Write-Warning $_.Exception.Message}
}
$searchDelay=New-Object Windows.Threading.DispatcherTimer
$searchDelay.Interval=[timespan]::FromMilliseconds(160)
$searchDelay.Add_Tick({$searchDelay.Stop();$script:signature=$null;refresh})
$ClipSearch.Add_TextChanged({$searchDelay.Stop();$searchDelay.Start()})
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
 finally{$script:duplicateWorker.Dispose();$script:duplicateWorker=$null;$script:duplicateAsync=$null;$FindDuplicates.IsEnabled=$true;$FindDuplicates.Content='Find duplicates'}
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
function captureHelp([string]$message){
 switch -Regex ($message){
  'storage limit|disk safety|free disk|free space|drive space|512 MB|disk full' {return 'Check free space and Settings > Storage. Free space or shorten replay, then restart.'}
  'hotkey|shortcut' {return 'Shortcut unavailable. Close the app using it or change it in Settings > Shortcuts.'}
  'audio|microphone|WASAPI|loopback' {return 'Audio capture stopped. Reconnect your devices and check Settings > Audio.'}
  'encoder|monitor|capture|ffmpeg' {return 'Capture stopped. Check the monitor and run Settings > Capture > Run capture setup with replay off.'}
  default {return 'Replay stopped unexpectedly. Open Diagnostics for the error and log location.'}
 }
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
     $report+=@(Get-Content -LiteralPath $task.Out -Tail 1000 -ErrorAction SilentlyContinue |
       Where-Object {$_ -match '^(Auto audio|Audio peak|Clip hotkey received)'} | Select-Object -Last 120)
     $report+=@(Get-Content -LiteralPath $task.Err -Tail 200 -ErrorAction SilentlyContinue |
       Where-Object {$_ -match '^(Auto audio|Application audio)'} | Select-Object -Last 20)
     $report|Set-Content -LiteralPath (Join-Path $state 'last-auto-audio.log') -Encoding UTF8
   }catch{}
 }
 if(!$code){Remove-Item -LiteralPath $task.Out,$task.Err -ErrorAction SilentlyContinue}
 $task.Process.Dispose()
 if($code){
  $detail="$($task.Tag) failed. $message (log: $($task.Err))"
  if($task.Tag -eq 'Replay'){$script:failureDetails=$detail;throw (captureHelp $message)}
  throw $detail
 }
}
# Collect only on request, outside the UI thread. Probes briefly use the GPU
# and are skipped while replay or an export is active.
function Get-DiagnosticsSummary {
 $capture=if($script:rec -and $script:diagnosticCapture){$script:diagnosticCapture}else{$prefs}
 $res=if($capture.Height -eq 'native'){'Native'}else{"$($capture.Height)p"}
 $version=if($devPreview){$w.Title}else{"GoopClip $appVersion"}
 "$version | $($capture.CaptureMode) | $res | $($capture.Fps) FPS | $($capture.Mbps) Mbps | $($capture.Encoder) | $($capture.Seconds)s replay | $($capture.AudioMode)"
}
$Diagnostics.Add_Click({guard {
 if($script:diagWorker){return}
 $modal=newThemedDialog 'Diagnostics' 430
 dialogLabel $modal.Panel 'Measure resource usage without changing capture quality, or collect the hardware and capture troubleshooting report.'
 $dialog=$modal.Window
 foreach($choice in 'Measure resources','Hardware & capture report'){
  $button=New-Object Windows.Controls.Button;$button.Content=$choice;$button.Tag=$choice;$button.Margin='2,5';$button.Padding='12,10'
  $button.Add_Click({param($sender,$e) $dialog.Tag=$sender.Tag;$dialog.DialogResult=$true}.GetNewClosure())
  [void]$modal.Panel.Children.Add($button)
 }
 if($dialog.ShowDialog() -ne $true){return}
 if($dialog.Tag -eq 'Measure resources'){Start-ResourceTest}else{Start-HardwareDiagnostics}
}})
function Start-HardwareDiagnostics {
 if($script:diagWorker){return}
 $Diagnostics.IsEnabled=$false;$Diagnostics.Content='Checking...'
 $diagCapture=if($script:rec -and $script:diagnosticCapture){$script:diagnosticCapture}else{$prefs}
 $script:testSummary=Get-DiagnosticsSummary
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
 }).AddArgument($engine).AddArgument($prefs.Folder).AddArgument($PID).AddArgument($(if($script:rec){$script:rec.Process.Id}else{0})).AddArgument([bool]($script:rec -or $script:jobTask)).AddArgument($diagCapture.Encoder).AddArgument($appVersion)
 $script:diagAsync=$script:diagWorker.BeginInvoke()
}
function pumpDiagnostics {
 if($script:resourceRun){Pump-ResourceTest;return}
 if(!$script:diagWorker -or !$script:diagAsync.IsCompleted){return}
 try{
   $report=($script:diagWorker.EndInvoke($script:diagAsync) -join [Environment]::NewLine)
   $report+="`n`nLive capture metrics:`n$($script:replayMetrics)`n$($script:encoderMetrics)"
   $summary=@($script:testSummary)+@($report -split '\r?\n'|Where-Object {$_ -match '^(Windows: |GPU: |RAM: |Clip drive free: |Suggested encoder: |No tested encoder|(?:h264_nvenc|h264_amf|h264_qsv|libx264)\|)'})
   if($script:rec){$summary+=@($script:replayMetrics,$script:encoderMetrics)}
   $report=$script:testSummary+[Environment]::NewLine+$report
   if($script:failureDetails){$report+=[Environment]::NewLine+'Last replay error (local report only): '+$script:failureDetails}
   $report|Set-Content -LiteralPath (Join-Path $state 'diagnostics.log') -Encoding UTF8
   Show-DiagnosticsReport $report ($summary -join [Environment]::NewLine)
 }finally{$script:diagWorker.Dispose();$script:diagWorker=$null;$script:diagAsync=$null;$Diagnostics.IsEnabled=$true;$Diagnostics.Content=''}
}
function Show-DiagnosticsReport([string]$report,[string]$summary){
   # Non-modal report permits stopping replay and repeating diagnostics.
   if($script:diagWindow){$script:diagWindow.Close()}
   $dialog=New-Object Windows.Window
 themeDialog $dialog
   $dialog.Title='GoopClip diagnostics';$dialog.Owner=$w
   $dialog.Width=790;$dialog.Height=520;$dialog.MinWidth=700;$dialog.MinHeight=260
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
   $brief=New-Object Windows.Controls.Button;$brief.Content='Copy test summary';$brief.Padding='16,8';$brief.Margin='4'
   $brief.Tag=$summary
   $brief.ToolTip='Copy hardware, capture settings and performance readings. No file names, device paths or process IDs.'
   $brief.Add_Click({param($sender,$e) try{[Windows.Clipboard]::SetText([string]$sender.Tag);$sender.Content='Summary copied'}catch{$sender.Content='Retry copy'}})
   $measure=New-Object Windows.Controls.Button;$measure.Content='Measure resources';$measure.Padding='12,8';$measure.Margin='4'
   $measure.Add_Click({guard {Start-ResourceTest}})
   [void]$buttons.Children.Add($measure)
   [void]$buttons.Children.Add($brief);[void]$buttons.Children.Add($copy);[void]$buttons.Children.Add($close)
   [void]$layout.Children.Add($buttons);[void]$layout.Children.Add($box)
   $dialog.Content=$layout;$script:diagWindow=$dialog
   $dialog.Add_Closed({$script:diagWindow=$null})
   $dialog.Show()
}
# One short sample of the desktop, its capture engine and all their descendants.
# The worker stays outside the dispatcher and never starts an encoder or stops replay.
$resourceSampler={
 param([int]$uiPid,[int]$settleSeconds=12,[int]$sampleMs=3000,[int]$capturePid=0)
 $ErrorActionPreference='Stop'
 function getSnapshot {
  # Capture can create or retire preview helpers at any moment. Retry a
  # transient enumeration failure, not the recording itself.
  for($attempt=0;$attempt -lt 3;$attempt++){
   try{
    $snapshot=[GoopResourceProbe]::Read($uiPid)
    if(!$snapshot.Has($uiPid)){throw 'Desktop process could not be read.'}
    return $snapshot
   }catch{if($attempt -eq 2){throw};Start-Sleep -Milliseconds 200}
  }
 }
 Start-Sleep -Seconds $settleSeconds
 $first=getSnapshot
 $clock=[Diagnostics.Stopwatch]::StartNew()
 $gpuPeaks=@{};$gpuSamples=0;$gpuMatched=0;$gpuError=''
 $observed=$first
 for($i=0;$i -lt 3;$i++){
  Start-Sleep -Milliseconds ([math]::Max(1,[int]($sampleMs/3)))
  if($i -gt 0){$observed=getSnapshot}
  # GPU counters are optional. A missing class, busy driver or transient
  # counter error cannot invalidate a valid CPU/RAM sample.
  try{
   $engines=@{}
   foreach($counter in @(Get-CimInstance Win32_PerfFormattedData_GPUPerformanceCounters_GPUEngine -OperationTimeoutSec 5 -ErrorAction Stop)){
    if($counter.Name -match '^pid_(\d+)_(luid_.+?_phys_\d+_eng_\d+)_engtype_(.+)$' -and $observed.Has([int]$Matches[1])){
     $key=$Matches[2]+'|'+$Matches[3]
     $engines[$key]+=[double]$counter.UtilizationPercentage
    }
   }
   $gpuSamples++
   if($engines.Count){$gpuMatched++}
   foreach($group in @($engines.GetEnumerator()|Group-Object {($_.Key -split '\|',2)[1]})){
    $value=[math]::Min(100.0,[double]($group.Group|Measure-Object Value -Maximum).Maximum)
    if(!$gpuPeaks.ContainsKey($group.Name) -or $value -gt $gpuPeaks[$group.Name]){$gpuPeaks[$group.Name]=$value}
   }
  }catch{$gpuError=$_.Exception.Message}
 }
 $last=getSnapshot
 $clock.Stop()
 $initial=@{};foreach($r in $first.Readings){$initial[$r.Id]=$r}
 $delta=0.0;$working=0L;$private=0L
 $changed=($first.Readings.Count -ne $last.Readings.Count -or $first.Missing.Count -gt 0 -or $last.Missing.Count -gt 0)
 foreach($r in $last.Readings){
  $working+=$r.Working;$private+=$r.Private
  if($initial.ContainsKey($r.Id) -and $initial[$r.Id].Start -eq $r.Start){
   # Explicit double overload: integer Math.Max rounds away subsecond CPU time.
   $delta+=[math]::Max(0.0,($r.Cpu-$initial[$r.Id].Cpu))
  }else{$changed=$true}
 }
 $cpu=[GoopResourceProbe]::CpuPercent($delta,$clock.Elapsed.TotalSeconds,[Environment]::ProcessorCount)
 $result=('RAM working set {0:N1} MiB | private memory {1:N1} MiB | CPU {2:N2}% | {3} processes | {4:N2}s measured' -f ($working/1MB),($private/1MB),$cpu,$last.Readings.Count,$clock.Elapsed.TotalSeconds)
 if($changed){$result+=' (partial: a process exited, started or could not be read; CPU counts only matching readable processes)'}
 if($capturePid -and (!$first.Has($capturePid) -or !$last.Has($capturePid))){$result+="`nWarning: capture engine not measured throughout this phase; totals are partial."}
 if(!$gpuSamples){$gpuText='GPU engine counters unavailable'}
 elseif(!$gpuMatched){$gpuText="GPU: no matching engine counters ($gpuSamples/3 successful queries)"}
 else{
  $groups=@(foreach($entry in @($gpuPeaks.GetEnumerator()|Where-Object Value -gt 0|Sort-Object Name)){
   '{0} {1:N1}%' -f $entry.Key,$entry.Value
  })
  if($groups.Count){$gpuText="GPU peak busiest physical engine by type ($gpuSamples/3 successful queries): "+($groups -join ' | ')}
  else{$gpuText="GPU: 0% observed in matching counters ($gpuSamples/3 successful queries); activity may be unreported"}
 }
 if($gpuError){$gpuText+="`nGPU counter warning: $gpuError"}
 $result+"`n"+$gpuText
}
function Start-ResourcePhase {
 $phase=$script:resourceRun.Phases[$script:resourceRun.Index]
 if($phase -eq 'Minimized'){$w.WindowState='Minimized'}
 elseif($phase -eq 'Tray'){hideMainWindow}
 $Diagnostics.Content='Measuring...'
 $JobStatus.Text="Measuring GoopClip resources - $phase"
 $script:diagWorker=[PowerShell]::Create()
 [void]$script:diagWorker.AddScript($resourceSampler).AddArgument($PID).AddArgument(12).AddArgument(3000).AddArgument($script:resourceRun.ReplayId)
 $script:diagAsync=$script:diagWorker.BeginInvoke()
}
function Start-ResourceTest {
 if($script:diagWorker -or $script:resourceRun){return}
 if($ManualRecord.Content -ne 'Record' -or $script:jobTask -or $script:recoveryTask -or $script:setupWorker -or ($script:updateWorker -and $script:updateMode -eq 'Install') -or ($script:recordPath -and (Test-Path -LiteralPath $script:recordPath))){throw 'Finish exports, recovery, setup and manual recording before measuring resources.'}
 $running=[bool]$script:rec
 $captureId=if($running){$script:rec.Process.Id}else{0}
 $message=if($running){'Measures replay with the app open, minimized, then in the tray. Allow about one to two minutes; the app will reopen automatically. Keep the same game or desktop scene and do not reopen the app early. Replay stays running.'}else{'Measures the app with replay off (about 15-30 seconds). Afterwards, start replay and run Measure resources again to automatically compare open, minimized and tray usage. No replay buffer will be stopped or cleared.'}
 if((showAppMessage $message 'Measure resource usage' -Confirm) -ne 'Yes'){return}
 if(($running -ne [bool]$script:rec) -or ($script:rec -and $script:rec.Process.Id -ne $captureId)){throw 'Replay changed while confirming. Run the resource test again.'}
 if($script:diagWindow){$script:diagWindow.Close()}
 Pause-EditorForBackground
 $script:resourceRun=[pscustomobject]@{
  ReplayId=$captureId;Index=0;Phases=@(if($running){'Open';'Minimized';'Tray'}else{'Open'})
  Lines=@("Resource test - $(Get-Date -Format s)",(Get-DiagnosticsSummary));Invalid=$false
  WindowState=$w.WindowState
 }
 $Diagnostics.IsEnabled=$false
 Start-ResourcePhase
}
function Complete-ResourceTest([string]$reason=''){
 $run=$script:resourceRun;$script:resourceRun=$null
 $Diagnostics.IsEnabled=$true;$Diagnostics.Content=''
 if($script:quit){return}
 if(!$w.IsVisible -or $w.WindowState -eq 'Minimized'){
  $w.ShowInTaskbar=$true;$w.WindowState=$run.WindowState;$w.Show()
  [void]$w.Activate()
 }
 $report=$run.Lines -join [Environment]::NewLine
 if($reason){$report+="`nTest incomplete: $reason"}
 elseif(!$run.ReplayId){$script:resourceIdleReport=$report}else{$script:resourceReplayReport=$report}
 if($run.ReplayId){
  if($script:resourceIdleReport){$report=$script:resourceIdleReport+"`n`n"+$report}
  else{$report+="`n`nNo replay-off baseline in this session. Stop replay yourself and run Measure resources again if needed."}
 }elseif(!$reason -and $script:resourceReplayReport){$report+="`n`n"+$script:resourceReplayReport}
 $report+="`n`nRAM sums process working sets (shared pages may be counted twice); private memory is committed private bytes. CPU is normalized to the whole machine. GPU readings are peak engine activity across up to three queries per phase, not total GPU utilization. A zero or unavailable counter does not establish that capture is idle. Capture and preview activity may vary."
 $report|Set-Content -LiteralPath (Join-Path $state 'resource-usage.log') -Encoding UTF8
 $JobStatus.Text=if($reason){'Resource test incomplete'}else{'Resource test complete'}
 Show-DiagnosticsReport $report $report
}
function Pump-ResourceTest {
 $run=$script:resourceRun
 if(!$run -or !$script:diagWorker){return}
 $currentId=if($script:rec){$script:rec.Process.Id}else{0}
 $phase=$run.Phases[$run.Index]
 $validWindow=switch($phase){
  'Open' {$w.IsVisible -and $w.WindowState -ne 'Minimized'}
  'Minimized' {$w.IsVisible -and $w.WindowState -eq 'Minimized'}
  'Tray' {!$w.IsVisible}
 }
 if($currentId -ne $run.ReplayId -or !$validWindow -or $script:jobTask -or $ManualRecord.Content -ne 'Record'){$run.Invalid=$true}
 if(!$script:diagAsync.IsCompleted){return}
 $failure=''
 try{
  $sample=$script:diagWorker.EndInvoke($script:diagAsync) -join [Environment]::NewLine
  if(!$sample){
   $details=($script:diagWorker.Streams.Error|ForEach-Object {$_.Exception.Message}) -join '; '
   if(!$details){$details='Worker returned no readings.'}
   throw "$phase resource sample unavailable: $details"
  }
  # A non-terminating error may coexist with useful readings. Keep them and
  # surface the warning instead of turning the whole run into a failure.
  if($script:diagWorker.Streams.Error.Count){
   $sample+="`nCounter warning: "+(($script:diagWorker.Streams.Error|ForEach-Object {$_.Exception.Message}) -join '; ')
  }
 }catch{$failure="$phase - $($_.Exception.Message)"}
 finally{$script:diagWorker.Dispose();$script:diagWorker=$null;$script:diagAsync=$null}
 if($run.Invalid){Complete-ResourceTest 'Replay, window state or background workload changed during the sample. Please retry.';return}
 if($failure){Complete-ResourceTest $failure;return}
 $mode=if($run.ReplayId){'Replay on'}else{'Replay off'}
 $run.Lines+=("`n$mode / $phase`n"+$sample)
 $run.Index++
 if($run.Index -ge $run.Phases.Count){Complete-ResourceTest}else{Start-ResourcePhase}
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
 if($script:queuedUpdate -or $script:updatePromptOpen){throw 'An update is pending. Finish or defer the update before starting replay.'}
 if($script:setupWorker -or $script:setupDialog){throw 'Wait for the capture setup check to finish.'}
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
 $script:activeCaptureSeconds=$capture.Seconds;$script:diagnosticCapture=$capture.Clone()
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
     if(!$apps.Count -or  $apps.Count -gt 16){throw 'Choose 1 to 16 running audio applications.'}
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
 $script:trayIdle.Restart()
 $script:rec=launch $engine @('replay',$prefs.Folder,$capture.Height,$capture.Fps,$capture.Mbps,$capture.Seconds,$prefs.Hotkey,$capture.Monitor) 'Replay'
 Sync-ReplayEventTimer
 $script:recordSession=$null;$script:encoderMetrics=$null;$script:replayMetrics=$null;$script:seenSources=@{}
 $script:replayStartedAt=[datetime]::Now;$script:replayLog=New-Object GoopReplayLog;$tray.Text='GoopClip - Starting replay';$Toggle.Content='Stop replay';$Status.Text="Starting replay  |  $($prefs.Hotkey) saves a clip"
 $script:livePrefs=$prefs.Clone()
 $script:liveProfiles=$script:profileRevision
 Update-LibrarySurface
 $script:deferCapture=$false
 Update-CaptureNotice
}
function Test-CaptureChanges($active,$saved){
 foreach($key in ($profileFields + @('Folder','CaptureMode','Hotkey','RecordHotkey','ScreenshotHotkey','PostRoll','ExtraHotkeys','StorageGB','GameApps','ProfileMode'))){
  if($active[$key] -ne $saved[$key]){return $true}
 }
 return $false
}
function Update-CaptureNotice([switch]$Edited){
 if($Edited){$script:deferCapture=$false}
 if(!$script:rec -or $script:deferCapture -or $script:restartCapture -or !((Test-CaptureChanges $script:livePrefs $prefs) -or $script:liveProfiles -ne $script:profileRevision)){
  $SettingsLock.Visibility='Collapsed';return
 }
 $busy=$ManualRecord.Content -ne 'Record' -or !$Toggle.IsEnabled
 $ApplyCapture.IsEnabled=!$busy
 $CaptureNotice.Text=if($busy){'Capture settings saved. Finish recording before restarting replay.'}else{'Restart replay to apply saved changes? Unsaved replay footage will be cleared.'}
 $SettingsLock.Visibility='Visible'
}
$LaterCapture.Add_Click({$script:deferCapture=$true;Update-CaptureNotice;$settingsSaveStatus.Text='Capture changes saved for the next replay start'})
$ApplyCapture.Add_Click({guard {
 if(!(flushSettingsSave) -or !$script:rec){return}
 pumpReplayEvents
 Update-CaptureNotice
 if(!$ApplyCapture.IsEnabled -or $SettingsLock.Visibility -ne 'Visible' -or $script:queuedUpdate -or $script:quit -or $script:diagWorker -or $script:recoveryTask -or (Test-Path -LiteralPath $script:recordPath)){return}
 stopReplay
 $script:restartCapture=$true
 $SettingsLock.Visibility='Collapsed'
}})
function stopReplay {$script:manualStopped=$true;$script:replayRetryAt=$null;if($script:rec){[IO.File]::WriteAllText($script:stopPath,'stop');$Status.Text='Stopping replay and finishing saves';$Toggle.IsEnabled=$false}}
$Toggle.Add_Click({guard {if($script:rec){stopReplay}else{startReplay}}})
function toggleManualRecording {
 if(!$script:rec){startReplay}
 if(!$script:rec -or !$Toggle.IsEnabled){return}
 if($script:recordPath -and !(Test-Path -LiteralPath $script:recordPath)){[IO.File]::WriteAllText($script:recordPath,'toggle')}
}
$ManualRecord.Add_Click({guard {toggleManualRecording}})
function applyStartup {
 if($devPreview){return}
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
 if($SmokeTest){return}
 $script:settingsDirty=$true;$settingsSaveStatus.Text='Saving settings...';$settingsSaveTimer.Stop();$settingsSaveTimer.Start()
}
function flushSettingsSave {
 $settingsSaveTimer.Stop()
 if(!$script:settingsDirty){return $true}
 try{
  $oldStartup=$prefs.Startup;$oldAuto=$prefs.ReplayAuto;$oldGames=$prefs.GameApps;$oldFolder=$prefs.Folder;$oldCleanup=$prefs.Cleanup
  if($oldCleanup -ne 'On' -and $fieldsMap.Cleanup.SelectedItem -eq 'On'){
   if((showAppMessage 'Enable automatic recycling of old non-favorited clips? This runs only when replay is stopped. Recordings, exports and recovery files are excluded.' 'Automatic cleanup' -Confirm) -ne 'Yes'){$fieldsMap.Cleanup.SelectedItem='Off'}
  }
  $priorCapture=$prefs.Clone()
  saveSettings
  Update-CaptureNotice -Edited:(Test-CaptureChanges $priorCapture $prefs)
  applyHoverHelp
  Sync-ReplayEventTimer
  if($oldStartup -ne $prefs.Startup){applyStartup}
  if($oldAuto -ne $prefs.ReplayAuto -or $oldGames -ne $prefs.GameApps){$script:manualStopped=$false;$script:autoLaunchDone=$false;$script:autoGameAttempted=$false}
  paint
  Update-LibrarySurface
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
$Cursor.RenderTransform=[Windows.Media.TranslateTransform]::new()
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
$script:keeps=@()
$script:masks=@()
$script:mutes=@()
$script:audioRangeMuted=$false
$script:primaryRangeId=1
$script:rangeColorActive=$false
# Separate cool and warm palettes; never derive a pair's color from its
# position in the list. Labels distinguish later pairs if colors repeat.
function New-RangePalette($hexes,[bool]$dark){
 foreach($hex in $hexes){
  $color=[Windows.Media.ColorConverter]::ConvertFromString($hex)
  $brush=[Windows.Media.SolidColorBrush]::new($color);$brush.Freeze()
  $alpha=if($dark){[byte]166}else{[byte]65}
  $tint=[Windows.Media.SolidColorBrush]::new([Windows.Media.Color]::FromArgb($alpha,$color.R,$color.G,$color.B));$tint.Freeze()
  [pscustomobject]@{Brush=$brush;Tint=$tint}
 }
}
$script:keepPalette=@(New-RangePalette @('#5EEAD4','#60A5FA','#A78BFA','#86EFAC','#818CF8','#67E8F9','#34D399','#C4B5FD') $false)
$script:maskPalette=@(New-RangePalette @('#FB923C','#FDE047','#F472B6','#F87171','#FDBA74','#F9A8D4','#FBBF24','#FDA4AF') $true)
$script:mutePalette=@(New-RangePalette @('#D8B4FE','#E879F9','#F0ABFC','#F5D0FE','#C084FC','#E9D5FF','#DB9FFF','#D946EF') $true)
function Get-RangeItems([string]$type){
 switch($type){'mask' {$script:masks} 'mute' {$script:mutes} default {Get-Keeps}}
}
function Get-FreeRangeId([string]$type){
 $used=@(Get-RangeItems $type|ForEach-Object {$_.Id})
 $id=1
 while($used -contains $id){$id++}
 $id
}
function Get-RangeNumber([string]$type,[int]$id){
 $number=0
 foreach($r in @(Get-RangeItems $type)){
  $number++
  if($r.Id -eq $id){return $number}
 }
 return 1
}
function Get-RangeStyle([string]$type,[int]$id){
 $palette=switch($type){'mask' {$script:maskPalette} 'mute' {$script:mutePalette} default {$script:keepPalette}}
 $name=switch($type){'mask' {'Black'} 'mute' {'Mute'} default {'Trim'}}
 $short=switch($type){'mask' {'B'} 'mute' {'M'} default {'T'}}
 $number=Get-RangeNumber $type $id
 $item=$palette[([math]::Max(1,$id)-1)%$palette.Count]
 [pscustomobject]@{Brush=$item.Brush;Tint=$item.Tint;Label="$name $number";Short="$short$number"}
}
function Initialize-RangeIds {
 # Synthetic fixtures may not have color IDs. Allocate unused ones only.
 foreach($type in 'keep','mask','mute'){
  $items=switch($type){'mask' {$script:masks} 'mute' {$script:mutes} default {$script:keeps}}
  foreach($r in $items){
   if(!$r.Id){$r|Add-Member -NotePropertyName Id -NotePropertyValue (Get-FreeRangeId $type) -Force}
  }
 }
}
function Add-RangeLabel($style,[double]$a,[double]$b,[double]$top,[double]$height){
 if($b-$a -lt 42 -or $height -lt 14){return}
 $badge=New-Object Windows.Controls.Border
 $badge.IsHitTestVisible=$false;$badge.Background=$style.Brush;$badge.CornerRadius='3';$badge.Height=14
 $badge.MaxWidth=$b-$a-16;$badge.Padding='4,0'
 $label=New-Object Windows.Controls.TextBlock
 $label.Text=if($b-$a -ge 76){$style.Label}else{$style.Short}
 $label.Foreground=[Windows.Media.Brushes]::Black;$label.FontSize=10;$label.FontWeight='SemiBold'
 $label.VerticalAlignment='Center';$label.HorizontalAlignment='Center';$label.TextTrimming='CharacterEllipsis'
 $badge.Child=$label;$badge.Tag=$style.Label
 [Windows.Controls.Canvas]::SetLeft($badge,$a+8)
 [Windows.Controls.Canvas]::SetTop($badge,($top+[math]::Max(0.0,($height-14)/2)))
 [void]$editLayer.Children.Add($badge)
}
$editLayer=$w.FindName('EditLayer')
$blackPreview=$w.FindName('BlackPreview')
function Get-Keeps {
 [pscustomobject]@{A=$script:begin;B=$script:end;Id=$script:primaryRangeId}
 foreach($r in $script:keeps){$r}
}
function Copy-Ranges($items){
 foreach($r in $items){[pscustomobject]@{A=[double]$r.A;B=[double]$r.B;Id=[int]$r.Id}}
}
function Get-EditLength {
 $len=$script:end-$script:begin
 foreach($r in $script:keeps){$len+=($r.B-$r.A)}
 return $len
}
function Invalidate-Edit {
 $script:exported=$null;$Drag.Visibility='Collapsed';$ExportPreview.Source=$null
 $script:editRevision++
 if($script:exportOriginal){setExportPreset 'Original'}
}
function Paint-Ranges([double]$scale,[double]$height,[double]$videoHeight=$Filmstrip.Height){
 Initialize-RangeIds
 $editLayer.Children.Clear()
 $multi=$script:keeps.Count -or $script:masks.Count -or $script:primaryRangeId -ne 1
 $videoHeight=[math]::Min($height,$videoHeight)
 $laneHeight=if($script:masks.Count){$videoHeight*.5}else{$videoHeight}
 if($multi){
  $script:rangeColorActive=$true
  $primary=Get-RangeStyle 'keep' $script:primaryRangeId
  $InHandle.Background=$primary.Brush;$OutHandle.Background=$primary.Brush
  $InHandle.ToolTip="$($primary.Label) start";$OutHandle.ToolTip="$($primary.Label) end"
  $Selection.BorderBrush=$primary.Brush;$Selection.Background=$primary.Tint
  if($script:length -gt 0){Add-RangeLabel $primary (7+$scale*$script:begin) (7+$scale*$script:end) 0 $laneHeight}
 }elseif($script:rangeColorActive){
  $script:rangeColorActive=$false
  $InHandle.SetResourceReference([Windows.Controls.Border]::BackgroundProperty,'Accent')
  $OutHandle.SetResourceReference([Windows.Controls.Border]::BackgroundProperty,'Accent')
  $Selection.SetResourceReference([Windows.Controls.Border]::BorderBrushProperty,'Accent')
  $Selection.SetResourceReference([Windows.Controls.Border]::BackgroundProperty,'Wash')
  $InHandle.ToolTip='Trim start';$OutHandle.ToolTip='Trim end'
 }
 $Selection.Height=$laneHeight
 $InHandle.Height=$OutHandle.Height=$laneHeight
 foreach($type in 'keep','mask','mute'){
  $items=switch($type){'mask' {$script:masks} 'mute' {$script:mutes} default {$script:keeps}}
  $top=switch($type){'mask' {$laneHeight} 'mute' {$videoHeight} default {0.0}}
  $bandHeight=if($type -eq 'mute'){[math]::Max(0.0,$height-$videoHeight)}else{$laneHeight}
  foreach($r in $items){
   $style=Get-RangeStyle $type $r.Id
   $a=7+$scale*$r.A;$b=7+$scale*$r.B
   $fill=New-Object Windows.Controls.Border
   $fill.IsHitTestVisible=$false;$fill.Height=$bandHeight;$fill.Width=[math]::Max(0.0,$b-$a)
   $fill.Background=$style.Tint;$fill.BorderBrush=$style.Brush;$fill.BorderThickness='1';$fill.CornerRadius='2'
   [Windows.Controls.Canvas]::SetTop($fill,$top)
   [Windows.Controls.Canvas]::SetLeft($fill,$a);[void]$editLayer.Children.Add($fill)
   Add-RangeLabel $style $a $b $top $bandHeight
   foreach($side in 'A','B'){
    $bar=New-Object Windows.Controls.Border;$bar.Width=12;$bar.CornerRadius='3';$bar.Cursor='SizeWE'
    $bar.Height=$bandHeight;$bar.Background=$style.Brush;$bar.BorderBrush=[Windows.Media.Brushes]::Black;$bar.BorderThickness='1'
    $edge=if($side -eq 'A'){'start'}else{'end'}
    $detail=switch($type){'mask' {'video only, audio continues'} 'mute' {'all audio silent, video continues'} default {'kept section'}}
    $bar.ToolTip=('{0} {1} - {2:N2}s ({3})' -f $style.Label,$edge,$r.$side,$detail)
    $bar.Tag=[pscustomobject]@{Region=$r;Edge=$side;Type=$type;Label=$style.Label}
    [Windows.Controls.Canvas]::SetLeft($bar,1+$scale*$r.$side)
    [Windows.Controls.Canvas]::SetTop($bar,$top)
    # Keep every handle above other overlapping ranges' shading and labels.
    [Windows.Controls.Panel]::SetZIndex($bar,1)
    [void]$editLayer.Children.Add($bar)
   }
  }
 }
}
function Add-EditRange([double]$at,[bool]$black,[switch]$Mute){
 if(!$Timeline.IsEnabled -or $script:dragMode){return}
 $before=trimSnapshot
 if($black -or $Mute){
  $half=[math]::Min(2.5,$script:length*.05)
  $a=[math]::Max(0.0,$at-$half);$b=[math]::Min($script:length,$at+$half)
  if($Mute){$script:mutes+=@([pscustomobject]@{A=$a;B=$b;Id=(Get-FreeRangeId 'mute')})}
  else{$script:masks+=@([pscustomobject]@{A=$a;B=$b;Id=(Get-FreeRangeId 'mask')})}
 }else{
  $all=@(Get-Keeps)
  $left=0.0;$right=$script:length;$found=$false
  foreach($r in $all){
   if($at -lt $r.A){$right=$r.A;break}
   if($at -lt $r.B){
    $gap=[math]::Min(1.0,($r.B-$r.A)*.05)
    if($at-$r.A -lt $gap+.01 -or $r.B-$at -lt $gap+.01){throw 'Click farther from the trim handle to split this section.'}
    $a=$at+$gap;$b=$r.B;$r.B=$at-$gap;$found=$true;break
   }
   $left=$r.B
  }
  if(!$found){
   if($right-$left -lt .05){throw 'Drag the existing handles apart first.'}
   $half=($right-$left)*.25
   $a=[math]::Max($left+.01,$at-$half);$b=[math]::Min($right-.01,$at+$half)
  }
  $all=@(($all+@([pscustomobject]@{A=$a;B=$b;Id=(Get-FreeRangeId 'keep')}))|Sort-Object A)
  $script:begin=$all[0].A;$script:end=$all[0].B;$script:primaryRangeId=$all[0].Id;$script:keeps=@($all|Select-Object -Skip 1)
 }
 $script:trimBefore=$before;recordTrim;drawTimeline
}
function Remove-EditRange($target){
 $script:trimBefore=trimSnapshot
 if($target.Type -eq 'reset'){$script:keeps=@();$script:masks=@();$script:mutes=@();$script:begin=0.0;$script:end=$script:length;$script:primaryRangeId=1}
 elseif($target.Type -eq 'mask'){$script:masks=@($script:masks|Where-Object {$_ -ne $target.Region})}
 elseif($target.Type -eq 'mute'){$script:mutes=@($script:mutes|Where-Object {$_ -ne $target.Region})}
 else{
  $all=@(Get-Keeps);$i=$target.Index
  if($i -eq 0){$script:begin=$all[1].A;$script:end=$all[1].B;$script:primaryRangeId=$all[1].Id;$i=1}
  $script:keeps=@($script:keeps|Where-Object {$_ -ne $all[$i]})
 }
 recordTrim;drawTimeline
}
$Timeline.Add_PreviewMouseRightButtonUp({param($sender,$e)
 if(!$Timeline.IsEnabled -or $script:dragMode){return}
 $e.Handled=$true
 $at=$script:length*[math]::Max(0.0,[math]::Min(1.0,($e.GetPosition($Timeline).X-7)/[math]::Max(1.0,$Timeline.ActualWidth-14)))
 $popup=New-Object Windows.Controls.ContextMenu
 $audioLane=$e.GetPosition($Timeline).Y -ge $Filmstrip.Height
 $options=if($audioLane){@('Add audio mute')}else{@('Add trim bar','Add black screen')}
 foreach($option in $options){
  $item=New-Object Windows.Controls.MenuItem;$item.Header=$option;$item.Tag=$at
  $item.Add_Click({param($sender,$eventArgs) $pos=$sender.Tag;$black=$sender.Header -eq 'Add black screen';$mute=$sender.Header -eq 'Add audio mute';guard {Add-EditRange $pos $black -Mute:$mute}})
  [void]$popup.Items.Add($item)
 }
 $targets=@()
 $type=if($audioLane){'mute'}else{'mask'}
 foreach($r in @(Get-RangeItems $type)){
  if($at -ge $r.A -and $at -le $r.B){$label=(Get-RangeStyle $type $r.Id).Label;$targets+=@([pscustomobject]@{Type=$type;Region=$r;Label=('Remove {0}  ({1:N2} - {2:N2}s)' -f $label,$r.A,$r.B)})}
 }
 if(!$audioLane -and $script:keeps.Count){
  $all=@(Get-Keeps)
  for($i=0;$i -lt $all.Count;$i++){
   if($at -ge $all[$i].A -and $at -le $all[$i].B){$targets+=@([pscustomobject]@{Type='keep';Index=$i;Label=('Remove Trim {0}  ({1:N2} - {2:N2}s)' -f ($i+1),$all[$i].A,$all[$i].B)})}
  }
 }
 $targets+=@([pscustomobject]@{Type='reset';Label='Reset timeline edits'})
 foreach($target in $targets){
  $item=New-Object Windows.Controls.MenuItem;$item.Header=$target.Label;$item.Tag=$target
  $item.Add_Click({param($sender,$eventArgs) $choice=$sender.Tag;guard {Remove-EditRange $choice}})
  [void]$popup.Items.Add($item)
 }
 $popup.Add_Closed({$Timeline.ContextMenu=$null})
 $Timeline.ContextMenu=$popup;$popup.PlacementTarget=$Timeline;$popup.Placement='MousePoint';$popup.IsOpen=$true
})

function drawTimeline {
 $stripHeight=if($w.ActualHeight -lt 660 -and !$script:masks.Count){26}else{38}
 if($Filmstrip.Height -ne $stripHeight){$Filmstrip.Height=$stripHeight}
 $span=[math]::Max(1.0,$Timeline.ActualWidth-14.0)
 $scale=if($script:length -gt 0){$span/$script:length}else{0}
 $left=7+$script:begin*$scale
 $right=7+$script:end*$scale
 [Windows.Controls.Canvas]::SetLeft($Rail,7)
 $Rail.Width=$span
 [Windows.Controls.Canvas]::SetTop($Rail,([math]::Max(0,($Timeline.ActualHeight-4)/2)))
 $h=[math]::Max(24,$Timeline.ActualHeight)
 $Cursor.Height=$h
 Paint-Ranges $scale $h $Filmstrip.Height
 $Rail.Visibility=if(($script:isFullscreen -and $FullWaveShape.Points.Count -gt 0) -or (($Waveforms.Children.Count -or $Filmstrip.Children.Count) -and !$script:isFullscreen)){'Collapsed'}else{'Visible'}
 [Windows.Controls.Canvas]::SetLeft($Selection,$left)
 $Selection.Width=[math]::Max(0,$right-$left)
 $Selection.Visibility='Visible'
 [Windows.Controls.Canvas]::SetLeft($InHandle,$left-7)
 [Windows.Controls.Canvas]::SetLeft($OutHandle,$right-7)
 Update-Playhead
}
function Update-Playhead {
 $scale=if($script:length -gt 0){[math]::Max(1.0,$Timeline.ActualWidth-14.0)/$script:length}else{0}
 $hideFrame=$false
 foreach($mask in $script:masks){if($script:point -ge $mask.A -and $script:point -le $mask.B){$hideFrame=$true;break}}
 $blackPreview.Visibility=if($hideFrame){'Visible'}else{'Collapsed'}
 $muted=Test-AudioRangeMute $script:point
 if($muted -ne $script:audioRangeMuted){$script:audioRangeMuted=$muted;if($Player.Source){syncLiveMix}}
 $Cursor.RenderTransform.X=2+$script:point*$scale
 $Range.Text=if($script:isFullscreen){('{0:N2} / {1:N2} s     |     Selection {2:N2} - {3:N2} s' -f $script:point,$script:length,$script:begin,$script:end)}else{('Position {0:N2} s     |     Selection {1:N2} - {2:N2} s     ({3:N2} s)' -f $script:point,$script:begin,$script:end,($script:end-$script:begin))}
 if($script:keeps.Count -or $script:masks.Count -or $script:mutes.Count){
  $Range.Text=('{0:N2}s   |   Keep: {1} sections ({2:N2}s)   |   Black: {3}  |  Mute: {4}' -f $script:point,($script:keeps.Count+1),(Get-EditLength),$script:masks.Count,$script:mutes.Count)
 }
}
function moveMarker($eventData){
 $x=$eventData.GetPosition($Timeline).X-$script:dragOffset
 $fraction=[math]::Max(0.0,[math]::Min(1.0,($x-7)/[math]::Max(1.0,$Timeline.ActualWidth-14)))
 $at=$fraction*$script:length
 switch($script:dragMode){
 'start' {$script:begin=[math]::Min($at,[math]::Max(0.0,$script:end-0.01))}
 'end' {
  $limit=if($script:keeps.Count){$script:keeps[0].A-.001}else{$script:length}
  $script:end=[math]::Min($limit,[math]::Max($at,$script:begin+.01))
 }
 'region' {
  $target=$script:editTarget;$r=$target.Region;$lo=0.0;$hi=$script:length
  if($target.Type -eq 'keep'){
   $idx=[array]::IndexOf($script:keeps,$r)
   $lo=if($idx -gt 0){$script:keeps[$idx-1].B+.001}else{$script:end+.001}
   if($idx+1 -lt $script:keeps.Count){$hi=$script:keeps[$idx+1].A-.001}
  }
  if($target.Edge -eq 'A'){$r.A=[math]::Max($lo,[math]::Min($at,$r.B-.01));$script:point=$r.A}
  else{$r.B=[math]::Min($hi,[math]::Max($at,$r.A+.01));$script:point=$r.B}
 }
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
function trimSnapshot { Initialize-RangeIds;[pscustomobject]@{Begin=$script:begin;End=$script:end;PrimaryId=$script:primaryRangeId;Keeps=@(Copy-Ranges $script:keeps);Masks=@(Copy-Ranges $script:masks);Mutes=@(Copy-Ranges $script:mutes)} }
function recordTrim {
 if($script:trimBefore -and ((trimSnapshot|ConvertTo-Json -Depth 4 -Compress) -ne ($script:trimBefore|ConvertTo-Json -Depth 4 -Compress))){
  Invalidate-Edit
  $script:trimUndo.Push($script:trimBefore);$script:trimRedo.Clear()
 }
 $script:trimBefore=$null;updateTrimHistoryButtons
}
function restoreTrim($from,$to){
 if(!$Timeline.IsEnabled -or !$from.Count){return}
 $to.Push((trimSnapshot));$s=$from.Pop();$script:begin=$s.Begin;$script:end=$s.End;$script:primaryRangeId=$s.PrimaryId;$script:keeps=$s.Keeps;$script:masks=$s.Masks;$script:mutes=$s.Mutes;Invalidate-Edit;drawTimeline;updateTrimHistoryButtons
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
 $script:dragMode=if($startDistance -le 10 -and $startDistance -le $endDistance){'start'}elseif($endDistance -le 10){'end'}else{'seek'}
 $videoLane=if($script:masks.Count){$Filmstrip.Height*.5}else{$Filmstrip.Height}
 if($e.GetPosition($Timeline).Y -ge $videoLane){$script:dragMode='seek'}
 if($e.OriginalSource -is [Windows.Controls.Border] -and $e.OriginalSource.Tag.Region){
  $script:editTarget=$e.OriginalSource.Tag;$script:dragMode='region'
 }
 if($script:dragMode -in "start","end","region"){$script:trimBefore=trimSnapshot}
 $script:dragOffset=if($script:dragMode -eq 'start'){$x-$startX}elseif($script:dragMode -eq 'end'){$x-$endX}else{0.0}
 if($script:dragMode -eq 'region'){
  $edge=$script:editTarget.Edge;$script:dragOffset=$x-7-$span*$script:editTarget.Region.$edge/$script:length
 }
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
 if($mode -in 'seek','start','end','region'){
     if($mode -eq 'start'){$script:point=$script:begin}elseif($mode -eq 'end'){$script:point=$script:end}
     Update-Playhead;clearFramePreview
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
function audioDisplayName([string]$name,[string]$fallback='Audio'){
 $name=($name.Trim() -replace '\s+\(PID\s+\d+\)$','' -replace '\.exe$','').Trim()
 if($name){return $name.Substring(0,1).ToUpperInvariant()+$name.Substring(1)}
 return $fallback
}
function Get-ProcessLabels($sources){
 # Number only duplicates present in this clip, in stream order.
 $counts=@{};$seen=@{}
 $names=foreach($source in $sources){
  $base=audioDisplayName $source.Name
  $counts[$base]++
  $base
 }
 foreach($base in $names){
  if($counts[$base] -gt 1){$seen[$base]++;"$base $($seen[$base])"}else{$base}
 }
}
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
 $stemLabels=@(Get-ProcessLabels $stems)
 $stemIndex=0
 foreach($stem in $stems){
   $stem.Name=$stemLabels[$stemIndex];$stemIndex++
   $line=New-Object Windows.Controls.DockPanel;$line.Margin='0,0'
   $label=New-Object Windows.Controls.TextBlock;$label.Text=(audioDisplayName $stem.Name);$label.ToolTip=$label.Text;$label.Width=145;$label.VerticalAlignment='Center';$label.TextTrimming='CharacterEllipsis'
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
 $script:wavePending=[pscustomobject]@{Source=$row.FullName;Revision=$row.SecondsFile;Tracks=$stems}
 $MixStatus.Text=if($stems.Count -eq 1 -and $stems[0].Index -eq 0){'Live volume'}else{'Preparing live audio...'}
}
# Decode only the selected clip, outside the UI/capture thread. Preserve
# individual recorded stems; combined audio stays a single waveform.
$waveWorker={
 param($file,$tracks,$duration,$folder,$cancellation)
 # Read the container once for the common multi-track case. Cap concurrent
 # outputs and keep the original one-track fallback for large or damaged files.
 $ffmpegPath=(Get-Command ffmpeg.exe -CommandType Application -ErrorAction Stop|Select-Object -First 1).Source
 $batchSize=if($duration -gt 600 -or $duration -le 0){1}else{4}
 for($start=0;$start -lt $tracks.Count;$start+=$batchSize){
  if($cancellation.IsCancellationRequested){return}
  $count=[math]::Min($batchSize,$tracks.Count-$start)
  $batch=@($tracks[$start..($start+$count-1)])
  $inputs=@('-i',$file)
  $outputs=@()
  $files=@()
  try{
   foreach($track in $batch){
    $temp=Join-Path $folder ('wave-'+[guid]::NewGuid().ToString('N')+'.pcm')
    $files+=$temp
    $outputs+=@('-map',"0:a:$($track.Index)",'-vn','-ac','1','-ar','8000','-f','s16le',$temp)
   }
   $failed=![GoopMediaHelpers]::DecodePreview($ffmpegPath,($inputs+$outputs),$cancellation)
   for($i=0;$i -lt $count;$i++){
    if($cancellation.IsCancellationRequested){return}
    $temp=$files[$i]
    $track=$batch[$i]
    if($failed){
     if($count -eq 1){continue}
     $single=$inputs+@('-map',"0:a:$($track.Index)",'-vn','-ac','1','-ar','8000','-f','s16le',$temp)
     if(![GoopMediaHelpers]::DecodePreview($ffmpegPath,$single,$cancellation)){continue}
    }
    if([IO.File]::Exists($temp)){
     [pscustomobject]@{Name=$track.Name;Peaks=([GoopMediaHelpers]::Peaks($temp,1280,$duration))}
    }
   }
  }finally{foreach($temp in $files){[IO.File]::Delete($temp)}}
 }
}
function renderFullscreenWave {
 if(!$script:activeWavePeaks.Count){$FullWaveShape.Points=[Windows.Media.PointCollection]::new();return}
 $combined=[int[]]::new(1280)
 foreach($track in $script:activeWavePeaks){[GoopMediaHelpers]::MergePeaks($combined,$track.Peaks)}
 $FullWaveShape.Points=[GoopMediaHelpers]::WavePoints($combined,$true)
}
function renderWaveforms($tracks){
 $Waveforms.Children.Clear();$script:activeWavePeaks=@($tracks);if($script:isFullscreen){renderFullscreenWave}
 $colors=@('WaveGreen','WaveOrange','WaveBlue','WaveRose','WaveLime','WaveCyan')
 $i=0
 foreach($track in $tracks){
  $label=New-Object Windows.Controls.TextBlock;$label.Text=(audioDisplayName $track.Name);$label.FontSize=11;$label.Margin='0,2,0,1'
  $label.SetResourceReference([Windows.Controls.TextBlock]::ForegroundProperty,'Text');$label.IsHitTestVisible=$false
  $grid=New-Object Windows.Controls.Grid;$grid.Height=26;$grid.HorizontalAlignment='Stretch';$grid.Margin='0,1';$grid.SetResourceReference([Windows.Controls.Panel]::BackgroundProperty,'Surface');$grid.ClipToBounds=$true
  $view=New-Object Windows.Controls.Viewbox;$view.Stretch='Fill';$view.HorizontalAlignment='Stretch';$view.VerticalAlignment='Stretch'
  $canvas=New-Object Windows.Controls.Canvas;$canvas.Width=1280;$canvas.Height=24
  $shape=New-Object Windows.Shapes.Polygon;$shape.FillRule='Nonzero';$shape.SetResourceReference([Windows.Shapes.Shape]::FillProperty,$colors[$i % $colors.Count])
  $baseline=New-Object Windows.Shapes.Rectangle;$baseline.Width=1280;$baseline.Height=1.7;$baseline.SetResourceReference([Windows.Shapes.Shape]::FillProperty,$colors[$i % $colors.Count]);[Windows.Controls.Canvas]::SetTop($baseline,11.15);[void]$canvas.Children.Add($baseline)
  $shape.Points=[GoopMediaHelpers]::WavePoints($track.Peaks,$false);[void]$canvas.Children.Add($shape);$view.Child=$canvas;[void]$grid.Children.Add($view)
  $label.VerticalAlignment='Top';$label.HorizontalAlignment='Left';$label.Margin='4,0,0,0';$label.SetResourceReference([Windows.Controls.TextBlock]::BackgroundProperty,'Panel');$label.Padding='4,0';[void]$grid.Children.Add($label);[void]$Waveforms.Children.Add($grid)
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
 Fit-WaveformRows
 drawTimeline
}
function pumpWaveforms {
 if($script:waveTask -and $script:waveAsync.IsCompleted){
  try{
   $data=@($script:waveTask.EndInvoke($script:waveAsync))
   if(!$script:waveCancel.IsCancellationRequested -and $script:waveSource -eq $script:activeClip -and $script:waveRevision -eq $script:activeRevision -and !$script:quit){renderWaveforms $data}
  }catch{Write-Warning $_.Exception.Message}finally{$script:waveTask.Dispose();$script:waveTask=$null;$script:waveAsync=$null;$script:waveCancel.Dispose();$script:waveCancel=$null;$script:waveRequest=$null}
 }
 if($script:wavePending -and !$script:waveTask -and !$script:quit -and $w.IsVisible -and $w.WindowState -ne 'Minimized'){
  $request=$script:wavePending;$script:wavePending=$null
  if($request.Source -ne $script:activeClip -or $request.Revision -ne $script:activeRevision){return}
  $duration=if($script:length -gt 0){$script:length}else{$Library.SelectedItem.DurationSeconds}
  $script:waveRequest=$request
  $script:waveCancel=[Threading.CancellationTokenSource]::new()
  $script:waveSource=$request.Source;$script:waveRevision=$request.Revision
  $script:waveTask=[PowerShell]::Create()
  $null=$script:waveTask.AddScript($waveWorker.ToString()).AddArgument($request.Source).AddArgument($request.Tracks).AddArgument($duration).AddArgument($state).AddArgument($script:waveCancel.Token)
  $script:waveAsync=$script:waveTask.BeginInvoke()
 }
}
function Suspend-EditorMedia {
 if($script:quit -or !$script:editorHiddenAt -or ($w.IsVisible -and $w.WindowState -ne 'Minimized') -or ([datetime]::UtcNow-$script:editorHiddenAt).TotalSeconds -lt 8){return}
 if($script:parkedPlayback -or !$Player.Source -or !$Timeline.IsEnabled -or $script:playing -or $script:dragMode -or $script:previewSwitch -or $script:audioTask){return}
 $sources=@{}
 foreach($index in $script:stemPlayers.Keys){$sources[$index]=$script:stemPlayers[$index].Source}
 $script:parkedPlayback=[pscustomobject]@{Source=$Player.Source;Clip=$script:activeClip;Revision=$script:activeRevision;Stems=$sources}
 $script:stemReady=$false;$script:stemPlaying=$false
 foreach($media in $script:stemPlayers.Values){
  $media.IsMuted=$true;$media.Close();$media.Source=$null
 }
 $Player.IsMuted=$true;$Player.Close();$Player.Source=$null
}
function Resume-EditorMedia {
 $script:editorHiddenAt=$null
 $saved=$script:parkedPlayback
 if(!$saved -or $script:quit){return}
 $script:parkedPlayback=$null
 if($saved.Clip -ne $script:activeClip -or $saved.Revision -ne $script:activeRevision){return}
 # Reuse the existing seek-on-open path. Keep the selection, trim history,
 # zoom, speed, volume sliders and extracted audio tracks in place.
 $script:previewSwitch=$true
 $Player.IsMuted=$true;$Player.Source=$saved.Source
 $Player.Play();$Player.Pause();$Player.Position=[timespan]::FromSeconds($script:point)
 foreach($index in $saved.Stems.Keys){
  $media=$script:stemPlayers[$index]
  if($media -and $saved.Stems[$index]){
   $media.IsMuted=$true;$media.Source=$saved.Stems[$index];$media.Play();$media.Pause()
  }
 }
}
function Sync-EditorVisibility {
 if($script:quit){return}
 if($w.IsVisible -and $w.WindowState -ne 'Minimized'){
  Resume-EditorMedia
 }elseif(!$script:editorHiddenAt){
  $script:editorHiddenAt=[datetime]::UtcNow
  if($script:waveTask -and !$script:wavePending){
   $script:wavePending=$script:waveRequest
   $script:waveCancel.Cancel()
  }
  if($script:stripTask -and $script:stripRunning.Time -lt 0 -and !$script:stripPending){
   $script:stripPending=$script:stripRunning
   Stop-ObsoleteStrip
  }
 }
}
function Stop-ObsoleteAudioPreview {
 if(!$script:audioTask -or $script:audioTask.Tag -ne 'AudioPreview' -or $script:discardAudioPreview){return}
 $script:discardAudioPreview=$true
 try{if(!$script:audioTask.Process.HasExited){$script:audioTask.Process.Kill()}}catch{Write-Verbose $_.Exception.Message}
}
function closeLiveMix {
 Stop-ObsoleteAudioPreview
 if($script:waveCancel){$script:waveCancel.Cancel()}
 $script:parkedPlayback=$null
 $Player.IsMuted=$true;try{$Player.Pause()}catch{}
 foreach($media in $script:stemPlayers.Values){try{$media.IsMuted=$true;$media.Pause();$media.Close()}catch{}}
 $AudioPlayers.Children.Clear();$script:stemPlayers=@{};$script:stemReady=$false;$script:stemPlaying=$false
 foreach($file in $script:stemFiles){Remove-Item -LiteralPath $file -ErrorAction SilentlyContinue}
 $script:stemFiles=@();$Player.Volume=1
}
function Test-AudioRangeMute([double]$at){
 foreach($r in $script:mutes){if($at -ge $r.A -and $at -lt $r.B){return $true}}
 return $false
}
function syncLiveMix([switch]$Seek){
 if($script:parkedPlayback){return}
 $silent=Test-AudioRangeMute $script:point
 $Player.IsMuted=(!$script:playing -or [bool]$script:dragMode -or [bool]$script:stemReady -or $silent)
 if(!$script:stemReady){return}
 $playing=$script:playing -and !$script:dragMode -and $w.IsVisible
 foreach($media in $script:stemPlayers.Values){
   $media.IsMuted=(!$playing -or $silent);$media.SpeedRatio=$Player.SpeedRatio
   if($Seek -or [math]::Abs(($media.Position-$Player.Position).TotalSeconds) -gt .35){$media.Position=$Player.Position}
   if($playing -ne $script:stemPlaying){if($playing){$media.Play()}else{$media.Pause()}}
 }
 $script:stemPlaying=$playing
}
function pumpLiveMix {
 if($script:parkedPlayback){return}
 if($script:audioTask -and $script:audioTask.Process.HasExited){
   $task=$script:audioTask;$script:audioTask=$null
   try{
     finish $task
     if(!$script:discardAudioPreview -and $script:audioSource -eq $script:activeClip -and !$script:quit){
       $script:stemFiles=@($script:audioOutputs.Values)
       foreach($index in $script:audioOutputs.Keys){
         $media=New-Object Windows.Controls.MediaElement;$media.LoadedBehavior='Manual';$media.UnloadedBehavior='Stop'
         $media.Source=[uri]$script:audioOutputs[$index];$media.Volume=0;$media.IsMuted=$true;$media.SpeedRatio=$Player.SpeedRatio
         [void]$AudioPlayers.Children.Add($media);$script:stemPlayers[[int]$index]=$media
         $media.Play();$media.Pause()
       }
     }else{foreach($file in $script:audioOutputs.Values){Remove-Item -LiteralPath $file -ErrorAction SilentlyContinue}}
   }catch{
     if(!$script:discardAudioPreview){$MixStatus.Text='Live audio preparation failed; original playback remains available.'}
     foreach($file in $script:audioOutputs.Values){Remove-Item -LiteralPath $file -ErrorAction SilentlyContinue}
   }finally{
     if($script:discardAudioPreview){Remove-Item -LiteralPath $task.Out,$task.Err -ErrorAction SilentlyContinue}
     $script:discardAudioPreview=$false
   }
 }
 if($script:stemPlayers.Count -and !$script:stemReady){
   $ready=$true;foreach($media in $script:stemPlayers.Values){if(!$media.NaturalDuration.HasTimeSpan){$ready=$false}}
   if($ready){
     foreach($row in $MixerRows.Children){$slider=$row.Children[2];$media=$script:stemPlayers[[int]$slider.Tag];if($media){$media.Volume=$slider.Value/100}}
     $Player.IsMuted=$true;$script:stemReady=$true;$MixStatus.Text='Live audio mixer';syncLiveMix -Seek
   }
 }
 if($script:mixPending -and !$script:audioTask -and !$script:quit -and !$script:queuedUpdate -and $w.IsVisible -and $w.WindowState -ne 'Minimized'){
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
 if($script:playing -or $script:stemPlaying){syncLiveMix}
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
function setPlaybackState([bool]$active){
 $script:playing=$active
 if($timelineTimer){$timelineTimer.IsEnabled=($active -and $Workspace.IsVisible)}
 $shape=if($active){'M1,0 H6 V16 H1 Z M10,0 H15 V16 H10 Z'}else{'M1,0 L15,8 1,16 Z'}
 $TransportGlyph.Data=[Windows.Media.Geometry]::Parse($shape)
 $action=if($active){'Pause'}else{'Play'}
 $Play.ToolTip=$action
 [Windows.Automation.AutomationProperties]::SetName($Play,$action)
}
function updateSelection {
 $count=$Library.SelectedItems.Count
 $DeleteSelected.IsEnabled=$count -gt 0;$DragSelected.IsEnabled=$count -gt 0
 $SelectionCount.Text=if($count){"$count selected | Shift/Ctrl to select more"}else{"Shift: range | Ctrl: add clips"}
 $f=$Library.SelectedItem
 if(!$f){updateClipHeading $null;return}
 if($script:activeClip -eq $f.FullName -and $script:activeRevision -eq $f.SecondsFile){updateClipHeading $f;return}
 clearFramePreview
 closeLiveMix;$script:mixPending=$null;$script:wavePending=$null;$script:activeWavePeaks=@();$FullWaveShape.Points=New-Object Windows.Media.PointCollection;$Waveforms.Children.Clear()
 $script:frameTimes=$null;$script:recentFrames.Clear()
 $script:activeClip=$f.FullName;$script:activeRevision=$f.SecondsFile;resetEditorExtras $f;$script:mixerClip='';$script:previewSwitch=$false;updateMixer $f
 updateClipHeading $f
 $Drag.Visibility='Collapsed'
 $script:exported=$null
 $ExportPreview.Source=$null
 $Timeline.IsEnabled=$false
 $script:length=0.0
 $script:point=0.0
 $script:begin=0.0
 $script:end=0.0
 setPlaybackState $false
 $Player.IsMuted=$true;$Player.Close();if($script:mixPreviewFile){Remove-Item -LiteralPath $script:mixPreviewFile -ErrorAction SilentlyContinue;$script:mixPreviewFile=$null}
 $Player.IsMuted=$true;$Player.Source=[uri]$f.FullName
 $Player.ScrubbingEnabled=$true
 $Player.Play()
 $Player.Pause()
 drawTimeline
}
$Library.Add_SelectionChanged({if(!$script:restoringSelection){updateSelection}})
$Player.Add_MediaOpened({
 if($script:parkedPlayback -or !$Player.Source){return}
 if($PlaybackSpeed.SelectedItem){$Player.SpeedRatio=[double]::Parse(([string]$PlaybackSpeed.SelectedItem).TrimEnd([char]'x'),[Globalization.CultureInfo]::InvariantCulture)}
 if($Player.NaturalDuration.HasTimeSpan){
     $script:length=$Player.NaturalDuration.TimeSpan.TotalSeconds
     if($script:previewSwitch){$script:previewSwitch=$false;$Player.Position=[timespan]::FromSeconds($script:point);syncLiveMix -Seek}else{$script:end=$script:length}
     $Timeline.IsEnabled=$script:length -gt 0
     if($Timeline.IsEnabled){queueFilmstrip $Library.SelectedItem};resizeEditorTimeline;redrawBookmarks
     drawTimeline
 }
})
$Player.Add_MediaFailed({if($script:parkedPlayback -or !$Player.Source){return};$script:previewSwitch=$false;setPlaybackState $false;syncLiveMix;$JobStatus.Text='Windows could not play this clip.'})
$Player.Add_MediaEnded({
 if($script:parkedPlayback -or !$Player.Source){return}
 $Player.Pause();setPlaybackState $false;$Player.Position=[timespan]::Zero;$script:point=0.0;Update-Playhead;syncLiveMix -Seek
})
options $PlaybackSpeed @('0.25x','0.5x','1x','1.5x','2x') '1x'
$PlaybackSpeed.Add_SelectionChanged({guard {
 if(!$PlaybackSpeed.SelectedItem){return}
 $rate=[double]::Parse(([string]$PlaybackSpeed.SelectedItem).TrimEnd('x'),[Globalization.CultureInfo]::InvariantCulture)
 $Player.SpeedRatio=$rate;foreach($media in $script:stemPlayers.Values){$media.SpeedRatio=$rate};syncLiveMix -Seek
}})
function Switch-ClipPlayback {
 if(!$Player.Source){return}
 if($script:playing){
  $Player.Pause()
  if(!$script:previewSwitch){$script:point=$Player.Position.TotalSeconds;Update-Playhead}
 }else{clearFramePreview;$Player.Play()}
 setPlaybackState (!$script:playing);syncLiveMix -Seek
}
$Play.Add_Click({Switch-ClipPlayback})
$Player.Add_PreviewMouseLeftButtonDown({param($sender,$e)
 [void]$Play.Focus()
 $script:videoPress=$e.GetPosition($sender)
})
$Player.Add_MouseLeave({$script:videoPress=$null})
function Test-VideoClick($origin,$point){
 return ($null -ne $origin -and [math]::Abs($origin.X-$point.X) -lt [Windows.SystemParameters]::MinimumHorizontalDragDistance -and [math]::Abs($origin.Y-$point.Y) -lt [Windows.SystemParameters]::MinimumVerticalDragDistance)
}
$Player.Add_PreviewMouseLeftButtonUp({param($sender,$e)
 $press=$script:videoPress;$script:videoPress=$null
 if(Test-VideoClick $press ($e.GetPosition($sender))){$e.Handled=$true;guard {Switch-ClipPlayback}}
})
# Keep the same media element and audio stems alive during fullscreen playback.
function setFullscreen([bool]$enabled){
 if($enabled -eq [bool]$script:isFullscreen){return}
 if($enabled){
  if(!$Player.Source -or $SettingsPane.Visibility -eq 'Visible'){return}
  $script:fullscreenRestore=@{State=$w.WindowState;Style=$w.WindowStyle;Resize=$w.ResizeMode;Drawer=$Drawer.Visibility;Mixer=$Mixer.Visibility}
  $script:isFullscreen=$true
  $TopBar.Visibility='Collapsed'
  $ClipHeading.Visibility='Collapsed';$Drawer.Visibility='Collapsed';$Mixer.Visibility='Collapsed';$EditActions.Visibility='Collapsed';$JobStatus.Visibility='Collapsed'
  $EditorTools.Visibility='Collapsed';$TrimHistoryTools.Visibility='Collapsed';$Filmstrip.Visibility='Visible';$WaveScroll.Visibility='Collapsed';$FullWave.Visibility='Visible';renderFullscreenWave
  $RootLayout.Margin=[Windows.Thickness]::new(0);$EditorPane.Margin=[Windows.Thickness]::new(0)
  $w.WindowState='Normal';$w.WindowStyle='None';$w.ResizeMode='NoResize';$w.WindowState='Maximized'
  $FullScreen.ToolTip='Exit fullscreen (F or Esc)';$FullScreenGlyph.Data=[Windows.Media.Geometry]::Parse('M 1,7 L 7,7 7,1 M 13,1 L 13,7 19,7 M 19,13 L 13,13 13,19 M 7,19 L 7,13 1,13')
 }else{
  $script:isFullscreen=$false
  $w.WindowState='Normal';$w.WindowStyle=$script:fullscreenRestore.Style;$w.ResizeMode=$script:fullscreenRestore.Resize;$w.WindowState=$script:fullscreenRestore.State
  Set-GoopCaption $w
  $TopBar.Visibility='Visible'
  $ClipHeading.Visibility='Visible';$Drawer.Visibility=$script:fullscreenRestore.Drawer;$Mixer.Visibility=$script:fullscreenRestore.Mixer;$EditActions.Visibility='Visible';$JobStatus.Visibility='Visible'
  $EditorTools.Visibility='Visible';$TrimHistoryTools.Visibility='Visible';$Filmstrip.Visibility='Visible';$WaveScroll.Visibility='Visible';$FullWave.Visibility='Collapsed';$InHandle.Visibility='Visible';$OutHandle.Visibility='Visible'
  $RootLayout.Margin=[Windows.Thickness]::new(16);$EditorPane.Margin=[Windows.Thickness]::new(16,0,0,0);$FullScreen.ToolTip='Fullscreen (F or F11)';$FullScreenGlyph.Data=[Windows.Media.Geometry]::Parse('M 1,7 L 1,1 7,1 M 13,1 L 19,1 19,7 M 19,13 L 19,19 13,19 M 7,19 L 1,19 1,13')
 }
 Update-WorkspaceLayout;Update-LibrarySurface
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
 if($ReviewPane.Visibility -eq 'Visible'){return}
 if($Workspace.Visibility -eq 'Visible' -and $Timeline.IsEnabled -and !$script:dragMode -and $e.KeyboardDevice.Modifiers -eq 'Control' -and !($e.OriginalSource -is [Windows.Controls.Primitives.TextBoxBase])){
  if($e.Key -eq 'Z'){guard {restoreTrim $script:trimUndo $script:trimRedo};$e.Handled=$true;return}
  if($e.Key -eq 'Y'){guard {restoreTrim $script:trimRedo $script:trimUndo};$e.Handled=$true;return}
 }
 if($e.Key -eq 'F' -and $e.KeyboardDevice.Modifiers -eq 'None' -and $Workspace.IsVisible -and $Player.Source -and !$script:dragMode -and !($e.OriginalSource -is [Windows.Controls.Primitives.TextBoxBase]) -and !($e.OriginalSource -is [Windows.Controls.ComboBox])){
  $e.Handled=$true
  if(!$e.IsRepeat){guard {toggleFullscreen}}
  return
 }
 if($e.Key -eq 'Escape' -and $script:isFullscreen){guard {toggleFullscreen};$e.Handled=$true}
 elseif($e.Key -eq 'F11' -and $SettingsPane.Visibility -ne 'Visible'){guard {toggleFullscreen};$e.Handled=$true}
})

function clearFramePreview {
 $script:frameGeneration=1+[int]$script:frameGeneration
 $script:framePending=$null;$script:frameIndex=$null;$script:frameSteps.Clear()
 $FramePreview.Visibility='Collapsed';$FramePreview.Source=$null
}
$frameWorker={
 param($file,$timestamp,$output)
 if(!$timestamp){
  # Read only video packet metadata on demand. B-frames can arrive in decode order.
  $times=New-Object 'Collections.Generic.List[double]'
  & ffprobe.exe -v error -select_streams v:0 -show_entries packet=pts_time -of csv=p=0 $file 2>$null | ForEach-Object {
   $pts=0.0
   if([double]::TryParse($_.Split(',')[0],[Globalization.NumberStyles]::Float,[Globalization.CultureInfo]::InvariantCulture,[ref]$pts) -and $pts -ge 0){$times.Add($pts)}
  }
  if($LASTEXITCODE -or !$times.Count){throw 'Could not read video frame timestamps.'}
  $times.Sort()
  return ,$times.ToArray()
 }
 & ffmpeg.exe -hide_banner -loglevel error -nostdin -y -ss $timestamp -threads 1 -i $file -map 0:v:0 -frames:v 1 -vf 'scale=1280:-2:force_original_aspect_ratio=decrease' -threads 1 -f image2 $output 2>$null
 if($LASTEXITCODE -ne 0){throw 'Frame decode failed'}
}
function pumpFramePreview {
 if($script:frameTask -and $script:frameAsync.IsCompleted){
  try{
   $decoded=$script:frameTask.EndInvoke($script:frameAsync)
   if($script:frameRunning.Generation -eq $script:frameGeneration -and $script:frameRunning.Source -eq $script:activeClip -and !$script:playing){
    if(!$script:frameRunning.Timestamp){
     $script:frameTimes=[double[]]$decoded[0]
     Show-SteppedFrame
    }else{
    $image=readPreview $script:frameOutput
    if(!$image){throw 'No preview image was decoded.'}
    if($script:recentFrames.Count -ge 4){
     $furthest=$script:recentFrames.Keys | Sort-Object {[math]::Abs($_-$script:frameIndex)} -Descending | Select-Object -First 1
     $script:recentFrames.Remove($furthest)
    }
    $script:recentFrames[$script:frameIndex]=$image
    $FramePreview.Source=$image;$FramePreview.Visibility='Visible'
    }
   }
  }catch{Write-Warning $_.Exception.Message}finally{
   if(!$script:frameRunning.Timestamp -and !$script:frameTimes -and $script:frameRunning.Generation -eq $script:frameGeneration){
    $script:frameSteps.Clear();$JobStatus.Text='Could not read frame timing. Try stepping again.'
   }
   $script:frameTask.Dispose();$script:frameTask=$null;$script:frameAsync=$null;$script:frameRunning=$null
   Remove-Item -LiteralPath $script:frameOutput -Force -ErrorAction SilentlyContinue
  }
 }
 if($script:framePending -and !$script:frameTask -and !$script:quit -and $w.IsVisible -and $w.WindowState -ne 'Minimized'){
  $script:frameRunning=$script:framePending;$script:framePending=$null
  $script:frameOutput=Join-Path $state ('frame-preview-'+[guid]::NewGuid().ToString('N')+'.png')
  $script:frameTask=[PowerShell]::Create()
  $null=$script:frameTask.AddScript($frameWorker.ToString()).AddArgument($script:frameRunning.Source).AddArgument($script:frameRunning.Timestamp).AddArgument($script:frameOutput)
  $script:frameAsync=$script:frameTask.BeginInvoke()
 }
}
function Move-FrameIndex([double[]]$times,[double]$at,$index,$steps){
 if($null -eq $index){
  # A seek between frames displays the preceding frame, not the nearest one.
  $index=[array]::BinarySearch($times,[double]($at+0.000001))
  if($index -lt 0){$index=[math]::Max(0,-2-$index)}
 }
 foreach($delta in $steps){$index=[math]::Min($times.Length-1,[math]::Max(0,$index+$delta))}
 return $index
}
function Show-SteppedFrame {
 $script:frameIndex=Move-FrameIndex $script:frameTimes $script:point $script:frameIndex $script:frameSteps
 $script:frameSteps.Clear()
 $script:point=$script:frameTimes[$script:frameIndex]
 $Player.Position=[timespan]::FromTicks([long]($script:point*10000000))
 syncLiveMix -Seek
 $script:frameGeneration++
 $script:framePending=$null
 if($script:recentFrames.ContainsKey($script:frameIndex)){
  $FramePreview.Source=$script:recentFrames[$script:frameIndex];$FramePreview.Visibility='Visible'
 }else{
  $FramePreview.Visibility='Collapsed';$FramePreview.Source=$null
  # Seek inside the gap so rounding cannot land just beyond the requested PTS.
  $seek=if($script:frameIndex){($script:point+$script:frameTimes[$script:frameIndex-1])/2}else{0.0}
  $script:framePending=[pscustomobject]@{Source=$script:activeClip;Timestamp=$seek.ToString('0.000000',[Globalization.CultureInfo]::InvariantCulture);Generation=$script:frameGeneration}
 }
 Update-Playhead
}
$script:frameSteps=New-Object 'Collections.Generic.List[int]'
$script:recentFrames=@{}
function stepFrame([int]$direction){
 if(!$Player.Source -or !$Timeline.IsEnabled -or !$script:activeClip -or $script:dragMode){return}
 if($script:playing){$script:point=$Player.Position.TotalSeconds}
 $Player.Pause();setPlaybackState $false
 $script:frameSteps.Add($direction)
 if($script:frameTimes){Show-SteppedFrame}
 elseif($script:frameSteps.Count -eq 1){
  syncLiveMix -Seek
  $script:framePending=[pscustomobject]@{Source=$script:activeClip;Timestamp=$null;Generation=$script:frameGeneration}
 }
 pumpFramePreview;Sync-PreviewTimer
}
$PrevFrame.Add_Click({stepFrame -1})
$NextFrame.Add_Click({stepFrame 1})
$Library.Add_PreviewMouseRightButtonDown({param($sender,$e)
 $item=[Windows.Controls.ItemsControl]::ContainerFromElement($Library,$e.OriginalSource)
 $Library.ContextMenu.Items[1].Tag=$null
 if($item -is [Windows.Controls.ListBoxItem]){$Library.ContextMenu.Items[1].Tag=$item.Content;if(!$item.IsSelected){$Library.SelectedItems.Clear();$item.IsSelected=$true}}else{$e.Handled=$true}
})
$Library.ContextMenu.Items[0].Add_Click({guard {
 $f=$Library.SelectedItem
 if($f){Start-Process explorer.exe -ArgumentList ('/select,"'+$f.FullName+'"')}
}})
function Remove-LibraryClips($clip,[switch]$Bulk){
 if($Bulk){$selected=@($Library.SelectedItems)}
 elseif($clip -and $Library.Items.Contains($clip)){$selected=@($clip)}
 else{return}
 if(!$selected.Count){return}
 if($script:jobTask -or $script:audioTask){throw 'Wait for the current audio, trim or export job to finish.'}
 $count=$selected.Count
 $message=if($count -eq 1){"Move '$($selected[0].Name)' to the Recycle Bin?"}else{"Move $count selected clips to the Recycle Bin?"}
 $title=if($count -eq 1){'Delete clip'}else{'Delete selected clips'}
 if($devPreview -and !$SmokeTest){$message+="`n`nDev opens the actual clip files. This also removes them from any regular GoopClip library using this folder."}
 $answer=(showAppMessage $message $title -Confirm)
 if($answer -ne 'Yes'){return}
 Add-Type -AssemblyName Microsoft.VisualBasic
 clearFramePreview;closeLiveMix;$script:activeClip='';$script:mixPending=$null
 $Player.Close();$Player.Source=$null;setPlaybackState $false;$Timeline.IsEnabled=$false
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
$Library.ContextMenu.Items[1].Add_Click({guard {Remove-LibraryClips -clip $Library.ContextMenu.Items[1].Tag}})
$DeleteSelected.Add_Click({guard {Remove-LibraryClips -Bulk}})
$Library.Add_PreviewKeyDown({param($sender,$e) if($e.Key -eq 'Delete'){$e.Handled=$true;if($Library.SelectedItems.Count -eq 1){guard {Remove-LibraryClips -clip $Library.SelectedItem}}else{$JobStatus.Text='Use Delete selected to remove multiple clips.'}}})
function dragSelectedFiles($source){
 if($script:keeps.Count -or $script:masks.Count -or $script:mutes.Count){$JobStatus.Text='Drag files sends unedited originals. Export your edited clip instead.';return}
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
 if(!$row){$ClipTitle.Text='Select a clip';$ClipTitle.ToolTip='Select a clip';$ClipGame.Text='';$FavoriteClip.IsEnabled=$false;$RenameClip.IsEnabled=$false;$EditTags.IsEnabled=$false;$BookmarkList.IsEnabled=$false;return}
 $ClipTitle.Text=$row.Title
 $ClipGame.Text=$row.Subtitle
 $ClipGame.Visibility=if($row.Subtitle){'Visible'}else{'Collapsed'}
 $FavoriteClip.IsEnabled=$Library.SelectedItems.Count -eq 1;$RenameClip.IsEnabled=$Library.SelectedItems.Count -eq 1;$EditTags.IsEnabled=$Library.SelectedItems.Count -eq 1;$BookmarkList.IsEnabled=$Library.SelectedItems.Count -eq 1
 $ClipTitle.ToolTip=if($RenameClip.IsEnabled){"$($row.Title)`nDouble-click to rename"}else{$row.Title}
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
function Stop-ObsoleteStrip {
 if($script:stripCancel -and $script:stripRunning.Time -lt 0){$script:stripCancel.Cancel()}
}
function resetEditorExtras($row){
 if($Timeline.ContextMenu){$Timeline.ContextMenu.IsOpen=$false}
 $script:keeps=@();$script:masks=@();$script:mutes=@();$script:audioRangeMuted=$false;$script:primaryRangeId=1;$script:editTarget=$null;$Timeline.ContextMenu=$null
 if($script:exportOriginal){setExportPreset 'Original'}
 $blackPreview.Visibility='Collapsed';$editLayer.Children.Clear()
 $script:editRevision++
 Stop-ObsoleteStrip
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
 $Filmstrip.Children.Clear();$Filmstrip.Visibility='Visible';$script:stripPending=$null;$script:stripRequested=$null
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
 param($file,$duration,$folder,$customTime,$cancellation)
 $ffmpegPath=(Get-Command ffmpeg.exe -CommandType Application -ErrorAction Stop|Select-Object -First 1).Source
 $count=if($customTime -ge 0){1}else{8}
 for($i=0;$i -lt $count;$i++){
  if($cancellation.IsCancellationRequested){return}
  $at=if($customTime -ge 0){$customTime}else{($i+.5)*$duration/$count}
  $time=[math]::Max(0,[math]::Min($at,[math]::Max(0,$duration-.05))).ToString('0.000000',[Globalization.CultureInfo]::InvariantCulture)
  $out=Join-Path $folder ("$i.jpg")
  $decode=@('-ss',$time,'-i',$file,'-map','0:v:0','-frames:v','1','-vf','scale=320:-2','-threads','1','-f','image2',$out)
  [void][GoopMediaHelpers]::DecodePreview($ffmpegPath,$decode,$cancellation)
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
     updatePreview $req.Row -ReloadImage
     $script:signature=$null;refresh
     $JobStatus.Text='Custom thumbnail saved.'
    }else{$JobStatus.Text='Could not decode the selected thumbnail frame.'}
   }elseif(!$script:stripCancel.IsCancellationRequested -and $req.Row.FullName -eq $script:activeClip -and $req.Row.SecondsFile -eq $script:activeRevision){
    $Filmstrip.Children.Clear()
    for($i=0;$i -lt 8;$i++){
     $img=New-Object Windows.Controls.Image;$img.Stretch='UniformToFill';$img.Source=readPreview (Join-Path $script:stripFolder "$i.jpg");[void]$Filmstrip.Children.Add($img)
    }
    if(!$script:isFullscreen){$Filmstrip.Visibility='Visible'}
   }
  }catch{Write-Warning $_.Exception.Message}finally{
   $script:stripTask.Dispose();$script:stripTask=$null;$script:stripAsync=$null;$script:stripRunning=$null
   $script:stripCancel.Dispose();$script:stripCancel=$null
   Remove-Item -LiteralPath $script:stripFolder -Recurse -Force -ErrorAction SilentlyContinue
  }
 }
 if(!$script:stripTask -and !$script:quit -and $w.IsVisible -and $w.WindowState -ne 'Minimized'){
  $req=if($script:customPending){$r=$script:customPending;$script:customPending=$null;$r}else{$r=$script:stripPending;$script:stripPending=$null;$r}
  if($req){
   if($req.Time -lt 0 -and ($req.Row.FullName -ne $script:activeClip -or $req.Row.SecondsFile -ne $script:activeRevision)){return}
   $script:stripRunning=$req;$script:stripFolder=Join-Path $state ('strip-'+[guid]::NewGuid().ToString('N'));[void][IO.Directory]::CreateDirectory($script:stripFolder)
   $script:stripCancel=[Threading.CancellationTokenSource]::new()
   $script:stripTask=[PowerShell]::Create()
   $null=$script:stripTask.AddScript($stripWorker.ToString()).AddArgument($req.Row.FullName).AddArgument($req.Duration).AddArgument($script:stripFolder).AddArgument($req.Time).AddArgument($script:stripCancel.Token)
   $script:stripAsync=$script:stripTask.BeginInvoke()
  }
 }
}
function renameClip {
 if($Library.SelectedItems.Count -ne 1){throw 'Select one clip to rename.'}
 $f=$Library.SelectedItem;if(!$f){return}
 Add-Type -AssemblyName Microsoft.VisualBasic
 $m=clipMeta $f
 $title=showTextPrompt 'Enter a display title (the original filename remains unchanged).' 'Rename clip' $f.Title
 if(!$title.Trim()){return}
 $m.Title=$title.Trim();writeClipMetadata;$script:signature=$null;refresh;if($Library.SelectedItem){updateClipHeading $Library.SelectedItem}
}
$Library.ContextMenu.Items[2].Add_Click({guard {renameClip}})
$RenameClip.Add_Click({guard {renameClip}})
function Invoke-ClipTitleRename([int]$clickCount){
 if($clickCount -ne 2 -or !$RenameClip.IsEnabled -or $Library.SelectedItems.Count -ne 1 -or !$Library.SelectedItem){return $false}
 guard {renameClip}
 return $true
}
$ClipTitle.Add_MouseLeftButtonDown({param($sender,$e)
 if(Invoke-ClipTitleRename $e.ClickCount){$e.Handled=$true}
})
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
function Update-ShareSummary {
 if($script:exportOriginal){return}
 $mb=0
 if(![int]::TryParse($Limit.Text,[ref]$mb) -or $mb -lt 1 -or $mb -gt 1000){
  $PresetHint.Text='Enter a whole number from 1 to 1000 MB.'
  return
 }
 $PresetHint.Text="$mb MB max  /  $($ExportHeight.SelectedItem)p  /  $($ExportFps.SelectedItem) FPS" + [Environment]::NewLine + "$($ExportCodec.SelectedItem) with current mix"
}
function Select-ShareSize([string]$choice){
 $custom=$choice -eq 'Custom'
 $Limit.Visibility=if($custom){'Visible'}else{'Collapsed'}
 if(!$custom){$Limit.Text=$choice}
 foreach($tile in $SizeChoices.Children){
  $active=$tile.Tag -eq $choice
  $tile.SetResourceReference([Windows.Controls.Control]::BackgroundProperty,$(if($active){'Accent'}else{'Surface'}))
  $tile.SetResourceReference([Windows.Controls.Control]::ForegroundProperty,$(if($active){'Ink'}else{'Text'}))
 }
 Update-ShareSummary
}
function Test-ShareSizes([string[]]$values){
 if($values.Count -ne 5 -or ($values | Sort-Object -Unique).Count -ne 5){return $false}
 foreach($v in $values){if($v -notmatch '^([1-9][0-9]{0,2}|1000)$'){return $false}}
 return $true
}
function Set-ShareShortcut($button,[string]$value){
 $sizes=@($SizeChoices.Children | Select-Object -First 5 -ExpandProperty Tag)
 $sizes[$SizeChoices.Children.IndexOf($button)]=$value.Trim()
 if(!(Test-ShareSizes $sizes)){throw 'Choose a unique whole number from 1 to 1000 MB.'}
 $next=$prefs.Clone()
 $next.ShareSizes=$sizes -join ','
 writeProfile $next
 $prefs.ShareSizes=$next.ShareSizes
 $button.Content=$button.Tag=$value.Trim()
 $button.RaiseEvent([Windows.RoutedEventArgs]::new([Windows.Controls.Button]::ClickEvent))
}
$shareSizes=$prefs.ShareSizes -split ','
if(!(Test-ShareSizes $shareSizes)){$shareSizes=@('10','25','50','100','500')}
$shareSizes+='Custom'
foreach($sizeOption in $shareSizes){
 $tile=New-Object Windows.Controls.Button
 $tile.Content=$tile.Tag=$sizeOption
 $tile.Padding='1,7';$tile.FontSize=12
 if($sizeOption -ne 'Custom'){
  $tile.ToolTip='Right-click to change this size'
  $tile.Add_PreviewMouseRightButtonUp({param($sender,$e)
   $e.Handled=$true
   guard {
    $value=showTextPrompt 'Enter a unique target size in MB (1 to 1000).' 'Change size preset' $sender.Tag
    if($value){Set-ShareShortcut $sender $value}
   }
  })
 }
 $tile.Add_Click({param($sender,$e)
  $script:exportOriginal=$false
  setExportBusy $false
  Select-ShareSize $sender.Tag
  if($sender.Tag -eq 'Custom'){[void]$Limit.Focus();$Limit.SelectAll()}
 })
 [void]$SizeChoices.Children.Add($tile)
}
$Limit.Add_TextChanged({Update-ShareSummary})
foreach($picker in @($ExportHeight,$ExportFps,$ExportCodec)){$picker.Add_SelectionChanged({Update-ShareSummary})}
Select-ShareSize $(if($shareSizes -contains $Limit.Text){$Limit.Text}else{'Custom'})
function setExportBusy([bool]$busy){
 foreach($control in @($Export,$CopyExport,$SizeChoices,$DiscordPreset,$YoutubePreset,$OriginalPreset)){$control.IsEnabled=!$busy}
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
 if($preset -eq 'Discord'){$ExportCodec.SelectedItem='H.264';$Limit.Text='10';$ExportHeight.SelectedItem='720';$ExportFps.SelectedItem='60'}
 elseif($preset -eq 'YouTube'){$Limit.Text='1000';$ExportHeight.SelectedItem='1080';$ExportFps.SelectedItem='60'}
 elseif($script:keeps.Count -or $script:masks.Count -or $script:mutes.Count){$PresetHint.Text='Source resolution: render edits and mixer levels. Video will be re-encoded.'}
 else{$PresetHint.Text='Original quality: full clip, all original tracks; trim and mixer edits are not applied.'}
 if($script:exportOriginal){
  $Limit.Visibility='Collapsed'
  foreach($tile in $SizeChoices.Children){$tile.SetResourceReference([Windows.Controls.Control]::BackgroundProperty,'Surface');$tile.SetResourceReference([Windows.Controls.Control]::ForegroundProperty,'Text')}
 }else{Select-ShareSize $(if($SizeChoices.Children.Tag -contains $Limit.Text){$Limit.Text}else{'Custom'})}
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
 $ok=dialogActions $modal 'Export anyway' -Confirm
 $ok.Add_Click({$dialog.DialogResult=$true}.GetNewClosure())
 return ($dialog.ShowDialog() -eq $true)
}
function Edit-Time([double]$time){$time.ToString('0.#########',[Globalization.CultureInfo]::InvariantCulture)}
function Get-VideoEdits {
 $effects=@()
 foreach($r in $script:masks){
  $a=Edit-Time ([math]::Max(0.0,$r.A-.001));$b=Edit-Time ($r.B+.001)
  $effects+="drawbox=x=0:y=0:w=iw:h=ih:color=black:t=fill:enable='between(t,$a,$b)'"
 }
 $tests=@();$offsets=@();$last=0.0
 foreach($r in @(Get-Keeps)){
  $a=Edit-Time $r.A;$b=Edit-Time $r.B;$gap=Edit-Time ($r.A-$last)
  $tests+="gte(t,$a)*lt(t,$b)"
  $offsets+="gte(T,$a)*$gap"
  $last=$r.B
 }
 $effects+="select='"+($tests -join '+')+"'"
 $effects+="setpts='PTS-("+($offsets -join '+')+")/TB'"
 $effects -join ','
}
function Get-AudioCuts($source,$prefix,$output){
 $ranges=@(Get-Keeps)
 $graph=@();$links='';$ends=''
 if($script:mutes.Count){
  $tests=@(foreach($r in $script:mutes){$a=Edit-Time $r.A;$b=Edit-Time $r.B;"gte(t,$a)*lt(t,$b)"})
  # aeval evaluates each audio sample instead of entire decoded frames.
  $graph+="${source}aeval=exprs='val(ch)*not($($tests -join '+'))':c=same[${prefix}muted]"
  $source="[${prefix}muted]"
 }
 foreach($idx in 0..($ranges.Count-1)){$links+="[${prefix}i$idx]"}
 if($ranges.Count -gt 1){$graph+="${source}asplit=$($ranges.Count)$links"}
 for($idx=0;$idx -lt $ranges.Count;$idx++){
  $r=$ranges[$idx];$a=Edit-Time $r.A;$b=Edit-Time $r.B
  $inputTag=if($ranges.Count -eq 1){$source}else{"[${prefix}i$idx]"}
  $out=if($ranges.Count -eq 1){$output}else{"[${prefix}o$idx]"}
  $graph+="${inputTag}atrim=start=${a}:end=$b,asetpts=PTS-STARTPTS$out"
  $ends+=$out
 }
 if($ranges.Count -gt 1){$graph+="${ends}concat=n=$($ranges.Count):v=0:a=1$output"}
 $graph -join ';'
}
function Get-EditAudio($row,[switch]$KeepStems){
 if(!$row.TracksFile -or ![IO.File]::Exists($row.TracksFile)){throw 'Wait for audio track detection before rendering edits.'}
 $meta=Get-Content -LiteralPath $row.TracksFile -Raw|ConvertFrom-Json
 if(!$meta.PSObject.Properties['streams']){throw 'Cannot verify source audio tracks.'}
 $streams=@($meta.streams)
 if(!$streams.Count){return [pscustomobject]@{Graph='';Maps=@()}}
 $filter=mixFilter
 $graph=@();$source='[0:a:0]'
 if($filter){$graph+=$filter.Replace('[mix]','[leveled]');$source='[leveled]'}
 $graph+=Get-AudioCuts $source 'm' '[mix]'
 $maps=@('-map','[mix]','-metadata:s:a:0','handler_name=GoopClip Mix','-disposition:a:0','default')
 if($KeepStems){
  $n=0
  for($idx=0;$idx -lt $streams.Count;$idx++){
   $name=[string]$streams[$idx].tags.handler_name
   if(!$name.StartsWith('GoopClip Stem: ')){continue}
   $n++
   $graph+=Get-AudioCuts "[0:a:$idx]" "s$n" "[stem$n]"
   $maps+=@('-map',"[stem$n]","-metadata:s:a:$n","handler_name=$name","-disposition:a:$n",'0')
  }
 }
 [pscustomobject]@{Graph=($graph -join ';');Maps=$maps}
}
function Get-RenderArguments($row,$encArgs,$file,[switch]$KeepStems){
 $audio=Get-EditAudio $row -KeepStems:$KeepStems
 $video=Get-VideoEdits
 # select can clear frame-rate metadata. Restore the probed rate for source-size saves.
 $ratePath=$row.SecondsFile+'.fps'
 if([IO.File]::Exists($ratePath)){
  $rate=[IO.File]::ReadAllText($ratePath).Trim()
  if($rate -match '^([1-9][0-9]*)/([1-9][0-9]*)$'){
   $hz=[double]$Matches[1]/[double]$Matches[2]
   if($hz -ge 1 -and $hz -le 300){$video+=",fps=$rate"}
  }
 }
 $list=@('-hide_banner','-loglevel','error','-nostdin','-n','-i',$row.FullName,'-map','0:v:0','-vf',$video)
 if($audio.Graph){$list+=@('-filter_complex',$audio.Graph)+$audio.Maps}
 $list+=@($encArgs)+@('-t',(Edit-Time (Get-EditLength)),'-c:a','aac','-b:a','192k','-progress','pipe:1','-nostats','-movflags','+faststart',$file)
 if(($list -join ' ').Length -gt 30000){throw 'Too many edits for one render. Save a shorter edit first.'}
 $list
}

function newJob($kind,[switch]$CopyWhenReady){
 if($Library.SelectedItems.Count -ne 1){throw 'Select one clip to trim or compress. Use Drag files for multiple original clips.'}
 if($script:diagWorker){throw 'Wait for diagnostics to finish before exporting or trimming.'}
 if($script:jobTask){throw 'Another clip job is running.'}
 $f=$Library.SelectedItem;if(!$f){throw 'Select a clip first.'}
 $uid=[guid]::NewGuid().ToString('N').Substring(0,8)
 $edited=($script:keeps.Count -or $script:masks.Count -or $script:mutes.Count)
 $script:jobRevision=$script:editRevision
 if($edited -and (!$Timeline.IsEnabled -or $f.FullName -ne $script:activeClip)){throw 'Wait for the selected clip to load.'}
 if($kind -eq 'Trim' -or ($edited -and $script:exportOriginal)){
 checkStorage ((Get-Item -LiteralPath $f.FullName).Length)
 if(!$Player.NaturalDuration.HasTimeSpan){throw 'Wait for playback to load.'}
 $endPos=if($null -eq $script:end){$Player.NaturalDuration.TimeSpan.TotalSeconds}else{$script:end}
 if($endPos -le $script:begin){throw 'Set the end after the start.'}
 $dest=Join-Path $prefs.Folder "$($f.BaseName)-trim-$uid.mp4"
 $script:tempTrim=Join-Path $prefs.Folder "$uid.tmp.mp4"
 $encArgs=switch($prefs.Encoder){'h264_nvenc' {@('-c:v','h264_nvenc','-preset','p1','-cq','19')} 'h264_amf' {@('-c:v','h264_amf','-quality','speed','-b:v','25M')} 'h264_qsv' {@('-c:v','h264_qsv','-preset','veryfast','-b:v','25M')} default {@('-c:v','libx264','-preset','veryfast','-crf','19')}}
 if($edited){
  $file=$script:tempTrim
  if($kind -eq 'Export'){
   $dir=Join-Path $prefs.Folder 'Exports';[void][IO.Directory]::CreateDirectory($dir)
   $dest=Join-Path $dir "$($f.GameKey)-edited-$uid.mp4";$file=$dest
   $script:exportSource=$f.FullName;Invalidate-Edit;$script:jobRevision=$script:editRevision
  }
  $argsList=@(Get-RenderArguments $f $encArgs $file -KeepStems:($kind -eq 'Trim'))
  $script:jobTask=launch 'ffmpeg.exe' $argsList $kind
 }else{
 $argsList=@('-hide_banner','-loglevel','error','-nostdin','-n','-ss',(decimalArg $script:begin),'-i',$f.FullName,'-t',(decimalArg ($endPos-$script:begin)),'-map','0:v:0','-map','0:a:0?')+@($encArgs)+@('-c:a','aac','-b:a','192k','-movflags','+faststart',$script:tempTrim)
 $filter=mixFilter
 if($filter){$idx=[array]::IndexOf($argsList,'0:a:0?')-1;$argsList=@($argsList[0..($idx-1)])+@('-filter_complex',$filter,'-map','[mix]')+@($argsList[($idx+2)..($argsList.Count-1)])}
 $script:jobTask=launch 'ffmpeg.exe' $argsList 'Trim'
 }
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
 if(!(confirmDiscordQuality $cap (Get-EditLength) ([int]$ExportHeight.SelectedItem) ([int]$ExportFps.SelectedItem))){return}
 $exportArgs=@('export',$f.FullName,$dest,$cap,$ExportHeight.SelectedItem,$ExportFps.SelectedItem)
 if($edited){$editAudio=Get-EditAudio $f}
 elseif($script:begin -gt 0 -or $script:end -lt $script:length){$exportArgs+=@((decimalArg $script:begin),(decimalArg $script:end))}
 $prefs.Limit=$Limit.Text
 $prefs.ExportHeight=[string]$ExportHeight.SelectedItem
 $prefs.ExportFps=[string]$ExportFps.SelectedItem
 $prefs.ExportCodec=[string]$ExportCodec.SelectedItem
 writeProfile $prefs
 $Drag.Visibility='Collapsed'
 $script:exported=$null
 $ExportPreview.Source=$null
 $script:exportSource=$f.FullName
 $env:GOOPCLIP_ENCODER=$prefs.Encoder
 $env:GOOPCLIP_MIX_FILTER=mixFilter
 $env:GOOPCLIP_EXPORT_CODEC=switch($prefs.ExportCodec){'HEVC (NVENC)'{'hevc_nvenc'} 'AV1 (NVENC)'{'av1_nvenc'} default{$null}}
 try{
  if($edited){
   $env:GOOPCLIP_EDIT_VIDEO=Get-VideoEdits
   $env:GOOPCLIP_EDIT_LENGTH=Edit-Time (Get-EditLength)
   $env:GOOPCLIP_MIX_FILTER=if($editAudio.Graph){$editAudio.Graph}else{$null}
  }
  $script:jobTask=launch $engine $exportArgs 'Export'
 }finally{$env:GOOPCLIP_MIX_FILTER=$null;$env:GOOPCLIP_EDIT_VIDEO=$null;$env:GOOPCLIP_EDIT_LENGTH=$null;$env:GOOPCLIP_EXPORT_CODEC=$null}
 $Drag.IsEnabled=$false
 }
 $script:destination=$dest;$JobStatus.Text="$kind in progress..."
 if($kind -eq 'Export'){$script:jobTask | Add-Member -NotePropertyName CopyWhenReady -NotePropertyValue ([bool]$CopyWhenReady);$script:exportDuration=if($edited){Get-EditLength}elseif($script:exportOriginal){$script:length}else{$script:end-$script:begin};$ExportProgress.Value=0;$ExportProgress.IsIndeterminate=$true;$ExportStatus.Text='Preparing export...';setExportBusy $true}
}
$OpenRecycleBin.Add_Click({guard {
 Start-Process -FilePath (Join-Path $env:WINDIR 'explorer.exe') -ArgumentList 'shell:RecycleBinFolder'
 $JobStatus.Text='Right-click a clip in the Windows Recycle Bin and choose Restore.'
}})
function Get-QuickActions {
 if($Workspace.Visibility -eq 'Visible'){
  'Share a clip'
  'Search the library'
 }
 'Export history'
 'Diagnostics'
 foreach($page in $sections.Keys){
  "Settings / $page"
  foreach($entry in $sections[$page]){
   $key,$caption=$entry.Split('|',2)
   if($fieldsMap[$key]){"$page / $caption"}
  }
 }
}
function Show-QuickActions {
 $menu=newThemedDialog 'Find actions and settings' 490
 $query=New-Object Windows.Controls.TextBox
 [Windows.Automation.AutomationProperties]::SetName($query,'Search actions and settings')
 [void]$menu.Panel.Children.Add($query)
 dialogLabel $menu.Panel 'Type to filter. Enter opens the first match. Esc closes.'
 $results=New-Object Windows.Controls.StackPanel
 $matchesScroll=New-Object Windows.Controls.ScrollViewer
 $matchesScroll.MaxHeight=320;$matchesScroll.VerticalScrollBarVisibility='Auto';$matchesScroll.Content=$results
 [void]$menu.Panel.Children.Add($matchesScroll)
 $empty=New-Object Windows.Controls.TextBlock
 $empty.Text='No matches. Try audio, theme or export.';$empty.Margin='4,10'
 [void]$menu.Panel.Children.Add($empty)
 $actions=@(Get-QuickActions)
 $filterActions={
  $results.Children.Clear();$matchesScroll.ScrollToTop()
  foreach($label in $actions){
   if($label.IndexOf($query.Text.Trim(),[StringComparison]::OrdinalIgnoreCase) -lt 0){continue}
   $item=New-Object Windows.Controls.Button
   $item.Content=$label;$item.HorizontalContentAlignment='Left'
   $item.IsDefault=$results.Children.Count -eq 0
   $item.Add_Click({param($sender,$e)$menu.Window.Tag=$sender.Content;$menu.Window.DialogResult=$true})
   [void]$results.Children.Add($item)
  }
  $empty.Visibility=if($results.Children.Count){'Collapsed'}else{'Visible'}
 }
 $query.Add_TextChanged($filterActions)
 & $filterActions
 $menu.Window.Add_ContentRendered({
  [void]$query.Focus()
  if($SmokeTest){
   try{
    $query.Text='Settings / Audio'
    if($results.Children.Count -eq 1){$results.Children[0].RaiseEvent([Windows.RoutedEventArgs]::new([Windows.Controls.Button]::ClickEvent))}
   }finally{if($menu.Window.IsVisible){$menu.Window.Close()}}
  }
 })
 $menu.Window.Add_PreviewKeyDown({param($sender,$e)if($e.Key -eq 'Escape'){$sender.Close()}})
 if(!$menu.Window.ShowDialog()){return}
 $picked=$menu.Window.Tag
 switch($picked){
  'Share a clip' {$Drawer.Visibility='Visible'}
  'Search the library' {
   $Drawer.Visibility='Collapsed'
   if($prefs.LibraryHidden -eq 'On'){$LibraryToggle.RaiseEvent([Windows.RoutedEventArgs]::new([Windows.Controls.Button]::ClickEvent))}
   $w.UpdateLayout();[void]$ClipSearch.Focus();$ClipSearch.SelectAll()
  }
  'Export history' {$historyButton.RaiseEvent([Windows.RoutedEventArgs]::new([Windows.Controls.Button]::ClickEvent))}
  'Diagnostics' {$Diagnostics.RaiseEvent([Windows.RoutedEventArgs]::new([Windows.Controls.Button]::ClickEvent))}
  default {
   if($SettingsPane.Visibility -ne 'Visible'){$SettingsButton.RaiseEvent([Windows.RoutedEventArgs]::new([Windows.Controls.Button]::ClickEvent))}
   $page,$caption=$picked -split ' / ',2
   if($page -eq 'Settings'){selectSettingsPage $caption;return}
   selectSettingsPage $page
   $w.UpdateLayout()
   foreach($entry in $sections[$page]){
    $key,$title=$entry.Split('|',2)
    if($title -eq $caption){$field=$fieldsMap[$key];$field.BringIntoView();[void]$field.Focus();break}
   }
  }
 }
}
$QuickFind.Add_Click({guard {Show-QuickActions}})
$w.Add_PreviewKeyDown({param($sender,$e)
 if($e.Key -eq 'K' -and $e.KeyboardDevice.Modifiers -eq 'Control' -and !$script:isFullscreen -and !$script:dragMode -and $ReviewPane.Visibility -ne 'Visible'){
  $e.Handled=$true
  if(!$e.IsRepeat){guard {Show-QuickActions}}
 }
})
$SettingsButton.Add_Click({
 if($SettingsPane.Visibility -eq 'Visible'){if(!(flushSettingsSave)){return};$SettingsPane.Visibility='Collapsed';$Workspace.Visibility='Visible';$SettingsButton.Content='Settings'}
 else{$Workspace.Visibility='Collapsed';$SettingsPane.Visibility='Visible';$SettingsButton.Content='Back to clips'}
})
$Share.Add_Click({guard {
 $Drawer.Visibility=if($Drawer.Visibility -eq 'Visible'){'Collapsed'}else{'Visible'}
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
function Copy-ShareResult([string]$path){
 if(!$script:exported -or $path -ne $script:exported){return 'Export saved. Clip or edits changed, so nothing was copied.'}
 try{
  $files=New-Object Collections.Specialized.StringCollection
  [void]$files.Add($path)
  [Windows.Clipboard]::SetFileDropList($files)
  return 'Video copied. Paste with Ctrl+V.'
 }catch{return 'Video saved. Clipboard busy, drag the file below instead.'}
}
$CopyExport.Add_Click({guard {newJob 'Export' -CopyWhenReady}})
$CloseShare.Add_Click({$Drawer.Visibility='Collapsed'})
$Trim.Add_Click({guard {newJob 'Trim'}});$Export.Add_Click({guard {newJob 'Export'}})
$dragVideo={param($sender,$e)
 if($sender -eq $Player){
  if(!$script:videoPress -or $e.LeftButton -ne 'Pressed' -or (Test-VideoClick $script:videoPress ($e.GetPosition($sender)))){return}
  $script:videoPress=$null
 }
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
 $bannerCard.Padding='18,10'
 $banner.Width=280;$banner.MinHeight=76;$banner.SizeToContent='Height';$bannerText.Text=$message;$bannerText.FontSize=17
 switch($style){
   'Compact' {$banner.Width=210;$banner.MinHeight=48}
   'Accent strip' {$bannerCard.BorderThickness='5,0,0,0';$bannerCard.CornerRadius='6'}
   'Mini pill' {$banner.Width=150;$banner.MinHeight=32;$bannerText.FontSize=13;$bannerCard.Padding='9,4';$bannerCard.CornerRadius='16'}
   'Slim accent' {$banner.Width=170;$banner.MinHeight=30;$bannerText.FontSize=13;$bannerCard.Padding='7,4';$bannerCard.BorderThickness='3,0,0,0';$bannerCard.CornerRadius='5'}
   'Tiny outline' {$banner.Width=134;$banner.MinHeight=28;$bannerText.FontSize=12;$bannerCard.Padding='6,3';$bannerCard.BorderThickness='1';$bannerCard.CornerRadius='8'}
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
   if($Toggle.IsEnabled){$Dot.Fill='MediumSeaGreen';$Status.Text="Replay active  |  Last $($script:activeCaptureSeconds)s  |  $($script:livePrefs.Hotkey)$(if($script:activeProfile){"  |  $script:activeProfile"})";$tray.Text='GoopClip - Replay active'}
  }elseif($line -like 'Auto audio waiting*' -or $line -like 'Auto audio attach failed*'){
   $JobStatus.Text=$line
  }elseif($line -eq 'Replay stop requested.'){
   $script:manualStopped=$true;$script:replayRetryAt=$null
  }elseif($line -like 'Recording session: *'){
   $script:recordSession=$line
  }elseif($line -eq 'Recording started.'){
   $ManualRecord.Content='Stop recording';Update-CaptureNotice;$JobStatus.Text='Manual recording started'
   if($prefs.RecordNotify -eq 'On'){showSaveBanner $prefs.BannerStyle 'Recording started';if($prefs.SaveSound -eq 'On'){playSaveTone $prefs.SoundChoice}}
  }elseif($line -like 'Recording stopping*'){
   $ManualRecord.Content='Finishing recording...';$ManualRecord.IsEnabled=$false
   if($prefs.RecordNotify -eq 'On'){showSaveBanner $prefs.BannerStyle 'Recording stopped - saving';if($prefs.SaveSound -eq 'On'){playSaveTone $prefs.SoundChoice}}
  }elseif($line -eq 'Recording saved.' -or $line -like 'Recording rejected:*' -or $line -like 'Recording failed:*'){
   if($line -eq 'Recording saved.'){$script:recordSession=$null}
   $ManualRecord.Content='Record';$ManualRecord.IsEnabled=$true;Update-CaptureNotice;$JobStatus.Text=$line
   if($prefs.RecordNotify -eq 'On'){showSaveBanner $prefs.BannerStyle $line}
  }elseif($line -like 'Replay metrics:*'){$script:replayMetrics=$line
  }elseif($line -like 'Encoder metrics:*'){$script:encoderMetrics=$line
   if($prefs.HoverHelp -eq 'On'){$Status.ToolTip=$script:replayMetrics+[Environment]::NewLine+$line}
  }elseif($line -match '^Clip accepted: (\d+)s$'){
   $seconds=$Matches[1]
   $message=if($prefs.BannerPreset -eq 'Custom'){$prefs.BannerText}else{$prefs.BannerPreset}
   if($prefs.SaveBanner -eq 'On'){$suffix=" - $($seconds)s";$message=[string]$message;if($message.Length -gt (120-$suffix.Length)){$message=$message.Substring(0,120-$suffix.Length)};showSaveBanner $prefs.BannerStyle ($message+$suffix)}
   if($prefs.SaveSound -eq 'On'){playSaveTone $prefs.SoundChoice}
   $JobStatus.Text='Saving clip...'
  }elseif($line -like 'Saved *'){
   $JobStatus.Text=('Clip saved at {0:t}' -f (Get-Date))
   try{warmSavedClip $line.Substring(6)}catch{Write-Warning $_.Exception.Message}
   $script:signature=$null
   if($w.IsVisible -and $w.WindowState -ne 'Minimized'){refresh}
  }elseif($line -like 'Clip rejected:*' -or $line -like 'Clip failed:*'){
   $JobStatus.Text=$line
   if($prefs.SaveBanner -eq 'On'){showSaveBanner $prefs.BannerStyle $line}
  }elseif($line -like 'Clip source *'){trackSource $line}
 }
}
$script:reviewGames=@{}
$ReviewPane=$w.FindName('ReviewPane')
$ReviewRows=$w.FindName('ReviewRows')
$ReviewContinue=$w.FindName('ReviewContinue')
function Close-GameReview {
 $ReviewPane.Visibility='Collapsed'
 $ReviewRows.ItemsSource=$null
 $RootLayout.IsEnabled=$true
 $script:trayIdle.Restart()
}
$ReviewContinue.Add_Click({Close-GameReview})
$ReviewRows.AddHandler([Windows.Controls.Button]::ClickEvent,[Windows.RoutedEventHandler]{
 param($sender,$e)
 $clip=$e.OriginalSource.DataContext
 if(!$clip -or ![IO.File]::Exists($clip.FullName)){return}
 guard {
  Close-GameReview
  $SettingsPane.Visibility='Collapsed';$Workspace.Visibility='Visible';$SettingsButton.Content='Settings'
  if(!($Library.Items|Where-Object FullName -eq $clip.FullName)){
   $script:selectedGame='All games';$ClipSearch.Clear();$searchDelay.Stop()
   $script:favoritesOnly=$false;$FavoritesFilter.Content=[string][char]0x2606+' Show favorites'
   $TagFilter.SelectedItem='All tags';$script:signature=$null;refresh
  }
  $Library.SelectedItem=$clip
  $Library.ScrollIntoView($clip)
 }
})
$script:seenSources=@{}
$script:replayRetryAt=$null;$script:replayRetries=0
function shouldDeferAutoReplay([bool]$visible,[bool]$startupChecking,[bool]$promptPending,[bool]$promptOpen,[bool]$installing){
 return ($installing -or $promptOpen -or ($visible -and ($startupChecking -or $promptPending)))
}
function autoReplayTick {
 $visible=$w.IsVisible -and $w.WindowState -ne 'Minimized'
 $startupChecking=$script:updateWorker -and $script:updateMode -eq 'Check' -and ([datetime]::UtcNow-$script:startupUpdateDeadline).TotalSeconds -lt 0
 $installing=[bool]($script:queuedUpdate -or ($script:updateMode -eq 'Install' -and $script:updateWorker))
 if(shouldDeferAutoReplay ([bool]$visible) ([bool]$startupChecking) ([bool]$script:offerPending) ([bool]$script:updatePromptOpen) $installing){return}
 if($script:setupWorker -or $script:setupDialog){return}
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
 $sourcePid=[int]$Matches[1];$path=$Matches[2] -replace '^\\\\\?\\',''
 if(!$sourcePid){return}
 $game=[IO.Path]::GetFileNameWithoutExtension($path) -replace '-clip-\d+-\d+.*$',''
 if($game -match '^(Desktop|Gameplay|chrome|msedge|firefox|brave|opera|discord|spotify|explorer|powershell|pwsh|GoopClip|steam|LeagueClient|RiotClientServices|WindowsTerminal|cmd|notepad|obs64)$'){return}
 if(!$script:reviewGames.ContainsKey($sourcePid)){
   $p=Get-Process -Id $sourcePid -ErrorAction SilentlyContinue
   $script:reviewGames[$sourcePid]=@{Process=$p;Game=$game;Files=@{}}
 }
 $script:reviewGames[$sourcePid].Files[$path]=$true
}
function reviewExitedGames {
 # A hidden or closed preview can have a pending switch with no MediaOpened
 # event to finish it. Do not let that stale flag suppress game-exit review.
 $visiblePreviewSwitch=$script:previewSwitch -and $Player.Source -and $w.IsVisible -and $w.WindowState -ne 'Minimized'
 if($script:quit -or $ReviewPane.Visibility -eq 'Visible' -or !$w.IsEnabled -or $script:resourceRun -or $script:dragMode -or $visiblePreviewSwitch){return}
 foreach($key in @($script:reviewGames.Keys)){
   $entry=$script:reviewGames[$key]
   if($entry.Process){
    try{if(!$entry.Process.HasExited){continue}}
    catch{
     $live=Get-Process -Id $key -ErrorAction SilentlyContinue
     if($live){$live.Dispose();continue}
    }
   }
   [void]$script:reviewGames.Remove($key)
   if($entry.Process){$entry.Process.Dispose()}
   if($prefs.ReviewAfterGame -ne 'On'){continue}
   $files=@($entry.Files.Keys|Where-Object {[IO.File]::Exists($_) -and [IO.Path]::GetDirectoryName($_) -eq $prefs.Folder.TrimEnd('\')})
   if(!$files.Count){continue}
   if($script:isFullscreen){setFullscreen $false}
   if($script:playing){Pause-EditorForBackground}
   if(!$w.IsVisible -or $w.WindowState -eq 'Minimized'){showMainWindow}
   else{$script:signature=$null;refresh}
   $rows=@($script:known.Values|Where-Object {$entry.Files.ContainsKey($_.FullName)}|Sort-Object Modified -Descending)
   if(!$rows.Count){continue}
   $w.FindName('ReviewGame').Text="$($entry.Game)  /  $($rows.Count) saved this session"
   $ReviewRows.ItemsSource=$rows
   $w.FindName('ReviewCard').MaxWidth=if($rows.Count -eq 1){510}else{900}
   $RootLayout.IsEnabled=$false;$ReviewPane.Visibility='Visible'
   $w.FindName('ReviewScroll').ScrollToTop()
   [void]$w.Activate();[void]$ReviewContinue.Focus()
   break
 }
}
# The launcher signals this event when the user opens an already-running app.
$script:showRequest=$null
try{$script:showRequest=[Threading.EventWaitHandle]::OpenExisting('Local\GoopClip.ShowWindow')}catch{}
function showMainWindow {
 if($script:quit){return}
 $script:trayIdle.Restart()
 $w.ShowInTaskbar=$true
 $w.WindowState=if($script:restoreMaximized -or $script:isFullscreen){'Maximized'}else{'Normal'}
 $script:restoreMaximized=$false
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
function Sync-ReplayEventTimer {
 if(!$eventTimer){return}
 $eventTimer.IsEnabled=[bool]($script:rec -or $prefs.ScreenshotHotkey)
 if(!$eventTimer.IsEnabled){$script:screenshotHeld=$false}
}
function screenshotTick {
 $shotKey=if($script:rec){$script:livePrefs.ScreenshotHotkey}else{$prefs.ScreenshotHotkey}
 if(!$shotKey){$script:screenshotHeld=$false;return}
 if($script:cachedShotKey -ne $shotKey){
  $script:shotParts=(canonicalReplayKey $shotKey).Split('+')
  $key=$script:shotParts[-1]
  $script:shotVK=if($key -match '^F(\d+)$'){111+[int]$Matches[1]}else{[int][char]$key}
  $script:cachedShotKey=$shotKey
 }
 $parts=$script:shotParts
 $pressed=[GoopForeground]::GetAsyncKeyState($script:shotVK) -lt 0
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
function Pause-EditorForBackground {
 if($script:playing -and !$script:dragMode -and !$script:previewSwitch -and $Player.Source){
  $script:point=$Player.Position.TotalSeconds
  Update-Playhead
 }
 $Player.Pause();setPlaybackState $false;syncLiveMix -Seek
}
function hideMainWindow {
 if($script:quit){return}
 if($w.WindowState -ne 'Minimized'){$script:restoreMaximized=($w.WindowState -eq 'Maximized')}
 try{Pause-EditorForBackground}catch{Write-Warning $_.Exception.Message}
 $w.ShowInTaskbar=$false
 $w.Hide()
}
$w.ShowInTaskbar=(!$StartInTray -or $SmokeTest)
# Count time since input in this window, not global keyboard/mouse activity.
$script:trayIdle=[Diagnostics.Stopwatch]::StartNew()
$w.Add_PreviewMouseDown({$script:trayIdle.Restart()})
$w.Add_PreviewMouseWheel({$script:trayIdle.Restart()})
$w.Add_PreviewKeyDown({$script:trayIdle.Restart()})
$w.Add_Activated({$script:trayIdle.Restart()})
$w.Add_PreviewMouseMove({if($script:trayIdle.ElapsedMilliseconds -ge 500){$script:trayIdle.Restart()}})
function Test-TraySleep([string]$setting,[double]$idleSeconds,[bool]$replaying,[bool]$busy){
 if(!$replaying -or $busy -or $setting -notmatch '^(1|2|5|10|15|30|60) minutes?$'){return $false}
 return $idleSeconds -ge (60*[int]$Matches[1])
}
function Invoke-TraySleep {
 if($ReviewPane.Visibility -eq 'Visible'){return}
 if($SmokeTest -or $script:quit -or !$script:rec -or !$w.IsVisible -or $w.WindowState -eq 'Minimized'){return}
 $busy=($script:playing -or $script:dragMode -or $script:previewSwitch -or $script:isFullscreen -or $script:diagWorker -or $script:resourceRun -or $script:settingsDirty -or $script:jobTask -or $script:recoveryTask -or $script:setupWorker -or $script:queuedUpdate -or !$w.IsEnabled -or $w.OwnedWindows.Count -or $w.IsMouseCaptureWithin -or $Library.ContextMenu.IsOpen -or $Timeline.ContextMenu.IsOpen)
 if($busy){$script:trayIdle.Restart();return}
 if(Test-TraySleep $prefs.TraySleep $script:trayIdle.Elapsed.TotalSeconds $true $false){hideMainWindow}
}
$w.Add_StateChanged({
 if($w.WindowState -ne 'Minimized'){$script:lastWindowMaximized=($w.WindowState -eq 'Maximized');return}
 try{Pause-EditorForBackground}catch{Write-Warning $_.Exception.Message}
 # Diagnostics deliberately measures a true taskbar-minimized phase.
 if($script:rec -and !$script:resourceRun -and !$SmokeTest){
  $script:restoreMaximized=$script:lastWindowMaximized
  [void]$w.Dispatcher.BeginInvoke([Windows.Threading.DispatcherPriority]::Normal,[Action]{
   if($script:rec -and !$script:resourceRun -and $w.WindowState -eq 'Minimized' -and $w.IsVisible){hideMainWindow}
  })
 }
})
$w.Add_StateChanged({Sync-EditorVisibility})
$w.Add_IsVisibleChanged({Sync-EditorVisibility})
$w.Add_Closed({[Windows.Threading.Dispatcher]::CurrentDispatcher.BeginInvokeShutdown([Windows.Threading.DispatcherPriority]::Background)})
$w.Add_Closing({param($sender,$eventArgs)
 # A normal window close is not an application exit. Defer hiding until
 # WPF has finished processing the canceled Closing event.
 if(!$SmokeTest -and !$script:quit){
  $eventArgs.Cancel=$true
  [void]$w.Dispatcher.BeginInvoke([Windows.Threading.DispatcherPriority]::Normal,[Action]{hideMainWindow})
  return
 }
 if($script:jobTask -or $script:rec -or $script:audioTask -or $script:recoveryTask){$eventArgs.Cancel=$true;$script:quit=$true;stopReplay;$JobStatus.Text='Finishing background work before exit';return}
 if($script:verifiedUpdate){
  try{[IO.File]::WriteAllLines($env:GOOPCLIP_UPDATE_REQUEST,[string[]]@($script:verifiedUpdate.Name,$script:verifiedUpdate.Hash))}
  catch{$eventArgs.Cancel=$true;$script:quit=$false;$script:verifiedUpdate=$null;$JobStatus.Text='Update could not start. Retry in Settings > Updates.'}
 }
})
$timer=New-Object Windows.Threading.DispatcherTimer;$timer.Interval=[timespan]::FromMilliseconds(400);$tick=0
$timer.Add_Tick({
 try{
 # Stop holding paused video and audio decoders during longer tray sessions.
 # Capture, hotkeys, manual recordings and exports run independently.
 if($script:editorHiddenAt -and !$script:parkedPlayback -and $Player.Source){Suspend-EditorMedia}
 if($script:audioTask -or $script:mixPending -or $script:stemPlayers.Count -or $script:playing){pumpLiveMix}
 if($script:waveTask -or $script:wavePending){pumpWaveforms}

 if($script:stripTask -or $script:stripPending -or $script:customPending){pumpEditorThumbnails}
 if($script:cacheTask -and $script:cacheAsync.IsCompleted){
  try{$null=$script:cacheTask.EndInvoke($script:cacheAsync)}catch{Write-Warning $_.Exception.Message}finally{$script:cacheTask.Dispose();$script:cacheTask=$null;$script:cacheAsync=$null}
 }
 pumpSetup
 if($script:setupPending -and $w.IsActive -and !$script:quit){
  $script:setupPending=$false
  [void]$w.Dispatcher.BeginInvoke([Windows.Threading.DispatcherPriority]::Normal,[Action]{if(!$script:quit){guard {captureSetup}}})
 }
 pumpDiagnostics
 pumpUpdates
 pumpQueuedUpdate
 if($script:offerPending -and !$script:resourceRun -and !$script:setupDialog -and !$SmokeTest -and $w.IsActive -and !$script:isFullscreen){guard {offerUpdate}}
 pumpRecovery
 pumpDuplicateScan

 if($script:showRequest -and $script:showRequest.WaitOne(0)){showMainWindow}
 $script:tick++
 if($script:tick -eq 1 -or ($script:tick % 5) -eq 0){
   if($w.IsVisible -and $w.WindowState -ne 'Minimized'){pollLibrary}
   if([datetime]::Today -ne $script:paletteDay){paint}
   if(!$SmokeTest -and !$script:resourceRun -and !$script:quit -and $prefs.UpdateChecks -eq 'On' -and !$script:updateWorker -and !$script:offerPending -and ([datetime]::UtcNow-$script:lastUpdateCheck).TotalHours -ge 6){checkUpdates}
   reviewExitedGames
   Invoke-TraySleep
   try{autoCleanupTick}catch{Write-Warning $_.Exception.Message}
   try{autoReplayTick}catch{
     $Status.Text="Automatic replay failed: $($_.Exception.Message)"
     $JobStatus.Text=$Status.Text
     $tray.Text='GoopClip - automatic replay failed'
     Write-Warning $Status.Text
   }
 }
 if($script:rec){
 if(([datetime]::Now-$script:replayStartedAt).TotalMinutes -gt 2){$script:replayRetries=0}
 if($rec.Process.HasExited){
  $rec.Process.WaitForExit()
  pumpReplayEvents
  $Status.ToolTip=$null
  $restartRequested=$script:restartCapture;$script:restartCapture=$false
  $old=$script:rec;$engineId=$old.Process.Id;$script:rec=$null;Sync-ReplayEventTimer;$ManualRecord.Content='Record';$ManualRecord.IsEnabled=$true;Remove-Item -LiteralPath $script:recordPath -ErrorAction SilentlyContinue;$Fields.IsEnabled=$true;$SettingsLock.Visibility='Collapsed';$Toggle.IsEnabled=$true;$Toggle.Content='Start replay';$Dot.Fill='Gray';$Status.Text="Replay off  |  $($prefs.Hotkey)";$tray.Text="GoopClip - Replay off";Update-LibrarySurface;Remove-Item -LiteralPath $stopPath -ErrorAction SilentlyContinue;try{finish $old}catch{
   $restartRequested=$false
   $JobStatus.Text=$_.Exception.Message
   scheduleReplayRetry
   try{recoverAfterExit $engineId}catch{$JobStatus.Text='Automatic recovery unavailable. Originals retained in Settings > Storage.'}
  }
  if($restartRequested -and !$script:quit -and !$script:queuedUpdate){startReplay}
 }
 }
 pumpExportProgress
 if($script:jobTask -and $jobTask.Process.HasExited){$old=$script:jobTask;$script:jobTask=$null;try{finish $old;if($old.Tag -eq 'Trim'){checkStorage 0;[IO.File]::Move($tempTrim,$destination);refresh}elseif($old.Tag -eq 'MixPreview'){if($Library.SelectedItem.FullName -eq $script:mixSource){$Player.Close();if($script:mixPreviewFile){Remove-Item -LiteralPath $script:mixPreviewFile -ErrorAction SilentlyContinue};$script:mixPreviewFile=$destination;$script:previewSwitch=$true;setPlaybackState $false;$Player.Source=[uri]$destination;$Player.Play();$Player.Pause()}else{Remove-Item -LiteralPath $destination -ErrorAction SilentlyContinue}}else{if($Library.SelectedItem.FullName -eq $script:exportSource -and $script:jobRevision -eq $script:editRevision){$script:exported=$destination;$Drag.IsEnabled=$true;$DragLabel.Text=('Drag exported video - {0:N2} MB' -f ((Get-Item -LiteralPath $destination).Length/1000000));$Drag.ToolTip=$destination;$Drag.Visibility='Visible';$id=[guid]::NewGuid().ToString('N');$pending.Enqueue([pscustomobject]@{FullName=$destination;Thumb=$null;Jpg=(Join-Path $cacheDir "$id.jpg");SecondsFile=(Join-Path $cacheDir "$id.duration");Clock='';Detail=''});Sync-PreviewTimer}};$JobStatus.Text="Ready: $destination";if($old.Tag -eq 'Export'){$ExportProgress.Value=100;$ExportStatus.Text='Your video is ready.';if($old.CopyWhenReady){$ExportStatus.Text=Copy-ShareResult $destination}}}catch{if($old.Tag -eq 'Export'){$ExportProgress.Value=0;$ExportStatus.Text=$_.Exception.Message;Remove-Item -LiteralPath $destination -ErrorAction SilentlyContinue;if($_.Exception.Message -match 'Could not meet file size limit|Target too small'){[void](showAppMessage 'The video could not fit the selected size limit. Try trimming the clip, reducing resolution or frame rate, or choosing a larger file limit.' 'Export size limit')}};throw}finally{if($old.Tag -eq 'Export'){$ExportProgress.IsIndeterminate=$false;setExportBusy $false};if($old.Tag -eq 'Trim'){Remove-Item -LiteralPath $tempTrim -ErrorAction SilentlyContinue}}}
 if($script:quit -and !$script:rec -and !$script:jobTask -and !$script:audioTask -and !$script:recoveryTask){$w.Close()}
 }catch{$JobStatus.Text=$_.Exception.Message;$Status.Text=$_.Exception.Message;Write-Warning $_.Exception.Message;if(!$script:rec){$tray.Text='GoopClip - check replay status'}}
})
$eventTimer=New-Object Windows.Threading.DispatcherTimer;$eventTimer.Interval=[timespan]::FromMilliseconds(100)
$eventTimer.Add_Tick({try{pumpReplayEvents;if(!$SmokeTest){screenshotTick}}catch{Write-Warning $_.Exception.Message}})
$previewTimer=New-Object Windows.Threading.DispatcherTimer;$previewTimer.Interval=[timespan]::FromMilliseconds(50)
$previewTimer.Add_Tick({try{if($script:frameTask -or $script:framePending){pumpFramePreview};pumpPreviews}catch{Write-Warning $_.Exception.Message}finally{Sync-PreviewTimer}})
$w.Add_StateChanged({Sync-PreviewTimer})
$w.Add_IsVisibleChanged({Sync-PreviewTimer})
$timelineTimer=New-Object Windows.Threading.DispatcherTimer;$timelineTimer.Interval=[timespan]::FromMilliseconds(33)
$Workspace.Add_IsVisibleChanged({$timelineTimer.IsEnabled=($script:playing -and $Workspace.IsVisible)})
$timelineTimer.Add_Tick({
 if($Timeline.IsEnabled -and $script:playing -and !$script:dragMode){
  if($script:previewSwitch){return}
  $at=$Player.Position.TotalSeconds
  if($script:point -ne $at){$script:point=$at;Update-Playhead}
 }
})
if($devPreview){
 $prefs.UpdateChecks='Off';$prefs.Startup='Off'
 foreach($control in @($fieldsMap.UpdateChecks,$fieldsMap.Startup)){
  $control.SelectedItem='Off';$control.IsEnabled=$false
 }
 $inviteButton.Visibility='Collapsed';$updateButton.IsEnabled=$false
 $versionText.Text=$w.Title+' | Separate settings, shared clip library'
 $prefs.Cleanup='Off';$fieldsMap.Cleanup.SelectedItem='Off';$fieldsMap.Cleanup.IsEnabled=$false
 if(!$SmokeTest){
  $sharedHint=New-Object Windows.Controls.TextBlock;$sharedHint.Text='Dev opens your regular clip library by default. Renames, favorites, thumbnails and manual deletes affect the same clips. Automatic cleanup is disabled in Dev. Previous Dev clips remain in their original folder.';$sharedHint.TextWrapping='Wrap';$sharedHint.Margin='4,8'
  [void]$cards['Storage'].Children.Insert(0,$sharedHint)
  $mainLibraryButton=New-Object Windows.Controls.Button;$mainLibraryButton.Content='Use regular GoopClip library'
  $mainLibraryButton.Add_Click({$fieldsMap.Folder.Text=$prefs.DevMainFolder})
  [void]$cards['Storage'].Children.Insert(1,$mainLibraryButton)
 }
 $updateStatus.Text='Development preview. Quit and run Dev.cmd for the next build.'
}
paint;Update-LibrarySurface;if(!$StartInTray -or $SmokeTest){refresh}
if($script:profileNotice){$JobStatus.Text=$script:profileNotice}
if(!$script:metadataReadOk){$JobStatus.Text='Cannot read clip metadata. Favorites protected. Cleanup and metadata changes disabled.'}
if(!$SmokeTest){try{
 $retained=@(retainedRecordings)
 if($retained.Count){$recoverRecording.Content="Recover interrupted recording ($($retained.Count) found)";$JobStatus.Text='Interrupted recording found. Use Settings > Storage to recover it when ready.'}
}catch{Write-Warning $_.Exception.Message}}
if(!$SmokeTest){
 $script:cacheTask=[PowerShell]::Create()
 $null=$script:cacheTask.AddScript($cleanCache.ToString()).AddArgument($state).AddArgument($appVersion)
 $script:cacheAsync=$script:cacheTask.BeginInvoke()
}
$script:startupUpdateDeadline=[datetime]::UtcNow.AddSeconds(15)
startupMark 'Desktop ready; starting dispatcher timers';if(!$SmokeTest -and $prefs.UpdateChecks -eq 'On'){checkUpdates};$timer.Start();Sync-ReplayEventTimer;Sync-PreviewTimer
try{if($SmokeTest){$w.Show();$w.UpdateLayout()
 if((ConvertTo-CaptionColor ([Windows.Media.Color]::FromRgb(11,32,29))) -ne 0x1D200B){throw 'Caption color conversion failed'}
 Set-GoopCaption $w
 $SettingsPane.Visibility='Visible';$Workspace.Visibility='Collapsed'
 foreach($pageName in $sections.Keys){
  selectSettingsPage $pageName
  $w.UpdateLayout()
  if(!$settingsPages[$pageName].IsVisible -or @($settingsPages.Values|Where-Object IsVisible).Count -ne 1){throw "Settings navigation failed for $pageName"}
  if($pageName -eq 'Audio'){
   foreach($key in 'Mic','Playback'){
    $box=$fieldsMap[$key]
    if(!$box.Template.FindName('PART_EditableTextBox',$box).IsVisible){throw "Missing device input for $key"}
   }
  }
 }
 $SettingsPane.Visibility='Collapsed';$Workspace.Visibility='Visible'
 setPlaybackState $true
 setPlaybackState $false
 if($ExportCodec.Items.Count -ne 3 -or $ExportCodec.SelectedItem -ne 'H.264'){throw 'Missing default export codec'}
 $ExportCodec.SelectedIndex=2
 setExportPreset 'Original'
 if($ExportCodec.IsEnabled){throw 'Original export must preserve codec'}
 setExportPreset 'Discord'
 if(!$ExportCodec.IsEnabled -or $ExportCodec.SelectedItem -ne 'H.264'){throw 'Discord codec reset failed'}
 Set-ShareShortcut $SizeChoices.Children[1] '42'
 if($Limit.Text -ne '42' -or (readProfile $config).ShareSizes -ne '10,42,50,100,500'){throw 'Preset persistence failed'}
 if((Test-ShareSizes @('10','10','50','100','500')) -or (Test-ShareSizes @('10','1001','50','100','500'))){throw 'Invalid size accepted'}
 Set-ShareShortcut $SizeChoices.Children[1] '25'
 setExportPreset 'Discord'
 if($Limit.Text -ne '10' -or $Limit.Visibility -ne 'Collapsed'){throw 'Discord size selection failed'}
 Select-ShareSize '50'
 if($Limit.Text -ne '50' -or $ExportHeight.SelectedItem -ne '720'){throw 'Size preset changed video settings'}
 Select-ShareSize 'Custom'
 $Limit.Text='37'
 if($Limit.Visibility -ne 'Visible' -or $PresetHint.Text -notlike '37 MB*'){throw 'Custom target failed'}
 Show-QuickActions
 $w.UpdateLayout()
 if(!$settingsPages['Audio'].IsVisible){throw 'Missing settings search'}
 $SettingsPane.Visibility='Collapsed';$Workspace.Visibility='Visible';$SettingsButton.Content='Settings'
 setExportBusy $true
 if($SizeChoices.IsEnabled -or $CopyExport.IsEnabled){throw 'Share controls active during export'}
 setExportBusy $false
 setExportPreset 'Discord'
 # Validate the real guide against deterministic encoder results on GPU-less CI.
 $savedInspector=$inspectHardware
 $inspectHardware={param($path) [pscustomobject]@{Gpus='Test adapter';Available=@('h264_nvenc|unavailable','h264_qsv|available','libx264|available')}}
 $probeTimer=New-Object Windows.Threading.DispatcherTimer
 $probeTimer.Interval=[timespan]::FromMilliseconds(80)
 $script:setupDeadline=[datetime]::UtcNow.AddSeconds(12)
 $probeTimer.Add_Tick({
  if($script:setupDialog -and $script:setupDialog.IsVisible){
   pumpSetup
   if(!$script:setupWorker -or [datetime]::UtcNow -gt $script:setupDeadline){
    $probeTimer.Stop()
    $script:setupDialog.DialogResult=[bool]$script:setupAccept.IsEnabled
   }
  }
 })
 $probeTimer.Start()
 try{captureSetup}finally{$probeTimer.Stop();$inspectHardware=$savedInspector}
 $stored=readProfile $config
 if($stored.Encoder -ne 'h264_qsv' -or $stored.Height -ne 'native' -or $stored.Fps -ne '120' -or $stored.Mbps -ne '40' -or $stored.BannerStyle -ne 'Minimal' -or $stored.CaptureMode -ne 'Monitor' -or $stored.Hotkey -ne 'Ctrl+Shift+F10'){throw 'Guided setup did not persist the expected settings'}
 if((captureSuggestion @('libx264|available')).Height -ne 'native' -or (captureSuggestion @('libx264|unavailable'))){throw 'Software fallback validation failed'}
 if((captureHelp 'Cannot register global hotkey') -notlike '*Shortcuts*'){throw 'Missing shortcut guidance'}
 if(!(Test-Path -LiteralPath (Join-Path $root 'RELEASE-NOTES.txt'))){throw 'Release notes missing'}
 $testCache=Join-Path $state 'cleanup-test'
 $testUpdates=Join-Path $testCache 'updates'
 [void][IO.Directory]::CreateDirectory($testUpdates)
 $token=[guid]::NewGuid().ToString('N')
 $old=Join-Path $testUpdates 'GoopClip-Tester-Setup-1.0.0-rc.6.exe'
 $future=Join-Path $testUpdates 'GoopClip-Tester-Setup-1.0.0-rc.13.exe'
 $stale=Join-Path $testCache "wave-$token.pcm"
 $recent=Join-Path $testCache "frame-preview-$token.png"
 $sound=Join-Path $testCache "notification-$token.wav"
 $clip=Join-Path $testCache 'game-clip-12-345.mp4'
 foreach($itemPath in @($old,$future,$stale,$recent,$sound,$clip)){
  [IO.File]::WriteAllText($itemPath,'fixture')
  if($itemPath -ne $recent){[IO.File]::SetLastWriteTimeUtc($itemPath,[datetime]::UtcNow.AddDays(-10))}
 }
 & $cleanCache $testCache '1.0.0-rc.12'
 if([IO.File]::Exists($old) -or [IO.File]::Exists($stale)){throw 'Old cache not cleaned'}
 foreach($itemPath in @($future,$recent,$sound,$clip)){if(![IO.File]::Exists($itemPath)){throw 'Cache cleanup removed protected files'}}
 Write-Output 'Verified capture setup, persisted preset, CPU fallback, troubleshooting, release notes and cache exclusions.'
 # Verify startup audio preparation never rejects an accepted update.
 if(!(updateDrainReason $null $null $true $false 'Record')){throw 'Preview work not drained'}
 if(updateDrainReason $null $null $null $true 'Record'){throw 'Idle replay blocks update'}
 if(!(updateDrainReason $null $null $null $true 'Stop recording')){throw 'Active recording not protected'}
 if(!(updateDrainReason $true $null $null $false 'Record')){throw 'Export not protected'}
 if(!(shouldDeferAutoReplay $true $true $false $false $false)){throw 'Startup check race'}
 if(!(shouldDeferAutoReplay $true $false $true $false $false)){throw 'Pending prompt race'}
 if(!(shouldDeferAutoReplay $true $false $false $true $false)){throw 'Modal prompt race'}
 if(!(shouldDeferAutoReplay $false $false $false $false $true)){throw 'Install must block automatic replay'}
 if(shouldDeferAutoReplay $false $true $true $false $false){throw 'Tray startup must continue capture'}
 if(shouldDeferAutoReplay $true $false $false $false $false){throw 'Later must allow replay'}
 if(!$inviteButton.Tag.Contains("releases/tag/v$appVersion") -or !$inviteButton.Tag.Contains("GoopClip-Tester-Setup-$appVersion.exe")){throw 'Invite version mismatch'}
 $probe=$prefs.Clone();$probe.Theme='Different'
 if(Test-CaptureChanges $prefs $probe){throw 'Theme interrupted replay'}
 $probe.Fps='999'
 if(!(Test-CaptureChanges $prefs $probe)){throw 'Missing replay change'}
 if(!$ApplyCapture -or !$LaterCapture){throw 'Missing replay actions'}
 try{
  $script:rec=$true;$script:livePrefs=$probe
  Update-CaptureNotice -Edited
  if($SettingsLock.Visibility -ne 'Visible' -or !$Fields.IsEnabled -or !$ApplyCapture.IsEnabled){throw 'Replay editing locked'}
  $ManualRecord.Content='Stop recording';Update-CaptureNotice
  if($ApplyCapture.IsEnabled){throw 'Recording restart allowed'}
  $script:deferCapture=$true;Update-CaptureNotice
  if($SettingsLock.Visibility -ne 'Collapsed'){throw 'Deferral failed'}
 }finally{$script:rec=$null;$ManualRecord.Content='Record';$script:deferCapture=$false;Update-CaptureNotice}
 # Exercise the actual startup path with unset optional update flags.
 $savedOfferPending=$script:offerPending;$savedPromptOpen=$script:updatePromptOpen
 try{
  $script:offerPending=$null;$script:updatePromptOpen=$null
  autoReplayTick
 }finally{$script:offerPending=$savedOfferPending;$script:updatePromptOpen=$savedPromptOpen}
 # Exercise crash fallback in the disposable smoke profile.
 writeProfile $prefs
 writeProfile $prefs
 Set-Content -LiteralPath $config -Value '{' -Encoding UTF8
 $restored=loadProfile
 if($restored.Folder -ne $defaultFolder -or $restored.Cleanup -ne 'Off' -or $restored.ReplayAuto -ne 'Manual'){throw 'Backup restore failed'}
 [void][IO.Directory]::CreateDirectory($defaultFolder)
 $work=Join-Path $state '.goopclip-buffer-42-66\recording-42-77'
 [void][IO.Directory]::CreateDirectory($work)
 $session='Recording session: .goopclip-buffer-42-66 42-77'
 if(interruptedRecording $session 42){throw 'Empty recording offered for recovery'}
 [IO.File]::WriteAllText((Join-Path $work 'part-000000001.mp4'),'test')
 if((interruptedRecording $session 42) -ne $work -or (interruptedRecording $session 43)){throw 'Recovery session mismatch'}
 [IO.File]::WriteAllText((Join-Path $work 'recovered.ok'),'done')
 if(interruptedRecording $session 42){throw 'Duplicate recovery'}
 $watch=[GoopLibraryWatch]::new($defaultFolder)
 try{
  $probePath=Join-Path $defaultFolder 'library-test.mp4'
  [IO.File]::WriteAllText($probePath,'test')
  $deadline=[datetime]::UtcNow.AddSeconds(4)
  while(!$watch.TakeChanges()){if([datetime]::UtcNow -gt $deadline){throw 'Library watcher missed clip'};Start-Sleep -Milliseconds 50}
  [IO.File]::Delete($probePath)
 }finally{$watch.Dispose()}
 if((audioDisplayName 'spotifast.exe') -cne 'Spotifast' -or (audioDisplayName 'OBS.exe') -cne 'OBS'){throw 'Mixer capitalization failed'}
 $testLabels=Get-ProcessLabels @(@{Name='deadlock.exe (PID 13556)'},@{Name='game.exe'},@{Name='game.exe (pid 72)'},@{Name='Game (DX12)'})
 if(($testLabels -join '|') -cne 'Deadlock|Game 1|Game 2|Game (DX12)'){throw 'Process display labels failed'}
 Set-HolidaySnow $true
 foreach($name in 'LibrarySnow','DrawerSnow','NavSnow','SearchWinter','SearchSnowman'){
  $cap=$w.FindName($name)
  if(!$cap -or $cap.Visibility -ne 'Visible' -or $cap.IsHitTestVisible){throw "Invalid snow cap: $name"}
 }
 Set-HolidaySnow $false
 if($w.FindName('LibrarySnow').Visibility -ne 'Collapsed' -or $w.FindName('SearchWinter').Visibility -ne 'Collapsed' -or $fall.Children.Count){throw 'Snow remained visible'}
 paint
 foreach($sample in @('12-11 Evergreen','12-31 Midnight_Gold','01-03 Midnight_Gold','10-31 Haunted','07-04 Fireworks','02-14 Sweetheart','03-17 Clover','11-25 Harvest')){
  $date,$expected=$sample.Split(' ')
  $when=[datetime]::ParseExact("2026-$date",'yyyy-MM-dd',[Globalization.CultureInfo]::InvariantCulture)
  if((calendarPalette $when 'Holidays') -ne ($expected -replace '_',' ') -or (calendarPalette $when 'Off')){throw "Wrong automatic palette for $date"}
 }
 if((calendarPalette ([datetime]::new(2026,6,1)) 'Holidays and seasons') -ne 'Lagoon' -or (calendarPalette ([datetime]::new(2026,1,4)) 'Holidays')){throw 'Base theme restoration failed'}
 $fieldsMap.CalendarTheme.SelectedItem='Off'
 foreach($themeName in $choices.Theme){
  paint $themeName ''

  if(($SlimeFrame.Visibility -eq 'Visible') -ne ($themeName -eq 'Goop')){throw 'Goop decorations did not follow the theme'}
  $textLum=Get-ThemeLuminance $w.Resources['Text'].Color
  $inkLum=Get-ThemeLuminance $w.Resources['Ink'].Color
  foreach($brush in @($w.Background,$w.Resources['Panel'],$w.Resources['Surface'])){
   $bgLum=Get-ThemeLuminance $brush.Color
   if(([math]::Max($textLum,$bgLum)+.05)/([math]::Min($textLum,$bgLum)+.05) -lt 4.5){throw "Low text contrast: $themeName"}
  }
  $accentLum=Get-ThemeLuminance $w.Resources['Accent'].Color
  if(([math]::Max($inkLum,$accentLum)+.05)/([math]::Min($inkLum,$accentLum)+.05) -lt 4.5){throw "Low accent contrast: $themeName"}
 }
 paint 'Forest' '#777777'
 if($w.Resources['Ink'].Color -ne [Windows.Media.Colors]::Black){throw 'Custom accent contrast failed'}
 paint 'Forest' ''
 # Close the actual themed prompt with the Later result. No network or install.
 $script:updateCandidate=[pscustomobject]@{Version='1.0.0-rc.1099';Notes='Smoke test';Url='test'}
 $script:offerPending=$true
 [void]$w.Dispatcher.BeginInvoke([Windows.Threading.DispatcherPriority]::Loaded,[Action]{
  $popup=$w.OwnedWindows|Where-Object Title -eq 'Update available'|Select-Object -First 1
  if(!$popup){return}
  try{
   $row=$popup.Content.Content.Children|Select-Object -Last 1
   $script:promptLabels=($row.Children[0].Content -eq 'Later' -and $row.Children[1].Content -eq 'Update')
   $popup.DialogResult=$false
  }finally{if($popup.IsVisible){$popup.Close()}}
 })
 offerUpdate
 if(!$script:promptLabels -or $script:offerPending -or $script:updateWorker -or $script:quit -or $script:deferredVersion -ne '1.0.0-rc.1099'){throw 'Later did not leave the application running'}
 $script:updateCandidate=$null
 if($OpenRecycleBin.Content -ne 'Open Recycle Bin' -or $Library.ContextMenu.Items[1].Header -ne 'Delete'){throw 'Library action mismatch'}
 foreach($style in 'Mini pill','Slim accent','Tiny outline'){
  if(!$fieldsMap.BannerStyle.Items.Contains($style)){throw "Missing banner: $style"}
 }
 $origin=[Windows.Point]::new(10,10)
 if(!$OpenRecycleBin -or !(Test-VideoClick $origin $origin) -or (Test-VideoClick $origin ([Windows.Point]::new(200,10)))){throw 'Video gesture or recycle control failed'}
 if(!$FilterToggle -or !$EmptyAction -or !$ControlDeck){throw 'Workspace markup is incomplete'}
 foreach($hidden in 'On','Off'){
  $LibraryToggle.RaiseEvent([Windows.RoutedEventArgs]::new([Windows.Controls.Button]::ClickEvent))
  if((readProfile $config).LibraryHidden -ne $hidden -or ($LibraryPane.Visibility -eq 'Collapsed') -ne ($hidden -eq 'On') -or ($Workspace.ColumnDefinitions[0].Width.Value -eq 0) -ne ($hidden -eq 'On')){throw 'Library toggle or saved layout failed'}
 }
 $layoutCheck=Join-Path $root 'packaging\Test-Workspace.ps1'
 if(!(Test-Path -LiteralPath $packagedEngine) -and (Test-Path -LiteralPath $layoutCheck)){. $layoutCheck}
 $modalProbe=newThemedDialog 'UI smoke test';$modalProbe.Window.Close();$w.Close();Write-Output 'Desktop controls initialized'}else{if(!$StartInTray){$w.Show();refresh};[Windows.Threading.Dispatcher]::Run()}}finally{
 $searchDelay.Stop();$settingsSaveTimer.Stop();$timer.Stop();$eventTimer.Stop();$previewTimer.Stop();$timelineTimer.Stop();$bannerTimer.Stop()
 if($script:libraryWatch){$script:libraryWatch.Dispose()}
 $tray.Dispose()
 if($script:trayIcon){$script:trayIcon.Dispose()}
 [GoopTaskbar]::Release()
 if($script:showRequest){$script:showRequest.Dispose()}
 if($script:duplicateWorker){try{$script:duplicateWorker.Stop()}finally{$script:duplicateWorker.Dispose()}}
 if($script:updateWorker){try{$script:updateWorker.Stop()}finally{$script:updateWorker.Dispose()}}
 if($script:cacheTask){try{$script:cacheTask.Stop()}finally{$script:cacheTask.Dispose()}}
 if($script:setupWorker){try{$script:setupWorker.Stop()}finally{$script:setupWorker.Dispose()}}
 if($script:diagWorker){try{$script:diagWorker.Stop()}finally{$script:diagWorker.Dispose()}}
 try{closeLiveMix}catch{}
 if($script:rec){try{stopReplay;$null=$script:rec.Process.WaitForExit(8000)}catch{}}
 if($script:worker){try{$script:worker.Stop()}finally{$script:worker.Dispose()}}
 if($script:previewPool){$script:previewPool.Dispose()}
 if($script:waveTask){try{$script:waveCancel.Cancel();$script:waveTask.Stop()}finally{$script:waveTask.Dispose();$script:waveCancel.Dispose()}}
 if($script:stripTask){try{$script:stripCancel.Cancel();$script:stripTask.Stop()}finally{$script:stripTask.Dispose();$script:stripCancel.Dispose()};Remove-Item -LiteralPath $script:stripFolder -Recurse -Force -ErrorAction SilentlyContinue}
 if($script:frameTask){try{$script:frameTask.Stop()}finally{$script:frameTask.Dispose()};Remove-Item -LiteralPath $script:frameOutput -ErrorAction SilentlyContinue}
 foreach($entry in $script:reviewGames.Values){if($entry.Process){$entry.Process.Dispose()}}
 try{$Player.Close()}catch{}
 if($script:mixPreviewFile){Remove-Item -LiteralPath $script:mixPreviewFile -ErrorAction SilentlyContinue}
 try{$banner.Close()}catch{}
 if($SmokeTest){Remove-Item -LiteralPath $state -Recurse -Force -ErrorAction SilentlyContinue}
}
