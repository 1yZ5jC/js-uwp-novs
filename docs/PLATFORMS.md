# 平台适配与 WinJS（原 README 第 9 节）

> 2026-12-26 由 README.md 迁出：四平台档案、WinJS 官方框架包、应用能力（权限）管理、
> Win10 最低版本提醒与提升、页面/图标资产约定、"真 8.0 / 8RP 可用"三层保障等完整内容。

## 9. 多平台适配（win10 / win81 / win8 / win8rp）与 WinJS

**平台已参数化，且构建流程统一为一条主线**：
`tools\new-manifest.ps1 -Platform win10|win81|win8|win8rp`（或 GUI 的平台下拉框）按
`tools\platforms.ps1` 生成对应形状的清单；构建统一走 `tools\build-signed.ps1 -Platform <平台>`，
输出目录统一为 `dist\<平台>\`（`NoVS.JSUWP.Demo_<版本>_neutral.appx`、`dev.cer`、`install.ps1`、
`dump-logs.ps1`、`测试指引.txt`；声明 WinJS 依赖时另有 `deps\<官方框架包>.appx`）。Windows 8.0 / Windows 8 Release Preview 不再有独立的构建脚本、
安装脚本或专用交付目录——它们只是 `-Platform` 的两个取值，与 win81 / win10 共用同一套清理残留、
共用页自检、BOM 归一化、清单校验、8.x 兼容性检查、纯 PowerShell `pack.ps1`（classic 手写 ZIP，
不用 makeappx）、signtool 签名（按宿主架构自动选 x64/x86）、包内逐项自检与交付目录生成。
`tools\make-icons.ps1` 生成全平台资源并集，切换平台不缺图；所有脚本解析清单时按根命名空间自适应。

**生成文件末尾的平台标记**：`new-manifest.ps1` 在每个平台生成的 `src\AppxManifest.xml` 末尾
（`</Package>` 之后）写一行 `<!-- NOVS-PLATFORM: <平台> -->`；交付目录里的 `测试指引.txt`
末尾写一行 `# NOVS-PLATFORM: <平台>`。`build-signed.ps1` 在生成清单后、打包签名后都会校验该标记
（`Test-NovsPlatformMarker`），包内自检还会再次确认包内清单带正确标记。带末尾注释的清单已通过
XML 解析、pack / signtool 签名与四平台本机安装激活验证（含 win8rp）；标记只是 XML 注释，不影响
清单语义与部署。

**四平台档案（`tools\platforms.ps1`，单一事实来源）**：

