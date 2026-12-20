# js-uwp-novs —— 免 Visual Studio 的 JS UWP 开发工具链

> 本项目在 **Windows Server 2022（build 20348，无任何 Windows SDK、无 Visual Studio）** 上
> 实机验证通过：改 HTML/JS → 注册运行 → 打包 .appx → 自签名证书签名 → 真机安装 → 启动，
> 全程只用了 PowerShell + 系统自带组件 + 一个外部签名命令行（signtool）。

> **命名澄清**：本项目覆盖三代 JS 应用——**Windows 8.0（WinJS 1.0，当年叫 Windows Store
> 应用）**、**Windows 8.1（WinJS 2.0）** 与 **Windows 10（UWP）**。“UWP”严格来说只指
> Win10 之后的形态。项目**默认目标平台 = win8**（`project.json` 的 `platform` 字段，
> 或 GUI 下拉框切换）；本机（Server 2022）演示 UWP 形态时可临时切 win10。

> **操作教程**：CUI 与 GUI 的分步使用说明、参数解释、平台选择、真 8.0 部署与故障排查见
> **[使用说明书.md](使用说明书.md)**（GUI 截图见 [docs/gui-console.png](docs/gui-console.png)）。

---

## 1. 原理：JS UWP 到底由什么组成

JS UWP 是 UWP 家族里唯一**没有编译环节**的分支：

```
散装布局（就是源码目录）               .appx 包（本质是 ZIP）
├─ AppxManifest.xml        ←──┐        ├── [Content_Types].xml   （OPC 内容类型）
├─ default.html               │        ├── AppxManifest.xml      （同一个清单）
├─ css/ js/ images/        ───┘        ├── AppxBlockMap.xml      （完整性映射）
└─ （无需 resources.pri*）              └── （其余原样打进去）
```

* **运行**不需要打包：`Add-AppxPackage -Register <AppxManifest.xml>`（loose register）
  把**源码目录本身**注册为应用，`InstallLocation` 就是你的源码目录，改完文件重启即生效。
  这正是 VS 按 F5 的内部做法。
* **打包**就是把目录变成 ZIP 再补两份元数据（内容类型 + 块表），本工具链用纯 PowerShell 手写。
* **安装**（`-Path` 方式）需要签名；开发期用 loose register 则完全免签名。
* \* 没有 `ms-resource:` 字符串、只用 100% 缩放资源时，可以不要 `resources.pri`。

### VS 环节 ↔ 本工具链对照

| Visual Studio 做的事 | 本工具链 |
| --- | --- |
| F5 部署（loose register） | `tools\register.ps1` |
| 启动调试 | `tools\start.ps1` + 应用内控制台 |
| JS 控制台/即时窗口 | `src\js\devconsole.js`（console 捕获 + 表达式求值） |
| 错误列表（部署/激活/崩溃） | `tools\logs.ps1`（事件日志检索） |
| 生成 .appx（makeappx） | `tools\pack.ps1`（纯 PowerShell 手写 ZIP） |
| 测试证书 + signtool 签名 | `tools\sign.ps1`（New-SelfSignedCertificate + signtool） |
| 编辑即重编译 | `tools\watch.ps1`（保存即重注册） |
| 图标资源 | `tools\make-icons.ps1`（GDI+ 生成 PNG） |

## 2. 环境要求

* Windows 10 / 11 / Server 2016+（Win8/8.1 见第 9 节）；
* **开发者模式**（设置 → 开发者选项；或注册表
  `HKLM\SOFTWARE\Microsoft\Windows\CurrentVersion\AppModelUnlock\AllowDevelopmentWithoutDevLicense = 1`）；
* Windows PowerShell 5.1（系统自带；pwsh 7 也能跑，脚本会自动转交）；
* 打包/安装分发版时：只需一个 `signtool.exe`（见第 6 节）；已随仓库按 **x64 / x86 双架构**备好
  `tools\signtool\x64\`、`tools\signtool\x86\`，脚本按当前 PowerShell 进程位宽自动选用
  （32 位 → x86，64 位 → x64），ia32 环境无需手动切换；
* **不需要**：Visual Studio、Windows SDK、makeappx、makepri、任何脚本语言之外的运行时
  （打包始终由纯 PowerShell 的 `pack.ps1` 完成；signtool 是唯一外部 exe）。

## 3. 项目结构

```
js-uwp-novs/
├─ README.md
├─ src/                      ← 散装布局 = 源码目录（被直接注册运行）
│  ├─ AppxManifest.xml         生成物：new-manifest.ps1 按 project.json + 目标平台生成，勿手改
│  ├─ default.html             全平台（Win8.0/8.1/10）唯一的页面：外链 css + js，脚本在 </body> 前，无内联脚本
│  ├─ css/default.css
│  ├─ js/devconsole.js         免 VS 的应用内控制台（先于 main.js 加载）
│  ├─ js/main.js
│  └─ images/                  清单引用的图标（make-icons.ps1 生成）
├─ tools/
│  ├─ new-manifest.ps1         按目标平台生成清单（-Platform win10|win81|win8）
│  ├─ platforms.ps1            平台档案（命名空间/资源差异）
│  ├─ arch.ps1                 宿主架构检测（32 位进程→x86 / 64 位→x64）与 signtool 定位
│  ├─ project.json             项目参数（平台/身份/版本）——脚本与 GUI 共用
│  ├─ gui.ps1                  WPF 图形控制台（参数、生成、注册、打包、签名一键）
│  ├─ get-winjs.ps1            从框架包提取 WinJS 1.0 库到 src\WinJS（可选的“内置拷贝”方案）
│  ├─ check-80compat.ps1       Win8.0（IE10 内核）兼容性静态检查
│  ├─ build-for-80.ps1         一键构建 8.0 目标包（win8 清单+共用页/BOM 检查+兼容检查+纯 PowerShell pack.ps1(classic)+signtool 签名+自校验，不打 PRI，不用 makeappx）
│  ├─ install-on-80.ps1        在真 8.0 机器上运行的安装脚本（证书→许可证→安装→日志）
│  ├─ deploy-remote.ps1        部署到真 8.0 机器/VM 做最终运行验证（WinRM）
│  ├─ make-icons.ps1           GDI+ 生成全平台资源并集（30/44/150/50 + 620x300 启动屏）
│  ├─ register.ps1             loose register（核心部署步骤）
│  ├─ start.ps1                通过 AUMID 启动
│  ├─ uninstall.ps1
│  ├─ watch.ps1                保存即重注册（常驻 F5）
│  ├─ logs.ps1                 事件日志里的部署/激活/崩溃记录
│  ├─ pack.ps1                 纯 PowerShell 打包 .appx（手写 ZIP；默认 classic，signtool 可签名）
│  ├─ sign.ps1                 证书生成/导出/查找 signtool/签名/信任/安装（-FetchSigntool 铺 x64+x86）
│  ├─ import_vs.ps1            接手 VS 工程（package.appxmanifest → AppxManifest.xml）
│  ├─ signtool/x64/ x86/       签名命令行（来自 nuget Microsoft.Windows.SDK.BuildTools；按宿主架构自选）
│  └─ cert/                    dev.pfx / dev.cer（首次 sign.ps1 时生成）
└─ dist/                      打包产物
```

## 4. 快速开始

```powershell
# 一次性：如果策略限制脚本执行（每次新开终端都要，或改用户策略）
Set-ExecutionPolicy -Scope Process -ExecutionPolicy Bypass -Force

