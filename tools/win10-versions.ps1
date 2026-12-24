<#
.SYNOPSIS
  Windows 10 版本提示（CUI）：版本号 ↔ 发行版对照、Win10 能力最低版本要求、本机 OS 与当前配置。
.DESCRIPTION
  纯信息输出脚本（不修改任何文件 / 不联网）。数据来源：tools\capabilities.ps1 的
  Get-NovsWin10ReleaseTable / 能力目录（官方 element-*-capability 最低 OS 版本，2026-12-24 核准）。
  与 GUI 主界面“Win10 最低版本”提示、权限管理面板提示、new-manifest/build-signed 的版本提醒同一来源。
.EXAMPLE
  powershell -File tools\win10-versions.ps1
  powershell -File tools\win10-versions.ps1 -Capability confirmAppClose,gazeInput
  powershell -File tools\win10-versions.ps1 -Json
#>
param(
  # 只看指定能力（能力名，可逗号分隔）；不传输出全部 Win10 能力
  [string[]]$Capability,
  # 输出 JSON（便于脚本/CI 消费）
  [switch]$Json
)

$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'platforms.ps1')
. (Join-Path $PSScriptRoot 'capabilities.ps1')

$proj = $null
$projFile = Join-Path $PSScriptRoot 'project.json'
if (Test-Path $projFile) {
  try { $proj = Get-Content $projFile -Raw -Encoding UTF8 | ConvertFrom-Json } catch { $proj = $null }
}
$curMin = ''
$curDowngrade = $false
if ($proj) {
  if ($proj.PSObject.Properties['win10MinVersion'] -and $proj.win10MinVersion) { $curMin = [string]$proj.win10MinVersion }
  if ($proj.PSObject.Properties['win10InsiderDowngrade'] -and $proj.win10InsiderDowngrade) { $curDowngrade = [bool]$proj.win10InsiderDowngrade }
}

# 能力筛选
$all = @(Get-NovsCapabilitiesForPlatform -Platform 'win10')
$wanted = @()
if ($PSBoundParameters.ContainsKey('Capability') -and $Capability) {
  $wanted = @($Capability | ForEach-Object { $_ -split ',' } | ForEach-Object { $_.Trim() } | Where-Object { $_ })
  foreach ($n in $wanted) {
    if (-not (Get-NovsCapabilityEntry -Name $n)) { throw ("未知能力：'{0}'（可用能力见本脚本不带参数的全量列表）" -f $n) }
  }
  $all = @($all | Where-Object { $wanted -contains $_.Name })
}

$capRows = @()
foreach ($e in $all) {
  $el = Get-NovsCapabilityElement -Platform 'win10' -Capability $e
  $minOs = Get-NovsCapabilityMinOs -Platform 'win10' -Capability $e
  $capRows += [pscustomobject]@{
    Name    = [string]$e.Name
    Element = ('<' + $el + '>')
    MinOs   = $minOs
    Release = (Get-NovsWin10VersionLabel -Version $minOs)
    Title   = [string]$e.DisplayName
    Note    = [string]$e.Note
    Cat     = [string]$e.Cat
  }
}
$relRows = @(Get-NovsWin10ReleaseTable | ForEach-Object {
    $fam = 'Windows 10'
    if ($_.PSObject.Properties['Family'] -and $_.Family) { $fam = [string]$_.Family }
    [pscustomobject]@{ Version = $_.Version; Release = ($fam + ' ' + $_.Release); Alias = $_.Alias }
  })
$hostOs = Get-NovsWin10HostOsInfo

if ($Json) {
  $obj = [pscustomobject]@{
    HostOs          = $hostOs
    CurrentPlatform = $(if ($proj) { [string]$proj.platform } else { '' })
    CurrentMinVersion = $curMin
    InsiderDowngrade  = $curDowngrade
    DefaultMinVersion = (Get-NovsWin10DefaultMinVersion)
    MaxVersionTested  = (Get-NovsWin10MaxVersionTested)
    InsiderMinVersion = (Get-NovsWin10InsiderMinVersion)
    Releases        = @($relRows)
    Capabilities    = @($capRows)
  }
  $obj | ConvertTo-Json -Depth 6
  return
}

Write-Host '== Windows 10 版本提示（CUI）=='
Write-Host ("本机 OS：{0}（{1}）" -f $hostOs.Version, $hostOs.Caption)
$curLabel = if ($curMin) { Get-NovsWin10VersionLabel -Version $curMin } else { '' }
Write-Host ("当前配置：platform={0}；win10MinVersion={1}（{2}）；win10InsiderDowngrade={3}" -f $(if ($proj) { [string]$proj.platform } else { '(无 project.json)' }), $(if ($curMin) { $curMin } else { '未设置（默认 ' + (Get-NovsWin10DefaultMinVersion) + '）' }), $(if ($curLabel) { $curLabel } else { '默认 1507 RTM' }), $curDowngrade)
Write-Host ''
Write-Host '== Windows 10 / Windows 11 发行版 ↔ 版本号对照表 =='
$relRows | Format-Table -AutoSize | Out-String -Width 200 | Write-Host
Write-Host ("说明：MinVersion 默认 {0}（Windows 10 1507），MaxVersionTested={1}（Windows 10 22H2），故默认 MinVersion 只接受 {0}–{1} 之间；启用 Insider Preview 开发后可放宽到 {2}（最早 Technical Preview）–{3}（Windows 11 24H2，22000+ 属 Windows 11 大版本）。" -f (Get-NovsWin10DefaultMinVersion), (Get-NovsWin10MaxVersionTested), (Get-NovsWin10InsiderMinVersion), (Get-NovsWin10InsiderMaxVersionTested))
Write-Host ''
Write-Host ("== Win10 能力最低版本要求（共 {0} 项{1}）==" -f @($capRows).Count, $(if ($wanted.Count -gt 0) { '；筛选：' + ($wanted -join ',') } else { '' }))
$disp = @($capRows | ForEach-Object {
    [pscustomobject]@{ 能力 = $_.Name; 元素 = $_.Element; 最低版本 = $_.MinOs; 发行版 = ($_.Release -replace '^Windows (10|11) 版本 ', ''); 名称 = $_.Title }
  })
$disp | Format-Table -AutoSize | Out-String -Width 240 | Write-Host
$hi = @($capRows | Where-Object { ([version]$_.MinOs).CompareTo([version](Get-NovsWin10DefaultMinVersion)) -gt 0 })
Write-Host ("提示：以上 {0} 项能力需要高于默认 10240 的最低版本（最高要求见上表）；声明后 new-manifest.ps1 / build-signed.ps1 会提醒用 -MinVersion 提升，GUI 可在「权限管理」窗口一键「提升最低版本」。" -f $hi.Count)
Write-Host '      若面向较旧的 Insider Preview 构建（仅开发测试）：可启用“旧版 Insider Preview 降级开发者选项”（-AllowInsiderDowngrade / project.json 的 win10InsiderDowngrade / GUI 勾选），允许 MinVersion 低于 10240 与能力文档最低版本，改为降级开发提醒。'
