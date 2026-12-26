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
│  ├─ check-80compat.ps1       8.x（IE10/IE11 内核）兼容性静态检查（win8/win8rp/win81 构建自动执行）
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
    （`OSMinVersion`/`OSMaxVersionTested`：Win8.0 RTM=6.2.1，Win8RP=6.2.0，8.1=6.3.0），缺了直接报
    `0xC00CE012 内容不完整`；8.1 的 `VisualElements`/`SplashScreen` 在
    `m2:`（`appx/2013/manifest`）命名空间里。生成器已内置，此处留档。
15. **Prerequisites 的版本决定校验架构代次（实测，1.2.2.0 修正）**：`MaxVersionTested=6.2.x`
    的清单里出现 `m2:` 会被拒（“无法识别 appx/2013/manifest 的字段”）。真 8.0 要求
    `MaxVersionTested` 不能超过 6.2.x（写 6.3.0 会 `0x80073CF9/0x8007000D`）。本机 Win10/Server
    对纯 `6.2.1/6.2.1` 的 win8 包**可安装、可激活、可运行**（1.2.1.0/1.2.2.0 实测，loose register
    也可；宿主进入 8.0 兼容模式，UA 为 `MSIE 10.0; Windows NT 6.2; Trident/6.0; MSAppHost/1.0`，
    窄于 1024 时按 320px snapped 显示）。此前记录的“`OSMinVersion=6.2.x` 激活失败 0x80040904、
    本机只能切 win81 代测”来自旧包失败，已作废。win8 模板坚持纯 `6.2.1/6.2.1`；win8rp 模板对照
    Win8 Release Preview 范例使用 `6.2.0/6.2.0`（Appx 2010 命名空间、无 m2: 字段）；win81
    （6.3.0/6.3.0）仍用于 8.1/外链页验证（UA 为 Windows NT 6.3 + MSAppHost/2.0）。
