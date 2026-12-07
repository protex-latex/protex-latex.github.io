// TeX の数式の書き方で書いた Mathematica (Mathematica α) を、Wolfram 言語に直す。
//   \int_{0}^{1} x^2 \, dx  →  Integrate[x^2, {x, 0, 1}]     \frac{d}{dx} x^3  →  D[x^3, x]     \lim_{x \to 0} \frac{\sin x}{x}  →  Limit[...]
//   \mathrm{plot}(\sin(x), x, 0, 2\pi)  →  Plot[Sin[x], {x, 0, 2 Pi}]     \begin{pmatrix} a & b \\ c & d \end{pmatrix}  →  {{a, b}, {c, d}}
// Wolfram 言語の書き方 (Plot[Sin[x], {x, 0, 1}]) も、そのまま混ぜて書ける。
'use strict';

const MATHFN = {
  sin: 'Sin', cos: 'Cos', tan: 'Tan', cot: 'Cot', sec: 'Sec', csc: 'Csc', sinh: 'Sinh', cosh: 'Cosh', tanh: 'Tanh', coth: 'Coth',
  arcsin: 'ArcSin', arccos: 'ArcCos', arctan: 'ArcTan', arccot: 'ArcCot', arcsinh: 'ArcSinh', arccosh: 'ArcCosh', arctanh: 'ArcTanh',
  exp: 'Exp', ln: 'Log', log: 'Log', lg: 'Log10', abs: 'Abs', sgn: 'Sign', det: 'Det', gcd: 'GCD', lcm: 'LCM', max: 'Max', min: 'Min',
  floor: 'Floor', ceil: 'Ceiling', erf: 'Erf', gamma: 'Gamma', deg: 'Degree',
};
const NAMEMAP = {
  dsolve: 'DSolve', ndsolve: 'NDSolve', nsolve: 'NSolve', nintegrate: 'NIntegrate', findroot: 'FindRoot', listplot: 'ListPlot', listlineplot: 'ListLinePlot',
  parametricplot: 'ParametricPlot', contourplot: 'ContourPlot', densityplot: 'DensityPlot', plot3d: 'Plot3D', polarplot: 'PolarPlot', regionplot: 'RegionPlot',
  listanimate: 'ListAnimate', fullsimplify: 'FullSimplify', tomatrix: 'ToMatrix', matrixform: 'MatrixForm', eigenvalues: 'Eigenvalues', eigenvectors: 'Eigenvectors',
  linearsolve: 'LinearSolve', inverse: 'Inverse', transpose: 'Transpose', matrixpower: 'MatrixPower', rowreduce: 'RowReduce', dsolvevalue: 'DSolveValue',
  taylorseries: 'Series', series: 'Series', solve: 'Solve', simplify: 'Simplify', expand: 'Expand', factor: 'Factor', integrate: 'Integrate', limit: 'Limit', table: 'Table',
  sum: 'Sum', product: 'Product', plot: 'Plot', animate: 'Animate', manipulate: 'Manipulate', graphics3d: 'Graphics3D', show: 'Show', nminimize: 'NMinimize', nmaximize: 'NMaximize',
  minimize: 'Minimize', maximize: 'Maximize', reduce: 'Reduce', apart: 'Apart', together: 'Together', cancel: 'Cancel', n: 'N', d: 'D', sqrt: 'Sqrt', range: 'Range',
};
const ITER = new Set(['Plot', 'Plot3D', 'ParametricPlot', 'ContourPlot', 'DensityPlot', 'PolarPlot', 'RegionPlot', 'Table', 'Sum', 'Product', 'Animate', 'Manipulate',
  'NIntegrate', 'Integrate', 'Do', 'ParametricPlot3D', 'ContourPlot3D', 'LogPlot', 'ListPlot', 'Array']);
const GREEK = { alpha: 'Alpha', beta: 'Beta', gamma: 'Gamma', delta: 'Delta', epsilon: 'Epsilon', varepsilon: 'Epsilon', zeta: 'Zeta', eta: 'Eta', theta: 'Theta', iota: 'Iota', kappa: 'Kappa',
  lambda: 'Lambda', mu: 'Mu', nu: 'Nu', xi: 'Xi', rho: 'Rho', sigma: 'Sigma', tau: 'Tau', phi: 'Phi', varphi: 'Phi', chi: 'Chi', psi: 'Psi', omega: 'Omega' };

