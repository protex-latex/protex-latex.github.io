const { Session } = require('../shared/lib/session.js');
const path = require('path');
(async () => {
  const s = new Session(path.join(__dirname, '..', 'shared', 'wlserver.wls'), '', false);
  const show = (t, items) => console.log(t, items.map(i => i.kind + ':' + (i.kind === 'manip' || i.kind === 'frame' ? (() => { const j = JSON.parse(i.data); return JSON.stringify({ id: j.id, ctr: j.controls && j.controls.map(c => c.name + '[' + (c.values ? c.values.join('|') : c.min + '..' + c.max + ' s' + c.step) + ' init ' + c.init + ']'), play: j.play, frame: j.frame.kind + ' ' + j.frame.data.length }); })() : i.data.slice(0, 40))).join(' ; '));
  let t0 = Date.now();
  let r = await s.run('Manipulate[Plot[Sin[a x + b], {x, 0, 6}], {a, 1, 3}, {{b, 0}, 0, Pi, 0.1}]'); show('manip2d', r); console.log(((Date.now() - t0) / 1000).toFixed(1) + 's');
  const id = JSON.parse(r.find(i => i.kind === 'manip').data).id;
  t0 = Date.now(); r = await s.runFrame(id, [2.0, 1.5]); show('frame', r); console.log('frame', ((Date.now() - t0) / 1000).toFixed(2) + 's');
  t0 = Date.now(); r = await s.run('Manipulate[Plot3D[Sin[a x y], {x, 0, 3}, {y, 0, 3}], {a, 1, 3}]'); show('manip3d', r); console.log(((Date.now() - t0) / 1000).toFixed(2) + 's');
  r = await s.run('Manipulate[n^2 + k, {n, 1, 10, 1}, {k, {10, 20, 30}}]'); show('manipText', r);
  r = await s.run('Animate[Plot[Sin[x - t], {x, 0, 6}], {t, 0, 6}]'); show('animate', r);
  r = await s.run('ListAnimate[Table[Plot[Sin[k x], {x, 0, 6}], {k, 1, 3}]]'); show('listanimate', r);
  r = await s.run('Plot3D[Sin[x y], {x, 0, 3}, {y, 0, 3}]'); show('static3d', r);
  r = await s.run('Plot[Sin[x], {x, 0, 6}]'); show('static2d', r);
  r = await s.run('1+1'); show('plain', r);
  s.stop(); process.exit(0);
})().catch((e) => { console.error('ERR', e); process.exit(1); });