16. **真 8.0 机器部署报 `0x80073CF9/0x8007000D`（数据无效）**（用户实测）：带
    `OSMaxVersionTested 6.3.0` 的包在 8.0 部署栈上打不开——8.0 目标必须用纯
    `6.2.1/6.2.1` 清单（win8 模板已改回），并配合通用 `install.ps1`（构建后随
    `dist\win8\` 交付：导入证书→开发者许可证检查→卸载旧包→安装，失败自动附 `Get-AppxLog` 诊断）。
    另注意：8.0 时代的 VS 工程都带 `resources.pri`（makepri 生成）——若 8.0 日志提示
    PRI 相关错误，需要在装有 SDK 的机器上 `makepri` 一次（全流程唯一绕不开的官方工具）。
17. **“装上但打不开”（8.0 机器，用户实测）的根因：JS 字节码生成失败**。8.0 注册时给
    JS 预编译字节码，事件 543“无法为 2 JS 文件生成字节码”（正好是 devconsole.js/main.js）
    → 应用打不开。根因与 .ps1 坑同源：**无 BOM 的 UTF-8（含中文字符串）被按 ANSI 误读**，
    字节流破坏字符串语法 → 编译失败。修复：`build-signed.ps1` 给全部平台 js/html/css 补
    UTF-8 BOM（已验证包内文件带 BOM）。
18. **PRI 的最终结论**：① 8.0 **接受无 PRI 包**（1.0.0.0 无 PRI 在 8.0 注册成功，实测）；
    ② makepri 28000 生成的 10.0 版 PRI 反而被 8.0 拒绝（`0x80073B1F 未找到 ResourceMap`，
    实测；`/pv 8.0`/`8.1` 也不被 makepri 28000 支持）——**8.0 目标不要打 PRI**；
    ③ 教训：GUI 的 ①/③ 与命令行构建会互相覆盖 src\AppxManifest.xml（竞态曾把 UAP 清单
    打进 8.0 包），全平台构建统一走 `tools\build-signed.ps1 -Platform <平台>`（单命令：清理残留
    PRI/priconfig/旧页 → 目标平台清单（末尾带平台标记）→ 全部 js/html/css 补 BOM → 8.x 目标自动
    check-80compat → 纯 PowerShell `pack.ps1` classic 打包 → signtool 签名 → 逐项自校验包内
    清单/平台标记/版本/关键文件/BOM/无 PRI）。
    另：`makeappx` 已在 2026-12-20 完全退出工具链（打包只用 `pack.ps1`，见 #28）。
19. **Win10 UWP 本地上下文 CSP 拦截内联脚本**：Win10 的 WWAHost 本地页有宿主 CSP
    （`script-src ms-appx: 'unsafe-eval' blob:`），页面里的内联 `<script>`、`onclick=` 内联事件
    全部被拦截且不执行，表现就是“页面打不开/不工作”。修复：页面统一拆成外链
    `css/default.css` + `js/devconsole.js` + `js/main.js`（无任何内联脚本/内联事件），
    注册即工作；win81 与 win10 外链脚本实测正常（前提是 BOM 正确）。1.2.4.0 起 Win8.0/8RP/8.1/10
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
22. **Win8.0 包本机实测（1.2.2.0）**：直接安装当时的 1.2.2.0 win8 包
    并启动——`default-win8.html` 内联页 JS 正常运行（时钟走字、待办增删勾 + localStorage 跨重启保留、
    写条日志、抛个异常被 onerror 捕获且应用不退出、控制台 `1+1`→`2`、重启(F5) 重载）；1200 宽三栏
    （`dist\screenshot-win80-1.2.2.0-1200.png`，该截图控制台存在已知重叠问题），窗口缩到 <1024 时宿主切
    320px snapped 单栏（`dist\screenshot-win80-1.2.2.0-600.png`）。**新踩的坑**：`window.onerror` 返回 `false` 时，
    在 8.0 兼容模式下点“抛个异常”会让 WWAHost 立刻退出（错误来不及落盘，boot-log 无记录）；
    改为记录后 `return true` 吞掉默认终止处理，应用保持运行且控制台/boot-log 都有错误行（1.2.2.0
    内联页版本显示 `default-win8.html:565:9` 文件行号列号；1.2.3.0 外链后为 `js/main.js:72:9`）。
    另：8.1 格式包实机截图 `dist\screenshot-win81.png`（1.2.2.0 时期）。
23. **Win8.0 包 JS 从 HTML 拆出（1.2.3.0，按用户要求先试）**：构建生成的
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
    `default-win8.html` 与 `default.html`——删除专用页及生成逻辑，Win8.0/8RP/8.1/10 全部共用唯一的
    `src\default.html`（外链 `css/default.css` + `js/devconsole.js` + `js/main.js`，脚本位于
    `</body>` 前；`#bootbar` 启动自检横幅保留在共用页顶部，时钟初始化后隐藏；无内联脚本）。
    `new-manifest.ps1` 的 win8 模板 `StartPage` 改为 `default.html`；统一构建入口不再生成
    页面，改为清理旧 `default-win8.html` + 共用页自检（脚本位置/顺序/无内联）+ 包内自检强制
    `default-win8.html` 不存在。本机实测 1.2.4.0：
    - win8 包（6.2.1/6.2.1，无 PRI，30381B）：安装启动正常，`StartPage=default.html`，外部 CSS 生效
      （三栏/snapped 单栏截图 `dist\screenshot-win80-1.2.4.0-1200.png`、`-600.png`），bootbar 自动隐藏，
      boot-log 写入就绪行、时钟走字、待办 2 条勾 1 条跨重启保留，抛异常行号 `@ js/main.js:71:9`
      且 WWAHost 存活；
    - win81 包（`dist\NoVS.JSUWP.Demo_1.2.4.0_neutral.appx`，6.3.0/6.3.0）同样启动正常（UA
      Windows NT 6.3 / Trident 7.0 / MSAppHost 2.0，boot-log/时钟正常）；
    - 控制台两个已知问题在 1.2.4.0 仍复现（代码未动），见 `KNOWN-ISSUES.md`；真 8.0 机器上的结果
      待用户回传（当时交付的 1.2.4.0 win8 包）。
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
      为了绕开 signtool 拒签，构建脚本曾改用 nuget 的 makeappx，`tools` 里也只有
      x64 signtool。本次把 makeappx 完全移除：`tools\makeappx` 不随仓库分发，构建脚本
      改回调用 `pack.ps1 -ZipStyle classic`，签名仍由 `signtool` 完成；另补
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
      - win8 2010 清单（6.2.1/6.2.1，无 PRI）：win8 构建在 64 位与 32 位 PowerShell 各构建一次
        （分别用 signtool x64 / x86 签名；现统一由 `build-signed.ps1 -Platform win8` 生成），
        包均可 `Add-AppxPackage -Path` 安装（SignatureKind=Developer,
        Status=Ok），启动 WWAHost 存活、boot-log 写就绪行；
      - win10（UAP）与 win81（appx/2010+m2）：`build-signed.ps1` 构建出 classic 签名包，
        win81 包本机安装启动成功；win10 classic 签名包在临时目录测试安装启动成功；
      - `sign.ps1 -Package` 在 32 位 PowerShell 下自动选 `tools\signtool\x86\signtool.exe` 并签名成功，
        64 位下自动选 x64 成功。
    - **ia32 工具链实现**：新增 `tools\arch.ps1`（`Get-NovsHostArch`：`[IntPtr]::Size -eq 4` → x86；
      `Find-NovsSigntool`：按架构取 `tools\signtool\<arch>\signtool.exe`）；`build-signed.ps1` /
      `sign.ps1` 全部改为架构感知；`sign.ps1 -FetchSigntool` 现在同时铺好
      x64+x86 的 signtool（只复制 `signtool.exe` + `*.dll`），并用 PS3 可用的 `.NET ZipFile` 兜底解压。
      `gui.ps1` 的打包按钮标签同步去掉 makeappx 字样。`.sdk-ref` 只作历史参考，脚本不再引用它。
    - 真 32 位 OS / 真 Win8.0 x86 上尚未实测（本机仅在 x64 Windows 的 WOW64 32 位 PowerShell 中实跑
      x86 signtool 与脚本）；详见第 6 节 “ia32 / x86 签名工具与开发环境”。真 8.0 机器上 classic 结构
      的安装/运行仍待最终确认（历史 1.0.8.x classic 包曾在真 8.0 安装成功）。
