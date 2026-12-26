# =====================================================================
#  ARRÊTER LE DIAGNOSTIC (secours)
#  © GabiWare · Tous droits réservés
#  Ferme le diagnostic en cours et tout ce qu'il a lancé (analyses,
#  mises à jour, vérifications), même si sa fenêtre ne répond plus.
#  Lancé par « Arrêter le diagnostic.bat » (en administrateur).
#  S'affiche dans une fenêtre aux couleurs du logiciel.
# =====================================================================
Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase
$me = $PID
function Get-Diag {
    @(Get-CimInstance Win32_Process -Filter "Name='powershell.exe'" -ErrorAction SilentlyContinue |
        Where-Object { $_.ProcessId -ne $me -and $_.CommandLine -match '(?i)\\outils\\(Diagnostic|Interface)\.ps1' })
}

[xml]$xaml = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="Diagnostic PC · Arrêter le diagnostic" Width="560" SizeToContent="Height" ResizeMode="NoResize"
        WindowStartupLocation="CenterScreen" FontFamily="Segoe UI Variable Text, Segoe UI" FontSize="14" Topmost="True"
        UseLayoutRounding="True" TextOptions.TextFormattingMode="Display">
  <Window.Resources>
    <LinearGradientBrush x:Key="Accent" StartPoint="0,0" EndPoint="0,1">
      <GradientStop Color="#2B302E" Offset="0"/>
      <GradientStop Color="#1A6650" Offset="1"/>
    </LinearGradientBrush>
    <LinearGradientBrush x:Key="DangerGrad" StartPoint="0,0" EndPoint="0,1">
      <GradientStop Color="#4A2A31" Offset="0"/>
      <GradientStop Color="#8F1D1D" Offset="1"/>
    </LinearGradientBrush>
    <Style x:Key="Btn" TargetType="Button">
      <Setter Property="Cursor" Value="Hand"/>
      <Setter Property="Padding" Value="20,10"/>
      <Setter Property="MinWidth" Value="120"/>
      <Setter Property="Margin" Value="10,0,0,0"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="Button">
            <Border x:Name="b" CornerRadius="12" Background="{TemplateBinding Background}" BorderBrush="{TemplateBinding BorderBrush}" BorderThickness="{TemplateBinding BorderThickness}" Padding="{TemplateBinding Padding}">
              <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/>
            </Border>
            <ControlTemplate.Triggers>
              <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="b" Property="Opacity" Value="0.88"/></Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>
  </Window.Resources>
  <Grid>
    <Grid.Background>
      <LinearGradientBrush StartPoint="0,0" EndPoint="0,1">
        <GradientStop Color="#1A1A1C" Offset="0"/>
        <GradientStop Color="#1C1C1E" Offset="0.55"/>
        <GradientStop Color="#2A2A2D" Offset="1"/>
      </LinearGradientBrush>
    </Grid.Background>
    <StackPanel Margin="24,18,24,14">
      <TextBlock Text="Diagnostic PC" Foreground="White" FontSize="20" FontWeight="SemiBold"/>
      <TextBlock Text="Arrêt de secours" Foreground="#B5CEC5" FontSize="13"/>
      <Border BorderBrush="#545458" BorderThickness="1" CornerRadius="20" Padding="26,24" Margin="0,14,0,0">
      <Border.Background><LinearGradientBrush StartPoint="0,0" EndPoint="0,1"><GradientStop Color="#2D2D30" Offset="0"/><GradientStop Color="#202022" Offset="1"/></LinearGradientBrush></Border.Background>
        <StackPanel>
          <StackPanel Orientation="Horizontal">
            <Border x:Name="IcoBg" Width="44" Height="44" CornerRadius="12" Background="#3A3020" VerticalAlignment="Top">
              <TextBlock x:Name="Ico" Text="!" FontSize="21" FontWeight="Bold" Foreground="#FBBF24" HorizontalAlignment="Center" VerticalAlignment="Center"/>
            </Border>
            <TextBlock x:Name="Title" FontSize="19" FontWeight="SemiBold" Foreground="#EBEBEC" TextWrapping="Wrap" MaxWidth="380" VerticalAlignment="Center" Margin="16,0,0,0"/>
          </StackPanel>
          <TextBlock x:Name="Body" FontSize="14" Foreground="#CBCBD0" TextWrapping="Wrap" LineHeight="21" Margin="60,12,0,0"/>
          <StackPanel Orientation="Horizontal" HorizontalAlignment="Right" Margin="0,24,0,0">
            <Button x:Name="BtnNo" Style="{StaticResource Btn}" Content="Continuer" Background="{StaticResource Accent}" BorderBrush="#3F8F78" BorderThickness="1" Foreground="#F4FBF8"/>
            <Button x:Name="BtnYes" Style="{StaticResource Btn}" Content="Arrêter le diagnostic" Background="{StaticResource DangerGrad}" BorderBrush="#F87171" BorderThickness="1.5" Foreground="White" FontWeight="SemiBold"/>
          </StackPanel>
        </StackPanel>
      </Border>
      <TextBlock x:Name="Foot" HorizontalAlignment="Center" Margin="0,12,0,0" Foreground="#BFFFFFFF" FontSize="12.5"/>
    </StackPanel>
  </Grid>