| 项 | win10 | win81 | win8 | win8rp |
| --- | --- | --- | --- | --- |
| 目标系统 | Windows 10 / 11 / Server 2016+ | Windows 8.1（6.3.9600） | Windows 8.0 RTM（6.2.9200） | Windows 8 Release Preview（6.2.8400） |
| 清单根命名空间 | `foundation/windows10` + `uap:` | `appx/2010/manifest` + `m2:`（2013） | `appx/2010/manifest` | `appx/2010/manifest` + `xmlns:build`（`IgnorableNamespaces="build"`） |
| OS 声明 | `<TargetDeviceFamily Name="Windows.Universal" MinVersion="10.0.10240.0" MaxVersionTested="10.0.19045.0" />`（MinVersion 默认 10240，可经 `-MinVersion` / `project.json` 的 `win10MinVersion` / GUI 提升，声明较新能力时构建会提醒；版本号带发行版名称提示；面向较旧 Insider Preview 可启用 `-AllowInsiderDowngrade` 降级开发者选项） | `<Prerequisites>` 6.3.0 / 6.3.0 | `<Prerequisites>` **6.2.1 / 6.2.1** | `<Prerequisites>` **6.2.0 / 6.2.0** |
| Identity | 默认（`Name`/`Publisher`/`Version`） | 默认 | 默认 | 另带 `ProcessorArchitecture="neutral"` |
| Properties | DisplayName / PublisherDisplayName / Logo | 同左 | 同左 | 同左 + `Description` |
| VisualElements | `uap:VisualElements`：`Square150x150Logo` + `Square44x44Logo`，`uap:SplashScreen` | `m2:VisualElements`：`Square150x150Logo` + `Square30x30Logo`，`m2:SplashScreen` | `VisualElements`：`Logo`(150) + `SmallLogo`(30)，`DefaultTile`，`SplashScreen` | 同 win8（2010 版 `VisualElements`：`Logo`/`SmallLogo`/`DefaultTile`/`SplashScreen`） |
| 图标引用 | 44 / 150 / StoreLogo(50) / SplashScreen(620×300) | 150 / 30 / StoreLogo(50) / SplashScreen | 150 / 30 / StoreLogo(50) / SplashScreen | 150 / 30 / StoreLogo(50) / SplashScreen |
| `check-80compat.ps1` | 不强制（代码仍为 ES5 共用） | 强制（IE11 内核静态扫描） | 强制（IE10 内核静态扫描） | 强制（IE10 内核静态扫描） |
| `-UseWinJS` 依赖（应用真的使用 WinJS 时） | **不支持**（UWP 没有 WinJS 运行库，传 `-UseWinJS` 会明确报错） | `Microsoft.WinJS.2.0`（`1.0.9600.17018`） | `Microsoft.WinJS.1.0`（`1.0.9200.20789`） | `Microsoft.WinJS.1.0.RC`（**`1.0.8377.0`**） |
| 构建产物目录 | `dist\win10\` | `dist\win81\` | `dist\win8\` | `dist\win8rp\` |

**WinJS 官方框架包（`tools\platforms.ps1` 的 `WinJSPackage` + `tools\WinJS\`，单一事实来源）**：

| 平台 | `PackageDependency Name` | MinVersion（= 官方包 Version） | 随仓库官方包 `tools\WinJS\` | SHA256 |
| --- | --- | --- | --- | --- |
| win8 | `Microsoft.WinJS.1.0` | `1.0.9200.20789` | `Microsoft.WinJS.1.0_1.0.9200.20789_neutral__8wekyb3d8bbwe.appx` | `3A8E241DF7A176814262CC255B3A5336176969CEF08AD2C2726815AB6F4CF08F` |
| win81 | `Microsoft.WinJS.2.0` | `1.0.9600.17018` | `Microsoft.WinJS.2.0_1.0.9600.17018_neutral__8wekyb3d8bbwe.appx` | `550AE3BD8714F8237DC09AEDCED93E05EEF93EBBB096049BAB8CCEED060107D2` |
| win8rp | `Microsoft.WinJS.1.0.RC` | `1.0.8377.0` | `Microsoft.WinJS.1.0.RC_1.0.8377.0_neutral__8wekyb3d8bbwe.appx` | `C0B7784F459BE8F0F717691415F604FBFA28E34867BF3C92564CE2F113045C81` |
| win10 | **不适用** | — | — | —（UWP 没有 WinJS 运行库） |

* 三个官方包均为 Microsoft 签名、`neutral` 架构、清单 `Framework=true`；清单发布者为
  `CN=Microsoft Corporation, O=Microsoft Corporation, L=Redmond, S=Washington, C=US`。
* **Windows 10/11 UWP 没有 WinJS 运行库**：WinJS 1.0 / 2.0 官方框架包是 Windows 8 / 8.1 商店应用
  时代的框架，UWP 不存在对应的框架包，UWP 清单声明 `Microsoft.WinJS` 依赖既无意义也会被
  构建工具链拒绝。UWP 应用若确实要用 WinJS，请把 WinJS JS 库（如 WinJS 4.x 开源版）随应用
  本地打包并用相对路径引用——这不是框架依赖，不走 `deps\`。
* 默认 `tools\project.json` 为 `platform=win10`、`version=1.2.9.0`、`useWinJS=false`：本演示应用不使用 WinJS，
  因此默认清单不声明依赖、交付目录不含 `deps\`。

四平台共用唯一页面 `src\default.html`（1.2.4.0 起合并原 Win8.0 专用页，不再有专用页）：
外链 `css/default.css` + `js/devconsole.js` + `js/main.js`，两个 `<script src>` 位于 `</body>` 前，
无内联 `<script>`/内联事件。演进史：① 1.2.0.0 外链 `default.html` 把脚本放 `<head>`，真 8.0 机器
“可安装、页面能打开，但 JavaScript 不运行”（用户实测）；② 1.2.1.0/1.2.2.0 把 CSS/JS 全部内联进
生成的 `default-win8.html`，本机实测正常；③ 1.2.3.0 把 JS 拆出放 `</body>` 前（CSS 仍内联），
本机实测正常；④ **1.2.4.0 起合并回 `default.html`**，Win8/8RP/8.1/10 全部共用同一页，
`new-manifest.ps1` 四个平台模板的 `StartPage` 都是 `default.html`，统一构建脚本清理旧
`default-win8.html` 并在包内自检确认旧页不存在、共用页无内联脚本。

**关于 win8 模板的说明（含三次重要修正）**：最初的 win8 模板写了 `OSMinVersion 6.2.0`——
但 `6.2.0` 不是 Win8 RTM 的版本号（Win8 RTM 的正确声明是 **6.2.1**，来自本机安装的
真实 WinJS 1.0 应用 `RECRUITCO.LTD.n..netforNEC` 的清单）。曾试过 `6.2.1 + OSMaxVersionTested 6.3.0`
在本机现代内核算“注册并激活成功”，但**真 8.0 机器部署该包会报 `0x80073CF9/0x8007000D` 失败**
（用户实测）——所以 win8 模板已改回纯 8.0 声明 **6.2.1/6.2.1**。**本机（Server 2022）可直接安装
并激活纯 6.2.1/6.2.1 的 win8 包**（1.2.1.0 起多次实测，打包版与 loose register 均可）：宿主进入
Windows 8 兼容模式，运行时 UA 为 `Mozilla/5.0 (compatible; MSIE 10.0; Windows NT 6.2; Trident/6.0;
MSAppHost/1.0)`。**8.0 验证直接装 win8 包**（`dist\win8\...appx`，最新截图
`dist\screenshot-win8-1.2.9.0-default.png`、`dist\screenshot-win8rp-1.2.9.0-default.png` 等；
1.2.9.0 四平台默认与 `-UseWinJS` 安装启动实测见 #30，1.2.8.0 见 #29）；真 8.0 RTM 机器
仍做最终确认（真 8.0 上的结果待用户回传）。

**Win8 Release Preview（win8rp）清单依据**：对照桌面 Win8 Release Preview 范例目录
（`7f1bce75-9b93-40d6-9f00-cab9ab992ad6`）中的 `ATTServicesInc.ATTCommunicationManager_2.0.2.42`
包：其构建 OS 为 `6.2.8400.0 (winmain_win8rc.120518-1423)`，清单使用
`xmlns="http://schemas.microsoft.com/appx/2010/manifest"` +
`xmlns:build="http://schemas.microsoft.com/developer/appx/2012/build" IgnorableNamespaces="build"`，
`Identity` 带 `ProcessorArchitecture="neutral"`，`Properties` 含 `Description`，
`<Prerequisites>` 为 **6.2.0 / 6.2.0**（区别于 win8 RTM 的 6.2.1 / 6.2.1），2010 版
`VisualElements`（`Logo`/`SmallLogo`/`DefaultTile`/`SplashScreen`），`Resources` 为
`<Resource Language="en-us" />`；范例的框架依赖为 `Microsoft.WinJS.1.0.RC` `1.0.8377.0`。
本工具链 win8rp 模板逐项对照该范例：`new-manifest.ps1 -Platform win8rp` 生成上述 2010 + build
清单（6.2.0/6.2.0、`ProcessorArchitecture="neutral"`、`Properties/Description`、无 PRI），
`-UseWinJS` 时声明 `Microsoft.WinJS.1.0.RC` `1.0.8377.0`。范例包内另有 `resources.pri`、
`StoreManifest.xml`、winmd/dll 及 WinJS RC 框架包；本演示应用不使用 WinJS、无 `ms-resource:`，
按本工具链约定不带 PRI（与 win8 相同）。本机（Server 2022）已用
`dist\win8rp\NoVS.JSUWP.Demo_1.2.9.0_neutral.appx`（默认无依赖）与 1.2.9.0 `-UseWinJS`
变体（`Microsoft.WinJS.1.0.RC` `1.0.8377.0`）安装启动成功：宿主按 6.2 兼容模式运行，
UA 与 win8 相同（`MSIE 10.0; Windows NT 6.2; Trident/6.0; MSAppHost/1.0`），页面地址
`ms-appx:///novs.jsuwp.demo/default.html`，boot-log 写入就绪行（WinJS 变体加载框架成功）；
**真 Win8RP（6.2.8400）机器不在本环境，最终部署/运行结果待真机确认**（若真机因无 PRI
或 RC 框架差异拒装，按反馈再调整）。

