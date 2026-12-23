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
  本文件被 sign.ps1 / build-signed.ps1 点引用（dot-source）。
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

function Get-NovsDefaultTimestampServer {
  # 默认公开 RFC 3161 时间戳服务器（仅当显式启用时间戳时才使用；断网构建默认不联网）
  return 'http://timestamp.digicert.com'
}

function Resolve-NovsTimestampSetting {
  <#
  .SYNOPSIS
    解析时间戳开关：-Timestamp 用默认公开服务器；-TimestampServer <url> 指定并启用；都不传则禁用。
  .DESCRIPTION
    返回实际要使用的时间戳服务器 URL；未启用时间戳时返回空字符串。
    显式指定 -TimestampServer 时必须是 http:// 或 https:// 地址；显式传空字符串会报错，避免静默降级。
  #>
  param(
    [switch]$Timestamp,
    [string]$TimestampServer = '',
    [bool]$ServerSpecified = $false
  )
  $want = [bool]$Timestamp -or $ServerSpecified
  if (-not $want) { return '' }
  $url = ''
  if ($ServerSpecified) {
    if ([string]::IsNullOrWhiteSpace($TimestampServer)) {
      throw '已显式指定 -TimestampServer，但服务器地址为空；要启用时间戳请传 -Timestamp（默认公开服务器）或提供 http(s) URL'
    }
    $url = $TimestampServer.Trim()
  }
  else {
    $url = Get-NovsDefaultTimestampServer
  }
  if ($url -notmatch '^https?://') {
    throw ("时间戳服务器地址不合法：'{0}'（须以 http:// 或 https:// 开头，例如 {1}）" -f $url, (Get-NovsDefaultTimestampServer))
  }
  return $url
}

function Get-NovsSigntoolSignArguments {
  <#
  .SYNOPSIS
    生成 signtool sign 参数数组。
  .DESCRIPTION
    默认带时间戳服务器时使用 RFC 3161：/tr <url> /td sha256；
    -LegacyTimestamp 时回退兼容格式：/t <url>。
    未传 TimestampServer 时不加任何时间戳参数（保持原有裸签名行为）。
  #>
  param(
    [Parameter(Mandatory = $true)][string]$PfxPath,
    [Parameter(Mandatory = $true)][string]$Password,
    [Parameter(Mandatory = $true)][string]$PackagePath,
    [string]$TimestampServer = '',
    [switch]$LegacyTimestamp
  )
  $signArgs = @('sign', '/fd', 'SHA256', '/f', $PfxPath, '/p', $Password)
  if ($TimestampServer) {
    if ($LegacyTimestamp) {
      $signArgs += @('/t', $TimestampServer)
    }
    else {
      $signArgs += @('/tr', $TimestampServer, '/td', 'sha256')
    }
  }
  $signArgs += $PackagePath
  return $signArgs
}

function Invoke-NovsSigntoolSign {
  <#
  .SYNOPSIS
    调用随仓库的 signtool.exe 签名，可选通过公开时间戳服务器副署时间戳。
  .DESCRIPTION
    - TimestampServer 为空：仅 SHA256 签名（与旧行为一致，不联网）。
    - TimestampServer 非空：优先 /tr <url> /td sha256（RFC 3161）；失败时自动回退 /t <url> 重试一次。
    - 两种时间戳方式都失败时抛出明确错误（包含两次退出码与服务器地址），不会静默产出无时间戳的包。
    使用与 Windows 8 自带 PowerShell 3.0 兼容的写法。
  #>
  param(
    [Parameter(Mandatory = $true)][string]$SigntoolPath,
    [Parameter(Mandatory = $true)][string]$PfxPath,
    [Parameter(Mandatory = $true)][string]$PackagePath,
    [string]$Password = 'novs',
    [string]$TimestampServer = ''
  )
  if (-not (Test-Path -LiteralPath $SigntoolPath)) { throw ("未找到 signtool：{0}" -f $SigntoolPath) }
  if (-not (Test-Path -LiteralPath $PfxPath)) { throw ("未找到签名证书 pfx：{0}" -f $PfxPath) }
  if (-not (Test-Path -LiteralPath $PackagePath)) { throw ("未找到要签名的包：{0}" -f $PackagePath) }

  $oldEap = $ErrorActionPreference
  $ErrorActionPreference = 'Continue'
  try {
    $signArgs1 = @(Get-NovsSigntoolSignArguments -PfxPath $PfxPath -Password $Password -PackagePath $PackagePath -TimestampServer $TimestampServer)
    $lines1 = @(& $SigntoolPath @signArgs1 2>&1 | ForEach-Object { [string]$_ })
    $code1 = $LASTEXITCODE
    if ($code1 -eq 0) {
      foreach ($line in $lines1) { Write-Host ("  " + $line) }
      $mode = 'None'
      if ($TimestampServer) { $mode = 'RFC3161' }
      return [pscustomobject]@{ ExitCode = 0; TimestampServer = $TimestampServer; TimestampMode = $mode }
    }

    foreach ($line in $lines1) { Write-Host ("  " + $line) }
    if (-not $TimestampServer) {
      throw ("signtool 失败，退出码 {0}" -f $code1)
    }

    Write-Warning ("RFC 3161 时间戳签名失败（退出码 {0}，服务器 {1}），自动回退兼容时间戳 /t 重试…" -f $code1, $TimestampServer)
    $signArgs2 = @(Get-NovsSigntoolSignArguments -PfxPath $PfxPath -Password $Password -PackagePath $PackagePath -TimestampServer $TimestampServer -LegacyTimestamp)
    $lines2 = @(& $SigntoolPath @signArgs2 2>&1 | ForEach-Object { [string]$_ })
    $code2 = $LASTEXITCODE
    foreach ($line in $lines2) { Write-Host ("  " + $line) }
    if ($code2 -ne 0) {
      throw ("signtool 时间戳签名失败：RFC 3161 (/tr ... /td sha256) 退出码 {0}，兼容模式 (/t) 退出码 {1}，服务器 {2}。`n  请检查网络/代理，或换一个公开时间戳服务器（-TimestampServer <URL>）；不需要时间戳可去掉 -Timestamp/-TimestampServer。`n  RFC 3161 输出：{3}`n  兼容模式输出：{4}" -f $code1, $code2, $TimestampServer, ($lines1 -join ' | '), ($lines2 -join ' | '))
    }
    Write-Warning ("已回退兼容时间戳（/t）签名成功：{0}" -f $TimestampServer)
    return [pscustomobject]@{ ExitCode = 0; TimestampServer = $TimestampServer; TimestampMode = 'Legacy' }
  }
  finally {
    $ErrorActionPreference = $oldEap
  }
}
