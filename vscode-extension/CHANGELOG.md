# Changelog

## 1.7.21
- 同梱の protex.sty を更新: gnuplot の内蔵の作図に、棒グラフ・histogram・impulses・steps・filledcurves・dots・set arrow・列の計算・ファイル読み込み・三項演算子を追加。

## 1.7.20
- PDF ビューアの保存ボタンで、注釈 (ハイライト・描画など) つきの PDF を「<名前>-annotated.pdf」に保存できるようにした。

## 1.7.19
- PDF のタブの右上に印刷アイコンを追加 (ProTeX: PDF を印刷する)。ビューアで開いて印刷するか、既定のプリンターにそのまま印刷するかを選べる。LaTeX Workshop の PDF ビューアのツールバー (注釈・印刷・保存・回転・見開きなど) が自動で隠れないようにした。

## 1.7.18
- fitalign 環境: フィットの式・係数 (標準不確かさつき)・R² を、図の中 (位置: bottomright など) と本文 (align*) に出す。\equiv で名前を付けて呼べる。Python 環境でも同じ形式 (F_1 \equiv fit(f) / fitalign)。ProTeX の Python で f = lambda t, a: ... と書くとフリーズした不具合を直した。スニペット ptfitalign。

## 1.7.17
- フィット機能: \tlplotdata の fit= (poly2 / exp / expdecay / pow / log / gauss / lorentz / sin / dampsin / {式; 初期値}) と eq= (式・係数±標準不確かさ・R² を図に書く)、gnuplot の fit (f(x) = ... / fit f(x) $d using 1:2 via a, b / set fitlabel / sprintf)、Python の curve_fit・polyfit・fitplot。計算は内蔵 (外部の Gnuplot・Python は不要)。
- スニペット: ptfitplot / ptfitexpr / ptgpfit / ptpyfit。

## 1.7.16
- MaTeX (.mtexs) の図を作るコマンド「ProTeX: MaTeX (.mtexs) の図を作る」と、同梱の matex_run.js (コマンドラインでも使える) を追加。Export した図を、.mtexs のあるフォルダに書き出す。
- 外部の Gnuplot を呼ぶ処理をなくした (図はすべて内蔵の作図)。Excel を開いたままでも、データを読める。
- 1.7.14 の package.json の BOM で、拡張を開けなかった不具合を直した。

## 1.0.0
- 組版 (LuaLaTeX / 前処理つきの他の TeX)、PDF・半コメント文の PDF を開く、診断 (Problems)、パッケージの導入、古い protex.sty の確認、Excel への書き出し、スニペット。

## 1.1.0
- LuaLaTeX 以外のエンジンを、protexbridge 経由で直接組版できるようにした (設定 protex.nonLuaMode = bridge、既定)。

## 1.2.0
- スニペット ptcpp (C++ の Cplpl 環境) と ptc (C の c 環境)。同梱の .sty を更新。

## 1.2.1
- 同梱の .sty を更新 (割り算を / や \div でも書ける)。

## 1.3.0
- 同梱の .sty を更新 (標準の短縮形 \ma \m \f \df など。\newcommand を書かなくてよい)。ptpre から \newcommand{\ma}{\mathrm} を外した。

## 1.4.0
- java / javascript (js) environments, TeX-first operator symbols in all languages (\oplus \land \lor \wedge \vee \neg \bmod \ll \gg). Snippets ptjs and ptjava. Bundled protex.sty updated.

## 1.5.0
- matlab (octave) / julia / R environments. Snippets ptmatlab, ptjulia, ptr. Bundled protex.sty updated.

## 1.6.0
- pythonpl environment (complex numbers and quaternions), complex/quaternion and plotting in matlab/julia/R. Snippet ptpl. Bundled protex.sty updated.

## 1.7.0
- mathematicapl environment (integrate, limit, sum, nsolve, eigenvalues, matrices as nested lists, quaternions). Python bit/logic symbols are now pythonpl-only. Snippet ptmpl.

## 1.7.1
- Bundled protex.sty updated: TeX-style calculus in all programming environments.

## 1.7.2
- PowerShell の実行方針を、Bypass から RemoteSigned に変えた (マーケットプレイスの検査対応)。
