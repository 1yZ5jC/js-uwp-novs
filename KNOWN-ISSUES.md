# 已知问题（修复记录）

> 记录时间：2026-12-20（本机 Win8 兼容模式 WWAHost / MSAppHost 1.0 实测）；2026-12-23 更新到 1.2.9.0。
> 原计划：控制台的两个问题先记下、后续再修。**两个问题均已在 1.2.6.0 修复并复测通过**；
> 附录里的演示轮换问题与控制台隐藏后无法重开的入口问题在 **1.2.7.0** 修复/新增。
> 验证环境：本机（Server 2022）用统一构建 `tools\build-signed.ps1` 生成的 1.2.9.0 四平台签名包，
> 通过各 `dist\<平台>\install.ps1` 安装（win8：`dist\win8\`，appx/2010，6.2.1/6.2.1；win8rp：
> `dist\win8rp\`，appx/2010 + build，6.2.0/6.2.0；win81：6.3.0/6.3.0；win10：UAP）。
> win8 / win8rp 宿主进入 8.x 兼容模式（UA `MSIE 10.0; Windows NT 6.2;
> Trident/6.0; MSAppHost/1.0`，视口 1200 × 900；缩到 616px 窗口时宿主切 320px snapped 单栏）；
> 另在 win81 / win10 包上做了同样复测。1.2.9.0 新增 WinJS 官方框架包方案（默认不声明依赖，
> `-UseWinJS` 时校验并携带官方包到 `dist\<平台>\deps\`，`install.ps1` 按需先装；**仅适用于
> win81 / win8 / win8rp——Windows 10/11 UWP 没有 WinJS 运行库，win10 拒绝框架依赖**，见第 7 节；
> 同节另含签名公开时间戳副署实测）。
> 历史截图见 `dist\screenshot-win80-1.2.7.0-*.png`、`dist\screenshot-*-1.2.8.0.png`。

## 1. devconsole 回车求值后，IE 默认行为点中“清空”按钮，控制台显示被清空 —— ✅ 已修复（1.2.6.0 复测通过）

**原现象**：在右下角控制台输入表达式（如 `1+1`）按回车后，求值本身成功，但日志区立刻变空；
`boot-log.txt` 仍能正常看到 `[cmd] › 1+1` 与 `[ret] 2`。之后每条命令的 `[cmd]` 在 `eval` 执行时
都是日志区唯一的子节点，历史日志全部消失。

**根因**：输入框不在 `<form>` 内，回车 keydown 分支没有 `ev.preventDefault()`；IE10 兼容宿主仍执行
隐式默认按钮激活，命中控制台面板内的“清空”按钮（`btnClear`，`logArea.textContent = ''`）。
按钮也没有写 `type="button"`（默认是 submit 语义）。

**修复（1.2.5.0 起；1.2.6.0 收尾复测）**：
- `src/js/devconsole.js`：输入框 `keydown` 的 Enter 分支先 `ev.preventDefault()` + `ev.stopPropagation()`
  （空输入也拦）；新增 `keypress` 阶段 Enter 兜底拦截；`el()` 创建 `button` 时强制 `type="button"`
  （`e.type` 与 `setAttribute` 双保险）。
- 修复后实测（win8 兼容宿主）：
  - 回车求值 `1+1` 后日志区保留全部历史，并追加 `[cmd] › 1+1`、`[ret] 2`；再求值 `location.href`
    与长中文表达式，历史继续累积，没有出现 `dc-btn` 被触发的清空；
  - 空输入直接回车：日志区保持不变；
  - 主动点“清空”按钮仍能清空（1.2.6.0 实测），之后新写入/求值正常；
  - `boot-log.txt` 持续记录 `[cmd]` / `[ret]`；
  - win10（UA MSAppHost/3.0）与 win81（UA MSAppHost/2.0）包同样复测通过；1.2.7.0 再次回归通过。

## 2. Win8 兼容宿主下日志行高/流式布局错乱（文字重叠）—— ✅ 已修复（1.2.6.0）

**原现象（1.2.2.0–1.2.5.0 的 win8 包）**：控制台出现
`已就绪（自动换行 2 行）→ 示例 console.log（单行）→ 演示异常（自动换行 2 行）` 等组合时，
多行日志与相邻单行日志文字重叠。1.2.5.0 曾尝试把 `fmt` 改为单行 JSON、`oneLine()` 转义换行、
日志行改 `float` 时间戳 + 块级正文 + `overflow:hidden; zoom:1`，**1.2.5.0 实测仍复现**。

**真正根因（1.2.6.0 定位）——CSS 类名冲突**：
- `write()` 生成行类名 `'dc-line dc-' + kind`，当 `kind === 'log'`（`console.log`）时得到
  `dc-line dc-log`；
- 而日志滚动区容器也叫 `.dc-log`，CSS 规则是
  `.dc-log { position: absolute; left: 0; right: 0; top: 35px; bottom: 37px; overflow-y: auto; padding: 8px 10px; ... }`；
- IE10 兼容宿主下 `console.log` 行同时命中容器规则 → 该行变成 `position: absolute`，脱离文档流，
  定位到面板 `top:35px` 并撑到 `bottom:37px`，**盖在正常文档流的日志区上方**；其 `.dc-line`
  计算高度约 248–264px，而内部 `.dc-body` 仅 14px。其余行（info/warn/error/cmd/ret）没有同名容器
  规则，仍是 `position: static` 正常堆叠——所以表现为“与相邻行组合有关”的偶发重叠。
- 1.2.5.0 对有换行/无换行的格式调整都未触及这个根因。

**定位证据（1.2.5.0 包内 DOM 探针，修复前）**：
```
[0,"dc-line dc-info","static","28.1px"]
[1,"dc-line dc-log","absolute","248px"]   ← 唯一非 static 的行（console.log）
[2,"dc-line dc-info","static","14.05px"]
...
```

**修复（1.2.6.0）**：
- `src/js/devconsole.js`：行类型类名加独立前缀——`'dc-line dc-k-' + kind`
  （`dc-k-log / dc-k-info / dc-k-warn / dc-k-error / dc-k-debug / dc-k-cmd / dc-k-ret`）；
- `src/css/default.css`：配色选择器同步改为 `.dc-k-info .dc-body` 等；滚动区容器改名 `.dc-logarea`
  （不再与任何行类型同名）；保留 1.2.5.0 已验证可用的逐行布局（块级 `.dc-line` + 浮动 `.dc-time`
  + 块级 `.dc-body` + `word-wrap: break-word`，写入前 `oneLine()` 单行化），并修正了误导性的注释。

**1.2.6.0 复测（win8 兼容宿主，1200 × 900）**：所有行 `position: static`，逐项满足
`下一行.offsetTop ≥ 上一行.offsetTop + 上一行.offsetHeight`；`__ov()` 返回 `[]`（0 处重叠）。
1.2.7.0 在加入 `warn` 与更多轮换日志后再次探针（`__g()`）：
```
[0,"dc-k-info","static",10,28]   就绪（2 行）
[1,"dc-k-log","static",40,14]    console.log
[2,"dc-k-info","static",56,14]   console.info
[3,"dc-k-warn","static",72,14]   console.warn
[4,"dc-k-error","static",88,28]  console.error（2 行）
[5,"dc-k-cmd","static",118,14]   [cmd] › 1+1
[6,"dc-k-ret","static",134,14]   [ret] 2
[7,"dc-k-cmd","static",150,28]   长中文 cmd（2 行）
[8,"dc-k-ret","static",181,28]   长中文 ret（2 行）
[9,"dc-k-cmd","static",211,42]   探测表达式 cmd（3 行）
[10,"dc-k-ret","static",255,14]  探针返回值
...
```
所有行 `static`、无重叠，`__ov()` 返回 `[]`；win10 / win81 包同场景正常。

## 3. 附录：顶栏“写条日志”只循环一次 log 后一直重复 info —— ✅ 已修复（1.2.7.0）

**原现象**：连续点“写条日志”，第一次输出 `示例 console.log：{"ok":true,"n":1}`，之后每次都输出
`示例 console.info`，`console.warn` / `console.error` 示例永远轮不到。

**根因**：`main.js` 的 `initButtons()` 里 `demoIndex` 只在 `console.log` 的 demo 里
`++demoIndex`；第一下点完 `demoIndex` 停在 1，之后 `demos[demoIndex % demos.length]` 永远取到
`demos[1]`（info）。

**修复（1.2.7.0）**：进入点击回调先 `var n = demoIndex++;`，按 `n` 选 demo；`console.log` 的
payload 用 `{ ok: true, n: n + 1 }`。连续点击依次输出：
`log {"ok":true,"n":1}` → `info` → `warn` → `error` → `log {"ok":true,"n":5}` → …

**复测（win8 兼容宿主）**：连点 4 次“写条日志”，boot-log 与屏幕依次为
`[log] 示例 console.log： {"ok":true,"n":1}`、`[info] 示例 console.info：…`、
`[warn] 示例 console.warn：…`、`[error] 示例 console.error：payload 是一个对象 {"code":42,"host":"WWAHost"}`
（4 种颜色/行类型齐全，无重叠）；win10、win81 包同测通过。

## 4. 控制台隐藏后无法再次打开 —— ✅ 已新增顶栏“控制台”按钮（1.2.7.0）

**原现象**：点控制台面板右上角“隐藏”后，面板消失；UWP 没有 F12/地址栏，`dc.show()` 只能从
脚本里调，普通使用下再也打不开控制台。

**修复（1.2.7.0）**：
- `src/default.html` 顶栏 `nav` 末尾新增 `<button id="btn-console" type="button" aria-pressed="false">控制台</button>`；
- `src/js/devconsole.js`：`setVisible()` 同步设置该按钮的 `aria-pressed`（面板内“隐藏”与顶栏共用，
  状态始终一致）；`window.dc` 新增 `toggle()` 与 `isVisible()`；
- `src/js/main.js`：`initButtons()` 给 `#btn-console` 绑定点击 → `window.dc.toggle()`；
- `src/css/default.css`：`#btn-console[aria-pressed="true"]` 高亮（蓝边），隐藏时恢复普通按钮外观。

**复测（win8 兼容宿主，1200 × 900；截图见 dist\screenshot-win80-1.2.7.0-hidden.png / -reopened.png）**：
- 控制台可见时顶栏“控制台”按钮蓝边高亮；点面板内“隐藏”→ 面板消失，按钮恢复普通样式；
- 点顶栏“控制台”→ 面板重新出现，原日志全部保留，按钮恢复高亮；
- 再点顶栏“控制台”→ 隐藏；再点 → 显示，反复可用；
- 页面内探测 `[window.dc.isVisible(), document.getElementById("btn-console").getAttribute("aria-pressed"), document.getElementById("dc-panel").style.display]`
  返回 `[true,"true","block"]`；
- 缩到 snapped 320px 单栏（窗口 616px 宽）：顶栏 4 个按钮（写条日志 / 抛个异常 / 重启 (F5) / 控制台）
  全部可见不溢出，点“控制台”在 snapped 下同样可隐藏/重新打开（截图 dist\screenshot-win80-1.2.7.0-600.png）；
- win10、win81 包同测通过。

## 5. 备注（非控制台）
- 运行时表“视口 1200 × 900”是启动时静态值，窗口缩放后不刷新（已知小限制，暂不改）。
- 错误行号位置随页面/JS 文件变化：1.2.2.0 内联页曾显示 `default-win8.html:565:9`；1.2.3.0 外链 JS 为
  `js/main.js:72:9`；1.2.4.0–1.2.6.0 实测为 `js/main.js:71:9`（列号来自引擎本身），可作外链 JS
  确实执行的证据。1.2.7.0 在 `main.js` 里加了轮换修复注释与顶栏控制台按钮绑定，`throw` 语句
  移到第 76 行，实测为 `@ js/main.js:76:9`（见 1.2.7.0 截图与 boot-log）。

