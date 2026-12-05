# update_site.ps1 : サイトの PDF を最新にする (コマンド一覧と demo を組版して docs/pdf/ に置く)
$root = Split-Path -Parent $PSScriptRoot
Push-Location (Join-Path $root "doc")
1..2 | ForEach-Object { & lualatex -interaction=nonstopmode commands-ja.tex | Out-Null }
Copy-Item commands-ja.pdf (Join-Path $root "docs\pdf\commands-ja.pdf") -Force
Pop-Location
Push-Location (Join-Path $root "examples")
1..2 | ForEach-Object { & lualatex -interaction=nonstopmode demo.tex | Out-Null }
& lualatex -interaction=nonstopmode demo-half.tex | Out-Null
Copy-Item demo.pdf (Join-Path $root "docs\pdf\demo.pdf") -Force
Copy-Item demo-half.pdf (Join-Path $root "docs\pdf\demo-half.pdf") -Force
Copy-Item demo.tex (Join-Path $root "docs\examples\demo.tex") -Force
Pop-Location
"サイトの PDF を更新しました"