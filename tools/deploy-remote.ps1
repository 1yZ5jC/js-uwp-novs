<#
.SYNOPSIS
  把指定平台的包部署到远端 Windows 目标机（WinRM），完成安装与启动验证。
  平台与本地构建一致：-Platform win10 | win81 | win8 | win8rp（不传则读 tools\project.json）。
  本地先用统一的 build-signed.ps1 构建出 dist\<平台>\ 下的签名包，再连同 dev.cer、
  install.ps1、dump-logs.ps1 拷到目标机，远程调用通用 install.ps1 安装并启动。
  说明：本脚本未在本环境实测（本机无独立目标机/8.0 系统）；目标机也可直接拷
  dist\<平台>\ 目录后管理员运行 install.ps1，效果相同。

.NOTES
  目标机前置条件：
    1) 启用 PowerShell 远程：Enable-PSRemoting -Force（管理员）
    2) 启用网络级共享（admin$）或调整拷贝方式
    3) 开发者许可证/开发者模式：Win8/8.1 运行 Show-WindowsDeveloperLicenseRegistration；
       Win10+ 开启开发者模式
    4) 若域外机器：Set-Item WSMan:\localhost\Client\TrustedHosts <本机名> -Force
 #>
param(
  [Parameter(Mandatory = $true)][string]$ComputerName,
  [pscredential]$Credential,
  [ValidateSet('win10', 'win81', 'win8', 'win8rp')][string]$Platform,
  [string]$Version,
  [switch]$UseWinJS,
  # 签名时间戳（透传 build-signed.ps1；-Timestamp 用默认公开服务器，-TimestampServer 指定并启用）
  [string]$TimestampServer = '',
  [switch]$Timestamp,
  # 应用能力（权限）声明（透传 build-signed.ps1；不传则读 project.json 的 capabilities.<平台>）
  [string[]]$Capabilities,
  [string]$RemoteDir = 'C:\NoVSDeploy'
)

$ErrorActionPreference = 'Stop'
$root = Split-Path $PSScriptRoot -Parent

# 1) 统一构建（缺省平台读 project.json；产物在 dist\<平台>\；传 -UseWinJS 时一并声明依赖并携带官方包）
$buildArgs = @{}
if ($Platform) { $buildArgs.Platform = $Platform }
if ($Version) { $buildArgs.Version = $Version }
if ($UseWinJS) { $buildArgs.UseWinJS = $true }
if ($Timestamp) { $buildArgs.Timestamp = $true }
if ($TimestampServer) { $buildArgs.TimestampServer = $TimestampServer }
if ($Capabilities) { $buildArgs.Capabilities = $Capabilities }
& (Join-Path $PSScriptRoot 'build-signed.ps1') @buildArgs | Out-Null

$pj = Get-Content (Join-Path $PSScriptRoot 'project.json') -Raw -Encoding UTF8 | ConvertFrom-Json
if (-not $Platform) { $Platform = [string]$pj.platform }
$outDir = Join-Path $root ("dist\" + $Platform)
$appx = Get-ChildItem $outDir -Filter *.appx | Sort-Object LastWriteTime -Descending | Select-Object -First 1
if (-not $appx) { throw ("未找到构建产物：{0}\*.appx" -f $outDir) }

# 2) 拷贝到目标机：包 + dev.cer + install.ps1 + dump-logs.ps1 + deps\（启用 WinJS 时）
$destUnc = '\\{0}\C${1}' -f $ComputerName, ($RemoteDir -replace '^C:', '')
New-Item -ItemType Directory -Force -Path $destUnc | Out-Null
foreach ($srcFile in @($appx.FullName, (Join-Path $outDir 'dev.cer'), (Join-Path $PSScriptRoot 'install.ps1'), (Join-Path $PSScriptRoot 'dump-logs.ps1'))) {
  if (-not (Test-Path $srcFile)) { throw ("缺少部署文件：{0}" -f $srcFile) }
  Copy-Item $srcFile $destUnc -Force
}
$depsSrcDir = Join-Path $outDir 'deps'
if (Test-Path $depsSrcDir) {
  $depsDestUnc = Join-Path $destUnc 'deps'
  New-Item -ItemType Directory -Force -Path $depsDestUnc | Out-Null
  foreach ($depFile in @(Get-ChildItem $depsSrcDir -Filter *.appx -File -ErrorAction SilentlyContinue)) {
    Copy-Item $depFile.FullName $depsDestUnc -Force
  }
  Write-Host ("已拷贝到 {0}：{1}、dev.cer、install.ps1、dump-logs.ps1、deps\*.appx" -f $destUnc, $appx.Name)
} else {
  Write-Host ("已拷贝到 {0}：{1}、dev.cer、install.ps1、dump-logs.ps1" -f $destUnc, $appx.Name)
}

# 3) 远程调用通用 install.ps1（csript/PS3 兼容），再用 AUMID 启动
$ps = @{ ComputerName = $ComputerName }
if ($Credential) { $ps.Credential = $Credential }
Invoke-Command @ps -ScriptBlock {
  param($dir, $appxName)
  & powershell.exe -NoProfile -ExecutionPolicy Bypass -File (Join-Path $dir 'install.ps1') -Package (Join-Path $dir $appxName)
  if ($LASTEXITCODE -ne 0) { throw ("远程 install.ps1 失败，退出码 {0}" -f $LASTEXITCODE) }
  $pkg = Get-AppxPackage -Name 'NoVS.JSUWP.Demo' -ErrorAction SilentlyContinue | Select-Object -First 1
  if ($pkg) {
    $aumid = '{0}!App' -f $pkg.PackageFamilyName
    Start-Process ("shell:AppsFolder\" + $aumid)
    Write-Output ("已启动：{0}" -f $aumid)
  } else {
    Write-Output '安装命令完成，但未查到包，请在目标机手动确认。'
  }
} -ArgumentList $RemoteDir, $appx.Name

Write-Host '完成：应用应在目标机上启动。失败时可在目标机本目录运行 .\dump-logs.ps1 导出 novs-diag.txt。'