## 6. 1.2.8.0 回归记录（2026-12-23，四平台统一流程；历史）

- 1.2.8.0 只改工具链与清单/交付流程（全平台统一 `build-signed.ps1`、生成文件末尾平台标记、
  新增 `win8rp` 支持、通用 `install.ps1`/`dump-logs.ps1`），**未改 `src\default.html`、
  `src\js\*`、`src\css\*`**。
- 用统一入口构建 win8rp / win8 / win81 / win10 四个平台包（全部 exit 0：共用页 / BOM / 清单 /
  平台标记 / 8.x 兼容检查 / 包内自检通过）；分别执行各 `dist\<平台>\install.ps1` 安装成功
  （`Status=Ok`、`SignatureKind=Developer`），启动后 WWAHost 存活、`boot-log.txt` 写入
  devconsole 就绪行，1200×900 下三栏布局、时钟、控制台正常（页面/JS 未改动）。
- 运行时 UA 实测：win8 与 win8rp 均为 `Mozilla/5.0 (compatible; MSIE 10.0; Windows NT 6.2;
  Trident/6.0; MSAppHost/1.0)`；win81 为 `Windows NT 6.3 ... Trident/7.0 ... MSAppHost/2.0`；
  win10 为 `Windows NT 10.0 ... MSAppHost/3.0 ... Edge/18.20348`。页面地址均为
  `ms-appx:///novs.jsuwp.demo/default.html`。
- WOW64 32 位 PowerShell 下 `build-signed.ps1 -Platform win8rp -Version 1.2.8.0` 自动选 x86
  signtool，构建与包内自检通过，产物同样安装启动成功。
- **边界**：以上是本机 Server 2022 现代 `wwahost.exe` 在 6.2.x 清单下的兼容模式结果，不是真
  Windows 8.0 RTM / 真 Windows 8 Release Preview（6.2.8400）的 IE10 宿主与部署栈。真机结果
  （含可选的 `-UseWinJS` 场景与 PowerShell 3.0 执行 `install.ps1`/`dump-logs.ps1`）仍待用户
  真机回传确认。

## 7. 1.2.9.0 实测记录（2026-12-23，WinJS 官方框架包方案 + 默认无依赖交付 + UWP 更正 + 时间戳）

- **范围**：1.2.9.0 废弃“从框架包提取 WinJS 库到 `src\WinJS` 内置拷贝”的旧方案，改为
  应用真的使用 WinJS 时清单声明对应官方 `PackageDependency`、构建校验 `tools\WinJS\` 官方包
  并复制到 `dist\<平台>\deps\`、目标机 `install.ps1` 读取 appx 清单依赖并按需先安装框架包；
  应用不用 WinJS（默认 `useWinJS=false`）时清单无依赖、交付目录无 `deps\`。
  `src\default.html`、`src\js\main.js` 保持原始默认内容（无 WinJS 引用、无内联脚本）。
- **UWP 没有 WinJS 运行库（重要更正）**：初版曾给 win10（UWP）声明 `Microsoft.WinJS.1.0`
  框架依赖并装包“测试成功”——那是本机（Server 2022）恰好装有 8.x 框架包的兼容宿主行为，
  **不代表 UWP 事实**。WinJS 1.0/2.0 官方框架包是 Windows 8/8.1 商店应用时代的框架，
  Windows 10/11 UWP **不存在** WinJS 运行库/框架包。已按业务事实更正：
  - `tools\platforms.ps1`：win10 档案移除 `WinJSPackage`，新增 `SupportsWinJS=false` +
    `WinJSUnsupportedReason`；win81/win8/win8rp 显式 `SupportsWinJS=true`；新增
    `Get-NovsWinJSPlatforms`。
  - `new-manifest.ps1 -Platform win10 -UseWinJS` → 写清单前明确报错；8.x 依赖只写
    `Name` + `MinVersion`（移除 win10 `Publisher` 分支）。
  - `build-signed.ps1`：win10 + `useWinJS=true` 在写 `project.json` 前报错（提示
    `-UseWinJS:$false` 归位）；清单/包内依赖校验同步简化。
  - `get-winjs.ps1`：默认只校验 win81/win8/win8rp；`-Platform win10` 明确报错（实测 exit 1）。
  - `gui.ps1`：win10 时 WinJS 勾选框禁用并强制 false；平台提示注明“UWP 没有 WinJS 运行库”。
  - `import_vs.ps1`：UWP 工程保留本地 WinJS JS 库（UWP 无框架包）；8.x 工程维持框架引用提示；
    UWP 清单含 `Microsoft.WinJS` 依赖时警告删除。
  - **更正后的实测**：`new-manifest.ps1 -Platform win10 -UseWinJS` → 报错 exit 1；
    `build-signed.ps1 -Platform win10 -UseWinJS` → 报错 exit 1 且 `project.json` 不变；
    从 `useWinJS=true`（win8rp）切回 `win10 -UseWinJS:$false` → 正常构建（错误提示路径也实测）。
    UWP 应用要用 WinJS 的唯一方式：随应用本地打包 WinJS JS 库，清单不声明依赖。
- **默认交付实测（`tools\project.json`：`win10` / `1.2.9.0` / `useWinJS=false`）**：
  `build-signed.ps1 -Platform <平台> -Version 1.2.9.0` 四平台（win10 / win81 / win8 / win8rp）
  全部 exit 0；appx 约 30 KB，包内清单无 `PackageDependency`、无 `WinJS/js/base.js`、无 `resources.pri`；
  `dist\<平台>\` 仅 `NoVS.JSUWP.Demo_1.2.9.0_neutral.appx`、`dev.cer`、`install.ps1`、
  `dump-logs.ps1`、`测试指引.txt`，无 `deps\`。四平台分别运行 `dist\<平台>\install.ps1`：
  均打印“本应用清单未声明框架依赖（无 PackageDependency），跳过 WinJS 框架包检查。”
  并安装成功（`Status=Ok`、`SignatureKind=Developer`）；启动后 WWAHost 存活、`boot-log.txt`
  仅写入 devconsole 就绪行（不出现 WinJS 行）；截图
  `dist\screenshot-<平台>-1.2.9.0-default.png`（win10 / win81 / win8 / win8rp）。
- **`-UseWinJS` 实测（仅 8.x 平台）**：win81 / win8 / win8rp 的
  `build-signed.ps1 -Platform <平台> -UseWinJS -Version 1.2.9.0`
  全部 exit 0，清单声明对应平台官方 `PackageDependency`（win8：`Microsoft.WinJS.1.0`
  `MinVersion=1.0.9200.20789`；win81：`Microsoft.WinJS.2.0` `1.0.9600.17018`；win8rp：
  `Microsoft.WinJS.1.0.RC` `1.0.8377.0`）；交付目录 `deps\` 携带对应官方
  `.appx` 并复核 SHA256；三平台安装启动成功，运行时页面经 `//Microsoft.WinJS.*/js/base.js`
  框架引用实际加载框架，应用内运行环境表显示“WinJS 框架 已加载：WinJS.Promise.as 可用”；
  截图 `dist\screenshot-<平台>-1.2.9.0-winjs.png`（8.x 三张；win10 同名旧截图对应初版错误方案，已作废）。
- **自动安装框架包分支**：win81 实测先卸载本机 `Microsoft.WinJS.2.0`，随后运行
  `dist\win81\install.ps1`，脚本从 `dist\win81\deps\` 安装 `Microsoft.WinJS.2.0 1.0.9600.17018`
  并验证满足后再安装应用，启动成功；win8 / win8rp 的 `-UseWinJS` 测试时本机已预装
  `Microsoft.WinJS.1.0` `1.0.9200.20789` / `Microsoft.WinJS.1.0` `1.0.8377.0`，走“依赖已满足”
  分支（这两平台缺失/过旧时的自动安装分支未逐平台实测）。
- **官方包校验**：`tools\get-winjs.ps1` 对三枚 `tools\WinJS\` 官方包输出 SHA256 与
  `tools\platforms.ps1` 一致、包清单 Identity/Version/Arch=neutral/`Framework=True`/Publisher、
  `AppxSignature.p7x` 与 Microsoft 签名 Valid；`-Install` 可安装缺失/过旧项。
  `winjs.ps1` 的 SHA256 用纯 .NET 实现（不依赖 PS4+ `Get-FileHash`），
  `Get-AuthenticodeSignature` 先 `-LiteralPath` 失败回退 `-FilePath`。
- **签名公开时间戳副署（1.2.9.0 新增，实测）**：`tools\arch.ps1` 新增时间戳辅助函数
  （默认服务器 `http://timestamp.digicert.com`）；`sign.ps1` / `build-signed.ps1` /
  `gui.ps1` / `deploy-remote.ps1` 支持 `-Timestamp` / `-TimestampServer <url>`：
  - 实现走 signtool `/tr <url> /td sha256`（RFC 3161），失败自动回退兼容 `/t <url>`；
    两种都失败明确报错（含两次退出码），不静默产出无时间戳包；不传参数时裸签名、不联网。
  - 实测：`build-signed.ps1 -Platform win8 -UseWinJS -Timestamp` → exit 0，
    包签名 `Status=Valid`、`TimeStamperCertificate=CN=DigiCert SHA256 RSA4096 Timestamp
    Responder 2026 1`；`build-signed.ps1 -Platform win10 -UseWinJS:$false -Timestamp` →
    exit 0，时间戳同样非空；`sign.ps1 -TimestampServer http://127.0.0.1:9/ts`（不可达）→
    RFC 3161 与兼容 `/t` 均报 "timestamp server either could not be reached"，
    脚本明确报错退出（exit 1），目标包保持原签名不被破坏。
  - 边界：回退路径实测覆盖到“两次都失败报错”；未实测“RFC3161 失败但 /t 成功”的服务器组合。
- **修改发布者 → 自动生成匹配主题的签名证书（1.2.9.0 新增，实测）**：侧载要求“签名证书主题 ==
  清单 Identity Publisher”。新增 `tools\certmgmt.ps1`（PS3 兼容）：证书按发布者管理——默认发布者
  `CN=NoVS JS UWP Demo` 沿用 `tools\cert\dev.pfx/dev.cer`（向后兼容），其他发布者独立存放
  `tools\cert\publishers\<slug>-<hash8>.pfx/.cer`；解析顺序 pfx 文件 → 库内同主题证书导出 →
  `New-SelfSignedCertificate` 新建（Code Signing EKU，老参数集退回 `CodeSigningCert`）。
  `build-signed.ps1` 按本次清单发布者解析证书（`-Publisher` 可一次性覆盖，不写回 project.json），
  交付 `dev.cer` 与测试指引的发布者说明同步；`sign.ps1` 不传 `-Subject` 时自动匹配包清单发布者，
  显式传入不一致时警告。实测：`build-signed.ps1 -Platform win10 -Publisher 'CN=NoVS PubTest'`
  → exit 0（清单 Publisher 正确、证书自动创建 `Source=created-new`、`Successfully signed`、
  project.json 不被改写）；幂等复用（二次调用 `Source=file`）；`-Subject` 不一致警告正确。
  **证书过期自动续期（同日补充，实测）**：`NotAfter <=` 当前时间视为过期——pfx 过期先归档
  `*.expired.pfx/.cer` 再重新生成；库内过期证书跳过不导出；30 天内到期仅警告（不自动换证，
  保护已分发且未加时间戳包的信任链）；pfx 密码不匹配明确报错。实测四场景：过期库证书 →
  跳过并新建（created-new，新证书 3 年有效）；过期 pfx → 归档 + 重生成（`*.expired` 存在、
  原路径新证书有效）；20 天到期 → 警告 + 复用（file 未换证）；密码不匹配 → 明确报错。
  **本沙箱环境边界**：本环境对 2026-12-23 当天新建的密钥容器存在异常——signtool 跨调用使用当天
  新钥报 `SignerSign() failed (0x8007000B)`（CNG/CAPI、x64/x86、pfx 与 /sha1 路由一致；12/19 的
  `dev.pfx` 正常；.NET 对新钥签名正常；证书结构与容器 ACL 字节级一致），同一调用内“建证书→签
  新鲜包”（build-signed 实际流程）实测成功。真实机器上 New-SelfSignedCertificate 是 VS 标准做法，
  预期无此限制；**单独重签已有发布者证书包（GUI ⑤ / `sign.ps1`）待用户真机验证**。
