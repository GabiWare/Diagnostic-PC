# =====================================================================
#  DIAGNOSTIC PC - fenêtre du logiciel
#  © GabiWare · Tous droits réservés
#
#  Ouverte à la main, en administrateur, par « Diagnostic PC.bat ».
#  Le bouton « Démarrer » lance le moteur d'analyse (Diagnostic.ps1) en
#  arrière-plan ; la fenêtre affiche l'avancée de chaque étape, le plan
#  d'action à cocher, puis les résultats.
# =====================================================================
param([string]$UsbDrive = '', [string]$Page = '', [string]$Drive = '', [int]$WaitPid = 0)

$ErrorActionPreference = 'Continue'
# Relance après une mise à jour : on attend que l'ancienne fenêtre soit fermée
if ($WaitPid) { try { Wait-Process -Id $WaitPid -Timeout 60 -ErrorAction Stop } catch {} }
Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase

$ScriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$Root      = Split-Path -Parent $ScriptDir
$Engine    = Join-Path $ScriptDir 'Diagnostic.ps1'
$Author    = 'GabiWare'
$Version = 'v6.01'

function Show-Message([string]$text, [string]$icon = 'Information', [string]$buttons = 'OK') {
    return [System.Windows.MessageBox]::Show($text, 'Diagnostic PC', $buttons, $icon)
}

# --- Droits administrateur obligatoires ---
$isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
if (-not $isAdmin) {
    [void](Show-Message "Le diagnostic a besoin des droits administrateur.`n`nDouble-cliquez sur « Diagnostic PC.bat » et répondez « Oui »." 'Warning')
    exit 1
}
# --- Une seule fenêtre à la fois ---
$created = $false
$AppLock = 'Global\DiagnosticPC_Fenetre'
$mutex = New-Object System.Threading.Mutex($true, $AppLock, [ref]$created)
$PageNames = 'open', 'diag', 'upd', 'apps', 'start', 'dup', 'disk', 'diskcheck', 'usb', 'usbscan', 'pc', 'users', 'rep', 'set'
if (-not $created) {
    # Déjà ouvert : la fenêtre existante passe devant, sur la page demandée
    try { $ev = [Threading.EventWaitHandle]::OpenExisting("${AppLock}_$(if ($PageNames -contains $Page) { $Page -replace '^(usb|disk)(scan|check)$', '$1' } else { 'open' })"); [void]$ev.Set(); $ev.Dispose() }
    catch { [void](Show-Message 'Le diagnostic est déjà ouvert.' 'Information') }
    exit 0
}
$PageEvents = @{}; foreach ($n in $PageNames) { $PageEvents[$n] = New-Object Threading.EventWaitHandle($false, 'AutoReset', "${AppLock}_$n") }

# =====================================================================
#  Apparence de la fenêtre (XAML)
# =====================================================================
[xml]$xaml = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="Diagnostic PC" Width="1240" Height="770" MinWidth="1100" MinHeight="660"
        WindowStartupLocation="CenterScreen" FontFamily="Segoe UI Variable Text, Segoe UI" FontSize="14"
        UseLayoutRounding="True" TextOptions.TextFormattingMode="Display">
  <Window.Resources>
    <LinearGradientBrush x:Key="Accent" StartPoint="0,0" EndPoint="0,1">
      <GradientStop Color="#7BF7C4" Offset="0"/>
      <GradientStop Color="#3ADDA8" Offset="1"/>
    </LinearGradientBrush>
    <!-- Fonds des boutons : dégradés anthracite et bleu ; rouge profond pour les boutons d'arrêt -->
    <LinearGradientBrush x:Key="BtnTeal" StartPoint="0,0" EndPoint="0,1">
      <GradientStop Color="#2B302E" Offset="0"/>
      <GradientStop Color="#1A6650" Offset="1"/>
    </LinearGradientBrush>
    <LinearGradientBrush x:Key="BtnFill" StartPoint="0,0" EndPoint="0,1"><GradientStop Color="#58EEAE" Offset="0"/><GradientStop Color="#22CBA1" Offset="1"/></LinearGradientBrush>
    <LinearGradientBrush x:Key="BtnGraphite" StartPoint="0,0" EndPoint="0,1">
      <GradientStop Color="#363639" Offset="0"/>
      <GradientStop Color="#28282E" Offset="1"/>
    </LinearGradientBrush>
    <LinearGradientBrush x:Key="BtnHelp" StartPoint="0,0" EndPoint="0,1"><GradientStop Color="#14785F" Offset="0"/><GradientStop Color="#C2408F" Offset="1"/></LinearGradientBrush>
    <LinearGradientBrush x:Key="BtnHelpOver" StartPoint="0,0" EndPoint="0,1"><GradientStop Color="#1FA380" Offset="0"/><GradientStop Color="#E254AC" Offset="1"/></LinearGradientBrush>
    <LinearGradientBrush x:Key="BtnRed" StartPoint="0,0" EndPoint="0,1">
      <GradientStop Color="#4A2A31" Offset="0"/>
      <GradientStop Color="#8F1D1D" Offset="1"/>
    </LinearGradientBrush>
    <!-- Fonds des cartes : mêmes dégradés que les boutons, en plus sombre ; LineFill : traits de séparation -->
    <LinearGradientBrush x:Key="FCard" StartPoint="0,0" EndPoint="0,1"><GradientStop Color="#2D2D30" Offset="0"/><GradientStop Color="#202022" Offset="1"/></LinearGradientBrush>
    <LinearGradientBrush x:Key="FPanel" StartPoint="0,0" EndPoint="0,1"><GradientStop Color="#272729" Offset="0"/><GradientStop Color="#1C1C1F" Offset="1"/></LinearGradientBrush>
    <LinearGradientBrush x:Key="FInfo" StartPoint="0,0" EndPoint="0,1"><GradientStop Color="#28282F" Offset="0"/><GradientStop Color="#273631" Offset="1"/></LinearGradientBrush>
    <LinearGradientBrush x:Key="FTeal" StartPoint="0,0" EndPoint="0,1"><GradientStop Color="#28282B" Offset="0"/><GradientStop Color="#263430" Offset="1"/></LinearGradientBrush>
    <LinearGradientBrush x:Key="FIcon" StartPoint="0,0" EndPoint="0,1"><GradientStop Color="#29292D" Offset="0"/><GradientStop Color="#2C4039" Offset="1"/></LinearGradientBrush>
    <LinearGradientBrush x:Key="FBad" StartPoint="0,0" EndPoint="0,1"><GradientStop Color="#33292F" Offset="0"/><GradientStop Color="#552429" Offset="1"/></LinearGradientBrush>
    <LinearGradientBrush x:Key="LineFill" StartPoint="0,0" EndPoint="1,0"><GradientStop Color="#3F8F78" Offset="0"/><GradientStop Color="#545458" Offset="0.45"/><GradientStop Color="#313134" Offset="1"/></LinearGradientBrush>
    <!-- Boutons : fond en dégradé, fin liseré, coins arrondis, plus lumineux au survol -->
    <Style x:Key="Primary" TargetType="Button">
      <Setter Property="Foreground" Value="#06231A"/>
      <Setter Property="FontWeight" Value="SemiBold"/>
      <Setter Property="Cursor" Value="Hand"/>
      <Setter Property="Padding" Value="22,0"/>
      <Setter Property="MinHeight" Value="38"/>
      <Setter Property="FocusVisualStyle" Value="{x:Null}"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="Button">
            <Grid x:Name="root">
              <Border x:Name="b" CornerRadius="12" Background="{StaticResource BtnFill}" BorderBrush="#7BF7C3" BorderThickness="1"/>
              <Border x:Name="fill" CornerRadius="12" Background="{StaticResource Accent}" Opacity="0"/>
              <ContentPresenter Margin="{TemplateBinding Padding}" HorizontalAlignment="Center" VerticalAlignment="Center" TextElement.Foreground="{TemplateBinding Foreground}"/>
            </Grid>
            <ControlTemplate.Triggers>
              <Trigger Property="IsMouseOver" Value="True">
                <Trigger.EnterActions><BeginStoryboard><Storyboard><DoubleAnimation Storyboard.TargetName="fill" Storyboard.TargetProperty="Opacity" To="1" Duration="0:0:0.14"/></Storyboard></BeginStoryboard></Trigger.EnterActions>
                <Trigger.ExitActions><BeginStoryboard><Storyboard><DoubleAnimation Storyboard.TargetName="fill" Storyboard.TargetProperty="Opacity" To="0" Duration="0:0:0.18"/></Storyboard></BeginStoryboard></Trigger.ExitActions>
                <Setter Property="Foreground" Value="#06231A"/>
              </Trigger>
              <Trigger Property="IsPressed" Value="True"><Setter TargetName="root" Property="Opacity" Value="0.86"/></Trigger>
              <Trigger Property="IsKeyboardFocused" Value="True"><Setter TargetName="b" Property="BorderBrush" Value="#7BF7C3"/><Setter TargetName="b" Property="BorderThickness" Value="1.5"/></Trigger>
              <Trigger Property="IsEnabled" Value="False"><Setter TargetName="root" Property="Opacity" Value="0.4"/></Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>
    <Style x:Key="Ghost" TargetType="Button">
      <Setter Property="Foreground" Value="#E1E1E5"/>
      <Setter Property="Cursor" Value="Hand"/>
      <Setter Property="Padding" Value="16,0"/>
      <Setter Property="MinHeight" Value="38"/>
      <Setter Property="FocusVisualStyle" Value="{x:Null}"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="Button">
            <Border x:Name="b" CornerRadius="12" Background="{StaticResource BtnGraphite}" BorderBrush="#616165" BorderThickness="1">
              <ContentPresenter Margin="{TemplateBinding Padding}" HorizontalAlignment="Center" VerticalAlignment="Center" TextElement.Foreground="{TemplateBinding Foreground}"/>
            </Border>
            <ControlTemplate.Triggers>
              <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="b" Property="Background" Value="{StaticResource BtnTeal}"/><Setter TargetName="b" Property="BorderBrush" Value="#3F8F78"/><Setter Property="Foreground" Value="#F4FBF8"/></Trigger>
              <Trigger Property="IsPressed" Value="True"><Setter TargetName="b" Property="Background" Value="#28282D"/></Trigger>
              <Trigger Property="IsKeyboardFocused" Value="True"><Setter TargetName="b" Property="BorderBrush" Value="#3ADDA7"/><Setter TargetName="b" Property="BorderThickness" Value="1.5"/></Trigger>
              <Trigger Property="IsEnabled" Value="False"><Setter TargetName="b" Property="Opacity" Value="0.45"/></Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>
    <LinearGradientBrush x:Key="DangerGrad" StartPoint="0,0" EndPoint="0,1">
      <GradientStop Color="#EF4444" Offset="0"/>
      <GradientStop Color="#DC2626" Offset="1"/>
    </LinearGradientBrush>
    <Style x:Key="DangerFill" TargetType="Button">
      <Setter Property="Foreground" Value="White"/>
      <Setter Property="FontWeight" Value="SemiBold"/>
      <Setter Property="Cursor" Value="Hand"/>
      <Setter Property="Padding" Value="22,0"/>
      <Setter Property="MinHeight" Value="38"/>
      <Setter Property="FocusVisualStyle" Value="{x:Null}"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="Button">
            <Grid x:Name="root">
              <Border x:Name="b" CornerRadius="12" Background="{StaticResource BtnRed}" BorderBrush="#F87171" BorderThickness="1.5"/>
              <Border x:Name="fill" CornerRadius="12" Background="#DC2626" Opacity="0"/>
              <ContentPresenter Margin="{TemplateBinding Padding}" HorizontalAlignment="Center" VerticalAlignment="Center" TextElement.Foreground="{TemplateBinding Foreground}"/>
            </Grid>
            <ControlTemplate.Triggers>
              <Trigger Property="IsMouseOver" Value="True">
                <Trigger.EnterActions><BeginStoryboard><Storyboard><DoubleAnimation Storyboard.TargetName="fill" Storyboard.TargetProperty="Opacity" To="1" Duration="0:0:0.14"/></Storyboard></BeginStoryboard></Trigger.EnterActions>
                <Trigger.ExitActions><BeginStoryboard><Storyboard><DoubleAnimation Storyboard.TargetName="fill" Storyboard.TargetProperty="Opacity" To="0" Duration="0:0:0.18"/></Storyboard></BeginStoryboard></Trigger.ExitActions>
                <Setter Property="Foreground" Value="White"/>
              </Trigger>
              <Trigger Property="IsPressed" Value="True"><Setter TargetName="root" Property="Opacity" Value="0.86"/></Trigger>
              <Trigger Property="IsKeyboardFocused" Value="True"><Setter TargetName="b" Property="BorderBrush" Value="#F87171"/><Setter TargetName="b" Property="BorderThickness" Value="1.5"/></Trigger>
              <Trigger Property="IsEnabled" Value="False"><Setter TargetName="root" Property="Opacity" Value="0.5"/></Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>
    <!-- Boutons « Arrêter » : fond rouge profond, contour clair, texte blanc bien lisible -->
    <Style x:Key="Danger" TargetType="Button">
      <Setter Property="Foreground" Value="White"/>
      <Setter Property="FontWeight" Value="SemiBold"/>
      <Setter Property="Cursor" Value="Hand"/>
      <Setter Property="Padding" Value="16,0"/>
      <Setter Property="MinHeight" Value="38"/>
      <Setter Property="FocusVisualStyle" Value="{x:Null}"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="Button">
            <Border x:Name="b" CornerRadius="12" Background="{StaticResource BtnRed}" BorderBrush="#F87171" BorderThickness="1.5">
              <ContentPresenter Margin="{TemplateBinding Padding}" HorizontalAlignment="Center" VerticalAlignment="Center" TextElement.Foreground="{TemplateBinding Foreground}"/>
            </Border>
            <ControlTemplate.Triggers>
              <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="b" Property="Background" Value="#DC2626"/><Setter TargetName="b" Property="BorderBrush" Value="#FCA5A5"/><Setter Property="Foreground" Value="White"/></Trigger>
              <Trigger Property="IsPressed" Value="True"><Setter TargetName="b" Property="Background" Value="#B91C1C"/></Trigger>
              <Trigger Property="IsKeyboardFocused" Value="True"><Setter TargetName="b" Property="BorderThickness" Value="2"/></Trigger>
              <Trigger Property="IsEnabled" Value="False"><Setter TargetName="b" Property="Background" Value="#3A2327"/><Setter TargetName="b" Property="BorderBrush" Value="#8A3B3B"/><Setter Property="Foreground" Value="#FCA5A5"/></Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>
    <!-- Bouton de secours bien visible (« Pas sur le même Wi-Fi ? ») : dégradé bleu vers rose -->
    <Style x:Key="Help" TargetType="Button">
      <Setter Property="Foreground" Value="White"/>
      <Setter Property="FontWeight" Value="SemiBold"/>
      <Setter Property="Cursor" Value="Hand"/>
      <Setter Property="Padding" Value="16,0"/>
      <Setter Property="MinHeight" Value="38"/>
      <Setter Property="FocusVisualStyle" Value="{x:Null}"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="Button">
            <Border x:Name="b" CornerRadius="12" Background="{StaticResource BtnHelp}" BorderBrush="#F9A8D4" BorderThickness="1.5">
              <ContentPresenter Margin="{TemplateBinding Padding}" HorizontalAlignment="Center" VerticalAlignment="Center" TextElement.Foreground="{TemplateBinding Foreground}"/>
            </Border>
            <ControlTemplate.Triggers>
              <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="b" Property="Background" Value="{StaticResource BtnHelpOver}"/><Setter TargetName="b" Property="BorderBrush" Value="#FBCFE8"/><Setter Property="Foreground" Value="White"/></Trigger>
              <Trigger Property="IsPressed" Value="True"><Setter TargetName="b" Property="Background" Value="#9D2F78"/></Trigger>
              <Trigger Property="IsKeyboardFocused" Value="True"><Setter TargetName="b" Property="BorderThickness" Value="2"/></Trigger>
              <Trigger Property="IsEnabled" Value="False"><Setter TargetName="b" Property="Background" Value="#3A2327"/><Setter TargetName="b" Property="BorderBrush" Value="#8A3B3B"/><Setter Property="Foreground" Value="#FBCFE8"/></Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>
    <!-- Grand bouton de la page d'accueil, sur fond sombre : contour lumineux fin, se remplit au survol -->
    <Style x:Key="Hero" TargetType="Button">
      <Setter Property="Foreground" Value="#06231A"/>
      <Setter Property="FontWeight" Value="SemiBold"/>
      <Setter Property="Cursor" Value="Hand"/>
      <Setter Property="FocusVisualStyle" Value="{x:Null}"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="Button">
            <Grid x:Name="root">
              <Border x:Name="b" CornerRadius="12" Background="{StaticResource BtnFill}" BorderBrush="#7BF7C3" BorderThickness="1">
                <Border.Effect><DropShadowEffect x:Name="glow" BlurRadius="18" ShadowDepth="0" Opacity="0.35" Color="#3ADDA7"/></Border.Effect>
              </Border>
              <Border x:Name="fill" CornerRadius="12" Background="{StaticResource Accent}" Opacity="0"/>
              <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center" TextElement.Foreground="{TemplateBinding Foreground}"/>
            </Grid>
            <ControlTemplate.Triggers>
              <Trigger Property="IsMouseOver" Value="True">
                <Trigger.EnterActions><BeginStoryboard><Storyboard><DoubleAnimation Storyboard.TargetName="fill" Storyboard.TargetProperty="Opacity" To="1" Duration="0:0:0.16"/></Storyboard></BeginStoryboard></Trigger.EnterActions>
                <Trigger.ExitActions><BeginStoryboard><Storyboard><DoubleAnimation Storyboard.TargetName="fill" Storyboard.TargetProperty="Opacity" To="0" Duration="0:0:0.2"/></Storyboard></BeginStoryboard></Trigger.ExitActions>
              </Trigger>
              <Trigger Property="IsPressed" Value="True"><Setter TargetName="root" Property="Opacity" Value="0.86"/></Trigger>
              <Trigger Property="IsKeyboardFocused" Value="True"><Setter TargetName="b" Property="BorderThickness" Value="1.5"/></Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>
    <!-- Icône en contour devant le nom de l'onglet (police d'icônes de Windows) -->
    <Style x:Key="TabIcon" TargetType="TextBlock">
      <Setter Property="FontFamily" Value="Segoe Fluent Icons, Segoe MDL2 Assets"/>
      <Setter Property="FontSize" Value="16"/>
      <Setter Property="Width" Value="22"/>
      <Setter Property="TextAlignment" Value="Center"/>
      <Setter Property="Margin" Value="0,0,12,0"/>
      <Setter Property="VerticalAlignment" Value="Center"/>
      <Setter Property="Opacity" Value="0.9"/>
    </Style>
    <!-- Onglets : colonne à gauche, texte clair sur le fond sombre, l'onglet ouvert est en bleu.
         Les icônes ont toutes la même largeur : les noms des onglets sont alignés les uns sous les autres. -->
    <Style x:Key="Tab" TargetType="RadioButton">
      <Setter Property="Foreground" Value="#E0FFFFFF"/>
      <Setter Property="FontSize" Value="14.5"/>
      <Setter Property="Cursor" Value="Hand"/>
      <Setter Property="GroupName" Value="Onglets"/>
      <Setter Property="FocusVisualStyle" Value="{x:Null}"/>
      <Setter Property="HorizontalAlignment" Value="Stretch"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="RadioButton">
            <Grid x:Name="g" Background="Transparent" Margin="0,0,0,2" MinHeight="{DynamicResource TabH}">
              <Border x:Name="bg" Background="{StaticResource BtnGraphite}" BorderBrush="#616165" BorderThickness="1" CornerRadius="12" Opacity="0"/>
              <ContentPresenter Margin="16,0,14,0" HorizontalAlignment="Left" VerticalAlignment="Center" TextElement.Foreground="{TemplateBinding Foreground}"/>
            </Grid>
            <ControlTemplate.Triggers>
              <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="bg" Property="Opacity" Value="1"/><Setter Property="Foreground" Value="#F9FBFA"/></Trigger>
              <Trigger Property="IsChecked" Value="True"><Setter TargetName="bg" Property="Opacity" Value="1"/><Setter TargetName="bg" Property="Background" Value="{StaticResource BtnTeal}"/><Setter TargetName="bg" Property="BorderBrush" Value="#3F8F78"/><Setter Property="Foreground" Value="#F4FBF8"/><Setter Property="FontWeight" Value="SemiBold"/></Trigger>
              <Trigger Property="IsKeyboardFocused" Value="True"><Setter TargetName="bg" Property="Opacity" Value="1"/></Trigger>
              <Trigger Property="IsEnabled" Value="False"><Setter TargetName="g" Property="Opacity" Value="0.35"/><Setter Property="Cursor" Value="Arrow"/></Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>
    <!-- Carte du logo, en haut du menu -->
    <Style x:Key="LogoCard" TargetType="Button">
      <Setter Property="Cursor" Value="Hand"/>
      <Setter Property="Height" Value="60"/>
      <Setter Property="FocusVisualStyle" Value="{x:Null}"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="Button">
            <Border x:Name="b" CornerRadius="20" Background="{StaticResource FPanel}" BorderBrush="#545458" BorderThickness="1" Padding="10,0">
              <ContentPresenter HorizontalAlignment="Left" VerticalAlignment="Center"/>
            </Border>
            <ControlTemplate.Triggers>
              <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="b" Property="BorderBrush" Value="#7BF7C3"/><Setter TargetName="b" Property="Background" Value="{StaticResource FTeal}"/></Trigger>
              <Trigger Property="IsKeyboardFocused" Value="True"><Setter TargetName="b" Property="BorderBrush" Value="#7BF7C3"/></Trigger>
              <Trigger Property="IsPressed" Value="True"><Setter TargetName="b" Property="Opacity" Value="0.85"/></Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>
    <!-- Titre d'un groupe d'onglets -->
    <Style x:Key="TabGroup" TargetType="TextBlock">
      <Setter Property="FontSize" Value="12"/>
      <Setter Property="FontWeight" Value="SemiBold"/>
      <Setter Property="Foreground" Value="#99FFFFFF"/>
      <Setter Property="Margin" Value="12,9,0,4"/>
    </Style>
    <!-- Paramètres : engrenage dans l'encart du PC -->
    <Style x:Key="TabGear" TargetType="RadioButton">
      <Setter Property="Foreground" Value="#CBCBD0"/>
      <Setter Property="Cursor" Value="Hand"/>
      <Setter Property="GroupName" Value="Onglets"/>
      <Setter Property="FocusVisualStyle" Value="{x:Null}"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="RadioButton">
            <Border x:Name="b" CornerRadius="12" Width="38" Height="38" Background="Transparent" BorderBrush="#616165" BorderThickness="1">
              <TextBlock Text="&#xE713;" FontFamily="Segoe Fluent Icons, Segoe MDL2 Assets" FontSize="18" HorizontalAlignment="Center" VerticalAlignment="Center" Foreground="{TemplateBinding Foreground}"/>
            </Border>
            <ControlTemplate.Triggers>
              <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="b" Property="BorderBrush" Value="#3F8F78"/><Setter Property="Foreground" Value="#B5CEC5"/></Trigger>
              <Trigger Property="IsKeyboardFocused" Value="True"><Setter TargetName="b" Property="BorderBrush" Value="#3F8F78"/></Trigger>
              <Trigger Property="IsChecked" Value="True"><Setter TargetName="b" Property="Background" Value="{StaticResource BtnTeal}"/><Setter TargetName="b" Property="BorderBrush" Value="#3F8F78"/><Setter Property="Foreground" Value="#F4FBF8"/></Trigger>
              <Trigger Property="IsEnabled" Value="False"><Setter TargetName="b" Property="Opacity" Value="0.35"/></Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>
    <!-- Sélecteur à deux positions (ex. : Désinstaller | Tâches planifiées) -->
    <Style x:Key="Seg" TargetType="RadioButton">
      <Setter Property="Foreground" Value="#CBCBD0"/>
      <Setter Property="FontSize" Value="13.5"/>
      <Setter Property="Cursor" Value="Hand"/>
      <Setter Property="FocusVisualStyle" Value="{x:Null}"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="RadioButton">
            <Border x:Name="b" CornerRadius="12" Background="{StaticResource BtnGraphite}" BorderBrush="#616165" BorderThickness="1" Padding="16,0" MinHeight="38">
              <ContentPresenter VerticalAlignment="Center" HorizontalAlignment="Center" TextElement.Foreground="{TemplateBinding Foreground}"/>
            </Border>
            <ControlTemplate.Triggers>
              <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="b" Property="BorderBrush" Value="#3F8F78"/><Setter Property="Foreground" Value="#F3FAF7"/></Trigger>
              <Trigger Property="IsChecked" Value="True"><Setter TargetName="b" Property="Background" Value="{StaticResource BtnTeal}"/><Setter TargetName="b" Property="BorderBrush" Value="#3F8F78"/><Setter Property="Foreground" Value="#F4FBF8"/><Setter Property="FontWeight" Value="SemiBold"/></Trigger>
              <Trigger Property="IsEnabled" Value="False"><Setter TargetName="b" Property="Opacity" Value="0.5"/></Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>
    <!-- Interrupteur Activé / Désactivé -->
    <Style x:Key="Switch" TargetType="ToggleButton">
      <Setter Property="Cursor" Value="Hand"/>
      <Setter Property="FocusVisualStyle" Value="{x:Null}"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="ToggleButton">
            <StackPanel Orientation="Horizontal" Background="Transparent">
              <Border x:Name="track" Width="42" Height="22" CornerRadius="11" Background="{StaticResource BtnGraphite}" BorderBrush="#616165" BorderThickness="1" VerticalAlignment="Center">
                <Border x:Name="knob" Width="14" Height="14" CornerRadius="7" Background="#A3A3A8" HorizontalAlignment="Left" Margin="3,0,0,0"/>
              </Border>
              <TextBlock x:Name="lbl" Text="Non" FontSize="12.5" Foreground="#A3A3A8" VerticalAlignment="Center" Margin="10,0,0,0" Width="66"/>
            </StackPanel>
            <ControlTemplate.Triggers>
              <Trigger Property="IsChecked" Value="True">
                <Setter TargetName="track" Property="Background" Value="{StaticResource BtnTeal}"/><Setter TargetName="track" Property="BorderBrush" Value="#3F8F78"/><Setter TargetName="knob" Property="Background" Value="#FFFFFF"/>
                <Setter TargetName="knob" Property="HorizontalAlignment" Value="Right"/>
                <Setter TargetName="knob" Property="Margin" Value="0,0,3,0"/>
                <Setter TargetName="lbl" Property="Text" Value="Oui"/>
                <Setter TargetName="lbl" Property="Foreground" Value="#CDEFE2"/>
              </Trigger>
              <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="track" Property="Opacity" Value="0.85"/></Trigger>
              <Trigger Property="IsEnabled" Value="False"><Setter TargetName="track" Property="Opacity" Value="0.45"/><Setter Property="Cursor" Value="Arrow"/></Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>
    <!-- Barres de progression : piste douce, remplissage en dégradé du thème, reflet animé pendant l'étape en cours -->
    <Style TargetType="ProgressBar">
      <Setter Property="Height" Value="8"/>
      <Setter Property="Foreground" Value="#3ADDA7"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="ProgressBar">
            <Grid>
              <Border x:Name="PART_Track" CornerRadius="4" Background="#343436"/>
              <Border x:Name="PART_Indicator" CornerRadius="4" HorizontalAlignment="Left" Background="{TemplateBinding Foreground}" ClipToBounds="True">
                <Grid>
                  <Border CornerRadius="2" Margin="3,1,3,0" Height="3" VerticalAlignment="Top" Background="#55FFFFFF"/>
                  <Border x:Name="Shine" CornerRadius="4" Visibility="Collapsed">
                    <Border.Background>
                      <LinearGradientBrush StartPoint="0,0" EndPoint="1,0">
                        <LinearGradientBrush.RelativeTransform><TranslateTransform X="-1"/></LinearGradientBrush.RelativeTransform>
                        <GradientStop Color="#00FFFFFF" Offset="0.25"/>
                        <GradientStop Color="#77FFFFFF" Offset="0.5"/>
                        <GradientStop Color="#00FFFFFF" Offset="0.75"/>
                      </LinearGradientBrush>
                    </Border.Background>
                  </Border>
                </Grid>
              </Border>
            </Grid>
            <ControlTemplate.Triggers>
              <!-- Le reflet n'est animé que sur la barre en cours : une animation sans fin fait redessiner toute la fenêtre en continu -->
              <Trigger Property="Tag" Value="run">
                <Setter TargetName="Shine" Property="Visibility" Value="Visible"/>
                <Trigger.EnterActions>
                  <BeginStoryboard x:Name="ShineSb">
                    <Storyboard RepeatBehavior="Forever">
                      <DoubleAnimation Storyboard.TargetName="Shine" Storyboard.TargetProperty="(Border.Background).(Brush.RelativeTransform).(TranslateTransform.X)" From="-1" To="1" Duration="0:0:1.6"/>
                    </Storyboard>
                  </BeginStoryboard>
                </Trigger.EnterActions>
                <Trigger.ExitActions>
                  <StopStoryboard BeginStoryboardName="ShineSb"/>
                </Trigger.ExitActions>
              </Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>
    <!-- Barres de défilement fines, au thème -->
    <Style x:Key="ScrollThumb" TargetType="Thumb">
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="Thumb">
            <Border x:Name="t" CornerRadius="4" Background="#59595C"/>
            <ControlTemplate.Triggers>
              <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="t" Property="Background" Value="#3ADDA7"/></Trigger>
              <Trigger Property="IsDragging" Value="True"><Setter TargetName="t" Property="Background" Value="#7BF7C3"/></Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>
    <Style x:Key="ScrollPage" TargetType="RepeatButton">
      <Setter Property="Focusable" Value="False"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="RepeatButton"><Border Background="Transparent"/></ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>
    <Style TargetType="ScrollBar">
      <Setter Property="Width" Value="10"/>
      <Setter Property="MinWidth" Value="10"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="ScrollBar">
            <Border CornerRadius="4" Background="Transparent" Margin="2,0,0,0">
              <Track x:Name="PART_Track" IsDirectionReversed="True">
                <Track.DecreaseRepeatButton><RepeatButton Style="{StaticResource ScrollPage}" Command="ScrollBar.PageUpCommand"/></Track.DecreaseRepeatButton>
                <Track.IncreaseRepeatButton><RepeatButton Style="{StaticResource ScrollPage}" Command="ScrollBar.PageDownCommand"/></Track.IncreaseRepeatButton>
                <Track.Thumb><Thumb Style="{StaticResource ScrollThumb}" Margin="1,2"/></Track.Thumb>
              </Track>
            </Border>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
      <Style.Triggers>
        <Trigger Property="Orientation" Value="Horizontal">
          <Setter Property="Width" Value="Auto"/>
          <Setter Property="MinWidth" Value="0"/>
          <Setter Property="Height" Value="8"/>
          <Setter Property="MinHeight" Value="10"/>
          <Setter Property="Template">
            <Setter.Value>
              <ControlTemplate TargetType="ScrollBar">
                <Border CornerRadius="4" Background="Transparent" Margin="0,2,0,0">
                  <Track x:Name="PART_Track" IsDirectionReversed="False">
                    <Track.DecreaseRepeatButton><RepeatButton Style="{StaticResource ScrollPage}" Command="ScrollBar.PageLeftCommand"/></Track.DecreaseRepeatButton>
                    <Track.IncreaseRepeatButton><RepeatButton Style="{StaticResource ScrollPage}" Command="ScrollBar.PageRightCommand"/></Track.IncreaseRepeatButton>
                    <Track.Thumb><Thumb Style="{StaticResource ScrollThumb}" Margin="2,1"/></Track.Thumb>
                  </Track>
                </Border>
              </ControlTemplate>
            </Setter.Value>
          </Setter>
        </Trigger>
      </Style.Triggers>
    </Style>
    <!-- Thème sombre : champs de saisie, cases à cocher, sections dépliables, tableaux, infobulles -->
    <Style TargetType="TextBox">
      <Setter Property="Background" Value="#1E1E1F"/>
      <Setter Property="Foreground" Value="#EBEBEC"/>
      <Setter Property="BorderBrush" Value="#404044"/>
      <Setter Property="CaretBrush" Value="#EBEBEC"/>
      <Setter Property="SelectionBrush" Value="#3ADDA7"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="TextBox">
            <Border x:Name="b" CornerRadius="12" Background="{TemplateBinding Background}" BorderBrush="{TemplateBinding BorderBrush}" BorderThickness="1">
              <ScrollViewer x:Name="PART_ContentHost" Margin="{TemplateBinding Padding}" VerticalAlignment="{TemplateBinding VerticalContentAlignment}"/>
            </Border>
            <ControlTemplate.Triggers>
              <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="b" Property="BorderBrush" Value="#656568"/></Trigger>
              <Trigger Property="IsKeyboardFocused" Value="True"><Setter TargetName="b" Property="BorderBrush" Value="#3ADDA7"/></Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>
    <Style TargetType="PasswordBox">
      <Setter Property="Background" Value="#1E1E1F"/>
      <Setter Property="Foreground" Value="#EBEBEC"/>
      <Setter Property="CaretBrush" Value="#EBEBEC"/>
      <Setter Property="SelectionBrush" Value="#3ADDA7"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="PasswordBox">
            <Border x:Name="b" CornerRadius="12" Background="{TemplateBinding Background}" BorderBrush="#404044" BorderThickness="1">
              <ScrollViewer x:Name="PART_ContentHost" Margin="{TemplateBinding Padding}"/>
            </Border>
            <ControlTemplate.Triggers>
              <Trigger Property="IsKeyboardFocused" Value="True"><Setter TargetName="b" Property="BorderBrush" Value="#3ADDA7"/></Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>
    <Style TargetType="CheckBox">
      <Setter Property="Foreground" Value="#CBCBD0"/>
      <Setter Property="Cursor" Value="Hand"/>
      <Setter Property="FocusVisualStyle" Value="{x:Null}"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="CheckBox">
            <StackPanel Orientation="Horizontal" Background="Transparent">
              <Border x:Name="box" Width="18" Height="18" CornerRadius="6" Background="#1E1E1F" BorderBrush="#656568" BorderThickness="1.2" VerticalAlignment="Center">
                <Path x:Name="tick" Data="M 3.5,8.5 L 7,12 L 13.5,4.5" Stroke="#06231A" StrokeThickness="2.2" StrokeStartLineCap="Round" StrokeEndLineCap="Round" StrokeLineJoin="Round" Visibility="Collapsed"/>
              </Border>
              <ContentPresenter x:Name="cp" Margin="9,0,0,0" VerticalAlignment="Center" TextElement.Foreground="{TemplateBinding Foreground}"/>
            </StackPanel>
            <ControlTemplate.Triggers>
              <Trigger Property="Content" Value="{x:Null}"><Setter TargetName="cp" Property="Margin" Value="0"/></Trigger>
              <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="box" Property="BorderBrush" Value="#7BF7C3"/></Trigger>
              <Trigger Property="IsChecked" Value="True"><Setter TargetName="box" Property="Background" Value="{StaticResource Accent}"/><Setter TargetName="box" Property="BorderBrush" Value="#3ADDA7"/><Setter TargetName="tick" Property="Visibility" Value="Visible"/></Trigger>
              <Trigger Property="IsEnabled" Value="False"><Setter Property="Opacity" Value="0.45"/></Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>
    <Style TargetType="Expander">
      <Setter Property="Foreground" Value="#CBCBD0"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="Expander">
            <Border CornerRadius="12" Background="{TemplateBinding Background}" BorderBrush="{TemplateBinding BorderBrush}" BorderThickness="{TemplateBinding BorderThickness}">
              <DockPanel>
                <ToggleButton DockPanel.Dock="Top" IsChecked="{Binding IsExpanded, Mode=TwoWay, RelativeSource={RelativeSource TemplatedParent}}" Cursor="Hand" Focusable="False">
                  <ToggleButton.Template>
                    <ControlTemplate TargetType="ToggleButton">
                      <Border x:Name="hb" CornerRadius="12" Background="Transparent" Padding="{Binding Padding, RelativeSource={RelativeSource AncestorType=Expander}}">
                        <DockPanel>
                          <TextBlock x:Name="chev" DockPanel.Dock="Left" Text="&#xE76C;" FontFamily="Segoe Fluent Icons, Segoe MDL2 Assets" FontSize="11" Foreground="#F0F4F2" VerticalAlignment="Center" Margin="0,0,10,0" RenderTransformOrigin="0.5,0.5">
                            <TextBlock.RenderTransform><RotateTransform x:Name="rot" Angle="0"/></TextBlock.RenderTransform>
                          </TextBlock>
                          <ContentPresenter ContentSource="Content" VerticalAlignment="Center"/>
                        </DockPanel>
                      </Border>
                      <ControlTemplate.Triggers>
                        <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="hb" Property="Background" Value="#0DFFFFFF"/></Trigger>
                        <Trigger Property="IsChecked" Value="True"><Setter TargetName="chev" Property="RenderTransform"><Setter.Value><RotateTransform Angle="90"/></Setter.Value></Setter></Trigger>
                      </ControlTemplate.Triggers>
                    </ControlTemplate>
                  </ToggleButton.Template>
                  <ContentPresenter ContentSource="Header" Content="{Binding Header, RelativeSource={RelativeSource AncestorType=Expander}}" TextElement.Foreground="{Binding Foreground, RelativeSource={RelativeSource AncestorType=Expander}}"/>
                </ToggleButton>
                <ContentPresenter x:Name="body" Visibility="Collapsed"/>
              </DockPanel>
            </Border>
            <ControlTemplate.Triggers>
              <Trigger Property="IsExpanded" Value="True"><Setter TargetName="body" Property="Visibility" Value="Visible"/></Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>
    <Style x:Key="Page" TargetType="ScrollViewer">
      <Setter Property="VerticalScrollBarVisibility" Value="Auto"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="ScrollViewer">
            <Grid>
              <ScrollContentPresenter x:Name="PART_ScrollContentPresenter" CanContentScroll="{TemplateBinding CanContentScroll}"/>
              <ScrollBar x:Name="PART_VerticalScrollBar" HorizontalAlignment="Right" Margin="0,0,-18,0" Maximum="{TemplateBinding ScrollableHeight}" ViewportSize="{TemplateBinding ViewportHeight}"
                         Value="{Binding VerticalOffset, Mode=OneWay, RelativeSource={RelativeSource TemplatedParent}}" Visibility="{TemplateBinding ComputedVerticalScrollBarVisibility}"/>
            </Grid>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>
    <Style TargetType="DataGridColumnHeader">
      <Setter Property="Background" Value="#323235"/>
      <Setter Property="Foreground" Value="#CBCBD0"/>
      <Setter Property="FontWeight" Value="SemiBold"/>
      <Setter Property="Padding" Value="8,5"/>
      <Setter Property="BorderBrush" Value="#39393B"/>
      <Setter Property="BorderThickness" Value="0,0,1,1"/>
    </Style>
    <Style TargetType="DataGridCell">
      <Setter Property="BorderThickness" Value="0"/>
      <Setter Property="Padding" Value="6,3"/>
      <Style.Triggers>
        <Trigger Property="IsSelected" Value="True"><Setter Property="Background" Value="#2C3834"/><Setter Property="Foreground" Value="#EBEBEC"/></Trigger>
      </Style.Triggers>
    </Style>
    <Style TargetType="ToolTip">
      <Setter Property="Background" Value="#1E1E1F"/>
      <Setter Property="Foreground" Value="#EBEBEC"/>
      <Setter Property="BorderBrush" Value="#404044"/>
    </Style>
  </Window.Resources>
  <Window.Background>
    <LinearGradientBrush StartPoint="0,0" EndPoint="0,1"><GradientStop Color="#222225" Offset="0"/><GradientStop Color="#0D0D0F" Offset="1"/></LinearGradientBrush>
  </Window.Background>

  <Grid>
    <Grid.RowDefinitions>
      <RowDefinition Height="Auto"/>
      <RowDefinition Height="*"/>
      <RowDefinition Height="Auto"/>
    </Grid.RowDefinitions>

    <Grid.ColumnDefinitions>
      <ColumnDefinition Width="Auto"/>
      <ColumnDefinition Width="*"/>
    </Grid.ColumnDefinitions>

    <!-- Menu latéral : panneau sombre détaché, logo en haut, encart « Ce PC » en bas -->
    <DockPanel x:Name="SideBar" Grid.Column="0" Grid.RowSpan="2" Width="236" Margin="16,16,0,4">
    <!-- Logo : une carte à part, un clic ramène à la page d'accueil -->
    <Button x:Name="HdrLeft" DockPanel.Dock="Top" Style="{StaticResource LogoCard}" ToolTip="Revenir à la page d'accueil" AutomationProperties.Name="Page d'accueil" Margin="0,0,0,16">
      <StackPanel Orientation="Horizontal">
        <Image x:Name="HdrIcon" Width="46" Height="46" Margin="0,0,8,0" RenderOptions.BitmapScalingMode="HighQuality"/>
        <StackPanel VerticalAlignment="Center">
          <TextBlock Text="Diagnostic PC" Foreground="#F9FBFA" FontSize="17" FontWeight="SemiBold"/>
          <TextBlock Text="État de santé du PC" Foreground="#B5CEC5" FontSize="12" Margin="0,1,0,0"/>
        </StackPanel>
      </StackPanel>
    </Button>
    <Border CornerRadius="20" BorderBrush="#545458" BorderThickness="1">
      <Border.Background>
        <LinearGradientBrush StartPoint="0,0" EndPoint="0.4,1">
          <GradientStop Color="#1A1A1C" Offset="0"/>
          <GradientStop Color="#1C1C20" Offset="1"/>
        </LinearGradientBrush>
      </Border.Background>
      <Border.Effect><DropShadowEffect BlurRadius="26" ShadowDepth="4" Direction="270" Opacity="0.16" Color="#000000"/></Border.Effect>
      <DockPanel Margin="14,10,14,14">
        <Border DockPanel.Dock="Bottom" CornerRadius="12" Background="{StaticResource BtnGraphite}" BorderBrush="#616165" BorderThickness="1" Padding="14,10,10,10" Margin="0,8,0,0">
          <DockPanel>
            <RadioButton x:Name="TabSet" DockPanel.Dock="Right" Style="{StaticResource TabGear}" Tag="set" ToolTip="Paramètres" AutomationProperties.Name="Paramètres" VerticalAlignment="Center" Margin="10,0,0,0"/>
            <StackPanel VerticalAlignment="Center">
              <TextBlock Text="Ce PC" FontSize="12" FontWeight="SemiBold" Foreground="#99FFFFFF"/>
              <TextBlock x:Name="SideMachine" FontSize="13.5" FontWeight="SemiBold" Foreground="#F9FBFA" Margin="0,3,0,0" TextTrimming="CharacterEllipsis"/>
            </StackPanel>
          </DockPanel>
        </Border>
        <ScrollViewer x:Name="TabScroll" VerticalScrollBarVisibility="Hidden" Focusable="False">
        <StackPanel x:Name="TabBar">
          <RadioButton x:Name="TabNews" Style="{StaticResource Tab}" Tag="news" Visibility="Collapsed"><StackPanel Orientation="Horizontal"><TextBlock Style="{StaticResource TabIcon}" Text="&#xE789;"/><TextBlock Text="Nouveautés" VerticalAlignment="Center"/></StackPanel></RadioButton>
          <TextBlock Text="Santé" Style="{StaticResource TabGroup}"/>
          <RadioButton x:Name="TabDiag" Style="{StaticResource Tab}" Tag="diag" IsChecked="True"><StackPanel Orientation="Horizontal"><TextBlock Style="{StaticResource TabIcon}" Text="&#xE9D9;"/><TextBlock Text="Diagnostic" VerticalAlignment="Center"/></StackPanel></RadioButton>
          <RadioButton x:Name="TabRep" Style="{StaticResource Tab}" Tag="rep"><StackPanel Orientation="Horizontal"><TextBlock Style="{StaticResource TabIcon}" Text="&#xE9F9;"/><TextBlock Text="Rapports" VerticalAlignment="Center"/></StackPanel></RadioButton>
          <TextBlock Text="Logiciels" Style="{StaticResource TabGroup}"/>
          <RadioButton x:Name="TabUpd" Style="{StaticResource Tab}" Tag="upd"><StackPanel Orientation="Horizontal"><TextBlock Style="{StaticResource TabIcon}" Text="&#xE895;"/><TextBlock Text="Mises à jour" VerticalAlignment="Center"/></StackPanel></RadioButton>
          <RadioButton x:Name="TabApps" Style="{StaticResource Tab}" Tag="apps"><StackPanel Orientation="Horizontal"><TextBlock Style="{StaticResource TabIcon}" Text="&#xE71D;"/><TextBlock Text="Applications" VerticalAlignment="Center"/></StackPanel></RadioButton>
          <RadioButton x:Name="TabStart" Style="{StaticResource Tab}" Tag="start"><StackPanel Orientation="Horizontal"><TextBlock Style="{StaticResource TabIcon}" Text="&#xE7E8;"/><TextBlock Text="Démarrage" VerticalAlignment="Center"/></StackPanel></RadioButton>
          <TextBlock Text="Stockage" Style="{StaticResource TabGroup}"/>
          <RadioButton x:Name="TabDisk" Style="{StaticResource Tab}" Tag="disk"><StackPanel Orientation="Horizontal"><TextBlock Style="{StaticResource TabIcon}" Text="&#xEDA2;"/><TextBlock Text="Disques" VerticalAlignment="Center"/></StackPanel></RadioButton>
          <RadioButton x:Name="TabUsb" Style="{StaticResource Tab}" Tag="usb"><StackPanel Orientation="Horizontal"><TextBlock Style="{StaticResource TabIcon}" Text="&#xE88E;"/><TextBlock Text="Clé USB" VerticalAlignment="Center"/></StackPanel></RadioButton>
          <RadioButton x:Name="TabDup" Style="{StaticResource Tab}" Tag="dup"><StackPanel Orientation="Horizontal"><TextBlock Style="{StaticResource TabIcon}" Text="&#xE8C8;"/><TextBlock Text="Doublons" VerticalAlignment="Center"/></StackPanel></RadioButton>
          <TextBlock Text="Ordinateur" Style="{StaticResource TabGroup}"/>
          <RadioButton x:Name="TabPc" Style="{StaticResource Tab}" Tag="pc"><StackPanel Orientation="Horizontal"><TextBlock Style="{StaticResource TabIcon}" Text="&#xE7F4;"/><TextBlock Text="Fiche du PC" VerticalAlignment="Center"/></StackPanel></RadioButton>
          <RadioButton x:Name="TabUsers" Style="{StaticResource Tab}" Tag="users"><StackPanel Orientation="Horizontal"><TextBlock Style="{StaticResource TabIcon}" Text="&#xE716;"/><TextBlock Text="Comptes" VerticalAlignment="Center"/></StackPanel></RadioButton>
        </StackPanel>
        </ScrollViewer>
      </DockPanel>
    </Border>
    </DockPanel>

    <!-- En-tête : barre avec le titre de la page, l'état à droite -->
    <Border Grid.Row="0" Grid.Column="1" Margin="16,16,16,0" CornerRadius="20" BorderBrush="#545458" BorderThickness="1" Height="60" Padding="24,0,14,0">
      <Border.Background><LinearGradientBrush StartPoint="0,0" EndPoint="1,0"><GradientStop Color="#2E2E30" Offset="0"/><GradientStop Color="#232326" Offset="1"/></LinearGradientBrush></Border.Background>
      <Grid>
        <StackPanel Orientation="Horizontal" VerticalAlignment="Center">
          <Border Width="3" Height="18" CornerRadius="1.5" Background="#F0F4F2" VerticalAlignment="Center" Margin="0,0,12,0"/>
          <TextBlock x:Name="PageTitle" Text="Diagnostic" FontSize="17" FontWeight="SemiBold" FontFamily="Segoe UI Variable Text, Segoe UI" Foreground="#EBEBEC" VerticalAlignment="Center"/>
        </StackPanel>
        <StackPanel Orientation="Horizontal" HorizontalAlignment="Right" VerticalAlignment="Center">
          <!-- Date et heure du PC, toujours visibles -->
          <StackPanel x:Name="ClockBox" Orientation="Horizontal" VerticalAlignment="Center" Margin="0,0,18,0">
            <TextBlock Text="&#xE787;" FontFamily="Segoe Fluent Icons, Segoe MDL2 Assets" FontSize="15" Foreground="#F0F4F2" VerticalAlignment="Center" Margin="0,0,10,0"/>
            <TextBlock x:Name="ClockDate" FontSize="13" Foreground="#B2B2B7" VerticalAlignment="Center"/>
            <Border Width="1" Height="16" Background="#3D3D40" Margin="12,0" VerticalAlignment="Center"/>
            <TextBlock x:Name="ClockTime" FontSize="15" FontWeight="SemiBold" Foreground="#EBEBEC" VerticalAlignment="Center"/>
          </StackPanel>
          <Button x:Name="BtnNewVer" Style="{StaticResource Primary}" Content="Nouvelle version" FontSize="12.5" MinHeight="31" Padding="12,0" Margin="0,0,14,0" VerticalAlignment="Center" Visibility="Collapsed"/>
          <Border x:Name="HdrRight" VerticalAlignment="Center" CornerRadius="12" BorderBrush="#545458" BorderThickness="1" Padding="12,6" Margin="0,0,0,0">
            <StackPanel Orientation="Horizontal">
              <Border Width="7" Height="7" CornerRadius="4" Background="#3ADDA7" VerticalAlignment="Center" Margin="0,0,9,0"/>
              <TextBlock x:Name="HdrRightText" Foreground="#B2B2B7" FontSize="12.5" VerticalAlignment="Center"/>
            </StackPanel>
          </Border>
          <StackPanel x:Name="StopPanel" Orientation="Horizontal" VerticalAlignment="Center" Visibility="Collapsed">
            <TextBlock x:Name="StopInfo" Foreground="#F87171" FontSize="12.5" VerticalAlignment="Center" Margin="0,0,12,0"/>
            <Button x:Name="BtnStop" Style="{StaticResource Danger}" Content="■   Arrêter le diagnostic"/>
          </StackPanel>
        </StackPanel>
      </Grid>
    </Border>

    <!-- Corps : la carte de la page ouverte (caché sur la page d'accueil) -->
    <Grid x:Name="Body" Grid.Row="1" Grid.Column="1" Margin="16,16,16,4" Visibility="Collapsed">
    <Border x:Name="MainCard" CornerRadius="22" BorderBrush="#545458" BorderThickness="1">
      <Border.Background><LinearGradientBrush StartPoint="0,0" EndPoint="0,1"><GradientStop Color="#262628" Offset="0"/><GradientStop Color="#131315" Offset="1"/></LinearGradientBrush></Border.Background>
      <Border.Effect><DropShadowEffect BlurRadius="22" ShadowDepth="3" Direction="270" Opacity="0.35" Color="#000000"/></Border.Effect>
      <Grid>

        <!-- ACCUEIL -->
        <Grid x:Name="vHome">
          <StackPanel VerticalAlignment="Center" HorizontalAlignment="Center" MaxWidth="840">
            <TextBlock Text="Diagnostic PC" FontSize="30" FontWeight="SemiBold" FontFamily="Segoe UI Variable Text, Segoe UI" Foreground="#EBEBEC" HorizontalAlignment="Center"/>
            <TextBlock x:Name="HomeSub" Text="Que veux-tu faire ?" FontSize="15" Foreground="#B2B2B7" HorizontalAlignment="Center" Margin="0,6,0,0"/>
            <!-- Le bouton « Diagnostic » se déplie : les 5 étapes, puis le bouton « Démarrer » -->
            <Border x:Name="HomeDiag" Width="780" Margin="0,26,0,0" CornerRadius="12" BorderThickness="1" BorderBrush="#3F8F78" Background="{StaticResource FPanel}" Padding="26,18" Visibility="Collapsed" RenderTransformOrigin="0.5,0">
              <Border.RenderTransform><ScaleTransform ScaleX="1" ScaleY="1"/></Border.RenderTransform>
              <StackPanel>
                <TextBlock Text="Le diagnostic se déroule en 5 étapes :" FontSize="14" Foreground="#B2B2B7" HorizontalAlignment="Center" Margin="0,0,0,12"/>
                <UniformGrid x:Name="HomeParts" Rows="1" Margin="0,6,0,0"/>
                <Grid Margin="0,22,0,4">
                  <Button x:Name="BtnStart" Style="{StaticResource Primary}" Content="Démarrer" FontSize="20" Width="260" Height="56" HorizontalAlignment="Center" Opacity="0"/>
                </Grid>
              </StackPanel>
            </Border>
            <TextBlock Text="Rien ne change sur votre PC sans votre accord : vous choisissez les actions à la fin." FontSize="13" Foreground="#A3A3A8" HorizontalAlignment="Center" TextAlignment="Center" TextWrapping="Wrap" Margin="0,16,0,0"/>
            <TextBlock x:Name="HomeInfo" FontSize="13" Foreground="#A3A3A8" HorizontalAlignment="Center" TextAlignment="Center" Margin="0,22,0,0"/>
            <TextBlock x:Name="HomeMsg" FontSize="13.5" FontWeight="SemiBold" Foreground="#FBBF24" HorizontalAlignment="Center" TextAlignment="Center" TextWrapping="Wrap" Margin="0,14,0,0" Visibility="Collapsed"/>
          </StackPanel>
        </Grid>

        <!-- PROGRESSION -->
        <Grid x:Name="vRun" Visibility="Collapsed" Margin="30,24,30,22">
          <Grid.RowDefinitions>
            <RowDefinition Height="Auto"/>
            <RowDefinition Height="*"/>
          </Grid.RowDefinitions>
          <!-- Frise des 5 parties, à l'horizontale -->
          <Border Grid.Row="0" Background="{StaticResource FPanel}" BorderBrush="#545458" BorderThickness="1" CornerRadius="12" Padding="18,12,18,10" Margin="0,0,0,18">
            <DockPanel>
              <DockPanel DockPanel.Dock="Top" Margin="0,0,0,8">
                <TextBlock x:Name="RunTime" DockPanel.Dock="Right" FontSize="12.5" Foreground="#B2B2B7"/>
                <TextBlock Text="Étapes du diagnostic" FontSize="12" FontWeight="SemiBold" Foreground="#B2B2B7"/>
              </DockPanel>
              <UniformGrid x:Name="PartsPanel" Rows="1"/>
            </DockPanel>
          </Border>
          <Grid Grid.Row="1">
            <Grid.RowDefinitions>
              <RowDefinition Height="Auto"/>
              <RowDefinition Height="Auto"/>
              <RowDefinition Height="Auto"/>
              <RowDefinition Height="*"/>
              <RowDefinition Height="Auto"/>
              <RowDefinition Height="Auto"/>
              <RowDefinition Height="Auto"/>
            </Grid.RowDefinitions>
            <TextBlock x:Name="PhaseTitle" Grid.Row="0" FontSize="21" FontWeight="SemiBold" Foreground="#EBEBEC" TextWrapping="Wrap"/>
            <Border x:Name="AlertBar" Grid.Row="1" Background="{StaticResource FBad}" BorderBrush="#F87171" BorderThickness="1" CornerRadius="12" Padding="12,8" Margin="0,10,0,0" Visibility="Collapsed">
              <TextBlock x:Name="AlertText" Foreground="#F87171" FontWeight="SemiBold" TextWrapping="Wrap"/>
            </Border>
            <Grid Grid.Row="2" Margin="0,14,0,10">
              <Grid.ColumnDefinitions><ColumnDefinition Width="*"/><ColumnDefinition Width="Auto"/></Grid.ColumnDefinitions>
              <ProgressBar x:Name="TotalBar" Height="12" Maximum="100" VerticalAlignment="Center" Tag="run"/>
              <TextBlock x:Name="TotalPct" Grid.Column="1" Text="0 %" FontWeight="SemiBold" Foreground="#F0F4F2" Margin="12,0,0,0" Width="44" TextAlignment="Right"/>
            </Grid>
            <ScrollViewer Grid.Row="3" Style="{StaticResource Page}">
              <StackPanel x:Name="StepsPanel"/>
            </ScrollViewer>
            <StackPanel Grid.Row="4" x:Name="ActPanel" Orientation="Horizontal" Margin="0,10,0,0" Visibility="Collapsed">
              <Border Width="96" Height="8" CornerRadius="12" Background="#343436" ClipToBounds="True" VerticalAlignment="Center">
                <Border Width="36" CornerRadius="12" HorizontalAlignment="Left" Background="#3ADDA7">
                  <Border.RenderTransform><TranslateTransform x:Name="ActMove" X="0"/></Border.RenderTransform>
                </Border>
              </Border>
              <TextBlock x:Name="ActText" Foreground="#F0F4F2" FontWeight="SemiBold" Margin="12,0,0,0" TextWrapping="Wrap" VerticalAlignment="Center"/>
            </StackPanel>
            <StackPanel Grid.Row="5" x:Name="ResultsPanel" Margin="0,8,0,0"/>
            <Grid Grid.Row="6" Margin="0,10,0,0">
              <Expander x:Name="LogExp" Header="Journal détaillé" Foreground="#B2B2B7">
                <TextBox x:Name="LogBox" IsReadOnly="True" Height="150" FontFamily="Consolas" FontSize="12" Margin="0,6,0,0"
                         VerticalScrollBarVisibility="Auto" TextWrapping="Wrap" BorderBrush="#545458" Background="{StaticResource FPanel}"/>
              </Expander>

            </Grid>
          </Grid>
        </Grid>

        <!-- PLAN D'ACTION -->
        <Grid x:Name="vPlan" Visibility="Collapsed" Margin="30,24,30,22">
          <Grid.RowDefinitions>
            <RowDefinition Height="Auto"/>
            <RowDefinition Height="Auto"/>
            <RowDefinition Height="*"/>
            <RowDefinition Height="Auto"/>
          </Grid.RowDefinitions>
          <TextBlock Grid.Row="0" Text="Plan d'action" FontSize="24" FontWeight="SemiBold" FontFamily="Segoe UI Variable Text, Segoe UI" Foreground="#EBEBEC"/>
          <TextBlock Grid.Row="1" Text="Cochez ce que vous voulez faire. Rien ne change sur votre PC avant que vous cliquiez sur « Lancer les actions cochées »." Foreground="#B2B2B7" TextWrapping="Wrap" Margin="0,6,0,16"/>
          <ScrollViewer Grid.Row="2" Style="{StaticResource Page}">
            <StackPanel x:Name="PlanPanel"/>
          </ScrollViewer>
          <DockPanel Grid.Row="3" Margin="0,16,0,0" LastChildFill="False">
            <Button x:Name="BtnAll" Style="{StaticResource Ghost}" Content="Tout cocher" DockPanel.Dock="Left"/>
            <Button x:Name="BtnNone" Style="{StaticResource Ghost}" Content="Tout décocher" DockPanel.Dock="Left" Margin="10,0,0,0"/>
            <Button x:Name="BtnLaunch" Style="{StaticResource Primary}" Content="Lancer les actions cochées" DockPanel.Dock="Right"/>
            <Button x:Name="BtnSkip" Style="{StaticResource Ghost}" Content="Ne rien faire" DockPanel.Dock="Right" Margin="0,0,10,0"/>
          </DockPanel>
        </Grid>

        <!-- DÉTAIL D'UNE ACTION -->
        <Grid x:Name="vDetail" Visibility="Collapsed" Margin="30,24,30,22">
          <Grid.RowDefinitions>
            <RowDefinition Height="Auto"/>
            <RowDefinition Height="Auto"/>
            <RowDefinition Height="*"/>
            <RowDefinition Height="Auto"/>
          </Grid.RowDefinitions>
          <TextBlock x:Name="DetTitle" Grid.Row="0" FontSize="21" FontWeight="SemiBold" Foreground="#EBEBEC" TextWrapping="Wrap"/>
          <TextBlock x:Name="DetSub" Grid.Row="1" Foreground="#B2B2B7" TextWrapping="Wrap" Margin="0,6,0,14"/>
          <Border Grid.Row="2" BorderBrush="#545458" BorderThickness="1" CornerRadius="12" Padding="6">
            <ScrollViewer VerticalScrollBarVisibility="Auto">
              <StackPanel x:Name="DetPanel" Margin="8,4"/>
            </ScrollViewer>
          </Border>
          <DockPanel Grid.Row="3" Margin="0,16,0,0" LastChildFill="False">
            <Button x:Name="BtnDetAll" Style="{StaticResource Ghost}" Content="Tout cocher" DockPanel.Dock="Left"/>
            <Button x:Name="BtnDetNone" Style="{StaticResource Ghost}" Content="Tout décocher" DockPanel.Dock="Left" Margin="10,0,0,0"/>
            <TextBlock x:Name="DetCount" DockPanel.Dock="Left" VerticalAlignment="Center" Foreground="#A3A3A8" Margin="16,0,0,0"/>
            <Button x:Name="BtnDetBack" Style="{StaticResource Primary}" Content="Retour au plan d'action" DockPanel.Dock="Right"/>
          </DockPanel>
        </Grid>

        <!-- COMPTES UTILISATEURS -->
        <Grid x:Name="vUsers" Visibility="Collapsed" Margin="30,24,30,22">
          <Grid.RowDefinitions>
            <RowDefinition Height="Auto"/>
            <RowDefinition Height="Auto"/>
            <RowDefinition Height="*"/>
            <RowDefinition Height="Auto"/>
          </Grid.RowDefinitions>
          <TextBlock Grid.Row="0" Text="Comptes utilisateurs de ce PC" FontSize="24" FontWeight="SemiBold" FontFamily="Segoe UI Variable Text, Segoe UI" Foreground="#EBEBEC"/>
          <Border Grid.Row="1" Background="{StaticResource FInfo}" BorderBrush="#3F8F79" BorderThickness="1" CornerRadius="12" Padding="14,10" Margin="0,10,0,14">
            <TextBlock Foreground="#DCEBE5" FontSize="13" TextWrapping="Wrap" Text="Windows ne garde jamais les mots de passe en clair : personne ne peut les afficher, ni cet outil, ni la commande « net user », même en administrateur. Vous pouvez par contre en définir un nouveau pour un compte local."/>
          </Border>
          <ScrollViewer Grid.Row="2" Style="{StaticResource Page}">
            <StackPanel x:Name="UsersPanel"/>
          </ScrollViewer>
          <DockPanel Grid.Row="3" Margin="0,16,0,0" LastChildFill="False">
            <Button x:Name="BtnUsersRefresh" Style="{StaticResource Ghost}" Content="Actualiser" DockPanel.Dock="Left"/>
            <Button x:Name="BtnUsersBack" Style="{StaticResource Primary}" Content="Retour à l'accueil" DockPanel.Dock="Right"/>
          </DockPanel>
          <!-- Fenêtre de changement de mot de passe -->
          <Grid x:Name="PwdOverlay" Grid.RowSpan="4" Background="#B3000000" Visibility="Collapsed" Margin="-30,-24,-30,-22">
            <Border Background="{StaticResource FCard}" CornerRadius="12" Padding="26,22" Width="440" HorizontalAlignment="Center" VerticalAlignment="Center">
              <StackPanel>
                <TextBlock x:Name="PwdTitle" FontSize="19" FontWeight="SemiBold" Foreground="#EBEBEC" TextWrapping="Wrap"/>
                <TextBlock x:Name="PwdWarn" FontSize="12.5" Foreground="#FBBF24" TextWrapping="Wrap" Margin="0,8,0,14"/>
                <TextBlock Text="Nouveau mot de passe" Foreground="#B2B2B7" FontSize="13"/>
                <PasswordBox x:Name="Pwd1" FontSize="15" Padding="6,5" Margin="0,4,0,10"/>
                <TextBlock Text="Confirme le mot de passe" Foreground="#B2B2B7" FontSize="13"/>
                <PasswordBox x:Name="Pwd2" FontSize="15" Padding="6,5" Margin="0,4,0,6"/>
                <TextBlock x:Name="PwdErr" Foreground="#F87171" FontSize="12.5" FontWeight="SemiBold" TextWrapping="Wrap" Margin="0,4,0,0"/>
                <StackPanel Orientation="Horizontal" HorizontalAlignment="Right" Margin="0,16,0,0">
                  <Button x:Name="BtnPwdCancel" Style="{StaticResource Ghost}" Content="Annuler"/>
                  <Button x:Name="BtnPwdOk" Style="{StaticResource Primary}" Content="Changer le mot de passe" Margin="10,0,0,0"/>
                </StackPanel>
              </StackPanel>
            </Border>
          </Grid>
        </Grid>

        <!-- RAPPORTS ENREGISTRÉS -->
        <Grid x:Name="vReports" Visibility="Collapsed" Margin="30,24,30,22">
          <Grid.RowDefinitions>
            <RowDefinition Height="Auto"/>
            <RowDefinition Height="Auto"/>
            <RowDefinition Height="*"/>
            <RowDefinition Height="Auto"/>
          </Grid.RowDefinitions>
          <TextBlock Grid.Row="0" Text="Rapports" FontSize="24" FontWeight="SemiBold" FontFamily="Segoe UI Variable Text, Segoe UI" Foreground="#EBEBEC"/>
          <TextBlock Grid.Row="1" x:Name="RepSub" Foreground="#B2B2B7" TextWrapping="Wrap" Margin="0,6,0,14"/>
          <ScrollViewer Grid.Row="2" Style="{StaticResource Page}">
            <StackPanel x:Name="ReportsPanel"/>
          </ScrollViewer>
          <DockPanel Grid.Row="3" Margin="0,16,0,0" LastChildFill="False">
            <Button x:Name="BtnRepBack" Style="{StaticResource Primary}" Content="Retour à l'accueil" DockPanel.Dock="Right"/>
          </DockPanel>
        </Grid>

        <!-- FICHE DU PC : tout le matériel, les périphériques et les versions de pilotes -->
        <Grid x:Name="vPc" Visibility="Collapsed" Margin="30,24,30,22">
          <Grid.RowDefinitions>
            <RowDefinition Height="Auto"/>
            <RowDefinition Height="Auto"/>
            <RowDefinition Height="*"/>
            <RowDefinition Height="Auto"/>
          </Grid.RowDefinitions>
          <DockPanel Grid.Row="0">
            <Button x:Name="BtnPcPhone" Style="{StaticResource Primary}" Content="QR code téléphone" DockPanel.Dock="Right" VerticalAlignment="Center" Margin="12,0,0,0" IsEnabled="False"/>
            <Grid DockPanel.Dock="Right" Width="236" VerticalAlignment="Center">
              <TextBox x:Name="PcSearch" Height="38" FontSize="13.5" Padding="8,0" BorderBrush="#555558" BorderThickness="1" VerticalContentAlignment="Center"/>
              <TextBlock x:Name="PcSearchHint" Text="Rechercher (ex. : nvidia, usb, ram)" FontSize="13" Foreground="#8C8C91" Margin="11,0,0,0" VerticalAlignment="Center" IsHitTestVisible="False"/>
            </Grid>
            <StackPanel>
              <TextBlock Text="Fiche du PC" FontSize="24" FontWeight="SemiBold" FontFamily="Segoe UI Variable Text, Segoe UI" Foreground="#EBEBEC"/>
              <TextBlock x:Name="PcSub" Foreground="#B2B2B7" FontSize="13" Margin="0,4,12,0" TextTrimming="CharacterEllipsis"/>
            </StackPanel>
          </DockPanel>
          <StackPanel Grid.Row="1">
            <Border Height="1" Background="{StaticResource LineFill}" Margin="0,14,0,14"/>
            <Border x:Name="PcPhone" Background="{StaticResource FTeal}" BorderBrush="#3F8F78" BorderThickness="1" CornerRadius="12" Padding="18,14" Margin="0,0,0,14" Visibility="Collapsed"/>
          </StackPanel>
          <Grid Grid.Row="2">
            <ScrollViewer x:Name="PcScroll" Style="{StaticResource Page}">
              <StackPanel x:Name="PcPanel"/>
            </ScrollViewer>
            <StackPanel x:Name="PcLoading" VerticalAlignment="Center" HorizontalAlignment="Center" Width="360" Visibility="Collapsed">
              <TextBlock Text="Lecture du matériel et des pilotes…" FontSize="16" FontWeight="SemiBold" Foreground="#EBEBEC" HorizontalAlignment="Center"/>
              <ProgressBar IsIndeterminate="True" Height="6" Margin="0,14,0,0"/>
              <TextBlock Text="Cela prend en général 5 à 20 secondes." FontSize="13" Foreground="#A3A3A8" HorizontalAlignment="Center" Margin="0,10,0,0"/>
            </StackPanel>
          </Grid>
          <DockPanel Grid.Row="3" Margin="0,16,0,0" LastChildFill="False">
            <Button x:Name="BtnPcRefresh" Style="{StaticResource Ghost}" Content="Relire la fiche" DockPanel.Dock="Left"/>
            <Button x:Name="BtnPcExport" Style="{StaticResource Primary}" Content="Exporter la fiche" DockPanel.Dock="Right"/>
          </DockPanel>
        </Grid>

        <!-- MISES À JOUR : logiciels (winget) et Windows, par importance, au choix, avec retour arrière -->
        <Grid x:Name="vUpd" Visibility="Collapsed" Margin="30,24,30,22">
          <Grid.RowDefinitions>
            <RowDefinition Height="Auto"/>
            <RowDefinition Height="Auto"/>
            <RowDefinition Height="*"/>
            <RowDefinition Height="Auto"/>
          </Grid.RowDefinitions>
          <DockPanel Grid.Row="0">
            <Button x:Name="BtnUpdScan" Style="{StaticResource Ghost}" Content="Rechercher les mises à jour" DockPanel.Dock="Right" VerticalAlignment="Center"/>
            <StackPanel Margin="0,0,24,0">
              <TextBlock Text="Mises à jour" FontSize="24" FontWeight="SemiBold" FontFamily="Segoe UI Variable Text, Segoe UI" Foreground="#EBEBEC"/>
              <TextBlock x:Name="UpdSub" Foreground="#B2B2B7" FontSize="13" Margin="0,4,0,0" TextWrapping="Wrap"/>
            </StackPanel>
          </DockPanel>
          <Border Grid.Row="1" Height="1" Background="{StaticResource LineFill}" Margin="0,14,0,14"/>
          <Grid Grid.Row="2">
            <ScrollViewer x:Name="UpdScroll" Style="{StaticResource Page}">
              <StackPanel x:Name="UpdPanel"/>
            </ScrollViewer>
            <StackPanel x:Name="UpdLoading" VerticalAlignment="Center" HorizontalAlignment="Center" Width="420" Visibility="Collapsed">
              <TextBlock x:Name="UpdLoadTitle" Text="Recherche des mises à jour…" FontSize="16" FontWeight="SemiBold" Foreground="#EBEBEC" HorizontalAlignment="Center"/>
              <ProgressBar IsIndeterminate="True" Height="6" Margin="0,14,0,0"/>
              <TextBlock x:Name="UpdLoadText" FontSize="13" Foreground="#A3A3A8" HorizontalAlignment="Center" TextAlignment="Center" TextWrapping="Wrap" Margin="0,10,0,0"/>
            </StackPanel>
          </Grid>
          <DockPanel Grid.Row="3" Margin="0,16,0,0" LastChildFill="True">
            <Button x:Name="BtnUpdInstall" Style="{StaticResource Primary}" Content="Installer la sélection" DockPanel.Dock="Right" IsEnabled="False"/>
            <Button x:Name="BtnUpdCancel" Style="{StaticResource Danger}" Content="Arrêter après celle en cours" DockPanel.Dock="Right" Margin="0,0,10,0" Visibility="Collapsed"/>
            <CheckBox x:Name="UpdRestore" DockPanel.Dock="Left" IsChecked="True" VerticalAlignment="Center" Margin="0,0,16,0">
              <TextBlock Text="Créer un point de restauration avant" FontSize="13" Foreground="#CBCBD0"/>
            </CheckBox>
            <TextBlock x:Name="UpdStatus" FontSize="13" Foreground="#F0F4F2" FontWeight="SemiBold" VerticalAlignment="Center" TextTrimming="CharacterEllipsis"/>
          </DockPanel>
        </Grid>

        <!-- APPLICATIONS : désinstallation propre, et tâches planifiées (activer / désactiver) -->
        <Grid x:Name="vApps" Visibility="Collapsed" Margin="30,24,30,22">
          <Grid.RowDefinitions>
            <RowDefinition Height="Auto"/>
            <RowDefinition Height="Auto"/>
            <RowDefinition Height="Auto"/>
            <RowDefinition Height="*"/>
            <RowDefinition Height="Auto"/>
          </Grid.RowDefinitions>
          <DockPanel Grid.Row="0">
            <StackPanel DockPanel.Dock="Right" Orientation="Horizontal" VerticalAlignment="Center">
              <RadioButton x:Name="AppsModeUn" Style="{StaticResource Seg}" GroupName="AppsMode" Content="Désinstaller" IsChecked="True" Margin="0,0,6,0"/>
              <RadioButton x:Name="AppsModeTasks" Style="{StaticResource Seg}" GroupName="AppsMode" Content="Tâches planifiées"/>
            </StackPanel>
            <StackPanel VerticalAlignment="Center" Margin="0,0,24,0">
              <TextBlock x:Name="AppsTitle" Text="Applications" FontSize="24" FontWeight="SemiBold" FontFamily="Segoe UI Variable Text, Segoe UI" Foreground="#EBEBEC"/>
              <TextBlock x:Name="AppsSub" Foreground="#B2B2B7" FontSize="13" Margin="0,4,0,0" TextWrapping="Wrap"/>
            </StackPanel>
          </DockPanel>
          <DockPanel Grid.Row="1" Margin="0,14,0,0">
            <Button x:Name="BtnAppsRefresh" Style="{StaticResource Ghost}" Content="Actualiser" DockPanel.Dock="Right" VerticalAlignment="Center" Margin="12,0,0,0"/>
            <CheckBox x:Name="AppsShowSys" DockPanel.Dock="Right" VerticalAlignment="Center" Margin="14,0,0,0" Visibility="Collapsed">
              <TextBlock Text="Afficher aussi les tâches de Windows" FontSize="13" Foreground="#CBCBD0" VerticalAlignment="Center"/>
            </CheckBox>
            <Grid VerticalAlignment="Center">
              <TextBox x:Name="AppsSearch" Height="38" FontSize="13.5" Padding="8,0" BorderBrush="#555558" BorderThickness="1" VerticalContentAlignment="Center"/>
              <TextBlock x:Name="AppsSearchHint" Text="Rechercher" FontSize="13" Foreground="#8C8C91" Margin="11,0,0,0" VerticalAlignment="Center" IsHitTestVisible="False"/>
            </Grid>
          </DockPanel>
          <Border Grid.Row="2" Height="1" Background="{StaticResource LineFill}" Margin="0,14,0,14"/>
          <Grid Grid.Row="3">
            <Grid.RowDefinitions><RowDefinition Height="Auto"/><RowDefinition Height="*"/></Grid.RowDefinitions>
            <ContentControl x:Name="AppsBar" Focusable="False"/>
            <ScrollViewer x:Name="AppsScroll" Grid.Row="1" Style="{StaticResource Page}">
              <StackPanel x:Name="AppsPanel"/>
            </ScrollViewer>
            <StackPanel x:Name="AppsLoading" Grid.Row="1" VerticalAlignment="Center" HorizontalAlignment="Center" Width="440" Visibility="Collapsed">
              <TextBlock x:Name="AppsLoadTitle" FontSize="16" FontWeight="SemiBold" Foreground="#EBEBEC" HorizontalAlignment="Center" TextAlignment="Center" TextWrapping="Wrap"/>
              <ProgressBar IsIndeterminate="True" Height="6" Margin="0,14,0,0"/>
              <TextBlock x:Name="AppsLoadText" FontSize="13" Foreground="#A3A3A8" HorizontalAlignment="Center" TextAlignment="Center" TextWrapping="Wrap" Margin="0,10,0,0"/>
            </StackPanel>
          </Grid>
          <TextBlock x:Name="AppsStatus" Grid.Row="4" FontSize="13" Foreground="#F0F4F2" FontWeight="SemiBold" TextWrapping="Wrap" Margin="0,12,0,0"/>
        </Grid>

        <!-- DOUBLONS : fichiers inutilisés, restes de logiciels, doublons, logiciels en double (tout le PC) -->
        <Grid x:Name="vDup" Visibility="Collapsed" Margin="30,24,30,22">
          <Grid.RowDefinitions>
            <RowDefinition Height="Auto"/>
            <RowDefinition Height="Auto"/>
            <RowDefinition Height="Auto"/>
            <RowDefinition Height="*"/>
          </Grid.RowDefinitions>
          <DockPanel Grid.Row="0">
            <Button x:Name="BtnDupScan" Style="{StaticResource Ghost}" Content="Relancer l'analyse" DockPanel.Dock="Right" VerticalAlignment="Center" Visibility="Collapsed"/>
            <StackPanel Margin="0,0,24,0">
              <TextBlock Text="Doublons et fichiers inutiles" FontSize="24" FontWeight="SemiBold" FontFamily="Segoe UI Variable Text, Segoe UI" Foreground="#EBEBEC"/>
              <TextBlock x:Name="DupSub" Foreground="#B2B2B7" FontSize="13" Margin="0,4,0,0" TextWrapping="Wrap"/>
            </StackPanel>
          </DockPanel>
          <Border Grid.Row="1" Height="1" Background="{StaticResource LineFill}" Margin="0,14,0,14"/>
          <Grid Grid.Row="3">
            <ScrollViewer x:Name="DupScroll" Style="{StaticResource Page}">
              <StackPanel x:Name="DupPanel"/>
            </ScrollViewer>
            <StackPanel x:Name="DupLoading" VerticalAlignment="Center" HorizontalAlignment="Center" Width="460" Visibility="Collapsed">
              <TextBlock x:Name="DupLoadTitle" Text="Analyse du PC en cours…" FontSize="16" FontWeight="SemiBold" Foreground="#EBEBEC" HorizontalAlignment="Center"/>
              <ProgressBar x:Name="DupBar" Height="6" Margin="0,14,0,0" Maximum="100"/>
              <TextBlock x:Name="DupLoadText" FontSize="13" Foreground="#A3A3A8" HorizontalAlignment="Center" TextAlignment="Center" TextWrapping="Wrap" Margin="0,10,0,0" MinHeight="36"/>
              <Button x:Name="BtnDupStop" Style="{StaticResource Danger}" Content="Arrêter l'analyse" HorizontalAlignment="Center" Margin="0,14,0,0"/>
            </StackPanel>
          </Grid>
          <DockPanel Grid.Row="2" Margin="0,0,0,12" LastChildFill="True">
            <Button x:Name="BtnDupClean" Style="{StaticResource Primary}" Content="Mettre à la Corbeille" DockPanel.Dock="Right" IsEnabled="False" Visibility="Collapsed"/>
            <Button x:Name="BtnDupKill" Style="{StaticResource Danger}" Content="Supprimer définitivement" DockPanel.Dock="Right" Margin="0,0,10,0" IsEnabled="False" Visibility="Collapsed"/>
            <TextBlock x:Name="DupStatus" FontSize="13" Foreground="#F0F4F2" FontWeight="SemiBold" VerticalAlignment="Center" TextWrapping="Wrap" Margin="0,0,12,0"/>
          </DockPanel>
        </Grid>

        <!-- DÉMARRAGE : programmes lancés avec Windows -->
        <Grid x:Name="vStart" Visibility="Collapsed" Margin="30,24,30,22">
          <Grid.RowDefinitions>
            <RowDefinition Height="Auto"/>
            <RowDefinition Height="Auto"/>
            <RowDefinition Height="*"/>
          </Grid.RowDefinitions>
          <DockPanel Grid.Row="0">
            <Button x:Name="BtnStartRefresh" Style="{StaticResource Ghost}" Content="Actualiser" DockPanel.Dock="Right" VerticalAlignment="Center"/>
            <StackPanel Margin="0,0,24,0">
              <TextBlock Text="Démarrage" FontSize="24" FontWeight="SemiBold" FontFamily="Segoe UI Variable Text, Segoe UI" Foreground="#EBEBEC"/>
              <TextBlock x:Name="StartSub" Foreground="#B2B2B7" FontSize="13" Margin="0,4,0,0" TextWrapping="Wrap"/>
              <TextBlock x:Name="StartNote" Text="Changement enregistré : il comptera au prochain démarrage du PC." Foreground="#F0F4F2" FontSize="13" FontWeight="SemiBold" Margin="0,4,0,0" TextWrapping="Wrap" Visibility="Collapsed"/>
            </StackPanel>
          </DockPanel>
          <Border Grid.Row="1" Height="1" Background="{StaticResource LineFill}" Margin="0,14,0,14"/>
          <Grid Grid.Row="2">
            <ScrollViewer x:Name="StartScroll" Style="{StaticResource Page}">
              <StackPanel x:Name="StartPanel"/>
            </ScrollViewer>
            <StackPanel x:Name="StartLoading" VerticalAlignment="Center" HorizontalAlignment="Center" Width="480" Visibility="Collapsed">
              <TextBlock Text="Lecture des programmes au démarrage…" FontSize="16" FontWeight="SemiBold" Foreground="#EBEBEC" HorizontalAlignment="Center"/>
              <ProgressBar x:Name="StartBar" Height="6" Margin="0,14,0,0" Maximum="100"/>
            </StackPanel>
          </Grid>
        </Grid>

        <!-- DISQUES : optimisation, vérification, réparation -->
        <Grid x:Name="vDisk" Visibility="Collapsed" Margin="30,24,30,22">
          <Grid.RowDefinitions>
            <RowDefinition Height="Auto"/>
            <RowDefinition Height="Auto"/>
            <RowDefinition Height="*"/>
          </Grid.RowDefinitions>
          <DockPanel Grid.Row="0">
            <Button x:Name="BtnDiskRefresh" Style="{StaticResource Ghost}" Content="Actualiser" DockPanel.Dock="Right" VerticalAlignment="Center"/>
            <StackPanel Margin="0,0,24,0">
              <TextBlock Text="Disques" FontSize="24" FontWeight="SemiBold" FontFamily="Segoe UI Variable Text, Segoe UI" Foreground="#EBEBEC"/>
              <TextBlock x:Name="DiskSub" Foreground="#B2B2B7" FontSize="13" Margin="0,4,0,0" TextWrapping="Wrap"/>
            </StackPanel>
          </DockPanel>
          <Border Grid.Row="1" Height="1" Background="{StaticResource LineFill}" Margin="0,14,0,14"/>
          <Grid Grid.Row="2">
            <ScrollViewer x:Name="DiskScroll" Style="{StaticResource Page}">
              <StackPanel x:Name="DiskPanel"/>
            </ScrollViewer>
            <StackPanel x:Name="DiskLoading" VerticalAlignment="Center" HorizontalAlignment="Center" Width="480" Visibility="Collapsed">
              <TextBlock x:Name="DiskLoadTitle" FontSize="16" FontWeight="SemiBold" Foreground="#EBEBEC" HorizontalAlignment="Center" TextAlignment="Center" TextWrapping="Wrap"/>
              <ProgressBar x:Name="DiskBar" Height="6" Margin="0,14,0,0" Maximum="100"/>
              <TextBlock x:Name="DiskLoadText" FontSize="13" Foreground="#A3A3A8" HorizontalAlignment="Center" TextAlignment="Center" TextWrapping="Wrap" Margin="0,10,0,0" MinHeight="40"/>
              <TextBlock x:Name="DiskWarn" Text="N'éteignez pas le PC avant la fin." FontSize="13" FontWeight="SemiBold" Foreground="#FBBF24" HorizontalAlignment="Center" Margin="0,6,0,0" Visibility="Collapsed"/>
              <Button x:Name="BtnDiskStop" Style="{StaticResource Danger}" Content="Arrêter" HorizontalAlignment="Center" Margin="0,14,0,0"/>
            </StackPanel>
          </Grid>
        </Grid>

        <!-- CLÉ USB : analyse complète et formatage -->
        <Grid x:Name="vUsb" Visibility="Collapsed" Margin="30,24,30,22">
          <Grid.RowDefinitions>
            <RowDefinition Height="Auto"/>
            <RowDefinition Height="Auto"/>
            <RowDefinition Height="*"/>
          </Grid.RowDefinitions>
          <DockPanel Grid.Row="0">
            <Button x:Name="BtnUsbRefresh" Style="{StaticResource Ghost}" Content="Actualiser" DockPanel.Dock="Right" VerticalAlignment="Center"/>
            <StackPanel Margin="0,0,24,0">
              <TextBlock Text="Clé USB" FontSize="24" FontWeight="SemiBold" FontFamily="Segoe UI Variable Text, Segoe UI" Foreground="#EBEBEC"/>
              <TextBlock x:Name="UsbSub" Foreground="#B2B2B7" FontSize="13" Margin="0,4,0,0" TextWrapping="Wrap"/>
            </StackPanel>
          </DockPanel>
          <Border Grid.Row="1" Height="1" Background="{StaticResource LineFill}" Margin="0,14,0,14"/>
          <Grid Grid.Row="2">
            <ScrollViewer x:Name="UsbScroll" Style="{StaticResource Page}">
              <StackPanel x:Name="UsbPanel"/>
            </ScrollViewer>
            <StackPanel x:Name="UsbLoading" VerticalAlignment="Center" HorizontalAlignment="Center" Width="480" Visibility="Collapsed">
              <TextBlock x:Name="UsbLoadTitle" FontSize="16" FontWeight="SemiBold" Foreground="#EBEBEC" HorizontalAlignment="Center" TextAlignment="Center" TextWrapping="Wrap"/>
              <ProgressBar x:Name="UsbBar" Height="6" Margin="0,14,0,0" Maximum="100"/>
              <TextBlock x:Name="UsbLoadText" FontSize="13" Foreground="#A3A3A8" HorizontalAlignment="Center" TextAlignment="Center" TextWrapping="Wrap" Margin="0,10,0,0" MinHeight="54"/>
              <Button x:Name="BtnUsbStop" Style="{StaticResource Danger}" Content="Arrêter l'analyse" HorizontalAlignment="Center" Margin="0,14,0,0"/>
            </StackPanel>
          </Grid>
        </Grid>

        <!-- PARAMÈTRES -->
        <Grid x:Name="vSet" Visibility="Collapsed" Margin="30,24,30,22">
          <Grid.RowDefinitions>
            <RowDefinition Height="Auto"/>
            <RowDefinition Height="Auto"/>
            <RowDefinition Height="*"/>
          </Grid.RowDefinitions>
          <DockPanel Grid.Row="0">
            <Button x:Name="BtnSetReset" Style="{StaticResource Ghost}" Content="Réglages par défaut" DockPanel.Dock="Right" VerticalAlignment="Center"/>
            <StackPanel Margin="0,0,24,0">
              <TextBlock Text="Paramètres" FontSize="24" FontWeight="SemiBold" FontFamily="Segoe UI Variable Text, Segoe UI" Foreground="#EBEBEC"/>
              <TextBlock x:Name="SetSub" Text="Chaque changement est enregistré immédiatement, à côté de vos rapports." Foreground="#B2B2B7" FontSize="13" Margin="0,4,0,0" TextWrapping="Wrap"/>
            </StackPanel>
          </DockPanel>
          <Border Grid.Row="1" Height="1" Background="{StaticResource LineFill}" Margin="0,14,0,14"/>
          <ScrollViewer x:Name="SetScroll" Grid.Row="2" Style="{StaticResource Page}">
            <StackPanel x:Name="SetPanel"/>
          </ScrollViewer>
        </Grid>

        <!-- NOUVEAUTÉS -->
        <Grid x:Name="vNews" Visibility="Collapsed" Margin="30,24,30,22">
          <Grid.RowDefinitions>
            <RowDefinition Height="Auto"/>
            <RowDefinition Height="Auto"/>
            <RowDefinition Height="*"/>
          </Grid.RowDefinitions>
          <DockPanel Grid.Row="0">
            <Button x:Name="BtnNewsOk" Style="{StaticResource Primary}" Content="C'est noté" DockPanel.Dock="Right" VerticalAlignment="Center"/>
            <StackPanel Margin="0,0,24,0">
              <TextBlock Text="Quoi de neuf ?" FontSize="24" FontWeight="SemiBold" FontFamily="Segoe UI Variable Text, Segoe UI" Foreground="#EBEBEC"/>
              <TextBlock x:Name="NewsSub" Foreground="#B2B2B7" FontSize="13" Margin="0,4,0,0" TextWrapping="Wrap"/>
            </StackPanel>
          </DockPanel>
          <Border Grid.Row="1" Height="1" Background="{StaticResource LineFill}" Margin="0,14,0,14"/>
          <ScrollViewer x:Name="NewsScroll" Grid.Row="2" Style="{StaticResource Page}">
            <StackPanel x:Name="NewsPanel"/>
          </ScrollViewer>
        </Grid>

        <!-- RÉSULTATS -->
        <Grid x:Name="vResults" Visibility="Collapsed" Margin="30,24,30,22">
          <Grid.RowDefinitions>
            <RowDefinition Height="*"/>
            <RowDefinition Height="Auto"/>
          </Grid.RowDefinitions>
          <ScrollViewer x:Name="ResScroll" Style="{StaticResource Page}">
            <StackPanel x:Name="ResPanel"/>
          </ScrollViewer>
          <DockPanel Grid.Row="1" Margin="0,16,0,0" LastChildFill="False">

            <Button x:Name="BtnResReports" Style="{StaticResource Ghost}" Content="Tous les rapports" DockPanel.Dock="Left"/>
            <Button x:Name="BtnClose" Style="{StaticResource Primary}" Content="Fermer le rapport" DockPanel.Dock="Right"/>
          </DockPanel>
        </Grid>

      </Grid>
    </Border>
    </Grid>

    <!-- PAGE D'ACCUEIL : présentation brève, sans les onglets ; le bouton « Diagnostic » ouvrez le logiciel -->
    <Grid x:Name="vWelcome" Grid.RowSpan="3" Grid.ColumnSpan="2" Panel.ZIndex="5">
      <Grid.Background>
        <LinearGradientBrush StartPoint="0,0" EndPoint="0,1"><GradientStop Color="#2A2A2D" Offset="0"/><GradientStop Color="#0D0D0F" Offset="1"/></LinearGradientBrush>
      </Grid.Background>
      <Grid.RowDefinitions>
        <RowDefinition Height="*"/>
        <RowDefinition Height="Auto"/>
        <RowDefinition Height="Auto"/>
        <RowDefinition Height="*"/>
      </Grid.RowDefinitions>
      <!-- Grand électrocardiogramme en arrière-plan (tracé par le code) -->
      <Grid x:Name="WelEcg" Grid.RowSpan="4" Height="150" VerticalAlignment="Bottom" Margin="-4,0,-4,24" IsHitTestVisible="False"/>
      <StackPanel x:Name="WelTop" Grid.Row="1" HorizontalAlignment="Center" MaxWidth="760">
        <Border Width="116" Height="116" HorizontalAlignment="Center">
          <Border.Effect><DropShadowEffect BlurRadius="24" ShadowDepth="0" Opacity="0.3" Color="#3ADDA7"/></Border.Effect>
          <Image x:Name="WelIcon" Width="116" Height="116" RenderOptions.BitmapScalingMode="HighQuality"/>
        </Border>
        <TextBlock Text="Diagnostic PC" FontSize="38" FontWeight="SemiBold" FontFamily="Segoe UI Variable Display, Segoe UI" Foreground="#F9FBFA" HorizontalAlignment="Center" Margin="0,18,0,0"/>
        <TextBlock Text="Vérifiez la santé de votre PC et de vos clés USB, entretenez vos disques, enlevez ce qui ne sert plus et gardez tout à jour. Rien ne change sans votre accord." FontSize="14.5" Foreground="#CCFFFFFF" TextWrapping="Wrap" TextAlignment="Center" HorizontalAlignment="Center" LineHeight="23" MaxWidth="560" Margin="0,10,0,0"/>
      </StackPanel>
      <StackPanel x:Name="WelBottom" Grid.Row="2" HorizontalAlignment="Center" Margin="0,28,0,0">
        <Button x:Name="BtnWelcome" Style="{StaticResource Hero}" FontSize="16" Width="230" Height="48">
          <StackPanel Orientation="Horizontal">
            <TextBlock Text="&#xE9D9;" FontFamily="Segoe Fluent Icons, Segoe MDL2 Assets" FontSize="16" VerticalAlignment="Center" Margin="0,0,10,0"/>
            <TextBlock Text="Diagnostic" VerticalAlignment="Center"/>
          </StackPanel>
        </Button>
      </StackPanel>
    </Grid>

    <TextBlock x:Name="Footer" Grid.Row="2" Grid.ColumnSpan="2" HorizontalAlignment="Center" Margin="0,4,0,12" Foreground="#8C8C91" FontSize="12.5"/>

    <!-- Boîte de dialogue du logiciel (confirmations, messages), par-dessus toute la fenêtre -->
    <Grid x:Name="DlgOverlay" Grid.RowSpan="3" Grid.ColumnSpan="2" Panel.ZIndex="10" Background="#B309090A" Visibility="Collapsed">
      <Border x:Name="DlgCard" BorderBrush="#3F8F78" BorderThickness="1" Background="{StaticResource FCard}" CornerRadius="24" Width="480" HorizontalAlignment="Center" VerticalAlignment="Center" Padding="28,26,28,24">
        <Border.Effect><DropShadowEffect BlurRadius="40" ShadowDepth="8" Opacity="0.45"/></Border.Effect>
        <Border.RenderTransform><ScaleTransform x:Name="DlgScale" ScaleX="1" ScaleY="1"/></Border.RenderTransform>
        <StackPanel>
          <StackPanel Orientation="Horizontal">
            <Border x:Name="DlgIconBg" Width="44" Height="44" CornerRadius="12" Background="{StaticResource FIcon}" VerticalAlignment="Center">
              <TextBlock x:Name="DlgIcon" Text="i" FontSize="21" FontWeight="SemiBold" Foreground="#F0F4F2" HorizontalAlignment="Center" VerticalAlignment="Center"/>
            </Border>
            <TextBlock x:Name="DlgTitle" FontSize="19" FontWeight="SemiBold" Foreground="#EBEBEC" TextWrapping="Wrap" MaxWidth="360" VerticalAlignment="Center" Margin="16,0,0,0"/>
          </StackPanel>
          <TextBlock x:Name="DlgText" FontSize="14" Foreground="#CBCBD0" TextWrapping="Wrap" LineHeight="21" Margin="60,12,0,0"/>
          <StackPanel x:Name="DlgButtons" Orientation="Horizontal" HorizontalAlignment="Right" Margin="0,24,0,0"/>
        </StackPanel>
      </Border>
    </Grid>
  </Grid>
</Window>
'@

# =====================================================================
#  Thèmes : le logiciel est dessiné en mode sombre ; en mode jour, chaque couleur est remplacée
#  par sa version claire (couleur absente de la liste = identique dans les deux modes).
# =====================================================================
$LightMap = @{
    '#2B302E' = '#17936E'; '#1A6650' = '#0F7558'
    # Textes
    '#EBEBEC' = '#16211D'; '#E1E1E5' = '#27272A'; '#CBCBD0' = '#323236'; '#B2B2B7' = '#515155'; '#A3A3A8' = '#5D5D60'; '#8C8C91' = '#6A6A6D'
    '#F9FBFA' = '#15201D'; '#E9E9EB' = '#27272A'; '#F3FAF7' = '#0B6B4F'
    '#E0FFFFFF' = '#37373B'; '#CCFFFFFF' = '#323236'; '#99FFFFFF' = '#56565A'; '#0DFFFFFF' = '#12000000'
    # Fenêtre, menu, en-tête, accueil
    '#0D0D0F' = '#DADADD'; '#222225' = '#D1D1D7'; '#1A1A1C' = '#E6E6E9'; '#1C1C20' = '#D4D4D9'; '#2E2E30' = '#EBEBED'; '#232326' = '#D7D7DC'
    '#262628' = '#EEEEEF'; '#131315' = '#DFDFE3'; '#111113' = '#E6E6E9'; '#121214' = '#DBDBDE'; '#2A2A2D' = '#C1C1C9'; '#222223' = '#D8D8DB'
    # Cartes et fonds (dégradés)
    '#2D2D30' = '#F5F5F6'; '#202022' = '#E5E5E8'; '#272729' = '#F1F1F4'; '#1C1C1F' = '#E3E3E7'; '#363639' = '#DFDFE2'; '#28282E' = '#C9C9CF'
    '#28282B' = '#E7E7EA'; '#263430' = '#CFCFD6'; '#29292D' = '#E3E3E6'; '#2C4039' = '#C3C3CC'; '#26322E' = '#E8F2EE'; '#2C473E' = '#D1E4DD'; '#325247' = '#C3DCD2'
    '#302A33' = '#F6EBEC'; '#4A2329' = '#F4D3D5'; '#33292F' = '#F5E6E7'; '#552429' = '#F1C6C9'; '#2F2D2C' = '#F6F0E2'; '#453717' = '#F3E1B8'; '#35302B' = '#F5EDDC'; '#54401A' = '#F0D89F'
    '#28282F' = '#EDF3F1'; '#273631' = '#D6E8E1'; '#2A2A2E' = '#E9F2EE'; '#2C3F38' = '#CBE3DA'; '#2F2D3D' = '#EEEAF7'; '#3F2F66' = '#DACDF3'
    # Fonds unis
    '#29292C' = '#EDEDEE'; '#232325' = '#ECECED'; '#323235' = '#D8D8DC'; '#2D2D2F' = '#E1E1E4'; '#1E1E1F' = '#F6F6F7'; '#343436' = '#C9C9CD'; '#2C3834' = '#C5C5CD'
    '#252D2B' = '#DDDDE2'; '#26302D' = '#D8D8DD'; '#21312B' = '#DEEBE6'; '#273C35' = '#D3E5DE'; '#33232A' = '#F5DFE1'; '#3A2327' = '#F2D5D7'; '#2F2A1E' = '#F5E9CD'; '#3A3020' = '#F2E2BC'
    '#28282C' = '#E2EEE9'; '#27312E' = '#DAEAE4'; '#2D2640' = '#E4DBF5'
    # Traits et contours
    '#545458' = '#A7A7AD'; '#616165' = '#95959C'; '#555558' = '#9D9DA3'; '#656568' = '#87878E'; '#404044' = '#ACACB2'; '#3D3D40' = '#AFAFB4'; '#39393B' = '#BCBCC1'; '#3B3B3F' = '#C3C3C8'
    '#343437' = '#BCBCC1'; '#4D4D50' = '#4D4D50'; '#59595C' = '#9D9DA3'; '#313134' = '#C8C8CD'; '#3F8F78' = '#5FA893'; '#2E8F72' = '#8CCDB8'; '#4B5F58' = '#9DB0A9'; '#3F8F79' = '#5FA894'
    # Couleurs d'état (textes)
    '#F0F4F2' = '#0B6B52'; '#B5CEC5' = '#0B6B52'; '#E9F3EF' = '#17936E'; '#CDEFE2' = '#0B6B53'; '#F87171' = '#B3201F'; '#FCA5A5' = '#B3201F'; '#FBBF24' = '#8A4B08'; '#FCD34D' = '#7C4305'
    '#CFE3DB' = '#0B6B50'; '#DCEBE5' = '#0F3A30'; '#C4B5FD' = '#5B2BBF'; '#8A3B3B' = '#D08A8C'
    # Électrocardiogramme de l'accueil
    '#2E3ADDA6' = '#550F7A5E'; '#005AF1AE' = '#000B6B51'; '#665AF1AE' = '#770B6B51'; '#D95AF1AE' = '#F00B6B51'
}
$script:Light = $false
function Get-ThemeHex([string]$hex) { if ($script:Light -and $LightMap.ContainsKey($hex)) { return $LightMap[$hex] }; return $hex }
function Get-ThemeColor([string]$hex) { return [System.Windows.Media.Color][System.Windows.Media.ColorConverter]::ConvertFromString((Get-ThemeHex $hex)) }
# Dans la description de la fenêtre, les couleurs et les dégradés deviennent des ressources « dynamiques »
$xs = $xaml.OuterXml
$xs = [regex]::Replace($xs, '(?<!Color)="(#[0-9A-Fa-f]{6,8})"', { param($m) $h = $m.Groups[1].Value.ToUpper(); if ($LightMap.ContainsKey($h)) { '="{DynamicResource C_' + $h.Substring(1) + '}"' } else { $m.Value } })
$xs = [regex]::Replace($xs, '\{StaticResource (Btn|F[A-Z]|LineFill)', '{DynamicResource $1')
$xi = $xs.IndexOf('</Window.Resources>')
$xs = $xs.Substring(0, $xi) + [regex]::Replace($xs.Substring($xi), '<GradientStop Color="(#[0-9A-Fa-f]{6,8})"', { param($m) $h = $m.Groups[1].Value.ToUpper(); if ($LightMap.ContainsKey($h)) { '<GradientStop Color="{DynamicResource K_' + $h.Substring(1) + '}"' } else { $m.Value } })
$Win = [Windows.Markup.XamlReader]::Load([System.Xml.XmlReader]::Create((New-Object System.IO.StringReader $xs)))
# Dégradés nommés (boutons, cartes, traits) : recréés à chaque changement de thème
$ThemeGrads = @{}
foreach ($k in @($Win.Resources.Keys)) {
    if ([string]$k -match '^(Btn|F[A-Z]|LineFill)' -and $Win.Resources[$k] -is [System.Windows.Media.LinearGradientBrush]) {
        $gb = $Win.Resources[$k]
        $ThemeGrads[[string]$k] = @{ A = $gb.StartPoint; B = $gb.EndPoint; S = @($gb.GradientStops | ForEach-Object { , @(('#' + $_.Color.ToString().Substring(3)), $_.Offset) }) }
    }
}
$U = @{}
foreach ($n in $xaml.SelectNodes('//*[@*[local-name()="Name"]]')) {
    $name = $n.GetAttribute('Name', 'http://schemas.microsoft.com/winfx/2006/xaml')
    if ($name) { $U[$name] = $Win.FindName($name) }
}
# =====================================================================
#  Réglages du logiciel (onglet « Paramètres »), gardés dans Rapports\Reglages.json
# =====================================================================
$CfgFile = Join-Path $Root 'Rapports\Reglages.json'
function New-Cfg {
    return @{
        WatchAsked = $false                                                             # la surveillance des clés USB a déjà été proposée
        MenuAsked = $false                                                              # le menu contextuel a déjà été proposé
        MenuHide = @()                                                                  # commandes retirées du menu clic droit
        StartTab = 'welcome'                                                            # page affichée à l'ouverture
        StepVirus = $true; StepSpeed = $true; StepUpd = $true; StepDup = $true; StepWin = $true   # étapes du diagnostic
        RepKeep = 0                                                                     # rapports gardés par PC (0 = tous)
        DupMin = 1; DupExcl = @()                                                       # doublons : taille minimale (Mo), dossiers ignorés
        UpdRestore = $true; UpdIgnore = @()                                             # mises à jour
        SeenVer = ''                                                                    # dernière version dont les nouveautés ont été montrées
        SelfCheck = $true                                                               # cherche une nouvelle version du logiciel à chaque ouverture
        ShareMin = 15                                                                   # durée du lien du QR code (minutes)
        Anim = $true; TextSize = 100; Theme = 'dark'; DayStart = 480; NightStart = 1200   # heures en minutes depuis minuit
                                                          # apparence
    }
}
$Cfg = New-Cfg
if (Test-Path -LiteralPath $CfgFile) {
    try {
        $cj = Get-Content -LiteralPath $CfgFile -Raw -Encoding UTF8 -ErrorAction Stop | ConvertFrom-Json
        foreach ($k in @($Cfg.Keys)) {
            $pv = $cj.PSObject.Properties[$k]; if (-not $pv -or $null -eq $pv.Value) { continue }
            if ($Cfg[$k] -is [array]) { $Cfg[$k] = @($pv.Value | Where-Object { $_ }) }
            elseif ($Cfg[$k] -is [bool]) { if ($pv.Value -is [bool]) { $Cfg[$k] = $pv.Value } }
            elseif ($Cfg[$k] -is [int]) { $cv = 0; if ([int]::TryParse([string]$pv.Value, [ref]$cv) -and $cv -ge 0) { $Cfg[$k] = $cv } }
            else { $Cfg[$k] = [string]$pv.Value }
        }
    } catch {}   # fichier abîmé : réglages par défaut
}
if ($Cfg.DupMin -lt 1) { $Cfg.DupMin = 1 }; if ($Cfg.ShareMin -lt 1) { $Cfg.ShareMin = 15 }; if ($Cfg.TextSize -lt 100 -or $Cfg.TextSize -gt 120) { $Cfg.TextSize = 100 }
if ($Cfg.Theme -notin 'dark', 'light', 'auto') { $Cfg.Theme = 'dark' }
if ($Cfg.DayStart -gt 1439 -or $Cfg.NightStart -gt 1439 -or $Cfg.DayStart -eq $Cfg.NightStart) { $Cfg.DayStart = 480; $Cfg.NightStart = 1200 }
$script:CfgWarned = $false
function Save-Cfg {
    try {
        New-Item -ItemType Directory -Force (Split-Path $CfgFile) -ErrorAction Stop | Out-Null
        [IO.File]::WriteAllText($CfgFile, (ConvertTo-Json -InputObject $Cfg -Depth 4), (New-Object System.Text.UTF8Encoding($true)))
    } catch {
        if (-not $script:CfgWarned) { $script:CfgWarned = $true; [void](Show-Message ("Le réglage est appliqué, mais il n'a pas pu être enregistré :`n`n" + $_.Exception.Message) 'Warning') }
    }
}
# Icône du logiciel dans l'en-tête
try {
    $ico = Join-Path $ScriptDir 'diagnostic.ico'
    if (Test-Path -LiteralPath $ico) {
        $dec = New-Object System.Windows.Media.Imaging.IconBitmapDecoder((New-Object Uri $ico), 'None', 'OnLoad')
        $U.HdrIcon.Source = ($dec.Frames | Sort-Object { $_.PixelWidth } -Descending | Select-Object -First 1)
        $U.WelIcon.Source = $U.HdrIcon.Source
    }
} catch {}
# Petite barre « activité en cours » : animée seulement quand elle est visible (économise le processeur)
$ActAnim = New-Object System.Windows.Media.Animation.DoubleAnimation(0, 60, [TimeSpan]::FromMilliseconds(900))
$ActAnim.AutoReverse = $true; $ActAnim.RepeatBehavior = [System.Windows.Media.Animation.RepeatBehavior]::Forever
$se = New-Object System.Windows.Media.Animation.SineEase; $se.EasingMode = 'EaseInOut'; $ActAnim.EasingFunction = $se
$U.ActPanel.Add_IsVisibleChanged({
    if ($U.ActPanel.IsVisible -and $Cfg.Anim) { $U.ActMove.BeginAnimation([System.Windows.Media.TranslateTransform]::XProperty, $ActAnim) }
    else { $U.ActMove.BeginAnimation([System.Windows.Media.TranslateTransform]::XProperty, $null) }
})

# =====================================================================
#  Outils d'affichage
# =====================================================================
$bc = New-Object System.Windows.Media.BrushConverter
$ThemeReg = New-Object System.Collections.ArrayList   # pinceaux et points de dégradé à recolorer quand le thème change
$BrushCache = @{}
function Brush([string]$hex) {
    if ($BrushCache.ContainsKey($hex)) { return $BrushCache[$hex] }
    if ($hex -notmatch '^#') { return $bc.ConvertFromString($hex) }
    $b = New-Object System.Windows.Media.SolidColorBrush((Get-ThemeColor $hex))
    $BrushCache[$hex] = $b; if ($LightMap.ContainsKey($hex)) { [void]$ThemeReg.Add(@{ O = $b; Hex = $hex }) }
    return $b
}
function New-ThemeStop([string]$hex, [double]$offset) {
    $s = New-Object System.Windows.Media.GradientStop((Get-ThemeColor $hex), $offset)
    if ($LightMap.ContainsKey($hex)) { [void]$ThemeReg.Add(@{ O = $s; Hex = $hex }) }
    return $s
}
# Applique le mode sombre ou le mode jour à toute la fenêtre, sans la fermer
function Set-Theme([bool]$light) {
    $script:Light = $light
    foreach ($h in $LightMap.Keys) {
        $c = Get-ThemeColor $h; $n = $h.Substring(1).ToUpper()
        $b = [System.Windows.Media.SolidColorBrush]::new($c); $b.Freeze()   # ::new : New-Object donnerait un objet que WPF refuse comme ressource
        $Win.Resources["C_$n"] = $b; $Win.Resources["K_$n"] = $b.Color
    }
    foreach ($k in $ThemeGrads.Keys) {
        $d = $ThemeGrads[$k]; $g = [System.Windows.Media.LinearGradientBrush]::new(); $g.StartPoint = $d.A; $g.EndPoint = $d.B
        foreach ($s in $d.S) { [void]$g.GradientStops.Add((New-Object System.Windows.Media.GradientStop((Get-ThemeColor $s[0]), $s[1]))) }
        $g.Freeze(); $Win.Resources[$k] = $g
    }
    foreach ($r in $ThemeReg) { $r.O.Color = Get-ThemeColor $r.Hex }
    Set-TitleBar
}
# Mode voulu maintenant, selon le réglage et l'heure
function Test-LightWanted {
    if ($Cfg.Theme -eq 'light') { return $true }
    if ($Cfg.Theme -ne 'auto') { return $false }
    $n = Get-Date; $m = $n.Hour * 60 + $n.Minute
    if ($Cfg.DayStart -lt $Cfg.NightStart) { return ($m -ge $Cfg.DayStart -and $m -lt $Cfg.NightStart) }
    return ($m -ge $Cfg.DayStart -or $m -lt $Cfg.NightStart)
}
function Update-Theme { $w = Test-LightWanted; if ($w -ne $script:Light) { Set-Theme $w } }
# Fond en dégradé d'une couleur du thème (anthracite, ou vers la couleur du niveau). Chaque dégradé n'est créé qu'une fois.
$FillMap = @{
    '#29292C' = '#2D2D30', '#202022'; '#232325' = '#272729', '#1C1C1F'; '#323235' = '#363639', '#28282E'
    '#252D2B' = '#28282B', '#263430'; '#26302D' = '#29292D', '#2C4039'; '#21312B' = '#26322E', '#2C473E'; '#273C35' = '#29292D', '#325247'
    '#33232A' = '#302A33', '#4A2329'; '#3A2327' = '#33292F', '#552429'; '#2F2A1E' = '#2F2D2C', '#453717'; '#3A3020' = '#35302B', '#54401A'
    '#28282C' = '#28282F', '#273631'; '#27312E' = '#2A2A2E', '#2C3F38'; '#2D2640' = '#2F2D3D', '#3F2F66'
    '#3ADDA7' = '#1FA37F', '#14785E'; '#F59E0B' = '#D97706', '#92400E'; '#EF4444' = '#DC2626', '#8F1D1D'; '#A3A3A8' = '#747477', '#4D4D50'
}
$FillCache = @{}
function Fill([string]$hex) {
    if ($FillCache.ContainsKey($hex)) { return $FillCache[$hex] }
    $m = $FillMap[$hex]; if (-not $m) { return (Brush $hex) }
    $g = New-Object System.Windows.Media.LinearGradientBrush; $g.StartPoint = '0,0'; $g.EndPoint = '0,1'
    [void]$g.GradientStops.Add((New-ThemeStop $m[0] 0)); [void]$g.GradientStops.Add((New-ThemeStop $m[1] 1))
    $FillCache[$hex] = $g
    return $g
}
# Contour complet d'une carte, avec un liseré de couleur de 3 px à gauche (à utiliser avec BorderThickness 3,1,1,1)
function SideEdge([string]$hex) {
    $k = "edge$hex"; if ($FillCache.ContainsKey($k)) { return $FillCache[$k] }
    $g = New-Object System.Windows.Media.LinearGradientBrush; $g.MappingMode = 'Absolute'; $g.StartPoint = '0,0'; $g.EndPoint = '4,0'
    foreach ($s in @(@($hex, 0), @($hex, 0.8), @('#545458', 0.8), @('#545458', 1))) { [void]$g.GradientStops.Add((New-ThemeStop $s[0] $s[1])) }
    $FillCache[$k] = $g
    return $g
}
$LvlInfo = @{
    'Critique'  = @{ Label = 'Problème';   Fg = '#F87171'; Bg = '#33232A'; Bar = '#EF4444'; Rank = 0 }
    'Attention' = @{ Label = 'À vérifier'; Fg = '#FBBF24'; Bg = '#2F2A1E'; Bar = '#F59E0B'; Rank = 1 }
    'Info'      = @{ Label = 'Info';       Fg = '#CFE3DB'; Bg = '#28282C'; Bar = '#2FCF9C'; Rank = 2 }
    'OK'        = @{ Label = 'OK';         Fg = '#CDEFE2'; Bg = '#21312B'; Bar = '#3ADDA7'; Rank = 3 }
}
$ColorHex = @{ Green = '#CDEFE2'; Yellow = '#FBBF24'; Red = '#F87171'; DarkGray = '#A3A3A8'; Gray = '#B2B2B7'; White = '#EBEBEC'; DarkGreen = '#CDEFE2'; Cyan = '#F0F4F2' }
# « 3 élément(s) » s'affiche « 3 éléments », et « 1 élément(s) » s'affiche « 1 élément »
$PluralEval = [System.Text.RegularExpressions.MatchEvaluator] { param($m) $x = $(if ([double]($m.Groups[1].Value -replace '\s', '') -ge 2) { 's' } else { '' }); return $m.Value.Replace('(s)', $x).Replace('brutal(aux)', $(if ($x) { 'brutaux' } else { 'brutal' })) }
function Format-Plural([string]$t) {
    if ($t.IndexOf('(s)') -lt 0) { return $t }
    return [regex]::Replace($t, '(\d+)([^\d\r\n.:;!?]*)', $PluralEval)
}
function Text([string]$t, [double]$size = 14, [string]$color = '#EBEBEC', [string]$weight = 'Normal') {
    $tb = New-Object System.Windows.Controls.TextBlock
    $tb.Text = (Format-Plural $t); $tb.FontSize = $size; $tb.Foreground = (Brush $color); $tb.FontWeight = $weight
    $tb.TextWrapping = 'Wrap'
    $tb.VerticalAlignment = 'Center'   # tout texte est centré verticalement sur sa ligne
    $tb.LineHeight = [math]::Round($size * 1.45)
    return $tb
}
# Même interligne pour les textes de la fenêtre qui passent à la ligne
function Set-LineHeights($el) {
    if ($el -is [System.Windows.Controls.TextBlock] -and $el.TextWrapping -eq 'Wrap' -and [double]::IsNaN($el.LineHeight)) {
        $el.LineHeight = [math]::Round($el.FontSize * 1.45)
    }
    if ($el -is [System.Windows.DependencyObject]) {
        foreach ($c in [System.Windows.LogicalTreeHelper]::GetChildren($el)) { if ($c -is [System.Windows.DependencyObject]) { Set-LineHeights $c } }
    }
}
Set-LineHeights $Win

# Barre de progression : la valeur glisse au lieu de sauter
function Set-Bar($pb, [double]$v) {
    $an = New-Object System.Windows.Media.Animation.DoubleAnimation($v, [TimeSpan]::FromMilliseconds(350))
    $an.EasingFunction = New-Object System.Windows.Media.Animation.QuadraticEase
    $pb.BeginAnimation([System.Windows.Controls.ProgressBar]::ValueProperty, $an)
}

# =====================================================================
#  Boîte de dialogue du logiciel (dans la fenêtre, aux couleurs du thème)
#  Show-Message garde le même usage : renvoie 'Yes', 'No' ou 'OK'.
# =====================================================================
$DlgKinds = @{
    'Information' = @{ Icon = 'i'; Bg = '#26302D'; Fg = '#F0F4F2'; Title = 'Diagnostic PC' }
    'Question'    = @{ Icon = '?'; Bg = '#26302D'; Fg = '#F0F4F2'; Title = 'Diagnostic PC' }
    'Warning'     = @{ Icon = '!'; Bg = '#3A3020'; Fg = '#FBBF24'; Title = 'Attention' }
    'Error'       = @{ Icon = '×'; Bg = '#3A2327'; Fg = '#F87171'; Title = 'Un problème est survenu' }
}
function Show-Message([string]$text, [string]$icon = 'Information', [string]$buttons = 'OK', [string]$yes = '', [string]$no = '', [switch]$Danger) {
    if (-not $Win.IsLoaded) { return [string][System.Windows.MessageBox]::Show($text, 'Diagnostic PC', $buttons, $icon) }
    # Un message est déjà affiché (une tâche de fond vient de finir) : il est mis de côté, puis remis après celui-ci
    $prev = $null
    if ($U.DlgOverlay.Visibility -eq 'Visible' -and $script:DlgFrame -and $script:DlgFrame.Continue) {
        $prev = @{ Title = $U.DlgTitle.Text; Text = $U.DlgText.Text; Vis = $U.DlgText.Visibility; Icon = $U.DlgIcon.Text; Fg = $U.DlgIcon.Foreground; Bg = $U.DlgIconBg.Background; Btn = @($U.DlgButtons.Children); Frame = $script:DlgFrame; Cancel = $script:DlgCancel }
    }
    $k = $DlgKinds[$icon]; if (-not $k) { $k = $DlgKinds['Information'] }
    $text = Format-Plural $text
    # Le premier paragraphe sert de titre quand il y en a plusieurs
    $title = $k.Title; $body = $text
    $i = $text.IndexOf("`n`n")
    if ($i -gt 0) { $title = $text.Substring(0, $i).Trim(); $body = $text.Substring($i + 2).Trim() }
    $U.DlgTitle.Text = $title; $U.DlgText.Text = $body
    $U.DlgText.Visibility = $(if ($body -and $body -ne $title) { 'Visible' } else { 'Collapsed' })
    $U.DlgIcon.Text = $k.Icon; $U.DlgIcon.Foreground = (Brush $k.Fg); $U.DlgIconBg.Background = (Fill $k.Bg)
    $U.DlgButtons.Children.Clear()
    $script:DlgResult = $null
    $frame = New-Object System.Windows.Threading.DispatcherFrame
    $script:DlgFrame = $frame
    $mk = {
        param($label, $result, $style)
        $b = New-Object System.Windows.Controls.Button
        $b.Content = $label; $b.Style = $Win.FindResource($style); $b.Tag = $result; $b.MinWidth = 120; $b.Margin = '10,0,0,0'
        $b.Add_Click({ param($x, $e) $script:DlgResult = [string]$x.Tag; $script:DlgFrame.Continue = $false })
        [void]$U.DlgButtons.Children.Add($b)
        $b
    }
    if ($buttons -eq 'YesNo') {
        if (-not $yes) { $yes = 'Oui' }; if (-not $no) { $no = 'Non' }
        [void](& $mk $no 'No' 'Ghost')
        $yb = & $mk $yes 'Yes' $(if ($Danger) { 'DangerFill' } else { 'Primary' })
        $script:DlgCancel = 'No'
    } else {
        if (-not $yes) { $yes = 'OK' }
        $yb = & $mk $yes 'OK' 'Primary'
        $script:DlgCancel = 'OK'
    }
    $U.DlgOverlay.Visibility = 'Visible'
    $an = New-Object System.Windows.Media.Animation.DoubleAnimation(0.92, 1, [TimeSpan]::FromMilliseconds(180))
    $an.EasingFunction = New-Object System.Windows.Media.Animation.QuadraticEase
    $U.DlgScale.BeginAnimation([System.Windows.Media.ScaleTransform]::ScaleXProperty, $an)
    $U.DlgScale.BeginAnimation([System.Windows.Media.ScaleTransform]::ScaleYProperty, $an)
    $U.DlgOverlay.Opacity = 0
    $U.DlgOverlay.BeginAnimation([System.Windows.UIElement]::OpacityProperty, (New-Object System.Windows.Media.Animation.DoubleAnimation(0, 1, [TimeSpan]::FromMilliseconds(160))))
    [void]$yb.Focus()
    # Attend la réponse sans bloquer l'affichage de la fenêtre
    [System.Windows.Threading.Dispatcher]::PushFrame($frame)
    $answer = $(if ($script:DlgResult) { $script:DlgResult } else { $script:DlgCancel })
    if ($prev -and -not $script:WinClosed) {
        $U.DlgTitle.Text = $prev.Title; $U.DlgText.Text = $prev.Text; $U.DlgText.Visibility = $prev.Vis
        $U.DlgIcon.Text = $prev.Icon; $U.DlgIcon.Foreground = $prev.Fg; $U.DlgIconBg.Background = $prev.Bg
        $U.DlgButtons.Children.Clear(); foreach ($b in $prev.Btn) { [void]$U.DlgButtons.Children.Add($b) }
    } else { $U.DlgOverlay.Visibility = 'Collapsed' }
    if ($prev) { $script:DlgFrame = $prev.Frame; $script:DlgCancel = $prev.Cancel; $script:DlgResult = $null; if ($script:WinClosed) { $prev.Frame.Continue = $false } }
    return $answer
}
# Fenêtre fermée pendant qu'un message attend une réponse : le message est abandonné, sinon le logiciel resterait ouvert sans fenêtre
$script:WinClosed = $false
$Win.Add_Closed({ $script:WinClosed = $true; if ($script:DlgFrame) { $script:DlgFrame.Continue = $false } })
# Échap = « Non » / « OK »
$Win.Add_PreviewKeyDown({
    param($x, $e)
    if ($U.DlgOverlay.Visibility -eq 'Visible' -and $e.Key -eq 'Escape' -and $script:DlgFrame) {
        $script:DlgResult = $script:DlgCancel; $script:DlgFrame.Continue = $false; $e.Handled = $true
    }
})
# Changement d'écran : l'écran choisi apparaît en fondu, en glissant légèrement vers le haut (animation courte, sans coût au repos)
$ViewFade = New-Object System.Windows.Media.Animation.DoubleAnimation(0, 1, [TimeSpan]::FromMilliseconds(180))
$ViewSlide = New-Object System.Windows.Media.Animation.DoubleAnimation(8, 0, [TimeSpan]::FromMilliseconds(220))
$qe = New-Object System.Windows.Media.Animation.QuadraticEase; $qe.EasingMode = 'EaseOut'; $ViewFade.EasingFunction = $qe; $ViewSlide.EasingFunction = $qe
function Show-View([string]$name) {
    foreach ($v in 'vHome', 'vRun', 'vPlan', 'vDetail', 'vUsers', 'vReports', 'vResults', 'vDup', 'vPc', 'vUpd', 'vApps', 'vStart', 'vDisk', 'vUsb', 'vSet', 'vNews') {
        $el = $U[$v]
        if ($v -ne $name) { $el.Visibility = 'Collapsed'; continue }
        if ($el.Visibility -eq 'Visible') { continue }
        $el.Visibility = 'Visible'
        if (-not $Cfg.Anim) { continue }
        if (-not ($el.RenderTransform -is [System.Windows.Media.TranslateTransform])) { $el.RenderTransform = New-Object System.Windows.Media.TranslateTransform }
        $el.BeginAnimation([System.Windows.UIElement]::OpacityProperty, $ViewFade)
        $el.RenderTransform.BeginAnimation([System.Windows.Media.TranslateTransform]::YProperty, $ViewSlide)
    }
}

$PartNames = @('Virus et programmes malveillants', 'État de santé du PC', 'Internet et mises à jour', 'Fichiers inutiles', 'Plan d''action')
# Icône de l'application (barre des tâches, Alt+Tab, coin de la fenêtre)
try { $Win.Icon = [System.Windows.Media.Imaging.BitmapFrame]::Create((New-Object Uri (Join-Path $ScriptDir 'diagnostic.ico'))) } catch {}
# Barre de titre de Windows : fond graphite, texte gris clair, liseré discret (Windows 11 ; ignoré sur Windows 10)
try {
    Add-Type -Namespace DiagPC -Name Dwm -MemberDefinition '[DllImport("dwmapi.dll")] public static extern int DwmSetWindowAttribute(System.IntPtr h, int a, ref int v, int s);' -ErrorAction Stop
    $DwmOk = $true
    $Win.Add_SourceInitialized({ Set-TitleBar })
} catch { $DwmOk = $false }
function Set-TitleBar {
    if (-not $DwmOk) { return }
    try {
        $h = (New-Object System.Windows.Interop.WindowInteropHelper($Win)).Handle
        if ($h -eq [IntPtr]::Zero) { return }   # fenêtre pas encore créée
        # Couleurs au format 0x00BBGGRR : fond, texte, bordure (sombre : #0D0D0F, #CBCBD0, #343437 ; jour : #DADADD, #323236, #A7A7AD)
        $tc = $(if ($script:Light) { @(0, 0x00DDDADA, 0x00363232, 0x00ADA7A7) } else { @(1, 0x000F0D0D, 0x00D0CBCB, 0x00373434) })
        foreach ($a in @(@(20, $tc[0]), @(35, $tc[1]), @(36, $tc[2]), @(34, $tc[3]), @(33, 1))) { $v = [int]$a[1]; [void][DiagPC.Dwm]::DwmSetWindowAttribute($h, [int]$a[0], [ref]$v, 4) }
    } catch {}
}
$U.Footer.Text = "© $((Get-Date).Year) $Author  ·  Tous droits réservés"
$U.HdrRightText.Text = $(if ($isAdmin) { "Administrateur  ·  $Version" } else { "Session standard  ·  $Version" }); $U.SideMachine.Text = $env:COMPUTERNAME; $U.SideMachine.ToolTip = $env:COMPUTERNAME
# Hauteur des onglets : ils tiennent tous sans défiler, même dans une petite fenêtre
$Win.Resources['TabH'] = [double]36
function Set-TabHeight {
    $n = 0; $used = 0.0
    foreach ($c in $U.TabBar.Children) {
        if ($c.Visibility -ne 'Visible') { continue }
        if ($c -is [System.Windows.Controls.RadioButton]) { $n++ } else { $used += $c.ActualHeight + $c.Margin.Top + $c.Margin.Bottom }
    }
    if (-not $n -or $U.TabScroll.ActualHeight -le 0) { return }
    $h = [math]::Max(25.0, [math]::Min(40.0, [math]::Floor(($U.TabScroll.ActualHeight - $used) / $n) - 2))
    if ($Win.Resources['TabH'] -ne $h) { $Win.Resources['TabH'] = [double]$h }
}
$U.TabScroll.Add_SizeChanged({ Set-TabHeight }); $U.TabNews.Add_IsVisibleChanged({ Set-TabHeight })
# Date et heure du PC : en-tête et page d'accueil, mises à jour pile au changement de minute
$FrCulture = [Globalization.CultureInfo]::GetCultureInfo('fr-FR')
function Update-Clock {
    $n = Get-Date
    $d = $n.ToString('dddd d MMMM yyyy', $FrCulture); $d = $d.Substring(0, 1).ToUpper() + $d.Substring(1)
    $U.ClockDate.Text = $d; $U.ClockTime.Text = $n.ToString('HH:mm')
    $clockTimer.Interval = [TimeSpan]::FromMilliseconds([math]::Max(200, 60000 - ($n.Second * 1000 + $n.Millisecond) + 50))
}
$clockTimer = New-Object System.Windows.Threading.DispatcherTimer
$clockTimer.Add_Tick({ Update-Clock; Update-Theme })   # mode auto : le thème suit l'heure
Update-Clock; $clockTimer.Start()

# --- Tracé d'électrocardiogramme entre les pastilles de la frise ---
# Un battement au milieu de chaque demi-liaison. Un second tracé, plus clair, est masqué par un dégradé
# qui glisse de gauche à droite : on voit un « bip » lumineux parcourir la courbe, comme sur un moniteur.
$EcgGeo = [System.Windows.Media.Geometry]::Parse('M0,12 L36,12 L41,9.5 L45,12 L49,12 L52,1 L56,23 L59,12 L64,12 L69,8.5 L75,12 L100,12')
$EcgGeo.Freeze()
function New-EcgTrace {
    $root = New-Object System.Windows.Controls.Grid; $root.Height = 24; $root.VerticalAlignment = 'Center'; $root.Margin = '-1,0,-1,0'
    $mk = {
        param($color, $thick)
        $p = New-Object System.Windows.Shapes.Path
        $p.Data = $EcgGeo; $p.Stretch = 'Fill'; $p.Stroke = (Brush $color); $p.StrokeThickness = $thick
        $p.StrokeLineJoin = 'Round'; $p.StrokeStartLineCap = 'Round'; $p.StrokeEndLineCap = 'Round'; $p.SnapsToDevicePixels = $false
        $p
    }
    $base = & $mk '#3D3D40' 1.4
    $glow = & $mk '#E9F3EF' 2.1
    $mask = New-Object System.Windows.Media.LinearGradientBrush; $mask.StartPoint = '0,0.5'; $mask.EndPoint = '1,0.5'
    foreach ($s in @(@(0, '#00FFFFFF'), @(0.05, '#00FFFFFF'), @(0.38, '#88FFFFFF'), @(0.5, '#FFFFFFFF'), @(0.515, '#00FFFFFF'), @(1, '#00FFFFFF'))) {
        [void]$mask.GradientStops.Add((New-Object System.Windows.Media.GradientStop([System.Windows.Media.ColorConverter]::ConvertFromString($s[1]), $s[0])))
    }
    $tr = New-Object System.Windows.Media.TranslateTransform(-0.6, 0); $mask.RelativeTransform = $tr
    $glow.OpacityMask = $mask; $glow.Visibility = 'Collapsed'
    [void]$root.Children.Add($base); [void]$root.Children.Add($glow)
    return @{ Root = $root; Base = $base; Glow = $glow; Tr = $tr }
}
# Lance le « bip » : il traverse le tracé entre $from et $to secondes, sur un cycle de $period secondes
function Start-Ecg($e, [double]$from, [double]$to, [double]$period, $repeat) {
    if (-not $Cfg.Anim) { return }
    $a = New-Object System.Windows.Media.Animation.DoubleAnimationUsingKeyFrames
    $a.Duration = [TimeSpan]::FromSeconds($period)
    $a.RepeatBehavior = $repeat
    [System.Windows.Media.Animation.Timeline]::SetDesiredFrameRate($a, 24)   # 24 images/s suffisent : bien moins de processeur
    foreach ($k in @(@(0, -0.6), @($from, -0.6), @($to, 0.6), @($period, 0.6))) {
        [void]$a.KeyFrames.Add((New-Object System.Windows.Media.Animation.LinearDoubleKeyFrame([double]$k[1], [System.Windows.Media.Animation.KeyTime]::FromTimeSpan([TimeSpan]::FromSeconds($k[0])))))
    }
    $e.Glow.Visibility = 'Visible'
    $e.Tr.BeginAnimation([System.Windows.Media.TranslateTransform]::XProperty, $a)
}
function Stop-Ecg($e) { $e.Tr.BeginAnimation([System.Windows.Media.TranslateTransform]::XProperty, $null); $e.Glow.Visibility = 'Collapsed' }

# --- Frise chronologique des 5 parties (accueil du diagnostic et pendant l'analyse) ---
# Chaque partie : un trait de liaison à gauche et à droite, une pastille numérotée au centre, le nom dessous
function New-TimelineCell([int]$i, [int]$total, [double]$labSize) {
    $g = New-Object System.Windows.Controls.Grid
    $r1 = New-Object System.Windows.Controls.RowDefinition; $r1.Height = 'Auto'; [void]$g.RowDefinitions.Add($r1)
    [void]$g.RowDefinitions.Add((New-Object System.Windows.Controls.RowDefinition))
    $line = New-Object System.Windows.Controls.Grid; $line.Height = 30
    foreach ($k in 0, 1) { [void]$line.ColumnDefinitions.Add((New-Object System.Windows.Controls.ColumnDefinition)) }
    $lineL = New-EcgTrace; $lineR = New-EcgTrace
    [System.Windows.Controls.Grid]::SetColumn($lineR.Root, 1)
    if ($i -eq 0) { $lineL.Root.Visibility = 'Hidden' }; if ($i -eq $total - 1) { $lineR.Root.Visibility = 'Hidden' }
    [void]$line.Children.Add($lineL.Root); [void]$line.Children.Add($lineR.Root)
    $dot = New-Object System.Windows.Controls.Border
    $dot.Width = 30; $dot.Height = 30; $dot.CornerRadius = 10; $dot.BorderThickness = 1.5; $dot.HorizontalAlignment = 'Center'
    [System.Windows.Controls.Grid]::SetColumnSpan($dot, 2)
    $num = Text ([string]($i + 1)) 13 '#F0F4F2' 'SemiBold'; $num.HorizontalAlignment = 'Center'; $num.TextAlignment = 'Center'
    $dot.Child = $num
    [void]$line.Children.Add($dot)
    [void]$g.Children.Add($line)
    $lab = Text $PartNames[$i] $labSize '#CBCBD0'; $lab.TextAlignment = 'Center'; $lab.HorizontalAlignment = 'Center'; $lab.VerticalAlignment = 'Top'; $lab.Margin = '6,8,6,0'
    [System.Windows.Controls.Grid]::SetRow($lab, 1)
    [void]$g.Children.Add($lab)
    return @{ Root = $g; Dot = $dot; Num = $num; Lab = $lab; L = $lineL.Base; R = $lineR.Base; EL = $lineL; ER = $lineR }
}
# --- Accueil : la frise des 5 parties, toutes « à venir » ---
$script:HomeCells = @()
for ($i = 0; $i -lt $PartNames.Count; $i++) {
    $c = New-TimelineCell $i $PartNames.Count 13.5; $script:HomeCells += , $c
    $c.Dot.Background = (Fill '#29292C'); $c.Dot.BorderBrush = (Brush '#3ADDA7')
    $c.L.Stroke = (Brush '#4B5F58'); $c.R.Stroke = (Brush '#4B5F58')
    [void]$U.HomeParts.Children.Add($c.Root)
}
function Update-HomeInfo {
    $info = "Machine : $env:COMPUTERNAME"
    try {
        $hf = Join-Path $Root ('Rapports\Historique\' + $env:COMPUTERNAME + '.json')
        $last = @((Get-Content -LiteralPath $hf -Raw -ErrorAction Stop | ConvertFrom-Json) | ForEach-Object { $_ }) | Select-Object -Last 1
        if ($last) {
            $d = [datetime]$last.Date; $ago = [int]((Get-Date) - $d).TotalDays
            $t = "il y a $ago jour$(if ($ago -gt 1) { 's' })"; if ($ago -eq 0) { $t = 'aujourd''hui' }
            $info += "   ·   Dernier diagnostic : $t, note $($last.Score)/100"
        } else { $info += '   ·   Premier diagnostic sur ce PC' }
    } catch { $info += '   ·   Premier diagnostic sur ce PC' }
    $U.HomeInfo.Text = $info
}
Update-HomeInfo

# --- Pendant l'analyse : la frise montre les parties faites, en cours et à venir ---
$script:PartRows = @()
foreach ($i in 0..4) {
    $c = New-TimelineCell $i 5 12.5
    [void]$U.PartsPanel.Children.Add($c.Root)
    $script:PartRows += , $c
}
function Set-Part([int]$no) {
    for ($i = 0; $i -lt 5; $i++) {
        $r = $script:PartRows[$i]
        Stop-Ecg $r.EL; Stop-Ecg $r.ER
        if ($i + 1 -lt $no) {
            $r.Dot.Background = (Fill '#3ADDA7'); $r.Dot.BorderBrush = (Brush '#3ADDA7'); $r.Num.Text = '✓'; $r.Num.Foreground = (Brush '#FFFFFF')
            $r.Lab.Foreground = (Brush '#CDEFE2'); $r.Lab.FontWeight = 'Normal'
            $r.L.Stroke = (Brush '#3ADDA7'); $r.R.Stroke = (Brush '#3ADDA7')
        } elseif ($i + 1 -eq $no) {
            $r.Dot.Background = (Fill '#29292C'); $r.Dot.BorderBrush = (Brush '#3ADDA7'); $r.Num.Text = [string]($i + 1); $r.Num.Foreground = (Brush '#CDEFE2')
            $r.Lab.Foreground = (Brush '#EBEBEC'); $r.Lab.FontWeight = 'SemiBold'
            $r.L.Stroke = (Brush '#3ADDA7'); $r.R.Stroke = (Brush '#4B5F58')
            Start-Ecg $r.EL 0 0.55 1.5 ([System.Windows.Media.Animation.RepeatBehavior]::Forever)
            Start-Ecg $r.ER 0.55 1.1 1.5 ([System.Windows.Media.Animation.RepeatBehavior]::Forever)
            continue
        } else {
            $r.Dot.Background = (Fill '#29292C'); $r.Dot.BorderBrush = (Brush '#555558'); $r.Num.Text = [string]($i + 1); $r.Num.Foreground = (Brush '#A3A3A8')
            $r.Lab.Foreground = (Brush '#A3A3A8'); $r.Lab.FontWeight = 'Normal'
            $r.L.Stroke = (Brush '#3D3D40'); $r.R.Stroke = (Brush '#3D3D40')
        }
    }
}
Set-Part 0

# --- Liste des étapes de la partie en cours ---
$script:StepRows = @()
function Build-Steps([string[]]$names) {
    $U.StepsPanel.Children.Clear()
    $script:StepRows = @()
    $script:StepCount = Text '' 13 '#F0F4F2' 'SemiBold'; $script:StepCount.Margin = '0,0,0,8'; $script:StepCount.Visibility = 'Collapsed'; [void]$U.StepsPanel.Children.Add($script:StepCount)
    foreach ($n in $names) {
        $g = New-Object System.Windows.Controls.Grid
        $g.Margin = '0,0,0,2'; $g.MinHeight = 38
        foreach ($w in 30, -1, 190, 52) {
            $cd = New-Object System.Windows.Controls.ColumnDefinition
            if ($w -gt 0) { $cd.Width = $w }
            $g.ColumnDefinitions.Add($cd)
        }
        $gl = Text '○' 15 '#8C8C91' 'SemiBold'; $gl.VerticalAlignment = 'Center'
        $nm = Text $n 14 '#A3A3A8'; $nm.VerticalAlignment = 'Center'; $nm.Margin = '0,0,12,0'
        $pb = New-Object System.Windows.Controls.ProgressBar
        $pb.Maximum = 100; $pb.Value = 0; $pb.VerticalAlignment = 'Center'
        $pb.Height = 10
        $pc = Text '' 12.5 '#A3A3A8' 'SemiBold'; $pc.VerticalAlignment = 'Center'; $pc.TextAlignment = 'Right'
        [System.Windows.Controls.Grid]::SetColumn($nm, 1)
        [System.Windows.Controls.Grid]::SetColumn($pb, 2)
        [System.Windows.Controls.Grid]::SetColumn($pc, 3)
        foreach ($e in $gl, $nm, $pb, $pc) { [void]$g.Children.Add($e) }
        [void]$U.StepsPanel.Children.Add($g)
        $script:StepRows += , @{ Glyph = $gl; Name = $nm; Bar = $pb; Pct = $pc; Row = $g; End = $false }
    }
}
# Une étape terminée s'efface pour laisser la place aux suivantes. Une étape en échec reste affichée.
function Hide-DoneStep($r) {
    if ($r.End) { return }; $r.End = $true
    $k = New-Object System.Windows.Threading.DispatcherTimer; $k.Interval = [TimeSpan]::FromMilliseconds(700); $k.Tag = $r
    $k.Add_Tick({ param($s, $e) $s.Stop(); if ($s.Tag.End) { $s.Tag.Row.Visibility = 'Collapsed' }; Update-StepCount })
    if ($Cfg.Anim) { $an = New-Object System.Windows.Media.Animation.DoubleAnimation(1, 0, [TimeSpan]::FromMilliseconds(300)); $an.BeginTime = [TimeSpan]::FromMilliseconds(380); $r.Row.BeginAnimation([System.Windows.UIElement]::OpacityProperty, $an) }
    $k.Start()
}
function Update-StepCount {
    $n = @($script:StepRows | Where-Object { $_.End }).Count; $all = @($script:StepRows).Count; if (-not $script:StepCount) { return }
    $script:StepCount.Text = $(if ($n -eq 1) { "✓  1 étape terminée sur $all" } else { "✓  $n étapes terminées sur $all" })
    $script:StepCount.Visibility = $(if ($n) { 'Visible' } else { 'Collapsed' })
}
function Set-Step($d) {
    if ($d.I -lt 0 -or $d.I -ge $script:StepRows.Count) { return }
    $r = $script:StepRows[$d.I]
    switch ($d.State) {
        'run'  { $r.Glyph.Text = '●'; $r.Glyph.Foreground = (Brush '#F0F4F2'); $r.Name.Foreground = (Brush '#EBEBEC'); $r.Name.FontWeight = 'SemiBold'; $r.Bar.Tag = $(if ($Cfg.Anim) { 'run' } else { '' }); $r.Bar.Foreground = $Win.FindResource('Accent'); Set-Bar $r.Bar $d.Pct; $r.Pct.Text = "$($d.Pct) %" }
        'done' { $r.Glyph.Text = '✓'; $r.Glyph.Foreground = (Brush '#F0F4F2'); $r.Name.Foreground = (Brush '#EBEBEC'); $r.Name.FontWeight = 'Normal'; $r.Bar.Tag = $null; $r.Bar.Foreground = $Win.FindResource('Accent'); Set-Bar $r.Bar 100; $r.Pct.Text = '100 %' }
        'fail' { $r.Glyph.Text = '✕'; $r.Glyph.Foreground = (Brush '#EF4444'); $r.Name.Foreground = (Brush '#F87171'); $r.Name.FontWeight = 'Normal'; $r.Bar.Tag = $null; $r.Bar.Foreground = $Win.FindResource('DangerGrad'); Set-Bar $r.Bar 100; $r.Pct.Text = 'échec' }
        'skip' { $r.Glyph.Text = '–'; $r.Glyph.Foreground = (Brush '#8C8C91'); $r.Name.Foreground = (Brush '#8C8C91'); $r.Name.FontWeight = 'Normal'; $r.Bar.Tag = $null; Set-Bar $r.Bar 0; $r.Pct.Text = 'ignorée' }
        default { $r.Glyph.Text = '○'; $r.Bar.Tag = $null; Set-Bar $r.Bar 0; $r.Pct.Text = '' }
    }
    if ($d.State -in 'done', 'skip') { Hide-DoneStep $r }
    elseif ($r.End) { $r.End = $false; $r.Row.BeginAnimation([System.Windows.UIElement]::OpacityProperty, $null); $r.Row.Visibility = 'Visible'; Update-StepCount }
}

# --- Journal et messages importants ---
$script:LogLines = New-Object System.Collections.Generic.List[string]
function Add-Log([string]$t) {
    $script:LogLines.Add($t)
    if ($U.LogExp.IsExpanded) { $U.LogBox.AppendText($t + "`r`n"); $U.LogBox.ScrollToEnd() }
}
$U.LogExp.Add_Expanded({
    $U.LogBox.Text = (($script:LogLines | Select-Object -Last 3000) -join "`r`n") + "`r`n"
    $U.LogBox.ScrollToEnd()
})
function Add-Result($d) {
    $col = $ColorHex[[string]$d.Color]; if (-not $col) { $col = '#EBEBEC' }
    $bg = '#323235'
    switch ([string]$d.Color) { 'Green' { $bg = '#21312B' } 'Yellow' { $bg = '#2F2A1E' } 'Red' { $bg = '#33232A' } }
    $b = New-Object System.Windows.Controls.Border
    $b.CornerRadius = 14; $b.Background = (Fill $bg); $b.Padding = '12,7'; $b.Margin = '0,0,0,6'
    $b.Child = (Text $d.Text 13.5 $col 'SemiBold')
    [void]$U.ResultsPanel.Children.Add($b)
    while ($U.ResultsPanel.Children.Count -gt 2) { $U.ResultsPanel.Children.RemoveAt(0) }
}

# =====================================================================
#  Plan d'action
# =====================================================================
$script:Actions = $null
$script:PlanRows = @()
function Get-OnCount($a) { return @($a.Items | Where-Object { $_.On }).Count }
function Update-PlanRow($row) {
    $a = $row.Action
    $row.Check.IsChecked = [bool]$a.On
    if ($row.Count) {
        $row.Count.Text = ('{0} sur {1} choisis' -f (Get-OnCount $a), $a.Items.Count)
    }
}
function Build-Plan {
    $U.PlanPanel.Children.Clear()
    $script:PlanRows = @()
    foreach ($a in $script:Actions) {
        $card = New-Object System.Windows.Controls.Border
        $card.CornerRadius = 14; $card.BorderBrush = (Brush '#545458'); $card.BorderThickness = 1
        $card.Padding = '16,12'; $card.Margin = '0,0,0,10'; $card.Background = (Fill '#29292C')
        $g = New-Object System.Windows.Controls.Grid
        foreach ($w in 'Auto', '*', 'Auto') {
            $cd = New-Object System.Windows.Controls.ColumnDefinition
            $cd.Width = (New-Object System.Windows.GridLengthConverter).ConvertFromString($w)
            $g.ColumnDefinitions.Add($cd)
        }
        $cb = New-Object System.Windows.Controls.CheckBox
        $cb.VerticalAlignment = 'Center'; $cb.Margin = '0,0,14,0'; $cb.Tag = $a
        $cb.LayoutTransform = New-Object System.Windows.Media.ScaleTransform(1.3, 1.3)
        $sp = New-Object System.Windows.Controls.StackPanel
        [void]$sp.Children.Add((Text $a.Title 15 '#EBEBEC' 'SemiBold'))
        $hint = Text $a.Hint 13 '#A3A3A8'; $hint.Margin = '0,3,0,0'
        [void]$sp.Children.Add($hint)
        [System.Windows.Controls.Grid]::SetColumn($sp, 1)
        [void]$g.Children.Add($cb); [void]$g.Children.Add($sp)
        $row = @{ Action = $a; Check = $cb; Count = $null }
        if ($a.Items.Count) {
            $rp = New-Object System.Windows.Controls.StackPanel
            $rp.VerticalAlignment = 'Center'; $rp.Margin = '14,0,0,0'
            $bt = New-Object System.Windows.Controls.Button
            $bt.Style = $Win.FindResource('Ghost'); $bt.Content = 'Choisir…'; $bt.Tag = $a
            $bt.Add_Click({ param($s, $e) Show-Detail $s.Tag })
            $cnt = Text '' 12 '#A3A3A8'; $cnt.HorizontalAlignment = 'Center'; $cnt.Margin = '0,4,0,0'
            [void]$rp.Children.Add($bt); [void]$rp.Children.Add($cnt)
            [System.Windows.Controls.Grid]::SetColumn($rp, 2)
            [void]$g.Children.Add($rp)
            $row.Count = $cnt
        }
        $card.Child = $g
        [void]$U.PlanPanel.Children.Add($card)
        $script:PlanRows += , $row
        Update-PlanRow $row
        $cb.Add_Click({
            param($s, $e)
            $a = $s.Tag; $a.On = [bool]$s.IsChecked
            if ($a.On -and $a.Items.Count -and -not (Get-OnCount $a)) { foreach ($it in $a.Items) { $it.On = $true } }
            foreach ($r in $script:PlanRows) { if ($r.Action -eq $a) { Update-PlanRow $r } }
        })
    }
}
$script:DetAction = $null
function Update-DetCount { $U.DetCount.Text = ('{0} sur {1} choisis' -f (Get-OnCount $script:DetAction), $script:DetAction.Items.Count) }
function Show-Detail($a) {
    $script:DetAction = $a
    $U.DetTitle.Text = $a.Title
    $U.DetSub.Text = $a.Hint
    $U.DetPanel.Children.Clear()
    foreach ($it in $a.Items) {
        $cb = New-Object System.Windows.Controls.CheckBox
        $tb = Text $it.Label 13.5 '#E1E1E5'
        $cb.Content = $tb; $cb.IsChecked = [bool]$it.On; $cb.Tag = $it; $cb.Margin = '0,5'
        $cb.Add_Click({ param($s, $e) $s.Tag.On = [bool]$s.IsChecked; Update-DetCount })
        [void]$U.DetPanel.Children.Add($cb)
    }
    Update-DetCount
    Show-View 'vDetail'
}
function Set-DetAll([bool]$on) {
    foreach ($cb in $U.DetPanel.Children) { $cb.IsChecked = $on; $cb.Tag.On = $on }
    Update-DetCount
}
$U.BtnDetAll.Add_Click({ Set-DetAll $true })
$U.BtnDetNone.Add_Click({ Set-DetAll $false })
$U.BtnDetBack.Add_Click({
    $a = $script:DetAction
    $a.On = ((Get-OnCount $a) -gt 0)
    foreach ($r in $script:PlanRows) { Update-PlanRow $r }
    Show-View 'vPlan'
})
$U.BtnAll.Add_Click({
    foreach ($a in $script:Actions) {
        $a.On = $true
        if ($a.Items.Count -and -not (Get-OnCount $a)) { foreach ($it in $a.Items) { $it.On = $true } }
    }
    foreach ($r in $script:PlanRows) { Update-PlanRow $r }
})
$U.BtnNone.Add_Click({
    foreach ($a in $script:Actions) { $a.On = $false }
    foreach ($r in $script:PlanRows) { Update-PlanRow $r }
})
$U.BtnLaunch.Add_Click({
    $n = @($script:Actions | Where-Object { $_.On -and (-not $_.Items.Count -or (Get-OnCount $_)) }).Count
    if (-not $n) {
        if ((Show-Message 'Aucune action n''est cochée. Passer directement aux résultats ?' 'Question' 'YesNo') -ne 'Yes') { return }
        $script:Sync.PlanAnswer = $false
    } else { $script:Sync.PlanAnswer = $true }
    $U.PhaseTitle.Text = 'Préparation…'
    Show-View 'vRun'
})
$U.BtnSkip.Add_Click({
    if ((Show-Message 'Ne faire aucune action et passer directement aux résultats ?' 'Question' 'YesNo') -ne 'Yes') { return }
    $script:Sync.PlanAnswer = $false
    $U.PhaseTitle.Text = 'Préparation des résultats…'
    Show-View 'vRun'
})

# =====================================================================
#  Accès rapide : le bouton à côté d'un point ouvre l'endroit où le régler.
#  Seules ces destinations existent : une page Web, un onglet du logiciel, l'emplacement d'un fichier
#  ou un outil de Windows de cette liste (un rapport ne peut donc rien lancer d'autre).
# =====================================================================
$QuickTools = @{
    'defender'  = @('windowsdefender://threat/')
    'parefeu'   = @('windowsdefender://network/')
    'activation' = @('ms-settings:activation')
    'wupdate'   = @('ms-settings:windowsupdate')
    'batterie'  = @('ms-settings:powersleep')
    'stockage'  = @('ms-settings:storagesense')
    'recup'     = @('ms-settings:recovery')
    'connexion' = @('ms-settings:signinoptions')
    'proxy'     = @('ms-settings:network-proxy')
    'reseau'    = @('ms-settings:network-status')
    'store'     = @('ms-windows-store://pdp/?ProductId=9NBLGGH4NNS1')
    'taches'    = @('taskmgr.exe')
    'planif'    = @('mmc.exe', 'taskschd.msc')
    'services'  = @('mmc.exe', 'services.msc')
    'appareils' = @('mmc.exe', 'devmgmt.msc')
    'tpm'       = @('mmc.exe', 'tpm.msc')
    'uac'       = @('UserAccountControlSettings.exe')
    'fiabilite' = @('perfmon.exe', '/rel')
    'memoire'   = @('mdsched.exe')
    'hosts'     = @('notepad.exe', "$env:WINDIR\System32\drivers\etc\hosts")
    'bitlocker' = @('control.exe', '/name Microsoft.BitLockerDriveEncryption')
}
# Titre du point -> boutons. La première ligne qui correspond l'emporte.
$QuickMap = @(
    , @('non recherchées$|^Recherche de virus non faite|^Fichiers en double non recherchés', @('Ouvrir les paramètres', 'tab:TabSet'))
    , @('winget\) est absent|recherche des mises à jour a échoué', @('Installer depuis le Microsoft Store', 'win:store'))
    , @('Windows Update|mise à jour Windows|à jour Windows|redémarrage est en attente', @('Ouvrir Windows Update', 'win:wupdate'))
    , @('logiciel\(s\) (pas encore à jour|n.ont pas pu être mis|que winget)', @('Voir les mises à jour', 'tab:TabUpd'))
    , @('Pare-feu', @('Ouvrir le pare-feu', 'win:parefeu'))
    , @('UAC', @('Ouvrir le réglage', 'win:uac'))
    , @('menace|antivirus|Protection en temps réel|Safety Scanner|analyse complète|Windows Defender|Deuxième avis|lancement de Windows a été modifié', @('Ouvrir Sécurité Windows', 'win:defender'))
    , @('pas activé$', @('Ouvrir l''activation', 'win:activation'))
    , @('Peu d.espace', @('Libérer de la place', 'win:stockage'), @('Voir les doublons', 'tab:TabDup'))
    , @('^Mémoire (presque|un peu)|^Processeur|^Peu de mémoire|programme\(s\) en cours|connecté\(s\) à Internet', @('Gestionnaire des tâches', 'win:taches'))
    , @('Batterie|Économie d.énergie', @('Ouvrir l''alimentation', 'win:batterie'))
    , @('TPM présente', @('Voir l''état de la puce', 'win:tpm'))
    , @('Démarrage sécurisé|TPM absente|mode ancien', @('Redémarrer vers le BIOS', 'win:recup'))
    , @('^BIOS et pilotes', @('Voir tous les périphériques', 'tab:TabUpd'))
    , @('appareil\(s\)|carte réseau n.a pas de pilote', @('Gestionnaire de périphériques', 'win:appareils'), @('Voir les pilotes', 'tab:TabUpd'))
    , @('chiffré', @('Ouvrir le chiffrement', 'win:bitlocker'))
    , @('session n.a pas de mot de passe', @('Ajouter un mot de passe', 'win:connexion'))
    , @('Administrateur|Comptes administrateurs', @('Voir les comptes', 'tab:TabUsers'))
    , @('tâche\(s\) planifiée', @('Planificateur de tâches', 'win:planif'))
    , @('service\(s\) (à vérifier|très suspect)', @('Ouvrir les services', 'win:services'), @('Désinstaller un logiciel', 'tab:TabApps'))
    , @('au démarrage|^Démarrage (très )?lent|ralentissent souvent', @('Gérer le démarrage', 'tab:TabStart'))
    , @('hosts', @('Ouvrir le fichier', 'win:hosts'))
    , @('proxy', @('Ouvrir le réglage', 'win:proxy'))
    , @('logiciel\(s\) à vérifier|crack', @('Désinstaller un logiciel', 'tab:TabApps'))
    , @('plantent souvent', @('Chercher leurs mises à jour', 'tab:TabUpd'), @('Voir l''historique', 'win:fiabilite'))
    , @('écran\(s\) bleu|arrêt\(s\) brutal|erreurs système|erreur\(s\) matérielle', @('Voir l''historique des plantages', 'win:fiabilite'))
    , @('test (MemTest86|de la mémoire)', @('Tester la mémoire', 'win:memoire'))
    , @('fichiers de Windows|La réparation|réparation non lisible', @('Réparer Windows', 'tab:TabDisk'))
    , @('en double|raccourci\(s\) cassé|dossier\(s\) de logiciels', @('Ouvrir le nettoyage', 'tab:TabDup'))
    , @('Wi-Fi|la box|La box|Internet|aucun réseau|Temps de réponse', @('Ouvrir les réglages réseau', 'win:reseau'))
)
function Get-PointActions($p) {
    $o = New-Object System.Collections.ArrayList
    if ([string]$p.Niveau -eq 'OK') { return @() }
    $lk = $p.PSObject.Properties['Liens']   # liens propres à ce point (absents des anciens rapports)
    if ($lk) { foreach ($l in @($lk.Value | Where-Object { $_ -and $_.Url } | Select-Object -First 5)) { [void]$o.Add([pscustomobject]@{ Text = [string]$l.Text; Url = [string]$l.Url }) } }
    foreach ($m in $QuickMap) {
        if ([string]$p.Titre -notmatch $m[0]) { continue }
        for ($i = 1; $i -lt $m.Count; $i++) { [void]$o.Add([pscustomobject]@{ Text = $m[$i][0]; Url = $m[$i][1] }) }
        break
    }
    return @($o)
}
function Open-Quick([string]$t) {
    try {
        if ($t -match '^https?://') { Start-Process $t -ErrorAction Stop }
        elseif ($t -match '^tab:(Tab\w+)$') {
            $n = $Matches[1]; if ($TabNames -notcontains $n) { return }
            if (-not $U[$n].IsEnabled) { [void](Show-Message "Le diagnostic n'est pas terminé.`n`nCet onglet s'ouvrira dès qu'il aura fini." 'Information'); return }
            $U[$n].IsChecked = $true
        }
        elseif ($t.StartsWith('dossier:')) {
            $f = $t.Substring(8)
            if (Test-Path -LiteralPath $f) { Start-Process explorer.exe -ArgumentList ('/select,"' + $f + '"') -ErrorAction Stop }
            else { [void](Show-Message "Ce fichier n'est plus là.`n`n$f`n`nIl a été supprimé ou déplacé depuis le diagnostic." 'Information') }
        }
        elseif ($t -match '^win:(\w+)$' -and $QuickTools.ContainsKey($Matches[1])) {
            $q = $QuickTools[$Matches[1]]
            if ($q.Count -gt 1) { Start-Process $q[0] -ArgumentList $q[1] -ErrorAction Stop } else { Start-Process $q[0] -ErrorAction Stop }
        }
    } catch { [void](Show-Message ("Windows n'a pas pu ouvrir cette page :`n`n" + $_.Exception.Message) 'Warning') }
}
function New-QuickBar($p) {
    $acts = @(Get-PointActions $p); if (-not $acts.Count) { return $null }
    $w = New-Object System.Windows.Controls.WrapPanel; $w.Margin = '0,8,0,0'
    foreach ($a in $acts) {
        $b = New-Object System.Windows.Controls.Button; $b.Style = $Win.FindResource('Ghost')
        $x = $a.Text; if ($x.Length -gt 48) { $x = $x.Substring(0, 47) + '…' }
        $b.Content = $x; $b.MinHeight = 30; $b.FontSize = 12.5; $b.Padding = '12,0'; $b.Margin = '0,0,8,4'; $b.Tag = $a.Url
        if ($a.Url -match '^(https?://|dossier:)') { $b.ToolTip = $a.Url -replace '^dossier:', '' }
        $b.Add_Click({ param($s, $e) Open-Quick ([string]$s.Tag) }); [void]$w.Children.Add($b)
    }
    return $w
}

# =====================================================================
#  Résultats
# =====================================================================
function New-Card([string]$bg = '#29292C', [string]$border = '#545458') {
    $b = New-Object System.Windows.Controls.Border
    $b.CornerRadius = 14; $b.Background = (Fill $bg); $b.BorderBrush = (Brush $border); $b.BorderThickness = 1
    $b.Padding = '16,12'; $b.Margin = '0,0,0,10'
    return $b
}
function New-Point($p, [switch]$WithSection) {
    $li = $LvlInfo[[string]$p.Niveau]; if (-not $li) { $li = $LvlInfo['Info'] }
    $b = New-Object System.Windows.Controls.Border
    $b.CornerRadius = 14; $b.Background = (Fill $li.Bg); $b.BorderBrush = (SideEdge $li.Bar); $b.BorderThickness = '3,1,1,1'
    $b.Padding = '14,9'; $b.Margin = '0,0,0,8'
    $sp = New-Object System.Windows.Controls.StackPanel
    $hd = New-Object System.Windows.Controls.WrapPanel
    $badge = New-Object System.Windows.Controls.Border
    $badge.CornerRadius = 8; $badge.Background = (Fill '#29292C'); $badge.BorderBrush = (Brush ($li.Fg -replace '#', '#80')); $badge.BorderThickness = 1; $badge.Padding = '8,1'; $badge.Margin = '0,0,10,0'; $badge.VerticalAlignment = 'Center'
    $badge.Child = (Text $li.Label.ToUpper() 11 $li.Fg 'SemiBold')
    [void]$hd.Children.Add($badge)
    $tt = Text ([string]$p.Titre) 14.5 '#EBEBEC' 'SemiBold'; $tt.MaxWidth = 700
    [void]$hd.Children.Add($tt)
    if ($WithSection) { $sx = Text ('   ' + $p.Section) 12.5 '#A3A3A8'; $sx.VerticalAlignment = 'Bottom'; [void]$hd.Children.Add($sx) }
    [void]$sp.Children.Add($hd)
    if ($p.Detail) { $d = Text ([string]$p.Detail) 13.5 '#CBCBD0'; $d.Margin = '0,5,0,0'; [void]$sp.Children.Add($d) }
    if ($p.Conseil) { $c = Text ('→ ' + $p.Conseil) 13.5 '#DCEBE5'; $c.Margin = '0,5,0,0'; [void]$sp.Children.Add($c) }
    $qb = New-QuickBar $p; if ($qb) { [void]$sp.Children.Add($qb) }
    $b.Child = $sp
    return $b
}
function New-Heading([string]$t) {
    $h = Text $t 17 '#EBEBEC' 'SemiBold'; $h.Margin = '0,18,0,10'
    return $h
}
function New-ItemView($it) {
    switch ($it.Kind) {
        'note' { $t = Text $it.Text 13 '#A3A3A8'; $t.FontStyle = 'Italic'; $t.Margin = '0,4,0,8'; return $t }
        'kv' {
            $g = New-Object System.Windows.Controls.Grid
            $g.Margin = '0,4,0,10'
            $c1 = New-Object System.Windows.Controls.ColumnDefinition; $c1.Width = 260
            $c2 = New-Object System.Windows.Controls.ColumnDefinition
            $g.ColumnDefinitions.Add($c1); $g.ColumnDefinitions.Add($c2)
            $r = 0
            foreach ($p in $it.Pairs) {
                $g.RowDefinitions.Add((New-Object System.Windows.Controls.RowDefinition))
                $k = Text $p[0] 13 '#A3A3A8'; $v = Text $p[1] 13.5 '#EBEBEC' 'SemiBold'
                $k.Margin = '0,3'; $v.Margin = '0,3'
                [System.Windows.Controls.Grid]::SetRow($k, $r); [System.Windows.Controls.Grid]::SetRow($v, $r)
                [System.Windows.Controls.Grid]::SetColumn($v, 1)
                [void]$g.Children.Add($k); [void]$g.Children.Add($v)
                $r++
            }
            return $g
        }
        'links' {
            $sp = New-Object System.Windows.Controls.StackPanel
            $sp.Margin = '0,4,0,10'
            if ($it.Title) { [void]$sp.Children.Add((Text $it.Title 13 '#F0F4F2' 'SemiBold')) }
            foreach ($l in $it.Links) {
                $tb = New-Object System.Windows.Controls.TextBlock
                $tb.Margin = '0,3'; $tb.TextWrapping = 'Wrap'
                $hl = New-Object System.Windows.Documents.Hyperlink
                [void]$hl.Inlines.Add($l.Text)
                $hl.Tag = $l.Url
                $hl.Add_Click({ param($s, $e) Open-Quick ([string]$s.Tag) })
                [void]$tb.Inlines.Add($hl)
                [void]$sp.Children.Add($tb)
            }
            return $sp
        }
        'table' {
            $sp = New-Object System.Windows.Controls.StackPanel
            $sp.Margin = '0,6,0,12'
            if ($it.Title) { $tt = Text $it.Title.ToUpper() 11.5 '#F0F4F2' 'SemiBold'; $tt.Margin = '0,0,0,6'; [void]$sp.Children.Add($tt) }
            if (-not $it.Rows.Count) { [void]$sp.Children.Add((Text 'Rien à signaler.' 13 '#A3A3A8')); return $sp }
            $dt = New-Object System.Data.DataTable
            $names = @()
            foreach ($c in $it.Cols) {
                $n = [string]$c; $k = 2; while ($names -contains $n) { $n = "$c ($k)"; $k++ }
                $names += $n; [void]$dt.Columns.Add($n)
            }
            foreach ($row in $it.Rows) {
                $vals = @($row)
                for ($i = 0; $i -lt $vals.Count; $i++) { if ($it.Cols[$i] -eq 'Niveau' -and $LvlInfo[$vals[$i]]) { $vals[$i] = $LvlInfo[$vals[$i]].Label } }
                [void]$dt.Rows.Add([object[]]$vals)
            }
            $dg = New-Object System.Windows.Controls.DataGrid
            $dg.ItemsSource = $dt.DefaultView
            $dg.IsReadOnly = $true; $dg.AutoGenerateColumns = $true; $dg.CanUserAddRows = $false
            $dg.HeadersVisibility = 'Column'; $dg.GridLinesVisibility = 'Horizontal'
            $dg.HorizontalGridLinesBrush = (Brush '#39393B'); $dg.BorderBrush = (Brush '#545458')
            $dg.Background = (Brush '#29292C'); $dg.Foreground = (Brush '#EBEBEC'); $dg.RowBackground = (Brush '#29292C'); $dg.AlternatingRowBackground = (Brush '#232325')
            $dg.MaxHeight = 320; $dg.FontSize = 12.5
            $dg.Add_PreviewMouseWheel({
                param($s, $e)
                # La molette fait défiler les résultats, sauf si le tableau a sa propre barre de défilement
                $sv = $null
                try { $sv = $s.Template.FindName('DG_ScrollViewer', $s) } catch {}
                if (-not $sv -or $sv.ScrollableHeight -le 0) {
                    $e.Handled = $true
                    $U.ResScroll.ScrollToVerticalOffset($U.ResScroll.VerticalOffset - $e.Delta)
                }
            })
            [void]$sp.Children.Add($dg)
            return $sp
        }
    }
    return $null
}
# Tri par importance qui garde l'ordre d'origine à importance égale
function Sort-Stable($pts) {
    $j = 0
    @($pts | ForEach-Object { [pscustomobject]@{ P = $_; J = $j }; $j++ } | Sort-Object { $LvlInfo[[string]$_.P.Niveau].Rank }, J | ForEach-Object { $_.P })
}
# Catégories : celles qui ont un problème d'abord
function Sort-Sections($secs) {
    $j = 0
    @($secs | ForEach-Object { $rk = $LvlInfo['OK'].Rank; foreach ($p in $_.Points) { $x = $LvlInfo[[string]$p.Niveau]; if ($x -and $x.Rank -lt $rk) { $rk = $x.Rank } }; if ($rk -gt $LvlInfo['Attention'].Rank) { $rk = 9 }; [pscustomobject]@{ S = $_; K = $rk; J = $j }; $j++ } | Sort-Object K, J | ForEach-Object { $_.S })
}
# Jauge circulaire : anneau qui se remplit jusqu'au score, note au centre
function New-ScoreGauge([int]$score, [double]$size) {
    $g = New-Object System.Windows.Controls.Grid
    $g.Width = $size; $g.Height = $size
    $th = 11; $rad = ($size - $th) / 2; $cx = $size / 2
    $track = New-Object System.Windows.Shapes.Ellipse
    $track.Stroke = (Brush '#40FFFFFF'); $track.StrokeThickness = $th; $track.Margin = [System.Windows.Thickness]::new($th / 2 - $th / 2)
    [void]$g.Children.Add($track)
    $pct = [math]::Max(0, [math]::Min(100, $score)) / 100
    if ($pct -gt 0) {
        $a = [math]::Min($pct, 0.9999) * 2 * [math]::PI
        $start = New-Object System.Windows.Point($cx, ($th / 2))
        $end = New-Object System.Windows.Point(($cx + $rad * [math]::Sin($a)), ($cx - $rad * [math]::Cos($a)))
        $seg = New-Object System.Windows.Media.ArcSegment($end, (New-Object System.Windows.Size($rad, $rad)), 0, ($pct -gt 0.5), 'Clockwise', $true)
        $fig = New-Object System.Windows.Media.PathFigure
        $fig.StartPoint = $start; [void]$fig.Segments.Add($seg)
        $geo = New-Object System.Windows.Media.PathGeometry; [void]$geo.Figures.Add($fig)
        $arc = New-Object System.Windows.Shapes.Path
        $arc.Data = $geo; $arc.Stroke = (Brush '#FFFFFF'); $arc.StrokeThickness = $th
        $arc.StrokeStartLineCap = 'Round'; $arc.StrokeEndLineCap = 'Round'
        $arc.Effect = New-Object System.Windows.Media.Effects.DropShadowEffect -Property @{ BlurRadius = 10; ShadowDepth = 0; Opacity = 0.35; Color = [System.Windows.Media.Colors]::White }
        [void]$g.Children.Add($arc)
    }
    $mid = New-Object System.Windows.Controls.StackPanel
    $mid.HorizontalAlignment = 'Center'; $mid.VerticalAlignment = 'Center'
    $n = New-Object System.Windows.Controls.TextBlock
    $n.Text = [string]$score; $n.FontSize = $size * 0.33; $n.FontWeight = 'SemiBold'; $n.Foreground = (Brush '#FFFFFF'); $n.HorizontalAlignment = 'Center'
    $l = New-Object System.Windows.Controls.TextBlock
    $l.Text = 'sur 100'; $l.FontSize = 12.5; $l.Foreground = (Brush '#E6FFFFFF'); $l.HorizontalAlignment = 'Center'; $l.Margin = '0,-4,0,0'
    [void]$mid.Children.Add($n); [void]$mid.Children.Add($l)
    [void]$g.Children.Add($mid)
    return $g
}
function Build-Results($r) {
    $ResP = $U.ResPanel
    $ResP.Children.Clear()
    # Note globale
    $grad = @{ Green = @('#14785E', '#0F3A2F'); Yellow = @('#92400E', '#D97706'); Red = @('#8F1D1D', '#DC2626'); Gray = @('#3D3D41', '#76767A') }[[string]$r.Color]
    if (-not $grad) { $grad = @('#14785E', '#0F3A2F') }
    $hero = New-Object System.Windows.Controls.Border
    $hero.CornerRadius = 20; $hero.Padding = '24,20'; $hero.Margin = '0,0,0,14'
    $lg = New-Object System.Windows.Media.LinearGradientBrush((Brush $grad[0]).Color, (Brush $grad[1]).Color, 0)
    $hero.Background = $lg
    $hg = New-Object System.Windows.Controls.Grid
    $c1 = New-Object System.Windows.Controls.ColumnDefinition; $c1.Width = 'Auto'
    $hg.ColumnDefinitions.Add($c1); $hg.ColumnDefinitions.Add((New-Object System.Windows.Controls.ColumnDefinition))
    $sc = New-ScoreGauge ([int]$r.Score) 132
    $sc.Margin = '0,0,28,0'; $sc.VerticalAlignment = 'Center'
    $info = New-Object System.Windows.Controls.StackPanel
    $info.VerticalAlignment = 'Center'
    $cap = 'SCORE DE SANTÉ GLOBAL'; if ($r.Cancelled) { $cap = 'SCORE DE SANTÉ PARTIEL  ·  DIAGNOSTIC ARRÊTÉ' }
    if ($r.Date) { $cap += '  ·  ' + ([datetime]$r.Date).ToString('dd/MM/yyyy à HH:mm') }
    [void]$info.Children.Add((Text $cap 11.5 '#E6FFFFFF' 'SemiBold'))
    $gr = Text $r.Grade 26 '#FFFFFF' 'SemiBold'; $gr.Margin = '0,4,0,0'; [void]$info.Children.Add($gr)
    $vd = Text ($r.Verdict + '. ' + $r.Sub) 14 '#FFFFFF'; $vd.Margin = '0,4,0,0'; [void]$info.Children.Add($vd)
    if ($r.Evo) { $ev = Text ('Évolution : ' + $r.Evo) 13.5 '#FFFFFF' 'SemiBold'; $ev.Margin = '0,6,0,0'; [void]$info.Children.Add($ev) }
    $cnt = Text ('{0} problème(s) important(s)  ·  {1} point(s) à vérifier  ·  {2} vérification(s) OK  ·  durée : {3}' -f $r.Crit, $r.Warn, $r.Ok, ([TimeSpan]::FromSeconds($r.Duration)).ToString('h\:mm\:ss')) 12.5 '#E6FFFFFF'
    $cnt.Margin = '0,10,0,0'; [void]$info.Children.Add($cnt)
    [System.Windows.Controls.Grid]::SetColumn($info, 1)
    [void]$hg.Children.Add($sc); [void]$hg.Children.Add($info)
    $hero.Child = $hg
    [void]$ResP.Children.Add($hero)
    if ($r.Reboot) {
        $rb = New-Card '#2F2A1E' '#FCD34D'
        $rb.Child = (Text 'Redémarrez le PC pour terminer les mises à jour ou les réparations.' 14 '#FCD34D' 'SemiBold')
        [void]$ResP.Children.Add($rb)
    }
    # D'abord ce qui est à traiter, avec un accès direct à la solution
    $all = foreach ($s in $r.Sections) { foreach ($p in $s.Points) { $p } }
    $prio = @(Sort-Stable @($all | Where-Object { $_.Niveau -eq 'Critique' -or $_.Niveau -eq 'Attention' }))
    if ($prio.Count) {
        [void]$ResP.Children.Add((New-Heading "À traiter, par ordre d'importance  ($($prio.Count))"))
        foreach ($p in $prio) { [void]$ResP.Children.Add((New-Point $p -WithSection)) }
    }
    # Pas compté dans la note, mais à faire à la main : programmes illisibles, logiciels que winget ne sait pas mettre à jour…
    $hand = @($all | Where-Object { $_.Niveau -eq 'Info' -and $_.PSObject.Properties['Liens'] -and @($_.Liens | Where-Object { $_ }).Count })
    if ($hand.Count) {
        [void]$ResP.Children.Add((New-Heading 'À regarder vous-même, sans urgence'))
        foreach ($p in $hand) { [void]$ResP.Children.Add((New-Point $p -WithSection)) }
    }
    # Le rapport sur le téléphone (le QR code n'apparaît qu'au clic)
    Stop-PhoneShare
    $pc = New-PhoneCard $r; if ($prio.Count + $hand.Count) { $pc.Margin = '0,14,0,10' }; [void]$ResP.Children.Add($pc)
    # Résumé
    [void]$ResP.Children.Add((New-Heading 'Résumé'))
    $card = New-Card
    $g = New-Object System.Windows.Controls.Grid
    $k1 = New-Object System.Windows.Controls.ColumnDefinition; $k1.Width = 260
    $g.ColumnDefinitions.Add($k1); $g.ColumnDefinitions.Add((New-Object System.Windows.Controls.ColumnDefinition))
    $i = 0
    foreach ($row in $r.Summary) {
        $g.RowDefinitions.Add((New-Object System.Windows.Controls.RowDefinition))
        $l = Text $row.Label 13.5 '#A3A3A8'; $l.Margin = '0,4'
        $col = $ColorHex[[string]$row.Color]; if (-not $col) { $col = '#EBEBEC' }
        $v = Text $row.Value 13.5 $col 'SemiBold'; $v.Margin = '0,4'
        [System.Windows.Controls.Grid]::SetRow($l, $i); [System.Windows.Controls.Grid]::SetRow($v, $i); [System.Windows.Controls.Grid]::SetColumn($v, 1)
        [void]$g.Children.Add($l); [void]$g.Children.Add($v)
        $i++
    }
    $card.Child = $g
    [void]$ResP.Children.Add($card)
    # Détail par catégorie (le contenu est créé à l'ouverture, pour rester rapide)
    [void]$ResP.Children.Add((New-Heading 'Détail par catégorie'))
    foreach ($s in (Sort-Sections $r.Sections)) {
        $worst = 'OK'
        foreach ($p in $s.Points) { if ($LvlInfo[[string]$p.Niveau].Rank -lt $LvlInfo[$worst].Rank) { $worst = [string]$p.Niveau } }
        $li = $LvlInfo[$worst]
        $ex = New-Object System.Windows.Controls.Expander
        $ex.Margin = '0,0,0,8'; $ex.Padding = '10,6'
        $ex.Background = (Fill '#232325'); $ex.BorderBrush = (Brush '#545458'); $ex.BorderThickness = 1
        $hp = New-Object System.Windows.Controls.StackPanel
        $hp.Orientation = 'Horizontal'
        $ic = Text ([string]$s.Icon) 16 '#EBEBEC'; $ic.Width = 30
        $tt = Text $s.Title 15 '#EBEBEC' 'SemiBold'; $tt.VerticalAlignment = 'Center'
        $bd = New-Object System.Windows.Controls.Border
        $bd.CornerRadius = 8; $bd.Background = (Fill $li.Bg); $bd.BorderBrush = (Brush ($li.Fg -replace '#', '#80')); $bd.BorderThickness = 1; $bd.Padding = '8,1'; $bd.Margin = '12,0,0,0'; $bd.VerticalAlignment = 'Center'
        $bd.Child = (Text $li.Label.ToUpper() 11 $li.Fg 'SemiBold')
        [void]$hp.Children.Add($ic); [void]$hp.Children.Add($tt); [void]$hp.Children.Add($bd)
        $ex.Header = $hp
        $ex.Tag = $s
        $ex.Add_Expanded({
            param($sender, $e)
            if ($sender.Content) { return }
            $sec = $sender.Tag
            $body = New-Object System.Windows.Controls.StackPanel
            $body.Margin = '6,10,6,4'
            foreach ($p in (Sort-Stable @($sec.Points))) { [void]$body.Children.Add((New-Point $p)) }
            foreach ($it in $sec.Items) { $v = New-ItemView $it; if ($v) { [void]$body.Children.Add($v) } }
            $sender.Content = $body
        })
        [void]$ResP.Children.Add($ex)
    }
    $ft = Text "Seules les actions cochées dans le plan d'action ont modifié le PC ; les fichiers supprimés sont dans la Corbeille. Cet outil repère les signes habituels de problèmes, mais il ne remplace pas un antivirus : « à vérifier » ne veut pas dire « dangereux »." 12 '#A3A3A8'
    $ft.Margin = '0,16,0,4'
    [void]$ResP.Children.Add($ft)

    $U.ResScroll.ScrollToTop()
    if ($script:ResFrom -eq 'reports') { Sync-Tab 'TabRep' } else { Sync-Tab 'TabDiag' }
    Show-View 'vResults'
}
# =====================================================================
#  Rapport sur le téléphone : page adaptée aux téléphones, servie sur le Wi-Fi local,
#  ouverte en scannant un QR code. Rien ne passe par Internet.
# =====================================================================
# --- Encodeur QR code (mode octets ; correction M, versions 1 à 6 pour une adresse ; correction L, versions 7 à 22 pour un texte) ---
$QrExp = New-Object int[] 512; $QrLog = New-Object int[] 256
$qx = 1
for ($i = 0; $i -lt 255; $i++) { $QrExp[$i] = $qx; $QrLog[$qx] = $i; $qx = $qx -shl 1; if ($qx -band 0x100) { $qx = $qx -bxor 0x11D } }
for ($i = 255; $i -lt 512; $i++) { $QrExp[$i] = $QrExp[$i - 255] }
function QrMul([int]$a, [int]$b) { if ($a -eq 0 -or $b -eq 0) { return 0 }; return $QrExp[$QrLog[$a] + $QrLog[$b]] }
function Get-QrEcc([int[]]$data, [int]$deg) {
    $gen = [int[]]@(1)
    for ($i = 0; $i -lt $deg; $i++) {
        $ng = New-Object int[] ($gen.Count + 1)
        for ($j = 0; $j -lt $gen.Count; $j++) { $ng[$j] = $ng[$j] -bxor $gen[$j]; $ng[$j + 1] = $ng[$j + 1] -bxor (QrMul $gen[$j] $QrExp[$i]) }
        $gen = $ng
    }
    $ecc = New-Object int[] $deg
    foreach ($b in $data) {
        $f = $b -bxor $ecc[0]
        for ($j = 0; $j -lt $deg - 1; $j++) { $ecc[$j] = $ecc[$j + 1] -bxor (QrMul $gen[$j + 1] $f) }
        $ecc[$deg - 1] = QrMul $gen[$deg] $f
    }
    return $ecc
}
function Get-QrFormatBits([int]$mask, [int]$lvl = 0) {
    $data = ($lvl -shl 3) -bor $mask          # niveau de correction : M = 00, L = 01
    $rem = $data
    for ($i = 0; $i -lt 10; $i++) { $rem = ($rem -shl 1) -bxor (($rem -shr 9) * 0x537) }
    return ((($data -shl 10) -bor $rem) -bxor 0x5412)
}
# Correction L : correction par bloc, puis (nombre de blocs, octets par bloc) pour chaque groupe ; positions des repères d'alignement
$QrLow = @{
    7 = 20, 2, 78, 0, 0; 8 = 24, 2, 97, 0, 0; 9 = 30, 2, 116, 0, 0; 10 = 18, 2, 68, 2, 69; 11 = 20, 4, 81, 0, 0; 12 = 24, 2, 92, 2, 93; 13 = 26, 4, 107, 0, 0
    14 = 30, 3, 115, 1, 116; 15 = 22, 5, 87, 1, 88; 16 = 24, 5, 98, 1, 99; 17 = 28, 1, 107, 5, 108; 18 = 30, 5, 120, 1, 121; 19 = 28, 3, 113, 4, 114
    20 = 28, 3, 107, 5, 108; 21 = 28, 4, 116, 4, 117; 22 = 28, 2, 111, 7, 112
}
$QrAlign = @{
    7 = 6, 22, 38; 8 = 6, 24, 42; 9 = 6, 26, 46; 10 = 6, 28, 50; 11 = 6, 30, 54; 12 = 6, 32, 58; 13 = 6, 34, 62; 14 = 6, 26, 46, 66; 15 = 6, 26, 48, 70
    16 = 6, 26, 50, 74; 17 = 6, 30, 54, 78; 18 = 6, 30, 56, 82; 19 = 6, 30, 58, 86; 20 = 6, 34, 62, 90; 21 = 6, 28, 50, 72, 94; 22 = 6, 26, 50, 74, 98
}
function New-QrMatrix([string]$text, [switch]$Low) {
    $bytes = [Text.Encoding]::UTF8.GetBytes($text)
    $spec = @{ 1 = @(16, 10, 1); 2 = @(28, 16, 1); 3 = @(44, 26, 1); 4 = @(64, 18, 2); 5 = @(86, 24, 2); 6 = @(108, 16, 4) }
    $ver = 0
    foreach ($v in 1..6) { if (4 + 8 + 8 * $bytes.Count -le 8 * $spec[$v][0]) { $ver = $v; break } }
    if ($Low) {
        $ver = 0
        foreach ($v in 7..22) { $q = $QrLow[$v]; if (4 + $(if ($v -ge 10) { 16 } else { 8 }) + 8 * $bytes.Count -le 8 * ($q[1] * $q[2] + $q[3] * $q[4])) { $ver = $v; break } }
    }
    if (-not $ver) { throw 'Contenu trop long pour le QR code.' }
    if ($Low) { $q = $QrLow[$ver]; $eccLen = $q[0]; $lens = @(@($q[2]) * $q[1]) + @(@($q[4]) * $q[3]); $dataCw = [int]($lens | Measure-Object -Sum).Sum }
    else { $dataCw = $spec[$ver][0]; $eccLen = $spec[$ver][1]; $lens = @($dataCw / $spec[$ver][2]) * $spec[$ver][2] }
    # Flux de bits : mode octets (0100), longueur sur 8 bits, données, fin, bourrage
    $bits = New-Object System.Collections.Generic.List[int]
    function AddBits([int]$val, [int]$len) { for ($k = $len - 1; $k -ge 0; $k--) { $bits.Add(($val -shr $k) -band 1) } }
    AddBits 4 4; AddBits $bytes.Count $(if ($ver -ge 10) { 16 } else { 8 })
    foreach ($b in $bytes) { AddBits $b 8 }
    $cap = $dataCw * 8
    AddBits 0 ([math]::Min(4, $cap - $bits.Count))
    while ($bits.Count % 8) { $bits.Add(0) }
    $cw = New-Object System.Collections.Generic.List[int]
    for ($k = 0; $k -lt $bits.Count; $k += 8) { $x = 0; for ($j = 0; $j -lt 8; $j++) { $x = ($x -shl 1) -bor $bits[$k + $j] }; $cw.Add($x) }
    $pad = 0xEC; while ($cw.Count -lt $dataCw) { $cw.Add($pad); $pad = $(if ($pad -eq 0xEC) { 0x11 } else { 0xEC }) }
    # Blocs + correction d'erreurs Reed-Solomon, puis entrelacement
    $blocks = @(); $eccs = @(); $at = 0
    foreach ($bl in $lens) { $d = [int[]]$cw.GetRange($at, $bl).ToArray(); $at += $bl; $blocks += , $d; $eccs += , (Get-QrEcc $d $eccLen) }
    $bl = [int]($lens | Measure-Object -Maximum).Maximum
    $final = New-Object System.Collections.Generic.List[int]
    for ($j = 0; $j -lt $bl; $j++) { foreach ($d in $blocks) { if ($j -lt $d.Length) { $final.Add($d[$j]) } } }
    for ($j = 0; $j -lt $eccLen; $j++) { foreach ($e in $eccs) { $final.Add($e[$j]) } }
    # Motifs fixes
    $n = 17 + 4 * $ver
    $m = New-Object 'bool[,]' $n, $n; $fn = New-Object 'bool[,]' $n, $n
    foreach ($o in @(@(0, 0), @(0, ($n - 7)), @(($n - 7), 0))) {
        for ($dr = -1; $dr -le 7; $dr++) { for ($dc = -1; $dc -le 7; $dc++) {
            $r = $o[0] + $dr; $c = $o[1] + $dc
            if ($r -lt 0 -or $c -lt 0 -or $r -ge $n -or $c -ge $n) { continue }
            $dark = ($dr -ge 0 -and $dr -le 6 -and $dc -ge 0 -and $dc -le 6 -and ($dr -eq 0 -or $dr -eq 6 -or $dc -eq 0 -or $dc -eq 6 -or ($dr -ge 2 -and $dr -le 4 -and $dc -ge 2 -and $dc -le 4)))
            $m[$r, $c] = $dark; $fn[$r, $c] = $true
        } }
    }
    for ($i = 8; $i -le $n - 9; $i++) { $m[6, $i] = ($i % 2 -eq 0); $fn[6, $i] = $true; $m[$i, 6] = ($i % 2 -eq 0); $fn[$i, 6] = $true }
    if ($ver -ge 7) {
        # Repères d'alignement (sauf sous les trois grands carrés), puis numéro de version
        $al = $QrAlign[$ver]; $z = $al.Count - 1
        for ($i = 0; $i -le $z; $i++) { for ($j = 0; $j -le $z; $j++) {
            if (($i -eq 0 -and $j -eq 0) -or ($i -eq 0 -and $j -eq $z) -or ($i -eq $z -and $j -eq 0)) { continue }
            for ($dr = -2; $dr -le 2; $dr++) { for ($dc = -2; $dc -le 2; $dc++) { $m[($al[$i] + $dr), ($al[$j] + $dc)] = ([math]::Max([math]::Abs($dr), [math]::Abs($dc)) -ne 1); $fn[($al[$i] + $dr), ($al[$j] + $dc)] = $true } }
        } }
        $rem = $ver; for ($i = 0; $i -lt 12; $i++) { $rem = ($rem -shl 1) -bxor (($rem -shr 11) * 0x1F25) }
        $vb = ($ver -shl 12) -bor $rem
        for ($i = 0; $i -lt 18; $i++) {
            $a = $n - 11 + $i % 3; $b = [int][math]::Floor($i / 3); $on = ((($vb -shr $i) -band 1) -eq 1)
            $m[$a, $b] = $on; $fn[$a, $b] = $true; $m[$b, $a] = $on; $fn[$b, $a] = $true
        }
    }
    elseif ($ver -ge 2) {
        $p = $n - 7
        for ($dr = -2; $dr -le 2; $dr++) { for ($dc = -2; $dc -le 2; $dc++) { $m[($p + $dr), ($p + $dc)] = ([math]::Max([math]::Abs($dr), [math]::Abs($dc)) -ne 1); $fn[($p + $dr), ($p + $dc)] = $true } }
    }
    for ($i = 0; $i -le 8; $i++) { $fn[8, $i] = $true; $fn[$i, 8] = $true }
    for ($i = 0; $i -lt 8; $i++) { $fn[8, ($n - 1 - $i)] = $true; $fn[($n - 1 - $i), 8] = $true }
    $m[($n - 8), 8] = $true
    # Placement des données en zigzag
    $total = $final.Count * 8; $i = 0
    for ($right = $n - 1; $right -ge 1; $right -= 2) {
        if ($right -eq 6) { $right = 5 }
        for ($vert = 0; $vert -lt $n; $vert++) {
            for ($j = 0; $j -lt 2; $j++) {
                $x = $right - $j; $up = ((($right + 1) -band 2) -eq 0)
                $y = $(if ($up) { $n - 1 - $vert } else { $vert })
                if (-not $fn[$y, $x] -and $i -lt $total) { $m[$y, $x] = ((($final[$i -shr 3] -shr (7 - ($i -band 7))) -band 1) -eq 1); $i++ }
            }
        }
    }
    # Choix du masque le plus lisible
    $best = $null; $bestPen = [int]::MaxValue
    $nMask = $(if ($Low) { 1 } else { 8 })   # grand code : un seul masque (damier), sinon le calcul serait long
    for ($mask = 0; $mask -lt $nMask; $mask++) {
        $t = $m.Clone()
        for ($y = 0; $y -lt $n; $y++) { for ($x = 0; $x -lt $n; $x++) {
            if ($fn[$y, $x]) { continue }
            $inv = switch ($mask) {
                0 { ($x + $y) % 2 -eq 0 } 1 { $y % 2 -eq 0 } 2 { $x % 3 -eq 0 } 3 { ($x + $y) % 3 -eq 0 }
                4 { ([math]::Floor($x / 3) + [math]::Floor($y / 2)) % 2 -eq 0 } 5 { ($x * $y % 2 + $x * $y % 3) -eq 0 }
                6 { (($x * $y % 2 + $x * $y % 3) % 2) -eq 0 } 7 { ((($x + $y) % 2 + $x * $y % 3) % 2) -eq 0 }
            }
            if ($inv) { $t[$y, $x] = -not $t[$y, $x] }
        } }
        $fb = Get-QrFormatBits $mask $(if ($Low) { 1 } else { 0 })
        $bit = { param($k) ((($fb -shr $k) -band 1) -eq 1) }
        for ($k = 0; $k -le 5; $k++) { $t[$k, 8] = & $bit $k }
        $t[7, 8] = & $bit 6; $t[8, 8] = & $bit 7; $t[8, 7] = & $bit 8
        for ($k = 9; $k -lt 15; $k++) { $t[8, (14 - $k)] = & $bit $k }
        for ($k = 0; $k -lt 8; $k++) { $t[8, ($n - 1 - $k)] = & $bit $k }
        for ($k = 8; $k -lt 15; $k++) { $t[($n - 15 + $k), 8] = & $bit $k }
        $t[($n - 8), 8] = $true
        # Pénalités : longues suites, blocs 2×2, équilibre noir/blanc
        $pen = 0; $dark = 0
        for ($a = 0; $a -lt $n; $a++) {
            $rr = 1; $rc = 1
            for ($b = 1; $b -lt $n; $b++) {
                if ($t[$a, $b] -eq $t[$a, ($b - 1)]) { $rr++ } else { if ($rr -ge 5) { $pen += $rr - 2 }; $rr = 1 }
                if ($t[$b, $a] -eq $t[($b - 1), $a]) { $rc++ } else { if ($rc -ge 5) { $pen += $rc - 2 }; $rc = 1 }
            }
            if ($rr -ge 5) { $pen += $rr - 2 }; if ($rc -ge 5) { $pen += $rc - 2 }
            for ($b = 0; $b -lt $n; $b++) {
                if ($t[$a, $b]) { $dark++ }
                if ($a -lt $n - 1 -and $b -lt $n - 1 -and $t[$a, $b] -eq $t[$a, ($b + 1)] -and $t[$a, $b] -eq $t[($a + 1), $b] -and $t[$a, $b] -eq $t[($a + 1), ($b + 1)]) { $pen += 3 }
            }
        }
        $pen += 10 * [math]::Floor([math]::Abs($dark * 100 / ($n * $n) - 50) / 5)
        if ($pen -lt $bestPen) { $bestPen = $pen; $best = $t }
    }
    return , $best
}
# Image WPF du QR code (marge blanche de 4 modules, pixels nets)
function New-QrImage([string]$text, [int]$scale = 6, [switch]$Low) {
    $q = New-QrMatrix $text -Low:$Low
    $n = $q.GetLength(0); $w = ($n + 8) * $scale
    $px = New-Object byte[] ($w * $w)
    for ($i = 0; $i -lt $px.Length; $i++) { $px[$i] = 255 }
    for ($y = 0; $y -lt $n; $y++) { for ($x = 0; $x -lt $n; $x++) {
        if (-not $q[$y, $x]) { continue }
        for ($dy = 0; $dy -lt $scale; $dy++) { $row = (($y + 4) * $scale + $dy) * $w + ($x + 4) * $scale; for ($dx = 0; $dx -lt $scale; $dx++) { $px[$row + $dx] = 0 } }
    } }
    $bmp = [System.Windows.Media.Imaging.BitmapSource]::Create($w, $w, 96, 96, [System.Windows.Media.PixelFormats]::Gray8, $null, $px, $w)
    $img = New-Object System.Windows.Controls.Image
    # Chaque case occupe un nombre entier de pixels de l'écran, même avec un affichage agrandi (125 %, 150 %…) : sinon le code est déformé
    $z = 1.0; try { $z = [System.Windows.PresentationSource]::FromVisual($Win).CompositionTarget.TransformToDevice.M11 * $Win.Content.LayoutTransform.Value.M11 } catch {}
    $side = ($n + 8) * [math]::Max(1.0, [math]::Round($scale * $z)) / $z
    $img.Source = $bmp; $img.Width = $side; $img.Height = $side; $img.Stretch = 'Fill'; $img.SnapsToDevicePixels = $true
    [System.Windows.Media.RenderOptions]::SetBitmapScalingMode($img, 'NearestNeighbor')
    return $img
}

# --- Style des pages pour téléphone (rapport et fiche du PC)
function Get-MobileCss([string]$grad, [int]$score) {
    return @"
:root{--bg:#F3F7F6;--card:linear-gradient(135deg,#fff,#F1F1F3);--tx:#121F1B;--mu:#626267;--bd:#E7E7EB;--crit:#b91c1c;--warn:#b45309;--info:#0F7557;--ok:#0F7558;
--critbg:#fef2f2;--warnbg:#fffbeb;--infobg:#F4FAF8;--okbg:#F3FAF8;--gap:12px;--r:18px}
@media (prefers-color-scheme:dark){:root{--bg:#0D0D0F;--card:linear-gradient(135deg,#2D2D30,#202022);--tx:#EBEBEC;--mu:#A3A3A8;--bd:#545458;--crit:#f87171;--warn:#fbbf24;--info:#CFE3DB;--ok:#F0F4F2;
--critbg:linear-gradient(135deg,#302A33,#4A2329);--warnbg:linear-gradient(135deg,#2F2D2C,#453717);--infobg:linear-gradient(135deg,#28282F,#273631);--okbg:linear-gradient(135deg,#26322E,#2C473E)}}
*{box-sizing:border-box}html{-webkit-text-size-adjust:100%;text-size-adjust:100%}
body{margin:0;background:var(--bg);color:var(--tx);font:clamp(15px,1.2vw + 11px,17px)/1.5 -apple-system,BlinkMacSystemFont,"SF Pro Text","Segoe UI",Roboto,"Helvetica Neue",Arial,sans-serif;
padding:max(14px,env(safe-area-inset-top)) max(12px,env(safe-area-inset-right)) max(24px,env(safe-area-inset-bottom)) max(12px,env(safe-area-inset-left));-webkit-tap-highlight-color:transparent}
.wrap{max-width:1180px;margin:0 auto}
.grid{display:grid;grid-template-columns:minmax(0,1fr);gap:var(--gap)}
.col{display:flex;flex-direction:column;gap:var(--gap);min-width:0;container-type:inline-size}
.hero{background:linear-gradient(135deg,$grad);color:#fff;border-radius:var(--r);padding:18px;display:flex;gap:16px;align-items:center}
.ring{--s:$score;flex:none;width:96px;height:96px;border-radius:50%;background:conic-gradient(#fff calc(var(--s)*1%),rgba(255,255,255,.28) 0);display:grid;place-items:center}
.ring div{width:76px;height:76px;border-radius:50%;background:#0D0D0F;display:grid;place-items:center;text-align:center;line-height:1.05}
.ring b{font-size:30px}.ring small{display:block;font-size:11px;opacity:.85}
.cap{font-size:11.5px;font-weight:700;letter-spacing:.04em;opacity:.9;text-transform:uppercase}
.grade{font-size:clamp(22px,6vw,28px);font-weight:700;margin:2px 0}
.hero p{margin:4px 0 0;font-size:14px}.cnt{font-size:12.5px;opacity:.9;margin-top:8px!important}
h2{font-size:17px;margin:8px 2px 0}
.card{background:var(--card);border:1px solid var(--bd);border-radius:var(--r);padding:12px 14px}
.kv{display:grid;grid-template-columns:minmax(110px,40%) 1fr;gap:6px 12px;margin:0}
.kv dt{color:var(--mu)}.kv dd{margin:0;font-weight:600;overflow-wrap:anywhere}
.pt{border-left:4px solid;border-radius:var(--r);padding:10px 12px}
.pt p{margin:6px 0 0;font-size:14.5px;overflow-wrap:anywhere}.pt .adv{color:var(--info)}
.ph{display:flex;gap:8px;align-items:baseline;flex-wrap:wrap}.ph b{font-size:15.5px}
.bd{font-size:10.5px;font-weight:800;letter-spacing:.04em;text-transform:uppercase;padding:1px 8px;border:1px solid;border-radius:8px;background:var(--card)}
.sec{font-size:12.5px;color:var(--mu);margin-top:2px}
.crit{background:var(--critbg);border-color:#ef4444}.crit .bd{color:var(--crit)}
.warn{background:var(--warnbg);border-color:#f59e0b}.warn .bd{color:var(--warn)}
.info{background:var(--infobg);border-color:#2FCF9C}.info .bd{color:var(--info)}
.ok{background:var(--okbg);border-color:#3ADDA7}.ok .bd{color:var(--ok)}
details{background:var(--card);border:1px solid var(--bd);border-radius:var(--r)}
summary{list-style:none;cursor:pointer;min-height:52px;padding:12px 14px;display:flex;align-items:center;gap:10px;font-weight:600}
summary::-webkit-details-marker{display:none}
summary .ic{width:26px;text-align:center}summary .t{flex:1;min-width:0}
summary::after{content:"";width:9px;height:9px;border-right:2px solid var(--mu);border-bottom:2px solid var(--mu);transform:rotate(45deg);margin:0 4px 4px}
details[open] summary::after{transform:rotate(-135deg);margin-bottom:-4px}
.body{padding:0 12px 12px;display:flex;flex-direction:column;gap:8px}
.note{color:var(--mu);font-style:italic;margin:2px 0;font-size:14px}
.tt{font-size:11.5px;font-weight:800;color:var(--ok);text-transform:uppercase;letter-spacing:.04em;margin:6px 0 4px}
.tw{overflow-x:auto;-webkit-overflow-scrolling:touch}
table{border-collapse:collapse;width:100%;font-size:14px}
th{text-align:left;color:var(--mu);font-weight:600;font-size:12.5px;border-bottom:1px solid var(--bd);padding:6px 8px 6px 0}
td{padding:6px 8px 6px 0;border-bottom:1px solid var(--bd);vertical-align:top;overflow-wrap:anywhere}
a{color:var(--info);word-break:break-word}
.links a{display:block;padding:6px 0}
footer{color:var(--mu);font-size:12.5px;text-align:center;margin-top:16px}
/* Petits écrans (iPhone SE, mini, pliables fermés) : tableaux en fiches */
@container (max-width:520px){
 table,thead,tbody,tr,td{display:block;width:100%}thead{display:none}
 tr{border:1px solid var(--bd);border-radius:var(--r);padding:6px 10px;margin-bottom:8px}
 td{border:0;padding:3px 0;display:grid;grid-template-columns:minmax(90px,38%) 1fr;gap:10px}
 td::before{content:attr(data-l);color:var(--mu);font-size:12.5px}
}
@container (max-width:340px){.hero{flex-direction:column;text-align:center}.kv{grid-template-columns:1fr;gap:2px}.kv dd{margin-bottom:8px}}
/* Grands écrans (pliables ouverts, tablettes) : deux colonnes */
@media (min-width:700px){.grid{grid-template-columns:minmax(0,5fr) minmax(0,7fr)}.colA{position:sticky;top:12px;align-self:start}}
/* Téléphones à deux écrans ou pliables : une colonne par écran, rien sous la charnière */
@media (horizontal-viewport-segments:2){
 body{padding-left:max(12px,env(safe-area-inset-left));padding-right:max(12px,env(safe-area-inset-right))}
 .wrap{max-width:none}
 .grid{grid-template-columns:calc(env(viewport-segment-width 0 0) - 24px) calc(env(viewport-segment-width 1 0) - 24px);column-gap:calc(env(viewport-segment-left 1 0) - env(viewport-segment-right 0 0) + 24px)}
 .colA{position:static}
}
@media (vertical-viewport-segments:2){
 .colA{min-height:calc(env(viewport-segment-height 0 0) - 28px)}
 .colB{padding-top:calc(env(viewport-segment-top 0 1) - env(viewport-segment-bottom 0 0))}
}
@media print{body{background:#fff;padding:0}details{break-inside:avoid}details:not([open]) .body{display:block}}
"@
}
# --- Page du rapport pour téléphone (tous formats, encoche / Dynamic Island, pliables et doubles écrans, mode sombre) ---
function ConvertTo-MobileHtml($r) {
    $E = { param($s) [Net.WebUtility]::HtmlEncode((Format-Plural ([string]$s))) }
    $lv = @{ Critique = @('Problème', 'crit'); Attention = @('À vérifier', 'warn'); Info = @('Info', 'info'); OK = @('OK', 'ok') }
    $grad = @{ Green = '#0F3A2E,#14785D'; Yellow = '#D97706,#F59E0B'; Red = '#DC2626,#F87171'; Gray = '#55555B,#626267' }[[string]$r.Color]
    if (-not $grad) { $grad = '#0F3A2E,#14785D' }
    $colHex = @{ Green = 'var(--ok)'; Yellow = 'var(--warn)'; Red = 'var(--crit)' }
    $point = {
        param($p, [bool]$withSec)
        $l = $lv[[string]$p.Niveau]; if (-not $l) { $l = $lv['Info'] }
        $h = "<div class=""pt $($l[1])""><div class=""ph""><span class=""bd"">$($l[0])</span><b>$(& $E $p.Titre)</b></div>"
        if ($withSec -and $p.Section) { $h += "<div class=""sec"">$(& $E $p.Section)</div>" }
        if ($p.Detail) { $h += "<p>$(& $E $p.Detail)</p>" }
        if ($p.Conseil) { $h += "<p class=""adv"">→ $(& $E $p.Conseil)</p>" }
        return $h + '</div>'
    }
    $sb = New-Object System.Text.StringBuilder
    $when = ''; if ($r.Date) { $when = ([datetime]$r.Date).ToString('dd/MM/yyyy à HH:mm') }
    [void]$sb.Append(@"
<!DOCTYPE html><html lang="fr"><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1, viewport-fit=cover">
<meta name="color-scheme" content="light dark"><meta name="theme-color" content="$(($grad -split ',')[0])">
<meta name="format-detection" content="telephone=no, date=no, address=no, email=no">
<title>Rapport $(& $E $r.Pc) · $([int]$r.Score)/100</title>
<style>$(Get-MobileCss $grad ([int]$r.Score))</style></head><body><div class="wrap"><div class="grid"><div class="col colA">
<div class="hero"><div class="ring"><div><b>$([int]$r.Score)</b><small>sur 100</small></div></div><div>
<div class="cap">$(if ($r.Cancelled) { 'Score partiel' } else { 'Santé du PC' }) · $(& $E $r.Pc)</div>
<div class="grade">$(& $E $r.Grade)</div><p>$(& $E ($r.Verdict + '. ' + $r.Sub))</p>
$(if ($r.Evo) { "<p><b>Évolution : $(& $E $r.Evo)</b></p>" })
<p class="cnt">$($r.Crit) problème(s) · $($r.Warn) à vérifier · $($r.Ok) OK · $when</p></div></div>
"@)
    if ($r.Reboot) { [void]$sb.Append('<div class="pt warn"><b>Redémarrez le PC pour terminer les mises à jour ou les réparations.</b></div>') }
    $sum = '<h2>Résumé</h2><div class="card"><dl class="kv">'
    foreach ($row in $r.Summary) {
        $c = $colHex[[string]$row.Color]; $st = $(if ($c) { " style=""color:$c""" } else { '' })
        $sum += "<dt>$(& $E $row.Label)</dt><dd$st>$(& $E $row.Value)</dd>"
    }
    [void]$sb.Append('</div><div class="col colB">')
    $all = foreach ($s in $r.Sections) { foreach ($p in $s.Points) { $p } }
    $prio = @(Sort-Stable @($all | Where-Object { $_.Niveau -eq 'Critique' -or $_.Niveau -eq 'Attention' }))
    if ($prio.Count) {
        [void]$sb.Append('<h2>À traiter, par ordre d''importance</h2>')
        foreach ($p in $prio) { [void]$sb.Append((& $point $p $true)) }
    }
    [void]$sb.Append($sum + '</dl></div>')
    [void]$sb.Append('<h2>Détail par catégorie</h2>')
    foreach ($s in (Sort-Sections $r.Sections)) {
        $worst = 'OK'
        foreach ($p in $s.Points) { if ($LvlInfo[[string]$p.Niveau].Rank -lt $LvlInfo[$worst].Rank) { $worst = [string]$p.Niveau } }
        $l = $lv[$worst]
        [void]$sb.Append("<details><summary><span class=""ic"">$(& $E $s.Icon)</span><span class=""t"">$(& $E $s.Title)</span><span class=""bd $($l[1])"">$($l[0])</span></summary><div class=""body"">")
        foreach ($p in (Sort-Stable @($s.Points))) { [void]$sb.Append((& $point $p $false)) }
        foreach ($it in $s.Items) {
            switch ([string]$it.Kind) {
                'note' { [void]$sb.Append("<p class=""note"">$(& $E $it.Text)</p>") }
                'kv' {
                    [void]$sb.Append('<dl class="kv">')
                    foreach ($pr in $it.Pairs) { [void]$sb.Append("<dt>$(& $E $pr[0])</dt><dd>$(& $E $pr[1])</dd>") }
                    [void]$sb.Append('</dl>')
                }
                'links' {
                    [void]$sb.Append('<div class="links">'); if ($it.Title) { [void]$sb.Append("<div class=""tt"">$(& $E $it.Title)</div>") }
                    foreach ($ln in $it.Links) { [void]$sb.Append("<a href=""$(& $E $ln.Url)"" rel=""noopener"">$(& $E $ln.Text)</a>") }
                    [void]$sb.Append('</div>')
                }
                'table' {
                    if ($it.Title) { [void]$sb.Append("<div class=""tt"">$(& $E $it.Title)</div>") }
                    $cols = @($it.Cols)
                    [void]$sb.Append('<div class="tw"><table><thead><tr>')
                    foreach ($c in $cols) { [void]$sb.Append("<th>$(& $E $c)</th>") }
                    [void]$sb.Append('</tr></thead><tbody>')
                    foreach ($row in $it.Rows) {
                        [void]$sb.Append('<tr>')
                        for ($k = 0; $k -lt $cols.Count; $k++) { [void]$sb.Append("<td data-l=""$(& $E $cols[$k])"">$(& $E @($row)[$k])</td>") }
                        [void]$sb.Append('</tr>')
                    }
                    [void]$sb.Append('</tbody></table></div>')
                }
            }
        }
        [void]$sb.Append('</div></details>')
    }
    [void]$sb.Append("</div></div><footer>Diagnostic PC $(& $E $r.Version) · © GabiWare</footer></div></body></html>")
    return $sb.ToString()
}

# --- Petit serveur sur le réseau local (adresse secrète, réseau local seulement, 15 minutes) ---
$ShareSync = [hashtable]::Synchronized(@{ Stop = $false; Html = $null; Token = ''; Hits = 0; Error = ''; Started = $false })
$script:Share = $null
$ShareRule = 'Diagnostic PC - rapport sur téléphone'
$ShareServer = {
    param($prefix)
    $l = New-Object System.Net.HttpListener
    try { $l.Prefixes.Add($prefix); $l.Start(); $S.Started = $true } catch { $S.Error = $_.Exception.Message; return }
    try {
        while (-not $S.Stop) {
            $t = $l.GetContextAsync()
            while (-not $t.Wait(400)) { if ($S.Stop) { break } }
            if ($S.Stop) { break }
            try { $c = $t.Result } catch { if ($l.IsListening) { continue }; break }
            try {
                $c.Response.Headers['Cache-Control'] = 'no-store'
                $c.Response.Headers['X-Content-Type-Options'] = 'nosniff'
                $c.Response.Headers['Referrer-Policy'] = 'no-referrer'
                if ($c.Request.HttpMethod -eq 'GET' -and $c.Request.Url.AbsolutePath -eq ('/' + $S.Token)) {
                    $b = $S.Html; $c.Response.ContentType = 'text/html; charset=utf-8'; $S.Hits++
                } else {
                    $b = [Text.Encoding]::UTF8.GetBytes('Lien expiré ou incorrect.'); $c.Response.StatusCode = 404; $c.Response.ContentType = 'text/plain; charset=utf-8'
                }
                $c.Response.ContentLength64 = $b.Length
                $c.Response.OutputStream.Write($b, 0, $b.Length)
            } catch {} finally { try { $c.Response.Close() } catch {} }
        }
    } finally { try { $l.Stop(); $l.Close() } catch {} }
}
function Get-LanIp {
    $cfg = @(Get-NetIPConfiguration -ErrorAction SilentlyContinue | Where-Object { $_.IPv4DefaultGateway -and $_.NetAdapter.Status -eq 'Up' -and $_.IPv4Address })
    foreach ($c in $cfg) { foreach ($a in @($c.IPv4Address)) { if ($a.IPAddress -notmatch '^(169\.254|127\.)') { return [string]$a.IPAddress } } }
    return $null
}
function Get-FreePort {
    foreach ($p in 8765..8795) {
        $t = $null
        try { $t = New-Object System.Net.Sockets.TcpListener([Net.IPAddress]::Any, $p); $t.Start(); $t.Stop(); return $p } catch { if ($t) { try { $t.Stop() } catch {} } }
    }
    return $null
}
function Stop-PhoneShare {
    if (-not $script:Share) { return }
    $sh = $script:Share; $script:Share = $null
    if (-not $sh.PS) { $sh.Card.Child = $sh.Idle; if (-not $sh.Idle) { $sh.Card.Visibility = 'Collapsed' }; return }   # QR code sans Wi-Fi
    try { $sh.Timer.Stop() } catch {}
    $ShareSync.Stop = $true
    try { [void]$sh.PS.EndInvoke($sh.H) } catch {}
    try { $sh.PS.Dispose(); $sh.RS.Dispose() } catch {}
    try { Remove-NetFirewallRule -DisplayName $ShareRule -ErrorAction SilentlyContinue } catch {}
    if ($sh.Card) { try { $sh.Card.Child = $sh.Idle; if (-not $sh.Idle) { $sh.Card.Visibility = 'Collapsed' } } catch {} }
}
# $html : la page à partager ; $what : ce que c'est (début de la phrase affichée à l'étape 3). Sans $idle, le cadre se cache à l'arrêt
# --- QR code « sans Wi-Fi » : le résumé est écrit dans le code lui-même, aucun réseau n'est utilisé ---
# Le téléphone l'ouvre comme un brouillon d'e-mail : lisible tout de suite, rien ne part tant qu'on n'appuie pas sur « Envoyer ».
function ConvertTo-MailQr([string]$subject, [string[]]$lines) {
    $enc = {
        param([string]$s)
        $s = ($s -replace '[\u2013\u2014\u00B7\u2022]', '-' -replace '\u2192', 'vers' -replace '[\u2018\u2019]', "'" -replace '[\u00AB\u00BB\u201C\u201D"]', "'" -replace '[\uD800-\uDFFF\u2600-\u27BF\uFE0F\u2193\u2191]', '' -replace '[\u00A0\u202F\s]+', ' ').Trim()
        # Sans accents : chacun prendrait 6 caractères dans le code, qui deviendrait trop dense pour être scanné
        $s = $s.Normalize([Text.NormalizationForm]::FormD) -replace '\p{Mn}', '' -replace '\(TM\)|\(R\)', ''
        -join ($s.ToCharArray() | ForEach-Object { if ([string]$_ -match "^[A-Za-z0-9\-._~!'()*,;:@/=]$" -and [int]$_ -lt 128 -and $_ -ne '=') { $_ } else { [Uri]::EscapeDataString([string]$_) } })
    }
    $u = 'mailto:?subject=' + (& $enc $subject) + '&body='; $first = $true
    foreach ($l in $lines) {
        $p = $(if ($first) { '' } else { '%0A' }) + (& $enc $l)
        if ($u.Length + $p.Length -gt 321) { continue }   # une ligne trop longue est sautée, les suivantes plus courtes passent encore
        $u += $p; $first = $false
    }
    return $u
}
function Get-ReportMail($r) {
    $l = @("$($r.Pc) le $(([datetime]$r.Date).ToString('dd/MM/yyyy'))", "$($r.Score)/100, $($r.Grade)")
    $todo = @($r.Sections | ForEach-Object { $_.Points } | Where-Object { [string]$_.Niveau -in 'Critique', 'Attention' } | Sort-Object { if ([string]$_.Niveau -eq 'Critique') { 0 } else { 1 } })
    if (-not $todo.Count) { $l += 'Rien à traiter' }
    $pts = @($todo | ForEach-Object { '- ' + ([string]$_.Titre -replace 'al\(aux\)', 'aux' -replace '\((s|x|es)\)', '$1') })
    # Autant de points que possible ; ceux qui ne tiennent pas sont annoncés
    for ($k = $pts.Count; $k -ge 0; $k--) {
        $all = @($l) + @($pts | Select-Object -First $k); if ($k -lt $pts.Count) { $all += "+ $($pts.Count - $k) autre(s) dans le rapport" }
        $u = ConvertTo-MailQr 'Diagnostic PC' $all
        if (([regex]::Matches($u, '%0A')).Count -eq $all.Count - 1) { break }
    }
    return $u
}
function Get-PcMail {
    $l = @($env:COMPUTERNAME)
    # L'essentiel seulement. Pas de numéro de série ni d'adresse réseau : le code peut être scanné par n'importe qui
    foreach ($id in 'cpu', 'gpu', 'ram', 'disk', 'sys', 'mb') {
        $s = $script:PcData.Sections | Where-Object { $_.Id -eq $id -and $_.Items.Count } | Select-Object -First 1; if (-not $s) { continue }
        foreach ($it in $s.Items) {
            $n = [string]$it.Titre; if ($n -match '^(BIOS|Puce de s|Ordinateur$|Barrette|Écran|Lecteur)') { continue }
            $v = @($it.Champs.Keys | Where-Object { $_ -notmatch '(?i)s[ée]rie|adresse|mac|identifiant|passerelle|dns|uuid|nom du pc|fabricant' } | ForEach-Object { [string]$it.Champs[$_] } | Where-Object { $_ })
            $l += $(switch ($id) {
                'cpu' { $n -replace '\s+\d+-Core Processor', '' }
                'gpu' { $n -replace '^(NVIDIA|AMD) ', '' }
                'ram' { "RAM $($v[0])" }
                'disk' { (@($n) + @($v | Where-Object { $_ -match '\d\s?[GT]o$' } | Select-Object -First 1)) -join ', ' }
                'sys' { ([string]$v[0]) -replace '^Microsoft ', '' }
                default { (@($n -replace '^Carte mère$', '') + @($v | Select-Object -First 2) | Where-Object { $_ }) -join ' ' }
            })
        }
    }
    return (ConvertTo-MailQr 'Fiche du PC' $l)
}
function Show-OfflineQr($t) {
    Stop-PhoneShare
    [System.Windows.Input.Mouse]::OverrideCursor = [System.Windows.Input.Cursors]::Wait
    try { $img = New-QrImage ([string]$t.Off) 5 -Low } catch { [void](Show-Message ('Le QR code n''a pas pu être créé : ' + $_.Exception.Message) 'Error'); return } finally { [System.Windows.Input.Mouse]::OverrideCursor = $null }
    $g = New-Object System.Windows.Controls.Grid
    foreach ($w in 'Auto', '*') { $cd = New-Object System.Windows.Controls.ColumnDefinition; $cd.Width = $w; [void]$g.ColumnDefinitions.Add($cd) }
    $img.Margin = '0,0,20,0'; $img.VerticalAlignment = 'Center'
    $sp = New-Object System.Windows.Controls.StackPanel; $sp.VerticalAlignment = 'Center'
    [void]$sp.Children.Add((Text 'QR code sans Wi-Fi : le résumé est dans le code' 16 '#EBEBEC' 'SemiBold'))
    $s1 = Text '1.  Aucun réseau nécessaire : le téléphone peut être en 4G, en mode avion ou sur un autre Wi-Fi.' 13.5 '#CBCBD0'; $s1.Margin = '0,8,0,0'; [void]$sp.Children.Add($s1)
    [void]$sp.Children.Add((Text '2.  Ouvrez l''appareil photo, visez le code, puis touchez la bulle « E-mail » qui apparaît.' 13.5 '#CBCBD0'))
    [void]$sp.Children.Add((Text '3.  Le résumé s''ouvre comme un brouillon d''e-mail : vous pouvez le lire ou vous l''envoyer pour le conserver. Rien ne part automatiquement.' 13.5 '#CBCBD0'))
    $n = Text 'C''est un résumé : la version complète demande le même Wi-Fi.' 12.5 '#A3A3A8'; $n.Margin = '0,10,0,0'; [void]$sp.Children.Add($n)
    $bp = New-Object System.Windows.Controls.WrapPanel; $bp.Margin = '0,12,0,0'
    $bs = New-Object System.Windows.Controls.Button; $bs.Style = $Win.FindResource('Danger'); $bs.Content = 'Fermer le QR code'; $bs.Margin = '0,0,10,0'; $bs.Add_Click({ Stop-PhoneShare })
    $bw = New-Object System.Windows.Controls.Button; $bw.Style = $Win.FindResource('Ghost'); $bw.Content = 'Version complète par Wi-Fi'; $bw.Tag = $t
    $bw.Add_Click({ param($s, $e) $t = $s.Tag; Start-PhoneShare $t.Html $t.Card $t.Idle $t.What $t.Off })
    [void]$bp.Children.Add($bs); [void]$bp.Children.Add($bw); [void]$sp.Children.Add($bp)
    [System.Windows.Controls.Grid]::SetColumn($sp, 1)
    [void]$g.Children.Add($img); [void]$g.Children.Add($sp)
    $t.Card.Child = $g; $t.Card.Visibility = 'Visible'
    $t.Card.UpdateLayout(); $t.Card.BringIntoView()   # le code doit être visible en entier pour être scanné
    $script:Share = @{ Card = $t.Card; Idle = $t.Idle }   # pas de serveur : Stop-PhoneShare referme seulement le cadre
}
function Start-PhoneShare([string]$html, $card, $idle, [string]$what, [string]$off = '') {
    Stop-PhoneShare
    $all = @{ Html = $html; Card = $card; Idle = $idle; What = $what; Off = $off }
    $ip = Get-LanIp
    if (-not $ip -and $off) { Show-OfflineQr $all; return }   # PC sans réseau : directement le QR code sans Wi-Fi
    if (-not $ip) { [void](Show-Message "Le PC n'est connecté à aucun réseau (Wi-Fi ou câble).`n`nBranchez-le sur le même réseau que votre téléphone, puis réessayez." 'Warning'); return }
    $port = Get-FreePort
    if (-not $port) { [void](Show-Message 'Aucun port réseau libre pour le partage.' 'Warning'); return }
    $rng = New-Object System.Security.Cryptography.RNGCryptoServiceProvider; $tb = New-Object byte[] 12; $rng.GetBytes($tb)
    $token = -join ($tb | ForEach-Object { $_.ToString('x2') })
    $ShareSync.Stop = $false; $ShareSync.Hits = 0; $ShareSync.Error = ''; $ShareSync.Started = $false; $ShareSync.Token = $token
    $ShareSync.Html = [Text.Encoding]::UTF8.GetBytes($html)
    # Autorise le téléphone à joindre le PC : réseau local uniquement, règle retirée à l'arrêt du partage
    try {
        Remove-NetFirewallRule -DisplayName $ShareRule -ErrorAction SilentlyContinue
        New-NetFirewallRule -DisplayName $ShareRule -Direction Inbound -Protocol TCP -LocalPort $port -RemoteAddress LocalSubnet -Action Allow -Profile Any -ErrorAction Stop | Out-Null
    } catch {}
    $rs = [RunspaceFactory]::CreateRunspace(); $rs.Open(); $rs.SessionStateProxy.SetVariable('S', $ShareSync)
    $ps = [PowerShell]::Create(); $ps.Runspace = $rs; [void]$ps.AddScript($ShareServer).AddArgument("http://+:$port/")
    $h = $ps.BeginInvoke()
    $sw = [Diagnostics.Stopwatch]::StartNew(); while (-not $ShareSync.Started -and -not $ShareSync.Error -and $sw.ElapsedMilliseconds -lt 3000) { Start-Sleep -Milliseconds 50 }
    if (-not $ShareSync.Started) {
        $er = $ShareSync.Error; $ShareSync.Stop = $true; try { $ps.Dispose(); $rs.Dispose() } catch {}
        try { Remove-NetFirewallRule -DisplayName $ShareRule -ErrorAction SilentlyContinue } catch {}
        [void](Show-Message ("Le partage n'a pas pu démarrer :`n`n" + $er) 'Error'); return
    }
    $url = "http://${ip}:$port/$token"
    # Affichage : QR code, adresse, état, bouton d'arrêt
    $g = New-Object System.Windows.Controls.Grid
    foreach ($w in 'Auto', '*') { $cd = New-Object System.Windows.Controls.ColumnDefinition; $cd.Width = $w; [void]$g.ColumnDefinitions.Add($cd) }
    $qb = New-Object System.Windows.Controls.Border; $qb.Background = (Fill '#FFFFFF'); $qb.BorderBrush = (Brush '#545458'); $qb.BorderThickness = 1; $qb.CornerRadius = 14; $qb.Margin = '0,0,20,0'; $qb.VerticalAlignment = 'Center'
    $qb.Child = (New-QrImage $url 5)
    $sp = New-Object System.Windows.Controls.StackPanel; $sp.VerticalAlignment = 'Center'
    [void]$sp.Children.Add((Text 'Scannez ce QR code avec l''appareil photo du téléphone' 16 '#EBEBEC' 'SemiBold'))
    $st = Text '1.  Le téléphone doit être connecté au même Wi-Fi que ce PC.' 13.5 '#CBCBD0'; $st.Margin = '0,8,0,0'; [void]$sp.Children.Add($st)
    [void]$sp.Children.Add((Text '2.  Ouvrez l''appareil photo, visez le code, puis touchez le lien qui apparaît.' 13.5 '#CBCBD0'))
    [void]$sp.Children.Add((Text ('3.  ' + $what + ' à l''écran (même sur les pliables). Vous pouvez l''enregistrer depuis le navigateur du téléphone.') 13.5 '#CBCBD0'))
    $ut = Text ('Adresse : ' + $url) 12 '#A3A3A8'; $ut.Margin = '0,10,0,0'; [void]$sp.Children.Add($ut)
    $live = Text 'En attente du téléphone…' 13 '#F0F4F2' 'SemiBold'; $live.Margin = '0,10,0,0'; [void]$sp.Children.Add($live)
    $bs = New-Object System.Windows.Controls.Button; $bs.Style = $Win.FindResource('Danger'); $bs.Content = '■   Arrêter le partage'; $bs.Margin = '0,0,10,0'
    $bs.Add_Click({ Stop-PhoneShare })
    $bp = New-Object System.Windows.Controls.WrapPanel; $bp.Margin = '0,12,0,0'; [void]$bp.Children.Add($bs)
    if ($off) {
        $bo = New-Object System.Windows.Controls.Button; $bo.Style = $Win.FindResource('Help'); $bo.Content = 'Pas sur le même Wi-Fi ?'; $bo.Tag = $all
        $bo.Add_Click({ param($s, $e) Show-OfflineQr $s.Tag }); [void]$bp.Children.Add($bo)
    }
    [void]$sp.Children.Add($bp)
    [System.Windows.Controls.Grid]::SetColumn($sp, 1)
    [void]$g.Children.Add($qb); [void]$g.Children.Add($sp)
    $card.Child = $g; $card.Visibility = 'Visible'
    $tm = New-Object System.Windows.Threading.DispatcherTimer; $tm.Interval = [TimeSpan]::FromSeconds(1)
    $script:Share = @{ PS = $ps; RS = $rs; H = $h; Timer = $tm; Card = $card; Idle = $idle; Live = $live; End = (Get-Date).AddMinutes($Cfg.ShareMin) }
    $tm.Add_Tick({
        $sh = $script:Share; if (-not $sh) { return }
        $left = $sh.End - (Get-Date)
        if ($left.TotalSeconds -le 0) { Stop-PhoneShare; return }
        $v = $(if ($ShareSync.Hits) { "Ouvert $($ShareSync.Hits) fois sur un téléphone" } else { 'En attente du téléphone…' })
        $sh.Live.Text = $v + '   ·   le lien s''arrête dans ' + $left.ToString('mm\:ss')
    })
    $tm.Start()
}
function New-PhoneCard($r) {
    $card = New-Card '#252D2B' '#3F8F78'; $card.Padding = '18,14'; $card.Margin = '0,0,0,14'
    $g = New-Object System.Windows.Controls.Grid
    foreach ($w in '*', 'Auto') { $cd = New-Object System.Windows.Controls.ColumnDefinition; $cd.Width = $w; [void]$g.ColumnDefinitions.Add($cd) }
    $sp = New-Object System.Windows.Controls.StackPanel
    $hd = New-Object System.Windows.Controls.StackPanel; $hd.Orientation = 'Horizontal'
    $ic = Text ([string][char]0xE8EA) 18 '#F0F4F2'; $ic.FontFamily = 'Segoe Fluent Icons, Segoe MDL2 Assets'; $ic.Margin = '0,0,10,0'; $ic.VerticalAlignment = 'Center'; $ic.LineHeight = [double]::NaN
    [void]$hd.Children.Add($ic); [void]$hd.Children.Add((Text 'Voir ce rapport sur votre téléphone' 16 '#F0F4F2' 'SemiBold'))
    [void]$sp.Children.Add($hd)
    $d = Text "Un QR code à scanner : le rapport s'ouvre sur le téléphone, par votre Wi-Fi seulement, pendant $($Cfg.ShareMin) minutes. Pas sur le même Wi-Fi ? Un second QR code donne le résumé sans aucun réseau." 13 '#CBCBD0'
    $d.Margin = '0,4,0,0'; [void]$sp.Children.Add($d)
    $bt = New-Object System.Windows.Controls.Button; $bt.Style = $Win.FindResource('Primary'); $bt.Content = 'Afficher le QR code'; $bt.VerticalAlignment = 'Center'; $bt.Margin = '16,0,0,0'
    [System.Windows.Controls.Grid]::SetColumn($bt, 1)
    [void]$g.Children.Add($sp); [void]$g.Children.Add($bt)
    $card.Child = $g
    $bt.Tag = @{ R = $r; Card = $card; Idle = $g }
    $bt.Add_Click({ param($s, $e) $t = $s.Tag; Start-PhoneShare (ConvertTo-MobileHtml $t.R) $t.Card $t.Idle 'Le rapport s''affiche, adapté' (Get-ReportMail $t.R) })
    return $card
}

# « Fermer le rapport » ramène à l'accueil (la fenêtre reste ouverte)
$U.BtnClose.Add_Click({ if ($script:ResFrom -eq 'reports') { Show-Reports } else { Show-Home } })
$U.BtnResReports.Add_Click({ Show-Reports })

# =====================================================================
#  Rapports enregistrés (rangés dans le logiciel, consultables ici)
# =====================================================================
$RepDir = Join-Path $Root 'Rapports'
$RepIndexFile = Join-Path $RepDir 'Historique\index.json'
$script:RepIndex = $null; $script:RepIndexDirty = $false
function Get-ReportMeta($fi) {
    if ($null -eq $script:RepIndex) {
        $script:RepIndex = @{}
        if (Test-Path -LiteralPath $RepIndexFile) {
            try { foreach ($p in (Get-Content -LiteralPath $RepIndexFile -Raw -Encoding UTF8 -ErrorAction Stop | ConvertFrom-Json).PSObject.Properties) { $script:RepIndex[$p.Name] = $p.Value } } catch {}
        }
    }
    $key = $fi.Name; $stamp = [string]$fi.LastWriteTimeUtc.Ticks
    $m = $script:RepIndex[$key]
    if ($m -and [string]$m.Stamp -eq $stamp) { return $m }
    try {
        $r = Import-Clixml -LiteralPath $fi.FullName -ErrorAction Stop
        $m = [pscustomobject]@{ Stamp = $stamp; Score = $r.Score; Grade = [string]$r.Grade; Color = [string]$r.Color; Pc = [string]$r.Pc; Date = [string]$r.Date; Cancelled = [bool]$r.Cancelled }
        $script:RepIndex[$key] = $m; $script:RepIndexDirty = $true
        return $m
    } catch { return $null }
}
function Save-ReportIndex {
    if (-not $script:RepIndexDirty) { return }
    try {
        New-Item -ItemType Directory -Force (Split-Path $RepIndexFile) | Out-Null
        $live = @{}; foreach ($k in $script:RepIndex.Keys) { if (Test-Path -LiteralPath (Join-Path $RepDir $k)) { $live[$k] = $script:RepIndex[$k] } }
        [IO.File]::WriteAllText($RepIndexFile, ($live | ConvertTo-Json -Depth 3), (New-Object System.Text.UTF8Encoding($true)))
        $script:RepIndexDirty = $false
    } catch {}
}
# Rapports au-delà du nombre à garder (réglage), comptés pour chaque PC séparément
function Get-OldReports([int]$keep) {
    if ($keep -le 0) { return @() }
    return @(Get-ChildItem -LiteralPath $RepDir -Filter 'Rapport_*.xml' -File -ErrorAction SilentlyContinue |
        Where-Object { $_.Name -match '^Rapport_(.+)_\d{4}-\d\d-\d\d_\d\d-\d\d-\d\d\.xml$' } |
        Group-Object { $_.Name -replace '_\d{4}-\d\d-\d\d_\d\d-\d\d-\d\d\.xml$', '' } |
        ForEach-Object { $_.Group | Sort-Object Name -Descending | Select-Object -Skip $keep })
}
function Clear-OldReports {
    $n = 0
    foreach ($f in @(Get-OldReports $Cfg.RepKeep)) {
        try {
            Add-Type -AssemblyName Microsoft.VisualBasic
            [Microsoft.VisualBasic.FileIO.FileSystem]::DeleteFile($f.FullName, 'OnlyErrorDialogs', 'SendToRecycleBin'); $n++
        } catch {}
    }
    return $n
}
function Show-Reports {
    $U.ReportsPanel.Children.Clear()
    $files = @(Get-ChildItem -LiteralPath $RepDir -Filter 'Rapport_*.xml' -File -ErrorAction SilentlyContinue | Sort-Object LastWriteTime -Descending)
    if ($files.Count) { $U.RepSub.Text = Format-Plural "$($files.Count) rapport(s) enregistré(s) sur ce support. Cliquez sur « Ouvrir » pour en revoir un." }
    else { $U.RepSub.Text = 'Aucun rapport pour l''instant : ils s''enregistrent ici à la fin de chaque diagnostic.' }
    foreach ($fi in $files) {
        $card = New-Card
        $g = New-Object System.Windows.Controls.Grid
        foreach ($w in 'Auto', '*', 'Auto') {
            $cd = New-Object System.Windows.Controls.ColumnDefinition
            $cd.Width = (New-Object System.Windows.GridLengthConverter).ConvertFromString($w); $g.ColumnDefinitions.Add($cd)
        }
        # Informations principales du rapport, gardées dans un petit index (le rapport complet n'est lu qu'à l'ouverture)
        $meta = Get-ReportMeta $fi
        $score = '?'; $grade = 'Rapport illisible'; $col = 'Gray'; $pc = ''; $when = $fi.LastWriteTime
        if ($meta) {
            $score = [string]$meta.Score; $grade = [string]$meta.Grade; $col = [string]$meta.Color; $pc = [string]$meta.Pc
            if ($meta.Date) { $when = [datetime]$meta.Date }
        }
        $bg = @{ Green = '#3ADDA7'; Yellow = '#F59E0B'; Red = '#EF4444'; Gray = '#A3A3A8' }[$col]; if (-not $bg) { $bg = '#A3A3A8' }
        $dot = New-Object System.Windows.Controls.Border
        $dot.Width = 54; $dot.Height = 54; $dot.CornerRadius = 14; $dot.Background = (Fill $bg); $dot.Margin = '0,0,16,0'
        $sc = Text $score 19 '#FFFFFF' 'SemiBold'; $sc.HorizontalAlignment = 'Center'; $sc.VerticalAlignment = 'Center'
        $dot.Child = $sc
        $info = New-Object System.Windows.Controls.StackPanel
        $info.VerticalAlignment = 'Center'
        [void]$info.Children.Add((Text ($when.ToString('dddd dd MMMM yyyy à HH:mm', [Globalization.CultureInfo]'fr-FR')) 15 '#EBEBEC' 'SemiBold'))
        $sub = $grade; if ($pc) { $sub += '  ·  PC : ' + $pc }
        if ($meta -and $meta.Cancelled) { $sub += '  ·  arrêté avant la fin' }
        [void]$info.Children.Add((Text $sub 13 '#A3A3A8'))
        [System.Windows.Controls.Grid]::SetColumn($info, 1)
        $bp = New-Object System.Windows.Controls.StackPanel
        $bp.Orientation = 'Horizontal'; $bp.VerticalAlignment = 'Center'
        [System.Windows.Controls.Grid]::SetColumn($bp, 2)
        $bo = New-Object System.Windows.Controls.Button
        $bo.Style = $Win.FindResource('Primary'); $bo.Content = 'Ouvrir'; $bo.Tag = $fi.FullName; $bo.IsEnabled = [bool]$meta
        $bo.Add_Click({ param($x, $e) $script:ResFrom = 'reports'; try { Build-Results (Import-Clixml -LiteralPath ([string]$x.Tag)) } catch { [void](Show-Message ('Rapport illisible : ' + $_.Exception.Message) 'Error') } })
        $bd = New-Object System.Windows.Controls.Button
        $bd.Style = $Win.FindResource('Ghost'); $bd.Content = 'Supprimer'; $bd.Tag = $fi.FullName; $bd.Margin = '10,0,0,0'
        $bd.Add_Click({
            param($x, $e)
            if ((Show-Message 'Mettre ce rapport à la Corbeille ?' 'Question' 'YesNo') -ne 'Yes') { return }
            try {
                Add-Type -AssemblyName Microsoft.VisualBasic
                [Microsoft.VisualBasic.FileIO.FileSystem]::DeleteFile([string]$x.Tag, 'OnlyErrorDialogs', 'SendToRecycleBin')
            } catch { [void](Show-Message ('Impossible de supprimer : ' + $_.Exception.Message) 'Error') }
            Show-Reports
        })
        [void]$bp.Children.Add($bo); [void]$bp.Children.Add($bd)
        foreach ($c in $dot, $info, $bp) { [void]$g.Children.Add($c) }
        $card.Child = $g
        [void]$U.ReportsPanel.Children.Add($card)
    }
    Save-ReportIndex
    Sync-Tab 'TabRep'
    Show-View 'vReports'
}
$U.BtnRepBack.Add_Click({ Show-Home })

# =====================================================================
#  Accueil : le bouton « Diagnostic » se déplie en étapes, puis « Démarrer »
# =====================================================================
# L'onglet « Diagnostic » montre directement les 5 étapes et le bouton « Démarrer »
function Show-Home {
    Sync-Tab 'TabDiag'
    Update-HomeInfo
    Show-View 'vHome'
    Open-DiagCard
}
function Fade($el, [double]$from, [double]$to, [int]$delayMs, [int]$durMs = 260) {
    if (-not $Cfg.Anim) { $el.BeginAnimation([System.Windows.UIElement]::OpacityProperty, $null); $el.Opacity = $to; return }
    $an = New-Object System.Windows.Media.Animation.DoubleAnimation($from, $to, [TimeSpan]::FromMilliseconds($durMs))
    $an.BeginTime = [TimeSpan]::FromMilliseconds($delayMs)
    $an.EasingFunction = New-Object System.Windows.Media.Animation.QuadraticEase
    $el.BeginAnimation([System.Windows.UIElement]::OpacityProperty, $an)
}
function Open-DiagCard {
    $U.HomeSub.Text = 'Diagnostic de l''état de santé du PC'
    $U.HomeDiag.Visibility = 'Visible'
    # Le cadre s'ouvre depuis le bouton, les étapes arrivent une par une, puis « Démarrer »
    $sc = New-Object System.Windows.Media.Animation.DoubleAnimation(0.6, 1, [TimeSpan]::FromMilliseconds(260))
    $sc.EasingFunction = New-Object System.Windows.Media.Animation.QuadraticEase
    if ($Cfg.Anim) { $U.HomeDiag.RenderTransform.BeginAnimation([System.Windows.Media.ScaleTransform]::ScaleYProperty, $sc) }
    Fade $U.HomeDiag 0 1 0 220
    $i = 0
    foreach ($row in $U.HomeParts.Children) { $row.Opacity = 0; Fade $row 0 1 (200 + 140 * $i); $i++ }
    $seg = 0.32; $per = 8 * $seg + 1.4; $n = 0
    foreach ($c in $script:HomeCells) {
        foreach ($e in @($c.EL, $c.ER)) {
            if ($e.Root.Visibility -ne 'Visible') { continue }
            Start-Ecg $e (0.9 + $n * $seg) (0.9 + ($n + 1) * $seg) ($per + 0.9) (New-Object System.Windows.Media.Animation.RepeatBehavior(3)); $n++
        }
    }
    $U.BtnStart.Opacity = 0
    Fade $U.BtnStart 0 1 (260 + 140 * $i) 320
}

# =====================================================================
#  Page d'accueil : brève présentation, sans les onglets ; « Diagnostic » ouvre le logiciel
# =====================================================================
# Grand électrocardiogramme derrière la présentation : trois battements sur toute la largeur. Le « bip » est un dégradé
# posé sur le trait lui-même (pas de masque) : très léger pour le processeur.
$WelTrace = & {
    $d = 'M0,60'
    foreach ($b in @(@(0, 1.0), @(200, 0.72), @(400, 0.9))) {
        foreach ($q in @(@(62, 0), @(70, -7), @(78, 0), @(88, 0), @(94, 6), @(103, -56), @(113, 46), @(120, 0), @(134, 0), @(146, -13), @(160, 0), @(200, 0))) {
            $d += ' L' + ([string]($b[0] + $q[0])) + ',' + ([math]::Round(60 + $q[1] * $b[1], 1)).ToString([Globalization.CultureInfo]::InvariantCulture)
        }
    }
    $geo = [System.Windows.Media.Geometry]::Parse($d); $geo.Freeze()
    $mk = {
        param($brush, $thick)
        $p = New-Object System.Windows.Shapes.Path
        $p.Data = $geo; $p.Stretch = 'Fill'; $p.Stroke = $brush; $p.StrokeThickness = $thick; $p.StrokeLineJoin = 'Round'; $p.StrokeStartLineCap = 'Round'; $p.StrokeEndLineCap = 'Round'; $p.SnapsToDevicePixels = $false
        $p
    }
    $g = New-Object System.Windows.Media.LinearGradientBrush; $g.StartPoint = '0,0.5'; $g.EndPoint = '1,0.5'
    foreach ($s in @(@(0, '#005AF1AE'), @(0.2, '#005AF1AE'), @(0.44, '#665AF1AE'), @(0.5, '#D95AF1AE'), @(0.503, '#005AF1AE'), @(1, '#005AF1AE'))) {
        [void]$g.GradientStops.Add((New-ThemeStop $s[1] $s[0]))
    }
    $tr = New-Object System.Windows.Media.TranslateTransform(-0.6, 0); $g.RelativeTransform = $tr
    $base = & $mk (Brush '#2E3ADDA6') 2.6
    $glow = & $mk $g 4; $glow.Visibility = 'Collapsed'
    [void]$U.WelEcg.Children.Add($base); [void]$U.WelEcg.Children.Add($glow)
    @{ Base = $base; Glow = $glow; Tr = $tr }
}
function Show-Welcome {
    $U.Body.Visibility = 'Collapsed'; $U.HdrLeft.Visibility = 'Hidden'; $U.vWelcome.Visibility = 'Visible'
    # Arrivée en douceur : la présentation, puis le bouton
    foreach ($el in $U.WelTop, $U.WelBottom) {
        if (-not ($el.RenderTransform -is [System.Windows.Media.TranslateTransform])) { $el.RenderTransform = New-Object System.Windows.Media.TranslateTransform }
    }
    Fade $U.WelTop 0 1 60 420
    $sl = New-Object System.Windows.Media.Animation.DoubleAnimation(14, 0, [TimeSpan]::FromMilliseconds(480)); $sl.EasingFunction = $qe
    if ($Cfg.Anim) { $U.WelTop.RenderTransform.BeginAnimation([System.Windows.Media.TranslateTransform]::YProperty, $sl) }
    Fade $U.WelBottom 0 1 320 420
    $sl2 = New-Object System.Windows.Media.Animation.DoubleAnimation(18, 0, [TimeSpan]::FromMilliseconds(480)); $sl2.BeginTime = [TimeSpan]::FromMilliseconds(320); $sl2.EasingFunction = $qe
    if ($Cfg.Anim) { $U.WelBottom.RenderTransform.BeginAnimation([System.Windows.Media.TranslateTransform]::YProperty, $sl2) }
    # Le « bip » parcourt le grand tracé tant que la page d'accueil est affichée
    Fade $U.WelEcg 0 1 250 900
    Start-Ecg $WelTrace 0.4 4.6 5.6 ([System.Windows.Media.Animation.RepeatBehavior]::Forever)
}
# Fenêtre à l'arrière-plan ou réduite : l'animation s'arrête, le processeur aussi
$Win.Add_Deactivated({ if ($U.vWelcome.Visibility -eq 'Visible') { Stop-Ecg $WelTrace } })
$Win.Add_Activated({ if ($U.vWelcome.Visibility -eq 'Visible') { Start-Ecg $WelTrace 0.4 4.6 5.6 ([System.Windows.Media.Animation.RepeatBehavior]::Forever) } })
function Enter-App {
    Stop-Ecg $WelTrace   # plus rien à animer une fois l'accueil quitté
    $script:WelKeep = $false
    $U.vWelcome.Visibility = 'Collapsed'; $U.HdrLeft.Visibility = 'Visible'; $U.Body.Visibility = 'Visible'
    Fade $U.Body 0 1 0 260
    Show-Home
}
$script:WelKeep = $false
$U.BtnWelcome.Add_Click({
    # Une opération était en cours quand on est revenu à l'accueil : on retrouve la page telle quelle
    if ($script:WelKeep) {
        $script:WelKeep = $false; Stop-Ecg $WelTrace
        $U.vWelcome.Visibility = 'Collapsed'; $U.HdrLeft.Visibility = 'Visible'; $U.Body.Visibility = 'Visible'; Fade $U.Body 0 1 0 260
    } else { Enter-App }
})
# Un clic sur le logo ramène à la page d'accueil
$U.HdrLeft.Add_Click({
    if ($U.vWelcome.Visibility -eq 'Visible') { return }
    $script:WelKeep = [bool]($script:Running -or -not $U.TabDiag.IsEnabled)
    Show-Welcome
})

# =====================================================================
#  Onglets : chaque option du logiciel a le sien
# =====================================================================
$script:TabSync = $false
$TabNames = @('TabDiag', 'TabUpd', 'TabApps', 'TabStart', 'TabDup', 'TabPc', 'TabUsers', 'TabRep', 'TabDisk', 'TabUsb', 'TabSet', 'TabNews')
# Coche l'onglet qui correspond à l'écran affiché, sans relancer son ouverture
function Sync-Tab([string]$name) {
    if ($U[$name].IsChecked) { return }
    $script:TabSync = $true
    try { $U[$name].IsChecked = $true } finally { $script:TabSync = $false }
}
# Pendant un diagnostic, les autres onglets sont verrouillés (le diagnostic occupe la fenêtre)
function Set-TabsLocked([bool]$locked) {
    foreach ($t in $TabNames) { if ($t -ne 'TabDiag') { $U[$t].IsEnabled = -not $locked } }
}

function Open-Tab([string]$tag) {
    $U.PwdOverlay.Visibility = 'Collapsed'
    switch ($tag) {
        'diag'  { Show-Home }
        'users' {
            try { Build-Users } catch { [void](Show-Message ('Impossible de lire les comptes : ' + $_.Exception.Message) 'Error') }
            Show-View 'vUsers'
        }
        'rep'   { Show-Reports }
        'pc'    { Show-PcSheet }
        'upd'   { Show-Updates }
        'dup'   { Show-Dup }
        'apps'  { Show-Apps }
        'start' { Show-Start }
        'disk'  { Show-Disks }
        'usb'   { Show-Usb }
        'set'   { Show-Settings }
        'news'  { Show-News }
    }
}
foreach ($t in $TabNames) {
    $U[$t].Add_Checked({ param($s, $e) $U.PageTitle.Text = $(if ($s.Content) { [string]$s.Content.Children[1].Text } else { [string]$s.ToolTip }); if (-not $script:TabSync) { Open-Tab ([string]$s.Tag) } })
}

# =====================================================================
#  Fiche du PC : matériel, périphériques et versions de pilotes (lecture seule)
# =====================================================================
# Lancé dans un runspace à part : la fenêtre reste fluide pendant la lecture
$PcInfoScript = {
    $ErrorActionPreference = 'Stop'
    $fr = [Globalization.CultureInfo]'fr-FR'
    $sections = New-Object System.Collections.ArrayList
    function Size($b) {
        $b = [double]$b
        if ($b -ge 1TB) { return ($b / 1TB).ToString('0.##', $fr) + ' To' }
        if ($b -ge 1GB) { return ($b / 1GB).ToString('0.#', $fr) + ' Go' }
        if ($b -ge 1MB) { return ($b / 1MB).ToString('0', $fr) + ' Mo' }
        return ($b / 1KB).ToString('0', $fr) + ' Ko'
    }
    function D($d) { if ($d -is [datetime] -and $d.Year -gt 1980) { return $d.ToString('dd/MM/yyyy') }; return '' }
    function Clean($s) { return ([string]$s -replace '\s+', ' ').Trim() }
    function Item([string]$title, [System.Collections.Specialized.OrderedDictionary]$fields, [string]$alert = '', [string]$group = '') {
        $f = [ordered]@{}
        foreach ($k in $fields.Keys) {
            $v = Clean $fields[$k]
            # Textes de remplissage laissés par certains fabricants (ASUS, MSI…) : sans intérêt
            if ($v -match '^(System (Product Name|Serial Number|manufacturer|Version)|To be filled by O\.?E\.?M\.?|Default string|Not Specified|None|0+)$') { continue }
            if ($v) { $f[$k] = $v }
        }
        return [pscustomobject]@{ Titre = $title; Champs = $f; Alerte = $alert; Groupe = $group }
    }
    function Section([string]$id, [string]$title, [scriptblock]$body) {
        $items = New-Object System.Collections.ArrayList
        $err = ''
        try { foreach ($it in @(& $body)) { if ($it) { [void]$items.Add($it) } } } catch { $err = $_.Exception.Message }
        [void]$sections.Add([pscustomobject]@{ Id = $id; Titre = $title; Items = $items; Erreur = $err })
    }
    $cs  = Get-CimInstance Win32_ComputerSystem
    $os  = Get-CimInstance Win32_OperatingSystem
    $bio = Get-CimInstance Win32_BIOS

    Section 'sys' 'Système' {
        $nt = Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion'
        $sb = ''
        try { $sb = if ((Get-ItemProperty 'HKLM:\SYSTEM\CurrentControlSet\Control\SecureBoot\State' -ErrorAction Stop).UEFISecureBootEnabled -eq 1) { 'activé' } else { 'désactivé' } } catch {}
        $fw = if ($sb) { "UEFI (démarrage sécurisé $sb)" } else { 'BIOS classique (Legacy)' }
        Item 'Windows' ([ordered]@{
            'Édition'          = $os.Caption
            'Version'          = "$($nt.DisplayVersion)  (build $($nt.CurrentBuild).$($nt.UBR))"
            'Architecture'     = $os.OSArchitecture
            'Installé le'      = (D $os.InstallDate)
            'Dernier démarrage'= $os.LastBootUpTime.ToString('dd/MM/yyyy HH:mm')
            'Mode de démarrage'= $fw
        })
        Item 'Ordinateur' ([ordered]@{
            'Nom du PC'        = $env:COMPUTERNAME
            'Fabricant'        = $cs.Manufacturer
            'Modèle'           = $cs.Model
            'Type'             = $(if ($cs.PCSystemType -eq 2) { 'Portable' } else { 'Fixe' })
            'Numéro de série'  = $bio.SerialNumber
        })
    }
    Section 'cpu' 'Processeur' {
        foreach ($p in @(Get-CimInstance Win32_Processor)) {
            Item (Clean $p.Name) ([ordered]@{
                'Fabricant'        = $p.Manufacturer
                'Cœurs / threads'  = "$($p.NumberOfCores) cœurs, $($p.NumberOfLogicalProcessors) threads"
                'Fréquence de base'= ([double]$p.MaxClockSpeed / 1000).ToString('0.00', $fr) + ' GHz'
                'Cache L2 / L3'    = "$(Size ([double]$p.L2CacheSize * 1KB)) / $(Size ([double]$p.L3CacheSize * 1KB))"
                'Socket'           = $p.SocketDesignation
                'Identifiant'      = $p.Caption
            })
        }
    }
    Section 'mb' 'Carte mère, BIOS et sécurité' {
        $bb = Get-CimInstance Win32_BaseBoard
        Item 'Carte mère' ([ordered]@{ 'Fabricant' = $bb.Manufacturer; 'Modèle' = $bb.Product; 'Révision' = $bb.Version })
        Item 'BIOS' ([ordered]@{ 'Fabricant' = $bio.Manufacturer; 'Version' = $bio.SMBIOSBIOSVersion; 'Date' = (D $bio.ReleaseDate); 'SMBIOS' = "$($bio.SMBIOSMajorVersion).$($bio.SMBIOSMinorVersion)" })
        try {
            $tpm = Get-CimInstance -Namespace 'root\cimv2\Security\MicrosoftTpm' -ClassName Win32_Tpm -ErrorAction Stop
            if ($tpm) {
                Item 'Puce de sécurité (TPM)' ([ordered]@{ 'Version' = (([string]$tpm.SpecVersion -split ',')[0]).Trim(); 'Fabricant' = $tpm.ManufacturerIdTxt; 'Micrologiciel' = $tpm.ManufacturerVersion; 'Activée' = $(if ($tpm.IsEnabled_InitialValue) { 'oui' } else { 'non' }) })
            }
        } catch {
            $adm = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
            Item 'Puce de sécurité (TPM)' ([ordered]@{ 'État' = $(if ($adm) { 'non détectée' } else { 'non lue (il faut les droits administrateur)' }) })
        }
    }
    Section 'ram' 'Mémoire (RAM)' {
        $mods = @(Get-CimInstance Win32_PhysicalMemory)
        $slots = 0; try { $slots = (Get-CimInstance Win32_PhysicalMemoryArray | Measure-Object MemoryDevices -Sum).Sum } catch {}
        $tot = ($mods | Measure-Object Capacity -Sum).Sum
        Item 'Total' ([ordered]@{ 'Installée' = (Size $tot); 'Utilisable par Windows' = (Size ([double]$os.TotalVisibleMemorySize * 1KB)); 'Emplacements' = $(if ($slots) { "$($mods.Count) utilisé(s) sur $slots" } else { "$($mods.Count) barrette(s)" }) })
        $types = @{ 20 = 'DDR'; 21 = 'DDR2'; 24 = 'DDR3'; 26 = 'DDR4'; 34 = 'DDR5'; 35 = 'LPDDR5' }
        foreach ($m in $mods) {
            $t = $types[[int]$m.SMBIOSMemoryType]
            Item ("Barrette " + (Clean $m.DeviceLocator)) ([ordered]@{
                'Capacité'   = (Size $m.Capacity)
                'Type'       = $t
                'Vitesse'    = $(if ($m.ConfiguredClockSpeed -and $m.Speed -and $m.ConfiguredClockSpeed -gt $m.Speed) { "$($m.ConfiguredClockSpeed) MT/s (profil XMP/EXPO activé, vitesse de base $($m.Speed) MT/s)" } elseif ($m.ConfiguredClockSpeed) { "$($m.ConfiguredClockSpeed) MT/s" } else { "$($m.Speed) MT/s" })
                'Fabricant'  = $m.Manufacturer
                'Référence'  = $m.PartNumber
                'N° de série'= $m.SerialNumber
            })
        }
    }
    Section 'disk' 'Disques et partitions' {
        $dd = @{}; foreach ($d in @(Get-CimInstance Win32_DiskDrive)) { $dd[[string]$d.Index] = $d }
        foreach ($p in @(Get-PhysicalDisk | Sort-Object DeviceId)) {
            $w = $dd[[string]$p.DeviceId]
            $media = switch ([string]$p.MediaType) { 'SSD' { 'SSD' } 'HDD' { 'Disque dur (HDD)' } default { [string]$p.MediaType } }
            $parts = @()
            try { $parts = @(Get-Partition -DiskNumber $p.DeviceId -ErrorAction Stop | Where-Object DriveLetter | ForEach-Object { "$($_.DriveLetter):" }) } catch {}
            $alert = ''; if ([string]$p.HealthStatus -and [string]$p.HealthStatus -ne 'Healthy') { $alert = "État signalé par Windows : $($p.HealthStatus)" }
            Item (Clean $p.FriendlyName) ([ordered]@{
                'Type'          = "$media, $($p.BusType)"
                'Capacité'      = (Size $p.Size)
                'Micrologiciel' = $p.FirmwareVersion
                'N° de série'   = $(if ($w) { $w.SerialNumber } else { $p.SerialNumber })
                'État'          = $(if ([string]$p.HealthStatus -eq 'Healthy') { 'Bon' } else { [string]$p.HealthStatus })
                'Lecteurs'      = ($parts -join ' ')
            }) $alert
        }
        foreach ($v in @(Get-Volume | Where-Object { $_.DriveLetter -and $_.Size } | Sort-Object DriveLetter)) {
            $pct = [math]::Round(100 * $v.SizeRemaining / $v.Size)
            $alert = ''; if ($pct -lt 10) { $alert = "Presque plein : $pct % libre" }
            $name = "Lecteur $($v.DriveLetter):"; if ($v.FileSystemLabel) { $name += "  « $($v.FileSystemLabel) »" }
            Item $name ([ordered]@{ 'Taille' = (Size $v.Size); 'Libre' = "$(Size $v.SizeRemaining) ($pct %)"; 'Système de fichiers' = $v.FileSystem; 'Type' = [string]$v.DriveType }) $alert
        }
    }
    Section 'gpu' 'Carte graphique et écrans' {
        # Win32_VideoController plafonne la mémoire à 4 Go : la vraie valeur est dans le registre du pilote
        $vram = @{}
        $cls = 'SYSTEM\CurrentControlSet\Control\Class\{4d36e968-e325-11ce-bfc1-08002be10318}'
        foreach ($n in '0000', '0001', '0002', '0003', '0004', '0005') {
            try {
                $k = [Microsoft.Win32.Registry]::LocalMachine.OpenSubKey("$cls\$n")
                if (-not $k) { continue }
                $desc = [string]$k.GetValue('DriverDesc'); $q = $k.GetValue('HardwareInformation.qwMemorySize'); $k.Close()
                if ($desc -and $q) { $vram[$desc] = [double]$q }
            } catch {}
        }
        foreach ($g in @(Get-CimInstance Win32_VideoController)) {
            $mem = if ($vram[[string]$g.Name]) { $vram[[string]$g.Name] } elseif ([double]$g.AdapterRAM -lt 4GB - 1MB) { [double]$g.AdapterRAM } else { 0 }
            Item (Clean $g.Name) ([ordered]@{
                'Mémoire vidéo'     = $(if ($mem -gt 0) { Size $mem } else { '' })
                'Version du pilote' = $g.DriverVersion
                'Date du pilote'    = (D $g.DriverDate)
                'Affichage actuel'  = $(if ($g.CurrentHorizontalResolution) { "$($g.CurrentHorizontalResolution) × $($g.CurrentVerticalResolution) à $($g.CurrentRefreshRate) Hz" } else { '' })
            })
        }
        try {
            foreach ($m in @(Get-CimInstance -Namespace root\wmi -ClassName WmiMonitorID -ErrorAction Stop)) {
                $dec = { param($a) (($a | Where-Object { $_ -ne 0 } | ForEach-Object { [char]$_ }) -join '').Trim() }
                $n = & $dec $m.UserFriendlyName; if (-not $n) { $n = 'Écran' }
                Item ("Écran : $n") ([ordered]@{ 'Fabricant (code)' = (& $dec $m.ManufacturerName); 'Année de fabrication' = [string]$m.YearOfManufacture; 'N° de série' = (& $dec $m.SerialNumberID) })
            }
        } catch {}
    }
    Section 'net' 'Réseau' {
        foreach ($a in @(Get-NetAdapter -Physical | Sort-Object Name)) {
            Item (Clean $a.InterfaceDescription) ([ordered]@{
                'Nom'               = $a.Name
                'État'              = $(if ($a.Status -eq 'Up') { "connecté ($($a.LinkSpeed))" } else { 'déconnecté' })
                'Adresse MAC'       = $a.MacAddress
                'Version du pilote' = $a.DriverVersionString
                'Date du pilote'    = $a.DriverDate
                'Fournisseur'       = $a.DriverProvider
            })
        }
    }
    Section 'bat' 'Batterie' {
        foreach ($b in @(Get-CimInstance Win32_Battery)) {
            Item (Clean $b.Name) ([ordered]@{ 'Charge' = "$($b.EstimatedChargeRemaining) %"; 'Chimie' = $(switch ([int]$b.Chemistry) { 6 { 'Lithium-ion' } 8 { 'Lithium-polymère' } default { '' } }) })
        }
    }
    # Tous les périphériques, rangés par catégorie, avec la version de leur pilote
    Section 'dev' 'Tous les périphériques et pilotes' {
        $classes = @{
            Display = 'Cartes graphiques'; Net = 'Cartes réseau'; MEDIA = 'Son, vidéo et jeux'; AudioEndpoint = 'Entrées et sorties audio'
            USB = 'Contrôleurs USB'; USBDevice = 'Périphériques USB'; HIDClass = 'Périphériques d''interface (HID)'; Keyboard = 'Claviers'; Mouse = 'Souris et pointeurs'
            DiskDrive = 'Disques'; SCSIAdapter = 'Contrôleurs de stockage'; HDC = 'Contrôleurs IDE / SATA'; System = 'Périphériques système'
            Monitor = 'Écrans'; Bluetooth = 'Bluetooth'; Camera = 'Caméras'; Image = 'Caméras et scanners'; Printer = 'Imprimantes'
            PrintQueue = 'Files d''impression'; Processor = 'Processeurs'; SoftwareDevice = 'Périphériques logiciels'; Firmware = 'Micrologiciels'
            SecurityDevices = 'Sécurité (TPM)'; Battery = 'Batteries'; Biometric = 'Biométrie'; SmartCardReader = 'Lecteurs de cartes'
            Ports = 'Ports (COM et LPT)'; Volume = 'Volumes'; VolumeSnapshot = 'Clichés de volumes'; Computer = 'Ordinateur'
            SoftwareComponent = 'Composants logiciels'; Extension = 'Extensions de pilotes'; WPD = 'Appareils portables'; Sensor = 'Capteurs'
            MTD = 'Mémoire'; Net_Client = 'Clients réseau'; NetService = 'Services réseau'; Unknown = 'Autres périphériques'
        }
        $bad = @{}
        foreach ($e in @(Get-CimInstance Win32_PnPEntity -Filter 'ConfigManagerErrorCode <> 0')) { $bad[[string]$e.PNPDeviceID] = [int]$e.ConfigManagerErrorCode }
        foreach ($d in @(Get-CimInstance Win32_PnPSignedDriver | Where-Object DeviceName)) {
            $c = [string]$d.DeviceClass; $g = $classes[$c]; if (-not $g) { $g = $(if ($c) { $c } else { 'Autres périphériques' }) }
            $alert = ''; if ($bad.ContainsKey([string]$d.DeviceID)) { $alert = "Ne fonctionne pas correctement (code d'erreur $($bad[[string]$d.DeviceID]))" }
            Item (Clean $d.DeviceName) ([ordered]@{ 'Version' = $d.DriverVersion; 'Date' = (D $d.DriverDate); 'Éditeur' = $d.DriverProviderName }) $alert $g
        }
    }
    return [pscustomobject]@{ Date = Get-Date; Sections = $sections }
}

$script:PcData = $null; $script:PcJob = $null
$pcTimer = New-Object System.Windows.Threading.DispatcherTimer
$pcTimer.Interval = [TimeSpan]::FromMilliseconds(250)
$pcTimer.Add_Tick({
    if (-not $script:PcJob -or -not $script:PcJob.Handle.IsCompleted) { return }
    $pcTimer.Stop()
    $j = $script:PcJob; $script:PcJob = $null
    try {
        $r = $j.PS.EndInvoke($j.Handle)
        if ($r.Count -and $r[-1].Sections) { $script:PcData = $r[-1] }
        elseif ($j.PS.Streams.Error.Count) { throw $j.PS.Streams.Error[0].Exception }
    } catch {
        [void](Show-Message ("La fiche du PC n'a pas pu être lue :`n`n" + $_.Exception.Message) 'Error')
    } finally {
        try { $j.PS.Dispose(); $j.RS.Dispose() } catch {}
    }
    $U.PcLoading.Visibility = 'Collapsed'; $U.PcScroll.Visibility = 'Visible'
    $U.BtnPcRefresh.IsEnabled = $true; $U.BtnPcExport.IsEnabled = [bool]$script:PcData; $U.BtnPcPhone.IsEnabled = [bool]$script:PcData
    Render-PcSheet
})
function Start-PcRead {
    if ($script:PcJob) { return }
    $U.PcPanel.Children.Clear()
    $U.PcScroll.Visibility = 'Collapsed'; $U.PcLoading.Visibility = 'Visible'
    $U.BtnPcRefresh.IsEnabled = $false; $U.BtnPcExport.IsEnabled = $false; $U.BtnPcPhone.IsEnabled = $false
    $U.PcSub.Text = 'Lecture en cours…'
    $rs = [RunspaceFactory]::CreateRunspace(); $rs.ApartmentState = 'MTA'; $rs.Open()
    $ps = [PowerShell]::Create(); $ps.Runspace = $rs
    [void]$ps.AddScript($PcInfoScript)
    $script:PcJob = @{ PS = $ps; RS = $rs; Handle = $ps.BeginInvoke() }
    $pcTimer.Start()
}
function Show-PcSheet {
    Sync-Tab 'TabPc'
    Show-View 'vPc'
    if (-not $script:PcData -and -not $script:PcJob) { Start-PcRead }
}
function Test-PcMatch($item, [string]$q) {
    if (-not $q) { return $true }
    $all = @($item.Titre, $item.Groupe, $item.Alerte) + @($item.Champs.Values)
    foreach ($s in $all) { if ([string]$s -and ([string]$s).IndexOf($q, [StringComparison]::OrdinalIgnoreCase) -ge 0) { return $true } }
    return $false
}
# Une ligne « libellé : valeur » par information, en deux colonnes
function New-PcFields($item) {
    $g = New-Object System.Windows.Controls.Grid
    $c1 = New-Object System.Windows.Controls.ColumnDefinition; $c1.Width = '190'
    $c2 = New-Object System.Windows.Controls.ColumnDefinition
    [void]$g.ColumnDefinitions.Add($c1); [void]$g.ColumnDefinitions.Add($c2)
    $r = 0
    foreach ($k in $item.Champs.Keys) {
        [void]$g.RowDefinitions.Add((New-Object System.Windows.Controls.RowDefinition))
        $l = Text $k 13 '#A3A3A8'; $l.Margin = '0,2,12,2'
        $v = Text ([string]$item.Champs[$k]) 13 '#EBEBEC'; $v.Margin = '0,2,0,2'
        [System.Windows.Controls.Grid]::SetRow($l, $r); [System.Windows.Controls.Grid]::SetRow($v, $r); [System.Windows.Controls.Grid]::SetColumn($v, 1)
        [void]$g.Children.Add($l); [void]$g.Children.Add($v); $r++
    }
    return $g
}
function New-PcAlert([string]$t) {
    $a = Text ('⚠  ' + $t) 13 '#F87171' 'SemiBold'; $a.Margin = '0,4,0,0'
    return $a
}
function Render-PcSheet {
    $P = $U.PcPanel; $P.Children.Clear()
    $d = $script:PcData
    if (-not $d) { $U.PcSub.Text = 'La fiche n''a pas pu être lue. Cliquez sur « Relire la fiche ».'; return }
    $q = $U.PcSearch.Text.Trim()
    $nDev = 0; $nBad = 0
    foreach ($s in $d.Sections) { if ($s.Id -eq 'dev') { $nDev = $s.Items.Count; $nBad = @($s.Items | Where-Object Alerte).Count } }
    $sub = "$env:COMPUTERNAME  ·  lue le " + $d.Date.ToString('dd/MM/yyyy à HH:mm') + "  ·  $nDev périphériques"
    if ($nBad) { $sub += "  ·  $nBad en erreur" }
    $U.PcSub.Text = $sub
    $shown = 0
    foreach ($s in $d.Sections) {
        $items = @($s.Items | Where-Object { Test-PcMatch $_ $q })
        if (-not $items.Count -and ($q -or -not $s.Erreur)) { continue }
        $shown++
        $card = New-Card
        $card.Padding = '18,14'
        $sp = New-Object System.Windows.Controls.StackPanel
        $hd = Text $s.Titre 16 '#F0F4F2' 'SemiBold'; $hd.Margin = '0,0,0,8'
        [void]$sp.Children.Add($hd)
        if ($s.Erreur) { $e = Text ('Lecture impossible : ' + $s.Erreur) 13 '#FBBF24'; [void]$sp.Children.Add($e) }
        if ($s.Id -eq 'dev') {
            # Périphériques regroupés par catégorie ; un clic ouvre ou ferme la catégorie
            foreach ($grp in @($items | Group-Object Groupe | Sort-Object Name)) {
                $gBad = @($grp.Group | Where-Object Alerte).Count
                $head = New-Object System.Windows.Controls.Border
                $head.Background = (Fill '#232325'); $head.BorderBrush = (Brush '#545458'); $head.BorderThickness = 1; $head.CornerRadius = 6
                $head.Padding = '10,7'; $head.Margin = '0,0,0,4'; $head.Cursor = 'Hand'
                $open = [bool]$q -or $gBad -gt 0
                $label = "$(if ($open) { '▾' } else { '▸' })   $($grp.Name)   ($($grp.Count))"
                if ($gBad) { $label += "   ·   $gBad en erreur" }
                $ht = Text $label 13.5 $(if ($gBad) { '#F87171' } else { '#E1E1E5' }) 'SemiBold'
                $head.Child = $ht
                $body = New-Object System.Windows.Controls.StackPanel
                $body.Margin = '14,2,0,10'; $body.Visibility = $(if ($open) { 'Visible' } else { 'Collapsed' })
                foreach ($it in @($grp.Group | Sort-Object Titre)) {
                    $row = New-Object System.Windows.Controls.StackPanel; $row.Margin = '0,3,0,5'
                    [void]$row.Children.Add((Text $it.Titre 13.5 '#EBEBEC' 'SemiBold'))
                    $meta = @(); foreach ($k in $it.Champs.Keys) { $meta += "$k $($it.Champs[$k])" }
                    if ($meta.Count) { [void]$row.Children.Add((Text ($meta -join '   ·   ') 12.5 '#A3A3A8')) }
                    if ($it.Alerte) { [void]$row.Children.Add((New-PcAlert $it.Alerte)) }
                    [void]$body.Children.Add($row)
                }
                $head.Tag = @{ Body = $body; Text = $ht; Name = $grp.Name; Count = $grp.Count; Bad = $gBad }
                $head.Add_MouseLeftButtonUp({
                    param($snd, $ev)
                    $t = $snd.Tag; $vis = $t.Body.Visibility -ne 'Visible'
                    $t.Body.Visibility = $(if ($vis) { 'Visible' } else { 'Collapsed' })
                    $l = "$(if ($vis) { '▾' } else { '▸' })   $($t.Name)   ($($t.Count))"; if ($t.Bad) { $l += "   ·   $($t.Bad) en erreur" }
                    $t.Text.Text = $l
                })
                [void]$sp.Children.Add($head); [void]$sp.Children.Add($body)
            }
        } else {
            $first = $true
            foreach ($it in $items) {
                if (-not $first) { $sep = New-Object System.Windows.Controls.Border; $sep.Height = 1; $sep.Background = (Fill '#323235'); $sep.Margin = '0,8,0,8'; [void]$sp.Children.Add($sep) }
                $first = $false
                if ($it.Titre) { $t = Text $it.Titre 14.5 '#EBEBEC' 'SemiBold'; $t.Margin = '0,0,0,4'; [void]$sp.Children.Add($t) }
                [void]$sp.Children.Add((New-PcFields $it))
                if ($it.Alerte) { [void]$sp.Children.Add((New-PcAlert $it.Alerte)) }
            }
        }
        $card.Child = $sp
        [void]$P.Children.Add($card)
    }
    if (-not $shown) { $n = Text "Rien ne correspond à « $q »." 14 '#A3A3A8'; $n.Margin = '0,20,0,0'; $n.HorizontalAlignment = 'Center'; [void]$P.Children.Add($n) }
    $U.PcScroll.ScrollToTop()
}
$pcSearchTimer = New-Object System.Windows.Threading.DispatcherTimer; $pcSearchTimer.Interval = [TimeSpan]::FromMilliseconds(250)
$pcSearchTimer.Add_Tick({ $pcSearchTimer.Stop(); if ($script:PcData) { Render-PcSheet } })
$U.PcSearch.Add_TextChanged({
    $U.PcSearchHint.Visibility = $(if ($U.PcSearch.Text) { 'Collapsed' } else { 'Visible' })
    $pcSearchTimer.Stop(); $pcSearchTimer.Start()
})
$U.BtnPcRefresh.Add_Click({ Start-PcRead })

# --- La fiche sur le téléphone : même partage Wi-Fi et même mise en page que le rapport
function ConvertTo-MobilePcHtml {
    $d = $script:PcData; $E = { param($s) [Net.WebUtility]::HtmlEncode((Format-Plural ([string]$s))) }
    $sb = New-Object System.Text.StringBuilder
    [void]$sb.Append("<!DOCTYPE html><html lang=""fr""><head><meta charset=""utf-8""><meta name=""viewport"" content=""width=device-width, initial-scale=1, viewport-fit=cover""><meta name=""color-scheme"" content=""light dark""><meta name=""theme-color"" content=""#0F7558""><meta name=""format-detection"" content=""telephone=no, date=no, address=no, email=no""><title>Fiche du PC $(& $E $env:COMPUTERNAME)</title><style>$(Get-MobileCss '#0F7558,#3ADDA7' 0)</style></head><body><div class=""wrap""><div class=""hero""><div><div class=""cap"">Fiche du PC</div><div class=""grade"">$(& $E $env:COMPUTERNAME)</div><p>Lue le $($d.Date.ToString('dd/MM/yyyy à HH:mm'))</p></div></div><div class=""col"" style=""margin-top:12px"">")
    foreach ($s in $d.Sections) {
        if (-not $s.Items.Count) { continue }
        $dev = $s.Id -eq 'dev'
        [void]$sb.Append("<details$(if (-not $dev) { ' open' })><summary><span class=""t"">$(& $E $s.Titre)</span><span class=""bd"">$($s.Items.Count)</span></summary><div class=""body"">")
        if ($dev) {
            foreach ($grp in @($s.Items | Group-Object Groupe | Sort-Object Name)) {
                $bad = @($grp.Group | Where-Object Alerte).Count
                [void]$sb.Append("<details$(if ($bad) { ' open' })><summary><span class=""t"">$(& $E $grp.Name)</span><span class=""bd"">$($grp.Count)</span></summary><div class=""body"">")
                foreach ($it in @($grp.Group | Sort-Object Titre)) {
                    $meta = @(); foreach ($k in $it.Champs.Keys) { $meta += "$k $($it.Champs[$k])" }
                    [void]$sb.Append("<div><b>$(& $E $it.Titre)</b><div class=""sec"">$(& $E ($meta -join ' · '))</div>")
                    if ($it.Alerte) { [void]$sb.Append("<div class=""pt crit"">⚠ $(& $E $it.Alerte)</div>") }
                    [void]$sb.Append('</div>')
                }
                [void]$sb.Append('</div></details>')
            }
        } else {
            foreach ($it in $s.Items) {
                if ($it.Titre) { [void]$sb.Append("<div class=""tt"">$(& $E $it.Titre)</div>") }
                [void]$sb.Append('<dl class="kv">')
                foreach ($k in $it.Champs.Keys) { [void]$sb.Append("<dt>$(& $E $k)</dt><dd>$(& $E $it.Champs[$k])</dd>") }
                [void]$sb.Append('</dl>')
                if ($it.Alerte) { [void]$sb.Append("<div class=""pt crit"">⚠ $(& $E $it.Alerte)</div>") }
            }
        }
        [void]$sb.Append('</div></details>')
    }
    [void]$sb.Append("</div><footer>Diagnostic PC $Version · © GabiWare</footer></div></body></html>")
    return $sb.ToString()
}
# Un clic affiche le QR code en haut de la fiche, un second l'arrête
$U.BtnPcPhone.Add_Click({
    if ($script:Share -and $script:Share.Card -eq $U.PcPhone) { Stop-PhoneShare; return }
    if ($script:PcData) { Start-PhoneShare (ConvertTo-MobilePcHtml) $U.PcPhone $null 'La fiche s''affiche, adaptée' (Get-PcMail) }
})

# Export : une page HTML lisible dans n'importe quel navigateur (et imprimable en PDF)
function Export-PcSheet {
    $d = $script:PcData; if (-not $d) { return $null }
    $enc = { param($s) [Net.WebUtility]::HtmlEncode((Format-Plural ([string]$s))) }
    $sb = New-Object System.Text.StringBuilder
    [void]$sb.Append(@"
<!DOCTYPE html><html lang="fr"><head><meta charset="utf-8"><title>Fiche du PC - $($env:COMPUTERNAME)</title>
<style>
body{font-family:'Segoe UI',Arial,sans-serif;background:#F3F7F6;color:#121F1B;margin:0;padding:32px}
.wrap{max-width:920px;margin:0 auto}
h1{margin:0;font-size:26px}.sub{color:#55555B;margin:4px 0 22px}
section{background:#fff;border:1px solid #D3D3D9;padding:16px 20px;margin-bottom:12px;break-inside:avoid}
h2{color:#0F7558;font-size:17px;margin:0 0 10px}h3{font-size:15px;margin:12px 0 4px}h4{font-size:14px;margin:14px 0 4px;color:#1F2D29}
table{border-collapse:collapse;width:100%}td{padding:3px 0;font-size:13.5px;vertical-align:top}td.k{color:#626267;width:200px}
.dev{font-size:13px;padding:3px 0;border-bottom:1px solid #F3F7F6}.dev b{font-weight:600}.dev span{color:#626267}
.alert{color:#b91c1c;font-weight:600}
footer{color:#626267;font-size:12px;text-align:center;margin-top:20px}
@media print{body{background:#fff;padding:0}section{border-color:#ccc}}
</style></head><body><div class="wrap">
<h1>Fiche du PC : $(& $enc $env:COMPUTERNAME)</h1><div class="sub">Lue le $($d.Date.ToString('dd/MM/yyyy à HH:mm')) par Diagnostic PC $Version</div>
"@)
    foreach ($s in $d.Sections) {
        if (-not $s.Items.Count) { continue }
        [void]$sb.Append("<section><h2>$(& $enc $s.Titre)</h2>")
        if ($s.Id -eq 'dev') {
            foreach ($grp in @($s.Items | Group-Object Groupe | Sort-Object Name)) {
                [void]$sb.Append("<h4>$(& $enc $grp.Name) ($($grp.Count))</h4>")
                foreach ($it in @($grp.Group | Sort-Object Titre)) {
                    $meta = @(); foreach ($k in $it.Champs.Keys) { $meta += "$k $($it.Champs[$k])" }
                    [void]$sb.Append("<div class=""dev""><b>$(& $enc $it.Titre)</b> <span>$(& $enc ($meta -join ' · '))</span>")
                    if ($it.Alerte) { [void]$sb.Append(" <span class=""alert"">⚠ $(& $enc $it.Alerte)</span>") }
                    [void]$sb.Append('</div>')
                }
            }
        } else {
            foreach ($it in $s.Items) {
                if ($it.Titre) { [void]$sb.Append("<h3>$(& $enc $it.Titre)</h3>") }
                [void]$sb.Append('<table>')
                foreach ($k in $it.Champs.Keys) { [void]$sb.Append("<tr><td class=""k"">$(& $enc $k)</td><td>$(& $enc $it.Champs[$k])</td></tr>") }
                [void]$sb.Append('</table>')
                if ($it.Alerte) { [void]$sb.Append("<div class=""alert"">⚠ $(& $enc $it.Alerte)</div>") }
            }
        }
        [void]$sb.Append('</section>')
    }
    [void]$sb.Append("<footer>Diagnostic PC $Version · © GabiWare</footer></div></body></html>")
    $dir = Join-Path $Root 'Rapports\Fiches'
    New-Item -ItemType Directory -Force $dir | Out-Null
    $file = Join-Path $dir ("Fiche_$($env:COMPUTERNAME)_" + $d.Date.ToString('yyyy-MM-dd_HH-mm') + '.html')
    [IO.File]::WriteAllText($file, $sb.ToString(), (New-Object System.Text.UTF8Encoding($true)))
    return $file
}
$U.BtnPcExport.Add_Click({
    try {
        $f = Export-PcSheet
        if ($f -and (Show-Message ("La fiche est enregistrée ici :`n" + $f + "`n`nVous pouvez l'ouvrir dans votre navigateur, puis l'imprimer ou l'enregistrer en PDF.") 'Information' 'YesNo' 'Ouvrir la fiche' 'Fermer') -eq 'Yes') { Start-Process $f }
    } catch { [void](Show-Message ("L'export n'a pas pu se faire :`n`n" + $_.Exception.Message) 'Error') }
})

# =====================================================================
#  Mises à jour : logiciels (winget) + Windows Update, classées par importance,
#  installées une par une au choix, avec un historique pour revenir en arrière
# =====================================================================
$UpdHistFile = Join-Path $Root 'Rapports\Historique\MisesAJour.json'
$UpdSync = [hashtable]::Synchronized(@{ Status = ''; Cancel = $false })
$script:UpdTask = $null; $script:UpdItems = @(); $script:UpdScanned = $null; $script:UpdWuHist = @()
$UpdLvl = [ordered]@{
    'Critique'    = @{ Fg = '#F87171'; Bg = '#33232A'; Bar = '#EF4444'; Titre = 'Critiques : à installer dès maintenant' }
    'Importante'  = @{ Fg = '#FBBF24'; Bg = '#2F2A1E'; Bar = '#F59E0B'; Titre = 'Importantes' }
    'Recommandée' = @{ Fg = '#CFE3DB'; Bg = '#28282C'; Bar = '#2FCF9C'; Titre = 'Recommandées' }
    'Facultative' = @{ Fg = '#B2B2B7'; Bg = '#232325'; Bar = '#8C8C91'; Titre = 'Facultatives : seulement si vous en avez besoin' }
}
# Outils communs aux tâches de fond (recherche, installation, retour arrière)
$UpdCommon = @'
$ErrorActionPreference = 'Stop'
function Find-Winget {
    $c = Get-Command winget.exe -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($c) { return $c.Source }
    $p = Get-ChildItem "$env:ProgramFiles\WindowsApps\Microsoft.DesktopAppInstaller_*_x64__8wekyb3d8bbwe\winget.exe" -ErrorAction SilentlyContinue | Sort-Object FullName -Descending | Select-Object -First 1
    if ($p) { return $p.FullName }
    return $null
}
function Run-Winget([string[]]$a, [int]$timeout = 1200) {
    $exe = Find-Winget
    if (-not $exe) { throw "winget (« Programme d'installation d'application » de Microsoft) n'est pas installé sur ce PC." }
    $out = Join-Path $env:TEMP ('diag_wg_' + [guid]::NewGuid().ToString('N').Substring(0, 8) + '.txt')
    $p = Start-Process -FilePath $exe -ArgumentList $a -WindowStyle Hidden -PassThru -RedirectStandardOutput $out
    $null = $p.Handle
    $sw = [Diagnostics.Stopwatch]::StartNew()
    while (-not $p.HasExited) {
        if ($sw.Elapsed.TotalSeconds -gt $timeout) { try { $p.Kill() } catch {}; break }
        Start-Sleep -Milliseconds 300
    }
    $p.WaitForExit()
    $txt = ''; try { $txt = [IO.File]::ReadAllText($out, [Text.Encoding]::UTF8); Remove-Item $out -Force } catch {}
    return [pscustomobject]@{ Code = $p.ExitCode; Text = $txt }
}
# Tableau de winget (colonnes repérées par la ligne de titres)
function Parse-WingetTable([string]$text) {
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
            $a = $starts[$k]; $b = $l.Length; if ($k + 1 -lt $starts.Count) { $b = [math]::Min($starts[$k + 1], $l.Length) }
            if ($a -ge $l.Length) { $f += '' } else { $f += $l.Substring($a, $b - $a).Trim() }
        }
        if ($f[1] -and $f[1] -notmatch '\s' -and $f[3]) { [void]$out.Add([pscustomobject]@{ Nom = $f[0]; Id = $f[1]; Version = $f[2]; Nouvelle = $f[3] }) }
    }
    return $out
}
'@
$UpdCommon += "`n" + [IO.File]::ReadAllText((Join-Path $ScriptDir 'MajCommun.ps1'))
. (Join-Path $ScriptDir 'MajCommun.ps1')
$UpdSkipFile = Join-Path $Root 'Rapports\Historique\MajSansEffet.json'   # annoncées par winget mais impossibles à installer
$script:UpdSkip = @(); $script:UpdStale = $false

# --- Recherche ---
$UpdWingetScript = @'
$o = [pscustomobject]@{ Winget = @(); Err = '' }
try {
    $r = Run-Winget @('upgrade', '--include-unknown', '--accept-source-agreements', '--disable-interactivity') 300
    $o.Winget = @(Parse-WingetTable $r.Text)
    Add-WingetSites $o.Winget (Find-Winget)
    if (-not $o.Winget.Count -and $r.Text -notmatch '(?i)aucun|no installed package|no applicable|no available upgrade|----') { $o.Err = 'winget n''a pas répondu correctement (code ' + $r.Code + ').' }
} catch { $o.Err = $_.Exception.Message }
$o
'@
$UpdScanScript = $UpdCommon + @'
$res = [ordered]@{ Winget = @(); WingetErr = ''; Wu = @(); WuErr = ''; WuHist = @(); Devices = @(); DevCount = 0; DevErr = '' }
# Les logiciels (winget) sont cherchés à côté, pendant que Windows Update cherche de son côté
$wps = [PowerShell]::Create(); $wh = $null
try { [void]$wps.AddScript([string]$args[0]).AddStatement().AddScript([string]$args[1]); $wh = $wps.BeginInvoke() } catch { $res.WingetErr = $_.Exception.Message }
$S.Status = 'Logiciels et Windows : recherche (cela peut prendre 1 à 3 minutes)…'
try {
    $ses = New-Object -ComObject Microsoft.Update.Session
    $ses.ClientApplicationID = 'Diagnostic PC'
    $se = $ses.CreateUpdateSearcher()
    $sr = $se.Search('IsInstalled=0 and IsHidden=0')
    $res.Wu = @(foreach ($u in $sr.Updates) {
        $cats = @(); foreach ($c in $u.Categories) { $cats += [string]$c.Name }
        $kb = @(); foreach ($k in $u.KBArticleIDs) { $kb += [string]$k }
        [pscustomobject]@{ Titre = [string]$u.Title; Id = [string]$u.Identity.UpdateID; Sev = [string]$u.MsrcSeverity; Cats = $cats; Kb = ($kb -join ','); Pilote = ($u.Type -eq 2); Facultative = [bool]$u.BrowseOnly; Taille = [double]$u.MaxDownloadSize }
    })
    # Historique de Windows Update : les mises à jour « KB » récentes peuvent se désinstaller
    $S.Status = 'Windows Update : lecture de l''historique…'
    $n = $se.GetTotalHistoryCount()
    if ($n -gt 0) {
        $seen = @{}
        $wuh = @(foreach ($h in $se.QueryHistory(0, [math]::Min($n, 80))) {
            if ($h.Operation -ne 1 -or $h.ResultCode -ne 2) { continue }
            $m = [regex]::Match([string]$h.Title, 'KB(\d{6,8})')
            if (-not $m.Success -or $seen.ContainsKey($m.Groups[1].Value)) { continue }
            if ([string]$h.Title -match '(?i)defender|antivirus|intelligence|malicious software|logiciel malveillant|security platform|sécurité windows') { continue }
            $seen[$m.Groups[1].Value] = $true
            [pscustomobject]@{ Titre = [string]$h.Title; Kb = $m.Groups[1].Value; Date = $h.Date.ToLocalTime() }
        })
        $res.WuHist = @($wuh | Select-Object -First 12)
    }
} catch { $res.WuErr = $_.Exception.Message }
# Pilotes des périphériques : appareils en panne, carte graphique, pilotes anciens (à chercher manuellement)
$S.Status = 'Périphériques : lecture des pilotes…'
try {
    $vend = @{ '10DE' = 'NVIDIA'; '1002' = 'AMD'; '1022' = 'AMD'; '8086' = 'Intel'; '8087' = 'Intel' }
    $site = @{ NVIDIA = 'https://www.nvidia.com/fr-fr/drivers/'; AMD = 'https://www.amd.com/fr/support/download/drivers.html'; Intel = 'https://www.intel.fr/content/www/fr/fr/support/detect.html' }
    $codes = @{ 1 = 'mal configuré'; 3 = 'pilote endommagé'; 10 = 'ne peut pas démarrer'; 18 = 'pilote à réinstaller'; 19 = 'configuration endommagée'; 24 = 'absent ou mal installé'; 28 = 'aucun pilote installé'; 31 = 'ne fonctionne pas correctement'; 37 = 'pilote refusé par Windows'; 39 = 'pilote endommagé ou manquant'; 43 = 'arrêté par Windows (erreur)'; 48 = 'pilote bloqué (incompatible)'; 52 = 'signature du pilote non vérifiée' }
    $cat = { param([string]$id) 'https://www.catalog.update.microsoft.com/Search.aspx?q=' + [uri]::EscapeDataString(($id -replace '(?i)^((PCI|USB|ACPI|HID|BTH|HDAUDIO)\\[^\\]+?)(&SUBSYS.*|&REV.*|\\.*)$', '$1')) }
    $vnd = { param([string]$id) $m = [regex]::Match($id, '(?i)(VEN|VID)_([0-9A-F]{4})'); if ($m.Success) { $vend[$m.Groups[2].Value.ToUpper()] } }
    $drv = @(Get-CimInstance Win32_PnPSignedDriver | Where-Object DeviceName)
    $dl = New-Object Collections.ArrayList; $seen = @{}
    foreach ($e in @(Get-CimInstance Win32_PnPEntity -Filter 'ConfigManagerErrorCode <> 0')) {
        $c = [int]$e.ConfigManagerErrorCode; if ($c -eq 22 -or $c -eq 45) { continue }   # désactivé volontairement, ou débranché
        $id = [string]$e.PNPDeviceID; $seen[$id] = 1; $v = & $vnd $id
        $pb = $codes[$c]; if (-not $pb) { $pb = "erreur $c" }
        [void]$dl.Add([pscustomobject]@{ Kind = 'bad'; Nom = $(if ($e.Name) { [string]$e.Name } else { 'Appareil inconnu' }); Detail = "$pb (code $c)"; Cat = (& $cat $id); Site = $(if ($v) { $site[$v] } else { '' }); Vendor = [string]$v })
    }
    foreach ($g in @(Get-CimInstance Win32_VideoController)) {
        $id = [string]$g.PNPDeviceID; if ($seen[$id]) { continue }; $v = & $vnd $id; if (-not $v) { continue }; $seen[$id] = 1
        $dt = ''; try { $dt = ' du ' + ([datetime]$g.DriverDate).ToString('dd/MM/yyyy') } catch {}
        [void]$dl.Add([pscustomobject]@{ Kind = 'gpu'; Nom = [string]$g.Name; Detail = "Pilote $($g.DriverVersion)$dt"; Cat = (& $cat $id); Site = $site[$v]; Vendor = [string]$v })
    }
    $lim = (Get-Date).AddYears(-3)
    foreach ($d in $drv) {
        $id = [string]$d.DeviceID; if ($seen[$id] -or $id -match '^(?i)(ROOT|SWD|BTHENUM|BTHLEDEVICE|\{)') { continue }
        if ([string]$d.DeviceClass -notmatch '^(?i)(DISPLAY|NET|MEDIA|BLUETOOTH|CAMERA|IMAGE|SCSIADAPTER|HDC)$') { continue }
        if ([string]$d.DriverProviderName -match '(?i)microsoft' -or -not $d.DriverDate -or [datetime]$d.DriverDate -gt $lim) { continue }
        $seen[$id] = 1; $v = & $vnd $id
        [void]$dl.Add([pscustomobject]@{ Kind = 'old'; Nom = [string]$d.DeviceName; Detail = "Pilote $($d.DriverVersion) du $(([datetime]$d.DriverDate).ToString('dd/MM/yyyy'))  ·  $($d.DriverProviderName)"; Cat = (& $cat $id); Site = $(if ($v) { $site[$v] } else { '' }); Vendor = [string]$v })
    }
    foreach ($x in @(Get-HardwarePages $drv)) { [void]$dl.Add($x) }
    $res.Devices = @($dl); $res.DevCount = $drv.Count
} catch { $res.DevErr = $_.Exception.Message }
if ($wh) {
    if (-not $wh.IsCompleted) { $S.Status = 'Logiciels : fin de la recherche…' }
    try { $o = @($wps.EndInvoke($wh))[-1]; if ($o) { $res.Winget = @($o.Winget); $res.WingetErr = [string]$o.Err } else { $res.WingetErr = 'winget n''a pas répondu.' } } catch { $res.WingetErr = $_.Exception.Message }
}
try { $wps.Dispose() } catch {}
[pscustomobject]$res
'@

# --- Installation des éléments cochés (un par un ; Windows Update en un seul lot) ---
$UpdInstallScript = 'param($items, [bool]$restore)' + "`n" + $UpdCommon + @'
$out = New-Object System.Collections.ArrayList
$rp = ''
if ($restore) {
    $S.Status = 'Création du point de restauration…'
    try { Checkpoint-Computer -Description 'Avant mises à jour (Diagnostic PC)' -RestorePointType MODIFY_SETTINGS -ErrorAction Stop; $rp = 'ok' }
    catch { $rp = $_.Exception.Message }
}
$wg = @($items | Where-Object { $_.Source -eq 'winget' })
$wu = @($items | Where-Object { $_.Source -eq 'Windows' })
$tot = $items.Count; $i = 0; $ses = Get-SessionInfo
foreach ($it in $wg) {
    if ($S.Cancel) { [void]$out.Add([pscustomobject]@{ Key = $it.Key; Ok = $false; Msg = 'annulée'; Reboot = $false }); continue }
    $i++; $S.Status = "Installation $i sur $tot : $($it.Nom)…"
    try {
        $exe = Find-Winget; if (-not $exe) { throw "winget (« Programme d'installation d'application » de Microsoft) n'est pas installé sur ce PC." }
        # Explication en clair, nouvel essai sans droits administrateur si utile, lien du site si cela ne passe pas
        $x = Invoke-WingetUpgrade $exe $it.Id $it.Nom $ses.Sid $ses.Prof { $false } ([string]$it.Nouvelle)
        [void]$out.Add([pscustomobject]@{ Key = $it.Key; Ok = $x.Ok; Msg = $x.Msg; Reboot = $x.Reboot; Url = $x.Url; Partial = [bool]($x.Ok -and $x.Url); NotApplicable = [bool]$x.NotApplicable })
    } catch { [void]$out.Add([pscustomobject]@{ Key = $it.Key; Ok = $false; Msg = $_.Exception.Message; Reboot = $false; Url = (Get-WingetSite '' '' $it.Nom) }) }
}
if ($wu.Count) {
    if ($S.Cancel) { foreach ($it in $wu) { [void]$out.Add([pscustomobject]@{ Key = $it.Key; Ok = $false; Msg = 'annulée'; Reboot = $false }) } }
    else {
        try {
            $S.Status = "Windows Update : téléchargement de $($wu.Count) mise(s) à jour…"
            $ids = @($wu | ForEach-Object { $_.Id })
            $ses = New-Object -ComObject Microsoft.Update.Session
            $ses.ClientApplicationID = 'Diagnostic PC'
            $sr = $ses.CreateUpdateSearcher().Search('IsInstalled=0 and IsHidden=0')
            $col = New-Object -ComObject Microsoft.Update.UpdateColl
            $keys = @()
            foreach ($u in $sr.Updates) {
                $id = [string]$u.Identity.UpdateID
                if ($ids -contains $id) { if (-not $u.EulaAccepted) { $u.AcceptEula() }; [void]$col.Add($u); $keys += ($wu | Where-Object { $_.Id -eq $id } | Select-Object -First 1).Key }
            }
            if ($col.Count) {
                $dl = $ses.CreateUpdateDownloader(); $dl.Updates = $col; [void]$dl.Download()
                $S.Status = "Windows Update : installation de $($col.Count) mise(s) à jour…"
                $in = $ses.CreateUpdateInstaller(); $in.Updates = $col; $ir = $in.Install()
                for ($k = 0; $k -lt $col.Count; $k++) {
                    $rc = $ir.GetUpdateResult($k)
                    [void]$out.Add([pscustomobject]@{ Key = $keys[$k]; Ok = ($rc.ResultCode -eq 2 -or $rc.ResultCode -eq 3); Msg = $(if ($rc.ResultCode -eq 2 -or $rc.ResultCode -eq 3) { '' } else { 'Windows Update a échoué (code 0x' + ('{0:X8}' -f $rc.HResult) + ')' }); Reboot = [bool]$rc.RebootRequired })
                }
            }
            foreach ($it in $wu) { if (-not ($out | Where-Object { $_.Key -eq $it.Key })) { [void]$out.Add([pscustomobject]@{ Key = $it.Key; Ok = $false; Msg = 'plus proposée par Windows Update'; Reboot = $false }) } }
        } catch { foreach ($it in $wu) { [void]$out.Add([pscustomobject]@{ Key = $it.Key; Ok = $false; Msg = $_.Exception.Message; Reboot = $false }) } }
    }
}
[pscustomobject]@{ Results = $out; Restore = $rp }
'@

# --- Retour arrière : ancienne version d'un logiciel, ou désinstallation d'une mise à jour Windows ---
$UpdRollbackScript = 'param($entry)' + "`n" + $UpdCommon + @'
if ($entry.Source -eq 'winget') {
    $S.Status = "Vérification des versions disponibles de $($entry.Nom)…"
    $v = Run-Winget @('show', '--id', $entry.Id, '--exact', '--versions', '--accept-source-agreements', '--disable-interactivity') 180
    $lines = @($v.Text -split "`n" | ForEach-Object { ($_.TrimEnd("`r") -split "`r")[-1].Trim() })
    $sep = -1; for ($i = 0; $i -lt $lines.Count; $i++) { if ($lines[$i] -match '^-{3,}$') { $sep = $i; break } }
    $vers = @(); if ($sep -ge 0) { $vers = @($lines[($sep + 1)..($lines.Count - 1)] | Where-Object { $_ }) }
    if ($vers -notcontains $entry.Ancienne) {
        return [pscustomobject]@{ Ok = $false; Msg = "La version $($entry.Ancienne) n'est plus disponible dans winget. Il faut la télécharger sur le site de l'éditeur." }
    }
    $S.Status = "Retour de $($entry.Nom) à la version $($entry.Ancienne)…"
    $r = Run-Winget @('install', '--id', $entry.Id, '--exact', '--version', $entry.Ancienne, '--force', '--silent', '--accept-package-agreements', '--accept-source-agreements', '--disable-interactivity')
    if ($r.Code -eq 0) { return [pscustomobject]@{ Ok = $true; Msg = '' } }
    return [pscustomobject]@{ Ok = $false; Msg = "winget a renvoyé le code $($r.Code). Certains logiciels refusent d'installer une version plus ancienne : désinstallez-le d'abord, puis réessayez." }
}
$S.Status = "Désinstallation de KB$($entry.Kb)…"
$p = Start-Process -FilePath "$env:WINDIR\System32\wusa.exe" -ArgumentList @("/uninstall", "/kb:$($entry.Kb)", '/quiet', '/norestart') -WindowStyle Hidden -PassThru -Wait
switch ($p.ExitCode) {
    0          { return [pscustomobject]@{ Ok = $true; Msg = '' } }
    3010       { return [pscustomobject]@{ Ok = $true; Msg = 'Redémarrez le PC pour terminer.' } }
    2359303    { return [pscustomobject]@{ Ok = $false; Msg = 'Cette mise à jour n''est plus installée.' } }
    default    { return [pscustomobject]@{ Ok = $false; Msg = ("Windows a refusé de la retirer (code 0x{0:X8}). Les mises à jour cumulatives se retirent par Paramètres → Windows Update → Historique des mises à jour → Désinstaller des mises à jour." -f $p.ExitCode) } }
}
'@

# Importance d'une mise à jour de logiciel (winget ne la donne pas : elle se déduit du type de logiciel)
function Get-WingetLevel($u) {
    $id = [string]$u.Id; $nm = [string]$u.Nom
    if ("$id $nm" -match '(?i)preview|beta|insider|canary|nightly|alpha|\.dev\b') { return @('Facultative', 'Version de test (bêta / préversion) : elle peut contenir des bugs.') }
    if ([string]$u.Version -match '(?i)unknown|inconnu|^<') { return @('Facultative', 'Version installée inconnue : winget n''est pas sûr que ce soit une mise à jour.') }
    $lvl = 'Recommandée'; $why = 'Améliorations et corrections de bugs.'
    if ($id -match '(?i)^(Google\.Chrome|Mozilla\.Firefox|Microsoft\.Edge$|Brave\.|Opera\.|Vivaldi\.|TorProject\.|LibreWolf|Waterfox)') { $lvl = 'Critique'; $why = 'Navigateur : il est exposé à tous les sites web, ses mises à jour corrigent souvent des failles de sécurité.' }
    elseif ($id -match '(?i)AnyDesk|TeamViewer|RustDesk|Parsec|RealVNC|UltraVNC|TightVNC') { $lvl = 'Critique'; $why = 'Accès à distance : une faille permettrait de prendre le contrôle du PC.' }
    elseif ($id -match '(?i)Malwarebytes|Bitwarden|KeePass|AgileBits|1Password|Proton\.ProtonVPN|Proton\.ProtonPass|NordVPN|WireGuard|OpenVPN|ESET|Avast|AVG|Kaspersky|Bitdefender|Norton') { $lvl = 'Critique'; $why = 'Sécurité ou mots de passe : à garder toujours à jour.' }
    elseif ($id -match '(?i)Discord|Zoom|Microsoft\.Teams|SlackTechnologies|Telegram|WhatsApp|OpenWhisperSystems|Signal|Skype|Thunderbird|Element|Proton\.ProtonMail|Microsoft\.Outlook') { $lvl = 'Importante'; $why = 'Messagerie ou visio : reçoit des fichiers et des liens de l''extérieur.' }
    elseif ($id -match '(?i)Adobe\.Acrobat|Foxit|SumatraPDF|7zip|RARLab|VideoLAN|Notepad\+\+|PeaZip|Bandizip|NanaZip|Microsoft\.Office|LibreOffice|ONLYOFFICE') { $lvl = 'Importante'; $why = 'Ouvrez des fichiers venus d''ailleurs (PDF, archives, vidéos) : les failles y sont fréquentes.' }
    elseif ($id -match '(?i)Microsoft\.DotNet|VCRedist|WindowsAppRuntime|Oracle\.Java|EclipseAdoptium|OpenJDK|Python\.Python|OpenJS\.NodeJS|Git\.Git|Microsoft\.PowerShell|WebView2') { $lvl = 'Importante'; $why = 'Composant utilisé par d''autres logiciels : corrige des bugs et des failles.' }
    elseif ($id -match '(?i)Valve\.Steam|EpicGames|ElectronicArts|Ubisoft|Blizzard|GOG') { $why = 'Plateforme de jeux : corrections et nouveautés.' }
    $a = ([string]$u.Version -split '[.\s-]')[0]; $b = ([string]$u.Nouvelle -split '[.\s-]')[0]
    if ($lvl -eq 'Recommandée' -and $a -match '^\d+$' -and $b -match '^\d+$' -and [int]$b -gt [int]$a) { $why += ' Nouvelle version majeure : l''interface ou les fonctions peuvent changer.' }
    return @($lvl, $why)
}
function Get-WuLevel($w) {
    if ($w.Pilote) {
        if ($w.Facultative) { return @('Facultative', 'Pilote facultatif proposé par Windows : à n''installer que si un appareil pose problème.') }
        return @('Recommandée', 'Pilote proposé par Windows Update.')
    }
    if ($w.Sev -eq 'Critical')  { return @('Critique', 'Faille de sécurité critique corrigée par Microsoft.') }
    if ($w.Sev -eq 'Important') { return @('Importante', 'Correctif de sécurité important.') }
    if ($w.Cats -contains 'Definition Updates') { return @('Importante', 'Définitions de l''antivirus Microsoft Defender.') }
    if ($w.Facultative) { return @('Facultative', 'Mise à jour facultative (préversion ou fonction en plus).') }
    if ($w.Cats -contains 'Security Updates' -or $w.Cats -contains 'Critical Updates' -or $w.Titre -match '(?i)cumulati') { return @('Importante', 'Contient des correctifs de sécurité de Windows.') }
    return @('Recommandée', 'Mise à jour de Windows (corrections et améliorations).')
}
function Read-UpdHistory {
    if (-not (Test-Path -LiteralPath $UpdHistFile)) { return @() }
    # Lecture à plat : ConvertFrom-Json rend la liste d'un seul bloc (et les anciennes versions l'enregistraient emboîtée)
    try {
        $out = New-Object Collections.ArrayList; $todo = New-Object Collections.Stack
        $todo.Push((Get-Content -LiteralPath $UpdHistFile -Raw -Encoding UTF8 -ErrorAction Stop | ConvertFrom-Json))
        while ($todo.Count) {
            $x = $todo.Pop(); if ($null -eq $x) { continue }
            if ($x -is [array]) { for ($i = $x.Count - 1; $i -ge 0; $i--) { $todo.Push($x[$i]) } }
            elseif ($x.PSObject.Properties['value'] -and $x.PSObject.Properties['Count'] -and -not $x.PSObject.Properties['Nom']) { $todo.Push($x.value) }
            elseif ($x.Nom -and $x.Date) { [void]$out.Add($x) }
        }
        return $out.ToArray()
    } catch { return @() }
}
function Save-UpdHistory($list) {
    New-Item -ItemType Directory -Force (Split-Path $UpdHistFile) | Out-Null
    $json = ConvertTo-Json -InputObject @($list | Select-Object -Last 200) -Depth 4
    [IO.File]::WriteAllText($UpdHistFile, $json, (New-Object System.Text.UTF8Encoding($true)))
}

# Une tâche de fond à la fois ; le minuteur suit son avancement
$updTimer = New-Object System.Windows.Threading.DispatcherTimer
$updTimer.Interval = [TimeSpan]::FromMilliseconds(300)
$updTimer.Add_Tick({
    $t = $script:UpdTask; if (-not $t) { $updTimer.Stop(); return }
    $U.UpdStatus.Text = [string]$UpdSync.Status; $U.UpdLoadText.Text = [string]$UpdSync.Status
    if (-not $t.H.IsCompleted) { return }
    $updTimer.Stop(); $script:UpdTask = $null
    $res = $null; $err = ''
    try {
        $r = $t.PS.EndInvoke($t.H)
        if ($r.Count) { $res = $r[-1] }
        if (-not $res -and $t.PS.Streams.Error.Count) { $err = $t.PS.Streams.Error[0].Exception.Message }
    } catch { $err = $_.Exception.Message }
    try { $t.PS.Dispose(); $t.RS.Dispose() } catch {}
    Set-UpdBusy $false
    & $t.Done $res $err
})
function Start-UpdTask([string]$code, [object[]]$argv, [scriptblock]$done, [switch]$Changes) {
    $UpdSync.Status = ''; $UpdSync.Cancel = $false
    $rs = [RunspaceFactory]::CreateRunspace(); $rs.ApartmentState = 'STA'; $rs.Open()
    $rs.SessionStateProxy.SetVariable('S', $UpdSync)
    $ps = [PowerShell]::Create(); $ps.Runspace = $rs
    [void]$ps.AddScript($code)
    foreach ($a in $argv) { [void]$ps.AddArgument($a) }
    $script:UpdTask = @{ PS = $ps; RS = $rs; H = $ps.BeginInvoke(); Done = $done; Changes = [bool]$Changes }
    Set-UpdBusy $true
    $updTimer.Start()
}
function Set-UpdBusy([bool]$busy) {
    $U.BtnUpdScan.IsEnabled = -not $busy
    $U.UpdRestore.IsEnabled = -not $busy
    $U.BtnUpdCancel.Visibility = 'Collapsed'
    if ($busy) { $U.BtnUpdInstall.IsEnabled = $false } else { $U.UpdStatus.Text = ''; Update-UpdSelection }
    foreach ($b in @($script:UpdRowButtons)) { $b.IsEnabled = -not $busy }
    # Seule une installation (ou un retour arrière) verrouille le diagnostic, pas une simple recherche
    Update-DiagLock
}
$script:UpdRowButtons = New-Object System.Collections.ArrayList

function Show-Updates {
    Sync-Tab 'TabUpd'
    Show-View 'vUpd'
    if ((-not $script:UpdScanned -or $script:UpdStale) -and -not $script:UpdTask) { Start-UpdScan }
}
function Start-UpdScan {
    $U.UpdPanel.Children.Clear()
    $U.UpdScroll.Visibility = 'Collapsed'; $U.UpdLoading.Visibility = 'Visible'
    $U.UpdLoadTitle.Text = 'Recherche des mises à jour…'
    $U.UpdSub.Text = 'Recherche en cours : logiciels, Windows Update, puis les pilotes des périphériques.'
    Start-UpdTask $UpdScanScript @($UpdCommon, $UpdWingetScript) {
        param($res, $err)
        $U.UpdLoading.Visibility = 'Collapsed'; $U.UpdScroll.Visibility = 'Visible'
        if (-not $res) { $U.UpdSub.Text = 'La recherche a échoué : ' + $err; return }
        $script:UpdScanned = Get-Date; $script:UpdStale = $false
        $list = New-Object System.Collections.ArrayList
        $n = 0; $script:UpdHidden = 0; $ign = @($Cfg.UpdIgnore | ForEach-Object { [string]$_.Id })
        $sp = Split-WingetList @($res.Winget) $UpdSkipFile
        $script:UpdSkip = @($sp.Skip | Where-Object { $ign -notcontains [string]$_.Id })
        $script:UpdHidden += @($sp.Skip).Count - $script:UpdSkip.Count
        foreach ($w in @($sp.Todo)) {
            if ($w.Id -and $ign -contains [string]$w.Id) { $script:UpdHidden++; continue }
            $lv = Get-WingetLevel $w; $n++
            [void]$list.Add([pscustomobject]@{ Key = "w$n"; Source = 'winget'; Nom = $w.Nom; Id = $w.Id; Version = $w.Version; Nouvelle = $w.Nouvelle; Niveau = $lv[0]; Raison = $lv[1]; Taille = 0; Kb = ''; Etat = ''; Msg = ''; Url = ''; Check = $null })
        }
        foreach ($w in @($res.Wu)) {
            $lv = Get-WuLevel $w; $n++
            [void]$list.Add([pscustomobject]@{ Key = "u$n"; Source = 'Windows'; Nom = $w.Titre; Id = $w.Id; Version = ''; Nouvelle = ''; Niveau = $lv[0]; Raison = $lv[1]; Taille = $w.Taille; Kb = $w.Kb; Etat = ''; Msg = ''; Url = ''; Check = $null })
        }
        $script:UpdItems = @($list)
        $script:UpdWuHist = @($res.WuHist)
        $script:UpdDevices = @($res.Devices); $script:UpdDevCount = [int]$res.DevCount; $script:UpdDevErr = [string]$res.DevErr
        $script:UpdErrors = @()
        if ($res.WingetErr) { $script:UpdErrors += 'Logiciels : ' + $res.WingetErr }
        if ($res.WuErr) { $script:UpdErrors += 'Windows Update : ' + $res.WuErr }
        Render-Updates
    }
}
$U.BtnUpdScan.Add_Click({ Start-UpdScan })

function New-UpdBadge([string]$t, [string]$fg, [string]$bg) {
    $b = New-Object System.Windows.Controls.Border
    $b.CornerRadius = 8; $b.Background = (Fill $bg); $b.BorderBrush = (Brush ($fg -replace '#', '#80')); $b.BorderThickness = 1; $b.Padding = '7,1'; $b.Margin = '0,0,8,0'; $b.VerticalAlignment = 'Center'
    $b.Child = (Text $t 11 $fg 'SemiBold')
    return $b
}
function New-UpdSmallButton([string]$t, $tag, [scriptblock]$click) {
    $bt = New-Object System.Windows.Controls.Button
    $bt.Style = $Win.FindResource('Ghost'); $bt.Content = $t; $bt.MinHeight = 32; $bt.FontSize = 13; $bt.Padding = '12,0'
    $bt.Tag = $tag; $bt.VerticalAlignment = 'Center'; $bt.Margin = '10,0,0,0'
    $bt.Add_Click($click)
    [void]$script:UpdRowButtons.Add($bt)
    return $bt
}
function Update-UpdSelection {
    $sel = @($script:UpdItems | Where-Object { $_.Check -and $_.Check.IsChecked -and $_.Etat -ne 'ok' })
    $U.BtnUpdInstall.Content = $(if ($sel.Count) { "Installer la sélection ($($sel.Count))" } else { 'Installer la sélection' })
    $U.BtnUpdInstall.IsEnabled = ($sel.Count -gt 0 -and -not $script:UpdTask)
}
function Render-Updates {
    $P = $U.UpdPanel; $P.Children.Clear(); $script:UpdRowButtons.Clear()
    $items = @($script:UpdItems)
    $todo = @($items | Where-Object { $_.Etat -ne 'ok' })
    $sub = $(if ($todo.Count) { "$($todo.Count) mise(s) à jour disponible(s)" } elseif (@($script:UpdErrors).Count) { 'Recherche incomplète' } else { 'Tout est à jour' })
    $sub += '  ·  vérifié le ' + $script:UpdScanned.ToString('dd/MM/yyyy à HH:mm')
    if ($script:UpdHidden) { $sub += "  ·  $($script:UpdHidden) ignorée(s), voir Paramètres" }
    $U.UpdSub.Text = (Format-Plural $sub) + '. Cochez ce que vous voulez installer : rien ne s''installe sans votre accord.'
    foreach ($e in @($script:UpdErrors)) { $w = Text ('⚠  ' + $e) 13 '#FBBF24'; $w.Margin = '0,0,0,8'; [void]$P.Children.Add($w) }
    if (-not $items.Count -and -not @($script:UpdErrors).Count) {
        $ok = New-Card '#21312B' '#2E8F72'
        $ok.Child = (Text '✓  Tous vos logiciels et Windows sont à jour.' 15 '#CDEFE2' 'SemiBold')
        [void]$P.Children.Add($ok)
    }
    foreach ($lvName in $UpdLvl.Keys) {
        $grp = @($items | Where-Object { $_.Niveau -eq $lvName } | Sort-Object Source, Nom)
        if (-not $grp.Count) { continue }
        $lv = $UpdLvl[$lvName]
        $h = Text "$($lv.Titre)  ($($grp.Count))" 15 $lv.Fg 'SemiBold'; $h.Margin = '0,6,0,8'
        [void]$P.Children.Add($h)
        foreach ($it in $grp) {
            $b = New-Object System.Windows.Controls.Border
            $b.CornerRadius = 14; $b.Background = (Fill $lv.Bg); $b.BorderBrush = (SideEdge $lv.Bar); $b.BorderThickness = '3,1,1,1'
            $b.Padding = '12,9'; $b.Margin = '0,0,0,8'
            $g = New-Object System.Windows.Controls.Grid
            foreach ($w in 'Auto', '*', 'Auto') { $cd = New-Object System.Windows.Controls.ColumnDefinition; $cd.Width = $w; [void]$g.ColumnDefinitions.Add($cd) }
            $cb = New-Object System.Windows.Controls.CheckBox
            $cb.VerticalAlignment = 'Center'; $cb.Margin = '0,0,12,0'
            if ($null -eq $it.Check) { $cb.IsChecked = ($lvName -ne 'Facultative') } else { $cb.IsChecked = $it.Check.IsChecked }
            if ($it.Etat -eq 'ok') { $cb.IsChecked = $false; $cb.IsEnabled = $false }
            $cb.Add_Click({ Update-UpdSelection })
            $it.Check = $cb
            $sp = New-Object System.Windows.Controls.StackPanel
            $hd = New-Object System.Windows.Controls.WrapPanel
            [void]$hd.Children.Add((New-UpdBadge $(if ($it.Source -eq 'winget') { 'LOGICIEL' } else { 'WINDOWS' }) '#CBCBD0' '#29292C'))
            $tt = Text $it.Nom 14 '#EBEBEC' 'SemiBold'; $tt.MaxWidth = 560
            [void]$hd.Children.Add($tt)
            [void]$sp.Children.Add($hd)
            $info = @()
            if ($it.Version -or $it.Nouvelle) { $vv = $(if ([string]$it.Version -match '(?i)^unknown$') { 'inconnue' } else { $it.Version }); $info += "Version $vv  →  $($it.Nouvelle)" }
            if ($it.Kb) { $info += "KB$($it.Kb)" }
            if ($it.Taille -gt 0) { $info += ('{0:N0} Mo' -f ($it.Taille / 1MB)) }
            if ($info.Count) { $v = Text ($info -join '   ·   ') 12.5 '#B2B2B7'; $v.Margin = '0,3,0,0'; [void]$sp.Children.Add($v) }
            $r = Text $it.Raison 12.5 '#CBCBD0'; $r.Margin = '0,3,0,0'; [void]$sp.Children.Add($r)
            if ($it.Msg) { $m = Text $it.Msg 12.5 $(if ($it.Etat -eq 'ok') { '#CDEFE2' } else { '#F87171' }) 'SemiBold'; $m.Margin = '0,4,0,0'; [void]$sp.Children.Add($m) }
            $right = New-Object System.Windows.Controls.StackPanel; $right.Orientation = 'Horizontal'; $right.VerticalAlignment = 'Center'
            if ($it.Etat -eq 'ok') { [void]$right.Children.Add((New-UpdBadge '✓ INSTALLÉE' '#CDEFE2' '#273C35')) }
            else {
                if ($it.Etat -eq 'fail' -and $it.Url) {
                    $ws = New-UpdSmallButton $(if ($it.Source -eq 'Windows') { 'Télécharger (Microsoft)' } else { 'Télécharger sur le site' }) ([string]$it.Url) { param($s, $e) try { Start-Process ([string]$s.Tag) } catch {} }
                    $ws.Margin = '0,0,8,0'; $ws.ToolTip = 'Pour l''installer manuellement : ' + [string]$it.Url; [void]$right.Children.Add($ws)
                }
                [void]$right.Children.Add((New-UpdSmallButton $(if ($it.Etat -eq 'fail') { 'Réessayer' } else { 'Installer' }) $it { param($s, $e) Install-UpdItems @($s.Tag) }))
                if ($it.Source -eq 'winget' -and $it.Id) {
                    $ig = New-UpdSmallButton 'Ignorer' $it { param($s, $e) Add-UpdIgnore $s.Tag }
                    $ig.Margin = '8,0,0,0'; $ig.ToolTip = 'Ne plus proposer ce logiciel (annulable dans Paramètres)'; [void]$right.Children.Add($ig)
                }
            }
            [System.Windows.Controls.Grid]::SetColumn($sp, 1); [System.Windows.Controls.Grid]::SetColumn($right, 2)
            [void]$g.Children.Add($cb); [void]$g.Children.Add($sp); [void]$g.Children.Add($right)
            $b.Child = $g
            [void]$P.Children.Add($b)
        }
    }
    Render-UpdDevices
    Render-UpdSkip
    Render-UpdHistory
    Update-UpdSelection
    if ($script:UpdTask) { foreach ($bt in @($script:UpdRowButtons)) { $bt.IsEnabled = $false } }
}
# Versions annoncées par winget mais qu'il ne peut pas installer : montrées à part, jamais comptées comme à faire
function Render-UpdSkip {
    $l = @($script:UpdSkip | Where-Object { $_ }); if (-not $l.Count) { return }
    $P = $U.UpdPanel
    $h = Text "Aucune action nécessaire  ($($l.Count))" 15 '#B2B2B7' 'SemiBold'; $h.Margin = '0,14,0,8'; [void]$P.Children.Add($h)
    foreach ($k in ($l | Sort-Object Nom)) {
        $b = New-Card; $b.Padding = '14,9'; $b.Margin = '0,0,0,6'
        $g = New-Object System.Windows.Controls.Grid
        foreach ($w in '*', 'Auto') { $cd = New-Object System.Windows.Controls.ColumnDefinition; $cd.Width = $w; [void]$g.ColumnDefinitions.Add($cd) }
        $sp = New-Object System.Windows.Controls.StackPanel
        [void]$sp.Children.Add((Text $k.Nom 13.5 '#EBEBEC' 'SemiBold'))
        $v = Text $(if ($k.Version) { "Installé : $($k.Version)   ·   annoncé : $($k.Nouvelle)" } else { 'Version installée inconnue' }) 12.5 '#B2B2B7'; $v.Margin = '0,3,0,0'; [void]$sp.Children.Add($v)
        $m = Text $k.Msg 12.5 '#CBCBD0'; $m.Margin = '0,2,0,0'; [void]$sp.Children.Add($m); [void]$g.Children.Add($sp)
        if ($k.Url) {
            $bt = New-UpdSmallButton 'Ouvrir le site' ([string]$k.Url) { param($s, $e) try { Start-Process ([string]$s.Tag) } catch {} }
            $bt.ToolTip = [string]$k.Url; [System.Windows.Controls.Grid]::SetColumn($bt, 1); [void]$g.Children.Add($bt)
        }
        $b.Child = $g; [void]$P.Children.Add($b)
    }
}
# Pilotes que Windows Update ne propose pas : appareil en panne, carte graphique, pilote ancien, avec le lien pour les trouver
function Render-UpdDevices {
    $P = $U.UpdPanel
    $h = Text 'BIOS et pilotes des périphériques' 15 '#F0F4F2' 'SemiBold'; $h.Margin = '0,18,0,4'; [void]$P.Children.Add($h)
    $devs = @($script:UpdDevices | Where-Object { $_ })
    $t = "$($script:UpdDevCount) périphériques vérifiés. Les pilotes que Windows Update propose sont dans la liste au-dessus et s'installent ici. Pour le reste, chaque bouton ouvre la page officielle : comparez la version du site avec la vôtre, puis téléchargez-la là-bas."
    if ($script:UpdDevErr) { $t = 'Les périphériques n''ont pas pu être lus : ' + $script:UpdDevErr }
    $n = Text $t 12.5 '#A3A3A8'; $n.Margin = '0,0,0,10'; [void]$P.Children.Add($n)
    if (-not $script:UpdDevErr -and -not @($devs | Where-Object { $_.Kind -eq 'bad' }).Count) { $ok = Text '✓  Tous les périphériques ont un pilote qui fonctionne.' 13.5 '#CDEFE2' 'SemiBold'; $ok.Margin = '0,0,0,10'; [void]$P.Children.Add($ok) }
    $order = @{ bad = 0; bios = 1; board = 2; gpu = 3; old = 4; gear = 5 }
    foreach ($d in ($devs | Sort-Object @{ e = { $order[$_.Kind] } }, Nom)) {
        $b = New-Card; $b.Padding = '14,9'; $b.Margin = '0,0,0,6'
        $g = New-Object System.Windows.Controls.Grid
        foreach ($w in '*', 'Auto') { $cd = New-Object System.Windows.Controls.ColumnDefinition; $cd.Width = $w; [void]$g.ColumnDefinitions.Add($cd) }
        $sp = New-Object System.Windows.Controls.StackPanel
        $hd = New-Object System.Windows.Controls.WrapPanel
        $bd = $(switch ($d.Kind) { 'bad' { New-UpdBadge 'PROBLÈME' '#F87171' '#33232A' } 'gpu' { New-UpdBadge 'CARTE GRAPHIQUE' '#CFE3DB' '#28282C' } 'bios' { New-UpdBadge 'BIOS' '#CFE3DB' '#28282C' } 'board' { New-UpdBadge 'CARTE MÈRE' '#CFE3DB' '#28282C' } 'gear' { New-UpdBadge 'PÉRIPHÉRIQUE' '#CFE3DB' '#28282C' } default { New-UpdBadge 'PILOTE ANCIEN' '#FBBF24' '#2F2A1E' } })
        [void]$hd.Children.Add($bd)
        $nm = Text $d.Nom 13.5 '#EBEBEC' 'SemiBold'; $nm.MaxWidth = 520; [void]$hd.Children.Add($nm)
        [void]$sp.Children.Add($hd)
        $dt = Text $d.Detail 12.5 '#B2B2B7'; $dt.Margin = '0,3,0,0'; [void]$sp.Children.Add($dt)
        $why = $(switch ($d.Kind) {
            'bad' { 'Sans le bon pilote, cet appareil ne fonctionne pas, ou mal.' }
            'gpu' { 'Le site du fabricant a souvent un pilote plus récent que Windows Update (meilleures performances en jeu).' }
            'bios' { 'Suivez la notice du fabricant et ne coupez pas le courant pendant la mise à jour. Si tout fonctionne bien, rien ne presse.' }
            'board' { 'Le fabricant de la carte mère a les pilotes prévus pour votre modèle exact.' }
            'gear' { 'Ces appareils se mettent à jour avec le logiciel de leur fabricant.' }
            default { 'Pilote de plus de 3 ans : le fabricant en a peut-être un plus récent.' } })
        $wy = Text $why 12.5 '#CBCBD0'; $wy.Margin = '0,2,0,0'; [void]$sp.Children.Add($wy)
        $right = New-Object System.Windows.Controls.StackPanel; $right.Orientation = 'Horizontal'; $right.VerticalAlignment = 'Center'
        if ($d.Site) { $sb = New-UpdSmallButton "Site $($d.Vendor)" ([string]$d.Site) { param($s, $e) try { Start-Process ([string]$s.Tag) } catch {} }; $sb.Margin = '0,0,8,0'; $sb.ToolTip = [string]$d.Site; [void]$right.Children.Add($sb) }
        foreach ($k in @($d.Links | Where-Object { $_ })) { $lb = New-UpdSmallButton ([string]$k.Text) ([string]$k.Url) { param($s, $e) try { Start-Process ([string]$s.Tag) } catch {} }; $lb.Margin = '8,0,0,0'; $lb.ToolTip = [string]$k.Url; [void]$right.Children.Add($lb) }
        if ($d.Cat) {
            $cb = New-UpdSmallButton 'Chercher le pilote' ([string]$d.Cat) { param($s, $e) try { Start-Process ([string]$s.Tag) } catch {} }
            $cb.Margin = '0'; $cb.ToolTip = 'Catalogue officiel de Microsoft, recherche par identifiant de l''appareil'; [void]$right.Children.Add($cb)
        }
        [System.Windows.Controls.Grid]::SetColumn($sp, 0); [System.Windows.Controls.Grid]::SetColumn($right, 1)
        [void]$g.Children.Add($sp); [void]$g.Children.Add($right)
        $b.Child = $g
        [void]$P.Children.Add($b)
    }
}
# Historique : ce que Diagnostic PC a mis à jour + les mises à jour Windows récentes, chacune avec son retour arrière
function Render-UpdHistory {
    $P = $U.UpdPanel
    $hist = @(Read-UpdHistory | Where-Object { -not $_.Annule } | Sort-Object Date -Descending)
    $mineKb = @($hist | Where-Object Kb | ForEach-Object { [string]$_.Kb })
    $wuh = @($script:UpdWuHist | Where-Object { $mineKb -notcontains [string]$_.Kb })
    $h = Text 'Revenir en arrière' 15 '#F0F4F2' 'SemiBold'; $h.Margin = '0,18,0,4'
    [void]$P.Children.Add($h)
    $n = Text 'Si une mise à jour pose problème, vous pouvez revenir à la version d''avant. Pour un logiciel, il faut que winget propose encore l''ancienne version ; pour un pilote, utilisez « Restaurer le pilote » dans le Gestionnaire de périphériques.' 12.5 '#A3A3A8'
    $n.Margin = '0,0,0,10'; [void]$P.Children.Add($n)
    if (-not $hist.Count -and -not $wuh.Count) { [void]$P.Children.Add((Text 'Rien pour l''instant : les mises à jour que vous installerez ici apparaîtront dans cette liste.' 13 '#A3A3A8')); return }
    $rows = @()
    foreach ($e in $hist) { $rows += [pscustomobject]@{ Entry = $e; Titre = $e.Nom; Detail = $(if ($e.Source -eq 'winget') { "$($e.Ancienne) → $($e.Nouvelle)" } else { "KB$($e.Kb)" }); Date = [datetime]$e.Date; Par = 'par Diagnostic PC' } }
    foreach ($w in $wuh) { $rows += [pscustomobject]@{ Entry = [pscustomobject]@{ Source = 'Windows'; Nom = $w.Titre; Kb = $w.Kb; Pilote = $false }; Titre = $w.Titre; Detail = "KB$($w.Kb)"; Date = [datetime]$w.Date; Par = 'par Windows Update' } }
    foreach ($r in $rows) {
        $b = New-Card; $b.Padding = '14,9'; $b.Margin = '0,0,0,6'
        $g = New-Object System.Windows.Controls.Grid
        foreach ($w in '*', 'Auto') { $cd = New-Object System.Windows.Controls.ColumnDefinition; $cd.Width = $w; [void]$g.ColumnDefinitions.Add($cd) }
        $sp = New-Object System.Windows.Controls.StackPanel
        $t = Text $r.Titre 13.5 '#EBEBEC' 'SemiBold'; [void]$sp.Children.Add($t)
        [void]$sp.Children.Add((Text ("$($r.Detail)   ·   installée le $($r.Date.ToString('dd/MM/yyyy')) $($r.Par)") 12.5 '#A3A3A8'))
        $e = $r.Entry
        $right = $null
        if ($e.Source -eq 'winget') { $right = New-UpdSmallButton "Revenir à $($e.Ancienne)" $e { param($s, $ev) Start-UpdRollback $s.Tag } }
        elseif ($e.Pilote) { $right = Text 'Pilote : Gestionnaire de périphériques' 12 '#A3A3A8' }
        elseif ($e.Kb) { $right = New-UpdSmallButton 'Désinstaller' $e { param($s, $ev) Start-UpdRollback $s.Tag } }
        [System.Windows.Controls.Grid]::SetColumn($sp, 0); [void]$g.Children.Add($sp)
        if ($right) { $right.VerticalAlignment = 'Center'; [System.Windows.Controls.Grid]::SetColumn($right, 1); [void]$g.Children.Add($right) }
        $b.Child = $g
        [void]$P.Children.Add($b)
    }
}

# « Ignorer » : le logiciel n'est plus proposé, ni ici ni pendant le diagnostic (annulable dans Paramètres)
function Add-UpdIgnore($it) {
    if ((Show-Message "Ne plus proposer de mise à jour pour « $($it.Nom) » ?`n`nVous pourrez changer d'avis dans l'onglet Paramètres." 'Question' 'YesNo' 'Ne plus proposer' 'Annuler') -ne 'Yes') { return }
    $Cfg.UpdIgnore = @($Cfg.UpdIgnore) + [pscustomobject]@{ Id = [string]$it.Id; Nom = [string]$it.Nom }
    Save-Cfg
    $script:UpdItems = @($script:UpdItems | Where-Object { $_.Key -ne $it.Key }); $script:UpdHidden++
    Render-Updates
}
$U.UpdRestore.IsChecked = $Cfg.UpdRestore
function Install-UpdItems($sel) {
    $sel = @($sel | Where-Object { $_.Etat -ne 'ok' })
    if (-not $sel.Count) { return }
    $names = @($sel | Select-Object -First 8 | ForEach-Object { '•  ' + $_.Nom })
    if ($sel.Count -gt 8) { $names += "… et $($sel.Count - 8) autre(s)" }
    $q = "Installer $($sel.Count) mise(s) à jour ?`n`n" + ($names -join "`n") + "`n`nLes logiciels concernés seront fermés le temps de leur mise à jour. Pensez à enregistrer votre travail."
    if ((Show-Message $q 'Question' 'YesNo' 'Installer' 'Annuler') -ne 'Yes') { return }
    $plain = @($sel | ForEach-Object { [pscustomobject]@{ Key = $_.Key; Source = $_.Source; Id = $_.Id; Nom = $_.Nom; Kb = $_.Kb; Nouvelle = $_.Nouvelle } })
    $U.BtnUpdCancel.Visibility = 'Visible'
    $U.BtnUpdCancel.Content = 'Arrêter après celle en cours'; $U.BtnUpdCancel.IsEnabled = $true
    Start-UpdTask $UpdInstallScript @($plain, [bool]$U.UpdRestore.IsChecked) -Changes {
        param($res, $err)
        if (-not $res) { [void](Show-Message ("L'installation n'a pas pu se faire :`n`n" + $err) 'Error'); return }
        $hist = [System.Collections.ArrayList]@(Read-UpdHistory)
        $okN = 0; $koN = 0; $reboot = $false
        foreach ($r in @($res.Results)) {
            $it = $script:UpdItems | Where-Object { $_.Key -eq $r.Key } | Select-Object -First 1
            if (-not $it) { continue }
            # winget ne pourra pas faire mieux : retenu, pour ne plus le reproposer à chaque recherche
            if ($r.PSObject.Properties['NotApplicable'] -and $r.NotApplicable) { Add-WingetSkip $UpdSkipFile $it.Id $it.Nom $it.Nouvelle ([string]$r.Msg) ([string]$r.Url) }
            if ($r.Ok) {
                if ($r.PSObject.Properties['Partial'] -and $r.Partial) { $okN++; $it.Etat = 'fail'; $it.Url = [string]$r.Url; $it.Msg = [string]$r.Msg; continue }
                $okN++; $it.Etat = 'ok'; $it.Url = ''; $it.Msg = $(if ($r.Msg) { [string]$r.Msg } elseif ($r.Reboot) { 'Installée : redémarrez le PC pour terminer.' } else { 'Installée.' })
                if ($r.Reboot) { $reboot = $true }
                [void]$hist.Add([pscustomobject]@{ Date = (Get-Date).ToString('s'); Source = $it.Source; Id = $(if ($it.Source -eq 'winget') { $it.Id } else { '' }); Nom = $it.Nom; Ancienne = $it.Version; Nouvelle = $it.Nouvelle; Kb = $(if ($it.Kb) { ($it.Kb -split ',')[0] } else { '' }); Pilote = ($it.Raison -like 'Pilote*'); Annule = $false })
            } else {
                $koN++; $it.Etat = 'fail'; $it.Msg = 'Pas installée : ' + $r.Msg
                $it.Url = $(if ($r.PSObject.Properties['Url'] -and $r.Url) { [string]$r.Url } elseif ($it.Source -eq 'Windows') { 'https://www.catalog.update.microsoft.com/Search.aspx?q=' + [uri]::EscapeDataString($(if ($it.Kb) { 'KB' + ([string]$it.Kb -split ',')[0] } else { [string]$it.Nom })) } else { '' })
            }
        }
        try { Save-UpdHistory $hist } catch {}
        Render-Updates
        $m = "$okN mise(s) à jour installée(s)."
        if ($koN) { $m += "`n$koN n'ont pas pu être installées : la raison est affichée sous chacune, avec un bouton vers le site pour l'installer manuellement." }
        if ($res.Restore -and $res.Restore -ne 'ok') { $m += "`n`nLe point de restauration n'a pas été créé (Windows n'en accepte qu'un par 24 h, ou la restauration système est désactivée)." }
        elseif ($res.Restore -eq 'ok') { $m += "`n`nUn point de restauration a été créé avant l'installation." }
        if ($reboot) { $m += "`n`nRedémarrez le PC pour terminer l'installation." }
        [void](Show-Message $m $(if ($koN) { 'Warning' } else { 'Information' }))
    }
    $U.BtnUpdCancel.Visibility = 'Visible'
}
$U.BtnUpdInstall.Add_Click({ Install-UpdItems @($script:UpdItems | Where-Object { $_.Check -and $_.Check.IsChecked }) })
$U.BtnUpdCancel.Add_Click({ $UpdSync.Cancel = $true; $U.BtnUpdCancel.IsEnabled = $false; $U.BtnUpdCancel.Content = 'Arrêt après celle en cours…' })

function Start-UpdRollback($entry) {
    if ($entry.Source -eq 'winget') { $q = "Remettre « $($entry.Nom) » en version $($entry.Ancienne) ?`n`nLe logiciel sera fermé pendant l'opération. winget vous reproposera ensuite la nouvelle version : il suffira de ne pas la cocher." }
    else { $q = "Désinstaller la mise à jour KB$($entry.Kb) ?`n`n$($entry.Nom)`n`nN'enlevez une mise à jour de sécurité que si elle cause un vrai problème : Windows la reproposera plus tard." }
    if ((Show-Message $q 'Warning' 'YesNo' $(if ($entry.Source -eq 'winget') { 'Revenir en arrière' } else { 'Désinstaller' }) 'Annuler') -ne 'Yes') { return }
    $plain = [pscustomobject]@{ Source = $entry.Source; Id = $entry.Id; Nom = $entry.Nom; Ancienne = $entry.Ancienne; Kb = $entry.Kb }
    $script:UpdRollEntry = $entry
    Start-UpdTask $UpdRollbackScript @(, $plain) -Changes {
        param($res, $err)
        if (-not $res) { [void](Show-Message ("Le retour arrière n'a pas pu se faire :`n`n" + $err) 'Error'); return }
        $e = $script:UpdRollEntry
        if ($res.Ok) {
            $hist = @(Read-UpdHistory)
            foreach ($h in $hist) { if ($h.Nom -eq $e.Nom -and [string]$h.Date -eq [string]$e.Date) { $h.Annule = $true } }
            if ($e.Source -ne 'winget') { $script:UpdWuHist = @($script:UpdWuHist | Where-Object { [string]$_.Kb -ne [string]$e.Kb }) }
            try { Save-UpdHistory $hist } catch {}
            $m = $(if ($e.Source -eq 'winget') { "« $($e.Nom) » est revenu en version $($e.Ancienne)." } else { "La mise à jour KB$($e.Kb) a été désinstallée." })
            if ($res.Msg) { $m += "`n`n" + $res.Msg }
            [void](Show-Message $m 'Information')
            if ($script:UpdScanned) { Render-Updates }
        } else { [void](Show-Message $res.Msg 'Warning') }
    }
}

# =====================================================================
#  Comptes utilisateurs (équivalent de « net user »)
# =====================================================================
$script:PwdUser = $null
function Format-Date($d) { if ($d) { return ([datetime]$d).ToString('dd/MM/yyyy à HH:mm') } else { return 'jamais' } }
function Build-Users {
    $U.UsersPanel.Children.Clear()
    $me = [Environment]::UserName
    $admins = @()
    try { $admins = @(Get-LocalGroupMember -SID 'S-1-5-32-544' -ErrorAction Stop | ForEach-Object { ($_.Name -split '\\')[-1] }) } catch {
        # Un compte supprimé resté dans le groupe fait échouer la commande de Windows : lecture par une autre voie
        try { $gn = (Get-LocalGroup -SID 'S-1-5-32-544' -ErrorAction Stop).Name; $admins = @(([ADSI]"WinNT://$env:COMPUTERNAME/$gn,group").psbase.Invoke('Members') | ForEach-Object { [string]$_.GetType().InvokeMember('Name', 'GetProperty', $null, $_, $null) }) } catch {}
    }
    $users = @(Get-LocalUser -ErrorAction SilentlyContinue)
    # Comptes réels d'abord, comptes système de Windows ensuite
    $sys = { param($acc) $rid = [int](($acc.SID.Value -split '-')[-1]); ($rid -eq 503 -or $rid -eq 504 -or $acc.Name -eq 'WsiAccount') }
    foreach ($acc in ($users | Sort-Object { [int](& $sys $_) }, { -[int]$_.Enabled }, Name)) {
        $isSys = & $sys $acc
        $isMs  = ([string]$acc.PrincipalSource -eq 'MicrosoftAccount')
        $isMe  = ($acc.Name -eq $me)
        $isAdm = ($admins -contains $acc.Name)
        $card = New-Card '#29292C' '#545458'
        if ($isSys) { $card.Opacity = 0.75 }
        $g = New-Object System.Windows.Controls.Grid
        $g.ColumnDefinitions.Add((New-Object System.Windows.Controls.ColumnDefinition))
        $cA = New-Object System.Windows.Controls.ColumnDefinition; $cA.Width = 'Auto'; $g.ColumnDefinitions.Add($cA)
        $info = New-Object System.Windows.Controls.StackPanel
        # Nom + badges
        $hd = New-Object System.Windows.Controls.WrapPanel
        $nm = Text $acc.Name 16 '#EBEBEC' 'SemiBold'; $nm.Margin = '0,0,10,0'
        [void]$hd.Children.Add($nm)
        $tags = @()
        if ($isMe)  { $tags += , @('VOTRE SESSION', '#F0F4F2', '#26302D') }
        if ($isAdm) { $tags += , @('ADMINISTRATEUR', '#CFE3DB', '#27312E') } else { $tags += , @('STANDARD', '#B2B2B7', '#323235') }
        if ($isMs)  { $tags += , @('COMPTE MICROSOFT', '#C4B5FD', '#2D2640') } else { $tags += , @('COMPTE LOCAL', '#B2B2B7', '#323235') }
        if ($acc.Enabled) { $tags += , @('ACTIVÉ', '#CDEFE2', '#273C35') } else { $tags += , @('DÉSACTIVÉ', '#F87171', '#3A2327') }
        if ($isSys) { $tags += , @('COMPTE SYSTÈME DE WINDOWS', '#A3A3A8', '#323235') }
        foreach ($t in $tags) {
            $b = New-Object System.Windows.Controls.Border
            $b.CornerRadius = 8; $b.Background = (Fill $t[2]); $b.BorderBrush = (Brush ($t[1] -replace '#', '#80')); $b.BorderThickness = 1; $b.Padding = '8,1'; $b.Margin = '0,2,6,2'; $b.VerticalAlignment = 'Center'
            $b.Child = (Text $t[0] 10.5 $t[1] 'SemiBold')
            [void]$hd.Children.Add($b)
        }
        [void]$info.Children.Add($hd)
        # Détails (comme « net user <nom> »)
        $lines = @()
        if ($acc.FullName)    { $lines += 'Nom complet : ' + $acc.FullName }
        if ($acc.Description) { $lines += 'Description : ' + $acc.Description }
        if ($acc.LastLogon) { $lines += 'Dernière connexion : ' + (Format-Date $acc.LastLogon) } elseif ($isMs) { $lines += 'Dernière connexion : non enregistrée par Windows (compte Microsoft)' } else { $lines += 'Dernière connexion : jamais' }
        $lines += 'Mot de passe changé le : ' + (Format-Date $acc.PasswordLastSet)
        $pw = @()
        if ($acc.PasswordRequired) { $pw += 'obligatoire' } else { $pw += 'pas obligatoire' }
        if ($acc.PasswordExpires) { $pw += 'expire le ' + (Format-Date $acc.PasswordExpires) } else { $pw += 'n''expire jamais' }
        $lines += 'Mot de passe : ' + ($pw -join ', ')
        $d = Text ($lines -join "`n") 13 '#B2B2B7'; $d.Margin = '0,6,0,0'
        [void]$info.Children.Add($d)
        if ($isMs) {
            $m = Text 'Compte Microsoft : son mot de passe se change sur le site de Microsoft, pas sur le PC.' 12.5 '#C4B5FD'; $m.Margin = '0,6,0,0'
            [void]$info.Children.Add($m)
        }
        [void]$g.Children.Add($info)
        # Boutons
        if (-not $isSys) {
            $bp = New-Object System.Windows.Controls.StackPanel
            $bp.VerticalAlignment = 'Center'; $bp.Margin = '16,0,0,0'
            [System.Windows.Controls.Grid]::SetColumn($bp, 1)
            $b1 = New-Object System.Windows.Controls.Button
            $b1.Style = $Win.FindResource('Ghost'); $b1.Tag = $acc; $b1.MinWidth = 210
            if ($isMs) {
                $b1.Content = 'Changer sur le site Microsoft'
                $b1.Add_Click({ try { Start-Process 'https://account.live.com/password/change' } catch {} })
            } else {
                $b1.Content = 'Nouveau mot de passe…'
                $b1.Add_Click({ param($s, $e) Show-PwdDialog $s.Tag })
            }
            [void]$bp.Children.Add($b1)
            if (-not $isMe) {
                $b2 = New-Object System.Windows.Controls.Button
                $b2.Style = $Win.FindResource('Ghost'); $b2.Tag = $acc; $b2.Margin = '0,8,0,0'; $b2.MinWidth = 210
                if ($acc.Enabled) { $b2.Content = 'Désactiver le compte' } else { $b2.Content = 'Activer le compte' }
                $b2.Add_Click({ param($s, $e) Switch-UserState $s.Tag })
                [void]$bp.Children.Add($b2)
            }
            [void]$g.Children.Add($bp)
        }
        $card.Child = $g
        [void]$U.UsersPanel.Children.Add($card)
    }
}
function Switch-UserState($acc) {
    if ($acc.Enabled) {
        $q = "Désactiver le compte « $($acc.Name) » ?`n`nPlus personne ne pourra ouvrir de session avec ce compte. Ses fichiers sont conservés, et vous pourrez le réactiver ici."
        if ((Show-Message $q 'Question' 'YesNo') -ne 'Yes') { return }
        try { Disable-LocalUser -SID $acc.SID -ErrorAction Stop } catch { [void](Show-Message ('Impossible de désactiver le compte : ' + $_.Exception.Message) 'Error'); return }
    } else {
        $q = "Activer le compte « $($acc.Name) » ?`n`nOn pourra ouvrir une session avec ce compte."
        if ($acc.Name -eq 'Administrateur' -or $acc.SID.Value -match '-500$') { $q += "`n`nAttention : le compte Administrateur intégré a tous les droits sans aucune confirmation. Donnez-lui un mot de passe solide, et désactivez-le dès que vous n'en avez plus besoin." }
        if ($acc.SID.Value -match '-501$') { $q += "`n`nAttention : le compte Invité n'a pas de mot de passe, n'importe qui pourrait l'utiliser." }
        if ((Show-Message $q 'Question' 'YesNo') -ne 'Yes') { return }
        try { Enable-LocalUser -SID $acc.SID -ErrorAction Stop } catch { [void](Show-Message ('Impossible d''activer le compte : ' + $_.Exception.Message) 'Error'); return }
    }
    Build-Users
}
function Show-PwdDialog($acc) {
    $script:PwdUser = $acc
    $U.PwdTitle.Text = "Nouveau mot de passe pour « $($acc.Name) »"
    $w = 'Le compte devra utiliser ce nouveau mot de passe dès sa prochaine connexion.'
    if ($acc.Name -ne [Environment]::UserName) {
        $w += ' Pour un autre compte que le vôtre, changer le mot de passe de force lui fait perdre ses mots de passe enregistrés par Windows et ses fichiers chiffrés (EFS).'
    }
    $U.PwdWarn.Text = $w
    $U.Pwd1.Clear(); $U.Pwd2.Clear(); $U.PwdErr.Text = ''
    $U.PwdOverlay.Visibility = 'Visible'
    [void]$U.Pwd1.Focus()
}
$U.BtnPwdCancel.Add_Click({ $U.Pwd1.Clear(); $U.Pwd2.Clear(); $U.PwdOverlay.Visibility = 'Collapsed' })
$U.BtnPwdOk.Add_Click({
    $p1 = $U.Pwd1.SecurePassword; $p2 = $U.Pwd2.SecurePassword
    if ($p1.Length -eq 0) { $U.PwdErr.Text = 'Tapez un mot de passe.'; return }
    # Comparaison des deux saisies sans les garder en clair plus que nécessaire
    $b1 = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($p1); $b2 = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($p2)
    try { $same = ([Runtime.InteropServices.Marshal]::PtrToStringBSTR($b1) -ceq [Runtime.InteropServices.Marshal]::PtrToStringBSTR($b2)) }
    finally { [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($b1); [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($b2) }
    if (-not $same) { $U.PwdErr.Text = 'Les deux mots de passe ne sont pas identiques.'; return }
    try {
        Set-LocalUser -SID $script:PwdUser.SID -Password $p1 -ErrorAction Stop
    } catch {
        $U.PwdErr.Text = 'Windows a refusé ce mot de passe : ' + $_.Exception.Message
        return
    }
    $U.Pwd1.Clear(); $U.Pwd2.Clear(); $U.PwdOverlay.Visibility = 'Collapsed'
    [void](Show-Message ("Le mot de passe de « $($script:PwdUser.Name) » a été changé.") 'Information')
    Build-Users
})
$U.BtnUsersRefresh.Add_Click({ Build-Users })
$U.BtnUsersBack.Add_Click({ $U.PwdOverlay.Visibility = 'Collapsed'; Show-Home })

# =====================================================================
#  Moteur d'analyse : lancement, suivi, arrêt
# =====================================================================
$script:Sync = $null; $script:PS = $null; $script:RS = $null; $script:Handle = $null
$script:Running = $false; $script:Stopping = $false; $script:GotReport = $false
$script:T0 = $null; $script:ActStart = $null; $script:ActLabel = ''

function Start-Engine {
    $script:Sync = [hashtable]::Synchronized(@{
        Queue = New-Object 'System.Collections.Concurrent.ConcurrentQueue[object]'
        PlanAnswer = $null; Guard = $null; MpScanning = $false
        Opt = @{
            StepVirus = $Cfg.StepVirus; StepSpeed = $Cfg.StepSpeed; StepUpd = $Cfg.StepUpd; StepDup = $Cfg.StepDup; StepWin = $Cfg.StepWin
            DupMin = $Cfg.DupMin; DupExcl = [string[]]@($Cfg.DupExcl); UpdIgnore = [string[]]@($Cfg.UpdIgnore | ForEach-Object { $_.Id })
        }
    })
    $iss = [Management.Automation.Runspaces.InitialSessionState]::CreateDefault()
    try { $iss.ExecutionPolicy = 'Bypass' } catch {}
    $script:RS = [runspacefactory]::CreateRunspace($iss)
    $script:RS.ApartmentState = 'STA'
    $script:RS.Open()
    $script:PS = [powershell]::Create()
    $script:PS.Runspace = $script:RS
    [void]$script:PS.AddCommand($Engine).AddParameter('Ui', $script:Sync)
    if ($UsbDrive) { [void]$script:PS.AddParameter('UsbDrive', $UsbDrive) }
    $script:T0 = Get-Date
    $script:Handle = $script:PS.BeginInvoke()
    $script:Running = $true; $script:Stopping = $false; $script:GotReport = $false
    $timer.Start()   # le suivi du moteur ne tourne que pendant un diagnostic
}
# Liste des programmes lancés par le diagnostic (enfants de cette fenêtre)
function Get-ChildPids {
    $all = @(Get-CimInstance Win32_Process -Property ProcessId, ParentProcessId, Name, CreationDate -ErrorAction SilentlyContinue)
    $out = New-Object System.Collections.ArrayList
    $q = New-Object System.Collections.Queue; $q.Enqueue([int]$PID)
    # Un numéro de programme peut resservir : un vrai enfant démarre après son parent, et après le début du diagnostic
    $born = @{}; foreach ($c in $all) { $born[[int]$c.ProcessId] = $c.CreationDate }
    if ($script:T0) { $born[[int]$PID] = $script:T0.AddSeconds(-2) }
    while ($q.Count) {
        $p = $q.Dequeue()
        foreach ($c in $all) {
            $id = [int]$c.ProcessId
            if ($c.ParentProcessId -eq $p -and $id -ne $PID -and -not $out.Contains($id)) {
                # La console de cette fenêtre elle-même n'est pas touchée
                if ($p -eq $PID -and $c.Name -eq 'conhost.exe') { continue }
                if ($born[$p] -and $c.CreationDate -and $c.CreationDate -lt $born[$p]) { continue }
                [void]$out.Add($id); $q.Enqueue($id)
            }
        }
    }
    return $out
}
# Arrête tout ce que le diagnostic a lancé (analyses, mises à jour, vérifications)
function Stop-Children {
    foreach ($p in @(Get-ChildPids)) { try { Stop-Process -Id $p -Force -ErrorAction SilentlyContinue } catch {} }
    if ($script:Sync.MpScanning) { try { & (Join-Path $env:ProgramFiles 'Windows Defender\MpCmdRun.exe') -Scan -Cancel | Out-Null } catch {} }
}
# Arrêt demandé : le moteur s'arrête à la prochaine étape et rend les résultats de ce qui a été fait
function Stop-Engine {
    if (-not $script:Running -or $script:Stopping) { return }
    $script:Stopping = $true; $script:StopAt = Get-Date
    $script:Sync.Cancel = $true
    $U.BtnStop.IsEnabled = $false; $U.BtnStop.Content = 'Arrêt en cours…'
    $U.StopInfo.Text = 'Fermeture des analyses en cours…'
    $script:ActLabel = 'Arrêt en cours : préparation des résultats de ce qui a été fait…'; $script:ActStart = Get-Date
    $U.ActText.Text = $script:ActLabel; $U.ActPanel.Visibility = 'Visible'
    if ($U.vPlan.Visibility -eq 'Visible' -or $U.vDetail.Visibility -eq 'Visible') { Show-View 'vRun' }
    Stop-Children
}
# Arrêt immédiat (fermeture de la fenêtre, ou moteur bloqué)
function Stop-EngineNow {
    try { $script:Sync.Cancel = $true } catch {}
    try { $script:PS.BeginStop($null, $null) | Out-Null } catch {}
    Stop-Children
    if ($script:Sync.Guard) { try { $script:Sync.Guard.Stop() } catch {} }
}
# Bouton « Arrêter » dans l'en-tête pendant tout le diagnostic ; les autres onglets sont verrouillés
function Set-StopButton([bool]$on) {
    if ($on) {
        $U.StopPanel.Visibility = 'Visible'; $U.HdrRight.Visibility = 'Collapsed'
        $U.BtnStop.IsEnabled = $true; $U.BtnStop.Content = '■   Arrêter le diagnostic'; $U.StopInfo.Text = ''
    } else { $U.StopPanel.Visibility = 'Collapsed'; $U.HdrRight.Visibility = 'Visible' }
    Set-TabsLocked $on
}
function Reset-RunView {
    $U.StepsPanel.Children.Clear(); $U.ResultsPanel.Children.Clear()
    $U.AlertBar.Visibility = 'Collapsed'; $U.ActPanel.Visibility = 'Collapsed'
    Set-Bar $U.TotalBar 0; $U.TotalPct.Text = '0 %'
    $U.PhaseTitle.Text = 'Préparation…'
    $script:LogLines.Clear(); $U.LogBox.Text = ''
    Set-Part 1
}

$U.BtnStart.Add_Click({
    $U.HomeMsg.Visibility = 'Collapsed'
    Reset-RunView
    Show-View 'vRun'
    try { Start-Engine; Set-StopButton $true } catch {
        [void](Show-Message ("Le diagnostic n'a pas pu démarrer :`n`n" + $_.Exception.Message) 'Error')
        Show-Home
    }
})
$U.BtnStop.Add_Click({
    $m = "Arrêter le diagnostic ?`n`nTout ce qu'il a lancé (analyses, mises à jour, vérifications) est arrêté aussi. Les résultats de ce qui a déjà été fait s'affichent ; le reste est marqué « annulé ».`nUne mise à jour Windows déjà en cours d'installation peut se terminer en arrière-plan."
    if ((Show-Message $m 'Warning' 'YesNo' 'Arrêter le diagnostic' 'Continuer' -Danger) -eq 'Yes') { Stop-Engine }
})
# =====================================================================
#  Doublons : fichiers inutilisés, restes de logiciels, doublons, logiciels qui font le même travail (tout le PC)
#  L'analyse ne modifie rien. Ce que tu choisis d'enlever part à la Corbeille, ou est supprimé pour de bon si tu le demandes ; les logiciels passent par leur désinstalleur.
# =====================================================================
$DupSync = [hashtable]::Synchronized(@{ Status = ''; Pct = 0; Cancel = $false })

# Analyse (runspace à part : la fenêtre reste fluide)
$DupScanScript = @'
param([string]$ToolRoot, [int]$MinMo = 1, [string[]]$Excl = @())
$ErrorActionPreference = 'SilentlyContinue'
$minLen = [long]$MinMo * 1MB
function St([string]$t, [double]$pct = -1) { $S.Status = $t; if ($pct -ge 0) { $S.Pct = $pct } }
$OIC = [StringComparison]::OrdinalIgnoreCase
$now = Get-Date
$out = [pscustomobject]@{ Unused = New-Object Collections.ArrayList; Left = New-Object Collections.ArrayList; Dups = New-Object Collections.ArrayList; Soft = New-Object Collections.ArrayList; Partial = $false; Files = 0; Dirs = 0; Usage = $false }

# --- Personne connectée au PC (même si l'outil a été lancé avec un autre compte administrateur)
$Prof = $env:USERPROFILE; $HK = 'HKCU:'
try {
    $mySes = (Get-Process -Id $PID).SessionId
    $ex = Get-CimInstance Win32_Process -Filter "Name='explorer.exe'" | Where-Object { $_.SessionId -eq $mySes } | Select-Object -First 1
    if ($ex) {
        $sid = [string](Invoke-CimMethod -InputObject $ex -MethodName GetOwnerSid).Sid
        if ($sid -and $sid -ne [Security.Principal.WindowsIdentity]::GetCurrent().User.Value -and (Test-Path -LiteralPath "Registry::HKEY_USERS\$sid")) {
            $pp = (Get-ItemProperty -LiteralPath "HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\ProfileList\$sid").ProfileImagePath
            if ($pp -and (Test-Path -LiteralPath $pp)) { $Prof = $pp; $HK = "Registry::HKEY_USERS\$sid" }
        }
    }
} catch {}
$AppData = Join-Path $Prof 'AppData\Roaming'; $Local = Join-Path $Prof 'AppData\Local'
function UFolder([string]$id, [string]$def) {
    try {
        $v = [string](Get-Item -LiteralPath "$HK\Software\Microsoft\Windows\CurrentVersion\Explorer\User Shell Folders").GetValue($id, '', 'DoNotExpandEnvironmentNames')
        if ($v) { return ($v -replace '(?i)%USERPROFILE%', $Prof).TrimEnd('\') }
    } catch {}
    return (Join-Path $Prof $def)
}
$Downloads = UFolder '{374DE290-123F-4565-9164-39C4925E467B}' 'Downloads'
$Desktop   = UFolder 'Desktop' 'Desktop'
$Programs  = UFolder 'Programs' 'AppData\Roaming\Microsoft\Windows\Start Menu\Programs'

# =====================================================================
# 1. Parcours de tous les disques internes (sauf Windows, les logiciels, les jeux et les données des applications)
# =====================================================================
St 'Préparation…' 1
$drives = @([IO.DriveInfo]::GetDrives() | Where-Object { $_.DriveType -eq 'Fixed' -and $_.IsReady } | ForEach-Object { $_.RootDirectory.FullName })
$skip = New-Object 'Collections.Generic.HashSet[string]' ([StringComparer]::OrdinalIgnoreCase)
foreach ($d in @($env:windir, $env:ProgramFiles, ${env:ProgramFiles(x86)}, $env:ProgramW6432, $env:ProgramData, (Join-Path $Prof 'AppData'), $ToolRoot) + @($Excl)) { if ($d) { [void]$skip.Add($d.TrimEnd('\')) } }
$skipName = '^(?i)(\$recycle\.bin|system volume information|recovery|perflogs|\$windows\.~(bt|ws)|\$winreagent|\$sysreset|windows\.old|config\.msi|msocache|appdata|node_modules|\.git|\.svn|\.hg|__pycache__|\.vs|\.gradle|\.m2|\.nuget|\.cache|steamapps|steamlibrary|windowsapps|xboxgames|wpsystem|onedrivetemp|programdata|program files.*)$'
# Seuls TES fichiers sont examinés (photos, vidéos, musique, documents, archives, installateurs, fichiers temporaires) :
# jamais les données internes d'un jeu ou d'un logiciel, même rangées hors de leur dossier
$extJunk  = '^(?i)\.(tmp|temp|bak|old|log|dmp|mdmp|etl|chk|part|crdownload|partial)$'
$extInst  = '^(?i)\.(exe|msi|msix|msixbundle|appx|appxbundle|iso|img|zip|rar|7z|tar|gz|tgz|cab)$'
$extPerso = '^(?i)\.(jpe?g|png|gif|bmp|webp|heic|heif|tiff?|raw|cr2|cr3|nef|arw|dng|psd|mp4|mkv|avi|mov|wmv|webm|m4v|mpe?g|3gp|mts|m2ts|mp3|wav|flac|m4a|aac|ogg|wma|pdf|docx?|xlsx?|pptx?|odt|ods|odp|pst|ost|kdbx)$'
$cacheRx = '(?i)\\(cache|caches|cache_data|code cache|gpucache|shadercache|temp|tmp)\\'
$files = New-Object 'Collections.Generic.List[IO.FileInfo]'
$stack = New-Object 'Collections.Generic.Stack[string]'
foreach ($d in $drives) { $stack.Push($d) }
$noFile = [IO.FileAttributes]::System -bor [IO.FileAttributes]::Hidden -bor [IO.FileAttributes]::Offline -bor [IO.FileAttributes]::ReparsePoint
$nd = 0
while ($stack.Count) {
    if ($S.Cancel) { $out.Partial = $true; break }
    $dir = $stack.Pop(); $nd++
    if ($nd % 150 -eq 0) { St ("Parcours des disques  ·  $($files.Count) fichiers de plus de $MinMo Mo`n" + $dir) (2 + 38 * (1 - [math]::Exp(-$nd / 15000))) }
    $ents = $null
    try { $ents = (New-Object IO.DirectoryInfo $dir).GetFileSystemInfos() } catch { continue }
    # Un dossier qui contient des .dll est celui d'un logiciel ou d'un jeu ; un setup.exe, un .msi ou un autorun.inf, celui d'un
    # installateur (ses fichiers internes peuvent être identiques d'un installateur à l'autre) : on n'y touche pas, ni à ses sous-dossiers
    $prog = $false
    foreach ($e in $ents) {
        if ($e -is [IO.FileInfo] -and ($e.Extension -ieq '.dll' -or $e.Extension -ieq '.msi' -or $e.Name -match '^(?i)(set-?up|install(er)?|autorun)\.(exe|inf)$')) { $prog = $true; break }
    }
    if ($prog) { continue }
    foreach ($e in $ents) {
        $at = $e.Attributes
        if ($e -is [IO.DirectoryInfo]) {
            if (($at -band [IO.FileAttributes]::ReparsePoint) -or $e.Name -match $skipName -or $skip.Contains($e.FullName)) { continue }
            $stack.Push($e.FullName); continue
        }
        if (($at -band $noFile) -or ([int]$at -band 0x441000)) { continue }   # fichiers système, cachés, ou OneDrive en ligne seulement
        if ($e.Length -lt $minLen) { continue }
        $x = $e.Extension
        if (($x -match $extPerso -or $x -match $extInst -or $x -match $extJunk) -and $e.FullName -notmatch $cacheRx) { $files.Add($e) }
    }
}
$out.Files = $files.Count; $out.Dirs = $nd

# =====================================================================
# 2. Fichiers inutilisés depuis plus d'un an (relevés AVANT la comparaison, qui lit les fichiers)
# =====================================================================
$unusedCand = New-Object Collections.ArrayList
$limit = $now.AddDays(-365)
foreach ($f in $files) {
    if ($f.Length -lt 50MB) { continue }
    $last = $f.LastWriteTime
    if ($f.LastAccessTime -gt $last) { $last = $f.LastAccessTime }
    if ($f.CreationTime -gt $last) { $last = $f.CreationTime }
    if ($last -gt $limit) { continue }
    $inDl = $f.FullName.StartsWith($Downloads + '\', $OIC)
    if ($f.Extension -match $extJunk) { $rk = 'Faible'; $why = 'Fichier temporaire ou ancienne sauvegarde' }
    elseif ($f.Extension -match $extInst -and $inDl) { $rk = 'Faible'; $why = 'Installateur ou archive téléchargés' }
    elseif ($f.Extension -match $extInst) { $rk = 'Moyen'; $why = 'Installateur ou archive : vérifiez qu''il ne vous sert plus' }
    elseif ($f.Extension -match $extPerso) { $rk = 'Élevé'; $why = 'Fichier personnel (photo, vidéo, document) : regardez-le avant' }
    elseif ($inDl) { $rk = 'Faible'; $why = 'Oublié dans Téléchargements' }
    else { $rk = 'Moyen'; $why = 'Vérifiez que vous n''en avez plus besoin' }
    [void]$unusedCand.Add([pscustomobject]@{ Kind = 'file'; Path = $f.FullName; Size = [double]$f.Length; Date = $last; Risk = $rk; Why = $why; Keep = ''; Check = $null; Etat = ''; Msg = '' })
}

# =====================================================================
# 3. Fichiers en double : même taille, puis même début, puis contenu identique octet par octet (empreinte SHA-256)
# =====================================================================
St 'Recherche des fichiers en double…' 40
$bySize = @{}
foreach ($f in $files) {
    if ($f.Length -gt 16GB -or $f.Extension -match $extJunk) { continue }
    $k = [string]$f.Length
    if (-not $bySize.ContainsKey($k)) { $bySize[$k] = New-Object Collections.ArrayList }
    [void]$bySize[$k].Add($f)
}
$cands = @($bySize.Values | Where-Object { $_.Count -gt 1 })
$sha = [Security.Cryptography.SHA256]::Create(); $buf = New-Object byte[] 65536
$copyRx = '(?i)(\s?\(\d+\)|\s-\s(copie|copy)(\s\(\d+\))?)$'
$inDup = New-Object 'Collections.Generic.HashSet[string]' ([StringComparer]::OrdinalIgnoreCase)
$sw = [Diagnostics.Stopwatch]::StartNew(); $i = 0; $grp = 0
foreach ($l in $cands) {
    $i++
    if ($S.Cancel -or $sw.Elapsed.TotalMinutes -gt 10) { $out.Partial = $true; break }
    if ($i % 10 -eq 0) { St "Comparaison des fichiers de même taille : $i / $($cands.Count)" (40 + 35 * $i / $cands.Count) }
    $byHead = @{}
    foreach ($f in $l) {
        try {
            $fs = [IO.File]::Open($f.FullName, 'Open', 'Read', 'ReadWrite')
            try { $n = $fs.Read($buf, 0, 65536); $h = [BitConverter]::ToString($sha.ComputeHash($buf, 0, $n)) } finally { $fs.Close() }
        } catch { continue }
        if (-not $byHead.ContainsKey($h)) { $byHead[$h] = New-Object Collections.ArrayList }
        [void]$byHead[$h].Add($f)
    }
    foreach ($pl in $byHead.Values) {
        if ($pl.Count -lt 2) { continue }
        $byFull = @{}
        foreach ($f in $pl) {
            if ($S.Cancel) { break }
            try {
                $fs = New-Object IO.FileStream($f.FullName, 'Open', 'Read', 'ReadWrite', 1048576)
                try { $h = [BitConverter]::ToString($sha.ComputeHash($fs)) } finally { $fs.Close() }
            } catch { continue }
            if (-not $byFull.ContainsKey($h)) { $byFull[$h] = New-Object Collections.ArrayList }
            [void]$byFull[$h].Add($f)
        }
        foreach ($g in $byFull.Values) {
            if ($g.Count -lt 2) { continue }
            $grp++
            # Copie gardée : hors Téléchargements, sans « (1) » ni « - Copie » dans le nom, la plus ancienne, puis le chemin le plus court
            $keep = $g | Sort-Object @{ e = { if ($_.FullName.StartsWith($Downloads + '\', $OIC)) { 1 } else { 0 } } },
                @{ e = { if ([IO.Path]::GetFileNameWithoutExtension($_.Name) -match $copyRx) { 1 } else { 0 } } }, @{ e = { $_.CreationTime } }, @{ e = { $_.FullName.Length } } | Select-Object -First 1
            foreach ($f in $g) {
                [void]$inDup.Add($f.FullName)
                if ($f.FullName -eq $keep.FullName) { continue }
                $low = $f.FullName.StartsWith($Downloads + '\', $OIC) -or [IO.Path]::GetFileNameWithoutExtension($f.Name) -match $copyRx
                [void]$out.Dups.Add([pscustomobject]@{ Kind = 'file'; Path = $f.FullName; Size = [double]$f.Length; Date = $f.LastWriteTime; Keep = $keep.FullName
                    Risk = $(if ($low) { 'Faible' } else { 'Moyen' })
                    Why = $(if ($low) { 'Copie identique (téléchargée deux fois ou renommée en « copie »)' } else { 'Copie identique octet par octet : une seule suffit' })
                    Check = $null; Etat = ''; Msg = '' })
            }
        }
    }
}
# Un fichier qui a des copies n'apparaît que dans les doublons : la copie gardée n'est jamais proposée nulle part
foreach ($u in $unusedCand) { if (-not $inDup.Contains($u.Path)) { [void]$out.Unused.Add($u) } }

# =====================================================================
# 4. Restes de logiciels désinstallés
# =====================================================================
St 'Recherche des restes de logiciels désinstallés…' 76
if (-not $S.Cancel) {
    $old = $now.AddDays(-90)
    $tok = New-Object 'Collections.Generic.HashSet[string]'
    function Add-Tok([string]$s) {
        if (-not $s) { return }
        $n = $s.ToLowerInvariant() -replace '[^a-z0-9]', ''
        if ($n.Length -ge 3) { [void]$tok.Add($n) }
        foreach ($w in ($s -split '[^A-Za-z0-9]+')) { $w = $w.ToLowerInvariant(); if ($w.Length -ge 4) { [void]$tok.Add($w) } }
    }
    function Add-Path([string]$p) {
        if (-not $p) { return }
        foreach ($seg in (($p -replace '"', '') -split '[\\/,]')) { if ($seg -and $seg -notmatch '^[a-zA-Z]:$') { Add-Tok ($seg -replace '\.(exe|dll|ico|msi|bat|cmd)\b.*$', '') } }
    }
    $ukeys = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*', 'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*', "$HK\Software\Microsoft\Windows\CurrentVersion\Uninstall\*"
    foreach ($a in @(Get-ItemProperty $ukeys)) { Add-Tok $a.DisplayName; Add-Tok $a.Publisher; Add-Tok $a.PSChildName; Add-Path $a.InstallLocation; Add-Path $a.DisplayIcon; Add-Path $a.UninstallString }
    foreach ($p in @(Get-AppxPackage -AllUsers)) { Add-Tok $p.Name }
    foreach ($svc in @(Get-CimInstance Win32_Service)) { Add-Path $svc.PathName }
    foreach ($t in @(Get-ScheduledTask)) { foreach ($x in @($t.Actions)) { Add-Path ([string]$x.Execute); Add-Path ([string]$x.Arguments) } }
    foreach ($pr in @(Get-Process)) { try { Add-Path $pr.Path } catch {} }
    foreach ($rk in 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Run', 'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Run', "$HK\Software\Microsoft\Windows\CurrentVersion\Run") {
        try { foreach ($v in (Get-ItemProperty $rk -ErrorAction Stop).PSObject.Properties) { if ($v.Name -notlike 'PS*') { Add-Path ([string]$v.Value) } } } catch {}
    }
    St 'Restes de logiciels : raccourcis…' 80
    $sh = New-Object -ComObject WScript.Shell
    $sysDirs = '^(?i)(Startup|Démarrage|Accessibility|Accessibilité|Accessories|Accessoires|Administrative Tools|Outils d.administration.*|Maintenance|System Tools|Outils système|Windows PowerShell|Windows Tools)$'
    foreach ($root in @($Programs, [Environment]::GetFolderPath('CommonPrograms'), $Desktop, [Environment]::GetFolderPath('CommonDesktopDirectory')) | Where-Object { $_ -and (Test-Path -LiteralPath $_) } | Select-Object -Unique) {
        $deep = $root -match '(?i)\\Programs$'
        if ($deep) { $lnks = @(Get-ChildItem -LiteralPath $root -Recurse -Filter *.lnk -File -Force) } else { $lnks = @(Get-ChildItem -LiteralPath $root -Filter *.lnk -File -Force) }
        foreach ($f in $lnks) {
            $t = ''; try { $t = [string]$sh.CreateShortcut($f.FullName).TargetPath } catch {}
            if (-not $t -or $t -notmatch '^[a-zA-Z]:\\') { continue }
            if (-not (Test-Path -LiteralPath ((Split-Path -Qualifier $t) + '\'))) { continue }   # disque débranché : on ne juge pas
            if (Test-Path -LiteralPath $t) { Add-Path $t; continue }
            [void]$out.Left.Add([pscustomobject]@{ Kind = 'lnk'; Path = $f.FullName; Size = [double]$f.Length; Date = $f.LastWriteTime; Risk = 'Faible'; Why = "Raccourci cassé : le programme n'existe plus ($t)"; Keep = ''; Check = $null; Etat = ''; Msg = '' })
        }
        if ($deep) {
            foreach ($d in @(Get-ChildItem -LiteralPath $root -Recurse -Directory -Force)) {
                if ($d.Name -match $sysDirs -or ($d.Attributes -band [IO.FileAttributes]::ReparsePoint)) { continue }
                if (-not @(Get-ChildItem -LiteralPath $d.FullName -Force | Where-Object { $_.Name -ne 'desktop.ini' }).Count) {
                    [void]$out.Left.Add([pscustomobject]@{ Kind = 'dir'; Path = $d.FullName; Size = 0.0; Date = $d.LastWriteTime; Risk = 'Faible'; Why = 'Dossier vide du menu Démarrer'; Keep = ''; Check = $null; Etat = ''; Msg = '' })
                }
            }
        }
    }
    St 'Restes de logiciels : dossiers oubliés…' 84
    $known = '^(?i)(microsoft.*|windows.*|packages|temp|tmp|programs|comms|connecteddevicesplatform|d3dscache|crashdumps|elevateddiagnostics|history|peernetworking|placeholdertilelogofolder|publishers|virtualstore|package ?cache|regid\..*|ssh|usoshared|usoprivate|softwaredistribution|common files|internet explorer|modifiablewindowsapps|windowsapps|reference assemblies|msbuild|dotnet|packagemanagement|uninstall information|msecache|application data|start menu|templates|identities|fontcache|cache|caches|logs|crashpad|squirreltemp|diagnostics|speech|nvidia.*|intel|amd|ati|realtek|google|mozilla|adobe|apple.*|oracle|java|asus|msi|gigabyte|dell|hp|lenovo|acer|samsung|chocolatey|default user|all users|peerdistrepub|peerdist.*|whesvc|inethistory|inetcache|inetcookies|log|logs?files|dbg|dbg.*|sentry|wer|sys|drivers?|realtek.*|two-way.*|.*noise.?cancel.*|\..*)$'
    $tl = @($tok)
    foreach ($r in @($AppData, $Local, $env:ProgramData, $env:ProgramFiles, ${env:ProgramFiles(x86)}) | Where-Object { $_ -and (Test-Path -LiteralPath $_) } | Select-Object -Unique) {
        foreach ($d in @(Get-ChildItem -LiteralPath $r -Directory -Force)) {
            if ($S.Cancel) { $out.Partial = $true; break }
            if ($d.Name -match $known -or ($d.Attributes -band [IO.FileAttributes]::ReparsePoint)) { continue }
            $n = $d.Name.ToLowerInvariant() -replace '[^a-z0-9]', ''
            if ($n.Length -lt 3 -or $tok.Contains($n)) { continue }
            $hit = $false
            foreach ($t in $tl) { if (($t.Length -ge 4 -and $n.Length -ge 4 -and $t.Contains($n)) -or ($t.Length -ge 5 -and $n.Contains($t))) { $hit = $true; break } }
            if ($hit -or $d.LastWriteTime -gt $old) { continue }
            $recent = $false; $size = 0.0; $last = $d.LastWriteTime
            $content = @(Get-ChildItem -LiteralPath $d.FullName -Recurse -Force | Select-Object -First 20001)
            if ($content.Count -gt 20000) { continue }
            foreach ($f in $content) {
                if ($f.LastWriteTime -gt $old) { $recent = $true; break }
                if (-not $f.PSIsContainer) { $size += $f.Length }
                if ($f.LastWriteTime -gt $last) { $last = $f.LastWriteTime }
            }
            if ($recent) { continue }
            # Les dossiers de sauvegarde (jeux, profils) sont signalés comme à risque élevé
            $saves = $d.Name -match '(?i)save|sauvegarde|backup|profile?s?$|games?$' -or @($content | Where-Object { $_.PSIsContainer -and $_.Name -match '(?i)^(saves?|saved ?games|savegames|sauvegardes?)$' }).Count
            $where = $(if ($r -eq $AppData -or $r -eq $Local) { 'Réglages ou données d''un logiciel désinstallé' } else { 'Dossier d''un logiciel désinstallé' })
            [void]$out.Left.Add([pscustomobject]@{ Kind = 'dir'; Path = $d.FullName; Size = $size; Date = $last
                Risk = $(if ($saves) { 'Élevé' } else { 'Moyen' })
                Why = $(if ($saves) { 'Peut contenir des sauvegardes (jeu, profil) : regardez avant' } else { $where + ' : aucun logiciel installé ne l''utilise' })
                Keep = ''; Check = $null; Etat = ''; Msg = '' })
        }
    }
}

# =====================================================================
# 5. Logiciels qui font le même travail (avec celui à garder)
# =====================================================================
St 'Comparaison des logiciels installés…' 92
# Dernière utilisation : lue dans les fichiers de préchargement de Windows (Prefetch, il faut les droits administrateur)
$pf = @{}
try {
    foreach ($f in [IO.Directory]::GetFiles((Join-Path $env:windir 'Prefetch'), '*.pf')) {
        $nm = [IO.Path]::GetFileName($f); $ix = $nm.LastIndexOf('-'); if ($ix -lt 1) { continue }
        $exe = $nm.Substring(0, $ix).ToLowerInvariant(); $d = [IO.File]::GetLastWriteTime($f)
        if (-not $pf.ContainsKey($exe) -or $pf[$exe] -lt $d) { $pf[$exe] = $d }
    }
    $out.Usage = $pf.Count -gt 0
} catch {}
$apps = New-Object Collections.ArrayList
foreach ($k in 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall', 'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall', "$HK\Software\Microsoft\Windows\CurrentVersion\Uninstall") {
    foreach ($sk in @(Get-ChildItem -LiteralPath $k)) {
        $p = Get-ItemProperty -LiteralPath $sk.PSPath
        if (-not $p.DisplayName -or $p.SystemComponent -eq 1 -or $p.ParentKeyName -or [string]$p.ReleaseType -match 'Update|Hotfix') { continue }
        $un = [string]$p.UninstallString; if (-not $un) { continue }
        [void]$apps.Add([pscustomobject]@{ Name = [string]$p.DisplayName; Version = [string]$p.DisplayVersion; Un = $un; Key = [string]$sk.PSPath })
    }
}
$appx = @{}; foreach ($p in @(Get-AppxPackage -AllUsers)) { $appx[$p.Name] = $p }
# Catalogue : nom, reconnaissance, programmes (pour la dernière utilisation), note de qualité sur 10, et pourquoi le garder
function A($n, $r, $x, $q, $p, $ax = '') { [pscustomobject]@{ N = $n; R = $r; X = @($x); Q = $q; P = $p; Ax = $ax } }
$Cat = @(
    @{ C = 'Navigateurs web'; W = 'Un seul navigateur suffit au quotidien (Edge, fourni avec Windows, n''est pas compté). Chacun en plus tourne en arrière-plan et doit être mis à jour.'; A = @(
        (A 'Mozilla Firefox' '^Mozilla Firefox' 'firefox.exe' 8 'respecte votre vie privée et reste très à jour'),
        (A 'Google Chrome' '^Google Chrome$' 'chrome.exe' 8 'rapide et compatible avec tous les sites'),
        (A 'Brave' '^Brave$' 'brave.exe' 8 'bloque les publicités, basé sur Chrome'),
        (A 'Vivaldi' '^Vivaldi$' 'vivaldi.exe' 7 'très personnalisable'),
        (A 'Opera GX' '^Opera GX' 'opera.exe' 6 'pensé pour les joueurs'),
        (A 'Opera' '^Opera Stable' 'opera.exe' 6 'complet'),
        (A 'Waterfox' '^Waterfox' 'waterfox.exe' 6 'basé sur Firefox'),
        (A 'Yandex Browser' '^Yandex$' 'browser.exe' 3 '')) }
    @{ C = 'Archiveurs (zip, rar, 7z)'; W = 'Ils ouvrent les mêmes fichiers compressés ; Windows 11 sait déjà ouvrir les zip, rar et 7z.'; A = @(
        (A '7-Zip' '^7-Zip' @('7zfm.exe', '7zg.exe') 9 'gratuit, léger, ouvre tous les formats'),
        (A 'NanaZip' '^NanaZip' @('nanazip.exe') 8 'version moderne de 7-Zip' 'M2Team.NanaZip'),
        (A 'PeaZip' '^PeaZip' 'peazip.exe' 7 'gratuit et open source'),
        (A 'WinRAR' '^WinRAR' 'winrar.exe' 6 'complet mais payant après l''essai'),
        (A 'Bandizip' '^Bandizip' 'bandizip.exe' 6 'rapide'),
        (A 'WinZip' '^WinZip' @('winzip64.exe', 'winzip32.exe') 4 'payant'),
        (A 'IZArc' '^IZArc' 'izarc.exe' 3 'n''est plus mis à jour')) }
    @{ C = 'Lecteurs PDF'; W = 'Ils font la même chose ; Edge lit aussi les PDF.'; A = @(
        (A 'SumatraPDF' '^SumatraPDF' 'sumatrapdf.exe' 8 'très léger et rapide'),
        (A 'Foxit PDF Reader' '^Foxit (PDF )?Reader' 'foxitpdfreader.exe' 7 'léger et complet'),
        (A 'PDF-XChange' '^PDF-XChange (Editor|Viewer)' 'pdfxedit.exe' 7 'permet d''annoter les PDF'),
        (A 'Adobe Acrobat' '^Adobe Acrobat' @('acrord32.exe', 'acrobat.exe') 6 'la référence, mais lourd'),
        (A 'PDFgear' '^PDFgear' 'pdfgear.exe' 6 'gratuit'),
        (A 'Nitro PDF' '^Nitro (PDF )?(Pro|Reader)' 'nitropdf.exe' 5 '')) }
    @{ C = 'Lecteurs vidéo'; W = 'Un seul lecteur suffit pour lire toutes les vidéos.'; A = @(
        (A 'VLC media player' '^VLC media player' 'vlc.exe' 9 'lit tous les formats, gratuit et sans publicité'),
        (A 'MPC-HC' '^MPC-HC' @('mpc-hc64.exe', 'mpc-hc.exe') 8 'très léger'),
        (A 'MPC-BE' '^MPC-BE' @('mpc-be64.exe', 'mpc-be.exe') 8 'très léger'),
        (A 'PotPlayer' '^PotPlayer' @('potplayermini64.exe', 'potplayermini.exe') 7 'complet'),
        (A 'SMPlayer' '^SMPlayer' 'smplayer.exe' 6 ''),
        (A 'KMPlayer' '^(The )?KMPlayer' @('kmplayer64x.exe', 'kmplayer.exe') 3 'contient des publicités'),
        (A 'GOM Player' '^GOM Player' 'gom.exe' 3 'contient des publicités'),
        (A '5KPlayer' '^5KPlayer' '5kplayer.exe' 3 ''),
        (A 'RealPlayer' '^RealPlayer' 'realplay.exe' 2 'ancien')) }
    @{ C = 'Antivirus'; W = 'Deux antivirus en même temps se gênent et ralentissent le PC. Microsoft Defender (fourni avec Windows) se met en pause automatiquement quand un autre est installé.'; A = @(
        (A 'Bitdefender' '^Bitdefender (Total Security|Internet Security|Antivirus|Free)' 'bdagent.exe' 8 'très bonne protection, léger'),
        (A 'ESET' '^ESET (Security|NOD32|Internet Security|Smart Security|HOME Security)' 'egui.exe' 8 'très bonne protection, léger'),
        (A 'Kaspersky' '^Kaspersky' 'avpui.exe' 8 'très bonne protection'),
        (A 'Norton' '^Norton (360|AntiVirus|Security)' 'norton.exe' 6 ''),
        (A 'Avira' '^Avira' 'avira.systray.exe' 6 ''),
        (A 'Avast' '^Avast (Free |Premium )?(Antivirus|Security|One)' 'avastui.exe' 5 ''),
        (A 'AVG' '^AVG (AntiVirus|Internet Security|Ultimate)' 'avgui.exe' 5 ''),
        (A 'Panda' '^Panda (Dome|Free Antivirus)' 'psuaconsole.exe' 5 ''),
        (A 'McAfee' '^McAfee' 'mcuicnt.exe' 4 'souvent préinstallé, lourd'),
        (A 'TotalAV' '^TotalAV' 'totalav.exe' 3 ''),
        (A '360 Total Security' '^360 Total Security' 'qhsafemain.exe' 2 '')) }
    @{ C = 'Messagerie (e-mails)'; W = 'Ils relèvent les mêmes boîtes mail.'; A = @(
        (A 'Mozilla Thunderbird' '^Mozilla Thunderbird' 'thunderbird.exe' 8 'gratuit, gère plusieurs comptes'),
        (A 'Proton Mail' '^Proton Mail' 'proton mail.exe' 8 'chiffré, pour un compte Proton'),
        (A 'Outlook (nouveau)' '^Microsoft Outlook$' 'olk.exe' 7 'fourni par Microsoft' 'Microsoft.OutlookForWindows'),
        (A 'eM Client' '^eM Client' 'mailclient.exe' 7 'complet'),
        (A 'Mailbird' '^Mailbird' 'mailbird.exe' 5 '')) }
    @{ C = 'Musique en streaming'; W = 'Un seul abonnement suffit en général.'; A = @(
        (A 'Spotify' '^Spotify' 'spotify.exe' 8 'le plus utilisé' 'SpotifyAB.SpotifyMusic'),
        (A 'Deezer' '^Deezer' 'deezer.exe' 7 ''),
        (A 'TIDAL' '^TIDAL' 'tidal.exe' 7 ''),
        (A 'Qobuz' '^Qobuz' 'qobuz.exe' 7 ''),
        (A 'Amazon Music' '^Amazon Music' 'amazon music.exe' 6 ''),
        (A 'iTunes' '^iTunes$' 'itunes.exe' 4 'lourd et ancien')) }
    @{ C = 'Lecteurs audio'; W = 'Ils lisent les mêmes fichiers de musique.'; A = @(
        (A 'foobar2000' '^foobar2000' 'foobar2000.exe' 8 'très léger'),
        (A 'MusicBee' '^MusicBee' 'musicbee.exe' 8 'gère bien les grosses bibliothèques'),
        (A 'AIMP' '^AIMP' 'aimp.exe' 7 'léger'),
        (A 'MediaMonkey' '^MediaMonkey' 'mediamonkey.exe' 6 ''),
        (A 'Winamp' '^Winamp' 'winamp.exe' 4 'ancien')) }
    @{ C = 'Visioconférence'; W = 'Conservez ceux que vos contacts ou votre travail utilisent ; les autres tournent souvent au démarrage pour rien.'; A = @(
        (A 'Microsoft Teams' '^Microsoft Teams$' @('ms-teams.exe', 'teams.exe') 7 'fourni par Microsoft' 'MSTeams'),
        (A 'Zoom' '^Zoom( Workplace)?$' 'zoom.exe' 7 ''),
        (A 'Webex' '^(Cisco )?Webex' @('webex.exe', 'ciscocollabhost.exe') 5 ''),
        (A 'Skype' '^Skype' 'skype.exe' 2 'arrêté par Microsoft en 2025')) }
    @{ C = 'Suites bureautiques'; W = 'Elles font la même chose (texte, tableur, présentation).'; A = @(
        (A 'Microsoft 365 / Office' '^Microsoft (365|Office)\b(?!.*(language|langue|proofing|mui|outils|tools|click-to-run|shared|interop|runtime))' @('winword.exe', 'excel.exe', 'powerpnt.exe') 9 'la référence, compatible partout'),
        (A 'LibreOffice' '^LibreOffice' @('soffice.bin', 'soffice.exe', 'swriter.exe') 8 'gratuit et complet'),
        (A 'ONLYOFFICE' '^ONLYOFFICE' 'documenteditor.exe' 7 'gratuit, proche d''Office'),
        (A 'WPS Office' '^WPS Office' 'wps.exe' 4 'contient des publicités'),
        (A 'OpenOffice' '^(Apache )?OpenOffice' 'soffice.bin' 3 'n''est presque plus mis à jour')) }
    @{ C = 'Clients torrent'; W = 'Ils font exactement la même chose.'; A = @(
        (A 'qBittorrent' '^qBittorrent' 'qbittorrent.exe' 9 'gratuit, sans publicité'),
        (A 'Transmission' '^Transmission' 'transmission-qt.exe' 7 'léger'),
        (A 'Deluge' '^Deluge' 'deluge.exe' 7 ''),
        (A 'µTorrent' '^(µ|u)Torrent' 'utorrent.exe' 2 'contient des publicités'),
        (A 'BitTorrent' '^BitTorrent' 'bittorrent.exe' 2 'contient des publicités'),
        (A 'Vuze' '^Vuze' 'azureus.exe' 2 '')) }
    @{ C = 'Gestionnaires de téléchargement'; W = 'Ils font la même chose ; les navigateurs gèrent déjà bien les téléchargements.'; A = @(
        (A 'Free Download Manager' '^Free Download Manager' 'fdm.exe' 7 'gratuit'),
        (A 'JDownloader' '^JDownloader' 'jdownloader2.exe' 6 ''),
        (A 'Internet Download Manager' '^Internet Download Manager' 'idman.exe' 6 'payant')) }
    @{ C = 'Captures d''écran'; W = 'Ils font la même chose ; Windows a déjà l''Outil Capture (Windows + Maj + S).'; A = @(
        (A 'ShareX' '^ShareX' 'sharex.exe' 9 'gratuit et très complet'),
        (A 'Greenshot' '^Greenshot' 'greenshot.exe' 7 'simple'),
        (A 'Snagit' '^Snagit' 'snagit32.exe' 7 'payant'),
        (A 'Flameshot' '^Flameshot' 'flameshot.exe' 7 ''),
        (A 'PicPick' '^PicPick' 'picpick.exe' 6 ''),
        (A 'Lightshot' '^Lightshot' 'lightshot.exe' 4 '')) }
    @{ C = 'Nettoyeurs et « optimiseurs »'; W = 'Ils font la même chose, et souvent moins bien que Windows (Paramètres → Stockage) ; certains tournent en permanence.'; A = @(
        (A 'CCleaner' '^CCleaner' @('ccleaner64.exe', 'ccleaner.exe') 5 'le plus connu'),
        (A 'Wise Care 365' '^Wise (Care 365|Disk Cleaner|Registry Cleaner)' 'wisecare365.exe' 4 ''),
        (A 'Glary Utilities' '^Glary Utilities' 'integrator.exe' 3 ''),
        (A 'Ashampoo WinOptimizer' '^Ashampoo WinOptimizer' 'winoptimizer.exe' 3 ''),
        (A 'AVG TuneUp' '^AVG TuneUp' 'tuneupapp.exe' 3 ''),
        (A 'Advanced SystemCare' '^Advanced SystemCare' 'asc.exe' 2 'très insistant')) }
    @{ C = 'Mise à jour des pilotes'; W = 'Ils font la même chose ; Windows Update et le site du fabricant suffisent, et ces outils installent parfois de mauvais pilotes.'; A = @(
        (A 'Snappy Driver Installer' '^Snappy Driver' 'sdi.exe' 5 'gratuit, sans publicité'),
        (A 'Driver Booster' '^(IObit )?Driver Booster' 'driverbooster.exe' 3 ''),
        (A 'Driver Easy' '^Driver Easy' 'drivereasy.exe' 3 ''),
        (A 'DriverMax' '^DriverMax' 'drivermax.exe' 3 ''),
        (A 'Driver Genius' '^Driver Genius' 'drivergenius.exe' 3 ''),
        (A 'DriverPack' '^DriverPack' 'driverpack.exe' 2 'installe souvent des logiciels en plus')) }
)
$used = New-Object 'Collections.Generic.HashSet[string]'
foreach ($c in $Cat) {
    $found = New-Object Collections.ArrayList
    foreach ($a in $c.A) {
        $m = $apps | Where-Object { $_.Name -match $a.R -and -not $used.Contains($_.Key) } | Select-Object -First 1
        $isAppx = $false
        if (-not $m -and $a.Ax -and $appx.ContainsKey($a.Ax)) { $p = $appx[$a.Ax]; $m = [pscustomobject]@{ Name = $a.N; Version = [string]$p.Version; Un = 'appx'; Key = 'appx:' + $p.PackageFullName }; $isAppx = $true }
        if (-not $m) { continue }
        [void]$used.Add($m.Key)
        $last = $null; foreach ($x in $a.X) { $d = $pf[[string]$x] ; if ($d -and (-not $last -or $d -gt $last)) { $last = $d } }
        $days = $(if ($last) { [int]($now - $last).TotalDays } else { 99999 })
        $score = $a.Q + $(if ($days -le 30) { 6 } elseif ($days -le 180) { 3 } else { 0 })
        [void]$found.Add([pscustomobject]@{ Name = $m.Name; Short = $a.N; Version = $m.Version; Un = $m.Un; Key = $m.Key; LastUse = $last; Days = $days; Score = $score; Plus = $a.P; Keep = $false; KeepName = ''; Risk = ''; Note = ''; Etat = ''; Msg = '' })
    }
    if ($found.Count -lt 2) { continue }
    $best = $found | Sort-Object Score -Descending | Select-Object -First 1
    foreach ($f in $found) {
        $f.KeepName = $best.Short
        if ($f -eq $best) {
            $f.Keep = $true
            $f.Note = $(if ($f.Plus) { $f.Plus.Substring(0, 1).ToUpper() + $f.Plus.Substring(1) } else { 'Le mieux noté de cette catégorie' }) + $(if ($f.Days -le 30) { ', et vous l''utilisez encore' } else { '' }) + '.'
        } else {
            $f.Risk = $(if ($c.C -eq 'Antivirus' -or $f.Days -le 30) { 'Moyen' } else { 'Faible' })
            $f.Note = "Fait le même travail que $($best.Short)" + $(if ($f.Days -le 30) { ' : vous l''avez utilisé récemment, vérifiez que vous pouvez vous en passer' } else { '' }) + '.'
        }
    }
    [void]$out.Soft.Add([pscustomobject]@{ Cat = $c.C; Why = $c.W; Items = @($found | Sort-Object @{ e = { -not $_.Keep } }, @{ e = { -$_.Score } }) })
}
St 'Terminé' 100
$out
'@

# Éléments cochés : à la Corbeille (récupérables), ou supprimés pour de bon si $kill
$DupCleanScript = @'
param($items, [bool]$kill)
Add-Type -AssemblyName Microsoft.VisualBasic
$how = $(if ($kill) { 'DeletePermanently' } else { 'SendToRecycleBin' })
$res = New-Object Collections.ArrayList; $n = 0; $all = @($items).Count
foreach ($it in @($items)) {
    $n++; $S.Status = "$(if ($kill) { 'Suppression définitive' } else { 'Mise à la Corbeille' }) : $n / $all"; $S.Pct = 100 * $n / [math]::Max(1, $all)
    $ok = $false; $err = ''
    try {
        if ($it.Keep -and -not (Test-Path -LiteralPath $it.Keep -PathType Leaf)) { throw 'la copie à garder n''existe plus, celle-ci est peut-être la dernière' }
        # Au-delà de 1 Go, Windows peut refuser la Corbeille : on le laisse alors demander (sinon il supprimerait définitivement sans prévenir)
        $ui = $(if (-not $kill -and [double]$it.Size -ge 1GB) { 'AllDialogs' } else { 'OnlyErrorDialogs' })
        if ($it.Kind -eq 'dir') { if (Test-Path -LiteralPath $it.Path -PathType Container) { [Microsoft.VisualBasic.FileIO.FileSystem]::DeleteDirectory($it.Path, $ui, $how) } }
        else { if (Test-Path -LiteralPath $it.Path -PathType Leaf) { [Microsoft.VisualBasic.FileIO.FileSystem]::DeleteFile($it.Path, $ui, $how) } }
        $ok = -not (Test-Path -LiteralPath $it.Path)
        if (-not $ok) { $err = 'il est toujours là' }
    } catch [OperationCanceledException] { $err = 'annulé' } catch { $err = $_.Exception.Message }
    [void]$res.Add([pscustomobject]@{ Path = [string]$it.Path; Ok = $ok; Err = $err })
}
[pscustomobject]@{ Items = $res }
'@

# Désinstallation d'un logiciel par son propre désinstalleur ; on attend qu'il ait vraiment disparu
$DupUninstallScript = @'
param([string]$un, [string]$key)
$un = [Environment]::ExpandEnvironmentVariables($un).Trim()
$S.Status = 'Désinstallation en cours : suivez les étapes dans la fenêtre du logiciel…'
$exe = ''; $arg = ''
if ($un -match '(?i)msiexec(\.exe)?\s+/[ix]\s*(\{[0-9A-F\-]+\})') { $exe = 'msiexec.exe'; $arg = "/x $($Matches[2])" }
elseif ($un -match '^\s*"([^"]+)"\s*(.*)$') { $exe = $Matches[1]; $arg = $Matches[2] }
else { $ix = $un.ToLower().IndexOf('.exe'); if ($ix -gt 0) { $exe = $un.Substring(0, $ix + 4).Trim(); $arg = $un.Substring($ix + 4).Trim() } else { $exe = $un } }
if (($exe -match '\\' -and -not (Test-Path -LiteralPath $exe -PathType Leaf)) -or ($exe -notmatch '\\' -and -not (Get-Command $exe -CommandType Application -ErrorAction SilentlyContinue))) { return [pscustomobject]@{ Gone = $false; Missing = $true } }
$t0 = Get-Date
if ($arg) { $p = Start-Process -FilePath $exe -ArgumentList $arg -PassThru -ErrorAction Stop } else { $p = Start-Process -FilePath $exe -PassThru -ErrorAction Stop }
$sw = [Diagnostics.Stopwatch]::StartNew()
while (-not $p.HasExited -and $sw.Elapsed.TotalMinutes -lt 30 -and (Test-Path -LiteralPath $key)) { Start-Sleep -Milliseconds 800 }
# Beaucoup de désinstalleurs se relancent depuis un dossier temporaire : on attend tant qu'un programme de désinstallation lancé après nous tourne
$sw = [Diagnostics.Stopwatch]::StartNew()
while ((Test-Path -LiteralPath $key) -and $sw.Elapsed.TotalMinutes -lt 20) {
    $busy = @(Get-Process -ErrorAction SilentlyContinue | Where-Object { try { $_.StartTime -ge $t0 -and $_.ProcessName -match '(?i)(unins|uninst|^au_|^un_a|setup|install|msiexec)' } catch { $false } }).Count
    if (-not $busy) { break }
    Start-Sleep -Milliseconds 1000
}
Start-Sleep -Milliseconds 600
[pscustomobject]@{ Gone = -not (Test-Path -LiteralPath $key) }
'@

# --- Tâche de fond (une à la fois) suivie par un minuteur qui ne tourne que pendant la tâche
$script:DupTask = $null; $script:DupRes = $null
$dupTimer = New-Object System.Windows.Threading.DispatcherTimer
$dupTimer.Interval = [TimeSpan]::FromMilliseconds(250)
$dupTimer.Add_Tick({
    $t = $script:DupTask; if (-not $t) { $dupTimer.Stop(); return }
    $st = [string]$DupSync.Status
    if ($t.Kind -eq 'scan') { $U.DupLoadText.Text = $st; $U.DupBar.Value = [double]$DupSync.Pct } else { $U.DupStatus.Text = $st }
    if (-not $t.H.IsCompleted) { return }
    $dupTimer.Stop(); $script:DupTask = $null
    $res = $null; $err = ''
    try {
        $r = $t.PS.EndInvoke($t.H)
        if ($r.Count) { $res = $r[-1] }
        if (-not $res -and $t.PS.Streams.Error.Count) { $err = $t.PS.Streams.Error[0].Exception.Message }
    } catch { $err = $_.Exception.Message }
    try { $t.PS.Dispose(); $t.RS.Dispose() } catch {}
    Set-DupBusy $false
    & $t.Done $res $err 
    $t = $null; $r = $null; [GC]::Collect()
})
function Start-DupTask([string]$kind, [string]$code, [object[]]$argv, [scriptblock]$done) {
    $DupSync.Status = ''; $DupSync.Pct = 0; $DupSync.Cancel = $false
    $rs = [RunspaceFactory]::CreateRunspace(); $rs.ApartmentState = 'STA'; $rs.Open()
    $rs.SessionStateProxy.SetVariable('S', $DupSync)
    $ps = [PowerShell]::Create(); $ps.Runspace = $rs
    [void]$ps.AddScript($code)
    foreach ($a in $argv) { [void]$ps.AddArgument($a) }
    $script:DupTask = @{ Kind = $kind; PS = $ps; RS = $rs; H = $ps.BeginInvoke(); Done = $done }
    Set-DupBusy $true
    $dupTimer.Start()
}
# Le diagnostic est verrouillé pendant une installation de mises à jour ou une tâche de l'onglet Doublons
function Update-DiagLock { $U.TabDiag.IsEnabled = -not (($script:SelfTask -and $script:SelfTask.Kind -eq 'install') -or ($script:UpdTask -and $script:UpdTask.Changes) -or $script:DupTask -or ($script:AppsTask -and $script:AppsTask.Changes) -or ($script:UsbTask -and $script:UsbTask.Kind -ne 'list') -or ($script:DiskTask -and $script:DiskTask.Kind -ne 'list')) }
function Set-DupBusy([bool]$busy) {
    $U.BtnDupScan.IsEnabled = -not $busy
    foreach ($b in @($script:DupRowButtons)) { $b.IsEnabled = -not $busy }
    if ($busy) { $U.BtnDupClean.IsEnabled = $false; $U.BtnDupKill.IsEnabled = $false } else { $U.DupStatus.Text = ''; Update-DupSelection }
    Update-DiagLock
}
$script:DupRowButtons = New-Object System.Collections.ArrayList
$script:DupAnchors = @{}

$DupRisk = @{
    'Faible' = @{ Fg = '#CDEFE2'; Bg = '#273C35'; Label = 'RISQUE FAIBLE' }
    'Moyen'  = @{ Fg = '#FBBF24'; Bg = '#3A3020'; Label = 'RISQUE MOYEN' }
    'Élevé'  = @{ Fg = '#F87171'; Bg = '#3A2327'; Label = 'RISQUE ÉLEVÉ' }
}
$DupCats = @(
    @{ Key = 'Unused'; Icon = 0xE823; Title = 'Fichiers inutilisés depuis plus d''un an'; Desc = 'Gros fichiers (50 Mo et plus) que personne n''a ouverts ni modifiés depuis un an.' }
    @{ Key = 'Left';   Icon = 0xE74D; Title = 'Restes de logiciels désinstallés'; Desc = 'Dossiers oubliés par des logiciels qui ne sont plus installés, raccourcis cassés.' }
    @{ Key = 'Dups';   Icon = 0xE8C8; Title = 'Fichiers en double'; Desc = 'Copies identiques octet par octet (1 Mo et plus) : une copie est toujours gardée.' }
    @{ Key = 'Soft';   Icon = 0xE71D; Title = 'Logiciels qui font le même travail'; Desc = 'Par exemple deux lecteurs PDF ou deux antivirus, avec celui à garder.' }
)
function Format-DupSize([double]$b) {
    if ($b -ge 1GB) { return ('{0:N1} Go' -f ($b / 1GB)) }
    if ($b -ge 1MB) { return ('{0:N0} Mo' -f ($b / 1MB)) }
    if ($b -ge 1KB) { return ('{0:N0} Ko' -f ($b / 1KB)) }
    return ('{0:N0} o' -f $b)
}
function New-DupGlyph([int]$code, [string]$fg = '#F0F4F2', [double]$size = 18) {
    $t = Text ([string][char]$code) $size $fg; $t.FontFamily = 'Segoe Fluent Icons, Segoe MDL2 Assets'; $t.VerticalAlignment = 'Center'; $t.TextWrapping = 'NoWrap'
    $t.LineHeight = [double]::NaN   # une icône est centrée sur sa hauteur réelle, sans l'interligne des textes
    return $t
}
function New-DupBadge([string]$risk) {
    $r = $DupRisk[$risk]; if (-not $r) { return $null }
    return (New-UpdBadge $r.Label $r.Fg $r.Bg)
}
function New-DupButton([string]$t, $tag, [scriptblock]$click) {
    $bt = New-Object System.Windows.Controls.Button
    $bt.Style = $Win.FindResource('Ghost'); $bt.Content = $t; $bt.MinHeight = 30; $bt.FontSize = 12.5; $bt.Padding = '11,0'
    $bt.Tag = $tag; $bt.VerticalAlignment = 'Center'; $bt.Margin = '8,0,0,0'
    $bt.Add_Click($click)
    [void]$script:DupRowButtons.Add($bt)
    return $bt
}

function Show-Dup {
    Sync-Tab 'TabDup'
    Show-View 'vDup'
    if (-not $script:DupRes -and -not $script:DupTask) { Render-DupIntro }   # relue à chaque ouverture : la taille minimale est réglable
}
# Avant la première analyse : ce que l'analyse cherche, et les niveaux de risque
function Render-DupIntro {
    $P = $U.DupPanel; $P.Children.Clear()
    $U.DupScroll.Visibility = 'Visible'; $U.DupLoading.Visibility = 'Collapsed'
    $U.DupSub.Text = 'Analyse de tout le PC. Rien n''est enlevé sans votre accord, et vous choisissez : Corbeille ou suppression définitive.'
    $U.BtnDupScan.Visibility = 'Collapsed'; $U.BtnDupClean.Visibility = 'Collapsed'; $U.BtnDupKill.Visibility = 'Collapsed'; $U.DupStatus.Text = ''
    $ug = New-Object System.Windows.Controls.Primitives.UniformGrid; $ug.Columns = 2; $ug.Margin = '0,0,-10,0'
    foreach ($c in $DupCats) {
        $b = New-Card; $b.Margin = '0,0,10,10'; $b.Padding = '14,13'
        $g = New-Object System.Windows.Controls.Grid
        foreach ($w in 'Auto', '*') { $cd = New-Object System.Windows.Controls.ColumnDefinition; $cd.Width = $w; [void]$g.ColumnDefinitions.Add($cd) }
        $ic = New-DupGlyph $c.Icon '#F0F4F2' 26; $ic.Margin = '4,0,18,0'
        $sp = New-Object System.Windows.Controls.StackPanel
        [void]$sp.Children.Add((Text $c.Title 14 '#EBEBEC' 'SemiBold'))
        $d = Text ($c.Desc.Replace('(1 Mo et plus)', "($($Cfg.DupMin) Mo et plus)").Replace('(50 Mo et plus)', "($([math]::Max(50, $Cfg.DupMin)) Mo et plus)")) 12.5 '#A3A3A8'; $d.Margin = '0,3,0,0'; [void]$sp.Children.Add($d)
        [System.Windows.Controls.Grid]::SetColumn($sp, 1)
        [void]$g.Children.Add($ic); [void]$g.Children.Add($sp)
        $b.Child = $g; [void]$ug.Children.Add($b)
    }
    [void]$P.Children.Add($ug)
    $lg = New-Object System.Windows.Controls.WrapPanel; $lg.Margin = '0,6,0,0'
    foreach ($k in 'Faible', 'Moyen', 'Élevé') {
        [void]$lg.Children.Add((New-DupBadge $k))
        $why = @{ 'Faible' = 'sans danger'; 'Moyen' = 'à vérifier'; 'Élevé' = 'fichier personnel ou sauvegarde : regardez avant' }[$k]
        $t = Text $why 12.5 '#B2B2B7'; $t.Margin = '0,0,18,0'; $t.VerticalAlignment = 'Center'; [void]$lg.Children.Add($t)
    }
    [void]$P.Children.Add($lg)
    $n = Text 'Seuls les éléments à risque faible sont cochés d''office. L''analyse parcourt tous les disques internes, sauf Windows et les dossiers des logiciels et des jeux, et peut prendre plusieurs minutes.' 12.5 '#A3A3A8'
    $n.Margin = '0,12,0,0'; [void]$P.Children.Add($n)
    $bt = New-Object System.Windows.Controls.Button
    $bt.Style = $Win.FindResource('Primary'); $bt.Content = 'Lancer l''analyse'; $bt.MinWidth = 240; $bt.HorizontalAlignment = 'Center'; $bt.Margin = '0,22,0,6'
    $bt.Add_Click({ Start-DupScan })
    [void]$P.Children.Add($bt)
}
function Start-DupScan {
    $script:DupRes = $null
    $U.DupPanel.Children.Clear(); $U.DupScroll.Visibility = 'Collapsed'; $U.DupLoading.Visibility = 'Visible'
    $U.DupBar.Value = 0; $U.DupLoadText.Text = ''; $U.DupBar.Tag = $(if ($Cfg.Anim) { 'run' } else { '' })   # reflet animé seulement pendant l'analyse
    $U.BtnDupStop.IsEnabled = $true; $U.BtnDupStop.Content = 'Arrêter l''analyse'
    $U.BtnDupScan.Visibility = 'Collapsed'; $U.BtnDupClean.Visibility = 'Collapsed'; $U.BtnDupKill.Visibility = 'Collapsed'; $U.DupStatus.Text = ''
    $U.DupSub.Text = 'Analyse en cours. Vous pouvez utiliser les autres onglets en attendant (sauf le diagnostic).'
    Start-DupTask 'scan' $DupScanScript @([string]$Root, [int]$Cfg.DupMin, [string[]]@($Cfg.DupExcl)) {
        param($res, $err)
        $U.DupLoading.Visibility = 'Collapsed'; $U.DupScroll.Visibility = 'Visible'; $U.DupBar.Tag = ''
        if (-not $res -or -not ($res.PSObject.Properties.Name -contains 'Unused')) {
            Render-DupIntro
            $U.DupSub.Text = 'L''analyse a échoué : ' + $(if ($err) { $err } else { 'raison inconnue' })
            return
        }
        $script:DupRes = $res; $script:DupWhen = Get-Date; $script:DupMinUsed = $Cfg.DupMin
        Render-Dup
        $U.DupScroll.ScrollToTop()
    }
}
$U.BtnDupStop.Add_Click({ $DupSync.Cancel = $true; $U.BtnDupStop.IsEnabled = $false; $U.BtnDupStop.Content = 'Arrêt en cours…' })
$U.BtnDupScan.Add_Click({ Start-DupScan })

function Get-DupFileItems { return @(@($script:DupRes.Unused) + @($script:DupRes.Left) + @($script:DupRes.Dups) | Where-Object { $_ }) }
function Get-DupSelected { return @(Get-DupFileItems | Where-Object { $_.Check -and $_.Check.IsChecked -and $_.Etat -ne 'ok' }) }
function Update-DupSelection {
    if (-not $script:DupRes) { return }
    $sel = @(Get-DupSelected)
    $size = [double](($sel | Measure-Object Size -Sum).Sum)
    $U.BtnDupClean.Content = $(if ($sel.Count) { "Mettre à la Corbeille ($($sel.Count)  ·  $(Format-DupSize $size))" } else { 'Mettre à la Corbeille' })
    $U.BtnDupClean.IsEnabled = ($sel.Count -gt 0 -and -not $script:DupTask); $U.BtnDupKill.IsEnabled = $U.BtnDupClean.IsEnabled
}

# Résultats
function Render-Dup {
    $off = $U.DupScroll.VerticalOffset
    $P = $U.DupPanel; $P.Children.Clear(); $script:DupRowButtons.Clear(); $script:DupAnchors = @{}
    $r = $script:DupRes
    $U.BtnDupScan.Visibility = 'Visible'; $U.BtnDupClean.Visibility = 'Visible'; $U.BtnDupKill.Visibility = 'Visible'
    $lists = @{ Unused = @($r.Unused); Left = @($r.Left); Dups = @($r.Dups); Soft = @($r.Soft) }
    $left = @(Get-DupFileItems | Where-Object { $_.Etat -ne 'ok' })
    $tot = [double](($left | Measure-Object Size -Sum).Sum)
    $U.DupSub.Text = "Analyse du $($script:DupWhen.ToString('dd/MM/yyyy à HH:mm'))  ·  $($r.Files) fichiers de plus de $(if ($script:DupMinUsed) { $script:DupMinUsed } else { 1 }) Mo examinés  ·  jusqu'à $(Format-DupSize $tot) récupérables. Cochez ce que vous voulez enlever, puis choisissez : Corbeille ou suppression définitive."
    if ($r.Partial) { $w = Text '⚠  Analyse arrêtée avant la fin : les résultats ci-dessous sont incomplets.' 13 '#FBBF24' 'SemiBold'; $w.Margin = '0,0,0,10'; [void]$P.Children.Add($w) }
    # Résumé : une tuile par catégorie (un clic y emmène)
    $ug = New-Object System.Windows.Controls.Primitives.UniformGrid; $ug.Columns = 4; $ug.Margin = '0,0,-8,6'
    foreach ($c in $DupCats) {
        $its = @($lists[$c.Key] | Where-Object { $_ })
        if ($c.Key -eq 'Soft') { $cnt = $its.Count; $lbl = $(if ($cnt -le 1) { 'catégorie en double' } else { 'catégories en double' }); $sz = '' }
        else { $live = @($its | Where-Object { $_.Etat -ne 'ok' }); $cnt = $live.Count; $lbl = $(if ($cnt -le 1) { 'élément' } else { 'éléments' }); $sz = Format-DupSize ([double](($live | Measure-Object Size -Sum).Sum)) }
        $b = New-Card; $b.Margin = '0,0,8,8'; $b.Padding = '12,10'; $b.Cursor = [System.Windows.Input.Cursors]::Hand; $b.Tag = $c.Key
        $sp = New-Object System.Windows.Controls.StackPanel
        $hd = New-Object System.Windows.Controls.StackPanel; $hd.Orientation = 'Horizontal'
        $gl = New-DupGlyph $c.Icon '#F0F4F2' 16; $gl.Margin = '0,0,8,0'; [void]$hd.Children.Add($gl)
        [void]$hd.Children.Add((Text ([string]$cnt) 20 '#EBEBEC' 'SemiBold'))
        [void]$sp.Children.Add($hd)
        $t = Text $c.Title 12 '#B2B2B7'; $t.Margin = '0,2,0,0'; [void]$sp.Children.Add($t)
        $z = Text $(if ($cnt -eq 0) { 'rien trouvé' } elseif ($sz) { "$lbl  ·  $sz" } else { $lbl }) 12 $(if ($cnt -eq 0) { '#A3A3A8' } else { '#F0F4F2' }) 'SemiBold'; $z.Margin = '0,2,0,0'; [void]$sp.Children.Add($z)
        $b.Child = $sp
        $b.Add_MouseLeftButtonUp({ param($s, $e) $a = $script:DupAnchors[[string]$s.Tag]; if ($a) { try { $y = $a.TransformToAncestor($U.DupPanel).Transform((New-Object System.Windows.Point 0, 0)).Y; $U.DupScroll.ScrollToVerticalOffset($y) } catch {} } })
        [void]$ug.Children.Add($b)
    }
    [void]$P.Children.Add($ug)
    if (-not $r.Usage) { $n = Text 'Sans droits administrateur, la date de dernière utilisation des logiciels n''est pas connue : la recommandation se base seulement sur leur qualité.' 12.5 '#A3A3A8'; $n.Margin = '0,0,0,8'; [void]$P.Children.Add($n) }
    foreach ($c in $DupCats) {
        if ($c.Key -eq 'Soft') { Add-DupSoftSection $P $c @($lists.Soft | Where-Object { $_ }) } else { Add-DupFileSection $P $c @($lists[$c.Key] | Where-Object { $_ }) }
    }
    Update-DupSelection
    if ($script:DupTask) { foreach ($bt in @($script:DupRowButtons)) { $bt.IsEnabled = $false } }
    $U.DupScroll.UpdateLayout(); $U.DupScroll.ScrollToVerticalOffset($off)
}
function New-DupSectionHeader($P, $c, [string]$extra, [bool]$withTools) {
    $hd = New-Object System.Windows.Controls.DockPanel; $hd.Margin = '0,16,0,4'; $hd.LastChildFill = $true
    if ($withTools) {
        $tools = New-Object System.Windows.Controls.StackPanel; $tools.Orientation = 'Horizontal'
        [System.Windows.Controls.DockPanel]::SetDock($tools, 'Right')
        [void]$tools.Children.Add((New-DupButton 'Cocher les risques faibles' $c.Key { param($s, $e) foreach ($it in @($script:DupRes.([string]$s.Tag))) { if ($it.Check -and $it.Check.IsEnabled) { $it.Check.IsChecked = ($it.Risk -eq 'Faible') } }; Update-DupSelection }))
        [void]$tools.Children.Add((New-DupButton 'Tout décocher' $c.Key { param($s, $e) foreach ($it in @($script:DupRes.([string]$s.Tag))) { if ($it.Check) { $it.Check.IsChecked = $false } }; Update-DupSelection }))
        [void]$hd.Children.Add($tools)
    }
    $tl = New-Object System.Windows.Controls.StackPanel; $tl.Orientation = 'Horizontal'; $tl.VerticalAlignment = 'Center'
    $gl = New-DupGlyph $c.Icon '#F0F4F2' 17; $gl.Margin = '0,0,10,0'; [void]$tl.Children.Add($gl)
    [void]$tl.Children.Add((Text $c.Title 16 '#F0F4F2' 'SemiBold'))
    if ($extra) { $x = Text ('   ' + $extra) 13 '#A3A3A8'; $x.VerticalAlignment = 'Center'; [void]$tl.Children.Add($x) }
    [void]$hd.Children.Add($tl)
    [void]$P.Children.Add($hd)
    $script:DupAnchors[$c.Key] = $hd
    $d = Text ($c.Desc.Replace('(1 Mo et plus)', "($($Cfg.DupMin) Mo et plus)").Replace('(50 Mo et plus)', "($([math]::Max(50, $Cfg.DupMin)) Mo et plus)")) 12.5 '#A3A3A8'; $d.Margin = '0,0,0,8'; [void]$P.Children.Add($d)
}
function Add-DupFileSection($P, $c, $items) {
    $live = @($items | Where-Object { $_.Etat -ne 'ok' })
    $extra = $(if ($items.Count) { "$($live.Count)  ·  $(Format-DupSize ([double](($live | Measure-Object Size -Sum).Sum)))" } else { '' })
    New-DupSectionHeader $P $c $extra ($items.Count -gt 0)
    if (-not $items.Count) {
        $ok = New-Card '#21312B' '#2E8F72'; $ok.Padding = '14,10'
        $ok.Child = (Text '✓  Rien trouvé ici.' 13.5 '#CDEFE2' 'SemiBold')
        [void]$P.Children.Add($ok); return
    }
    $max = 200
    $sorted = @($items | Sort-Object @{ e = { $_.Etat -eq 'ok' } }, @{ e = { $_.Size }; Descending = $true })
    foreach ($it in ($sorted | Select-Object -First $max)) { [void]$P.Children.Add((New-DupRow $it)) }
    if ($sorted.Count -gt $max) {
        $m = Text "… et $($sorted.Count - $max) autre(s), plus petits. Relancez l'analyse après un premier nettoyage pour les voir." 12.5 '#A3A3A8'; $m.Margin = '0,2,0,6'; [void]$P.Children.Add($m)
    }
}
# Petit logo à côté d'un nom : ouvre directement le dossier, ou l'endroit où se trouve le fichier
function New-DupGo([string]$path, [bool]$dir) {
    $bt = New-Object System.Windows.Controls.Button
    $bt.Style = $Win.FindResource('Ghost'); $bt.MinHeight = 24; $bt.Height = 24; $bt.Width = 28; $bt.Padding = '0'; $bt.Margin = '0,0,10,0'; $bt.VerticalAlignment = 'Center'
    $bt.Content = (New-DupGlyph 0xE838 '#B5CEC5' 14)
    $bt.ToolTip = $(if ($dir) { 'Ouvrir ce dossier' } else { 'Voir ce fichier dans son dossier' })
    [System.Windows.Automation.AutomationProperties]::SetName($bt, "$($bt.ToolTip) : $([IO.Path]::GetFileName($path))")
    $bt.Tag = $path; $bt.Add_Click({ param($s, $e) Open-DupLocation ([string]$s.Tag) })
    return $bt
}
function New-DupRow($it) {
    $b = New-Object System.Windows.Controls.Border
    $b.CornerRadius = 14; $b.Background = (Fill $(if ($it.Etat -eq 'ok') { '#232325' } else { '#29292C' })); $b.BorderBrush = (Brush '#545458'); $b.BorderThickness = 1
    $b.Padding = '12,9'; $b.Margin = '0,0,0,6'
    $g = New-Object System.Windows.Controls.Grid
    foreach ($w in 'Auto', '*', 'Auto') { $cd = New-Object System.Windows.Controls.ColumnDefinition; $cd.Width = $w; [void]$g.ColumnDefinitions.Add($cd) }
    $cb = New-Object System.Windows.Controls.CheckBox
    $cb.VerticalAlignment = 'Center'; $cb.Margin = '0,0,12,0'
    if ($null -eq $it.Check) { $cb.IsChecked = ($it.Risk -eq 'Faible') } else { $cb.IsChecked = $it.Check.IsChecked }
    if ($it.Etat -eq 'ok') { $cb.IsChecked = $false; $cb.IsEnabled = $false }
    $cb.Add_Click({ Update-DupSelection })
    $it.Check = $cb
    $sp = New-Object System.Windows.Controls.StackPanel
    $hd = New-Object System.Windows.Controls.WrapPanel
    if ($it.Etat -ne 'ok') { $bd = New-DupBadge $it.Risk; if ($bd) { [void]$hd.Children.Add($bd) } }
    $nm = Text ([IO.Path]::GetFileName($it.Path)) 13.5 $(if ($it.Etat -eq 'ok') { '#8C8C91' } else { '#EBEBEC' }) 'SemiBold'; $nm.MaxWidth = 560; $nm.Margin = '0,0,8,0'; $nm.VerticalAlignment = 'Center'
    [void]$hd.Children.Add($nm)
    if ($it.Etat -ne 'ok') { [void]$hd.Children.Add((New-DupGo $it.Path ($it.Kind -eq 'dir'))) }
    if ($it.Size -gt 0) { $sz = Text (Format-DupSize $it.Size) 13 '#F0F4F2' 'SemiBold'; $sz.VerticalAlignment = 'Center'; [void]$hd.Children.Add($sz) }
    [void]$sp.Children.Add($hd)
    $pt = Text $it.Path 12 '#A3A3A8'; $pt.TextWrapping = 'NoWrap'; $pt.TextTrimming = 'CharacterEllipsis'; $pt.ToolTip = $it.Path; $pt.Margin = '0,3,0,0'
    [void]$sp.Children.Add($pt)
    $info = [string]$it.Why
    if ($it.Date -and $it.Kind -ne 'lnk') { $info += '   ·   dernier usage le ' + ([datetime]$it.Date).ToString('dd/MM/yyyy') }
    $wt = Text $info 12.5 '#CBCBD0'; $wt.Margin = '0,3,0,0'; [void]$sp.Children.Add($wt)
    if ($it.Keep) { $kp = Text ('Copie gardée : ' + $it.Keep) 12 '#CDEFE2'; $kp.TextWrapping = 'NoWrap'; $kp.TextTrimming = 'CharacterEllipsis'; $kp.ToolTip = $it.Keep; $kp.VerticalAlignment = 'Center'
        $kd = New-Object System.Windows.Controls.DockPanel; $kd.Margin = '0,4,0,0'; $kd.LastChildFill = $true
        $kg = New-DupGo $it.Keep $false; $kg.Margin = '0,0,8,0'; [void]$kd.Children.Add($kg); [void]$kd.Children.Add($kp); [void]$sp.Children.Add($kd) }
    if ($it.Msg) { $m = Text $it.Msg 12.5 '#F87171' 'SemiBold'; $m.Margin = '0,4,0,0'; [void]$sp.Children.Add($m) }
    $right = New-Object System.Windows.Controls.StackPanel; $right.Orientation = 'Horizontal'; $right.VerticalAlignment = 'Center'
    if ($it.Etat -eq 'ok') { [void]$right.Children.Add((New-UpdBadge $(if ($it.Kill) { '✓ SUPPRIMÉ' } else { '✓ À LA CORBEILLE' }) '#CDEFE2' '#273C35')) }
    [System.Windows.Controls.Grid]::SetColumn($sp, 1); [System.Windows.Controls.Grid]::SetColumn($right, 2)
    [void]$g.Children.Add($cb); [void]$g.Children.Add($sp); [void]$g.Children.Add($right)
    $b.Child = $g
    return $b
}
function Open-DupLocation([string]$p) {
    if (Test-Path -LiteralPath $p -PathType Container) { Start-Process explorer.exe -ArgumentList ('"' + $p + '"') }
    elseif (Test-Path -LiteralPath $p) { Start-Process explorer.exe -ArgumentList ('/select,"' + $p + '"') }
    else { [void](Show-Message "Cet élément n'existe plus :`n$p" 'Information') }
}
function Add-DupSoftSection($P, $c, $groups) {
    New-DupSectionHeader $P $c $(if ($groups.Count) { [string]$groups.Count + ' catégorie(s)' } else { '' }) $false
    if (-not $groups.Count) {
        $ok = New-Card '#21312B' '#2E8F72'; $ok.Padding = '14,10'
        $ok.Child = (Text '✓  Aucun logiciel en double : chaque logiciel installé a son propre rôle.' 13.5 '#CDEFE2' 'SemiBold')
        [void]$P.Children.Add($ok); return
    }
    foreach ($grp in $groups) {
        $card = New-Card; $card.Padding = '16,12'
        $sp = New-Object System.Windows.Controls.StackPanel
        [void]$sp.Children.Add((Text "$($grp.Cat) : $(@($grp.Items).Count) logiciels font le même travail" 14.5 '#EBEBEC' 'SemiBold'))
        $w = Text $grp.Why 12.5 '#A3A3A8'; $w.Margin = '0,2,0,8'; [void]$sp.Children.Add($w)
        foreach ($a in @($grp.Items)) {
            $row = New-Object System.Windows.Controls.Border
            $row.BorderBrush = (Brush '#2D2D2F'); $row.BorderThickness = '0,1,0,0'; $row.Padding = '0,8,0,4'
            $g = New-Object System.Windows.Controls.Grid
            foreach ($wd in '*', 'Auto') { $cd = New-Object System.Windows.Controls.ColumnDefinition; $cd.Width = $wd; [void]$g.ColumnDefinitions.Add($cd) }
            $l = New-Object System.Windows.Controls.StackPanel
            $hd = New-Object System.Windows.Controls.WrapPanel
            if ($a.Keep) { [void]$hd.Children.Add((New-UpdBadge 'À GARDER' '#FFFFFF' '#3ADDA7')) }
            elseif ($a.Etat -ne 'ok') { $bd = New-DupBadge $a.Risk; if ($bd) { [void]$hd.Children.Add($bd) } }
            $nm = Text $a.Name 13.5 $(if ($a.Etat -eq 'ok') { '#8C8C91' } else { '#EBEBEC' }) 'SemiBold'; $nm.Margin = '0,0,8,0'; [void]$hd.Children.Add($nm)
            if ($a.Version) { $v = Text $a.Version 12 '#8C8C91'; $v.VerticalAlignment = 'Center'; [void]$hd.Children.Add($v) }
            [void]$l.Children.Add($hd)
            $use = $(if ($a.LastUse) { if ($a.Days -le 0) { 'utilisé aujourd''hui' } elseif ($a.Days -eq 1) { 'utilisé hier' } else { "utilisé il y a $($a.Days) jours" } } elseif ($script:DupRes.Usage) { 'pas utilisé récemment' } else { '' })
            $nt = Text ($a.Note + $(if ($use) { '   ·   ' + $use } else { '' })) 12.5 $(if ($a.Keep) { '#CDEFE2' } else { '#CBCBD0' }); $nt.Margin = '0,3,0,0'
            [void]$l.Children.Add($nt)
            if ($a.Msg) { $m = Text $a.Msg 12.5 '#F87171' 'SemiBold'; $m.Margin = '0,3,0,0'; [void]$l.Children.Add($m) }
            $right = $null
            if ($a.Etat -eq 'ok') { $right = New-UpdBadge '✓ DÉSINSTALLÉ' '#CDEFE2' '#273C35' }
            elseif (-not $a.Keep) { $right = New-DupButton $(if ($a.Un -eq 'appx') { 'Ouvrir les Paramètres' } else { 'Désinstaller' }) $a { param($s, $e) Start-DupUninstall $s.Tag } }
            [System.Windows.Controls.Grid]::SetColumn($l, 0); [void]$g.Children.Add($l)
            if ($right) { $right.VerticalAlignment = 'Center'; [System.Windows.Controls.Grid]::SetColumn($right, 1); [void]$g.Children.Add($right) }
            $row.Child = $g; [void]$sp.Children.Add($row)
        }
        $card.Child = $sp; [void]$P.Children.Add($card)
    }
}

# Actions
$U.BtnDupClean.Add_Click({ Start-DupClean $false })
$U.BtnDupKill.Add_Click({ Start-DupClean $true })
function Start-DupClean([bool]$kill) {
    $sel = @(Get-DupSelected); if (-not $sel.Count) { return }
    $size = [double](($sel | Measure-Object Size -Sum).Sum)
    $hi = @($sel | Where-Object { $_.Risk -eq 'Élevé' }).Count; $mid = @($sel | Where-Object { $_.Risk -eq 'Moyen' }).Count
    $q = $(if ($kill) { "Supprimer définitivement $($sel.Count) élément(s) ?`n`nPlace libérée immédiatement : $(Format-DupSize $size).`n`n⚠  Rien ne passe par la Corbeille : aucun retour en arrière possible." } else { "Mettre $($sel.Count) élément(s) à la Corbeille ?`n`nPlace libérée quand vous viderez la Corbeille : $(Format-DupSize $size)." })
    if ($hi) { $q += "`n`n⚠  Dont $hi à risque élevé (fichiers personnels ou sauvegardes) : vérifiez-les avant." }
    elseif ($mid) { $q += "`n`nDont $mid à risque moyen : vérifiez que vous n'en avez plus besoin." }
    if (-not $kill) { $q += "`n`nVous pourrez tout récupérer tant que la Corbeille n'est pas vidée. Pour un très gros fichier, Windows peut proposer de le supprimer définitivement : répondez Non pour le garder." }
    if ((Show-Message $q $(if ($hi -or $kill) { 'Warning' } else { 'Question' }) 'YesNo' $(if ($kill) { 'Supprimer définitivement' } else { 'Mettre à la Corbeille' }) 'Annuler' -Danger:$kill) -ne 'Yes') { return }
    $script:DupKill = $kill
    $plain = @($sel | ForEach-Object { [pscustomobject]@{ Path = $_.Path; Kind = $_.Kind; Size = $_.Size; Keep = [string]$_.Keep } })
    Start-DupTask 'clean' $DupCleanScript @($plain, $kill) {
        param($res, $err)
        $ok = 0; $ko = 0; $freed = 0.0
        $byPath = @{}; foreach ($it in Get-DupFileItems) { $byPath[$it.Path] = $it }
        foreach ($x in @($res.Items)) {
            $it = $byPath[$x.Path]; if (-not $it) { continue }
            if ($x.Ok) { $it.Etat = 'ok'; $it.Msg = ''; $it | Add-Member Kill $script:DupKill -Force; $ok++; $freed += $it.Size } else { $it.Msg = 'Pas enlevé : ' + $x.Err; $ko++ }
        }
        Render-Dup
        if ($err -and -not $res) { [void](Show-Message ('Le nettoyage a échoué : ' + $err) 'Error'); return }
        $msg = "$ok élément(s) $(if ($script:DupKill) { 'supprimé(s) définitivement' } else { 'à la Corbeille' }) ($(Format-DupSize $freed))."
        if ($ko) { $msg += "`n`nPas enlevé : $ko élément(s) (fichier ouvert, ou annulé). La raison est indiquée sur chacun." }
        [void](Show-Message $msg $(if ($ko) { 'Warning' } else { 'Information' }))
    }
}
function Start-DupUninstall($a) {
    if ($a.Un -eq 'appx') {
        Start-Process 'ms-settings:appsfeatures'
        [void](Show-Message "Dans les Paramètres qui viennent de s'ouvrir, cherchez « $($a.Short) », cliquez sur les trois points puis sur Désinstaller." 'Information')
        return
    }
    $q = "Désinstaller « $($a.Name) » ?`n`nSon désinstalleur va s'ouvrir : suis ses étapes. $($a.KeepName) reste installé et fait le même travail."
    if ((Show-Message $q 'Question' 'YesNo' 'Désinstaller' 'Annuler') -ne 'Yes') { return }
    $script:DupUninstalling = $a
    Start-DupTask 'uninstall' $DupUninstallScript @([string]$a.Un, [string]$a.Key) {
        param($res, $err)
        $a = $script:DupUninstalling; $script:DupUninstalling = $null
        if ($res -and $res.Gone) { $a.Etat = 'ok'; $a.Msg = '' }
        elseif ($res -and $res.Missing) { $a.Msg = 'Son désinstalleur n''existe plus : allez dans l''onglet Applications et cliquez sur « Désinstaller proprement », il vous proposera d''effacer ses traces.' }
        elseif ($err) { $a.Msg = 'Impossible de lancer le désinstalleur : ' + $err }
        else { $a.Msg = 'Toujours installé : la désinstallation a été annulée ou n''est pas terminée.' }
        Render-Dup
    }
}

# =====================================================================
#  Applications : désinstallation propre (désinstalleur + restes) et tâches planifiées (activer / désactiver)
# =====================================================================
$AppsSync = [hashtable]::Synchronized(@{ Status = '' })

# Code commun aux scripts de fond : personne connectée, noms simplifiés
$AppsCommon = @'
$ErrorActionPreference = 'SilentlyContinue'
$Prof = $env:USERPROFILE; $HK = 'HKCU:'
try {
    $mySes = (Get-Process -Id $PID).SessionId
    $ex = Get-CimInstance Win32_Process -Filter "Name='explorer.exe'" | Where-Object { $_.SessionId -eq $mySes } | Select-Object -First 1
    if ($ex) {
        $sid = [string](Invoke-CimMethod -InputObject $ex -MethodName GetOwnerSid).Sid
        if ($sid -and $sid -ne [Security.Principal.WindowsIdentity]::GetCurrent().User.Value -and (Test-Path -LiteralPath "Registry::HKEY_USERS\$sid")) {
            $pp = (Get-ItemProperty -LiteralPath "HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\ProfileList\$sid").ProfileImagePath
            if ($pp -and (Test-Path -LiteralPath $pp)) { $Prof = $pp; $HK = "Registry::HKEY_USERS\$sid" }
        }
    }
} catch {}
$AppData = Join-Path $Prof 'AppData\Roaming'; $Local = Join-Path $Prof 'AppData\Local'; $LocalLow = Join-Path $Prof 'AppData\LocalLow'
function UFolder([string]$id, [string]$def) {
    try { $v = [string](Get-Item -LiteralPath "$HK\Software\Microsoft\Windows\CurrentVersion\Explorer\User Shell Folders").GetValue($id, '', 'DoNotExpandEnvironmentNames'); if ($v) { return ($v -replace '(?i)%USERPROFILE%', $Prof).TrimEnd('\') } } catch {}
    return (Join-Path $Prof $def)
}
function Norm([string]$s) { return ($s.ToLowerInvariant() -replace '[^a-z0-9]', '') }
$UninstallRoots = @('HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall', 'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall', "$HK\Software\Microsoft\Windows\CurrentVersion\Uninstall")
function Get-Installed {
    $list = New-Object Collections.ArrayList
    foreach ($k in $UninstallRoots) {
        foreach ($sk in @(Get-ChildItem -LiteralPath $k)) {
            $p = Get-ItemProperty -LiteralPath $sk.PSPath
            if (-not $p.DisplayName -or $p.SystemComponent -eq 1 -or $p.ParentKeyName -or [string]$p.ReleaseType -match 'Update|Hotfix') { continue }
            [void]$list.Add([pscustomobject]@{ Name = ([string]$p.DisplayName).Trim(); Publisher = ([string]$p.Publisher).Trim(); Version = [string]$p.DisplayVersion; Un = [string]$p.UninstallString
                Loc = ([string]$p.InstallLocation).Trim('"', ' ', '\'); Icon = [string]$p.DisplayIcon; Date = [string]$p.InstallDate; SizeKb = [double]$p.EstimatedSize; Key = [string]$sk.PSPath
                Scope = $(if ($k -like 'HKLM*') { 'Ordinateur' } else { 'Utilisateur' }) })
        }
    }
    return $list
}
# Chemin du programme dans une ligne de commande (« "C:\…\a.exe" -x », « C:\…\a.exe,0 »…)
function Get-ExePath([string]$cmd) {
    if (-not $cmd) { return '' }
    $c = [Environment]::ExpandEnvironmentVariables($cmd.Trim())
    if ($c -match '^"([^"]+)"') { return $Matches[1] }
    if ($c -match '^(.+?\.(exe|ico|dll|bat|cmd))\b') { return $Matches[1] }
    return ($c -split ',')[0]
}
'@

# Liste des logiciels installés (avec leur icône)
$AppsListScript = @'
$S.Status = 'Lecture des logiciels installés…'
Add-Type -AssemblyName System.Drawing
$seen = @{}; $out = New-Object Collections.ArrayList
$compRx = '(?i)redistributable|runtime|\.net (framework|desktop|host)|windows (sdk|software development)|webview2|directx|visual c\+\+|vc_?redist|microsoft update health|kits? de|desktop runtime|driver|pilote|chipset|firmware'
foreach ($a in (Get-Installed | Sort-Object Name)) {
    if (-not $a.Un) { continue }
    $id = (Norm $a.Name) + '|' + $a.Version; if ($seen.ContainsKey($id)) { continue }; $seen[$id] = 1
    $png = $null
    try {
        $ip = Get-ExePath $a.Icon
        if (-not $ip -or -not (Test-Path -LiteralPath $ip)) { $ip = Get-ExePath $a.Un; if ($ip -match '(?i)msiexec') { $ip = '' } }
        if ($ip -and (Test-Path -LiteralPath $ip)) {
            $ico = $(if ($ip -match '(?i)\.ico$') { New-Object System.Drawing.Icon($ip, 32, 32) } else { [System.Drawing.Icon]::ExtractAssociatedIcon($ip) })
            if ($ico) { $bmp = $ico.ToBitmap(); $ms = New-Object IO.MemoryStream; $bmp.Save($ms, [System.Drawing.Imaging.ImageFormat]::Png); $png = $ms.ToArray(); $ms.Dispose(); $bmp.Dispose(); $ico.Dispose() }
        }
    } catch {}
    $date = $null; if ($a.Date -match '^\d{8}$') { try { $date = [datetime]::ParseExact($a.Date, 'yyyyMMdd', $null) } catch {} }
    [void]$out.Add([pscustomobject]@{ Name = $a.Name; Publisher = $a.Publisher; Version = $a.Version; Un = $a.Un; Loc = $a.Loc; IconPath = $a.Icon; Key = $a.Key; Scope = $a.Scope
        Size = $a.SizeKb * 1KB; Date = $date; Png = $png; Comp = ($a.Name -match $compRx); Etat = ''; Msg = '' })
}
[pscustomobject]@{ Apps = $out }
'@

# Désinstallation propre : point de restauration, désinstalleur du logiciel, puis recherche de TOUT ce qui reste
$AppsUninstallScript = @'
param($app)
$res = [pscustomobject]@{ Gone = $false; Restore = ''; Left = (New-Object Collections.ArrayList); Err = ''; Missing = $false; Forced = [bool]$app.Force }
# --- 1. Ce qu'on sait du logiciel AVANT de le désinstaller (après, ces informations disparaissent)
$exeIcon = Get-ExePath $app.IconPath; $exeUn = Get-ExePath $app.Un
$dir = ''
foreach ($cand in @($app.Loc, $(if ($exeIcon -and $exeIcon -notmatch '(?i)\\(system32|syswow64|installer)\\') { Split-Path -Parent $exeIcon }), $(if ($exeUn -and $exeUn -notmatch '(?i)msiexec|\\(system32|syswow64|installer|package cache)\\') { Split-Path -Parent $exeUn }))) {
    if ($cand -and $cand.Length -gt 3 -and (Test-Path -LiteralPath $cand -PathType Container)) { $dir = $cand.TrimEnd('\'); break }
}
if ($dir -and (Split-Path -Leaf $dir) -match '^(?i)(bin|x64|x86|app|application|program)$') { $dir = Split-Path -Parent $dir }
$roots = @($env:ProgramFiles, ${env:ProgramFiles(x86)}, $env:ProgramData, $AppData, $Local, $LocalLow, (Join-Path $Local 'Programs'), $env:windir, $Prof) | Where-Object { $_ } | ForEach-Object { $_.TrimEnd('\') }
# Jamais un disque entier, un dossier de Windows, un dossier commun ou un dossier personnel (un petit programme peut être rangé dans Téléchargements)
$never = @($roots) + @($env:CommonProgramFiles, ${env:CommonProgramFiles(x86)}, $env:PUBLIC, (Join-Path $Local 'Temp'), (Join-Path $Prof 'OneDrive'), (UFolder 'Desktop' 'Desktop'), (UFolder 'Personal' 'Documents'), (UFolder '{374DE290-123F-4565-9164-39C4925E467B}' 'Downloads'), (UFolder 'My Pictures' 'Pictures'), (UFolder 'My Video' 'Videos'), (UFolder 'My Music' 'Music') | Where-Object { $_ } | ForEach-Object { $_.TrimEnd('\') })
if ($dir -and ($dir.Length -le 3 -or $never -contains $dir -or $dir.StartsWith("$env:windir\", 'OrdinalIgnoreCase') -or @($never | Where-Object { $_.StartsWith("$dir\", [StringComparison]::OrdinalIgnoreCase) }).Count)) { $dir = '' }
$clean = $app.Name -replace '\(.*?\)', ' ' -replace '(?i)\b(x64|x86|64-?bits?|32-?bits?|version|v?\d+(\.\d+)+|\d{4}|en-us|fr-fr|french|english|français)\b', ' '
$fullN = Norm $clean
$pubWords = @(($app.Publisher -split '[^A-Za-z0-9]+') | Where-Object { $_.Length -ge 2 } | ForEach-Object { $_.ToLowerInvariant() })
$prodN = Norm ((($clean -split '\s+') | Where-Object { $_ -and $pubWords -notcontains $_.ToLowerInvariant() }) -join '')
if ($prodN.Length -lt 4) { $prodN = $fullN }
$pubN = Norm $app.Publisher; $pubW = $(if ($pubWords.Count) { $pubWords[0] } else { '' })
$shared = '^(?i)(microsoft.*|windows.*|common ?files|packages|programs|temp|nvidia.*|intel|amd|realtek|google|apple|mozilla|adobe|oracle|java|classes|clients|policies|wow6432node|registeredapplications|odbc|\..*)$'
function Is-Match([string]$n) {
    $d = Norm $n; if ($d.Length -lt 3) { return $false }
    return ($d -eq $fullN -or $d -eq $prodN -or ($prodN.Length -ge 5 -and $d.StartsWith($prodN) -and $d.Length -le $prodN.Length + 6))
}
function Is-Pub([string]$n) { $d = Norm $n; return ($d.Length -ge 3 -and ($d -eq $pubN -or ($pubW.Length -ge 3 -and $d -eq $pubW))) }
# Le désinstalleur existe-t-il encore ? Sinon Windows répond « fichier introuvable » : on propose d'effacer les traces
$un = [Environment]::ExpandEnvironmentVariables([string]$app.Un).Trim(); $exe = ''; $arg = ''
if ($un -match '(?i)msiexec(\.exe)?\s+/[ix]\s*(\{[0-9A-F\-]+\})') { $exe = 'msiexec.exe'; $arg = "/x $($Matches[2])" }
elseif ($un -match '^\s*"([^"]+)"\s*(.*)$') { $exe = $Matches[1]; $arg = $Matches[2] }
else { $ix = $un.ToLower().IndexOf('.exe'); if ($ix -gt 0) { $exe = $un.Substring(0, $ix + 4).Trim(); $arg = $un.Substring($ix + 4).Trim() } else { $exe = $un } }
if (-not $app.Force) {
    $found = $(if ($exe -match '\\') { Test-Path -LiteralPath $exe -PathType Leaf } else { [bool](Get-Command $exe -CommandType Application -ErrorAction SilentlyContinue) })
    if (-not $found) { $res.Missing = $true; $res.Err = $exe; return $res }
}

# --- 2. Point de restauration (Windows en accepte un toutes les 24 h)
$S.Status = 'Création d''un point de restauration…'
try { Checkpoint-Computer -Description ("Avant la désinstallation de " + $app.Name) -RestorePointType APPLICATION_UNINSTALL -ErrorAction Stop; $res.Restore = 'ok' } catch { $res.Restore = $_.Exception.Message }

# --- 3. Le désinstalleur du logiciel (on attend qu'il ait vraiment fini)
if (-not $app.Force) {
    $S.Status = 'Désinstallation : suivez les étapes dans la fenêtre du logiciel…'
    $t0 = Get-Date
    try {
        if ($arg) { $p = Start-Process -FilePath $exe -ArgumentList $arg -PassThru -ErrorAction Stop } else { $p = Start-Process -FilePath $exe -PassThru -ErrorAction Stop }
    } catch { $res.Err = $_.Exception.Message; return $res }
    $sw = [Diagnostics.Stopwatch]::StartNew()
    while (-not $p.HasExited -and $sw.Elapsed.TotalMinutes -lt 30 -and (Test-Path -LiteralPath $app.Key)) { Start-Sleep -Milliseconds 800 }
    $sw = [Diagnostics.Stopwatch]::StartNew()
    while ((Test-Path -LiteralPath $app.Key) -and $sw.Elapsed.TotalMinutes -lt 20) {
        $busy = @(Get-Process | Where-Object { try { $_.StartTime -ge $t0 -and $_.ProcessName -match '(?i)(unins|uninst|^au_|^un_a|setup|install|msiexec)' } catch { $false } }).Count
        if (-not $busy) { break }
        Start-Sleep -Milliseconds 1000
    }
    Start-Sleep -Milliseconds 1500
    $res.Gone = -not (Test-Path -LiteralPath $app.Key)
    if (-not $res.Gone) { return $res }   # désinstallation annulée : on ne touche à rien
}

# --- 4. Ce qui reste
$S.Status = 'Recherche des restes du logiciel…'
$keepPaths = @(Get-Installed | Where-Object { $_.Key -ne $app.Key } | ForEach-Object { $_.Loc; $x = Get-ExePath $_.Icon; if ($x) { Split-Path -Parent $x } } | Where-Object { $_ -and $_.Length -gt 3 } | ForEach-Object { $_.TrimEnd('\') })
function Used-ByOther([string]$path) { foreach ($k in $keepPaths) { if ($k.StartsWith($path, 'OrdinalIgnoreCase') -or $path.StartsWith($k + '\', 'OrdinalIgnoreCase')) { return $true } }; return $false }
$added = New-Object 'Collections.Generic.HashSet[string]' ([StringComparer]::OrdinalIgnoreCase)
function Add-Left([string]$kind, [string]$path, [string]$risk, [string]$why, [string]$detail = '', [double]$size = 0) {
    if (-not $added.Add($kind + '|' + $path)) { return }
    [void]$res.Left.Add([pscustomobject]@{ Kind = $kind; Path = $path; Risk = $risk; Why = $why; Detail = $detail; Size = $size; Check = $null; Etat = ''; Msg = '' })
}
function Dir-Size([string]$p) { $s = 0.0; foreach ($f in @(Get-ChildItem -LiteralPath $p -Recurse -Force -File | Select-Object -First 50000)) { $s += $f.Length }; return $s }
function Add-Dir([string]$path, [string]$root) {
    if (Used-ByOther $path) { return }
    $isUser = $root -and ($root -eq $AppData -or $root -eq $Local -or $root -eq $LocalLow)
    $saves = @(Get-ChildItem -LiteralPath $path -Recurse -Directory -Force | Where-Object { $_.Name -match '(?i)^(saves?|saved ?games|savegames|sauvegardes?|profiles?)$' } | Select-Object -First 1).Count
    if ($saves) { Add-Left 'dir' $path 'Élevé' 'Données du logiciel avec des sauvegardes ou des profils : regardez avant' '' (Dir-Size $path) }
    elseif ($isUser) { Add-Left 'dir' $path 'Moyen' 'Réglages et données du logiciel (préférences, cache, comptes)' '' (Dir-Size $path) }
    else { Add-Left 'dir' $path 'Faible' 'Dossier du logiciel resté après la désinstallation' '' (Dir-Size $path) }
}
# Dossiers
if ($dir -and (Test-Path -LiteralPath $dir)) { Add-Dir $dir '' }
foreach ($r in $roots | Where-Object { $_ -ne $env:windir -and $_ -ne $Prof } | Select-Object -Unique) {
    if (-not (Test-Path -LiteralPath $r)) { continue }
    foreach ($d in @(Get-ChildItem -LiteralPath $r -Directory -Force)) {
        if ($d.Attributes -band [IO.FileAttributes]::ReparsePoint) { continue }
        if (Is-Match $d.Name) { if ($d.Name -notmatch $shared) { Add-Dir $d.FullName $r } }
        elseif (Is-Pub $d.Name) {
            $subs = @(Get-ChildItem -LiteralPath $d.FullName -Force); $hits = @($subs | Where-Object { $_.PSIsContainer -and (Is-Match $_.Name) })
            if ($hits.Count -and $hits.Count -eq $subs.Count -and $d.Name -notmatch $shared) { Add-Dir $d.FullName $r }
            else { foreach ($h in $hits) { Add-Dir $h.FullName $r } }
        }
    }
}
# Raccourcis cassés et dossiers du menu Démarrer
$sh = New-Object -ComObject WScript.Shell
$progs = @((UFolder 'Programs' 'AppData\Roaming\Microsoft\Windows\Start Menu\Programs'), [Environment]::GetFolderPath('CommonPrograms'))
foreach ($root in @($progs + @((UFolder 'Desktop' 'Desktop'), [Environment]::GetFolderPath('CommonDesktopDirectory'))) | Where-Object { $_ -and (Test-Path -LiteralPath $_) } | Select-Object -Unique) {
    $deep = $progs -contains $root
    $lnks = $(if ($deep) { @(Get-ChildItem -LiteralPath $root -Recurse -Filter *.lnk -File -Force) } else { @(Get-ChildItem -LiteralPath $root -Filter *.lnk -File -Force) })
    foreach ($f in $lnks) {
        $t = ''; try { $t = [string]$sh.CreateShortcut($f.FullName).TargetPath } catch {}
        if (-not $t -or (Test-Path -LiteralPath $t)) { continue }
        if (($dir -and $t.StartsWith("$dir\", 'OrdinalIgnoreCase')) -or (Is-Match $f.BaseName)) { Add-Left 'lnk' $f.FullName 'Faible' 'Raccourci vers le logiciel désinstallé' $t $f.Length }
    }
    if ($deep) {
        foreach ($d in @(Get-ChildItem -LiteralPath $root -Recurse -Directory -Force)) {
            if (-not (Is-Match $d.Name) -and -not (Is-Pub $d.Name)) { continue }
            $rest = @(Get-ChildItem -LiteralPath $d.FullName -Recurse -Force -File | Where-Object { $_.Name -ne 'desktop.ini' -and -not $added.Contains('lnk|' + $_.FullName) })
            if (-not $rest.Count) { Add-Left 'dir' $d.FullName 'Faible' 'Dossier du menu Démarrer du logiciel' }
        }
    }
}
# Registre
$regSkip = '^(?i)(microsoft|classes|clients|policies|wow6432node|registeredapplications|odbc|windows|intel|nvidia.*|google|mozilla|adobe|apple.*|description|setup|partner)$'
foreach ($rr in 'HKLM:\SOFTWARE', 'HKLM:\SOFTWARE\WOW6432Node', "$HK\Software") {
    foreach ($k in @(Get-ChildItem -LiteralPath $rr)) {
        $n = $k.PSChildName
        if (Is-Match $n) { if ($n -notmatch $regSkip) { Add-Left 'reg' ([string]$k.PSPath) 'Faible' 'Réglages du logiciel dans le registre (une copie de sauvegarde est faite avant)' $n } ; continue }
        if (-not (Is-Pub $n)) { continue }
        $subs = @(Get-ChildItem -LiteralPath $k.PSPath); $hits = @($subs | Where-Object { Is-Match $_.PSChildName })
        if ($hits.Count -and $hits.Count -eq $subs.Count -and $k.ValueCount -eq 0 -and $n -notmatch $regSkip) { Add-Left 'reg' ([string]$k.PSPath) 'Faible' 'Réglages de l''éditeur du logiciel dans le registre (copie de sauvegarde faite avant)' $n }
        else { foreach ($h in $hits) { Add-Left 'reg' ([string]$h.PSPath) 'Faible' 'Réglages du logiciel dans le registre (une copie de sauvegarde est faite avant)' "$n\$($h.PSChildName)" } }
    }
}
# Lancements au démarrage vers un programme qui n'existe plus
foreach ($rk in 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Run', 'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Run', "$HK\Software\Microsoft\Windows\CurrentVersion\Run") {
    try {
        foreach ($v in (Get-ItemProperty -LiteralPath $rk -ErrorAction Stop).PSObject.Properties) {
            if ($v.Name -like 'PS*') { continue }
            $x = Get-ExePath ([string]$v.Value)
            if ($x -and -not (Test-Path -LiteralPath $x) -and (($dir -and $x.StartsWith("$dir\", 'OrdinalIgnoreCase')) -or (Is-Match $v.Name))) { Add-Left 'run' ($rk + '|' + $v.Name) 'Faible' 'Lancement au démarrage d''un programme qui n''existe plus' ([string]$v.Value) }
        }
    } catch {}
}
# Tâches planifiées et services du logiciel
foreach ($t in @(Get-ScheduledTask)) {
    foreach ($a in @($t.Actions)) {
        $x = Get-ExePath ([string]$a.Execute)
        if (-not $x -or (Test-Path -LiteralPath $x)) { continue }
        if (($dir -and $x.StartsWith("$dir\", 'OrdinalIgnoreCase')) -or ($prodN.Length -ge 5 -and (Norm $t.TaskName).Contains($prodN))) { Add-Left 'task' ($t.TaskPath + $t.TaskName) 'Faible' 'Tâche planifiée du logiciel (une copie est faite avant)' $x; break }
    }
}
foreach ($svc in @(Get-CimInstance Win32_Service)) {
    $x = Get-ExePath ([string]$svc.PathName)
    if ($x -and -not (Test-Path -LiteralPath $x) -and $dir -and $x.StartsWith("$dir\", 'OrdinalIgnoreCase')) { Add-Left 'svc' ([string]$svc.Name) 'Moyen' 'Service du logiciel encore inscrit dans Windows (copie faite avant)' $x }
}
# Effacement des traces : la fiche du logiciel dans la liste de Windows (et dans Windows Installer)
if ($app.Force) {
    if (Test-Path -LiteralPath $app.Key) { Add-Left 'reg' ([string]$app.Key) 'Faible' 'Sa fiche dans la liste des logiciels installés de Windows (copie de sauvegarde faite avant)' ('Liste des logiciels : ' + $app.Name) }
    $gm = [regex]::Match([string]$app.Key, '\{([0-9A-Fa-f]{8})-([0-9A-Fa-f]{4})-([0-9A-Fa-f]{4})-([0-9A-Fa-f]{4})-([0-9A-Fa-f]{12})\}$')
    if ($gm.Success) {
        $rev = { param($s) -join $s.ToCharArray()[($s.Length - 1)..0] }
        $pair = { param($s) -join @(for ($q = 0; $q -lt $s.Length; $q += 2) { $s[$q + 1]; $s[$q] }) }
        $pk = ((& $rev $gm.Groups[1].Value) + (& $rev $gm.Groups[2].Value) + (& $rev $gm.Groups[3].Value) + (& $pair $gm.Groups[4].Value) + (& $pair $gm.Groups[5].Value)).ToUpper()
        foreach ($k in "HKLM:\SOFTWARE\Classes\Installer\Products\$pk", "HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Installer\UserData\S-1-5-18\Products\$pk", "$HK\Software\Microsoft\Installer\Products\$pk") {
            if (Test-Path -LiteralPath $k) { Add-Left 'reg' ([string](Get-Item -LiteralPath $k).PSPath) 'Faible' 'Son inscription dans Windows Installer (copie de sauvegarde faite avant)' ('Windows Installer : ' + $pk) }
        }
    }
}
$S.Status = 'Terminé'
$res
'@

# Suppression des restes cochés : fichiers à la Corbeille, registre / tâches / services sauvegardés avant
$AppsCleanScript = @'
param($items, [string]$backup, [bool]$kill)
$how = $(if ($kill) { 'DeletePermanently' } else { 'SendToRecycleBin' })
Add-Type -AssemblyName Microsoft.VisualBasic
New-Item -ItemType Directory -Force -Path $backup | Out-Null
function RegNative([string]$p) { $p = $p -replace '^Microsoft\.PowerShell\.Core\\Registry::', '' -replace '^Registry::', ''; return ($p -replace '^HKEY_LOCAL_MACHINE', 'HKLM' -replace '^HKEY_CURRENT_USER', 'HKCU' -replace '^HKEY_USERS', 'HKU' -replace '^HKLM:', 'HKLM' -replace '^HKCU:', 'HKCU') }
$out = New-Object Collections.ArrayList; $n = 0; $all = @($items).Count
foreach ($it in @($items)) {
    $n++; $S.Status = "Nettoyage des restes : $n / $all"
    $ok = $false; $err = ''
    try {
        switch ($it.Kind) {
            { $_ -in 'dir', 'lnk' } {
                $ui = $(if (-not $kill -and [double]$it.Size -ge 1GB) { 'AllDialogs' } else { 'OnlyErrorDialogs' })
                if ($it.Kind -eq 'dir') { if (Test-Path -LiteralPath $it.Path) { [Microsoft.VisualBasic.FileIO.FileSystem]::DeleteDirectory($it.Path, $ui, $how) } }
                else { if (Test-Path -LiteralPath $it.Path) { [Microsoft.VisualBasic.FileIO.FileSystem]::DeleteFile($it.Path, $ui, $how) } }
                $ok = -not (Test-Path -LiteralPath $it.Path)
            }
            'reg' {
                $f = Join-Path $backup ('Registre_' + $n + '.reg')
                & reg.exe export (RegNative $it.Path) $f /y | Out-Null
                if (-not (Test-Path -LiteralPath $f)) { throw 'la copie de sauvegarde a échoué : rien n''a été supprimé' }
                Remove-Item -LiteralPath $it.Path -Recurse -Force -ErrorAction Stop
                $ok = -not (Test-Path -LiteralPath $it.Path)
            }
            'run' {
                $k, $name = $it.Path -split '\|', 2
                $f = Join-Path $backup ('Demarrage_' + $n + '.txt')
                [IO.File]::WriteAllText($f, "Clé : $(RegNative $k)`r`nNom : $name`r`nValeur : $($it.Detail)`r`n", (New-Object Text.UTF8Encoding($true)))
                Remove-ItemProperty -LiteralPath $k -Name ([Management.Automation.WildcardPattern]::Escape($name)) -ErrorAction Stop
                $ok = $true
            }
            'task' {
                $i = $it.Path.LastIndexOf('\'); $tp = $it.Path.Substring(0, $i + 1); $tn = $it.Path.Substring($i + 1)
                $tx = [string](Export-ScheduledTask -TaskPath $tp -TaskName $tn -ErrorAction Stop); if ($tx -notmatch '<Task') { throw 'la copie de sauvegarde a échoué : rien n''a été supprimé' }
                [IO.File]::WriteAllText((Join-Path $backup ('Tache_' + $n + '.xml')), $tx, [Text.Encoding]::Unicode)
                Unregister-ScheduledTask -TaskPath $tp -TaskName $tn -Confirm:$false -ErrorAction Stop
                $ok = $true
            }
            'svc' {
                $f = Join-Path $backup ('Service_' + $n + '.reg')
                & reg.exe export ("HKLM\SYSTEM\CurrentControlSet\Services\" + $it.Path) $f /y | Out-Null
                if (-not (Test-Path -LiteralPath $f)) { throw 'la copie de sauvegarde a échoué : rien n''a été supprimé' }
                Stop-Service -Name $it.Path -Force -ErrorAction SilentlyContinue
                $o = & sc.exe delete $it.Path; $ok = ($LASTEXITCODE -eq 0)
                if (-not $ok) { $err = ($o -join ' ').Trim() }
            }
        }
        if (-not $ok -and -not $err) { $err = 'toujours présent' }
    } catch [OperationCanceledException] { $err = 'annulé' } catch { $err = $_.Exception.Message }
    [void]$out.Add([pscustomobject]@{ Kind = $it.Kind; Path = [string]$it.Path; Ok = $ok; Err = $err })
}
[pscustomobject]@{ Items = $out }
'@

# Tâches planifiées
$TasksListScript = @'
param([bool]$all)
$S.Status = 'Lecture des tâches planifiées…'
$out = New-Object Collections.ArrayList
$tasks = @(Get-ScheduledTask | Where-Object { $all -or $_.TaskPath -notlike '\Microsoft\*' } | Sort-Object TaskPath, TaskName)
$i = 0
foreach ($t in $tasks) {
    $i++; if ($i % 20 -eq 0) { $S.Status = "Lecture des tâches planifiées : $i / $($tasks.Count)" }
    $act = @($t.Actions | Select-Object -First 1)[0]
    $exe = ''; $cmd = ''
    if ($act -and $act.Execute) { $exe = Get-ExePath ([string]$act.Execute); $cmd = (([string]$act.Execute).Trim('"') + ' ' + [string]$act.Arguments).Trim() }
    elseif ($act) { $cmd = 'Action interne de Windows' }
    $missing = $exe -and $exe -match '^[a-zA-Z]:\\' -and -not (Test-Path -LiteralPath $exe)
    $odd = $cmd -match '(?i)\\(appdata\\local\\temp|temp|users\\public)\\|-e(nc|ncodedcommand)?\s+[A-Za-z0-9+/=]{40,}|https?://|\bmshta\b|frombase64string'
    $info = $null; try { $info = Get-ScheduledTaskInfo -TaskPath $t.TaskPath -TaskName $t.TaskName -ErrorAction Stop } catch {}
    $last = $null; if ($info -and $info.LastRunTime -and $info.LastRunTime.Year -gt 2000) { $last = $info.LastRunTime }
    $next = $null; if ($info -and $info.NextRunTime -and $info.NextRunTime.Year -gt 2000) { $next = $info.NextRunTime }
    [void]$out.Add([pscustomobject]@{ Name = $t.TaskName; Path = $t.TaskPath; State = [string]$t.State; Author = [string]$t.Author; Desc = [string]$t.Description
        Cmd = $cmd; Missing = [bool]$missing; Odd = [bool]$odd; Win = ($t.TaskPath -like '\Microsoft\*'); Last = $last; Next = $next; Msg = '' })
}
[pscustomobject]@{ Tasks = $out }
'@

# --- Tâche de fond de l'onglet (une à la fois), suivie par un minuteur qui ne tourne que pendant la tâche
$script:AppsTask = $null; $script:AppsList = $null; $script:TasksList = $null; $script:AppsLeft = $null
$appsTimer = New-Object System.Windows.Threading.DispatcherTimer
$appsTimer.Interval = [TimeSpan]::FromMilliseconds(250)
$appsTimer.Add_Tick({
    $t = $script:AppsTask; if (-not $t) { $appsTimer.Stop(); return }
    $U.AppsLoadText.Text = [string]$AppsSync.Status; if ($t.Changes) { $U.AppsStatus.Text = [string]$AppsSync.Status }
    if (-not $t.H.IsCompleted) { return }
    $appsTimer.Stop(); $script:AppsTask = $null
    $res = $null; $err = ''
    try {
        $r = $t.PS.EndInvoke($t.H)
        if ($r.Count) { $res = $r[-1] }
        if (-not $res -and $t.PS.Streams.Error.Count) { $err = $t.PS.Streams.Error[0].Exception.Message }
    } catch { $err = $_.Exception.Message }
    try { $t.PS.Dispose(); $t.RS.Dispose() } catch {}
    Set-AppsBusy $false
    & $t.Done $res $err 
    $t = $null; $r = $null; [GC]::Collect()
})
function Start-AppsTask([string]$code, [object[]]$argv, [scriptblock]$done, [switch]$Changes) {
    $AppsSync.Status = ''
    $rs = [RunspaceFactory]::CreateRunspace(); $rs.ApartmentState = 'STA'; $rs.Open()
    $rs.SessionStateProxy.SetVariable('S', $AppsSync)
    $ps = [PowerShell]::Create(); $ps.Runspace = $rs
    $full = $AppsCommon + "`n" + $code
    if ($code -match '^\s*param\(') { $i = $code.IndexOf("`n"); $full = $code.Substring(0, $i) + "`n" + $AppsCommon + "`n" + $code.Substring($i + 1) }
    [void]$ps.AddScript($full)
    foreach ($a in $argv) { [void]$ps.AddArgument($a) }
    $script:AppsTask = @{ PS = $ps; RS = $rs; H = $ps.BeginInvoke(); Done = $done; Changes = [bool]$Changes }
    Set-AppsBusy $true
    $appsTimer.Start()
}
function Set-AppsBusy([bool]$busy) {
    foreach ($c in $U.BtnAppsRefresh, $U.AppsModeUn, $U.AppsModeTasks, $U.AppsShowSys) { $c.IsEnabled = -not $busy }
    foreach ($b in @($script:AppsRowButtons)) { $b.IsEnabled = -not $busy }
    if (-not $busy) { $U.AppsStatus.Text = '' }
    Update-DiagLock
}
$script:AppsRowButtons = New-Object System.Collections.ArrayList

function Show-AppsLoading([string]$title) {
    $U.AppsBar.Content = $null
    $U.AppsPanel.Children.Clear(); $U.AppsScroll.Visibility = 'Collapsed'; $U.AppsLoading.Visibility = 'Visible'
    $U.AppsLoadTitle.Text = $title; $U.AppsLoadText.Text = ''
}
function Hide-AppsLoading { $U.AppsLoading.Visibility = 'Collapsed'; $U.AppsScroll.Visibility = 'Visible' }
function Show-Apps {
    Sync-Tab 'TabApps'
    Show-View 'vApps'
    if ($script:AppsTask) { return }
    if ($U.AppsModeTasks.IsChecked) { if ($script:TasksList) { Render-Tasks } else { Load-Tasks } }
    elseif ($script:AppsLeft) { Render-AppsLeft }
    elseif ($script:AppsList) { Render-Apps } else { Load-Apps }
}
function Load-Apps {
    Show-AppsLoading 'Lecture des logiciels installés…'
    Start-AppsTask $AppsListScript @() {
        param($res, $err)
        Hide-AppsLoading
        if (-not $res) { $U.AppsSub.Text = 'Lecture impossible : ' + $err; return }
        # Icônes : converties une seule fois
        foreach ($a in $res.Apps) {
            $img = $null
            if ($a.Png) { try { $bi = New-Object System.Windows.Media.Imaging.BitmapImage; $bi.BeginInit(); $bi.StreamSource = (New-Object IO.MemoryStream(, [byte[]]$a.Png)); $bi.CacheOption = 'OnLoad'; $bi.EndInit(); $bi.Freeze(); $img = $bi } catch {} }
            $a | Add-Member -NotePropertyName Img -NotePropertyValue $img -Force
        }
        $script:AppsList = @($res.Apps)
        if (-not $U.AppsModeTasks.IsChecked) { Render-Apps }
    }
}
function Load-Tasks {
    Show-AppsLoading 'Lecture des tâches planifiées…'
    Start-AppsTask $TasksListScript @([bool]$U.AppsShowSys.IsChecked) {
        param($res, $err)
        Hide-AppsLoading
        if (-not $res) { $U.AppsSub.Text = 'Lecture impossible : ' + $err; return }
        $script:TasksList = @($res.Tasks)
        if ($U.AppsModeTasks.IsChecked) { Render-Tasks }
    }
}
function Set-AppsMode {
    $tasks = [bool]$U.AppsModeTasks.IsChecked
    $U.AppsShowSys.Visibility = $(if ($tasks) { 'Visible' } else { 'Collapsed' })
    $U.AppsSearch.Text = ''
    Show-Apps
}
$U.AppsModeUn.Add_Checked({ Set-AppsMode })
$U.AppsModeTasks.Add_Checked({ Set-AppsMode })
$U.AppsShowSys.Add_Click({ $script:TasksList = $null; Load-Tasks })
$U.BtnAppsRefresh.Add_Click({ if ($U.AppsModeTasks.IsChecked) { $script:TasksList = $null; Load-Tasks } else { $script:AppsLeft = $null; $script:AppsList = $null; Load-Apps } })
# Recherche : la liste se filtre 250 ms après la dernière touche
$appsSearchTimer = New-Object System.Windows.Threading.DispatcherTimer; $appsSearchTimer.Interval = [TimeSpan]::FromMilliseconds(250)
$appsSearchTimer.Add_Tick({ $appsSearchTimer.Stop(); if ($U.AppsModeTasks.IsChecked) { if ($script:TasksList) { Render-Tasks } } elseif (-not $script:AppsLeft -and $script:AppsList) { Render-Apps } })
$U.AppsSearch.Add_TextChanged({
    $U.AppsSearchHint.Visibility = $(if ($U.AppsSearch.Text) { 'Collapsed' } else { 'Visible' })
    $appsSearchTimer.Stop(); $appsSearchTimer.Start()
})

function New-AppsButton([string]$t, $tag, [scriptblock]$click, [string]$style = 'Ghost') {
    $bt = New-Object System.Windows.Controls.Button
    $bt.Style = $Win.FindResource($style); $bt.Content = $t; $bt.MinHeight = 32; $bt.FontSize = 13; $bt.Padding = '12,0'
    $bt.Tag = $tag; $bt.VerticalAlignment = 'Center'; $bt.Margin = '10,0,0,0'
    $bt.Add_Click($click)
    [void]$script:AppsRowButtons.Add($bt)
    return $bt
}
function New-AppsRow {
    $b = New-Object System.Windows.Controls.Border
    $b.CornerRadius = 14; $b.Background = (Fill '#29292C'); $b.BorderBrush = (Brush '#545458'); $b.BorderThickness = 1; $b.Padding = '12,9'; $b.Margin = '0,0,0,6'
    $g = New-Object System.Windows.Controls.Grid
    foreach ($w in 'Auto', '*', 'Auto') { $cd = New-Object System.Windows.Controls.ColumnDefinition; $cd.Width = $w; [void]$g.ColumnDefinitions.Add($cd) }
    $b.Child = $g
    return $b
}
function Add-AppsCell($row, $el, [int]$col) { $el.VerticalAlignment = 'Center'; [System.Windows.Controls.Grid]::SetColumn($el, $col); [void]$row.Child.Children.Add($el) }

# --- Liste des logiciels
function Render-Apps {
    $U.AppsBar.Content = $null
    $P = $U.AppsPanel; $P.Children.Clear(); $script:AppsRowButtons.Clear()
    $U.AppsTitle.Text = 'Applications'
    $q = [Management.Automation.WildcardPattern]::Escape($U.AppsSearch.Text.Trim())   # « [ » ou « * » sont cherchés tels quels
    $all = @($script:AppsList | Where-Object { $_.Etat -ne 'ok' })
    $list = @($all | Where-Object { -not $q -or $_.Name -like "*$q*" -or $_.Publisher -like "*$q*" })
    $U.AppsSub.Text = "$($all.Count) logiciels installés. « Désinstaller proprement » lance leur désinstalleur, puis retrouve et supprime tout ce qu'il laisse derrière lui."
    $note = Text 'Les applications du Microsoft Store se désinstallent depuis les Paramètres de Windows.' 12.5 '#A3A3A8'; $note.Margin = '0,0,0,10'
    [void]$P.Children.Add($note)
    if (-not $list.Count) { [void]$P.Children.Add((Text 'Aucun logiciel ne correspond à votre recherche.' 13.5 '#A3A3A8')); return }
    foreach ($a in $list) {
        $row = New-AppsRow
        $ib = New-Object System.Windows.Controls.Border; $ib.Width = 36; $ib.Height = 36; $ib.CornerRadius = 10; $ib.Background = (Fill '#323235'); $ib.Margin = '0,0,14,0'
        if ($a.Img) { $im = New-Object System.Windows.Controls.Image; $im.Source = $a.Img; $im.Width = 26; $im.Height = 26; [System.Windows.Media.RenderOptions]::SetBitmapScalingMode($im, 'HighQuality'); $ib.Child = $im }
        else { $gl = Text ([string][char]0xE71D) 16 '#A3A3A8'; $gl.FontFamily = 'Segoe Fluent Icons, Segoe MDL2 Assets'; $gl.HorizontalAlignment = 'Center'; $gl.LineHeight = [double]::NaN; $ib.Child = $gl }
        Add-AppsCell $row $ib 0
        $sp = New-Object System.Windows.Controls.StackPanel
        $hd = New-Object System.Windows.Controls.WrapPanel
        $nm = Text $a.Name 14 '#EBEBEC' 'SemiBold'; $nm.Margin = '0,0,8,0'; [void]$hd.Children.Add($nm)
        if ($a.Version) { [void]$hd.Children.Add((Text $a.Version 12 '#8C8C91')) }
        [void]$sp.Children.Add($hd)
        $info = @(); if ($a.Publisher) { $info += $a.Publisher }; if ($a.Date) { $info += 'installé le ' + ([datetime]$a.Date).ToString('dd/MM/yyyy') }; if ($a.Size -gt 0) { $info += (Format-DupSize $a.Size) }; if ($a.Scope -eq 'Utilisateur') { $info += 'pour votre session' }
        $it = Text ($info -join '   ·   ') 12.5 '#A3A3A8'; $it.Margin = '0,2,0,0'; [void]$sp.Children.Add($it)
        if ($a.Comp) { $c = Text 'Composant utilisé par d''autres logiciels : ne le désinstallez que si vous savez qu''il ne sert plus.' 12.5 '#FBBF24'; $c.Margin = '0,2,0,0'; [void]$sp.Children.Add($c) }
        if ($a.Msg) { $m = Text $a.Msg 12.5 '#F87171' 'SemiBold'; $m.Margin = '0,3,0,0'; [void]$sp.Children.Add($m) }
        Add-AppsCell $row $sp 1
        $bx = New-Object System.Windows.Controls.StackPanel; $bx.Orientation = 'Horizontal'
        if ($a.PSObject.Properties['CanForce'] -and $a.CanForce) {
            $fb = New-AppsButton 'Effacer ses traces' $a { param($s, $e) Start-AppsUninstall $s.Tag -Force }; $fb.Margin = '0,0,8,0'
            $fb.ToolTip = 'Pour un logiciel dont le désinstalleur ne fonctionne pas : supprime tout ce qu''il en reste, après votre accord'; [void]$bx.Children.Add($fb)
        }
        [void]$bx.Children.Add((New-AppsButton $(if ($a.Msg) { 'Réessayer' } else { 'Désinstaller proprement' }) $a { param($s, $e) Start-AppsUninstall $s.Tag }))
        Add-AppsCell $row $bx 2
        [void]$P.Children.Add($row)
    }
    if ($script:AppsTask) { foreach ($bt in @($script:AppsRowButtons)) { $bt.IsEnabled = $false } }
}
function Start-AppsUninstall($a, [switch]$Force, [switch]$NoAsk) {
    if ($Force) {
        $q = "Effacer toutes les traces de « $($a.Name) » ?`n`nSon désinstalleur ne fonctionne pas ou n'existe plus. Diagnostic PC cherche tout ce qui reste de ce logiciel : dossiers, réglages, registre, raccourcis, tâches, services, et sa fiche dans la liste des logiciels installés.`n`nVous verrez la liste avant que quoi que ce soit soit enlevé. Si le logiciel fonctionne encore, il ne fonctionnera plus après."
        if (-not $NoAsk -and (Show-Message $q 'Warning' 'YesNo' 'Chercher ses traces' 'Annuler') -ne 'Yes') { return }
    } else {
        $q = "Désinstaller proprement « $($a.Name) » ?`n`n1. Un point de restauration est créé (si Windows l'accepte).`n2. Le désinstalleur du logiciel s'ouvre : suivez ses étapes.`n3. Diagnostic PC cherche ensuite tout ce qui reste (dossiers, réglages, registre, raccourcis, tâches, services) et vous montre la liste avant d'enlever quoi que ce soit."
        if ($a.Comp) { $q += "`n`n⚠  C'est un composant dont d'autres logiciels peuvent avoir besoin." }
        if ((Show-Message $q $(if ($a.Comp) { 'Warning' } else { 'Question' }) 'YesNo' 'Désinstaller' 'Annuler') -ne 'Yes') { return }
    }
    $script:AppsCurrent = $a
    Show-AppsLoading $(if ($Force) { "Recherche des traces de $($a.Name)" } else { "Désinstallation de $($a.Name)" })
    $plain = [pscustomobject]@{ Name = $a.Name; Publisher = $a.Publisher; Un = $a.Un; Loc = $a.Loc; IconPath = $a.IconPath; Key = $a.Key; Force = [bool]$Force }
    Start-AppsTask $AppsUninstallScript @(, $plain) -Changes {
        param($res, $err)
        Hide-AppsLoading
        $a = $script:AppsCurrent
        if (-not $res -or ($res.Err -and -not $res.Missing) -or ((-not $res.Gone) -and -not $res.Forced)) {
            $a | Add-Member -NotePropertyName CanForce -NotePropertyValue $true -Force
            if ($res -and $res.Missing) {
                $a.Msg = 'Son désinstalleur n''existe plus : le logiciel a sans doute été supprimé manuellement. « Effacer ses traces » supprime ce qui reste.'
                Render-Apps
                $q = "Le désinstalleur de « $($a.Name) » est introuvable :`n$($res.Err)`n`nLe logiciel a sans doute déjà été supprimé manuellement, mais Windows le croit encore installé. Effacer toutes ses traces ?`n`nVous verrez la liste de ce qui reste avant que quoi que ce soit soit enlevé."
                if ((Show-Message $q 'Warning' 'YesNo' 'Chercher ses traces' 'Plus tard') -eq 'Yes') {
                    $script:AppsForceNow = $a
                    [void]$Win.Dispatcher.BeginInvoke([action]{ Start-AppsUninstall $script:AppsForceNow -Force -NoAsk }, [System.Windows.Threading.DispatcherPriority]::Background)
                }
                return
            }
            if (-not $res -or $res.Err) { $a.Msg = 'Le désinstalleur n''a pas pu être lancé : ' + $(if ($res) { $res.Err } else { $err }) + '. « Effacer ses traces » supprime ce qui reste du logiciel.' }
            else { $a.Msg = 'Toujours installé : la désinstallation a été annulée ou a échoué. Rien d''autre n''a été touché. Si son désinstalleur ne fonctionne pas, « Effacer ses traces » supprime tout ce qui reste.' }
            Render-Apps; return
        }
        $a.Etat = 'ok'
        $script:AppsLeft = [pscustomobject]@{ App = $a; Restore = $res.Restore; Items = @($res.Left); Forced = [bool]$res.Forced }
        Render-AppsLeft
    }
}
# --- Après la désinstallation : les restes trouvés, à cocher
$AppsKindLabel = @{ dir = 'DOSSIER'; lnk = 'RACCOURCI'; reg = 'REGISTRE'; run = 'DÉMARRAGE'; task = 'TÂCHE'; svc = 'SERVICE' }
function Render-AppsLeft {
    $P = $U.AppsPanel; $P.Children.Clear(); $script:AppsRowButtons.Clear()
    $L = $script:AppsLeft; $a = $L.App
    $items = @($L.Items)
    $U.AppsTitle.Text = $(if ($L.Forced) { 'Effacer les traces' } else { 'Désinstallation propre' })
    $U.AppsSub.Text = $(if ($L.Forced) { "Tout ce qui reste de « $($a.Name) ». Cochez ce que vous voulez enlever." } else { "« $($a.Name) » est désinstallé. Voici ce qu'il a laissé derrière lui." })
    $ok = New-Card '#21312B' '#2E8F72'; $ok.Padding = '14,10'
    $okt = '✓  ' + $(if ($L.Forced) { 'Recherche terminée pour ' + $a.Name + '.' } else { $a.Name + ' a été désinstallé.' }) + $(if ($L.Restore -eq 'ok') { '  Un point de restauration a été créé avant.' } elseif ($L.Restore) { '  (Pas de point de restauration : ' + $L.Restore + ')' } else { '' })
    $ok.Child = (Text $okt 13.5 '#CDEFE2' 'SemiBold'); [void]$P.Children.Add($ok)
    $live = @($items | Where-Object { $_.Etat -ne 'ok' })
    if (-not $items.Count) {
        [void]$P.Children.Add((Text 'Aucun reste trouvé : le logiciel est parti proprement.' 14 '#EBEBEC' 'SemiBold'))
    } else {
        $h = Text "Restes trouvés : $($live.Count)  ·  $(Format-DupSize ([double](($live | Measure-Object Size -Sum).Sum)))" 15 '#F0F4F2' 'SemiBold'; $h.Margin = '0,6,0,4'; [void]$P.Children.Add($h)
        $n = Text 'Pour les dossiers et raccourcis, vous choisissez au-dessus de la liste : Corbeille ou suppression définitive. Le registre, les tâches et les services n''ont pas de Corbeille : une copie de sauvegarde est enregistrée dans Rapports\Sauvegardes (double-clic sur un .reg pour le remettre).' 12.5 '#A3A3A8'; $n.Margin = '0,0,0,10'; [void]$P.Children.Add($n)
        foreach ($it in ($items | Sort-Object @{ e = { $_.Etat -eq 'ok' } }, Kind, Path)) {
            $row = New-AppsRow
            $cb = New-Object System.Windows.Controls.CheckBox; $cb.Margin = '0,0,12,0'
            if ($null -eq $it.Check) { $cb.IsChecked = ($it.Risk -ne 'Élevé') } else { $cb.IsChecked = $it.Check.IsChecked }
            if ($it.Etat -eq 'ok') { $cb.IsChecked = $false; $cb.IsEnabled = $false }
            $cb.Add_Click({ Update-AppsLeftButton }); $it.Check = $cb
            Add-AppsCell $row $cb 0
            $sp = New-Object System.Windows.Controls.StackPanel
            $hd = New-Object System.Windows.Controls.WrapPanel
            [void]$hd.Children.Add((New-UpdBadge $AppsKindLabel[$it.Kind] '#CBCBD0' '#323235'))
            if ($it.Etat -ne 'ok') { $bd = New-DupBadge $it.Risk; if ($bd) { [void]$hd.Children.Add($bd) } }
            $label = $(switch ($it.Kind) { 'run' { ($it.Path -split '\|', 2)[1] } 'reg' { $it.Detail } 'svc' { $it.Path } default { Split-Path -Leaf $it.Path } })
            $nm = Text $label 13.5 $(if ($it.Etat -eq 'ok') { '#8C8C91' } else { '#EBEBEC' }) 'SemiBold'; $nm.Margin = '0,0,10,0'; [void]$hd.Children.Add($nm)
            if ($it.Size -gt 0) { [void]$hd.Children.Add((Text (Format-DupSize $it.Size) 13 '#F0F4F2' 'SemiBold')) }
            [void]$sp.Children.Add($hd)
            $shown = $(if ($it.Kind -eq 'reg') { $it.Path -replace '^Microsoft\.PowerShell\.Core\\Registry::', '' } elseif ($it.Kind -eq 'run') { ($it.Path -split '\|', 2)[0] } else { $it.Path })
            $pt = Text $shown 12 '#A3A3A8'; $pt.TextWrapping = 'NoWrap'; $pt.TextTrimming = 'CharacterEllipsis'; $pt.ToolTip = $shown; $pt.Margin = '0,3,0,0'; [void]$sp.Children.Add($pt)
            $w = Text $it.Why 12.5 '#CBCBD0'; $w.Margin = '0,2,0,0'; [void]$sp.Children.Add($w)
            if ($it.Msg) { $m = Text $it.Msg 12.5 '#F87171' 'SemiBold'; $m.Margin = '0,3,0,0'; [void]$sp.Children.Add($m) }
            Add-AppsCell $row $sp 1
            if ($it.Etat -eq 'ok') { Add-AppsCell $row (New-UpdBadge '✓ ENLEVÉ' '#CDEFE2' '#273C35') 2 }
            elseif ($it.Kind -in 'dir', 'lnk') { Add-AppsCell $row (New-AppsButton 'Ouvrir l''emplacement' $it.Path { param($s, $e) Open-DupLocation ([string]$s.Tag) }) 2 }
            [void]$P.Children.Add($row)
        }
    }
    $bar = New-Object System.Windows.Controls.StackPanel; $bar.Orientation = 'Horizontal'; $bar.HorizontalAlignment = 'Right'; $bar.Margin = '0,0,0,12'
    [void]$bar.Children.Add((New-AppsButton 'Revenir à la liste' $null { param($s, $e) $script:AppsLeft = $null; $script:AppsList = $null; Load-Apps }))
    if ($live.Count) {
        $script:AppsKillBtn = New-AppsButton 'Supprimer définitivement' $null { param($s, $e) Start-AppsClean $true } 'Danger'; [void]$bar.Children.Add($script:AppsKillBtn)
        $script:AppsCleanBtn = New-AppsButton 'Mettre à la Corbeille' $null { param($s, $e) Start-AppsClean $false } 'Primary'; [void]$bar.Children.Add($script:AppsCleanBtn); Update-AppsLeftButton
    }
    $U.AppsBar.Content = $bar   # au-dessus de la liste : visible sans la faire défiler
    $U.AppsScroll.ScrollToTop()
}
function Update-AppsLeftButton {
    if (-not $script:AppsCleanBtn -or -not $script:AppsLeft) { return }
    $n = @($script:AppsLeft.Items | Where-Object { $_.Check -and $_.Check.IsChecked -and $_.Etat -ne 'ok' }).Count
    $script:AppsCleanBtn.Content = $(if ($n) { "Mettre à la Corbeille ($n)" } else { 'Mettre à la Corbeille' }); $script:AppsKillBtn.Content = $(if ($n) { "Supprimer définitivement ($n)" } else { 'Supprimer définitivement' })
    $script:AppsCleanBtn.IsEnabled = ($n -gt 0 -and -not $script:AppsTask); $script:AppsKillBtn.IsEnabled = $script:AppsCleanBtn.IsEnabled
}
function Start-AppsClean([bool]$kill) {
    $sel = @($script:AppsLeft.Items | Where-Object { $_.Check -and $_.Check.IsChecked -and $_.Etat -ne 'ok' }); if (-not $sel.Count) { return }
    $hi = @($sel | Where-Object { $_.Risk -eq 'Élevé' }).Count
    $q = "$(if ($kill) { 'Supprimer définitivement' } else { 'Enlever' }) $($sel.Count) reste(s) de « $($script:AppsLeft.App.Name) » ?`n`n$(if ($kill) { '⚠  Dossiers et raccourcis : supprimés pour de bon, sans passer par la Corbeille.' } else { 'Dossiers et raccourcis : à la Corbeille.' }) Registre, tâches et services : une copie de sauvegarde est faite avant, dans Rapports\Sauvegardes."
    if ($hi) { $q += "`n`n⚠  Dont $hi à risque élevé (sauvegardes ou profils)." }
    if ((Show-Message $q $(if ($hi -or $kill) { 'Warning' } else { 'Question' }) 'YesNo' $(if ($kill) { 'Supprimer définitivement' } else { 'Enlever' }) 'Annuler' -Danger:$kill) -ne 'Yes') { return }
    $safe = ((Norm-FileName $script:AppsLeft.App.Name))
    $backup = Join-Path $Root ('Rapports\Sauvegardes\' + (Get-Date -Format 'yyyy-MM-dd_HH-mm') + '_' + $safe)
    $plain = @($sel | ForEach-Object { [pscustomobject]@{ Kind = $_.Kind; Path = $_.Path; Size = $_.Size; Detail = $_.Detail } })
    $argv = New-Object object[] 3; $argv[0] = [object[]]$plain; $argv[1] = $backup; $argv[2] = $kill
    Start-AppsTask $AppsCleanScript $argv -Changes {
        param($res, $err)
        $ok = 0; $ko = 0
        foreach ($x in @($res.Items)) {
            $it = @($script:AppsLeft.Items | Where-Object { $_.Kind -eq $x.Kind -and $_.Path -eq $x.Path })[0]; if (-not $it) { continue }
            if ($x.Ok) { $it.Etat = 'ok'; $it.Msg = ''; $ok++ } else { $it.Msg = 'Pas enlevé : ' + $x.Err; $ko++ }
        }
        Render-AppsLeft
        if (-not $res) { [void](Show-Message ('Le nettoyage a échoué : ' + $err) 'Error'); return }
        [void](Show-Message ("$ok reste(s) enlevé(s)." + $(if ($ko) { "`n`nPas enlevé : $ko reste(s). La raison est indiquée sur chacun." } else { '' })) $(if ($ko) { 'Warning' } else { 'Information' }))
    }
}
function Norm-FileName([string]$s) { return (($s -replace '[\\/:*?"<>|]', '') -replace '\s+', ' ').Trim() }

# --- Tâches planifiées : niveau d'importance (faut-il la garder ?), puis un interrupteur par tâche
$TaskLvl = [ordered]@{
    'Suspecte'      = @{ Fg = '#F87171'; Bg = '#3A2327'; Bar = '#EF4444'; Titre = 'Suspectes : à vérifier immédiatement' }
    'Inutile'       = @{ Fg = '#FBBF24'; Bg = '#3A3020'; Bar = '#F59E0B'; Titre = 'Inutiles : vous pouvez les désactiver sans risque' }
    'Facultative'   = @{ Fg = '#CFE3DB'; Bg = '#27312E'; Bar = '#2FCF9C'; Titre = 'Facultatives : à désactiver si vous ne vous en servez pas' }
    'Utile'         = @{ Fg = '#F0F4F2'; Bg = '#26302D'; Bar = '#3ADDA7'; Titre = 'Utiles : mieux vaut les garder' }
    'Indispensable' = @{ Fg = '#CDEFE2'; Bg = '#273C35'; Bar = '#CDEFE2'; Titre = 'Indispensables : ne les désactivez pas' }
}
# Niveau et raison. Windows ne donne pas cette information : elle est déduite du dossier, du nom et du programme lancé
function Get-TaskLevel($t) {
    if ($t.Odd) { return @('Suspecte', 'Elle lance un programme depuis un dossier temporaire, une adresse Internet ou une commande cachée : c''est souvent le cas des virus. Vérifiez qui l''a créée.') }
    if ($t.Name -eq $RemName -and $t.Cmd -like "*conhost.exe*-File `"$RemScript`"") { return @('Utile', 'Affiche le rappel de diagnostic que vous avez réglé dans l''onglet Paramètres.') }
    if ($t.Name -eq $WatchName -and $t.Cmd -like "*conhost.exe*-File `"$WatchScript`"*") { return @('Utile', 'Vérifie les clés USB dès qu''elles sont branchées. Se règle dans l''onglet Paramètres.') }
    if ($t.Missing) { return @('Inutile', 'Le programme qu''elle lance n''existe plus : elle ne sert à rien.') }
    $id = $t.Path + $t.Name; $all = $id + ' ' + $t.Cmd + ' ' + $t.Author
    if ($id -match '(?i)Customer Experience|Application Experience|\\Feedback|\\Maps\\|DiskDiagnosticDataCollector|Error Reporting|Flighting|RetailDemo|XblGameSave|telemetry|\bCEIP\b|NvTmRep|crash ?report|usage ?stat') {
        return @('Facultative', 'Envoie des statistiques ou sert à une fonction annexe : le PC fonctionne très bien sans.')
    }
    if ($id -match '(?i)\\SoftLanding\\') { return @('Facultative', 'Affiche les conseils et suggestions de Windows dans les notifications : vous pouvez vous en passer.') }
    if ($id -match '(?i)OneDrive Reporting') { return @('Facultative', 'Envoie des statistiques sur OneDrive : vos fichiers restent synchronisés sans elle.') }
    if ($id -match '(?i)CreateExplorerShellUnelevatedTask') { return @('Utile', 'Créée par Windows pour relancer l''Explorateur avec des droits normaux.') }
    if ($t.Win) {
        if ($id -match '(?i)Windows Defender|UpdateOrchestrator|WindowsUpdate|\\Servicing|\\Registry\\|\\Chkdsk|\\Defrag|BitLocker|\\TPM\\|SystemRestore|Time Synchronization|CertificateServices|Plug and Play|ExploitGuard|\\Shell\\|\\WaaSMedic|\\Data Integrity|\\Recovery|SoftwareProtection|\\AppID|MemoryDiagnostic|Security') {
            return @('Indispensable', 'Sécurité, mises à jour ou entretien de Windows.')
        }
        return @('Utile', 'Tâche de Windows : la désactiver n''apporte presque rien et peut bloquer une fonction.')
    }
    if ($all -match '(?i)avast|\bavg\b|avira|norton|bitdefender|kaspersky|\beset\b|mcafee|malwarebytes|f-secure|sophos|trend ?micro') { return @('Indispensable', 'Elle appartient à votre antivirus.') }
    if ($all -match '(?i)updat|upgrade|mise ?à ?jour|\bmaj\b') { return @('Utile', 'Garde un logiciel à jour, donc ses failles corrigées. Inutile seulement si vous ne vous servez plus du logiciel.') }
    if ($all -match '(?i)backup|sauvegarde|onedrive|dropbox|google ?drive|\bsync') { return @('Utile', 'Sauvegarde ou synchronise vos fichiers.') }
    if ($all -match '(?i)nvidia|\bamd\b|radeon|ryzen|intel|realtek|\basus|armoury|corsair|logitech|logi\b|steelseries|razer|\bmsi\b|gigabyte|\bhp\b|lenovo|\bdell\b') { return @('Utile', 'Liée à votre matériel (pilotes, réglages, éclairage). Vous pouvez la couper si vous ne vous servez pas de l''outil du fabricant.') }
    return @('Facultative', 'Rôle non reconnu automatiquement. Si vous ne vous servez pas de ce programme, désactivez-la : vous pourrez la réactiver ici.')
}
function Render-Tasks {
    $U.AppsBar.Content = $null
    $P = $U.AppsPanel; $P.Children.Clear(); $script:AppsRowButtons.Clear()
    $U.AppsTitle.Text = 'Tâches planifiées'
    $q = [Management.Automation.WildcardPattern]::Escape($U.AppsSearch.Text.Trim())   # « [ » ou « * » sont cherchés tels quels
    $all = @($script:TasksList)
    foreach ($t in $all) { if (-not $t.PSObject.Properties['Lvl']) { $lv = Get-TaskLevel $t; $t | Add-Member -NotePropertyName Lvl -NotePropertyValue $lv[0]; $t | Add-Member -NotePropertyName Why -NotePropertyValue $lv[1] } }
    $list = @($all | Where-Object { -not $q -or $_.Name -like "*$q*" -or $_.Path -like "*$q*" -or $_.Cmd -like "*$q*" -or $_.Author -like "*$q*" -or $_.Lvl -like "$q*" })
    $on = @($all | Where-Object { $_.State -ne 'Disabled' }).Count
    $U.AppsSub.Text = "$($all.Count) tâches ($on activées), classées de la moins utile à la plus importante. Ce sont les programmes que Windows lance automatiquement. Une tâche désactivée peut être réactivée à tout moment."
    if (-not $list.Count) { [void]$P.Children.Add((Text 'Aucune tâche ne correspond.' 13.5 '#A3A3A8')); return }
    foreach ($lk in $TaskLvl.Keys) {
        $li = $TaskLvl[$lk]; $grp = @($list | Where-Object { $_.Lvl -eq $lk }); if (-not $grp.Count) { continue }
        $h = Text "$($li.Titre)  ($($grp.Count))" 15 $li.Fg 'SemiBold'; $h.Margin = $(if ($P.Children.Count) { '0,14,0,8' } else { '0,0,0,8' }); [void]$P.Children.Add($h)
        foreach ($t in $grp) {
            $row = New-AppsRow; $row.BorderThickness = '3,1,1,1'
            # Liseré de la couleur du niveau à gauche
            $row.BorderBrush = (SideEdge $li.Bar)
            $sw = New-Object System.Windows.Controls.Primitives.ToggleButton
            $sw.Style = $Win.FindResource('Switch'); $sw.Margin = '0,0,16,0'; $sw.Tag = $t
            $sw.IsChecked = ($t.State -ne 'Disabled')
            $sw.Add_Click({ param($s, $e) Set-TaskEnabled $s })
            [void]$script:AppsRowButtons.Add($sw)
            Add-AppsCell $row $sw 0
            $sp = New-Object System.Windows.Controls.StackPanel
            $hd = New-Object System.Windows.Controls.WrapPanel
            [void]$hd.Children.Add((New-UpdBadge $lk.ToUpper() $li.Fg $li.Bg))
            if ($t.Win) { [void]$hd.Children.Add((New-UpdBadge 'WINDOWS' '#CBCBD0' '#323235')) }
            if ($t.State -eq 'Running') { [void]$hd.Children.Add((New-UpdBadge 'EN COURS' '#CBCBD0' '#323235')) }
            $nm = Text $t.Name 13.5 '#EBEBEC' 'SemiBold'; [void]$hd.Children.Add($nm)
            [void]$sp.Children.Add($hd)
            $wy = Text $t.Why 12.5 $(if ($lk -in 'Suspecte', 'Inutile') { $li.Fg } else { '#CBCBD0' }); $wy.Margin = '0,4,0,0'; [void]$sp.Children.Add($wy)
            if ($t.Cmd) { $c = Text $t.Cmd 12 '#A3A3A8'; $c.TextWrapping = 'NoWrap'; $c.TextTrimming = 'CharacterEllipsis'; $c.ToolTip = $t.Cmd; $c.Margin = '0,3,0,0'; [void]$sp.Children.Add($c) }
            $info = @()
            if ($t.Path -ne '\') { $info += $t.Path.Trim('\') }
            if ($t.Last) { $info += 'dernier lancement le ' + ([datetime]$t.Last).ToString('dd/MM/yyyy à HH:mm') }
            if ($t.Next -and $t.State -ne 'Disabled') { $info += 'prochain le ' + ([datetime]$t.Next).ToString('dd/MM/yyyy à HH:mm') }
            if ($t.Author) { $info += 'créée par ' + $t.Author }
            if ($info.Count) { $i = Text ($info -join '   ·   ') 12 '#A3A3A8'; $i.Margin = '0,2,0,0'; [void]$sp.Children.Add($i) }
            if ($t.Msg) { $m = Text $t.Msg 12.5 '#F87171' 'SemiBold'; $m.Margin = '0,3,0,0'; [void]$sp.Children.Add($m) }
            Add-AppsCell $row $sp 1
            [void]$P.Children.Add($row)
        }
    }
    if ($script:AppsTask) { foreach ($bt in @($script:AppsRowButtons)) { $bt.IsEnabled = $false } }
}
function Set-TaskEnabled($sw) {
    $t = $sw.Tag; $want = [bool]$sw.IsChecked
    if (($t.Win -or $t.Lvl -eq 'Indispensable') -and -not $want) {
        $q = "Désactiver la tâche « $($t.Name) » ?`n`nImportance : $($t.Lvl). $($t.Why)`n`nVous pourrez la réactiver ici à tout moment."
        if ((Show-Message $q 'Warning' 'YesNo' 'Désactiver' 'Annuler') -ne 'Yes') { $sw.IsChecked = $true; return }
    }
    try {
        if ($want) { $r = Enable-ScheduledTask -TaskPath $t.Path -TaskName $t.Name -ErrorAction Stop } else { $r = Disable-ScheduledTask -TaskPath $t.Path -TaskName $t.Name -ErrorAction Stop }
        $t.State = [string]$r.State; $t.Msg = ''
        $U.AppsStatus.Text = $(if ($want) { "Tâche « $($t.Name) » activée." } else { "Tâche « $($t.Name) » désactivée." })
    } catch {
        $sw.IsChecked = -not $want
        $t.Msg = 'Impossible de la ' + $(if ($want) { 'réactiver' } else { 'désactiver' }) + ' : ' + $_.Exception.Message
        Render-Tasks
    }
}

$Win.Add_Closing({
    param($s, $e)
    # 1. Les questions : tant qu'on peut encore répondre « non », rien n'est arrêté
    if ($script:UsbTask -and $script:UsbTask.Kind -eq 'format') {
        [void](Show-Message "Formatage en cours`n`nFermer maintenant pourrait rendre la clé inutilisable. Attendez la fin, puis fermez le logiciel." 'Warning')
        if ($script:UsbTask) { $e.Cancel = $true; return }
    }
    if ($script:SelfTask -and $script:SelfTask.Kind -eq 'install') {
        [void](Show-Message "Installation en cours`n`nLa nouvelle version s'installe. Attendez quelques secondes." 'Information')
        if ($script:SelfTask) { $e.Cancel = $true; return }
    }
    if ($script:DiskTask -and $script:DiskTask.Kind -in 'repair', 'windows') {
        [void](Show-Message "Réparation en cours`n`nFermer maintenant pourrait la laisser à moitié faite. Attendez la fin, puis fermez le logiciel." 'Warning')
        if ($script:DiskTask) { $e.Cancel = $true; return }
    }
    if ($script:AppsTask -and $script:AppsTask.Changes) {
        if ((Show-Message "Fermer le logiciel ?`n`nUne désinstallation ou un nettoyage est en cours. Si vous fermez maintenant, les restes du logiciel ne seront pas cherchés." 'Warning' 'YesNo' 'Fermer quand même' 'Attendre' -Danger) -ne 'Yes') { $e.Cancel = $true; return }
    }
    if ($script:UpdTask -and $script:UpdTask.Changes) {
        if ((Show-Message "Fermer le logiciel ?`n`nUne installation de mises à jour est en cours. Si vous fermez maintenant, elle peut rester à moitié installée." 'Warning' 'YesNo' 'Fermer quand même' 'Attendre' -Danger) -ne 'Yes') { $e.Cancel = $true; return }
    }
    if ($script:Running) {
        if ((Show-Message "Fermer le logiciel ?`n`nLe diagnostic est en cours : il sera arrêté, sans afficher de résultats." 'Warning' 'YesNo' 'Arrêter et fermer' 'Continuer' -Danger) -ne 'Yes') { $e.Cancel = $true; return }
    }
    # 2. On ferme vraiment : chaque tâche de fond est arrêtée
    Stop-PhoneShare
    if ($script:Running) { Stop-EngineNow }
    # L'analyse de la clé s'arrête proprement : l'antivirus est prévenu, et rien n'est laissé derrière
    if ($script:UsbTask) { $UsbSync.Cancel = $true; try { [void]$script:UsbTask.H.AsyncWaitHandle.WaitOne(6000) } catch {} }
    if ($script:DiskTask) { $DiskSync.Cancel = $true; try { [void]$script:DiskTask.H.AsyncWaitHandle.WaitOne(4000) } catch {} }
    # Doublons : rien n'est laissé à moitié, la Corbeille garde tout
    $DupSync.Cancel = $true; $UpdSync.Cancel = $true
    foreach ($t in $script:PcJob, $script:DupTask, $script:AppsTask, $script:UpdTask) { if ($t) { try { [void]$t.PS.BeginStop($null, $null) } catch {} } }
})
# Enregistre le journal détaillé dans « Rapports\Journaux » ; renvoie le chemin du fichier (ou '' si impossible)
function Save-Log([string]$why) {
    try {
        $dir = Join-Path $Root 'Rapports\Journaux'
        New-Item -ItemType Directory -Force -Path $dir -ErrorAction Stop | Out-Null
        $f = Join-Path $dir ('Journal_' + $env:COMPUTERNAME + '_' + (Get-Date -Format 'yyyy-MM-dd_HH-mm-ss') + '.txt')
        $head = @("Diagnostic PC $Version  ·  $env:COMPUTERNAME  ·  $((Get-Date).ToString('dd/MM/yyyy HH:mm:ss'))", "Raison : $why", '')
        Set-Content -LiteralPath $f -Value (@($head) + @($script:LogLines)) -Encoding UTF8 -ErrorAction Stop
        return $f
    } catch { return '' }
}

# =====================================================================
#  Onglet « Paramètres »
# =====================================================================
function Set-UiScale {
    $wa = [System.Windows.SystemParameters]::WorkArea
    # Jamais plus grand que ce que l'écran peut montrer en entier
    $s = [math]::Max(1.0, [math]::Min([double]$Cfg.TextSize / 100, [math]::Min($wa.Height / 660, $wa.Width / 1100)))   # 1.0 : avec 1, PowerShell arrondit tout à l'entier
    [System.Windows.Media.TextOptions]::SetTextFormattingMode($Win, $(if ($s -eq 1) { 'Display' } else { 'Ideal' }))   # texte net même agrandi
    $Win.Content.LayoutTransform = $(if ($s -eq 1) { [System.Windows.Media.Transform]::Identity } else { New-Object System.Windows.Media.ScaleTransform($s, $s) })
    if ($Win.WindowState -eq 'Normal') {
        $Win.MinWidth = 1100 * $s; $Win.MinHeight = 660 * $s
        $Win.Width = [math]::Min(1240 * $s, $wa.Width); $Win.Height = [math]::Min(770 * $s, $wa.Height)
        if ($Win.IsLoaded) { $Win.Left = $wa.Left + ($wa.Width - $Win.Width) / 2; $Win.Top = $wa.Top + ($wa.Height - $Win.Height) / 2 }
    }
}
# Change un réglage, l'enregistre et l'applique
function Set-CfgValue([string]$k, $v) {
    if ($k -eq 'RepKeep' -and [int]$v -gt 0) {
        $old = @(Get-OldReports ([int]$v))
        if ($old.Count) {
            $q = "Garder seulement les $v derniers rapports de chaque PC ?`n`n$($old.Count) rapport(s) plus ancien(s) vont être retirés maintenant. Ils partent à la Corbeille (depuis une clé USB, Windows les supprime directement)."
            if ((Show-Message $q 'Warning' 'YesNo' 'Retirer les anciens' 'Annuler' -Danger) -ne 'Yes') { Render-Settings; return }
        }
    }
    $Cfg[$k] = $v
    Save-Cfg
    switch ($k) {
        'RepKeep'    { $n = Clear-OldReports; if ($n) { $U.SetSub.Text = (Format-Plural "$n ancien(s) rapport(s) retiré(s).") } }
        'UpdRestore' { $U.UpdRestore.IsChecked = [bool]$v }
        'TextSize'   { Set-UiScale }
        'Theme'      { Update-Theme; Render-Settings }
        'DupMin'     { if (-not $script:DupRes -and -not $script:DupTask) { $U.DupPanel.Children.Clear() } }
    }
}
# Une catégorie repliable : fermée par défaut, un clic sur son titre l'ouvre ou la ferme (l'état est gardé tant que le logiciel est ouvert)
function New-SetGroup([int]$icon, [string]$title) {
    if ($null -eq $script:SetOpen) { $script:SetOpen = @{} }
    $open = [bool]$script:SetOpen[$title]
    $c = New-Card; $c.Padding = '0'
    $all = New-Object System.Windows.Controls.StackPanel; $c.Child = $all
    $h = New-Object System.Windows.Controls.Border; $h.Background = (Brush 'Transparent'); $h.Padding = '16,13'; $h.Cursor = 'Hand'
    $d = New-Object System.Windows.Controls.DockPanel
    $ch = New-DupGlyph $(if ($open) { 0xE70E } else { 0xE70D }) '#A3A3A8' 13; [System.Windows.Controls.DockPanel]::SetDock($ch, 'Right'); [void]$d.Children.Add($ch)
    $gl = New-DupGlyph $icon '#F0F4F2' 17; $gl.Margin = '0,0,12,0'; [void]$d.Children.Add($gl)
    [void]$d.Children.Add((Text $title 16 '#F0F4F2' 'SemiBold')); $h.Child = $d
    $body = New-Object System.Windows.Controls.StackPanel; $body.Visibility = $(if ($open) { 'Visible' } else { 'Collapsed' })
    $sep = New-Object System.Windows.Controls.Border; $sep.Height = 1; $sep.Background = (Brush '#3B3B3F'); [void]$body.Children.Add($sep)
    $g = New-Object System.Windows.Controls.StackPanel; $g.Margin = '16,4'; [void]$body.Children.Add($g)
    [void]$all.Children.Add($h); [void]$all.Children.Add($body)
    $h.Tag = @{ Title = $title; Body = $body; Chev = $ch; Card = $c }
    $h.Add_MouseEnter({ param($s, $e) $s.Tag.Card.BorderBrush = (Brush '#7BF7C3') })
    $h.Add_MouseLeave({ param($s, $e) $s.Tag.Card.BorderBrush = (Brush '#545458') })
    $h.Add_MouseLeftButtonUp({
        param($s, $e)
        $k = $s.Tag; $o = $k.Body.Visibility -ne 'Visible'; $script:SetOpen[$k.Title] = $o
        $k.Body.Visibility = $(if ($o) { 'Visible' } else { 'Collapsed' }); $k.Chev.Text = [string][char]$(if ($o) { 0xE70E } else { 0xE70D })
        if ($o) { $cd = $k.Card; [void]$cd.Dispatcher.BeginInvoke([Action]{ $cd.BringIntoView() }.GetNewClosure(), [System.Windows.Threading.DispatcherPriority]::Background) }
    })
    [void]$U.SetPanel.Children.Add($c)
    return $g
}
# Une ligne : titre et explication à gauche, commande à droite (ou dessous si elle est large)
function Add-SetRow($box, [string]$title, [string]$desc, $ctl, [switch]$Below) {
    if ($box.Children.Count) { $sep = New-Object System.Windows.Controls.Border; $sep.Height = 1; $sep.Background = (Brush '#3B3B3F'); [void]$box.Children.Add($sep) }
    $d = New-Object System.Windows.Controls.DockPanel; $d.Margin = '0,10,0,10'
    $sp = New-Object System.Windows.Controls.StackPanel; $sp.VerticalAlignment = 'Center'
    [void]$sp.Children.Add((Text $title 14 '#EBEBEC' 'SemiBold'))
    if ($desc) { $x = Text $desc 12.5 '#A3A3A8'; $x.Margin = '0,2,0,0'; [void]$sp.Children.Add($x) }
    if ($ctl -and $Below) { $ctl.Margin = '0,8,0,0'; [void]$sp.Children.Add($ctl) }
    elseif ($ctl) { $ctl.VerticalAlignment = 'Center'; $ctl.Margin = '20,0,0,0'; [System.Windows.Controls.DockPanel]::SetDock($ctl, 'Right'); [void]$d.Children.Add($ctl) }
    [void]$d.Children.Add($sp); [void]$box.Children.Add($d)
}
function New-SetSwitch([string]$k) {
    $c = New-Object System.Windows.Controls.Primitives.ToggleButton; $c.Style = $Win.FindResource('Switch'); $c.IsChecked = [bool]$Cfg[$k]; $c.Tag = $k
    $c.Add_Click({ param($s, $e) Set-CfgValue ([string]$s.Tag) ([bool]$s.IsChecked) })
    return $c
}
# Heure réglable par demi-heure : boutons − et +
function Format-Hour([int]$m) { return ('{0:00}:{1:00}' -f [math]::Floor($m / 60), ($m % 60)) }
function New-SetHour([string]$k) {
    $w = New-Object System.Windows.Controls.StackPanel; $w.Orientation = 'Horizontal'
    $x = Text (Format-Hour $Cfg[$k]) 16 '#EBEBEC' 'SemiBold'; $x.Width = 64; $x.TextAlignment = 'Center'
    foreach ($s in -30, 30) {
        $b = New-AppsButton $(if ($s -lt 0) { [string][char]0x2212 } else { '+' }) @{ K = $k; S = $s; X = $x } {
            param($s, $e) $t = $s.Tag; $o = $(if ($t.K -eq 'DayStart') { 'NightStart' } else { 'DayStart' })
            $v = ([int]$Cfg[$t.K] + $t.S + 1440) % 1440; if ($v -eq $Cfg[$o]) { $v = ($v + $t.S + 1440) % 1440 }   # le jour et la nuit ne peuvent pas commencer ensemble
            Set-CfgValue $t.K $v; $t.X.Text = Format-Hour $v; Update-Theme
        }
        $b.MinWidth = 38; $b.FontSize = 16; [void]$w.Children.Add($b); if ($s -lt 0) { [void]$w.Children.Add($x) }
    }
    return $w
}
function New-SetChoice([string]$k, $opts) {
    $w = New-Object System.Windows.Controls.WrapPanel
    foreach ($o in $opts) {
        $r = New-Object System.Windows.Controls.RadioButton; $r.Style = $Win.FindResource('Seg'); $r.GroupName = "set$k"; $r.Content = [string]$o[1]
        $r.Tag = @{ K = $k; V = $o[0] }; $r.Margin = '0,0,6,4'; $r.IsChecked = ([string]$Cfg[$k] -eq [string]$o[0])
        $r.Add_Checked({ param($s, $e) Set-CfgValue $s.Tag.K $s.Tag.V })
        [void]$w.Children.Add($r)
    }
    return $w
}
# Liste d'éléments retirables (dossiers ignorés, logiciels ignorés)
function New-SetList([string]$k, $items, [string]$empty) {
    $sp = New-Object System.Windows.Controls.StackPanel
    if (-not @($items).Count) { [void]$sp.Children.Add((Text $empty 12.5 '#8C8C91')) }
    foreach ($it in $items) {
        $d = New-Object System.Windows.Controls.DockPanel; $d.Margin = '0,0,0,6'
        $b = New-AppsButton 'Retirer' @{ K = $k; Id = $it[0] } {
            param($s, $e) $t = $s.Tag
            Set-CfgValue $t.K @($Cfg[$t.K] | Where-Object { $(if ($_ -is [string]) { $_ } else { [string]$_.Id }) -ne $t.Id })
            Render-Settings
        }
        [System.Windows.Controls.DockPanel]::SetDock($b, 'Right'); [void]$d.Children.Add($b)
        $x = Text ([string]$it[1]) 13 '#CBCBD0'; [void]$d.Children.Add($x); [void]$sp.Children.Add($d)
    }
    return $sp
}
# --- Rappel de diagnostic : une tâche planifiée de Windows affiche une petite fenêtre (Rappel.ps1), sans rien analyser.
# Le choix est écrit dans la tâche elle-même : il appartient à ce PC, pas à la clé USB.
$RemName = 'Diagnostic PC - Rappel'
$RemScript = Join-Path $ScriptDir 'Rappel.ps1'
$script:Rem = @{ Every = 'never'; Time = 1080; Dow = 1; Dom = 1 }
function Get-RemTask {
    try { $sv = New-Object -ComObject Schedule.Service; $sv.Connect(); return $sv.GetFolder('\').GetTask($RemName) } catch { return $null }
}
function Read-Rem {
    $script:RemNext = $null; $script:RemPath = ''
    $k = Get-RemTask
    if (-not $k -or -not $k.Enabled) { $script:Rem.Every = 'never'; return }
    try {
        $x = [xml]$k.Xml; $p = ([string]$x.Task.Data).Split(';')
        if ($p.Count -eq 4) { $script:Rem = @{ Every = $p[0]; Time = [int]$p[1]; Dow = [int]$p[2]; Dom = [int]$p[3] } }
        if ([string]$x.Task.Actions.Exec.Arguments -match '-File "([^"]+)"') { $script:RemPath = $matches[1] }
        if (([datetime]$k.NextRunTime).Year -gt 2000) { $script:RemNext = [datetime]$k.NextRunTime }
    } catch {}
}
# Première date de rappel à venir
function Get-RemStart($r, [datetime]$now) {
    $d = $now.Date.AddMinutes($r.Time)
    if ($r.Every -eq 'day') { if ($d -le $now) { $d = $d.AddDays(1) } }
    elseif ($r.Every -eq 'week') { while ($d -le $now -or [int]$d.DayOfWeek -ne ($r.Dow % 7)) { $d = $d.AddDays(1) } }
    else { $d = (Get-Date -Year $now.Year -Month $now.Month -Day $r.Dom).Date.AddMinutes($r.Time); if ($d -le $now) { $d = $d.AddMonths(1) } }
    return $d
}
function Get-RemXml($r, [string]$sid) {
    $d = Get-RemStart $r (Get-Date)
    $days = 'Sunday', 'Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday'
    $months = 'January', 'February', 'March', 'April', 'May', 'June', 'July', 'August', 'September', 'October', 'November', 'December'
    $sch = switch ($r.Every) {
        'day'  { '<ScheduleByDay><DaysInterval>1</DaysInterval></ScheduleByDay>' }
        'week' { "<ScheduleByWeek><WeeksInterval>1</WeeksInterval><DaysOfWeek><$($days[$r.Dow % 7]) /></DaysOfWeek></ScheduleByWeek>" }
        default {
            $step = @{ month = 1; quarter = 3; half = 6 }[$r.Every]
            $ml = ''; for ($i = 0; $i -lt 12; $i++) { if (($i - ($d.Month - 1) + 12) % $step -eq 0) { $ml += "<$($months[$i]) />" } }
            "<ScheduleByMonth><DaysOfMonth><Day>$($r.Dom)</Day></DaysOfMonth><Months>$ml</Months></ScheduleByMonth>"
        }
    }
    $arg = [Security.SecurityElement]::Escape('--headless powershell.exe -NoProfile -STA -ExecutionPolicy Bypass -File "' + $RemScript + '"')
    return @"
<?xml version="1.0" encoding="UTF-16"?>
<Task version="1.2" xmlns="http://schemas.microsoft.com/windows/2004/02/mit/task">
  <RegistrationInfo><Author>Diagnostic PC</Author><Description>Affiche un rappel pour faire un diagnostic du PC. N'analyse rien automatiquement. Se règle dans l'onglet Paramètres du logiciel.</Description></RegistrationInfo>
  <Triggers><CalendarTrigger><StartBoundary>$($d.ToString('s'))</StartBoundary><Enabled>true</Enabled>$sch</CalendarTrigger></Triggers>
  <Principals><Principal id="Author"><UserId>$sid</UserId><LogonType>InteractiveToken</LogonType><RunLevel>LeastPrivilege</RunLevel></Principal></Principals>
  <Settings><MultipleInstancesPolicy>IgnoreNew</MultipleInstancesPolicy><DisallowStartIfOnBatteries>false</DisallowStartIfOnBatteries><StopIfGoingOnBatteries>false</StopIfGoingOnBatteries><StartWhenAvailable>true</StartWhenAvailable><Enabled>true</Enabled><ExecutionTimeLimit>PT12H</ExecutionTimeLimit></Settings>
  <Data>$($r.Every);$($r.Time);$($r.Dow);$($r.Dom)</Data>
  <Actions Context="Author"><Exec><Command>$env:WINDIR\System32\conhost.exe</Command><Arguments>$arg</Arguments></Exec></Actions>
</Task>
"@
}
# Personne connectée à l'écran (le logiciel peut avoir été ouvert avec un autre compte administrateur)
function Get-SessionSid {
    try {
        $ss = (Get-Process -Id $PID).SessionId
        $ex = Get-CimInstance Win32_Process -Filter "Name='explorer.exe'" -ErrorAction Stop | Where-Object { $_.SessionId -eq $ss } | Select-Object -First 1
        $sid = [string](Invoke-CimMethod -InputObject $ex -MethodName GetOwnerSid -ErrorAction Stop).Sid; if ($sid) { return $sid }
    } catch {}
    return [Security.Principal.WindowsIdentity]::GetCurrent().User.Value
}
function Save-Rem {
    try {
        $sv = New-Object -ComObject Schedule.Service; $sv.Connect(); $fo = $sv.GetFolder('\')
        if ($script:Rem.Every -eq 'never') { if (Get-RemTask) { $fo.DeleteTask($RemName, 0) } }
        else { $sid = Get-SessionSid; [void]$fo.RegisterTask($RemName, (Get-RemXml $script:Rem $sid), 6, $sid, $null, 3) }
        return $true
    } catch { [void](Show-Message ("Le rappel n'a pas pu être enregistré dans Windows :`n`n" + $_.Exception.Message) 'Error'); return $false }
}
function Set-RemValue([string]$k, $v) { $script:Rem[$k] = $v; [void](Save-Rem); Render-Settings }
# Le rappel ou le menu ouvre-t-il une copie disparue ou plus ancienne que celle-ci ? (les versions v10 à v43 datent d'avant la v4.03)
function Test-OldCopy([string]$file) {
    if (-not (Test-Path -LiteralPath $file)) { return $true }
    try {
        if ((New-Object IO.DriveInfo ($ScriptDir.Substring(0, 1))).DriveType -eq 'Removable') { return $false }   # une clé ne prend pas la place du PC
        $m = [regex]::Match([IO.File]::ReadAllText((Join-Path (Split-Path -Parent $file) 'Interface.ps1')), "(?m)^\`$Version\s*= '(v[\d.]+)'")
        $a = ConvertTo-SelfVer $m.Groups[1].Value; if (-not $a) { return $false }
        return [bool]($a.Major -ge 10 -or $a -lt (ConvertTo-SelfVer $Version))
    } catch { return $false }
}
# Dossier du logiciel déplacé : le rappel suit
function Repair-Rem {
    Read-Rem
    if ($script:Rem.Every -ne 'never' -and $script:RemPath -and $script:RemPath -ne $RemScript -and (Test-OldCopy $script:RemPath)) { [void](Save-Rem) }
}
function New-RemChoice([string]$k, $opts) {
    $w = New-Object System.Windows.Controls.WrapPanel
    foreach ($o in $opts) {
        $r = New-Object System.Windows.Controls.RadioButton; $r.Style = $Win.FindResource('Seg'); $r.GroupName = "rem$k"; $r.Content = [string]$o[1]
        $r.Tag = @{ K = $k; V = $o[0] }; $r.Margin = '0,0,6,4'; $r.IsChecked = ([string]$script:Rem[$k] -eq [string]$o[0])
        $r.Add_Checked({ param($s, $e) Set-RemValue $s.Tag.K $s.Tag.V }); [void]$w.Children.Add($r)
    }
    return $w
}
function New-RemStep([string]$k, [string]$label, [int]$step) {
    $w = New-Object System.Windows.Controls.StackPanel; $w.Orientation = 'Horizontal'
    $x = Text $label 16 '#EBEBEC' 'SemiBold'; $x.Width = 64; $x.TextAlignment = 'Center'
    foreach ($s in -$step, $step) {
        $b = New-AppsButton $(if ($s -lt 0) { [string][char]0x2212 } else { '+' }) @{ K = $k; S = $s } {
            param($s, $e) $t = $s.Tag; $v = [int]$script:Rem[$t.K] + $t.S
            if ($t.K -eq 'Time') { $v = ($v + 1440) % 1440 } else { $v = (($v - 1 + 28) % 28) + 1 }   # jours 1 à 28 : ils existent tous les mois
            Set-RemValue $t.K $v
        }
        $b.MinWidth = 38; $b.FontSize = 16; [void]$w.Children.Add($b); if ($s -lt 0) { [void]$w.Children.Add($x) }
    }
    return $w
}
# --- Surveillance des clés USB : Windows lance Surveillance.ps1 quand un disque USB est branché. Rien ne tourne en attendant.
#     La tâche garde les droits normaux : un fichier du dossier ne peut donc pas servir à obtenir les droits administrateur.
$WatchName = 'Diagnostic PC - Clés USB'
$WatchScript = Join-Path $ScriptDir 'Surveillance.ps1'
$WatchLog = 'Microsoft-Windows-Partition/Diagnostic'
function Test-KeyDrive { try { return (New-Object IO.DriveInfo ($ScriptDir.Substring(0, 1))).DriveType -eq 'Removable' } catch { return $false } }
function Get-Watch {
    try {
        $sv = New-Object -ComObject Schedule.Service; $sv.Connect(); $k = $sv.GetFolder('\').GetTask($WatchName); if (-not $k.Enabled) { return $null }
        $x = [xml]$k.Xml; $p = ''; if ([string]$x.Task.Actions.Exec.Arguments -match '-File "([^"]+)"') { $p = $Matches[1] }
        return @{ Path = $p; Prev = [string]$x.Task.RegistrationInfo.Source }
    } catch { return $null }
}
function Get-WatchXml([string]$sid, [string]$prev) {
    $q = [Security.SecurityElement]::Escape("<QueryList><Query Id=`"0`" Path=`"$WatchLog`"><Select Path=`"$WatchLog`">*[System[EventID=1006] and EventData[Data[@Name='BusType']='7' and Data[@Name='Capacity']!='0']]</Select></Query></QueryList>")
    $arg = [Security.SecurityElement]::Escape('--headless powershell.exe -NoProfile -STA -ExecutionPolicy Bypass -File "' + $WatchScript + '" -Disk "$(Disk)"')
    return @"
<?xml version="1.0" encoding="UTF-16"?>
<Task version="1.2" xmlns="http://schemas.microsoft.com/windows/2004/02/mit/task">
  <RegistrationInfo><Author>Diagnostic PC</Author><Description>Vérifie une clé ou un disque USB dès qu'il est branché. Ne supprime rien. Se règle dans les Paramètres du logiciel.</Description><Source>$prev</Source></RegistrationInfo>
  <Triggers>
    <EventTrigger><Enabled>true</Enabled><Subscription>$q</Subscription><ValueQueries><Value name="Disk">Event/EventData/Data[@Name='DiskNumber']</Value></ValueQueries></EventTrigger>
    <LogonTrigger><Enabled>true</Enabled><UserId>$sid</UserId><Delay>PT20S</Delay></LogonTrigger>
  </Triggers>
  <Principals><Principal id="Author"><UserId>$sid</UserId><LogonType>InteractiveToken</LogonType><RunLevel>LeastPrivilege</RunLevel></Principal></Principals>
  <Settings><MultipleInstancesPolicy>Parallel</MultipleInstancesPolicy><DisallowStartIfOnBatteries>false</DisallowStartIfOnBatteries><StopIfGoingOnBatteries>false</StopIfGoingOnBatteries><Enabled>true</Enabled><ExecutionTimeLimit>PT12H</ExecutionTimeLimit><Priority>5</Priority></Settings>
  <Actions Context="Author"><Exec><Command>$env:WINDIR\System32\conhost.exe</Command><Arguments>$arg</Arguments></Exec></Actions>
</Task>
"@
}
# L'ouverture automatique de Windows est coupée tant que la surveillance est active, puis remise comme avant ($prev)
function Set-Watch([bool]$on) {
    $sid = Get-SessionSid; $ap = "Registry::HKEY_USERS\$sid\Software\Microsoft\Windows\CurrentVersion\Explorer\AutoplayHandlers"
    $sv = New-Object -ComObject Schedule.Service; $sv.Connect(); $fo = $sv.GetFolder('\'); $cur = Get-Watch
    if ($on) {
        $lg = New-Object Diagnostics.Eventing.Reader.EventLogConfiguration $WatchLog; if (-not $lg.IsEnabled) { $lg.IsEnabled = $true; $lg.SaveChanges() }
        $prev = $(if ($cur) { $cur.Prev } else { $v = (Get-ItemProperty -LiteralPath $ap -ErrorAction SilentlyContinue).DisableAutoplay; if ($null -eq $v) { 'absent' } else { [string][int]$v } })
        [void]$fo.RegisterTask($WatchName, (Get-WatchXml $sid $prev), 6, $sid, $null, 3)
        if (-not (Test-Path -LiteralPath $ap)) { [void](New-Item -Path $ap -Force -ErrorAction Stop) }
        [void](New-ItemProperty -LiteralPath $ap -Name DisableAutoplay -Value 1 -PropertyType DWord -Force -ErrorAction Stop)
    } else {
        try { $fo.DeleteTask($WatchName, 0) } catch { if (Get-Watch) { throw } }
        if ($cur) {
            if ($cur.Prev -match '^\d$') { [void](New-ItemProperty -LiteralPath $ap -Name DisableAutoplay -Value ([int]$cur.Prev) -PropertyType DWord -Force) }
            else { Remove-ItemProperty -LiteralPath $ap -Name DisableAutoplay -ErrorAction SilentlyContinue }
        }
    }
}
# Dossier du logiciel déplacé : la surveillance suit
function Repair-Watch { $k = Get-Watch; if ($k -and $k.Path -and $k.Path -ne $WatchScript -and (Test-OldCopy $k.Path)) { Set-Watch $true } }
# Proposée une seule fois, à la première ouverture
function Show-WatchIntro {
    if ($Cfg.WatchAsked -or (Test-KeyDrive) -or (Get-Watch)) { return }
    $Cfg.WatchAsked = $true; Save-Cfg
    $q = "Surveiller les clés USB ?`n`nDès qu'une clé ou un disque USB est branché, Diagnostic PC la vérifie automatiquement, même s'il est fermé, et vous dit si elle est sûre avant que vous l'ouvriez.`n`nPour cela, une tâche est ajoutée à Windows, et les clés ne s'ouvrent plus automatiquement. Rien ne tourne quand aucune clé n'est branchée.`n`nVous pouvez changer d'avis dans Paramètres, « Surveillance des clés USB »."
    if ((Show-Message $q 'Question' 'YesNo' 'Activer (conseillé)' 'Ne pas activer') -ne 'Yes') { return }
    try { Set-Watch $true } catch { [void](Show-Message ("La surveillance n'a pas pu être activée :`n`n" + $_.Exception.Message) 'Error') }
}
function Add-WatchGroup {
    $g = New-SetGroup 0xE88E 'Surveillance des clés USB'
    if (Test-KeyDrive) { Add-SetRow $g 'Pas possible depuis une clé' 'Copiez le logiciel sur le PC pour activer la surveillance.' $null; return }
    $sw = New-Object System.Windows.Controls.Primitives.ToggleButton; $sw.Style = $Win.FindResource('Switch'); $sw.IsChecked = [bool](Get-Watch)
    $sw.Add_Click({
        param($s, $e) $on = [bool]$s.IsChecked
        if (-not $on -and (Show-Message "Couper la surveillance des clés USB ?`n`nC'est fortement déconseillé : une clé piégée ne sera plus signalée quand vous la branchez, et Windows pourra de nouveau l'ouvrir automatiquement.`n`nVous pourrez toujours vérifier une clé manuellement dans l'onglet Clé USB." 'Warning' 'YesNo' 'Couper quand même' 'Garder active' -Danger) -ne 'Yes') { $s.IsChecked = $true; return }
        try { Set-Watch $on } catch { [void](Show-Message ("Windows a refusé le changement :`n`n" + $_.Exception.Message) 'Error') }
        $s.IsChecked = [bool](Get-Watch)
    })
    Add-SetRow $g 'Vérifier chaque clé dès qu''elle est branchée' 'Fortement conseillé. Une fenêtre s''affiche en bas à droite, même si le logiciel est fermé : fichiers visibles et cachés, pièges connus, puis antivirus de Windows.' $sw
    $bx = New-AppsButton 'Voir un exemple' $null { try { Start-Process "$env:WINDIR\System32\conhost.exe" -ArgumentList ('--headless powershell.exe -NoProfile -STA -ExecutionPolicy Bypass -File "' + $WatchScript + '" -Apercu') } catch {} }
    Add-SetRow $g 'Ce que vous verrez' 'Rien n''est supprimé automatiquement : en cas de danger, vous pouvez éjecter la clé ou voir le détail.' $bx
    Add-SetRow $g 'Ses limites' 'Windows rend la clé accessible dès le branchement : attendez le résultat avant de l''ouvrir. Au-delà de 100 Go de fichiers, l''antivirus est laissé au choix. Une fausse clé qui se fait passer seulement pour un clavier n''est pas détectée.' $null
}
function Add-RemGroup {
    Read-Rem
    $g = New-SetGroup 0xEA8F 'Rappel'
    Add-SetRow $g 'Me rappeler de faire un diagnostic' 'Une petite fenêtre s''affiche en bas à droite de l''écran. Rien ne se lance sans votre clic, et le logiciel n''a pas besoin d''être ouvert.' (New-RemChoice 'Every' @(@('never', 'Jamais'), @('day', 'Tous les jours'), @('week', 'Toutes les semaines'), @('month', 'Tous les mois'), @('quarter', 'Tous les 3 mois'), @('half', 'Tous les 6 mois'))) -Below
    if ($script:Rem.Every -eq 'never') { return }
    if ($script:Rem.Every -eq 'week') { Add-SetRow $g 'Jour de la semaine' '' (New-RemChoice 'Dow' @(@(1, 'Lun'), @(2, 'Mar'), @(3, 'Mer'), @(4, 'Jeu'), @(5, 'Ven'), @(6, 'Sam'), @(7, 'Dim'))) }
    elseif ($script:Rem.Every -ne 'day') { Add-SetRow $g 'Jour du mois' '' (New-RemStep 'Dom' $(if ($script:Rem.Dom -eq 1) { '1er' } else { [string]$script:Rem.Dom }) 1) }
    Add-SetRow $g 'Heure' 'Si le PC est éteint à cette heure-là, le rappel s''affiche quand il est rallumé.' (New-RemStep 'Time' (Format-Hour $script:Rem.Time) 30)
    $bx = New-AppsButton 'Voir un exemple' $null { try { Start-Process "$env:WINDIR\System32\conhost.exe" -ArgumentList ('--headless powershell.exe -NoProfile -STA -ExecutionPolicy Bypass -File "' + $RemScript + '" -Apercu') } catch {} }
    $nx = $(if ($script:RemNext) { $script:RemNext.ToString('dddd d MMMM yyyy à HH:mm', $FrCulture) } else { 'inconnu' })
    $ds = 'Pas de rappel si un diagnostic a déjà été fait le jour même.'
    try { if ((New-Object IO.DriveInfo ($RemScript.Substring(0, 1))).DriveType -eq 'Removable') { $ds += ' La clé USB doit être branchée à ce moment-là.' } } catch {}
    Add-SetRow $g "Prochain rappel : $nx" $ds $bx
}
function Show-Settings { Render-Settings; Show-View 'vSet'; $U.SetScroll.ScrollToTop() }
function Render-Settings {
    $U.SetPanel.Children.Clear()
    $U.SetSub.Text = 'Cliquez sur une catégorie pour l''ouvrir. Chaque changement est enregistré immédiatement, à côté de vos rapports.'

    $g = New-SetGroup 0xE7E8 'Démarrage'
    Add-SetRow $g 'Page affichée à l''ouverture' 'La présentation, ou directement l''onglet de votre choix.' (New-SetChoice 'StartTab' @(@('welcome', 'Accueil'), @('diag', 'Diagnostic'), @('upd', 'Mises à jour'), @('apps', 'Applications'), @('start', 'Démarrage'), @('dup', 'Doublons'), @('pc', 'Fiche du PC'), @('users', 'Comptes'), @('rep', 'Rapports'), @('disk', 'Disques'), @('usb', 'Clé USB'))) -Below

    Add-SetRow $g 'Raccourci sur le Bureau' 'Il ouvre le logiciel sans aucune fenêtre noire, contrairement au fichier « Diagnostic PC.bat ».' (New-AppsButton 'Créer le raccourci' $null { New-DesktopLink })

    Add-MenuGroup
    Add-WatchGroup

    $g = New-SetGroup 0xE9D9 'Diagnostic'
    Add-SetRow $g 'Recherche de virus' 'Mise à jour de l''antivirus et analyse rapide. Conseillé : laissez-la activée.' (New-SetSwitch 'StepVirus')
    Add-SetRow $g 'Vitesse Internet' 'Environ 15 secondes. À couper si votre connexion est limitée (partage 4G).' (New-SetSwitch 'StepSpeed')
    Add-SetRow $g 'Mises à jour' 'Recherche des mises à jour des logiciels, de Windows et des pilotes.' (New-SetSwitch 'StepUpd')
    Add-SetRow $g 'Fichiers en double' 'Compare vos dossiers personnels. Peut être long s''ils sont remplis.' (New-SetSwitch 'StepDup')
    Add-SetRow $g 'Fichiers de Windows' 'Demande à Windows s''il a repéré des fichiers système endommagés.' (New-SetSwitch 'StepWin')
    Add-SetRow $g 'Bon à savoir' 'L''état de santé du PC est toujours vérifié. Une étape coupée est indiquée dans le rapport et ne compte pas dans la note.' $null

    Add-RemGroup

    $g = New-SetGroup 0xE9F9 'Rapports'
    Add-SetRow $g 'Nombre de rapports à garder' 'Pour chaque PC. Les plus anciens partent à la Corbeille après chaque diagnostic.' (New-SetChoice 'RepKeep' @(@(0, 'Tous'), @(5, '5'), @(10, '10'), @(20, '20'), @(50, '50')))

    $g = New-SetGroup 0xE8C8 'Doublons'
    Add-SetRow $g 'Taille minimale des fichiers' 'Plus c''est grand, plus l''analyse est rapide.' (New-SetChoice 'DupMin' @(@(1, '1 Mo'), @(5, '5 Mo'), @(10, '10 Mo'), @(50, '50 Mo'), @(100, '100 Mo')))
    $ba = New-AppsButton 'Ajouter un dossier' $null {
        Add-Type -AssemblyName System.Windows.Forms
        $fd = New-Object System.Windows.Forms.FolderBrowserDialog; $fd.Description = 'Dossier à ne jamais analyser'; $fd.ShowNewFolderButton = $false
        if ($fd.ShowDialog() -eq 'OK' -and $fd.SelectedPath) {
            $p = $fd.SelectedPath; if ($p.Length -gt 3) { $p = $p.TrimEnd('\') }
            if (@($Cfg.DupExcl) -notcontains $p) { Set-CfgValue 'DupExcl' (@($Cfg.DupExcl) + $p) }
            Render-Settings
        }
        $fd.Dispose()
    }
    Add-SetRow $g 'Dossiers à ignorer' 'Eux et leurs sous-dossiers ne sont jamais analysés, ici comme pendant le diagnostic.' $ba
    Add-SetRow $g 'Dossiers ignorés' '' (New-SetList 'DupExcl' @($Cfg.DupExcl | ForEach-Object { , @($_, $_) }) 'Aucun pour l''instant.') -Below

    $g = New-SetGroup 0xE895 'Mises à jour'
    Add-SetRow $g 'Point de restauration' 'La case est cochée d''avance dans l''onglet Mises à jour. Conseillé.' (New-SetSwitch 'UpdRestore')
    Add-SetRow $g 'Logiciels à ne jamais proposer' '' (New-SetList 'UpdIgnore' @($Cfg.UpdIgnore | ForEach-Object { , @([string]$_.Id, [string]$_.Nom) }) 'Aucun. Cliquez sur « Ignorer » à côté d''un logiciel dans l''onglet Mises à jour.') -Below

    $g = New-SetGroup 0xE8EA 'Téléphone'
    Add-SetRow $g 'Durée du lien du QR code' 'Passé ce délai, la page n''est plus accessible depuis le téléphone.' (New-SetChoice 'ShareMin' @(@(5, '5 min'), @(15, '15 min'), @(30, '30 min'), @(60, '1 heure')))

    $g = New-SetGroup 0xE790 'Apparence'
    Add-SetRow $g 'Mode d''affichage' 'En mode automatique, l''affichage change selon l''heure du PC.' (New-SetChoice 'Theme' @(@('dark', 'Nuit'), @('light', 'Jour'), @('auto', 'Automatique')))
    if ($Cfg.Theme -eq 'auto') {
        Add-SetRow $g 'Le mode jour commence à' '' (New-SetHour 'DayStart')
        Add-SetRow $g 'Le mode nuit commence à' '' (New-SetHour 'NightStart')
    }
    Add-SetRow $g 'Animations' 'Électrocardiogramme, fondus et reflets. Sans elles, le logiciel est encore plus léger.' (New-SetSwitch 'Anim')
    Add-SetRow $g 'Taille de la police' 'Agrandit les textes, les boutons et la fenêtre.' (New-SetChoice 'TextSize' @(@(100, 'Normale'), @(110, 'Grande'), @(120, 'Très grande')))

    $g = New-SetGroup 0xE946 'À propos'
    $seal = $null; try { $seal = Get-Content -LiteralPath (Join-Path $ScriptDir 'sceau.json') -Raw -Encoding UTF8 -ErrorAction Stop | ConvertFrom-Json } catch {}
    $bv = New-AppsButton 'Vérifier les fichiers' $null { Test-ToolSeal }
    $st = $(if ($seal) { "Empreinte de la clé : $($seal.Empreinte), scellée le $(([datetime]$seal.Date).ToString('dd/MM/yyyy à HH:mm'))." } else { 'Clé pas encore scellée.' })
    Add-SetRow $g "Diagnostic PC $Version" "$st`n© $((Get-Date).Year) $Author, tous droits réservés." $bv
    Add-SetRow $g 'Nouvelle version du logiciel' $(if ($script:SelfText) { $script:SelfText } else { "Version installée : $Version. Rien ne s'installe sans votre accord." }) (New-AppsButton 'Chercher maintenant' $null { if (-not $script:SelfTask) { Start-SelfCheck $false } })
    Add-SetRow $g 'Quoi de neuf ?' 'Ce qui a changé dans cette version.' (New-AppsButton 'Voir les nouveautés' $null { Open-News })
    Add-SetRow $g 'Chercher à chaque ouverture' 'Le logiciel regarde sur GitHub s''il existe une nouvelle version et vous propose de l''installer. Aucun rapport n''est envoyé.' (New-SetSwitch 'SelfCheck')
    $bp = New-Object System.Windows.Controls.StackPanel; $bp.Orientation = 'Horizontal'
    foreach ($f in @(@('Rapports', (Join-Path $Root 'Rapports')), @('Sauvegardes du logiciel', (Join-Path (Split-Path -Parent $Root) 'MAJ')))) {
        if (-not (Test-Path -LiteralPath $f[1])) { continue }
        $b = New-AppsButton $f[0] $f[1] { param($s, $e) try { Start-Process explorer.exe -ArgumentList ('"' + [string]$s.Tag + '"') } catch {} }
        $b.Margin = $(if ($bp.Children.Count) { '8,0,0,0' } else { '0' }); [void]$bp.Children.Add($b)
    }
    Add-SetRow $g 'Ouvrir un dossier' 'Vos rapports, et les anciennes versions du logiciel.' $bp
}
# Compare les fichiers du logiciel à leur empreinte enregistrée, avec les mêmes fonctions que le moteur
function Test-ToolSeal {
    try {
        $tk = $null; $er = $null; $ast = [System.Management.Automation.Language.Parser]::ParseFile($Engine, [ref]$tk, [ref]$er)
        foreach ($f in $ast.FindAll({ param($n) $n -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -in 'Get-KeySeal', 'Get-SealPrint' }, $false)) { . ([scriptblock]::Create($f.Extent.Text)) }
        $seal = Get-Content -LiteralPath (Join-Path $ScriptDir 'sceau.json') -Raw -Encoding UTF8 -ErrorAction Stop | ConvertFrom-Json
        $h = Get-KeySeal $Root; $now = Get-SealPrint $h
        if ($now -eq $seal.Empreinte) { [void](Show-Message "Tous les fichiers du logiciel sont intacts.`n`nEmpreinte : $now" 'Information'); return }
        $bad = @()
        foreach ($k in $h.Keys) { $o = $seal.Fichiers.PSObject.Properties[$k]; if (-not $o) { $bad += "•  $k (ajouté)" } elseif ($o.Value -ne $h[$k]) { $bad += "•  $k (modifié)" } }
        foreach ($o in $seal.Fichiers.PSObject.Properties) { if (-not $h.Contains($o.Name)) { $bad += "•  $($o.Name) (absent)" } }
        [void](Show-Message ("Des fichiers ont changé depuis le dernier scellement :`n`n" + (@($bad | Select-Object -First 10) -join "`n")) 'Warning')
    } catch { [void](Show-Message ('Vérification impossible : ' + $_.Exception.Message) 'Error') }
}
$U.BtnSetReset.Add_Click({
    if ((Show-Message "Remettre tous les réglages par défaut ?`n`nLes dossiers et logiciels ignorés sont oubliés, le rappel est arrêté et le menu contextuel est retiré. La surveillance des clés USB reste comme elle est, et vos rapports ne sont pas touchés." 'Question' 'YesNo' 'Remettre par défaut' 'Annuler') -ne 'Yes') { return }
    $d = New-Cfg; $d.SeenVer = $Cfg.SeenVer; $d.WatchAsked = $true; $d.MenuAsked = $true; foreach ($k in @($d.Keys)) { $Cfg[$k] = $d[$k] }
    if ($script:Rem.Every -ne 'never') { $script:Rem = @{ Every = 'never'; Time = 1080; Dow = 1; Dom = 1 }; [void](Save-Rem) }
    if (Test-Menu) { try { Set-Menu $false } catch {} }
    Save-Cfg; $U.UpdRestore.IsChecked = $true; Set-UiScale; Update-Theme; Render-Settings
})

# =====================================================================
#  Onglet « Clé USB » : analyse complète et formatage (moteur dans CleUsb.ps1)
# =====================================================================
. (Join-Path $ScriptDir 'CleUsb.ps1')
$UsbCommon = [IO.File]::ReadAllText((Join-Path $ScriptDir 'CleUsb.ps1'))
$UsbSync = [hashtable]::Synchronized(@{ Status = ''; Pct = 0; Cancel = $false })
$script:UsbTask = $null; $script:UsbKeys = $null; $script:UsbRes = $null; $script:UsbResKey = $null; $script:UsbForm = $null; $script:UsbNote = $null; $script:UsbSig = ''
# Lettres intouchables : Windows, et le disque d'où tourne ce logiciel
$UsbProtect = [string[]]@(@($env:SystemDrive, $Root.Substring(0, 2), [string]$UsbDrive) | Where-Object { $_ -match '^[A-Za-z]:$' } | ForEach-Object { $_.ToUpper() } | Select-Object -Unique)
$UsbLvl = @{
    'Critique'  = @{ Fg = '#F87171'; Bg = '#33232A'; Titre = 'Dangereux : à traiter' }
    'Attention' = @{ Fg = '#FBBF24'; Bg = '#2F2A1E'; Titre = 'À vérifier' }
    'Info'      = @{ Fg = '#CFE3DB'; Bg = '#28282C'; Titre = 'Pour information' }
}
# Où en est l'analyse : étape, élément en cours, compteurs et temps écoulé
function Get-UsbProgress($t0) {
    $e = [math]::Min(4, [math]::Max(1, [int]$UsbSync.Etape)); $l = ([string]$UsbSync.Status) -split "`n"
    $s = "Étape $e sur 4 : $(('contrôle de l''appareil', 'contrôle des fichiers', 'signature des programmes', 'analyse antivirus')[$e - 1])"
    if ($e -in 2, 3 -and $l.Count -gt 1) { $s += "`n" + ($l[1] -replace '[\u202A-\u202E\u2066-\u2069]', '□') } elseif ($e -eq 4) { $s += "`nMicrosoft Defender analyse le contenu de la clé, archives comprises." }
    $n = [int]$UsbSync.Alertes
    return $s + "`n$([int]$UsbSync.Nb) fichier$(if ([int]$UsbSync.Nb -gt 1) { 's' }) contrôlé$(if ([int]$UsbSync.Nb -gt 1) { 's' })  ·  $(if ($n) { "$n anomalie$(if ($n -gt 1) { 's' }) détectée$(if ($n -gt 1) { 's' })" } else { 'aucune anomalie à ce stade' })  ·  $(((Get-Date) - $t0).ToString('mm\:ss'))"
}
$usbTimer = New-Object System.Windows.Threading.DispatcherTimer; $usbTimer.Interval = [TimeSpan]::FromMilliseconds(250)
$usbTimer.Add_Tick({
    $t = $script:UsbTask; if (-not $t) { $usbTimer.Stop(); return }
    $x = [string]$UsbSync.Status; if ($t.Kind -eq 'format') { $x += "`n" + ((Get-Date) - $t.T0).ToString('mm\:ss') + ' écoulées' }
    if ($t.Kind -eq 'scan') { $x = Get-UsbProgress $t.T0 }
    $U.UsbLoadText.Text = $x
    if ($t.Kind -eq 'scan') { $U.UsbBar.Value = [int]$UsbSync.Pct }
    if (-not $t.H.IsCompleted) { return }
    $usbTimer.Stop(); $script:UsbTask = $null
    $res = $null; $err = ''
    try { $r = $t.PS.EndInvoke($t.H); if ($r.Count) { $res = $r[-1] }; if (-not $res -and $t.PS.Streams.Error.Count) { $err = $t.PS.Streams.Error[0].Exception.Message } }
    catch { $err = $_.Exception.Message; if ($_.Exception.InnerException) { $err = $_.Exception.InnerException.Message } }
    try { $t.PS.Dispose(); $t.RS.Dispose() } catch {}
    if ($t.Lock) { $t.Lock.Dispose() }
    $U.UsbLoading.Visibility = 'Collapsed'; $U.UsbScroll.Visibility = 'Visible'; $U.BtnUsbRefresh.IsEnabled = $true
    Update-DiagLock
    & $t.Done $res $err
})
function Start-UsbTask([string]$kind, [string]$title, [string]$code, [object[]]$argv, [scriptblock]$done) {
    if ($script:UsbTask) { return }
    $UsbSync.Status = ''; $UsbSync.Pct = 0; $UsbSync.Etape = 0; $UsbSync.Nb = 0; $UsbSync.Alertes = 0; $UsbSync.Cancel = $false
    $rs = [RunspaceFactory]::CreateRunspace(); $rs.ApartmentState = 'STA'; $rs.Open(); $rs.SessionStateProxy.SetVariable('S', $UsbSync)
    $ps = [PowerShell]::Create(); $ps.Runspace = $rs
    [void]$ps.AddScript($UsbCommon).AddStatement().AddScript($code)
    foreach ($a in $argv) { [void]$ps.AddArgument($a) }
    $U.UsbLoadTitle.Text = $title; $U.UsbLoadText.Text = ''; $U.UsbBar.Value = 0; $U.UsbBar.IsIndeterminate = ($kind -ne 'scan')
    $U.BtnUsbStop.Visibility = $(if ($kind -eq 'scan') { 'Visible' } else { 'Collapsed' }); $U.BtnUsbStop.IsEnabled = $true; $U.BtnUsbStop.Content = 'Arrêter l''analyse'
    $U.UsbScroll.Visibility = 'Collapsed'; $U.UsbLoading.Visibility = 'Visible'; $U.BtnUsbRefresh.IsEnabled = $false
    $script:UsbTask = @{ Kind = $kind; PS = $ps; RS = $rs; H = $ps.BeginInvoke(); Done = $done; T0 = (Get-Date); Lock = $(if ($kind -ne 'list') { New-Object Threading.Mutex($false, 'Global\DiagnosticPC_Usb') }) }   # ce verrou dit à la surveillance de ne pas s'en mêler
    Update-DiagLock
    $usbTimer.Start()
}
$U.BtnUsbStop.Add_Click({ $UsbSync.Cancel = $true; $U.BtnUsbStop.IsEnabled = $false; $U.BtnUsbStop.Content = 'Arrêt en cours…' })
function Get-UsbSig { try { return (@([IO.DriveInfo]::GetDrives() | ForEach-Object { $_.Name + $_.DriveType }) -join ',') } catch { return '' } }
# Clé branchée ou retirée : la liste se met à jour seule tant que l'onglet est affiché
$usbWatch = New-Object System.Windows.Threading.DispatcherTimer; $usbWatch.Interval = [TimeSpan]::FromSeconds(2)
$usbWatch.Add_Tick({
    if ($U.vUsb.Visibility -ne 'Visible') { $usbWatch.Stop(); return }
    if (-not $script:UsbTask -and $U.DlgOverlay.Visibility -ne 'Visible' -and (Get-UsbSig) -ne $script:UsbSig) { Load-Usb }
})
function Show-Usb {
    Sync-Tab 'TabUsb'; Show-View 'vUsb'; $usbWatch.Start()
    if ($script:UsbTask) { return }
    if ($null -eq $script:UsbKeys -or (Get-UsbSig) -ne $script:UsbSig) { Load-Usb } else { Render-Usb }
}
function Load-Usb {
    $script:UsbSig = Get-UsbSig; $script:UsbSafe = Read-UsbSafe $UsbSafeFile   # la surveillance a pu vérifier une clé entre-temps
    Start-UsbTask 'list' 'Recherche des clés USB…' 'param($p) [pscustomobject]@{ Keys = @(Get-UsbKeys $p | ForEach-Object { $_ }) }' @(, $UsbProtect) {
        param($res, $err)
        if (-not $res) { $script:UsbKeys = @(); $script:UsbNote = @{ Ok = $false; Text = 'Lecture des clés impossible : ' + $err } } else { $script:UsbKeys = @($res.Keys) }
        $ids = @($script:UsbKeys | ForEach-Object { $_.Uid })
        if ($script:UsbResKey -and $ids -notcontains $script:UsbResKey.Uid) { $script:UsbRes = $null; $script:UsbResKey = $null }
        if ($script:UsbForm -and $ids -notcontains $script:UsbForm.Key.Uid) { $script:UsbForm = $null }
        Render-Usb
    }
}
$U.BtnUsbRefresh.Add_Click({ $script:UsbNote = $null; Load-Usb })
function New-UsbButton([string]$t, $tag, [scriptblock]$click, [string]$style = 'Ghost') {
    $b = New-Object System.Windows.Controls.Button; $b.Style = $Win.FindResource($style); $b.Content = $t; $b.MinHeight = 32; $b.FontSize = 13; $b.Padding = '12,0'
    $b.Tag = $tag; $b.VerticalAlignment = 'Center'; $b.Margin = '10,0,0,0'; $b.Add_Click($click); return $b
}
function Get-UsbName($k) {
    $p = @($k.Parts | Where-Object { $_.Lettre })[0]
    if ($p) { return ($p.Lettre + '  ' + $(if ($p.Label) { $p.Label } else { $k.Nom })) }; return $k.Nom
}
function Start-UsbScan($k) {
    $script:UsbRes = $null; $script:UsbForm = $null; $script:UsbNote = $null; $script:UsbResKey = $k
    Start-UsbTask 'scan' "Analyse complète de $(Get-UsbName $k)" 'param($k, $p) $r = Invoke-UsbScan $k $S; $r | Add-Member Clef @(Get-UsbKeys $p | ForEach-Object { $_ } | Where-Object { $_.Uid -eq $k.Uid })[0] -PassThru' @($k, $UsbProtect) {
        param($res, $err)
        if (-not $res) { $script:UsbResKey = $null; $script:UsbNote = @{ Ok = $false; Text = 'L''analyse a échoué : ' + $err } } else {
            $script:UsbRes = $res
            # Clé sûre : analyse finie, antivirus compris, rien de dangereux ni à vérifier
            if ($res.Clef) {
                $safe = Test-UsbClean $res
                if ($safe -or -not $res.Arrete) { Set-UsbSafe $res.Clef $safe }
                $script:UsbKeys = @($script:UsbKeys | ForEach-Object { if ($_.Uid -eq $res.Clef.Uid) { $res.Clef } else { $_ } })
            }
        }
        Render-Usb; $U.UsbScroll.ScrollToTop()
    }
}
function Render-Usb {
    $P = $U.UsbPanel; $P.Children.Clear()
    $keys = @($script:UsbKeys | Where-Object { $_ })
    $U.UsbSub.Text = 'Analysez tous les fichiers d''une clé, visibles ou cachés, et formatez-la si besoin. L''analyse ne modifie rien.'
    if ($script:UsbNote) {
        $c = $(if ($script:UsbNote.Ok) { New-Card '#21312B' '#2E8F72' } else { New-Card '#33232A' '#8A3B3B' })
        $c.Child = (Text $script:UsbNote.Text 14 $(if ($script:UsbNote.Ok) { '#CDEFE2' } else { '#F87171' }) 'SemiBold'); [void]$P.Children.Add($c)
    }
    if (-not $keys.Count) {
        $c = New-Card; $c.Padding = '20,22'; $sp = New-Object System.Windows.Controls.StackPanel
        $g = New-DupGlyph 0xE88E '#8C8C91' 30; $g.HorizontalAlignment = 'Center'; [void]$sp.Children.Add($g)
        $x = Text 'Aucune clé USB branchée' 15 '#EBEBEC' 'SemiBold'; $x.HorizontalAlignment = 'Center'; $x.Margin = '0,10,0,2'; [void]$sp.Children.Add($x)
        $x = Text 'Branchez une clé : elle apparaît ici automatiquement.' 13 '#A3A3A8'; $x.HorizontalAlignment = 'Center'; [void]$sp.Children.Add($x)
        $c.Child = $sp; [void]$P.Children.Add($c); return
    }
    foreach ($k in $keys) {
        $b = New-AppsRow
        $gl = New-DupGlyph 0xE88E '#F0F4F2' 24; $gl.Margin = '6,0,16,0'; Add-AppsCell $b $gl 0
        $sp = New-Object System.Windows.Controls.StackPanel
        $hd = New-Object System.Windows.Controls.WrapPanel
        [void]$hd.Children.Add((Text (Get-UsbName $k) 15 '#EBEBEC' 'SemiBold'))
        if ($k.Externe) { $bd = New-UpdBadge 'DISQUE EXTERNE' '#CFE3DB' '#28282C'; $bd.Margin = '10,0,0,0'; [void]$hd.Children.Add($bd) }
        Add-UsbBadge $hd $k
        [void]$sp.Children.Add($hd)
        $vis = @($k.Parts | Where-Object { $_.Lettre }); $inf = @($k.Nom, (Format-UsbSize $k.Taille))
        if ($vis.Count) { $inf += $(if ($vis[0].FS) { $vis[0].FS } else { 'format inconnu' }); if ($vis[0].FS) { $inf += "$(Format-UsbSize $vis[0].Libre) libres" } }
        if ($vis.Count -gt 1) { $inf += "partitions : $(($vis | ForEach-Object { $_.Lettre }) -join ' ')" }
        $h = @($k.Parts | Where-Object { -not $_.Lettre -and -not $_.Reserve }).Count; if ($h) { $inf += "$h partition(s) cachée(s)" }
        $x = Text ($inf -join '   ·   ') 12.5 '#B2B2B7'; $x.Margin = '0,3,0,0'; [void]$sp.Children.Add($x)
        if ($k.Bloque) { $x = Text ('Formatage impossible. ' + $k.Bloque) 12.5 '#FBBF24'; $x.Margin = '0,3,0,0'; [void]$sp.Children.Add($x) }
        Add-AppsCell $b $sp 1
        $rt = New-Object System.Windows.Controls.StackPanel; $rt.Orientation = 'Horizontal'
        [void]$rt.Children.Add((New-UsbButton 'Analyser' $k { param($s, $e) Start-UsbScan $s.Tag } 'Primary'))
        $fb = New-UsbButton 'Formater…' $k { param($s, $e) Open-UsbForm $s.Tag }; $fb.IsEnabled = -not $k.Bloque; [void]$rt.Children.Add($fb)
        Add-AppsCell $b $rt 2
        [void]$P.Children.Add($b)
        if ($script:UsbForm -and $script:UsbForm.Key.Uid -eq $k.Uid) { Render-UsbForm }
        if ($script:UsbRes -and $script:UsbResKey.Uid -eq $k.Uid) { Render-UsbResult }
    }
}
function Render-UsbResult {
    $P = $U.UsbPanel; $r = $script:UsbRes; $it = @($r.Items | Where-Object { $_.Etat -ne 'ok' })
    $nc = @($it | Where-Object { $_.Niveau -eq 'Critique' }).Count; $na = @($it | Where-Object { $_.Niveau -eq 'Attention' }).Count
    $full = -not $r.Arrete -and $r.Defender -in 'sain', 'menaces'
    if ($nc) { $c = New-Card '#33232A' '#8A3B3B'; $t = "✕  $nc élément(s) dangereux sur cette clé"; $fg = '#F87171'; $d = 'N''ouvrez aucun fichier de cette clé avant d''avoir traité ces éléments. Le plus sûr : copiez vos documents, puis formatez toute la clé.' }
    elseif ($r.Arrete) { $c = New-Card '#2F2A1E' '#616165'; $t = '⚠  Analyse arrêtée avant la fin'; $fg = '#FBBF24'; $d = 'Les résultats ci-dessous sont incomplets.' }
    elseif (-not $full) { $c = New-Card '#2F2A1E' '#616165'; $t = '⚠  Analyse incomplète'; $fg = '#FBBF24'; $d = $(if ($r.Defender -eq 'indisponible') { 'L''antivirus de Windows n''est pas actif sur ce PC : les fichiers ont été contrôlés, mais il faut aussi analyser la clé avec votre antivirus.' } else { 'L''antivirus de Windows n''a pas pu finir l''analyse de la clé. Relancez-la ; si cela recommence, ouvrez Sécurité Windows.' }) }
    elseif ($na) { $c = New-Card '#2F2A1E' '#616165'; $t = "⚠  Aucun virus trouvé, mais $na élément(s) à vérifier"; $fg = '#FBBF24'; $d = 'Rien de reconnu comme dangereux. Regardez quand même les éléments ci-dessous.' }
    else { $c = New-Card '#21312B' '#2E8F72'; $t = '✓  Aucun risque trouvé sur cette clé'; $fg = '#CDEFE2'; $d = 'Aucune analyse ne peut garantir 100 % : restez prudent avec une clé que vous ne connaissez pas.' }
    $sp = New-Object System.Windows.Controls.StackPanel; [void]$sp.Children.Add((Text $t 15.5 $fg 'SemiBold'))
    $x = Text $d 13 '#CBCBD0'; $x.Margin = '0,4,0,0'; [void]$sp.Children.Add($x)
    $df = @{ sain = 'antivirus : rien trouvé'; menaces = 'antivirus : menaces trouvées'; erreur = 'antivirus : pas terminé'; indisponible = 'antivirus : non disponible'; 'non fait' = 'antivirus : non effectué' }[[string]$r.Defender]
    $s = "$($r.Fichiers) fichiers et $($r.Dossiers) dossiers vérifiés ($(Format-UsbSize $r.Octets)), dont $($r.Caches) caché(s)  ·  $df  ·  $([TimeSpan]::FromSeconds($r.Duree).ToString('mm\:ss'))"
    if ($r.Programmes) { $s += "  ·  $($r.Programmes) programme(s), dont $($r.NonSignes) sans signature" }
    $x = Text $s 12.5 '#B2B2B7'; $x.Margin = '0,6,0,0'; [void]$sp.Children.Add($x)
    $c.Child = $sp; $c.Margin = '0,4,0,10'; [void]$P.Children.Add($c)
    foreach ($lv in 'Critique', 'Attention', 'Info') {
        $grp = @($r.Items | Where-Object { $_.Niveau -eq $lv }); if (-not $grp.Count) { continue }
        $L = $UsbLvl[$lv]; $h = Text "$($L.Titre)  ($($grp.Count))" 15 $L.Fg 'SemiBold'; $h.Margin = '0,8,0,8'; [void]$P.Children.Add($h)
        foreach ($i in ($grp | Select-Object -First 200)) {
            $b = New-AppsRow; $sp = New-Object System.Windows.Controls.StackPanel
            [void]$sp.Children.Add((Text ($i.Nom -replace '[\u202A-\u202E\u2066-\u2069]', '□') 13.5 '#EBEBEC' 'SemiBold'))
            if ($i.Path) { $x = Text ($i.Path -replace '[\u202A-\u202E\u2066-\u2069]', '□') 12 '#A3A3A8'; $x.Margin = '0,2,0,0'; [void]$sp.Children.Add($x) }
            $x = Text $i.Pourquoi 12.5 '#CBCBD0'; $x.Margin = '0,3,0,0'; [void]$sp.Children.Add($x)
            if ($i.Msg) { $x = Text $i.Msg 12.5 $(if ($i.Etat -eq 'ok') { '#CDEFE2' } else { '#F87171' }) 'SemiBold'; $x.Margin = '0,3,0,0'; [void]$sp.Children.Add($x) }
            Add-AppsCell $b $sp 1
            if ($i.Path -and $i.Etat -ne 'ok') {
                $rt = New-Object System.Windows.Controls.StackPanel; $rt.Orientation = 'Horizontal'
                if ($i.Path -match '^[A-Za-z]:') { [void]$rt.Children.Add((New-UsbButton 'Ouvrir l''emplacement' $i { param($s, $e) try { Start-Process explorer.exe -ArgumentList ('/select,"' + $s.Tag.Path + '"') } catch {} })) }
                if ($i.Kind -eq 'hiddir') { [void]$rt.Children.Add((New-UsbButton 'Rendre visible' $i { param($s, $e) $i = $s.Tag; try { Show-UsbHidden $i.Path; $i.Etat = 'ok'; $i.Msg = 'Visible dans l''Explorateur.' } catch { $i.Msg = 'Impossible : ' + $_.Exception.Message }; Render-Usb })) }
                if ($i.Kind -eq 'file' -and $lv -ne 'Info') { [void]$rt.Children.Add((New-UsbButton 'Supprimer' $i { param($s, $e) Remove-UsbItem $s.Tag } 'Danger')) }
                if ($rt.Children.Count) { Add-AppsCell $b $rt 2 }
            }
            [void]$P.Children.Add($b)
        }
        if ($grp.Count -gt 200) { [void]$P.Children.Add((Text "… et $($grp.Count - 200) autre(s)." 13 '#A3A3A8')) }
    }
}
function Remove-UsbItem($i) {
    if ((Show-Message "Supprimer ce fichier de la clé ?`n`n$($i.Path)`n`nIl est supprimé définitivement : une clé USB n'a pas de Corbeille." 'Warning' 'YesNo' 'Supprimer' 'Annuler' -Danger) -ne 'Yes') { return }
    try { Remove-UsbFile $i.Path; $i.Etat = 'ok'; $i.Msg = 'Supprimé.' }
    catch { if (Test-Path -LiteralPath $i.Path) { $i.Msg = 'Pas supprimé : ' + $_.Exception.Message } else { $i.Etat = 'ok'; $i.Msg = 'N''est plus sur la clé.' } }
    Render-Usb
}

# --- Formatage : réglages, lettre à taper, puis confirmation
function Open-UsbForm($k) {
    if ($script:UsbForm -and $script:UsbForm.Key.Uid -eq $k.Uid) { $script:UsbForm = $null; Render-Usb; return }
    $vis = @($k.Parts | Where-Object { $_.Lettre })
    $script:UsbNote = $null
    # Partition cachée, illisible ou absente : seul « toute la clé » remet tout à neuf
    $whole = -not $vis.Count -or @($k.Parts).Count -gt 1 -or $k.NonAlloue -gt 1GB
    $script:UsbForm = @{ Key = $k; Whole = [bool]$whole; Letter = $(if ($vis.Count) { $vis[0].Lettre } else { '' }); FS = 'exFAT'; Label = $(if ($vis.Count) { $vis[0].Label } else { '' }); Full = $false }
    Render-Usb
}
function New-UsbChoice([string]$name, $opts, $cur) {
    $w = New-Object System.Windows.Controls.WrapPanel
    foreach ($o in $opts) {
        $r = New-Object System.Windows.Controls.RadioButton; $r.Style = $Win.FindResource('Seg'); $r.GroupName = "usb$name"; $r.Content = [string]$o[1]; $r.Margin = '0,0,6,4'
        $r.Tag = @{ N = $name; V = $o[0] }; $r.IsChecked = ([string]$cur -eq [string]$o[0])
        $r.Add_Checked({ param($s, $e) $f = $script:UsbForm; $f[$s.Tag.N] = $s.Tag.V; Render-Usb })
        [void]$w.Children.Add($r)
    }
    return $w
}
function Render-UsbForm {
    $f = $script:UsbForm; $k = $f.Key; $vis = @($k.Parts | Where-Object { $_.Lettre })
    $c = New-Card '#29292C' '#8A3B3B'; $c.Padding = '16,6'; $c.Margin = '0,0,0,10'; $g = New-Object System.Windows.Controls.StackPanel; $c.Child = $g
    $sizeOf = $(if ($f.Whole) { $k.Taille } else { @($vis | Where-Object { $_.Lettre -eq $f.Letter })[0].Taille })
    $fmts = @(Get-UsbFormats $sizeOf | ForEach-Object { $_ }); if (@($fmts | ForEach-Object { $_.Id }) -notcontains $f.FS) { $f.FS = 'exFAT' }
    if ($vis.Count) {
        $op = @(, @($true, 'Toute la clé')); $op += , @($false, $(if ($vis.Count -gt 1) { 'Une seule partition' } else { "Seulement $($vis[0].Lettre)" }))
        Add-SetRow $g 'Quoi formater' $(if ($f.Whole) { 'Efface tout, même les partitions cachées, et recrée une seule partition. Conseillé après un virus.' } else { 'Vide seulement cette partition. Les partitions cachées restent.' }) (New-UsbChoice 'Whole' $op $f.Whole)
        if (-not $f.Whole -and $vis.Count -gt 1) { Add-SetRow $g 'Partition' '' (New-UsbChoice 'Letter' @($vis | ForEach-Object { , @($_.Lettre, "$($_.Lettre) $($_.Label)") }) $f.Letter) }
    }
    $aide = @($fmts | Where-Object { $_.Id -eq $f.FS })[0].Aide; if ($sizeOf -gt 32GB) { $aide += ' FAT32 n''est pas proposé : Windows le limite à 32 Go.' }
    Add-SetRow $g 'Format' $aide (New-UsbChoice 'FS' @($fmts | ForEach-Object { , @($_.Id, $_.Nom) }) $f.FS)
    $tb = New-Object System.Windows.Controls.TextBox; $tb.Width = 220; $tb.Height = 36; $tb.FontSize = 13.5; $tb.Padding = '8,0'; $tb.VerticalContentAlignment = 'Center'; $tb.BorderBrush = (Brush '#555558'); $tb.BorderThickness = 1
    $tb.MaxLength = $(if ($f.FS -eq 'NTFS') { 32 } else { 11 }); $lb = [string]$f.Label; if ($lb.Length -gt $tb.MaxLength) { $lb = $lb.Substring(0, $tb.MaxLength) }; $tb.Text = $lb; $f.Label = $lb
    $tb.Add_TextChanged({ param($s, $e) $script:UsbForm.Label = $s.Text })
    Add-SetRow $g 'Nom de la clé' "$($tb.MaxLength) caractères au maximum. Peut rester vide." $tb
    Add-SetRow $g 'Méthode' $(if ($f.Full) { 'Réécrit toute la clé et repère les zones endommagées. Peut durer plusieurs heures et ne s''arrête pas en route.' } else { 'Quelques secondes. Suffisant pour repartir d''une clé vide.' }) (New-UsbChoice 'Full' @(@($false, 'Rapide'), @($true, 'Complète')) $f.Full)
    # Lettre à taper : évite de se tromper de clé
    $word = $(if ($f.Letter) { $f.Letter } else { 'EFFACER' }); $f.Word = $word
    $w = New-Object System.Windows.Controls.StackPanel; $w.Orientation = 'Horizontal'
    $go = New-UsbButton 'Formater' $null { Start-UsbFormat } 'DangerFill'; $go.IsEnabled = $false; $go.MinHeight = 36
    $cf = New-Object System.Windows.Controls.TextBox; $cf.Width = 110; $cf.Height = 36; $cf.FontSize = 13.5; $cf.Padding = '8,0'; $cf.VerticalContentAlignment = 'Center'; $cf.BorderBrush = (Brush '#555558'); $cf.BorderThickness = 1; $cf.Tag = $go
    $cf.Add_TextChanged({ param($s, $e) $s.Tag.IsEnabled = ($s.Text.Trim().TrimEnd(':') -ieq ([string]$script:UsbForm.Word).TrimEnd(':')) })
    [void]$w.Children.Add($cf); [void]$w.Children.Add($go)
    [void]$w.Children.Add((New-UsbButton 'Annuler' $null { $script:UsbForm = $null; Render-Usb }))
    $f.Go = $go; $f.Confirm = $cf
    Add-SetRow $g "Tapez $word pour confirmer" 'Tout ce qui est effacé est perdu : copiez d''abord ce que vous voulez garder.' $w
    [void]$U.UsbPanel.Children.Add($c)
}
function Start-UsbFormat {
    $f = $script:UsbForm; if (-not $f) { return }; $k = $f.Key
    $what = $(if ($f.Whole) { "TOUTE la clé « $(Get-UsbName $k) »" } else { "la partition $($f.Letter)" })
    $used = ($k.Parts | Where-Object { $f.Whole -or $_.Lettre -eq $f.Letter } | ForEach-Object { if ($_.FS) { $_.Taille - $_.Libre } else { 0 } } | Measure-Object -Sum).Sum
    $q = "Effacer $what ?`n`nAppareil : $($k.Nom), $(Format-UsbSize $k.Taille)$(if ($k.Externe) { ' (disque externe)' })`nContenu effacé : environ $(Format-UsbSize $used)`nNouveau format : $($f.FS), $(if ($f.Full) { 'méthode complète' } else { 'méthode rapide' })`n`nC'est définitif : aucun fichier ne pourra être récupéré par ce logiciel."
    if ((Show-Message $q 'Warning' 'YesNo' 'Tout effacer' 'Annuler' -Danger) -ne 'Yes') { return }
    $script:UsbRes = $null; $script:UsbResKey = $null; $script:UsbForm = $null; $script:UsbNote = $null
    Start-UsbTask 'format' "Formatage de $(Get-UsbName $k)" 'param($n, $u, $l, $w, $fs, $lb, $fu, $p) Invoke-UsbFormat $n $u $l $w $fs $lb $fu $p $S' @($k.Num, $k.Uid, $f.Letter, [bool]$f.Whole, $f.FS, [string]$f.Label, [bool]$f.Full, $UsbProtect) {
        param($res, $err)
        $script:UsbNote = $(if ($res) { @{ Ok = $true; Text = "✓  Clé formatée : $($res.Lettre) $(if ($res.Label) { "« $($res.Label) », " })$($res.FS), $(Format-UsbSize $res.Taille).$(if ($res.Note) { "`n" + $res.Note })" } } else { @{ Ok = $false; Text = 'Le formatage n''a pas abouti : ' + $err } })
        [void]$Win.Dispatcher.BeginInvoke([Action] { Load-Usb }, [System.Windows.Threading.DispatcherPriority]::Background)
    }
}

# =====================================================================
#  Nouvelle version du logiciel (moteur dans MajLogiciel.ps1)
# =====================================================================
. (Join-Path $ScriptDir 'MajLogiciel.ps1')
$SelfCommon = [IO.File]::ReadAllText((Join-Path $ScriptDir 'MajLogiciel.ps1'))
$script:SelfTask = $null; $script:SelfRel = $null; $script:SelfText = ''; $script:SelfBtn = $null
$selfTimer = New-Object System.Windows.Threading.DispatcherTimer; $selfTimer.Interval = [TimeSpan]::FromMilliseconds(300)
$selfTimer.Add_Tick({
    $t = $script:SelfTask; if (-not $t) { $selfTimer.Stop(); return }
    if (-not $t.H.IsCompleted) { return }
    $selfTimer.Stop(); $res = $null; $err = ''
    try { $r = $t.PS.EndInvoke($t.H); if ($r.Count) { $res = $r[-1] }; if (-not $res -and $t.PS.Streams.Error.Count) { $err = $t.PS.Streams.Error[0].Exception.Message } }
    catch { $err = $_.Exception.Message; if ($_.Exception.InnerException) { $err = $_.Exception.InnerException.Message } }
    try { $t.PS.Dispose(); $t.RS.Dispose() } catch {}
    $script:SelfTask = $null; Update-DiagLock
    & $t.Done $res $err
})
function Start-SelfTask([string]$kind, [string]$code, [object[]]$argv, [scriptblock]$done) {
    if ($script:SelfTask) { return }
    $rs = [RunspaceFactory]::CreateRunspace(); $rs.Open(); $ps = [PowerShell]::Create(); $ps.Runspace = $rs
    [void]$ps.AddScript($SelfCommon).AddStatement().AddScript($code); foreach ($a in $argv) { [void]$ps.AddArgument($a) }
    $script:SelfTask = @{ Kind = $kind; PS = $ps; RS = $rs; H = $ps.BeginInvoke(); Done = $done }
    Update-DiagLock; $selfTimer.Start()
}
function Test-SelfNewer($rel) { if (-not $rel) { return $false }; $a = ConvertTo-SelfVer ([string]$rel.Tag); $b = ConvertTo-SelfVer $Version; return [bool]($a -and $b -and $a -gt $b) }
function Update-SelfBadge {
    $new = Test-SelfNewer $script:SelfRel
    $U.BtnNewVer.Visibility = $(if ($new) { 'Visible' } else { 'Collapsed' }); $U.BtnNewVer.IsEnabled = $true
    if ($new) { $U.BtnNewVer.Content = "Nouvelle version  ·  $($script:SelfRel.Tag)" }
}
# $quiet : recherche automatique, sans aucun message
function Start-SelfCheck([bool]$quiet) {
    $script:SelfQuiet = $quiet
    Start-SelfTask 'check' 'Get-SelfRelease' @() {
        param($res, $err)
        if ($res -and $res.Etat -in 'ok', 'aucune') {
            $script:SelfRel = $res.Rel
        }
        Update-SelfBadge
        $script:SelfText = $(if (-not $res) { 'La recherche a échoué. ' + $err } elseif (Test-SelfNewer $script:SelfRel) { "La version $($script:SelfRel.Tag) est disponible." } elseif ($res.Etat -eq 'ok') { "Vous avez la dernière version ($Version)." } else { $res.Texte })
        # Trouvée à l'ouverture : proposée tout de suite, sauf si une action ou un message est déjà en cours (le bouton du haut reste là)
        if ($script:SelfQuiet -and (Test-SelfNewer $script:SelfRel) -and $U.DlgOverlay.Visibility -ne 'Visible' -and -not ($script:Running -or $script:UpdTask -or $script:DupTask -or $script:AppsTask -or $script:UsbTask -or $script:DiskTask)) { Show-SelfUpdate }
        if (-not $script:SelfQuiet) { if (Test-SelfNewer $script:SelfRel) { Show-SelfUpdate } else { [void](Show-Message $script:SelfText $(if ($res -and $res.Etat -ne 'erreur') { 'Information' } else { 'Warning' })) } }
        if ($U.vSet.Visibility -eq 'Visible') { Render-Settings }
    }
}
function Show-SelfUpdate {
    if (-not (Test-SelfNewer $script:SelfRel) -or $script:SelfTask) { return }
    if ($script:Running -or $script:UpdTask -or $script:DupTask -or $script:AppsTask -or $script:UsbTask -or $script:DiskTask) { [void](Show-Message "Une opération est en cours.`n`nAttendez qu'elle se termine, puis installez la nouvelle version." 'Information'); return }
    $n = [string]$script:SelfRel.Notes; if ($n.Length -gt 600) { $n = $n.Substring(0, 600) + '…' }
    $q = "Installer la version $($script:SelfRel.Tag) ?`n`n" + $(if ($n) { "$n`n`n" }) + 'Vos rapports et vos réglages sont gardés. Le logiciel se ferme, puis se rouvre automatiquement.'
    if ((Show-Message $q 'Question' 'YesNo' 'Installer' 'Plus tard') -ne 'Yes') { return }
    $U.BtnNewVer.Content = 'Installation…'; $U.BtnNewVer.IsEnabled = $false
    Start-SelfTask 'install' 'param($r, $root, $cur) Install-SelfUpdate $r $root $cur' @($script:SelfRel, $Root, $Version) {
        param($res, $err)
        if ($res -and $res.Ok) { Restart-Self; return }
        Update-SelfBadge
        [void](Show-Message ("La nouvelle version n'a pas pu être installée : $($err.TrimEnd('. ')).`n`nVous pouvez continuer avec la version $Version.") 'Error')
    }
}
# Le nouveau logiciel attend la fermeture de celui-ci, puis s'ouvre avec les mêmes droits
function Get-SelfRestart {
    # Commande en clair : une commande codée serait prise pour celle d'un virus, par ce logiciel comme par un antivirus
    return '--headless powershell.exe -NoProfile -STA -WindowStyle Hidden -ExecutionPolicy Bypass -File "' + (Join-Path $ScriptDir 'Interface.ps1') + '" -UsbDrive ' + $ScriptDir.Substring(0, 2) + ' -WaitPid ' + $PID
}
function Restart-Self {
    try { Start-Process conhost.exe -ArgumentList (Get-SelfRestart) -ErrorAction Stop; $Win.Close() }
    catch { [void](Show-Message 'La nouvelle version est installée. Fermez le logiciel, puis relancez-le.' 'Information') }
}
$U.BtnNewVer.Add_Click({ Show-SelfUpdate })
# À chaque ouverture, en arrière-plan : la fenêtre s'affiche sans attendre la réponse
$selfAuto = New-Object System.Windows.Threading.DispatcherTimer; $selfAuto.Interval = [TimeSpan]::FromSeconds(2)
$selfAuto.Add_Tick({ $selfAuto.Stop(); if ($Cfg.SelfCheck -and -not $script:SelfTask) { Start-SelfCheck $true } })

# =====================================================================
#  Nouveautés : l'onglet n'apparaît qu'à la première ouverture d'une nouvelle version
#  (et depuis Paramètres → À propos). La version la plus récente est en premier.
# =====================================================================
$News = @(
    @{
        Ver = 'v6.01'; Titre = 'Des clés USB mieux suivies et des textes plus clairs'
        Items = @(
            , @('fix', '« Voir le détail » ouvre une fenêtre', "Avant : rien ne s'affichait après un clic, car la demande d'autorisation de Windows restait cachée.`nMaintenant : une fenêtre s'ouvre aussitôt et présente chaque anomalie : le fichier concerné, son emplacement et la raison. Vous pouvez ouvrir l'emplacement, supprimer le fichier, copier le détail ou relancer l'analyse.")
            , @('better', 'L''analyse d''une clé s''affiche en direct', "Avant : la fenêtre apparaissait après plusieurs secondes et n'indiquait presque rien.`nMaintenant : elle s'ouvre dès le branchement. Elle montre le modèle, le format et l'espace utilisé, les cinq étapes de l'analyse, le fichier en cours, le nombre d'anomalies et le temps écoulé. L'onglet Clé USB donne aussi ces informations.")
            , @('better', 'Des textes plus professionnels', "Les messages, les conseils et le mode d'emploi ont été réécrits au vouvoiement, avec des phrases plus précises.")
        )
    }
    @{
        Ver = 'v6.0'; Titre = 'Un nouveau look, noir et menthe'
        Items = @(
            , @('better', 'Un nouveau logo', "Une ligne de pouls vert menthe sur un carré noir très arrondi.")
            , @('better', 'Toute l''interface dans le même style', "Avant : du bleu électrique et des coins peu arrondis.`nMaintenant : un noir doux, des formes très arrondies et une seule couleur vive, le vert menthe, pour les boutons et l'onglet ouvert. Le mode jour, les rappels, la fenêtre des clés USB et la page pour téléphone suivent.")
            , @('better', 'Recherche des mises à jour plus rapide', "Avant : les logiciels d'abord, puis Windows.`nMaintenant : les deux en même temps, dans l'onglet Mises à jour comme dans le diagnostic.")
            , @('better', 'Test de vitesse Internet plus léger', "Avant : jusqu'à 600 Mo téléchargés sur une connexion rapide.`nMaintenant : la mesure s'arrête dès que le débit est stable. Sur une connexion limitée (partage de téléphone), elle n'est pas faite du tout.")
            , @('better', 'Connexion mieux gérée', "Quand le premier serveur du test de vitesse ne répond pas, le suivant est essayé après 6 secondes au lieu de 20, et sa mesure est bien plus juste. Si le serveur de Microsoft ne répond pas, un second essai évite d'annoncer à tort « Pas d'Internet ». Le téléchargement d'une nouvelle version est aussi réessayé s'il est coupé.")
            , @('better', 'Des textes plus lisibles', "Les titres, les textes et les petits logos sont en blanc cassé. L'orange veut toujours dire « à vérifier », et le rouge « problème ».")
        )
    }
    @{
        Ver = 'v5.02'; Titre = 'Un nouveau look bleu électrique'
        Items = @(
            , @('new', 'Doublons : accès direct au fichier', "Avant : un gros bouton « Ouvrir l'emplacement » au bout de la ligne.`nMaintenant : un petit logo dossier juste à côté du nom. Un clic ouvre le dossier, ou montre le fichier à l'endroit où il se trouve. La copie gardée a le sien aussi, pour comparer les deux avant de supprimer.")
            , @('new', 'Le logo ramène à l''accueil', "Cliquez sur le logo, en haut à gauche, pour revenir à la page d'accueil depuis n'importe quel onglet. Si un diagnostic est en cours, il continue : le bouton « Diagnostic » vous ramène là où vous en étiez.")
            , @('better', 'Nouvelles couleurs', "Avant : graphite et sarcelle.`nMaintenant : anthracite et bleu électrique, avec des boutons bleus bien visibles. Le vert est réservé à ce qui va bien. Le mode jour, les rappels, la fenêtre des clés USB et la page pour téléphone suivent les mêmes couleurs.")
            , @('better', 'Formes plus douces', "Cartes, boutons, champs et interrupteurs ont maintenant des coins arrondis, et le menu de gauche est plus lisible.")
        )
    }
    @{
        Ver = 'v5.01'; Titre = 'Les pages officielles de votre BIOS et de vos pilotes'
        Items = @(
            , @('new', 'Liens directs vers le BIOS et les pilotes', "Avant : les liens n'apparaissaient que si le BIOS avait plus d'un an ou si un appareil était en panne.`nMaintenant : ils sont toujours là, avec la version installée à comparer. BIOS, carte mère, carte graphique et matériel Logitech, Razer, SteelSeries ou Corsair. Pour ASUS et MSI, le bouton ouvre la page de votre carte mère quand son modèle est reconnu.`nOù : onglet Mises à jour après une recherche, et résultats du diagnostic.")
            , @('new', 'Menu contextuel proposé à l''ouverture', "Le logiciel vous propose une fois d'ajouter « Diagnostic PC » au clic droit de Windows. Si vous refusez, vous pouvez toujours l'installer dans Paramètres, « Menu contextuel ».")
            , @('better', 'Boutons de suppression en haut', "Avant : « Mettre à la Corbeille » et « Supprimer définitivement » étaient sous la liste, il fallait descendre.`nMaintenant : ils sont au-dessus et restent visibles, dans les traces d'un logiciel comme dans Doublons.")
            , @('better', 'Diagnostic : les étapes finies s''effacent', "Chaque barre terminée disparaît et laisse la place aux étapes qui restent, avec un compteur en haut. Une étape en échec reste affichée.")
            , @('better', 'Accueil plus fin', "Logo, titre et bouton plus petits, tracé plus léger.")
            , @('better', 'Programmes suspects mieux expliqués', "Avant : seul le nom du programme était donné.`nMaintenant : le rapport montre aussi la commande en cause et le programme qui l'a lancée.")
            , @('fix', 'Fausse alerte sur conhost.exe', "Après une mise à jour, le logiciel se relançait avec une commande codée, et le diagnostic suivant la jugeait très suspecte. Il se relance maintenant avec une commande en clair et reconnaît sa propre fenêtre. Les autres conhost.exe restent contrôlés.")
        )
    }
    @{
        Ver = 'v5.0'; Titre = 'Vos clés USB sont vérifiées dès le branchement'
        Items = @(
            , @('new', 'Surveillance des clés USB', "Avant : il fallait ouvrir le logiciel et lancer l'analyse.`nMaintenant : dès que vous branchez une clé, une fenêtre s'ouvre en bas à droite, la vérifie et vous donne le résultat, même si le logiciel est fermé. En cas de danger, un bouton éjecte la clé.`nAttendez le résultat avant d'ouvrir la clé. Réglage : Paramètres, « Surveillance des clés USB ».")
            , @('new', 'Corbeille ou suppression définitive', "Avant : tout partait à la Corbeille.`nMaintenant : dans Doublons et dans les traces laissées par un logiciel, deux boutons. « Mettre à la Corbeille » permet de revenir en arrière. « Supprimer définitivement » efface pour de bon, après une confirmation.")
            , @('new', 'Menu contextuel dans les Paramètres', "Une catégorie rien que pour lui : installez « Diagnostic PC » dans tout le clic droit de Windows et choisissez les commandes à afficher. Avec Windows 11, vous pouvez aussi afficher le menu complet dès le premier clic.")
            , @('better', 'Nouvelle version cherchée à chaque ouverture', "Avant : une fois par jour.`nMaintenant : à chaque ouverture, sans ralentir le lancement. S'il y en a une, le logiciel vous propose de l'installer. Rien ne s'installe sans votre accord.")
            , @('better', 'Page d''accueil', "Seulement le logo, la présentation et le bouton Diagnostic, en plus grand.")
            , @('better', 'Logiciel plus léger', "L'animation de l'accueil s'arrête quand la fenêtre passe à l'arrière-plan, et la mémoire est rendue à Windows après une grosse analyse. La surveillance des clés ne laisse aucun programme ouvert entre deux branchements.")
            , @('fix', 'Textes et alignements', "Fini les « 1 élément(s) » : le logiciel écrit « 1 élément » ou « 3 éléments ». Plusieurs phrases ont été corrigées ou rendues plus claires.")
        )
    }
    @{
        Ver = 'v4.04'; Titre = 'Tout ce qui est à traiter, à portée de clic'
        Items = @(
            , @('new', 'Des boutons pour agir immédiatement', 'À côté de chaque point à traiter, un bouton ouvre directement le bon endroit : le site où télécharger la mise à jour ou le pilote, le réglage de Windows, l''emplacement du fichier ou l''onglet du logiciel.')
            , @('new', 'Cette page', 'Elle s''ouvre après chaque mise à jour du logiciel pour montrer ce qui a changé. Vous la retrouvez dans Paramètres, À propos.')
            , @('new', 'Raccourci sur le Bureau', 'Dans Paramètres, Démarrage. Avec lui, le logiciel s''ouvre sans aucune fenêtre noire.')
            , @('better', 'Résultats : l''important d''abord', 'Les points à traiter arrivent juste après la note. Le résumé vient ensuite, et les catégories qui ont un problème passent devant les autres.')
            , @('better', 'Menu de gauche mieux rangé', 'Les onglets sont classés par thème et s''adaptent à la hauteur de la fenêtre. Les paramètres sont l''engrenage, en bas, à côté du nom du PC.')
            , @('better', 'Accueil plus simple', 'La présentation et le bouton Diagnostic, rien d''autre.')
            , @('better', 'Ouverture plus discrète', 'La fenêtre noire se ferme aussitôt au lieu de rester pendant le chargement.')
            , @('fix', 'Fausse alerte de virus au démarrage', 'Un programme du Microsoft Store que Windows ne laisse pas lire pouvait faire apparaître une ancienne menace dans la liste des programmes au démarrage. Un fichier illisible est maintenant signalé comme tel, et le contrôle continue.')
            , @('fix', 'Note trop sévère', 'Un logiciel de contrôle à distance comme TeamViewer n''est compté qu''une fois, au lieu de trois.')
            , @('fix', 'Mises à jour mal expliquées', 'Quand un logiciel garde son ancienne version après une mise à jour, le message donne les vraies causes possibles et le lien pour la télécharger.')
            , @('fix', 'Rappel et menu clic droit', 'Ils suivent la version la plus récente quand le logiciel change de dossier.')
            , @('fix', 'BIOS et Firefox', 'Le mode de démarrage n''est plus « Inconnu », et les extensions fournies par Firefox lui-même ne sont plus signalées.')
        )
    }
)
$NewsKind = @{ new = @('NOUVEAU', '#B5CEC5', '#252D2B', 0xE710); better = @('AMÉLIORÉ', '#CFE3DB', '#28282C', 0xE74A); fix = @('CORRIGÉ', '#CDEFE2', '#273C35', 0xE73E) }
function Show-News {
    $P = $U.NewsPanel; $P.Children.Clear()
    $U.NewsSub.Text = "Version installée : $Version"
    foreach ($n in $News) {
        $h = Text ("Version $($n.Ver.TrimStart('v'))  ·  $($n.Titre)") 18 '#EBEBEC' 'SemiBold'; $h.Margin = '0,4,0,4'; [void]$P.Children.Add($h)
        foreach ($k in 'new', 'better', 'fix') {
            $l = @($n.Items | Where-Object { $_[0] -eq $k }); if (-not $l.Count) { continue }
            $i = $NewsKind[$k]
            $hp = New-Object System.Windows.Controls.StackPanel; $hp.Orientation = 'Horizontal'; $hp.Margin = '0,16,0,8'
            $g = New-DupGlyph $i[3] $i[1] 15; $g.Margin = '0,0,10,0'; [void]$hp.Children.Add($g)
            [void]$hp.Children.Add((Text $i[0] 13 $i[1] 'SemiBold')); [void]$P.Children.Add($hp)
            foreach ($x in $l) {
                $b = New-Card $i[2]; $b.BorderBrush = (SideEdge $i[1]); $b.BorderThickness = '3,1,1,1'; $b.Padding = '14,10'; $b.Margin = '0,0,0,8'
                $sp = New-Object System.Windows.Controls.StackPanel
                [void]$sp.Children.Add((Text $x[1] 14.5 '#EBEBEC' 'SemiBold'))
                $d = Text $x[2] 13.5 '#CBCBD0'; $d.Margin = '0,4,0,0'; [void]$sp.Children.Add($d)
                $b.Child = $sp; [void]$P.Children.Add($b)
            }
        }
    }
    Show-View 'vNews'; $U.NewsScroll.ScrollToTop()
}
function Open-News { $U.TabNews.Visibility = 'Visible'; if ($U.TabNews.IsChecked) { Show-News } else { $U.TabNews.IsChecked = $true } }
$U.BtnNewsOk.Add_Click({ $U.TabDiag.IsChecked = $true; $U.TabNews.Visibility = 'Collapsed' })
# Nouvelle version ouverte pour la première fois ? Rien au tout premier lancement : il n'y a pas d'« avant »
function Test-NewsDue {
    if ($Cfg.SeenVer -eq $Version) { return $false }
    $r = Join-Path $Root 'Rapports'
    $before = [bool](@($CfgFile, "$r\Historique", "$r\MajLogiciel\precedente") | Where-Object { Test-Path -LiteralPath $_ })
    if (-not $before) { Set-NewsSeen }
    return $before
}
function Set-NewsSeen { $Cfg.SeenVer = $Version; $w = $script:CfgWarned; $script:CfgWarned = $true; Save-Cfg; $script:CfgWarned = $w }   # clé protégée en écriture : sans message

# --- Raccourci sur le Bureau : ouvre le logiciel sans fenêtre noire, et demande les droits administrateur ---
function New-DesktopLink {
    try {
        $dir = [Environment]::GetFolderPath('Desktop')
        try { $x = [string](Get-ItemProperty -LiteralPath ('Registry::HKEY_USERS\' + (Get-SessionSid) + '\Software\Microsoft\Windows\CurrentVersion\Explorer\Shell Folders') -ErrorAction Stop).Desktop; if ($x -and (Test-Path -LiteralPath $x)) { $dir = $x } } catch {}
        $f = Join-Path $dir 'Diagnostic PC.lnk'; $ui = Join-Path $ScriptDir 'Interface.ps1'
        $sh = New-Object -ComObject WScript.Shell
        if (Test-Path -LiteralPath $f) {
            $a = [string]$sh.CreateShortcut($f).Arguments
            if ($a.IndexOf($ui, [StringComparison]::OrdinalIgnoreCase) -ge 0) { [void](Show-Message "Le raccourci est déjà sur le Bureau.`n`nIl ouvre bien cette version du logiciel." 'Information'); return }
            if ($a -notlike '*Interface.ps1*') { throw 'Un autre raccourci porte déjà le nom « Diagnostic PC ».' }
        }
        $l = $sh.CreateShortcut($f)
        $l.TargetPath = "$env:WINDIR\System32\conhost.exe"
        $l.Arguments = '--headless powershell.exe -NoProfile -STA -WindowStyle Hidden -ExecutionPolicy Bypass -File "' + $ui + '" -UsbDrive ' + $ScriptDir.Substring(0, 2)
        $l.WorkingDirectory = $ScriptDir; $l.IconLocation = (Join-Path $ScriptDir 'diagnostic.ico') + ',0'; $l.Description = 'Diagnostic PC'; $l.Save()
        $b = [IO.File]::ReadAllBytes($f); $b[0x15] = $b[0x15] -bor 0x20; [IO.File]::WriteAllBytes($f, $b)   # « Exécuter en tant qu'administrateur »
        [void](Show-Message "Le raccourci est sur le Bureau.`n`nLancez le logiciel avec lui : Windows demande l'autorisation, puis la fenêtre s'ouvre directement." 'Information')
    } catch { [void](Show-Message ("Le raccourci n'a pas pu être créé :`n`n" + $_.Exception.Message) 'Error') }
}

# =====================================================================
#  Onglet « Démarrage » : programmes lancés avec Windows (moteur dans Demarrage.ps1)
# =====================================================================
. (Join-Path $ScriptDir 'Demarrage.ps1')
$StartCommon = [IO.File]::ReadAllText((Join-Path $ScriptDir 'Demarrage.ps1'))
$script:StartTask = $null; $script:StartItems = $null; $script:StartErr = ''; $script:StartChanged = $false
$startTimer = New-Object System.Windows.Threading.DispatcherTimer; $startTimer.Interval = [TimeSpan]::FromMilliseconds(200)
$startTimer.Add_Tick({
    $t = $script:StartTask; if (-not $t) { $startTimer.Stop(); return }
    if (-not $t.H.IsCompleted) { return }
    $startTimer.Stop(); $script:StartTask = $null; $res = $null; $script:StartErr = ''
    try { $r = $t.PS.EndInvoke($t.H); if ($r.Count) { $res = $r[-1] }; if (-not $res -and $t.PS.Streams.Error.Count) { $script:StartErr = $t.PS.Streams.Error[0].Exception.Message } } catch { $script:StartErr = $_.Exception.Message }
    try { $t.PS.Dispose(); $t.RS.Dispose() } catch {}
    $script:StartItems = $(if ($res) { @($res.Items) } else { $null })
    $U.StartBar.IsIndeterminate = $false; $U.StartLoading.Visibility = 'Collapsed'; $U.StartScroll.Visibility = 'Visible'; $U.BtnStartRefresh.IsEnabled = $true
    Render-Start
})
function Load-Start {
    if ($script:StartTask) { return }
    $rs = [RunspaceFactory]::CreateRunspace(); $rs.Open(); $ps = [PowerShell]::Create(); $ps.Runspace = $rs
    [void]$ps.AddScript($StartCommon).AddStatement().AddScript('param($sid, $skip) [pscustomobject]@{ Items = @(Get-StartList $sid $skip | ForEach-Object { $_ }) }').AddArgument((Get-SessionSid)).AddArgument([string[]]@($RemName, $WatchName))
    $U.StartScroll.Visibility = 'Collapsed'; $U.StartLoading.Visibility = 'Visible'; $U.StartBar.IsIndeterminate = $true; $U.BtnStartRefresh.IsEnabled = $false
    $script:StartTask = @{ PS = $ps; RS = $rs; H = $ps.BeginInvoke() }; $startTimer.Start()
}
$U.BtnStartRefresh.Add_Click({ Load-Start })
function Show-Start { Sync-Tab 'TabStart'; Show-View 'vStart'; if (-not $script:StartTask) { Load-Start } }
function Update-StartSub {
    $n = @($script:StartItems).Count; $on = @($script:StartItems | Where-Object { $_.On }).Count
    $U.StartSub.Text = $(if ($null -eq $script:StartItems) { 'Lecture impossible. ' + $script:StartErr } elseif (-not $n) { 'Aucun programme ne se lance avec Windows.' } else { "Actifs au démarrage de Windows : $on sur $n. Coupez ceux dont vous n'avez pas besoin dès l'allumage : rien n'est supprimé, ils s'ouvrent toujours manuellement." })
    $U.StartNote.Visibility = $(if ($script:StartChanged) { 'Visible' } else { 'Collapsed' })
}
function Switch-Start($sw) {
    $i = $sw.Tag; $on = [bool]$sw.IsChecked
    if (-not $on -and $i.Avis -eq 'garder' -and (Show-Message "Couper « $($i.Nom) » au démarrage ?`n`nIl sert à la sécurité, aux mises à jour ou au matériel du PC. Mieux vaut le laisser." 'Warning' 'YesNo' 'Couper quand même' 'Laisser') -ne 'Yes') { $sw.IsChecked = $true; return }
    $err = ''; try { $i.On = [bool](Set-StartItem $i $on); if ($i.On -ne $on) { $err = 'Windows a gardé l''ancien réglage.' } else { $script:StartChanged = $true } } catch { $err = $_.Exception.Message }
    $sw.IsChecked = $i.On; Update-StartSub
    if ($err) { [void](Show-Message "Impossible de changer « $($i.Nom) ». $err" 'Error') }
}
function Render-Start {
    $P = $U.StartPanel; $P.Children.Clear(); Update-StartSub
    $lab = @{ garder = @('À GARDER', '#CDEFE2', '#21312B'); couper = @('PEUT ÊTRE COUPÉ', '#FBBF24', '#2F2A1E'); absent = @('PROGRAMME INTROUVABLE', '#F87171', '#33232A') }
    foreach ($g in @(@('Programmes', @('run', 'dossier', 'store')), @('Lancés par une tâche planifiée', @(, 'tache')))) {
        $l = @($script:StartItems | Where-Object { $_ -and $g[1] -contains $_.Kind }); if (-not $l.Count) { continue }
        [void]$P.Children.Add((New-Heading "$($g[0])  ·  $($l.Count)"))
        foreach ($i in $l) {
            $b = New-AppsRow; $gl = New-DupGlyph $(if ($i.Kind -eq 'tache') { 0xE823 } else { 0xE7E8 }) '#F0F4F2' 22; $gl.Margin = '6,0,16,0'; Add-AppsCell $b $gl 0
            $sp = New-Object System.Windows.Controls.StackPanel; $hd = New-Object System.Windows.Controls.WrapPanel
            $t = Text $i.Nom 15 '#EBEBEC' 'SemiBold'; $t.Margin = '0,0,10,0'; [void]$hd.Children.Add($t)
            if ($i.Avis -and ($i.On -or $i.Avis -eq 'absent')) { $a = $lab[$i.Avis]; [void]$hd.Children.Add((New-UpdBadge $a[0] $a[1] $a[2])) }; [void]$sp.Children.Add($hd)
            $inf = @(); if ($i.Editeur) { $inf += $i.Editeur }; if ($i.Desc -and $i.Desc -ne $i.Nom -and $i.Desc -ne $i.Editeur) { $inf += $i.Desc }
            if ($i.Kind -eq 'store') { $inf += 'Microsoft Store' }; if ($i.Qui -eq 'tous' -and $i.Kind -ne 'tache') { $inf += 'pour tous les comptes' }
            if ($inf.Count) { $x = Text ($inf -join '   ·   ') 12.5 '#B2B2B7'; $x.Margin = '0,3,0,0'; $x.TextWrapping = 'Wrap'; [void]$sp.Children.Add($x) }
            $m = $(if ($i.Absent) { 'Il n''est plus sur ce PC : vous pouvez couper cette ligne sans risque.' } elseif ($i.Mem -gt 0) { "Utilise $(Format-UsbSize $i.Mem) de mémoire en ce moment" } else { '' })
            if ($m) { $x = Text $m 12.5 '#A3A3A8'; $x.Margin = '0,2,0,0'; [void]$sp.Children.Add($x) }
            $sp.ToolTip = $i.Commande; Add-AppsCell $b $sp 1
            $sw = New-Object System.Windows.Controls.Primitives.ToggleButton; $sw.Style = $Win.FindResource('Switch'); $sw.IsChecked = $i.On; $sw.Tag = $i; $sw.Margin = '16,0,0,0'
            $sw.Add_Click({ param($s, $e) Switch-Start $s }); Add-AppsCell $b $sw 2; [void]$P.Children.Add($b)
        }
    }
}

# =====================================================================
#  Onglet « Disques » : optimisation, vérification, réparation (moteur dans Disques.ps1)
# =====================================================================
. (Join-Path $ScriptDir 'Disques.ps1')
$DiskCommon = [IO.File]::ReadAllText((Join-Path $ScriptDir 'Disques.ps1'))
$DiskSync = [hashtable]::Synchronized(@{ Status = ''; Pct = 0; Cancel = $false })
$script:DiskTask = $null; $script:DiskList = $null; $script:DiskNotes = @{}; $script:DiskErr = ''
$DiskFg = @{ ok = '#CDEFE2'; info = '#CFE3DB'; attention = '#FBBF24'; erreur = '#F87171'; arret = '#B2B2B7' }
$diskTimer = New-Object System.Windows.Threading.DispatcherTimer; $diskTimer.Interval = [TimeSpan]::FromMilliseconds(300)
$diskTimer.Add_Tick({
    $t = $script:DiskTask; if (-not $t) { $diskTimer.Stop(); return }
    $x = [string]$DiskSync.Status; $pc = [int]$DiskSync.Pct
    if ($t.Kind -ne 'list') {
        if ($pc) { $x += "  ·  $pc %" }; $x += "`n" + ((Get-Date) - $t.T0).ToString('hh\:mm\:ss') + ' écoulées'
        $U.DiskBar.IsIndeterminate = ($pc -le 0 -or $pc -ge 100); if ($pc) { $U.DiskBar.Value = $pc }
    }
    $U.DiskLoadText.Text = $x
    if (-not $t.H.IsCompleted) { return }
    $diskTimer.Stop(); $script:DiskTask = $null
    $res = $null; $err = ''
    try { $r = $t.PS.EndInvoke($t.H); if ($r.Count) { $res = $r[-1] }; if (-not $res -and $t.PS.Streams.Error.Count) { $err = $t.PS.Streams.Error[0].Exception.Message } }
    catch { $err = $_.Exception.Message; if ($_.Exception.InnerException) { $err = $_.Exception.InnerException.Message } }
    try { $t.PS.Dispose(); $t.RS.Dispose() } catch {}
    $U.DiskBar.IsIndeterminate = $false; $U.DiskLoading.Visibility = 'Collapsed'; $U.DiskScroll.Visibility = 'Visible'; $U.BtnDiskRefresh.IsEnabled = $true
    Update-DiagLock
    if ($t.Kind -eq 'list') { $script:DiskList = $(if ($res) { @($res.Disks) } else { @() }); $script:DiskErr = $err; Render-Disks; return }
    $script:DiskNotes[$t.Key] = $(if ($res) { @{ Etat = [string]$res.Etat; Texte = [string]$res.Texte; Date = (Get-Date) } } else { @{ Etat = 'erreur'; Texte = 'L''opération a échoué. ' + $err; Date = (Get-Date) } })
    [void]$Win.Dispatcher.BeginInvoke([Action] { Load-Disks }, [System.Windows.Threading.DispatcherPriority]::Background)
})
# $stop : l'opération peut être arrêtée sans danger
function Start-DiskTask([string]$kind, [string]$key, [string]$title, [string]$code, [object[]]$argv, [bool]$stop) {
    if ($script:DiskTask) { return }
    $DiskSync.Status = ''; $DiskSync.Pct = 0; $DiskSync.Cancel = $false
    $rs = [RunspaceFactory]::CreateRunspace(); $rs.Open(); $rs.SessionStateProxy.SetVariable('S', $DiskSync)
    $ps = [PowerShell]::Create(); $ps.Runspace = $rs
    [void]$ps.AddScript($DiskCommon).AddStatement().AddScript($code)
    foreach ($a in $argv) { [void]$ps.AddArgument($a) }
    $U.DiskLoadTitle.Text = $title; $U.DiskLoadText.Text = ''; $U.DiskBar.Value = 0; $U.DiskBar.IsIndeterminate = $true
    $U.DiskWarn.Visibility = $(if ($kind -in 'repair', 'windows') { 'Visible' } else { 'Collapsed' })
    $U.BtnDiskStop.Visibility = $(if ($stop) { 'Visible' } else { 'Collapsed' }); $U.BtnDiskStop.IsEnabled = $true; $U.BtnDiskStop.Content = 'Arrêter'
    $U.DiskScroll.Visibility = 'Collapsed'; $U.DiskLoading.Visibility = 'Visible'; $U.BtnDiskRefresh.IsEnabled = $false
    $script:DiskTask = @{ Kind = $kind; Key = $key; PS = $ps; RS = $rs; H = $ps.BeginInvoke(); T0 = (Get-Date) }
    Update-DiagLock
    $diskTimer.Start()
}
$U.BtnDiskStop.Add_Click({ $DiskSync.Cancel = $true; $U.BtnDiskStop.IsEnabled = $false; $U.BtnDiskStop.Content = 'Arrêt en cours…' })
$U.BtnDiskRefresh.Add_Click({ $script:DiskNotes = @{}; Load-Disks })
function Show-Disks { Sync-Tab 'TabDisk'; Show-View 'vDisk'; if (-not $script:DiskTask) { Load-Disks } }
function Load-Disks { Start-DiskTask 'list' '' 'Lecture des disques…' '[pscustomobject]@{ Disks = @(Get-DiskList | ForEach-Object { $_ }) }' @() $false }
function Start-DiskCheck($d) { Start-DiskTask 'check' $d.Lettre "Vérification de $($d.Lettre)" 'param($l, $f) Invoke-DiskCheck $l $f $S' @($d.Lettre, $d.FS) $true }
function Add-DiskNote($sp, [string]$key) {
    $n = $script:DiskNotes[$key]; if (-not $n) { return }
    $x = Text ($n.Date.ToString('HH:mm') + '  ·  ' + $n.Texte) 13 $DiskFg[$n.Etat] 'SemiBold'; $x.Margin = '0,5,0,0'; [void]$sp.Children.Add($x)
}
function Render-Disks {
    $P = $U.DiskPanel; $P.Children.Clear()
    $U.DiskSub.Text = 'Optimisez vos disques, vérifiez qu''ils n''ont pas d''erreurs et réparez-les. Vos fichiers ne sont pas supprimés.'
    if (-not @($script:DiskList).Count) { $c = New-Card '#33232A' '#8A3B3B'; $c.Child = (Text ('Lecture des disques impossible. ' + $script:DiskErr) 14 '#F87171' 'SemiBold'); [void]$P.Children.Add($c) }
    foreach ($d in @($script:DiskList)) {
        $b = New-AppsRow; $gl = New-DupGlyph $(if ($d.Type -eq 'usb') { 0xE88E } else { 0xEDA2 }) '#F0F4F2' 24; $gl.Margin = '6,0,16,0'; Add-AppsCell $b $gl 0
        $sp = New-Object System.Windows.Controls.StackPanel; $hd = New-Object System.Windows.Controls.WrapPanel
        $t = Text ("$($d.Lettre)  " + $(if ($d.Label) { $d.Label } else { 'Disque local' })) 15 '#EBEBEC' 'SemiBold'; $t.Margin = '0,0,10,0'; [void]$hd.Children.Add($t)
        $ty = @{ ssd = 'SSD'; hdd = 'DISQUE DUR'; usb = 'AMOVIBLE' }[$d.Type]; if ($ty) { [void]$hd.Children.Add((New-UpdBadge $ty '#CFE3DB' '#28282C')) }
        if ($d.Systeme) { [void]$hd.Children.Add((New-UpdBadge 'WINDOWS' '#F0F4F2' '#252D2B')) }
        if ($d.Prevu) { [void]$hd.Children.Add((New-UpdBadge 'RÉPARATION PRÉVUE' '#FBBF24' '#2F2A1E')) }
        elseif ($d.Abime) { [void]$hd.Children.Add((New-UpdBadge 'À RÉPARER' '#F87171' '#33232A')) }
        if ($d.Sante -and $d.Sante -notin 'Healthy', 'Unknown') { [void]$hd.Children.Add((New-UpdBadge 'SANTÉ À SURVEILLER' '#F87171' '#33232A')) }
        [void]$sp.Children.Add($hd)
        $inf = @(); if ($d.Nom) { $inf += $d.Nom }; $inf += "$(Format-UsbSize $d.Libre) libres sur $(Format-UsbSize $d.Taille)"; if ($d.FS) { $inf += $d.FS }; if ($null -ne $d.Usure) { $inf += "usure $($d.Usure) %" }
        $x = Text ($inf -join '   ·   ') 12.5 '#B2B2B7'; $x.Margin = '0,3,0,0'; [void]$sp.Children.Add($x)
        $opt = $d.Type -ne 'usb' -and $DiskNtfs -contains $d.FS
        if ($opt) { $x = Text $(if ($d.Optimise) { 'Dernière optimisation : ' + $d.Optimise.ToString('dd/MM/yyyy à HH:mm') } else { 'Dernière optimisation : aucune trace' }) 12.5 '#A3A3A8'; $x.Margin = '0,2,0,0'; [void]$sp.Children.Add($x) }
        Add-DiskNote $sp $d.Lettre; Add-AppsCell $b $sp 1
        $rt = New-Object System.Windows.Controls.WrapPanel; $rt.MaxWidth = 340; $rt.HorizontalAlignment = 'Right'
        $btn = @()
        if ($opt) {
            if ($d.Type -ne 'ssd') { $btn += New-UsbButton 'Fragmentation ?' $d { param($s, $e) $k = $s.Tag; Start-DiskTask 'analyze' $k.Lettre "Analyse de $($k.Lettre)" 'param($l) Invoke-DiskAnalyze $l $S' @(, $k.Lettre) $true } }
            $btn += New-UsbButton $(if ($d.Type -eq 'ssd') { 'Optimiser' } else { 'Défragmenter' }) $d { param($s, $e) $k = $s.Tag; Start-DiskTask 'optimize' $k.Lettre "$($s.Content) $($k.Lettre)" 'param($l, $t) Invoke-DiskOptimize $l $t $S' @($k.Lettre, $k.Type) $true } 'Primary'
        }
        $btn += New-UsbButton 'Vérifier' $d { param($s, $e) Start-DiskCheck $s.Tag }
        if ($d.Prevu) { $btn += New-UsbButton 'Annuler la réparation' $d { param($s, $e) try { Remove-DiskPlanned $s.Tag.Lettre; $script:DiskNotes[$s.Tag.Lettre] = @{ Etat = 'info'; Texte = 'Réparation annulée.'; Date = (Get-Date) } } catch { [void](Show-Message ('Impossible d''annuler : ' + $_.Exception.Message) 'Error') }; Load-Disks } }
        elseif ($UsbProtect -contains $d.Lettre -and -not $d.Systeme -and $d.Type -eq 'usb') { }   # la clé d'où tourne le logiciel : elle ne peut pas être libérée
        else { $btn += New-UsbButton 'Réparer' $d { param($s, $e) Start-DiskRepair $s.Tag } }
        foreach ($q in $btn) { $q.Margin = '8,3,0,3'; [void]$rt.Children.Add($q) }
        Add-AppsCell $b $rt 2; [void]$P.Children.Add($b)
    }
    if (@($script:DiskList | Where-Object { $_.Type -eq 'ssd' }).Count) {
        $x = Text 'Un SSD ne se défragmente pas : cela ne l''accélère pas et cela l''use. « Optimiser » lui envoie la commande TRIM, qui lui signale les zones libérées pour qu''il garde sa vitesse.' 12.5 '#A3A3A8'; $x.Margin = '2,4,0,6'; [void]$P.Children.Add($x)
    }
    [void]$P.Children.Add((New-Heading 'Entretien automatique'))
    $b = New-AppsRow; $gl = New-DupGlyph 0xE895 '#F0F4F2' 22; $gl.Margin = '6,0,16,0'; Add-AppsCell $b $gl 0
    $on = Get-DiskAuto; $sp = New-Object System.Windows.Controls.StackPanel
    [void]$sp.Children.Add((Text 'Laisser Windows optimiser les disques' 14.5 '#EBEBEC' 'SemiBold'))
    $x = Text $(if ($null -eq $on) { 'Cette tâche de Windows est introuvable sur ce PC.' } elseif ($on) { 'Activé. Windows s''en occupe automatiquement, en général une fois par semaine, quand le PC ne sert pas.' } else { 'Désactivé sur ce PC. Conseillé : activez-le, vous n''aurez plus à y penser.' }) 12.5 $(if ($on) { '#A3A3A8' } else { '#FBBF24' }); $x.Margin = '0,3,0,0'; [void]$sp.Children.Add($x)
    Add-AppsCell $b $sp 1
    if ($null -ne $on) {
        $sw = New-Object System.Windows.Controls.Primitives.ToggleButton; $sw.Style = $Win.FindResource('Switch'); $sw.IsChecked = $on; $sw.Margin = '16,0,0,0'
        $sw.Add_Click({ param($s, $e) try { Set-DiskAuto ([bool]$s.IsChecked) } catch { [void](Show-Message ('Windows a refusé le changement : ' + $_.Exception.Message) 'Error') }; Render-Disks }); Add-AppsCell $b $sw 2
    }
    [void]$P.Children.Add($b)
    [void]$P.Children.Add((New-Heading 'Fichiers de Windows'))
    $b = New-AppsRow; $gl = New-DupGlyph 0xE90F '#F0F4F2' 22; $gl.Margin = '6,0,16,0'; Add-AppsCell $b $gl 0
    $sp = New-Object System.Windows.Controls.StackPanel; [void]$sp.Children.Add((Text 'Vérifier et réparer Windows' 14.5 '#EBEBEC' 'SemiBold'))
    $x = Text 'Si Windows plante, affiche des erreurs ou refuse une mise à jour. Remplace les fichiers système endommagés, sans toucher à vos fichiers ni à vos logiciels. 10 à 30 minutes, avec Internet.' 12.5 '#A3A3A8'; $x.Margin = '0,3,0,0'; [void]$sp.Children.Add($x)
    Add-DiskNote $sp 'windows'; Add-AppsCell $b $sp 1
    Add-AppsCell $b (New-UsbButton 'Réparer Windows' $null { Start-WinRepair }) 2; [void]$P.Children.Add($b)
}
function Start-DiskRepair($d) {
    $q = "Réparer le disque $($d.Lettre) ?`n`n"
    if ($d.Systeme) { $q += "Windows est dessus : la réparation est prévue au prochain redémarrage, avant l'ouverture de Windows. Elle peut durer de quelques minutes à plus d'une heure, sans couper le PC." }
    else { $q += "Fermez d'abord les fichiers et les logiciels ouverts sur ce disque : il devient inaccessible pendant la réparation." }
    $q += "`n`nSi le disque est endommagé, copiez d'abord vos fichiers importants."
    if ((Show-Message $q 'Warning' 'YesNo' $(if ($d.Systeme) { 'Prévoir la réparation' } else { 'Réparer' }) 'Annuler') -ne 'Yes') { return }
    Start-DiskTask 'repair' $d.Lettre "Réparation de $($d.Lettre)" 'param($l, $s2) Invoke-DiskRepair $l $s2 $S' @($d.Lettre, [bool]$d.Systeme) $false
}
function Start-WinRepair {
    if ((Show-Message "Réparer les fichiers de Windows ?`n`nCompte 10 à 30 minutes. Le PC reste utilisable, mais ne l'éteins pas avant la fin." 'Question' 'YesNo' 'Réparer' 'Annuler') -ne 'Yes') { return }
    Start-DiskTask 'windows' 'windows' 'Réparation de Windows' 'Invoke-WinRepair $S' @() $false
}

# =====================================================================
#  Menu clic droit de Windows : bureau, fichiers, dossiers et disques. Écrit seulement pour la personne connectée, retiré en un clic.
# =====================================================================
$MenuOpen = Join-Path $ScriptDir 'Ouvrir.ps1'
$MenuDesk = @(@('open', 'Ouvrir Diagnostic PC'), @('diag', 'Faire un diagnostic'), @('upd', 'Mises à jour'), @('apps', 'Désinstaller un logiciel'), @('start', 'Programmes au démarrage'), @('dup', 'Doublons et nettoyage'), @('disk', 'Optimiser ou réparer un disque'), @('usb', 'Vérifier une clé USB'), @('pc', 'Fiche du PC'), @('rep', 'Rapports'), @('set', 'Paramètres'))
$MenuDrive = @(@('usbscan', 'Analyser cette clé USB'), @('diskcheck', 'Vérifier les erreurs'), @('disk', 'Optimiser ou réparer'))
# Commandes affichées : « Ouvrir Diagnostic PC » reste toujours, les autres se choisissent dans les Paramètres
function Get-MenuItems { return , @($MenuDesk | Where-Object { $_[0] -eq 'open' -or @($Cfg.MenuHide) -notcontains $_[0] }) }
function Add-MenuGroup {
    $g = New-SetGroup 0xE700 'Menu contextuel (clic droit)'; $on = Test-Menu
    $sw = New-Object System.Windows.Controls.Primitives.ToggleButton; $sw.Style = $Win.FindResource('Switch'); $sw.IsChecked = $on
    $sw.Add_Click({ param($s, $e) try { Set-Menu ([bool]$s.IsChecked) } catch { [void](Show-Message ("Windows a refusé le changement :`n`n" + $_.Exception.Message) 'Error') }; Render-Settings })
    $ds = 'Ajoutez « Diagnostic PC » au clic droit partout : Bureau, fichiers, dossiers, disques, clés USB, Ce PC, Corbeille et Réseau.'
    if (Test-KeyDrive) { $ds += ' La clé USB doit rester branchée pour qu''il marche.' }
    Add-SetRow $g 'Installer dans tout le menu contextuel' $ds $sw
    if ($on) {
        $wp = New-Object System.Windows.Controls.Primitives.UniformGrid; $wp.Columns = 3
        foreach ($m in $MenuDesk) {
            if ($m[0] -eq 'open') { continue }
            $cb = New-Object System.Windows.Controls.CheckBox; $cb.Content = $m[1]; $cb.Tag = $m[0]; $cb.IsChecked = (@($Cfg.MenuHide) -notcontains $m[0]); $cb.Margin = '0,5,12,5'; $cb.Foreground = (Brush '#EBEBEC'); $cb.FontSize = 13; $cb.VerticalContentAlignment = 'Center'
            $cb.Add_Click({ param($s, $e) $Cfg.MenuHide = @(@($Cfg.MenuHide | Where-Object { $_ -ne $s.Tag }) + $(if (-not $s.IsChecked) { [string]$s.Tag })); Save-Cfg; try { Set-Menu $true } catch { [void](Show-Message ("Windows a refusé le changement :`n`n" + $_.Exception.Message) 'Error') } })
            [void]$wp.Children.Add($cb)
        }
        Add-SetRow $g 'Commandes affichées' 'Décochez celles dont vous ne vous servez pas. Les disques et les clés gardent leurs propres commandes : analyser, vérifier, réparer.' $wp -Below
    }
    if ([Environment]::OSVersion.Version.Build -ge 22000) {
        $sf = New-Object System.Windows.Controls.Primitives.ToggleButton; $sf.Style = $Win.FindResource('Switch'); $sf.IsChecked = (Test-FullMenu)
        $sf.Add_Click({
            param($s, $e)
            try { Set-FullMenu ([bool]$s.IsChecked); [void](Show-Message "C'est enregistré.`n`nLe changement se verra à votre prochaine ouverture de session, ou après un redémarrage du PC." 'Information') } catch { [void](Show-Message ("Windows a refusé le changement :`n`n" + $_.Exception.Message) 'Error') }
            $s.IsChecked = (Test-FullMenu)
        })
        Add-SetRow $g 'Menu complet dès le premier clic' 'Windows 11 range « Diagnostic PC » dans « Afficher plus d''options ». Ce réglage affiche tout le menu directement, pour tous les logiciels.' $sf
    }
}
# Menu complet de Windows 11 : un réglage de Windows, pour la personne connectée
function Get-FullMenuKey { return 'Registry::HKEY_USERS\' + (Get-SessionSid) + '\Software\Classes\CLSID\{86ca1aa0-34aa-4e8b-a509-50c905bae2a2}' }
function Test-FullMenu { return (Test-Path -LiteralPath ((Get-FullMenuKey) + '\InprocServer32')) }
function Set-FullMenu([bool]$on) {
    $k = Get-FullMenuKey
    if ($on) { [void](New-Item -Path "$k\InprocServer32" -Force -ErrorAction Stop); Set-Item -LiteralPath "$k\InprocServer32" -Value '' -ErrorAction Stop }
    elseif (Test-Path -LiteralPath $k) { Remove-Item -LiteralPath $k -Recurse -Force -ErrorAction Stop }
}
function Get-MenuRoots { $h = 'Registry::HKEY_USERS\' + (Get-SessionSid) + '\Software\Classes'; return @('Directory\Background', 'LibraryFolder\Background', '*', 'Directory', 'LibraryFolder', 'CLSID\{20D04FE0-3AEA-1069-A2D8-08002B30309D}', 'CLSID\{645FF040-5081-101B-9F08-00AA002F954E}', 'CLSID\{F02C1A0D-BE21-4350-88B0-7367FC96EF3C}', 'Drive' | ForEach-Object { "$h\$_\shell\DiagnosticPC" }) }   # fonds (bureau, dossiers, bibliothèques), fichiers, dossiers, bibliothèques, Ce PC, Corbeille, Réseau, disques. Pas « Folder » : il cacherait les choix des disques
function Get-MenuOld { $h = 'Registry::HKEY_USERS\' + (Get-SessionSid) + '\Software\Classes'; return @("$h\DesktopBackground\Shell\DiagnosticPC", "$h\Folder\shell\DiagnosticPC") }   # anciens emplacements
function Get-MenuCommand([string]$page, [bool]$drive) {
    # « %1. » : Windows donne « E:\ », et une barre oblique juste avant le guillemet casserait la commande
    return ('"' + $env:WINDIR + '\System32\conhost.exe" --headless powershell.exe -NoProfile -WindowStyle Hidden -ExecutionPolicy Bypass -File "' + $MenuOpen + '" -Page ' + $page + $(if ($drive) { ' -Drive "%1."' }))
}
function Test-Menu { return [bool](@(@(Get-MenuRoots)[0]) + @(Get-MenuOld) | Where-Object { Test-Path -LiteralPath $_ }) }
function Set-Menu([bool]$on) {
    $roots = Get-MenuRoots
    foreach ($r in @($roots) + @(Get-MenuOld)) { if (Test-Path -LiteralPath $r) { Remove-Item -LiteralPath $r -Recurse -Force -ErrorAction Stop } }
    if (-not $on) { return }
    foreach ($r in $roots) {
        $dk = $r -like '*\Drive\shell\*'
        [void](New-Item -Path $r -Force -ErrorAction Stop)
        foreach ($v in @(@('MUIVerb', 'Diagnostic PC'), @('Icon', (Join-Path $ScriptDir 'diagnostic.ico')), @('SubCommands', ''))) { [void](New-ItemProperty -LiteralPath $r -Name $v[0] -Value $v[1] -PropertyType String -Force -ErrorAction Stop) }
        $i = 10
        foreach ($m in $(if ($dk) { $MenuDrive } else { Get-MenuItems })) {
            $k = "$r\shell\$i$($m[0])"; $i++
            [void](New-Item -Path "$k\command" -Force -ErrorAction Stop)
            [void](New-ItemProperty -LiteralPath $k -Name 'MUIVerb' -Value $m[1] -PropertyType String -Force -ErrorAction Stop)
            Set-Item -LiteralPath "$k\command" -Value (Get-MenuCommand $m[0] $dk) -ErrorAction Stop
        }
    }
}
# Proposé une seule fois, à la première ouverture, après la surveillance des clés USB
function Show-MenuIntro {
    if ($Cfg.MenuAsked -or (Test-KeyDrive) -or (Test-Menu)) { return }
    $Cfg.MenuAsked = $true; Save-Cfg
    $q = "Ajouter Diagnostic PC au clic droit ?`n`nUn clic droit sur le Bureau, un fichier, un dossier ou un disque vous proposera « Diagnostic PC » : faire un diagnostic, chercher les mises à jour, vérifier une clé USB, réparer un disque…"
    if ([Environment]::OSVersion.Version.Build -ge 22000 -and -not (Test-FullMenu)) { $q += "`n`nAvec Windows 11, il sera dans « Afficher plus d'options »." }
    $q += "`n`nVous pouvez changer d'avis et choisir les commandes dans Paramètres, « Menu contextuel »."
    if ((Show-Message $q 'Question' 'YesNo' 'Ajouter' 'Non merci') -ne 'Yes') { return }
    try { Set-Menu $true } catch { [void](Show-Message ("Windows a refusé le changement :`n`n" + $_.Exception.Message) 'Error') }
}
# Dossier du logiciel déplacé : le menu suit
function Repair-Menu {
    if (-not (Test-Menu)) { return }
    if (@(Get-ChildItem -LiteralPath ((Get-MenuRoots)[0] + '\shell') -ErrorAction SilentlyContinue).Count -ne (Get-MenuItems).Count -or @(Get-MenuOld | Where-Object { Test-Path -LiteralPath $_ }).Count -or @(Get-MenuRoots | Where-Object { -not (Test-Path -LiteralPath $_) }).Count) { Set-Menu $true; return }   # menu d'une ancienne version : pas présent partout
    $c = [string](Get-Item -LiteralPath ((Get-MenuRoots)[0] + '\shell\10open\command') -ErrorAction Stop).GetValue('')
    if ($c -match '-File "([^"]+)"' -and $Matches[1] -ne $MenuOpen -and (Test-OldCopy $Matches[1])) { Set-Menu $true }
}
# Page demandée par le menu : ouverte tout de suite, ou envoyée par un second lancement quand le logiciel est déjà ouvert
function Open-Page([string]$page, [string]$drive = '') {
    if ($Win.WindowState -eq 'Minimized') { $Win.WindowState = 'Normal' }
    $Win.Topmost = $true; [void]$Win.Activate(); $Win.Topmost = $false
    if ($page -in '', 'open' -or $script:Running -or $U.DlgOverlay.Visibility -eq 'Visible') { return }
    $auto = $page -replace '^(usb|disk)(scan|check)$', '$2'; $tag = $page -replace '^(usb|disk)(scan|check)$', '$1'
    $tab = $TabNames | Where-Object { [string]$U[$_].Tag -eq $tag } | Select-Object -First 1; if (-not $tab -or -not $U[$tab].IsEnabled) { return }
    if ($U.vWelcome.Visibility -eq 'Visible') { Enter-App }
    if (-not $U[$tab].IsChecked) { $U[$tab].IsChecked = $true }
    if ($drive -and $auto -in 'scan', 'check') { $script:MenuAuto = @{ Kind = $auto; Drive = $drive.ToUpper(); End = (Get-Date).AddSeconds(30) }; $menuAutoTimer.Start() }
}
# Analyse demandée depuis un disque : elle démarre dès que la liste est lue (lecture seule)
$menuAutoTimer = New-Object System.Windows.Threading.DispatcherTimer; $menuAutoTimer.Interval = [TimeSpan]::FromMilliseconds(300)
$menuAutoTimer.Add_Tick({
    $m = $script:MenuAuto; if (-not $m -or (Get-Date) -gt $m.End) { $menuAutoTimer.Stop(); return }
    if ($m.Kind -eq 'scan') {
        if ($script:UsbTask -or $null -eq $script:UsbKeys) { return }
        $menuAutoTimer.Stop(); $k = @($script:UsbKeys | Where-Object { @($_.Parts | ForEach-Object { $_.Lettre }) -contains $m.Drive })[0]
        if ($k) { Start-UsbScan $k } else { $script:UsbNote = @{ Ok = $false; Text = "$($m.Drive) n'est pas une clé USB. Pour un disque du PC, utilisez l'onglet Disques." }; Render-Usb }
    } else {
        if ($script:DiskTask -or $null -eq $script:DiskList) { return }
        $menuAutoTimer.Stop(); $d = @($script:DiskList | Where-Object { $_.Lettre -eq $m.Drive })[0]; if ($d) { Start-DiskCheck $d }
    }
})
$pageTimer = New-Object System.Windows.Threading.DispatcherTimer; $pageTimer.Interval = [TimeSpan]::FromMilliseconds(900)
# Un seul appel à Windows par passage, au lieu d'un par page
$PageKeys = [string[]]@($PageEvents.Keys); $PageWaits = [Threading.WaitHandle[]]@($PageKeys | ForEach-Object { $PageEvents[$_] })
$pageTimer.Add_Tick({ $n = [Threading.WaitHandle]::WaitAny($PageWaits, 0); if ($n -ne [Threading.WaitHandle]::WaitTimeout) { Open-Page $PageKeys[$n] } })
$pageTimer.Start()

# --- Badge « clé sûre » : gardé d'une fois sur l'autre, tant que le contenu de la clé ne change pas ---
$UsbSafeFile = Join-Path $Root 'Rapports\Historique\ClesUsb.json'
$script:UsbSafe = Read-UsbSafe $UsbSafeFile
function Set-UsbSafe($k, [bool]$safe) { $script:UsbSafe = Write-UsbSafe $UsbSafeFile $k $safe }
function Add-UsbBadge($hd, $k) {
    $v = $script:UsbSafe[[string]$k.Uid]; if (-not $v) { return }
    $same = $v.Sig -eq (Get-UsbPrint $k); $when = $v.Date.ToString('dd/MM/yyyy à HH:mm')
    $bd = $(if ($same) { New-UpdBadge '✓  CLÉ SÛRE' '#CDEFE2' '#21312B' } else { New-UpdBadge 'À REVÉRIFIER' '#FBBF24' '#2F2A1E' })
    $bd.Margin = '10,0,0,0'; $bd.ToolTip = $(if ($same) { "Analyse complète du $when : aucun risque trouvé." } else { "Son contenu a changé depuis l'analyse du $when." })
    [void]$hd.Children.Add($bd)
    $x = Text $(if ($same) { "vérifiée le $when" } else { "contenu changé depuis le $when" }) 12 '#A3A3A8'; $x.Margin = '8,0,0,0'; [void]$hd.Children.Add($x)
}

# --- Lecture des messages du moteur (10 fois par seconde) ---
function Read-EngineQueue {
    $msg = $null; $n = 0
    while ($n -lt 400 -and $script:Sync.Queue.TryDequeue([ref]$msg)) {
        $n++
        $d = $msg.D
        switch ($msg.T) {
            'phase' {
                Set-Part ([int]$d.No)
                if ($d.No -le 4) { $U.PhaseTitle.Text = ('Partie {0} sur 5  ·  {1}' -f $d.No, $PartNames[$d.No - 1]) }
                else { $U.PhaseTitle.Text = 'Partie 5 sur 5  ·  Exécution des actions choisies' }
                Build-Steps $d.Names
                Set-Bar $U.TotalBar 0; $U.TotalPct.Text = '0 %'
                $U.ResultsPanel.Children.Clear()
                Show-View 'vRun'
            }
            'step'     { Set-Step $d }
            'total'    { Set-Bar $U.TotalBar ([int]$d); $U.TotalPct.Text = "$d %" }
            'activity' {
                $script:ActLabel = [string]$d
                if ($d) { $script:ActStart = Get-Date; $U.ActText.Text = $d; $U.ActPanel.Visibility = 'Visible' }
                else { $U.ActPanel.Visibility = 'Collapsed' }
            }
            'log'      { Add-Log ([string]$d.Text) }
            'result'   { Add-Result $d }
            'alert'    { $U.AlertText.Text = [string]$d; $U.AlertBar.Visibility = 'Visible' }
            'fatal'    { [void](Show-Message ([string]$d) 'Warning') }
            'plan' {
                $script:Actions = @($d)
                Set-Part 5
                Build-Plan
                Show-View 'vPlan'
            }
            'report' {
                $script:GotReport = $true; $script:ResFrom = 'home'
                Set-StopButton $false
                Set-Part 6
                Build-Results $d
                [void](Clear-OldReports)
            }
        }
    }
}
$timer = New-Object System.Windows.Threading.DispatcherTimer
$timer.Interval = [TimeSpan]::FromMilliseconds(100)
$timer.Add_Tick({
    if (-not $script:Running) { $timer.Stop(); return }
    try { Read-EngineQueue } catch { Add-Log ('Erreur d''affichage : ' + $_.Exception.Message) }
    $el = (Get-Date) - $script:T0
    $U.RunTime.Text = 'Temps écoulé : ' + $el.ToString('h\:mm\:ss')
    if ($script:ActLabel -and $script:ActStart) {
        $U.ActText.Text = $script:ActLabel + '   (' + ((Get-Date) - $script:ActStart).ToString('mm\:ss') + ')'
    }
    # Arrêt demandé : le temps qui passe s'affiche à côté du bouton
    if ($script:Stopping -and -not $script:GotReport -and $script:StopAt) {
        $sec = [int]((Get-Date) - $script:StopAt).TotalSeconds
        $U.BtnStop.Content = "Arrêt en cours…  $sec s"
        if ($sec -ge 5) { $U.StopInfo.Text = 'Une opération longue se termine, arrêt forcé à 20 s' }
    }
    # Arrêt demandé mais moteur bloqué dans une opération longue : arrêt immédiat au bout de 20 s
    if ($script:Stopping -and -not $script:GotReport -and $script:StopAt -and ((Get-Date) - $script:StopAt).TotalSeconds -gt 20) {
        $script:StopAt = $null; Stop-EngineNow
    }
    # Fin du moteur : terminé, arrêté ou en erreur
    $state = [string]$script:PS.InvocationStateInfo.State
    if ($state -in 'Completed', 'Failed', 'Stopped') {
        try { Read-EngineQueue } catch {}
        $script:Running = $false; $timer.Stop()
        foreach ($r in $script:PartRows) { Stop-Ecg $r.EL; Stop-Ecg $r.ER }   # plus rien à animer
        $reason = $script:PS.InvocationStateInfo.Reason
        try { $script:PS.Dispose(); $script:RS.Dispose() } catch {}
        # Sentinelle de la clé : arrêtée aussi si le moteur s'est terminé sur une erreur
        if (-not $script:GotReport -and $script:Sync.Guard) { try { $script:Sync.Guard.Stop() } catch {} }
        Set-StopButton $false
        if ($script:GotReport) { $script:UpdStale = $true; Update-HomeInfo }   # l'onglet Mises à jour refera sa recherche
        elseif ($script:Stopping -or $state -eq 'Stopped') {
            $U.HomeMsg.Text = 'Diagnostic arrêté. Rien d''autre n''a été fait. Vous pouvez le relancer quand vous voulez.'
            $U.HomeMsg.Visibility = 'Visible'
            Update-HomeInfo
            Show-Home
        } elseif (-not $script:GotReport) {
            $why = 'cause inconnue'
            if ($reason) { $why = $reason.Message }
            # Le journal est enregistré, sinon il serait perdu au retour à l'accueil
            $logFile = Save-Log ('erreur : ' + $why)
            if ($logFile) {
                $q = "Le diagnostic s'est arrêté à cause d'une erreur`n`n$why`n`nLe journal détaillé est enregistré dans Rapports\Journaux. L'ouvrir ?"
                if ((Show-Message $q 'Error' 'YesNo' 'Ouvrir le journal' 'Fermer') -eq 'Yes') { try { Start-Process notepad.exe -ArgumentList ('"' + $logFile + '"') } catch {} }
                $U.HomeMsg.Text = 'Le diagnostic s''est arrêté à cause d''une erreur. Le journal détaillé est dans Rapports\Journaux\' + (Split-Path -Leaf $logFile) + '.'
            } else {
                [void](Show-Message ("Le diagnostic s'est arrêté à cause d'une erreur :`n`n" + $why) 'Error')
                $U.HomeMsg.Text = 'Le diagnostic s''est arrêté à cause d''une erreur (le journal n''a pas pu être enregistré).'
            }
            $U.HomeMsg.Visibility = 'Visible'
            Show-Home
        }
    }
})

Set-Theme (Test-LightWanted)
try { Repair-Rem } catch {}; try { Repair-Menu } catch {}; try { Repair-Watch } catch {}
Set-UiScale
$newsDue = ($Page -in '', 'open') -and (Test-NewsDue)
if ($newsDue) { Enter-App; Open-News; Set-NewsSeen }
elseif ($Cfg.StartTab -eq 'welcome') { Show-Welcome }
else {
    Enter-App
    $tb0 = $TabNames | Where-Object { [string]$U[$_].Tag -eq $Cfg.StartTab } | Select-Object -First 1
    if ($tb0 -and $tb0 -ne 'TabDiag') { $U[$tb0].IsChecked = $true }
}
if ($PageNames -contains $Page -and $Page -ne 'open') { $Win.Add_ContentRendered({ if (-not $script:PageDone) { $script:PageDone = $true; Open-Page $Page $Drive } }) }
$Win.Add_ContentRendered({
    if ($script:SelfDone) { return }; $script:SelfDone = $true
    # Après l'affichage : surveillance des clés, puis menu contextuel (proposés une seule fois), puis recherche d'une nouvelle version
    [void]$Win.Dispatcher.BeginInvoke([Action] { if (-not $Page) { Show-WatchIntro; Show-MenuIntro }; $selfAuto.Start() }, [System.Windows.Threading.DispatcherPriority]::ApplicationIdle)
})
[void]$Win.ShowDialog()
$clockTimer.Stop()
$timer.Stop()
try { $mutex.ReleaseMutex() } catch {}
