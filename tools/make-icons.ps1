<#
.SYNOPSIS
  生成清单引用的全部 PNG 资源（全平台并集：win10/win81/win8/win8rp 各自引用的尺寸都覆盖，
  切换平台不缺图；win8 与 win8rp 共用 Logo.png / SmallLogo.png 资源集）。
.DESCRIPTION
  图片来源由你选择：
    1) 不传 -SourceImage / -SourceDir（默认）：本程序用 GDI+ 画 JS 圆角图标 + 620×300 启动屏；
    2) -SourceImage <一张图片>（PNG/JPG/BMP）：把你自己的图片居中裁成方形并缩放到
       30 / 44 / 50 / 150 各尺寸；启动屏 620×300 按比例居中适配（背景色 -Background 可调）；
    3) -SourceDir <目录>：目录内同名文件优先使用（Square44x44Logo.png、Square150x150Logo.png、
       Square30x30Logo.png、Logo.png、SmallLogo.png、StoreLogo.png、SplashScreen.png）；
       缺的文件用 -SourceImage 或程序生成兜底。
  4) -KeepExisting：images 输出目录里已有的同名图标直接保留（不重新生成/不裁剪覆盖），
     只补缺失的尺寸文件——导入 VS 工程（含 SplashScreen.png 等 VS 图标）后推荐使用。
  对应 GUI“② 生成图标”会弹出来源选择窗口（本程序生成 / 用我自己的图片 / 保留现有只补缺失）。
.EXAMPLE
  powershell -File tools\make-icons.ps1
  powershell -File tools\make-icons.ps1 -SourceImage D:\logo.png
  powershell -File tools\make-icons.ps1 -SourceDir D:\my-icons
  powershell -File tools\make-icons.ps1 -KeepExisting
#>
param(
  [string]$Out = (Join-Path $PSScriptRoot '..\src\images'),
  # 用你自己的图片生成全部图标（一张图片；PNG/JPG/BMP）。不传则走程序生成。
  [string]$SourceImage = '',
  # 用你自己的图片目录：目录内同名文件（Square44x44Logo.png 等）优先；缺的用 -SourceImage / 程序生成兜底。
  [string]$SourceDir = '',
  # 自有图片生成启动屏时的背景色（SplashScreen 620x300 的空白处）
  [string]$Background = '#1f2430',
  # 保留 images 下已有的同名图标（不重新生成/不裁剪覆盖）——导入 VS 工程后推荐：
  # 已有 SplashScreen.png / Logo.png 等直接使用，只补缺失的尺寸文件
  [switch]$KeepExisting
)

$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Drawing
New-Item -ItemType Directory -Force -Path $Out | Out-Null
$Out = (Resolve-Path $Out).Path
$Script:UsedCustom = 0
$Script:UsedGenerated = 0
$Script:KeptExisting = 0
function Test-KeepExisting([string]$File) {
  if (-not $KeepExisting) { return $false }
  if (Test-Path -LiteralPath (Join-Path $Out $File)) {
    Write-Host ("  = {0}  [已存在，保留不裁剪]" -f $File)
    $Script:KeptExisting++
    return $true
  }
  return $false
}

function Get-BgColor([string]$Hex) {
  try { return [System.Drawing.ColorTranslator]::FromHtml($Hex) } catch { return [System.Drawing.Color]::FromArgb(255, 31, 36, 48) }
}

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
  $Script:UsedGenerated++
  Write-Host ("  + {0}  ({1}x{1})  [程序生成]" -f $File, $Size)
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
  $Script:UsedGenerated++
  Write-Host ("  + {0}  ({1}x{2})  [程序生成]" -f $File, $W, $H)
}

function Save-SquareFromImage {
  # 把源图居中裁成方形并缩放到 $Size，保存为 $File（自有图片模式）
  param([System.Drawing.Image]$Img, [string]$File, [int]$Size)
  $w = $Img.Width; $h = $Img.Height
  $side = [Math]::Min($w, $h)
  $sx = [int](($w - $side) / 2); $sy = [int](($h - $side) / 2)
  $bmp = New-Object System.Drawing.Bitmap $Size, $Size
  $g = [System.Drawing.Graphics]::FromImage($bmp)
  $g.SmoothingMode = [System.Drawing.Drawing2D.SmoothingMode]::HighQuality
  $g.InterpolationMode = [System.Drawing.Drawing2D.InterpolationMode]::HighQualityBicubic
  $g.PixelOffsetMode = [System.Drawing.Drawing2D.PixelOffsetMode]::HighQuality
  $g.Clear([System.Drawing.Color]::Transparent)
  $dest = New-Object System.Drawing.Rectangle 0, 0, $Size, $Size
  $src = New-Object System.Drawing.Rectangle $sx, $sy, $side, $side
  $g.DrawImage($Img, $dest, $src, [System.Drawing.GraphicsUnit]::Pixel)
  $g.Dispose()
  $bmp.Save((Join-Path $Out $File), [System.Drawing.Imaging.ImageFormat]::Png)
  $bmp.Dispose()
  $Script:UsedCustom++
  Write-Host ("  + {0}  ({1}x{1})  [自有图片]" -f $File, $Size)
}