- **pwsh 7 回退修复**：`get-winjs.ps1`、`register.ps1` 在 PowerShell 7 回退调用
  `powershell.exe` 时改为显式拼接 `$fwd` 参数数组，避免 `@PSBoundParameters` 把 switch
  转成字符串；本机无 pwsh 7，未在真 pwsh 7 下运行，仅经 PS 5.1 回归。
- **工具链回归**：全量 BOM 检查（`tools\*.ps1`、`dist\<平台>\*.{ps1,txt}`、
  `src\**\*.{js,html,css}`）通过；`tools\*.ps1` PowerShell AST 语法检查全部通过；
  `check-80compat.ps1` 通过（4 个文件）；`gui.ps1 -SelfTest` 通过。
- **边界**：无真 Windows 8.0 RTM / 真 Win8 Release Preview（6.2.8400）机器，真机上的
  WinJS 1.0 / 1.0 RC 框架包安装与框架引用加载、无 PRI 清单接受度及 PS 3.0 运行
  `install.ps1` / `dump-logs.ps1` / `get-winjs.ps1` 仍待用户真机回传；`deploy-remote.ps1`
  未实测；无真 `pwsh` 7 环境。

## 8. 应用能力（权限）管理实测记录（2026-12-24）

- **范围**：新增 `tools\capabilities.ps1`（能力目录 42 项 + 按平台代次的元素/命名空间选择 +
  清单生成/自检）；`new-manifest.ps1 -Capabilities` 与 `build-signed.ps1 -Capabilities`
  （不传读 `project.json` 的 `capabilities.<平台>`，GUI 权限管理面板按平台写入）；GUI 主窗口
  新增“权限管理”按钮与二级模态面板（按平台过滤、分组勾选、中文说明、受限项黄色高亮）。
- **三代平台元素/命名空间方向（官方 schema + 真实系统包核准）**：
  - win10：基础网络 = 无前缀 `<Capability>`（仅 internetClient/internetClientServer/
    privateNetworkClientServer 三项）；库/通信账户 = `<uap:Capability>`（uap schema 枚举含
    musicLibrary/picturesLibrary/videosLibrary/documentsLibrary/removableStorage/
    sharedUserCertificates/userAccountInformation/appointments/contacts/phoneCall/
    blockedChatMessages/chat 等）；设备 = `<DeviceCapability>`；受限/隐藏 =
    `<rescap:Capability>`（xmlns:rescap + IgnorableNamespaces="rescap" 自动附加；`email`
    属于受限能力，必须用 rescap，不在 uap 枚举中）。
  - win81：基础网络/库/通信账户 = `<Capability>`；设备与 **8.1 新增的 contacts/appointments**
    = `<DeviceCapability>`（实测部署栈只接受无前缀写法，详见下方“全量压力测试”）。
  - win8/win8rp（Windows 8 包 schema）：`<Capability>` 枚举**共 10 项**（基础网络 3 + 库 4 +
    removableStorage + enterpriseAuthentication + sharedUserCertificates，见官方
    element-capability 页），设备能力一律 `<DeviceCapability>`（同页官方示例
    `<DeviceCapability Name="webcam"/>`）；contacts/appointments 为 8.1 新增、8.0 不可用。
- **踩坑（实测，0xC00CE014）**：windows10 schema 的 `<Capabilities>` 是**顺序模型**：
  `CapabilityChoice{0,100}` → `CustomCapabilityChoice{0,1000}` → `DeviceCapability{0,1000}`——
  `<DeviceCapability>` 必须位于块内**最后**。首版生成器把 `<DeviceCapability Name="webcam"/>`
  放在 `<rescap:Capability Name="broadFileSystemAccess"/>` 之前，真实部署报
  `0x80080204 / 0xC00CE014：根据父元素 Capabilities 的内容模型，元素 rescap:Capability 为意外元素`。
  修正：生成器强制设备能力排到最后；`Test-NovsManifestCapabilities` 在清单生成后与包内自检各
  校验一次顺序。**二次排查发现**：该顺序校验原用 `$n.Name` 判断元素名，但 PowerShell 的
  XmlElement 适配器会优先返回 XML 属性 `Name`（即能力名），导致校验永不命中（构造误序清单实测
  未被拦截）；已改用 `$n.get_Name()` / `$n.LocalName` 并复测：误序清单被正确拒绝、正确清单通过。
  真实系统包对照（Microsoft.AccountsControl）：rescap 声明命名空间即可用、
  无需加入 IgnorableNamespaces、可与 uap:Capability 混排（但都在 DeviceCapability 之前）。
- **全量压力测试（2026-12-24，本机 Server 2022，隔离副本）**：对每个平台传入该平台**全部**
  可用能力构建签名并安装，暴露出两处清单元素映射错误并已修复：
  1. **win10 `email`**：原生成 `<uap:Capability Name="email" />`，`install.ps1` 部署失败：
     `0x80080204 / 0xC00CE169`——`'email' 违反了 'documentsLibrary ... chat' 的 enumeration
     约束`。官方 restricted capability 列表明确 email 属于受限能力；修正为
     `<rescap:Capability Name="email" />`（自动附带 xmlns:rescap + IgnorableNamespaces），
     实测安装成功。
  2. **win81 `contacts` / `appointments`**：原生成 `<Capability Name="contacts" />`，部署失败：
     `0x80080204 / 0xC00CE169`——`'contacts' 违反了 'internetClient ... removableStorage' 的
     enumeration 约束`。候选写法逐一实测：`<Capability>` = 0xC00CE169；`<m2:Capability>` =
     0xC00CE014（内容模型意外元素）；空 `<m2:DeviceCapability>` = 0xC00CE011（不能为空）；
     **无前缀 `<DeviceCapability Name="contacts"/>` / `appointments` = 安装成功**。修正为
     win81 下 contacts/appointments 生成 `<DeviceCapability>`（自动排到块末尾）。
     （`bluetooth.rfcomm` / `bluetooth.genericAttributeProfile` / `humanInterfaceDevice` 在 8.1
     下无前缀 `<DeviceCapability Name="..."/>` 实测安装成功；带 m2:Device 子元素的写法同样
     可接受，但生成器采用更简的无子元素形式。）
- **实测（本机 Server 2022，PowerShell 5.1）**：
  - win10 包声明 `internetClient + musicLibrary + webcam + broadFileSystemAccess`（含 rescap
    隐藏能力）：构建 exit 0，包内清单四元素/命名空间与顺序正确，`dist\win10\install.ps1`
    **安装成功（Status=Ok、SignatureKind=Developer）并启动存活（WWAHost PID 在）**。
  - win8 包声明 `internetClient + documentsLibrary + webcam`（`<DeviceCapability>`）：构建
    exit 0，6.2 兼容栈安装成功（Status=Ok）——印证官方 8.0 schema 的设备能力方向。
  - **全量能力矩阵（修复后）**：win10 全部 42 项、win81 全部 19 项、win8 全部 14 项、win8rp
    全部 14 项均构建成功（exit 0，包内自检通过）；各自 `dist\<平台>\install.ps1` 安装成功
    （Status=Ok、SignatureKind=Developer），注册能力数与声明数一致。
  - GUI SelfTest：权限管理二级窗口 XAML 解析正常，能力目录 win10 可见 42 项 / win8 可见 14 项。
  - 错误路径：未知能力名、win8 用 broadFileSystemAccess、win8 用 contacts 均在生成前明确报错。
  - broadFileSystemAccess（“全部文件读取”）为隐藏/受限能力：侧载安装可用，但**运行时需用户在
    “设置→隐私→文件系统”手动开启**；商店上架需人工审核。
  - email 为受限能力（rescap）：侧载可安装，但商店上架通常不批准（Windows.ApplicationModel.Email
    命名空间本身也限制普通开发者使用）。
- **边界**：无真 8.0/8RP 机器，6.2 真机的 DeviceCapability 接受度仍以官方 schema 页与本机
  6.2 兼容栈结果为依据、待真机最终确认；`deploy-remote.ps1 -Capabilities` 透传未实测。

## 10. devconsole 日志选中/复制与输入行粘贴（2026-12-25）

- **功能**：日志区可拖选；面板右上角新增 **复制/全选** 按钮（`dc-btn-copy` / `dc-btn-selall`）；
  `window.dc` 新增 `selectAll()` / `copyAll()` / `copySelection()`。复制三级回退：UWP 本机上下文
  走 WinRT 剪贴板（`DataPackage.setText` + `Clipboard.setContent`，无手势限制）→ 浏览器/旧宿主
  `document.execCommand('copy')`（隐藏 textarea，必须用户手势内调用）→ `navigator.clipboard.writeText`
  （异步，成功/失败都如实写日志）。CSS 放开选区：`#dc-panel *` 显式
  `-ms-user-select: text`（IE10 只认带前缀的属性）、按钮自身 `user-select: none`。
- **坑 1（WWAHost 选区文本无分隔符，实测 2026-12-25）**：在 WWAHost 里
  `getSelection().toString()` 把每行 div 的文本**直接串连，行与行之间没有 CR/LF**
  （实测剪贴板 CR=0 LF=0，多行挤成一行）；Chromium 则会插入 `\n`。首版“复制选中”直接复制
  `selectionText()`，在 UWP 宿主里产出不可读的单行文本。修复：选区落在日志区内时改用
  `selectionLineRange()`（锚点/焦点向上找所属行，IE10 无 `containsNode`/`intersectsNode`，故不用它们；
  `selectNodeContents(logArea)` 的锚点是 logArea 本身，用 offset 换算行号）→ `collectLinesText()`
  按行取 `data-dc-text` 快照（`HH:MM:SS [类型] 内容`，CRLF 连接）；选区在页面其它位置时仍原样复制
  所见选区文本。
- **坑 2（换行统一）**：Chromium 的选区文本用 `\n` 分行，与“复制全部”（`data-dc-text` 逐行
  `\r\n` 连接）不一致；`copyWithFeedback()` 入口统一把换行规范成 `\r\n`（Windows 剪贴板惯例，
  记事本/邮件里粘贴不会挤成一行）。
- **坑 3（点复制瞬间选区被清）**：按钮 `mousedown` 的默认行为会先清空当前文本选区，导致
  “明明选中了，点复制却复制了全部”；`btnCopy` 在 `mousedown` 阶段 `preventDefault()` 拦住。
