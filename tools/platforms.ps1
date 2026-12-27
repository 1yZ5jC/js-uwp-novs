# 平台档案（单一事实来源）：所有目标平台的差异点、清单形态、资源、构建输出目录与标记。
# 被 new-manifest.ps1 / build-signed.ps1 / gui.ps1 / 发行指引模板共同使用；
# make-icons.ps1 生成全部资源的“并集”，这样切换平台时 src\images 永远齐备。
# 注意：本文件用 [ordered] 保持顺序（PS3+ 支持），GUI 下拉/文档按同一顺序展示。

# 官方 WinJS 框架包的发布者（与 AppxManifest Identity Publisher / 签名证书主题一致）
$WinJSOfficialPublisher = 'CN=Microsoft Corporation, O=Microsoft Corporation, L=Redmond, S=Washington, C=US'

$Platforms = [ordered]@{
  'win10' = @{
    Label        = 'Windows 10 / 11 / Server 2016+'
    Note         = 'uap 清单（foundation/windows10 + uap，TargetDeviceFamily Windows.Universal）；本机可注册/安装/运行'
    Assets       = @(
      'Square44x44Logo.png（44x44）',
      'Square150x150Logo.png（150x150）',
      'StoreLogo.png（50x50）',
      'SplashScreen.png（620x300）'
    )
    AssetFiles   = @('Square44x44Logo.png', 'Square150x150Logo.png', 'StoreLogo.png', 'SplashScreen.png')
    Namespace    = 'http://schemas.microsoft.com/appx/manifest/foundation/windows10'
    OsMin        = ''
    OsMax        = ''
    CompatMinBuild = ''
    CompatCheck  = $false
    ManifestDesc = 'UAP 清单（foundation/windows10 + uap，按需附加 rescap/uap2/uap3/uap4/uap6/uap7/uap11；TargetDeviceFamily Windows.Universal MinVersion 默认 10.0.10240.0，可按能力提升至 10.0.10586.0/14393/15063/17134/17763/18362/19645 等，MaxVersionTested 默认 10.0.19045.0（Insider Preview 开发选项可到 26100））'
    TargetOs     = 'Windows 10 / 11（MinVersion 默认 10.0.10240+；声明较新能力时可提升 MinVersion，详见测试指引）'
    ExpectedUA   = 'Windows NT 10.0 / MSAppHost/3.0（本机实测）'
    # 业务事实：Windows 10/11 UWP 没有 WinJS 运行库（也没有 UWP 版 Microsoft.WinJS 框架包），
    # 不能像 Win8/8.1 那样声明 WinJS PackageDependency；UWP 应用若要用 WinJS 只能把 JS 库随应用本地分发。
    SupportsWinJS = $false
    WinJSUnsupportedReason = 'Windows 10/11 UWP 没有 WinJS 运行库，不能声明 WinJS 框架包依赖（WinJS 1.0/2.0 官方框架包仅适用于 win81 / win8 / win8rp）'
    BuildNotes   = @(
      '页面必须是外链 css/js（Win10 本地上下文 CSP 禁止内联脚本），构建会自检。',
      'UWP 没有 WinJS 运行库：不支持 -UseWinJS 框架依赖；页面若需 WinJS 请随应用本地打包 JS 库（不能用 PackageDependency）。',
      'Windows 10 能力受 TargetDeviceFamily MinVersion 约束：默认 10.0.10240.0；声明 uap/uap2/uap3/uap4/uap6/uap7/uap11/rescap 或较新能力（如 confirmAppClose、broadFileSystemAccess）时按官方最低版本提醒，可用 -MinVersion、project.json 的 win10MinVersion 或 GUI 提升。版本号与发行版对照（10240=1507 … 19045=22H2）见 CUI tools\win10-versions.ps1 与 GUI 提示。',
      'Insider Preview 开发（-AllowInsiderDowngrade / project.json 的 win10InsiderDowngrade / GUI 勾选）：解锁全部能力（不再按 MinVersion 置灰）；MinVersion 可设 9841–26100（下探旧 Technical Preview 构建 / 上移一个大版本到 Windows 11 新功能集）；能力最低版本不足改为开发提醒。仅开发测试。',
      '窗口按宽度响应式：>=960px 三栏、640–959px 两栏、<=639px 单栏。'
    )
  }
  'win81' = @{
    Label        = 'Windows 8.1'
    Note         = 'm2 清单（Prerequisites 6.3.0/6.3.0，本机可注册/安装/运行）'
    Assets       = @(
      'Square150x150Logo.png（150x150）',
      'Square30x30Logo.png（30x30）',
      'StoreLogo.png（50x50）',
      'SplashScreen.png（620x300）'
    )
    AssetFiles   = @('Square150x150Logo.png', 'Square30x30Logo.png', 'StoreLogo.png', 'SplashScreen.png')
    Namespace    = 'http://schemas.microsoft.com/appx/2010/manifest'
    OsMin        = '6.3.0'
    OsMax        = '6.3.0'
    CompatMinBuild = '9600'
    CompatCheck  = $true
    ManifestDesc = 'appx/2010/manifest + m2:（appx/2013/manifest），Prerequisites 6.3.0/6.3.0'
    TargetOs     = 'Windows 8.1（6.3.9600）'
    ExpectedUA   = 'MSIE 11.0 / Windows NT 6.3 / Trident/7.0 / MSAppHost/2.0'
    SupportsWinJS = $true
    WinJSPackage = @{
      Name      = 'Microsoft.WinJS.2.0'
      Version   = '1.0.9600.17018'
      File      = 'Microsoft.WinJS.2.0_1.0.9600.17018_neutral__8wekyb3d8bbwe.appx'
      Sha256    = '550AE3BD8714F8237DC09AEDCED93E05EEF93EBBB096049BAB8CCEED060107D2'
      Publisher = $WinJSOfficialPublisher
    }
    BuildNotes   = @(
      '页面/脚本/样式必须为 UTF-8 with BOM（8.x 注册期预编译 JS 字节码必需），构建会自动补齐并逐项自检。',
      '窗口宽度 <1024px 时宿主按 320px snapped 单栏显示；>=960px 三栏、640–959px 两栏。'
    )
  }
  'win8' = @{
    Label        = 'Windows 8.0'
    Note         = '纯 2010 清单（Prerequisites 6.2.1/6.2.1，无 PRI）：真 8.0 RTM 机可装；本机实测也可安装并激活（宿主进入 8.0 兼容模式：MSIE 10.0 / Windows NT 6.2 / MSAppHost 1.0）'
    Assets       = @(
      'Logo.png（150x150）',
      'SmallLogo.png（30x30）',
      'StoreLogo.png（50x50）',
      'SplashScreen.png（620x300）'
    )
    AssetFiles   = @('Logo.png', 'SmallLogo.png', 'StoreLogo.png', 'SplashScreen.png')
    Namespace    = 'http://schemas.microsoft.com/appx/2010/manifest'
    OsMin        = '6.2.1'
    OsMax        = '6.2.1'
    CompatMinBuild = '9200'
    CompatCheck  = $true
    ManifestDesc = 'appx/2010/manifest，Prerequisites 6.2.1/6.2.1（Win8.0 RTM 的 6.2.9200 对应声明），无 PRI'
    TargetOs     = 'Windows 8.0 RTM（6.2.9200）'
    ExpectedUA   = 'MSIE 10.0 / Windows NT 6.2 / Trident/6.0 / MSAppHost/1.0'
    SupportsWinJS = $true
    WinJSPackage = @{
      Name      = 'Microsoft.WinJS.1.0'
      Version   = '1.0.9200.20789'
      File      = 'Microsoft.WinJS.1.0_1.0.9200.20789_neutral__8wekyb3d8bbwe.appx'
      Sha256    = '3A8E241DF7A176814262CC255B3A5336176969CEF08AD2C2726815AB6F4CF08F'
      Publisher = $WinJSOfficialPublisher
    }
    BuildNotes   = @(
      'Prerequisites 必须为 6.2.1/6.2.1（写 6.3.0 在真 8.0 会 0x80073CF9/0x8007000D）；不得打 resources.pri。',
      '页面/脚本/样式必须为 UTF-8 with BOM；窗口宽度 <1024px 时宿主按 320px snapped 单栏显示。'
    )
  }
  'win8rp' = @{
    Label        = 'Windows 8 Release Preview'
    Note         = 'Release Preview 范例形态的 2010 清单（Prerequisites 6.2.0/6.2.0，Identity ProcessorArchitecture=neutral，无 PRI）：对照桌面范例（6.2.8400.0 winmain_win8rc）；本机可安装验证，真机最终确认'
    Assets       = @(
      'Logo.png（150x150）',
      'SmallLogo.png（30x30）',
      'StoreLogo.png（50x50）',
      'SplashScreen.png（620x300）'
    )
    AssetFiles   = @('Logo.png', 'SmallLogo.png', 'StoreLogo.png', 'SplashScreen.png')
    Namespace    = 'http://schemas.microsoft.com/appx/2010/manifest'
    OsMin        = '6.2.0'
    OsMax        = '6.2.0'
    CompatMinBuild = '8400'
    CompatCheck  = $true
    ManifestDesc = 'appx/2010/manifest（含 build IgnorableNamespaces），Prerequisites 6.2.0/6.2.0（对照 Win8 Release Preview 6.2.8400 范例），Identity ProcessorArchitecture=neutral，无 PRI'
    TargetOs     = 'Windows 8 Release Preview（6.2.8400）'
    ExpectedUA   = 'MSIE 10.0 / Windows NT 6.2 / Trident/6.0 / MSAppHost/1.0（Release Preview 同代 IE10 内核）'
    SupportsWinJS = $true
    WinJSPackage = @{
      Name      = 'Microsoft.WinJS.1.0.RC'
      Version   = '1.0.8377.0'
      File      = 'Microsoft.WinJS.1.0.RC_1.0.8377.0_neutral__8wekyb3d8bbwe.appx'
      Sha256    = 'C0B7784F459BE8F0F717691415F604FBFA28E34867BF3C92564CE2F113045C81'
      Publisher = $WinJSOfficialPublisher
    }
    BuildNotes   = @(
      '清单对照 Windows 8 Release Preview 范例：OSMinVersion/OSMaxVersionTested 为 6.2.0/6.2.0，Identity 带 ProcessorArchitecture="neutral"，Properties 含 Description。',
      '页面/脚本/样式必须为 UTF-8 with BOM；窗口宽度 <1024px 时宿主按 320px snapped 单栏显示；真 6.2.8400 机器仍需最终确认。'
    )
  }
}

