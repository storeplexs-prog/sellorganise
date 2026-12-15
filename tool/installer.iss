; SellOrganise Windows installer.
; Installs a Start menu + desktop app that opens SellOrganise in its own window.
; The app always loads the newest version, so it never needs re-installing.

#define AppUrl "https://storeplexs-prog.github.io/sellorganise/"
#define Edge "{commonpf32}\Microsoft\Edge\Application\msedge.exe"

[Setup]
AppId={{8C1F4A52-5B7E-4E7B-9C8B-2F1C6E9A1D30}
AppName=SellOrganise
AppVersion=1.1
AppPublisher=SellOrganise
DefaultDirName={autopf}\SellOrganise
DefaultGroupName=SellOrganise
DisableProgramGroupPage=yes
PrivilegesRequired=lowest
OutputDir=..\installer-out
OutputBaseFilename=SellOrganise-Setup
SetupIconFile=..\windows\runner\resources\app_icon.ico
UninstallDisplayIcon={app}\app_icon.ico
Compression=lzma2
SolidCompression=yes
WizardStyle=modern

[Tasks]
Name: "desktopicon"; Description: "Create a desktop icon"; GroupDescription: "Shortcuts:"

[Files]
Source: "..\windows\runner\resources\app_icon.ico"; DestDir: "{app}"; Flags: ignoreversion

[Icons]
Name: "{group}\SellOrganise"; Filename: "{#Edge}"; Parameters: "--app={#AppUrl}"; IconFilename: "{app}\app_icon.ico"
Name: "{autodesktop}\SellOrganise"; Filename: "{#Edge}"; Parameters: "--app={#AppUrl}"; IconFilename: "{app}\app_icon.ico"; Tasks: desktopicon
Name: "{group}\Uninstall SellOrganise"; Filename: "{uninstallexe}"

[Run]
Filename: "{#Edge}"; Parameters: "--app={#AppUrl}"; Description: "Open SellOrganise now"; Flags: postinstall nowait skipifsilent
