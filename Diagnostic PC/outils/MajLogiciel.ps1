# =====================================================================
#  DIAGNOSTIC PC - mise à jour du logiciel lui-même
#  © GabiWare · Tous droits réservés
#
#  Cherche la dernière version publiée sur GitHub, la télécharge et
#  contrôle chaque fichier avant de remplacer quoi que ce soit. L'ancienne
#  version est gardée, et remise toute seule en cas de problème.
# =====================================================================
$SelfRepo = 'GabiWare/Diagnostic-PC'
$SelfZip = 'Diagnostic-PC.zip'
$SelfBat = 'Diagnostic PC.bat'

function ConvertTo-SelfVer([string]$t) { if ($t -match '^v(\d{1,5})(\.(\d{1,5}))?$') { return [version]"$($Matches[1]).$([int]$Matches[3])" }; return $null }

# Réponse de GitHub -> version, adresse, taille et empreinte du ZIP. $null si elle n'est pas utilisable.
function Read-SelfRelease($r) {
    $a = @($r.assets | Where-Object { $_.name -eq $SelfZip })[0]
    if (-not $a -or $r.draft -or $r.prerelease -or -not (ConvertTo-SelfVer ([string]$r.tag_name))) { return $null }
    if (-not ([string]$a.browser_download_url).StartsWith("https://github.com/$SelfRepo/releases/download/", 'Ordinal')) { return $null }
    if ([string]$a.digest -notmatch '^sha256:([0-9a-fA-F]{64})$') { return $null }
    $h = $Matches[1].ToUpper(); if ([long]$a.size -le 0 -or [long]$a.size -gt 50MB) { return $null }
    return [pscustomobject]@{ Tag = [string]$r.tag_name; Url = [string]$a.browser_download_url; Taille = [long]$a.size; Sha = $h; Notes = ([string]$r.body).Trim() }
}
function Get-SelfRelease {
    [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor 3072
    try { $r = Invoke-RestMethod "https://api.github.com/repos/$SelfRepo/releases/latest" -Headers @{ 'User-Agent' = 'DiagnosticPC'; Accept = 'application/vnd.github+json' } -TimeoutSec 20 -ErrorAction Stop }
    catch {
        if ($_.Exception.Response -and [int]$_.Exception.Response.StatusCode -eq 404) { return [pscustomobject]@{ Etat = 'aucune'; Rel = $null; Texte = 'Aucune version n''est encore publiée.' } }
        return [pscustomobject]@{ Etat = 'erreur'; Rel = $null; Texte = 'GitHub ne répond pas. Vérifiez votre connexion, puis réessayez.' }
    }
    $x = Read-SelfRelease $r
    if (-not $x) { return [pscustomobject]@{ Etat = 'erreur'; Rel = $null; Texte = 'La dernière version publiée est incomplète. Réessayez plus tard.' } }
    return [pscustomobject]@{ Etat = 'ok'; Rel = $x; Texte = '' }
}

# Chemin d'un fichier du sceau : le lanceur est à côté du dossier, le reste dedans
function Get-SelfPath([string]$root, [string]$rel) {
    if ($rel -eq "[racine]\$SelfBat") { return (Join-Path (Split-Path -Parent $root) $SelfBat) }
    return (Join-Path $root $rel)
}
# Contrôle une version extraite : renvoie son sceau, ou lève une erreur
function Test-SelfFolder([string]$root, [string]$tag) {
    $seal = Get-Content -LiteralPath (Join-Path $root 'outils\sceau.json') -Raw -Encoding UTF8 -ErrorAction Stop | ConvertFrom-Json
    if ([string]$seal.Version -ne $tag) { throw "la version annoncée ($tag) n'est pas celle du fichier ($($seal.Version))" }
    $files = @($seal.Fichiers.PSObject.Properties); $names = @($files | ForEach-Object { $_.Name })
    foreach ($n in 'outils\Interface.ps1', 'outils\Diagnostic.ps1', 'outils\MajLogiciel.ps1', "[racine]\$SelfBat") { if ($names -notcontains $n) { throw "il manque $n" } }
    foreach ($f in $files) {
        if ($f.Name -match '\.\.|^[\\/]|:|^(?i)Rapports' -or ($f.Name -like '`[racine`]*' -and $f.Name -ne "[racine]\$SelfBat")) { throw "chemin refusé : $($f.Name)" }
        $p = Get-SelfPath $root $f.Name
        if (-not (Test-Path -LiteralPath $p -PathType Leaf)) { throw "fichier absent : $($f.Name)" }
        if ((Get-FileHash -LiteralPath $p -Algorithm SHA256 -ErrorAction Stop).Hash -ne [string]$f.Value) { throw "fichier endommagé ou modifié : $($f.Name)" }
        if ($p -like '*.ps1') { $er = $null; [void][Management.Automation.Language.Parser]::ParseFile($p, [ref]$null, [ref]$er); if ($er.Count) { throw "script illisible : $($f.Name)" } }
    }
    foreach ($x in Get-ChildItem -LiteralPath $root -Recurse -File -Force) { $rel = $x.FullName.Substring($root.TrimEnd('\').Length + 1); if ($rel -ne 'outils\sceau.json' -and $names -notcontains $rel) { throw "fichier inattendu : $rel" } }
    return $seal
}
function Copy-SelfFiles([string]$from, [string]$to, [string[]]$names) {
    foreach ($n in $names) {
        $d = Get-SelfPath $to $n; [void][IO.Directory]::CreateDirectory((Split-Path -Parent $d))
        if (Test-Path -LiteralPath $d) { [IO.File]::SetAttributes($d, 'Normal') }
        [IO.File]::Copy((Get-SelfPath $from $n), $d, $true)
    }
}
# Installe un ZIP déjà téléchargé. Ne touche jamais au dossier Rapports.
function Install-SelfZip([string]$zip, [string]$root, [string]$tag, [string]$current) {
    $new = ConvertTo-SelfVer $tag; $old = ConvertTo-SelfVer $current
    if (-not $new -or -not $old -or $new -le $old) { throw "la version $tag n'est pas plus récente que la $current" }
    Add-Type -AssemblyName System.IO.Compression, System.IO.Compression.FileSystem
    $tmp = Join-Path $root 'Rapports\MajLogiciel'; $ext = Join-Path $tmp 'nouvelle'
    if (Test-Path -LiteralPath $ext) { Remove-Item -LiteralPath $ext -Recurse -Force -ErrorAction Stop }
    [void][IO.Directory]::CreateDirectory($ext); $full = [IO.Path]::GetFullPath($ext).TrimEnd('\') + '\'
    try {
        $z = [IO.Compression.ZipFile]::OpenRead($zip)
        try {
            if ($z.Entries.Count -gt 200 -or ($z.Entries | Measure-Object Length -Sum).Sum -gt 100MB) { throw 'fichier ZIP anormal' }
            foreach ($e in $z.Entries) {
                $p = [IO.Path]::GetFullPath((Join-Path $ext $e.FullName.Replace('/', '\'))); if (-not $p.StartsWith($full, 'OrdinalIgnoreCase')) { throw 'chemin refusé dans le ZIP' }
                if (-not $e.Name) { [void][IO.Directory]::CreateDirectory($p); continue }
                [void][IO.Directory]::CreateDirectory((Split-Path -Parent $p)); [IO.Compression.ZipFileExtensions]::ExtractToFile($e, $p, $false)
            }
        } finally { $z.Dispose() }
        $src = Join-Path $ext 'Diagnostic PC'; $seal = Test-SelfFolder $src $tag
        $names = @($seal.Fichiers.PSObject.Properties | ForEach-Object { $_.Name }) + 'outils\sceau.json'

        # Chaque fichier à remplacer doit être libre : sinon on s'arrête avant d'avoir rien changé
        foreach ($n in $names) {
            $p = Get-SelfPath $root $n; if (-not (Test-Path -LiteralPath $p -PathType Leaf)) { continue }
            try { [IO.File]::SetAttributes($p, 'Normal'); [IO.File]::Open($p, 'Open', 'ReadWrite', 'None').Dispose() } catch { throw "le fichier $n est utilisé par un autre programme ou protégé" }
        }
        # Copie de la version actuelle, avant de changer quoi que ce soit
        $sav = Join-Path $tmp "precedente\Diagnostic PC"; $savTop = Split-Path -Parent $sav
        if (Test-Path -LiteralPath $savTop) { Remove-Item -LiteralPath $savTop -Recurse -Force -ErrorAction Stop }
        $cur = @(Get-ChildItem -LiteralPath $root -Recurse -File -Force | ForEach-Object { $_.FullName.Substring($root.TrimEnd('\').Length + 1) } | Where-Object { $_ -notmatch '^(?i)Rapports\\' })
        if (Test-Path -LiteralPath (Get-SelfPath $root "[racine]\$SelfBat")) { $cur += "[racine]\$SelfBat" }
        Copy-SelfFiles $root $sav $cur
        $prev = @(); try { $prev = @((Get-Content -LiteralPath (Join-Path $root 'outils\sceau.json') -Raw -Encoding UTF8 -ErrorAction Stop | ConvertFrom-Json).Fichiers.PSObject.Properties | ForEach-Object { $_.Name }) } catch {}
        try {
            Copy-SelfFiles $src $root $names
            # Fichiers de l'ancienne version qui n'existent plus : seulement ceux de son sceau
            foreach ($n in $prev) { if ($names -notcontains $n -and $n -notmatch '\.\.|:|^\[racine\]|^(?i)Rapports') { $p = Get-SelfPath $root $n; if (Test-Path -LiteralPath $p -PathType Leaf) { Remove-Item -LiteralPath $p -Force -ErrorAction Stop } } }
            foreach ($f in $seal.Fichiers.PSObject.Properties) { if ((Get-FileHash -LiteralPath (Get-SelfPath $root $f.Name) -Algorithm SHA256 -ErrorAction Stop).Hash -ne [string]$f.Value) { throw "copie incomplète : $($f.Name)" } }
        } catch {
            $why = $_.Exception.Message
            $bad = 0
            foreach ($n in $cur) {   # un par un, seulement ceux qui ont changé
                try { $p = Get-SelfPath $root $n; if (-not (Test-Path -LiteralPath $p) -or (Get-FileHash -LiteralPath $p -ErrorAction Stop).Hash -ne (Get-FileHash -LiteralPath (Get-SelfPath $sav $n) -ErrorAction Stop).Hash) { Copy-SelfFiles $sav $root @($n) } } catch { $bad++ }
            }
            foreach ($n in $names) { if ($cur -notcontains $n) { $p = Get-SelfPath $root $n; try { if (Test-Path -LiteralPath $p) { Remove-Item -LiteralPath $p -Force -ErrorAction Stop } } catch { $bad++ } } }
            if ($bad) { throw "$why. L'ancienne version n'a pas pu être remise en entier : elle est dans $savTop" }
            throw "$why. L'ancienne version a été remise"
        }
        return [pscustomobject]@{ Ok = $true; Empreinte = [string]$seal.Empreinte; Sauvegarde = $savTop }
    } finally { if (Test-Path -LiteralPath $ext) { Remove-Item -LiteralPath $ext -Recurse -Force -ErrorAction SilentlyContinue } }
}
# Téléchargement, contrôle de l'empreinte annoncée par GitHub, puis installation
function Install-SelfUpdate($rel, [string]$root, [string]$current) {
    [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor 3072; $ProgressPreference = 'SilentlyContinue'
    if (-not ([string]$rel.Url).StartsWith("https://github.com/$SelfRepo/releases/download/", 'Ordinal')) { throw 'adresse refusée' }
    $tmp = Join-Path $root 'Rapports\MajLogiciel'; [void][IO.Directory]::CreateDirectory($tmp); $zip = Join-Path $tmp $SelfZip
    try {
        for ($try = 1; ; $try++) {
            try { Invoke-WebRequest $rel.Url -OutFile $zip -UseBasicParsing -UserAgent 'DiagnosticPC' -TimeoutSec 60 -ErrorAction Stop; break }
            catch { if ($try -ge 2) { throw }; Start-Sleep -Seconds 2 }
        }
        if ((Get-Item -LiteralPath $zip).Length -ne [long]$rel.Taille -or (Get-FileHash -LiteralPath $zip -Algorithm SHA256).Hash -ne $rel.Sha) { throw 'le téléchargement est endommagé' }
        return (Install-SelfZip $zip $root $rel.Tag $current)
    } finally { if (Test-Path -LiteralPath $zip) { Remove-Item -LiteralPath $zip -Force -ErrorAction SilentlyContinue } }
}
