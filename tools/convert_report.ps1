# convert_report.ps1 : 手で打った数値のレポートを ProTeX の形に書き換える (仕様ファイルを読む)
#   .\convert_report.ps1 -Spec 仕様.ps1
# 仕様ファイル ($Spec 以外は省略可):
#   $Src      元の .tex (絶対パス)           $Dst      書き出す .tex (絶対パス)
#   $Items    @( @{ N='V_{\ma{th}}'; L='1.8573 \pm 0.0010'; E='式 (省略すると入力値)'; Lines=@(486) (省略すると全体) } , ... )
#   $Extra    半コメント文に先に書く行 (名前の付かない中間の量など)
#   $GraphicsPath  図のフォルダ (元のレポートの場所)
# 手順: 式を書いた項目は、実際に計算して、本文の値と同じになるものだけを「計算値」にする。
#       同じにならないもの (元は丸める前の値で計算していた) は、本文の値を「入力値」として定義する → 組版結果は変わらない。
param([Parameter(Mandatory = $true)][string]$Spec)
$ErrorActionPreference = "Stop"
$u8 = New-Object Text.UTF8Encoding($false); $u8b = New-Object Text.UTF8Encoding($true)
$Extra = @(); $GraphicsPath = $null; $Preamble = @()
$Items = New-Object System.Collections.ArrayList
function Add-Raw($line) { [void]$script:Items.Add(@{ N = '@@RAW'; L = $line; E = $null; Lines = $null; Derived = $false; Got = '' }) }
function Add-Item($n, $l, $e, $lines) { [void]$script:Items.Add(@{ N = $n; L = $l; E = $e; Lines = $lines; Derived = $false; Got = '' }) }
# 表の行 (Src の from..to 行) を、列ごとのリストにする。cols: @{ c = 列番号(0 始まり); B = '基本名'; E = '式の雛形 ({i} は行番号)' }
function Add-Table($from, $to, $cols) {
  $src = [IO.File]::ReadAllLines($script:Src, (New-Object Text.UTF8Encoding($false)))
  $i = 0
  for ($ln = $from; $ln -le $to; $ln++) {
    $i++
    $cells = ($src[$ln - 1] -replace '\\\\\s*(\\hline.*)?$', '') -split '&'
    foreach ($col in $cols) {
      $lit = ($cells[$col.c] -replace '\$', '').Trim()
      $e = if ($col.E) { $col.E.Replace('{i}', "$i") } else { $null }
      $b = $col.B; $name = $b.Substring(0, $b.Length - 1) + ",$i}"
      Add-Item $name $lit $e $(if ($lit -match '\\pm') { $null } else { @($ln) })
    }
  }
}
. $Spec
$lines = [IO.File]::ReadAllLines($Src, $u8)
$work = Split-Path $Dst -Parent

function SigOf([string]$lit) {
  if ($lit -notmatch '\\pm\s*([0-9.]+)\s*\)?(\s*\\times\s*10\^\{-?\d+\})?\s*$') { return $null }
  $d = ($Matches[1] -replace '\.', '').TrimStart('0')
  if ($d.Length -lt 1) { return 1 }
  return $d.Length
}
function KindOf([string]$lit) { if ($lit -match '\\pm' -and $lit -match '\\times\s*10\^\{-?\d+\}\s*$') { return 'sci' }; if ($lit -match '\\pm') { return 'pm' }; if ($lit -match '^-?\d+\.\d+$') { return 'plain' }; return $null }
function LitRegex([string]$lit) {
  $s = [regex]::Escape(($lit -replace '\s+', ''))
  $s = $s.Replace('\\pm', '\s*\\pm\s*').Replace('\\times', '\s*\\times\s*').Replace('\(', '\(\s*').Replace('\)', '\s*\)')
  return $s
}
function DpOf([string]$lit) { if ($lit -match '\.(\d+)$') { return $Matches[1].Length }; return 0 }
function Fmt([string]$lit, [string]$name) { if ((KindOf $lit) -eq 'sci') { return "\tl[sci=1,sig=$(SigOf $lit)]{$name}" }; if ((KindOf $lit) -eq 'pm') { return "\tl[sig=$(SigOf $lit)]{$name}" } else { return "\tlv[dp=$(DpOf $lit)]{$name}" } }
function Norm([string]$s) { ($s -replace '−', '-' -replace '\\times', '×' -replace '\\left|\\right', '' -replace '\^\{(-?\d+)\}', '$1' -replace '\\pm', '±' -replace '\\,', '' -replace '\s', '' -replace '\$', '') }

# 定義の行を作る (リストの要素 X_{a},1 は、リスト X_{a} にまとめる)
function BuildDefs($items, $mode) {
  $out = New-Object System.Collections.Generic.List[string]
  $lists = [ordered]@{}
  foreach ($it in $items) {
    if ($it.N -eq '@@RAW') { $out.Add($it.L); continue }
    if ($it.N -match '^(.*),(\d+)\}$' -and -not $it.E) {            # 入力値のリスト要素
      $base = $Matches[1] + "}"; $idx = [int]$Matches[2]
      if (-not $lists.Contains($base)) { $lists[$base] = @{}; $out.Add("@@LIST:$base") }
      $lists[$base][$idx] = ($it.L -replace '\s+', ' ')
    } elseif ($it.E -and $it.Derived) {
      $out.Add("$($it.N) \equiv $($it.E)")
    } else {
      $lit2 = if ((KindOf $it.L) -eq 'sci') { ($it.L -replace '^\(', '\left(' -replace '\)(\s*\\times)', '\right)$1') } else { $it.L }
      $out.Add("$($it.N) = $lit2")
    }
  }
  $res = New-Object System.Collections.Generic.List[string]
  foreach ($l in $out) {
    if ($l -like '@@LIST:*') {
      $base = $l.Substring(7); $h = $lists[$base]
      $vals = ($h.Keys | Sort-Object | ForEach-Object { $h[$_] }) -join ', '
      $res.Add("$base = \{$vals\}")
    } else { $res.Add($l) }
  }
  return $res
}

