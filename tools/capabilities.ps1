# 应用能力（权限）目录：Windows 8 / 8.1 / 10 商店应用可声明的能力，按平台代次生成正确的清单元素。
# 被 new-manifest.ps1 / build-signed.ps1 / gui.ps1 点源使用。全文件保持 Windows 8 自带 PowerShell 3.0 兼容写法。
#
# 命名空间方向（按真实系统包 DesktopAppInstaller 与 Win10 uap/rescap schema 核准，切勿记反）：
#   * 无前缀 <Capability>（foundation/windows10）：仅 3 类基础网络能力
#     internetClient / internetClientServer / privateNetworkClientServer
#   * <uap:Capability>（uap/windows10）：库、联系人/日历/通信账户等 uap 能力
#     （musicLibrary / picturesLibrary / videosLibrary / documentsLibrary / removableStorage /
#       sharedUserCertificates / userAccountInformation / appointments / contacts / phoneCall /
#       blockedChatMessages / chat 等）
#   * <DeviceCapability>（无前缀）：设备能力（webcam / microphone / location 等）——
#     三代系统一致（Windows 8 包 schema 官方示例即用 <DeviceCapability Name="webcam"/>）
#   * <rescap:Capability>（restrictedcapabilities）：受限/隐藏能力（broadFileSystemAccess、
#     runFullTrust、email 等）——需要 xmlns:rescap 声明并加入 IgnorableNamespaces（生成器自动处理）
#   * <uap4:Capability>（uap/windows10/4）：userDataTasks（1703 起；需要 xmlns:uap4 并加入
#     IgnorableNamespaces）——属于通用能力而非受限能力（见官方 element-uap4-capability）。
#   坑 1：把 internetClient 写成 <uap:Capability> 会被 0xC00CE169 拒绝（能力与命名空间不匹配）。
#   坑 2：email 不是 uap:Capability 枚举值（实测 0xC00CE169），官方 restricted capability 列表
#         要求写成 <rescap:Capability Name="email" />（实测本机部署栈安装成功）。
#   坑 3：uap7:Capability 页也列了 gazeInput，但官方 API 文档推荐 <DeviceCapability Name="gazeInput" />
#         （Windows.Devices.Input.Preview，Windows 10 1803/10.0.17134.0 起）；本目录沿用 DeviceCapability。
#   坑 4：官方受限能力名为 appDiagnostics（不是 diagnosticAccess）；Windows.System.AppDiagnosticInfo
#         为 Windows 10 1703/10.0.15063.0 起。
#
# Windows 10 最低系统版本（TargetDeviceFamily MinVersion）约束：
#   元素基线（官方 element-*-capability 文档 + What's different 页/真实清单校正，2026-12-24 复核）：
#     <Capability> / <DeviceCapability> = 10.0.10240.0
#     <uap:Capability> = 10.0.10240.0（1507）——官方 element-uap-capability 页标 1511(10586)，但
#       "What's different in Windows 10" 把 uap 命名空间列为 10240 新增（uap2 才是 10586），且 1507 时代
#       真实清单（Linphone：MinVersion 10.0.10069 / MaxVersionTested 10.0.10240 用了 uap:Capability
#       contacts / voipCall / removableStorage）表明 1507 即支持；按 10240 计（用户 2026-12-24 指出）。
#     <uap2:Capability> = 10.0.10586.0（1511）
#     <rescap:Capability> = 10.0.10240.0（1507）——命名空间/XSD 自 1507 存在；但仅 1507 时代的权限名可用，
#       后期新增名按条目 MinOs 覆盖：broadFileSystemAccess 17134、runFullTrust 14393、confirmAppClose 15063 等
#       （用户 2026-12-24 指出；EmailManager/AppCaptureSettings/PackageManager 均为 10.0.10240 引入佐证）
#     <uap3:Capability> = 10.0.14393.0（1607）；<uap4:Capability> = 10.0.15063.0（1703）
#     <uap6:Capability> = 10.0.17134.0（1803）；<uap7:Capability> = 10.0.17763.0（1809）
#     <uap11:Capability> = 10.0.19645.0（Windows 10 预览构建，Insider Preview 开发）
#   单项能力可能要求更高（如 confirmAppClose 15063、broadFileSystemAccess 17134、
#   unvirtualizedResources 18362），用目录条目的 MinOs / MinOsNote 标注；生成/构建/GUI 会提醒并
#   提供提升途径（-MinVersion / project.json 的 win10MinVersion / GUI 提升按钮）。
#
# Windows 8.0（6.2.x）能力枚举共 10 项（官方 element-capability 页）：基础网络 3 项 + 库 4 项
# （documentsLibrary/picturesLibrary/videosLibrary/musicLibrary）+ removableStorage +
# enterpriseAuthentication + sharedUserCertificates；设备能力一律走 <DeviceCapability>；
# contacts / appointments 为 8.1 新增，且 8.1 部署栈实测要求同样写成无前缀 <DeviceCapability>
# （写 <Capability> 报 0xC00CE169，写空 <m2:DeviceCapability> 报 0xC00CE011，写 <m2:Capability>
# 报 0xC00CE014）——三者均本机实测。

