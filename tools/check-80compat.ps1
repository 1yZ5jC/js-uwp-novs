<#
  .SYNOPSIS
  兼容性静态检查（按包的目标最低构建号分级）：
  扫描 src 里的 JS/HTML/CSS，找出目标宿主（8.x 的 IE10/IE11、win10 的 EdgeHTML 12-18）
  跑不了的语法与 API，在打包前拦住。
  -MinBuild = 包目标最低 Windows 构建号：win8=9200（IE10）、win8rp=8400（IE10 RP）、
  win81=9600（IE11）、win10=清单 MinVersion 的构建段（10240=EdgeHTML 12 … 19045=EdgeHTML 18）。
  规则标注 Since（特性从哪个构建起可用）：目标 MinBuild < Since 才报告。
  例如 Win10 目标（MinBuild>=10240）不报 ES6 语法/Promise/Map（EdgeHTML 12 起可用），
  但仍报 fetch（14393 起）、async/await（15063 起）、模块/可选链/globalThis（永不）。
  由 build-signed.ps1 按平台与 MinVersion 自动计算并调用；也可单独运行。
#>
param(
  [string]$Src = (Join-Path $PSScriptRoot '..\src'),
  [string[]]$ExcludeDirs = @(),
  # 包目标最低 Windows 构建号：0 = 所有规则全开（最严）；win8=9200、win8rp=8400、win81=9600、
  # win10 用清单 MinVersion 的构建段（10240/10586/14393/15063/16299/17134/17763/18362/19041+）
  [int]$MinBuild = 0,
  [int]$MaxBuild = 0,   # 仅用于报告（目标最高构建）
  [switch]$Quiet
)

$ErrorActionPreference = 'Stop'

# 规则标注 Since = 特性从哪个 Windows 构建起可用；MinBuild < Since 才报告
$rules = @(
  @{ Name = '箭头函数';        Pattern = '=>' ;                                  Since = 10240 },
  @{ Name = '模板字符串';      Pattern = '`' ;                                   Since = 10240 },
  @{ Name = 'let 声明';        Pattern = '\blet\s+[A-Za-z_$]' ;                  Since = 10240 },
  @{ Name = 'const 声明';      Pattern = '\bconst\s+[A-Za-z_$]' ;                Since = 10240 },
  @{ Name = 'class 声明';      Pattern = '\bclass\s+[A-Za-z_$]' ;                Since = 10240 },
  @{ Name = '展开/剩余 ...';   Pattern = '\.\.\.' ;                              Since = 10240 },
  @{ Name = 'Promise（ES6）';  Pattern = '(?<!WinJS\.)(\bnew\s+Promise\b|\bPromise\s*\.)' ; Since = 10240 },
  @{ Name = 'Symbol（ES6）';   Pattern = '\bSymbol\s*[.(]' ;                     Since = 10240 },
  @{ Name = 'Map/Set/WeakMap（IE11+/Edge）'; Pattern = '\bnew\s+(Map|Set|WeakMap|WeakSet)\b' ; Since = 9600 },
  @{ Name = 'fetch';           Pattern = '\bfetch\s*\(' ;                        Since = 14393 },
  @{ Name = 'async/await';     Pattern = '\basync\s+function\b|\bawait\s' ;      Since = 15063 },
  @{ Name = '模块 import';     Pattern = '(?m)^\s*import\s|\bimport\s*\(' ;      Since = 99999999 },
  @{ Name = '模块 export';     Pattern = '(?m)^\s*export\s' ;                    Since = 99999999 },
  @{ Name = '空值合并/可选链'; Pattern = '\?\?|\?\.' ;                           Since = 99999999 },
  @{ Name = 'globalThis';      Pattern = '\bglobalThis\b' ;                      Since = 99999999 },
  @{ Name = 'type=module';     Pattern = '<script[^>]*type="module"' ;           Since = 99999999 },
  @{ Name = 'with 语句（严格模式禁用）'; Pattern = '\bwith\s*\(' ;                 Since = 99999999 }
)
$rules = @($rules | Where-Object { $MinBuild -lt $_.Since })

