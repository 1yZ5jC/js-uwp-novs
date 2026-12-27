# js-uwp-novs —— 免 Visual Studio 的 JS UWP 开发工具链

> 本项目在 **Windows Server 2022（build 20348，无任何 Windows SDK、无 Visual Studio）** 上
> 实机验证通过（当前 1.2.9.0：四平台默认包实测通过；`-UseWinJS` 官方框架包方案适用于
> win81 / win8 / win8rp——**Windows 10/11 UWP 没有 WinJS 运行库**，win10 不支持框架依赖；
> 另支持签名时通过公开时间戳服务器副署 RFC 3161 时间戳）：
> 改 HTML/JS → 注册运行 → 打包 .appx → 自签名证书签名（可选时间戳）→ 真机安装 → 启动，
> 全程只用了 PowerShell + 系统自带组件 + 一个外部签名命令行（signtool）。

> **命名澄清**：本项目覆盖四代目标形态——**Windows 8.0（WinJS 1.0，当年叫 Windows Store
> 应用）**、**Windows 8 Release Preview（WinJS 1.0 RC，6.2.0/6.2.0 清单）**、**Windows 8.1
> （WinJS 2.0）** 与 **Windows 10/11（UWP）**。“UWP”严格来说只指 Win10 之后的形态。
> 项目**默认目标平台由 `tools\project.json` 的 `platform` 决定（当前为 `win10`；可选
> `win10 | win81 | win8 | win8rp`，也可用 GUI 下拉框或 `-Platform` 切换）**。所有平台统一由
> `tools\build-signed.ps1 -Platform <平台>` 构建，产物在 `dist\<平台>\`；Windows 8.0 / 8 RP
> 不再有单独的构建、安装或交付流程，只是 `-Platform` 的两个取值。

> **操作教程**：CUI 与 GUI 的分步使用说明、参数解释、平台选择、真机部署与故障排查见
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

* Windows 10 / 11 / Server 2016+（Win8/8.1/8RP 见第 9 节；工具链脚本按 PowerShell 3.0 兼容写法编写，真 PS3 未在本机实测）；
* **开发者模式**（设置 → 开发者选项；或注册表
  `HKLM\SOFTWARE\Microsoft\Windows\CurrentVersion\AppModelUnlock\AllowDevelopmentWithoutDevLicense = 1`）；
* Windows PowerShell 5.1（系统自带；pwsh 7 也能跑，涉及 Appx cmdlet 的脚本会自动转交 `powershell.exe`，并用显式参数数组转交原生参数，避免 switch 被转成字符串）；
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
│  ├─ AppxManifest.xml         生成物：new-manifest.ps1 按 project.json + 目标平台生成（末尾带平台标记），勿手改
│  ├─ default.html             全平台（Win8.0/8RP/8.1/10）唯一的页面：外链 css + js，脚本在 </body> 前，无内联脚本
│  ├─ css/default.css
│  ├─ js/devconsole.js         免 VS 的应用内控制台（先于 main.js 加载）
│  ├─ js/main.js
│  └─ images/                  清单引用的图标（make-icons.ps1 生成）
├─ tools/
│  ├─ new-manifest.ps1         按目标平台生成清单（-Platform win10|win81|win8|win8rp；末尾带平台标记）
│  ├─ platforms.ps1            平台档案（命名空间/OS 声明/资源/WinJS/标记，单一事实来源）
│  ├─ arch.ps1                 宿主架构检测（32 位进程→x86 / 64 位→x64）、signtool 定位与签名/时间戳辅助
│  ├─ certmgmt.ps1             按发布者解析/生成匹配主题的签名证书（Get-NovsSigningCertificate 等，PS3 兼容）
│  ├─ capabilities.ps1         应用能力（权限）目录与清单生成/自检（三代平台元素/命名空间自动选择，PS3 兼容）
│  ├─ win10-versions.ps1       Win10 版本提示（CUI）：版本号↔发行版对照 + 能力最低版本表 + 本机 OS（-Capability / -Json）
│  ├─ project.json             项目参数（平台/身份/版本）——脚本与 GUI 共用
│  ├─ gui.ps1                  WPF 图形控制台（参数、生成、注册、打包、签名一键）
│  ├─ winjs.ps1                官方 WinJS 框架包校验/已装版本查询/依赖安装辅助（PS3 兼容）
│  ├─ get-winjs.ps1            校验 tools\WinJS\ 官方框架包（-Platform 选平台；-Install 安装缺失/过旧项）
│  ├─ check-80compat.ps1       兼容性静态检查（按包目标最低构建号分级：win8=IE10、win8rp=IE10 RP、win81=IE11、win10=EdgeHTML 随 MinVersion；build-signed 自动执行，GUI 可选级别）
│  ├─ build-signed.ps1         全平台统一一键构建（win10|win81|win8|win8rp → dist\<平台>\）：
│  │                           共用页/BOM/清单校验 + 8.x 兼容检查 + 纯 PowerShell pack.ps1(classic)
│  │                           + signtool 签名 + 包内自检 + 交付目录（含通用 install/dump-logs/测试指引）
│  │                           + 声明 WinJS 依赖时校验官方包并复制到 dist\<平台>\deps\
│  ├─ install.ps1              通用安装脚本（随 dist\<平台>\ 分发；证书→许可证→按清单 PackageDependency
│  │                           检查/安装 deps\ 官方框架包→卸载旧包→安装→失败日志）
│  ├─ dump-logs.ps1            通用诊断日志导出（随 dist\<平台>\ 分发；输出桌面 novs-diag.txt）
│  ├─ test-guide-template.txt  测试指引模板（由 build-signed.ps1 填充平台字段并追加末尾平台标记）
│  ├─ deploy-remote.ps1        WinRM 远程部署到目标机（实验；未在本环境实测）
│  ├─ make-icons.ps1           GDI+ 生成全平台资源并集（30/44/150/50 + 620x300 启动屏）；默认程序生成，-SourceImage 一张自有图片 / -SourceDir 同名图片目录 → 裁切缩放
│  ├─ register.ps1             loose register（核心部署步骤）
│  ├─ start.ps1                通过 AUMID 启动
│  ├─ uninstall.ps1
│  ├─ watch.ps1                保存即重注册（常驻 F5）
│  ├─ logs.ps1                 事件日志里的部署/激活/崩溃记录
│  ├─ pack.ps1                 纯 PowerShell 打包 .appx（手写 ZIP；默认 classic，signtool 可签名）
│  ├─ sign.ps1                 证书生成/导出/查找 signtool/签名/信任/安装（-FetchSigntool 铺 x64+x86）
│  ├─ import_vs.ps1            导入 VS 工程（双模式：就地转 AppxManifest.xml 散装调试；-ToToolchain 导入工具链）
│  ├─ WinJS/                   官方 WinJS 框架包（Microsoft 签名 .appx；仅应用使用 WinJS 时随 dist\<平台>\deps\ 携带）
│  ├─ signtool/x64/ x86/       签名命令行（来自 nuget Microsoft.Windows.SDK.BuildTools；按宿主架构自选）
│  └─ cert/                    dev.pfx / dev.cer（默认发布者证书，首次 sign.ps1/build 时生成）；
│                              其他发布者的证书按发布者存于 cert\publishers\<slug>-<hash8>.pfx/.cer
└─ dist/
   ├─ win10/ win81/ win8/ win8rp/  各平台交付目录（appx、dev.cer、install.ps1、dump-logs.ps1、测试指引.txt；
   │                             声明 WinJS 依赖时另有 deps\ 官方框架包）
   └─ （历史版本包与截图）
```