# 能力目录条目字段：Name / Cat（分类）/ Gen（最早支持的代次：win8 | win81 | win10）/ DisplayName / Note
# 可选字段：Element（win10 元素形态覆盖，如 uap4:Capability）/ MinOs（win10 最低版本覆盖，四段数字）/
#           MinOsNote（更高版本要求的原因，供提醒与 GUI 展示）
function Get-NovsCapabilityCatalog {
  return @(
    # ---- 基础网络（无前缀 <Capability>，三代通用）----
    [pscustomobject]@{ Name = 'internetClient';            Cat = 'network'; Gen = 'win8';  DisplayName = '互联网（客户端）';            Note = '出站访问互联网；不能作为服务器，无局域网访问' }
    [pscustomobject]@{ Name = 'internetClientServer';      Cat = 'network'; Gen = 'win8';  DisplayName = '互联网（客户端和服务器）';    Note = '出站 + 入站（可作为服务器）；无局域网访问' }
    [pscustomobject]@{ Name = 'privateNetworkClientServer';Cat = 'network'; Gen = 'win8';  DisplayName = '专用网络（客户端和服务器）';  Note = '家庭/公司内网出入站（近场多人游戏、DLNA 等）' }
    # win10 基础 <Capability> 另有 allJoyn / codeGeneration（官方 element-f-capability 枚举）；
    # 8.x 的 Capability 枚举没有这两项（Gen=win10，8.x 平台自动过滤）。
    [pscustomobject]@{ Name = 'allJoyn';                    Cat = 'network'; Gen = 'win10'; DisplayName = 'AllJoyn 设备发现与连接';     Note = '通过 AllJoyn 发现/连接邻近设备（Windows 10 基础能力，无前缀 <Capability>；较新系统已弃用）'; Element = 'Capability' }
    [pscustomobject]@{ Name = 'codeGeneration';             Cat = 'network'; Gen = 'win10'; DisplayName = '运行时代码生成';              Note = '应用运行时动态生成/执行代码（JS eval / new Function、JIT 类场景）；无前缀 <Capability>' ; Element = 'Capability' }

    # ---- 文件与媒体库 ----
    [pscustomobject]@{ Name = 'musicLibrary';              Cat = 'library'; Gen = 'win8';  DisplayName = '音乐库';                      Note = '枚举/增删音乐库文件（8.x 用文件选择器保存无需此能力）' }
    [pscustomobject]@{ Name = 'picturesLibrary';           Cat = 'library'; Gen = 'win8';  DisplayName = '图片库';                      Note = '枚举/增删图片库文件' }
    [pscustomobject]@{ Name = 'videosLibrary';             Cat = 'library'; Gen = 'win8';  DisplayName = '视频库';                      Note = '枚举/增删视频库文件' }
    [pscustomobject]@{ Name = 'removableStorage';          Cat = 'library'; Gen = 'win8';  DisplayName = '可移动存储';                  Note = 'U盘/SD 卡等可移动设备上读写对应库类型的文件' }
    [pscustomobject]@{ Name = 'documentsLibrary';          Cat = 'library'; Gen = 'win8';  DisplayName = '文档库（已弃用）';            Note = '文档库直接访问；8.x 时代商店即拒绝上架、Win10 已弃用——新应用请用文件选择器' }
    [pscustomobject]@{ Name = 'objects3D';                 Cat = 'library'; Gen = 'win10'; DisplayName = '3D 对象库';                   Note = '3D 对象（.3mf 等）库读取；Win10 用 <uap:Capability>' }

    # ---- 设备 ----
    [pscustomobject]@{ Name = 'webcam';                    Cat = 'device';  Gen = 'win8';  DisplayName = '网络摄像头';                  Note = '摄像头视频流（首次使用需用户同意）' }
    [pscustomobject]@{ Name = 'microphone';                Cat = 'device';  Gen = 'win8';  DisplayName = '麦克风';                      Note = '麦克风音频流（首次使用需用户同意）' }
    [pscustomobject]@{ Name = 'location';                  Cat = 'device';  Gen = 'win8';  DisplayName = '位置';                        Note = 'GNSS/Wi-Fi/IP 定位（用户可随时在设置中关闭）' }
    [pscustomobject]@{ Name = 'proximity';                 Cat = 'device';  Gen = 'win8';  DisplayName = '邻近感应（NFC）';             Note = 'NFC 近场多设备连接' }
    [pscustomobject]@{ Name = 'bluetooth.genericAttributeProfile'; Cat = 'device'; Gen = 'win81'; DisplayName = '蓝牙 GATT';            Note = '蓝牙低功耗 GATT 设备（8.1 起）' }
    [pscustomobject]@{ Name = 'bluetooth.rfcomm';          Cat = 'device';  Gen = 'win81'; DisplayName = '蓝牙 RFCOMM';                 Note = '经典蓝牙 SPP/串口类连接（8.1 起）' }
    [pscustomobject]@{ Name = 'humanInterfaceDevice';      Cat = 'device';  Gen = 'win81'; DisplayName = '人机接口设备（HID）';         Note = 'HID 设备；商店上架需专项审核' }
    [pscustomobject]@{ Name = 'pointOfService';            Cat = 'device';  Gen = 'win10'; DisplayName = '销售点（POS）设备';           Note = '条码扫描器/收据打印机等 POS 外设' }
    [pscustomobject]@{ Name = 'usb';                       Cat = 'device';  Gen = 'win10'; DisplayName = 'USB 设备';                    Note = '自定义 USB 设备直连；商店上架需专项审核' }
    [pscustomobject]@{ Name = 'wiFiControl';               Cat = 'device';  Gen = 'win10'; DisplayName = 'Wi-Fi 控制';                  Note = '扫描 Wi-Fi 网络、发起连接' }
    [pscustomobject]@{ Name = 'serialcommunication';       Cat = 'device';  Gen = 'win10'; DisplayName = '串口通信';                    Note = 'SerialDevice/串口（Win10 10240 起；1809 前需在 DeviceCapability 下声明子 Device 元素）' }
    [pscustomobject]@{ Name = 'activity';                  Cat = 'device';  Gen = 'win10'; DisplayName = '活动识别';                    Note = '运动/步数等活动传感器' }
    [pscustomobject]@{ Name = 'lowLevel';                  Cat = 'device';  Gen = 'win10'; DisplayName = '低级别设备访问';              Note = '自定义驱动低级设备访问；商店上架需专项审核' }
    [pscustomobject]@{ Name = 'gazeInput';                 Cat = 'device';  Gen = 'win10'; DisplayName = '视线追踪';                    Note = '眼动仪输入（Win10 1803/17134 起；官方 API 文档推荐 DeviceCapability，uap7:Capability 写法为 1809/17763）'; MinOs = '10.0.17134.0'; MinOsNote = 'Windows.Devices.Input.Preview / 眼动仪 API 为 Windows 10 1803（10.0.17134.0）起' }

    # ---- 通信与账户 ----
    [pscustomobject]@{ Name = 'contacts';                  Cat = 'comm';    Gen = 'win81'; DisplayName = '联系人';                      Note = '跨联系人来源的聚合联系人视图（8.1 起）' }
    [pscustomobject]@{ Name = 'appointments';              Cat = 'comm';    Gen = 'win81'; DisplayName = '日历（约会）';                Note = '读取日历约会（8.1 起）' }
    [pscustomobject]@{ Name = 'chat';                      Cat = 'comm';    Gen = 'win10'; DisplayName = '短信/聊天';                   Note = '读取/整理短信与聊天消息' }
    [pscustomobject]@{ Name = 'phoneCall';                 Cat = 'comm';    Gen = 'win10'; DisplayName = '电话线路';                    Note = '在通话线路上发起呼叫/查询线路元数据（VoIP 回调场景）' }
    [pscustomobject]@{ Name = 'userAccountInformation';    Cat = 'comm';    Gen = 'win10'; DisplayName = '用户账户信息';                Note = '用户名/头像等（Windows.System.UserProfile；必须用 uap 命名空间）' }
    [pscustomobject]@{ Name = 'blockedChatMessages';       Cat = 'comm';    Gen = 'win10'; DisplayName = '被拦截的短信';                Note = '读取被垃圾短信过滤器拦截的消息' }
    [pscustomobject]@{ Name = 'voipCall';                  Cat = 'comm';    Gen = 'win10'; DisplayName = 'VoIP 呼叫';                    Note = 'VoIP 通话线路/呼叫元数据（Windows.ApplicationModel.Calls；Win10 用 <uap:Capability>）' }
    [pscustomobject]@{ Name = 'sharedUserCertificates';    Cat = 'comm';    Gen = 'win8';  DisplayName = '共享用户证书';                Note = '智能卡/VPN 证书；商店上架需专项审核' }
    [pscustomobject]@{ Name = 'enterpriseAuthentication';  Cat = 'comm';    Gen = 'win8';  DisplayName = 'Windows 凭据（域身份验证）';  Note = '域内资源访问；商店上架需专项审核' }

    # ---- Win10 新式能力元素（uap2 / uap3 / uap4 / uap6 / uap7，官方 element-*-capability 枚举）----
    # 这些元素不在模板默认的 uap 命名空间里：生成器按需注入 xmlns:uapN 并加入 IgnorableNamespaces；
    # 元素基线即其最低系统版本（uap2=10586 / uap3=14393 / uap4=15063 / uap6=17134 / uap7=17763）。
    [pscustomobject]@{ Name = 'phoneCallHistoryPublic';    Cat = 'modern';  Gen = 'win10'; DisplayName = '公共通话记录';              Note = '读取公共通话记录（Windows.ApplicationModel.Calls.PhoneCallHistory；uap2 元素）'; Element = 'uap2:Capability' }
    [pscustomobject]@{ Name = 'spatialPerception';         Cat = 'modern';  Gen = 'win10'; DisplayName = '空间感知';                  Note = '空间映射/全息空间感知（HoloLens 等；uap2 元素）'; Element = 'uap2:Capability' }
    [pscustomobject]@{ Name = 'backgroundMediaPlayback';   Cat = 'modern';  Gen = 'win10'; DisplayName = '后台媒体播放';              Note = '应用切到后台时继续播放音频/视频；uap3 元素'; Element = 'uap3:Capability' }
    [pscustomobject]@{ Name = 'userNotificationListener';  Cat = 'modern';  Gen = 'win10'; DisplayName = '用户通知监听';              Note = '读取系统通知中心里其他应用的通知（需用户授权）；uap3 元素'; Element = 'uap3:Capability' }
    [pscustomobject]@{ Name = 'remoteSystem';              Cat = 'modern';  Gen = 'win10'; DisplayName = '远程系统发现';              Note = '发现/连接附近的远程系统（Project Rome / CDP）；uap3 元素'; Element = 'uap3:Capability' }
    [pscustomobject]@{ Name = 'offlineMapsManagement';     Cat = 'modern';  Gen = 'win10'; DisplayName = '离线地图管理';              Note = '下载/管理离线地图（Windows.Services.Maps.OfflineMaps）；uap4 元素'; Element = 'uap4:Capability' }
    [pscustomobject]@{ Name = 'userDataTasks';             Cat = 'modern';  Gen = 'win10'; DisplayName = '任务/待办数据';              Note = 'Windows.ApplicationModel.UserDataTasks（任务、提醒）；官方为通用能力而非受限能力'; Element = 'uap4:Capability' }
    [pscustomobject]@{ Name = 'graphicsCapture';           Cat = 'modern';  Gen = 'win10'; DisplayName = '图形捕获';                  Note = '捕获屏幕/窗口的图形内容（Windows.Graphics.Capture 等）；uap6 元素'; Element = 'uap6:Capability' }
    [pscustomobject]@{ Name = 'globalMediaControl';        Cat = 'modern';  Gen = 'win10'; DisplayName = '全局媒体控制';              Note = '全局媒体传输控制（系统媒体控件/会话）；uap7 元素'; Element = 'uap7:Capability' }
    # uap11:Capability（Windows 10 预览构建 19645 起，官方 element-uap11-capability）——新一代图形捕获能力；
    # 最低版本 10.0.19645.0 高于公开发行版上限 19045，属于“新大版本/Insider Preview 功能集”：
    # 默认按版本置灰；启用 Insider Preview 开发选项解锁后可勾选（也可把 MinVersion 提到 19645+）。
    [pscustomobject]@{ Name = 'graphicsCaptureProgrammatic'; Cat = 'modern'; Gen = 'win10'; DisplayName = '编程式图形捕获';        Note = '以编程方式捕获屏幕/窗口（Windows.Graphics.Capture 编程捕获）；uap11 元素，Windows 10 预览构建 19645 起'; Element = 'uap11:Capability' }
    [pscustomobject]@{ Name = 'graphicsCaptureWithoutBorder'; Cat = 'modern'; Gen = 'win10'; DisplayName = '无边框图形捕获';        Note = '捕获窗口时去掉边框（Windows.Graphics.Capture）；uap11 元素，Windows 10 预览构建 19645 起'; Element = 'uap11:Capability' }

    # ---- 受限 / 隐藏（rescap:Capability，仅 Windows 10）----
    [pscustomobject]@{ Name = 'email';                     Cat = 'restricted'; Gen = 'win10'; DisplayName = '电子邮件';                 Note = '读取/整理/发送系统邮箱里的邮件（Windows.ApplicationModel.Email；受限能力，商店通常不批准）' }
    [pscustomobject]@{ Name = 'broadFileSystemAccess';     Cat = 'restricted'; Gen = 'win10'; DisplayName = '全部文件读取（隐藏）';     Note = '与当前用户相同的全文件系统访问，无文件选择器提示；安装后需在“设置→隐私→文件系统”手动开启；商店需人工审核'; MinOs = '10.0.17134.0'; MinOsNote = 'Windows 10 1803（10.0.17134.0）起引入；1809 起默认关闭，需用户在设置中开启' }
    [pscustomobject]@{ Name = 'runFullTrust';              Cat = 'restricted'; Gen = 'win10'; DisplayName = '完全信任进程';             Note = '桌面桥/打包 COM/全信任 Win32 组件'; MinOs = '10.0.14393.0'; MinOsNote = 'FullTrustProcessLauncher / 桌面桥为 Windows 10 1607（10.0.14393.0）起' }
    [pscustomobject]@{ Name = 'confirmAppClose';           Cat = 'restricted'; Gen = 'win10'; DisplayName = '应用关闭确认';             Note = '应用可拦截/延迟自身关闭（Win10 1703 起；旧版会安装失败并报“无法授权此应用请求的功能”）'; MinOs = '10.0.15063.0'; MinOsNote = '官方文档明确：Windows 10 1703（10.0.15063.0）起可请求，旧版安装失败' }
    [pscustomobject]@{ Name = 'appDiagnostics';            Cat = 'restricted'; Gen = 'win10'; DisplayName = '应用诊断';                 Note = '读取其他运行中应用的诊断信息（Windows.System.AppDiagnosticInfo；受限能力，商店通常不批准）'; MinOs = '10.0.15063.0'; MinOsNote = 'AppDiagnosticInfo 为 Windows 10 1703（10.0.15063.0）起' }
    [pscustomobject]@{ Name = 'packageQuery';              Cat = 'restricted'; Gen = 'win10'; DisplayName = '查询其他应用包';           Note = '枚举/查询本应用之外的包集合（PackageManager 相关成员按 API 版本可能要求更高系统）' }
    [pscustomobject]@{ Name = 'packageManagement';         Cat = 'restricted'; Gen = 'win10'; DisplayName = '包管理';                   Note = '直接安装/卸载其他应用包（不需要用户确认；PackageManager 相关成员按 API 版本可能要求更高系统）' }
    [pscustomobject]@{ Name = 'appCaptureServices';        Cat = 'restricted'; Gen = 'win10'; DisplayName = '游戏捕获服务';             Note = 'AppCaptureServices 屏幕录制'; MinOs = '10.0.15063.0'; MinOsNote = 'AppCaptureServices 类为 Windows 10 1703（10.0.15063.0）起' }
    [pscustomobject]@{ Name = 'appCaptureSettings';        Cat = 'restricted'; Gen = 'win10'; DisplayName = '游戏捕获设置';             Note = 'GameBar/捕获设置读写' }
    [pscustomobject]@{ Name = 'unvirtualizedResources';    Cat = 'restricted'; Gen = 'win10'; DisplayName = '非虚拟化资源';             Note = '写入虚拟化之外的注册表/文件位置（如 HKLM；对应 desktop6 元素为 Win10 1903 起）'; MinOs = '10.0.18362.0'; MinOsNote = 'desktop6 虚拟化关闭元素为 Windows 10 1903（10.0.18362.0）起' }
    [pscustomobject]@{ Name = 'devicePortalProvider';      Cat = 'restricted'; Gen = 'win10'; DisplayName = 'Device Portal 提供程序';   Note = '设备门户测试工具提供程序'; MinOs = '10.0.15063.0'; MinOsNote = 'Windows.System.Diagnostics.DevicePortal 为 Windows 10 1703（10.0.15063.0）起' }
  )
}

