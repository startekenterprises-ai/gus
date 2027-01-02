; Inno Setup script — GUS for Windows alpha installer.
; UNSIGNED: SmartScreen "unknown publisher" warning is expected until
; a code-signing cert is bought (later gate, needs spend approval).
[Setup]
AppName=GUS
AppVersion=0.100.60
DefaultDirName={localappdata}\GUS
PrivilegesRequired=lowest
OutputBaseFilename=GUS-Setup-alpha-unsigned
[Files]
Source: "install-gus-pc.ps1"; DestDir: "{app}"
Source: "README.md"; DestDir: "{app}"
[Run]
Filename: "powershell.exe"; Parameters: "-ExecutionPolicy Bypass -File ""{app}\install-gus-pc.ps1"""; Flags: postinstall
