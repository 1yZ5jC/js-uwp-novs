# WinJS 官方框架包辅助函数（由 build-signed.ps1 / get-winjs.ps1 / register.ps1 / sign.ps1 点源使用）。
# 官方包固定放在 tools\WinJS\，名称/版本/文件名/SHA256 的平台元数据定义在 platforms.ps1。
# 全文件保持 Windows 8 自带 PowerShell 3.0 兼容写法。

function Get-NovsAppxManifestText {
  param([Parameter(Mandatory = $true)][string]$Path)
  if (-not (Test-Path -LiteralPath $Path)) { throw ("未找到 appx：{0}" -f $Path) }
  Add-Type -AssemblyName System.IO.Compression.FileSystem -ErrorAction SilentlyContinue
  $full = (Resolve-Path -LiteralPath $Path).Path
  $zip = [System.IO.Compression.ZipFile]::OpenRead($full)
  try {
    $entry = $zip.GetEntry('AppxManifest.xml')
    if (-not $entry) { throw ("appx 内缺少 AppxManifest.xml：{0}" -f $full) }
    $sr = New-Object System.IO.StreamReader($entry.Open(), [System.Text.Encoding]::UTF8)
    try { return $sr.ReadToEnd() }
    finally { $sr.Dispose() }
  }
  finally { $zip.Dispose() }
}

function Get-NovsPackageDependencyFromText {
  param([AllowNull()][AllowEmptyString()][string]$ManifestText)
  $result = @()
  if ([string]::IsNullOrEmpty($ManifestText)) { return $result }
  [xml]$m = $ManifestText
  foreach ($node in @($m.SelectNodes('//*[local-name()="PackageDependency"]'))) {
    $result += [pscustomobject]@{
      Name = [string]$node.Name
      MinVersion = [string]$node.MinVersion
    }
  }
  return $result
}

function Get-NovsManifestDependencyList {
  param([Parameter(Mandatory = $true)][string]$ManifestPath)
  if (-not (Test-Path -LiteralPath $ManifestPath)) { throw ("未找到清单：{0}" -f $ManifestPath) }
  $text = [System.IO.File]::ReadAllText((Resolve-Path -LiteralPath $ManifestPath).Path, [System.Text.Encoding]::UTF8)
  return @(Get-NovsPackageDependencyFromText -ManifestText $text)
}

function Get-NovsAppxDependencyList {
  param([Parameter(Mandatory = $true)][string]$AppxPath)
  $text = Get-NovsAppxManifestText -Path $AppxPath
  return @(Get-NovsPackageDependencyFromText -ManifestText $text)
}

function Get-NovsInstalledAppxVersion {
  param([Parameter(Mandatory = $true)][string]$Name)
  $best = $null
  foreach ($pkg in @(Get-AppxPackage -Name $Name -ErrorAction SilentlyContinue)) {
    if (-not $pkg) { continue }
    try {
      $v = [version][string]$pkg.Version
      if ($null -eq $best -or $v -gt $best) { $best = $v }
    } catch { }
  }
  if ($null -eq $best) { return $null }
  return $best.ToString()
}

function Get-NovsFileSha256 {
  # 不依赖 Get-FileHash（PowerShell 4+），保证 Windows 8 自带 PS 3.0 也能校验官方包。
  param([Parameter(Mandatory = $true)][string]$Path)
  $sha = [System.Security.Cryptography.SHA256]::Create()
  $stream = [System.IO.File]::OpenRead($Path)
  try {
    $hash = $sha.ComputeHash($stream)
  }
  finally {
    $stream.Dispose()
    $sha.Dispose()
  }
  return ([BitConverter]::ToString($hash) -replace '-', '')
}

