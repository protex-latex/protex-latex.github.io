// vscode を、ごく簡単な偽物に差し替えて、拡張の読み書きと実行を試す (本物のカーネルを使う)
const Module = require('module');
const path = require('path');
const outputsLog = [];
class NotebookCellData { constructor(kind, value, languageId) { this.kind = kind; this.value = value; this.languageId = languageId; this.outputs = []; } }
class NotebookData { constructor(cells) { this.cells = cells; } }
class NotebookCellOutputItem { constructor(data, mime) { this.data = data; this.mime = mime; }
  static text(v, mime) { return new NotebookCellOutputItem(new Uint8Array(Buffer.from(v, 'utf8')), mime || 'text/plain'); }
  static stdout(v) { return new NotebookCellOutputItem(new Uint8Array(Buffer.from(v, 'utf8')), 'application/vnd.code.notebook.stdout'); }
  static error(e) { return new NotebookCellOutputItem(new Uint8Array(Buffer.from(JSON.stringify({ name: e.name, message: e.message }), 'utf8')), 'application/vnd.code.notebook.error'); } }
class NotebookCellOutput { constructor(items) { this.items = items; } }
let serializer = null, controller = null;
const vscode = {
  NotebookCellKind: { Markup: 1, Code: 2 }, NotebookCellData, NotebookData, NotebookCellOutput, NotebookCellOutputItem,
  workspace: { registerNotebookSerializer: (t, s) => { serializer = s; return { dispose() {} }; }, getConfiguration: () => ({ get: () => '' }), openNotebookDocument: async () => ({}) },
  notebooks: { createNotebookController: () => { controller = { dispose() {}, createNotebookCellExecution: (cell) => ({ start() {}, end(ok) { cell.ok = ok; }, clearOutput() {}, async replaceOutput(o) { cell.out = o; } }) }; return controller; } },
  commands: { registerCommand: () => ({ dispose() {} }) },
  window: { showInformationMessage() {}, showNotebookDocument: async () => {} },
};
const orig = Module._load;
Module._load = function (request, parent, isMain) { if (request === 'vscode') return vscode; return orig.apply(this, arguments); };
const { activateNotebook } = require('../shared/lib/nbext.js');
const ctx = { subscriptions: [] };
activateNotebook(ctx, { type: 'a', label: 'x', controllerId: 'x', alpha: true, configSection: 'm', commandPrefix: 'm', serverScript: 'x' });
const bytes = require('fs').readFileSync(process.argv[2]);
const d = serializer.deserializeNotebook(new Uint8Array(bytes));
console.log('cells', d.cells.length, d.cells.map(c => c.kind + ':' + c.value.slice(0,30)));
process.exit(0);