# 分类展示顺序与标题（GUI / 文档共用）
function Get-NovsCapabilityCategories {
  return @(
    [pscustomobject]@{ Id = 'network';    Title = '基础能力（无前缀 <Capability>：网络 / allJoyn / codeGeneration）' },
    [pscustomobject]@{ Id = 'library';    Title = '文件与媒体库（Win10 用 <uap:Capability>）' },
    [pscustomobject]@{ Id = 'device';     Title = '设备（全平台用 <DeviceCapability>）' },
    [pscustomobject]@{ Id = 'comm';       Title = '通信与账户（Win10 用 <uap:Capability>；Win8.1 的 contacts/appointments 用 <DeviceCapability>）' },
    [pscustomobject]@{ Id = 'modern';     Title = 'Win10 新式能力元素（uap2 / uap3 / uap4 / uap6 / uap7；最低 10586 / 14393 / 15063 / 17134 / 17763）' },
    [pscustomobject]@{ Id = 'restricted'; Title = '受限 / 隐藏能力（仅 Windows 10，<rescap:Capability>）' }
  )
}

# 平台 → 代次（能力支持的最小代次比较用）
function Get-NovsPlatformGeneration {
  param([Parameter(Mandatory = $true)][string]$Platform)
  switch ($Platform) {
    'win8'   { return 'win8' }
    'win8rp' { return 'win8' }
    'win81'  { return 'win81' }
    'win10'  { return 'win10' }
    default  { throw ("未知平台：{0}" -f $Platform) }
  }
}

