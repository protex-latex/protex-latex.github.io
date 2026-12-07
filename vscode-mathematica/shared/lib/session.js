// Wolfram カーネルとの会話 (wolframscript で wlserver.wls を動かし、標準入出力でやり取りする)
const { spawn } = require('child_process');
const fs = require('fs');
const path = require('path');

function findWolframScript(configured) {
  if (configured && fs.existsSync(configured)) return configured;
  const cands = [];
  if (process.platform === 'win32') {
    cands.push('C:\\Program Files\\Wolfram Research\\WolframScript\\wolframscript.exe');
    const w = 'C:\\Program Files\\Wolfram Research\\Wolfram';
    try { for (const v of fs.readdirSync(w)) cands.push(path.join(w, v, 'wolframscript.exe')); } catch (e) { /* なし */ }
  } else if (process.platform === 'darwin') {
    cands.push('/usr/local/bin/wolframscript', '/Applications/Wolfram.app/Contents/MacOS/wolframscript', '/Applications/Mathematica.app/Contents/MacOS/wolframscript');
  } else {
    cands.push('/usr/local/bin/wolframscript', '/usr/bin/wolframscript');
  }
  for (const c of cands) if (fs.existsSync(c)) return c;
  return 'wolframscript';
}

// ライセンスなしで動く ProTeX カーネル (Python) を探す。SymPy・NumPy・matplotlib が入っている Python が要る
function findPython(configured) {
  const { spawnSync } = require('child_process');
  const cands = [];
  if (configured) cands.push([configured, []]);
  if (process.platform === 'win32') {
    cands.push(['py', ['-3']], ['python', []]);
    const base = process.env.LOCALAPPDATA ? path.join(process.env.LOCALAPPDATA, 'Programs', 'Python') : null;
    try { if (base) for (const v of fs.readdirSync(base).sort().reverse()) cands.push([path.join(base, v, 'python.exe'), []]); } catch (e) { /* なし */ }
  } else cands.push(['python3', []], ['python', []]);
  for (const [exe, pre] of cands) {
    try {
      const r = spawnSync(exe, pre.concat(['-c', 'import sympy, numpy, matplotlib']), { timeout: 30000 });
      if (r.status === 0) return { exe, pre };
    } catch (e) { /* 次へ */ }
  }
  return null;
}

class Session {
  constructor(serverScript, wolframscript, prewarm, engine, pythonPath) {
    this.prewarm = prewarm !== false;
    this.serverScript = serverScript;
    this.exe = findWolframScript(wolframscript);
    const haveWolfram = this.exe !== 'wolframscript' || (() => { try { return require('child_process').spawnSync(this.exe, ['-version'], { timeout: 10000 }).status === 0; } catch (e) { return false; } })();
    this.engine = engine === 'wolfram' || engine === 'python' ? engine : (haveWolfram ? 'wolfram' : 'python');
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
      if (this.engine === 'python') {
        const py = findPython(this.pythonPath);
        if (!py) { this.ready = null; reject(new Error('ProTeX カーネルには、SymPy・NumPy・matplotlib の入った Python が必要です。  pip install sympy numpy mpmath matplotlib scikit-image  を実行してください')); return; }
        const kernel = path.join(path.dirname(this.serverScript), 'pxkernel', 'kernel.py');
        this.proc = spawn(py.exe, py.pre.concat(['-u', kernel]), { env: Object.assign({}, process.env, { PYTHONIOENCODING: 'utf-8', PYTHONUTF8: '1' }) });
        this.proc.on('error', (e) => { this.ready = null; this.proc = null; if (!resolved) reject(new Error('Python を起動できません: ' + e.message)); });
      } else {
      this.proc = spawn(this.exe, ['-file', this.serverScript].concat(this.prewarm ? [] : ['nowarm']));
      this.proc.on('error', (e) => { this.ready = null; this.proc = null; if (!resolved) reject(new Error('wolframscript を起動できません: ' + this.exe + ' (' + e.message + ')')); });
      }
      this.proc.stdout.on('data', (d) => this._onData(d.toString('utf8'), () => { if (!resolved) { resolved = true; resolve(); } }));
      this.proc.stderr.on('data', (d) => { if (this.current) this.current.items.push({ kind: 'stderr', data: d.toString('utf8') }); });
      this.proc.on('exit', () => {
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
module.exports = { Session, findWolframScript };
