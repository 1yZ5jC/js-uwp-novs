param([string]$Src = (Join-Path $PSScriptRoot '..\src'))

$ErrorActionPreference = 'Stop'
if (-not (Get-Command Get-AppxPackage -ErrorAction SilentlyContinue)) {
  & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $PSCommandPath @PSBoundParameters
  exit $LASTEXITCODE
}

[xml]$m = Get-Content (Join-Path (Resolve-Path $Src) 'AppxManifest.xml') -Raw -Encoding UTF8
$ns = New-Object System.Xml.XmlNamespaceManager($m.NameTable)
$ns.AddNamespace('d', $m.DocumentElement.NamespaceURI)   # 自适应 Win10 / Win8.x 清单
$pkgName = $m.SelectSingleNode('//d:Identity', $ns).Name

Get-AppxPackage -Name $pkgName | Remove-AppxPackage
Write-Host "已移除 $pkgName"
