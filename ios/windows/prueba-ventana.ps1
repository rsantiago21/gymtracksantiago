# Prueba automática de la ventana (solo con GYMTRACK_UITEST=1, en GitHub Actions).
# Aprieta cada botón como lo haría una persona y anota cualquier error.
# No hace nada en una PC normal: GymTrackInstalador.ps1 solo lo carga en modo prueba.

$script:TestListener = New-Object System.Net.Sockets.TcpListener([System.Net.IPAddress]::Loopback, 27015)
try { $script:TestListener.Start() } catch { Write-AppLog ('PRUEBA: no pude abrir 27015: ' + $_.Exception.Message) }

function Test-LayoutAt([int]$h) {
    $form.Size = New-Object System.Drawing.Size(840, $h)
    $form.PerformLayout()
    $ok = ($bottom.Bottom -le $form.ClientSize.Height) -and ($log.Height -ge 60) -and ($main.ClientSize.Height -gt 50)
    Write-AppLog ("PRUEBA: alto $h -> cliente $($form.ClientSize.Height), log y=$($bottom.Top) alto=$($log.Height), panel desplazable=$($main.VerticalScroll.Visible), entra=$ok")
    if (-not $ok) { Report-Error "La ventana no entra a $h px de alto" 'prueba de tamaño' }
    try {
        $bmp = New-Object System.Drawing.Bitmap($form.Width, $form.Height)
        $form.DrawToBitmap($bmp, (New-Object System.Drawing.Rectangle(0, 0, $form.Width, $form.Height)))
        $bmp.Save((Join-Path $env:GITHUB_WORKSPACE "ventana-$h.png"), [System.Drawing.Imaging.ImageFormat]::Png)
        $bmp.Dispose()
    } catch {}
}