function Get-NovsPlatformProfile {
  param([Parameter(Mandatory = $true)][string]$Platform)
  if (-not $Platforms.Contains($Platform)) {
    throw ("未知平台：{0}（可选：{1}）" -f $Platform, (@($Platforms.Keys) -join ', '))
  }
  return $Platforms[$Platform]
}

function Get-NovsWinJSPackageInfo {
  # 返回平台对应的官方 WinJS 框架包元数据（Name/Version/File/Sha256/Publisher）；
  # win10（UWP）没有 WinJS 运行库，调用时给出明确错误。
  param([Parameter(Mandatory = $true)][string]$Platform)
  $pf = Get-NovsPlatformProfile -Platform $Platform
  if (-not [bool]$pf.SupportsWinJS -or -not $pf.WinJSPackage) {
    $reason = '该平台不支持 WinJS 框架包依赖'
    if ($pf.WinJSUnsupportedReason) { $reason = [string]$pf.WinJSUnsupportedReason }
    throw ("{0}：{1}" -f $Platform, $reason)
  }
  return $pf.WinJSPackage
}

function Get-NovsWinJSPlatforms {
  # 支持 WinJS 官方框架包依赖的平台（当前为 win81 / win8 / win8rp；不含 win10 UWP）
  $list = @()
  foreach ($k in @($Platforms.Keys)) {
    if ([bool]$Platforms[$k].SupportsWinJS) { $list += $k }
  }
  return $list
}

