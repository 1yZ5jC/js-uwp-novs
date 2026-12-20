<#
.SYNOPSIS
  按目标平台生成 AppxManifest.xml —— 清单是“生成物”，不要手改：
  改 project.json / 传参 / 或用 tools\gui.ps1，然后重新生成。

.EXAMPLE
  new-manifest.ps1 -Platform win81                    # 面向 Windows 8.1
  new-manifest.ps1 -Platform win8 -UseWinJS           # 8.0 形状 + WinJS 1.0 框架依赖
 #>
param(
  [ValidateSet('win10', 'win81', 'win8')][string]$Platform,
  [string]$Name,
  [string]$Publisher,
  [string]$Version,
  [string]$DisplayName,
  [string]$PublisherDisplayName,
  [string]$Bg,
  # 应用真的使用 WinJS 时才声明框架包依赖（默认不声明）
  [switch]$UseWinJS,
  [string]$WinJSMinVersion = '1.0.9200.20498',
  [string]$Out = (Join-Path $PSScriptRoot '..\src\AppxManifest.xml')
)

$ErrorActionPreference = 'Stop'

$projFile = Join-Path $PSScriptRoot 'project.json'
$proj = $null
if (Test-Path $projFile) { $proj = Get-Content $projFile -Raw -Encoding UTF8 | ConvertFrom-Json }

function Pick($cli, $json, $default) {
  if ($cli) { return $cli }
  if ($json) { return $json }
  return $default
}

$platform   = Pick $Platform  $proj.platform  'win10'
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
       本模板 = 纯 Windows 8.0 目标：6.2.1/6.2.1（8.0 RTM 的正确声明，
       逐项对照 VS2012 的 Win8 模板与真实 Win8.0 应用样本）。
       注意：6.3.0 的 MaxVersionTested 声明在 Win8.0 机器上会部署失败
       （0x80073CF9/0x8007000D，用户实测）——8.0 目标不要写 6.3.0；
       在 Win10/Server 上验证 8.x 形状请选 win81 平台。 -->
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
}

foreach ($pair in @(
  @('__NAME__', $name), @('__PUBLISHER__', $publisher), @('__VERSION__', $version),
  @('__DISPLAY__', $display), @('__PUBDISPLAY__', $pubDisplay), @('__BG__', $bg)
)) {
  $tpl = $tpl.Replace($pair[0], [string]$pair[1])
}

# ---- 可选：WinJS 1.0 框架包依赖（应用真的使用 WinJS 时才声明）----
# 坑：参数 $UseWinJS 与局部变量仅大小写不同（PowerShell 大小写不敏感），自引用会覆盖，
# 因此逻辑变量一律用 $winjsDep* 命名，绝不触碰参数槽。
$winjsDepWant = $false
if ($PSBoundParameters.ContainsKey('UseWinJS')) { $winjsDepWant = [bool]$UseWinJS }
elseif ($proj -and $null -ne $proj.useWinJS) { $winjsDepWant = [bool]$proj.useWinJS }

if ($winjsDepWant) {
  # 框架包按平台选择：8.0 → WinJS 1.0（与真实 WinJS 1.0 应用一致）；8.1 → WinJS 2.0
  $winjsFw = switch ($platform) {
    'win81' { @{ Name = 'Microsoft.WinJS.2.0'; Min = '1.0.9600.20718' } }
    default { @{ Name = 'Microsoft.WinJS.1.0'; Min = $WinJSMinVersion } }
  }
  $depLine = '    <PackageDependency Name="' + $winjsFw.Name + '" MinVersion="' + $winjsFw.Min + '" />'
  if ($platform -eq 'win10') {
    $tpl = $tpl.Replace('</Dependencies>', $depLine + "`n  </Dependencies>")
  }
  else {
    # 8.x 清单架构顺序：Dependencies 放在 Applications/Capabilities 之后（对照真实 8.0 应用 RECRUITCO）
    $tpl = $tpl.Replace('</Package>', ("  <Dependencies>`n" + $depLine + "`n  </Dependencies>`n</Package>"))
  }
  if (-not (Get-AppxPackage -Name $winjsFw.Name -ErrorAction SilentlyContinue)) {
    Write-Warning ("已声明 {0} 框架依赖，但本机未安装该框架包：注册会因依赖缺失而失败。`n参考：真实 8.x 应用在 default.html 里用框架引用——<script src=`"//Microsoft.WinJS.1.0/js/base.js`">" -f $winjsFw.Name)
  }
}

$dir = Split-Path $Out -Parent
if (-not (Test-Path $dir)) { New-Item -ItemType Directory -Force -Path $dir | Out-Null }
[System.IO.File]::WriteAllText($Out, $tpl, (New-Object System.Text.UTF8Encoding($true)))

# ---- 写入自检：声明的依赖必须真的出现在文件里（防止一切静默失败）----
$writtenHasDep = ([System.IO.File]::ReadAllText($Out)).Contains('PackageDependency')
if ($winjsDepWant -and -not $writtenHasDep) {
  Write-Warning '自检失败：声明了 WinJS 依赖，但写入的清单里没有 PackageDependency！'
}
Write-Host ("已生成 {0}（平台：{1}，WinJS 依赖：{2}）" -f $Out, $platform, $(if ($winjsDepWant) { '已声明' } else { '未声明' }))

# 资源自检：清单引用的图标必须存在
$assets = switch ($platform) {
  'win10' { @('Square44x44Logo.png', 'Square150x150Logo.png', 'StoreLogo.png', 'SplashScreen.png') }
  'win81' { @('Square150x150Logo.png', 'Square30x30Logo.png', 'StoreLogo.png', 'SplashScreen.png') }
  'win8'  { @('Logo.png', 'SmallLogo.png', 'StoreLogo.png', 'SplashScreen.png') }
}
$imgDir = Join-Path (Split-Path $Out -Parent) 'images'
$missing = @($assets | Where-Object { -not (Test-Path (Join-Path $imgDir $_)) })
if ($missing.Count -gt 0) {
  Write-Warning ("缺少清单引用的图标：{0}" -f ($missing -join ', '))
  Write-Warning '先运行 tools\make-icons.ps1（生成全平台资源并集），再注册。'
}
