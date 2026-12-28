// ノートブックの出力を、画面 (webview) 側で描く:
//   application/x-protex-mesh   : 3D の図 (WebGL)。ドラッグで回す・ホイールで拡大縮小・ダブルクリックで元に戻す。
//   application/x-protex-manip  : Manipulate / Animate / ListAnimate。変数ごとのスライダーと、再生ボタン。つまみを動かすと、カーネルで計算し直す。
const MIME_MESH = 'application/x-protex-mesh';
const MIME_MANIP = 'application/x-protex-manip';

// ---------------------------------------------------------------- 小さな行列の道具 (3x3 は行優先の配列、4x4 は列優先)
const mul3 = (a, b) => { const r = new Array(9); for (let i = 0; i < 3; i++) for (let j = 0; j < 3; j++) r[i * 3 + j] = a[i * 3] * b[j] + a[i * 3 + 1] * b[3 + j] + a[i * 3 + 2] * b[6 + j]; return r; };
const rotX = (t) => { const c = Math.cos(t), s = Math.sin(t); return [1, 0, 0, 0, c, -s, 0, s, c]; };
const rotY = (t) => { const c = Math.cos(t), s = Math.sin(t); return [c, 0, s, 0, 1, 0, -s, 0, c]; };
const norm3 = (v) => { const l = Math.hypot(v[0], v[1], v[2]) || 1; return [v[0] / l, v[1] / l, v[2] / l]; };
const cross = (a, b) => [a[1] * b[2] - a[2] * b[1], a[2] * b[0] - a[0] * b[2], a[0] * b[1] - a[1] * b[0]];
// Mathematica の既定の視点 {1.3, -2.4, 2} から見る向き
function initialRotation() {
  const f = norm3([1.3, -2.4, 2]);
  const r = norm3(cross([0, 0, 1], f));
  const u = cross(f, r);
  return [r[0], r[1], r[2], u[0], u[1], u[2], f[0], f[1], f[2]];
}
function perspective(fovy, aspect, near, far) {
  const f = 1 / Math.tan(fovy / 2), nf = 1 / (near - far);
  return [f / aspect, 0, 0, 0, 0, f, 0, 0, 0, 0, (far + near) * nf, -1, 0, 0, 2 * far * near * nf, 0];
}
const b64ToBytes = (s) => { const bin = atob(s); const u = new Uint8Array(bin.length); for (let i = 0; i < bin.length; i++) u[i] = bin.charCodeAt(i); return u; };

