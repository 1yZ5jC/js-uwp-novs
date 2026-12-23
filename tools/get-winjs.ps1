<#
.SYNOPSIS
  校验随仓库携带的官方 WinJS 框架包（tools\WinJS\*.appx），可选安装到本机。
  旧版“把 WinJS 库提取到 src\WinJS 做内置拷贝”的方案已废弃：现在应用真正使用 WinJS 时，
  由清单声明 PackageDependency，构建校验并携带官方框架包（dist\<平台>\deps\），安装脚本按需先装。
.DESCRIPTION
  业务边界：Windows 10/11 UWP 没有 WinJS 运行库，本脚本不处理 win10——
  WinJS 官方框架包仅适用于 win81 / win8 / win8rp（元数据定义在 tools\platforms.ps1 的 WinJSPackage）：
    win8         → Microsoft.WinJS.1.0     1.0.9200.20789
    win81        → Microsoft.WinJS.2.0     1.0.9600.17018
    win8rp       → Microsoft.WinJS.1.0.RC  1.0.8377.0
  本脚本逐个验证：文件存在、SHA256 与平台档案一致、AppxManifest 的 Name/Version/Neutral/Framework、
  Microsoft 发布者、AppxSignature.p7x，以及（系统支持时）Authenticode 有效签名。
.EXAMPLE
  powershell -File tools\get-winjs.ps1
  powershell -File tools\get-winjs.ps1 -Platform win81
  powershell -File tools\get-winjs.ps1 -Install     # 把缺失/过旧的官方包装到本机（loose register 用）
 #>
param(
  # 不传则校验全部支持 WinJS 的平台（win81/win8/win8rp；win10 UWP 没有 WinJS 运行库，不支持）
  [ValidateSet('win10', 'win81', 'win8', 'win8rp')][string]$Platform,
  # 把所选平台（不传=全部支持平台）缺失/过旧的官方框架包安装到本机（Add-AppxPackage；可能需管理员）
  [switch]$Install
)

$ErrorActionPreference = 'Stop'

# Appx cmdlets 在 Windows PowerShell 里最齐全；pwsh 7 下自动转交
if (-not (Get-Command Get-AppxPackage -ErrorAction SilentlyContinue)) {
  $fwd = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', $PSCommandPath)
  if ($Platform) { $fwd += @('-Platform', $Platform) }
  if ($Install) { $fwd += '-Install' }
  & powershell.exe @fwd
  exit $LASTEXITCODE
}

. (Join-Path $PSScriptRoot 'platforms.ps1')
. (Join-Path $PSScriptRoot 'winjs.ps1')

$pkgDir = Join-Path $PSScriptRoot 'WinJS'
if ($Platform) {
  if (-not $Platforms.Contains($Platform)) {
    throw ("未知平台：{0}（可选：{1}）" -f $Platform, (@($Platforms.Keys) -join ', '))
  }
  if (-not [bool]$Platforms[$Platform].SupportsWinJS) {
    throw ("平台 {0} 不支持 WinJS 框架包依赖：{1}" -f $Platform, $(if ($Platforms[$Platform].WinJSUnsupportedReason) { $Platforms[$Platform].WinJSUnsupportedReason } else { '该平台没有 WinJS 运行库' }))
  }
  $targets = @($Platform)
}
else {
  $targets = @(Get-NovsWinJSPlatforms)
}
$seen = @{}
$any = $false
$line = '=' * 78
Write-Host $line
Write-Host 'WinJS 官方框架包（随仓库携带于 tools\WinJS\）'
Write-Host $line

foreach ($p in $targets) {
  $w = Get-NovsWinJSPackageInfo -Platform $p
  if ($seen.ContainsKey($w.File)) { continue }
  $seen[$w.File] = $true
  $any = $true
  $pkgPath = Join-Path $pkgDir $w.File
  Write-Host ("[{0}] {1} {2}" -f $p, $w.Name, $w.Version)
  $info = Test-NovsWinJSPackage -Path $pkgPath -Meta $w
  $sigText = if ($info.SignatureOk) {
    'Valid（Microsoft Corporation）'
  } else {
    ('{0}（SHA256 与官方包一致，AppxSignature.p7x 存在）' -f $info.SignatureStatus)
  }
  Write-Host ("  包文件  ：tools\WinJS\{0}（{1} 字节）" -f $info.File, $info.Size)
  Write-Host ("  SHA256  ：{0}" -f $info.Sha256)
  Write-Host ("  包清单  ：Name={0} Version={1} Arch={2} Framework={3} Publisher=Microsoft Corporation" -f $info.Name, $info.Version, $info.ProcessorArchitecture, $info.Framework)
  Write-Host ("  包签名  ：{0}" -f $sigText)

  $have = Get-NovsInstalledAppxVersion -Name $w.Name
  $satisfied = $false
  if ($have) {
    try { $satisfied = ([version]$have -ge [version]$w.Version) } catch { }
  }
  if ($satisfied) {
    Write-Host ("  本机状态：已安装 {0}（满足 >= {1}）" -f $have, $w.Version)
  }
  elseif ($have) {
    Write-Host ("  本机状态：已安装 {0}（低于 >= {1}，需要升级）" -f $have, $w.Version)
  }
  else {
    Write-Host ("  本机状态：未安装（需要 >= {0}）" -f $w.Version)
  }

  if ($Install -and -not $satisfied) {
    Write-Host ("  安装到本机：Add-AppxPackage -Path `"{0}`"" -f $info.Path)
    Add-AppxPackage -Path $info.Path -ErrorAction Stop
    $after = Get-NovsInstalledAppxVersion -Name $w.Name
    Write-Host ("  安装完成：{0} {1}" -f $w.Name, $after)
  }
  Write-Host ''
}

if (-not $any) { throw '没有可校验的 WinJS 官方包（目标列表为空）' }

if (-not $Install) {
  Write-Host '说明：'
  Write-Host '  * 构建分发：tools\build-signed.ps1 -Platform <平台> -UseWinJS 会再次校验官方包，'
  Write-Host '    把对应官方 .appx 复制到 dist\<平台>\deps\；目标机 install.ps1 会在缺失/过旧时先装。'
  Write-Host '    （-UseWinJS 仅适用于 win81 / win8 / win8rp；win10 UWP 没有 WinJS 运行库，构建会直接报错。）'
  Write-Host '  * 本机开发：loose register 需本机已有对应框架包；可运行本脚本加 -Install 安装缺失/过旧项。'
  Write-Host '  * 应用页面用框架引用，例如：<script src="//Microsoft.WinJS.1.0/js/base.js"></script>'
  Write-Host '    （win81 为 //Microsoft.WinJS.2.0/...；win8rp 为 //Microsoft.WinJS.1.0.RC/...）；不要再用 src\WinJS 内置拷贝。'
}
