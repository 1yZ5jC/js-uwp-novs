<#
.SYNOPSIS
  免 VS 工具链的图形控制台（WPF，纯 PowerShell）。
.NOTES
  启动：powershell -STA -ExecutionPolicy Bypass -File tools\gui.ps1
  自检：powershell -STA -ExecutionPolicy Bypass -File tools\gui.ps1 -SelfTest

  坑（本机实测）：事件处理器脚本块会被 PowerShell 编译成 DLR 委托，处理器里的
  [void] 强转（以及向输出流泄漏任何值）会在首次触发时抛
  “Argument type cannot be System.Void”并退出进程。
  因此本文件一律用 $null = 接住返回值，严禁 [void]；并挂了全局异常拦截网兜底。
 #>
param([switch]$SelfTest)

$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName PresentationFramework
Add-Type -AssemblyName PresentationCore

$root = $PSScriptRoot
. (Join-Path $root 'platforms.ps1')
. (Join-Path $root 'capabilities.ps1')
$projectFile = Join-Path $root 'project.json'

function Get-NovsDistDir {
  # 交付目录：项目根（$root 即 tools 目录的上一级）\dist\<平台>。
  # 注意 gui.ps1 的 $root 是 tools 目录，不能直接用它拼 dist（否则会指向不存在的 tools\dist\<平台>）。
  param([Parameter(Mandatory = $true)][string]$Platform)
  $projectRoot = Split-Path $root -Parent
  return (Join-Path (Join-Path $projectRoot 'dist') $Platform)
}

function Read-Project {
  if (Test-Path $projectFile) {
    Get-Content $projectFile -Raw -Encoding UTF8 | ConvertFrom-Json
  }
  else {
    [pscustomobject]@{
      platform = 'win10'; name = 'NoVS.JSUWP.Demo'
      publisher = 'CN=NoVS JS UWP Demo'; version = '1.0.0.0'
      displayName = 'NoVS JS UWP Demo'; publisherDisplayName = 'Local Developer'
      bg = '#1f2430'
    }
  }
}

function Save-Project([pscustomobject]$p) {
  $p | ConvertTo-Json | Set-Content -LiteralPath $projectFile -Encoding UTF8
}

function Save-NovsCapabilities {
  # 把某平台选中的能力列表写入 project.json 的 capabilities（按平台字典，互不影响）
  param(
    [Parameter(Mandatory = $true)][string]$platform,
    [Parameter(Mandatory = $true)][AllowEmptyCollection()][string[]]$names
  )
  $p = $null
  if (Test-Path $projectFile) { $p = Get-Content $projectFile -Raw -Encoding UTF8 | ConvertFrom-Json }
  if (-not $p) { throw ('未找到 project.json：{0}' -f $projectFile) }
  $capsObj = $null
  if ($p.PSObject.Properties['capabilities']) { $capsObj = $p.capabilities }
  if (-not $capsObj) {
    $capsObj = New-Object System.Management.Automation.PSObject
    foreach ($k in @('win10', 'win81', 'win8', 'win8rp')) {
      $capsObj | Add-Member -NotePropertyName $k -NotePropertyValue @() -Force
    }
    $p | Add-Member -NotePropertyName capabilities -NotePropertyValue $capsObj -Force
  }
  $capsObj | Add-Member -NotePropertyName $platform -NotePropertyValue @($names) -Force
  $p | ConvertTo-Json -Depth 6 | Set-Content -LiteralPath $projectFile -Encoding UTF8
}

function Get-NovsWin10InsiderDowngradeSetting {
  # 读取 project.json 的 win10InsiderDowngrade（Insider Preview 开发选项：解锁新版本功能集）
  try {
    if (Test-Path $projectFile) {
      $p = Get-Content $projectFile -Raw -Encoding UTF8 | ConvertFrom-Json
      if ($p -and $p.PSObject.Properties['win10InsiderDowngrade'] -and $p.win10InsiderDowngrade) { return [bool]$p.win10InsiderDowngrade }
    }
  } catch { }
  return $false
}

function Get-NovsCurrentWin10MinVersion {
  # 读取 project.json 的 win10MinVersion；缺失或格式异常时回落到默认 10.0.10240.0
  $raw = ''
  if (Test-Path $projectFile) {
    try {
      $p = Get-Content $projectFile -Raw -Encoding UTF8 | ConvertFrom-Json
      if ($p -and $p.PSObject.Properties['win10MinVersion'] -and $p.win10MinVersion) { $raw = ([string]$p.win10MinVersion).Trim() }
    } catch { $raw = '' }
  }
  try { return (Resolve-NovsWin10MinVersion -MinVersion $raw -AllowInsiderDowngrade:(Get-NovsWin10InsiderDowngradeSetting)) }
  catch { return (Get-NovsWin10DefaultMinVersion) }
}

function Get-NovsWin10CapsFromProject {
  # 读取 project.json 已保存的 win10 能力（无则返回空数组）
  $names = @()
  if (Test-Path $projectFile) {
    try {
      $p = Get-Content $projectFile -Raw -Encoding UTF8 | ConvertFrom-Json
      if ($p -and $p.PSObject.Properties['capabilities'] -and $p.capabilities.PSObject.Properties['win10'] -and $p.capabilities.win10) {
        $names = @($p.capabilities.win10 | ForEach-Object { ([string]$_).Trim() } | Where-Object { $_ })
      }
    } catch { $names = @() }
  }
  return $names
}

function Set-NovsProjectWin10MinVersion {
  # 单独写入 project.json 的 win10MinVersion（保留其余字段）；返回规范化后的版本
  param(
    [Parameter(Mandatory = $true)][string]$MinVersion,
    [switch]$AllowInsiderDowngrade
  )
  if (-not (Test-Path $projectFile)) { throw ('未找到 project.json：{0}' -f $projectFile) }
  $ver = Resolve-NovsWin10MinVersion -MinVersion $MinVersion -AllowInsiderDowngrade:$AllowInsiderDowngrade
  $p = Get-Content $projectFile -Raw -Encoding UTF8 | ConvertFrom-Json
  $p | Add-Member -NotePropertyName win10MinVersion -NotePropertyValue $ver -Force
  $p | ConvertTo-Json -Depth 6 | Set-Content -LiteralPath $projectFile -Encoding UTF8
  return $ver
}

function Get-NovsCapsMinVersionInfoText {
  # 权限管理窗口的最低版本提示文本（供初始显示与勾选变化刷新共用）
  param(
    [Parameter(Mandatory = $true)][string]$Platform,
    [AllowEmptyCollection()][string[]]$Names,
    [Parameter(Mandatory = $true)][string]$CurrentMinVersion,
    [switch]$AllowInsiderDowngrade
  )
  if ($Platform -ne 'win10') { return ('仅 Windows 10 使用 MinVersion 机制；当前平台由 Prerequisites 固定 OS 区间。') }
  $ana = Get-NovsWin10MinVersionAnalysis -Names @($Names) -CurrentMinVersion $CurrentMinVersion -AllowInsiderDowngrade:$AllowInsiderDowngrade
  $curLbl = Get-NovsWin10VersionLabel -Version $ana.CurrentMinVersion
  $reqLbl = Get-NovsWin10VersionLabel -Version $ana.RequiredMinVersion
  if ($ana.NeedsRaise) {
    $items = (@($ana.RequiredItems | ForEach-Object { '{0}（<{1}>，最低 {2}）' -f $_.Name, $_.Element, $_.MinOs }) -join '、')
    if ($AllowInsiderDowngrade) {
      return ('⚠ Insider Preview 开发已启用：当前 MinVersion={0}（{1}）低于所选能力的文档最低版本 {2}（{3}）；能力已解锁可勾选，但正式版上可能安装失败或拒绝授权。可点“提升最低版本”回到 {2}。涉及：{4}' -f $ana.CurrentMinVersion, $curLbl, $ana.RequiredMinVersion, $reqLbl, $items)
    }
    return ('⚠ Windows 10 最低版本不足：当前 MinVersion={0}（{1}），所选能力要求最低 {2}（{3}）；涉及：{4}。可点“提升最低版本”写入 {2}，或重新打包时传 -MinVersion {2}。若面向 Insider Preview 开发（含 Windows 11 新大版本 / 旧版预览构建，仅开发测试），可在主界面勾选“Insider Preview 开发（解锁新版本功能集）”。' -f $ana.CurrentMinVersion, $curLbl, $ana.RequiredMinVersion, $reqLbl, $items)
  }
  return ('Windows 10 最低版本：当前 MinVersion={0}（{1}），满足所选能力要求（所需最低 {2}（{3}））。' -f $ana.CurrentMinVersion, $curLbl, $ana.RequiredMinVersion, $reqLbl)
}

function Update-NovsCapsMinVersionControls {
  # 刷新权限管理窗口的最低版本提示文字与“提升最低版本”按钮状态（仅 win10）
  param(
    [Parameter(Mandatory = $true)]$Window,
    [AllowEmptyCollection()][string[]]$Names,
    [Parameter(Mandatory = $true)][string]$CurrentMinVersion,
    [switch]$AllowInsiderDowngrade
  )
  $txt = $Window.FindName('TxtMinVersion')
  $btn = $Window.FindName('BtnRaise')
  if (-not $txt -or -not $btn) { return }
  try {
    $ana = Get-NovsWin10MinVersionAnalysis -Names @($Names) -CurrentMinVersion $CurrentMinVersion -AllowInsiderDowngrade:$AllowInsiderDowngrade
    $txt.Text = Get-NovsCapsMinVersionInfoText -Platform 'win10' -Names @($Names) -CurrentMinVersion $CurrentMinVersion -AllowInsiderDowngrade:$AllowInsiderDowngrade
    if ($ana.NeedsRaise) { $txt.Foreground = $UiBrushWarn } else { $txt.Foreground = $UiBrushOk }
    $btn.Tag = $ana.RequiredMinVersion
    $btn.IsEnabled = [bool]$ana.NeedsRaise
  } catch {
    $txt.Text = '最低版本分析失败：' + $_.Exception.Message
    $txt.Foreground = $UiBrushWarn
    $btn.IsEnabled = $false
  }
}