# 1) 計算値かどうかを決める (式のある項目は、まず計算値として試す)
foreach ($it in $Items) { $it.Derived = [bool]$it.E }
for ($round = 1; $round -le 6; $round++) {
  $defs = BuildDefs $Items
  $ix = 0; $probe = @(); $show = @()
  foreach ($it in $Items) {
    $ix++; $it.Ix = $ix
    if ($it.E -and (KindOf $it.L)) { $probe += "Z_{$ix} \equiv $($it.E)"; $show += "@@K$ix@@$(Fmt $it.L "Z_{$ix}")@@" }
    if ((KindOf $it.L) -and $it.N -ne '@@RAW') { $show += "@@S$ix@@$(Fmt $it.L $it.N)@@" }
  }
  $test = @('\documentclass[a4paper,11pt]{ltjsarticle}', '\usepackage{amsmath,amssymb}', '\usepackage{mathematica}', '\newcommand{\ma}{\mathrm}', '\begin{document}',
            '\begin{halfcomment}', '\begin{pyprog}') + $Extra + $defs + $probe + @('\end{pyprog}', '\end{halfcomment}') + ($show | ForEach-Object { $_ + '\par' }) + @('\end{document}')
  $tdir = Join-Path $env:TEMP "protex_conv"; New-Item -ItemType Directory -Force $tdir | Out-Null
  [IO.File]::WriteAllLines((Join-Path $tdir "t.tex"), $test, $u8b)
  Push-Location $tdir
  & lualatex -interaction=nonstopmode t.tex > $null 2>$null
  $txt = (& pdftotext -raw t.pdf - 2>$null | Out-String) -replace "\r?\n", ' '
  Pop-Location
  $changed = $false
  foreach ($it in $Items) {
    if (-not $it.E) { continue }
    $m = [regex]::Match($txt, [regex]::Escape("@@K$($it.Ix)@@") + '(.*?)@@')
    $got = if ($m.Success) { Norm $m.Groups[1].Value } else { '(出力なし)' }
    $ok = ($got -eq (Norm $it.L))
    if ($ok -ne $it.Derived) { $it.Derived = $ok; $changed = $true }
    $it.Got = $got
  }
  foreach ($it in $Items) {
    if ($it.N -eq '@@RAW' -or -not (KindOf $it.L)) { continue }
    $m = [regex]::Match($txt, [regex]::Escape("@@S$($it.Ix)@@") + '(.*?)@@')
    $shown = if ($m.Success) { Norm $m.Groups[1].Value } else { '(出力なし)' }
    $it.NoRep = (-not $it.Derived) -and ($shown -ne (Norm $it.L))
    $it.Shown = $shown
  }
  if (-not $changed) { break }
}$report = foreach ($it in $Items) { if ($it.E -or $it.NoRep) { [pscustomobject]@{ 名前 = $it.N; 本文 = $it.L; 結果 = $(if ($it.Derived) { '計算値' } else { "入力値 (計算すると $($it.Got))" }); 置換 = $(if ($it.NoRep) { "しない (表示 $($it.Shown))" } else { '' }) } } }
$report | Format-Table -AutoSize | Out-String -Width 250 | Write-Host

# 2) 本文の書き換え
$body = New-Object System.Collections.Generic.List[string]
for ($i = 0; $i -lt $lines.Count; $i++) { $body.Add($lines[$i]) }
$sorted = $Items | Sort-Object @{ Expression = { $_.L.Length }; Descending = $true }, @{ Expression = { $_.Ix } }
foreach ($it in $sorted) {
  if (-not (KindOf $it.L)) { continue }
  if ($it.NoRep) { continue }
  $pat = '(?<![\d.])' + (LitRegex $it.L) + '(?![\d])'
  $rep = Fmt $it.L $it.N
  $rep = $rep -replace '\$', '$$$$'
  $scope = if ($it.Lines) { $it.Lines } else { 1..$body.Count }
  foreach ($ln in $scope) {
    $k = $ln - 1
    if ($k -ge $body.Count) { continue }
    if ($it.Lines) { $body[$k] = ([regex]$pat).Replace($body[$k], $rep, 1) } else { $body[$k] = [regex]::Replace($body[$k], $pat, $rep) }
  }
}
# 3) 半コメント文と前文
$defs = BuildDefs $Items
$block = @('% ── 測定値と解析 (半コメント文: PDF には出ない) ──', '\begin{halfcomment}', '\begin{pyprog}') + $Extra + $defs + @('\end{pyprog}', '\end{halfcomment}', '')
$out = New-Object System.Collections.Generic.List[string]
$done = $false
foreach ($l in $body) {
  if (-not $done -and $l -match '^\s*\\begin\{document\}') {
    $out.Add('\usepackage{mathematica}')
    if ($GraphicsPath) { $out.Add('\graphicspath{{' + $GraphicsPath + '}}') }
    foreach ($p in $Preamble) { $out.Add($p) }
    $out.Add($l)
    foreach ($b in $block) { $out.Add($b) }
    $done = $true
  } else { $out.Add($l) }
}
[IO.File]::WriteAllLines($Dst, $out, $u8b)
"書き出し: $Dst"
