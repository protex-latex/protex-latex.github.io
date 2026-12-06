const { Session } = require('../shared/lib/session.js');
const path = require('path');
(async () => {
  const s = new Session(path.join(__dirname, '..', 'shared', 'wlserver.wls'), '', process.argv[2] !== 'nowarm');
  const t0 = Date.now();
  await s.start();
  console.log('READY', ((Date.now() - t0) / 1000).toFixed(1), 's');
  const t1 = Date.now();
  await s.run('1+1');
  console.log('最初のセル (1+1) が返るまで (ウォームアップ待ち込み)', ((Date.now() - t1) / 1000).toFixed(1), 's');
  for (const [n, c] of [['Plot', 'Plot[Sin[x], {x, 0, 6}]'], ['Plot3D', 'Plot3D[Sin[x y], {x, 0, 3}, {y, 0, 3}]']]) {
    const t = Date.now(); await s.run(c); console.log(n, ((Date.now() - t) / 1000).toFixed(2), 's');
  }
  s.stop(); process.exit(0);
})();