- **实测（2026-12-25，本机 Server 2022，UI 自动化 + 系统剪贴板读取，17/17 通过）**：
  - 复制链路：全选+复制 → 剪贴板含启动信息与全部日志行、CRLF 多行（行数=日志行数）；
    脚本选中单行+复制 → 剪贴板恰为该行 `data-dc-text` 快照；无选区点复制 → 复制全部（含
    `[cmd]`/`[ret]` 行）；空日志区 → 反馈“没有可复制的内容（日志区为空）”且 API 返回 false。
  - `dc.selectAll()` 在 WWAHost 里产生真实选区（`getSelection().toString().length>0`，经黑匣子
    `[ret]` 记录核实）；`dc.copyAll()` / 无选区 `dc.copySelection()` 返回 true 且剪贴板为全部行。
  - 输入框粘贴：真实点击输入框后 `Ctrl+V` 粘贴剪贴板令牌 → 求值经输入行进入日志/黑匣子。
    输入框右键菜单最初按“宿主原生弹出”记录；**后续实测 WWAHost 对 `<input>` 并不弹原生菜单**
    （本 Server 2022 宿主 UIA 枚举无菜单窗口/菜单项），故改为 devconsole 自绘菜单（粘贴 / 全选 /
    清空），详见本节末尾“补充”。`Ctrl+V` 原样可用。
  - 浏览器（Chromium）回归：三个复制分支（日志区选区/页面选区/无选区）均无 JS 异常，剪贴板被
    拒绝时如实写“复制失败…可全选后按 Ctrl+C”（自动化浏览器拒绝写剪贴板，属预期诚实失败）。
  - 静态检查：`check-80compat.ps1` 通过（纯 ES5，IE10 兼容），全部源码保持 UTF-8 BOM。
  - **测试基建坑（复测注意）**：`location.reload()` 会命中宿主缓存拿旧 JS，验证代码改动必须
    重启应用进程；控制台输入行求值 `var` 语句块不产生 `[ret]`（只有表达式求值返回值才写）；
    往日志区追加行（[cmd]/[ret] 写入）会把 WWAHost 刚设置的脚本选区重新锚定到别处——测试
    “选中后复制”时必须保证选区设置与点击复制之间零 DOM 写入（真实用户拖选后点击不受影响）。
  - **黑匣子并发丢行（既有问题，2026-12-25 观测）**：`blackbox()` 每次 write 都独立发起
    `FileIO.appendTextAsync`，连续多条日志（如求值回车后紧跟 [ret]）时部分行会静默丢失
    （实测 [cmd]/[info] 行丢失而相邻 [ret] 落盘）。UI 日志区不受影响，仅 boot-log.txt 偶发缺行；
    依赖 boot-log 做断言的自动化测试应改读 UI 末行或容忍缺行。根治方向：用 Promise 链串行化
    追加（改动留待后续版本）。

## 11. VS 工程导入（tools\import_vs.ps1，2026-12-26）

