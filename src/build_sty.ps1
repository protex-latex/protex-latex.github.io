# protex.sty を組み立てる (開発用)。Lua のコードは、sty の中に「%| で始まるコメント行」として埋め込む。
# TeX はその行を無視し、protex.sty が起動時に自分自身を読んで、その行から Lua を取り出して実行する。
$P = Split-Path -Parent $PSScriptRoot
$clua = (Get-Content "$P\開発用\protex_c.lua" -Raw -Encoding UTF8)
$cblock = "-- ===== C 言語 (protex_c.lua を埋め込み) =====`nP.run_c = (function(...)`n" + $clua.TrimEnd() + "`nend)(P, esc_text, warn)`n"
$lua = (Get-Content "$P\開発用\protex_core.lua" -Raw -Encoding UTF8) -replace "(?m)^return P\s*$",""
$xlua = (Get-Content "$P\開発用\protex_xl.lua" -Raw -Encoding UTF8) + "`n" + (Get-Content "$P\開発用\protex_fit.lua" -Raw -Encoding UTF8) + "`n" + (Get-Content "$P\開発用\protex_plot_native.lua" -Raw -Encoding UTF8)
$xblock = "-- ===== Excel / Gnuplot (protex_xl.lua を埋め込み) =====`n;(function(...)`n" + $xlua.TrimEnd() + "`nend)(P, esc_text, warn)`n"
$cpplua = (Get-Content "$P\開発用\protex_cpp.lua" -Raw -Encoding UTF8)
if ($cpplua.Contains("]==]")) { throw "protex_cpp.lua に ]==] が含まれています" }
$cppblock = "-- ===== C++ (protex_cpp.lua を埋め込み。使うときだけ読み込む) =====`nP.cpp_src = [==[`n" + $cpplua.TrimEnd() + "`n]==]`nP.cpp_translate = function(s) if not P.cpp_mod then P.cpp_mod = assert(load(P.cpp_src, `"protex_cpp`"))() end return P.cpp_mod.translate(s) end`n"
$jjlua = (Get-Content "$P\開発用\protex_jsjava.lua" -Raw -Encoding UTF8)
if ($jjlua.Contains("]==]")) { throw "protex_jsjava.lua に ]==] が含まれています" }
$jjblock = "-- ===== Java / JavaScript (使うときだけ読み込む) =====`nP.jj_src = [==[`n" + $jjlua.TrimEnd() + "`n]==]`nP.jsjava_run = function(l, o, lang) if not P.jj_mod then P.jj_mod = assert(load(P.jj_src, `"protex_jsjava`"))(P, esc_text, warn) end return P.jj_mod.run(l, o, lang) end`n"
$scilua = (Get-Content "$P\開発用\protex_sci.lua" -Raw -Encoding UTF8)
if ($scilua.Contains("]==]")) { throw "protex_sci.lua に ]==] が含まれています" }
$sciblock = "-- ===== MATLAB / Julia / R (使うときだけ読み込む) =====`nP.sci_src = [==[`n" + $scilua.TrimEnd() + "`n]==]`nP.sci_run = function(l, o, lang) if not P.sci_mod then P.sci_mod = assert(load(P.sci_src, `"protex_sci`"))(P, esc_text, warn) end return P.sci_mod.run(l, o, lang) end`n"
$hylua = (Get-Content "$P\開発用\protex_hyper.lua" -Raw -Encoding UTF8)
if ($hylua.Contains("]==]")) { throw "protex_hyper.lua に ]==] が含まれています" }
$hyblock = "-- ===== 複素数・4 元数 (使うときだけ読み込む) =====`nP.hyper_src = [==[`n" + $hylua.TrimEnd() + "`n]==]`n"
$mplua = (Get-Content "$P\開発用\protex_mathpl.lua" -Raw -Encoding UTF8)
if ($mplua.Contains("]==]")) { throw "protex_mathpl.lua に ]==] が含まれています" }
$mpblock = "-- ===== mathematicapl (使うときだけ読み込む) =====`nP.mathpl_src = [==[`n" + $mplua.TrimEnd() + "`n]==]`n"
$calclua = (Get-Content "$P\開発用\protex_calc.lua" -Raw -Encoding UTF8)
if ($calclua.Contains("]==]")) { throw "protex_calc.lua に ]==] が含まれています" }
$calcblock = "-- ===== TeX の微積分 (使うときだけ読み込む) =====`nP.calc_src = [==[`n" + $calclua.TrimEnd() + "`n]==]`n"
$lua = $lua.TrimEnd() + "`n" + $cblock + $cppblock + $jjblock + $sciblock + $hyblock + $mpblock + $calcblock + $xblock
$head = @"
%% protex.sty --- ProTeX: TeX の文書の中で計算して、結果を自動で組版する (LuaLaTeX 専用・外部プログラム不要)
%%
%%   \usepackage{protex}    lualatex で組版するだけ。Python などは要らない。
%%
%%   %@ a = 2.000 \pm 0.040           行頭の %@ は、LaTeX ではコメント。ProTeX は実行する (出力しない)
%%   \begin{halfcomment} ... \end{halfcomment}   複数行の「半コメント文」(実行するが出力しない)
%%   \begin{comment} ... \end{comment}           普通のコメント (実行も出力もしない)
%%   \tl{a}  \tlv{a}  \tlu{a}  \tlr{a}           値の呼び出し (有効桁をそろえる)。[unit=,sig=,digits=,sci=1]
%%   \tlcalc{g = \frac{...}{...}}                計算過程を出力して g に代入
%%   \tlprop{f = a \times b}                     不確かさの伝播の式
%%   align などで「式 =」で終わる行 → 結果を自動で書き込む / 「= f」→ f の値に置き換える
%%
%% (このファイルの末尾の「%|」で始まる行が ProTeX 本体 (Lua)。TeX にはコメントとして無視され、
%%  下の \directlua がこのファイル自身から取り出して実行する。)
\NeedsTeXFormat{LaTeX2e}
\ProvidesPackage{protex}[2026/12/01 v1.0 ProTeX]
\ifdefined\directlua\else\RequirePackage{protexbridge}\endinput\fi
\RequirePackage{amsmath,amssymb,graphicx,xcolor}
\RequirePackage{animate}    % アニメーション (animate, animbegin ... animend)
% 標準の短縮形 (利用者が同じ名前を定義していれば、それが優先される: \providecommand は \AtBeginDocument で行う)
\AtBeginDocument{%
  \providecommand{\ma}{\mathrm}\providecommand{\m}{\;\mathrm}\providecommand{\f}{\frac}\providecommand{\df}{\dfrac}\providecommand{\dis}{\displaystyle}%
  \providecommand{\te}[1]{\text{#1}}\providecommand{\teb}[1]{\textbf{#1}}\providecommand{\p}{\partial}\providecommand{\anA}{\mathring{A}}%
  \providecommand{\limit}[2]{\lim_{#1 \to #2}}\providecommand{\kakko}[1]{\left(#1\right)}\providecommand{\kakukakko}[1]{\left[#1\right]}%
  \providecommand{\nami}[1]{\left\{#1\right\}}\providecommand{\daikakko}[3]{\left[#1\right]_{#2}^{#3}}\providecommand{\inte}[2]{\int_{#1}^{#2}}%
  \providecommand{\hyoukabo}[2]{\left.{#1}\right|_{#2}}}
% 通常は、入力の行を TeX が読む前に ProTeX が書き換えるので、下の定義は使われない (複数行にまたがる指定などの保険)
\providecommand{\tl}[2][]{\textbf{[ProTeX: \textbackslash tl は1行で書いてください]}}
\providecommand{\tlv}[2][]{\tl{}}\providecommand{\tlu}[2][]{\tl{}}\providecommand{\tlr}[2][]{\tl{}}
\providecommand{\tlcalc}[2][]{\tl{}}\providecommand{\tlprop}[2][]{\tl{}}
% プログラム環境 tlprogram の出力 (tlout) とプログラムの表示 (tlcode)
\newenvironment{tlout}{\begin{quote}\small}{\end{quote}}
\newenvironment{tlcode}{\begin{quote}\small}{\end{quote}}
\directlua{
  local pct, nl = string.char(37), string.char(10)
  local path = kpse.find_file("protex.sty", "tex")
  local f = assert(io.open(path, "rb"))
  local src = f:read("*a")
  f:close()
  local buf = {}
  for ln in (src .. nl):gmatch("([^" .. nl .. "]*)" .. nl) do
    if ln:sub(1, 2) == pct .. "|" then table.insert(buf, (ln:sub(3):gsub(string.char(13) .. "$", ""))) end
  end
  local chunk, e = load(table.concat(buf, nl), "protex.sty")
  if not chunk then error("protex.sty の Lua を読み込めません: " .. tostring(e)) end
  chunk()
  protex.install()
}
% グラフは Gnuplot で描くので、pgfplots (読み込みに約 2 秒) は、必要な文書のときだけ読む (Gnuplot が無いとき・axis を直接書くとき・animate を使うとき)
\ifnum\directlua{tex.sprint(protex.need_pgfplots() and 1 or 0)}=1
  \RequirePackage{pgfplots}
  \pgfplotsset{compat=newest}
\fi
\endinput

"@
$body = ($lua.TrimEnd() -split "`r?`n" | ForEach-Object { "%|" + $_ }) -join "`n"
[IO.File]::WriteAllText("$P\protex.sty", ($head -replace "`r","") + $body + "`n", (New-Object Text.UTF8Encoding($false)))
$h = (kpsewhich -var-value=TEXMFHOME).Trim()
New-Item -ItemType Directory -Force "$h\tex\latex\protex" | Out-Null
Copy-Item "$P\protex.sty" "$h\tex\latex\protex\protex.sty" -Force
Copy-Item "$P\開発用\protexcompat.sty" "$h\tex\latex\protex\protexcompat.sty" -Force
Copy-Item "$P\開発用\protexbridge.sty" "$h\tex\latex\protex\protexbridge.sty" -Force
Copy-Item "$P\開発用\protex_pre.lua" "$h\tex\latex\protex\protex_pre.lua" -Force
$fsty = @"
%% fortran.sty --- \usepackage{fortran} で、文書の中の Fortran (自由形式) をそのまま実行して組版する (LuaLaTeX 専用)
%%
%%   \begin{fortran}[input={3 5}]      プログラムをそのまま書く。上にソース、下に実行結果が出る
%%     program ex1
%%       integer :: i, j
%%       read(*,*) i, j
%%       print *, (2*i+1)**2 - (2*j+1)**2
%%     end program ex1
%%   \end{fortran}                     [show=out] 結果だけ / [show=code] ソースだけ。read(10,*) / write(10,*) / open も使える
\NeedsTeXFormat{LaTeX2e}
\ProvidesPackage{fortran}[2026/12/01 v1.0 Fortran on ProTeX]
\RequirePackage{protex}
\endinput

"@
[IO.File]::WriteAllText("$P\fortran.sty", ($fsty -replace "`r",""), (New-Object Text.UTF8Encoding($false)))
Copy-Item "$P\fortran.sty" "$h\tex\latex\protex\fortran.sty" -Force
$msty = @"
%% mathematica.sty --- \usepackage{mathematica} : Mathematica 風の計算。式は TeX の数式で書く (LuaLaTeX 専用)
%%
%%   \begin{mathematica}               各行を実行し、値を「式 = 値」で表示する (記号計算・echo が既定)
%%     \mathrm{expand}((x+y)^3)
%%     \mathrm{D}(\sin(x)x^2, x)
%%     \mathrm{series}(\exp(x), x, 0, 5)
%%     \mathrm{dsolve}(\{y\prime(x) = -y(x) + 1, y(0) = 0\}, y(x))
%%     \mathrm{plot}(\sin(x), x, 0, 2\pi)
%%     \mathrm{animate}(\mathrm{plot}(\sin(x - t), x, 0, 6, \text{yrange}=\{-1,1\}), t, 0, 6, 1, 4)
%%   \end{mathematica}                 末尾に ; を付けた行は値を表示しない
\NeedsTeXFormat{LaTeX2e}
\ProvidesPackage{mathematica}[2026/12/01 v1.0 Mathematica on ProTeX]
\RequirePackage{protex}
\endinput

"@
[IO.File]::WriteAllText("$P\mathematica.sty", ($msty -replace "`r",""), (New-Object Text.UTF8Encoding($false)))
Copy-Item "$P\mathematica.sty" "$h\tex\latex\protex\mathematica.sty" -Force
# 日本語のパスは lualatex から Python に環境変数で渡せないので、ASCII のパス (ジャンクション) 経由にする
$junc = "$h\protex_py"
if(-not (Test-Path $junc)){ New-Item -ItemType Junction -Path $junc -Target "$P\旧Python版" | Out-Null }
$pyhome = $junc -replace '\\','/'
$psty = @"
%% python.sty --- \usepackage{python} : Python の書き方をそのまま TeX の中で実行する (外部の Python は不要。LuaLaTeX 専用)
%%
%%   \begin{python}                 def / for / while / if-elif-else / リスト・内包表記 / f文字列 / lambda / math / numpy / matplotlib
%%     import numpy as np
%%     import matplotlib.pyplot as plt
%%     x = np.linspace(0, 2*np.pi, 100)
%%     plt.plot(x, np.sin(x), label='sin')   ->  pgfplots の図になる
%%     plt.show()
%%   \end{python}                   上にソース、下に print の出力と図。[show=out] で結果だけ。emit(r'\TeX') で TeX をそのまま出力
%%   式を TeX の数式で書きたいときは \begin{pyprog} (数値) / \begin{pysym} (記号計算) を使う (中身は mathematica 環境と同じ)。
%%
%%   本物の Python が要る処理は \begin{pyext} / \begin{pyanim}。物理シミュレーションは protex の \begin{simulation}[kind=...] (純TeX)。
%%   こちらは初回だけ lualatex の -shell-escape が必要 (結果は _protex_py/ に保存され、2 回目からは不要)。
\NeedsTeXFormat{LaTeX2e}
\ProvidesPackage{python}[2026/12/02 v2.0 Python on ProTeX]
\RequirePackage{protex}
\RequirePackage{graphicx,xcolor,amsmath,amssymb}
\def\protexpyhome{$pyhome}
\endinput

"@
[IO.File]::WriteAllText("$P\python.sty", ($psty -replace "`r",""), (New-Object Text.UTF8Encoding($false)))
Copy-Item "$P\python.sty" "$h\tex\latex\protex\python.sty" -Force
$csty = @"
%% protexc.sty --- \usepackage{protexc} で、文書の中の C 言語 (サブセット) をそのまま実行して組版する (LuaLaTeX 専用)
%%
%%   \begin{c}[input={3 5}]            C のプログラムをそのまま書く。上にソース、下に実行結果が出る
%%     #include <stdio.h>
%%     int main(void) { int a, b; scanf("%d %d", &a, &b); printf("%d\n", a + b); return 0; }
%%   \end{c}                           [show=out] 結果だけ / [show=code] ソースだけ。半コメント文の中でも使える (出力しない)
%%   対応: int/char/short/long/float/double/_Bool, 配列, ポインタ, struct/typedef/enum, 関数 (再帰・関数ポインタ),
%%         if/for/while/do/switch, #define (関数形式も), stdio/stdlib/string/math/ctype の主な関数, malloc/free
%%   非対応: union, goto, ファイル入出力, ビットフィールド, 可変長引数の自作関数
\NeedsTeXFormat{LaTeX2e}
\ProvidesPackage{protexc}[2026/12/03 v1.0 C-style computation on ProTeX]
\RequirePackage{protex}
\endinput

"@
[IO.File]::WriteAllText("$P\protexc.sty", ($csty -replace "`r",""), (New-Object Text.UTF8Encoding($false)))
Copy-Item "$P\protexc.sty" "$h\tex\latex\protex\protexc.sty" -Force
"protex.sty を作成し、$h\tex\latex\protex\ に入れました ($((Get-Item "$P\protex.sty").Length) bytes)"