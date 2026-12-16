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
CloseApplications=yes

[Tasks]
Name: "desktopicon"; Description: "Create a desktop icon"; GroupDescription: "Shortcuts:"

[Files]
Source: "..\build\windows\x64\runner\Release\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs

[Icons]
Name: "{group}\SellOrganise"; Filename: "{app}\sellorganise.exe"
Name: "{autodesktop}\SellOrganise"; Filename: "{app}\sellorganise.exe"; Tasks: desktopicon
Name: "{group}\Uninstall SellOrganise"; Filename: "{uninstallexe}"

[Run]
Filename: "{app}\sellorganise.exe"; Description: "Open SellOrganise now"; Flags: postinstall nowait skipifsilent
