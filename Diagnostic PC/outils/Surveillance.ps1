# =====================================================================
#  DIAGNOSTIC PC - surveillance des clés USB
#  © GabiWare · Tous droits réservés
#
#  Lancé par le Planificateur de tâches de Windows quand une clé ou un
#  disque USB est branché, avec les droits normaux. Le reste du temps, rien
#  ne tourne. L'analyse ne fait que lire : rien n'est supprimé tout seul.
#  Se règle dans Paramètres, « Surveillance des clés USB ».
#  -Disk   : numéro du disque branché (absent à l'ouverture de session :
#            toutes les clés déjà branchées sont vérifiées)
#  -Apercu : montre un exemple de fenêtre, sans rien analyser.
# =====================================================================
param([string]$Disk = '', [switch]$Apercu)
$ErrorActionPreference = 'SilentlyContinue'
$ScriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$Root      = Split-Path -Parent $ScriptDir
try { (Get-Process -Id $PID).PriorityClass = 'BelowNormal' } catch {}
. (Join-Path $ScriptDir 'CleUsb.ps1')
$SafeFile = Join-Path $Root 'Rapports\Historique\ClesUsb.json'

# « Accès refusé » veut dire que le verrou existe : le logiciel, ouvert en administrateur, s'occupe déjà d'une clé
function Test-Lock([string]$name) {
    try { [Threading.Mutex]::OpenExisting($name).Dispose(); return $true }
    catch { $e = $_.Exception; while ($e.InnerException) { $e = $e.InnerException }; return ($e -is [UnauthorizedAccessException]) }
}

$Keys = @(); $script:Reading = $false
if ($Apercu) {
    $Keys = @([pscustomobject]@{ Num = 99; Uid = ''; Nom = 'Clé USB d''exemple'; Taille = 32GB; Externe = $false; Parts = @([pscustomobject]@{ Lettre = 'X:'; Label = 'EXEMPLE'; FS = 'exFAT'; Taille = 32GB; Libre = 20GB; Reserve = $false }) })
} elseif ($Disk -match '^\d{1,4}$') {
    # Une seule vérification à la fois pour un même disque
    $first = $false; $lock = New-Object Threading.Mutex($true, "Local\DiagnosticPC_Cle_$Disk", [ref]$first); if (-not $first) { exit }
    $script:Reading = $true   # la clé est lue dans la fenêtre, qui s'affiche aussitôt
} else {
    # Ouverture de session : les clés déjà branchées, sauf celles déjà sûres et inchangées
    $safe = Read-UsbSafe $SafeFile
    $Keys = @(Get-UsbKeys @() | ForEach-Object { $_ } | Where-Object { -not $_.Externe -and -not ($safe[[string]$_.Uid] -and $safe[[string]$_.Uid].Sig -eq (Get-UsbPrint $_)) })
}
$Keys = @($Keys | Where-Object { @($_.Parts).Count })
if ((-not $Keys.Count -and -not $script:Reading) -or (-not $Apercu -and (Test-Lock 'Global\DiagnosticPC_Usb'))) { exit }