29. **1.2.8.0：统一全部平台流程 + 生成文件末尾平台标记 + Win8 Release Preview 支持（2026-12-23）**
    - **统一流程**：所有平台只保留 `tools\build-signed.ps1 -Platform win10|win81|win8|win8rp` 一个构建入口，
      输出统一到 `dist\<平台>\`（appx、dev.cer、install.ps1、dump-logs.ps1、测试指引.txt）。
      Windows 8.0 / Win8RP 不再有独立构建脚本、独立安装/诊断脚本或专用交付目录；
      `tools\install.ps1`、`tools\dump-logs.ps1` 为通用脚本（管理员检查、证书导入 TrustedPeople、
      certutil 兜底、开发者许可证检查、卸载同名旧包、安装本目录最新 appx；失败自动输出
      Get-AppxLog/TWinUI/AppModel 日志；dump 输出桌面 `novs-diag.txt`），兼容 Windows 8 自带
      PowerShell 3.0（路径解析、Get-CimInstance 失败退回 Get-WmiObject、无 PS5 专有语法），
      也覆盖 README / 使用说明书 / 测试指引 中描述的所有平台。
    - **平台标记**：`new-manifest.ps1` 在生成的 `src\AppxManifest.xml` 末尾（`</Package>` 之后）追加
      `<!-- NOVS-PLATFORM: <平台> -->`；`build-signed.ps1` 生成的 `测试指引.txt` 末尾追加
      `# NOVS-PLATFORM: <平台>`；清单生成后、打包签名后与包内清单自检均校验该标记
      （`Get-NovsXmlPlatformMarker`/`Test-NovsPlatformMarker`，定义在 `platforms.ps1`）。
    - **Win8RP 支持**：`platforms.ps1` / `new-manifest.ps1` / `build-signed.ps1` / `gui.ps1` 新增
      `win8rp`。清单对照桌面 Win8RP 范例（AT&T Communication Manager 2.0.2.42，OS
      `6.2.8400.0 winmain_win8rc`）：`appx/2010/manifest` + `xmlns:build` +
      `IgnorableNamespaces="build"`、`Prerequisites` 6.2.0/6.2.0、`Identity` 带
      `ProcessorArchitecture="neutral"`、`Properties` 含 `Description`、2010 版 `VisualElements`
      （Logo/SmallLogo/DefaultTile/SplashScreen）、`Resources/Resource Language="en-us"`、无 PRI；
      `-UseWinJS` 时声明 `Microsoft.WinJS.1.0.RC` MinVersion `1.0.8377.0`。
    - **实测（2026-12-23，本机 Server 2022 x64，PowerShell 5.1）**：`build-signed.ps1` 以 1.2.8.0
      构建 win8rp / win8 / win81 / win10 全部 exit 0（共用页/BOM/清单/平台标记/8.x 兼容检查/包内自检
      全过；包大小约 30 KB：win8 30591B、win8rp 30551B（x64 签名；另一次 x86 签名构建为 30552B）、
      win81 30391B、win10 30324B；签名时间等差异会使字节数有 1–4 字节浮动）。用各 `dist\<平台>\install.ps1` 依次安装四个包均成功（Status=Ok、
      SignatureKind=Developer），启动后 WWAHost 存活、`boot-log.txt` 均写入 devconsole 就绪行；
      截图核对运行时 UA：win8 / win8rp 为 `MSIE 10.0; Windows NT 6.2; Trident/6.0; MSAppHost/1.0`，
      win81 为 `Windows NT 6.3 ... Trident/7.0 ... MSAppHost/2.0`，win10 为 `Windows NT 10.0 ...
      MSAppHost/3.0`；三栏布局、时钟、控制台正常（页面/JS 未改动）；页面地址
      `ms-appx:///novs.jsuwp.demo/default.html`。WOW64 32 位 PowerShell 下
      `build-signed.ps1 -Platform win8rp -Version 1.2.8.0` 自动选 x86 signtool 构建通过，
      产出的 x86 签名包同样安装启动成功。
    - **真机边界（如实说明）**：本机是 Server 2022 现代 `wwahost.exe` 在 6.2.x 清单下进入兼容模式，
      不是 8.0 RTM / Win8RP 的 IE10 宿主。真 Windows 8.0 RTM 上共页外链版的最终验证、真 Windows 8
      Release Preview（6.2.8400）上的首次验证（含无 PRI 清单是否被 RP 部署栈接受、WinJS RC 框架
      依赖场景）仍需用户真机回传；`tools\deploy-remote.ps1` 未在本环境实测。
