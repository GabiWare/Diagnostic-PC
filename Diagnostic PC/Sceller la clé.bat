@echo off
chcp 65001 >nul
title Sceller la cle
cd /d "%~dp0"

:: Enregistre l'empreinte de chaque fichier de l'outil (outils\sceau.json).
:: A relancer apres chaque modification de l'outil : sinon le diagnostic
:: signalera la cle comme modifiee.
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0outils\Diagnostic.ps1" -Sceller
pause
exit /b
