# 已知问题（修复记录）

> 记录时间：2026-12-20（本机 Win8 兼容模式 WWAHost / MSAppHost 1.0 实测）。
> 原计划：控制台的两个问题先记下、后续再修。**两个问题均已在 1.2.6.0 修复并复测通过**；
> 附录里的演示轮换问题与控制台隐藏后无法重开的入口问题在 **1.2.7.0** 修复/新增。
> 验证环境：本机（Server 2022）安装 `dist\for-win80\NoVS.JSUWP.Demo_<版本>_neutral.appx`
> （appx/2010，6.2.1/6.2.1），宿主进入 8.0 兼容模式（UA `MSIE 10.0; Windows NT 6.2;
> Trident/6.0; MSAppHost/1.0`，视口 1200 × 900；缩到 616px 窗口时宿主切 320px snapped 单栏）；
> 另在 win81 / win10 包上做了同样复测。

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