# Mode nuit ou jour, comme le logiciel
$light = $false
try {
    $c = Get-Content -LiteralPath (Join-Path $Root 'Rapports\Reglages.json') -Raw -Encoding UTF8 -ErrorAction Stop | ConvertFrom-Json
    if ($c.Theme -eq 'light') { $light = $true }
    elseif ($c.Theme -eq 'auto') {
        $m = (Get-Date).Hour * 60 + (Get-Date).Minute; $a = [int]$c.DayStart; $b = [int]$c.NightStart
        $light = $(if ($a -lt $b) { $m -ge $a -and $m -lt $b } else { $m -ge $a -or $m -lt $b })
    }
} catch {}
$Day = @{ '#2D2D30' = '#F5F5F6'; '#202022' = '#E5E5E8'; '#EBEBEC' = '#16211D'; '#B2B2B7' = '#515155'; '#E1E1E5' = '#27272A'; '#616165' = '#95959C'; '#363639' = '#DFDFE2'; '#28282E' = '#C9C9CF'; '#3F8F78' = '#5FA893'; '#CDEFE2' = '#0B6B53'; '#FBBF24' = '#8A4B08'; '#F87171' = '#B3201F'; '#F0F4F2' = '#0B6B52'; '#202023' = '#CFCFD2' }
function Get-Brush([string]$h) { if ($light -and $Day[$h]) { $h = $Day[$h] }; return (New-Object System.Windows.Media.BrushConverter).ConvertFromString($h) }

Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase
$x = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation" xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="Diagnostic PC · Clé USB" Width="490" SizeToContent="Height" WindowStyle="None" ResizeMode="NoResize" AllowsTransparency="True" Background="Transparent"
        ShowActivated="False" Topmost="True" ShowInTaskbar="True" FontFamily="Segoe UI Variable Text, Segoe UI" FontSize="14" UseLayoutRounding="True" TextOptions.TextFormattingMode="Display">
  <Window.Resources>
    <Style x:Key="Btn" TargetType="Button">
      <Setter Property="Cursor" Value="Hand"/><Setter Property="MinHeight" Value="36"/><Setter Property="Padding" Value="16,0"/><Setter Property="BorderThickness" Value="1"/><Setter Property="Margin" Value="10,0,0,0"/>
      <Setter Property="Foreground" Value="#E1E1E5"/><Setter Property="BorderBrush" Value="#616165"/>
      <Setter Property="Background"><Setter.Value><LinearGradientBrush StartPoint="0,0" EndPoint="0,1"><GradientStop Color="#363639" Offset="0"/><GradientStop Color="#28282E" Offset="1"/></LinearGradientBrush></Setter.Value></Setter>
      <Setter Property="Template"><Setter.Value><ControlTemplate TargetType="Button">
        <Border x:Name="b" CornerRadius="12" Background="{TemplateBinding Background}" BorderBrush="{TemplateBinding BorderBrush}" BorderThickness="{TemplateBinding BorderThickness}" Padding="{TemplateBinding Padding}">
          <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/>
        </Border>
        <ControlTemplate.Triggers><Trigger Property="IsMouseOver" Value="True"><Setter TargetName="b" Property="Opacity" Value="0.86"/></Trigger></ControlTemplate.Triggers>
      </ControlTemplate></Setter.Value></Setter>
    </Style>
    <Style x:Key="Main" TargetType="Button" BasedOn="{StaticResource Btn}">
      <Setter Property="Foreground" Value="#06231A"/><Setter Property="FontWeight" Value="SemiBold"/><Setter Property="BorderBrush" Value="#7BF7C3"/>
      <Setter Property="Background"><Setter.Value><LinearGradientBrush StartPoint="0,0" EndPoint="0,1"><GradientStop Color="#58EEAE" Offset="0"/><GradientStop Color="#22CBA1" Offset="1"/></LinearGradientBrush></Setter.Value></Setter>
    </Style>
  </Window.Resources>
  <Border x:Name="Card" CornerRadius="22" Margin="14" BorderBrush="#3F8F78" BorderThickness="1" Padding="18,16">
    <Border.Background><LinearGradientBrush StartPoint="0,0" EndPoint="0,1"><GradientStop Color="#2D2D30" Offset="0"/><GradientStop Color="#202022" Offset="1"/></LinearGradientBrush></Border.Background>
    <Border.Effect><DropShadowEffect BlurRadius="14" ShadowDepth="2" Direction="270" Opacity="0.35" Color="#000000"/></Border.Effect>
    <StackPanel>
      <DockPanel>
        <Border CornerRadius="14" Width="46" Height="46" BorderBrush="#3F8F78" BorderThickness="1" Margin="0,0,14,0" VerticalAlignment="Center">
          <Border.Background><LinearGradientBrush StartPoint="0,0" EndPoint="0,1"><GradientStop Color="#2B302E" Offset="0"/><GradientStop Color="#1A6650" Offset="1"/></LinearGradientBrush></Border.Background>
          <TextBlock Text="&#xE88E;" FontFamily="Segoe Fluent Icons, Segoe MDL2 Assets" FontSize="24" Foreground="#F4FBF8" HorizontalAlignment="Center" VerticalAlignment="Center"/>
        </Border>
        <StackPanel VerticalAlignment="Center">
          <TextBlock x:Name="Ttl" FontSize="17" FontWeight="SemiBold" Foreground="#EBEBEC" TextWrapping="Wrap"/>
          <TextBlock x:Name="Sub" FontSize="13" Foreground="#B2B2B7" Margin="0,3,0,0" TextTrimming="CharacterEllipsis"/>
        </StackPanel>
      </DockPanel>
      <TextBlock x:Name="Inf" FontSize="13" Foreground="#B2B2B7" Margin="0,12,0,0" TextWrapping="Wrap"/>
      <DockPanel x:Name="BarRow" Margin="0,14,0,0">
        <TextBlock x:Name="Pct" DockPanel.Dock="Right" FontSize="13" FontWeight="SemiBold" Foreground="#EBEBEC" Width="48" TextAlignment="Right"/>
        <Grid x:Name="BarBox" Height="6" VerticalAlignment="Center" Background="#202023"><Border x:Name="Bar" CornerRadius="3" HorizontalAlignment="Left" Width="0" Background="#3F8F78"/></Grid>
      </DockPanel>
      <StackPanel x:Name="Steps" Margin="0,10,0,0"/>
      <TextBlock x:Name="Txt" FontSize="13" Foreground="#B2B2B7" Margin="0,12,0,0" TextWrapping="Wrap" MaxHeight="230"/>
      <StackPanel x:Name="Btns" Orientation="Horizontal" HorizontalAlignment="Right" Margin="0,16,0,0"/>
    </StackPanel>
  </Border>
