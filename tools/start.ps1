param([string]$Src = (Join-Path $PSScriptRoot '..\src'))

$ErrorActionPreference = 'Stop'
if (-not (Get-Command Get-AppxPackage -ErrorAction SilentlyContinue)) {
  & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $PSCommandPath @PSBoundParameters
  exit $LASTEXITCODE
}

$Src = (Resolve-Path $Src).Path
[xml]$m = Get-Content (Join-Path $Src 'AppxManifest.xml') -Raw -Encoding UTF8
$ns = New-Object System.Xml.XmlNamespaceManager($m.NameTable)
$ns.AddNamespace('d', $m.DocumentElement.NamespaceURI)   # 自适应 Win10 / Win8.x 清单
$pkgName = $m.SelectSingleNode('//d:Identity', $ns).Name
$appId = $m.SelectSingleNode('//d:Applications/d:Application', $ns).Id

$pkg = Get-AppxPackage -Name $pkgName
if (-not $pkg) { Write-Host '尚未注册，请先运行 register.ps1'; exit 1 }

$aumid = '{0}!{1}' -f $pkg.PackageFamilyName, $appId
Write-Host "启动 $aumid"
Start-Process "shell:AppsFolder\$aumid"
