<#
.SYNOPSIS
  按目标平台生成 AppxManifest.xml —— 清单是“生成物”，不要手改：
  改 project.json / 传参 / 或用 tools\gui.ps1，然后重新生成。
  生成文件末尾会带平台标记 <!-- NOVS-PLATFORM: <平台> -->（位于 </Package> 之后）。

.EXAMPLE
  new-manifest.ps1 -Platform win10                    # 面向 Windows 10 / 11
  new-manifest.ps1 -Platform win81                    # 面向 Windows 8.1
  new-manifest.ps1 -Platform win8                     # 面向 Windows 8.0 RTM（6.2.1/6.2.1）
  new-manifest.ps1 -Platform win8rp                   # 面向 Windows 8 Release Preview（6.2.0/6.2.0）
  new-manifest.ps1 -Platform win8 -UseWinJS           # 另声明 Windows 8 的 WinJS 1.0 框架依赖
  # 注意：Windows 10/11 UWP 没有 WinJS 运行库，win10 不能声明 WinJS 框架包依赖。
 #>
param(
  [ValidateSet('win10', 'win81', 'win8', 'win8rp')][string]$Platform,
  [string]$Name,
  [string]$Publisher,
  [string]$Version,
  [string]$DisplayName,
  [string]$PublisherDisplayName,
  [string]$Bg,
  # 应用真的使用 WinJS 时才声明框架包依赖（默认不声明）
  [switch]$UseWinJS,
  # 兼容旧参数：MinVersion 现在由 platforms.ps1 的 WinJSPackage 单一来源提供；
  # 若显式传入且与官方包版本不一致会报错（避免清单要求 > 随包携带的官方包版本）。
  [string]$WinJSMinVersion = '',
  [string]$Out = (Join-Path $PSScriptRoot '..\src\AppxManifest.xml')
)

$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'platforms.ps1')

$projFile = Join-Path $PSScriptRoot 'project.json'
$proj = $null
if (Test-Path $projFile) { $proj = Get-Content $projFile -Raw -Encoding UTF8 | ConvertFrom-Json }

function Pick($cli, $json, $default) {
  if ($cli) { return $cli }
  if ($json) { return $json }
  return $default
}

$platform   = Pick $Platform  $proj.platform  'win10'
if (-not $Platforms.Contains($platform)) {
  throw ("未知平台：'{0}'（可选：{1}）" -f $platform, (@($Platforms.Keys) -join ', '))
}
$name       = Pick $Name      $proj.name      ''
$publisher  = Pick $Publisher $proj.publisher ''
$version    = Pick $Version   $proj.version   '1.0.0.0'
$display    = Pick $DisplayName $proj.displayName $name
$pubDisplay = Pick $PublisherDisplayName $proj.publisherDisplayName 'Local Developer'
$bg         = Pick $Bg        $proj.bg        '#464646'

if ($name -notmatch '^[A-Za-z0-9]([A-Za-z0-9.-]*[A-Za-z0-9])?$') {
  throw "Identity Name 不合法：'$name'（仅字母/数字/点/连字符，首尾不能是符号）"
}
if ($version -notmatch '^\d+(\.\d+){3}$') { throw "Version 不合法：'$version'（四段数字，如 1.0.0.0）" }
if ($publisher -notmatch '^CN=') { Write-Warning 'Publisher 惯例以 CN= 开头（须与签名证书主题一致）' }

