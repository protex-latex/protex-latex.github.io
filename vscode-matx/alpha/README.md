# MathTeX (.mtex) - ライセンス不要

**式を TeX の数式の書き方で打てる**ノートブック (拡張子 **`.mtex`**。旧名の `.nba` も開けます) です。**有料のライセンスは要りません**: 計算は、無料の計算エンジン (Python + SymPy + NumPy + matplotlib) が行います。Wolfram 言語の書き方も混ぜられ、他のソフトの `.nb` も、「エディターを選ぶ」から開けます。

Wolfram 言語の書き方で打つ版は、**MaTX (.matx)** です。

```
\int_{0}^{1} x^2 \, dx
\frac{d}{dx} x^3
\lim_{x \to 0} \frac{\sin(x)}{x}
\sum_{k=1}^{10} k^2
\mathrm{plot3d}(\sin(x y), x, 0, 3, y, 0, 3)
\mathrm{animate}(\mathrm{plot}(\sin(x - t), x, 0, 6), t, 0, 6)
f(x) = x^2 + 1
\begin{pmatrix} 1 & 2 \\ 3 & 4 \end{pmatrix}
Plot[Sin[x], {x, 0, 2 Pi}]      (* Wolfram 言語の書き方も、そのまま混ぜて書ける *)
```

## 準備 (最初の 1 回)

1. **Python 3** を入れる (https://www.python.org/downloads/)。
2. 拡張を入れて、ノートブックを開いて、セルを実行する。ライブラリが足りないときは、案内が出るので「ライブラリをインストール」を押す (コマンドパレットの「MathTeX: 計算エンジンの準備」でも同じ)。手で入れるなら、次のとおり。

```
pip install sympy numpy mpmath matplotlib scipy scikit-image imageio imageio-ffmpeg
```

## 使い方

- **ノートブック**: `.mtex` を開いて、セルを実行します (Shift+Enter)。
- **ふつうのファイル** (拡張子 `.mtexs`、または右下の言語モードを「**MathTeX**」にする): 空行で区切って、段落に分けて書きます。
  - **Ctrl+Enter**: カーソルのある段落 (選択範囲があれば、その範囲) を実行。
  - **Shift+Enter**: 実行して、次の段落へ進む。
  - **Ctrl+Shift+Enter**: すべての段落を、上から順に実行 (前の段落の定義が、次の段落で使える)。
  - 結果は、各段落の行の右に 1 行で出ます。図・3D・Manipulate・長い結果は、横の出力パネルに出ます。

## できること

- TeX の書き方: `\int` `\sum` `\prod` `\lim` `\frac{d}{dx}` `\partial_x` `\frac` `\sqrt` `\pi` `\infty` `\sin` など。関数は `\mathrm{plot}(式, x, 0, 2\pi)` のように、ProTeX の `mathematica` 環境と同じ書き方です (小文字の名前は、Wolfram 言語の名前に直します)。
- 式の計算・微積分・方程式・微分方程式・行列・`Around` (不確かさつきの値)・パターン照合。
- 図: `Plot`・`Plot3D`・`ContourPlot3D`・`Graphics` ほか。3D は **マウスで回せます** (ドラッグ。クリックしてからホイール、または Ctrl+ホイールで拡大縮小)。軸の目盛りの数字と軸名も出ます。
- `Manipulate`・`Animate` は、スライダーと再生ボタンで動きます。`Locator`・チェックボックスも使えます。

## コマンドと設定

- コマンド: `MathTeX: 新しいノートブック`、`MathTeX: カーネルを再起動する`、`MathTeX: 計算エンジンの準備`、`MathTeX: カーソルのある段落を実行する` (Ctrl+Enter)、`MathTeX: 段落を実行して、次の段落へ進む` (Shift+Enter)、`MathTeX: すべての段落を、上から順に実行する` (Ctrl+Shift+Enter)
- 設定: `mathtex.showTranslation` (TeX から変換した Wolfram 言語のコードも出力する)、`mathtex.pythonPath` (Python の場所。空なら自動で探す)

## 使えないもの

Wolfram 言語の関数のすべてではありません (一部です)。
