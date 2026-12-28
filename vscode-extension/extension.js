'use strict';
// ProTeX VS Code 拡張: 組版 (LuaLaTeX / 前処理つきの他の TeX)、PDF を開く、診断、パッケージの導入
const vscode = require('vscode');
const cp = require('child_process');
const fs = require('fs');
const os = require('os');
const path = require('path');

let out, diag, status;

// ---------- 小さな道具 ----------
function cfg() { return vscode.workspace.getConfiguration('protex'); }

function scriptsDir(context) {
  const user = (cfg().get('scriptsPath') || '').trim();
  if (user) return user;
  return path.join(context.extensionPath, 'resources');
}

function activeTex() {
  const ed = vscode.window.activeTextEditor;
  if (!ed || !/\.tex$/i.test(ed.document.fileName)) {
    vscode.window.showWarningMessage('ProTeX: .tex ファイルを開いてから実行してください。');
    return null;
  }
  return ed.document;
}

function run(cmd, args, cwd, extraEnv) {
  return new Promise((resolve) => {
    out.appendLine('> ' + [cmd].concat(args).join(' '));
    const p = cp.spawn(cmd, args, { cwd, shell: false, env: Object.assign({}, process.env, extraEnv || {}) });
    p.stdout.on('data', (d) => out.append(d.toString()));
    p.stderr.on('data', (d) => out.append(d.toString()));
    p.on('error', (e) => { out.appendLine('実行できません: ' + e.message); resolve(-1); });
    p.on('close', (code) => resolve(code));
  });
}

