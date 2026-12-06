const { activateNotebook } = require('./lib/nbext.js');
const path = require('path');
function activate(context) {
  activateNotebook(context, {
    type: 'mathematica-alpha', label: 'Mathematica α', controllerId: 'mathematica-alpha-kernel', alpha: true,
    configSection: 'mathematicaAlpha', commandPrefix: 'mathematicaAlpha',
    serverScript: path.join(__dirname, 'server', 'wlserver.wls'),
  });
}
function deactivate() {}
module.exports = { activate, deactivate };