- **两种模式**（同名脚本双模式，参数区分）：
  - 模式 A（默认，既有行为不变）：`-ProjectDir <VS工程目录>` 在工程目录就地生成
    `AppxManifest.xml`（散装布局，`register.ps1 -Src <工程目录>` 直接调试；回 VS 删除即可）；
    `-Name/-Publisher/-Version/-DisplayName` 覆盖 Identity 与 `ms-resource:` 占位；按根命名空间
    给出 WinJS 使用方式提示（UWP 本地库 / 8.x 框架引用）。
  - 模式 B（`-ToToolchain [-CopySources]`，新增）：解析 VS 清单（三代命名空间自适应）→
    判定平台（foundation/windows10=win10；appx/2013=win81；appx/2010 + Prerequisites
    6.2.0=win8rp、否则 win8）→ 映射 Identity/显示名/能力（对照 `tools\capabilities.ps1` 目录，
    未知能力列出待人工确认不写入）/WinJS 框架依赖（→ `useWinJS`）/ `TargetDeviceFamily
    MinVersion`（→ `win10MinVersion`）→ 写回 `project.json` → `-CopySources` 把 `src\` 备份为
    `src-backup-<时间戳>\` 并复制 VS 网页资产（排除 bin/obj/.vs/Properties；页面引用的
    `js/devconsole.js` 缺失时自动从备份取回）→ 调 `new-manifest.ps1` 生成带平台标记的
    `src\AppxManifest.xml`（能力元素/命名空间/最低版本提醒全套工具链约定）。
- **导入报告**：目标平台、Identity、StartPage、WinJS 依赖、能力映射结果、能力要求最低版本、
  图标差异（提示 ② 生成图标）、StartPage 与工具链页面骨架差异（css/default.css 外链、
  js/devconsole.js + js/main.js 于 </body> 前、id="bootbar"、id="runtime-table"、无内联脚本——
  build-signed 会强制拦截，报告逐项列出）。
- **实测（2026-12-26，隔离沙箱）**：合成 VS 工程（win10 清单：musicLibrary + webcam +
  broadFileSystemAccess + 未知能力 someFutureCapability，MinVersion 15063）——
  模式 A 就地生成含 ms-resource 替换 ✓；模式 B：平台/能力/MinVersion 映射正确、未知能力警告、
  能力最低版本提醒（17134>15063）、project.json 正确写回、src 备份+7 资产复制、清单含
  `<rescap:Capability>`/`<uap:Capability>`/`<DeviceCapability>` 与平台标记；按报告把页面调整
  为工具链骨架并补图标后，`build-signed.ps1 -Platform win10` 构建+签名+包内自检 exit 0，
  包内清单 Identity=Company.MyVSApp/2.5.0.1、能力与 MinVersion=15063 正确。
- **实现注意**：`-ProjectDir` 可能经 %TEMP% 8.3 短路径传入，内部一律 `Get-Item` 规整长路径
  （否则 `Substring` 按 $vsRoot.Length 截取会错位——资产曾复制进错误的子目录、bin 排除失效）；
  菜单关闭器改造同日完成（见第 10 节）。
- **兼容性检查按包目标最低构建号分级 + 单行文件扫描修复（2026-12-27）**：check-80compat.ps1 重构为 Since 模型——
  规则标注 Since（特性可用的最低 Windows 构建：ES6/Promise/Symbol=10240、Map/Set/WeakMap=9600（IE11 原生）、fetch=14393、async/await=15063、
  模块/可选链/globalThis=永不），按包目标 MinBuild < Since 过滤。目标构建自动解析：win8=9200、win8rp=8400、win81=9600、
  win10=清单 MinVersion 构建段（EdgeHTML 12-18 随 Win10 版本对应，ES6 在 10240+ 放行、fetch 需 14393+、async 需 15063+）。
  build-signed 支持 `-CompatLevel all|off|<构建号>` 与 project.json 的 compatLevel（GUI「兼容级别」下拉框共用）；
  ⑧ 按钮更名「兼容检查」。**既有 bug 修复**：Get-Content 对单行 JS 文件返回标量（非数组），$lines[$i] 变成按字符索引，
  单行文件从未被真正扫描——已用 @() 包装修复并实测（Map：ie10 拦截/ie11 放行；ES6：ie10/ie11 拦截/edge 放行）。
- **VS 模板 MinVersion 占位（2026-12-26 修复）**：VS 生成的 package.appxmanifest 惯用
  `MinVersion="10.0.0.0" MaxVersionTested="10.0.0.0"` 占位（实际最低版本由 VS 工程的
  TargetPlatformMinVersion 决定），直接导入会触发“MinVersion 不能低于基线 10.0.10240.0”报错。
  现导入脚本把 `10.0.0.0` 视为“未指定”：回落工具链默认 `10.0.10240.0`（同时写入 project.json 的
  `win10MinVersion`），报告明确提示可用 `-MinVersion` 覆盖；MaxVersionTested 占位同样取工具链
  默认 19045。其余低于 10240 的值仍报错（真正的错误输入不应静默修正）。实测：占位清单导入后
  project.json 与生成清单均为 10.0.10240.0（exit 0）。
- **VS 限定名资产（scale 变体）自动适配（2026-12-26 修复）**：VS 工程图片惯用
  `SplashScreen.scale-400.png`/`Logo.scale-200.png` 等 MRT 限定名 + 清单引用逻辑名
  （`SplashScreen.png`），依赖 resources.pri/MRT 运行时解析；本工具链不打 PRI（8.x 兼容 +
  无 makepri），部署按逻辑名直接找文件 → `0x80070002 找不到初始屏幕图像`。现导入脚本
  （模式 A 与模式 B 的 -CopySources）自动检测：清单引用的逻辑名文件缺失但存在
  `<名>.scale-*` 变体时，按优先级（200 → 100 → 125 → 150 → 400）把最优变体复制为逻辑名；
  模式 B 另按“挑选+重命名”优先补 `src\images\`（同名 → 同基名变体 → 跨名同角色别名，如
  VS 8.x 的 `Logo.png` 就是 150×150 磁贴 → 直接改名 `Square150x150Logo.png` 不裁剪）。
  名称完全不同且无候选的，最后才用 VS 工程图片自动裁剪/缩放生成
  （`make-icons -SourceImage <最优图> -KeepExisting`）；无源图退回程序生成。实测：
  仅含 scale 变体的工程与仅有 `Logo.png` 的工程导入后均可 `build-signed` exit 0。
- **pageConvention：导入页面不强制工具链骨架（2026-12-26）**：build-signed 原本强制
  default.html 符合工具链骨架（css/default.css + devconsole/main + bootbar + runtime-table），
  导入的第三方页面永远过不了。现导入脚本检测页面并写 `project.json` 的
  `"pageConvention": "toolchain" | "custom"`：custom 时构建只做平台硬约束
  （无内联脚本——Win10 本地上下文 CSP、脚本必须外链；包内自检同步放宽），
  并提示应用内控制台/黑匣子未启用（页面加 `js/devconsole.js` 引用即可启用）；
  toolchain（含本演示工程，字段缺省视为 toolchain）维持全套骨架检查。实测：自定义骨架
  页面（无 bootbar/runtime-table/trio、引用自有 css/js）构建签名自检 exit 0。

### 补充：输入行自绘右键菜单与最终清理（2026-12-25）

- **输入行右键菜单（WWAHost 无原生菜单，改自绘）**：在输入行上右键弹出 `.dc-menu`，含
  **粘贴 / 全选 / 清空** 三项（均为 `<button type="button">`，可键盘操作、UIA 可见）；点菜单外任意处
  或按 Esc 关闭。触发用 `mousedown(button=2)` 与 `contextmenu` 双保险；关闭器用一次性 document
  `click`（右键不产生 click，因此“右键打开”与“点外关闭”不冲突，也不依赖 WWAHost 上与标准浏览器
  不同的 `mousedown`/`stopPropagation` 顺序）。菜单定位 fixed，自动避开视口右/下边缘。
- **粘贴回退链**：① WinRT `Clipboard.getContent().getTextAsync()`（UWP 本机上下文首选，异步回填）→
  ② `window.clipboardData.getData('Text')`（IE/旧宿主同步）→ ③ `navigator.clipboard.readText()`
  （现代浏览器，需授权）→ ④ `document.execCommand('paste')`（多数环境被禁）。剪贴板没有文本时
  如实写 `剪贴板中没有文本。`；读取被拒时写 `粘贴失败：…请用 Ctrl+V。`，绝不乐观报成功。
- **复制链路的几处收尾**：
  - WinRT `Clipboard.setContent(dp)` 后调用 `Clipboard.flush()`（失败忽略），让剪贴板内容在应用
    退出后仍保留；实测真实点击复制后强制结束 WWAHost，系统剪贴板内容仍完整。
  - `selectionLineRange()` 改用 Range（IE9+ 的 `getRangeAt(0).startContainer/endContainer`，起止点
    永远按文档顺序排好；取不到 Range 才退回锚点/焦点）定位日志行；`logArea` 本身作为容器时的
    offset 按“起点=下一行索引、终点=offset-1”换算，拖到行边界不再多算一行；`sel.isCollapsed`
    （只点一下留下的折叠光标）返回 null，按“无选区”复制全部日志，不再误当成选中了该行。
  - 清空日志后点“复制”：不受旧选区影响，不覆盖剪贴板，日志提示“没有可复制的内容（日志区为空）。”
- **实测（2026-12-25，本机 Server 2022，UIAutomation + 真实鼠标右键/点击 + WinForms 剪贴板读取，
  25/25 通过；另单独验证真实复制后强制结束 WWAHost，剪贴板内容保持）**：
  - 全选 + 真实点击“复制”：剪贴板为 7 行 467 字符快照，CRLF=6、孤立 LF=0，每行 `HH:MM:SS [类型]`，
    提示 `已复制选中文本：467 字符`；
  - 脚本设选区覆盖 warn/error 两行后真实点击“复制”：剪贴板恰为这 2 行（135 字符，不含启动行）；
  - 折叠光标点“复制”：复制全部 11 行（1120 字符），反馈 `已复制全部日志：1120 字符`；
  - 清空日志后点“复制”：剪贴板保持哨兵不变，反馈 `没有可复制的内容（日志区为空）。`；
  - 真实右键输入行：弹出菜单且含 粘贴/全选/清空；点“粘贴”把 `'PASTE_OK'` 插入输入框，回车求值
    `[ret] PASTE_OK`，菜单自动关闭；先填 `OLD`，菜单“全选”后键入 `2+3`（输入框值读到 `2+3`）
    回车 → `[ret] 5`（证明全选替换了整段输入）；菜单“清空”后输入框为空；右键后按 Esc 与点菜单外
    均关闭菜单（右键会让输入框获得焦点，Esc 由输入框 keydown 处理）；
  - 空剪贴板点菜单“粘贴” → 日志 `剪贴板中没有文本。`；真实点击输入框后 `Ctrl+V` 仍可用
    （`'CV_OK'` → `[ret] CV_OK`）。
  - 静态/构建回归：`check-80compat.ps1` 通过；`gui.ps1 -SelfTest` 通过；四平台 `build-signed.ps1`
    （1.2.9.0）全部 exit 0、appx 签名 Valid；解包核对四平台包内 `default.html`、`css/default.css`、
    `js/devconsole.js`、`js/main.js` 与 `src` 的 SHA256 完全一致且带 UTF-8 BOM，清单与 `测试指引.txt`
    平台标记一致；win10 包用 `dist\win10\install.ps1` 安装成功（Status=Ok、SignatureKind=Developer）。
  - **边界**：本轮真实鼠标/剪贴板/UIA 验证在 Server 2022 的 WWAHost（MSAppHost/3.0，Trident）上
    完成；真 Win8.0/8.1 与 Chromium 浏览器本轮未重跑（无真机/本机无独立浏览器），右键菜单与粘贴
    回退链使用同一套 IE10+ DOM API（`Range.startContainer/endContainer`、`Selection.isCollapsed`
    均为 IE9+ 支持），待真机/浏览器最终确认。

## 9. Windows 10 最低版本（MinVersion）约束与提醒（2026-12-24）

- **背景**：Windows 10 权限（能力）受清单 `TargetDeviceFamily MinVersion` 限制，而原工具链
  固定 `MinVersion="10.0.10240.0"`。低版本系统上声明较新能力可能安装失败或运行时拒绝授权，
  需要明确提醒并提供提升最低版本的途径；修复不静默改动配置/清单的最低版本。
- **官方版本规则（2026-12-24 核对官方元素/能力页）**：
  - 元素基线：`<Capability>` / `<DeviceCapability>`（foundation）= 10240；
    `<uap:Capability>` / `<uap2:Capability>` / `<rescap:Capability>` = 10586（1511）；
    `<uap3:Capability>` = 14393（1607）；`<uap4:Capability>` = 15063（1703）；
    `<uap6:Capability>` = 17134（1803）；`<uap7:Capability>` = 17763（1809）。
  - 单项覆盖：`gazeInput` 17134（保留 `<DeviceCapability>`）、`broadFileSystemAccess` 17134、
    `runFullTrust` 14393、`confirmAppClose` 15063、`appDiagnostics` 15063、
    `appCaptureServices` 15063、`devicePortalProvider` 15063、`userDataTasks` 15063、
    `unvirtualizedResources` 18362。`email` / `packageQuery` / `packageManagement` /
    `appCaptureSettings` 等维持元素基线 10586，并在说明中提示 API 可能要求更高版本。
  - 目录名修正：`diagnosticAccess` → 官方名 `appDiagnostics`；`userDataTasks` 由
    `<rescap:Capability>` 更正为 `<uap4:Capability>`（官方通用能力，最低 15063）。
- **实现**：`tools\capabilities.ps1` 新增元素/单项最低版本元数据与
  `Get-NovsWin10MinVersionAnalysis`（`CurrentMinVersion` / `RequiredMinVersion` /
  `NeedsRaise` / `RequiredItems` / `SuggestedCommand` / `BuildCommand`）及警告文案生成；
  `new-manifest.ps1` 支持 `-MinVersion` 与 `-NoMinVersionWarning`，模板按解析值写入
  `TargetDeviceFamily MinVersion`，按需注入 `xmlns:rescap` / `xmlns:uap4` 与
  `IgnorableNamespaces`，生成后自检并在不足时 `Write-Warning`；`build-signed.ps1` 支持
  `-MinVersion`（写入 `project.json` 的 `win10MinVersion`）、构建前提醒、向
  `new-manifest.ps1` 透传、清单与包内自检核对 `MinVersion`，并在测试指引写入最低版本信息与
  提醒；`tools\platforms.ps1` 的 win10 `ManifestDesc` / `TargetOs` / `BuildNotes` 同步说明；
  `tools\test-guide-template.txt` 新增 `__MIN_OS_LINE__` / `__MIN_VERSION_WARN_LINE__`。
  GUI（`tools\gui.ps1`）：主窗口新增“Win10 最低版本”输入框 `TxtWin10MinVersion` 与右侧
  提示 `TxtWin10MinHint`（仅 win10 可编辑，切 8.x 禁用并保留配置）；权限管理窗口新增底部
  最低版本提示 `TxtMinVersion` 与“提升最低版本”按钮 `BtnRaise`（仅 win10 显示，勾选变化
  实时刷新，点击写入所需 `win10MinVersion` 并保存当前勾选）；主窗口 ① 生成清单 / ④ 打包
  透传 `win10MinVersion`；`-SelfTest` 覆盖新控件。
- **提升途径**：CLI `new-manifest.ps1 -Platform win10 -MinVersion x.y.z.q`（仅本次清单）/
  `build-signed.ps1 -Platform win10 -MinVersion x.y.z.q`（并写回 `project.json`）；配置项
  `tools\project.json` 的 `"win10MinVersion"`；GUI 主窗口输入框或权限管理“提升最低版本”。
  优先级：`-MinVersion` > `win10MinVersion` > 默认 `10.0.10240.0`；非 win10 传 `-MinVersion`
  明确报错。
- **实测（2026-12-24，本机 Server 2022，隔离副本）**：
  - `new-manifest.ps1 -Platform win10 -Capabilities 'musicLibrary,confirmAppClose'`：默认
    10240 输出完整最低版本提醒（要求 10.0.15063.0，列出涉及能力与三种提升途径），清单生成
    exit 0。
  - `new-manifest.ps1 -Platform win10 -Capabilities 'userDataTasks,gazeInput,email' -MinVersion '10.0.17134.0'`：
    清单含 `xmlns:uap4` + `xmlns:rescap` + `IgnorableNamespaces="rescap uap4"`、
    `<uap4:Capability Name="userDataTasks" />`、`<rescap:Capability Name="email" />`、
    `<DeviceCapability Name="gazeInput" />` 且 `MinVersion=10.0.17134.0`，无警告。
  - `build-signed.ps1 -Platform win10 -Capabilities 'musicLibrary,confirmAppClose'`：默认
    输出最低版本提醒后构建/签名成功（exit 0）；传 `-MinVersion 10.0.15063.0` 后无提醒、
    `project.json` 写入 `win10MinVersion`、清单与包内 `TargetDeviceFamily MinVersion` 均为
    10.0.15063.0、测试指引含最低版本行。
  - GUI `-SelfTest`：XAML 解析与控件绑定通过，权限管理窗口 win10 可见 42 项 / win8 可见
    14 项，最低版本提示与“提升最低版本”控件存在；主界面显示当前 `MinVersion` 与对照提示。
  - **边界**：本机部署栈为 10.0.20348，旧 `MinVersion` + 新能力在本机仍可能安装成功，不能
    仅凭本机安装成功判断版本约束；提醒/提升逻辑以官方文档版本规则为准。全量矩阵回归结果见
    第 10 节（2026-12-24 续作）。

---

## 10. Win10 权限目录扩充 + 版本提示 + 旧版 Insider Preview 降级开发者选项（2026-12-24 续作）

- **范围**（在 §8/§9 基础上继续完成；仍以 `tools\capabilities.ps1` 为能力/版本单一事实来源）：
  1. **能力目录 42 → 54 项**：按用户给出的官方 schema 链接逐页核对并补齐缺失的官方枚举——
     - `element-f-capability`（基础 `<Capability>`，win10）：`allJoyn`、`codeGeneration`；
     - `element-uap-capability`：`objects3D`、`voipCall`；
     - `element-uap2-capability`：`phoneCallHistoryPublic`、`spatialPerception`（10586）；
     - `element-uap3-capability`：`backgroundMediaPlayback`、`userNotificationListener`、`remoteSystem`（14393）；
     - `element-uap4-capability`：`offlineMapsManagement`（15063）＋原有 `userDataTasks`；
     - `element-uap6-capability`：`graphicsCapture`（17134）；
     - `element-uap7-capability`：`globalMediaControl`（17763）＋ `gazeInput` 的 uap7 写法（目录仍用
       `DeviceCapability` + 17134，官方 API 文档推荐；见 §8 坑 3）；
     - `element-f-devicecapability` / `element-rescap-capability`：设备与受限能力沿用原目录（已有）。
     - 新增分类 **“Win10 新式能力元素（uap2/uap3/uap4/uap6/uap7）”**（原 `userDataTasks` 从 comm 移入）；
       基础能力分类标题更新为“基础能力（无前缀 `<Capability>`：网络 / allJoyn / codeGeneration）”。
  2. **动态命名空间注入**：`New-NovsCapabilitiesXml` 由原来只跟踪 `rescap`/`uap4` 改为按元素前缀
     跟踪 `rescap/uap2/uap3/uap4/uap6/uap7`（`NeededNamespaces`）；`new-manifest.ps1` 按需注入
     `xmlns:uapN` 并把前缀加入 `IgnorableNamespaces`（如 `uap2 uap3 uap4 uap6 uap7 rescap`）。
     `uap:Capability` 的 `xmlns:uap` 仍由模板固定声明。`Get-NovsCapabilityElementMinOs` 既有基线不变。
  3. **版本提示（CUI + GUI）**：
     - `capabilities.ps1` 新增 `Get-NovsWin10ReleaseTable`（10240=1507 … 19045=22H2 共 14 条）、
       `Get-NovsWin10VersionLabel`（版本号→“Windows 10 版本 1703（创意者更新）”；<10240 标注
       “旧版 Insider Preview 构建…仅开发测试”；未知→“自定义/预览构建”）、
       `Test-NovsWin10InsiderPreviewVersion`、`Get-NovsWin10HostOsInfo`（本机 OS 版本/名称）。
     - CUI：`new-manifest.ps1` / `build-signed.ps1` 的最低版本行/警告/测试指引附发行版名；
       `build-signed.ps1` 增加“版本提示：本机 OS 10.0.20348.0（…）≥ MinVersion（满足安装前提）”。
     - 新增只读 CUI 命令 `tools\win10-versions.ps1`：本机 OS + 当前配置 + 发行版对照表 +
       54 项能力最低版本表；`-Capability a,b` 筛选；`-Json` 结构化输出。
     - GUI：主界面“Win10 最低版本”右侧提示带发行版名；“Win10 版本对照”按钮把版本表/本机 OS/
       当前 MinVersion 写入日志；权限管理底部提示带发行版名；能力项 ToolTip 含元素/最低版本/发行版。
  4. **旧版 Insider Preview 降级开发者选项**：新增 `-AllowInsiderDowngrade`（`new-manifest.ps1`、
     `build-signed.ps1`）/ `project.json` 的 `win10InsiderDowngrade` / GUI 复选框
     **“旧版 Insider Preview 开发（降级开发者选项）”**（主窗口，仅 win10 可勾选，右侧有短提示）。
     - `Resolve-NovsWin10MinVersion` 增加 `-AllowInsiderDowngrade`：启用后下限从 10240 放宽到
       **10.0.9841.0**（最早的 Windows 10 Technical Preview 构建）；未启用时低于 10240 报错并提示该选项；
       高于 MaxVersionTested 19045 仍拒绝；低于 9841 即使启用也拒绝。
     - `Get-NovsWin10MinVersionAnalysis` 增加 `AllowInsiderDowngrade` / `DowngradeActive` 字段；
       `Get-NovsWin10MinVersionWarningText` 在启用降级时改为输出**降级开发提醒**（不要求提升，
       说明低于文档最低版本的风险 + 如何回到正式支持范围），否则保持原“提升”警告（新增第 4 条途径提示）。
     - `build-signed.ps1` 传 `-AllowInsiderDowngrade` 时写入 `project.json` 的
       `win10InsiderDowngrade=true`（显式 `:$false` 写回 false；不传沿用配置）；`new-manifest.ps1`
       不传开关时读 `project.json`；GUI `Sync-FromUi` 保存 `win10InsiderDowngrade` 并把开关透传给
       `Resolve`/`Analysis`；权限管理窗口的提示/按钮读取该配置（`Get-NovsWin10InsiderDowngradeSetting`）。
     - 测试指引的 `__MIN_OS_LINE__`/`__MIN_VERSION_WARN_LINE__` 在降级时输出降级文案。
  5. **其它**：`platforms.ps1` 的 win10 `ManifestDesc`/`BuildNotes` 同步（uap2–uap7、版本对照、
     降级选项）；`tools\project.json` 在收尾时恢复默认（platform=win10、无能力、无 win10MinVersion /
     win10InsiderDowngrade）。
- **实测（2026-12-24，Server 2022 10.0.20348，PowerShell 5.1）**：
  - 新元素清单：`new-manifest.ps1 -Platform win10 -Capabilities allJoyn,codeGeneration,objects3D,voipCall,
    phoneCallHistoryPublic,spatialPerception,backgroundMediaPlayback,userNotificationListener,remoteSystem,
    offlineMapsManagement,userDataTasks,graphicsCapture,globalMediaControl -MinVersion 10.0.17763.0`
    → exit 0；清单含 `xmlns:uap2/3/4/6/7` + `IgnorableNamespaces="uap2 uap3 uap4 uap6 uap7"`、
    `<Capability Name="allJoyn"/>`/`codeGeneration`、`<uap:Capability>` objects3D/voipCall、
    uap2/uap3/uap4/uap6/uap7 对应元素；自检通过。
  - 提醒：默认 10240 + `backgroundMediaPlayback,graphicsCapture` → WARNING 要求 10.0.17134.0
    （带发行版名“Windows 10 版本 1803（2018 年 4 月更新）”、涉及能力、风险、4 条途径）；exit 0。
  - 降级正反例：`-MinVersion 10.0.10166.0` 未启用降级 → exit 1（报错提示 `-AllowInsiderDowngrade`）；
    启用 `-AllowInsiderDowngrade` → exit 0（降级提醒 + 清单 MinVersion=10.0.10166.0）；
    `-MinVersion 10.0.9800.0 -AllowInsiderDowngrade` → exit 1（低于 9841 下限）。
  - 构建/安装：`build-signed.ps1 -Platform win10 -Capabilities <13 项新能力> -MinVersion 10.0.17763.0`
    → 构建签名成功、安装成功、`Get-AppxPackageManifest` 能力 13 项、启动存活（WWAHost）；
    **全量 54 项** → 构建/安装成功、能力计数 54、Status=Ok（本机 10.0.20348 部署栈接受全部 54 项含 uap2–uap7）；
    `-AllowInsiderDowngrade -MinVersion 10.0.10166.0 -Capabilities backgroundMediaPlayback,graphicsCapture`
    → 构建成功、`project.json` 写 `win10MinVersion=10.0.10166.0` + `win10InsiderDowngrade=true`、
    测试指引含降级提醒 → 本机安装成功（本机 20348 ≥ 10166）。
  - 版本提示：`win10-versions.ps1` 全量/`-Capability confirmAppClose,gazeInput`/`-Json` 正常（54 项、
    本机 OS 10.0.20348.0、当前配置）；GUI `-SelfTest` 通过（win10 可见 54 项 / win8 14 项；版本标签
    10.0.15063.0→1703、10.0.10166.0→旧版 Insider Preview；降级复选框/版本对照按钮存在）。
  - 回归：默认配置（win10、无能力、MinVersion 10240）重建四平台 dist 产物成功（win81/win8/win8rp/win10），
    win10 默认包安装成功、启动存活（WWAHost）。
  - **坑**：`apply_patch` 修改后 `.ps1` 的 UTF-8 BOM 会丢失 → PowerShell 5.1 把中文按 ANSI 读产生
    语法错误（用户直接 `.\gui.ps1` 实测报错）——编辑脚本后必须补 BOM 并复验语法（与 README
    “脚本必须带 BOM”一致）；本次已修复并复验。
  - **边界**：本机 10.0.20348 可接受 54 项能力，不代表旧版 Insider Preview 真机；真实 9841–10166 预览版
    的部署栈/能力支持未实测（按官方文档规则实现提醒与放宽）；`-AllowInsiderDowngrade` 仅开发测试用途。

---

## 11. GUI 终端滚动修复 + 不可用能力置灰 + Insider Preview 开发（解锁新版本功能集）+ uap11（2026-12-24 续）

- **背景**：用户反馈 ① GUI 日志终端“固定左下角”，上翻后被拉回底部；② “Insider Preview 开发”应做成
  “往上加一个大版本解锁新功能集”，同时也能“只解锁能力、不改版本”；③ 不可用能力应置灰。
- **① 日志滚动修复（gui.ps1 timer tick）**：原实现每个 250ms tick 都 `$TxtLog.ScrollToEnd()`（只要 Text 非空），
  用户上翻历史立刻被拉回底部。改为：本 tick 有新增日志时，先用 `PART_ContentHost` 的 ScrollViewer 判断
  “追加前是否停在底部”（`VerticalOffset >= ScrollableHeight - 2`），只有停在底部才 `ScrollToEnd`；
  空闲 tick 不再滚动；用户上翻后新日志到来也不会强行拉回。实测：GUI 启动正常、日志追加/自检通过。
- **② 不可用能力置灰（gui.ps1 `Update-NovsCapsAvailability`）**：权限管理面板按当前 `MinVersion` 逐项比较
  `Get-NovsCapabilityMinOs`：要求 > 当前 → 复选框 `IsEnabled=$false`（WPF 自动灰显）+ ToolTip 写“⛔ 当前不可用…
  需 MinVersion ≥ X”；已保存/已勾选但版本不足的项保留可点（可取消勾选 + 风险提示）；勾选后点“提升最低版本”
  或改主界面 MinVersion → 重新解锁；“全部取消勾选”后恢复置灰；启用 Insider Preview 开发 → 全部解锁。
  实测：默认 10240 下 56 项中置灰 38 项 / 可用 18 项（uap11 两项也在置灰列）；Insider 开启后置灰 0 项。
- **③ Insider Preview 开发（解锁新版本功能集）**：原“旧版 Insider Preview 降级开发者选项”扩展为双向：
  - 仍是 `-AllowInsiderDowngrade` / `project.json` 的 `win10InsiderDowngrade` / GUI 复选框（文案改为
    **“Insider Preview 开发（解锁新版本功能集）”**）。
  - **解锁能力**：`Update-NovsCapsAvailability -AllowInsider` → 不再置灰，全部可勾选；能力不足时仍输出
    Insider Preview 开发提醒（不再要求提升）。
  - **上限上移**：`Resolve-NovsWin10MinVersion` 启用时上限从 19045 → **10.0.26100.0**（`Get-NovsWin10InsiderMaxVersionTested`），
    下限仍 9841；未启用时 >19045 报错并提示该选项。
  - **版本表扩展**：`Get-NovsWin10ReleaseTable` 增加 Windows 11 大版本 22000（21H2）/22621（22H2）/22631（23H2）/
    26100（24H2），行加 `Family` 字段（Windows 10 / Windows 11），`Get-NovsWin10VersionLabel` 支持
    “Windows 11 版本 21H2（初始版本）”；新增 `Get-NovsWin10NextMajorVersion`（“下一个大版本”查询）；
    主界面 Insider 提示/成功态 hint 显示“可上移一个大版本到 10.0.22000.0（Windows 11 版本 21H2）”。
  - **uap11 新能力**：新增 `graphicsCaptureProgrammatic`、`graphicsCaptureWithoutBorder`（`uap11:Capability`，
    `http://schemas.microsoft.com/appx/manifest/uap/windows10/11`，最低 **10.0.19645.0**，Windows 10 预览构建）；
    `Get-NovsCapabilityElementMinOs` / `Get-NovsCapabilityNamespace` / `New-NovsCapabilitiesXml` 的 `nsOrder`
    与正则 / `new-manifest.ps1` 的 xmlns 注入全部支持 uap11；能力目录 54 → **56 项**。
  - **MaxVersionTested 动态化**：`new-manifest.ps1` 模板改为占位符 `__WIN10_MAXVERSION__`（默认 19045；
    Insider 开启且 MinVersion > 19045 时 = MinVersion）；`build-signed.ps1` 计算 `$win10MaxVersion` 并
    在清单校验/包内自检新增 MaxVersionTested 必须相等的断言；消息/测试指引同步。
  - 文案：`Get-NovsWin10MinVersionWarningText` 的 Insider 分支改为“Insider Preview 开发提醒（已启用
    「Insider Preview 开发」选项）… 能力已解锁…”；报错提示、build-signed/new-manifest 输出、测试指引同步更新。
