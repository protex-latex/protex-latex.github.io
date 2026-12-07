// Mathematica のノートブック (.nb) の読み書き。.nb は、Notebook[{Cell[...], ...}] という Wolfram 言語の式。
'use strict';

// ---------------------------------------------------------------- 字句・構文
function parseExpr(src) {
  let i = 0;
  const n = src.length;
  function skip() {
    for (;;) {
      while (i < n && /\s/.test(src[i])) i++;
      if (src.startsWith('(*', i)) {
        let depth = 0;
        while (i < n) {
          if (src.startsWith('(*', i)) { depth++; i += 2; } else if (src.startsWith('*)', i)) { depth--; i += 2; if (depth === 0) break; } else i++;
        }
      } else break;
    }
  }
  function str() {
    i++;                                   // "
    let out = '';
    while (i < n && src[i] !== '"') {
      if (src[i] === '\\') {
        const c = src[i + 1];
        if (c === '\n' || c === '\r') { i += 2; if (c === '\r' && src[i] === '\n') i++; while (i < n && /[ \t]/.test(src[i])) i++; continue; }
        if (c === 'n') { out += '\n'; i += 2; continue; }
        if (c === 't') { out += '\t'; i += 2; continue; }
        if (c === '"') { out += '"'; i += 2; continue; }
        if (c === '\\') { out += '\\'; i += 2; continue; }
        if (c === '[') {                    // \[Alpha] など
          const j = src.indexOf(']', i);
          const name = src.slice(i + 2, j);
          out += NAMED[name] !== undefined ? NAMED[name] : '\\[' + name + ']';
          i = j + 1; continue;
        }
        if (c === ':') { out += String.fromCharCode(parseInt(src.slice(i + 2, i + 6), 16)); i += 6; continue; }
        if (c === '<' || c === '>' || c === '!' || c === '*' || c === '(' || c === ')' || c === '%' || c === '&' || c === '/' || c === '^' || c === '_' || c === '@' || c === '`') { i += 2; continue; }   // 内部の目印
        out += src[i + 1]; i += 2; continue;
      }
      out += src[i++];
    }
    i++;
    return { s: out };
  }
  function term() {
    skip();
    const c = src[i];
    if (c === '"') return str();
    if (c === '{') {
      i++;
      const items = list('}');
      return { list: items };
    }
    const m = /^[A-Za-z$][A-Za-z0-9$`]*|^[-+]?[0-9][0-9.]*(?:`[0-9.]*)?(?:\*\^[-+]?\d+)?/.exec(src.slice(i, i + 200));
    if (m) {
      i += m[0].length;
      const name = m[0];
      skip();
      if (src[i] === '[') {
        if (src[i + 1] === '[') { /* Part は読み飛ばさず、記号として扱う */ }
        i++;
        const args = list(']');
        return { head: name, args };
      }
      return { sym: name };
    }
    // 記号 (-> :> など)
    const ops = /^(->|:>|\/\.|\/\/|<>|==|===|&&|\|\||[-+*\/^=<>!&|.:;@#%~?,])/.exec(src.slice(i, i + 3));
    if (ops) { i += ops[0].length; return { op: ops[0] }; }
    i++;
    return { op: c };
  }
  function list(close) {
    const items = [];
    let cur = [];
    for (;;) {
      skip();
      if (i >= n) break;
      if (src[i] === close) { i++; break; }
      if (src[i] === ',') { i++; items.push(fin(cur)); cur = []; continue; }
      cur.push(term());
    }
    if (cur.length || items.length) items.push(fin(cur));
    return items;
  }
  function fin(cur) { return cur.length === 1 ? cur[0] : { seq: cur }; }
  skip();
  const out = [];
  while (i < n) { out.push(term()); skip(); }
  return out.length === 1 ? out[0] : { seq: out };
}

const NAMED = { Alpha: 'α', Beta: 'β', Gamma: 'γ', Delta: 'δ', Epsilon: 'ε', Theta: 'θ', Lambda: 'λ', Mu: 'μ', Pi: 'π', Sigma: 'σ', Phi: 'φ', Omega: 'ω', Rho: 'ρ', Tau: 'τ',
  Degree: '°', Rule: '→', RightArrow: '→', LeftArrow: '←', Infinity: '∞', Sum: '∑', Integral: '∫', PlusMinus: '±', Times: '×', Cross: '×', Equal: '⩵', NotEqual: '≠', LessEqual: '≤', GreaterEqual: '≥', Element: '∈', DifferentialD: 'd', ExponentialE: 'e', ImaginaryI: 'i', Sqrt: '√' };

// ---------------------------------------------------------------- ボックス → 文字列
function isSym(x, name) { return x && x.sym === name; }
function box(x) {
  if (x === undefined || x === null) return '';
  if (x.s !== undefined) return x.s;
  if (x.list) return x.list.map(box).join('');
  if (x.seq) return x.seq.map(box).join(' ');
  if (x.sym) return x.sym;
  if (x.op) return x.op;
  const a = x.args || [];
  switch (x.head) {
    case 'RowBox': return a[0] && a[0].list ? a[0].list.map(box).join('') : box(a[0]);
    case 'SuperscriptBox': return group(box(a[0])) + '^' + group(box(a[1]));
    case 'SubscriptBox': return 'Subscript[' + box(a[0]) + ', ' + box(a[1]) + ']';
    case 'SubsuperscriptBox': return 'Subscript[' + box(a[0]) + ', ' + box(a[1]) + ']^' + group(box(a[2]));
    case 'FractionBox': return '(' + box(a[0]) + ')/(' + box(a[1]) + ')';
    case 'SqrtBox': return 'Sqrt[' + box(a[0]) + ']';
    case 'RadicalBox': return '(' + box(a[0]) + ')^(1/(' + box(a[1]) + '))';
    case 'UnderoverscriptBox': case 'UnderscriptBox': case 'OverscriptBox': return box(a[0]) + (a[1] ? '_' + group(box(a[1])) : '') + (a[2] ? '^' + group(box(a[2])) : '');
    case 'StyleBox': case 'TagBox': case 'InterpretationBox': case 'FormBox': case 'AdjustmentBox': case 'PaneBox': case 'ButtonBox': case 'TooltipBox':
    case 'BoxData': case 'TextData': case 'Cell': return box(a[0]);
    case 'GridBox': return box(a[0]);
    default: return a.length ? a.map(box).join('') : x.head;
  }
}
function group(s) { return /^[A-Za-z0-9$.]+$/.test(s) ? s : '(' + s + ')'; }

// ---------------------------------------------------------------- .nb → セルの並び
const CODE_STYLES = new Set(['Input', 'Code', 'CodeText']);
const OUT_STYLES = new Set(['Output', 'Print', 'Message', 'MSG', 'Echo']);
const HEAD_MARK = { Title: '# ', Subtitle: '## ', Chapter: '# ', Section: '## ', Subsection: '### ', Subsubsection: '#### ', Item: '- ', ItemNumbered: '1. ', Text: '', Subitem: '  - ' };

function parseNb(src) {
  let root;
  try { root = parseExpr(src); } catch (e) { throw new Error('.nb を読めません: ' + e.message); }
  let nbk = root;
  if (root.seq) nbk = root.seq.find((x) => x.head === 'Notebook');
  if (!nbk || nbk.head !== 'Notebook') throw new Error('Notebook[...] が見つかりません');
  const cells = [];
  function walk(list) {
    for (const c of list) {
      if (c.head === 'Cell') {
        const content = c.args[0];
        if (content && content.head === 'CellGroupData') { walk(content.args[0].list || []); continue; }
        const styleArg = c.args.slice(1).find((x) => x.s !== undefined);
        const style = styleArg ? styleArg.s : 'Input';
        cells.push({ style, text: box(content) });
      }
    }
  }
  const body = nbk.args[0];
  if (body && body.list) walk(body.list);
  // Input のあとに続く Output を、その Input の出力にする
  const out = [];
  for (const c of cells) {
    if (CODE_STYLES.has(c.style)) out.push({ kind: 'code', value: c.text, outputs: [] });
    else if (OUT_STYLES.has(c.style)) { const last = out[out.length - 1]; if (last && last.kind === 'code') last.outputs.push({ style: c.style, text: c.text }); else out.push({ kind: 'markup', value: '> ' + c.text, outputs: [] }); }
    else out.push({ kind: 'markup', value: (HEAD_MARK[c.style] !== undefined ? HEAD_MARK[c.style] : '') + c.text, outputs: [], style: c.style });
  }
  return out;
}

// ---------------------------------------------------------------- セルの並び → .nb
function wlString(s) {
  return '"' + s.replace(/\\/g, '\\\\').replace(/"/g, '\\"').replace(/\r?\n/g, '\\n').replace(/\t/g, '\\t') + '"';
}
function markupStyle(value) {
  const m = /^(#{1,4})\s+(.*)$/s.exec(value);
  if (m) return { style: ['Title', 'Section', 'Subsection', 'Subsubsection'][m[1].length - 1], text: m[2] };
  const li = /^[-*]\s+(.*)$/s.exec(value);
  if (li) return { style: 'Item', text: li[1] };
  return { style: 'Text', text: value };
}
function toNb(cells) {
  const parts = [];
  for (const c of cells) {
    if (c.kind === 'code') {
      parts.push('Cell[' + wlString(c.value) + ', "Input"]');
      for (const o of c.outputs || []) parts.push('Cell[' + wlString(o.text) + ', "' + (o.style || 'Output') + '"]');
    } else {
      const m = markupStyle(c.value);
      parts.push('Cell[' + wlString(m.text) + ', "' + m.style + '"]');
    }
  }
  return '(* Content-type: application/vnd.wolfram.mathematica *)\n\nNotebook[{\n' + parts.join(',\n') + '\n}, WindowSize -> {800, 800}, FrontEndVersion -> "14.0"]\n';
}

module.exports = { parseExpr, parseNb, toNb, box, wlString };