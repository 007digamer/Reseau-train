; Installeur Windows de Réseaux (Inno Setup 6). Installation par utilisateur,
; sans droits administrateur. Relancer un installeur plus récent remplace
; l'application sur place ; les plans (Documents\Reseaux) ne sont pas touchés.
#define AppVersion GetEnv("APP_VERSION")

[Setup]
; Ne jamais changer AppId : c'est lui qui permet la mise à jour sur place.
AppId={{8F3C2A51-6B1E-4E0B-9C57-2C7A4D9E5B10}
AppName=Réseaux
AppVersion={#AppVersion}
AppPublisher=Réseaux
AppPublisherURL=https://github.com/007digamer/Reseau-train
DefaultDirName={localappdata}\Programs\Reseaux
DisableDirPage=yes
DisableProgramGroupPage=yes
PrivilegesRequired=lowest
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
CloseApplications=yes
OutputDir=..\..\dist
OutputBaseFilename=Reseaux-Setup
UninstallDisplayIcon={app}\reseaux.exe
Compression=lzma2
SolidCompression=yes
WizardStyle=modern

[Languages]
Name: "fr"; MessagesFile: "compiler:Languages\French.isl"
Name: "en"; MessagesFile: "compiler:Default.isl"

[Tasks]
Name: "desktopicon"; Description: "{cm:CreateDesktopIcon}"

[InstallDelete]
; Fichiers d'une version précédente qui ne seraient plus livrés.
Type: filesandordirs; Name: "{app}\data"

[Files]
Source: "..\..\build\windows\x64\runner\Release\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs

[Icons]
Name: "{autoprograms}\Réseaux"; Filename: "{app}\reseaux.exe"
Name: "{autodesktop}\Réseaux"; Filename: "{app}\reseaux.exe"; Tasks: desktopicon

[Run]
Filename: "{app}\reseaux.exe"; Description: "{cm:LaunchProgram,Réseaux}"; Flags: nowait postinstall skipifsilent
; Mise à jour lancée depuis l'application : la relancer.
Filename: "{app}\reseaux.exe"; Flags: nowait; Check: WizardSilent
