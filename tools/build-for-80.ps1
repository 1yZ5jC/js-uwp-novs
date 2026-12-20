<#
.SYNOPSIS
  一键构建“真 Windows 8.0 目标”的 .appx（自校验）：
  win8 形状清单（6.2.1/6.2.1，StartPage=default.html，与 Win8.1/10 共用同一页面）
  → 清理残留 PRI/priconfig/旧 Win8 专用页 → JS/HTML/CSS 补 UTF-8 BOM
  （8.0 注册期预编译 JS 字节码必需）→ 共用页自检 + 8.0 静态兼容检查 → pack.ps1 纯 PowerShell
  手写 ZIP（classic 结构，不用 makeappx）→ signtool 签名（按宿主架构自动选 x64 / x86 版）→
  逐项校验包内清单/版本/文件/BOM/无内联脚本。产出 dist\for-win80\。
  注意：8.0 目标必须无 resources.pri——8.0 接受无 PRI 包（实测），而 makepri 28000
  生成的 10.0 版 PRI 会被 8.0 拒绝（0x80073B1F“未找到 ResourceMap”，实测）。
.EXAMPLE
  powershell -File tools\build-for-80.ps1                # 版本号取 tools\project.json
  powershell -File tools\build-for-80.ps1 -UseWinJS      # 另声明 WinJS 1.0 框架依赖
#>
param(
  # 不传则用 tools\project.json 的 version（GUI/命令行共用同一版本号，避免清单与文件名不一致）
  [string]$Version,
  [switch]$UseWinJS
)

$ErrorActionPreference = 'Stop'
$root = Split-Path $PSScriptRoot -Parent   # 项目根（js-uwp-novs）；$PSScriptRoot = tools
. (Join-Path $PSScriptRoot 'arch.ps1')     # Get-NovsHostArch / Find-NovsSigntool（x64 / ia32 双架构）
$hostArch = Get-NovsHostArch               # 32 位 PowerShell/ia32 Windows → x86；64 位 → x64
Write-Host ("宿主架构：{0}（打包：纯 PowerShell pack.ps1，不用 makeappx；签名：signtool {0} 版）" -f $hostArch)

# 项目目标平台固化为 win8；把最终版本号回写 project.json（清单/文件名/项目参数三者一致）
$pjFile = Join-Path $root 'tools\project.json'
$pj = Get-Content $pjFile -Raw -Encoding UTF8 | ConvertFrom-Json
if (-not $Version) { $Version = [string]$pj.version }
if ($Version -notmatch '^\d+(\.\d+){3}$') { throw "Version 不合法：'$Version'（四段数字，如 1.2.0.0）" }
$pj.platform = 'win8'
$pj.version = $Version
if ($UseWinJS) { $pj | Add-Member -NotePropertyName useWinJS -NotePropertyValue $true -Force }
$pj | ConvertTo-Json | Set-Content $pjFile -Encoding UTF8

$srcDir = Join-Path $root 'src'

# 0) 清理历史调试残留：8.0 交付包不得夹带 PRI / priconfig.xml / 旧 Win8 专用页 / 旧 WinJS 拷贝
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
if (Test-Path $staleWinJS) {
  # 当前页面不引用 WinJS；WinJS 1.0 要么走框架依赖（-UseWinJS），要么不会被用到
  Remove-Item $staleWinJS -Recurse -Force
  Write-Host '  清理残留：src\WinJS'
}

$nmArgs = @{ Platform = 'win8'; Version = $Version; Out = (Join-Path $srcDir 'AppxManifest.xml') }
if ($UseWinJS) { $nmArgs.UseWinJS = $true }

# 0.5) 全平台共用唯一的 src\default.html（1.2.4.0 起合并 Win8.0 专用页，不再生成 default-win8.html）：
#      CSS 外链 css/default.css；JS 外链 js/devconsole.js + js/main.js，<script src> 放在 </body> 前
#      （页面元素已存在，直接初始化，不依赖 DOMContentLoaded）。页面内不得有任何内联 <script>
#      （Win10 本地上下文 CSP 禁内联脚本，Win8.0 兼容模式同样按外链执行）。
#      历史（用户真机反馈）：1.2.0.0 外链脚本放在 <head>，真 8.0“装得上、打得开，但 JS 不运行”；
#      1.2.1.0/1.2.2.0 改为 CSS+JS 全内联的专用页 default-win8.html；1.2.3.0 试验把 JS 拆到外链
#      （CSS 仍内联）；1.2.4.0 起确认可合并，Win8/8.1/10 统一用 default.html。
$sharedHtml = [System.IO.File]::ReadAllText((Join-Path $srcDir 'default.html'), [System.Text.Encoding]::UTF8)
$sharedCheck = [regex]::Replace($sharedHtml, '(?s)<!--.*?-->', '')   # 注释可能含示例标签，检查前剔除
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

# 1) 生成 win8 形状清单（StartPage=default.html）
& (Join-Path $root 'tools\new-manifest.ps1') @nmArgs | Out-Null