## 4. 快速开始

```powershell
# 一次性：如果策略限制脚本执行（每次新开终端都要，或改用户策略）
Set-ExecutionPolicy -Scope Process -ExecutionPolicy Bypass -Force

# 打开图形控制台（平台/身份参数、生成清单、注册、打包、签名都在里面）
powershell -STA -ExecutionPolicy Bypass -File tools\gui.ps1

# 或纯命令行：按目标平台生成清单（win10 | win81 | win8 | win8rp），末尾自动带平台标记
powershell -ExecutionPolicy Bypass -File tools\new-manifest.ps1 -Platform win10

# 全平台统一构建（生成带标记清单 → BOM/共用页/兼容检查 → 纯 PowerShell 打包 → 签名 → 自检 → dist\<平台>\）
powershell -ExecutionPolicy Bypass -File tools\build-signed.ps1 -Platform win8rp

# 生成图标（一次生成全平台并集，切换平台不缺图）——默认由本程序生成
powershell -ExecutionPolicy Bypass -File tools\make-icons.ps1
# 用你自己的图片生成全部图标（居中裁方形 → 30/44/50/150；启动屏 620×300 居中适配）
powershell -ExecutionPolicy Bypass -File tools\make-icons.ps1 -SourceImage D:\logo.png
# 或用同名图片目录（Square44x44Logo.png 等；缺的用程序生成兜底）
powershell -ExecutionPolicy Bypass -File tools\make-icons.ps1 -SourceDir D:\my-icons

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

## 6. 打包与分发（统一主线 + 三条路线）

全平台统一入口：`powershell -File tools\build-signed.ps1 -Platform win10|win81|win8|win8rp [-Version x.y.z.w] [-Publisher <CN=…>] [-Capabilities <名,名…>] [-MinVersion <x.y.z.w>] [-UseWinJS] [-Timestamp] [-TimestampServer <url>]`（`-MinVersion` 仅 win10，用于提升 `TargetDeviceFamily MinVersion`，详见下文“应用能力（权限）管理”）。
产物固定输出到 `dist\<平台>\`：`NoVS.JSUWP.Demo_<版本>_neutral.appx`、`dev.cer`、`install.ps1`、
`dump-logs.ps1`、`测试指引.txt`（清理该目录旧 `.appx` 与历史遗留文件；四平台目录互不覆盖）；
仅当应用真的使用 WinJS（`-UseWinJS` 或 `project.json` 的 `useWinJS=true`，**仅 win81/win8/win8rp——
win10 UWP 没有 WinJS 运行库，传 `-UseWinJS` 会明确报错**）时，清单声明对应平台
`PackageDependency`，校验 `tools\WinJS\` 官方框架包并把该 `.appx` 复制到 `dist\<平台>\deps\`；
未启用时清单无 `PackageDependency`、交付目录不含 `deps\`（旧 `deps\` 会被清理）。
签名默认裸签名（不联网）；传 `-Timestamp` 用默认公开服务器（`http://timestamp.digicert.com`）副署
RFC 3161 时间戳，`-TimestampServer <url>` 指定服务器（隐含启用）；时间戳失败自动回退兼容 `/t`，
两者都失败则明确报错。
Windows 8.0 / Win8 Release Preview 没有单独的构建入口或交付目录，只是 `-Platform` 的两个取值；
win8 / win8rp / win81 自动经过 `check-80compat.ps1` 与 UTF-8 BOM 归一化，四平台统一经过共用页自检、
清单校验（含末尾平台标记）、纯 PowerShell `pack.ps1` 打包、signtool 签名与包内逐项自检。

