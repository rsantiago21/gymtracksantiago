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
    @{ name = 'App elegida al abrir'; act = { Write-AppLog ('PRUEBA: app al abrir = ' + (Get-AppChoice)); if ((Get-AppChoice) -ne 'nativo') { Report-Error 'No arrancó en GymTrack nativa' 'prueba' } } },
    @{ name = 'Preparar todo'; act = { $btnPrep.PerformClick() } },
    @{ name = 'Buscar iPhones'; act = { $btnDevs.PerformClick() } },
    @{ name = 'Instalar por Wi-Fi (falla a propósito)'; act = { $devs.Items[1].Selected = $true; $btnInstall.PerformClick() } },
    @{ name = 'Revisar mensaje de la falla'; act = { $t = $log.Text; if ($t -match 'sesión de Apple venció') { Report-Error 'Mensaje falso de sesión vencida' 'prueba' }; if ($t -notmatch 'Operation not permitted') { Report-Error 'No muestra el error real' 'prueba' }; if ($t -notmatch 'se compiló bien; falló el envío por Wi-Fi') { Report-Error 'No dice que compiló bien y falló el Wi-Fi' 'prueba' }; if ($t -match 'no compiló') { Report-Error 'Dice que no compiló en una falla de Wi-Fi' 'prueba' } else { Write-AppLog ('PRUEBA: mensaje = ' + $lblStatus.Text) } } },
    @{ name = 'Instalar la app vieja (no compila a propósito)'; act = { $cmbApp.SelectedIndex = 0; $devs.Items[0].Selected = $true; $btnInstall.PerformClick() } },
    @{ name = 'Revisar mensaje de compilación'; act = { $t = $log.Text; if ($t -notmatch 'no compiló') { Report-Error 'No dice que no compiló' 'prueba' }; if ($t -match 'No se pudo hablar con el iPhone') { Report-Error 'Dice que no pudo hablar con el iPhone en una falla de compilación' 'prueba' }; if ($t -notmatch "cannot find 'foo'") { Report-Error 'No muestra el primer error del compilador' 'prueba' }; $cmbApp.SelectedIndex = 1 } },
    @{ name = 'Instalar por cable'; act = { $devs.Items[0].Selected = $true; $btnInstall.PerformClick() } },
    @{ name = 'Revisar que quedó registrada'; act = { $st = Load-State; if (-not $st.lastInstall -or $st.commit -ne '0123456789abcdef0123456789abcdef01234567') { Report-Error 'No se registró la instalación' 'prueba' } else { Write-AppLog ('PRUEBA: registrada ' + $st.lastInstall) } } },
    @{ name = 'Crear .ipa'; act = { $btnIpa.PerformClick() } },
    @{ name = 'Wi-Fi: primera vez'; act = { $btnWifi.PerformClick() } },
    @{ name = 'Revisar otra vez'; act = { $btnCheck.PerformClick() } },
    @{ name = 'Iniciar sesión Apple de nuevo'; act = { $btnApple.PerformClick() } },
    @{ name = 'Copiar correo'; act = { $txtMail.Text = 'prueba@example.com'; $btnMail.PerformClick() } },
    @{ name = 'Guardar contraseña'; act = { $chkPw.Checked = $true; $txtPw.Text = 'clave-de-prueba'; $btnPwSave.PerformClick(); if ((Get-ApplePasswordPlain) -ne 'clave-de-prueba') { Report-Error 'La contraseña no se guardó o no se lee igual' 'prueba' } } },
    @{ name = 'Olvidar contraseña'; act = { $btnPwForget.PerformClick(); if (Test-ApplePassword) { Report-Error 'No se borró la contraseña' 'prueba' } } },
    @{ name = 'Cambiar de app'; act = { $cmbApp.SelectedIndex = 0; $cmbApp.SelectedIndex = 1 } },
    @{ name = 'Automático prendido'; act = { $chkAuto.Checked = $true; if (-not (Test-AutoTask)) { Report-Error 'No se creó la tarea automática' 'prueba' } } },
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
