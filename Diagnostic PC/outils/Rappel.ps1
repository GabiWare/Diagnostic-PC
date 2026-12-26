# =====================================================================
#  DIAGNOSTIC PC - rappel
#  © GabiWare · Tous droits réservés
#
#  Petite fenêtre affichée par le Planificateur de tâches de Windows, au
#  rythme choisi dans l'onglet « Paramètres ». Elle n'analyse rien : le
#  diagnostic ne s'ouvre que si on clique sur « Lancer le diagnostic »,
#  et Windows demande alors l'autorisation comme d'habitude.
#  -Apercu : montre la fenêtre sans rien lancer (bouton « Voir un exemple »).
# =====================================================================
param([switch]$Apercu)
$ErrorActionPreference = 'SilentlyContinue'
$ScriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$Root      = Split-Path -Parent $ScriptDir

# Date du dernier diagnostic de ce PC
$last = $null
try {
    $h = @(Get-Content -LiteralPath (Join-Path $Root "Rapports\Historique\$env:COMPUTERNAME.json") -Raw -Encoding UTF8 -ErrorAction Stop | ConvertFrom-Json | ForEach-Object { $_ })
    $last = @($h | ForEach-Object { [datetime]$_.Date } | Sort-Object)[-1]
} catch {}
if (-not $Apercu) {
    if ($last -and $last.Date -eq (Get-Date).Date) { exit }   # déjà fait aujourd'hui
    # Logiciel déjà ouvert (« accès refusé » = ouvert en administrateur)
    $open = $false
    try { [Threading.Mutex]::OpenExisting('Global\DiagnosticPC_Fenetre').Dispose(); $open = $true } catch { $e = $_.Exception; while ($e.InnerException) { $e = $e.InnerException }; if ($e -is [UnauthorizedAccessException]) { $open = $true } }
    if ($open) { exit }
}
$txt = 'Aucun diagnostic n''a encore été fait sur ce PC.'
if ($last) {
    $n = [int]((Get-Date).Date - $last.Date).TotalDays
    $txt = 'Dernier diagnostic : ' + $(if ($n -le 0) { 'aujourd''hui.' } elseif ($n -eq 1) { 'hier.' } else { "il y a $n jours." })
}

# Mode sombre ou jour, comme le logiciel
$light = $false
try {
    $c = Get-Content -LiteralPath (Join-Path $Root 'Rapports\Reglages.json') -Raw -Encoding UTF8 -ErrorAction Stop | ConvertFrom-Json
    if ($c.Theme -eq 'light') { $light = $true }
    elseif ($c.Theme -eq 'auto') {
        $m = (Get-Date).Hour * 60 + (Get-Date).Minute; $a = [int]$c.DayStart; $b = [int]$c.NightStart
        $light = $(if ($a -lt $b) { $m -ge $a -and $m -lt $b } else { $m -ge $a -or $m -lt $b })
    }
} catch {}

Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase
$x = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation" xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="Diagnostic PC · Rappel" Width="430" SizeToContent="Height" WindowStyle="None" ResizeMode="NoResize" AllowsTransparency="True" Background="Transparent"
        ShowActivated="False" Topmost="True" ShowInTaskbar="False" FontFamily="Segoe UI Variable Text, Segoe UI" FontSize="14" UseLayoutRounding="True" TextOptions.TextFormattingMode="Display">
  <Window.Resources>
    <Style x:Key="Btn" TargetType="Button">
      <Setter Property="Cursor" Value="Hand"/><Setter Property="MinHeight" Value="36"/><Setter Property="Padding" Value="16,0"/><Setter Property="BorderThickness" Value="1"/>
      <Setter Property="Template"><Setter.Value><ControlTemplate TargetType="Button">
        <Border x:Name="b" CornerRadius="6" Background="{TemplateBinding Background}" BorderBrush="{TemplateBinding BorderBrush}" BorderThickness="{TemplateBinding BorderThickness}" Padding="{TemplateBinding Padding}">
          <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/>
        </Border>
        <ControlTemplate.Triggers><Trigger Property="IsMouseOver" Value="True"><Setter TargetName="b" Property="Opacity" Value="0.86"/></Trigger></ControlTemplate.Triggers>
      </ControlTemplate></Setter.Value></Setter>
    </Style>
  </Window.Resources>
  <Border CornerRadius="8" Margin="14" BorderBrush="#3F7DF6" BorderThickness="1" Padding="18,16">
    <Border.Background><LinearGradientBrush StartPoint="0,0" EndPoint="1,1"><GradientStop Color="#30333A" Offset="0"/><GradientStop Color="#20232B" Offset="1"/></LinearGradientBrush></Border.Background>
    <Border.Effect><DropShadowEffect BlurRadius="14" ShadowDepth="2" Direction="270" Opacity="0.35" Color="#000000"/></Border.Effect>
    <StackPanel>
      <DockPanel>
        <Border CornerRadius="8" Width="46" Height="46" BorderBrush="#3F7DF6" BorderThickness="1" Margin="0,0,14,0" VerticalAlignment="Center">
          <Border.Background><LinearGradientBrush StartPoint="0,0" EndPoint="1,1"><GradientStop Color="#2A3350" Offset="0"/><GradientStop Color="#1D4296" Offset="1"/></LinearGradientBrush></Border.Background>
          <Image x:Name="Ico" Width="34" Height="34" RenderOptions.BitmapScalingMode="HighQuality"/>
        </Border>
        <StackPanel VerticalAlignment="Center">
          <TextBlock Text="C'est l'heure du diagnostic" FontSize="17" FontWeight="SemiBold" Foreground="#E8EBEF"/>
          <TextBlock x:Name="Sub" FontSize="13" Foreground="#AAB3BF" Margin="0,3,0,0" TextWrapping="Wrap"/>
        </StackPanel>
      </DockPanel>
      <StackPanel Orientation="Horizontal" HorizontalAlignment="Right" Margin="0,16,0,0">
        <Button x:Name="No" Style="{StaticResource Btn}" Content="Plus tard" Foreground="#DDE2E8" BorderBrush="#5B606B" Margin="0,0,10,0">
          <Button.Background><LinearGradientBrush StartPoint="0,0" EndPoint="1,1"><GradientStop Color="#393D45" Offset="0"/><GradientStop Color="#2A2C34" Offset="1"/></LinearGradientBrush></Button.Background>
        </Button>
        <Button x:Name="Go" Style="{StaticResource Btn}" Content="Lancer le diagnostic" FontWeight="SemiBold" Foreground="#F2F6FF" BorderBrush="#3F7DF6">
          <Button.Background><LinearGradientBrush StartPoint="0,0" EndPoint="0,1"><GradientStop Color="#3D78F7" Offset="0"/><GradientStop Color="#2256E2" Offset="1"/></LinearGradientBrush></Button.Background>
        </Button>
      </StackPanel>
    </StackPanel>
  </Border>