# 打开图形控制台（平台/身份参数、生成清单、注册、打包、签名都在里面）
powershell -STA -ExecutionPolicy Bypass -File tools\gui.ps1

# 或纯命令行：按目标平台生成清单（win10 | win81 | win8）
powershell -ExecutionPolicy Bypass -File tools\new-manifest.ps1 -Platform win10

# 生成图标（一次生成全平台并集，切换平台不缺图）
powershell -ExecutionPolicy Bypass -File tools\make-icons.ps1

# 注册 + 启动（开发者模式开启时不需要任何签名）
powershell -ExecutionPolicy Bypass -File tools\register.ps1 -Launch

# 卸载
powershell -ExecutionPolicy Bypass -File tools\uninstall.ps1
```

## 5. 日常开发循环

1. 用任意编辑器改 `src\` 里的 HTML/JS/CSS；
2. `tools\register.ps1`（重注册并强制关闭旧进程）或 `tools\start.ps1`（仅重启）；
   挂上 `tools\watch.ps1` 就是“保存即 F5”；
3. 纯界面/逻辑调试可以直接双击 `default.html` 在浏览器里跑（代码做了 UWP 能力探测降级），
   布局迭代连注册都不用。

## 6. 打包与分发（三条路线）

| 路线 | 命令 | 适用 | 本机实测 |
| --- | --- | --- | --- |
| ① loose register | `register.ps1` | 日常开发 | ✅ 零依赖，改完即跑 |
| ② 未签名 .appx | `pack.ps1` + `Add-AppxPackage -Path x.appx -AllowUnsigned` | 新系统分发测试 | ⚠️ `-AllowUnsigned` 存在但还要求发布者位于“未签名命名空间”（`CN=Unsigned`、`CN=Unsigned_0` 均被拒，准确值未破解） |
| ③ 签名 .appx | `pack.ps1` → `sign.ps1 -Trust -Install` | 正式侧载分发 | ✅ `SignatureKind=Developer`，装入 WindowsApps 真机可跑 |

签名路线细节：

```powershell
powershell -File tools\pack.ps1                       # 出 dist\*.appx
powershell -File tools\sign.ps1 -Trust -Install       # 造证书→签名→装入 TrustedPeople→安装
```

* `sign.ps1` 首次运行会创建自签名代码签名证书（当前用户存储），导出 `tools\cert\dev.pfx/.cer`；
  `-Trust` 把 .cer 装入 `LocalMachine\TrustedPeople`（需管理员）；证书主题必须与清单
  `<Identity Publisher>` 一致（默认 `CN=NoVS JS UWP Demo`）。
* `signtool.exe` 已随仓库按 **x64 / x86 双架构**就位：`tools\signtool\{x64,x86}\`
  （取自 nuget 包 `Microsoft.Windows.SDK.BuildTools` 10.0.28000.3231：signtool.exe + 同架构全部 `*.dll`）。
  `sign.ps1 -FetchSigntool` 可重新下载并一次铺好两套（PS3 无 `Expand-Archive` 时自动退回 .NET
  `ZipFile` 解压）。这是全流程里唯一的外部 exe；没有它时，日常开发（路线①）完全不受影响。
  **打包始终是纯 PowerShell `pack.ps1`，不使用 makeappx。**
* 打包结构：`pack.ps1` 默认 `classic`（传统 ZIP）——signtool 可识别并签名；`build-for-80.ps1`、
  `build-signed.ps1` 与路线③都走它。2026-12-20 修复了 `pack.ps1` 里 `AppxBlockMap.xml` 与
  `[Content_Types].xml` 两个条目漏写 `Method = 8` 的 bug（压缩数据被标成 stored → 条目损坏，
  signtool 拒签 “not recognized”）；修复后本机实测：纯 PowerShell `classic` 包经 signtool 签名后，
  **win8（2010 清单，6.2.1/6.2.1，无 PRI）、win81、win10 三种包均能 `Add-AppxPackage -Path` 安装并启动**
  （SignatureKind=Developer、WWAHost 存活、boot-log 写入就绪行）。`win80` 结构仅留作对照（不可签名）。

### ia32 / x86（32 位）签名工具与开发环境

* **自动选择**：`tools\arch.ps1` 的 `Get-NovsHostArch` 只看当前 PowerShell 进程位宽——
  `[IntPtr]::Size -eq 4`（真 32 位 Windows，或 x64 Windows 上从 `SysWOW64` 启动的 32 位 PowerShell）→ `x86`；
  否则 → `x64`。`build-for-80.ps1` / `build-signed.ps1` / `sign.ps1` 都通过 `Find-NovsSigntool` 取
  `tools\signtool\<arch>\signtool.exe`（x64 宿主若 x64 版缺失会退回 x86；32 位宿主绝不选 x64）。
  `gui.ps1` 在 32 位进程里运行时同样落到 x86。
* **打包部分没有任何外部 exe**：`pack.ps1` 是纯 PowerShell（手写 ZIP + `Add-Type` 内联 C# CRC32），
  在 x86 / x64 进程里都能跑，**不需要 makeappx**。因此 ia32 环境唯一要补的外部二进制就是 x86 版
  `signtool.exe`（已随仓库放在 `tools\signtool\x86\`）。
* **在 32 位环境运行**：
  ```powershell
  # 真 32 位 Windows：直接用系统自带 PowerShell
  powershell -ExecutionPolicy Bypass -File tools\build-for-80.ps1
  # x64 机器上模拟 ia32 进程（WoW64 的 32 位 PowerShell）：
  & "$env:WINDIR\SysWOW64\WindowsPowerShell\v1.0\powershell.exe" -NoProfile -ExecutionPolicy Bypass `
      -File tools\build-for-80.ps1
  ```
  输出首行会打印 `宿主架构：x86（打包：纯 PowerShell pack.ps1，不用 makeappx；签名：signtool x86 版）`，
  签名前打印 `签名工具：…\tools\signtool\x86\signtool.exe`，可直接核对选对了架构。
