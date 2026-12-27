<#
.SYNOPSIS
  纯 PowerShell 打包 .appx（OPC/ZIP 容器）——按目标系统代次自动选择 ZIP 结构。

.DESCRIPTION
  不用任何 SDK。三块元数据的格式来源：

    1) [Content_Types].xml —— 标准 OPC 命名空间
       （http://schemas.openxmlformats.org/package/2006/content-types，不是 appx/2010！
        用错会得到 0x8007000D“数据无效”）；.xml 的 Default 直接写 manifest 类型；
        Override 只给 AppxBlockMap.xml；条目位置：modern=最后、win80=也放最后（与黄金样本一致）。

    2) AppxBlockMap.xml —— 完整性映射：
       - <File Name="images\a.png" Size="709" LfhSize="58">：Name 反斜杠路径；
         Size=未压缩大小；LfhSize=ZIP 本地头大小（30+文件名字节数）；
       - <Block Hash="..." Size="815"/>：Hash=【未压缩】数据的 SHA256（64KiB 分块、
         不足不补零），Size=【压缩后】字节长度——所以所有块一律 deflate（带 Size）；
       - 只列“载荷文件 + AppxManifest.xml”，不含自身与 [Content_Types].xml；
       - 压缩按 64KiB 块【独立 deflate】（每块是完整 deflate 流）。

    3) ZIP 结构（-ZipStyle 可覆盖；默认 classic）：
        - classic（默认；8.x 与 UAP 清单都用它）：传统 ZIP（v20、真实大小、无描述符、无 ZIP64）。
          **signtool 可识别并签名**；本机实测 win8(2010)/win81/win10(UAP) 的 classic 签名包
          均可安装并启动（win8 用 6.2.1/6.2.1 清单、无 PRI）。build-signed 用它。
        - win80（实验/结构对照，不用于交付）：逐字段镜像真 Win8.0 makeappx 包
          （黄金参照 = 用户提供的 RECRUITCO 原包）：vM/vN=45、flags=8、本地头 CRC/大小置零、
          数据后跟描述符（0x08074B50 + crc + csize + usize=0）、ZIP64 EOCD + locator + 全 FF EOCD。
          注意：该结构 signtool 不认（“not recognized”），仅作结构研究/对照用。
        - 2026-12-20 之前 classic 曾被误判为“不可签名”，根因是下方 2.5 的 Method 字段缺失导致
          AppxBlockMap.xml / [Content_Types].xml 条目损坏；修复后 classic 可正常签名。

    4) CRC32 用 Add-Type 内联 C#：PS 5.1 的 -shr/-bxor 在 long 域组合时结果与标准
       CRC32 不符（实测 '123456789' 得 0x20D421B6 而非 0xCBF43926），而 .NET 解包不校验
       CRC、AppX 部署校验——错 CRC 直接导致“0x8007000D 数据无效”。脚本启动自检。

    2.5) 坑（2026-12-20 修复）：$bmObj / $ctObj 必须显式写 Method = 8（deflate）。早期对象里漏了
         Method，写头时取到 $null→0（stored），但数据是压缩后的字节且大小按未压缩写——
         AppxBlockMap.xml 与 [Content_Types].xml 两个条目损坏：unsigned 时部署可能因容错而放过，
         但 signtool(AppxSip) 直接拒签“file format ... not recognized”，解包工具也读不出这两个
         文件。补上 Method = 8 后 ZIP 自检通过、signtool 签名成功、Add-AppxPackage 安装运行正常。
    5) 8.0 机器实测：MaxVersionTested 6.3.0 的包在 8.0 部署栈报 0x8007000D——
       8.0 目标必须用 6.2.1/6.2.1 清单（Win8RP 对照范例用 6.2.0/6.2.0，new-manifest.ps1 已固化）；
       打包统一走 classic，交付目录 dist\<平台>\ 由 build-signed.ps1 一键生成（含通用 install.ps1）。
 #>
