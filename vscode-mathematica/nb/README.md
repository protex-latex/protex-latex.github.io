# Mathematica (.nb)

VS Code で、Mathematica のノートブック (`.nb`) を開いて、実行します。

- 実行には、Wolfram カーネルが要ります (Mathematica か、無料の Wolfram Engine。`wolframscript` が動く状態)。
- セルを実行すると、結果が出ます。`Plot`・`Plot3D` などの図は画像、`Animate[...]`・`Manipulate[...]`・`ListAnimate[...]` は、アニメーション (GIF) で出ます。
- 3D の図は静止画です (回して見る機能はありません)。`Manipulate` のスライダーは、動かせません (動画にします)。
- `.nb` の読み込みでは、Input・Output・Text・Title・Section などのセルを読み、保存では、ふつうの `.nb` を書きます。
- コマンド：`Mathematica: 新しいノートブック`、`Mathematica: カーネルを再起動する`。
- 設定：`mathematica.wolframscriptPath` (wolframscript の場所)。

式を TeX の数式の書き方で打てる上位互換は、**Mathematica α (.nba)** です。