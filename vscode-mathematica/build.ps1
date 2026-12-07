# build.ps1 : Mathematica (.nb) と Mathematica α (.nba) の VS Code 拡張を、.vsix にまとめる (npm は不要)
#   .\build.ps1    → dist\mathematica-nb-<version>.vsix と dist\mathematica-alpha-<version>.vsix
$ErrorActionPreference = "Stop"
$here = Split-Path -Parent $MyInvocation.MyCommand.Path
$root = Split-Path -Parent $here
$dist = Join-Path $here "dist"
New-Item -ItemType Directory -Force $dist | Out-Null
Add-Type -AssemblyName System.IO.Compression
Add-Type -AssemblyName System.IO.Compression.FileSystem
$utf8 = New-Object Text.UTF8Encoding($false)
foreach ($name in "nb", "alpha") {
  $dir = Join-Path $here $name
  # 共通部分をコピー
  New-Item -ItemType Directory -Force (Join-Path $dir "lib"), (Join-Path $dir "server") | Out-Null
  foreach ($f in "session.js", "wlnb.js", "nbext.js", "x3d.js") { Copy-Item (Join-Path $here "shared\lib\$f") (Join-Path $dir "lib") -Force }
  if ($name -eq "alpha") { Copy-Item (Join-Path $here "shared\lib\tex2wl.js") (Join-Path $dir "lib") -Force }
  Copy-Item (Join-Path $here "shared\wlserver.wls") (Join-Path $dir "server") -Force
  New-Item -ItemType Directory -Force (Join-Path $dir "server\pxkernel") | Out-Null
  Copy-Item (Join-Path $here "shared\pxkernel\*.py") (Join-Path $dir "server\pxkernel") -Force
  New-Item -ItemType Directory -Force (Join-Path $dir "renderer") | Out-Null
  Copy-Item (Join-Path $here "shared\renderer\index.js") (Join-Path $dir "renderer") -Force
  $pkg = Get-Content (Join-Path $dir "package.json") -Raw -Encoding UTF8 | ConvertFrom-Json
  $vsix = Join-Path $dist ($pkg.name + "-" + $pkg.version + ".vsix")
  if (Test-Path $vsix) { Remove-Item $vsix -Force }
  $zip = [IO.Compression.ZipFile]::Open($vsix, "Create")
  function Add-Bytes([string]$entry, [byte[]]$bytes) { $e = $zip.CreateEntry($entry, [IO.Compression.CompressionLevel]::Optimal); $s = $e.Open(); $s.Write($bytes, 0, $bytes.Length); $s.Close() }
  function Add-File([string]$entry, [string]$path) { Add-Bytes $entry ([IO.File]::ReadAllBytes($path)) }
  $ct = '<?xml version="1.0" encoding="utf-8"?><Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types"><Default Extension=".json" ContentType="application/json"/><Default Extension=".js" ContentType="application/javascript"/><Default Extension=".md" ContentType="text/markdown"/><Default Extension=".txt" ContentType="text/plain"/><Default Extension=".vsixmanifest" ContentType="text/xml"/><Default Extension=".wls" ContentType="text/plain"/><Default Extension=".py" ContentType="text/plain"/></Types>'
  Add-Bytes "[Content_Types].xml" ($utf8.GetBytes($ct))
  $desc = [Security.SecurityElement]::Escape($pkg.description)
  $manifest = @"
<?xml version="1.0" encoding="utf-8"?>
<PackageManifest Version="2.0.0" xmlns="http://schemas.microsoft.com/developer/vsx-schema/2011" xmlns:d="http://schemas.microsoft.com/developer/vsx-schema-design/2011">
  <Metadata>
    <Identity Language="en-US" Id="$($pkg.name)" Version="$($pkg.version)" Publisher="$($pkg.publisher)" />
    <DisplayName>$([Security.SecurityElement]::Escape($pkg.displayName))</DisplayName>
    <Description xml:space="preserve">$desc</Description>
    <Tags>mathematica,wolfram,notebook</Tags>
    <Categories>Notebooks,Programming Languages,Other</Categories>
    <GalleryFlags>Public</GalleryFlags>
    <Properties>
      <Property Id="Microsoft.VisualStudio.Code.Engine" Value="$($pkg.engines.vscode)" />
      <Property Id="Microsoft.VisualStudio.Code.ExtensionKind" Value="workspace" />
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
  Add-File "extension/package.json" (Join-Path $dir "package.json")
  Add-File "extension/extension.js" (Join-Path $dir "extension.js")
  Add-File "extension/readme.md" (Join-Path $dir "README.md")
  Add-File "extension/changelog.md" (Join-Path $dir "CHANGELOG.md")
  Add-File "extension/LICENSE.txt" (Join-Path $root "LICENSE")
  Get-ChildItem (Join-Path $dir "lib") -File | ForEach-Object { Add-File ("extension/lib/" + $_.Name) $_.FullName }
  Get-ChildItem (Join-Path $dir "renderer") -File | ForEach-Object { Add-File ("extension/renderer/" + $_.Name) $_.FullName }
  Get-ChildItem (Join-Path $dir "server") -File | ForEach-Object { Add-File ("extension/server/" + $_.Name) $_.FullName }
  Get-ChildItem (Join-Path $dir "server\pxkernel") -File | ForEach-Object { Add-File ("extension/server/pxkernel/" + $_.Name) $_.FullName }
  $zip.Dispose()
  "作成: $vsix ($([int]((Get-Item $vsix).Length/1KB)) KB)"
}

