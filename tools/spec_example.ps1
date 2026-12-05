# convert_report.ps1 の仕様ファイルの例。使い方:  .\convert_report.ps1 -Spec spec_example.ps1
# 項目: Add-Item 名前 本文の数値 式(省略=入力値) 行(省略=全体)
$Src = Join-Path $PSScriptRoot '..\examples\report_example.tex'
$Dst = Join-Path $PSScriptRoot '..\examples\report_example_protex.tex'
$Src = (Resolve-Path $Src).Path; $Dst = [IO.Path]::GetFullPath($Dst)
Add-Item 'a_{1}' '2.000 \pm 0.040' $null $null
Add-Item 'b_{1}' '3.50 \pm 0.07' $null $null
Add-Item 'p_{1}' '7.00 \pm 0.20' 'a_{1} b_{1}' $null          # 計算して本文の値と同じなら、計算値になる
Add-Item 's_{1}' '5.50 \pm 0.08' 'a_{1} + b_{1}' $null
Add-Item 'r_{1}' '1.27 \pm 0.04' '\frac{p_{1}}{s_{1}}' $null