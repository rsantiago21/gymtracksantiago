# GymTrack para iPhone: instalador con ventana para Windows.
# Abrilo con "GymTrack-Instalar.bat" (doble clic). Pide permiso de administrador
# solo para armar el puente USB (netsh portproxy + regla de firewall).
#
# Nunca pide, guarda ni escribe contraseñas. La contraseña de Ubuntu (sudo) y el
# Apple ID se escriben en una ventana de Ubuntu, a mano, cuando hace falta.
# Lo único que recuerda (en %LOCALAPPDATA%\GymTrackInstalador\ajustes.json) es la
# ruta del Xcode .xip, el correo del Apple ID (para mostrártelo) y el usuario de Ubuntu.

$ErrorActionPreference = 'Continue'

# --- Administrador -----------------------------------------------------------
$principal = New-Object Security.Principal.WindowsPrincipal([Security.Principal.WindowsIdentity]::GetCurrent())
if (-not $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
    $argLine = '-NoProfile -ExecutionPolicy Bypass -STA -WindowStyle Hidden -File "' + $PSCommandPath + '"'
    try { Start-Process powershell.exe -Verb RunAs -ArgumentList $argLine } catch {}
    exit
}

Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
[System.Windows.Forms.Application]::EnableVisualStyles()

$env:WSL_UTF8 = '1'
$OutputEncoding = New-Object System.Text.UTF8Encoding($false)
$Here = Split-Path -Parent $PSCommandPath
$BashSrc = Join-Path $Here 'gymtrack.sh'
$WslScript = '.gymtrack-instalador/gymtrack.sh'   # dentro de la carpeta personal de Ubuntu
$SettingsDir = Join-Path $env:LOCALAPPDATA 'GymTrackInstalador'
$SettingsFile = Join-Path $SettingsDir 'ajustes.json'
$RuleName = 'GymTrack iPhone (WSL, puerto 27015)'

function Show-Error([string]$msg) {
    [System.Windows.Forms.MessageBox]::Show($msg, 'GymTrack', 'OK', 'Error') | Out-Null
}

# --- Ajustes (sin contraseñas) -------------------------------------------------
$Settings = @{ xip = ''; appleIdEmail = ''; ubuntuUser = ''; app = 'web' }
if (Test-Path $SettingsFile) {
    try {
        $j = Get-Content -Raw -Path $SettingsFile | ConvertFrom-Json
        foreach ($k in @('xip', 'appleIdEmail', 'ubuntuUser', 'app')) { if ($j.$k) { $Settings[$k] = [string]$j.$k } }
    } catch {}
}
function Save-Settings {
    if (-not (Test-Path $SettingsDir)) { New-Item -ItemType Directory -Path $SettingsDir | Out-Null }
    ($Settings | ConvertTo-Json) | Set-Content -Path $SettingsFile -Encoding UTF8
}