$tpl = switch ($platform) {
  'win10' {
@'
<?xml version="1.0" encoding="utf-8"?>
<!-- 由 tools\new-manifest.ps1 生成（平台：win10）。改 project.json 或用 tools\gui.ps1 后重新生成 -->
<Package
    xmlns="http://schemas.microsoft.com/appx/manifest/foundation/windows10"
    xmlns:uap="http://schemas.microsoft.com/appx/manifest/uap/windows10">

  <Identity Name="__NAME__" Publisher="__PUBLISHER__" Version="__VERSION__" />

  <Properties>
    <DisplayName>__DISPLAY__</DisplayName>
    <PublisherDisplayName>__PUBDISPLAY__</PublisherDisplayName>
    <Logo>images\StoreLogo.png</Logo>
  </Properties>

  <Dependencies>
    <TargetDeviceFamily Name="Windows.Universal" MinVersion="10.0.10240.0" MaxVersionTested="10.0.19045.0" />
  </Dependencies>

  <Resources>
    <Resource Language="en-us" />
  </Resources>

  <Applications>
    <Application Id="App" StartPage="default.html">
      <uap:VisualElements DisplayName="__DISPLAY__" Description="__DISPLAY__"
          BackgroundColor="__BG__"
          Square150x150Logo="images\Square150x150Logo.png"
          Square44x44Logo="images\Square44x44Logo.png">
        <uap:SplashScreen Image="images\SplashScreen.png" />
      </uap:VisualElements>
    </Application>
  </Applications>
</Package>
'@
  }
  'win81' {
@'
<?xml version="1.0" encoding="utf-8"?>
<!-- 由 tools\new-manifest.ps1 生成（平台：win81）。改 project.json 或用 tools\gui.ps1 后重新生成 -->
<Package
    xmlns="http://schemas.microsoft.com/appx/2010/manifest"
    xmlns:m2="http://schemas.microsoft.com/appx/2013/manifest">

  <Identity Name="__NAME__" Publisher="__PUBLISHER__" Version="__VERSION__" />

  <Properties>
    <DisplayName>__DISPLAY__</DisplayName>
    <PublisherDisplayName>__PUBDISPLAY__</PublisherDisplayName>
    <Logo>images\StoreLogo.png</Logo>
  </Properties>

  <!-- 8.x 清单没有 TargetDeviceFamily，用 Prerequisites 声明 OS 区间；VisualElements 在 m2: 命名空间 -->
  <Prerequisites>
    <OSMinVersion>6.3.0</OSMinVersion>
    <OSMaxVersionTested>6.3.0</OSMaxVersionTested>
  </Prerequisites>

  <Resources>
    <Resource Language="en-us" />
  </Resources>

  <Applications>
    <Application Id="App" StartPage="default.html">
      <m2:VisualElements DisplayName="__DISPLAY__" Description="__DISPLAY__"
          ForegroundText="light" BackgroundColor="__BG__"
          Square150x150Logo="images\Square150x150Logo.png"
          Square30x30Logo="images\Square30x30Logo.png">
        <m2:SplashScreen Image="images\SplashScreen.png" />
      </m2:VisualElements>
    </Application>
  </Applications>
</Package>
'@
  }
  'win8' {
@'
<?xml version="1.0" encoding="utf-8"?>
<!-- 由 tools\new-manifest.ps1 生成（平台：win8）。改 project.json 或用 tools\gui.ps1 后重新生成 -->
<Package xmlns="http://schemas.microsoft.com/appx/2010/manifest">

  <Identity Name="__NAME__" Publisher="__PUBLISHER__" Version="__VERSION__" />

  <Properties>
    <DisplayName>__DISPLAY__</DisplayName>
    <PublisherDisplayName>__PUBDISPLAY__</PublisherDisplayName>
    <Logo>images\StoreLogo.png</Logo>
  </Properties>

  <!-- 8.x 清单没有 TargetDeviceFamily，用 Prerequisites 声明 OS 区间。
       本模板 = 纯 Windows 8.0 目标：6.2.1/6.2.1（8.0 RTM 6.2.9200 的正确声明，
       逐项对照 VS2012 的 Win8 模板与真实 Win8.0 应用样本）。
       注意：6.3.0 的 MaxVersionTested 声明在 Win8.0 机器上会部署失败
       （0x80073CF9/0x8007000D，用户实测）——8.0 目标不要写 6.3.0。 -->
  <Prerequisites>
    <OSMinVersion>6.2.1</OSMinVersion>
    <OSMaxVersionTested>6.2.1</OSMaxVersionTested>
  </Prerequisites>

  <Resources>
    <Resource Language="en-us" />
  </Resources>

  <Applications>
    <Application Id="App" StartPage="default.html">
      <VisualElements DisplayName="__DISPLAY__" Description="__DISPLAY__"
          ForegroundText="light" BackgroundColor="__BG__"
          Logo="images\Logo.png"
          SmallLogo="images\SmallLogo.png">
        <DefaultTile ShowName="allLogos" />
        <SplashScreen Image="images\SplashScreen.png" />
      </VisualElements>
    </Application>
  </Applications>
</Package>
'@
  }
  'win8rp' {
@'
<?xml version="1.0" encoding="utf-8"?>
<!-- 由 tools\new-manifest.ps1 生成（平台：win8rp）。改 project.json 或用 tools\gui.ps1 后重新生成 -->
<Package
    xmlns="http://schemas.microsoft.com/appx/2010/manifest"
    xmlns:build="http://schemas.microsoft.com/developer/appx/2012/build"
    IgnorableNamespaces="build">

  <Identity Name="__NAME__" Publisher="__PUBLISHER__" Version="__VERSION__" ProcessorArchitecture="neutral" />

  <Properties>
    <DisplayName>__DISPLAY__</DisplayName>
    <Description>__DISPLAY__</Description>
    <PublisherDisplayName>__PUBDISPLAY__</PublisherDisplayName>
    <Logo>images\StoreLogo.png</Logo>
  </Properties>

  <!-- 对照 Windows 8 Release Preview 范例（AT&T Communication Manager 2.0.2.42，
       OS 6.2.8400.0 winmain_win8rc）：2010 清单命名空间 + build IgnorableNamespaces、
       Prerequisites 6.2.0/6.2.0、Identity ProcessorArchitecture="neutral"、
       Properties 含 Description、2010 版 VisualElements（Logo/SmallLogo/DefaultTile/SplashScreen）。 -->
  <Prerequisites>
    <OSMinVersion>6.2.0</OSMinVersion>
    <OSMaxVersionTested>6.2.0</OSMaxVersionTested>
  </Prerequisites>

  <Resources>
    <Resource Language="en-us" />
  </Resources>

  <Applications>
    <Application Id="App" StartPage="default.html">
      <VisualElements DisplayName="__DISPLAY__" Description="__DISPLAY__"
          ForegroundText="light" BackgroundColor="__BG__"
          Logo="images\Logo.png"
          SmallLogo="images\SmallLogo.png">
        <DefaultTile ShowName="allLogos" />
        <SplashScreen Image="images\SplashScreen.png" />
      </VisualElements>
    </Application>
  </Applications>
</Package>
'@
  }
}

