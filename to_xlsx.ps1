param([string]$Tex,[string]$Xlsx,[string]$Out)
# 半コメント文の数値だけの定義 (リスト・単独の数値) を Excel に書き出し、\data{...} に置き換える
$u = New-Object Text.UTF8Encoding($false)
$lines = [IO.File]::ReadAllLines($Tex, $u)
function ColName([int]$n){ $s=''; while($n -gt 0){ $m=($n-1)%26; $s=[string][char](65+$m)+$s; $n=[int][math]::Floor(($n-$m-1)/26) }; $s }
$items = @(); $new = New-Object System.Collections.Generic.List[string]
$first = -1; $inHalf = $false
for($i=0;$i -lt $lines.Count;$i++){
  $ln = $lines[$i]
  if($ln -match '\\begin\{(halfcomment|pyprog)\}'){ $inHalf=$true; if($first -lt 0){ $first=$new.Count } }
  if($ln -match '\\end\{(halfcomment|pyprog)\}'){ $inHalf=$false }
  $m1=[regex]::Match($ln,'^\\mathrm\{(\w+)\}\s*=\s*\\\{([-+0-9.,eE\s]+)\\\}\s*$')
  $m2=[regex]::Match($ln,'^\\mathrm\{(\w+)\}\s*=\s*([-+]?[0-9]+\.?[0-9]*(?:[eE][-+]?[0-9]+)?)\s*$')
  if($inHalf -and $m1.Success){ $items += ,@($m1.Groups[1].Value, @($m1.Groups[2].Value -split ',' | % { $_.Trim() } | ? { $_ -ne '' }), $true); continue }
  if($inHalf -and $m2.Success){ $items += ,@($m2.Groups[1].Value, @($m2.Groups[2].Value), $false); continue }
  $new.Add($ln)
}
if($items.Count -eq 0){ "データなし"; return }
$xl = New-Object -ComObject Excel.Application; $xl.Visible=$false; $xl.DisplayAlerts=$false
$wb = $xl.Workbooks.Add(); $ws = $wb.Worksheets.Item(1); $ws.Name='data'
$ws.Cells.NumberFormat='@'
$dl = New-Object System.Collections.Generic.List[string]
$col=1
foreach($it in $items){
  $name=$it[0]; $vals=$it[1]; $c=ColName $col
  $ws.Cells.Item(1,$col).Value2 = $name
  for($k=0;$k -lt $vals.Count;$k++){ $ws.Cells.Item(2+$k,$col).Value2 = [string]$vals[$k] }
  $end = 1+$vals.Count
  $dl.Add("\data{\mathrm{$name} \equiv ${c}2:${c}$end}")
  $col++
}
if(Test-Path $Xlsx){ Remove-Item $Xlsx -Force }
$wb.SaveAs($Xlsx, 51); $wb.Close($false); $xl.Quit()
[void][Runtime.InteropServices.Marshal]::ReleaseComObject($xl)
$leaf = Split-Path $Xlsx -Leaf
$blk = @("\begin{data}","\import{$leaf}") + $dl + @("\end{data}","")
$new.InsertRange($first, [string[]]$blk)
[IO.File]::WriteAllLines($Out, $new, $u)
"{0}: {1} 個の定義を Excel に書き出しました ({2} 列)" -f (Split-Path $Tex -Leaf), $items.Count, ($col-1)