**WinJS 的真实用法与官方框架包交付方案（1.2.9.0 起；按"UWP 没有 WinJS 运行库"修正）**：
真实 8.x 应用**不内置** WinJS 库，而是两步——① 清单声明框架包依赖：`<Dependencies><PackageDependency Name="Microsoft.WinJS.1.0" MinVersion="1.0.9200.20789" /></Dependencies>`
（win81 用 `Microsoft.WinJS.2.0` `1.0.9600.17018`；win8rp 用
`Microsoft.WinJS.1.0.RC` `1.0.8377.0`；**win10/UWP 不适用——没有 WinJS 运行库，不能声明**）；
② 页面里用**框架引用**（`//包名/...` 经包图解析到框架包）：
`<script src="//Microsoft.WinJS.1.0/js/base.js"></script>`（win81 为 `//Microsoft.WinJS.2.0/...`，
win8rp 为 `//Microsoft.WinJS.1.0.RC/...`）。工具链按如下方式支持，全部以 `tools\platforms.ps1` 的
`WinJSPackage`（含 `SupportsWinJS` 开关）为单一事实来源：

* **`tools\WinJS\` 固定携带官方框架包**（上表三枚，文件名与 SHA256 登记在平台档案；
  `$WinJSOfficialPublisher` 统一定义发布者）。不联网抓取、不接受改名/重签/替换版本。
  win10 平台档案**不含** `WinJSPackage`（`SupportsWinJS=false`）。
* **`tools\get-winjs.ps1 [-Platform win81|win8|win8rp] [-Install]`**：逐平台用
  `Test-NovsWinJSPackage` 校验——文件存在、SHA256 与档案一致、包清单 Identity 的
  Name/Version/Arch=neutral/Publisher、`Properties/Framework=true`、`AppxSignature.p7x` 存在、
  （系统支持时）Authenticode 有效且签名者为 Microsoft；并显示本机已安装版本是否满足。
  `-Install` 对缺失/过旧项执行 `Add-AppxPackage -Path` 安装（本机 loose 开发前可用）。
  不传 `-Platform` 时只校验支持 WinJS 的平台（win81/win8/win8rp）；传 `-Platform win10` 会
  明确报错（UWP 没有 WinJS 运行库）。
  SHA256 用纯 .NET 实现（不依赖 PS4+ 的 `Get-FileHash`），Authenticode 先试 `-LiteralPath`，失败回退 `-FilePath`，
  兼容 Windows 8 自带 PowerShell 3.0。
* **`tools\build-signed.ps1 -Platform <平台> -UseWinJS [-Version x.y.z.w]`（仅 win81/win8/win8rp）**：
  启用时先校验对应官方包（失败即停），`new-manifest.ps1` 生成含 `PackageDependency` 的清单
  （`MinVersion` 必须等于官方包版本），打包后把官方包复制到 `dist\<平台>\deps\` 并复核 SHA256。
  未启用时清单不含 `PackageDependency`、原有 `deps\` 会被删除。`-UseWinJS` 会把 `project.json`
  的 `useWinJS` 写为 `true`，`-UseWinJS:$false` 写为 `false`；不传则沿用 `project.json` 现有值。
  **win10 + `-UseWinJS`（或 `useWinJS=true`）会在写 project.json 之前明确报错**，并提示传
  `-UseWinJS:$false` 归位或把 WinJS JS 库随应用本地打包。
* **`tools\install.ps1`（随交付目录分发，PS3 兼容）**：读取 appx 内 `AppxManifest.xml` 的
  `PackageDependency`；用 `Get-AppxPackage` 检查本机已装版本，已满足则跳过，未安装或过旧时在
  脚本旁 `deps\`（`-DepsDir` 可覆盖）及 appx 所在目录的 `deps\` 中查找同名且版本 >= `MinVersion`
  的官方 `.appx`，先用 `Add-AppxPackage -Path` 安装并验证满足，再卸载同名旧包、安装应用；
  找不到匹配官方包时直接报错并提示整目录拷贝。清单没有 `PackageDependency` 时打印
  `本应用清单未声明框架依赖（无 PackageDependency），跳过 WinJS 框架包检查。`
* **本机 loose 开发与 `sign.ps1 -Install`**：`register.ps1` 与 `sign.ps1 -Install` 也会读取清单依赖，
  缺失/过旧时从 `tools\WinJS\`（`sign.ps1` 优先包旁 `deps\`，再 `tools\WinJS\`）自动安装官方包。
* **旧“提取框架包到 `src\WinJS` 内置拷贝”方案已废弃（8.x）**：`src\WinJS` 不再随源码提交；
  若 `default.html` 仍引用 `/WinJS/...`，`build-signed.ps1` 会报错要求改用框架引用；
  页面无该引用时旧的 `src\WinJS` 会被清理；包内自检禁止出现 `WinJS/js/base.js`。
  若页面引用 `//Microsoft.WinJS.*` 但 `useWinJS=false`，构建给出警告——8.x 平台提示启用
  `-UseWinJS`，win10 平台提示 UWP 没有 WinJS 运行库、应随应用本地打包 JS 库。
