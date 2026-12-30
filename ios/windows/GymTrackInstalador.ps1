# GymTrack para iPhone: instalador con ventana para Windows.
# Abrilo con "GymTrack-Instalar.bat" (doble clic). Pide permiso de administrador
# solo para armar el puente USB (netsh portproxy + regla de firewall).
#
# La contraseña de Ubuntu (sudo) nunca se guarda: se escribe en la ventana de Ubuntu.
# La del Apple ID aparte se guarda SOLO si marcás "Recordar la contraseña": queda
# cifrada con DPAPI para tu usuario de Windows en
# %LOCALAPPDATA%\GymTrackInstalador\apple-id.dat (nunca en ajustes.json, el log ni el repo).
# ajustes.json guarda: ruta del Xcode .xip, correo del Apple ID, usuario de Ubuntu y la app.
# estado.json guarda: fecha y versión (commit) de la última instalación y el iPhone usado.
#
# Con -Fondo corre sin ventana (lo arranca la tarea "GymTrack renovar iPhone" al
# iniciar sesión en Windows): renueva cada 5 días y actualiza cuando hay versión nueva.
param([switch]$Fondo, [switch]$SoloActualizar, [string]$Actualizado = '')

$ErrorActionPreference = 'Continue'

# --- Administrador -----------------------------------------------------------
$principal = New-Object Security.Principal.WindowsPrincipal([Security.Principal.WindowsIdentity]::GetCurrent())
$IsAdmin = $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
if (-not $IsAdmin -and -not $Fondo -and -not $SoloActualizar) {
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
$OutputEncoding = New-Object System.Text.UTF8Encoding($false)
$Here = Split-Path -Parent $PSCommandPath
$BashSrc = Join-Path $Here 'gymtrack.sh'
$WslScript = '.gymtrack-instalador/gymtrack.sh'   # dentro de la carpeta personal de Ubuntu
$SettingsDir = Join-Path $env:LOCALAPPDATA 'GymTrackInstalador'
$SettingsFile = Join-Path $SettingsDir 'ajustes.json'
$RuleName = 'GymTrack iPhone (WSL, puerto 27015)'
$StateFile = Join-Path $SettingsDir 'estado.json'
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
$Settings = @{ xip = ''; appleIdEmail = ''; ubuntuUser = ''; app = 'nativo'; appChosen = '' }
if (Test-Path $SettingsFile) {
    try {
        $j = Get-Content -Raw -Path $SettingsFile | ConvertFrom-Json
        foreach ($k in @('xip', 'appleIdEmail', 'ubuntuUser', 'app', 'appChosen')) { if ($j.$k) { $Settings[$k] = [string]$j.$k } }
        # Hasta que la elijas a mano, arranca en la nativa (la que usás ahora).
        if ($Settings.appChosen -ne 'si') { $Settings.app = 'nativo' }
    } catch {}
}
function Save-Settings {
    if (-not (Test-Path $SettingsDir)) { New-Item -ItemType Directory -Path $SettingsDir | Out-Null }
    ($Settings | ConvertTo-Json) | Set-Content -Path $SettingsFile -Encoding UTF8
}

# --- Ubuntu (WSL) ------------------------------------------------------------
# La ruta de wsl.exe se busca una vez, igual que la busca PowerShell, para que
# todas las llamadas usen el mismo wsl.exe.
$script:WslExe = 'wsl.exe'
try { $c = Get-Command wsl.exe -CommandType Application -ErrorAction Stop | Select-Object -First 1; if ($c.Source) { $script:WslExe = $c.Source } } catch {}
function Get-UbuntuDistro {
    try {
        $names = & $script:WslExe -l -q 2>$null
    } catch { return $null }
    foreach ($n in $names) {
        $c = ($n -replace "`0", '').Trim()
        if ($c -match '^Ubuntu') { return $c }
    }
    return $null
}

function Quote-Arg([string]$a) {
    if ($a -eq '') { return '""' }
    if ($a -notmatch '[\s"]') { return $a }
    return '"' + ($a -replace '(\\*)"', '$1$1\"' -replace '(\\+)$', '$1$1') + '"'
}

function Copy-BashScript {
    # Copia gymtrack.sh a Ubuntu sin ningún \r de Windows. Antes se pasaba con "|",
    # y Windows PowerShell le agregaba un \r\n al final: bash terminaba con
    # "$'\r': command not found" y una instalación buena parecía fallida.
    $bytes = (New-Object System.Text.UTF8Encoding($false)).GetBytes((([IO.File]::ReadAllText($BashSrc)) -replace "`r", ''))
    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName = $script:WslExe
    $psi.Arguments = ((@('-d', $script:Distro, '--cd', '~', '--exec', 'sh', '-c', 'mkdir -p .gymtrack-instalador && cat > .gymtrack-instalador/gymtrack.sh') | ForEach-Object { Quote-Arg $_ }) -join ' ')
    $psi.UseShellExecute = $false; $psi.CreateNoWindow = $true
    $psi.RedirectStandardInput = $true; $psi.RedirectStandardOutput = $true; $psi.RedirectStandardError = $true
    $p = [System.Diagnostics.Process]::Start($psi)
    try { $p.StandardInput.BaseStream.Write($bytes, 0, $bytes.Length); $p.StandardInput.Close() } catch { }
    $null = $p.StandardError.ReadToEndAsync()
    $null = $p.StandardOutput.ReadToEnd()
    $p.WaitForExit()
    if ($p.ExitCode -ne 0) { throw 'No pude copiar gymtrack.sh a Ubuntu.' }
}

function Get-WslArgLine([string[]]$BashArgs) {
    $parts = @('-d', $script:Distro, '--cd', '~', '--exec', 'bash', $WslScript) + $BashArgs
    return (($parts | ForEach-Object { Quote-Arg $_ }) -join ' ')
}

# Ventana de Ubuntu visible: para lo que vos escribís (sudo, Apple ID).
function Start-VisibleWsl([string[]]$BashArgs) {
    return Start-Process -FilePath $script:WslExe -ArgumentList (Get-WslArgLine $BashArgs) -PassThru
}

# Tarea en segundo plano: la salida va a un archivo y la ventana la va leyendo.
$script:Job = $null
function Start-BgJob([string[]]$BashArgs, [scriptblock]$OnDone, [bool]$ShowLog = $true, [string]$Title = '') {
    if ($script:Job) { Show-Error 'Ya hay algo corriendo. Esperá que termine.'; return }
    $out = [IO.Path]::GetTempFileName()
    $inner = '"' + $script:WslExe + '" ' + (Get-WslArgLine $BashArgs) + ' > "' + $out + '" 2>&1 < nul'
    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName = 'cmd.exe'
    $psi.Arguments = '/d /s /c "' + $inner + '"'
    $psi.UseShellExecute = $false
    $psi.CreateNoWindow = $true
    $p = [System.Diagnostics.Process]::Start($psi)
    $script:Job = @{ Proc = $p; Out = $out; Pos = 0; OnDone = $OnDone; ShowLog = $ShowLog
        Decoder = [Text.Encoding]::UTF8.GetDecoder(); Text = New-Object System.Text.StringBuilder }
    if ($Title) { Set-Busy $true $Title }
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
            if ($j.ShowLog) { Add-Log $s }
        } finally { $fs.Dispose() }
    } catch {}
}

