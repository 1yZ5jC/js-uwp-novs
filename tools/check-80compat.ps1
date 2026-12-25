<#
.SYNOPSIS
  8.x（win8 / win8rp / win81，IE10/IE11 内核）兼容性静态检查：
  扫描 src 里的 JS/HTML/CSS，找出 8.x 宿主跑不了的语法与 API，在打包前拦住。
  除 ES6+ 语法/API 与现代 CSS 外，还对 JS 做词法级检查：ES5 严格模式禁止在
  try/if/for 等块内声明 function（真 Win8.0 的 IE10 会把整个 JS 文件判语法错误、
  一行都不执行；新引擎会放行，必须静态拦截）。
  由 build-signed.ps1 对 compatCheck 平台自动调用；也可单独运行。
  说明：本机 Win10/Server 的宿主二进制虽为现代版本，但加载 6.2.1/6.2.1 清单时会进入
  Windows 8 兼容模式（实测 UA：MSIE 10.0; Windows NT 6.2; Trident/6.0; MSAppHost/1.0），
  真 8.0 包可直接在本机安装实测；静态检查 + 本机实测 + 真 8.0 机器确认是完整验证链。
 #>
param(
  [string]$Src = (Join-Path $PSScriptRoot '..\src'),
  # 可选的第三方库目录排除；WinJS 已不在 src\WinJS 内置拷贝（改为官方框架包），默认不需要排除
  [string[]]$ExcludeDirs = @(),
  [switch]$Quiet   # 只输出退出码（CI 用）
)

$ErrorActionPreference = 'Stop'

