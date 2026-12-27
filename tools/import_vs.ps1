<#
.SYNOPSIS
  导入 Visual Studio 已有工程：把 package.appxmanifest 转成本工具链可用的 AppxManifest.xml。

.DESCRIPTION
  两种模式（二选一）：

  模式 A（默认，就地散装调试）：
    在 VS 工程目录就地生成 AppxManifest.xml，工程目录随即变成“散装布局”，可直接
    register.ps1 -Src <工程目录> 注册运行；回到 VS 时删掉该文件即可。
    可用 -Name/-Publisher/-Version/-DisplayName 覆盖 Identity 与 ms-resource: 占位。
    并按 VS 工程根命名空间给出 WinJS 使用方式提示（UWP 本地库 / 8.x 框架引用）。

  模式 B（-ToToolchain，导入工具链）：
    解析 VS 清单（支持 Windows 8.0 / 8.1 / 10 三代命名空间），映射到 project.json
    （platform / name / publisher / version / displayName / capabilities.<平台> /
    win10MinVersion / useWinJS），能力名对照 tools\capabilities.ps1 目录校验，然后调用
    new-manifest.ps1 生成 src\AppxManifest.xml（UTF-8 BOM + 末尾平台标记 + 能力元素/
    命名空间自动选择 + 最低版本提醒，全套工具链约定）。
    -CopySources（需 -ToToolchain）：把现有 src\ 整体备份为 src-backup-<时间戳>\，
    再把 VS 工程网页资产（html/js/css/图片/字体/本地数据）复制进 src\（排除 bin\obj\.vs\Properties）。

  示例：
    powershell -File tools\import_vs.ps1 -ProjectDir "D:\MyApp\MyApp"                      # 模式 A：就地转清单
    powershell -File tools\import_vs.ps1 -ProjectDir "D:\MyApp\MyApp" -ToToolchain         # 模式 B：只分析+预览
    powershell -File tools\import_vs.ps1 -ProjectDir "D:\MyApp\MyApp" -ToToolchain -CopySources   # 导入工具链全流程
  模式 B 覆盖项：-Name/-Publisher/-Version/-DisplayName 同模式 A；win10 MinVersion 默认取
  VS 清单 TargetDeviceFamily，可用 -MinVersion 覆盖。

.NOTES
  模式 B 的清单生成走 new-manifest.ps1 全套机制（能力元素/命名空间、最低版本提醒、平台标记），
  不是手写转换 XML——保证与工具链其余校验（build-signed 包内自检）一致。
  模式 B 后构建要求 src\default.html 遵守工具链页面约定（外链 css/default.css、
  js/devconsole.js + js/main.js 位于 </body> 前、无内联脚本——Win10 本地上下文 CSP 禁止内联脚本），
  导入报告会逐项检查并提示；VS 图标名与本工具链不同，构建前请点 ② 生成图标或自行提供 src\images\。
 #>
param(
  # VS 工程根目录（含 package.appxmanifest）
  [Parameter(Mandatory = $true)][string]$ProjectDir,
  # 覆盖 Identity.Name（两种模式均生效）
  [string]$Name,
  # 覆盖 Identity.Publisher（两种模式均生效）
  [string]$Publisher,
  # 覆盖 Identity.Version（两种模式均生效）
  [string]$Version,
  # 覆盖显示名（两种模式均生效；模式 B 默认取 VS 清单 DisplayName）
  [string]$DisplayName,
  # 覆盖发布者显示名（模式 A：替换清单 PublisherDisplayName/ms-resource；模式 B：写入 project.json，
  # 默认取 VS 清单的 PublisherDisplayName，都没有则沿用现有值/Local Developer）
  [string]$PublisherDisplayName,
  # 模式 B：导入工具链（写 project.json + 生成 src\AppxManifest.xml）；不带则就地生成（模式 A）
  [switch]$ToToolchain,
  # 模式 B：备份现有 src\ 并把 VS 工程网页资产复制进 src\（需 -ToToolchain）
  [switch]$CopySources,
  # 模式 B：覆盖 win10 MinVersion（默认取 VS 清单 TargetDeviceFamily MinVersion）
  [string]$MinVersion = ''
)

$ErrorActionPreference = 'Stop'
$root = $PSScriptRoot

# ---- 定位并解析 package.appxmanifest（工程目录短/长路径均规整为长路径，避免 Substring 错位） ----
# 已导入过一次的目录（模式 B）只有我们生成的 AppxManifest.xml——同样接受为输入
if (-not (Test-Path -LiteralPath $ProjectDir -PathType Container)) { throw ("工程目录不存在：{0}" -f $ProjectDir) }
$manifestPath = Join-Path $ProjectDir 'package.appxmanifest'
if (-not (Test-Path -LiteralPath $manifestPath)) {
  $manifestPath = Join-Path $ProjectDir 'AppxManifest.xml'
}
if (-not (Test-Path -LiteralPath $manifestPath)) { throw ("未找到 {0}（或 AppxManifest.xml）—— 这不是 VS 的 UWP 工程目录？" -f (Join-Path $ProjectDir 'package.appxmanifest')) }
$manifestPath = (Get-Item -LiteralPath $manifestPath).FullName
$vsRoot = Split-Path $manifestPath -Parent

[xml]$m = Get-Content -LiteralPath $manifestPath -Raw -Encoding UTF8
$rootEl = $m.DocumentElement
$rootNs = [string]$rootEl.NamespaceURI
$isUwp = ($rootNs -eq 'http://schemas.microsoft.com/appx/manifest/foundation/windows10')

