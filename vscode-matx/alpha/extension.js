const { activateNotebook } = require('./lib/nbext.js');
const path = require('path');
function activate(context) {
  activateNotebook(context, {
    type: 'matex', types: ['matex', 'matex-nb'], label: 'MaTeX', controllerId: 'matex-kernel', alpha: true,
    rendererId: 'matex-renderer', configSection: 'matex', commandPrefix: 'matex',
    serverScript: path.join(__dirname, 'server', 'kernel'),
  });
}
function deactivate() {}
module.exports = { activate, deactivate };