param(
  [string]$Src = (Join-Path $PSScriptRoot '..\src'),
  [string]$Out = (Join-Path $PSScriptRoot '..\dist'),
  [string]$Name,
  [string]$Publisher,
  [string]$Version,
  # auto = classic；classic / win80 = 强制指定（win80 仅结构对照，不可签名）
  [ValidateSet('auto', 'classic', 'win80')][string]$ZipStyle = 'auto'
)

$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.IO.Compression | Out-Null

# ---- CRC32（Add-Type 内联 C#；启动自检标准校验值 '123456789' -> 0xCBF43926）----
if (-not ('Crc32Net' -as [type])) {
  Add-Type -TypeDefinition @"
public static class Crc32Net {
  private static uint[] table;
  static Crc32Net() {
    table = new uint[256];
    for (uint i = 0; i < 256; i++) {
      uint c = i;
      for (int j = 0; j < 8; j++) { c = ((c & 1) == 1) ? (0xEDB88320 ^ (c >> 1)) : (c >> 1); }
      table[i] = c;
    }
  }
  public static uint Compute(byte[] data) {
    uint crc = 0xFFFFFFFFu;
    foreach (byte b in data) { crc = table[(crc ^ b) & 0xFF] ^ (crc >> 8); }
    return crc ^ 0xFFFFFFFFu;
  }
}
"@
}
$check = [Crc32Net]::Compute([System.Text.Encoding]::ASCII.GetBytes('123456789'))
if ($check -ne [uint32]3421780262) { throw ('CRC32 自检失败：0x{0:X8}（期望 0xCBF43926）' -f $check) }
function Get-Crc32([byte[]]$data) { [Crc32Net]::Compute($data) }

$manifestPath = Join-Path $Src 'AppxManifest.xml'
if (-not (Test-Path $manifestPath)) { throw "未找到 $manifestPath" }

# ---- 归一化 8.3 短路径（%TEMP% 常见 ADMINI~1 形态）----
if (-not ('LongPath' -as [type])) {
  Add-Type -TypeDefinition @"
public static class LongPath {
  [System.Runtime.InteropServices.DllImport("kernel32.dll", CharSet=System.Runtime.InteropServices.CharSet.Unicode)]
  public static extern uint GetLongPathName(string shortPath, System.Text.StringBuilder buf, uint len);
  public static string Get(string p) {
    var sb = new System.Text.StringBuilder(1024);
    var n = GetLongPathName(p, sb, 1024);
    return (n > 0 && n < 1024) ? sb.ToString(0, (int)n) : p;
  }
}
"@
}
$Src = [LongPath]::Get($Src)

# ---- 读取清单，可选覆盖 Identity 属性 ----
$manifest = [System.IO.File]::ReadAllText($manifestPath)
foreach ($pair in @(@('Name', $Name), @('Publisher', $Publisher), @('Version', $Version))) {
  if ($pair[1]) {
    $attr = $pair[0]
    $val = $pair[1]
    $manifest = $manifest -replace "(<Identity\b[^>]*?\b$attr=`")[^`"]*(`")", ('${1}' + $val + '${2}')
  }
}
if ($manifest -notmatch '<Identity\b[^>]*\bName="([^"]+)"') { throw '清单缺少 Identity/Name' }
$pkgName = $Matches[1]
if ($manifest -match '<Identity\b[^>]*\bVersion="([^"]+)"') { $ver = $Matches[1] } else { $ver = '1.0.0.0' }

# ---- ZIP 结构选择：默认 classic（signtool 可签名）；win80 仅作结构对照 ----
$is80Manifest = $manifest.Contains('http://schemas.microsoft.com/appx/2010/manifest')
$maxTested = '10.0.0.0'
if ($manifest -match '<OSMaxVersionTested>([^<]+)</OSMaxVersionTested>') { $maxTested = $Matches[1] }
$autoStyle = 'classic'
$style = if ($PSBoundParameters.ContainsKey('ZipStyle')) { $ZipStyle } else { $autoStyle }
$useDescriptor = ($style -eq 'win80')

