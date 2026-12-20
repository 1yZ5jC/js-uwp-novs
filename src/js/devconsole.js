/* devconsole.js —— 免 Visual Studio 的应用内调试控制台。
 *
 * VS 的 JS 调试器在无 VS 环境里拿不到，这里用最朴素的办法补上：
 *   1. 劫持 console.log/info/warn/error，把输出显示到屏幕角落；
 *   2. window.onerror 捕获未处理异常（带文件、行号、列号）；
 *   3. unhandledrejection 捕获未处理的 Promise 拒绝；
 *   4. 底部输入行可对任意表达式求值（相当于最小化的“即时窗口”）。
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

  function write(kind, parts) {
    /* 行类型类名必须带独立前缀（dc-k-*）：早期版本直接用 "dc-line dc-" + kind，
       kind 为 "log" 时生成 "dc-log"，与日志滚动区容器 .dc-log 同名——IE10 兼容宿主
       让该行命中容器的 position:absolute/top/bottom 规则，脱离文档流盖在其他日志行上，
       表现为多行日志与相邻行文字重叠（KNOWN-ISSUES #2 的真正根因）。 */
    var line = el('div', 'dc-line dc-k-' + kind);
    var d = new Date();
    line.appendChild(el('span', 'dc-time', pad2(d.getHours()) + ':' + pad2(d.getMinutes()) + ':' + pad2(d.getSeconds())));
    var msgs = [];
    for (var i = 0; i < parts.length; i++) { msgs.push(oneLine(fmt(parts[i]))); }
    line.appendChild(el('span', 'dc-body', msgs.join(' ')));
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
    var btnClear = el('button', 'dc-btn', '清空');
    var btnHide = el('button', 'dc-btn', '隐藏');
    btnClear.addEventListener('click', function () { logArea.textContent = ''; });
    btnHide.addEventListener('click', function () { setVisible(false); });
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
      /* IE10 没有 .key：用 keyCode 兜底（13=Enter, 38=↑, 40=↓） */
      var kc = ev.keyCode;
      var key = ev.key || (kc === 13 ? 'Enter' : kc === 38 ? 'ArrowUp' : kc === 40 ? 'ArrowDown' : '');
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
      log: function () { write('log', Array.prototype.slice.call(arguments)); }
    };

    /* 每次启动都恢复显示控制台：隐藏只在本次运行内有效，避免下次启动找不到入口
       （UWP 没有 F12/地址栏；脚本里仍可调用 dc.hide()/dc.show()）。 */
    setVisible(true);
    try { if (window.__boot) { window.__boot('devconsole 初始化完成，控制台已上屏'); } } catch (e) { }
    write('info', ['devconsole 已就绪：console.*、运行错误、未处理的 Promise 拒绝都会显示在这里。']);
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
