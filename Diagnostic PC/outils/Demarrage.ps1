# =====================================================================
#  DIAGNOSTIC PC - programmes lancés avec Windows
#  © GabiWare · Tous droits réservés
#
#  Lit la liste, coupe ou remet un programme. Rien n'est supprimé : on
#  change le même réglage que le Gestionnaire des tâches de Windows.
# =====================================================================
$StartRun = 'Software\Microsoft\Windows\CurrentVersion\Run'
$StartRun32 = 'Software\WOW6432Node\Microsoft\Windows\CurrentVersion\Run'
$StartOk = 'Software\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved'
# Utile à Windows, à la sécurité ou au matériel : à laisser
$StartKeep = '(?i)SecurityHealth|Windows ?Defender|MsMpEng|Realtek|RtkAud|RtHDV|Synaptics|SynTP|ETDCtrl|Elan|Precision ?Touch|igfx|IntelGraphics|Waves|MaxxAudio|Nahimic|Dolby|Bitdefender|Kaspersky|Avast|\bAVG\b|ESET|egui|Malwarebytes|Norton|McAfee|Sophos|ctfmon|UpdateTask|GoogleUpdater|EdgeUpdate'
# Se rouvrent très bien à la main
$StartCut = '(?i)Discord|Steam|Spotify|EpicGames|Epic Games|Battle\.net|Riot ?Client|Ubisoft|\bEA ?(app|Desktop|Launcher)|\bOrigin\b|GOG|Rockstar|Teams|Skype|Zoom|Slack|WhatsApp|Telegram|Opera|Brave|Chrome|MicrosoftEdge|Firefox|Adobe|Acrobat|CCXProcess|Creative Cloud|iTunes|QuickTime|Java|jusched|CCleaner|uTorrent|BitTorrent|Blitz|Overwolf|Xbox|Clipchamp|Power ?Automate|To ?Do|Phone ?Link|YourPhone'

