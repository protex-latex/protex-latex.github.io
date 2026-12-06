# verify_reports.ps1 : ProTeX 版のレポートを組版し直して、元 (手で打った版) の PDF の文字と、一致するか調べる
$ErrorActionPreference = "Continue"
$root = "C:\Users\takur\OneDrive\ドキュメント"
$rep = "$root\ProTeX\実験レポート"
$pairs = @()
$a = "物理学実験1-A"
foreach ($n in @(
  @("ニュートンリングの測定", "ニュートンリングの測定"), @("光の回折と干渉", "光の回折と干渉"), @("慣性モーメント", "慣性モーメント"),
  @("等電位線の測定", "等電位線の測定"), @("重力加速度の測定（ボルダ振子による方法）", "gravity_report_v2"),
  @("金属棒の伸びによるヤング率の測定", "young_modulus_report_v2"), @("音のフーリエ解析", "音のフーリエ解析"))) {
  $dir = "$rep\$a\$($n[0])\ProTeX版"
  $orig = "$root\1年前期\$a\$($n[0])\$($n[1]).pdf"
  foreach ($suffix in "", "_xlsx") {
    $tex = "$dir\$($n[1])$suffix.tex"
    if (Test-Path $tex) { $pairs += [pscustomobject]@{ Name = "1-A $($n[1])$suffix"; Dir = $dir; Tex = "$($n[1])$suffix"; Orig = $orig } }
  }
}
$b = "物理学実験1-B"
Get-ChildItem "$rep\$b" -Directory | ForEach-Object {
  $d = $_.FullName
  Get-ChildItem "$d\ProTeX版" -Filter *.tex -ErrorAction SilentlyContinue | Where-Object { $_.Name -notmatch '-half|-pre' } | ForEach-Object {
    $base = $_.BaseName
    $orig = "$d\原本\$base.pdf"
    if (Test-Path $orig) { $pairs += [pscustomobject]@{ Name = "1-B $($base)"; Dir = "$d\ProTeX版"; Tex = $base; Orig = $orig } }
  }
}
function Get-Text($pdf) { $t = & pdftotext -enc UTF-8 $pdf - 2>$null | Out-String; return ($t -replace '[\s\f]', '') }
$results = @()
foreach ($p in $pairs) {
  $sw = [Diagnostics.Stopwatch]::StartNew()
  Push-Location $p.Dir
  $log = & lualatex -interaction=nonstopmode -halt-on-error "$($p.Tex).tex" 2>&1 | Out-String
  $log2 = & lualatex -interaction=nonstopmode -halt-on-error "$($p.Tex).tex" 2>&1 | Out-String
  Pop-Location
  $secs = [math]::Round($sw.Elapsed.TotalSeconds, 1)
  $pdf = "$($p.Dir)\$($p.Tex).pdf"
  $err = ([regex]::Matches($log2, '(?m)^!')).Count
  $warn = ([regex]::Matches($log2, 'protex warning')).Count
  $same = "?"; $dl = ""
  if ((Test-Path $pdf) -and (Test-Path $p.Orig)) {
    $x = Get-Text $pdf; $y = Get-Text $p.Orig
    if ($x -eq $y) { $same = "一致" } else { $same = "差あり"; $dl = "長さ $($x.Length) と $($y.Length)" }
  } elseif (-not (Test-Path $pdf)) { $same = "PDFなし" }
  $results += [pscustomobject]@{ レポート = $p.Name; 秒 = $secs; エラー = $err; 警告 = $warn; 文字 = $same; 備考 = $dl }
  Write-Output ("{0} | {1}s | err {2} | warn {3} | {4} {5}" -f $p.Name, $secs, $err, $warn, $same, $dl)
}
"=== done"