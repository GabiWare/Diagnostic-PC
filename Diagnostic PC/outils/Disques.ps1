# =====================================================================
#  DIAGNOSTIC PC - onglet « Disques » : optimisation, vérification, réparation
#  © GabiWare · Tous droits réservés
#
#  Tout passe par les outils de Windows (defrag, chkdsk, DISM, sfc).
#  L'analyse et la vérification ne font QUE lire. La réparation n'est
#  lancée qu'après l'accord de l'utilisateur.
# =====================================================================
$DiskNtfs = @('NTFS', 'ReFS')

# Disques avec une lettre : type (SSD ou disque dur), santé, place, dernière optimisation
function Get-DiskList {
    $out = New-Object Collections.ArrayList
    $phys = @{}; foreach ($p in @(Get-PhysicalDisk -ErrorAction SilentlyContinue)) { $phys[[string]$p.DeviceId] = $p }
    $dirty = @{}; foreach ($v in @(Get-CimInstance Win32_Volume -ErrorAction SilentlyContinue)) { if ($v.DriveLetter) { $dirty[[string]$v.DriveLetter] = [bool]$v.DirtyBitSet } }
    foreach ($v in @(Get-Volume -ErrorAction Stop | Where-Object { $_.DriveLetter -and $_.Size -and [string]$_.DriveType -in 'Fixed', 'Removable' } | Sort-Object DriveLetter)) {
        $lt = [string]$v.DriveLetter + ':'; $p = $null; $bus = ''
        try { $n = (Get-Partition -DriveLetter $v.DriveLetter -ErrorAction Stop).DiskNumber; $p = $phys[[string]$n]; $bus = [string](Get-Disk -Number $n -ErrorAction Stop).BusType } catch {}
        $type = $(if ([string]$v.DriveType -eq 'Removable') { 'usb' } elseif ($bus -eq 'NVMe' -or ($p -and [string]$p.MediaType -eq 'SSD')) { 'ssd' } elseif ($p -and [string]$p.MediaType -eq 'HDD') { 'hdd' } else { 'autre' })
        $wear = $null; try { if ($p) { $c = $p | Get-StorageReliabilityCounter -ErrorAction Stop; if ($type -eq 'ssd' -and $null -ne $c.Wear) { $wear = [int]$c.Wear } } } catch {}
        [void]$out.Add([pscustomobject]@{
            Lettre = $lt; Label = [string]$v.FileSystemLabel; FS = [string]$v.FileSystem; Taille = [double]$v.Size; Libre = [double]$v.SizeRemaining
            Type = $type; Bus = $bus; Nom = $(if ($p) { ([string]$p.FriendlyName).Trim() } else { '' }); Sante = $(if ($p) { [string]$p.HealthStatus } else { [string]$v.HealthStatus }); Usure = $wear
            Systeme = ($lt -eq $env:SystemDrive); Abime = [bool]$dirty[$lt]; Prevu = (Test-DiskPlanned $lt); Optimise = (Get-DiskLastOpt ([string]$v.UniqueId) $lt)
        })
    }
    return , $out.ToArray()
}
# Date de la dernière optimisation (défragmentation ou TRIM), notée par Windows. Une simple analyse ne compte pas
function Get-DiskLastOpt([string]$uid, [string]$lt) {
    $best = $null
    try {
        if ($uid -match '(\{[0-9A-Fa-f-]{36}\})') {
            $t = (Get-ItemProperty -LiteralPath ('HKLM:\SOFTWARE\Microsoft\Dfrg\Statistics\Volume' + $Matches[1]) -ErrorAction Stop).LastRunFullDefragTime
            if ($t -is [byte[]] -and $t.Count -ge 16) { $w = 0..6 | ForEach-Object { [BitConverter]::ToUInt16($t, 2 * $_) }; if ($w[0] -gt 2015) { $best = New-Object datetime $w[0], $w[1], $w[3], $w[4], $w[5], $w[6] } }
        }
    } catch {}
    try {
        $e = @(Get-WinEvent -FilterHashtable @{ LogName = 'Application'; ProviderName = 'Microsoft-Windows-Defrag'; Id = 258 } -MaxEvents 200 -ErrorAction Stop | Where-Object { [string]$_.Properties[0].Value -match '(?i)optimi|trim|d[ée]fragment' -and [string]$_.Properties[1].Value -match [regex]::Escape("($lt)") })[0]
        if ($e -and ($null -eq $best -or $e.TimeCreated -gt $best)) { $best = $e.TimeCreated }
    } catch {}
    return $best
}
# Lance un outil de Windows et suit son pourcentage. $S.Cancel l'arrête (seulement si $stop)
function Invoke-DiskExe([string]$exe, [string]$arg, $S, [string]$label, [Text.Encoding]$enc, [bool]$stop, [string]$stdin = '') {
    $i = New-Object Diagnostics.ProcessStartInfo (Join-Path $env:windir "System32\$exe"), $arg
    $i.UseShellExecute = $false; $i.CreateNoWindow = $true; $i.RedirectStandardOutput = $true; $i.RedirectStandardInput = $true; $i.StandardOutputEncoding = $enc
    $p = [Diagnostics.Process]::Start($i)
    try { $p.PriorityClass = 'BelowNormal' } catch {}
    try { if ($stdin) { $p.StandardInput.Write($stdin) }; $p.StandardInput.Close() } catch {}
    $sb = New-Object Text.StringBuilder; $buf = New-Object char[] 4096; $t = $p.StandardOutput.ReadAsync($buf, 0, 4096); $killed = $false
    if ($S) { $S.Status = $label; $S.Pct = 0 }
    while ($true) {
        if ($t.Wait(300)) {
            if ($t.Result -eq 0) { break }
            [void]$sb.Append($buf, 0, $t.Result); $t = $p.StandardOutput.ReadAsync($buf, 0, 4096)
            if ($S) { $tail = $sb.ToString([math]::Max(0, $sb.Length - 300), [math]::Min(300, $sb.Length)) -replace "`0", ''; $m = [regex]::Matches($tail, '(\d{1,3})(?:[.,]\d+)?\s?%'); if ($m.Count) { $S.Pct = [math]::Min(100, [int]$m[$m.Count - 1].Groups[1].Value) } }
        }
        if ($stop -and $S -and $S.Cancel -and -not $killed) { $killed = $true; try { $p.Kill() } catch {} }
    }
    $p.WaitForExit(); $code = $p.ExitCode; $p.Dispose()
    return [pscustomobject]@{ Code = $code; Text = ($sb.ToString() -replace "`0", ''); Arrete = $killed }
}
function New-DiskRes([string]$etat, [string]$texte) { return [pscustomobject]@{ Etat = $etat; Texte = $texte } }