// ---------------------------------------------------------------- 3D の表示
function createViewer(opts) {
  const W = (opts && opts.width) || 520, H = (opts && opts.height) || 420;
  const wrap = document.createElement('div');
  wrap.style.cssText = 'position:relative;display:inline-block;line-height:0;';
  const canvas = document.createElement('canvas');
  canvas.width = W * 2; canvas.height = H * 2;           // 2 倍で描いて、くっきり見せる
  canvas.style.cssText = `width:${W}px;height:${H}px;background:#fff;border:1px solid #888;border-radius:4px;touch-action:none;cursor:grab;`;
  const legend = document.createElement('div');
  legend.style.cssText = 'position:absolute;left:6px;top:4px;font:11px monospace;color:#333;line-height:1.3;pointer-events:none;white-space:pre;';
  const hint = document.createElement('div');
  hint.textContent = 'ドラッグ: 回す / クリックしてホイール (または Ctrl+ホイール): 拡大縮小 / ダブルクリック: 元に戻す';
  hint.style.cssText = 'position:absolute;right:6px;bottom:4px;font:10px sans-serif;color:#777;line-height:1.2;pointer-events:none;';
  wrap.append(canvas, legend, hint);
  const gl = canvas.getContext('webgl', { antialias: true, alpha: false });
  const view = { el: wrap, setMesh() {}, dispose() {} };
  if (!gl) { wrap.textContent = '(この環境では WebGL が使えないため、3D を表示できません)'; return view; }

  const compile = (type, src) => { const s = gl.createShader(type); gl.shaderSource(s, src); gl.compileShader(s); if (!gl.getShaderParameter(s, gl.COMPILE_STATUS)) throw new Error(gl.getShaderInfoLog(s)); return s; };
  const program = (vs, fs) => { const p = gl.createProgram(); gl.attachShader(p, compile(gl.VERTEX_SHADER, vs)); gl.attachShader(p, compile(gl.FRAGMENT_SHADER, fs)); gl.linkProgram(p); if (!gl.getProgramParameter(p, gl.LINK_STATUS)) throw new Error(gl.getProgramInfoLog(p)); return p; };
  const litProg = program(
    'attribute vec3 aPos; attribute vec3 aNor; attribute vec3 aCol; uniform mat4 uP; uniform mat3 uR; uniform vec3 uC; uniform float uS; uniform float uD; varying vec3 vN; varying vec3 vCol;' +
    'void main(){ vCol = aCol; vec3 p = uR * ((aPos - uC) * uS); vN = uR * aNor; gl_Position = uP * vec4(p.x, p.y, p.z - uD, 1.0); }',
    'precision mediump float; uniform vec4 uColor; uniform float uUseCol; varying vec3 vN; varying vec3 vCol;' +
    'void main(){ vec3 n = normalize(vN); float d = abs(dot(n, normalize(vec3(0.35, 0.45, 0.85)))); float d2 = abs(dot(n, normalize(vec3(-0.6, -0.2, 0.5)))); float l = 0.32 + 0.62 * d + 0.18 * d2; vec3 base = uUseCol > 0.5 ? vCol : uColor.rgb; gl_FragColor = vec4(base * min(l, 1.15) + 0.08 * pow(d, 24.0), uColor.a); }');
  const lineProg = program(
    'attribute vec3 aPos; uniform mat4 uP; uniform mat3 uR; uniform vec3 uC; uniform float uS; uniform float uD;' +
    'void main(){ vec3 p = uR * ((aPos - uC) * uS); gl_Position = uP * vec4(p.x, p.y, p.z - uD, 1.0); }',
    'precision mediump float; uniform vec4 uColor; void main(){ gl_FragColor = uColor; }');

  let R = initialRotation(), zoom = 1, center = [0, 0, 0], scale = 1, items = [], box = null;
  const buf = (data, target) => { const b = gl.createBuffer(); gl.bindBuffer(target, b); gl.bufferData(target, data, gl.STATIC_DRAW); return b; };

  view.setMesh = (mesh) => {
    for (const it of items) for (const b of it.bufs) gl.deleteBuffer(b);
    items = [];
    box = mesh.box;
    center = [(box[0] + box[3]) / 2, (box[1] + box[4]) / 2, (box[2] + box[5]) / 2];
    const ext = Math.max(box[3] - box[0], box[4] - box[1], box[5] - box[2]) || 1;
    scale = 2 / ext;
    for (const sh of mesh.shapes) {
      const pos = new Float32Array(b64ToBytes(sh.p).buffer);
      const tri = new Uint32Array(b64ToBytes(sh.t).buffer);
      const lin = new Uint32Array(b64ToBytes(sh.l).buffer);
      if (tri.length) {
        // 位置が同じ頂点は、法線を平均して、なめらかに見せる
        const key = (i) => Math.round(pos[3 * i] * 1e4) + ',' + Math.round(pos[3 * i + 1] * 1e4) + ',' + Math.round(pos[3 * i + 2] * 1e4);
        const acc = new Map();
        const fn = new Float32Array(tri.length);
        for (let k = 0; k < tri.length; k += 3) {
          const a = tri[k], b = tri[k + 1], c = tri[k + 2];
          const ux = pos[3 * b] - pos[3 * a], uy = pos[3 * b + 1] - pos[3 * a + 1], uz = pos[3 * b + 2] - pos[3 * a + 2];
          const vx = pos[3 * c] - pos[3 * a], vy = pos[3 * c + 1] - pos[3 * a + 1], vz = pos[3 * c + 2] - pos[3 * a + 2];
          const nx = uy * vz - uz * vy, ny = uz * vx - ux * vz, nz = ux * vy - uy * vx;
          fn[k] = nx; fn[k + 1] = ny; fn[k + 2] = nz;
          for (const i of [a, b, c]) { const kk = key(i); const e = acc.get(kk) || [0, 0, 0]; e[0] += nx; e[1] += ny; e[2] += nz; acc.set(kk, e); }
        }
        const P = new Float32Array(tri.length * 3), N = new Float32Array(tri.length * 3), Cc = new Float32Array(tri.length * 3);
        const vc = sh.cc ? new Float32Array(b64ToBytes(sh.cc).buffer) : null;
        for (let k = 0; k < tri.length; k++) {
          const i = tri[k];
          const e = acc.get(key(i));
          const l = Math.hypot(e[0], e[1], e[2]) || 1;
          P[3 * k] = pos[3 * i]; P[3 * k + 1] = pos[3 * i + 1]; P[3 * k + 2] = pos[3 * i + 2];
          N[3 * k] = e[0] / l; N[3 * k + 1] = e[1] / l; N[3 * k + 2] = e[2] / l;
          if (vc) { Cc[3 * k] = vc[3 * i]; Cc[3 * k + 1] = vc[3 * i + 1]; Cc[3 * k + 2] = vc[3 * i + 2]; }
        }
        items.push({ type: 'tri', color: sh.c, alpha: sh.a, n: tri.length, useCol: !!vc, bufs: [buf(P, gl.ARRAY_BUFFER), buf(N, gl.ARRAY_BUFFER), buf(Cc, gl.ARRAY_BUFFER)] });
      }
      if (lin.length) {
        const P = new Float32Array(lin.length * 3);
        for (let k = 0; k < lin.length; k++) { const i = lin[k]; P[3 * k] = pos[3 * i]; P[3 * k + 1] = pos[3 * i + 1]; P[3 * k + 2] = pos[3 * i + 2]; }
        items.push({ type: 'line', color: sh.c, alpha: sh.a, n: lin.length, bufs: [buf(P, gl.ARRAY_BUFFER)] });
      }
    }
    // 外枠 (箱)
    const [x0, y0, z0, x1, y1, z1] = box;
    const cs = [[x0, y0, z0], [x1, y0, z0], [x1, y1, z0], [x0, y1, z0], [x0, y0, z1], [x1, y0, z1], [x1, y1, z1], [x0, y1, z1]];
    const edges = [[0, 1], [1, 2], [2, 3], [3, 0], [4, 5], [5, 6], [6, 7], [7, 4], [0, 4], [1, 5], [2, 6], [3, 7]];
    const P = new Float32Array(edges.length * 6);
    edges.forEach(([a, b], k) => { P.set(cs[a], k * 6); P.set(cs[b], k * 6 + 3); });
    items.push({ type: 'line', color: [0.45, 0.45, 0.45], alpha: 1, n: edges.length * 2, bufs: [buf(P, gl.ARRAY_BUFFER)], box: true });
    const f = (v) => (Math.abs(v) >= 1000 || (Math.abs(v) < 0.01 && v !== 0) ? v.toExponential(1) : String(+v.toPrecision(3)));
    axesInfo = mesh.axes || null;
    legend.textContent = `x ${f(box[0])} … ${f(box[3])}\ny ${f(box[1])} … ${f(box[4])}\nz ${f(box[2])} … ${f(box[5])}`;
    draw();
  };

  function draw() {
    if (!items.length) return;
    gl.viewport(0, 0, canvas.width, canvas.height);
    gl.clearColor(1, 1, 1, 1);
    gl.clear(gl.COLOR_BUFFER_BIT | gl.DEPTH_BUFFER_BIT);
    gl.enable(gl.DEPTH_TEST);
    gl.enable(gl.BLEND); gl.blendFunc(gl.SRC_ALPHA, gl.ONE_MINUS_SRC_ALPHA);
    const P = perspective(0.62, W / H, 0.1, 60);
    const d = 5.2 / zoom;
    const order = items.slice().sort((a, b) => (a.alpha < 1) - (b.alpha < 1));
    for (const it of order) {
      const prog = it.type === 'tri' ? litProg : lineProg;
      gl.useProgram(prog);
      gl.uniformMatrix4fv(gl.getUniformLocation(prog, 'uP'), false, new Float32Array(P));
      gl.uniformMatrix3fv(gl.getUniformLocation(prog, 'uR'), false, new Float32Array([R[0], R[3], R[6], R[1], R[4], R[7], R[2], R[5], R[8]]));
      gl.uniform3fv(gl.getUniformLocation(prog, 'uC'), new Float32Array(center));
      gl.uniform1f(gl.getUniformLocation(prog, 'uS'), scale);
      gl.uniform1f(gl.getUniformLocation(prog, 'uD'), d);
      gl.uniform4f(gl.getUniformLocation(prog, 'uColor'), it.color[0], it.color[1], it.color[2], it.alpha);
      gl.depthMask(it.alpha >= 1);
      const ap = gl.getAttribLocation(prog, 'aPos');
      gl.bindBuffer(gl.ARRAY_BUFFER, it.bufs[0]); gl.enableVertexAttribArray(ap); gl.vertexAttribPointer(ap, 3, gl.FLOAT, false, 0, 0);
      if (it.type === 'tri') {
        const an = gl.getAttribLocation(prog, 'aNor');
        gl.bindBuffer(gl.ARRAY_BUFFER, it.bufs[1]); gl.enableVertexAttribArray(an); gl.vertexAttribPointer(an, 3, gl.FLOAT, false, 0, 0);
        const ac = gl.getAttribLocation(prog, 'aCol');
        gl.bindBuffer(gl.ARRAY_BUFFER, it.bufs[2]); gl.enableVertexAttribArray(ac); gl.vertexAttribPointer(ac, 3, gl.FLOAT, false, 0, 0);
        gl.uniform1f(gl.getUniformLocation(prog, 'uUseCol'), it.useCol ? 1 : 0);
        gl.drawArrays(gl.TRIANGLES, 0, it.n);
      } else gl.drawArrays(gl.LINES, 0, it.n);
    }
    gl.depthMask(true);
    drawLabels();
  }
  // 軸の目盛りの数字と軸の名前を、上に重ねた 2D の絵で描く (mesh.axes があるとき)
  const lab = document.createElement('canvas');
  lab.width = W * 2; lab.height = H * 2;
  lab.style.cssText = `position:absolute;left:1px;top:1px;width:${W}px;height:${H}px;pointer-events:none;`;
  wrap.insertBefore(lab, legend);
  let axesInfo = null;
  function project(v) {
    const dx = (v[0] - center[0]) * scale, dy = (v[1] - center[1]) * scale, dz = (v[2] - center[2]) * scale;
    const x = R[0] * dx + R[1] * dy + R[2] * dz, y = R[3] * dx + R[4] * dy + R[5] * dz, z = R[6] * dx + R[7] * dy + R[8] * dz - 5.2 / zoom;
    const P = perspective(0.62, W / H, 0.1, 60);
    const cx = P[0] * x, cy = P[5] * y, cw = -z;
    return [(cx / cw * 0.5 + 0.5) * W, (1 - (cy / cw * 0.5 + 0.5)) * H];
  }
  function drawLabels() {
    const c = lab.getContext('2d');
    c.setTransform(2, 0, 0, 2, 0, 0);
    c.clearRect(0, 0, W, H);
    if (!axesInfo || !box) return;
    const [x0, y0, z0, x1, y1, z1] = box;
    const mid = project(center);
    const fam = `"${axesInfo.font || 'Times New Roman'}", serif`;
    const lo = [x0, y0, z0], hi = [x1, y1, z1];
    const pick = (k) => {
      // その軸に沿う 4 本の辺のうち、画面でいちばん下 (z 軸は左) にくるものを選ぶ
      const o = [0, 1, 2].filter((i) => i !== k);
      let best = null;
      for (const a of [0, 1]) for (const b of [0, 1]) {
        const base = [0, 0, 0]; base[o[0]] = a ? hi[o[0]] : lo[o[0]]; base[o[1]] = b ? hi[o[1]] : lo[o[1]];
        const p = base.slice(); p[k] = (lo[k] + hi[k]) / 2;
        const s = project(p);
        const score = k === 2 ? -s[0] : s[1];
        if (!best || score > best.score) best = { base, score };
      }
      return best.base;
    };
    for (let k = 0; k < 3; k++) {
      const base = pick(k);
      const ticks = axesInfo.ticks[k] || [];
      c.font = `11px ${fam}`; c.fillStyle = '#222'; c.strokeStyle = '#333'; c.lineWidth = 0.8; c.textAlign = 'center'; c.textBaseline = 'middle';
      const away = (s) => { const dx = s[0] - mid[0], dy = s[1] - mid[1], l = Math.hypot(dx, dy) || 1; return [dx / l, dy / l]; };
      for (const t of ticks) {
        if (t < lo[k] - 1e-9 || t > hi[k] + 1e-9) continue;
        const p = base.slice(); p[k] = t;
        const s = project(p), u = away(s);
        c.beginPath(); c.moveTo(s[0], s[1]); c.lineTo(s[0] + u[0] * 4, s[1] + u[1] * 4); c.stroke();
        c.fillText(String(+t.toPrecision(6)), s[0] + u[0] * 14, s[1] + u[1] * 14);
      }
      const m = base.slice(); m[k] = (lo[k] + hi[k]) / 2;
      const sm = project(m), um = away(sm);
      const name = axesInfo.names[k];
      if (name) { c.font = `italic 14px ${fam}`; c.fillText(name, sm[0] + um[0] * 34, sm[1] + um[1] * 34); }
    }
  }
  view.draw = draw;
  view.rotateBy = (dx, dy) => { R = mul3(rotX(dy), mul3(rotY(dx), R)); draw(); };
  view.zoomBy = (f) => { zoom = Math.min(20, Math.max(0.2, zoom * f)); draw(); };
  view.reset = () => { R = initialRotation(); zoom = 1; draw(); };
  view.state = () => ({ R: R.slice(), zoom });

  let drag = null;
  canvas.addEventListener('pointerdown', (e) => { drag = { x: e.clientX, y: e.clientY }; canvas.setPointerCapture(e.pointerId); canvas.style.cursor = 'grabbing'; e.preventDefault(); e.stopPropagation(); });
  canvas.addEventListener('pointermove', (e) => { if (!drag) return; view.rotateBy((e.clientX - drag.x) * 0.012, (e.clientY - drag.y) * 0.012); drag = { x: e.clientX, y: e.clientY }; e.preventDefault(); e.stopPropagation(); });
  const up = (e) => { drag = null; canvas.style.cursor = 'grab'; };
  canvas.addEventListener('pointerup', up); canvas.addEventListener('pointercancel', up);
  let activeUntil = 0;
  canvas.addEventListener('pointerdown', () => { activeUntil = Date.now() + 4000; });
  canvas.addEventListener('pointerleave', () => { activeUntil = 0; });
  canvas.addEventListener('wheel', (e) => { if (Date.now() > activeUntil && !e.ctrlKey) return; activeUntil = Date.now() + 4000; view.zoomBy(Math.exp(-e.deltaY * 0.0015)); e.preventDefault(); e.stopPropagation(); }, { passive: false });
  canvas.addEventListener('dblclick', (e) => { view.reset(); e.stopPropagation(); });
  return view;
}