- **实测（2026-12-24，Server 2022 10.0.20348）**：
  - 标签/解析：`Get-NovsWin10VersionLabel 10.0.22000.0 → Windows 11 版本 21H2（初始版本）`；
    未启用 insider 时 `Resolve -MinVersion 22000/26100` 报错并提示该选项；启用后返回 22000/26100；
    `27000` 被拒（>26100）；`19645` 启用后可解析。
  - 清单：`new-manifest -Capabilities graphicsCaptureProgrammatic,graphicsCaptureWithoutBorder -MinVersion 10.0.19645.0 -AllowInsiderDowngrade`
    → exit 0，含 `xmlns:uap11` + `IgnorableNamespaces="uap11"`、`<uap11:Capability …/>`、Min/Max=19645；
    `-MinVersion 10.0.22000.0 -AllowInsiderDowngrade` → MaxVersionTested=22000。
  - 构建/安装：uap11 两项 + 19645 → 构建成功、本机安装成功（caps=2、Min/Max=19645）；22000 构建成功
    （Min/Max=22000），本机 20348 安装被拒 **0x80073CFD**（低于 MinVersion，属预期，需真 Windows 11）；
    `-MinVersion 10.0.10240 -Capabilities graphicsCaptureProgrammatic`（Insider 开启）→ 构建成功 + Insider
    开发提醒 → 本机安装成功（caps=1、Min=10240/Max=19045，验证“只解锁不改版本”）；未启用 insider 时
    同样输入走普通提醒+置灰路径。
  - GUI 自检：Insider 关 → 置灰 38 项（56 项可见）；Insider 开（project.json win10InsiderDowngrade=true）→ 置灰 0 项；
    复选框/提示文案/版本对照按钮正常。`win10-versions.ps1 -Json` → caps=56、releases=18。
  - 收尾：恢复默认 project.json（platform=win10、version=1.2.9.0、无能力、无 win10MinVersion/win10InsiderDowngrade），
    重建四平台 dist 成功，安装 win10 默认包（Status=Ok、caps=0、Min=10240/Max=19045）。
  - **边界**：22000+ 需真 Windows 11 才能装（本机被拒属预期）；真实旧 Insider Preview 真机未验证；
    uap11 最低版本 19645 取自官方文档“Windows 10（内部版本 19645）”。`apply_patch` 后仍须补脚本 BOM（沿用 §10 坑）。