function Update-NovsCapsAvailability {
  # 按当前 Win10 MinVersion 把“不可用”的能力置灰并醒目标注（⛔）：
  #   能力要求的最低版本 > 当前 MinVersion → 复选框禁用（灰显）+ 文字加“⛔ 当前不可用（需 ≥ x）”，ToolTip 说明解锁方式；
  #   已勾选但当前版本不足的项保留可点（允许取消勾选），标注“⚠ 已选 · 需 ≥ x”；
  #   已启用 Insider Preview 开发（-AllowInsider）→ 全部解锁（不再置灰、可勾选，标注“🔓 已解锁 · 需 ≥ x”）；
  #   传 -Window 时同时刷新窗口顶部汇总条 TxtAvail（可用/不可用计数）。
  #   仅 win10 使用（8.x 的能力由平台代次过滤，无 MinVersion 概念）。
  param(
    [AllowEmptyCollection()]$Checks,
    [hashtable]$TipMap,
    [Parameter(Mandatory = $true)][string]$CurrentMinVersion,
    [switch]$AllowInsider,
    $Window
  )
  if (-not $Checks) { return }
  $curVer = $null
  try { $curVer = [version]$CurrentMinVersion } catch { return }
  foreach ($cb in @($Checks)) {
    $nm = [string]$cb.Tag
    $e = Get-NovsCapabilityEntry -Name $nm
    if (-not $e) { continue }
    $baseContent = ('{0} — {1}' -f $e.Name, $e.DisplayName)
    $minOs = ''
    try { $minOs = Get-NovsCapabilityMinOs -Platform 'win10' -Capability $e } catch { continue }
    if (-not $minOs) { continue }
    $need = [version]$minOs
    $ok = ($curVer.CompareTo($need) -ge 0)
    $checkedNow = ($cb.IsChecked -eq $true)
    $base = ''
    if ($TipMap -and $TipMap.ContainsKey($nm)) { $base = [string]$TipMap[$nm] }
    elseif ($null -ne $cb.ToolTip) { $base = [string]$cb.ToolTip }
    if ($ok) {
      $cb.IsEnabled = $true
      $cb.ToolTip = $base
      $cb.Content = $baseContent
    }
    elseif ($AllowInsider) {
      # Insider Preview 开发模式：解锁全部能力（版本不足仍可勾选，提示需要更高版本）
      $cb.IsEnabled = $true
      $cb.Content = $baseContent + ('   🔓 已解锁 · 需 ≥ {0}' -f $minOs)
      $cb.ToolTip = $base + ("`r`n`r`n🔓 Insider Preview 开发模式已解锁：可勾选；该能力要求 MinVersion ≥ {0}（{1}），当前 {2} 低于要求，正式版上可能安装失败或拒绝授权。" -f $minOs, (Get-NovsWin10VersionLabel -Version $minOs), $CurrentMinVersion)
    }
    elseif ($checkedNow) {
      # 已勾选但版本不足：保留可取消勾选的余地，提示风险
      $cb.IsEnabled = $true
      $cb.Content = $baseContent + ('   ⚠ 已选 · 需 ≥ {0}' -f $minOs)
      $cb.ToolTip = $base + ("`r`n`r`n⚠ 当前 MinVersion={0} 低于该能力要求 {1}（{2}）；请点「提升最低版本」或取消勾选。" -f $CurrentMinVersion, $minOs, (Get-NovsWin10VersionLabel -Version $minOs))
    }
    else {
      $cb.IsEnabled = $false
      $cb.Content = $baseContent + ('   ⛔ 当前不可用（需 ≥ {0}）' -f $minOs)
      $cb.ToolTip = $base + ("`r`n`r`n⛔ 当前不可用：MinVersion={0} 低于该能力要求 {1}（{2}）。可点「提升最低版本」解锁后勾选，或勾选主界面「Insider Preview 开发（解锁新版本功能集）」。" -f $CurrentMinVersion, $minOs, (Get-NovsWin10VersionLabel -Version $minOs))
    }
  }
  # 顶部汇总条（醒目显示当前有多少项不可用）
  if ($Window) {
    try {
      $tb = $Window.FindName('TxtAvail')
      if ($tb) {
        $tot = @($Checks).Count
        $dis = @($Checks | Where-Object { $_.IsEnabled -eq $false }).Count
        if ($AllowInsider) {
          $tb.Text = ('当前 MinVersion={0}（{1}）：Insider Preview 开发已开启 → 全部 {2} 项已解锁可勾选（🔓 标注为需要更高版本的能力）。' -f $CurrentMinVersion, (Get-NovsWin10VersionLabel -Version $CurrentMinVersion), $tot)
          $tb.Foreground = $UiBrushWarn
        }
        elseif ($dis -gt 0) {
          $tb.Text = ('当前 MinVersion={0}（{1}）：可用 {2} 项 / ⛔ 不可用 {3} 项（已置灰并在文字后标 ⛔）。可点下方「提升最低版本」解锁，或勾选主界面「Insider Preview 开发（解锁新版本功能集）」全部解锁。' -f $CurrentMinVersion, (Get-NovsWin10VersionLabel -Version $CurrentMinVersion), ($tot - $dis), $dis)
          $tb.Foreground = $UiBrushWarn
        }
        else {
          $tb.Text = ('当前 MinVersion={0}（{1}）：全部 {2} 项可用。' -f $CurrentMinVersion, (Get-NovsWin10VersionLabel -Version $CurrentMinVersion), $tot)
          $tb.Foreground = $UiBrushOk
        }
      }
    } catch { }
  }
}
$UiBrushMuted = New-Object System.Windows.Media.SolidColorBrush ([System.Windows.Media.ColorConverter]::ConvertFromString('#8A97B5'))
$UiBrushWarn  = New-Object System.Windows.Media.SolidColorBrush ([System.Windows.Media.ColorConverter]::ConvertFromString('#F0C674'))
$UiBrushOk    = New-Object System.Windows.Media.SolidColorBrush ([System.Windows.Media.ColorConverter]::ConvertFromString('#8FD18B'))

$proj = Read-Project

[xml]$xamlDoc = @"
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="JS UWP · 无 VS 工具链控制台" Height="720" Width="860"
        WindowStartupLocation="CenterScreen" Background="#1B202B"
        FontFamily="Microsoft YaHei UI" FontSize="13" UseLayoutRounding="True">
  <Grid Margin="14">
    <Grid.RowDefinitions>
      <RowDefinition Height="Auto"/>
      <RowDefinition Height="Auto"/>
      <RowDefinition Height="Auto"/>
      <RowDefinition Height="Auto"/>
      <RowDefinition Height="Auto"/>
      <RowDefinition Height="*"/>
      <RowDefinition Height="Auto"/>
    </Grid.RowDefinitions>

    <Grid Grid.Row="0">
      <Grid.ColumnDefinitions>
        <ColumnDefinition Width="Auto"/><ColumnDefinition Width="330"/><ColumnDefinition/>
      </Grid.ColumnDefinitions>
      <TextBlock Text="目标平台：" Foreground="#9FB0D0" VerticalAlignment="Center"/>
      <ComboBox x:Name="CmbPlatform" Grid.Column="1" Height="28" SelectedValuePath="Tag">
        <ComboBoxItem Content="Windows 10 / 11 / Server 2016+（uap 清单）" Tag="win10"/>
        <ComboBoxItem Content="Windows 8.1+（m2 清单，本机可跑）" Tag="win81"/>
        <ComboBoxItem Content="Windows 8.0（2010 清单，6.2.1/6.2.1）" Tag="win8"/>
        <ComboBoxItem Content="Windows 8 Release Preview（2010 清单，6.2.0/6.2.0）" Tag="win8rp"/>
      </ComboBox>
      <TextBlock x:Name="TxtAssets" Grid.Column="2" Foreground="#8A97B5"
                 VerticalAlignment="Center" Margin="12,0,0,0" TextWrapping="Wrap"/>
    </Grid>

    <Grid Grid.Row="1" Margin="0,10,0,0">
      <Grid.ColumnDefinitions>
        <ColumnDefinition Width="110"/><ColumnDefinition/><ColumnDefinition Width="150"/><ColumnDefinition/>
      </Grid.ColumnDefinitions>
      <Grid.RowDefinitions><RowDefinition/><RowDefinition/><RowDefinition/><RowDefinition/></Grid.RowDefinitions>
      <TextBlock Text="包名 Identity" Foreground="#9FB0D0" VerticalAlignment="Center"/>
      <TextBox x:Name="TxtName" Grid.Column="1" Height="26" Margin="0,2,10,2"/>
      <TextBlock Text="发布者 Publisher" Grid.Column="2" Foreground="#9FB0D0" VerticalAlignment="Center"/>
      <TextBox x:Name="TxtPublisher" Grid.Column="3" Height="26" Margin="0,2,0,2"/>
      <TextBlock Text="版本 Version" Grid.Row="1" Foreground="#9FB0D0" VerticalAlignment="Center"/>
      <TextBox x:Name="TxtVersion" Grid.Row="1" Grid.Column="1" Height="26" Margin="0,2,10,2"/>
      <TextBlock Text="显示名" Grid.Row="1" Grid.Column="2" Foreground="#9FB0D0" VerticalAlignment="Center"/>
      <TextBox x:Name="TxtDisplayName" Grid.Row="1" Grid.Column="3" Height="26" Margin="0,2,0,2"/>
      <TextBlock Text="发布者显示名" Grid.Row="2" Foreground="#9FB0D0" VerticalAlignment="Center"/>
      <TextBox x:Name="TxtPubDisplayName" Grid.Row="2" Grid.Column="1" Grid.ColumnSpan="3" Height="26" Margin="0,2,0,2"
               ToolTip="清单 PublisherDisplayName：应用列表里的发布者显示名（开始菜单“所有应用”分组说明处）。默认 Local Developer；仅展示用途，不影响签名证书"/>
      <TextBlock Text="Win10 最低版本" Grid.Row="3" Foreground="#9FB0D0" VerticalAlignment="Center"/>
      <TextBox x:Name="TxtWin10MinVersion" Grid.Row="3" Grid.Column="1" Height="26" Margin="0,2,10,2"
               ToolTip="Windows 10 目标包的 TargetDeviceFamily MinVersion（四段数字，默认 10.0.10240.0）。声明较新能力时可提升，如 10.0.15063.0；仅 win10 生效，8.x 平台禁用"/>
      <TextBlock x:Name="TxtWin10MinHint" Grid.Row="3" Grid.Column="2" Grid.ColumnSpan="2" Foreground="#8A97B5"
                 VerticalAlignment="Center" Margin="0,2,0,2" TextWrapping="Wrap"/>
    </Grid>

    <StackPanel Grid.Row="2" Orientation="Horizontal" Margin="0,10,0,0">
      <CheckBox x:Name="ChkWinJS" Content="使用 WinJS 框架依赖" Margin="0,0,14,0"
                VerticalAlignment="Center" Foreground="#9FB0D0"
                ToolTip="勾选后清单声明对应平台官方 WinJS 框架依赖（仅 win81/win8/win8rp）；构建会校验 tools\WinJS\ 官方包并复制到 dist\&lt;平台&gt;\deps\，install.ps1 在目标机缺失/过旧时先装。Windows 10/11 UWP 没有 WinJS 运行库，选 win10 时本项禁用"/>
      <CheckBox x:Name="ChkTimestamp" Content="签名加时间戳（RFC 3161）" Margin="0,0,8,0"
                VerticalAlignment="Center" Foreground="#9FB0D0"
                ToolTip="签名时通过公开时间戳服务器副署 RFC 3161 时间戳（失败自动回退兼容 /t）；需要联网，断网/服务器不可达会明确报错。不勾选则保持裸签名"/>
      <TextBlock Text="时间戳服务器：" Foreground="#9FB0D0" VerticalAlignment="Center"/>
      <TextBox x:Name="TxtTimestampServer" Width="250" Height="26" Margin="4,0,0,0"
               VerticalAlignment="Center" ToolTip="公开 RFC 3161 时间戳服务器 URL（http/https）"/>
    </StackPanel>

    <StackPanel Grid.Row="3" Orientation="Horizontal" Margin="0,8,0,0">
      <CheckBox x:Name="ChkInsiderDowngrade" Content="Insider Preview 开发（解锁新版本功能集）" Margin="0,0,10,0"
                VerticalAlignment="Center" Foreground="#F0C674"
                ToolTip="Insider Preview 开发模式：① 解锁全部 Win10 能力（不再因当前 MinVersion 不足而置灰，可勾选，会有提醒）② MinVersion 可设 9841–26100：下探最早的 Technical Preview 构建（9841）或上移一个大版本到 Windows 11 新功能集（22000/22621/22631/26100）③ 可声明 uap11 等新版本能力（最低 19645）。仅用于 Insider Preview 开发测试；正式发布前请取消勾选并提升到所需版本。仅 win10 生效，8.x 平台禁用"/>
      <TextBlock x:Name="TxtInsiderHint" Foreground="#8A97B5" VerticalAlignment="Center" TextWrapping="Wrap"/>
    </StackPanel>

    <WrapPanel Grid.Row="4" Margin="0,10,0,0">
      <Button x:Name="BtnManifest"  Content="① 生成清单"   Width="120" Height="30" Margin="0,0,8,4"/>
      <Button x:Name="BtnIcons"     Content="② 生成图标"   Width="120" Height="30" Margin="0,0,8,4"/>
      <Button x:Name="BtnRegister"  Content="③ 注册并启动" Width="120" Height="30" Margin="0,0,8,4"/>
      <Button x:Name="BtnPack"      Content="④ 打包 .appx" Width="120" Height="30" Margin="0,0,8,4"/>
      <Button x:Name="BtnSign"      Content="⑤ 签名并安装" Width="120" Height="30" Margin="0,0,8,4"/>
      <Button x:Name="BtnUninstall" Content="卸载"        Width="80"  Height="30" Margin="0,0,8,4"/>
      <Button x:Name="BtnStatus"    Content="刷新状态"     Width="90"  Height="30" Margin="0,0,8,4"/>
      <TextBlock Text="兼容级别" Foreground="#9FB0D0" VerticalAlignment="Center" Margin="0,0,4,4"/>
      <ComboBox x:Name="CmbCompatLevel" Width="170" Height="30" Margin="0,0,8,4" VerticalAlignment="Center"
                ToolTip="兼容性静态检查的目标版本（构建与“兼容检查”共用）：跟随清单目标=按包的 MinVersion/平台对应引擎版本（win8=IE10、win81=IE11、win10=EdgeHTML 12-18）过滤规则；全部规则=最严；不检查=跳过。写入 project.json 的 compatLevel">
        <ComboBoxItem Content="跟随清单目标版本" IsSelected="True"/>
        <ComboBoxItem Content="全部规则（最严）"/>
        <ComboBoxItem Content="不检查"/>
      </ComboBox>
      <Button x:Name="BtnCompat"    Content="兼容检查" Width="96" Height="30" Margin="0,0,8,4"/>
      <Button x:Name="BtnCaps"      Content="权限管理"     Width="100" Height="30" Margin="0,0,8,4"/>
      <Button x:Name="BtnVersions"  Content="Win10/11 版本对照" Width="130" Height="30" Margin="0,0,8,4"/>
      <Button x:Name="BtnImport"    Content="导入 VS 工程" Width="110" Height="30" Margin="0,0,8,4"/>
    </WrapPanel>

    <TextBox x:Name="TxtLog" Grid.Row="5" Margin="0,10,0,0" Background="#0D1017" Foreground="#D7DEEA"
             FontFamily="Consolas" FontSize="12" IsReadOnly="True"
             VerticalScrollBarVisibility="Auto" HorizontalScrollBarVisibility="Auto" TextWrapping="NoWrap"/>

    <TextBlock Grid.Row="6" Foreground="#6D7A94" Margin="0,6,0,0" TextWrapping="Wrap"
               Text="清单与图标都是生成物：改参数 → ①② 重新生成 → ③ 日常跑 → ④⑤ 打包分发（全平台统一输出到 dist\&lt;平台&gt;\；8.x 平台勾选 WinJS 时官方框架包随 deps\ 携带；win10 UWP 没有 WinJS 运行库）。修改发布者后构建/签名会自动生成匹配主题的签名证书。平台差异见 README 第 9 节。"/>
  </Grid>
