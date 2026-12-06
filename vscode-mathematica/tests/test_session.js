const { Session } = require('../shared/lib/session.js');
const path = require('path');
(async () => {
  const s = new Session(path.join(__dirname, '..', 'shared', 'wlserver.wls'));
  const t0 = Date.now();
  const show = (title, items) => console.log(title, JSON.stringify(items.map(i => ({ kind: i.kind, data: (i.kind === 'png' || i.kind === 'gif') ? i.data.slice(0, 20) + '...(' + i.data.length + ')' : i.data }))));
  show('basic', await s.run('1 + 1\nx = 5;\nx^2\nPrint["hello"]\nIntegrate[x^2, x]'));
  console.log('ms', Date.now() - t0);
  show('plot', await s.run('Plot[Sin[t], {t, 0, 2 Pi}]'));
  show('3d', await s.run('Plot3D[Sin[x y], {x, 0, 3}, {y, 0, 3}]'));
  show('anim', await s.run('Animate[Plot[Sin[x - t], {x, 0, 6}], {t, 0, 6}]'));
  show('err', await s.run('1/0\nFoo[[['));
  s.stop();
})().catch(e => { console.error('ERR', e); process.exit(1); });