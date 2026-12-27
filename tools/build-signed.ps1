<#
.SYNOPSIS
  全平台统一的一键构建入口（win10 / win81 / win8 / win8rp）：
  回写 project.json → 清理残留生成物 → 共用页 default.html 自检 →
  new-manifest.ps1 生成带末尾平台标记的清单 → 全部 js/html/css 补 UTF-8 BOM →
  清单校验 → 8.x 目标运行 check-80compat.ps1 → 纯 PowerShell pack.ps1（classic，不用 makeappx）→
  signtool 签名（按宿主架构自动选 x64 / x86；可选公开时间戳服务器副署 RFC 3161 → 兼容 /t 回退）→
  包内逐项自检（清单/平台标记/版本/BOM/无 PRI 等）→
  产出 dist\<平台>\（含 appx、dev.cer、install.ps1、dump-logs.ps1、带平台标记的 测试指引.txt）。

  Windows 8.0 / Win8RP 不再有单独构建流程：它们只是 -Platform 的两个取值，
  与 win81 / win10 共用同一套打包、签名、自检与交付目录约定。
  Windows 10/11 UWP 没有 WinJS 运行库：win10 不能使用 -UseWinJS（会明确报错）；
  WinJS 框架包依赖方案仅适用于 win81 / win8 / win8rp。
.DESCRIPTION
  8.x 目标（win81 / win8 / win8rp）必须无 resources.pri——8.0 接受无 PRI 包（实测），
  而 makepri 28000 生成的 10.0 版 PRI 会被 8.0 拒绝（0x80073B1F“未找到 ResourceMap”，实测）。
  8.x 目标同样必须给 js/html/css 补 UTF-8 BOM（注册期预编译 JS 字节码必需）。
.EXAMPLE
  powershell -File tools\build-signed.ps1 -Platform win10
  powershell -File tools\build-signed.ps1 -Platform win8 -Version 1.2.9.0
  powershell -File tools\build-signed.ps1 -Platform win8rp -UseWinJS
  powershell -File tools\build-signed.ps1 -Platform win10 -Timestamp
  powershell -File tools\build-signed.ps1 -Platform win10 -Capabilities confirmAppClose -MinVersion 10.0.15063.0
  # -UseWinJS：应用真的使用 WinJS 时声明框架包依赖（仅 win81/win8/win8rp）→ 校验 tools\WinJS\ 官方包
  #            （身份/版本/SHA256/签名）→ 随交付目录复制到 dist\<平台>\deps\（install.ps1 在目标机缺失/过旧时先安装）
  # -Timestamp：签名时用默认公开服务器（http://timestamp.digicert.com）副署 RFC 3161 时间戳；
  #             -TimestampServer <url> 可指定服务器（隐含启用）；不传则保持裸签名、不联网。
  # -MinVersion：仅 win10；提升 TargetDeviceFamily MinVersion（写入 project.json 的 win10MinVersion 并传给 new-manifest.ps1）。
  #             不传时读取 project.json 的 win10MinVersion；仍没有则用默认 10.0.10240.0。所选能力要求更高时构建会先提醒。
  # -AllowInsiderDowngrade：仅 win10；Insider Preview 开发选项——解锁全部能力、MinVersion 可设 9841–26100（可上移
  #             一个大版本到 Windows 11 新功能集 / 下探旧版 Technical Preview），并把能力最低版本不足改为
  #             开发提醒（不要求提升）；同时写入 project.json 的 win10InsiderDowngrade。仅用于 Insider Preview 开发测试。
 #>
param(
  # 不传则用 tools\project.json 的 platform；可选 win10 | win81 | win8 | win8rp
  [ValidateSet('win10', 'win81', 'win8', 'win8rp')][string]$Platform,
  # 不传则用 tools\project.json 的 version（GUI/命令行共用同一版本号，避免清单与文件名不一致）
  [string]$Version,
  # 可选：本次构建覆盖发布者（Identity Publisher；不写回 project.json）。
  # 构建会按该发布者自动解析/生成匹配主题的签名证书（主题必须与发布者一致）。
  [string]$Publisher,
  # 可选：覆盖发布者显示名（清单 <PublisherDisplayName>；不传则用 project.json 的 publisherDisplayName，
  # 再没有用默认 Local Developer）。
  [string]$PublisherDisplayName,
  # 应用能力（权限）声明：能力名列表（可逗号分隔）；传参时覆盖 project.json 的 capabilities.<平台>。
  # 不传则用 project.json（GUI 权限管理面板按平台写入）。名称必须在 tools\capabilities.ps1 目录内。
  [string[]]$Capabilities,
  # （仅 win10）提升 TargetDeviceFamily MinVersion（如 10.0.15063.0）；同时写入 project.json 的 win10MinVersion。
  # 不传则读 project.json 的 win10MinVersion，再没有则用默认 10.0.10240.0。
  [string]$MinVersion = '',
  # （仅 win10）Insider Preview 开发选项：解锁全部能力、MinVersion 可设 9841–26100（下探旧预览构建 / 上移一个大版本），
  # 并把“能力最低版本不足”改为开发提醒（不要求提升）；同时写入 project.json 的 win10InsiderDowngrade。
  # 不传则沿用 project.json 的 win10InsiderDowngrade。仅用于面向较旧 Insider Preview 构建的开发测试。
  [switch]$AllowInsiderDowngrade,
  # 应用真的使用 WinJS 时才声明框架包依赖（同时回写 project.json 的 useWinJS；仅 win81/win8/win8rp，win10 会报错）
  [switch]$UseWinJS,
  # 兼容性检查级别覆盖：all（全部规则最严）｜ off（跳过）｜ 数字（直接指定包目标最低 Windows
  # 构建号，如 10240/15063/17763）。不传则读 project.json 的 compatLevel（空=跟随平台：
  # win8=9200、win8rp=8400、win81=9600、win10=清单 MinVersion 的构建段，EdgeHTML 12-18 随版本对应）
  [string]$CompatLevel = '',
  # 签名时通过公开时间戳服务器副署时间戳（不传则裸签名；显式传 -TimestampServer 也会启用）
  [string]$TimestampServer = '',
  [switch]$Timestamp
)

$ErrorActionPreference = 'Stop'
$root = Split-Path $PSScriptRoot -Parent   # 项目根（js-uwp-novs）；$PSScriptRoot = tools
. (Join-Path $PSScriptRoot 'platforms.ps1')
. (Join-Path $PSScriptRoot 'winjs.ps1')     # WinJS 官方框架包校验/依赖辅助
. (Join-Path $PSScriptRoot 'capabilities.ps1')  # 应用能力（权限）目录 / 清单生成 / 自检
. (Join-Path $PSScriptRoot 'certmgmt.ps1')  # 按发布者解析/生成匹配主题的签名证书（Get-NovsSigningCertificate）
. (Join-Path $PSScriptRoot 'arch.ps1')     # Get-NovsHostArch / Find-NovsSigntool（x64 / ia32 双架构）
$hostArch = Get-NovsHostArch               # 32 位 PowerShell/ia32 Windows → x86；64 位 → x64

