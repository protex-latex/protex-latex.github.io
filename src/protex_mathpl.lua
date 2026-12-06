-- ProTeX の \begin{mathematicapl}: Mathematica 環境の強化版。使うときだけ読み込まれる (通常の mathematica 環境は軽いまま)。
--   integrate (多項式の不定積分・定積分、ほかは数値積分)、limit (数値の極限)、sum / product (変数つき)、eigenvalues、
--   行列を {{1,2},{3,4}} の形で渡す det / inverse / transpose / dot / matrixpower、複素数・4 元数 (quaternion)。
local M = {}
local floor = math.floor

local function nested(x)
  return type(x) == "table" and getmetatable(x) == nil and type(x[1]) == "table" and getmetatable(x[1]) == nil
end

local function tidy(v)
  if type(v) ~= "number" then return v end
  if v ~= v or v == math.huge or v == -math.huge then return v end
  local r = tonumber(string.format("%.10g", v))
  if math.abs(r - floor(r + 0.5)) < 1e-9 * math.max(1, math.abs(r)) then return math.tointeger(floor(r + 0.5)) or floor(r + 0.5) end
  return r
end

local installed = false
local function install(C)
  installed = true
  local H = C.P.hyper()
  local N = C.NAMED
  local function hv(x) return C.val(x) end
  N.quaternion = function(w, x, y, z) return H.new(C.tofloat(hv(w or 0)), C.tofloat(hv(x or 0)), C.tofloat(hv(y or 0)), C.tofloat(hv(z or 0)), 4) end
  N.complex = function(a, b) return H.new(C.tofloat(hv(a or 0)), C.tofloat(hv(b or 0)), 0, 0, 2) end
  local function wrap(name, hf)
    local orig = N[name]
    N[name] = function(x, ...)
      if H.is(x) then return hf(x, ...) end
      return orig(x, ...)
    end
  end
  wrap("abs", H.abs); wrap("conj", H.conj); wrap("exp", H.exp); wrap("log", H.log); wrap("sqrt", H.sqrt); wrap("sin", H.sin); wrap("cos", H.cos)
  wrap("re", H.real); wrap("im", H.imag)
  N.arg = function(x) return H.arg(x) end
  N.norm = function(x) return H.abs(x) end
  N.inverse = (function(orig) return function(x) if H.is(x) then return H.inv(x) end return orig(x) end end)(N.inverse)
  N.unit = function(x) return H.unit(x) end
  N.qrotate = function(q, v) local x, y, z = H.rotate(q, C.tofloat(hv(v[1])), C.tofloat(hv(v[2])), C.tofloat(hv(v[3]))); return { x, y, z } end
  N.qaxis = function(th, x, y, z) return H.axis(C.tofloat(hv(th)), C.tofloat(hv(x)), C.tofloat(hv(y)), C.tofloat(hv(z))) end
  N.slerp = function(a, b, t) return H.slerp(a, b, C.tofloat(hv(t))) end
end

local function qr_eigs(A, n)
  -- 実行列の固有値 (Hessenberg なし・シフトつき QR 法の簡易版)。実数の固有値だけ返す。複素数があれば nil
  local function copy(m) local r = {}; for i = 1, n do r[i] = {}; for j = 1, n do r[i][j] = m[i][j] end end return r end
  local a = copy(A)
  for _ = 1, 500 do
    local mu = a[n][n]
    for i = 1, n do a[i][i] = a[i][i] - mu end
    -- Gram-Schmidt による QR
    local Q, R = {}, {}
    for i = 1, n do Q[i] = {}; R[i] = {}; for j = 1, n do Q[i][j] = 0; R[i][j] = 0 end end
    for j = 1, n do
      local v = {}
      for i = 1, n do v[i] = a[i][j] end
      for k = 1, j - 1 do
        local d = 0; for i = 1, n do d = d + Q[i][k] * a[i][j] end
        R[k][j] = d
        for i = 1, n do v[i] = v[i] - d * Q[i][k] end
      end
      local nr = 0; for i = 1, n do nr = nr + v[i] * v[i] end; nr = math.sqrt(nr)
      R[j][j] = nr
      for i = 1, n do Q[i][j] = nr > 1e-300 and v[i] / nr or 0 end
    end
    local b = {}
    for i = 1, n do b[i] = {}; for j = 1, n do local s = 0; for k = 1, n do s = s + R[i][k] * Q[k][j] end b[i][j] = s end end
    for i = 1, n do b[i][i] = b[i][i] + mu end
    a = b
    local off = 0
    for i = 2, n do for j = 1, i - 1 do off = off + math.abs(a[i][j]) end end
    if off < 1e-13 then break end
  end
  local out = {}
  for i = 1, n do out[i] = a[i][i] end
  -- 下三角が消えていなければ (複素固有値)、失敗
  for i = 2, n do for j = 1, i - 1 do if math.abs(a[i][j]) > 1e-6 then return nil end end end
  table.sort(out, function(x, y) return math.abs(x) > math.abs(y) end)
  return out
end