---

## 12. 版本对照归 Windows 11 + 不可用能力醒目显示 + 图标来源可选（2026-12-24 续）

- **① 版本对照：22000+ 归为 Windows 11**
  - `win10-versions.ps1`：对照表按 `Family` 字段输出 —— `10.0.22000.0 → Windows 11 21H2`、`22621 → Windows 11 22H2`、
    `22631 → Windows 11 23H2`、`26100 → Windows 11 24H2`（此前硬编码 `Windows 10 ` 前缀，22000+ 被误标为 Windows 10）；
    表头改“Windows 10 / Windows 11 发行版 ↔ 版本号对照表”；说明行注明“22000+ 属 Windows 11 大版本”；能力表“发行版”列
    同时去掉 Windows 10/11 前缀。
  - GUI “Win10/11 版本对照”按钮（原“Win10 版本对照”）：日志逐行用 `Get-NovsWin10VersionLabel` 输出
    “Windows 10 版本 1703（创意者更新）”/“Windows 11 版本 21H2（初始版本）”；提示行补 22000/22621/22631/26100=Win11。
  - 版本标签（`Get-NovsWin10VersionLabel`）此前已用 `Family`，本次只修对照表输出/按钮名。
- **② 不可用能力“更明显”**
  - 权限管理面板：置灰项文字后直接追加 **`⛔ 当前不可用（需 ≥ 10.0.10586.0）`**；已选但版本不足 → `⚠ 已选 · 需 ≥ x`；
    Insider 解锁 → `🔓 已解锁 · 需 ≥ x`；可用项恢复原文字。仍禁用/禁用灰显 + ToolTip 详细说明。
  - 新增窗口内顶部汇总条 `TxtAvail`（黄/绿字）：`当前 MinVersion=10.0.10240.0（…）：可用 18 项 / ⛔ 不可用 38 项
    （已置灰并在文字后标 ⛔）…`；Insider 开启时显示“已解锁全部 56 项”；全可用时绿色“全部 56 项可用”。
  - 自检新增输出：汇总条文本 + 置灰项示例文字（`musicLibrary — 音乐库   ⛔ 当前不可用（需 ≥ 10.0.10586.0）`）。
- **③ 生成图标可选来源（自己的图片 / 本程序生成）**
  - `tools\make-icons.ps1` 新增参数：`-SourceImage <一张图片>`（PNG/JPG/BMP：居中裁方形 + 高质量双三次缩放生成
    30/44/50/150 全部方形图标；启动屏 620×300 按比例居中适配）、`-SourceDir <目录>`（同名文件优先，缺的用
    `-SourceImage` 或程序生成兜底）、`-Background <#hex>`（启动屏底色，默认 #1f2430）；默认行为不变（程序生成 JS 圆角图标）。
    输出逐行标注 `[自有图片]` / `[程序生成]`，结尾统计“自有图片 N 个 / 程序生成 M 个”。
  - GUI “② 生成图标”：新增来源选择模态窗口（`New-NovsIconSourceWindow` / `Show-NovsIconSourceWindow`）——
    单选“由本程序生成默认图标” / “用我自己的图片生成”；后者含路径框 + 浏览…（OpenFileDialog，PNG/JPG/BMP 过滤）+
    确定并生成/取消；确认后 `Invoke-Tool make-icons.ps1 -SourceImage <路径>`（或默认无参）。
  - GUI 自检新增：来源选择窗口控件齐全（RbGenerate/RbCustom/TxtIconPath/BtnIconOk 等）。
- **实测（2026-12-24）**：
  - `win10-versions.ps1`：Release 列 22000 起显示 `Windows 11 21H2/22H2/23H2/24H2`；`-Json` releases=18。
  - make-icons：`-SourceImage`（400×300 测试图）→ 输出 7 个文件尺寸 44/150/30/150/30/50/620×300 全对，`[自有图片] 7 个`；
    `-SourceDir`（只放 Square150x150Logo.png + SplashScreen.png）→ 2 自有 + 5 程序生成兜底；
    默认模式恢复 `src\images` 7 个默认文件（尺寸/字节与原来一致）。
  - GUI 自检通过：置灰 38 / 可用 18 汇总条、置灰项示例文字含 ⛔、图标来源窗口控件齐全。
  - **坑（本次踩到）**：用 `[regex]::Replace($text, pattern, $replacement)` 且替换串里含 `$_`（如 `$_.IsEnabled`）时，
    .NET 会把 `$_` 当成“整个输入串”展开 → 整份脚本被注入副本（gui.ps1 一度膨胀到 1927 行）。已按插入边界精确还原为
    978 行并复核（函数/调用各一份）；后续批量替换含 `$` 的文本一律用 `String.Replace` 或先转义（`$_` → `$$_`）。

---

## 13. 第二次点击“弹窗按钮”卡死（Application.ShutdownMode，2026-12-24 修复）

- **现象**：GUI 主窗口点“权限管理”（或“② 生成图标”）第一次正常弹窗；关掉后**第二次点击** → 主窗口变灰不可用、
  没有任何窗口出现 → 像卡死。UI 线程其实还在 modal 消息循环里（`Responding=True`），但 `ShowDialog` 立即返回。
- **排查**：临时 trace 显示第二次 `New-NovsCapabilitiesWindow` 正常（checks=56、XAML loaded），但 `$w2.ShowDialog()`
  2ms 就返回且 `IsLoaded=False`；同时 `[System.Windows.Application]::Current` 变成 **null**、`Dispatcher.HasShutdownStarted`
  之外 Application 状态全空。第一次点击时 `Application.Windows.Count=0`（主窗口在 ShowDialog 前用 XamlReader 创建，未计入
  Application.Windows）→ 弹窗时 count=1 → 对话框关闭后 count=0 → 触发默认 `ShutdownMode=OnLastWindowClosed` 的
  Application 关闭 → 之后 `ShowDialog` 直接返回、主窗口保持 disabled。
- **根因**：`System.Windows.Application` 默认 `ShutdownMode = OnLastWindowClosed`；本工具链直接在脚本里
  `$win.ShowDialog()` 而未调用 `Application.Run()`，主窗口不进 `Application.Windows`，第一个对话框关闭即被当成
  “最后一个窗口关闭” → Application 关停。
- **修复**（gui.ps1，创建 Application 之后立即）：
  `[System.Windows.Application]::Current.ShutdownMode = [System.Windows.ShutdownMode]::OnExplicitShutdown`
  （由主窗口关闭来结束进程；窗口本来就在 `$win.ShowDialog()` 返回后脚本结束）。
- **验证**（UIAutomation 驱动真实 GUI 窗口）：修复前第二次点击 → 主窗口 en=False、无对话框窗口；
  修复后 权限管理 连开 2 次（hwnd 1836420 → 1901956）、生成图标 连开 2 次（6095656 → 6161192）均正常出现并可用“取消”关闭；
  应用状态保持 `OnExplicitShutdown`。GUI `-SelfTest` 通过。
- **经验**：用 PowerShell + WPF 手写 GUI（`Application` + `ShowDialog`）时务必显式设 `OnExplicitShutdown`，
  否则第一个被关闭的窗口（若它被视为 last window）会悄悄触发 Application 关停——表现为“第一次正常、第二次卡死”。

---

## 14. 校正：`uap:Capability` 基线改回 10240（1507）说明（2026-12-24）

- **用户指出**：“uap:Capability 在 1507 就支持了”。复核如下：
  - 官方 `element-uap-capability` 页仍写“最低 OS 版本 Windows 10 版本 1511（内部版本 10586）”——此前我们据此把
    `<uap:Capability>` 基线设为 10586。
  - `What's different in Windows 10` 页：**`uap` 命名空间（uap/windows10）为 Build 10240 / 1507 新增**；10586
    新增的是 `uap2`、`f2`。即 uap 命名空间本身 1507 就有。
  - 1507 时代真实清单旁证：Linphone Windows 10（`TargetDeviceFamily MinVersion="10.0.10069.0"
    MaxVersionTested="10.0.10240.0"`）使用 `<uap:Capability Name="contacts"/>`、`<uap:Capability Name="voipCall"/>`、
    `<uap:Capability Name="removableStorage"/>`。
  → 结论：`<uap:Capability>` 元素基线按 **10.0.10240.0（1507）** 计；其余不变（uap2/rescap=10586、uap3=14393、…）。
- **改动**：
  - `tools\capabilities.ps1`：`Get-NovsCapabilityElementMinOs 'uap:Capability'` 10586 → **10240**（注释记录依据与官方页矛盾）；
    头部基线注释同步。
  - 影响：库/通信类 15 项（musicLibrary、picturesLibrary、videosLibrary、removableStorage、documentsLibrary、
    objects3D、contacts、appointments、chat、phoneCall、userAccountInformation、blockedChatMessages、voipCall、
    sharedUserCertificates、enterpriseAuthentication）在默认 MinVersion=10240 时不再“不可用”。
    默认 10240 下由 **可用 18 / 置灰 38 → 可用 33 / 置灰 23**（仍置灰 23 项：gazeInput 17134、uap2–uap11 现代能力 11 项、
    rescap 11 项）。Insider 开启仍全部解锁。
  - 文档：README / 使用说明书 的基线描述同步；置灰示例改用 `backgroundMediaPlayback — 后台媒体播放 ⛔ 当前不可用（需 ≥ 10.0.14393.0）`；
    计数 23/33（§12 里的 38/18 为当时 uap=10586 的历史记录）。
- **验证**：GUI `-SelfTest` → “置灰 23 项”、汇总条“可用 33 项 / ⛔ 不可用 23 项”、示例 `gazeInput — 视线追踪 ⛔ 当前不可用（需 ≥ 10.0.17134.0）`；
  `new-manifest.ps1 -Platform win10 -Capabilities musicLibrary,contacts,removableStorage`（默认 10240）→ “最低版本满足所选能力要求”
  无警告；`-Capabilities backgroundMediaPlayback` → 仍提醒要求 10.0.14393.0；`win10-versions.ps1 -Json`：musicLibrary/contacts=10240、
  backgroundMediaPlayback=14393、graphicsCaptureProgrammatic=19645。
