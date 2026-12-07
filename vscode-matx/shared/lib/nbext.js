// Mathematica / Mathematica α の VS Code ノートブック (共通部分)
'use strict';
const vscode = require('vscode');
const path = require('path');
const { Session, PIP_PACKAGES } = require('./session.js');
const { parseNb, toNb } = require('./wlnb.js');
const { parseX3D } = require('./x3d.js');

function b64ToBytes(b) { return new Uint8Array(Buffer.from(b, 'base64')); }

function activateNotebook(context, cfg) {
  // cfg: { type, label, controllerId, alpha, serverScript, ext }
  const config = () => vscode.workspace.getConfiguration(cfg.configSection);
  let session = null;
  const functions = new Set();                    // α: f(x)=... で定義した関数の名前 (f(x) を関数の呼び出しと読むため)
  let translate = null;
  if (cfg.alpha) translate = require('./tex2wl.js').translate;

  function getSession() {
    if (!session) session = new Session(cfg.serverScript, config().get('pythonPath') || '');
    return session;
  }

  // ノートブックを開いたら、すぐカーネルを起動して (図の初回の遅さも先に済ませて)、最初のセルが待たされないようにする
  context.subscriptions.push(vscode.workspace.onDidOpenNotebookDocument((nb) => {
    if ((cfg.types || [cfg.type]).includes(nb.notebookType) && config().get('prewarm') !== false) getSession().start().catch(() => {});
  }));

  // Python の準備が足りないとき、インストールの案内を出す (コマンド: <prefix>.installDependencies)
  function offerInstall(e) {
    vscode.window.showWarningMessage(e.message, e.code === 'NO_LIBS' ? 'ライブラリをインストール' : 'Python のサイトを開く').then((pick) => {
      if (!pick) return;
      if (e.code === 'NO_LIBS') vscode.commands.executeCommand(cfg.commandPrefix + '.installDependencies');
      else vscode.env.openExternal(vscode.Uri.parse('https://www.python.org/downloads/'));
    });
  }

  // ---------------- 読み書き
  const serializer = {
    deserializeNotebook(content) {
      const text = Buffer.from(content).toString('utf8');
      const lang = cfg.alpha ? 'latex' : 'wolfram';
      if (cfg.alpha && /^\s*\{/.test(text) && !/Notebook\s*\[/.test(text.slice(0, 400))) {
        let j;
        try { j = JSON.parse(text); } catch (e) { j = { cells: [] }; }
        const cells = (j.cells || []).map((c) => {
          const cell = new vscode.NotebookCellData(c.kind === 'markup' ? vscode.NotebookCellKind.Markup : vscode.NotebookCellKind.Code, c.value || '', c.kind === 'markup' ? 'markdown' : lang);
          cell.outputs = (c.outputs || []).map((o) => new vscode.NotebookCellOutput((o.items || []).map((it) => (it.mime.startsWith('image/') ? new vscode.NotebookCellOutputItem(b64ToBytes(it.data), it.mime) : vscode.NotebookCellOutputItem.text(it.data, it.mime)))));
          return cell;
        });
        return new vscode.NotebookData(cells);
      }
      if (!text.trim()) return new vscode.NotebookData([new vscode.NotebookCellData(vscode.NotebookCellKind.Code, '', lang)]);
      const cells = parseNb(text).map((c) => {
        const cell = new vscode.NotebookCellData(c.kind === 'markup' ? vscode.NotebookCellKind.Markup : vscode.NotebookCellKind.Code, c.value, c.kind === 'markup' ? 'markdown' : lang);
        if (c.outputs && c.outputs.length) cell.outputs = [new vscode.NotebookCellOutput(c.outputs.map((o) => vscode.NotebookCellOutputItem.text(o.text, 'text/plain')))];
        return cell;
      });
      return new vscode.NotebookData(cells);
    },
    serializeNotebook(data, token, uri) {
      const isNba = cfg.alpha && (!uri || !/\.nb$/i.test(uri.fsPath || ''));
      if (isNba) {
        const cells = data.cells.map((c) => ({
          kind: c.kind === vscode.NotebookCellKind.Markup ? 'markup' : 'code',
          value: c.value,
          outputs: (c.outputs || []).map((o) => ({ items: o.items.filter((it) => /^(text\/|image\/)/.test(it.mime)).map((it) => ({ mime: it.mime, data: it.mime.startsWith('image/') ? Buffer.from(it.data).toString('base64') : Buffer.from(it.data).toString('utf8') })) })),
        }));
        return new Uint8Array(Buffer.from(JSON.stringify({ format: 'nba', version: 1, cells }, null, 1), 'utf8'));
      }
      const cells = data.cells.map((c) => ({
        kind: c.kind === vscode.NotebookCellKind.Markup ? 'markup' : 'code',
        value: c.value,
        outputs: (c.outputs || []).map((o) => {
          const t = o.items.find((it) => it.mime === 'text/plain' || it.mime === 'text/x-wolfram');
          return t ? { style: 'Output', text: Buffer.from(t.data).toString('utf8') } : null;
        }).filter(Boolean),
      }));
      return new Uint8Array(Buffer.from(toNb(cells), 'utf8'));
    },
  };
  const options = { transientOutputs: false, transientCellMetadata: {} };
  const types = cfg.types || [cfg.type];
  for (const ty of types) context.subscriptions.push(vscode.workspace.registerNotebookSerializer(ty, serializer, options));

  // ---------------- 実行
  const controllers = types.map((ty, k) => vscode.notebooks.createNotebookController(cfg.controllerId + (k ? '-' + k : ''), ty, cfg.label));
  const controller = controllers[0];
  controller.supportedLanguages = cfg.alpha ? ['latex', 'tex', 'wolfram', 'plaintext', 'mathtex'] : ['wolfram', 'plaintext', 'matx', 'mathematica'];
  controller.supportsExecutionOrder = true;
  let order = 0;

  // カーネルが返した 1 コマ ({kind, data}) を、画面 (renderer) に渡す形にする。3D (x3d) は、回せるメッシュに直す
  function frameOut(fr) {
    if (!fr) return { kind: 'none' };
    if (fr.kind === 'x3d') { const mesh = parseX3D(fr.data); return mesh ? { kind: 'mesh', mesh } : { kind: 'text', data: '(3D の図を読み取れませんでした)' }; }
    if (fr.kind === 'png') return { kind: 'png', data: fr.data };
    if (fr.kind === 'text') return { kind: 'text', data: fr.data };
    return { kind: 'none' };
  }
  function outputsOf(items) {
    const outs = [];
    const texts = [];
    let tex = null, plain = null;
    for (const it of items) {
      if (it.kind === 'x3d') {
        const mesh = parseX3D(it.data);
        if (mesh) outs.push(new vscode.NotebookCellOutput([vscode.NotebookCellOutputItem.json(mesh, 'application/x-protex-mesh')]));
        else texts.push('(3D の図を読み取れませんでした)');
      }
      else if (it.kind === 'manip') {
        try { const j = JSON.parse(it.data); j.frame = frameOut(j.frame); outs.push(new vscode.NotebookCellOutput([vscode.NotebookCellOutputItem.json(j, 'application/x-protex-manip')])); }
        catch (e) { texts.push('Manipulate を表示できません: ' + e.message); }
      }
      else if (it.kind === 'png') outs.push(new vscode.NotebookCellOutput([new vscode.NotebookCellOutputItem(b64ToBytes(it.data), 'image/png')]));
      else if (it.kind === 'gif') outs.push(new vscode.NotebookCellOutput([new vscode.NotebookCellOutputItem(b64ToBytes(it.data), 'image/gif')]));
      else if (it.kind === 'text') { if (plain !== null) { outs.push(textOut(plain, tex)); tex = null; } plain = it.data; }
      else if (it.kind === 'tex') tex = it.data;
      else if (it.kind === 'stdout' || it.kind === 'stderr') texts.push(it.data);
    }
    if (plain !== null) outs.push(textOut(plain, tex));
    if (texts.length) outs.unshift(new vscode.NotebookCellOutput([vscode.NotebookCellOutputItem.stdout(texts.join('\n') + '\n')]));
    return outs;
  }
  function textOut(plain, tex) {
    const items = [vscode.NotebookCellOutputItem.text(plain, 'text/plain')];
    if (tex) items.unshift(vscode.NotebookCellOutputItem.text('$$' + tex + '$$', 'text/latex'));
    return new vscode.NotebookCellOutput(items);
  }

  controller.executeHandler = async function (cells) {
    const ctl = this && this.createNotebookCellExecution ? this : controller;
    for (const cell of cells) {
      const exec = ctl.createNotebookCellExecution(cell);
      const tStart = Date.now();
      exec.executionOrder = ++order;
      exec.start(Date.now());
      exec.clearOutput();
      let ok = true;
      try {
        let code = cell.document.getText();
        if (cfg.alpha) {
          try { code = translate(code, functions); }
          catch (e) { throw new Error('TeX → Wolfram 言語の変換でエラー: ' + e.message); }
        }
        // ノートブックのあるフォルダを、カーネルの作業フォルダにする (相対パスのファイルが読めるように)
        try {
          const dir = cell.notebook && cell.notebook.uri && cell.notebook.uri.scheme === 'file' ? path.dirname(cell.notebook.uri.fsPath) : null;
          if (dir && getSession().cwd !== dir) { await getSession().run('SetDirectory[' + JSON.stringify(dir.replace(/\\/g, '/')) + '];'); getSession().cwd = dir; }
        } catch (e) { /* 作業フォルダを変えられなくても、実行は続ける */ }
        const items = await getSession().run(code);
        const outs = outputsOf(items);
        if (cfg.alpha && config().get('showTranslation')) outs.unshift(new vscode.NotebookCellOutput([vscode.NotebookCellOutputItem.text(code, 'text/plain')]));
        await exec.replaceOutput(outs);
      } catch (e) {
        ok = false;
        if (e && (e.code === 'NO_LIBS' || e.code === 'NO_PYTHON')) offerInstall(e);
        await exec.replaceOutput([new vscode.NotebookCellOutput([vscode.NotebookCellOutputItem.error(e instanceof Error ? e : new Error(String(e)))])]);
      }
      exec.end(ok, Date.now());
      try { const lg = config().get('timingLog'); if (lg) require('fs').appendFileSync(lg, JSON.stringify({ type: cfg.type, cell: cell.index, ms: Date.now() - tStart, ok }) + '\\n'); } catch (e) { /* 記録できなくても続ける */ }
    }
  };
  // Manipulate・Animate のつまみ: 画面 (renderer) からの要求で、カーネルが 1 コマ計算して返す
  if (cfg.rendererId && vscode.notebooks.createRendererMessaging) {
    const messaging = vscode.notebooks.createRendererMessaging(cfg.rendererId);
    context.subscriptions.push(messaging.onDidReceiveMessage(async (e) => {
      const m = e.message;
      if (!m || m.type !== 'frame') return;
      try {
        const items = await getSession().runFrame(m.id, m.values);
        const it = items.find((x) => x.kind === 'frame');
        if (!it) throw new Error('計算結果がありません');
        const j = JSON.parse(it.data);
        messaging.postMessage({ type: 'frame', id: m.id, frame: frameOut(j.frame) }, e.editor);
      } catch (err) {
        messaging.postMessage({ type: 'frame', id: m.id, error: String(err && err.message || err) }, e.editor);
      }
    }));
  }
  controller.interruptHandler = async () => { if (session) { try { await session.restart(); } catch (e) { /* 次の実行で再度 */ } } };
  for (const c of controllers.slice(1)) {
    c.supportedLanguages = controller.supportedLanguages; c.supportsExecutionOrder = true;
    c.executeHandler = (cells, nb, ctl) => controller.executeHandler.call(c, cells, nb, ctl);
    c.interruptHandler = controller.interruptHandler;
  }
  controllers.forEach((c) => context.subscriptions.push(c));
  require('./editorrun.js').register(context, cfg, { getSession, translate, functions, frameOut, offerInstall });

  context.subscriptions.push(vscode.commands.registerCommand(cfg.commandPrefix + '.installDependencies', async () => {
    const term = vscode.window.createTerminal('ProTeX カーネルの準備');
    term.show();
    const py = (config().get('pythonPath') || '') || (process.platform === 'win32' ? 'py -3' : 'python3');
    term.sendText(py + ' -m pip install ' + PIP_PACKAGES);
  }));
  context.subscriptions.push(vscode.commands.registerCommand(cfg.commandPrefix + '.restartKernel', async () => {
    if (session) session.stop();
    session = null; functions.clear();
    vscode.window.showInformationMessage(cfg.label + ': カーネルを再起動しました (次の実行で起動します)');
  }));
  context.subscriptions.push(vscode.commands.registerCommand(cfg.commandPrefix + '.newNotebook', async () => {
    const lang = cfg.alpha ? 'latex' : 'wolfram';
    const data = new vscode.NotebookData([new vscode.NotebookCellData(vscode.NotebookCellKind.Code, cfg.alpha ? '\\int_{0}^{1} x^2 \\, dx' : 'Integrate[x^2, {x, 0, 1}]', lang)]);
    const doc = await vscode.workspace.openNotebookDocument(cfg.type, data);
    await vscode.window.showNotebookDocument(doc);
  }));
  context.subscriptions.push({ dispose() { if (session) session.stop(); } });
}

module.exports = { activateNotebook };

