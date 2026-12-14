
----------------------------------------------------------------------
-- 最小二乗フィット (非線形も可: Levenberg-Marquardt) と、フィットした式の TeX 表示 (gnuplot の fit 相当)
--   FIT.lm(model, p0, xs, ys, sig)       model(x, p) を p について当てはめる。{p, err, chi2, ndf, r2, rms} を返す
--   FIT.compile(expr, names)             "A*exp(-x/tau)+C" のような式 (gnuplot の書き方) から、関数 f(x, p) を作る
--   FIT.spec(str, xs, ys)                tlplotdata の fit= の指定 (poly2 / exp / {式; a=1,b=2}) から、式・名前・初期値を作る
--   FIT.eqn(expr, names, vals, o)        フィットした式を、数を入れた TeX の式にする  (y = 2.35 x + 1.2)
--   FIT.params_tex(names, p, err)        a = 2.35 \pm 0.12,  b = ...
----------------------------------------------------------------------
local FIT = {}
P.FIT = FIT

local function erf(x)                                  -- 誤差関数 (Abramowitz-Stegun 7.1.26 より精度の高い級数 + 連分数)
  local ax = math.abs(x)
  local r
  if ax < 3 then
    local s, t, n = ax, ax, 0
    repeat n = n + 1; t = -t * ax * ax / n; local d = t / (2 * n + 1); s = s + d until math.abs(d) < 1e-17 or n > 200
    r = 2 / math.sqrt(math.pi) * s
  else
    local t = 1 / (1 + 0.5 * ax)
    r = 1 - t * math.exp(-ax * ax - 1.26551223 + t * (1.00002368 + t * (0.37409196 + t * (0.09678418 + t * (-0.18628806 + t * (0.27886807
        + t * (-1.13520398 + t * (1.48851587 + t * (-0.82215223 + t * 0.17087277)))))))))
  end
  return x < 0 and -r or r
end
FIT.erf = erf

FIT.MATH = { sin = math.sin, cos = math.cos, tan = math.tan, exp = math.exp, sqrt = math.sqrt, abs = math.abs, pi = math.pi,
             asin = math.asin, acos = math.acos, atan = math.atan, atan2 = function(y, x) return math.atan(y, x) end,
             log = math.log, ln = math.log, log10 = function(x) return math.log(x, 10) end, floor = math.floor, ceil = math.ceil,
             sinh = function(x) return (math.exp(x) - math.exp(-x)) / 2 end, cosh = function(x) return (math.exp(x) + math.exp(-x)) / 2 end,
             tanh = function(x) local a, b = math.exp(x), math.exp(-x); return (a - b) / (a + b) end,
             sgn = function(x) return x > 0 and 1 or (x < 0 and -1 or 0) end, erf = erf, max = math.max, min = math.min }

local KEYWORDS = { ["and"] = 1, ["break"] = 1, ["do"] = 1, ["else"] = 1, ["elseif"] = 1, ["end"] = 1, ["false"] = 1, ["for"] = 1,
                   ["function"] = 1, ["goto"] = 1, ["if"] = 1, ["in"] = 1, ["local"] = 1, ["nil"] = 1, ["not"] = 1, ["or"] = 1,
                   ["repeat"] = 1, ["return"] = 1, ["then"] = 1, ["true"] = 1, ["until"] = 1, ["while"] = 1 }

----------------------------------------------------------------------
-- 連立一次方程式
----------------------------------------------------------------------
local function solve(A, b, n)
  local M = {}
  for i = 1, n do
    M[i] = {}
    for j = 1, n do M[i][j] = A[i][j] end
    M[i][n + 1] = b[i]
  end
  for c = 1, n do
    local piv, best = c, math.abs(M[c][c])
    for r = c + 1, n do if math.abs(M[r][c]) > best then piv, best = r, math.abs(M[r][c]) end end
    if best < 1e-300 or best ~= best then return nil end
    M[c], M[piv] = M[piv], M[c]
    for r = c + 1, n do
      local f = M[r][c] / M[c][c]
      if f ~= 0 then for k = c, n + 1 do M[r][k] = M[r][k] - f * M[c][k] end end
    end
  end
  local x = {}
  for i = n, 1, -1 do
    local s = M[i][n + 1]
    for j = i + 1, n do s = s - M[i][j] * x[j] end
    x[i] = s / M[i][i]
  end
  return x
end
local function invert(A, n)
  local inv = {}
  for i = 1, n do inv[i] = {} end
  for j = 1, n do
    local e = {}
    for i = 1, n do e[i] = (i == j) and 1 or 0 end
    local c = solve(A, e, n)
    if not c then return nil end
    for i = 1, n do inv[i][j] = c[i] end
  end
  return inv
