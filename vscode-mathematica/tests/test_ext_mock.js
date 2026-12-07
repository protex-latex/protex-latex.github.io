// vscode を、ごく簡単な偽物に差し替えて、拡張の読み書きと実行を試す (本物のカーネルを使う)
const Module = require('module');
const path = require('path');
const outputsLog = [];
class NotebookCellData { constructor(kind, value, languageId) { this.kind = kind; this.value = value; this.languageId = languageId; this.outputs = []; } }
class NotebookData { constructor(cells) { this.cells = cells; } }
class NotebookCellOutputItem { constructor(data, mime) { this.data = data; this.mime = mime; }
  static text(v, mime) { return new NotebookCellOutputItem(new Uint8Array(Buffer.from(v, 'utf8')), mime || 'text/plain'); }
  static json(v, mime) { return new NotebookCellOutputItem(new Uint8Array(Buffer.from(JSON.stringify(v), 'utf8')), mime); }
  static stdout(v) { return new NotebookCellOutputItem(new Uint8Array(Buffer.from(v, 'utf8')), 'application/vnd.code.notebook.stdout'); }
  static error(e) { return new NotebookCellOutputItem(new Uint8Array(Buffer.from(JSON.stringify({ name: e.name, message: e.message }), 'utf8')), 'application/vnd.code.notebook.error'); } }
class NotebookCellOutput { constructor(items) { this.items = items; } }
let serializer = null, controller = null;
const vscode = {
  NotebookCellKind: { Markup: 1, Code: 2 }, NotebookCellData, NotebookData, NotebookCellOutput, NotebookCellOutputItem,
  workspace: { onDidOpenNotebookDocument: () => ({ dispose() {} }), registerNotebookSerializer: (t, s) => { serializer = s; return { dispose() {} }; }, getConfiguration: () => ({ get: () => '' }), openNotebookDocument: async () => ({}) },
  notebooks: { createRendererMessaging: () => ({ onDidReceiveMessage: () => ({ dispose() {} }), postMessage() {} }), createNotebookController: () => { controller = { dispose() {}, createNotebookCellExecution: (cell) => ({ start() {}, end(ok) { cell.ok = ok; }, clearOutput() {}, async replaceOutput(o) { cell.out = o; } }) }; return controller; } },
  commands: { registerCommand: () => ({ dispose() {} }) },
  window: { showInformationMessage() {}, showNotebookDocument: async () => {} },
};
const orig = Module._load;
Module._load = function (request, parent, isMain) { if (request === 'vscode') return vscode; return orig.apply(this, arguments); };
const { activateNotebook } = require('../shared/lib/nbext.js');
async function main() {
  for (const alpha of [false, true]) {
    serializer = null; controller = null;
    const ctx = { subscriptions: [] };
    activateNotebook(ctx, { type: alpha ? 'a' : 'n', label: 'x', controllerId: 'x', alpha, configSection: 'm', commandPrefix: 'm', serverScript: path.join(__dirname, '..', 'shared', 'wlserver.wls') });
    const src = alpha ? ['\\int_{0}^{1} x^2 \\, dx', '\\frac{d}{dx} x^3', 'f(x) = x^2 + 1\nf(3)', '\\mathrm{plot3d}(\\sin(x y), x, 0, 3, y, 0, 3)', '\\mathrm{animate}(\\mathrm{plot}(\\sin(x - t), x, 0, 6), t, 0, 6)', '\\lim_{x \\to 0} \\frac{\\sin(x)}{x}', '\\sum_{k=1}^{10} k^2']
      : ['Integrate[x^2, {x, 0, 1}]', 'D[x^3, x]', 'Plot[Sin[x], {x, 0, 6}]', 'Animate[Plot[Sin[x - t], {x, 0, 6}], {t, 0, 6}]', 'Manipulate[Plot[Sin[a x], {x, 0, 6}], {a, 1, 3}]'];
    const cells = src.map((s) => ({ document: { getText: () => s }, src: s }));
    await controller.executeHandler(cells);
    console.log(alpha ? '--- alpha' : '--- nb');
    for (const c of cells) {
      const desc = (c.out || []).map((o) => o.items.map((i) => i.mime.replace('application/vnd.code.notebook.', '') + ':' + (i.mime.startsWith('image/') ? i.data.length + 'B' : Buffer.from(i.data).toString('utf8').slice(0, 60).replace(/\n/g, '|'))).join(' ; ')).join('  ||  ');
      console.log(c.ok ? 'ok ' : 'ERR', JSON.stringify(c.src).slice(0, 50), '=>', desc);
    }
    // 書き出して、また読む
    const nbData = new NotebookData([new NotebookCellData(2, src[0], 'x'), new NotebookCellData(1, '# T', 'markdown')]);
    nbData.cells[0].outputs = [new NotebookCellOutput([NotebookCellOutputItem.text('1/3', 'text/plain')])];
    const bytes = serializer.serializeNotebook(nbData, null, { fsPath: alpha ? 'a.nba' : 'a.nb' });
    const back = serializer.deserializeNotebook(bytes);
    console.log('roundtrip cells', back.cells.length, JSON.stringify(back.cells[0].value), back.cells[0].outputs.length);
    ctx.subscriptions.forEach((s) => s.dispose && s.dispose());
  }
  process.exit(0);
}
main().catch((e) => { console.error(e); process.exit(1); });