# ---- 收集源码文件（逐级枚举拼相对路径）----
# 坑：绝不用 FullName.Substring 切相对路径——$Src 含 ..\ 或 8.3 短路径时，
# 枚举返回的 FullName 前缀长度与 $Src 不一致，条目名会被切成 allLogo.png 这种残缺尾巴，
# 部署直接报“数据无效”。逐级用 -LiteralPath 枚举、只取 .Name 拼前缀，天然免疫。
$payload = @()
function Add-PayloadFiles([string]$dir, [string]$prefix) {
  foreach ($d in (Get-ChildItem -LiteralPath $dir -Directory -Force)) {
    Add-PayloadFiles $d.FullName ($prefix + $d.Name + '/')
  }
  foreach ($f in (Get-ChildItem -LiteralPath $dir -File -Force)) {
    $rel = $prefix + $f.Name
    if ($rel -eq '[Content_Types].xml' -or $rel -eq 'AppxBlockMap.xml' -or $rel -eq 'AppxManifest.xml') { continue }
    $script:payload += [pscustomobject]@{ Name = $rel; Bytes = [System.IO.File]::ReadAllBytes($f.FullName); Time = $f.LastWriteTime }
  }
}
Add-PayloadFiles $Src ''
$payload = @($payload | Where-Object { $_.Name -ne 'AppxManifest.xml' } |
  Sort-Object -Property @{ e = { if ($_.Name.Contains('/')) { '1' + $_.Name } else { '0' + $_.Name } } })
$utf8Manifest = [System.Text.Encoding]::UTF8.GetBytes($manifest)
$manifestBytes = New-Object byte[] (3 + $utf8Manifest.Length)
$manifestBytes[0] = 0xEF
$manifestBytes[1] = 0xBB
$manifestBytes[2] = 0xBF
[Array]::Copy($utf8Manifest, 0, $manifestBytes, 3, $utf8Manifest.Length)
$ordered = @($payload) + @([pscustomobject]@{
    Name  = 'AppxManifest.xml'
    Bytes = $manifestBytes
    Time  = (Get-Item $manifestPath).LastWriteTime
  })

$BLOCK = 64 * 1024
$sha256 = [System.Security.Cryptography.SHA256]::Create()

function Compress-Block([byte[]]$chunk) {
  $ms = New-Object System.IO.MemoryStream
  $ds = New-Object System.IO.Compression.DeflateStream($ms, [System.IO.Compression.CompressionLevel]::Optimal, $true)
  try { $ds.Write($chunk, 0, $chunk.Length) } finally { $ds.Dispose() }
  $out = $ms.ToArray()
  $ms.Dispose()
  return $out
}

function Get-Sha256B64([byte[]]$data) {
  [Convert]::ToBase64String($sha256.ComputeHash($data))
}

# ---- 逐文件：分块压缩 + 生成 blockmap 的 <File> ----
$zipEntries = @()
$sbBM = New-Object System.Text.StringBuilder
[void]$sbBM.AppendLine('<?xml version="1.0" encoding="UTF-8" standalone="no"?>')
[void]$sbBM.Append('<BlockMap xmlns="http://schemas.microsoft.com/appx/2010/blockmap" HashMethod="http://www.w3.org/2001/04/xmlenc#sha256">')

