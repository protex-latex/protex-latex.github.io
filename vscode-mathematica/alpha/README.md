# Mathematica α (.nba) - ライセンス不要

Mathematica の上位互換のノートブック (`.nba`)。**式を TeX の数式の書き方で打てます**。**Mathematica のライセンスは要りません**: 計算は、無料の「ProTeX カーネル」(Python + SymPy + NumPy + matplotlib) が行います。Wolfram 言語の書き方も混ぜられ、ふつうの `.nb` も開けます (「エディターを選ぶ」から Mathematica α を選びます)。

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
2. 拡張を入れて、ノートブックを開いて、セルを実行する。ライブラリが足りないときは、案内が出るので「ライブラリをインストール」を押す (コマンドパレットの「Mathematica α: ProTeX カーネルの準備」でも同じ)。手で入れるなら、次のとおり。

```
pip install sympy numpy mpmath matplotlib scipy scikit-image imageio imageio-ffmpeg
```

## できること

- TeX の書き方: `\int` `\sum` `\prod` `\lim` `\frac{d}{dx}` `\partial_x` `\frac` `\sqrt` `\pi` `\infty` `\sin` など。関数は `\mathrm{plot}(式, x, 0, 2\pi)` のように、ProTeX の `mathematica` 環境と同じ書き方です (小文字の名前は、Wolfram 言語の名前に直します)。
- 式の計算・微積分・方程式・微分方程式・行列・`Around` (不確かさつきの値)・パターン照合。
- 図: `Plot`・`Plot3D`・`ContourPlot3D`・`Graphics` ほか。3D は **マウスで回せます** (ドラッグ。クリックしてからホイール、または Ctrl+ホイールで拡大縮小)。軸の目盛りの数字と軸名も出ます。
- `Manipulate`・`Animate` は、スライダーと再生ボタンで動きます。`Locator`・チェックボックスも使えます。
- 設定: `mathematicaAlpha.showTranslation` を入れると、変換した Wolfram 言語のコードも出力します。`mathematicaAlpha.pythonPath` は、Python の場所です (空なら自動で探す)。

## 使えないもの

Mathematica の関数のすべてではありません (一部です)。
