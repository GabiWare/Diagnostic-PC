# =====================================================================
#  DIAGNOSTIC PC - outils communs des mises à jour de logiciels (winget)
#  © GabiWare · Tous droits réservés
#
#  Utilisé par l'onglet « Mises à jour » et par le plan d'action du
#  diagnostic : explication des échecs en clair, nouvel essai sans les
#  droits administrateur pour les logiciels installés « pour ta session »,
#  et lien vers le site de l'éditeur quand la mise à jour ne passe pas.
# =====================================================================

# Personne connectée à l'écran (le logiciel peut tourner avec un autre compte administrateur)
function Get-SessionInfo {
    $sid = ''; $prof = $env:USERPROFILE
    try {
        $ss = (Get-Process -Id $PID).SessionId
        $ex = Get-CimInstance Win32_Process -Filter "Name='explorer.exe'" -ErrorAction Stop | Where-Object { $_.SessionId -eq $ss } | Select-Object -First 1
        if ($ex) { $sid = [string](Invoke-CimMethod -InputObject $ex -MethodName GetOwnerSid -ErrorAction Stop).Sid }
    } catch {}
    if (-not $sid) { $sid = [Security.Principal.WindowsIdentity]::GetCurrent().User.Value }
    try { $p = [string](Get-ItemProperty -LiteralPath "HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\ProfileList\$sid" -ErrorAction Stop).ProfileImagePath; if ($p -and (Test-Path -LiteralPath $p)) { $prof = $p } } catch {}
    return [pscustomobject]@{ Sid = $sid; Prof = $prof }
}

# Lance winget et attend la fin (sortie lue dans un fichier temporaire)
function Invoke-WingetRaw([string]$exe, [string[]]$a, [int]$timeout = 1800, [scriptblock]$cancel = { $false }) {
    $out = Join-Path $env:TEMP ('diagpc_wg_' + [guid]::NewGuid().ToString('N').Substring(0, 8) + '.txt')
    $p = Start-Process -FilePath $exe -ArgumentList $a -WindowStyle Hidden -PassThru -RedirectStandardOutput $out -ErrorAction Stop
    $null = $p.Handle
    $sw = [Diagnostics.Stopwatch]::StartNew(); $stop = $false
    while (-not $p.HasExited) {
        if ((& $cancel) -or $sw.Elapsed.TotalSeconds -gt $timeout) { try { $p.Kill() } catch {}; $stop = $true; break }
        Start-Sleep -Milliseconds 300
    }
    $p.WaitForExit()
    $txt = ''; try { $txt = [IO.File]::ReadAllText($out, [Text.Encoding]::UTF8); Remove-Item -LiteralPath $out -Force } catch {}
    return [pscustomobject]@{ Code = $p.ExitCode; Text = $txt; Stopped = $stop }
}

