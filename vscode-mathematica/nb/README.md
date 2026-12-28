# Mathematica (.nb) - ライセンス不要

VS Code で、Mathematica のノートブック (`.nb`) を開いて、実行します。**Mathematica のライセンスは要りません。** 計算は、無料の「ProTeX カーネル」(Python + SymPy + NumPy + matplotlib) が行います。

## 準備 (最初の 1 回)

1. **Python 3** を入れる (https://www.python.org/downloads/)。
2. 拡張を入れて、ノートブックを開いて、セルを実行する。ライブラリが足りないときは、案内が出るので「ライブラリをインストール」を押す。
   (コマンドパレットの「Mathematica: ProTeX カーネルの準備」でも、同じことができます。手で入れるなら、次のとおり。)

```
pip install sympy numpy mpmath matplotlib scipy scikit-image imageio imageio-ffmpeg
```

## できること

- 式の計算、`Integrate`・`D`・`Limit`・`Series`・`Sum`、`Solve`、`DSolve`・`NDSolve`、行列、`Around` (不確かさつきの値)、パターン照合 (`/.`・`Cases`・関数定義の条件)、連想配列。
- 図: `Plot`・`ListPlot`・`Plot3D`・`ContourPlot3D`・`ParametricPlot3D`・`Graphics`・`Show`・`GraphicsRow`・`Histogram` ほか。`Export` で png / pdf / svg / gif / mp4。フォントは `BaseStyle -> {FontFamily -> "Times New Roman"}` で指定できます (既定も Times New Roman)。
- **3D の図は、マウスで回せます** (ドラッグ)。クリックしてからホイール、または Ctrl+ホイールで拡大縮小、ダブルクリックで元に戻ります。軸の目盛りの数字と軸名も出ます。
- `Manipulate`・`Animate`・`ListAnimate` は、スライダーと再生ボタンで動きます (つまみを動かすたびに、カーネルで計算し直します)。`Locator` (点のドラッグ)・チェックボックス・選択肢も使えます。
- `.nb` の読み込みでは、Input・Output・Text・Title・Section などのセルを読み、保存では、ふつうの `.nb` を書きます。

## 使えないもの

Mathematica の関数のすべてではありません (一部です)。`Dataset`、本物の `Dynamic` 連動などは使えません。

## コマンドと設定

- コマンド: `Mathematica: 新しいノートブック`、`Mathematica: カーネルを再起動する`、`Mathematica: ProTeX カーネルの準備`
- 設定: `mathematica.pythonPath` (Python の場所。空なら自動で探す)

式を TeX の数式の書き方で打てる上位互換は、**Mathematica α (.nba)** です。