| 路线 | 命令 | 适用 | 本机实测 |
| --- | --- | --- | --- |
| ① loose register | `register.ps1` | 日常开发 | ✅ 零依赖，改完即跑 |
| ② 未签名 .appx | `pack.ps1` + `Add-AppxPackage -Path x.appx -AllowUnsigned` | 新系统分发测试 | ⚠️ `-AllowUnsigned` 存在但还要求发布者位于“未签名命名空间”（`CN=Unsigned`、`CN=Unsigned_0` 均被拒，准确值未破解） |
| ③ 签名 .appx | `build-signed.ps1 -Platform <平台>`（底层 `pack.ps1` → `sign.ps1`） | 正式侧载分发 | ✅ `SignatureKind=Developer`，四平台包均能 `Add-AppxPackage -Path` 安装并启动 |

签名路线细节：

```powershell
powershell -File tools\build-signed.ps1 -Platform win10            # 一键：清单+BOM+检查+打包+签名+自检 → dist\win10\
powershell -File tools\pack.ps1                                     # 只出未签名包到 dist\（按当前 src 清单）
powershell -File tools\sign.ps1 -Out dist\win10 -Trust -Install     # 单独签名/信任/安装 dist\win10 最新包
```

* `sign.ps1` 首次运行会创建自签名代码签名证书（当前用户存储），导出 `tools\cert\dev.pfx/.cer`；
  `-Trust` 把 .cer 装入 `LocalMachine\TrustedPeople`（需管理员）；证书主题必须与清单
  `<Identity Publisher>` 一致（默认 `CN=NoVS JS UWP Demo`）。