function Test-NovsGenerationAtLeast {
  param(
    [Parameter(Mandatory = $true)][string]$PlatformGen,
    [Parameter(Mandatory = $true)][string]$MinGen
  )
  $order = @('win8', 'win81', 'win10')
  $a = [array]::IndexOf($order, $PlatformGen)
  $b = [array]::IndexOf($order, $MinGen)
  if ($a -lt 0 -or $b -lt 0) { throw ("代次不合法：{0}/{1}" -f $PlatformGen, $MinGen) }
  return ($a -ge $b)
}

function Get-NovsCapabilityEntry {
  # 按名称查目录条目；不存在返回 $null
  param([Parameter(Mandatory = $true)][string]$Name)
  $hit = @(Get-NovsCapabilityCatalog | Where-Object { $_.Name -eq $Name })
  if ($hit.Count -gt 0) { return $hit[0] }
  return $null
}

function Get-NovsCapabilitiesForPlatform {
  # 返回目标平台可用的能力条目（按目录顺序）
  param([Parameter(Mandatory = $true)][string]$Platform)
  $gen = Get-NovsPlatformGeneration -Platform $Platform
  return @(Get-NovsCapabilityCatalog | Where-Object { Test-NovsGenerationAtLeast -PlatformGen $gen -MinGen $_.Gen })
}

# ---- Windows 10 最低系统版本（TargetDeviceFamily MinVersion）约束与提醒 ----

function Get-NovsWin10DefaultMinVersion {
  # 默认最低版本：Windows 10 RTM 基线（模板默认值）
  return '10.0.10240.0'
}

function Get-NovsWin10MaxVersionTested {
  # 当前模板的 MaxVersionTested（MinVersion 不得高于它，避免 TargetDeviceFamily 区间反转）
  return '10.0.19045.0'
}

function Get-NovsWin10InsiderMaxVersionTested {
  # Insider Preview 开发模式下的 MinVersion / MaxVersionTested 上限：当前发版表内最大的大版本（Windows 11 24H2 = 26100）。
  return '10.0.26100.0'
}

function Get-NovsWin10NextMajorVersion {
  # 给“往上加一个大版本”用：返回版本表中比 $Version 高的下一个发行版（含 Windows 11 大版本）；没有则返回 ''。
  param([AllowNull()][AllowEmptyString()][string]$Version)
  if (-not $Version) { return '' }
  $cur = $null
  try { $cur = [version]$Version } catch { return '' }
  foreach ($r in @(Get-NovsWin10ReleaseTable)) {
    if (([version]$r.Version).CompareTo($cur) -gt 0) { return [string]$r.Version }
  }
  return ''
}

function Get-NovsWin10InsiderMinVersion {
  # 最早的 Windows 10 Insider Preview（Technical Preview）公开构建号 9841。
  # 仅当启用“旧版 Insider Preview 降级开发者选项”时，才允许 MinVersion 低于公开基线 10240。
  return '10.0.9841.0'
}

function Get-NovsWin10ReleaseTable {
  # Windows 10 / Windows 11 发行版对照表（版本号 → 发行版/别名/大版本族）——CUI/GUI 版本提示的单一来源。
  # Windows 10 覆盖 1507（10240）至 22H2（19045，= 默认 MaxVersionTested）；
  # Windows 11 大版本（22000/22621/22631/26100）属“新大版本功能集”：默认不允许当 MinVersion（上限 19045），
  # 启用 Insider Preview 开发选项后上限放宽到 26100（见 Get-NovsWin10InsiderMaxVersionTested）。
  return @(
    [pscustomobject]@{ Version = '10.0.10240.0'; Release = '1507'; Alias = 'RTM / 初始版本'; Family = 'Windows 10' }
    [pscustomobject]@{ Version = '10.0.10586.0'; Release = '1511'; Alias = 'November Update / 2015 年 11 月更新'; Family = 'Windows 10' }
    [pscustomobject]@{ Version = '10.0.14393.0'; Release = '1607'; Alias = 'Anniversary Update / 一周年更新'; Family = 'Windows 10' }
    [pscustomobject]@{ Version = '10.0.15063.0'; Release = '1703'; Alias = 'Creators Update / 创意者更新'; Family = 'Windows 10' }
    [pscustomobject]@{ Version = '10.0.16299.0'; Release = '1709'; Alias = 'Fall Creators Update / 秋季创意者更新'; Family = 'Windows 10' }
    [pscustomobject]@{ Version = '10.0.17134.0'; Release = '1803'; Alias = 'April 2018 Update / 2018 年 4 月更新'; Family = 'Windows 10' }
    [pscustomobject]@{ Version = '10.0.17763.0'; Release = '1809'; Alias = 'October 2018 Update / 2018 年 10 月更新'; Family = 'Windows 10' }
    [pscustomobject]@{ Version = '10.0.18362.0'; Release = '1903'; Alias = 'May 2019 Update / 2019 年 5 月更新'; Family = 'Windows 10' }
    [pscustomobject]@{ Version = '10.0.18363.0'; Release = '1909'; Alias = 'November 2019 Update / 2019 年 11 月更新'; Family = 'Windows 10' }
    [pscustomobject]@{ Version = '10.0.19041.0'; Release = '2004'; Alias = 'May 2020 Update / 2020 年 5 月更新'; Family = 'Windows 10' }
    [pscustomobject]@{ Version = '10.0.19042.0'; Release = '20H2'; Alias = 'October 2020 Update / 2020 年 10 月更新'; Family = 'Windows 10' }
    [pscustomobject]@{ Version = '10.0.19043.0'; Release = '21H1'; Alias = 'May 2021 Update / 2021 年 5 月更新'; Family = 'Windows 10' }
    [pscustomobject]@{ Version = '10.0.19044.0'; Release = '21H2'; Alias = 'November 2021 Update / 2021 年 11 月更新'; Family = 'Windows 10' }
    [pscustomobject]@{ Version = '10.0.19045.0'; Release = '22H2'; Alias = '2022 Update / 2022 年更新'; Family = 'Windows 10' }
    # ---- Windows 11 大版本（Insider Preview 开发选项开启后可作为 MinVersion，上限 26100）----
    [pscustomobject]@{ Version = '10.0.22000.0'; Release = '21H2'; Alias = '初始版本'; Family = 'Windows 11' }
    [pscustomobject]@{ Version = '10.0.22621.0'; Release = '22H2'; Alias = '2022 年更新'; Family = 'Windows 11' }
    [pscustomobject]@{ Version = '10.0.22631.0'; Release = '23H2'; Alias = '2023 年更新'; Family = 'Windows 11' }
    [pscustomobject]@{ Version = '10.0.26100.0'; Release = '24H2'; Alias = '2024 年更新'; Family = 'Windows 11' }
  )
}