</Window>
'@
# Fenêtre de détail, avec les mêmes boutons
$xd = @"
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation" xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="Diagnostic PC · Détail de l'analyse" Width="780" MaxHeight="680" SizeToContent="Height" WindowStyle="None" ResizeMode="NoResize" AllowsTransparency="True" Background="Transparent" WindowStartupLocation="CenterScreen"
        Topmost="True" ShowInTaskbar="True" FontFamily="Segoe UI Variable Text, Segoe UI" FontSize="14" UseLayoutRounding="True" TextOptions.TextFormattingMode="Display">
  $([regex]::Match($x, '(?s)<Window\.Resources>.*?</Window\.Resources>').Value)
  <Border CornerRadius="22" Margin="14" BorderBrush="#3F8F78" BorderThickness="1" Padding="24,20">
    <Border.Background><LinearGradientBrush StartPoint="0,0" EndPoint="0,1"><GradientStop Color="#2D2D30" Offset="0"/><GradientStop Color="#202022" Offset="1"/></LinearGradientBrush></Border.Background>
    <DockPanel>
      <StackPanel x:Name="DTop" DockPanel.Dock="Top" Background="Transparent">
        <TextBlock Text="Résultat de l'analyse" FontSize="13" Foreground="#B2B2B7"/>
        <TextBlock x:Name="DTtl" FontSize="20" FontWeight="SemiBold" TextWrapping="Wrap" Margin="0,2,0,0"/>
        <TextBlock x:Name="DSub" FontSize="13" Foreground="#E1E1E5" TextWrapping="Wrap" Margin="0,10,0,0"/>
        <TextBlock x:Name="DSum" FontSize="13" Foreground="#B2B2B7" TextWrapping="Wrap" Margin="0,6,0,8"/>
      </StackPanel>
      <StackPanel x:Name="DBtns" DockPanel.Dock="Bottom" Orientation="Horizontal" HorizontalAlignment="Right" Margin="0,16,0,0"/>
      <ScrollViewer VerticalScrollBarVisibility="Auto"><ScrollViewer.Resources><Style TargetType="ScrollBar"><Setter Property="Width" Value="8"/><Setter Property="MinWidth" Value="8"/><Setter Property="Template"><Setter.Value><ControlTemplate TargetType="ScrollBar"><Track x:Name="PART_Track" IsDirectionReversed="True"><Track.Thumb><Thumb><Thumb.Template><ControlTemplate TargetType="Thumb"><Border CornerRadius="4" Background="#616165"/></ControlTemplate></Thumb.Template></Thumb></Track.Thumb></Track></ControlTemplate></Setter.Value></Setter></Style></ScrollViewer.Resources><StackPanel x:Name="DList" Margin="0,0,10,0"/></ScrollViewer>
    </DockPanel>
  </Border>
</Window>
"@
if ($light) { foreach ($k in $Day.Keys) { $x = $x.Replace($k, $Day[$k]); $xd = $xd.Replace($k, $Day[$k]) } }
$Win = [Windows.Markup.XamlReader]::Load([System.Xml.XmlReader]::Create((New-Object System.IO.StringReader $x)))
$V = @{}; foreach ($n in 'Card', 'Ttl', 'Sub', 'Inf', 'BarRow', 'Pct', 'BarBox', 'Bar', 'Steps', 'Txt', 'Btns') { $V[$n] = $Win.FindName($n) }
try { $Win.Icon = [System.Windows.Media.Imaging.BitmapFrame]::Create((New-Object Uri (Join-Path $ScriptDir 'diagnostic.ico'))) } catch {}
# En bas à droite, sans prendre la main sur ce que la personne est en train de faire
$place = { $wa = [System.Windows.SystemParameters]::WorkArea; $Win.Left = $wa.Right - $Win.ActualWidth; $Win.Top = $wa.Bottom - $Win.ActualHeight }
$Win.Add_ContentRendered($place); $Win.Add_SizeChanged($place)

