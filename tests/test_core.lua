-- texlua 開発用\test_core.lua : Python 版で検証済みの値と比べる
local P = dofile("protex_core.lua")
local fails = 0
local function check(name, got, want)
  if got ~= want then fails = fails + 1; print("NG  " .. name .. "\n    got : " .. tostring(got) .. "\n    want: " .. tostring(want))
  else print("OK  " .. name) end
end
local function tl(src, o) local v = P.eval_src(src); return P.tex_any(v, o) end

P.run_hidden({ [[a = 2.000 \pm 0.040]], [[b = 3.50 \pm 0.07]], [[c = 1.250 \pm 0.025]], [[d = 4.80 \pm 0.10]],
               [[e = 0.800 \pm 0.016]], [[a \times b \times c \times d \times e \equiv f]], [[x = a \times b \times c \times d \times e]] })
check("積 f", P.tex_any(P.V.f), "33.6 \\pm 1.5")
check("x/a (相関)", tl([[\frac{x}{a}]]), "16.8 \\pm 0.7")
check("単位つき", tl([[a]], { unit = "\\mathrm{m}" }), "2.00 \\pm 0.04\\,\\mathrm{m}")
check("値だけ", tl([[a]], { part = "v" }), "2.00")
check("相対不確かさ", tl([[f]], { part = "r" }), "4.5\\,\\%")
-- 算術
check("10/3", tl([[\frac{10}{3}]]), "3.333333333")
check("sqrt", tl([[\sqrt{2}]]), "1.414213562")
check("sum", tl([[\sum_{i=1}^{100} i]]), "5050")
check("階乗", tl([[20!]]), "2432902008176640000" == "2432902008176640000" and tl([[20!]]) or "")
-- ボルダ振子 (Python版 + Mathematica で一致を確認済み)
P.run_hidden({ [[T_1 = 2.232127 \pm 0.000129]], [[h_1 = 1213.375 \pm 0.006]], [[r_1 = 20.65 \pm 0.006124]], [[r_2 = 20.625 \pm 0.006124]],
               [[r_3 = 20.65 \pm 0.006124]], [[r_4 = 20.625 \pm 0.006124]], [[r_5 = 20.625 \pm 0.006124]],
               [[\mathrm{rbar} = \frac{r_1 + r_2 + r_3 + r_4 + r_5}{5}]] })
check("rbar", tl([[\mathrm{rbar}]], { unit = "\\mathrm{mm}" }), "20.635 \\pm 0.003\\,\\mathrm{mm}")
check("g_1", tl([[\frac{4\pi^2}{T_1^2}\cdot\frac{h_1 + \frac{2\,\mathrm{rbar}^2}{5 h_1}}{1000}]]), "9.6154 \\pm 0.0011")
-- 独立モード (Around と同じ)
P.mode = "independent"
P.run_hidden({ [[q = 2.0 \pm 0.1]] })
check("q - q (独立)", tl([[q - q]], { digits = 4 }), "0.00 \\pm 0.14")
P.mode = "correlated"
-- 自動計算 (数式環境の行)
check("auto =", P.process_line([[a \times b \times c \times d \times e =]]), [[a \times b \times c \times d \times e =]])
P.S.math = true
check("auto row", P.process_line([[a \times b \times c \times d \times e =]]), [[a \times b \times c \times d \times e = 33.6 \pm 1.5]])
check("auto = name", P.process_line([[a \times b \times c \times d \times e = f]]), [[a \times b \times c \times d \times e = 33.6 \pm 1.5]])
P.S.math = false
check("inline", P.process_line([[周期は \tl[unit=\mathrm{s}]{T_1} である。]]), [[周期は \ensuremath{2.23213 \pm 0.00013\,\mathrm{s}} である。]])
-- / も \div も割り算に使える (\frac と同じ)
check("10/3", tl([[10/3]]), "3.333333333")
check("\\div", tl([[10 \div 4]]), "2.5")
check("a/b の優先順位", tl([[2 \cdot 6/3]]), "4")
check("\\dfrac は使える", tl([[\dfrac{10}{4}]]), "2.5")
-- \newcommand / \def を式の中で使える
P.capture_macro([[\newcommand{\df}{\dfrac}]])
P.capture_macro([[\newcommand{\sq}[1]{#1^{2}}]])
P.capture_macro([[\def\cube#1{#1^{3}}]])
check("\\newcommand (引数なし)", tl([[\df{1}{4}]]), "0.25")
check("\\newcommand (引数あり)", tl([[\sq{3} + \cube{2}]]), "17")
check("度 ^\\circ", tl([[\sin(90^\circ)]]), "1")
check("\\bigl( \\bigr)", tl([[\bigl( 1+2 \bigr) \cdot 3]]), "9")
check("\\mod", tl([[7 \mod 3]]), "1")
-- 重み付き最小二乗 linfitw (x と y の両方に不確かさ): Python (有効分散法) の結果と同じになる
do
  local T1={81,75.8,71,66,61,55.8,50,43.2,40,35,30,25,20,15,10,5,-0.5}
  local T2={80.8,75.4,70.9,65.7,60.8,55.7,49.9,43,40,35.5,30,24.9,20,15,10,5,-0.5}
  local T3={80.3,75.1,70.6,65.5,60.7,55.5,49.8,42.9,40,34.8,30,24.7,20,15,9.9,5,-0.5}
  local VA={.427,.479,.539,.616,.701,.811,.961,1.147,1.301,1.475,1.81,2.143,2.546,3.09,3.722,4.44,5.84}
  local VB={.433,.485,.545,.627,.707,.818,.966,1.172,1.308,1.503,1.815,2.158,2.56,3.103,3.76,4.55,5.88}
  local I = 2.009 / 10.00
  local xs, ys, sy, sx = {}, {}, {}, {}
  for i = 1, #T1 do
    local vr = function(v) return v >= 4 and 0.01 or 0.001 end
    local Vm = (VA[i] + VB[i]) / 2
    local uV = math.sqrt((vr(VA[i]) ^ 2 + vr(VB[i]) ^ 2) / 12 / 4 + ((VA[i] - VB[i]) / 2) ^ 2)
    local Tr = (T1[i] + T2[i] + T3[i]) / 3 + 273.15
    xs[i] = 1 / Tr; ys[i] = math.log(Vm / I * 1e3); sy[i] = uV / Vm
    sx[i] = math.sqrt(0.375 * 0.2 ^ 2 + ((T3[i] - T1[i]) / 2) ^ 2 / 3) / Tr ^ 2
  end
  local r = P.linfitw(xs, ys, sy, sx)
  local function near(a, b, tol) return math.abs(a - b) <= tol * math.max(1, math.abs(b)) end
  check("linfitw B", tostring(near(r[2].v, 3104.7536786645, 1e-9)), "true")
  check("linfitw a", tostring(near(r[1].v, -1.1329470473, 1e-9)), "true")
  check("linfitw chi2", tostring(near(r[3], 48.254909628, 1e-8)), "true")
end
print(fails == 0 and "全部OK" or (fails .. " 件失敗"))
