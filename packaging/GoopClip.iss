#ifndef StageDir
#error StageDir must point to a built preview package
#endif
#ifndef AppVersion
#define AppVersion "1.0.0-rc.11"
#endif
#ifndef SetupName
#define SetupName "GoopClip-Setup-" + AppVersion
#endif
[Setup]
AppId=GoopClip.Desktop.Preview
AppName=GoopClip Preview
AppVersion={#AppVersion}
DefaultDirName={localappdata}\Programs\GoopClip
DefaultGroupName=GoopClip
PrivilegesRequired=lowest
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
AppMutex=Local\GoopClip.Desktop
CloseApplications=no
RestartApplications=no
UninstallDisplayIcon={app}\GoopClip.exe
SetupIconFile=GoopClip.ico
OutputBaseFilename={#SetupName}
Compression=lzma2/fast
SolidCompression=yes
[Files]
#ifdef TesterInstaller
Source: "Ensure-FFmpeg.ps1"; Flags: dontcopy noencryption
#endif
Source: "{#StageDir}\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs
[Tasks]
Name: desktopicon; Description: "Create a desktop shortcut"; Flags: unchecked
[Icons]
Name: "{group}\GoopClip"; Filename: "{app}\GoopClip.exe"; AppUserModelID: "GoopClip.Desktop.Preview"
Name: "{autodesktop}\GoopClip"; Filename: "{app}\GoopClip.exe"; Tasks: desktopicon; AppUserModelID: "GoopClip.Desktop.Preview"
[Run]
Filename: "{app}\GoopClip.exe"; Description: "Launch GoopClip"; Flags: nowait postinstall skipifsilent

Filename: "{app}\GoopClip.exe"; Flags: nowait skipifnotsilent; Check: IsGoopUpdate

[Registry]
Root: HKCU; Subkey: "Software\Microsoft\Windows\CurrentVersion\Run"; ValueType: none; ValueName: "GoopClip"; Flags: dontcreatekey uninsdeletevalue

[Code]
function IsGoopUpdate: Boolean;
begin
  Result := ExpandConstant('{param:GOOPUPDATE|0}') = '1';
end;

#ifdef TesterInstaller
var
  DependencyDownload: TDownloadWizardPage;

procedure InitializeWizard;
begin
  DependencyDownload := CreateDownloadPage('Preparing FFmpeg',
    'GoopClip needs FFmpeg for video capture. A verified copy is downloaded directly from its provider if required.', nil);
  DependencyDownload.ShowBaseNameInsteadOfUrl := True;
end;

function RunDependencyHelper(Mode, Archive: String; var ResultCode: Integer): Boolean;
var
  Params: String;
begin
  Params := '-NoProfile -NonInteractive -ExecutionPolicy Bypass -File "' +
    ExpandConstant('{tmp}\Ensure-FFmpeg.ps1') + '" -Mode ' + Mode;
  if Archive <> '' then
    Params := Params + ' -ArchivePath "' + Archive + '"';
  Result := Exec(ExpandConstant('{sys}\WindowsPowerShell\v1.0\powershell.exe'),
    Params, ExpandConstant('{tmp}'), SW_HIDE, ewWaitUntilTerminated, ResultCode);
end;

function PrepareToInstall(var NeedsRestart: Boolean): String;
var
  ExitCode: Integer;
  Archive: String;
begin
  Result := '';
  try
    if not FileExists(ExpandConstant('{tmp}\Ensure-FFmpeg.ps1')) then
      ExtractTemporaryFile('Ensure-FFmpeg.ps1');
    if not RunDependencyHelper('Check', '', ExitCode) then
    begin
      Result := 'Could not start the FFmpeg prerequisite check.';
      Exit;
    end;
    if ExitCode = 0 then Exit;
    if ExitCode <> 10 then
    begin
      Result := 'FFmpeg prerequisite check failed. See %LOCALAPPDATA%\GoopClip\dependency-install.log.';
      Exit;
    end;
    DependencyDownload.Clear;
    DependencyDownload.Add(
      'https://github.com/GyanD/codexffmpeg/releases/download/9.1/ffmpeg-9.1-full_build.zip',
      'ffmpeg-9.1-full_build.zip',
      'F9A83BE8F97B8989A223A15E4AF234ACCD0842BACF7C126AF5A3AAE759785E48');
    DependencyDownload.Show;
    try
      DependencyDownload.Download;
    finally
      DependencyDownload.Hide;
    end;
    Archive := ExpandConstant('{tmp}\ffmpeg-9.1-full_build.zip');
    if not RunDependencyHelper('Install', Archive, ExitCode) then
      Result := 'Could not start the FFmpeg installation.'
    else if ExitCode <> 0 then
      Result := 'FFmpeg installation failed. See %LOCALAPPDATA%\GoopClip\dependency-install.log.';
  except
    Result := 'Could not prepare FFmpeg. Check your internet connection and retry. ' + GetExceptionMessage;
  end;
end;
#endif
