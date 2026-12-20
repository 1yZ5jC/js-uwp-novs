<#
.SYNOPSIS
  监视源码目录，检测到变化就自动重新注册（顺带重启应用）—— 相当于常驻的 F5。
.DESCRIPTION
  loose register 的安装位置就是源码目录本身，所以 HTML/JS/CSS 的修改其实
  只需重启应用；manifest 的修改则需要重新注册。这里统一用
  “重注册 + 强制关闭旧进程”一步到位。
 #>
param(
  [string]$Src = (Join-Path $PSScriptRoot '..\src'),
  [int]$DebounceMs = 600
)

$Src = (Resolve-Path $Src).Path
function Get-Signature {
  Get-ChildItem $Src -Recurse -File | Sort-Object FullName | ForEach-Object {
    '{0}|{1}|{2}' -f $_.FullName, $_.LastWriteTimeUtc.Ticks, $_.Length
  }
}

$sig = @(Get-Signature)
Write-Host "监视 $Src ，保存后自动重新注册并重启应用。Ctrl+C 退出。"
while ($true) {
  Start-Sleep -Milliseconds 800
  $now = @(Get-Signature)
  if (@(Compare-Object -ReferenceObject $sig -DifferenceObject $now).Count -gt 0) {
    $sig = $now
    Start-Sleep -Milliseconds $DebounceMs   # 等编辑器把文件写完
    & (Join-Path $PSScriptRoot 'register.ps1') -Src $Src
  }
}
