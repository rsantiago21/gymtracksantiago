# GymTrack para iPhone: instalador con ventana para Windows.
# Se instala con GymTrack-Setup.exe (ícono en el menú Inicio) o se abre con
# "GymTrack-Instalar.bat". Pide permiso de administrador para armar el puente USB
# (netsh portproxy + regla de firewall) y, en una PC nueva, para instalar WSL e iTunes.
#
# Dos formas de armar la app:
#   "lista" (la de siempre ahora): GitHub la arma en una Mac y esta PC solo la firma
#           con el Apple ID y la instala. No hace falta Xcode ni Swift.
#   "compilar": como antes, con Xcode y Swift en Ubuntu.
#
# La contraseña de Ubuntu (sudo) nunca se pide ni se guarda (en el modo "lista" no hace falta).
# La del Apple ID aparte se guarda SOLO si marcás "Recordar la contraseña": queda
# cifrada con DPAPI para tu usuario de Windows en
# %LOCALAPPDATA%\GymTrackInstalador\apple-id.dat (nunca en ajustes.json, el log ni el repo).
# ajustes.json guarda: ruta del Xcode .xip, correo del Apple ID, usuario de Ubuntu y la app.
# estado.json guarda: fecha y versión (commit) de la última instalación y el iPhone usado
# (estado-privada.json, lo mismo de la otra app).
#
# Dos apps: GymTrack y, si querés, otra app tuya de un repositorio privado de GitHub. Acá no
# hay nada escrito sobre esa app: la encuentra con tu sesión de GitHub (botón Entrar a GitHub).
# Cada una lleva su cuenta y el automático renueva las dos.
#
# Con -Fondo corre sin ventana (lo arranca la tarea "GymTrack renovar iPhone" al
# iniciar sesión en Windows): renueva cada 5 días y actualiza cuando hay versión nueva.
param([switch]$Fondo, [switch]$SoloActualizar, [string]$Actualizado = '', [string]$Setup = '', [switch]$Abierto)

$ErrorActionPreference = 'Continue'