function Get-NovsWin10VersionLabel {
  # 版本号 → 便于阅读的发行版标签（CUI/GUI 版本提示用）。
  #   10.0.15063.0 → 'Windows 10 版本 1703（创意者更新）'
  #   10.0.10166.0 → '旧版 Insider Preview 构建 10.0.10166.0（< 10240 公开基线，仅开发测试）'
  #   其他未知值   → '自定义/预览构建 <版本>'
  param([AllowNull()][AllowEmptyString()][string]$Version)
  $v = ''
  if ($null -ne $Version) { $v = $Version.Trim() }
  if (-not $v) { return '' }
  foreach ($r in @(Get-NovsWin10ReleaseTable)) {
    if ($r.Version -eq $v) {
      $aka = [string]$r.Alias
      if ($aka -match '/') { $aka = ($aka -split '/')[-1].Trim() }
      $fam = 'Windows 10'
      if ($r.PSObject.Properties['Family'] -and $r.Family) { $fam = [string]$r.Family }
      return ('{0} 版本 {1}（{2}）' -f $fam, $r.Release, $aka)
    }
  }
  try {
    if (([version]$v).CompareTo([version](Get-NovsWin10DefaultMinVersion)) -lt 0) {
      return ('旧版 Insider Preview 构建 {0}（低于 10240 公开基线，仅开发测试）' -f $v)
    }
  } catch { }
  return ('自定义/预览构建 {0}' -f $v)
}

function Test-NovsWin10InsiderPreviewVersion {
  # 是否低于 Windows 10 公开基线 10240（即 RTM 之前的 Insider Preview / Technical Preview 构建）
  param([Parameter(Mandatory = $true)][string]$Version)
  try { return (([version]$Version).CompareTo([version](Get-NovsWin10DefaultMinVersion)) -lt 0) } catch { return $false }
}

function Get-NovsWin10HostOsInfo {
  # 当前主机 OS 版本（版本提示用）：返回 Version / Caption（尽力而为，失败不抛错）
  $ver = [Environment]::OSVersion.Version
  $verText = ('{0}.{1}.{2}.{3}' -f $ver.Major, $ver.Minor, $ver.Build, $ver.Revision)
  $cap = ''
  try {
    $os = Get-CimInstance -ClassName Win32_OperatingSystem -ErrorAction Stop
    if ($os -and $os.Caption) { $cap = [string]$os.Caption }
  } catch { }
  if (-not $cap) {
    try { $cap = (Get-WmiObject -Class Win32_OperatingSystem -ErrorAction Stop).Caption } catch { }
  }
  if (-not $cap) { $cap = [Environment]::OSVersion.VersionString }
  return [pscustomobject]@{ Version = $verText; Caption = $cap }
}

function Resolve-NovsWin10MinVersion {
  # 校验并规范化 win10 TargetDeviceFamily MinVersion；空值回落到默认 10.0.10240.0
  # -AllowInsiderDowngrade（Insider Preview 开发选项）：
  #   ① 下限从公开基线 10240 放宽到最早 Technical Preview 构建 9841（旧版预览构建开发）；
  #   ② 上限从 19045 放宽到 26100（Windows 11 大版本 / 新版本功能集）。
  param(
    [AllowNull()][AllowEmptyString()][string]$MinVersion,
    [switch]$AllowInsiderDowngrade
  )
  $def = Get-NovsWin10DefaultMinVersion
  $max = Get-NovsWin10MaxVersionTested
  if ($AllowInsiderDowngrade) { $max = Get-NovsWin10InsiderMaxVersionTested }
  $raw = ''
  if ($null -ne $MinVersion) { $raw = $MinVersion.Trim() }
  if (-not $raw) { return $def }
  if ($raw -notmatch '^\d+\.\d+\.\d+\.\d+$') {
    throw ("MinVersion 格式不合法：'{0}'（应为四段数字，如 10.0.15063.0）" -f $MinVersion)
  }
  $ver = [version]$raw
  $defVer = [version]$def
  $maxVer = [version]$max
  $floor = $defVer
  if ($AllowInsiderDowngrade) { $floor = [version](Get-NovsWin10InsiderMinVersion) }
  if ($ver.CompareTo($floor) -lt 0) {
    if ($AllowInsiderDowngrade) {
      throw ("MinVersion 不能低于最早的 Windows 10 Insider Preview 构建 {0}（当前 {1}）" -f $floor, $raw)
    }
    throw ("MinVersion 不能低于 Windows 10 UWP 基线 {0}（当前 {1}）。`n  如确为面向较旧的 Insider Preview（Technical Preview）构建开发，可启用「Insider Preview 开发」选项：new-manifest.ps1 / build-signed.ps1 加 -AllowInsiderDowngrade，project.json 设 `"win10InsiderDowngrade`": true，或在 GUI 勾选「Insider Preview 开发（解锁新版本功能集）」；仅用于开发测试。" -f $def, $raw)
  }
  if ($ver.CompareTo($maxVer) -gt 0) {
    if (-not $AllowInsiderDowngrade) {
      throw ("MinVersion 不能高于 MaxVersionTested {0}（当前 {1}）。`n  如需面向更新的大版本（Windows 11 22000/22621/22631/26100 等新版本功能集），可启用「Insider Preview 开发」选项（-AllowInsiderDowngrade / project.json 的 win10InsiderDowngrade / GUI 勾选），上限提升到 {2}；或直接改用对应版本构建。" -f $max, $raw, (Get-NovsWin10InsiderMaxVersionTested))
    }
    throw ("MinVersion 不能高于 Insider Preview 开发模式上限 {0}（当前 {1}）" -f $max, $raw)
  }
  return $ver.ToString()
}