end

----------------------------------------------------------------------
-- Levenberg-Marquardt
----------------------------------------------------------------------
function FIT.lm(model, p0, xs, ys, sig, o)
  o = o or {}
  local n, m = #xs, #p0
  if n < m then error("フィットのパラメーター (" .. m .. " 個) よりデータが少ないです (" .. n .. " 点)") end
  local w = {}
  for i = 1, n do local s = sig and sig[i]; w[i] = (type(s) == "number" and s > 0) and 1 / (s * s) or 1 end
  local function ssr(p)
    local ss = 0
    for i = 1, n do
      local d = ys[i] - model(xs[i], p)
      if d ~= d or d == math.huge or d == -math.huge then return math.huge end
      ss = ss + w[i] * d * d
    end
    return ss
  end
  local function jac(p)                                 -- J[i][j] = ∂f(x_i)/∂p_j (中心差分)
    local J = {}
    for i = 1, n do J[i] = {} end
    for j = 1, m do
      local h = math.max(math.abs(p[j]), 1e-6) * 1e-6
      local pp, pm = {}, {}
      for k = 1, m do pp[k], pm[k] = p[k], p[k] end
      pp[j] = p[j] + h; pm[j] = p[j] - h
      for i = 1, n do J[i][j] = (model(xs[i], pp) - model(xs[i], pm)) / (2 * h) end
    end
    return J
  end
  local function normal(p)                              -- JTJ と JTr
    local J = jac(p)
    local A, g = {}, {}
    for a = 1, m do A[a] = {}; g[a] = 0; for b = 1, m do A[a][b] = 0 end end
    for i = 1, n do
      local r = ys[i] - model(xs[i], p)
      for a = 1, m do
        g[a] = g[a] + w[i] * J[i][a] * r
        for b = a, m do A[a][b] = A[a][b] + w[i] * J[i][a] * J[i][b] end
      end
    end
    for a = 1, m do for b = 1, a - 1 do A[a][b] = A[b][a] end end
    return A, g
  end
  local p = {}
  for j = 1, m do p[j] = p0[j] end
  local ss = ssr(p)
  if ss == math.huge then error("初期値のままでは式が計算できません (初期値を変えてください)") end
  -- Nielsen の更新 (利得比 ρ で λ を増減): 振動する関数でも、遠くの谷に飛ばずに、初期値の近くの谷へ収束する
  local lam, nu = 1.0, 2
  local iters = 0
  for it = 1, o.maxit or 500 do
    iters = it
    local A, g = normal(p)
    local done = true
    for _ = 1, 60 do
      local B, D = {}, {}
      for a = 1, m do
        B[a] = {}
        for b = 1, m do B[a][b] = A[a][b] end
        D[a] = math.max(A[a][a], 1e-12)
        B[a][a] = A[a][a] + lam * D[a]
      end
      local dp = solve(B, g, m)
      if dp then
        local p2, pred = {}, 0
        for j = 1, m do p2[j] = p[j] + dp[j]; pred = pred + dp[j] * (g[j] + lam * D[j] * dp[j]) end
        local ss2 = ssr(p2)
        local rho = (pred > 0) and (ss - ss2) / pred or -1
        if ss2 < ss and rho > 0 then
          local rel = (ss - ss2) / math.max(ss, 1e-300)
          p, ss = p2, ss2
          lam = lam * math.max(1 / 3, 1 - (2 * rho - 1) ^ 3)
          if lam < 1e-12 then lam = 1e-12 end
          nu = 2
          if rel > 1e-13 then done = false end
          break
        end
        if ss2 == ss and ss == 0 then break end
      end
      lam = lam * nu
      nu = nu * 2
    end
    if done then break end
  end  -- 標準不確かさ: (JTWJ)^-1 の対角 × (χ²/ν)。σ が与えられているとき、χ²/ν < 1 では広げない
  local A = normal(p)
  local cov = invert(A, m)
  local ndf = n - m
  local scale = 1
  if ndf > 0 then
    scale = ss / ndf
    if sig then scale = math.max(1, scale) end
  end
  local err = {}
  for j = 1, m do err[j] = (cov and ndf > 0) and math.sqrt(math.max(cov[j][j] * scale, 0)) or 0 / 0 end
  local covs = {}
  for a = 1, m do
    covs[a] = {}
    for b = 1, m do covs[a][b] = (cov and ndf > 0) and cov[a][b] * scale or 0 / 0 end
  end
  local sw, swy = 0, 0
  for i = 1, n do sw = sw + w[i]; swy = swy + w[i] * ys[i] end
  local mean, sst = swy / sw, 0
  for i = 1, n do sst = sst + w[i] * (ys[i] - mean) ^ 2 end
  return { p = p, err = err, cov = covs, chi2 = ss, ndf = ndf, rms = ndf > 0 and math.sqrt(ss / ndf) or 0 / 0,
           r2 = sst > 0 and (1 - ss / sst) or 0 / 0, n = n, iters = math.abs(iters) }