* **修改发布者 → 自动生成匹配证书（1.2.9.0 起）**：证书主题必须与清单发布者完全一致，
  工具链已把这个匹配做成自动——`build-signed.ps1`（含 `-Publisher` 覆盖参数）按**本次清单的
  Identity Publisher** 解析签名证书：该发布者的 `.pfx` 已存在则复用（`tools\cert\publishers\<slug>-<hash8>.pfx`，
  默认发布者沿用 `tools\cert\dev.pfx`）；当前用户库有同主题证书则导出复用；都没有则用
  `New-SelfSignedCertificate` 新建（带 Code Signing EKU，Win8/8.1 老参数集退回
  `CodeSigningCert`）并导出 pfx/cer。`sign.ps1` 不传 `-Subject` 时自动取包清单发布者为主题，
  显式传入且与清单不一致时仅警告。因此**改发布者不需要手动造证书**：改 `project.json` /
  GUI 输入框（或 `build-signed.ps1 -Publisher "CN=..."`）后构建即可，GUI ⑤ / `sign.ps1` 也会自动匹配。
* **时间戳副署（1.2.9.0 起）**：`sign.ps1` / `build-signed.ps1` 支持 `-Timestamp`（默认公开服务器
  `http://timestamp.digicert.com`）与 `-TimestampServer <url>`（自定义并启用）。实现为 signtool 的
  `/tr <url> /td sha256`（RFC 3161），失败自动回退兼容 `/t <url>`；两种方式都失败时报错并保留
  退出码（不静默产出无时间戳包）。不传参数则保持裸签名、不联网。本机实测：
  `build-signed.ps1 -Platform win8 -UseWinJS -Timestamp` 与 `-Platform win10 -Timestamp` 产出的包
  `Get-AuthenticodeSignature` 显示 `TimeStamperCertificate = CN=DigiCert SHA256 RSA4096 Timestamp
  Responder 2026 1`、Status=Valid；服务器不可达（127.0.0.1:9）时两种模式均报
  "timestamp server either could not be reached"，脚本明确报错退出。
* `signtool.exe` 已随仓库按 **x64 / x86 双架构**就位：`tools\signtool\{x64,x86}\`
  （取自 nuget 包 `Microsoft.Windows.SDK.BuildTools` 10.0.28000.3231：signtool.exe + 同架构全部 `*.dll`）。
  `sign.ps1 -FetchSigntool` 可重新下载并一次铺好两套（PS3 无 `Expand-Archive` 时自动退回 .NET
  `ZipFile` 解压）。这是全流程里唯一的外部 exe；没有它时，日常开发（路线①）完全不受影响。
  **打包始终是纯 PowerShell `pack.ps1`，不使用 makeappx。**
* 打包结构：`pack.ps1` 默认 `classic`（传统 ZIP）——signtool 可识别并签名；`build-signed.ps1`
  与路线③都走它。2026-12-20 修复了 `pack.ps1` 里 `AppxBlockMap.xml` 与
  `[Content_Types].xml` 两个条目漏写 `Method = 8` 的 bug（压缩数据被标成 stored → 条目损坏，
  signtool 拒签 “not recognized”）；修复后本机实测：纯 PowerShell `classic` 包经 signtool 签名后，
  **win8（2010 清单，6.2.1/6.2.1，无 PRI）、win8rp（2010 清单，6.2.0/6.2.0，无 PRI）、win81、win10
  四种包均能 `Add-AppxPackage -Path` 安装并启动**（SignatureKind=Developer、WWAHost 存活、
  boot-log 写入就绪行；1.2.8.0 / 1.2.9.0 实测，详见第 9/10 节）。`win80` 结构仅留作对照（不可签名）。
* 交付目录 `dist\<平台>\` 是自包含的：把整个目录拷到目标机，管理员 PowerShell 运行
  `.\install.ps1`（导入证书 → 检查开发者许可证 → 读取 appx 清单的 `PackageDependency`：已安装且版本满足则跳过，
  缺失/过旧时先从本目录 `deps\` 安装随包携带的官方 WinJS 框架包 → 卸载同名旧包 → 安装最新 appx；失败自动打印部署日志）
  即可；`.\dump-logs.ps1` 导出诊断日志到桌面 `novs-diag.txt`。`测试指引.txt` 内含该平台清单说明、
  预期 UA、验收清单，文件末尾带 `# NOVS-PLATFORM: <平台>` 平台标记。若交付时带了 `deps\`，必须和 `install.ps1`
  一起拷贝；缺失时 `install.ps1` 会明确报错并提示补拷（也可先用 `tools\get-winjs.ps1 -Install` 或手动安装官方框架包）。

