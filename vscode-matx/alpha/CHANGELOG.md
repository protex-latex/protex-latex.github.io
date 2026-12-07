# 2.1.0
- **段落ごとの実行**: ふつうのファイルを、空行で区切った段落に分けて書く。Ctrl+Enter: カーソルのある段落を実行 / Shift+Enter: 実行して次の段落へ / Ctrl+Shift+Enter: すべての段落を上から順に実行 (定義が引き継がれる)。エディター右上の再生ボタンは、同じ実行 (全段落の実行ボタンも追加)。
- **独自の拡張子**: ノートブックは `.mtex` (JSON 形式)、ふつうのファイルは `.mtexs`。他のソフトと同じ拡張子 (`.nb` など) を、既定で受け持つのをやめた: `.nb` は、「エディターを選ぶ」から、選んだときだけ開く。旧名の `.nba` も、そのまま開ける。

# 2.0.2
- 実際の VS Code で、Ctrl+Enter と同じ「選択範囲 (または式) を実行する」を、エディター右上の再生ボタンで確認 (結果が行の右に出て、図・3D は横の出力パネルに出る)。前に実行した行の結果も、残るようにした。

# 2.0.1
- エディター右上に、実行ボタン (再生) を追加 (言語モードが MaTX / MathTeX のとき)。

# 2.0.0
- **名前を変えた**: 拡張の名前を、MathTeX にした (旧: Mathematica 系の名前。商標への配慮)。もう一方は、MaTX (Wolfram 言語の書き方)。コマンド・設定の名前も、mathtex に変わった。
- **有料のライセンスは、一切要らない**: Wolfram の計算エンジンに頼るコードを、すべて外した。計算は、無料の計算エンジン (Python + SymPy + NumPy + matplotlib) だけで行う。Python が無い・ライブラリが足りないときは、案内とインストール用のコマンド (「計算エンジンの準備」) が出る。
- **Ctrl+Enter**: ふつうのファイルで、言語モードを「MathTeX」にして Ctrl+Enter を押すと、選択範囲 (なければ、空行で区切られたかたまり) を実行する。結果は行の右に 1 行で出て、図・3D・Manipulate・長い結果は、横の出力パネルに出る。言語モードの選択の一覧に、「MathTeX」が出る。
- 計算エンジンを入れ替えたとき、古いエンジンの終了の知らせで新しいエンジンが止まる不具合を直した。

# 1.5.2
- 実際の VS Code で、.nb / .nba とも、Manipulate のスライダー・Locator・3D の軸ラベルを確認。
- 3D のホイール拡大は、クリックから 4 秒間だけ有効 (その外では、ページがスクロールする)。
- ProTeX カーネル: `a /. x_ /; cond :> rhs` の優先順位を直した。

# 1.5.1
- Wolfram カーネルの 3D の図にも、軸の名前・目盛りの数字・フォント (BaseStyle の FontFamily) を表示する。
- 3D の軸ラベルの既定のフォントを Times New Roman にした (ProTeX カーネルの図も)。
- 3D の図の上で、ホイールでページがスクロールできなくなる問題を直した: クリックしてからホイール (または Ctrl+ホイール) で拡大縮小する。

# 1.5.0
- ProTeX カーネルに、一般のパターン照合を追加: x_  x_Integer  x_?NumericQ  a|b  pat /; cond  f[x_, y_]  x_^n_ など。/. (ReplaceAll)・//. (ReplaceRepeated)・Cases・DeleteCases・MatchQ・Count・Position・FreeQ、関数定義 (f[x_ /; x > 0] := ... や f[x_] /; cond := ...) に使える。
- 関数をさらに追加 (逆三角・双曲線、集合 (Intersection / Complement)、Composition・MapThread・MapIndexed・NestWhile・FixedPoint、Reap / Sow、Hypergeometric、Jacobi・Gegenbauer など)。
- 試験ページ (shared/renderer_test.html) を、ダブルクリックで開くだけで動くようにし、スライダー・点のドラッグ・チェックボックスを試せるようにした。

# 1.4.0
- ProTeX カーネルに、多くの関数を追加: 連想配列 <| |>・型パターン (_Integer など)・文字列・リスト・線形代数 (LinearSolve, Eigenvectors, SVD, QR)・統計 (Quantile, Correlation, LinearModelFit, NonlinearModelFit)・数論・特殊関数 (Bessel, Legendre, Hermite ...)・積分変換 (Laplace, Fourier)・Minimize / Maximize・Dynamic。
- 図を追加: Graphics (点・線・円・文字・矢印)・Show・GraphicsRow / Column / Grid・LogPlot 系・ParametricPlot3D・ListPlot3D・Histogram・BarChart・PieChart・ArrayPlot・VectorPlot・StreamPlot・RegionPlot。Plot に Filling / PlotLegends / Epilog。
- Manipulate のつまみに、Locator (2 次元の点をドラッグ)・チェックボックス・選択肢を追加。
- 説明文から「誤差」の語をなくし、不確かさに統一。

# 1.3.0
- **ライセンス不要の計算エンジン「ProTeX カーネル」を追加** (Python + SymPy + NumPy + matplotlib)。Mathematica / Wolfram Engine がなくても、式の計算・微積分・方程式・微分方程式 (DSolve / NDSolve)・行列・Plot / Plot3D / ContourPlot3D / Manipulate / Animate・Export (png / pdf / svg / gif / mp4) が動く。設定 `engine` が `auto` なら、Wolfram があればそれ、なければ ProTeX カーネルを使う。
- 不確かさつきの値 `Around[値, 不確かさ]` の計算 (足し算・掛け算・べき乗で伝播) と、ListPlot の不確かさの棒。
- 3D の図に、軸の目盛りの数字と軸名 (Times New Roman などのフォント指定つき) を表示。曲面の色は、頂点ごとのなめらかなグラデーション。
- Wolfram カーネルで、クリップされた `Plot3D` を `Animate` したときにカーネルが落ちる問題を、`ClippingStyle -> None` で避ける方法を README に追記。
# Changelog

## 1.0.0
- First release.

## 1.0.1
- Fix: .nb is opened by Mathematica by default; MathTeX offers .nb only as an option (separate notebook type).

## 1.0.2
- The kernel's working directory is set to the notebook's folder (relative file paths work).

## 1.0.3
- Setting timingLog: append each cell's run time (ms) to a file (for benchmarking).

## 1.1.0
- Open a notebook -> the kernel starts at once and warms up graphics export (first Plot used to take ~40 s). Setting prewarm.

## 1.2.0
- 3D graphics are shown as interactive WebGL meshes (drag to rotate, wheel to zoom, double-click to reset).
- Manipulate / Animate / ListAnimate are real: one slider per control (and play/stop for Animate); moving a slider re-evaluates in the kernel.

