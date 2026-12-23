<#
.SYNOPSIS
  在目标机（Windows 8.0 / 8 RP / 8.1 / 10 / 11 通用，管理员 PowerShell，兼容 Win8 自带 PS 3.0）运行：
  一键导出应用部署/激活/崩溃的全部相关日志到桌面 novs-diag.txt，方便发回分析。
.EXAMPLE
  powershell -ExecutionPolicy Bypass -File .\dump-logs.ps1
 #>
param(
  [string]$OutFile = "$env:USERPROFILE\Desktop\novs-diag.txt",
  [string]$Name = 'NoVS.JSUWP.Demo'
)

$ErrorActionPreference = 'Continue'
$out = New-Object System.Collections.ArrayList

function Add-Section([string]$title) {
  $null = $out.Add('')
  $null = $out.Add('==================================================')
  $null = $out.Add('==== ' + $title)
  $null = $out.Add('==================================================')
}
function Add-Events([string]$log, [int]$count) {
  try {
    $ev = Get-WinEvent -LogName $log -MaxEvents $count -ErrorAction Stop
    foreach ($e in $ev) {
      $null = $out.Add(('[{0}] #{1} {2}' -f $e.TimeCreated, $e.Id, $e.LevelDisplayName))
      $msg = $e.Message
      if ($msg) { foreach ($ln in ($msg -split "`n")) { $null = $out.Add('    ' + $ln) } }
      $null = $out.Add('')
    }
  } catch { $null = $out.Add('（无法读取：' + $_.Exception.Message + '）') }
}

Add-Section '系统'
$null = $out.Add('OS: ' + [Environment]::OSVersion.VersionString)
try {
  $os = Get-CimInstance Win32_OperatingSystem -ErrorAction Stop
  $null = $out.Add('Caption: ' + $os.Caption + '  Build: ' + $os.BuildNumber)
} catch {
  try {
    $os = Get-WmiObject Win32_OperatingSystem -ErrorAction Stop
    $null = $out.Add('Caption: ' + $os.Caption + '  Build: ' + $os.BuildNumber)
  } catch { $null = $out.Add('（读取系统版本失败：' + $_.Exception.Message + '）') }
}
$null = $out.Add('PowerShell: ' + $PSVersionTable.PSVersion.ToString())

Add-Section ('包状态（' + $Name + '）')
try {
  $pkgs = @(Get-AppxPackage -Name $Name -ErrorAction SilentlyContinue)
  if ($pkgs.Count -eq 0) { $null = $out.Add('（未找到已安装/已注册的包）') }
  foreach ($p in $pkgs) {
    $null = $out.Add('Name: ' + $p.Name + '  Version: ' + $p.Version)
    $null = $out.Add('FullName: ' + $p.PackageFullName)
    $null = $out.Add('Status: ' + $p.Status + '  InstallLocation: ' + $p.InstallLocation)
  }
} catch { $null = $out.Add('（' + $_.Exception.Message + '）') }

Add-Section ('WinJS 框架包（Microsoft.WinJS*）')
try {
  $wj = @(Get-AppxPackage -Name 'Microsoft.WinJS*' -ErrorAction SilentlyContinue)
  if ($wj.Count -eq 0) {
    $null = $out.Add('（未安装任何 Microsoft.WinJS* 框架包）')
  }
  foreach ($p in $wj) {
    $null = $out.Add(('Name: {0}  Version: {1}  Arch: {2}  Status: {3}' -f $p.Name, $p.Version, $p.Architecture, $p.Status))
    $null = $out.Add(('FullName: {0}' -f $p.PackageFullName))
  }
} catch { $null = $out.Add('（读取 WinJS 框架包失败：' + $_.Exception.Message + '）') }

Add-Section 'TWinUI/Operational（激活）'
Add-Events 'Microsoft-Windows-TWinUI/Operational' 15

Add-Section 'AppXDeploymentServer/Operational（部署）'
Add-Events 'Microsoft-Windows-AppXDeploymentServer/Operational' 15

Add-Section 'AppModel-Runtime/Admin（运行时）'
Add-Events 'Microsoft-Windows-AppModel-Runtime/Admin' 15

Add-Section '应用黑匣子 boot-log.txt（LocalState）'
$foundBootLog = $false
try {
  $pkgsDir = Join-Path $env:LOCALAPPDATA 'Packages'
  Get-ChildItem $pkgsDir -Filter ($Name + '_*') -Directory -ErrorAction SilentlyContinue | ForEach-Object {
    $logFile = Join-Path $_.FullName 'LocalState\boot-log.txt'
    if (Test-Path $logFile) {
      $foundBootLog = $true
      $null = $out.Add('文件：' + $logFile)
      foreach ($ln in (Get-Content -LiteralPath $logFile -Encoding UTF8 -ErrorAction SilentlyContinue)) {
        $null = $out.Add('    ' + $ln)
      }
      $null = $out.Add('')
    }
  }
} catch { $null = $out.Add('（读取 boot-log.txt 失败：' + $_.Exception.Message + '）') }
if (-not $foundBootLog) {
  $null = $out.Add('（未找到 boot-log.txt：应用可能未跑到 devconsole 初始化，或尚未启动过）')
}

Add-Section 'Application 日志中的 WWAHost/崩溃（最近 3 天）'
try {
  Get-WinEvent -FilterHashtable @{ LogName = 'Application'; StartTime = (Get-Date).AddDays(-3) } -ErrorAction Stop |
    Where-Object { $_.Message -match 'WWAHost|NoVS' } | Select-Object -First 10 | ForEach-Object {
      $null = $out.Add(('[{0}] #{1} {2}' -f $_.TimeCreated, $_.Id, $_.ProviderName))
      foreach ($ln in (($_.Message -split "`n") | Select-Object -First 8)) { $null = $out.Add('    ' + $ln) }
      $null = $out.Add('')
    }
} catch { $null = $out.Add('（' + $_.Exception.Message + '）') }

$out | Set-Content -LiteralPath $OutFile -Encoding UTF8
Write-Host ("已导出诊断日志：{0}（把该文件发回即可）" -f $OutFile)
