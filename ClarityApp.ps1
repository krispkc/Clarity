# Clarity — 系統深層清理（視覺化介面）
param(
    [switch]$NoElevate,
    [switch]$SelfTest,
    [string]$Snapshot,
    [string]$ElevatedRemove,
    [string]$Mode = 'Recycle',
    [string]$ResultPath,
    [string]$Title,
    [string]$BackupDir,
    [string]$ElevatedRestore,  # 復原紀錄的 manifest.json
    [string]$Indexes,          # 要復原的項目順序，用逗號分開
    [string]$ElevatedJunk,     # 要用系統管理員權限清的垃圾檔類別，用逗號分開
    [string]$CleanName,       # 從「還沒刪乾淨」通知打開時，要掃描的程式
    [string]$CleanKeywords,
    [string]$CleanKey,
    [string]$CleanLocation,
    [string]$CleanKind
)

$ErrorActionPreference = 'Continue'
$AppScript = $PSCommandPath
$CorePath = Join-Path $PSScriptRoot 'CleanerCore.ps1'

# ------------------------------------------------------------
# 啟動時自動要求系統管理員權限（在載入核心之前就做，授權視窗才會馬上跳出來）
# ------------------------------------------------------------
function Start-Elevated {
    $extra = @()
    if ($CleanName) { $extra = @('-CleanName', "`"$CleanName`"", '-CleanKeywords', "`"$CleanKeywords`"", '-CleanKey', "`"$CleanKey`"", '-CleanLocation', "`"$($CleanLocation.TrimEnd('\'))`"", '-CleanKind', "`"$CleanKind`"") }
    Start-Process powershell.exe -Verb RunAs -WindowStyle Hidden -ErrorAction Stop -ArgumentList (@(
            '-NoProfile', '-ExecutionPolicy', 'Bypass', '-STA', '-WindowStyle', 'Hidden', '-File', "`"$AppScript`"", '-NoElevate') + $extra)
}
if (-not $SelfTest -and -not $Snapshot -and -not $NoElevate -and -not $ElevatedRemove -and -not $ElevatedRestore -and -not $ElevatedJunk -and
    -not ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
    try { Start-Elevated; exit } catch { }
}
. $CorePath

# ------------------------------------------------------------
# 背景模式：用系統管理員權限刪除剩下的項目（由介面自動呼叫）
# ------------------------------------------------------------
if ($ElevatedRemove) {
    $data = @(Get-Content -LiteralPath $ElevatedRemove -Raw -Encoding UTF8 | ConvertFrom-Json)
    $items = foreach ($d in $data) {
        New-Object Cleaner.Item -Property @{ Type = "$($d.Type)"; Target = "$($d.Target)"; Kind = "$($d.Kind)"; Key = "$($d.Key)"; Name = "$($d.Name)"; Selected = $true }
    }
    $prm = @{ Items = @($items); Mode = $Mode; Title = $Title }
    if ($BackupDir -and (Test-Path -LiteralPath $BackupDir)) { $prm.BackupDir = $BackupDir }   # 併進原本那一筆復原紀錄
    $res = Remove-Leftovers @prm
    ConvertTo-Json -InputObject @($res | Select-Object Type, Target, Status, Message, Kind, Key, Name) -Depth 3 |
        Set-Content -LiteralPath $ResultPath -Encoding UTF8
    Remove-Item -LiteralPath $ElevatedRemove -Force -ErrorAction SilentlyContinue
    exit
}
# 背景模式：用系統管理員權限復原（防火牆規則、服務、所有使用者的登錄檔）
if ($ElevatedRestore) {
    $ix = @($Indexes -split ',' | Where-Object { $_ -match '^\d+$' } | ForEach-Object { [int]$_ })
    $res = Restore-RemovedItems $ElevatedRestore $ix
    ConvertTo-Json -InputObject @($res | Select-Object Type, Target, Status, Message, Kind, Key, Name) -Depth 3 |
        Set-Content -LiteralPath $ResultPath -Encoding UTF8
    exit
}
# 背景模式：用系統管理員權限清垃圾檔（Windows 暫存、更新快取…）
if ($ElevatedJunk) {
    $res = @(Invoke-JunkClean @($ElevatedJunk -split ',' | Where-Object { $_ -match '^[a-z-]+$' }))
    ConvertTo-Json -InputObject @($res | Select-Object Id, Name, Freed, Deleted, Skipped, Status, Message) -Depth 3 |
        Set-Content -LiteralPath $ResultPath -Encoding UTF8
    exit
}

if (-not $SelfTest -and -not $Snapshot) { [void][Cleaner.Native]::ShowWindow([Cleaner.Native]::GetConsoleWindow(), 0) }

Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase

$XamlText = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="Clarity" Width="1200" Height="800" MinWidth="1020" MinHeight="660"
        WindowStartupLocation="CenterScreen" Background="#EEF0F6" Foreground="#1D1D1F"
        FontFamily="Segoe UI Variable Text, Segoe UI, Microsoft JhengHei UI" FontSize="14"
        UseLayoutRounding="True" TextOptions.TextFormattingMode="Display">
  <Window.Resources>
    <FontFamily x:Key="Icons">Segoe Fluent Icons, Segoe MDL2 Assets</FontFamily>
    <DropShadowEffect x:Key="Shadow" BlurRadius="24" ShadowDepth="3" Direction="270" Opacity="0.06" Color="#28285A"/>
    <DropShadowEffect x:Key="HeroShadow" BlurRadius="34" ShadowDepth="10" Direction="270" Opacity="0.28" Color="#6E5AFF"/>
    <!-- 主色：藍紫漸層 -->
    <SolidColorBrush x:Key="Accent" Color="#5B4BFF"/>
    <LinearGradientBrush x:Key="AccentGrad" StartPoint="0,0" EndPoint="1,0.6">
      <GradientStop Color="#4F7CFF" Offset="0"/><GradientStop Color="#7A5CFF" Offset="0.55"/><GradientStop Color="#B65CFF" Offset="1"/>
    </LinearGradientBrush>
    <LinearGradientBrush x:Key="DoneGrad" StartPoint="0,0" EndPoint="1,0.6">
      <GradientStop Color="#20B486" Offset="0"/><GradientStop Color="#2EC4A6" Offset="0.55"/><GradientStop Color="#4FD1C5" Offset="1"/>
    </LinearGradientBrush>
    <LinearGradientBrush x:Key="WarnGrad" StartPoint="0,0" EndPoint="1,0.6">
      <GradientStop Color="#FF8A3D" Offset="0"/><GradientStop Color="#FF6A5C" Offset="1"/>
    </LinearGradientBrush>
    <!-- 毛玻璃卡片 -->
    <SolidColorBrush x:Key="Glass" Color="#C2FFFFFF"/>
    <SolidColorBrush x:Key="GlassLine" Color="#E0FFFFFF"/>
    <!-- 類別圖示的色塊 -->
    <LinearGradientBrush x:Key="G1" StartPoint="0,0" EndPoint="0.4,1"><GradientStop Color="#6AD0F5" Offset="0"/><GradientStop Color="#32ADE6" Offset="1"/></LinearGradientBrush>
    <LinearGradientBrush x:Key="G2" StartPoint="0,0" EndPoint="0.4,1"><GradientStop Color="#C98CFF" Offset="0"/><GradientStop Color="#AF52DE" Offset="1"/></LinearGradientBrush>
    <LinearGradientBrush x:Key="G3" StartPoint="0,0" EndPoint="0.4,1"><GradientStop Color="#FFB35C" Offset="0"/><GradientStop Color="#FF9500" Offset="1"/></LinearGradientBrush>
    <LinearGradientBrush x:Key="G4" StartPoint="0,0" EndPoint="0.4,1"><GradientStop Color="#7D7AFF" Offset="0"/><GradientStop Color="#5856D6" Offset="1"/></LinearGradientBrush>
    <LinearGradientBrush x:Key="G5" StartPoint="0,0" EndPoint="0.4,1"><GradientStop Color="#5FD27E" Offset="0"/><GradientStop Color="#34C759" Offset="1"/></LinearGradientBrush>
    <LinearGradientBrush x:Key="G6" StartPoint="0,0" EndPoint="0.4,1"><GradientStop Color="#FF7A8A" Offset="0"/><GradientStop Color="#FF375F" Offset="1"/></LinearGradientBrush>
    <LinearGradientBrush x:Key="G7" StartPoint="0,0" EndPoint="0.4,1"><GradientStop Color="#A3A9BC" Offset="0"/><GradientStop Color="#7E869C" Offset="1"/></LinearGradientBrush>
    <SolidColorBrush x:Key="GDone" Color="#20B486"/>

    <!-- 按鈕 -->
    <Style x:Key="BtnBase" TargetType="Button">
      <Setter Property="Foreground" Value="White"/>
      <Setter Property="Background" Value="{StaticResource AccentGrad}"/>
      <Setter Property="Padding" Value="20,0"/>
      <Setter Property="Height" Value="38"/>
      <Setter Property="FontWeight" Value="SemiBold"/>
      <Setter Property="FontSize" Value="13.5"/>
      <Setter Property="Cursor" Value="Hand"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="Button">
            <Border x:Name="B" Background="{TemplateBinding Background}" CornerRadius="19" Padding="{TemplateBinding Padding}" RenderTransformOrigin="0.5,0.5">
              <Border.RenderTransform><ScaleTransform x:Name="S"/></Border.RenderTransform>
              <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/>
            </Border>
            <ControlTemplate.Triggers>
              <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="B" Property="Opacity" Value="0.9"/></Trigger>
              <!-- 按下去縮一下，放開彈回來 -->
              <Trigger Property="IsPressed" Value="True">
                <Trigger.EnterActions>
                  <BeginStoryboard><Storyboard>
                    <DoubleAnimation Storyboard.TargetName="S" Storyboard.TargetProperty="ScaleX" To="0.94" Duration="0:0:0.08"/>
                    <DoubleAnimation Storyboard.TargetName="S" Storyboard.TargetProperty="ScaleY" To="0.94" Duration="0:0:0.08"/>
                  </Storyboard></BeginStoryboard>
                </Trigger.EnterActions>
                <Trigger.ExitActions>
                  <BeginStoryboard><Storyboard>
                    <DoubleAnimation Storyboard.TargetName="S" Storyboard.TargetProperty="ScaleX" To="1" Duration="0:0:0.35"><DoubleAnimation.EasingFunction><BackEase EasingMode="EaseOut" Amplitude="0.6"/></DoubleAnimation.EasingFunction></DoubleAnimation>
                    <DoubleAnimation Storyboard.TargetName="S" Storyboard.TargetProperty="ScaleY" To="1" Duration="0:0:0.35"><DoubleAnimation.EasingFunction><BackEase EasingMode="EaseOut" Amplitude="0.6"/></DoubleAnimation.EasingFunction></DoubleAnimation>
                  </Storyboard></BeginStoryboard>
                </Trigger.ExitActions>
              </Trigger>
              <Trigger Property="IsEnabled" Value="False"><Setter TargetName="B" Property="Opacity" Value="0.4"/></Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>
    <Style x:Key="Primary" TargetType="Button" BasedOn="{StaticResource BtnBase}"/>
    <Style x:Key="Danger" TargetType="Button" BasedOn="{StaticResource BtnBase}">
      <Setter Property="Background" Value="#FF3B30"/>
    </Style>
    <Style x:Key="Secondary" TargetType="Button" BasedOn="{StaticResource BtnBase}">
      <Setter Property="Background" Value="#B3FFFFFF"/>
      <Setter Property="Foreground" Value="#1D1D1F"/>
      <Setter Property="FontWeight" Value="Normal"/>
    </Style>
    <!-- 主視覺上的白色按鈕 -->
    <Style x:Key="HeroBtn" TargetType="Button" BasedOn="{StaticResource BtnBase}">
      <Setter Property="Background" Value="White"/>
      <Setter Property="Foreground" Value="#5B4BFF"/>
      <Setter Property="FontWeight" Value="Bold"/>
      <Setter Property="Height" Value="42"/>
      <Setter Property="Padding" Value="28,0"/>
      <Setter Property="FontSize" Value="14"/>
    </Style>
    <Style x:Key="HeroGhost" TargetType="Button" BasedOn="{StaticResource BtnBase}">
      <Setter Property="Background" Value="#33FFFFFF"/>
      <Setter Property="Foreground" Value="White"/>
      <Setter Property="FontWeight" Value="Normal"/>
      <Setter Property="Height" Value="42"/>
    </Style>
    <Style x:Key="Hero" TargetType="Border">
      <Setter Property="Background" Value="{StaticResource AccentGrad}"/>
      <Setter Property="CornerRadius" Value="20"/>
      <Setter Property="Padding" Value="26,20"/>
      <Setter Property="Effect" Value="{StaticResource HeroShadow}"/>
      <Setter Property="TextElement.Foreground" Value="White"/>
    </Style>
    <Style x:Key="Link" TargetType="Button">
      <Setter Property="Foreground" Value="#5B4BFF"/>
      <Setter Property="FontSize" Value="13"/>
      <Setter Property="Cursor" Value="Hand"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="Button">
            <Border x:Name="T" Background="Transparent"><ContentPresenter/></Border>
            <ControlTemplate.Triggers>
              <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="T" Property="Opacity" Value="0.7"/></Trigger>
              <Trigger Property="IsEnabled" Value="False"><Setter TargetName="T" Property="Opacity" Value="0.35"/></Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>

    <!-- 側邊欄項目 -->
    <Style x:Key="Nav" TargetType="RadioButton">
      <Setter Property="Foreground" Value="#1D1D1F"/>
      <Setter Property="FontSize" Value="14"/>
      <Setter Property="Cursor" Value="Hand"/>
      <Setter Property="Margin" Value="0,1"/>
      <Setter Property="Height" Value="40"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="RadioButton">
            <!-- 選到的底色由後面那塊會滑動的白色毛玻璃（NavInd）負責 -->
            <Border x:Name="B" CornerRadius="10" Padding="14,0" Background="Transparent">
              <ContentPresenter VerticalAlignment="Center"/>
            </Border>
            <ControlTemplate.Triggers>
              <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="B" Property="Background" Value="#40FFFFFF"/></Trigger>
              <Trigger Property="IsChecked" Value="True">
                <Setter TargetName="B" Property="Background" Value="Transparent"/>
                <Setter Property="FontWeight" Value="SemiBold"/>
              </Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>

    <!-- 分段控制（像 iOS 的 Segmented Control） -->
    <Style x:Key="Seg" TargetType="RadioButton">
      <Setter Property="Foreground" Value="#6E6E73"/>
      <Setter Property="FontSize" Value="13"/>
      <Setter Property="Cursor" Value="Hand"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="RadioButton">
            <Border x:Name="B" CornerRadius="7" Padding="16,6" Background="Transparent">
              <ContentPresenter HorizontalAlignment="Center"/>
            </Border>
            <ControlTemplate.Triggers>
              <Trigger Property="IsChecked" Value="True">
                <Setter TargetName="B" Property="Background" Value="White"/>
                <Setter TargetName="B" Property="Effect" Value="{StaticResource Shadow}"/>
                <Setter Property="Foreground" Value="#1D1D1F"/>
                <Setter Property="FontWeight" Value="SemiBold"/>
              </Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>
    <Style x:Key="SegBox" TargetType="Border">
      <Setter Property="Background" Value="#80FFFFFF"/>
      <Setter Property="CornerRadius" Value="9"/>
      <Setter Property="Padding" Value="2"/>
      <Setter Property="HorizontalAlignment" Value="Left"/>
    </Style>

    <!-- iOS 風格開關 -->
    <Style x:Key="Switch" TargetType="CheckBox">
      <Setter Property="Cursor" Value="Hand"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="CheckBox">
            <Border x:Name="Track" Width="42" Height="25" CornerRadius="12.5" Background="#E5E5EA">
              <Ellipse x:Name="Thumb" Width="21" Height="21" Fill="White" HorizontalAlignment="Left" Margin="2,0">
                <Ellipse.Effect><DropShadowEffect BlurRadius="4" ShadowDepth="1" Direction="270" Opacity="0.25"/></Ellipse.Effect>
              </Ellipse>
            </Border>
            <ControlTemplate.Triggers>
              <Trigger Property="IsChecked" Value="True">
                <Setter TargetName="Track" Property="Background" Value="#34C759"/>
                <Setter TargetName="Thumb" Property="HorizontalAlignment" Value="Right"/>
              </Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>

    <!-- 圓角勾選框 -->
    <Style x:Key="Check" TargetType="CheckBox">
      <Setter Property="Cursor" Value="Hand"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="CheckBox">
            <Border x:Name="Box" Width="21" Height="21" CornerRadius="10.5" Background="#D9FFFFFF" BorderBrush="#BDBDC7" BorderThickness="1.5" RenderTransformOrigin="0.5,0.5">
              <Border.RenderTransform><ScaleTransform x:Name="S"/></Border.RenderTransform>
              <TextBlock x:Name="Mark" Text="&#xE73E;" FontFamily="{StaticResource Icons}" FontSize="11" Foreground="White"
                         HorizontalAlignment="Center" VerticalAlignment="Center" Visibility="Collapsed"/>
            </Border>
            <ControlTemplate.Triggers>
              <Trigger Property="IsChecked" Value="True">
                <Setter TargetName="Box" Property="Background" Value="#5B4BFF"/>
                <Setter TargetName="Box" Property="BorderBrush" Value="#5B4BFF"/>
                <Setter TargetName="Mark" Property="Visibility" Value="Visible"/>
              </Trigger>
              <!-- 勾選時圓圈彈一下 -->
              <Trigger Property="IsPressed" Value="True">
                <Trigger.EnterActions>
                  <BeginStoryboard><Storyboard>
                    <DoubleAnimation Storyboard.TargetName="S" Storyboard.TargetProperty="ScaleX" To="0.85" Duration="0:0:0.07"/>
                    <DoubleAnimation Storyboard.TargetName="S" Storyboard.TargetProperty="ScaleY" To="0.85" Duration="0:0:0.07"/>
                  </Storyboard></BeginStoryboard>
                </Trigger.EnterActions>
                <Trigger.ExitActions>
                  <BeginStoryboard><Storyboard>
                    <DoubleAnimation Storyboard.TargetName="S" Storyboard.TargetProperty="ScaleX" To="1" Duration="0:0:0.4"><DoubleAnimation.EasingFunction><ElasticEase Oscillations="1" Springiness="5"/></DoubleAnimation.EasingFunction></DoubleAnimation>
                    <DoubleAnimation Storyboard.TargetName="S" Storyboard.TargetProperty="ScaleY" To="1" Duration="0:0:0.4"><DoubleAnimation.EasingFunction><ElasticEase Oscillations="1" Springiness="5"/></DoubleAnimation.EasingFunction></DoubleAnimation>
                  </Storyboard></BeginStoryboard>
                </Trigger.ExitActions>
              </Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>

    <!-- 搜尋框 -->
    <Style x:Key="Field" TargetType="TextBox">
      <Setter Property="Foreground" Value="#1D1D1F"/>
      <Setter Property="FontSize" Value="14"/>
      <Setter Property="CaretBrush" Value="#5B4BFF"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="TextBox">
            <Border x:Name="B" Background="#CCFFFFFF" CornerRadius="11" BorderBrush="#1F000000" BorderThickness="1" Padding="12,0">
              <ScrollViewer x:Name="PART_ContentHost" VerticalAlignment="Center"/>
            </Border>
            <ControlTemplate.Triggers>
              <Trigger Property="IsKeyboardFocused" Value="True">
                <Setter TargetName="B" Property="BorderBrush" Value="#7A5CFF"/>
                <Setter TargetName="B" Property="BorderThickness" Value="2"/>
              </Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>

    <Style TargetType="ProgressBar">
      <Setter Property="Foreground" Value="#34C759"/>
      <Setter Property="Background" Value="#E5E5EA"/>
      <Setter Property="Height" Value="5"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="ProgressBar">
            <Grid>
              <Border x:Name="PART_Track" Background="{TemplateBinding Background}" CornerRadius="2.5"/>
              <Border x:Name="PART_Indicator" Background="{TemplateBinding Foreground}" CornerRadius="2.5" HorizontalAlignment="Left"/>
            </Grid>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>

    <!-- 表格 -->
    <Style TargetType="DataGrid">
      <Setter Property="Background" Value="Transparent"/>
      <Setter Property="Foreground" Value="#1D1D1F"/>
      <Setter Property="BorderThickness" Value="0"/>
      <Setter Property="RowBackground" Value="Transparent"/>
      <Setter Property="GridLinesVisibility" Value="Horizontal"/>
      <Setter Property="HorizontalGridLinesBrush" Value="#12000000"/>
      <Setter Property="HeadersVisibility" Value="Column"/>
      <Setter Property="RowHeight" Value="48"/>
      <Setter Property="CanUserAddRows" Value="False"/>
      <Setter Property="CanUserDeleteRows" Value="False"/>
      <Setter Property="CanUserResizeRows" Value="False"/>
      <Setter Property="AutoGenerateColumns" Value="False"/>
      <Setter Property="SelectionMode" Value="Extended"/>
    </Style>
    <Style TargetType="DataGridRow">
      <Setter Property="Background" Value="Transparent"/>
      <Style.Triggers>
        <Trigger Property="IsMouseOver" Value="True"><Setter Property="Background" Value="#66FFFFFF"/></Trigger>
      </Style.Triggers>
    </Style>
    <Style TargetType="DataGridColumnHeader">
      <Setter Property="Background" Value="Transparent"/>
      <Setter Property="Foreground" Value="#8E8E93"/>
      <Setter Property="Padding" Value="14,10"/>
      <Setter Property="FontSize" Value="12"/>
      <Setter Property="BorderBrush" Value="#14000000"/>
      <Setter Property="BorderThickness" Value="0,0,0,1"/>
    </Style>
    <Style TargetType="DataGridCell">
      <Setter Property="BorderThickness" Value="0"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="DataGridCell">
            <Border Background="{TemplateBinding Background}" Padding="14,0">
              <ContentPresenter VerticalAlignment="Center"/>
            </Border>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
      <Style.Triggers>
        <Trigger Property="IsSelected" Value="True">
          <Setter Property="Background" Value="#245B4BFF"/>
          <Setter Property="Foreground" Value="#1D1D1F"/>
        </Trigger>
      </Style.Triggers>
    </Style>
    <Style x:Key="Sub" TargetType="TextBlock">
      <Setter Property="Foreground" Value="#8E8E93"/>
      <Setter Property="FontSize" Value="12.5"/>
      <Setter Property="TextTrimming" Value="CharacterEllipsis"/>
    </Style>

    <Style x:Key="Card" TargetType="Border">
      <Setter Property="Background" Value="{StaticResource Glass}"/>
      <Setter Property="BorderBrush" Value="{StaticResource GlassLine}"/>
      <Setter Property="BorderThickness" Value="1"/>
      <Setter Property="CornerRadius" Value="16"/>
      <Setter Property="Padding" Value="20"/>
      <Setter Property="Effect" Value="{StaticResource Shadow}"/>
    </Style>
    <Style x:Key="PageTitle" TargetType="TextBlock">
      <Setter Property="FontSize" Value="26"/>
      <Setter Property="FontWeight" Value="Bold"/>
      <Setter Property="FontFamily" Value="Segoe UI Variable Display, Segoe UI, Microsoft JhengHei UI"/>
    </Style>
    <Style x:Key="PageSub" TargetType="TextBlock">
      <Setter Property="Foreground" Value="#6E6E73"/>
      <Setter Property="FontSize" Value="14"/>
      <Setter Property="Margin" Value="0,6,0,0"/>
      <Setter Property="TextWrapping" Value="Wrap"/>
    </Style>

    <Style x:Key="ListItem" TargetType="ListBoxItem">
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="ListBoxItem">
            <Border x:Name="B" Background="Transparent" CornerRadius="8" Padding="12,9">
              <ContentPresenter/>
            </Border>
            <ControlTemplate.Triggers>
              <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="B" Property="Background" Value="#80FFFFFF"/></Trigger>
              <Trigger Property="IsSelected" Value="True"><Setter TargetName="B" Property="Background" Value="#245B4BFF"/></Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>
  </Window.Resources>

  <Grid x:Name="Root" Background="#EEF0F6">
    <Grid.ColumnDefinitions>
      <ColumnDefinition Width="224"/>
      <ColumnDefinition/>
    </Grid.ColumnDefinitions>

    <!-- 側邊欄 -->
    <Border x:Name="SideBar" Background="#E6E8F0" BorderBrush="#59FFFFFF" BorderThickness="0,0,1,0">
      <DockPanel>
        <StackPanel DockPanel.Dock="Top" Orientation="Horizontal" Margin="24,26,20,28">
          <Border Width="36" Height="36">
            <Image x:Name="BrandIcon" Width="34" Height="34" RenderOptions.BitmapScalingMode="HighQuality"/>
          </Border>
          <TextBlock Text="Clarity" FontSize="19" FontWeight="Bold" FontFamily="Segoe UI Variable Display, Segoe UI" Margin="11,0,0,0" VerticalAlignment="Center"/>
        </StackPanel>
        <StackPanel DockPanel.Dock="Bottom" Margin="24,0,20,22">
          <Border x:Name="UpdatePill" Visibility="Collapsed" Background="#C2FFFFFF" BorderBrush="#80FFFFFF" BorderThickness="1" CornerRadius="12" Padding="12,9,10,10" Margin="-10,0,0,14">
            <StackPanel>
              <DockPanel>
                <Button x:Name="BtnUpdateClose" DockPanel.Dock="Right" Style="{StaticResource Link}" Content="✕" FontSize="10" VerticalAlignment="Top" ToolTip="這次先不要"/>
                <TextBlock x:Name="UpdateText" Text="有新版本" FontSize="13" FontWeight="SemiBold"/>
              </DockPanel>
              <Button x:Name="BtnUpdate" Style="{StaticResource Link}" Content="更新 ›" Margin="0,3,0,0" HorizontalAlignment="Left"/>
            </StackPanel>
          </Border>
          <StackPanel Orientation="Horizontal">
            <Ellipse x:Name="AdminDot" Width="7" Height="7" Fill="#34C759" VerticalAlignment="Center"/>
            <TextBlock x:Name="AdminText" Text="系統管理員模式" Foreground="#6E6E73" FontSize="12" Margin="7,0,0,0"/>
          </StackPanel>
          <Button x:Name="BtnElevate" Style="{StaticResource Link}" Content="取得系統管理員權限 ›" Margin="14,6,0,0" Visibility="Collapsed" HorizontalAlignment="Left"/>
        </StackPanel>
        <Grid Margin="12,0" VerticalAlignment="Top">
        <!-- 選到的項目後面那塊白色毛玻璃，換頁時滑過去 -->
        <Border x:Name="NavInd" Height="40" CornerRadius="10" Background="#D9FFFFFF" VerticalAlignment="Top" Margin="0,1,0,0">
          <Border.Effect><DropShadowEffect BlurRadius="10" ShadowDepth="1" Direction="270" Opacity="0.08" Color="#28285A"/></Border.Effect>
          <Border.RenderTransform><TranslateTransform x:Name="NavIndMove"/></Border.RenderTransform>
        </Border>
        <StackPanel x:Name="NavStack">
          <RadioButton x:Name="NavHealth" Style="{StaticResource Nav}" IsChecked="True">
            <StackPanel Orientation="Horizontal">
              <TextBlock Text="&#xE95E;" FontFamily="{StaticResource Icons}" Foreground="#5B4BFF" FontSize="16" Width="28" VerticalAlignment="Center"/>
              <TextBlock Text="電腦健檢" VerticalAlignment="Center"/>
            </StackPanel>
          </RadioButton>
          <RadioButton x:Name="NavJunk" Style="{StaticResource Nav}">
            <StackPanel Orientation="Horizontal">
              <TextBlock Text="&#xEA99;" FontFamily="{StaticResource Icons}" Foreground="#5B4BFF" FontSize="16" Width="28" VerticalAlignment="Center"/>
              <TextBlock Text="垃圾清理" VerticalAlignment="Center"/>
            </StackPanel>
          </RadioButton>
          <RadioButton x:Name="NavRemove" Style="{StaticResource Nav}">
            <StackPanel Orientation="Horizontal">
              <TextBlock Text="&#xE74D;" FontFamily="{StaticResource Icons}" Foreground="#5B4BFF" FontSize="16" Width="28" VerticalAlignment="Center"/>
              <TextBlock Text="徹底移除" VerticalAlignment="Center"/>
            </StackPanel>
          </RadioButton>
          <RadioButton x:Name="NavTrack" Style="{StaticResource Nav}">
            <StackPanel Orientation="Horizontal">
              <TextBlock Text="&#xE81C;" FontFamily="{StaticResource Icons}" Foreground="#5B4BFF" FontSize="16" Width="28" VerticalAlignment="Center"/>
              <TextBlock Text="安裝追蹤" VerticalAlignment="Center"/>
            </StackPanel>
          </RadioButton>
          <RadioButton x:Name="NavHistory" Style="{StaticResource Nav}">
            <StackPanel Orientation="Horizontal">
              <TextBlock Text="&#xE7A7;" FontFamily="{StaticResource Icons}" Foreground="#5B4BFF" FontSize="16" Width="28" VerticalAlignment="Center"/>
              <TextBlock Text="復原紀錄" VerticalAlignment="Center"/>
            </StackPanel>
          </RadioButton>
          <RadioButton x:Name="NavStartup" Style="{StaticResource Nav}">
            <StackPanel Orientation="Horizontal">
              <TextBlock Text="&#xE7E8;" FontFamily="{StaticResource Icons}" Foreground="#5B4BFF" FontSize="16" Width="28" VerticalAlignment="Center"/>
              <TextBlock Text="開機啟動" VerticalAlignment="Center"/>
            </StackPanel>
          </RadioButton>
          <RadioButton x:Name="NavSpace" Style="{StaticResource Nav}">
            <StackPanel Orientation="Horizontal">
              <TextBlock Text="&#xEDA2;" FontFamily="{StaticResource Icons}" Foreground="#5B4BFF" FontSize="16" Width="28" VerticalAlignment="Center"/>
              <TextBlock Text="空間分析" VerticalAlignment="Center"/>
            </StackPanel>
          </RadioButton>
        </StackPanel>
        </Grid>
      </DockPanel>
    </Border>

    <Grid x:Name="PageHost" Grid.Column="1" Margin="32,26,32,14">
      <Grid.RowDefinitions>
        <RowDefinition/>
        <RowDefinition Height="Auto"/>
      </Grid.RowDefinitions>

      <!-- ===== 電腦健檢 ===== -->
      <DockPanel x:Name="PageHealth">
        <Border x:Name="HealthHero" DockPanel.Dock="Top" Style="{StaticResource Hero}" Margin="0,0,0,10">
          <Grid>
            <Grid.ColumnDefinitions>
              <ColumnDefinition Width="Auto"/>
              <ColumnDefinition/>
              <ColumnDefinition Width="Auto"/>
            </Grid.ColumnDefinitions>
            <Grid Width="96" Height="96">
              <Viewbox><Grid Width="120" Height="120">
                <Ellipse Stroke="#38FFFFFF" StrokeThickness="10"/>
                <Path x:Name="ScoreArc" Stroke="White" StrokeThickness="10" StrokeStartLineCap="Round" StrokeEndLineCap="Round"/>
              </Grid></Viewbox>
              <TextBlock x:Name="ScoreText" Text="--" FontSize="30" FontWeight="Bold" HorizontalAlignment="Center" VerticalAlignment="Center" FontFamily="Segoe UI Variable Display, Segoe UI"/>
            </Grid>
            <StackPanel Grid.Column="1" Margin="24,0" VerticalAlignment="Center">
              <TextBlock x:Name="ScoreTitle" Text="正在準備健檢" FontSize="28" FontWeight="Bold"/>
              <TextBlock x:Name="ScoreSub" Foreground="#D9FFFFFF" FontSize="13" Margin="0,4,0,0" TextTrimming="CharacterEllipsis"/>
            </StackPanel>
            <Button x:Name="BtnHealth" Grid.Column="2" Style="{StaticResource HeroBtn}" Content="開始健檢" VerticalAlignment="Center"/>
          </Grid>
        </Border>
        <ScrollViewer VerticalScrollBarVisibility="Auto" Margin="-12,0,-12,0" Padding="12,0">
          <ItemsControl x:Name="HealthList">
            <ItemsControl.ItemsPanel>
              <ItemsPanelTemplate><WrapPanel/></ItemsPanelTemplate>
            </ItemsControl.ItemsPanel>
            <ItemsControl.GroupStyle>
              <GroupStyle>
                <GroupStyle.HeaderTemplate>
                  <DataTemplate>
                    <TextBlock Text="{Binding Name}" FontSize="15" FontWeight="SemiBold" Margin="2,18,0,10"/>
                  </DataTemplate>
                </GroupStyle.HeaderTemplate>
              </GroupStyle>
            </ItemsControl.GroupStyle>
            <ItemsControl.ItemTemplate>
              <DataTemplate>
                <Border Width="252" Margin="0,0,16,16" Style="{StaticResource Card}" Padding="18,16" ToolTip="{Binding Detail}">
                  <StackPanel>
                    <DockPanel>
                      <Ellipse x:Name="Dot" Width="8" Height="8" Fill="#34C759" Margin="0,0,8,0" VerticalAlignment="Center"/>
                      <TextBlock Text="{Binding Title}" Style="{StaticResource Sub}" FontSize="13"/>
                    </DockPanel>
                    <TextBlock Text="{Binding Value}" FontSize="19" FontWeight="SemiBold" Margin="0,8,0,0" TextTrimming="CharacterEllipsis"/>
                    <ProgressBar x:Name="Bar" Value="{Binding Percent, Mode=OneWay}" Maximum="100" Margin="0,12,0,2"/>
                    <TextBlock Text="{Binding Detail}" Style="{StaticResource Sub}" Margin="0,8,0,0" TextWrapping="Wrap" MaxHeight="34"/>
                    <Button x:Name="FixBtn" Style="{StaticResource Link}" Tag="{Binding Fix}" Margin="0,10,0,0" HorizontalAlignment="Left">
                      <TextBlock><Run Text="{Binding FixLabel, Mode=OneWay}"/><Run Text=" ›"/></TextBlock>
                    </Button>
                  </StackPanel>
                </Border>
                <DataTemplate.Triggers>
                  <DataTrigger Binding="{Binding Status}" Value="warn">
                    <Setter TargetName="Dot" Property="Fill" Value="#FF9F0A"/>
                    <Setter TargetName="Bar" Property="Foreground" Value="#FF9F0A"/>
                  </DataTrigger>
                  <DataTrigger Binding="{Binding Status}" Value="bad">
                    <Setter TargetName="Dot" Property="Fill" Value="#FF3B30"/>
                    <Setter TargetName="Bar" Property="Foreground" Value="#FF3B30"/>
                  </DataTrigger>
                  <DataTrigger Binding="{Binding Status}" Value="info">
                    <Setter TargetName="Dot" Property="Fill" Value="#C7C7CC"/>
                    <Setter TargetName="Bar" Property="Foreground" Value="#5B4BFF"/>
                  </DataTrigger>
                  <DataTrigger Binding="{Binding HasBar}" Value="False">
                    <Setter TargetName="Bar" Property="Visibility" Value="Collapsed"/>
                  </DataTrigger>
                  <DataTrigger Binding="{Binding HasFix}" Value="False">
                    <Setter TargetName="FixBtn" Property="Visibility" Value="Collapsed"/>
                  </DataTrigger>
                </DataTemplate.Triggers>
              </DataTemplate>
            </ItemsControl.ItemTemplate>
          </ItemsControl>
        </ScrollViewer>
      </DockPanel>

      <!-- ===== 垃圾清理 ===== -->
      <DockPanel x:Name="PageJunk" Visibility="Collapsed">
        <!-- 主視覺：可以清出多少；清理中圓圈跟著跑，清完變綠色打勾 -->
        <Border x:Name="JunkHero" DockPanel.Dock="Top" Style="{StaticResource Hero}">
          <DockPanel>
            <Grid DockPanel.Dock="Left" Width="84" Height="84">
              <Ellipse Stroke="#38FFFFFF" StrokeThickness="8"/>
              <Path x:Name="JunkRing" Stroke="White" StrokeThickness="8" StrokeStartLineCap="Round" StrokeEndLineCap="Round"/>
              <TextBlock x:Name="JunkIcon" Text="&#xE945;" FontFamily="{StaticResource Icons}" FontSize="30" Foreground="White" HorizontalAlignment="Center" VerticalAlignment="Center"/>
              <Path x:Name="JunkTick" Data="M 27,43 L 38,54 L 58,32" Stroke="White" StrokeThickness="6" StrokeStartLineCap="Round" StrokeEndLineCap="Round" StrokeLineJoin="Round" Opacity="0"/>
            </Grid>
            <StackPanel DockPanel.Dock="Right" Orientation="Horizontal" VerticalAlignment="Center">
              <Button x:Name="BtnJunkScan" Style="{StaticResource HeroGhost}" Content="重新掃描" Margin="0,0,10,0"/>
              <Button x:Name="BtnJunkClean" Style="{StaticResource HeroBtn}" Content="清理" MinWidth="104" IsEnabled="False"/>
            </StackPanel>
            <StackPanel Margin="22,0,16,0" VerticalAlignment="Center">
              <TextBlock x:Name="JunkTotal" Text="還沒掃描" FontSize="30" FontWeight="Bold" FontFamily="Segoe UI Variable Display, Segoe UI, Microsoft JhengHei UI"/>
              <TextBlock x:Name="JunkSub" Foreground="#E6FFFFFF" FontSize="13" Margin="0,3,0,0" TextTrimming="CharacterEllipsis"/>
            </StackPanel>
          </DockPanel>
        </Border>
        <!-- C: 磁碟容量：已使用／可清掉／可用 -->
        <Border DockPanel.Dock="Top" Style="{StaticResource Card}" Padding="22,16,22,14" Margin="0,16,0,14">
          <StackPanel>
            <DockPanel>
              <TextBlock x:Name="DiskTotal" DockPanel.Dock="Right" Foreground="#8E8E93" FontSize="12.5"/>
              <TextBlock x:Name="DiskName" Text="C: 磁碟" Foreground="#6E6E73" FontSize="13" FontWeight="SemiBold"/>
            </DockPanel>
            <StackPanel Orientation="Horizontal" Margin="0,4,0,0">
              <TextBlock x:Name="DiskFree" Text="—" FontSize="26" FontWeight="Bold" FontFamily="Segoe UI Variable Display, Segoe UI"/>
              <TextBlock Text="可用" Foreground="#8E8E93" FontSize="13" VerticalAlignment="Bottom" Margin="8,0,0,5"/>
              <TextBlock x:Name="DiskDelta" Foreground="#139A72" FontSize="14" FontWeight="Bold" VerticalAlignment="Bottom" Margin="12,0,0,4" Opacity="0"/>
            </StackPanel>
            <Canvas x:Name="DiskCalloutHost" Height="28" Margin="0,2,0,0">
              <Border x:Name="DiskCallout" Background="#1D1D1F" CornerRadius="7" Padding="9,3" Visibility="Hidden">
                <TextBlock x:Name="DiskCalloutText" Foreground="White" FontSize="11.5" FontWeight="SemiBold"/>
              </Border>
            </Canvas>
            <Border x:Name="DiskBar" Height="24" CornerRadius="9">
              <Border.Background>
                <LinearGradientBrush StartPoint="0,0" EndPoint="1,0"><GradientStop Color="#C9F2E3" Offset="0"/><GradientStop Color="#E9FBF4" Offset="1"/></LinearGradientBrush>
              </Border.Background>
              <StackPanel Orientation="Horizontal">
                <Border x:Name="DiskUsed" Width="0" CornerRadius="9,0,0,9">
                  <Border.Background>
                    <LinearGradientBrush StartPoint="0,0" EndPoint="1,0"><GradientStop Color="#8E94A8" Offset="0"/><GradientStop Color="#7A5CFF" Offset="0.45"/><GradientStop Color="#4F9DFF" Offset="1"/></LinearGradientBrush>
                  </Border.Background>
                </Border>
                <Border x:Name="DiskJunk" Width="0">
                  <Border.Background>
                    <LinearGradientBrush StartPoint="0,0" EndPoint="8,8" MappingMode="Absolute" SpreadMethod="Repeat">
                      <GradientStop Color="#FF9F43" Offset="0"/><GradientStop Color="#FF9F43" Offset="0.5"/><GradientStop Color="#FFB86B" Offset="0.5"/><GradientStop Color="#FFB86B" Offset="1"/>
                    </LinearGradientBrush>
                  </Border.Background>
                </Border>
              </StackPanel>
            </Border>
            <StackPanel Orientation="Horizontal" Margin="0,10,0,0">
              <StackPanel.Resources><Style TargetType="TextBlock"><Setter Property="FontSize" Value="12"/><Setter Property="Foreground" Value="#6E6E73"/><Setter Property="VerticalAlignment" Value="Center"/></Style></StackPanel.Resources>
              <Border Width="9" Height="9" CornerRadius="3" Background="#7A5CFF" Margin="0,0,6,0"/><TextBlock Text="已使用"/><TextBlock x:Name="DiskLegUsed" Foreground="#1D1D1F" FontWeight="SemiBold" Margin="5,0,18,0"/>
              <Border Width="9" Height="9" CornerRadius="3" Background="#FF9F43" Margin="0,0,6,0"/><TextBlock Text="可清掉"/><TextBlock x:Name="DiskLegJunk" Foreground="#1D1D1F" FontWeight="SemiBold" Margin="5,0,18,0"/>
              <Border Width="9" Height="9" CornerRadius="3" Background="#9FE5CC" Margin="0,0,6,0"/><TextBlock Text="可用"/><TextBlock x:Name="DiskLegFree" Foreground="#1D1D1F" FontWeight="SemiBold" Margin="5,0,0,0"/>
            </StackPanel>
          </StackPanel>
        </Border>
        <!-- 每一類一張卡片 -->
        <ScrollViewer VerticalScrollBarVisibility="Auto" Margin="0,0,-8,0" Padding="0,0,8,0">
          <ItemsControl x:Name="JunkGrid">
            <ItemsControl.ItemsPanel>
              <ItemsPanelTemplate><UniformGrid Columns="3"/></ItemsPanelTemplate>
            </ItemsControl.ItemsPanel>
            <ItemsControl.ItemTemplate>
              <DataTemplate>
                <Border x:Name="Card" Margin="0,0,10,10" CornerRadius="14" Background="{StaticResource Glass}" BorderBrush="{StaticResource GlassLine}" BorderThickness="1"
                        ToolTip="{Binding Note}" ClipToBounds="True">
                  <Grid>
                    <DockPanel Margin="14,12">
                      <CheckBox DockPanel.Dock="Left" Style="{StaticResource Check}" IsChecked="{Binding Selected, Mode=TwoWay, UpdateSourceTrigger=PropertyChanged}" VerticalAlignment="Center" Margin="0,0,12,0"/>
                      <Border x:Name="Ico" DockPanel.Dock="Left" Width="38" Height="38" CornerRadius="11" Background="{StaticResource G4}" Margin="0,0,12,0" VerticalAlignment="Center">
                        <TextBlock x:Name="Glyph" Text="&#xE8B7;" FontFamily="{StaticResource Icons}" FontSize="17" Foreground="White" HorizontalAlignment="Center" VerticalAlignment="Center"/>
                      </Border>
                      <StackPanel VerticalAlignment="Center">
                        <TextBlock Text="{Binding Name}" FontWeight="SemiBold" FontSize="13.5" TextTrimming="CharacterEllipsis"/>
                        <TextBlock x:Name="Line2" Text="{Binding SizeText}" Foreground="#8E8E93" FontSize="12.5" Margin="0,2,0,0" TextTrimming="CharacterEllipsis"/>
                        <TextBlock x:Name="WarnLine" Text="{Binding Warn}" Foreground="#C2560C" FontSize="11.5" Margin="0,2,0,0" TextTrimming="CharacterEllipsis" ToolTip="{Binding Warn}"/>
                      </StackPanel>
                    </DockPanel>
                    <ProgressBar x:Name="Prog" Style="{x:Null}" Height="3" VerticalAlignment="Bottom" IsIndeterminate="True" Foreground="#7A5CFF" Background="Transparent" BorderThickness="0" Visibility="Collapsed"/>
                  </Grid>
                </Border>
                <DataTemplate.Triggers>
                  <DataTrigger Binding="{Binding Warn}" Value=""><Setter TargetName="WarnLine" Property="Visibility" Value="Collapsed"/></DataTrigger>
                  <DataTrigger Binding="{Binding Warn}" Value="{x:Null}"><Setter TargetName="WarnLine" Property="Visibility" Value="Collapsed"/></DataTrigger>
                  <!-- 每一類的圖示 -->
                  <DataTrigger Binding="{Binding Id}" Value="user-temp"><Setter TargetName="Ico" Property="Background" Value="{StaticResource G1}"/><Setter TargetName="Glyph" Property="Text" Value="&#xE8B7;"/></DataTrigger>
                  <DataTrigger Binding="{Binding Id}" Value="win-temp"><Setter TargetName="Ico" Property="Background" Value="{StaticResource G1}"/><Setter TargetName="Glyph" Property="Text" Value="&#xE8B7;"/></DataTrigger>
                  <DataTrigger Binding="{Binding Id}" Value="thumb"><Setter TargetName="Ico" Property="Background" Value="{StaticResource G5}"/><Setter TargetName="Glyph" Property="Text" Value="&#xEB9F;"/></DataTrigger>
                  <DataTrigger Binding="{Binding Id}" Value="crash"><Setter TargetName="Ico" Property="Background" Value="{StaticResource G6}"/><Setter TargetName="Glyph" Property="Text" Value="&#xE7BA;"/></DataTrigger>
                  <DataTrigger Binding="{Binding Id}" Value="crash-sys"><Setter TargetName="Ico" Property="Background" Value="{StaticResource G6}"/><Setter TargetName="Glyph" Property="Text" Value="&#xE7BA;"/></DataTrigger>
                  <DataTrigger Binding="{Binding Id}" Value="wu"><Setter TargetName="Ico" Property="Background" Value="{StaticResource G4}"/><Setter TargetName="Glyph" Property="Text" Value="&#xE895;"/></DataTrigger>
                  <DataTrigger Binding="{Binding Id}" Value="do"><Setter TargetName="Ico" Property="Background" Value="{StaticResource G4}"/><Setter TargetName="Glyph" Property="Text" Value="&#xE896;"/></DataTrigger>
                  <DataTrigger Binding="{Binding Id}" Value="cbs"><Setter TargetName="Ico" Property="Background" Value="{StaticResource G7}"/><Setter TargetName="Glyph" Property="Text" Value="&#xE9F9;"/></DataTrigger>
                  <DataTrigger Binding="{Binding Id}" Value="components"><Setter TargetName="Ico" Property="Background" Value="{StaticResource G7}"/><Setter TargetName="Glyph" Property="Text" Value="&#xE74C;"/></DataTrigger>
                  <DataTrigger Binding="{Binding Id}" Value="winold"><Setter TargetName="Ico" Property="Background" Value="{StaticResource G7}"/><Setter TargetName="Glyph" Property="Text" Value="&#xE7F8;"/></DataTrigger>
                  <DataTrigger Binding="{Binding Id}" Value="gpu"><Setter TargetName="Ico" Property="Background" Value="{StaticResource G3}"/><Setter TargetName="Glyph" Property="Text" Value="&#xE7F4;"/></DataTrigger>
                  <DataTrigger Binding="{Binding Id}" Value="steam-shader"><Setter TargetName="Ico" Property="Background" Value="{StaticResource G3}"/><Setter TargetName="Glyph" Property="Text" Value="&#xE7FC;"/></DataTrigger>
                  <DataTrigger Binding="{Binding Id}" Value="browser"><Setter TargetName="Ico" Property="Background" Value="{StaticResource G2}"/><Setter TargetName="Glyph" Property="Text" Value="&#xE774;"/></DataTrigger>
                  <DataTrigger Binding="{Binding Id}" Value="app-cache"><Setter TargetName="Ico" Property="Background" Value="{StaticResource G2}"/><Setter TargetName="Glyph" Property="Text" Value="&#xECAA;"/></DataTrigger>
                  <DataTrigger Binding="{Binding Id}" Value="dev-cache"><Setter TargetName="Ico" Property="Background" Value="{StaticResource G4}"/><Setter TargetName="Glyph" Property="Text" Value="&#xE943;"/></DataTrigger>
                  <DataTrigger Binding="{Binding Id}" Value="recycle"><Setter TargetName="Ico" Property="Background" Value="{StaticResource G5}"/><Setter TargetName="Glyph" Property="Text" Value="&#xE74D;"/></DataTrigger>
                  <!-- 清理中、清好了、沒完成 -->
                  <DataTrigger Binding="{Binding Phase}" Value="wait"><Setter TargetName="Line2" Property="Text" Value="等待中"/></DataTrigger>
                  <DataTrigger Binding="{Binding Phase}" Value="run">
                    <Setter TargetName="Prog" Property="Visibility" Value="Visible"/>
                    <Setter TargetName="Line2" Property="Text" Value="清理中…"/><Setter TargetName="Line2" Property="Foreground" Value="#5B4BFF"/>
                  </DataTrigger>
                  <DataTrigger Binding="{Binding Phase}" Value="done">
                    <Setter TargetName="Ico" Property="Background" Value="{StaticResource GDone}"/><Setter TargetName="Glyph" Property="Text" Value="&#xE73E;"/>
                    <Setter TargetName="Line2" Property="Text" Value="{Binding Status}"/><Setter TargetName="Line2" Property="Foreground" Value="#139A72"/><Setter TargetName="Line2" Property="FontWeight" Value="SemiBold"/>
                    <Setter TargetName="Card" Property="Background" Value="#D9FFFFFF"/>
                  </DataTrigger>
                  <DataTrigger Binding="{Binding Phase}" Value="skip">
                    <Setter TargetName="Line2" Property="Text" Value="{Binding Status}"/><Setter TargetName="Line2" Property="Foreground" Value="#8E8E93"/>
                  </DataTrigger>
                  <DataTrigger Binding="{Binding Phase}" Value="fail">
                    <Setter TargetName="Line2" Property="Text" Value="{Binding Status}"/><Setter TargetName="Line2" Property="Foreground" Value="#D70015"/>
                  </DataTrigger>
                </DataTemplate.Triggers>
              </DataTemplate>
            </ItemsControl.ItemTemplate>
          </ItemsControl>
        </ScrollViewer>
      </DockPanel>
      <!-- ===== 徹底移除 ===== -->
      <DockPanel x:Name="PageRemove" Visibility="Collapsed">
        <StackPanel DockPanel.Dock="Top">
          <TextBlock Text="徹底移除" Style="{StaticResource PageTitle}"/>
        </StackPanel>

        <DockPanel x:Name="RemoveBar" DockPanel.Dock="Bottom" Margin="0,14,0,0" Visibility="Collapsed">
          <StackPanel Orientation="Horizontal" DockPanel.Dock="Right" VerticalAlignment="Center">
            <Border Style="{StaticResource SegBox}" Margin="0,0,14,0">
              <StackPanel Orientation="Horizontal">
                <RadioButton x:Name="ModeRecycle" Style="{StaticResource Seg}" Content="資源回收筒" IsChecked="True" GroupName="ModeSeg"/>
                <RadioButton x:Name="ModePermanent" Style="{StaticResource Seg}" Content="永久刪除" GroupName="ModeSeg"/>
              </StackPanel>
            </Border>
            <Button x:Name="BtnRemove" Style="{StaticResource Danger}" Content="移除" MinWidth="96" IsEnabled="False"/>
          </StackPanel>
          <StackPanel Orientation="Horizontal" VerticalAlignment="Center">
            <Button x:Name="BtnAll" Style="{StaticResource Link}" Content="全選"/>
            <Button x:Name="BtnNone" Style="{StaticResource Link}" Content="全不選" Margin="14,0,0,0"/>
            <TextBlock x:Name="SelSummary" VerticalAlignment="Center" Margin="16,0" Foreground="#6E6E73" FontSize="13"/>
          </StackPanel>
        </DockPanel>

        <Grid Margin="0,14,0,0">
          <!-- 掃描結果 -->
          <DockPanel x:Name="ResultPanel" Visibility="Collapsed">
            <DockPanel DockPanel.Dock="Top" Margin="0,0,0,12">
              <Button x:Name="BtnBack" DockPanel.Dock="Left" Style="{StaticResource Link}" Content="‹ 所有程式" VerticalAlignment="Center" Margin="0,0,18,0"/>
              <StackPanel DockPanel.Dock="Right" Orientation="Horizontal" VerticalAlignment="Center">
                <Grid x:Name="KeywordArea" Width="230" ToolTip="用來找殘留的關鍵字，多個請用逗號分隔">
                  <TextBox x:Name="KeywordBox" Style="{StaticResource Field}" Height="32" Padding="4,0,0,0"/>
                  <TextBlock x:Name="KeywordHint" Text="關鍵字，例如 Riot, Vanguard" Foreground="#AEAEB2" Margin="14,0,0,0" VerticalAlignment="Center" IsHitTestVisible="False"/>
                </Grid>
                <Button x:Name="BtnScan" Style="{StaticResource Secondary}" Content="重新掃描" Height="32" Margin="8,0,0,0"/>
              </StackPanel>
              <TextBlock x:Name="ResultTitle" FontSize="17" FontWeight="SemiBold" VerticalAlignment="Center" TextTrimming="CharacterEllipsis"/>
            </DockPanel>
            <TextBlock x:Name="KeywordWarn" DockPanel.Dock="Top" Foreground="#C93400" Margin="2,0,0,10" TextWrapping="Wrap" FontSize="12.5">
              <TextBlock.Style>
                <Style TargetType="TextBlock">
                  <Style.Triggers>
                    <Trigger Property="Text" Value=""><Setter Property="Visibility" Value="Collapsed"/></Trigger>
                  </Style.Triggers>
                </Style>
              </TextBlock.Style>
            </TextBlock>
            <Grid>
              <ScrollViewer VerticalScrollBarVisibility="Auto" Margin="0,0,-8,0" Padding="0,0,8,0">
                <ItemsControl x:Name="LeftoverGrid">
                  <ItemsControl.ItemsPanel>
                    <ItemsPanelTemplate><UniformGrid Columns="2" VerticalAlignment="Top"/></ItemsPanelTemplate>
                  </ItemsControl.ItemsPanel>
                  <ItemsControl.ItemTemplate>
                    <DataTemplate>
                      <Border Margin="0,0,10,10" CornerRadius="14" Background="{StaticResource Glass}" BorderBrush="{StaticResource GlassLine}" BorderThickness="1" Padding="14,11">
                        <Border.ToolTip>
                          <TextBlock MaxWidth="520" TextWrapping="Wrap"><Run Text="{Binding Target, Mode=OneWay}"/><LineBreak/><Run Text="{Binding Note, Mode=OneWay}"/></TextBlock>
                        </Border.ToolTip>
                        <DockPanel>
                          <CheckBox DockPanel.Dock="Left" Style="{StaticResource Check}" IsChecked="{Binding Selected, Mode=TwoWay, UpdateSourceTrigger=PropertyChanged}" VerticalAlignment="Center" Margin="0,0,12,0"/>
                          <Border x:Name="Ico" DockPanel.Dock="Left" Width="36" Height="36" CornerRadius="10" Background="{StaticResource G4}" Margin="0,0,12,0" VerticalAlignment="Center">
                            <TextBlock x:Name="Glyph" Text="&#xE8A5;" FontFamily="{StaticResource Icons}" FontSize="16" Foreground="White" HorizontalAlignment="Center" VerticalAlignment="Center"/>
                          </Border>
                          <TextBlock x:Name="Size" DockPanel.Dock="Right" Text="{Binding SizeText}" Foreground="#8E8E93" FontSize="12.5" VerticalAlignment="Center" Margin="8,0,0,0"/>
                          <StackPanel VerticalAlignment="Center">
                            <TextBlock x:Name="Nm" Text="{Binding Target}" FontWeight="SemiBold" FontSize="13.5" TextTrimming="CharacterEllipsis"/>
                            <TextBlock Foreground="#8E8E93" FontSize="12" Margin="0,2,0,0" TextTrimming="CharacterEllipsis">
                              <Run Text="{Binding Type, Mode=OneWay}"/><Run Text="・"/><Run Text="{Binding Note, Mode=OneWay}"/>
                            </TextBlock>
                          </StackPanel>
                        </DockPanel>
                      </Border>
                      <DataTemplate.Triggers>
                        <DataTrigger Binding="{Binding SizeText}" Value="—"><Setter TargetName="Size" Property="Visibility" Value="Collapsed"/></DataTrigger>
                        <DataTrigger Binding="{Binding SizeText}" Value=""><Setter TargetName="Size" Property="Visibility" Value="Collapsed"/></DataTrigger>
                        <DataTrigger Binding="{Binding Big}" Value="True"><Setter TargetName="Nm" Property="Foreground" Value="#C2560C"/></DataTrigger>
                        <DataTrigger Binding="{Binding Kind}" Value="File"><Setter TargetName="Ico" Property="Background" Value="{StaticResource G5}"/><Setter TargetName="Glyph" Property="Text" Value="&#xE8A5;"/></DataTrigger>
                        <DataTrigger Binding="{Binding Kind}" Value="Folder"><Setter TargetName="Ico" Property="Background" Value="{StaticResource G5}"/><Setter TargetName="Glyph" Property="Text" Value="&#xE8B7;"/></DataTrigger>
                        <DataTrigger Binding="{Binding Kind}" Value="Registry"><Setter TargetName="Ico" Property="Background" Value="{StaticResource G4}"/><Setter TargetName="Glyph" Property="Text" Value="&#xE81E;"/></DataTrigger>
                        <DataTrigger Binding="{Binding Kind}" Value="RegValue"><Setter TargetName="Ico" Property="Background" Value="{StaticResource G4}"/><Setter TargetName="Glyph" Property="Text" Value="&#xE81E;"/></DataTrigger>
                        <DataTrigger Binding="{Binding Kind}" Value="RunValue"><Setter TargetName="Ico" Property="Background" Value="{StaticResource G1}"/><Setter TargetName="Glyph" Property="Text" Value="&#xE7E8;"/></DataTrigger>
                        <DataTrigger Binding="{Binding Kind}" Value="Service"><Setter TargetName="Ico" Property="Background" Value="{StaticResource G7}"/><Setter TargetName="Glyph" Property="Text" Value="&#xE713;"/></DataTrigger>
                        <DataTrigger Binding="{Binding Kind}" Value="Task"><Setter TargetName="Ico" Property="Background" Value="{StaticResource G1}"/><Setter TargetName="Glyph" Property="Text" Value="&#xE823;"/></DataTrigger>
                        <DataTrigger Binding="{Binding Kind}" Value="Firewall"><Setter TargetName="Ico" Property="Background" Value="{StaticResource G3}"/><Setter TargetName="Glyph" Property="Text" Value="&#xE83D;"/></DataTrigger>
                        <DataTrigger Binding="{Binding Kind}" Value="Process"><Setter TargetName="Ico" Property="Background" Value="{StaticResource G6}"/><Setter TargetName="Glyph" Property="Text" Value="&#xE9D9;"/></DataTrigger>
                        <DataTrigger Binding="{Binding Kind}" Value="PathEntry"><Setter TargetName="Ico" Property="Background" Value="{StaticResource G2}"/><Setter TargetName="Glyph" Property="Text" Value="&#xE8AD;"/></DataTrigger>
                      </DataTemplate.Triggers>
                    </DataTemplate>
                  </ItemsControl.ItemTemplate>
                </ItemsControl>
              </ScrollViewer>
              <Border x:Name="StatePanel" Style="{StaticResource Card}" Padding="40,34" HorizontalAlignment="Center" VerticalAlignment="Center" MaxWidth="520">
                <StackPanel>
                  <TextBlock x:Name="StateIcon" FontFamily="{StaticResource Icons}" FontSize="40" Foreground="#5B4BFF" HorizontalAlignment="Center" Margin="0,0,0,14"/>
                  <TextBlock x:Name="EmptyHint" FontSize="16" Foreground="#6E6E73" TextAlignment="Center" TextWrapping="Wrap" LineHeight="24"/>
                  <StackPanel x:Name="WaitButtons" Orientation="Horizontal" HorizontalAlignment="Center" Margin="0,20,0,0" Visibility="Collapsed">
                    <Button x:Name="BtnWaitDone" Style="{StaticResource Primary}" Content="解除安裝完成了，開始掃描"/>
                    <Button x:Name="BtnWaitCancel" Style="{StaticResource Secondary}" Content="取消" Margin="10,0,0,0"/>
                  </StackPanel>
                </StackPanel>
              </Border>
            </Grid>
          </DockPanel>
          <!-- 所有程式 -->
          <DockPanel x:Name="ProgramPanel">
            <DockPanel DockPanel.Dock="Bottom" Margin="0,14,0,0">
              <Button x:Name="BtnProgRemove" DockPanel.Dock="Right" Style="{StaticResource Primary}" Content="徹底移除" MinWidth="110" IsEnabled="False"/>
              <Button x:Name="BtnProgScan" DockPanel.Dock="Right" Style="{StaticResource Secondary}" Content="只掃描殘留" Margin="0,0,10,0" IsEnabled="False"
                      ToolTip="不解除安裝，只找它的殘留"/>
              <Button x:Name="BtnProgRefresh" DockPanel.Dock="Left" Style="{StaticResource Link}" Content="重新整理" VerticalAlignment="Center" Margin="0,0,14,0"/>
              <Button x:Name="BtnOrphanScan" DockPanel.Dock="Left" Style="{StaticResource Secondary}" Content="掃描整台電腦的殘留" Margin="0,0,14,0"
                      ToolTip="找出所有程式已經不在的殘留"/>
              <TextBlock x:Name="ProgSummary" VerticalAlignment="Center" Foreground="#6E6E73" FontSize="13" TextTrimming="CharacterEllipsis"/>
            </DockPanel>
            <Border x:Name="AlertBanner" DockPanel.Dock="Top" Visibility="Collapsed" Background="#FFF4E5" CornerRadius="12" Padding="18,10" Margin="0,0,0,12">
              <DockPanel>
                <StackPanel DockPanel.Dock="Right" Orientation="Horizontal" VerticalAlignment="Center">
                  <Button x:Name="BtnAlertIgnore" Style="{StaticResource Link}" Content="忽略" VerticalAlignment="Center" Margin="0,0,14,0"/>
                  <Button x:Name="BtnAlertClean" Style="{StaticResource Primary}" Content="清除殘留" Height="32"/>
                </StackPanel>
                <TextBlock Text="&#xE7BA;" FontFamily="{StaticResource Icons}" Foreground="#FF9F0A" FontSize="18" VerticalAlignment="Center" Margin="0,0,12,0"/>
                <TextBlock x:Name="AlertText" VerticalAlignment="Center" Foreground="#8A4B00" TextWrapping="Wrap"/>
              </DockPanel>
            </Border>
            <Border Style="{StaticResource Card}" Padding="4">
              <DockPanel>
                <Grid DockPanel.Dock="Top" Margin="10,10,10,6">
                  <TextBox x:Name="ProgSearch" Style="{StaticResource Field}" Height="34" Padding="24,0,0,0"/>
                  <TextBlock Text="&#xE721;" FontFamily="{StaticResource Icons}" Foreground="#8E8E93" FontSize="12" Margin="13,0,0,0" VerticalAlignment="Center" IsHitTestVisible="False"/>
                  <TextBlock x:Name="ProgHint" Text="搜尋程式，已經刪掉的程式也可以輸入名稱找殘留" Foreground="#AEAEB2" Margin="37,0,0,0" VerticalAlignment="Center" IsHitTestVisible="False"/>
                </Grid>
                <Grid>
                <DataGrid x:Name="ProgramGrid" SelectionMode="Single" IsReadOnly="True">
                  <DataGrid.Columns>
                    <DataGridTemplateColumn Header="名稱" Width="*" SortMemberPath="Name">
                      <DataGridTemplateColumn.CellTemplate>
                        <DataTemplate>
                          <DockPanel>
                            <Grid Width="28" Height="28" Margin="0,0,12,0" DockPanel.Dock="Left">
                              <Border x:Name="Tile" CornerRadius="7">
                                <Border.Background>
                                  <LinearGradientBrush StartPoint="0,0" EndPoint="0,1">
                                    <GradientStop Color="#F2F2F7" Offset="0"/>
                                    <GradientStop Color="#E3E3E8" Offset="1"/>
                                  </LinearGradientBrush>
                                </Border.Background>
                                <TextBlock Text="{Binding Initial}" FontWeight="SemiBold" FontSize="13" Foreground="#8E8E93"
                                           HorizontalAlignment="Center" VerticalAlignment="Center"/>
                              </Border>
                              <Image x:Name="Ico" Source="{Binding IconPath}" Width="28" Height="28" RenderOptions.BitmapScalingMode="HighQuality"/>
                            </Grid>
                            <Border x:Name="OrphanTag" DockPanel.Dock="Right" Background="#FFF4E5" CornerRadius="6" Padding="8,2" Margin="8,0,0,0"
                                    VerticalAlignment="Center" Visibility="Collapsed" ToolTip="程式已經不在，只剩紀錄">
                              <TextBlock Text="已移除・只剩殘留" FontSize="11.5" Foreground="#C93400"/>
                            </Border>
                            <Border x:Name="TrackTag" DockPanel.Dock="Right" Background="#ECEAFF" CornerRadius="6" Padding="8,2" Margin="8,0,0,0"
                                    VerticalAlignment="Center" Visibility="Collapsed" ToolTip="安裝時有追蹤，移除會照紀錄清">
                              <TextBlock Text="已追蹤" FontSize="11.5" Foreground="#4A3BD9"/>
                            </Border>
                            <TextBlock x:Name="ProgName" Text="{Binding Name}" FontWeight="SemiBold" VerticalAlignment="Center" TextTrimming="CharacterEllipsis"/>
                          </DockPanel>
                          <DataTemplate.Triggers>
                            <DataTrigger Binding="{Binding HasIcon}" Value="True">
                              <Setter TargetName="Tile" Property="Visibility" Value="Collapsed"/>
                            </DataTrigger>
                            <DataTrigger Binding="{Binding HasIcon}" Value="False">
                              <Setter TargetName="Ico" Property="Visibility" Value="Collapsed"/>
                            </DataTrigger>
                            <DataTrigger Binding="{Binding Tracked}" Value="True">
                              <Setter TargetName="TrackTag" Property="Visibility" Value="Visible"/>
                            </DataTrigger>
                            <DataTrigger Binding="{Binding Orphan}" Value="True">
                              <Setter TargetName="OrphanTag" Property="Visibility" Value="Visible"/>
                              <Setter TargetName="ProgName" Property="Foreground" Value="#8E8E93"/>
                            </DataTrigger>
                          </DataTemplate.Triggers>
                        </DataTemplate>
                      </DataGridTemplateColumn.CellTemplate>
                    </DataGridTemplateColumn>
                    <DataGridTextColumn Header="發行者" Binding="{Binding Publisher}" Width="200">
                      <DataGridTextColumn.ElementStyle>
                        <Style TargetType="TextBlock"><Setter Property="Foreground" Value="#6E6E73"/><Setter Property="TextTrimming" Value="CharacterEllipsis"/></Style>
                      </DataGridTextColumn.ElementStyle>
                    </DataGridTextColumn>
                    <DataGridTextColumn Header="大小" Binding="{Binding SizeText}" SortMemberPath="Size" Width="105"/>
                    <DataGridTextColumn Header="安裝日期" Binding="{Binding InstallDate}" Width="105">
                      <DataGridTextColumn.ElementStyle>
                        <Style TargetType="TextBlock"><Setter Property="Foreground" Value="#6E6E73"/></Style>
                      </DataGridTextColumn.ElementStyle>
                    </DataGridTextColumn>
                  </DataGrid.Columns>
                </DataGrid>
                <StackPanel x:Name="NoMatchPanel" Visibility="Collapsed" HorizontalAlignment="Center" VerticalAlignment="Center" MaxWidth="440">
                  <TextBlock x:Name="NoMatchText" FontSize="15" Foreground="#6E6E73" TextAlignment="Center" TextWrapping="Wrap" LineHeight="23"/>
                  <Button x:Name="BtnNoMatchScan" Style="{StaticResource Primary}" Margin="0,16,0,0" HorizontalAlignment="Center"/>
                </StackPanel>
                </Grid>
              </DockPanel>
            </Border>
          </DockPanel>
        </Grid>
      </DockPanel>

      <!-- ===== 安裝追蹤 ===== -->
      <DockPanel x:Name="PageTrack" Visibility="Collapsed">
        <StackPanel DockPanel.Dock="Top">
          <TextBlock Text="安裝追蹤" Style="{StaticResource PageTitle}"/>
        </StackPanel>
        <Border DockPanel.Dock="Top" Style="{StaticResource Card}" Padding="26,22" Margin="0,20,0,0">
          <DockPanel>
            <Border DockPanel.Dock="Left" Width="54" Height="54" CornerRadius="15" Background="#ECEAFF" Margin="0,0,20,0" VerticalAlignment="Center">
              <TextBlock x:Name="TrackGlyph" FontFamily="{StaticResource Icons}" FontSize="25" Foreground="#5B4BFF" Text="&#xE81C;"
                         HorizontalAlignment="Center" VerticalAlignment="Center"/>
            </Border>
            <StackPanel DockPanel.Dock="Right" Orientation="Horizontal" VerticalAlignment="Center" Margin="16,0,0,0">
              <Button x:Name="BtnTrackCancel" Style="{StaticResource Link}" Content="取消追蹤" VerticalAlignment="Center" Margin="0,0,16,0" Visibility="Collapsed"/>
              <Button x:Name="BtnTrackRun" Style="{StaticResource Secondary}" Content="開啟安裝檔…" Margin="0,0,10,0" Visibility="Collapsed"/>
              <Button x:Name="BtnTrack" Style="{StaticResource Primary}" Content="開始追蹤" MinWidth="120"/>
            </StackPanel>
            <StackPanel VerticalAlignment="Center">
              <TextBlock x:Name="TrackTitle" FontSize="17" FontWeight="SemiBold" Text="準備好安裝新程式了嗎？"/>
              <TextBlock x:Name="TrackText" Foreground="#6E6E73" Margin="0,5,0,0" TextWrapping="Wrap" LineHeight="20"/>
            </StackPanel>
          </DockPanel>
        </Border>
        <Border DockPanel.Dock="Top" Style="{StaticResource Card}" Padding="26,16" Margin="0,12,0,0">
          <DockPanel>
            <CheckBox x:Name="AutoTrackSwitch" DockPanel.Dock="Right" Style="{StaticResource Switch}" VerticalAlignment="Center"/>
            <StackPanel VerticalAlignment="Center">
              <TextBlock Text="自動追蹤每一次安裝" FontSize="15" FontWeight="SemiBold"/>
              <TextBlock x:Name="AutoTrackText" Foreground="#6E6E73" FontSize="12.5" Margin="0,3,0,0" TextWrapping="Wrap"
                         Text="新程式裝好後，自動記錄它加了什麼"/>
            </StackPanel>
          </DockPanel>
        </Border>

        <Grid>
        <!-- 追蹤結果：確認後儲存 -->
        <DockPanel x:Name="TrackReview" Visibility="Collapsed" Margin="0,16,0,0">
          <DockPanel DockPanel.Dock="Bottom" Margin="0,14,0,0">
            <Button x:Name="BtnTrackSave" DockPanel.Dock="Right" Style="{StaticResource Primary}" Content="儲存紀錄" MinWidth="110"/>
            <Button x:Name="BtnTrackDiscard" DockPanel.Dock="Right" Style="{StaticResource Secondary}" Content="不要儲存" Margin="0,0,10,0"/>
            <TextBlock Text="程式名稱" VerticalAlignment="Center" Foreground="#6E6E73" Margin="2,0,10,0"/>
            <TextBox x:Name="TrackName" Style="{StaticResource Field}" Height="34" Width="240" Padding="4,0,0,0" HorizontalAlignment="Left"/>
            <TextBlock x:Name="TrackSel" VerticalAlignment="Center" Foreground="#6E6E73" FontSize="13" Margin="16,0,0,0"/>
          </DockPanel>
          <Border Style="{StaticResource Card}" Padding="4">
            <DataGrid x:Name="TrackGrid">
              <DataGrid.RowStyle>
                <Style TargetType="DataGridRow">
                  <Style.Triggers>
                    <DataTrigger Binding="{Binding Big}" Value="True"><Setter Property="Foreground" Value="#C93400"/></DataTrigger>
                  </Style.Triggers>
                </Style>
              </DataGrid.RowStyle>
              <DataGrid.Columns>
                <DataGridTemplateColumn Header="" Width="46">
                  <DataGridTemplateColumn.CellTemplate>
                    <DataTemplate>
                      <CheckBox Style="{StaticResource Check}" IsChecked="{Binding Selected, Mode=TwoWay, UpdateSourceTrigger=PropertyChanged}" HorizontalAlignment="Center"/>
                    </DataTemplate>
                  </DataGridTemplateColumn.CellTemplate>
                </DataGridTemplateColumn>
                <DataGridTextColumn Header="類型" Binding="{Binding Type}" Width="110" IsReadOnly="True"/>
                <DataGridTextColumn Header="項目" Binding="{Binding Target}" Width="*" IsReadOnly="True"/>
                <DataGridTextColumn Header="大小" Binding="{Binding SizeText}" SortMemberPath="Size" Width="90" IsReadOnly="True"/>
                <DataGridTextColumn Header="說明" Binding="{Binding Note}" Width="240" IsReadOnly="True"/>
              </DataGrid.Columns>
            </DataGrid>
          </Border>
        </DockPanel>

        <!-- 已追蹤的程式 -->
        <DockPanel x:Name="TrackListPanel" Margin="0,24,0,0">
          <TextBlock DockPanel.Dock="Top" Text="已追蹤的程式" FontSize="15" FontWeight="SemiBold" Margin="4,0,0,10"/>
          <Border Style="{StaticResource Card}" Padding="4">
            <Grid>
              <DataGrid x:Name="TrackList" SelectionMode="Single" IsReadOnly="True">
                <DataGrid.Columns>
                  <DataGridTextColumn Header="程式" Binding="{Binding Name}" Width="*">
                    <DataGridTextColumn.ElementStyle>
                      <Style TargetType="TextBlock"><Setter Property="FontWeight" Value="SemiBold"/><Setter Property="TextTrimming" Value="CharacterEllipsis"/></Style>
                    </DataGridTextColumn.ElementStyle>
                  </DataGridTextColumn>
                  <DataGridTextColumn Header="方式" Binding="{Binding Mode}" Width="80"/>
                  <DataGridTextColumn Header="追蹤時間" Binding="{Binding Date}" Width="160"/>
                  <DataGridTextColumn Header="記錄項目" Binding="{Binding Count}" Width="100"/>
                  <DataGridTemplateColumn Header="" Width="110">
                    <DataGridTemplateColumn.CellTemplate>
                      <DataTemplate>
                        <Button Style="{StaticResource Link}" Content="刪除紀錄" Tag="{Binding Id}" HorizontalAlignment="Left"/>
                      </DataTemplate>
                    </DataGridTemplateColumn.CellTemplate>
                  </DataGridTemplateColumn>
                </DataGrid.Columns>
              </DataGrid>
              <TextBlock x:Name="TrackListEmpty" HorizontalAlignment="Center" VerticalAlignment="Center" Foreground="#8E8E93" FontSize="14"
                         TextAlignment="Center" IsHitTestVisible="False" Text="還沒有追蹤過任何安裝"/>
            </Grid>
          </Border>
        </DockPanel>
        </Grid>
      </DockPanel>

      <!-- ===== 復原紀錄 ===== -->
      <DockPanel x:Name="PageHistory" Visibility="Collapsed">
        <StackPanel DockPanel.Dock="Top" Margin="0,0,0,20">
          <TextBlock Text="復原紀錄" Style="{StaticResource PageTitle}"/>
          <TextBlock x:Name="HistorySub" Foreground="#8E8E93" FontSize="12" Margin="0,6,0,0" TextWrapping="Wrap"/>
        </StackPanel>
        <Grid>
          <!-- 每一次移除 -->
          <Border x:Name="HistoryListPanel" Style="{StaticResource Card}" Padding="4">
            <Grid>
              <DataGrid x:Name="HistoryList" SelectionMode="Single" IsReadOnly="True" Cursor="Hand">
                <DataGrid.Columns>
                  <DataGridTextColumn Header="移除的程式" Binding="{Binding Title}" Width="*">
                    <DataGridTextColumn.ElementStyle>
                      <Style TargetType="TextBlock"><Setter Property="FontWeight" Value="SemiBold"/><Setter Property="TextTrimming" Value="CharacterEllipsis"/></Style>
                    </DataGridTextColumn.ElementStyle>
                  </DataGridTextColumn>
                  <DataGridTextColumn Header="時間" Binding="{Binding Date}" Width="150"/>
                  <DataGridTextColumn Header="項目" Binding="{Binding Count}" Width="70"/>
                  <DataGridTextColumn Header="方式" Binding="{Binding ModeText}" Width="110"/>
                  <DataGridTextColumn Header="狀態" Binding="{Binding State}" Width="120">
                    <DataGridTextColumn.ElementStyle>
                      <Style TargetType="TextBlock"><Setter Property="Foreground" Value="#6E6E73"/></Style>
                    </DataGridTextColumn.ElementStyle>
                  </DataGridTextColumn>
                  <DataGridTemplateColumn Header="" Width="70">
                    <DataGridTemplateColumn.CellTemplate>
                      <DataTemplate><TextBlock Text="查看 ›" Foreground="#5B4BFF" VerticalAlignment="Center"/></DataTemplate>
                    </DataGridTemplateColumn.CellTemplate>
                  </DataGridTemplateColumn>
                </DataGrid.Columns>
              </DataGrid>
              <TextBlock x:Name="HistoryEmpty" HorizontalAlignment="Center" VerticalAlignment="Center" Foreground="#8E8E93" FontSize="14"
                         TextAlignment="Center" IsHitTestVisible="False" Text="還沒有移除過任何東西"/>
            </Grid>
          </Border>
          <!-- 某一次移除的內容 -->
          <DockPanel x:Name="HistoryDetail" Visibility="Collapsed">
            <DockPanel DockPanel.Dock="Top" Margin="0,0,0,12">
              <Button x:Name="BtnHistoryBack" DockPanel.Dock="Left" Style="{StaticResource Link}" Content="‹ 所有紀錄" VerticalAlignment="Center" Margin="0,0,18,0"/>
              <Button x:Name="BtnHistoryFolder" DockPanel.Dock="Right" Style="{StaticResource Link}" Content="開啟備份資料夾" VerticalAlignment="Center"/>
              <TextBlock x:Name="HistoryTitle" FontSize="17" FontWeight="SemiBold" VerticalAlignment="Center" TextTrimming="CharacterEllipsis"/>
            </DockPanel>
            <DockPanel DockPanel.Dock="Bottom" Margin="0,14,0,0">
              <Button x:Name="BtnRestore" DockPanel.Dock="Right" Style="{StaticResource Primary}" Content="放回原位" MinWidth="110" IsEnabled="False"/>
              <Button x:Name="BtnHistAll" Style="{StaticResource Link}" Content="全選"/>
              <Button x:Name="BtnHistNone" Style="{StaticResource Link}" Content="全不選" Margin="14,0,0,0"/>
              <TextBlock x:Name="HistorySel" VerticalAlignment="Center" Margin="16,0" Foreground="#6E6E73" FontSize="13"/>
            </DockPanel>
            <Border Style="{StaticResource Card}" Padding="4">
              <DataGrid x:Name="HistoryGrid">
                <DataGrid.RowStyle>
                  <Style TargetType="DataGridRow">
                    <Style.Triggers>
                      <DataTrigger Binding="{Binding Big}" Value="True"><Setter Property="Foreground" Value="#AEAEB2"/></DataTrigger>
                    </Style.Triggers>
                  </Style>
                </DataGrid.RowStyle>
                <DataGrid.Columns>
                  <DataGridTemplateColumn Header="" Width="46">
                    <DataGridTemplateColumn.CellTemplate>
                      <DataTemplate>
                        <CheckBox x:Name="Chk" Style="{StaticResource Check}" IsChecked="{Binding Selected, Mode=TwoWay, UpdateSourceTrigger=PropertyChanged}" HorizontalAlignment="Center"/>
                        <DataTemplate.Triggers>
                          <DataTrigger Binding="{Binding Big}" Value="True"><Setter TargetName="Chk" Property="Visibility" Value="Hidden"/></DataTrigger>
                        </DataTemplate.Triggers>
                      </DataTemplate>
                    </DataGridTemplateColumn.CellTemplate>
                  </DataGridTemplateColumn>
                  <DataGridTextColumn Header="類型" Binding="{Binding Type}" Width="140" IsReadOnly="True"/>
                  <DataGridTextColumn Header="項目" Binding="{Binding Target}" Width="*" IsReadOnly="True"/>
                  <DataGridTextColumn Header="狀態" Binding="{Binding Note}" Width="190" IsReadOnly="True"/>
                </DataGrid.Columns>
              </DataGrid>
            </Border>
          </DockPanel>
        </Grid>
      </DockPanel>

      <!-- ===== 開機啟動 ===== -->
      <DockPanel x:Name="PageStartup" Visibility="Collapsed">
        <StackPanel DockPanel.Dock="Top" Margin="0,0,0,20">
          <TextBlock Text="開機啟動" Style="{StaticResource PageTitle}"/>
          <TextBlock x:Name="StartupSummary" Style="{StaticResource PageSub}" Text=""/>
        </StackPanel>
        <Border Style="{StaticResource Card}" Padding="4">
          <DataGrid x:Name="StartupGrid" SelectionMode="Single">
            <DataGrid.Columns>
              <DataGridTextColumn Header="名稱" Binding="{Binding Name}" Width="230" IsReadOnly="True">
                <DataGridTextColumn.ElementStyle>
                  <Style TargetType="TextBlock"><Setter Property="FontWeight" Value="SemiBold"/><Setter Property="TextTrimming" Value="CharacterEllipsis"/></Style>
                </DataGridTextColumn.ElementStyle>
              </DataGridTextColumn>
              <DataGridTextColumn Header="執行的程式" Binding="{Binding Command}" Width="*" IsReadOnly="True">
                <DataGridTextColumn.ElementStyle>
                  <Style TargetType="TextBlock"><Setter Property="Foreground" Value="#8E8E93"/><Setter Property="FontSize" Value="12.5"/><Setter Property="TextTrimming" Value="CharacterEllipsis"/></Style>
                </DataGridTextColumn.ElementStyle>
              </DataGridTextColumn>
              <DataGridTextColumn Header="範圍" Binding="{Binding Scope}" Width="150" IsReadOnly="True">
                <DataGridTextColumn.ElementStyle>
                  <Style TargetType="TextBlock"><Setter Property="Foreground" Value="#6E6E73"/></Style>
                </DataGridTextColumn.ElementStyle>
              </DataGridTextColumn>
              <DataGridTemplateColumn Header="開機啟動" Width="90">
                <DataGridTemplateColumn.CellTemplate>
                  <DataTemplate>
                    <CheckBox Style="{StaticResource Switch}" IsChecked="{Binding Enabled, Mode=TwoWay, UpdateSourceTrigger=PropertyChanged}" HorizontalAlignment="Left"/>
                  </DataTemplate>
                </DataGridTemplateColumn.CellTemplate>
              </DataGridTemplateColumn>
            </DataGrid.Columns>
          </DataGrid>
        </Border>
      </DockPanel>

      <!-- ===== 空間分析 ===== -->
      <DockPanel x:Name="PageSpace" Visibility="Collapsed">
        <StackPanel DockPanel.Dock="Top">
          <TextBlock Text="空間分析" Style="{StaticResource PageTitle}"/>
          <WrapPanel x:Name="DrivePanel" Margin="-4,18,0,0"/>
          <DockPanel Margin="0,14,0,10">
            <Button x:Name="BtnOpenFolder" DockPanel.Dock="Right" Style="{StaticResource Link}" Content="在檔案總管開啟 ›" VerticalAlignment="Center"/>
            <Button x:Name="BtnUp" DockPanel.Dock="Left" Style="{StaticResource Link}" Content="‹ 上一層" VerticalAlignment="Center" Margin="0,0,16,0"/>
            <TextBlock x:Name="SpacePathText" VerticalAlignment="Center" FontSize="15" FontWeight="SemiBold" TextTrimming="CharacterEllipsis"/>
            <TextBlock x:Name="SpaceSummary" VerticalAlignment="Center" Foreground="#8E8E93" FontSize="13" Margin="12,0"/>
          </DockPanel>
        </StackPanel>
        <Border Style="{StaticResource Card}" Padding="8">
          <ListBox x:Name="SpaceList" BorderThickness="0" Background="Transparent" HorizontalContentAlignment="Stretch"
                   ItemContainerStyle="{StaticResource ListItem}" ScrollViewer.HorizontalScrollBarVisibility="Disabled">
            <ListBox.ItemTemplate>
              <DataTemplate>
                <Grid>
                  <Grid.ColumnDefinitions>
                    <ColumnDefinition Width="280"/>
                    <ColumnDefinition/>
                    <ColumnDefinition Width="96"/>
                  </Grid.ColumnDefinitions>
                  <StackPanel Orientation="Horizontal">
                    <TextBlock Text="&#xE8B7;" FontFamily="{StaticResource Icons}" Foreground="#5AC8FA" FontSize="15" VerticalAlignment="Center" Margin="0,0,10,0"/>
                    <TextBlock Text="{Binding Name}" TextTrimming="CharacterEllipsis" VerticalAlignment="Center"/>
                  </StackPanel>
                  <ProgressBar Grid.Column="1" Value="{Binding Bar, Mode=OneWay}" Maximum="100" Height="7" Foreground="#5B4BFF" Margin="14,0"/>
                  <TextBlock Grid.Column="2" Text="{Binding SizeText}" HorizontalAlignment="Right" VerticalAlignment="Center" FontWeight="SemiBold"/>
                </Grid>
              </DataTemplate>
            </ListBox.ItemTemplate>
          </ListBox>
        </Border>
      </DockPanel>

      <!-- 狀態列 -->
      <StackPanel Grid.Row="1" Orientation="Horizontal" Margin="0,12,0,0" Height="18">
        <ProgressBar x:Name="Busy" Style="{x:Null}" Width="90" Height="3" IsIndeterminate="True" Visibility="Collapsed"
                     Foreground="#5B4BFF" Background="#E5E5EA" BorderThickness="0" Margin="0,0,10,0" VerticalAlignment="Center"/>
        <TextBlock x:Name="StatusText" Foreground="#8E8E93" FontSize="12" VerticalAlignment="Center"/>
      </StackPanel>
    </Grid>
  </Grid>
</Window>
'@

[xml]$Xaml = $XamlText
# 讓工作列顯示 Clarity 自己的圖示，不跟 PowerShell 混在一起
[void][Cleaner.Native]::SetCurrentProcessExplicitAppUserModelID('Clarity.SystemCleaner')
$window = [Windows.Markup.XamlReader]::Load((New-Object System.Xml.XmlNodeReader $Xaml))
$IconFile = Join-Path $PSScriptRoot 'Clarity.ico'
if (Test-Path -LiteralPath $IconFile) {
    try { $window.Icon = [System.Windows.Media.Imaging.BitmapFrame]::Create((New-Object Uri $IconFile)) } catch { }
}
$BrandPng = Join-Path $PSScriptRoot 'Clarity.png'
if (Test-Path -LiteralPath $BrandPng) {
    try { $window.FindName('BrandIcon').Source = [System.Windows.Media.Imaging.BitmapFrame]::Create((New-Object Uri $BrandPng)) } catch { }
}

# 在 Clarity 資料夾裡放一個帶圖示的捷徑（資料夾搬家後也會自動更新路徑）
function Update-ClarityShortcut {
    try {
        $lnk = Join-Path $PSScriptRoot 'Clarity.lnk'
        $sh = New-Object -ComObject WScript.Shell
        $s = $sh.CreateShortcut($lnk)
        $wantArgs = "-NoProfile -ExecutionPolicy Bypass -STA -WindowStyle Hidden -File `"$AppScript`""
        if ($s.Arguments -ne $wantArgs -or -not (Test-Path -LiteralPath $lnk)) {
            $s.TargetPath = "$env:windir\System32\WindowsPowerShell\v1.0\powershell.exe"
            $s.Arguments = $wantArgs
            $s.WorkingDirectory = $PSScriptRoot
            $s.IconLocation = "$IconFile,0"
            $s.WindowStyle = 7
            $s.Description = 'Clarity — 系統深層清理'
            $s.Save()
        }
    } catch { }
}
if (-not $SelfTest -and -not $Snapshot) { Update-ClarityShortcut }
$ui = @{}
foreach ($m in [regex]::Matches($XamlText, 'x:Name="(\w+)"')) {
    $el = $window.FindName($m.Groups[1].Value)
    if ($el) { $ui[$m.Groups[1].Value] = $el }
}

if ($SelfTest) {
    $need = 'NavHealth', 'NavRemove', 'NavStartup', 'NavSpace', 'PageHealth', 'PageRemove', 'PageStartup', 'PageSpace', 'BtnHealth',
    'HealthList', 'ScoreArc', 'BtnScan', 'KeywordBox', 'LeftoverGrid', 'BtnRemove', 'StartupGrid', 'SpaceList', 'DrivePanel', 'Busy',
    'ProgramGrid', 'ProgramPanel', 'ResultPanel', 'RemoveBar', 'ProgSearch', 'BtnProgScan', 'BtnProgRemove', 'BtnBack', 'ResultTitle',
    'StatePanel', 'StateIcon', 'EmptyHint', 'WaitButtons', 'BtnWaitDone', 'BtnWaitCancel', 'NoMatchPanel', 'NoMatchText', 'BtnNoMatchScan', 'KeywordWarn',
    'NavTrack', 'PageTrack', 'BtnTrack', 'BtnTrackRun', 'BtnTrackCancel', 'TrackGlyph', 'TrackTitle', 'TrackText', 'TrackReview', 'TrackGrid',
    'TrackName', 'TrackSel', 'BtnTrackSave', 'BtnTrackDiscard', 'TrackListPanel', 'TrackList', 'TrackListEmpty', 'AutoTrackSwitch', 'AutoTrackText', 'NavHistory', 'PageHistory', 'HistoryList', 'HistoryListPanel', 'HistoryEmpty', 'HistoryDetail', 'BtnHistoryBack', 'BtnHistoryFolder', 'HistoryTitle', 'BtnRestore', 'BtnHistAll', 'BtnHistNone', 'HistorySel', 'HistoryGrid', 'AlertBanner', 'AlertText', 'BtnAlertClean', 'BtnAlertIgnore', 'BtnOrphanScan', 'KeywordArea', 'HistorySub',
    'NavJunk', 'PageJunk', 'JunkGrid', 'BtnJunkScan', 'BtnJunkClean', 'JunkTotal', 'JunkSub', 'JunkIcon', 'JunkHero', 'JunkRing', 'JunkTick', 'DiskBar', 'DiskUsed', 'DiskJunk', 'DiskCallout', 'NavInd', 'NavIndMove', 'NavStack', 'HealthHero', 'Root', 'SideBar'
    $missing = @($need | Where-Object { -not $ui.ContainsKey($_) })
    if ($missing) { "MISSING: $($missing -join ', ')"; exit 1 }
    "XAML OK ($($ui.Count) controls)"
    exit 0
}

# ------------------------------------------------------------
# 小工具
# ------------------------------------------------------------
function Show-Message([string]$Text, [string]$Icon = 'Information', [string]$Buttons = 'OK') {
    [System.Windows.MessageBox]::Show($window, $Text, 'Clarity', $Buttons, $Icon)
}
function Show-Error($Err) {
    $msg = "$Err"
    if ($Err -is [System.Management.Automation.ErrorRecord]) { $msg = $Err.Exception.Message }
    [void](Show-Message "發生錯誤：`n$msg" 'Error')
}
function ConvertTo-Base($Arr) {
    $list = New-Object System.Collections.ObjectModel.ObservableCollection[object]
    foreach ($x in @($Arr)) {
        if ($null -eq $x) { continue }
        $b = $x.psobject.BaseObject
        if ($b -is [System.Management.Automation.PSCustomObject]) { $list.Add($x) } else { $list.Add($b) }
    }
    , $list
}
function Set-Status([string]$Text) { $ui.StatusText.Text = $Text }
$script:BrushConv = New-Object System.Windows.Media.BrushConverter
function Get-Brush([string]$Hex) { $script:BrushConv.ConvertFromString($Hex) }

# ------------------------------------------------------------
# 毛玻璃視窗：Windows 11 的 Acrylic 背景，桌面會透進來；不支援的系統維持一般底色
# ------------------------------------------------------------
if (-not ('Cleaner.Glass' -as [type])) {
    Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
namespace Cleaner {
    public static class Glass {
        [StructLayout(LayoutKind.Sequential)] public struct MARGINS { public int L, R, T, B; }
        [DllImport("dwmapi.dll")] static extern int DwmExtendFrameIntoClientArea(IntPtr h, ref MARGINS m);
        [DllImport("dwmapi.dll")] static extern int DwmSetWindowAttribute(IntPtr h, int attr, ref int val, int size);
        public static bool Enable(IntPtr h) {
            int dark = 0; DwmSetWindowAttribute(h, 20, ref dark, 4);        // 淺色
            int round = 2; DwmSetWindowAttribute(h, 33, ref round, 4);      // 圓角
            MARGINS m = new MARGINS { L = -1, R = -1, T = -1, B = -1 };
            DwmExtendFrameIntoClientArea(h, ref m);
            int type = 3;                                                    // 3 = Acrylic
            return DwmSetWindowAttribute(h, 38, ref type, 4) == 0;
        }
    }
}
'@
}
$script:GlassOn = $false
if (-not $Snapshot) {
    $window.Add_SourceInitialized({
            try {
                $build = [int](Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion' -ErrorAction Stop).CurrentBuildNumber
                if ($build -lt 22621) { return }
                $h = (New-Object System.Windows.Interop.WindowInteropHelper $window).Handle
                if (-not [Cleaner.Glass]::Enable($h)) { return }
                [System.Windows.Interop.HwndSource]::FromHwnd($h).CompositionTarget.BackgroundColor = [System.Windows.Media.Colors]::Transparent
                $window.Background = [System.Windows.Media.Brushes]::Transparent
                $ui.Root.Background = Get-Brush '#8CF4F5FA'
                $ui.SideBar.Background = Get-Brush '#38FFFFFF'
                $script:GlassOn = $true
            } catch { }
        })
}

# ------------------------------------------------------------
# 動畫小工具
# ------------------------------------------------------------
# 數字跑動：每一格畫面算一次（緩出），Apply 拿到目前的值
$script:Tweens = New-Object System.Collections.ArrayList
$script:TweenTimer = New-Object System.Windows.Threading.DispatcherTimer
$script:TweenTimer.Interval = [TimeSpan]::FromMilliseconds(16)
$script:TweenTimer.Add_Tick({
        $now = Get-Date
        foreach ($tw in @($script:Tweens)) {
            $p = [Math]::Min(1.0, ($now - $tw.Start).TotalMilliseconds / $tw.Ms)
            $e = 1 - [Math]::Pow(1 - $p, 3)
            try { & $tw.Apply ($tw.From + ($tw.To - $tw.From) * $e) } catch { }
            if ($p -ge 1) { $script:Tweens.Remove($tw) }
        }
        if (-not $script:Tweens.Count) { $script:TweenTimer.Stop() }
    })
function Start-Tween([double]$From, [double]$To, [int]$Ms, [string]$Key, [scriptblock]$Apply) {
    # 同一個東西只留最新的動畫
    foreach ($tw in @($script:Tweens | Where-Object { $_.Key -eq $Key })) { $script:Tweens.Remove($tw) }
    if ($Snapshot -or $Ms -le 0) { & $Apply $To; return }
    [void]$script:Tweens.Add(@{ Key = $Key; From = $From; To = $To; Ms = $Ms; Start = Get-Date; Apply = $Apply })
    $script:TweenTimer.Start()
}
function New-Ease([string]$Kind = 'Cubic') {
    $e = if ($Kind -eq 'Back') { New-Object System.Windows.Media.Animation.BackEase -Property @{ Amplitude = 0.35 } } else { New-Object System.Windows.Media.Animation.CubicEase }
    $e.EasingMode = 'EaseOut'; $e
}
function Start-Anim($Target, $Prop, [double]$To, [int]$Ms, [int]$Delay = 0, $From = $null, [string]$Ease = 'Cubic') {
    if ($Snapshot) { $Target.BeginAnimation($Prop, $null); $Target.SetValue($Prop, $To); return }
    $a = New-Object System.Windows.Media.Animation.DoubleAnimation
    $a.To = $To
    if ($null -ne $From) { $a.From = [double]$From }
    $a.Duration = New-Object System.Windows.Duration ([TimeSpan]::FromMilliseconds([Math]::Max(1, $Ms)))
    $a.BeginTime = [TimeSpan]::FromMilliseconds($Delay)
    $a.EasingFunction = New-Ease $Ease
    $Target.BeginAnimation($Prop, $a)
}
# 圓弧（進度圈、健康分數）
function Get-ArcGeometry([double]$Cx, [double]$Cy, [double]$R, [double]$Frac) {
    if ($Frac -le 0.002) { return $null }
    $inv = [Globalization.CultureInfo]::InvariantCulture
    $s = [Math]::Min(0.9999, $Frac)
    $a = 2 * [Math]::PI * $s
    $x = $Cx + $R * [Math]::Sin($a); $y = $Cy - $R * [Math]::Cos($a)
    $large = if ($s -gt 0.5) { 1 } else { 0 }
    [System.Windows.Media.Geometry]::Parse(("M {0},{1} A {2},{2} 0 {3} 1 {4},{5}" -f $Cx.ToString($inv), ($Cy - $R).ToString($inv), $R.ToString($inv), $large, $x.ToString('F2', $inv), $y.ToString('F2', $inv)))
}
# 清單裡的卡片一張一張浮上來
function Show-CardsIn($Items) {
    if ($Snapshot) { return }
    $script:CardsTarget = $Items
    [void]$window.Dispatcher.BeginInvoke([Action] {
            $ic = $script:CardsTarget
            $n = [Math]::Min(24, $ic.Items.Count)
            for ($i = 0; $i -lt $n; $i++) {
                $c = $ic.ItemContainerGenerator.ContainerFromIndex($i)
                if (-not $c) { continue }
                $tt = New-Object System.Windows.Media.TranslateTransform 0, 14
                $c.RenderTransform = $tt
                $c.Opacity = 0
                Start-Anim $c ([System.Windows.UIElement]::OpacityProperty) 1 380 (60 + $i * 35)
                Start-Anim $tt ([System.Windows.Media.TranslateTransform]::YProperty) 0 420 (60 + $i * 35)
            }
        }, [System.Windows.Threading.DispatcherPriority]::Loaded)
}

# ------------------------------------------------------------
# 背景工作（避免畫面卡住）
# ------------------------------------------------------------
$script:Jobs = New-Object System.Collections.ArrayList
function Start-Work {
    param([string]$Status, [scriptblock]$Work, [object[]]$Arguments = @(), [scriptblock]$Done)
    $rs = [runspacefactory]::CreateRunspace()
    $rs.ApartmentState = 'STA'
    $rs.Open()
    $ps = [powershell]::Create()
    $ps.Runspace = $rs
    $corePathEsc = $CorePath -replace "'", "''"
    [void]$ps.AddScript(". '$corePathEsc'`n" + $Work.ToString())
    foreach ($a in $Arguments) { [void]$ps.AddArgument($a) }
    $h = $ps.BeginInvoke()
    [void]$script:Jobs.Add(@{ PS = $ps; H = $h; RS = $rs; Done = $Done; Status = $Status })
    $ui.Busy.Visibility = 'Visible'
    Set-Status $Status
}

$timer = New-Object System.Windows.Threading.DispatcherTimer
$timer.Interval = [TimeSpan]::FromMilliseconds(150)
$timer.Add_Tick({
        foreach ($j in @($script:Jobs)) {
            if (-not $j.H.IsCompleted) { continue }
            $script:Jobs.Remove($j)
            $out = $null; $err = $null
            try { $out = $j.PS.EndInvoke($j.H) } catch {
                $err = $_.Exception.Message
                if ($_.Exception.InnerException) { $err = $_.Exception.InnerException.Message }
            }
            $j.PS.Dispose(); $j.RS.Dispose()
            if ($script:Jobs.Count -eq 0) { $ui.Busy.Visibility = 'Collapsed'; Set-Status '' }
            else { Set-Status $script:Jobs[0].Status }
            try { & $j.Done $out $err } catch { Show-Error $_ }
        }
    })

# ------------------------------------------------------------
# 權限狀態
# ------------------------------------------------------------
$script:IsAdmin = Test-IsAdmin
if (-not $script:IsAdmin) {
    $ui.AdminDot.Fill = Get-Brush '#FF9F0A'
    $ui.AdminText.Text = '一般模式'
    $ui.BtnElevate.Visibility = 'Visible'
}
$ui.BtnElevate.Add_Click({
        try { Start-Elevated; $window.Close() } catch { [void](Show-Message '沒有取得系統管理員權限，繼續使用一般模式。') }
    })

# ------------------------------------------------------------
# 分頁切換
# ------------------------------------------------------------
$script:Pages = [ordered]@{ NavHealth = 'PageHealth'; NavJunk = 'PageJunk'; NavRemove = 'PageRemove'; NavTrack = 'PageTrack'; NavHistory = 'PageHistory'; NavStartup = 'PageStartup'; NavSpace = 'PageSpace' }
# 選單後面那塊白色底滑到選到的項目
function Move-NavIndicator([bool]$Instant = $false) {
    foreach ($k in $script:Pages.Keys) {
        if (-not $ui[$k].IsChecked) { continue }
        $y = $ui[$k].TranslatePoint((New-Object System.Windows.Point 0, 0), $ui.NavStack).Y - 1
        if ($Instant -or $Snapshot) { $ui.NavIndMove.BeginAnimation([System.Windows.Media.TranslateTransform]::YProperty, $null); $ui.NavIndMove.Y = $y }
        else { Start-Anim $ui.NavIndMove ([System.Windows.Media.TranslateTransform]::YProperty) $y 340 0 $null 'Back' }
    }
}
$script:CurPage = 'PageHealth'
function Update-Page {
    foreach ($k in $script:Pages.Keys) {
        $pg = $ui[$script:Pages[$k]]
        if ($ui[$k].IsChecked) {
            $pg.Visibility = 'Visible'
            # 換頁：新的一頁從下面淡入
            if ($script:CurPage -ne $script:Pages[$k] -and -not $Snapshot) {
                $tt = New-Object System.Windows.Media.TranslateTransform 0, 16
                $pg.RenderTransform = $tt
                Start-Anim $pg ([System.Windows.UIElement]::OpacityProperty) 1 300 0 0
                Start-Anim $tt ([System.Windows.Media.TranslateTransform]::YProperty) 0 380
            }
            $script:CurPage = $script:Pages[$k]
        } else { $pg.Visibility = 'Collapsed' }
    }
    Move-NavIndicator
    if ($ui.NavRemove.IsChecked -and -not $script:ProgramsLoaded) { Update-Programs }
    if ($ui.NavStartup.IsChecked) { Update-StartupView }   # 每次切過來都重新讀，才不會顯示舊資料
    if ($ui.NavTrack.IsChecked -and -not $script:TrackReviewing) { Update-TrackView }
    if ($ui.NavHistory.IsChecked) { Update-HistoryView }
    if ($ui.NavRemove.IsChecked) { Update-AlertBanner }
    if ($ui.NavJunk.IsChecked -and -not $script:JunkItems -and -not $script:JunkBusy) { Start-JunkScan }
    if ($ui.NavSpace.IsChecked -and -not $script:SpaceLoaded) { $script:SpaceLoaded = $true; Update-SpaceView "$env:SystemDrive\" }
}
foreach ($k in $script:Pages.Keys) { $ui[$k].Add_Checked({ Update-Page }) }

# ------------------------------------------------------------
# 垃圾清理
# ------------------------------------------------------------
$script:JunkItems = $null
$script:JunkBusy = $false
$script:DiskJunk = 0
$script:DiskFreed = 0
$script:FreeBefore = 0

# C: 磁碟容量條：已使用／可清掉／可用（可清掉＝目前勾選的大小）
function Update-DiskBar([long]$Junk, [bool]$Animate = $true) {
    $script:DiskJunk = $Junk
    try { $d = New-Object IO.DriveInfo $env:SystemDrive; $total = [double]$d.TotalSize; $free = [double]$d.AvailableFreeSpace } catch { return }
    if ($total -le 0) { return }
    $ui.DiskName.Text = "$($env:SystemDrive) 磁碟"
    $ui.DiskTotal.Text = "共 $(Format-Size ([long]$total))"
    $w = $ui.DiskBar.ActualWidth
    if ($w -le 0) { $w = 640 }
    $used = [Math]::Max([double]0, $total - $free - $Junk)
    $usedW = $w * $used / $total
    $junkW = $w * $Junk / $total
    if ($Junk -gt 0 -and $junkW -lt 5) { $junkW = 5 }   # 太小時至少看得到一條
    $ms = if ($Animate) { 900 } else { 0 }
    Start-Anim $ui.DiskUsed ([System.Windows.FrameworkElement]::WidthProperty) $usedW $ms
    Start-Anim $ui.DiskJunk ([System.Windows.FrameworkElement]::WidthProperty) $junkW $ms
    if (-not $script:Tweens.Count -or -not @($script:Tweens | Where-Object { $_.Key -eq 'free' }).Count) { $ui.DiskFree.Text = Format-Size ([long]$free) }
    $ui.DiskLegUsed.Text = Format-Size ([long]$used)
    $ui.DiskLegJunk.Text = Format-Size $Junk
    $ui.DiskLegFree.Text = Format-Size ([long]$free)
    # 垃圾那一段上方的標籤；清完改成綠色「已清掉」
    if ($script:DiskFreed -gt 0) {
        $ui.DiskCalloutText.Text = "已清掉 $(Format-Size $script:DiskFreed)"; $ui.DiskCallout.Background = Get-Brush '#20B486'
    } elseif ($Junk -gt 0) {
        $ui.DiskCalloutText.Text = "可清掉 $(Format-Size $Junk)"; $ui.DiskCallout.Background = Get-Brush '#1D1D1F'
    } else { $ui.DiskCallout.Visibility = 'Hidden'; return }
    $ui.DiskCallout.Visibility = 'Visible'
    $ui.DiskCallout.Measure((New-Object System.Windows.Size ([double]::PositiveInfinity), ([double]::PositiveInfinity)))
    $cw = $ui.DiskCallout.DesiredSize.Width
    $x = [Math]::Max(0, [Math]::Min($w - $cw, $usedW + $junkW / 2 - $cw / 2))
    [System.Windows.Controls.Canvas]::SetLeft($ui.DiskCallout, $x)
}
$ui.DiskBar.Add_SizeChanged({ Update-DiskBar $script:DiskJunk $false })

# 主視覺的進度圈（0～1）
$script:JunkRingFrac = 0
function Set-JunkRing([double]$Frac, [int]$Ms = 600) {
    $from = $script:JunkRingFrac; $script:JunkRingFrac = $Frac
    Start-Tween $from $Frac $Ms 'ring' { param($v) $ui.JunkRing.Data = Get-ArcGeometry 42 42 38 $v }
}
# 主視覺回到「還沒清」的樣子
function Reset-JunkHero {
    $ui.JunkHero.Background = $window.Resources['AccentGrad']
    $ui.JunkTick.BeginAnimation([System.Windows.UIElement]::OpacityProperty, $null); $ui.JunkTick.Opacity = 0
    $ui.JunkIcon.Visibility = 'Visible'
    $ui.BtnJunkClean.Foreground = Get-Brush '#5B4BFF'
    $ui.DiskDelta.BeginAnimation([System.Windows.UIElement]::OpacityProperty, $null); $ui.DiskDelta.Opacity = 0
    $script:DiskFreed = 0
    Set-JunkRing 0 0
}

function Update-JunkSummary {
    $items = @($script:JunkItems)
    if (-not $items.Count) { $ui.BtnJunkClean.IsEnabled = $false; return }
    if ($script:JunkBusy) { return }
    $sel = @($items | Where-Object { $_.Selected })
    $size = [long](($sel | Measure-Object Size -Sum).Sum)
    $ui.JunkTotal.Text = if ($sel.Count) { "可以清出 $(Format-Size $size)" } else { '沒有勾選任何項目' }
    $sub = "勾選 $($sel.Count) / $($items.Count) 項"
    if (-not $script:IsAdmin -and @($sel | Where-Object { $_.Admin }).Count) { $sub += '・部分需要系統管理員權限' }
    $ui.JunkSub.Text = $sub
    $ui.BtnJunkClean.IsEnabled = ($sel.Count -gt 0)
    if (-not $script:DiskFreed) { Update-DiskBar $size }
}
function Start-JunkScan {
    $script:JunkBusy = $true
    Reset-JunkHero
    $ui.BtnJunkScan.IsEnabled = $false; $ui.BtnJunkClean.IsEnabled = $false
    $ui.JunkTotal.Text = '正在掃描…'; $ui.JunkSub.Text = ''
    Update-DiskBar 0 $false
    Start-Work -Status '正在掃描垃圾檔…' -Work { @(Find-Junk) } -Done {
        param($r, $err)
        $script:JunkBusy = $false
        $ui.BtnJunkScan.IsEnabled = $true
        if ($err) { $ui.JunkTotal.Text = '掃描失敗'; Show-Error $err; return }
        $script:JunkItems = ConvertTo-Base $r
        $ui.JunkGrid.ItemsSource = $script:JunkItems
        Show-CardsIn $ui.JunkGrid
        if (-not @($script:JunkItems).Count) { $ui.JunkTotal.Text = '很乾淨，沒有可以清的'; $ui.JunkSub.Text = ''; return }
        Update-JunkSummary
    }
}
# 清理結果填回卡片，主視覺的圈圈和數字跟著跑
function Set-JunkResults($Results) {
    foreach ($r in @($Results)) {
        $it = @($script:JunkItems | Where-Object { $_.Id -eq $r.Id })[0]
        if (-not $it) { continue }
        switch ("$($r.Status)") {
            '已清理' {
                $s = if ([long]$r.Freed -gt 0) { "✓ 清出 $(Format-Size ([long]$r.Freed))" } else { '✓ 已清理' }; if ($r.Message) { $s += "・$($r.Message)" }
                $it.Status = $s; $it.Phase = 'done'; $it.Selected = $false
                $script:JunkFreed += [long]$r.Freed
            }
            '略過' { $it.Status = "略過：$($r.Message)"; $it.Phase = 'skip' }
            default { $it.Status = "沒有完成：$($r.Message)"; $it.Phase = 'fail' }
        }
        $script:JunkDoneCount++
    }
    $ui.JunkGrid.Items.Refresh()
    if ($script:JunkSelCount) { Set-JunkRing ([Math]::Min(1, $script:JunkDoneCount / $script:JunkSelCount)) }
    $from = $script:JunkShownFreed; $script:JunkShownFreed = $script:JunkFreed
    Start-Tween $from $script:JunkFreed 600 'freed' { param($v) $ui.JunkTotal.Text = "已清出 $(Format-Size ([long]$v))" }
}
function Show-JunkDone($AllResults) {
    $script:JunkCurrent = $null
    foreach ($i in @($script:JunkItems | Where-Object { $_.Phase -in 'wait', 'run' })) { $i.Status = '沒有完成'; $i.Phase = 'fail' }
    $ui.JunkGrid.Items.Refresh()
    $all = @($AllResults)
    $freed = [long](($all | Where-Object { "$($_.Status)" -eq '已清理' } | Measure-Object Freed -Sum).Sum)
    $failed = @($all | Where-Object { "$($_.Status)" -ne '已清理' })
    $script:JunkBusy = $false
    $ui.BtnJunkScan.IsEnabled = $true
    $ui.BtnJunkClean.IsEnabled = $false
    Set-JunkRing 1 500
    # 主視覺變綠色、畫一個勾
    $ui.JunkHero.Background = $window.Resources['DoneGrad']
    $ui.BtnJunkClean.Foreground = Get-Brush '#139A72'
    $ui.JunkIcon.Visibility = 'Collapsed'
    Start-Anim $ui.JunkTick ([System.Windows.UIElement]::OpacityProperty) 1 450 250 0
    Start-Tween 0 $freed 1100 'freed' { param($v) $ui.JunkTotal.Text = "清好了，多出 $(Format-Size ([long]$v))" }
    $ui.JunkSub.Text = if ($failed.Count) { "有 $($failed.Count) 項沒有完成，卡片上有原因" } else { '使用中的檔案已自動略過' }
    # 容量：可用空間跑上去、垃圾那段縮掉、冒出「+X」
    $script:DiskFreed = $freed
    try { $nowFree = (New-Object IO.DriveInfo $env:SystemDrive).AvailableFreeSpace } catch { $nowFree = $script:FreeBefore + $freed }
    if ($script:FreeBefore -gt 0) { Start-Tween $script:FreeBefore $nowFree 1300 'free' { param($v) $ui.DiskFree.Text = Format-Size ([long]$v) } }
    $left = [long]((@($script:JunkItems | Where-Object { $_.Selected }) | Measure-Object Size -Sum).Sum)
    Update-DiskBar $left
    $ui.DiskDelta.Text = "+$(Format-Size $freed)"
    Start-Anim $ui.DiskDelta ([System.Windows.UIElement]::OpacityProperty) 1 500 900 0
    Set-Status "垃圾清理完成，清出 $(Format-Size $freed)"
}
$ui.JunkGrid.AddHandler([System.Windows.Controls.Primitives.ButtonBase]::ClickEvent, [System.Windows.RoutedEventHandler] { Update-JunkSummary })
$ui.BtnJunkScan.Add_Click({ Start-JunkScan })
$ui.BtnJunkClean.Add_Click({
        try {
            $sel = @($script:JunkItems | Where-Object { $_.Selected })
            if (-not $sel.Count) { return }
            # 清了就回不去的（有警告的）要另外確認
            $warn = @($sel | Where-Object { $_.Warn })
            $text = "清理勾選的 $($sel.Count) 項？`n會直接刪除，不進資源回收筒。"
            if ($warn.Count) { $text += "`n`n請特別注意：`n" + (($warn | ForEach-Object { "・$($_.Name)：$($_.Warn)" }) -join "`n") }
            if ((Show-Message $text 'Question' 'YesNo') -ne 'Yes') { return }
            $mine = @($sel | Where-Object { $script:IsAdmin -or -not $_.Admin } | ForEach-Object { $_.Id })
            $elev = @($sel | Where-Object { -not $script:IsAdmin -and $_.Admin } | ForEach-Object { $_.Id })
            $script:JunkBusy = $true
            $ui.BtnJunkClean.IsEnabled = $false; $ui.BtnJunkScan.IsEnabled = $false
            try { $script:FreeBefore = (New-Object IO.DriveInfo $env:SystemDrive).AvailableFreeSpace } catch { $script:FreeBefore = 0 }
            $script:JunkSelCount = $sel.Count; $script:JunkDoneCount = 0; $script:JunkFreed = 0; $script:JunkShownFreed = 0
            Set-JunkRing 0.02 300
            $ui.JunkTotal.Text = '已清出 0 B'
            $script:JunkResults = @()
            $script:JunkElev = @(Sort-JunkIds $elev)
            $script:JunkQueue = @(Sort-JunkIds $mine)
            $script:JunkStep = 0; $script:JunkTotalSteps = $script:JunkQueue.Count
            foreach ($i in $sel) { $i.Status = ''; $i.Phase = 'wait' }
            $ui.JunkGrid.Items.Refresh()
            Start-NextJunk
        } catch { $script:JunkBusy = $false; $ui.BtnJunkScan.IsEnabled = $true; Show-Error $_ }
    })
# 快的先清，慢的（清空資源回收筒、Windows 舊元件要好幾分鐘）放最後，才不會卡住其他項目
function Sort-JunkIds([string[]]$Ids) {
    $last = @('recycle', 'winold', 'components')
    @($Ids | Where-Object { $last -notcontains $_ }) + @($last | Where-Object { $Ids -contains $_ })
}
# 一項一項清，畫面上看得到現在清到哪一項、已經多久
$script:JunkCurrent = $null
function Start-NextJunk {
    if (-not @($script:JunkQueue).Count) { $script:JunkCurrent = $null; Complete-JunkStep; return }
    $id = $script:JunkQueue[0]
    $script:JunkQueue = @($script:JunkQueue | Select-Object -Skip 1)
    $it = @($script:JunkItems | Where-Object { $_.Id -eq $id })[0]
    $script:JunkStep++
    $script:JunkCurrent = @{ Item = $it; Start = Get-Date }
    if ($it) { $it.Phase = 'run'; $ui.JunkGrid.Items.Refresh() }
    Update-JunkProgress
    Start-Work -Status "正在清理：$($it.Name)…" -Arguments @(, @($id)) -Work { @(Invoke-JunkClean $args[0]) } -Done {
        param($r, $err)
        if ($err) { $r = @([pscustomobject]@{ Id = $script:JunkCurrent.Item.Id; Status = '失敗'; Message = "$err"; Freed = 0 }) }
        $script:JunkResults += @($r)
        Set-JunkResults $r
        Start-NextJunk
    }
}
function Format-Elapsed([int]$Sec) {
    if ($Sec -lt 3) { return '' }
    if ($Sec -ge 60) { "・$([int][Math]::Floor($Sec / 60)) 分 $($Sec % 60) 秒" } else { "・$Sec 秒" }
}
function Update-JunkProgress {
    $c = $script:JunkCurrent
    if (-not $c) { return }
    $sec = [int]((Get-Date) - $c.Start).TotalSeconds
    if ($c.Elev) {
        $t = "用系統管理員權限清理 $($c.Count) 項$(Format-Elapsed $sec)"
        if ($c.Slow) { $t += '・Windows 舊元件通常要 3～15 分鐘' }
        $ui.JunkSub.Text = $t
        return
    }
    if (-not $c.Item) { return }
    $t = "$($c.Item.Name)・$($script:JunkStep) / $($script:JunkTotalSteps)$(Format-Elapsed $sec)"
    if ($c.Item.Id -eq 'components') { $t += '・通常要 3～15 分鐘' }
    elseif ($c.Item.Id -eq 'winold') { $t += '・可能要幾分鐘' }
    $ui.JunkSub.Text = $t
}
$script:JunkTick = New-Object System.Windows.Threading.DispatcherTimer
$script:JunkTick.Interval = [TimeSpan]::FromSeconds(1)
$script:JunkTick.Add_Tick({ if ($script:JunkCurrent) { Update-JunkProgress } })
$script:JunkTick.Start()
# 自己能清的清完了：還有需要系統管理員權限的就接著做
function Complete-JunkStep {
    $e = @($script:JunkElev)
    $script:JunkElev = @()
    if ($e.Count) { Start-ElevatedJunk $e } else { Show-JunkDone $script:JunkResults }
}
# 需要系統管理員權限的類別：另外開一個有權限的 Clarity 在背景清（使用者按「是」才會執行）
function Start-ElevatedJunk([string[]]$Ids) {
    $script:JunkElevIds = $Ids
    $out = Join-Path $env:TEMP ('clarity_' + [guid]::NewGuid().ToString('N') + '.junk.json')
    $ui.JunkSub.Text = '等待系統管理員授權…'
    foreach ($i in @($script:JunkItems | Where-Object { $Ids -contains $_.Id })) { $i.Phase = 'run' }
    $ui.JunkGrid.Items.Refresh()
    $script:JunkCurrent = @{ Elev = $true; Start = Get-Date; Count = $Ids.Count; Slow = [bool](@($Ids | Where-Object { $_ -in 'components', 'winold' }).Count) }
    Start-Work -Status '等待系統管理員授權…' -Arguments @($AppScript, ($Ids -join ','), $out) -Work {
        $a = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', "`"$($args[0])`"", '-ElevatedJunk', $args[1], '-ResultPath', "`"$($args[2])`"")
        $p = Start-Process powershell.exe -Verb RunAs -WindowStyle Hidden -PassThru -ErrorAction Stop -ArgumentList $a
        $p.WaitForExit()
        if (-not (Test-Path -LiteralPath $args[2])) { throw '系統管理員權限的清理沒有完成' }
        $r = @(Get-Content -LiteralPath $args[2] -Raw -Encoding UTF8 | ConvertFrom-Json)
        Remove-Item -LiteralPath $args[2] -Force -ErrorAction SilentlyContinue
        $r
    } -Done {
        param($r, $err)
        if ($err) {
            foreach ($i in @($script:JunkItems | Where-Object { $script:JunkElevIds -contains $_.Id -and $_.Phase -eq 'run' })) { $i.Status = '略過：沒有取得系統管理員權限'; $i.Phase = 'skip' }
            $ui.JunkGrid.Items.Refresh()
        } else {
            $script:JunkResults += @($r)
            Set-JunkResults $r
        }
        Show-JunkDone $script:JunkResults
    }
}

# 搜尋框的提示文字
$ui.KeywordBox.Add_TextChanged({ if ($ui.KeywordBox.Text) { $ui.KeywordHint.Visibility = 'Collapsed' } else { $ui.KeywordHint.Visibility = 'Visible' } })

# ------------------------------------------------------------
# 電腦健檢
# ------------------------------------------------------------
# 分數圈從 0 轉到分數；分數不好時主視覺換成橘紅色
function Set-Score([int]$Score) {
    $ui.HealthHero.Background = if ($Score -lt 85) { $window.Resources['WarnGrad'] } else { $window.Resources['AccentGrad'] }
    Start-Tween 0 $Score 1100 'score' {
        param($v)
        $ui.ScoreArc.Data = Get-ArcGeometry 60 60 55 ($v / 100)
        $ui.ScoreText.Text = "$([int][Math]::Round($v))"
    }
}

function Start-Health {
    $ui.BtnHealth.IsEnabled = $false
    $ui.ScoreTitle.Text = '正在檢查…'
    $ui.ScoreSub.Text = '大約 20 秒'
    Start-Work -Status '健檢中…' -Work { Get-HealthReport } -Done {
        param($r, $err)
        $ui.BtnHealth.IsEnabled = $true
        $ui.BtnHealth.Content = '重新檢查'
        if ($err) { $ui.ScoreTitle.Text = '健檢失敗'; Show-Error $err; return }
        $checks = ConvertTo-Base $r
        $view = [System.Windows.Data.CollectionViewSource]::GetDefaultView($checks)
        [void]$view.GroupDescriptions.Add((New-Object System.Windows.Data.PropertyGroupDescription 'Category'))
        $ui.HealthList.ItemsSource = $view
        Show-CardsIn $ui.HealthList
        $bad = @($checks | Where-Object { $_.Status -eq 'bad' }).Count
        $warn = @($checks | Where-Object { $_.Status -eq 'warn' }).Count
        Set-Score ([math]::Max(0, 100 - 15 * $bad - 5 * $warn))
        if ($bad) { $ui.ScoreTitle.Text = "有 $bad 個問題需要處理" }
        elseif ($warn) { $ui.ScoreTitle.Text = '狀況良好' }
        else { $ui.ScoreTitle.Text = '電腦非常健康' }
        $parts = @()
        if ($bad) { $parts += "$bad 個問題" }
        if ($warn) { $parts += "$warn 個建議" }
        if (-not $parts) { $parts += '沒有需要處理的項目' }
        $ui.ScoreSub.Text = ($parts -join '、') + "・$(Get-Date -Format 'HH:mm')"
    }
}
$ui.BtnHealth.Add_Click({ Start-Health })

$ui.HealthList.AddHandler([System.Windows.Controls.Primitives.ButtonBase]::ClickEvent, [System.Windows.RoutedEventHandler] {
        param($s, $e)
        try {
            $btn = $e.OriginalSource
            $fix = "$($btn.Tag)"
            switch ($fix) {
                'reboot' {
                    if ((Show-Message '電腦會在 60 秒後重新開機，請先存好檔案。要繼續嗎？' 'Warning' 'YesNo') -eq 'Yes') {
                        & shutdown.exe /r /t 60 /c 'Clarity：60 秒後重新開機'
                        [void](Show-Message '已排定 60 秒後重新開機。')
                    }
                }
                'open-wu' { Start-Process 'ms-settings:windowsupdate' }
                'open-security' { Start-Process 'windowsdefender:' }
                'goto-space' { $ui.NavSpace.IsChecked = $true }
                'goto-junk' { $ui.NavJunk.IsChecked = $true }
                'goto-startup' { $ui.NavStartup.IsChecked = $true }
                default {
                    if ($fix -eq 'empty-recycle' -and (Show-Message '清空資源回收筒？刪了就救不回來。' 'Warning' 'YesNo') -ne 'Yes') { return }
                    $btn.IsEnabled = $false
                    Start-Work -Status '處理中…' -Work { Invoke-Fix $args[0] } -Arguments @($fix) -Done {
                        param($r, $err)
                        if ($err) {
                            $hint = ''
                            if (-not $script:IsAdmin) { $hint = "`n`n可能需要系統管理員權限（左下角）。" }
                            [void](Show-Message "沒有完成：$err$hint" 'Warning')
                        } else { [void](Show-Message "$(@($r)[0])") }
                        Start-Health
                    }
                }
            }
        } catch { Show-Error $_ }
    })

# ------------------------------------------------------------
# 徹底移除
# ------------------------------------------------------------
# 只有兩個畫面：程式清單 →（選一個）→ 這個程式的移除流程
function Show-RemoveView([string]$View) {
    if ($View -eq 'results') {
        $ui.ResultPanel.Visibility = 'Visible'; $ui.ProgramPanel.Visibility = 'Collapsed'
    } else {
        $ui.ResultPanel.Visibility = 'Collapsed'; $ui.RemoveBar.Visibility = 'Collapsed'; $ui.ProgramPanel.Visibility = 'Visible'
    }
}
# 結果區中間的狀態訊息（等待解除安裝、掃描中、已清乾淨…）
function Set-ResultState([string]$Glyph, [string]$Text, [string]$Color = '#5B4BFF', [bool]$Wait = $false) {
    if (-not $Text) { $ui.StatePanel.Visibility = 'Collapsed'; return }
    $ui.StatePanel.Visibility = 'Visible'
    $ui.StateIcon.Text = $Glyph
    $ui.StateIcon.Foreground = Get-Brush $Color
    if ($Glyph) { $ui.StateIcon.Visibility = 'Visible' } else { $ui.StateIcon.Visibility = 'Collapsed' }
    $ui.EmptyHint.Text = $Text
    if ($Wait) { $ui.WaitButtons.Visibility = 'Visible' } else { $ui.WaitButtons.Visibility = 'Collapsed' }
}
$script:G = @{ Wait = [string][char]0xE916; Search = [string][char]0xE721; Done = [string][char]0xE930; Info = [string][char]0xE946 }
$ui.BtnBack.Add_Click({
        $script:Watch = $null
        Show-RemoveView 'programs'
        Update-ProgramsIfStale
    })

# --- 所有程式 ---
$script:ProgFilter = ''
$script:ProgramsLoadedAt = [datetime]::MinValue
function Update-ProgramsIfStale {
    # 超過 20 秒沒更新就重新讀一次（例如在 Windows 設定裡刪了程式）
    if ($script:ProgramsLoading) { return }
    if (((Get-Date) - $script:ProgramsLoadedAt).TotalSeconds -gt 5) { Update-Programs }
}
function Update-ProgramSummary {
    if (-not $script:Programs) { return }
    $total = ($script:Programs | Measure-Object Size -Sum).Sum
    $orph = @($script:Programs | Where-Object { $_.Orphan }).Count
    $t = "共 $($script:Programs.Count) 個程式・約 $(Format-Size $total)"
    if ($orph) { $t += "・$orph 個已移除但還留著紀錄" }
    $ui.ProgSummary.Text = $t
}
function Update-Programs {
    $script:ProgramsLoaded = $true
    $script:ProgramsLoading = $true
    if (-not $script:Programs) { $ui.ProgSummary.Text = '正在讀取已安裝的程式…' }
    Start-Work -Status '更新程式清單…' -Work { Get-InstalledPrograms } -Done {
        param($r, $err)
        $script:ProgramsLoading = $false
        $script:ProgramsLoadedAt = Get-Date
        if ($err) { Show-Error $err; return }
        $selName = $null
        if ($ui.ProgramGrid.SelectedItem) { $selName = $ui.ProgramGrid.SelectedItem.Name }
        $script:Programs = ConvertTo-Base $r
        $view = [System.Windows.Data.CollectionViewSource]::GetDefaultView($script:Programs)
        $view.Filter = [Predicate[object]] {
            param($o)
            if (-not $script:ProgFilter) { return $true }
            return ("$($o.Name) $($o.Publisher)" -like "*$($script:ProgFilter)*")
        }
        $ui.ProgramGrid.ItemsSource = $view
        if ($selName) { $ui.ProgramGrid.SelectedItem = ($script:Programs | Where-Object { $_.Name -eq $selName } | Select-Object -First 1) }
        Update-ProgramSummary
        Update-ProgButtons
        Update-NoMatch
    }
}
$ui.BtnProgRefresh.Add_Click({ Update-Programs })
# 從別的視窗（例如 Windows 設定）切回來時，自動更新清單
$window.Add_Activated({
        if ($ui.NavRemove.IsChecked -and $ui.ProgramPanel.Visibility -eq 'Visible') { Update-ProgramsIfStale }
        if ($ui.NavStartup.IsChecked) { Update-StartupView }
    })

# --- 監看官方解除安裝：程式從清單消失就自動更新，並問要不要掃殘留 ---
$script:Watch = $null
$watchTimer = New-Object System.Windows.Threading.DispatcherTimer
$watchTimer.Interval = [TimeSpan]::FromSeconds(2)
$watchTimer.Add_Tick({
        $w = $script:Watch
        if (-not $w) { $watchTimer.Stop(); return }
        if ((Get-Date) -gt $w.Until) { $script:Watch = $null; $watchTimer.Stop(); return }
        if (-not $w.Key -or (Test-Path -LiteralPath "Registry::$($w.Key)")) { return }
        $script:Watch = $null
        $watchTimer.Stop()
        $gone = @($script:Programs | Where-Object { $_.RegKey -eq $w.Key })
        foreach ($g in $gone) { [void]$script:Programs.Remove($g) }
        Update-ProgramSummary
        # 解除安裝完成 → 不用再問，直接接著掃殘留
        Start-Scan $w.Keywords $w.Name "「$($w.Name)」已經解除安裝，正在找它留下的東西…" $w.Key $w.Location
    })

# --- 搜尋：清單裡找不到時，直接提供「用這個名稱找殘留」 ---
function Update-NoMatch {
    $q = $ui.ProgSearch.Text.Trim()
    $view = $ui.ProgramGrid.ItemsSource
    $empty = $q -and $view -and $view.IsEmpty
    # 找不到時先重新讀一次清單（可能是剛裝好的程式），讀完再決定
    if ($empty -and -not $script:ProgramsLoading -and ((Get-Date) - $script:ProgramsLoadedAt).TotalSeconds -gt 5) {
        $ui.NoMatchText.Text = '正在重新讀取程式清單…'
        $ui.BtnNoMatchScan.Visibility = 'Collapsed'
        $ui.NoMatchPanel.Visibility = 'Visible'
        Update-Programs
        return
    }
    if ($script:ProgramsLoading -and $empty) { return }
    $ui.BtnNoMatchScan.Visibility = 'Visible'
    if ($empty) {
        $ui.NoMatchText.Text = "清單裡沒有「$q」。`n已經刪掉的話，可以直接找殘留。"
        $ui.BtnNoMatchScan.Content = "找「$q」的殘留"
        $ui.NoMatchPanel.Visibility = 'Visible'
    } else { $ui.NoMatchPanel.Visibility = 'Collapsed' }
}
$ui.ProgSearch.Add_TextChanged({
        $script:ProgFilter = $ui.ProgSearch.Text.Trim()
        if ($ui.ProgSearch.Text) { $ui.ProgHint.Visibility = 'Collapsed' } else { $ui.ProgHint.Visibility = 'Visible' }
        if ($ui.ProgramGrid.ItemsSource) { $ui.ProgramGrid.ItemsSource.Refresh() }
        Update-NoMatch
    })
$ui.BtnNoMatchScan.Add_Click({ $q = $ui.ProgSearch.Text.Trim(); if ($q) { Start-Scan $q $q } })
$ui.ProgSearch.Add_KeyDown({
        param($s, $e)
        if ($e.Key -ne 'Return') { return }
        $view = $ui.ProgramGrid.ItemsSource
        $q = $ui.ProgSearch.Text.Trim()
        if (-not $q) { return }
        if ($view -and $view.IsEmpty) { Start-Scan $q $q }
        elseif ($view) { [void]$view.MoveCurrentToFirst(); $ui.ProgramGrid.SelectedItem = $view.CurrentItem; $ui.ProgramGrid.Focus() | Out-Null }
    })

# --- 選取程式時，按鈕跟著變：還裝著 →「徹底移除」，只剩殘留 →「清除殘留」 ---
function Test-NeedsUninstall($p) { $p -and -not $p.Orphan -and $p.Command }
function Update-ProgButtons {
    $p = $ui.ProgramGrid.SelectedItem
    $ui.BtnProgRemove.IsEnabled = [bool]$p
    $ui.BtnProgScan.IsEnabled = [bool]$p
    if (Test-NeedsUninstall $p) {
        $ui.BtnProgRemove.Content = '徹底移除'
        $ui.BtnProgScan.Visibility = 'Visible'
    } else {
        $ui.BtnProgRemove.Content = '清除殘留'
        $ui.BtnProgScan.Visibility = 'Collapsed'
    }
    if (-not $p) { $ui.BtnProgRemove.Content = '徹底移除'; $ui.BtnProgScan.Visibility = 'Visible' }
}
$ui.ProgramGrid.Add_SelectionChanged({ Update-ProgButtons })

function Invoke-Uninstaller([string]$Cmd) {
    if ($Cmd -match '(?i)msiexec') { $Cmd = $Cmd -replace '(?i)/I\s*\{', '/X{' }
    Start-Process cmd.exe -ArgumentList "/c `"$Cmd`"" -WindowStyle Hidden
}

# 一鍵徹底移除：官方解除安裝 → 等它完成 → 自動掃描殘留 → 使用者確認後清除
function Start-Purge($p) {
    if (-not $p) { return }
    if (-not (Test-NeedsUninstall $p)) { Start-Scan $p.Keywords $p.Name '' $p.RegKey $p.Location; return }
    $ok = Show-Message "徹底移除「$($p.Name)」？`n`n先跑它自己的解除安裝，完成後會自動找殘留。" 'Question' 'OKCancel'
    if ($ok -ne 'OK') { return }
    try { Invoke-Uninstaller $p.Command } catch { Show-Error $_; return }
    $script:Leftovers = $null
    $ui.LeftoverGrid.ItemsSource = $null
    $ui.KeywordBox.Text = $p.Keywords
    $ui.KeywordWarn.Text = ''
    $ui.ResultTitle.Text = $p.Name
    $ui.RemoveBar.Visibility = 'Collapsed'
    Show-RemoveView 'results'
    $script:WaitFor = @{ Keywords = $p.Keywords; Name = $p.Name; Key = $p.RegKey; Location = $p.Location }
    $script:ScanRegKey = $p.RegKey; $script:ScanLocation = $p.Location; $script:ScanForText = $p.Keywords   # 等待中按「重新掃描」也是這個程式
    Set-ResultState $script:G.Wait "等「$($p.Name)」解除安裝完成…" '#5B4BFF' $true
    Set-Status "已開啟「$($p.Name)」的官方解除安裝程式"
    if ($p.RegKey) {
        $script:Watch = @{ Key = $p.RegKey; Name = $p.Name; Keywords = $p.Keywords; Location = $p.Location; Until = (Get-Date).AddMinutes(30) }
        Set-ClarityBusy $p.RegKey   # 告訴背景小幫手：這是 Clarity 自己在移除，不用另外提醒
        $watchTimer.Start()
    }
}
$ui.BtnWaitDone.Add_Click({
        $w = $script:WaitFor
        $script:Watch = $null
        $script:ProgramsLoadedAt = [datetime]::MinValue
        if ($w) { Start-Scan $w.Keywords $w.Name '' $w.Key $w.Location }
    })
$ui.BtnWaitCancel.Add_Click({
        $script:Watch = $null
        Set-ClarityBusy ''
        Show-RemoveView 'programs'
        Update-Programs
    })

# --- 「還沒刪乾淨」提醒（背景小幫手發現在別處移除的程式還有殘留） ---
# 舊通知的目標：通知之後又裝回來（解除安裝紀錄又出現，或被刪的程式資料夾又出現）就不能再當成殘留
function Get-AlertTarget([string]$Key, [string]$Location, [string]$Kind) {
    if ($Key -and $Key -like 'HKEY_*' -and (Test-Path -LiteralPath "Registry::$Key")) { return @('', '') }
    if ($Kind -eq 'DIR' -and $Location -and (Test-Path -LiteralPath $Location)) { return @('', '') }
    @($Key, $Location)
}
function Update-AlertBanner {
    $a = @(Get-LeftoverAlerts)
    if (-not $a.Count) { $ui.AlertBanner.Visibility = 'Collapsed'; $script:Alert = $null; return }
    $script:Alert = $a[-1]
    $sz = ''
    if ([long]$script:Alert.Size -gt 0) { $sz = "（$($script:Alert.SizeText)）" }
    $more = ''
    if ($a.Count -gt 1) { $more = "　另外還有 $($a.Count - 1) 個程式也有殘留。" }
    $ui.AlertText.Text = "「$($script:Alert.Name)」已經在別處解除安裝，但還留下 $($script:Alert.Count) 項$sz。$more"
    $ui.AlertBanner.Visibility = 'Visible'
}
$ui.BtnAlertClean.Add_Click({
        $a = $script:Alert
        if (-not $a) { return }
        Remove-LeftoverAlert $a.Key
        Update-AlertBanner
        $t = Get-AlertTarget "$($a.Key)" "$($a.Location)" "$($a.Kind)"
        Start-Scan $a.Keywords $a.Name '' $t[0] $t[1]
    })
$ui.BtnAlertIgnore.Add_Click({
        if ($script:Alert) { Remove-LeftoverAlert $script:Alert.Key }
        Update-AlertBanner
    })

$ui.BtnProgRemove.Add_Click({ try { Start-Purge $ui.ProgramGrid.SelectedItem } catch { Show-Error $_ } })
$ui.ProgramGrid.Add_MouseDoubleClick({ try { Start-Purge $ui.ProgramGrid.SelectedItem } catch { Show-Error $_ } })
$ui.BtnProgScan.Add_Click({ $p = $ui.ProgramGrid.SelectedItem; if ($p) { Start-Scan $p.Keywords $p.Name '' $p.RegKey $p.Location } })

# --- 掃描結果 ---
$script:Leftovers = $null
function Update-SelSummary {
    if (-not $script:Leftovers) { $ui.SelSummary.Text = ''; $ui.BtnRemove.IsEnabled = $false; return }
    $sel = @($script:Leftovers | Where-Object { $_.Selected })
    $size = ($sel | Measure-Object Size -Sum).Sum
    $ui.SelSummary.Text = "已選 $($sel.Count) / $($script:Leftovers.Count) 項"
    if ($size -gt 0) { $ui.SelSummary.Text += "・$(Format-Size $size)" }
    $ui.BtnRemove.IsEnabled = $sel.Count -gt 0
}

# Keywords 為空時用右上角關鍵字框的內容（給「重新掃描」用）
function Start-Scan([string]$Keywords, [string]$Name, [string]$Message, [string]$RegKey, [string]$Location) {
    if ($script:ScanMode -eq 'orphan' -and -not $Keywords -and -not $Name) { Start-OrphanScan $Message; return }   # 重新掃描整台電腦
    $script:ScanMode = 'program'
    $ui.KeywordArea.Visibility = 'Visible'
    if ($Name) { $script:ScanRegKey = $RegKey; $script:ScanLocation = $Location; $script:ScanForText = $Keywords }   # 換了新的程式才更新；「重新掃描」沿用上一個
    elseif ($ui.KeywordBox.Text.Trim() -ne "$script:ScanForText".Trim()) { $script:ScanRegKey = ''; $script:ScanLocation = '' }   # 自己改了搜尋詞，就不是原本那個程式了
    $script:Watch = $null
    $script:WaitFor = $null
    if ($Keywords -or $Name) { $ui.KeywordBox.Text = $Keywords }   # 換新目標時不沿用上一個的搜尋詞
    if ($Name) { $ui.ResultTitle.Text = $Name }
    elseif (-not $ui.ResultTitle.Text) { $ui.ResultTitle.Text = $ui.KeywordBox.Text }
    Show-RemoveView 'results'
    $kw = Get-KeywordList $ui.KeywordBox.Text
    $ui.KeywordWarn.Text = ($kw.Warnings -join "`n")
    if (-not $kw.Keywords.Count -and -not $script:ScanLocation -and -not $script:ScanRegKey) {   # 名稱不能用，但知道安裝資料夾或有追蹤紀錄的話還是要掃
        if (-not $kw.Warnings) { $ui.KeywordWarn.Text = '請在右上角輸入程式名稱。' }
        Set-ResultState $script:G.Info '這個名稱太短或太常見，為了安全沒有掃描。' '#FF9F0A'
        return
    }
    $ui.BtnScan.IsEnabled = $false
    $ui.BtnRemove.IsEnabled = $false
    $ui.RemoveBar.Visibility = 'Collapsed'
    $ui.LeftoverGrid.ItemsSource = $null
    $script:Leftovers = $null
    $ui.SelSummary.Text = ''
    if (-not $Message) { $who = $kw.Keywords -join '、'; if (-not $who) { $who = $ui.ResultTitle.Text }; $Message = "正在找「$who」留下的東西…" }
    Set-ResultState $script:G.Search "$Message`n大約 30–60 秒"
    Start-Work -Status '掃描殘留中…' -Arguments @($kw.Keywords, $ui.ResultTitle.Text, "$script:ScanRegKey", "$script:ScanLocation") -Work {
        $k = $args[0]
        # 有安裝追蹤紀錄的話，紀錄裡還在的東西一起列出來
        $t = Find-InstallTrack $args[1] $args[2]
        $ex = @(Get-TrackedLeftovers $t)
        $u = @(); if (@($k).Count) { $u = @(Find-Uninstallers $k) }   # 沒有關鍵字時不能比對（空的條件會符合全部）
        elseif ($args[2] -and (Test-Path -LiteralPath "Registry::$($args[2])")) { $u = @([pscustomobject]@{ Name = $args[1] }) }   # 但目標的解除安裝紀錄還在＝還裝著
        [pscustomobject]@{ U = $u; L = @(Find-Leftovers $k $ex @($args[3]) $args[2]); T = [bool]$t }
    } -Done {
        param($r, $err)
        $ui.BtnScan.IsEnabled = $true
        if ($err) { Set-ResultState $script:G.Info '掃描失敗。' '#FF3B30'; Show-Error $err; return }
        $res = @($r)[0]
        if ($res.T) { $script:ScanNote = '已套用安裝追蹤紀錄' } else { $script:ScanNote = '' }
        $un = @($res.U | Where-Object { $_ -and "$($_.Name)" })
        $items = ConvertTo-Base $res.L
        $off = @($items | Where-Object { -not $_.Selected }).Count
        if ($un.Count) {
            $names = ($un | ForEach-Object { $_.Name } | Select-Object -Unique) -join '、'
            $ui.KeywordWarn.Text = "「$names」還裝著，結果包含程式本體；建議回清單按「徹底移除」"
        }
        if ($off) { $ui.KeywordWarn.Text = (@("$($ui.KeywordWarn.Text)", "$off 項預設不勾，看過再勾") | Where-Object { $_ }) -join "`n" }
        $script:Leftovers = $items
        $ui.LeftoverGrid.ItemsSource = $items
        Show-CardsIn $ui.LeftoverGrid
        $done = $script:JustRemoved
        $script:JustRemoved = $null
        if ($items.Count) {
            Set-ResultState '' ''
            $ui.RemoveBar.Visibility = 'Visible'
            if ($done) { Set-Status "$done，還有 $($items.Count) 項沒有勾選或無法移除" }
        } elseif ($done) {
            Set-ResultState $script:G.Done "清乾淨了`n$done。刪錯可到「復原紀錄」放回。" '#34C759'
        } else {
            Set-ResultState $script:G.Done "沒有找到任何殘留，已經很乾淨了。" '#34C759'
        }
        Update-SelSummary
        if ($script:ScanNote) { Set-Status $script:ScanNote }
    }
}
$ui.BtnScan.Add_Click({ Start-Scan })

# 整機掃描：不用指定程式，找出整台電腦裡「程式已經不在」的所有殘留
function Start-OrphanScan([string]$Message) {
    $script:ScanMode = 'orphan'
    $script:Watch = $null
    $script:WaitFor = $null
    $ui.KeywordArea.Visibility = 'Collapsed'
    $ui.KeywordWarn.Text = ''
    $ui.ResultTitle.Text = '整台電腦的殘留'
    Show-RemoveView 'results'
    $ui.BtnScan.IsEnabled = $false
    $ui.BtnRemove.IsEnabled = $false
    $ui.RemoveBar.Visibility = 'Collapsed'
    $ui.LeftoverGrid.ItemsSource = $null
    $script:Leftovers = $null
    $ui.SelSummary.Text = ''
    if (-not $Message) { $Message = '正在檢查整台電腦…' }
    Set-ResultState $script:G.Search "$Message`n大約 10–30 秒"
    Start-Work -Status '掃描整台電腦的殘留…' -Work { @(Find-OrphanLeftovers) } -Done {
        param($r, $err)
        $ui.BtnScan.IsEnabled = $true
        if ($err) { Set-ResultState $script:G.Info '掃描失敗。' '#FF3B30'; Show-Error $err; return }
        $items = ConvertTo-Base $r
        $script:Leftovers = $items
        $ui.LeftoverGrid.ItemsSource = $items
        Show-CardsIn $ui.LeftoverGrid
        $off = @($items | Where-Object { -not $_.Selected }).Count
        if ($off) { $ui.KeywordWarn.Text = "另外 $off 項是依名稱推測的，預設不勾" }
        $done = $script:JustRemoved
        $script:JustRemoved = $null
        if ($items.Count) {
            Set-ResultState '' ''
            $ui.RemoveBar.Visibility = 'Visible'
            if ($done) { Set-Status "$done，還有 $($items.Count) 項沒有勾選或無法移除" }
        } elseif ($done) {
            Set-ResultState $script:G.Done "整台電腦都清乾淨了`n$done。刪錯可到「復原紀錄」放回。" '#34C759'
        } else {
            Set-ResultState $script:G.Done '整台電腦都沒有找到殘留，非常乾淨。' '#34C759'
        }
        Update-SelSummary
    }
}
$ui.BtnOrphanScan.Add_Click({ Start-OrphanScan })
$ui.KeywordBox.Add_KeyDown({ param($s, $e) if ($e.Key -eq 'Return' -and $ui.BtnScan.IsEnabled) { Start-Scan } })
$ui.LeftoverGrid.AddHandler([System.Windows.Controls.Primitives.ButtonBase]::ClickEvent, [System.Windows.RoutedEventHandler] { Update-SelSummary })
$ui.BtnAll.Add_Click({ if ($script:Leftovers) { foreach ($i in $script:Leftovers) { $i.Selected = $true }; $ui.LeftoverGrid.Items.Refresh(); Update-SelSummary } })
$ui.BtnNone.Add_Click({ if ($script:Leftovers) { foreach ($i in $script:Leftovers) { $i.Selected = $false }; $ui.LeftoverGrid.Items.Refresh(); Update-SelSummary } })
function Show-RemoveResult($Results, [string]$Mode, [bool]$AllowElevate) {
    $res = @($Results)
    $ok = @($res | Where-Object { $_.Status -eq '已刪除' }).Count
    $boot = @($res | Where-Object { $_.Status -eq '重開機後刪除' })
    $fail = @($res | Where-Object { $_.Status -eq '失敗' })
    $info = @($res | Where-Object { $_.Status -eq '資訊' } | ForEach-Object { $_.Message })
    $script:ProgramsLoadedAt = [datetime]::MinValue   # 回到清單時會重新整理
    $script:JustRemoved = "已移除 $ok 項"
    if (@($res | Where-Object { $_.Status -eq '資訊' -and $_.Message -like '刪除前已經建立*' }).Count) { $script:JustRemoved += '・已建立系統還原點' }
    # 全部成功就不跳視窗，直接重新掃一次確認真的乾淨了
    if (-not $boot.Count -and -not $fail.Count) { Start-Scan '' '' '正在確認是否已經清乾淨…'; return }
    $text = "已移除 $ok 項。"
    if ($info.Count) { $text += "`n" + ($info -join "`n") }
    if ($boot.Count) { $text += "`n$($boot.Count) 項正在使用中，重開機時會自動刪除。" }
    if ($fail.Count) {
        $text += "`n`n無法移除 $($fail.Count) 項："
        $text += "`n" + (($fail | Select-Object -First 8 | ForEach-Object { "・$($_.Target)：$($_.Message)" }) -join "`n")
        if ($fail.Count -gt 8) { $text += "`n…等 $($fail.Count) 項" }
    }
    $text += "`n`n刪錯了可以到左邊「復原紀錄」放回去。"
    if ($fail.Count -and $AllowElevate) {
        $text += "`n`n要用系統管理員權限處理剩下的 $($fail.Count) 項嗎？"
        if ((Show-Message $text 'Question' 'YesNo') -eq 'Yes') { Start-ElevatedRemove $fail $Mode; return }
    } else {
        [void](Show-Message $text)
    }
    Start-Scan '' '' '正在確認是否已經清乾淨…'
}

function Start-ElevatedRemove($Failed, [string]$Mode) {
    $tmp = Join-Path $env:TEMP ('clarity_' + [guid]::NewGuid().ToString('N'))
    $in = "$tmp.json"; $out = "$tmp.result.json"
    ConvertTo-Json -InputObject @($Failed | Select-Object Type, Target, Kind, Key, Name) -Depth 3 | Set-Content -LiteralPath $in -Encoding UTF8
    $t = "$($ui.ResultTitle.Text)" -replace '"', ''
    Start-Work -Status '等待系統管理員授權…' -Arguments @($AppScript, $in, $Mode, $out, $t, "$script:LastBackupDir") -Work {
        $a = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', "`"$($args[0])`"", '-ElevatedRemove', "`"$($args[1])`"", '-Mode', $args[2], '-ResultPath', "`"$($args[3])`"")
        if ($args[4]) { $a += @('-Title', "`"$($args[4])`"") }
        if ($args[5]) { $a += @('-BackupDir', "`"$($args[5])`"") }
        $p = Start-Process powershell.exe -Verb RunAs -WindowStyle Hidden -PassThru -ErrorAction Stop -ArgumentList $a
        $p.WaitForExit()
        if (Test-Path -LiteralPath $args[3]) {
            $j = Get-Content -LiteralPath $args[3] -Raw -Encoding UTF8 | ConvertFrom-Json
            Remove-Item -LiteralPath $args[3] -Force -ErrorAction SilentlyContinue
            foreach ($x in @($j)) { $x }
        }
    } -Done {
        param($r, $err)
        if ($err) { [void](Show-Message "沒有取得系統管理員權限，剩下的項目沒有處理。`n$err" 'Warning'); Start-Scan; return }
        Show-RemoveResult (ConvertTo-Base $r) $script:LastMode $false
    }
}

$ui.BtnRemove.Add_Click({
        try {
            $sel = @($script:Leftovers | Where-Object { $_.Selected })
            if (-not $sel.Count) { return }
            $mode = 'Recycle'
            if ($ui.ModePermanent.IsChecked) { $mode = 'Permanent' }
            $size = ($sel | Measure-Object Size -Sum).Sum
            # 「永久刪除」只影響檔案和資料夾；登錄檔、開機項這些一律會備份
            $files = @($sel | Where-Object { $_.Kind -in 'File', 'Folder' })
            $msg = "要移除 $($sel.Count) 個項目（$(Format-Size $size)）嗎？`n`n"
            if (-not $files.Count) { $msg += "都會先備份，可以放回。" }
            elseif ($mode -eq 'Permanent') { $msg += "$($files.Count) 個檔案會永久刪除，救不回來。" }
            else { $msg += "檔案進資源回收筒，其他會先備份。" }
            $big = @($sel | Where-Object { $_.Big })
            if ($big.Count) {
                $msg += "`n`n請特別確認這 $($big.Count) 個項目：`n" + (($big | ForEach-Object { "・$($_.Target)（$($_.SizeText)）" }) -join "`n")
            }
            if ((Show-Message $msg 'Warning' 'YesNo') -ne 'Yes') { return }
            # 永久刪除檔案：再確認一次，並列出最大的幾個
            if ($mode -eq 'Permanent' -and $files.Count) {
                $fsize = ($files | Measure-Object Size -Sum).Sum
                $top = ($files | Sort-Object Size -Descending | Select-Object -First 5 | ForEach-Object { "・$($_.Target)（$($_.SizeText)）" }) -join "`n"
                $m2 = "再確認：$($files.Count) 個檔案（$(Format-Size $fsize)）刪了就救不回來。`n`n$top"
                if ($files.Count -gt 5) { $m2 += "`n…等 $($files.Count) 項" }
                $m2 += "`n`n確定永久刪除？"
                if ((Show-Message $m2 'Warning' 'YesNo') -ne 'Yes') { return }
            }
            $ui.BtnRemove.IsEnabled = $false
            $ui.BtnScan.IsEnabled = $false
            $script:LastMode = $mode
            $ui.ModeRecycle.IsChecked = $true   # 永久刪除只算這一次，下次又回到資源回收筒
            $script:LastBackupDir = New-BackupDir
            Start-Work -Status "正在移除 $($sel.Count) 個項目…" -Arguments @($sel, $mode, $ui.ResultTitle.Text, $script:LastBackupDir) -Work {
                Remove-Leftovers -Items $args[0] -Mode $args[1] -Title $args[2] -BackupDir $args[3]
            } -Done {
                param($r, $err)
                $ui.BtnScan.IsEnabled = $true
                if ($err) { Show-Error $err; return }
                Show-RemoveResult (ConvertTo-Base $r) $script:LastMode (-not $script:IsAdmin)
            }
        } catch { Show-Error $_ }
    })

# ------------------------------------------------------------
# 安裝追蹤
# ------------------------------------------------------------
$script:TrackReviewing = $false
# 自動追蹤一律用「正式安裝位置」的程式（桌面捷徑指向的那份），找不到才用目前這份
$script:MonitorDir = Join-Path $env:LOCALAPPDATA 'Programs\Clarity'
if (-not (Test-Path -LiteralPath (Join-Path $script:MonitorDir 'ClarityMonitor.vbs'))) { $script:MonitorDir = $PSScriptRoot }
$script:AutoTrackOn = (Get-AutoTrackState).Enabled
function Update-AutoTrackUi {
    $script:SwitchUpdating = $true
    $ui.AutoTrackSwitch.IsChecked = $script:AutoTrackOn
    $script:SwitchUpdating = $false
}
$ui.AutoTrackSwitch.Add_Click({
        $on = [bool]$ui.AutoTrackSwitch.IsChecked
        try {
            Set-AutoTrack $on $script:MonitorDir
            $script:AutoTrackOn = $on
            if ($on) { Set-Status '已開啟自動追蹤，右下角會出現 Clarity 圖示' } else { Set-Status '已關閉自動追蹤' }
        } catch { Show-Error $_ }
        Update-TrackView
    })
# 預設開啟：第一次使用（從沒設定過）時自動打開
function Initialize-AutoTrack {
    $s = Get-ClaritySettings
    if ($null -eq $s.AutoTrack) {
        try { Set-AutoTrack $true $script:MonitorDir; $script:AutoTrackOn = $true } catch { }
    } elseif ($s.AutoTrack -and -not (Get-AutoTrackState).Running) {
        try { Set-AutoTrack $true $script:MonitorDir } catch { }   # 設定是開的但背景程式沒在跑（例如被暫停），重新啟動
    }
}
function Set-TrackCard([string]$Glyph, [string]$Title, [string]$Text, [string]$Button, [bool]$Tracking) {
    $ui.TrackGlyph.Text = $Glyph
    $ui.TrackTitle.Text = $Title
    $ui.TrackText.Text = $Text
    if ($Button) { $ui.BtnTrack.Content = $Button; $ui.BtnTrack.Visibility = 'Visible'; $ui.BtnTrack.IsEnabled = $true }
    else { $ui.BtnTrack.Visibility = 'Collapsed' }
    $v = 'Collapsed'; if ($Tracking) { $v = 'Visible' }
    $ui.BtnTrackRun.Visibility = $v
    $ui.BtnTrackCancel.Visibility = $v
}
function Update-TrackView {
    $script:TrackReviewing = $false
    $ui.TrackReview.Visibility = 'Collapsed'
    $ui.TrackListPanel.Visibility = 'Visible'
    $pending = Get-PendingTrack
    if ($pending) {
        $since = ''
        if ($pending.Started) { $since = "・$($pending.Started.ToString('M/d HH:mm')) 起" }
        Set-TrackCard ([string][char]0xE916) "追蹤中$since" "去安裝程式，裝好後打開一次，再按「安裝完成」" '安裝完成' $true
    } elseif ($script:AutoTrackOn) {
        Set-TrackCard ([string][char]0xE930) '自動追蹤已開啟' "直接安裝就好，會自動記錄" '手動追蹤' $false
    } else {
        Set-TrackCard ([string][char]0xE81C) '要安裝新程式嗎？' "先按「開始追蹤」，再去安裝" '開始追蹤' $false
    }
    Update-AutoTrackUi
    $tracks = ConvertTo-Base @(Get-InstallTracks)
    $ui.TrackList.ItemsSource = $tracks
    if ($tracks.Count) { $ui.TrackListEmpty.Visibility = 'Collapsed' } else { $ui.TrackListEmpty.Visibility = 'Visible' }
}
function Update-TrackSel {
    if (-not $script:TrackItems) { $ui.TrackSel.Text = ''; return }
    $n = @($script:TrackItems | Where-Object { $_.Selected }).Count
    $ui.TrackSel.Text = "會記錄 $n / $($script:TrackItems.Count) 項"
    $ui.BtnTrackSave.IsEnabled = $n -gt 0
}
$ui.TrackGrid.AddHandler([System.Windows.Controls.Primitives.ButtonBase]::ClickEvent, [System.Windows.RoutedEventHandler] { Update-TrackSel })

$ui.BtnTrack.Add_Click({
        try {
            if (-not (Get-PendingTrack)) {
                # 開始：拍安裝前快照
                $ui.BtnTrack.IsEnabled = $false
                $ui.TrackText.Text = '正在記錄目前的系統狀態…'
                Start-Work -Status '記錄安裝前的狀態…' -Work { Start-InstallTrack } -Done {
                    param($r, $err)
                    if ($err) { Show-Error $err; Update-TrackView; return }
                    Update-TrackView
                    Set-Status '已開始追蹤，現在可以去安裝程式了'
                }
                return
            }
            # 結束：拍安裝後快照並比對
            $ui.BtnTrack.IsEnabled = $false
            $ui.BtnTrackRun.Visibility = 'Collapsed'; $ui.BtnTrackCancel.Visibility = 'Collapsed'
            $ui.TrackText.Text = '正在比對安裝前後的差異…'
            Start-Work -Status '比對安裝前後的差異…' -Work { Complete-InstallTrack } -Done {
                param($r, $err)
                if ($err) { Show-Error $err; Update-TrackView; return }
                $res = @($r)[0]
                $script:TrackResult = $res
                $script:TrackItems = ConvertTo-Base $res.Items
                if (-not $script:TrackItems.Count) {
                    Set-TrackCard ([string][char]0xE946) '沒有偵測到新增的東西' '可能還沒裝完，裝好再按一次' '安裝完成' $true
                    return
                }
                $script:TrackReviewing = $true
                $ui.TrackGrid.ItemsSource = $script:TrackItems
                $ui.TrackName.Text = $res.Name
                $ui.TrackReview.Visibility = 'Visible'
                $ui.TrackListPanel.Visibility = 'Collapsed'
                Set-TrackCard ([string][char]0xE930) "找到 $($script:TrackItems.Count) 項新增的東西" '取消勾選無關的項目，再按「儲存紀錄」' '' $false
                Update-TrackSel
            }
        } catch { Show-Error $_ }
    })

$ui.BtnTrackRun.Add_Click({
        $dlg = New-Object Microsoft.Win32.OpenFileDialog
        $dlg.Title = '選擇安裝檔'
        $dlg.Filter = '安裝檔 (*.exe;*.msi)|*.exe;*.msi|所有檔案 (*.*)|*.*'
        $dlg.InitialDirectory = "$env:USERPROFILE\Downloads"
        if (-not $dlg.ShowDialog($window)) { return }
        try {
            if ($dlg.FileName -match '\.msi$') { Start-Process msiexec.exe -ArgumentList "/i `"$($dlg.FileName)`"" }
            else { Start-Process -FilePath $dlg.FileName -WorkingDirectory (Split-Path $dlg.FileName) }
            Set-Status "已開啟 $(Split-Path $dlg.FileName -Leaf)，裝完後回來按「安裝完成」"
        } catch { Show-Error $_ }
    })

$ui.BtnTrackCancel.Add_Click({
        if ((Show-Message '取消這次追蹤？程式不受影響。' 'Question' 'YesNo') -ne 'Yes') { return }
        Stop-InstallTrack
        Update-TrackView
    })

$ui.BtnTrackDiscard.Add_Click({
        if ((Show-Message '不儲存這次的追蹤結果嗎？' 'Question' 'YesNo') -ne 'Yes') { return }
        Stop-InstallTrack
        $script:TrackItems = $null
        Update-TrackView
    })

$ui.BtnTrackSave.Add_Click({
        try {
            $name = $ui.TrackName.Text.Trim()
            if (-not $name) { [void](Show-Message '請輸入程式名稱。'); return }
            # 勾選的項目 + 預設不勾的共用元件（記下來但移除時仍預設不勾）
            $keep = @($script:TrackItems | Where-Object { $_.Selected -or "$($_.Note)".StartsWith('⚠') })
            [void](Save-InstallTrack $name $script:TrackResult $keep)
            $script:TrackItems = $null
            $script:ProgramsLoadedAt = [datetime]::MinValue
            Update-TrackView
            Set-Status "已儲存「$name」的安裝紀錄（$($keep.Count) 項）"
        } catch { Show-Error $_ }
    })

$ui.TrackList.AddHandler([System.Windows.Controls.Primitives.ButtonBase]::ClickEvent, [System.Windows.RoutedEventHandler] {
        param($s, $e)
        $t = $e.OriginalSource.DataContext
        if (-not $t -or -not $t.Id) { return }
        if ((Show-Message "刪除「$($t.Name)」的追蹤紀錄？程式本身不受影響。" 'Question' 'YesNo') -ne 'Yes') { return }
        Remove-InstallTrack $t.Id
        $script:ProgramsLoadedAt = [datetime]::MinValue
        Update-TrackView
    })

# ------------------------------------------------------------
# 復原紀錄
# ------------------------------------------------------------
function Update-HistoryView {
    $ui.HistoryDetail.Visibility = 'Collapsed'
    $ui.HistoryListPanel.Visibility = 'Visible'
    try { [void](Remove-OldBackups) } catch { }
    $ui.HistorySub.Text = "備份 $(Format-Size (Get-BackupSize))・超過 30 天自動清掉"
    $list = ConvertTo-Base @(Get-RestoreSessions)
    $ui.HistoryList.ItemsSource = $list
    if ($list.Count) { $ui.HistoryEmpty.Visibility = 'Collapsed' } else { $ui.HistoryEmpty.Visibility = 'Visible' }
}
function Update-HistorySel {
    if (-not $script:HistItems) { return }
    $n = @($script:HistItems | Where-Object { $_.Selected -and -not $_.Big }).Count
    $can = @($script:HistItems | Where-Object { -not $_.Big }).Count
    $ui.HistorySel.Text = "已選 $n / $can 項可復原的項目"
    $ui.BtnRestore.IsEnabled = $n -gt 0
}
function Show-HistoryDetail($Session) {
    if (-not $Session) { return }
    $script:HistSession = $Session
    $script:HistItems = ConvertTo-Base @(Get-RestoreItems $Session.Path)
    $ui.HistoryGrid.ItemsSource = $script:HistItems
    $ui.HistoryTitle.Text = "$($Session.Title)・$($Session.Date)"
    $ui.HistoryListPanel.Visibility = 'Collapsed'
    $ui.HistoryDetail.Visibility = 'Visible'
    Update-HistorySel
}
$ui.HistoryList.Add_MouseLeftButtonUp({ if ($ui.HistoryList.SelectedItem) { Show-HistoryDetail $ui.HistoryList.SelectedItem } })
$ui.BtnHistoryBack.Add_Click({ Update-HistoryView })
$ui.BtnHistoryFolder.Add_Click({ if ($script:HistSession) { Start-Process explorer.exe "`"$(Split-Path $script:HistSession.Path)`"" } })
$ui.HistoryGrid.AddHandler([System.Windows.Controls.Primitives.ButtonBase]::ClickEvent, [System.Windows.RoutedEventHandler] { Update-HistorySel })
$ui.BtnHistAll.Add_Click({ foreach ($i in @($script:HistItems)) { if (-not $i.Big) { $i.Selected = $true } }; $ui.HistoryGrid.Items.Refresh(); Update-HistorySel })
$ui.BtnHistNone.Add_Click({ foreach ($i in @($script:HistItems)) { $i.Selected = $false }; $ui.HistoryGrid.Items.Refresh(); Update-HistorySel })
$ui.BtnRestore.Add_Click({
        $sel = @($script:HistItems | Where-Object { $_.Selected -and -not $_.Big })
        if (-not $sel.Count) { return }
        if ((Show-Message "要把 $($sel.Count) 個項目放回原位嗎？" 'Question' 'YesNo') -ne 'Yes') { return }
        $ui.BtnRestore.IsEnabled = $false
        $idx = @($sel | ForEach-Object { [int]$_.Size })   # Size 欄位存的是項目在紀錄裡的順序
        Start-Work -Status "正在復原 $($sel.Count) 個項目…" -Arguments @($script:HistSession.Path, $idx) -Work {
            Restore-RemovedItems $args[0] $args[1]
        } -Done {
            param($r, $err)
            if ($err) { Show-Error $err; return }
            Show-RestoreResult (ConvertTo-Base $r) (-not $script:IsAdmin)
        }
    })
function Show-RestoreResult($Results, [bool]$AllowElevate) {
    $res = @($Results)
    $ok = @($res | Where-Object { $_.Status -eq '已復原' }).Count
    $fail = @($res | Where-Object { $_.Status -eq '失敗' })
    $text = "已放回 $ok 項。"
    $notes = @($res | Where-Object { $_.Message -and $_.Status -eq '已復原' } | ForEach-Object { "・$($_.Target)：$($_.Message)" })
    if ($notes.Count) { $text += "`n" + ($notes -join "`n") }
    if ($fail.Count) { $text += "`n`n無法放回 $($fail.Count) 項：`n" + (($fail | Select-Object -First 8 | ForEach-Object { "・$($_.Target)：$($_.Message)" }) -join "`n") }
    $needAdmin = @($fail | Where-Object { $_.Message -eq '需要系統管理員權限' })
    $script:ProgramsLoadedAt = [datetime]::MinValue
    if ($needAdmin.Count -and $AllowElevate) {
        $text += "`n`n要用系統管理員權限放回剩下的 $($needAdmin.Count) 項嗎？"
        if ((Show-Message $text 'Question' 'YesNo') -eq 'Yes') { Start-ElevatedRestore @($needAdmin | ForEach-Object { $_.Key }); return }
    } else {
        [void](Show-Message $text)
    }
    Show-HistoryDetail $script:HistSession
}
function Start-ElevatedRestore([string[]]$Indexes) {
    $out = Join-Path $env:TEMP ('clarity_' + [guid]::NewGuid().ToString('N') + '.restore.json')
    Start-Work -Status '等待系統管理員授權…' -Arguments @($AppScript, $script:HistSession.Path, ($Indexes -join ','), $out) -Work {
        $p = Start-Process powershell.exe -Verb RunAs -WindowStyle Hidden -PassThru -ErrorAction Stop -ArgumentList @(
            '-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', "`"$($args[0])`"", '-ElevatedRestore', "`"$($args[1])`"", '-Indexes', $args[2], '-ResultPath', "`"$($args[3])`"")
        $p.WaitForExit()
        if (Test-Path -LiteralPath $args[3]) {
            $j = Get-Content -LiteralPath $args[3] -Raw -Encoding UTF8 | ConvertFrom-Json
            Remove-Item -LiteralPath $args[3] -Force -ErrorAction SilentlyContinue
            foreach ($x in @($j)) { $x }
        }
    } -Done {
        param($r, $err)
        if ($err) { [void](Show-Message "沒有取得系統管理員權限，剩下的項目沒有放回。`n$err" 'Warning'); Show-HistoryDetail $script:HistSession; return }
        Show-RestoreResult (ConvertTo-Base $r) $false
    }
}

# ------------------------------------------------------------
# 開機啟動（開關即時生效）
# ------------------------------------------------------------
function Update-StartupSummary {
    $on = @($script:StartupItems | Where-Object { $_.Enabled }).Count
    $ui.StartupSummary.Text = "$on / $($script:StartupItems.Count) 個開機時啟動"
}
function Update-StartupView {
    if ($script:StartupLoading) { return }
    $script:StartupLoaded = $true
    $script:StartupLoading = $true
    Start-Work -Status '讀取開機啟動項…' -Work { Get-StartupItems } -Done {
        param($r, $err)
        $script:StartupLoading = $false
        if ($err) { Show-Error $err; return }
        $script:StartupItems = ConvertTo-Base $r
        $ui.StartupGrid.ItemsSource = $script:StartupItems
        Update-StartupSummary
    }
}
$ui.StartupGrid.AddHandler([System.Windows.Controls.Primitives.ButtonBase]::ClickEvent, [System.Windows.RoutedEventHandler] {
        param($s, $e)
        $entry = $e.OriginalSource.DataContext
        if (-not ($entry -is [Cleaner.StartupEntry])) { return }
        try {
            Set-StartupState $entry $entry.Enabled
            $entry.Original = $entry.Enabled
            if ($entry.Enabled) { Set-Status "已開啟「$($entry.Name)」的開機啟動" } else { Set-Status "已關閉「$($entry.Name)」的開機啟動" }
        } catch {
            $entry.Enabled = -not $entry.Enabled
            $ui.StartupGrid.Items.Refresh()
            $hint = ''
            if (-not $script:IsAdmin) { $hint = "`n`n「所有使用者」的項目需要系統管理員權限。" }
            [void](Show-Message "無法變更「$($entry.Name)」。$hint" 'Warning')
        }
        Update-StartupSummary
    })

# ------------------------------------------------------------
# 空間分析
# ------------------------------------------------------------
$script:SpaceToken = 0
function Update-SpaceView([string]$Path) {
    $script:SpaceToken++
    $script:SpacePath = $Path
    $ui.SpacePathText.Text = $Path
    $ui.SpaceList.ItemsSource = $null
    $ui.SpaceSummary.Text = '計算中，資料夾很多時要 1–3 分鐘…'
    foreach ($c in $ui.DrivePanel.Children) {
        if ($Path.StartsWith("$($c.Tag)", [StringComparison]::OrdinalIgnoreCase)) { $c.BorderBrush = Get-Brush '#5B4BFF' } else { $c.BorderBrush = Get-Brush 'Transparent' }
    }
    Start-Work -Status "計算「$Path」的資料夾大小…" -Arguments @($Path, $script:SpaceToken) -Work {
        [pscustomobject]@{ Token = $args[1]; Rows = @(Get-FolderSizes $args[0]) }
    } -Done {
        param($r, $err)
        if ($err) { Show-Error $err; return }
        $res = @($r)[0]
        if ($res.Token -ne $script:SpaceToken) { return }
        $rows = ConvertTo-Base $res.Rows
        $ui.SpaceList.ItemsSource = $rows
        $total = ($rows | Measure-Object Size -Sum).Sum
        $ui.SpaceSummary.Text = "合計 $(Format-Size $total)"
    }
}
function Update-Drives {
    $ui.DrivePanel.Children.Clear()
    $vols = foreach ($d in [IO.DriveInfo]::GetDrives()) {
        try { if ($d.DriveType -eq 'Fixed' -and $d.IsReady -and $d.TotalSize -gt 0) { [pscustomobject]@{ DriveLetter = $d.Name.Substring(0, 1); Size = $d.TotalSize; SizeRemaining = $d.AvailableFreeSpace; FileSystemLabel = $d.VolumeLabel } } } catch { }
    }
    foreach ($v in @($vols)) {
        $used = 100.0 * ($v.Size - $v.SizeRemaining) / $v.Size
        $card = New-Object System.Windows.Controls.Border
        $card.Style = $window.FindResource('Card')
        $card.Width = 240
        $card.Margin = New-Object System.Windows.Thickness 4, 0, 12, 4
        $card.Padding = New-Object System.Windows.Thickness 18, 14, 18, 14
        $card.BorderThickness = New-Object System.Windows.Thickness 2
        $card.BorderBrush = Get-Brush 'Transparent'
        $card.Cursor = [System.Windows.Input.Cursors]::Hand
        $card.Tag = "$($v.DriveLetter):\"
        $sp = New-Object System.Windows.Controls.StackPanel
        $t1 = New-Object System.Windows.Controls.TextBlock
        $label = '本機磁碟'
        if ($v.FileSystemLabel) { $label = $v.FileSystemLabel }
        $t1.Text = "$($v.DriveLetter):  $label"
        $t1.FontWeight = [System.Windows.FontWeights]::SemiBold
        $bar = New-Object System.Windows.Controls.ProgressBar
        $bar.Maximum = 100; $bar.Value = $used; $bar.Height = 6
        $bar.Margin = New-Object System.Windows.Thickness 0, 10, 0, 8
        $barColor = '#5B4BFF'
        if ($used -ge 90) { $barColor = '#FF3B30' } elseif ($used -ge 80) { $barColor = '#FF9F0A' }
        $bar.Foreground = Get-Brush $barColor
        $t2 = New-Object System.Windows.Controls.TextBlock
        $t2.Text = "剩 $(Format-Size $v.SizeRemaining)，共 $(Format-Size $v.Size)"
        $t2.Foreground = Get-Brush '#8E8E93'
        $t2.FontSize = 12.5
        [void]$sp.Children.Add($t1); [void]$sp.Children.Add($bar); [void]$sp.Children.Add($t2)
        $card.Child = $sp
        $card.Add_MouseLeftButtonUp({ param($s, $e) Update-SpaceView "$($s.Tag)" })
        [void]$ui.DrivePanel.Children.Add($card)
    }
}
$ui.SpaceList.Add_MouseDoubleClick({
        $row = $ui.SpaceList.SelectedItem
        if ($row -and $row.Path) { Update-SpaceView $row.Path }
    })
$ui.BtnUp.Add_Click({
        if (-not $script:SpacePath) { return }
        $parent = Split-Path -Path $script:SpacePath -Parent
        if ($parent) { Update-SpaceView $parent }
    })
$ui.BtnOpenFolder.Add_Click({
        $p = $script:SpacePath
        $row = $ui.SpaceList.SelectedItem
        if ($row -and $row.Path) { $p = $row.Path }
        if ($p) { Start-Process explorer.exe "`"$p`"" }
    })

# ------------------------------------------------------------
# 截圖模式（開發檢查用）：在畫面外開視窗、載入資料、把每一頁存成 PNG
# ------------------------------------------------------------
if ($Snapshot) {
    function Invoke-Pump { $window.Dispatcher.Invoke([Action] {}, [System.Windows.Threading.DispatcherPriority]::ApplicationIdle) }
    function Save-Shot([string]$Name) {
        Invoke-Pump
        $w = [int]$window.ActualWidth; $h = [int]$window.ActualHeight
        $bmp = New-Object System.Windows.Media.Imaging.RenderTargetBitmap $w, $h, 96, 96, ([System.Windows.Media.PixelFormats]::Pbgra32)
        $bmp.Render($window.Content)
        $enc = New-Object System.Windows.Media.Imaging.PngBitmapEncoder
        $enc.Frames.Add([System.Windows.Media.Imaging.BitmapFrame]::Create($bmp))
        $fs = [IO.File]::Create((Join-Path $Snapshot "$Name.png")); $enc.Save($fs); $fs.Close()
    }
    function Wait-Jobs { $n = 0; while ($script:Jobs.Count -and $n -lt 1200) { Start-Sleep -Milliseconds 100; $timer.GetType() | Out-Null; foreach ($j in @($script:Jobs)) { }; Invoke-Pump; $n++ } }
    $window.WindowStartupLocation = 'Manual'; $window.Left = -20000; $window.Top = 0; $window.ShowInTaskbar = $false
    $window.Show(); $timer.Start(); Update-Drives; Invoke-Pump; Move-NavIndicator $true
    # CLARITY_SNAP_ONLY=promo：宣傳圖用，個人資訊全部換成示範資料（只改顯示）
    if ($env:CLARITY_SNAP_ONLY -eq 'promo') {
        function New-Like($Sample, [hashtable]$Props) {
            $o = $null
            try { if (-not ($Sample -is [System.Management.Automation.PSCustomObject])) { $o = New-Object ($Sample.GetType().FullName) } } catch { }
            if ($null -eq $o) { $o = [pscustomobject]@{}; foreach ($p in $Sample.psobject.Properties) { $o | Add-Member -NotePropertyName $p.Name -NotePropertyValue $p.Value } }
            else { foreach ($p in $Sample.psobject.Properties) { try { $o.($p.Name) = $p.Value } catch { } } }
            foreach ($k in $Props.Keys) { try { $o.$k = $Props[$k] } catch { } }
            $o
        }
        $ui.AdminDot.Fill = Get-Brush '#34C759'; $ui.AdminText.Text = '系統管理員模式'; $ui.BtnElevate.Visibility = 'Collapsed'
        # 健檢
        Start-Health; Wait-Jobs
        $fake = @{
            'Windows'      = @{ Detail = '組建 26200・已連續開機 2 天 4 小時' }
            '處理器'       = @{ Value = '使用率 6%'; Detail = 'Intel Core i7-13700H・14 核心 20 執行緒' }
            '記憶體'       = @{ Value = '已用 41%（剩 9.4 GB）'; Detail = '共 16 GB・用最多：Edge 612 MB、Teams 388 MB、OneDrive 120 MB' }
            '顯示卡'       = @{ Value = '1 張'; Detail = 'Intel Iris Xe Graphics（驅動 2026-10-12）' }
            '開機自動啟動' = @{ Value = '2 個程式'; Detail = 'OneDrive、Microsoft Teams' }
            '程式閃退（7 天）' = @{ Value = '沒有'; Detail = '最近沒有程式閃退' }
            'Windows Update' = @{ Value = '沒有待安裝'; Detail = '已是最新' }
        }
        foreach ($c in @($ui.HealthList.ItemsSource.SourceCollection)) {
            $t = "$($c.Title)"
            if ($t -like '硬碟：*') { $c.Title = '硬碟：Samsung SSD 990 PRO'; $c.Detail = 'SSD・1 TB'; continue }
            if ($fake.ContainsKey($t)) { foreach ($k in $fake[$t].Keys) { $c.$k = $fake[$t][$k] }; if ($t -in '程式閃退（7 天）', 'Windows Update') { $c.Status = 'ok'; $c.Fix = ''; $c.FixLabel = '' } }
        }
        $ui.HealthList.Items.Refresh()
        $checks = @($ui.HealthList.ItemsSource.SourceCollection)
        $bad = @($checks | Where-Object { $_.Status -eq 'bad' }).Count; $warn = @($checks | Where-Object { $_.Status -eq 'warn' }).Count
        Set-Score ([math]::Max(0, 100 - 15 * $bad - 5 * $warn)); $ui.ScoreSub.Text = "$(if ($warn) { "$warn 個建議" } else { '沒有需要處理的項目' })・09:41"
        if (-not $bad -and -not $warn) { $ui.ScoreTitle.Text = '電腦非常健康' }
        Save-Shot '1-health'
        # 垃圾清理完成
        $ui.NavJunk.IsChecked = $true; Invoke-Pump; Wait-Jobs
        $js = @($script:JunkItems)
        $amt = @('2.1 GB', '1.4 GB', '380 MB', '96 MB', '860 MB', '1.6 GB', '2.3 GB', '1.1 GB', '420 MB'); $n = 0
        foreach ($j in $js) { if ($j.Selected -or $j.Phase) { $j.Phase = 'done'; $j.Status = "✓ 清出 $($amt[$n % $amt.Count])"; $j.Selected = $false; $n++ } }
        $ui.JunkGrid.Items.Refresh()
        $script:FreeBefore = (New-Object IO.DriveInfo $env:SystemDrive).AvailableFreeSpace
        Show-JunkDone @([pscustomobject]@{ Status = '已清理'; Freed = 10.3GB })
        Save-Shot '2-junk'
        # 程式清單
        $ui.NavRemove.IsChecked = $true; Wait-Jobs
        $s = @($script:Programs)[0]
        $progs = @(
            @('Adobe Acrobat Reader', 'Adobe Inc.', 612MB, '2026-09-14'), @('Discord', 'Discord Inc.', 405MB, '2026-11-02'),
            @('Google Chrome', 'Google LLC', 1.1GB, '2026-11-20'), @('Microsoft Teams', 'Microsoft Corporation', 486MB, '2026-10-08'),
            @('Notion', 'Notion Labs, Inc.', 322MB, '2026-08-30'), @('OBS Studio', 'OBS Project', 418MB, '2026-07-11'),
            @('Spotify', 'Spotify AB', 361MB, '2026-11-15'), @('Steam', 'Valve Corporation', 1.4GB, '2026-06-21'),
            @('VLC media player', 'VideoLAN', 165MB, '2026-05-03'), @('Visual Studio Code', 'Microsoft Corporation', 398MB, '2026-11-25'),
            @('WinRAR 7.10', 'win.rar GmbH', 9.4MB, '2026-04-18'), @('Zoom Workplace', 'Zoom Video Communications', 274MB, '2026-10-27'))
        $list = New-Object System.Collections.ObjectModel.ObservableCollection[object]
        foreach ($p in $progs) {
            $list.Add((New-Like $s @{ Name = $p[0]; Publisher = $p[1]; Size = [long]$p[2]; SizeText = (Format-Size ([long]$p[2])); InstallDate = $p[3]
                        Initial = $p[0].Substring(0, 1); HasIcon = $false; IconPath = ''; Orphan = $false; Tracked = ($p[0] -in 'Discord', 'Notion'); Location = ''; Command = ''; RegKey = '' }))
        }
        $script:Programs = $list
        $ui.ProgramGrid.ItemsSource = [System.Windows.Data.CollectionViewSource]::GetDefaultView($list)
        $ui.ProgSummary.Text = "共 $($list.Count) 個程式・約 6.0 GB"
        Save-Shot '3-programs'
        # 復原紀錄
        $ui.NavHistory.IsChecked = $true; Invoke-Pump
        $hs = @($ui.HistoryList.ItemsSource)[0]
        if ($hs) {
            $hl = New-Object System.Collections.ObjectModel.ObservableCollection[object]
            foreach ($h in @(@('Zoom Workplace', '2026-12-01 21:12', 18, 'Recycle'), @('整台電腦的殘留', '2026-11-28 10:03', 42, 'Recycle'), @('Adobe Acrobat Reader', '2026-11-22 16:47', 27, 'Recycle'),
                    @('McAfee WebAdvisor', '2026-11-15 09:30', 35, 'Permanent'), @('整台電腦的殘留', '2026-11-08 14:21', 12, 'Recycle'))) {
                $mt = if ($h[3] -eq 'Recycle') { '資源回收筒' } else { '永久刪除' }
                $hl.Add((New-Like $hs @{ Title = $h[0]; Date = $h[1]; Count = $h[2]; Restorable = $h[2]; Mode = $h[3]; ModeText = $mt; State = "可復原 $($h[2]) 項"; Path = '' }))
            }
            $ui.HistoryList.ItemsSource = $hl
        }
        $ui.HistorySub.Text = '備份 36.2 MB・超過 30 天自動清掉'
        Save-Shot '4-history'
        $timer.Stop(); $window.Close(); 'snapshots saved'; exit
    }
    # CLARITY_SNAP_ONLY=junk：只拍垃圾清理頁（只掃描，不清理）
    if ($env:CLARITY_SNAP_ONLY -ne 'junk') { Start-Health; Wait-Jobs; Save-Shot '1-health' }
    $ui.NavJunk.IsChecked = $true; Invoke-Pump; Save-Shot '1b-junk-scanning'; Wait-Jobs; Save-Shot '1c-junk'
    if ($env:CLARITY_SNAP_ONLY -eq 'junk') {
        # 模擬清理到一半和清完的畫面（只改顯示，不會真的清）
        $js = @($script:JunkItems)
        if ($js.Count -ge 3) {
            $script:FreeBefore = (New-Object IO.DriveInfo $env:SystemDrive).AvailableFreeSpace
            $script:JunkSelCount = 6; $script:JunkDoneCount = 0; $script:JunkFreed = 0
            Set-JunkResults @([pscustomobject]@{ Id = $js[0].Id; Status = '已清理'; Freed = 48128000; Message = '' },
                [pscustomobject]@{ Id = $js[1].Id; Status = '已清理'; Freed = 0; Message = '6 個正在使用中，已略過' })
            $js[2].Phase = 'run'
            for ($i = 3; $i -lt $js.Count; $i++) { if ($js[$i].Selected) { $js[$i].Phase = 'wait' } }
            $ui.JunkGrid.Items.Refresh()
            $script:JunkStep = 3; $script:JunkTotalSteps = 6
            $script:JunkCurrent = @{ Item = $js[2]; Start = (Get-Date).AddSeconds(-135) }
            Update-JunkProgress
            Save-Shot '1d-junk-progress'
            $script:JunkCurrent = $null
            foreach ($j in $js) { if ($j.Phase -in 'run', 'wait') { $j.Phase = 'done'; $j.Status = '✓ 清出 1.2 GB'; $j.Selected = $false } }
            Show-JunkDone @([pscustomobject]@{ Status = '已清理'; Freed = 10.3GB })
            Save-Shot '1e-junk-done'
        }
        $timer.Stop(); $window.Close(); 'snapshots saved'; exit
    }
    $ui.NavRemove.IsChecked = $true; Wait-Jobs; Save-Shot '2-programs'
    $ui.ProgramGrid.SelectedIndex = 0; Save-Shot '2b-selected'
    $ui.ProgSearch.Text = 'Riot Vanguard'; Save-Shot '2c-nomatch'; $ui.ProgSearch.Text = ''
    Show-RemoveView 'results'; $ui.ResultTitle.Text = 'Spotify'
    Set-ResultState $script:G.Wait "等「Spotify」解除安裝完成…" '#5B4BFF' $true
    Save-Shot '3a-wait'
    Start-Scan 'Riot, Vanguard' 'Riot Vanguard'; Save-Shot '3b-scanning'; Wait-Jobs; Save-Shot '3c-results'
    Start-OrphanScan; Save-Shot '3d-orphan-scanning'; Wait-Jobs; Save-Shot '3e-orphan-results'
    $ui.NavTrack.IsChecked = $true; Invoke-Pump; Save-Shot '6-track'
    $ui.NavHistory.IsChecked = $true; Invoke-Pump; Save-Shot '7a-history'
    if ($ui.HistoryList.Items.Count) { Show-HistoryDetail $ui.HistoryList.Items[0]; Invoke-Pump; Save-Shot '7b-history-detail' }
    if ($env:CLARITY_SNAP_TRACK) {
        $click = { param($b) $b.RaiseEvent((New-Object System.Windows.RoutedEventArgs ([System.Windows.Controls.Button]::ClickEvent))) }
        Stop-InstallTrack
        $ui.NavTrack.IsChecked = $true; Invoke-Pump; Save-Shot '6a-track-idle'
        & $click $ui.BtnTrack; Wait-Jobs; Save-Shot '6b-tracking'
        & powershell -NoProfile -ExecutionPolicy Bypass -STA -File $env:CLARITY_SNAP_TRACK -Quiet
        & $click $ui.BtnTrack; Wait-Jobs; Save-Shot '6c-review'
        Stop-InstallTrack
    }
    $ui.NavStartup.IsChecked = $true; Wait-Jobs; Save-Shot '4-startup'
    Update-SpaceView $env:USERPROFILE; $script:SpaceLoaded = $true; $ui.NavSpace.IsChecked = $true; Wait-Jobs; Save-Shot '5-space'
    $timer.Stop(); $window.Close()
    'snapshots saved'
    exit
}

# ------------------------------------------------------------
# 自動檢查更新
# ------------------------------------------------------------
function Start-UpdateCheck {
    if (-not (Get-UpdateRepo)) { return }
    Start-Work -Status '' -Work { try { Find-ClarityUpdate } catch { } } -Done {
        param($r, $err)
        $u = @($r | Where-Object { $_ -and $_.Version })[0]
        if (-not $u) { return }
        $script:Update = $u
        $ui.UpdateText.Text = "有新版 $($u.Version)"
        $ui.UpdatePill.Visibility = 'Visible'
    }
}
$ui.BtnUpdateClose.Add_Click({ $ui.UpdatePill.Visibility = 'Collapsed' })
$ui.BtnUpdate.Add_Click({
        $u = $script:Update
        if (-not $u) { return }
        if ((Show-Message "更新到 $($u.Version)？`nClarity 會先關閉。" 'Question' 'YesNo') -ne 'Yes') { return }
        $ui.BtnUpdate.IsEnabled = $false
        $ui.BtnUpdate.Content = '下載中…'
        Start-Work -Status '下載新版…' -Arguments @(, $u) -Work { param($u) Get-ClarityUpdateFile $u } -Done {
            param($r, $err)
            $f = @($r | Where-Object { $_ -is [string] })[-1]
            if ($err -or -not $f -or -not (Test-Path -LiteralPath $f)) {
                $ui.BtnUpdate.IsEnabled = $true; $ui.BtnUpdate.Content = '更新 ›'
                [void](Show-Message "更新失敗：$err" 'Warning')
                return
            }
            Start-Process -FilePath $f
            $window.Close()
        }
    })

# ------------------------------------------------------------
# 啟動
# ------------------------------------------------------------
$window.Add_Loaded({
        $timer.Start()
        Move-NavIndicator $true
        # 先讓視窗畫出來，健檢、讀磁碟這些等畫面出現後再做
        [void]$window.Dispatcher.BeginInvoke([Action] { Start-Health; Update-Drives; Initialize-AutoTrack; Update-AlertBanner; Start-UpdateCheck },[System.Windows.Threading.DispatcherPriority]::Background)
        # 從「還沒刪乾淨」通知打開：直接掃描那個程式的殘留
        if ($CleanName) {
            Remove-LeftoverAlert $CleanKey
            $ui.NavRemove.IsChecked = $true
            $t = Get-AlertTarget $CleanKey $CleanLocation $CleanKind
            Start-Scan $CleanKeywords $CleanName '' $t[0] $t[1]
        }
    })
$window.Add_Closed({ $timer.Stop() })
[void]$window.ShowDialog()