* **实测（2026-12-20，本机 Server 2022 x64 上用 32 位 PowerShell 5.1：`[IntPtr]::Size=4`、
  `PROCESSOR_ARCHITECTURE=x86`、`PROCESSOR_ARCHITEW6432=AMD64`）**：
  - `build-for-80.ps1 -Version 1.2.7.0`：自动选 `tools\signtool\x86\signtool.exe`，纯 PowerShell classic
    打包 + 签名 + 全项自检通过；产出的 `dist\for-win80\NoVS.JSUWP.Demo_1.2.7.0_neutral.appx`
    （classic 结构，30601 字节）本机 `Add-AppxPackage -Path` 安装成功（SignatureKind=Developer, Status=Ok）、
    启动后 WWAHost 存活、`boot-log.txt` 写入就绪行；
  - `build-signed.ps1 -Platform win10` / `-Platform win81`：纯 PowerShell classic 打包 + x86 signtool 签名，
    均 exit 0；win81 包（`dist\NoVS.JSUWP.Demo_1.2.7.0_neutral.appx`，classic，30365 字节）本机安装启动成功；
  - `sign.ps1 -Package <未签名 classic 临时包>`：32 位 PowerShell 下显示
    `宿主架构：x86（signtool：…\tools\signtool\x86\signtool.exe）` 并 `Successfully signed`（exit 0）；
    64 位 PowerShell 下自动选 x64 同样成功；
  - 64 位 `build-for-80.ps1` 回归通过（自动选 x64 signtool），并用其签名包安装启动验证。
* **边界（如实说明）**：本机没有真 32 位 Windows，以上是在 x64 Windows 的 WOW64 32 位 PowerShell 里实跑
  x86 signtool 与脚本验证；未在真 ia32 OS / 真 Win8.0 x86 上实测。x86 signtool 来自现代 SDK
  BuildTools 10.0.28000.3231——若在真 Windows 8.0 RTM x86 上因系统 API 过新无法启动，可把可运行的
  旧版 x86 `signtool.exe` 及同目录 DLL 放进 `tools\signtool\x86\`，脚本同样自动选用，不必改代码。
* 纯 PowerShell 部分天然跨架构：`pack.ps1`、`check-80compat.ps1`、`new-manifest.ps1`、`make-icons.ps1`、
  `register.ps1` 等不依赖外部 exe；`makepri` 本工具链不使用（8.0 目标不打 PRI，见 #18）。

## 7. 调试（无 VS 三件套）

1. **应用内控制台**（`src\js\devconsole.js`）：劫持 `console.*`、捕获 `window.onerror`
   （带文件/行号/列号）与未处理的 Promise 拒绝；底部输入行可对任意表达式求值（相当于即时窗口）。
   每次启动都恢复显示（“隐藏”只在本次运行内有效；脚本里可调 `dc.hide()` / `dc.show()`），
   所有劫持与初始化都包在 try/catch 里，Promise 写日志带拒绝兜底，避免 8.0 启动期未处理异常。
2. **事件日志**（`tools\logs.ps1`）：检索 TWinUI（激活）、AppModel-Runtime、Application
   日志里与本包名/WWAHost 相关的记录；部署失败时用
   `Get-AppxLog -ActivityID <id>`，若提示找不到事件，先启用通道：
   `wevtutil sl Microsoft-Windows-AppXDeploymentServer/Operational /e:true`。
3. **浏览器模式**：`main.js` 里 `isUwp()` 探测失败时自动按普通网页运行，布局与纯逻辑
   （时钟、待办）可跨端调试；UWP 专属能力（应用数据目录等）在浏览器里自动隐藏。

## 8. 从 VS 工程迁移（维护既有 JS UWP 项目）

```powershell
powershell -File tools\import_vs.ps1 -ProjectDir "D:\path\to\MyApp" `
           -Name "Contoso.MyApp" -Publisher "CN=Contoso" -DisplayName "MyApp"
powershell -File tools\register.ps1 -Src "D:\path\to\MyApp" -Launch
```

* 脚本把 VS 的 `package.appxmanifest` 烘焙成系统要的 `AppxManifest.xml`（就地生成，
  回 VS 时删掉即可）；`ms-resource:` 占位会被替换成 `-DisplayName` 字面量。
* 工程里引用 `/WinJS/` 而目录没有 WinJS 时会给出警告：从
  <https://github.com/winjs/winjs/releases> 取 WinJS 4.4 解压为 `工程\WinJS\`。
* 清单解析按**根命名空间自适应**（Win10 的 foundation/windows10 与 8.x 的 appx/2010/manifest 都能解析）。

## 9. Windows 8 / 8.1 WinJS 适配

**平台已参数化**：`tools\new-manifest.ps1 -Platform win81|win8`（或 GUI 的平台下拉框）会生成
对应形状的清单（命名空间、VisualElements 属性、资源文件名、去掉 TargetDeviceFamily）；
`tools\make-icons.ps1` 生成全平台资源并集，切换平台不缺图；所有脚本解析清单时按根命名空间
自适应。机制层（loose register、手写 ZIP/块表、签名、AUMID 启动、事件日志）在 8.x 上是同一套
App 模型，直接可用。

**关于 win8 模板的说明（含三次重要修正）**：最初的 win8 模板写了 `OSMinVersion 6.2.0`——
但 `6.2.0` 不是任何已发布 Windows 的版本号（Win8 RTM 的正确声明是 **6.2.1**，来自本机安装的
真实 WinJS 1.0 应用 `RECRUITCO.LTD.n..netforNEC` 的清单）。曾试过 `6.2.1 + OSMaxVersionTested 6.3.0`
在本机现代内核算“注册并激活成功”，但**真 8.0 机器部署该包会报 `0x80073CF9/0x8007000D` 失败**（用户实测）——
所以 win8 模板已改回纯 8.0 声明 **6.2.1/6.2.1**。**本机（Server 2022）可直接安装并激活纯 6.2.1/6.2.1
的 win8 包**（1.2.1.0–1.2.4.0 实测，打包版与 loose register 均可）：宿主进入 Windows 8 兼容模式，运行时 UA 为
`Mozilla/5.0 (compatible; MSIE 10.0; Windows NT 6.2; Trident/6.0; MSAppHost/1.0)`。此前“现代内核无法激活
6.2.x（0x80040904）、本机只能拿 win81 代测”的结论基于旧包失败，已作废——**8.0 验证直接装 win8 包**
（`dist\for-win80\...appx`，最新截图 `dist\screenshot-win80-1.2.7.0-1200.png`）；真 8.0 RTM 机器仍做最终确认
（本机 1.2.1.0 内联页、1.2.3.0 JS 外链拆出、1.2.4.0 全平台合并共用页均已实测；真 8.0 上的结果待用户回传）。剩余的人工调整只有系统凭据（见下表）：