foreach ($f in $ordered) {
  $raw = $f.Bytes
  $nameBm = $f.Name.Replace('/', '\')
  $lfhSize = 30 + [System.Text.Encoding]::UTF8.GetByteCount($f.Name)

  # 每块独立 deflate（每块是完整 deflate 流，压缩后长度可预知）；
  # 一律 deflate：Win8.0 的块表要求每块都有 Size 属性（存储型会缺该属性）
  $chunkPlans = @()   # 每项: @{ Raw=原始块; Data=写入zip的块 }
  $off = 0
  while ($off -lt $raw.Length) {
    $len = [Math]::Min($BLOCK, $raw.Length - $off)
    $chunk = New-Object byte[] $len
    [Array]::Copy($raw, $off, $chunk, 0, $len)
    $comp = Compress-Block $chunk
    $chunkPlans += @{ Raw = $chunk; Data = $comp }
    $off += $len
  }

  $ms = New-Object System.IO.MemoryStream
  foreach ($p in $chunkPlans) { foreach ($b in $p.Data) { $ms.WriteByte($b) } }
  $dataBytes = $ms.ToArray()
  $ms.Dispose()

  [void]$sbBM.Append(('<File Name="{0}" Size="{1}" LfhSize="{2}">' -f $nameBm, $raw.Length, $lfhSize))
  foreach ($p in $chunkPlans) {
    $h = Get-Sha256B64 $p.Raw
    [void]$sbBM.Append(('<Block Hash="{0}" Size="{1}"/>' -f $h, $p.Data.Length))
  }
  [void]$sbBM.Append('</File>')

  $zipEntries += [pscustomobject]@{
    Name = $f.Name; Raw = $raw; Data = $dataBytes; Method = 8
    Crc  = (Get-Crc32 $raw); Time = $f.Time
  }
}
[void]$sbBM.AppendLine('</BlockMap>')
$blockmapBytes = [System.Text.Encoding]::UTF8.GetBytes($sbBM.ToString())

# ---- [Content_Types].xml（OPC2006 命名空间，xml→manifest 类型）----
# 覆盖 import_vs.ps1 导入白名单的全部扩展名：缺映射会产出空 ContentType 的 Default 节点，
# OPC 结构无效 → signtool 报「格式无法识别/not recognized」（License.txt 实测踩坑，2026-12-27）
$extCt = @{
  'html' = 'text/html'; 'htm' = 'text/html'; 'css' = 'text/css'; 'js' = 'application/x-javascript'
  'mjs' = 'application/x-javascript'; 'cjs' = 'application/x-javascript'; 'json' = 'application/json'
  'png' = 'image/png'; 'jpg' = 'image/jpeg'; 'jpeg' = 'image/jpeg'; 'gif' = 'image/gif'
  'svg' = 'image/svg+xml'; 'webp' = 'image/webp'; 'avif' = 'image/avif'; 'bmp' = 'image/bmp'
  'ico' = 'image/x-icon'; 'pri' = 'application/vnd.ms-appx.pri'
  'xml' = 'application/vnd.ms-appx.manifest+xml'; 'txt' = 'text/plain'; 'csv' = 'text/csv'
  'pdf' = 'application/pdf'; 'ttf' = 'application/octet-stream'; 'otf' = 'application/octet-stream'
  'eot' = 'application/octet-stream'; 'woff' = 'application/octet-stream'; 'woff2' = 'application/octet-stream'
  'map' = 'application/octet-stream'; 'wasm' = 'application/wasm'; 'webmanifest' = 'application/manifest+json'
  'mp3' = 'audio/mpeg'; 'mp4' = 'video/mp4'; 'wav' = 'audio/wav'; 'ogg' = 'audio/ogg'
  'm4a' = 'audio/mp4'; 'webm' = 'video/webm'; 'mid' = 'audio/midi'
}
$defaults = ''
$seen = @{}
foreach ($f in $ordered) {
  $ext = [System.IO.Path]::GetExtension($f.Name).TrimStart('.').ToLower()
  if (-not $ext) {
    throw ("[Content_Types].xml 无法为无扩展名的文件生成 ContentType（文件 {0}）：OPC 需要 Default/Override 之一，请给文件加扩展名或从载荷中移除" -f $f.Name)
  }
  if (-not $extCt.ContainsKey($ext)) {
    throw ("[Content_Types].xml 缺少扩展名 '{0}' 的映射（文件 {1}）：请在 \$extCt 里补 ContentType，否则会产出空 ContentType 的无效包（signtool 报 not recognized）" -f $ext, $f.Name)
  }
  if (-not $seen.ContainsKey($ext)) {
    $seen[$ext] = $true
    $defaults += ('<Default Extension="{0}" ContentType="{1}" />' -f $ext, $extCt[$ext])
  }
}
$ctText = '<?xml version="1.0" encoding="UTF-8"?><Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">' +
  $defaults + '<Override PartName="/AppxBlockMap.xml" ContentType="application/vnd.ms-appx.blockmap+xml" /></Types>'
$ctBytes = [System.Text.Encoding]::UTF8.GetBytes($ctText)

# 条目装配：modern/classic 顺序 = 载荷 → 清单 → blockmap → CT（与黄金样本一致）
$bmObj = [pscustomobject]@{
  Name = 'AppxBlockMap.xml'; Raw = $blockmapBytes; Data = (Compress-Block $blockmapBytes); Method = 8
  Crc = (Get-Crc32 $blockmapBytes); Time = Get-Date
}
$ctObj = [pscustomobject]@{
  Name = '[Content_Types].xml'; Raw = $ctBytes; Data = (Compress-Block $ctBytes); Method = 8
  Crc = (Get-Crc32 $ctBytes); Time = Get-Date
}
$zipEntries = @($zipEntries) + @($bmObj) + @($ctObj)

# ---- 手写 ZIP ----
function Write-U16([System.IO.MemoryStream]$ms, [long]$v) {
  $ms.WriteByte([byte]($v -band 0xFF))
  $ms.WriteByte([byte](($v -shr 8) -band 0xFF))
}
function Write-U32([System.IO.MemoryStream]$ms, [long]$v) {
  $ms.WriteByte([byte]($v -band 0xFF))
  $ms.WriteByte([byte](($v -shr 8) -band 0xFF))
  $ms.WriteByte([byte](($v -shr 16) -band 0xFF))
  $ms.WriteByte([byte](($v -shr 24) -band 0xFF))
}
function Write-U64([System.IO.MemoryStream]$ms, [long]$v) {
  for ($k = 0; $k -lt 8; $k++) { $ms.WriteByte([byte](($v -shr (8 * $k)) -band 0xFF)) }
}
function Get-DosParts([datetime]$dt) {
  $t = [long](($dt.Hour -shl 11) -bor ($dt.Minute -shl 5) -bor ($dt.Second -shr 1))
  $d = [long]((($dt.Year - 1980) -shl 9) -bor ($dt.Month -shl 5) -bor $dt.Day)
  return @($t, $d)
}

New-Item -ItemType Directory -Force -Path $Out | Out-Null
$zipPath = Join-Path (Resolve-Path $Out).Path ('{0}_{1}_neutral.appx' -f $pkgName, $ver)
if (Test-Path $zipPath) { Remove-Item $zipPath -Force }

$zipMs = New-Object System.IO.MemoryStream
$central = New-Object System.IO.MemoryStream
$count = 0
foreach ($e in $zipEntries) {
  $nameBytes = [System.Text.Encoding]::UTF8.GetBytes($e.Name)
  $td = Get-DosParts $e.Time
  $offset = $zipMs.Position
  $isMeta = ($e.Name -eq '[Content_Types].xml')   # 黄金样本：CT 是 classic 条目

  Write-U32 $zipMs 0x04034b50      # local file header
  if ($useDescriptor -and -not $isMeta) {
    Write-U16 $zipMs 45
    Write-U16 $zipMs 8
    Write-U16 $zipMs $e.Method
    Write-U16 $zipMs $td[0]
    Write-U16 $zipMs $td[1]
    Write-U32 $zipMs 0
    Write-U32 $zipMs 0
    Write-U32 $zipMs 0
  }
  else {
    Write-U16 $zipMs 20
    Write-U16 $zipMs 0
    Write-U16 $zipMs $e.Method
    Write-U16 $zipMs $td[0]
    Write-U16 $zipMs $td[1]
    Write-U32 $zipMs $e.Crc
    Write-U32 $zipMs $e.Data.Length
    Write-U32 $zipMs $e.Raw.Length
  }
  Write-U16 $zipMs $nameBytes.Length
  Write-U16 $zipMs 0
  foreach ($b in $nameBytes) { $zipMs.WriteByte($b) }
  foreach ($b in $e.Data) { $zipMs.WriteByte($b) }
  if ($useDescriptor -and -not $isMeta) {
    Write-U32 $zipMs 0x08074b50     # 数据描述符签名
    Write-U32 $zipMs $e.Crc
    Write-U32 $zipMs $e.Data.Length
    Write-U32 $zipMs 0              # 坑：黄金样本的描述符 usize 恒为 0
  }

  Write-U32 $central 0x02014b50    # central directory header
  if ($useDescriptor -and -not $isMeta) {
    Write-U16 $central 45
    Write-U16 $central 45
    Write-U16 $central 8
  }
  else {
    Write-U16 $central 20
    Write-U16 $central 20
    Write-U16 $central 0
  }
  Write-U16 $central $e.Method
  Write-U16 $central $td[0]
  Write-U16 $central $td[1]
  Write-U32 $central $e.Crc
  Write-U32 $central $e.Data.Length
  Write-U32 $central $e.Raw.Length
  Write-U16 $central $nameBytes.Length
  Write-U16 $central 0
  Write-U16 $central 0
  Write-U16 $central 0
  Write-U16 $central 0
  Write-U32 $central 0
  Write-U32 $central $offset
  foreach ($b in $nameBytes) { $central.WriteByte($b) }
  $count++
}

$cdOffset = $zipMs.Position
foreach ($b in $central.ToArray()) { $zipMs.WriteByte($b) }
$cdSize = $zipMs.Position - $cdOffset

if ($useDescriptor) {
  # ZIP64 EOCD 记录 + 定位器 + 经典 EOCD（占位字段全 0xFF，仿 makeappx/黄金样本）
  $zip64Offset = $zipMs.Position
  Write-U32 $zipMs 0x06064b50
  Write-U64 $zipMs 44
  Write-U16 $zipMs 45
  Write-U16 $zipMs 45
  Write-U32 $zipMs 0
  Write-U32 $zipMs 0
  Write-U64 $zipMs $count
  Write-U64 $zipMs $count
  Write-U64 $zipMs $cdSize
  Write-U64 $zipMs $cdOffset
  Write-U32 $zipMs 0x07064b50
  Write-U32 $zipMs 0
  Write-U64 $zipMs $zip64Offset
  Write-U32 $zipMs 1
  Write-U32 $zipMs 0x06054b50
  Write-U16 $zipMs 0xFFFF
  Write-U16 $zipMs 0xFFFF
  Write-U16 $zipMs 0xFFFF
  Write-U16 $zipMs 0xFFFF
  Write-U32 $zipMs 0xFFFFFFFF
  Write-U32 $zipMs 0xFFFFFFFF
  Write-U16 $zipMs 0
}
else {
  # 经典 EOCD：真实值
  Write-U32 $zipMs 0x06054b50
  Write-U16 $zipMs 0
  Write-U16 $zipMs 0
  Write-U16 $zipMs $count
  Write-U16 $zipMs $count
  Write-U32 $zipMs $cdSize
  Write-U32 $zipMs $cdOffset
  Write-U16 $zipMs 0
}

[System.IO.File]::WriteAllBytes($zipPath, $zipMs.ToArray())
$zipMs.Dispose()
$central.Dispose()

$nsLabel = 'uap/10'
if ($is80Manifest) { $nsLabel = 'appx/2010' }
$sizeKb = [Math]::Round((Get-Item $zipPath).Length / 1KB, 1)
Write-Host ("打包完成：{0}（{1} 个源码文件，{2} KB，ZIP 结构：{3}）" -f $zipPath, $ordered.Count, $sizeKb, $style)
Write-Host ("清单代次：命名空间={0}  MaxVersionTested={1}  自动结构={2}" -f $nsLabel, $maxTested, $style)
Write-Host '说明：用 tools\build-signed.ps1 构建会把包、dev.cer、install.ps1、dump-logs.ps1 与测试指引统一放进 dist\<平台>\。'