30. **1.2.9.0：WinJS 改为随交付携带官方框架包（`deps\`）+ `install.ps1` 按需安装（2026-12-23）**
    - **背景与决策**：真实 JS UWP 应用若使用 WinJS，惯例是页面用 `//Microsoft.WinJS.*/js/base.js`
      框架引用、清单声明 `PackageDependency`，而不是把 WinJS 库拷进工程。旧版 `get-winjs.ps1`
      “从已装框架包提取库文件到 `src\WinJS` 做内置拷贝”的方案已废弃（会伪造“无依赖”假象且与平台清单不符）。
      现在应用不用 WinJS 时（默认 `useWinJS=false`）清单不声明依赖、交付目录无 `deps\`；
      应用真的使用 WinJS 时由构建校验并携带微软官方 `.appx`，目标机缺失/过旧时 `install.ps1` 先自动安装。
    - **官方包单一来源**：`tools\platforms.ps1` 顶部定义
      `$WinJSOfficialPublisher = 'CN=Microsoft Corporation, O=Microsoft Corporation, L=Redmond, S=Washington, C=US'`，
      每个支持 WinJS 的平台 `WinJSPackage` 含 `Name/Version/File/Sha256/Publisher`：
      win8 → `Microsoft.WinJS.1.0` `1.0.9200.20789`（SHA256 `3A8E241DF7A176814262CC255B3A5336176969CEF08AD2C2726815AB6F4CF08F`）；
      win81 → `Microsoft.WinJS.2.0` `1.0.9600.17018`（SHA256 `550AE3BD8714F8237DC09AEDCED93E05EEF93EBBB096049BAB8CCEED060107D2`）；
      win8rp → `Microsoft.WinJS.1.0.RC` `1.0.8377.0`（SHA256 `C0B7784F459BE8F0F717691415F604FBFA28E34867BF3C92564CE2F113045C81`）。
      三枚官方包固定放在 `tools\WinJS\`（均 Microsoft 签名、`neutral`、`Framework=true`）。
      **更正（见 #31）**：win10 UWP 没有 WinJS 运行库，不设 `WinJSPackage`。
    - **校验与获取**：新增 `tools\winjs.ps1`（`Get-NovsAppxManifestText` / `Get-NovsManifestDependencyList` /
      `Get-NovsInstalledAppxVersion` / `Get-NovsFileSha256` / `Test-NovsWinJSPackage` /
      `Find-NovsFrameworkPackageCandidate` / `Install-NovsFrameworkDependencies`）。
      `Test-NovsWinJSPackage` 校验文件存在、SHA256 与档案一致、包清单 Identity
      Name/Version/ProcessorArchitecture=neutral/Publisher、`Properties/Framework=true`、`AppxSignature.p7x` 存在、
      系统支持时 Authenticode 有效且签名者与 Microsoft 发布者一致；SHA256 用 .NET 实现（不依赖 PS4+ 的
      `Get-FileHash`，PS3 可用），`Get-AuthenticodeSignature` 先 `-LiteralPath` 失败回退 `-FilePath`。
      `get-winjs.ps1` 逐平台列出校验结果与本机已安装版本，`-Install` 用 `Add-AppxPackage -Path` 安装缺失/过旧项。
    - **清单与构建**：`new-manifest.ps1` 的 `MinVersion` 固定等于平台官方包版本；
      `-WinJSMinVersion` 仅保留兼容，显式传入必须等于档案版本，否则报错。
      `build-signed.ps1 -UseWinJS` 先校验官方包（失败即停），再生成依赖、自检清单依赖唯一且一致，打包签名后
      复制官方包到 `dist\<平台>\deps\` 并复核 SHA256；未启用（且 `project.json` 的 `useWinJS=false`）时清单不得含
      `PackageDependency`、清理旧 `deps\`，若页面仍引用 `//Microsoft.WinJS.*` 则警告；若残留 `src\WinJS` 且被
      `/WinJS/` 引用会报错要求迁移，未被引用则自动清理；包内自检禁止出现 `WinJS/js/base.js`。
      `project.json` 默认 `platform=win10`、`version=1.2.9.0`、`useWinJS=false`；`-UseWinJS` 回写 true，
      `-UseWinJS:$false` 回写 false，不传沿用现有值。GUI 勾选框/提示同步该方案
      （win10 时勾选框禁用并强制 false，见 #31）。
    - **目标机安装**：`install.ps1` 自包含（不依赖 `winjs.ps1`），从 appx 内 `AppxManifest.xml` 解析
      `PackageDependency`：`Get-AppxPackage` 查已装版本，已满足直接跳过；缺失/过旧则在 `-DepsDir`（默认脚本旁
      `deps\`）与 appx 所在目录 `deps\` 中找同名且版本 >= `MinVersion` 的 `.appx`，`Add-AppxPackage -Path`
      安装并验证满足后再继续安装应用；找不到则抛错并提示整目录拷贝或先装官方包；清单无依赖时打印
      “未声明框架依赖（无 PackageDependency），跳过 WinJS 框架包检查”。`register.ps1`（loose）与
      `sign.ps1 -Install` 同样在读清单依赖后按需从 `tools\WinJS\` / 包旁 `deps\` 安装；`import_vs.ps1`
      遇到工程内 `/WinJS/` 给出迁移提示。
    - **pwsh 7 回退修复**：PowerShell 7 下调用 `powershell.exe` 时，不能把 `@PSBoundParameters` 直接 splat 给
      native 命令（switch 会被转成字符串，触发 `ParameterArgumentTransformationError`）。`get-winjs.ps1` /
      `register.ps1` 改为显式拼接 `$fwd` 字符串/开关数组再 `& powershell.exe @fwd`（含 `-Platform`/`-Install`、
      `-Src`/`-Launch`/`-AnyVersion`）；仅含字符串参数时 splat 可用。本机无 pwsh，未在真 pwsh 7 下运行，
      仅按 sysnative 参数转发规则修复并做 PS 5.1 回归。
    - **实测（2026-12-23，本机 Server 2022 x64，PowerShell 5.1）**：
      - **默认交付（`useWinJS=false`）**：四平台 `build-signed.ps1 -Platform <平台> -Version 1.2.9.0` 全部 exit 0，
        包约 30 KB（win10 30328B、win81 30392B、win8 30589B、win8rp 30555B），交付目录仅 appx/dev.cer/install.ps1/
        dump-logs.ps1/测试指引.txt、无 `deps\`，包内清单无 `PackageDependency`；四平台分别执行 `dist\<平台>\install.ps1`
        安装成功（Status=Ok、SignatureKind=Developer），均打印“未声明框架依赖（无 PackageDependency），跳过 WinJS
        框架包检查”，启动后 WWAHost 存活、boot-log 仅写 devconsole 就绪行（不出现 WinJS 行），四平台截图
        `dist\screenshot-<平台>-1.2.9.0-default.png`。
      - **启用 WinJS（`-Platform <平台> -UseWinJS -Version 1.2.9.0`）**：win81 / win8 / win8rp 三平台
        构建全部 exit 0，清单声明对应 `PackageDependency`，交付目录 `deps\` 携带对应官方包并复核 SHA256；
        安装启动成功，运行时页面通过 `//Microsoft.WinJS.*/js/base.js` 实际加载框架，应用内运行环境表显示
        “WinJS 框架 已加载：WinJS.Promise.as 可用”（8.x 平台截图 `dist\screenshot-<平台>-1.2.9.0-winjs.png`；
        win10 的同名旧截图对应初版错误方案，已随 #31 更正作废）。
        **win81 自动安装分支实测**：先卸载本机 `Microsoft.WinJS.2.0`，执行 `dist\win81\install.ps1` 时脚本从
        `deps\` 安装 `Microsoft.WinJS.2.0 1.0.9600.17018` 后再安装应用并启动成功；win8 / win8rp 的 WinJS 变体
        同样安装启动成功（本机已预装 `Microsoft.WinJS.1.0 1.0.9200.20789` / `1.0.8377.0`，走“已满足”分支）。
        （初版曾给 win10 也声明 `Microsoft.WinJS.1.0` 并在本机装包测试——该做法基于错误假设，
        已按 #31 更正：win10 拒绝 `-UseWinJS`。）
      - **边界**：win8/win8rp 的“目标机缺失/过旧 → install.ps1 从 deps\ 自动安装”分支未逐平台实测
        （仅 win81 实测；三枚官方包在本机 `tools\get-winjs.ps1` 均显示 Valid 且已安装）；无真 Windows 8.0 RTM /
        Win8RP 机器，真 8.0/8RP 上的框架包安装与 WinJS 页面加载待用户回传；无真 pwsh 7 环境。
        `tools\*.ps1` AST 语法检查、BOM 全量检查、`check-80compat.ps1`、`gui.ps1 -SelfTest` 均通过。
31. **1.2.9.0 更正与新增：UWP 没有 WinJS 运行库（win10 拒绝框架依赖）+ 签名公开时间戳副署（2026-12-23）**
    - **UWP 无 WinJS 运行库（业务事实更正）**：WinJS 1.0 / 2.0 官方框架包是 Windows 8 / 8.1 商店应用
      时代的框架；Windows 10/11 UWP **不存在** WinJS 运行库/框架包，UWP 清单声明 `Microsoft.WinJS`
      依赖是错误方案（1.2.9.0 初版曾给 win10 声明 `Microsoft.WinJS.1.0` 并在本机装包“成功”——
      那只是本机恰好装有该 8.x 框架包的兼容宿主行为，不代表 UWP 事实）。据此更正：
      - `tools\platforms.ps1`：win10 档案移除 `WinJSPackage`，新增 `SupportsWinJS=false` 与
        `WinJSUnsupportedReason`；win81/win8/win8rp 显式 `SupportsWinJS=true`；新增
        `Get-NovsWinJSPlatforms`；`Get-NovsWinJSPackageInfo` 对 win10 报错。
      - `new-manifest.ps1 -Platform win10 -UseWinJS` → 明确报错（写清单前拒绝）；8.x 的依赖只写
        `Name` + `MinVersion`（不再有 win10 `Publisher` 分支）。
      - `build-signed.ps1`：win10 + `useWinJS=true`（含从 WinJS 平台切回时的残留）在写 `project.json`
        之前报错，提示传 `-UseWinJS:$false` 归位；8.x 的清单/包内依赖校验同步简化。
      - `get-winjs.ps1`：默认只校验 win81/win8/win8rp；`-Platform win10` 明确报错。
      - `gui.ps1`：平台选 win10 时“使用 WinJS 框架依赖”勾选框禁用并强制 false，平台提示注明
        “UWP 没有 WinJS 运行库”。
      - `import_vs.ps1`：按 VS 工程根命名空间区分提示——UWP 工程保留/建议本地 WinJS JS 库
        （UWP 无框架包），8.x 工程维持框架引用迁移提示；UWP 清单含 `Microsoft.WinJS` 依赖时警告删除。
      - UWP 应用确实要用 WinJS 的唯一方式：**随应用本地打包 WinJS JS 库**（如 WinJS 4.x 开源版），
        清单不声明任何 WinJS 依赖。
    - **签名公开时间戳副署（新增）**：`tools\arch.ps1` 新增 `Get-NovsDefaultTimestampServer` /
      `Resolve-NovsTimestampSetting` / `Get-NovsSigntoolSignArguments` / `Invoke-NovsSigntoolSign`；
      `sign.ps1` / `build-signed.ps1` / `gui.ps1` / `deploy-remote.ps1` 新增 `-Timestamp`（默认公开服务器
      `http://timestamp.digicert.com`）与 `-TimestampServer <url>`（自定义并启用）：
      - 实现为 signtool `/tr <url> /td sha256`（RFC 3161）；失败自动回退兼容 `/t <url>` 重试一次；
        两种都失败时明确报错（含两次退出码与输出），不静默产出无时间戳包。
      - 不传时间戳参数时保持裸签名、不联网（与旧行为一致）。
      - GUI 新增“签名加时间戳（RFC 3161）”勾选框 + 时间戳服务器输入框（默认
        `http://timestamp.digicert.com`），④ 打包与 ⑤ 签名并安装都会透传。
      - **实测（本机 Server 2022，PowerShell 5.1）**：
        `build-signed.ps1 -Platform win8 -UseWinJS -Timestamp` → exit 0，
        `Get-AuthenticodeSignature` 显示 `TimeStamperCertificate=CN=DigiCert SHA256 RSA4096 Timestamp
        Responder 2026 1`、Status=Valid；
        `build-signed.ps1 -Platform win10 -UseWinJS:$false -Timestamp` → exit 0，时间戳证书同样非空；
        `-TimestampServer http://127.0.0.1:9/ts`（不可达）→ RFC 3161 与兼容 `/t` 均报
        "timestamp server either could not be reached"，脚本明确报错退出（exit 1），副本包保持原签名不被破坏。
      - **边界**：真实部署环境若走代理/防火墙，需放行到时间戳服务器的 80/443；`/t` 回退仅在
        RFC 3161 失败后触发（本机 digicert 两种模式均直接成功，回退路径经失败注入验证到
        “两次都失败报错”为止，未实测“RFC3161 失败但 /t 成功”的服务器组合）。
