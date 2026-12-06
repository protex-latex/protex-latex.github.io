const { parseNb, toNb } = require('../shared/lib/wlnb.js');
let fails = 0;
function check(name, got, want) { if (JSON.stringify(got) !== JSON.stringify(want)) { fails++; console.log('NG ', name, '\n  got :', JSON.stringify(got), '\n  want:', JSON.stringify(want)); } else console.log('OK ', name); }
const sample = `(* Content-type: application/vnd.wolfram.mathematica *)
Notebook[{
Cell[CellGroupData[{
Cell["My Title", "Title"],
Cell["Some text", "Text"],
Cell[BoxData[RowBox[{"Integrate", "[", RowBox[{SuperscriptBox["x", "2"], ",", "x"}], "]"}]], "Input"],
Cell[BoxData[FractionBox[SuperscriptBox["x", "3"], "3"]], "Output"],
Cell["Plot[Sin[x],{x,0,1}]", "Input"]
}, Open]]
}, WindowSize->{700, 770}]`;
const cells = parseNb(sample);
check('count', cells.length, 4);
check('title', cells[0].value, '# My Title');
check('input boxes', cells[2].value, 'Integrate[x^2,x]');
check('output attached', cells[2].outputs[0].text, '(x^3)/(3)');
check('plain input', cells[3].value, 'Plot[Sin[x],{x,0,1}]');
const back = toNb(cells);
const again = parseNb(back);
check('roundtrip', again.map((c) => c.value), cells.map((c) => c.value));
check('roundtrip outputs', again[2].outputs.length, 1);
check('escape', parseNb(toNb([{ kind: 'code', value: 'Print["a\\\\b"]\nx = "q"', outputs: [] }]))[0].value, 'Print["a\\\\b"]\nx = "q"');
console.log(fails === 0 ? 'ALL OK' : fails + ' failed');