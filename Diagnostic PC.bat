@echo off
:: Diagnostic PC - (c) GabiWare. Tous droits reserves.
:: Se lance uniquement a la main, en administrateur : Windows demande
:: l'autorisation, il faut repondre "Oui".
:: Cette fenetre se ferme tout de suite : le logiciel est ouvert directement
:: en administrateur, dans une console invisible (aucune fenetre noire).
set "DPC_F=%~dp0Diagnostic PC\outils\Interface.ps1"
set "DPC_D=%~d0"
if exist "%DPC_F%" goto lancer
echo.
echo   Le dossier "Diagnostic PC" est introuvable a cote de ce fichier.
echo.
echo   Si tu as telecharge un ZIP : clic droit dessus, "Extraire tout",
echo   puis relance ce fichier depuis le dossier extrait.
echo.
pause
exit /b 1
:lancer
start "" conhost.exe --headless powershell.exe -NoProfile -WindowStyle Hidden -Command "Start-Process conhost.exe -Verb RunAs -ArgumentList ('--headless powershell.exe -NoProfile -STA -WindowStyle Hidden -ExecutionPolicy Bypass -File \"' + $env:DPC_F + '\" -UsbDrive ' + $env:DPC_D)"
exit