// ---------------------------------------------------------------- Manipulate / Animate
function createManipulate(data, ctx, onDispose) {
  const root = document.createElement('div');
  root.style.cssText = 'font:13px sans-serif;padding:6px;border:1px solid #bbb;border-radius:6px;display:inline-block;max-width:100%;';
  const stage = document.createElement('div');
  stage.style.cssText = 'min-height:120px;margin-bottom:6px;';
  const panel = document.createElement('div');
  root.append(stage, panel);
  let viewer = null, img = null, pre = null;
  const values = data.controls.map((c) => c.init);
  const canSend = !!(ctx && ctx.postMessage);
  let waiting = false, dirty = false, timer = null;

  function show(frame) {
    if (!frame) return;
    if (frame.kind === 'mesh') {
      if (!viewer) { viewer = createViewer(); }
      if (viewer.el.parentNode !== stage) { stage.textContent = ''; stage.appendChild(viewer.el); img = null; pre = null; }
      viewer.setMesh(frame.mesh);
    } else if (frame.kind === 'png') {
      if (!img) { img = document.createElement('img'); img.style.cssText = 'max-width:100%;display:block;'; stage.textContent = ''; stage.appendChild(img); viewer = null; pre = null; }
      img.src = 'data:image/png;base64,' + frame.data;
    } else if (frame.kind === 'text') {
      if (!pre) { pre = document.createElement('pre'); pre.style.cssText = 'margin:0;font:14px monospace;'; stage.textContent = ''; stage.appendChild(pre); viewer = null; img = null; }
      pre.textContent = frame.data;
    }
  }
  function request() {
    if (!canSend) return;
    if (waiting) { dirty = true; return; }
    waiting = true; dirty = false;
    ctx.postMessage({ type: 'frame', id: data.id, values: values.slice() });
  }
  function onFrame(frame, error) {
    waiting = false;
    if (error) { stage.title = error; } else show(frame);
    if (dirty) request();
  }
  data.controls.forEach((c, k) => {
    // 特別なつまみ: 2 次元の点 (Locator)・チェックボックス・選択肢
    if (c.kind === 'locator' || (c.values && c.values.length && c.values.every((v) => typeof v !== 'number'))) {
      const row0 = document.createElement('div');
      row0.style.cssText = 'display:flex;align-items:center;gap:8px;margin:2px 0;';
      const nm = document.createElement('span'); nm.style.cssText = 'min-width:60px;font-family:monospace;'; nm.textContent = c.name;
      row0.appendChild(nm);
      if (c.kind === 'locator') {
        const S = 160;
        const pad = document.createElement('div');
        pad.style.cssText = `position:relative;width:${S}px;height:${S}px;border:1px solid #888;background:#f7f7f7;touch-action:none;`;
        const dot = document.createElement('div'); dot.style.cssText = 'position:absolute;width:12px;height:12px;margin:-6px 0 0 -6px;border-radius:50%;background:#d33;border:1px solid #700;cursor:grab;';
        const lab = document.createElement('span'); lab.style.cssText = 'font:11px monospace;';
        pad.appendChild(dot);
        const place = (v) => { dot.style.left = ((v[0] - c.min[0]) / (c.max[0] - c.min[0]) * S) + 'px'; dot.style.top = ((1 - (v[1] - c.min[1]) / (c.max[1] - c.min[1])) * S) + 'px'; lab.textContent = '{' + (+v[0].toPrecision(3)) + ', ' + (+v[1].toPrecision(3)) + '}'; };
        place(c.init);
        let dr = false;
        const move = (e) => { const r = pad.getBoundingClientRect(); const fx = Math.min(1, Math.max(0, (e.clientX - r.left) / S)), fy = Math.min(1, Math.max(0, (e.clientY - r.top) / S)); const v = [c.min[0] + fx * (c.max[0] - c.min[0]), c.min[1] + (1 - fy) * (c.max[1] - c.min[1])]; values[k] = v; place(v); request(); };
        pad.addEventListener('pointerdown', (e) => { dr = true; pad.setPointerCapture(e.pointerId); move(e); e.preventDefault(); e.stopPropagation(); });
        pad.addEventListener('pointermove', (e) => { if (dr) { move(e); e.stopPropagation(); } });
        pad.addEventListener('pointerup', () => { dr = false; });
        row0.append(pad, lab);
      } else if (c.values.length === 2 && c.values.every((v) => typeof v === 'boolean')) {
        const cb = document.createElement('input'); cb.type = 'checkbox'; cb.checked = !!c.init;
        cb.addEventListener('change', () => { values[k] = cb.checked; request(); });
        cb.addEventListener('pointerdown', (e) => e.stopPropagation());
        row0.appendChild(cb);
      } else {
        const sel = document.createElement('select');
        c.values.forEach((v) => { const o = document.createElement('option'); o.textContent = String(v); o.value = String(v); sel.appendChild(o); });
        sel.value = String(c.init);
        sel.addEventListener('change', () => { values[k] = c.values[sel.selectedIndex]; request(); });
        sel.addEventListener('pointerdown', (e) => e.stopPropagation());
        row0.appendChild(sel);
      }
      panel.appendChild(row0);
      c.__set = (v) => { values[k] = v; };
      return;
    }
    const row = document.createElement('div');
    row.style.cssText = 'display:flex;align-items:center;gap:8px;margin:2px 0;';
    const name = document.createElement('span'); name.style.cssText = 'min-width:60px;font-family:monospace;';
    const input = document.createElement('input'); input.type = 'range'; input.style.cssText = 'flex:1;min-width:180px;';
    const fmt = (v) => (typeof v === 'number' ? String(+v.toPrecision(4)) : String(v));
    if (c.values) { input.min = 0; input.max = c.values.length - 1; input.step = 1; input.value = Math.max(0, c.values.findIndex((v) => v === c.init)); }
    else { input.min = c.min; input.max = c.max; input.step = c.step > 0 ? c.step : (c.max - c.min) / 100; input.value = c.init; }
    name.textContent = c.name + ' = ' + fmt(c.init);
    input.addEventListener('input', () => { const v = c.values ? c.values[Number(input.value)] : Number(input.value); values[k] = v; name.textContent = c.name + ' = ' + fmt(v); request(); });
    input.addEventListener('pointerdown', (e) => e.stopPropagation());
    row.append(name, input); panel.appendChild(row);
    c.__set = (v) => { values[k] = v; input.value = c.values ? Math.max(0, c.values.findIndex((x) => x === v)) : v; name.textContent = c.name + ' = ' + fmt(v); };
  });
  if (data.play && data.controls.length) {
    const c = data.controls[0];
    const bar = document.createElement('div'); bar.style.cssText = 'margin-top:4px;display:flex;gap:8px;align-items:center;';
    const btn = document.createElement('button'); btn.textContent = '▶ 再生'; btn.style.cssText = 'padding:2px 10px;';
    const speed = document.createElement('select');
    for (const [label, ms] of [['ふつう', 120], ['ゆっくり', 300], ['速い', 50]]) { const o = document.createElement('option'); o.textContent = label; o.value = ms; speed.appendChild(o); }
    bar.append(btn, speed); panel.appendChild(bar);
    const step = () => {
      if (waiting) return;
      let v;
      if (c.values) { const i = (c.values.findIndex((x) => x === values[0]) + 1) % c.values.length; v = c.values[i]; }
      else { const st = c.step > 0 ? c.step : (c.max - c.min) / 60; v = values[0] + st; if (v > c.max + 1e-9) v = c.min; }
      c.__set(v); request();
    };
    const stop = () => { if (timer) { clearInterval(timer); timer = null; } btn.textContent = '▶ 再生'; };
    btn.addEventListener('click', () => { if (timer) stop(); else { btn.textContent = '❚❚ 停止'; timer = setInterval(step, Number(speed.value)); } });
    speed.addEventListener('change', () => { if (timer) { clearInterval(timer); timer = setInterval(step, Number(speed.value)); } });
  }
  if (!canSend) { const n = document.createElement('div'); n.textContent = '(この画面では、つまみを動かしても計算し直せません。最初の 1 コマだけを表示しています)'; n.style.cssText = 'color:#a60;font-size:11px;'; panel.appendChild(n); }
  show(data.frame);
  return { el: root, onFrame, dispose() { if (timer) clearInterval(timer); onDispose && onDispose(); } };
}