# Même commande, mais lancée avec les droits normaux de la personne connectée
# (tâche planifiée temporaire, supprimée aussitôt) : beaucoup d'installeurs « pour ta session » refusent l'administrateur
function Invoke-AsSessionUser([string]$exe, [string[]]$a, [string]$sid, [string]$prof, [int]$timeout = 1800, [scriptblock]$cancel = { $false }) {
    $alias = Join-Path $prof 'AppData\Local\Microsoft\WindowsApps\winget.exe'
    if (Test-Path -LiteralPath $alias) { $exe = $alias }
    $tmp = Join-Path $prof 'AppData\Local\Temp'; if (-not (Test-Path -LiteralPath $tmp)) { $tmp = $env:PUBLIC }
    $tag = [guid]::NewGuid().ToString('N').Substring(0, 8)
    $out = Join-Path $tmp "diagpc_wg_$tag.txt"; $bat = Join-Path $tmp "diagpc_wg_$tag.cmd"
    $name = 'Diagnostic PC - mise a jour ' + $tag
    # Petit fichier de commandes : la console invisible ne rend pas le code de winget, on l'écrit donc à la fin de la sortie
    [IO.File]::WriteAllText($bat, "@echo off`r`nchcp 65001>nul`r`n`"$exe`" $($a -join ' ') > `"$out`" 2>&1`r`n>>`"$out`" echo DIAGPC_CODE=%errorlevel%`r`n", (New-Object Text.UTF8Encoding($false)))   # UTF-8 : un nom de session avec un accent passe aussi
    $line = '--headless cmd.exe /d /c "' + $bat + '"'
    $xml = @"
<?xml version="1.0" encoding="UTF-16"?>
<Task version="1.2" xmlns="http://schemas.microsoft.com/windows/2004/02/mit/task">
  <RegistrationInfo><Author>Diagnostic PC</Author><Description>Mise à jour lancée par Diagnostic PC (tâche temporaire).</Description></RegistrationInfo>
  <Principals><Principal id="Author"><UserId>$sid</UserId><LogonType>InteractiveToken</LogonType><RunLevel>LeastPrivilege</RunLevel></Principal></Principals>
  <Settings><MultipleInstancesPolicy>IgnoreNew</MultipleInstancesPolicy><DisallowStartIfOnBatteries>false</DisallowStartIfOnBatteries><StopIfGoingOnBatteries>false</StopIfGoingOnBatteries><Hidden>true</Hidden><Enabled>true</Enabled><ExecutionTimeLimit>PT1H</ExecutionTimeLimit></Settings>
  <Actions Context="Author"><Exec><Command>$env:WINDIR\System32\conhost.exe</Command><Arguments>$([Security.SecurityElement]::Escape($line))</Arguments></Exec></Actions>
</Task>
"@
    $sv = New-Object -ComObject Schedule.Service; $sv.Connect(); $fo = $sv.GetFolder('\')
    $code = -1; $txt = ''; $stop = $false
    try {
        $t = $fo.RegisterTask($name, $xml, 6, $sid, $null, 3)
        [void]$t.Run($null)
        $sw = [Diagnostics.Stopwatch]::StartNew()
        while ($true) {
            Start-Sleep -Milliseconds 500
            $st = $fo.GetTask($name).State
            if ($st -ne 4 -and $sw.Elapsed.TotalSeconds -gt 3) { break }            # 4 = en cours
            if ((& $cancel) -or $sw.Elapsed.TotalSeconds -gt $timeout) { try { $fo.GetTask($name).Stop(0) } catch {}; $stop = $true; break }
        }
    } finally { try { $fo.DeleteTask($name, 0) } catch {}; Remove-Item -LiteralPath $bat -Force -ErrorAction SilentlyContinue }
    try { $txt = [IO.File]::ReadAllText($out, [Text.Encoding]::UTF8); Remove-Item -LiteralPath $out -Force } catch {}
    $m = [regex]::Match($txt, 'DIAGPC_CODE=(-?\d+)')
    if ($m.Success) { $code = [int]$m.Groups[1].Value; $txt = $txt.Substring(0, $m.Index) } elseif (-not $stop) { $code = -1 }
    return [pscustomobject]@{ Code = $code; Text = $txt; Stopped = $stop }
}

# Code de retour de winget (ou de l'installeur) expliqué en clair
function Get-WingetReason([int]$code, [string]$text) {
    $hex = $code.ToString('X8')
    $r = [pscustomobject]@{ Ok = $false; Reboot = $false; NoRetry = $false; Msg = '' }
    switch ($hex) {
        '00000000' { $r.Ok = $true }
        '8A150109' { $r.Ok = $true; $r.Reboot = $true; $r.Msg = 'Installée : redémarrez le PC pour terminer.' }
        '8A15010B' { $r.Ok = $true; $r.Reboot = $true; $r.Msg = 'Installée : le PC va redémarrer pour terminer.' }
        '8A15010D' { $r.Ok = $true; $r.Msg = 'Déjà à jour.' }
        '8A15010E' { $r.Ok = $true; $r.Msg = 'Déjà à jour : une version plus récente est installée.' }
        '8A150101' { $r.NoRetry = $true; $r.Msg = 'Le logiciel est ouvert : fermez-le (regardez aussi près de l''horloge), puis réessayez.' }
        '8A150111' { $r.NoRetry = $true; $r.Msg = 'Le logiciel est utilisé par un autre programme : fermez les deux, puis réessayez.' }
        '8A150103' { $r.NoRetry = $true; $r.Msg = 'Un de ses fichiers est utilisé : fermez le logiciel, puis réessayez.' }
        '8A150102' { $r.NoRetry = $true; $r.Msg = 'Une autre installation est en cours : attendez qu''elle finisse, puis réessayez.' }
        '8A150105' { $r.NoRetry = $true; $r.Msg = 'Le disque est plein.' }
        '8A150106' { $r.NoRetry = $true; $r.Msg = 'Pas assez de mémoire libre : fermez des logiciels, puis réessayez.' }
        '8A150107' { $r.NoRetry = $true; $r.Msg = 'La connexion Internet a été coupée pendant l''installation.' }
        '8A150008' { $r.NoRetry = $true; $r.Msg = 'Le téléchargement a échoué (connexion, ou fichier retiré du site de l''éditeur).' }
        '8A15010A' { $r.NoRetry = $true; $r.Msg = 'Windows demande un redémarrage avant : redémarrez le PC, puis réessayez.' }
        '8A15010C' { $r.NoRetry = $true; $r.Msg = 'Annulée dans la fenêtre du logiciel.' }
        '8A15010F' { $r.NoRetry = $true; $r.Msg = 'Bloquée par une règle de l''administrateur du PC (entreprise, école).' }
        '8A150113' { $r.NoRetry = $true; $r.Msg = 'Cette version n''est pas compatible avec ce PC.' }
        '8A150011' { $r.NoRetry = $true; $r.Msg = 'Le fichier téléchargé n''est pas celui attendu : par sécurité, il a été refusé. Passez par le site de l''éditeur, ou réessayez dans quelques jours.' }
        '8A150104' { $r.Msg = 'Il manque un composant dont le logiciel a besoin.' }
        '8A150110' { $r.Msg = 'Il manque un composant dont le logiciel a besoin.' }
        '8A150114' { $r.Msg = 'Ce logiciel ne se met pas à jour par-dessus l''ancienne version : passe par son site.' }
        '8A15002B' { $r.Msg = 'winget annonce cette version, mais elle ne s''applique pas à celle installée ici (autre langue ou autre type d''installation).' }
        '8A150014' { $r.Msg = 'winget ne retrouve plus ce logiciel sur le PC.' }
        '8A150108' { $r.Msg = 'Le programme d''installation du logiciel a échoué.' }
        default {
            switch ($code) {
                3010    { $r.Ok = $true; $r.Reboot = $true; $r.Msg = 'Installée : redémarrez le PC pour terminer.' }
                1641    { $r.Ok = $true; $r.Reboot = $true; $r.Msg = 'Installée : le PC va redémarrer pour terminer.' }
                1602    { $r.NoRetry = $true; $r.Msg = 'Annulée dans la fenêtre du logiciel.' }
                1618    { $r.NoRetry = $true; $r.Msg = 'Une autre installation est en cours : attendez qu''elle finisse, puis réessayez.' }
                1603    { $r.Msg = 'Le programme d''installation du logiciel a échoué (erreur 1603).' }
                default { $r.Msg = "Le programme d'installation a échoué (code 0x$hex)." }
            }
        }
    }
    return $r
}

# Le logiciel est-il installé seulement « pour ta session » ?
function Test-UserScopeApp([string]$name, [string]$sid) {
    $n = ([string]$name).TrimEnd([char]0x2026, '.', ' '); if ($n.Length -lt 3 -or -not $sid) { return $false }
    $hit = { param($k) foreach ($e in @(Get-ChildItem -LiteralPath $k -ErrorAction SilentlyContinue)) { $d = [string]$e.GetValue('DisplayName'); if ($d -and $d.StartsWith($n, 'OrdinalIgnoreCase')) { return $true } }; return $false }
    if (-not (& $hit "Registry::HKEY_USERS\$sid\Software\Microsoft\Windows\CurrentVersion\Uninstall")) { return $false }
    foreach ($k in 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall', 'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall') { if (& $hit $k) { return $false } }
    return $true
}

# Page où télécharger le logiciel : celle que donne winget, sinon une recherche
function Read-WingetSite([string]$text, [string]$name) {
    $lines = @($text -split "`n" | ForEach-Object { $_.Trim() })
    foreach ($pat in '^(Page d.accueil|Homepage)\b', '^(URL de l.éditeur|Publisher Url)\b', '^(URL de support|Publisher Support Url)\b', '^(URL des notes de publication|Release Notes Url)\b') {
        foreach ($l in $lines) { if ($l -match $pat -and $l -match '(https?://\S+)') { return $Matches[1] } }
    }
    return ('https://www.bing.com/search?q=' + [uri]::EscapeDataString("$name télécharger dernière version"))
}
function Get-WingetSite([string]$exe, [string]$id, [string]$name) {
    $txt = ''
    try { if ($id -and $id -notmatch [char]0x2026) { $txt = (Invoke-WingetRaw $exe @('show', '--id', $id, '--exact', '--accept-source-agreements', '--disable-interactivity') 60).Text } } catch {}
    return (Read-WingetSite $txt $name)
}
# --- Mises à jour que winget annonce mais ne peut pas installer ---
# Elles reviendraient à chaque recherche : on les retient (logiciel + version), et on ne les repropose
# que si une autre version sort, ou au bout de 30 jours.
function Read-WingetSkip([string]$file) {
    if (-not (Test-Path -LiteralPath $file)) { return @() }
    try { return @((Get-Content -LiteralPath $file -Raw -Encoding UTF8 -ErrorAction Stop | ConvertFrom-Json) | ForEach-Object { $_ } | Where-Object { $_.Id }) } catch { return @() }
}
function Add-WingetSkip([string]$file, [string]$id, [string]$name, [string]$ver, [string]$msg, [string]$url) {
    if (-not $id -or -not $ver) { return }
    try {
        $l = @(Read-WingetSkip $file | Where-Object { $_.Id -ne $id }) + [pscustomobject]@{ Id = $id; Nom = $name; Version = $ver; Msg = $msg; Url = $url; Date = (Get-Date).ToString('s') }
        New-Item -ItemType Directory -Force (Split-Path -Parent $file) | Out-Null
        [IO.File]::WriteAllText($file, (ConvertTo-Json -InputObject @($l) -Depth 3), (New-Object Text.UTF8Encoding($true)))
    } catch {}
}
# Site de l'éditeur, demandé à winget, pour les logiciels à mettre à jour à la main (tous en même temps, 30 secondes au plus)
function Add-WingetSites($list, [string]$exe) {
    $run = @(foreach ($w in @($list | Where-Object { $_ -and [string]$_.Version -match '(?i)^(unknown|inconnue?)$' } | Select-Object -First 6)) {
        $p = $null; $out = Join-Path $env:TEMP ('diagpc_wg_' + [guid]::NewGuid().ToString('N').Substring(0, 8) + '.txt')
        if ($w.Id -and $w.Id -notmatch [char]0x2026) {
            try { $p = Start-Process -FilePath $exe -ArgumentList @('show', '--id', $w.Id, '--exact', '--accept-source-agreements', '--disable-interactivity') -WindowStyle Hidden -PassThru -RedirectStandardOutput $out -ErrorAction Stop; $null = $p.Handle } catch {}
        }
        [pscustomobject]@{ W = $w; P = $p; Out = $out }
    })
    $sw = [Diagnostics.Stopwatch]::StartNew()
    foreach ($r in $run) {
        $txt = ''
        if ($r.P) {
            try {
                if (-not $r.P.WaitForExit([int][math]::Max(1, 30000 - $sw.ElapsedMilliseconds))) { $r.P.Kill(); [void]$r.P.WaitForExit(2000) }
                $txt = [IO.File]::ReadAllText($r.Out, [Text.Encoding]::UTF8)
            } catch {}
            try { [IO.File]::Delete($r.Out) } catch {}
        }
        $r.W | Add-Member -NotePropertyName Site -NotePropertyValue (Read-WingetSite $txt $r.W.Nom) -Force
    }
}# Sépare les vraies mises à jour de celles où il n'y a rien à faire
function Split-WingetList($list, [string]$file) {
    $todo = New-Object Collections.ArrayList; $skip = New-Object Collections.ArrayList; $mem = @(Read-WingetSkip $file)
    foreach ($w in @($list | Where-Object { $_ })) {
        if ([string]$w.Version -match '(?i)^(unknown|inconnue?)$') {
            [void]$skip.Add([pscustomobject]@{ Id = $w.Id; Nom = $w.Nom; Version = ''; Nouvelle = $w.Nouvelle; Url = $(if ($w.PSObject.Properties['Site']) { [string]$w.Site } else { Get-WingetSite '' '' $w.Nom })
                Msg = 'Il ne donne pas sa version à Windows : impossible de savoir s''il est à jour, et winget refuse d''y toucher. Ouvrez-le : beaucoup de ces logiciels se mettent à jour automatiquement.' }); continue
        }
        $m = $mem | Where-Object { $_.Id -eq $w.Id -and $_.Version -eq $w.Nouvelle } | Select-Object -First 1
        if ($m) { $old = $true; try { $old = ([datetime]$m.Date) -lt (Get-Date).AddDays(-30) } catch {}; if ($old) { $m = $null } }
        if ($m) { [void]$skip.Add([pscustomobject]@{ Id = $w.Id; Nom = $w.Nom; Version = $w.Version; Nouvelle = $w.Nouvelle; Url = [string]$m.Url; Msg = [string]$m.Msg }) }
        else { [void]$todo.Add($w) }
    }
    return [pscustomobject]@{ Todo = @($todo); Skip = @($skip) }
}

# Mise à jour d'un logiciel, avec un nouvel essai sans les droits administrateur si c'est utile
function Invoke-WingetUpgrade([string]$exe, [string]$id, [string]$name, [string]$sid, [string]$prof, [scriptblock]$cancel = { $false }, [string]$target = '') {
    if (-not $sid -or -not $prof) { $si = Get-SessionInfo; $sid = $si.Sid; $prof = $si.Prof }
    $a = @('upgrade', '--id', $id, '--exact', '--silent', '--accept-package-agreements', '--accept-source-agreements', '--disable-interactivity')
    $r = Invoke-WingetRaw $exe $a 1800 $cancel
    if ($r.Stopped) { return [pscustomobject]@{ Ok = $false; Reboot = $false; Msg = 'annulée'; Url = ''; AsUser = $false; Cancelled = $true } }
    $x = Get-WingetReason $r.Code $r.Text; $asUser = $false; $na = $r.Code.ToString('X8') -eq '8A15002B'
    if (-not $x.Ok -and -not $x.NoRetry -and (Test-UserScopeApp $name $sid)) {
        try {
            $r2 = Invoke-AsSessionUser $exe $a $sid $prof 1800 $cancel
            if ($r2.Stopped) { return [pscustomobject]@{ Ok = $false; Reboot = $false; Msg = 'annulée'; Url = ''; AsUser = $true; Cancelled = $true } }
            $x2 = Get-WingetReason $r2.Code $r2.Text
            if ($x2.Ok) { $x = $x2; $asUser = $true } else { $x.Msg += ' Un second essai sans les droits administrateur a aussi échoué.' }
        } catch {}
    }
    $url = ''; if (-not $x.Ok) { $url = Get-WingetSite $exe $id $name }
    # Version vraiment installée : winget peut s'arrêter avant (ex. dernière version existant dans la langue du logiciel)
    if ($x.Ok -and $target) {
        try {
            $l = Invoke-WingetRaw $exe @('list', '--id', $id, '--exact', '--accept-source-agreements', '--disable-interactivity') 120
            $m = [regex]::Match($l.Text, '(?m)\s' + [regex]::Escape($id) + '\s+(\S+)')
            if ($m.Success -and $m.Groups[1].Value -ne $target -and $m.Groups[1].Value -notmatch '(?i)unknown' -and $l.Text.Substring($m.Index + $m.Length) -match ('\s' + [regex]::Escape($target) + '\s')) {
                $na = $true
                $x.Msg = "La version installée est la $($m.Groups[1].Value), pas la $target annoncée. Fermez complètement le logiciel et rouvrez-le : beaucoup finissent leur mise à jour à ce moment-là. Sinon, cette version ne convient pas à votre installation (langue ou type) : passez par le site de l'éditeur."
                $url = Get-WingetSite $exe $id $name
            }
        } catch {}
    }
    return [pscustomobject]@{ Ok = $x.Ok; Reboot = $x.Reboot; Msg = $x.Msg; Url = $url; AsUser = $asUser; Cancelled = $false; NotApplicable = [bool]($na -and $url) }
}

# --- Pages officielles du matériel : BIOS, carte mère, carte graphique, périphériques USB ---
$GpuSites = @{ NVIDIA = 'https://www.nvidia.com/fr-fr/drivers/'; AMD = 'https://www.amd.com/fr/support/download/drivers.html'; Intel = 'https://www.intel.fr/content/www/fr/fr/support/detect.html' }
# Page du modèle exact quand le fabricant le permet, sinon sa page d'assistance ou une recherche limitée à son site.
# Seul le modèle est mis dans l'adresse, jamais un numéro de série.
function Get-BoardPages {
    $bb = Get-CimInstance Win32_BaseBoard -ErrorAction SilentlyContinue | Select-Object -First 1
    $cs = Get-CimInstance Win32_ComputerSystem -ErrorAction SilentlyContinue | Select-Object -First 1
    $mk = ([string]$bb.Manufacturer).Trim(); $md = ([string]$bb.Product).Trim(); $pc = ([string]$cs.Model).Trim(); $who = "$mk $($cs.Manufacturer)"
    $find = { param($site, $name) 'https://www.bing.com/search?q=' + [uri]::EscapeDataString("site:$site $name BIOS drivers support") }
    $brand = $mk; $bios = ''; $drv = ''; $exact = $false; $name = $md
    if ($mk -match '(?i)asus' -and $md) {
        $brand = 'ASUS'; $u = 'https://www.asus.com/supportonly/' + [uri]::EscapeDataString($md); $bios = "$u/helpdesk_bios/"; $drv = "$u/helpdesk_download/"; $exact = $true
    } elseif ($mk -match '(?i)micro-star|\bmsi\b') {
        $brand = 'MSI'
        if ($md -match '^(.+?)\s*\(MS-\w+\)$') { $name = $Matches[1].Trim(); $bios = 'https://www.msi.com/Motherboard/' + [uri]::EscapeDataString(($name -replace '[^\w+-]+', '-').Trim('-')) + '/support'; $exact = $true }
        else { $name = $pc; $bios = & $find 'msi.com' $pc }
    } elseif ($mk -match '(?i)gigabyte') { $brand = 'Gigabyte'; $bios = & $find 'gigabyte.com' $md }
    elseif ($mk -match '(?i)asrock') { $brand = 'ASRock'; $bios = & $find 'asrock.com' $md }
    elseif ($who -match '(?i)\bdell\b|alienware') { $brand = 'Dell'; $name = $pc; $bios = 'https://www.dell.com/support/home/fr-fr?app=drivers' }
    elseif ($who -match '(?i)\bhp\b|hewlett') { $brand = 'HP'; $name = $pc; $bios = 'https://support.hp.com/fr-fr/drivers' }
    elseif ($who -match '(?i)lenovo') { $brand = 'Lenovo'; $name = $(if ($cs.SystemFamily) { [string]$cs.SystemFamily } else { $pc }); $bios = 'https://pcsupport.lenovo.com/fr/fr/' }
    elseif ($who -match '(?i)acer|gateway|packard') { $brand = 'Acer'; $name = $pc; $bios = 'https://www.acer.com/fr-fr/support/drivers-and-manuals' }
    else { $name = "$mk $md".Trim(); if (-not $name) { $name = $pc }; $brand = 'fabricant'; $bios = 'https://www.bing.com/search?q=' + [uri]::EscapeDataString("$name BIOS drivers support") }
    if (-not $drv) { $drv = $bios }
    return [pscustomobject]@{ Marque = $brand; Nom = $name; Bios = $bios; Pilotes = $drv; Exact = $exact }
}
# BIOS, carte mère et périphériques USB à montrer dans l'onglet Mises à jour, avec la version installée
function Get-HardwarePages($drivers) {
    $b = Get-BoardPages; $o = New-Object Collections.ArrayList
    $full = $(if ($b.Marque -eq 'fabricant') { $b.Nom } else { "$($b.Marque) $($b.Nom)" })
    $bi = Get-CimInstance Win32_BIOS -ErrorAction SilentlyContinue | Select-Object -First 1
    $dt = ''; try { if ($bi.ReleaseDate) { $dt = ' du ' + ([datetime]$bi.ReleaseDate).ToString('dd/MM/yyyy') } } catch {}
    [void]$o.Add([pscustomobject]@{ Kind = 'bios'; Nom = $full; Detail = "Version installée : $($bi.SMBIOSBIOSVersion)$dt"; Links = @([pscustomobject]@{ Text = 'Mise à jour du BIOS'; Url = $b.Bios }) })
    # Son et réseau de la carte mère : ni les cartes graphiques, ni le matériel branché en USB
    $on = @($drivers | Where-Object { [string]$_.DeviceClass -match '^(?i)(NET|MEDIA|BLUETOOTH)$' -and [string]$_.DeviceID -match '^(?i)(PCI|HDAUDIO|USB)\\' -and [string]$_.DeviceID -notmatch '(?i)VEN_(10DE|1002)|VID_(046D|1532|1038|1B1C)' -and [string]$_.DriverProviderName -notmatch '(?i)^microsoft' } |
        Sort-Object DeviceName -Unique | Select-Object -First 4 | ForEach-Object { "$($_.DeviceName) : $($_.DriverVersion)" + $(try { ' du ' + ([datetime]$_.DriverDate).ToString('dd/MM/yyyy') } catch { '' }) })
    $lk = @([pscustomobject]@{ Text = $(if ($b.Marque -eq 'fabricant') { 'Pilotes du fabricant' } else { "Pilotes $($b.Marque)" }); Url = $b.Pilotes })
    $cpu = [string](Get-CimInstance Win32_Processor -ErrorAction SilentlyContinue | Select-Object -First 1).Manufacturer
    if ($cpu -match 'AMD') { $lk += [pscustomobject]@{ Text = 'Chipset AMD'; Url = $GpuSites.AMD } } elseif ($cpu -match 'Intel') { $lk += [pscustomobject]@{ Text = 'Chipset Intel'; Url = $GpuSites.Intel } }
    [void]$o.Add([pscustomobject]@{ Kind = 'board'; Nom = 'Chipset, son et réseau'; Detail = $(if ($on.Count) { $on -join "`n" } else { 'Pilotes fournis par Windows' }); Links = $lk })
    $gear = @(@('046D', 'Logitech', 'https://www.logitech.com/fr-fr/software.html'), @('1532', 'Razer', 'https://www.razer.com/fr-fr/synapse'), @('1038', 'SteelSeries', 'https://steelseries.com/gg'), @('1B1C', 'Corsair', 'https://www.corsair.com/fr/fr/s/downloads'))
    $ids = @($drivers | ForEach-Object { [string]$_.DeviceID }) -join "`n"
    foreach ($g in $gear) { if ($ids -match "(?i)VID_$($g[0])") { [void]$o.Add([pscustomobject]@{ Kind = 'gear'; Nom = "Matériel $($g[1])"; Detail = 'Souris, clavier, casque, micro ou éclairage'; Links = @([pscustomobject]@{ Text = "Logiciel $($g[1])"; Url = $g[2] }) }) } }
    return @($o)
}