</Window>
"@

$reader = New-Object System.Xml.XmlNodeReader($xamlDoc)
$win = [System.Windows.Markup.XamlReader]::Load($reader)

$CmbPlatform    = $win.FindName('CmbPlatform')
$ChkWinJS       = $win.FindName('ChkWinJS')
$ChkTimestamp   = $win.FindName('ChkTimestamp')
$TxtTimestampServer = $win.FindName('TxtTimestampServer')
$TxtAssets      = $win.FindName('TxtAssets')
$TxtName        = $win.FindName('TxtName')
$TxtPublisher   = $win.FindName('TxtPublisher')
$TxtVersion     = $win.FindName('TxtVersion')
$TxtDisplayName = $win.FindName('TxtDisplayName')
$TxtPubDisplayName = $win.FindName('TxtPubDisplayName')
$TxtWin10MinVersion = $win.FindName('TxtWin10MinVersion')
$TxtWin10MinHint    = $win.FindName('TxtWin10MinHint')
$TxtLog         = $win.FindName('TxtLog')
$BtnManifest    = $win.FindName('BtnManifest')
$BtnIcons       = $win.FindName('BtnIcons')
$BtnRegister    = $win.FindName('BtnRegister')
$BtnPack        = $win.FindName('BtnPack')
$BtnSign        = $win.FindName('BtnSign')
$BtnUninstall   = $win.FindName('BtnUninstall')
$BtnStatus      = $win.FindName('BtnStatus')
$BtnCompat      = $win.FindName('BtnCompat')
$CmbCompatLevel = $win.FindName('CmbCompatLevel')
$BtnCaps        = $win.FindName('BtnCaps')
$BtnVersions    = $win.FindName('BtnVersions')
$BtnImport      = $win.FindName('BtnImport')
$ChkInsiderDowngrade = $win.FindName('ChkInsiderDowngrade')
$TxtInsiderHint = $win.FindName('TxtInsiderHint')
$Btns           = @($BtnManifest, $BtnIcons, $BtnRegister, $BtnPack, $BtnSign, $BtnUninstall, $BtnStatus, $BtnCompat, $BtnCaps, $BtnVersions, $BtnImport)

$sync = [hashtable]::Synchronized(@{})
$sync.Log  = [System.Collections.ArrayList]::Synchronized((New-Object System.Collections.ArrayList))
$sync.Jobs = [System.Collections.ArrayList]::Synchronized((New-Object System.Collections.ArrayList))
$sync.NeedProjectReload = $false

function Sync-FromUi {
  $selPlatform = [string]$CmbPlatform.SelectedValue
  $useWinjsValue = [bool]$ChkWinJS.IsChecked
  $insiderValue = [bool]$ChkInsiderDowngrade.IsChecked
  # 业务边界：win10 UWP 没有 WinJS 运行库——不支持 WinJS 框架依赖，勾选框已禁用，这里再兜底强制 false
  if ($selPlatform -and $Platforms.Contains($selPlatform) -and -not [bool]$Platforms[$selPlatform].SupportsWinJS) {
    $useWinjsValue = $false
  }
  # win10 最低版本：界面填写优先；格式非法直接报错（由按钮处理器记入日志）；仅 win10 生效
  $win10MinResolved = ''
  if ($selPlatform -eq 'win10') {
    $win10MinResolved = Resolve-NovsWin10MinVersion -MinVersion $TxtWin10MinVersion.Text.Trim() -AllowInsiderDowngrade:$insiderValue
  }
  # 兼容性检查目标：'' = 跟随清单目标版本；all = 全部规则最严；off = 不检查
  $ci = $CmbCompatLevel.SelectedIndex
  $compatLevelValue = ''
  if ($ci -ge 1) { $compatLevelValue = @('all', 'off')[$ci - 1] }
  $p = [pscustomobject]@{
    platform = $selPlatform
    name = $TxtName.Text.Trim()
    publisher = $TxtPublisher.Text.Trim()
    version = $TxtVersion.Text.Trim()
    displayName = $TxtDisplayName.Text.Trim()
    publisherDisplayName = $(if ($TxtPubDisplayName.Text.Trim()) { $TxtPubDisplayName.Text.Trim() } else { 'Local Developer' })
    bg = '#1f2430'
    # 兼容性检查目标（$compatLevelValue 在上方计算）：'' = 跟随清单目标版本；all = 全部规则；off = 不检查
    compatLevel = $compatLevelValue
    useWinJS = $useWinjsValue
  }
  # 保留权限管理面板写入的 capabilities（按平台字典），避免被界面参数覆盖丢失
  $prevProj = $null
  if (Test-Path $projectFile) {
    try { $prevProj = Get-Content $projectFile -Raw -Encoding UTF8 | ConvertFrom-Json } catch { $prevProj = $null }
  }
  if ($prevProj -and $prevProj.PSObject.Properties['capabilities']) {
    $p | Add-Member -NotePropertyName capabilities -NotePropertyValue $prevProj.capabilities -Force
  }
  if ($selPlatform -eq 'win10') {
    $p | Add-Member -NotePropertyName win10MinVersion -NotePropertyValue $win10MinResolved -Force
    $p | Add-Member -NotePropertyName win10InsiderDowngrade -NotePropertyValue $insiderValue -Force
  }
  elseif ($prevProj -and $prevProj.PSObject.Properties['win10MinVersion'] -and $prevProj.win10MinVersion) {
    # 切到 8.x 时保留原有 win10MinVersion，避免切回 win10 丢失已提升的最低版本
    $p | Add-Member -NotePropertyName win10MinVersion -NotePropertyValue ([string]$prevProj.win10MinVersion) -Force
  }
  if ($prevProj -and $prevProj.PSObject.Properties['win10InsiderDowngrade'] -and $prevProj.win10InsiderDowngrade) {
    # 同样保留 Insider Preview 开发选项（8.x 不适用，仅保存）
    $p | Add-Member -NotePropertyName win10InsiderDowngrade -NotePropertyValue ([bool]$prevProj.win10InsiderDowngrade) -Force
  }
  if ($prevProj -and $prevProj.PSObject.Properties['importConfirmOff']) {
    # 保留“导入确认下次不再提示”标记（GUI 设置项，不随界面参数重写丢失）
    $p | Add-Member -NotePropertyName importConfirmOff -NotePropertyValue ([bool]$prevProj.importConfirmOff) -Force
  }
  Save-Project $p
  try { Update-Win10MinHint } catch { }
  return $p
}

