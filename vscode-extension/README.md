# ProTeX (VS Code 拡張)

ProTeX の文書を、VS Code から組版・確認するための拡張です。

## できること
| コマンド | 内容 | 既定のキー |
|---|---|---|
| ProTeX: 組版する | 設定のエンジンで組版 (LuaLaTeX は直接、他は前処理つき)。かかった秒数・エラー・警告を表示し、Problems に出す | `Ctrl+Alt+P` |
| ProTeX: エンジンを選んで組版する | lualatex / uplatex / xelatex / pdflatex / platex から選ぶ | |
| ProTeX: PDF を開く | 組版した PDF を開く | |
| ProTeX: 半コメント文の PDF を開く | `<名前>-half.pdf` (式・代入した形・値) を開く | `Ctrl+Alt+H` |
| ProTeX: パッケージを texmf に入れる | `.sty` 一式を `TEXMFHOME` に入れる (導入の手順を 1 回で) | |
| ProTeX: 文書のフォルダの古い protex.sty を調べる | 古い `.sty` が新しいものを隠していないか確認し、名前を変える | |
| ProTeX: 数値の定義を Excel に書き出す | 半コメント文の数値定義を `.xlsx` にして `\data{}` に置き換える (Windows + Excel) | |

スニペット (`.tex` で入力): `ptpre` 前文、`pthalf` 半コメント文、`ptdef` 定義、`ptval` 値±不確かさ、`pttl` `pttlv` `ptpt` `ptps` 本文への値、`ptdata` Excel、`ptcalcu`、`ptfit`、`ptgp` 作図。

## 必要なもの
TeX Live または MiKTeX (LuaLaTeX)。LuaLaTeX 以外で組むときは Windows と `texlua`、upLaTeX では Ghostscript も使います。

## 設定
- `protex.engine`: 既定のエンジン (`lualatex`)
- `protex.nonLuaMode`: LuaLaTeX 以外のとき、`bridge` (そのエンジンに `-shell-escape` で直接組版させる。既定) か `script` (`protex_build.ps1`)
- `protex.passes`: 組版の回数 (2)
- `protex.openPdfAfterBuild`: 組版したあと PDF を開く
- `protex.scriptsPath`: スクリプトのフォルダ (空なら拡張の同梱のもの)

## 注意
- LaTeX Workshop は `Ctrl+Alt+B` で組版します。この拡張のキーは `Ctrl+Alt+P` で、重ならないようにしています。変えたいときは、キーボード ショートカットで `protex.build` を探してください。
- 組版は、保存してから実行します。
- ライセンスは MIT です。