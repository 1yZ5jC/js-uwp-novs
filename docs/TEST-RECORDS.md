# 深度全记录（全平台实测，原 README 第 10 节）

> 2026-12-26 由 README.md 迁出：历史实测/排障记录全文，随版本累积。
> 新增实测记录请写入本文件（README 只保留要点与链接）。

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