local function limit_core(f, a)
    local s = (a == math.huge or a == -math.huge) and 1 or math.max(1, math.abs(a))
    if a == math.huge or a == -math.huge then
      local sg = a > 0 and 1 or -1
      local v1, v2 = f(sg * 1e5), f(sg * 1e6)
      if math.abs(v1 - v2) > 1e-3 * math.max(1, math.abs(v2)) then error("limit: 収束しません") end
      return tidy(v2)
    end
    local function g(h) return (f(a + h) + f(a - h)) / 2 end
    local h = 1e-3 * s
    local r = (4 * g(h / 2) - g(h)) / 3
    local l1, r1 = f(a - 1e-5 * s), f(a + 1e-5 * s)
    if math.abs(l1 - r1) > 1e-3 * math.max(1, math.abs(r1)) then error("limit: 左右の極限が一致しません (" .. string.format("%.6g", l1) .. " と " .. string.format("%.6g", r1) .. ")") end
    return tidy(r)
end
M.limit_core = limit_core

function M.hook(name, n, env, C)
  if not installed then install(C) end
  local ev, val, tofloat = C.ev, C.val, C.tofloat
  local args = n.args
  if name == "integrate" and #args >= 2 then
    local var = args[2].name
    local expr = ev(args[1], env)
    if #args >= 4 then
      local lo, hi = ev(args[3], env), ev(args[4], env)
      local cs, deg = C.poly_coeffs(expr, var)
      if cs and C.P.sym then
        local X = C.s_sym(var)
        local F = 0
        for i = 0, deg do if cs[i] ~= nil and cs[i] ~= 0 then F = F + cs[i] * C.qdiv(1, i + 1) * X ^ (i + 1) end end
        return true, C.s_subs(F, { [var] = hi }) - C.s_subs(F, { [var] = lo })
      end
      local a, b = tofloat(val(lo)), tofloat(val(hi))
      return true, C.nintegrate(function(x) return C.numval(ev(args[1], setmetatable({ [var] = x }, { __index = env }))) end, a, b)
    end
    local cs, deg = C.poly_coeffs(expr, var)
    if not cs then error("integrate: 不定積分は多項式だけ対応しています (定積分は数値で求めます: integrate(式, x, 下端, 上端))") end
    local X = C.s_sym(var)
    local F = 0
    for i = 0, deg do if cs[i] ~= nil and cs[i] ~= 0 then F = F + cs[i] * C.qdiv(1, i + 1) * X ^ (i + 1) end end
    return true, F
  elseif name == "limit" and #args >= 3 then
    local var = args[2].name
    local a = tofloat(val(ev(args[3], env)))
    local function f(x) return C.numval(ev(args[1], setmetatable({ [var] = x }, { __index = env }))) end
    return true, M.limit_core(f, a)
  elseif name == "nsolve" and #args == 3 and args[2].k == "var" then
    local var, eq = args[2].name, args[1]
    local x0 = tofloat(val(ev(args[3], env)))
    local function g(x)
      local loc = setmetatable({ [var] = x }, { __index = env })
      if eq.k == "cmp" then return val(ev(eq[1], loc)) - val(ev(eq[2], loc)) end
      return val(ev(eq, loc))
    end
    return true, { { __rule = true, var = var, val = C.find_root(g, x0) } }
  elseif (name == "sum" or name == "product") and #args == 4 and args[2].k == "var" then
    local var = args[2].name
    local lo, hi = val(ev(args[3], env)), val(ev(args[4], env))
    local acc = (name == "sum") and 0 or 1
    for i = math.tointeger(lo) or floor(lo), math.tointeger(hi) or floor(hi) do
      local v = ev(args[1], setmetatable({ [var] = i }, { __index = env }))
      if name == "sum" then acc = acc + v else acc = acc * v end
    end
    return true, acc
  end
  -- 行列を {{1,2},{3,4}} で渡す関数
  local MATF = { det = 1, inverse = 1, transpose = 1, eigenvalues = 1, dot = 1, matrixpower = 1, trace = 1 }
  if MATF[name] then
    local a = {}
    for i, x in ipairs(args) do
      local v = ev(x, env)
      if nested(v) then v = C.mk_mat(v) end
      a[i] = v
    end
    if name == "trace" then local t = 0; for i, r in ipairs(a[1].rows) do t = t + r[i] end return true, t end
    if name == "matrixpower" then
      local m, k = a[1], math.tointeger(val(a[2]))
      local r = C.mk_mat((function() local o = {}; for i = 1, #m.rows do o[i] = {}; for j = 1, #m.rows do o[i][j] = (i == j) and 1 or 0 end end return o end)())
      for _ = 1, k do r = r * m end
      return true, r
    end
    if name == "eigenvalues" then
      local m = a[1]
      local nn = #m.rows
      local A = {}
      for i = 1, nn do A[i] = {}; for j = 1, nn do A[i][j] = tofloat(val(m.rows[i][j])) end end
      if nn == 2 then
        local tr, de = A[1][1] + A[2][2], A[1][1] * A[2][2] - A[1][2] * A[2][1]
        local disc = tr * tr / 4 - de
        if disc >= 0 then
          local s = math.sqrt(disc)
          local l1, l2 = tr / 2 + s, tr / 2 - s
          if math.abs(l2) > math.abs(l1) then l1, l2 = l2, l1 end
          return true, { tidy(l1), tidy(l2) }
        end
        local H = C.P.hyper()
        local s = math.sqrt(-disc)
        return true, { H.new(tidy(tr / 2), tidy(s), 0, 0, 2), H.new(tidy(tr / 2), tidy(-s), 0, 0, 2) }
      end
      local e = qr_eigs(A, nn)
      if not e then error("eigenvalues: 複素数の固有値をもつ 3 次以上の行列には対応していません") end
      for i, v in ipairs(e) do e[i] = tidy(v) end
      return true, e
    end
    return true, C.NAMED[name](table.unpack(a))
  end
  return false
end

return M