function Test-NovsWinJSPackage {
  # 校验随仓库携带的官方 WinJS 框架包：文件存在、SHA256 固定值、AppxManifest 身份/版本/Framework、
  # AppxSignature.p7x 存在，以及（系统支持时）Authenticode 签名者必须为 Microsoft Corporation。
  param(
    [Parameter(Mandatory = $true)][string]$Path,
    [Parameter(Mandatory = $true)]$Meta
  )
  if (-not (Test-Path -LiteralPath $Path)) {
    throw ("未找到官方 WinJS 框架包：{0}（应放在 tools\WinJS\；可从官方 SDK/安装器解出同名同 SHA256 文件）" -f $Path)
  }
  $full = (Resolve-Path -LiteralPath $Path).Path
  $item = Get-Item -LiteralPath $full
  $sha = Get-NovsFileSha256 -Path $full
  if ($sha.ToUpperInvariant() -ne ([string]$Meta.Sha256).ToUpperInvariant()) {
    throw ("官方 WinJS 包 SHA256 不匹配：{0}`n  期望 {1}`n  实际 {2}" -f $full, $Meta.Sha256, $sha)
  }

  Add-Type -AssemblyName System.IO.Compression.FileSystem -ErrorAction SilentlyContinue
  $zip = [System.IO.Compression.ZipFile]::OpenRead($full)
  try {
    if (-not $zip.GetEntry('AppxSignature.p7x')) {
      throw ("WinJS 包缺少 AppxSignature.p7x（未签名）：{0}" -f $full)
    }
    $entry = $zip.GetEntry('AppxManifest.xml')
    if (-not $entry) { throw ("WinJS 包缺少 AppxManifest.xml：{0}" -f $full) }
    $sr = New-Object System.IO.StreamReader($entry.Open(), [System.Text.Encoding]::UTF8)
    try { $manifest = $sr.ReadToEnd() }
    finally { $sr.Dispose() }
  }
  finally { $zip.Dispose() }

  [xml]$x = $manifest
  $id = $x.SelectSingleNode('//*[local-name()="Identity"]')
  if (-not $id) { throw ("WinJS 包清单缺少 Identity：{0}" -f $full) }
  $name = [string]$id.Name
  $version = [string]$id.Version
  $arch = [string]$id.ProcessorArchitecture
  $publisher = [string]$id.Publisher
  $officialPublisher = 'CN=Microsoft Corporation, O=Microsoft Corporation, L=Redmond, S=Washington, C=US'
  if ($Meta.Publisher) { $officialPublisher = [string]$Meta.Publisher }

  if ($name -ne [string]$Meta.Name) {
    throw ("WinJS 包 Name 不匹配：期望 {0}，实际 {1}（{2}）" -f $Meta.Name, $name, $full)
  }
  if ($version -ne [string]$Meta.Version) {
    throw ("WinJS 包 Version 不匹配：期望 {0}，实际 {1}（{2}）" -f $Meta.Version, $version, $full)
  }
  if ($arch -ne 'neutral') {
    throw ("WinJS 包应为 neutral 架构：实际 '{0}'（{1}）" -f $arch, $full)
  }
  if ($publisher -ne $officialPublisher) {
    throw ("WinJS 包发布者不是 Microsoft 官方：{0}（{1}）" -f $publisher, $full)
  }
  $fwNode = $x.SelectSingleNode('//*[local-name()="Properties"]/*[local-name()="Framework"]')
  $isFramework = ($fwNode -and ([string]$fwNode.InnerText -match '^(true|1)$'))
  if (-not $isFramework) {
    throw ("WinJS 包清单未标记 <Framework>true</Framework>：{0}" -f $full)
  }

  $sigStatus = 'Unavailable'
  $sigOk = $false
  $sigSubject = ''
  if (Get-Command Get-AuthenticodeSignature -ErrorAction SilentlyContinue) {
    $sig = $null
    try { $sig = Get-AuthenticodeSignature -LiteralPath $full -ErrorAction Stop }
    catch {
      try { $sig = Get-AuthenticodeSignature -FilePath $full -ErrorAction Stop } catch { $sig = $null }
    }
    if ($sig) {
      $sigStatus = [string]$sig.Status
      if ($sig.SignerCertificate) { $sigSubject = [string]$sig.SignerCertificate.Subject }
      if ($sigStatus -eq 'Valid') {
        if ($sigSubject -ne $publisher) {
          throw ("WinJS 包签名者与 Microsoft 发布者不一致：{0}（{1}）" -f $sigSubject, $full)
        }
        $sigOk = $true
      }
      elseif ($sigStatus -eq 'HashMismatch' -or $sigStatus -eq 'NotSigned') {
        throw ("WinJS 包签名校验失败：{0}（{1}）" -f $sigStatus, $full)
      }
      # 其他状态（如旧系统的 NotSupported/NotTrusted）：不直接判失败——
      # 上面的 SHA256 固定值与 Microsoft 清单字段/AppxSignature.p7x 已锁定为官方原包。
    }
  }

  return [pscustomobject]@{
    Path = $full
    File = $item.Name
    Size = [long]$item.Length
    Sha256 = $sha
    Name = $name
    Version = $version
    ProcessorArchitecture = $arch
    Publisher = $publisher
    Framework = $isFramework
    SignatureStatus = $sigStatus
    SignatureOk = $sigOk
    SignatureSubject = $sigSubject
  }
}