function Update-WinJSOptionState {
  # 按平台启用/禁用 WinJS 勾选框：win10 UWP 没有 WinJS 运行库 → 禁用并清空勾选
  $p = [string]$CmbPlatform.SelectedValue
  $supported = $false
  if ($p -and $Platforms.Contains($p)) { $supported = [bool]$Platforms[$p].SupportsWinJS }
  $ChkWinJS.IsEnabled = $supported
  if (-not $supported) { $ChkWinJS.IsChecked = $false }
}

function Update-FieldsFromProject {
  # 导入 VS 工程完成后，把 project.json 的最新值回填到界面输入框
  $p = $null
  if (Test-Path $projectFile) { try { $p = Get-Content $projectFile -Raw -Encoding UTF8 | ConvertFrom-Json } catch { $p = $null } }
  if (-not $p) { return }
  $TxtName.Text = [string]$p.name
  $TxtPublisher.Text = [string]$p.publisher
  $TxtVersion.Text = [string]$p.version
  $TxtDisplayName.Text = [string]$p.displayName
  $TxtPubDisplayName.Text = $(if ($p.PSObject.Properties['publisherDisplayName'] -and $p.publisherDisplayName) { [string]$p.publisherDisplayName } else { 'Local Developer' })
$clReload = ''; if ($p.PSObject.Properties['compatLevel']) { $clReload = [string]$p.compatLevel }
$CmbCompatLevel.SelectedIndex = [array]::IndexOf(@('', 'ie10', 'ie11', 'edge', 'off'), $clReload)
if ($CmbCompatLevel.SelectedIndex -lt 0) { $CmbCompatLevel.SelectedIndex = 0 }
  $CmbPlatform.SelectedValue = [string]$p.platform
  if ($p.PSObject.Properties['win10MinVersion'] -and $p.win10MinVersion) {
    $TxtWin10MinVersion.Text = [string]$p.win10MinVersion
  }
  try { Update-Win10MinOptionState } catch { }
  try { Update-AssetHint } catch { }
}

function Get-ImportConfirmOff {
  # 读取“导入确认下次不再提示”标记（project.json 的 importConfirmOff，缺省 false=每次都提示）
  try {
    $p = Get-Content $projectFile -Raw -Encoding UTF8 | ConvertFrom-Json
    if ($p -and $p.PSObject.Properties['importConfirmOff']) { return [bool]$p.importConfirmOff }
  } catch { }
  return $false
}

function Set-ImportConfirmOff([bool]$Off) {
  if (-not (Test-Path $projectFile)) { return }
  $p = Get-Content $projectFile -Raw -Encoding UTF8 | ConvertFrom-Json
  $p | Add-Member -NotePropertyName importConfirmOff -NotePropertyValue ([bool]$Off) -Force
  $p | ConvertTo-Json -Depth 6 | Set-Content -LiteralPath $projectFile -Encoding UTF8
}

function New-NovsImportConfirmWindow {
  # 构建“导入确认”小窗（含 下次不再提示 复选框；SelfTest 与导入按钮共用）
  param([Parameter(Mandatory = $true)][string]$VsProjectDir)
  [xml]$x = @"
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="导入 VS 工程" Width="620" Height="270"
        WindowStartupLocation="CenterOwner" Background="#1B202B"
        FontFamily="Microsoft YaHei UI" FontSize="13" UseLayoutRounding="True" ResizeMode="NoResize">
  <StackPanel Margin="16">
    <TextBlock x:Name="TxtMsg" Foreground="#D7DEEA" TextWrapping="Wrap"/>
    <CheckBox x:Name="ChkNoAsk" Content="下次不再提示（记录到 project.json 的 importConfirmOff；删除该字段即可恢复提示）" Foreground="#8A97B5" Margin="0,14,0,0"/>
    <StackPanel Orientation="Horizontal" HorizontalAlignment="Right" Margin="0,16,0,0">
      <Button x:Name="BtnOk" Content="继续导入" Width="110" Height="30" Margin="0,0,8,0"/>
      <Button x:Name="BtnCancel" Content="取消" Width="80" Height="30"/>
    </StackPanel>
  </StackPanel>
</Window>
"@
  $rd = New-Object System.Xml.XmlNodeReader($x)
  $w = [System.Windows.Markup.XamlReader]::Load($rd)
  $w.FindName('TxtMsg').Text = ('导入 VS 工程：' + $VsProjectDir + "`r`n`r`n将解析清单（自动判定平台/身份/能力/最低版本）并写入 project.json，把现有 src\ 备份为 src-backup-<时间戳> 后复制 VS 网页资产，再重新生成 src\AppxManifest.xml。")
  return [pscustomobject]@{ Window = $w; ChkNoAsk = $w.FindName('ChkNoAsk'); BtnOk = $w.FindName('BtnOk'); BtnCancel = $w.FindName('BtnCancel') }
}

function Update-Win10MinHint {
  # 刷新主界面“Win10 最低版本”右侧提示：与已保存的 win10 能力做对照；版本号附发行版名称（版本提示）
  $p = [string]$CmbPlatform.SelectedValue
  if ($p -ne 'win10') {
    $TxtWin10MinHint.Text = '仅 win10 生效（8.x 由 Prerequisites 固定）'
    $TxtWin10MinHint.Foreground = $UiBrushMuted
    Update-Win10InsiderHint
    return
  }
  $allow = [bool]$ChkInsiderDowngrade.IsChecked
  $cur = ''
  try { $cur = Resolve-NovsWin10MinVersion -MinVersion $TxtWin10MinVersion.Text.Trim() -AllowInsiderDowngrade:$allow }
  catch {
    $TxtWin10MinHint.Text = '⚠ ' + $_.Exception.Message
    $TxtWin10MinHint.Foreground = $UiBrushWarn
    return
  }
  try {
    $savedCaps = @(Get-NovsWin10CapsFromProject)
    $ana = Get-NovsWin10MinVersionAnalysis -Names $savedCaps -CurrentMinVersion $cur -AllowInsiderDowngrade:$allow
    $curLbl = Get-NovsWin10VersionLabel -Version $cur
    $reqLbl = Get-NovsWin10VersionLabel -Version $ana.RequiredMinVersion
    if ($ana.NeedsRaise) {
      if ($allow) {
        $TxtWin10MinHint.Text = ('⚠ Insider Preview 开发：当前 {0}（{1}）低于已保存能力要求最低 {2}（{3}）；能力已解锁、仅开发测试，可点“提升最低版本”回到 {2}' -f $cur, $curLbl, $ana.RequiredMinVersion, $reqLbl)
      }
      else {
        $TxtWin10MinHint.Text = ('⚠ 当前 {0}（{1}），已保存能力要求最低 {2}（{3}）：请在“权限管理”点“提升最低版本”或把此处改为 {2}；面向 Insider Preview 开发（含新大版本/旧版预览构建，仅开发测试）可勾选下方“Insider Preview 开发”' -f $cur, $curLbl, $ana.RequiredMinVersion, $reqLbl)
      }
      $TxtWin10MinHint.Foreground = $UiBrushWarn
    }
    else {
      $extra = ''
      if ($allow) {
        try {
          $nxt = Get-NovsWin10NextMajorVersion -Version $cur
          if ($nxt) { $extra = ('；Insider Preview 开发：可上移一个大版本到 {0}（{1}）' -f $nxt, (Get-NovsWin10VersionLabel -Version $nxt)) }
        } catch { }
      }
      $TxtWin10MinHint.Text = ('✓ 当前 {0}（{1}）满足已保存的 Win10 能力（要求最低 {2}（{3}））{4}' -f $cur, $curLbl, $ana.RequiredMinVersion, $reqLbl, $extra)
      $TxtWin10MinHint.Foreground = $UiBrushOk
    }
  } catch {
    $TxtWin10MinHint.Text = '最低版本分析失败：' + $_.Exception.Message
    $TxtWin10MinHint.Foreground = $UiBrushWarn
  }
  Update-Win10InsiderHint
}

function Update-Win10InsiderHint {
  # 主界面“Insider Preview 开发（解锁新版本功能集）”的短说明
  $is10 = ([string]$CmbPlatform.SelectedValue -eq 'win10')
  if (-not $is10) { $TxtInsiderHint.Text = '仅 win10 可用（8.x 由 Prerequisites 固定最低系统）'; return }
  if ([bool]$ChkInsiderDowngrade.IsChecked) {
    $TxtInsiderHint.Text = '已启用：解锁全部能力；MinVersion 9841–26100'
  }
  else {
    $TxtInsiderHint.Text = '默认关闭：能力按当前 MinVersion 置灰；勾选解锁全部能力'
  }
}

function Update-Win10MinOptionState {
  # 按平台启用/禁用 Win10 最低版本输入框；切回 win10 且输入为空时回填 project.json 当前值
  $is10 = ([string]$CmbPlatform.SelectedValue -eq 'win10')
  $TxtWin10MinVersion.IsEnabled = $is10
  $ChkInsiderDowngrade.IsEnabled = $is10
  if ($is10 -and -not $TxtWin10MinVersion.Text.Trim()) {
    $TxtWin10MinVersion.Text = Get-NovsCurrentWin10MinVersion
  }
  Update-Win10MinHint
}

function Update-AssetHint {
  $p = [string]$CmbPlatform.SelectedValue
  $t = '清单引用：' + ($Platforms[$p].Assets -join '，')
  if ($Platforms[$p].Note) { $t += "`n说明：" + $Platforms[$p].Note }
  if ([bool]$Platforms[$p].SupportsWinJS) {
    $w = $Platforms[$p].WinJSPackage
    $t += ("`nWinJS 官方包：{0} {1}（勾选依赖时随 dist\{2}\deps\ 携带，install.ps1 按需先装）" -f $w.Name, $w.Version, $p)
  }
  else {
    $t += "`nWinJS：UWP 没有 WinJS 运行库，不支持 WinJS 框架依赖（WinJS 1.0/2.0 框架包仅适用于 win81/win8/win8rp）"
  }
  $TxtAssets.Text = $t
}

function Get-TimestampArgs {
  # 读取时间戳选项：返回要透传给 build-signed.ps1 / sign.ps1 的参数哈希（未勾选返回空哈希）
  $h = @{}
  if ($ChkTimestamp.IsChecked -eq $true) {
    $url = $TxtTimestampServer.Text.Trim()
    if (-not $url) {
      $null = $sync.Log.Add('已勾选“签名加时间戳”，但时间戳服务器地址为空——请填写 URL 或取消勾选')
      return $h
    }
    if ($url -notmatch '^https?://') {
      $null = $sync.Log.Add('时间戳服务器地址须以 http:// 或 https:// 开头：' + $url)
      return $h
    }
    $h.Timestamp = $true
    $h.TimestampServer = $url
  }
  return $h
}