</Window>
'@
$Win = [Windows.Markup.XamlReader]::Load((New-Object System.Xml.XmlNodeReader $xaml))
$U = @{}; foreach ($n in 'IcoBg', 'Ico', 'Title', 'Body', 'BtnNo', 'BtnYes', 'Foot') { $U[$n] = $Win.FindName($n) }
$bc = New-Object System.Windows.Media.BrushConverter
try { $Win.Icon = [System.Windows.Media.Imaging.BitmapFrame]::Create((New-Object Uri (Join-Path $PSScriptRoot 'diagnostic.ico'))) } catch {}
$U.Foot.Text = "© $((Get-Date).Year) GabiWare  ·  Tous droits réservés"

function Set-Done([string]$title, [string]$body, [bool]$ok) {
    $U.Title.Text = $title; $U.Body.Text = $body
    if ($ok) { $U.IcoBg.Background = $bc.ConvertFromString('#273C35'); $U.Ico.Text = '✓'; $U.Ico.Foreground = $bc.ConvertFromString('#CDEFE2') }
    else { $U.IcoBg.Background = $bc.ConvertFromString('#3A2327'); $U.Ico.Text = '×'; $U.Ico.Foreground = $bc.ConvertFromString('#F87171') }
    $U.BtnNo.Visibility = 'Collapsed'
    $U.BtnYes.Content = 'Fermer'; $U.BtnYes.Background = $Win.FindResource('Accent'); $U.BtnYes.BorderBrush = $bc.ConvertFromString('#3F8F78'); $U.BtnYes.Tag = 'close'
}

$diag = Get-Diag
if (-not $diag.Count) {
    Set-Done 'Aucun diagnostic en cours' 'Il n''y a rien à arrêter.' $true
} else {
    $U.Title.Text = 'Arrêter le diagnostic ?'
    $U.Body.Text = "Le diagnostic et tout ce qu'il a lancé (analyses, mises à jour, vérifications) vont être arrêtés immédiatement, sans afficher de résultats.`nUtilisez ce bouton seulement si la fenêtre du logiciel ne répond plus : sinon, cliquez sur « Arrêter le diagnostic » dans le logiciel."
}
$U.BtnNo.Add_Click({ $Win.Close() })
$U.BtnYes.Add_Click({
    if ($U.BtnYes.Tag -eq 'close') { $Win.Close(); return }
    $U.BtnYes.IsEnabled = $false; $U.BtnNo.IsEnabled = $false; $U.BtnYes.Content = 'Arrêt en cours…'
    $Win.Dispatcher.Invoke([action]{}, [Windows.Threading.DispatcherPriority]::Background)
    foreach ($p in (Get-Diag)) {
        # /T : arrête aussi tout ce que le diagnostic a lancé (winget, sfc, DISM, Safety Scanner...)
        & taskkill.exe /T /F /PID $p.ProcessId 2>$null | Out-Null
    }
    # Une analyse Windows Defender lancée par le diagnostic tourne dans le service de Defender : on l'annule aussi
    $mp = Join-Path $env:ProgramFiles 'Windows Defender\MpCmdRun.exe'
    if (Test-Path -LiteralPath $mp) { & $mp -Scan -Cancel 2>$null | Out-Null }
    Start-Sleep -Milliseconds 800
    $U.BtnYes.IsEnabled = $true
    if ((Get-Diag).Count) { Set-Done 'Le diagnostic n''a pas pu être arrêté' 'Redémarrez le PC pour l''arrêter.' $false }
    else { Set-Done 'Diagnostic arrêté' 'Une mise à jour Windows déjà en cours d''installation peut se terminer en arrière-plan : c''est voulu, l''interrompre pourrait abîmer Windows.' $true }
})
[void]$Win.ShowDialog()
