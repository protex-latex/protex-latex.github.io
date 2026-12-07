// 普通のファイル (言語モード「Mathematica」「Mathematica α」) で、Ctrl+Enter を押すと、選択範囲 (なければ、カーソルのある、空行で区切られたかたまり) を実行する。
//   結果は、その行の右に 1 行で出し、図・3D・Manipulate・長い結果は、横の「出力」パネルに出す。
'use strict';
const vscode = require('vscode');
const path = require('path');
const { parseX3D } = require('./x3d.js');

function register(context, cfg, h) {
  // h: { getSession, translate (α のとき), functions, frameOut, config }
  let panel = null;
  let pending = [];
  let ready = false;
  const deco = vscode.window.createTextEditorDecorationType({ after: { margin: '0 0 0 2em', color: new vscode.ThemeColor('editorCodeLens.foreground') } });
  context.subscriptions.push(deco);
  const marks = new Map();       // ファイル → { 行 → 結果の文字 } (前に実行した行の結果も、残しておく)

  function html(webview) {
    const nonce = Math.random().toString(36).slice(2) + Date.now().toString(36);
    const rend = webview.asWebviewUri(vscode.Uri.joinPath(context.extensionUri, 'renderer', 'index.js'));
    const script = [
      "import { activate } from '" + rend + "';",
      'const vscode = acquireVsCodeApi();',
      'let handler = null;',
      'const r = activate({ postMessage: (m) => vscode.postMessage(m), onDidReceiveMessage: (f) => { handler = f; } });',
      "const out = document.getElementById('out');",
      'const mk = (mime, json) => ({ mime, id: Math.random().toString(36), json: () => json });',
      "window.addEventListener('message', (e) => {",
      '  const m = e.data;',
      "  if (m.type === 'frame') { if (handler) handler(m); return; }",
      "  if (m.type !== 'items') return;",
      "  const box = document.createElement('div'); box.style.cssText = 'border-top:1px solid #8886;padding:6px 0;margin-bottom:6px';",
      "  const hd = document.createElement('div'); hd.textContent = m.title; hd.style.cssText = 'font:12px monospace;opacity:.7;white-space:pre-wrap'; box.appendChild(hd);",
      '  for (const it of m.items) {',
      "    const d = document.createElement('div'); d.style.margin = '4px 0';",
      "    if (it.kind === 'head') { const p = document.createElement('div'); p.style.cssText = 'font:12px monospace;opacity:.75;margin-top:8px;white-space:pre-wrap;border-left:3px solid #8aa;padding-left:6px'; p.textContent = it.text; d.appendChild(p); }",
      "    else if (it.kind === 'text') { const p = document.createElement('pre'); p.style.cssText = 'margin:0;font:14px monospace;white-space:pre-wrap'; p.textContent = it.text; d.appendChild(p); }",
      "    else if (it.kind === 'png') { const im = document.createElement('img'); im.src = 'data:image/png;base64,' + it.data; im.style.maxWidth = '100%'; im.style.background = '#fff'; d.appendChild(im); }",
      "    else if (it.kind === 'mesh') r.renderOutputItem(mk('application/x-protex-mesh', it.mesh), d);",
      "    else if (it.kind === 'manip') r.renderOutputItem(mk('application/x-protex-manip', it.json), d);",
      '    box.appendChild(d);',
      '  }',
      '  out.insertBefore(box, out.firstChild);',
      '});',
      "vscode.postMessage({ type: 'ready' });",
    ].join('\n');
    return '<!doctype html><html><head><meta charset="utf-8">' +
      '<meta http-equiv="Content-Security-Policy" content="default-src \'none\'; img-src ' + webview.cspSource + ' data:; style-src \'unsafe-inline\'; script-src ' + webview.cspSource + " 'nonce-" + nonce + '\';">' +
      '</head><body><div id="out"></div><script type="module" nonce="' + nonce + '">' + script + '</script></body></html>';
  }

  function ensurePanel() {
    if (panel) return panel;
    ready = false;
    panel = vscode.window.createWebviewPanel('mathematicaOutput' + cfg.commandPrefix, cfg.label + ' 出力', { viewColumn: vscode.ViewColumn.Beside, preserveFocus: true },
      { enableScripts: true, retainContextWhenHidden: true, localResourceRoots: [vscode.Uri.joinPath(context.extensionUri, 'renderer')] });
    panel.webview.html = html(panel.webview);
    panel.onDidDispose(() => { panel = null; ready = false; });
    panel.webview.onDidReceiveMessage(async (m) => {
      if (m.type === 'ready') { ready = true; for (const x of pending.splice(0)) panel.webview.postMessage(x); }
      else if (m.type === 'frame') {
        try {
          const items = await h.getSession().runFrame(m.id, m.values);
          const it = items.find((x) => x.kind === 'frame');
          if (!it) throw new Error('計算結果がありません');
          panel.webview.postMessage({ type: 'frame', id: m.id, frame: h.frameOut(JSON.parse(it.data).frame) });
        } catch (err) { if (panel) panel.webview.postMessage({ type: 'frame', id: m.id, error: String((err && err.message) || err) }); }
      }
    });
    return panel;
  }
  function send(msg) {
    const p = ensurePanel();
    if (ready) p.webview.postMessage(msg); else pending.push(msg);
  }

  function toWebItems(items) {
    const out = [];
    for (const it of items) {
      if (it.kind === 'text') out.push({ kind: 'text', text: it.data });
      else if (it.kind === 'stdout' || it.kind === 'stderr') out.push({ kind: 'text', text: it.data });
      else if (it.kind === 'png') out.push({ kind: 'png', data: it.data });
      else if (it.kind === 'x3d') { const mesh = parseX3D(it.data); out.push(mesh ? { kind: 'mesh', mesh } : { kind: 'text', text: '(3D の図を読み取れませんでした)' }); }
      else if (it.kind === 'manip') { try { const j = JSON.parse(it.data); j.frame = h.frameOut(j.frame); out.push({ kind: 'manip', json: j }); } catch (e) { out.push({ kind: 'text', text: 'Manipulate を表示できません: ' + e.message }); } }
    }
    return out;
  }

  // 空行で区切られた「段落」の範囲を、上から順に返す
  function paragraphs(doc) {
    const out = [];
    let a = -1;
    for (let n = 0; n < doc.lineCount; n++) {
      const blank = doc.lineAt(n).text.trim() === '';
      if (!blank && a < 0) a = n;
      if ((blank || n === doc.lineCount - 1) && a >= 0) {
        const b = blank ? n - 1 : n;
        out.push(new vscode.Range(a, 0, b, doc.lineAt(b).text.length));
        a = -1;
      }
    }
    return out;
  }
  function paragraphAt(doc, line) {
    return paragraphs(doc).find((r) => r.start.line <= line && line <= r.end.line) || null;
  }

  // 1 つのかたまりを実行して、行の右に結果を出す。戻り値: { title, web, rich, long, err } (パネルへ送る材料)
  async function runBlock(ed, range) {
    const doc = ed.document;
    let code = doc.getText(range);
    if (!code.trim()) return null;
    const endLine = range.end.line;
    const key = doc.uri.toString();
    if (!marks.has(key)) marks.set(key, new Map());
    const mark = (text) => {
      const m = marks.get(key);
      m.set(endLine, text);
      ed.setDecorations(deco, [...m.entries()].map(([ln, t]) => { const col = doc.lineAt(Math.min(ln, doc.lineCount - 1)).text.length; const rg = new vscode.Range(ln, col, ln, col); return { range: rg, renderOptions: { after: { contentText: '  ' + t } } }; }));
    };
    mark('⏳ 実行中…');
    const title = code.length > 200 ? code.slice(0, 200) + ' …' : code;
    try {
      if (h.translate) { try { code = h.translate(code, h.functions); } catch (e) { throw new Error('TeX → Wolfram 言語の変換でエラー: ' + e.message); } }
      try {
        const dir = doc.uri && doc.uri.scheme === 'file' ? path.dirname(doc.uri.fsPath) : null;
        const s = h.getSession();
        if (dir && s.cwd !== dir) { await s.run('SetDirectory[' + JSON.stringify(dir.replace(/\\/g, '/')) + '];'); s.cwd = dir; }
      } catch (e) { /* 作業フォルダを変えられなくても、実行は続ける */ }
      const items = await h.getSession().run(code);
      const web = toWebItems(items);
      const firstText = items.find((i) => i.kind === 'text') || items.find((i) => i.kind === 'stdout');
      const err = items.find((i) => (i.kind === 'stdout' || i.kind === 'stderr') && /::/.test(i.data));
      const rich = web.some((w) => w.kind !== 'text');
      let line = '';
      if (firstText) line = firstText.data.replace(/\s+/g, ' ').trim();
      if (!line && rich) line = '(図・3D・つまみは、横の出力パネルに出ます)';
      if (line.length > 140) line = line.slice(0, 140) + ' …';
      mark((err && !items.find((i) => i.kind === 'text') ? '⚠ ' : '→ ') + line);
      const long = items.some((i) => i.data && i.data.length > 140) || items.filter((i) => i.kind === 'stdout' || i.kind === 'text').length > 1;
      return { title, web, rich, long, err: !!err };
    } catch (e) {
      mark('⚠ ' + String((e && e.message) || e).split('\n')[0]);
      if (e && (e.code === 'NO_LIBS' || e.code === 'NO_PYTHON') && h.offerInstall) h.offerInstall(e);
      return null;
    }
  }

  // Ctrl+Enter: 選択範囲、なければ、カーソルのある段落 (空行で区切られたかたまり) を実行
  async function run(moveNext) {
    const ed = vscode.window.activeTextEditor;
    if (!ed) return;
    const doc = ed.document;
    let range;
    if (!ed.selection.isEmpty) range = new vscode.Range(ed.selection.start, ed.selection.end);
    else {
      range = paragraphAt(doc, ed.selection.active.line);
      if (!range) { vscode.window.setStatusBarMessage('空行です。式のある行にカーソルを置いてください', 2500); return; }
    }
    const r = await runBlock(ed, range);
    if (r && (panel || r.rich || r.long || r.err)) send({ type: 'items', title: r.title, items: r.web });
    if (moveNext) {
      const next = paragraphs(doc).find((p) => p.start.line > range.end.line);
      const pos = next ? next.start : new vscode.Position(doc.lineCount - 1, doc.lineAt(doc.lineCount - 1).text.length);
      ed.selection = new vscode.Selection(pos, pos);
      ed.revealRange(new vscode.Range(pos, pos));
    }
  }

  // Ctrl+Shift+Enter: ファイルの段落を、上から順にすべて実行 (変数や定義は、続けて使える)。結果は、各段落の行の右に出る
  async function runAll() {
    const ed = vscode.window.activeTextEditor;
    if (!ed) return;
    const doc = ed.document;
    const ps = paragraphs(doc);
    if (!ps.length) return;
    const items = [];
    let n = 0;
    for (const p of ps) {
      const r = await runBlock(ed, p);
      n++;
      if (r) { items.push({ kind: 'head', text: '[' + n + '/' + ps.length + '] ' + r.title }); for (const w of r.web) items.push(w); }
    }
    if (items.some((i) => i.kind !== 'text' && i.kind !== 'head') || panel) send({ type: 'items', title: 'すべて実行 (' + ps.length + ' 段落)', items });
  }

  context.subscriptions.push(vscode.commands.registerCommand(cfg.commandPrefix + '.runSelection', () => run(false)));
  context.subscriptions.push(vscode.commands.registerCommand(cfg.commandPrefix + '.runAndNext', () => run(true)));
  context.subscriptions.push(vscode.commands.registerCommand(cfg.commandPrefix + '.runAll', runAll));
}
module.exports = { register };