# ---- 0) 平台/版本：缺省读 project.json，回写保持一致 ----
$pjFile = Join-Path $PSScriptRoot 'project.json'
$pj = $null
if (Test-Path $pjFile) { $pj = Get-Content $pjFile -Raw -Encoding UTF8 | ConvertFrom-Json }
if (-not $Platform) {
  if ($pj -and $pj.platform) { $Platform = [string]$pj.platform } else { $Platform = 'win10' }
}
if (-not $Platforms.Contains($Platform)) {
  throw ("Platform 不合法：'{0}'（可选：{1}）" -f $Platform, (@($Platforms.Keys) -join ', '))
}
$pf = $Platforms[$Platform]
if (-not $Version) {
  if ($pj -and $pj.version) { $Version = [string]$pj.version } else { $Version = '1.0.0.0' }
}
if ($Version -notmatch '^\d+(\.\d+){3}$') { throw "Version 不合法：'$Version'（四段数字，如 1.2.0.0）" }

if (-not $pj) {
  $pj = [pscustomobject]@{
    platform = $Platform; name = 'NoVS.JSUWP.Demo'; publisher = 'CN=NoVS JS UWP Demo'
    version = $Version; displayName = 'NoVS JS UWP Demo'; publisherDisplayName = 'Local Developer'
    bg = '#1f2430'; useWinJS = $false
  }
}
$pj.platform = $Platform
$pj.version = $Version
if ($PSBoundParameters.ContainsKey('UseWinJS')) {
  $pj | Add-Member -NotePropertyName useWinJS -NotePropertyValue ([bool]$UseWinJS) -Force
}
$useWinjsWanted = $false
if ($pj.useWinJS) { $useWinjsWanted = [bool]$pj.useWinJS }

# ---- 0) win10 最低系统版本：-MinVersion > project.json 的 win10MinVersion > 默认 10.0.10240.0 ----
$win10MinVersion = ''
$win10MaxVersion = ''
$insiderDowngrade = $false
if ($PSBoundParameters.ContainsKey('AllowInsiderDowngrade')) {
  $insiderDowngrade = [bool]$AllowInsiderDowngrade
  if ($Platform -eq 'win10') { $pj | Add-Member -NotePropertyName win10InsiderDowngrade -NotePropertyValue $insiderDowngrade -Force }
}
elseif ($pj.PSObject.Properties['win10InsiderDowngrade'] -and $pj.win10InsiderDowngrade) {
  $insiderDowngrade = [bool]$pj.win10InsiderDowngrade
}
if ($Platform -ne 'win10' -and $PSBoundParameters.ContainsKey('AllowInsiderDowngrade') -and $AllowInsiderDowngrade) {
  throw ("-AllowInsiderDowngrade 仅适用于 win10 平台（当前平台 {0} 使用 Prerequisites 固定 OS 区间）" -f $Platform)
}
if ($Platform -eq 'win10') {
  $minRaw = ''
  if ($PSBoundParameters.ContainsKey('MinVersion') -and $MinVersion) {
    $minRaw = $MinVersion.Trim()
    $win10MinVersion = Resolve-NovsWin10MinVersion -MinVersion $minRaw -AllowInsiderDowngrade:$insiderDowngrade
    $pj | Add-Member -NotePropertyName win10MinVersion -NotePropertyValue $win10MinVersion -Force
  }
  else {
    if ($pj.PSObject.Properties['win10MinVersion'] -and $pj.win10MinVersion) { $minRaw = ([string]$pj.win10MinVersion).Trim() }
    $win10MinVersion = Resolve-NovsWin10MinVersion -MinVersion $minRaw -AllowInsiderDowngrade:$insiderDowngrade
  }
  $win10MaxVersion = Get-NovsWin10MaxVersionTested
  if ($insiderDowngrade -and ([version]$win10MinVersion).CompareTo([version]$win10MaxVersion) -gt 0) { $win10MaxVersion = $win10MinVersion }
}
elseif ($PSBoundParameters.ContainsKey('MinVersion') -and $MinVersion) {
  throw ("-MinVersion 仅适用于 win10 平台（当前平台 {0} 使用 Prerequisites 固定 OS 区间）" -f $Platform)
}

# ---- 0a) 平台/WinJS 校验（写 project.json 之前）：win10 UWP 没有 WinJS 运行库，拒绝框架依赖 ----
if ($useWinjsWanted -and (-not [bool]$pf.SupportsWinJS -or -not $pf.WinJSPackage)) {
  $why = '该平台不支持 WinJS 框架包依赖'
  if ($pf.WinJSUnsupportedReason) { $why = [string]$pf.WinJSUnsupportedReason }
  throw ("平台 {0} 不能启用 WinJS 框架依赖：{1}。`n  若从 WinJS 平台切回 win10，请传 -UseWinJS:`$false（或先把 project.json 的 useWinJS 改为 false）；`n  win10/UWP 若确实要用 WinJS，请把 WinJS JS 库随应用本地打包（不能声明 PackageDependency）。" -f $Platform, $why)
}
$pj | ConvertTo-Json | Set-Content $pjFile -Encoding UTF8

# ---- 0a-2) 应用能力（权限）列表：-Capabilities 覆盖 > project.json 的 capabilities.<平台> ----
$capsWanted = @()
if ($PSBoundParameters.ContainsKey('Capabilities') -and $Capabilities) {
  $capsWanted = @($Capabilities | ForEach-Object { $_ -split ',' } | ForEach-Object { $_.Trim() } | Where-Object { $_ })
}
if ($capsWanted.Count -eq 0 -and $pj.PSObject.Properties['capabilities']) {
  $capsObj = $pj.capabilities
  $platProp = $capsObj.PSObject.Properties[$Platform]
  if ($platProp -and $platProp.Value) { $capsWanted = @($platProp.Value | ForEach-Object { ([string]$_).Trim() } | Where-Object { $_ }) }
}
# 去重（保持顺序）+ 早校验（未知/不适用能力在生成清单前即报错）
$capSeenB = @{}
$capDedup = @()
foreach ($cn in $capsWanted) {
  if (-not $capSeenB.ContainsKey($cn)) { $capSeenB[$cn] = $true; $capDedup += $cn }
}
$capsWanted = $capDedup
if ($capsWanted.Count -gt 0) {
  foreach ($cn in $capsWanted) {
    $entry = Get-NovsCapabilityEntry -Name $cn
    if (-not $entry) { throw ("未知能力：'{0}'（可用能力见 tools\capabilities.ps1 目录 / GUI 权限管理面板）" -f $cn) }
    $gen = Get-NovsPlatformGeneration -Platform $Platform
    if (-not (Test-NovsGenerationAtLeast -PlatformGen $gen -MinGen $entry.Gen)) {
      throw ("能力 {0} 不适用于平台 {1}（{2} 起才支持）" -f $cn, $Platform, $entry.Gen)
    }
  }
  Write-Host ("应用能力（{0} 项）：{1}" -f $capsWanted.Count, ($capsWanted -join ', '))
}
else {
  Write-Host '应用能力：未声明（如需权限管理请用 GUI“权限管理”面板或 -Capabilities）'
}