function Get-EngineName([int]$Build) {
  if ($Build -le 8400) { return 'IE10（Win8RP 内核）' }
  if ($Build -le 9200) { return 'IE10（Win8.0 内核）' }
  if ($Build -le 9600) { return 'IE11（Win8.1 内核）' }
  if ($Build -lt 10586) { return 'EdgeHTML 12（Windows 10 1507）' }
  if ($Build -lt 14393) { return 'EdgeHTML 13（Windows 10 1511）' }
  if ($Build -lt 15063) { return 'EdgeHTML 14（Windows 10 1607）' }
  if ($Build -lt 16299) { return 'EdgeHTML 15（Windows 10 1703）' }
  if ($Build -lt 17134) { return 'EdgeHTML 16（Windows 10 1709）' }
  if ($Build -lt 17763) { return 'EdgeHTML 17（Windows 10 1803）' }
  return 'EdgeHTML 18（Windows 10 1809 / 1903+）'
}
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
# CSS 侧：现代布局/选择器按 Since 分级（目标 MinBuild < Since 才报）
$cssRules = @(
  @{ Name = 'CSS Grid（Edge 16 起）';   Pattern = 'display\s*:\s*(inline-)?grid\b' ; Since = 16299 },
  @{ Name = 'flex/grid gap（不支持）';  Pattern = '(?<![-\w])(row-|column-)?gap\s*:' ; Since = 99999999 },
  @{ Name = 'CSS 变量 var(--)（Edge 15 起）'; Pattern = 'var\s*\(\s*--' ; Since = 15063 },
  @{ Name = 'clamp()/min()/max()（不支持）'; Pattern = '(?<![-\w])(clamp|min|max)\s*\(' ; Since = 99999999 },
  @{ Name = '现代选择器 :is/:where/:has（不支持）'; Pattern = ':is\(|:where\(|:has\(' ; Since = 99999999 },
  @{ Name = '逻辑属性 inset/aspect-ratio（不支持）'; Pattern = '(?<![-\w])(inset|aspect-ratio)\s*:' ; Since = 99999999 },
  @{ Name = '容器查询/层（不支持）';    Pattern = '@container|@layer' ; Since = 99999999 }
)

$srcPath = (Resolve-Path $Src).Path
$files = @(Get-ChildItem $srcPath -Recurse -Include *.js, *.html, *.css -File |
  Where-Object {
    $rel0 = $_.FullName.Substring($srcPath.Length + 1)
    -not (@($ExcludeDirs) | Where-Object { $_ -and ($rel0 -like "$_/*" -or $rel0 -like "$_\*") })
  })
$findings = @()
$blockFnApplies = ($MinBuild -lt 10240)   # 块内函数声明：IE10/IE11 报语法错误，EdgeHTML（ES6 语义）放行
foreach ($file in $files) {
  $rel = $file.FullName.Substring($srcPath.Length + 1)
  $lines = @(Get-Content $file.FullName -Encoding UTF8)   # @()：单行文件时 Get-Content 返回标量，$lines[$i] 会按字符索引（实测踩坑）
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
  if ($file.Extension -ieq '.js' -and $blockFnApplies) {
    $rawText = [System.IO.File]::ReadAllText($file.FullName, [System.Text.Encoding]::UTF8)
    $findings += @(Get-JsBlockFunctionFindings -Text $rawText -Rel $rel)
  }
}

$engineLine = '目标最低构建 ' + $MinBuild + '（' + (Get-EngineName $MinBuild) + '）' + $(if ($MaxBuild -gt 0) { ' ～ 最高 ' + $MaxBuild + '（' + (Get-EngineName $MaxBuild) + '）' } else { '' })
if ($findings.Count -eq 0) {
  if (-not $Quiet) {
    Write-Host ('✅ 兼容性检查通过：' + $engineLine + '，未发现目标引擎无法运行的语法/API。')
    Write-Host ("   已扫描 {0} 个文件（js/html/css）。" -f $files.Count)
  }
  exit 0
}

Write-Host ('❌ 发现 {0} 处目标引擎（' + $MinBuild + ' 起）无法运行或不确定的用法（部分可能误报，请人工确认）：' -f $findings.Count)
$shown = 0
foreach ($fd in $findings) {
  if ($shown -ge 20) { Write-Host ("  ……其余 {0} 条略" -f ($findings.Count - $shown)); break }
  $shown++
  $txt = $fd.Text
  if ($txt.Length -gt 90) { $txt = $txt.Substring(0, 90) + '…' }
  Write-Host ("  {0}:{1}  [{2}]  {3}" -f $fd.File, $fd.Line, $fd.Rule, $txt)
}
Write-Host '说明：规则按 Since（特性可用的最低构建）过滤——目标 MinBuild 及以上构建已支持的不报；模块/可选链/globalThis 等 EdgeHTML 也不支持，始终报告。'
exit 1
