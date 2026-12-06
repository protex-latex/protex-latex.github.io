# Mathematica α (.nba)

Mathematica の上位互換のノートブック (`.nba`)。**式を TeX の数式の書き方で打てます**。Wolfram カーネルで実行するので、`Plot`・`Plot3D`・`Animate`・`Manipulate` など Mathematica の機能がそのまま使えます。ふつうの `.nb` も開けます (「エディターを選ぶ」から Mathematica α を選びます)。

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

- TeX の書き方：`\int` `\sum` `\prod` `\lim` `\frac{d}{dx}` `\partial_x` `\frac` `\sqrt` `\pi` `\infty` `\sin` など。関数は `\mathrm{plot}(式, x, 0, 2\pi)` のように、ProTeX の `mathematica` 環境と同じ書き方です (小文字の名前は、Wolfram 言語の名前に直します)。
- 実行には、Wolfram カーネルが要ります (Mathematica か Wolfram Engine)。
- 図は画像、`Animate`・`Manipulate`・`ListAnimate` は動画 (GIF) で出ます。3D は静止画です。
- 設定：`mathematicaAlpha.showTranslation` を入れると、変換した Wolfram 言語のコードも出力します。