$timer = New-Object System.Windows.Forms.Timer
$timer.Interval = 300
$timer.Add_Tick({
    if (-not $script:Job) { return }
    Read-JobOutput
    if ($script:Job.Proc.HasExited) {
        Read-JobOutput
        $j = $script:Job
        $script:Job = $null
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
        Run-Check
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


# Arma o revisa el puente (sin ventana). Devuelve @{ ok; msg }.
function Invoke-RelaySetup {
    if (-not (Test-AppleService)) { return @{ ok = $false; msg = 'No encuentro el servicio de Apple (puerto 27015). Abrí Apple Devices o iTunes.' } }
    $mirrored = & $script:WslExe -d $script:Distro --exec bash -c 'timeout 2 bash -c ''exec 3<>/dev/tcp/127.0.0.1/27015'' 2>/dev/null && echo si'
    if ((As-Text $mirrored).Trim() -eq 'si') { return @{ ok = $true; msg = 'Ubuntu ya llega al servicio de Apple por 127.0.0.1 (red mirrored). No hace falta puente.' } }
    $out = & $script:WslExe -d $script:Distro --exec sh -c "ip route show default | awk '{print `$3; exit}'"
    $ip = (As-Text ($out | Select-Object -First 1)).Trim()
    if (-not $ip) { return @{ ok = $false; msg = 'No sé la IP de Windows que ve Ubuntu.' } }
    # Si el puente ya apunta a esa IP, no se toca nada.
    $already = (netsh interface portproxy show v4tov4) | Where-Object { ($_.Trim() -split '\s+')[0] -eq $ip -and ($_.Trim() -split '\s+')[1] -eq '27015' }
    if ($already -and (Get-NetFirewallRule -DisplayName $RuleName -ErrorAction SilentlyContinue)) { return @{ ok = $true; msg = "Puente USB listo: $($ip):27015." } }
    if (-not $IsAdmin) { return @{ ok = $false; msg = 'La IP de Ubuntu cambió y hace falta permiso de administrador para rearmar el puente.' } }
    try { Set-Relay $ip; return @{ ok = $true; msg = "Puente USB listo: $($ip):27015 -> 127.0.0.1:27015 (solo para Ubuntu)." } }
    catch { return @{ ok = $false; msg = ('No pude armar el puente: ' + $_.Exception.Message) } }
}

# --- Estado de la última instalación -----------------------------------------
function Load-State {
    $s = @{ lastInstall = ''; commit = ''; app = ''; udid = ''; conn = ''; lastCheck = ''; noticeKey = ''; lastSelfCheck = ''; lastAttempt = '' }
    if (Test-Path $StateFile) {
        try { $j = Get-Content -Raw -Path $StateFile | ConvertFrom-Json; foreach ($k in @($s.Keys)) { $v = $j.$k; if ($v -is [datetime]) { $s[$k] = $v.ToUniversalTime().ToString('o') } elseif ($v) { $s[$k] = [string]$v } } } catch {}
    }
    return $s
}
function Save-State($st) {
    if (-not (Test-Path $SettingsDir)) { New-Item -ItemType Directory -Path $SettingsDir | Out-Null }
    ($st | ConvertTo-Json) | Set-Content -Path $StateFile -Encoding UTF8
}
function Get-AgeDays($st) {
    if (-not $st.lastInstall) { return 999 }
    try { return ((Get-Date).ToUniversalTime() - [datetime]::Parse($st.lastInstall, $null, 'RoundtripKind').ToUniversalTime()).TotalDays } catch { return 999 }
}
function Record-Install([string]$text, [string]$app, [string]$udid, [string]$conn) {
    $st = Load-State
    $st.lastInstall = (Get-Date).ToUniversalTime().ToString('o')
    $st.app = $app; $st.udid = $udid; $st.conn = $conn; $st.noticeKey = ''
    $m = [regex]::Match($text, 'COMMIT\|([0-9a-f]{40})')
    if ($m.Success) { $st.commit = $m.Groups[1].Value }
    Save-State $st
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
        $st = Load-State
        $text = As-Text (Get-Content -Path $LastInstallLog -Raw)
        $m = [regex]::Match($text, '(?m)^COMMIT\|([0-9a-f]{40})')
        if (-not $m.Success) { return }
        $when = (Get-Item $LastInstallLog).LastWriteTimeUtc
        if ($st.lastInstall) {
            $prev = [datetime]::Parse($st.lastInstall, $null, 'RoundtripKind').ToUniversalTime()
            if ($prev -ge $when.AddMinutes(-1)) { return }
        }
        $u = [regex]::Match($text, 'Installing to device: .*\(udid: ([0-9A-Fa-f-]+)\)')
        $app = 'web'; if ($text -match 'GymTrack nativa') { $app = 'nativo' }
        $st.lastInstall = $when.ToString('o'); $st.commit = $m.Groups[1].Value; $st.app = $app
        if ($u.Success) { $st.udid = $u.Groups[1].Value }
        $st.noticeKey = ''
        Save-State $st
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
        if ($conn -eq 'network') { $msg = 'La app se compiló bien; falló el envío por Wi-Fi. Conectá el cable y tocá Instalar.' }
        else { $msg = 'La app se compiló bien, pero no llegó al iPhone. Revisá el cable, desbloqueá el iPhone y tocá Instalar.' }
        $msg += "`nLa app que ya está en el iPhone no se tocó."
        if ($errLine) { $msg += "`n$(Format-ErrLine $errLine)" }
        if ($conn -eq 'network' -and -not (Get-AppleSyncProcess)) { $msg += "`niTunes / Apple Devices estaba cerrado: con el iPhone por Wi-Fi tiene que estar abierto (puede estar minimizado)." }
        return @{ msg = $msg; auth = (Test-AuthProblem $text) }
    }
    $msg = 'La instalación falló.'
    if ($errLine) { $msg += "`n$(Format-ErrLine $errLine)" }
    $auth = $false
    if ($text -match 'Developer Mode') { $msg += "`nActivá el Modo de desarrollador en el iPhone (Ajustes > Privacidad y seguridad), reiniciá y tocá Instalar otra vez." }
    elseif (Test-AuthProblem $text) { $auth = $true; $msg += "`nParece que la sesión de Apple venció: tocá ""Iniciar sesión Apple de nuevo"" y después Instalar." }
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
    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName = $script:WslExe
    $psi.Arguments = Get-WslArgLine $BashArgs
    $psi.UseShellExecute = $false; $psi.CreateNoWindow = $true
    $psi.RedirectStandardInput = $true; $psi.RedirectStandardOutput = $true; $psi.RedirectStandardError = $true
    $psi.StandardOutputEncoding = [Text.Encoding]::UTF8; $psi.StandardErrorEncoding = [Text.Encoding]::UTF8
    $p = [System.Diagnostics.Process]::Start($psi)
    if ($StdinText) {
        $bytes = (New-Object System.Text.UTF8Encoding($false)).GetBytes($StdinText + "`n")
        try { $p.StandardInput.BaseStream.Write($bytes, 0, $bytes.Length) } catch { }
        [Array]::Clear($bytes, 0, $bytes.Length)
    }
    try { $p.StandardInput.Close() } catch { }
    $errTask = $p.StandardError.ReadToEndAsync()
    $out = $p.StandardOutput.ReadToEnd()
    $p.WaitForExit()
    $text = ($out + $errTask.Result) -replace ([string][char]27 + '\[[0-9;?]*[A-Za-z]'), '' -replace "`r`n", "`n" -replace "`r", "`n"
    return @{ Code = $p.ExitCode; Text = $text }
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
function Enable-AutoTask {
    Copy-AppFiles
    $user = [Security.Principal.WindowsIdentity]::GetCurrent().Name
    $ps1 = Join-Path $AppDir 'GymTrackInstalador.ps1'
    $action = New-ScheduledTaskAction -Execute 'powershell.exe' -Argument ('-NoProfile -ExecutionPolicy Bypass -STA -WindowStyle Hidden -File "' + $ps1 + '" -Fondo')
    $trigger = New-ScheduledTaskTrigger -AtLogOn -User $user
    # RunLevel Highest: corre con permiso de administrador sin preguntar cada vez,
    # para poder rearmar el puente 27015 si cambia la IP de Ubuntu.
    $principal2 = New-ScheduledTaskPrincipal -UserId $user -LogonType Interactive -RunLevel Highest
    $set = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -StartWhenAvailable `
        -ExecutionTimeLimit ([TimeSpan]::Zero) -MultipleInstances IgnoreNew
    Register-ScheduledTask -TaskName $TaskName -Action $action -Trigger $trigger -Principal $principal2 -Settings $set `
        -Description 'Renueva y actualiza GymTrack en el iPhone (Wi-Fi o cable). Se quita desde el instalador.' -Force | Out-Null
    Start-ScheduledTask -TaskName $TaskName
}
function Disable-AutoTask {
    try { Stop-ScheduledTask -TaskName $TaskName -ErrorAction SilentlyContinue } catch {}
    Unregister-ScheduledTask -TaskName $TaskName -Confirm:$false -ErrorAction SilentlyContinue
    Get-CimInstance Win32_Process -Filter "Name='powershell.exe'" -ErrorAction SilentlyContinue |
        Where-Object { $_.CommandLine -match 'GymTrackInstalador\.ps1"? -Fondo' } |
        ForEach-Object { Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue }
    if ((Resolve-Path $Here).Path -ne $AppDir) { Remove-Item -Path $AppDir -Recurse -Force -ErrorAction SilentlyContinue }
}

# --- Modo fondo ---------------------------------------------------------------
function Write-FondoLog([string]$s) {
    try {
        if ((Test-Path $FondoLog) -and (Get-Item $FondoLog).Length -gt 2MB) { Remove-Item $FondoLog -Force }
        Add-Content -Path $FondoLog -Value ("[{0}] {1}" -f (Get-Date -Format 'yyyy-MM-dd HH:mm'), $s) -Encoding UTF8
    } catch {}
}
function Notify-Once([string]$key, [string]$title, [string]$msg) {
    # Un mismo aviso como mucho una vez por día.
    $st = Load-State
    $k = (Get-Date -Format 'yyyy-MM-dd') + ':' + $key
    if ($st.noticeKey -eq $k) { return }
    $st.noticeKey = $k; Save-State $st
    if ($script:Tray) { $script:Tray.ShowBalloonTip(20000, $title, $msg, [System.Windows.Forms.ToolTipIcon]::Warning) }
    Write-FondoLog "AVISO: $title - $msg"
}

function Invoke-AutoCycle([bool]$Force) {
    $mx = New-Object System.Threading.Mutex($false, 'Local\GymTrackInstalando')
    if (-not $mx.WaitOne(0)) { return }
    try {
        # Primero, ¿hay versión nueva del instalador? (como mucho una vez cada 20 h)
        $stU = Load-State
        $sinceU = 999
        if ($stU.lastSelfCheck) { try { $sinceU = ((Get-Date).ToUniversalTime() - [datetime]::Parse($stU.lastSelfCheck, $null, 'RoundtripKind').ToUniversalTime()).TotalHours } catch {} }
        if (-not $TestMode -and $sinceU -ge $UpdateEveryHours) {
            $stU.lastSelfCheck = (Get-Date).ToUniversalTime().ToString('o'); Save-State $stU
            $u = Update-Installer $Here
            Write-FondoLog $u.msg
            if ($u.updated) {
                # Arranca la versión nueva (sigue con permisos de administrador) y esta se cierra.
                Start-Process powershell.exe -WindowStyle Hidden -ArgumentList ('-NoProfile -ExecutionPolicy Bypass -STA -WindowStyle Hidden -File "' + $PSCommandPath + '" -Fondo -Actualizado ' + $u.ref.Substring(0, 7))
                $script:RestartForUpdate = $true
                return
            }
        }
        $script:Distro = Get-UbuntuDistro
        if (-not $script:Distro) { Write-FondoLog 'No encuentro Ubuntu.'; return }
        try { Copy-BashScript } catch { Write-FondoLog $_.Exception.Message; return }
        $relay = Invoke-RelaySetup
        if (-not $relay.ok) { Write-FondoLog $relay.msg }

        Recover-InstallFromLog
        $st = Load-State
        $app = 'web'; if ($Settings.app) { $app = $Settings.app }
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
            $c = Invoke-WslSync @('changed', $app, $st.commit)
            $st = Load-State; $st.lastCheck = (Get-Date).ToUniversalTime().ToString('o'); Save-State $st
            if ($c.Text -match 'CHANGED\|si') { $update = $true; Write-FondoLog 'Hay versión nueva en GitHub.' }
            elseif ($c.Text -match 'CHANGED\|no') { Write-FondoLog 'Sin cambios para la app en GitHub.'; return }
            else { Write-FondoLog ('No pude revisar GitHub: ' + $c.Text.Trim()); return }
        }

        $d = Invoke-WslSync @('devices')
        $devsFound = Parse-Devices $d.Text
        $openedSync = $false
        $haveUsb = @($devsFound | Where-Object { $_.conn -eq 'USB' -and (-not $st.udid -or $_.udid -eq $st.udid) }).Count -gt 0
        if (-not $haveUsb -and -not (Get-AppleSyncProcess)) {
            # Por Wi-Fi el iPhone solo aparece con iTunes / Apple Devices abierto.
            $openedSync = Start-AppleSyncApp
            if ($openedSync) {
                Write-FondoLog 'Abrí iTunes / Apple Devices minimizado para ver el iPhone por Wi-Fi.'
                for ($i = 0; $i -lt 9; $i++) {
                    Start-Sleep -Seconds 5
                    $d = Invoke-WslSync @('devices')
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
        if (-not $dev -and $devsFound.Count -eq 1) { $dev = $devsFound[0] }
        if (-not $dev) {
            if ($openedSync) { Stop-AppleSyncApp }
            Write-FondoLog 'No veo el iPhone (ni por Wi-Fi ni por cable). Pruebo más tarde.'
            if ($age -ge $WarnDays) { Notify-Once 'sin-iphone' 'GymTrack vence pronto' 'No encuentro el iPhone. Ponelo en el mismo Wi-Fi que la PC (desbloqueado) o conectalo por cable.' }
            return
        }

        $a = Invoke-WslSync @('authstatus')
        if ($a.Text -match 'AUTH\|no') {
            $rl = Invoke-Relogin
            if (-not $rl.ok) {
                if ($rl.tried) { Notify-Once 'apple-codigo' 'GymTrack: Apple pide iniciar sesión' 'No pude entrar solo (puede que Apple pida el código). Abrí el instalador y tocá "Iniciar sesión Apple de nuevo".' }
                else { Notify-Once 'apple-sesion' 'GymTrack: la sesión de Apple venció' 'Abrí el instalador y tocá "Iniciar sesión Apple de nuevo".' }
                if ($openedSync) { Stop-AppleSyncApp }
                return
            }
        }

        $stA = Load-State; $stA.lastAttempt = (Get-Date).ToUniversalTime().ToString('o'); Save-State $stA
        $why = 'renovar'; if ($update) { $why = 'versión nueva' }
        Write-FondoLog "Instalando ($why) en $($dev.name) por $($dev.conn)..."
        $r = Invoke-WslSync @('install', $dev.udid, $app, (ConnArg $dev.conn))
        Save-LastInstallLog $r.Text
        if (-not (Test-Installed $r.Code $r.Text) -and (Test-AuthProblem $r.Text)) {
            $rl = Invoke-Relogin
            if ($rl.ok) { $r = Invoke-WslSync @('install', $dev.udid, $app, (ConnArg $dev.conn)); Save-LastInstallLog $r.Text }
            elseif ($rl.tried) { Notify-Once 'apple-codigo' 'GymTrack: Apple pide iniciar sesión' 'No pude entrar solo (puede que Apple pida el código). Abrí el instalador y tocá "Iniciar sesión Apple de nuevo".'; if ($openedSync) { Stop-AppleSyncApp }; return }
            else { Notify-Once 'apple-sesion' 'GymTrack: la sesión de Apple venció' 'Abrí el instalador y tocá "Iniciar sesión Apple de nuevo".'; if ($openedSync) { Stop-AppleSyncApp }; return }
        }
        if ($openedSync) { Stop-AppleSyncApp }
        if (Test-Installed $r.Code $r.Text) {
            Record-Install $r.Text $app $dev.udid (ConnArg $dev.conn)
            Write-FondoLog "Listo ($why)."
        } else {
            $tail = (($r.Text -split "`n") | Where-Object { $_.Trim() } | Select-Object -Last 15) -join ' | '
            Write-FondoLog ('Falló: ' + (Get-ErrorLine $r.Text) + ' | ' + $tail)
            if ($age -ge $WarnDays) { Notify-Once 'fallo' 'GymTrack: no pude renovar' 'La app vence pronto. Abrí el instalador y tocá Instalar para ver el detalle.' }
        }
    } finally { $mx.ReleaseMutex(); $mx.Dispose() }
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
    if ($Actualizado) { Write-FondoLog "Modo automático reiniciado con el instalador nuevo ($Actualizado)." }
    $script:Tray = New-Object System.Windows.Forms.NotifyIcon
    $script:Tray.Icon = [System.Drawing.SystemIcons]::Information
    $script:Tray.Text = 'GymTrack: renovación automática'
    $menu = New-Object System.Windows.Forms.ContextMenuStrip
    [void]$menu.Items.Add('Renovar ahora', $null, { try { Invoke-AutoCycle $true } catch { Report-Error $_ 'Renovar ahora' } })
    [void]$menu.Items.Add('Abrir instalador', $null, { Start-Process powershell.exe -ArgumentList ('-NoProfile -ExecutionPolicy Bypass -STA -File "' + $PSCommandPath + '"') })
    [void]$menu.Items.Add('Salir (hasta el próximo inicio)', $null, { $script:Tray.Visible = $false; [System.Windows.Forms.Application]::Exit() })
    $script:Tray.ContextMenuStrip = $menu
    $script:Tray.Visible = $true
    Write-FondoLog 'Modo automático iniciado.'
    $first = New-Object System.Windows.Forms.Timer
    $first.Interval = 3 * 60 * 1000   # 3 minutos después de iniciar sesión
    $first.Add_Tick({ $first.Stop(); try { Invoke-AutoCycle $false } catch { Report-Error $_ 'modo automático' }; if ($script:RestartForUpdate) { $script:Tray.Visible = $false; [System.Windows.Forms.Application]::Exit() } })
    $every = New-Object System.Windows.Forms.Timer
    $every.Interval = 60 * 60 * 1000  # después, cada hora
    $every.Add_Tick({ try { Invoke-AutoCycle $false } catch { Report-Error $_ 'modo automático' }; if ($script:RestartForUpdate) { $script:Tray.Visible = $false; [System.Windows.Forms.Application]::Exit() } })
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
$g1 = New-Ctl System.Windows.Forms.GroupBox 12 8 780 250 $main
$g1.Text = '1. Preparar la PC (una vez)'
$checks = New-Ctl System.Windows.Forms.ListView 12 22 470 150 $g1
$checks.View = 'Details'; $checks.FullRowSelect = $true; $checks.HeaderStyle = 'Nonclickable'
[void]$checks.Columns.Add('Pieza', 250); [void]$checks.Columns.Add('Estado', 200)
$CheckNames = [ordered]@{
    wsl = 'Ubuntu (WSL)'; swift = 'Swift 6.4 o más'; xtool = 'xtool'; sdk = 'Archivos de iOS (xtool setup)'
    usb = 'Herramientas USB del iPhone'; repo = 'Código de GymTrack'; apple = 'Apple Devices / iTunes'; relay = 'Puente USB a Ubuntu'
}
$CheckItems = @{}
foreach ($k in $CheckNames.Keys) {
    $it = New-Object System.Windows.Forms.ListViewItem($CheckNames[$k])
    [void]$it.SubItems.Add('...')
    [void]$checks.Items.Add($it); $CheckItems[$k] = $it
}
function Set-CheckRow([string]$key, [bool]$ok, [string]$detail) {
    $it = $CheckItems[$key]; if (-not $it) { return }
    if ($ok) { $t = [string][char]0x2713 + ' listo' } else { $t = [string][char]0x2717 + ' falta' }
    if ($detail) { $t += "  ($detail)" }
    $it.SubItems[1].Text = $t
    if ($ok) { $it.ForeColor = [System.Drawing.Color]::DarkGreen } else { $it.ForeColor = [System.Drawing.Color]::Firebrick }
}

$lblXip = New-Ctl System.Windows.Forms.Label 495 22 275 18 $g1
$lblXip.Text = 'Xcode .xip (solo la primera vez):'
$txtXip = New-Ctl System.Windows.Forms.TextBox 495 42 200 22 $g1
$txtXip.Text = $Settings.xip
$btnXip = New-Ctl System.Windows.Forms.Button 700 41 70 24 $g1
$btnXip.Text = 'Buscar...'
$lblMail = New-Ctl System.Windows.Forms.Label 495 72 275 18 $g1
$lblMail.Text = 'Correo del Apple ID (solo para recordarlo):'
$txtMail = New-Ctl System.Windows.Forms.TextBox 495 92 200 22 $g1
$txtMail.Text = $Settings.appleIdEmail
$btnMail = New-Ctl System.Windows.Forms.Button 700 91 70 24 $g1
$btnMail.Text = 'Copiar'
$btnPrep = New-Ctl System.Windows.Forms.Button 495 128 275 34 $g1
$btnPrep.Text = 'Preparar todo'
$btnApple = New-Ctl System.Windows.Forms.Button 495 168 275 28 $g1
$btnApple.Text = 'Iniciar sesión Apple de nuevo'
$btnCheck = New-Ctl System.Windows.Forms.Button 12 180 150 28 $g1
$btnCheck.Text = 'Revisar otra vez'
$lblUser = New-Ctl System.Windows.Forms.Label 170 186 310 18 $g1
$lblNote = New-Ctl System.Windows.Forms.Label 12 214 760 30 $g1
$lblNote.Text = 'La contraseña de Ubuntu (y la del Apple ID la primera vez) se escriben en la ventana negra de Ubuntu que se abre. La de Ubuntu nunca se guarda.'

# 2. iPhone
$g2 = New-Ctl System.Windows.Forms.GroupBox 12 264 780 170 $main
$g2.Text = '2. Elegir el iPhone (por cable, o por Wi-Fi después de la primera vez)'
$devs = New-Ctl System.Windows.Forms.ListView 12 22 600 136 $g2
$devs.View = 'Details'; $devs.FullRowSelect = $true; $devs.MultiSelect = $false; $devs.HideSelection = $false
[void]$devs.Columns.Add('Nombre', 170); [void]$devs.Columns.Add('Conexión', 70); [void]$devs.Columns.Add('Modelo', 95); [void]$devs.Columns.Add('iOS', 50); [void]$devs.Columns.Add('ID', 210)
$btnDevs = New-Ctl System.Windows.Forms.Button 622 22 148 32 $g2
$btnDevs.Text = 'Buscar iPhones'
$btnWifi = New-Ctl System.Windows.Forms.Button 622 62 148 32 $g2
$btnWifi.Text = 'Wi-Fi: primera vez'

# 3. Instalar
$g3 = New-Ctl System.Windows.Forms.GroupBox 12 440 780 135 $main
$g3.Text = '3. Instalar (también sirve para renovar los 7 días)'
$lblApp = New-Ctl System.Windows.Forms.Label 12 26 40 20 $g3
$lblApp.Text = 'App:'
$cmbApp = New-Ctl System.Windows.Forms.ComboBox 56 22 486 24 $g3
$cmbApp.DropDownStyle = 'DropDownList'
[void]$cmbApp.Items.Add('GymTrack vieja (la web adentro, carpeta ios)')
[void]$cmbApp.Items.Add('GymTrack nativa (la completa, carpeta ios-native)')
$cmbApp.SelectedIndex = $(if ($Settings.app -eq 'nativo') { 1 } else { 0 })
$cmbApp.Add_SelectedIndexChanged({ $Settings.app = (Get-AppChoice); $Settings.appChosen = 'si'; Save-Settings })
function Get-AppChoice { if ($cmbApp.SelectedIndex -eq 1) { 'nativo' } else { 'web' } }
function Get-AppName { if ($cmbApp.SelectedIndex -eq 1) { 'GymTrack nativa' } else { 'GymTrack' } }
$btnInstall = New-Ctl System.Windows.Forms.Button 12 58 300 36 $g3
$btnInstall.Text = 'Instalar en el iPhone elegido'
$btnIpa = New-Ctl System.Windows.Forms.Button 322 58 220 36 $g3
$btnIpa.Text = 'Crear .ipa para SideStore'
$progress = New-Ctl System.Windows.Forms.ProgressBar 12 104 756 18 $g3
$progress.Style = 'Continuous'; $progress.Value = 0

# 4. Automático
$g4 = New-Ctl System.Windows.Forms.GroupBox 12 581 780 150 $main
$g4.Text = '4. Automático (con la PC prendida)'
$chkAuto = New-Ctl System.Windows.Forms.CheckBox 12 22 760 22 $g4
$chkAuto.Text = 'Renovar y actualizar solo, al iniciar Windows (cada 5 días, o cuando haya versión nueva en GitHub)'
$lblAuto = New-Ctl System.Windows.Forms.Label 30 46 740 18 $g4
$chkPw = New-Ctl System.Windows.Forms.CheckBox 12 72 420 22 $g4
$chkPw.Text = 'Recordar la contraseña del Apple ID aparte (cifrada, solo en esta PC)'
$txtPw = New-Ctl System.Windows.Forms.TextBox 435 71 170 22 $g4
$txtPw.UseSystemPasswordChar = $true
$btnPwSave = New-Ctl System.Windows.Forms.Button 610 70 75 24 $g4
$btnPwSave.Text = 'Guardar'
$btnPwForget = New-Ctl System.Windows.Forms.Button 690 70 80 24 $g4
$btnPwForget.Text = 'Olvidarla'
$lblPw = New-Ctl System.Windows.Forms.Label 30 98 740 44 $g4

$lblStatus = New-Object System.Windows.Forms.Label
$lblStatus.Dock = 'Top'; $lblStatus.Height = 22; $lblStatus.AutoEllipsis = $true
$lblStatus.Text = 'Revisando...'
$log = New-Object System.Windows.Forms.TextBox
$log.Multiline = $true; $log.ScrollBars = 'Vertical'; $log.ReadOnly = $true; $log.Dock = 'Fill'
$bottom.Controls.Add($log)
$bottom.Controls.Add($lblStatus)
$script:AppLogBox = $log
$log.Font = New-Object System.Drawing.Font('Consolas', 8.5)

function Add-Log([string]$s) {
    $s = $s -replace "`n", "`r`n"
    $log.AppendText($s)
    $last = ($s -split "`r`n" | Where-Object { $_.Trim() } | Select-Object -Last 1)
    if ($last) { $lblStatus.Text = $last.Trim() }
}
function Say([string]$s) { Add-Log ($s + "`n") }

$AllButtons = @($btnPrep, $btnApple, $btnCheck, $btnDevs, $btnWifi, $btnInstall, $btnIpa, $cmbApp, $chkAuto, $btnPwSave, $btnPwForget)
function Set-Busy([bool]$busy, [string]$what) {
    foreach ($b in $AllButtons) { $b.Enabled = -not $busy }
    if ($busy) { $progress.Style = 'Marquee'; $progress.MarqueeAnimationSpeed = 30; $lblStatus.Text = $what }
    else { $progress.Style = 'Continuous'; $progress.Value = 0 }
}

# --- Acciones ----------------------------------------------------------------
$script:Distro = $null
$script:State = @{}

function Run-Check {
    $script:Distro = Get-UbuntuDistro
    if (-not $script:Distro) {
        Set-CheckRow 'wsl' $false 'tocá Preparar todo'
        foreach ($k in @('swift', 'xtool', 'sdk', 'usb', 'repo', 'relay')) { Set-CheckRow $k $false '' }
        Set-CheckRow 'apple' (Test-AppleService) ''
        $lblStatus.Text = 'Falta Ubuntu (WSL). Tocá "Preparar todo".'
        return
    }
    Set-CheckRow 'wsl' $true $script:Distro
    try { Copy-BashScript } catch { Show-Error $_.Exception.Message; return }
    Start-BgJob @('check') {
        param($code, $text)
        $st = @{}
        foreach ($l in ($text -split "`n")) {
            $f = $l.Trim() -split '\|'
            if ($f.Count -ge 3 -and $f[0] -eq 'CHECK') { $st[$f[1]] = @{ ok = ($f[2] -eq 'ok'); detail = ($f[3..($f.Count - 1)] -join '|') } }
        }
        $script:State = $st
        foreach ($k in @('swift', 'xtool', 'sdk', 'usb', 'repo')) {
            if ($st[$k]) { Set-CheckRow $k $st[$k].ok $st[$k].detail } else { Set-CheckRow $k $false '' }
        }
        $apple = Test-AppleService
        if ($apple) { Set-CheckRow 'apple' $true 'servicio en 127.0.0.1:27015' } else { Set-CheckRow 'apple' $false 'abrí Apple Devices y conectá el iPhone' }
        if ($st['relay']) { Set-CheckRow 'relay' $st['relay'].ok $(if ($st['relay'].ok) { $st['relay'].detail } else { '' }) }
        if ($st['user']) {
            $Settings.ubuntuUser = $st['user'].detail; Save-Settings
            $lblUser.Text = 'Usuario de Ubuntu: ' + $st['user'].detail
        }
        $missing = @($st.Keys | Where-Object { $_ -ne 'relay' -and $_ -ne 'user' -and -not $st[$_].ok })
        if ($missing.Count -eq 0 -and $apple -and $st['relay'] -and $st['relay'].ok) { $lblStatus.Text = 'Todo listo. Conectá el iPhone, tocá Buscar iPhones e Instalar.' }
        elseif ($missing.Count -eq 0) { $lblStatus.Text = 'Falta el puente USB. Abrí Apple Devices, conectá el iPhone y tocá Preparar todo.' }
        else { $lblStatus.Text = 'Faltan piezas. Tocá "Preparar todo".' }
    } $false 'Revisando qué falta...'
}

function Ensure-Relay {
    if (-not (Test-AppleService)) {
        Say 'No encuentro el servicio de Apple (puerto 27015).'
        Say 'Instalá "Apple Devices" desde Microsoft Store (o iTunes), abrilo y conectá el iPhone. Después tocá Preparar todo otra vez.'
        try { Start-Process 'ms-windows-store://search/?query=Apple%20Devices' } catch {}
        return $false
    }
    $r = Invoke-RelaySetup
    Say $r.msg
    return $r.ok
}

function Update-AutoLabels {
    $st = Load-State
    $age = Get-AgeDays $st
    if ($age -ge 999) { $t = 'Todavía no hay una instalación registrada por este instalador.' }
    else {
        $left = [math]::Max(0, [math]::Floor(7 - $age))
        $when = [datetime]::Parse($st.lastInstall, $null, 'RoundtripKind').ToLocalTime().ToString('dd/MM HH:mm')
        $t = "Última instalación: $when ($([math]::Floor($age)) días). La firma vence en unos $left días."
        if ($st.conn -eq 'network') { $t += ' Por Wi-Fi.' }
    }
    if (Test-AutoTask) { $t += '  Automático: prendido.' }
    $lblAuto.Text = $t
    if (Test-ApplePassword) {
        $lblPw.Text = 'Contraseña guardada (cifrada para tu usuario de Windows). Si la sesión de Apple vence, entra sola, un solo intento. Si Apple pide el código de 2 pasos, te aviso y lo escribís vos. Los códigos nunca se guardan.'
    } else {
        $lblPw.Text = 'No hay contraseña guardada. Si la sesión de Apple vence, te aviso y tocás "Iniciar sesión Apple de nuevo".'
    }
    $script:Loading = $true
    $chkAuto.Checked = (Test-AutoTask)
    $chkPw.Checked = (Test-ApplePassword)
    $txtPw.Enabled = $false; $btnPwSave.Enabled = $false
    $btnPwForget.Enabled = (Test-ApplePassword)
    $script:Loading = $false
}

$chkAuto.Add_CheckedChanged({
    if ($script:Loading) { return }
    try {
        if ($chkAuto.Checked) {
            if (-not $script:Distro) { throw 'Primero tocá Preparar todo.' }
            Enable-AutoTask
            Say 'Automático prendido: arranca al iniciar sesión en Windows, sin ventana (ícono junto al reloj). Revisa cada hora: renueva a los 5 días y, una vez por día, instala la versión nueva si GitHub tiene cambios.'
        } else {
            Disable-AutoTask
            Say 'Automático apagado y quitado (la tarea de Windows se borró).'
        }
    } catch { Show-Error $_.Exception.Message }
    Update-AutoLabels
})
$chkPw.Add_CheckedChanged({
    if ($script:Loading) { return }
    if ($chkPw.Checked) {
        $txtPw.Enabled = $true; $btnPwSave.Enabled = $true; $txtPw.Focus() | Out-Null
        $lblPw.Text = 'Escribí la contraseña del Apple ID aparte (el correo va en el paso 1) y tocá Guardar.'
    } elseif (Test-ApplePassword) {
        $ans = 'Yes'; if (-not $TestMode) { $ans = [System.Windows.Forms.MessageBox]::Show('¿Olvidar la contraseña guardada?', 'GymTrack', 'YesNo', 'Question') }
        if ($ans -eq 'Yes') { Forget-ApplePassword }
        Update-AutoLabels
    } else { Update-AutoLabels }
})
$btnPwSave.Add_Click({
    $Settings.appleIdEmail = $txtMail.Text.Trim(); Save-Settings
    if (-not $Settings.appleIdEmail) { Show-Error 'Escribí primero el correo del Apple ID (paso 1).'; return }
    if (-not $txtPw.Text) { Show-Error 'Escribí la contraseña.'; return }
    try { Save-ApplePassword $txtPw.Text; Say 'Contraseña guardada, cifrada para tu usuario de Windows.' } catch { Show-Error $_.Exception.Message }
    $txtPw.Text = ''
    Update-AutoLabels
})
$btnPwForget.Add_Click({ Forget-ApplePassword; $txtPw.Text = ''; Say 'Contraseña olvidada (archivo borrado).'; Update-AutoLabels })

$btnWifi.Add_Click({
    $m = "Para instalar y renovar por Wi-Fi (sin cable):`n`n" +
        "1. La primera vez, conectá el iPhone por cable con Apple Devices (o iTunes) abierto y tocá Confiar en el iPhone.`n" +
        "2. En Apple Devices: elegí el iPhone > General > activá ""Mostrar este iPhone cuando esté en Wi-Fi"" y tocá Aplicar. (En iTunes: ""Sincronizar con este iPhone por Wi-Fi"".)`n" +
        "3. Instalá una vez por cable con este instalador.`n" +
        "4. Después: iPhone y PC en el mismo Wi-Fi, con el iPhone desbloqueado o cargando. Tocá Buscar iPhones: aparece con Conexión = Wi-Fi.`n`n" +
        "Si no aparece o falla por Wi-Fi, usá el cable: funciona igual."
    Show-Message $m 'GymTrack: Wi-Fi'
})

$btnXip.Add_Click({
    $d = New-Object System.Windows.Forms.OpenFileDialog
    $d.Filter = 'Xcode (*.xip)|*.xip|Todos (*.*)|*.*'
    $d.InitialDirectory = Join-Path $env:USERPROFILE 'Downloads'
    if ($d.ShowDialog() -eq 'OK') { $txtXip.Text = $d.FileName; $Settings.xip = $d.FileName; Save-Settings }
})
$txtMail.Add_Leave({ $Settings.appleIdEmail = $txtMail.Text.Trim(); Save-Settings })
$btnMail.Add_Click({
    if ($txtMail.Text.Trim()) { [System.Windows.Forms.Clipboard]::SetText($txtMail.Text.Trim()); $lblStatus.Text = 'Correo copiado. Pegalo en la ventana de Ubuntu cuando xtool lo pida.' }
})

$btnPrep.Add_Click({
    $Settings.xip = $txtXip.Text.Trim(); $Settings.appleIdEmail = $txtMail.Text.Trim(); Save-Settings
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

$btnApple.Add_Click({
    if (-not $script:Distro) { Show-Error 'Primero tocá Preparar todo.'; return }
    if ($txtMail.Text.Trim()) { [System.Windows.Forms.Clipboard]::SetText($txtMail.Text.Trim()) }
    Copy-BashScript
    $script:Visible = Start-VisibleWsl @('appleid')
    Set-Busy $true 'Iniciando sesión Apple en la ventana de Ubuntu...'
})

$btnCheck.Add_Click({ Run-Check })

$btnDevs.Add_Click({
    if (-not $script:Distro) { Show-Error 'Primero tocá Preparar todo.'; return }
    $devs.Items.Clear()
    if (-not (Get-AppleSyncProcess) -and -not $TestMode) {
        if (Start-AppleSyncApp) { Say 'Abrí iTunes / Apple Devices minimizado: el iPhone por Wi-Fi solo aparece con eso abierto. Si no aparece, esperá unos segundos y buscá otra vez.' }
    }
    Start-BgJob @('devices') {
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
        elseif ($code -eq 0) { $lblStatus.Text = 'No veo ningún iPhone. Usá el cable: conectalo, desbloquealo, tocá Confiar y buscá otra vez. (Para Wi-Fi: botón "Wi-Fi: primera vez".)' }
    } $false 'Buscando iPhones...'
})

$btnInstall.Add_Click({
    if (-not $script:Distro) { Show-Error 'Primero tocá Preparar todo.'; return }
    $udid = ''; $conn = ''
    if ($devs.SelectedItems.Count -gt 0) { $t = ([string]$devs.SelectedItems[0].Tag) -split '\|'; $udid = $t[0]; $conn = ConnArg $t[1] }
    elseif ($devs.Items.Count -gt 1) { Show-Error 'Elegí un iPhone de la lista.'; return }
    $script:InstMutex = New-Object System.Threading.Mutex($false, 'Local\GymTrackInstalando')
    if (-not $script:InstMutex.WaitOne(0)) { $script:InstMutex.Dispose(); $script:InstMutex = $null; Show-Error 'El modo automático está instalando ahora. Esperá unos minutos.'; return }
    Copy-BashScript
    $log.Clear()
    if ($conn -eq 'network' -and -not (Get-AppleSyncProcess) -and -not $TestMode) {
        if (Start-AppleSyncApp) { Say 'Abrí iTunes / Apple Devices minimizado (hace falta para instalar por Wi-Fi).'; Start-Sleep -Seconds 5 }
    }
    $script:AppName = Get-AppName
    $script:Inst = @{ udid = $udid; conn = $conn; app = (Get-AppChoice) }
    Start-BgJob @('install', $udid, (Get-AppChoice), $conn) {
        param($code, $text)
        if ($script:InstMutex) { $script:InstMutex.ReleaseMutex(); $script:InstMutex.Dispose(); $script:InstMutex = $null }
        Save-LastInstallLog $text
        if (Test-Installed $code $text) {
            Record-Install $text $script:Inst.app $script:Inst.udid $script:Inst.conn
            Update-AutoLabels
            $extra = ''
            if ($text -match 'INSTALADO_CON_AVISO') { $extra = "`n`nxtool terminó con un aviso después de instalar; la app quedó instalada. El detalle está en $LastInstallLog" }
            $lblStatus.Text = "Listo: $($script:AppName) quedó instalado. En 7 días tocá Instalar otra vez para renovar."
            Show-Message ("$($script:AppName) quedó instalado.`n`nSi no abre: Ajustes > General > VPN y gestión de dispositivos > tu Apple ID > Confiar." + $extra)
            return
        }
        $f = Get-InstallFailureMessage $text $script:Inst.conn
        $hint = $f.msg
        if ($f.auth -and (Test-ApplePassword)) {
            Say 'Probando entrar de nuevo con la contraseña guardada (un intento)...'
            $rl = Invoke-Relogin
            if ($rl.ok) { $hint += "`nVolví a entrar a tu cuenta de Apple. Tocá Instalar otra vez." }
            else { $hint += "`nNo pude entrar solo (puede que Apple pida el código de 2 pasos)." }
        }
        $hint += "`n`nEl detalle completo quedó en $LastInstallLog (lo podés mandar)."
        $lblStatus.Text = ($hint -split "`n")[0]
        Say $hint
        Show-Error $hint
    } $true 'Compilando e instalando (la primera vez tarda varios minutos)...'
})

$btnIpa.Add_Click({
    if (-not $script:Distro) { Show-Error 'Primero tocá Preparar todo.'; return }
    Copy-BashScript
    $log.Clear()
    $desk = [Environment]::GetFolderPath('Desktop')
    $script:IpaName = $(if ((Get-AppChoice) -eq 'nativo') { 'GymTrackNative.ipa' } else { 'GymTrack.ipa' })
    Start-BgJob @('ipa', $desk, (Get-AppChoice)) {
        param($code, $text)
        if ($code -eq 0) { $lblStatus.Text = "Listo: $($script:IpaName) está en el Escritorio. Pasalo al iPhone y abrilo con SideStore." }
        else { $lblStatus.Text = 'No se pudo crear el .ipa. El detalle está abajo.' }
    } $true 'Creando el .ipa...'
})

$form.Add_Shown({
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
    try { if (Test-AutoTask) { Copy-AppFiles } } catch {}
    Recover-InstallFromLog
    Update-AutoLabels
    Run-Check
})
$form.Add_FormClosing({ if ($script:Job) { try { $script:Job.Proc.Kill() } catch {} } })

if ($TestMode) { . (Join-Path $Here 'prueba-ventana.ps1') }

try { [void]$form.ShowDialog() } catch { Report-Error $_ 'ventana' }
