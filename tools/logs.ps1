<#
.SYNOPSIS
  免 VS 时的“错误列表”：从事件日志里搜本包名与 WWAHost 的部署/激活/崩溃记录。
 #>
param(
  [string]$Src = (Join-Path $PSScriptRoot '..\src'),
  [int]$Hours = 24
)

[xml]$m = Get-Content (Join-Path (Resolve-Path $Src) 'AppxManifest.xml') -Raw -Encoding UTF8
$ns = New-Object System.Xml.XmlNamespaceManager($m.NameTable)
$ns.AddNamespace('d', $m.DocumentElement.NamespaceURI)   # 自适应 Win10 / Win8.x 清单
$pkgName = $m.SelectSingleNode('//d:Identity', $ns).Name
$since = (Get-Date).AddHours(-$Hours)

function Cut([string]$s) {
  if ($s -and $s.Length -gt 400) { return $s.Substring(0, 400) + ' …' }
  return $s
}

foreach ($log in 'Microsoft-Windows-TWinUI/Operational', 'Microsoft-Windows-AppModel-Runtime/Admin') {
  Write-Host "==== $log ===="
  try {
    $events = @(Get-WinEvent -FilterHashtable @{ LogName = $log; StartTime = $since } -ErrorAction Stop |
      Where-Object { $_.Message -match [regex]::Escape($pkgName) -or $_.Message -match 'WWAHost' })
    if ($events.Count -eq 0) { Write-Host '（无相关记录）' }
    foreach ($e in $events) {
      '{0} [{1}] #{2}' -f $e.TimeCreated, $e.LevelDisplayName, $e.Id
      Cut $e.Message
      ''
    }
  } catch { Write-Host "（读取失败：$($_.Exception.Message)）" }
}

Write-Host '==== Application 日志中的 WWAHost 崩溃 ===='
try {
  $crashes = @(Get-WinEvent -FilterHashtable @{
    LogName = 'Application'; ProviderName = 'Application Error'; StartTime = $since
  } -ErrorAction Stop | Where-Object { $_.Message -match 'WWAHost' })
  if ($crashes.Count -eq 0) { Write-Host '（无相关记录）' }
  foreach ($c in $crashes) { Cut $c.Message; '' }
} catch { Write-Host "（读取失败：$($_.Exception.Message)）" }
