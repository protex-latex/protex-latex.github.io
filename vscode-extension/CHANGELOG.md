# Changelog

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
