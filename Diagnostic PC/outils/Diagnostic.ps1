# =====================================================================
#  DIAGNOSTIC PC - moteur d'analyse de l'état de santé du PC
#  © GabiWare · Tous droits réservés
#
#  Ce fichier ne s'ouvre pas tout seul : il est lancé par la fenêtre
#  (Interface.ps1), elle-même ouverte à la main, en administrateur,
#  avec « Diagnostic PC.bat ». Aucun lancement automatique.
#  Les parties 1 à 4 ne modifient rien : à la fin, le plan d'action
#  liste ce qui peut être fait, et seules les actions cochées sont faites.
# =====================================================================
param(
    [hashtable]$Ui     = $null,   # canal de communication avec la fenêtre
    [string]$ReportDir = '',      # dossier des rapports (par défaut : Rapports, à côté de l'outil)
    [string]$UsbDrive  = '',      # lettre de la clé USB à analyser, ex. E:
    [switch]$Sceller              # enregistre l'empreinte de la clé (après une modification de l'outil), puis s'arrête
)

$ErrorActionPreference = 'SilentlyContinue'
$ProgressPreference    = 'SilentlyContinue'

$ScriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$Root      = Split-Path -Parent $ScriptDir
$MyPid     = $PID

# ---------------------------------------------------------------------
#  Communication avec la fenêtre (Interface.ps1)
#  Le moteur n'affiche rien lui-même : il envoie des messages à la
#  fenêtre (étapes, progression, journal, plan d'action, résultats).
# ---------------------------------------------------------------------
$Author = 'GabiWare'     # titulaire des droits d'auteur du logiciel
$Version = 'v6.01'
$script:G = @{ Chk = '✓' }

# --- Arrêt demandé par la fenêtre : le moteur s'arrête à la prochaine étape et rend ses résultats ---
$script:Cancelled = $false; $script:CancelPart = 0; $script:InPlan = $false
function Test-Cancel { if ($Ui -and $Ui.Cancel) { throw 'DIAG_ANNULE' } }
# Partie n terminée (pas annulée avant sa fin)
function Done([int]$n) { return ((-not $script:Cancelled) -or ($script:CancelPart -gt $n)) }

# --- Erreur imprévue dans un contrôle : l'étape est marquée « échec », le diagnostic continue ---
$script:StepErrors  = New-Object System.Collections.ArrayList
$script:FailedSteps = @{}
function Register-StepError($err, [switch]$Results) {
    $msg  = ([string]$err.Exception.Message).Trim().TrimEnd('.')
    $line = $err.InvocationInfo.ScriptLineNumber
    $step = 'Préparation des résultats'
    if (-not $Results) {
        $step = "Partie $($script:PartNo)"
        if ($script:Cur -ge 0 -and $script:Cur -lt $script:StepNames.Count) { $step = [string]$script:StepNames[$script:Cur] }
        if ($script:Cur -ge 0) { $script:FailedSteps["$($script:PartNo)|$($script:Cur)"] = $true; Draw-Step $script:Cur 'fail' 100 }
    }
    [void]$script:StepErrors.Add([pscustomobject]@{ Etape = $step; Message = $msg; Ligne = $line })
    Send-Ui 'activity' ''
    Write-Host ("× Erreur pendant « $step » (ligne $line) : $msg. Le diagnostic continue.") -ForegroundColor Red
}

# Étape désactivée dans l'onglet « Paramètres » de la fenêtre
function Test-Off([string]$k) { return [bool]($Ui -and $Ui.Opt -and $Ui.Opt[$k] -eq $false) }
$OffTxt = 'désactivé dans les paramètres'

function Send-Ui([string]$type, $data) {
    if ($Ui) { $Ui.Queue.Enqueue([pscustomobject]@{ T = $type; D = $data }) }
}

# Write-Host : en mode fenêtre, chaque ligne part dans le journal de la fenêtre.
# Pendant le résumé final ($script:SumMode), une ligne « libellé » suivie d'une
# valeur devient une ligne du tableau récapitulatif.
$script:LogBuf = ''; $script:LogCol = ''; $script:SumMode = $false
$script:SumLabel = ''; $script:SumRows = New-Object Collections.ArrayList
function Write-Host {
    param([Parameter(Position = 0)][object]$Object = '', [switch]$NoNewline, [object]$Separator,
          [ConsoleColor]$ForegroundColor, [ConsoleColor]$BackgroundColor)
    if (-not $Ui) { Microsoft.PowerShell.Utility\Write-Host @PSBoundParameters; return }
    $txt = [string]$Object
    $col = ''; if ($PSBoundParameters.ContainsKey('ForegroundColor')) { $col = [string]$ForegroundColor }
    if ($script:SumMode) {
        if ($NoNewline) { $script:SumLabel = $txt.Trim(); return }
        $v = $txt.Trim(); if (-not $v) { return }
        if ($script:SumLabel) {
            [void]$script:SumRows.Add([pscustomobject]@{ Label = $script:SumLabel; Value = $v; Color = $col })
            $script:SumLabel = ''
        } elseif ($script:SumRows.Count) {
            $last = $script:SumRows[$script:SumRows.Count - 1]; $last.Value += ' · ' + $v
        }
        return
    }
    $script:LogBuf += $txt
    if ($col -and $col -ne 'DarkGray' -and $col -ne 'DarkGreen') { $script:LogCol = $col }
    elseif ($col -and -not $script:LogCol) { $script:LogCol = $col }
    if ($NoNewline) { return }
    $line = ($script:LogBuf -replace '[│║═─┌┐└┘╭╮╰╯]', ' ').Trim()
    if ($line) { Send-Ui 'log' ([pscustomobject]@{ Text = $line; Color = $script:LogCol }) }
    $script:LogBuf = ''; $script:LogCol = ''
}
# Fonctions d'affichage de l'ancienne console : simples lignes de journal désormais
function Write-Gap([string]$text, [string]$color = 'DarkGreen') { Write-Host $text -ForegroundColor $color }
function Write-Center([string]$text, [string]$color = 'Green') { Write-Host $text -ForegroundColor $color }
# Message important d'une étape : affiché en évidence dans la fenêtre
function Show-ResultBox([string]$text, [string]$color) {
    Send-Ui 'result' ([pscustomobject]@{ Text = $text.Trim(); Color = $color })
    Write-Host $text -ForegroundColor $color
}
# Petites pauses de lecture de l'ancienne console : inutiles dans la fenêtre
function Wait-Seconds([double]$s) { Test-Cancel; Start-Sleep -Milliseconds 300 }
# Bouton « Arrêter » de la fenêtre
function Test-StopKey { Test-Cancel }