### ia32 / x86（32 位）签名工具与开发环境

* **自动选择**：`tools\arch.ps1` 的 `Get-NovsHostArch` 只看当前 PowerShell 进程位宽——
  `[IntPtr]::Size -eq 4`（真 32 位 Windows，或 x64 Windows 上从 `SysWOW64` 启动的 32 位 PowerShell）→ `x86`；
  否则 → `x64`。`build-signed.ps1` / `sign.ps1` 都通过 `Find-NovsSigntool` 取
  `tools\signtool\<arch>\signtool.exe`（x64 宿主若 x64 版缺失会退回 x86；32 位宿主绝不选 x64）。
  `gui.ps1` 在 32 位进程里运行时同样落到 x86。
* **打包部分没有任何外部 exe**：`pack.ps1` 是纯 PowerShell（手写 ZIP + `Add-Type` 内联 C# CRC32），
  在 x86 / x64 进程里都能跑，**不需要 makeappx**。因此 ia32 环境唯一要补的外部二进制就是 x86 版
  `signtool.exe`（已随仓库放在 `tools\signtool\x86\`）。
* **在 32 位环境运行**（任意平台都走同一个入口，只换 `-Platform`）：
  ```powershell
  # 真 32 位 Windows：直接用系统自带 PowerShell
  powershell -ExecutionPolicy Bypass -File tools\build-signed.ps1 -Platform win8
  # x64 机器上模拟 ia32 进程（WoW64 的 32 位 PowerShell）：
  & "$env:WINDIR\SysWOW64\WindowsPowerShell\v1.0\powershell.exe" -NoProfile -ExecutionPolicy Bypass `
      -File tools\build-signed.ps1 -Platform win8rp
  ```
  输出首行会打印 `宿主架构：x86（打包：纯 PowerShell pack.ps1，不用 makeappx；签名：signtool x86 版）`，
  签名前打印 `签名工具：…\tools\signtool\x86\signtool.exe`，可直接核对选对了架构。
