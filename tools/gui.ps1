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

$root = $PSScriptRoot
. (Join-Path $root 'platforms.ps1')
$projectFile = Join-Path $root 'project.json'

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

$proj = Read-Project

[xml]$xamlDoc = @"
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="JS UWP · 无 VS 工具链控制台" Height="640" Width="860"
        WindowStartupLocation="CenterScreen" Background="#1B202B"
        FontFamily="Microsoft YaHei UI" FontSize="13" UseLayoutRounding="True">
  <Grid Margin="14">
    <Grid.RowDefinitions>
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
      <Grid.RowDefinitions><RowDefinition/><RowDefinition/></Grid.RowDefinitions>
      <TextBlock Text="包名 Identity" Foreground="#9FB0D0" VerticalAlignment="Center"/>
      <TextBox x:Name="TxtName" Grid.Column="1" Height="26" Margin="0,2,10,2"/>
      <TextBlock Text="发布者 Publisher" Grid.Column="2" Foreground="#9FB0D0" VerticalAlignment="Center"/>
      <TextBox x:Name="TxtPublisher" Grid.Column="3" Height="26" Margin="0,2,0,2"/>
      <TextBlock Text="版本 Version" Grid.Row="1" Foreground="#9FB0D0" VerticalAlignment="Center"/>
      <TextBox x:Name="TxtVersion" Grid.Row="1" Grid.Column="1" Height="26" Margin="0,2,10,2"/>
      <TextBlock Text="显示名" Grid.Row="1" Grid.Column="2" Foreground="#9FB0D0" VerticalAlignment="Center"/>
      <TextBox x:Name="TxtDisplayName" Grid.Row="1" Grid.Column="3" Height="26" Margin="0,2,0,2"/>
    </Grid>

    <WrapPanel Grid.Row="2" Margin="0,10,0,0">
      <CheckBox x:Name="ChkWinJS" Content="使用 WinJS 框架依赖" Margin="0,8,14,4"
                VerticalAlignment="Center" Foreground="#9FB0D0"
                ToolTip="勾选后清单声明对应平台官方 WinJS 框架依赖；构建会校验 tools\WinJS\ 官方包并复制到 dist\&lt;平台&gt;\deps\，install.ps1 在目标机缺失/过旧时先装"/>
      <Button x:Name="BtnManifest"  Content="① 生成清单"   Width="120" Height="30" Margin="0,0,8,4"/>
      <Button x:Name="BtnIcons"     Content="② 生成图标"   Width="120" Height="30" Margin="0,0,8,4"/>
      <Button x:Name="BtnRegister"  Content="③ 注册并启动" Width="120" Height="30" Margin="0,0,8,4"/>
      <Button x:Name="BtnPack"      Content="④ 打包 .appx" Width="120" Height="30" Margin="0,0,8,4"/>
      <Button x:Name="BtnSign"      Content="⑤ 签名并安装" Width="120" Height="30" Margin="0,0,8,4"/>
      <Button x:Name="BtnUninstall" Content="卸载"        Width="80"  Height="30" Margin="0,0,8,4"/>
      <Button x:Name="BtnStatus"    Content="刷新状态"     Width="90"  Height="30"/>
      <Button x:Name="BtnCompat"    Content="8.x 兼容检查" Width="110" Height="30"/>
    </WrapPanel>

    <TextBox x:Name="TxtLog" Grid.Row="3" Margin="0,10,0,0" Background="#0D1017" Foreground="#D7DEEA"
             FontFamily="Consolas" FontSize="12" IsReadOnly="True"
             VerticalScrollBarVisibility="Auto" HorizontalScrollBarVisibility="Auto" TextWrapping="NoWrap"/>

    <TextBlock Grid.Row="4" Foreground="#6D7A94" Margin="0,6,0,0" TextWrapping="Wrap"
               Text="清单与图标都是生成物：改参数 → ①② 重新生成 → ③ 日常跑 → ④⑤ 打包分发（全平台统一输出到 dist\&lt;平台&gt;\，WinJS 依赖包随 dist\&lt;平台&gt;\deps\ 携带）。平台差异见 README 第 9 节。"/>
  </Grid>
</Window>
"@

$reader = New-Object System.Xml.XmlNodeReader($xamlDoc)
$win = [System.Windows.Markup.XamlReader]::Load($reader)

$CmbPlatform    = $win.FindName('CmbPlatform')
$ChkWinJS       = $win.FindName('ChkWinJS')
$TxtAssets      = $win.FindName('TxtAssets')
$TxtName        = $win.FindName('TxtName')
$TxtPublisher   = $win.FindName('TxtPublisher')
$TxtVersion     = $win.FindName('TxtVersion')
$TxtDisplayName = $win.FindName('TxtDisplayName')
$TxtLog         = $win.FindName('TxtLog')
$BtnManifest    = $win.FindName('BtnManifest')
$BtnIcons       = $win.FindName('BtnIcons')
$BtnRegister    = $win.FindName('BtnRegister')
$BtnPack        = $win.FindName('BtnPack')
$BtnSign        = $win.FindName('BtnSign')
$BtnUninstall   = $win.FindName('BtnUninstall')
$BtnStatus      = $win.FindName('BtnStatus')
$BtnCompat      = $win.FindName('BtnCompat')
$Btns           = @($BtnManifest, $BtnIcons, $BtnRegister, $BtnPack, $BtnSign, $BtnUninstall, $BtnStatus, $BtnCompat)

