const { activateNotebook } = require('./lib/nbext.js');
const path = require('path');
function activate(context) {
  activateNotebook(context, {
    type: 'mthmtc', types: ['mthmtc', 'mthmtc-nb'], label: 'mthmtc', controllerId: 'mthmtc-kernel', alpha: false,
    rendererId: 'mthmtc-renderer', configSection: 'mthmtc', commandPrefix: 'mthmtc',
    serverScript: path.join(__dirname, 'server', 'kernel'),
  });
}
function deactivate() {}
module.exports = { activate, deactivate };