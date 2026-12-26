# =====================================================================
#  DIAGNOSTIC PC - onglet « Clé USB » : analyse complète et formatage
#  © GabiWare · Tous droits réservés
#
#  L'analyse ne fait QUE lire. Le formatage n'accepte qu'un disque branché
#  en USB, jamais celui de Windows ni celui qui contient ce logiciel :
#  tout est revérifié juste avant d'effacer.
# =====================================================================
$UsbBus = @('USB')
$UsbExe = '\.(exe|scr|com|pif|msi|cpl)$'
$UsbScript = '\.(bat|cmd|vbs|vbe|js|jse|wsf|wsh|hta|ps1|psm1|reg)$'
$UsbDoc = '\.(jpe?g|png|gif|bmp|webp|heic|mp4|mkv|avi|mov|mp3|wav|flac|pdf|docx?|xlsx?|pptx?|odt|ods|txt|rtf|csv|zip|rar|7z|iso)$'

# Clés et disques branchés en USB. $protect : lettres à ne jamais toucher (celle de Windows, celle de ce logiciel)
function Get-UsbKeys([string[]]$protect) {
    $out = New-Object Collections.ArrayList
    foreach ($d in @(Get-Disk -ErrorAction Stop | Where-Object { $UsbBus -contains [string]$_.BusType } | Sort-Object Number)) {
        if (-not $d.Size) { continue }   # lecteur de cartes vide
        $parts = New-Object Collections.ArrayList; $used = [double]0
        foreach ($p in @(Get-Partition -DiskNumber $d.Number -ErrorAction SilentlyContinue)) {
            $used += [double]$p.Size
            $v = $null; try { $v = $p | Get-Volume -ErrorAction Stop } catch {}
            $lt = ''; if ([int][char]$p.DriveLetter -gt 64) { $lt = [string]$p.DriveLetter + ':' }
            $gp = @($p.AccessPaths | Where-Object { $_ -like '\\?\Volume*' })[0]
            [void]$parts.Add([pscustomobject]@{ Num = [int]$p.PartitionNumber; Lettre = $lt; Chemin = $(if ($lt) { $lt + '\' } else { [string]$gp }); Label = $(if ($v) { [string]$v.FileSystemLabel } else { '' })
                FS = $(if ($v) { [string]$v.FileSystem } else { '' }); Taille = [double]$p.Size; Libre = $(if ($v) { [double]$v.SizeRemaining } else { 0 })
                Reserve = ([string]$p.GptType -eq '{e3c9e316-0b5c-4db8-817d-f92df00215ae}'); Fixe = [bool]($v -and [string]$v.DriveType -eq 'Fixed') })
        }
        $why = ''
        if ($d.IsSystem -or $d.IsBoot) { $why = 'Windows démarre dessus.' }
        elseif (@($parts | Where-Object { $_.Lettre -and $protect -contains $_.Lettre }).Count) { $why = 'Elle contient ce logiciel : lancez-le depuis le PC pour pouvoir la formater.' }
        elseif ($d.IsReadOnly) { $why = 'Elle est protégée en écriture (petit bouton sur la clé, ou clé en fin de vie).' }
        [void]$out.Add([pscustomobject]@{ Num = [int]$d.Number; Uid = "$($d.UniqueId)|$($d.SerialNumber)|$($d.Size)"; Nom = ([string]$d.FriendlyName).Trim(); Taille = [double]$d.Size; Style = [string]$d.PartitionStyle
            Externe = [bool](@($parts | Where-Object Fixe).Count); Bloque = $why; Parts = @($parts); NonAlloue = [math]::Max(0.0, [double]$d.Size - $used); Pnp = [string]$d.Path })
    }
    return , @($out)
}
function Format-UsbSize([double]$b) {
    $fr = [Globalization.CultureInfo]'fr-FR'
    if ($b -ge 1TB) { return ($b / 1TB).ToString('0.##', $fr) + ' To' }; if ($b -ge 1GB) { return ($b / 1GB).ToString('0.#', $fr) + ' Go' }
    if ($b -ge 1MB) { return ($b / 1MB).ToString('0', $fr) + ' Mo' }; return [math]::Ceiling($b / 1KB).ToString('0', $fr) + ' Ko'
}
# Formats possibles selon la taille (FAT32 : Windows s'arrête à 32 Go)
function Get-UsbFormats([double]$size) {
    $l = @([pscustomobject]@{ Id = 'exFAT'; Nom = 'exFAT'; Aide = 'Conseillé. Lu par Windows, Mac et la plupart des appareils récents, sans limite de taille de fichier.' })
    if ($size -le 32GB) { $l += [pscustomobject]@{ Id = 'FAT32'; Nom = 'FAT32'; Aide = 'Le plus compatible (télé, autoradio, console, vieux appareils), mais aucun fichier de plus de 4 Go.' } }
    $l += [pscustomobject]@{ Id = 'NTFS'; Nom = 'NTFS'; Aide = 'Pour Windows surtout : un Mac peut lire la clé mais pas écrire dessus, et beaucoup de télés ne la lisent pas.' }
    if ($size -le 2GB) { $l += [pscustomobject]@{ Id = 'FAT'; Nom = 'FAT (ancien)'; Aide = 'Seulement pour de très vieux appareils.' } }
    return , @($l)
}

# ---------------------------------------------------------------------
#  Analyse (lecture seule)
# ---------------------------------------------------------------------
# Chemin « strict » : sans lui, Windows confond un dossier au nom invisible (ou fini par une espace) avec son dossier parent
function Get-UsbStrict([string]$p) { if ($p -match '^[A-Za-z]:\\') { return '\\?\' + $p }; return $p }
function Read-UsbBytes([string]$path, [int]$n) {
    $fs = New-Object IO.FileStream($path, 'Open', 'Read', 'ReadWrite, Delete')
    try { $b = New-Object byte[] $n; $r = $fs.Read($b, 0, $n); if ($r -lt $n) { [Array]::Resize([ref]$b, $r) }; return , $b } finally { $fs.Dispose() }
}
# Résultat de l'antivirus de Windows (texte de MpCmdRun) : état et menaces
function Read-UsbDefender([int]$code, [string]$text) {
    $r = [pscustomobject]@{ Etat = 'erreur'; Menaces = @() }
    $m = New-Object Collections.ArrayList; $name = ''
    foreach ($l in ($text -split "`r?`n")) {
        if ($l -match '^\s*Threat\s+:\s*(.+?)\s*$') { $name = $Matches[1]; continue }
        if ($name -and $l -match '^\s*(file|containerfile|folder)\s*:\s*(.+?)\s*$') { [void]$m.Add([pscustomobject]@{ Nom = $name; Path = ($Matches[2] -replace '->.*$', '') }) }
    }
    $r.Menaces = @($m | Sort-Object Nom, Path -Unique)
    if ($m.Count -or $text -match 'found\s+[1-9]\d*\s+threat') { $r.Etat = 'menaces' }
    elseif ($code -eq 0) { $r.Etat = 'sain' }
    return $r
}
function Invoke-UsbScan($key, $S) {
    $found = [ordered]@{}; $rank = @{ Critique = 0; Attention = 1; Info = 2 }
    $res = [pscustomobject]@{ Items = @(); Fichiers = 0; Dossiers = 0; Caches = 0; Octets = [double]0; Illisibles = 0; Defender = 'non fait'; Arrete = $false; Duree = 0; Programmes = 0; NonSignes = 0 }
    $sw = [Diagnostics.Stopwatch]::StartNew(); $tick = -1000
    # Avancement lu par la fenêtre : étape en cours (1 à 4), fichiers, programmes, anomalies
    foreach ($n in 'Nb', 'NbCaches', 'SigN', 'SigT', 'Alertes') { $S[$n] = 0 }
    $add = { param($lvl, $path, $nom, $why, $kind)
        $k = ([string]$path + '|' + $(if ($path) { '' } else { $nom })).ToLowerInvariant(); $o = $found[$k]
        if ($o) { if ($rank[$lvl] -lt $rank[$o.Niveau]) { $o.Niveau = $lvl }; if ($o.Pourquoi -notlike "*$why*") { $o.Pourquoi += "`n$why" } }
        else { $found[$k] = [pscustomobject]@{ Niveau = $lvl; Nom = $nom; Path = [string]$path; Pourquoi = $why; Kind = $kind; Etat = ''; Msg = '' }; if ($lvl -ne 'Info') { $S.Alertes = 1 + [int]$S.Alertes } } }

    # 1. L'appareil lui-même : une vraie clé ne se déclare pas aussi comme un clavier
    $S.Etape = 1; $S.Status = 'Vérification de l''appareil…'; $S.Pct = 1
    try {
        $dd = Get-CimInstance Win32_DiskDrive -Filter "Index=$($key.Num)" -ErrorAction Stop
        $cid = (Get-PnpDeviceProperty -InstanceId $dd.PNPDeviceID -KeyName 'DEVPKEY_Device_ContainerId' -ErrorAction Stop).Data
        if ($cid -and [string]$cid -notmatch '^\{?0{8}-0{4}-0{4}-(0{4}|ffff)-(0{12}|f{12})\}?$') {
            foreach ($x in @(Get-PnpDevice -PresentOnly -ErrorAction Stop | Where-Object { $_.Class -in 'Keyboard', 'Mouse', 'HIDClass', 'Net' -and $_.InstanceId -match '^(USB|HID)\\' })) {
                $c2 = (Get-PnpDeviceProperty -InstanceId $x.InstanceId -KeyName 'DEVPKEY_Device_ContainerId' -ErrorAction SilentlyContinue).Data
                if ([string]$c2 -eq [string]$cid) { & $add 'Critique' '' "Appareil : $($x.FriendlyName)" $(if ($x.Class -eq 'Net') { 'Cette clé se déclare aussi comme une carte réseau : elle pourrait détourner votre connexion. Débranchez-la si ce n''est pas normal.' } else { 'Cette clé se déclare aussi comme un clavier ou une souris : elle pourrait saisir des commandes à votre insu. Débranchez-la.' }) 'dev' }
            }
        }
    } catch {}
    if ($key.NonAlloue -gt 1GB) { & $add 'Info' '' "Espace non utilisé : $(Format-UsbSize $key.NonAlloue)" 'Une partie de la clé n''appartient à aucune partition. « Formater toute la clé » récupère cette place.' 'dev' }

    # 2. Tous les fichiers, visibles ou cachés, de toutes les partitions
    $S.Etape = 2; $S.Status = 'Lecture des fichiers…'; $S.Pct = 2
    $sh = $null; try { $sh = New-Object -ComObject WScript.Shell } catch {}
    $H = [IO.FileAttributes]::Hidden; $Sy = [IO.FileAttributes]::System; $Rp = [IO.FileAttributes]::ReparsePoint
    $tot = [math]::Max(1.0, ($key.Parts | ForEach-Object { $_.Taille - $_.Libre } | Measure-Object -Sum).Sum)
    $roots = @(); $sign = New-Object Collections.ArrayList
    foreach ($pt in $key.Parts) {
        if ($pt.Reserve) { continue }
        if (-not $pt.Lettre) { & $add 'Attention' '' "Partition cachée n°$($pt.Num) ($(Format-UsbSize $pt.Taille))" "Elle n'apparaît pas dans l'Explorateur.$(if ($pt.FS) { " Son contenu ($($pt.FS)) a été analysé aussi." }) Normal pour une clé de démarrage (Windows, Linux, Ventoy), suspect sinon." 'dev' }
        if (-not $pt.FS -or -not $pt.Chemin) { & $add 'Attention' '' "Partition n°$($pt.Num) illisible ($(Format-UsbSize $pt.Taille))" 'Windows ne sait pas lire son format : son contenu n''a pas pu être analysé.' 'dev'; $res.Illisibles++; continue }
        $root = $pt.Chemin; $roots += $pt; $ntfs = $pt.FS -match 'NTFS|ReFS'
        # Ce logiciel, s'il est sur la clé et intact : ses fichiers sont reconnus grâce à son sceau
        $own = @{}
        $sf = Join-Path $root 'Diagnostic PC\outils\sceau.json'
        if ([IO.File]::Exists($sf)) {
            try {
                $sj = Get-Content -LiteralPath $sf -Raw -Encoding UTF8 -ErrorAction Stop | ConvertFrom-Json; $bad = 0
                foreach ($q in $sj.Fichiers.PSObject.Properties) {
                    $fp = $(if ($q.Name -like '`[racine`]\*') { $root + $q.Name.Substring(9) } else { $root + 'Diagnostic PC\' + $q.Name })
                    if ([IO.File]::Exists($fp) -and (Get-FileHash -LiteralPath $fp -Algorithm SHA256 -ErrorAction SilentlyContinue).Hash -eq [string]$q.Value) { $own[$fp.ToLowerInvariant()] = 1 } else { $bad++ }
                }
                if ($bad) { & $add 'Critique' ($root + 'Diagnostic PC') 'Diagnostic PC' "$bad fichier(s) de ce logiciel ont changé depuis son scellement : n'utilisez pas cette copie." 'dir' }
                else { & $add 'Info' ($root + 'Diagnostic PC') 'Diagnostic PC' "Une copie de ce logiciel, intacte (empreinte $($sj.Empreinte))." 'dir'; $own[($root + 'Diagnostic PC').ToLowerInvariant()] = 1 }
            } catch {}
        }
        $xroot = Get-UsbStrict $root
        try { [void](New-Object IO.DirectoryInfo $xroot).GetFileSystemInfos() } catch { $xroot = $root }   # très ancien Windows : chemins classiques
        $seen = New-Object 'Collections.Generic.HashSet[string]' ([StringComparer]::OrdinalIgnoreCase)     # jamais deux fois le même dossier
        $stack = New-Object Collections.Stack; $stack.Push((New-Object IO.DirectoryInfo $xroot))
        while ($stack.Count) {
            if ($S.Cancel) { $res.Arrete = $true; break }
            $dir = $stack.Pop(); if (-not $seen.Add($dir.FullName)) { continue }; $isRoot = $seen.Count -eq 1; $dp = $dir.FullName -replace '^\\\\\?\\(?=[A-Za-z]:)', ''
            $entries = $null
            try { $entries = $dir.GetFileSystemInfos() } catch { if ($dp -notmatch '(?i)\\System Volume Information(\\|$)') { $res.Illisibles++; & $add 'Attention' $dp $dir.Name 'Dossier illisible : son contenu n''a pas pu être vérifié.' 'dir' }; continue }
            foreach ($f in $entries) {
                if ($S.Cancel) { $res.Arrete = $true; break }
                $n = $f.Name; $px = $f.FullName; $p = $px -replace '^\\\\\?\\(?=[A-Za-z]:)', ''; $at = $f.Attributes; $hid = [bool]($at -band $H)
                if ($hid) { $res.Caches++ }
                if ($f -is [IO.DirectoryInfo]) {
                    $res.Dossiers++
                    if ($at -band $Rp) { & $add 'Attention' $p $n 'Lien vers un autre dossier : il peut faire ouvrir autre chose que ce qu''il montre.' 'dir'; continue }
                    if ($n -match '^[\s\u00A0\u2000-\u200F\u2028-\u202F\u3000\uFEFF]+$') { & $add 'Critique' $p '(dossier au nom invisible)' 'Son nom est fait de caractères invisibles : technique classique des virus de clé USB pour cacher des fichiers.' 'dir' }
                    elseif ($hid -and $isRoot -and -not $own[$p.ToLowerInvariant()] -and $n -notmatch '^(?i)(System Volume Information|\$RECYCLE\.BIN|RECYCLER|FOUND\.\d{3}|\..*|LOST\.DIR|Android)$') { & $add 'Attention' $p $n "Dossier caché$(if ($at -band $Sy) { ' et marqué « système »' }). Les virus de clé cachent souvent vos vrais fichiers ainsi : regardez ce qu'il contient." 'hiddir' }
                    $stack.Push($f); continue
                }
                $res.Fichiers++; $res.Octets += $f.Length
                if ($sw.ElapsedMilliseconds - $tick -gt 120) { $tick = $sw.ElapsedMilliseconds; $S.Nb = $res.Fichiers; $S.NbCaches = $res.Caches; $S.Pct = [int][math]::Min(50, 2 + 48 * $res.Octets / $tot); $S.Status = "Fichiers visibles et cachés : $($res.Fichiers) vérifiés…`n$(if ($n.Length -gt 60) { $n.Substring(0, 60) + '…' } else { $n })" }
                if ($own[$p.ToLowerInvariant()]) { continue }
                try {
                    if ($n -match '[\u202A-\u202E\u2066-\u2069]') { & $add 'Critique' $p $n 'Un caractère invisible inverse l''affichage de son nom pour cacher sa vraie nature.' 'file' }
                    if ($n -match '(?i)\.(jpe?g|png|gif|bmp|mp4|avi|mkv|mov|mp3|pdf|docx?|xlsx?|pptx?|txt|zip|rar)[\s\u00A0]*\.(exe|scr|com|pif|bat|cmd|vbs|vbe|js|jse|wsf|hta|ps1|lnk|msi)$' -or $n -match '\s{5,}\.\w{2,4}$') { & $add 'Critique' $p $n 'Faux nom : il se fait passer pour un document, mais c''est un programme.' 'file' }
                    $ext = $f.Extension
                    if ($n -ieq 'autorun.inf' -and $isRoot) {
                        $tg = @(Get-Content -LiteralPath $px -ErrorAction Stop | ForEach-Object { if ($_ -match '^\s*(open|shellexecute|shell\\[^=]*command)\s*=\s*(.+)$') { $Matches[2].Trim() } })
                        if (-not $tg.Count) { & $add 'Info' $p $n 'Donne seulement un nom ou une icône à la clé, sans rien lancer.' 'file' }
                        else {
                            $e1 = ($tg[0] -replace '^"([^"]+)".*$', '$1' -replace '^(\S+\.\w{2,4})\s.*$', '$1').TrimStart('.', '\'); $e2 = $root + $e1; $ok = $false
                            try { if ([IO.File]::Exists($e2)) { $ok = (Get-AuthenticodeSignature -LiteralPath $e2).Status -eq 'Valid' } } catch {}
                            if ($ok) { & $add 'Info' $p $n "Propose de lancer « $e1 », un programme signé par son éditeur. Windows ne le lance plus automatiquement." 'file' }
                            elseif ([IO.File]::Exists($e2)) { & $add 'Critique' $p $n "Essaie de lancer « $e1 » quand la clé est ouverte." 'file' }
                            else { & $add 'Attention' $p $n "Essaie de lancer « $e1 », qui n'est plus sur la clé (reste possible d'un ancien virus)." 'file' }
                        }
                    }
                    elseif ($ext -match '^(?i)\.lnk$') {
                        $t1 = ''; $a1 = ''; if ($sh) { try { $lk = $sh.CreateShortcut($p); $t1 = [string]$lk.TargetPath; $a1 = [string]$lk.Arguments } catch {} }
                        if ($t1 -match '(?i)\\(cmd|powershell|pwsh|wscript|cscript|mshta|rundll32|regsvr32|msiexec|conhost|forfiles|certutil)\.exe$' -or $a1 -match '(?i)\.(vbs|vbe|js|jse|wsf|bat|cmd|ps1|exe|dll)\b') { & $add 'Critique' $p $n "Raccourci piégé : au lieu d'ouvrir un dossier, il lance $(Split-Path -Leaf $t1) $(if ($a1.Length -gt 90) { $a1.Substring(0, 90) + '…' } else { $a1 })" 'file' }
                        elseif ($isRoot) { & $add 'Attention' $p $n "Raccourci posé à la racine$(if ($t1) { ", il ouvre : $t1" }). Les virus de clé remplacent souvent les dossiers par des raccourcis." 'file' }
                    }
                    elseif ($ext -match "^(?i)$UsbScript") {
                        $hit = @()
                        if ($f.Length -lt 3MB) {
                            $tx = [IO.File]::ReadAllText($px)
                            foreach ($c in @(@('(?i)frombase64string|-e(nc|ncodedcommand)?\s+[A-Za-z0-9+/=]{40,}', 'du code caché'), @('(?i)downloadstring|downloadfile|bitsadmin|urlmon|msxml2\.(server)?xmlhttp|invoke-webrequest|certutil.{0,40}-urlcache', 'un téléchargement'), @('(?i)CurrentVersion\\+Run|\\Startup\\|schtasks\s.{0,20}/create|specialfolders\(.?startup', 'un lancement au démarrage du PC'), @('(?i)attrib\s.{0,30}\+[hs]\b|\.attributes\s*=\s*\d', 'le masquage de fichiers'), @('(?i)Set-MpPreference|DisableRealtimeMonitoring|Add-MpPreference', 'la désactivation de l''antivirus'))) { if ($tx -match $c[0]) { $hit += $c[1] } }
                        }
                        if ($hit.Count -ge 2 -or ($hit.Count -and ($isRoot -or $hid))) { & $add 'Critique' $p $n "Script qui contient $($hit -join ', ')." 'file' }
                        elseif ($hit.Count) { & $add 'Attention' $p $n "Script qui contient $($hit -join ', '). Ne le lancez que si vous savez d'où il vient." 'file' }
                        elseif ($hid) { & $add 'Critique' $p $n 'Script caché.' 'file' }
                        elseif ($isRoot) { & $add 'Attention' $p $n 'Script posé à la racine de la clé. Ne le lancez que si c''est vous qui l''avez mis.' 'file' }
                    }
                    elseif ($ext -match "^(?i)$UsbExe") { $res.Programmes++; [void]$sign.Add(@($p, $n, $isRoot, $hid, $px)) }
                    elseif ($ext -match "^(?i)$UsbDoc" -or -not $ext) {
                        if ($f.Length -ge 64) {
                            $b = Read-UsbBytes $px 8
                            if ($b.Length -ge 2 -and $b[0] -eq 0x4D -and $b[1] -eq 0x5A) { & $add $(if ($ext) { 'Critique' } else { 'Attention' }) $p $n $(if ($ext) { "Ce n'est pas un vrai fichier $($ext.ToLower()) : c'est un programme déguisé." } else { 'Programme sans extension.' }) 'file' }
                            elseif ($ext -ieq '.zip' -and $b.Length -ge 7 -and $b[0] -eq 0x50 -and $b[1] -eq 0x4B -and ($b[6] -band 1)) { & $add 'Attention' $p $n 'Archive protégée par un mot de passe : l''antivirus ne peut pas voir ce qu''elle contient.' 'file' }
                        }
                    }
                    elseif ($ext -match '^(?i)\.(docm|xlsm|pptm|xlam|dotm)$') { & $add 'Info' $p $n 'Document avec des macros : n''activez pas les macros si vous ne connaissez pas son auteur.' 'file' }
                    # Données cachées derrière un fichier (NTFS seulement)
                    if ($ntfs) {
                        foreach ($st in @(Get-Item -LiteralPath $px -Stream * -Force -ErrorAction SilentlyContinue)) {
                            if ($st.Stream -match '^(?i)(:\$DATA|Zone\.Identifier|SmartScreen|favicon|ms-properties|com\.apple.*|AFP_.*|\u2663?SummaryInformation|\{4c8cc155.*)$' -or -not $st.Length) { continue }
                            $mz = $false; try { $sb = @(Get-Content -LiteralPath $px -Stream $st.Stream -Encoding Byte -TotalCount 2 -ErrorAction Stop); $mz = $sb.Count -eq 2 -and $sb[0] -eq 0x4D -and $sb[1] -eq 0x5A } catch {}
                            & $add $(if ($mz) { 'Critique' } else { 'Attention' }) $p $n "$(if ($mz) { 'Un programme est caché' } else { 'Des données sont cachées' }) derrière ce fichier (« $($st.Stream) », $(Format-UsbSize $st.Length))." 'file'
                        }
                    }
                } catch { $res.Illisibles++; & $add 'Attention' $p $n 'Fichier illisible : il n''a pas pu être vérifié.' 'file' }
            }
            if ($res.Arrete) { break }
        }
        if ($res.Arrete) { break }
    }
    # Programmes : signature de l'éditeur
    $S.Nb = $res.Fichiers; $S.NbCaches = $res.Caches; $S.SigT = $sign.Count; $S.Etape = 3
    $i = 0
    foreach ($x in $sign) {
        if ($S.Cancel) { $res.Arrete = $true; break }
        $i++; $S.SigN = $i; $S.Pct = [int](50 + 8 * $i / $sign.Count); $S.Status = "Signature des programmes : $i sur $($sign.Count)`n$($x[1])"
        $st = 'UnknownError'; try { $st = [string](Get-AuthenticodeSignature -LiteralPath $x[4] -ErrorAction Stop).Status } catch {}
        if ($st -eq 'HashMismatch') { & $add 'Critique' $x[0] $x[1] 'Ce programme a été modifié après avoir été signé par son éditeur : il est peut-être infecté.' 'file' }
        elseif ($st -ne 'Valid') { $res.NonSignes++; if ($x[3]) { & $add $(if ($x[2]) { 'Critique' } else { 'Attention' }) $x[0] $x[1] 'Programme caché et sans signature d''éditeur.' 'file' } elseif ($x[2]) { & $add 'Attention' $x[0] $x[1] 'Programme sans signature d''éditeur, posé à la racine. Ne le lancez que si vous savez d''où il vient.' 'file' } }
        elseif ($x[3]) { & $add 'Attention' $x[0] $x[1] 'Programme caché (signé par son éditeur).' 'file' }
    }

    # 3. Antivirus de Windows sur toute la clé, archives et fichiers cachés compris (sans rien supprimer)
    $S.Etape = 4; $S.Pct = 58
    $mp = Join-Path $env:ProgramFiles 'Windows Defender\MpCmdRun.exe'
    $on = $false; try { $on = [bool](Get-MpComputerStatus -ErrorAction Stop).AntivirusEnabled } catch {}
    if ($res.Arrete -or $S.Light) { }   # Light : disque très rempli, l'antivirus est laissé au choix
    elseif (-not $on -or -not (Test-Path -LiteralPath $mp)) { $res.Defender = 'indisponible' }
    else {
        $states = @(); $k = 0
        foreach ($pt in $roots) {
            $k++; $target = $pt.Chemin; $mnt = ''; $tmp = Join-Path $env:TEMP ('diagpc_usb_' + [guid]::NewGuid().ToString('N').Substring(0, 8))
            try {
                if (-not $pt.Lettre) {   # partition cachée : reliée un instant à un dossier vide, le temps de l'analyse
                    $mnt = $tmp + '_p'; New-Item -ItemType Directory $mnt -ErrorAction Stop | Out-Null
                    Add-PartitionAccessPath -DiskNumber $key.Num -PartitionNumber $pt.Num -AccessPath $mnt -ErrorAction Stop; $target = $mnt
                }
                $pr = Start-Process -FilePath $mp -ArgumentList ('-Scan -ScanType 3 -File "' + $target.TrimEnd('\') + $(if ($pt.Lettre) { '\\' }) + '" -DisableRemediation') -WindowStyle Hidden -PassThru -RedirectStandardOutput "$tmp.txt" -ErrorAction Stop
                $null = $pr.Handle; $w = [Diagnostics.Stopwatch]::StartNew()
                while (-not $pr.HasExited) {
                    if ($S.Cancel) { try { Start-Process -FilePath $mp -ArgumentList '-Scan -Cancel' -WindowStyle Hidden -Wait } catch {}; try { if (-not $pr.HasExited) { $pr.Kill() } } catch {}; $res.Arrete = $true; break }
                    $S.Pct = [int](58 + 40 * (1 - [math]::Exp(-$w.Elapsed.TotalSeconds / 90)) * $k / $roots.Count)
                    $S.Status = "Antivirus de Windows sur toute la clé, archives comprises…`n$($w.Elapsed.ToString('mm\:ss')) écoulées, selon la taille cela peut être long"
                    Start-Sleep -Milliseconds 400
                }
                $pr.WaitForExit(); $txt = ''; try { $txt = [IO.File]::ReadAllText("$tmp.txt") } catch {}
                if ($res.Arrete) { break }
                $df = Read-UsbDefender $pr.ExitCode $txt; $states += $df.Etat
                foreach ($m in $df.Menaces) { $mpth = $(if ($mnt) { $m.Path -replace [regex]::Escape($mnt + '\'), $pt.Chemin } else { $m.Path }); & $add 'Critique' $mpth (Split-Path -Leaf $mpth) "Virus reconnu par l'antivirus de Windows : $($m.Nom)" 'file' }
                if ($df.Etat -eq 'menaces' -and -not $df.Menaces.Count) { & $add 'Critique' '' 'Menace trouvée par l''antivirus' 'Ouvrez Sécurité Windows pour voir de quel fichier il s''agit.' 'dev' }
            } catch { $states += 'erreur' }
            finally {
                if ($mnt) { try { Remove-PartitionAccessPath -DiskNumber $key.Num -PartitionNumber $pt.Num -AccessPath $mnt -ErrorAction Stop } catch {}; try { [IO.Directory]::Delete($mnt) } catch {} }   # Delete non récursif : ne touche jamais au contenu
                Remove-Item -LiteralPath "$tmp.txt" -Force -ErrorAction SilentlyContinue
            }
        }
        $res.Defender = $(if ($states -contains 'menaces') { 'menaces' } elseif ($states -contains 'erreur' -or (-not $states.Count -and $roots.Count)) { 'erreur' } elseif ($states.Count) { 'sain' } else { 'non fait' })
    }
    $res.Items = @($found.Values | Sort-Object @{ e = { $rank[$_.Niveau] } }, Nom); $res.Duree = [int]$sw.Elapsed.TotalSeconds; $S.Etape = 5; $S.Pct = 100
    return $res
}

# ---------------------------------------------------------------------
#  Clés sûres : gardées d'une fois sur l'autre, tant que leur contenu ne change pas (logiciel et surveillance)
# ---------------------------------------------------------------------
function Get-UsbPrint($k) { return (@($k.Parts | ForEach-Object { "$($_.Num)/$($_.Taille)/$($_.Libre)/$($_.FS)/$($_.Label)" }) -join '|') }
# Analyse finie, antivirus compris, rien de dangereux ni à vérifier
function Test-UsbClean($r) { return [bool](-not $r.Arrete -and $r.Defender -eq 'sain' -and -not $r.Illisibles -and -not @($r.Items | Where-Object { $_.Niveau -in 'Critique', 'Attention' }).Count) }
function Read-UsbSafe([string]$file) {
    $h = @{}
    try { foreach ($x in @(Get-Content -LiteralPath $file -Raw -Encoding UTF8 -ErrorAction Stop | ConvertFrom-Json | ForEach-Object { $_ })) { if ($x.Uid) { $h[[string]$x.Uid] = @{ Sig = [string]$x.Sig; Date = [datetime]$x.Date } } } } catch {}
    return $h
}
function Write-UsbSafe([string]$file, $k, [bool]$safe) {
    $h = Read-UsbSafe $file
    if ($safe) { $h[[string]$k.Uid] = @{ Sig = (Get-UsbPrint $k); Date = (Get-Date) } } else { $h.Remove([string]$k.Uid) }
    try {
        [void][IO.Directory]::CreateDirectory((Split-Path $file))
        $l = @($h.Keys | ForEach-Object { [pscustomobject]@{ Uid = $_; Sig = $h[$_].Sig; Date = $h[$_].Date.ToString('s') } } | Sort-Object Date -Descending | Select-Object -First 50)
        [IO.File]::WriteAllText($file, (ConvertTo-Json -InputObject $l), (New-Object Text.UTF8Encoding($true)))
    } catch {}
    return $h
}

# ---------------------------------------------------------------------
#  Nettoyage d'un élément choisi
# ---------------------------------------------------------------------
function Show-UsbHidden([string]$path) { $x = Get-UsbStrict $path; [IO.File]::SetAttributes($x, ([IO.File]::GetAttributes($x) -band -bnot ([IO.FileAttributes]::Hidden -bor [IO.FileAttributes]::System))) }
function Remove-UsbFile([string]$path) {
    $x = Get-UsbStrict $path; if ([IO.File]::GetAttributes($x) -band [IO.FileAttributes]::Directory) { throw 'c''est un dossier' }
    [IO.File]::SetAttributes($x, 'Normal'); [IO.File]::Delete($x)
}

# ---------------------------------------------------------------------
#  Formatage
# ---------------------------------------------------------------------
# Formate une partition. Certains disques refusent d'emblée la méthode complète : on passe alors en rapide, et on le dit
function Format-UsbPart($part, [hashtable]$arg) {
    try { [void]($part | Format-Volume @arg); return '' }
    catch {
        if (-not $arg.Full -or $_.FullyQualifiedErrorId -notmatch '^StorageWMI 1,') { throw }
        $q = $arg.Clone(); $q.Remove('Full'); [void]($part | Format-Volume @q)
        return 'Ce disque n''accepte pas la méthode complète : la méthode rapide a été utilisée.'
    }
}
# $uid : identité de la clé choisie à l'écran. Si une autre clé a pris sa place entre-temps, tout s'arrête.
function Invoke-UsbFormat([int]$num, [string]$uid, [string]$letter, [bool]$whole, [string]$fs, [string]$label, [bool]$full, [string[]]$protect, $S) {
    $S.Status = 'Dernière vérification de la clé…'
    $k = @(Get-UsbKeys $protect | ForEach-Object { $_ } | Where-Object { $_.Num -eq $num })[0]
    if (-not $k) { throw 'La clé n''est plus branchée, ou ce n''est pas un appareil USB.' }
    if ($k.Uid -ne $uid) { throw 'Ce n''est plus la même clé : actualisez la liste et recommencez.' }
    if ($k.Bloque) { throw $k.Bloque }
    $size = $k.Taille
    if (-not $whole) {
        $pt = @($k.Parts | Where-Object { $_.Lettre -and $_.Lettre -eq $letter })[0]; if (-not $pt) { throw "La partition $letter n'est plus là : actualisez la liste." }
        $size = $pt.Taille
    }
    if (@((Get-UsbFormats $size) | ForEach-Object { $_.Id }) -notcontains $fs) { throw "Le format $fs n'est pas possible pour cette taille." }
    $max = $(if ($fs -eq 'NTFS') { 32 } else { 11 }); $label = ($label -replace '[\\/:*?"<>|+,;=\[\].\x00-\x1F]', '').Trim(); if ($label.Length -gt $max) { $label = $label.Substring(0, $max).Trim() }
    $arg = @{ FileSystem = $fs; Force = $true; Confirm = $false; ErrorAction = 'Stop' }; if ($label) { $arg.NewFileSystemLabel = $label }; if ($full) { $arg.Full = $true }
    $wait = $(if ($full) { 'Formatage complet : toute la clé est réécrite, cela peut être très long. Ne la débranchez pas.' } else { 'Formatage en cours. Ne débranchez pas la clé.' })
    if ($whole) {
        $S.Status = 'Effacement de toutes les partitions, même cachées. Ne débranchez pas la clé.'
        if (@(Get-Partition -DiskNumber $num -ErrorAction SilentlyContinue).Count -or [string](Get-Disk -Number $num).PartitionStyle -ne 'RAW') { Clear-Disk -Number $num -RemoveData -RemoveOEM -Confirm:$false -ErrorAction Stop }
        if ([string](Get-Disk -Number $num -ErrorAction Stop).PartitionStyle -eq 'RAW') { Initialize-Disk -Number $num -PartitionStyle $(if ($k.Taille -gt 2TB) { 'GPT' } else { 'MBR' }) -ErrorAction Stop }
        $np = New-Partition -DiskNumber $num -UseMaximumSize -ErrorAction Stop
        $S.Status = $wait
        $note = Format-UsbPart $np $arg
        # La lettre est donnée après le formatage : Windows ne propose pas de formater la clé entre-temps
        $np = Get-Partition -DiskNumber $num -PartitionNumber $np.PartitionNumber
        if ([int][char]$np.DriveLetter -le 64) {
            $want = $letter.TrimEnd(':'); $free = $want -and -not (Test-Path -LiteralPath ($want + ':\'))
            try { if ($free) { $np | Set-Partition -NewDriveLetter $want -ErrorAction Stop } else { throw 'x' } } catch { $np | Add-PartitionAccessPath -AssignDriveLetter -ErrorAction Stop }
        }
        $np = Get-Partition -DiskNumber $num -PartitionNumber $np.PartitionNumber; $letter = [string]$np.DriveLetter + ':'
    } else {
        $S.Status = $wait
        $note = Format-UsbPart (Get-Partition -DiskNumber $num -PartitionNumber $pt.Num -ErrorAction Stop) $arg
    }
    $v = Get-Volume -DriveLetter $letter.Substring(0, 1) -ErrorAction Stop
    if ([string]$v.FileSystem -ne $fs) { throw "Le formatage s'est terminé, mais la clé est en « $($v.FileSystem) » au lieu de $fs." }
    return [pscustomobject]@{ Ok = $true; Lettre = $letter; FS = [string]$v.FileSystem; Label = [string]$v.FileSystemLabel; Taille = [double]$v.Size; Note = [string]$note }
}
