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

$Keys = @()
if ($Apercu) {
    $Keys = @([pscustomobject]@{ Num = 99; Uid = ''; Nom = 'Clé USB d''exemple'; Taille = 32GB; Externe = $false; Parts = @([pscustomobject]@{ Lettre = 'X:'; Label = 'EXEMPLE'; FS = 'exFAT'; Taille = 32GB; Libre = 20GB; Reserve = $false }) })
} elseif ($Disk -match '^\d{1,4}$') {
    # Une seule vérification à la fois pour un même disque
    $first = $false; $lock = New-Object Threading.Mutex($true, "Local\DiagnosticPC_Cle_$Disk", [ref]$first); if (-not $first) { exit }
    # Windows met quelques secondes à préparer la clé
    $end = (Get-Date).AddSeconds(20)
    while ((Get-Date) -lt $end) {
        $Keys = @(Get-UsbKeys @() | ForEach-Object { $_ } | Where-Object { $_.Num -eq [int]$Disk })
        if ($Keys.Count -and @($Keys[0].Parts | Where-Object { $_.Lettre -and $_.FS }).Count) { break }
        Start-Sleep -Milliseconds 500
    }
} else {
    # Ouverture de session : les clés déjà branchées, sauf celles déjà sûres et inchangées
    $safe = Read-UsbSafe $SafeFile
    $Keys = @(Get-UsbKeys @() | ForEach-Object { $_ } | Where-Object { -not $_.Externe -and -not ($safe[[string]$_.Uid] -and $safe[[string]$_.Uid].Sig -eq (Get-UsbPrint $_)) })
}
$Keys = @($Keys | Where-Object { @($_.Parts).Count })
if (-not $Keys.Count -or (-not $Apercu -and (Test-Lock 'Global\DiagnosticPC_Usb'))) { exit }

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
      <Grid x:Name="BarBox" Height="6" Margin="0,16,0,0" Background="#202023"><Border x:Name="Bar" CornerRadius="3" HorizontalAlignment="Left" Width="0" Background="#3F8F78"/></Grid>
      <TextBlock x:Name="Txt" FontSize="13" Foreground="#B2B2B7" Margin="0,12,0,0" TextWrapping="Wrap" MaxHeight="230"/>
      <StackPanel x:Name="Btns" Orientation="Horizontal" HorizontalAlignment="Right" Margin="0,16,0,0"/>
    </StackPanel>
  </Border>
</Window>
'@
if ($light) { foreach ($k in $Day.Keys) { $x = $x.Replace($k, $Day[$k]) } }
$Win = [Windows.Markup.XamlReader]::Load([System.Xml.XmlReader]::Create((New-Object System.IO.StringReader $x)))
$V = @{}; foreach ($n in 'Card', 'Ttl', 'Sub', 'BarBox', 'Bar', 'Txt', 'Btns') { $V[$n] = $Win.FindName($n) }
try { $Win.Icon = [System.Windows.Media.Imaging.BitmapFrame]::Create((New-Object Uri (Join-Path $ScriptDir 'diagnostic.ico'))) } catch {}
# En bas à droite, sans prendre la main sur ce que la personne est en train de faire
$place = { $wa = [System.Windows.SystemParameters]::WorkArea; $Win.Left = $wa.Right - $Win.ActualWidth; $Win.Top = $wa.Bottom - $Win.ActualHeight }
$Win.Add_ContentRendered($place); $Win.Add_SizeChanged($place)