function mapName(w) {
  if (MATHFN[w]) return MATHFN[w];
  if (NAMEMAP[w]) return NAMEMAP[w];
  if (/^[a-z]/.test(w) && w.length > 1) return w[0].toUpperCase() + w.slice(1);
  return w;
}

// ---------------------------------------------------------------- 字句
function lex(src) {
  const T = [];
  let i = 0;
  const n = src.length;
  while (i < n) {
    const c = src[i];
    if (c === '\n') { T.push({ t: 'nl' }); i++; continue; }
    if (/\s/.test(c)) { i++; continue; }
    if (c === '(' && src[i + 1] === '*') { const e = src.indexOf('*)', i + 2); i = e < 0 ? n : e + 2; continue; }
    if (c === '"') {
      let j = i + 1;
      while (j < n && src[j] !== '"') { if (src[j] === '\\') j++; j++; }
      T.push({ t: 'str', v: src.slice(i, j + 1) }); i = j + 1; continue;
    }
    if (c === '\\') {
      const m = /^\\([A-Za-z]+)/.exec(src.slice(i, i + 40));
      if (m) { T.push({ t: 'cmd', v: m[1] }); i += m[0].length; continue; }
      const d = src[i + 1];
      if (d === '{' || d === '}') { T.push({ t: 'p', v: d === '{' ? '\\{' : '\\}' }); i += 2; continue; }
      if (d === '\\') { T.push({ t: 'p', v: '\\\\' }); i += 2; continue; }
      i += 2; continue;                                      // \, \; \! \: など
    }
    const num = /^(\d+\.?\d*|\.\d+)/.exec(src.slice(i, i + 40));
    if (num) { T.push({ t: 'num', v: num[0] }); i += num[0].length; continue; }
    const id = /^[A-Za-z$][A-Za-z0-9$]*/.exec(src.slice(i, i + 80));
    if (id) { T.push({ t: 'id', v: id[0], sp: i > 0 && /\s/.test(src[i - 1]) }); i += id[0].length; continue; }
    const op = /^(:=|==|!=|<=|>=|&&|\|\||->|:>|\/\.|\/\/|;;|\[\[|\]\]|[-+*\/^=<>!&|.:;@#%~?,()[\]{}_'])/.exec(src.slice(i, i + 3));
    if (op) { T.push({ t: 'p', v: op[0], sp: i > 0 && /\s/.test(src[i - 1]) }); i += op[0].length; continue; }
    T.push({ t: 'p', v: c }); i++;
  }
  return T;
}

class Translator {
  constructor(functions) { this.functions = functions || new Set(); }

  translate(src) {
    const toks = lex(src);
    // 文に分ける (深さ 0 の ; と改行)
    const stmts = [];
    let cur = [], depth = 0;
    for (const t of toks) {
      if (t.t === 'p') {
        if ('([{\\{'.includes(t.v) && t.v !== '\\}') depth++;
        if (t.v === '[[') depth += 2;
        if (')]}\\}'.includes(t.v) && t.v.length >= 1 && t.v !== '\\{') depth--;
        if (t.v === ']]') depth -= 2;
        if (t.v === ';' && depth === 0) { stmts.push({ toks: cur, semi: true }); cur = []; continue; }
      }
      if (t.t === 'nl') { if (depth <= 0) { if (cur.length) stmts.push({ toks: cur, semi: false }); cur = []; } continue; }
      cur.push(t);
    }
    if (cur.length) stmts.push({ toks: cur, semi: false });
    const out = [];
    for (const s of stmts) {
      if (!s.toks.length) { continue; }
      out.push(this.statement(s.toks) + (s.semi ? ';' : ''));
    }
    return out.join('\n');
  }

  statement(toks) {
    // 深さ 0 の = / := を探す
    let depth = 0, idx = -1, op = null;
    for (let k = 0; k < toks.length; k++) {
      const t = toks[k];
      if (t.t === 'p') {
        if ('([{'.includes(t.v) || t.v === '\\{' || t.v === '[[') depth++;
        else if (')]}'.includes(t.v) || t.v === '\\}' || t.v === ']]') depth--;
        else if (depth === 0 && (t.v === '=' || t.v === ':=')) { idx = k; op = t.v; break; }
      } else if (t.t === 'cmd' && t.v === 'begin') depth++;
      else if (t.t === 'cmd' && t.v === 'end') depth--;
    }
    if (idx < 0) return new P(toks, this).expr();
    const lhs = toks.slice(0, idx), rhs = toks.slice(idx + 1);
    // 関数の定義: f(x, y) = ...  →  f[x_, y_] = ...
    if (lhs.length >= 4 && lhs[0].t === 'id' && lhs[1].t === 'p' && lhs[1].v === '(' && lhs[lhs.length - 1].v === ')') {
      const inner = lhs.slice(2, -1);
      const names = inner.filter((t) => t.t === 'id').map((t) => t.v);
      if (inner.every((t) => t.t === 'id' || (t.t === 'p' && t.v === ','))) {
        this.functions.add(lhs[0].v);
        return lhs[0].v + '[' + names.map((v) => v + '_').join(', ') + '] ' + (op === ':=' ? ':=' : ':=') + ' ' + new P(rhs, this).expr();
      }
    }
    return new P(lhs, this).expr() + ' ' + op + ' ' + new P(rhs, this).expr();
  }
}

class P {
  constructor(toks, tr) { this.toks = toks.filter((t) => t.t !== 'nl'); this.i = 0; this.tr = tr; this.args = false; }
  peek(k) { return this.toks[this.i + (k || 0)]; }
  is(v, k) { const t = this.peek(k); return t && t.t === 'p' && t.v === v; }
  isCmd(v, k) { const t = this.peek(k); return t && t.t === 'cmd' && t.v === v; }
  next() { return this.toks[this.i++]; }
  eat(v) { if (this.is(v)) { this.i++; return true; } return false; }
  expect(v) { if (!this.eat(v)) throw new Error('`' + v + '` が必要です (' + this.describe() + ' の所)'); }
  describe() { const t = this.peek(); return t ? (t.t === 'cmd' ? '\\' + t.v : String(t.v)) : '式の終わり'; }
  done() { return this.i >= this.toks.length; }

  expr() {
    const s = this.logic();
    if (!this.done()) throw new Error('式の途中に ' + this.describe() + ' があります');
    return s;
  }
  logic() {
    let a = this.cmp();
    for (;;) {
      if (this.is('&&') || this.isCmd('land') || this.isCmd('wedge')) { this.i++; a = a + ' && ' + this.cmp(); }
      else if (this.is('||') || this.isCmd('lor') || this.isCmd('vee')) { this.i++; a = a + ' || ' + this.cmp(); }
      else break;
    }
    return a;
  }
  cmp() {
    let a = this.add();
    for (;;) {
      let op = null;
      const t = this.peek();
      if (!t) break;
      if (t.t === 'p' && ['==', '!=', '<', '>', '<=', '>='].includes(t.v)) op = t.v;
      else if (t.t === 'p' && t.v === '=' && this.args) op = '==';
      else if (t.t === 'cmd' && ['le', 'leq'].includes(t.v)) op = '<=';
      else if (t.t === 'cmd' && ['ge', 'geq'].includes(t.v)) op = '>=';
      else if (t.t === 'cmd' && ['ne', 'neq'].includes(t.v)) op = '!=';
      else if (t.t === 'p' && ['->', ':>', '/.', '//'].includes(t.v)) op = t.v;
      else if (t.t === 'cmd' && ['to', 'rightarrow', 'mapsto'].includes(t.v)) op = '->';
      if (!op) break;
      this.i++;
      a = a + ' ' + op + ' ' + this.add();
    }
    return a;
  }
  add() {
    let a = this.term();
    for (;;) {
      if (this.is('+')) { this.i++; a = a + ' + ' + this.term(); }
      else if (this.is('-')) { this.i++; a = a + ' - ' + this.paren(this.term(), true); }
      else if (this.isCmd('pm')) { this.i++; a = a + ' + ' + this.term(); }
      else break;
    }
    return a;
  }
  paren(s, force) { return force && /[+\-]/.test(s.replace(/\[[^\]]*\]|\([^)]*\)|\{[^}]*\}/g, '')) ? '(' + s + ')' : s; }
  startsFactor() {
    const t = this.peek();
    if (!t) return false;
    if (t.t === 'num' || t.t === 'id' || t.t === 'str') return true;
    if (t.t === 'p') return t.v === '(' || t.v === '\\{';
    if (t.t === 'cmd') return !['to', 'rightarrow', 'le', 'ge', 'leq', 'geq', 'ne', 'neq', 'land', 'lor', 'wedge', 'vee', 'cdot', 'times', 'div', 'pm', 'end', 'right', 'mapsto', 'rfloor', 'rceil'].includes(t.v);
    return false;
  }
  term() {
    let a = this.unary();
    for (;;) {
      if (this.is('*') || this.isCmd('cdot') || this.isCmd('times')) { this.i++; a = a + '*' + this.unary(); }
      else if (this.is('/') || this.isCmd('div')) { this.i++; a = a + '/' + this.wrap(this.unary()); }
      else if (this.startsFactor() && !(this.peek().t === 'id' && this.stopId)) { a = a + '*' + this.unary(); }
      else break;
    }
    return a;
  }
  wrap(s) { return /^[A-Za-z0-9$.]+(\[.*\])?$/.test(s) || /^\(.*\)$/.test(s) && this.balanced(s) ? s : '(' + s + ')'; }
  balanced(s) { let d = 0; for (let k = 0; k < s.length; k++) { if (s[k] === '(') d++; else if (s[k] === ')') { d--; if (d === 0 && k < s.length - 1) return false; } } return d === 0; }
  unary() {
    if (this.is('-')) { this.i++; return '-' + this.paren(this.unary(), false); }
    if (this.is('+')) { this.i++; return this.unary(); }
    if (this.isCmd('neg') || this.isCmd('lnot')) { this.i++; return '!' + this.wrap(this.unary()); }
    return this.power();
  }
  power() {
    let base = this.postfix();
    if (this.is('^')) {
      this.i++;
      let ex;
      if (this.is('{')) { this.i++; ex = this.sub('}'); }
      else if (this.is('-')) { this.i++; ex = '-' + this.wrap(this.postfix()); }
      else ex = this.postfix();
      if (ex === '\\top' || ex === 'T' && false) return 'Transpose[' + base + ']';
      return this.wrap(base) + '^' + this.wrap(ex);
    }
    return base;
  }
  postfix() {
    let a = this.primary();
    for (;;) {
      if (this.is('!') && !this.is('=', 1)) { this.i++; a = this.wrap(a) + '!'; }
      else if (this.is("'")) { this.i++; a = a + "'"; }
      else if (this.is('[[')) { this.i++; const items = this.list(']]'); a = a + '[[' + items.join(', ') + ']]'; }
      else break;
    }
    return a;
  }
  list(close) {              // 区切り , の式を、close まで読む
    const items = [];
    const sa = this.args; this.args = true;
    if (!this.is(close)) {
      for (;;) { items.push(this.logic()); if (!this.eat(',')) break; }
    }
    this.args = sa;
    this.expect(close);
    return items;
  }
  sub(close) {               // { ... } の中の 1 つの式 (括弧は消費する)
    const sa = this.args; this.args = false;
    const s = this.logic();
    this.args = sa;
    this.expect(close);
    return s;
  }
  // {...} の中身が 1 つの式であるべきグループ
  group(asArgs) {
    this.expect('{');
    if (asArgs) { const sa = this.args; this.args = true; const s = this.logic(); this.args = sa; this.expect('}'); return s; }
    return this.sub('}');
  }
  primary() {
    const t = this.next();
    if (!t) throw new Error('式が必要です (式の終わり)');
    if (t.t === 'num') return t.v;
    if (t.t === 'str') return t.v;
    if (t.t === 'p') {
      if (t.v === '(') { const sa = this.args; this.args = false; const s = this.logic(); this.args = sa; this.expect(')'); return '(' + s + ')'; }
      if (t.v === '\\{') { const items = []; const sa = this.args; this.args = true; if (!this.isEnd('\\}')) { for (;;) { items.push(this.logic()); if (!this.eat(',')) break; } } this.args = sa; this.expect('\\}'); return '{' + items.join(', ') + '}'; }
      if (t.v === '{') {
        if (this.args) { const items = []; if (!this.is('}')) { for (;;) { items.push(this.logic()); if (!this.eat(',')) break; } } this.expect('}'); return '{' + items.join(', ') + '}'; }
        const sa = this.args; this.args = false; const s = this.sub('}'); this.args = sa; return '(' + s + ')';
      }
      if (t.v === '|') { const s = this.logic(); this.expect('|'); return 'Abs[' + s + ']'; }
      if (t.v === '#') return '#';
      if (t.v === '%') return '%';
      if (t.v === '.' ) return '.';
    }
    if (t.t === 'id') return this.identifier(t);
    if (t.t === 'cmd') return this.command(t.v);
    throw new Error('式の途中に ' + (t.v || t.t) + ' があります');
  }
  isEnd(v) { return this.is(v); }

  subscripts(name) {           // x_{12}  x_a
    if (this.is('_')) {
      this.i++;
      let s;
      if (this.is('{')) { this.i++; s = this.sub('}'); } else { const t = this.next(); s = t.v; }
      return 'Subscript[' + name + ', ' + s + ']';
    }
    return name;
  }
  identifier(t) {
    const w = t.v;
    // Wolfram 言語の書き方: Name[...]
    if (this.is('[') && !this.is('[[')) {
      this.i++;
      const items = this.list(']');
      return this.call(w, items, true);
    }
    if (this.is('(') && !this.peek().sp && (w.length > 1 || this.tr.functions.has(w))) {
      this.i++;
      const items = this.list(')');
      return this.call(w, items, false);
    }
    if (w === 'e' && (this.is('^'))) return 'E';
    if (w === 'dx' || w === 'dt') return w;
    if (MATHFN[w] && !this.is('(') && w.length > 1) {
      const arg = this.power();
      return MATHFN[w] + '[' + arg + ']';
    }
    return this.subscripts(w);
  }
  call(name, items, wl) {
    let w = name;
    const lower = name.toLowerCase();
    if (!wl) w = mapName(/^[A-Z]/.test(name) ? name : lower);
    else if (/^[a-z]/.test(name)) w = mapName(name);
    return this.shape(w, items);
  }
  shape(w, items) {
    if (ITER.has(w) && items.length >= 3 && (items.length - 1) % 3 === 0 && !items.some((s) => /^\{/.test(s) && false)) {
      // 変数, 下端, 上端 が 3 つずつ並ぶもの
      const first = items[0];
      const rest = items.slice(1);
      const groups = [];
      for (let k = 0; k < rest.length; k += 3) groups.push('{' + rest[k] + ', ' + rest[k + 1] + ', ' + rest[k + 2] + '}');
      return w + '[' + first + ', ' + groups.join(', ') + ']';
    }
    if (w === 'Limit' && items.length === 3) return 'Limit[' + items[0] + ', ' + items[1] + ' -> ' + items[2] + ']';
    if (w === 'Series' && items.length === 4) return 'Series[' + items[0] + ', {' + items[1] + ', ' + items[2] + ', ' + items[3] + '}]';
    if (w === 'FindRoot' && items.length === 3) return 'FindRoot[' + items[0] + ', {' + items[1] + ', ' + items[2] + '}]';
    if (w === 'Sqrt' && items.length === 1) return 'Sqrt[' + items[0] + ']';
    return w + '[' + items.join(', ') + ']';
  }
  stopAt() { }

  command(v) {
    switch (v) {
      case 'frac': case 'dfrac': case 'tfrac': {
        const a0 = this.i;
        const num = this.group();
        const den = this.group();
        // 微分 \frac{d}{dx} f, \frac{d^2}{dx^2} f, \frac{\partial}{\partial x} f
        const dm = /^(?:d|\\partial|partial)(?:\^\{?(\d+)\}?)?$/.exec(num.replace(/\s+/g, ''));
        const nm = /^(?:d|partial)\*?([A-Za-z])(?:\^\{?(\d+)\}?)?$/.exec(den.replace(/\s+/g, '').replace(/\\partial/g, 'partial'));
        void a0; void dm; void nm;
        return '(' + num + ')/(' + den + ')';
      }
      case 'sqrt': {
        let idx = null;
        if (this.is('[')) { this.i++; idx = this.sub(']'); }
        const body = this.group();
        return idx ? '(' + body + ')^(1/(' + idx + '))' : 'Sqrt[' + body + ']';
      }
      case 'pi': return 'Pi';
      case 'infty': return 'Infinity';
      case 'e': return 'E';
      case 'degree': return 'Degree';
      case 'left': case 'right': case 'bigl': case 'bigr': case 'Bigl': case 'Bigr': return this.primaryAfterSkip();
      case 'mathrm': case 'operatorname': case 'text': case 'mathit': {
        this.expect('{');
        let name = '';
        while (!this.is('}') && !this.done()) { const t = this.next(); name += t.v; }
        this.expect('}');
        if (name === 'i') return 'I';
        if (name === 'e') return 'E';
        if (name === 'd') return 'd';
        if (this.is('(') || this.is('[')) {
          const open = this.next().v;
          const items = this.list(open === '(' ? ')' : ']');
          return this.call(name, items, false);
        }
        return /^[a-z]/.test(name) && name.length > 1 ? mapName(name) : name;
      }
      case 'sum': case 'prod': {
        let lo = null, hi = null;
        for (;;) {
          if (this.is('_')) { this.i++; lo = this.is('{') ? this.group(true) : this.next().v; }
          else if (this.is('^')) { this.i++; hi = this.is('{') ? this.group() : this.next().v; }
          else break;
        }
        const body = this.term();
        const m = /^\s*([A-Za-z]\w*)\s*(?:==|=)\s*(.+)$/.exec(lo || '');
        const sm = /^\s*([A-Za-z]\w*)\s*==\s*(.+)$/.exec(lo || '');
        const mm = sm || m;
        if (!mm) throw new Error('\\' + v + ' の下端は k=1 の形で書いてください');
        return (v === 'sum' ? 'Sum' : 'Product') + '[' + body + ', {' + mm[1] + ', ' + mm[2] + ', ' + (hi === null ? 'Infinity' : hi) + '}]';
      }
      case 'int': {
        let lo = null, hi = null;
        for (;;) {
          if (this.is('_')) { this.i++; lo = this.is('{') ? this.group() : this.next().v; }
          else if (this.is('^')) { this.i++; hi = this.is('{') ? this.group() : this.next().v; }
          else break;
        }
        // 被積分関数: d<変数> までのトークン
        let depth = 0, j = this.i, end = -1, varName = null, skipTo = -1;
        for (; j < this.toks.length; j++) {
          const t = this.toks[j];
          if (t.t === 'p' && ('([{'.includes(t.v) || t.v === '\\{')) depth++;
          else if (t.t === 'p' && (')]}'.includes(t.v) || t.v === '\\}')) depth--;
          else if (depth === 0 && t.t === 'id') {
            if (t.v === 'd' && this.toks[j + 1] && this.toks[j + 1].t === 'id') { end = j; varName = this.toks[j + 1].v; skipTo = j + 2; break; }
            const m = /^d([A-Za-z])$/.exec(t.v);
            if (m) { end = j; varName = m[1]; skipTo = j + 1; break; }
          }
        }
        if (end < 0) throw new Error('\\int の dx (積分変数) が見つかりません');
        const body = new P(this.toks.slice(this.i, end), this.tr).expr();
        this.i = skipTo;
        if (lo === null && hi === null) return 'Integrate[' + body + ', ' + varName + ']';
        return 'Integrate[' + body + ', {' + varName + ', ' + lo + ', ' + hi + '}]';
      }
      case 'lim': {
        let sub = null;
        if (this.is('_')) { this.i++; sub = this.group(); }
        const body = this.term();
        const m = /^\s*([A-Za-z]\w*)\s*->\s*(.+)$/.exec(sub || '');
        if (!m) throw new Error('\\lim の下は x \\to a の形で書いてください');
        return 'Limit[' + body + ', ' + m[1] + ' -> ' + m[2] + ']';
      }
      case 'partial': {
        if (this.is('_')) { this.i++; const v1 = this.is('{') ? this.group() : this.next().v; const body = this.term(); return 'D[' + body + ', ' + v1 + ']'; }
        return 'partial';
      }
      case 'begin': {
        this.expect('{'); let env = ''; while (!this.is('}')) env += this.next().v; this.expect('}');
        const rows = []; let row = []; let cell = [];
        const flushCell = () => { row.push(new P(cell, this.tr).expr()); cell = []; };
        for (;;) {
          const t = this.peek();
          if (!t) throw new Error('\\end{' + env + '} がありません');
          if (t.t === 'cmd' && t.v === 'end') { this.i++; this.expect('{'); while (!this.is('}')) this.next(); this.expect('}'); break; }
          if (t.t === 'p' && t.v === '&') { this.i++; flushCell(); continue; }
          if (t.t === 'p' && t.v === '\\\\') { this.i++; flushCell(); rows.push(row); row = []; continue; }
          cell.push(this.next());
        }
        if (cell.length) flushCell();
        if (row.length) rows.push(row);
        return '{' + rows.map((r) => '{' + r.join(', ') + '}').join(', ') + '}';
      }
      case 'lfloor': { const s = this.logic(); if (!this.isCmd('rfloor')) throw new Error('\\rfloor が必要です'); this.i++; return 'Floor[' + s + ']'; }
      case 'lceil': { const s = this.logic(); if (!this.isCmd('rceil')) throw new Error('\\rceil が必要です'); this.i++; return 'Ceiling[' + s + ']'; }
      case 'binom': { const a = this.group(); const b = this.group(); return 'Binomial[' + a + ', ' + b + ']'; }
      case 'bar': case 'vec': case 'hat': case 'tilde': case 'dot': { const a = this.group(); return a; }
      case 'quad': case 'qquad': return this.primary();
      default:
        if (MATHFN[v]) {
          if (this.is('(')) { this.i++; const items = this.list(')'); return MATHFN[v] + '[' + items.join(', ') + ']'; }
          const arg = this.power();
          return MATHFN[v] + '[' + arg + ']';
        }
        if (GREEK[v]) return this.subscripts(GREEK[v].toLowerCase() === v ? v : v);
        return v;
    }
  }
  primaryAfterSkip() {
    // \left( ... \right) : 括弧をふつうの ( ) として読む
    const t = this.next();
    if (!t) throw new Error('\\left の後が必要です');
    if (t.t === 'p' && t.v === '(') { const s = this.logic(); if (this.isCmd('right')) this.i++; this.expect(')'); return '(' + s + ')'; }
    if (t.t === 'p' && t.v === '|') { const s = this.logic(); if (this.isCmd('right')) this.i++; this.expect('|'); return 'Abs[' + s + ']'; }
    if (t.t === 'p' && t.v === '[') { const s = this.logic(); if (this.isCmd('right')) this.i++; this.expect(']'); return '(' + s + ')'; }
    this.i--;
    return this.primary();
  }
}