</Window>
'@
if ($light) {
    foreach ($p in @(@('#30333A', '#F3F6F7'), @('#20232B', '#E1E5EC'), @('#E8EBEF', '#15232B'), @('#AAB3BF', '#4B505B'), @('#DDE2E8', '#272B35'), @('#5B606B', '#8A95A7'), @('#393D45', '#DADEE6'), @('#2A2C34', '#C0C8D8'), @('#3F7DF6', '#3B74E0'))) { $x = $x.Replace($p[0], $p[1]) }
}
$Win = [Windows.Markup.XamlReader]::Load([System.Xml.XmlReader]::Create((New-Object System.IO.StringReader $x)))
$Win.FindName('Sub').Text = $txt
try {
    $dec = New-Object System.Windows.Media.Imaging.IconBitmapDecoder((New-Object Uri (Join-Path $ScriptDir 'diagnostic.ico')), 'None', 'OnLoad')
    $Win.FindName('Ico').Source = ($dec.Frames | Sort-Object { $_.PixelWidth } -Descending | Select-Object -First 1)
} catch {}
# En bas à droite de l'écran, sans prendre la main sur ce que la personne est en train de faire
$Win.Add_ContentRendered({ $wa = [System.Windows.SystemParameters]::WorkArea; $Win.Left = $wa.Right - $Win.ActualWidth; $Win.Top = $wa.Bottom - $Win.ActualHeight })
$wa = [System.Windows.SystemParameters]::WorkArea; $Win.Left = $wa.Right - 430; $Win.Top = $wa.Bottom - 190
$Win.FindName('No').Add_Click({ $Win.Close() })
$Win.FindName('Go').Add_Click({
    $Win.Close()
    if ($Apercu) { return }
    $ui = Join-Path $ScriptDir 'Interface.ps1'
    # Même lancement que « Diagnostic PC.bat » : Windows demande l'autorisation (« Non » = rien ne se passe)
    try { Start-Process conhost.exe -Verb RunAs -ArgumentList ('--headless powershell.exe -NoProfile -STA -WindowStyle Hidden -ExecutionPolicy Bypass -File "' + $ui + '" -UsbDrive ' + $ScriptDir.Substring(0, 2)) -ErrorAction Stop } catch {}
})
[void]$Win.ShowDialog()
