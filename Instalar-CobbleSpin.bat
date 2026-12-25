@echo off
title CobbleSpin
echo Abrindo o CobbleSpin...
powershell -NoProfile -ExecutionPolicy Bypass -Command "$ErrorActionPreference='Stop'; $ProgressPreference='SilentlyContinue'; [Net.ServicePointManager]::SecurityProtocol=[Net.SecurityProtocolType]::Tls12; $d=Join-Path $env:LOCALAPPDATA 'CobbleSpin'; $f=Join-Path $d 'atualizador.ps1'; New-Item -ItemType Directory -Force -Path $d | Out-Null; if (-not (Test-Path $f)) { try { Invoke-WebRequest -UseBasicParsing -Uri 'https://raw.githubusercontent.com/vidaaal/cobblespin/main/publicado/atualizador.ps1' -OutFile ($f+'.tmp'); Move-Item -Force ($f+'.tmp') $f } catch { Write-Host ('Nao consegui baixar: '+$_.Exception.Message); exit 1 } }; Start-Process -WindowStyle Hidden powershell -ArgumentList ('-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File \"'+$f+'\"')"
if errorlevel 1 pause