end

----------------------------------------------------------------------
-- 式 (gnuplot の書き方) → 関数
----------------------------------------------------------------------
local function strip_numbers(s) return (s:gsub("%d+%.?%d*[eE][%+%-]?%d+", "0"):gsub("%.%d+[eE][%+%-]?%d+", "0")) end

function FIT.check_expr(expr)
  if expr:find("[^%w%s%.%+%-%*/%^%(%)_,]") then error("式に使えない文字があります: " .. expr) end
end

-- 式に出てくる文字 (x と、関数名・定数以外) を、出てきた順に返す
function FIT.params_of(expr)
  local seen, out = {}, {}
  local s = strip_numbers(expr)
  local i = 1
  while i <= #s do
    local a, b, id = s:find("^([%a_][%w_]*)", i)
    if a then
      local nxt = s:match("^%s*(.)", b + 1)
      if id ~= "x" and nxt ~= "(" and not FIT.MATH[id] and not seen[id] then seen[id] = true; out[#out + 1] = id end
      i = b + 1
    else
      local d = s:match("^%d+%.?%d*", i) or s:match("^%.%d+", i)
      i = i + (d and #d or 1)
    end
  end
  return out
end

-- expr と名前のリストから、f(x, p) を作る
function FIT.compile(expr, names, env_extra)
  expr = expr:gsub("%*%*", "^")
  FIT.check_expr(expr)
  for _, nm in ipairs(names) do
    if not nm:match("^[%a_][%w_]*$") or KEYWORDS[nm] or nm == "x" then error("パラメーターの名前が使えません: " .. nm) end
  end
  local decl, init = {}, {}
  for i, nm in ipairs(names) do decl[#decl + 1] = nm; init[#init + 1] = "p[" .. i .. "]" end
  local src = "return function(x, p) "
  if #names > 0 then src = src .. "local " .. table.concat(decl, ",") .. " = " .. table.concat(init, ",") .. "; " end
  src = src .. "return (" .. expr .. ") end"
  local env = setmetatable({}, { __index = function(_, k)
    if env_extra and env_extra[k] ~= nil then return env_extra[k] end
    return FIT.MATH[k]
  end })
  local chunk, e = load(src, "fit", "t", env)
  if not chunk then error("式を読めません: " .. expr .. " (" .. tostring(e) .. ")") end
  local f = chunk()
  return function(x, p)
    local ok, v = pcall(f, x, p)
    if ok and type(v) == "number" then return v end
    return 0 / 0
  end
end

----------------------------------------------------------------------
-- よく使うモデルの名前 (fit=exp など) と、初期値の推定
----------------------------------------------------------------------
local function linreg(us, vs)                            -- v = a + b u
  local n, su, sv, suu, suv = #us, 0, 0, 0, 0
  for i = 1, n do su = su + us[i]; sv = sv + vs[i]; suu = suu + us[i] ^ 2; suv = suv + us[i] * vs[i] end
  local d = n * suu - su * su
  if d == 0 then return sv / n, 0 end
  return (suu * sv - suv * su) / d, (n * suv - su * sv) / d
end
local function minmax(t)
  local lo, hi = math.huge, -math.huge
  for _, v in ipairs(t) do if v < lo then lo = v end; if v > hi then hi = v end end
  return lo, hi
end
local function pos_all(t) for _, v in ipairs(t) do if not (v > 0) then return false end end return true end

local function sin_guess(xs, ys)                         -- y ≈ a sin(wx) + b cos(wx) + c を、w を走査して最もよく合う w を探す
  local xa, xb = minmax(xs)
  local span = math.max(xb - xa, 1e-12)
  local dmin = math.huge
  local order = {}
  for i = 1, #xs do order[i] = xs[i] end
  table.sort(order)
  for i = 2, #order do local d = order[i] - order[i - 1]; if d > 0 and d < dmin then dmin = d end end
  if dmin == math.huge then dmin = span end
  local wlo, whi = math.pi / span, math.pi / dmin
  local best, bw, ba, bb, bc = math.huge, wlo, 0, 0, 0
  local N = 600
  for k = 0, N do
    local w = wlo * (whi / wlo) ^ (k / N)
    local A, g = { { 0, 0, 0 }, { 0, 0, 0 }, { 0, 0, 0 } }, { 0, 0, 0 }
    for i = 1, #xs do
      local f = { math.sin(w * xs[i]), math.cos(w * xs[i]), 1 }
      for a = 1, 3 do g[a] = g[a] + f[a] * ys[i]; for b = 1, 3 do A[a][b] = A[a][b] + f[a] * f[b] end end
    end
    local c = solve(A, g, 3)
    if c then
      local ss = 0
      for i = 1, #xs do ss = ss + (ys[i] - (c[1] * math.sin(w * xs[i]) + c[2] * math.cos(w * xs[i]) + c[3])) ^ 2 end
      if ss < best then best, bw, ba, bb, bc = ss, w, c[1], c[2], c[3] end
    end
  end
  return bw, math.sqrt(ba * ba + bb * bb), math.atan(bb, ba), bc
end

local MODELS = {
  exp = function(xs, ys)
    local A, b = ys[1], 0
    if pos_all(ys) then local la, lb = linreg(xs, (function() local t = {}; for i, y in ipairs(ys) do t[i] = math.log(y) end return t end)()); A, b = math.exp(la), lb end
    return "A*exp(b*x)", { "A", "b" }, { A, b }
  end,
  expdecay = function(xs, ys)
    local xa, xb = minmax(xs)
    local C = ys[#ys]
    return "A*exp(-x/tau)+C", { "A", "tau", "C" }, { ys[1] - C, math.max((xb - xa) / 3, 1e-12), C }
  end,
  pow = function(xs, ys)
    local A, n = 1, 1
    if pos_all(xs) and pos_all(ys) then
      local lx, ly = {}, {}
      for i = 1, #xs do lx[i], ly[i] = math.log(xs[i]), math.log(ys[i]) end
      local la, lb = linreg(lx, ly); A, n = math.exp(la), lb
    end
    return "A*x^n", { "A", "n" }, { A, n }
  end,
  log = function(xs, ys)
    local lx = {}
    for i = 1, #xs do lx[i] = xs[i] > 0 and math.log(xs[i]) or 0 end
    local a, b = linreg(lx, ys)
    return "a + b*log(x)", { "a", "b" }, { a, b }
  end,
  gauss = function(xs, ys)
    local xa, xb = minmax(xs)
    local ym, im = -math.huge, 1
    for i, y in ipairs(ys) do if y > ym then ym, im = y, i end end
    return "A*exp(-(x-mu)^2/(2*sigma^2))", { "A", "mu", "sigma" }, { ym, xs[im], math.max((xb - xa) / 6, 1e-12) }
  end,
  lorentz = function(xs, ys)
    local xa, xb = minmax(xs)
    local ym, im = -math.huge, 1
    for i, y in ipairs(ys) do if y > ym then ym, im = y, i end end
    return "A/(1+((x-x0)/g)^2)", { "A", "x0", "g" }, { ym, xs[im], math.max((xb - xa) / 10, 1e-12) }
  end,
  sin = function(xs, ys)
    local w, A, phi, C = sin_guess(xs, ys)
    return "A*sin(w*x+phi)+C", { "A", "w", "phi", "C" }, { A, w, phi, C }
  end,
  dampsin = function(xs, ys)
    local xa, xb = minmax(xs)
    local w, A, phi, C = sin_guess(xs, ys)
    return "A*exp(-g*x)*sin(w*x+phi)+C", { "A", "g", "w", "phi", "C" }, { A, 1 / math.max(xb - xa, 1e-12), w, phi, C }
  end,
}
MODELS.expc = MODELS.expdecay
MODELS.decay = MODELS.expdecay
MODELS.gaussian = MODELS.gauss
MODELS.lorentzian = MODELS.lorentz
MODELS.damped = MODELS.dampsin
MODELS.sine = MODELS.sin

local function poly_spec(deg)
  local terms, names, p0 = {}, {}, {}
  for k = 0, deg do
    names[#names + 1] = "c" .. k
    p0[#p0 + 1] = 0
    terms[#terms + 1] = (k == 0) and "c0" or (k == 1 and "c1*x" or ("c" .. k .. "*x^" .. k))
  end
  return table.concat(terms, " + "), names, p0
end

-- fit= の指定から { expr, names, p0 } を作る。
--   poly2 / exp / expdecay / pow / log / gauss / lorentz / sin / dampsin    名前で選ぶ (初期値は自動)
--   "A*exp(-x/tau)+C; A=1, tau=2, C=0"                                      式と初期値 (初期値は省略可。省略すると 1)
function FIT.spec(str, xs, ys)
  str = tostring(str):match("^%s*(.-)%s*$")
  local key = str:lower()
  local deg = key:match("^poly(%d+)$") or key:match("^p(%d+)$")
  if deg then return poly_spec(tonumber(deg)) end
  if MODELS[key] then return MODELS[key](xs, ys) end
  local expr, init = str:match("^(.-);(.*)$")
  if not expr then expr, init = str, "" end
  expr = expr:match("^%s*(.-)%s*$")
  expr = expr:gsub("^[%a_][%w_]*%s*%(%s*x%s*%)%s*=%s*", "")           -- "f(x) = ..." と書いてもよい
  expr = expr:gsub("^y%s*=%s*", "")
  local names, p0, given = {}, {}, {}
  for item in init:gmatch("[^,;]+") do
    local nm, v = item:match("^%s*([%a_][%w_]*)%s*=%s*(.-)%s*$")
    if nm then
      given[nm] = tonumber(v)
      if given[nm] == nil then error("初期値が数ではありません: " .. item) end
      names[#names + 1] = nm
    else
      nm = item:match("^%s*([%a_][%w_]*)%s*$")
      if nm then names[#names + 1] = nm end
    end
  end
  if #names == 0 then names = FIT.params_of(expr) end
  if #names == 0 then error("フィットするパラメーター (a, b など) が式にありません: " .. expr) end
  for i, nm in ipairs(names) do p0[i] = given[nm] or 1 end
  return expr, names, p0
end

----------------------------------------------------------------------
-- フィットした式の TeX 表示
----------------------------------------------------------------------
local GREEK = { alpha = 1, beta = 1, gamma = 1, delta = 1, epsilon = 1, varepsilon = 1, zeta = 1, eta = 1, theta = 1, iota = 1, kappa = 1,
                lambda = 1, mu = 1, nu = 1, xi = 1, rho = 1, sigma = 1, tau = 1, phi = 1, varphi = 1, chi = 1, psi = 1, omega = 1,
                Gamma = 1, Delta = 1, Theta = 1, Lambda = 1, Xi = 1, Pi = 1, Sigma = 1, Phi = 1, Psi = 1, Omega = 1 }
function FIT.symtex(name)
  if name == "pi" then return "\\pi" end
  local base, sub = name:match("^([%a]+)_?([%w]+)$")
  if base and name:find("[%d_]") and not GREEK[name] then
    local b = (#base == 1 or GREEK[base]) and (GREEK[base] and ("\\" .. base) or base) or ("\\mathrm{" .. base .. "}")
    return b .. "_{" .. sub .. "}"
  end
  if GREEK[name] then return "\\" .. name end
  if #name == 1 then return name end
  return "\\mathrm{" .. name:gsub("_", "\\_") .. "}"
end

local function numtex(v, sig)
  sig = sig or 4
  if v ~= v then return "\\mathrm{NaN}" end
  if v == math.huge then return "\\infty" end
  if v == 0 then return "0" end
  local a = math.abs(v)
  if a >= 10 ^ (sig + 1) or a < 1e-3 then
    local s = string.format("%." .. (sig - 1) .. "e", a)
    local m, e = s:match("^([%d%.]+)e([%+%-]%d+)$")
    m = m:gsub("0+$", ""):gsub("%.$", "")
    return m .. "\\times10^{" .. tostring(tonumber(e)) .. "}", true
  end
  local s = string.format("%." .. sig .. "g", a)
  if s:find("e") then s = string.format("%.0f", a) end
  return s
end
FIT.numtex = numtex

-- 数 ± 標準不確かさ (不確かさの上 1〜2 桁に合わせる)。大きすぎる・小さすぎる数は (m ± s)×10^k
function FIT.pm(v, e, sig)
  if v ~= v then return "\\mathrm{NaN}" end
  if not (type(e) == "number" and e > 0 and e < math.huge) then
    local s, sci = numtex(v, sig or 4)
    return (v < 0 and "-" or "") .. s
  end
  local k = 0
  local ref = (v ~= 0) and math.abs(v) or e
  if ref >= 1e4 or ref < 1e-2 then k = math.floor(math.log(ref, 10) + 1e-12) end
  local vv, ee = v / 10 ^ k, e / 10 ^ k
  local d = math.floor(math.log(ee, 10) + 1e-12)
  local lead = math.floor(ee / 10 ^ d + 1e-9)
  local dec = -d + ((lead <= 2) and 1 or 0)
  if dec < 0 then dec = 0 end
  local fv = string.format("%." .. dec .. "f", vv)
  local fe = string.format("%." .. dec .. "f", ee)
  if fv == "-0" or fv:match("^%-0%.?0*$") then fv = fv:sub(2) end
  local body = fv .. "\\pm" .. fe
  if k ~= 0 then return "(" .. body .. ")\\times10^{" .. k .. "}" end
  return body
end

function FIT.params_tex(names, p, err, sig)
  local t = {}
  for i, nm in ipairs(names) do t[#t + 1] = FIT.symtex(nm) .. "=" .. FIT.pm(p[i], err and err[i], sig) end
  return table.concat(t, ",\\ ")
end

-- ---- 式の構文木 ----
local function tokenize(s)
  local toks, i = {}, 1
  while i <= #s do
    local c = s:sub(i, i)
    if c:match("%s") then i = i + 1
    else
      local num = s:match("^%d+%.?%d*[eE][%+%-]?%d+", i) or s:match("^%.%d+[eE][%+%-]?%d+", i) or s:match("^%d+%.?%d*", i) or s:match("^%.%d+", i)
      if num then toks[#toks + 1] = { t = "num", v = tonumber(num) }; i = i + #num
      else
        local id = s:match("^[%a_][%w_]*", i)
        if id then toks[#toks + 1] = { t = "id", v = id }; i = i + #id
        else toks[#toks + 1] = { t = "op", v = c }; i = i + 1 end
      end
    end
  end
  return toks
end

local function parse_tree(s)
  s = s:gsub("%*%*", "^")
  local toks, pos = tokenize(s), 1
  local function peek() return toks[pos] end
  local function isop(v) local t = toks[pos]; return t and t.t == "op" and t.v == v end
  local expr, unary
  local function atom()
    local t = toks[pos]
    if not t then error("式が途中で終わっています") end
    if t.t == "num" then pos = pos + 1; return { k = "num", v = t.v } end
    if t.t == "id" then
      pos = pos + 1
      if isop("(") then
        pos = pos + 1
        local args = {}
        if not isop(")") then
          repeat
            args[#args + 1] = expr()
            local more = isop(",")
            if more then pos = pos + 1 end
          until not more
        end
        if not isop(")") then error("括弧が閉じていません") end
        pos = pos + 1
        return { k = "call", f = t.v, args = args }
      end
      return { k = "id", v = t.v }
    end
    if isop("(") then
      pos = pos + 1
      local e = expr()
      if not isop(")") then error("括弧が閉じていません") end
      pos = pos + 1
      return e
    end
    error("式を読めません: " .. tostring(t.v))
  end
  local function power()
    local b = atom()
    if isop("^") then pos = pos + 1; return { k = "pow", b, unary() } end
    return b
  end
  unary = function()
    if isop("-") then pos = pos + 1; return { k = "neg", unary() } end
    if isop("+") then pos = pos + 1; return unary() end
    return power()
  end
  local function term()
    local l = unary()
    while isop("*") or isop("/") do
      local op = toks[pos].v; pos = pos + 1
      l = { k = (op == "*") and "mul" or "div", l, unary() }
    end
    return l
  end
  expr = function()
    local l = term()
    while isop("+") or isop("-") do
      local op = toks[pos].v; pos = pos + 1
      l = { k = (op == "+") and "add" or "sub", l, term() }
    end
    return l
  end
  local tree = expr()
  if pos <= #toks then error("式を読めません: " .. tostring(toks[pos].v)) end
  return tree
end

-- 符号を外に出す: (負か, 符号を除いた木)
local function strip(n)
  if n.k == "num" and n.v < 0 then return true, { k = "num", v = -n.v } end
  if n.k == "neg" then local s, a = strip(n[1]); return not s, a end
  if n.k == "mul" or n.k == "div" then
    local s1, l = strip(n[1])
    local s2, r = strip(n[2])
    return s1 ~= s2, { k = n.k, l, r }
  end
  return false, n
end

local FN_TEX = { sin = "\\sin", cos = "\\cos", tan = "\\tan", asin = "\\arcsin", acos = "\\arccos", atan = "\\arctan",
                 sinh = "\\sinh", cosh = "\\cosh", tanh = "\\tanh", ln = "\\ln", log = "\\ln", log10 = "\\log_{10}", erf = "\\mathrm{erf}" }

-- 木 → TeX。戻り値: 文字列, 結合の強さ (1 和, 2 積, 6 分数, 7 べき, 8 以上は括弧なしで使える)
local function render(n, sub, o)
  local R
  local function full(t)
    local s, a = strip(t)
    local str = R(a)
    return (s and "-" or "") .. str
  end
  local function wrap(t, minprec)
    local s, prec = R(t)
    if prec < minprec then return "\\left(" .. s .. "\\right)", 8 end
    return s, prec
  end
  R = function(t)
    if t.k == "num" then
      local s, sci = numtex(math.abs(t.v), o.sig)
      if t.v < 0 then return "-" .. s, 3 end
      return s, sci and 2 or 9
    elseif t.k == "id" then
      if t.v == "x" then return o.xname or "x", 9 end
      return FIT.symtex(t.v), 9
    elseif t.k == "neg" then
      local s = R(t[1])
      return "-" .. s, 3
    elseif t.k == "add" or t.k == "sub" then
      local neg, r = strip(t[2])
      if t.k == "sub" then neg = not neg end
      local lneg, l = strip(t[1])
      local ls = (lneg and "-" or "") .. R(l)
      local rs = R(r)
      if r.k == "add" or r.k == "sub" then rs = "\\left(" .. rs .. "\\right)" end
      return ls .. (neg and " - " or " + ") .. rs, 1
    elseif t.k == "mul" then
      local l, r = t[1], t[2]
      local ls, lp = wrap(l, 2)
      local rs, rp = wrap(r, 2)
      local lnum = (l.k == "num") or (sub and l.k == "id" and sub[l.v] ~= nil)
      local lone = l.k == "num" and l.v == 1
      local rone = r.k == "num" and r.v == 1
      if lone then return rs, rp end
      if rone then return ls, lp end
      if rs:match("^%d") then return ls .. "\\times " .. rs, 2 end
      if lp == 2 and ls:find("times") then return ls .. "\\," .. rs, 2 end
      return ls .. (lnum and "\\," or "\\,") .. rs, 2
    elseif t.k == "div" then
      if o._inl then                                                  -- 指数の中は x/1.75 のように横に書く (小さくならない)
        local a, b = full(t[1]), full(t[2])
        if b:find("[%+%-]") and not b:match("^%-?[%d%.]+\\times10%^{%-?%d+}$") then b = "\\left(" .. b .. "\\right)" end
        if a:find(" [%+%-] ") then a = "\\left(" .. a .. "\\right)" end
        return a .. "/" .. b, 4
      end
      return "\\frac{" .. full(t[1]) .. "}{" .. full(t[2]) .. "}", 6
    elseif t.k == "pow" then
      local bs = wrap(t[1], 8)
      local old = o._inl; o._inl = true
      local ex = full(t[2])
      o._inl = old
      return bs .. "^{" .. ex .. "}", 7
    elseif t.k == "call" then
      local f, args = t.f, t.args
      local inner = {}
      local old = o._inl
      if f == "exp" then o._inl = true end
      for i, a in ipairs(args) do inner[i] = full(a) end
      o._inl = old
      local u = table.concat(inner, ", ")
      if f == "exp" then return "e^{" .. u .. "}", 7 end
      if f == "sqrt" then return "\\sqrt{" .. u .. "}", 8 end
      if f == "abs" then return "\\left|" .. u .. "\\right|", 8 end
      if FN_TEX[f] then return FN_TEX[f] .. "\\left(" .. u .. "\\right)", 8 end
      return "\\mathrm{" .. f:gsub("_", "\\_") .. "}\\left(" .. u .. "\\right)", 8
    end
    error("式を表示できません")
  end
  return full(n)
end

-- フィットした式を TeX にする。 o.lhs (既定 y)、o.sig (有効数字、既定 4)、o.sym=true なら文字のまま
function FIT.eqn(expr, names, vals, o)
  o = o or {}
  local tree = parse_tree(expr)
  if not o.sym then
    local sub = {}
    for i, nm in ipairs(names) do sub[nm] = vals[i] end
    local function subst(t)
      if t.k == "id" and sub[t.v] ~= nil then return { k = "num", v = sub[t.v] } end
      local c = {}
      for k, v in pairs(t) do c[k] = v end
      for i = 1, #t do c[i] = subst(t[i]) end
      if t.args then c.args = {}; for i, a in ipairs(t.args) do c.args[i] = subst(a) end end
      return c
    end
    tree = subst(tree)
  end
  local body = render(tree, nil, o)
  return (o.lhs or "y") .. " = " .. body
end

-- ---- fitalign: 図の中・本文に、フィットの結果を書く ----
--   \begin{fitalign}[bottomright, params, r2] ... \end{fitalign}
--   位置: topleft topright bottomleft bottomright (top/bottom/left/right も可、x=, y= で図の割合の座標)
--   内容: eq (式) params (係数±標準不確かさ) r2 (決定係数)。既定は eq と params。noeq noparams で消す
--   n=2 (2 番目のフィット)  lhs=V (左辺の名前)  sig=4 (有効数字)
function FIT.align_opts(str)
  local o = { eq = true, params = true, r2 = false, top = true, left = true }
  local seen_v, seen_h = false, false
  local s0 = tostring(str or ""):gsub("(%a)_{([^}]*)}", "%1_%2"):gsub("[%[%]{}]", " ")
  for tok in s0:gmatch("[^,%s]+") do
    local k, v = tok:match("^([%a]+)=(.+)$")
    if k then
      if k == "x" then o.x = tonumber(v) elseif k == "y" then o.y = tonumber(v)
      elseif k == "n" or k == "fit" then o.n = tonumber(v)
      elseif k == "lhs" or k == "yname" then o.lhs = v
      elseif k == "sig" then o.sig = tonumber(v) end
    else
      local w = tok:lower():gsub("[-_]", "")
      local function pos(s)
        if s == "top" then o.top = true; seen_v = true elseif s == "bottom" then o.top = false; seen_v = true
        elseif s == "left" then o.left = true; seen_h = true elseif s == "right" then o.left = false; seen_h = true end
      end
      if w == "topleft" or w == "lefttop" then pos("top"); pos("left")
      elseif w == "topright" or w == "righttop" then pos("top"); pos("right")
      elseif w == "bottomleft" or w == "leftbottom" then pos("bottom"); pos("left")
      elseif w == "bottomright" or w == "rightbottom" then pos("bottom"); pos("right")
      elseif w == "top" or w == "bottom" or w == "left" or w == "right" then pos(w)
      elseif w == "params" or w == "param" then o.params = true
      elseif w == "noparams" then o.params = false
      elseif w == "r2" then o.r2 = true
      elseif w == "nor2" then o.r2 = false
      elseif w == "eq" then o.eq = true
      elseif w == "noeq" then o.eq = false
      elseif w == "num" then o.num = true
      else o.names = o.names or {}; o.names[#o.names + 1] = tok end
    end
  end
  return o
end

-- 本文用: align* (式 / 係数 / R^2) を作る。res は P.last_fit の形 { expr, names, r }
function FIT.align_body(res, o)
  local r = res.r
  local rows = {}
  if o.eq and res.expr then
    local eq = FIT.eqn_of(res, { lhs = o.lhs or "y", sig = o.sig or 4 })
    local lhs, rhs = eq:match("^(.-) = (.*)$")
    rows[#rows + 1] = lhs .. " &= " .. rhs
  end
  if o.params then
    for i, nm in ipairs(res.names) do
      rows[#rows + 1] = FIT.symtex(nm) .. " &= " .. FIT.pm(r.p[i], r.err and r.err[i], o.sig or 4)
    end
  end
  if o.r2 and r.r2 and r.r2 == r.r2 then rows[#rows + 1] = string.format("R^{2} &= %.4f", r.r2) end
  if #rows == 0 then return "" end
  local env = o.num and "align" or "align*"
  return "\\begin{" .. env .. "} " .. table.concat(rows, " \\\\ ") .. " \\end{" .. env .. "}"
end

-- フィットの結果を、記録して、名前 (\equiv で付けた名前) でも引けるようにする
function P.fit_key(s) return (tostring(s):gsub("[%s{}\\]", ""):gsub("^mathrm", "")) end
function P.reg_fit(res, name)
  P.fit_list = P.fit_list or {}
  P.fit_list[#P.fit_list + 1] = res
  P.last_fit = res
  if name then P.fit_names = P.fit_names or {}; P.fit_names[P.fit_key(name)] = res end
end

-- フィットの結果 (固定した定数も数にして) の式
function FIT.eqn_of(res, o)
  return FIT.eqn(res.expr, res.enames or res.names, res.evals or res.r.p, o)
end

-- 係数を n 個ずつ 1 行にした TeX の文字列の並び (図の中用)
function FIT.params_chunks(names, p, err, sig, per)
  local out, cur = {}, {}
  for i, nm in ipairs(names) do
    cur[#cur + 1] = FIT.symtex(nm) .. "=" .. FIT.pm(p[i], err and err[i], sig)
    if #cur == (per or 2) or i == #names then out[#out + 1] = "$" .. table.concat(cur, ",\\ ") .. "$"; cur = {} end
  end
  return out
end
function P.name_fit(res, name) P.fit_names = P.fit_names or {}; P.fit_names[P.fit_key(name)] = res end