# 2) BOM 归一化：8.0 注册时给 JS 预编译字节码（实测事件 543“无法为 2 JS 文件生成
#    字节码”→ 应用打不开）。根因与 .ps1 相同——无 BOM 的 UTF-8（含中文）被按 ANSI
#    误读，字符串语法被破坏。给全部 js/html/css 补 UTF-8 BOM。
Get-ChildItem $srcDir -Recurse -Include *.js, *.html, *.css -File | ForEach-Object {
  $bytes = [System.IO.File]::ReadAllBytes($_.FullName)
  if ($bytes.Length -ge 3 -and $bytes[0] -eq 0xEF -and $bytes[1] -eq 0xBB -and $bytes[2] -eq 0xBF) { return }
  $new = New-Object byte[] ($bytes.Length + 3)
  $new[0] = 0xEF; $new[1] = 0xBB; $new[2] = 0xBF
  [Array]::Copy($bytes, 0, $new, 3, $bytes.Length)
  [System.IO.File]::WriteAllBytes($_.FullName, $new)
  Write-Host ("  BOM -> {0}" -f $_.FullName.Substring($srcDir.Length + 1))
}

# 3) 重新生成清单（防其它工具改写）+ 校验命名空间/版本/Prerequisites
& (Join-Path $root 'tools\new-manifest.ps1') @nmArgs | Out-Null
[xml]$m = Get-Content (Join-Path $srcDir 'AppxManifest.xml') -Raw -Encoding UTF8
$rootNs = $m.DocumentElement.NamespaceURI
if ($rootNs -ne 'http://schemas.microsoft.com/appx/2010/manifest') {
  throw ("清单根命名空间错误：{0}（应为 appx/2010/manifest——8.0 目标不能是 UAP 清单）" -f $rootNs)
}
$pre = $m.SelectSingleNode('//*[local-name()="Prerequisites"]')
$minVer = [string]$pre.OSMinVersion
$maxVer = [string]$pre.OSMaxVersionTested
Write-Host ("清单校验 OK：appx/2010 + OSMin={0} OSMax={1}" -f $minVer, $maxVer)
if ($minVer -ne '6.2.1' -or $maxVer -ne '6.2.1') {
  throw ("win8 清单必须是纯 8.0 声明 6.2.1/6.2.1（当前 {0}/{1}）" -f $minVer, $maxVer)
}
$idNode = $m.SelectSingleNode('//*[local-name()="Identity"]')
$pkgName = [string]$idNode.Name
$manVer = [string]$idNode.Version
if ($manVer -ne $Version) { throw ("清单版本 {0} 与构建版本 {1} 不一致" -f $manVer, $Version) }
$appNode = $m.SelectSingleNode('//*[local-name()="Application"]')
if ([string]$appNode.StartPage -ne 'default.html') {
  throw ("win8 清单 StartPage 必须是共用页 default.html（当前 {0}）" -f $appNode.StartPage)
}

# 4) 打包前静态检查（IE10 内核语法/API）
& (Join-Path $root 'tools\check-80compat.ps1') | Out-Null
Write-Host '  8.0 兼容性静态检查通过（check-80compat.ps1）'

# 5) 纯 PowerShell 打包（pack.ps1 手写 ZIP；classic 结构可被 signtool 识别并签名，不用 makeappx）
$hv = Join-Path $root 'dist\for-win80'
New-Item -ItemType Directory -Force -Path $hv | Out-Null
$appx = Join-Path $hv ('{0}_{1}_neutral.appx' -f $pkgName, $Version)
if (Test-Path $appx) { Remove-Item $appx -Force }
& (Join-Path $PSScriptRoot 'pack.ps1') -Src $srcDir -Out $hv -ZipStyle classic
if (-not (Test-Path $appx)) { throw 'pack.ps1 未产出包文件' }