# ---- VS 限定名资产适配（SplashScreen.scale-400.png 等）----
# VS 工程惯用 .scale-400/.scale-200 限定名变体 + 清单引用逻辑名（如 SplashScreen.png），
# 依赖 resources.pri/MRT 运行时解析；本工具链不打 PRI（8.x 兼容 + 无 makepri），
# 部署按逻辑名直接找文件会 0x80070002。这里把最合适的变体复制为清单引用的逻辑名。
function Get-ManifestImageRefs {
  param([xml]$Manifest)
  $refs = New-Object System.Collections.Generic.List[string]
  foreach ($n in $Manifest.SelectNodes('//*[local-name()="VisualElements"]')) {
    foreach ($a in $n.Attributes) {
      $v = [string]$a.Value
      if (($a.Name -like '*Logo' -or $a.Name -eq 'Image') -and $v -and $v -notlike 'ms-resource:*') { $refs.Add($v) }
    }
  }
  foreach ($n in $Manifest.SelectNodes('//*[local-name()="SplashScreen"]')) {
    $v = [string]$n.Image
    if ($v) { $refs.Add($v) }
  }
  $props = $Manifest.SelectSingleNode('//*[local-name()="Properties"]')
  if ($props) {
    $lgNode = $props.SelectSingleNode('*[local-name()="Logo"]')
    if ($lgNode -and [string]$lgNode.InnerText) { $refs.Add([string]$lgNode.InnerText) }
  }
  return @($refs | Sort-Object -Unique)
}
function Provision-ScaledAsset {
  param([string]$BaseDir, [string]$RefPath)
  if (-not $RefPath) { return $null }
  $target = Join-Path $BaseDir $RefPath
  if (Test-Path -LiteralPath $target) { return $null }
  $dir = Split-Path $target -Parent
  $name = Split-Path $target -Leaf
  if (-not (Test-Path -LiteralPath $dir)) { return $null }
  $base = [System.IO.Path]::GetFileNameWithoutExtension($name)
  $ext = [System.IO.Path]::GetExtension($name)
  $variants = @(Get-ChildItem -LiteralPath $dir -File -ErrorAction SilentlyContinue | Where-Object { $_.Name -like ($base + '.scale-*' + $ext) })
  if ($variants.Count -eq 0) { return $null }
  $best = Get-BestVariant $variants
  Copy-Item -LiteralPath $best.FullName -Destination $target -Force
  return @{ From = $best.Name; To = $name }
}
function Get-BestVariant($variants) {
  $pref = @{ 'scale-200' = 5; 'scale-100' = 4; 'scale-125' = 3; 'scale-150' = 2; 'scale-400' = 1 }
  $best = $null; $bestScore = -1
  foreach ($v in $variants) {
    $score = 0
    foreach ($k in $pref.Keys) { if ($v.Name -like ('*' + $k + '*')) { $score = $pref[$k]; break } }
    if ($score -gt $bestScore) { $bestScore = $score; $best = $v }
  }
  if (-not $best) { $best = $variants[0] }
  return $best
}
function Get-IconSourceCandidate {
  # 为缺失的工具链图标挑源文件（优先“挑选+重命名”，不裁剪）：
  #   1) 同名文件（任意目录）；2) 同基名 scale 变体；3) 跨名同角色别名（VS 8.x 的 Logo.png 就是 150×150 磁贴）。
  # 返回 $null = 没有可重命名的候选（调用方再走裁剪/缩放生成）。
  param([string]$SrcDir, [string]$IconFile)
  $same = @(Get-ChildItem -LiteralPath $SrcDir -Recurse -File -Filter $IconFile -ErrorAction SilentlyContinue | Select-Object -First 1)
  if ($same.Count -gt 0) { return @{ File = $same[0]; Reason = '同名' } }
  $base = [System.IO.Path]::GetFileNameWithoutExtension($IconFile)
  $ext = [System.IO.Path]::GetExtension($IconFile)
  $variants = @(Get-ChildItem -LiteralPath $SrcDir -Recurse -File -ErrorAction SilentlyContinue | Where-Object { $_.Name -like ($base + '.scale-*' + $ext) })
  if ($variants.Count -gt 0) {
    $bv = Get-BestVariant $variants
    return @{ File = $bv; Reason = '同基名变体' }
  }
  $aliases = @()
  switch -Wildcard ($IconFile) {
    'Square150x150Logo.png' { $aliases = @('Logo.png', 'Logo.scale-*.png') }
    'Logo.png'              { $aliases = @('Square150x150Logo.png', 'Square150x150Logo.scale-*.png') }
    'Square30x30Logo.png'   { $aliases = @('SmallLogo.png', 'SmallLogo.scale-*.png') }
    'SmallLogo.png'         { $aliases = @('Square30x30Logo.png', 'Square30x30Logo.scale-*.png') }
  }
  foreach ($al in $aliases) {
    $cands = @(Get-ChildItem -LiteralPath $SrcDir -Recurse -File -Filter $al -ErrorAction SilentlyContinue)
    if ($cands.Count -gt 0) {
      $bv = Get-BestVariant $cands
      return @{ File = $bv; Reason = '跨名同角色' }
    }
  }
  return $null
}

# ---- 公共：Identity 覆盖（模式 A 用） ----
function Get-IdentityEl {
  $ns = New-Object System.Xml.XmlNamespaceManager($m.NameTable)
  $ns.AddNamespace('d', $rootNs)
  return $m.SelectSingleNode('//d:Identity', $ns)
}

