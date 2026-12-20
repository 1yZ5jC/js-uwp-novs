<#
.SYNOPSIS
  把 8.0 目标的包部署到真 Windows 8.0 机器/虚拟机，完成最终激活验证。
  这是 8.0 兼容性验证链的最后一环：本机可用 win8 包做 8.0 兼容模式实测，但宿主二进制
  不是 8.0 RTM，最终仍需真机确认（本脚本未在本环境实测——本机无 8.0 系统）。

.NOTES
  目标机前置条件：
    1) 启用 PowerShell 远程：Enable-PSRemoting -Force（管理员）
    2) 启用网络级共享（admin$）或调整拷贝方式
    3) 开发者许可证：远程会话里运行 Show-WindowsDeveloperLicenseRegistration（免费）
    4) 若域外机器：Set-Item WSMan:\localhost\Client\TrustedHosts <本机名> -Force
 #>
param(
  [Parameter(Mandatory = $true)][string]$ComputerName,
  [pscredential]$Credential,
  [string]$Src = (Join-Path $PSScriptRoot '..\src'),
  [string]$RemoteDir = 'C:\NoVSDeploy'
)

$ErrorActionPreference = 'Stop'
$ps = @{ ComputerName = $ComputerName }
if ($Credential) { $ps.Credential = $Credential }

# 1) 打包（8.0 目标：清单由 project.json 的平台决定，6.2.1 声明）
& (Join-Path $PSScriptRoot 'pack.ps1') -Src $Src
$pkg = Get-ChildItem (Join-Path $PSScriptRoot '..\dist') -Filter *.appx |
  Sort-Object LastWriteTime -Descending | Select-Object -First 1

# 2) 证书（sign.ps1 首次运行会生成 dev.cer）
$cert = Join-Path $PSScriptRoot 'cert\dev.cer'
if (-not (Test-Path $cert)) { & (Join-Path $PSScriptRoot 'sign.ps1') | Out-Null }

# 3) 拷贝到目标机
$destUnc = '\\{0}\C${1}' -f $ComputerName, ($RemoteDir -replace '^C:', '')
New-Item -ItemType Directory -Force -Path $destUnc | Out-Null
Copy-Item $pkg.FullName $destUnc -Force
Copy-Item $cert $destUnc -Force
Write-Host ("已拷贝：{0} + dev.cer → {1}" -f $pkg.Name, $destUnc)

# 4) 远程：信任证书 → 安装 → 启动
Invoke-Command @ps -ScriptBlock {
  param($dir)
  Import-Certificate -FilePath (Join-Path $dir 'dev.cer') -CertStoreLocation Cert:\LocalMachine\TrustedPeople | Out-Null
  Add-AppxPackage -Path (Get-ChildItem $dir -Filter *.appx | Select-Object -First 1).FullName
  if (Get-Command Get-WindowsDeveloperLicense -ErrorAction SilentlyContinue) {
    Write-Output ("开发者许可证有效: {0}" -f (Get-WindowsDeveloperLicense).IsValid)
  }
  $aumid = (Get-StartApps | Where-Object { $_.AppID -like '*NoVS*' } | Select-Object -First 1).AppID
  if ($aumid) { Start-Process "shell:AppsFolder\$aumid"; Write-Output "已启动：$aumid" }
} -ArgumentList $RemoteDir

Write-Host '完成：应用应在目标机上启动。若提示开发者许可证，先在目标机运行 Show-WindowsDeveloperLicenseRegistration。'