function New-NovsCapabilitiesWindow {
  # 构建“权限管理”二级窗口（XAML 解析 + 按平台代次填充能力勾选列表；不显示窗口）。
  # 返回：Window + 全部能力勾选框（GUI 按钮与 -SelfTest 共用）。
  param([Parameter(Mandatory = $true)][string]$Platform)
  $pfLabel = $Platforms[$Platform].Label
  [xml]$capsXaml = @"
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="权限管理（应用能力声明）" Height="720" Width="780"
        WindowStartupLocation="CenterOwner" Background="#1B202B"
        FontFamily="Microsoft YaHei UI" FontSize="13" UseLayoutRounding="True">
  <Grid Margin="14">
    <Grid.RowDefinitions>
      <RowDefinition Height="Auto"/>
      <RowDefinition Height="*"/>
      <RowDefinition Height="Auto"/>
      <RowDefinition Height="Auto"/>
    </Grid.RowDefinitions>
    <StackPanel Grid.Row="0">
      <TextBlock x:Name="TxtHead" Foreground="#D7DEEA" TextWrapping="Wrap"/>
      <TextBlock x:Name="TxtNote" Foreground="#8A97B5" Margin="0,6,0,0" TextWrapping="Wrap"/>
      <TextBlock x:Name="TxtAvail" Foreground="#F0C674" Margin="0,6,0,0" TextWrapping="Wrap" FontWeight="SemiBold"/>
    </StackPanel>
    <ScrollViewer Grid.Row="1" Margin="0,10,0,0" VerticalScrollBarVisibility="Auto">
      <StackPanel x:Name="PnlGroups"/>
    </ScrollViewer>
    <Border x:Name="PnlMinVersion" Grid.Row="2" Margin="0,10,0,0" Padding="8,6" Background="#252C3B" CornerRadius="3">
      <TextBlock x:Name="TxtMinVersion" Foreground="#F0C674" TextWrapping="Wrap"/>
    </Border>
    <StackPanel Grid.Row="3" Orientation="Horizontal" Margin="0,10,0,0">
      <Button x:Name="BtnRaise" Content="提升最低版本" Width="140" Height="30" Margin="0,0,8,0"
              ToolTip="把所选能力要求的 Windows 10 最低版本（TargetDeviceFamily MinVersion）写入 project.json 的 win10MinVersion（仅 win10）"/>
      <Button x:Name="BtnSave"  Content="保存并写入 project.json" Width="200" Height="30" Margin="0,0,8,0"/>
      <Button x:Name="BtnClear" Content="全部取消勾选" Width="120" Height="30" Margin="0,0,8,0"/>
      <Button x:Name="BtnClose" Content="取消" Width="80" Height="30"/>
    </StackPanel>
  </Grid>
</Window>
"@
  $reader2 = New-Object System.Xml.XmlNodeReader($capsXaml)
  $w2 = [System.Windows.Markup.XamlReader]::Load($reader2)

  $gen = Get-NovsPlatformGeneration -Platform $Platform
  $head = '目标平台：' + $Platform + '（' + $pfLabel + '）——勾选应用需要的能力，保存后写入 project.json 的 capabilities.' + $Platform
  $w2.FindName('TxtHead').Text = $head
  $rule = ''
  if ($Platform -eq 'win10') {
    $rule = '生成规则（自动选择元素/命名空间）：基础能力 = 无前缀 <Capability>；文件库/通信账户 = <uap:Capability>；设备 = <DeviceCapability>；新式能力 = uap2/uap3/uap4/uap6/uap7/uap11:Capability（phoneCallHistoryPublic、spatialPerception、backgroundMediaPlayback、userNotificationListener、remoteSystem、offlineMapsManagement、userDataTasks、graphicsCapture、globalMediaControl、graphicsCaptureProgrammatic、graphicsCaptureWithoutBorder）；受限/隐藏 = <rescap:Capability>（按需自动附加 xmlns:rescap/uap2/uap3/uap4/uap6/uap7/uap11 与 IgnorableNamespaces）。Windows 10 能力受 TargetDeviceFamily MinVersion 约束，勾选较新能力时底部会提示所需最低版本（含发行版名称）并可一键提升；面向 Insider Preview 开发（含 Windows 11 新大版本 / 旧版预览构建，仅开发测试）可在主界面勾选“Insider Preview 开发（解锁新版本功能集）”；未启用时不可用的能力按当前 MinVersion 置灰。'
  }
  elseif ($Platform -eq 'win81') {
    $rule = '生成规则（8.1 扩展 schema）：网络/文件库/通信账户 = 无前缀 <Capability>；设备与 8.1 新增的 contacts/appointments = <DeviceCapability>（部署栈要求，设备类自动排到块末尾）。'
  }
  else {
    $rule = '生成规则（Windows 8 包 schema）：Capability 枚举共 10 项（基础网络 3 + 库 4 + removableStorage + enterpriseAuthentication + sharedUserCertificates）；设备能力一律 <DeviceCapability>（官方示例：<DeviceCapability Name="webcam"/>）。'
  }
  $w2.FindName('TxtNote').Text = $rule + ' 生成清单/打包后生效；侧载安装以清单为准。'

  $pnl = $w2.FindName('PnlGroups')
  $brushTitle = New-Object System.Windows.Media.SolidColorBrush ([System.Windows.Media.ColorConverter]::ConvertFromString('#9FB0D0'))
  $brushItem = New-Object System.Windows.Media.SolidColorBrush ([System.Windows.Media.ColorConverter]::ConvertFromString('#D7DEEA'))
  $brushWarn = New-Object System.Windows.Media.SolidColorBrush ([System.Windows.Media.ColorConverter]::ConvertFromString('#F0C674'))
  $all = Get-NovsCapabilitiesForPlatform -Platform $Platform
  $checks = @()
  $tipMap = @{}
  foreach ($cat in Get-NovsCapabilityCategories) {
    $entries = @($all | Where-Object { $_.Cat -eq $cat.Id })
    if ($entries.Count -eq 0) { continue }
    $gb = New-Object System.Windows.Controls.GroupBox
    $gb.Header = $cat.Title
    $gb.Foreground = $brushTitle
    $gb.Margin = '0,0,0,8'
    $sp = New-Object System.Windows.Controls.StackPanel
    foreach ($e in $entries) {
      $cb = New-Object System.Windows.Controls.CheckBox
      $cb.Content = ('{0} — {1}' -f $e.Name, $e.DisplayName)
      $cb.Tag = [string]$e.Name
      $cb.Margin = '0,3,0,3'
      $cb.Foreground = $brushItem
      $note = [string]$e.Note
      if ($Platform -eq 'win10') {
        $minOs = Get-NovsCapabilityMinOs -Platform 'win10' -Capability $e
        $minNote = Get-NovsCapabilityMinOsNote -Platform 'win10' -Capability $e
        $note = ('Win10 最低版本要求 {0}（{1}）' -f $minOs, $minNote) + "`r`n" + $note
      }
      if ($cat.Id -eq 'restricted') {
        $cb.Foreground = $brushWarn
        $note = '受限/隐藏能力（商店需人工审核，部分安装后需在系统设置中开启）：' + $note
      }
      $cb.ToolTip = $note
      $tipMap[[string]$e.Name] = $note
      $null = $sp.Children.Add($cb)
      $checks += $cb
    }
    $gb.Content = $sp
    $null = $pnl.Children.Add($gb)
  }
  # 回显 project.json 已保存的勾选
  $existing = @()
  try {
    $prev = Get-Content $projectFile -Raw -Encoding UTF8 | ConvertFrom-Json
    if ($prev -and $prev.PSObject.Properties['capabilities']) {
      $pp = $prev.capabilities.PSObject.Properties[$Platform]
      if ($pp -and $pp.Value) { $existing = @($pp.Value | ForEach-Object { ([string]$_).Trim() } | Where-Object { $_ }) }
    }
  } catch { }
  foreach ($cb in $checks) {
    if ($existing -contains [string]$cb.Tag) { $cb.IsChecked = $true }
  }
  $minPanel = $w2.FindName('PnlMinVersion')
  $btnRaise = $w2.FindName('BtnRaise')
  if ($Platform -eq 'win10') {
    Update-NovsCapsMinVersionControls -Window $w2 -Names @($existing) -CurrentMinVersion (Get-NovsCurrentWin10MinVersion) -AllowInsiderDowngrade:(Get-NovsWin10InsiderDowngradeSetting)
    Update-NovsCapsAvailability -Checks $checks -TipMap $tipMap -CurrentMinVersion (Get-NovsCurrentWin10MinVersion) -AllowInsider:(Get-NovsWin10InsiderDowngradeSetting) -Window $w2
  }
  else {
    $minPanel.Visibility = [System.Windows.Visibility]::Collapsed
    $btnRaise.Visibility = [System.Windows.Visibility]::Collapsed
  }
  return [pscustomobject]@{
    Window = $w2; Checks = $checks; TipMap = $tipMap
    TxtMinVersion = $w2.FindName('TxtMinVersion'); BtnRaise = $btnRaise; MinPanel = $minPanel
  }
}