// \frac{d}{dx} などの微分を、字句の段階で D[...] に変えておく
function preDerivative(src) {
  // \frac{d^n}{dx^n} body  /  \frac{\partial^n}{\partial x^n} body  → \partial_{x,n} body  (後で D に)
  return src.replace(/\\frac\s*\{\s*(?:d|\\partial)\s*(?:\^\s*\{?\s*(\d+)\s*\}?)?\s*\}\s*\{\s*(?:d|\\partial)\s*([A-Za-z])\s*(?:\^\s*\{?\s*\d+\s*\}?)?\s*\}/g,
    (m, n, v) => '\\DERIV{' + v + '}{' + (n || 1) + '}');
}

function translate(src, functions) {
  const tr = new Translator(functions);
  const pre = preDerivative(src);
  // \DERIV{x}{n} は、特別な命令として扱う
  const orig = P.prototype.command;
  P.prototype.command = function (v) {
    if (v === 'DERIV') {
      const x = this.group(); const nn = this.group();
      const body = this.term();
      return nn === '1' ? 'D[' + body + ', ' + x + ']' : 'D[' + body + ', {' + x + ', ' + nn + '}]';
    }
    return orig.call(this, v);
  };
  try { return tr.translate(pre); } finally { P.prototype.command = orig; }
}

module.exports = { translate, Translator, lex };