$sync = [hashtable]::Synchronized(@{})
$sync.Log  = [System.Collections.ArrayList]::Synchronized((New-Object System.Collections.ArrayList))
$sync.Jobs = [System.Collections.ArrayList]::Synchronized((New-Object System.Collections.ArrayList))

function Sync-FromUi {
  $p = [pscustomobject]@{
    platform = [string]$CmbPlatform.SelectedValue
    name = $TxtName.Text.Trim()
    publisher = $TxtPublisher.Text.Trim()
    version = $TxtVersion.Text.Trim()
    displayName = $TxtDisplayName.Text.Trim()
    publisherDisplayName = 'Local Developer'
    bg = '#1f2430'
    useWinJS = [bool]$ChkWinJS.IsChecked
  }
  Save-Project $p
  return $p
}

function Update-AssetHint {
  $p = [string]$CmbPlatform.SelectedValue
  $t = '清单引用：' + ($Platforms[$p].Assets -join '，')
  if ($Platforms[$p].Note) { $t += "`n说明：" + $Platforms[$p].Note }
  $w = $Platforms[$p].WinJSPackage
  $t += ("`nWinJS 官方包：{0} {1}（勾选依赖时随 dist\{2}\deps\ 携带，install.ps1 按需先装）" -f $w.Name, $w.Version, $p)
  $TxtAssets.Text = $t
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

$CmbPlatform.Add_SelectionChanged({ Update-AssetHint })

$BtnManifest.Add_Click({
    try { $null = Sync-FromUi } catch { $null = $sync.Log.Add('参数有误：' + $_.Exception.Message); return }
    Invoke-Tool '生成清单（按目标平台）' (Join-Path $root 'new-manifest.ps1') @{}
  })
$BtnIcons.Add_Click({
    Invoke-Tool '生成图标（全平台资源并集）' (Join-Path $root 'make-icons.ps1') @{}
  })
$BtnRegister.Add_Click({
    $null = Sync-FromUi
    Invoke-Tool '注册并启动（loose register）' (Join-Path $root 'register.ps1') @{ Launch = $true }
  })
$BtnPack.Add_Click({
    $p = Sync-FromUi
    # 所有平台统一走 build-signed.ps1（纯 PowerShell pack.ps1 classic + signtool 签名 + 包内自检），输出 dist\<平台>\
    Invoke-Tool '打包 .appx（全平台统一：纯 PowerShell 打包 + 签名 + 自校验）' (Join-Path $root 'build-signed.ps1') @{ Platform = $p.platform }
  })
$BtnSign.Add_Click({
    $p = Sync-FromUi
    $outDir = Join-Path $root ("dist\" + $p.platform)
    Invoke-Tool '签名并安装（证书 + TrustedPeople）' (Join-Path $root 'sign.ps1') @{ Trust = $true; Install = $true; Out = $outDir }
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
    Invoke-Tool '8.x 兼容性检查（IE10/IE11 内核静态扫描）' (Join-Path $root 'check-80compat.ps1') @{}
  })

# 初始值
$TxtName.Text = [string]$proj.name
$TxtPublisher.Text = [string]$proj.publisher
$TxtVersion.Text = [string]$proj.version
$TxtDisplayName.Text = [string]$proj.displayName
$CmbPlatform.SelectedValue = [string]$proj.platform
$ChkWinJS.IsChecked = [bool]$proj.useWinJS
Update-AssetHint
$null = $sync.Log.Add('工具链控制台就绪。目标平台：' + $Platforms[[string]$proj.platform].Label)

if ($SelfTest) {
  Write-Host 'GUI 自检通过：XAML 解析、控件绑定、平台档案加载正常。'
  return
}

# 全局异常拦截网：任何界面线程异常都记入日志面板，绝不让进程退出
if (-not [System.Windows.Application]::Current) { $null = New-Object System.Windows.Application }
[System.Windows.Application]::Current.add_DispatcherUnhandledException({
    param($s, $e)
    try { $null = $sync.Log.Add('界面异常（已拦截，进程继续）：' + $e.Exception.Message) } catch { }
    $e.Handled = $true
  })

$timer = New-Object System.Windows.Threading.DispatcherTimer
$timer.Interval = [TimeSpan]::FromMilliseconds(250)
$timer.Add_Tick({
    while ($sync.Log.Count -gt 0) {
      $line = $sync.Log[0]
      $sync.Log.RemoveAt(0)
      $null = $TxtLog.AppendText($line + "`r`n")   # AppendText 返回 TextPointer，必须静默
    }
    if ($TxtLog.Text.Length -gt 0) { $TxtLog.ScrollToEnd() }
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
