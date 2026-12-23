<#
.SYNOPSIS
  通用安装脚本（目标机：Windows 8.0 / 8 RP / 8.1 / 10 / 11 通用；管理员 PowerShell；
  兼容 Windows 8 自带 PowerShell 3.0）：
  导入证书 → 检查开发者许可证 → 读取应用清单的 PackageDependency：
  已安装且版本满足则跳过；缺失/过旧时从本目录 deps\ 安装随包携带的官方 WinJS 框架包 →
  卸载同名旧包 → 安装本目录最新 .appx；失败时自动输出部署日志。
  把本脚本与 *.appx、dev.cer、deps\（启用 WinJS 时构建生成）放在同一目录后执行
  （构建脚本已把它们放进 dist\<平台>\）。
.EXAMPLE
  powershell -ExecutionPolicy Bypass -File .\install.ps1
 #>
param(
  [string]$Package = (Get-ChildItem $PSScriptRoot -Filter *.appx -ErrorAction SilentlyContinue |
    Sort-Object LastWriteTime -Descending | Select-Object -First 1 -ExpandProperty FullName),
  [string]$Cert = (Join-Path $PSScriptRoot 'dev.cer'),
  # 随包携带的官方框架包目录（默认脚本旁 deps\；也会检查 appx 所在目录的 deps\）
  [string]$DepsDir = (Join-Path $PSScriptRoot 'deps'),
  # 不传则从 appx 内 AppxManifest.xml 的 Identity/Name 读取；读不到时退回 NoVS.JSUWP.Demo
  [string]$Name
)

$ErrorActionPreference = 'Stop'

function Get-AppxManifestText([string]$AppxPath) {
  Add-Type -AssemblyName System.IO.Compression.FileSystem -ErrorAction SilentlyContinue
  $full = (Resolve-Path -LiteralPath $AppxPath).Path
  $zip = [System.IO.Compression.ZipFile]::OpenRead($full)
  try {
    $entry = $zip.GetEntry('AppxManifest.xml')
    if (-not $entry) { throw ("appx 内缺少 AppxManifest.xml：{0}" -f $full) }
    $sr = New-Object System.IO.StreamReader($entry.Open(), [System.Text.Encoding]::UTF8)
    try { return $sr.ReadToEnd() }
    finally { $sr.Dispose() }
  }
  finally { $zip.Dispose() }
}

function Get-ManifestDependencies([string]$ManifestText) {
  $list = @()
  if ([string]::IsNullOrEmpty($ManifestText)) { return $list }
  [xml]$x = $ManifestText
  foreach ($node in @($x.SelectNodes('//*[local-name()="PackageDependency"]'))) {
    $list += [pscustomobject]@{
      Name = [string]$node.Name
      MinVersion = [string]$node.MinVersion
    }
  }
  return $list
}

function Get-InstalledPackageVersion([string]$PkgName) {
  $best = $null
  foreach ($pkg in @(Get-AppxPackage -Name $PkgName -ErrorAction SilentlyContinue)) {
    if (-not $pkg) { continue }
    try {
      $v = [version][string]$pkg.Version
      if ($null -eq $best -or $v -gt $best) { $best = $v }
    } catch { }
  }
  if ($null -eq $best) { return $null }
  return $best.ToString()
}

function Find-DependencyAppx([string]$DepName, [string]$MinVersion, [string[]]$SearchDirs) {
  $need = $null
  try { $need = [version]$MinVersion }
  catch { throw ("依赖 {0} 的 MinVersion 不合法：{1}" -f $DepName, $MinVersion) }
  $bestPath = $null
  $bestVer = $null
  foreach ($dir in @($SearchDirs)) {
    if (-not $dir) { continue }
    if (-not (Test-Path -LiteralPath $dir)) { continue }
    foreach ($f in @(Get-ChildItem -LiteralPath $dir -Filter *.appx -File -ErrorAction SilentlyContinue)) {
      try {
        [xml]$x = Get-AppxManifestText -AppxPath $f.FullName
        $id = $x.SelectSingleNode('//*[local-name()="Identity"]')
        if (-not $id) { continue }
        if ([string]$id.Name -ne $DepName) { continue }
        $v = [version][string]$id.Version
        if ($v -lt $need) { continue }
        if ($null -eq $bestVer -or $v -gt $bestVer) {
          $bestVer = $v
          $bestPath = $f.FullName
        }
      } catch { }
    }
  }
  if (-not $bestPath) { return $null }
  return [pscustomobject]@{ Path = $bestPath; Version = $bestVer.ToString() }
}

