<#
.SYNOPSIS
  证书 + 签名：New-SelfSignedCertificate（OS 自带）造代码签名证书，
  再找一台机器上可用的签名命令行（signtool.exe）给 .appx 签名。
.DESCRIPTION
  -FetchSigntool  从 nuget.org 下载 Microsoft.Windows.SDK.BuildTools 包，
                  把其中的 x64 / x86 两套 signtool.exe 解到 tools\signtool\{x64,x86}\
                  （仅需网络，无需装 SDK）。打包用纯 PowerShell 的 pack.ps1，不需要 makeappx。
                  宿主是 32 位 PowerShell / ia32 Windows 时，后续自动选用 x86 版签名工具。
  -Trust          把证书装入 LocalMachine\TrustedPeople（侧载信任要求，需管理员）。
  -Install        签名后直接 Add-AppxPackage -Path 安装（清单声明 WinJS 依赖时——仅 win81/win8/win8rp
                  的 WinJS 框架依赖，Windows 10/11 UWP 没有 WinJS 运行库——会先按需从包旁 deps\ 或
                  tools\WinJS\ 安装随包携带的官方框架包）。
  -Timestamp      签名时通过公开时间戳服务器副署 RFC 3161 时间戳（默认 http://timestamp.digicert.com；
                  失败自动回退兼容 /t；不传则保持裸签名、不联网）。
  -TimestampServer <url>  自定义时间戳服务器 URL（传该参数即启用时间戳；断网/不可达会明确报错）。
  开发期不需要本脚本：register.ps1 的 loose register 不要求签名。
 #>
param(
  [string]$Package,
  # 证书主题。不传时自动取包清单 <Identity Publisher>（证书主题必须与发布者一致）；
  # 显式传入且与包清单不一致时仅警告（按显式值签名，安装可能失败）。
  [string]$Subject = 'CN=NoVS JS UWP Demo',
  [string]$Out = (Join-Path $PSScriptRoot '..\dist'),
  [string]$Password = 'novs',
  [string]$TimestampServer = '',
  [switch]$Timestamp,
  [switch]$FetchSigntool,
  [switch]$Trust,
  [switch]$Install
)

$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'arch.ps1')   # Get-NovsHostArch / Find-NovsSigntool（x64 / ia32 双架构）
. (Join-Path $PSScriptRoot 'certmgmt.ps1') # 按发布者解析/生成匹配主题的签名证书（Get-NovsSigningCertificate）
. (Join-Path $PSScriptRoot 'winjs.ps1') # -Install 时按清单 PackageDependency 检查/安装随包官方框架包

