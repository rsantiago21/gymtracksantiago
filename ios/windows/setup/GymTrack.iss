; GymTrack para iPhone: el archivo de instalación para Windows (GymTrack-Setup.exe).
; Lo arma GitHub con Inno Setup (.github/workflows/windows-setup.yml). Trae solo la
; ventana del instalador: Ubuntu, xtool e iTunes los baja la propia ventana (o este
; setup, para iTunes) de sus sitios oficiales, y la app de iPhone la arma GitHub.
; Nada de cuentas ni contraseñas va adentro de este archivo.

#ifndef MyVersion
  #define MyVersion "1.0.0"
#endif
#define MyApp "GymTrack para iPhone"
#define PS "{sys}\WindowsPowerShell\v1.0\powershell.exe"
#define Script "{app}\GymTrackInstalador.ps1"

[Setup]
AppId={{6F1C2B9E-3B7A-4D59-9C0B-7E5A2D8B41F3}
AppName={#MyApp}
AppVersion={#MyVersion}
AppPublisher=GymTrack
AppPublisherURL=https://github.com/rsantiago21/gymtracksantiago
; La misma carpeta que ya usaba el modo automático: así una instalación anterior
; (ajustes, sesión, estado, tarea automática) sigue igual con este setup.
DefaultDirName={localappdata}\GymTrackInstalador\app
DisableDirPage=yes
DisableProgramGroupPage=yes
PrivilegesRequired=admin
UsedUserAreasWarning=no
OutputBaseFilename=GymTrack-Setup
SetupIconFile=gymtrack.ico
UninstallDisplayIcon={app}\gymtrack.ico
UninstallDisplayName={#MyApp}
WizardStyle=modern
Compression=lzma2
SolidCompression=yes
CloseApplications=no

[Languages]
Name: "es"; MessagesFile: "compiler:Languages\Spanish.isl"

[Tasks]
Name: "itunes"; Description: "Instalar iTunes de Apple (lo baja de apple.com; hace falta para ver el iPhone). Al instalarlo aceptás la licencia de Apple."; Check: NeedITunes
Name: "escritorio"; Description: "Ícono en el escritorio"; Flags: unchecked

[Files]
Source: "..\GymTrackInstalador.ps1"; DestDir: "{app}"; Flags: ignoreversion
Source: "..\gymtrack.sh"; DestDir: "{app}"; Flags: ignoreversion
Source: "..\GymTrack-Instalar.bat"; DestDir: "{app}"; Flags: ignoreversion
Source: "version.txt"; DestDir: "{app}"; Flags: ignoreversion
Source: "gymtrack.ico"; DestDir: "{app}"; Flags: ignoreversion

[Icons]
Name: "{autoprograms}\{#MyApp}"; Filename: "{#PS}"; Parameters: "-NoProfile -ExecutionPolicy Bypass -STA -WindowStyle Hidden -File ""{#Script}"""; WorkingDir: "{app}"; IconFilename: "{app}\gymtrack.ico"; Comment: "Instalar y renovar GymTrack en el iPhone"
Name: "{autodesktop}\{#MyApp}"; Filename: "{#PS}"; Parameters: "-NoProfile -ExecutionPolicy Bypass -STA -WindowStyle Hidden -File ""{#Script}"""; WorkingDir: "{app}"; IconFilename: "{app}\gymtrack.ico"; Tasks: escritorio

[Run]
Filename: "{#PS}"; Parameters: "-NoProfile -ExecutionPolicy Bypass -File ""{#Script}"" -Setup itunes"; StatusMsg: "Bajando iTunes de apple.com e instalándolo (unos minutos)..."; Flags: runhidden waituntilterminated; Tasks: itunes
Filename: "{#PS}"; Parameters: "-NoProfile -ExecutionPolicy Bypass -File ""{#Script}"" -Setup despues"; Flags: runhidden waituntilterminated
Filename: "{#PS}"; Parameters: "-NoProfile -ExecutionPolicy Bypass -STA -WindowStyle Hidden -File ""{#Script}"""; Description: "Abrir GymTrack para iPhone"; Flags: postinstall nowait skipifsilent

[UninstallRun]
Filename: "{#PS}"; Parameters: "-NoProfile -ExecutionPolicy Bypass -File ""{#Script}"" -Setup desinstalar"; Flags: runhidden waituntilterminated; RunOnceId: "GymTrackDesinstalar"

[UninstallDelete]
; Ajustes, estado, log y el Ubuntu propio (si lo armó el instalador). La contraseña
; guardada ya la borró el paso de arriba.
Type: filesandordirs; Name: "{localappdata}\GymTrackInstalador"

[Code]
function NeedITunes: Boolean;
begin
  { Sin el servicio de Apple (de iTunes o Apple Devices) no se ve el iPhone. }
  Result := not RegKeyExists(HKLM, 'SYSTEM\CurrentControlSet\Services\Apple Mobile Device Service');
end;

function PrepareToInstall(var NeedsRestart: Boolean): String;
var
  ResultCode: Integer;
begin
  { Si el modo automático está corriendo, se cierra para poder cambiar los archivos;
    al final del setup se vuelve a arrancar. }
  if FileExists(ExpandConstant('{app}\GymTrackInstalador.ps1')) then
    Exec(ExpandConstant('{#PS}'), '-NoProfile -ExecutionPolicy Bypass -File "' + ExpandConstant('{app}\GymTrackInstalador.ps1') + '" -Setup antes', '', SW_HIDE, ewWaitUntilTerminated, ResultCode);
  Result := '';
end;