# ---- 0a-3) win10 能力最低版本分析：不足时明确提醒并给出提升途径（不静默拦截；提升后重新生成清单生效）----
$minAnalysis = $null
if ($Platform -eq 'win10') {
  $minAnalysis = Get-NovsWin10MinVersionAnalysis -Names $capsWanted -CurrentMinVersion $win10MinVersion -AllowInsiderDowngrade:$insiderDowngrade
  Write-Host ("Windows 10 最低版本：MinVersion={0}（{1}）；MaxVersionTested {2}；所选能力要求最低 {3}（{4}）" -f $win10MinVersion, (Get-NovsWin10VersionLabel -Version $win10MinVersion), $win10MaxVersion, $minAnalysis.RequiredMinVersion, (Get-NovsWin10VersionLabel -Version $minAnalysis.RequiredMinVersion))
  $hostOs = Get-NovsWin10HostOsInfo
  $hostCmp = ''
  try {
    if (([version]$hostOs.Version).CompareTo([version]$win10MinVersion) -ge 0) { $hostCmp = ' ≥ MinVersion（本机满足安装前提）' } else { $hostCmp = ' < MinVersion（本机低于目标包最低版本，安装会被拒绝）' }
  } catch { }
  Write-Host ("版本提示：本机 OS {0}（{1}）{2}" -f $hostOs.Version, $hostOs.Caption, $hostCmp)
  if ($insiderDowngrade) {
    Write-Host '已启用 Insider Preview 开发选项（win10InsiderDowngrade）：解锁全部能力、MinVersion 可设 9841–26100（可上移一个大版本到 Windows 11 新功能集），仅用于 Insider Preview 开发测试。'
  }
  if ($minAnalysis.NeedsRaise) {
    Write-Warning (Get-NovsWin10MinVersionWarningText -Analysis $minAnalysis)
  }
}

# ---- 0b) 时间戳参数解析（早失败）：不传则裸签名；-Timestamp 用默认公开服务器；-TimestampServer 指定并启用 ----
$serverSpecified = $PSBoundParameters.ContainsKey('TimestampServer')
$timestampUrl = Resolve-NovsTimestampSetting -Timestamp:$Timestamp -TimestampServer $TimestampServer -ServerSpecified:$serverSpecified

Write-Host ("宿主架构：{0}（打包：纯 PowerShell pack.ps1，不用 makeappx；签名：signtool {0} 版）" -f $hostArch)
Write-Host ("目标平台：{0}（{1}）  版本：{2}" -f $Platform, $pf.Label, $Version)
Write-Host ("时间戳：{0}" -f $(if ($timestampUrl) { ('{0}（RFC 3161，失败回退兼容 /t）' -f $timestampUrl) } else { '未启用（如需公开时间戳副署传 -Timestamp 或 -TimestampServer <url>）' }))

# ---- 0b) WinJS 官方包校验（仅应用真的使用 WinJS 时）：早失败，避免产出缺依赖的包 ----
$winjsMeta = $null
$winjsPkgInfo = $null
if ($useWinjsWanted) {
  $winjsMeta = $pf.WinJSPackage
  $winjsSrcPkg = Join-Path (Join-Path $PSScriptRoot 'WinJS') $winjsMeta.File
  $winjsPkgInfo = Test-NovsWinJSPackage -Path $winjsSrcPkg -Meta $winjsMeta
  $winjsSigText = if ($winjsPkgInfo.SignatureOk) { 'Valid（Microsoft Corporation）' } else { ('{0}（SHA256 锁定为官方原包）' -f $winjsPkgInfo.SignatureStatus) }
  Write-Host ("  WinJS 官方包校验通过：{0} {1}（{2} 字节，SHA256 {3}，签名 {4}）" -f $winjsPkgInfo.Name, $winjsPkgInfo.Version, $winjsPkgInfo.Size, $winjsPkgInfo.Sha256, $winjsSigText)
}

$srcDir = Join-Path $root 'src'

# ---- 1) 清理历史调试残留（全平台一致；8.x 包不得夹带 PRI / priconfig / 旧 Win8 专用页）----
foreach ($stale in @('resources.pri', 'priconfig.xml', 'default-win8.html')) {
  $p = Join-Path $srcDir $stale
  if (Test-Path $p) {
    Remove-Item $p -Force
    Write-Host ("  清理残留/旧生成物：src\{0}" -f $stale)
  }
}
$metaDir = Join-Path $srcDir 'microsoft.system.package.metadata'
if (Test-Path $metaDir) { Remove-Item $metaDir -Recurse -Force }
$staleWinJS = Join-Path $srcDir 'WinJS'
$htmlNow = [System.IO.File]::ReadAllText((Join-Path $srcDir 'default.html'), [System.Text.Encoding]::UTF8)
$htmlNowCheck = [regex]::Replace($htmlNow, '(?s)<!--.*?-->', '')
if (Test-Path $staleWinJS) {
  # 新方案不再把 WinJS 库拷进 src\WinJS；页面若还引用 /WinJS/ 内置拷贝路径则明确报错要求迁移。
  if ($htmlNowCheck -match '/WinJS/') {
    throw '检测到旧版内置拷贝：src\WinJS 仍被 default.html 引用（/WinJS/...）。该方式已废弃：请删除 src\WinJS，改用官方框架引用（//<PackageDependency Name>/js/base.js 等）并以 -UseWinJS 构建，官方包会自动放入 dist\<平台>\deps\。'
  }
  Remove-Item $staleWinJS -Recurse -Force
  Write-Host '  清理旧版内置拷贝残留：src\WinJS（新方案改为随交付携带官方框架包）'
}
if (-not $useWinjsWanted -and $htmlNowCheck -match '//Microsoft\.WinJS\.') {
  if ([bool]$pf.SupportsWinJS) {
    Write-Warning '页面引用了 WinJS 框架 URI（//Microsoft.WinJS...），但 project.json 的 useWinJS=false（且未传 -UseWinJS）：清单不会声明框架依赖，注册/安装会找不到 WinJS。'
  }
  else {
    Write-Warning '页面引用了 WinJS 框架 URI（//Microsoft.WinJS...），但当前 win10（UWP）没有 WinJS 运行库，清单不能声明 WinJS 框架包依赖；UWP 应用若确实要用 WinJS，请把 WinJS JS 库随应用本地打包。'
  }
}
if ($useWinjsWanted) {
  # 仅提示不拦截：可能由外部脚本动态加载，但常规用法应在页面外链框架 URI（//包名/js/base.js）。
  $winjsUriNeedle = '//' + [string]$winjsMeta.Name + '/'
  $srcTexts = @($htmlNowCheck)
  $srcTexts += @(Get-ChildItem $srcDir -Recurse -Include *.js -File | ForEach-Object { [System.IO.File]::ReadAllText($_.FullName, [System.Text.Encoding]::UTF8) })
  $winjsUriUsed = $false
  foreach ($srcText in $srcTexts) {
    if ($srcText -and $srcText.IndexOf($winjsUriNeedle, [System.StringComparison]::OrdinalIgnoreCase) -ge 0) { $winjsUriUsed = $true; break }
  }
  if (-not $winjsUriUsed) {
    Write-Warning ("已启用 useWinJS（声明 {0} 依赖），但源码未检测到框架引用 {1}；仅当应用确实使用 WinJS 时才应声明依赖。" -f $winjsMeta.Name, $winjsUriNeedle)
  }
}

