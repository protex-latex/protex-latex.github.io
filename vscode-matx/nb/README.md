# mthmtc (.mthmtc) - ライセンス不要

VS Code で、Wolfram 言語に似た書き方で、式の計算・グラフ・3D・アニメーションを動かします。ノートブックの拡張子は **`.mthmtc`** です (他のソフトの `.nb` も、「エディターを選ぶ」から開けます)。**有料のライセンスは要りません。** 計算は、無料の計算エンジン (Python + SymPy + NumPy + matplotlib) が行います。

式を **TeX の数式の書き方で打てる**版は、**MaTeX (.matex)** です。

## 準備 (最初の 1 回)

1. **Python 3** を入れる (https://www.python.org/downloads/)。
2. 拡張を入れて、ノートブックを開いて、セルを実行する。ライブラリが足りないときは、案内が出るので「ライブラリをインストール」を押す。
   (コマンドパレットの「mthmtc: 計算エンジンの準備」でも、同じことができます。手で入れるなら、次のとおり。)

```
pip install sympy numpy mpmath matplotlib scipy scikit-image imageio imageio-ffmpeg
```

## 使い方

- **ノートブック**: `.mthmtc` を開いて、セルを実行します (Shift+Enter)。新しいノートブックは、コマンド「mthmtc: 新しいノートブック」。
- **ふつうのファイル** (拡張子 `.mthmtcs`、または右下の言語モードを「**mthmtc**」にする): 空行で区切って、段落に分けて書きます。
  - **Ctrl+Enter**: カーソルのある段落 (選択範囲があれば、その範囲) を実行。
  - **Shift+Enter**: 実行して、次の段落へ進む。
  - **Ctrl+Shift+Enter**: すべての段落を、上から順に実行 (前の段落の定義が、次の段落で使える)。
  - 結果は、各段落の行の右に 1 行で出ます。図・3D・Manipulate・長い結果は、横の出力パネルに出ます。エディター右上の再生ボタンでも実行できます。

## できること

- 式の計算、`Integrate`・`D`・`Limit`・`Series`・`Sum`、`Solve`、`DSolve`・`NDSolve`、行列、`Around` (不確かさつきの値)、パターン照合 (`/.`・`Cases`・関数定義の条件)、連想配列。
- 図: `Plot`・`ListPlot`・`Plot3D`・`ContourPlot3D`・`ParametricPlot3D`・`Graphics`・`Show`・`GraphicsRow`・`Histogram` ほか。`Export` で png / pdf / svg / gif / mp4。フォントは `BaseStyle -> {FontFamily -> "Times New Roman"}` で指定できます (既定も Times New Roman)。
- **3D の図は、マウスで回せます** (ドラッグ)。クリックしてからホイール、または Ctrl+ホイールで拡大縮小、ダブルクリックで元に戻ります。軸の目盛りの数字と軸名も出ます。
- `Manipulate`・`Animate`・`ListAnimate` は、スライダーと再生ボタンで動きます。`Locator` (点のドラッグ)・チェックボックス・選択肢も使えます。
- `.nb` の読み込みでは、Input・Output・Text・Title・Section などのセルを読み、保存では、ふつうの `.nb` を書きます。

## 使えないもの

Wolfram 言語の関数のすべてではありません (一部です)。`Dataset`、本物の `Dynamic` 連動などは使えません。

## コマンドと設定

- コマンド: `mthmtc: 新しいノートブック`、`mthmtc: カーネルを再起動する`、`mthmtc: 計算エンジンの準備`、`mthmtc: カーソルのある段落を実行する` (Ctrl+Enter)、`mthmtc: 段落を実行して、次の段落へ進む` (Shift+Enter)、`mthmtc: すべての段落を、上から順に実行する` (Ctrl+Shift+Enter)
- 設定: `mthmtc.pythonPath` (Python の場所。空なら自動で探す)