# --- Fragmentation (lecture seule) ---
function Invoke-DiskAnalyze([string]$lt, $S) {
    $r = Invoke-DiskExe 'defrag.exe' "$lt /A /U" $S "Analyse de la fragmentation de $lt" ([Text.Encoding]::Default) $true
    if ($r.Arrete) { return New-DiskRes 'arret' 'Analyse arrêtée.' }
    if ($r.Code -ne 0) { return New-DiskRes 'erreur' "Windows n'a pas pu analyser ce disque (code $($r.Code))." }
    $m = [regex]::Match($r.Text, '=\s*(\d{1,3})\s?%'); if (-not $m.Success) { return New-DiskRes 'info' 'Analyse terminée, mais Windows n''a pas donné de pourcentage.' }
    $n = [int]$m.Groups[1].Value
    if ($n -ge 10) { return New-DiskRes 'attention' "Fragmenté à $n % : une défragmentation est conseillée." }
    return New-DiskRes 'ok' "Fragmenté à $n % : pas besoin de défragmenter."
}
# --- Optimisation : Windows choisit la bonne méthode (défragmentation d'un disque dur, TRIM d'un SSD) ---
function Invoke-DiskOptimize([string]$lt, [string]$type, $S) {
    $lib = $(if ($type -eq 'ssd') { "Optimisation du SSD $lt" } else { "Défragmentation de $lt" })
    $r = Invoke-DiskExe 'defrag.exe' "$lt /O /U" $S $lib ([Text.Encoding]::Default) $true
    if ($r.Arrete) { return New-DiskRes 'arret' 'Optimisation arrêtée. Rien n''est perdu : elle reprendra où elle en était la prochaine fois.' }
    if ($r.Code -eq 0) { return New-DiskRes 'ok' $(if ($type -eq 'ssd') { 'SSD optimisé.' } else { 'Disque défragmenté et optimisé.' }) }
    return New-DiskRes 'erreur' "Windows n'a pas pu optimiser ce disque (code $($r.Code)). Un disque presque plein, endommagé ou occupé peut en être la cause."
}