foreach ($pair in @(
  @('__NAME__', $name), @('__PUBLISHER__', $publisher), @('__VERSION__', $version),
  @('__DISPLAY__', $display), @('__PUBDISPLAY__', $pubDisplay), @('__BG__', $bg)
)) {
  $tpl = $tpl.Replace($pair[0], [string]$pair[1])
}

# ---- 可选：WinJS 框架包依赖（应用真的使用 WinJS 时才声明）----
# 坑：参数 $UseWinJS 与局部变量仅大小写不同（PowerShell 大小写不敏感），自引用会覆盖，
# 因此逻辑变量一律用 $winjsDep* 命名，绝不触碰参数槽。
$winjsDepWant = $false
if ($PSBoundParameters.ContainsKey('UseWinJS')) { $winjsDepWant = [bool]$UseWinJS }
elseif ($proj -and $null -ne $proj.useWinJS) { $winjsDepWant = [bool]$proj.useWinJS }

if ($winjsDepWant) {
  $winjsPf = $Platforms[$platform]
  if (-not [bool]$winjsPf.SupportsWinJS -or -not $winjsPf.WinJSPackage) {
    $why = '该平台不支持 WinJS 框架包依赖'
    if ($winjsPf.WinJSUnsupportedReason) { $why = [string]$winjsPf.WinJSUnsupportedReason }
    throw ("平台 {0} 不能声明 WinJS 依赖：{1}。win10/UWP 若确实需要 WinJS，请把 WinJS JS 库随应用本地打包（不能声明 PackageDependency），或改用 -Platform win81/win8/win8rp -UseWinJS。" -f $platform, $why)
  }
  # 框架包按平台选择（单一来源：platforms.ps1 的 WinJSPackage）：
  # win8 → WinJS 1.0；win81 → WinJS 2.0；win8rp → WinJS 1.0 RC（对照范例）。
  # 清单 MinVersion == 随仓库携带的官方包版本，build-signed.ps1 会校验并把该包放入 dist\<平台>\deps\。
  $winjsFw = $winjsPf.WinJSPackage
  if ($WinJSMinVersion -and $WinJSMinVersion -ne $winjsFw.Version) {
    throw ("-WinJSMinVersion={0} 与平台档案固定版本 {1} 不一致：清单 MinVersion、随包官方框架包版本由 tools\platforms.ps1 单一来源维护" -f $WinJSMinVersion, $winjsFw.Version)
  }
  $depLine = '    <PackageDependency Name="' + $winjsFw.Name + '" MinVersion="' + $winjsFw.Version + '" />'
  # 8.x 清单架构顺序：Dependencies 放在 Applications/Capabilities 之后（对照真实 8.0 应用）
  $tpl = $tpl.Replace('</Package>', ("  <Dependencies>`n" + $depLine + "`n  </Dependencies>`n</Package>"))
  $winjsPkgDir = Join-Path $PSScriptRoot 'WinJS'
  $winjsPkgPath = Join-Path $winjsPkgDir $winjsFw.File
  if (-not (Test-Path -LiteralPath $winjsPkgPath)) {
    Write-Warning ("已声明 {0} 框架依赖，但未找到随仓库携带的官方包：{1}。`n请把官方签名的 {0} {2} 放到 tools\WinJS\（SHA256 {3}），否则 build-signed.ps1 会拒绝构建。" -f $winjsFw.Name, $winjsPkgPath, $winjsFw.Version, $winjsFw.Sha256)
  }
  else {
    Write-Host ("WinJS 依赖：{0} >= {1}；官方包：tools\WinJS\{2}（构建时校验并复制到 dist\{3}\deps\）" -f $winjsFw.Name, $winjsFw.Version, $winjsFw.File, $platform)
  }
}