if (-not $ToToolchain) {
  # ================= 模式 A：就地生成 AppxManifest.xml（散装布局） =================
  $id = Get-IdentityEl
  if ($Name) { $id.Name = $Name }
  if ($Publisher) { $id.Publisher = $Publisher }
  if ($Version) { $id.Version = $Version }

  if ($DisplayName) {
    foreach ($n in $m.SelectNodes('//*[@DisplayName]')) {
      if ($n.GetAttribute('DisplayName') -like 'ms-resource:*') { $n.SetAttribute('DisplayName', $DisplayName) }
    }
    $ns2 = New-Object System.Xml.XmlNamespaceManager($m.NameTable)
    $ns2.AddNamespace('d', $rootNs)
    foreach ($n in $m.SelectNodes('//d:Properties/d:DisplayName', $ns2)) {
      if ($n.InnerText -like 'ms-resource:*') { $n.InnerText = $DisplayName }
    }
  }
  if ($PublisherDisplayName) {
    foreach ($n in $m.SelectNodes('//*[@PublisherDisplayName]')) {
      if ($n.GetAttribute('PublisherDisplayName') -like 'ms-resource:*') { $n.SetAttribute('PublisherDisplayName', $PublisherDisplayName) }
    }
    $ns3 = New-Object System.Xml.XmlNamespaceManager($m.NameTable)
    $ns3.AddNamespace('d', $rootNs)
    foreach ($n in $m.SelectNodes('//d:Properties/d:PublisherDisplayName', $ns3)) {
      $n.InnerText = $PublisherDisplayName
    }
  }

  if ($m.FirstChild.NodeType -ne [System.Xml.XmlNodeType]::XmlDeclaration) {
    $decl = $m.CreateXmlDeclaration('1.0', 'utf-8', $null)
    $null = $m.InsertBefore($decl, $m.FirstChild)
  }

  $out = Join-Path $vsRoot 'AppxManifest.xml'
  $m.Save($out)
  Write-Host "已生成 $out"
  Write-Host "下一步：powershell -File tools\register.ps1 -Src `"$vsRoot`" -Launch"
  Write-Host '（回到 VS 时删掉该 AppxManifest.xml 即可；要把工程整体导入工具链请加 -ToToolchain）'

  $htmlFiles = @(Get-ChildItem -LiteralPath $vsRoot -Filter *.html -Recurse -ErrorAction SilentlyContinue)
  $winjsLocal = @($htmlFiles | Select-String -Pattern '/WinJS/' -List -ErrorAction SilentlyContinue)
  if ($winjsLocal.Count -gt 0) {
    if ($isUwp) {
      Write-Host '检测到页面引用本地 /WinJS/（应用内拷贝）：Windows 10/11 UWP 没有 WinJS 运行库，'
      Write-Host 'UWP 应用使用 WinJS 就必须把 WinJS JS 库随应用本地分发——保留工程内拷贝即可，不能改用框架包依赖。'
    }
    else {
      Write-Warning '检测到页面引用本地 /WinJS/（内置拷贝）：本工具链已改用随官方包携带框架依赖的方案。'
      Write-Warning '请删除工程内 WinJS 拷贝，页面改用框架引用（如 //Microsoft.WinJS.1.0/js/base.js、win81 为 //Microsoft.WinJS.2.0/js/base.js），'
      Write-Warning '清单声明对应 PackageDependency；用 tools\build-signed.ps1 -Platform <平台> -UseWinJS 构建会把官方包放入 dist\<平台>\deps\，install.ps1 缺失/过旧时先装。'
    }
  }
  $winjsFramework = @($htmlFiles | Select-String -Pattern '//Microsoft\.WinJS\.' -List -ErrorAction SilentlyContinue)
  if ($winjsFramework.Count -gt 0) {
    if ($isUwp) {
      Write-Warning '检测到页面使用 WinJS 框架引用（//Microsoft.WinJS.*）：Windows 10/11 UWP 没有 WinJS 运行库，'
      Write-Warning '清单不能声明 Microsoft.WinJS 框架包依赖（构建/部署会失败）。请把 WinJS JS 库随应用本地打包，页面改为相对路径引用。'
    }
    else {
      Write-Host '检测到页面使用 WinJS 框架引用（//Microsoft.WinJS.*）：请确认清单含对应 PackageDependency；'
      Write-Host '用 tools\build-signed.ps1 -Platform <平台> -UseWinJS 构建可校验并携带官方框架包（tools\WinJS\ 已随仓库提供）。'
    }
  }
  if ($isUwp) {
    $uwpWinjsDep = @($m.SelectNodes('//*[local-name()="PackageDependency"]') | Where-Object { ([string]$_.Name) -like 'Microsoft.WinJS*' })
    if ($uwpWinjsDep.Count -gt 0) {
      Write-Warning 'UWP 清单声明了 Microsoft.WinJS 框架包依赖：Windows 10/11 UWP 没有 WinJS 运行库，'
      Write-Warning '请从清单删除该 PackageDependency，并把 WinJS JS 库随应用本地打包（框架包方案仅适用于 win81/win8/win8rp）。'
    }
  }
  foreach ($ref in (Get-ManifestImageRefs -Manifest $m)) {
    $r = Provision-ScaledAsset -BaseDir $vsRoot -RefPath $ref
    if ($r) { Write-Host ('已用限定名变体补齐图标/初始屏幕：' + $r.From + ' → ' + $ref + '（本工具链不打 PRI，清单按逻辑名直接找文件）') }
  }
  return
}

# ================= 模式 B：导入工具链（-ToToolchain） =================
. (Join-Path $root 'platforms.ps1')
. (Join-Path $root 'capabilities.ps1')

# ---- 平台判定：按根命名空间 + Prerequisites ----
$platform = $null
$osLine = ''
if ($isUwp) {
  $platform = 'win10'
} elseif ($rootNs -like '*2013*') {
  $platform = 'win81'
} elseif ($rootNs -like '*2010*') {
  $pre = $rootEl.SelectSingleNode('//*[local-name()="Prerequisites"]')
  $osMin = ''
  if ($pre) { $osMin = [string]$pre.OSMinVersion }
  if ($osMin -like '6.2.0*') { $platform = 'win8rp' } else { $platform = 'win8' }
  $osLine = ('Prerequisites OSMinVersion={0}' -f $osMin)
}
if (-not $platform) { throw ("无法识别清单类型（根命名空间 {0}）" -f $rootNs) }

# ---- 身份与显示名 ----
$identity = Get-IdentityEl
if (-not $identity) { throw '清单缺少 Identity 元素' }
$name = $(if ($Name) { $Name } else { [string]$identity.Name })
$publisher = $(if ($Publisher) { $Publisher } else { [string]$identity.Publisher })
$version = $(if ($Version) { $Version } else { [string]$identity.Version })
$props = $rootEl.SelectSingleNode('//*[local-name()="Properties"]')
$displayName = ''
$publisherDisplayName = ''
if ($props) {
  $dnNode = $props.SelectSingleNode('*[local-name()="DisplayName"]')
  if ($dnNode) { $displayName = [string]$dnNode.InnerText }
  $pdn = $props.SelectSingleNode('*[local-name()="PublisherDisplayName"]')
  if ($pdn) { $publisherDisplayName = [string]$pdn.InnerText }
}
if ($DisplayName) { $displayName = $DisplayName }

# ---- StartPage ----
$appEl = $rootEl.SelectSingleNode('//*[local-name()="Application"]')
$startPage = ''
if ($appEl) { $startPage = [string]$appEl.GetAttribute('StartPage') }

# ---- 能力清单 ----
$vsCaps = @()
$capsNode = $rootEl.SelectSingleNode('//*[local-name()="Capabilities"]')
if ($capsNode) {
  foreach ($c in $capsNode.ChildNodes) {
    if ($c.NodeType -ne 'Element') { continue }
    $n = [string]$c.LocalName
    if ($n -eq 'Capability' -or $n -eq 'DeviceCapability') {
      $capName = [string]$c.GetAttribute('Name')
      if ($capName) { $vsCaps += [pscustomobject]@{ Element = $n; Name = $capName } }
    }
  }
}

# ---- WinJS 使用检测：清单依赖 + 页面框架引用 + 本地拷贝，三维交叉 ----
$manifestDeclaresWinJS = $false
$winjsDepName = ''
$deps = $rootEl.SelectSingleNode('//*[local-name()="Dependencies"]')
if ($deps) {
  foreach ($d in $deps.ChildNodes) {
    if ($d.NodeType -ne 'Element') { continue }
    if ([string]$d.LocalName -ne 'PackageDependency') { continue }
    $depName = [string]$d.Name
    if ($depName -like 'Microsoft.WinJS*') { $manifestDeclaresWinJS = $true; $winjsDepName = $depName }
  }
}
$htmlFiles = @(Get-ChildItem -LiteralPath $vsRoot -Recurse -File -Include *.html, *.htm -ErrorAction SilentlyContinue)
$winjsFrameworkRefs = @($htmlFiles | Select-String -Pattern '//Microsoft\.WinJS\.' -List -ErrorAction SilentlyContinue)
$winjsLocalRefs = @($htmlFiles | Select-String -Pattern '[/\\]WinJS[/\\]' -List -ErrorAction SilentlyContinue)
$winjsDirs = @(Get-ChildItem -LiteralPath $vsRoot -Recurse -Directory -Filter 'WinJS*' -ErrorAction SilentlyContinue)
$useWinJS = $false
$winjsVerdict = ''
if ($platform -eq 'win10') {
  # 业务事实：Windows 10/11 UWP 没有 WinJS 运行库——框架包依赖与框架引用都不可用；
  # 页面用本地 /WinJS/ 拷贝则可行（文件已随 -CopySources 复制），useWinJS 保持 false
  if ($manifestDeclaresWinJS) {
    Write-Warning ('UWP 清单声明了 ' + $winjsDepName + ' 框架包依赖：Windows 10/11 UWP 没有 WinJS 运行库，构建会失败；请删除该依赖。')
  }
  if ($winjsFrameworkRefs.Count -gt 0) {
    Write-Warning ('页面使用 WinJS 框架引用（//Microsoft.WinJS.*，' + $winjsFrameworkRefs.Count + ' 个文件）：UWP 不可用，请把 WinJS JS 库随应用本地打包并改为相对路径引用。')
  }
  if ($winjsLocalRefs.Count -gt 0 -or $winjsDirs.Count -gt 0) {
    Write-Host ('检测到本地 WinJS 拷贝（页面引用 ' + $winjsLocalRefs.Count + ' 处 / 本地目录 ' + $winjsDirs.Count + ' 个）：UWP 可用，已随 -CopySources 复制。')
  }
  $winjsVerdict = 'UWP：仅支持应用本地打包（检测到框架依赖/引用 ' + $(if ($manifestDeclaresWinJS -or $winjsFrameworkRefs.Count -gt 0) { '是→需整改' } else { '否' }) + '；本地拷贝 ' + $(if ($winjsLocalRefs.Count -gt 0 -or $winjsDirs.Count -gt 0) { '是→可用' } else { '否' }) + '）'
} else {
  # 页面实际引用是唯一事实：框架引用 → 需要依赖包；本地 /WinJS/ 拷贝 → WinJS 随应用分发，无需依赖包
  # （即便清单声明过依赖，也视为冗余——重新生成的清单不会再包含它）
  $usesFrameworkRef = ($winjsFrameworkRefs.Count -gt 0)
  $usesLocal = (($winjsLocalRefs.Count -gt 0) -or ($winjsDirs.Count -gt 0))
  $officialPkg = ''
  if ($Platforms[$platform].PSObject.Properties['WinJSPackage']) {
    $wpkg = $Platforms[$platform].WinJSPackage
    $officialPkg = $wpkg.Name + '（' + $wpkg.Version + '）'
  }
  if ($officialPkg) { Write-Host ('  官方框架包（' + $platform + '）：' + $officialPkg + ' —— useWinJS=true 时构建校验并携带到 dist\<平台>\deps\') }
  if ($usesFrameworkRef) {
    $useWinJS = $true
    if ($manifestDeclaresWinJS) {
      $winjsVerdict = '清单声明 + 页面框架引用一致 → useWinJS=true（构建校验并携带官方包 ' + $winjsDepName + '）'
    } else {
      $winjsVerdict = '页面使用 WinJS 框架引用（' + $winjsFrameworkRefs.Count + ' 个文件）但清单未声明 → 已自动 useWinJS=true，生成清单将补 PackageDependency'
    }
  } elseif ($usesLocal) {
    $useWinJS = $false
    $winjsVerdict = '页面使用本地 /WinJS/ 拷贝（WinJS 随应用一起打包分发）→ useWinJS=false，无需框架依赖' + $(if ($manifestDeclaresWinJS) { '；清单原声明 ' + $winjsDepName + ' 为冗余，重新生成的清单不会包含它' } else { '' })
  } elseif ($manifestDeclaresWinJS) {
    $useWinJS = $true
    $winjsVerdict = '清单声明 ' + $winjsDepName + ' 但页面未见引用 → 保持 useWinJS=true（可能运行时动态加载；确认未使用可手动改回 false）'
  } else {
    $winjsVerdict = '未检测到 WinJS 使用 → useWinJS=false'
  }
}

# ---- win10 最低版本 ----
$win10MinVersion = ''
$minPlaceholder = $false
if ($platform -eq 'win10') {
  if ($MinVersion) { $win10MinVersion = $MinVersion }
  else {
    foreach ($tdf in $rootEl.SelectNodes('//*[local-name()="TargetDeviceFamily"]')) {
      if ([string]$tdf.Name -eq 'Windows.Universal') { $win10MinVersion = [string]$tdf.MinVersion; break }
    }
    if (-not $win10MinVersion) {
      foreach ($tdf in $rootEl.SelectNodes('//*[local-name()="TargetDeviceFamily"]')) {
        $win10MinVersion = [string]$tdf.MinVersion; break
      }
    }
  }
  # VS 模板的 package.appxmanifest 惯用 MinVersion="10.0.0.0" 占位（实际最低版本由 VS 工程的
  # TargetPlatformMinVersion 决定、打包时才代入）——视为“未指定”，回落工具链默认 10.0.10240.0。
  if ($win10MinVersion -and $win10MinVersion.Trim() -eq '10.0.0.0') {
    $win10MinVersion = '10.0.10240.0'
    $minPlaceholder = $true
  }
}

# ---- 能力名对照工具链目录 ----
$known = @()
$unknown = @()
$catalog = Get-NovsCapabilitiesForPlatform -Platform $platform | ForEach-Object { $_.Name }
foreach ($c in $vsCaps) {
  if ($catalog -contains $c.Name) { $known += $c.Name }
  else { $unknown += ('{0}（<{1}>）' -f $c.Name, $c.Element) }
}
$known = @($known | Sort-Object -Unique)

# ---- 分析报告 ----
Write-Host '===== Visual Studio 工程导入分析（-ToToolchain）====='
Write-Host ('清单：' + $manifestPath)
Write-Host ('清单类型：' + $rootNs + $(if ($osLine) { ('（' + $osLine + '）') } else { '' }))
Write-Host ('目标平台：' + $platform + '（' + $Platforms[$platform].Label + '）')
Write-Host ('Identity：Name=' + $name + '  Publisher=' + $publisher + '  Version=' + $version)
Write-Host ('显示名：' + $displayName + '（PublisherDisplayName=' + $publisherDisplayName + '）')
Write-Host ('StartPage：' + $(if ($startPage) { $startPage } else { '（未声明）' }))
Write-Host ('WinJS 检测：' + $winjsVerdict)
Write-Host ('  明细：清单声明框架依赖=' + $manifestDeclaresWinJS + $(if ($winjsDepName) { '（' + $winjsDepName + '）' } else { '' }) + '；页面框架引用=' + $winjsFrameworkRefs.Count + ' 处；页面本地 /WinJS/ 引用=' + $winjsLocalRefs.Count + ' 处；本地 WinJS 目录=' + $winjsDirs.Count + ' 个 → useWinJS=' + $useWinJS)
if ($platform -eq 'win10') {
  if ($minPlaceholder) {
    Write-Host ('TargetDeviceFamily MinVersion：10.0.0.0（VS 模板占位，未指定实际最低版本）→ 使用工具链默认 10.0.10240.0；如需更高版本请用 -MinVersion 覆盖，MaxVersionTested 同样取工具链默认')
  } else {
    Write-Host ('TargetDeviceFamily MinVersion：' + $(if ($win10MinVersion) { $win10MinVersion } else { '（未声明，生成时用默认 10.0.10240.0）' }))
  }
}
Write-Host ('能力（可映射 ' + $known.Count + ' 项）：' + $(if ($known.Count) { $known -join ', ' } else { '（无）' }))
if ($unknown.Count) { Write-Warning ('未在工具链目录内的能力 ' + $unknown.Count + ' 项（不写入清单，需人工确认）：' + ($unknown -join ', ')) }
if ($platform -eq 'win10' -and $known.Count) {
  $ana = Get-NovsWin10MinVersionAnalysis -Names $known -CurrentMinVersion $(if ($win10MinVersion) { $win10MinVersion } else { '10.0.10240.0' })
  Write-Host ('能力要求最低版本：' + $ana.RequiredMinVersion + '（当前 ' + $ana.CurrentMinVersion + '）')
}

# ---- 页面约定检查（构建会强制；提前报告） ----
$srcPage = Join-Path $vsRoot $(if ($startPage) { $startPage } else { 'default.html' })
$pageNeeds = @()
if (Test-Path -LiteralPath $srcPage) {
  $pageText = Get-Content -LiteralPath $srcPage -Raw -Encoding UTF8
  $pageNeeds = @()
  if ($pageText -notlike '*href="css/default.css"*') { $pageNeeds += '<link rel="stylesheet" href="css/default.css" />' }
  if ($pageText -notlike '*src="js/devconsole.js"*') { $pageNeeds += '<script src="js/devconsole.js"></script>' }
  if ($pageText -notlike '*src="js/main.js"*') { $pageNeeds += '<script src="js/main.js"></script>（工程自己的入口逻辑可并入 main.js 或由其加载）' }
  if ($pageText -notlike '*id="bootbar"*') { $pageNeeds += 'id="bootbar"（启动自检横幅）' }
  if ($pageText -notlike '*id="runtime-table"*') { $pageNeeds += 'id="runtime-table"（运行环境表；main.js 会填充）' }
  if ($pageText -match '<script(?![^>]*src=)[^>]*>') { $pageNeeds += '移除内联 <script>（Win10 本地上下文 CSP 禁止）' }
  if ($pageNeeds.Count) {
    Write-Warning ('StartPage 与工具链页面约定不符（build-signed 会拦截），请调整 ' + $startPage + '：')
    foreach ($p in $pageNeeds) { Write-Warning ('  - ' + $p) }
    Write-Warning '最简做法：以本工具链 src\default.html 的骨架为模板（bootbar + main + runtime-table + </body> 前两个外链脚本），把工程内容放进去。'
  } else {
    Write-Host 'StartPage 符合工具链页面约定 ✓'
  }
} else {
  Write-Warning ('StartPage 文件不存在：' + $srcPage)
}
Write-Host ('图标：清单引用的图标缺失时会自动处理——VS 限定名变体按最优复制为逻辑名，仍缺的用 VS 工程图片自动裁剪/缩放生成（-CopySources 模式）；无源图时点 ② 生成图标 或自行提供 src\images\（' + ($Platforms[$platform].AssetFiles -join ', ') + '）')
Write-Host ('兼容性检查级别：' + $Platforms[$platform].CompatLevel + '（平台默认；构建可用 -CompatLevel 或 project.json 的 compatLevel 覆盖：ie10/ie11/edge/off）')

# ---- 写 project.json + 复制源码 + 生成清单 ----
$pjFile = Join-Path $root 'project.json'
$pj = Get-Content -LiteralPath $pjFile -Raw -Encoding UTF8 | ConvertFrom-Json
$pj.platform = $platform
$pj.name = $name
$pj.publisher = $publisher
$pj.version = $version
$pj.displayName = $displayName
# 发布者显示名：-PublisherDisplayName 覆盖 > VS 清单值 > project.json 现值 > 默认 Local Developer
$pdnFinal = $publisherDisplayName
if ($PublisherDisplayName) { $pdnFinal = $PublisherDisplayName }
if (-not $pdnFinal) {
  if ($pj.PSObject.Properties['publisherDisplayName'] -and $pj.publisherDisplayName) { $pdnFinal = [string]$pj.publisherDisplayName }
}
if (-not $pdnFinal) { $pdnFinal = 'Local Developer' }
$pj | Add-Member -NotePropertyName publisherDisplayName -NotePropertyValue $pdnFinal -Force
Write-Host ('PublisherDisplayName：' + $pdnFinal)
$pj | Add-Member -NotePropertyName useWinJS -NotePropertyValue $useWinJS -Force
$capsObj = $null
if ($pj.PSObject.Properties['capabilities']) { $capsObj = $pj.capabilities }
if (-not $capsObj) {
  $capsObj = New-Object System.Management.Automation.PSObject
  foreach ($k in @('win10', 'win81', 'win8', 'win8rp')) { $capsObj | Add-Member -NotePropertyName $k -NotePropertyValue @() -Force }
  $pj | Add-Member -NotePropertyName capabilities -NotePropertyValue $capsObj -Force
}
$capsObj | Add-Member -NotePropertyName $platform -NotePropertyValue $known -Force
# 页面约定：页面符合工具链骨架 → 'toolchain'（构建做全套检查）；否则 'custom'（构建只查平台硬约束）
$pageConvention = 'toolchain'
if ($pageNeeds.Count -gt 0) { $pageConvention = 'custom' }
$pj | Add-Member -NotePropertyName pageConvention -NotePropertyValue $pageConvention -Force
Write-Host ('页面约定：' + $pageConvention + $(if ($pageConvention -eq 'custom') { '（构建只检查平台硬约束：无内联脚本、脚本全部外链）' } else { '（构建做全套骨架检查）' }))
if ($platform -eq 'win10' -and $win10MinVersion) {
  $pj | Add-Member -NotePropertyName win10MinVersion -NotePropertyValue ([string]$win10MinVersion) -Force
}
$pj | ConvertTo-Json -Depth 6 | Set-Content -LiteralPath $pjFile -Encoding UTF8
Write-Host ('project.json 已更新（platform=' + $platform + '，能力 ' + $known.Count + ' 项）')

if ($CopySources) {
  $stamp = Get-Date -Format 'yyyyMMdd-HHmmss'
  $srcDir = [System.IO.Path]::GetFullPath((Join-Path $root '..\src'))
  # 工程目录就是 src 本身（重复导入/已导入工程）时：备份用复制而不是移动——
  # 若先 Move 再从 vsRoot 复制，vsRoot 已被搬空，会得到 0 个文件、StartPage/图标全部丢失（实测踩坑）
  $sameDir = ([System.IO.Path]::GetFullPath($vsRoot).TrimEnd('\') -eq $srcDir.TrimEnd('\'))
  $copyFrom = $vsRoot
  if (Test-Path -LiteralPath $srcDir) {
    $backup = [System.IO.Path]::GetFullPath((Join-Path $root ('..\src-backup-' + $stamp)))
    if ($sameDir) {
      Copy-Item -LiteralPath $srcDir -Destination $backup -Recurse -Force
      Write-Host ('已备份现有 src\（复制，原目录保留）→ ' + $backup)
    } else {
      Move-Item -LiteralPath $srcDir -Destination $backup
      Write-Host ('已备份现有 src\ → ' + $backup)
    }
  }
  if ($sameDir) { $copyFrom = $backup }
  $srcDir = (New-Item -ItemType Directory -Force -Path $srcDir).FullName
  # 白名单覆盖网页应用常见资产（含媒体/字体/数据文件）；清单文件按名排除（工具链会重新生成）
  # 未被复制的文件一律列入警告——不静默丢文件
  $copyExts = @('.html', '.htm', '.js', '.mjs', '.cjs', '.css', '.png', '.jpg', '.jpeg', '.gif', '.svg', '.webp', '.avif', '.bmp', '.ico', '.json', '.txt', '.xml', '.woff', '.woff2', '.ttf', '.otf', '.eot', '.map', '.wasm', '.webmanifest', '.mp3', '.mp4', '.wav', '.ogg', '.m4a', '.webm', '.mid', '.pdf', '.csv')
  $excludeNames = @('package.appxmanifest', 'AppxManifest.xml')
  $excludeDirs = @('bin', 'obj', '.vs', 'Properties', 'node_modules', '.git', 'bower_components')
  $skipped = New-Object System.Collections.Generic.List[string]
  $copied = 0
  Get-ChildItem -LiteralPath $copyFrom -Recurse -File -Force | ForEach-Object {
    $rel = $_.FullName.Substring($copyFrom.Length + 1)
    foreach ($seg in ($rel -split '\\')) { if ($excludeDirs -contains $seg) { return } }
    if ($excludeNames -contains $_.Name) { return }
    if ($copyExts -notcontains $_.Extension.ToLower()) {
      $skipped.Add($rel + '（扩展名 ' + $_.Extension.ToLower() + ' 不在白名单）')
      return
    }
    $dest = Join-Path $srcDir $rel
    $destDir = Split-Path $dest -Parent
    if (-not (Test-Path -LiteralPath $destDir)) { New-Item -ItemType Directory -Force -Path $destDir | Out-Null }
    Copy-Item -LiteralPath $_.FullName -Destination $dest -Force
    $copied++
  }
  Write-Host ('已复制 VS 工程网页资产 ' + $copied + ' 个文件 → src\')
  if ($skipped.Count -gt 0) {
    $preview = ($skipped | Select-Object -First 12) -join '；'
    Write-Warning ('未复制的文件 ' + $skipped.Count + ' 个（扩展名不在白名单）——如确需随包分发请告知工具链补充：' + $preview + $(if ($skipped.Count -gt 12) { ' 等' }))
  }
  # 入口页兜底：清单固定引用 default.html；若 src 里没有 default.html 但有 index.html（VS 常见入口），改名补位
  $defPage = Join-Path $srcDir 'default.html'
  if (-not (Test-Path -LiteralPath $defPage)) {
    $cand = Join-Path $srcDir 'index.html'
    if (Test-Path -LiteralPath $cand) {
      Move-Item -LiteralPath $cand -Destination $defPage
      Write-Host ('StartPage 适配：index.html → default.html（工具链清单固定引用 default.html；页内相对引用 css/js/images 同目录不受影响）')
    } else {
      Write-Warning 'src 里没有 default.html 也没有 index.html：请把入口页重命名为 default.html（清单固定引用它）'
    }
  }
  # 页面引用 js/devconsole.js 但 VS 工程没有该文件时，从 src-backup 取回工具链运行时
  $newPage = Join-Path $srcDir $(if ($startPage) { $startPage } else { 'default.html' })
  if ((Test-Path -LiteralPath $newPage) -and ((Get-Content -LiteralPath $newPage -Raw -Encoding UTF8) -like '*src="js/devconsole.js"*') -and -not (Test-Path -LiteralPath (Join-Path $srcDir 'js\devconsole.js'))) {
    $bkDev = $null
    if ($backup -and (Test-Path -LiteralPath (Join-Path $backup 'js\devconsole.js'))) { $bkDev = Join-Path $backup 'js\devconsole.js' }
    elseif (Test-Path -LiteralPath (Join-Path $root 'backup\js\devconsole.js')) { $bkDev = Join-Path $root 'backup\js\devconsole.js' }
    if ($bkDev) {
      $devDir = Join-Path $srcDir 'js'
      if (-not (Test-Path -LiteralPath $devDir)) { New-Item -ItemType Directory -Force -Path $devDir | Out-Null }
      Copy-Item -LiteralPath $bkDev -Destination (Join-Path $devDir 'devconsole.js') -Force
      Write-Host '已从备份取回工具链运行时文件 js\devconsole.js（页面引用了它）'
    } else {
      Write-Warning '页面引用 js/devconsole.js 但源里没有：请从任一 src-backup-*\js\devconsole.js 复制（应用内控制台）。'
    }
  }
  # 工具链清单引用 src\images\<Logo/SplashScreen 等>：缺文件时优先“挑选+重命名”（同名 → 同基名变体 →
  # 跨名同角色别名），都不行才用 VS 图片裁剪/缩放生成——本工具链不打 PRI，清单按逻辑名直接找文件
  # StartPage 约定：工具链清单固定 default.html；VS 工程入口可能是 index.html 等其它名字
  if ($startPage -and ($startPage -ne 'default.html')) {
    $oldPage = Join-Path $srcDir $startPage
    $newPage = Join-Path $srcDir 'default.html'
    if ((Test-Path -LiteralPath $oldPage) -and (-not (Test-Path -LiteralPath $newPage))) {
      Move-Item -LiteralPath $oldPage -Destination $newPage
      Write-Host ('StartPage 适配：' + $startPage + ' → default.html（工具链清单固定引用 default.html；页内相对引用 css/js/images 同目录不受影响）')
    } elseif (Test-Path -LiteralPath $newPage) {
      Write-Warning ('StartPage=' + $startPage + '，但 default.html 已存在：请自行决定保留哪个入口页，并确保 default.html 存在（清单固定引用它）')
    } else {
      Write-Warning ('StartPage=' + $startPage + ' 指向的文件不存在：请把入口页重命名为 default.html')
    }
  }
  $imgDir = Join-Path $srcDir 'images'
  if (-not (Test-Path -LiteralPath $imgDir)) { New-Item -ItemType Directory -Force -Path $imgDir | Out-Null }
  foreach ($af in $Platforms[$platform].AssetFiles) {
    $target = Join-Path $imgDir $af
    if (Test-Path -LiteralPath $target) { continue }
    $cand = Get-IconSourceCandidate -SrcDir $srcDir -IconFile $af
    if ($cand) {
      Copy-Item -LiteralPath $cand.File.FullName -Destination $target -Force
      Write-Host ('已挑选并重命名清单引用图标（' + $cand.Reason + '）：' + $cand.File.FullName.Substring($srcDir.Length + 1) + ' → images\' + $af)
    }
  }
  # 挑选+重命名后仍有缺失的工具链图标 → 最后才从 VS 工程里最合适的图片自动裁剪/缩放生成
  # （make-icons -SourceImage），已有文件用 -KeepExisting 保留不动；VS 没有任何可用图片时退回程序生成兜底
  $missingIcons = @($Platforms[$platform].AssetFiles | Where-Object { -not (Test-Path -LiteralPath (Join-Path $imgDir $_)) })
  if ($missingIcons.Count -gt 0) {
    $srcCand = $null
    foreach ($c in @('Square150x150Logo.png', 'Logo.png', 'Square44x44Logo.png', 'SplashScreen.png')) {
      $cand2 = Join-Path $imgDir $c
      if (Test-Path -LiteralPath $cand2) { $srcCand = $cand2; break }
    }
    if (-not $srcCand) {
      $any = @(Get-ChildItem -LiteralPath $srcDir -Recurse -File -Filter '*.png' -ErrorAction SilentlyContinue | Sort-Object Length -Descending | Select-Object -First 1)
      if ($any.Count -gt 0) { $srcCand = $any[0].FullName }
    }
    $miArgs = @{ Out = $imgDir; KeepExisting = $true }
    $srcNote = '程序生成兜底'
    if ($srcCand) { $miArgs.SourceImage = $srcCand; $srcNote = '源：' + $srcCand.Substring($srcDir.Length + 1) }
    & (Join-Path $root 'make-icons.ps1') @miArgs
    $after = @($Platforms[$platform].AssetFiles | Where-Object { -not (Test-Path -LiteralPath (Join-Path $imgDir $_)) })
    if ($after.Count -eq 0) {
      Write-Host ('已自动生成缺失图标：' + ($missingIcons -join ', ') + '（' + $srcNote + '）')
    } else {
      Write-Warning ('图标仍有缺失：' + ($after -join ', '))
    }
  }
}

$nmArgs = @{ Platform = $platform; Name = $name; Publisher = $publisher; Version = $version; DisplayName = $displayName }
if ($known.Count -gt 0) { $nmArgs.Capabilities = $known }
if ($platform -eq 'win10' -and $win10MinVersion) { $nmArgs.MinVersion = $win10MinVersion }
if ($useWinJS) { $nmArgs.UseWinJS = $true }
& (Join-Path $root 'new-manifest.ps1') @nmArgs
Write-Host '===== 导入完成：可按 ③ 注册并启动 / ④ 打包 .appx 继续工具链流程 ====='