# --- Vérification (lecture seule) ---
function Invoke-DiskCheck([string]$lt, [string]$fs, $S) {
    $S.Status = "Vérification de $lt"
    if ($DiskNtfs -contains $fs) {
        # Vérification en ligne : le disque reste utilisable
        $j = Repair-Volume -DriveLetter $lt.Substring(0, 1) -Scan -AsJob -ErrorAction Stop
        while ($j.State -in 'Running', 'NotStarted') { if ($S.Cancel) { Stop-Job $j; Remove-Job $j -Force -ErrorAction SilentlyContinue; return New-DiskRes 'arret' 'Vérification arrêtée.' }; Start-Sleep -Milliseconds 300 }
        $er = $null; $x = [string](Receive-Job $j -ErrorAction SilentlyContinue -ErrorVariable er | Select-Object -Last 1); Remove-Job $j -Force -ErrorAction SilentlyContinue
        if ($x -eq 'NoErrorsFound') { return New-DiskRes 'ok' 'Aucune erreur sur ce disque.' }
        if ($x) { return New-DiskRes 'attention' 'Des erreurs ont été trouvées. Copiez vos fichiers importants, puis cliquez sur « Réparer ».' }
        return New-DiskRes 'erreur' ('Vérification impossible. ' + $(if ($er) { [string]$er[0].Exception.Message }))
    }
    $r = Invoke-DiskExe 'chkdsk.exe' $lt $S "Vérification de $lt" ([Text.Encoding]::Default) $true "N`r`nN`r`n"
    if ($r.Arrete) { return New-DiskRes 'arret' 'Vérification arrêtée.' }
    if ($r.Code -eq 0) { return New-DiskRes 'ok' 'Aucune erreur sur ce disque.' }
    if ($r.Code -in 1, 2, 3) { return New-DiskRes 'attention' 'Des erreurs ont été trouvées, ou le disque était occupé. Fermez les fichiers ouverts et réessayez, ou cliquez sur « Réparer ».' }
    return New-DiskRes 'erreur' "Vérification impossible (code $($r.Code))."
}

# --- Réparation ---
$DiskBootKey = 'HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager'
function Test-DiskPlanned([string]$lt) {
    try { return [bool](@((Get-ItemProperty -LiteralPath $DiskBootKey -Name BootExecute -ErrorAction Stop).BootExecute) | Where-Object { $_ -match 'autochk' -and $_ -match ('\\\?\?\\' + $lt.Substring(0, 1) + ':') }) } catch { return $false }
}
# Disque occupé (celui de Windows l'est toujours) : chkdsk propose de le faire au prochain démarrage.
# Un premier passage répond « non » à tout : il compte les questions et donne la lettre du « oui » (O, Y, S, J… selon la langue)
function Set-DiskPlanned([string]$lt) {
    $no = "N`r`n" * 4
    $r = Invoke-DiskExe 'chkdsk.exe' "$lt /f" $null '' ([Text.Encoding]::Default) $false $no
    if ($r.Code -in 0, 1, 2) { return 'fait' }
    $q = [regex]::Matches($r.Text, '\((\p{L})/(\p{L})\)'); if (-not $q.Count) { return 'refus' }
    $ans = ("N`r`n" * ($q.Count - 1)) + $q[$q.Count - 1].Groups[1].Value + "`r`n"
    [void](Invoke-DiskExe 'chkdsk.exe' "$lt /f" $null '' ([Text.Encoding]::Default) $false $ans)
    if (Test-DiskPlanned $lt) { return 'prevu' }
    return 'refus'
}
function Remove-DiskPlanned([string]$lt) {
    $b = @((Get-ItemProperty -LiteralPath $DiskBootKey -Name BootExecute -ErrorAction Stop).BootExecute)
    $n = @($b | Where-Object { -not ($_ -match 'autochk' -and $_ -match ('\\\?\?\\' + $lt.Substring(0, 1) + ':')) }); if (-not $n.Count) { $n = @('autocheck autochk *') }
    Set-ItemProperty -LiteralPath $DiskBootKey -Name BootExecute -Value ([string[]]$n) -ErrorAction Stop
}
function Invoke-DiskRepair([string]$lt, [bool]$system, $S) {
    $S.Status = "Réparation de $lt"
    if (-not $system) {
        $er = $null; $x = [string](Repair-Volume -DriveLetter $lt.Substring(0, 1) -OfflineScanAndFix -ErrorAction SilentlyContinue -ErrorVariable er | Select-Object -Last 1)
        if ($x -eq 'NoErrorsFound') { return New-DiskRes 'ok' 'Aucune erreur à réparer sur ce disque.' }
        if ($x -match 'Fixed') { return New-DiskRes 'ok' 'Les erreurs du disque ont été réparées.' }
    }
    switch (Set-DiskPlanned $lt) {
        'fait'  { return New-DiskRes 'ok' 'Disque vérifié et réparé.' }
        'prevu' { return New-DiskRes 'info' 'Réparation prévue au prochain redémarrage du PC, avant l''ouverture de Windows. Ne coupez pas le PC pendant ce temps.' }
    }
    return New-DiskRes 'erreur' 'Windows n''a pas pu réparer ce disque, ni prévoir la réparation. S''il fait du bruit ou disparaît par moments, copiez vos fichiers importants sans attendre.'
}

