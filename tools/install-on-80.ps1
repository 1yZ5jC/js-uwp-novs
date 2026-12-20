<#
.SYNOPSIS
  在真 Windows 8.0 机器上运行（管理员 PowerShell）：
  导入证书 → 检查开发者许可证 → 安装本目录的 .appx；失败时自动输出部署日志。
  把本脚本与 *.appx、dev.cer 放在同一目录后执行。
 #>
param(
  [string]$Package = (Get-ChildItem $PSScriptRoot -Filter *.appx -ErrorAction SilentlyContinue |
    Sort-Object LastWriteTime -Descending | Select-Object -First 1 -ExpandProperty FullName),
  [string]$Cert = (Join-Path $PSScriptRoot 'dev.cer')
)

$ErrorActionPreference = 'Stop'

# 1) 管理员检查
$id = [Security.Principal.WindowsIdentity]::GetCurrent()
if (-not ([Security.Principal.WindowsPrincipal]$id).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
  Write-Warning '请以“管理员身份”运行 PowerShell 后再执行本脚本。'
  exit 1
}

# 2) 证书 → TrustedPeople（侧载信任）
if (-not (Test-Path $Cert)) { throw "未找到证书：$Cert（把 tools\cert\dev.cer 一起拷过来）" }
Import-Certificate -FilePath $Cert -CertStoreLocation Cert:\LocalMachine\TrustedPeople | Out-Null
Write-Host '证书已装入 TrustedPeople。'

# 3) 开发者许可证（Win8.0 侧载必需；免费，需微软账户）
if (Get-Command Get-WindowsDeveloperLicense -ErrorAction SilentlyContinue) {
  $lic = Get-WindowsDeveloperLicense
  Write-Host ("开发者许可证有效: {0}" -f $lic.IsValid)
  if (-not $lic.IsValid) {
    Write-Warning '请先运行 Show-WindowsDeveloperLicenseRegistration 注册开发者许可证，再重试。'
  }
}

# 4) 安装
if (-not $Package) { throw '本目录没有 .appx（把 dist 里的包拷过来）' }
Write-Host "安装：$Package"
try {
  Add-AppxPackage -Path $Package -ErrorAction Stop
  Write-Host '>>> 安装成功！在开始菜单找 NoVS JS UWP Demo 启动。'
}
catch {
  Write-Host ("安装失败：{0}" -f $_.Exception.Message)
  try {
    Write-Host '==== 最近部署日志（Get-AppxLog）===='
    Get-AppxLog -ErrorAction SilentlyContinue | Select-Object -First 8 |
      ForEach-Object { "[{0}] {1}" -f $_.Time, $_.Message }
  } catch { }
  exit 1
}