# ---- 2) 全平台共用唯一的 src\default.html 自检（不依赖 / 不生成专用页）----
# 页面要求：CSS 外链 css/default.css；JS 外链 js/devconsole.js + js/main.js，两个 <script src> 放在 </body> 前。
# Win10 本地上下文 CSP 禁内联脚本，Win8 真机历史反馈外链放 <head> 不运行——所以统一放 </body> 前且全部外链。
# pageConvention（project.json）：'toolchain'（默认，导入 VS 工程且页面符合骨架）→ 全套约定检查；
# 'custom'（导入的第三方页面）→ 只做平台硬约束（CSP 禁内联脚本、脚本必须外链），跳过骨架约定。
$sharedHtml = [System.IO.File]::ReadAllText((Join-Path $srcDir 'default.html'), [System.Text.Encoding]::UTF8)
$sharedCheck = [regex]::Replace($sharedHtml, '(?s)<!--.*?-->', '')   # 注释可能含示例标签，检查前剔除
$pageConvention = 'toolchain'
if ($pj.PSObject.Properties['pageConvention'] -and [string]$pj.pageConvention -eq 'custom') { $pageConvention = 'custom' }
if ($pageConvention -eq 'custom') {
  foreach ($sm in [regex]::Matches($sharedCheck, '<script\b[^>]*>')) {
    if ($sm.Value -notmatch '\bsrc\s*=') { throw ("default.html 含内联脚本（Win10 本地上下文 CSP 禁止，应全部外链）：{0}" -f $sm.Value) }
  }
  Write-Host '  页面检查通过（自定义骨架，导入工程）：无内联脚本、脚本全部外链。'
  Write-Host '  （提示：应用内控制台/黑匣子未启用——需要时在页面加 <script src="js/devconsole.js"></script> 并把该文件放进 src\js\）'
} else {
  foreach ($needTag in @(
    '<link rel="stylesheet" href="css/default.css" />',
    '<script src="js/devconsole.js"></script>',
    '<script src="js/main.js"></script>',
    'id="bootbar"',
    'id="runtime-table"'
  )) {
    if (-not $sharedCheck.Contains($needTag)) { throw ("共用页 default.html 缺少 {0}" -f $needTag) }
  }
  foreach ($sm in [regex]::Matches($sharedCheck, '<script\b[^>]*>')) {
    if ($sm.Value -notmatch '\bsrc\s*=') { throw ("default.html 含内联脚本（应全部外链）：{0}" -f $sm.Value) }
  }
  $mainClose = $sharedCheck.IndexOf('</main>')
  $tagDev = $sharedCheck.IndexOf('<script src="js/devconsole.js"></script>')
  $tagMain = $sharedCheck.IndexOf('<script src="js/main.js"></script>')
  $bodyClose = $sharedCheck.IndexOf('</body>')
  if ($mainClose -lt 0 -or $tagDev -le $mainClose -or $tagMain -le $tagDev -or $bodyClose -le $tagMain) {
    throw 'default.html 脚本顺序/位置不符：devconsole.js、main.js 必须依次放在 </main> 之后、</body> 之前'
  }
  Write-Host '  共用页检查通过：src\default.html（外链 css + js，脚本位于 </body> 前，无内联脚本）'
}

# ---- 3) 生成清单（new-manifest.ps1 自带末尾平台标记）----
$manifestPath = Join-Path $srcDir 'AppxManifest.xml'
$nmArgs = @{ Platform = $Platform; Version = $Version; Out = $manifestPath }
if ($Publisher) { $nmArgs.Publisher = $Publisher }
if ($PublisherDisplayName) { $nmArgs.PublisherDisplayName = $PublisherDisplayName }
if ($capsWanted.Count -gt 0) { $nmArgs.Capabilities = $capsWanted }
if ($Platform -eq 'win10') {
  $nmArgs.MinVersion = $win10MinVersion
  $nmArgs.NoMinVersionWarning = $true   # 统一提醒已在 0a-3 输出，这里避免重复
  if ($insiderDowngrade) { $nmArgs.AllowInsiderDowngrade = $true }
}
if ($useWinjsWanted) { $nmArgs.UseWinJS = $true }
& (Join-Path $PSScriptRoot 'new-manifest.ps1') @nmArgs | Out-Null

# ---- 4) BOM 归一化：8.0/8RP/8.1 注册时预编译 JS 字节码必需，统一给全部 js/html/css 补 UTF-8 BOM ----
Get-ChildItem $srcDir -Recurse -Include *.js, *.html, *.css -File | ForEach-Object {
  $bytes = [System.IO.File]::ReadAllBytes($_.FullName)
  if ($bytes.Length -ge 3 -and $bytes[0] -eq 0xEF -and $bytes[1] -eq 0xBB -and $bytes[2] -eq 0xBF) { return }
  $new = New-Object byte[] ($bytes.Length + 3)
  $new[0] = 0xEF; $new[1] = 0xBB; $new[2] = 0xBF
  [Array]::Copy($bytes, 0, $new, 3, $bytes.Length)
  [System.IO.File]::WriteAllBytes($_.FullName, $new)
  Write-Host ("  BOM -> {0}" -f $_.FullName.Substring($srcDir.Length + 1))
}