# ---- 0) 可选：获取签名命令行 ----
if ($FetchSigntool) {
  $tmp = Join-Path $env:TEMP 'winsdk-buildtools.nupkg'
  Write-Host '下载 Microsoft.Windows.SDK.BuildTools（内含 signtool.exe，x64 + x86）…'
  Invoke-WebRequest -Uri 'https://www.nuget.org/api/v2/package/Microsoft.Windows.SDK.BuildTools' `
    -OutFile $tmp -UseBasicParsing
  $tmpDir = Join-Path $env:TEMP 'winsdk-buildtools'
  if (Test-Path $tmpDir) { Remove-Item $tmpDir -Recurse -Force }
  # Windows 8 自带 PowerShell 3.0 没有 Expand-Archive，退回 .NET 的 ZipFile
  if (Get-Command Expand-Archive -ErrorAction SilentlyContinue) {
    Expand-Archive -Path $tmp -DestinationPath $tmpDir -Force
  } else {
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    [System.IO.Compression.ZipFile]::ExtractToDirectory($tmp, $tmpDir)
  }
  foreach ($arch in @('x64', 'x86')) {
    $st = Get-ChildItem $tmpDir -Recurse -Filter signtool.exe -ErrorAction SilentlyContinue |
      Where-Object { $_.FullName -match ('\\' + $arch + '\\') } | Select-Object -First 1
    if (-not $st) { Write-Warning "nuget 包里没找到 $arch 的 signtool.exe"; continue }
    $srcDir = $st.Directory
    # signtool.exe + 同架构全部 *.dll（只复制这两类；不复制同目录的其它工具）
    $dest = Join-Path $PSScriptRoot ("signtool\{0}" -f $arch)
    New-Item -ItemType Directory -Force -Path $dest | Out-Null
    Copy-Item $st.FullName $dest -Force
    Get-ChildItem $srcDir -Filter *.dll -File | ForEach-Object { Copy-Item $_.FullName $dest -Force }
    Write-Host ("signtool[{0}] 已就位：{1}" -f $arch, (Join-Path $dest 'signtool.exe'))
  }
}

# ---- 1) 定位要签名的包 ----
if (-not $Package) {
  if (-not (Test-Path -LiteralPath $Out -PathType Container)) {
    throw ('未找到 .appx 输出目录：{0}（先运行 build-signed.ps1 -Platform <平台>，或在 GUI 点“④ 打包 .appx”）' -f $Out)
  }
  $outFull = (Resolve-Path -LiteralPath $Out).Path
  $Package = Get-ChildItem -LiteralPath $outFull -Filter *.appx -ErrorAction SilentlyContinue |
    Sort-Object LastWriteTime -Descending | Select-Object -First 1 -ExpandProperty FullName
  if (-not $Package) {
    throw ('目录中没有可签名的 .appx：{0}（先运行 build-signed.ps1 -Platform <平台>，或在 GUI 点“④ 打包 .appx”）' -f $outFull)
  }
}
if (-not (Test-Path -LiteralPath $Package)) { throw ('未找到要签名的 .appx：{0}' -f $Package) }

# ---- 1b) 证书主题：默认自动匹配包清单 <Identity Publisher>（侧载要求主题与发布者一致）----
$subjectSpecified = $PSBoundParameters.ContainsKey('Subject')
$manifestPublisher = ''
try {
  [xml]$pkgManifest = Get-NovsAppxManifestText -Path $Package
  $pkgIdNode = $pkgManifest.SelectSingleNode('//*[local-name()="Identity"]')
  if ($pkgIdNode) { $manifestPublisher = ([string]$pkgIdNode.Publisher).Trim() }
} catch { }
if ($subjectSpecified) {
  if ($manifestPublisher -and $manifestPublisher -ne $Subject) {
    Write-Warning ("显式指定的 -Subject（{0}）与包清单发布者（{1}）不一致：安装会因签名/发布者不匹配失败。" -f $Subject, $manifestPublisher)
  }
}
elseif ($manifestPublisher) {
  $Subject = $manifestPublisher
  Write-Host ("签名主题自动匹配包清单发布者：{0}" -f $Subject)
}

# ---- 2) 证书：按发布者解析/生成（默认发布者沿用 tools\cert\dev.pfx；其他发布者独立存放于 tools\cert\publishers\）----
$projectRoot = Split-Path $PSScriptRoot -Parent
$signCert = Get-NovsSigningCertificate -Root $projectRoot -Publisher $Subject -Password $Password
$pfxPath = $signCert.PfxPath
$cerPath = $signCert.CerPath
Write-Host ("证书主题：{0}（{1}）" -f $signCert.Subject, $signCert.Source)

# ---- 3) 找 signtool 并签名（按宿主架构：32 位 PowerShell / ia32 Windows → x86，64 位 → x64）----
$hostArch = Get-NovsHostArch
$signtool = $null
# 3.1 优先用随仓库的双架构工具 tools\signtool\<arch>\signtool.exe
$signtool = Find-NovsSigntool -Root $projectRoot -Arch $hostArch
# 3.2 仓库里没有时再找 PATH / Windows Kits（同架构优先；x64 宿主找不到 x64 时可退回 x86）
if (-not $signtool) {
  $cands = @()
  $cmd = Get-Command signtool.exe -ErrorAction SilentlyContinue | Select-Object -ExpandProperty Source
  if ($cmd) { $cands += $cmd }
  foreach ($kitRoot in @('C:\Program Files (x86)\Windows Kits\10\bin', 'C:\Program Files\Windows Kits\10\bin')) {
    if (-not (Test-Path -LiteralPath $kitRoot)) { continue }
    foreach ($candArch in @($hostArch, $(if ($hostArch -eq 'x64') { 'x86' } else { 'x64' }))) {
      $hits = Get-ChildItem -LiteralPath $kitRoot -Directory -ErrorAction SilentlyContinue | ForEach-Object {
        Get-ChildItem -Path (Join-Path $_.FullName ("{0}\signtool.exe" -f $candArch)) -ErrorAction SilentlyContinue
      } | Select-Object -ExpandProperty FullName
      if ($hits) { $cands += @($hits) }
    }
  }
  if ($cands.Count -gt 0) {
    $signtool = $cands | Where-Object { $_ -match ('\\' + $hostArch + '\\') } | Select-Object -First 1
    if (-not $signtool) { $signtool = $cands | Select-Object -First 1 }
  }
}

if (-not $signtool) {
  Write-Warning '没有找到 signtool.exe。两个选择：'
  Write-Warning '  A) 开发期根本不需要签名：register.ps1 直接从源码目录注册运行；'
  Write-Warning '  B) 需要安装真 .appx 时：./sign.ps1 -FetchSigntool 后重跑（或从 Windows SDK 复制 signtool.exe）。'
  return
}

Write-Host ("宿主架构：{0}（signtool：{1}）" -f $hostArch, $signtool)
$serverSpecified = $PSBoundParameters.ContainsKey('TimestampServer')
$timestampUrl = Resolve-NovsTimestampSetting -Timestamp:$Timestamp -TimestampServer $TimestampServer -ServerSpecified:$serverSpecified
if ($timestampUrl) {
  Write-Host ("时间戳服务器：{0}（优先 RFC 3161 /tr + /td sha256，失败自动回退兼容 /t）" -f $timestampUrl)
}
$signResult = Invoke-NovsSigntoolSign -SigntoolPath $signtool -PfxPath $pfxPath -PackagePath $Package -Password $Password -TimestampServer $timestampUrl
if ($signResult.TimestampMode -ne 'None') {
  Write-Host ("已附加时间戳（{0}）：{1}" -f $signResult.TimestampMode, $timestampUrl)
}
Write-Host "已签名：$Package"

# ---- 4) 信任 + 安装 ----
if ($Trust) {
  $isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
  if (-not $isAdmin) { throw '-Trust 需要管理员权限（把证书装入 LocalMachine\TrustedPeople）' }
  Import-Certificate -FilePath $cerPath -CertStoreLocation Cert:\LocalMachine\TrustedPeople | Out-Null
  Write-Host '已把证书装入 LocalMachine\TrustedPeople'
}
if ($Install) {
  # 清单声明了 WinJS 框架依赖时：先确保本机已装满足版本（优先用包旁 deps\，其次 tools\WinJS\）
  $deps = @(Get-NovsAppxDependencyList -AppxPath $Package)
  if ($deps.Count -gt 0) {
    $pkgDir = Split-Path $Package -Parent
    $searchDirs = @()
    if ($pkgDir) { $searchDirs += (Join-Path $pkgDir 'deps') }
    $searchDirs += (Join-Path $PSScriptRoot 'WinJS')
    Install-NovsFrameworkDependencies -Dependencies $deps -DepsDir $searchDirs
  }
  Add-AppxPackage -Path $Package -ForceApplicationShutdown
  Write-Host "已安装（Add-AppxPackage -Path）：$Package"
}