$S = [hashtable]::Synchronized(@{ Status = ''; Pct = 0; Cancel = $false; Light = $false; Etape = 0 })
$script:Task = $null; $script:Index = -1; $script:Left = 0; $script:Letter = ''; $script:Res = $null; $script:T0 = Get-Date
function Get-Plural([int]$n, [string]$w) { return "$n $(if ($n -gt 1) { ($w -split ' ' | ForEach-Object { $_ + 's' }) -join ' ' } else { $w })" }
function Get-Clean([string]$t) { return ($t -replace '[\u202A-\u202E\u2066-\u2069]', '□') }
function New-Button([string]$t, [scriptblock]$click, [string]$style = 'Btn', $tag = $null) { $b = New-Object System.Windows.Controls.Button; $b.Style = $Win.FindResource($style); $b.Content = $t; $b.Tag = $tag; $b.Add_Click($click); return $b }
function Add-Button([string]$t, [scriptblock]$click, [string]$style = 'Btn') { [void]$V.Btns.Children.Add((New-Button $t $click $style)) }
function New-Line([string]$t, [double]$size, [string]$color, [string]$weight = 'Normal') {
    $x = New-Object System.Windows.Controls.TextBlock; $x.Text = $t; $x.FontSize = $size; $x.FontWeight = $weight; $x.Foreground = Get-Brush $color; $x.TextWrapping = 'Wrap'; return $x
}
function Get-KeyText($k) { $p = @($k.Parts | Where-Object { $_.Lettre })[0]; $n = $(if ($p -and $p.Label) { $p.Label } else { $k.Nom }); return "$(if ($p) { $p.Lettre + '  ' })$n  ·  $(Format-UsbSize $k.Taille)" }
function Get-KeyInfo($k) {
    $vis = @($k.Parts | Where-Object { $_.FS }); $use = ($vis | ForEach-Object { $_.Taille - $_.Libre } | Measure-Object -Sum).Sum
    $i = "Modèle : $($k.Nom)"
    if ($vis.Count) { $i += "`nFormat : $(($vis | ForEach-Object { $_.FS } | Select-Object -Unique) -join ', ')  ·  $(Format-UsbSize $use) utilisés sur $(Format-UsbSize $k.Taille)" }
    $h = @($k.Parts | Where-Object { -not $_.Lettre -and -not $_.Reserve }).Count; if ($h) { $i += "  ·  $(Get-Plural $h 'partition cachée')" }
    return $i
}

# --- Étapes affichées pendant l'analyse : la personne voit toujours où elle en est
$StepNames = 'Lecture de la clé', 'Contrôle de l''appareil', 'Contrôle des fichiers', 'Signature des programmes', 'Analyse antivirus'
$script:StepRows = @(foreach ($n in $StepNames) {
    $g = New-Object System.Windows.Controls.Grid; $g.Margin = '0,3,0,3'
    foreach ($w in '26', 'Auto', '*') { $c = New-Object System.Windows.Controls.ColumnDefinition; $c.Width = [System.Windows.GridLengthConverter]::new().ConvertFromString($w); $g.ColumnDefinitions.Add($c) }
    $ic = New-Line '' 13 '#B2B2B7'; $ic.FontFamily = 'Segoe Fluent Icons, Segoe MDL2 Assets'; $ic.VerticalAlignment = 'Center'
    $tx = New-Line $n 13 '#B2B2B7'; $dt = New-Line '' 13 '#B2B2B7'; $dt.HorizontalAlignment = 'Right'; $dt.TextWrapping = 'NoWrap'
    [System.Windows.Controls.Grid]::SetColumn($tx, 1); [System.Windows.Controls.Grid]::SetColumn($dt, 2); [void]$g.Children.Add($ic); [void]$g.Children.Add($tx); [void]$g.Children.Add($dt); [void]$V.Steps.Children.Add($g)
    @{ Ic = $ic; Tx = $tx; Dt = $dt }
})
function Update-Steps {
    $e = [int]$S.Etape
    for ($i = 0; $i -lt 5; $i++) {
        $r = $script:StepRows[$i]; $skip = $i -eq 4 -and $S.Light
        $r.Ic.Text = [string][char]$(if ($i -lt $e) { 0xE73E } elseif ($i -eq $e) { 0xE768 } else { 0xE915 })
        $r.Ic.Foreground = Get-Brush $(if ($i -eq $e) { '#3F8F78' } elseif ($i -lt $e) { '#CDEFE2' } else { '#616165' })
        $r.Tx.Foreground = Get-Brush $(if ($i -eq $e) { '#EBEBEC' } else { '#B2B2B7' }); $r.Tx.FontWeight = $(if ($i -eq $e) { 'SemiBold' } else { 'Normal' })
        $r.Dt.Text = $(switch ($i) {
            2 { if ($e -ge 2) { "$(Get-Plural ([int]$S.Nb) 'fichier')$(if ([int]$S.NbCaches) { ", dont $(Get-Plural ([int]$S.NbCaches) 'caché')" })" } }
            3 { if ($e -ge 3) { if ([int]$S.SigT) { "$([int]$S.SigN) sur $([int]$S.SigT)" } else { 'aucun programme' } } }
            4 { if ($skip) { 'non effectuée (plus de 100 Go)' } elseif ($e -eq 4) { 'en cours…' } }
        })
    }
    $V.Pct.Text = "$([int]$S.Pct) %"; $V.Bar.Width = [math]::Max(0.0, $V.BarBox.ActualWidth * [int]$S.Pct / 100)
    $l = ([string]$S.Status) -split "`n"; $cur = $(if ($e -in 2, 3 -and $l.Count -gt 1 -and $l[1]) { "En cours : $(Get-Clean $l[1])" } elseif ($e -eq 4) { 'Microsoft Defender analyse le contenu de la clé, archives comprises.' } elseif ($e -eq 1) { 'Recherche d''un clavier ou d''un réseau dissimulé dans la clé.' } else { 'Windows prépare la clé.' })
    if ($cur.Length -gt 68) { $cur = $cur.Substring(0, 67) + '…' }
    $n = [int]$S.Alertes
    $V.Txt.Text = "$cur`nTemps écoulé : $(((Get-Date) - $script:T0).ToString('mm\:ss'))  ·  $(if ($n) { (Get-Plural $n 'anomalie détectée') } else { 'aucune anomalie à ce stade' })`n`nN'ouvrez pas cette clé avant la fin de l'analyse."
}
function Set-Busy([bool]$on) { foreach ($n in 'BarRow', 'Steps') { $V[$n].Visibility = $(if ($on) { 'Visible' } else { 'Collapsed' }) } }

