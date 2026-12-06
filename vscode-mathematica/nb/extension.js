const { activateNotebook } = require('./lib/nbext.js');
const path = require('path');
function activate(context) {
  activateNotebook(context, {
    type: 'mathematica-nb', label: 'Mathematica', controllerId: 'mathematica-nb-kernel', alpha: false,
    configSection: 'mathematica', commandPrefix: 'mathematica',
    serverScript: path.join(__dirname, 'server', 'wlserver.wls'),
  });
}
function deactivate() {}
module.exports = { activate, deactivate };