# --- Administrador -----------------------------------------------------------
$principal = New-Object Security.Principal.WindowsPrincipal([Security.Principal.WindowsIdentity]::GetCurrent())
$IsAdmin = $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
# Windows pregunta una sola vez: ahí queda una tarea ("GymTrack abrir") que abre esta ventana
# con permiso de administrador sin volver a preguntar. Si la tarea no está, es de otro usuario
# o es de otra carpeta, se pregunta como siempre.
$OpenTask = 'GymTrack abrir'
function Get-Sid([string]$u) {
    try { if ($u -match '^S-1-') { return $u }; return (New-Object Security.Principal.NTAccount($u)).Translate([Security.Principal.SecurityIdentifier]).Value } catch { return '' }
}
function Test-OpenTaskFor($task) {
    $me = [Security.Principal.WindowsIdentity]::GetCurrent().User.Value
    return ((Get-Sid $task.Definition.Principal.UserId) -eq $me) -and ([string]$task.Definition.Actions.Item(1).Arguments).Contains('"' + $PSCommandPath + '"')
}
function Get-OpenTask {
    try { $svc = New-Object -ComObject Schedule.Service; $svc.Connect(); return $svc.GetFolder('\').GetTask($OpenTask) } catch { return $null }
}
function Start-OpenTask {
    try {
        $t = Get-OpenTask
        if (-not $t -or -not $t.Enabled -or -not (Test-OpenTaskFor $t)) { return $false }
        $run = $t.Run($null)
        for ($i = 0; $i -lt 25; $i++) { $run.Refresh(); if ($run.EnginePID -gt 0 -and $run.State -eq 4) { return $true }; Start-Sleep -Milliseconds 200 }
    } catch {}
    return $false
}
if (-not $IsAdmin -and -not $Fondo -and -not $SoloActualizar -and -not $Setup) {
    if (-not $Abierto -and (Start-OpenTask)) { exit }
    $argLine = '-NoProfile -ExecutionPolicy Bypass -STA -WindowStyle Hidden -File "' + $PSCommandPath + '"'
    try { Start-Process powershell.exe -Verb RunAs -ArgumentList $argLine } catch {}
    exit
}

Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
[System.Windows.Forms.Application]::EnableVisualStyles()
# Un error en un botón o un timer no debe mostrar el cuadro de .NET: va al log.
[System.Windows.Forms.Application]::SetUnhandledExceptionMode([System.Windows.Forms.UnhandledExceptionMode]::CatchException)

$env:WSL_UTF8 = '1'
# Lo que se le escribe a wsl.exe por la entrada estándar tiene que ir sin BOM: .NET
# arma esa entrada con la codificación de la consola y, si es UTF-8 con BOM, manda 3
# bytes antes de todo (la contraseña o el "yes" llegaban cambiados).
try { [Console]::InputEncoding = New-Object System.Text.UTF8Encoding($false) } catch {}
$OutputEncoding = New-Object System.Text.UTF8Encoding($false)
$Here = Split-Path -Parent $PSCommandPath
$BashSrc = Join-Path $Here 'gymtrack.sh'
$WslScript = '.gymtrack-instalador/gymtrack.sh'   # dentro de la carpeta personal de Ubuntu
$SettingsDir = Join-Path $env:LOCALAPPDATA 'GymTrackInstalador'
$SettingsFile = Join-Path $SettingsDir 'ajustes.json'
$RuleName = 'GymTrack iPhone (WSL, puerto 27015)'
$StateFile = Join-Path $SettingsDir 'estado.json'
$StateFilePriv = Join-Path $SettingsDir 'estado-privada.json'
$SecretFile = Join-Path $SettingsDir 'apple-id.dat'
$AppDir = Join-Path $SettingsDir 'app'
$FondoLog = Join-Path $SettingsDir 'fondo.log'
$TaskName = 'GymTrack renovar iPhone'
$RenewDays = 5        # renueva a los 5 días (la firma gratis dura 7): quedan 2 días de reintentos
$WarnDays = 6         # desde el día 6, avisa si todavía no pudo
$UpdateEveryHours = 20

$TestMode = [bool]$env:GYMTRACK_UITEST   # solo para la prueba automática en GitHub
function Show-Message([string]$msg, [string]$title = 'GymTrack', [string]$icon = 'Information') {
    if ($TestMode) { Write-AppLog "MENSAJE: $msg"; return }
    [System.Windows.Forms.MessageBox]::Show($msg, $title, 'OK', $icon) | Out-Null
}
function Show-Error([string]$msg) { Show-Message $msg 'GymTrack' 'Error' }

# Texto seguro: un comando que no imprime nada da "nada" (no ""), y llamar
# .Trim() sobre eso rompía "Preparar todo". As-Text siempre devuelve texto.
function As-Text($x) {
    if ($null -eq $x) { return '' }
    return ((@($x) | ForEach-Object { [string]$_ }) -join "`n")
}

$script:AppLogBox = $null
function Write-AppLog([string]$s) {
    try {
        $dir = Join-Path $env:LOCALAPPDATA 'GymTrackInstalador'
        if (-not (Test-Path $dir)) { New-Item -ItemType Directory -Path $dir | Out-Null }
        $f = Join-Path $dir 'fondo.log'
        if ((Test-Path $f) -and (Get-Item $f).Length -gt 2MB) { Remove-Item $f -Force }
        Add-Content -Path $f -Value ("[{0}] {1}" -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $s) -Encoding UTF8
    } catch {}
    if ($env:GYMTRACK_UITEST_LOG) { try { Add-Content -Path $env:GYMTRACK_UITEST_LOG -Value $s -Encoding UTF8 } catch {} }
}
function Report-Error($err, [string]$where = '') {
    # Mensaje + línea del script, en el log de la ventana y en fondo.log.
    $msg = ''; $trace = ''
    if ($err -is [System.Management.Automation.ErrorRecord]) { $msg = $err.Exception.Message; $trace = $err.ScriptStackTrace }
    elseif ($err -is [Exception]) {
        $msg = $err.Message
        $e2 = $err; while ($e2) { if ($e2 -is [System.Management.Automation.IContainsErrorRecord]) { $trace = $e2.ErrorRecord.ScriptStackTrace; break }; $e2 = $e2.InnerException }
    } else { $msg = As-Text $err }
    $line = "ERROR ($where): $msg"
    if ($trace) { $line += " | " + (($trace -split "`n") -join ' <- ') }
    Write-AppLog $line
    if ($env:GYMTRACK_UITEST_ERRORS) { try { Add-Content -Path $env:GYMTRACK_UITEST_ERRORS -Value $line -Encoding UTF8 } catch {} }
    if ($script:AppLogBox) {
        try { $script:AppLogBox.AppendText(($line -replace "`n", "`r`n") + "`r`n"); $lblStatus.Text = 'Algo falló. El detalle está en el log de abajo (y en fondo.log).' } catch {}
    }
}
[System.Windows.Forms.Application]::add_ThreadException({ param($s0, $ev) Report-Error $ev.Exception 'ventana' })

# --- Ajustes (sin contraseñas) -------------------------------------------------
$Settings = @{ xip = ''; appleIdEmail = ''; ubuntuUser = ''; app = 'nativo'; appChosen = ''; modo = 'lista'; distroPropio = ''; gymApp = 'nativo'; privNombre = '' }
if (Test-Path $SettingsFile) {
    try {
        $j = Get-Content -Raw -Path $SettingsFile | ConvertFrom-Json
        foreach ($k in @('xip', 'appleIdEmail', 'ubuntuUser', 'app', 'appChosen', 'modo', 'distroPropio', 'gymApp', 'privNombre')) { if ($j.$k) { $Settings[$k] = [string]$j.$k } }
        if ($Settings.modo -ne 'compilar') { $Settings.modo = 'lista' }
        # Hasta que la elijas a mano, arranca en la nativa (la que usás ahora).
        if ($Settings.appChosen -ne 'si') { $Settings.app = 'nativo' }
        if ($Settings.app -ne 'privada') { $Settings.gymApp = $Settings.app }
    } catch {}
}
function Save-Settings {
    if (-not (Test-Path $SettingsDir)) { New-Item -ItemType Directory -Path $SettingsDir | Out-Null }
    ($Settings | ConvertTo-Json) | Set-Content -Path $SettingsFile -Encoding UTF8
}

# --- Ubuntu (WSL) ------------------------------------------------------------
$OwnDistro = 'GymTrack'
$OwnDistroDir = Join-Path $SettingsDir 'ubuntu'
function Test-Lista { return ($Settings.modo -ne 'compilar') }
# La acción de gymtrack.sh según el modo: en "lista" no se compila nada.
function Act([string]$a) {
    if (-not (Test-Lista)) { return $a }
    switch ($a) { 'check' { 'lcheck' } 'devices' { 'ldevices' } 'install' { 'linstall' } default { $a } }
}
# La ruta de wsl.exe se busca una vez, igual que la busca PowerShell, para que
# todas las llamadas usen el mismo wsl.exe.
$script:WslExe = 'wsl.exe'
try { $c = Get-Command wsl.exe -CommandType Application -ErrorAction Stop | Select-Object -First 1; if ($c.Source) { $script:WslExe = $c.Source } } catch {}
function Get-UbuntuDistro {
    try {
        $names = & $script:WslExe -l -q 2>$null
    } catch { return $null }
    $own = $null
    foreach ($n in $names) {
        $c = ($n -replace "`0", '').Trim()
        if ($c -match '^Ubuntu') { return $c }
        if ($c -eq $OwnDistro) { $own = $c }
    }
    # En una PC sin Ubuntu, el instalador arma uno propio con este nombre.
    return $own
}

function Quote-Arg([string]$a) {
    if ($a -eq '') { return '""' }
    if ($a -notmatch '[\s"]') { return $a }
    return '"' + ($a -replace '(\\*)"', '$1$1\"' -replace '(\\+)$', '$1$1') + '"'
}

# Mata un proceso con todo lo que abrió.
function Stop-Tree($p) {
    try { & "$env:SystemRoot\System32\taskkill.exe" /T /F /PID $p.Id 2>&1 | Out-Null } catch {}
    try { if (-not $p.HasExited) { $p.Kill() } } catch {}
}
# Corre wsl.exe y espera, con un tope: WSL a veces se cuelga (por ejemplo al volver de
# suspender la PC) y el automático quedaba esperando para siempre. Code 124 = no contestó.
function Invoke-WslExe([string]$ArgLine, [int]$Seconds = 120, [byte[]]$InputBytes = $null) {
    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName = $script:WslExe
    $psi.Arguments = $ArgLine
    $psi.UseShellExecute = $false; $psi.CreateNoWindow = $true
    $psi.RedirectStandardInput = $true; $psi.RedirectStandardOutput = $true; $psi.RedirectStandardError = $true
    $psi.StandardOutputEncoding = [Text.Encoding]::UTF8; $psi.StandardErrorEncoding = [Text.Encoding]::UTF8
    $until = (Get-Date).AddSeconds($Seconds)
    $p = [System.Diagnostics.Process]::Start($psi)
    $tasks = @($p.StandardOutput.ReadToEndAsync(), $p.StandardError.ReadToEndAsync())
    $sent = $true
    if ($InputBytes) { try { $sent = $p.StandardInput.BaseStream.WriteAsync($InputBytes, 0, $InputBytes.Length).Wait($Seconds * 1000) } catch {} }
    if ($sent) { try { $p.StandardInput.Close() } catch {} }
    $left = [int][math]::Max(1, ($until - (Get-Date)).TotalMilliseconds)
    $ended = $sent -and $p.WaitForExit($left)
    if (-not $ended) { Stop-Tree $p }
    $text = ''
    foreach ($t in $tasks) { try { if ($t.Wait(5000)) { $text += $t.Result } } catch {} }
    $text = $text -replace ([string][char]27 + '\[[0-9;?]*[A-Za-z]'), '' -replace "`r`n", "`n" -replace "`r", "`n"
    if (-not $ended) { return @{ Code = 124; Text = ($text + "`nERRORLINE|Ubuntu (WSL) no contestó en $Seconds segundos.`n") } }
    return @{ Code = $p.ExitCode; Text = $text }
}

function Copy-BashScript {
    # Copia gymtrack.sh a Ubuntu sin ningún \r de Windows. Antes se pasaba con "|",
    # y Windows PowerShell le agregaba un \r\n al final: bash terminaba con
    # "$'\r': command not found" y una instalación buena parecía fallida.
    $bytes = (New-Object System.Text.UTF8Encoding($false)).GetBytes((([IO.File]::ReadAllText($BashSrc)) -replace "`r", ''))
    $line = ((@('-d', $script:Distro, '--cd', '~', '--exec', 'sh', '-c', 'mkdir -p .gymtrack-instalador && cat > .gymtrack-instalador/gymtrack.sh') | ForEach-Object { Quote-Arg $_ }) -join ' ')
    $c = Invoke-WslExe $line 120 $bytes
    if ($c.Code -eq 124) { throw 'Ubuntu (WSL) no contesta. Reiniciá la PC y probá otra vez.' }
    if ($c.Code -ne 0) { throw 'No pude copiar gymtrack.sh a Ubuntu.' }
}

function Get-WslArgLine([string[]]$BashArgs, [string]$Tag = '') {
    $parts = @('-d', $script:Distro, '--cd', '~', '--exec')
    if ($Tag) { $parts += @('env', "GYMTRACK_TAREA=$Tag") }   # para poder cancelarla adentro de Ubuntu
    $parts += @('bash', $WslScript) + $BashArgs
    return (($parts | ForEach-Object { Quote-Arg $_ }) -join ' ')
}

# Ventana de Ubuntu visible: para lo que vos escribís (sudo, Apple ID).
function Start-VisibleWsl([string[]]$BashArgs) {
    return Start-Process -FilePath $script:WslExe -ArgumentList (Get-WslArgLine $BashArgs) -PassThru
}

# Tarea en segundo plano: la salida va a un archivo y la ventana la va leyendo.
$script:Job = $null
# Con $Interactive la entrada queda abierta: si xtool pregunta algo (el código de
# 2 pasos, o si cambia el certificado de otra PC), la ventana te lo pregunta a vos.
function Start-BgJob([string[]]$BashArgs, [scriptblock]$OnDone, [bool]$ShowLog = $true, [string]$Title = '', [bool]$Interactive = $false, [string]$FirstInput = $null) {
    $tag = [guid]::NewGuid().ToString('N')
    Start-BgCmd ('"' + $script:WslExe + '" ' + (Get-WslArgLine $BashArgs $tag)) $OnDone $ShowLog $Title $Interactive $FirstInput $BashArgs[0] $tag
}
# Una tarea de este mismo script en otro proceso (-Setup ubuntu / itunes), con su salida en la ventana.
function Start-BgSetup([string]$what, [scriptblock]$OnDone, [string]$Title) {
    $ps = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
    Start-BgCmd ('"' + $ps + '" -NoProfile -ExecutionPolicy Bypass -File "' + $PSCommandPath + '" -Setup ' + $what) $OnDone $true $Title $false $null $what
}
function Start-BgCmd([string]$cmdLine, [scriptblock]$OnDone, [bool]$ShowLog, [string]$Title, [bool]$Interactive = $false, [string]$FirstInput = $null, [string]$Act = '', [string]$Tag = '') {
    # Una revisión silenciosa (sin título) no frena al botón que tocaste: se deja por la mitad.
    if ($script:Job -and -not $script:Job.Title) { Stop-Tree $script:Job.Proc; Remove-Item $script:Job.Out -ErrorAction SilentlyContinue; $script:Job = $null }
    if ($script:Job) { Show-Error 'Ya hay algo corriendo. Esperá que termine.'; return }
    $out = [IO.Path]::GetTempFileName()
    $inner = $cmdLine + ' > "' + $out + '" 2>&1'
    if (-not $Interactive) { $inner += ' < nul' }
    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName = 'cmd.exe'
    $psi.Arguments = '/d /s /c "' + $inner + '"'
    $psi.UseShellExecute = $false
    $psi.CreateNoWindow = $true
    $psi.RedirectStandardInput = $Interactive
    $p = [System.Diagnostics.Process]::Start($psi)
    $script:Job = @{ Proc = $p; Title = $Title; Out = $out; Pos = 0; OnDone = $OnDone; ShowLog = $ShowLog; Interactive = $Interactive; Asked = 0; Act = $Act; Tag = $Tag; Pend = ''; Pct = 0
        Decoder = [Text.Encoding]::UTF8.GetDecoder(); Text = New-Object System.Text.StringBuilder }
    if ($Interactive -and $FirstInput) { Send-JobInput $FirstInput }
    if ($Title) { Set-Busy $true $Title }
}
# Corta lo que está en curso: el programa de Windows y lo que haya quedado corriendo en Ubuntu.
# Devuelve $false si es una parte que no se puede dejar por la mitad.
function Stop-CurrentJob {
    $j = $script:Job
    if (-not $j) {
        if ($script:Visible) {
            $script:Visible = $null; $script:AfterVisible = $null; $script:PrepDone = @{}
            Set-Busy $false ''; Say 'Dejé de esperar. Si quedó abierta la ventana negra, cerrala vos.'
        }
        return $true
    }
    Read-JobOutput
    $text = $j.Text.ToString()
    if (($j.Act -eq 'ubuntu' -and $text -match 'Armando Ubuntu') -or ($j.Act -eq 'itunes' -and $text -match 'Instalando iTunes')) {
        Show-Message 'Windows ya está instalando esta parte y cortarla la dejaría por la mitad. Termina sola en unos minutos.'
        return $false
    }
    $script:Job = $null
    Stop-Tree $j.Proc
    if ($j.Tag -and $script:Distro) { try { [void](Invoke-WslExe (Get-WslArgLine @('cancelar', $j.Tag)) 15) } catch {} }
    Remove-Item $j.Out -ErrorAction SilentlyContinue
    if ($script:InstMutex) { Exit-InstallLock $script:InstMutex; $script:InstMutex = $null }
    if ($j.Act -eq 'login' -and $script:LoginRemember) { Forget-ApplePassword }
    $script:PrepDone = @{}; $script:DevTries = 0
    Set-Busy $false ''
    Update-AutoLabels
    $m = 'Cancelado.'
    if ($j.Act -match 'install$') {
        if ($text -match '(?m)^\[(Installing|Verifying)\]') { $m = 'Cancelado mientras se pasaba la app al iPhone. Si GymTrack no abre, tocá Instalar otra vez.' }
        else { $m = 'Cancelado. La app que ya está en el iPhone no se tocó.' }
    }
    Say $m
    return $true
}

# Cuánto va de una instalación (0 a 100), según lo que van diciendo la descarga y xtool.
# $null = no se sabe (la barra se mueve sin número).
$StageMap = @{   # etapa = desde, hasta, texto
    'Unpacking app' = @(48, 50, 'Abriendo la app'); 'Preparing device' = @(50, 53, 'Preparando el iPhone')
    'Provisioning' = @(53, 62, 'Pidiendo la firma a Apple'); 'Signing' = @(62, 67, 'Firmando'); 'Packaging' = @(67, 70, 'Empaquetando')
    'Connecting' = @(70, 73, 'Conectando con el iPhone'); 'Installing' = @(73, 92, 'Enviando la app al iPhone'); 'Verifying' = @(92, 99, 'Instalando en el iPhone')
}
function Get-JobProgress([string]$act, [string]$text) {
    if ($act -notmatch '^(linstall|install|lsetup)$') { return $null }
    $curl = [regex]::Matches($text, '(?m)^[ #]*?(\d{1,3})\.\d%')
    $down = 0; if ($curl.Count) { $down = [math]::Min(100, [int]$curl[$curl.Count - 1].Groups[1].Value) }
    if ($act -eq 'lsetup') { if (-not $curl.Count) { return $null }; return @{ pct = [int]($down * 0.9); what = 'Bajando xtool' } }
    if ($text -match '(?m)^Successfully installed') { return @{ pct = 100; what = 'Terminando' } }
    $st = [regex]::Matches($text, '(?m)^\[([A-Z][A-Za-z ]+)\] *(?:(\d{1,3})%)?')
    for ($i = $st.Count - 1; $i -ge 0; $i--) {
        $m = $StageMap[$st[$i].Groups[1].Value]; if (-not $m) { continue }
        $in = 0; if ($st[$i].Groups[2].Success) { $in = [math]::Min(100, [int]$st[$i].Groups[2].Value) }
        return @{ pct = [int]($m[0] + ($m[1] - $m[0]) * $in / 100); what = $m[2] }
    }
    if ($text -match '(?m)^Installing to device') { return @{ pct = 47; what = 'Encontré el iPhone' } }
    if ($text -match '(?m)^(Firmando con|Waiting for device)') { return @{ pct = 45; what = 'Buscando el iPhone' } }
    if ($act -eq 'install') {
        $c = [regex]::Matches($text, '(?m)^\[(\d+)/(\d+)\]')
        if ($c.Count) { $c = $c[$c.Count - 1]; return @{ pct = [int](5 + 40 * [double]$c.Groups[1].Value / [math]::Max(1, [double]$c.Groups[2].Value)); what = 'Compilando' } }
        return @{ pct = 2; what = 'Preparando' }
    }
    if ($text -match 'ya estaba bajada') { return @{ pct = 43; what = 'La app ya estaba bajada' } }
    if ($text -match '(?m)^Bajando ') { return @{ pct = [int](3 + $down * 0.4); what = 'Bajando la app' } }
    return @{ pct = 2; what = 'Preparando' }
}
function Update-JobProgress {
    $j = $script:Job; if (-not $j -or -not $j.Title) { return }
    $g = Get-JobProgress $j.Act $j.Text.ToString()
    if (-not $g) { return }
    $j.Pct = [math]::Max($j.Pct, $g.pct)   # nunca vuelve para atrás
    if ($progress.Style -ne 'Continuous') { $progress.Style = 'Continuous' }
    $progress.Value = $j.Pct
    $lblStatus.Text = "$($g.what)... $($j.Pct) %"
}

function Send-JobInput([string]$line) {
    $j = $script:Job; if (-not $j -or -not $j.Interactive) { return }
    try {
        $bytes = (New-Object System.Text.UTF8Encoding($false)).GetBytes($line + "`n")
        $j.Proc.StandardInput.BaseStream.Write($bytes, 0, $bytes.Length)
        $j.Proc.StandardInput.BaseStream.Flush()
        [Array]::Clear($bytes, 0, $bytes.Length)
    } catch { if ($TestMode) { Write-AppLog ('PRUEBA: no pude escribir la respuesta: ' + $_.Exception.Message) } }
}

# Un cuadro chico para escribir el código de 2 pasos. Nunca se guarda.
function Read-AppleCode {
    if ($TestMode) { Write-AppLog 'PRUEBA: me pidieron el código de 2 pasos'; return '123456' }
    $f = New-Object System.Windows.Forms.Form
    $f.Text = 'Código de Apple'; $f.FormBorderStyle = 'FixedDialog'; $f.StartPosition = 'CenterParent'
    $f.ClientSize = New-Object System.Drawing.Size(360, 140); $f.MaximizeBox = $false; $f.MinimizeBox = $false; $f.TopMost = $true
    $l = New-Object System.Windows.Forms.Label; $l.Location = New-Object System.Drawing.Point(12, 10); $l.Size = New-Object System.Drawing.Size(336, 50)
    $l.Text = 'Apple mandó un código de 6 números a tus dispositivos (o por SMS). Escribilo acá. No se guarda.'
    $t = New-Object System.Windows.Forms.TextBox; $t.Location = New-Object System.Drawing.Point(12, 64); $t.Size = New-Object System.Drawing.Size(150, 24); $t.MaxLength = 8
    $ok = New-Object System.Windows.Forms.Button; $ok.Text = 'Listo'; $ok.Location = New-Object System.Drawing.Point(180, 100); $ok.DialogResult = 'OK'
    $no = New-Object System.Windows.Forms.Button; $no.Text = 'Cancelar'; $no.Location = New-Object System.Drawing.Point(265, 100); $no.DialogResult = 'Cancel'
    $f.Controls.AddRange(@($l, $t, $ok, $no)); $f.AcceptButton = $ok; $f.CancelButton = $no
    $r = $f.ShowDialog()
    $code = ($t.Text -replace '\s', '')
    $f.Dispose()
    if ($r -eq 'OK' -and $code) { return $code }
    return ''
}

# Mira si xtool está esperando una respuesta y te la pregunta.
function Answer-JobPrompt {
    $j = $script:Job
    if (-not $j -or -not $j.Interactive) { return }
    $text = $j.Text.ToString()
    if ($text.Length -le $j.Asked) { return }
    $tail = $text.Substring($j.Asked).TrimEnd()
    $gc = [regex]::Match($tail, 'one-time code: ([A-Z0-9]{4}-[A-Z0-9]{4})')
    if ($gc.Success) { $j.Asked = $text.Length; Show-GhCode $gc.Groups[1].Value; return }
    if ($tail -match 'Code:$') {
        $j.Asked = $text.Length
        $c = Read-AppleCode
        if ($c) { Send-JobInput $c; Say '(código enviado; no se guarda)' } else { try { $j.Proc.StandardInput.Close() } catch {}; Say 'Cancelado: sin código no se puede entrar.' }
    } elseif ($tail -match '\(yes/no\):$') {
        $j.Asked = $text.Length
        $msg = "Apple deja un solo certificado gratis por Apple ID. Para firmar en esta PC hay que cambiar el de la otra PC.`n`n" +
            "Si otra PC renueva GymTrack con este mismo Apple ID, las apps que instaló esa PC pueden dejar de abrir hasta que esa PC vuelva a instalar (y eso cambia otra vez el certificado de esta).`n`n" +
            "Lo mejor: en cada PC, un Apple ID distinto (el del dueño de ese iPhone).`n`n¿Cambiar el certificado y seguir?"
        $ans = 'Yes'
        if (-not $TestMode) { $ans = [System.Windows.Forms.MessageBox]::Show($msg, 'GymTrack: certificado de Apple', 'YesNo', 'Warning') }
        else { Write-AppLog 'PRUEBA: me preguntaron si cambio el certificado' }
        if ($ans -eq 'Yes') { Send-JobInput 'yes' } else { Send-JobInput 'no' }
    }
}

function Read-JobOutput {
    $j = $script:Job
    try {
        $fs = New-Object IO.FileStream($j.Out, 'Open', 'Read', 'ReadWrite')
        try {
            if ($fs.Length -le $j.Pos) { return }
            $fs.Seek($j.Pos, 'Begin') | Out-Null
            $buf = New-Object byte[] ($fs.Length - $j.Pos)
            $n = $fs.Read($buf, 0, $buf.Length)
            $j.Pos += $n
            $chars = New-Object char[] ($j.Decoder.GetCharCount($buf, 0, $n))
            $j.Decoder.GetChars($buf, 0, $n, $chars, 0) | Out-Null
            $s = -join $chars
            $s = $s -replace ([string][char]27 + '\[[0-9;?]*[A-Za-z]'), '' -replace "`r`n", "`n" -replace "`r", "`n"
            [void]$j.Text.Append($s)
            if ($j.ShowLog) {
                # Las líneas de la barra de descarga ("#### 45.2%") van a la barra, no al log.
                $s = $j.Pend + $s; $j.Pend = ''
                $nl = $s.LastIndexOf("`n") + 1
                if ($s.Substring($nl) -match '^[ #=O\-]*[#=][ #=O\-]*[\d.%]*$|^ +[\d.%]*$') { $j.Pend = $s.Substring($nl); $s = $s.Substring(0, $nl) }
                $s = [regex]::Replace($s, '(?m)^(?=[^\n]*[#%])[ #=O\-]*(\d{1,3}\.\d%)? *\n', '')
                if ($s) { Add-Log $s }
            }
        } finally { $fs.Dispose() }
    } catch {}
}

$timer = New-Object System.Windows.Forms.Timer
$timer.Interval = 300
$timer.Add_Tick({
    if (-not $script:Job) { return }
    Read-JobOutput
    Update-JobProgress
    if (-not $script:Job.Proc.HasExited) { Answer-JobPrompt }
    elseif ($script:Job.Proc.HasExited) {
        Read-JobOutput
        $j = $script:Job
        $script:Job = $null
        if ($j.Interactive) { try { $j.Proc.StandardInput.Close() } catch {} }
        $code = $j.Proc.ExitCode
        $text = $j.Text.ToString()
        Remove-Item $j.Out -ErrorAction SilentlyContinue
        Set-Busy $false ''
        if ($j.OnDone) { try { & $j.OnDone $code $text } catch { Report-Error $_ 'al terminar una tarea' } }
    }
})

# Cuando se cierra una ventana visible de Ubuntu, volvemos a revisar.
$script:Visible = $null
$visTimer = New-Object System.Windows.Forms.Timer
$visTimer.Interval = 1000
$visTimer.Add_Tick({
    if ($script:Visible -and $script:Visible.HasExited) {
        $script:Visible = $null
        Set-Busy $false ''
        $next = $script:AfterVisible; $script:AfterVisible = $null
        if ($next) { & $next } else { Run-Check }
    }
})

# --- Puente USB (Apple Devices/iTunes -> WSL) --------------------------------
function Test-AppleService {
    try { return [bool](Get-NetTCPConnection -LocalPort 27015 -State Listen -ErrorAction Stop) } catch { return $false }
}

function Set-Relay([string]$WinIp) {
    # El servicio de Apple escucha solo en 127.0.0.1:27015. Lo exponemos SOLO en la
    # IP de Windows que ve WSL (no en toda la red) y abrimos ese puerto solo ahí.
    if (-not $WinIp) { throw 'No sé la IP de Windows que ve Ubuntu.' }
    $svc = Get-Service iphlpsvc -ErrorAction SilentlyContinue
    if ($svc -and $svc.Status -ne 'Running') { Start-Service iphlpsvc }
    $lines = netsh interface portproxy show v4tov4
    foreach ($l in $lines) {
        $f = ($l.Trim() -split '\s+')
        if ($f.Count -ge 4 -and $f[1] -eq '27015') {
            netsh interface portproxy delete v4tov4 listenport=27015 listenaddress=$($f[0]) | Out-Null
        }
    }
    netsh interface portproxy add v4tov4 listenaddress=$WinIp listenport=27015 connectaddress=127.0.0.1 connectport=27015 | Out-Null
    Get-NetFirewallRule -DisplayName $RuleName -ErrorAction SilentlyContinue | Remove-NetFirewallRule
    New-NetFirewallRule -DisplayName $RuleName -Direction Inbound -Action Allow -Protocol TCP `
        -LocalPort 27015 -LocalAddress $WinIp -Profile Any | Out-Null
}


# ¿Ubuntu llega de verdad al servicio de Apple por esa IP?
function Test-Relay([string]$ip) {
    $line = ((@('-d', $script:Distro, '--exec', 'bash', '-c', "timeout 3 bash -c 'exec 3<>/dev/tcp/$ip/27015' 2>/dev/null && echo si") | ForEach-Object { Quote-Arg $_ }) -join ' ')
    return ((Invoke-WslExe $line 60).Text.Trim() -eq 'si')
}
function Wait-Relay([string]$ip) {
    for ($i = 0; $i -lt 4; $i++) { if (Test-Relay $ip) { return $true }; Start-Sleep -Milliseconds 700 }
    return $false
}
# Arma o revisa el puente (sin ventana). Devuelve @{ ok; msg }.
# No alcanza con que netsh lo tenga anotado: al prender la PC, Windows lo carga antes de que
# exista la red de Ubuntu y queda sin escuchar. Por eso se prueba, y si no anda se rearma.
function Invoke-RelaySetup {
    if (-not (Test-AppleService)) { return @{ ok = $false; msg = 'No encuentro el servicio de Apple (puerto 27015). Abrí Apple Devices o iTunes.' } }
    if (Test-Relay '127.0.0.1') { return @{ ok = $true; msg = 'Ubuntu ya llega al servicio de Apple por 127.0.0.1 (red mirrored). No hace falta puente.' } }
    $line = ((@('-d', $script:Distro, '--exec', 'sh', '-c', "ip route show default | awk '{print `$3; exit}'") | ForEach-Object { Quote-Arg $_ }) -join ' ')
    $ip = (As-Text (((Invoke-WslExe $line 60).Text -split "`n") | Select-Object -First 1)).Trim()
    if ($ip -notmatch '^[0-9.]+$') { return @{ ok = $false; msg = 'No sé la IP de Windows que ve Ubuntu.' } }
    if (Test-Relay $ip) { return @{ ok = $true; msg = "Puente USB listo: $($ip):27015." } }
    if (-not $IsAdmin) { return @{ ok = $false; msg = 'Hace falta permiso de administrador para rearmar el puente USB.' } }
    try {
        Set-Relay $ip
        $ok = Wait-Relay $ip
        if (-not $ok) { Restart-Service iphlpsvc -Force -ErrorAction SilentlyContinue; $ok = Wait-Relay $ip }
        if ($ok) { return @{ ok = $true; msg = "Puente USB listo: $($ip):27015 -> 127.0.0.1:27015 (solo para Ubuntu)." } }
        return @{ ok = $false; msg = "Armé el puente USB en $($ip):27015, pero Ubuntu no llega. Puede ser el antivirus o el firewall de la PC." }
    }
    catch { return @{ ok = $false; msg = ('No pude armar el puente: ' + $_.Exception.Message) } }
}

# Un solo programa instalando a la vez (la ventana o el automático). $null si está ocupado.
function Enter-InstallLock {
    $m = New-Object System.Threading.Mutex($false, 'Local\GymTrackInstalando')
    $got = $false
    # Abandonado = el que lo tenía se cerró a la mitad: queda para este.
    try { $got = $m.WaitOne(0) } catch [System.Threading.AbandonedMutexException] { $got = $true }
    if ($got) { return $m }
    $m.Dispose(); return $null
}
function Exit-InstallLock($m) { if ($m) { try { $m.ReleaseMutex() } catch {}; $m.Dispose() } }

# --- Estado de la última instalación -----------------------------------------
# Cada app (GymTrack / la privada) con su archivo: $app es 'web', 'nativo' o 'privada'.
function Get-StateFile([string]$app) { if ($app -eq 'privada') { $StateFilePriv } else { $StateFile } }
function Load-State([string]$app = '') {
    $file = Get-StateFile $app
    $s = @{ lastInstall = ''; commit = ''; app = ''; udid = ''; conn = ''; lastCheck = ''; noticeKey = ''; lastSelfCheck = ''; lastAttempt = ''; lastRelogin = '' }
    if (Test-Path $file) {
        try { $j = Get-Content -Raw -Path $file | ConvertFrom-Json; foreach ($k in @($s.Keys)) { $v = $j.$k; if ($v -is [datetime]) { $s[$k] = $v.ToUniversalTime().ToString('o') } elseif ($v) { $s[$k] = [string]$v } } } catch {}
    }
    return $s
}
function Save-State($st, [string]$app = '') {
    if (-not (Test-Path $SettingsDir)) { New-Item -ItemType Directory -Path $SettingsDir | Out-Null }
    ($st | ConvertTo-Json) | Set-Content -Path (Get-StateFile $app) -Encoding UTF8
}
function Get-AgeDays($st) {
    if (-not $st.lastInstall) { return 999 }
    try { return ((Get-Date).ToUniversalTime() - [datetime]::Parse($st.lastInstall, $null, 'RoundtripKind').ToUniversalTime()).TotalDays } catch { return 999 }
}
function Record-Install([string]$text, [string]$app, [string]$udid, [string]$conn) {
    if (-not $udid) { $u = [regex]::Match($text, 'Installing to device: .*\(udid: ([0-9A-Fa-f-]+)\)'); if ($u.Success) { $udid = $u.Groups[1].Value } }
    $st = Load-State $app
    $st.lastInstall = (Get-Date).ToUniversalTime().ToString('o')
    $st.app = $app; $st.udid = $udid; $st.conn = $conn; $st.noticeKey = ''
    $m = [regex]::Match($text, 'COMMIT\|([0-9a-f]{40})')
    if ($m.Success) { $st.commit = $m.Groups[1].Value }
    Save-State $st $app
}
$LastInstallLog = Join-Path $SettingsDir 'ultima-instalacion.log'
function Save-LastInstallLog([string]$text) {
    try {
        if (-not (Test-Path $SettingsDir)) { New-Item -ItemType Directory -Path $SettingsDir | Out-Null }
        Set-Content -Path $LastInstallLog -Value $text -Encoding UTF8
    } catch {}
}
# Quedó instalada si gymtrack.sh llegó a imprimir el commit (solo lo hace después
# de instalar), aunque el código de salida diga otra cosa.
function Test-Installed([int]$code, [string]$text) {
    return ($code -eq 0) -or ($text -match '(?m)^COMMIT\|[0-9a-f]{40}')
}
# Si hay una instalación buena en ultima-instalacion.log que no quedó registrada
# (pasó con la versión que confundía el final), registrarla con la hora del archivo.
function Recover-InstallFromLog {
    try {
        if (-not (Test-Path $LastInstallLog)) { return }
        $text = As-Text (Get-Content -Path $LastInstallLog -Raw)
        $app = 'web'; if ($text -match 'GymTrack nativa') { $app = 'nativo' }
        $ma = [regex]::Match($text, '(?m)^APP\|(web|nativo|privada)'); if ($ma.Success) { $app = $ma.Groups[1].Value }
        $st = Load-State $app
        $m = [regex]::Match($text, '(?m)^COMMIT\|([0-9a-f]{40})')
        if (-not $m.Success) { return }
        $when = (Get-Item $LastInstallLog).LastWriteTimeUtc
        if ($st.lastInstall) {
            $prev = [datetime]::Parse($st.lastInstall, $null, 'RoundtripKind').ToUniversalTime()
            if ($prev -ge $when.AddMinutes(-1)) { return }
        }
        $u = [regex]::Match($text, 'Installing to device: .*\(udid: ([0-9A-Fa-f-]+)\)')
        $st.lastInstall = $when.ToString('o'); $st.commit = $m.Groups[1].Value; $st.app = $app
        if ($u.Success) { $st.udid = $u.Groups[1].Value }
        $st.noticeKey = ''
        Save-State $st $app
        Write-AppLog ('Registré la instalación de ' + $when.ToLocalTime().ToString('dd/MM HH:mm') + ' que había quedado sin registrar.')
    } catch { Report-Error $_ 'registrar instalación anterior' }
}
function Get-ErrorLine([string]$text) {
    $m = [regex]::Matches($text, '(?m)^ERRORLINE\|(.*)$')
    if ($m.Count -gt 0) { $e = $m[$m.Count - 1].Groups[1].Value.Trim(); if ($e) { return $e } }
    $e2 = @(($text -split "`n") | Where-Object { ($_ -match '^(Error|error|fatal)[: ]|^ERROR:') -and ($_ -notmatch 'La instalación falló') } | Select-Object -Last 1)
    if ($e2.Count -gt 0) { return (As-Text $e2[0]).Trim() }
    return ''
}
# Arma el mensaje de una instalación fallida a partir de la línea de error real
# (no de palabras sueltas en todo el log, que daba avisos equivocados).
# --- iTunes / Apple Devices (para el iPhone por Wi-Fi) ------------------------
# El servicio de Apple de Windows solo muestra el iPhone por Wi-Fi mientras
# iTunes o Apple Devices está abierto. Si hace falta, se abre minimizado y,
# si lo abrimos nosotros, se cierra al terminar.
Add-Type -Namespace GymTrack -Name Win -MemberDefinition '[DllImport("user32.dll")] public static extern bool ShowWindowAsync(IntPtr h, int cmd);' -ErrorAction SilentlyContinue
function Get-AppleSyncProcess {
    return (Get-Process -Name 'iTunes', 'AppleDevices', 'Apple Devices' -ErrorAction SilentlyContinue | Select-Object -First 1)
}
function Start-AppleSyncApp {
    # Devuelve $true si lo abrió (para cerrarlo después).
    if (Get-AppleSyncProcess) { return $false }
    try {
        $exe = @("$env:ProgramFiles\iTunes\iTunes.exe", "${env:ProgramFiles(x86)}\iTunes\iTunes.exe") | Where-Object { $_ -and (Test-Path $_) } | Select-Object -First 1
        if ($exe) { Start-Process -FilePath $exe -WindowStyle Minimized }
        else {
            $app = Get-StartApps -ErrorAction SilentlyContinue | Where-Object { $_.Name -match '^(iTunes|Apple Devices|Dispositivos Apple)$' } | Select-Object -First 1
            if (-not $app) { return $false }
            Start-Process -FilePath ('shell:AppsFolder\' + $app.AppID)
        }
        # Minimizarlo apenas tenga ventana (las apps de la Store no aceptan "minimizado" al abrir).
        for ($i = 0; $i -lt 20; $i++) {
            Start-Sleep -Milliseconds 500
            $p = Get-AppleSyncProcess
            if ($p -and $p.MainWindowHandle -ne [IntPtr]::Zero) { [void][GymTrack.Win]::ShowWindowAsync($p.MainWindowHandle, 6); break }
        }
        return $true
    } catch { Report-Error $_ 'abrir iTunes'; return $false }
}
function Stop-AppleSyncApp {
    $p = Get-AppleSyncProcess
    if ($p) { try { [void]$p.CloseMainWindow() } catch {} }
}
function Format-ErrLine([string]$e) { if ($e -match '^(?i)error') { return $e } else { return "Error: $e" } }
function Get-InstallFailureMessage([string]$text, [string]$conn) {
    $errLine = Get-ErrorLine $text
    $buildErr = @([regex]::Matches($text, '(?m)^BUILDERR\|(.*)$') | ForEach-Object { $_.Groups[1].Value.Trim() } | Where-Object { $_ } |
        ForEach-Object { $_ -replace '^.*?/(Sources/|ios-native/|ios/)', '$1' } | Select-Object -First 5)
    if ($text -match '(?m)^STAGE\|compilar') {
        $msg = 'La versión nueva no compiló. La app que ya está en el iPhone no se tocó.'
        if ($buildErr.Count -gt 0) { $msg += "`nPrimeros errores:`n" + ($buildErr -join "`n") }
        elseif ($errLine) { $msg += "`n$(Format-ErrLine $errLine)" }
        return @{ msg = $msg; auth = $false }
    }
    if ($text -match '(?m)^STAGE\|enviar') {
        $ok = 'La app se compiló bien'; if (Test-Lista) { $ok = 'La app lista se bajó bien' }
        if ($conn -eq 'network') { $msg = "$ok; falló el envío por Wi-Fi. Conectá el cable y tocá Instalar." }
        else { $msg = "$ok, pero no llegó al iPhone. Revisá el cable, desbloqueá el iPhone y tocá Instalar." }
        if ($text -match 'Input ended|CancellationError') { $msg = 'No se instaló: no se cambió el certificado de Apple (lo usa otra PC con este Apple ID). Usá otro Apple ID en esta PC, o tocá Instalar y aceptá el cambio.' }
        $msg += "`nLa app que ya está en el iPhone no se tocó."
        if ($errLine) { $msg += "`n$(Format-ErrLine $errLine)" }
        if ($conn -eq 'network' -and -not (Get-AppleSyncProcess)) { $msg += "`niTunes / Apple Devices estaba cerrado: con el iPhone por Wi-Fi tiene que estar abierto (puede estar minimizado)." }
        return @{ msg = $msg; auth = (Test-AuthProblem $text) }
    }
    $msg = 'La instalación falló.'
    if ($errLine) { $msg += "`n$(Format-ErrLine $errLine)" }
    $auth = $false
    if ($text -match '(?i)maximum number of apps|too many apps|limit of 3') { $msg += "`nCon un Apple ID gratis entran hasta 3 apps así por iPhone: borrá una que no uses (o una copia vieja de GymTrack) y tocá Instalar." }
    elseif ($text -match 'Developer Mode') { $msg += "`nActivá el Modo de desarrollador en el iPhone (Ajustes > Privacidad y seguridad), reiniciá y tocá Instalar otra vez." }
    elseif (Test-AuthProblem $text) { $auth = $true; $msg += "`nParece que la sesión de Apple venció: tocá ""Iniciar sesión"" (paso 2) y después Instalar." }
    elseif ($errLine -match '(?i)(muxError|could not connect|device not found|no device|lockdown|pairing)') { $msg += "`nNo se pudo hablar con el iPhone: abrí Apple Devices, desbloqueá el iPhone y probá otra vez (o tocá Preparar todo para rearmar el puente)." }
    elseif ($errLine -match '(?i)bundle.?id') { $msg += "`nEl bundle ID está ocupado: hay que cambiar bundleID en xtool.yml." }
    if ($conn -eq 'network' -and -not $auth) { $msg += "`nFue por Wi-Fi: probá también con el cable (fila ""Cable"")." }
    return @{ msg = $msg; auth = $auth }
}
function Test-AuthProblem([string]$text) {
    # Solo si xtool dice que no hay sesión, o la línea de error real habla de la cuenta.
    # (Antes miraba palabras sueltas en todo el log y daba falsas alarmas.)
    if ($text -match '(?m)^AUTH\|no') { return $true }
    $e = Get-ErrorLine $text
    return ($e -match '(?i)(xtool auth|not logged in|logged out|log in again|authenticat|unauthori[sz]ed|incorrect password|invalid (apple id|credentials|password)|session (has )?expired)')
}

# --- Contraseña del Apple ID aparte (opcional, cifrada con DPAPI) -------------
function Test-ApplePassword { return (Test-Path $SecretFile) }
function Save-ApplePassword([string]$plain) {
    if (-not (Test-Path $SettingsDir)) { New-Item -ItemType Directory -Path $SettingsDir | Out-Null }
    $sec = ConvertTo-SecureString -String $plain -AsPlainText -Force
    ConvertFrom-SecureString -SecureString $sec | Set-Content -Path $SecretFile -Encoding ASCII
}
function Get-ApplePasswordPlain {
    if (-not (Test-Path $SecretFile)) { return $null }
    try {
        $sec = (As-Text (Get-Content -Path $SecretFile -Raw)).Trim() | ConvertTo-SecureString
        $b = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($sec)
        try { return [Runtime.InteropServices.Marshal]::PtrToStringBSTR($b) } finally { [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($b) }
    } catch { return $null }
}
function Forget-ApplePassword { Remove-Item -Path $SecretFile -Force -ErrorAction SilentlyContinue }

# Corre gymtrack.sh y espera. $StdinText (la contraseña) va por la entrada estándar.
function Invoke-WslSync([string[]]$BashArgs, [string]$StdinText = $null) {
    $sec = 180
    if ($BashArgs[0] -eq 'linstall') { $sec = 2400 } elseif ($BashArgs[0] -eq 'install') { $sec = 7200 }
    $bytes = $null
    if ($StdinText) { $bytes = (New-Object System.Text.UTF8Encoding($false)).GetBytes($StdinText + "`n") }
    $r = Invoke-WslExe (Get-WslArgLine $BashArgs) $sec $bytes
    if ($bytes) { [Array]::Clear($bytes, 0, $bytes.Length) }
    return $r
}

# Un solo intento de volver a entrar con la contraseña guardada.
function Invoke-Relogin {
    $pw = Get-ApplePasswordPlain
    if (-not $pw -or -not $Settings.appleIdEmail) { return @{ ok = $false; tried = $false; text = '' } }
    $r = Invoke-WslSync @('relogin', $Settings.appleIdEmail) $pw
    $pw = $null
    return @{ ok = ($r.Code -eq 0 -and $r.Text -match 'RELOGIN\|ok'); tried = $true; text = $r.Text }
}

function Parse-Devices([string]$text) {
    $list = @()
    foreach ($l in ($text -split "`n")) {
        $f = $l.Trim() -split '\|'
        if ($f.Count -ge 5 -and $f[0] -eq 'DEVICE') {
            $c = 'USB'; if ($f.Count -ge 6 -and $f[5]) { $c = $f[5] }
            $list += , @{ udid = $f[1]; name = $f[2]; type = $f[3]; ver = $f[4]; conn = $c }
        }
    }
    return , $list
}
function ConnArg([string]$c) { if ($c -eq 'WiFi') { return 'network' } elseif ($c -eq 'USB') { return 'usb' } else { return '' } }

# --- El instalador se actualiza solo (desde GitHub, rama main) ----------------
# Baja los archivos de ios/windows del repo de GymTrack por https a una carpeta
# temporal, los revisa y recién ahí los cambia, guardando copia de los viejos.
# Si algo falla, quedan los que andaban. Nunca durante una instalación.
$RepoRaw = 'https://raw.githubusercontent.com/rsantiago21/gymtracksantiago'
$RepoApi = 'https://api.github.com/repos/rsantiago21/gymtracksantiago'
$InstallerFiles = @('GymTrackInstalador.ps1', 'gymtrack.sh', 'GymTrack-Instalar.bat')
function Get-InstallerVersion([string]$dir) {
    $f = Join-Path $dir 'version.txt'
    if (Test-Path $f) { return (As-Text (Get-Content -Path $f -Raw)).Trim() }
    return ''
}
function Get-LatestInstallerRef {
    if ($env:GYMTRACK_UPDATE_REF) { return $env:GYMTRACK_UPDATE_REF }
    $r = Invoke-RestMethod -Uri "$RepoApi/commits?sha=main&path=ios/windows&per_page=1" -UseBasicParsing -TimeoutSec 20 -Headers @{ 'User-Agent' = 'GymTrackInstalador' }
    return [string](@($r)[0].sha)
}
function Update-Installer([string]$dir) {
    $tmp = $null
    try {
        [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
        $ref = Get-LatestInstallerRef
        if ($ref -notmatch '^[0-9a-f]{40}$') { return @{ updated = $false; ok = $false; msg = 'No pude saber cuál es la última versión del instalador.' } }
        if ((Get-InstallerVersion $dir) -eq $ref) { return @{ updated = $false; ok = $true; msg = 'El instalador está al día.' } }
        $tmp = Join-Path ([IO.Path]::GetTempPath()) ('gymtrack-actualizar-' + [guid]::NewGuid().ToString('N'))
        New-Item -ItemType Directory -Path $tmp | Out-Null
        foreach ($f in $InstallerFiles) {
            Invoke-WebRequest -Uri "$RepoRaw/$ref/ios/windows/$f" -OutFile (Join-Path $tmp $f) -UseBasicParsing -TimeoutSec 60 -Headers @{ 'User-Agent' = 'GymTrackInstalador' }
        }
        # Revisar antes de cambiar nada: que estén completos y sean lo que parecen.
        $ps = Join-Path $tmp 'GymTrackInstalador.ps1'
        $tk = $null; $pe = $null
        [void][System.Management.Automation.Language.Parser]::ParseFile($ps, [ref]$tk, [ref]$pe)
        if ($pe -and $pe.Count -gt 0) { throw 'el archivo nuevo de la ventana viene incompleto o con errores' }
        if (-not (Select-String -Path $ps -Pattern 'function Update-Installer' -SimpleMatch -Quiet)) { throw 'el archivo nuevo no parece el instalador' }
        if ((As-Text (Get-Content -Path (Join-Path $tmp 'gymtrack.sh') -Raw)) -notmatch '^#!/usr/bin/env bash') { throw 'gymtrack.sh nuevo no parece el correcto' }
        if (-not (Select-String -Path (Join-Path $tmp 'GymTrack-Instalar.bat') -Pattern 'GymTrackInstalador.ps1' -SimpleMatch -Quiet)) { throw 'el .bat nuevo no parece el correcto' }
        # Windows quiere CRLF en .bat y .ps1 (GitHub los da con LF); la ventana con BOM por los acentos.
        foreach ($f in @('GymTrackInstalador.ps1', 'GymTrack-Instalar.bat')) {
            $p = Join-Path $tmp $f
            $txt = ([IO.File]::ReadAllText($p)) -replace "`r?`n", "`r`n"
            [IO.File]::WriteAllText($p, $txt, (New-Object System.Text.UTF8Encoding($f -like '*.ps1')))
        }
        # Cambiar, con copia de respaldo; si algo falla a la mitad, se vuelve atrás.
        $done = @()
        try {
            foreach ($f in $InstallerFiles) {
                $dst = Join-Path $dir $f
                if (Test-Path $dst) { Copy-Item -Path $dst -Destination "$dst.bak" -Force }
                Copy-Item -Path (Join-Path $tmp $f) -Destination $dst -Force
                $done += $f
            }
            Set-Content -Path (Join-Path $dir 'version.txt') -Value $ref -Encoding ASCII
        } catch {
            foreach ($f in $done) { $dst = Join-Path $dir $f; if (Test-Path "$dst.bak") { Copy-Item -Path "$dst.bak" -Destination $dst -Force } }
            throw
        }
        foreach ($f in $InstallerFiles) { Remove-Item -Path (Join-Path $dir "$f.bak") -Force -ErrorAction SilentlyContinue }
        return @{ updated = $true; ok = $true; ref = $ref; msg = "El instalador se actualizó solo (versión $($ref.Substring(0, 7)))." }
    } catch {
        return @{ updated = $false; ok = $false; msg = ('No pude actualizar el instalador (sigue la versión que tenías): ' + $_.Exception.Message) }
    } finally {
        if ($tmp) { Remove-Item -Path $tmp -Recurse -Force -ErrorAction SilentlyContinue }
    }
}

if ($SoloActualizar) {
    $r = Update-Installer $Here
    Write-AppLog $r.msg
    Write-Output $r.msg
    if ($r.ok) { exit 0 } else { exit 1 }
}

# --- Modo automático (tarea al iniciar sesión) --------------------------------
function Test-AutoTask { return [bool](Get-ScheduledTask -TaskName $TaskName -ErrorAction SilentlyContinue) }
function Copy-AppFiles {
    if (-not (Test-Path $AppDir)) { New-Item -ItemType Directory -Path $AppDir | Out-Null }
    if ((Resolve-Path $Here).Path -ne (Resolve-Path $AppDir).Path) {
        foreach ($f in @('GymTrackInstalador.ps1', 'gymtrack.sh', 'GymTrack-Instalar.bat', 'version.txt')) {
            $src = Join-Path $Here $f
            if (Test-Path $src) { Copy-Item -Path $src -Destination (Join-Path $AppDir $f) -Force }
        }
    }
}
$QuitFile = Join-Path $SettingsDir 'salir.txt'     # tocaste Salir: no volver hasta el próximo inicio de sesión
# Al iniciar sesión y, por si se cerró solo, cada 4 horas (si ya está corriendo no hace nada).
function New-AutoTriggers([string]$user) {
    return @((New-ScheduledTaskTrigger -AtLogOn -User $user), (New-ScheduledTaskTrigger -Once -At (Get-Date).Date -RepetitionInterval (New-TimeSpan -Hours 4)))
}
# Las PCs que ya tenían el automático prendido solo arrancaban al iniciar sesión.
function Update-AutoTask {
    try {
        $t = Get-ScheduledTask -TaskName $TaskName -ErrorAction SilentlyContinue
        if (-not $IsAdmin -or -not $t -or @($t.Triggers).Count -ge 2) { return }
        Set-ScheduledTask -TaskName $TaskName -Trigger (New-AutoTriggers ([Security.Principal.WindowsIdentity]::GetCurrent().Name)) | Out-Null
    } catch { Report-Error $_ 'actualizar la tarea automática' }
}
function Test-QuitThisSession {
    if (-not (Test-Path $QuitFile)) { return $false }
    $me = (Get-Process -Id $PID).SessionId
    $x = Get-Process -Name explorer -ErrorAction SilentlyContinue | Where-Object { $_.SessionId -eq $me -and $_.StartTime } | Sort-Object StartTime | Select-Object -First 1
    return ($x -and (Get-Item $QuitFile).LastWriteTime -gt $x.StartTime)
}
function Enable-AutoTask {
    Copy-AppFiles
    Remove-Item $QuitFile -Force -ErrorAction SilentlyContinue
    $user = [Security.Principal.WindowsIdentity]::GetCurrent().Name
    $ps1 = Join-Path $AppDir 'GymTrackInstalador.ps1'
    $action = New-ScheduledTaskAction -Execute 'powershell.exe' -Argument ('-NoProfile -ExecutionPolicy Bypass -STA -WindowStyle Hidden -File "' + $ps1 + '" -Fondo')
    $trigger = New-AutoTriggers $user
    # RunLevel Highest: corre con permiso de administrador sin preguntar cada vez,
    # para poder rearmar el puente 27015 si cambia la IP de Ubuntu.
    $principal2 = New-ScheduledTaskPrincipal -UserId $user -LogonType Interactive -RunLevel Highest
    $set = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -StartWhenAvailable `
        -ExecutionTimeLimit ([TimeSpan]::Zero) -MultipleInstances IgnoreNew
    Register-ScheduledTask -TaskName $TaskName -Action $action -Trigger $trigger -Principal $principal2 -Settings $set `
        -Description 'Renueva y actualiza GymTrack en el iPhone (Wi-Fi o cable). Se quita desde el instalador.' -Force | Out-Null
    Start-ScheduledTask -TaskName $TaskName
}
# La tarea que abre la ventana sin la pregunta de administrador. No arranca sola: la usa el
# ícono del menú Inicio. Se borra al desinstalar.
function Register-OpenTask {
    if (-not $IsAdmin) { return }
    try {
        $t = Get-OpenTask
        if ($t -and (Test-OpenTaskFor $t)) { return }
        $user = [Security.Principal.WindowsIdentity]::GetCurrent().Name
        $action = New-ScheduledTaskAction -Execute 'powershell.exe' -Argument ('-NoProfile -ExecutionPolicy Bypass -STA -WindowStyle Hidden -File "' + $PSCommandPath + '" -Abierto')
        $who = New-ScheduledTaskPrincipal -UserId $user -LogonType Interactive -RunLevel Highest
        $set = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -ExecutionTimeLimit ([TimeSpan]::Zero) -MultipleInstances Parallel -Priority 4
        Register-ScheduledTask -TaskName $OpenTask -Action $action -Principal $who -Settings $set `
            -Description 'Abre GymTrack para iPhone sin la pregunta de administrador. Se quita al desinstalar.' -Force -ErrorAction Stop | Out-Null
    } catch { Report-Error $_ 'preparar que abra sin preguntar' }
}
function Disable-AutoTask {
    try { Stop-ScheduledTask -TaskName $TaskName -ErrorAction SilentlyContinue } catch {}
    Unregister-ScheduledTask -TaskName $TaskName -Confirm:$false -ErrorAction SilentlyContinue
    Get-CimInstance Win32_Process -Filter "Name='powershell.exe'" -ErrorAction SilentlyContinue |
        Where-Object { $_.CommandLine -match 'GymTrackInstalador\.ps1"? -Fondo' } |
        ForEach-Object { Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue }
    if ((Resolve-Path $Here).Path -ne $AppDir) { Remove-Item -Path $AppDir -Recurse -Force -ErrorAction SilentlyContinue }
}

# --- PC nueva: WSL, Ubuntu propio e iTunes --------------------------------------
function Test-WslReady {
    # Si ya hay un Ubuntu, WSL anda (las versiones viejas de WSL no tienen --status).
    if (Get-UbuntuDistro) { return $true }
    try {
        $null = & $script:WslExe --status 2>&1
        return ($LASTEXITCODE -eq 0)
    } catch { return $false }
}
function Test-AppleSupport {
    return [bool](Get-Service -Name 'Apple Mobile Device Service' -ErrorAction SilentlyContinue) -or (Test-AppleService)
}
# Ubuntu propio para GymTrack: la imagen oficial de Ubuntu para WSL, revisada con su
# SHA256 publicado por Ubuntu, importada como "GymTrack". No pide crear usuario.
$UbuntuBase = 'https://cloud-images.ubuntu.com/wsl/releases/24.04/current'
function Invoke-ImportUbuntu {
    [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
    $arch = 'amd64'; if ($env:PROCESSOR_ARCHITECTURE -eq 'ARM64') { $arch = 'arm64' }
    $name = "ubuntu-noble-wsl-$arch-24.04lts.rootfs.tar.gz"
    if (-not (Test-Path $OwnDistroDir)) { New-Item -ItemType Directory -Path $OwnDistroDir -Force | Out-Null }
    $file = Join-Path $OwnDistroDir $name
    Write-Output 'Revisando la imagen oficial de Ubuntu...'
    # Como texto (Invoke-WebRequest lo da como bytes en Windows PowerShell 5.1).
    $sums = (New-Object System.Net.WebClient).DownloadString("$UbuntuBase/SHA256SUMS")
    $want = ''
    foreach ($l in ($sums -split "`n")) { $f = $l.Trim() -split '\s+'; if ($f.Count -ge 2 -and $f[1].TrimStart('*') -eq $name) { $want = $f[0].ToLower() } }
    if (-not $want) { throw "Ubuntu no publica $name." }
    $have = ''; if (Test-Path $file) { $have = (Get-FileHash -Algorithm SHA256 $file).Hash.ToLower() }
    if ($have -ne $want) {
        Write-Output 'Bajando Ubuntu (unos 350 MB, una sola vez)...'
        $wc = New-Object System.Net.WebClient
        $wc.DownloadFile("$UbuntuBase/$name", "$file.part")
        $have = (Get-FileHash -Algorithm SHA256 "$file.part").Hash.ToLower()
        if ($have -ne $want) { Remove-Item "$file.part" -Force; throw 'La descarga de Ubuntu vino cortada o distinta. Probá otra vez.' }
        Move-Item "$file.part" $file -Force
    }
    Write-Output 'Imagen de Ubuntu revisada (SHA256 igual al de Ubuntu).'
    Write-Output "Armando Ubuntu ""$OwnDistro"" en WSL..."
    $disk = Join-Path $OwnDistroDir 'disco'
    if (-not (Test-Path $disk)) { New-Item -ItemType Directory -Path $disk -Force | Out-Null }
    $out = & $script:WslExe --import $OwnDistro $disk $file --version 2 2>&1
    Write-Output (As-Text ($out -join "`n") -replace "`0", '')
    if ($LASTEXITCODE -ne 0) { throw 'WSL no pudo armar Ubuntu. Si dice que falta la virtualización, hay que activarla en la BIOS de la PC.' }
    $Settings.distroPropio = 'si'; Save-Settings
    Remove-Item $file -Force -ErrorAction SilentlyContinue
    Write-Output 'LISTO: Ubuntu para GymTrack está armado.'
}
# iTunes de Apple, bajado de apple.com: trae el servicio que deja ver el iPhone
# (Apple Mobile Device Service). Solo si no hay iTunes ni Apple Devices.
$ITunesUrl = 'https://www.apple.com/itunes/download/win64'
function Invoke-InstallITunes {
    if (Test-AppleSupport) { Write-Output 'iTunes / Apple Devices ya está: no hace falta instalar nada.'; return }
    [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
    $exe = Join-Path ([IO.Path]::GetTempPath()) 'iTunes64Setup.exe'
    Write-Output 'Bajando iTunes de apple.com (unos 250 MB)...'
    $wc = New-Object System.Net.WebClient
    $wc.Headers.Add('User-Agent', 'Mozilla/5.0 (Windows NT 10.0; Win64; x64)')
    $wc.DownloadFile($ITunesUrl, $exe)
    $sig = Get-AuthenticodeSignature -FilePath $exe
    if ($sig.Status -ne 'Valid' -or $sig.SignerCertificate.Subject -notmatch 'O=Apple Inc\.') {
        Remove-Item $exe -Force -ErrorAction SilentlyContinue
        throw ('El instalador de iTunes no viene firmado por Apple (' + $sig.Status + '). No lo abrí.')
    }
    Write-Output ('Firma revisada: ' + $sig.SignerCertificate.Subject.Split(',')[0])
    Write-Output 'Instalando iTunes (sin ventanas, unos minutos)...'
    # El .exe de Apple no instala en silencio: se desarma y se instalan sus partes
    # (las mismas que instala él): el servicio del iPhone, Bonjour (para verlo por
    # Wi-Fi) e iTunes. Cada parte tiene que venir firmada por Apple.
    $dir = Join-Path ([IO.Path]::GetTempPath()) ('gymtrack-itunes-' + [guid]::NewGuid().ToString('N'))
    New-Item -ItemType Directory -Path $dir | Out-Null
    try {
        Start-Process -FilePath $exe -ArgumentList '/extract' -WorkingDirectory $dir -Wait | Out-Null
        $msis = @(Get-ChildItem -Path $dir -Filter *.msi -Recurse -ErrorAction SilentlyContinue)
        if ($msis.Count -eq 0) { Start-Process -FilePath $exe -ArgumentList ('/extract "' + $dir + '"') -Wait | Out-Null; $msis = @(Get-ChildItem -Path $dir -Filter *.msi -Recurse -ErrorAction SilentlyContinue) }
        if ($msis.Count -eq 0) { throw 'No pude desarmar el instalador de iTunes.' }
        Write-Output ('Partes: ' + (($msis | ForEach-Object { $_.Name }) -join ', '))
        $order = @('AppleApplicationSupport64.msi', 'AppleMobileDeviceSupport64.msi', 'Bonjour64.msi', 'iTunes64.msi')
        $restart = $false
        foreach ($n in $order) {
            $m = $msis | Where-Object { $_.Name -eq $n } | Select-Object -First 1
            if (-not $m) { continue }
            $ms = Get-AuthenticodeSignature -FilePath $m.FullName
            if ($ms.Status -ne 'Valid' -or $ms.SignerCertificate.Subject -notmatch 'O=Apple Inc\.') { throw "$n no viene firmado por Apple ($($ms.Status))." }
            Write-Output "Instalando $n..."
            $p = Start-Process -FilePath 'msiexec.exe' -ArgumentList ('/i "' + $m.FullName + '" /qn /norestart REBOOT=ReallySuppress') -Wait -PassThru
            if ($p.ExitCode -eq 3010) { $restart = $true }
            elseif ($p.ExitCode -ne 0) { throw "$n terminó con el código $($p.ExitCode)." }
        }
    } finally {
        Remove-Item $exe -Force -ErrorAction SilentlyContinue
        Remove-Item $dir -Recurse -Force -ErrorAction SilentlyContinue
    }
    if (-not (Test-AppleSupport)) { throw 'Se instaló iTunes, pero no veo el servicio de Apple. Reiniciá Windows y abrí GymTrack otra vez.' }
    if ($restart) { Write-Output 'iTunes pide reiniciar Windows para terminar.' }
    Write-Output 'LISTO: iTunes instalado.'
}
# Al desinstalar: quita lo que armó el instalador. El Apple ID guardado se borra.
function Invoke-Uninstall {
    Disable-AutoTask
    Unregister-ScheduledTask -TaskName $OpenTask -Confirm:$false -ErrorAction SilentlyContinue
    Get-NetFirewallRule -DisplayName $RuleName -ErrorAction SilentlyContinue | Remove-NetFirewallRule -ErrorAction SilentlyContinue
    foreach ($l in (netsh interface portproxy show v4tov4)) {
        $f = ($l.Trim() -split '\s+')
        if ($f.Count -ge 4 -and $f[1] -eq '27015') { netsh interface portproxy delete v4tov4 listenport=27015 listenaddress=$($f[0]) | Out-Null }
    }
    Forget-ApplePassword
    if ($Settings.distroPropio -eq 'si') { & $script:WslExe --unregister $OwnDistro 2>&1 | Out-Null }
}

# Lo que corre GymTrack-Setup.exe (y la ventana, en otro proceso).
if ($Setup) {
    $code = 0
    try {
        switch ($Setup) {
            'ubuntu' { Invoke-ImportUbuntu }
            'itunes' { Invoke-InstallITunes }
            'despues' {
                Register-OpenTask
                # Después de instalar o actualizar con el setup: si el automático estaba
                # prendido, lo vuelve a arrancar con los archivos nuevos.
                if (Test-AutoTask) { Remove-Item $QuitFile -Force -ErrorAction SilentlyContinue; Update-AutoTask; Start-ScheduledTask -TaskName $TaskName }
            }
            'antes' { Get-CimInstance Win32_Process -Filter "Name='powershell.exe'" -ErrorAction SilentlyContinue | Where-Object { $_.CommandLine -match 'GymTrackInstalador\.ps1"? -Fondo' } | ForEach-Object { Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue } }
            'desinstalar' { Invoke-Uninstall }
            default { throw "Acción desconocida: $Setup" }
        }
    } catch { Write-Output ('ERROR: ' + $_.Exception.Message); $code = 1 }
    exit $code
}

# --- Modo fondo ---------------------------------------------------------------
$script:LastFondo = ''     # lo último que pasó, para contarlo si tocaste "Renovar ahora"
function Write-FondoLog([string]$s) {
    $script:LastFondo = $s
    try {
        if ((Test-Path $FondoLog) -and (Get-Item $FondoLog).Length -gt 2MB) { Remove-Item $FondoLog -Force }
        Add-Content -Path $FondoLog -Value ("[{0}] {1}" -f (Get-Date -Format 'yyyy-MM-dd HH:mm'), $s) -Encoding UTF8
    } catch {}
}
function Notify-Once([string]$key, [string]$title, [string]$msg) {
    # Un mismo aviso como mucho una vez por día.
    $script:LastFondo = $msg
    $st = Load-State
    $k = (Get-Date -Format 'yyyy-MM-dd') + ':' + $key
    if ($st.noticeKey -eq $k) { return }
    $st.noticeKey = $k; Save-State $st
    if ($script:Tray) { $script:Tray.ShowBalloonTip(20000, $title, $msg, [System.Windows.Forms.ToolTipIcon]::Warning) }
    Write-FondoLog "AVISO: $title - $msg"
}

# Arranca otra vez el automático con los archivos nuevos (sigue con permisos de administrador).
# Esta copia se cierra apenas termina el ciclo.
function Restart-Fondo([string]$ver) {
    Start-Process powershell.exe -WindowStyle Hidden -ArgumentList ('-NoProfile -ExecutionPolicy Bypass -STA -WindowStyle Hidden -File "' + $PSCommandPath + '" -Fondo -Actualizado ' + $ver.Substring(0, [math]::Min(7, $ver.Length)))
    $script:RestartForUpdate = $true
}
function Invoke-AutoCycle([bool]$Force) {
    $script:CycleNotes = @()
    $mx = Enter-InstallLock
    if (-not $mx) { $script:CycleNotes += 'Ya hay una instalación en marcha. Esperá que termine.'; return }
    try {
        # Si la ventana ya cambió los archivos por una versión nueva, seguir con esa.
        $disk = Get-InstallerVersion $Here
        if (-not $TestMode -and -not $Force -and $disk -match '^[0-9a-f]{40}$' -and $disk -ne $script:RunningVersion) { Restart-Fondo $disk; return }
        # Primero, ¿hay versión nueva del instalador? (como mucho una vez cada 20 h)
        $stU = Load-State
        $sinceU = 999
        if ($stU.lastSelfCheck) { try { $sinceU = ((Get-Date).ToUniversalTime() - [datetime]::Parse($stU.lastSelfCheck, $null, 'RoundtripKind').ToUniversalTime()).TotalHours } catch {} }
        if (-not $TestMode -and -not $Force -and $sinceU -ge $UpdateEveryHours) {
            $stU.lastSelfCheck = (Get-Date).ToUniversalTime().ToString('o'); Save-State $stU
            $u = Update-Installer $Here
            Write-FondoLog $u.msg
            if ($u.updated) {
                Restart-Fondo $u.ref
                return
            }
        }
        $script:Distro = Get-UbuntuDistro
        if (-not $script:Distro) { Write-FondoLog 'No encuentro Ubuntu.'; $script:CycleNotes += $script:LastFondo; return }
        try { Copy-BashScript } catch { Write-FondoLog $_.Exception.Message; $script:CycleNotes += $script:LastFondo; return }
        $relay = Invoke-RelaySetup
        if (-not $relay.ok) { Write-FondoLog $relay.msg }

        Recover-InstallFromLog
        # Una app por vez; si una falla, la otra igual se intenta.
        foreach ($a in (Get-AutoApps)) { try { Invoke-RenewApp $a $Force } catch { Report-Error $_ "renovar $(Get-AppTitle $a)"; $script:LastFondo = "$(Get-AppTitle $a): algo falló. El detalle está en fondo.log." }; $script:CycleNotes += $script:LastFondo }
    } finally { Exit-InstallLock $mx }
}
function Get-AppTitle([string]$app) { switch ($app) { 'nativo' { 'GymTrack nativa' } 'privada' { if ($Settings.privNombre) { $Settings.privNombre } else { 'Tu otra app' } } default { 'GymTrack' } } }
# Qué renueva solo: GymTrack (salvo que en esta PC solo hayas instalado la otra) y la privada
# si ya la instalaste una vez desde acá.
function Get-AutoApps {
    $l = @()
    if ((Load-State).lastInstall -or $Settings.app -ne 'privada') { $l += $Settings.gymApp }
    if ((Load-State 'privada').lastInstall) { $l += 'privada' }
    return , $l
}
# En el automático, como mucho un intento por día: cada uno puede hacer que Apple mande un
# código a tus dispositivos, y muchos seguidos pueden bloquear la cuenta.
function Invoke-AutoRelogin([bool]$Force) {
    $st = Load-State
    if (-not $Force -and $st.lastRelogin) {
        try { if (((Get-Date).ToUniversalTime() - [datetime]::Parse($st.lastRelogin, $null, 'RoundtripKind').ToUniversalTime()).TotalHours -lt 22) { return @{ ok = $false; tried = (Test-ApplePassword); text = '' } } } catch {}
    }
    if (Test-ApplePassword) { $st.lastRelogin = (Get-Date).ToUniversalTime().ToString('o'); Save-State $st }
    return (Invoke-Relogin)
}
function Invoke-RenewApp([string]$app, [bool]$Force) {
        $appName = Get-AppTitle $app
        $st = Load-State $app
        $age = Get-AgeDays $st
        # Nunca reinstalar en bucle: después de un intento, esperar 3 horas al siguiente.
        if (-not $Force -and $st.lastAttempt) {
            try {
                $sinceA = ((Get-Date).ToUniversalTime() - [datetime]::Parse($st.lastAttempt, $null, 'RoundtripKind').ToUniversalTime()).TotalHours
                if ($sinceA -lt 3) { return }
            } catch {}
        }
        $renew = $Force -or ($age -ge $RenewDays) -or ($st.app -and $st.app -ne $app)
        $update = $false
        if (-not $renew) {
            $since = 999
            if ($st.lastCheck) { try { $since = ((Get-Date).ToUniversalTime() - [datetime]::Parse($st.lastCheck, $null, 'RoundtripKind').ToUniversalTime()).TotalHours } catch {} }
            if ($since -lt $UpdateEveryHours) { return }
            if (Test-Lista) {
                # La versión lista en GitHub: cambia solo cuando cambió algo de las apps.
                $c = Invoke-WslSync @('llatest', $app)
                $m = [regex]::Match($c.Text, 'LATEST\|([0-9a-f]{40})')
                if ($m.Success) { $c.Text = $(if ($m.Groups[1].Value -ne $st.commit) { 'CHANGED|si' } else { 'CHANGED|no' }) }
            } else {
                $c = Invoke-WslSync @('changed', $app, $st.commit)
            }
            $st = Load-State $app; $st.lastCheck = (Get-Date).ToUniversalTime().ToString('o'); Save-State $st $app
            if ($c.Text -match 'CHANGED\|si') { $update = $true; Write-FondoLog "${appName}: hay versión nueva en GitHub." }
            elseif ($c.Text -match 'CHANGED\|no') { Write-FondoLog "${appName}: sin cambios en GitHub."; return }
            else { Write-FondoLog ("${appName}: no pude revisar GitHub: " + $c.Text.Trim()); return }
        }

        $d = Invoke-WslSync @((Act 'devices'))
        $devsFound = Parse-Devices $d.Text
        $openedSync = $false
        $haveUsb = @($devsFound | Where-Object { $_.conn -eq 'USB' -and (-not $st.udid -or $_.udid -eq $st.udid) }).Count -gt 0
        if (-not $haveUsb -and -not (Get-AppleSyncProcess)) {
            # Por Wi-Fi el iPhone solo aparece con iTunes / Apple Devices abierto.
            $openedSync = Start-AppleSyncApp
            if ($openedSync) {
                Write-FondoLog 'Abrí iTunes / Apple Devices minimizado para ver el iPhone por Wi-Fi.'
                $relayOk = $false
                for ($i = 0; $i -lt 9; $i++) {
                    Start-Sleep -Seconds 5
                    # Con Apple Devices / iTunes de la Store el servicio recién existe ahora: armar el puente acá.
                    if (-not $relayOk) { $relayOk = (Invoke-RelaySetup).ok; if (-not $relayOk) { continue } }
                    $d = Invoke-WslSync @((Act 'devices'))
                    $devsFound = Parse-Devices $d.Text
                    if (@($devsFound | Where-Object { -not $st.udid -or $_.udid -eq $st.udid }).Count -gt 0) { break }
                }
            }
        }
        $dev = $null
        if ($st.udid) {
            $mine = @($devsFound | Where-Object { $_.udid -eq $st.udid })
            $dev = ($mine | Where-Object { $_.conn -eq 'USB' } | Select-Object -First 1)
            if (-not $dev) { $dev = $mine | Select-Object -First 1 }
        }
        # Con un iPhone ya conocido, nunca instalar en otro que justo esté conectado.
        if (-not $dev -and -not $st.udid -and $devsFound.Count -eq 1) { $dev = $devsFound[0] }
        if (-not $dev) {
            if ($openedSync) { Stop-AppleSyncApp }
            Write-FondoLog 'No veo el iPhone (ni por Wi-Fi ni por cable). Pruebo más tarde.'
            if ($age -ge $WarnDays) { Notify-Once 'sin-iphone' "$appName vence pronto" 'No encuentro el iPhone. Ponelo en el mismo Wi-Fi que la PC (desbloqueado) o conectalo por cable.' }
            return
        }

        $a = Invoke-WslSync @('authstatus')
        if ($a.Text -match 'AUTH\|no') {
            $rl = Invoke-AutoRelogin $Force
            if (-not $rl.ok) {
                if ($rl.tried) { Notify-Once 'apple-codigo' 'GymTrack: Apple pide iniciar sesión' 'No pude entrar solo (puede que Apple pida el código). Abrí GymTrack (menú Inicio) y tocá "Iniciar sesión".' }
                else { Notify-Once 'apple-sesion' 'GymTrack: la sesión de Apple venció' 'Abrí GymTrack (menú Inicio) y tocá "Iniciar sesión".' }
                if ($openedSync) { Stop-AppleSyncApp }
                return
            }
        }

        $stA = Load-State $app; $stA.lastAttempt = (Get-Date).ToUniversalTime().ToString('o'); Save-State $stA $app
        $why = 'renovar'; if ($update) { $why = 'versión nueva' }
        Write-FondoLog "Instalando $appName ($why) en $($dev.name) por $($dev.conn)..."
        $r = Invoke-WslSync @((Act 'install'), $dev.udid, $app, (ConnArg $dev.conn))
        Save-LastInstallLog $r.Text
        if (-not (Test-Installed $r.Code $r.Text) -and (Test-AuthProblem $r.Text)) {
            $rl = Invoke-AutoRelogin $Force
            if ($rl.ok) { $r = Invoke-WslSync @((Act 'install'), $dev.udid, $app, (ConnArg $dev.conn)); Save-LastInstallLog $r.Text }
            elseif ($rl.tried) { Notify-Once 'apple-codigo' 'GymTrack: Apple pide iniciar sesión' 'No pude entrar solo (puede que Apple pida el código). Abrí GymTrack (menú Inicio) y tocá "Iniciar sesión".'; if ($openedSync) { Stop-AppleSyncApp }; return }
            else { Notify-Once 'apple-sesion' 'GymTrack: la sesión de Apple venció' 'Abrí GymTrack (menú Inicio) y tocá "Iniciar sesión".'; if ($openedSync) { Stop-AppleSyncApp }; return }
        }
        if ($openedSync) { Stop-AppleSyncApp }
        if (Test-Installed $r.Code $r.Text) {
            Record-Install $r.Text $app $dev.udid (ConnArg $dev.conn)
            Write-FondoLog "Listo ($why): $appName."
        } else {
            $tail = (($r.Text -split "`n") | Where-Object { $_.Trim() } | Select-Object -Last 15) -join ' | '
            Write-FondoLog ("Falló ${appName}: " + (Get-ErrorLine $r.Text) + ' | ' + $tail)
            if ($r.Text -match 'Input ended|CancellationError') { Notify-Once 'certificado' 'GymTrack: Apple pide cambiar el certificado' 'Lo usa otra PC con este mismo Apple ID. Abrí GymTrack (menú Inicio) y tocá Instalar para decidir.' }
            elseif ($age -ge $WarnDays) { Notify-Once "fallo-$app" "${appName}: no pude renovar" 'La app vence pronto. Abrí el instalador y tocá Instalar para ver el detalle.' }
        }
}

if ($Fondo -and $TestMode) {
    # Prueba automática: un ciclo completo y salir.
    try { Invoke-AutoCycle $true } catch { Report-Error $_ 'prueba modo automático' }
    exit
}
if ($Fondo) {
    $one = New-Object System.Threading.Mutex($false, 'Local\GymTrackFondo')
    $wait = 0; if ($Actualizado) { $wait = 60000 }   # la versión vieja se está cerrando
    $got = $false
    try { $got = $one.WaitOne($wait) } catch [System.Threading.AbandonedMutexException] { $got = $true }
    if (-not $got) { exit }
    if (-not $Actualizado -and (Test-QuitThisSession)) { exit }
    $script:RunningVersion = Get-InstallerVersion $Here
    Update-AutoTask
    if ($Actualizado) { Write-FondoLog "Modo automático reiniciado con el instalador nuevo ($Actualizado)." }
    function Invoke-FondoTick([bool]$Force) {
        try { Invoke-AutoCycle $Force } catch { Report-Error $_ 'modo automático' }
        if ($script:RestartForUpdate) { $script:Tray.Visible = $false; [System.Windows.Forms.Application]::Exit() }
    }
    $script:Tray = New-Object System.Windows.Forms.NotifyIcon
    $script:Tray.Icon = [System.Drawing.SystemIcons]::Information
    $script:Tray.Text = 'GymTrack: renovación automática'
    $menu = New-Object System.Windows.Forms.ContextMenuStrip
    [void]$menu.Items.Add('Renovar ahora', $null, {
        $script:Tray.ShowBalloonTip(10000, 'GymTrack', 'Renovando. Puede tardar unos minutos; te aviso al terminar.', [System.Windows.Forms.ToolTipIcon]::Info)
        [System.Windows.Forms.Application]::DoEvents()
        Invoke-FondoTick $true
        $t = (@($script:CycleNotes | Where-Object { $_ }) -join "`n"); if (-not $t) { $t = 'Algo falló. El detalle está en fondo.log.' }
        $script:Tray.ShowBalloonTip(20000, 'GymTrack', $t.Substring(0, [math]::Min(230, $t.Length)), [System.Windows.Forms.ToolTipIcon]::Info)
    })
    [void]$menu.Items.Add('Abrir instalador', $null, { Start-Process powershell.exe -ArgumentList ('-NoProfile -ExecutionPolicy Bypass -STA -File "' + $PSCommandPath + '"') })
    [void]$menu.Items.Add('Salir (hasta el próximo inicio)', $null, { try { Set-Content -Path $QuitFile -Value 'salir' -Encoding ASCII } catch {}; $script:Tray.Visible = $false; [System.Windows.Forms.Application]::Exit() })
    $script:Tray.ContextMenuStrip = $menu
    $script:Tray.Visible = $true
    Write-FondoLog 'Modo automático iniciado.'
    $first = New-Object System.Windows.Forms.Timer
    $first.Interval = 3 * 60 * 1000   # 3 minutos después de iniciar sesión
    $first.Add_Tick({ $first.Stop(); Invoke-FondoTick $false })
    $every = New-Object System.Windows.Forms.Timer
    $every.Interval = 60 * 60 * 1000  # después, cada hora
    $every.Add_Tick({ Invoke-FondoTick $false })
    $first.Start(); $every.Start()
    [System.Windows.Forms.Application]::Run()
    $script:Tray.Dispose()
    exit
}

# --- Ventana -----------------------------------------------------------------
$form = New-Object System.Windows.Forms.Form
$form.Text = 'GymTrack para iPhone'
# Que entre en la pantalla con cualquier escala de Windows: la ventana se ajusta al
# área de trabajo, se puede agrandar o maximizar, la parte de arriba se desplaza
# y el log (lo que se está corriendo) queda siempre abajo a la vista.
$wa = [System.Windows.Forms.Screen]::PrimaryScreen.WorkingArea
$form.Size = New-Object System.Drawing.Size([math]::Min(840, $wa.Width), [math]::Min(940, $wa.Height))
$form.MinimumSize = New-Object System.Drawing.Size(520, 420)
$form.StartPosition = 'CenterScreen'
$bottom = New-Object System.Windows.Forms.Panel
$bottom.Dock = 'Bottom'; $bottom.Height = 170
$bottom.Padding = New-Object System.Windows.Forms.Padding(12, 4, 12, 8)
$main = New-Object System.Windows.Forms.Panel
$main.Dock = 'Fill'; $main.AutoScroll = $true
$form.Controls.Add($main)
$form.Controls.Add($bottom)
$main.BringToFront()
$form.Font = New-Object System.Drawing.Font('Segoe UI', 9)

function New-Ctl($type, $x, $y, $w, $h, $parent) {
    $c = New-Object $type
    $c.Location = New-Object System.Drawing.Point($x, $y)
    $c.Size = New-Object System.Drawing.Size($w, $h)
    $parent.Controls.Add($c)
    return $c
}

# 1. Preparar
$g1 = New-Ctl System.Windows.Forms.GroupBox 12 8 780 252 $main
$g1.Text = '1. Preparar la PC (una vez)'
$checks = New-Ctl System.Windows.Forms.ListView 12 22 470 150 $g1
$checks.View = 'Details'; $checks.FullRowSelect = $true; $checks.HeaderStyle = 'Nonclickable'
[void]$checks.Columns.Add('Pieza', 210); [void]$checks.Columns.Add('Estado', 240)
$CheckSets = @{
    lista = [ordered]@{
        winwsl = 'WSL de Windows'; wsl = 'Ubuntu (WSL)'; xtool = 'xtool (firma e instala)'
        apple = 'iTunes / Apple Devices'; relay = 'Puente USB a Ubuntu'; app = 'App lista en GitHub'
    }
    compilar = [ordered]@{
        wsl = 'Ubuntu (WSL)'; swift = 'Swift 6.4 o más'; xtool = 'xtool'; sdk = 'Archivos de iOS (xtool setup)'
        usb = 'Herramientas USB del iPhone'; repo = 'Código de GymTrack'; apple = 'Apple Devices / iTunes'; relay = 'Puente USB a Ubuntu'
    }
}
$CheckItems = @{}
function Build-CheckRows {
    $checks.Items.Clear(); $script:CheckItems = @{}
    $set = $CheckSets.lista; if (-not (Test-Lista)) { $set = $CheckSets.compilar }
    foreach ($k in $set.Keys) {
        $it = New-Object System.Windows.Forms.ListViewItem($set[$k])
        [void]$it.SubItems.Add('...')
        [void]$checks.Items.Add($it); $script:CheckItems[$k] = $it
    }
}
function Set-CheckRow([string]$key, [bool]$ok, [string]$detail) {
    $it = $script:CheckItems[$key]; if (-not $it) { return }
    if ($ok) { $t = [string][char]0x2713 + ' listo' } else { $t = [string][char]0x2717 + ' falta' }
    if ($detail) { $t += "  ($detail)" }
    $it.SubItems[1].Text = $t
    if ($ok) { $it.ForeColor = [System.Drawing.Color]::DarkGreen } else { $it.ForeColor = [System.Drawing.Color]::Firebrick }
}

$lblModo = New-Ctl System.Windows.Forms.Label 495 22 275 18 $g1
$lblModo.Text = 'Cómo se arma la app:'
$cmbModo = New-Ctl System.Windows.Forms.ComboBox 495 42 275 24 $g1
$cmbModo.DropDownStyle = 'DropDownList'
[void]$cmbModo.Items.Add('Lista de GitHub (sin Xcode, recomendado)')
[void]$cmbModo.Items.Add('Compilar en esta PC (necesita Xcode)')
$cmbModo.SelectedIndex = $(if (Test-Lista) { 0 } else { 1 })
$lblXip = New-Ctl System.Windows.Forms.Label 495 72 275 18 $g1
$lblXip.Text = 'Xcode .xip (solo la primera vez):'
$txtXip = New-Ctl System.Windows.Forms.TextBox 495 92 200 22 $g1
$txtXip.Text = $Settings.xip
$btnXip = New-Ctl System.Windows.Forms.Button 700 91 70 24 $g1
$btnXip.Text = 'Buscar...'
$btnPrep = New-Ctl System.Windows.Forms.Button 495 128 275 34 $g1
$btnPrep.Text = 'Preparar todo'
$btnCheck = New-Ctl System.Windows.Forms.Button 12 180 150 28 $g1
$btnCheck.Text = 'Revisar otra vez'
$lblUser = New-Ctl System.Windows.Forms.Label 170 186 310 18 $g1
$lblNote = New-Ctl System.Windows.Forms.Label 12 214 760 34 $g1
function Update-ModeControls {
    $comp = -not (Test-Lista)
    $lblXip.Visible = $comp; $txtXip.Visible = $comp; $btnXip.Visible = $comp
    if ($comp) { $lblNote.Text = 'Modo compilar: la contraseña de Ubuntu se escribe en la ventana negra de Ubuntu que se abre (nunca se guarda) y hace falta el Xcode .xip.' }
    else { $lblNote.Text = 'Preparar todo instala lo que falte (WSL, Ubuntu, xtool, iTunes de apple.com). Windows puede pedir permiso o reiniciar una vez. No hace falta Xcode ni contraseña de Ubuntu.' }
    Build-CheckRows
}

# 2. Apple ID
$gA = New-Ctl System.Windows.Forms.GroupBox 12 266 780 150 $main
$gA.Text = '2. Tu Apple ID (se usa y se guarda solo en esta PC)'
$lblMail = New-Ctl System.Windows.Forms.Label 12 26 80 18 $gA
$lblMail.Text = 'Correo:'
$txtMail = New-Ctl System.Windows.Forms.TextBox 95 22 250 22 $gA
$txtMail.Text = $Settings.appleIdEmail
$lblPass = New-Ctl System.Windows.Forms.Label 12 56 80 18 $gA
$lblPass.Text = 'Contraseña:'
$txtApplePw = New-Ctl System.Windows.Forms.TextBox 95 52 250 22 $gA
$txtApplePw.UseSystemPasswordChar = $true
$chkPw = New-Ctl System.Windows.Forms.CheckBox 95 80 260 22 $gA
$chkPw.Text = 'Recordarla (cifrada, solo en esta PC)'
$btnLogin = New-Ctl System.Windows.Forms.Button 360 20 200 30 $gA
$btnLogin.Text = 'Iniciar sesión'
$btnPwForget = New-Ctl System.Windows.Forms.Button 570 20 198 30 $gA
$btnPwForget.Text = 'Olvidar la contraseña'
$lblAuth = New-Ctl System.Windows.Forms.Label 360 58 408 44 $gA
$lblPw = New-Ctl System.Windows.Forms.Label 12 106 756 40 $gA
$lblPw.Text = 'Si Apple pide el código de 2 pasos, te lo pregunto acá (nunca se guarda). El Apple ID no tiene que ser el iCloud del iPhone: puede ser uno aparte, solo para esto.'

# 3. iPhone
$g2 = New-Ctl System.Windows.Forms.GroupBox 12 422 780 170 $main
$g2.Text = '3. Elegir el iPhone (por cable, o por Wi-Fi después de la primera vez)'
$devs = New-Ctl System.Windows.Forms.ListView 12 22 600 136 $g2
$devs.View = 'Details'; $devs.FullRowSelect = $true; $devs.MultiSelect = $false; $devs.HideSelection = $false
[void]$devs.Columns.Add('Nombre', 170); [void]$devs.Columns.Add('Conexión', 70); [void]$devs.Columns.Add('Modelo', 95); [void]$devs.Columns.Add('iOS', 50); [void]$devs.Columns.Add('ID', 210)
$btnDevs = New-Ctl System.Windows.Forms.Button 622 22 148 32 $g2
$btnDevs.Text = 'Buscar iPhones'
$btnNuevo = New-Ctl System.Windows.Forms.Button 622 62 148 32 $g2
$btnNuevo.Text = 'iPhone nuevo: pasos'
$btnWifi = New-Ctl System.Windows.Forms.Button 622 102 148 32 $g2
$btnWifi.Text = 'Wi-Fi: primera vez'

# 4. Instalar
$g3 = New-Ctl System.Windows.Forms.GroupBox 12 598 780 135 $main
$g3.Text = '4. Instalar (también sirve para renovar los 7 días)'
$lblApp = New-Ctl System.Windows.Forms.Label 12 26 40 20 $g3
$lblApp.Text = 'App:'
$cmbApp = New-Ctl System.Windows.Forms.ComboBox 56 22 486 24 $g3
$cmbApp.DropDownStyle = 'DropDownList'
[void]$cmbApp.Items.Add('GymTrack vieja (la web adentro, carpeta ios)')
[void]$cmbApp.Items.Add('GymTrack nativa (la completa, carpeta ios-native)')
function Get-PrivItem { if ($Settings.privNombre) { "$($Settings.privNombre) (tu app privada de GitHub)" } else { 'Mi otra app (privada: primero tocá Entrar a GitHub)' } }
[void]$cmbApp.Items.Add((Get-PrivItem))
$cmbApp.SelectedIndex = $(switch ($Settings.app) { 'nativo' { 1 } 'privada' { 2 } default { 0 } })
$cmbApp.Add_SelectedIndexChanged({
    if ($script:Loading -or $cmbApp.SelectedIndex -lt 0) { return }
    $Settings.app = (Get-AppChoice); $Settings.appChosen = 'si'
    if ($Settings.app -ne 'privada') { $Settings.gymApp = $Settings.app }
    Save-Settings
    if ($Settings.app -eq 'privada' -and -not $Settings.privNombre) { $lblStatus.Text = 'Tocá "Entrar a GitHub" una vez: así encuentro tu app privada.' }
})
function Get-AppChoice { switch ($cmbApp.SelectedIndex) { 1 { 'nativo' } 2 { 'privada' } default { 'web' } } }
function Get-AppName { Get-AppTitle (Get-AppChoice) }
$btnGh = New-Ctl System.Windows.Forms.Button 552 20 216 28 $g3
function Update-GhButton {
    $btnGh.Text = $(if ($Settings.privNombre) { 'Salir de GitHub' } else { 'Entrar a GitHub (app privada)' })
    $script:Loading = $true; $i = $cmbApp.SelectedIndex; $cmbApp.Items[2] = (Get-PrivItem); $cmbApp.SelectedIndex = $i; $script:Loading = $false
}
Update-GhButton
$btnInstall = New-Ctl System.Windows.Forms.Button 12 58 300 36 $g3
$btnInstall.Text = 'Instalar en el iPhone elegido'
$btnIpa = New-Ctl System.Windows.Forms.Button 322 58 220 36 $g3
$btnIpa.Text = 'Crear .ipa para SideStore'
$progress = New-Ctl System.Windows.Forms.ProgressBar 12 104 756 18 $g3
$progress.Style = 'Continuous'; $progress.Value = 0

# 5. Automático
$g4 = New-Ctl System.Windows.Forms.GroupBox 12 739 780 96 $main
$g4.Text = '5. Automático (con la PC prendida)'
$chkAuto = New-Ctl System.Windows.Forms.CheckBox 12 22 760 22 $g4
$chkAuto.Text = 'Renovar y actualizar solo las apps instaladas, al iniciar Windows (cada 5 días, o cuando haya versión nueva en GitHub)'
$lblAuto = New-Ctl System.Windows.Forms.Label 30 46 740 46 $g4

$lblStatus = New-Object System.Windows.Forms.Label
$lblStatus.AutoEllipsis = $true
$lblStatus.Text = 'Revisando...'
$log = New-Object System.Windows.Forms.TextBox
$log.Multiline = $true; $log.ScrollBars = 'Vertical'; $log.ReadOnly = $true; $log.Dock = 'Fill'
# El estado y, al lado, Cancelar: siempre a la vista, prendido solo cuando hay algo en curso.
$stRow = New-Object System.Windows.Forms.Panel
$stRow.Dock = 'Top'; $stRow.Height = 30
$btnCancel = New-Object System.Windows.Forms.Button
$btnCancel.Text = 'Cancelar'; $btnCancel.Dock = 'Right'; $btnCancel.Width = 110; $btnCancel.Enabled = $false
$lblStatus.Dock = 'Fill'; $lblStatus.TextAlign = 'MiddleLeft'
$stRow.Controls.Add($lblStatus); $stRow.Controls.Add($btnCancel)
$bottom.Controls.Add($log)
$bottom.Controls.Add($stRow)
$btnCancel.Add_Click({ $btnCancel.Enabled = $false; $lblStatus.Text = 'Cancelando...'; $stRow.Refresh(); if (-not (Stop-CurrentJob)) { $btnCancel.Enabled = $true } })
$script:AppLogBox = $log
$log.Font = New-Object System.Drawing.Font('Consolas', 8.5)

function Add-Log([string]$s) {
    $s = $s -replace "`n", "`r`n"
    $log.AppendText($s)
    $last = ($s -split "`r`n" | Where-Object { $_.Trim() } | Select-Object -Last 1)
    if ($last) { $lblStatus.Text = $last.Trim() }
}
function Say([string]$s) { Add-Log ($s + "`n") }

$AllButtons = @($btnPrep, $btnCheck, $cmbModo, $btnLogin, $btnPwForget, $btnDevs, $btnNuevo, $btnWifi, $btnInstall, $btnIpa, $cmbApp, $btnGh, $chkAuto)
function Set-Busy([bool]$busy, [string]$what) {
    foreach ($b in $AllButtons) { $b.Enabled = -not $busy }
    $btnCancel.Enabled = $busy
    if ($busy) { $progress.Style = 'Marquee'; $progress.MarqueeAnimationSpeed = 30; $lblStatus.Text = $what }
    else { $progress.Style = 'Continuous'; $progress.Value = 0; $btnIpa.Enabled = -not (Test-Lista); $btnPwForget.Enabled = (Test-ApplePassword) }
}

# --- Acciones ----------------------------------------------------------------
$script:Distro = $null
$script:State = @{}

function Read-Checks([string]$text) {
    $st = @{}
    foreach ($l in ($text -split "`n")) {
        $f = $l.Trim() -split '\|'
        if ($f.Count -ge 3 -and $f[0] -eq 'CHECK') { $st[$f[1]] = @{ ok = ($f[2] -eq 'ok'); detail = ($f[3..($f.Count - 1)] -join '|') } }
    }
    return $st
}
function Set-AuthLabel([bool]$ok) {
    if ($ok) { $lblAuth.Text = [string][char]0x2713 + ' Sesión de Apple iniciada en esta PC.'; $lblAuth.ForeColor = [System.Drawing.Color]::DarkGreen }
    else { $lblAuth.Text = 'Sin sesión de Apple: escribí correo y contraseña y tocá Iniciar sesión.'; $lblAuth.ForeColor = [System.Drawing.Color]::Firebrick }
}

function Run-Check {
    $apple = Test-AppleService
    if (Test-Lista) {
        $wslOk = Test-WslReady
        Set-CheckRow 'winwsl' $wslOk $(if ($wslOk) { '' } else { 'tocá Preparar todo' })
    }
    $script:Distro = Get-UbuntuDistro
    if (-not $script:Distro) {
        Set-CheckRow 'wsl' $false 'tocá Preparar todo'
        foreach ($k in @('swift', 'xtool', 'sdk', 'usb', 'repo', 'relay', 'app')) { Set-CheckRow $k $false '' }
        Set-CheckRow 'apple' $apple $(if ($apple) { '' } elseif (Test-AppleSupport) { 'abrí iTunes y conectá el iPhone' } else { 'falta iTunes: tocá Preparar todo' })
        Set-AuthLabel $false
        $lblStatus.Text = 'Faltan piezas. Tocá "Preparar todo".'
        return
    }
    Set-CheckRow 'wsl' $true $script:Distro
    try { Copy-BashScript } catch { Show-Error $_.Exception.Message; return }
    # El puente se pierde al reiniciar la PC: se rearma solo, sin tocar Preparar todo.
    if ($apple) { $lblStatus.Text = 'Revisando el puente USB...'; $form.Refresh(); $r = Invoke-RelaySetup; if (-not $r.ok) { Say $r.msg } }
    Start-BgJob @((Act 'check')) {
        param($code, $text)
        $st = Read-Checks $text
        $script:State = $st
        if (Test-Lista) { $keys = @('xtool') } else { $keys = @('swift', 'xtool', 'sdk', 'usb', 'repo') }
        foreach ($k in $keys) { if ($st[$k]) { Set-CheckRow $k $st[$k].ok $st[$k].detail } else { Set-CheckRow $k $false '' } }
        $apple = Test-AppleService
        if ($apple) { Set-CheckRow 'apple' $true 'servicio en 127.0.0.1:27015' }
        elseif (Test-AppleSupport) { Set-CheckRow 'apple' $false 'abrí iTunes y conectá el iPhone' }
        else { Set-CheckRow 'apple' $false 'falta iTunes: tocá Preparar todo' }
        if ($st['relay']) { Set-CheckRow 'relay' $st['relay'].ok $(if ($st['relay'].ok) { $st['relay'].detail } else { '' }) }
        if ($st['user']) {
            $Settings.ubuntuUser = $st['user'].detail; Save-Settings
            $lblUser.Text = 'Usuario de Ubuntu: ' + $st['user'].detail
        }
        if ($st['auth']) { Set-AuthLabel $st['auth'].ok }
        $need = @('xtool'); if (-not (Test-Lista)) { $need = @('swift', 'xtool', 'sdk', 'usb', 'repo') }
        $missing = @($need | Where-Object { -not $st[$_] -or -not $st[$_].ok })
        if ($missing.Count -eq 0 -and $apple -and $st['relay'] -and $st['relay'].ok) {
            if ($st['auth'] -and -not $st['auth'].ok) { $lblStatus.Text = 'Falta iniciar sesión con tu Apple ID (paso 2).' }
            else { $lblStatus.Text = 'Todo listo. Conectá el iPhone, tocá Buscar iPhones e Instalar.' }
        }
        elseif ($missing.Count -eq 0) { $lblStatus.Text = 'Falta el puente USB. Abrí iTunes, conectá el iPhone y tocá Preparar todo.' }
        else { $lblStatus.Text = 'Faltan piezas. Tocá "Preparar todo".' }
        if (Test-Lista) { Check-Latest }
    } $false 'Revisando qué falta...'
}

# Qué versión lista hay en GitHub (no bloquea si no hay internet).
function Check-Latest {
    if ($script:Job) { return }
    Start-BgJob @('llatest') {
        param($code, $text)
        $m = [regex]::Match($text, 'LATEST\|([0-9a-f]{40})\|(\S*)')
        if ($m.Success) {
            $when = $m.Groups[2].Value
            try { $when = [datetime]::Parse($when, $null, 'RoundtripKind').ToLocalTime().ToString('dd/MM HH:mm') } catch {}
            Set-CheckRow 'app' $true ("versión " + $m.Groups[1].Value.Substring(0, 7) + ", armada el $when")
        } else { Set-CheckRow 'app' $false 'no pude ver GitHub (¿internet?)' }
    } $false ''
}

function Ensure-Relay {
    if (-not (Test-AppleService)) {
        Say 'No encuentro el servicio de Apple (puerto 27015).'
        if (Test-AppleSupport) {
            Say 'iTunes / Apple Devices está instalado: abrilo y conectá el iPhone (desbloqueado). Después tocá Preparar todo otra vez.'
            if (-not $TestMode) { [void](Start-AppleSyncApp) }
        } else {
            Say 'Falta iTunes. Tocá Preparar todo: lo bajo de apple.com y lo instalo.'
        }
        return $false
    }
    $r = Invoke-RelaySetup
    Say $r.msg
    return $r.ok
}

# Antes de buscar o instalar: esperar al servicio de Apple si recién se abrió iTunes /
# Apple Devices, y que el puente ande. Si no se puede, lo dice el paso que sigue.
function Ready-Relay([bool]$opened) {
    if ($opened) { for ($i = 0; $i -lt 20 -and -not (Test-AppleService); $i++) { Start-Sleep -Milliseconds 500 } }
    if (Test-AppleService) { $r = Invoke-RelaySetup; if (-not $r.ok) { Say $r.msg } }
}

# Preparar todo en modo "lista": un paso por vez; al terminar cada uno sigue solo.
$script:PrepDone = @{}
function Invoke-PrepLista {
    if (-not (Test-WslReady)) {
        if ($script:PrepDone.winwsl) { Show-Message "WSL quedó instalado, pero Windows tiene que reiniciar para usarlo.`n`nReiniciá la PC y abrí GymTrack otra vez (menú Inicio): sigue solo desde acá." 'GymTrack: reiniciar Windows'; return }
        $script:PrepDone.winwsl = $true
        Say 'Instalando WSL de Windows (se abre una ventana; puede tardar)...'
        try { $script:Visible = Start-Process -FilePath $script:WslExe -ArgumentList '--install --no-distribution' -PassThru; $script:AfterVisible = { Invoke-PrepLista }; Set-Busy $true 'Instalando WSL de Windows...' } catch { Show-Error $_.Exception.Message }
        return
    }
    $script:Distro = Get-UbuntuDistro
    if (-not $script:Distro) {
        if ($script:PrepDone.ubuntu) { Show-Error 'No pude armar Ubuntu. El detalle está en el log de abajo.'; return }
        $script:PrepDone.ubuntu = $true
        Start-BgSetup 'ubuntu' { param($code, $text); if ($code -eq 0) { Invoke-PrepLista } else { Show-Error ('No pude armar Ubuntu.' + "`n" + (Get-ErrorLine $text)) } } 'Bajando y armando Ubuntu (una sola vez)...'
        return
    }
    if (-not (Test-AppleSupport)) {
        if ($script:PrepDone.itunes) { Show-Error 'No pude instalar iTunes. El detalle está en el log de abajo.'; return }
        $script:PrepDone.itunes = $true
        Start-BgSetup 'itunes' { param($code, $text); if ($code -eq 0) { Invoke-PrepLista } else { Show-Error ('No pude instalar iTunes.' + "`n" + (Get-ErrorLine $text)) } } 'Bajando iTunes de apple.com e instalándolo...'
        return
    }
    try { Copy-BashScript } catch { Show-Error $_.Exception.Message; return }
    if (-not $script:PrepDone.xtool) {
        $script:PrepDone.xtool = $true
        Start-BgJob @('lsetup') { param($code, $text); if ($code -eq 0) { Invoke-PrepLista } else { Show-Error ('No pude preparar xtool.' + "`n" + (Get-ErrorLine $text)) } } $true 'Bajando xtool...'
        return
    }
    Ensure-Relay | Out-Null
    $script:PrepDone = @{}
    Run-Check
}

function Get-AutoLine([string]$app) {
    $st = Load-State $app
    $age = Get-AgeDays $st
    if ($age -ge 999) { return '' }
    $left = [math]::Max(0, [math]::Floor(7 - $age))
    $when = [datetime]::Parse($st.lastInstall, $null, 'RoundtripKind').ToLocalTime().ToString('dd/MM HH:mm')
    $t = "$(Get-AppTitle $app): instalada $when ($([math]::Floor($age)) días), vence en unos $left días."
    if ($st.conn -eq 'network') { $t += ' Por Wi-Fi.' }
    return $t
}
function Update-AutoLabels {
    $t = (@((Get-AutoLine $Settings.gymApp), (Get-AutoLine 'privada')) | Where-Object { $_ }) -join "`r`n"
    if (-not $t) { $t = 'Todavía no hay una instalación registrada por este instalador.' }
    if (Test-AutoTask) { $t += '  Automático: prendido.' }
    $lblAuto.Text = $t
    $script:Loading = $true
    $chkAuto.Checked = (Test-AutoTask)
    # Marcada si hay una guardada; si no, queda como la dejaste (se guarda al iniciar sesión).
    if (Test-ApplePassword) { $chkPw.Checked = $true }
    $btnPwForget.Enabled = (Test-ApplePassword)
    # Con la contraseña guardada no hace falta escribirla (para cambiarla: Olvidar la contraseña).
    $txtApplePw.Enabled = -not (Test-ApplePassword)
    if (Test-ApplePassword) { $txtApplePw.Text = '' }
    $script:Loading = $false
}

$cmbModo.Add_SelectedIndexChanged({
    if ($script:Loading) { return }
    $Settings.modo = $(if ($cmbModo.SelectedIndex -eq 1) { 'compilar' } else { 'lista' }); Save-Settings
    Update-ModeControls
    Set-Busy $false ''
    Run-Check
})

function Enable-AutoWithMessage {
    Enable-AutoTask
    Say 'Automático prendido: arranca al iniciar sesión en Windows, sin ventana (ícono junto al reloj). Revisa cada hora: renueva a los 5 días y, una vez por día, instala la versión nueva si GitHub tiene cambios.'
}
$chkAuto.Add_CheckedChanged({
    if ($script:Loading) { return }
    try {
        if ($chkAuto.Checked) {
            if (-not $script:Distro) { throw 'Primero tocá Preparar todo.' }
            Enable-AutoWithMessage
        } else {
            Disable-AutoTask
            Say 'Automático apagado y quitado (la tarea de Windows se borró).'
        }
    } catch { Show-Error $_.Exception.Message }
    Update-AutoLabels
})
$chkPw.Add_CheckedChanged({
    if ($script:Loading) { return }
    if (-not $chkPw.Checked -and (Test-ApplePassword)) {
        $ans = 'Yes'; if (-not $TestMode) { $ans = [System.Windows.Forms.MessageBox]::Show('¿Olvidar la contraseña guardada?', 'GymTrack', 'YesNo', 'Question') }
        if ($ans -eq 'Yes') { Forget-ApplePassword; Say 'Contraseña olvidada (archivo borrado).' }
        else { $script:Loading = $true; $chkPw.Checked = $true; $script:Loading = $false }
        Update-AutoLabels
    }
})
$btnPwForget.Add_Click({
    Forget-ApplePassword; $txtApplePw.Text = ''
    $script:Loading = $true; $chkPw.Checked = $false; $script:Loading = $false
    Say 'Contraseña olvidada (archivo borrado).'; Update-AutoLabels
})
$txtMail.Add_Leave({ $Settings.appleIdEmail = $txtMail.Text.Trim(); Save-Settings })

# Iniciar sesión en Apple desde la ventana: la contraseña va directo a xtool por la
# entrada estándar (no queda en ningún archivo ni en el log); el código de 2 pasos
# te lo pregunto en un cuadro y tampoco se guarda.
$btnLogin.Add_Click({
    $Settings.appleIdEmail = $txtMail.Text.Trim(); Save-Settings
    if (-not $script:Distro) { Show-Error 'Primero tocá Preparar todo.'; return }
    if (-not $Settings.appleIdEmail) { Show-Error 'Escribí el correo del Apple ID.'; return }
    $pw = $txtApplePw.Text
    if (-not $pw -and (Test-ApplePassword)) { $pw = Get-ApplePasswordPlain }
    if (-not $pw) { Show-Error 'Escribí la contraseña del Apple ID.'; return }
    try { Copy-BashScript } catch { Show-Error $_.Exception.Message; return }
    $script:LoginRemember = ($chkPw.Checked -and $txtApplePw.Text)
    if ($script:LoginRemember) { try { Save-ApplePassword $txtApplePw.Text } catch { Show-Error $_.Exception.Message } }
    $txtApplePw.Text = ''
    Start-BgJob @('login', $Settings.appleIdEmail) {
        param($code, $text)
        if ($text -match 'LOGIN\|ok') {
            Set-AuthLabel $true
            $lblStatus.Text = 'Sesión de Apple iniciada. Elegí el iPhone y tocá Instalar.'
            if ($script:LoginRemember) { Say 'Contraseña guardada, cifrada para tu usuario de Windows.' }
        } else {
            Set-AuthLabel $false
            if ($script:LoginRemember) { Forget-ApplePassword }
            $e = Get-ErrorLine $text
            $m = 'No se pudo iniciar sesión en Apple.'
            if ($e) { $m += "`n" + (Format-ErrLine $e) }
            $m += "`nRevisá el correo y la contraseña. Si Apple pidió el código, escribilo cuando aparece el cuadro."
            Show-Error $m
        }
        Update-AutoLabels
    } $true 'Iniciando sesión en Apple...' $true $pw
    $pw = $null
})

$btnNuevo.Add_Click({
    $m = "Un iPhone que nunca tuvo GymTrack con esta PC:`n`n" +
        "1. Conectalo por cable, desbloquealo y tocá Confiar (pide el código del iPhone). Si iTunes pregunta, aceptá también ahí.`n" +
        "2. Tocá Buscar iPhones, elegilo y tocá Instalar.`n" +
        "3. Modo de desarrollador (iOS 16 o más): en el iPhone, Ajustes > Privacidad y seguridad > Modo de desarrollador > activar. El iPhone reinicia y pregunta otra vez: Activar. (La opción aparece después del primer intento de instalar.) Después tocá Instalar otra vez.`n" +
        "4. La primera vez que abrís la app: Ajustes > General > VPN y gestión de dispositivos > tu Apple ID > Confiar.`n`n" +
        "El Apple ID de esta ventana no tiene que ser el iCloud del iPhone. Si otra PC ya instala GymTrack con un Apple ID, acá usá otro (por ejemplo el del dueño de este iPhone): Apple deja un solo certificado gratis por Apple ID y las dos PCs se lo pisarían.`n`n" +
        "Con un Apple ID gratis: hasta 3 apps así por iPhone, y se renueva cada 7 días (lo hace el automático)."
    Show-Message $m 'GymTrack: iPhone nuevo'
})

$btnWifi.Add_Click({
    $m = "Para instalar y renovar por Wi-Fi (sin cable):`n`n" +
        "1. La primera vez, conectá el iPhone por cable con iTunes (o Apple Devices) abierto y tocá Confiar en el iPhone.`n" +
        "2. En iTunes: elegí el iPhone > Resumen > ""Sincronizar con este iPhone por Wi-Fi"" > Aplicar. (En Apple Devices: General > ""Mostrar este iPhone cuando esté en Wi-Fi"".)`n" +
        "3. Instalá una vez por cable con este instalador.`n" +
        "4. Después: iPhone y PC en el mismo Wi-Fi, con el iPhone desbloqueado o cargando. Tocá Buscar iPhones: aparece con Conexión = Wi-Fi. (iTunes se abre solo, minimizado.)`n`n" +
        "Si no aparece o falla por Wi-Fi, usá el cable: funciona igual."
    Show-Message $m 'GymTrack: Wi-Fi'
})

$btnXip.Add_Click({
    $d = New-Object System.Windows.Forms.OpenFileDialog
    $d.Filter = 'Xcode (*.xip)|*.xip|Todos (*.*)|*.*'
    $d.InitialDirectory = Join-Path $env:USERPROFILE 'Downloads'
    if ($d.ShowDialog() -eq 'OK') { $txtXip.Text = $d.FileName; $Settings.xip = $d.FileName; Save-Settings }
})

$btnPrep.Add_Click({
    $Settings.xip = $txtXip.Text.Trim(); $Settings.appleIdEmail = $txtMail.Text.Trim(); Save-Settings
    if (Test-Lista) { $script:PrepDone = @{}; Invoke-PrepLista; return }
    if (-not $script:Distro) {
        Say 'Instalando Ubuntu (WSL) en una ventana aparte...'
        Say 'Cuando termine: reiniciá la PC si lo pide, abrí "Ubuntu" una vez para crear tu usuario y contraseña, y volvé a abrir este instalador.'
        try { $script:Visible = Start-Process -FilePath $script:WslExe -ArgumentList '--install -d Ubuntu' -PassThru; Set-Busy $true 'Instalando Ubuntu...' } catch { Show-Error $_.Exception.Message }
        return
    }
    if ($txtMail.Text.Trim()) { [System.Windows.Forms.Clipboard]::SetText($txtMail.Text.Trim()) }
    Ensure-Relay | Out-Null
    try { Copy-BashScript } catch { Show-Error $_.Exception.Message; return }
    Say 'Abrí una ventana de Ubuntu. Seguí ahí: la contraseña de Ubuntu y el Apple ID los escribís vos (el correo ya está copiado para pegar).'
    $a = @('setup'); if ($txtXip.Text.Trim()) { $a += $txtXip.Text.Trim() }
    $script:Visible = Start-VisibleWsl $a
    Set-Busy $true 'Preparando en la ventana de Ubuntu...'
})

$btnCheck.Add_Click({ Run-Check })

# Entrar a GitHub (solo para la app privada): GitHub da un código, lo copio y abro su página;
# ahí lo aprobás vos. La sesión queda en el Ubuntu de esta PC y se quita con Salir de GitHub.
function Show-GhCode([string]$code) {
    try { [System.Windows.Forms.Clipboard]::SetText($code) } catch {}
    $msg = "Esto es solo para tu app privada. Para GymTrack no hace falta: tocá Cancelar.`n`nGitHub te va a pedir este código (ya está copiado):`n`n        $code`n`nAl tocar Aceptar se abre github.com/login/device en el navegador. Entrá con tu cuenta, pegá el código y tocá Authorize. Después volvé acá: sigue solo."
    $j = $script:Job
    if ($TestMode) { Write-AppLog "MENSAJE: $msg" }
    elseif ([System.Windows.Forms.MessageBox]::Show($msg, 'GitHub: tu app privada', 'OKCancel', 'Information') -ne 'OK') {
        if ($script:Job -and $script:Job -eq $j) { [void](Stop-CurrentJob) }
        return
    }
    if (-not $TestMode) { try { Start-Process 'https://github.com/login/device' } catch {} }
}
$btnGh.Add_Click({
    if (-not $script:Distro) { Show-Error 'Primero tocá Preparar todo.'; return }
    try { Copy-BashScript } catch { Show-Error $_.Exception.Message; return }
    if ($Settings.privNombre) {
        $ans = 'Yes'; if (-not $TestMode) { $ans = [System.Windows.Forms.MessageBox]::Show("¿Cerrar la sesión de GitHub en esta PC?`n`n$($Settings.privNombre) deja de renovarse sola acá.", 'GitHub', 'YesNo', 'Question') }
        if ($ans -ne 'Yes') { return }
        Start-BgJob @('plogout') { param($code, $text); $Settings.privNombre = ''; if ($Settings.app -eq 'privada') { $cmbApp.SelectedIndex = $(if ($Settings.gymApp -eq 'web') { 0 } else { 1 }) }; Save-Settings; Remove-Item $StateFilePriv -ErrorAction SilentlyContinue; Update-GhButton; Update-AutoLabels } $true 'Cerrando la sesión de GitHub...'
        return
    }
    $script:GhCode = ''
    Start-BgJob @('plogin') {
        param($code, $text)
        $m = [regex]::Match($text, '(?m)^PRIVADA\|(.+)$')
        if ($m.Success) {
            $Settings.privNombre = $m.Groups[1].Value.Trim(); Save-Settings
            Update-GhButton; $cmbApp.SelectedIndex = 2
            $lblStatus.Text = "Encontré $($Settings.privNombre). Elegí el iPhone y tocá Instalar."
        } else { Show-Error ("No pude entrar a GitHub o no encontré tu app privada.`n" + (Get-ErrorLine $text)) }
    } $true 'Entrando a GitHub...' $true
})

$btnDevs.Add_Click({
    $opened = $false
    if (-not $script:Distro) { Show-Error 'Primero tocá Preparar todo.'; return }
    $devs.Items.Clear()
    if (-not (Get-AppleSyncProcess) -and -not $TestMode) {
        $opened = Start-AppleSyncApp
        if ($opened) { Say 'Abrí iTunes / Apple Devices minimizado: el iPhone por Wi-Fi solo aparece con eso abierto.' }
    }
    try { Copy-BashScript } catch { Show-Error $_.Exception.Message; return }
    Ready-Relay $opened
    # Por Wi-Fi tarda en aparecer: busca hasta 4 veces antes de decir que no está.
    $script:DevTries = 3
    Search-Devices 0
})
function Search-Devices([int]$wait) {
    Start-BgJob @((Act 'devices'), "$wait") {
        param($code, $text)
        $found = 0
        foreach ($l in ($text -split "`n")) {
            $f = $l.Trim() -split '\|'
            if ($f.Count -ge 5 -and $f[0] -eq 'DEVICE') {
                $conn = 'USB'; if ($f.Count -ge 6 -and $f[5]) { $conn = $f[5] }
                $it = New-Object System.Windows.Forms.ListViewItem($f[2])
                [void]$it.SubItems.Add($(if ($conn -eq 'WiFi') { 'Wi-Fi' } else { 'Cable' }))
                [void]$it.SubItems.Add($f[3]); [void]$it.SubItems.Add($f[4]); [void]$it.SubItems.Add($f[1])
                $it.Tag = $f[1] + '|' + $conn
                [void]$devs.Items.Add($it); $found++
            } elseif ($l -match '^ERROR') { Say $l.Trim() }
        }
        if ($found -gt 0) { $devs.Items[0].Selected = $true; $lblStatus.Text = "Encontré $found iPhone(s). Elegí uno y tocá Instalar." }
        elseif ($code -eq 0 -and $script:DevTries -gt 0) { $script:DevTries--; Search-Devices 4 }
        elseif ($code -eq 0) { $lblStatus.Text = 'No veo ningún iPhone. Usá el cable: conectalo, desbloquealo, tocá Confiar y buscá otra vez. (Para Wi-Fi: botón "Wi-Fi: primera vez".)' }
    } $false 'Buscando iPhones...'
}

$btnInstall.Add_Click({
    if (-not $script:Distro) { Show-Error 'Primero tocá Preparar todo.'; return }
    $udid = ''; $conn = ''
    if ($devs.SelectedItems.Count -gt 0) { $t = ([string]$devs.SelectedItems[0].Tag) -split '\|'; $udid = $t[0]; $conn = ConnArg $t[1] }
    elseif ($devs.Items.Count -gt 1) { Show-Error 'Elegí un iPhone de la lista.'; return }
    if ((Get-AppChoice) -eq 'privada' -and -not $Settings.privNombre) { Show-Error 'Primero tocá Entrar a GitHub (una sola vez): así encuentro tu app privada.'; return }
    $script:InstMutex = Enter-InstallLock
    if (-not $script:InstMutex) { Show-Error 'El modo automático está instalando ahora. Esperá unos minutos.'; return }
    try { Copy-BashScript } catch { Exit-InstallLock $script:InstMutex; $script:InstMutex = $null; Show-Error $_.Exception.Message; return }
    $log.Clear()
    $opened = $false
    if ($conn -eq 'network' -and -not (Get-AppleSyncProcess) -and -not $TestMode) {
        $opened = Start-AppleSyncApp
        if ($opened) { Say 'Abrí iTunes / Apple Devices minimizado (hace falta para instalar por Wi-Fi).'; Start-Sleep -Seconds 5 }
    }
    Ready-Relay $opened
    $script:AppName = Get-AppName
    $script:Inst = @{ udid = $udid; conn = $conn; app = (Get-AppChoice) }
    $title = 'Compilando e instalando (la primera vez tarda varios minutos)...'
    if (Test-Lista) { $title = 'Bajando la app lista de GitHub, firmando con tu Apple ID e instalando...' }
    Start-BgJob @((Act 'install'), $udid, (Get-AppChoice), $conn) {
        param($code, $text)
        Exit-InstallLock $script:InstMutex; $script:InstMutex = $null
        Save-LastInstallLog $text
        if (Test-Installed $code $text) {
            Record-Install $text $script:Inst.app $script:Inst.udid $script:Inst.conn
            Update-AutoLabels
            $extra = ''
            if ($text -match 'INSTALADO_CON_AVISO') { $extra = "`n`nxtool terminó con un aviso después de instalar; la app quedó instalada. El detalle está en $LastInstallLog" }
            $lblStatus.Text = "Listo: $($script:AppName) quedó instalado."
            $progress.Value = 100
            Show-Message ("$($script:AppName) quedó instalado.`n`nSi no abre: Ajustes > General > VPN y gestión de dispositivos > tu Apple ID > Confiar. Si pide Modo de desarrollador: Ajustes > Privacidad y seguridad." + $extra)
            # Justo después de la primera instalación: ofrecer el automático.
            if (-not (Test-AutoTask) -and -not $TestMode) {
                $q = "¿Prender la renovación automática?`n`nCon la PC prendida, renueva tus apps cada 5 días (la firma gratis dura 7) e instala las versiones nuevas. Por Wi-Fi necesita el iPhone en la misma red; si no, por cable."
                if ([System.Windows.Forms.MessageBox]::Show($q, 'GymTrack', 'YesNo', 'Question') -eq 'Yes') {
                    try { Enable-AutoWithMessage } catch { Show-Error $_.Exception.Message }
                    Update-AutoLabels
                }
            }
            return
        }
        $f = Get-InstallFailureMessage $text $script:Inst.conn
        $hint = $f.msg
        if ($f.auth -and (Test-ApplePassword)) {
            Say 'Probando entrar de nuevo con la contraseña guardada (un intento)...'
            $rl = Invoke-Relogin
            if ($rl.ok) { $hint += "`nVolví a entrar a tu cuenta de Apple. Tocá Instalar otra vez." }
            else { $hint += "`nNo pude entrar solo (puede que Apple pida el código de 2 pasos): tocá Iniciar sesión (paso 2)." }
        }
        $hint += "`n`nEl detalle completo quedó en $LastInstallLog (lo podés mandar)."
        $lblStatus.Text = ($hint -split "`n")[0]
        Say $hint
        Show-Error $hint
    } $true $title (Test-Lista)
})

$btnIpa.Add_Click({
    if (-not $script:Distro) { Show-Error 'Primero tocá Preparar todo.'; return }
    try { Copy-BashScript } catch { Show-Error $_.Exception.Message; return }
    $log.Clear()
    $desk = [Environment]::GetFolderPath('Desktop')
    $script:IpaName = $(switch (Get-AppChoice) { 'nativo' { 'GymTrackNative.ipa' } 'privada' { "El .ipa de $(Get-AppName)" } default { 'GymTrack.ipa' } })
    Start-BgJob @('ipa', $desk, (Get-AppChoice)) {
        param($code, $text)
        if ($code -eq 0) { $lblStatus.Text = "Listo: $($script:IpaName) está en el Escritorio. Pasalo al iPhone y abrilo con SideStore." }
        else { $lblStatus.Text = 'No se pudo crear el .ipa. El detalle está abajo.' }
    } $true 'Creando el .ipa...'
})

$form.Add_Shown({
    # Abierta desde la tarea, Windows la puede dejar atrás de las otras ventanas.
    $form.TopMost = $true; $form.Activate(); $form.TopMost = $false
    if ($Actualizado) { Say "El instalador se actualizó solo (versión $Actualizado). Tu configuración y la contraseña guardada siguen igual." }
    elseif (-not $TestMode) {
        $lblStatus.Text = 'Buscando versión nueva del instalador...'; $form.Refresh()
        $u = Update-Installer $Here
        if ($u.updated) {
            # Abrir la versión nueva (ya con permisos de administrador) y cerrar esta.
            Start-Process powershell.exe -ArgumentList ('-NoProfile -ExecutionPolicy Bypass -STA -WindowStyle Hidden -File "' + $PSCommandPath + '" -Actualizado ' + $u.ref.Substring(0, 7))
            $form.Close()
            return
        }
        if (-not $u.ok) { Say $u.msg }
    }
    $timer.Start(); $visTimer.Start()
    try { if (Test-AutoTask) { Copy-AppFiles; Update-AutoTask } } catch {}
    Register-OpenTask
    Recover-InstallFromLog
    Update-ModeControls
    Update-AutoLabels
    Set-Busy $false ''
    Run-Check
})
$form.Add_FormClosing({ param($s0, $ev) if ($script:Job -and -not (Stop-CurrentJob)) { $ev.Cancel = $true } })

if ($TestMode) { . (Join-Path $Here 'prueba-ventana.ps1') }

try { [void]$form.ShowDialog() } catch { Report-Error $_ 'ventana' }