# 6) 签名（证书存在时；不存在会由 sign.ps1 首次生成）
$signtool = Find-NovsSigntool -Root $root -Arch $hostArch
if (-not $signtool) { throw ("未找到 {0} 架构的 signtool（tools\signtool\{0}\signtool.exe）；可运行 tools\sign.ps1 -FetchSigntool 获取双架构工具" -f $hostArch) }
Write-Host ("签名工具：{0}" -f $signtool)
& $signtool sign /fd SHA256 `
  /f (Join-Path $root 'tools\cert\dev.pfx') /p novs $appx 2>&1 | Select-Object -Last 1

# 7) 包内自检：清单/版本/关键文件/BOM/无 PRI
Add-Type -AssemblyName System.IO.Compression.FileSystem
$zip = [System.IO.Compression.ZipFile]::OpenRead($appx)
try {
  $map = @{}
  foreach ($entry in $zip.Entries) { $map[$entry.FullName] = $entry }
  if (-not $map.ContainsKey('AppxManifest.xml')) { throw '包内缺少 AppxManifest.xml' }
  $sr = New-Object System.IO.StreamReader($map['AppxManifest.xml'].Open())
  $pkgMani = $sr.ReadToEnd(); $sr.Dispose()
  if (-not $pkgMani.Contains('http://schemas.microsoft.com/appx/2010/manifest')) {
    throw '最终自检失败：包内清单不是 appx/2010 形状！'
  }
  [xml]$pm = $pkgMani.TrimStart([char]0xFEFF)
  $pidNode = $pm.SelectSingleNode('//*[local-name()="Identity"]')
  if ([string]$pidNode.Version -ne $Version) { throw ("包内清单版本 {0} != {1}" -f $pidNode.Version, $Version) }
  $ppre = $pm.SelectSingleNode('//*[local-name()="Prerequisites"]')
  if ([string]$ppre.OSMinVersion -ne '6.2.1' -or [string]$ppre.OSMaxVersionTested -ne '6.2.1') {
    throw '包内清单 Prerequisites 不是 6.2.1/6.2.1'
  }
  $papp = $pm.SelectSingleNode('//*[local-name()="Application"]')
  if ([string]$papp.StartPage -ne 'default.html') {
    throw ("包内清单 StartPage 不是共用页 default.html（当前 {0}）" -f $papp.StartPage)
  }
  if ($map.ContainsKey('resources.pri') -or $map.ContainsKey('priconfig.xml')) {
    throw '包内不允许包含 resources.pri / priconfig.xml（实测会破坏 8.0 部署）'
  }
  if ($map.ContainsKey('default-win8.html')) {
    throw '包内不允许残留旧 Win8 专用页 default-win8.html（已合并到 default.html）'
  }
  foreach ($need in @('default.html', 'css/default.css', 'js/devconsole.js', 'js/main.js')) {
    if (-not $map.ContainsKey($need)) { throw ("包内缺少关键文件：{0}" -f $need) }
  }
  # 确认全平台共用的 default.html 符合外链页约束（Win10 本地上下文 CSP 禁内联脚本）
  $sr = New-Object System.IO.StreamReader($map['default.html'].Open(), [System.Text.Encoding]::UTF8)
  $html = $sr.ReadToEnd(); $sr.Dispose()
  $htmlCheck = [regex]::Replace($html, '(?s)<!--.*?-->', '')   # 注释可能含示例标签，检查前剔除
  foreach ($needle in @('css/default.css', 'js/devconsole.js', 'js/main.js', 'runtime-table', 'id="bootbar"')) {
    if (-not $htmlCheck.Contains($needle)) { throw ("default.html 不符合外链页（缺少 {0}）" -f $needle) }
  }
  foreach ($sm in [regex]::Matches($htmlCheck, '<script\b[^>]*>')) {
    if ($sm.Value -notmatch '\bsrc\s*=') { throw ("default.html 含内联脚本（CSP 会拦截）：{0}" -f $sm.Value) }
  }
  $cd = $htmlCheck.IndexOf('</main>')
  $d1 = $htmlCheck.IndexOf('<script src="js/devconsole.js"></script>')
  $d2 = $htmlCheck.IndexOf('<script src="js/main.js"></script>')
  $be = $htmlCheck.IndexOf('</body>')
  if ($cd -lt 0 -or $d1 -le $cd -or $d2 -le $d1 -or $be -le $d2) {
    throw 'default.html 脚本位置不符：应在 </main> 之后、</body> 之前依次加载 devconsole.js、main.js'
  }
  foreach ($textEntry in @('default.html', 'css/default.css', 'js/devconsole.js', 'js/main.js')) {
    $st = $map[$textEntry].Open()
    try {
      $head = New-Object byte[] 3
      $read = $st.Read($head, 0, 3)
      if ($read -lt 3 -or $head[0] -ne 0xEF -or $head[1] -ne 0xBB -or $head[2] -ne 0xBF) {
        throw ("包内 {0} 缺少 UTF-8 BOM（8.0 注册时会生成字节码失败）" -f $textEntry)
      }
    } finally { $st.Dispose() }
  }
} finally { $zip.Dispose() }
Write-Host ("构建完成并自检通过：{0}" -f $appx)

# 8) 清理旧版本包与旧调试产物，保留最新 appx，并同步证书副本
Get-ChildItem $hv -Filter '*.appx' | Where-Object { $_.FullName -ne $appx } | Remove-Item -Force
$diagDir = Join-Path $hv 'diag'
if (Test-Path $diagDir) { Remove-Item $diagDir -Recurse -Force }
$oldShot = Join-Path $hv 'screenshot-80.png'
if (Test-Path $oldShot) { Remove-Item $oldShot -Force }
$cerSrc = Join-Path $root 'tools\cert\dev.cer'
if (Test-Path $cerSrc) { Copy-Item $cerSrc (Join-Path $hv 'dev.cer') -Force }
Write-Host '交付目录 dist\for-win80 已更新。8.0 机器上运行 install-on-80.ps1 安装。'