# ---- 生成文件末尾平台标记（所有平台一致：最后一行是 <!-- NOVS-PLATFORM: <平台> -->）----
$tpl = $tpl.TrimEnd() + "`r`n" + (Get-NovsXmlPlatformMarker -Platform $platform) + "`r`n"

$dir = Split-Path $Out -Parent
if (-not (Test-Path $dir)) { New-Item -ItemType Directory -Force -Path $dir | Out-Null }
[System.IO.File]::WriteAllText($Out, $tpl, (New-Object System.Text.UTF8Encoding($true)))

# ---- 写入自检：声明的依赖必须真的出现在文件里（防止一切静默失败）----
$written = [System.IO.File]::ReadAllText($Out)
$writtenHasDep = $written.Contains('PackageDependency')
if ($winjsDepWant) {
  if (-not $writtenHasDep) {
    throw '自检失败：声明了 WinJS 依赖，但写入的清单里没有 PackageDependency！'
  }
  [xml]$wx = $written
  $wnodes = @($wx.SelectNodes('//*[local-name()="PackageDependency"]') | Where-Object {
    $_.Name -eq $winjsFw.Name -and $_.MinVersion -eq $winjsFw.Version
  })
  if ($wnodes.Count -ne 1) {
    throw ("自检失败：清单缺少 {0} MinVersion={1} 的 PackageDependency（应为唯一一条）" -f $winjsFw.Name, $winjsFw.Version)
  }
}
elseif ($writtenHasDep) {
  throw '自检失败：未启用 WinJS（useWinJS=false / 未传 -UseWinJS），但生成的清单却含 PackageDependency（应用不使用 WinJS 时不应声明依赖）'
}
if (-not (Test-NovsPlatformMarker -Text $written -Platform $platform)) {
  throw ("自检失败：生成清单末尾缺少平台标记 {0}" -f (Get-NovsXmlPlatformMarker -Platform $platform))
}
try { $null = [xml]$written } catch { throw ("自检失败：生成的清单 XML 无法解析：{0}" -f $_.Exception.Message) }
Write-Host ("已生成 {0}（平台：{1}，末尾标记：{2}，WinJS 依赖：{3}）" -f $Out, $platform, (Get-NovsPlatformMarker -Platform $platform), $(if ($winjsDepWant) { '已声明' } else { '未声明' }))

# 资源自检：清单引用的图标必须存在
$assets = @($Platforms[$platform].AssetFiles)
$imgDir = Join-Path (Split-Path $Out -Parent) 'images'
$missing = @($assets | Where-Object { -not (Test-Path (Join-Path $imgDir $_)) })
if ($missing.Count -gt 0) {
  Write-Warning ("缺少清单引用的图标：{0}" -f ($missing -join ', '))
  Write-Warning '先运行 tools\make-icons.ps1（生成全平台资源并集），再注册。'
}