# --- Point de restauration (une seule fois, avant la première modification) ---
$script:RpState = ''
function Ensure-RestorePoint {
    if ($script:RpState) { return }
    Send-Ui 'activity' 'Création d''un point de restauration (sécurité)…'
    Write-Host '> Point de restauration avant les modifications (sécurité)…' -ForegroundColor Green
    try {
        $recent = @(Get-ComputerRestorePoint -ErrorAction SilentlyContinue | Where-Object { $_.ConvertToDateTime($_.CreationTime) -gt (Get-Date).AddHours(-24) })
        if ($recent.Count) {
            Write-Host ($G.Chk + ' Un point de restauration de moins de 24 h existe déjà.') -ForegroundColor Green
            $script:RpState = 'récent'; return
        }
        Enable-ComputerRestore -Drive ($env:SystemDrive + '\') -ErrorAction Stop
        Checkpoint-Computer -Description 'Diagnostic PC - avant modifications' -RestorePointType MODIFY_SETTINGS -ErrorAction Stop
        Write-Host ($G.Chk + ' Point de restauration créé.') -ForegroundColor Green
        $script:RpState = 'créé'
    } catch {
        Write-Host '× Impossible de créer le point de restauration (le diagnostic continue quand même).' -ForegroundColor Yellow
        $script:RpState = 'échec'
    } finally { Send-Ui 'activity' '' }
}
function Fmt-Size([double]$b) {
    if ($b -ge 1GB) { return ('{0:N1} Go' -f ($b / 1GB)) }
    if ($b -ge 1MB) { return ('{0:N0} Mo' -f ($b / 1MB)) }
    return ('{0:N0} Ko' -f ($b / 1KB))
}
function Test-Net {
    try {
        $r = Invoke-WebRequest 'http://www.msftconnecttest.com/connecttest.txt' -UseBasicParsing -TimeoutSec 6 -ErrorAction Stop
        if ($r.Content -match 'Microsoft Connect Test') { return $true }
    } catch {}
    try {
        [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor 3072
        $r = Invoke-WebRequest 'https://1.1.1.1/cdn-cgi/trace' -UseBasicParsing -TimeoutSec 6 -ErrorAction Stop
        return ([string]$r.Content -match '(?m)^h=1\.1\.1\.1')
    } catch { return $false }
}

# --- Étapes de chaque partie, affichées dans la fenêtre avec une barre chacune ---
$HealthSteps = @('Informations système', 'BIOS et carte mère', 'Disques et espace libre', 'Pilotes et matériel', 'Protection et antivirus',
               'Démarrage automatique', 'Tâches planifiées', 'Services', 'Programmes en cours',
               'Réseau et connexions', 'Logiciels installés', 'Plantages et erreurs', 'Matériel et températures',
               'Extensions des navigateurs', 'Vitesse du PC')
$StepNames = $HealthSteps
$script:Cur      = -1
$script:LastDraw = [datetime]::MinValue
$script:Done     = 0
$script:GuardShown = 0
$script:PartNo   = 0
$script:LastStep = @{}

function Draw-Step([int]$i, [string]$state, [int]$pct) {
    # Une étape qui a eu une erreur reste « échec » même si la suite du code la marque terminée
    if ($state -eq 'done' -and $script:FailedSteps.ContainsKey("$($script:PartNo)|$i")) { $state = 'fail' }
    $k = "$i|$state|$pct"
    if ($script:LastStep[$i] -eq $k) { return }
    $script:LastStep[$i] = $k
    Send-Ui 'step' ([pscustomobject]@{ I = $i; State = $state; Pct = $pct })
}
function Draw-Total {
    $n = $StepNames.Count; if ($n -lt 1) { $n = 1 }
    Send-Ui 'total' ([int]($script:Done / $n * 100))
}
function Park {
    # Alerte de la sentinelle : bandeau rouge dans la fenêtre
    if ($script:Guard) {
        $n = 0; try { $n = $script:Guard.Count } catch {}
        if ($n -ne $script:GuardShown) {
            $script:GuardShown = $n
            Send-Ui 'alert' ("ALERTE : $n modification(s) de la clé USB par un programme. Détail dans les résultats.")
        }
    }
}
function Init-Steps { Draw-Total; Park }
function Step {
    Test-Cancel
    if ($script:Cur -ge 0) {
        Draw-Step $script:Cur 'done' 100
        $script:Done++
        Draw-Total
    }
    $script:Cur++
    if ($script:Cur -lt $StepNames.Count) { Draw-Step $script:Cur 'run' 0 }
    Park
}
function Finish-Steps {
    if ($script:Cur -ge 0 -and $script:Cur -lt $StepNames.Count) {
        Draw-Step $script:Cur 'done' 100
        $script:Done++
        Draw-Total
    }
    Park
}
# Nouvelle partie : la fenêtre affiche son titre et la liste de ses étapes
function Start-Phase([string]$title, [string[]]$names) {
    Test-Cancel
    $script:StepNames = $names
    $script:Cur = -1; $script:Done = 0; $script:LastStep = @{}
    $script:PartNo++
    $t = $title -replace '^PARTIE\s+\d+\s*/\s*\d+\s*·\s*', ''
    Send-Ui 'phase' ([pscustomobject]@{ No = $script:PartNo; Title = $t; Names = @($names) })
    Write-Host ('── ' + $t + ' ──') -ForegroundColor Green
    Init-Steps
}
# Attente d'une tâche longue : son nom s'affiche sous les étapes, avec le temps écoulé
function Wait-Spin($job, [string]$label) {
    Send-Ui 'activity' $label
    while ($job.State -eq 'Running') {
        if ($Ui -and $Ui.Cancel) { try { Stop-Job $job -ErrorAction SilentlyContinue } catch {}; Send-Ui 'activity' ''; Test-Cancel }
        Start-Sleep -Milliseconds 300
    }
    Send-Ui 'activity' ''
}
# Fait avancer la barre de l'étape en cours : Prog 40  ou  Prog <fait> <total>
function Prog([int]$a, [int]$b = 0) {
    Test-Cancel
    if ($script:Cur -lt 0 -or $script:Cur -ge $StepNames.Count) { return }
    if ($b -gt 0) {
        if (((Get-Date) - $script:LastDraw).TotalMilliseconds -lt 150) { return }
        $pct = [int]($a / $b * 100)
    } else { $pct = $a }
    if ($pct -gt 99) { $pct = 99 }
    if ($pct -lt 0)  { $pct = 0 }
    $script:LastDraw = Get-Date
    Draw-Step $script:Cur 'run' $pct
    Park
}

# ---------------------------------------------------------------------
#  Structure du rapport
# ---------------------------------------------------------------------
$Sections = New-Object System.Collections.ArrayList
$LvlRank  = @{ 'Critique' = 0; 'Attention' = 1; 'Info' = 2; 'OK' = 3 }

function New-Section($id, $title, $icon) {
    $s = [pscustomobject]@{
        Id = $id; Title = $title; Icon = $icon
        Points = (New-Object System.Collections.ArrayList)
        Items  = (New-Object System.Collections.ArrayList)   # notes, tableaux et listes affichés dans les résultats
    }
    [void]$Sections.Add($s)
    return $s
}
# $links : boutons d'accès rapide propres à ce point (objets Text, Url)
function Add-Point($s, $lvl, $title, $detail, $advice, $links = $null) {
    [void]$s.Points.Add([pscustomobject]@{
        Niveau = $lvl; Titre = $title; Detail = $detail; Conseil = $advice; Section = $s.Title; Liens = @($links | Where-Object { $_ }) })
}
# Ajoute un élément aux résultats d'une section : un tableau ou une liste (objets),
# ou une note (texte ; les anciennes balises éventuelles sont retirées)
function Add-Html($s, $h) {
    if ($null -eq $h) { return }
    if ($h -is [string]) {
        $t = [System.Net.WebUtility]::HtmlDecode(($h -replace '<[^>]+>', ' ')) -replace '\s+', ' '
        $t = $t.Trim(); if ($t) { [void]$s.Items.Add([pscustomobject]@{ Kind = 'note'; Text = $t }) }
    } else { [void]$s.Items.Add($h) }
}
# Ancien encodage HTML : le texte est désormais gardé tel quel
function E($x) { if ($null -eq $x) { return '' }; return [string]$x }
function Get-Table($rows, [string[]]$cols, [string]$title = '') {
    $rows = @($rows | Where-Object { $_ })
    if ($cols -contains 'Niveau') { $rows = @($rows | Sort-Object { $LvlRank[[string]$_.Niveau] }) }
    $data = New-Object Collections.ArrayList
    foreach ($r in $rows) { [void]$data.Add([string[]]@(foreach ($c in $cols) { [string]$r.$c })) }
    return [pscustomobject]@{ Kind = 'table'; Title = $title; Cols = [string[]]$cols; Rows = $data }
}
function Get-KV($pairs) {
    $data = New-Object Collections.ArrayList
    foreach ($p in $pairs) { [void]$data.Add([string[]]@([string]$p[0], [string]$p[1])) }
    return [pscustomobject]@{ Kind = 'kv'; Pairs = $data }
}
# Liste de liens (ex. recherche de pilotes dans le catalogue officiel Microsoft)
function Get-Links([string]$title, $links) {
    return [pscustomobject]@{ Kind = 'links'; Title = $title; Links = @($links) }
}
function Get-Names($rows, $lvl) {
    $n = @($rows | Where-Object { $_.Niveau -eq $lvl } | Select-Object -ExpandProperty Nom -First 6)
    $t = @($rows | Where-Object { $_.Niveau -eq $lvl }).Count
    $s = ($n -join ', ')
    if ($t -gt $n.Count) { $s += " (+$($t - $n.Count) autres)" }
    return $s
}
# Bouton « où est ce fichier » pour les programmes d'un tableau (hors Windows)
function Get-FileLinks($rows, $lvl) {
    $seen = @{}
    foreach ($r in @($rows | Where-Object { $_.Niveau -eq $lvl })) {
        $f = [string]$r.Fichier; if (-not $f) { $f = [string](Get-ExePath ([string]$r.Commande)) }
        $f = $f -replace '^\\\\\?\\', ''; if (-not $f -or $seen[$f] -or $seen.Count -ge 3) { continue }
        if ($f.StartsWith("$env:windir\", [StringComparison]::OrdinalIgnoreCase) -or -not (Test-Path -LiteralPath $f -PathType Leaf)) { continue }
        $seen[$f] = $true; [pscustomobject]@{ Text = "Voir le fichier : $($r.Nom)"; Url = "dossier:$f" }
    }
}
# Un logiciel de contrôle à distance (TeamViewer, AnyDesk…) ne compte qu'une fois dans la note, même s'il apparaît dans plusieurs parties
$script:RemoteSeen = @{}
function Merge-Remote($rows, $s) {
    foreach ($r in @($rows)) {
        if (-not $r -or $r.Niveau -ne 'Attention' -or [string]$r.Raison -notmatch '^(Logiciel de contrôle|Contrôle) à distance' -or [string]$r.Raison -match ' · ') { continue }
        if ("$($r.Nom) $($r.Fichier) $($r.Commande)" -notmatch $RemotePattern) { continue }
        $k = $Matches[0].ToLower(); $o = $script:RemoteSeen[$k]
        if ($o -and $o -ne $s.Title) { $r.Niveau = 'Info'; $r.Raison = "Contrôle à distance : déjà compté dans « $o »" } else { $script:RemoteSeen[$k] = $s.Title }
    }
}
function Add-TablePoints($s, $rows, $what, $adviceCrit, $adviceWarn) {
    $c = @($rows | Where-Object { $_.Niveau -eq 'Critique' }).Count
    $a = @($rows | Where-Object { $_.Niveau -eq 'Attention' }).Count
    if ($c) { Add-Point $s 'Critique'  "$c $what très suspect(s)" (Get-Names $rows 'Critique') $adviceCrit (Get-FileLinks $rows 'Critique') }
    if ($a) { Add-Point $s 'Attention' "$a $what à vérifier" (Get-Names $rows 'Attention') $adviceWarn (Get-FileLinks $rows 'Attention') }
}

# ---------------------------------------------------------------------
#  Outils d'analyse des fichiers
# ---------------------------------------------------------------------
$SigCache = @{}
$script:Unread = New-Object System.Collections.ArrayList   # programmes que Windows ne laisse pas lire : à regarder à la main
function Get-Sig($path) {
    if (-not $path) { return [pscustomobject]@{ Statut = 'Introuvable'; Editeur = '' } }
    $k = $path.ToLower()
    if ($SigCache.ContainsKey($k)) { return $SigCache[$k] }
    if (-not (Test-Path -LiteralPath $path -PathType Leaf)) {
        $o = [pscustomobject]@{ Statut = 'Introuvable'; Editeur = '' }
    } else {
        $s = $null; try { $s = Get-AuthenticodeSignature -LiteralPath $path -ErrorAction Stop } catch {}
        if (-not $s) {
            # Raccourci d'une application du Microsoft Store : Windows ne laisse lire ce type de fichier à personne
            $al = $false; try { $al = $path -match '(?i)\\Microsoft\\WindowsApps\\' -and ([IO.File]::GetAttributes($path) -band [IO.FileAttributes]::ReparsePoint) } catch {}
            if ($al) { $o = [pscustomobject]@{ Statut = 'Signé'; Editeur = 'Microsoft Store' } }
            else { $o = [pscustomobject]@{ Statut = 'Illisible'; Editeur = '' }; [void]$script:Unread.Add([string]$path) }
            $SigCache[$k] = $o; return $o
        }
        $st = switch ([string]$s.Status) {
            'Valid'                  { 'Signé' }
            'NotSigned'              { 'Non signé' }
            'HashMismatch'           { 'Signature falsifiée' }
            'NotSupportedFileFormat' { 'Script' }
            default                  { 'Signature non approuvée' }
        }
        $signer = ''
        if ($s.SignerCertificate) {
            $m = [regex]::Match($s.SignerCertificate.Subject, 'CN="?([^,"]+)')
            if ($m.Success) { $signer = $m.Groups[1].Value }
        }
        $o = [pscustomobject]@{ Statut = $st; Editeur = $signer }
    }
    $SigCache[$k] = $o
    return $o
}

function Get-ExePath([string]$cmd) {
    if ([string]::IsNullOrWhiteSpace($cmd)) { return $null }
    $c = [Environment]::ExpandEnvironmentVariables($cmd.Trim())
    if ($c.StartsWith('"')) { $p = $c.Substring(1).Split('"')[0] }
    else {
        $m = [regex]::Match($c, '^(.+?\.(exe|com|bat|cmd|vbs|vbe|js|jse|wsf|ps1|scr|dll|msi|hta|pif|lnk))(\s|,|$)', 'IgnoreCase')
        if ($m.Success) { $p = $m.Groups[1].Value } else { $p = $c.Split(' ')[0] }
    }
    if ($p.StartsWith('\??\')) { $p = $p.Substring(4) }
    if ($p -match '^\\SystemRoot\\') { $p = $p -replace '^\\SystemRoot', $env:windir }
    if ($p -match '^(?i)system32\\') { $p = Join-Path $env:windir $p }
    if ($p -notmatch '\\') {
        $w = Get-Command $p -CommandType Application | Select-Object -First 1
        if ($w) { $p = $w.Source }
    }
    return $p
}

$SuspCmdHigh = '(?i)(powershell|pwsh).*\s-(e|ec|en|enc|enco|encodedcommand)\s+[A-Za-z0-9+/=]{20,}|frombase64string|downloadstring|downloadfile|downloaddata|net\.webclient|invoke-webrequest|\biwr\s+http|invoke-expression|\biex\s*\(|mshta(\.exe)?\W+(http|javascript|vbscript)|regsvr32.+/i:\s*http|certutil.+-urlcache|bitsadmin.+/transfer|curl(\.exe)?\s.+\|\s*(cmd|powershell)'
$SuspCmdLow  = '(?i)-w(indowstyle)?\s+h(idden)?\b|(wscript|cscript)(\.exe)?.+\\(appdata|temp|users\\public)\\'
$SuspPath    = '(?i)\\AppData\\Local\\Temp\\|\\Windows\\Temp\\|\\Users\\Public\\|\\ProgramData\\[^\\]+\.(exe|dll|scr|vbs|js|bat|cmd|ps1)$|\\AppData\\Roaming\\[^\\]+\.(exe|dll|scr|vbs|js|bat|cmd|ps1)$|\\AppData\\Local\\[^\\]+\.(exe|scr|vbs|js|bat|cmd|ps1)$|\\Downloads\\|\\Téléchargements\\|\\\$Recycle\.Bin\\|\\Windows\\(Fonts|Debug|Help|Tasks)\\'
$CrackPattern  = '(?i)kmspico|kms\s?auto|autokms|kms_vl|kms\s?tools|kmsauto|\bcrack|keygen|activator|hwid.?gen|patcher'
$PupPattern    = '(?i)webcompanion|web companion|driver booster|driver easy|drivermax|driver support|driverpack|pc optimizer|reimage|restoro|fortect|bytefence|onelaunch|wave browser|webnavigator|shift browser|segurazo|santivirus|advanced systemcare|search protect|conduit|babylon|ask toolbar|yontoo|smart pc fixer|totalav|total av|webadvisor|cleanmypc|systweak|advanced pc cleaner|speedupmypc|slimcleaner|iobit|pc app store|mypc backup|pc accelerate|winzip driver|avg tuneup|norton utilities|outbyte|auslogics'
$RemotePattern = '(?i)anydesk|teamviewer|rustdesk|ultraviewer|screenconnect|connectwise|atera|splashtop|supremo|remote ?utilities|ammyy|dwservice|dwagent|getscreen|aeroadmin|netsupport|radmin|logmein|tightvnc|ultravnc|realvnc|quickassist'

# Programme d'une application du Store dont le paquet est signé par Microsoft (Store ou système)
$script:StorePkgs = $null
function Test-StoreApp([string]$path) {
    if ($path -notmatch '(?i)\\(Program Files\\WindowsApps|Windows\\SystemApps)\\([^\\]+)\\') { return $false }
    $folder = $Matches[2]
    if ($null -eq $script:StorePkgs) {
        $script:StorePkgs = @{}
        try { foreach ($p in (Get-AppxPackage -AllUsers -ErrorAction Stop)) { if ($p.InstallLocation) { $script:StorePkgs[(Split-Path -Leaf $p.InstallLocation)] = [string]$p.SignatureKind } } } catch {}
        if (-not $script:StorePkgs.Count) { try { foreach ($p in (Get-AppxPackage -ErrorAction Stop)) { if ($p.InstallLocation) { $script:StorePkgs[(Split-Path -Leaf $p.InstallLocation)] = [string]$p.SignatureKind } } } catch {} }
    }
    $kind = $script:StorePkgs[$folder]
    return ($kind -in 'Store', 'System')
}
function Test-Item($path, $cmdline) {
    $reasons = New-Object System.Collections.ArrayList
    $lvl = 'OK'
    function Up($l) { if ($LvlRank[$l] -lt $LvlRank[$script:tmpLvl]) { $script:tmpLvl = $l } }
    $script:tmpLvl = 'OK'
    if ($cmdline) {
        if ($cmdline -match $SuspCmdHigh) { [void]$reasons.Add('Commande cachée ou qui télécharge quelque chose'); Up 'Critique' }
        elseif ($cmdline -match $SuspCmdLow) { [void]$reasons.Add('Se lance de façon invisible'); Up 'Attention' }
    }
    $sig = $null
    # Windows écrit parfois le chemin sous la forme « \\?\C:\... » : c'est le même fichier
    if ($path) { $path = $path -replace '^\\\\\?\\', '' }
    if ($path) {
        $sig  = Get-Sig $path
        # Applications du Microsoft Store : signées par le Store (paquet), pas fichier par fichier
        if ($sig.Statut -eq 'Non signé' -and (Test-StoreApp $path)) { $sig = [pscustomobject]@{ Statut = 'Signé'; Editeur = 'Microsoft Store' } }
        $name = @($path -split '[\\/]')[-1]
        switch ($sig.Statut) {
            'Illisible'               { [void]$reasons.Add('Windows ne laisse pas lire ce fichier : non vérifié'); Up 'Info' }
            'Introuvable'             { [void]$reasons.Add('Fichier introuvable (reste d''un programme supprimé ?)'); Up 'Info' }
            'Signature falsifiée'     { [void]$reasons.Add('Signature numérique falsifiée'); Up 'Critique' }
            'Signature non approuvée' { [void]$reasons.Add('Signature non reconnue'); Up 'Attention' }
            'Non signé'               { [void]$reasons.Add('Programme sans signature d''éditeur'); Up 'Attention' }
            'Script'                  { [void]$reasons.Add('Script'); Up 'Attention' }
        }
        if ($path -match $SuspPath) {
            [void]$reasons.Add('Emplacement inhabituel pour un programme')
            if ($sig.Statut -eq 'Signé') { Up 'Attention' } else { Up 'Critique' }
        }
        if ($name -match $CrackPattern) { [void]$reasons.Add('Ressemble à un crack / activateur illégal'); Up 'Critique' }
        elseif ($name -match $RemotePattern) { [void]$reasons.Add('Logiciel de contrôle à distance'); Up 'Attention' }
        # Faux fichiers système : nom de Windows mais ailleurs que dans Windows
        if ($name -match '^(?i)(svchost|lsass|csrss|winlogon|services|smss|explorer|rundll32|conhost|dllhost|taskhostw|spoolsv)\.exe$' -and
            $path -notmatch ('^(?i)' + [regex]::Escape($env:windir) + '\\')) {
            [void]$reasons.Add('Imite un fichier de Windows mais n''est pas au bon endroit'); Up 'Critique'
        }
    }
    $ed = ''
    if ($sig) { $ed = $sig.Editeur }
    return [pscustomobject]@{ Niveau = $script:tmpLvl; Raison = ($reasons -join ' · '); Editeur = $ed }
}

# =====================================================================
#  DÉBUT
# =====================================================================
# --- Le moteur se lance depuis la fenêtre (ou en mode « Sceller la clé ») ---
if (-not $Ui -and -not $Sceller) {
    Microsoft.PowerShell.Utility\Write-Host 'Pour lancer le diagnostic, double-cliquez sur « Diagnostic PC.bat ».' -ForegroundColor Yellow
    exit 1
}

# --- Droits administrateur obligatoires ---
$IsAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
if (-not $IsAdmin -and -not $Sceller) {
    Send-Ui 'fatal' 'Le diagnostic a besoin des droits administrateur. Fermez cette fenêtre, puis double-cliquez sur « Diagnostic PC.bat » et répondez « Oui ».'
    return
}

# --- Économie de ressources : priorité basse pour le diagnostic ET tout ce qu'il lance
#     (Windows la transmet aux analyses, à winget, sfc, DISM…). Le PC reste fluide ;
#     le diagnostic prend simplement un peu plus de temps si tu utilises le PC en même temps. ---
if (-not $Sceller) {
    try { [Diagnostics.Process]::GetCurrentProcess().PriorityClass = 'BelowNormal' } catch {}
}

# --- Historique des notes de ce PC ---
$repDir = Join-Path $Root 'Rapports'
if ($ReportDir) { $repDir = $ReportDir }
$HistFile = Join-Path $repDir ('Historique\' + $env:COMPUTERNAME + '.json')
$PcName   = $env:COMPUTERNAME   # connu dès le début : le rapport est bien nommé même si on arrête en partie 1

# Personne réellement connectée au PC. Si l'outil a été lancé avec le mot de passe d'un AUTRE compte administrateur,
# c'est quand même le profil de la personne connectée qui est analysé (Bureau, Téléchargements, navigateurs, registre…).
$UserName = $env:USERNAME; $UserProfile = $env:USERPROFILE; $UserAppData = $env:APPDATA; $UserLocal = $env:LOCALAPPDATA
$UserTemp = $env:TEMP; $UserHKCU = 'HKCU:'; $UserSid = ''; $OtherUser = $false
try {
    $mySes = (Get-Process -Id $PID).SessionId
    $ex = Get-CimInstance Win32_Process -Filter "Name='explorer.exe'" -ErrorAction Stop | Where-Object { $_.SessionId -eq $mySes } | Select-Object -First 1
    if ($ex) {
        $own = Invoke-CimMethod -InputObject $ex -MethodName GetOwnerSid -ErrorAction Stop
        $UserSid = [string]$own.Sid
        $mySid = [Security.Principal.WindowsIdentity]::GetCurrent().User.Value
        if ($UserSid -and $UserSid -ne $mySid -and (Test-Path -LiteralPath "Registry::HKEY_USERS\$UserSid")) {
            $prof = (Get-ItemProperty -LiteralPath "HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\ProfileList\$UserSid" -ErrorAction Stop).ProfileImagePath
            if ($prof -and (Test-Path -LiteralPath $prof)) {
                $OtherUser = $true
                $UserProfile = $prof; $UserHKCU = "Registry::HKEY_USERS\$UserSid"
                $UserName = ([Security.Principal.SecurityIdentifier]$UserSid).Translate([Security.Principal.NTAccount]).Value.Split('\')[-1]
                $UserAppData = Join-Path $prof 'AppData\Roaming'; $UserLocal = Join-Path $prof 'AppData\Local'; $UserTemp = Join-Path $prof 'AppData\Local\Temp'
            }
        }
    }
} catch {}
# Dossier personnel de cette personne (Bureau, Documents, Téléchargements…), lu dans SON registre
function Get-UserFolder([string]$name) {
    $ids = @{ Desktop = 'Desktop'; MyDocuments = 'Personal'; MyPictures = 'My Pictures'; MyMusic = 'My Music'; MyVideos = 'My Video'; Programs = 'Programs'; Downloads = '{374DE290-123F-4565-9164-39C4925E467B}' }
    if (-not $OtherUser) {
        if ($name -eq 'Downloads') {
            $d = ''; try { $d = (New-Object -ComObject Shell.Application).NameSpace('shell:Downloads').Self.Path } catch {}
            if (-not $d) { $d = Join-Path $UserProfile 'Downloads' }; return $d
        }
        return [Environment]::GetFolderPath($name)
    }
    try {
        $k = Get-Item -LiteralPath "$UserHKCU\Software\Microsoft\Windows\CurrentVersion\Explorer\User Shell Folders" -ErrorAction Stop
        $v = [string]$k.GetValue($ids[$name], '', 'DoNotExpandEnvironmentNames')
        if ($v) { return ($v -replace '(?i)%USERPROFILE%', $UserProfile) }
    } catch {}
    $def = @{ Desktop = 'Desktop'; MyDocuments = 'Documents'; MyPictures = 'Pictures'; MyMusic = 'Music'; MyVideos = 'Videos'; Programs = 'AppData\Roaming\Microsoft\Windows\Start Menu\Programs'; Downloads = 'Downloads' }
    return (Join-Path $UserProfile $def[$name])
}
$History = @()
try { $History = @((Get-Content -LiteralPath $HistFile -Raw -ErrorAction Stop | ConvertFrom-Json) | ForEach-Object { $_ }) } catch {}
$script:LastRun = $History | Select-Object -Last 1
# Les évènements (plantages, erreurs, menaces traitées) sont comptés depuis le diagnostic précédent :
# ce qui a déjà été signalé reste visible en information, mais ne refait plus baisser la note
$RunStart = Get-Date; $SinceRun = $null
if ($script:LastRun) {
    try { $SinceRun = [datetime]$(if ($script:LastRun.Debut) { $script:LastRun.Debut } else { $script:LastRun.Date }) } catch {}
    if ($SinceRun -and $SinceRun -gt $RunStart) { $SinceRun = $null }
}
function Test-NewEvent($d) { return [bool](-not $SinceRun -or ($d -and [datetime]$d -gt $SinceRun)) }
function Get-SinceText([int]$days) {
    if ($SinceRun -and $SinceRun -gt $RunStart.AddDays(-$days)) { return "depuis le diagnostic du $($SinceRun.ToString('dd/MM à HH:mm'))" }
    return "ces $days derniers jours"
}

# =====================================================================
#  PROTECTION DE LA CLÉ USB
#  1. Sceau : empreinte SHA-256 de chaque fichier, enregistrée sur la clé
#     par « Sceller la clé.bat » (à relancer après chaque modification).
#  2. Contrôle au lancement : fichiers modifiés, ajoutés ou supprimés,
#     signes de virus de clé USB à la racine.
#  3. Sentinelle : pendant toute l'analyse, la moindre écriture sur la clé
#     (hors dossier Rapports) déclenche une alerte immédiate.
# =====================================================================
function Get-KeySeal([string]$toolRoot) {
    $h = [ordered]@{}
    $base = $toolRoot.TrimEnd('\')
    $list = @(Get-ChildItem -LiteralPath ($base + '\') -Recurse -File -Force -ErrorAction SilentlyContinue | ForEach-Object {
        $rel = $_.FullName.Substring($base.Length + 1)
        if ($rel -notmatch '^(?i)(Rapports\\|System Volume Information\\|\$RECYCLE\.BIN\\)' -and $rel -ine 'outils\sceau.json') { $rel }
    })
    # « racine » = le dossier qui contient l'outil (la racine de la clé, ou DIAG DRIVE sur le PC)
    $drv = (Split-Path -Parent $base).TrimEnd('\') + '\'
    if ($base.Length -gt $drv.TrimEnd('\').Length) {
        # Le lanceur « Diagnostic PC.bat » est à la racine : il est scellé comme le reste de l'outil
        foreach ($rf in 'Diagnostic PC.bat', 'autorun.inf') { if (Test-Path -LiteralPath ($drv + $rf) -PathType Leaf) { $list += ('[racine]\' + $rf) } }
    }
    $arr = [string[]]$list; [Array]::Sort($arr, [StringComparer]::OrdinalIgnoreCase)
    foreach ($rel in $arr) {
        $full = if ($rel -like '`[racine`]\*') { $drv + $rel.Substring(9) } else { Join-Path $base $rel }
        try { $h[$rel] = (Get-FileHash -LiteralPath $full -Algorithm SHA256 -ErrorAction Stop).Hash } catch { $h[$rel] = 'illisible' }
    }
    return $h
}
function Get-SealPrint($h) {
    $keys = [string[]]@($h.Keys); [Array]::Sort($keys, [StringComparer]::OrdinalIgnoreCase)
    $txt = ($keys | ForEach-Object { $_.ToLowerInvariant() + '=' + $h[$_] }) -join "`n"
    $sha = [Security.Cryptography.SHA256]::Create().ComputeHash([Text.Encoding]::UTF8.GetBytes($txt))
    $hex = -join ($sha[0..3] | ForEach-Object { $_.ToString('X2') })
    return ($hex.Substring(0, 4) + '-' + $hex.Substring(4, 4))
}

# --- Mode « Sceller la clé » : enregistre l'empreinte de chaque fichier de l'outil, puis s'arrête ---
if ($Sceller) {
    $h     = Get-KeySeal $Root
    $print = Get-SealPrint $h
    $seal  = [ordered]@{ Version = $Version; Date = (Get-Date).ToString('s'); Empreinte = $print; Fichiers = $h }
    ConvertTo-Json -InputObject $seal -Depth 3 | Set-Content -LiteralPath (Join-Path $ScriptDir 'sceau.json') -Encoding UTF8
    Write-Host ''
    Write-Host ('    Clé scellée : ' + $h.Count + ' fichiers enregistrés.') -ForegroundColor Green
    Write-Host ('    Empreinte de la clé : ' + $print + '   (retenez-la : elle s''affiche à chaque diagnostic)') -ForegroundColor Green
    Write-Host ''
    exit
}

# Sentinelle : surveille la clé dans un fil PowerShell séparé et renvoie un objet
# avec .Count, .Snapshot() et .Stop(). $NoPopup sert aux tests.
function New-KeyGuard([string]$driveRoot, [string]$reportsDir, [switch]$NoPopup) {
    try {
        $events = [Collections.ArrayList]::Synchronized((New-Object Collections.ArrayList))
        $rs = [runspacefactory]::CreateRunspace()
        $rs.ApartmentState = 'STA'; $rs.ThreadOptions = 'ReuseThread'; $rs.Open()
        $ps = [powershell]::Create(); $ps.Runspace = $rs
        [void]$ps.AddScript({
            param($root, $ignore, $events, $noPopup)
            $exe = @('.exe', '.dll', '.scr', '.com', '.bat', '.cmd', '.vbs', '.vbe', '.js', '.jse', '.wsf', '.ps1', '.lnk', '.pif', '.hta', '.inf', '.msi', '.jar')
            $w = New-Object IO.FileSystemWatcher $root
            $w.IncludeSubdirectories = $true
            $w.InternalBufferSize = 65536
            $w.NotifyFilter = [IO.NotifyFilters]'FileName, DirectoryName, LastWrite, Size, Attributes'
            foreach ($n in 'Created', 'Changed', 'Deleted', 'Renamed', 'Error') {
                Register-ObjectEvent -InputObject $w -EventName $n -SourceIdentifier ('Garde' + $n) | Out-Null
            }
            $w.EnableRaisingEvents = $true
            $last = [datetime]::MinValue
            while ($true) {
                $e = Wait-Event -Timeout 1
                if (-not $e) { continue }
                Remove-Event -EventIdentifier $e.EventIdentifier
                $a = $e.SourceEventArgs
                switch ($e.SourceIdentifier) {
                    'GardeCreated' { $kind = 'Créé';     $text = $a.FullPath; $path = $a.FullPath }
                    'GardeChanged' { $kind = 'Modifié';  $text = $a.FullPath; $path = $a.FullPath }
                    'GardeDeleted' { $kind = 'Supprimé'; $text = $a.FullPath; $path = $a.FullPath }
                    'GardeRenamed' { $kind = 'Renommé';  $text = $a.OldFullPath + ' -> ' + $a.FullPath; $path = $a.FullPath }
                    default        { $kind = 'Alerte';   $text = 'trop de modifications d''un coup (surveillance débordée)'; $path = '' }
                }
                if ($path -match '(?i)System Volume Information') { continue }
                $isExe = $exe -contains ([IO.Path]::GetExtension($path).ToLowerInvariant())
                if ($path -and ($path + '\').StartsWith($ignore, [StringComparison]::OrdinalIgnoreCase) -and -not $isExe) { continue }
                if ($kind -eq 'Modifié' -and [IO.Directory]::Exists($path)) { continue }
                $line = (Get-Date).ToString('HH:mm:ss') + '  ' + $kind + ' : ' + $text
                if ($events.Count -lt 500) { [void]$events.Add($line) }
                if (-not $noPopup -and ((Get-Date) - $last).TotalSeconds -gt 15) {
                    $last = Get-Date
                    # Fenêtre d'alerte dans son propre fil, pour que la surveillance continue pendant qu'elle est ouverte
                    $prs = [runspacefactory]::CreateRunspace(); $prs.ApartmentState = 'STA'; $prs.Open()
                    $pp = [powershell]::Create(); $pp.Runspace = $prs
                    [void]$pp.AddScript({
                        param($l)
                        Add-Type -AssemblyName System.Windows.Forms
                        [Media.SystemSounds]::Hand.Play()
                        [void][Windows.Forms.MessageBox]::Show(("Un programme vient de modifier votre clé USB :`n`n" + $l + "`n`nNe lancez plus rien depuis cette clé et ne la branchez sur aucun autre PC avant de l'avoir vérifiée.`nLe détail complet sera dans les résultats."),
                            'Diagnostic PC - ALERTE CLÉ USB', [Windows.Forms.MessageBoxButtons]::OK, [Windows.Forms.MessageBoxIcon]::Warning,
                            [Windows.Forms.MessageBoxDefaultButton]::Button1, [Windows.Forms.MessageBoxOptions]::DefaultDesktopOnly)
                    }).AddArgument($line)
                    [void]$pp.BeginInvoke()
                }
            }
        }).AddArgument($driveRoot).AddArgument($reportsDir.TrimEnd('\') + '\').AddArgument($events).AddArgument([bool]$NoPopup)
        $handle = $ps.BeginInvoke()
        Start-Sleep -Milliseconds 400
        if ($ps.InvocationStateInfo.State -ne 'Running') { throw 'sentinelle arrêtée' }
        $g = [pscustomobject]@{ Events = $events; Ps = $ps; Rs = $rs; Handle = $handle }
        $g | Add-Member -MemberType ScriptProperty -Name Count -Value { $this.Events.Count }
        $g | Add-Member -MemberType ScriptMethod -Name Snapshot -Value { , @($this.Events.ToArray()) }
        $g | Add-Member -MemberType ScriptMethod -Name Stop -Value { try { $this.Ps.Stop(); $this.Ps.Dispose(); $this.Rs.Close() } catch {} }
        return $g
    } catch { return $null }
}

# Vraie clé USB (ou disque USB, carte SD) ? Un second disque interne n'en est pas une
function Test-UsbDrive([string]$d) {
    if ($d -notmatch '^[A-Za-z]:$' -or $d -eq $env:SystemDrive -or -not (Test-Path -LiteralPath ($d + '\'))) { return $false }
    try { if ((New-Object IO.DriveInfo $d.Substring(0, 1)).DriveType -eq 'Removable') { return $true } } catch {}
    try { return ([string](Get-Partition -DriveLetter $d.Substring(0, 1) -ErrorAction Stop | Get-Disk -ErrorAction Stop).BusType -in 'USB', 'SD', 'MMC') } catch { return $false }
}
$secKey   = New-Section 'key' 'Protection de la clé USB' '🔒'
$KeyRoot  = $Root; if ($ReportDir) { $KeyRoot = Split-Path -Parent $ReportDir }
$KeyDrive = $UsbDrive; if (-not $KeyDrive) { $KeyDrive = [IO.Path]::GetPathRoot($KeyRoot).TrimEnd('\') }
$OnKey    = Test-UsbDrive $KeyDrive
$KeyState = 'non vérifiée'; $KeyPrint = ''; $KeyIssues = @(); $Guard = $null; $Repaired = @()
if ($OnKey) {
    $now      = Get-KeySeal $KeyRoot
    $KeyPrint = Get-SealPrint $now
    $keySeal  = Join-Path $KeyRoot 'outils\sceau.json'
    $refFile = ''; $refWho = ''
    if (Test-Path -LiteralPath $keySeal) { $refFile = $keySeal; $refWho = 'le sceau rangé sur la clé' }
    $ref = $null
    if ($refFile) { try { $ref = (Get-Content -LiteralPath $refFile -Raw -Encoding UTF8 | ConvertFrom-Json) } catch {} }
    $rows = @()
    if ($ref -and $ref.Fichiers) {
        $refH = @{}; foreach ($p in $ref.Fichiers.PSObject.Properties) { $refH[$p.Name] = [string]$p.Value }
        foreach ($k in $refH.Keys) {
            if (-not $now.Contains($k)) { $rows += [pscustomobject]@{ Niveau = 'Critique'; Nom = $k; 'Problème' = 'Fichier supprimé' } }
            elseif ($now[$k] -ne $refH[$k]) { $rows += [pscustomobject]@{ Niveau = 'Critique'; Nom = $k; 'Problème' = 'Fichier modifié' } }
        }
        foreach ($k in $now.Keys) {
            if (-not $refH.ContainsKey($k)) {
                $lv = 'Attention'; if ($k -match '(?i)\.(exe|dll|scr|com|bat|cmd|vbs|vbe|js|jse|wsf|ps1|lnk|pif|hta|inf|msi|jar)$') { $lv = 'Critique' }
                $rows += [pscustomobject]@{ Niveau = $lv; Nom = $k; 'Problème' = 'Fichier ajouté' }
            }
        }
        $KeyState = 'ok'; if ($rows.Count) { $KeyState = 'modifiée' }
    } else { $KeyState = 'sans sceau' }
    # Signes de virus de clé USB à la racine
    $drvRoot = $KeyDrive + '\'
    $baseFull = $KeyRoot.TrimEnd('\')
    foreach ($it in @(Get-ChildItem -LiteralPath $drvRoot -Force -ErrorAction SilentlyContinue)) {
        if ($it.FullName.TrimEnd('\') -ieq $baseFull -or $it.FullName.StartsWith($baseFull + '\', [StringComparison]::OrdinalIgnoreCase)) { continue }
        if ($it.Name -match '^(?i)(System Volume Information|\$RECYCLE\.BIN|autorun\.inf|Diagnostic PC\.bat)$') { continue }   # le lanceur est contrôlé par le sceau
        if ($it.PSIsContainer) {
            if ($it.Attributes -band [IO.FileAttributes]::Hidden) { $rows += [pscustomobject]@{ Niveau = 'Attention'; Nom = $it.Name; 'Problème' = 'Dossier caché à la racine (les virus de clé y cachent souvent vos fichiers)' } }
        } elseif ($it.Extension -match '^(?i)\.(lnk|exe|scr|com|bat|cmd|vbs|vbe|js|jse|wsf|ps1|pif|hta)$') {
            $rows += [pscustomobject]@{ Niveau = 'Critique'; Nom = $it.Name; 'Problème' = 'Raccourci ou programme à la racine (signe classique de virus de clé)' }
        }
    }
    $inf = $drvRoot + 'autorun.inf'
    if (Test-Path -LiteralPath $inf -PathType Leaf) {
        $bad = @(Get-Content -LiteralPath $inf -ErrorAction SilentlyContinue | Where-Object { $_ -match '^\s*(open|shellexecute|shell\\|action|useautoplay)' })
        if ($bad.Count) { $rows += [pscustomobject]@{ Niveau = 'Critique'; Nom = 'autorun.inf'; 'Problème' = 'Détourné pour lancer un programme : ' + ($bad -join ' | ') } }
        else { $rows += [pscustomobject]@{ Niveau = 'Attention'; Nom = 'autorun.inf'; 'Problème' = 'L''outil n''en utilise plus : si ce n''est pas vous qui l''avez ajouté, supprimez-le' } }
    }
    $KeyIssues = $rows
    Add-Html $secKey (Get-KV @(
        ,@('Empreinte actuelle de la clé', $KeyPrint)
        ,@('Empreinte enregistrée', $(if ($ref -and $ref.Empreinte) { "$($ref.Empreinte) (le $(([datetime]$ref.Date).ToString('dd/MM/yyyy')))" } else { 'Aucune' }))
        ,@('Comparée avec', $(if ($refWho) { $refWho } else { 'Rien (clé pas encore scellée)' }))
    ))
    Add-Html $secKey (Get-Table $rows @('Niveau', 'Nom', 'Problème') 'Anomalies trouvées sur la clé au lancement')
    $upd = 'Si c''est vous qui venez de modifier l''outil, lancez « Sceller la clé.bat » pour enregistrer la nouvelle version.'
    $nCritK = @($rows | Where-Object { $_.Niveau -eq 'Critique' }).Count
    if ($nCritK) { Add-Point $secKey 'Critique' "La clé a été modifiée : $nCritK anomalie(s) importante(s)" (Get-Names $rows 'Critique') ('Ne lancez plus rien depuis cette clé et ne la branchez sur aucun autre PC. Faites-la analyser par l''antivirus d''un PC sain, puis remettez l''outil d''origine. ' + $upd) }
    $nWarnK = @($rows | Where-Object { $_.Niveau -eq 'Attention' }).Count
    if ($nWarnK) { Add-Point $secKey 'Attention' "$nWarnK élément(s) inattendu(s) sur la clé" (Get-Names $rows 'Attention') 'Vérifiez que c''est vous qui les avez mis là.' }
    if ($KeyState -eq 'sans sceau') { Add-Point $secKey 'Info' 'Clé pas encore scellée' 'Aucune empreinte de référence n''existe pour vérifier la clé.' 'Lance « Sceller la clé.bat » : il crée le sceau.' }
    elseif (-not $rows.Count) { Add-Point $secKey 'OK' "Clé intacte · empreinte $KeyPrint" "Tous les fichiers correspondent à $refWho." '' }

    # --- Affichage du résultat ---
    Write-Host ''
    if ($nCritK -or $nWarnK) {
        $col = 'Red'; if (-not $nCritK) { $col = 'Yellow' }
        $shown = @($rows | Where-Object { $_.Niveau -ne 'Info' })
        Show-ResultBox ('ALERTE : la clé a été modifiée (' + $shown.Count + ' anomalie(s))') $col
        Write-Host ''
        foreach ($r in ($shown | Select-Object -First 8)) {
            $t = $r.Nom; if ($t.Length -gt 34) { $t = '…' + $t.Substring($t.Length - 33) }
            Write-Host ('    •  ' + $t.PadRight(36)) -NoNewline -ForegroundColor White
            $pb = $r.'Problème'; if ($pb.Length -gt 38) { $pb = $pb.Substring(0, 37) + '…' }
            Write-Host $pb -ForegroundColor $(if ($r.Niveau -eq 'Critique') { 'Red' } else { 'Yellow' })
            Write-Host ''
        }
        Write-Gap '    Conseil : ne lancez plus rien depuis cette clé avant de l''avoir vérifiée.' 'Yellow'
        Send-Ui 'alert' ('ALERTE : la clé USB a été modifiée (' + $shown.Count + ' anomalie(s)). Ne lancez plus rien depuis cette clé avant de l''avoir vérifiée.')
    } elseif ($KeyState -eq 'réparée') {
        Write-Center ($G.Chk + '  Clé réparée  ·  empreinte ' + $KeyPrint) 'Green'
    } elseif ($KeyState -eq 'ok') {
        Write-Center ($G.Chk + '  Clé intacte  ·  empreinte ' + $KeyPrint) 'Green'
    } else {
        Write-Center ('Clé pas encore scellée  ·  empreinte ' + $KeyPrint) 'Yellow'
    }
    Write-Host ''

    # --- Sentinelle : alerte immédiate si un programme écrit sur la clé ---
    #     Surveillance standard de Windows (FileSystemWatcher), dans un fil PowerShell
    #     séparé : aucun code compilé au lancement.
    $Guard = New-KeyGuard ($KeyDrive + '\') $repDir
    if ($Ui) { $Ui.Guard = $Guard }   # pour que le bouton « Arrêter » puisse aussi l'arrêter
    if ($Guard) {
        Write-Center 'Sentinelle activée : toute modification de la clé sera signalée' 'DarkGreen'
    } else {
        Write-Center 'Sentinelle de la clé indisponible sur ce PC' 'Yellow'
        Add-Point $secKey 'Info' 'Surveillance en direct de la clé indisponible' '' ''
    }
    Write-Host ''
    Start-Sleep -Milliseconds 1500
} else {
    Add-Point $secKey 'Info' 'Outil lancé depuis le disque du PC' 'Le contrôle de la clé se fait quand l''outil est lancé depuis la clé USB.' ''
}
$script:GuardShown = 0

# Le deuxième avis antivirus (Safety Scanner) se choisit à la fin, dans le plan d'action
$SSState = 'non demandé'; $SSDetail = ''
$t0 = Get-Date

# Les parties 1 à 5 : un arrêt (bouton « Arrêter ») saute directement aux résultats.
# Le bloc est exécuté dans la même portée (« . { } ») : le « trap » rattrape une erreur imprévue,
# marque l'étape en échec et reprend à l'instruction suivante, au lieu de tout arrêter.
try {
. {
trap {
    if ("$($_.Exception.Message)" -eq 'DIAG_ANNULE') { break }
    Register-StepError $_
    continue
}
# =====================================================================
#  PARTIE 1 : RECHERCHE DE PROGRAMMES MALVEILLANTS (toujours en premier)
# =====================================================================
$secMal = New-Section 'mal' 'Programmes malveillants' '🦠'
$MalState = 'ok'; $MalFound = @(); $activeNow = @()
Start-Phase 'PARTIE 1 / 5   ·   RECHERCHE DE VIRUS ET PROGRAMMES MALVEILLANTS' @('Mise à jour de l''antivirus', 'Analyse de la clé USB', 'Analyse rapide du PC', 'Bilan des menaces')

function Run-MpJob([int]$i, [scriptblock]$sb, $arg, [double]$speed) {
    $script:Cur = $i; Draw-Step $i 'run' 2; Park
    $script:MpScanning = $true; if ($Ui) { $Ui.MpScanning = $true }
    if ($null -ne $arg) { $j = Start-Job -ScriptBlock $sb -ArgumentList $arg } else { $j = Start-Job -ScriptBlock $sb }
    $sw = [Diagnostics.Stopwatch]::StartNew()
    while ($j.State -eq 'Running') {
        Prog ([int][math]::Min(95, 2 + $sw.Elapsed.TotalSeconds * $speed))
        Start-Sleep -Milliseconds 300
    }
    $script:MpScanning = $false; if ($Ui) { $Ui.MpScanning = $false }
    $ok = ($j.State -eq 'Completed')
    Remove-Job $j -Force
    if ($ok) { Draw-Step $i 'done' 100 } else { Draw-Step $i 'fail' 100 }
    $script:Done = $i + 1; Draw-Total; Park
    return $ok
}
function Skip-MpStep([int]$i) { Draw-Step $i 'skip' 0; $script:Done = $i + 1; Draw-Total; Park }

$mpS   = Get-MpComputerStatus
$defOn = ($mpS -and [string]$mpS.AMRunningMode -eq 'Normal')
if (-not $UsbDrive) { $UsbDrive = [IO.Path]::GetPathRoot($Root).TrimEnd('\') }
$usbOk = Test-UsbDrive $UsbDrive
$scanStart = Get-Date

if (Test-Off 'StepVirus') {
    $MalState = 'désactivé'; $defOn = $false
    Skip-MpStep 0; Skip-MpStep 1; Skip-MpStep 2
} elseif ($defOn) {
    [void](Run-MpJob 0 { Update-MpSignature -ErrorAction Stop } $null 4)
    if ($usbOk) { [void](Run-MpJob 1 { param($p) Start-MpScan -ScanType CustomScan -ScanPath $p -ErrorAction Stop } ($UsbDrive + '\') 3) }
    else { Skip-MpStep 1 }
    $quickOk = Run-MpJob 2 { Start-MpScan -ScanType QuickScan -ErrorAction Stop } $null 0.25
    if (-not $quickOk) { $MalState = 'erreur' }

    $thrAll = @(Get-MpThreat)
    $tName = @{}; foreach ($t in $thrAll) { $tName[[string]$t.ThreatID] = $t.ThreatName }
    $MalFound = @(Get-MpThreatDetection | Where-Object { $_.InitialDetectionTime -ge $scanStart.AddMinutes(-2) } | ForEach-Object {
        $nm = $tName[[string]$_.ThreatID]; if (-not $nm) { $nm = "Menace n°$($_.ThreatID)" }
        [pscustomobject]@{ Nom = $nm; Traitee = [bool]$_.ActionSuccess; Fichiers = (($_.Resources | Select-Object -First 2) -join ' ; ') }
    })
    $activeNow = @($thrAll | Where-Object { $_.IsActive })
} else {
    $MalState = 'autre antivirus'
    Skip-MpStep 0; Skip-MpStep 1; Skip-MpStep 2
}

# Étape 4 : bilan
if ($defOn) {
    $script:Cur = 3; Draw-Step 3 'run' 50; Park
    Draw-Step 3 'done' 100; $script:Done = 4; Draw-Total; Park
} else { Skip-MpStep 3 }

# --- Résultat de la recherche ---
if ($MalState -eq 'désactivé') {
    Show-ResultBox 'Recherche de virus désactivée dans les paramètres' 'Yellow'
    Add-Point $secMal 'Info' 'Recherche de virus non faite' 'Elle est désactivée dans l''onglet Paramètres.' 'Réactivez-la dans Paramètres pour une vérification complète.'
}
elseif ($MalState -eq 'autre antivirus') {
    Show-ResultBox 'Un autre antivirus protège ce PC : analyse à faire avec lui' 'Yellow'
    Add-Point $secMal 'Info' 'Analyse non faite par Windows Defender' 'Un autre antivirus est installé et prend le relais.' 'Lancez une analyse depuis votre antivirus.'
}
elseif ($MalFound.Count -eq 0 -and $activeNow.Count -eq 0 -and $SSState -ne 'menace') {
    if ($MalState -eq 'erreur') {
        Show-ResultBox 'L''analyse rapide n''a pas pu se terminer' 'Yellow'
        Add-Point $secMal 'Attention' 'L''analyse antivirus n''a pas pu se terminer' '' 'Lancez-la manuellement : Sécurité Windows → Protection contre les virus → Analyse rapide.'
    } else {
        Show-ResultBox ($G.Chk + '   Aucun programme malveillant trouvé') 'Green'
        $where = 'du PC'; if ($usbOk) { $where = 'de la clé USB et du PC' }
        Add-Point $secMal 'OK' 'Aucun programme malveillant trouvé' "Analyse $where par Windows Defender." ''
    }
    Start-Sleep -Seconds 2
}
else {
    $nBad = @($MalFound | Where-Object { -not $_.Traitee }).Count + $activeNow.Count
    if ($nBad) { Show-ResultBox ('{0} menace(s) trouvée(s) : action nécessaire' -f ($MalFound.Count + $activeNow.Count)) 'Red' }
    elseif ($MalFound.Count) { Show-ResultBox ('{0} menace(s) trouvée(s) et supprimée(s)' -f $MalFound.Count) 'Yellow' }
    else { Show-ResultBox 'Le deuxième avis a trouvé des menaces' 'Yellow' }
    Write-Host ''
    foreach ($m in $MalFound) {
        $nm = $m.Nom; if ($nm.Length -gt 50) { $nm = $nm.Substring(0, 50) }
        Write-Host ('    •  ' + $nm.PadRight(52)) -NoNewline -ForegroundColor White
        if ($m.Traitee) { Write-Host ($G.Chk + ' supprimée') -ForegroundColor Green } else { Write-Host '× NON traitée' -ForegroundColor Red }
        Write-Host ''
    }
    foreach ($a in $activeNow) { Write-Host ('    •  ' + $a.ThreatName + '   × encore active') -ForegroundColor Red; Write-Host '' }
    if ($SSState -eq 'menace') { Write-Host ('    •  Safety Scanner : ' + $SSDetail) -ForegroundColor Yellow; Write-Host '' }
    if ($nBad) {
        Add-Point $secMal 'Critique' 'Des menaces sont encore présentes' ((@($MalFound | Where-Object { -not $_.Traitee } | ForEach-Object { $_.Nom }) + @($activeNow | ForEach-Object { $_.ThreatName })) -join ', ') 'Sécurité Windows → Protection contre les virus → Menaces actuelles → Démarrer les actions. Puis « Analyse Microsoft Defender hors ligne ».'
    } elseif ($MalFound.Count) {
        Add-Point $secMal 'Attention' "$($MalFound.Count) menace(s) trouvée(s) et supprimée(s)" (($MalFound | ForEach-Object { $_.Nom }) -join ', ') 'Elles ont été supprimées. Évitez de retélécharger les fichiers qui les contenaient.'
    }
    $rowsM = @(); $rowsM = foreach ($m in $MalFound) { [pscustomobject]@{ Niveau = $(if ($m.Traitee) { 'Attention' } else { 'Critique' }); Nom = $m.Nom; 'Traitée' = $(if ($m.Traitee) { 'Oui' } else { 'NON' }); Fichiers = $m.Fichiers } }
    Add-Html $secMal (Get-Table $rowsM @('Niveau', 'Nom', 'Traitée', 'Fichiers') 'Menaces trouvées pendant cette analyse')
    if ($nBad) { Write-Center 'Le plan d''action, à la fin, vous proposera de les supprimer.' 'Yellow' }
    Wait-Seconds 6
}

Start-Phase 'PARTIE 2 / 5   ·   ÉTAT DE SANTÉ DU PC' $HealthSteps

# ---------------------------------------------------------------------
#  1. SYSTÈME
# ---------------------------------------------------------------------
Step
$sec = New-Section 'sys' 'Système' '🖥️'
$os   = Get-CimInstance Win32_OperatingSystem
$cs   = Get-CimInstance Win32_ComputerSystem
$bios = Get-CimInstance Win32_BIOS
$cpu  = Get-CimInstance Win32_Processor | Select-Object -First 1
$cv   = Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion'
Prog 35
$uptime = (Get-Date) - $os.LastBootUpTime
$ramTot = [math]::Round($os.TotalVisibleMemorySize / 1MB, 1)
$ramUse = [math]::Round((1 - $os.FreePhysicalMemory / $os.TotalVisibleMemorySize) * 100)
$PcName  = $env:COMPUTERNAME
$PcModel = ("$($cs.Manufacturer) $($cs.Model)").Trim()

Prog 50
$lic = Get-CimInstance SoftwareLicensingProduct -Filter "ApplicationID='55c92734-d682-4d71-983e-d6ec3f16059f' AND PartialProductKey IS NOT NULL" | Select-Object -First 1
$licTxt = 'Inconnu'
if ($lic) { if ($lic.LicenseStatus -eq 1) { $licTxt = 'Activé' } else { $licTxt = 'Non activé' } }

Add-Html $sec (Get-KV @(
    ,@('Nom du PC', $PcName)
    ,@('Modèle', $PcModel)
    ,@('Windows', "$($os.Caption) $($cv.DisplayVersion) (build $($os.BuildNumber).$($cv.UBR))")
    ,@('Activation', $licTxt)
    ,@('Processeur', ($cpu.Name -replace '\s+', ' ').Trim())
    ,@('Mémoire (RAM)', "$ramTot Go - $ramUse % utilisée")
    ,@('BIOS', "$($bios.SMBIOSBIOSVersion)")
    ,@('Allumé depuis', ('{0} j {1} h {2} min' -f $uptime.Days, $uptime.Hours, $uptime.Minutes))
    ,@('Windows installé le', $(if ($os.InstallDate) { $os.InstallDate.ToString('dd/MM/yyyy') } else { '?' }))
))

if ($licTxt -eq 'Non activé') { Add-Point $sec 'Attention' 'Windows n''est pas activé' 'La licence Windows n''est pas validée.' 'Paramètres → Système → Activation. Si votre PC était vendu avec Windows, il s''active souvent seul une fois connecté à Internet.' }
if ($ramUse -ge 85) { Add-Point $sec 'Attention' "Mémoire presque pleine ($ramUse %)" 'Le PC peut ralentir.' 'Fermez les programmes inutiles ou redémarrez le PC.' }
if ($uptime.TotalDays -ge 7) { Add-Point $sec 'Info' "PC allumé depuis $($uptime.Days) jours" 'Un PC rarement redémarré peut ralentir et ne pas finir ses mises à jour.' 'Redémarrez-le de temps en temps (Redémarrer, pas Arrêter).' }
$pendingReboot = (Test-Path 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Component Based Servicing\RebootPending') -or
                 (Test-Path 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\WindowsUpdate\Auto Update\RebootRequired')
if ($pendingReboot) { Add-Point $sec 'Attention' 'Un redémarrage est en attente' 'Des mises à jour attendent un redémarrage pour se terminer.' 'Redémarrez le PC.' }

# Mises à jour
Prog 75
$wu = Get-CimInstance Win32_Service -Filter "Name='wuauserv'"
if ($wu -and $wu.StartMode -eq 'Disabled') { Add-Point $sec 'Critique' 'Windows Update est désactivé' 'Le service de mises à jour est bloqué. Certains virus font cela pour empêcher les correctifs.' 'Si ce n''est pas vous qui l''avez désactivé, faites une analyse antivirus complète.' }
$lastHf = Get-HotFix | Where-Object { $_.InstalledOn } | Sort-Object InstalledOn -Descending | Select-Object -First 1
if ($lastHf) {
    $days = [int]((Get-Date) - $lastHf.InstalledOn).TotalDays
    if ($days -gt 45) { Add-Point $sec 'Attention' "Aucune mise à jour Windows depuis $days jours" "Dernière : $($lastHf.HotFixID) le $($lastHf.InstalledOn.ToString('dd/MM/yyyy'))" 'Paramètres → Windows Update → Rechercher des mises à jour.' }
    else { Add-Point $sec 'OK' 'Mises à jour Windows récentes' "Dernière installée le $($lastHf.InstalledOn.ToString('dd/MM/yyyy'))" '' }
}

# Batterie
Prog 90
$bat = Get-CimInstance Win32_Battery | Select-Object -First 1
if ($bat) {
    $full   = (Get-CimInstance -Namespace root\wmi -ClassName BatteryFullChargedCapacity | Select-Object -First 1).FullChargedCapacity
    $design = (Get-CimInstance -Namespace root\wmi -ClassName BatteryStaticData | Select-Object -First 1).DesignedCapacity
    if ($full -and $design -and $design -gt 0) {
        $health = [math]::Min(100, [math]::Round($full / $design * 100))
        $txt = "Capacité restante : $health % de la capacité d'origine (charge actuelle $($bat.EstimatedChargeRemaining) %)"
        if ($health -lt 40)     { Add-Point $sec 'Critique'  'Batterie très usée' $txt 'Prévois de faire remplacer la batterie.' }
        elseif ($health -lt 65) { Add-Point $sec 'Attention' 'Batterie usée' $txt 'L''autonomie est réduite, sans urgence.' }
        else                    { Add-Point $sec 'OK' 'Batterie en bon état' $txt '' }
    }
}

# ---------------------------------------------------------------------
#  1 bis. BIOS ET CARTE MÈRE
# ---------------------------------------------------------------------
Step
. (Join-Path $ScriptDir 'MajCommun.ps1')   # pages officielles du matériel, et plus bas : explication des échecs de mise à jour, lien du site
$sec = New-Section 'bios' 'BIOS et carte mère' '🧬'
$bb = Get-CimInstance Win32_BaseBoard | Select-Object -First 1
$BoardTxt = ("$($bb.Manufacturer) $($bb.Product)").Trim()
if (-not $BoardTxt) { $BoardTxt = $PcModel }
$BiosDate = $null; $BiosAge = $null
try { if ($bios.ReleaseDate) { $BiosDate = [datetime]$bios.ReleaseDate; $BiosAge = [int]((Get-Date) - $BiosDate).TotalDays } } catch {}
Prog 30
$FwMode = 'Inconnu'
try { $pft = (Get-ItemProperty 'HKLM:\SYSTEM\CurrentControlSet\Control' -Name PEFirmwareType -ErrorAction Stop).PEFirmwareType; if ($pft -eq 2) { $FwMode = 'UEFI' } elseif ($pft -eq 1) { $FwMode = 'Ancien BIOS (Legacy)' } } catch {}
$SecBoot = $null; try { $SecBoot = Confirm-SecureBootUEFI -ErrorAction Stop } catch {}
# Valeur absente sur certains PC : Windows la donne aussi dans une variable, et le démarrage sécurisé n'existe qu'en UEFI
if ($FwMode -eq 'Inconnu') { if ($null -ne $SecBoot -or $env:firmware_type -eq 'UEFI') { $FwMode = 'UEFI' } elseif ($env:firmware_type -eq 'Legacy') { $FwMode = 'Ancien BIOS (Legacy)' } }
Prog 55
$tpm = $null; try { $tpm = Get-Tpm -ErrorAction Stop } catch {}
$tpmVer = ''; try { $tpmVer = ([string](Get-CimInstance -Namespace root\cimv2\security\microsofttpm -ClassName Win32_Tpm -ErrorAction Stop).SpecVersion -split ',')[0].Trim() } catch {}
Prog 80
$ageTxt = 'Inconnue'
if ($BiosDate) { $ageTxt = $BiosDate.ToString('dd/MM/yyyy') + ' (il y a ' + ([math]::Round($BiosAge / 365, 1)).ToString([Globalization.CultureInfo]::GetCultureInfo('fr-FR')) + ' an(s))' }
$sbTxt = 'Non disponible'; if ($SecBoot -eq $true) { $sbTxt = 'Activé' } elseif ($SecBoot -eq $false) { $sbTxt = 'Désactivé' }
$tpmTxt = 'Absente ou non lisible'
if ($tpm -and $tpm.TpmPresent) { $tpmTxt = $(if ($tpm.TpmReady) { 'Active' } else { 'Présente mais pas prête' }); if ($tpmVer) { $tpmTxt += ' · version ' + $tpmVer } }
Add-Html $sec (Get-KV @(
    ,@('Carte mère', $BoardTxt)
    ,@('BIOS', "$($bios.Manufacturer) · version $($bios.SMBIOSBIOSVersion)")
    ,@('Date du BIOS', $ageTxt)
    ,@('Mode de démarrage', $FwMode)
    ,@('Démarrage sécurisé (Secure Boot)', $sbTxt)
    ,@('Puce de sécurité (TPM)', $tpmTxt)
))
$biosAdv = "Allez sur la page « Assistance » de votre carte mère ($BoardTxt) sur le site officiel du fabricant (bouton ci-dessous) : si un BIOS plus récent existe, il corrige souvent des bugs, des failles et la stabilité de la mémoire. Suivez la notice du fabricant, sans coupure de courant pendant la mise à jour."
$BoardPg = Get-BoardPages
$biosLk = [pscustomobject]@{ Text = 'Mise à jour du BIOS'; Url = $BoardPg.Bios }
if ($null -eq $BiosAge)      { Add-Point $sec 'Info' 'Date du BIOS non lisible' '' '' }
elseif ($BiosAge -gt 730)    { Add-Point $sec 'Attention' ('BIOS ancien : ' + [math]::Floor($BiosAge / 365) + ' an(s)') "Version $($bios.SMBIOSBIOSVersion) du $($BiosDate.ToString('dd/MM/yyyy'))" $biosAdv $biosLk }
elseif ($BiosAge -gt 365)    { Add-Point $sec 'Info' 'BIOS de plus d''un an' "Version $($bios.SMBIOSBIOSVersion) du $($BiosDate.ToString('dd/MM/yyyy'))" $biosAdv $biosLk }
else                         { Add-Point $sec 'OK' 'BIOS récent' "Version $($bios.SMBIOSBIOSVersion) du $($BiosDate.ToString('dd/MM/yyyy'))" '' }
if ($FwMode -like 'Ancien*') { Add-Point $sec 'Attention' 'Le PC démarre en mode ancien (Legacy)' 'Le démarrage sécurisé et certaines protections de Windows 11 ne sont pas possibles dans ce mode.' 'Le passage en UEFI se fait avec l''outil MBR2GPT de Microsoft : à faire accompagné, avec une sauvegarde.' }
if ($SecBoot -eq $false)     { Add-Point $sec 'Attention' 'Démarrage sécurisé désactivé' 'Il empêche des programmes malveillants de se lancer avant Windows.' 'Active « Secure Boot » dans le BIOS (menu Boot ou Sécurité).' }
elseif ($SecBoot -eq $true)  { Add-Point $sec 'OK' 'Démarrage sécurisé activé' '' '' }
if (-not ($tpm -and $tpm.TpmPresent)) { Add-Point $sec 'Attention' 'Puce de sécurité TPM absente ou désactivée' 'Windows 11 en a besoin pour BitLocker et Windows Hello.' 'Active « TPM », « fTPM » (AMD) ou « PTT » (Intel) dans le BIOS.' }
elseif (-not $tpm.TpmReady)  { Add-Point $sec 'Info' 'Puce TPM présente mais pas prête' '' 'Ouvrez tpm.msc pour voir son état.' }

# ---------------------------------------------------------------------
#  2. STOCKAGE
# ---------------------------------------------------------------------
Step
$sec = New-Section 'disk' 'Disques' '💾'
$vols = Get-Volume | Where-Object { $_.DriveType -eq 'Fixed' -and $_.DriveLetter -and $_.Size -gt 0 }
$rows = @(); $rows = foreach ($v in $vols) {
    $freePct = [math]::Round($v.SizeRemaining / $v.Size * 100)
    $lvl = 'OK'
    if ($freePct -lt 10) { $lvl = 'Critique' } elseif ($freePct -lt 20) { $lvl = 'Attention' }
    [pscustomobject]@{ Niveau = $lvl; Nom = "$($v.DriveLetter):"; Etiquette = $v.FileSystemLabel
        'Taille' = ('{0:N0} Go' -f ($v.Size / 1GB)); 'Libre' = ('{0:N0} Go ({1} %)' -f ($v.SizeRemaining / 1GB), $freePct) }
}
Add-Html $sec (Get-Table $rows @('Niveau', 'Nom', 'Etiquette', 'Taille', 'Libre') 'Partitions')
foreach ($r in $rows) {
    if ($r.Niveau -eq 'Critique')  { Add-Point $sec 'Critique'  "Disque $($r.Nom) presque plein" "Libre : $($r.Libre)" 'Libérez de la place : Paramètres → Système → Stockage → Fichiers temporaires.' }
    if ($r.Niveau -eq 'Attention') { Add-Point $sec 'Attention' "Peu d'espace sur $($r.Nom)" "Libre : $($r.Libre)" 'Pensez à libérer de l''espace (fichiers temporaires, téléchargements).' }
}
Prog 50
$prows = @(); $prows = foreach ($d in Get-PhysicalDisk) {
    $rel = $d | Get-StorageReliabilityCounter
    $lvl = 'OK'
    if ([string]$d.HealthStatus -eq 'Unhealthy') { $lvl = 'Critique' } elseif ([string]$d.HealthStatus -ne 'Healthy') { $lvl = 'Attention' }
    $wear = ''; if ($rel -and $null -ne $rel.Wear) { $wear = "$($rel.Wear) %" }
    $temp = ''; if ($rel -and $rel.Temperature) { $temp = "$($rel.Temperature) °C" }
    [pscustomobject]@{ Niveau = $lvl; Nom = $d.FriendlyName; Type = [string]$d.MediaType
        'Taille' = ('{0:N0} Go' -f ($d.Size / 1GB)); 'Santé' = [string]$d.HealthStatus; 'Usure' = $wear; 'Température' = $temp }
}
Add-Html $sec (Get-Table $prows @('Niveau', 'Nom', 'Type', 'Taille', 'Santé', 'Usure', 'Température') 'Disques physiques')
foreach ($r in $prows) {
    if ($r.Niveau -ne 'OK') { Add-Point $sec $r.Niveau "Le disque « $($r.Nom) » signalez un problème" "État : $($r.'Santé')" 'Sauvegardez vos fichiers importants dès maintenant, le disque risque de tomber en panne.' }
}
if (@($rows | Where-Object { $_.Niveau -ne 'OK' }).Count -eq 0 -and @($prows | Where-Object { $_.Niveau -ne 'OK' }).Count -eq 0) {
    Add-Point $sec 'OK' 'Disques en bonne santé et espace suffisant' '' ''
}

# ---------------------------------------------------------------------
#  3. PILOTES / MATÉRIEL
# ---------------------------------------------------------------------
Step
$sec = New-Section 'drv' 'Pilotes et matériel' '🔌'
$codes = @{ 1='Mal configuré'; 3='Pilote corrompu'; 10='Ne peut pas démarrer'; 12='Ressources insuffisantes'; 14='Redémarrage nécessaire'
            18='Pilote à réinstaller'; 19='Registre corrompu'; 22='Désactivé'; 24='Absent ou mal installé'; 28='Pilote non installé'
            31='Ne fonctionne pas correctement'; 32='Pilote désactivé'; 37='Échec du pilote'; 39='Pilote manquant ou corrompu'
            43='Arrêté par Windows (erreur)'; 48='Pilote bloqué (incompatible)'; 52='Signature du pilote non vérifiée' }
$vendors = @{ '14C3'='MediaTek'; '10EC'='Realtek'; '8086'='Intel'; '1022'='AMD'; '1002'='AMD'; '10DE'='NVIDIA'; '14E4'='Broadcom'
              '168C'='Qualcomm'; '17CB'='Qualcomm'; '13D3'='AzureWave (MediaTek)'; '0BDA'='Realtek'; '8087'='Intel'; '0489'='Foxconn'; '1344'='Micron'; '144D'='Samsung' }
Prog 25
$rows = @(); $rows = foreach ($d in Get-CimInstance Win32_PnPEntity | Where-Object { $_.ConfigManagerErrorCode -and $_.ConfigManagerErrorCode -ne 0 -and $_.ConfigManagerErrorCode -ne 45 }) {
    $code = [int]$d.ConfigManagerErrorCode
    $lvl = 'Critique'; if ($code -eq 22) { $lvl = 'Attention' }
    $vend = ''
    $m = [regex]::Match($d.DeviceID, '(?i)(VEN|VID)_([0-9A-F]{4})')
    if ($m.Success -and $vendors.ContainsKey($m.Groups[2].Value.ToUpper())) { $vend = $vendors[$m.Groups[2].Value.ToUpper()] }
    elseif ($d.DeviceID -match '^ACPI\\AMDI') { $vend = 'AMD (chipset)' }
    elseif ($d.DeviceID -match '^ACPI\\(ASUS|ASUH|ATK)') { $vend = 'ASUS' }
    $nm = $d.Name; if (-not $nm) { $nm = 'Appareil inconnu' }
    $pb = $codes[$code]; if (-not $pb) { $pb = "Erreur $code" }
    $hw = @(@($d.HardwareID) + @($d.CompatibleID) | Where-Object { $_ } | ForEach-Object { ([string]$_).ToUpper() })
    [pscustomobject]@{ Niveau = $lvl; Nom = $nm; 'Problème' = "$pb (code $code)"; 'Fabricant probable' = $vend; Identifiant = $d.DeviceID
                       HwIds = $hw; Classe = [string]$d.PNPClass }
}
Prog 85
Add-Html $sec (Get-Table $rows @('Niveau', 'Nom', 'Problème', 'Fabricant probable', 'Identifiant') 'Appareils en erreur')
# Appareils sans pilote : gardés pour chercher leur pilote dans Windows Update (partie 3)
$DrvSec     = $sec
$DrvMissing = @($rows | Where-Object { $_.Niveau -eq 'Critique' })
$DrvPoint   = $null
$nCrit = $DrvMissing.Count
if ($nCrit) {
    Add-Point $sec 'Critique' "$nCrit appareil(s) sans pilote ou en erreur" (Get-Names $rows 'Critique') 'Le diagnostic cherche leur pilote dans Windows Update (partie 3, à installer dans le plan d''action). Sinon : site du fabricant du PC (page « Assistance » de votre modèle), la colonne « Fabricant probable » aide à choisir.'
    $DrvPoint = $sec.Points[$sec.Points.Count - 1]
    # Lien de recherche dans le catalogue officiel Microsoft, pour chaque appareil
    $links = @(); $links = foreach ($m in $DrvMissing) {
        $q = $m.Identifiant -replace '(?i)^((PCI|USB|ACPI|HID|BTH)\\[^\\]+?)(&SUBSYS.*|&REV.*|\\.*)$', '$1'
        $url = 'https://www.catalog.update.microsoft.com/Search.aspx?q=' + [uri]::EscapeDataString($q)
        [pscustomobject]@{ Text = ($m.Nom + ' : ' + $q); Url = $url }
    }
    $DrvPoint.Liens = @($DrvMissing | Select-Object -First 4 | ForEach-Object { $dn = $_.Nom; [pscustomobject]@{ Nom = $dn; Text = "Pilote : $dn"; Url = [string]@($links | Where-Object { $_.Text.StartsWith("$dn : ") } | Select-Object -First 1).Url } })
    Add-Html $sec (Get-Links 'Chercher le pilote manuellement (catalogue officiel Microsoft)' $links)
    # Sans pilote réseau, pas d'Internet : on explique comment s'en sortir
    $netMiss = @($DrvMissing | Where-Object { $_.Classe -eq 'Net' -or $_.Nom -match '(?i)wi-?fi|wireless|wlan|ethernet|network|réseau|802\.11' })
    # Seulement si le PC n'a vraiment pas Internet (il peut être connecté par une autre carte, ex. câble)
    if ($netMiss.Count -and -not (Test-Net)) {
        Add-Point $sec 'Critique' 'Pas d''Internet : la carte réseau n''a pas de pilote' (($netMiss | ForEach-Object { $_.Nom }) -join ', ') 'Branchez un câble réseau, ou partagez la connexion de votre téléphone par câble USB (Paramètres du téléphone → Partage de connexion → USB), puis relancez le diagnostic : il installera le pilote automatiquement.'
    }
}
$nDis = @($rows | Where-Object { $_.Niveau -eq 'Attention' }).Count
if ($nDis) { Add-Point $sec 'Attention' "$nDis appareil(s) désactivé(s)" (Get-Names $rows 'Attention') 'Gestionnaire de périphériques → clic droit → Activer, si vous en avez besoin.' }
if (-not $rows) { Add-Point $sec 'OK' 'Tous les appareils fonctionnent' '' '' }
# Toujours proposé, même quand tout marche : Windows Update n'a ni le BIOS, ni les derniers pilotes des fabricants
$hwL = @($biosLk); $hwV = @("BIOS $($bios.SMBIOSBIOSVersion)" + $(if ($BiosDate) { ' du ' + $BiosDate.ToString('dd/MM/yyyy') }))
if ($BoardPg.Pilotes -ne $BoardPg.Bios) { $hwL += [pscustomobject]@{ Text = "Pilotes carte mère $($BoardPg.Marque)"; Url = $BoardPg.Pilotes } }
foreach ($vc in @(Get-CimInstance Win32_VideoController)) {
    $gv = $(switch -Regex ([string]$vc.PNPDeviceID) { 'VEN_10DE' { 'NVIDIA' } 'VEN_1002' { 'AMD' } 'VEN_8086' { 'Intel' } default { '' } }); if (-not $gv) { continue }
    $gd = ''; try { $gd = ' du ' + ([datetime]$vc.DriverDate).ToString('dd/MM/yyyy') } catch {}
    $hwV += "$($vc.Name) $($vc.DriverVersion)$gd"
    if (-not @($hwL | Where-Object { $_.Url -eq $GpuSites[$gv] }).Count) { $hwL += [pscustomobject]@{ Text = "Pilotes graphiques $gv"; Url = $GpuSites[$gv] } }
}
Add-Point $sec 'Info' 'BIOS et pilotes : les pages officielles de votre matériel' ('Installés : ' + ($hwV -join ' · ')) 'Windows Update ne propose pas toujours les plus récents. Comparez la version du site avec la vôtre. Le BIOS se met à jour en suivant la notice du fabricant, sans couper le courant.' $hwL

# ---------------------------------------------------------------------
#  4. SÉCURITÉ
# ---------------------------------------------------------------------
Step
# (L'analyse antivirus elle-même est faite dans la partie 1 : ici, on lit seulement l'état de la protection.)
Prog 92
$sec = New-Section 'sec' 'Sécurité' '🛡️'

$avs = @(Get-CimInstance -Namespace root\SecurityCenter2 -ClassName AntiVirusProduct)
$avRows = @(); $avRows = foreach ($a in $avs) {
    $hex = '{0:X6}' -f [int]$a.productState
    $on  = @('10', '11') -contains $hex.Substring(2, 2)
    $upd = $hex.Substring(4, 2) -eq '00'
    [pscustomobject]@{ Nom = $a.displayName; Actif = $(if ($on) { 'Oui' } else { 'Non' }); 'À jour' = $(if ($upd) { 'Oui' } else { 'Non' }) }
}
Add-Html $sec (Get-Table $avRows @('Nom', 'Actif', 'À jour') 'Antivirus détectés')
$avOn = @($avRows | Where-Object { $_.Actif -eq 'Oui' })
if ($avOn.Count -eq 0) { Add-Point $sec 'Critique' 'Aucun antivirus actif' 'Le PC n''est pas protégé.' 'Paramètres → Confidentialité et sécurité → Sécurité Windows → Protection contre les virus → Activer.' }
else {
    Add-Point $sec 'OK' 'Antivirus actif' (($avOn | ForEach-Object { $_.Nom }) -join ', ') ''
    if (@($avOn | Where-Object { $_.'À jour' -eq 'Non' }).Count) { Add-Point $sec 'Attention' 'Antivirus pas à jour' '' 'Ouvrez votre antivirus et lancez une mise à jour.' }
}

$mp = Get-MpComputerStatus
if ($mp -and $mp.AMRunningMode -eq 'Normal') {
    if (-not $mp.RealTimeProtectionEnabled) { Add-Point $sec 'Critique' 'Protection en temps réel désactivée' 'Windows Defender ne surveille pas les fichiers en continu.' 'Sécurité Windows → Protection contre les virus → Gérer les paramètres → Protection en temps réel : Activé.' }
    if ($mp.AntivirusSignatureAge -gt 7) { Add-Point $sec 'Attention' "Définitions antivirus vieilles de $($mp.AntivirusSignatureAge) jours" '' 'Sécurité Windows → Mises à jour de la protection → Rechercher les mises à jour.' }
}

# Menaces détectées par Defender
Prog 95
$thr = @(Get-MpThreat)
$names = @{}; foreach ($t in $thr) { $names[[string]$t.ThreatID] = $t.ThreatName }
$det = @(Get-MpThreatDetection | Sort-Object InitialDetectionTime -Descending | Select-Object -First 30)
$rows = @(); $rows = foreach ($d in $det) {
    $nm = $names[[string]$d.ThreatID]; if (-not $nm) { $nm = "Menace n°$($d.ThreatID)" }
    $lvl = 'Info'
    $isNew = Test-NewEvent $d.InitialDetectionTime
    $act = [bool]@($thr | Where-Object { $_.IsActive -and $_.ThreatID -eq $d.ThreatID }).Count
    if (-not $d.ActionSuccess -and ($isNew -or $act)) { $lvl = 'Critique' } elseif ($isNew -and $d.InitialDetectionTime -gt (Get-Date).AddDays(-30)) { $lvl = 'Attention' }
    [pscustomobject]@{ Niveau = $lvl; Nom = $nm; 'Détectée le' = $(if ($d.InitialDetectionTime) { $d.InitialDetectionTime.ToString('dd/MM/yyyy HH:mm') } else { '' })
        'Traitée' = $(if ($d.ActionSuccess) { 'Oui' } else { 'NON' }); Fichiers = (($d.Resources | Select-Object -First 3) -join ' ; ') }
}
Add-Html $sec (Get-Table $rows @('Niveau', 'Nom', 'Détectée le', 'Traitée', 'Fichiers') 'Menaces trouvées par Windows Defender (historique)')
$active = @($thr | Where-Object { $_.IsActive })
if ($active.Count) { Add-Point $sec 'Critique' "$($active.Count) menace(s) encore active(s)" (($active | ForEach-Object { $_.ThreatName }) -join ', ') 'Sécurité Windows → Protection contre les virus → Menaces actuelles → Démarrer les actions.' }
elseif (@($rows | Where-Object { $_.Niveau -eq 'Critique' }).Count) { Add-Point $sec 'Critique' 'Des menaces n''ont pas pu être supprimées' (Get-Names $rows 'Critique') 'Lancez une analyse complète, puis « Analyse Microsoft Defender hors ligne ».' }
if (@($rows | Where-Object { $_.Niveau -eq 'Attention' }).Count) { Add-Point $sec 'Attention' "Menaces trouvées et supprimées $(Get-SinceText 30)" (Get-Names $rows 'Attention') 'Elles ont été traitées. Évitez de retélécharger le fichier qui les contenait.' }

# Exclusions de l'antivirus (souvent ajoutées par des virus)
$pref = Get-MpPreference
$excl = @()
foreach ($x in @($pref.ExclusionPath))      { if ($x -and $x -notmatch '^N/A') { $excl += "Dossier : $x" } }
foreach ($x in @($pref.ExclusionProcess))   { if ($x -and $x -notmatch '^N/A') { $excl += "Programme : $x" } }
foreach ($x in @($pref.ExclusionExtension)) { if ($x -and $x -notmatch '^N/A') { $excl += "Extension : $x" } }
if ($excl.Count) { Add-Point $sec 'Attention' "$($excl.Count) exclusion(s) dans l'antivirus" ($excl -join ' | ') 'Ces éléments ne sont jamais analysés. Si vous ne les avez pas ajoutés vous-même, c''est un signe d''infection fréquent.' }

# Pare-feu
$fwOff = @(Get-NetFirewallProfile | Where-Object { -not $_.Enabled })
if ($fwOff.Count) { Add-Point $sec 'Critique' 'Pare-feu désactivé' (($fwOff | ForEach-Object { $_.Name }) -join ', ') 'Sécurité Windows → Pare-feu et protection du réseau → Activer.' }
else { Add-Point $sec 'OK' 'Pare-feu actif' '' '' }

# Contrôle de compte (UAC)
$lua = (Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\System').EnableLUA
if ($lua -eq 0) { Add-Point $sec 'Critique' 'Contrôle de compte (UAC) désactivé' 'Les programmes peuvent modifier le PC sans demander.' 'Tapez « UAC » dans Démarrer et remettez le curseur au niveau recommandé.' }

# Chiffrement du disque (BitLocker / chiffrement de l'appareil)
$blv = Get-BitLockerVolume -MountPoint $env:SystemDrive -ErrorAction SilentlyContinue
if ($blv) {
    if ([string]$blv.ProtectionStatus -eq 'On') { Add-Point $sec 'OK' 'Disque chiffré' 'En cas de vol, vos fichiers restent illisibles.' '' }
    else { Add-Point $sec 'Attention' 'Le disque n''est pas chiffré' 'En cas de vol du PC, vos fichiers sont lisibles par n''importe qui.' 'Paramètres → Confidentialité et sécurité → Chiffrement de l''appareil (ou BitLocker). Gardez bien la clé de récupération.' }
}
# Démarrage sécurisé (Secure Boot) et puce TPM : vérifiés une seule fois, dans « BIOS et carte mère »
# Mot de passe de la session
$meUser = Get-LocalUser -Name $UserName -ErrorAction SilentlyContinue
if ($meUser -and [string]$meUser.PrincipalSource -eq 'Local' -and -not $meUser.PasswordLastSet) {
    Add-Point $sec 'Attention' 'Votre session n''a pas de mot de passe' 'N''importe qui peut ouvrir ce PC.' 'Paramètres → Comptes → Options de connexion → Mot de passe (ou code PIN).'
}

# Comptes administrateurs
$admins = @(Get-LocalGroupMember -SID 'S-1-5-32-544' | ForEach-Object { $_.Name })
if ($admins.Count) { Add-Point $sec 'Info' 'Comptes administrateurs' ($admins -join ', ') 'Vérifiez que vous reconnaissez tous ces comptes.' }
$builtin = Get-LocalUser | Where-Object { $_.SID -like '*-500' -and $_.Enabled }
if ($builtin) { Add-Point $sec 'Attention' 'Le compte « Administrateur » caché est activé' '' 'Sauf si vous l''avez activé volontairement, désactivez-le.' }

# ---------------------------------------------------------------------
#  5. DÉMARRAGE AUTOMATIQUE
# ---------------------------------------------------------------------
Step
$sec = New-Section 'start' 'Démarrage automatique' '🚀'
$items = @(Get-CimInstance Win32_StartupCommand); $k = 0
$rows = @(); $rows = foreach ($i in $items) {
    $k++; Prog $k $items.Count
    $p = Get-ExePath $i.Command
    $t = Test-Item $p $i.Command
    $loc = $i.Location -replace '^HK(LM|U)\\[^\\]*\\?', '' -replace 'SOFTWARE\\Microsoft\\Windows\\CurrentVersion\\', ''
    [pscustomobject]@{ Niveau = $t.Niveau; Nom = $i.Name; Editeur = $t.Editeur; Commande = $i.Command; Emplacement = $loc; Raison = $t.Raison }
}
Merge-Remote $rows $sec
Add-Html $sec (Get-Table $rows @('Niveau', 'Nom', 'Editeur', 'Raison', 'Commande', 'Emplacement') 'Programmes au démarrage')
Add-TablePoints $sec $rows 'programme(s) au démarrage' `
    'Ne les ouvrez pas. Lancez une analyse antivirus complète, puis coupez-les dans l''onglet Démarrage du logiciel.' `
    'Sans signature ne veut pas dire dangereux : vérifiez simplement que vous reconnaissez ces programmes.'

Prog 95
# Winlogon / IFEO (détournements classiques)
$wl = Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Winlogon'
if ($wl.Shell -and $wl.Shell.Trim() -notmatch '^(?i)explorer\.exe$') { Add-Point $sec 'Critique' 'Le lancement de Windows a été modifié (Shell)' "Valeur : $($wl.Shell)" 'Modification typique d''un virus. Faites une analyse hors ligne avec Microsoft Defender.' }
if ($wl.Userinit -and $wl.Userinit.Trim().TrimEnd(',') -notmatch '^(?i)(c:\\windows\\system32\\)?userinit\.exe$') { Add-Point $sec 'Critique' 'Le lancement de Windows a été modifié (Userinit)' "Valeur : $($wl.Userinit)" 'Modification typique d''un virus. Faites une analyse hors ligne avec Microsoft Defender.' }
$ifeo = @(); $ifeo = foreach ($k in Get-ChildItem 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Image File Execution Options') {
    $dbg = (Get-ItemProperty $k.PSPath).Debugger
    if ($dbg) { "$($k.PSChildName) → $dbg" }
}
if ($ifeo) {
    $lvl = 'Attention'
    if (@($ifeo | Where-Object { $_ -match '^(?i)(sethc|utilman|osk|magnify|narrator|displayswitch|atbroker|msmpeng|mbam|avp|avastui|egui)' }).Count) { $lvl = 'Critique' }
    Add-Point $sec $lvl 'Programmes détournés vers un autre programme' (($ifeo) -join ' | ') 'Quand vous lancez ces programmes, un autre se lance à la place. Si ce n''est pas un outil que vous avez installé volontairement, c''est suspect.'
}

# ---------------------------------------------------------------------
#  6. TÂCHES PLANIFIÉES
# ---------------------------------------------------------------------
Step
$sec = New-Section 'tasks' 'Tâches planifiées' '⏰'
Prog 10
# Le rappel et la surveillance des clés USB du logiciel ne sont pas suspects (nom, programme et script doivent tous correspondre)
$watchArg = '--headless powershell.exe -NoProfile -STA -ExecutionPolicy Bypass -File "' + (Join-Path $ScriptDir 'Surveillance.ps1') + '" -Disk "$(Disk)"'
$remEnd = '-File "' + (Join-Path $ScriptDir 'Rappel.ps1') + '"'
$items = @(Get-ScheduledTask | Where-Object { $_.TaskPath -notlike '\Microsoft\*' -and -not ($_.TaskName -eq 'Diagnostic PC - Clés USB' -and @($_.Actions).Count -eq 1 -and $_.Actions[0].Execute -eq "$env:WINDIR\System32\conhost.exe" -and $_.Actions[0].Arguments -eq $watchArg) -and -not ($_.TaskName -eq 'Diagnostic PC - Rappel' -and @($_.Actions).Count -eq 1 -and $_.Actions[0].Execute -eq "$env:WINDIR\System32\conhost.exe" -and $_.Actions[0].Arguments -eq ('--headless powershell.exe -NoProfile -STA -ExecutionPolicy Bypass ' + $remEnd)) }); $k = 0
$rows = @(); $rows = foreach ($t in $items) {
    $k++; Prog $k $items.Count
    foreach ($a in @($t.Actions)) {
        if (-not $a.Execute) { continue }
        $cmd = ("$($a.Execute) $($a.Arguments)").Trim()
        $p = Get-ExePath $a.Execute
        $r = Test-Item $p $cmd
        [pscustomobject]@{ Niveau = $r.Niveau; Nom = $t.TaskName; Etat = [string]$t.State; Editeur = $r.Editeur; Commande = $cmd; Raison = $r.Raison }
    }
}
Merge-Remote $rows $sec
Add-Html $sec (Get-Table $rows @('Niveau', 'Nom', 'Etat', 'Editeur', 'Raison', 'Commande') 'Tâches non-Microsoft')
Add-TablePoints $sec $rows 'tâche(s) planifiée(s)' `
    'Les virus se relancent souvent par une tâche planifiée. Analyse antivirus complète conseillée, puis supprimez la tâche dans le « Planificateur de tâches ».' `
    'Vérifiez que vous reconnaissez le programme lancé (mises à jour de logiciels, etc.).'

# ---------------------------------------------------------------------
#  7. SERVICES
# ---------------------------------------------------------------------
Step
$sec = New-Section 'svc' 'Services' '⚙️'
$items = @(Get-CimInstance Win32_Service); $k = 0
$rows = @(); $rows = foreach ($sv in $items) {
    $k++; Prog $k $items.Count
    $p = Get-ExePath $sv.PathName
    if (-not $p) { continue }
    $sig = Get-Sig $p
    if ($sig.Statut -eq 'Signé' -and $sig.Editeur -match 'Microsoft') { continue }
    $r = Test-Item $p $sv.PathName
    [pscustomobject]@{ Niveau = $r.Niveau; Nom = $sv.DisplayName; Etat = $sv.State; 'Démarrage' = $sv.StartMode; Editeur = $r.Editeur; Fichier = $p; Raison = $r.Raison }
}
Merge-Remote $rows $sec
Add-Html $sec (Get-Table $rows @('Niveau', 'Nom', 'Etat', 'Démarrage', 'Editeur', 'Raison', 'Fichier') 'Services installés par des logiciels')
Add-TablePoints $sec $rows 'service(s)' `
    'Service très suspect : analyse antivirus complète conseillée.' `
    'Vérifiez que vous reconnaissez ces services (souvent liés à un logiciel installé).'

# ---------------------------------------------------------------------
#  8. PROCESSUS EN COURS
# ---------------------------------------------------------------------
Step
$sec = New-Section 'proc' 'Programmes en cours' '📊'
$allProc = @(Get-CimInstance Win32_Process)
# Le diagnostic lui-même et ce qu'il a lancé ne sont pas analysés
$own = New-Object System.Collections.Generic.HashSet[int]; [void]$own.Add([int]$MyPid)
# Le conhost.exe de Windows qui a ouvert ce logiciel (sans fenêtre noire) en fait partie. Les autres conhost restent contrôlés.
$me = @($allProc | Where-Object { [int]$_.ProcessId -eq $MyPid })[0]
if ($me) {
    $host0 = @($allProc | Where-Object { [int]$_.ProcessId -eq [int]$me.ParentProcessId })[0]
    if ($host0 -and $host0.CreationDate -le $me.CreationDate -and ([string]$host0.ExecutablePath -replace '^\\\\\?\\', '') -eq "$env:windir\System32\conhost.exe") { [void]$own.Add([int]$host0.ProcessId) }
}
do { $n0 = $own.Count; foreach ($p in $allProc) { if ($own.Contains([int]$p.ParentProcessId)) { [void]$own.Add([int]$p.ProcessId) } } } while ($own.Count -ne $n0)
$wp = @($allProc | Where-Object { $_.ExecutablePath -and -not $own.Contains([int]$_.ProcessId) -and -not ($_.CommandLine -and $_.CommandLine.Contains($ScriptDir)) })
$items = @($wp | Group-Object ExecutablePath); $k = 0
$rows = @(); $rows = foreach ($g in $items) {
    $k++; Prog $k $items.Count
    # La plus grave d'abord : une commande anodine ne doit pas en cacher une autre
    $sp = @($g.Group | Where-Object { $_.CommandLine -match $SuspCmdHigh })[0]; if (-not $sp) { $sp = @($g.Group | Where-Object { $_.CommandLine -match $SuspCmdLow })[0] }
    $cl = [string]$sp.CommandLine; $shown = ''; $by = ''; $nm = [IO.Path]::GetFileName($g.Name)
    $r = Test-Item $g.Name $cl
    if ($r.Niveau -eq 'OK' -or $r.Niveau -eq 'Info') { continue }
    if ($cl) {
        $shown = $(if ($cl.Length -gt 400) { $cl.Substring(0, 400) + '…' } else { $cl })
        $pr = @($allProc | Where-Object { [int]$_.ProcessId -eq [int]$sp.ParentProcessId -and $_.CreationDate -le $sp.CreationDate })[0]; $by = $(if ($pr) { [string]$pr.Name } else { 'programme déjà fermé' })
        # Un programme de Windows sain peut lancer une commande douteuse : c'est elle qu'on signale
        if ($r.Raison -match '^(Commande cachée|Se lance de façon invisible)' -and $r.Raison -notmatch ' · ' -and $r.Editeur -match 'Microsoft') { $nm += ' (à cause de sa commande)'; $r.Raison += '. Ce programme est bien celui de Windows : c''est la commande qu''il exécute qui est à vérifier' }
    }
    [pscustomobject]@{ Niveau = $r.Niveau; Nom = $nm; Fois = $g.Count; Editeur = $r.Editeur; Raison = $r.Raison; Fichier = $g.Name; Commande = $shown; 'Lancé par' = $by }
}
$totalProc = @($wp | Group-Object ExecutablePath).Count
Add-Html $sec ("<p class='note'>$totalProc programmes différents analysés. Seuls ceux qui posent question sont listés.</p>")
Merge-Remote $rows $sec
Add-Html $sec (Get-Table $rows @('Niveau', 'Nom', 'Fois', 'Editeur', 'Raison', 'Fichier', 'Lancé par', 'Commande') 'Programmes à vérifier')
Add-TablePoints $sec $rows 'programme(s) en cours' `
    'Ne fermez pas ces programmes sans vérification : faites d''abord une analyse antivirus complète. La raison, la commande et le programme qui l''a lancée sont dans le détail, partie « Programmes en cours ».' `
    'Beaucoup de petits logiciels ou de jeux ne sont pas signés. Vérifiez seulement que vous les reconnaissez.'
if ($script:Unread.Count) {
    $ul = @($script:Unread | Select-Object -Unique)
    Add-Point $sec 'Info' "$($ul.Count) programme(s) impossible(s) à vérifier" (($ul | Select-Object -First 5 | ForEach-Object { @($_ -split '\\')[-1] }) -join ', ') 'Windows ne laisse pas lire ces fichiers. Ouvrez leur emplacement : clic droit sur le fichier, puis « Analyser avec Microsoft Defender ».' @($ul | Select-Object -First 4 | ForEach-Object { [pscustomobject]@{ Text = 'Voir le fichier : ' + @($_ -split '\\')[-1]; Url = "dossier:$_" } })
}

# ---------------------------------------------------------------------
#  9. RÉSEAU
# ---------------------------------------------------------------------
Step
$sec = New-Section 'net' 'Réseau' '🌐'
$pidPath = @{}; foreach ($p in $wp) { $pidPath[[int]$p.ProcessId] = $p.ExecutablePath }
$conns = @(Get-NetTCPConnection -State Established, Listen | Where-Object { $_.OwningProcess -gt 4 })
$items = @($conns | Group-Object OwningProcess); $k = 0
$rows = @(); $rows = foreach ($g in $items) {
    $k++; Prog ([int]($k * 0.6)) $items.Count
    $path = $pidPath[[int]$g.Name]
    if (-not $path) { continue }
    $sig = Get-Sig $path
    if ($sig.Statut -eq 'Signé') { continue }
    $remote = (@($g.Group | Where-Object { $_.State -eq 'Established' -and $_.RemoteAddress -notmatch '^(127\.|::1)' } | ForEach-Object { "$($_.RemoteAddress):$($_.RemotePort)" }) | Select-Object -Unique -First 4) -join ', '
    $listen = (@($g.Group | Where-Object { $_.State -eq 'Listen' } | ForEach-Object { $_.LocalPort }) | Select-Object -Unique -First 5) -join ', '
    [pscustomobject]@{ Niveau = 'Attention'; Nom = [IO.Path]::GetFileName($path); 'Connecté à' = $remote; 'Ports ouverts' = $listen; Fichier = $path }
}
Add-Html $sec (Get-Table $rows @('Niveau', 'Nom', 'Connecté à', 'Ports ouverts', 'Fichier') 'Programmes non signés qui utilisent Internet')
if (@($rows).Count) { Add-Point $sec 'Attention' "$(@($rows).Count) programme(s) non signé(s) connecté(s) à Internet" (Get-Names $rows 'Attention') 'Vérifiez que vous les reconnaissez (jeux, lanceurs de jeux, etc.).' }

# Fichier hosts
Prog 70
$hostsLines = @(Get-Content "$env:windir\System32\drivers\etc\hosts" | Where-Object { $_ -match '^\s*[^#\s]' })
if ($hostsLines.Count) {
    $bad = @($hostsLines | Where-Object { $_ -match '(?i)microsoft|windowsupdate|google|bing|facebook|paypal|apple|amazon|bank|banque|credit|caisse|avast|avg|kaspersky|bitdefender|norton|eset|malwarebytes|mcafee|virustotal' })
    if ($bad.Count) { Add-Point $sec 'Critique' 'Le fichier « hosts » redirige des sites connus' (($bad | Select-Object -First 5) -join ' | ') 'Des virus s''en servent pour bloquer l''antivirus ou imiter des sites (banque…). À nettoyer.' }
    else { Add-Point $sec 'Attention' "Le fichier « hosts » contient $($hostsLines.Count) ligne(s) personnalisée(s)" (($hostsLines | Select-Object -First 5) -join ' | ') 'Normal si vous avez installé un bloqueur de publicités ou un outil de ce genre.' }
}

# Proxy
$is = Get-ItemProperty "$UserHKCU\Software\Microsoft\Windows\CurrentVersion\Internet Settings"
if ($is.ProxyEnable -eq 1 -and $is.ProxyServer) { Add-Point $sec 'Attention' 'Un proxy est configuré' "Serveur : $($is.ProxyServer)" 'Votre trafic Internet passe par cet intermédiaire. Si vous ne l''avez pas configuré, c''est suspect.' }
if ($is.AutoConfigURL) { Add-Point $sec 'Attention' 'Script de proxy automatique configuré' "Adresse : $($is.AutoConfigURL)" 'Si vous ne l''avez pas configuré, c''est suspect.' }

# DNS
Prog 90
$dns = @(); $dns = foreach ($d in Get-DnsClientServerAddress -AddressFamily IPv4 | Where-Object { $_.ServerAddresses }) {
    [pscustomobject]@{ Nom = $d.InterfaceAlias; 'Serveurs DNS' = ($d.ServerAddresses -join ', ') }
}
Add-Html $sec (Get-Table $dns @('Nom', 'Serveurs DNS') 'Serveurs DNS (pour information)')

if (-not $sec.Points.Count) { Add-Point $sec 'OK' 'Rien de suspect côté réseau' '' '' }

# ---------------------------------------------------------------------
# 10. PROGRAMMES INSTALLÉS
# ---------------------------------------------------------------------
Step
$sec = New-Section 'apps' 'Logiciels installés' '📦'
$keys = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*',
        'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*',
        "$UserHKCU\Software\Microsoft\Windows\CurrentVersion\Uninstall\*"
$apps = @(Get-ItemProperty $keys | Where-Object { $_.DisplayName -and $_.SystemComponent -ne 1 } | Sort-Object DisplayName -Unique)
Prog 20; $k = 0
$rows = @(); $rows = foreach ($a in $apps) {
    $k++; Prog (20 * $apps.Count / 100 + $k * 0.8) $apps.Count
    $inst = $null
    if ($a.InstallDate -match '^\d{8}$') { try { $inst = [datetime]::ParseExact($a.InstallDate, 'yyyyMMdd', $null) } catch {} }
    $lvl = $null; $why = ''
    $txt = "$($a.DisplayName) $($a.Publisher)"
    if ($txt -match $CrackPattern)      { $lvl = 'Critique';  $why = 'Crack / activateur : contient très souvent des virus' }
    elseif ($txt -match $PupPattern)    { $lvl = 'Attention'; $why = 'Logiciel « optimiseur » ou publicitaire, souvent inutile' }
    elseif ($txt -match $RemotePattern) { $lvl = 'Attention'; $why = 'Contrôle à distance : vérifiez que c''est vous qui l''avez installé' }
    elseif ($inst -and $inst -gt (Get-Date).AddDays(-30)) { $lvl = 'Info'; $why = 'Installé ces 30 derniers jours' }
    if (-not $lvl) { continue }
    [pscustomobject]@{ Niveau = $lvl; Nom = $a.DisplayName; Editeur = $a.Publisher; Version = $a.DisplayVersion
        'Installé le' = $(if ($inst) { $inst.ToString('dd/MM/yyyy') } else { '' }); Raison = $why }
}
Add-Html $sec ("<p class='note'>$($apps.Count) logiciels installés au total. Seuls les logiciels à surveiller et ceux installés récemment sont listés.</p>")
Merge-Remote $rows $sec
Add-Html $sec (Get-Table $rows @('Niveau', 'Nom', 'Editeur', 'Version', 'Installé le', 'Raison'))
$c = @($rows | Where-Object { $_.Niveau -eq 'Critique' })
if ($c.Count) { Add-Point $sec 'Critique' "$($c.Count) crack(s) ou activateur(s) installé(s)" (Get-Names $rows 'Critique') 'Désinstallez-les et faites une analyse antivirus complète : ces outils cachent souvent des virus ou des voleurs de mots de passe.' }
$w = @($rows | Where-Object { $_.Niveau -eq 'Attention' })
if ($w.Count) { Add-Point $sec 'Attention' "$($w.Count) logiciel(s) à vérifier" (Get-Names $rows 'Attention') 'Si vous ne les utilisez pas ou ne les reconnaissez pas : Paramètres → Applications → Désinstaller.' }

# ---------------------------------------------------------------------
# 11. JOURNAUX D'ERREURS
# ---------------------------------------------------------------------
Step
$sec = New-Section 'logs' 'Plantages et erreurs' '📋'
$since30 = (Get-Date).AddDays(-30)
Prog 15
$bsod  = @(Get-WinEvent -FilterHashtable @{ LogName = 'System'; ProviderName = 'Microsoft-Windows-WER-SystemErrorReporting'; Id = 1001; StartTime = $since30 })
$power = @(Get-WinEvent -FilterHashtable @{ LogName = 'System'; ProviderName = 'Microsoft-Windows-Kernel-Power'; Id = 41; StartTime = $since30 })
$dumps = @(Get-ChildItem "$env:windir\Minidump" -Filter *.dmp)
$known = @(); $t30 = Get-SinceText 30; $t7 = Get-SinceText 7
$bNew = @($bsod | Where-Object { Test-NewEvent $_.TimeCreated }); $pNew = @($power | Where-Object { Test-NewEvent $_.TimeCreated })
if ($bNew.Count) {
    # La gravité tient compte du mois entier : un écran bleu par semaine reste un vrai problème
    $bd = "Dernier : $($bNew[0].TimeCreated.ToString('dd/MM/yyyy HH:mm')). Total sur 30 jours : $($bsod.Count)."
    if ($bsod.Count -ge 3) { Add-Point $sec 'Critique' "$($bNew.Count) écran(s) bleu(s) $t30" $bd 'Souvent un pilote défectueux ou de la RAM. Mettez à jour les pilotes (voir la catégorie « Pilotes et matériel »).' }
    else { Add-Point $sec 'Attention' "$($bNew.Count) écran(s) bleu(s) $t30" $bd 'Si cela se répète, mettez à jour les pilotes.' }
} elseif ($bsod.Count) { $known += "$($bsod.Count) écran(s) bleu(s), le dernier le $($bsod[0].TimeCreated.ToString('dd/MM'))" }
if ($pNew.Count) { Add-Point $sec 'Attention' "$($pNew.Count) arrêt(s) brutal(aux) $t30" "Dernier : $($pNew[0].TimeCreated.ToString('dd/MM/yyyy HH:mm')). Le PC s'est éteint sans passer par « Arrêter » (coupure, batterie vide, plantage)." 'Si vous n''avez pas forcé l''arrêt vous-même, surveillez la température et la batterie.' }
elseif ($power.Count) { $known += "$($power.Count) arrêt(s) brutal(aux), le dernier le $($power[0].TimeCreated.ToString('dd/MM'))" }
if ($dumps.Count)         { Add-Point $sec 'Info' "$($dumps.Count) rapport(s) de plantage enregistré(s)" "Dossier : $env:windir\Minidump" 'Utile si vous faites réparer le PC.' }

Prog 40
$ev = @(Get-WinEvent -FilterHashtable @{ LogName = 'System'; Level = 1, 2; StartTime = (Get-Date).AddDays(-7) } -MaxEvents 3000)
$evNew = @($ev | Where-Object { Test-NewEvent $_.TimeCreated })
$rows = @(); $rows = foreach ($g in ($evNew | Group-Object ProviderName, Id | Sort-Object Count -Descending | Select-Object -First 10)) {
    $e = $g.Group[0]
    $msg = ''
    if ($e.Message) { $msg = ($e.Message -split "`r?`n")[0]; if ($msg.Length -gt 160) { $msg = $msg.Substring(0, 160) + '…' } }
    [pscustomobject]@{ Nombre = $g.Count; Source = ($e.ProviderName -replace '^Microsoft-Windows-', ''); ID = $e.Id; 'Dernière fois' = $e.TimeCreated.ToString('dd/MM HH:mm'); Message = $msg }
}
if (@($rows).Count) { Add-Html $sec (Get-Table $rows @('Nombre', 'Source', 'ID', 'Dernière fois', 'Message') "Erreurs système les plus fréquentes ($t7)") }
# Seuil : 100 erreurs par semaine, ramené au temps passé depuis le dernier diagnostic (20 au minimum)
$evDays = 7; if ($SinceRun) { $evDays = [math]::Min(7, [math]::Max(1, ($RunStart - $SinceRun).TotalDays)) }
if ($evNew.Count -gt [math]::Max(20, 100 * $evDays / 7)) { Add-Point $sec 'Attention' "$($evNew.Count) erreurs système $t7" 'Ce nombre est élevé : consultez le tableau pour en connaître l''origine.' 'Les erreurs qui reviennent viennent souvent d''un pilote ou d''un service. Mettre à jour Windows et les pilotes règle beaucoup de cas.' }
elseif ($ev.Count -gt 100) { $known += "$($ev.Count - $evNew.Count) erreurs système sur 7 jours" }

Prog 75
$appCr = @(Get-WinEvent -FilterHashtable @{ LogName = 'Application'; ProviderName = 'Application Error'; Id = 1000; StartTime = (Get-Date).AddDays(-7) })
$rows = @(); $rows = foreach ($g in ($appCr | Group-Object { $_.Properties[0].Value } | Sort-Object Count -Descending)) {
    [pscustomobject]@{ Nom = $g.Name; Plantages = $g.Count; Nouveaux = @($g.Group | Where-Object { Test-NewEvent $_.TimeCreated }).Count; 'Dernier' = $g.Group[0].TimeCreated.ToString('dd/MM HH:mm') }
}
$appNew = @($rows | Where-Object { $_.Nouveaux } | Select-Object -First 10)
if ($appNew.Count) { Add-Html $sec (Get-Table $appNew @('Nom', 'Nouveaux', 'Plantages', 'Dernier') "Logiciels qui ont planté $t7 (« Plantages » : total sur 7 jours)") }
$often = @($rows | Where-Object { $_.Plantages -ge 5 })
$oftNew = @($often | Where-Object { $_.Nouveaux }); $oftOld = @($often | Where-Object { -not $_.Nouveaux })
if ($oftNew.Count) { Add-Point $sec 'Attention' 'Des logiciels plantent souvent' (($oftNew | ForEach-Object { "$($_.Nom) ($($_.Plantages) fois en 7 jours, le dernier le $($_.Dernier))" }) -join ', ') 'Mettez-les à jour ou réinstallez-les.' }
if ($oftOld.Count) { $known += 'plantages de ' + (($oftOld | ForEach-Object { $_.Nom }) -join ', ') }
if (-not @($sec.Points | Where-Object { $_.Niveau -in 'Critique', 'Attention' }).Count) { Add-Point $sec 'OK' $(if ($SinceRun) { "Rien de nouveau $t30" } else { 'Pas de plantage notable' }) '' '' }
if ($known.Count) { Add-Point $sec 'Info' 'Déjà signalé, et pas reproduit depuis' (($known -join ' ; ') + '.') 'Ces éléments ne comptent plus dans la note. S''ils réapparaissent, le prochain diagnostic les signalera.' }

# ---------------------------------------------------------------------
# 12. MATÉRIEL ET TEMPÉRATURES
# ---------------------------------------------------------------------
Step
$sec = New-Section 'hw' 'Matériel et températures' '🌡️'
# Température
$tz = @(Get-CimInstance -Namespace root\wmi -ClassName MSAcpi_ThermalZoneTemperature -ErrorAction SilentlyContinue)
Prog 20
if ($tz.Count) {
    $tmax = [math]::Round((($tz | Measure-Object CurrentTemperature -Maximum).Maximum / 10) - 273.15)
    if ($tmax -ge 90)     { Add-Point $sec 'Critique'  "Température très élevée : $tmax °C" '' 'Le PC chauffe trop : nettoyez les aérations, ne le posez pas sur un lit ou un canapé.' }
    elseif ($tmax -ge 80) { Add-Point $sec 'Attention' "Température élevée : $tmax °C" '' 'Vérifiez que les aérations ne sont pas bouchées.' }
    elseif ($tmax -gt 0)  { Add-Point $sec 'OK' "Température correcte : $tmax °C" '' '' }
} else { Add-Point $sec 'Info' 'Température non lisible sur ce PC' 'Windows ne donne pas accès au capteur.' '' }
# Mémoire RAM
Prog 40
$mods = @(Get-CimInstance Win32_PhysicalMemory)
$mrows = @(); $mrows = foreach ($m in $mods) { [pscustomobject]@{ Nom = [string]$m.DeviceLocator; Taille = ('{0} Go' -f [math]::Round($m.Capacity / 1GB)); Vitesse = $(if ($m.Speed) { "$($m.Speed) MHz" } else { '' }); Fabricant = [string]$m.Manufacturer } }
Add-Html $sec (Get-Table $mrows @('Nom', 'Taille', 'Vitesse', 'Fabricant') 'Barrettes de mémoire (RAM)')
$memEv = Get-WinEvent -FilterHashtable @{ LogName = 'System'; ProviderName = 'Microsoft-Windows-MemoryDiagnostics-Results' } -MaxEvents 1 -ErrorAction SilentlyContinue
$RamTested = $false
# MemTest86 : cherche ses rapports sur les clés et disques branchés, et garde le dernier résultat en mémoire pour ce PC
$MtFile = Join-Path $repDir ('Historique\' + $env:COMPUTERNAME + '.memtest.json')
$Mt = $null
try { $Mt = Get-Content -LiteralPath $MtFile -Raw -ErrorAction Stop | ConvertFrom-Json } catch {}
foreach ($dv in @(Get-CimInstance Win32_LogicalDisk -ErrorAction SilentlyContinue | Where-Object { $_.DriveType -in 2, 3 })) {
    foreach ($rf in @(Get-ChildItem -LiteralPath ($dv.DeviceID + '\EFI\BOOT') -Filter 'MemTest86-Report-*.*' -File -ErrorAction SilentlyContinue)) {
        if ($rf.Name -notmatch 'MemTest86-Report-(\d{8})-(\d{6})') { continue }
        $when = [datetime]::ParseExact($Matches[1] + $Matches[2], 'yyyyMMddHHmmss', $null)
        if ($Mt -and [datetime]$Mt.Date -ge $when) { continue }
        $txt = ''; try { $txt = Get-Content -LiteralPath $rf.FullName -Raw -ErrorAction Stop } catch { continue }
        $res = ''
        if ($txt -match '(?i)\bFAIL') { $res = 'FAIL' } elseif ($txt -match '(?i)\bPASS') { $res = 'PASS' }
        if (-not $res) { continue }
        $Mt = [pscustomobject]@{ Date = $when.ToString('s'); Result = $res; Partial = [bool]($txt -match '(?i)incomplete|aborted|partial') }
    }
}
if ($Mt) {
    try { New-Item -ItemType Directory -Force -Path (Split-Path $MtFile) | Out-Null; ConvertTo-Json -InputObject $Mt | Set-Content -LiteralPath $MtFile -Encoding UTF8 } catch {}
    $mtDate = ([datetime]$Mt.Date).ToString('dd/MM/yyyy')
    if (-not $memEv -or [datetime]$Mt.Date -gt $memEv.TimeCreated) {
        $RamTested = $true
        if ($Mt.Result -eq 'PASS') { Add-Point $sec 'OK' 'Dernier test de la mémoire (MemTest86) : aucune erreur' "Le $mtDate" '' }
        else { Add-Point $sec 'Critique' 'Le dernier test MemTest86 a trouvé des erreurs' "Le $mtDate" 'Une barrette de RAM est sans doute défectueuse, ou son réglage (EXPO/XMP) est trop poussé.' }
        $memEv = $null
    }
}
if ($memEv) {
    $RamTested = $true
    if ($memEv.Id -eq 1101 -or $memEv.Message -match '(?i)aucune erreur|no errors') { Add-Point $sec 'OK' 'Dernier test de la mémoire : aucune erreur' "Le $($memEv.TimeCreated.ToString('dd/MM/yyyy'))" '' }
    else { Add-Point $sec 'Critique' 'Le dernier test de la mémoire a trouvé des erreurs' "Le $($memEv.TimeCreated.ToString('dd/MM/yyyy'))" 'Une barrette de RAM est sans doute défectueuse : faites-la vérifier ou remplacer.' }
} elseif (-not $RamTested) { Add-Point $sec 'Info' 'Aucun test de la mémoire enregistré' 'Ni le test de Windows, ni un rapport MemTest86 sur une clé branchée.' 'Si vous avez fait un test avec MemTest86, branchez sa clé au prochain diagnostic. Sinon, le plan d''action vous propose de programmer un test.' }
# Erreurs matérielles signalées par Windows
Prog 60
$whea = @(Get-WinEvent -FilterHashtable @{ LogName = 'System'; ProviderName = 'Microsoft-Windows-WHEA-Logger'; StartTime = (Get-Date).AddDays(-30) } -ErrorAction SilentlyContinue)
$wNew = @($whea | Where-Object { Test-NewEvent $_.TimeCreated })
if ($whea.Count -and -not $wNew.Count) { Add-Point $sec 'Info' "$($whea.Count) erreur(s) matérielle(s) déjà signalée(s), aucune nouvelle" "La dernière date du $($whea[0].TimeCreated.ToString('dd/MM/yyyy'))." '' }
if ($wNew.Count) { Add-Point $sec 'Attention' "$($wNew.Count) erreur(s) matérielle(s) $(Get-SinceText 30)" 'Windows a signalé des erreurs du processeur, de la mémoire ou d''un bus.' 'Si le PC plante souvent, faites vérifier le matériel.' }
# Rapport détaillé de la batterie
Prog 75
$BatReport = ''
if (Get-CimInstance Win32_Battery) {
    try {
        New-Item -ItemType Directory -Force -Path $repDir -ErrorAction Stop | Out-Null
        $BatReport = 'Batterie_' + $env:COMPUTERNAME + '_' + (Get-Date -Format 'yyyy-MM-dd_HH-mm') + '.html'
        & powercfg.exe /batteryreport /output (Join-Path $repDir $BatReport) | Out-Null
        if (Test-Path (Join-Path $repDir $BatReport)) {
            Add-Html $sec (Get-Links 'Rapport détaillé de la batterie (créé par Windows)' @([pscustomobject]@{ Text = $BatReport; Url = (Join-Path $repDir $BatReport) }))
            # Seuls les 3 rapports de batterie les plus récents de ce PC sont gardés (ils ne s'accumulent plus)
            Get-ChildItem -LiteralPath $repDir -Filter ('Batterie_' + $env:COMPUTERNAME + '_*.html') -File -ErrorAction SilentlyContinue |
                Sort-Object LastWriteTime -Descending | Select-Object -Skip 3 | Remove-Item -Force -ErrorAction SilentlyContinue
        } else { $BatReport = '' }
    } catch { $BatReport = '' }
}

# ---------------------------------------------------------------------
# 13. EXTENSIONS DES NAVIGATEURS
# ---------------------------------------------------------------------
Step
$sec = New-Section 'brw' 'Extensions des navigateurs' '🧩'
$ExtBad = '(?i)coupon|shopping|\bdeals?\b|price ?(compar|track)|search ?(bar|tool|manager|protect)|new ?tab|pdf ?(convert|tool|editor|maker)|video download|youtube download|free vpn|vpn free|proxy|crypto|wallet|weather|horoscope|download manager'
function Get-ExtName($dir, $raw) {
    if ($raw -notmatch '^__MSG_(.+)__$') { return $raw }
    $key = $Matches[1]
    foreach ($loc in @('fr', 'en', 'en_US', 'en_GB')) {
        $f = Join-Path $dir ('_locales\' + $loc + '\messages.json')
        if (Test-Path -LiteralPath $f) {
            try {
                $j = Get-Content -LiteralPath $f -Raw -Encoding UTF8 | ConvertFrom-Json
                foreach ($pr in $j.PSObject.Properties) { if ($pr.Name -ieq $key) { return $pr.Value.message } }
            } catch {}
        }
    }
    return $raw
}
$chromium = @(
    @{ Nom = 'Google Chrome';  Dir = Join-Path $UserLocal 'Google\Chrome\User Data' },
    @{ Nom = 'Microsoft Edge'; Dir = Join-Path $UserLocal 'Microsoft\Edge\User Data' },
    @{ Nom = 'Brave';          Dir = Join-Path $UserLocal 'BraveSoftware\Brave-Browser\User Data' },
    @{ Nom = 'Opera';          Dir = Join-Path $UserAppData 'Opera Software\Opera Stable' },
    @{ Nom = 'Opera GX';       Dir = Join-Path $UserAppData 'Opera Software\Opera GX Stable' }
)
$extRows = New-Object System.Collections.ArrayList
$bi = 0
foreach ($b in $chromium) {
    $bi++; Prog $bi ($chromium.Count + 1)
    if (-not (Test-Path -LiteralPath $b.Dir)) { continue }
    $profiles = @(Get-Item -LiteralPath $b.Dir) + @(Get-ChildItem -LiteralPath $b.Dir -Directory -ErrorAction SilentlyContinue)
    foreach ($pf in $profiles) {
        $ed = Join-Path $pf.FullName 'Extensions'
        if (-not (Test-Path -LiteralPath $ed)) { continue }
        foreach ($ext in Get-ChildItem -LiteralPath $ed -Directory -ErrorAction SilentlyContinue) {
            if ($ext.Name -eq 'Temp') { continue }
            $ver = Get-ChildItem -LiteralPath $ext.FullName -Directory -ErrorAction SilentlyContinue | Sort-Object LastWriteTime -Descending | Select-Object -First 1
            if (-not $ver) { continue }
            $mf = Join-Path $ver.FullName 'manifest.json'
            if (-not (Test-Path -LiteralPath $mf)) { continue }
            try { $man = Get-Content -LiteralPath $mf -Raw -Encoding UTF8 | ConvertFrom-Json } catch { continue }
            $nm = Get-ExtName $ver.FullName ([string]$man.name)
            $why = @(); $lvl = 'Info'
            $upd = [string]$man.update_url
            if (-not $upd -or $upd -notmatch '(?i)google|microsoft|opera|brave') { $why += 'installée hors de la boutique officielle'; $lvl = 'Attention' }
            if ($nm -match $ExtBad) { $why += 'type souvent utilisé pour la pub ou l''espionnage'; $lvl = 'Attention' }
            $prof = $pf.Name; if ($pf.FullName -eq $b.Dir) { $prof = '' }
            [void]$extRows.Add([pscustomobject]@{ Niveau = $lvl; Nom = $nm; Navigateur = (($b.Nom + ' ' + $prof).Trim()); Raison = ($why -join ' · ') })
        }
    }
}
# Firefox
$ffRoot = Join-Path $UserAppData 'Mozilla\Firefox\Profiles'
if (Test-Path -LiteralPath $ffRoot) {
    foreach ($pf in Get-ChildItem -LiteralPath $ffRoot -Directory -ErrorAction SilentlyContinue) {
        $ej = Join-Path $pf.FullName 'extensions.json'
        if (-not (Test-Path -LiteralPath $ej)) { continue }
        try { $j = Get-Content -LiteralPath $ej -Raw -Encoding UTF8 | ConvertFrom-Json } catch { continue }
        foreach ($ad in @($j.addons | Where-Object { $_.type -eq 'extension' -and $_.location -eq 'app-profile' -and -not ([string]$_.id -match '@mozilla\.(org|com)$' -and [int]$_.signedState -ge 3) })) {
            $nm = [string]$ad.defaultLocale.name
            $lvl = 'Info'; $why = ''
            if ($nm -match $ExtBad) { $lvl = 'Attention'; $why = 'type souvent utilisé pour la pub ou l''espionnage' }
            [void]$extRows.Add([pscustomobject]@{ Niveau = $lvl; Nom = $nm; Navigateur = 'Firefox'; Raison = $why })
        }
    }
}
Add-Html $sec (Get-Table $extRows @('Niveau', 'Nom', 'Navigateur', 'Raison') 'Extensions installées')
$nb = @($extRows | Where-Object { $_.Niveau -eq 'Attention' }).Count
if ($nb) { Add-Point $sec 'Attention' "$nb extension(s) à vérifier" (Get-Names $extRows 'Attention') 'Si vous ne les reconnaissez pas ou ne vous en servez pas, supprimez-les depuis le menu Extensions du navigateur.' @($extRows | Where-Object { $_.Niveau -eq 'Attention' } | ForEach-Object { if ($_.Navigateur -like 'Firefox*') { 'Firefox' } elseif ($_.Navigateur -like '*Edge*') { 'Edge' } else { 'Chrome' } } | Select-Object -Unique | ForEach-Object { [pscustomobject]@{ Text = "Comment faire dans $_"; Url = @{ Firefox = 'https://support.mozilla.org/fr/kb/disable-or-remove-add-ons'; Edge = 'https://support.microsoft.com/fr-fr/edge/add-turn-off-or-remove-extensions-in-microsoft-edge'; Chrome = 'https://support.google.com/chrome/answer/2664769?hl=fr' }[$_] } }) }
elseif ($extRows.Count) { Add-Point $sec 'OK' "$($extRows.Count) extension(s), rien de suspect" '' '' }
else { Add-Point $sec 'OK' 'Aucune extension de navigateur trouvée' '' '' }

# ---------------------------------------------------------------------
# 14. VITESSE DU PC
# ---------------------------------------------------------------------
Step
$sec = New-Section 'perf' 'Vitesse du PC' '⚡'
function Get-EvData($e) {
    $h = @{}
    try { foreach ($d in ([xml]$e.ToXml()).Event.EventData.Data) { $h[[string]$d.Name] = [string]$d.'#text' } } catch {}
    return $h
}
$ncpu = [Environment]::ProcessorCount
# Durée du démarrage (journal de performances de Windows)
Prog 5
$perfLog = 'Microsoft-Windows-Diagnostics-Performance/Operational'
$bootEv  = @(Get-WinEvent -FilterHashtable @{ LogName = $perfLog; Id = 100; StartTime = (Get-Date).AddDays(-60) } -MaxEvents 10 -ErrorAction SilentlyContinue)
$BootSec = $null; $BootTxt = 'Inconnue'
if ($bootEv.Count) {
    $bd      = Get-EvData $bootEv[0]
    $BootSec = [math]::Round([double]$bd['BootTime'] / 1000)
    $mainSec = [math]::Round([double]$bd['MainPathBootTime'] / 1000)
    $avgSec  = [math]::Round((@($bootEv | ForEach-Object { [double](Get-EvData $_)['BootTime'] }) | Measure-Object -Average).Average / 1000)
    $BootTxt = "$BootSec s (bureau affiché après $mainSec s) · moyenne $avgSec s sur $($bootEv.Count) démarrage(s)"
    $bdet = "Dernier démarrage complet le $($bootEv[0].TimeCreated.ToString('dd/MM/yyyy')) : $BootSec s avant que le PC soit vraiment utilisable."
    if ($BootSec -ge 180)    { Add-Point $sec 'Critique'  "Démarrage très lent : $BootSec secondes" $bdet 'Coupez les programmes inutiles dans l''onglet Démarrage du logiciel. Sur un disque dur classique, passer à un SSD améliore nettement les performances.' }
    elseif ($BootSec -ge 90) { Add-Point $sec 'Attention' "Démarrage lent : $BootSec secondes" $bdet 'Coupez les programmes inutiles dans l''onglet Démarrage du logiciel.' }
    else                     { Add-Point $sec 'OK' "Démarrage rapide : $BootSec secondes" $bdet '' }
} else {
    Add-Point $sec 'Info' 'Durée du démarrage inconnue' 'Windows n''a pas enregistré de démarrage complet ces 60 derniers jours (le « démarrage rapide » de Windows n''en enregistre pas toujours).' ''
}
# Ce qui ralentit le démarrage (programmes = 101, services = 103)
Prog 25
$slowEv = @(Get-WinEvent -FilterHashtable @{ LogName = $perfLog; Id = 101, 103; StartTime = (Get-Date).AddDays(-60) } -MaxEvents 300 -ErrorAction SilentlyContinue)
$slowLim = [datetime]::MinValue; if ($bootEv.Count -ge 3) { $slowLim = $bootEv[2].TimeCreated.AddMinutes(-15) }
$slowRows = @(); $slowRows = foreach ($g in ($slowEv | ForEach-Object {
        $dd = Get-EvData $_
        $fn = $dd['FriendlyName']; if (-not $fn) { $fn = $dd['Name'] }
        [pscustomobject]@{ Nom = $fn; Fichier = $dd['Name']; Ms = [double]$dd['TotalTime']; Type = $(if ($_.Id -eq 103) { 'Service' } else { 'Programme' }); Quand = $_.TimeCreated }
    } | Where-Object { $_.Nom } | Group-Object Nom | Sort-Object Count -Descending | Select-Object -First 8)) {
    $avgMs = ($g.Group | Measure-Object Ms -Average).Average
    $lvl = 'Info'; if ($g.Count -ge 3 -and ($g.Group | Measure-Object Quand -Maximum).Maximum -ge $slowLim) { $lvl = 'Attention' }
    [pscustomobject]@{ Niveau = $lvl; Nom = $g.Name; Type = $g.Group[0].Type; Fois = $g.Count; 'Temps moyen' = ('{0:N1} s' -f ($avgMs / 1000)); Fichier = $g.Group[0].Fichier }
}
Add-Html $sec (Get-Table $slowRows @('Niveau', 'Nom', 'Type', 'Fois', 'Temps moyen', 'Fichier') 'Ce qui a ralenti le démarrage (60 derniers jours)')
$nSlow = @($slowRows | Where-Object { $_.Niveau -eq 'Attention' }).Count
if ($nSlow) { Add-Point $sec 'Attention' "$nSlow programme(s) ou service(s) ralentissent souvent le démarrage" (Get-Names $slowRows 'Attention') 'Coupez dans l''onglet Démarrage ceux dont vous n''avez pas besoin dès l''allumage.' }

# Charge du processeur : 3 mesures, une par seconde
Prog 45
$cpuS = @()
$pp0 = Get-CimInstance Win32_PerfFormattedData_PerfProc_Process -ErrorAction SilentlyContinue
for ($i = 0; $i -lt 3; $i++) {
    Start-Sleep -Milliseconds 1000
    $v = (Get-CimInstance Win32_PerfFormattedData_PerfOS_Processor -Filter "Name='_Total'" -ErrorAction SilentlyContinue).PercentProcessorTime
    if ($null -ne $v) { $cpuS += [double]$v }
    Prog (50 + $i * 8)
}
$CpuLoad = $null; if ($cpuS.Count) { $CpuLoad = [math]::Round(($cpuS | Measure-Object -Average).Average) }
$pp = @(Get-CimInstance Win32_PerfFormattedData_PerfProc_Process -ErrorAction SilentlyContinue | Where-Object { $_.Name -ne '_Total' -and $_.Name -ne 'Idle' -and [int]$_.IDProcess -ne $MyPid -and [int]$_.IDProcess -gt 4 })
# Ressources par programme (processeur + mémoire, regroupés par nom)
Prog 75
$res = @{}
foreach ($p in $pp) {
    $n = ([string]$p.Name -replace '#\d+$', '')
    if (-not $res.ContainsKey($n)) { $res[$n] = [pscustomobject]@{ Nom = $n; Cpu = 0.0; Mem = 0.0 } }
    $res[$n].Cpu += [double]$p.PercentProcessorTime / $ncpu
    $res[$n].Mem += [double]$p.WorkingSetPrivate
}
$topMem = @($res.Values | Sort-Object Mem -Descending | Select-Object -First 6)
$topCpu = @($res.Values | Where-Object { $_.Cpu -ge 5 } | Sort-Object Cpu -Descending | Select-Object -First 4)
$topRows = @(); $topRows = foreach ($r in (@($topCpu) + @($topMem) | Sort-Object Nom -Unique | Sort-Object Mem -Descending)) {
    [pscustomobject]@{ Nom = $r.Nom; Processeur = ('{0:N0} %' -f $r.Cpu); 'Mémoire' = (Fmt-Size $r.Mem) }
}
Add-Html $sec (Get-Table $topRows @('Nom', 'Processeur', 'Mémoire') 'Programmes qui utilisent le plus de ressources en ce moment')
if ($null -ne $CpuLoad) {
    $who = (@($topCpu | Select-Object -First 3 | ForEach-Object { '{0} ({1:N0} %)' -f $_.Nom, $_.Cpu }) -join ', ')
    if ($CpuLoad -ge 80)     { Add-Point $sec 'Attention' "Processeur très occupé : $CpuLoad %" $(if ($who) { "Les plus gourmands : $who" } else { '' }) 'Fermez les programmes gourmands. Si c''est un programme que vous ne connaissez pas, faites une analyse antivirus complète.' }
    elseif ($CpuLoad -ge 50) { Add-Point $sec 'Info' "Processeur assez occupé : $CpuLoad %" $(if ($who) { "Les plus gourmands : $who" } else { '' }) '' }
}
# Quantité de mémoire
$osP    = Get-CimInstance Win32_OperatingSystem
$ramGo  = [math]::Round($osP.TotalVisibleMemorySize / 1MB, 1)
$ramPct = [math]::Round((1 - $osP.FreePhysicalMemory / $osP.TotalVisibleMemorySize) * 100)
if ($ramGo -lt 3.5)   { Add-Point $sec 'Attention' "Peu de mémoire : $ramGo Go" 'Windows 11 est lent avec moins de 4 Go.' 'Ajouter de la mémoire (RAM) est souvent possible et peu cher : renseignez-vous pour votre modèle.' }
elseif ($ramGo -lt 7) { Add-Point $sec 'Info' "Mémoire un peu juste : $ramGo Go" '8 Go, c''est le minimum confortable aujourd''hui.' 'Si le PC rame avec plusieurs onglets ouverts, ajouter de la RAM aidera.' }
# Type du disque de Windows
Prog 85
$sysMedia = ''
try {
    $sysDiskNo = (Get-Partition -DriveLetter ($env:SystemDrive.TrimEnd(':')) -ErrorAction Stop).DiskNumber
    $sysMedia  = [string](Get-PhysicalDisk | Where-Object { [string]$_.DeviceId -eq [string]$sysDiskNo } | Select-Object -First 1).MediaType
} catch {}
$diskTxt = switch ($sysMedia) { 'SSD' { 'SSD (rapide)' } 'HDD' { 'Disque dur classique (HDD, lent)' } default { 'Inconnu' } }
if ($sysMedia -eq 'HDD') { Add-Point $sec 'Attention' 'Windows est installé sur un disque dur classique (HDD)' 'Ce type de disque est la première cause de lenteur sur un PC récent.' 'Passer à un SSD rend le PC 3 à 5 fois plus rapide au démarrage et à l''ouverture des logiciels.' }
# Mode d'alimentation
$planTxt = ''
try {
    $pl = (& powercfg.exe /getactivescheme) -join ' '
    $mg = [regex]::Match($pl, '([0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12})\s*\(([^)]+)\)')
    if ($mg.Success) {
        $planTxt = $mg.Groups[2].Value
        if ($mg.Groups[1].Value -eq 'a1841308-3541-4fab-bc81-f71556f20b4a') { Add-Point $sec 'Info' 'Le PC est en mode « Économie d''énergie »' 'Ce mode ralentit volontairement le processeur.' 'Panneau de configuration → Options d''alimentation → Utilisation normale, si le PC est branché.' }
    }
} catch {}
Add-Html $sec (Get-KV @(
    ,@('Durée du démarrage', $BootTxt)
    ,@('Processeur', ("$(($cpu.Name -replace '\s+', ' ').Trim()) · $ncpu cœurs logiques"))
    ,@('Charge du processeur', $(if ($null -ne $CpuLoad) { "$CpuLoad %" } else { 'Inconnue' }))
    ,@('Mémoire (RAM)', "$ramGo Go - $ramPct % utilisée")
    ,@('Disque de Windows', $diskTxt)
    ,@('Mode d''alimentation', $(if ($planTxt) { $planTxt } else { 'Inconnu' }))
))
$PerfBad = @($sec.Points | Where-Object { $_.Niveau -eq 'Critique' -or $_.Niveau -eq 'Attention' }).Count
if (-not $PerfBad -and -not @($sec.Points | Where-Object { $_.Niveau -eq 'OK' }).Count) { Add-Point $sec 'OK' 'Rien ne ralentit le PC en ce moment' '' '' }

# ---------------------------------------------------------------------
# 11. MISES À JOUR DES LOGICIELS (winget)
# ---------------------------------------------------------------------
function Parse-Winget([string]$text) {
    $lines = @($text -split "`n" | ForEach-Object { ($_.TrimEnd("`r") -split "`r")[-1].TrimEnd() })
    $sep = -1
    for ($i = 0; $i -lt $lines.Count; $i++) { if ($lines[$i] -match '^-{10,}$') { $sep = $i; break } }
    if ($sep -lt 1) { return @() }
    $starts = @([regex]::Matches($lines[$sep - 1], '\S+') | ForEach-Object { $_.Index })
    if ($starts.Count -lt 4) { return @() }
    $out = New-Object System.Collections.ArrayList
    for ($i = $sep + 1; $i -lt $lines.Count; $i++) {
        $l = $lines[$i]
        if ($l.Length -le $starts[3]) { break }
        $f = @()
        for ($k = 0; $k -lt $starts.Count; $k++) {
            $a = $starts[$k]
            $b = $l.Length; if ($k + 1 -lt $starts.Count) { $b = [math]::Min($starts[$k + 1], $l.Length) }
            if ($a -ge $l.Length) { $f += '' } else { $f += $l.Substring($a, $b - $a).Trim() }
        }
        if ($f[1] -and $f[1] -notmatch '\s' -and $f[3]) {
            [void]$out.Add([pscustomobject]@{ Nom = $f[0]; Id = $f[1]; Version = $f[2]; Nouvelle = $f[3] })
        }
    }
    return $out
}

function Install-Upgrade($u, [int]$idx, [int]$tot) {
    $name = $u.Nom
    Send-Ui 'activity' ('Mise à jour {0}/{1} : {2}' -f $idx, $tot, $name)
    $x = Invoke-WingetUpgrade $wg.Source $u.Id $name $UserSid $UserProfile { [bool]($Ui -and $Ui.Cancel) } ([string]$u.Nouvelle)
    Send-Ui 'activity' ''
    if ($x.Cancelled) { Test-Cancel }
    if ($x.NotApplicable) { Add-WingetSkip $UpdSkipFile $u.Id $name $u.Nouvelle $x.Msg $x.Url }   # ne sera plus reproposé pour cette version
    if ($x.Ok -and $x.Url) { Write-Host ('{0}/{1}  {2} : {3}' -f $idx, $tot, $name, $x.Msg) -ForegroundColor Yellow; $script:UpdFail[$u.Id] = [pscustomobject]@{ Nom = $name; Msg = $x.Msg; Url = $x.Url }; return $false }
    if ($x.Ok) { Write-Host ('{0}/{1}  {2} : {3} mis à jour ({4})' -f $idx, $tot, $name, $G.Chk, $u.Nouvelle) -ForegroundColor Green; return $true }
    Write-Host ('{0}/{1}  {2} : × pas installé. {3}' -f $idx, $tot, $name, $x.Msg) -ForegroundColor Red
    $script:UpdFail[$u.Id] = [pscustomobject]@{ Nom = $name; Msg = $x.Msg; Url = $x.Url }
    return $false
}

# Fin de la partie 1
Finish-Steps
Start-Sleep -Milliseconds 900

# =====================================================================
#  PARTIE 2 : MISES À JOUR DES LOGICIELS
# =====================================================================
$secUpd   = New-Section 'upd' 'Mises à jour des logiciels' '🔄'
$Upgrades = @()
$UpdState = 'non vérifié'
$UpdInstalled = 0
$UpdSkip = @(); $UpdSkipFile = Join-Path $Root 'Rapports\Historique\MajSansEffet.json'   # annoncées par winget mais impossibles à installer
Start-Phase 'PARTIE 3 / 5   ·   INTERNET ET MISES À JOUR' @('Connexion Internet', 'Wi-Fi et réseau local', 'Vitesse Internet', 'Outil de mise à jour (winget)', 'Logiciels installés', 'Windows et pilotes')

# Étape 1 : Internet
$script:Cur = 0; Draw-Step 0 'run' 30; Park
$Online = Test-Net
if ($Online) { Draw-Step 0 'done' 100 } else { Draw-Step 0 'fail' 100 }
$script:Done = 1; Draw-Total

# Étape 2 : Wi-Fi et réseau local (signal, bande, réponse de la box)
$secNet = New-Section 'inet' 'Internet et Wi-Fi' '📶'
$script:Cur = 1; Draw-Step 1 'run' 5; Park
function Test-Ping([string]$target, [int]$count) {
    $ok = @(); $sent = 0
    $pg = New-Object System.Net.NetworkInformation.Ping
    for ($i = 0; $i -lt $count; $i++) {
        $sent++
        try { $r = $pg.Send($target, 1000); if ($r.Status -eq 'Success') { $ok += [double]$r.RoundtripTime } } catch {}
        Start-Sleep -Milliseconds 150
    }
    $avg = $null; if ($ok.Count) { $avg = [math]::Round(($ok | Measure-Object -Average).Average) }
    return [pscustomobject]@{ Moy = $avg; Perte = [math]::Round(($sent - $ok.Count) / $sent * 100) }
}
$upAd   = @(Get-NetAdapter -Physical -ErrorAction SilentlyContinue | Where-Object { $_.Status -eq 'Up' })
$wifiAd = @($upAd | Where-Object { $_.NdisPhysicalMedium -eq 9 -or $_.NdisPhysicalMedium -eq 1 -or $_.InterfaceDescription -match '(?i)wi-?fi|wireless|802\.11|wlan' })
$ethAd  = @($upAd | Where-Object { $wifiAd -notcontains $_ })
$ConnTxt = 'Aucune'
if ($ethAd.Count)      { $ConnTxt = "Câble (Ethernet) · $($ethAd[0].LinkSpeed)" }
elseif ($wifiAd.Count) { $ConnTxt = 'Wi-Fi' }
$Wifi = $null
if ($wifiAd.Count -and -not $ethAd.Count) {
    Prog 20
    $wt = (& netsh.exe wlan show interfaces 2>&1) -join "`n"
    $mS = [regex]::Match($wt, '(?im)^\s*Signal\s*:\s*(\d+)\s*%')
    if ($mS.Success) {
        $ch = 0; $mC = [regex]::Match($wt, '(?im)^\s*(Canal|Channel)\s*:\s*(\d+)'); if ($mC.Success) { $ch = [int]$mC.Groups[2].Value }
        $band = ''; $mB = [regex]::Match($wt, '(?im)^\s*(Bande|Band)\s*:\s*([\d.,]+\s*GHz)'); if ($mB.Success) { $band = $mB.Groups[2].Value }
        if (-not $band -and $ch) { if ($ch -le 14) { $band = '2,4 GHz' } else { $band = '5 GHz' } }
        $ssid = ''; $mN = [regex]::Match($wt, '(?im)^\s*SSID\s*:\s*(.+?)\s*$'); if ($mN.Success) { $ssid = $mN.Groups[1].Value }
        $radio = ''; $mR = [regex]::Match($wt, '(?im)^\s*(Type de radio|Radio type)\s*:\s*(.+?)\s*$'); if ($mR.Success) { $radio = $mR.Groups[2].Value }
        $rx = ''; $mX = [regex]::Match($wt, '(?im)^\s*(D.bit de r.ception|Receive rate)[^:]*:\s*([\d.,]+)'); if ($mX.Success) { $rx = $mX.Groups[2].Value }
        $Wifi = [pscustomobject]@{ Signal = [int]$mS.Groups[1].Value; Bande = $band; Reseau = $ssid; Norme = $radio; Debit = $rx }
        $ConnTxt = "Wi-Fi « $ssid »"
        $wdet = "Réseau « $ssid » · signal $($Wifi.Signal) % · $band"
        if ($Wifi.Signal -lt 40)     { Add-Point $secNet 'Attention' "Signal Wi-Fi faible : $($Wifi.Signal) %" $wdet 'Rapprochez le PC de la box (les murs et les étages bloquent le Wi-Fi). Un répéteur ou des prises CPL peuvent aider.' }
        elseif ($Wifi.Signal -lt 60) { Add-Point $secNet 'Info' "Signal Wi-Fi moyen : $($Wifi.Signal) %" $wdet 'Plus près de la box, la connexion sera plus rapide et plus stable.' }
        else                         { Add-Point $secNet 'OK' "Bon signal Wi-Fi : $($Wifi.Signal) %" $wdet '' }
        if ($band -match '^2') { Add-Point $secNet 'Info' 'Wi-Fi connecté en 2,4 GHz' 'Cette bande porte loin mais elle est lente et souvent encombrée.' 'Si votre box propose un réseau 5 GHz, connectez-vous dessus : c''est souvent 3 à 5 fois plus rapide (près de la box).' }
    } elseif ($wt -match '(?i)location|localisation|emplacement') {
        Add-Point $secNet 'Info' 'Détails du Wi-Fi non lisibles' 'Windows demande d''activer la localisation pour lire le signal Wi-Fi.' 'Paramètres → Confidentialité et sécurité → Localisation, si vous voulez ce détail au prochain diagnostic.'
    }
}
Prog 55
$gw = (Get-NetRoute -DestinationPrefix '0.0.0.0/0' -ErrorAction SilentlyContinue | Sort-Object RouteMetric | Select-Object -First 1).NextHop
$GwPing = $null
if ($gw -and $gw -ne '0.0.0.0') {
    $GwPing = Test-Ping $gw 10
    if ($GwPing.Perte -ge 20) { Add-Point $secNet 'Attention' "Connexion à la box instable : $($GwPing.Perte) % de réponses perdues" "Box : $gw" 'Souvent un Wi-Fi trop faible ou perturbé. Essayez plus près de la box ou avec un câble.' }
    elseif ($GwPing.Moy -ge 50) { Add-Point $secNet 'Attention' "La box répond lentement : $($GwPing.Moy) ms" "Box : $gw (normalement moins de 10 ms)" 'Redémarrez la box. Si cela continue, rapprochez-vous ou utilisez un câble.' }
} elseif (-not $upAd.Count) {
    Add-Point $secNet 'Attention' 'Le PC n''est connecté à aucun réseau' '' 'Branchez un câble ou connectez-vous au Wi-Fi (icône réseau en bas à droite).'
}
Draw-Step 1 'done' 100; $script:Done = 2; Draw-Total; Park

# Étape 3 : vitesse Internet (latence, débit descendant et montant)
$script:Cur = 2
$Down = $null; $Up = $null; $NetPing = $null; $Metered = $false
# Partage de connexion d'un téléphone, forfait limité : la mesure consommerait trop de données
try {
    [void][Windows.Networking.Connectivity.NetworkInformation, Windows.Networking.Connectivity, ContentType = WindowsRuntime]
    $Metered = [string][Windows.Networking.Connectivity.NetworkInformation]::GetInternetConnectionProfile().GetConnectionCost().NetworkCostType -in 'Fixed', 'Variable'
} catch {}
if ($Online -and -not $Metered -and -not (Test-Off 'StepSpeed')) {
    Draw-Step 2 'run' 2; Park
    try { [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor 3072 } catch {}
    $NetPing = Test-Ping '1.1.1.1' 6
    Prog 8
    # Débit descendant : 4 connexions en parallèle, 8 secondes au plus, moins dès que le débit est stable (une seule connexion sous-estime la fibre).
    # Plusieurs serveurs de test : si l'un refuse (ex. « 429 : trop de demandes »), on passe au suivant.
    $NetErr = ''; $NetServer = ''
    try { Add-Type -AssemblyName System.Net.Http } catch {}
    $DownServers = @(
        @{ Name = 'OVHcloud';   Url = 'https://proof.ovh.net/files/100Mb.dat' }
        @{ Name = 'Cloudflare'; Url = 'https://speed.cloudflare.com/__down?bytes=25000000' }
        @{ Name = 'Tele2';      Url = 'http://speedtest.tele2.net/100MB.zip' }
    )
    $hc = $null
    try {
        $hh = New-Object System.Net.Http.HttpClientHandler
        $hc = New-Object System.Net.Http.HttpClient($hh)
        $hc.Timeout = [TimeSpan]::FromSeconds(6)   # attente de la réponse du serveur, pas du fichier
        [void]$hc.DefaultRequestHeaders.UserAgent.TryParseAdd('DiagnosticPC/6.01')
        [Net.ServicePointManager]::DefaultConnectionLimit = 16
    } catch { $NetErr = 'Outil de mesure indisponible : ' + $_.Exception.Message }
    # Ouvre une connexion de téléchargement ; renvoie le flux, ou $null avec la raison dans $script:LastHttpErr
    function Open-Down([string]$url) {
        $script:LastHttpErr = ''
        try {
            $rsp = $hc.GetAsync($url, [System.Net.Http.HttpCompletionOption]::ResponseHeadersRead).GetAwaiter().GetResult()
            if (-not $rsp.IsSuccessStatusCode) {
                $code = [int]$rsp.StatusCode
                $script:LastHttpErr = $(if ($code -eq 429) { 'trop de demandes (429)' } else { "erreur $code" })
                $rsp.Dispose(); return $null
            }
            return $rsp.Content.ReadAsStreamAsync().GetAwaiter().GetResult()
        } catch {
            $m = $_.Exception; while ($m.InnerException) { $m = $m.InnerException }
            $script:LastHttpErr = $m.Message; return $null
        }
    }
    $tried = @()
    if ($hc) {
        foreach ($srv in $DownServers) {
            Test-Cancel
            $first = Open-Down $srv.Url
            if (-not $first) { $tried += ($srv.Name + ' : ' + $script:LastHttpErr); continue }
            $streams = New-Object System.Collections.ArrayList; [void]$streams.Add($first)
            for ($c = 1; $c -lt 4; $c++) { $more = Open-Down $srv.Url; if ($more) { [void]$streams.Add($more) } }
            $bufs = @{}; $tasks = @{}
            $tot = 0L; $sw = [Diagnostics.Stopwatch]::StartNew(); $k = 0; $marks = New-Object System.Collections.ArrayList
            try {
                while ($sw.Elapsed.TotalSeconds -lt 8 -and ($tot -lt 250MB -or $sw.Elapsed.TotalSeconds -lt 2.2) -and $streams.Count) {
                    # Un repère par demi-seconde : deux secondes de suite au même débit suffisent
                    $now = $sw.Elapsed.TotalSeconds
                    if ($now -ge 0.5 * ($marks.Count + 1)) {
                        [void]$marks.Add(@($now, $tot)); $n0 = $marks.Count - 1
                        if ($now -ge 3 -and $n0 -ge 4) {
                            $v1 = ($marks[$n0][1] - $marks[$n0 - 2][1]) / ($marks[$n0][0] - $marks[$n0 - 2][0]); $v0 = ($marks[$n0 - 2][1] - $marks[$n0 - 4][1]) / ($marks[$n0 - 2][0] - $marks[$n0 - 4][0])
                            if ($v0 -gt 0 -and [math]::Abs($v1 - $v0) / $v0 -lt 0.07) { break }
                        }
                    }
                    foreach ($st in @($streams)) {
                        if (-not $tasks.ContainsKey($st)) {
                            if (-not $bufs.ContainsKey($st)) { $bufs[$st] = New-Object byte[] 262144 }
                            $tasks[$st] = $st.ReadAsync($bufs[$st], 0, 262144)
                        }
                    }
                    $arr = [System.Threading.Tasks.Task[]]@($tasks.Values)
                    [void][System.Threading.Tasks.Task]::WaitAny($arr, 250)
                    foreach ($st in @($tasks.Keys)) {
                        $t = $tasks[$st]
                        if (-not $t.IsCompleted) { continue }
                        $tasks.Remove($st)
                        $n = 0; if (-not $t.IsFaulted) { $n = $t.Result }
                        if ($n -gt 0) { $tot += $n }
                        else {
                            # Fichier terminé ou connexion coupée : on en rouvre une si le temps le permet
                            try { $st.Dispose() } catch {}; [void]$streams.Remove($st)
                            if ($sw.Elapsed.TotalSeconds -lt 7) { $re = Open-Down $srv.Url; if ($re) { [void]$streams.Add($re) } }
                        }
                    }
                    $k++; if ($k % 4 -eq 0) { Prog ([int](8 + $sw.Elapsed.TotalSeconds * 7)) }
                }
            } catch {}
            $el = $sw.Elapsed.TotalSeconds
            foreach ($st in @($streams)) { try { $st.Dispose() } catch {} }
            # Moins de 2 secondes ou moins de 1 Mo : mesure pas fiable, on essaie le serveur suivant
            if ($tot -ge 1MB -and $el -ge 2) {
                # La première demi-seconde (démarrage des connexions) ne compte pas
                $m0 = @(0.0, 0L); if ($marks.Count -and ($el - $marks[0][0]) -ge 1.5 -and $tot -gt $marks[0][1]) { $m0 = $marks[0] }
                $Down = [math]::Round(($tot - $m0[1]) * 8 / ($el - $m0[0]) / 1e6, 1); $NetServer = $srv.Name; break
            }
            $tried += ($srv.Name + ' : mesure interrompue')
        }
        if ($null -eq $Down -and -not $NetErr) { $NetErr = 'Aucun serveur de test n''a répondu (' + ($tried -join ' · ') + ').' }
    }
    Prog 65
    # Débit montant : on envoie des données de test pendant 4 secondes au plus (50 Mo, ou une seconde sur une connexion très rapide).
    # Le temps est compté jusqu'à la réponse du serveur, pour ne pas mesurer seulement la mémoire tampon de Windows.
    try {
        $ub = New-Object byte[] 65536; (New-Object Random).NextBytes($ub)
        $rq = [Net.HttpWebRequest]::Create('https://speed.cloudflare.com/__up')
        $rq.Method = 'POST'; $rq.ContentType = 'application/octet-stream'; $rq.UserAgent = 'DiagnosticPC/6.01'
        $rq.SendChunked = $true; $rq.AllowWriteStreamBuffering = $false; $rq.Timeout = 20000; $rq.ReadWriteTimeout = 20000
        $sw = [Diagnostics.Stopwatch]::StartNew(); $sent = 0L; $k = 0
        $rs = $rq.GetRequestStream()
        while ($sw.Elapsed.TotalSeconds -lt 4 -and ($sent -lt 50MB -or $sw.Elapsed.TotalSeconds -lt 1)) {
            $rs.Write($ub, 0, $ub.Length); $sent += $ub.Length; $k++
            if ($k % 20 -eq 0) { Prog ([int](65 + $sw.Elapsed.TotalSeconds * 8)) }
        }
        $rs.Close(); $rq.GetResponse().Close()
        $el = $sw.Elapsed.TotalSeconds
        if ($sent -gt 0 -and $el -ge 0.5) { $Up = [math]::Round($sent * 8 / $el / 1e6, 1) }
    } catch {}
    if ($hc) { try { $hc.Dispose() } catch {} }
    if ($null -ne $Down) { Draw-Step 2 'done' 100 } else { Draw-Step 2 'fail' 100 }
} else { Draw-Step 2 'skip' 0 }
$script:Done = 3; Draw-Total; Park

$fr = [Globalization.CultureInfo]::GetCultureInfo('fr-FR')
function Fmt-Mbps($v) { if ($null -eq $v) { return 'Non mesuré' }; return ($v.ToString('N1', $fr) + ' Mbit/s') }
if (-not $Online) {
    Add-Point $secNet 'Info' 'Pas d''Internet : vitesse non mesurée' '' 'Connectez le PC à Internet puis relancez le diagnostic.'
} elseif ($Metered -and -not (Test-Off 'StepSpeed')) {
    Add-Point $secNet 'Info' 'Vitesse Internet non mesurée' 'Windows indique une connexion limitée (partage de téléphone ou forfait) : la mesure consommerait trop de données.' ''
} elseif (Test-Off 'StepSpeed') {
    Add-Point $secNet 'Info' 'Vitesse Internet non mesurée' 'Cette mesure est désactivée dans l''onglet Paramètres.' ''
} elseif ($null -ne $Down) {
    $sdet = "Réception $(Fmt-Mbps $Down) · envoi $(Fmt-Mbps $Up)"
    if ($Down -lt 3)      { Add-Point $secNet 'Attention' "Internet très lent : $(Fmt-Mbps $Down)" $sdet 'Redémarrez la box. Si le PC est en Wi-Fi, rapprochez-vous de la box ou essayez un câble. Si rien ne change, contactez votre fournisseur d''accès.' }
    elseif ($Down -lt 10) { Add-Point $secNet 'Info' "Internet lent : $(Fmt-Mbps $Down)" "$sdet. Les vidéos HD et les gros téléchargements seront difficiles." 'Essayez plus près de la box ou avec un câble pour voir si le Wi-Fi est en cause.' }
    else                  { Add-Point $secNet 'OK' "Bonne vitesse Internet : $(Fmt-Mbps $Down)" $sdet '' }
    if ($NetPing -and $NetPing.Moy -ge 100) { Add-Point $secNet 'Attention' "Temps de réponse élevé : $($NetPing.Moy) ms" 'Les jeux en ligne et les appels vidéo peuvent saccader.' 'Évitez les gros téléchargements pendant les jeux ou les appels, et préférez un câble au Wi-Fi.' }
} else {
    $why = 'Le serveur de test n''a pas répondu.'; if ($NetErr) { $why = $NetErr }
    Add-Point $secNet 'Info' 'La vitesse Internet n''a pas pu être mesurée' $why 'Réessayez plus tard : les serveurs de test limitent parfois le nombre de mesures.'
}
Add-Html $secNet (Get-KV @(
    ,@('Connexion', $ConnTxt)
    ,@('Débit en réception', (Fmt-Mbps $Down))
    ,@('Débit en envoi', (Fmt-Mbps $Up))
    ,@('Serveur de test (réception)', $(if ($NetServer) { $NetServer } elseif (Test-Off 'StepSpeed') { 'mesure désactivée' } elseif ($Metered) { 'connexion limitée' } else { 'aucun n''a répondu' }))
    ,@('Temps de réponse Internet', $(if ($NetPing -and $null -ne $NetPing.Moy) { "$($NetPing.Moy) ms" } else { 'Non mesuré' }))
    ,@('Réponse de la box', $(if ($GwPing -and $null -ne $GwPing.Moy) { "$($GwPing.Moy) ms · $($GwPing.Perte) % perdu" } else { 'Non mesurée' }))
    ,@('Wi-Fi', $(if ($Wifi) { "$($Wifi.Signal) % · $($Wifi.Bande) · $($Wifi.Norme)" } else { '—' }))
))
Add-Html $secNet "<p class='note'>Vitesse mesurée quelques secondes dans chaque sens (réception sur 4 connexions avec le premier serveur de test disponible : OVHcloud, Cloudflare ou Tele2 ; envoi vers Cloudflare) : c'est un ordre de grandeur.</p>"

# Étape 4 : winget
$script:Cur = 3; Draw-Step 3 'run' 30; Park
$wg = Get-Command winget -CommandType Application | Select-Object -First 1
if (-not $Online) { Draw-Step 3 'skip' 0 } elseif ($wg) { Draw-Step 3 'done' 100 } else { Draw-Step 3 'fail' 100 }
$script:Done = 4; Draw-Total

# Étape 5 : recherche. Windows Update cherche en même temps : sa réponse est lue à l'étape 6
$script:Cur = 4; $wuJob = $null
if ($Online -and -not (Test-Off 'StepUpd')) {
    $wuJob = Start-Job -ScriptBlock {
        $ses = New-Object -ComObject Microsoft.Update.Session
        $res = $ses.CreateUpdateSearcher().Search("IsInstalled=0 and IsHidden=0")
        foreach ($u in $res.Updates) {
            $type = 'Windows'; $hw = ''
            if ($u.Type -eq 2) { $type = 'Pilote'; try { $hw = [string]$u.DriverHardwareID } catch {} }
            [pscustomobject]@{ Titre = $u.Title; Type = $type; Taille = [math]::Round($u.MaxDownloadSize / 1MB); Facultative = [bool]$u.BrowseOnly; Id = $u.Identity.UpdateID; Hw = $hw }
        }
    }
}
if ($Online -and $wg -and -not (Test-Off 'StepUpd')) {
    Draw-Step 4 'run' 2; Park
    $job = Start-Job -ArgumentList $wg.Source -ScriptBlock {
        param($exe)
        try { [Console]::OutputEncoding = [Text.Encoding]::UTF8 } catch {}
        & $exe upgrade --include-unknown --accept-source-agreements 2>&1 | Out-String
    }
    $sw = [Diagnostics.Stopwatch]::StartNew()
    while ($job.State -eq 'Running' -and $sw.Elapsed.TotalSeconds -lt 180) {
        Prog ([int][math]::Min(95, 2 + $sw.Elapsed.TotalSeconds * 3))
        Start-Sleep -Milliseconds 300
    }
    $txt = (Receive-Job $job) -join "`n"
    Remove-Job $job -Force
    $Upgrades = @(Parse-Winget $txt)
    if ($Ui -and $Ui.Opt) { $Upgrades = @($Upgrades | Where-Object { @($Ui.Opt.UpdIgnore) -notcontains $_.Id }) }   # logiciels à ne jamais proposer
    Add-WingetSites $Upgrades $wg.Source
    $sp = Split-WingetList $Upgrades $UpdSkipFile; $Upgrades = @($sp.Todo); $UpdSkip = @($sp.Skip)
    if ($txt -match '(?i)-{10,}' -or $txt -match '(?i)aucun|no (installed package|available upgrade|applicable)') { Draw-Step 4 'done' 100; $UpdState = 'ok' }
    else { Draw-Step 4 'fail' 100; $UpdState = 'erreur' }
} else {
    Draw-Step 4 'skip' 0
    if (Test-Off 'StepUpd') { $UpdState = 'désactivé' } elseif (-not $Online) { $UpdState = 'hors ligne' } else { $UpdState = 'sans winget' }
}
$script:Done = 5; Draw-Total

# Étape 6 : Windows Update (Windows + pilotes)
$script:Cur = 5
$WuState = 'non vérifié'; $WuList = @(); $WuInstalled = 0; $WuReboot = $false; $WuTried = 0; $DrvFixed = @()
if ($wuJob) {
    Draw-Step 5 'run' 2; Park
    $sw = [Diagnostics.Stopwatch]::StartNew()
    while ($wuJob.State -eq 'Running' -and $sw.Elapsed.TotalSeconds -lt 600) {
        Prog ([int][math]::Min(95, 2 + $sw.Elapsed.TotalSeconds * 1.2))
        Start-Sleep -Milliseconds 300
    }
    if ($wuJob.State -eq 'Completed') {
        $WuList = @(Receive-Job $wuJob | Select-Object Titre, Type, Taille, Facultative, Id, Hw, @{ n = 'Repare'; e = { '' } }, @{ n = 'DevId'; e = { '' } })
        # Pilotes qui correspondent à un appareil sans pilote (comparaison des identifiants matériels)
        foreach ($w in $WuList) {
            if ($w.Type -ne 'Pilote' -or -not $w.Hw) { continue }
            $m = $DrvMissing | Where-Object { $_.HwIds -contains $w.Hw.ToUpper() } | Select-Object -First 1
            if ($m) { $w.Repare = $m.Nom; $w.DevId = $m.Identifiant }
        }
        $WuState = 'ok'; Draw-Step 5 'done' 100
    } else { $WuState = 'erreur'; Draw-Step 5 'fail' 100 }
    Remove-Job $wuJob -Force
} else {
    Draw-Step 5 'skip' 0; $WuState = $(if (Test-Off 'StepUpd') { 'désactivé' } else { 'hors ligne' })
}
$script:Done = 6; Draw-Total; Park


# --- Résultat Internet ---
Write-Host '    INTERNET' -ForegroundColor White
Write-Host ''
if ($null -ne $Down) {
    $ic = 'Green'; if ($Down -lt 10) { $ic = 'Yellow' }; if ($Down -lt 3) { $ic = 'Red' }
    $line = '↓ ' + (Fmt-Mbps $Down) + '    ↑ ' + (Fmt-Mbps $Up)
    if ($NetPing -and $null -ne $NetPing.Moy) { $line += "    ping $($NetPing.Moy) ms" }
    Show-ResultBox $line $ic
} elseif (-not $Online) { Show-ResultBox 'Pas d''Internet : vitesse non mesurée' 'Yellow' }
else { Show-ResultBox 'Vitesse Internet non mesurée' 'Yellow' }
Write-Host ('    Connexion : ' + $ConnTxt) -NoNewline -ForegroundColor DarkGray
if ($Wifi) {
    $wc = 'Green'; if ($Wifi.Signal -lt 60) { $wc = 'Yellow' }; if ($Wifi.Signal -lt 40) { $wc = 'Red' }
    Write-Host ('    signal ' + $Wifi.Signal + ' % · ' + $Wifi.Bande) -ForegroundColor $wc
} else { Write-Host '' }
Write-Host ''
Write-Host ''

# --- Résultat des mises à jour (elles se choisissent à la fin, dans le plan d'action) ---
Write-Host '    LOGICIELS' -ForegroundColor White
Write-Host ''
if ($UpdState -eq 'ok' -and $Upgrades.Count -eq 0) {
    Show-ResultBox ($G.Chk + '   Tous vos logiciels sont à jour') 'Green'
} elseif ($UpdState -eq 'ok') {
    Show-ResultBox ('{0} logiciel(s) peuvent être mis à jour' -f $Upgrades.Count) 'Yellow'
    Write-Host ''
    foreach ($u in ($Upgrades | Select-Object -First 6)) {
        $nm = $u.Nom; if ($nm.Length -gt 34) { $nm = $nm.Substring(0, 34) }
        Write-Host ('    •  ' + $nm.PadRight(36)) -NoNewline -ForegroundColor White
        Write-Host ('{0}  →  {1}' -f $u.Version, $u.Nouvelle) -ForegroundColor Green
    }
    if ($Upgrades.Count -gt 6) { Write-Host ('    … et {0} autre(s)' -f ($Upgrades.Count - 6)) -ForegroundColor DarkGray }
} elseif ($UpdState -eq 'désactivé') {
    Write-Host '    Recherche désactivée dans les paramètres.' -ForegroundColor DarkGray
} elseif ($UpdState -eq 'hors ligne') {
    Write-Host '    Pas de connexion Internet : vérification des mises à jour impossible.' -ForegroundColor Yellow
} elseif ($UpdState -eq 'sans winget') {
    Write-Host '    L''outil winget est absent de ce PC : vérification impossible.' -ForegroundColor Yellow
} else {
    Write-Host '    La recherche des mises à jour n''a pas abouti (winget n''a pas répondu correctement).' -ForegroundColor Yellow
}
Write-Host ''
Write-Host '    WINDOWS ET PILOTES' -ForegroundColor White
Write-Host ''
$WuImp = @($WuList | Where-Object { -not $_.Facultative -or $_.Repare })
if ($WuState -eq 'ok' -and $WuList.Count -eq 0) { Show-ResultBox ($G.Chk + '   Windows et les pilotes sont à jour') 'Green' }
elseif ($WuState -eq 'ok') { Show-ResultBox ('{0} mise(s) à jour Windows disponible(s), dont {1} importante(s)' -f $WuList.Count, $WuImp.Count) 'Yellow' }
elseif ($WuState -eq 'désactivé') { Write-Host '    Recherche désactivée dans les paramètres.' -ForegroundColor DarkGray }
elseif ($WuState -eq 'hors ligne') { Write-Host '    Pas de connexion Internet : vérification impossible.' -ForegroundColor Yellow }
else { Write-Host '    La vérification Windows Update n''a pas abouti.' -ForegroundColor Yellow }
Write-Host ''
Write-Center 'Vous choisirez quoi installer à la fin, dans le plan d''action.' 'DarkGray'
Wait-Seconds 4

# =====================================================================
#  PARTIE 4 : FICHIERS INUTILES ET ENTRETIEN (repérage seulement)
# =====================================================================
$secCl   = New-Section 'clean' 'Fichiers temporaires' '🧹'
$secDup  = New-Section 'dup' 'Fichiers en double' '📑'
$secOrph = New-Section 'orph' 'Restes de logiciels désinstallés' '🗑️'
$secRep  = New-Section 'repair' 'Fichiers de Windows' '🛠️'
$CleanFreed = 0; $CleanState = 'non fait'
Start-Phase 'PARTIE 4 / 5   ·   FICHIERS INUTILES ET ENTRETIEN' @('Fichiers temporaires (votre session)', 'Fichiers temporaires de Windows', 'Corbeille', 'Cache des mises à jour Windows', 'Fichiers en double', 'Restes de logiciels', 'Santé des fichiers de Windows')
$cutoff = (Get-Date).AddDays(-1)
$mySid  = [Security.Principal.WindowsIdentity]::GetCurrent().User.Value
function Get-CleanFiles([string]$kind) {
    switch ($kind) {
        'tempU' { Get-ChildItem -LiteralPath $UserTemp -Recurse -Force -File -ErrorAction SilentlyContinue | Where-Object { $_.LastWriteTime -lt $cutoff } }
        'tempW' { Get-ChildItem -LiteralPath (Join-Path $env:windir 'Temp') -Recurse -Force -File -ErrorAction SilentlyContinue | Where-Object { $_.LastWriteTime -lt $cutoff } }
        'bin'   { foreach ($dl in @(Get-CimInstance Win32_LogicalDisk -Filter 'DriveType=3' | ForEach-Object { $_.DeviceID })) { Get-ChildItem -LiteralPath ($dl + '\$Recycle.Bin\' + $mySid) -Recurse -Force -File -ErrorAction SilentlyContinue } }
        'wu'    { Get-ChildItem -LiteralPath (Join-Path $env:windir 'SoftwareDistribution\Download') -Recurse -Force -File -ErrorAction SilentlyContinue }
    }
}
function Get-CleanSize([string]$kind) {
    $t = (@(Get-CleanFiles $kind) | Measure-Object Length -Sum).Sum
    if (-not $t) { $t = 0 }
    return [double]$t
}
$kinds  = @('tempU', 'tempW', 'bin', 'wu')
$kNames = @('Fichiers temporaires (votre session)', 'Fichiers temporaires de Windows', 'Corbeille', 'Cache des mises à jour Windows')
$sizes  = @{}
for ($i = 0; $i -lt 4; $i++) {
    $script:Cur = $i; Draw-Step $i 'run' 40; Park
    $sizes[$kinds[$i]] = Get-CleanSize $kinds[$i]
    Draw-Step $i 'done' 100; $script:Done = $i + 1; Draw-Total; Park
}
$cleanTotal = [double](($sizes.Values | Measure-Object -Sum).Sum)

# Étape 5 : fichiers en double dans tes dossiers personnels (comparés octet par octet)
$script:Cur = 4; Draw-Step 4 'run' 2; Park
$dlPath = Get-UserFolder 'Downloads'
$DupRoots = @(@((Get-UserFolder 'Desktop'), (Get-UserFolder 'MyDocuments'), $dlPath,
    (Get-UserFolder 'MyPictures'), (Get-UserFolder 'MyMusic'), (Get-UserFolder 'MyVideos')) |
    Where-Object { $_ -and (Test-Path -LiteralPath $_) } | Select-Object -Unique)
if (Test-Off 'StepDup') { $DupRoots = @() }   # rien à parcourir
$dupMin = 1; $dupExcl = @(); if ($Ui -and $Ui.Opt) { $dupMin = [math]::Max(1, [int]$Ui.Opt.DupMin); $dupExcl = @($Ui.Opt.DupExcl) }
$dupJob = Start-Job -ArgumentList ([string[]]$DupRoots), $dupMin, ([string[]]$dupExcl) -ScriptBlock {
    param($roots, [int]$minMo, $excl)
    $minLen = [long]$minMo * 1MB
    $skip = 0x441000   # fichiers OneDrive non téléchargés ou hors ligne : jamais lus
    $bad  = [int]([IO.FileAttributes]::System -bor [IO.FileAttributes]::Hidden -bor [IO.FileAttributes]::ReparsePoint)
    # Seulement tes fichiers personnels : jamais les fichiers d'un logiciel ou d'un jeu
    $perso = '^\.(jpe?g|png|gif|bmp|webp|heic|heif|tiff?|raw|cr2|cr3|nef|arw|dng|psd|svg|mp4|mkv|avi|mov|wmv|webm|m4v|mpe?g|3gp|mp3|wav|flac|m4a|aac|ogg|opus|wma|pdf|docx?|xlsx?|pptx?|odt|ods|odp|rtf|txt|csv|epub|zip|rar|7z|iso)$'
    $prog  = '(?i)\.(exe|dll|msi|sys)$'
    $all = New-Object Collections.ArrayList
    $exeDirs = New-Object 'Collections.Generic.HashSet[string]' ([StringComparer]::OrdinalIgnoreCase)
    foreach ($r in $roots) {
        foreach ($f in (Get-ChildItem -LiteralPath $r -Recurse -File -Force -ErrorAction SilentlyContinue)) {
            if ($f.Name -match $prog) { [void]$exeDirs.Add($f.DirectoryName); continue }
            if ($f.Extension -notmatch $perso) { continue }
            [void]$all.Add($f)
        }
    }
    $seen = @{}; $bySize = @{}
    foreach ($f in $all) {
            if ($f.Length -lt $minLen -or $f.Length -gt 4GB) { continue }
            $no = $false; foreach ($x in $excl) { if ($x -and $f.FullName.StartsWith($x.TrimEnd('\') + '\', [StringComparison]::OrdinalIgnoreCase)) { $no = $true; break } }
            if ($no) { continue }
            $at = [int]$f.Attributes
            if (($at -band $bad) -or ($at -band $skip)) { continue }
            if ($f.FullName -match '(?i)\\(\.git|node_modules|\$RECYCLE\.BIN)\\') { continue }
            if ($seen.ContainsKey($f.FullName)) { continue }
            # Dans un dossier de logiciel (un programme s'y trouve, ou dans un dossier parent) : on n'y touche pas
            $inProg = $false; $d = $f.DirectoryName
            foreach ($r in $roots) {
                if (-not $d.StartsWith($r, [StringComparison]::OrdinalIgnoreCase)) { continue }
                $p = $d
                while ($p.Length -gt $r.TrimEnd('\').Length) { if ($exeDirs.Contains($p)) { $inProg = $true; break }; $p = Split-Path -Parent $p }
                break
            }
            if ($inProg) { continue }
            $seen[$f.FullName] = 1
            $k = [string]$f.Length
            if (-not $bySize.ContainsKey($k)) { $bySize[$k] = New-Object Collections.ArrayList }
            [void]$bySize[$k].Add($f)
    }
    $sha = [Security.Cryptography.SHA256]::Create()
    $sw = [Diagnostics.Stopwatch]::StartNew(); $partial = $false; $g = 0
    foreach ($k in @($bySize.Keys)) {
        $list = $bySize[$k]; if ($list.Count -lt 2) { continue }
        if ($sw.Elapsed.TotalMinutes -gt 8) { $partial = $true; break }
        # 1er tri rapide : les 64 premiers Ko ; puis empreinte complète des candidats
        $byHead = @{}
        foreach ($f in $list) {
            try {
                $fs = [IO.File]::Open($f.FullName, 'Open', 'Read', 'ReadWrite')
                try { $buf = New-Object byte[] 65536; $n = $fs.Read($buf, 0, 65536); $h = [BitConverter]::ToString($sha.ComputeHash($buf, 0, $n)) } finally { $fs.Close() }
            } catch { continue }
            if (-not $byHead.ContainsKey($h)) { $byHead[$h] = New-Object Collections.ArrayList }
            [void]$byHead[$h].Add($f)
        }
        foreach ($pl in $byHead.Values) {
            if ($pl.Count -lt 2) { continue }
            $byFull = @{}
            foreach ($f in $pl) {
                try {
                    $fs = [IO.File]::Open($f.FullName, 'Open', 'Read', 'ReadWrite')
                    try { $h = [BitConverter]::ToString($sha.ComputeHash($fs)) } finally { $fs.Close() }
                } catch { continue }
                if (-not $byFull.ContainsKey($h)) { $byFull[$h] = New-Object Collections.ArrayList }
                [void]$byFull[$h].Add($f)
            }
            foreach ($fl in $byFull.Values) {
                if ($fl.Count -lt 2) { continue }
                $g++
                foreach ($f in $fl) { [pscustomobject]@{ Type = 'f'; Groupe = $g; Chemin = $f.FullName; Taille = [double]$f.Length; Cree = $f.CreationTime } }
            }
        }
    }
    [pscustomobject]@{ Type = 'fin'; Partiel = $partial; Vus = $seen.Count }
}
$sw = [Diagnostics.Stopwatch]::StartNew()
while ($dupJob.State -eq 'Running') { Prog ([int][math]::Min(95, 2 + $sw.Elapsed.TotalSeconds * 0.6)); Start-Sleep -Milliseconds 300 }
$dupOut = @(Receive-Job $dupJob); Remove-Job $dupJob -Force
$dupEnd = $dupOut | Where-Object { $_.Type -eq 'fin' } | Select-Object -Last 1
$DupPartial = [bool]($dupEnd -and $dupEnd.Partiel)
$DupItems = New-Object Collections.ArrayList
$DupRows  = New-Object Collections.ArrayList
foreach ($grp in ($dupOut | Where-Object { $_.Type -eq 'f' } | Group-Object Groupe)) {
    # Copie gardée : de préférence hors Téléchargements, puis sans « (1) » ou « - Copie » dans le nom, puis la plus ancienne, puis le chemin le plus court
    $keep = $grp.Group | Sort-Object @{ e = { if ($_.Chemin.StartsWith($dlPath + '\', [StringComparison]::OrdinalIgnoreCase)) { 1 } else { 0 } } },
        @{ e = { if ([IO.Path]::GetFileNameWithoutExtension($_.Chemin) -match '(?i)(\s?\(\d+\)|\s-\s(copie|copy)(\s\(\d+\))?)$') { 1 } else { 0 } } },
        @{ e = { [datetime]$_.Cree } }, @{ e = { $_.Chemin.Length } } | Select-Object -First 1
    foreach ($f in $grp.Group) {
        if ($f.Chemin -eq $keep.Chemin) { continue }
        [void]$DupItems.Add([pscustomobject]@{ Chemin = [string]$f.Chemin; Taille = [double]$f.Taille; Garde = [string]$keep.Chemin })
        [void]$DupRows.Add([pscustomobject]@{ Nom = [string]$f.Chemin; Taille = (Fmt-Size $f.Taille); 'Copie gardée' = [string]$keep.Chemin })
    }
}
$DupTotal = [double](($DupItems | Measure-Object Taille -Sum).Sum)
Draw-Step 4 $(if (Test-Off 'StepDup') { 'skip' } else { 'done' }) 100; $script:Done = 5; Draw-Total; Park

# Étape 6 : restes de logiciels désinstallés (raccourcis cassés, dossiers vides, dossiers oubliés)
$script:Cur = 5; Draw-Step 5 'run' 2; Park
# Le job tourne dans un autre processus : les chemins de la personne connectée lui sont passés explicitement
$JobLnkRoots = @((Get-UserFolder 'Programs'), [Environment]::GetFolderPath('CommonPrograms'), (Get-UserFolder 'Desktop'), [Environment]::GetFolderPath('CommonDesktopDirectory'))
$orJob = Start-Job -ScriptBlock {
    $UserHKCU = $using:UserHKCU; $UserAppData = $using:UserAppData; $UserLocal = $using:UserLocal
    $old = (Get-Date).AddDays(-90)
    $tok = New-Object 'Collections.Generic.HashSet[string]'
    function Add-Tok([string]$s) {
        if (-not $s) { return }
        $n = $s.ToLowerInvariant() -replace '[^a-z0-9]', ''
        if ($n.Length -ge 3) { [void]$tok.Add($n) }
        foreach ($w in ($s -split '[^A-Za-z0-9]+')) { $w = $w.ToLowerInvariant(); if ($w.Length -ge 4) { [void]$tok.Add($w) } }
    }
    function Add-Path([string]$p) {
        if (-not $p) { return }
        foreach ($seg in (($p -replace '"', '') -split '[\\/,]')) {
            if ($seg -and $seg -notmatch '^[a-zA-Z]:$') { Add-Tok ($seg -replace '\.(exe|dll|ico|msi|bat|cmd)\b.*$', '') }
        }
    }
    # Tout ce qui est encore installé ou utilisé sur le PC
    $keys = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*', 'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*', "$UserHKCU\Software\Microsoft\Windows\CurrentVersion\Uninstall\*"
    foreach ($a in @(Get-ItemProperty $keys -ErrorAction SilentlyContinue)) {
        Add-Tok $a.DisplayName; Add-Tok $a.Publisher; Add-Tok $a.PSChildName
        Add-Path $a.InstallLocation; Add-Path $a.DisplayIcon; Add-Path $a.UninstallString
    }
    foreach ($p in @(Get-AppxPackage -AllUsers -ErrorAction SilentlyContinue)) { Add-Tok $p.Name }
    foreach ($s in @(Get-CimInstance Win32_Service -ErrorAction SilentlyContinue)) { Add-Path $s.PathName }
    foreach ($t in @(Get-ScheduledTask -ErrorAction SilentlyContinue)) { foreach ($x in @($t.Actions)) { Add-Path ([string]$x.Execute); Add-Path ([string]$x.Arguments) } }
    foreach ($pr in @(Get-Process -ErrorAction SilentlyContinue)) { try { Add-Path $pr.Path } catch {} }
    foreach ($rk in 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Run', 'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Run', "$UserHKCU\Software\Microsoft\Windows\CurrentVersion\Run") {
        try { foreach ($v in (Get-ItemProperty $rk -ErrorAction Stop).PSObject.Properties) { if ($v.Name -notlike 'PS*') { Add-Path ([string]$v.Value) } } } catch {}
    }
    # Raccourcis du menu Démarrer et du Bureau
    $sh = New-Object -ComObject WScript.Shell
    $sysDirs = '^(?i)(Startup|Démarrage|Accessibility|Accessibilité|Accessories|Accessoires|Administrative Tools|Outils d.administration.*|Maintenance|System Tools|Outils système|Windows PowerShell|Windows Tools)$'
    $lnkRoots = @($using:JobLnkRoots) | Where-Object { $_ -and (Test-Path -LiteralPath $_) } | Select-Object -Unique
    foreach ($root in $lnkRoots) {
        $deep = $root -match '(?i)\\Programs$'
        if ($deep) { $files = @(Get-ChildItem -LiteralPath $root -Recurse -Filter *.lnk -File -Force -ErrorAction SilentlyContinue) }
        else { $files = @(Get-ChildItem -LiteralPath $root -Filter *.lnk -File -Force -ErrorAction SilentlyContinue) }
        foreach ($f in $files) {
            $t = ''; try { $t = [string]$sh.CreateShortcut($f.FullName).TargetPath } catch {}
            if (-not $t -or $t -notmatch '^[a-zA-Z]:\\') { continue }
            if (-not (Test-Path -LiteralPath ((Split-Path -Qualifier $t) + '\'))) { continue }   # clé ou disque débranché : on ne juge pas
            if (Test-Path -LiteralPath $t) { Add-Path $t; continue }
            [pscustomobject]@{ Type = 'Raccourci cassé'; Chemin = $f.FullName; Detail = $t; Taille = [double]$f.Length; Date = $f.LastWriteTime }
        }
        if ($deep) {
            foreach ($d in @(Get-ChildItem -LiteralPath $root -Recurse -Directory -Force -ErrorAction SilentlyContinue)) {
                if ($d.Name -match $sysDirs -or ($d.Attributes -band [IO.FileAttributes]::ReparsePoint)) { continue }
                if (-not @(Get-ChildItem -LiteralPath $d.FullName -Force -ErrorAction SilentlyContinue | Where-Object { $_.Name -ne 'desktop.ini' }).Count) {
                    [pscustomobject]@{ Type = 'Dossier vide'; Chemin = $d.FullName; Detail = 'Dossier vide du menu Démarrer'; Taille = 0; Date = $d.LastWriteTime }
                }
            }
        }
    }
    # Dossiers de données ou de programmes qui ne correspondent plus à aucun logiciel
    $known = '^(?i)(microsoft.*|windows.*|packages|temp|tmp|programs|comms|connecteddevicesplatform|d3dscache|crashdumps|elevateddiagnostics|history|peernetworking|placeholdertilelogofolder|publishers|virtualstore|package ?cache|regid\..*|ssh|usoshared|usoprivate|softwaredistribution|common files|internet explorer|modifiablewindowsapps|windowsapps|reference assemblies|msbuild|dotnet|packagemanagement|uninstall information|msecache|application data|start menu|templates|identities|fontcache|cache|caches|logs|crashpad|squirreltemp|diagnostics|speech|nvidia.*|intel|amd|ati|realtek|google|mozilla|adobe|apple.*|oracle|java|asus|msi|gigabyte|dell|hp|lenovo|acer|samsung|chocolatey|default user|all users|peerdistrepub|peerdist.*|whesvc|inethistory|inetcache|inetcookies|log|logs?files|dbg|dbg.*|sentry|wer|ssh|sys|drivers?|realtek.*|two-way.*|.*noise.?cancel.*|\..*)$'
    $roots = @($UserAppData, $UserLocal, $env:ProgramData, $env:ProgramFiles, ${env:ProgramFiles(x86)}) | Where-Object { $_ -and (Test-Path -LiteralPath $_) } | Select-Object -Unique
    $tl = @($tok)
    foreach ($r in $roots) {
        foreach ($d in @(Get-ChildItem -LiteralPath $r -Directory -Force -ErrorAction SilentlyContinue)) {
            if ($d.Name -match $known -or ($d.Attributes -band [IO.FileAttributes]::ReparsePoint)) { continue }
            $n = $d.Name.ToLowerInvariant() -replace '[^a-z0-9]', ''
            if ($n.Length -lt 3 -or $tok.Contains($n)) { continue }
            $hit = $false
            foreach ($t in $tl) { if (($t.Length -ge 4 -and $n.Length -ge 4 -and $t.Contains($n)) -or ($t.Length -ge 5 -and $n.Contains($t))) { $hit = $true; break } }
            if ($hit) { continue }
            # Utilisé ces 90 derniers jours ? Trop gros pour être sûr ? Dans les deux cas, on n'y touche pas.
            if ($d.LastWriteTime -gt $old) { continue }
            $recent = $false; $size = 0.0; $last = $d.LastWriteTime
            $content = @(Get-ChildItem -LiteralPath $d.FullName -Recurse -Force -ErrorAction SilentlyContinue | Select-Object -First 20001)
            if ($content.Count -gt 20000) { continue }
            foreach ($f in $content) {
                if ($f.LastWriteTime -gt $old) { $recent = $true; break }
                if (-not $f.PSIsContainer) { $size += $f.Length }
                if ($f.LastWriteTime -gt $last) { $last = $f.LastWriteTime }
            }
            if ($recent) { continue }
            [pscustomobject]@{ Type = 'Dossier oublié'; Chemin = $d.FullName; Detail = ('dernier usage le ' + $last.ToString('dd/MM/yyyy')); Taille = $size; Date = $last }
        }
    }
}
$sw = [Diagnostics.Stopwatch]::StartNew()
while ($orJob.State -eq 'Running') { Prog ([int][math]::Min(95, 2 + $sw.Elapsed.TotalSeconds * 1.5)); Start-Sleep -Milliseconds 300 }
$OrphAll = @(Receive-Job $orJob | Where-Object { $_.Type }); Remove-Job $orJob -Force
$LnkItems  = @($OrphAll | Where-Object { $_.Type -ne 'Dossier oublié' })
$OrphItems = @($OrphAll | Where-Object { $_.Type -eq 'Dossier oublié' })
$OrphTotal = [double](($OrphItems | Measure-Object Taille -Sum).Sum)
Draw-Step 5 'done' 100; $script:Done = 6; Draw-Total; Park

# Étape 7 : Windows a-t-il déjà repéré des fichiers système abîmés ? (vérification rapide, sans rien modifier)
$script:Cur = 6; Draw-Step 6 'run' 5; Park
$chJob = if (Test-Off 'StepWin') { Start-Job -ScriptBlock { 'Inconnu' } } else { Start-Job -ScriptBlock { try { [string](Repair-WindowsImage -Online -CheckHealth -ErrorAction Stop).ImageHealthState } catch { 'Inconnu' } } }
$sw = [Diagnostics.Stopwatch]::StartNew()
while ($chJob.State -eq 'Running' -and $sw.Elapsed.TotalSeconds -lt 120) { Prog ([int][math]::Min(95, 5 + $sw.Elapsed.TotalSeconds * 4)); Start-Sleep -Milliseconds 300 }
$ImgState = [string](Receive-Job $chJob | Select-Object -Last 1)
Remove-Job $chJob -Force
if (-not $ImgState) { $ImgState = 'Inconnu' }
if ($ImgState -eq 'Healthy') { Draw-Step 6 'done' 100 } elseif ($ImgState -eq 'Inconnu') { Draw-Step 6 'skip' 0 } else { Draw-Step 6 'fail' 100 }
$script:Done = 7; Draw-Total; Park

# --- Résumé du repérage ---
Show-ResultBox 'Repérage terminé : rien n''a été supprimé' 'Green'
Write-Host ''
function Write-Found([string]$label, [string]$value, [string]$color) {
    Write-Host ('    ' + $label.PadRight(40)) -NoNewline -ForegroundColor DarkGray
    Write-Host $value -ForegroundColor $color
}
for ($i = 0; $i -lt 4; $i++) { Write-Found $kNames[$i] (Fmt-Size $sizes[$kinds[$i]]) 'Green' }
if (Test-Off 'StepDup') { Write-Found 'Fichiers en double' 'Recherche désactivée' 'DarkGray' }
elseif ($DupItems.Count) { Write-Found 'Fichiers en double' ("$($DupItems.Count) copie(s) en trop · " + (Fmt-Size $DupTotal)) 'Yellow' } else { Write-Found 'Fichiers en double' 'Aucun' 'Green' }
if ($LnkItems.Count) { Write-Found 'Raccourcis cassés et dossiers vides' "$($LnkItems.Count)" 'Yellow' } else { Write-Found 'Raccourcis cassés et dossiers vides' 'Aucun' 'Green' }
if ($OrphItems.Count) { Write-Found 'Dossiers de logiciels désinstallés' ("$($OrphItems.Count) · " + (Fmt-Size $OrphTotal)) 'Yellow' } else { Write-Found 'Dossiers de logiciels désinstallés' 'Aucun' 'Green' }
switch ($ImgState) {
    'Healthy'       { Write-Found 'Fichiers de Windows' 'Aucun problème signalé' 'Green' }
    'Repairable'    { Write-Found 'Fichiers de Windows' 'Fichiers endommagés : réparation conseillée' 'Yellow' }
    'NonRepairable' { Write-Found 'Fichiers de Windows' 'Fichiers gravement endommagés' 'Red' }
    default         { Write-Found 'Fichiers de Windows' 'Non vérifiés' 'DarkGray' }
}
Write-Host ''
Write-Center 'Vous choisirez quoi nettoyer à la fin, dans le plan d''action.' 'DarkGray'
Wait-Seconds 4

# --- Outils des actions ---
Add-Type -AssemblyName Microsoft.VisualBasic
function Send-ToBin([string]$path, [bool]$dir) {
    try {
        if ($dir) { [Microsoft.VisualBasic.FileIO.FileSystem]::DeleteDirectory($path, 'OnlyErrorDialogs', 'SendToRecycleBin') }
        else      { [Microsoft.VisualBasic.FileIO.FileSystem]::DeleteFile($path, 'OnlyErrorDialogs', 'SendToRecycleBin') }
    } catch {}
    return -not (Test-Path -LiteralPath $path)
}
function Invoke-Sfc {
    $job = Start-Job -ScriptBlock {
        $exe = Join-Path $env:windir 'System32\sfc.exe'
        if ([Environment]::Is64BitOperatingSystem -and -not [Environment]::Is64BitProcess) { $exe = Join-Path $env:windir 'Sysnative\sfc.exe' }
        try { [Console]::OutputEncoding = [Text.Encoding]::Unicode } catch {}
        $o = (& $exe /scannow 2>&1 | Out-String) -replace "`0", ''
        $o
    }
    $start = Get-Date
    Wait-Spin $job 'Vérification des fichiers de Windows (sfc)'
    $t = [string]((Receive-Job $job) -join ' ')
    Remove-Job $job -Force
    if ($t -match '(?i)could not perform|n.a pas pu effectuer|impossible d.effectuer|pending|en attente') { return 'impossible' }
    if ($t -match '(?i)did not find any integrity|aucune violation') { return 'ok' }
    if ($t -match '(?i)successfully repaired|correctement r.par') { return 'réparé' }
    if ($t -match '(?i)unable to fix|n.a pas pu (en )?r.parer|n.a pas pu corriger') { return 'échec' }
    # Message illisible : on lit le journal de Windows (lignes [SR] écrites pendant cette vérification)
    try {
        $sr = @(Get-Content -LiteralPath (Join-Path $env:windir 'Logs\CBS\CBS.log') -Tail 20000 -ErrorAction Stop | Where-Object {
            $_ -match '\[SR\]' -and $_ -match '^(\d{4}-\d\d-\d\d \d\d:\d\d:\d\d)' -and [datetime]$Matches[1] -ge $start.AddSeconds(-5) })
        if ($sr.Count) {
            if ($sr -match 'Cannot repair')               { return 'échec' }
            if ($sr -match 'Repaired file|Repairing corrupted file') { return 'réparé' }
            if ($sr -match 'Verify complete')             { return 'ok' }
        }
    } catch {}
    return 'inconnu'
}
function Invoke-Dism {
    $job = Start-Job -ScriptBlock {
        try {
            $r = Repair-WindowsImage -Online -RestoreHealth -NoRestart -ErrorAction Stop
            [pscustomobject]@{ State = [string]$r.ImageHealthState; Reboot = [bool]$r.RestartNeeded }
        } catch { [pscustomobject]@{ State = 'Erreur'; Reboot = $false } }
    }
    Wait-Spin $job 'Réparation de l''image de Windows (DISM)'
    $r = Receive-Job $job | Select-Object -Last 1
    Remove-Job $job -Force
    if (-not $r) { $r = [pscustomobject]@{ State = 'Erreur'; Reboot = $false } }
    return $r
}
function Install-WuUpdates($wsel) {
    $script:WuTried = $wsel.Count; $script:WuSel = $wsel
    $ids = @($wsel | ForEach-Object { $_.Id })
    $instJob = Start-Job -ArgumentList (, $ids) -ScriptBlock {
        param($ids)
        $ses = New-Object -ComObject Microsoft.Update.Session
        $res = $ses.CreateUpdateSearcher().Search("IsInstalled=0 and IsHidden=0")
        $col = New-Object -ComObject Microsoft.Update.UpdateColl
        foreach ($u in $res.Updates) {
            if ($ids -contains $u.Identity.UpdateID) { if (-not $u.EulaAccepted) { $u.AcceptEula() }; [void]$col.Add($u) }
        }
        if ($col.Count -eq 0) { return [pscustomobject]@{ Code = 0; Reboot = $false; Count = 0 } }
        $dl = $ses.CreateUpdateDownloader(); $dl.Updates = $col; [void]$dl.Download()
        $in = $ses.CreateUpdateInstaller(); $in.Updates = $col; $ir = $in.Install()
        $ok = 0; for ($i = 0; $i -lt $col.Count; $i++) { if ($ir.GetUpdateResult($i).ResultCode -eq 2) { $ok++ } }
        [pscustomobject]@{ Code = $ir.ResultCode; Reboot = [bool]$ir.RebootRequired; Count = $ok }
    }
    Write-Host '    Téléchargement et installation (cela peut prendre plusieurs minutes)…' -ForegroundColor DarkGray
    Wait-Spin $instJob 'Installation des mises à jour Windows'
    $ires = Receive-Job $instJob | Select-Object -Last 1
    Remove-Job $instJob -Force
    if ($ires) { $script:WuInstalled = [int]$ires.Count; $script:WuReboot = [bool]$ires.Reboot }
    $script:WuDone = $true
    $c = 'Green'; if ($script:WuInstalled -lt $script:WuTried) { $c = 'Yellow' }
    Write-Host ('    {0} sur {1} mise(s) à jour Windows installée(s).' -f $script:WuInstalled, $script:WuTried) -ForegroundColor $c
    if ($script:WuReboot) { Write-Host '    Un redémarrage est nécessaire pour terminer.' -ForegroundColor Yellow }
    if ($script:WuInstalled -lt $script:WuTried) { Write-Host '    Pour les autres : Paramètres → Windows Update.' -ForegroundColor DarkGray }
    # Pilotes manquants installés : Windows recherche les appareils, puis on vérifie qu'ils fonctionnent
    $fixSel = @($wsel | Where-Object { $_.Repare })
    if ($fixSel.Count) {
        Write-Host '    > Vérification des appareils réparés…' -ForegroundColor Green
        & pnputil.exe /scan-devices | Out-Null
        Start-Sleep -Seconds 3
        $stillBad = @{}
        foreach ($d in Get-CimInstance Win32_PnPEntity | Where-Object { $_.ConfigManagerErrorCode -and $_.ConfigManagerErrorCode -ne 0 -and $_.ConfigManagerErrorCode -ne 45 -and $_.ConfigManagerErrorCode -ne 22 }) { $stillBad[[string]$d.DeviceID] = $true }
        foreach ($m in $DrvMissing) {
            if (-not $stillBad.ContainsKey([string]$m.Identifiant)) {
                $script:DrvFixed += $m.Nom
                Write-Host ('      ' + $G.Chk + '  ' + $m.Nom + ' : fonctionne') -ForegroundColor Green
            }
        }
        foreach ($w in @($fixSel | Where-Object { $script:DrvFixed -notcontains $_.Repare })) { Write-Host ('      …  ' + $w.Repare + ' : pilote installé, redémarrez le PC pour finir') -ForegroundColor Yellow }
    }
}
function Invoke-SafetyScanner {
    $ssJob = Start-Job -ScriptBlock {
        $exe = Join-Path $env:TEMP 'msert_diagpc.exe'
        try {
            Invoke-WebRequest 'https://go.microsoft.com/fwlink/?LinkId=212732' -OutFile $exe -UseBasicParsing -ErrorAction Stop
        } catch { return [pscustomobject]@{ State = 'téléchargement impossible'; Detail = '' } }
        $sig = Get-AuthenticodeSignature -LiteralPath $exe
        if ($sig.Status -ne 'Valid' -or $sig.SignerCertificate.Subject -notmatch 'Microsoft') {
            Remove-Item -LiteralPath $exe -Force -ErrorAction SilentlyContinue
            return [pscustomobject]@{ State = 'signature non valide'; Detail = '' }
        }
        $p = Start-Process -FilePath $exe -ArgumentList '/Q' -PassThru -Wait
        Remove-Item -LiteralPath $exe -Force -ErrorAction SilentlyContinue
        $log = ''
        try { $log = Get-Content -LiteralPath (Join-Path $env:windir 'debug\msert.log') -Raw -ErrorAction Stop } catch {}
        $i = $log.LastIndexOf('Results Summary')
        $tail = ''; if ($i -ge 0) { $tail = $log.Substring($i) }
        if ($tail -match 'No infection found') { return [pscustomobject]@{ State = 'propre'; Detail = '' } }
        $found = @([regex]::Matches($tail, '(?im)^Found\s+(\S+)') | ForEach-Object { $_.Groups[1].Value }) -join ', '
        if ($found) { return [pscustomobject]@{ State = 'menace'; Detail = $found } }
        return [pscustomobject]@{ State = 'inconnu'; Detail = '' }
    }
    Wait-Spin $ssJob 'Deuxième avis : Microsoft Safety Scanner (10 à 20 min)'
    $ssRes = Receive-Job $ssJob | Select-Object -Last 1
    Remove-Job $ssJob -Force
    if ($ssRes) { $script:SSState = $ssRes.State; $script:SSDetail = $ssRes.Detail } else { $script:SSState = 'inconnu' }
    switch ($script:SSState) {
        'propre' { Write-Host ('    ' + $G.Chk + '  Safety Scanner n''a rien trouvé.') -ForegroundColor Green }
        'menace' { Write-Host ('    × Safety Scanner a trouvé : ' + $script:SSDetail) -ForegroundColor Red }
        default  { Write-Host ('    Deuxième avis non abouti : ' + $script:SSState) -ForegroundColor Yellow }
    }
}

# =====================================================================
#  PARTIE 5 : PLAN D'ACTION (tu coches ce qui doit être fait)
# =====================================================================
$UpdInstalled = 0; $UpdDone = @{}; $UpdFail = @{}
$WuInstalled = 0; $WuReboot = $false; $WuTried = 0; $WuDone = $false; $WuSel = @()
$RepState = 'non fait'; $RepReboot = $false; $DismState = ''
$DupDone = 0; $DupFreed = 0.0; $DupFail = 0
$LnkDone = 0; $OrphDone = 0; $OrphFreed = 0.0; $OrphFail = 0
$RamPlanned = $false; $FullScanState = ''; $FullScanFound = 0; $ThreatLeft = $null; $PlanState = 'aucune action'

$Actions = New-Object Collections.ArrayList
function New-Choice([string]$label, $data, [bool]$on) { [pscustomobject]@{ Label = $label; Data = $data; On = $on } }
function New-Act([string]$id, [string]$title, [string]$hint, [bool]$on, $items, [bool]$restore, [scriptblock]$run) {
    [void]$Actions.Add([pscustomobject]@{ Id = $id; Title = $title; Hint = $hint; On = $on; Items = @($items); Restore = $restore; Run = $run })
}
function Short([string]$t, [int]$n) { if ($t.Length -le $n) { return $t }; return ('…' + $t.Substring($t.Length - ($n - 1))) }

# --- Les actions proposées, selon ce qui a été trouvé ---
if ($defOn -and @($activeNow).Count) {
    New-Act 'threat' ('Supprimer les menaces encore actives ({0})' -f @($activeNow).Count) 'Windows Defender applique l''action recommandée (quarantaine ou suppression).' $true @() $false {
        param($sel)
        try { Remove-MpThreat -ErrorAction Stop } catch {}
        Start-Sleep -Seconds 3
        $script:ThreatLeft = @(Get-MpThreat | Where-Object { $_.IsActive })
        if ($script:ThreatLeft.Count) { Write-Host ('    × ' + $script:ThreatLeft.Count + ' menace(s) encore active(s) : lance « Analyse Microsoft Defender hors ligne ».') -ForegroundColor Red }
        else { Write-Host ('    ' + $G.Chk + '  Menaces traitées.') -ForegroundColor Green }
    }
}
if ($UpdState -eq 'ok' -and $Upgrades.Count) {
    $ch = @($Upgrades | ForEach-Object { New-Choice ('{0}   {1} → {2}' -f $_.Nom, $_.Version, $_.Nouvelle) $_ $true })
    New-Act 'upd' ('Mettre à jour les logiciels ({0})' -f $Upgrades.Count) 'Installation silencieuse avec winget. Fermez les logiciels concernés avant.' $true $ch $true {
        param($sel)
        $i = 0
        foreach ($u in $sel) { $i++; if (Install-Upgrade $u $i $sel.Count) { $script:UpdInstalled++; $script:UpdDone[$u.Id] = $true } }
        $c = 'Green'; if ($script:UpdInstalled -lt $sel.Count) { $c = 'Yellow' }
        Write-Host ('    Terminé : {0} sur {1} mis à jour.' -f $script:UpdInstalled, $sel.Count) -ForegroundColor $c
    }
}
if ($WuState -eq 'ok' -and $WuList.Count) {
    $ch = @($WuList | ForEach-Object {
        $lab = '[' + $_.Type + '] ' + $_.Titre
        if ($_.Repare) { $lab = '[Pilote manquant : ' + $_.Repare + '] ' + $_.Titre } elseif ($_.Facultative) { $lab += '  (facultative)' }
        New-Choice $lab $_ ((-not $_.Facultative) -or [bool]$_.Repare) })
    New-Act 'wu' ('Installer les mises à jour Windows et pilotes ({0})' -f $WuList.Count) ('Les {0} importante(s) sont cochées ; les facultatives se cochent dans le détail.' -f $WuImp.Count) ($WuImp.Count -gt 0) $ch $true {
        param($sel) Install-WuUpdates $sel
    }
}
$ch = @(for ($i = 0; $i -lt 4; $i++) { if ($sizes[$kinds[$i]] -ge 1MB) { New-Choice ('{0}   {1}' -f $kNames[$i], (Fmt-Size $sizes[$kinds[$i]])) $kinds[$i] ($kinds[$i] -ne 'bin') } })
if ($ch.Count) {
    New-Act 'clean' ('Supprimer les fichiers temporaires ({0})' -f (Fmt-Size $cleanTotal)) 'Vider la Corbeille n''est pas coché : c''est définitif, cochez-le dans le détail si vous voulez.' $true $ch $false {
        param($sel)
        $before = 0.0; foreach ($k in $sel) { $before += $sizes[$k] }
        foreach ($k in $sel) {
            Test-StopKey
            if ($k -eq 'bin') { Clear-RecycleBin -Force -ErrorAction SilentlyContinue; continue }
            $wuOn = $k -eq 'wu' -and [string](Get-Service wuauserv -ErrorAction SilentlyContinue).Status -eq 'Running'; if ($wuOn) { Stop-Service wuauserv -Force -ErrorAction SilentlyContinue }
            Get-CleanFiles $k | ForEach-Object { Remove-Item -LiteralPath $_.FullName -Force -ErrorAction SilentlyContinue }
            if ($wuOn) { Start-Service wuauserv -ErrorAction SilentlyContinue }   # remis comme il était
        }
        $after = 0.0; foreach ($k in $sel) { $after += Get-CleanSize $k }
        $script:CleanFreed = [math]::Max(0.0, $before - $after); $script:CleanState = 'fait'
        Write-Host ('    ' + $G.Chk + '  ' + (Fmt-Size $script:CleanFreed) + ' libérés (les fichiers encore utilisés sont laissés en place).') -ForegroundColor Green
    }
}
if ($DupItems.Count) {
    $ch = @($DupItems | Sort-Object Taille -Descending | ForEach-Object { New-Choice ('{0}  ({1})' -f (Short $_.Chemin 110), (Fmt-Size $_.Taille)) $_ $true })
    New-Act 'dup' ('Mettre à la Corbeille les fichiers en double ({0} · {1})' -f $DupItems.Count, (Fmt-Size $DupTotal)) 'Une copie de chaque fichier est toujours gardée. Vérifiez la liste avec « Choisir… » avant de cocher.' $false $ch $false {
        param($sel)
        foreach ($d in $sel) {
            Test-StopKey
            if (-not (Test-Path -LiteralPath $d.Garde)) { $script:DupFail++; continue }   # la copie gardée doit toujours exister
            if (Send-ToBin $d.Chemin $false) { $script:DupDone++; $script:DupFreed += $d.Taille } else { $script:DupFail++ }
        }
        Write-Host ('    ' + $G.Chk + '  ' + $script:DupDone + ' copie(s) mise(s) à la Corbeille · ' + (Fmt-Size $script:DupFreed)) -ForegroundColor Green
        if ($script:DupFail) { Write-Host ('    × ' + $script:DupFail + ' fichier(s) laissé(s) en place (ouvert(s) ou déjà déplacé(s)).') -ForegroundColor Yellow }
    }
}
if ($LnkItems.Count) {
    $ch = @($LnkItems | ForEach-Object { New-Choice ('{0} : {1}' -f $_.Type, (Short $_.Chemin 110)) $_ $true })
    New-Act 'lnk' ('Retirer les raccourcis cassés et les dossiers vides ({0})' -f $LnkItems.Count) 'Menu Démarrer et Bureau : ils mènent à des logiciels qui n''existent plus.' $true $ch $false {
        param($sel)
        foreach ($x in ($sel | Sort-Object { $_.Chemin.Length } -Descending)) { if (Send-ToBin $x.Chemin ($x.Type -eq 'Dossier vide')) { $script:LnkDone++ } }
        Write-Host ('    ' + $G.Chk + '  ' + $script:LnkDone + ' élément(s) mis à la Corbeille.') -ForegroundColor Green
    }
}
if ($OrphItems.Count) {
    $ch = @($OrphItems | Sort-Object Taille -Descending | ForEach-Object { New-Choice ('{0}  ({1}, {2})' -f (Short $_.Chemin 90), (Fmt-Size $_.Taille), $_.Detail) $_ $true })
    New-Act 'orph' ('Mettre à la Corbeille les dossiers de logiciels désinstallés ({0} · {1})' -f $OrphItems.Count, (Fmt-Size $OrphTotal)) 'Aucun logiciel installé ne leur correspond et ils ne servent plus depuis 90 jours. Vérifiez la liste avec « Choisir… ».' $false $ch $true {
        param($sel)
        foreach ($x in $sel) {
            Test-StopKey
            if (Send-ToBin $x.Chemin $true) { $script:OrphDone++; $script:OrphFreed += $x.Taille } else { $script:OrphFail++ }
        }
        Write-Host ('    ' + $G.Chk + '  ' + $script:OrphDone + ' dossier(s) mis à la Corbeille · ' + (Fmt-Size $script:OrphFreed)) -ForegroundColor Green
        if ($script:OrphFail) { Write-Host ('    × ' + $script:OrphFail + ' dossier(s) laissé(s) en place (fichiers utilisés).') -ForegroundColor Yellow }
    }
}
$repOn = ($ImgState -eq 'Repairable' -or $ImgState -eq 'NonRepairable')
$repHint = '10 à 30 minutes, le PC reste utilisable.'; if ($repOn) { $repHint = 'Conseillé : Windows a repéré des fichiers endommagés. 10 à 30 minutes.' }
New-Act 'repair' 'Vérifier et réparer les fichiers de Windows (sfc + DISM)' $repHint $repOn @() $true {
    param($sel)
    if ($ImgState -eq 'Repairable' -or $ImgState -eq 'NonRepairable') {
        # Image abîmée : DISM d'abord (il récupère les bons fichiers sur Windows Update), puis sfc
        $d = Invoke-Dism; $script:DismState = $d.State; if ($d.Reboot) { $script:RepReboot = $true }
        $script:RepState = Invoke-Sfc
    } else {
        $script:RepState = Invoke-Sfc
        if ($script:RepState -eq 'échec') {
            $d = Invoke-Dism; $script:DismState = $d.State; if ($d.Reboot) { $script:RepReboot = $true }
            $script:RepState = Invoke-Sfc
        }
    }
    if ($script:RepState -eq 'réparé') { $script:RepReboot = $true }
    switch ($script:RepState) {
        'ok'         { Write-Host ('    ' + $G.Chk + '  Aucun fichier endommagé : Windows est en bon état.') -ForegroundColor Green }
        'réparé'     { Write-Host ('    ' + $G.Chk + '  Des fichiers endommagés ont été réparés. Redémarrez le PC pour finir.') -ForegroundColor Green }
        'échec'      { Write-Host '    × Certains fichiers n''ont pas pu être réparés.' -ForegroundColor Red }
        'impossible' { Write-Host '    × Vérification impossible pour l''instant : redémarrez le PC puis relancez.' -ForegroundColor Yellow }
        default      { Write-Host '    Résultat de la vérification non lisible : voir C:\Windows\Logs\CBS\CBS.log' -ForegroundColor Yellow }
    }
}
if (-not $RamTested -or ($memEv -and $memEv.Id -ne 1101)) {
    New-Act 'ram' 'Programmer un test de la mémoire RAM' 'Il se fait au prochain redémarrage du PC (environ 15 minutes).' $false @() $false {
        param($sel)
        Start-Process mdsched.exe
        Write-Host '    > Dans la fenêtre qui s''ouvre, choisis « Rechercher les problèmes au prochain démarrage ».' -ForegroundColor DarkGray
        $script:RamPlanned = $true
    }
}
if ($defOn) {
    New-Act 'full' 'Analyse antivirus complète (Windows Defender)' 'Tous les fichiers du PC. Entre 15 minutes et 3 heures, le PC reste utilisable.' $false @() $false {
        param($sel)
        $start = Get-Date
        $script:MpScanning = $true; if ($Ui) { $Ui.MpScanning = $true }
        $j = Start-Job -ScriptBlock { Start-MpScan -ScanType FullScan -ErrorAction Stop }
        Wait-Spin $j 'Analyse complète Windows Defender'
        $script:MpScanning = $false; if ($Ui) { $Ui.MpScanning = $false }
        $ok = ($j.State -eq 'Completed'); Remove-Job $j -Force
        $script:FullScanFound = @(Get-MpThreatDetection | Where-Object { $_.InitialDetectionTime -ge $start.AddMinutes(-1) }).Count
        if (-not $ok) { $script:FullScanState = 'erreur'; Write-Host '    L''analyse complète n''a pas pu se terminer.' -ForegroundColor Yellow }
        elseif ($script:FullScanFound) { $script:FullScanState = 'menace'; Write-Host ('    × ' + $script:FullScanFound + ' menace(s) trouvée(s) : voir Sécurité Windows → Historique de protection.') -ForegroundColor Red }
        else { $script:FullScanState = 'propre'; Write-Host ('    ' + $G.Chk + '  Analyse complète : aucune menace.') -ForegroundColor Green }
    }
}
if ($Online) {
    New-Act 'ss' 'Deuxième avis antivirus (Microsoft Safety Scanner)' 'Outil officiel de Microsoft : téléchargement d''environ 200 Mo, 10 à 20 minutes.' $false @() $false {
        param($sel) Invoke-SafetyScanner
    }
}
if ($null -ne $BiosAge -and $BiosAge -gt 365) {
    New-Act 'bios' 'Chercher une mise à jour du BIOS' ('BIOS daté du ' + $BiosDate.ToString('dd/MM/yyyy') + ' : ouvrez la page du fabricant de votre carte mère.') $false @() $false {
        param($sel)
        Start-Process $BoardPg.Bios
        Write-Host '    > Page ouverte dans votre navigateur. Prenez le BIOS uniquement sur le site officiel du fabricant,' -ForegroundColor DarkGray
        Write-Host '      et suis sa notice (sans coupure de courant pendant la mise à jour).' -ForegroundColor DarkGray
    }
}

# --- Plan d'action : la fenêtre affiche les actions à cocher, puis renvoie le choix ---
function Show-Plan {
    if (-not $Actions.Count) {
        Show-ResultBox ($G.Chk + '  Rien à faire : votre PC est déjà en ordre') 'Green'
        return $false
    }
    $Ui.PlanAnswer = $null
    Send-Ui 'plan' $Actions
    Write-Host 'En attente de votre choix dans le plan d''action…' -ForegroundColor DarkGray
    $script:InPlan = $true
    while ($null -eq $Ui.PlanAnswer) { Test-Cancel; Start-Sleep -Milliseconds 200 }
    $script:InPlan = $false
    # La fenêtre a mis à jour les cases (.On) des actions et de leurs éléments
    return [bool]$Ui.PlanAnswer
}
# --- Exécution des actions cochées, dans l'ordre de la liste ---
function Invoke-Plan {
    $sel = @($Actions | Where-Object { $_.On -and (-not $_.Items.Count -or @($_.Items | Where-Object { $_.On }).Count) })
    if (-not $sel.Count) { $script:PlanState = 'aucune action'; return }
    Start-Phase 'EXÉCUTION DES ACTIONS CHOISIES' @($sel | ForEach-Object { $_.Title })
    if (@($sel | Where-Object { $_.Restore }).Count) { Ensure-RestorePoint }
    foreach ($a in $sel) {
        Step
        Write-Host ('[{0}/{1}]  {2}' -f ($script:Cur + 1), $sel.Count, $a.Title) -ForegroundColor White
        $data = @($a.Items | Where-Object { $_.On } | ForEach-Object { $_.Data })
        try { & $a.Run $data } catch { if ("$($_.Exception.Message)" -eq 'DIAG_ANNULE') { throw }; Write-Host ('× Erreur : ' + $_.Exception.Message) -ForegroundColor Red; Draw-Step $script:Cur 'fail' 100 }
    }
    Finish-Steps
    $script:PlanState = 'fait'
}
if (Show-Plan) { Invoke-Plan } else { $PlanState = 'aucune action' }
}
} catch {
    if ("$($_.Exception.Message)" -ne 'DIAG_ANNULE') { throw }
    $script:Cancelled = $true
    Get-Job | Remove-Job -Force -ErrorAction SilentlyContinue   # recherches de fond encore en route
    $script:CancelPart = $script:PartNo
    if ($script:InPlan -and $script:CancelPart -lt 5) { $script:CancelPart = 5 }
    if ($script:Cur -ge 0) { Draw-Step $script:Cur 'fail' 100 }
    Send-Ui 'activity' ''
    Write-Host '⏹ Diagnostic arrêté : préparation des résultats de ce qui a été fait.' -ForegroundColor Yellow
}

# Préparation des résultats : une erreur imprévue ici n'empêche pas d'afficher et d'enregistrer le rapport
. {
trap { Register-StepError $_ -Results; continue }

# --- Résultats des actions dans le rapport (seulement pour les parties faites) ---
if ($secMal) {
if ($ThreatLeft) { Add-Point $secMal 'Critique' 'Des menaces sont encore actives après la suppression' (($ThreatLeft | ForEach-Object { $_.ThreatName }) -join ', ') 'Sécurité Windows → Protection contre les virus → Options d''analyse → « Analyse Microsoft Defender hors ligne ».' }
elseif ($null -ne $ThreatLeft) {
    foreach ($p in @($secMal.Points | Where-Object { $_.Titre -eq 'Des menaces sont encore présentes' })) { [void]$secMal.Points.Remove($p) }
    Add-Point $secMal 'OK' 'Menaces actives traitées par Windows Defender pendant le diagnostic' '' ''
    $activeNow = @()
}
switch ($FullScanState) {
    'propre' { Add-Point $secMal 'OK' 'Analyse complète : aucune menace' 'Tous les fichiers du PC ont été analysés par Windows Defender.' '' }
    'menace' { Add-Point $secMal 'Attention' "Analyse complète : $FullScanFound menace(s) trouvée(s)" 'Windows Defender les a normalement mises en quarantaine.' 'Sécurité Windows → Protection contre les virus → Historique de protection.' }
    'erreur' { Add-Point $secMal 'Info' 'L''analyse complète n''a pas pu se terminer' '' 'Lancez-la manuellement : Sécurité Windows → Options d''analyse → Analyse complète.' }
}
if ($SSState -eq 'propre') { Add-Point $secMal 'OK' 'Deuxième avis (Safety Scanner) : rien trouvé' '' '' }
elseif ($SSState -eq 'menace') { Add-Point $secMal 'Critique' 'Safety Scanner a trouvé des menaces' $SSDetail 'Il les a normalement supprimées. Relancez une analyse complète de Windows Defender pour confirmer.' }
elseif ($SSState -ne 'non demandé') { Add-Point $secMal 'Info' ('Deuxième avis non abouti : ' + $SSState) '' 'Vous pouvez le relancer plus tard.' }

}

if (Done 3) {
# Logiciels
if ($UpdState -eq 'ok' -and $Upgrades.Count -eq 0) { Add-Point $secUpd 'OK' 'Tous les logiciels sont à jour' '' '' }
elseif ($UpdState -eq 'ok') {
    $rows = @(); $rows = foreach ($u in $Upgrades) {
        $lvl = 'Attention'; $st = 'À faire'
        if ($UpdDone.ContainsKey($u.Id)) { $lvl = 'OK'; $st = 'Installée' }
        elseif ($UpdFail.ContainsKey($u.Id)) { $st = 'Échec : ' + $UpdFail[$u.Id].Msg }
        [pscustomobject]@{ Niveau = $lvl; Nom = $u.Nom; 'Version actuelle' = $u.Version; 'Nouvelle version' = $u.Nouvelle; 'État' = $st; Identifiant = $u.Id }
    }
    Add-Html $secUpd "<p class='note'>Vérification faite avec winget, l'outil officiel de Windows. Les logiciels qu'il ne connaît pas ne sont pas vérifiés.</p>"
    Add-Html $secUpd (Get-Table $rows @('Niveau', 'Nom', 'Version actuelle', 'Nouvelle version', 'État', 'Identifiant') 'Mises à jour')
    $left = $Upgrades.Count - $UpdInstalled - $UpdFail.Count
    if ($UpdInstalled) { Add-Point $secUpd 'OK' "$UpdInstalled logiciel(s) mis à jour pendant le diagnostic" '' '' }
    if ($left) { Add-Point $secUpd 'Attention' "$left logiciel(s) pas encore à jour" (Get-Names @($rows | Where-Object { $_.'État' -eq 'À faire' }) 'Attention') 'Relancez le diagnostic et cochez-les dans le plan d''action.' }
    if ($UpdFail.Count) {
        Add-Point $secUpd 'Attention' "$($UpdFail.Count) logiciel(s) n'ont pas pu être mis à jour" (@($UpdFail.Values | ForEach-Object { $_.Nom }) -join ', ') 'La raison est dans le tableau. Chaque bouton ouvre la page où télécharger la mise à jour.' @($UpdFail.Values | ForEach-Object { [pscustomobject]@{ Text = 'Télécharger ' + $_.Nom; Url = $_.Url } })
        Add-Html $secUpd (Get-Links 'Télécharger la mise à jour sur le site de l''éditeur' @($UpdFail.Values | ForEach-Object { [pscustomobject]@{ Text = $_.Nom + ' : ' + $_.Msg; Url = $_.Url } }))
    }
}
if ($UpdState -eq 'ok' -and $UpdSkip.Count) { Add-Point $secUpd 'Info' "$($UpdSkip.Count) logiciel(s) que winget ne peut pas mettre à jour" (@($UpdSkip | ForEach-Object { $_.Nom }) -join ', ') 'Aucune urgence : ouvrez-les, beaucoup se mettent à jour automatiquement. La raison est dans l''onglet Mises à jour.' @($UpdSkip | ForEach-Object { [pscustomobject]@{ Text = 'Site de ' + $_.Nom; Url = $_.Url } }) }
if ($UpdState -eq 'ok') { }
elseif ($UpdState -eq 'désactivé') { Add-Point $secUpd 'Info' 'Mises à jour non recherchées' 'Cette recherche est désactivée dans l''onglet Paramètres.' '' }
elseif ($UpdState -eq 'hors ligne') { Add-Point $secUpd 'Info' 'Mises à jour non vérifiées : pas de connexion Internet' '' 'Connectez le PC à Internet puis relancez le diagnostic.' }
elseif ($UpdState -eq 'sans winget') { Add-Point $secUpd 'Attention' 'L''outil de mise à jour de Windows (winget) est absent' 'Il sert à vérifier et installer les mises à jour des logiciels.' 'Ouvrez le Microsoft Store, cherchez « Programme d''installation d''application » puis installez-le ou mettez-le à jour.' }
else { Add-Point $secUpd 'Attention' 'La recherche des mises à jour a échoué' '' 'Ouvrez le Microsoft Store et mettez à jour « Programme d''installation d''application », puis relancez le diagnostic.' }

# Windows Update
if ($WuState -eq 'ok' -and $WuList.Count -eq 0) { Add-Point $secUpd 'OK' 'Windows et les pilotes sont à jour' '' '' }
elseif ($WuState -eq 'ok') {
    $selIds = @($WuSel | ForEach-Object { $_.Id })
    $wrows = @(); $wrows = foreach ($w in $WuList) {
        $lvl = 'Attention'; if ($w.Facultative -and -not $w.Repare) { $lvl = 'Info' }
        $st = 'À faire'; if ($WuDone -and $selIds -contains $w.Id) { $st = 'Installation demandée' }
        [pscustomobject]@{ Niveau = $lvl; Nom = $w.Titre; Type = $w.Type; Taille = "$($w.Taille) Mo"; 'Facultative' = $(if ($w.Facultative) { 'Oui' } else { 'Non' }); 'Appareil réparé' = $w.Repare; 'État' = $st }
    }
    Add-Html $secUpd (Get-Table $wrows @('Niveau', 'Nom', 'Type', 'Taille', 'Facultative', 'Appareil réparé', 'État') 'Windows Update (Windows et pilotes)')
    $leftW = $WuImp.Count; if ($WuDone) { $leftW = [math]::Max(0, $WuImp.Count - $WuInstalled) }
    if ($WuInstalled) { Add-Point $secUpd 'OK' "$WuInstalled mise(s) à jour Windows installée(s) pendant le diagnostic" $(if ($WuReboot) { 'Redémarrage nécessaire.' } else { '' }) '' }
    if ($leftW -gt 0) { Add-Point $secUpd 'Attention' "$leftW mise(s) à jour Windows importante(s) en attente" '' 'Paramètres → Windows Update → Installer, ou relancez le diagnostic et cochez-les dans le plan d''action.' }
}
elseif ($WuState -notin 'hors ligne', 'désactivé') { Add-Point $secUpd 'Attention' 'Impossible de vérifier Windows Update' '' 'Ouvrez Paramètres → Windows Update → Rechercher des mises à jour.' }

# Appareils sans pilote : bilan après Windows Update
if ($DrvMissing.Count -and $DrvPoint) {
    $selIds  = @($WuSel | ForEach-Object { $_.Id })
    $wuFor   = @($WuList | Where-Object { $_.Repare } | ForEach-Object { $_.Repare } | Select-Object -Unique)
    $instFor = @($WuList | Where-Object { $_.Repare -and $WuDone -and ($selIds -contains $_.Id) } | ForEach-Object { $_.Repare } | Select-Object -Unique)
    $left    = @($DrvMissing | Where-Object { $DrvFixed -notcontains $_.Nom })
    if ($DrvFixed.Count) { Add-Point $DrvSec 'OK' "$($DrvFixed.Count) appareil(s) réparé(s) : pilote installé par Windows Update" ($DrvFixed -join ', ') '' }
    if ($left.Count -eq 0) { [void]$DrvSec.Points.Remove($DrvPoint) }
    else {
        $DrvPoint.Liens  = @($DrvPoint.Liens | Where-Object { $DrvFixed -notcontains $_.Nom })
        $DrvPoint.Titre  = "$($left.Count) appareil(s) sans pilote ou en erreur"
        $DrvPoint.Detail = (@($left | Select-Object -First 6 | ForEach-Object { $_.Nom }) -join ', ')
        $adv = @()
        $aReb = @($left | Where-Object { $instFor -contains $_.Nom } | ForEach-Object { $_.Nom })
        $aWu  = @($left | Where-Object { $wuFor -contains $_.Nom -and $instFor -notcontains $_.Nom } | ForEach-Object { $_.Nom })
        $aNo  = @($left | Where-Object { $wuFor -notcontains $_.Nom } | ForEach-Object { $_.Nom })
        if ($aReb.Count) { $adv += "Pilote installé pour $($aReb -join ', ') : redémarrez le PC pour finir." }
        if ($aWu.Count)  { $adv += "Windows Update a un pilote pour $($aWu -join ', ') : relancez le diagnostic et cochez-le dans le plan d'action." }
        if ($aNo.Count) {
            if ($WuState -eq 'ok') { $adv += "Windows Update n'a pas de pilote pour $($aNo -join ', ') : téléchargez-le sur le site du fabricant du PC (page « Assistance » de votre modèle) ou via les liens du catalogue Microsoft ci-dessous." }
            else { $adv += 'Connectez le PC à Internet et relancez le diagnostic : il cherchera les pilotes dans Windows Update. Sinon : site du fabricant du PC (page « Assistance » de votre modèle).' }
        }
        $DrvPoint.Conseil = ($adv -join ' ')
    }
}

}

if (Done 4) {
# Fichiers temporaires
$clRows = for ($i = 0; $i -lt 4; $i++) { [pscustomobject]@{ Nom = $kNames[$i]; Taille = (Fmt-Size $sizes[$kinds[$i]]) } }
Add-Html $secCl (Get-Table $clRows @('Nom', 'Taille') 'Espace occupé par des fichiers inutiles (avant nettoyage)')
if ($CleanState -eq 'fait') { Add-Point $secCl 'OK' ((Fmt-Size $CleanFreed) + ' libérés pendant le diagnostic') '' '' }
elseif ($cleanTotal -ge 1GB) { Add-Point $secCl 'Info' ((Fmt-Size $cleanTotal) + ' pourraient être libérés') '' 'Relancez le diagnostic et cochez le nettoyage dans le plan d''action.' }
if ($RamPlanned) {
    $secHw = $Sections | Where-Object { $_.Id -eq 'hw' } | Select-Object -First 1
    if ($secHw) { Add-Point $secHw 'Info' 'Test de la mémoire programmé' 'Il se lancera au prochain redémarrage.' 'Le résultat apparaîtra dans le prochain diagnostic.' }
}

# Fichiers en double
if (-not (Test-Off 'StepDup')) { Add-Html $secDup ("<p class='note'>Dossiers analysés : " + (E ($DupRoots -join ' · ')) + ". Fichiers de plus de $dupMin Mo, comparés octet par octet (empreinte SHA-256). Les fichiers OneDrive non téléchargés ne sont pas lus.</p>") }
if ($DupPartial) { Add-Html $secDup "<p class='note'>Analyse arrêtée au bout de 8 minutes : il peut rester d'autres doublons.</p>" }
Add-Html $secDup (Get-Table @($DupRows | Select-Object -First 300) @('Nom', 'Taille', 'Copie gardée') 'Copies en trop (la copie gardée n''est jamais touchée)')
if ($DupDone) { Add-Point $secDup 'OK' ("$DupDone copie(s) mise(s) à la Corbeille · " + (Fmt-Size $DupFreed)) 'Elles restent récupérables dans la Corbeille tant que vous ne la videz pas.' '' }
$dupLeft = $DupItems.Count - $DupDone
if (Test-Off 'StepDup') { Add-Point $secDup 'Info' 'Fichiers en double non recherchés' 'Cette recherche est désactivée dans l''onglet Paramètres.' '' }
elseif (-not $DupItems.Count) { Add-Point $secDup 'OK' 'Aucun fichier en double dans vos dossiers personnels' '' '' }
elseif ($dupLeft -gt 0) { Add-Point $secDup 'Info' "$dupLeft fichier(s) en double encore présent(s)" ('Environ ' + (Fmt-Size ([math]::Max(0.0, $DupTotal - $DupFreed))) + ' en trop.') 'Relancez le diagnostic et cochez « fichiers en double » dans le plan d''action, ou triez-les vous-même avec le tableau ci-dessous.' }

# Restes de logiciels désinstallés
$orRows = @(); $orRows = foreach ($x in @($LnkItems) + @($OrphItems)) { [pscustomobject]@{ Type = $x.Type; Nom = $x.Chemin; Taille = (Fmt-Size $x.Taille); 'Détail' = $x.Detail } }
Add-Html $secOrph "<p class='note'>Raccourcis du menu Démarrer et du Bureau qui mènent à un programme disparu, dossiers vides du menu Démarrer, et dossiers d'AppData, ProgramData et Program Files qui ne correspondent à aucun logiciel installé et n'ont pas servi depuis 90 jours.</p>"
Add-Html $secOrph (Get-Table @($orRows | Select-Object -First 300) @('Type', 'Nom', 'Taille', 'Détail') 'Éléments repérés')
if ($LnkDone) { Add-Point $secOrph 'OK' "$LnkDone raccourci(s) cassé(s) ou dossier(s) vide(s) retiré(s)" 'Mis à la Corbeille.' '' }
if ($OrphDone) { Add-Point $secOrph 'OK' ("$OrphDone dossier(s) de logiciels désinstallés mis à la Corbeille · " + (Fmt-Size $OrphFreed)) 'Récupérables dans la Corbeille tant que vous ne la videz pas.' '' }
$lnkLeft = $LnkItems.Count - $LnkDone; $orphLeft = $OrphItems.Count - $OrphDone
if (-not $LnkItems.Count -and -not $OrphItems.Count) { Add-Point $secOrph 'OK' 'Aucun reste de logiciel désinstallé' '' '' }
if ($lnkLeft -gt 0) { Add-Point $secOrph 'Info' "$lnkLeft raccourci(s) cassé(s) ou dossier(s) vide(s)" '' 'Relancez le diagnostic et cochez-les dans le plan d''action.' }
if ($orphLeft -gt 0) { Add-Point $secOrph 'Info' "$orphLeft dossier(s) de logiciels désinstallés" ('Environ ' + (Fmt-Size ([math]::Max(0.0, $OrphTotal - $OrphFreed))) + ' au total.') 'Vérifiez la liste : si vous ne reconnaissez pas un logiciel, cochez-le dans le plan d''action au prochain diagnostic.' }

# Fichiers de Windows
$fixAdv = 'Paramètres → Système → Récupération → « Résoudre les problèmes à l''aide de Windows Update » : Windows se réinstalle en gardant vos fichiers et vos logiciels.'
switch ($RepState) {
    'ok'         { Add-Point $secRep 'OK' 'Vérification complète : aucun fichier de Windows endommagé' 'Faite avec sfc pendant le diagnostic.' '' }
    'réparé'     { Add-Point $secRep 'OK' 'Fichiers de Windows endommagés réparés' 'Réparés par sfc et DISM pendant le diagnostic.' 'Redémarrez le PC pour terminer la réparation.' }
    'échec'      { Add-Point $secRep 'Critique' 'Des fichiers de Windows endommagés n''ont pas pu être réparés' "Détails : C:\Windows\Logs\CBS\CBS.log" $fixAdv }
    'impossible' { Add-Point $secRep 'Info' 'La réparation n''a pas pu se faire' 'Une installation ou un redémarrage était en attente.' 'Redémarrez le PC puis relancez le diagnostic.' }
    'inconnu'    { Add-Point $secRep 'Info' 'Résultat de la réparation non lisible' 'Détails : C:\Windows\Logs\CBS\CBS.log' '' }
    default {
        if ($ImgState -eq 'Repairable')        { Add-Point $secRep 'Attention' 'Des fichiers de Windows sont endommagés' 'Windows les a repérés lui-même.' 'Relancez le diagnostic et cochez la réparation dans le plan d''action.' }
        elseif ($ImgState -eq 'NonRepairable') { Add-Point $secRep 'Critique' 'Des fichiers de Windows sont gravement endommagés' 'Windows ne peut pas les réparer seul.' $fixAdv }
        elseif ($ImgState -eq 'Healthy')       { Add-Point $secRep 'OK' 'Windows n''a pas signalé de fichiers endommagés' 'Vérification rapide. La réparation complète (plan d''action) vérifie tous les fichiers.' '' }
    }
}

}

# =====================================================================
# RÉSULTATS
# =====================================================================
# --- Sentinelle : modifications de la clé pendant l'analyse ---
$GuardEvents = @()
if ($Guard) {
    $GuardEvents = @($Guard.Snapshot())
    if ($GuardEvents.Count) {
        $why = 'Un programme du PC a écrit sur la clé pendant l''analyse.'
        if ($MalFound.Count) { $why += ' Une partie peut venir de Windows Defender, qui a supprimé des menaces.' }
        Add-Point $secKey 'Critique' "$($GuardEvents.Count) modification(s) de la clé pendant l'analyse" $why 'Ne lancez plus rien depuis cette clé et ne la branchez sur aucun autre PC. Faites-la analyser sur un PC sain, puis remettez l''outil d''origine. Ce PC est probablement infecté : analyse complète « hors ligne » de Microsoft Defender conseillée.'
        $gRows = @(); $gRows = foreach ($g in ($GuardEvents | Select-Object -First 100)) { [pscustomobject]@{ Niveau = 'Critique'; Nom = $g } }
        Add-Html $secKey (Get-Table $gRows @('Niveau', 'Nom') 'Modifications de la clé repérées en direct par la sentinelle')
    } else {
        Add-Point $secKey 'OK' 'Aucun programme n''a touché à la clé pendant l''analyse' 'Surveillance en direct de la clé pendant tout le diagnostic.' ''
    }
}

# --- Diagnostic arrêté : les parties non faites sont listées comme « annulées » ---
$PartTitles = @('Virus et programmes malveillants', 'État de santé du PC', 'Internet et mises à jour', 'Fichiers inutiles', 'Plan d''action')
if ($script:Cancelled) {
    $secCan = New-Section 'cancel' 'Parties annulées' '⏹'
    for ($n = 1; $n -le 5; $n++) {
        if (Done $n) { continue }
        if ($n -eq $script:CancelPart) { Add-Point $secCan 'Info' ("Partie $n · " + $PartTitles[$n - 1] + ' : interrompue, annulé') 'Le diagnostic a été arrêté pendant cette partie : seuls les contrôles déjà terminés sont dans les résultats.' 'Relancez le diagnostic pour la faire en entier.' }
        else { Add-Point $secCan 'Info' ("Partie $n · " + $PartTitles[$n - 1] + ' : non effectuée, annulé') 'Le diagnostic a été arrêté avant cette partie.' 'Relancez le diagnostic pour la faire.' }
    }
    # En tête des résultats, pour qu'on voie tout de suite ce qui manque
    $Sections.Remove($secCan); $Sections.Insert(0, $secCan)
}

# --- Étapes qui ont eu une erreur imprévue : listées, sans retirer de points ---
if ($script:StepErrors.Count) {
    $secErr = New-Section 'errors' 'Erreurs du diagnostic' '⚠️'
    foreach ($e in $script:StepErrors) {
        Add-Point $secErr 'Info' ("« $($e.Etape) » : contrôle incomplet") ("Erreur (ligne $($e.Ligne)) : $($e.Message)") 'Le reste du diagnostic a continué. Relancez-le ; si l''erreur revient, conservez ce rapport pour la corriger.'
    }
}

$all  = @(); $all  = foreach ($s in $Sections) { foreach ($p in $s.Points) { $p } }
$nC   = @($all | Where-Object { $_.Niveau -eq 'Critique' }).Count
$nA   = @($all | Where-Object { $_.Niveau -eq 'Attention' }).Count
$nOK  = @($all | Where-Object { $_.Niveau -eq 'OK' }).Count
if ($nC)     { $verdict = 'Des problèmes importants ont été trouvés'; $vcls = 'crit'; $vsub = 'Commencez par les points en rouge ci-dessous.' }
elseif ($nA) { $verdict = 'Quelques points à vérifier'; $vcls = 'warn'; $vsub = 'Rien de grave à première vue, mais jette un œil aux points en orange.' }
else         { $verdict = 'Tout semble en ordre'; $vcls = 'ok'; $vsub = 'Aucun problème détecté.' }
if ($script:Cancelled) { $verdict = 'Diagnostic arrêté avant la fin'; $vsub = 'Les parties non faites sont marquées « annulé ». La note ne compte que ce qui a été vérifié.' }
$dur = [int]((Get-Date) - $t0).TotalSeconds

# --- Note sur 100 : chaque catégorie retire des points, avec un plafond ---
$Caps = @{ cancel = 0; errors = 0; mal = 50; sec = 30; disk = 20; drv = 15; apps = 15; hw = 15; sys = 10; bios = 10; dup = 0; orph = 0; start = 10; tasks = 10; svc = 10; proc = 10; net = 10; logs = 10; upd = 10; brw = 10; clean = 0; perf = 15; inet = 10; repair = 15; key = 30 }
$Lost = @(); $Lost = foreach ($s in $Sections) {
    $c = @($s.Points | Where-Object { $_.Niveau -eq 'Critique' }).Count
    $a = @($s.Points | Where-Object { $_.Niveau -eq 'Attention' }).Count
    $cap = 10; if ($Caps.ContainsKey($s.Id)) { $cap = $Caps[$s.Id] }
    $d = [math]::Min($cap, 15 * $c + 4 * $a)
    if ($d -gt 0) { [pscustomobject]@{ Nom = $s.Title; Points = $d } }
}
$Score = [math]::Max(0, 100 - [int](($Lost | Measure-Object Points -Sum).Sum))
if ($Score -ge 90)     { $Grade = 'Excellent';    $ScoreCol = 'Green';  $vcls = 'ok' }
elseif ($Score -ge 75) { $Grade = 'Bon état';     $ScoreCol = 'Green';  $vcls = 'ok' }
elseif ($Score -ge 50) { $Grade = 'État moyen';   $ScoreCol = 'Yellow'; $vcls = 'warn' }
else                   { $Grade = 'Mauvais état'; $ScoreCol = 'Red';    $vcls = 'crit' }
if ($script:Cancelled) { $Grade = $Grade + ' (note partielle)'; $ScoreCol = 'Gray' }

# --- Historique : évolution de la note ---
$Delta = $null; $EvoTxt = ''
if ($script:LastRun -and -not $script:Cancelled) {
    $Delta = $Score - [int]$script:LastRun.Score
    $sign = ''; if ($Delta -gt 0) { $sign = '+' }
    $EvoTxt = ('{0} → {1} ({2}{3}) depuis le {4}' -f $script:LastRun.Score, $Score, $sign, $Delta, ([datetime]$script:LastRun.Date).ToString('dd/MM/yyyy'))
}
# Un diagnostic arrêté n'entre pas dans l'historique des notes (note partielle)
$NewHist = @($History)
if (-not $script:Cancelled) { $NewHist = @(@($History) + [pscustomobject]@{ Date = (Get-Date).ToString('s'); Debut = $RunStart.ToString('s'); Score = $Score; Critiques = $nC; Attentions = $nA } | Select-Object -Last 30) }
if (-not $script:Cancelled) { try {
    New-Item -ItemType Directory -Force -Path (Split-Path -Parent $HistFile) -ErrorAction Stop | Out-Null
    ConvertTo-Json -InputObject $NewHist -Depth 3 | Set-Content -LiteralPath $HistFile -Encoding UTF8
} catch {} }


# =====================================================================
#  RÉSULTATS : affichés dans la fenêtre, et copie texte dans « Rapports »
# =====================================================================
# --- Résumé : une ligne par grand thème (capturé par Write-Host, voir $script:SumMode) ---
# Une partie arrêtée par le bouton « Arrêter » est marquée « annulé » au lieu d'un résultat
function Skip([int]$n) {
    if (Done $n) { return $false }
    if ($script:CancelPart -eq $n) { Write-Host '⏹ Interrompu : annulé' -ForegroundColor DarkGray }
    else { Write-Host '⏹ Non effectué : annulé' -ForegroundColor DarkGray }
    return $true
}
$script:SumMode = $true
Write-Host 'Clé USB' -NoNewline
if (-not $OnKey) { Write-Host 'Non vérifiée (outil lancé depuis le PC)' -ForegroundColor DarkGray }
elseif (@($KeyIssues | Where-Object { $_.Niveau -eq 'Critique' }).Count -or $GuardEvents.Count) { Write-Host '× Modifiée : ne lancez plus rien depuis la clé' -ForegroundColor Red }
elseif (@($KeyIssues | Where-Object { $_.Niveau -ne 'Info' }).Count) { Write-Host ('Éléments inattendus · empreinte ' + $KeyPrint) -ForegroundColor Yellow }
elseif ($KeyState -eq 'ok') { Write-Host ($G.Chk + ' Intacte · empreinte ' + $KeyPrint) -ForegroundColor Green }
else { Write-Host ('Pas encore scellée · empreinte ' + $KeyPrint) -ForegroundColor Yellow }
Write-Host 'Virus et programmes malveillants' -NoNewline
if (Skip 1) { }
elseif ($MalState -eq 'désactivé') { Write-Host ('Non fait : ' + $OffTxt) -ForegroundColor DarkGray }
elseif ($MalState -eq 'autre antivirus') { Write-Host 'À vérifier avec votre antivirus' -ForegroundColor Yellow }
elseif (@($MalFound | Where-Object { -not $_.Traitee }).Count + @($activeNow).Count) { Write-Host '× Menaces encore présentes' -ForegroundColor Red }
elseif ($MalFound.Count) { Write-Host ($G.Chk + " $($MalFound.Count) menace(s) supprimée(s)") -ForegroundColor Yellow }
elseif ($MalState -eq 'erreur') { Write-Host 'Analyse incomplète' -ForegroundColor Yellow }
else { Write-Host ($G.Chk + ' Aucun trouvé') -ForegroundColor Green }
Write-Host 'BIOS' -NoNewline
if (Skip 2) { }
elseif ($null -eq $BiosAge) { Write-Host 'Date non lisible' -ForegroundColor DarkGray }
elseif ($BiosAge -gt 730) { Write-Host ('Ancien (' + $BiosDate.ToString('dd/MM/yyyy') + ') : cherchez une mise à jour') -ForegroundColor Yellow }
else { Write-Host ($G.Chk + ' ' + $bios.SMBIOSBIOSVersion + ' du ' + $BiosDate.ToString('dd/MM/yyyy')) -ForegroundColor Green }
Write-Host 'Vitesse du PC' -NoNewline
$bootPart = ''; if ($null -ne $BootSec) { $bootPart = "démarrage en $BootSec s" }
if (Skip 2) { }
elseif ($PerfBad) { Write-Host ("$PerfBad point(s) ralentissent le PC" + $(if ($bootPart) { " · $bootPart" } else { '' })) -ForegroundColor Yellow }
else { Write-Host ($G.Chk + ' Rien ne ralentit le PC' + $(if ($bootPart) { " · $bootPart" } else { '' })) -ForegroundColor Green }
if ((Done 2) -and $DrvMissing.Count) {
    Write-Host 'Appareils sans pilote' -NoNewline
    $dl = $DrvMissing.Count - $DrvFixed.Count
    if ($dl -le 0) { Write-Host ($G.Chk + " $($DrvFixed.Count) réparé(s)") -ForegroundColor Green }
    else { Write-Host ("$dl sans pilote" + $(if ($DrvFixed.Count) { " ($($DrvFixed.Count) réparé(s))" } else { '' })) -ForegroundColor Yellow }
}
Write-Host 'Internet' -NoNewline
if (Skip 3) { }
elseif ($null -ne $Down) {
    $ic = 'Green'; if ($Down -lt 10) { $ic = 'Yellow' }; if ($Down -lt 3) { $ic = 'Red' }
    Write-Host ('↓ ' + (Fmt-Mbps $Down) + '   ↑ ' + (Fmt-Mbps $Up)) -ForegroundColor $ic
} elseif (-not $Online) { Write-Host 'Pas de connexion' -ForegroundColor Yellow }
elseif (Test-Off 'StepSpeed') { Write-Host 'Connecté (vitesse désactivée dans les paramètres)' -ForegroundColor DarkGray }
else { Write-Host 'Vitesse non mesurée' -ForegroundColor Yellow }
Write-Host 'Logiciels' -NoNewline
if (Skip 3) { }
else {
    switch ($UpdState) {
        'ok' {
            $left = $Upgrades.Count - $UpdInstalled
            if ($left -eq 0 -and $Upgrades.Count -eq 0) { Write-Host ($G.Chk + ' Tous les logiciels sont à jour') -ForegroundColor Green }
            elseif ($left -eq 0) { Write-Host ($G.Chk + " $UpdInstalled logiciel(s) mis à jour, tout est à jour") -ForegroundColor Green }
            else { Write-Host "$left logiciel(s) pas encore à jour ($UpdInstalled installé(s))" -ForegroundColor Yellow }
        }
        'désactivé'   { Write-Host ('Non vérifiés : ' + $OffTxt) -ForegroundColor DarkGray }
        'hors ligne'  { Write-Host 'Non vérifiés (pas d''Internet)' -ForegroundColor Yellow }
        'sans winget' { Write-Host 'Non vérifiés (winget absent)' -ForegroundColor Yellow }
        default       { Write-Host 'La vérification a échoué' -ForegroundColor Yellow }
    }
}
Write-Host 'Windows et pilotes' -NoNewline
if (Skip 3) { }
elseif ($WuState -eq 'ok') {
    $impLeft = $WuImp.Count; if ($WuDone) { $impLeft = [math]::Max(0, $WuImp.Count - $WuInstalled) }
    if ($WuList.Count -eq 0) { Write-Host ($G.Chk + ' À jour') -ForegroundColor Green }
    elseif ($impLeft -le 0) { Write-Host ($G.Chk + " À jour ($WuInstalled installée(s))") -ForegroundColor Green }
    else { Write-Host "$impLeft mise(s) à jour importante(s) en attente" -ForegroundColor Yellow }
    if ($WuReboot) { Write-Host 'Redémarrage nécessaire pour terminer' -ForegroundColor Yellow }
} elseif ($WuState -eq 'désactivé') { Write-Host ('Non vérifiés : ' + $OffTxt) -ForegroundColor DarkGray }
elseif ($WuState -eq 'hors ligne') { Write-Host 'Non vérifiés (pas d''Internet)' -ForegroundColor Yellow }
else { Write-Host 'La vérification a échoué' -ForegroundColor Yellow }
Write-Host 'Fichiers temporaires' -NoNewline
if (Skip 4) { }
elseif ($CleanState -eq 'fait') { Write-Host ($G.Chk + ' ' + (Fmt-Size $CleanFreed) + ' libérés') -ForegroundColor Green }
elseif ($cleanTotal -lt 50MB) { Write-Host ($G.Chk + ' Déjà propre') -ForegroundColor Green }
else { Write-Host ((Fmt-Size $cleanTotal) + ' à libérer (non fait)') -ForegroundColor Yellow }
Write-Host 'Fichiers en double' -NoNewline
if (Skip 4) { }
elseif (Test-Off 'StepDup') { Write-Host ('Non recherchés : ' + $OffTxt) -ForegroundColor DarkGray }
elseif (-not $DupItems.Count) { Write-Host ($G.Chk + ' Aucun') -ForegroundColor Green }
elseif ($DupDone) { Write-Host ($G.Chk + " $DupDone mis à la Corbeille · " + (Fmt-Size $DupFreed) + $(if ($DupItems.Count - $DupDone) { " · $($DupItems.Count - $DupDone) restant(s)" } else { '' })) -ForegroundColor Green }
else { Write-Host ("$($DupItems.Count) copie(s) en trop · " + (Fmt-Size $DupTotal) + ' (non supprimées)') -ForegroundColor Yellow }
Write-Host 'Restes de logiciels' -NoNewline
$restLeft = ($LnkItems.Count - $LnkDone) + ($OrphItems.Count - $OrphDone)
if (Skip 4) { }
elseif (-not ($LnkItems.Count + $OrphItems.Count)) { Write-Host ($G.Chk + ' Aucun') -ForegroundColor Green }
elseif ($restLeft -le 0) { Write-Host ($G.Chk + ' ' + ($LnkDone + $OrphDone) + ' élément(s) mis à la Corbeille') -ForegroundColor Green }
else { Write-Host ("$restLeft élément(s) repéré(s)" + $(if ($LnkDone + $OrphDone) { ' · ' + ($LnkDone + $OrphDone) + ' retiré(s)' } else { ' (non supprimés)' })) -ForegroundColor Yellow }
Write-Host 'Fichiers de Windows' -NoNewline
if (Skip 4) { }
else {
    switch ($RepState) {
        'ok'         { Write-Host ($G.Chk + ' Vérifiés, aucun endommagé') -ForegroundColor Green }
        'réparé'     { Write-Host ($G.Chk + ' Réparés : redémarrez le PC') -ForegroundColor Green }
        'échec'      { Write-Host '× Certains n''ont pas pu être réparés' -ForegroundColor Red }
        'impossible' { Write-Host 'Réparation impossible : redémarrez, puis relancez' -ForegroundColor Yellow }
        'inconnu'    { Write-Host 'Résultat illisible' -ForegroundColor Yellow }
        default {
            if ($ImgState -eq 'Repairable') { Write-Host 'Fichiers endommagés : réparation conseillée' -ForegroundColor Yellow }
            elseif ($ImgState -eq 'NonRepairable') { Write-Host '× Fichiers gravement endommagés' -ForegroundColor Red }
            elseif ($ImgState -eq 'Healthy') { Write-Host ($G.Chk + ' Aucun problème signalé') -ForegroundColor Green }
            else { Write-Host $(if (Test-Off 'StepWin') { 'Non vérifiés : ' + $OffTxt } else { 'Non vérifiés' }) -ForegroundColor DarkGray }
        }
    }
}
Write-Host 'Plan d''action' -NoNewline
if ($script:Cancelled -and $script:CancelPart -lt 5) { Write-Host '⏹ Non effectué : annulé' -ForegroundColor DarkGray }
elseif ($script:Cancelled -and $PlanState -eq 'fait') { Write-Host '⏹ Actions interrompues : annulé' -ForegroundColor DarkGray }
elseif ($script:Cancelled -and $script:Cur -ge 0 -and $script:PartNo -ge 5) { Write-Host '⏹ Actions interrompues : annulé' -ForegroundColor DarkGray }
elseif ($script:Cancelled) { Write-Host '⏹ Annulé avant de lancer les actions' -ForegroundColor DarkGray }
elseif ($PlanState -eq 'fait') { Write-Host ($G.Chk + ' Actions cochées faites') -ForegroundColor Green }
else { Write-Host 'Aucune action lancée' -ForegroundColor DarkGray }
if ($script:RpState) {
    Write-Host 'Point de restauration' -NoNewline
    if ($script:RpState -eq 'échec') { Write-Host 'Non créé' -ForegroundColor Yellow } else { Write-Host ($G.Chk + ' En place') -ForegroundColor Green }
}
$script:SumMode = $false
}
$script:SumMode = $false

# --- Envoi des résultats à la fenêtre, et copie rangée dans « Rapports » (consultable dans le logiciel) ---
$histRows = @($NewHist | Select-Object -Last 10 | ForEach-Object { [pscustomobject]@{ Date = ([datetime]$_.Date).ToString('dd/MM/yyyy HH:mm'); Score = $_.Score } })
$stamp = Get-Date -Format 'yyyy-MM-dd_HH-mm-ss'
$file = Join-Path $repDir "Rapport_${PcName}_$stamp.xml"
$Report = [pscustomobject]@{
    Date = (Get-Date).ToString('s'); Pc = $PcName; Version = $Version
    Score = $Score; Grade = $Grade; Color = $ScoreCol; Verdict = $verdict; Sub = $vsub
    Evo = $EvoTxt; Delta = $Delta; Crit = $nC; Warn = $nA; Ok = $nOK; Duration = $dur
    Cancelled = $script:Cancelled
    Summary = $script:SumRows; Sections = $Sections; Lost = @($Lost); History = $histRows
    File = $file; Reboot = ($WuReboot -or $RepReboot)
}
try {
    New-Item -ItemType Directory -Force -Path $repDir -ErrorAction Stop | Out-Null
    $Report | Export-Clixml -LiteralPath $file -Depth 8 -Encoding UTF8 -ErrorAction Stop
} catch { $Report.File = '' }
Send-Ui 'report' $Report
if ($Guard) { $Guard.Stop() }
