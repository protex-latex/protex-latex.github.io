[English](README.md) | **日本語** | [解説サイト](https://protex-latex.github.io/)

# ProTeX（日本語）

TeX の文書の中で計算をして、結果を本文に自動で入れる LuaLaTeX 用パッケージです（他の TeX でも、前処理を使えば使えます）。
半コメント文（PDF に出ない部分）に測定値と式を TeX の数式で書き、本文では名前を打つだけで数字が出ます。
外部の Python / Mathematica / Fortran / Gnuplot は不要です。

## できること
- 不確かさつきの値、`mean`（同じ値が並んだときは「最小の目盛り / (2√3)」）、最小 2 乗（`linfit` / `linfitw`）、表、和・積、関数
- `\equiv` での定義、`\pt{}` / `\ps{}`、`calcu` 環境（`align` の上位互換。定義した文字の積を計算）
- `data` 環境で Excel の範囲を読む（`\import{ファイル.xlsx}`、`\data{T \equiv B2:B20}`）
- 内蔵の作図（`tlplot`、`gnuplot` 環境の一部）。四辺を枠で囲み、主目盛り・副目盛りつき。外部のプログラムは不要
- MaTeX 連携: `matex_run.js` が MaTeX の `.mtexs` をコマンドラインで実行し、`Export[...]` で作った図をそばに書き出します。VS Code 拡張には「ProTeX: MaTeX (.mtexs) の図を作る」コマンドがあります。
- 半コメント文の PDF（`<名前>-half.tex`）：式、数値を代入した形、値を、手書きの形で出力
- `python` / `fortran` / `c` 環境（サブセット）

## 必要なもの
- 直接使う：LuaLaTeX が使える TeX 環境（TeX Live / MiKTeX）
- 他の TeX（upLaTeX / pLaTeX / XeLaTeX / pdfLaTeX）：前処理を使う（`texlua`、`protexcompat.sty`。PDF の図があるときは Ghostscript も）

## 導入
`*.sty` を自分の `.tex` と同じフォルダか、`texmf/tex/latex/protex/` に置き、`lualatex` で組版します。
プリアンブルに `\usepackage{protexmath}` を書きます。文書のフォルダに古い `protex.sty` を残さないでください（新しい方が隠れます）。

## LuaLaTeX 以外の TeX で使う
```powershell
.\protex_build.ps1 レポート.tex -Engine uplatex     # xelatex / pdflatex / platex も可
```
`protex_pre.lua`（`texlua` で動く）が、ProTeX と同じ書き換えを先に行い、ふつうの `レポート-pre.tex` を作ります
（protex → `protexcompat`、ltjsarticle → bxjsarticle、図は pgfplots、XeLaTeX には日本語フォント）。
`protex_build.ps1` は、図の PDF を Ghostscript で `_protex_fig/` に作り直します（dvipdfmx が読めない PDF があるため）。
実験レポート 7 本で、upLaTeX と XeLaTeX の両方で、エラーなく組版でき、数値は LuaLaTeX と一致しました。時間は直接の LuaLaTeX より長くなります。

## ファイル
`protex.sty`（本体。`src/` から生成）、`protexmath.sty` / `protexpy.sty` / `protexfortran.sty` / `protexc.sty`（各環境）、
`protexcompat.sty`・`protex_pre.lua`・`protex_build.ps1`（他の TeX 用）、`to_xlsx.ps1`（半コメント文の数値定義を Excel に移す）、
`rename_names.lua` / `ma_subscripts.lua` / `frac_convert.lua`（既存の文書の変換）、`src/`（Lua のソース）、`examples/`、`doc/commands-ja.pdf`（コマンド一覧）、`CHANGELOG.md`。

## 数式の書き方（TeX に統一）
割り算は `a/b`、`\div`、`\frac{a}{b}`、`\dfrac{a}{b}` のどれでも書けます（同じ意味。C と Fortran の整数どうしは切り捨て）。プリアンブルの `\newcommand` / `\def` で作った短縮形は、式の中でも使えます。`30^\circ` は 30 度です。

## C 言語
`\begin{c} ... \end{c}` で C のプログラムをそのまま書くと、ソースと実行結果が出ます（`\usepackage{protexc}`）。Lua で作ったインタプリタが実行します。
対応: 基本型・配列・ポインタ・struct/typedef/enum・再帰・関数ポインタ・if/for/while/do/switch・`#define`・主な標準関数・malloc/free・scanf。非対応: union・goto・ファイル入出力・C++。

## 注意
- `\notag` は再定義しないでください（`\renewcommand{\notag\\}{…}` は、直後の `\\` を消して、番号が消えなくなります）。
- `mathematica` / `python` / `fortran` は環境の書き方の名前で、各製品とは無関係です。
- ライセンスは MIT です。

## 質問と回答・非公開の相談 (1.16)
- サイトには、公開の「質問と回答」(アカウント不要で質問できる。あなたが Google スプレッドシートの「回答」の列に書くと、ページに載る) と、「非公開で相談」(返信用のメールアドレスつきで、質問・リクエスト・改善案を送れる。あなたが「返信」の列に書くと、自動でメールが届く) があります。この 2 つと、写真つきの意見フォームは、あなたが作る 1 つの Google Apps Script のウェブアプリに届きます (tools/feedback_receiver.gs、手順は tools/FEEDBACK_SETUP.md)。

## 意見を自分だけが見られる場所に受け取る (1.15)
- サイトの意見フォームは、自分で作った Google Apps Script のウェブアプリに送れます (tools/feedback_receiver.gs、手順は tools/FEEDBACK_SETUP.md)。文章は Google スプレッドシートに、写真は Google ドライブのフォルダに、あなたのアカウントだけが開ける形で保存され、メールでも知らせます。docs/assets/config.js の `endpoint` と `endpointType: "gas"` を設定します。

## サイトと VS Code 拡張
- `docs/` は静的な解説サイトです (`docs/index.html` を開く。GitHub Pages でそのまま公開できます)。導入の手順・使い方・コマンド一覧の PDF・写真つきで送れる意見のフォームがあります。
- `vscode-extension/` は VS Code 拡張です (組版・診断・スニペット)。`package.ps1` で .vsix を作ります。

## どの TeX でも、そのまま (1.11)
- `uplatex -shell-escape doc.tex` (xelatex / pdflatex も): 前文に `\usepackage{protex}` を書いたままで、`protexbridge.sty` が本文を `texlua protex_pre.lua` で書き換えて読み込みます。`-shell-escape`、`protexbridge.sty`、`protexcompat.sty`、`protex_pre.lua` と、そのエンジンで使えるクラスが要ります。確認: upLaTeX・XeLaTeX・pdfLaTeX (小さな例)。未確認: pLaTeX・Overleaf。

## C++ (Cplpl 環境, 1.12)
- `\begin{Cplpl} ... \end{Cplpl}` で C++ のサブセット (iostream、参照、メンバ関数・コンストラクタつきの class/struct、vector、string、new/delete、範囲 for、auto) が動きます。C に直してから、同じインタプリタで実行します。変換器は、この環境を使ったときだけ読み込みます。非対応: テンプレート、継承、演算子のオーバーロード、デストラクタ、vector・string 以外の STL。

## 標準の短縮形 (1.14)
- `\ma` (\mathrm)、`\m` (少し空けて立体。単位用)、`\f` / `\df` (\frac / \dfrac)、`\dis`、`\te` / `\teb` (\text / \textbf)、`\p` (\partial)、`\anA`、`\kakko` / `\kakukakko` / `\nami` (大きさが合う括弧)、`\limit`、`\inte`、`\daikakko`、`\hyoukabo` は、`\newcommand` を書かなくても使えます。同じ名前を自分で定義すれば、そちらが優先されます。
