const { translate } = require('../shared/lib/tex2wl.js');
const fs = require('fs');
let fails = 0;
const cases = [
  ['\\int_{0}^{1} x^2 \\, dx', 'Integrate[x^2, {x, 0, 1}]'],
  ['\\int x^2 \\, dx', 'Integrate[x^2, x]'],
  ['\\frac{d}{dx} x^3', 'D[x^3, x]'],
  ['\\frac{d^2}{dx^2} \\sin(x)', 'D[Sin[x], {x, 2}]'],
  ['\\sum_{k=1}^{10} k^2', 'Sum[k^2, {k, 1, 10}]'],
  ['\\lim_{x \\to 0} \\frac{\\sin(x)}{x}', 'Limit[(Sin[x])/(x), x -> 0]'],
  ['\\mathrm{plot}(\\sin(x), x, 0, 2\\pi)', 'Plot[Sin[x], {x, 0, 2*Pi}]'],
  ['\\mathrm{plot3d}(\\sin(x y), x, 0, 3, y, 0, 3)', 'Plot3D[Sin[x*y], {x, 0, 3}, {y, 0, 3}]'],
  ['f(x) = x^2 + 1', 'f[x_] := x^2 + 1'],
  ['\\sqrt{x^2+1}', 'Sqrt[x^2+1]'],
  ['\\begin{pmatrix} 1 & 2 \\\\ 3 & 4 \\end{pmatrix}', '{{1, 2}, {3, 4}}'],
  ['Plot[Sin[x], {x, 0, 1}]', 'Plot[Sin[x], {x, 0, 1}]'],
  ['\\mathrm{solve}(x^2 - 4 = 0, x)', 'Solve[x^2 - 4 == 0, x]'],
  ['\\mathrm{animate}(\\mathrm{plot}(\\sin(x - t), x, 0, 6), t, 0, 6)', 'Animate[Plot[Sin[x - t], {x, 0, 6}], {t, 0, 6}]'],
  ['\\{1, 2, 3\\}', '{1, 2, 3}'],
  ['e^{-x}', 'E^(-x)'],
  ['2\\pi r', '2*Pi*r'],
];
for (const [src, want] of cases) {
  let got;
  try { got = translate(src); } catch (e) { got = 'ERR ' + e.message; }
  const norm = (s) => s.replace(/\s+/g, '');
  if (norm(got) !== norm(want)) { fails++; console.log('NG ', src, '\n  got :', got, '\n  want:', want); } else console.log('OK ', src);
}
console.log(fails === 0 ? 'ALL OK' : fails + ' failed');
process.exitCode = fails ? 1 : 0;