**WinJS 的真实用法（来自参照样本：本机可跑的 WinJS 1.0 应用）**：真实 8.x 应用**不内置**
WinJS 库，而是两步——① 清单声明框架包依赖：
`<Dependencies><PackageDependency Name="Microsoft.WinJS.1.0" MinVersion="1.0.9200.20498" /></Dependencies>`；
② 页面里用**框架引用**（`//包名/...` 经包图解析到框架包）：
`<script src="//Microsoft.WinJS.1.0/js/base.js"></script>`。8.1 应用对应
**更高版本的 WinJS 2.0**（`Microsoft.WinJS.2.0` 框架包）——本机未装 2.0 框架，对 win81
勾选 WinJS 依赖会收到“框架缺失”警告。工具链已参数化：`-UseWinJS`（或 GUI 勾选）按平台
声明正确的框架（win8→1.0，win81→2.0）；`tools\get-winjs.ps1` 提供替代方案：把 WinJS 1.0
库提取到 `src\WinJS` 作“内置拷贝”（不依赖框架包是否在目标机）。应用不用 WinJS 时
不声明依赖（当前默认）。

**“真 8.0 可用”的三层保障（宿主架构事实，含 1.2.4.0 实测修正）**：本机系统里只有现代
`wwahost.exe`（10.0.20348.1）一个宿主二进制，但加载 6.2.1/6.2.1 清单时会**进入 Windows 8
兼容模式**：1.2.1.0–1.2.4.0 win8 包实测安装、启动成功，运行时 UA 为 `MSIE 10.0; Windows NT 6.2;
Trident/6.0; MSAppHost/1.0`，窗口宽度低于 1024 时宿主按 320px snapped 视图居中显示
（`-ms-view-state: snapped` 单栏规则生效）。因此 **8.0 目标直接在本机装 win8 包实测**，不必再拿
win81 包代测；但宿主二进制不是 8.0 RTM 的 IE10，真 8.0 机器仍是最终确认。8.0 兼容验证分三层：
① 静态扫描 `tools\check-80compat.ps1`（拦住 IE10 内核跑不了的语法/API，打包前把关）；
② 8.0 形状清单 + 打包——执行入口：**`tools\build-for-80.ps1`**（单命令完成：win8 清单
   StartPage=`default.html` + 共用页自检 + 全部 js/html/css 补 UTF-8 BOM + check-80compat +
   纯 PowerShell `pack.ps1`（classic 手写 ZIP，不用 makeappx）+ signtool 签名 + 包内逐项自检，
   产出 `dist\for-win80\`；GUI 的 ①/③ 与命令行构建会互相覆盖清单，
   不要并行）。
   * **全平台唯一页面 `src\default.html`（1.2.4.0 起合并，不再有 Win8.0 专用页）**：外链
     `css/default.css` + `js/devconsole.js` + `js/main.js`，两个 `<script src>` 放在 `</body>` 前
     （页面元素已存在，直接初始化，不依赖 DOMContentLoaded）；启动自检横幅 `#bootbar` 在 `<body>`
     顶部，时钟初始化成功后由 `main.js` 隐藏（JS 未执行时一直显示）；页面内无任何内联 `<script>`
     （Win10 本地上下文 CSP 禁内联脚本）。**演进史**：① 1.2.0.0 外链 `default.html` 把脚本放
     `<head>`，真 8.0 机器“可安装、页面能打开，但 JavaScript 不运行”（用户实测）；② 1.2.1.0/1.2.2.0
     把 CSS/JS 全部内联进生成的 `default-win8.html`，本机实测正常；③ 1.2.3.0 按用户要求把 JS 拆出
     （CSS 仍内联在 `<style>`，JS 外链放 `</body>` 前），本机实测正常；④ **1.2.4.0 起合并回
     `default.html`**——Win8/8.1/10 全部共用同一页（脚本放 `</body>` 前 + 外链 CSS/JS），
     `new-manifest.ps1` 的 win8 模板也改为 `StartPage=default.html`，`build-for-80.ps1` 清理旧
     `default-win8.html` 并在包内自检确认旧页不存在、共用页无内联脚本。**真 8.0 机器上合并版
     是否运行待用户真机回传**（交付包 `dist\for-win80\NoVS.JSUWP.Demo_1.2.4.0_neutral.appx`）。
   * 应用内控制台（devconsole）两个已知问题（回车求值误触“清空”按钮、`console.log` 行与相邻行文字
     重叠）**已在 1.2.6.0 修复并复测**，根因/修复/验证见 `KNOWN-ISSUES.md`
     （#1 回车默认按钮；#2 CSS 类名 `.dc-log` 容器与行类型同名冲突）。
   * **1.2.7.0**：修复附录里的“写条日志”轮换失灵（`demoIndex` 只在 log 分支自增）；并在顶栏新增
     “控制台”按钮（显示/隐藏 devconsole，`aria-pressed` 高亮；面板内“隐藏”后也能从顶栏重新打开）。
   * 注意：**不打 resources.pri**——8.0 接受无 PRI 包（1.0.0.0 实测注册成功），而 makepri 28000
     生成的 10.0 版 PRI 会被 8.0 拒绝（`0x80073B1F 未找到 ResourceMap`，实测；`/pv 8.0`/`8.1` 也
     不被支持）。
③ 验证：本机直接装 `dist\for-win80\*.appx` 实测（`install-on-80.ps1` 也可以直接在本机跑）+
真 8.0 机器用 `install-on-80.ps1` 最终确认（`tools\deploy-remote.ps1 -ComputerName <8.0机器>`：
WinRM 拷贝→信任证书→安装→启动；该脚本未在本环境实测——本机无 8.0 系统）。
④ 启动诊断（"装上但打不开/崩溃/JS 不运行"时）：应用内置 **boot log** 黑匣子
   （`LocalState\boot-log.txt`，devconsole 就绪时写一行；右下角应用内控制台显示 console.* /
   未捕获异常 / Promise 拒绝 / 表达式求值）；`dist\for-win80\dump-80-logs.ps1` 一键导出
   TWinUI/AppModel/Application 全部相关事件 + boot-log 到桌面 8x-diag.txt；
   `install-on-80.ps1` 安装失败时自动打印部署日志。

