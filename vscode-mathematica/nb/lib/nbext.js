// Mathematica / Mathematica α の VS Code ノートブック (共通部分)
'use strict';
const vscode = require('vscode');
const path = require('path');
const { Session } = require('./session.js');
const { parseNb, toNb } = require('./wlnb.js');

function b64ToBytes(b) { return new Uint8Array(Buffer.from(b, 'base64')); }

function activateNotebook(context, cfg) {
  // cfg: { type, label, controllerId, alpha, serverScript, ext }
  const config = () => vscode.workspace.getConfiguration(cfg.configSection);
  let session = null;
  const functions = new Set();                    // α: f(x)=... で定義した関数の名前 (f(x) を関数の呼び出しと読むため)
  let translate = null;
  if (cfg.alpha) translate = require('./tex2wl.js').translate;

  function getSession() {
    if (!session) session = new Session(cfg.serverScript, config().get('wolframscriptPath') || '');
    return session;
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
  context.subscriptions.push(vscode.workspace.registerNotebookSerializer(cfg.type, serializer, options));

  // ---------------- 実行
  const controller = vscode.notebooks.createNotebookController(cfg.controllerId, cfg.type, cfg.label);
  controller.supportedLanguages = cfg.alpha ? ['latex', 'tex', 'wolfram', 'plaintext'] : ['wolfram', 'plaintext', 'mathematica'];
  controller.supportsExecutionOrder = true;
  let order = 0;

  function outputsOf(items) {
    const outs = [];
    const texts = [];
    let tex = null, plain = null;
    for (const it of items) {
      if (it.kind === 'png') outs.push(new vscode.NotebookCellOutput([new vscode.NotebookCellOutputItem(b64ToBytes(it.data), 'image/png')]));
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

  controller.executeHandler = async (cells) => {
    for (const cell of cells) {
      const exec = controller.createNotebookCellExecution(cell);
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
        const items = await getSession().run(code);
        const outs = outputsOf(items);
        if (cfg.alpha && config().get('showTranslation')) outs.unshift(new vscode.NotebookCellOutput([vscode.NotebookCellOutputItem.text(code, 'text/plain')]));
        await exec.replaceOutput(outs);
      } catch (e) {
        ok = false;
        await exec.replaceOutput([new vscode.NotebookCellOutput([vscode.NotebookCellOutputItem.error(e instanceof Error ? e : new Error(String(e)))])]);
      }
      exec.end(ok, Date.now());
    }
  };
  controller.interruptHandler = async () => { if (session) { try { await session.restart(); } catch (e) { /* 次の実行で再度 */ } } };
  context.subscriptions.push(controller);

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