function Install-PackageDependencies([object[]]$Dependencies, [string[]]$SearchDirs) {
  foreach ($dep in @($Dependencies)) {
    if (-not $dep -or -not $dep.Name) { continue }
    $needText = [string]$dep.MinVersion
    if (-not $needText) { $needText = '0.0.0.0' }
    $need = $null
    try { $need = [version]$needText }
    catch { throw ("依赖 {0} 的 MinVersion 不合法：{1}" -f $dep.Name, $needText) }

    $haveText = Get-InstalledPackageVersion -PkgName ([string]$dep.Name)
    if ($haveText) {
      $ok = $false
      try { $ok = ([version]$haveText -ge $need) } catch { }
      if ($ok) {
        Write-Host ("框架依赖已满足：{0} {1}（需要 >= {2}）" -f $dep.Name, $haveText, $needText)
        continue
      }
      Write-Host ("框架依赖版本过旧：{0} 已装 {1}，需要 >= {2}" -f $dep.Name, $haveText, $needText)
    }
    else {
      Write-Host ("框架依赖未安装：{0} 需要 >= {1}" -f $dep.Name, $needText)
    }

    $cand = Find-DependencyAppx -DepName ([string]$dep.Name) -MinVersion $needText -SearchDirs $SearchDirs
    if (-not $cand) {
      throw ("缺少框架依赖 {0} >= {1}：目标机未安装/版本过旧，且随包目录 deps\ 中没有匹配的官方 .appx。请把构建产物 dist\<平台>\ 整个目录（含 deps\）一起拷来，或先单独安装官方框架包。" -f $dep.Name, $needText)
    }
    Write-Host ("安装随包携带的官方框架包：{0} {1}（{2}）" -f $dep.Name, $cand.Version, (Split-Path $cand.Path -Leaf))
    try {
      Add-AppxPackage -Path $cand.Path -ErrorAction Stop
    }
    catch {
      throw ("安装框架包失败：{0}`n  包：{1}`n  建议：以管理员身份运行，或手动 Add-AppxPackage -Path `"{1}`" 后重跑。" -f $_.Exception.Message, $cand.Path)
    }
    $afterText = Get-InstalledPackageVersion -PkgName ([string]$dep.Name)
    $ok = $false
    if ($afterText) { try { $ok = ([version]$afterText -ge $need) } catch { } }
    if (-not $ok) {
      throw ("框架包安装后仍未满足依赖：{0} 已装 {1}，需要 >= {2}" -f $dep.Name, $afterText, $needText)
    }
    Write-Host ("框架依赖就绪：{0} {1}" -f $dep.Name, $afterText)
  }
}

# 1) 管理员检查
$id = [Security.Principal.WindowsIdentity]::GetCurrent()
if (-not ([Security.Principal.WindowsPrincipal]$id).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
  Write-Warning '请以“管理员身份”运行 PowerShell 后再执行本脚本。'
  exit 1
}

# 2) 证书 → TrustedPeople（侧载信任；老系统没有 PKI 模块时退回 certutil）
if (-not (Test-Path $Cert)) { throw "未找到证书：$Cert（把 dev.cer 一起拷过来）" }
try {
  Import-Certificate -FilePath $Cert -CertStoreLocation Cert:\LocalMachine\TrustedPeople -ErrorAction Stop | Out-Null
  Write-Host '证书已装入 TrustedPeople。'
} catch {
  if (-not (Get-Command certutil.exe -ErrorAction SilentlyContinue)) { throw }
  & certutil.exe -addstore -f TrustedPeople $Cert | Out-Null
  Write-Host '证书已通过 certutil 装入 TrustedPeople。'
}

# 3) 开发者许可证（Win8/8.1 侧载必需；免费，需微软账户）
if (Get-Command Get-WindowsDeveloperLicense -ErrorAction SilentlyContinue) {
  $lic = Get-WindowsDeveloperLicense
  Write-Host ("开发者许可证有效: {0}" -f $lic.IsValid)
  if (-not $lic.IsValid) {
    Write-Warning '请先运行 Show-WindowsDeveloperLicenseRegistration 注册开发者许可证，再重试。'
  }
}

# 4) 读取 appx 清单（依赖列表 + 包名）
if (-not $Package) { throw '本目录没有 .appx（把 dist\<平台>\ 整个目录拷过来）' }
if (-not (Test-Path -LiteralPath $Package)) { throw "未找到包：$Package" }
$Package = (Resolve-Path -LiteralPath $Package).Path
$manifestText = $null
try { $manifestText = Get-AppxManifestText -AppxPath $Package } catch { Write-Host ("提示：读取 appx 清单失败：{0}" -f $_.Exception.Message) }
$depList = @()
if ($manifestText) {
  try { $depList = @(Get-ManifestDependencies -ManifestText $manifestText) } catch { Write-Host ("提示：解析清单依赖失败：{0}" -f $_.Exception.Message) }
}
if (-not $Name) {
  $Name = 'NoVS.JSUWP.Demo'
  if ($manifestText -and $manifestText -match '<Identity\b[^>]*\bName="([^"]+)"') { $Name = $Matches[1] }
}

# 5) 框架依赖（WinJS 等）：目标机已满足则跳过；缺失/过旧时安装随包携带的官方框架包
if ($depList.Count -gt 0) {
  $searchDirs = @($DepsDir, (Join-Path (Split-Path $Package -Parent) 'deps'))
  Install-PackageDependencies -Dependencies $depList -SearchDirs $searchDirs
}
else {
  Write-Host '本应用清单未声明框架依赖（无 PackageDependency），跳过 WinJS 框架包检查。'
}

# 6) 卸载同名旧包（loose/旧版本必须先清掉；用户数据按包族保留）
$oldList = @(Get-AppxPackage -Name $Name -ErrorAction SilentlyContinue)
foreach ($old in $oldList) {
  Write-Host ("发现已安装旧包：{0} {1}，先卸载（用户数据保留）..." -f $old.Version, $old.PackageFullName)
  try { Remove-AppxPackage -Package $old.PackageFullName -ErrorAction Stop } catch { Write-Warning ("卸载旧包失败：{0}" -f $_.Exception.Message) }
}

# 7) 安装
Write-Host ("安装：{0}" -f $Package)
try {
  Add-AppxPackage -Path $Package -ErrorAction Stop
  $now = Get-AppxPackage -Name $Name | Select-Object -First 1
  if ($now) {
    Write-Host (">>> 安装成功！{0}  版本 {1}，状态 {2}" -f $now.Name, $now.Version, $now.Status)
    Write-Host ("    AUMID：{0}!App" -f $now.PackageFamilyName)
  } else {
    Write-Host '>>> 安装命令成功，但 Get-AppxPackage 没查到包，请手动确认。'
  }
  Write-Host '>>> 在开始菜单找应用名启动（或运行 start 命令）。'
}
catch {
  Write-Host ("安装失败：{0}" -f $_.Exception.Message)
  try {
    Write-Host '==== 最近部署日志（Get-AppxLog）===='
    Get-AppxLog -ErrorAction SilentlyContinue | Select-Object -First 10 |
      ForEach-Object { "[{0}] {1}" -f $_.Time, $_.Message }
  } catch { }
  try {
    Write-Host '==== 最近 TWinUI/AppModel 事件 ===='
    Get-WinEvent -LogName 'Microsoft-Windows-TWinUI/Operational' -MaxEvents 8 -ErrorAction SilentlyContinue |
      ForEach-Object { "[{0}] #{1} {2}" -f $_.TimeCreated, $_.Id, $_.Message }
    Get-WinEvent -LogName 'Microsoft-Windows-AppModel-Runtime/Admin' -MaxEvents 8 -ErrorAction SilentlyContinue |
      ForEach-Object { "[{0}] #{1} {2}" -f $_.TimeCreated, $_.Id, $_.Message }
  } catch { }
  exit 1
}