| 项 | Win10/Server 2022（本项目实测） | Windows 8.1 | Windows 8 |
| --- | --- | --- | --- |
| 清单根命名空间 | `.../manifest/foundation/windows10` + `uap:` | `.../appx/2010/manifest` + `m2:`（2013） | `.../appx/2010/manifest` |
| 应用入口 | `<Application Id="App" StartPage="default.html">`（全平台共用页：外链 css + js，脚本在 `</body>` 前，无内联脚本） | 同左（与 Win10 完全相同） | 同左（1.2.4.0 起合并原 `default-win8.html` 专用页，与 8.1/10 完全相同） |
| VisualElements | `uap:VisualElements`，`Square150x150Logo` + `Square44x44Logo` | `VisualElements`，`Square150x150Logo` + `Square30x30Logo` | `VisualElements`，`Logo`(150) + `SmallLogo`(30) |
| TargetDeviceFamily | 必需 | **没有该元素，必须删掉**（8.x 靠清单本身限定） | 同左 |
| 磁贴/锁屏资源 | 44/150/310x150 + scale-100/125/150/200 | 30/150/310x150 + scale-100/120/140/160/180 | 30/150/310x150 + scale-100/140/180 |
| 渲染引擎 | Trident 系 | IE11 | IE10（ES5 以内最稳） |
| loose register 语法 | `Add-AppxPackage -Path <清单> -Register` | `Add-AppxPackage -Register <清单>`（旧式，路径即参数值） | 同 8.1 |
| 开发凭据 | 开发者模式开关（注册表即可） | **开发者许可证**：`Show-WindowsDeveloperLicenseRegistration` 注册（免费微软账户，约 30 天续期），`Get-WindowsDeveloperLicense` 验证 | 同 8.1 |
| 签名证书 | `New-SelfSignedCertificate -Type Custom -TextExtension ...` | 参数集更老：退回 `-Type CodeSigningCert` | 同 8.1 |
| WinJS | 可选（本项目直接弃用） | WinJS 2.0（系统模板）或 WinJS 4.x（放 `WinJS\` 目录随包携带） | WinJS 1.0 |

`tools\` 里已内置的兼容：

* `register.ps1`：`-Register` 参数形态自动探测（开关 vs 路径），并检查开发者许可证；
* `sign.ps1`：`-Type Custom` 失败自动退回 `-Type CodeSigningCert`；
* 全部解析清单的脚本：根命名空间自适应；
* `pack.ps1` 与清单模式无关（它只打包目录），块表/内容类型格式三代通用。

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
`fetch`（用 `WinJS.xhr` 或 `XMLHttpRequest`）；WinJS 从 GitHub release 拷进工程目录即可，
不必装扩展 SDK。

## 10. 踩坑全记录（全部本机实测）

1. **`.ps1` 必须存成 UTF-8 with BOM**：PS 5.1 对无 BOM 脚本按 ANSI/GBK 解码，中文注释直接
   把语法搅乱（症状：莫名其妙的“缺少终止符”）。VS 会自动存 BOM，手写工具链要自己保证。
   另外 `edit`/`write` 类工具改完脚本会丢 BOM，改完要重新补。
2. **执行策略**：默认拦 .ps1。开发期用 `Set-ExecutionPolicy -Scope Process Bypass`，
   或用 `powershell -ExecutionPolicy Bypass -File ...`。
3. **`Add-AppxPackage -Register` 语法**：新模块里 `-Register` 是**开关**（路径放 `-Path`），
   旧模块（8.x）里 `-Register` 直接接路径。脚本按参数类型自适应。
4. **PS 5.1 位运算坑**：`-shr/-bxor` 在 long 域组合时结果与标准 CRC32 不符——查表生成正确
   （table[1]=0x77073096 ✓）、流式计算错误（`'123456789'` → 0x20D421B6 而非 0xCBF43926），
   两种写法都错且错误一致。最后用 `Add-Type` 内联 C# 实现 CRC32，脚本启动自检标准校验值。
   .NET 解包不校验 CRC，AppX 部署校验——错 CRC 的包正是“0x8007000D 无法打开包”的元凶。
5. **8.3 短路径坑（最隐蔽）**：`%TEMP%` 常是 `C:\Users\ADMINI~1\...`。`Resolve-Path` 保留
   短路径，而 `Get-ChildItem -Recurse` 返回的子项 `FullName` 是长路径——
   `Substring($Src.Length+1)` 按短路径长度切长路径字符串，切出 `yout\css\...` 残缺条目名，
   包内文件全部落在错误路径，部署报“清单无效/描述符缺失”。修复：用
   `GetLongPathName` 把源目录先归一化成长路径（pack.ps1 内置）。
6. **`[Content_Types].xml` 命名空间**：必须是标准 OPC 的
   `http://schemas.openxmlformats.org/package/2006/content-types`（不是 `appx/2010`）；
   `.xml` 的 Default 直接写 manifest 内容类型，Override 只给 AppxBlockMap.xml；
   排在包内**最后**即可（并不要求第一个）。
7. **AppxBlockMap 现行格式**（与网上 Win8 时代教程完全不同）：
   `<File Name="css\a.css" Size="N" LfhSize="M">`——Name 用反斜杠路径，Size=未压缩大小，
   LfhSize=ZIP 本地头大小（30+文件名字节数）；`<Block Hash="..." Size="C"/>` 的 Hash 是
   **未压缩**数据的 SHA256（64KiB 分块、不足不补零），Size 是**压缩后**字节长度，
   存储型文件省略 Size；只列载荷+清单。压缩按 64KiB 块**独立 deflate**（每块是完整流）。
8. **未签名安装**：新系统有 `Add-AppxPackage -AllowUnsigned`，但还要求发布者在
   “未签名命名空间”里（`CN=Unsigned`/`CN=Unsigned_0` 实测被拒，准确值未破解）。
   签名路线（自签名证书 + TrustedPeople）已完整验证。
9. **loose 与 packaged 互斥**：同一 Identity 已 loose 注册时，装打包版会得到
   `0x80073CFB`（反之亦然）。切换前先卸载另一形态；降级注册用 `-AnyVersion`。
10. **部署日志默认关着**：`Get-AppxLog` 查不到事件时，先
    `wevtutil sl Microsoft-Windows-AppXDeploymentServer/Operational /e:true`。
11. **块表 Size 与压缩方式**：8.0 的 AppxBlockMap 要求每个 `<Block>` 都带 `Size`（压缩后长度）；
    `pack.ps1` 现在对所有文件（含 png）统一按 64KiB 分块 deflate，存储型会缺 Size 属性；早年版
    `pack.ps1` 曾对媒体扩展名强制 stored，已不再使用。
12. **同一台机器装不了两份同 Identity**；打包器支持 `-Version/-Publisher` 覆盖，
    一份源码可以出多版本包做并行测试。
13. **同版本重注册 + 清单内容变更 = 0x80073CFB**（“已安装，禁止重新安装”），`-AnyVersion`
    也救不了；唯一可靠路径是先卸载再注册（用户数据按包族保留，不会丢）。
    `register.ps1` 已内置自动回退：重注册失败 → 卸载 → 再注册。
14. **8.x 清单的必填差异**：`appx/2010/manifest` 架构要求 `<Prerequisites>`
    （`OSMinVersion`/`OSMaxVersionTested`：8.0=6.2.1，8.1=6.3.0），缺了直接报
    `0xC00CE012 内容不完整`；8.1 的 `VisualElements`/`SplashScreen` 在
    `m2:`（`appx/2013/manifest`）命名空间里。生成器已内置，此处留档。
