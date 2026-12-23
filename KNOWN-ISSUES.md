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