$S = [hashtable]::Synchronized(@{ Status = ''; Pct = 0; Cancel = $false; Light = $false })
$script:Task = $null; $script:Index = -1; $script:Left = 0; $script:Letter = ''
function Add-Button([string]$t, [scriptblock]$click, [string]$style = 'Btn') { $b = New-Object System.Windows.Controls.Button; $b.Style = $Win.FindResource($style); $b.Content = $t; $b.Add_Click($click); [void]$V.Btns.Children.Add($b) }
function Get-KeyText($k) { $p = @($k.Parts | Where-Object { $_.Lettre })[0]; $n = $(if ($p -and $p.Label) { $p.Label } else { $k.Nom }); return "$(if ($p) { $p.Lettre + '  ' })$n  ·  $(Format-UsbSize $k.Taille)" }
function Close-Result { $closeTimer.Stop(); Start-Next }
function Open-Key { $closeTimer.Stop(); if ($script:Letter) { Start-Process explorer.exe -ArgumentList "$($script:Letter)\" }; Start-Next }
function Open-Tool { $closeTimer.Stop(); Start-Process conhost.exe -ArgumentList ('--headless powershell.exe -NoProfile -WindowStyle Hidden -ExecutionPolicy Bypass -File "' + (Join-Path $ScriptDir 'Ouvrir.ps1') + '" -Page usbscan' + $(if ($script:Letter) { " -Drive $($script:Letter)" })); Start-Next }
function Invoke-Eject {
    $closeTimer.Stop()
    try { (New-Object -ComObject Shell.Application).Namespace(17).ParseName("$($script:Letter)\").InvokeVerb('Eject') } catch {}
    $V.Ttl.Text = 'Éjection demandée à Windows'; $V.Ttl.Foreground = Get-Brush '#EBEBEC'; $V.Btns.Children.Clear()
    $V.Txt.Text = 'Retire la clé quand Windows le confirme. Si elle apparaît toujours, débranche-la sans rien ouvrir.'
    Add-Button 'Fermer' { Close-Result }
}
# Le résultat sans risque se referme tout seul
$closeTimer = New-Object System.Windows.Threading.DispatcherTimer; $closeTimer.Interval = [TimeSpan]::FromSeconds(1)
$closeTimer.Add_Tick({ if ($Win.IsMouseOver) { $script:Left = 15; return }; $script:Left--; if ($script:Left -le 0) { Close-Result } })

function Show-Result($r, [string]$err) {
    $V.BarBox.Visibility = 'Collapsed'; $V.Btns.Children.Clear(); $k = $Keys[$script:Index]
    $crit = @($r.Items | Where-Object { $_.Niveau -eq 'Critique' }); $warn = @($r.Items | Where-Object { $_.Niveau -eq 'Attention' })
    $here = @([IO.DriveInfo]::GetDrives() | ForEach-Object { $_.Name.Substring(0, 2) }) -contains $script:Letter
    $why = { param($l) (@($l | Select-Object -First 3 | ForEach-Object { '•  ' + ($_.Nom -replace '[\u202A-\u202E\u2066-\u2069]', '') + "`n    " + (([string]$_.Pourquoi) -split "`n")[0] }) + $(if (@($l).Count -gt 3) { "… et $(@($l).Count - 3) de plus" })) -join "`n" }
    if ($script:Letter -and -not $here -and -not $Apercu) { $t = 'Clé débranchée'; $c = '#FBBF24'; $d = 'L''analyse n''a pas pu se terminer.'; Add-Button 'Fermer' { Close-Result } }
    elseif ($crit.Count) {
        $t = $(if ($crit.Count -gt 1) { "Danger : $($crit.Count) éléments dangereux" } else { 'Danger : 1 élément dangereux' }); $c = '#F87171'; $d = "N'ouvre rien sur cette clé.`n`n" + (& $why $crit)
        Add-Button 'Fermer' { Close-Result }; Add-Button 'Voir le détail' { Open-Tool }; if ($script:Letter) { Add-Button 'Éjecter la clé' { Invoke-Eject } 'Main' }
    }
    elseif (-not $r -or $r.Arrete -or $r.Defender -notin 'sain', 'menaces') {
        $t = 'Vérification incomplète'; $c = '#FBBF24'
        $d = $(if ($r.Arrete) { 'Tu as arrêté l''analyse avant la fin.' } elseif (-not $r) { 'L''analyse a échoué. ' + $err } elseif ($S.Light) { 'Ce disque est très rempli : ses fichiers ont été contrôlés, mais l''antivirus n''a pas tout relu. Lance l''analyse complète dans le logiciel si tu ne le connais pas.' } else { 'Les fichiers ont été contrôlés, mais l''antivirus de Windows n''a pas pu vérifier la clé.' })
        if ($warn.Count) { $d += "`n`n" + (& $why $warn) }
        Add-Button 'Fermer' { Close-Result }; if ($script:Letter) { Add-Button 'Ouvrir la clé' { Open-Key } }; Add-Button 'Analyse complète' { Open-Tool } 'Main'
    }
    elseif ($warn.Count) {
        $t = $(if ($warn.Count -gt 1) { "Aucun virus, mais $($warn.Count) éléments à vérifier" } else { 'Aucun virus, mais 1 élément à vérifier' }); $c = '#FBBF24'; $d = & $why $warn
        Add-Button 'Fermer' { Close-Result }; if ($script:Letter) { Add-Button 'Ouvrir la clé' { Open-Key } }; Add-Button 'Voir le détail' { Open-Tool } 'Main'
    }
    else {
        $t = 'Aucun risque trouvé'; $c = '#CDEFE2'; $d = "$($r.Fichiers) fichier$(if ($r.Fichiers -gt 1) { 's' }) vérifié$(if ($r.Fichiers -gt 1) { 's' }), dont $($r.Caches) caché$(if ($r.Caches -gt 1) { 's' }). L'antivirus de Windows n'a rien trouvé."
        Add-Button 'Fermer' { Close-Result }; if ($script:Letter) { Add-Button 'Ouvrir la clé' { Open-Key } 'Main' }
        $script:Left = 15; $closeTimer.Start()
    }
    $V.Ttl.Text = $t; $V.Ttl.Foreground = Get-Brush $c; $V.Card.BorderBrush = Get-Brush $c; $V.Txt.Text = $d
    if (-not $Apercu -and $k.Uid -and $r -and -not $r.Arrete -and -not $S.Light) { [void](Write-UsbSafe $SafeFile $k (Test-UsbClean $r)) }
}

$timer = New-Object System.Windows.Threading.DispatcherTimer; $timer.Interval = [TimeSpan]::FromMilliseconds(300)
$timer.Add_Tick({
    $V.Bar.Width = [math]::Max(0.0, $V.BarBox.ActualWidth * [int]$S.Pct / 100)
    $V.Txt.Text = "N'ouvre rien sur cette clé avant la fin.`n$((([string]$S.Status) -split "`n")[0])"
    $t = $script:Task; if (-not $t -or -not $t.H.IsCompleted) { return }
    $timer.Stop(); $script:Task = $null; $res = $null; $err = ''
    try { $o = $t.PS.EndInvoke($t.H); if ($o.Count) { $res = $o[-1] } } catch { $err = $_.Exception.Message }
    try { $t.PS.Dispose(); $t.RS.Dispose() } catch {}
    Show-Result $res $err
})
function Start-Next {
    $script:Index++; if ($script:Index -ge $Keys.Count) { $Win.Close(); return }
    $k = $Keys[$script:Index]; $script:Letter = [string]@($k.Parts | Where-Object { $_.Lettre } | ForEach-Object { $_.Lettre })[0]
    $V.Ttl.Text = $(if ($k.Externe) { 'Disque USB détecté : vérification…' } else { 'Clé USB détectée : vérification…' }); $V.Ttl.Foreground = Get-Brush '#EBEBEC'; $V.Card.BorderBrush = Get-Brush '#3F8F78'
    $V.Sub.Text = Get-KeyText $k; $V.BarBox.Visibility = 'Visible'; $V.Bar.Width = 0; $V.Txt.Text = 'N''ouvre rien sur cette clé avant la fin.'; $V.Btns.Children.Clear()
    if ($Apercu) { Show-Result ([pscustomobject]@{ Items = @(); Arrete = $false; Defender = 'sain'; Fichiers = 128; Caches = 2 }) ''; $V.Sub.Text = 'Ceci est un exemple : aucune clé n''a été analysée.'; $V.Btns.Children.Clear(); Add-Button 'Fermer' { Close-Result } 'Main'; return }
    Add-Button 'Arrêter l''analyse' { param($btn, $e) $S.Cancel = $true; $btn.IsEnabled = $false; $btn.Content = 'Arrêt en cours…' }
    $S.Status = 'Préparation…'; $S.Pct = 0; $S.Cancel = $false
    # Plus de 100 Go de fichiers : l'antivirus en aurait pour des heures, il est laissé au choix
    $S.Light = [bool](($k.Parts | Where-Object { $_.FS } | ForEach-Object { $_.Taille - $_.Libre } | Measure-Object -Sum).Sum -gt 100GB)
    $rs = [RunspaceFactory]::CreateRunspace(); $rs.ApartmentState = 'STA'; $rs.Open(); $rs.SessionStateProxy.SetVariable('S', $S)
    $ps = [PowerShell]::Create(); $ps.Runspace = $rs
    [void]$ps.AddScript([IO.File]::ReadAllText((Join-Path $ScriptDir 'CleUsb.ps1'))).AddStatement().AddScript('param($k) Invoke-UsbScan $k $S').AddArgument($k)
    $script:Task = @{ PS = $ps; RS = $rs; H = $ps.BeginInvoke() }; $timer.Start()
}
$Win.Add_Closing({ if ($script:Task) { $S.Cancel = $true; try { [void]$script:Task.H.AsyncWaitHandle.WaitOne(6000) } catch {} } })
$Win.Add_Loaded({ Start-Next })
[void]$Win.ShowDialog()
