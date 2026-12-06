// ProTeX の Mathematica 環境 (texlua) と、本物の Mathematica (Wolfram カーネル) の、計算時間 (CPU 秒) の比較
const { spawnSync } = require('child_process');
const path = require('path');
const { Session } = require('../shared/lib/session.js');
const tasks = [
  ['展開 (x+y)^12',           '\\mathrm{expand}((x+y)^{12})',                       'Expand[(x+y)^12]'],
  ['微分 sin(x) x^2',         '\\mathrm{D}(\\sin(x)x^2, x)',                        'D[Sin[x] x^2, x]'],
  ['不定積分 x^3',            '\\int x^3 \\, dx',                                    'Integrate[x^3, x]'],
  ['定積分 x^2 e^-x (0..∞)',  '\\int_{0}^{\\infty} x^2 e^{-x} dx',                    'Integrate[x^2 Exp[-x], {x, 0, Infinity}]'],
  ['方程式 x^2-4=0',          '\\mathrm{solve}(x^2 - 4 = 0, x)',                    'Solve[x^2 - 4 == 0, x]'],
  ['級数 exp(x) 10次',        '\\mathrm{series}(\\exp(x), x, 0, 10)',                'Series[Exp[x], {x, 0, 10}]'],
  ['総和 k^2 (1..1000)',      '\\sum_{k=1}^{1000} k^2',                               'Sum[k^2, {k, 1, 1000}]'],
  ['因数分解 x^20-1',         '\\mathrm{factor}(x^{20} - 1)',                        'Factor[x^20 - 1]'],
  ['数値積分 sin(x)/x (0..100)', '\\mathrm{nintegrate}(\\sin(x)/x, x, 0, 100)',      'NIntegrate[Sin[x]/x, {x, 0, 100}]'],
  ['数値の根 cos(x)=x',       '\\mathrm{findroot}(\\cos(x) = x, x, 1)',               'FindRoot[Cos[x] == x, {x, 1}]'],
  ['微分方程式 y\'=-y+1',     '\\mathrm{dsolve}(\\{y\\prime(x) = -y(x) + 1, y(0) = 0\\}, y(x))', 'DSolve[{y\'[x] == -y[x] + 1, y[0] == 0}, y[x], x]'],
  ['行列式 4x4 (数値)',       '\\mathrm{det}(\\{\\{2,1,0,3\\},\\{1,3,1,0\\},\\{0,1,4,1\\},\\{3,0,1,5\\}\\})', 'Det[{{2,1,0,3},{1,3,1,0},{0,1,4,1},{3,0,1,5}}]'],
  ['逆行列 4x4 (厳密)',       '\\mathrm{inverse}(\\{\\{2,1,0,3\\},\\{1,3,1,0\\},\\{0,1,4,1\\},\\{3,0,1,5\\}\\})', 'Inverse[{{2,1,0,3},{1,3,1,0},{0,1,4,1},{3,0,1,5}}]'],
  ['表 Table 平方 2000 個',   '\\mathrm{table}(i^2, i, 1, 2000)',                    'Table[i^2, {i, 1, 2000}]'],
  ['図 sin(x) 0..2π',         '\\mathrm{plot}(\\sin(x), x, 0, 2\\pi)',                'Plot[Sin[x], {x, 0, 2 Pi}]'],
];
// ProTeX 側: texlua で、protex.sty を読み込み、各式を 3 回測り、最小の CPU 秒を出す
const lua = `
kpse.set_program_name("texlua")
local f = io.open(kpse.find_file("protex.sty", "tex"), "rb"); local src = f:read("*a"); f:close()
local buf = {}
for ln in (src .. "\\n"):gmatch("([^\\n]*)\\n") do if ln:sub(1, 2) == "%|" then buf[#buf + 1] = (ln:sub(3):gsub("\\r$", "")) end end
tex = tex or {}; tex.jobname = "x"
local t0 = os.clock()
assert(load(table.concat(buf, "\\n"), "protex.sty"))()
local P = protex
io.write("LOAD\\t", string.format("%.4f", os.clock() - t0), "\\n")
local tasks = {}
for line in io.lines(arg[1]) do tasks[#tasks + 1] = line end
for i, code in ipairs(tasks) do
  code = code:gsub("\\\\t", "\\t")
  local reps = (code:find("plot", 1, true)) and 5 or (code:find("nintegrate", 1, true) or code:find("sum_", 1, true) or code:find("table", 1, true) or code:find("factor", 1, true)) and 20 or 100
  local best = math.huge
  local ok = true
  for rep = 1, 3 do
    local c0 = os.clock()
    for _ = 1, reps do
      local good = pcall(P.run_program, { code }, { sym = true, echo = true, mpl = true })
      if not good then ok = false end
    end
    local dt = (os.clock() - c0) / reps
    if dt < best then best = dt end
  end
  io.write("T\\t", i, "\\t", string.format("%.6f", best), "\\t", tostring(ok), "\\t", reps, "\\n")
end
`;
const fs = require('fs');
const tmp = process.env.TEMP;
fs.writeFileSync(path.join(tmp, 'bench_tasks.txt'), tasks.map((t) => t[1]).join('\n'));
fs.writeFileSync(path.join(tmp, 'bench.lua'), lua);
const r = spawnSync('texlua', [path.join(tmp, 'bench.lua'), path.join(tmp, 'bench_tasks.txt')], { encoding: 'utf8', maxBuffer: 1 << 26 });
const px = {}; const pxReps = {};
let load = null;
for (const l of r.stdout.split(/\r?\n/)) { const p = l.split('\t'); if (p[0] === 'LOAD') load = +p[1]; if (p[0] === 'T') px[+p[1]] = { t: +p[2], ok: p[3] === 'true' }; pxReps[+p[1]] = +p[4]; }
(async () => {
  const s = new Session(path.join(__dirname, '..', 'shared', 'wlserver.wls'));
  const c0 = Date.now();
  await s.run('1+1');
  const startup = (Date.now() - c0) / 1000;
  // カーネルの CPU 時間 (Timing) で測る
  const timer = (expr) => 'WriteString["stdout", "<<PX:text:" <> BaseEncode[StringToByteArray[ToString[Min@Table[First@Timing[' + expr.replace(/\\/g, '\\\\').replace(/"/g, '\\"') + '], {3}]]]] <> ">>\\n"];';
  const wl = {};
  for (let i = 0; i < tasks.length; i++) {
    const expr = tasks[i][2];
    const isPlot = /^Plot/.test(expr);
    const reps = isPlot ? 5 : (pxReps[i + 1] || 20) * 50;     // 速いので、Mathematica 側は多めに繰り返して平均する
    const code = isPlot ? 'WriteString["stdout", "<<PX:text:" <> BaseEncode[StringToByteArray[ToString[Min@Table[First@Timing[Do[ExportString[' + expr + ', "PNG"], {' + reps + '}]]/' + reps + ', {3}]]]] <> ">>\\n"];'
      : 'WriteString["stdout", "<<PX:text:" <> BaseEncode[StringToByteArray[ToString[Min@Table[First@Timing[Do[' + expr + ';, {' + reps + '}]]/' + reps + ', {3}]]]] <> ">>\\n"];';
    const items = await s.run(code);
    const it = items.find((x) => x.kind === 'text');
    wl[i] = it ? parseFloat(it.data) : NaN;
  }
  s.stop();
  console.log('ProTeX の読み込み (protex.sty の取り込み) CPU 秒:', load);
  console.log('Wolfram カーネルの起動 (最初の 1+1 まで) 秒:', startup.toFixed(1));
  console.log('項目 | ProTeX (秒) | Mathematica (秒) | 速い方');
  for (let i = 0; i < tasks.length; i++) {
    const a = px[i + 1] ? px[i + 1].t : NaN, b = wl[i];
    const note = px[i + 1] && !px[i + 1].ok ? ' (ProTeX は失敗)' : '';
    const faster = isNaN(a) || isNaN(b) ? '-' : (a < b ? 'ProTeX ×' + (b / Math.max(a, 1e-6)).toFixed(1) : 'Mathematica ×' + (a / Math.max(b, 1e-6)).toFixed(1));
    console.log(`${tasks[i][0]} | ${a.toFixed(5)}${note} | ${b.toFixed(5)} | ${faster}`);
  }
  process.exit(0);
})();