// ProTeX カーネル (Python) との会話。ライセンスは要らない: SymPy・NumPy・matplotlib などの、無料のライブラリだけを使う。
//   起動: python kernel.py   標準入力: RUN:<base64 のコード> / FRAME:<base64 の JSON>   標準出力: <<PX:種類:base64>> / <<PXREADY>> / <<PXEND>>
const { spawn, spawnSync } = require('child_process');
const fs = require('fs');
const path = require('path');

const REQUIRED = 'sympy, numpy, mpmath, matplotlib, scipy, scikit-image, imageio, imageio-ffmpeg';
const PIP_PACKAGES = 'sympy numpy mpmath matplotlib scipy scikit-image imageio imageio-ffmpeg';

// 必要なライブラリの入った Python を探す
function findPython(configured) {
  const cands = [];
  if (configured) cands.push([configured, []]);
  if (process.platform === 'win32') {
    cands.push(['py', ['-3']], ['python', []]);
    const base = process.env.LOCALAPPDATA ? path.join(process.env.LOCALAPPDATA, 'Programs', 'Python') : null;
    try { if (base) for (const v of fs.readdirSync(base).sort().reverse()) cands.push([path.join(base, v, 'python.exe'), []]); } catch (e) { /* なし */ }
  } else cands.push(['python3', []], ['python', []]);
  let anyPython = null;
  for (const [exe, pre] of cands) {
    try {
      const r = spawnSync(exe, pre.concat(['-c', 'import sympy, numpy, matplotlib, scipy']), { timeout: 30000 });
      if (r.status === 0) return { exe, pre, ok: true };
      if (r.error == null && !anyPython) anyPython = { exe, pre, ok: false };
    } catch (e) { /* 次へ */ }
  }
  return anyPython;
}

class Session {
  constructor(serverScript, pythonPath) {
    this.serverScript = serverScript;      // 使わない (呼び出し側の互換のため)。カーネルは、この隣の pxkernel/kernel.py
    this.pythonPath = pythonPath || '';
    this.proc = null;
    this.buf = '';
    this.queue = [];
    this.current = null;
    this.ready = null;
  }
  start() {
    if (this.ready) return this.ready;
    this.ready = new Promise((resolve, reject) => {
      let resolved = false;
      const py = findPython(this.pythonPath);
      if (!py) { this.ready = null; const e = new Error('Python が見つかりません。 https://www.python.org/ から Python 3 をインストールしてください'); e.code = 'NO_PYTHON'; reject(e); return; }
      if (!py.ok) { this.ready = null; const e = new Error('ProTeX カーネルに必要な Python のライブラリが足りません。 pip install ' + PIP_PACKAGES + '  を実行してください (コマンドパレットの「ProTeX カーネルの準備」でもできます)'); e.code = 'NO_LIBS'; reject(e); return; }
      const kernel = path.join(path.dirname(this.serverScript), 'pxkernel', 'kernel.py');
      const proc = spawn(py.exe, py.pre.concat(['-u', kernel]), { env: Object.assign({}, process.env, { PYTHONIOENCODING: 'utf-8', PYTHONUTF8: '1' }) });
      this.proc = proc;
      proc.on('error', (e) => { if (this.proc !== proc) return; this.ready = null; this.proc = null; if (!resolved) reject(new Error('Python を起動できません: ' + e.message)); });
      proc.stdout.on('data', (d) => this.proc === proc && this._onData(d.toString('utf8'), () => { if (!resolved) { resolved = true; resolve(); } }));
      proc.stderr.on('data', (d) => { if (this.proc === proc && this.current) this.current.items.push({ kind: 'stderr', data: d.toString('utf8') }); });
      proc.on('exit', () => {
        if (this.proc !== proc) return;       // 古いカーネルの終了の知らせで、新しいカーネルを巻き込まない
        const cur = this.current;
        this.proc = null; this.ready = null; this.buf = '';
        if (cur) { cur.reject(new Error('カーネルが終了しました')); this.current = null; }
        if (!resolved) reject(new Error('カーネルが起動前に終了しました'));
        for (const q of this.queue.splice(0)) q.reject(new Error('カーネルが終了しました'));
      });
    });
    return this.ready;
  }
  _onData(s, onReady) {
    this.buf += s;
    let i;
    while ((i = this.buf.indexOf('\n')) >= 0) {
      const line = this.buf.slice(0, i).replace(/\r$/, '');
      this.buf = this.buf.slice(i + 1);
      if (line === '<<PXREADY>>') { onReady(); continue; }
      if (!this.current) continue;
      if (line === '<<PXEND>>') {
        const cur = this.current; this.current = null;
        cur.resolve(cur.items);
        this._next();
        continue;
      }
      const m = /^<<PX:(\w+):([A-Za-z0-9+/=]*)>>$/.exec(line);
      if (m) this.current.items.push({ kind: m[1], data: Buffer.from(m[2], 'base64').toString('utf8') });
      else if (line.length) this.current.items.push({ kind: 'stdout', data: line });
    }
  }
  _next() {
    if (this.current || !this.queue.length || !this.proc) return;
    this.current = this.queue.shift();
    this.proc.stdin.write((this.current.frame ? 'FRAME:' : 'RUN:') + Buffer.from(this.current.code, 'utf8').toString('base64') + '\n');
  }
  // Manipulate・Animate の 1 コマ: { id, values }
  async runFrame(id, values) {
    await this.start();
    return new Promise((resolve, reject) => {
      this.queue.push({ code: JSON.stringify({ id, values }), frame: true, resolve, reject, items: [] });
      this._next();
    });
  }
  async run(code) {
    await this.start();
    return new Promise((resolve, reject) => {
      this.queue.push({ code, resolve, reject, items: [] });
      this._next();
    });
  }
  restart() { this.stop(); return this.start(); }
  stop() {
    if (this.proc) { try { this.proc.stdin.write('QUIT\n'); } catch (e) { /* 閉じている */ } try { this.proc.kill(); } catch (e) { /* なし */ } }
    this.proc = null; this.ready = null; this.buf = '';
  }
}
module.exports = { Session, findPython, PIP_PACKAGES, REQUIRED };
