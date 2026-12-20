<#
.SYNOPSIS
  纯 PowerShell 打包 + signtool 签名（win81 / win10 目标）。
  打包用 tools\pack.ps1（手写 ZIP，不用 makeappx）；签名用随仓库的双架构 signtool
  （自动按宿主架构选 x64 / x86）。classic 结构的包可被 signtool 识别并签名；
  本机实测 win8 / win81 / win10 的 classic 签名包均可安装并启动。
.EXAMPLE
  powershell -File tools\build-signed.ps1 -Platform win10
  powershell -File tools\build-signed.ps1 -Platform win81 -Version 1.2.0.0
 #>
param(
  [ValidateSet('win10', 'win81')][string]$Platform = 'win10',
  [string]$Version
)

$ErrorActionPreference = 'Stop'
$root = Split-Path $PSScriptRoot -Parent   # 项目根
. (Join-Path $PSScriptRoot 'arch.ps1')     # Get-NovsHostArch / Find-NovsSigntool（x64 / ia32 双架构）
$hostArch = Get-NovsHostArch               # 32 位 PowerShell/ia32 Windows → x86；64 位 → x64
Write-Host ("宿主架构：{0}（打包：纯 PowerShell pack.ps1，不用 makeappx；签名：signtool {0} 版）" -f $hostArch)

# 版本号缺省取 project.json；平台/版本回写 project.json，保持与清单一致
$pjFile = Join-Path $PSScriptRoot 'project.json'
$pj = Get-Content $pjFile -Raw -Encoding UTF8 | ConvertFrom-Json
if (-not $Version) { $Version = [string]$pj.version }
if ($Version -notmatch '^\d+(\.\d+){3}$') { throw "Version 不合法：'$Version'（四段数字，如 1.2.0.0）" }
$pj.platform = $Platform
$pj.version = $Version
$pj | ConvertTo-Json | Set-Content $pjFile -Encoding UTF8

& (Join-Path $root 'tools\new-manifest.ps1') -Platform $Platform -Version $Version | Out-Null

[xml]$m = Get-Content (Join-Path $root 'src\AppxManifest.xml') -Raw -Encoding UTF8
$pkgName = $m.SelectSingleNode('//*[local-name()="Identity"]').Name

$hv = Join-Path $root 'dist'
New-Item -ItemType Directory -Force -Path $hv | Out-Null
$appx = Join-Path $hv ('{0}_{1}_neutral.appx' -f $pkgName, $Version)
if (Test-Path $appx) { Remove-Item $appx -Force }
# 纯 PowerShell 打包（pack.ps1 手写 ZIP；classic 结构 signtool 可识别并签名）
& (Join-Path $PSScriptRoot 'pack.ps1') -Src (Join-Path $root 'src') -Out $hv -ZipStyle classic
if (-not (Test-Path $appx)) { throw 'pack.ps1 未产出包文件' }

$signtool = Find-NovsSigntool -Root $root -Arch $hostArch
if (-not $signtool) { throw ("未找到 {0} 架构的 signtool（tools\signtool\{0}\signtool.exe）；可运行 tools\sign.ps1 -FetchSigntool 获取双架构工具" -f $hostArch) }
Write-Host ("签名工具：{0}" -f $signtool)
& $signtool sign /fd SHA256 `
  /f (Join-Path $root 'tools\cert\dev.pfx') /p novs $appx 2>&1 | Select-Object -Last 1
if ($LASTEXITCODE -ne 0) { throw ("signtool 失败，退出码 {0}" -f $LASTEXITCODE) }

Write-Host ("构建完成（纯 PowerShell 打包 + signtool 签名）：{0}" -f $appx)