function Find-NovsFrameworkPackageCandidate {
  param(
    [Parameter(Mandatory = $true)][string]$Name,
    [Parameter(Mandatory = $true)][string]$MinVersion,
    [Parameter(Mandatory = $true)][string[]]$DepsDir
  )
  $need = $null
  try { $need = [version]$MinVersion }
  catch { throw ("依赖 {0} 的 MinVersion 不合法：{1}" -f $Name, $MinVersion) }
  $bestPath = $null
  $bestVer = $null
  foreach ($dir in @($DepsDir)) {
    if (-not $dir) { continue }
    if (-not (Test-Path -LiteralPath $dir)) { continue }
    foreach ($f in @(Get-ChildItem -LiteralPath $dir -Filter *.appx -File -ErrorAction SilentlyContinue)) {
      try {
        [xml]$x = Get-NovsAppxManifestText -Path $f.FullName
        $id = $x.SelectSingleNode('//*[local-name()="Identity"]')
        if (-not $id) { continue }
        if ([string]$id.Name -ne $Name) { continue }
        $v = [version][string]$id.Version
        if ($v -lt $need) { continue }
        if ($null -eq $bestVer -or $v -gt $bestVer) {
          $bestVer = $v
          $bestPath = $f.FullName
        }
      } catch { }
    }
  }
  if (-not $bestPath) { return $null }
  return [pscustomobject]@{ Path = $bestPath; Version = $bestVer.ToString() }
}

function Install-NovsFrameworkDependencies {
  # 读取清单的 PackageDependency：已装版本满足则跳过；缺失/过旧时从随包目录安装官方框架包。
  param(
    [Parameter(Mandatory = $true)][object[]]$Dependencies,
    [Parameter(Mandatory = $true)][string[]]$DepsDir
  )
  foreach ($dep in @($Dependencies)) {
    if (-not $dep -or -not $dep.Name) { continue }
    $needText = [string]$dep.MinVersion
    if (-not $needText) { $needText = '0.0.0.0' }
    $need = $null
    try { $need = [version]$needText }
    catch { throw ("依赖 {0} 的 MinVersion 不合法：{1}" -f $dep.Name, $needText) }

    $haveText = Get-NovsInstalledAppxVersion -Name ([string]$dep.Name)
    if ($haveText) {
      $satisfied = $false
      try { $satisfied = ([version]$haveText -ge $need) } catch { }
      if ($satisfied) {
        Write-Host ("框架依赖已满足：{0} {1}（需要 >= {2}）" -f $dep.Name, $haveText, $needText)
        continue
      }
      Write-Host ("框架依赖版本过旧：{0} 已装 {1}，需要 >= {2}" -f $dep.Name, $haveText, $needText)
    }
    else {
      Write-Host ("框架依赖未安装：{0} 需要 >= {1}" -f $dep.Name, $needText)
    }

    $cand = Find-NovsFrameworkPackageCandidate -Name ([string]$dep.Name) -MinVersion $needText -DepsDir $DepsDir
    if (-not $cand) {
      throw ("找不到可安装的 {0} >= {1} 框架包：本机未装/过旧，且随包目录中没有匹配的官方 .appx。`n请把 dist\<平台>\deps\ 目录与 install.ps1 放在一起一并拷贝（开发机可运行 tools\get-winjs.ps1 -Install）。" -f $dep.Name, $needText)
    }
    Write-Host ("安装随包携带的官方框架包：{0} {1}（{2}）" -f $dep.Name, $cand.Version, (Split-Path $cand.Path -Leaf))
    try {
      Add-AppxPackage -Path $cand.Path -ErrorAction Stop
    }
    catch {
      throw ("安装框架包失败：{0}`n  包：{1}`n  建议：以管理员身份运行，或手动执行 Add-AppxPackage -Path `"{1}`"" -f $_.Exception.Message, $cand.Path)
    }
    $afterText = Get-NovsInstalledAppxVersion -Name ([string]$dep.Name)
    $ok = $false
    if ($afterText) { try { $ok = ([version]$afterText -ge $need) } catch { } }
    if (-not $ok) {
      throw ("框架包安装后仍未满足依赖：{0} 已装 {1}，需要 >= {2}" -f $dep.Name, $afterText, $needText)
    }
    Write-Host ("框架依赖就绪：{0} {1}" -f $dep.Name, $afterText)
  }
}