function Save-SplashFromImage {
  # 620x300 启动屏：背景色铺底 + 图片按比例居中适配（自有图片模式）
  param([System.Drawing.Image]$Img, [string]$File, [int]$W = 620, [int]$H = 300)
  $bmp = New-Object System.Drawing.Bitmap $W, $H
  $g = [System.Drawing.Graphics]::FromImage($bmp)
  $g.InterpolationMode = [System.Drawing.Drawing2D.InterpolationMode]::HighQualityBicubic
  $g.PixelOffsetMode = [System.Drawing.Drawing2D.PixelOffsetMode]::HighQuality
  $g.Clear((Get-BgColor -Hex $Background))
  $scale = [Math]::Min(($W / $Img.Width), ($H / $Img.Height))
  $dw = [int]($Img.Width * $scale); $dh = [int]($Img.Height * $scale)
  if ($dw -lt 1) { $dw = 1 }
  if ($dh -lt 1) { $dh = 1 }
  $dx = [int](($W - $dw) / 2); $dy = [int](($H - $dh) / 2)
  $g.DrawImage($Img, $dx, $dy, $dw, $dh)
  $g.Dispose()
  $bmp.Save((Join-Path $Out $File), [System.Drawing.Imaging.ImageFormat]::Png)
  $bmp.Dispose()
  $Script:UsedCustom++
  Write-Host ("  + {0}  ({1}x{2})  [自有图片]" -f $File, $W, $H)
}

# ---- 解析来源：-SourceImage（一张图）/ -SourceDir（同名目录）/ 默认程序生成 ----
$srcImgPath = ''
if ($SourceImage) {
  if (-not (Test-Path -LiteralPath $SourceImage)) { throw ("找不到 -SourceImage 指定的图片：{0}" -f $SourceImage) }
  $srcImgPath = (Resolve-Path -LiteralPath $SourceImage).Path
}
$srcDirPath = ''
if ($SourceDir) {
  if (-not (Test-Path -LiteralPath $SourceDir)) { throw ("找不到 -SourceDir 指定的目录：{0}" -f $SourceDir) }
  $srcDirPath = (Resolve-Path -LiteralPath $SourceDir).Path
}

Write-Host "生成图标到 $Out"
if ($srcImgPath) { Write-Host ("图标来源：自有图片（{0}）" -f $srcImgPath) }
elseif ($srcDirPath) { Write-Host ("图标来源：自有图片目录（{0}）——同名文件优先，缺的用程序生成兜底" -f $srcDirPath) }
else { Write-Host '图标来源：本程序生成（默认 JS 圆角图标 + 620×300 启动屏）' }

$srcImg = $null
if ($srcImgPath) {
  try { $srcImg = [System.Drawing.Image]::FromFile($srcImgPath) }
  catch { throw ("无法读取图片 {0}：{1}" -f $srcImgPath, $_.Exception.Message) }
}

$squareTargets = @(
  @{ File = 'Square44x44Logo.png'; Size = 44 },
  @{ File = 'Square150x150Logo.png'; Size = 150 },
  @{ File = 'Square30x30Logo.png'; Size = 30 },
  @{ File = 'Logo.png'; Size = 150 },
  @{ File = 'SmallLogo.png'; Size = 30 },
  @{ File = 'StoreLogo.png'; Size = 50 }
)

try {
  foreach ($t in $squareTargets) {
    if (Test-KeepExisting -File $t.File) { continue }
    $customPath = ''
    if ($srcDirPath) {
      $cand = Join-Path $srcDirPath $t.File
      if (Test-Path -LiteralPath $cand) { $customPath = $cand }
    }
    if ($customPath) {
      $ci = $null
      try { $ci = [System.Drawing.Image]::FromFile($customPath) } catch { Write-Warning ("无法读取自有图片 {0}，改用其它来源：{1}" -f $customPath, $_.Exception.Message) }
      if ($ci) { try { Save-SquareFromImage -Img $ci -File $t.File -Size $t.Size } finally { $ci.Dispose() }; continue }
    }
    if ($srcImg) { Save-SquareFromImage -Img $srcImg -File $t.File -Size $t.Size; continue }
    New-RoundIcon -File $t.File -Size $t.Size
  }
  # SplashScreen
  if (Test-KeepExisting -File 'SplashScreen.png') { $splashDone = $true } else { $splashDone = $false }
  $splashCustom = ''
  if (-not $splashDone -and $srcDirPath) {
    $cand = Join-Path $srcDirPath 'SplashScreen.png'
    if (Test-Path -LiteralPath $cand) { $splashCustom = $cand }
  }
  if ($splashCustom) {
    $si = $null
    try { $si = [System.Drawing.Image]::FromFile($splashCustom) } catch { Write-Warning ("无法读取自有启动屏 {0}，改用其它来源：{1}" -f $splashCustom, $_.Exception.Message) }
    if ($si) { try { Save-SplashFromImage -Img $si -File 'SplashScreen.png' } finally { $si.Dispose() }; $splashDone = $true }
  }
  if (-not $splashDone) {
    if ($srcImg) { Save-SplashFromImage -Img $srcImg -File 'SplashScreen.png' }
    else { New-SplashScreen -File 'SplashScreen.png' }
  }
}
finally {
  if ($srcImg) { $srcImg.Dispose() }
}

Write-Host ("完成：自有图片 {0} 个 / 程序生成 {1} 个 / 保留已有 {2} 个 → {3}" -f $Script:UsedCustom, $Script:UsedGenerated, $Script:KeptExisting, $Out)