function Get-StartExe([string]$c) {
    $c = [Environment]::ExpandEnvironmentVariables($c).Trim(); if (-not $c) { return '' }
    $p = $(if ($c -match '^"([^"]+)"') { $Matches[1] } elseif ($c -match '(?i)^(.+?\.(exe|com|bat|cmd|vbs|js|ps1|scr|lnk))(\s|$)') { $Matches[1] } else { ($c -split '\s')[0] })
    if ($p -notmatch '^([A-Za-z]:|\\\\)') { $g = Get-Command $p -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1; if ($g) { $p = $g.Source } }
    return $p
}
# Premier octet pair : lancé avec Windows. Impair : coupé. Aucune valeur : lancé.
function Test-StartOn([string]$key, [string]$name) {
    $k = Get-Item -LiteralPath $key -ErrorAction SilentlyContinue; if (-not $k) { return $true }
    $v = $k.GetValue($name); if ($v -isnot [byte[]] -or -not $v.Count) { return $true }
    return (($v[0] -band 1) -eq 0)
}
function New-StartItem([string]$kind, [string]$name, [string]$cmd, [string]$exe, [bool]$on, [string]$key, [string]$val, [string]$who) {
    $desc = ''; $ed = ''; $miss = $false
    if ($exe -match '^[A-Za-z]:\\') {
        if (Test-Path -LiteralPath $exe -PathType Leaf) { try { $vi = [Diagnostics.FileVersionInfo]::GetVersionInfo($exe); $desc = ([string]$vi.FileDescription).Trim(); $ed = ([string]$vi.CompanyName).Trim() } catch {} } else { $miss = $true }
    }
    $nice = $name
    if ($name -match '^MicrosoftEdgeAutoLaunch') { $nice = 'Microsoft Edge' } elseif ($name -match '^(GoogleChrome|BraveSoftware)?.*AutoLaunch_' -and $desc) { $nice = $desc }
    elseif ($name -eq 'SecurityHealth') { $nice = 'Sécurité Windows' } elseif ($name -match '^(electron\.app\.|com\.)' ) { $nice = ($name -split '\.')[-1] }
    elseif ($kind -eq 'tache') {
        # Noms de tâches illisibles : on garde le nom du programme
        if ($name -match 'S-1-5-21-[\d-]+') { $sd = $Matches[0]; $nice = ($name -replace '[-_ ]*S-1-5-21-[\d-]+', '').Trim(); if ($sd -ne $script:StartSid) { $desc = 'pour un autre compte' } }
        elseif ($name -match '\{[0-9A-Fa-f-]{36}\}|TaskMachine' -and $desc) { $nice = $desc }
    }
    $all = "$name $desc $ed $exe"
    return [pscustomobject]@{ Kind = $kind; Nom = $nice; Editeur = $ed; Desc = $desc; Commande = $cmd; Exe = $exe; On = $on; Key = $key; Val = $val; Qui = $who; Absent = $miss; Mem = 0
        Avis = $(if ($miss) { 'absent' } elseif ($all -match $StartKeep) { 'garder' } elseif ($all -match $StartCut) { 'couper' } else { '' }) }
}
function Get-StartList([string]$sid, [string[]]$skip = @()) {
    $script:StartSid = $sid; $u = "Registry::HKEY_USERS\$sid"; $m = 'Registry::HKEY_LOCAL_MACHINE'; $l = New-Object Collections.ArrayList
    # 1. Registre
    foreach ($r in @(@("$u\$StartRun", "$u\$StartOk\Run", 'toi'), @("$m\$StartRun", "$m\$StartOk\Run", 'tous'), @("$m\$StartRun32", "$m\$StartOk\Run32", 'tous'))) {
        $k = Get-Item -LiteralPath $r[0] -ErrorAction SilentlyContinue; if (-not $k) { continue }
        foreach ($n in $k.GetValueNames()) { $c = [string]$k.GetValue($n); if (-not $n -or -not $c.Trim()) { continue }; [void]$l.Add((New-StartItem 'run' $n $c (Get-StartExe $c) (Test-StartOn $r[1] $n) $r[1] $n $r[2])) }
    }
    # 2. Dossiers « Démarrage »
    $sf = Get-Item -LiteralPath "$u\Software\Microsoft\Windows\CurrentVersion\Explorer\Shell Folders" -ErrorAction SilentlyContinue
    $wsh = New-Object -ComObject WScript.Shell
    foreach ($r in @(@($(if ($sf) { [string]$sf.GetValue('Startup') }), "$u\$StartOk\StartupFolder", 'toi'), @([Environment]::GetFolderPath('CommonStartup'), "$m\$StartOk\StartupFolder", 'tous'))) {
        if (-not $r[0] -or -not (Test-Path -LiteralPath $r[0])) { continue }
        foreach ($f in Get-ChildItem -LiteralPath $r[0] -File -Force -ErrorAction SilentlyContinue | Where-Object { $_.Name -ne 'desktop.ini' }) {
            $x = $f.FullName; $c = $x; if ($f.Extension -eq '.lnk') { try { $s2 = $wsh.CreateShortcut($x); if ($s2.TargetPath) { $x = $s2.TargetPath; $c = "$x $($s2.Arguments)".Trim() } } catch {} }
            [void]$l.Add((New-StartItem 'dossier' $f.BaseName $c $x (Test-StartOn $r[1] $f.Name) $r[1] $f.Name $r[2]))
        }
    }
    # 3. Applications du Microsoft Store (État 2 ou 4 : lancée)
    $root = "Registry::HKEY_USERS\${sid}_Classes\Local Settings\Software\Microsoft\Windows\CurrentVersion\AppModel\SystemAppData"
    $pk = @{}; try { foreach ($p in $(if ($sid -eq [Security.Principal.WindowsIdentity]::GetCurrent().User.Value) { Get-AppxPackage } else { Get-AppxPackage -User $sid })) { $pk[$p.PackageFamilyName] = $p } } catch {}
    foreach ($a in Get-ChildItem -LiteralPath $root -ErrorAction SilentlyContinue) {
        $p = $pk[$a.PSChildName]; if (-not $p) { continue }
        $many = @(Get-ChildItem -LiteralPath $a.PSPath -ErrorAction SilentlyContinue | Where-Object { $null -ne $_.GetValue('State') }).Count -gt 1
        foreach ($t in Get-ChildItem -LiteralPath $a.PSPath -ErrorAction SilentlyContinue) {
            $st = $t.GetValue('State'); if ($null -eq $st -or $null -eq $t.GetValue('LastDisabledTime') -and $st -notin 0, 1, 2, 4) { continue }
            $nm = $p.Name -replace '^.*?\.(?=[A-Za-z])', '' -creplace '(?<=[a-z])(?=[A-Z])', ' '; try { $dn = [string](Get-AppxPackageManifest $p).Package.Properties.DisplayName; if ($dn -and $dn -notmatch '^ms-resource') { $nm = $dn } } catch {}
            if ($many -and $t.PSChildName -notmatch '^[0-9a-f]{8}-') { $nm += " ($($t.PSChildName))" }
            $o = New-StartItem 'store' $nm $a.PSChildName '' ($st -in 2, 4) $t.PSPath 'State' 'toi'; $o.Exe = [string]$p.InstallLocation; $o.Editeur = $(if ($p.Publisher -match 'Microsoft') { 'Microsoft' } else { '' }); [void]$l.Add($o)
        }
    }
    # 4. Tâches planifiées qui se lancent à l'ouverture de session (sauf celles de Windows et le rappel du logiciel)
    foreach ($t in Get-ScheduledTask -ErrorAction SilentlyContinue | Where-Object { $_.TaskPath -notlike '\Microsoft\*' -and $skip -notcontains $_.TaskName }) {
        if (-not @($t.Triggers | Where-Object { $_.CimClass.CimClassName -in 'MSFT_TaskLogonTrigger', 'MSFT_TaskBootTrigger' }).Count) { continue }
        $a = @($t.Actions | Where-Object { $_.Execute })[0]; if (-not $a) { continue }
        [void]$l.Add((New-StartItem 'tache' $t.TaskName "$($a.Execute) $($a.Arguments)".Trim() (Get-StartExe $(if ($a.Execute -match '^"') { $a.Execute } else { '"' + $a.Execute + '"' })) ([string]$t.State -ne 'Disabled') $t.TaskPath $t.TaskName 'tous'))
    }
    # Mémoire utilisée en ce moment par le programme (tous les programmes de son dossier)
    $win = $env:WINDIR.TrimEnd('\') + '\'; $pr = @(Get-Process | ForEach-Object { try { if ($_.Path) { [pscustomobject]@{ P = $_.Path; M = [double]$_.PrivateMemorySize64 } } } catch {} })
    foreach ($i in $l) {
        if (-not $i.Exe -or $i.Absent -or $i.Exe.StartsWith($win, 'OrdinalIgnoreCase')) { continue }
        $dir = $(if ($i.Kind -eq 'store') { $i.Exe } else { Split-Path $i.Exe }); if (-not $dir -or $dir.TrimEnd('\').Length -lt 4) { continue }
        $i.Mem = [double](($pr | Where-Object { $_.P.StartsWith($dir.TrimEnd('\') + '\', 'OrdinalIgnoreCase') } | Measure-Object M -Sum).Sum)
    }
    return @($l | Sort-Object @{ Expression = 'On'; Descending = $true }, @{ Expression = 'Mem'; Descending = $true }, Nom)
}
# Change le réglage, puis le relit : renvoie l'état réel
function Set-StartItem($i, [bool]$on) {
    if ($i.Kind -eq 'tache') {
        if ($on) { [void](Enable-ScheduledTask -TaskPath $i.Key -TaskName $i.Val -ErrorAction Stop) } else { [void](Disable-ScheduledTask -TaskPath $i.Key -TaskName $i.Val -ErrorAction Stop) }
        return ([string](Get-ScheduledTask -TaskPath $i.Key -TaskName $i.Val -ErrorAction Stop).State -ne 'Disabled')
    }
    if ($i.Kind -eq 'store') {
        Set-ItemProperty -LiteralPath $i.Key -Name 'State' -Value $(if ($on) { 2 } else { 1 }) -Type DWord -ErrorAction Stop
        return ((Get-Item -LiteralPath $i.Key -ErrorAction Stop).GetValue('State') -in 2, 4)
    }
    $b = New-Object byte[] 12; $b[0] = $(if ($on) { 2 } else { 3 }); if (-not $on) { [BitConverter]::GetBytes([DateTime]::UtcNow.ToFileTimeUtc()).CopyTo($b, 4) }
    if (-not (Test-Path -LiteralPath $i.Key)) { [void](New-Item -Path $i.Key -Force -ErrorAction Stop) }
    [void](New-ItemProperty -LiteralPath $i.Key -Name $i.Val -Value $b -PropertyType Binary -Force -ErrorAction Stop)
    return (Test-StartOn $i.Key $i.Val)
}
