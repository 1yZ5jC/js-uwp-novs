<#
.SYNOPSIS
  用 PowerShell + GDI+（System.Drawing）生成清单引用的全部 PNG 资源。
  生成“全平台并集”（win10/win81/win8/win8rp 各自引用的尺寸都覆盖），切换平台不缺图；
  win8 与 win8rp 共用 Logo.png / SmallLogo.png 资源集。
#>
param([string]$Out = (Join-Path $PSScriptRoot '..\src\images'))

$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Drawing
New-Item -ItemType Directory -Force -Path $Out | Out-Null
$Out = (Resolve-Path $Out).Path

function New-RoundIcon {
  param([string]$File, [int]$Size)
  $bmp = New-Object System.Drawing.Bitmap $Size, $Size
  $g = [System.Drawing.Graphics]::FromImage($bmp)
  $g.SmoothingMode = [System.Drawing.Drawing2D.SmoothingMode]::AntiAlias
  $g.TextRenderingHint = [System.Drawing.Text.TextRenderingHint]::AntiAlias
  $g.Clear([System.Drawing.Color]::Transparent)

  $r = [Math]::Max(2, [int]($Size * 0.22))
  $d = 2 * $r
  $s = $Size
  $path = New-Object System.Drawing.Drawing2D.GraphicsPath
  $path.AddArc(0, 0, $d, $d, 180, 90)
  $path.AddArc($s - $d - 1, 0, $d, $d, 270, 90)
  $path.AddArc($s - $d - 1, $s - $d - 1, $d, $d, 0, 90)
  $path.AddArc(0, $s - $d - 1, $d, $d, 90, 90)
  $path.CloseFigure()
  $brush = New-Object System.Drawing.SolidBrush ([System.Drawing.Color]::FromArgb(255, 79, 110, 247))
  $g.FillPath($brush, $path)

  $font = New-Object System.Drawing.Font('Segoe UI', [float]($Size * 0.40), [System.Drawing.FontStyle]::Bold, [System.Drawing.GraphicsUnit]::Pixel)
  $sf = New-Object System.Drawing.StringFormat
  $sf.Alignment = [System.Drawing.StringAlignment]::Center
  $sf.LineAlignment = [System.Drawing.StringAlignment]::Center
  $g.DrawString('JS', $font, [System.Drawing.Brushes]::White, (New-Object System.Drawing.RectangleF(0, 0, $Size, $Size)), $sf)

  $g.Dispose()
  $bmp.Save((Join-Path $Out $File), [System.Drawing.Imaging.ImageFormat]::Png)
  $bmp.Dispose()
  Write-Host ("  + {0}  ({1}x{1})" -f $File, $Size)
}

function New-SplashScreen {
  param([string]$File, [int]$W = 620, [int]$H = 300)
  $bmp = New-Object System.Drawing.Bitmap $W, $H
  $g = [System.Drawing.Graphics]::FromImage($bmp)
  $g.SmoothingMode = [System.Drawing.Drawing2D.SmoothingMode]::AntiAlias
  $g.TextRenderingHint = [System.Drawing.Text.TextRenderingHint]::AntiAlias
  $g.Clear([System.Drawing.Color]::FromArgb(255, 31, 36, 48))

  # 中上方画一个 96px 的圆角图标
  $iconSize = 96
  $iconBmp = New-Object System.Drawing.Bitmap $iconSize, $iconSize
  $ig = [System.Drawing.Graphics]::FromImage($iconBmp)
  $ig.SmoothingMode = [System.Drawing.Drawing2D.SmoothingMode]::AntiAlias
  $ig.TextRenderingHint = [System.Drawing.Text.TextRenderingHint]::AntiAlias
  $ig.Clear([System.Drawing.Color]::Transparent)
  $r = 21; $d = 2 * $r; $s = $iconSize
  $path = New-Object System.Drawing.Drawing2D.GraphicsPath
  $path.AddArc(0, 0, $d, $d, 180, 90)
  $path.AddArc($s - $d - 1, 0, $d, $d, 270, 90)
  $path.AddArc($s - $d - 1, $s - $d - 1, $d, $d, 0, 90)
  $path.AddArc(0, $s - $d - 1, $d, $d, 90, 90)
  $path.CloseFigure()
  $brush = New-Object System.Drawing.SolidBrush ([System.Drawing.Color]::FromArgb(255, 79, 110, 247))
  $ig.FillPath($brush, $path)
  $font = New-Object System.Drawing.Font('Segoe UI', [float]($s * 0.40), [System.Drawing.FontStyle]::Bold, [System.Drawing.GraphicsUnit]::Pixel)
  $sf = New-Object System.Drawing.StringFormat
  $sf.Alignment = [System.Drawing.StringAlignment]::Center
  $sf.LineAlignment = [System.Drawing.StringAlignment]::Center
  $ig.DrawString('JS', $font, [System.Drawing.Brushes]::White, (New-Object System.Drawing.RectangleF(0, 0, $s, $s)), $sf)
  $ig.Dispose()
  $g.DrawImage($iconBmp, ([int](($W - $iconSize) / 2)), 52, $iconSize, $iconSize)
  $iconBmp.Dispose()

  $f1 = New-Object System.Drawing.Font('Segoe UI', 30, [System.Drawing.FontStyle]::Bold, [System.Drawing.GraphicsUnit]::Pixel)
  $f2 = New-Object System.Drawing.Font('Microsoft YaHei UI', 17, [System.Drawing.FontStyle]::Regular, [System.Drawing.GraphicsUnit]::Pixel)
  $fmt = New-Object System.Drawing.StringFormat
  $fmt.Alignment = [System.Drawing.StringAlignment]::Center
  $gray = New-Object System.Drawing.SolidBrush ([System.Drawing.Color]::FromArgb(255, 159, 176, 208))
  $g.DrawString('JS UWP', $f1, [System.Drawing.Brushes]::White, (New-Object System.Drawing.RectangleF(0, 172, $W, 44)), $fmt)
  $g.DrawString('无 Visual Studio / 无 SDK 工具链', $f2, $gray, (New-Object System.Drawing.RectangleF(0, 222, $W, 30)), $fmt)

  $g.Dispose()
  $bmp.Save((Join-Path $Out $File), [System.Drawing.Imaging.ImageFormat]::Png)
  $bmp.Dispose()
  Write-Host ("  + {0}  ({1}x{2})" -f $File, $W, $H)
}

Write-Host "生成图标到 $Out"
New-RoundIcon -File 'Square44x44Logo.png' -Size 44
New-RoundIcon -File 'Square150x150Logo.png' -Size 150
New-RoundIcon -File 'Square30x30Logo.png' -Size 30
New-RoundIcon -File 'Logo.png' -Size 150
New-RoundIcon -File 'SmallLogo.png' -Size 30
New-RoundIcon -File 'StoreLogo.png' -Size 50
New-SplashScreen -File 'SplashScreen.png'
