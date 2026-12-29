; SellOrganise Windows installer (full PC app with built-in panel browser).

[Setup]
AppId={{8C1F4A52-5B7E-4E7B-9C8B-2F1C6E9A1D30}
AppName=SellOrganise
AppVersion=1.2
AppPublisher=SellOrganise
DefaultDirName={autopf}\SellOrganise
DefaultGroupName=SellOrganise
DisableProgramGroupPage=yes
PrivilegesRequired=lowest
OutputDir=..\installer-out
OutputBaseFilename=SellOrganise-Setup
SetupIconFile=..\windows\runner\resources\app_icon.ico
UninstallDisplayIcon={app}\sellorganise.exe
Compression=lzma2
SolidCompression=yes
WizardStyle=modern
CloseApplications=force

[Files]
Source: "..\build\windows\x64\runner\Release\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs

[Icons]
Name: "{group}\SellOrganise"; Filename: "{app}\sellorganise.exe"
; Always on the desktop, also after a silent update.
Name: "{autodesktop}\SellOrganise"; Filename: "{app}\sellorganise.exe"
Name: "{group}\Uninstall SellOrganise"; Filename: "{uninstallexe}"

[Run]
Filename: "{app}\sellorganise.exe"; Description: "Open SellOrganise now"; Flags: postinstall nowait

[Code]
// The running app is closed here, so Setup never stops to ask about it.
function PrepareToInstall(var NeedsRestart: Boolean): String;
var
  ResultCode: Integer;
begin
  Exec(ExpandConstant('{sys}\taskkill.exe'), '/F /IM sellorganise.exe', '',
    SW_HIDE, ewWaitUntilTerminated, ResultCode);
  Sleep(1500);
  Result := '';
end;
