# package.ps1 : ProTeX の VS Code 拡張を .vsix にまとめる (ネットワーク・npm は不要)
#   .\package.ps1            → protex-latex-<version>.vsix ができる
#   code --install-extension protex-latex-<version>.vsix
$ErrorActionPreference = "Stop"
$skip = @(); if ($env:PX_SKIP) { $skip = $env:PX_SKIP -split "," }
$here = Split-Path -Parent $MyInvocation.MyCommand.Path
$root = Split-Path -Parent $here
$res = Join-Path $here "resources"
New-Item -ItemType Directory -Force $res | Out-Null
# 拡張に同梱するもの: .sty 一式と、前処理・組版・Excel のスクリプト
foreach ($f in "protex.sty", "protexmath.sty", "mathematica.sty", "protexpy.sty", "protexfortran.sty", "protexc.sty", "protexcompat.sty", "protexbridge.sty", "protex_pre.lua", "protex_build.ps1", "to_xlsx.ps1", "matex_run.js") {
  if ($env:PX_NO_PS1 -and $f -like "*.ps1") { Remove-Item (Join-Path $res $f) -Force -ErrorAction SilentlyContinue; continue }
  Copy-Item (Join-Path $root $f) $res -Force
}
$pkg = Get-Content (Join-Path $here "package.json") -Raw -Encoding UTF8 | ConvertFrom-Json
$ver = $pkg.version
$vsix = Join-Path $here ("protex-latex-" + $ver + ".vsix")
if (Test-Path $vsix) { Remove-Item $vsix -Force }
Add-Type -AssemblyName System.IO.Compression
Add-Type -AssemblyName System.IO.Compression.FileSystem
$utf8 = New-Object Text.UTF8Encoding($false)
$zip = [IO.Compression.ZipFile]::Open($vsix, "Create")
function Add-Bytes([string]$entry, [byte[]]$bytes) {
  $e = $zip.CreateEntry($entry, [IO.Compression.CompressionLevel]::Optimal)
  $s = $e.Open(); $s.Write($bytes, 0, $bytes.Length); $s.Close()
}
function Add-File([string]$entry, [string]$path) { Add-Bytes $entry ([IO.File]::ReadAllBytes($path)) }
$ct = '<?xml version="1.0" encoding="utf-8"?><Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types"><Default Extension=".json" ContentType="application/json"/><Default Extension=".js" ContentType="application/javascript"/><Default Extension=".md" ContentType="text/markdown"/><Default Extension=".txt" ContentType="text/plain"/><Default Extension=".vsixmanifest" ContentType="text/xml"/><Default Extension=".code-snippets" ContentType="application/json"/><Default Extension=".sty" ContentType="text/plain"/><Default Extension=".lua" ContentType="text/plain"/><Default Extension=".ps1" ContentType="text/plain"/><Default Extension=".svg" ContentType="image/svg+xml"/></Types>'
Add-Bytes "[Content_Types].xml" ($utf8.GetBytes($ct))
$desc = [Security.SecurityElement]::Escape($pkg.description)
$manifest = @"
<?xml version="1.0" encoding="utf-8"?>
<PackageManifest Version="2.0.0" xmlns="http://schemas.microsoft.com/developer/vsx-schema/2011" xmlns:d="http://schemas.microsoft.com/developer/vsx-schema-design/2011">
  <Metadata>
    <Identity Language="en-US" Id="$($pkg.name)" Version="$ver" Publisher="$($pkg.publisher)" />
    <DisplayName>$($pkg.displayName)</DisplayName>
    <Description xml:space="preserve">$desc</Description>
    <Tags>latex,lualatex,protex</Tags>
    <Categories>Programming Languages,Snippets,Other</Categories>
    <GalleryFlags>Public</GalleryFlags>
    <Properties>
      <Property Id="Microsoft.VisualStudio.Code.Engine" Value="$($pkg.engines.vscode)" />
      <Property Id="Microsoft.VisualStudio.Code.ExtensionDependencies" Value="" />
      <Property Id="Microsoft.VisualStudio.Code.ExtensionPack" Value="" />
      <Property Id="Microsoft.VisualStudio.Code.ExtensionKind" Value="workspace" />
      <Property Id="Microsoft.VisualStudio.Code.LocalizedLanguages" Value="" />
    </Properties>
    <License>extension/LICENSE.txt</License>
  </Metadata>
  <Installation><InstallationTarget Id="Microsoft.VisualStudio.Code" /></Installation>
  <Dependencies/>
  <Assets>
    <Asset Type="Microsoft.VisualStudio.Code.Manifest" Path="extension/package.json" Addressable="true" />
    <Asset Type="Microsoft.VisualStudio.Services.Content.Details" Path="extension/readme.md" Addressable="true" />
    <Asset Type="Microsoft.VisualStudio.Services.Content.Changelog" Path="extension/changelog.md" Addressable="true" />
    <Asset Type="Microsoft.VisualStudio.Services.Content.License" Path="extension/LICENSE.txt" Addressable="true" />
  </Assets>
</PackageManifest>
"@
Add-Bytes "extension.vsixmanifest" ($utf8.GetBytes($manifest))
Add-Bytes "extension/package.json" ($utf8.GetBytes((Get-Content (Join-Path $here "package.json") -Raw -Encoding UTF8).TrimStart([char]0xFEFF)))
Add-File "extension/extension.js" (Join-Path $here "extension.js")
Add-File "extension/readme.md" (Join-Path $here "README.md")
Add-File "extension/changelog.md" (Join-Path $here "CHANGELOG.md")
Add-File "extension/LICENSE.txt" (Join-Path $root "LICENSE")
Add-File "extension/snippets/protex.code-snippets" (Join-Path $here "snippets\protex.code-snippets")
Get-ChildItem $res -File | Where-Object { -not $env:PX_MINIMAL -and ($skip -notcontains $_.Name) } | ForEach-Object { Add-File ("extension/resources/" + $_.Name) $_.FullName }
$zip.Dispose()
"作成: $vsix ($([int]((Get-Item $vsix).Length/1KB)) KB)"