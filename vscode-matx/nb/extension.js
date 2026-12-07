const { activateNotebook } = require('./lib/nbext.js');
const path = require('path');
function activate(context) {
  activateNotebook(context, {
    type: 'matx', types: ['matx', 'matx-nb'], label: 'MaTX', controllerId: 'matx-kernel', alpha: false,
    rendererId: 'matx-renderer', configSection: 'matx', commandPrefix: 'matx',
    serverScript: path.join(__dirname, 'server', 'kernel'),
  });
}
function deactivate() {}
module.exports = { activate, deactivate };