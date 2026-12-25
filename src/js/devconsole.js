/* devconsole.js —— 免 Visual Studio 的应用内调试控制台。
 *
 * VS 的 JS 调试器在无 VS 环境里拿不到，这里用最朴素的办法补上：
 *   1. 劫持 console.log/info/warn/error，把输出显示到屏幕角落；
 *   2. window.onerror 捕获未处理异常（带文件、行号、列号）；
 *   3. unhandledrejection 捕获未处理的 Promise 拒绝；
 *   4. 底部输入行可对任意表达式求值（相当于最小化的“即时窗口”）；
 *   5. 日志可选中、可复制：「复制」按钮（选区在日志区内按行快照复制，否则复制全部日志行）、
 *      「全选」按钮 + 鼠标拖选后 Ctrl+C；复制优先走 UWP WinRT 剪贴板，
 *      浏览器/旧宿主回退 document.execCommand('copy')，最后是 clipboard API（异步、如实反馈）；
 *   6. 输入行支持粘贴：Ctrl+V 原样可用，另提供自绘右键菜单（粘贴 / 全选 / 清空）——
 *      实测本机 WWAHost 对 <input> 不弹原生右键菜单；粘贴优先走 WinRT 剪贴板，逐级回退并如实反馈。
 * 纯 ES5，兼容 UWP 的旧渲染引擎；放在普通浏览器里同样可用。
 */
