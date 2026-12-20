<#
.SYNOPSIS
  宿主架构检测 + 随仓库签名工具定位（x64 / ia32 双架构）。
.DESCRIPTION
  工具链原则：打包用纯 PowerShell 的 pack.ps1（手写 ZIP，不用 makeappx），
  唯一的外部 exe 是签名工具 signtool.exe——按架构各放一套：
    tools\signtool\x64\signtool.exe
    tools\signtool\x86\signtool.exe
  （每个目录 = signtool.exe + 同架构全部 *.dll，来自 nuget Microsoft.Windows.SDK.BuildTools；
    可用 sign.ps1 -FetchSigntool 重新下载并同时铺好 x64 / x86 两套。）
  本文件被 sign.ps1 / build-for-80.ps1 / build-signed.ps1 点引用（dot-source）。
  架构只看当前 PowerShell 进程位宽：
    - 32 位 PowerShell → 'x86'（真 32 位 Windows，或 x64 Windows 上从 SysWOW64 启动的 32 位 PS）
    - 64 位 PowerShell → 'x64'
  32 位进程只选 x86 工具（真 32 位 Windows 上不存在 x64 运行环境）；因此在 ia32 环境里
  什么都不用改，脚本自动落到 tools\signtool\x86\。
#>

function Get-NovsHostArch {
  # 32 位进程 [IntPtr]::Size = 4；64 位进程 = 8
  if ([IntPtr]::Size -eq 4) { return 'x86' }
  return 'x64'
}

function Find-NovsSigntool {
  <#
  .SYNOPSIS
    按宿主架构定位随仓库的 signtool.exe，返回完整路径或 $null。
  .DESCRIPTION
    查找顺序：
      1) tools\signtool\<arch>\signtool.exe（首选，双架构自包含）
      2) 仅 x64 宿主：若 x64 版缺失而仓库里只有 x86 版，退回 tools\signtool\x86\signtool.exe
         （x64 Windows 的 WOW64 可运行 x86 工具；x86 宿主绝不退回 x64）
  #>
  [CmdletBinding()]
  param(
    [Parameter(Mandatory = $true)][string]$Root,      # 项目根 js-uwp-novs
    [string]$Arch = (Get-NovsHostArch)
  )
  $p = Join-Path $Root ("tools\signtool\{0}\signtool.exe" -f $Arch)
  if (Test-Path -LiteralPath $p) { return (Resolve-Path -LiteralPath $p).Path }
  if ($Arch -ne 'x86') {
    $alt = Join-Path $Root 'tools\signtool\x86\signtool.exe'
    if (Test-Path -LiteralPath $alt) { return (Resolve-Path -LiteralPath $alt).Path }
  }
  return $null
}
