/* main.js —— 演示应用逻辑。纯 ES5，兼容 Win8.0（IE10）、Win8.1（IE11）与 Win10 UWP。 */
(function () {
  'use strict';

  /* 全平台共用页 default.html 把外链脚本放在 </body> 前：元素已存在则立即初始化，
     不依赖 DOMContentLoaded；若 <head> 里执行（元素还不存在）则等 DOMContentLoaded。 */
  function ready(fn) {
    if (document.readyState === 'loading' && !document.getElementById('clock-time')) {
      document.addEventListener('DOMContentLoaded', fn);
    } else {
      fn();
    }
  }

  function isUwp() {
    try {
      return typeof Windows !== 'undefined' && !!(Windows.Storage && Windows.Storage.ApplicationData);
    } catch (e) { return false; }
  }

  function pad2(n) { return n < 10 ? '0' + n : '' + n; }

  /* 每个功能区独立 try/catch：Win8.0 宿主对启动期未处理异常非常苛刻（可能直接终止应用），
   * 某一块在旧引擎上失败时，其余功能仍然可用，错误会尽量交给 devconsole 显示。 */
  function safeCall(label, fn) {
    try { fn(); } catch (e) {
      try {
        if (window.console && typeof window.console.error === 'function') {
          window.console.error('[main.js] ' + label + '初始化失败: ' + ((e && e.message) || e));
        }
      } catch (e2) { }
    }
  }

  /* ---- 时钟 ---- */
  function initClock() {
    var timeEl = document.getElementById('clock-time');
    var dateEl = document.getElementById('clock-date');
    var upEl = document.getElementById('clock-uptime');
    var startedAt = Date.now();
    function tick() {
      var d = new Date();
      timeEl.textContent = pad2(d.getHours()) + ':' + pad2(d.getMinutes()) + ':' + pad2(d.getSeconds());
      dateEl.textContent = d.getFullYear() + ' 年 ' + (d.getMonth() + 1) + ' 月 ' + d.getDate() +
        ' 日 · 星期' + '日一二三四五六'.charAt(d.getDay());
      var s = Math.floor((Date.now() - startedAt) / 1000);
      upEl.textContent = '本次已运行 ' + Math.floor(s / 60) + ' 分 ' + (s % 60) +
        ' 秒 —— 改完源码重启应用即可看到新代码';
    }
    tick();
    setInterval(tick, 500);
  }

  /* ---- 顶部按钮：制造各种调试事件，给 devconsole 当素材 ---- */
  function initButtons() {
    var demoIndex = 0;
    var btnLog = document.getElementById('btn-log');
    var btnThrow = document.getElementById('btn-throw');
    var btnReload = document.getElementById('btn-reload');
    var btnConsole = document.getElementById('btn-console');
    btnLog.addEventListener('click', function () {
      /* 每次点击轮换一种输出：先取出当前索引再自增，然后按索引选示例。
         早期写法只在 console.log 分支里 ++demoIndex，点一次后索引停在 1，
         之后一直重复 console.info，warn/error 永远轮不到。 */
      var n = demoIndex++;
      var demos = [
        function () { console.log('示例 console.log：', { ok: true, n: n + 1 }); },
        function () { console.info('示例 console.info：应用一直是从源码文件夹直接运行的'); },
        function () { console.warn('示例 console.warn：没有 Visual Studio 也能开发 UWP'); },
        function () { console.error('示例 console.error：payload 是一个对象', { code: 42, host: 'WWAHost' }); }
      ];
      demos[n % demos.length]();
    });
    btnThrow.addEventListener('click', function () {
      setTimeout(function () {
        throw new Error('演示异常：由 window.onerror 捕获，文件/行号/列号来自引擎本身');
      }, 0);
    });
    btnReload.addEventListener('click', function () { location.reload(); });
    /* 顶栏“控制台”按钮：显示/隐藏右下角 devconsole。控制台自己的“隐藏”按钮会把面板藏起来，
       没有这个入口就再也打不开（UWP 里没有 F12 / 地址栏）。状态由 devconsole 的 setVisible()
       同步到本按钮的 aria-pressed（面板内的“隐藏”也会同步）。 */
    if (btnConsole) {
      btnConsole.addEventListener('click', function () {
        if (window.dc && typeof window.dc.toggle === 'function') {
          window.dc.toggle();
        } else if (window.dc && typeof window.dc.show === 'function') {
          window.dc.show();
        }
      });
    }
  }

  /* ---- 待办：localStorage 持久化 ---- */
  function initTodo() {
    var KEY = 'novs.todos.v1';
    var listEl = document.getElementById('todo-list');
    var countEl = document.getElementById('todo-count');
    var inputEl = document.getElementById('todo-input');
    var formEl = document.getElementById('todo-form');
    var todos = [];
    try {
      var raw = window.localStorage.getItem(KEY);
      if (raw) { todos = JSON.parse(raw); }
    } catch (e) { todos = []; }
    /* 防御坏数据 / 旧格式：只保留合法条目 */
    var clean = [];
    if (Object.prototype.toString.call(todos) === '[object Array]') {
      for (var n = 0; n < todos.length; n++) {
        var item = todos[n];
        if (item && typeof item.text === 'string' && item.text.length > 0) {
          clean.push({ text: item.text, done: !!item.done });
        }
      }
    }
    todos = clean;

    function save() {
      try { window.localStorage.setItem(KEY, JSON.stringify(todos)); } catch (e) { }
    }

    function render() {
      listEl.textContent = '';
      for (var i = 0; i < todos.length; i++) {
        (function (idx) {
          var li = document.createElement('li');
          if (todos[idx].done) { li.className = 'done'; }
          var box = document.createElement('input');
          box.type = 'checkbox';
          box.checked = !!todos[idx].done;
          box.addEventListener('change', function () { todos[idx].done = box.checked; save(); render(); });
          var span = document.createElement('span');
          span.className = 'todo-text';
          span.textContent = todos[idx].text;
          var del = document.createElement('button');
          del.className = 'todo-del';
          del.type = 'button';
          del.textContent = '×';
          del.addEventListener('click', function () { todos.splice(idx, 1); save(); render(); });
          li.appendChild(box);
          li.appendChild(span);
          li.appendChild(del);
          listEl.appendChild(li);
        })(i);
      }
      var left = 0;
      for (var j = 0; j < todos.length; j++) { if (!todos[j].done) { left++; } }
      countEl.textContent = '共 ' + todos.length + ' 条，未完成 ' + left + ' 条';
    }

    formEl.addEventListener('submit', function (ev) {
      ev.preventDefault();
      var text = inputEl.value.replace(/^\s+|\s+$/g, '');
      if (!text) { return; }
      todos.push({ text: text, done: false });
      inputEl.value = '';
      save();
      render();
    });
    render();
  }

  /* ---- 运行环境自检 ---- */
  function initRuntime() {
    var table = document.getElementById('runtime-table');
    function row(k, v) {
      var tr = document.createElement('tr');
      var th = document.createElement('th');
      th.textContent = k;
      var td = document.createElement('td');
      td.textContent = v;
      tr.appendChild(th);
      tr.appendChild(td);
      table.appendChild(tr);
    }

    row('运行模式', isUwp()
      ? 'UWP 本地上下文（WWAHost，ms-appx://）'
      : '普通浏览器：仅用于布局/逻辑调试，无 UWP 能力');
    row('页面地址', location.href);
    row('引擎 UA', navigator.userAgent);
    row('视口', window.innerWidth + ' × ' + window.innerHeight);
    try {
      window.localStorage.setItem('novs.ping', '1');
      window.localStorage.removeItem('novs.ping');
      row('localStorage', '可用（待办数据存这里，随应用保留）');
    } catch (e) {
      row('localStorage', '不可用：' + ((e && e.message) || e));
    }
    if (isUwp()) {
      try { row('应用数据目录', Windows.Storage.ApplicationData.current.localFolder.path); }
      catch (e) { row('应用数据目录', '读取失败: ' + ((e && e.message) || e)); }
      try { row('系统首选语言', Windows.System.UserProfile.GlobalizationPreferences.languages[0]); }
      catch (e) { row('系统首选语言', '读取失败: ' + ((e && e.message) || e)); }
    }
  }

  ready(function () {
    try { if (window.__boot) { window.__boot('main.js DOMContentLoaded 回调开始'); } } catch (e) { }
    safeCall('时钟', initClock);
    safeCall('顶栏按钮', initButtons);
    safeCall('待办', initTodo);
    safeCall('运行环境', initRuntime);
    /* 启动自检横幅（#bootbar 在共用 default.html 顶部，全平台一致）：
       时钟成功初始化则隐藏；脚本未执行时横幅停留在“JavaScript 尚未执行”。 */
    try {
      var bb = document.getElementById('bootbar');
      var t = document.getElementById('clock-time');
      if (bb) {
        if (t && t.textContent !== '--:--:--') { bb.style.display = 'none'; }
        else { bb.textContent = 'JS 已执行，但时钟尚未初始化（请看右下角控制台/错误提示）'; }
      }
    } catch (e) { }
  });
})();
