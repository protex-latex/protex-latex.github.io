const { parseX3D } = require('../shared/lib/x3d.js');
const fs = require('fs'); const path = require('path');
const dir = process.argv[2];
for (const f of ['g1', 'g2', 'g3']) {
  const m = parseX3D(fs.readFileSync(path.join(dir, f + '.x3d'), 'utf8'));
  console.log(f, m ? m.shapes.map((s) => ({ c: s.c.map((v) => +v.toFixed(2)), a: s.a, tris: Buffer.from(s.t, 'base64').length / 12, lines: Buffer.from(s.l, 'base64').length / 8, verts: Buffer.from(s.p, 'base64').length / 12 })) : null, m && m.box.map((v) => +v.toFixed(2)), 'json bytes', m ? JSON.stringify(m).length : 0);
}