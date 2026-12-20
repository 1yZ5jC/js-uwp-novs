<#
.SYNOPSIS
  在 Windows 8.0 机器上运行（管理员 PowerShell），一键导出应用部署/激活/崩溃的
  全部相关日志到桌面 8x-diag.txt，方便发回分析。
.EXAMPLE
  powershell -ExecutionPolicy Bypass -File dump-80-logs.ps1
 #>
param([string]$OutFile = "$env:USERPROFILE\Desktop\8x-diag.txt")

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
$os = Get-CimInstance Win32_OperatingSystem
$null = $out.Add('Caption: ' + $os.Caption + '  Build: ' + $os.BuildNumber)

Add-Section '包状态（NoVS.JSUWP.Demo）'
try {
  Get-AppxPackage -Name 'NoVS.JSUWP.Demo' | ForEach-Object {
    $null = $out.Add('Name: ' + $_.Name + '  Version: ' + $_.Version)
    $null = $out.Add('Status: ' + $_.Status + '  InstallLocation: ' + $_.InstallLocation)
  }
} catch { $null = $out.Add('（' + $_.Exception.Message + '）') }

Add-Section 'TWinUI/Operational（激活）'
Add-Events 'Microsoft-Windows-TWinUI/Operational' 15

Add-Section 'AppXDeploymentServer/Operational（部署）'
Add-Events 'Microsoft-Windows-AppXDeploymentServer/Operational' 15

Add-Section 'AppModel-Runtime/Admin（运行时）'
Add-Events 'Microsoft-Windows-AppModel-Runtime/Admin' 15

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
