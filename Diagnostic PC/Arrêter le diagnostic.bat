@echo off
:: Diagnostic PC - (c) GabiWare. Tous droits reserves.
:: Arret de secours, si la fenetre du logiciel ne repond plus.
:: Le diagnostic tourne en administrateur : il faut les memes droits pour l'arreter.
set "DPC_S=%~f0"
net session >nul 2>&1
if %errorlevel% neq 0 (
    powershell -NoProfile -WindowStyle Hidden -Command "Start-Process -FilePath $env:DPC_S -Verb RunAs"
    exit /b
)
start "" powershell.exe -NoProfile -STA -WindowStyle Hidden -ExecutionPolicy Bypass -File "%~dp0outils\Arreter.ps1"
exit /b