32. **1.2.9.0：修改发布者 → 自动生成匹配主题的签名证书（2026-12-23）**
    - **背景**：侧载安装要求“签名证书主题 == 清单 Identity Publisher”（不一致安装报
      签名/发布者不匹配）。此前改发布者需要用户自己用 New-SelfSignedCertificate 造同主题证书并
      替换 `tools\cert\dev.pfx`——现在自动化。
    - **实现**：新增 `tools\certmgmt.ps1`（PS3 兼容）：
      `Get-NovsDefaultPublisher` / `Get-NovsCertSlug`（发布者 → 文件系统安全 slug + SHA256 前 8 位防碰撞）/
      `Get-NovsCertPaths` / `Get-NovsSigningCertificate`。证书按发布者管理：默认发布者
      `CN=NoVS JS UWP Demo` 沿用 `tools\cert\dev.pfx/dev.cer`（向后兼容）；其他发布者独立存放
      `tools\cert\publishers\<slug>-<hash8>.pfx/.cer`（同一发布者稳定复用，不同发布者互不覆盖）。
      解析顺序：pfx 文件存在 → 复用；`Cert:\CurrentUser\My` 有同主题且带私钥的证书 → 导出复用；
      都没有 → `New-SelfSignedCertificate` 新建（`-Type Custom` + Code Signing EKU，失败退回
      `CodeSigningCert`——与 sign.ps1 历史行为一致）再导出。
    - **接入点**：`build-signed.ps1` 读取**本次生成清单的 Identity Publisher**（`-Publisher` 参数可
      覆盖，不写回 project.json），经 `Get-NovsSigningCertificate` 解析证书后签名，交付目录
      `dev.cer` 随之使用对应发布者的 .cer；`测试指引.txt` 的证书发布者说明改为
      `__PUBLISHER__` 占位按实际值填充。`sign.ps1` 不传 `-Subject` 时自动取包清单发布者为主题，
      显式传入且与清单不一致时警告。GUI 底部提示注明“修改发布者后构建/签名会自动生成匹配主题的签名证书”。
    - **实测（本机 Server 2022，PowerShell 5.1）**：
      - `build-signed.ps1 -Platform win10 -Publisher 'CN=NoVS PubTest'` → exit 0：清单
        `Publisher="CN=NoVS PubTest"`、自动创建证书（`Source=created-new`，存于
        `tools\cert\publishers\CN=NoVS_PubTest-42fc9fa5.pfx`）、signtool `Successfully signed`，
        `project.json` 的 publisher 不被改写；`certmgmt.ps1` 单元验证：路径解析（默认/自定义）、
        首次创建→导出、二次调用 `Source=file` 幂等复用。
      - `sign.ps1 -Subject` 与包清单发布者不一致 → 正确警告；`get-winjs.ps1`/GUI 回归正常。
      - **本沙箱环境边界（如实记录）**：本环境对 **2026-12-23 当天新建的密钥容器**存在异常——
        signtool 跨进程/跨调用使用当天新建的密钥会报 `SignerSign() failed (0x8007000B)`（对
        CNG（New-SelfSignedCertificate）与 CAPI（certreq AT_SIGNATURE）皆然，x64/x86、pfx 与
        `/sha1` 库路由一致），而 12/19 创建的 `dev.pfx` 密钥一切正常，.NET（RSACng）对当天新钥
        签名正常，密钥容器文件 ACL/属主/证书结构（扩展字节级）与旧证书完全一致。同一调用内
        “建证书→签新鲜包”（即 build-signed 的实际流程）已实测成功。真实机器上
        New-SelfSignedCertificate 代码签名证书是 VS 的标准做法，预期无此限制；**单独重签已有
        发布者证书包的场景（GUI ⑤ / `sign.ps1`）待用户真机验证**。
    - **证书管理**：所有发布者的证书都在当前用户库 `Cert:\CurrentUser\My`（主题=发布者）+ 项目内
      pfx/cer 文件双份；清理方式见第 12 节。pfx 密码统一 `novs`。
    - **证书过期自动续期（2026-12-23 补充）**：证书 `NotAfter <= 当前时间` 即视为过期——
      pfx 过期时先归档为 `*.expired.pfx/.cer`（保留旧钥便于验证历史包）再重新生成；
      库内过期证书直接跳过不导出；**30 天内到期仅警告**（不自动换证，避免破坏已分发且未加
      时间戳包的信任链——正式分发建议 `-Timestamp`，时间戳可让过期前签名的包长期可验证）。
      pfx 存在但密码不匹配时明确报错（不换证）。实测：过期库证书 → 跳过并新建（Source=created-new）；
      过期 pfx → 归档 + 重生成（`*.expired` 存在、新证书有效期 3 年）；20 天到期 → 警告 + 复用
      （Source=file 未换证）；密码不匹配 → 明确报错。
