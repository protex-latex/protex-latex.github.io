# regression_reports.ps1 : 古い ProTeX (Java・JS などを入れる前の protex.sty) と、今の ProTeX で、同じレポートを組版して、文字が同じか調べる
$root = "C:\Users\takur\OneDrive\ドキュメント"
$rep = "$root\ProTeX\実験レポート"
$old = "$env:TEMP\oldsty"
New-Item -ItemType Directory -Force $old | Out-Null
$git = "C:\Program Files\Git\cmd\git.exe"
Push-Location C:\Users\takur\protex-site
& $git show "2a8f260:protex.sty" | Set-Content -Encoding UTF8 "$old\protex.sty"
Pop-Location
$docs = @()
$a = "物理学実験1-A"
foreach ($n in @(@("ニュートンリングの測定","ニュートンリングの測定"), @("光の回折と干渉","光の回折と干渉"), @("慣性モーメント","慣性モーメント"), @("等電位線の測定","等電位線の測定"),
  @("重力加速度の測定（ボルダ振子による方法）","gravity_report_v2"), @("金属棒の伸びによるヤング率の測定","young_modulus_report_v2"), @("音のフーリエ解析","音のフーリエ解析"))) {
  $docs += [pscustomobject]@{ Name = "1-A $($n[1])"; Dir = "$rep\$a\$($n[0])\ProTeX版"; Tex = $n[1] }
}
foreach ($x in @(@("オシロスコープ・スペクトラムアナライザの使用法","Osilloscope_Report"), @("ダイオードの整流特性","Diode_rectification_Report"), @("ダイオードの整流特性","Diode_summary_A4"), @("ダイオードの整流特性","Diode_graphs_A4"),
  @("半導体の電気抵抗測定","半導体の電気抵抗測定_予習"), @("減衰振動","減衰振動レポート"))) {
  $docs += [pscustomobject]@{ Name = "1-B $($x[1])"; Dir = "$rep\物理学実験1-B\$($x[0])\ProTeX版"; Tex = $x[1] }
}
function Get-Text($pdf) { $t = & pdftotext -enc UTF-8 -layout $pdf - 2>$null | Out-String; return $t }
foreach ($d in $docs) {
  $out = @{}
  foreach ($ver in "old", "new") {
    $od = "$env:TEMP\reg_$ver"
    New-Item -ItemType Directory -Force $od | Out-Null
    Push-Location $d.Dir
    if ($ver -eq "old") { $env:TEXINPUTS = "$old;" } else { Remove-Item Env:TEXINPUTS -ErrorAction SilentlyContinue }
    & lualatex -interaction=nonstopmode -halt-on-error "-output-directory=$od" "$($d.Tex).tex" *> $null
    Remove-Item Env:TEXINPUTS -ErrorAction SilentlyContinue
    Pop-Location
    $out[$ver] = Get-Text "$od\$($d.Tex).pdf"
  }
  $same = ($out["old"] -eq $out["new"]) -and ($out["old"].Length -gt 100)
  $la = $out["old"] -split "`n"; $lb = $out["new"] -split "`n"
  $diff = Compare-Object $la $lb
  Write-Output ("{0} | {1} | 差の行 {2} | 文字 {3}/{4}" -f $d.Name, $(if ($same) { "同じ" } else { "違い" }), @($diff).Count, $out["old"].Length, $out["new"].Length)
  if (-not $same) { @($diff) | Select-Object -First 6 | ForEach-Object { "    " + $_.SideIndicator + " " + $_.InputObject.Trim() } }
}
"=== done"