function Close-Result { $closeTimer.Stop(); Start-Next }
function Open-Key { $closeTimer.Stop(); if ($script:Letter) { Start-Process explorer.exe -ArgumentList "$($script:Letter)\" }; Start-Next }
# La fenêtre reste au premier plan jusqu'à la réponse : sinon Windows cache sa demande d'autorisation dans la barre des tâches
function Open-Tool { $closeTimer.Stop(); if (& (Join-Path $ScriptDir 'Ouvrir.ps1') -Page 'usbscan' -Drive $script:Letter) { Start-Next } }
function Invoke-Eject {
    $closeTimer.Stop()
    try { (New-Object -ComObject Shell.Application).Namespace(17).ParseName("$($script:Letter)\").InvokeVerb('Eject') } catch {}
    $V.Ttl.Text = 'Éjection demandée à Windows'; $V.Ttl.Foreground = Get-Brush '#EBEBEC'; $V.Btns.Children.Clear()
    $V.Txt.Text = 'Retirez la clé dès que Windows le confirme. Si elle reste affichée, débranchez-la sans ouvrir aucun fichier.'
    Add-Button 'Fermer' { Close-Result }
}
# Le résultat sans risque se referme tout seul
$closeTimer = New-Object System.Windows.Threading.DispatcherTimer; $closeTimer.Interval = [TimeSpan]::FromSeconds(1)
$closeTimer.Add_Tick({ if ($Win.IsMouseOver) { $script:Left = 15; return }; $script:Left--; if ($script:Left -le 0) { Close-Result } })

# --- Fenêtre de détail : chaque anomalie, son emplacement, la raison et ce qu'on peut faire
$DetailLevels = @(@('Critique', 'Dangereux', '#F87171'), @('Attention', 'À vérifier', '#FBBF24'), @('Info', 'Pour information', '#CDEFE2'))
function Get-DetailText($r, $k) {
    $o = @("Diagnostic PC - Analyse de la clé USB", (Get-KeyText $k), (Get-KeyInfo $k), (Get-ScanSummary $r), '')
    foreach ($i in @($r.Items)) { $o += "[$(@($DetailLevels | Where-Object { $_[0] -eq $i.Niveau })[0][1])] $(Get-Clean $i.Nom)"; if ($i.Path) { $o += "  Emplacement : $(Get-Clean $i.Path)" }; $o += '  ' + (([string]$i.Pourquoi) -replace "`n", "`r`n  "); $o += '' }
    return ($o -join "`r`n")
}
function Get-ScanSummary($r) {
    $av = @{ sain = 'aucune menace'; menaces = 'menaces détectées'; erreur = 'analyse non terminée'; indisponible = 'non disponible' }[[string]$r.Defender]; if (-not $av) { $av = 'non effectué' }
    return "$(Get-Plural $r.Fichiers 'fichier vérifié'), dont $(Get-Plural $r.Caches 'caché')  ·  $(Get-Plural $r.Programmes 'programme')$(if ($r.NonSignes) { ", dont $($r.NonSignes) sans signature" })  ·  Antivirus : $av  ·  Durée : $([TimeSpan]::FromSeconds([int]$r.Duree).ToString('mm\:ss'))"
}
function Show-Detail {
    $closeTimer.Stop(); $r = $script:Res; $k = $Keys[$script:Index]; if (-not $r) { return }
    $script:Dw = [Windows.Markup.XamlReader]::Load([System.Xml.XmlReader]::Create((New-Object System.IO.StringReader $xd))); $Dw = $script:Dw
    $D = @{}; foreach ($n in 'DTtl', 'DSub', 'DSum', 'DList', 'DBtns', 'DTop') { $D[$n] = $Dw.FindName($n) }
    if ($Win.Icon) { $Dw.Icon = $Win.Icon }
    $D.DTop.Add_MouseLeftButtonDown({ try { $script:Dw.DragMove() } catch {} }); $Dw.Add_KeyDown({ param($s, $e) if ($e.Key -eq 'Escape') { $s.Close() } })
    $D.DTtl.Text = $V.Ttl.Text; $D.DTtl.Foreground = $V.Ttl.Foreground; $D.DSub.Text = (Get-KeyText $k) + "`n" + (Get-KeyInfo $k); $D.DSum.Text = Get-ScanSummary $r
    if (-not @($r.Items).Count) { [void]$D.DList.Children.Add((New-Line 'Aucune anomalie n''a été relevée sur cette clé.' 14 '#EBEBEC')) }
    foreach ($lv in $DetailLevels) {
        $grp = @($r.Items | Where-Object { $_.Niveau -eq $lv[0] }); if (-not $grp.Count) { continue }
        $h = New-Line "$($lv[1])  ($($grp.Count))" 15 $lv[2] 'SemiBold'; $h.Margin = '0,8,0,8'; [void]$D.DList.Children.Add($h)
        foreach ($i in ($grp | Select-Object -First 200)) {
            $b = New-Object System.Windows.Controls.Border; $b.CornerRadius = 14; $b.BorderThickness = 1; $b.BorderBrush = Get-Brush '#616165'; $b.Background = Get-Brush '#28282E'; $b.Padding = '16,12'; $b.Margin = '0,0,0,8'
            $sp = New-Object System.Windows.Controls.StackPanel; $b.Child = $sp
            [void]$sp.Children.Add((New-Line (Get-Clean $i.Nom) 14 '#EBEBEC' 'SemiBold'))
            if ($i.Path) { $x = New-Line "Emplacement : $(Get-Clean $i.Path)" 12.5 '#B2B2B7'; $x.Margin = '0,3,0,0'; [void]$sp.Children.Add($x) }
            $x = New-Line $i.Pourquoi 13 '#E1E1E5'; $x.Margin = '0,6,0,0'; [void]$sp.Children.Add($x)
            $w = New-Object System.Windows.Controls.StackPanel; $w.Orientation = 'Horizontal'; $w.HorizontalAlignment = 'Right'; $w.Margin = '0,8,0,0'
            if ($i.Msg) { $m = New-Line $i.Msg 13 '#CDEFE2' 'SemiBold'; $m.VerticalAlignment = 'Center'; [void]$w.Children.Add($m) }
            if ($i.Path -match '^[A-Za-z]:' -and $i.Etat -ne 'ok') {
                [void]$w.Children.Add((New-Button 'Ouvrir l''emplacement' { param($s, $e) try { Start-Process explorer.exe -ArgumentList ('/select,"' + $s.Tag.Path + '"') } catch {} } 'Btn' $i))
                if ($i.Kind -eq 'file' -and $lv[0] -ne 'Info') { [void]$w.Children.Add((New-Button 'Supprimer' { param($s, $e) Remove-Found $s } 'Btn' $i)) }
            }
            if ($w.Children.Count) { [void]$sp.Children.Add($w) }
            [void]$D.DList.Children.Add($b)
        }
        if ($grp.Count -gt 200) { [void]$D.DList.Children.Add((New-Line "… et $($grp.Count - 200) de plus. L'onglet Clé USB du logiciel permet de nettoyer ou de formater la clé." 13 '#B2B2B7')) }
    }
    [void]$D.DBtns.Children.Add((New-Button 'Copier le détail' { param($s, $e) try { [System.Windows.Clipboard]::SetText((Get-DetailText $script:Res $Keys[$script:Index])); $s.Content = 'Détail copié' } catch { $s.Content = 'Copie impossible' } }))
    [void]$D.DBtns.Children.Add((New-Button 'Relancer l''analyse' { $script:Again = $true; $script:Dw.Close() }))
    [void]$D.DBtns.Children.Add((New-Button 'Fermer' { $script:Dw.Close() } 'Main'))
    $script:Again = $false; $Dw.Owner = $Win; [void]$Dw.ShowDialog(); $script:Dw = $null
    if ($script:Again) { $script:Index--; Start-Next }
}
# Suppression en deux clics : une clé USB n'a pas de Corbeille
function Remove-Found($btn) {
    if ($btn.Content -eq 'Supprimer') { $btn.Content = 'Confirmer la suppression définitive'; $btn.Foreground = Get-Brush '#F87171'; return }
    $i = $btn.Tag; $row = $btn.Parent
    try { Remove-UsbFile $i.Path; $i.Etat = 'ok'; $i.Msg = 'Fichier supprimé.' } catch { if (Test-Path -LiteralPath $i.Path) { $i.Msg = 'Suppression impossible : ' + $_.Exception.Message } else { $i.Etat = 'ok'; $i.Msg = 'Ce fichier n''est plus sur la clé.' } }
    $row.Children.Clear(); [void]$row.Children.Add((New-Line $i.Msg 13 $(if ($i.Etat -eq 'ok') { '#CDEFE2' } else { '#F87171' }) 'SemiBold'))
}

function Show-Result($r, [string]$err) {
    Set-Busy $false; $V.Btns.Children.Clear(); $k = $Keys[$script:Index]; $script:Res = $r
    $crit = @($r.Items | Where-Object { $_.Niveau -eq 'Critique' }); $warn = @($r.Items | Where-Object { $_.Niveau -eq 'Attention' })
    $here = @([IO.DriveInfo]::GetDrives() | ForEach-Object { $_.Name.Substring(0, 2) }) -contains $script:Letter
    $why = { param($l) (@($l | Select-Object -First 3 | ForEach-Object { '•  ' + (Get-Clean $_.Nom) + "`n    " + (([string]$_.Pourquoi) -split "`n")[0] }) + $(if (@($l).Count -gt 3) { "… et $(@($l).Count - 3) de plus" })) -join "`n" }
    if ($script:Letter -and -not $here -and -not $Apercu) { $t = 'Clé débranchée'; $c = '#FBBF24'; $d = 'L''analyse n''a pas pu être terminée.'; Add-Button 'Fermer' { Close-Result } }
    elseif ($crit.Count) {
        $t = "Danger : $(Get-Plural $crit.Count 'élément dangereux')" -replace 'dangereuxs', 'dangereux'; $c = '#F87171'; $d = "N'ouvrez aucun fichier de cette clé.`n`n" + (& $why $crit) + $(if ($warn.Count) { "`n`nÉgalement : $(Get-Plural $warn.Count 'élément') à vérifier." })
        Add-Button 'Fermer' { Close-Result }; if ($script:Letter) { Add-Button 'Éjecter la clé' { Invoke-Eject } }; Add-Button 'Voir le détail' { Show-Detail } 'Main'
    }
    elseif (-not $r -or $r.Arrete -or $r.Defender -notin 'sain', 'menaces') {
        $t = 'Vérification incomplète'; $c = '#FBBF24'
        $d = $(if ($r.Arrete) { 'L''analyse a été arrêtée avant la fin.' } elseif (-not $r) { 'L''analyse a échoué. ' + $err } elseif ($S.Light) { 'Ce disque contient plus de 100 Go : ses fichiers ont été contrôlés, mais pas par l''antivirus. Lancez l''analyse complète si vous ne connaissez pas sa provenance.' } else { 'Les fichiers ont été contrôlés, mais l''antivirus de Windows n''a pas pu analyser la clé.' })
        if ($warn.Count) { $d += "`n`n" + (& $why $warn) }
        Add-Button 'Fermer' { Close-Result }; if ($r) { Add-Button 'Voir le détail' { Show-Detail } }; Add-Button 'Analyse complète' { Open-Tool } 'Main'
    }
    elseif ($warn.Count) {
        $t = "Aucun virus, $(Get-Plural $warn.Count 'élément') à vérifier"; $c = '#FBBF24'; $d = & $why $warn
        Add-Button 'Fermer' { Close-Result }; if ($script:Letter) { Add-Button 'Ouvrir la clé' { Open-Key } }; Add-Button 'Voir le détail' { Show-Detail } 'Main'
    }
    else {
        $t = 'Aucun risque détecté'; $c = '#CDEFE2'; $d = "$(Get-Plural $r.Fichiers 'fichier vérifié'), dont $(Get-Plural $r.Caches 'caché'). L'antivirus de Windows n'a détecté aucune menace."
        Add-Button 'Fermer' { Close-Result }; Add-Button 'Voir le détail' { Show-Detail }; if ($script:Letter) { Add-Button 'Ouvrir la clé' { Open-Key } 'Main' }
        $script:Left = 15; $closeTimer.Start()
    }
    $V.Ttl.Text = $t; $V.Ttl.Foreground = Get-Brush $c; $V.Card.BorderBrush = Get-Brush $c; $V.Txt.Text = $d
    if (-not $Apercu -and $k.Uid -and $r -and -not $r.Arrete -and -not $S.Light) { [void](Write-UsbSafe $SafeFile $k (Test-UsbClean $r)) }
}

# --- Travail en arrière-plan : lecture de la clé, puis analyse
function Start-Work([string]$code, $arg) {
    $rs = [RunspaceFactory]::CreateRunspace(); $rs.ApartmentState = 'STA'; $rs.Open(); $rs.SessionStateProxy.SetVariable('S', $S)
    $ps = [PowerShell]::Create(); $ps.Runspace = $rs
    [void]$ps.AddScript([IO.File]::ReadAllText((Join-Path $ScriptDir 'CleUsb.ps1'))).AddStatement().AddScript($code).AddArgument($arg)
    $script:Task = @{ PS = $ps; RS = $rs; H = $ps.BeginInvoke() }; $timer.Start()
}
$timer = New-Object System.Windows.Threading.DispatcherTimer; $timer.Interval = [TimeSpan]::FromMilliseconds(200)
$timer.Add_Tick({
    Update-Steps
    $t = $script:Task; if (-not $t -or -not $t.H.IsCompleted) { return }
    $timer.Stop(); $script:Task = $null; $res = $null; $err = ''
    try { $o = $t.PS.EndInvoke($t.H); if ($o.Count) { $res = $o[-1] } } catch { $err = $_.Exception.Message }
    try { $t.PS.Dispose(); $t.RS.Dispose() } catch {}
    if ($script:Reading) {
        $script:Reading = $false; $script:Keys = @($res.Cles | Where-Object { @($_.Parts).Count }); if ($script:Keys.Count) { Start-Next; return }
        Set-Busy $false; $V.Btns.Children.Clear(); $V.Ttl.Text = 'Appareil USB non analysé'; $V.Ttl.Foreground = Get-Brush '#FBBF24'
        $V.Txt.Text = 'Windows n''a trouvé aucune partition lisible : l''appareil a été retiré, ou il n''est pas formaté. L''onglet Clé USB du logiciel permet de le formater.'
        Add-Button 'Fermer' { $Win.Close() } 'Main'; return
    }
    Show-Result $res $err
})
function Start-Next {
    $script:Index++; if ($script:Index -ge $Keys.Count) { $Win.Close(); return }
    $k = $Keys[$script:Index]; $script:Letter = [string]@($k.Parts | Where-Object { $_.Lettre } | ForEach-Object { $_.Lettre })[0]; $script:Res = $null
    $V.Ttl.Text = $(if ($k.Externe) { 'Analyse du disque USB en cours' } else { 'Analyse de la clé USB en cours' }) + $(if ($Keys.Count -gt 1) { " ($($script:Index + 1) sur $($Keys.Count))" }); $V.Ttl.Foreground = Get-Brush '#EBEBEC'; $V.Card.BorderBrush = Get-Brush '#3F8F78'
    $V.Sub.Text = Get-KeyText $k; $V.Inf.Text = Get-KeyInfo $k; $V.Inf.Visibility = 'Visible'; $V.Btns.Children.Clear()
    if ($Apercu) { Show-Result ([pscustomobject]@{ Items = @(); Arrete = $false; Defender = 'sain'; Fichiers = 128; Caches = 2; Programmes = 0; NonSignes = 0; Duree = 12 }) ''; $V.Sub.Text = 'Exemple : aucune clé n''a été analysée.'; $V.Btns.Children.Clear(); Add-Button 'Fermer' { Close-Result } 'Main'; return }
    foreach ($n in 'Nb', 'NbCaches', 'SigN', 'SigT', 'Alertes', 'Pct') { $S[$n] = 0 }
    $S.Status = ''; $S.Etape = 1; $S.Cancel = $false
    # Plus de 100 Go de fichiers : l'antivirus en aurait pour des heures, il est laissé au choix
    $S.Light = [bool](($k.Parts | Where-Object { $_.FS } | ForEach-Object { $_.Taille - $_.Libre } | Measure-Object -Sum).Sum -gt 100GB)
    Set-Busy $true; Update-Steps
    Add-Button 'Arrêter l''analyse' { param($btn, $e) $S.Cancel = $true; $btn.IsEnabled = $false; $btn.Content = 'Arrêt en cours…' }
    Start-Work 'param($k) Invoke-UsbScan $k $S' $k
}
$Win.Add_Closing({ if ($script:Task) { $S.Cancel = $true; try { [void]$script:Task.H.AsyncWaitHandle.WaitOne(6000) } catch {} } })
$Win.Add_Loaded({
    if (-not $script:Reading) { Start-Next; return }
    # Clé tout juste branchée : la fenêtre s'affiche aussitôt, pendant que Windows prépare la clé
    $V.Ttl.Text = 'Appareil USB détecté'; $V.Sub.Text = 'Lecture des informations…'; $V.Inf.Visibility = 'Collapsed'; Update-Steps
    Add-Button 'Fermer' { $Win.Close() }
    Start-Work 'param($n) $end = (Get-Date).AddSeconds(20); $k = @()
        while ((Get-Date) -lt $end -and -not $S.Cancel) {
            $k = @(Get-UsbKeys @() | ForEach-Object { $_ } | Where-Object { $_.Num -eq $n })
            if ($k.Count -and @($k[0].Parts | Where-Object { $_.Lettre -and $_.FS }).Count) { break }
            Start-Sleep -Milliseconds 400
        }
        [pscustomobject]@{ Cles = $k }' ([int]$Disk)
})
[void]$Win.ShowDialog()
