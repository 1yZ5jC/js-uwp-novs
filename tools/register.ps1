<#
.SYNOPSIS
  把源码目录（散装布局）直接注册为应用 —— 免 VS/SDK 工具链的核心部署步骤。
.DESCRIPTION
  等价于 VS 按 F5 时的部署方式：Add-AppxPackage -Register <AppxManifest.xml>。
  系统直接从源码目录读文件：不复制、不打包、不签名，改完代码重跑一次就生效。
  前提：开发者模式已开启（设置 → 更新和安全 → 开发者选项，或组策略/注册表
  HKLM\...\AppModelUnlock\AllowDevelopmentWithoutDevLicense = 1）。
 #>
param(
  [string]$Src = (Join-Path $PSScriptRoot '..\src'),
  [switch]$Launch,
  [switch]$AnyVersion   # 允许“降级”注册（比如从更高版本的安装包退回开发态）
)

$ErrorActionPreference = 'Stop'

# Appx cmdlets 在 Windows PowerShell 里最齐全；pwsh 7 下自动转交
if (-not (Get-Command Get-AppxPackage -ErrorAction SilentlyContinue)) {
  & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $PSCommandPath @PSBoundParameters
  exit $LASTEXITCODE
}

$Src = (Resolve-Path $Src).Path
$manifest = Join-Path $Src 'AppxManifest.xml'
if (-not (Test-Path $manifest)) { throw "未找到 $manifest" }

[xml]$m = Get-Content $manifest -Raw -Encoding UTF8
$ns = New-Object System.Xml.XmlNamespaceManager($m.NameTable)
# 自适应命名空间：Win10/Server2022 为 foundation/windows10，Win8/8.1 为 appx/2010/manifest
$ns.AddNamespace('d', $m.DocumentElement.NamespaceURI)
$pkgName = $m.SelectSingleNode('//d:Identity', $ns).Name

# 8.x 清单在本机（Win10/Server 内核）也能注册并以对应兼容模式运行（1.2.1.0/1.2.2.0 实测）：
# win81（6.3.0）→ Windows NT 6.3 / MSAppHost 2.0；win8（6.2.1/6.2.1）→ Windows NT 6.2 /
# MSIE 10.0 / Trident 6.0 / MSAppHost 1.0。此前“6.2.x 无法激活（0x80040904）”来自旧包失败，已作废。
if ($m.DocumentElement.NamespaceURI -eq 'http://schemas.microsoft.com/appx/2010/manifest') {
  $osMin = $m.SelectSingleNode('//*[local-name()="OSMinVersion"]', $ns)
  $osMax = $m.SelectSingleNode('//*[local-name()="OSMaxVersionTested"]', $ns)
  if ($osMin -and $osMin.InnerText -match '^6\.2' -and (-not $osMax -or $osMax.InnerText -notmatch '^6\.3')) {
    Write-Host '提示：8.0 清单（6.2.x）——本机实测可按 Windows 8 兼容模式注册并运行。'
  }
}

Write-Host "注册（loose register）：$manifest"

# Windows 8/8.1 需要有效的开发者许可证（Win10+ 用开发者模式开关替代）
if (Get-Command Get-WindowsDeveloperLicense -ErrorAction SilentlyContinue) {
  if (-not (Get-WindowsDeveloperLicense).IsValid) {
    Write-Warning '开发者许可证无效：请运行 Show-WindowsDeveloperLicenseRegistration 注册（免费，需微软账户，约 30 天需续期）。'
  }
}

# 语法自适应：旧模块（Win8/8.1）的 -Register 接清单路径；新模块（Win10+/Server2022）-Register 是开关
$regParam = (Get-Command Add-AppxPackage).Parameters['Register']
$opts = @{ ForceApplicationShutdown = $true }
if ($regParam -and $regParam.ParameterType -eq [System.Management.Automation.SwitchParameter]) {
  $opts.Path = $manifest
  $opts.Register = $true
}
else {
  $opts.Register = $manifest
}
if ($AnyVersion) { $opts.ForceUpdateFromAnyVersion = $true }
try {
  Add-AppxPackage @opts | Out-Null
}
catch {
  # 0x80073CFB：同版本重注册且清单内容有变更时会被拒（-AnyVersion 也无效）。
  # 唯一可靠路径：先卸载再注册（应用用户数据按包族保留，不会丢）。
  if ($_.Exception.Message -match '0x80073CFB') {
    Write-Warning '同版本重注册被拒（清单有变更）：自动先卸载再注册。'
    Get-AppxPackage -Name $pkgName | Remove-AppxPackage
    Add-AppxPackage @opts | Out-Null
  }
  else { throw }
}

$pkg = Get-AppxPackage -Name $pkgName
Write-Host ("已注册    ：{0}" -f $pkg.PackageFullName)
Write-Host ("包族名    ：{0}" -f $pkg.PackageFamilyName)

if ($Launch) { & (Join-Path $PSScriptRoot 'start.ps1') -Src $Src }