# --- Ubuntu (WSL) ------------------------------------------------------------
function Get-UbuntuDistro {
    try {
        $names = & wsl.exe -l -q 2>$null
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
    # Copia gymtrack.sh a Ubuntu (sin los \r de Windows).
    $text = ([IO.File]::ReadAllText($BashSrc)) -replace "`r", ''
    $text | & wsl.exe -d $script:Distro --cd '~' --exec sh -c 'mkdir -p .gymtrack-instalador && cat > .gymtrack-instalador/gymtrack.sh'
    if ($LASTEXITCODE -ne 0) { throw 'No pude copiar gymtrack.sh a Ubuntu.' }
}

function Get-WslArgLine([string[]]$BashArgs) {
    $parts = @('-d', $script:Distro, '--cd', '~', '--exec', 'bash', $WslScript) + $BashArgs
    return (($parts | ForEach-Object { Quote-Arg $_ }) -join ' ')
}

# Ventana de Ubuntu visible: para lo que vos escribís (sudo, Apple ID).
function Start-VisibleWsl([string[]]$BashArgs) {
    return Start-Process -FilePath 'wsl.exe' -ArgumentList (Get-WslArgLine $BashArgs) -PassThru
}

# Tarea en segundo plano: la salida va a un archivo y la ventana la va leyendo.
$script:Job = $null
function Start-BgJob([string[]]$BashArgs, [scriptblock]$OnDone, [bool]$ShowLog = $true, [string]$Title = '') {
    if ($script:Job) { Show-Error 'Ya hay algo corriendo. Esperá que termine.'; return }
    $out = [IO.Path]::GetTempFileName()
    $inner = 'wsl.exe ' + (Get-WslArgLine $BashArgs) + ' > "' + $out + '" 2>&1 < nul'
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
        if ($j.OnDone) { & $j.OnDone $code $text }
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

# --- Ventana -----------------------------------------------------------------
$form = New-Object System.Windows.Forms.Form
$form.Text = 'GymTrack para iPhone'
$form.Size = New-Object System.Drawing.Size(820, 795)
$form.StartPosition = 'CenterScreen'
$form.Font = New-Object System.Drawing.Font('Segoe UI', 9)

function New-Ctl($type, $x, $y, $w, $h, $parent) {
    $c = New-Object $type
    $c.Location = New-Object System.Drawing.Point($x, $y)
    $c.Size = New-Object System.Drawing.Size($w, $h)
    $parent.Controls.Add($c)
    return $c
}

# 1. Preparar
$g1 = New-Ctl System.Windows.Forms.GroupBox 12 8 780 250 $form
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
$lblNote.Text = 'La contraseña de Ubuntu y la del Apple ID se escriben en la ventana negra de Ubuntu que se abre. Esta ventana no las ve ni las guarda.'

# 2. iPhone
$g2 = New-Ctl System.Windows.Forms.GroupBox 12 264 780 170 $form
$g2.Text = '2. Elegir el iPhone (conectado por cable, desbloqueado)'
$devs = New-Ctl System.Windows.Forms.ListView 12 22 600 136 $g2
$devs.View = 'Details'; $devs.FullRowSelect = $true; $devs.MultiSelect = $false; $devs.HideSelection = $false
[void]$devs.Columns.Add('Nombre', 200); [void]$devs.Columns.Add('Modelo', 110); [void]$devs.Columns.Add('iOS', 60); [void]$devs.Columns.Add('ID', 220)
$btnDevs = New-Ctl System.Windows.Forms.Button 622 22 148 32 $g2
$btnDevs.Text = 'Buscar iPhones'

# 3. Instalar
$g3 = New-Ctl System.Windows.Forms.GroupBox 12 440 780 135 $form
$g3.Text = '3. Instalar (también sirve para renovar los 7 días)'
$lblApp = New-Ctl System.Windows.Forms.Label 12 26 40 20 $g3
$lblApp.Text = 'App:'
$cmbApp = New-Ctl System.Windows.Forms.ComboBox 56 22 486 24 $g3
$cmbApp.DropDownStyle = 'DropDownList'
[void]$cmbApp.Items.Add('GymTrack (la web adentro, carpeta ios)')
[void]$cmbApp.Items.Add('GymTrack N (toda nativa, carpeta ios-native)')
$cmbApp.SelectedIndex = $(if ($Settings.app -eq 'nativo') { 1 } else { 0 })
$cmbApp.Add_SelectedIndexChanged({ $Settings.app = (Get-AppChoice); Save-Settings })
function Get-AppChoice { if ($cmbApp.SelectedIndex -eq 1) { 'nativo' } else { 'web' } }
function Get-AppName { if ($cmbApp.SelectedIndex -eq 1) { 'GymTrack N' } else { 'GymTrack' } }
$btnInstall = New-Ctl System.Windows.Forms.Button 12 58 300 36 $g3
$btnInstall.Text = 'Instalar en el iPhone elegido'
$btnIpa = New-Ctl System.Windows.Forms.Button 322 58 220 36 $g3
$btnIpa.Text = 'Crear .ipa para SideStore'
$progress = New-Ctl System.Windows.Forms.ProgressBar 12 104 756 18 $g3
$progress.Style = 'Continuous'; $progress.Value = 0

$lblStatus = New-Ctl System.Windows.Forms.Label 12 581 780 20 $form
$lblStatus.Text = 'Revisando...'
$log = New-Ctl System.Windows.Forms.TextBox 12 603 780 140 $form
$log.Multiline = $true; $log.ScrollBars = 'Vertical'; $log.ReadOnly = $true
$log.Font = New-Object System.Drawing.Font('Consolas', 8.5)

function Add-Log([string]$s) {
    $s = $s -replace "`n", "`r`n"
    $log.AppendText($s)
    $last = ($s -split "`r`n" | Where-Object { $_.Trim() } | Select-Object -Last 1)
    if ($last) { $lblStatus.Text = $last.Trim() }
}
function Say([string]$s) { Add-Log ($s + "`n") }

$AllButtons = @($btnPrep, $btnApple, $btnCheck, $btnDevs, $btnInstall, $btnIpa, $cmbApp)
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
    $out = & wsl.exe -d $script:Distro --exec sh -c "ip route show default | awk '{print `$3; exit}'"
    $ip = ([string]($out | Select-Object -First 1)).Trim()
    $mirrored = & wsl.exe -d $script:Distro --exec bash -c 'timeout 2 bash -c ''exec 3<>/dev/tcp/127.0.0.1/27015'' 2>/dev/null && echo si'
    if (([string]$mirrored).Trim() -eq 'si') {
        Say 'Ubuntu ya llega al servicio de Apple por 127.0.0.1 (red mirrored). No hace falta puente.'
        return $true
    }
    try {
        Set-Relay $ip
        Say "Puente USB listo: $($ip):27015 -> 127.0.0.1:27015 (solo para Ubuntu)."
        return $true
    } catch {
        Say ('No pude armar el puente: ' + $_.Exception.Message)
        return $false
    }
}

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
        try { $script:Visible = Start-Process wsl.exe -ArgumentList '--install -d Ubuntu' -PassThru; Set-Busy $true 'Instalando Ubuntu...' } catch { Show-Error $_.Exception.Message }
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
    Start-BgJob @('devices') {
        param($code, $text)
        $found = 0
        foreach ($l in ($text -split "`n")) {
            $f = $l.Trim() -split '\|'
            if ($f.Count -ge 5 -and $f[0] -eq 'DEVICE') {
                $it = New-Object System.Windows.Forms.ListViewItem($f[2])
                [void]$it.SubItems.Add($f[3]); [void]$it.SubItems.Add($f[4]); [void]$it.SubItems.Add($f[1])
                $it.Tag = $f[1]
                [void]$devs.Items.Add($it); $found++
            } elseif ($l -match '^ERROR') { Say $l.Trim() }
        }
        if ($found -gt 0) { $devs.Items[0].Selected = $true; $lblStatus.Text = "Encontré $found iPhone(s). Elegí uno y tocá Instalar." }
        elseif ($code -eq 0) { $lblStatus.Text = 'No veo ningún iPhone. Conectalo, desbloquealo, tocá Confiar y buscá otra vez.' }
    } $false 'Buscando iPhones...'
})