* **真实边界**：应用不用 WinJS 时不应勾选/传 `-UseWinJS`；一旦声明依赖，目标机必须已有满足版本的框架包，
  或交付目录同时携带 `deps\` 并由 `install.ps1` 安装。真 8.0 RTM / 真 Win8RP 上的框架包安装与加载结果仍需真机确认。
  **UWP（win10）的 WinJS 用法只有一种：随应用本地打包 WinJS JS 库**（如 WinJS 4.x 开源版），
  清单不声明任何 WinJS 依赖。

**应用能力（权限）管理（2026-12-24 起）**：三代系统的商店应用能力（Capability）声明已参数化，
目录、生成与自检全部以 `tools\capabilities.ps1` 为单一事实来源：

* **能力目录（56 项，2026-12-24 扩充，依据官方 element-uap/2/3/4/6/7/11-capability、element-f-capability、
  element-f-devicecapability、element-rescap-capability 核准）**：按分类组织——基础能力
  （internetClient / internetClientServer / privateNetworkClientServer + Win10 的 allJoyn /
  codeGeneration）、文件与媒体库（musicLibrary / picturesLibrary / videosLibrary / removableStorage /
  documentsLibrary / objects3D）、设备（webcam / microphone / location / proximity / bluetooth.\* /
  humanInterfaceDevice / pointOfService / usb / wiFiControl / serialcommunication / activity / lowLevel /
  gazeInput）、通信与账户（contacts / appointments / chat / phoneCall / userAccountInformation /
  blockedChatMessages / voipCall / sharedUserCertificates / enterpriseAuthentication）、
  **Win10 新式能力元素（uap2 / uap3 / uap4 / uap6 / uap7 / uap11，新增）**：phoneCallHistoryPublic、spatialPerception、
  backgroundMediaPlayback、userNotificationListener、remoteSystem、offlineMapsManagement、userDataTasks、
  graphicsCapture、globalMediaControl、graphicsCaptureProgrammatic、graphicsCaptureWithoutBorder（uap11，最低 10.0.19645.0）、
  **受限/隐藏（Windows 10 rescap）**：`email`（受限能力，不是 uap 枚举值）、`broadFileSystemAccess`
  （**全部文件读取**，安装后需在“设置→隐私→文件系统”手动开启）、runFullTrust、confirmAppClose、
  appDiagnostics（官方名，原目录误写为 diagnosticAccess）、packageQuery、packageManagement、
  appCaptureServices、appCaptureSettings、unvirtualizedResources、devicePortalProvider。每项带中文名与
  限制说明（商店审核 / 系统设置开关 / 弃用标记）。
* **元素与命名空间按平台代次自动选择**（依据官方 schema + 本机部署栈全量实测核准，2026-12-24）：
  - win10：基础能力（网络 3 项 + allJoyn / codeGeneration）= 无前缀 `<Capability>`；文件库/通信账户 =
    `<uap:Capability>`（含 objects3D、voipCall）；设备 = `<DeviceCapability>`；受限/隐藏（含 email）=
    `<rescap:Capability>`；新式能力按官方元素：`uap2:Capability`（phoneCallHistoryPublic / spatialPerception）、
    `uap3:Capability`（backgroundMediaPlayback / userNotificationListener / remoteSystem）、
    `uap4:Capability`（offlineMapsManagement / userDataTasks）、`uap6:Capability`（graphicsCapture）、
    `uap7:Capability`（globalMediaControl）、`uap11:Capability`（graphicsCaptureProgrammatic / graphicsCaptureWithoutBorder，
    最低 10.0.19645.0）。**带前缀的元素自动注入对应 `xmlns:uapN`（或 `xmlns:rescap`）并加入 `IgnorableNamespaces`**
    （如 `"uap2 uap3 uap4 uap6 uap7 uap11 rescap"`）。
    **坑**：`<uap:Capability Name="email" />` 会被部署栈以 `0xC00CE169`（不在 uap 枚举）拒绝，
    必须写成 `<rescap:Capability>`；
  - win81：基础网络/库/通信账户（除下项）= `<Capability>`；设备 + **8.1 新增的 contacts /
    appointments** = `<DeviceCapability>`（本机部署栈全量实测：写成 `<Capability>` 报
    `0xC00CE169`，写 `<m2:Capability>` 报 `0xC00CE014`，写空 `<m2:DeviceCapability>` 报
    `0xC00CE011`；只有无前缀 `<DeviceCapability>` 通过安装）；
  - win8 / win8rp（Windows 8 包 schema）：`<Capability>` 枚举共 10 项（基础网络 3 + 库 4 +
    removableStorage + enterpriseAuthentication + sharedUserCertificates），设备能力一律
    `<DeviceCapability>`（官方示例 `<DeviceCapability Name="webcam"/>`）；
    contacts / appointments 为 8.1 新增，8.0 不可用。
* **块内顺序（重要，实测踩坑）**：windows10 schema 的 `<Capabilities>` 是**顺序模型**
  （CapabilityChoice → CustomCapabilityChoice → DeviceCapability）——`<DeviceCapability>` 必须
  位于块内**最后**；把设备能力放在 rescap/uap 之前会被部署栈以 **0xC00CE014**（内容模型意外元素）
  拒绝。生成器自动把设备能力排到最后，`Test-NovsManifestCapabilities` 在生成后与包内各校验一次顺序。
* **入口**：GUI 主窗口“权限管理”按钮（二级面板，按当前平台过滤目录、分组勾选、中文说明、
  受限项高亮，保存写入 `project.json` 的 `capabilities.<平台>`）；CLI `new-manifest.ps1 -Capabilities <名,名…>`
  与 `build-signed.ps1 -Capabilities <名,名…>`（传参覆盖 project.json，不传则读 project.json；
  per-platform 字典互不影响）。未知能力报错；不适用于目标平台的能力报错（如 win8 上用
  broadFileSystemAccess）。
* **不可用能力置灰（2026-12-24 新增，醒目化）**：权限管理面板按当前 `MinVersion` 把能力要求高于当前值的能力禁用灰显，
  并在文字后直接标注 **⛔ 当前不可用（需 ≥ x）**（如 `backgroundMediaPlayback — 后台媒体播放   ⛔ 当前不可用（需 ≥ 10.0.14393.0）`），
  ToolTip 说明解锁方式；窗口顶部有汇总条 **“当前 MinVersion=…：可用 N 项 / ⛔ 不可用 M 项”**（黄字）；
  已保存/已勾选但版本不足的项保留可点（标 `⚠ 已选 · 需 ≥ x`，允许取消勾选）；勾选新能力后点“提升最低版本”
  或提高主界面 MinVersion 即解锁；启用“Insider Preview 开发（解锁新版本功能集）”则全部解锁（标 `🔓 已解锁 · 需 ≥ x`，不再置灰）。
* **Windows 10 最低版本（`TargetDeviceFamily MinVersion`）提醒与提升（2026-12-24 新增）**：
  - 权限声明受清单最低 Windows 10 版本约束。清单固定写 `MinVersion` 与
    `MaxVersionTested="10.0.19045.0"`；默认 `MinVersion=10.0.10240.0`，声明较新元素/能力时
    低于要求版本的设备会安装失败或拒绝授权（如 `confirmAppClose` 在 1703 之前报“无法授权
    此应用请求的功能”）。
  - 元素基线（write 进 `tools\capabilities.ps1` 并自动用于分析）：无前缀
    `<Capability>` / `<DeviceCapability>` = 10240；**`<uap:Capability>` = 10240（1507）**（2026-12-24 复核：
    官方 element 页写 1511，但 What's different 页把 uap 命名空间列为 10240 新增、1507 时代真实清单已用
    uap:Capability；按 1507 支持计）；`<uap2:Capability>` = 10586（1511）；**`<rescap:Capability>` = 10240（1507）**
    （命名空间/XSD 自 1507 起即有；只有 1507 时代的权限名可用——后期新增名按条目 MinOs 覆盖，如
    broadFileSystemAccess 17134、runFullTrust 14393、confirmAppClose/appDiagnostics/appCaptureServices/
    devicePortalProvider 15063、unvirtualizedResources 18362；email / appCaptureSettings / packageQuery /
    packageManagement 属 1507 可用）；`<uap3:Capability>` = 14393（1607）；
    `<uap4:Capability>` = 15063（1703）；`<uap6:Capability>` = 17134（1803）；
    `<uap7:Capability>` = 17763（1809）。单项覆盖：`gazeInput` 17134、`broadFileSystemAccess`
    17134、`runFullTrust` 14393、`confirmAppClose` 15063、`appDiagnostics` 15063、
    `appCaptureServices` 15063、`devicePortalProvider` 15063、`userDataTasks`（uap4）15063、
    `unvirtualizedResources` 18362。
  - **只提醒、不静默自动提升**：`new-manifest.ps1` 与 `build-signed.ps1` 在所选能力要求高于
    当前 `MinVersion` 时输出 `WARNING`（列出涉及能力/元素/最低版本、风险说明与三种提升途径）；
    GUI 主窗口显示当前 `MinVersion` 输入框与右侧对照提示，权限管理窗口底部显示实时最低版本
    提示与“提升最低版本”按钮（勾选变化实时刷新，按钮仅在不足时可用）。测试指引新增
    “最低系统版本”行与最低版本提醒占位符。
  - **提升途径**：CLI `new-manifest.ps1 -Platform win10 -MinVersion 10.0.15063.0` /
    `build-signed.ps1 -Platform win10 -MinVersion 10.0.15063.0`（`build-signed.ps1` 同时把该值
    写入 `project.json` 的 `win10MinVersion`；`new-manifest.ps1` 的 `-MinVersion` 只作用于本次
    清单、不回写配置）；配置项 `tools\project.json` 的 `"win10MinVersion": "10.0.15063.0"`
    （`new-manifest.ps1` / `build-signed.ps1` 都读取，优先级：`-MinVersion` > `win10MinVersion` >
    默认 10240）；GUI 主窗口“Win10 最低版本”输入框（仅 win10 可编辑，切 8.x 禁用并保留配置）
    或权限管理窗口“提升最低版本”按钮（写入所需版本并保存当前勾选能力）。非 win10 平台传
    `-MinVersion` 会明确报错；`-NoMinVersionWarning`（`new-manifest.ps1`）仅供内部避免重复提醒。
* **版本提示（CUI + GUI，2026-12-24 新增）**：
  - 版本号 ↔ 发行版对照表（`Get-NovsWin10ReleaseTable` / `Get-NovsWin10VersionLabel`，单一来源在
    `tools\capabilities.ps1`）：10240=1507、10586=1511、14393=1607、15063=1703、16299=1709、17134=1803、
    17763=1809、18362=1903、18363=1909、19041=2004、19042=20H2、19043=21H1、19044=21H2、19045=22H2；另有 Windows 11 大版本 22000=21H2、22621=22H2、22631=23H2、26100=24H2（默认不能当 MinVersion，启用 Insider Preview 开发后可设、上限 26100）；
    `< 10240` 标记为“旧版 Insider Preview 构建（仅开发测试）”，未知值显示“自定义/预览构建”。
  - CUI：`new-manifest.ps1` / `build-signed.ps1` 的最低版本行、提醒与测试指引均带发行版名称
    （如 `10.0.17134.0（Windows 10 版本 1803（2018 年 4 月更新））`）；`build-signed.ps1` 额外打印
    “版本提示：本机 OS 10.0.20348.0 … ≥ MinVersion（本机满足安装前提）/ < MinVersion（会被拒绝）”。
    `tools\win10-versions.ps1` 是纯只读的 CUI 版本对照命令：默认打印本机 OS、当前配置、发行版↔版本表、
    56 项能力的最低版本要求表；`-Capability confirmAppClose,gazeInput` 只看指定能力；
    `-Json` 输出结构化数据（CI/脚本可用）。
  - GUI：主界面“Win10 最低版本”右侧提示（含发行版名）+ 新增“Win10/11 版本对照”按钮（把版本表、
    本机 OS、当前 MinVersion 写进日志面板）；权限管理窗口底部提示同样带发行版名；能力勾选项的 ToolTip
    给出该能力的元素/最低版本/发行版；主界面复选框旁有降级选项短提示。
* **Insider Preview 开发——解锁新版本功能集（`-AllowInsiderDowngrade` / `win10InsiderDowngrade`，2026-12-24 新增）**：
  面向 Insider Preview 开发：既能在**不改版本**的情况下把因 MinVersion 不足而置灰的能力直接解锁（可勾选，
  仅提醒），也能把目标版本**上移一个大版本**、解锁新大版本的能力集。
  - 开启方式：CUI `new-manifest.ps1 -AllowInsiderDowngrade` / `build-signed.ps1 -AllowInsiderDowngrade`
    （`build-signed.ps1` 同时写入 `project.json` 的 `"win10InsiderDowngrade": true`，之后不传也生效；
    `-AllowInsiderDowngrade:$false` 可关闭并写回 false）；配置项 `tools\project.json` 的
    `"win10InsiderDowngrade": true`；GUI 主窗口复选框“Insider Preview 开发（解锁新版本功能集）”
    （仅 win10 可勾选，`Sync-FromUi` 会把它写入 project.json）。
  - 行为：① **解锁能力**：权限管理面板不再按 MinVersion 置灰，全部能力可勾选（ToolTip 仍标注所需版本；
    所选能力要求高于当前 MinVersion 时输出 **Insider Preview 开发提醒**，不再要求提升）；② **版本上限**：
    `Resolve-NovsWin10MinVersion` 下限从 10240 放宽到 **10.0.9841.0**（最早 Technical Preview），
    上限从 19045 放宽到 **10.0.26100.0**（Windows 11 24H2）；未启用时传 <10240 或 >19045 都会报错并提示该选项；
    ③ **新大版本能力**：新增 uap11 的 `graphicsCaptureProgrammatic` / `graphicsCaptureWithoutBorder`
    （最低 10.0.19645.0，预览构建）；Insider 开启后可选可声明；④ **MaxVersionTested**：默认仍 19045，
    Insider 模式且 MinVersion > 19045 时随 MinVersion 抬高（如 22000 → MaxVersionTested 22000），
    由 `new-manifest.ps1` 的 `__WIN10_MAXVERSION__` 写入并自检；⑤ 测试指引/警告/GUI 提示同步为 Insider Preview 开发文案。
    仅开发测试用：正式发布前请取消勾选并提升到所需版本。
  - 边界：22000+ 的包需要真正的 Windows 11 才能安装（本机 Server 2022 20348 实测被拒 0x80073CFD，属预期）；
    19645 等预览构建的 MinVersion 可设，但本机 20348 安装成功不代表旧版 Insider 真机可用；按官方文档规则实现。
  - **GUI 其它修复（2026-12-24）**：① 日志终端不再“固定左下角”——只有本 tick 有新增日志且追加前停在底部时才自动
    `ScrollToEnd`，空闲时不再每 250ms 拉回底部，用户上翻看历史不会被强制复位；② 不可用能力按当前 MinVersion 置灰
    （见上）；③ 主界面复选框/提示文案改为“Insider Preview 开发（解锁新版本功能集）”。
    ④ 版本对照里 **22000+ 归为 Windows 11**：`win10-versions.ps1` 的 Release 列按 Family 输出“Windows 11 21H2…”；
    GUI 对照与版本标签输出“Windows 11 版本 21H2（初始版本）…”，表头改“Windows 10 / Windows 11”，按钮改名“Win10/11 版本对照”。
    ⑤ “② 生成图标”改为弹出**来源选择窗口**：① 由本程序生成默认图标 ② 用我自己的图片（浏览选一张 PNG/JPG/BMP →
    居中裁方形并缩放生成全部尺寸；启动屏 620×300 居中适配、背景色 #1f2430）。CUI 对应 `make-icons.ps1 -SourceImage <图>` /
    `-SourceDir <同名图片目录>`（缺的用程序生成兜底）；`-Background` 可改启动屏底色。
    ⑥ **修复“第二次点击弹窗按钮卡死”**（2026-12-24）：`Application.Current.ShutdownMode = OnExplicitShutdown`——
    WPF 默认 `OnLastWindowClosed` 在第一个模态对话框关闭时把 Application 关闭（主窗口未计入 `Application.Windows`），
    导致第二次 `ShowDialog` 立即返回、主窗口被禁用而没有任何窗口 → 看起来卡死。修复后权限管理/生成图标窗口可反复打开。
* **实测（2026-12-24，本机 Server 2022）**：win10 包声明 internetClient + musicLibrary +
  webcam + **broadFileSystemAccess**（rescap 隐藏能力）→ 构建签名后 `dist\win10\install.ps1`
  安装成功（Status=Ok、SignatureKind=Developer）并启动存活；win8 包声明 internetClient +
  documentsLibrary + webcam（`<DeviceCapability>`）→ 6.2 兼容栈安装成功（印证官方 8.0 schema
  方向）。误序（DeviceCapability 在 rescap 前）实测被 0xC00CE014 拒绝并已由生成器根除。
  **全量压力测试**：修复后 win10 全部 42 项（含 rescap email）、win81 全部 19 项、win8 / win8rp
  全部 14 项均构建签名并安装成功（Status=Ok、SignatureKind=Developer）；修复前暴露并根除了
  win10 `email` 与 win81 `contacts`/`appointments` 两处元素映射错误。
  **2026-12-24 扩充后复测**：win10 能力目录扩到 **54 项**（新增 uap2–uap7 元素与 allJoyn / codeGeneration /
  objects3D / voipCall 共 12 项，自动注入 xmlns:uap2/uap3/uap4/uap6/uap7 + IgnorableNamespaces）——
  54 项全量构建、安装成功（Get-AppxPackageManifest 计数 54、Status=Ok）；13 项新能力单独构建/安装并
  启动存活（WWAHost）。`-AllowInsiderDowngrade -MinVersion 10.0.10166.0 -Capabilities
  backgroundMediaPlayback,graphicsCapture` 构建成功 → project.json 写入 `win10InsiderDowngrade=true`、
  测试指引带降级提醒 → 本机安装成功；未启用降级时 `-MinVersion 10.0.10166.0` 被明确拒绝并提示该选项；
  低于 9841 下限被拒绝；`win10-versions.ps1`（表格/筛选/`-Json`）与 GUI 自检（54 项、版本标签、
  降级复选框/版本对照按钮）均通过。最终恢复默认配置（platform=win10、无能力、MinVersion 10240、
  无降级开关）重建四平台并安装 win10 默认包启动存活。
  **2026-12-24 再扩充（Insider 解锁 + 置灰 + 56 项）**：能力目录 56 项（+uap11 两项）；默认 MinVersion=10240 时权限管理面板
  置灰 19 项 / 可用 37 项（uap:Capability 与 rescap:Capability 均按 1507 基线后；见 §14/§15）；启用 Insider（project.json win10InsiderDowngrade=true）后置灰 0 项（全部解锁）；
  `-MinVersion 10.0.19645 -AllowInsiderDowngrade -Capabilities graphicsCaptureProgrammatic,graphicsCaptureWithoutBorder`
  → 构建成功，清单含 xmlns:uap11 + IgnorableNamespaces="uap11"、Min/MaxVersionTested=19645 → 本机安装成功（caps=2）；
  `-MinVersion 10.0.22000 -AllowInsiderDowngrade` → 构建成功（Min/MaxVersionTested=22000、Windows 11 21H2），
  本机 20348 安装被拒 0x80073CFD（低于 MinVersion，属预期，需真 Windows 11）；
  `-MinVersion 10.0.10240 -Capabilities graphicsCaptureProgrammatic`（Insider 开启，不改版本）→ 构建成功并给出
  Insider 开发提醒 → 本机安装成功（caps=1、Min=10240/Max=19045，验证“只解锁能力不改版本”）；
  未启用 insider 时 MinVersion 22000 被拒并提示该选项；27000（>26100）被拒；`win10-versions.ps1 -Json` 报 56 项 / 18 个发行版；
  GUI 自检在 Insider 开/关两种状态下分别输出置灰 0 / 19 项（rescap 也按 10240 后）。收尾恢复默认状态并重建四平台、安装 win10 默认包（caps=0、10240/19045）。

**“真 8.0 / 8RP 可用”的三层保障（宿主架构事实，含 1.2.8.0 / 1.2.9.0 实测）**：本机系统里只有现代
`wwahost.exe`（10.0.20348.1）一个宿主二进制，但加载 6.2.x 清单时会**进入 Windows 8 兼容模式**：
win8 / win8rp 包实测安装、启动成功，运行时 UA 为 `MSIE 10.0; Windows NT 6.2; Trident/6.0;
MSAppHost/1.0`，窗口宽度低于 1024 时宿主按 320px snapped 视图显示（`-ms-view-state: snapped`
单栏规则生效）。因此 **8.0 / 8RP 目标直接在本机装对应包实测**，不必再拿 win81 包代测；但宿主
二进制不是 8.0/RP 的 IE10，真机仍是最终确认。验证分三层：

① 静态扫描 `tools\check-80compat.ps1`（拦住 IE10/IE11 内核跑不了的语法/API；统一构建对
   win81 / win8 / win8rp 自动执行，打包前把关）；
② **全平台统一打包入口 `tools\build-signed.ps1 -Platform <平台>`**（单命令完成：回写 project.json 的 platform/version（传 `-UseWinJS` / `-UseWinJS:$false` 时写 useWinJS）→
   启用 WinJS 时先校验对应官方包 → 清理残留 PRI/priconfig/旧 Win8 专用页/旧 `src\WinJS` 内置拷贝 → 共用页自检 → `new-manifest.ps1` 生成带末尾平台标记的清单 →
   全部 js/html/css 补 UTF-8 BOM → 清单校验（命名空间/Prerequisites/平台标记/版本/StartPage/资源/WinJS 依赖与 `Publisher`）→
   8.x 兼容性检查 → 纯 PowerShell `pack.ps1 -ZipStyle classic`（手写 ZIP，不用 makeappx）→
   signtool 签名（x64/x86 按宿主架构自动选）→ 包内逐项自检（清单/平台标记/版本/关键文件/BOM/无 PRI/外链页/
   禁止内置 `WinJS/js/base.js`/WinJS 依赖一致）→ 生成 `dist\<平台>\`：最新 appx、`dev.cer`、`install.ps1`、`dump-logs.ps1`、
   带末尾平台标记的 `测试指引.txt`，声明 WinJS 依赖时同步 `deps\<官方包>.appx`（否则清理 `deps\`），清理该目录旧 `.appx` 与遗留旧脚本/旧指引）。
   * 注意：**不打 resources.pri**——8.0 接受无 PRI 包（1.0.0.0 实测注册成功，1.2.8.0 / 1.2.9.0 四平台签名包
     实测安装成功），而 makepri 28000 生成的 10.0 版 PRI 会被 8.0 拒绝（`0x80073B1F 未找到 ResourceMap`，
     实测；`/pv 8.0`/`8.1` 也不被支持）；真 Win8RP 上无 PRI 是否可行尚未在 6.2.8400 真机验证。
   * 应用内控制台（devconsole）两个已知问题（回车求值误触“清空”按钮、`console.log` 行与相邻行文字
     重叠）**已在 1.2.6.0 修复并复测**；1.2.7.0 修复“写条日志”轮换并新增顶栏“控制台”按钮；
     根因/修复/验证见 `KNOWN-ISSUES.md`。
   * GUI/命令行不要并行构建：它们共用 `project.json` 与 `src\AppxManifest.xml`，后写的覆盖前者。
③ 验证：本机直接装 `dist\<平台>\*.appx` 实测（`dist\<平台>\install.ps1` 也可直接在本机跑）；
   真机把对应的 `dist\<平台>\` 整个目录拷过去，管理员运行 `install.ps1` 做最终确认
   （`tools\deploy-remote.ps1 -ComputerName <目标机> -Platform <平台>` 另提供 WinRM 远程打包→拷贝→安装→启动，
   该脚本未在本环境实测——本机无 8.0/8RP 真机）。
④ 启动诊断（“装上但打不开/崩溃/JS 不运行”时）：应用内置 **boot log** 黑匣子
   （`LocalState\boot-log.txt`，devconsole 就绪时写一行；右下角应用内控制台显示 console.* /
   未捕获异常 / Promise 拒绝 / 表达式求值）；`dist\<平台>\dump-logs.ps1` 一键导出
   TWinUI/AppModel/Application 全部相关事件 + boot-log 到桌面 `novs-diag.txt`；
   `dist\<平台>\install.ps1` 安装失败时自动打印部署日志，且均为通用脚本（兼容 Win8 自带
   PowerShell 3.0）。

平台差异与运行注意：

| 项 | Win10 / 11 / Server | Windows 8.1 | Windows 8.0 / 8 Release Preview |
| --- | --- | --- | --- |
| 清单形状 | foundation/windows10 + uap | appx/2010 + m2（2013） | appx/2010（win8rp 另带 build 命名空间） |
| loose register 语法 | `Add-AppxPackage -Path <清单> -Register` | `Add-AppxPackage -Register <清单>`（旧式，路径即参数值） | 同 8.1 |
| 开发凭据 | 开发者模式开关（注册表即可） | **开发者许可证**：`Show-WindowsDeveloperLicenseRegistration` 注册（免费微软账户，约 30 天续期），`Get-WindowsDeveloperLicense` 验证 | 同 8.1（install.ps1 会自动检查许可证） |
| 签名证书 | `New-SelfSignedCertificate -Type Custom -TextExtension ...` | 参数集更老：退回 `-Type CodeSigningCert` | 同 8.1 |
| 渲染引擎 | Trident 系 | IE11 | IE10（ES5 以内最稳；Win8RP 同代 IE10 内核） |
| WinJS（仅勾选时声明并随 `dist\<平台>\deps\` 携带对应官方框架包） | **无 WinJS 运行库**（UWP 不支持框架依赖；需用 WinJS 时随应用本地打包 JS 库） | WinJS 2.0（`1.0.9600.17018`） | WinJS 1.0（`1.0.9200.20789`；win8rp 为 WinJS 1.0 RC `1.0.8377.0`） |

`tools\` 里已内置的兼容：

* `register.ps1`：`-Register` 参数形态自动探测（开关 vs 路径），并检查开发者许可证；
* `sign.ps1`：`-Type Custom` 失败自动退回 `-Type CodeSigningCert`；
* 全部解析清单的脚本：根命名空间自适应；
* `pack.ps1` 与清单模式无关（它只打包目录），块表/内容类型格式三代通用；
* `install.ps1` / `dump-logs.ps1`：通用脚本，不区分平台（PowerShell 3.0 兼容写法，无 PS5 专有语法）；
  `install.ps1` 会读取 appx 内清单的 `PackageDependency`，缺失/过旧时先从 `deps\` 安装官方框架包。

迁移一个 8.1 WinJS 工程的清单要点（手改或由 `import_vs.ps1` 处理后微调）：

```xml
<Package xmlns="http://schemas.microsoft.com/appx/2010/manifest"
         xmlns:m2="http://schemas.microsoft.com/appx/2013/manifest">
  <Identity Name="Contoso.MyApp81" Publisher="CN=Contoso" Version="1.0.0.0" />
  <Properties>
    <DisplayName>MyApp81</DisplayName>
    <PublisherDisplayName>Contoso</PublisherDisplayName>
    <Logo>images\Logo.png</Logo>                     <!-- 150x150 -->
  </Properties>
  <!-- 注意：没有 TargetDeviceFamily -->
  <Applications>
    <Application Id="App" StartPage="default.html">
      <VisualElements DisplayName="MyApp81" Square150x150Logo="images\Logo.png"
                       Square30x30Logo="images\SmallLogo.png" BackgroundColor="#1f2430">
        <m2:SplashScreen Image="images\SplashScreen.png" />
      </VisualElements>
    </Application>
  </Applications>
</Package>
```

代码层注意：8.x 引擎是 IE10/11，坚持 ES5（本项目代码本就是 ES5）、避免 ES modules 与
`fetch`（用 `WinJS.xhr` 或 `XMLHttpRequest`）。WinJS 不再拷进工程目录：页面用
`//Microsoft.WinJS.*` 框架引用，清单声明对应 `PackageDependency`，构建时用
`tools\build-signed.ps1 -Platform <平台> -UseWinJS` 校验官方包并让 `deps\` 随交付目录携带；
不用 WinJS 的应用无需任何框架包、也不应声明依赖。