* **实测（本机 Server 2022 x64 上用 32 位 PowerShell 5.1：`[IntPtr]::Size=4`、
  `PROCESSOR_ARCHITECTURE=x86`、`PROCESSOR_ARCHITEW6432=AMD64`）**：
  - 2026-12-20（1.2.7.0 时期）：32 位 PowerShell 下自动选 `tools\signtool\x86\signtool.exe`，
    win8 / win81 / win10 的纯 PowerShell classic 打包 + 签名 + 自检均通过，产物（现在的统一目录
    对应 `dist\win8\`、`dist\win81\`、`dist\win10\`）本机安装启动成功；`sign.ps1 -Package`
    在 32 位下选 x86、64 位下选 x64 均 `Successfully signed`；
  - 2026-12-23（1.2.8.0 统一流程）：WOW64 32 位 PowerShell 运行
    `build-signed.ps1 -Platform win8rp -Version 1.2.8.0`，自动选 `tools\signtool\x86\signtool.exe`，
    带末尾平台标记的 6.2.0/6.2.0 清单 + classic 打包 + 签名 + 包内自检全部通过（exit 0），
    产出 `dist\win8rp\NoVS.JSUWP.Demo_1.2.8.0_neutral.appx`（30552 字节），本机安装启动成功
    （SignatureKind=Developer、Status=Ok、WWAHost 存活、boot-log 写入就绪行、UA 进入 6.2 兼容模式）。
* **边界（如实说明）**：本机没有真 32 位 Windows，以上是在 x64 Windows 的 WOW64 32 位 PowerShell 里实跑
  x86 signtool 与脚本验证；未在真 ia32 OS / 真 Win8.0 x86 上实测。x86 signtool 来自现代 SDK
  BuildTools 10.0.28000.3231——若在真 Windows 8.0 RTM x86 上因系统 API 过新无法启动，可把可运行的
  旧版 x86 `signtool.exe` 及同目录 DLL 放进 `tools\signtool\x86\`，脚本同样自动选用，不必改代码。
* 纯 PowerShell 部分天然跨架构：`pack.ps1`、`check-80compat.ps1`、`new-manifest.ps1`、`make-icons.ps1`、
  `register.ps1` 等不依赖外部 exe；`makepri` 本工具链不使用（8.0 目标不打 PRI，见 #18）。

## 7. 调试（无 VS 三件套）

1. **应用内控制台**（`src\js\devconsole.js`）：劫持 `console.*`、捕获 `window.onerror`
   （带文件/行号/列号）与未处理的 Promise 拒绝；底部输入行可对任意表达式求值（相当于即时窗口）。
   日志区可拖选，右上角 **复制 / 全选** 按钮复制日志（选区按行取 `data-dc-text` 快照、CRLF
   换行；无选区复制全部；优先 WinRT 剪贴板 → `execCommand('copy')` → `clipboard API`）。
   输入行支持 `Ctrl+V`，右键点输入行会打开自绘菜单（**粘贴 / 全选 / 清空**；WWAHost 不弹原生
   右键菜单）；粘贴优先 WinRT 剪贴板，逐级回退 `window.clipboardData` / `navigator.clipboard` /
   `execCommand('paste')`。脚本 API：`dc.show/hide/toggle/isVisible/clear/log` 与
   `dc.selectAll/copyAll/copySelection`（细节见 `使用说明书.md` 2.2 节、`KNOWN-ISSUES.md` 第 10 节）。
   每次启动都恢复显示（“隐藏”只在本次运行内有效），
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
* 工程页面引用本地 `/WinJS/`（内置拷贝）时给出迁移警告：请删除工程内 WinJS 拷贝，页面改用
  框架引用（如 `//Microsoft.WinJS.1.0/js/base.js`；win81 为 `//Microsoft.WinJS.2.0/...`），
  清单声明对应 `PackageDependency`，构建用 `tools\build-signed.ps1 -Platform <平台> -UseWinJS`
  校验并携带 `tools\WinJS\` 官方包到 `dist\<平台>\deps\`。
* 清单解析按**根命名空间自适应**（Win10 的 foundation/windows10 与 8.x 的 appx/2010/manifest 都能解析）。

**模式 B（2026-12-26 起，`-ToToolchain`）：把 VS 工程整体导入工具链**：

```powershell
powershell -File tools\import_vs.ps1 -ProjectDir "D:\path\to\MyApp" -ToToolchain -CopySources
```

* 解析 VS 清单（三代命名空间自适应）→ 判定目标平台（win10/win81/win8/win8rp）→ 映射
  Identity/显示名/能力（对照 `tools\capabilities.ps1` 目录校验，未知能力列出待人工确认）/
  WinJS 依赖（→ `useWinJS`）/ `TargetDeviceFamily MinVersion`（→ `win10MinVersion`），写回
  `tools\project.json`；`-CopySources` 把现有 `src\` 备份为 `src-backup-<时间戳>\` 后复制 VS
  网页资产（排除 bin/obj/.vs/Properties），页面引用的 `js/devconsole.js` 缺失时自动从备份取回。
* 再调用 `new-manifest.ps1` 生成带平台标记的 `src\AppxManifest.xml`（能力元素/命名空间、
  最低版本提醒全套工具链约定），之后照常 ③ 注册 / ④ 打包。
* 注意：`build-signed.ps1` 强制工具链页面骨架（`css/default.css` 外链、`js/devconsole.js` +
  `js/main.js` 位于 `</body>` 前、`id="bootbar"`、`id="runtime-table"`、无内联脚本），导入报告会
  逐项检查并提示；VS 图标名不同，构建前请点 ② 生成图标或自行提供 `src\images\`。
  不带 `-ToToolchain` 的默认行为（就地生成散装布局清单）保持不变。

## 9. 多平台适配（win10 / win81 / win8 / win8rp）与 WinJS

**四代平台已参数化，构建统一为一条主线**。本节全文——四平台档案表、平台标记、WinJS 官方框架包、
win8 模板与 Win8RP 清单依据、WinJS 使用方式（含框架依赖 vs 本地拷贝）、应用能力（权限）管理、
Win10 最低版本提醒与提升、"真 8.0 / 8RP 可用"三层保障——已迁至 **[docs/PLATFORMS.md](docs/PLATFORMS.md)**
（2026-12-26 起，随内容累积；使用说明书等处"README 第 9 节"现指向该文件）。
兼容性静态检查已改为**按包目标最低构建号分级**（规则标注 Since=特性可用的构建；目标 MinBuild < Since 才报）：
win8/win8rp=IE10（最严）、win81=IE11（Map/Set 放行）、win10=EdgeHTML 12-18 随 MinVersion（ES6 放行、fetch 需 14393+、async 需 15063+）；
GUI「兼容级别」下拉框与 `-CompatLevel all|off|<构建号>` 可覆盖；并修复单行 JS 文件不被扫描的既有 bug。

## 10. 深度全记录（全平台实测）

完整的历史实测/排障记录已迁至 **[docs/TEST-RECORDS.md](docs/TEST-RECORDS.md)**（2026-12-26 起）。
速览：四平台默认与 -UseWinJS 包实测、应用能力三代映射与全量矩阵、页面/清单踩坑根因、
时间戳副署、导入 VS 工程实测等——新增实测记录请写入该文件。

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
* 应用使用 WinJS 时，本工具链只认可 `tools\platforms.ps1` 登记的三枚随仓库官方框架包（固定文件名/版本/
  SHA256，不联网下载、不伪造替代包；**仅适用于 win81 / win8 / win8rp**——win10 UWP 没有 WinJS
  运行库，不在框架包支持范围）；需要其他 WinJS 版本时必须自行提供对应微软官方签名包并同步更新
  平台档案与清单，且目标机需能安装该框架包（Win8.0 RTM / Win8RP 真机上的框架安装结果仍待确认）。
* 签名时间戳副署需要访问公开时间戳服务器（默认 `http://timestamp.digicert.com`）——断网或
  服务器不可达时启用 `-Timestamp` 的构建会明确报错（不静默降级）；离线构建不传时间戳参数即可。
  时间戳能保证证书过期/吊销后已分发包的签名仍可验证，正式分发建议开启。

## 12. 环境恢复 / 清理

```powershell
tools\uninstall.ps1                                              # 卸载应用
Get-ChildItem Cert:\LocalMachine\TrustedPeople |
  Where-Object Subject -eq 'CN=NoVS JS UWP Demo' | Remove-Item   # 移除信任的测试证书
Remove-Item Cert:\CurrentUser\My\<thumbprint>                    # 移除签名证书（可选）
Remove-Item tools\cert\publishers -Recurse -Force                # 移除按发布者生成的证书文件（可选）
Remove-Item ..\.sdk-ref, dist-ref -Recurse -Force                # 移除对照用的参考工具与产物
## 13. 常见问题排查 / 求助