$btnInstall.Add_Click({
    if (-not $script:Distro) { Show-Error 'Primero tocá Preparar todo.'; return }
    $udid = ''
    if ($devs.SelectedItems.Count -gt 0) { $udid = [string]$devs.SelectedItems[0].Tag }
    elseif ($devs.Items.Count -gt 1) { Show-Error 'Elegí un iPhone de la lista.'; return }
    Copy-BashScript
    $log.Clear()
    $script:AppName = Get-AppName
    Start-BgJob @('install', $udid, (Get-AppChoice)) {
        param($code, $text)
        if ($code -eq 0) {
            $lblStatus.Text = "Listo: $($script:AppName) quedó instalado. En 7 días tocá Instalar otra vez para renovar."
            [System.Windows.Forms.MessageBox]::Show("$($script:AppName) quedó instalado.`n`nSi no abre: Ajustes > General > VPN y gestión de dispositivos > tu Apple ID > Confiar.", 'GymTrack') | Out-Null
            return
        }
        $hint = 'La instalación falló. El detalle está abajo.'
        if ($text -match 'Developer Mode') { $hint = 'Activá el Modo de desarrollador en el iPhone (Ajustes > Privacidad y seguridad), reiniciá y tocá Instalar otra vez.' }
        elseif ($text -match '(?i)(auth|login|password|session|unauthori[sz]ed|2fa|two-factor)') { $hint = 'Parece que la sesión de Apple venció. Tocá "Iniciar sesión Apple de nuevo" y después Instalar.' }
        elseif ($text -match '(?i)(muxError|27015|Connecting)') { $hint = 'No se pudo hablar con el iPhone. Abrí Apple Devices, desbloqueá el iPhone, tocá Preparar todo (rearma el puente) e Instalar.' }
        elseif ($text -match '(?i)bundle.?id') { $hint = 'El bundle ID está ocupado: cambiá bundleID en xtool.yml (ios o ios-native).' }
        elseif ($text -match 'No encuentro .*ios-native') { $hint = 'La app nativa todavía no está en GitHub (main). Elegí la otra app o esperá a que se publique.' }
        $lblStatus.Text = $hint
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

$form.Add_Shown({ $timer.Start(); $visTimer.Start(); Run-Check })
$form.Add_FormClosing({ if ($script:Job) { try { $script:Job.Proc.Kill() } catch {} } })

try { [void]$form.ShowDialog() } catch { Show-Error $_.Exception.Message }
