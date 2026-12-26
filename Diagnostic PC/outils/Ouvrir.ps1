# =====================================================================
#  DIAGNOSTIC PC - ouverture depuis le menu clic droit de Windows
#  © GabiWare · Tous droits réservés
#
#  Lancé avec les droits normaux. N'analyse rien : demande l'autorisation
#  de Windows, puis ouvre le logiciel sur la page choisie.
# =====================================================================
param([string]$Page = '', [string]$Drive = '')
$ui = Join-Path $PSScriptRoot 'Interface.ps1'
if (-not (Test-Path -LiteralPath $ui)) { exit 1 }
$a = '--headless powershell.exe -NoProfile -STA -WindowStyle Hidden -ExecutionPolicy Bypass -File "' + $ui + '" -UsbDrive ' + $PSScriptRoot.Substring(0, 2)
if ($Page -match '^[a-z]{2,12}$') { $a += " -Page $Page" }
if ($Drive -match '^([A-Za-z]):') { $a += " -Drive $($Matches[1]):" }
try { Start-Process conhost.exe -Verb RunAs -ArgumentList $a -ErrorAction Stop; return $true } catch { return $false }   # « Non » à Windows : rien ne se passe