(function () {
  'use strict';

  var MAX_LINES = 400;
  var panel, logArea, input;
  var history = [];

  /* 黑匣子：把每一行日志持久化——8.0 上启动期未处理异常会触发 WWAJSE 并被系统
   * 直接杀掉（事件 2486"没有在指定的时间内启动"），屏幕内容来不及看到。
   * 日志写入 ms-appdata\LocalState\boot-log.txt（UWP）+ localStorage（兜底），
   * 崩溃后仍可从
   *   C:\Users\<用户>\AppData\Local\Packages\<包族名>\LocalState\boot-log.txt
   * 取回错误现场。 */
  var blackboxLines = [];
  try { blackboxEarly(); } catch (e) { }
  function blackboxEarly() {
    try {
      var prev = window.localStorage.getItem('novs.blackbox') || '';
      window.localStorage.setItem('novs.blackbox', prev + 'devconsole.js 编译并执行成功\n');
    } catch (e) { }
  }
  function blackbox(text) {
    try {
      blackboxLines.push(text);
      if (blackboxLines.length > 500) { blackboxLines.shift(); }
      window.localStorage.setItem('novs.blackbox', blackboxLines.join('\n'));
    } catch (e) { }
    /* Win8.0：WinRT 的异步 Promise 缺少终止错误处理时可能触发未处理拒绝；
     * 每一步都带成功/失败回调并 return null，整段包在 try/catch 里，
     * 写日志失败绝不能影响应用本身。 */
    try {
      if (!window.Windows || !Windows.Storage) { return; }
      var appData = Windows.Storage.ApplicationData.current.localFolder;
      var createOp = appData.createFileAsync('boot-log.txt', Windows.Storage.CreationCollisionOption.openIfExists);
      if (!createOp || typeof createOp.then !== 'function') { return; }
      createOp.then(function (file) {
        try {
          var appendOp = Windows.Storage.FileIO.appendTextAsync(file, text + '\r\n');
          if (appendOp && typeof appendOp.then === 'function') {
            appendOp.then(function () { }, function () { });
          }
        } catch (e2) { }
        return null;
      }, function () { return null; });
    } catch (e) { }
  }
  var historyIndex = 0;

  function el(tag, className, text) {
    var e = document.createElement(tag);
    /* 显式 type="button"：否则按钮默认是 submit，IE10 在输入框按回车会执行“隐式默认按钮”
       激活（曾因此误触控制台的“清空”按钮，清掉全部日志）。 */
    if (String(tag).toLowerCase() === 'button') {
      try { e.type = 'button'; } catch (e1) { }
      try { e.setAttribute('type', 'button'); } catch (e2) { }
    }
    if (className) { e.className = className; }
    if (text != null) { e.textContent = text; }
    return e;
  }

  function pad2(n) { return n < 10 ? '0' + n : '' + n; }

  function fmt(value) {
    try {
      if (value instanceof Error) { return value.stack || (value.name + ': ' + value.message); }
      if (typeof value === 'string') { return value; }
      if (value === undefined) { return 'undefined'; }
      if (value === null) { return 'null'; }
      /* 单行紧凑 JSON：日志内容不要真实换行（boot-log 一行一条，且旧引擎下更易读）；
         换行统一在 write() 里用 oneLine() 转成字面量 \n。 */
      var s = JSON.stringify(value);
      if (typeof s === 'undefined') { return String(value); }
      return s.length > 4000 ? s.slice(0, 4000) + ' …(截断)' : s;
    } catch (e) {
      return String(value);
    }
  }

  /* 把日志中的真实换行转成字面量 \n：屏幕每行一条、黑匣子一行一条（错误 stack 同样适用） */
  function oneLine(s) {
    return String(s).replace(/\r\n|\r|\n/g, '\\n');
  }

  function shortSrc(src) {
    var parts = String(src || '?').split('/');
    return parts.slice(-2).join('/');
  }

  /* ===== 选中与复制（新增）=====
   * 剪贴板三级回退：UWP 本机上下文用 WinRT 剪贴板（Windows 8 起可用、无用户手势限制、
   * 不受 local context 对 execCommand 的限制）；浏览器/旧宿主用 document.execCommand('copy')
   * （必须在点击等用户手势里调用，返回值诚实）；都没有才走 navigator.clipboard.writeText
   * ——它是异步的且可能被权限拒绝，因此结果由 then/回调写日志（成功/失败都如实提示），
   * 绝不乐观报成功，也不留未处理的 Promise 拒绝。
   * 返回值：true=已同步复制成功；false=同步失败；'async'=已发起异步复制（结果稍后写日志）。
   * 整段 try/catch：复制失败绝不能影响应用本身。 */
  function copyText(text) {
    var s = String(text == null ? '' : text);
    if (!s) { return false; }
    try {
      if (window.Windows && Windows.ApplicationModel && Windows.ApplicationModel.DataTransfer) {
        var dt = Windows.ApplicationModel.DataTransfer;
        if (dt.DataPackage && dt.Clipboard) {
          var dp = new dt.DataPackage();
          dp.setText(s);
          try { dp.requestedOperation = dt.DataPackageOperation.copy; } catch (e1) { }
          dt.Clipboard.setContent(dp);
          /* flush：让剪贴板内容在应用退出后仍然保留（不加的话部分系统上关闭应用即丢）。 */
          try { if (typeof dt.Clipboard.flush === 'function') { dt.Clipboard.flush(); } } catch (eFlush) { }
          return true;
        }
      }
    } catch (e) { }
    try {
      var ta = document.createElement('textarea');
      ta.value = s;
      ta.setAttribute('readonly', 'readonly');
      ta.style.position = 'fixed';
      ta.style.top = '0px';
      ta.style.left = '-9999px';
      document.body.appendChild(ta);
      var ok = false;
      try { ta.select(); ok = document.execCommand('copy'); } catch (e2) { ok = false; }
      document.body.removeChild(ta);
      if (ok) { return true; }
    } catch (e3) { }
    try {
      if (navigator.clipboard && typeof navigator.clipboard.writeText === 'function') {
        navigator.clipboard.writeText(s).then(function () {
          try { write('info', ['已复制到剪贴板（clipboard API）：' + s.length + ' 字符']); } catch (e5) { }
        }, function () {
          try { write('error', ['复制失败：剪贴板写入被拒绝（无用户手势或权限不足）。可全选后按 Ctrl+C。']); } catch (e6) { }
        });
        return 'async';
      }
    } catch (e4) { }
    return false;
  }

  /* 当前文本选区（没有或取不到返回空串；IE10 起有 window.getSelection） */
  function selectionText() {
    try {
      var s = window.getSelection ? window.getSelection() : null;
      if (s && typeof s.toString === 'function') {
        var t = s.toString();
        return t ? String(t) : '';
      }
    } catch (e) { }
    return '';
  }

  /* 日志区全部行的纯文本快照：write() 已把每行存成 data-dc-text（HH:MM:SS [kind] 内容），
     与 boot-log 同风格；逐行 CRLF 连接，粘贴进记事本/邮件即可读。 */
  function collectAllText() {
    var out = [];
    for (var i = 0; i < logArea.childNodes.length; i++) {
      var n = logArea.childNodes[i];
      if (!n || n.nodeType !== 1) { continue; }
      var t = '';
      try { t = n.getAttribute('data-dc-text') || ''; } catch (e) { t = ''; }
      if (!t) { try { t = n.textContent || ''; } catch (e2) { t = ''; } }
      if (t) { out.push(t); }
    }
    return out.join('\r\n');
  }

  /* 一键选中日志区全部文本（之后可 Ctrl+C，或直接点“复制”） */
  function selectAllLogs() {
    try {
      var sel = window.getSelection();
      if (!sel) { return; }
      if (sel.removeAllRanges) { sel.removeAllRanges(); }
      var range = document.createRange();
      range.selectNodeContents(logArea);
      if (sel.addRange) { sel.addRange(range); }
    } catch (e) { }
  }

  /* 选区覆盖的日志行序号区间 [起, 止]；选区不在日志区内返回 null。
     坑（WWAHost 实测 2026-12-25）：宿主渲染引擎的 getSelection().toString() 把块级行
     （每行一个 div）的文本直接串连，行与行之间没有任何分隔符（CR=0 LF=0），直接复制
     “选中文本”会挤成一行；而 Chromium 会插入 \n。IE10 又没有 Selection.containsNode /
     Range.intersectsNode，所以这里改用 Range（IE9+ 支持 startContainer/endContainer，且
     起止点永远按文档顺序排好）向上找所属行；拿不到 Range 时退回锚点/焦点。selectNodeContents
     时起止点就是 logArea 本身，用 offset 换算行号（起点 offset 是下一行索引，终点 offset 要减 1）。
     折叠光标（只点了一下、没有选中任何文字）不算选区，返回 null，让调用方按“无选区”处理。 */
  function selectionLineRange() {
    var count = 0;
    try { count = logArea.children.length; } catch (eCnt) { return null; }
    if (count === 0) { return null; }
    /* lineIndex 必须声明在函数体顶层，不能写进下面的 try 块：ES5 严格模式（真 Win8.0 的
       IE10 宿主严格按规范）禁止块内函数声明，整个脚本会被判语法错误、一行都不执行。
       Server 2022 的兼容宿主引擎较新会放行，真机才暴露，所以这里单独留注释。 */
    function lineIndex(node, offset, isEnd) {
      if (node === logArea) {
        if (isEnd && offset > 0) { offset = offset - 1; }
        return (offset >= count) ? count - 1 : (offset < 0 ? 0 : offset);
      }
      var n = node;
      while (n && n.parentNode !== logArea) { n = n.parentNode; }
      if (!n || n.nodeType !== 1) { return -1; }
      for (var i = 0; i < count; i++) {
        if (logArea.children[i] === n) { return i; }
      }
      return -1;
    }
    try {
      var sel = window.getSelection ? window.getSelection() : null;
      if (!sel || sel.rangeCount === 0) { return null; }
      try { if (sel.isCollapsed) { return null; } } catch (eCol) { }
      var a = -1, b = -1;
      try {
        var rg = sel.getRangeAt ? sel.getRangeAt(0) : null;
        if (rg) {
          a = lineIndex(rg.startContainer, rg.startOffset, false);
          b = lineIndex(rg.endContainer, rg.endOffset, true);
        }
      } catch (eR) { a = -1; b = -1; }
      if (a < 0 || b < 0) {
        a = lineIndex(sel.anchorNode, sel.anchorOffset, false);
        b = lineIndex(sel.focusNode, sel.focusOffset, false);
      }
      if (a < 0 || b < 0) { return null; }
      return [Math.min(a, b), Math.max(a, b)];
    } catch (e) { return null; }
  }

  /* 按行序号区间取纯文本快照（data-dc-text，与“复制全部”同格式，CRLF 连接） */
  function collectLinesText(from, to) {
    var out = [];
    for (var i = from; i <= to; i++) {
      var n = logArea.children[i];
      var t = '';
      try { t = n.getAttribute('data-dc-text') || ''; } catch (e) { t = ''; }
      if (!t) { try { t = n.textContent || ''; } catch (e2) { t = ''; } }
      if (t) { out.push(t); }
    }
    return out.join('\r\n');
  }

  /* ===== 输入框右键菜单（2026-12-25 新增）=====
   * 实测本机 Server 2022 的 WWAHost 对 <input> 不弹原生右键菜单（UIA 枚举不到菜单窗口/菜单项），
   * 因此不依赖宿主菜单，这里自绘一个最小菜单：粘贴 / 全选 / 清空（菜单项用
   * <button type="button">：可键盘操作、UIA 可见）。
   * 粘贴按宿主能力四级回退：
   *   1) WinRT Clipboard.getTextAsync —— UWP 本机上下文最可靠（异步回填）；
   *   2) window.clipboardData.getData —— IE/旧宿主同步通道；
   *   3) navigator.clipboard.readText —— 现代浏览器（需授权，异步）；
   *   4) document.execCommand('paste') —— 多数环境被禁。
   * 全部失败时如实写日志提示 Ctrl+V，绝不乐观报成功。触发用 mousedown(button=2) 与
   * contextmenu 双保险（不同引擎触发顺序不同）；打开后点菜单外任意处 / Esc 关闭。 */
  var dcMenu = null;
  var dcMenuCloser = null;
  function menuOpen() { return !!(dcMenu && dcMenu.parentNode); }
  /* 关闭器用一次性 document click：右键不产生 click 事件，因此“右键打开”与“点外关闭”
     天然不冲突——不依赖 mousedown/contextmenu 的触发顺序，也不依赖 stopPropagation
     （WWAHost 里两者都与标准浏览器不同，实测 mousedown 关闭器会立刻关掉刚打开的菜单）。 */
  function armMenuCloser() {
    if (dcMenuCloser) {
      try { document.removeEventListener('click', dcMenuCloser); } catch (e) { }
    }
    dcMenuCloser = function (ev) {
      try {
        if (dcMenu && ev.target && dcMenu.contains(ev.target)) { return; }
        closeMenu();
      } catch (e) { }
      try { document.removeEventListener('click', dcMenuCloser); } catch (e2) { }
      dcMenuCloser = null;
    };
    document.addEventListener('click', dcMenuCloser);
  }
  function closeMenu() {
    if (dcMenuCloser) {
      try { document.removeEventListener('click', dcMenuCloser); } catch (e0) { }
      dcMenuCloser = null;
    }
    if (dcMenu && dcMenu.parentNode) {
      try { dcMenu.parentNode.removeChild(dcMenu); } catch (e) { }
    }
    dcMenu = null;
  }
  function insertAtCaret(text) {
    try {
      var s = String(text == null ? '' : text);
      if (!s) { return; }
      input.focus();
      var v = input.value;
      var start = null, end = null;
      try {
        if (typeof input.selectionStart === 'number') { start = input.selectionStart; }
        if (typeof input.selectionEnd === 'number') { end = input.selectionEnd; }
      } catch (e0) { }
      if (start !== null && end !== null) {
        input.value = v.slice(0, start) + s + v.slice(end);
        var pos = start + s.length;
        try { input.setSelectionRange(pos, pos); } catch (e1) { }
      } else {
        input.value = v + s;
      }
    } catch (e) { }
  }
  function pasteFallback() {
    var ok = false;
    try { input.focus(); ok = document.execCommand('paste'); } catch (e) { ok = false; }
    if (!ok) {
      try { write('error', ['粘贴失败：当前环境不允许读取剪贴板，请用 Ctrl+V。']); } catch (e2) { }
    }
  }
  function pasteIntoInput() {
    /* 1) UWP WinRT 剪贴板 */
    try {
      if (window.Windows && Windows.ApplicationModel && Windows.ApplicationModel.DataTransfer) {
        var dt = Windows.ApplicationModel.DataTransfer;
        if (dt.Clipboard && dt.Clipboard.getContent) {
          var content = dt.Clipboard.getContent();
          var hasText = true;
          try { hasText = content.contains(dt.StandardDataFormats.text); } catch (e0) {
            try { hasText = content.contains('Text'); } catch (e0b) { hasText = true; }
          }
          if (!hasText) {
            write('info', ['剪贴板中没有文本。']);
            return;
          }
          var op = content.getTextAsync();
          if (op && typeof op.then === 'function') {
            op.then(function (r) {
              try {
                if (r) { insertAtCaret(r); }
                else { write('info', ['剪贴板中没有文本。']); }
              } catch (e1) { }
            }, function () {
              try { write('error', ['粘贴失败：WinRT 剪贴板读取被拒，请用 Ctrl+V。']); } catch (e2) { }
            });
            return;
          }
        }
      }
    } catch (e) { }
    /* 2) IE/旧宿主同步剪贴板 */
    try {
      if (window.clipboardData && typeof window.clipboardData.getData === 'function') {
        var t = window.clipboardData.getData('Text');
        if (t) { insertAtCaret(t); return; }
      }
    } catch (e3) { }
    /* 3) 现代浏览器异步 API（需要授权） */
    try {
      if (navigator.clipboard && typeof navigator.clipboard.readText === 'function') {
        navigator.clipboard.readText().then(function (r) {
          try { insertAtCaret(r); } catch (e4) { }
        }, function () {
          pasteFallback();
        });
        return;
      }
    } catch (e5) { }
    pasteFallback();
  }
  function buildMenu() {
    var m = el('div', 'dc-menu');
    m.id = 'dc-menu';
    var mkItem = function (label, fn) {
      var b = el('button', 'dc-menu-item', label);
      b.addEventListener('click', function () {
        try { fn(); } catch (e) { }
        closeMenu();
      });
      m.appendChild(b);
    };
    mkItem('粘贴', function () { pasteIntoInput(); });
    mkItem('全选', function () { input.focus(); if (input.select) { input.select(); } });
    mkItem('清空', function () { input.value = ''; input.focus(); });
    return m;
  }
  function openMenu(ev) {
    closeMenu();
    dcMenu = buildMenu();
    document.body.appendChild(dcMenu);
    var x = (ev && typeof ev.clientX === 'number' && !isNaN(ev.clientX)) ? ev.clientX : 0;
    var y = (ev && typeof ev.clientY === 'number' && !isNaN(ev.clientY)) ? ev.clientY : 0;
    if (!x && !y) {
      try {
        var r = input.getBoundingClientRect();
        x = r.left + r.width / 2;
        y = r.top;
      } catch (e0) { }
    }
    var vx = window.innerWidth || document.documentElement.clientWidth || 1024;
    var vy = window.innerHeight || document.documentElement.clientHeight || 768;
    var mw = dcMenu.offsetWidth || 110, mh = dcMenu.offsetHeight || 100;
    if (x + mw > vx - 4) { x = vx - mw - 4; }
    if (y + mh > vy - 4) { y = vy - mh - 4; }
    if (x < 4) { x = 4; }
    if (y < 4) { y = 4; }
    dcMenu.style.left = x + 'px';
    dcMenu.style.top = y + 'px';
    armMenuCloser();
  }

  /* 执行复制并把结果写进日志（先取文本再复制再写反馈：反馈行不会混进本次复制内容）。
     'async' 表示已走 clipboard API，成功/失败由 copyText 内部回调如实写日志，这里不再重复提示。
     返回值：true = 同步复制成功或异步复制已发起；false = 复制失败或没有内容。 */
  function copyWithFeedback(text, label) {
    var s = String(text == null ? '' : text);
    if (!s) {
      write('info', ['没有可复制的内容（日志区为空）。']);
      return false;
    }
    /* Windows 剪贴板惯例：把换行统一成 \r\n——「全选」+「复制」走 getSelection().toString()，
       块级元素（每行一个 div）之间引擎给的是 \n；与「复制全部」（data-dc-text 逐行 \r\n
       连接）保持一致，粘贴进记事本/邮件不会挤成一行。 */
    s = s.replace(/\r\n|\r|\n/g, '\r\n');
    var r = copyText(s);
    if (r === 'async') { return true; }
    var ok = (r === true);
    write(ok ? 'info' : 'error', [
      ok
        ? ('已复制' + label + '：' + s.length + ' 字符')
        : ('复制失败：当前环境不允许访问剪贴板（可全选后按 Ctrl+C，或从黑匣子 boot-log.txt 取日志）')
    ]);
    return ok;
  }

  function write(kind, parts) {
    /* 行类型类名必须带独立前缀（dc-k-*）：早期版本直接用 "dc-line dc-" + kind，
       kind 为 "log" 时生成 "dc-log"，与日志滚动区容器 .dc-log 同名——IE10 兼容宿主
       让该行命中容器的 position:absolute/top/bottom 规则，脱离文档流盖在其他日志行上，
       表现为多行日志与相邻行文字重叠（KNOWN-ISSUES #2 的真正根因）。 */
    var line = el('div', 'dc-line dc-k-' + kind);
    var d = new Date();
    var stamp = pad2(d.getHours()) + ':' + pad2(d.getMinutes()) + ':' + pad2(d.getSeconds());
    line.appendChild(el('span', 'dc-time', stamp));
    var msgs = [];
    for (var i = 0; i < parts.length; i++) { msgs.push(oneLine(fmt(parts[i]))); }
    line.appendChild(el('span', 'dc-body', msgs.join(' ')));
    /* 复制用纯文本快照（HH:MM:SS [kind] 内容）：collectAllText 逐行读取，不依赖 DOM 文本拼接 */
    try { line.setAttribute('data-dc-text', stamp + ' [' + kind + '] ' + msgs.join(' ')); } catch (e0) { }
    logArea.appendChild(line);
    while (logArea.childNodes.length > MAX_LINES) { logArea.removeChild(logArea.firstChild); }
    logArea.scrollTop = logArea.scrollHeight;
    /* 黑匣子持久化（崩溃后从 LocalState\boot-log.txt 取回） */
    try { blackbox('[' + kind + '] ' + msgs.join(' ')); } catch (e) { }
  }

  function setVisible(v) {
    panel.style.display = v ? 'block' : 'none';
    /* 同步顶栏“控制台”按钮的按下态（aria-pressed，IE10 支持属性选择器）：
       面板内的“隐藏”按钮和顶栏按钮都走这里，两处状态始终一致。 */
    try {
      var b = document.getElementById('btn-console');
      if (b) { b.setAttribute('aria-pressed', v ? 'true' : 'false'); }
    } catch (e) { }
  }

  function evalCode(code) {
    /* 先当表达式求值；失败再当语句执行——模拟即时窗口的手感 */
    try {
      try {
        var asExpr = new Function('return (' + code + ');');
        return { ok: true, value: asExpr() };
      } catch (exprErr) {
        new Function(code)();
        return { ok: true, value: undefined };
      }
    } catch (e) {
      return { ok: false, error: e };
    }
  }

  function init() {
    if (document.getElementById('dc-panel')) { return; } /* 幂等 */

    panel = el('div'); panel.id = 'dc-panel';

    var head = el('div', 'dc-head');
    head.appendChild(el('span', 'dc-title', '控制台 · devconsole.js（无需 Visual Studio）'));
    var btnCopy = el('button', 'dc-btn dc-btn-copy', '复制');
    var btnSelAll = el('button', 'dc-btn dc-btn-selall', '全选');
    var btnClear = el('button', 'dc-btn dc-btn-clear', '清空');
    var btnHide = el('button', 'dc-btn dc-btn-hide', '隐藏');
    btnCopy.addEventListener('click', function () {
      /* 选区在日志区内 → 按行快照复制（WWAHost 选区文本无行分隔符，见 selectionLineRange 注释）；
         选区不在日志区内 → 原样复制所见选区文本；没有选区 → 复制全部日志行 */
      var range = selectionLineRange();
      if (range) { copyWithFeedback(collectLinesText(range[0], range[1]), '选中文本'); return; }
      var sel = selectionText();
      copyWithFeedback(sel ? sel : collectAllText(), sel ? '选中文本' : '全部日志');
    });
    /* 坑：mousedown 的默认行为会先清空当前文本选区——不在这一步拦住的话，
       点“复制”的瞬间选区就被清掉，click 里 getSelection() 拿到空串，
       表现成“明明选中了，点复制却复制了全部”。 */
    btnCopy.addEventListener('mousedown', function (ev) {
      if (ev.preventDefault) { ev.preventDefault(); }
    });
    btnSelAll.addEventListener('click', function () { selectAllLogs(); });
    btnClear.addEventListener('click', function () { logArea.textContent = ''; });
    btnHide.addEventListener('click', function () { setVisible(false); });
    head.appendChild(btnCopy);
    head.appendChild(btnSelAll);
    head.appendChild(btnClear);
    head.appendChild(btnHide);

    /* 容器类名不要与行类型类名（dc-k-*）或任何其它元素重名 */
    logArea = el('div', 'dc-logarea');

    var inputRow = el('div', 'dc-inputrow');
    inputRow.appendChild(el('span', 'dc-prompt', '›'));
    input = document.createElement('input');
    input.className = 'dc-input';
    input.type = 'text';
    input.placeholder = '输入表达式回车执行，例如 1+1 或 location.href';
    input.addEventListener('keydown', function (ev) {
      /* IE10 没有 .key：用 keyCode 兜底（13=Enter, 38=↑, 40=↓, 27=Esc） */
      var kc = ev.keyCode;
      var key = ev.key || (kc === 13 ? 'Enter' : kc === 38 ? 'ArrowUp' : kc === 40 ? 'ArrowDown' : '');
      if (kc === 27 && menuOpen()) {
        closeMenu();
        ev.preventDefault();
        return;
      }
      if (key === 'Enter' || kc === 13) {
        /* 必须拦住回车的默认动作：IE10 兼容宿主会把它当成“激活隐式默认按钮”，
           曾导致求值回车后误触控制台“清空”按钮。空输入也拦。 */
        ev.preventDefault();
        if (ev.stopPropagation) { ev.stopPropagation(); }
        var code = input.value.replace(/^\s+|\s+$/g, '');
        if (!code) { return; }
        history.push(code);
        historyIndex = history.length;
        input.value = '';
        write('cmd', ['› ' + code]);
        var r = evalCode(code);
        if (r.ok) {
          if (typeof r.value !== 'undefined') { write('ret', [r.value]); }
        } else {
          write('error', [r.error]);
        }
      } else if (key === 'ArrowUp') {
        if (historyIndex > 0) { historyIndex--; input.value = history[historyIndex]; }
        ev.preventDefault();
      } else if (key === 'ArrowDown') {
        if (historyIndex < history.length - 1) { historyIndex++; input.value = history[historyIndex]; }
        else { historyIndex = history.length; input.value = ''; }
        ev.preventDefault();
      }
    });
    /* keypress 阶段再兜底拦一次 Enter（某些 IE10 路径上 keypress 仍会触发默认按钮激活） */
    input.addEventListener('keypress', function (ev) {
      var kc = ev.keyCode || ev.which;
      if (kc === 13) {
        ev.preventDefault();
        if (ev.stopPropagation) { ev.stopPropagation(); }
      }
    });
    inputRow.appendChild(input);

    panel.appendChild(head);
    panel.appendChild(logArea);
    panel.appendChild(inputRow);
    document.body.appendChild(panel);

    /* 输入框右键菜单：mousedown(button=2) 与 contextmenu 双触发 + 文档级“点外关闭” */
    input.addEventListener('mousedown', function (ev) {
      try {
        if (ev.button === 2) { openMenu(ev); }
      } catch (e) { }
    });
    input.addEventListener('contextmenu', function (ev) {
      try {
        if (ev.preventDefault) { ev.preventDefault(); }
        openMenu(ev);
      } catch (e) { }
      return false;
    });

    /* 劫持 console.*，保留原始实现。
     * 坑（8.0 实测）：Windows 8.0 发布版宿主里可能没有 console 对象（8.1 起才常驻），
     * 且 IE10 的 console 可能是属性不可写的宿主对象。任何一步抛异常都可能在 8.0
     * 启动期触发 WWAJSE 杀进程——整段必须 try/catch，替换失败就安静降级。 */
    try {
      var nativeConsole = window.console;
      var consoleNames = ['log', 'info', 'warn', 'error', 'debug'];
      var shim = {};
      for (var ci = 0; ci < consoleNames.length; ci++) {
        (function (name) {
          var original = (nativeConsole && typeof nativeConsole[name] === 'function')
            ? function () {
                try { nativeConsole[name].apply(nativeConsole, arguments); } catch (e) { }
              }
            : function () { };
          shim[name] = function () {
            write(name, Array.prototype.slice.call(arguments));
            original.apply(null, arguments);
          };
        })(consoleNames[ci]);
      }
      var replaced = false;
      try {
        window.console = shim;
        replaced = (window.console === shim);
      } catch (e) { replaced = false; }
      if (!replaced && window.console) {
        /* console 对象不可整体替换：退回逐方法打补丁（同样逐个 try/catch） */
        for (var cj = 0; cj < consoleNames.length; cj++) {
          try { window.console[consoleNames[cj]] = shim[consoleNames[cj]]; } catch (e2) { }
        }
      }
    } catch (e) { }

    try {
      window.onerror = function (message, source, lineno, colno) {
        try {
          write('error', [message + '  @ ' + shortSrc(source) + ':' + lineno + ':' + colno]);
        } catch (e) { }
        /* 必须返回 true 吞掉默认的“未处理错误”处理：本机 1.2.1.0 win8 兼容包实测，
           返回 false 时点“抛个异常”会让 WWAHost 立刻被杀，连异步 boot-log 都来不及落盘；
           返回 true 后错误仍会写进控制台/黑匣子，应用继续运行。 */
        return true;
      };
    } catch (e) { }

    try {
      window.addEventListener('unhandledrejection', function (ev) {
        try { write('error', ['未处理的 Promise 拒绝: ' + fmt(ev.reason)]); } catch (e) { }
      });
    } catch (e) { }

    window.dc = {
      show: function () { setVisible(true); },
      hide: function () { setVisible(false); },
      toggle: function () { setVisible(!(panel.style.display !== 'none')); },
      isVisible: function () { return panel.style.display !== 'none'; },
      clear: function () { logArea.textContent = ''; },
      log: function () { write('log', Array.prototype.slice.call(arguments)); },
      copyAll: function () { return copyWithFeedback(collectAllText(), '全部日志'); },
      copySelection: function () {
        var range = selectionLineRange();
        if (range) { return copyWithFeedback(collectLinesText(range[0], range[1]), '选中文本'); }
        var s = selectionText();
        return copyWithFeedback(s ? s : collectAllText(), s ? '选中文本' : '全部日志');
      },
      selectAll: function () { selectAllLogs(); }
    };

    /* 每次启动都恢复显示控制台：隐藏只在本次运行内有效，避免下次启动找不到入口
       （UWP 没有 F12/地址栏；脚本里仍可调用 dc.hide()/dc.show()）。 */
    setVisible(true);
    try { if (window.__boot) { window.__boot('devconsole 初始化完成，控制台已上屏'); } } catch (e) { }
    write('info', ['devconsole 已就绪：console.*、运行错误、未处理的 Promise 拒绝都会显示在这里；日志可拖选，右上角「复制/全选」可一键复制。']);
  }

  function safeInit() {
    try { init(); } catch (e) {
      /* 最后一道保险：控制台自身初始化失败也绝不让未处理异常冒到宿主 */
      try { window.localStorage.setItem('novs.devconsole.error', String((e && e.message) || e)); } catch (e2) { }
    }
  }

  /* 全平台共用页 default.html 把外链脚本放在 </body> 前：body 已存在则立即初始化，
     不依赖 DOMContentLoaded；若在 <head> 里执行（body 还不存在）则等 DOMContentLoaded。 */
  if (document.readyState === 'loading' && !document.body) {
    document.addEventListener('DOMContentLoaded', safeInit);
  } else {
    safeInit();
  }
})();