function Show-NovsCapabilitiesWindow {
  # 显示权限管理二级窗口（模态；事件处理器与本函数同作用域，模态期间局部变量可用）
  param([Parameter(Mandatory = $true)][string]$Platform)
  $built = New-NovsCapabilitiesWindow -Platform $Platform
  $w2 = $built.Window
  $checks = $built.Checks
  $tipMap = $built.TipMap
  $btnRaise = $built.BtnRaise
  $w2.Owner = $win
  if ($Platform -eq 'win10') {
    # 勾选变化时实时刷新底部最低版本提示与“提升最低版本”按钮状态
    foreach ($cb in $checks) {
      $cb.Add_Checked({
          try {
            $selNow = @($checks | Where-Object { $_.IsChecked -eq $true } | ForEach-Object { [string]$_.Tag })
            Update-NovsCapsMinVersionControls -Window $w2 -Names $selNow -CurrentMinVersion (Get-NovsCurrentWin10MinVersion) -AllowInsiderDowngrade:(Get-NovsWin10InsiderDowngradeSetting)
            Update-NovsCapsAvailability -Checks $checks -TipMap $tipMap -CurrentMinVersion (Get-NovsCurrentWin10MinVersion) -AllowInsider:(Get-NovsWin10InsiderDowngradeSetting) -Window $w2
          } catch { }
        })
      $cb.Add_Unchecked({
          try {
            $selNow = @($checks | Where-Object { $_.IsChecked -eq $true } | ForEach-Object { [string]$_.Tag })
            Update-NovsCapsMinVersionControls -Window $w2 -Names $selNow -CurrentMinVersion (Get-NovsCurrentWin10MinVersion) -AllowInsiderDowngrade:(Get-NovsWin10InsiderDowngradeSetting)
            Update-NovsCapsAvailability -Checks $checks -TipMap $tipMap -CurrentMinVersion (Get-NovsCurrentWin10MinVersion) -AllowInsider:(Get-NovsWin10InsiderDowngradeSetting) -Window $w2
          } catch { }
        })
    }
    $btnRaise.Add_Click({
        try {
          $selected = @($checks | Where-Object { $_.IsChecked -eq $true } | ForEach-Object { [string]$_.Tag })
          $cur = Get-NovsCurrentWin10MinVersion
          $ana = Get-NovsWin10MinVersionAnalysis -Names $selected -CurrentMinVersion $cur -AllowInsiderDowngrade:(Get-NovsWin10InsiderDowngradeSetting)
          if (-not $ana.NeedsRaise) {
            $null = $sync.Log.Add('权限管理：“提升最低版本”无需执行——当前 MinVersion=' + $cur + ' 已满足所选能力（要求最低 ' + $ana.RequiredMinVersion + '）。')
            Update-NovsCapsMinVersionControls -Window $w2 -Names $selected -CurrentMinVersion $cur -AllowInsiderDowngrade:(Get-NovsWin10InsiderDowngradeSetting)
            Update-NovsCapsAvailability -Checks $checks -TipMap $tipMap -CurrentMinVersion $cur -AllowInsider:(Get-NovsWin10InsiderDowngradeSetting) -Window $w2
            return
          }
          $saved = Set-NovsProjectWin10MinVersion -MinVersion $ana.RequiredMinVersion
          Save-NovsCapabilities -Platform 'win10' -Names $selected
          $null = $sync.Log.Add('权限管理：已把 Windows 10 最低版本提升到 ' + $saved + '，并把 ' + $selected.Count + ' 项能力写入 project.json；重新点 ① 生成清单或 ④ 打包后生效。')
          $TxtWin10MinVersion.Text = $saved
          Update-NovsCapsMinVersionControls -Window $w2 -Names $selected -CurrentMinVersion $saved -AllowInsiderDowngrade:(Get-NovsWin10InsiderDowngradeSetting)
          Update-NovsCapsAvailability -Checks $checks -TipMap $tipMap -CurrentMinVersion $saved -AllowInsider:(Get-NovsWin10InsiderDowngradeSetting) -Window $w2
          Update-Win10MinHint
        }
        catch {
          $null = $sync.Log.Add('权限管理提升最低版本失败：' + $_.Exception.Message)
        }
      })
  }
  $w2.FindName('BtnSave').Add_Click({
      $needRaise = $false
      try {
        $selected = @($checks | Where-Object { $_.IsChecked -eq $true } | ForEach-Object { [string]$_.Tag })
        Save-NovsCapabilities -Platform $Platform -Names $selected
        $msg = '权限管理：已写入 project.json 的 capabilities.' + $Platform + '（' + $selected.Count + ' 项'
        if ($selected.Count -gt 0) { $msg += '：' + ($selected -join ',') }
        if ($Platform -eq 'win10') {
          $cur = Get-NovsCurrentWin10MinVersion
          $ana = Get-NovsWin10MinVersionAnalysis -Names $selected -CurrentMinVersion $cur -AllowInsiderDowngrade:(Get-NovsWin10InsiderDowngradeSetting)
          Update-NovsCapsMinVersionControls -Window $w2 -Names $selected -CurrentMinVersion $cur -AllowInsiderDowngrade:(Get-NovsWin10InsiderDowngradeSetting)
          if ($ana.NeedsRaise) {
            $needRaise = $true
            if ($ana.AllowInsiderDowngrade) {
              $msg += '；已启用 Insider Preview 开发（解锁新版本功能集）：当前 MinVersion=' + $cur + ' 低于所选能力文档最低版本 ' + $ana.RequiredMinVersion + '（仅开发测试；正式发布前请点“提升最低版本”或传 -MinVersion ' + $ana.RequiredMinVersion + '）'
            }
            else {
              $msg += '；注意：所选能力要求最低 Windows 10 ' + $ana.RequiredMinVersion + '，当前 MinVersion=' + $cur + '，请点“提升最低版本”或重新打包时传 -MinVersion ' + $ana.RequiredMinVersion
            }
          }
          else {
            Update-Win10MinHint
          }
        }
        $msg += '）；重新点 ① 生成清单或 ④ 打包后生效。'
        $null = $sync.Log.Add($msg)
      }
      catch {
        $null = $sync.Log.Add('权限管理保存失败：' + $_.Exception.Message)
      }
      if (-not $needRaise) {
        try { $null = $w2.Close() } catch { }
      }
    })
  $w2.FindName('BtnClear').Add_Click({
      foreach ($cb in $checks) { $cb.IsChecked = $false }
      try { Update-NovsCapsAvailability -Checks $checks -TipMap $tipMap -CurrentMinVersion (Get-NovsCurrentWin10MinVersion) -AllowInsider:(Get-NovsWin10InsiderDowngradeSetting) -Window $w2 } catch { }
    })
  $w2.FindName('BtnClose').Add_Click({
      try { $null = $w2.Close() } catch { }
    })
  $null = $w2.ShowDialog()
}

function New-NovsIconSourceWindow {
  # 构建“生成图标 · 选择图片来源”窗口（不显示；SelfTest 与 Show 共用）：
  #   RbGenerate = 本程序生成默认图标；RbCustom = 用我自己的图片（选一张图，自动裁方形生成全部尺寸）；
  #   RbKeep = 保留 images 下已有同名图标不裁剪，只补缺失尺寸（make-icons.ps1 -KeepExisting，导入 VS 工程后推荐）。
  [xml]$ix = @"
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="生成图标 · 选择图片来源" Height="340" Width="640"
        WindowStartupLocation="CenterOwner" Background="#1B202B"
        FontFamily="Microsoft YaHei UI" FontSize="13" UseLayoutRounding="True">
  <Grid Margin="16">
    <Grid.RowDefinitions>
      <RowDefinition Height="Auto"/><RowDefinition Height="Auto"/><RowDefinition Height="Auto"/><RowDefinition Height="Auto"/><RowDefinition Height="*"/>
    </Grid.RowDefinitions>
    <TextBlock Grid.Row="0" Foreground="#D7DEEA" TextWrapping="Wrap"
               Text="生成图标（全平台资源并集：30/44/50/150 方形图标 + 620×300 启动屏）——请选择图片来源："/>
    <RadioButton x:Name="RbGenerate" Grid.Row="1" Margin="0,12,0,0" Foreground="#D7DEEA" IsChecked="True"
                 Content="由本程序生成默认图标（JS 圆角图标 + 620×300 启动屏）"/>
    <RadioButton x:Name="RbCustom" Grid.Row="2" Margin="0,8,0,0" Foreground="#D7DEEA"
                 Content="用我自己的图片生成（选一张图片 → 居中裁方形并缩放生成全部尺寸）"/>
    <RadioButton x:Name="RbKeep" Grid.Row="3" Margin="0,8,0,0" Foreground="#D7DEEA"
                 Content="保留 images 下已有图标，只补缺失的尺寸（导入 VS 工程后推荐，不裁剪覆盖）"/>
    <StackPanel Grid.Row="3" Orientation="Horizontal" Margin="22,8,0,0">
      <TextBox x:Name="TxtIconPath" Width="400" Height="26" IsEnabled="False" VerticalAlignment="Center"/>
      <Button x:Name="BtnIconBrowse" Content="浏览…" Width="76" Height="26" Margin="8,0,0,0"/>
      <Button x:Name="BtnIconOk" Content="确定并生成" Width="100" Height="26" Margin="8,0,0,0"/>
      <Button x:Name="BtnIconCancel" Content="取消" Width="70" Height="26" Margin="8,0,0,0"/>
    </StackPanel>
    <TextBlock x:Name="TxtIconHint" Grid.Row="4" Foreground="#8A97B5" Margin="0,12,0,0" TextWrapping="Wrap"
               Text="支持 PNG / JPG / BMP。自有图片：居中裁成方形 → Square44x44Logo / Square150x150Logo / Square30x30Logo / Logo / SmallLogo / StoreLogo；启动屏 620×300 按比例居中适配（背景色 #1f2430，CUI 可用 -Background 改）。也可以把自己的同名 PNG 放进一个目录，用 tools\make-icons.ps1 -SourceDir 批量替换。"/>
  </Grid>
</Window>
"@
  $rd = New-Object System.Xml.XmlNodeReader($ix)
  $w = [System.Windows.Markup.XamlReader]::Load($rd)
  return [pscustomobject]@{
    Window = $w
    RbGenerate = $w.FindName('RbGenerate'); RbCustom = $w.FindName('RbCustom'); RbKeep = $w.FindName('RbKeep')
    TxtIconPath = $w.FindName('TxtIconPath'); BtnIconBrowse = $w.FindName('BtnIconBrowse')
    BtnIconOk = $w.FindName('BtnIconOk'); BtnIconCancel = $w.FindName('BtnIconCancel')
    TxtIconHint = $w.FindName('TxtIconHint')
  }
}

function Show-NovsIconSourceWindow {
  # 显示“生成图标 · 选择图片来源”模态窗口；返回 $null（取消）或 @{ Mode='generate'|'custom'; Image=<路径> }
  $b = New-NovsIconSourceWindow
  $w = $b.Window
  $w.Owner = $win
  $w.Tag = $null
  $b.RbCustom.Add_Checked({ try { $b.TxtIconPath.IsEnabled = $true } catch { } })
  $b.RbGenerate.Add_Checked({ try { $b.TxtIconPath.IsEnabled = $false } catch { } })
  $b.RbKeep.Add_Checked({ try { $b.TxtIconPath.IsEnabled = $false } catch { } })
  $b.BtnIconBrowse.Add_Click({
      try {
        $dlg = New-Object Microsoft.Win32.OpenFileDialog
        $dlg.Title = '选择图标图片'
        $dlg.Filter = '图片文件|*.png;*.jpg;*.jpeg;*.bmp|所有文件|*.*'
        if ($dlg.ShowDialog($w) -eq $true) {
          $b.TxtIconPath.Text = $dlg.FileName
          $b.RbCustom.IsChecked = $true
        }
      } catch { }
    })
  $b.BtnIconOk.Add_Click({
      try {
        if ([bool]$b.RbCustom.IsChecked) {
          $p = $b.TxtIconPath.Text.Trim()
          if (-not $p) { $b.TxtIconHint.Text = '⚠ 请先点“浏览…”选择一张图片（PNG / JPG / BMP）。'; return }
          if (-not (Test-Path -LiteralPath $p)) { $b.TxtIconHint.Text = '⚠ 找不到图片：' + $p; return }
          $w.Tag = @{ Mode = 'custom'; Image = (Resolve-Path -LiteralPath $p).Path }
        }
        elseif ([bool]$b.RbKeep.IsChecked) { $w.Tag = @{ Mode = 'keep' } }
        else { $w.Tag = @{ Mode = 'generate' } }
        $w.DialogResult = $true
      } catch { }
    })
  $b.BtnIconCancel.Add_Click({ try { $w.DialogResult = $false } catch { } })
  $null = $w.ShowDialog()
  if ($w.Tag) { return $w.Tag }
  return $null
}
function Invoke-Tool([string]$title, [string]$script, [hashtable]$argsH) {
  if ($sync.Jobs.Count -gt 0) {
    $null = $sync.Log.Add('>> 已有任务在执行，请等它结束')
    return
  }
  $null = $sync.Log.Add('')
  $null = $sync.Log.Add('===== ' + $title + ' =====')
  $rs = [runspacefactory]::CreateRunspace()
  $rs.Open()
  $ps = [powershell]::Create()
  $ps.Runspace = $rs
  $null = $ps.AddScript({
      param($scriptPath, $a, $log)
      try {
        & $scriptPath @a *>&1 | ForEach-Object { $null = $log.Add([string]$_) }
        $null = $log.Add('（完成）')
      }
      catch { $null = $log.Add('错误：' + $_.Exception.Message) }
    })
  $null = $ps.AddArgument($script)
  $null = $ps.AddArgument($argsH)
  $null = $ps.AddArgument($sync.Log)
  $null = $ps.BeginInvoke()
  $null = $sync.Jobs.Add(@{ Ps = $ps; Rs = $rs })
}