function Get-NovsWinJSDependencyLine {
  # 测试指引/文档用的一行摘要：-Declared 表示本次构建真的声明了依赖并携带官方包。
  param(
    [Parameter(Mandatory = $true)][string]$Platform,
    [switch]$Declared
  )
  $pf = Get-NovsPlatformProfile -Platform $Platform
  if (-not [bool]$pf.SupportsWinJS -or -not $pf.WinJSPackage) {
    if ($Declared) {
      throw ("{0}：{1}" -f $Platform, $(if ($pf.WinJSUnsupportedReason) { $pf.WinJSUnsupportedReason } else { '该平台不支持 WinJS 框架包依赖' }))
    }
    return '不适用：Windows 10/11 UWP 没有 WinJS 运行库，不声明 WinJS 框架依赖（官方框架包仅 win81 / win8 / win8rp 支持）'
  }
  $w = $pf.WinJSPackage
  if ($Declared) {
    return ("已声明 {0}（MinVersion {1}）；官方包随本目录 deps\{2} 携带（SHA256 {3}）；install.ps1 在目标机缺失/过旧时先自动安装" -f $w.Name, $w.Version, $w.File, $w.Sha256)
  }
  return ("未声明（本演示应用不使用 WinJS）；启用时声明 {0}（MinVersion {1}），官方包随 dist\{2}\deps\ 携带" -f $w.Name, $w.Version, $Platform)
}

function Get-NovsPlatformMarker {
  param([Parameter(Mandatory = $true)][string]$Platform)
  if (-not $Platforms.Contains($Platform)) {
    throw ("未知平台：{0}（可选：{1}）" -f $Platform, (@($Platforms.Keys) -join ', '))
  }
  return ('NOVS-PLATFORM: {0}' -f $Platform)
}

function Get-NovsXmlPlatformMarker {
  param([Parameter(Mandatory = $true)][string]$Platform)
  return ('<!-- {0} -->' -f (Get-NovsPlatformMarker -Platform $Platform))
}

function Get-NovsTextPlatformMarker {
  param([Parameter(Mandatory = $true)][string]$Platform)
  return ('# {0}' -f (Get-NovsPlatformMarker -Platform $Platform))
}

function Test-NovsPlatformMarker {
  # 校验文本最后一个非空行是否就是目标平台的标记（XML 注释或 # 注释两种形态）。
  param(
    [AllowNull()][AllowEmptyString()][string]$Text,
    [Parameter(Mandatory = $true)][string]$Platform,
    [switch]$TextStyle
  )
  if ([string]::IsNullOrEmpty($Text)) { return $false }
  $expected = if ($TextStyle) { Get-NovsTextPlatformMarker -Platform $Platform } else { Get-NovsXmlPlatformMarker -Platform $Platform }
  $lines = @($Text -split "`r?`n" | Where-Object { $_.Trim().Length -gt 0 })
  if ($lines.Count -eq 0) { return $false }
  return ($lines[$lines.Count - 1].Trim() -eq $expected)
}
