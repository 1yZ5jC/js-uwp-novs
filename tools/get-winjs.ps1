<#
.SYNOPSIS
  当应用真的需要 WinJS 时，把 WinJS 1.0 库（js + css）从本机已安装的
  Microsoft.WinJS.1.0 框架包提取到 src\WinJS\，供 default.html 引用。
.EXAMPLE
  powershell -File tools\get-winjs.ps1
  # 之后在 default.html 里：
  #   <link href="/WinJS/css/ui-dark.css" rel="stylesheet" />
  #   <script src="/WinJS/js/base.js"></script>
 #>
param([string]$Dest = (Join-Path $PSScriptRoot '..\src\WinJS'))

$ErrorActionPreference = 'Stop'
$fw = Get-AppxPackage -Name 'Microsoft.WinJS.1.0' -ErrorAction SilentlyContinue
if (-not $fw) {
  throw '本机未安装 Microsoft.WinJS.1.0 框架包。可从 Windows 8 SDK 的 WinJS 扩展 SDK 侧载，或从 GitHub（winjs/winjs）取 4.x 放入 src\WinJS。'
}

$loc = $fw.InstallLocation
New-Item -ItemType Directory -Force -Path $Dest | Out-Null
Copy-Item (Join-Path $loc 'js')  (Join-Path $Dest 'js')  -Recurse -Force
Copy-Item (Join-Path $loc 'css') (Join-Path $Dest 'css') -Recurse -Force

Write-Host "已提取 WinJS 1.0 库到 $Dest（js + css）"
Write-Host ''
Write-Host '两种使用方式：'
Write-Host '  A) 框架引用（真实 8.x 应用的做法，推荐）：'
Write-Host '     1. new-manifest.ps1 -UseWinJS 声明 PackageDependency（框架包需在目标机侧载）'
Write-Host '     2. default.html 里直接引用框架包：<script src="//Microsoft.WinJS.1.0/js/base.js"></script>'
Write-Host '  B) 内置拷贝（本脚本刚做的）：default.html 引用 /WinJS/js/base.js，'
Write-Host '     优点是不依赖框架包是否安装，代价是库随应用一起分发。'
Write-Host '提示：8.1 目标用 WinJS 2.0（Microsoft.WinJS.2.0 框架包），本机当前未安装该框架。'
