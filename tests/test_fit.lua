-- texlua 開発用\test_fit.lua : フィット (protex_fit.lua) の検算
local P = {}
do   -- 本番では protex_xl.lua と同じ塊に入る (P はその先頭で受け取る)。ここでは P を渡して単独で読み込む
  local f = assert(io.open("protex_fit.lua", "rb")); local src = f:read("*a"); f:close()
  assert(load("local P, esc_text, warn = ...\n" .. src, "protex_fit"))(P, function(s) return s end, function(m) print("warn: " .. m) end)
end
local FIT = P.FIT
local fails = 0
local function check(name, got, want)
  if got ~= want then fails = fails + 1; print("NG  " .. name .. "\n    got : " .. tostring(got) .. "\n    want: " .. tostring(want))
  else print("OK  " .. name) end
end
local function near(a, b, tol) return math.abs(a - b) <= tol * math.max(1, math.abs(b)) end
local function fit(spec, xs, ys, sig)
  local expr, names, p0 = FIT.spec(spec, xs, ys)
  local f = FIT.compile(expr, names)
  local r = FIT.lm(f, p0, xs, ys, sig)
  return r, expr, names
end

-- 直線 y = 2x + 1 (ノイズなし)
local xs, ys = {}, {}
for i = 0, 9 do xs[#xs + 1] = i; ys[#ys + 1] = 2 * i + 1 end
local r = fit("poly1", xs, ys)
check("poly1 c0", tostring(near(r.p[1], 1, 1e-6)), "true")
check("poly1 c1", tostring(near(r.p[2], 2, 1e-6)), "true")

-- 2 次
xs, ys = {}, {}
for i = 0, 10 do local x = i / 2; xs[#xs + 1] = x; ys[#ys + 1] = 0.5 * x * x - 2 * x + 3 end
r = fit("poly2", xs, ys)
check("poly2", string.format("%.4f %.4f %.4f", r.p[1], r.p[2], r.p[3]), "3.0000 -2.0000 0.5000")

-- 指数減衰 + ノイズ (決定的な擬似ノイズ)
xs, ys = {}, {}
for i = 0, 40 do
  local x = i * 0.25
  xs[#xs + 1] = x
  ys[#ys + 1] = 3.0 * math.exp(-x / 2.0) + 0.5 + 0.01 * math.sin(7.3 * i)
end
r = fit("expdecay", xs, ys)
check("expdecay A", tostring(near(r.p[1], 3.0, 0.02)), "true")
check("expdecay tau", tostring(near(r.p[2], 2.0, 0.03)), "true")
check("expdecay C", tostring(near(r.p[3], 0.5, 0.02)), "true")
check("expdecay err > 0", tostring(r.err[1] > 0 and r.err[2] > 0), "true")
check("r2", tostring(r.r2 > 0.999), "true")

-- 式を直接書く (初期値つき)
r = fit("A*exp(-x/t)+C; A=1, t=1, C=0", xs, ys)
check("式 t", tostring(near(r.p[2], 2.0, 0.03)), "true")
-- 初期値を省略
r = fit("A*exp(-x/t)+C", xs, ys)
check("式(初期値省略) t", tostring(near(r.p[2], 2.0, 0.05)), "true")

-- sin
xs, ys = {}, {}
for i = 0, 60 do local x = i * 0.1; xs[#xs + 1] = x; ys[#ys + 1] = 1.5 * math.sin(3.0 * x + 0.4) + 0.2 end
r = fit("sin", xs, ys)
check("sin w", tostring(near(r.p[2], 3.0, 1e-3)), "true")
check("sin A", tostring(near(math.abs(r.p[1]), 1.5, 1e-3)), "true")

-- 減衰振動
xs, ys = {}, {}
for i = 0, 100 do local x = i * 0.1; xs[#xs + 1] = x; ys[#ys + 1] = 2 * math.exp(-0.3 * x) * math.sin(4.0 * x + 0.5) + 0.1 end
r = fit("dampsin", xs, ys)
check("dampsin g", tostring(near(r.p[2], 0.3, 1e-3)), "true")
check("dampsin w", tostring(near(r.p[3], 4.0, 1e-3)), "true")

-- べき乗
xs, ys = {}, {}
for i = 1, 10 do xs[#xs + 1] = i; ys[#ys + 1] = 2.5 * i ^ 1.5 end
r = fit("pow", xs, ys)
check("pow n", tostring(near(r.p[2], 1.5, 1e-6)), "true")

-- 式の TeX
check("eqn 直線", FIT.eqn("c0 + c1*x", { "c0", "c1" }, { 1.2, -2.5 }), "y = 1.2 - 2.5\\,x")
check("eqn exp", FIT.eqn("A*exp(-x/tau)+C", { "A", "tau", "C" }, { 3, 2, 0.5 }), "y = 3\\,e^{-x/2} + 0.5")
check("eqn 記号", FIT.eqn("A*exp(-x/tau)+C", { "A", "tau", "C" }, {}, { sym = true }), "y = A\\,e^{-x/\\tau} + C")
check("eqn べき", FIT.eqn("A*x^n", { "A", "n" }, { 2.5, 1.5 }), "y = 2.5\\,x^{1.5}")
check("eqn 2次", FIT.eqn("c0 + c1*x + c2*x^2", { "c0", "c1", "c2" }, { 3, -2, 0.5 }), "y = 3 - 2\\,x + 0.5\\,x^{2}")
check("eqn sin", FIT.eqn("A*sin(w*x+phi)+C", { "A", "w", "phi", "C" }, { 1.5, 3, 0.4, 0.2 }, { lhs = "V" }),
      "V = 1.5\\,\\sin\\left(3\\,x + 0.4\\right) + 0.2")
-- 不確かさ付き
check("pm", FIT.pm(2.3456, 0.0123), "2.346\\pm0.012")
check("pm 大", FIT.pm(12345, 120), "(1.234\\pm0.012)\\times10^{4}")
check("params", FIT.params_tex({ "a", "tau" }, { 1.5, 0.25 }, { 0.1, 0.02 }), "a=1.50\\pm0.10,\\ \\tau=0.250\\pm0.020")

print(fails == 0 and "すべて OK" or (fails .. " 件 NG"))
