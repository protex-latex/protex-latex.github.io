# protex_build.ps1 : どの TeX でも ProTeX の文書を組版する
#   .\protex_build.ps1 レポート.tex                      (既定: lualatex。前処理なし。そのまま組版)
#   .\protex_build.ps1 レポート.tex -Engine uplatex      (前処理 → uplatex ×2 → dvipdfmx)
#   .\protex_build.ps1 レポート.tex -Engine xelatex      (前処理 → xelatex ×2)
#   .\protex_build.ps1 レポート.tex -Engine pdflatex     (前処理 → pdflatex ×2。日本語を使わない文書向け)
# 前処理は texlua protex_pre.lua。できた <名前>-pre.tex が、ProTeX 抜きのふつうの .tex。PDF は <名前>-pre.pdf。
param(
  [Parameter(Mandatory = $true)][string]$File,
  [ValidateSet("lualatex", "uplatex", "platex", "xelatex", "pdflatex")][string]$Engine = "lualatex",
  [int]$Passes = 2
)
$here = Split-Path -Parent $MyInvocation.MyCommand.Path
$full = (Resolve-Path $File).Path
$dir = Split-Path -Parent $full
$name = [IO.Path]::GetFileNameWithoutExtension($full)
Push-Location $dir
try {
  if ($Engine -eq "lualatex") {
    1..$Passes | ForEach-Object { & lualatex -interaction=nonstopmode "$name.tex" | Out-Null }
    "完了: $name.pdf"; return
  }
  function Build-Once([string]$extra) {
    & texlua (Join-Path $here "protex_pre.lua") "$name.tex" "--engine=$Engine" -o "$name-pre.tex" $extra
    if ($Engine -in @("uplatex", "platex")) {
      Get-ChildItem -File -Path ".", "_protex_fig" -ErrorAction SilentlyContinue | Where-Object { $_.Extension -in ".pdf", ".png", ".jpg", ".jpeg" -and $_.Name -notmatch '-pre\.pdf$' } |
        ForEach-Object { & extractbb (Resolve-Path -Relative $_.FullName) 2>$null }                 # dvi では図の大きさが要る
    }
    Remove-Item "$name-pre.pdf" -ErrorAction SilentlyContinue
    1..$Passes | ForEach-Object { & $Engine -interaction=nonstopmode "$name-pre.tex" 2>&1 | Out-Null }
    if ($Engine -in @("uplatex", "platex")) { & dvipdfmx -q "$name-pre.dvi" 2>&1 | Out-Null }
    $ok = (Test-Path "$name-pre.pdf") -and ((& pdfinfo "$name-pre.pdf" 2>&1 | Out-String) -match 'Pages:')
    $script:lastOk = [bool]$ok
  }
  # 図の PDF は Ghostscript で作り直して _protex_fig に置く (dvipdfmx / xdvipdfmx が読めない PDF や、CropBox のずれで
  # 図が巨大になる PDF の対策。元の図は変えない。新しくなければ作り直さない)
  $gs = (Get-Command gswin64c, gs -ErrorAction SilentlyContinue | Select-Object -First 1).Source
  $figarg = ""
  if ($gs) {
    New-Item -ItemType Directory -Force "_protex_fig" | Out-Null
    Get-ChildItem -Filter *.pdf | Where-Object { $_.Name -notmatch '-pre\.pdf$|-half\.pdf$' -and $_.BaseName -ne $name } | ForEach-Object {
      $dst = "_protex_fig\$($_.Name)"
      if (-not (Test-Path $dst) -or (Get-Item $dst).LastWriteTime -lt $_.LastWriteTime) {
        & $gs -q -o $dst -sDEVICE=pdfwrite '-dCompatibilityLevel=1.4' -dUseCropBox $_.FullName 2>$null
      }
    }
    $figarg = "--graphicspath=_protex_fig"
  }
  Build-Once $figarg | Out-Null; $ok = $script:lastOk
  $log = [IO.File]::ReadAllText((Join-Path $dir "$name-pre.log"))
  $err = ([regex]::Matches($log, '(?m)^! ')).Count
  if ($ok) { "完了: $name-pre.pdf (エラー $err 件)" } else { "失敗: PDF ができませんでした ($name-pre.log を見てください)" }
} finally { Pop-Location }
