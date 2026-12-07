// Mathematica が書き出す X3D (Graphics3D) を、画面で回せる小さなメッシュ (JSON) にする。
'use strict';

function b64(typed) { return Buffer.from(typed.buffer, typed.byteOffset, typed.byteLength).toString('base64'); }

// 戻り値: { shapes: [{ c: [r,g,b], a: 不透明度, p: Float32 (x,y,z...) の base64, t: Uint32 三角形の添字の base64, l: Uint32 線分の添字の base64 }], box: [x0,y0,z0,x1,y1,z1] }
function parseX3D(text) {
  const shapes = [];
  const box = [Infinity, Infinity, Infinity, -Infinity, -Infinity, -Infinity];
  const matCache = {};
  const re = /<Shape\b[\s\S]*?<\/Shape>/g;
  let m;
  while ((m = re.exec(text))) {
    const s = m[0];
    // 色: Material (DEF の使い回し USE も)
    let color = [0.8, 0.8, 0.8], alpha = 1;
    const mat = /<Appearance\b([^>]*)>([\s\S]*?)<\/Appearance>|<Appearance\b([^>]*)\/>/.exec(s);
    if (mat) {
      const attrs = mat[1] || mat[3] || '';
      const use = /USE='([^']*)'/.exec(attrs), def = /DEF='([^']*)'/.exec(attrs);
      const mm = /<Material\b([^>]*)\/?>/.exec(mat[2] || '');
      if (mm) {
        const d = /diffuseColor='([^']*)'/.exec(mm[1]);
        if (d) color = d[1].trim().split(/\s+/).map(Number);
        const tr = /transparency='([^']*)'/.exec(mm[1]);
        if (tr) alpha = 1 - Number(tr[1]);
        if (def) matCache[def[1]] = { color, alpha };
      } else if (use && matCache[use[1]]) { color = matCache[use[1]].color; alpha = matCache[use[1]].alpha; }
    }
    const idx = /<IndexedFaceSet\b[^>]*coordIndex='([^']*)'/.exec(s) || /<IndexedLineSet\b[^>]*coordIndex='([^']*)'/.exec(s);
    const pts = /<Coordinate\b[^>]*point='([^']*)'/.exec(s);
    if (!idx || !pts) continue;
    const coords = new Float32Array(pts[1].trim().split(/[\s,]+/).map(Number));
    const cm = /<Color\b[^>]*color='([^']*)'/.exec(s);
    const vcol = cm ? new Float32Array(cm[1].trim().split(/[\s,]+/).map(Number)) : null;
    const faces = [];
    let cur = [];
    for (const tok of idx[1].trim().split(/\s+/)) {
      const v = Number(tok);
      if (v < 0) { if (cur.length) faces.push(cur); cur = []; } else cur.push(v);
    }
    if (cur.length) faces.push(cur);
    const tri = [], lin = [];
    for (const f of faces) {
      if (f.length === 2) lin.push(f[0], f[1]);
      else if (f.length >= 3) for (let k = 1; k + 1 < f.length; k++) tri.push(f[0], f[k], f[k + 1]);
    }
    for (let k = 0; k < coords.length; k += 3) for (let a = 0; a < 3; a++) { const v = coords[k + a]; if (v < box[a]) box[a] = v; if (v > box[a + 3]) box[a + 3] = v; }
    shapes.push({ c: color, a: alpha, p: b64(coords), t: b64(new Uint32Array(tri)), l: b64(new Uint32Array(lin)), cc: vcol ? b64(vcol) : '' });
  }
  if (!shapes.length) return null;
  // 軸の名前と目盛り (ProTeX カーネルが付ける):  <PXAxes names='x|y|z' x='-6 -4 ...' y='...' z='...' font='Times New Roman'/>
  let axes = null;
  const am = /<PXAxes\b([^>]*)\/>/.exec(text);
  if (am) {
    const g = (k) => { const r = new RegExp(k + "='([^']*)'").exec(am[1]); return r ? r[1] : ''; };
    const nums = (k) => g(k).trim().split(/\s+/).filter(Boolean).map(Number);
    axes = { names: g('names').split('|'), ticks: [nums('x'), nums('y'), nums('z')], font: g('font') };
  }
  return { shapes, box, axes };
}
module.exports = { parseX3D };
