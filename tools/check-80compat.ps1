<#
.SYNOPSIS
  8.x（win8 / win8rp / win81，IE10/IE11 内核）兼容性静态检查：
  扫描 src 里的 JS/HTML/CSS，找出 8.x 宿主跑不了的语法与 API，在打包前拦住。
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
  @{ Name = 'type=module';     Pattern = '<script[^>]*type="module"' }
)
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