function Get-NovsCapabilityElementMinOs {
  # 元素基线最低 OS 版本（官方 element-*-capability 文档 + What's different 页/真实清单校正；2026-12-24 复核）
  param([Parameter(Mandatory = $true)][string]$Element)
  switch ($Element) {
    'Capability'       { return '10.0.10240.0' }
    'DeviceCapability' { return '10.0.10240.0' }
    'uap:Capability'   { return '10.0.10240.0' }   # 1507（10240）即支持（官方 element 页标 1511，按 What's different 的 uap=10240 + 1507 清单旁证校正）
    'uap2:Capability'  { return '10.0.10586.0' }
    'uap3:Capability'  { return '10.0.14393.0' }
    'uap4:Capability'  { return '10.0.15063.0' }
    'uap6:Capability'  { return '10.0.17134.0' }
    'uap7:Capability'  { return '10.0.17763.0' }
    'uap11:Capability' { return '10.0.19645.0' }
    'rescap:Capability'{ return '10.0.10240.0' }  # 1507 起命名空间可用（XSD 10240 即有）；按 Name 逐项看引入版本（见各条目 MinOs）
    default            { return '10.0.10240.0' }
  }
}

function Get-NovsCapabilityMinOs {
  # 目标平台 + 能力条目 → 所需的最低 Windows 10 版本（元素基线与单项覆盖取较高者）；非 win10 返回空串
  param(
    [Parameter(Mandatory = $true)][string]$Platform,
    [Parameter(Mandatory = $true)]$Capability
  )
  if ($Platform -ne 'win10') { return '' }
  $el = Get-NovsCapabilityElement -Platform 'win10' -Capability $Capability
  $req = [version](Get-NovsCapabilityElementMinOs -Element $el)
  if ($Capability.PSObject.Properties['MinOs'] -and $Capability.MinOs) {
    $ov = [version]([string]$Capability.MinOs)
    if ($ov.CompareTo($req) -gt 0) { $req = $ov }
  }
  return $req.ToString()
}

function Get-NovsCapabilityMinOsNote {
  # 说明最低版本依据（GUI 提示与测试指引用）
  param(
    [Parameter(Mandatory = $true)][string]$Platform,
    [Parameter(Mandatory = $true)]$Capability
  )
  if ($Platform -ne 'win10') { return '' }
  $el = Get-NovsCapabilityElement -Platform 'win10' -Capability $Capability
  $base = Get-NovsCapabilityElementMinOs -Element $el
  $req = Get-NovsCapabilityMinOs -Platform 'win10' -Capability $Capability
  $hasOverride = ($Capability.PSObject.Properties['MinOs'] -and $Capability.MinOs -and (([version]([string]$Capability.MinOs)).CompareTo([version]$base) -gt 0))
  if ($hasOverride -and $Capability.PSObject.Properties['MinOsNote'] -and $Capability.MinOsNote) { return [string]$Capability.MinOsNote }
  if ($Capability.PSObject.Properties['MinOsNote'] -and $Capability.MinOsNote) { return [string]$Capability.MinOsNote }
  return ('元素 <{0}> 最低 OS {1}' -f $el, $req)
}

function Get-NovsWin10MinVersionAnalysis {
  <#
  .SYNOPSIS
    分析 win10 所选能力对 TargetDeviceFamily MinVersion 的要求，给出是否需要提升及提醒文本素材。
  #>
  param(
    [Parameter(Mandatory = $true)][AllowEmptyCollection()][string[]]$Names,
    [AllowNull()][AllowEmptyString()][string]$CurrentMinVersion = '',
    [switch]$AllowInsiderDowngrade
  )
  $cur = Resolve-NovsWin10MinVersion -MinVersion $CurrentMinVersion -AllowInsiderDowngrade:$AllowInsiderDowngrade
  $curVer = [version]$cur
  $reqVer = [version](Get-NovsWin10DefaultMinVersion)
  $items = @()
  $needItems = @()
  $seen = @{}
  foreach ($name in @($Names)) {
    if (-not $name) { continue }
    $nm = ([string]$name).Trim()
    if (-not $nm -or $seen.ContainsKey($nm)) { continue }
    $seen[$nm] = $true
    $entry = Get-NovsCapabilityEntry -Name $nm
    if (-not $entry) { throw ("未知能力：'{0}'（可用能力见 tools\capabilities.ps1 目录 / GUI 权限管理面板）" -f $nm) }
    $el = Get-NovsCapabilityElement -Platform 'win10' -Capability $entry
    $minOs = Get-NovsCapabilityMinOs -Platform 'win10' -Capability $entry
    $note = Get-NovsCapabilityMinOsNote -Platform 'win10' -Capability $entry
    $item = [pscustomobject]@{ Name = $nm; Element = $el; MinOs = $minOs; Note = $note }
    $items += $item
    $v = [version]$minOs
    if ($v.CompareTo($reqVer) -gt 0) { $reqVer = $v }
    if ($v.CompareTo($curVer) -gt 0) { $needItems += $item }
  }
  $req = $reqVer.ToString()
  $needs = ($curVer.CompareTo($reqVer) -lt 0)
  return [pscustomobject]@{
    CurrentMinVersion      = $cur
    RequiredMinVersion     = $req
    NeedsRaise             = $needs
    AllowInsiderDowngrade  = [bool]$AllowInsiderDowngrade
    DowngradeActive        = ([bool]$AllowInsiderDowngrade -and $needs)
    RequiredItems          = @($needItems)
    Capabilities           = @($items)
    SuggestedCommand       = ('tools\new-manifest.ps1 -Platform win10 -MinVersion {0}' -f $req)
    BuildCommand           = ('tools\build-signed.ps1 -Platform win10 -MinVersion {0}' -f $req)
  }
}