// ---------------------------------------------------------------- 入口
export function activate(ctx) {
  const manips = new Map();         // カーネル側の id -> そのつまみの画面
  const disposables = new Map();    // 出力の id -> 後始末
  if (ctx && ctx.onDidReceiveMessage) {
    ctx.onDidReceiveMessage((m) => {
      if (!m || m.type !== 'frame') return;
      const list = manips.get(m.id);
      if (list) for (const mp of list) mp.onFrame(m.frame, m.error);
    });
  }
  return {
    renderOutputItem(item, element) {
      element.textContent = '';
      const data = item.json();
      if (item.mime === MIME_MESH) {
        const v = createViewer();
        element.appendChild(v.el);
        v.setMesh(data);
        element.__viewer = v;
        return;
      }
      if (item.mime === MIME_MANIP) {
        const mp = createManipulate(data, ctx, () => { const l = manips.get(data.id) || []; manips.set(data.id, l.filter((x) => x !== mp)); });
        const l = manips.get(data.id) || []; l.push(mp); manips.set(data.id, l);
        disposables.set(item.id, () => mp.dispose());
        element.appendChild(mp.el);
      }
    },
    disposeOutputItem(id) {
      if (id === undefined) { for (const d of disposables.values()) d(); disposables.clear(); return; }
      const d = disposables.get(id); if (d) { d(); disposables.delete(id); }
    },
  };
}
// 試験用 (ブラウザで直接読み込んで試す)
export { createViewer, createManipulate };

