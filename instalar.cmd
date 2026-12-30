@echo off
setlocal EnableExtensions
cd /d "%~dp0"
title Keyboard Filter Laboratory - Instalacao

net session >nul 2>&1
if not "%errorlevel%"=="0" (
    echo Solicitando privilegios de administrador...
    powershell.exe -NoProfile -ExecutionPolicy Bypass -Command "Start-Process -FilePath '%~f0' -Verb RunAs"
    exit /b
)

if not exist "KeyboardFilterLab.sys" goto ArquivosAusentes
if not exist "KeyboardFilterLab.inf" goto ArquivosAusentes
if not exist "KeyboardFilterLab.cat" goto ArquivosAusentes
if not exist "instalar.ps1" goto ArquivosAusentes

powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0instalar.ps1"
if not "%errorlevel%"=="0" goto FalhaInstalacao

echo.
choice /c SN /m "Deseja reiniciar agora? [S/N]"
if errorlevel 2 goto Fim
shutdown.exe /r /t 0
goto Fim

:ArquivosAusentes
echo.
echo ERRO: os arquivos do pacote devem permanecer junto deste instalador.
echo Copie a pasta completa do pacote para a maquina de destino.
pause
exit /b 1

:FalhaInstalacao
echo.
echo ERRO: a instalacao nao foi concluida. Nenhuma reinicializacao e necessaria.
pause
exit /b 1

:Fim
endlocal