33. **1.2.9.0：控制台日志复制 / 输入行粘贴收尾（2026-12-25）**
    - **背景**：为 `src` 示例程序加入控制台复制/粘贴后，最终检查发现几处边界：WWAHost 对 `<input>`
      不弹原生右键菜单（此前“宿主原生提供”的记录有误）、WinRT 剪贴板未 `flush()` 时应用退出可能
      丢失内容、折叠光标被当成“选中了一行”、`selectNodeContents` 拖到行边界多算一行、空剪贴板
      粘贴静默无提示。
    - **实现（`src\js\devconsole.js`）**：
      - 输入行自绘右键菜单 `#dc-menu`（粘贴 / 全选 / 清空）：`mousedown(button=2)` 与
        `contextmenu` 双触发；一次性 document `click` 点菜单外关闭，输入框 `keydown` 处理 Esc；
        `position: fixed` 并自动避开视口右/下边缘。
      - 粘贴四级回退：WinRT `Clipboard.getContent().getTextAsync()` → `window.clipboardData.getData`
        → `navigator.clipboard.readText()` → `document.execCommand('paste')`；没文本写
        `剪贴板中没有文本。`，读取被拒写 `粘贴失败：…请用 Ctrl+V。`。
      - 复制：WinRT `Clipboard.setContent` 后调用 `Clipboard.flush()`（失败忽略）；日志行定位改用
        `getRangeAt(0)` 的起止容器（取不到才退回锚点/焦点），`selectNodeContents` 终点 `offset-1`；
        `sel.isCollapsed` 返回 null 按“无选区”复制全部；空日志不覆盖剪贴板并写提示。
      - 文档同步更新：`使用说明书.md` 2.2 节、`README.md` 第 7 节、`KNOWN-ISSUES.md` 第 10 节、
        `tools\test-guide-template.txt`（新增复制/粘贴验收项）；四平台 `dist` 包重建。
    - **实测（本机 Server 2022，UIAutomation + 真实右键/点击 + WinForms 剪贴板，25/25 通过）**：
      全选+复制为 7 行 467 字符（CRLF=6、孤立 LF=0）；选中两行只复制 2 行 135 字符；折叠光标复制
      全部 11 行 1120 字符；空日志复制不改剪贴板；右键菜单三项可用（粘贴 `'PASTE_OK'` → `[ret] PASTE_OK`、
      全选后键入 `2+3` → `[ret] 5`、清空后为空）、Esc 与点菜单外均关闭、空剪贴板提示
      `剪贴板中没有文本。`、`Ctrl+V` 仍可用；真实点击复制后强制结束 WWAHost，系统剪贴板内容保持；
      `check-80compat.ps1`、`gui.ps1 -SelfTest` 通过；四平台签名包内 4 个源文件 SHA256 与 `src`
      完全一致；win10 包经 `install.ps1` 安装成功（Status=Ok）。
    - **边界**：真实鼠标/剪贴板/UIA 验证在 Server 2022 的 WWAHost（IE/Trident 内核）完成；真
      Win8.0/8.1 与 Chromium 浏览器本轮未重跑（无真机/本机无独立浏览器），所用 DOM API 均为 IE9+
      支持，待真机/浏览器最终确认。