# --- Fichiers de Windows : DISM remet l'image en état, puis sfc remplace les fichiers abîmés ---
function Get-SfcState([string]$t) {
    if ($t -match '(?i)could not perform|n.a pas pu effectuer|impossible d.effectuer|pending|en attente') { return 'impossible' }
    if ($t -match '(?i)did not find any integrity|aucune violation') { return 'ok' }
    if ($t -match '(?i)successfully repaired|correctement r.par') { return 'réparé' }
    if ($t -match '(?i)unable to fix|n.a pas pu (en )?r.parer|n.a pas pu corriger') { return 'échec' }
    return 'inconnu'
}
function Invoke-WinRepair($S) {
    $oem = [Text.Encoding]::GetEncoding([Globalization.CultureInfo]::CurrentCulture.TextInfo.OEMCodePage)
    $d = Invoke-DiskExe 'dism.exe' '/Online /Cleanup-Image /RestoreHealth /NoRestart' $S 'Étape 1 sur 2 : remise en état de l''image de Windows' $oem $false
    $f = Invoke-DiskExe 'sfc.exe' '/scannow' $S 'Étape 2 sur 2 : vérification des fichiers de Windows' ([Text.Encoding]::Unicode) $false
    $st = Get-SfcState $f.Text; $boot = $(if ($d.Code -eq 3010) { ' Redémarrez le PC pour terminer.' } else { '' })
    $img = $(if ($d.Code -in 0, 3010) { '' } else { ' L''image de Windows n''a pas pu être contrôlée (vérifiez Internet, puis réessayez).' })
    switch ($st) {
        'ok'         { return New-DiskRes $(if ($img) { 'attention' } else { 'ok' }) "Aucun fichier de Windows endommagé.$img$boot" }
        'réparé'     { return New-DiskRes 'ok' "Des fichiers de Windows étaient endommagés : ils sont réparés. Redémarrez le PC.$img" }
        'échec'      { return New-DiskRes 'attention' "Certains fichiers de Windows n'ont pas pu être réparés.$img Redémarrez le PC, puis relance la réparation." }
        'impossible' { return New-DiskRes 'attention' 'Windows ne peut pas faire cette vérification maintenant. Redémarrez le PC, puis réessayez.' }
    }
    return New-DiskRes 'attention' "La réparation est terminée, mais Windows n'a pas donné de résultat clair.$img$boot"
}

# --- Optimisation automatique de Windows (une fois par semaine) ---
function Get-DiskAuto { try { return ([string](Get-ScheduledTask -TaskPath '\Microsoft\Windows\Defrag\' -TaskName 'ScheduledDefrag' -ErrorAction Stop).State -ne 'Disabled') } catch { return $null } }
function Set-DiskAuto([bool]$on) {
    $a = @{ TaskPath = '\Microsoft\Windows\Defrag\'; TaskName = 'ScheduledDefrag'; ErrorAction = 'Stop' }
    if ($on) { [void](Enable-ScheduledTask @a) } else { [void](Disable-ScheduledTask @a) }
}
