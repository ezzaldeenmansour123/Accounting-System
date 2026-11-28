; Inno Setup 6 script — Accounting System (النظام المحاسبي) 1.0.0.
; Builds a real Windows installer (Accounting-Setup-1.0.0.exe) from the
; Flutter Windows release output (build\windows\x64\runner\Release\).
; Compiled in CI by the build-windows job AFTER `flutter build windows`
; and AFTER the launcher icons are generated (SetupIconFile needs
; windows\runner\resources\app_icon.ico, a deterministic output of
; tools/make-icon.py). Source paths below are relative to this file's
; directory (windows\installer\), i.e. ..\..\build\... = repo root build\...
;
; The app's SQLite database is NOT in the install folder: AppDatabase
; (lib/core/database.dart) stores accounting.db in the user's Documents
; folder via getApplicationDocumentsDirectory() (path_provider_windows:
; FOLDERID_Documents = %USERPROFILE%\Documents), which is user-writable,
; so a Program Files install cannot break the app. Backups default to the
; same Documents folder; restore uses a user-picked file.
; Saved as UTF-8 with BOM so Inno Setup reads the Arabic strings.

#define AppName "النظام المحاسبي"
#define AppVersion "1.0.0"
#define AppPublisher "Ezzaldeen Mansour"
#define AppURL "https://github.com/ezzaldeenmansour123/Accounting-System"
#define AppExe "accounting.exe"

[Setup]
AppId={{E016932F-273B-4EC2-8D51-F0FD5D1F9289}
AppName={#AppName}
AppVersion={#AppVersion}
AppVerName={#AppName} {#AppVersion}
AppPublisher={#AppPublisher}
AppPublisherURL={#AppURL}
AppSupportURL={#AppURL}
AppUpdatesURL={#AppURL}
DefaultDirName={autopf}\AccountingSystem
DefaultGroupName={#AppName}
DisableProgramGroupPage=yes
ArchitecturesInstallIn64BitMode=x64
MinVersion=10.0.10240
OutputDir={#SourcePath}
OutputBaseFilename=Accounting-Setup-{#AppVersion}
SetupIconFile=..\runner\resources\app_icon.ico
UninstallDisplayIcon={app}\{#AppExe}
Compression=lzma
SolidCompression=yes
WizardStyle=modern
PrivilegesRequired=admin

[Languages]
Name: "arabic"; MessagesFile: "compiler:Languages\Arabic.isl"
Name: "english"; MessagesFile: "compiler:Default.isl"

[Tasks]
Name: "desktopicon"; Description: "{cm:CreateDesktopIcon}"; GroupDescription: "{cm:AdditionalIcons}"; Flags: checkedonce

; Every file below is exactly what `flutter build windows --release`
; produces (verified against the CI run #43 artifact: accounting.exe,
; dartjni.dll, flutter_windows.dll, sqlite3.dll,
; sqlite3_flutter_libs_plugin.dll, data\ with app.so + flutter_assets +
; icudtl.dat). Nothing else is referenced.
[Files]
Source: "..\..\build\windows\x64\runner\Release\accounting.exe"; DestDir: "{app}"; Flags: ignoreversion
Source: "..\..\build\windows\x64\runner\Release\flutter_windows.dll"; DestDir: "{app}"; Flags: ignoreversion
Source: "..\..\build\windows\x64\runner\Release\sqlite3.dll"; DestDir: "{app}"; Flags: ignoreversion
Source: "..\..\build\windows\x64\runner\Release\sqlite3_flutter_libs_plugin.dll"; DestDir: "{app}"; Flags: ignoreversion
Source: "..\..\build\windows\x64\runner\Release\dartjni.dll"; DestDir: "{app}"; Flags: ignoreversion
Source: "..\..\build\windows\x64\runner\Release\data\*"; DestDir: "{app}\data"; Flags: ignoreversion recursesubdirs createallsubdirs

[Icons]
Name: "{autoprograms}\{#AppName}"; Filename: "{app}\{#AppExe}"
Name: "{autodesktop}\{#AppName}"; Filename: "{app}\{#AppExe}"; Tasks: desktopicon

[Run]
Filename: "{app}\{#AppExe}"; Description: "{cm:LaunchProgram,{#StringChange(AppName, '&', '&&')}}"; Flags: nowait postinstall skipifsilent
