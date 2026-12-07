const { Session } = require('../shared/lib/session.js');
const path = require('path');
(async () => {
  const s = new Session(path.join(__dirname, '..', 'shared', 'wlserver.wls'), '', false);
  const T = (t0) => ((Date.now() - t0) / 1000).toFixed(1) + 's';
  let t = Date.now(); console.log('1+1 ->', JSON.stringify((await s.run('1+1')).map(i => i.data)), T(t));
  t = Date.now();
  try { await s.run('Exit[]'); console.log('Exit: 戻った'); } catch (e) { console.log('Exit[] でカーネルが死んだ ->', e.message, T(t)); }
  t = Date.now(); console.log('その後 1+2 ->', JSON.stringify((await s.run('1+2')).map(i => i.data)), '(自動で起動し直し)', T(t));
  t = Date.now();
  try { await s.run('Table[ConstantArray[1, 10^8], {20}]; 5'); console.log('メモリ大量: 戻った'); } catch (e) { console.log('メモリ大量 ->', e.message, T(t)); }
  t = Date.now(); console.log('その後 2+2 ->', JSON.stringify((await s.run('2+2')).map(i => i.data)), T(t));
  // 無限ループ → 中断 (interrupt = 再起動)
  const p = s.run('While[True]').then(() => 'finished', (e) => 'rejected: ' + e.message);
  setTimeout(() => s.restart().catch(() => {}), 3000);
  console.log('無限ループ + 3 秒後に中断 ->', await p);
  t = Date.now(); console.log('その後 3+3 ->', JSON.stringify((await s.run('3+3')).map(i => i.data)), T(t));
  s.stop(); process.exit(0);
})().catch((e) => { console.error('ERR', e); process.exit(1); });