15. **Prerequisites 的版本决定校验架构代次（实测，1.2.2.0 修正）**：`MaxVersionTested=6.2.x`
    的清单里出现 `m2:` 会被拒（“无法识别 appx/2013/manifest 的字段”）。真 8.0 要求
    `MaxVersionTested` 不能超过 6.2.x（写 6.3.0 会 `0x80073CF9/0x8007000D`）。本机 Win10/Server
    对纯 `6.2.1/6.2.1` 的 win8 包**可安装、可激活、可运行**（1.2.1.0/1.2.2.0 实测，loose register
    也可；宿主进入 8.0 兼容模式，UA 为 `MSIE 10.0; Windows NT 6.2; Trident/6.0; MSAppHost/1.0`，
    窄于 1024 时按 320px snapped 显示）。此前记录的“`OSMinVersion=6.2.x` 激活失败 0x80040904、
    本机只能切 win81 代测”来自旧包失败，已作废。win8 模板坚持纯 `6.2.1/6.2.1`；win81
    （6.3.0/6.3.0）仍用于 8.1/外链页验证（UA 为 Windows NT 6.3 + MSAppHost/2.0）。
16. **真 8.0 机器部署报 `0x80073CF9/0x8007000D`（数据无效）**（用户实测）：带
    `OSMaxVersionTested 6.3.0` 的包在 8.0 部署栈上打不开——8.0 目标必须用纯
    `6.2.1/6.2.1` 清单（win8 模板已改回），并配合 `install-on-80.ps1`
    （导入证书→开发者许可证检查→安装，失败自动附 `Get-AppxLog` 诊断）。
    另注意：8.0 时代的 VS 工程都带 `resources.pri`（makepri 生成）——若 8.0 日志提示
    PRI 相关错误，需要在装有 SDK 的机器上 `makepri` 一次（全流程唯一绕不开的官方工具）。
17. **“装上但打不开”（8.0 机器，用户实测）的根因：JS 字节码生成失败**。8.0 注册时给
    JS 预编译字节码，事件 543“无法为 2 JS 文件生成字节码”（正好是 devconsole.js/main.js）
    → 应用打不开。根因与 .ps1 坑同源：**无 BOM 的 UTF-8（含中文字符串）被按 ANSI 误读**，
    字节流破坏字符串语法 → 编译失败。修复：build-for-80.ps1 给全部 js/html/css 补
    UTF-8 BOM（已验证包内文件带 BOM）。
18. **PRI 的最终结论**：① 8.0 **接受无 PRI 包**（1.0.0.0 无 PRI 在 8.0 注册成功，实测）；
    ② makepri 28000 生成的 10.0 版 PRI 反而被 8.0 拒绝（`0x80073B1F 未找到 ResourceMap`，
    实测；`/pv 8.0`/`8.1` 也不被 makepri 28000 支持）——**8.0 目标不要打 PRI**；
    ③ 教训：GUI 的 ①/③ 与命令行构建会互相覆盖 src\AppxManifest.xml（竞态曾把 UAP 清单
    打进 8.0 包），8.0 构建统一走 `tools\build-for-80.ps1`（单命令：清理残留 PRI/priconfig/
    WinJS → win8 清单 → 全部 js/html/css 补 BOM → check-80compat → 纯 PowerShell `pack.ps1`
    classic 打包 → signtool 签名 → 逐项自校验包内清单/版本/关键文件/BOM/无 PRI）。
    另：`makeappx` 已在 2026-12-20 完全退出工具链（打包只用 `pack.ps1`，见 #28）。
19. **Win10 UWP 本地上下文 CSP 拦截内联脚本**：Win10 的 WWAHost 本地页有宿主 CSP
    （`script-src ms-appx: 'unsafe-eval' blob:`），页面里的内联 `<script>`、`onclick=` 内联事件
    全部被拦截且不执行，表现就是“页面打不开/不工作”。修复：页面统一拆成外链
    `css/default.css` + `js/devconsole.js` + `js/main.js`（无任何内联脚本/内联事件），
    注册即工作；win81 与 win10 外链脚本实测正常（前提是 BOM 正确）。1.2.4.0 起 Win8.0/8.1/10
    全部共用这一份外链 `default.html`，演进见 #22/#23/#24。
20. **布局改写为三栏响应式（并加固 IE10）**：原“最原先应用的三个纵向栏”布局改为
    宽屏（>=960）三栏并排、中屏（640–959）两栏（运行环境通栏）、窄屏（<=639）或 Windows 8
    分屏（`-ms-view-state: snapped`）单栏堆叠。只用 inline-block + calc（且不用 calc 里的
    除法，`calc(33.333% - 11px)` + `width:32%` 兜底）与绝对定位（devconsole 面板弃用
    -ms-flexbox），全页避免 flex/grid/gap/现代选择器，兼容 IE10。`check-80compat.ps1`
    已扩展为同时静态扫描 js/html/css（也会拦 grid/gap/var()/clamp()/:is() 等）。
21. **新页面在 8.0 的启动安全加固**：8.0 宿主对启动期未处理异常极苛刻（可能直接终止应用）。
    - `devconsole.js`：console 劫持/属性赋值全部包 try/catch（8.0 发布版可能没有 console 或
      属性不可写），失败静默降级；`window.onerror`/`unhandledrejection` 注册各自 try/catch；
      启动 `init` 整体 safeInit 兜底；写 boot-log 的 `createFileAsync/appendTextAsync` 每步
      都传成功+失败回调，写日志失败绝不影响应用。
    - `main.js`：时钟/顶栏按钮/待办/运行环境各自 `safeCall(label, fn)` 独立 try/catch，
      单块失败不影响其余功能；待办 localStorage 数据先校验为数组并清洗条目。
    - 本机另做了 1200/900/600/320px 四种宽度的无头浏览器布局验证（三栏/两栏+通栏/单栏，
      scrollWidth 等于视口宽、无横向溢出）。
22. **Win8.0 包本机实测（1.2.2.0）**：直接安装 `dist\for-win80\NoVS.JSUWP.Demo_1.2.2.0_neutral.appx`
    并启动——`default-win8.html` 内联页 JS 正常运行（时钟走字、待办增删勾 + localStorage 跨重启保留、
    写条日志、抛个异常被 onerror 捕获且应用不退出、控制台 `1+1`→`2`、重启(F5) 重载）；1200 宽三栏
    （`dist\screenshot-win80-1.2.2.0-1200.png`，该截图控制台存在已知重叠问题），窗口缩到 <1024 时宿主切
    320px snapped 单栏（`dist\screenshot-win80-1.2.2.0-600.png`）。**新踩的坑**：`window.onerror` 返回 `false` 时，
    在 8.0 兼容模式下点“抛个异常”会让 WWAHost 立刻退出（错误来不及落盘，boot-log 无记录）；
    改为记录后 `return true` 吞掉默认终止处理，应用保持运行且控制台/boot-log 都有错误行（1.2.2.0
    内联页版本显示 `default-win8.html:565:9` 文件行号列号；1.2.3.0 外链后为 `js/main.js:72:9`）。
    另：8.1 格式包实机截图 `dist\screenshot-win81.png`（1.2.2.0 时期）。
