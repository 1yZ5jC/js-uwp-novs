<#
.SYNOPSIS
  接手现成的 VS JS UWP 工程：由 package.appxmanifest 生成 AppxManifest.xml。
.DESCRIPTION
  VS 工程的 package.appxmanifest 与系统要的 AppxManifest.xml 几乎同构，差别只在
  Identity（VS 用模板 GUID + 签名主题）与 ms-resource: 字符串。本脚本在工程目录
  就地生成 AppxManifest.xml，工程目录随即变成“散装布局”，可直接
  register.ps1 -Src <工程目录> 注册运行；回到 VS 时删掉该文件即可。
  WinJS 依赖不再使用工程内拷贝（/WinJS/），请在清单保留 PackageDependency 并在页面用
  //Microsoft.WinJS.* 框架引用；本工具链构建时把官方包放进 dist\<平台>\deps\。
 #>
param(
  [Parameter(Mandatory = $true)][string]$ProjectDir,
  [string]$Name,
  [string]$Publisher,
  [string]$Version,
  [string]$DisplayName
)

$ErrorActionPreference = 'Stop'
$srcManifest = Join-Path $ProjectDir 'package.appxmanifest'
if (-not (Test-Path $srcManifest)) { throw "未找到 $srcManifest —— 这不是 VS 的 UWP 工程目录？" }

[xml]$m = Get-Content $srcManifest -Raw -Encoding UTF8
$ns = New-Object System.Xml.XmlNamespaceManager($m.NameTable)
# 自适应：Win10 工程为 foundation/windows10，Win8/8.1 工程为 appx/2010/manifest
$ns.AddNamespace('d', $m.DocumentElement.NamespaceURI)

$id = $m.SelectSingleNode('//d:Identity', $ns)
if ($Name) { $id.Name = $Name }
if ($Publisher) { $id.Publisher = $Publisher }
if ($Version) { $id.Version = $Version }

if ($DisplayName) {
  # 把 ms-resource: 占位替换为字面量（没有 makepri 生成 PRI 时的务实做法）
  foreach ($n in $m.SelectNodes('//*[@DisplayName]', $ns)) {
    if ($n.GetAttribute('DisplayName') -like 'ms-resource:*') { $n.SetAttribute('DisplayName', $DisplayName) }
  }
  foreach ($n in $m.SelectNodes('//d:Properties/d:DisplayName', $ns)) {
    if ($n.InnerText -like 'ms-resource:*') { $n.InnerText = $DisplayName }
  }
}

if ($m.FirstChild.NodeType -ne [System.Xml.XmlNodeType]::XmlDeclaration) {
  $decl = $m.CreateXmlDeclaration('1.0', 'utf-8', $null)
  [void]$m.InsertBefore($decl, $m.FirstChild)
}

$out = Join-Path $ProjectDir 'AppxManifest.xml'
$m.Save($out)
Write-Host "已生成 $out"
Write-Host "下一步：powershell -File tools\register.ps1 -Src `"$ProjectDir`" -Launch"

$htmlFiles = @(Get-ChildItem $ProjectDir -Filter *.html -Recurse -ErrorAction SilentlyContinue)
# 按 VS 工程根命名空间区分：UWP（foundation/windows10）与 8.x（appx/2010/manifest）的 WinJS 语义不同
$isUwp = $m.DocumentElement.NamespaceURI -eq 'http://schemas.microsoft.com/appx/manifest/foundation/windows10'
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