- **边界**：无真 1507 机器可测——依据为命名空间发布表 + 1507 时代真实清单；官方 element 页仍标 1511，若日后证实必须 10586，
  只需把该行改回。`rescap:Capability` 官方页同样标 1511（而 rescap 命名空间也在 10240 新增）——本次未动，待确认。

---

## 15. 校正：`rescap:Capability` 基线改回 10240（1507）——但按 `Name` 逐项看引入版本（2026-12-24）

- **用户指出**：`rescap:Capability` 同样可在 Windows 10 1507（10240）使用，但受限于具体权限名（Name 值）；命名空间在
  1507 的 XSD（FoundationManifestSchema.xsd / RestrictedCapabilitiesManifestSchema.xsd）中已存在，官方 element 页
  与 uap 一样统一标 1511 并不准确。1507 时代原生可用的受限权限名如 inputInjectionBrokered、
  extendedBackgroundTaskTime、enterpriseDataPolicy（用户举例写作 enterpriseDataProtection——文档里的受限能力名是
  enterpriseDataPolicy；另有 uap7:EnterpriseDataProtection 扩展元素为 1809，属另一回事）；后期新增名在 1507 无效
  （broadFileSystemAccess 1803、runFullTrust 1607、confirmAppClose/appDiagnostics/… 1703 等）。
- **复核依据**：`EmailManager`、`AppCaptureSettings`、`PackageManager` 的 API 文档均标注 “introduced in 10.0.10240.0”
  （email / appCaptureSettings / packageQuery / packageManagement 对应 1507 可用）；我们已从 microsoft/msix-packaging
  下载 2015/Threshold 版 RestrictedCapabilitiesManifestSchema.xsd 确认 rescap 元素 1507 已有，但 XSD 的 Name 只是
  通用字符串（pattern），不含名字清单——故 1507 可用性按 API 引入版本与用户提供名单判断。
- **改动**：`tools\capabilities.ps1` 的 `Get-NovsCapabilityElementMinOs 'rescap:Capability'` 10586 → **10240**；头部基线注释同步。
  **逐名称覆盖保持不变**（这些就是“后期新增名”，不受基线影响）：
  broadFileSystemAccess 17134、runFullTrust 14393、confirmAppClose 15063、appDiagnostics 15063、appCaptureServices 15063、
  devicePortalProvider 15063、unvirtualizedResources 18362。
- **影响**：未单独覆盖的 4 个受限能力（email、appCaptureSettings、packageQuery、packageManagement）归 1507 可用 →
  默认 10240 下 **可用 37 / 置灰 19**（原 33 / 23，即 §14 的数字）；仍置灰 19 项 = gazeInput 17134 + uap2–uap11 现代能力 11 项 +
  rescap 后期名称 7 项。目录仍 56 项（未新增名称；如需把 inputInjectionBrokered / extendedBackgroundTaskTime /
  enterpriseDataPolicy 等加入 GUI 目录可再补，需逐项验证部署）。
- **验证**：GUI `-SelfTest` → “置灰 19 项”、汇总条“可用 37 项 / ⛔ 不可用 19 项”、示例 `gazeInput — 视线追踪 ⛔ 当前不可用（需 ≥ 10.0.17134.0）`；
  `new-manifest -Capabilities email,packageQuery,packageManagement,appCaptureSettings`（默认 10240）→ 所需最低 10240、无警告；
  `build-signed` 同能力 → 构建 + 本机安装成功（caps=4、Min=10240/Max=19045）；`runFullTrust` 仍提醒要求 14393；随后重建并安装默认 win10 包（caps=0）。
- **边界**：无真 1507 机器可测；依据为 API 文档 “introduced in 10.0.10240.0” + 2015 XSD + 用户信息。若某名称在 1507 的真实
  可用性有出入，只需调该条目 MinOs。商店审核说明：rescap 上架需人工特批，侧载不受限（与用户说明一致）。

---

## 16. GUI“⑤ 签名并安装”对存在的产物报路径不存在—— ✅ 已修复（2026-12-25）

- **现象**：GUI 里刚用“④ 打包 .appx”生成 `dist\<平台>\...appx`（文件确实存在），点“⑤ 签名并安装”日志报
  `Resolve-Path : 找不到路径“…\tools\dist\win10”，因为该路径不存在。`；而命令行 `sign.ps1 -Out dist\win10 -Trust -Install` 正常。
- **根因**：`tools\gui.ps1` 顶部的 `$root = $PSScriptRoot` 是 **tools 目录**（用来找 tools 下的脚本与 `project.json`），
  但 `BtnSign` 处理器用 `Join-Path $root ("dist\" + $p.platform)` 拼“交付目录”，得到不存在的 `tools\dist\<平台>`；
  实际交付目录是项目根下的 `dist\<平台>`（`build-signed.ps1` 里的 `$root = Split-Path $PSScriptRoot -Parent` 才是项目根，
  两处同名变量语义不同）。`sign.ps1` 用 `Resolve-Path $Out` 找该目录下最新 `.appx`，目录不存在即抛 `ItemNotFound`。
- **修复**：
  - `tools\gui.ps1`：新增 `Get-NovsDistDir -Platform`（`(Split-Path $root -Parent)\dist\<平台>`，即项目根 `dist\<平台>`）；
    `⑤ 签名并安装` 的 `-Out` 改用它。`-SelfTest` 新增四平台输出目录断言并打印
    `签名并安装输出目录自检：…\dist\<平台>（存在=…；四平台均指向项目根 dist\<平台>）`，防止回归。
  - `tools\sign.ps1`：`-Out` 目录不存在 / 目录下没有 `.appx` 时给出明确中文提示
    （`未找到 .appx 输出目录：…（先运行 build-signed.ps1 -Platform <平台>，或在 GUI 点“④ 打包 .appx”）`），
    不再裸抛 `Resolve-Path` 的英文系统错误；显式 `-Package` 不存在也有清晰提示。定位改用 `-LiteralPath`。
- **验证（2026-12-25，本机 Server 2022）**：
  - 修复前复现：`sign.ps1 -Out <仓库>\tools\dist\win10` → `Resolve-Path : 找不到路径…tools\dist\win10`（与 GUI 日志一致）。
  - GUI `-SelfTest` 通过，新增输出行：`签名并安装输出目录自检：C:\…\js-uwp-novs\dist\win10（存在=True；四平台均指向项目根 dist\<平台>）`。
  - `sign.ps1 -Out .\tools\dist\win10`（不存在）→ 新提示 `未找到 .appx 输出目录：…（先运行 build-signed.ps1 -Platform <平台>，或在 GUI 点“④ 打包 .appx”）`；
    `sign.ps1 -Out <仓库>\dist\win10` → 正常 `Successfully signed: …\dist\win10\NoVS.JSUWP.Demo_1.2.9.0_neutral.appx`。
  - UIAutomation 驱动真实 GUI 窗口：点“卸载” → 点“⑤ 签名并安装”，日志完整走通：
    `签名主题自动匹配包清单发布者：CN=NoVS JS UWP Demo` → `Successfully signed: …\dist\win10\NoVS.JSUWP.Demo_1.2.9.0_neutral.appx` →
    `已把证书装入 LocalMachine\TrustedPeople` → `已安装（Add-AppxPackage -Path）：…\dist\win10\NoVS.JSUWP.Demo_1.2.9.0_neutral.appx` → `（完成）`；
    之后 `Get-AppxPackage -Name NoVS.JSUWP.Demo`：版本 `1.2.9.0`、`SignatureKind=Developer`、`Status=Ok`、
    `InstallLocation=C:\Program Files\WindowsApps\NoVS.JSUWP.Demo_1.2.9.0_neutral__p9r4cy8wx3svc`。
  - 收尾：`project.json` 保持默认（platform=win10、version=1.2.9.0、无能力、MinVersion=10.0.10240.0）；本机当前为 GUI ⑤ 安装的 win10 打包版（Developer 签名）。
- **提醒**：修复前已打开的 GUI 窗口仍加载着旧脚本，需关闭后重新启动 `tools\gui.ps1` 才会使用新路径。

---

## 17. 真 Win8.0 再次无法运行：`'use strict'` 下的块内函数声明（2026-12-25，✅ 已修复并用户复测）

- **现象**：本轮控制台改动后，示例程序在真 Windows 8.0 上再次无法运行；本机 Server 2022 的 6.2 兼容宿主、四平台构建自检与旧版 `check-80compat.ps1` 均未拦住。
- **根因**：`src\js\devconsole.js` 顶层是 `'use strict'`；本轮为 `selectionLineRange()` 新增的 `function lineIndex(...)` 写在了 `try { ... }` 块内。ES5 严格模式只允许 `function` 声明出现在 Program / FunctionBody 顶层，禁止出现在 `try` / `if` / `for` 等块内。真 Win8.0 的 IE10 解析该文件直接报语法错误，整个 `devconsole.js` 一行都不执行；较新的兼容宿主引擎会放行块内函数声明，所以本机 25/25 运行时测试与旧静态扫描都没暴露。同轮 `main.js` / `devconsole.js` 其余函数声明均合法（已词法复核）。
- **修复**：
  - `src\js\devconsole.js`：把 `lineIndex()` 移到 `selectionLineRange()` 函数体顶层（仍是嵌套函数声明，ES5 严格模式合法），逻辑不变；注释记录原因。
  - `tools\check-80compat.ps1`：新增 `Get-JsBlockFunctionFindings` 词法扫描（跳过注释/字符串/正则，区分函数声明与函数表达式、函数体顶层嵌套函数），拦截 `try/if/for/while` 等非函数体块内的具名 `function` 声明；同时补 `with` 规则。回归用例：`bad_try` / `bad_if` / `bad_for` 各报 1 条、exit 1，合法的函数体顶层嵌套函数/函数表达式/注释字符串 `good` 0 条、exit 0，`src` exit 0。
  - 文档同步：`README.md` #34、`使用说明书.md`（3.5 检查说明 + 5 故障排查新增行）、`tools\test-guide-template.txt`（关键保障/失败信息）。
- **验证（2026-12-25）**：
  - `cscript //E:JScript`（JScript 5.8）解析 `devconsole.js` / `main.js` 通过；全部 `tools\*.ps1` AST 解析与 UTF-8 BOM、全部 `src` js/html/css BOM 均为 True。
  - `tools\check-80compat.ps1` 通过（exit 0）；`tools\gui.ps1 -SelfTest` 通过。
  - 四平台（win81 → win8 → win8rp → win10）`build-signed.ps1 -Version 1.2.9.0` 全部 exit 0；包内 4 个源文件与 `src` 的 SHA256 完全一致、全部带 BOM；四包签名 Valid、无 `resources.pri` / `deps\`，清单与 `测试指引.txt` 平台标记正确且含新增“ES5 严格模式块内 function 声明”说明；最后 `project.json` 保持默认 `platform=win10 / 1.2.9.0 / useWinJS=false / MinVersion=10.0.10240.0`，`src\AppxManifest.xml` 末尾标记为 win10。
  - **用户真机复测已确认修复**（2026-12-25）。本机仍无真 Win8.0 RTM 机器；本机 Server 2022 的 6.2 兼容宿主不能替代真 IE10 解析器，故必须保留构建期静态检查防回归。
- **提醒**：目标机上 12-25 12:25 之前构建的旧 `dist\win8` 包仍是坏包；请使用本次重建后的 `dist\win8\`（appx 约 36.7 KB）重新安装。