23. **Win8.0 包 JS 从 HTML 拆出（1.2.3.0，按用户要求先试）**：`build-for-80.ps1` 生成的
    `default-win8.html` 改为“CSS 内联（`<style>`）+ JS 外链（`js/devconsole.js`、`js/main.js`，
    `<script src>` 放在 `</body>` 前，不再放 `<head>`）”，`#bootbar` 自检逻辑移入 `main.js`；
    包内自检强制 default-win8.html 不含任何内联 `<script>`、不含外链样式。本机安装 1.2.3.0
    win8 包实测：
    - 启动成功、bootbar 自动隐藏；`boot-log.txt` 出现 devconsole 就绪行（外链 devconsole.js 执行）；
    - 时钟走字、待办新增 2 条/勾选 1 条且跨重启保留（外链 main.js 执行 + localStorage）；
    - “抛个异常”被 `window.onerror` 捕获后 WWAHost 存活，错误行号 `@ js/main.js:72:9`
      （来自外链文件而非内联）；
    - 截图 `dist\screenshot-win80-1.2.3.0-1200.png`（三栏）、`-600.png`（<1024 宽 snapped
      320px 单栏）；UA 仍为 Windows NT 6.2 / MSIE 10.0 / Trident 6.0 / MSAppHost 1.0。
    - **真 8.0 机器结果待用户回传**（1.2.0.0 外链 `<head>` 版不运行；1.2.3.0 改到 `</body>` 前，
      是否解决待验证）。控制台两个已知问题（回车误触“清空”、换行重叠）见 `KNOWN-ISSUES.md`。
24. **合并 Win8 专用页（1.2.4.0，按用户决定）**：既然 1.2.3.0 已把 JS 拆出，不再区分
    `default-win8.html` 与 `default.html`——删除专用页及生成逻辑，Win8.0/8.1/10 全部共用唯一的
    `src\default.html`（外链 `css/default.css` + `js/devconsole.js` + `js/main.js`，脚本位于
    `</body>` 前；`#bootbar` 启动自检横幅保留在共用页顶部，时钟初始化后隐藏；无内联脚本）。
    `new-manifest.ps1` 的 win8 模板 `StartPage` 改为 `default.html`；`build-for-80.ps1` 不再生成
    页面，改为清理旧 `default-win8.html` + 共用页自检（脚本位置/顺序/无内联）+ 包内自检强制
    `default-win8.html` 不存在。本机实测 1.2.4.0：
    - win8 包（6.2.1/6.2.1，无 PRI，30381B）：安装启动正常，`StartPage=default.html`，外部 CSS 生效
      （三栏/snapped 单栏截图 `dist\screenshot-win80-1.2.4.0-1200.png`、`-600.png`），bootbar 自动隐藏，
      boot-log 写入就绪行、时钟走字、待办 2 条勾 1 条跨重启保留，抛异常行号 `@ js/main.js:71:9`
      且 WWAHost 存活；
    - win81 包（`dist\NoVS.JSUWP.Demo_1.2.4.0_neutral.appx`，6.3.0/6.3.0）同样启动正常（UA
      Windows NT 6.3 / Trident 7.0 / MSAppHost 2.0，boot-log/时钟正常）；
    - 控制台两个已知问题在 1.2.4.0 仍复现（代码未动），见 `KNOWN-ISSUES.md`；真 8.0 机器上的结果
      待用户回传（交付包 `dist\for-win80\NoVS.JSUWP.Demo_1.2.4.0_neutral.appx`）。
25. **devconsole 回车求值误触“清空”按钮（1.2.5.0 修复，1.2.6.0 复测）**：输入框不在 `<form>` 内，
    回车 keydown 没有 `preventDefault()`，IE10 兼容宿主执行隐式默认按钮激活，点中了面板里第一个
    没写 `type="button"` 的按钮“清空”（`logArea.textContent = ''`）。修复：`keydown` 的 Enter 分支
    （含空输入）先 `ev.preventDefault()` + `stopPropagation()`；`keypress` 阶段再兜底拦 Enter；
    `el()` 创建 `button` 时强制 `type="button"`。1.2.6.0 实测：回车求值后日志保留并追加
    `[cmd]`/`[ret]`，连续求值历史累积，空回车不清空，主动点“清空”仍正常；win8/win81/win10 复测通过。
26. **`console.log` 行与相邻行文字重叠的真正根因：CSS 类名 `.dc-log` 冲突（1.2.6.0 定位并修复）**：
    行类名是 `'dc-line dc-' + kind`，`kind='log'` 时得到 `dc-line dc-log`，与日志滚动区容器
    `.dc-log { position:absolute; ... }` 同名——IE10 兼容宿主把 `console.log` 行当成容器规则匹配者，
    该行变成绝对定位、脱离文档流盖在日志区上（计算高度约 248–264px，而 `.dc-body` 仅 14px），
    其余行仍 static 正常排，于是“偶发重叠”。1.2.5.0 的单行 JSON / `oneLine()` / float+zoom 尝试都
    没碰到根因。修复：行类型类名改为 `dc-k-*`（CSS 配色选择器同步），滚动区容器改名 `.dc-logarea`。
    1.2.6.0 复测（win8 兼容宿主 1200×900）：所有行 `position:static`，DOM 探针逐行
    `offsetTop ≥ 前行 offsetTop + 前行 offsetHeight`，重叠检查 `[]`；清空后重建 `cmd → console.log →
    warn → error` 组合仍 `[]`；win81/win10 同场景正常。详见 `KNOWN-ISSUES.md` 与截图
    `dist\screenshot-win80-1.2.6.0-1200.png` / `dist\screenshot-win80-1.2.6.0-console.png`。
    （当时另注意：顶栏“写条日志”按钮的 `demoIndex` 只在 log 分支自增，连续点击只出一次 log 后重复 info；
    该附录问题已在 1.2.7.0 修复，见 #27。）