34. **1.2.9.0：真 Win8.0 再次无法运行——`'use strict'` 下的块内函数声明（2026-12-25，已修复）**
    - **根因**：`src\js\devconsole.js` 顶层 `'use strict'`；本轮 `selectionLineRange()` 里新增的
      `function lineIndex(...)` 写在了 `try { ... }` 块内。ES5 严格模式禁止在 `try/if/for` 等块内
      声明函数，真 Win8.0 的 IE10 解析时直接报语法错误，整个 `devconsole.js` 一行都不执行；
      Server 2022 的 6.2 兼容宿主引擎较新会放行，所以 25/25 运行时测试和旧 `check-80compat.ps1`
      都没发现。
    - **修复**：把 `lineIndex()` 移到 `selectionLineRange()` 函数体顶层（仍是合法的嵌套函数声明），
      逻辑不变；`tools\check-80compat.ps1` 新增 `Get-JsBlockFunctionFindings` 词法扫描（跳过注释/
      字符串/正则，区分函数声明与函数表达式、函数体顶层嵌套函数），拦截非函数体块内的具名
      `function` 声明并补充 `with` 规则；回归用例 `bad_try/bad_if/bad_for` 均 exit 1、合法样例与
      `src` 均 exit 0；`使用说明书.md` 3.5/5 节、`tools\test-guide-template.txt` 同步更新。
    - **验证（2026-12-25）**：JScript 5.8 解析 `devconsole.js`/`main.js` 通过；全部 `tools\*.ps1`
      AST/BOM 与 `src` BOM 检查通过；`check-80compat.ps1`、`gui.ps1 -SelfTest` 通过；四平台
      `build-signed.ps1 -Version 1.2.9.0` 全部 exit 0，包内 4 个源文件 SHA256 与 `src` 完全一致且
      带 BOM，四包签名 Valid、无 PRI/`deps\`，清单与 `测试指引.txt` 平台标记正确；`project.json`
      最终保持默认 win10/1.2.9.0/useWinJS=false/MinVersion=10.0.10240.0。**用户真机复测已确认修复**。
    - **边界**：本机无真 Win8.0 RTM 机器，Server 2022 兼容宿主不能替代真 IE10 解析器；旧
      `dist\win8` 包（改动前构建）仍是坏包，需用本次重建后的包重新安装。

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
```