$CmbPlatform.Add_SelectionChanged({ Update-AssetHint; Update-WinJSOptionState; Update-Win10MinOptionState })
$TxtWin10MinVersion.Add_TextChanged({ try { Update-Win10MinHint } catch { } })
$ChkInsiderDowngrade.Add_Click({ try { Update-Win10MinHint } catch { } })

$BtnManifest.Add_Click({
    try { $null = Sync-FromUi } catch { $null = $sync.Log.Add('参数有误：' + $_.Exception.Message); return }
    Invoke-Tool '生成清单（按目标平台）' (Join-Path $root 'new-manifest.ps1') @{}
  })
$BtnIcons.Add_Click({
    $src = Show-NovsIconSourceWindow
    if (-not $src) { return }
    if ($src.Mode -eq 'custom') {
      Invoke-Tool ('生成图标（自有图片：' + (Split-Path $src.Image -Leaf) + '）') (Join-Path $root 'make-icons.ps1') @{ SourceImage = $src.Image }
    }
    elseif ($src.Mode -eq 'keep') {
      Invoke-Tool '生成图标（保留 images 下已有图标，只补缺失尺寸）' (Join-Path $root 'make-icons.ps1') @{ KeepExisting = $true }
    }
    else {
      Invoke-Tool '生成图标（本程序生成默认图标）' (Join-Path $root 'make-icons.ps1') @{}
    }
  })
$BtnRegister.Add_Click({
    $null = Sync-FromUi
    Invoke-Tool '注册并启动（loose register）' (Join-Path $root 'register.ps1') @{ Launch = $true }
  })
$BtnPack.Add_Click({
    $p = Sync-FromUi
    # 所有平台统一走 build-signed.ps1（纯 PowerShell pack.ps1 classic + signtool 签名 + 包内自检），输出 dist\<平台>\
    $argsH = @{ Platform = $p.platform }
    if ($p.platform -eq 'win10' -and $p.PSObject.Properties['win10MinVersion'] -and $p.win10MinVersion) {
      $argsH.MinVersion = [string]$p.win10MinVersion
    }
    $tsArgs = Get-TimestampArgs
    foreach ($k in @($tsArgs.Keys)) { $argsH[$k] = $tsArgs[$k] }
    Invoke-Tool '打包 .appx（全平台统一：纯 PowerShell 打包 + 签名 + 自校验）' (Join-Path $root 'build-signed.ps1') $argsH
  })
$BtnSign.Add_Click({
    $p = Sync-FromUi
    $outDir = Get-NovsDistDir -Platform $p.platform
    $argsH = @{ Trust = $true; Install = $true; Out = $outDir }
    $tsArgs = Get-TimestampArgs
    foreach ($k in @($tsArgs.Keys)) { $argsH[$k] = $tsArgs[$k] }
    Invoke-Tool '签名并安装（证书 + TrustedPeople）' (Join-Path $root 'sign.ps1') $argsH
  })
$BtnUninstall.Add_Click({
    Invoke-Tool '卸载应用' (Join-Path $root 'uninstall.ps1') @{}
  })
$BtnStatus.Add_Click({
    $p = Sync-FromUi
    if ($sync.Jobs.Count -gt 0) { return }
    $null = $sync.Log.Add('')
    $null = $sync.Log.Add('===== 当前状态 =====')
    $rs = [runspacefactory]::CreateRunspace()
    $rs.Open()
    $ps = [powershell]::Create()
    $ps.Runspace = $rs
    $null = $ps.AddScript({
        param($name, $log)
        $pkg = Get-AppxPackage -Name $name -ErrorAction SilentlyContinue
        if ($pkg) {
          $null = $log.Add(('已注册    ：{0}' -f $pkg.PackageFullName))
          $null = $log.Add(('签名类型  ：{0}' -f $pkg.SignatureKind))
          $null = $log.Add(('安装位置  ：{0}' -f $pkg.InstallLocation))
          $null = $log.Add(('状态      ：{0}' -f $pkg.Status))
        }
        else { $null = $log.Add('未注册（点“③ 注册并启动”）') }
        $null = $log.Add('（完成）')
      })
    $null = $ps.AddArgument($p.name)
    $null = $ps.AddArgument($sync.Log)
    $null = $ps.BeginInvoke()
    $null = $sync.Jobs.Add(@{ Ps = $ps; Rs = $rs })
  })

# 8.x 兼容性静态检查（win8 / win8rp / win81 宿主行为需真机验证，本检查拦住代码层面的不兼容）
$BtnCompat.Add_Click({
    $ci = $CmbCompatLevel.SelectedIndex
    $p0 = [string]$CmbPlatform.SelectedValue
    $mb = 9200; if ($p0 -eq 'win8rp') { $mb = 8400 } elseif ($p0 -eq 'win81') { $mb = 9600 } elseif ($p0 -eq 'win10') {
      $mb = 10240
      $pjNow = $null
      try { $pjNow = Get-Content $projectFile -Raw -Encoding UTF8 | ConvertFrom-Json } catch { }
      if ($pjNow -and $pjNow.PSObject.Properties['win10MinVersion'] -and $pjNow.win10MinVersion) {
        $parts = ([string]$pjNow.win10MinVersion).Split('.')
        if ($parts.Count -ge 3) { $mb = [int]$parts[2] }
      }
    }
    $a = @{ Src = (Join-Path $root '..\src'); MinBuild = $mb }
    $mode = if ($ci -eq 2) { '（全部规则，最严）' } else { '（目标最低构建 ' + $mb + '）' }
    if ($ci -eq 2) { $a.MinBuild = 0 }
    if ($ci -eq 1) { return }   # “不检查”时手动检查无意义
    Invoke-Tool ('兼容检查（静态扫描' + $mode + '）') (Join-Path $root 'check-80compat.ps1') $a
  })

# 权限管理（应用能力声明）：模态二级窗口，按平台代次过滤能力目录，写入 project.json
$BtnCaps.Add_Click({
    try {
      $null = Sync-FromUi
      Show-NovsCapabilitiesWindow -Platform ([string]$CmbPlatform.SelectedValue)
      Update-Win10MinOptionState
    }
    catch {
      $null = $sync.Log.Add('权限管理窗口打开失败：' + $_.Exception.Message)
    }
  })

# Win10 版本对照：把版本号 ↔ 发行版、当前配置、本机 OS 打到日志面板（CUI 同款：tools\win10-versions.ps1）
$BtnVersions.Add_Click({
    try {
      $null = $sync.Log.Add('')
      $null = $sync.Log.Add('===== Windows 10 / 11 版本对照（MinVersion ↔ 发行版）=====')
      foreach ($r in @(Get-NovsWin10ReleaseTable)) {
        $null = $sync.Log.Add(('  {0}  →  {1}' -f $r.Version, (Get-NovsWin10VersionLabel -Version $r.Version)))
      }
      $null = $sync.Log.Add(('  默认 MinVersion={0}；MaxVersionTested={1}；Insider Preview 开发：下限={2}（最早 Technical Preview）/ 上限={3}（Windows 11 24H2）' -f (Get-NovsWin10DefaultMinVersion), (Get-NovsWin10MaxVersionTested), (Get-NovsWin10InsiderMinVersion), (Get-NovsWin10InsiderMaxVersionTested)))
      $hostOs = Get-NovsWin10HostOsInfo
      $null = $sync.Log.Add(('  本机 OS：{0}（{1}）' -f $hostOs.Version, $hostOs.Caption))
      $cur = $TxtWin10MinVersion.Text.Trim()
      if ($cur) {
        $lbl = ''
        try { $lbl = Get-NovsWin10VersionLabel -Version $cur } catch { }
        $null = $sync.Log.Add(('  当前界面 MinVersion：{0}（{1}）' -f $cur, $(if ($lbl) { $lbl } else { '—' })))
      }
      $null = $sync.Log.Add('  提示：10240=1507 / 10586=1511 / 14393=1607 / 15063=1703 / 16299=1709 / 17134=1803 / 17763=1809 / 18362=1903 / 18363=1909 / 19041=2004 / 19042=20H2 / 19043=21H1 / 19044=21H2 / 19045=22H2 / 22000=Win11 21H2 / 22621=Win11 22H2 / 22631=Win11 23H2 / 26100=Win11 24H2')
      $null = $sync.Log.Add('  CUI 同款：powershell -File tools\win10-versions.ps1 [-Capability 名,名] [-Json]')
    } catch { $null = $sync.Log.Add('版本对照输出失败：' + $_.Exception.Message) }
  })

