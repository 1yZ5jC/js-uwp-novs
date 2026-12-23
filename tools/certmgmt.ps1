# 证书管理辅助：按发布者（清单 <Identity Publisher>）解析/生成匹配主题的代码签名证书。
# 被 sign.ps1 / build-signed.ps1 点源使用。全文件保持 Windows 8 自带 PowerShell 3.0 兼容写法。
#
# 业务规则：侧载安装要求“签名证书主题 == 清单 Identity Publisher”（不一致会在安装时报
# 签名/发布者不匹配）。因此证书按发布者管理：
#   - 默认发布者 CN=NoVS JS UWP Demo 沿用 tools\cert\dev.pfx / dev.cer（历史路径，向后兼容）；
#   - 其他发布者按 “文件名 slug + 发布者哈希前 8 位” 独立存放
#     tools\cert\publishers\<slug>-<hash8>.pfx / .cer（不同发布者互不覆盖，同一发布者稳定复用）。
# 解析顺序（Get-NovsSigningCertificate）：
#   1) 该发布者的 .pfx 已存在 → 校验密码可读性与有效期后复用（signtool 直接吃 pfx，不要求证书在库）；
#   2) 当前用户证书库（Cert:\CurrentUser\My）有同主题、带私钥且【未过期】的证书 → 导出 pfx/cer 后复用；
#   3) 都没有（或已过期）→ New-SelfSignedCertificate 新建自签名代码签名证书
#      （带 Code Signing EKU；Windows 8/8.1 老参数集自动退回 -Type CodeSigningCert），再导出。
# 过期策略：证书 NotAfter <= 当前时间即视为过期——pfx 过期先归档为 *.expired.pfx/.cer 再重新生成；
# 库内过期证书直接跳过；30 天内到期仅警告（不自动换证，避免破坏已分发包的信任链）。
# pfx 密码统一为 novs（与 tools\cert\dev.pfx 一致）。

function Get-NovsDefaultPublisher {
  # 默认发布者（与 tools\project.json 的默认 publisher / 默认证书主题一致）
  return 'CN=NoVS JS UWP Demo'
}

function Get-NovsCertSlug {
  # 把发布者字符串转成文件系统安全且稳定的 slug：非法字符换下划线 + 发布者 SHA256 前 8 位防碰撞
  param([Parameter(Mandatory = $true)][string]$Publisher)
  $s = $Publisher.Trim()
  $s = $s -replace '[\\/:*?"<>|]', '_'
  $s = $s -replace '\s+', '_'
  if ($s.Length -gt 60) { $s = $s.Substring(0, 60) }
  $sha = [System.Security.Cryptography.SHA256]::Create()
  try {
    $bytes = [System.Text.Encoding]::UTF8.GetBytes($Publisher)
    $hash = [BitConverter]::ToString($sha.ComputeHash($bytes)).Replace('-', '')
  }
  finally { $sha.Dispose() }
  return ('{0}-{1}' -f $s, $hash.Substring(0, 8).ToLowerInvariant())
}

function Get-NovsCertPaths {
  # 返回某发布者对应的 pfx/cer 路径（只算路径，不创建文件）。
  param(
    [Parameter(Mandatory = $true)][string]$Root,      # 项目根（js-uwp-novs）
    [Parameter(Mandatory = $true)][string]$Publisher
  )
  $p = $Publisher.Trim()
  if ($p -eq (Get-NovsDefaultPublisher)) {
    return [pscustomobject]@{
      PfxPath = (Join-Path $Root 'tools\cert\dev.pfx')
      CerPath = (Join-Path $Root 'tools\cert\dev.cer')
    }
  }
  $dir = Join-Path $Root 'tools\cert\publishers'
  $base = Get-NovsCertSlug -Publisher $p
  return [pscustomobject]@{
    PfxPath = (Join-Path $dir ($base + '.pfx'))
    CerPath = (Join-Path $dir ($base + '.cer'))
  }
}