function Get-NovsWin10MinVersionWarningText {
  # 生成统一的“最低版本不足”提醒文本（new-manifest / build-signed / GUI 共用）；无需提升返回空串。
  # 若已启用「Insider Preview 开发」选项（AllowInsiderDowngrade），改为输出 Insider Preview 开发提醒：
  # 不再要求提升，而是说明能力已解锁、低于文档最低版本的风险 + 如何回到正式支持范围。
  param([Parameter(Mandatory = $true)]$Analysis)
  if (-not $Analysis -or -not $Analysis.NeedsRaise) { return '' }
  $curLabel = Get-NovsWin10VersionLabel -Version $Analysis.CurrentMinVersion
  $reqLabel = Get-NovsWin10VersionLabel -Version $Analysis.RequiredMinVersion
  $itemText = (@($Analysis.RequiredItems | ForEach-Object { '{0}（<{1}>，最低 {2}：{3}）' -f $_.Name, $_.Element, $_.MinOs, (Get-NovsWin10VersionLabel -Version $_.MinOs) }) -join '、')
  if ($Analysis.PSObject.Properties['AllowInsiderDowngrade'] -and $Analysis.AllowInsiderDowngrade) {
    $lines = @(
      ('Windows 10 Insider Preview 开发提醒（已启用「Insider Preview 开发」选项）：当前 MinVersion={0}（{1}），低于所选能力的文档最低版本 {2}（{3}）。' -f $Analysis.CurrentMinVersion, $curLabel, $Analysis.RequiredMinVersion, $reqLabel),
      ('  涉及能力：{0}' -f $itemText),
      ('  说明：Insider Preview 开发模式已解锁全部能力（不再按 MinVersion 置灰）；在能力正式支持的系统版本（{0}）以下，安装可能失败或系统可能拒绝授权这些能力。' -f $Analysis.RequiredMinVersion),
      ('  如需回到正式支持范围：重新生成/打包时传 -MinVersion {0}（或去掉 -AllowInsiderDowngrade / 取消 GUI 勾选）。' -f $Analysis.RequiredMinVersion)
    )
    return ($lines -join "`n")
  }
  $lines = @(
    ('Windows 10 能力最低版本提醒：当前清单 MinVersion={0}（{1}），所选能力要求最低 {2}（{3}）。' -f $Analysis.CurrentMinVersion, $curLabel, $Analysis.RequiredMinVersion, $reqLabel),
    ('  涉及能力：{0}' -f $itemText),
    ('  风险：低于 {0} 的 Windows 10 设备可能安装失败，或系统拒绝授权这些能力（例如 confirmAppClose 在 1703 之前会报“无法授权此应用请求的功能”）。' -f $Analysis.RequiredMinVersion),
    '  提升途径（任选其一，重新生成清单/打包后生效）：',
    ('    1) 命令行：tools\new-manifest.ps1 -Platform win10 -MinVersion {0}' -f $Analysis.RequiredMinVersion),
    ('                tools\build-signed.ps1 -Platform win10 -MinVersion {0}' -f $Analysis.RequiredMinVersion),
    ('    2) 配置项：在 tools\project.json 增加 "win10MinVersion": "{0}"' -f $Analysis.RequiredMinVersion),
    '    3) 图形界面：主界面“Win10 最低版本”填写，或“权限管理”窗口点“提升最低版本”按钮',
    '    4) 若面向 Insider Preview 开发（含 Windows 11 新大版本 / 旧版预览构建，仅开发测试）：可启用「Insider Preview 开发」选项（-AllowInsiderDowngrade / GUI 勾选）：解锁全部能力、MinVersion 可设 9841–26100'
  )
  return ($lines -join "`n")
}

function Get-NovsCapabilityElement {
  # 平台 + 能力 → 清单元素（含命名空间前缀）。
  # 元素形态依据（官方 schema，2026-12-24 核准）：
  #   * Windows 8 包 schema（element-capability 页）：基础/库/企业能力共 10 项枚举
  #     （internetClient、internetClientServer、privateNetworkClientServer、documentsLibrary、
  #       picturesLibrary、videosLibrary、musicLibrary、enterpriseAuthentication、
  #       sharedUserCertificates、removableStorage），页面官方示例对设备用
  #     <DeviceCapability Name="microphone"/> / <DeviceCapability Name="webcam"/>；
  #   * 8.1 扩展 schema：8.1 新增 appointments/contacts，但本机部署栈实测要求写成无前缀
  #     <DeviceCapability>（写成 <Capability> 报 0xC00CE169；空 <m2:DeviceCapability> 报
  #     0xC00CE011；<m2:Capability> 报 0xC00CE014）；其余能力与设备继续沿用 8.0 形态；
  #   * Windows 10：基础 <Capability>（3 项网络）+ <uap:Capability> + <DeviceCapability>
  #     + <rescap:Capability>（受限/隐藏，需 IgnorableNamespaces；email 也在此列）。
  param(
    [Parameter(Mandatory = $true)][string]$Platform,
    [Parameter(Mandatory = $true)]$Capability   # 目录条目
  )
  $cat = [string]$Capability.Cat
  switch ($Platform) {
    'win10' {
      # 目录显式覆盖的元素形态优先（如 userDataTasks → uap4:Capability）
      if ($Capability.PSObject.Properties['Element'] -and $Capability.Element) { return [string]$Capability.Element }
      if ($cat -eq 'network')    { return 'Capability' }
      if ($cat -eq 'device')     { return 'DeviceCapability' }
      if ($cat -eq 'restricted') { return 'rescap:Capability' }
      return 'uap:Capability'   # library / comm
    }
    'win81' {
      if ($cat -eq 'device')     { return 'DeviceCapability' }
      # 8.1 新增的 contacts/appointments 在部署栈里只接受无前缀 <DeviceCapability>（实测）
      $nm = [string]$Capability.Name
      if ($nm -eq 'contacts' -or $nm -eq 'appointments') { return 'DeviceCapability' }
      return 'Capability'
    }
    default {                    # win8 / win8rp（appx/2010/manifest，6.2.x）
      if ($cat -eq 'device')     { return 'DeviceCapability' }
      return 'Capability'
    }
  }
}

# 元素 + 平台 → 期望的 XML 命名空间 URI（清单自检用）。
# 8.x 清单的 Capability/DeviceCapability 属于 appx/2010/manifest；win10 的属于 foundation/windows10。
function Get-NovsCapabilityNamespace {
  param(
    [Parameter(Mandatory = $true)][string]$Element,
    [Parameter(Mandatory = $true)][string]$Platform
  )
  $gen = Get-NovsPlatformGeneration -Platform $Platform
  switch ($Element) {
    'Capability' {
      if ($gen -eq 'win10') { return 'http://schemas.microsoft.com/appx/manifest/foundation/windows10' }
      return 'http://schemas.microsoft.com/appx/2010/manifest'
    }
    'uap:Capability' {
      return 'http://schemas.microsoft.com/appx/manifest/uap/windows10'
    }
    'uap2:Capability' {
      return 'http://schemas.microsoft.com/appx/manifest/uap/windows10/2'
    }
    'uap3:Capability' {
      return 'http://schemas.microsoft.com/appx/manifest/uap/windows10/3'
    }
    'uap4:Capability' {
      return 'http://schemas.microsoft.com/appx/manifest/uap/windows10/4'
    }
    'uap6:Capability' {
      return 'http://schemas.microsoft.com/appx/manifest/uap/windows10/6'
    }
    'uap7:Capability' {
      return 'http://schemas.microsoft.com/appx/manifest/uap/windows10/7'
    }
    'uap11:Capability' {
      return 'http://schemas.microsoft.com/appx/manifest/uap/windows10/11'
    }
    'DeviceCapability' {
      if ($gen -eq 'win10') { return 'http://schemas.microsoft.com/appx/manifest/foundation/windows10' }
      return 'http://schemas.microsoft.com/appx/2010/manifest'
    }
    'rescap:Capability' {
      return 'http://schemas.microsoft.com/appx/manifest/foundation/windows10/restrictedcapabilities'
    }
    default { throw ("未知能力元素：{0}" -f $Element) }
  }
}

