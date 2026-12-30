@echo off
rem GymTrack para iPhone: abre la ventana del instalador.
rem Windows va a pedir permiso de administrador (para el puente USB del iPhone).
powershell.exe -NoProfile -ExecutionPolicy Bypass -STA -File "%~dp0GymTrackInstalador.ps1"
