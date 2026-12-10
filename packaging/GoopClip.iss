#ifndef StageDir
#error StageDir must point to a built preview package
#endif
#ifndef AppVersion
#define AppVersion "0.1.0-beta.8"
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
OutputBaseFilename={#SetupName}
Compression=lzma2
SolidCompression=yes
[Files]
Source: "{#StageDir}\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs
[Tasks]
Name: desktopicon; Description: "Create a desktop shortcut"; Flags: unchecked
[Icons]
Name: "{group}\GoopClip"; Filename: "{app}\GoopClip.exe"
Name: "{autodesktop}\GoopClip"; Filename: "{app}\GoopClip.exe"; Tasks: desktopicon
[Run]
Filename: "{app}\GoopClip.exe"; Description: "Launch GoopClip"; Flags: nowait postinstall skipifsilent

[Registry]
Root: HKCU; Subkey: "Software\Microsoft\Windows\CurrentVersion\Run"; ValueType: none; ValueName: "GoopClip"; Flags: dontcreatekey uninsdeletevalue