function New-NovsCapabilitiesXml {
  <#
  .SYNOPSIS
    按平台把能力名列表编译为 <Capabilities> 内部 XML（含缩进）。
  .DESCRIPTION
    官方 windows10 schema 的 <Capabilities> 是顺序模型：
      CapabilityChoice{0,100}（Capability / uap:Capability / rescap:Capability 等混排）
      → CustomCapabilityChoice{0,1000} → DeviceCapability{0,1000}
    即 <DeviceCapability> 必须位于块内最后——生成器强制按此排序（用户勾选顺序无关）。
  .OUTPUTS
    PSCustomObject：Xml（元素行；空列表为空串）+ NeededNamespaces（需要额外 xmlns 与 IgnorableNamespaces 的前缀，
    如 rescap / uap2 / uap3 / uap4 / uap6 / uap7；uap 由模板固定声明，不在此列）；NeedsRescap / NeedsUap4 保留兼容。
  #>
  param(
    [Parameter(Mandatory = $true)][string]$Platform,
    [Parameter(Mandatory = $true)][AllowEmptyCollection()][string[]]$Names
  )
  $capLines = @()
  $deviceLines = @()
  $needsRescap = $false
  $needsUap4 = $false
  $needSet = @{}
  $nsOrder = @('rescap', 'uap2', 'uap3', 'uap4', 'uap6', 'uap7', 'uap11')
  foreach ($name in @($Names)) {
    $entry = Get-NovsCapabilityEntry -Name $name
    if (-not $entry) {
      throw ("未知能力：'{0}'（可用能力与名称见 tools\capabilities.ps1 目录 / GUI 权限管理面板）" -f $name)
    }
    $gen = Get-NovsPlatformGeneration -Platform $Platform
    if (-not (Test-NovsGenerationAtLeast -PlatformGen $gen -MinGen $entry.Gen)) {
      throw ("能力 {0} 不适用于平台 {1}（{2} 起才支持）" -f $name, $Platform, $entry.Gen)
    }
    $el = Get-NovsCapabilityElement -Platform $Platform -Capability $entry
    $line = ('    <{0} Name="{1}" />' -f $el, $name)
    if ($el -eq 'DeviceCapability') { $deviceLines += $line }
    else {
      $capLines += $line
      if ($el -eq 'rescap:Capability') { $needsRescap = $true }
      if ($el -eq 'uap4:Capability') { $needsUap4 = $true }
      # 带前缀的能力元素（除模板已声明的 uap 之外）都需要注入 xmlns 并加入 IgnorableNamespaces
      if ($el -match '^(rescap|uap2|uap3|uap4|uap6|uap7|uap11):Capability$') { $needSet[$Matches[1]] = $true }
    }
  }
  $lines = @($capLines + $deviceLines)
  $neededNs = @()
  foreach ($p in $nsOrder) { if ($needSet.ContainsKey($p)) { $neededNs += $p } }
  return [pscustomobject]@{ Xml = ($lines -join "`r`n"); NeedsRescap = $needsRescap; NeedsUap4 = $needsUap4; NeededNamespaces = @($neededNs) }
}

function Test-NovsManifestCapabilities {
  <#
  .SYNOPSIS
    校验清单文本的 <Capabilities> 与期望能力列表完全一致（数量、名称、元素命名空间）。
    ExpectedNames 为空时要求清单不含 <Capabilities>。
  #>
  param(
    [Parameter(Mandatory = $true)][AllowEmptyString()][string]$ManifestText,
    [Parameter(Mandatory = $true)][string]$Platform,
    [Parameter(Mandatory = $true)][AllowEmptyCollection()][string[]]$ExpectedNames
  )
  [xml]$m = $ManifestText
  $capBlocks = @($m.SelectNodes('//*[local-name()="Capabilities"]'))
  if (@($ExpectedNames).Count -eq 0) {
    if ($capBlocks.Count -gt 0) { throw '未申请任何能力，但清单含 <Capabilities>（不一致）' }
    return
  }
  if ($capBlocks.Count -ne 1) { throw ("清单 <Capabilities> 块数量不符：应为 1，实际 {0}" -f $capBlocks.Count) }
  $nodes = @($capBlocks[0].ChildNodes | Where-Object { $_.NodeType -eq 'Element' })
  # 名称与命名空间逐项核对
  foreach ($name in @($ExpectedNames)) {
    $entry = Get-NovsCapabilityEntry -Name $name
    if (-not $entry) { throw ("期望的能力 '{0}' 不在目录中" -f $name) }
    $el = Get-NovsCapabilityElement -Platform $Platform -Capability $entry
    $wantNs = Get-NovsCapabilityNamespace -Element $el -Platform $Platform
    $hit = @($nodes | Where-Object { ([string]$_.GetAttribute('Name')) -eq $name -and $_.NamespaceURI -eq $wantNs })
    if ($hit.Count -ne 1) {
      throw ("清单能力不符：缺少 <{0} Name=`"{1}`" />（实际能力：{2}）" -f $el, $name, (($nodes | ForEach-Object { $_.get_Name() + '=' + $_.GetAttribute('Name') + '@' + $_.NamespaceURI }) -join ', '))
    }
  }
  # 不允许多余能力
  foreach ($n in $nodes) {
    $nm = [string]$n.GetAttribute('Name')
    if (@($ExpectedNames) -notcontains $nm) {
      throw ("清单含未申请的能力：{0}（元素 {1}）" -f $nm, $n.get_Name())
    }
  }
  # 顺序校验（windows10 schema 顺序模型）：DeviceCapability 必须位于 <Capabilities> 末尾；
  # DeviceCapability 之后再出现其他能力元素会被部署栈以 0xC00CE014 拒绝（实测）。
  # 坑：PowerShell 的 XmlElement 适配器会用 XML 属性 Name 遮蔽节点名（$n.Name 返回能力名），
  # 必须用 $n.get_Name() 取真实元素名（含前缀，如 DeviceCapability / rescap:Capability），
  # 否则下面的顺序校验永远命不中（曾实测误序清单未被拦截）。
  if ($Platform -eq 'win10' -or $Platform -eq 'win81') {
    $seenDevice = $false
    foreach ($n in $nodes) {
      $elName = $n.get_Name()   # 含前缀（如 DeviceCapability / uap:Capability）
      $isDevice = ($n.LocalName -eq 'DeviceCapability')
      if ($isDevice) { $seenDevice = $true }
      elseif ($seenDevice) {
        throw ("能力顺序错误：<DeviceCapability> 必须位于 <Capabilities> 末尾（其后出现了 <{0} Name=`"{1}`" />；官方顺序模型 CapabilityChoice → CustomCapability → DeviceCapability）" -f $elName, ([string]$n.GetAttribute('Name')))
      }
    }
  }
}

function Get-NovsCapabilitiesSummaryLine {
  # 测试指引/日志用的一行摘要
  param(
    [Parameter(Mandatory = $true)][string]$Platform,
    [Parameter(Mandatory = $true)][AllowEmptyCollection()][string[]]$Names
  )
  if (@($Names).Count -eq 0) { return '未声明（应用未申请任何能力/权限；需要时用 GUI“权限管理”面板或 -Capabilities 声明）' }
  $parts = @()
  foreach ($name in @($Names)) {
    $entry = Get-NovsCapabilityEntry -Name $name
    $el = if ($entry) { Get-NovsCapabilityElement -Platform $Platform -Capability $entry } else { 'Capability' }
    $reqText = ''
    if ($entry -and $Platform -eq 'win10') {
      $reqText = '，最低 ' + (Get-NovsCapabilityMinOs -Platform $Platform -Capability $entry)
    }
    $parts += ('{0}（<{1}>{2}）' -f $name, $el, $reqText)
  }
  return ('已声明：' + ($parts -join '、'))
}