# 导入 VS 工程（import_vs.ps1 -ToToolchain -CopySources）：文件对话框 → 确认 → 后台执行 → 完成后回填界面参数
$BtnImport.Add_Click({
    try {
      $dlg = New-Object Microsoft.Win32.OpenFileDialog
      $dlg.Title = '选择 Visual Studio 工程的 package.appxmanifest'
      $dlg.Filter = 'VS 清单 (package.appxmanifest)|package.appxmanifest|所有文件 (*.*)|*.*'
      if ($dlg.ShowDialog() -ne $true) { return }
      $vsProjDir = Split-Path $dlg.FileName -Parent
      if (-not (Get-ImportConfirmOff)) {
        $c = New-NovsImportConfirmWindow -VsProjectDir $vsProjDir
        $c.Window.Owner = $win
        $script:ImportConfirmed = $false
        $c.BtnOk.Add_Click({
            try {
              $script:ImportConfirmed = $true
              if ($c.ChkNoAsk.IsChecked -eq $true) { Set-ImportConfirmOff $true }
            } catch { }
            try { $c.Window.Close() } catch { }
          })
        $c.BtnCancel.Add_Click({ try { $c.Window.Close() } catch { } })
        $null = $c.Window.ShowDialog()
        if (-not $script:ImportConfirmed) { return }
      }
      $null = Sync-FromUi
      $sync.NeedProjectReload = $true
      Invoke-Tool '导入 VS 工程（-ToToolchain -CopySources）' (Join-Path $root 'import_vs.ps1') @{ ProjectDir = $vsProjDir; ToToolchain = $true; CopySources = $true }
    }
    catch {
      $null = $sync.Log.Add('导入 VS 工程失败：' + $_.Exception.Message)
    }
  })

# 初始值
$TxtName.Text = [string]$proj.name
$TxtPublisher.Text = [string]$proj.publisher
$TxtVersion.Text = [string]$proj.version
$TxtDisplayName.Text = [string]$proj.displayName
$TxtPubDisplayName.Text = $(if ($proj.PSObject.Properties['publisherDisplayName'] -and $proj.publisherDisplayName) { [string]$proj.publisherDisplayName } else { 'Local Developer' })
$clInit = ''; if ($proj.PSObject.Properties['compatLevel']) { $clInit = [string]$proj.compatLevel }
$CmbCompatLevel.SelectedIndex = [array]::IndexOf(@('', 'ie10', 'ie11', 'edge', 'off'), $clInit)
if ($CmbCompatLevel.SelectedIndex -lt 0) { $CmbCompatLevel.SelectedIndex = 0 }
if ($proj.PSObject.Properties['win10MinVersion'] -and $proj.win10MinVersion) {
  $TxtWin10MinVersion.Text = [string]$proj.win10MinVersion
}
else {
  $TxtWin10MinVersion.Text = Get-NovsWin10DefaultMinVersion
}
if ($proj.PSObject.Properties['win10InsiderDowngrade'] -and $proj.win10InsiderDowngrade) {
  $ChkInsiderDowngrade.IsChecked = $true
}
$CmbPlatform.SelectedValue = [string]$proj.platform
Update-AssetHint
Update-WinJSOptionState
Update-Win10MinOptionState
if ([bool]$Platforms[[string]$proj.platform].SupportsWinJS) {
  $ChkWinJS.IsChecked = [bool]$proj.useWinJS
}
$ChkTimestamp.IsChecked = $false
$TxtTimestampServer.Text = 'http://timestamp.digicert.com'
$null = $sync.Log.Add('工具链控制台就绪。目标平台：' + $Platforms[[string]$proj.platform].Label)

if ($SelfTest) {
  $capsBuilt = New-NovsCapabilitiesWindow -Platform 'win10'
  $capsCount = $capsBuilt.Checks.Count
  $capsWin2 = New-NovsCapabilitiesWindow -Platform 'win8'
  $capsCount8 = $capsWin2.Checks.Count
  if (-not $capsBuilt.BtnRaise -or -not $capsBuilt.TxtMinVersion) { throw '权限管理窗口缺少最低版本提示/提升控件' }
  if (-not $ChkInsiderDowngrade -or -not $TxtInsiderHint -or -not $BtnVersions) { throw '主界面缺少 Insider Preview 开发（解锁新版本功能集）选项 / 版本对照控件' }
  if (-not $BtnImport) { throw '主界面缺少「导入 VS 工程」按钮' }
  if (-not $CmbCompatLevel) { throw '主界面缺少兼容级别选择器' }
  if ($sync.NeedProjectReload -ne $false) { throw '导入回填标记未初始化' }
  $icw = New-NovsImportConfirmWindow -VsProjectDir 'D:\Fake\MyApp'
  if (-not $icw.BtnOk -or -not $icw.BtnCancel -or -not $icw.ChkNoAsk) { throw '导入确认窗口缺少控件' }
  Write-Host ('导入确认窗口自检：消息=' + ($icw.Window.FindName('TxtMsg').Text.Length) + ' 字符；下次不再提示复选框=' + [bool]$icw.ChkNoAsk.IsChecked)
  $lbl1703 = Get-NovsWin10VersionLabel -Version '10.0.15063.0'
  $lbl166 = Get-NovsWin10VersionLabel -Version '10.0.10166.0'
  Write-Host ('GUI 自检通过：XAML 解析、控件绑定、平台档案加载正常。')
  Write-Host ('权限管理面板自检通过：二级窗口 XAML 解析正常，能力目录 win10 可见 ' + $capsCount + ' 项 / win8 可见 ' + $capsCount8 + ' 项；最低版本提示=' + $capsBuilt.TxtMinVersion.Text)
  Write-Host ('Win10 最低版本主界面自检：当前值=' + $TxtWin10MinVersion.Text + '；提示=' + $TxtWin10MinHint.Text)
  Write-Host ('Insider Preview 开发（解锁新版本功能集）自检：复选框存在；当前勾选=' + [bool]$ChkInsiderDowngrade.IsChecked + '；提示=' + $TxtInsiderHint.Text)
  Write-Host ('Win10 版本提示自检：10.0.15063.0 → ' + $lbl1703 + '；10.0.10166.0 → ' + $lbl166 + '；版本对照按钮=' + [bool]$BtnVersions)
  $iconW = New-NovsIconSourceWindow
  if (-not $iconW.RbGenerate -or -not $iconW.RbCustom -or -not $iconW.RbKeep -or -not $iconW.TxtIconPath -or -not $iconW.BtnIconOk) { throw '生成图标来源选择窗口缺少控件' }
  Write-Host ('生成图标来源选择窗口自检：本程序生成 / 自有图片 / 保留现有只补缺失 三个选项与路径/浏览/确定控件齐全；默认选项=本程序生成')
  # ⑤ 签名并安装的输出目录必须是项目根 dist\<平台>（不能是 tools\dist\<平台>，否则 sign.ps1 会报路径不存在）
  $projRootForSign = Split-Path $root -Parent
  foreach ($pf in @('win10', 'win81', 'win8', 'win8rp')) {
    $signOut = Get-NovsDistDir -Platform $pf
    $expectOut = Join-Path (Join-Path $projRootForSign 'dist') $pf
    if ($signOut -ne $expectOut) { throw ('签名并安装输出目录错误：{0}（应为 {1}）' -f $signOut, $expectOut) }
  }
  $signOutNow = Get-NovsDistDir -Platform ([string]$proj.platform)
  Write-Host ('签名并安装输出目录自检：' + $signOutNow + '（存在=' + (Test-Path -LiteralPath $signOutNow) + '；四平台均指向项目根 dist\<平台>）')
  $capsDisabled = @($capsBuilt.Checks | Where-Object { $_.IsEnabled -eq $false })
  Write-Host ('能力置灰自检：当前 MinVersion=' + (Get-NovsCurrentWin10MinVersion) + ' 下置灰（不可用）' + $capsDisabled.Count + ' 项；例如 ' + ((@($capsDisabled | Select-Object -First 3 | ForEach-Object { [string]$_.Tag })) -join ', '))
  $availTb = $capsBuilt.Window.FindName('TxtAvail')
  Write-Host ('汇总条 TxtAvail：' + $(if ($availTb) { $availTb.Text } else { '(缺失)' }))
  if ($capsDisabled.Count -gt 0) { Write-Host ('置灰项示例文字：' + [string]$capsDisabled[0].Content) }
  return
}

# 全局异常拦截网：任何界面线程异常都记入日志面板，绝不让进程退出
if (-not [System.Windows.Application]::Current) { $null = New-Object System.Windows.Application }
# 关键：默认 ShutdownMode=OnLastWindowClosed 会在第一个模态对话框关闭时触发 Application 关闭
# （主窗口未计入 Application.Windows），导致第二次 ShowDialog 立即返回、主窗口被禁用即“卡死”。
# 设 OnExplicitShutdown，由我们自己的主窗口关闭来结束进程。
[System.Windows.Application]::Current.ShutdownMode = [System.Windows.ShutdownMode]::OnExplicitShutdown
[System.Windows.Application]::Current.add_DispatcherUnhandledException({
    param($s, $e)
    try { $null = $sync.Log.Add('界面异常（已拦截，进程继续）：' + $e.Exception.Message) } catch { }
    $e.Handled = $true
  })

$timer = New-Object System.Windows.Threading.DispatcherTimer
$timer.Interval = [TimeSpan]::FromMilliseconds(250)
$timer.Add_Tick({
    # 日志追加：只有在本 tick 真有新日志、且追加前视图停在底部时才自动滚到底；
    # 空闲 tick 不再调 ScrollToEnd（否则用户往上翻看历史时每 250ms 被拉回底部）。
    if ($sync.Log.Count -gt 0) {
      $atBottom = $true
      try {
        $svLog = $null
        if ($TxtLog.Template) { $svLog = $TxtLog.Template.FindName('PART_ContentHost', $TxtLog) }
        if ($svLog -and ($svLog -is [System.Windows.Controls.ScrollViewer])) {
          $atBottom = ($svLog.VerticalOffset -ge ([Math]::Max(0, ($svLog.ScrollableHeight - 2))))
        }
      } catch { $atBottom = $true }
      while ($sync.Log.Count -gt 0) {
        $line = $sync.Log[0]
        $sync.Log.RemoveAt(0)
        $null = $TxtLog.AppendText($line + "`r`n")   # AppendText 返回 TextPointer，必须静默
      }
      if ($atBottom) { try { $TxtLog.ScrollToEnd() } catch { } }
    }
    for ($i = $sync.Jobs.Count - 1; $i -ge 0; $i--) {
      $job = $sync.Jobs[$i]
      if ($job.Ps.InvocationStateInfo.State -eq 'Completed') {
        try { $job.Ps.Dispose() } catch { }
        try { $job.Rs.Close() } catch { }
        $sync.Jobs.RemoveAt($i)
      }
    }
    $idle = ($sync.Jobs.Count -eq 0)
    foreach ($b in $Btns) { $b.IsEnabled = $idle }
    if ($sync.NeedProjectReload -and $idle) {
      $sync.NeedProjectReload = $false
      try { Update-FieldsFromProject } catch { }
    }
  })
$timer.Start()

# 关窗即停表：拆除期间触发 Tick 的脚本块委托也会抛同样的 void 异常
$win.Add_Closed({ try { $timer.Stop() } catch { } })

# 坑：PS 5.1 里 ShowDialog() 返回 Nullable<bool>，用 [void] 强转会报
# “Argument type cannot be System.Void”，必须用 $null = 接住。
try {
  $null = $win.ShowDialog()
}
catch {
  Write-Host ("窗口已退出：{0}" -f $_.Exception.Message)
}