// ---------- ログの解析 (単体で試せるように export する) ----------
function parseLog(text, file) {
  const items = [];
  const lines = text.split(/\r?\n/);
  for (let i = 0; i < lines.length; i++) {
    const ln = lines[i];
    let m = ln.match(/^(.+?):(\d+): (.*)$/);                       // -file-line-error
    if (m && /\.tex$/i.test(m[1])) { items.push({ line: parseInt(m[2], 10), msg: m[3], sev: 'error' }); continue; }
    m = ln.match(/^! (.*)$/);
    if (m) {
      let line = 1;
      for (let j = i + 1; j < Math.min(i + 12, lines.length); j++) {
        const q = lines[j].match(/^l\.(\d+)/);
        if (q) { line = parseInt(q[1], 10); break; }
      }
      items.push({ line, msg: m[1], sev: 'error' });
      continue;
    }
    m = ln.match(/^protex warning: (.*)$/);
    if (m) {
      let msg = m[1];
      let k = i + 1;
      while (k < lines.length && lines[k] && !/^(protex warning|LaTeX|Package|Overfull|Underfull|\(|\[)/.test(lines[k]) && msg.length < 300) { msg += lines[k]; k++; }
      items.push({ line: 1, msg: 'ProTeX: ' + msg, sev: 'warning' });
      continue;
    }
    m = ln.match(/^LaTeX Warning: (.*) on input line (\d+)\./);
    if (m) items.push({ line: parseInt(m[2], 10), msg: m[1], sev: 'warning' });
  }
  return items;
}

function showDiagnostics(doc, items) {
  const list = items.map((it) => {
    const l = Math.max(0, Math.min(it.line - 1, doc.lineCount - 1));
    const r = doc.lineAt(l).range;
    return new vscode.Diagnostic(r, it.msg, it.sev === 'error' ? vscode.DiagnosticSeverity.Error : vscode.DiagnosticSeverity.Warning);
  });
  diag.set(doc.uri, list);
}

// ---------- 組版 ----------
async function build(context, engineOverride) {
  const doc = activeTex();
  if (!doc) return;
  await doc.save();
  const engine = engineOverride || cfg().get('engine') || 'lualatex';
  const passes = cfg().get('passes') || 2;
  const dir = path.dirname(doc.fileName);
  const name = path.basename(doc.fileName, '.tex');
  out.show(true);
  out.appendLine('==== ProTeX 組版: ' + doc.fileName + ' (' + engine + ', ' + passes + ' 回) ====');
  const t0 = Date.now();
  let ok = true;
  let logName = name;
  if (engine === 'lualatex') {
    for (let i = 0; i < passes; i++) {
      const code = await run('lualatex', ['-interaction=nonstopmode', '-file-line-error', name + '.tex'], dir);
      if (code !== 0 && code !== 1) { ok = false; break; }
    }
  } else if ((cfg().get('nonLuaMode') || 'bridge') === 'bridge') {
    // protexbridge: -shell-escape つきで、そのエンジンに直接組版させる (本文は texlua で書き換えられる)
    for (let i = 0; i < passes; i++) {
      const code = await run(engine, ['-shell-escape', '-interaction=nonstopmode', '-file-line-error', name + '.tex'], dir);
      if (code !== 0 && code !== 1) { ok = false; break; }
    }
    if (ok && (engine === 'uplatex' || engine === 'platex')) {
      const c2 = await run('dvipdfmx', ['-q', name + '.dvi'], dir);
      ok = c2 === 0;
    }
  } else {
    if (process.platform !== 'win32') {
      vscode.window.showErrorMessage('ProTeX: LuaLaTeX 以外での組版は、今のところ Windows だけです (protex_build.ps1)。');
      return;
    }
    const script = path.join(scriptsDir(context), 'protex_build.ps1');
    if (!fs.existsSync(script)) { vscode.window.showErrorMessage('ProTeX: protex_build.ps1 が見つかりません: ' + script); return; }
    const code = await run('powershell', ['-NoProfile', '-ExecutionPolicy', 'RemoteSigned', '-File', script, doc.fileName, '-Engine', engine, '-Passes', String(passes)], dir);
    ok = code === 0;
    logName = name + '-pre';
  }
  const secs = ((Date.now() - t0) / 1000).toFixed(1);
  let items = [];
  const logPath = path.join(dir, logName + '.log');
  if (fs.existsSync(logPath)) {
    try { items = parseLog(fs.readFileSync(logPath, 'utf8'), doc.fileName); } catch (e) { out.appendLine('ログを読めません: ' + e.message); }
  }
  showDiagnostics(doc, items);
  const errs = items.filter((x) => x.sev === 'error').length;
  const warns = items.filter((x) => x.sev === 'warning').length;
  const pdf = path.join(dir, logName + '.pdf');
  const msg = 'ProTeX: ' + (ok && errs === 0 ? '完了' : '問題あり') + ' ' + secs + ' 秒 / エラー ' + errs + ' 件 / 警告 ' + warns + ' 件';
  out.appendLine(msg);
  status.text = '$(book) ProTeX ' + secs + ' 秒';
  if (cfg().get('openPdfAfterBuild') && fs.existsSync(pdf)) vscode.env.openExternal(vscode.Uri.file(pdf));
  const pick = await (errs ? vscode.window.showWarningMessage(msg, 'PDF を開く', 'ログを見る') : vscode.window.showInformationMessage(msg, 'PDF を開く'));
  if (pick === 'PDF を開く' && fs.existsSync(pdf)) vscode.env.openExternal(vscode.Uri.file(pdf));
  if (pick === 'ログを見る') out.show(true);
}

async function buildEngine(context) {
  const pick = await vscode.window.showQuickPick(['lualatex', 'uplatex', 'xelatex', 'pdflatex', 'platex'], { placeHolder: '組版に使う TeX を選んでください' });
  if (pick) await build(context, pick);
}

function openPdf(suffix) {
  const doc = activeTex();
  if (!doc) return;
  const dir = path.dirname(doc.fileName);
  const name = path.basename(doc.fileName, '.tex');
  const cands = suffix === 'half' ? [name + '-half.pdf'] : [name + '.pdf', name + '-pre.pdf'];
  for (const c of cands) {
    const p = path.join(dir, c);
    if (fs.existsSync(p)) { vscode.env.openExternal(vscode.Uri.file(p)); return; }
  }
  vscode.window.showWarningMessage('ProTeX: PDF がありません (' + cands.join(' / ') + ')。先に組版してください。');
}

// ---------- PDF を印刷する (PDF タブの右上の印刷アイコン) ----------
async function printPdf(arg) {
  let file = '';
  if (arg && arg.fsPath) file = arg.fsPath;
  if (!file) {                                   // アイコン以外 (コマンドパレット) からは、いま開いている PDF か、組版した PDF
    try {
      const tab = vscode.window.tabGroups.activeTabGroup.activeTab;
      const u = tab && tab.input && tab.input.uri;
      if (u && /\.pdf$/i.test(u.fsPath)) file = u.fsPath;
    } catch (e) { /* 古い VS Code */ }
  }
  if (!file) {
    const doc = activeTex();
    if (doc) {
      const c = path.join(path.dirname(doc.fileName), path.basename(doc.fileName, '.tex') + '.pdf');
      if (fs.existsSync(c)) file = c;
    }
  }
  if (!file || !fs.existsSync(file)) { vscode.window.showWarningMessage('ProTeX: 印刷する PDF が見つかりません。'); return; }
  const pick = await vscode.window.showQuickPick(
    [{ label: '$(window) PDF ビューアで開いて、印刷の画面を出す', id: 'open' }, { label: '$(output) 既定のプリンターに、そのまま印刷する', id: 'direct' }],
    { placeHolder: path.basename(file) + ' を印刷' });
  if (!pick) return;
  if (pick.id === 'open') { vscode.env.openExternal(vscode.Uri.file(file)); return; }
  const done = (err) => {
    if (err) vscode.window.showErrorMessage('ProTeX: 印刷を始められませんでした: ' + err.message);
    else vscode.window.showInformationMessage('ProTeX: 既定のプリンターに送りました (' + path.basename(file) + ')');
  };
  if (process.platform === 'win32') {
    cp.execFile('powershell.exe', ['-NoProfile', '-Command', 'Start-Process -FilePath $args[0] -Verb Print', file], done);
  } else {
    cp.execFile('lp', [file], done);
  }
}
// ---------- パッケージの導入 ----------
async function installPackage(context) {
  const res = path.join(context.extensionPath, 'resources');
  const files = fs.readdirSync(res).filter((f) => /\.sty$/i.test(f));
  if (!files.length) { vscode.window.showErrorMessage('ProTeX: 拡張に .sty が入っていません。'); return; }
  let texmf = '';
  await new Promise((resolve) => {
    cp.execFile('kpsewhich', ['-var-value=TEXMFHOME'], (e, so) => { if (!e) texmf = so.trim(); resolve(); });
  });
  if (!texmf) texmf = path.join(os.homedir(), 'texmf');
  const dest = path.join(texmf, 'tex', 'latex', 'protex');
  const ok = await vscode.window.showInformationMessage('ProTeX: ' + files.length + ' 個の .sty を次に入れます:\n' + dest, { modal: true }, '入れる');
  if (ok !== '入れる') return;
  fs.mkdirSync(dest, { recursive: true });
  for (const f of files) fs.copyFileSync(path.join(res, f), path.join(dest, f));
  out.appendLine('導入しました: ' + dest);
  vscode.window.showInformationMessage('ProTeX: 導入しました (' + dest + ')。MiKTeX なら、ファイル名データベースの更新が要ります。');
}

async function checkStale(context) {
  const doc = activeTex();
  if (!doc) return;
  const dir = path.dirname(doc.fileName);
  const found = ['protex.sty', 'mathematica.sty', 'python.sty', 'protexc.sty', 'protexcompat.sty'].filter((f) => fs.existsSync(path.join(dir, f)));
  if (!found.length) { vscode.window.showInformationMessage('ProTeX: このフォルダに古い .sty はありません。'); return; }
  const pick = await vscode.window.showWarningMessage('ProTeX: このフォルダに ' + found.join(', ') + ' があります。texmf の最新版より先に読まれ、新しい機能 (data 環境など) が使えなくなることがあります。', '名前を変える (.古い版)', 'そのまま');
  if (pick && pick.startsWith('名前')) {
    for (const f of found) fs.renameSync(path.join(dir, f), path.join(dir, f + '.古い版'));
    vscode.window.showInformationMessage('ProTeX: 名前を変えました。');
  }
}

async function toXlsx(context) {
  const doc = activeTex();
  if (!doc) return;
  if (process.platform !== 'win32') { vscode.window.showErrorMessage('ProTeX: to_xlsx は Windows と Excel が必要です。'); return; }
  await doc.save();
  const dir = path.dirname(doc.fileName);
  const base = path.basename(doc.fileName, '.tex');
  const xl = await vscode.window.showInputBox({ prompt: '書き出す Excel ファイル名', value: base + '_data.xlsx' });
  if (!xl) return;
  const script = path.join(scriptsDir(context), 'to_xlsx.ps1');
  out.show(true);
  const code = await run('powershell', ['-NoProfile', '-ExecutionPolicy', 'RemoteSigned', '-File', script, '-Tex', doc.fileName, '-Xlsx', path.join(dir, xl), '-Out', path.join(dir, base + '_xlsx.tex')], dir);
  if (code === 0) vscode.window.showInformationMessage('ProTeX: ' + base + '_xlsx.tex と ' + xl + ' を作りました。');
}

// MaTeX (.mtexs) の図を作る: 段落を上から順に実行し、Export で書き出した図 (PDF など) を、.mtexs のあるフォルダに置く。
// 計算エンジンは、VS Code に入れた MaTeX の拡張のもの。外部の Mathematica は要らない。
async function matexFigures(context) {
  const ed = vscode.window.activeTextEditor;
  if (!ed || !/\.mtexs$/i.test(ed.document.fileName)) { vscode.window.showErrorMessage('ProTeX: .mtexs ファイル (MaTeX) を開いてから実行してください。'); return; }
  await ed.document.save();
  const script = path.join(scriptsDir(context), 'matex_run.js');
  out.show(true);
  const code = await run('node', [script, ed.document.fileName], path.dirname(ed.document.fileName));
  if (code === 0) vscode.window.showInformationMessage('ProTeX: MaTeX の図を作りました (Export した図は、同じフォルダにあります)。');
  else vscode.window.showWarningMessage('ProTeX: MaTeX の実行で問題がありました。出力パネルを見てください (MaTeX の拡張と Node が要ります)。');
}

// ---------- 起動 ----------
// ---------- PDF ビューアの「保存」を受ける小さなサーバー (注釈つき PDF を <名前>-annotated.pdf に保存) ----------
function startSaveServer(context) {
  const http = require('http');
  const server = http.createServer((req, res) => {
    const cors = { 'Access-Control-Allow-Origin': '*', 'Access-Control-Allow-Methods': 'POST, OPTIONS', 'Access-Control-Allow-Headers': '*', 'Content-Type': 'application/json' };
    if (req.method === 'OPTIONS') { res.writeHead(204, cors); res.end(); return; }
    const url = new URL(req.url, 'http://127.0.0.1');
    if (req.method !== 'POST' || url.pathname !== '/save') { res.writeHead(404, cors); res.end('{"ok":false,"error":"not found"}'); return; }
    const chunks = [];
    req.on('data', (c) => chunks.push(c));
    req.on('end', () => {
      try {
        let file = url.searchParams.get('file') || '';
        if (/^file:/i.test(file)) file = vscode.Uri.parse(file).fsPath;
        if (!/\.pdf$/i.test(file) || !fs.existsSync(file)) throw new Error('PDF が見つかりません');
        const out2 = path.join(path.dirname(file), path.basename(file).replace(/\.pdf$/i, '') + '-annotated.pdf');
        fs.writeFileSync(out2, Buffer.concat(chunks));
        res.writeHead(200, cors); res.end(JSON.stringify({ ok: true, name: path.basename(out2) }));
      } catch (e) { res.writeHead(500, cors); res.end(JSON.stringify({ ok: false, error: String(e.message || e) })); }
    });
  });
  server.on('error', () => { /* 別のウィンドウがすでに使っている */ });
  server.listen(38917, '127.0.0.1');
  context.subscriptions.push({ dispose: () => server.close() });
}
function activate(context) {
  startSaveServer(context);
  out = vscode.window.createOutputChannel('ProTeX');
  diag = vscode.languages.createDiagnosticCollection('protex');
  status = vscode.window.createStatusBarItem(vscode.StatusBarAlignment.Left, 50);
  status.text = '$(book) ProTeX';
  status.tooltip = 'クリックで組版 (Ctrl+Alt+P)';
  status.command = 'protex.build';
  status.show();
  const reg = (id, fn) => context.subscriptions.push(vscode.commands.registerCommand(id, fn));
  reg('protex.build', () => build(context));
  reg('protex.buildEngine', () => buildEngine(context));
  reg('protex.openPdf', () => openPdf('main'));
  reg('protex.openHalf', () => openPdf('half'));
  reg('protex.installPackage', () => installPackage(context));
  reg('protex.checkStale', () => checkStale(context));
  reg('protex.toXlsx', () => toXlsx(context));
  reg('protex.matexFigures', () => matexFigures(context));
  reg('protex.printPdf', (uri) => printPdf(uri));
  context.subscriptions.push(out, diag, status);
}

function deactivate() {}

module.exports = { activate, deactivate, parseLog };