27. **1.2.7.0：演示轮换修复 + 顶栏“控制台”按钮（控制台隐藏后可重新打开）**
    - “写条日志”轮换失灵：`initButtons()` 里 `demoIndex` 只在 `console.log` 分支 `++`，点一次后停在 1，
      之后一直重复 `console.info`。修复：回调开头 `var n = demoIndex++;`，按 `n` 取 demo，
      `console.log` payload 用 `{ ok: true, n: n + 1 }`。连点实测依次为
      `log {"ok":true,"n":1}` → `info` → `warn` → `error`（→ 下一轮 `log {"ok":true,"n":5}`）；
    - 控制台隐藏后无法再打开：`default.html` 顶栏 `nav` 末尾新增
      `<button id="btn-console" type="button" aria-pressed="false">控制台</button>`；`devconsole.js`
      的 `setVisible()` 同步按钮 `aria-pressed`（面板内“隐藏”与顶栏共用），`window.dc` 新增
      `toggle()`/`isVisible()`；`main.js` 的 `initButtons()` 绑定点击 → `window.dc.toggle()`；
      CSS `#btn-console[aria-pressed="true"]` 蓝边高亮，隐藏时恢复普通按钮；
    - 实测（win8 兼容宿主 1200×900）：面板“隐藏”→ 面板消失、顶栏按钮恢复普通样式；点顶栏“控制台”→
      面板重现且原日志保留、按钮高亮；再点可隐藏/再显示；页面内探测
      `[dc.isVisible(), 按钮 aria-pressed, dc-panel style.display]` 返回 `[true,"true","block"]`；
    - snapped 320px 单栏（窗口 616px 宽）：顶栏 4 个按钮全部可见不溢出，控制台按钮在 snapped 下同样可
      隐藏/重开；win10/win81 包同测通过；
    - 截图：`dist\screenshot-win80-1.2.7.0-1200.png`（整窗）、`-console.png`（控制台放大）、
      `-hidden.png`（隐藏后顶栏按钮恢复普通样式）、`-reopened.png`（顶栏重开）、`-600.png`（snapped 四按钮）；
    - 注意：`main.js` 加了轮换修复注释与按钮绑定，`throw` 移到第 76 行——1.2.7.0 的演示异常行号为
      `js/main.js:76:9`（历史版本 1.2.4.0–1.2.6.0 为 `js/main.js:71:9`）。
28. **回归“不用 makeappx” + 补齐 ia32（x86）签名工具（2026-12-20）**
    - 背景：工具链原本的约定是“打包用纯 PowerShell `pack.ps1`，外部 exe 只允许 `signtool`”；此前
      为了绕开 signtool 拒签，`build-for-80/build-signed` 曾改用 nuget 的 makeappx，`tools` 里也只有
      x64 signtool。本次把 makeappx 完全移除：`tools\makeappx` 不随仓库分发，`build-for-80.ps1` /
      `build-signed.ps1` 改回调用 `pack.ps1 -ZipStyle classic`，签名仍由 `signtool` 完成；另补
      `tools\signtool\x86\`（signtool.exe + 同架构 20 个 DLL，共 21 文件）使 32 位环境可用。
    - **关键纠错：classic 其实可以签名，之前是被 pack.ps1 的 bug 误伤**。`pack.ps1` 里
      `$bmObj`（AppxBlockMap.xml）与 `$ctObj`（[Content_Types].xml）两个对象漏写 `Method = 8`，
      写 ZIP 头时 `$e.Method` 取到 `$null` → 0（stored），但后面写的是 deflate 压缩字节、大小按
      未压缩填——这两个条目在 ZIP 里是坏的（解包读出来是压缩二进制）。AppxSip（signtool）校验包结构
      时直接报 “This file format cannot be signed because it is not recognized”，于是历史上得出
      了“classic 不可签、必须 makeappx”的错误结论。补上 `Method = 8` 后：`classic` 与 `win80` 的
      ZIP 自检通过，`classic` 可被 signtool x64/x86 正常签名（`Successfully signed`），
      `win80`（flags=8 描述符形态）仍被 signtool 拒签，仅留作结构对照。
    - **实测（纯 PowerShell classic + signtool，无 makeappx）**：
      - win8 2010 清单（6.2.1/6.2.1，无 PRI）：`build-for-80.ps1` 64 位与 32 位 PowerShell 各构建一次
        （分别用 signtool x64 / x86 签名），包均可 `Add-AppxPackage -Path` 安装（SignatureKind=Developer,
        Status=Ok），启动 WWAHost 存活、boot-log 写就绪行；
      - win10（UAP）与 win81（appx/2010+m2）：`build-signed.ps1` 构建出 classic 签名包，win81 包
        （`dist\NoVS.JSUWP.Demo_1.2.7.0_neutral.appx`）本机安装启动成功；win10 classic 签名包
        在临时目录测试安装启动成功；
      - `sign.ps1 -Package` 在 32 位 PowerShell 下自动选 `tools\signtool\x86\signtool.exe` 并签名成功，
        64 位下自动选 x64 成功。
    - **ia32 工具链实现**：新增 `tools\arch.ps1`（`Get-NovsHostArch`：`[IntPtr]::Size -eq 4` → x86；
      `Find-NovsSigntool`：按架构取 `tools\signtool\<arch>\signtool.exe`）；`sign.ps1` /
      `build-for-80.ps1` / `build-signed.ps1` 全部改为架构感知；`sign.ps1 -FetchSigntool` 现在同时铺好
      x64+x86 的 signtool（只复制 `signtool.exe` + `*.dll`），并用 PS3 可用的 `.NET ZipFile` 兜底解压。
      `gui.ps1` 的打包按钮标签同步去掉 makeappx 字样。`.sdk-ref` 只作历史参考，脚本不再引用它。
    - 真 32 位 OS / 真 Win8.0 x86 上尚未实测（本机仅在 x64 Windows 的 WOW64 32 位 PowerShell 中实跑
      x86 signtool 与脚本）；详见第 6 节 “ia32 / x86 签名工具与开发环境”。真 8.0 机器上 classic 结构
      的安装/运行仍待最终确认（历史 1.0.8.x classic 包曾在真 8.0 安装成功）。

## 11. 边界与不适用场景

* **上架 Microsoft Store**：仍需要 `makepri` 生成的 `resources.pri` 与微软签名体系——
  这是全流程里唯一绕不开官方工具的一步（可在任意装了 SDK 的机器上一次性生成）。
  侧载/企业内部分发不受影响。
* 多语言/多分辨率资源限定（`ms-resource:`、`scale-xxx` 文件名族）没有 makepri 时不可用；
  简单应用用字面量 + 100% 资源即可。
* 混合 C++/C# 组件（`windows.runtime` 本机组件）、需要 AppContainer 特殊能力的场景不在
  本工具链范围内（那已经不是 JS UWP 的“免编译”范畴）。
* JS UWP 的代码在 appx 里**明文可见**（本来就是 zip 里的源文件），需要保密请自行压缩混淆
  （如 uglifyjs）后再打包——这反过来正是“无编译、改完即跑”的原因。

## 12. 环境恢复 / 清理

```powershell
tools\uninstall.ps1                                              # 卸载应用
Get-ChildItem Cert:\LocalMachine\TrustedPeople |
  Where-Object Subject -eq 'CN=NoVS JS UWP Demo' | Remove-Item   # 移除信任的测试证书
Remove-Item Cert:\CurrentUser\My\<thumbprint>                    # 移除签名证书（可选）
Remove-Item ..\.sdk-ref, dist-ref -Recurse -Force                # 移除对照用的参考工具与产物
```
