// ユーザーの Mathematica ノートブック (.nb) を、拡張と同じ読み込みと、実カーネルで、順に実行して、異常 (メッセージ・失敗) と、保存済みの出力との違いを調べる
const fs = require('fs');
const path = require('path');
const { Session } = require('../shared/lib/session.js');
const { parseNb } = require('../shared/lib/wlnb.js');
const files = process.argv.slice(2);
const norm = (s) => s.replace(/\s+/g, '').replace(/`+[0-9.]*/g, '').replace(/π/g, 'Pi').replace(/ⅇ|ℯ/g, 'E').replace(/ⅈ|ⅉ/g, 'I').replace(/\\\[[A-Za-z]+\]/g, '').replace(/\*/g, '').replace(/\.0+(?=\D|$)/g, '').replace(/[\[\]\(\){}]/g, '').replace(/(^|[^A-Za-z])e($|[^A-Za-z])/g, '$1E$2');
(async () => {
  for (const f of files) {
    const src = fs.readFileSync(f, 'utf8');
    let cells;
    try { cells = parseNb(src); } catch (e) { console.log('PARSEFAIL', path.basename(f), e.message); continue; }
    const codes = cells.filter((c) => c.kind === 'code');
    const s = new Session(path.join(__dirname, '..', 'shared', 'wlserver.wls'));
    let msgs = 0, fails = 0, imgs = 0, texts = 0, same = 0, diff = 0, skipped = 0;
    const diffs = [], msgl = [];
    const t0 = Date.now();
    await s.run('SetDirectory[' + JSON.stringify(path.dirname(f).replace(/\\/g, '/')) + '];');
    for (const c of codes) {
      if (!c.value.trim()) continue;
      let items;
      try { items = await Promise.race([s.run(c.value), new Promise((_, rej) => setTimeout(() => rej(new Error('timeout 180s')), 180000))]); }
      catch (e) { fails++; msgl.push('FAIL: ' + c.value.slice(0, 50).replace(/\n/g, ' ') + ' :: ' + e.message); await s.restart().catch(() => {}); continue; }
      for (const it of items) {
        if (it.kind === 'png' || it.kind === 'gif') imgs++;
        if ((it.kind === 'stdout' || it.kind === 'stderr') && /::/.test(it.data)) { msgs++; if (msgl.length < 12) msgl.push('MSG: ' + it.data.slice(0, 110) + '   <= ' + c.value.slice(0, 40).replace(/\n/g, ' ')); }
      }
      const out = items.find((i) => i.kind === 'text');
      const stored = c.outputs.find((o) => o.style === 'Output');
      if (out && stored) {
        texts++;
        if (stored.text.length > 300 || /Graphics|Image|Manipulate|Dynamic/.test(stored.text + c.value)) skipped++;
        else if (norm(out.data) === norm(stored.text)) same++;
        else { diff++; if (diffs.length < 8) diffs.push(c.value.slice(0, 50).replace(/\n/g, ' ') + '  | 新 ' + out.data.slice(0, 50) + ' | 保存 ' + stored.text.slice(0, 50)); }
      }
    }
    s.stop();
    console.log(`== ${path.basename(f)}: 入力セル ${codes.length} / 画像 ${imgs} / メッセージ ${msgs} / 失敗 ${fails} / 文字出力 ${texts} (一致 ${same}, 違い ${diff}, 比較省略 ${skipped}) / ${((Date.now() - t0) / 1000).toFixed(0)}s`);
    msgl.forEach((m) => console.log('   ' + m));
    diffs.forEach((m) => console.log('   差: ' + m));
  }
  process.exit(0);
})();