$script:TestSteps = @(
    @{ name = 'App elegida al abrir'; act = { Write-AppLog ('PRUEBA: app al abrir = ' + (Get-AppChoice) + ', modo = ' + $Settings.modo); if ((Get-AppChoice) -ne 'nativo') { Report-Error 'No arrancó en GymTrack nativa' 'prueba' }; if (-not (Test-Lista)) { Report-Error 'No arrancó en el modo app lista' 'prueba' } } },
    @{ name = 'Preparar todo (app lista)'; act = { $btnPrep.PerformClick() } },
    @{ name = 'Revisar que bajó xtool'; act = { if ($log.Text -notmatch 'xtool listo') { Report-Error 'Preparar todo no bajó xtool' 'prueba' } } },
    @{ name = 'Iniciar sesión con código de 2 pasos'; act = { $txtMail.Text = 'prueba@example.com'; $txtApplePw.Text = 'clave-de-prueba'; $chkPw.Checked = $true; $btnLogin.PerformClick(); if ($txtApplePw.Text) { Report-Error 'La contraseña quedó escrita en la ventana' 'prueba' } } },
    @{ name = 'Revisar sesión y contraseña guardada'; act = { if ($lblAuth.Text -notmatch 'iniciada') { Report-Error 'No quedó la sesión iniciada' 'prueba' }; if ((Get-ApplePasswordPlain) -ne 'clave-de-prueba') { Report-Error 'La contraseña no se guardó o no se lee igual' 'prueba' }; if ($log.Text -match 'clave-de-prueba|\b123456\b') { Report-Error 'La contraseña o el código aparecen en el log' 'prueba' }; if ((Get-Content -Raw $SettingsFile) -match 'clave-de-prueba') { Report-Error 'La contraseña quedó en ajustes.json' 'prueba' } } },
    @{ name = 'Olvidar contraseña'; act = { $btnPwForget.PerformClick(); if (Test-ApplePassword) { Report-Error 'No se borró la contraseña' 'prueba' } } },
    @{ name = 'Puente USB probado desde Ubuntu'; act = { $r = Invoke-RelaySetup; Write-AppLog ('PRUEBA: ' + $r.msg); if (-not $r.ok) { Report-Error ('El puente no quedó andando: ' + $r.msg) 'prueba' } } },
    @{ name = 'WSL colgado no frena para siempre'; act = { $t0 = Get-Date; $r = Invoke-WslExe (Get-WslArgLine @('colgado')) 3; $s0 = ((Get-Date) - $t0).TotalSeconds; if ($r.Code -ne 124 -or $s0 -gt 20) { Report-Error "Código $($r.Code) en $s0 s" 'prueba' } } },
    @{ name = 'La instalación reserva y suelta el turno'; act = { $a1 = Enter-InstallLock; if (-not $a1) { Report-Error 'No pudo reservar el turno' 'prueba' }; Exit-InstallLock $a1 } },
    @{ name = 'Buscar iPhones durante la revisión silenciosa'; act = { Check-Latest; $btnDevs.PerformClick(); if (-not $script:Job -or $script:Job.Title -notmatch 'Buscando') { Report-Error 'La revisión silenciosa frenó el botón' 'prueba' } } },
    @{ name = 'Revisar que aparecieron los iPhones'; act = { if ($devs.Items.Count -ne 2) { Report-Error "Aparecieron $($devs.Items.Count) iPhones" 'prueba' } } },
    @{ name = 'Cuánto avanza la barra'; act = {
        $b = "Bajando GymTrack nativa ya armada...`n"
        $t = @(@('', 2), @($b, 3), @("$b###     50.0%`n", 23), @("$b### 100.0%`nFirmando con tu Apple ID`n", 45), @("$b[Signing] ...`n", 62), @("$b[Installing]  50%`n", 82), @("$b[Verifying] 100%`n", 99), @("$b[Verifying] 100%`n`nSuccessfully installed!`n", 100))
        foreach ($x in $t) { $g = (Get-JobProgress 'linstall' $x[0]).pct; if ($g -ne $x[1]) { Report-Error "La barra dio $g y debía dar $($x[1])" 'prueba' } }
        if ($null -ne (Get-JobProgress 'ldevices' $b)) { Report-Error 'Buscar iPhones no debería tener porcentaje' 'prueba' } } },
    @{ name = 'Instalar y cancelar a la mitad'; act = {
        Set-Content -Path (Join-Path $env:TEMP 'fake-wsl-lento') -Value 'x'
        $devs.Items[0].Selected = $true; $btnInstall.PerformClick(); $script:BgPid = $script:Job.Proc.Id
        for ($i = 0; $i -lt 100 -and $progress.Value -ne 19; $i++) { Start-Sleep -Milliseconds 100; Read-JobOutput; Update-JobProgress }
        if ($progress.Value -ne 19 -or $progress.Style -ne 'Continuous') { Report-Error "La barra quedó en $($progress.Value)" 'prueba' }
        if (-not $btnCancel.Enabled) { Report-Error 'Cancelar está apagado durante una instalación' 'prueba' }
        $btnCancel.PerformClick()
        if ($script:Job -or $script:InstMutex) { Report-Error 'Cancelar dejó la tarea o el turno tomados' 'prueba' }
        if (Get-Process -Id $script:BgPid -ErrorAction SilentlyContinue) { Report-Error 'El programa siguió corriendo' 'prueba' }
        if (-not $btnInstall.Enabled -or $btnCancel.Enabled) { Report-Error 'Los botones no volvieron' 'prueba' }
        if ($log.Text -notmatch 'Cancelado. La app que ya está') { Report-Error 'No dice que se canceló' 'prueba' }
        if ($log.Text -match '####') { Report-Error 'La barra de descarga quedó en el log' 'prueba' } } },
    @{ name = 'Cancelar la entrada a GitHub'; act = {
        $btnGh.PerformClick(); [void](Stop-CurrentJob)
        if ($script:Job -or $Settings.privNombre) { Report-Error 'Siguió entrando a GitHub' 'prueba' } } },
    @{ name = 'Instalar lista por Wi-Fi (falla a propósito)'; act = { $devs.Items[1].Selected = $true; $btnInstall.PerformClick() } },
    @{ name = 'Revisar mensaje de la falla por Wi-Fi'; act = { $t = $log.Text; if ($t -notmatch 'Operation not permitted') { Report-Error 'No muestra el error real' 'prueba' }; if ($t -notmatch 'se bajó bien; falló el envío por Wi-Fi') { Report-Error 'No dice que la app lista se bajó bien y falló el Wi-Fi' 'prueba' } } },
    @{ name = 'Instalar lista por cable (pide cambiar el certificado)'; act = { $devs.Items[0].Selected = $true; $btnInstall.PerformClick() } },
    @{ name = 'Revisar que quedó registrada (app lista)'; act = { $st = Load-State; if ($st.commit -ne '89abcdef0123456789abcdef0123456789abcdef') { Report-Error 'No se registró la instalación de la app lista' 'prueba' } else { Write-AppLog ('PRUEBA: registrada ' + $st.lastInstall) }; if ($log.Text -notmatch 'Successfully installed') { Report-Error 'No llegó al final de la instalación' 'prueba' } } },
    @{ name = 'Después de instalar, el turno queda libre'; act = { if ($script:InstMutex) { Report-Error 'El turno quedó tomado' 'prueba' } } },
    @{ name = 'La otra app sin entrar a GitHub'; act = { $cmbApp.SelectedIndex = 2; if ((Get-AppChoice) -ne 'privada') { Report-Error 'No eligió la app privada' 'prueba' }; $n = (Load-State 'privada').lastInstall; if ($n) { Report-Error 'La app privada ya tenía una instalación' 'prueba' } } },
    @{ name = 'Entrar a GitHub'; act = { $btnGh.PerformClick() } },
    @{ name = 'Revisar la app privada'; act = { if ($cmbApp.Items[2] -notmatch 'App de prueba' -or $cmbApp.SelectedIndex -ne 2) { Report-Error ('No quedó elegida la app privada: ' + $cmbApp.Items[2]) 'prueba' }; if ($btnGh.Text -notmatch 'Salir') { Report-Error 'El botón de GitHub no cambió' 'prueba' } } },
    @{ name = 'Instalar la app privada por cable'; act = { $devs.Items[0].Selected = $true; $btnInstall.PerformClick() } },
    @{ name = 'Revisar que cada app lleva su cuenta'; act = { $p1 = Load-State 'privada'; $g1 = Load-State; if ($p1.commit -ne '7777777777777777777777777777777777777777') { Report-Error 'No se registró la app privada' 'prueba' }; if ($g1.commit -ne '89abcdef0123456789abcdef0123456789abcdef') { Report-Error 'La app privada pisó el registro de GymTrack' 'prueba' }; if ($lblAuto.Text -notmatch 'GymTrack nativa: instalada' -or $lblAuto.Text -notmatch 'App de prueba: instalada') { Report-Error ('No muestra las dos: ' + $lblAuto.Text) 'prueba' }; $l = (Get-AutoApps) -join ','; if ($l -ne 'nativo,privada') { Report-Error "El automático renovaría: $l" 'prueba' }; $cmbApp.SelectedIndex = 1 } },
    @{ name = 'iPhone nuevo: pasos'; act = { $btnNuevo.PerformClick() } },
    @{ name = 'Wi-Fi: primera vez'; act = { $btnWifi.PerformClick() } },
    @{ name = 'Cambiar a compilar en esta PC'; act = { $cmbModo.SelectedIndex = 1; if (Test-Lista) { Report-Error 'No cambió al modo compilar' 'prueba' } } },
    @{ name = 'Buscar iPhones (compilar)'; act = { $btnDevs.PerformClick() } },
    @{ name = 'Instalar por Wi-Fi (falla a propósito)'; act = { $devs.Items[1].Selected = $true; $btnInstall.PerformClick() } },
    @{ name = 'Revisar mensaje de la falla'; act = { $t = $log.Text; if ($t -match 'sesión de Apple venció') { Report-Error 'Mensaje falso de sesión vencida' 'prueba' }; if ($t -notmatch 'Operation not permitted') { Report-Error 'No muestra el error real' 'prueba' }; if ($t -notmatch 'se compiló bien; falló el envío por Wi-Fi') { Report-Error 'No dice que compiló bien y falló el Wi-Fi' 'prueba' }; if ($t -match 'no compiló') { Report-Error 'Dice que no compiló en una falla de Wi-Fi' 'prueba' } else { Write-AppLog ('PRUEBA: mensaje = ' + $lblStatus.Text) } } },
    @{ name = 'Instalar la app vieja (no compila a propósito)'; act = { $cmbApp.SelectedIndex = 0; $devs.Items[0].Selected = $true; $btnInstall.PerformClick() } },
    @{ name = 'Revisar mensaje de compilación'; act = { $t = $log.Text; if ($t -notmatch 'no compiló') { Report-Error 'No dice que no compiló' 'prueba' }; if ($t -match 'No se pudo hablar con el iPhone') { Report-Error 'Dice que no pudo hablar con el iPhone en una falla de compilación' 'prueba' }; if ($t -notmatch "cannot find 'foo'") { Report-Error 'No muestra el primer error del compilador' 'prueba' }; $cmbApp.SelectedIndex = 1 } },
    @{ name = 'Instalar por cable'; act = { $devs.Items[0].Selected = $true; $btnInstall.PerformClick() } },
    @{ name = 'Revisar que quedó registrada'; act = { $st = Load-State; if (-not $st.lastInstall -or $st.commit -ne '0123456789abcdef0123456789abcdef01234567') { Report-Error 'No se registró la instalación' 'prueba' } else { Write-AppLog ('PRUEBA: registrada ' + $st.lastInstall) } } },
    @{ name = 'Crear .ipa'; act = { $btnIpa.PerformClick() } },
    @{ name = 'Revisar otra vez'; act = { $btnCheck.PerformClick() } },
    @{ name = 'Volver a app lista'; act = { $cmbModo.SelectedIndex = 0; if (-not (Test-Lista)) { Report-Error 'No volvió al modo app lista' 'prueba' } } },
    @{ name = 'Cambiar de app'; act = { $cmbApp.SelectedIndex = 0; $cmbApp.SelectedIndex = 1 } },
    @{ name = 'Automático prendido'; act = { $chkAuto.Checked = $true; if (-not (Test-AutoTask)) { Report-Error 'No se creó la tarea automática' 'prueba' }; $n = @((Get-ScheduledTask -TaskName $TaskName).Triggers).Count; if ($n -ne 2) { Report-Error "La tarea tiene $n disparadores" 'prueba' } } },
    @{ name = 'Automático apagado'; act = { $chkAuto.Checked = $false; if (Test-AutoTask) { Report-Error 'No se borró la tarea automática' 'prueba' } } },
    @{ name = 'Tamaño 700'; act = { Test-LayoutAt 700 } },
    @{ name = 'Tamaño 480'; act = { Test-LayoutAt 480 } },
    @{ name = 'Tamaño grande'; act = { Test-LayoutAt 940 } }
)
$script:TestIdx = 0
$script:TestWait = 0
$testTimer = New-Object System.Windows.Forms.Timer
$testTimer.Interval = 700
$testTimer.Add_Tick({
    if ($script:Job -or $script:Visible) {
        $script:TestWait++
        if ($script:TestWait -lt 200) { return }
        Report-Error 'Tiempo agotado esperando una tarea' 'prueba'
        $script:Job = $null; $script:Visible = $null
    }
    $script:TestWait = 0
    if ($script:TestIdx -ge $script:TestSteps.Count) {
        $testTimer.Stop()
        Write-AppLog 'PRUEBA: fin'
        Write-AppLog ('PRUEBA: log de la ventana:' + "`n" + $log.Text)
        try { $script:TestListener.Stop() } catch {}
        $form.Close()
        return
    }
    $step = $script:TestSteps[$script:TestIdx]
    $script:TestIdx++
    Write-AppLog ('PRUEBA: ' + $step.name)
    & $step.act
})
$form.Add_Shown({ $testTimer.Start() })