# ---- 5) 校验生成的清单：命名空间 / Prerequisites / 平台标记 / 版本 / StartPage / 资源 ----
$manRaw = [System.IO.File]::ReadAllText($manifestPath, [System.Text.Encoding]::UTF8)
[xml]$m = $manRaw
$rootNs = $m.DocumentElement.NamespaceURI
if ($rootNs -ne $pf.Namespace) {
  throw ("清单根命名空间错误：{0}（平台 {1} 应为 {2}）" -f $rootNs, $Platform, $pf.Namespace)
}
if (-not (Test-NovsPlatformMarker -Text $manRaw -Platform $Platform)) {
  throw ("清单末尾平台标记缺失/不匹配：应为 {0}" -f (Get-NovsXmlPlatformMarker -Platform $Platform))
}
$idNode = $m.SelectSingleNode('//*[local-name()="Identity"]')
$pkgName = [string]$idNode.Name
$manVer = [string]$idNode.Version
$manPublisher = ([string]$idNode.Publisher).Trim()
if (-not $pkgName) { throw '清单缺少 Identity/Name' }
if (-not $manPublisher) { throw '清单缺少 Identity/Publisher（签名证书主题必须与发布者一致）' }
if ($manVer -ne $Version) { throw ("清单版本 {0} 与构建版本 {1} 不一致" -f $manVer, $Version) }
$appNode = $m.SelectSingleNode('//*[local-name()="Application"]')
if ([string]$appNode.StartPage -ne 'default.html') {
  throw ("清单 StartPage 必须是共用页 default.html（当前 {0}）" -f $appNode.StartPage)
}
if ($pf.OsMin) {
  $pre = $m.SelectSingleNode('//*[local-name()="Prerequisites"]')
  if (-not $pre) { throw '8.x 清单缺少 Prerequisites' }
  $minVer = [string]$pre.OSMinVersion
  $maxVer = [string]$pre.OSMaxVersionTested
  if ($minVer -ne $pf.OsMin -or $maxVer -ne $pf.OsMax) {
    throw ("{0} 清单必须是 {1}/{2} 声明（当前 {3}/{4}）" -f $Platform, $pf.OsMin, $pf.OsMax, $minVer, $maxVer)
  }
  if ($Platform -eq 'win8rp') {
    if ([string]$idNode.ProcessorArchitecture -ne 'neutral') { throw 'win8rp 清单 Identity 必须带 ProcessorArchitecture="neutral"（对照 RP 范例）' }
    $descNode = $m.SelectSingleNode('//*[local-name()="Properties"]/*[local-name()="Description"]')
    if (-not $descNode) { throw 'win8rp 清单 Properties 必须含 Description（对照 RP 范例）' }
  }
  Write-Host ("  清单校验 OK：{0} + OSMin={1} OSMax={2} + 末尾标记 {3}" -f $Platform, $minVer, $maxVer, (Get-NovsPlatformMarker -Platform $Platform))
}
else {
  $tdf = $m.SelectSingleNode('//*[local-name()="TargetDeviceFamily"]')
  if (-not $tdf) { throw 'win10 清单缺少 TargetDeviceFamily' }
  $tdfMin = [string]$tdf.MinVersion
  $tdfMax = [string]$tdf.MaxVersionTested
  if ($tdfMin -ne $win10MinVersion) {
    throw ("win10 清单 TargetDeviceFamily MinVersion 不符：应为 {0}，实际 {1}" -f $win10MinVersion, $tdfMin)
  }
  if ($tdfMax -ne $win10MaxVersion) {
    throw ("win10 清单 TargetDeviceFamily MaxVersionTested 不符：应为 {0}，实际 {1}" -f $win10MaxVersion, $tdfMax)
  }
  Write-Host ("  清单校验 OK：{0} + TargetDeviceFamily={1}（MinVersion={2} / MaxVersionTested={3}）+ 末尾标记 {4}" -f $Platform, [string]$tdf.Name, $tdfMin, $tdfMax, (Get-NovsPlatformMarker -Platform $Platform))
}
$imgDir = Join-Path $srcDir 'images'
$missingAssets = @($pf.AssetFiles | Where-Object { -not (Test-Path (Join-Path $imgDir $_)) })
if ($missingAssets.Count -gt 0) {
  throw ("缺少清单引用的图标：{0}（先运行 tools\make-icons.ps1）" -f ($missingAssets -join ', '))
}

# ---- 5b) 校验清单里的 WinJS 依赖：启用时必须有且仅有对应平台的官方包依赖（MinVersion 来自平台档案）----
# （WinJS 依赖仅 win81/win8/win8rp；win10 UWP 没有 WinJS 运行库，已在第 0a 步拒绝）
$depNodes = @($m.SelectNodes('//*[local-name()="PackageDependency"]'))
if ($useWinjsWanted) {
  $winDeps = @($depNodes | Where-Object {
    $_.Name -eq $winjsMeta.Name -and $_.MinVersion -eq $winjsMeta.Version
  })
  if ($winDeps.Count -ne 1) {
    $actual = '无'
    if ($depNodes.Count) {
      $actual = (@($depNodes | ForEach-Object { $_.Name + ' ' + $_.MinVersion }) -join ', ')
    }
    throw ("清单 WinJS 依赖不符：应为 {0} MinVersion={1}（实际依赖：{2}）" -f $winjsMeta.Name, $winjsMeta.Version, $actual)
  }
  Write-Host ("  清单 WinJS 依赖 OK：{0} >= {1}（随包携带官方包 {2}）" -f $winjsMeta.Name, $winjsMeta.Version, $winjsMeta.File)
}
else {
  $winDeps = @($depNodes | Where-Object { $_.Name -like 'Microsoft.WinJS*' })
  if ($winDeps.Count -gt 0) {
    throw ("未启用 WinJS（useWinJS=false），但清单含 WinJS 依赖：{0}" -f (@($winDeps | ForEach-Object { $_.Name + ' ' + $_.MinVersion }) -join ', '))
  }
}

# ---- 5c) 能力（权限）自检：声明列表与清单 <Capabilities> 完全一致（元素/命名空间逐项核对）----
Test-NovsManifestCapabilities -ManifestText $manRaw -Platform $Platform -ExpectedNames $capsWanted
if ($capsWanted.Count -gt 0) {
  Write-Host ("  清单能力 OK：{0}" -f ($capsWanted -join ', '))
}

