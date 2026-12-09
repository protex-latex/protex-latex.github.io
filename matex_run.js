// matex_run.js : MaTeX (.mtexs) をコマンドラインで実行する。VS Code を開かなくても、図 (Export) を PDF などで書き出せる。
//   node matex_run.js 図.mtexs            空行で区切った段落を、上から順に実行する。結果は標準出力に出す
//   node matex_run.js 図.mtexs --png 出力フォルダ   途中の図 (PNG) もフォルダに保存する
// 計算エンジンは、VS Code に入れた MaTeX の拡張 (protex.matex-protex-*) のものを使う。別の場所なら、環境変数 MATEX_DIR に拡張のフォルダを指定する。
// ファイルの中の Export["fig.pdf", Plot[...]] は、.mtexs のあるフォルダに書き出される。外部の Mathematica は要らない。
'use strict';
const fs = require('fs');
const path = require('path');
const os = require('os');

function findExt() {
  const cands = [];
  if (process.env.MATEX_DIR) cands.push(process.env.MATEX_DIR);
  const extRoot = path.join(os.homedir(), '.vscode', 'extensions');
  try {
    for (const d of fs.readdirSync(extRoot).filter((n) => /^protex\.matex-protex-/.test(n)).sort().reverse()) cands.push(path.join(extRoot, d));
  } catch (e) { /* なし */ }
  cands.push(path.join(__dirname, '..', 'vscode-matx', 'alpha'), path.join(__dirname, '..', '公開用', 'protex', 'vscode-matx', 'alpha'));
  for (const c of cands) if (fs.existsSync(path.join(c, 'lib', 'session.js')) && fs.existsSync(path.join(c, 'server', 'pxkernel', 'kernel.py'))) return c;
  return null;
}

(async () => {
  const args = process.argv.slice(2);
  const file = args.find((a) => !a.startsWith('--') && a !== args[args.indexOf('--png') + 1]);
  const pi = args.indexOf('--png');
  const pngDir = pi >= 0 ? args[pi + 1] : null;
  if (!file) { console.error('使い方: node matex_run.js 図.mtexs [--png 出力フォルダ]'); process.exit(2); }
  const ext = findExt();
  if (!ext) { console.error('MaTeX の拡張 (protex.matex-protex) が見つかりません。VS Code に入れるか、環境変数 MATEX_DIR を指定してください'); process.exit(2); }
  const { Session } = require(path.join(ext, 'lib', 'session.js'));
  const { translate } = require(path.join(ext, 'lib', 'tex2wl.js'));
  const src = fs.readFileSync(file, 'utf8').replace(/^﻿/, '');
  const blocks = src.split(/\r?\n\s*\r?\n/).map((s) => s.trim()).filter((s) => s && !/^\(\*[\s\S]*\*\)$/.test(s));
  const s = new Session(path.join(ext, 'server', 'kernel'));
  const dir = path.dirname(path.resolve(file)).replace(/\\/g, '/');
  const functions = new Set();
  if (pngDir) fs.mkdirSync(pngDir, { recursive: true });
  await s.run('SetDirectory[' + JSON.stringify(dir) + '];');
  let bad = 0, n = 0;
  for (const b of blocks) {
    n++;
    let code = b;
    try { code = translate(b, functions); } catch (e) { console.log(n + ' 変換エラー: ' + e.message); bad++; continue; }
    const t = Date.now();
    let items;
    try { items = await s.run(code); } catch (e) { console.log(n + ' 失敗: ' + e.message); bad++; continue; }
    const out = [];
    for (const it of items) {
      if (it.kind === 'png' && pngDir) { const f = path.join(pngDir, 'p' + n + '_' + out.length + '.png'); fs.writeFileSync(f, Buffer.from(it.data, 'base64')); out.push('png→' + f); }
      else if (it.kind === 'text' || it.kind === 'stdout' || it.kind === 'stderr') {
        out.push(it.data.replace(/\s+/g, ' ').slice(0, 160));
        if (/::/.test(it.data)) bad++;
      } else out.push(it.kind);
    }
    console.log(n + ' (' + ((Date.now() - t) / 1000).toFixed(1) + 's) ' + out.join(' | '));
  }
  s.stop();
  console.log(bad ? '=== ' + bad + ' 件の問題' : '=== 完了');
  process.exit(bad ? 1 : 0);
})();
