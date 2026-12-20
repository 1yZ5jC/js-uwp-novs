<#
.SYNOPSIS
  接手现成的 VS JS UWP 工程：由 package.appxmanifest 生成 AppxManifest.xml。
.DESCRIPTION
  VS 工程的 package.appxmanifest 与系统要的 AppxManifest.xml 几乎同构，差别只在
  Identity（VS 用模板 GUID + 签名主题）与 ms-resource: 字符串。本脚本在工程目录
  就地生成 AppxManifest.xml，工程目录随即变成“散装布局”，可直接
  register.ps1 -Src <工程目录> 注册运行；回到 VS 时删掉该文件即可。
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

$winjsNeeded = @(Get-ChildItem $ProjectDir -Filter *.html -Recurse -ErrorAction SilentlyContinue |
  Select-String -Pattern '/WinJS/' -List -ErrorAction SilentlyContinue)
if ($winjsNeeded.Count -gt 0 -and -not (Test-Path (Join-Path $ProjectDir 'WinJS'))) {
  Write-Warning '检测到代码引用 /WinJS/ 但工程目录里没有 WinJS：'
  Write-Warning '从 https://github.com/winjs/winjs/releases 下载 4.4 版，解压成 工程\WinJS\js\base.js 等结构。'
}
