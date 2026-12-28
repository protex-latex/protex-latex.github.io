const { activateNotebook } = require('./lib/nbext.js');
const path = require('path');
function activate(context) {
  activateNotebook(context, {
    type: 'mathtex', types: ['mathtex', 'mathtex-nb'], label: 'MathTeX', controllerId: 'mathtex-kernel', alpha: true,
    rendererId: 'mathtex-renderer', configSection: 'mathtex', commandPrefix: 'mathtex',
    serverScript: path.join(__dirname, 'server', 'kernel'),
  });
}
function deactivate() {}
module.exports = { activate, deactivate };