# 8.0 宿主 = IE10 内核：以下语法/API 均不可用
$rules = @(
  @{ Name = '箭头函数';        Pattern = '=>' },
  @{ Name = '模板字符串';      Pattern = '`' },
  @{ Name = 'let 声明';        Pattern = '\blet\s+[A-Za-z_$]' },
  @{ Name = 'const 声明';      Pattern = '\bconst\s+[A-Za-z_$]' },
  @{ Name = 'class 声明';      Pattern = '\bclass\s+[A-Za-z_$]' },
  @{ Name = '展开/剩余 ...';   Pattern = '\.\.\.' },
  @{ Name = 'async/await';     Pattern = '\basync\s+function\b|\bawait\s' },
  @{ Name = 'Promise（ES6）';  Pattern = '(?<!WinJS\.)(\bnew\s+Promise\b|\bPromise\s*\.)' },
  @{ Name = 'Symbol（ES6）';   Pattern = '\bSymbol\s*[.(]' },
  @{ Name = 'Map/Set（ES6）';  Pattern = '\bnew\s+(Map|Set|WeakMap|WeakSet)\b' },
  @{ Name = 'fetch';           Pattern = '\bfetch\s*\(' },
  @{ Name = '模块 import';     Pattern = '(?m)^\s*import\s|\bimport\s*\(' },
  @{ Name = '模块 export';     Pattern = '(?m)^\s*export\s' },
  @{ Name = '空值合并/可选链'; Pattern = '\?\?|\?\.' },
  @{ Name = 'globalThis';      Pattern = '\bglobalThis\b' },
  @{ Name = 'type=module';     Pattern = '<script[^>]*type="module"' },
  @{ Name = 'with 语句（严格模式禁用）'; Pattern = '\bwith\s*\(' }
)
# 严格模式（'use strict'）+ ES5 不允许“块内函数声明”：try/if/for/while 等块里写
#   function foo() {}
# 在真 Win8.0 的 IE10（以及 IE11）里会让整个 JS 文件报语法错误、一行都不执行；新引擎
# （本机 Server 2022 兼容宿主）会放行，所以必须静态拦截。只认语句位置的具名函数声明，
# 函数体内直接声明的嵌套函数（如 main.js 的 initClock→tick）是合法的，不误报。
function Get-JsBlockFunctionFindings {
  param([string]$Text, [string]$Rel)
  $found = @()
  $n = $Text.Length
  $i = 0
  $ln = 1
  $prev = ''
  $tokens = New-Object System.Collections.ArrayList
  while ($i -lt $n) {
    $c = $Text[$i]
    if ($c -eq "`n") { $ln++; $i++; continue }
    if ($c -eq "`r" -or $c -eq "`t" -or $c -eq ' ') { $i++; continue }
    if ($c -eq '/' -and ($i + 1) -lt $n -and $Text[$i + 1] -eq '/') {
      while ($i -lt $n -and $Text[$i] -ne "`n") { $i++ }
      continue
    }
    if ($c -eq '/' -and ($i + 1) -lt $n -and $Text[$i + 1] -eq '*') {
      $i += 2
      while (($i + 1) -lt $n -and -not ($Text[$i] -eq '*' -and $Text[$i + 1] -eq '/')) {
        if ($Text[$i] -eq "`n") { $ln++ }
        $i++
      }
      $i += 2
      continue
    }
    if ($c -eq '"' -or $c -eq "'") {
      $q = $c; $i++
      while ($i -lt $n) {
        $ch = $Text[$i]
        if ($ch -eq '\') { $i += 2; continue }
        if ($ch -eq "`n") { $ln++ }
        if ($ch -eq $q) { $i++; break }
        $i++
      }
      [void]$tokens.Add(@{ K = 'val'; V = 'str'; Line = $ln })
      $prev = 'str'
      continue
    }
    if ($c -eq '/' -and ($prev -eq '' -or $prev -match '^[=\(\[,:;!&|?]$' -or (@('return', 'typeof', 'case', 'in', 'of', 'new', 'delete', 'void', 'throw', 'else', 'do') -contains $prev))) {
      $i++; $inClass = $false
      while ($i -lt $n) {
        $ch = $Text[$i]
        if ($ch -eq '\') { $i += 2; continue }
        if ($ch -eq '[') { $inClass = $true }
        elseif ($ch -eq ']') { $inClass = $false }
        elseif ($ch -eq '/' -and -not $inClass) { $i++; break }
        elseif ($ch -eq "`n") { $ln++ }
        $i++
      }
      while ($i -lt $n -and $Text[$i] -match '[A-Za-z]') { $i++ }
      [void]$tokens.Add(@{ K = 'val'; V = 'regex'; Line = $ln })
      $prev = 'regex'
      continue
    }
    if ($c -match '[A-Za-z_$]') {
      $st = $i
      while ($i -lt $n -and $Text[$i] -match '[A-Za-z0-9_$]') { $i++ }
      $w = $Text.Substring($st, $i - $st)
      [void]$tokens.Add(@{ K = 'w'; V = $w; Line = $ln })
      $prev = $w
      continue
    }
    if ($c -match '[0-9]') {
      while ($i -lt $n -and $Text[$i] -match '[0-9A-Fa-fxX\.]') { $i++ }
      [void]$tokens.Add(@{ K = 'val'; V = '0'; Line = $ln })
      $prev = '0'
      continue
    }
    [void]$tokens.Add(@{ K = 'p'; V = [string]$c; Line = $ln })
    $prev = [string]$c
    $i++
  }
  $stack = New-Object System.Collections.ArrayList
  $paren = 0
  $m = $tokens.Count
  for ($k = 0; $k -lt $m; $k++) {
    $t = $tokens[$k]
    if ($t.K -eq 'w' -and $t.V -ceq 'function') {
      $nx = if (($k + 1) -lt $m) { $tokens[$k + 1] } else { $null }
      $pv = if ($k -gt 0) { $tokens[$k - 1] } else { $null }
      $pvV = if ($pv) { [string]$pv.V } else { '' }
      $exprCtx = $false
      if ($pv -ne $null) {
        if ($pv.K -eq 'p' -and (@('=', '(', ',', ':', '[', '!', '&', '|', '?', '+', '-', '*', '%', '<', '>') -contains $pvV)) { $exprCtx = $true }
        if ($pv.K -eq 'w' -and (@('return', 'typeof', 'new', 'delete', 'void', 'throw', 'in', 'of', 'case') -contains $pvV)) { $exprCtx = $true }
      }
      if ($nx -ne $null -and $nx.K -eq 'w' -and -not $exprCtx) {
        $inFuncBody = ($stack.Count -gt 0 -and $stack[$stack.Count - 1].IsFunc)
        if ($stack.Count -gt 0 -and -not $inFuncBody) {
          $found += [pscustomobject]@{ File = $Rel; Line = $t.Line; Rule = '块内函数声明（ES5 严格模式/真 IE10 语法错误）'; Text = ('function ' + $nx.V + '(...) 位于非函数体块内，请移到函数体顶层') }
        }
      }
      # 跳过函数名与参数表，找到函数体的 '{'（其余普通 '{' 按块入栈）
      $j = $k + 1
      $sawParen = $false
      while ($j -lt $m) {
        $tj = $tokens[$j]
        if ($tj.K -eq 'p' -and $tj.V -eq '(') { $sawParen = $true; $j++; break }
        $j++
      }
      if ($sawParen) {
        $depth = 1
        while ($j -lt $m -and $depth -gt 0) {
          $tj = $tokens[$j]
          if ($tj.K -eq 'p' -and $tj.V -eq '(') { $depth++ }
          elseif ($tj.K -eq 'p' -and $tj.V -eq ')') { $depth-- }
          $j++
        }
        while ($j -lt $m -and -not ($tokens[$j].K -eq 'p' -and $tokens[$j].V -eq '{')) { $j++ }
        if ($j -lt $m) { [void]$stack.Add(@{ IsFunc = $true; Line = $tokens[$j].Line }) }
        $k = $j
      }
      continue
    }
    if ($t.K -eq 'p') {
      if ($t.V -eq '{') { [void]$stack.Add(@{ IsFunc = $false; Line = $t.Line }) }
      elseif ($t.V -eq '}') { if ($stack.Count -gt 0) { $stack.RemoveAt($stack.Count - 1) } }
    }
  }
  return $found
}
# CSS 侧：IE10 不支持的现代布局/选择器（本页只用 inline-block + calc + 绝对定位）
$cssRules = @(
  @{ Name = 'CSS Grid';             Pattern = 'display\s*:\s*(inline-)?grid\b' },
  @{ Name = 'flex/grid gap';        Pattern = '(?<![-\w])(row-|column-)?gap\s*:' },
  @{ Name = 'CSS 变量 var(--)';     Pattern = 'var\s*\(\s*--' },
  @{ Name = 'clamp()/min()/max()';  Pattern = '(?<![-\w])(clamp|min|max)\s*\(' },
  @{ Name = '现代选择器 :is/:where/:has'; Pattern = ':is\(|:where\(|:has\(' },
  @{ Name = '逻辑属性 inset/aspect-ratio'; Pattern = '(?<![-\w])(inset|aspect-ratio)\s*:' },
  @{ Name = '容器查询/层';          Pattern = '@container|@layer' }
)

$srcPath = (Resolve-Path $Src).Path
$files = @(Get-ChildItem $srcPath -Recurse -Include *.js, *.html, *.css -File |
  Where-Object {
    $rel0 = $_.FullName.Substring($srcPath.Length + 1)
    -not (@($ExcludeDirs) | Where-Object { $_ -and ($rel0 -like "$_/*" -or $rel0 -like "$_\*") })
  })
$findings = @()
foreach ($file in $files) {
  $rel = $file.FullName.Substring($srcPath.Length + 1)
  $lines = Get-Content $file.FullName -Encoding UTF8
  $fileRules = if ($file.Extension -ieq '.css') { $cssRules } else { $rules }
  for ($i = 0; $i -lt $lines.Count; $i++) {
    foreach ($rule in $fileRules) {
      if ($lines[$i] -match $rule.Pattern) {
        $findings += [pscustomobject]@{
          File = $rel; Line = $i + 1; Rule = $rule.Name; Text = $lines[$i].Trim()
        }
      }
    }
  }
  if ($file.Extension -ieq '.js') {
    $rawText = [System.IO.File]::ReadAllText($file.FullName, [System.Text.Encoding]::UTF8)
    $findings += @(Get-JsBlockFunctionFindings -Text $rawText -Rel $rel)
  }
}

if ($findings.Count -eq 0) {
  if (-not $Quiet) {
    Write-Host '✅ 8.x 兼容性检查通过：未发现 Win8/8.1 宿主（IE10/IE11 内核）无法运行的语法/API。'
    Write-Host ("   已扫描 {0} 个文件（js/html/css）。" -f $files.Count)
  }
  exit 0
}

Write-Host ("❌ 发现 {0} 处疑似 8.x 不兼容（部分可能误报，请人工确认）：" -f $findings.Count)
$shown = 0
foreach ($fd in $findings) {
  if ($shown -ge 20) { Write-Host ("  ……其余 {0} 条略" -f ($findings.Count - $shown)); break }
  $shown++
  $txt = $fd.Text
  if ($txt.Length -gt 90) { $txt = $txt.Substring(0, 90) + '…' }
  Write-Host ("  {0}:{1}  [{2}]  {3}" -f $fd.File, $fd.Line, $fd.Rule, $txt)
}
Write-Host '说明：8.0 / 8 RP 宿主是 IE10 内核、8.1 是 IE11 内核——ES6 及以上语法、Promise/fetch 等现代 API 都不可用。'
exit 1
