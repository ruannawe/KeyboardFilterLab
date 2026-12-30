@echo off
setlocal EnableExtensions
cd /d "%~dp0"
title Keyboard Filter Laboratory - Desinstalacao

net session >nul 2>&1
if not "%errorlevel%"=="0" (
    echo Solicitando privilegios de administrador...
    powershell.exe -NoProfile -ExecutionPolicy Bypass -Command "Start-Process -FilePath '%~f0' -Verb RunAs"
    exit /b
)

if not exist "desinstalar.ps1" (
    echo ERRO: desinstalar.ps1 nao foi encontrado junto deste script.
    pause
    exit /b 1
)

powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0desinstalar.ps1"
if not "%errorlevel%"=="0" goto FalhaDesinstalacao

echo.
choice /c SN /m "Deseja reiniciar agora? [S/N]"
if errorlevel 2 goto Fim
shutdown.exe /r /t 0
goto Fim

:FalhaDesinstalacao
echo.
echo ERRO: a remocao nao foi concluida.
reg query "HKLM\SYSTEM\CurrentControlSet\Control\Class\{4D36E96B-E325-11CE-BFC1-08002BE10318}" /v UpperFilters
pause
exit /b 1

:Fim
endlocal