# ---- 6) 兼容性静态检查（按包目标最低构建号分级：规则按 Since 过滤）----
# 目标构建解析：-CompatLevel（数字=直接指定目标最低构建；all=0 全部规则；off=跳过）
#   > project.json 的 compatLevel > 平台档案 CompatMinBuild（win8=9200、win8rp=8400、win81=9600、
#   win10=''=跟随清单 MinVersion 的构建段，即 EdgeHTML 12-18 随 Win10 版本自动对应）
# -CompatCheck 保留为强制开关（级别 off 时按 ie10 最严检查）
$compatLevel = ''
if ($pj.PSObject.Properties['compatLevel'] -and $pj.compatLevel) { $compatLevel = [string]$pj.compatLevel }
if ($CompatLevel) { $compatLevel = $CompatLevel }
$minBuild = 0
$skipCompat = $false
switch ($compatLevel) {
  'all' { $minBuild = 0 }
  'off' { $skipCompat = $true }
  '' {
    if ($platform -eq 'win10') {
      $minBuild = 10240
      if ($win10MinVersion) {
        $parts = $win10MinVersion.Split('.')
        if ($parts.Count -ge 3) { $minBuild = [int]$parts[2] }
      }
    } else { $minBuild = $pf.CompatMinBuild }
  }
  default { $minBuild = [int]$compatLevel }
}
if ($skipCompat) {
  Write-Host '  兼容性静态检查：已关闭（compatLevel=off）'
} else {
  $global:LASTEXITCODE = 0
  & (Join-Path $PSScriptRoot 'check-80compat.ps1') -MinBuild $minBuild | Out-Null
  if ($LASTEXITCODE -ne 0) {
    throw ("兼容性静态检查失败（目标最低构建 {0}，exit {1}）：请先修复上方列出的语法/API 再构建（check-80compat.ps1）" -f $minBuild, $LASTEXITCODE)
  }
  Write-Host ('  兼容性静态检查通过（目标最低构建 ' + $minBuild + '）')
}