function Get-NovsSigningCertificate {
  <#
  .SYNOPSIS
    按发布者解析签名证书：pfx 文件 → 证书库导出 → 新建自签名证书，保证“证书主题 == 发布者”。
    过期自动续期：pfx/库内证书已过期（NotAfter <= 当前时间）时归档旧证书并重新生成；
    30 天内到期仅警告（不自动换证，避免破坏已分发包的信任）。
  .OUTPUTS
    PSCustomObject：PfxPath / CerPath / Subject / NotAfter / Source（file | exported-store | created-new）
  #>
  param(
    [Parameter(Mandatory = $true)][string]$Root,
    [Parameter(Mandatory = $true)][string]$Publisher,
    [string]$Password = 'novs'
  )
  $p = $Publisher.Trim()
  if (-not $p) { throw '发布者（Publisher）为空，无法解析签名证书（清单 Identity Publisher 不能为空）' }
  $paths = Get-NovsCertPaths -Root $Root -Publisher $p
  $now = Get-Date
  $soon = $now.AddDays(30)

  # 1) pfx 已存在 → 校验密码可读性与有效期；过期则归档（*.expired）并重新生成
  if (Test-Path -LiteralPath $paths.PfxPath) {
    $pfxCert = $null
    try {
      $sec = ConvertTo-SecureString -String $Password -Force -AsPlainText
      $pfxCert = New-Object System.Security.Cryptography.X509Certificates.X509Certificate2($paths.PfxPath, $sec)
    }
    catch {
      throw ("签名证书 pfx 存在但无法用当前密码读取：{0}（密码不匹配或文件损坏）。请核对 -Password/构建密码；确认不要该证书时可手动删除该 pfx 后重跑（会按发布者重新生成）。" -f $paths.PfxPath)
    }
    if ($pfxCert.NotAfter -le $now) {
      Write-Host ("签名证书已过期（NotAfter {0}，主题 {1}）：归档为 *.expired 后按发布者重新生成…" -f $pfxCert.NotAfter.ToString('yyyy-MM-dd HH:mm'), $p)
      $expiredPfx = [regex]::Replace($paths.PfxPath, '\.pfx$', '.expired.pfx')
      $expiredCer = [regex]::Replace($paths.CerPath, '\.cer$', '.expired.cer')
      Move-Item -LiteralPath $paths.PfxPath -Destination $expiredPfx -Force
      if (Test-Path -LiteralPath $paths.CerPath) { Move-Item -LiteralPath $paths.CerPath -Destination $expiredCer -Force }
    }
    else {
      if ($pfxCert.NotAfter -lt $soon) {
        Write-Warning ("签名证书将于 {0} 过期（主题 {1}）；过期后构建会自动归档旧证书并重新生成。已分发且未加时间戳的包届时会失效——正式分发建议 -Timestamp。" -f $pfxCert.NotAfter.ToString('yyyy-MM-dd HH:mm'), $p)
      }
      return [pscustomobject]@{ PfxPath = $paths.PfxPath; CerPath = $paths.CerPath; Subject = $p; NotAfter = $pfxCert.NotAfter; Source = 'file' }
    }
  }

  # 2) 当前用户库里有同主题、带私钥且【未过期】的证书 → 导出复用（过期证书跳过，不导出）
  $cert = Get-ChildItem Cert:\CurrentUser\My -ErrorAction SilentlyContinue |
    Where-Object { $_.Subject -eq $p -and $_.HasPrivateKey -and $_.NotAfter -gt $now } |
    Sort-Object NotAfter -Descending | Select-Object -First 1
  $source = 'exported-store'
  if ($cert -and $cert.NotAfter -lt $soon) {
    Write-Warning ("签名证书将于 {0} 过期（主题 {1}）；过期后构建会自动归档旧证书并重新生成。正式分发建议 -Timestamp。" -f $cert.NotAfter.ToString('yyyy-MM-dd HH:mm'), $p)
  }

  # 3) 新建自签名代码签名证书（与 sign.ps1 历史行为一致：优先 Custom + Code Signing EKU）
  if (-not $cert) {
    if ($source -eq 'exported-store') {
      # 走到这里说明库里有同主题证书但全部过期/无私钥
      Write-Host ("发布者 {0} 在证书库中的证书已过期或不可用，重新创建自签名代码签名证书…" -f $p)
    }
    else {
      Write-Host ("未找到发布者 {0} 的签名证书，创建自签名代码签名证书…" -f $p)
    }
    try {
      $cert = New-SelfSignedCertificate -Type Custom -Subject $p `
        -KeyUsage DigitalSignature -FriendlyName 'NoVS JS UWP (self-signed)' `
        -CertStoreLocation 'Cert:\CurrentUser\My' -NotAfter (Get-Date).AddYears(3) `
        -TextExtension @('2.5.29.37={text}1.3.6.1.5.5.7.3.3', '2.5.29.19={text}')
      $source = 'created-new'
    }
    catch {
      # Windows 8/8.1 的 New-SelfSignedCertificate 参数集更老，退回 CodeSigningCert 类型
      $cert = New-SelfSignedCertificate -Type CodeSigningCert -Subject $p `
        -KeyUsage DigitalSignature -FriendlyName 'NoVS JS UWP (self-signed)' `
        -CertStoreLocation 'Cert:\CurrentUser\My' -NotAfter (Get-Date).AddYears(3)
      $source = 'created-new'
    }
  }

  $certDir = Split-Path $paths.PfxPath -Parent
  if (-not (Test-Path -LiteralPath $certDir)) { New-Item -ItemType Directory -Force -Path $certDir | Out-Null }
  $sec = ConvertTo-SecureString -String $Password -Force -AsPlainText
  Export-PfxCertificate -Cert $cert -FilePath $paths.PfxPath -Password $sec | Out-Null
  Export-Certificate -Cert $cert -FilePath $paths.CerPath -Type CERT | Out-Null
  Write-Host ("签名证书就绪（主题 {0}，有效期至 {1}）：{2}" -f $p, $cert.NotAfter.ToString('yyyy-MM-dd HH:mm'), $paths.PfxPath)
  Write-Host ("公钥证书：{0}" -f $paths.CerPath)
  return [pscustomobject]@{ PfxPath = $paths.PfxPath; CerPath = $paths.CerPath; Subject = $p; NotAfter = $cert.NotAfter; Source = $source }
}
