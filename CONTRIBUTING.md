# 開発への参加

不具合・要望は、サイトの「意見・要望」(写真つきで送れます) か、GitHub の Issue からお願いします。

## 変更するとき
1. ブランチを作る: `git switch -c fix-xxxx`
2. `src/` のソースを直し、`src/build_sty.ps1` で `protex.sty` を作り直す (Windows)
3. `examples/demo.tex` が、エラー 0 件で組版できることを確認する
4. `CHANGELOG.md` と `doc/commands-ja.tex` を更新し、`tools/update_site.ps1` でサイトの PDF を更新する
5. コミット (1 つのコミットに 1 つの変更) して、プルリクエスト

## 注意
- 個人情報・提出前のレポート・大学のテキストの内容は、リポジトリに入れない。
- 「Mathematica・Python・Fortran とは無関係」の文を、README から消さない。