# ---- 7) 纯 PowerShell 打包（pack.ps1 手写 ZIP；classic 结构可被 signtool 识别并签名）----
$outDir = Join-Path $root ("dist\" + $Platform)
New-Item -ItemType Directory -Force -Path $outDir | Out-Null
$appx = Join-Path $outDir ('{0}_{1}_neutral.appx' -f $pkgName, $Version)
if (Test-Path $appx) { Remove-Item $appx -Force }
& (Join-Path $PSScriptRoot 'pack.ps1') -Src $srcDir -Out $outDir -ZipStyle classic
if (-not (Test-Path $appx)) { throw 'pack.ps1 未产出包文件' }

# ---- 8) 签名（证书存在时；不存在会由 sign.ps1 首次生成）----
$signtool = Find-NovsSigntool -Root $root -Arch $hostArch
if (-not $signtool) { throw ("未找到 {0} 架构的 signtool（tools\signtool\{0}\signtool.exe）；可运行 tools\sign.ps1 -FetchSigntool 获取双架构工具" -f $hostArch) }
Write-Host ("签名工具：{0}" -f $signtool)
# 按清单发布者解析/生成匹配主题的签名证书（默认发布者沿用 tools\cert\dev.pfx；其他发布者独立存放）
$signCert = Get-NovsSigningCertificate -Root $root -Publisher $manPublisher -Password 'novs'
Write-Host ("签名证书主题：{0}（{1}）" -f $signCert.Subject, $signCert.Source)
$signResult = Invoke-NovsSigntoolSign -SigntoolPath $signtool -PfxPath $signCert.PfxPath -PackagePath $appx -Password 'novs' -TimestampServer $timestampUrl
if ($signResult.TimestampMode -ne 'None') {
  Write-Host ("  已附加时间戳（{0}）：{1}" -f $signResult.TimestampMode, $timestampUrl)
}

# ---- 9) 包内逐项自检：清单/平台标记/版本/关键文件/BOM/无 PRI/共用页约束 ----
Add-Type -AssemblyName System.IO.Compression.FileSystem
$zip = [System.IO.Compression.ZipFile]::OpenRead($appx)
try {
  $map = @{}
  foreach ($entry in $zip.Entries) { $map[$entry.FullName] = $entry }
  foreach ($mustEntry in @('AppxManifest.xml', 'AppxBlockMap.xml', '[Content_Types].xml', 'AppxSignature.p7x')) {
    if (-not $map.ContainsKey($mustEntry)) { throw ("包内缺少 {0}" -f $mustEntry) }
  }
  $sr = New-Object System.IO.StreamReader($map['AppxManifest.xml'].Open(), [System.Text.Encoding]::UTF8)
  $pkgMani = $sr.ReadToEnd(); $sr.Dispose()
  if (-not (Test-NovsPlatformMarker -Text $pkgMani -Platform $Platform)) {
    throw ("包内清单末尾平台标记缺失/不匹配：应为 {0}" -f (Get-NovsXmlPlatformMarker -Platform $Platform))
  }
  [xml]$pm = $pkgMani
  if ($pm.DocumentElement.NamespaceURI -ne $pf.Namespace) {
    throw ("包内清单命名空间错误：{0}" -f $pm.DocumentElement.NamespaceURI)
  }
  $pidNode = $pm.SelectSingleNode('//*[local-name()="Identity"]')
  if ([string]$pidNode.Version -ne $Version) { throw ("包内清单版本 {0} != {1}" -f $pidNode.Version, $Version) }
  $papp = $pm.SelectSingleNode('//*[local-name()="Application"]')
  if ([string]$papp.StartPage -ne 'default.html') {
    throw ("包内清单 StartPage 不是共用页 default.html（当前 {0}）" -f $papp.StartPage)
  }
  if ($pf.OsMin) {
    $ppre = $pm.SelectSingleNode('//*[local-name()="Prerequisites"]')
    if ([string]$ppre.OSMinVersion -ne $pf.OsMin -or [string]$ppre.OSMaxVersionTested -ne $pf.OsMax) {
      throw ("包内清单 Prerequisites 不是 {0}/{1}" -f $pf.OsMin, $pf.OsMax)
    }
  }
  else {
    $ptdf = $pm.SelectSingleNode('//*[local-name()="TargetDeviceFamily"]')
    if (-not $ptdf -or [string]$ptdf.MinVersion -ne $win10MinVersion) {
      throw ("包内清单 TargetDeviceFamily MinVersion 不是 {0}" -f $win10MinVersion)
    }
    if ([string]$ptdf.MaxVersionTested -ne $win10MaxVersion) {
      throw ("包内清单 TargetDeviceFamily MaxVersionTested 不是 {0}（实际 {1}）" -f $win10MaxVersion, [string]$ptdf.MaxVersionTested)
    }
  }
  if ($map.ContainsKey('resources.pri') -or $map.ContainsKey('priconfig.xml')) {
    throw '包内不允许包含 resources.pri / priconfig.xml（实测会破坏 8.0 部署）'
  }
  if ($map.ContainsKey('default-win8.html')) {
    throw '包内不允许残留旧 Win8 专用页 default-win8.html（已合并到 default.html）'
  }
  if ($map.ContainsKey('WinJS/js/base.js')) {
    throw '包内不允许包含旧式内置拷贝 WinJS/js/base.js：WinJS 应通过 PackageDependency 引用，由官方框架包提供'
  }
  $pkgDepNodes = @($pm.SelectNodes('//*[local-name()="PackageDependency"]'))
  if ($useWinjsWanted) {
    $pkgWinDeps = @($pkgDepNodes | Where-Object {
      $_.Name -eq $winjsMeta.Name -and $_.MinVersion -eq $winjsMeta.Version
    })
    if ($pkgWinDeps.Count -ne 1) {
      throw ("包内清单缺少 {0} MinVersion={1} 的 PackageDependency" -f $winjsMeta.Name, $winjsMeta.Version)
    }
  }
  else {
    $pkgWinDeps = @($pkgDepNodes | Where-Object { $_.Name -like 'Microsoft.WinJS*' })
    if ($pkgWinDeps.Count -gt 0) {
      throw ("包内清单不应声明 WinJS 依赖（useWinJS=false）：{0}" -f (@($pkgWinDeps | ForEach-Object { $_.Name }) -join ', '))
    }
  }
  # 能力（权限）：包内清单与期望列表完全一致
  Test-NovsManifestCapabilities -ManifestText $pkgMani -Platform $Platform -ExpectedNames $capsWanted
  foreach ($need in @('default.html')) {
    if (-not $map.ContainsKey($need)) { throw ("包内缺少关键文件：{0}" -f $need) }
  }
  $pkgNeedles = @('default.html')
  if ($pageConvention -ne 'custom') { $pkgNeedles = @('default.html', 'css/default.css', 'js/devconsole.js', 'js/main.js') }
  foreach ($need in $pkgNeedles) {
    if (-not $map.ContainsKey($need)) { throw ("包内缺少关键文件：{0}" -f $need) }
  }
  # 确认全平台共用的 default.html 符合外链页约束（Win10 CSP 禁内联脚本；Win8 外链位置要求）
  $sr = New-Object System.IO.StreamReader($map['default.html'].Open(), [System.Text.Encoding]::UTF8)
  $html = $sr.ReadToEnd(); $sr.Dispose()
  $htmlCheck = [regex]::Replace($html, '(?s)<!--.*?-->', '')
  if ($pageConvention -ne 'custom') {
    foreach ($needle in @('css/default.css', 'js/devconsole.js', 'js/main.js', 'runtime-table', 'id="bootbar"')) {
      if (-not $htmlCheck.Contains($needle)) { throw ("default.html 不符合外链页（缺少 {0}）" -f $needle) }
    }
  }
  foreach ($sm in [regex]::Matches($htmlCheck, '<script\b[^>]*>')) {
    if ($sm.Value -notmatch '\bsrc\s*=') { throw ("default.html 含内联脚本（CSP 会拦截）：{0}" -f $sm.Value) }
  }
  $cd = $htmlCheck.IndexOf('</main>')
  if ($pageConvention -ne 'custom') {
    $d1 = $htmlCheck.IndexOf('<script src="js/devconsole.js"></script>')
    $d2 = $htmlCheck.IndexOf('<script src="js/main.js"></script>')
    $be = $htmlCheck.IndexOf('</body>')
    if ($cd -lt 0 -or $d1 -le $cd -or $d2 -le $d1 -or $be -le $d2) {
      throw 'default.html 脚本位置不符：应在 </main> 之后、</body> 之前依次加载 devconsole.js、main.js'
    }
  }
  $bomEntries = @('default.html')
  if ($pageConvention -ne 'custom') { $bomEntries = @('default.html', 'css/default.css', 'js/devconsole.js', 'js/main.js') }
  foreach ($textEntry in $bomEntries) {
    $st = $map[$textEntry].Open()
    try {
      $head = New-Object byte[] 3
      $read = $st.Read($head, 0, 3)
      if ($read -lt 3 -or $head[0] -ne 0xEF -or $head[1] -ne 0xBB -or $head[2] -ne 0xBF) {
        throw ("包内 {0} 缺少 UTF-8 BOM（8.x 注册时会生成字节码失败）" -f $textEntry)
      }
    } finally { $st.Dispose() }
  }
} finally { $zip.Dispose() }
Write-Host '  包内自检通过：清单/末尾平台标记/版本/BOM/无 PRI/外链页'

# ---- 10) 交付目录：同步证书/官方 WinJS 依赖包/通用安装与诊断脚本/生成带平台标记的测试指引，清理旧包 ----
$cerSrc = $signCert.CerPath
if (Test-Path $cerSrc) { Copy-Item $cerSrc (Join-Path $outDir 'dev.cer') -Force }
foreach ($toolFile in @('install.ps1', 'dump-logs.ps1')) {
  $srcTool = Join-Path $PSScriptRoot $toolFile
  if (-not (Test-Path $srcTool)) { throw ("缺少交付脚本：tools\{0}" -f $toolFile) }
  Copy-Item $srcTool (Join-Path $outDir $toolFile) -Force
}

# 随包携带官方 WinJS 框架包：仅应用真的使用 WinJS 时放入 dist\<平台>\deps\（其余情况清掉旧 deps）
$depsDir = Join-Path $outDir 'deps'
if (Test-Path $depsDir) { Remove-Item $depsDir -Recurse -Force }
if ($useWinjsWanted) {
  New-Item -ItemType Directory -Force -Path $depsDir | Out-Null
  $depsDest = Join-Path $depsDir $winjsMeta.File
  Copy-Item $winjsPkgInfo.Path $depsDest -Force
  $copiedInfo = Test-NovsWinJSPackage -Path $depsDest -Meta $winjsMeta
  if ($copiedInfo.Sha256.ToUpperInvariant() -ne ([string]$winjsMeta.Sha256).ToUpperInvariant()) {
    throw ("交付目录 deps 中的 WinJS 包 SHA256 不一致：{0}" -f $depsDest)
  }
  Write-Host ("  已同步官方 WinJS 框架包：dist\{0}\deps\{1}（SHA256 {2}）" -f $Platform, $winjsMeta.File, $copiedInfo.Sha256)
}

$tplPath = Join-Path $PSScriptRoot 'test-guide-template.txt'
$guide = [System.IO.File]::ReadAllText($tplPath, [System.Text.Encoding]::UTF8)
$buildNotes = (@($pf.BuildNotes | ForEach-Object { '  - ' + $_ }) -join "`r`n")
$compatLine = if ($pf.CompatCheck) { '已运行通过 tools\check-80compat.ps1（IE10/IE11 内核不支持的语法/API 静态扫描）' } else { '该平台不强制运行 check-80compat.ps1（代码仍为 ES5 共用同一份源码）' }
$winjsLine = if ($useWinjsWanted) { Get-NovsWinJSDependencyLine -Platform $Platform -Declared } else { Get-NovsWinJSDependencyLine -Platform $Platform }
if ($Platform -eq 'win10') {
  $minOsLine = ('TargetDeviceFamily Windows.Universal：MinVersion={0}（{1}） / MaxVersionTested={2}' -f $win10MinVersion, (Get-NovsWin10VersionLabel -Version $win10MinVersion), $win10MaxVersion)
  if ($minAnalysis -and $minAnalysis.NeedsRaise) {
    if ($minAnalysis.AllowInsiderDowngrade) {
      $minVersionLine = ('  ⚠ Insider Preview 开发提醒（已启用「Insider Preview 开发」选项）：当前 MinVersion={0}（{1}）低于所选能力的文档最低版本 {2}（{3}）。' -f $win10MinVersion, (Get-NovsWin10VersionLabel -Version $win10MinVersion), $minAnalysis.RequiredMinVersion, (Get-NovsWin10VersionLabel -Version $minAnalysis.RequiredMinVersion)) + "`r`n" +
                        ('    Insider Preview 开发模式已解锁全部能力（不再按 MinVersion 置灰）；在能力正式支持的系统版本以下，安装可能失败或系统可能拒绝授权。回到正式支持范围：传 -MinVersion {0} 重新打包，或取消 GUI「Insider Preview 开发（解锁新版本功能集）」。' -f $minAnalysis.RequiredMinVersion)
    }
    else {
      $minVersionLine = ('  ⚠ 最低版本提醒：当前 MinVersion={0}（{1}），所选能力要求最低 {2}（{3}）；低于该版本的 Windows 10 可能安装失败或拒绝授权。' -f $win10MinVersion, (Get-NovsWin10VersionLabel -Version $win10MinVersion), $minAnalysis.RequiredMinVersion, (Get-NovsWin10VersionLabel -Version $minAnalysis.RequiredMinVersion)) + "`r`n" +
                        ('    提升途径：重新打包时传 tools\build-signed.ps1 -Platform win10 -MinVersion {0}，或在 project.json 设置 "win10MinVersion": "{0}"，或用 GUI“权限管理”→“提升最低版本”；若面向 Insider Preview 开发（含 Windows 11 新大版本 / 旧版预览构建，仅开发测试），可启用「Insider Preview 开发」选项（-AllowInsiderDowngrade / GUI 勾选）：解锁全部能力、MinVersion 可设 9841–26100。' -f $minAnalysis.RequiredMinVersion)
    }
  }
  else {
    $minVersionLine = '  ✓ 当前 MinVersion 满足所选能力的最低版本要求。'
  }
}
else {
  $minOsLine = ('Prerequisites：OSMinVersion={0} / OSMaxVersionTested={1}' -f $pf.OsMin, $pf.OsMax)
  $minVersionLine = '  （Win10 MinVersion 机制不适用于 8.x；最低系统由 Prerequisites 固定）'
}
if ($useWinjsWanted) {
  $depsLine = ("  deps\{0}`r`n      官方 WinJS 框架包 {1} {2}（Microsoft 签名 / neutral / Framework=true；SHA256 {3}）`r`n      install.ps1 在目标机未安装或版本过旧时先自动安装该包，再安装应用" -f $winjsMeta.File, $winjsMeta.Name, $winjsMeta.Version, $winjsMeta.Sha256)
}
elseif ([bool]$pf.SupportsWinJS) {
  $depsLine = "  （本次未声明 WinJS 依赖，不含 deps\ 目录；勾选/传 -UseWinJS 时官方框架包会随 dist\<平台>\deps\ 携带）"
}
else {
  $depsLine = "  （本次未声明 WinJS 依赖，不含 deps\ 目录；Windows 10/11 UWP 没有 WinJS 运行库，不支持 WinJS 框架包依赖）"
}
$guide = $guide.Replace('__PLATFORM__', $Platform)
$guide = $guide.Replace('__LABEL__', $pf.Label)
$guide = $guide.Replace('__VERSION__', $Version)
$guide = $guide.Replace('__PUBLISHER__', $manPublisher)
$guide = $guide.Replace('__PACKAGE__', (Split-Path $appx -Leaf))
$guide = $guide.Replace('__CAPS_LINE__', (Get-NovsCapabilitiesSummaryLine -Platform $Platform -Names $capsWanted))
$guide = $guide.Replace('__MIN_OS_LINE__', $minOsLine)
$guide = $guide.Replace('__MIN_VERSION_WARN_LINE__', $minVersionLine)
$guide = $guide.Replace('__DEPS_LINE__', $depsLine)
$guide = $guide.Replace('__MANIFEST_DESC__', $pf.ManifestDesc)
$guide = $guide.Replace('__TARGET_OS__', $pf.TargetOs)
$guide = $guide.Replace('__EXPECTED_UA__', $pf.ExpectedUA)
$guide = $guide.Replace('__WINJS_LINE__', $winjsLine)
$guide = $guide.Replace('__COMPAT_LINE__', $compatLine)
$guide = $guide.Replace('__BUILD_NOTES__', $buildNotes)
$guide = $guide.TrimEnd() + "`r`n" + (Get-NovsTextPlatformMarker -Platform $Platform) + "`r`n"
if (-not (Test-NovsPlatformMarker -Text $guide -Platform $Platform -TextStyle)) {
  throw '生成的 测试指引.txt 末尾平台标记缺失'
}
[System.IO.File]::WriteAllText((Join-Path $outDir '测试指引.txt'), $guide, (New-Object System.Text.UTF8Encoding($true)))

Get-ChildItem $outDir -Filter '*.appx' | Where-Object { $_.FullName -ne $appx } | Remove-Item -Force
foreach ($oldName in @('install-on-80.ps1', 'dump-80-logs.ps1', '测试指引-80.txt', 'screenshot-80.png')) {
  $oldFile = Join-Path $outDir $oldName
  if (Test-Path $oldFile) { Remove-Item $oldFile -Force }
}

Write-Host ("构建完成并自检通过：{0}（{1} 字节）" -f $appx, (Get-Item $appx).Length)
$depsSummary = if ($useWinjsWanted) { ('deps\' + $winjsMeta.File) } else { '无 deps（未声明 WinJS）' }
Write-Host ("交付目录：{0}（appx、{1}、dev.cer、install.ps1、dump-logs.ps1、测试指引.txt；末尾标记 {2}）" -f $outDir, $depsSummary, (Get-NovsPlatformMarker -Platform $Platform))
