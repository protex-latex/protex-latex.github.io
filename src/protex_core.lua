-- ProTeX: TeX の文書の中で計算して結果を組版する (LuaLaTeX に組み込まれた Lua だけで動く。外部のプログラムは不要)
-- この部分は protex.sty に組み込まれる。単体でも texlua で読み込んでテストできる。
local P = {}
protex = P

----------------------------------------------------------------------
-- 小さな道具
----------------------------------------------------------------------
local function trim(s) return (s:gsub("^%s+", ""):gsub("%s+$", "")) end
local function warn(msg)
  if texio and texio.write_nl then texio.write_nl("protex warning: " .. msg) else io.stderr:write("protex warning: " .. msg .. "\n") end
end

-- 対応する } を探す (s の pos 文字目が '{')
local function match_brace(s, pos)
  local d, i = 0, pos
  while i <= #s do
    local c = s:sub(i, i)
    if c == "\\" then i = i + 1
    elseif c == "{" then d = d + 1
    elseif c == "}" then d = d - 1; if d == 0 then return i end end
    i = i + 1
  end
  return nil
end

-- 行コメント (% 以降) を取り除く。\text{...} の中の % と \% は残す。戻り値: コード部分, コメント部分
local function split_comment(line)
  local i, n = 1, #line
  while i <= n do
    if line:sub(i, i + 5) == "\\text{" then
      local j = match_brace(line, i + 5)
      i = (j or n) + 1
    elseif line:sub(i, i) == "\\" then i = i + 2
    elseif line:sub(i, i) == "%" then return line:sub(1, i - 1), line:sub(i)
    else i = i + 1 end
  end
  return line, ""
end

----------------------------------------------------------------------
-- 十進数の丸めと書式 (Python の Decimal の ROUND_HALF_UP と同じ)
----------------------------------------------------------------------
-- |x| の最短の十進表現: 数字列 d と、先頭の桁の指数 e
local function dec_parts(x)
  if x == 0 then return "0", 0 end
  x = math.abs(x)
  for n = 1, 17 do
    local s = string.format("%." .. (n - 1) .. "e", x)
    if tonumber(s) == x or n == 17 then
      local m, ex = s:match("^([%d%.]+)e([+-]%d+)$")
      return (m:gsub("%.", "")), tonumber(ex)
    end
  end
end

local function incr(N)  -- 数字列に 1 を足す
  local t, i = {}, #N
  for k = 1, #N do t[k] = N:byte(k) - 48 end
  while i >= 1 do
    if t[i] == 9 then t[i] = 0; i = i - 1 else t[i] = t[i] + 1; break end
  end
  local s = table.concat(t)
  if i == 0 then s = "1" .. s end
  return s
end

-- |x| を 10^q の倍数に四捨五入 (half up)。戻り値: 整数の数字列 N (値は N*10^q)
local function round_q(x, q)
  local d, e = dec_parts(x)
  if x == 0 then return "0" end
  local keep = e - q + 1
  if keep <= 0 then
    if keep == 0 and tonumber(d:sub(1, 1)) >= 5 then return "1" else return "0" end
  end
  local n = #d
  if keep >= n then return d .. string.rep("0", keep - n) end
  local N = d:sub(1, keep)
  if tonumber(d:sub(keep + 1, keep + 1)) >= 5 then N = incr(N) end
  return N
end

-- N*10^sc を、小数点以下 decimals 桁で書く
local function fixed(N, sc, decimals)
  decimals = math.max(decimals, 0)
  local s
  if sc >= 0 then
    s = N .. string.rep("0", sc)
    if decimals > 0 then s = s .. "." .. string.rep("0", decimals) end
  else
    local frac = -sc
    if #N <= frac then N = string.rep("0", frac - #N + 1) .. N end
    local ip, fp = N:sub(1, #N - frac), N:sub(#N - frac + 1)
    if decimals > frac then fp = fp .. string.rep("0", decimals - frac) end
    s = ip .. (#fp > 0 and ("." .. fp) or "")
  end
  return s
end

local function adj_exp(N, q)  -- N*10^q の先頭の桁の指数 (N=0 のとき nil)
  local t = N:gsub("^0+", "")
  if t == "" then return nil end
  return #t - 1 + q
end

local function sig_round(x, n)
  local d, e = dec_parts(x)
  local q = e - n + 1
  local N = round_q(x, q)
  if #N:gsub("^0+", "") > n then e = e + 1; q = e - n + 1; N = round_q(x, q) end
  return N, q, e
end

local function default_sig(s)
  local d = dec_parts(s)
  return d:sub(1, 1) == "1" and 2 or 1
end

local function exp_tex(f) return "\\times 10^{" .. f .. "}" end

-- (値の文字列, 不確かさの文字列 または nil, 指数 f または nil)
local function format_parts(v, s, sig, digits, sci)
  digits = digits or 4
  local neg = v < 0
  local sign = neg and "-" or ""
  if s == nil or s == 0 or s ~= s or s == math.huge or v ~= v or math.abs(v) == math.huge then
    if v ~= v then return "\\text{NaN}" end
    if v == math.huge then return "\\infty" elseif v == -math.huge then return "-\\infty" end
    if v == 0 then return "0" end
    local N, q, e = sig_round(v, digits)
    local f = nil
    if sci == true or (sci == nil and not (e >= -3 and e < 6)) then f = e end
    if f == nil then return sign .. fixed(N, q, digits - 1 - e) end
    return sign .. fixed(N, q - f, digits - 1), nil, f
  end
  s = math.abs(s)
  local n = sig or default_sig(s)
  local Ns, qs, es = sig_round(s, n)
  local q = es - n + 1
  local Nv = round_q(v, q)
  local ev = adj_exp(Nv, q) or es
  local top = math.max(ev, es)
  local f = nil
  if sci == true or (sci == nil and not (top >= -3 and top < 6)) then f = top end
  local dec = -(es - n + 1)
  local isz = (adj_exp(Nv, q) == nil)
  local vs_sign = (neg and not isz) and "-" or ""
  if f == nil then return vs_sign .. fixed(Nv, q, dec), fixed(Ns, q, dec), nil end
  return vs_sign .. fixed(Nv, q - f, dec + f), fixed(Ns, q - f, dec + f), f
end

----------------------------------------------------------------------
-- 不確かさをもつ数 U  (値 v と、各独立源に対する偏微分 d)
----------------------------------------------------------------------
local U = {}
U.__index = U
local SRC, nsrc = {}, 0
P.mode = "correlated"
local function isU(x) return getmetatable(x) == U end

local function new_source(v, s, label)
  nsrc = nsrc + 1
  SRC[nsrc] = { s = s, label = label, v = v }
  return nsrc
end

function U.meas(v, s, label)
  v, s = tonumber(v), math.abs(tonumber(s))
  if s == 0 then return setmetatable({ v = v, d = {} }, U) end
  return setmetatable({ v = v, d = { [new_source(v, s, label)] = 1.0 } }, U)
end

function U.sigma(self)
  local t = 0
  for k, g in pairs(self.d) do t = t + (g * SRC[k].s) ^ 2 end
  return math.sqrt(t)
end

local function lift(x)
  if isU(x) then return x end
  if type(x) == "number" then return setmetatable({ v = x, d = {} }, U) end
  if type(x) == "table" and x.n and x.d then return setmetatable({ v = x.n / x.d, d = {} }, U) end   -- 有理数
  error("不確かさのある値と演算できない型: " .. type(x))
end

local function combine(v, parts)
  if P.mode == "independent" then
    local t = 0
    for _, pr in ipairs(parts) do t = t + (pr[2] * U.sigma(pr[1])) ^ 2 end
    t = math.sqrt(t)
    if t > 0 then return U.meas(v, t) end
    return setmetatable({ v = v, d = {} }, U)
  end
  local d = {}
  for _, pr in ipairs(parts) do
    for k, g in pairs(pr[1].d) do d[k] = (d[k] or 0) + pr[2] * g end
  end
  return setmetatable({ v = v, d = d }, U)
end

U.__add = function(a, b) a, b = lift(a), lift(b); return combine(a.v + b.v, { { a, 1 }, { b, 1 } }) end
U.__sub = function(a, b) a, b = lift(a), lift(b); return combine(a.v - b.v, { { a, 1 }, { b, -1 } }) end
U.__mul = function(a, b) a, b = lift(a), lift(b); return combine(a.v * b.v, { { a, b.v }, { b, a.v } }) end
U.__div = function(a, b)
  a, b = lift(a), lift(b)
  if b.v == 0 then error("0で割りました") end
  return combine(a.v / b.v, { { a, 1 / b.v }, { b, -a.v / b.v ^ 2 } })
end
U.__pow = function(a, b)
  a, b = lift(a), lift(b)
  local r = a.v ^ b.v
  local parts = {}
  if next(a.d) then parts[#parts + 1] = { a, a.v ~= 0 and b.v * a.v ^ (b.v - 1) or 0 } end
  if next(b.d) and a.v > 0 then parts[#parts + 1] = { b, r * math.log(a.v) } end
  return combine(r, parts)
end
U.__unm = function(a) return combine(-a.v, { { a, -1 } }) end
U.__lt = function(a, b) return lift(a).v < lift(b).v end
U.__le = function(a, b) return lift(a).v <= lift(b).v end
U.__tostring = function(a) return string.format("%.10g ± %.3g", a.v, U.sigma(a)) end

local FUNC = {
  sin = { math.sin, math.cos }, cos = { math.cos, function(x) return -math.sin(x) end },
  tan = { math.tan, function(x) return 1 / math.cos(x) ^ 2 end },
  exp = { math.exp, math.exp }, ln = { math.log, function(x) return 1 / x end },
  log = { function(x) return math.log(x, 10) end, function(x) return 1 / (x * math.log(10)) end },
  sqrt = { math.sqrt, function(x) return 0.5 / math.sqrt(x) end },
  cbrt = { function(x) if x >= 0 then return x ^ (1 / 3) end; return -((-x) ^ (1 / 3)) end, function(x) return 1 / (3 * math.abs(x) ^ (2 / 3)) end },
  arcsin = { math.asin, function(x) return 1 / math.sqrt(1 - x * x) end },
  arccos = { math.acos, function(x) return -1 / math.sqrt(1 - x * x) end },
  arctan = { math.atan, function(x) return 1 / (1 + x * x) end },
  sinh = { function(x) return (math.exp(x) - math.exp(-x)) / 2 end, function(x) return (math.exp(x) + math.exp(-x)) / 2 end },
  cosh = { function(x) return (math.exp(x) + math.exp(-x)) / 2 end, function(x) return (math.exp(x) - math.exp(-x)) / 2 end },
  tanh = { function(x) local a, b = math.exp(x), math.exp(-x); return (a - b) / (a + b) end,
           function(x) local c = (math.exp(x) + math.exp(-x)) / 2; return 1 / c ^ 2 end },
  cot = { function(x) return 1 / math.tan(x) end, function(x) return -1 / math.sin(x) ^ 2 end },
  sec = { function(x) return 1 / math.cos(x) end, function(x) return math.sin(x) / math.cos(x) ^ 2 end },
  csc = { function(x) return 1 / math.sin(x) end, function(x) return -math.cos(x) / math.sin(x) ^ 2 end },
}

----------------------------------------------------------------------
-- 複素数 (Fortran の complex 型): \mathrm{i} が虚数単位
----------------------------------------------------------------------
local Cx = {}
Cx.__index = Cx
local function isC(x) return getmetatable(x) == Cx end
local function C(re, im) return setmetatable({ re = re, im = im or 0 }, Cx) end
local function toC(x)
  if isC(x) then return x end
  if type(x) == "number" then return C(x, 0) end
  if isU(x) then return C(x.v, 0) end
  if type(x) == "table" and x.n and x.d then return C(x.n / x.d, 0) end    -- 有理数
  error("複素数と演算できない型: " .. type(x))
end
Cx.__add = function(a, b) a, b = toC(a), toC(b); return C(a.re + b.re, a.im + b.im) end
Cx.__sub = function(a, b) a, b = toC(a), toC(b); return C(a.re - b.re, a.im - b.im) end
Cx.__mul = function(a, b) a, b = toC(a), toC(b); return C(a.re * b.re - a.im * b.im, a.re * b.im + a.im * b.re) end
Cx.__div = function(a, b)
  a, b = toC(a), toC(b)
  local d = b.re ^ 2 + b.im ^ 2
  if d == 0 then error("0で割りました") end
  return C((a.re * b.re + a.im * b.im) / d, (a.im * b.re - a.re * b.im) / d)
end
Cx.__unm = function(a) return C(-a.re, -a.im) end
Cx.__pow = function(a, b)
  a = toC(a)
  if type(b) == "number" and b == math.floor(b) and math.abs(b) <= 64 then
    local r, base, n = C(1, 0), a, math.abs(b)
    while n > 0 do
      if n % 2 == 1 then r = r * base end
      base = base * base; n = n // 2
    end
    if b < 0 then return C(1, 0) / r end
    return r
  end
  b = toC(b)
  local mod, arg = math.sqrt(a.re ^ 2 + a.im ^ 2), math.atan(a.im, a.re)
  if mod == 0 then return C(0, 0) end
  local lr, li = math.log(mod), arg
  local er, ei = b.re * lr - b.im * li, b.re * li + b.im * lr
  return C(math.exp(er) * math.cos(ei), math.exp(er) * math.sin(ei))
end
Cx.__eq = function(a, b) return a.re == b.re and a.im == b.im end
Cx.__tostring = function(a) return "(" .. a.re .. "," .. a.im .. ")" end
local function cabs(a) return math.sqrt(a.re ^ 2 + a.im ^ 2) end
local CFUNC = {
  sqrt = function(a)
    local m = cabs(a)
    local re = math.sqrt((m + a.re) / 2)
    local im = math.sqrt((m - a.re) / 2)
    return C(re, a.im < 0 and -im or im)
  end,
  exp = function(a) local e = math.exp(a.re); return C(e * math.cos(a.im), e * math.sin(a.im)) end,
  ln = function(a) return C(math.log(cabs(a)), math.atan(a.im, a.re)) end,
  sin = function(a) return C(math.sin(a.re) * (math.exp(a.im) + math.exp(-a.im)) / 2, math.cos(a.re) * (math.exp(a.im) - math.exp(-a.im)) / 2) end,
  cos = function(a) return C(math.cos(a.re) * (math.exp(a.im) + math.exp(-a.im)) / 2, -math.sin(a.re) * (math.exp(a.im) - math.exp(-a.im)) / 2) end,
}
local IMAG = "\u{2148}"   -- \mathrm{i} の内部名

----------------------------------------------------------------------
-- 記号計算の最小版: 有理数 Q と、展開された文字式 S (単項式の和。sin/cos/exp/ln など関数の項も持つ)
----------------------------------------------------------------------
local Q = {}
Q.__index = Q
local function isQ(x) return getmetatable(x) == Q end
local function isint(x) return math.type(x) == "integer" end
local function igcd(a, b) a, b = math.abs(a), math.abs(b); while b ~= 0 do a, b = b, a % b end; return a end
local function mkq(n, d)
  if d == 0 then error("0で割りました") end
  if d < 0 then n, d = -n, -d end
  local g = igcd(n, d)
  if g > 1 then n, d = n // g, d // g end
  if d == 1 then return n end
  return setmetatable({ n = n, d = d }, Q)
end
local function exact(x) return isint(x) or isQ(x) end
local function qparts(x) if isQ(x) then return x.n, x.d end; return x, 1 end
local function tofloat(x) if isQ(x) then return x.n / x.d end; return x end
-- 相手が文字式・行列などなら、その演算に任せる
local function other_mt(a, b, ev)
  local mb = getmetatable(b)
  if type(b) == "table" and mb and mb ~= Q and mb[ev] then return mb[ev](a, b) end
  local ma = getmetatable(a)
  if type(a) == "table" and ma and ma ~= Q and ma[ev] then return ma[ev](a, b) end
end
Q.__add = function(a, b)
  local r = other_mt(a, b, "__add"); if r ~= nil then return r end
  if exact(a) and exact(b) then local an, ad = qparts(a); local bn, bd = qparts(b); return mkq(an * bd + bn * ad, ad * bd) end
  return tofloat(a) + tofloat(b)
end
Q.__sub = function(a, b)
  local r = other_mt(a, b, "__sub"); if r ~= nil then return r end
  if exact(a) and exact(b) then local an, ad = qparts(a); local bn, bd = qparts(b); return mkq(an * bd - bn * ad, ad * bd) end
  return tofloat(a) - tofloat(b)
end
Q.__mul = function(a, b)
  local r = other_mt(a, b, "__mul"); if r ~= nil then return r end
  if exact(a) and exact(b) then local an, ad = qparts(a); local bn, bd = qparts(b); return mkq(an * bn, ad * bd) end
  return tofloat(a) * tofloat(b)
end
Q.__div = function(a, b)
  local r = other_mt(a, b, "__div"); if r ~= nil then return r end
  if exact(a) and exact(b) then local an, ad = qparts(a); local bn, bd = qparts(b); return mkq(an * bd, ad * bn) end
  return tofloat(a) / tofloat(b)
end
Q.__unm = function(a) return mkq(-a.n, a.d) end
Q.__pow = function(a, b)
  if exact(a) and isint(b) then
    local n, d = qparts(a)
    local k = math.abs(b)
    local rn, rd = 1, 1
    for _ = 1, k do rn = rn * n; rd = rd * d end
    if b >= 0 then return mkq(rn, rd) end
    return mkq(rd, rn)
  end
  return tofloat(a) ^ tofloat(b)
end
Q.__eq = function(a, b) return a.n == b.n and a.d == b.d end
Q.__lt = function(a, b) return tofloat(a) < tofloat(b) end
Q.__le = function(a, b) return tofloat(a) <= tofloat(b) end
Q.__tostring = function(a) return a.n .. "/" .. a.d end
-- 厳密な割り算 (整数どうしは有理数に)。文字式にも使える
local function gdiv(a, b)
  if exact(a) and exact(b) then return Q.__div(a, b) end
  return a / b
end
local function gpow(a, b)    -- 厳密なべき (整数 ^ 整数)
  if exact(a) and isint(b) then return Q.__pow(a, b) end
  return a ^ b
end

local S = {}
S.__index = S
local function isS(x) return getmetatable(x) == S end
local ATOM = {}                    -- 関数・和の原子: キー -> { kind = "fn"|"sum", name =, arg = S }
local function mono_key(m)
  local ks = {}
  for a in pairs(m) do ks[#ks + 1] = a end
  table.sort(ks)
  local t = {}
  for i, a in ipairs(ks) do local e = m[a]; t[i] = (e == 1) and a or (a .. "^" .. tostring(e)) end
  return table.concat(t, "*")
end
local function s_norm(t)
  local only, cnt = nil, 0
  for k, v in pairs(t) do
    if v.c == 0 then t[k] = nil else cnt = cnt + 1; only = k end
  end
  if cnt == 0 then return 0 end
  if cnt == 1 and only == "" then return t[""].c end
  return setmetatable({ t = t }, S)
end
local function terms_of(x)
  if isS(x) then return x.t end
  if type(x) == "number" or isQ(x) then
    if x == 0 then return {} end
    return { [""] = { c = x, m = {} } }
  end
  error("文字式と演算できない型: " .. type(x))
end
local function skey(s)
  if not isS(s) then return tostring(s) end
  local ks = {}
  for k, v in pairs(s.t) do ks[#ks + 1] = tostring(v.c) .. "·" .. k end
  table.sort(ks)
  return table.concat(ks, "+")
end
local function s_sym(name)
  return setmetatable({ t = { [name] = { c = 1, m = { [name] = 1 } } } }, S)
end
local function s_add(a, b)
  local ta, tb = terms_of(a), terms_of(b)
  local t = {}
  for k, v in pairs(ta) do t[k] = { c = v.c, m = v.m } end
  for k, v in pairs(tb) do
    if t[k] then t[k] = { c = t[k].c + v.c, m = v.m } else t[k] = { c = v.c, m = v.m } end
  end
  return s_norm(t)
end
local function s_mul(a, b)
  local ta, tb = terms_of(a), terms_of(b)
  local t = {}
  for _, x in pairs(ta) do
    for _, y in pairs(tb) do
      local m = {}
      for k, e in pairs(x.m) do m[k] = e end
      for k, e in pairs(y.m) do
        local ne = (m[k] or 0) + e
        if ne == 0 then m[k] = nil else m[k] = ne end
      end
      local c = x.c * y.c
      local ie = m["\1I"]                                       -- 虚数単位 i: i^2 = -1
      if ie and isint(ie) then
        local r4 = ie % 4
        if r4 == 0 then m["\1I"] = nil elseif r4 == 1 then m["\1I"] = 1
        elseif r4 == 2 then m["\1I"] = nil; c = -c else m["\1I"] = 1; c = -c end
      end
      local key = mono_key(m)
      if t[key] then t[key].c = t[key].c + c else t[key] = { c = c, m = m } end
    end
  end
  return s_norm(t)
end
-- 複素数 (虚数単位を文字 "\1I" で持つ): 実部・虚部に分ける
local CX = { I = "\1I" }
function CX.has(s)
  if not isS(s) then return false end
  for _, term in pairs(s.t) do if term.m["\1I"] then return true end end
  return false
end
function CX.split(s)
  if not isS(s) then return s, 0 end
  local re, im = {}, {}
  for k, term in pairs(s.t) do
    if term.m["\1I"] then
      local m = {}
      for a, e in pairs(term.m) do if a ~= "\1I" then m[a] = e end end
      local key = mono_key(m)
      im[key] = { c = term.c, m = m }
    else re[k] = { c = term.c, m = term.m } end
  end
  return s_norm(re), s_norm(im)
end
local function npow(c, e)          -- 係数のべき
  if isint(e) then return gpow(c, e) end
  if exact(c) and isQ(e) and e.d == 2 and c >= 0 then
    local n, d = qparts(c)
    local sn, sd = math.sqrt(n), math.sqrt(d)
    if sn == math.floor(sn) and sd == math.floor(sd) then return gpow(mkq(math.tointeger(sn), math.tointeger(sd)), e.n) end
  end
  if c == 1 then return 1 end
  return tofloat(c) ^ tofloat(e)
end
local function s_pow(a, e)
  if not isS(a) then return npow(a, e) end
  if isint(e) and e >= 0 then
    local r = 1
    for _ = 1, e do r = s_mul(r, a) end
    return r
  end
  if isQ(e) and e.n == 1 and e.d == 2 and CX.has(a) then    -- 複素数の平方根
    local re, im = CX.split(a)
    if not isS(re) and not isS(im) and exact(re) and exact(im) then
      local r = CX.fn("sqrt", re * re + im * im)
      local sg = (tofloat(im) < 0) and -1 or 1
      return CX.fn("sqrt", gdiv(r + re, 2)) + sg * s_sym("\1I") * CX.fn("sqrt", gdiv(r - re, 2))
    end
  end
  if isint(e) and e < 0 and CX.has(a) then                  -- 複素数の逆数: 共役 / |a|^2
    local re, im = CX.split(a)
    local norm = s_add(s_mul(re, re), s_mul(im, im))
    local cj = s_add(re, s_mul(-1, s_mul(im, s_sym("\1I"))))
    return s_pow(s_mul(cj, s_pow(norm, -1)), -e)
  end
  local only, cnt = nil, 0
  for _, v in pairs(a.t) do cnt = cnt + 1; only = v end
  if cnt == 1 then
    local m = {}
    for k, ex in pairs(only.m) do m[k] = ex * e end
    return s_norm({ [mono_key(m)] = { c = npow(only.c, e), m = m } })
  end
  if e == 1 then return a end
  local key = "(" .. skey(a) .. ")"
  ATOM[key] = { kind = "sum", arg = a }
  return s_norm({ [key] = { c = 1, m = { [key] = e } } })
end
local function s_fn(name, x)
  if isS(x) then
    if name == "sqrt" then return s_pow(x, mkq(1, 2)) end
    if name == "cbrt" then return s_pow(x, mkq(1, 3)) end
    local key = name .. "(" .. skey(x) .. ")"
    ATOM[key] = { kind = "fn", name = name, arg = x }
    return s_norm({ [key] = { c = 1, m = { [key] = 1 } } })
  end
  if name == "sqrt" then
    if P.exact and exact(x) and x < 0 then return C(0, 1) * s_fn("sqrt", -x) end
    local r = npow(x, mkq(1, 2))
    if P.exact and exact(x) and not exact(r) and tofloat(x) > 0 then      -- 平方因子をくくり出す: √8 = 2√2, √(1/2) = √2/2
      local nn, dd = qparts(x)
      local kk = nn * dd
      local f = 1
      for t = 2, math.floor(math.sqrt(kk)) do
        while kk % (t * t) == 0 do kk = kk // (t * t); f = f * t end
      end
      if f ~= 1 or dd ~= 1 then
        if kk == 1 then return mkq(f, dd) end
        local key = "sqrt(" .. tostring(kk) .. ")"
        ATOM[key] = { kind = "fn", name = "sqrt", arg = kk }
        return s_mul(mkq(f, dd), s_norm({ [key] = { c = 1, m = { [key] = 1 } } }))
      end
    end
    if P.exact and exact(x) and not exact(r) then          -- 無理数の平方根は \sqrt{2} のまま
      local key = "sqrt(" .. tostring(x) .. ")"
      ATOM[key] = { kind = "fn", name = "sqrt", arg = x }
      return s_norm({ [key] = { c = 1, m = { [key] = 1 } } })
    end
    return r
  end
  if name == "cbrt" then
    local xf = tofloat(x)
    local r = (xf >= 0) and xf ^ (1 / 3) or -((-xf) ^ (1 / 3))
    if exact(x) then
      local rr = math.floor(r + 0.5)
      if isint(x) and rr * rr * rr == x then return math.tointeger(rr) end
      if P.exact then
        local key = "cbrt(" .. tostring(x) .. ")"
        ATOM[key] = { kind = "fn", name = "cbrt", arg = x }
        return s_norm({ [key] = { c = 1, m = { [key] = 1 } } })
      end
    end
    return r
  end
  if x == 0 and (name == "sin" or name == "tan" or name == "sinh" or name == "arctan" or name == "arcsin" or name == "tanh") then return 0 end
  if x == 0 and (name == "cos" or name == "cosh" or name == "exp") then return 1 end
  if x == 1 and name == "ln" then return 0 end
  local f = FUNC[name]
  if not f then error("未対応の関数: " .. name) end
  local r = f[1](tofloat(x))
  if P.exact and math.abs(r) < 1e-14 then return 0 end    -- sin(π) などの丸めの影響は 0
  return r
end
CX.fn = s_fn
S.__add = s_add
S.__sub = function(a, b) return s_add(a, s_mul(-1, b)) end
S.__mul = s_mul
S.__unm = function(a) return s_mul(-1, a) end
S.__div = function(a, b)
  if type(b) == "number" or isQ(b) then
    return s_mul(a, gdiv(1, b))
  end
  return s_mul(a, s_pow(b, -1))
end
S.__pow = function(a, b)
  if isS(b) then
    if isS(a) then error("文字式の文字式乗は未対応です") end
    return s_fn("exp", s_mul(b, s_fn("ln", a)))
  end
  return s_pow(a, b)
end
S.__tostring = function(a) return skey(a) end

local function depends(s, x)
  if not isS(s) then return false end
  for _, term in pairs(s.t) do
    for a in pairs(term.m) do
      if a == x then return true end
      local at = ATOM[a]
      if at and depends(at.arg, x) then return true end
    end
  end
  return false
end
local function free_symbols(s, out)
  out = out or {}
  if not isS(s) then return out end
  for _, term in pairs(s.t) do
    for a in pairs(term.m) do
      local at = ATOM[a]
      if at then free_symbols(at.arg, out) else out[a] = true end
    end
  end
  return out
end

local DER = {
  sin = function(u) return s_fn("cos", u) end,
  cos = function(u) return -s_fn("sin", u) end,
  exp = function(u) return s_fn("exp", u) end,
  ln = function(u) return 1 / u end,
  tan = function(u) return 1 + s_fn("tan", u) ^ 2 end,
  arctan = function(u) return 1 / (1 + u ^ 2) end,
  sinh = function(u) return s_fn("cosh", u) end,
  cosh = function(u) return s_fn("sinh", u) end,
  arcsin = function(u) return s_pow(1 - u ^ 2, mkq(-1, 2)) end,
  arccos = function(u) return -s_pow(1 - u ^ 2, mkq(-1, 2)) end,
}

local function s_D(s, x)
  if not isS(s) then return 0 end
  local res = 0
  for _, term in pairs(s.t) do
    for a, e in pairs(term.m) do
      local at = ATOM[a]
      local da
      if not at then da = (a == x) and 1 or 0
      elseif not depends(at.arg, x) then da = 0
      elseif at.kind == "fn" then
        if not DER[at.name] then error("微分できない関数: " .. at.name) end
        da = DER[at.name](at.arg) * s_D(at.arg, x)
      else da = s_D(at.arg, x) end
      if not (type(da) == "number" and da == 0) then
        local m2 = {}
        for k, ex in pairs(term.m) do m2[k] = ex end
        local e1 = e - 1
        if e1 == 0 then m2[a] = nil else m2[a] = e1 end
        res = res + s_norm({ [mono_key(m2)] = { c = term.c * e, m = m2 } }) * da
      end
    end
  end
  return res
end

local function s_subs(s, map)
  if not isS(s) then return s end
  local res = 0
  for _, term in pairs(s.t) do
    local acc = term.c
    for a, e in pairs(term.m) do
      local at = ATOM[a]
      local v
      if not at then
        v = map[a]
        if v == nil then v = s_sym(a) end
      elseif at.kind == "fn" then v = s_fn(at.name, s_subs(at.arg, map))
      else v = s_subs(at.arg, map) end
      if isS(v) then v = s_pow(v, e) else v = npow(v, e) end
      acc = acc * v
    end
    res = res + acc
  end
  return res
end

local function s_series(s, x, a, n)
  local res, d, fact = 0, s, 1
  local xs = s_sym(x)
  for k = 0, n do
    local c = s_subs(d, { [x] = a })
    local term = gdiv(c, fact)
    if k == 0 then res = res + term
    else res = res + term * ((a == 0) and (xs ^ k) or ((xs - a) ^ k)) end
    d = s_D(d, x)
    fact = fact * (k + 1)
  end
  return res
end

local rat_int, poly_coeffs
local function s_int(s, x)
  if not isS(s) then return s * s_sym(x) end
  do
    local ok, r = pcall(rat_int, s, x)
    if ok and r ~= nil then return r end
  end
  local res = 0
  for _, term in pairs(s.t) do
    local rest, xe, fnat, fne, fnat2, fne2 = {}, 0, nil, nil, nil, nil
    local satom, se = nil, nil
    for a, e in pairs(term.m) do
      local at = ATOM[a]
      if a == x then xe = e
      elseif at and at.kind == "fn" and depends(at.arg, x) then
        if fnat then
          if fnat2 then error("この不定積分は未対応です") end
          fnat2, fne2 = at, e
        else fnat, fne = at, e end
      elseif at and at.kind == "sum" and depends(at.arg, x) and isQ(e) then
        satom, se = at, e
      elseif at and depends(at.arg, x) then error("この不定積分は未対応です")
      else rest[a] = e end
    end
    local coef = s_norm({ [mono_key(rest)] = { c = term.c, m = rest } })
    local piece
    if satom then                                           -- 根号: (ax+b)^p、√(1-x^2)、√(1+x^2)
      if fnat or xe ~= 0 then error("この不定積分は未対応です") end
      local xs = s_sym(x)
      local cs1, d1 = poly_coeffs(satom.arg, x)
      if cs1 and d1 == 1 and not isS(cs1[1]) then
        res = res + gdiv(coef * s_pow(satom.arg, se + 1), cs1[1] * (se + 1))
        goto continue
      end
      local rt = s_pow(satom.arg, mkq(1, 2))
      if skey(satom.arg) == skey(1 - xs * xs) then
        if se == mkq(-1, 2) then res = res + coef * s_fn("arcsin", xs); goto continue end
        if se == mkq(1, 2) then res = res + coef * mkq(1, 2) * (xs * rt + s_fn("arcsin", xs)); goto continue end
      elseif skey(satom.arg) == skey(1 + xs * xs) then
        if se == mkq(-1, 2) then res = res + coef * s_fn("ln", xs + rt); goto continue end
        if se == mkq(1, 2) then res = res + coef * mkq(1, 2) * (xs * rt + s_fn("ln", xs + rt)); goto continue end
      end
      error("この不定積分は未対応です")
    end
    if fnat2 then                                           -- sin(u) cos(u)
      local A, B = fnat, fnat2
      local au = s_D(A.arg, x)
      if xe == 0 and fne == 1 and fne2 == 1 and skey(A.arg) == skey(B.arg) and not depends(au, x)
         and ((A.name == "sin" and B.name == "cos") or (A.name == "cos" and B.name == "sin")) then
        res = res + gdiv(-(coef * s_fn("cos", 2 * A.arg)), 4 * au)
        goto continue
      end
      error("この不定積分は未対応です")
    end
    if fnat and xe == 0 and isint(fne) and fne >= 2 and (fnat.name == "sin" or fnat.name == "cos") then      -- sin^n, cos^n (漸化式)
      local au = s_D(fnat.arg, x)
      if not depends(au, x) then
        local u = fnat.arg
        local function tp(nm, k)
          if k == 0 then return s_sym(x) end
          if k == 1 then
            if nm == "sin" then return gdiv(-s_fn("cos", u), au) else return gdiv(s_fn("sin", u), au) end
          end
          local head
          if nm == "sin" then head = gdiv(-(s_pow(s_fn("sin", u), k - 1) * s_fn("cos", u)), au * k)
          else head = gdiv(s_pow(s_fn("cos", u), k - 1) * s_fn("sin", u), au * k) end
          return head + mkq(k - 1, k) * tp(nm, k - 2)
        end
        res = res + coef * tp(fnat.name, fne)
        goto continue
      end
    end
    if fnat and fnat.name == "ln" and fne == 1 and isint(xe) and xe >= 0 and skey(fnat.arg) == skey(s_sym(x)) then   -- x^k ln x
      local xk1 = s_pow(s_sym(x), xe + 1)
      res = res + coef * xk1 * (gdiv(s_fn("ln", s_sym(x)), xe + 1) - mkq(1, (xe + 1) * (xe + 1)))
      goto continue
    end
    if fnat and xe == 0 and fne == 1 and (fnat.name == "arctan" or fnat.name == "arcsin" or fnat.name == "arccos")
       and skey(fnat.arg) == skey(s_sym(x)) then              -- 逆三角関数 (部分積分)
      local xs = s_sym(x)
      local nm = fnat.name
      local vv = xs * s_fn(nm, xs)
      if nm == "arctan" then vv = vv - mkq(1, 2) * s_fn("ln", 1 + xs * xs)
      elseif nm == "arcsin" then vv = vv + s_pow(1 - xs * xs, mkq(1, 2))
      else vv = vv - s_pow(1 - xs * xs, mkq(1, 2)) end
      res = res + coef * vv
      goto continue
    end
    if not fnat then
      if xe == -1 then piece = coef * s_fn("ln", s_sym(x))
      else piece = gdiv(coef * s_pow(s_sym(x), xe + 1), xe + 1) end
    else
      if not isint(xe) or xe < 0 or fne ~= 1 then error("この不定積分は未対応です") end
      local a = s_D(fnat.arg, x)
      local u, name = fnat.arg, fnat.name
      if depends(a, x) then                                  -- 置換積分: x^k f(u), u' = d x^k
        local ok = false
        if isS(a) and (name == "exp" or name == "sin" or name == "cos") then
          local _, t = next(a.t)
          if not next(a.t, _) then
            local only = true
            for ak in pairs(t.m) do if ak ~= x then only = false end end
            if only and (t.m[x] or 0) == xe and xe > 0 then
              local d = t.c
              local cl
              if name == "exp" then cl = s_fn("exp", u) elseif name == "sin" then cl = -s_fn("cos", u) else cl = s_fn("sin", u) end
              res = res + gdiv(coef * cl, d)
              ok = true
            end
          end
        end
        if not ok then error("この不定積分は未対応です") end
        goto continue
      end
      if xe > 0 and (name == "exp" or name == "sin" or name == "cos") then      -- x^k e^{ax}, x^k sin(ax), x^k cos(ax): 部分積分
        local function xint(k, nm)
          local base
          if k == 0 then
            if nm == "exp" then return gdiv(s_fn("exp", u), a)
            elseif nm == "sin" then return gdiv(-s_fn("cos", u), a)
            else return gdiv(s_fn("sin", u), a) end
          end
          local xk = s_pow(s_sym(x), k)
          if nm == "exp" then return gdiv(xk * s_fn("exp", u), a) - gdiv(k, a) * xint(k - 1, "exp")
          elseif nm == "sin" then return gdiv(-(xk * s_fn("cos", u)), a) + gdiv(k, a) * xint(k - 1, "cos")
          else return gdiv(xk * s_fn("sin", u), a) - gdiv(k, a) * xint(k - 1, "sin") end
        end
        piece = coef * xint(xe, name)
        res = res + piece
        goto continue
      end
      if name == "exp" then piece = gdiv(coef * s_fn("exp", u), a)
      elseif name == "sin" then piece = gdiv(-(coef * s_fn("cos", u)), a)
      elseif name == "cos" then piece = gdiv(coef * s_fn("sin", u), a)
      elseif name == "tan" and xe == 0 then piece = gdiv(-(coef * s_fn("ln", s_fn("cos", u))), a)
      else error("この不定積分は未対応です") end
    end
    res = res + piece
    ::continue::
  end
  return res
end

-- x の多項式として係数を取り出す { [次数] = 係数 }
poly_coeffs = function(s, x)
  local cs, deg = {}, 0
  if not isS(s) then return { [0] = s }, 0 end
  for _, term in pairs(s.t) do
    local rest, e = {}, 0
    for a, ex in pairs(term.m) do
      if a == x then e = ex
      else
        local at = ATOM[a]
        if at and depends(at.arg, x) then return nil end
        rest[a] = ex
      end
    end
    if not isint(e) or e < 0 then return nil end
    local piece = s_norm({ [mono_key(rest)] = { c = term.c, m = rest } })
    cs[e] = (cs[e] or 0) + piece
    if e > deg then deg = e end
  end
  return cs, deg
end

-- 因数分解 (有理数係数の多項式): 係数の共通因子・単項式の共通因子をくくり出し、Kronecker の方法で既約因子に分ける。
-- 多変数は Kronecker 置換 (x_i → t^(重み)) で 1 変数にして分け、元に戻して検証する。
local s_factor
do
local function gcd(a, b) a, b = math.abs(a), math.abs(b); while b ~= 0 do a, b = b, a % b end; return a end
local function pnew(n) local p = { deg = n }; for i = 0, n do p[i] = 0 end; return p end
local function pmul(a, b)
  local r = pnew(a.deg + b.deg)
  for i = 0, a.deg do for j = 0, b.deg do r[i + j] = r[i + j] + a[i] * b[j] end end
  return r
end
local function pdiv(f, g)                 -- 割り切れれば商、でなければ nil
  if g.deg > f.deg then return nil end
  local r = {}
  for i = 0, f.deg do r[i] = f[i] end
  local q = pnew(f.deg - g.deg)
  for k = f.deg - g.deg, 0, -1 do
    local c = gdiv(r[k + g.deg], g[g.deg])
    q[k] = c
    for j = 0, g.deg do r[k + j] = r[k + j] - c * g[j] end
  end
  for i = 0, g.deg - 1 do if r[i] ~= 0 then return nil end end
  return q
end
local function peval(p, x) local r = 0; for i = p.deg, 0, -1 do r = r * x + p[i] end; return r end
local function pdivisors(n)
  n = math.abs(n)
  local ds = {}
  for d = 1, math.floor(math.sqrt(n)) do
    if n % d == 0 then ds[#ds + 1] = d; if d * d ~= n then ds[#ds + 1] = n // d end end
  end
  return ds
end
local function interp(xs, ys, d)
  local c = {}
  for i = 1, d + 1 do c[i] = ys[i] end
  for j = 2, d + 1 do for i = d + 1, j, -1 do c[i] = gdiv(c[i] - c[i - 1], xs[i] - xs[i - j + 1]) end end
  local p = pnew(0); p[0] = c[d + 1]
  for i = d, 1, -1 do
    local q = pnew(p.deg + 1)
    for k = 0, p.deg do q[k + 1] = q[k + 1] + p[k]; q[k] = q[k] - p[k] * xs[i] end
    q[0] = q[0] + c[i]
    p = q
  end
  for k = 0, p.deg do
    if not isint(p[k]) then return nil end
    if type(p[k]) == "table" then p[k] = p[k].n // p[k].d end         -- 整数の有理数 (0/1 など) は、ふつうの整数にする (0 との比較のため)
  end
  return p
end
-- 原始な整数係数多項式 f (最高次の係数が正) を既約因子のリストに
local function kronecker(f)
  local out = {}
  local function rec(f)
    if f.deg <= 1 then out[#out + 1] = f; return end
    local cand = { 0, 1, -1, 2, -2, 3, -3, 4, -4, 5, -5, 6, -6, 7, -7, 8, -8, 9, -9, 10, -10 }
    for d = 1, f.deg // 2 do
      local xs, vs = {}, {}
      for _, x in ipairs(cand) do
        local v = peval(f, x)
        if v ~= 0 then xs[#xs + 1] = x; vs[#vs + 1] = v; if #xs == d + 1 then break end end
      end
      if #xs == d + 1 then
        local divs, total, big = {}, 1, false
        for i = 1, d + 1 do
          if math.abs(vs[i]) > 1e12 then big = true; break end
          divs[i] = pdivisors(vs[i]); total = total * #divs[i] * 2
        end
        if not big and total <= 4e6 then
          local vals, found = {}, nil
          local function go(i)
            if found then return end
            if i > d + 1 then
              local g = interp(xs, vals, d)
              if g and g.deg == d and g[d] ~= 0 and f[f.deg] % g[d] == 0 and (g[0] == 0 or f[0] % g[0] == 0) then      -- 最高次と定数項が割り切れない候補は捨てる (有理数の分母のあふれ防止)
                local okq, q = pcall(pdiv, f, g)
                if okq and q then found = { g, q } end
              end
              return
            end
            for _, dv in ipairs(divs[i]) do
              for _, sg in ipairs(i == 1 and { 1 } or { 1, -1 }) do
                vals[i] = dv * sg
                go(i + 1)
                if found then return end
              end
            end
          end
          go(1)
          if found then
            local g, q = found[1], found[2]
            local gg = 0
            for k = 0, g.deg do gg = gcd(gg, g[k]) end
            local sg = (g[g.deg] < 0) and -1 or 1
            for k = 0, g.deg do g[k] = sg * g[k] // gg end
            local qq = pdiv(f, g)
            local cc = 0
            for k = 0, qq.deg do cc = gcd(cc, qq[k]) end
            for k = 0, qq.deg do qq[k] = gdiv(qq[k], cc) end
            rec(g); rec(qq)
            return
          end
        end
      end
    end
    out[#out + 1] = f
  end
  rec(f)
  return out
end

function s_factor(s)
  if not isS(s) then return s end
  local terms = {}
  local den = 1
  for _, t in pairs(s.t) do
    if not exact(t.c) then return s end
    terms[#terms + 1] = t
    local _, d = qparts(t.c)
    den = den * d // gcd(den, d)
  end
  local vars, mn, mx = {}, {}, {}
  for _, t in ipairs(terms) do
    for a, e in pairs(t.m) do
      if not isint(e) or e < 0 then return s end
      if mn[a] == nil then vars[#vars + 1] = a; mn[a] = e; mx[a] = e end
    end
  end
  table.sort(vars)
  for _, t in ipairs(terms) do
    for _, a in ipairs(vars) do
      local e = t.m[a] or 0
      if e < mn[a] then mn[a] = e end
      if e > mx[a] then mx[a] = e end
    end
  end
  local cont = 0
  local ic = {}
  for i, t in ipairs(terms) do
    local n, d = qparts(t.c)
    ic[i] = n * (den // d)
    cont = gcd(cont, ic[i])
  end
  -- 主変数 (最高次の項) の符号を正にする
  local function mdeg(t) local r = {}; for _, a in ipairs(vars) do r[#r + 1] = (t.m[a] or 0) - mn[a] end; return r end
  local lead, ld = nil, nil
  for i, t in ipairs(terms) do
    local d = mdeg(t)
    local better = false
    if not lead then better = true else
      for k = 1, #d do if d[k] ~= ld[k] then better = d[k] > ld[k]; break end end
    end
    if better then lead, ld = i, d end
  end
  local sign = (ic[lead] < 0) and -1 or 1
  local content = gdiv(sign * cont, den)
  local rvars = {}
  for i = #vars, 1, -1 do local a = vars[i]; if mx[a] > mn[a] then rvars[#rvars + 1] = a end end
  local function build_mono()
    local m = {}
    for _, a in ipairs(vars) do if mn[a] > 0 then m[a] = mn[a] end end
    return m
  end
  local facs = {}                 -- { S, 重複度 }
  local function addfac(poly_S)
    local key = skey(poly_S)
    for _, f in ipairs(facs) do if f.key == key then f.mult = f.mult + 1; return end end
    facs[#facs + 1] = { key = key, s = poly_S, mult = 1 }
  end
  if #rvars == 1 then
    local v = rvars[1]
    local f = pnew(mx[v] - mn[v])
    for i, t in ipairs(terms) do f[(t.m[v] or 0) - mn[v]] = sign * ic[i] // cont end
    for _, g in ipairs(kronecker(f)) do
      local tt = {}
      for e = 0, g.deg do
        if g[e] ~= 0 then
          local m = (e > 0) and { [v] = e } or {}
          tt[mono_key(m)] = { c = g[e], m = m }
        end
      end
      addfac(s_norm(tt))
    end
  elseif #rvars >= 2 then
    local mult, B = {}, 1
    for i, a in ipairs(rvars) do mult[i] = B; B = B * (mx[a] - mn[a] + 1) end
    if B > 40 then return s end
    local f = pnew(B - 1)
    for i, t in ipairs(terms) do
      local e = 0
      for k, a in ipairs(rvars) do e = e + ((t.m[a] or 0) - mn[a]) * mult[k] end
      f[e] = sign * ic[i] // cont
    end
    local function trimp(p) while p.deg > 0 and p[p.deg] == 0 do p[p.deg] = nil; p.deg = p.deg - 1 end; return p end
    trimp(f)
    local function decode(p)
      local tt = {}
      for e = 0, p.deg do
        if p[e] ~= 0 then
          local m, rest = {}, e
          for k, a in ipairs(rvars) do
            local base = mx[a] - mn[a] + 1
            local dg = (e // mult[k]) % base
            if dg > 0 then m[a] = dg end
          end
          tt[mono_key(m)] = { c = p[e], m = m }
        end
      end
      return s_norm(tt)
    end
    local L = kronecker(f)
    local cur = f
    local curS = decode(f)
    local function prod(idx) local r = pnew(0); r[0] = 1; for _, i in ipairs(idx) do r = pmul(r, L[i]) end; return r end
    local alive = {}
    for i = 1, #L do alive[i] = i end
    local progress = true
    while progress and #alive > 1 do
      progress = false
      local n = #alive
      for size = 1, n - 1 do
        local pick = nil
        local function comb(start, chosen)
          if pick then return end
          if #chosen == size then
            local idx = {}
            for _, k in ipairs(chosen) do idx[#idx + 1] = alive[k] end
            local H = prod(idx)
            local rest = {}
            local inset = {}
            for _, k in ipairs(chosen) do inset[k] = true end
            for k = 1, n do if not inset[k] then rest[#rest + 1] = alive[k] end end
            local Hc = prod(rest)
            local D, Dc = decode(trimp(H)), decode(trimp(Hc))
            if skey(s_mul(D, Dc)) == skey(curS) then pick = { idx = idx, rest = rest, D = D, Dc = Dc } end
            return
          end
          for k = start, n do chosen[#chosen + 1] = k; comb(k + 1, chosen); chosen[#chosen] = nil end
        end
        comb(1, {})
        if pick then
          addfac(pick.D)
          alive = pick.rest
          curS = pick.Dc
          progress = true
          break
        end
      end
    end
    addfac(curS)
  else
    -- 因子が単項式だけ
  end
  local out = { [mono_key(build_mono())] = { c = content, m = build_mono() } }
  local res = s_norm(out)
  for _, f in ipairs(facs) do
    if #facs == 1 and f.mult == 1 and content == 1 and next(build_mono()) == nil then return f.s end
    local key = "(" .. skey(f.s) .. ")"
    ATOM[key] = { kind = "sum", arg = f.s }
    res = s_mul(res, s_norm({ [key] = { c = 1, m = { [key] = f.mult } } }))
  end
  return res
end
end

-- 有理関数の不定積分: 多項式の割り算 + 部分分数分解 (1 次因子・既約な 2 次因子。重複は 1 次因子のみ)
rat_int = function(s, x)
  local maxm, argof = {}, {}
  local has_atom = false
  for _, term in pairs(s.t) do
    for a, e in pairs(term.m) do
      local at = ATOM[a]
      if at and at.kind == "sum" and depends(at.arg, x) then
        if not isint(e) or e >= 0 then return nil end
        if (maxm[a] or 0) < -e then maxm[a] = -e end
        argof[a] = at.arg
        has_atom = true
      elseif a == x and isint(e) and e < 0 then
        if (maxm[a] or 0) < -e then maxm[a] = -e end
        argof[a] = s_sym(x)
      end
    end
  end
  if not has_atom and not (P._ratparts and next(maxm)) then return nil end
  local den, num = 1, 0
  for a, m in pairs(maxm) do den = den * s_pow(argof[a], m) end
  for _, term in pairs(s.t) do
    local rest, extra = {}, 1
    for a, e in pairs(term.m) do
      if maxm[a] then
        extra = extra * s_pow(argof[a], maxm[a] + (isint(e) and e or 0))
      else rest[a] = e end
    end
    num = num + s_norm({ [mono_key(rest)] = { c = term.c, m = rest } }) * extra
  end
  local nc, nd = poly_coeffs(num, x)
  local dc, dd = poly_coeffs(den, x)
  if not nc or not dc then return nil end
  for _, c in pairs(nc) do if isS(c) then return nil end end
  for _, c in pairs(dc) do if isS(c) then return nil end end
  -- 割り算
  local rem = {}
  for i = 0, nd do rem[i] = nc[i] or 0 end
  local quo = 0
  local xs = s_sym(x)
  for k = nd - dd, 0, -1 do
    local q = gdiv(rem[k + dd], dc[dd])
    if q ~= 0 then quo = quo + q * s_pow(xs, k) end
    for j = 0, dd do rem[k + j] = rem[k + j] - q * (dc[j] or 0) end
  end
  local R = 0
  for i = 0, math.min(dd - 1, nd) do if rem[i] ~= 0 then R = R + rem[i] * s_pow(xs, i) end end
  local res = (quo ~= 0) and s_int(quo, x) or 0
  if R == 0 then return res end
  -- 分母の因数分解
  local f = s_factor(den)
  local facs, c0 = {}, 1
  if isS(f) then
    local _, term = next(f.t)
    if next(f.t, _) then facs = { { arg = den, m = 1 } }
    else
      c0 = term.c
      local deg_total = 0
      for a, e in pairs(term.m) do
        local at = ATOM[a]
        if at and at.kind == "sum" then
          facs[#facs + 1] = { arg = at.arg, m = e }
        elseif a == x then facs[#facs + 1] = { arg = xs, m = e }
        else facs = nil; break end
      end
      if facs then
        for _, fc in ipairs(facs) do local _, d = poly_coeffs(fc.arg, x); deg_total = deg_total + d * fc.m end
        if deg_total ~= dd then facs = { { arg = den, m = 1 }}; c0 = 1 end
      end
    end
  else return nil end
  if not facs then return nil end
  -- 部分分数: R/c0 = Σ (A x + B) D'/f^j
  local unknowns, slots = {}, {}
  local function newu(nm) unknowns[#unknowns + 1] = nm; return s_sym(nm) end
  local Dp = 1
  for _, fc in ipairs(facs) do Dp = Dp * s_pow(fc.arg, fc.m) end
  local total = 0
  for fi, fc in ipairs(facs) do
    local cf, d = poly_coeffs(fc.arg, x)
    if d > 2 then return nil end
    fc.cf, fc.d = cf, d
    for j = 1, fc.m do
      local cof = 1
      for fk, fo in ipairs(facs) do
        if fk == fi then cof = cof * s_pow(fo.arg, fo.m - j) else cof = cof * s_pow(fo.arg, fo.m) end
      end
      local A = (d == 2) and newu("\1PA" .. fi .. "_" .. j) or 0
      local B = newu("\1PB" .. fi .. "_" .. j)
      slots[#slots + 1] = { fi = fi, j = j, A = A and (d == 2) and unknowns[#unknowns - 1] or nil, B = unknowns[#unknowns] }
      total = total + (A * xs + B) * cof
    end
  end
  local Rn = gdiv(R, c0)
  local tcs, td = poly_coeffs(total - Rn, x)
  if not tcs then return nil end
  local eqs = {}
  for e = 0, td do eqs[#eqs + 1] = tcs[e] or 0 end
  local sols = P.solve_system(eqs, unknowns, false)
  if #sols ~= 1 then return nil end
  local sol = sols[1]
  if P._ratparts then                                      -- 部分分数だけ返す (無限和用)
    if quo ~= 0 then return nil end
    return { facs = facs, slots = slots, sol = sol }
  end
  for _, sl in ipairs(slots) do
    local fc = facs[sl.fi]
    local B = sol[sl.B]
    local cf = fc.cf
    if fc.d == 1 then
      local a1 = cf[1]
      if sl.j == 1 then res = res + gdiv(B, a1) * s_fn("ln", fc.arg)
      else res = res + gdiv(B, a1 * (1 - sl.j)) * s_pow(fc.arg, 1 - sl.j) end
    else
      local A = sol[sl.A]
      local a2, b2, c2 = cf[2], cf[1] or 0, cf[0] or 0
      local disc = 4 * a2 * c2 - b2 * b2
      local lin = 2 * a2 * xs + b2
      local function Ij(j)                                   -- ∫ dx / f^j
        if j == 1 then
          if disc > 0 then
            local sq = s_fn("sqrt", disc)
            return 2 * s_pow(sq, -1) * s_fn("arctan", lin * s_pow(sq, -1))
          end
          local sq = s_fn("sqrt", -disc)
          return s_pow(sq, -1) * s_fn("ln", (lin - sq) * s_pow(lin + sq, -1))
        end
        return gdiv(1, (j - 1) * disc) * lin * s_pow(fc.arg, 1 - j) + gdiv(2 * (2 * j - 3) * a2, (j - 1) * disc) * Ij(j - 1)
      end
      if sl.j == 1 then res = res + gdiv(A, 2 * a2) * s_fn("ln", fc.arg)
      else res = res + gdiv(A, 2 * a2 * (1 - sl.j)) * s_pow(fc.arg, 1 - sl.j) end
      local Bp = B - gdiv(A * b2, 2 * a2)
      if Bp ~= 0 then res = res + Bp * Ij(sl.j) end
    end
  end
  return gdiv(1, c0) == 1 and res or res
end

local function s_num(s, map)      -- 数値として評価 (文字が残っていたらエラー)
  if not isS(s) then return tofloat(s) end
  local tot = 0
  for _, term in pairs(s.t) do
    local acc = tofloat(term.c)
    for a, e in pairs(term.m) do
      local at = ATOM[a]
      local v
      if not at then
        v = map and map[a]
        if v == nil and a == "pi" then v = math.pi end
        if v == nil then error("文字 " .. a .. " を含むので数値にできません") end
        v = tofloat(v)
      elseif at.kind == "fn" then
        local x = s_num(at.arg, map)
        v = (at.name == "sqrt") and math.sqrt(x) or FUNC[at.name][1](x)
      else v = s_num(at.arg, map) end
      acc = acc * v ^ tofloat(e)
    end
    tot = tot + acc
  end
  return tot
end

local function numval(v)          -- 数値に直す (不確かさ付きは中心値、文字式・有理数も評価)
  if isS(v) then return s_num(v) end
  if isU(v) then return v.v end
  return tofloat(v)
end

----------------------------------------------------------------------
-- 行列 (pmatrix): M.rows[i][j]
----------------------------------------------------------------------
local M = {}
M.__index = M
local function isM(x) return getmetatable(x) == M end
local function mk_mat(rows) return setmetatable({ rows = rows }, M) end
local function mdims(a) return #a.rows, #a.rows[1] end
local function mmap2(a, b, f)
  local ra, ca = mdims(a); local rb, cb = mdims(b)
  if ra ~= rb or ca ~= cb then error("行列の大きさが違います") end
  local out = {}
  for i = 1, ra do out[i] = {}; for j = 1, ca do out[i][j] = f(a.rows[i][j], b.rows[i][j]) end end
  return mk_mat(out)
end
M.__add = function(a, b) return mmap2(a, b, function(x, y) return x + y end) end
M.__sub = function(a, b) return mmap2(a, b, function(x, y) return x - y end) end
M.__unm = function(a) local o = {}; for i, r in ipairs(a.rows) do o[i] = {}; for j, x in ipairs(r) do o[i][j] = -x end end; return mk_mat(o) end
M.__mul = function(a, b)
  if not isM(a) or not isM(b) then
    local k, m = a, b
    if isM(a) then k, m = b, a end
    local o = {}
    for i, r in ipairs(m.rows) do o[i] = {}; for j, x in ipairs(r) do o[i][j] = k * x end end
    return mk_mat(o)
  end
  local ra, ca = mdims(a); local rb, cb = mdims(b)
  if ca ~= rb then error("行列の積: 大きさが合いません") end
  local o = {}
  for i = 1, ra do
    o[i] = {}
    for j = 1, cb do
      local s = 0
      for k = 1, ca do s = s + a.rows[i][k] * b.rows[k][j] end
      o[i][j] = s
    end
  end
  return mk_mat(o)
end
M.__div = function(a, k) return a * gdiv(1, k) end
local function mat_inverse(a)
  local n, c = mdims(a)
  if n ~= c then error("正方行列ではありません") end
  local A = {}
  for i = 1, n do
    A[i] = {}
    for j = 1, n do A[i][j] = a.rows[i][j] end
    for j = 1, n do A[i][n + j] = (i == j) and 1 or 0 end
  end
  for col = 1, n do
    local piv = nil
    for r = col, n do if not (type(A[r][col]) == "number" and A[r][col] == 0) then piv = r; break end end
    if not piv then error("逆行列がありません") end
    A[col], A[piv] = A[piv], A[col]
    local p = A[col][col]
    for j = 1, 2 * n do A[col][j] = gdiv(A[col][j], p) end
    for r = 1, n do
      if r ~= col then
        local f = A[r][col]
        if not (type(f) == "number" and f == 0) then for j = 1, 2 * n do A[r][j] = A[r][j] - f * A[col][j] end end
      end
    end
  end
  local o = {}
  for i = 1, n do o[i] = {}; for j = 1, n do o[i][j] = A[i][n + j] end end
  return mk_mat(o)
end
local function mat_det(a)
  local n, c = mdims(a)
  if n ~= c then error("正方行列ではありません") end
  if n == 1 then return a.rows[1][1] end
  local d = 0
  for j = 1, n do
    local sub = {}
    for i = 2, n do
      local row = {}
      for k = 1, n do if k ~= j then row[#row + 1] = a.rows[i][k] end end
      sub[#sub + 1] = row
    end
    local t = a.rows[1][j] * mat_det(mk_mat(sub))
    d = (j % 2 == 1) and (d + t) or (d - t)
  end
  return d
end
local function mat_transpose(a)
  local r, c = mdims(a)
  local o = {}
  for j = 1, c do o[j] = {}; for i = 1, r do o[j][i] = a.rows[i][j] end end
  return mk_mat(o)
end

-- 配列全体の演算 (Fortran: sum(x*y), x**2 など)
local Vec = {}
Vec.__index = Vec
local function isV(x) return getmetatable(x) == Vec end
local function vmap(a, b, f)
  local n = isV(a) and #a.v or #b.v
  local out = {}
  for i = 1, n do
    local x = isV(a) and a.v[i] or a
    local y = isV(b) and b.v[i] or b
    out[i] = f(x, y)
  end
  return setmetatable({ v = out }, Vec)
end
Vec.__add = function(a, b) return vmap(a, b, function(x, y) return x + y end) end
Vec.__sub = function(a, b) return vmap(a, b, function(x, y) return x - y end) end
Vec.__mul = function(a, b) return vmap(a, b, function(x, y) return x * y end) end
Vec.__div = function(a, b) return vmap(a, b, function(x, y) return x / y end) end
Vec.__pow = function(a, b) return vmap(a, b, function(x, y) return x ^ y end) end
Vec.__unm = function(a) return vmap(a, 0, function(x) return -x end) end

local function apply_func(name, x)
  local f = FUNC[name]
  if not f then error("未対応の関数: " .. name) end
  if isV(x) then return vmap(x, 0, function(y) return apply_func(name, y) end) end
  if isS(x) or isQ(x) or (P.exact and isint(x)) then return s_fn(name, x) end
  if isC(x) then
    if not CFUNC[name] then error("複素数には " .. name .. " は使えません") end
    return CFUNC[name](x)
  end
  if isU(x) then return combine(f[1](x.v), { { x, f[2](x.v) } }) end
  return f[1](x)
end

local function name_sources(u, label)
  if isU(u) then
    local cnt, k0 = 0, nil
    for k in pairs(u.d) do cnt = cnt + 1; k0 = k end
    if cnt == 1 and u.d[k0] == 1 and SRC[k0].label == nil then SRC[k0].label = label end
  end
end

local function val(x)
  if isU(x) then return x.v end
  if isQ(x) then return x.n / x.d end
  return x
end
local function err(x) if isU(x) then return U.sigma(x) end; return 0 end

local function list_items(xs)
  if type(xs) ~= "table" or getmetatable(xs) ~= nil then
    if isM(xs) then local out = {}; for _, r in ipairs(xs.rows) do for _, c in ipairs(r) do out[#out + 1] = c end end; return out end
    return { xs }
  end
  return xs
end

local function mean_u(xs)
  xs = list_items(xs)
  local any = false
  for _, x in ipairs(xs) do if isU(x) then any = true end end
  local n = #xs
  if any then
    local acc = lift(xs[1])
    for i = 2, n do acc = acc + xs[i] end
    return acc / n
  end
  local m = 0
  for _, x in ipairs(xs) do m = m + x end
  m = m / n
  local ss = 0
  for _, x in ipairs(xs) do ss = ss + (x - m) ^ 2 end
  if n >= 2 and ss > 0 then return U.meas(m, math.sqrt(ss / (n - 1)) / math.sqrt(n)) end
  -- 何回測っても (または 1 回で) 全部同じ値のとき: ばらつきで不確かさが出ないので、
  -- 「最小の目盛り ÷ (2√3)」を不確かさにする (√3 は数値: 2√3 = 3.4641016)。最小の目盛りは、値の最も細かい小数の桁。
  local dec = 0
  for _, x in ipairs(xs) do
    local mant = string.format("%.10g", x):match("^[^e]+")
    local d = #(mant:match("%.(%d+)") or "")
    if d > dec then dec = d end
  end
  if type(xs.dec) == "number" and xs.dec > dec then dec = xs.dec end      -- 2.000 のように書かれた桁 (末尾の 0 も数える)
  return U.meas(m, 10 ^ (-dec) / 3.4641016151377544)
end

local function stdev(xs)
  xs = list_items(xs)
  local n, m = #xs, 0
  for _, x in ipairs(xs) do m = m + val(x) end
  m = m / n
  local ss = 0
  for _, x in ipairs(xs) do ss = ss + (val(x) - m) ^ 2 end
  return math.sqrt(ss / (n - 1))
end

local function meanval(xs)
  xs = list_items(xs)
  for _, x in ipairs(xs) do
    if isU(x) then
      local acc = lift(xs[1])
      for i = 2, #xs do acc = acc + xs[i] end
      return acc / #xs
    end
  end
  local m = 0
  for _, x in ipairs(xs) do m = m + x end
  return m / #xs
end

----------------------------------------------------------------------
-- 字句解析
----------------------------------------------------------------------
local SYMCMD = { prime = "'", cdot = "*", times = "*", le = "<=", leq = "<=", ge = ">=", geq = ">=", ne = "!=", neq = "!=",
                 bmod = "%", lvert = "|", rvert = "|", pm = "+-", equiv = "EQUIV", prime = "'" }
local KEYWORD = { frac = 1, dfrac = 1, tfrac = 1, sqrt = 1, binom = 1, sum = 1, prod = 1, lfloor = 1, rfloor = 1, int = 1,
                  lceil = 1, rceil = 1, ["to"] = 1, sin = 1, cos = 1, tan = 1, cot = 1, sec = 1, csc = 1, arcsin = 1,
                  arccos = 1, arctan = 1, sinh = 1, cosh = 1, tanh = 1, ln = 1, log = 1, exp = 1, min = 1, max = 1,
                  gcd = 1, sgn = 1, lim = 1, partial = 1 }
local SKIPCMD = { left = 1, right = 1, quad = 1, qquad = 1, displaystyle = 1, hfill = 1, mathstrut = 1 }
local NAMEDCMD = { mathrm = 1, operatorname = 1, mathit = 1, mathbf = 1, mathsf = 1 }
-- 文字の上に付ける・字体を変える命令 (\bar{x} \vec{v} \hat{x} ...): 別の名前の文字として扱い、TeX では同じ形で出す
P.DECOR = { bar = 1, overline = 1, vec = 1, hat = 1, tilde = 1, dot = 1, ddot = 1, widehat = 1, widetilde = 1,
                boldsymbol = 1, bm = 1, mathcal = 1, mathbb = 1, mathfrak = 1 }
for w in ("bigl bigr bigm big Bigl Bigr Bigm Big biggl biggr biggm bigg Biggl Biggr Biggm Bigg"):gmatch("%a+") do SKIPCMD[w] = 1 end
SYMCMD.mod = "%"

----------------------------------------------------------------------
-- ユーザーの \newcommand / \def を、式の中で TeX と同じように展開する
----------------------------------------------------------------------
P.macros = {}
function P.capture_macro(line)
  local l = line:gsub("^%s+", "")
  local kw = l:match("^\\(%a+)")
  if kw == "newcommand" or kw == "renewcommand" or kw == "providecommand" or kw == "DeclareRobustCommand" then
    local p = #kw + 2
    if l:sub(p, p) == "*" then p = p + 1 end
    while l:sub(p, p):match("%s") do p = p + 1 end
    local name
    if l:sub(p, p) == "{" then
      local close = match_brace(l, p)
      if not close then return end
      name = l:sub(p + 1, close - 1):match("^%s*\\(%a+)%s*$")
      p = close + 1
    else
      name = l:match("^\\(%a+)", p)
      if name then p = p + 1 + #name end
    end
    if not name then return end
    while l:sub(p, p):match("%s") do p = p + 1 end
    local nargs = 0
    local na = l:match("^%[(%d)%]", p)
    if na then
      nargs = tonumber(na); p = p + 3
      while l:sub(p, p):match("%s") do p = p + 1 end
      if l:sub(p, p) == "[" then local e = l:find("]", p, true); if e then p = e + 1 end end
      while l:sub(p, p):match("%s") do p = p + 1 end
    end
    if l:sub(p, p) ~= "{" then return end
    local close = match_brace(l, p)
    if not close then return end
    P.macros[name] = { n = nargs, body = l:sub(p + 1, close - 1) }
  elseif kw == "def" then
    local name, params, e = l:match("^\\def%s*\\(%a+)([#%d]*)%s*(){")
    if not name then return end
    local p = e
    local close = match_brace(l, p)
    if not close then return end
    P.macros[name] = { n = #params // 2, body = l:sub(p + 1, close - 1) }
  end
end

-- 標準で使える短縮形 (\newcommand を書かなくてよい)。利用者が同じ名前を定義したら、そちらが優先される
P.DEFAULT_MACROS = {
  [[\newcommand{\ma}{\mathrm}]], [[\newcommand{\m}{\;\mathrm}]], [[\newcommand{\f}{\frac}]], [[\newcommand{\df}{\dfrac}]], [[\newcommand{\dis}{\displaystyle}]],
  [[\newcommand{\te}[1]{\text{#1}}]], [[\newcommand{\teb}[1]{\textbf{#1}}]], [[\newcommand{\p}{\partial}]], [[\newcommand{\anA}{\mathring{A}}]],
  [[\newcommand{\limit}[2]{\lim_{#1 \to #2}}]], [[\newcommand{\kakko}[1]{\left(#1\right)}]], [[\newcommand{\kakukakko}[1]{\left[#1\right]}]],
  [[\newcommand{\nami}[1]{\left\{#1\right\}}]], [[\newcommand{\daikakko}[3]{\left[#1\right]_{#2}^{#3}}]], [[\newcommand{\inte}[2]{\int_{#1}^{#2}}]],
  [[\newcommand{\hyoukabo}[2]{\left.{#1}\right|_{#2}}]],
}
for _, l in ipairs(P.DEFAULT_MACROS) do pcall(P.capture_macro, l) end
function P.expand_user_macros(src)
  if next(P.macros) == nil or not src:find("\\", 1, true) then return src end
  for _ = 1, 20 do
    local changed = false
    local out, i, n = {}, 1, #src
    while i <= n do
      local c = src:sub(i, i)
      if c == "\\" then
        local name = src:match("^\\(%a+)", i)
        local m = name and P.macros[name] or nil
        if m then
          local j, args, ok = i + 1 + #name, {}, true
          for a = 1, m.n do
            while src:sub(j, j):match("%s") do j = j + 1 end
            local ch = src:sub(j, j)
            if ch == "{" then
              local close = match_brace(src, j)
              if not close then ok = false; break end
              args[a] = src:sub(j + 1, close - 1); j = close + 1
            elseif ch == "\\" then
              local nm = src:match("^\\%a+", j) or src:sub(j, j + 1)
              args[a] = nm; j = j + #nm
            elseif ch ~= "" then args[a] = ch; j = j + 1
            else ok = false; break end
          end
          if ok then
            out[#out + 1] = (m.body:gsub("#(%d)", function(d) return args[tonumber(d)] or "" end)) .. " "
            changed = true; i = j
          else out[#out + 1] = c; i = i + 1 end
        elseif name then out[#out + 1] = "\\" .. name; i = i + 1 + #name
        else out[#out + 1] = src:sub(i, i + 1); i = i + 2 end
      else out[#out + 1] = c; i = i + 1 end
    end
    src = table.concat(out)
    if not changed then break end
  end
  return src
end

local function lex(src)
  src = P.expand_user_macros(src)
  if src:find("\\pt", 1, true) then                      -- \pt{名前} は、その名前の値 (半コメント文の中の計算にも使える)
    local prev
    repeat prev = src; src = src:gsub("\\pt%s*(%b{})", function(g) return "(" .. g:sub(2, -2) .. ")" end) until src == prev
  end
  if P.xl_rewrite then src = P.xl_rewrite(src) end       -- K1:K3 → \mathrm{xl}(\text{K1:K3})
  if src:find("\\circ", 1, true) then                   -- 30^\circ  (度) → 30 \cdot \frac{\pi}{180}
    local DEG = "(%1 \\cdot \\frac{\\pi}{180})"
    for _, pat in ipairs({ "(%d+%.?%d*)", "(\\mathrm%b{})", "(%f[%a]%a%f[%A])" }) do
      src = (src:gsub(pat .. "%s*%^%s*{%s*\\circ%s*}", DEG))
      src = (src:gsub(pat .. "%s*%^%s*\\circ%f[^%a]", DEG))
    end
  end
  local toks, i, n = {}, 1, #src
  local function add(t, v, s, e) toks[#toks + 1] = { t = t, v = v, s = s, e = e } end
  while i <= n do
    local c = src:sub(i, i)
    if c:match("%s") then
      i = i + 1
    elseif c == "\\" then
      local nx = src:sub(i + 1, i + 1)
      if nx:match("%a") then
        local name = src:match("^\\(%a+)", i)
        local j = i + 1 + #name
        if name == "begin" and src:match("^\\begin%s*{cases}", i) then                    -- 場合分け \begin{cases} 値 & 条件 \\ ... \end{cases}
          local hs, he = src:find("^\\begin%s*{cases}", i)
          local es, ee = src:find("\\end{cases}", he + 1, true)
          if not es then error("\\end{cases} がありません") end
          local rows = {}
          for rowsrc in (src:sub(he + 1, es - 1) .. "\\\\"):gmatch("(.-)\\\\") do
            if trim(rowsrc) ~= "" then
              local a, b = rowsrc:match("^(.-)&(.*)$")
              rows[#rows + 1] = { trim(a or rowsrc), b and trim(b) or nil }
            end
          end
          add("cases", rows, i, ee); i = ee + 1
        elseif name == "begin" and src:match("^\\begin%s*{[pbvBV]?matrix}", i) then          -- 行列 \begin{pmatrix} a & b \\ c & d \end{pmatrix}
          local env_name = src:match("^\\begin%s*{([pbvBV]?matrix)}", i)
          local hs, he = src:find("^\\begin%s*{[pbvBV]?matrix}", i)
          local es, ee = src:find("\\end{" .. env_name .. "}", he + 1, true)
          if not es then error("\\end{" .. env_name .. "} がありません") end
          local content = src:sub(he + 1, es - 1)
          local rows = {}
          for rowsrc in (content .. "\\\\"):gmatch("(.-)\\\\") do
            if trim(rowsrc) ~= "" then
              local cells = {}
              for cell in (rowsrc .. "&"):gmatch("(.-)&") do cells[#cells + 1] = trim(cell) end
              rows[#rows + 1] = cells
            end
          end
          add("mat", rows, i, ee); i = ee + 1
        elseif name == "text" or NAMEDCMD[name] then
          local k = j
          while src:sub(k, k):match("%s") do k = k + 1 end
          if src:sub(k, k) ~= "{" then error("\\" .. name .. " の後に { が必要です") end
          local close = match_brace(src, k)
          if not close then error("括弧 { } が閉じていません") end
          local content = src:sub(k + 1, close - 1)
          if name == "text" then add("text", trim(content), i, close)
          elseif name == "mathrm" and content == "i" then add("id", "\u{2148}", i, close)
          else add("id", content, i, close); if name == "mathrm" then toks[#toks].rm = true end end   -- \mathrm{ad}: 添え字の中では、立体のラベル (変数の値には読まない)
          i = close + 1
        elseif P.DECOR[name] and src:match("^%s*{", j) then
          local k = src:find("{", j, true)
          local close = match_brace(src, k)
          if not close then error("括弧 { } が閉じていません") end
          add("id", name .. "{" .. trim(src:sub(k + 1, close - 1)) .. "}", i, close)
          i = close + 1
        elseif SKIPCMD[name] then
          i = j
        elseif name == "div" then add("sym", "/", i, j - 1); i = j                   -- \div も割り算 (/ と同じ)
        elseif SYMCMD[name] then
          add("sym", SYMCMD[name], i, j - 1); i = j
        elseif KEYWORD[name] then
          add("cmd", (name == "dfrac" or name == "tfrac") and "frac" or name, i, j - 1); i = j
        else
          add("id", name, i, j - 1); i = j       -- \pi, \alpha など
        end
      elseif nx == "\\" then i = i + 2
      elseif nx == "{" then add("sym", "LB", i, i + 1); i = i + 2
      elseif nx == "}" then add("sym", "RB", i, i + 1); i = i + 2
      elseif nx:match("[,;:! ]") then i = i + 2
      else i = i + 2 end
    elseif c:match("%d") then
      local num = src:match("^%d+%.%d+", i) or src:match("^%d+", i)
      add("num", tonumber(num), i, i + #num - 1); toks[#toks].dec = #(num:match("%.(%d+)") or ""); i = i + #num   -- 書かれた小数の桁 (2.000 → 3): 最小の目盛りの推定に使う
    elseif c:match("%a") then
      add("id", c, i, i); i = i + 1
    else
      local two = src:sub(i, i + 1)
      if two == "<=" or two == ">=" or two == "==" or two == "!=" then add("sym", two, i, i + 1); i = i + 2
      elseif c:match("[%+%-%*/%%%^_{}%(%)%[%]|!,=<>']") then add("sym", c, i, i); i = i + 1
      elseif c:byte() >= 128 then
        local ch = src:match("^[\192-\253][\128-\191]*", i) or c
        add("id", ch, i, i + #ch - 1); i = i + #ch
      else error("解釈できない文字: " .. c) end
    end
  end
  return toks
end

----------------------------------------------------------------------
-- 構文解析 (再帰下降)
----------------------------------------------------------------------
local TEXT_KW = { ["if"] = 1, ["else"] = 1, ["and"] = 1, ["or"] = 1, ["then"] = 1, ["to"] = 1, ["step"] = 1, ["from"] = 1, ["do"] = 1 }

local Parser = {}
Parser.__index = Parser
local function new_parser(toks) return setmetatable({ t = toks, i = 1, in_int = 0 }, Parser) end
function Parser:peek(o) return self.t[self.i + (o or 0)] or { t = "eof", v = "" } end
function Parser:next() local t = self:peek(); self.i = self.i + 1; return t end
function Parser:at(k, v) local t = self:peek(); return t.t == k and (v == nil or t.v == v) end
function Parser:eat(k, v) if self:at(k, v) then return self:next() end end
function Parser:expect(k, v)
  local t = self:eat(k, v)
  if not t then local g = self:peek(); error("'" .. tostring(v or k) .. "' が必要ですが " .. (g.t == "eof" and "行末" or tostring(g.v)) .. " がありました") end
  return t
end

function Parser:expr()
  local e = self:logic()
  if self:eat("text", "if") then
    local c = self:logic()
    self:expect("text", "else")
    return { k = "if", c, e, self:expr() }
  end
  return e
end
function Parser:logic()
  local a = self:cmp()
  while self:at("text", "and") or self:at("text", "or") do
    local op = self:next().v
    a = { k = op, a, self:cmp() }
  end
  return a
end
local CMPOPS = { ["<"] = 1, [">"] = 1, ["<="] = 1, [">="] = 1, ["=="] = 1, ["!="] = 1, ["="] = 1 }
function Parser:cmp()
  local a = self:add()
  local t = self:peek()
  if t.t == "sym" and CMPOPS[t.v] then self:next(); return { k = "cmp", op = t.v, a, self:add() } end
  return a
end
function Parser:add()
  local a = self:mul()
  while self:at("sym", "+") or self:at("sym", "-") or self:at("sym", "+-") do
    local op = self:next().v
    a = { k = (op == "+-") and "pm" or op, a, self:mul() }
  end
  return a
end
function Parser:starts_primary()
  local t = self:peek()
  if t.t == "num" or t.t == "mat" then return true end
  if t.t == "id" then
    if self.in_int > 0 and t.v == "d" and self:peek(1).t == "id" then return false end
    return true
  end
  if t.t == "cmd" then return not (t.v == "rfloor" or t.v == "rceil" or t.v == "to") end
  return t.t == "sym" and (t.v == "(" or t.v == "[" or t.v == "{" or t.v == "LB")
end
function Parser:mul()
  local a = self:unary()
  while true do
    local t = self:peek()
    if t.t == "sym" and (t.v == "*" or t.v == "/" or t.v == "%") then
      self:next(); a = { k = t.v, a, self:unary() }
    elseif self:starts_primary() then
      a = { k = "*", imp = true, a, self:unary() }          -- 並べて書いた積 (imp): 添字の中では 1 つの名前 (ラベル) として読む
    else return a end
  end
end
function Parser:unary()
  if self:eat("sym", "-") then return { k = "neg", self:unary() } end
  self:eat("sym", "+")
  return self:pow()
end
function Parser:pow()
  local b = self:post()
  if self:eat("sym", "^") then return { k = "pow", b, self:script() } end
  return b
end
function Parser:post()
  local a = self:primary()
  while self:eat("sym", "!") do a = { k = "fact", a } end
  return a
end
function Parser:script()
  if self:eat("sym", "{") then
    local e = self:expr()
    if self:at("sym", ",") then
      local items = { e }
      while self:eat("sym", ",") do items[#items + 1] = self:expr() end
      self:expect("sym", "}")
      return { k = "tuple", table.unpack(items) }
    end
    self:expect("sym", "}")
    return e
  end
  if self:eat("sym", "(") then                  -- Fortran: a**(n-1)
    local e = self:expr()
    self:expect("sym", ")")
    return e
  end
  local t = self:next()
  if t.t == "num" then return { k = "num", v = t.v } end
  if t.t == "id" then return { k = "var", name = t.v } end
  if t.t == "sym" and t.v == "-" then return { k = "neg", self:script() } end
  error("式の途中に " .. tostring(t.v ~= "" and t.v or "行末") .. " があります")
end
function Parser:arglist()
  self:expect("sym", "(")
  local args = { self:expr() }
  while self:eat("sym", ",") do args[#args + 1] = self:expr() end
  if not (self:eat("sym", ")") or self:eat("sym", "]")) then error("')' が必要です") end
  return args
end
function Parser:primary()
  local t = self:next()
  if t.t == "num" then return { k = "num", v = t.v, dec = t.dec } end
  if t.t == "text" then
    if TEXT_KW[t.v] then error("\\text{" .. t.v .. "} は式の途中に置けません") end
    return { k = "str", v = t.v }
  end
  if t.t == "cases" then
    local rows = {}
    for i, r in ipairs(t.v) do
      local pv = new_parser(lex(r[1]))
      local value = pv:expr()
      local cond
      if r[2] then
        local pc = new_parser(lex(r[2]))
        cond = pc:logic()
        if pc:peek().t ~= "eof" then error("場合分けの条件が読めません: " .. r[2]) end
      end
      rows[i] = { value = value, cond = cond }
    end
    return { k = "cases", rows = rows }
  end
  if t.t == "mat" then
    local rows = {}
    for i, r in ipairs(t.v) do
      rows[i] = {}
      for j, cell in ipairs(r) do
        local p = new_parser(lex(cell))
        rows[i][j] = p:expr()
        if p:peek().t ~= "eof" then error("行列の成分に余分な入力: " .. cell) end
      end
    end
    return { k = "mat", rows = rows }
  end
  if t.t == "id" then
    local sub = nil
    if self:eat("sym", "_") then sub = self:script() end
    local primes = 0
    while self:eat("sym", "'") do primes = primes + 1 end
    if self:at("sym", "(") then return { k = "app", name = t.v, sub = sub, args = self:arglist(), primes = primes } end
    return { k = "var", name = t.v .. string.rep("'", primes), sub = sub, rm = t.rm and sub == nil or nil }
  end
  if t.t == "sym" then
    if t.v == "(" or t.v == "[" then
      local e = self:expr()
      if t.v == "(" and self:at("sym", ",") then                  -- 複素数の定数 (実部, 虚部)
        self:next()
        local im = self:expr()
        self:expect("sym", ")")
        return { k = "app", name = "cmplx", args = { e, im } }
      end
      if not (self:eat("sym", ")") or self:eat("sym", "]")) then error("')' が必要です") end
      return e
    elseif t.v == "{" then
      local e = self:expr(); self:expect("sym", "}"); return e
    elseif t.v == "LB" then
      local items = {}
      if not self:at("sym", "RB") then
        items[1] = self:expr()
        while self:eat("sym", ",") do items[#items + 1] = self:expr() end
      end
      self:expect("sym", "RB")
      return { k = "list", table.unpack(items) }
    elseif t.v == "|" then
      local e = self:expr(); self:expect("sym", "|"); return { k = "abs", e }
    end
  end
  if t.t == "cmd" then return self:command(t.v) end
  error("式の途中に " .. tostring(t.v ~= "" and t.v or "行末") .. " があります")
end
function Parser:command(v)
  if v == "frac" then
    local a = self:script(); local b = self:script()
    -- 微分: \frac{d}{dx} f , \frac{d^2}{dx^2} f , \frac{\partial}{\partial x} f
    local function dpart(e)                                     -- d / d^n / partial → 回数
      local nm, cnt = nil, 1
      if e.k == "pow" and e[1].k == "var" and e[2].k == "num" then nm, cnt = e[1].name, e[2].v elseif e.k == "var" then nm = e.name end
      if nm == "d" or nm == "partial" then return nm, cnt end
    end
    local an, ac = dpart(a)
    if an and b.k == "*" then
      local bl, br, bn = b[1], b[2], nil
      if bl.k == "var" and bl.name == an then
        local vn, vc = nil, 1
        if br.k == "var" then vn = br.name elseif br.k == "pow" and br[1].k == "var" and br[2].k == "num" then vn, vc = br[1].name, br[2].v end
        if vn and vc == ac then return { k = "deriv", var = vn, cnt = ac, body = self:mul() } end
      end
    end
    return { k = "/", a, b }
  elseif v == "binom" then
    local a = self:script(); return { k = "binom", a, self:script() }
  elseif v == "sqrt" then
    local n = { k = "num", v = 2 }
    if self:eat("sym", "[") then n = self:expr(); self:expect("sym", "]") end
    return { k = "root", n, self:script() }
  elseif v == "partial" then                              -- \partial_x f  (偏微分)。\frac{\partial}{\partial x} の中では、ただの記号
    if self:eat("sym", "_") then
      local var = self:script()
      if var.k ~= "var" then error("\\partial_x の x は 1 つの文字にしてください") end
      return { k = "deriv", var = var.name, cnt = 1, body = self:mul() }
    end
    return { k = "var", name = "partial" }
  elseif v == "lim" then                                  -- \lim_{x \to a} f
    self:expect("sym", "_"); self:expect("sym", "{")
    local var = self:expect("id").v
    self:expect("cmd", "to")
    local a = self:expr()
    self:expect("sym", "}")
    return { k = "limit", var = var, to = a, body = self:mul() }
  elseif v == "sum" or v == "prod" then
    self:expect("sym", "_"); self:expect("sym", "{")
    local var = self:expect("id").v
    self:expect("sym", "=")
    local lo = self:expr()
    self:expect("sym", "}"); self:expect("sym", "^")
    local hi = self:script()
    return { k = v, var = var, lo = lo, hi = hi, body = self:mul() }
  elseif v == "int" then                                  -- \int f dx , \int_a^b f dx
    local lo, hi
    while true do
      if self:eat("sym", "_") then lo = self:script()
      elseif self:eat("sym", "^") then hi = self:script()
      else break end
    end
    self.in_int = self.in_int + 1
    local body = self:add()
    self.in_int = self.in_int - 1
    local d = self:expect("id")
    if d.v ~= "d" then error("\\int の積分変数は dx の形で書いてください") end
    local var = self:expect("id").v
    return { k = "int", lo = lo, hi = hi, body = body, var = var }
  elseif v == "lfloor" or v == "lceil" then
    local e = self:expr()
    self:expect("cmd", v == "lfloor" and "rfloor" or "rceil")
    return { k = (v == "lfloor") and "floor" or "ceil", e }
  elseif FUNC[v] or v == "min" or v == "max" or v == "gcd" or v == "sgn" then
    local sup, sub
    while true do
      if self:eat("sym", "^") then sup = self:script()
      elseif self:eat("sym", "_") then sub = self:script()
      else break end
    end
    local args = self:at("sym", "(") and self:arglist() or { self:unary() }
    local node = { k = "call", name = v, sub = sub, args = args }
    if sup then return { k = "pow", node, sup } end
    return node
  end
  error("\\" .. v .. " は式の途中に置けません")
end

----------------------------------------------------------------------
-- 評価
----------------------------------------------------------------------
local V = { pi = math.pi, e = math.exp(1), tau = 2 * math.pi, infty = math.huge, [IMAG] = C(0, 1) }   -- 変数
local F = {}                                                                         -- ユーザー定義関数 name -> {params, body}
P.V, P.F = V, F

local function key_of(x)
  if type(x) == "number" and x == math.floor(x) and math.abs(x) < 1e15 then return string.format("%d", x) end
  if type(x) == "number" then return string.format("%.15g", x) end
  return tostring(x)
end

local ev

-- 添字の中に文字を並べたもの (R_{ab}, T_{room}) は、積ではなく 1 つのラベルの名前 (R_ab, T_room)。
-- 先頭が文字で、文字と整数だけが並んでいるときに限る (x_{i+1} や A_{i,j} や a_{2i} は今まで通り)
function P.juxt_label(s, env)
  if s.k ~= "*" or not s.imp then return nil end
  local parts, vars = {}, {}
  local function walk(n)
    if n.k == "*" and n.imp then return walk(n[1]) and walk(n[2]) end
    if n.k == "var" and n.sub == nil and n.name then parts[#parts + 1] = n.name; vars[#vars + 1] = n.name; return true end
    if n.k == "num" and type(n.v) == "number" and n.v == math.floor(n.v) and n.v >= 0 then parts[#parts + 1] = string.format("%d", n.v); return true end
    return false
  end
  if not walk(s) or #parts < 2 then return nil end
  if s.k == "*" and (function() local f = s; while f.k == "*" and f.imp do f = f[1] end; return f.k == "num" end)() then
    -- 数字から始まる (0d, 2x など): 文字が 1 つでも未定義のときだけ、ラベルとして読む (a_{2i} のように定義済みなら今まで通り積)
    local undefined = false
    for _, nm in ipairs(vars) do
      local v = env and env[nm]; if v == nil then v = V[nm] end
      if v == nil then undefined = true end
    end
    if not undefined then return nil end
  end
  return table.concat(parts)
end

local function sub_parts(sub, env)
  local items = (sub.k == "tuple") and sub or { sub }
  local out = {}
  for _, s in ipairs(items) do
    local lab = P.juxt_label(s, env)
    if lab then
      out[#out + 1] = lab
    elseif s.k == "var" and s.sub == nil and s.rm then
      out[#out + 1] = s.name                                          -- \mathrm{ad} / \ma{ad}: 立体のラベル。変数の値には読まない
    elseif s.k == "var" and s.sub == nil then
      local v = env[s.name]; if v == nil then v = V[s.name] end
      out[#out + 1] = (v ~= nil) and key_of(val(v)) or s.name        -- v_x のような名前そのもの
    else
      out[#out + 1] = key_of(val(ev(s, env)))
    end
  end
  return out
end
local function sub_key(sub, env) return table.concat(sub_parts(sub, env), "_") end

local NAMED = {
  mean = mean_u, stdev = stdev, sem = function(xs) return U.sigma(mean_u(xs)) end, meanval = meanval,
  val = val, err = err, relerr = function(u) return err(u) / math.abs(val(u)) end,
  meas = function(v, s) return U.meas(v, s) end,
  abs = function(x)
    if isC(x) then return cabs(x) end
    if isU(x) then return combine(math.abs(x.v), { { x, x.v >= 0 and 1 or -1 } }) end
    return math.abs(x)
  end,
  sgn = function(x) x = val(x); return (x > 0) and 1 or ((x < 0) and -1 or 0) end,
  sign = function(x) x = val(x); return (x > 0) and 1 or ((x < 0) and -1 or 0) end,
  aimag = function(x) return isC(x) and x.im or 0 end,
  conjg = function(x) return isC(x) and C(x.re, -x.im) or x end,
  cmplx = function(a, b) return C(val(a), val(b or 0)) end,
  arg = function(x) x = toC(x); return math.atan(x.im, x.re) end,
  sqrt = function(x) return apply_func("sqrt", x) end,
  floor = function(x) return math.floor(val(x)) end, ceiling = function(x) return math.ceil(val(x)) end,
  int = function(x) x = val(x); return x >= 0 and math.floor(x) or math.ceil(x) end,
  mod = function(a, b) return math.fmod(val(a), val(b)) end,
  dble = function(x) if isC(x) then return x.re end; return x end,
  real = function(x) if isC(x) then return x.re end; return x end,
  uncmode = function(m) P.mode = m; return nil end,
  N = function(x) return x end,
  reverse = function(xs) local out = {}; for i = #xs, 1, -1 do out[#out + 1] = xs[i] end; return out end,
}

-- 記号計算・行列・入出力の関数
local function sym_name(s)           -- 文字 x を表す S から名前を取り出す
  if isS(s) then
    local k, term = next(s.t)
    if k and not next(s.t, k) and term.c == 1 and not ATOM[k] and term.m[k] == 1 then return k end
  end
  error("文字 (変数) を指定してください")
end
local function ident(x) return x end
NAMED.expand, NAMED.simplify, NAMED.normal, NAMED.collect, NAMED.matrixform = ident, ident, ident, ident, ident
-- 最小二乗直線 y = a + b x: 傾きと切片に標準不確かさ (残差のばらつきから) を付けて { a, b } を返す
function P.linfit(xs, ys)
  local n = #xs
  if n < 2 or #ys ~= n then error("linfit: x と y は同じ個数 (2 個以上) のリストにしてください") end
  local sx, sy, sxx, sxy = 0, 0, 0, 0
  for i = 1, n do
    local x, y = tofloat(val(xs[i])), tofloat(val(ys[i]))
    sx = sx + x; sy = sy + y; sxx = sxx + x * x; sxy = sxy + x * y
  end
  local d = n * sxx - sx * sx
  local a, b = (sxx * sy - sxy * sx) / d, (n * sxy - sx * sy) / d
  local sa, sb = 0, 0
  if n > 2 then
    local ss = 0
    for i = 1, n do
      local r = tofloat(val(ys[i])) - a - b * tofloat(val(xs[i]))
      ss = ss + r * r
    end
    local s2 = ss / (n - 2)
    sb = math.sqrt(s2 * n / d)
    sa = math.sqrt(s2 * sxx / d)
  end
  return { U.meas(a, sa), U.meas(b, sb) }
end
NAMED.linfit = function(xs, ys)
  local r = P.linfit(xs, ys)
  V.fit_a, V.fit_b = r[1], r[2]
  return r
end
-- 重み付き最小二乗直線 y = a + b x (x にも y にも不確かさがあるときの「有効分散法」)
--   \mathrm{linfitw}(xs, ys, sy, sx): sy = y の不確かさのリスト, sx = x の不確かさのリスト
--   戻り値 { a, b, χ², ν, scale }。a と b には相関 (共分散) まで入った不確かさが付く。
--   不確かさは cov × max(1, χ²/ν) (χ² が大きいときは広げる)
function P.linfitw(xs, ys, sy, sx)
  local n = #xs
  if n < 3 or #ys ~= n or #sy ~= n or #sx ~= n then
    error("linfitw: x, y, σy, σx は同じ個数 (3 個以上) のリストにしてください")
  end
  local x, y, syv, sxv = {}, {}, {}, {}
  for i = 1, n do
    x[i], y[i] = tofloat(val(xs[i])), tofloat(val(ys[i]))
    syv[i], sxv[i] = tofloat(val(sy[i])), tofloat(val(sx[i]))
  end
  local mx, my = 0, 0
  for i = 1, n do mx = mx + x[i] / n; my = my + y[i] / n end
  local num, den = 0, 0
  for i = 1, n do num = num + (x[i] - mx) * (y[i] - my); den = den + (x[i] - mx) ^ 2 end
  local B = num / den                                   -- 重みなしの傾きから出発
  local S, Sx, Sy, Sxx, Sxy, D, w
  for _ = 1, 200 do
    S, Sx, Sy, Sxx, Sxy, w = 0, 0, 0, 0, 0, {}
    for i = 1, n do
      w[i] = 1 / (syv[i] ^ 2 + B ^ 2 * sxv[i] ^ 2)
      S = S + w[i]; Sx = Sx + w[i] * x[i]; Sy = Sy + w[i] * y[i]
      Sxx = Sxx + w[i] * x[i] ^ 2; Sxy = Sxy + w[i] * x[i] * y[i]
    end
    D = S * Sxx - Sx ^ 2
    local Bn = (S * Sxy - Sx * Sy) / D
    local done = math.abs(Bn - B) < 1e-12 * math.max(1, math.abs(Bn))
    B = Bn
    if done then break end
  end
  local a = (Sy - B * Sx) / S
  local chi2 = 0
  for i = 1, n do chi2 = chi2 + w[i] * (y[i] - a - B * x[i]) ^ 2 end
  local nu = n - 2
  local scale = math.max(1, chi2 / nu)
  local vaa, vbb, vab = scale * Sxx / D, scale * S / D, -scale * Sx / D
  local ua, ub = math.sqrt(vaa), math.sqrt(vbb)
  local k1 = new_source(B, ub)                           -- b の独立な源
  local rest = vaa - vab * vab / vbb                     -- a のうち b と無関係な分
  local k2 = new_source(a, math.sqrt(math.max(rest, 0)))
  local bU = setmetatable({ v = B, d = { [k1] = 1.0 } }, U)
  local aU = setmetatable({ v = a, d = { [k1] = vab / vbb, [k2] = 1.0 } }, U)
  return { aU, bU, chi2, nu, scale }
end
NAMED.linfitw = function(xs, ys, sy, sx) return P.linfitw(xs, ys, sy, sx) end
-- Excel の範囲 (K1:K3 は lex で \mathrm{xl}(\text{K1:K3}) に直される。読み込みは protex_xl.lua)
NAMED.xl = function(s)
  if not P.XL then error("Excel の読み込みは protex.sty に入っていません") end
  local r = P.XL.range(tostring(s))
  if type(r) == "table" and type(r[1]) == "table" and getmetatable(r[1]) == nil then r = P.mk_mat(r) end        -- 2 次元の範囲は行列 (A_{行,列})
  return r
end
P.NAMED, P.V, P.list_items, P.tofloat, P.mk_mat = NAMED, V, list_items, tofloat, mk_mat
do   -- 複素数 (文字式の中の虚数単位 i も扱う)
  local old = { real = NAMED.real, aimag = NAMED.aimag, conjg = NAMED.conjg, abs = NAMED.abs }
  NAMED.re = function(x) if isS(x) then return (CX.split(x)) end; if isC(x) then return x.re end; return x end
  NAMED.im = function(x) if isS(x) then local _, i = CX.split(x); return i end; if isC(x) then return x.im end; return 0 end
  NAMED.real = function(x) if isS(x) then return (CX.split(x)) end; return old.real(x) end
  NAMED.aimag = function(x) if isS(x) then local _, i = CX.split(x); return i end; return old.aimag(x) end
  NAMED.conj = function(x)
    if isS(x) then local r, i = CX.split(x); return r - i * s_sym("\1I") end
    return old.conjg(x)
  end
  NAMED.conjg = NAMED.conj
  NAMED.abs = function(x)
    if isS(x) and CX.has(x) then local r, i = CX.split(x); return s_fn("sqrt", r * r + i * i) end
    return old.abs(x)
  end
end
NAMED.factor = function(f) return s_factor(f) end
NAMED.D = function(f, x, n)
  local name, r = sym_name(x), f
  for _ = 1, (n or 1) do r = s_D(r, name) end
  return r
end
NAMED.series = function(f, x, a, n) return s_series(f, sym_name(x), a, n) end
local function map_numeric(x, g)
  if isM(x) then
    local o = {}
    for i, r in ipairs(x.rows) do o[i] = {}; for j, c in ipairs(r) do o[i][j] = g(c) end end
    return mk_mat(o)
  elseif type(x) == "table" and getmetatable(x) == nil then
    local o = {}
    for i, c in ipairs(x) do o[i] = map_numeric(c, g) end
    return o
  end
  return g(x)
end
NAMED.N = function(x, digits)
  return map_numeric(x, function(c)
    if isQ(c) then return tofloat(c) end
    if isS(c) then return s_num(c) end
    return c
  end)
end
NAMED.dot = function(a, b)
  if isM(a) and isM(b) and #a.rows[1] == 1 and #b.rows[1] == 1 then
    local r = mat_transpose(a) * b
    return r.rows[1][1]
  end
  return a * b
end
NAMED.inverse, NAMED.det, NAMED.transpose = mat_inverse, mat_det, mat_transpose
-- Fortran の組込み関数
for _, nm in ipairs({ "sin", "cos", "tan", "exp", "sinh", "cosh", "tanh" }) do NAMED[nm] = function(x) return apply_func(nm, x) end end
NAMED.log = function(x) return apply_func("ln", x) end
NAMED.log10 = function(x) return apply_func("log", x) end
NAMED.lg = NAMED.log10                                      -- \lg x (常用対数)
NAMED.asin = function(x) return apply_func("arcsin", x) end
NAMED.acos = function(x) return apply_func("arccos", x) end
NAMED.atan = function(x) return apply_func("arctan", x) end
NAMED.atan2 = function(y, x) return math.atan(tofloat(val(y)), tofloat(val(x))) end
NAMED.nint = function(x) x = tofloat(val(x)); local r = x >= 0 and math.floor(x + 0.5) or math.ceil(x - 0.5); return math.tointeger(r) or r end
NAMED.float = function(x) return val(x) + 0.0 end
NAMED.min = function(...) local a = { ... }; local r = a[1]; for i = 2, #a do if val(a[i]) < val(r) then r = a[i] end end; return r end
NAMED.max = function(...) local a = { ... }; local r = a[1]; for i = 2, #a do if val(a[i]) > val(r) then r = a[i] end end; return r end
NAMED.sign = function(a, b) a, b = val(a), val(b); a = math.abs(a); if b < 0 then return -a end; return a end
NAMED.real = function(x) if isC(x) then return x.re end; if type(x) == "number" then return x + 0.0 end; return x end
NAMED.dble = NAMED.real
NAMED.trim = function(s) return s end
NAMED.str = function(...)                                  -- str(文字列, 値, ...) : つなげた文字列
  local t = {}
  for i, v in ipairs({ ... }) do t[i] = (type(v) == "string") and v or (isQ(v) and string.format("%.6g", v.n / v.d)) or (type(v) == "number" and string.format("%.6g", v)) or tostring(v) end
  return table.concat(t)
end
NAMED.sum = function(v)
  if isV(v) then local t = 0; for _, x in ipairs(v.v) do t = t + x end; return t end
  if type(v) == "table" and getmetatable(v) == nil then local t = 0; for _, x in ipairs(v) do t = t + x end; return t end
  return v
end
NAMED.product = function(v) local t = 1; for _, x in ipairs(isV(v) and v.v or v) do t = t * x end; return t end
NAMED.size = function(v) return #(isV(v) and v.v or v) end
local function flatten_into(x, out)
  if isM(x) then for _, r in ipairs(x.rows) do for _, c in ipairs(r) do out[#out + 1] = c end end
  elseif type(x) == "table" and getmetatable(x) == nil then for _, c in ipairs(x) do flatten_into(c, out) end
  else out[#out + 1] = x end
  return out
end
NAMED.flatten = function(x) return flatten_into(x, {}) end
NAMED.maxabs = function(x)
  local m = 0
  for _, c in ipairs(flatten_into(x, {})) do m = math.max(m, math.abs(tofloat(val(c)))) end
  return m
end
NAMED.rhs = function(x)
  if type(x) == "table" and x.__rule then return x.val end
  if type(x) == "table" and getmetatable(x) == nil then local o = {}; for i, r in ipairs(x) do o[i] = (type(r) == "table" and r.__rule) and r.val or r end; return o end
  return x
end
NAMED.export = function(fname, data)
  local f = io.open(fname, "wb")
  if not f then error("ファイルに書けません: " .. tostring(fname)) end
  for _, row in ipairs(data) do
    local cells = {}
    if type(row) == "table" and getmetatable(row) == nil then for i, c in ipairs(row) do cells[i] = string.format("%.15g", tofloat(val(c))) end
    else cells[1] = string.format("%.15g", tofloat(val(row))) end
    f:write(table.concat(cells, " "), "\n")
  end
  f:close()
  return nil
end
NAMED.import = function(fname)
  local f = io.open(fname, "rb")
  if not f then error("ファイルがありません: " .. tostring(fname)) end
  local out = {}
  for ln in f:lines() do
    local row = {}
    for w in ln:gmatch("[^%s,]+") do row[#row + 1] = tonumber(w) end
    if #row > 0 then out[#out + 1] = (#row == 1) and row[1] or row end
  end
  f:close()
  return out
end

-- 方程式 g(x)=0 の解を、開始点 x0 の近くで探す (ニュートン法。収束しなければ符号変化を探して二分法)
local function find_root(g, x0)
  local x = x0
  for _ = 1, 200 do
    local fx = g(x)
    local h = 1e-7 * math.max(1, math.abs(x))
    local d = (g(x + h) - g(x - h)) / (2 * h)
    if d == 0 or d ~= d then break end
    local dx = fx / d
    x = x - dx
    if math.abs(dx) < 1e-14 * math.max(1, math.abs(x)) then
      if math.abs(g(x)) <= 1e-9 * math.max(1, math.abs(x)) then return x end
      break
    end
  end
  local best, bd = nil, math.huge
  local N, lo, hi = 6000, math.abs(x0) / 50, math.abs(x0) * 1.999
  if lo == 0 then lo, hi = 1e-6, 100 end
  local prev_x, prev_y
  for i = 0, N do
    local xx = lo * (hi / lo) ^ (i / N)
    local yy = g(xx)
    if prev_y and yy == yy and prev_y == prev_y and prev_y * yy < 0 then
      local a, b = prev_x, xx
      for _ = 1, 200 do
        local m = (a + b) / 2
        if g(a) * g(m) <= 0 then b = m else a = m end
      end
      local r = (a + b) / 2
      if math.abs(r - x0) < bd then best, bd = r, math.abs(r - x0) end
    end
    prev_x, prev_y = xx, yy
  end
  if best then return best end
  error("FindRoot が収束しませんでした")
end

local function new_list(items) return items end

-- 数値積分: 適応シンプソン (無限区間は変数変換)
local function nintegrate(f0, lo, hi)
  lo, hi = lo + 0.0, hi + 0.0
  local f = function(x) return f0(x + 0.0) end
  local g = f
  if lo == -math.huge and hi == math.huge then
    g = function(t) local u = 1 - t * t; return f(t / u) * (1 + t * t) / (u * u) end; lo, hi = -1 + 1e-9, 1 - 1e-9
  elseif hi == math.huge then
    local a = lo
    g = function(t) local u = 1 - t; return f(a + t / u) / (u * u) end; lo, hi = 0, 1 - 1e-9
  elseif lo == -math.huge then
    local b = hi
    g = function(t) local u = 1 - t; return f(b - t / u) / (u * u) end; lo, hi = 0, 1 - 1e-9
  end
  local function simpson(a, b, fa, fm, fb) return (b - a) / 6 * (fa + 4 * fm + fb) end
  local function rec(a, b, fa, fm, fb, whole, eps, depth)
    local m = (a + b) / 2
    local lm, rm = (a + m) / 2, (m + b) / 2
    local flm, frm = g(lm), g(rm)
    local left, right = simpson(a, m, fa, flm, fm), simpson(m, b, fm, frm, fb)
    if depth <= 0 or math.abs(left + right - whole) <= 15 * eps then return left + right + (left + right - whole) / 15 end
    return rec(a, m, fa, flm, fm, left, eps / 2, depth - 1) + rec(m, b, fm, frm, fb, right, eps / 2, depth - 1)
  end
  local function ge(x, toward)                     -- 端点で 0/0 などになる関数 (sin(x)/x) は、端点を少し内側へずらして測る
    local ok, v = pcall(g, x)
    if ok and v == v and v ~= math.huge and v ~= -math.huge then return v end
    local h = (hi - lo) * 1e-9
    return g(x + toward * h)
  end
  local fa, fb, fm = ge(lo, 1), ge(hi, -1), g((lo + hi) / 2)
  return rec(lo, hi, fa, fm, fb, simpson(lo, hi, fa, fm, fb), 1e-11, 40)
end

-- 多項式の数値解 (Durand-Kerner)。cs[0..deg]
local function poly_roots(cs, deg)
  local a = {}
  for i = 0, deg do a[i] = tofloat(cs[i] or 0) end
  while deg > 0 and a[deg] == 0 do deg = deg - 1 end
  if deg < 1 then return {} end
  local lead = a[deg]
  for i = 0, deg do a[i] = a[i] / lead end
  local z = {}
  for k = 1, deg do z[k] = C(0.4, 0.9) ^ (k - 1) end
  local function p(x) local r = C(1, 0); for i = deg - 1, 0, -1 do r = r * x + a[i] end; return r end
  for _ = 1, 2000 do
    local delta = 0
    for k = 1, deg do
      local den = C(1, 0)
      for j = 1, deg do if j ~= k then den = den * (z[k] - z[j]) end end
      local d = p(z[k]) / den
      z[k] = z[k] - d
      delta = math.max(delta, cabs(d))
    end
    if delta < 1e-15 then break end
  end
  local out = {}
  for k = 1, deg do
    local r = z[k]
    if math.abs(r.im) < 1e-10 * math.max(1, math.abs(r.re)) then out[#out + 1] = r.re else out[#out + 1] = r end
  end
  table.sort(out, function(x, y)
    local xr, xi = isC(x) and x.re or x, isC(x) and x.im or 0
    local yr, yi = isC(y) and y.re or y, isC(y) and y.im or 0
    if xi == 0 and yi ~= 0 then return true end
    if yi == 0 and xi ~= 0 then return false end
    if math.abs(xr - yr) > 1e-9 then return xr < yr end
    return xi < yi
  end)
  return out
end

-- 厳密解 (1次・2次、因数分解して 2 次以下に分けられる高次式)。それ以外は nil
local solve_exact
-- 3 次方程式の Cardano の公式 (実根が 1 つの場合は厳密。3 実根は nil → 数値解)
local function cardano(cs)
  local a, b, c, d = cs[3] or 0, cs[2] or 0, cs[1] or 0, cs[0] or 0
  for _, v in ipairs({ a, b, c, d }) do if not exact(v) then return nil end end
  local p = gdiv(3 * a * c - b * b, 3 * a * a)
  local q = gdiv(2 * b * b * b - 9 * a * b * c + 27 * a * a * d, 27 * a * a * a)
  local sft = gdiv(-b, 3 * a)
  local Dv = gdiv(q * q, 4) + gdiv(p * p * p, 27)
  local Df = tofloat(Dv)
  if Df < 0 then                                           -- 3 実根: 三角関数の形
    if not (P.sym and P.exact and P.cxsym ~= false) then return nil end
    local function afn(name, v)                           -- 数にも原子 (記号) を作る
      if isS(v) then return s_fn(name, v) end
      local key = name .. "(" .. tostring(v) .. ")"
      ATOM[key] = { kind = "fn", name = name, arg = v }
      return s_norm({ [key] = { c = 1, m = { [key] = 1 } } })
    end
    local sq = s_fn("sqrt", -gdiv(p, 3))
    local arg = gdiv(3 * q, 2 * p) * s_fn("sqrt", gdiv(-3, p))
    local ang = afn("arccos", arg)
    local out = {}
    for k = 0, 2 do
      local th = ang * mkq(1, 3) - mkq(2 * k, 3) * s_sym("pi")
      out[#out + 1] = sft + 2 * sq * s_fn("cos", th)
    end
    return out
  end
  if Df == 0 then
    if p == 0 then return { sft } end
    return { sft + gdiv(3 * q, p), sft - gdiv(3 * q, 2 * p) }
  end
  local sq = s_fn("sqrt", Dv)
  local u = s_fn("cbrt", -gdiv(q, 2) + sq)
  local inv_u = isS(u) and s_pow(u, -1) or gdiv(1, u)
  local v = (-gdiv(p, 3)) * inv_u
  local x1 = u + v + sft
  if P.sym and P.exact and P.cxsym ~= false then
    local s3 = s_fn("sqrt", 3)
    local w = (-1 + s_sym("\1I") * s3) * mkq(1, 2)
    local wb = (-1 - s_sym("\1I") * s3) * mkq(1, 2)
    return { x1, w * u + wb * v + sft, wb * u + w * v + sft }
  end
  local fc = {}
  for i = 0, 3 do fc[i] = tofloat(cs[i] or 0) end
  local rs = poly_roots(fc, 3)
  local xf = numval(x1)
  local best, bi = math.huge, 1
  for i, r in ipairs(rs) do
    local rr = isC(r) and r.re or r
    local ri = isC(r) and r.im or 0
    local dd = (rr - xf) ^ 2 + ri ^ 2
    if dd < best then best, bi = dd, i end
  end
  local out = { x1 }
  for i, r in ipairs(rs) do if i ~= bi then out[#out + 1] = r end end
  return out
end
solve_exact = function(expr, var)
  local cs, deg = poly_coeffs(expr, var)
  if not cs then return nil end
  local function c(i) return cs[i] or 0 end
  if deg == 0 then return {} end
  if deg >= 3 and isS(expr) then
    local f = s_factor(expr)
    if not isS(f) then return nil end
    local pieces = {}                                  -- 因子 (多項式) のリスト
    local roots = {}
    local _, only = next(f.t)
    if next(f.t, _) == nil then                       -- 積の形
      for a, e in pairs(only.m) do
        local at = ATOM[a]
        if at and at.kind == "sum" and isint(e) and e > 0 and depends(at.arg, var) then pieces[#pieces + 1] = at.arg
        elseif a == var then roots[#roots + 1] = 0 end
      end
    else pieces[1] = expr end                          -- 既約
    local ok = true
    for _, pc in ipairs(pieces) do
      local cs2, d2 = poly_coeffs(pc, var)
      local rs
      if not cs2 then ok = false; break end
      if d2 <= 2 then rs = solve_exact(pc, var)
      elseif d2 == 3 then rs = cardano(cs2)
      elseif d2 == 4 and not ((cs2[1] or 0) == 0 and (cs2[3] or 0) == 0) then       -- 一般の 4 次: Ferrari の方法
        local a4, b4, c4, d4, e4 = cs2[4], cs2[3] or 0, cs2[2] or 0, cs2[1] or 0, cs2[0] or 0
        local okx = true
        for _, v in ipairs({ a4, b4, c4, d4, e4 }) do if not exact(v) then okx = false end end
        if okx then
          local p = gdiv(8 * a4 * c4 - 3 * b4 * b4, 8 * a4 * a4)
          local q = gdiv(b4 * b4 * b4 - 4 * a4 * b4 * c4 + 8 * a4 * a4 * d4, 8 * a4 * a4 * a4)
          local r = gdiv(-3 * gpow(b4, 4) + 256 * gpow(a4, 3) * e4 - 64 * a4 * a4 * b4 * d4 + 16 * a4 * b4 * b4 * c4, 256 * gpow(a4, 4))
          local ms = s_sym("\1m")
          local resolvent = 8 * s_pow(ms, 3) + 8 * p * s_pow(ms, 2) + (2 * p * p - 8 * r) * ms - q * q
          local mr = isS(resolvent) and solve_exact(resolvent, "\1m") or nil
          local m
          for _, cand in ipairs(mr or {}) do
            if not CX.has(cand) and not isC(cand) then
              local okv, vv = pcall(numval, cand)
              if okv and vv > 1e-9 then m = cand; break end
            end
          end
          if m then
            local s = s_fn("sqrt", 2 * m)
            local sh = gdiv(-b4, 4 * a4)
            local ys = s_sym("\1y")
            local q4m = gdiv(q, 4) * (isS(m) and s_pow(m, -1) or gdiv(1, m))
            local r1 = solve_exact(s_pow(ys, 2) - s * ys + p / 2 + m + s * q4m, "\1y")
            local r2 = solve_exact(s_pow(ys, 2) + s * ys + p / 2 + m - s * q4m, "\1y")
            if r1 and r2 then
              rs = {}
              for _, y in ipairs(r1) do rs[#rs + 1] = y + sh end
              for _, y in ipairs(r2) do rs[#rs + 1] = y + sh end
            end
          end
        end
      elseif d2 == 4 and (cs2[1] or 0) == 0 and (cs2[3] or 0) == 0 then            -- a x^4 + c x^2 + e
        local zs = solve_exact(cs2[4] * s_pow(s_sym("\1z"), 2) + (cs2[2] or 0) * s_sym("\1z") + (cs2[0] or 0), "\1z")
        if zs then
          rs = {}
          for _, z in ipairs(zs) do
            local zf
            if not isC(z) and not CX.has(z) then
              local okz, zv = pcall(numval, z)
              if okz and type(zv) == "number" then zf = zv end
            end
            local r
            if zf and zf < 0 and P.sym and P.exact and P.cxsym ~= false then r = s_sym("\1I") * s_fn("sqrt", -z) else r = s_fn("sqrt", z) end
            rs[#rs + 1] = r; rs[#rs + 1] = -r
          end
        end
      end
      if not rs then ok = false; break end
      for _, r in ipairs(rs) do roots[#roots + 1] = r end
    end
    if not ok then return nil end
    local uniq, seen = {}, {}
    for _, r in ipairs(roots) do local k = tostring(isS(r) and skey(r) or r); if not seen[k] then seen[k] = 1; uniq[#uniq + 1] = r end end
    return uniq
  end
  if deg == 1 then return { gdiv(-c(0), c(1)) } end
  if deg == 2 then
    local a, b, cc = c(2), c(1), c(0)
    local disc = b * b - 4 * a * cc
    local sq
    if isS(disc) then sq = s_pow(disc, mkq(1, 2))
    else
      local df = tofloat(disc)
      if df < 0 then
        local r = s_fn("sqrt", -disc)
        if P.sym and P.exact and P.cxsym ~= false then sq = s_sym("\1I") * r
        elseif isS(r) then sq = C(0, math.sqrt(-df)) else sq = C(0, 1) * r end
      else sq = s_fn("sqrt", disc) end
    end
    local two_a = 2 * a
    return { gdiv(-b - sq, two_a), gdiv(-b + sq, two_a) }
  end
  return nil
end

-- 連立方程式: 1 次の式から文字を消去 (代入) し、1 文字だけの式は solve_exact / 数値解で解く。解の組のリストを返す
function P.solve_system(eqs, vars, numeric)
  local function sub(e, map) if isS(e) then return s_subs(e, map) end; return e end
  local function iszero(e) return not isS(e) and e == 0 end
  local results = {}
  local function rec(es, vs, chain)
    -- 0 になった式を除き、矛盾 (定数 ≠ 0) があれば打ち切る
    local live = {}
    for _, e in ipairs(es) do
      if not isS(e) then
        if not iszero(e) and math.abs(tofloat(val(e))) > 1e-9 then return end
      else live[#live + 1] = e end
    end
    if #vs == 0 then
      if #live > 0 then return end
      local sol = {}
      for k = #chain, 1, -1 do
        local v, ex = chain[k][1], chain[k][2]
        local map = {}
        for q = k + 1, #chain do map[chain[q][1]] = sol[chain[q][1]] end
        sol[v] = sub(ex, map)
      end
      results[#results + 1] = sol
      return
    end
    -- 1 次で、係数が数のものを探す
    for ei, e in ipairs(live) do
      for vi, v in ipairs(vs) do
        local cs, deg = poly_coeffs(e, v)
        if cs and deg == 1 and not isS(cs[1]) and cs[1] ~= 0 then
          local val_ = gdiv(-(cs[0] or 0), cs[1])
          local rest, nvs = {}, {}
          for ej, e2 in ipairs(live) do if ej ~= ei then rest[#rest + 1] = sub(e2, { [v] = val_ }) end end
          for vj, v2 in ipairs(vs) do if vj ~= vi then nvs[#nvs + 1] = v2 end end
          local nc = {}
          for _, c in ipairs(chain) do nc[#nc + 1] = c end
          nc[#nc + 1] = { v, val_ }
          rec(rest, nvs, nc)
          return
        end
      end
    end
    -- 1 文字だけを含む式を解く
    for ei, e in ipairs(live) do
      for vi, v in ipairs(vs) do
        local only = true
        for a in pairs(select(2, next(e.t)) and {} or {}) do end
        for _, other in ipairs(vs) do
          if other ~= v and depends(e, other) then only = false end
        end
        if only then
          local roots = (not numeric) and solve_exact(e, v) or nil
          if not roots then
            local cs, deg = poly_coeffs(e, v)
            if cs then roots = poly_roots(cs, deg) end
          end
          if roots then
            for _, r in ipairs(roots) do
              local rest, nvs = {}, {}
              for ej, e2 in ipairs(live) do if ej ~= ei then rest[#rest + 1] = sub(e2, { [v] = r }) end end
              for vj, v2 in ipairs(vs) do if vj ~= vi then nvs[#nvs + 1] = v2 end end
              local nc = {}
              for _, c in ipairs(chain) do nc[#nc + 1] = c end
              nc[#nc + 1] = { v, r }
              rec(rest, nvs, nc)
            end
            return
          end
        end
      end
    end
  end
  rec(eqs, vars, {})
  return results
end

ev = function(n, env)
  local k = n.k
  if k == "num" then return n.v
  elseif k == "str" then return n.v
  elseif k == "list" then
    local out = {}
    local dec
    for i = 1, #n do
      out[i] = ev(n[i], env)
      if n[i].k == "num" and n[i].dec then dec = math.max(dec or 0, n[i].dec) end
    end
    if dec and #n > 0 then
      local all = true
      for i = 1, #n do if n[i].k ~= "num" then all = false end end
      if all then out.dec = dec end                       -- 数だけの並び: 書かれた小数の桁を覚えておく (mean が最小の目盛りを知る)
    end
    return out
  elseif k == "var" then
    local name = n.name
    if n.sub == nil and P.pyon and name:find(".", 1, true) then name = name:match("([^.]+)$") end   -- np.pi, math.pi
    if n.sub == nil then
      if name == IMAG and P.sym and P.exact and not P.pyon and env[name] == nil then return s_sym("\1I") end
      local v = env[name]; if v == nil then v = V[name] end
      if v == nil then
        if P.sym then return s_sym(name) end
        error("未定義の変数: " .. name)
      end
      return v
    end
    if F[name] then return P.call(name, { ev(n.sub, env) }) end
    local parts = sub_parts(n.sub, env)
    local nm = name .. "_" .. table.concat(parts, "_")
    local v = env[nm]; if v == nil then v = V[nm] end
    if v ~= nil then return v end
    local base = env[name]; if base == nil then base = V[name] end
    if isM(base) then                                                                     -- 行列・ベクトルの成分 (1始まり)
      local i, j = tonumber(parts[1]), tonumber(parts[2] or 1)
      local row = base.rows[i]
      if not row or row[j] == nil then error("添字が範囲外です: " .. nm) end
      return row[j]
    end
    if type(base) == "table" and getmetatable(base) == nil then                           -- リストの添字 (1始まり)
      local item = base[tonumber(parts[1])]
      if item ~= nil and parts[2] and type(item) == "table" then item = item[tonumber(parts[2])] end
      if item == nil then error("添字が範囲外です: " .. nm) end
      return item
    end
    -- T_{ad,i}: ラベル ad の名前 T_ad がリストなら、その i 番目 (複数の添字をラベルと番号に分けて読む)
    for cut = #parts - 1, 1, -1 do
      local key2 = name .. "_" .. table.concat(parts, "_", 1, cut)
      local b2 = env[key2]; if b2 == nil then b2 = V[key2] end
      if b2 ~= nil and isV(b2) then b2 = b2.v end
      if b2 ~= nil then
        local i = tonumber(parts[cut + 1])
        if isM(b2) and i then
          local row = b2.rows[i]; local j = tonumber(parts[cut + 2] or 1)
          if row and j and row[j] ~= nil then return row[j] end
        elseif type(b2) == "table" and getmetatable(b2) == nil and i then
          local item = b2[i]
          if item ~= nil and parts[cut + 2] and type(item) == "table" then item = item[tonumber(parts[cut + 2])] end
          if item ~= nil then return item end
        end
        if os.getenv("PROTEX_DEBUG") then
          local ks = {}
          for kk in pairs(b2) do ks[#ks + 1] = tostring(kk) end
          io.stderr:write("SUBDBG key2=", key2, " i=", tostring(i), " type=", type(b2), " mt=", tostring(getmetatable(b2) ~= nil), " keys=", table.concat(ks, ","), "\n")
        end
        error("添字が範囲外です: " .. nm)
      end
    end
    if P.sym then return s_sym(nm) end
    error("未定義の変数: " .. nm)
  elseif k == "app" then
    local name = n.name
    if P.ode and name == P.ode.name then return P.ode.get(n.primes or 0) end        -- 微分方程式の中の y(x), y'(x)
    if P.pyon then
      local handled, r = P.pycall(n, env)                                           -- Python の関数 (np.sin, plt.plot, len ...)
      if handled then return r end
    end
    if P.mpl then                                              -- mathematicapl (強化版): 使うときだけ読み込む
      P.mpl_ctx = P.mpl_ctx or { P = P, ev = ev, val = val, tofloat = tofloat, numval = numval, nintegrate = nintegrate, poly_coeffs = poly_coeffs, find_root = find_root,
        s_sym = s_sym, s_subs = s_subs, mk_mat = mk_mat, NAMED = NAMED, qdiv = function(a, b) return mkq(a, b) end }
      local handled, r = P.mathpl().hook(name, n, env, P.mpl_ctx)
      if handled then return r end
    end
    if name == "table" then                                   -- table(式, 変数, 始, 終 [, 刻み])
      local var = n.args[2].name
      local lo, hi = val(ev(n.args[3], env)), val(ev(n.args[4], env))
      local step = n.args[5] and val(ev(n.args[5], env)) or 1
      local out, loc = {}, setmetatable({}, { __index = env })
      local cnt = math.floor((hi - lo) / step + 1e-9)
      for i = 0, cnt do loc[var] = lo + i * step; out[#out + 1] = ev(n.args[1], loc) end
      return out
    elseif name == "findroot" then                            -- findroot(左辺 = 右辺, 変数, 開始点)
      local eq, var = n.args[1], n.args[2].name
      local x0 = val(ev(n.args[3], env))
      local function g(x)
        local loc = setmetatable({ [var] = x }, { __index = env })
        if eq.k == "cmp" then return val(ev(eq[1], loc)) - val(ev(eq[2], loc)) end
        return val(ev(eq, loc))
      end
      return { __rule = true, var = var, val = find_root(g, x0) }
    elseif name == "subs" and n.args[2] then                  -- subs(式, 規則) / subs(式, x, 値, y, 値 ...)
      local rule = ev(n.args[2], env)
      if type(rule) == "table" and rule.__rule then
        if not P.sym then return ev(n.args[1], setmetatable({ [rule.var] = rule.val }, { __index = env })) end
        local e = ev(n.args[1], env)
        return s_subs(e, { [rule.var] = rule.val })
      end
      local e, map = ev(n.args[1], env), {}
      local i = 2
      while n.args[i] do
        local nm = sym_name(ev(n.args[i], env))
        map[nm] = ev(n.args[i + 1], env)
        i = i + 2
      end
      return s_subs(e, map)
    elseif name == "solve" or name == "nsolve" then            -- solve(方程式, x) : {x → 値, ...} のリスト
      local eq = n.args[1]
      if eq.k == "list" and n.args[2].k == "list" then           -- 連立方程式 solve({式, 式, ...}, {x, y, ...})
        local es, vs = {}, {}
        for i = 1, #eq do
          local it = eq[i]
          if it.k == "cmp" then es[i] = ev(it[1], env) - ev(it[2], env) else es[i] = ev(it, env) end
        end
        for i = 1, #n.args[2] do vs[i] = sym_name(ev(n.args[2][i], env)) end
        local sols = P.solve_system(es, vs, name == "nsolve")
        if #sols == 0 then error("解がありません (または解けない連立方程式です)") end
        local outs = {}
        for si, sol in ipairs(sols) do
          local row = {}
          for i, v in ipairs(vs) do row[i] = { __rule = true, var = v, val = sol[v] } end
          outs[si] = row
        end
        if #outs == 1 then return outs[1] end
        return outs
      end
      local var = sym_name(ev(n.args[2], env))
      local expr
      if eq.k == "cmp" and (eq.op == "=" or eq.op == "==") then expr = ev(eq[1], env) - ev(eq[2], env) else expr = ev(eq, env) end
      local vals
      if name == "solve" then vals = solve_exact(expr, var) end
      if not vals then
        local cs, deg = poly_coeffs(expr, var)
        if not cs then error("この方程式は解けません (多項式ではありません)。findroot を使ってください") end
        vals = poly_roots(cs, deg)
      end
      local out = {}
      for i, v in ipairs(vals) do out[i] = { __rule = true, var = var, val = v } end
      return out
    elseif name == "decimals" then                              -- decimals(名前, 桁数): その値を本文に出すときの小数点以下の桁数
      local nm = n.args[1].name
      local d = tofloat(val(ev(n.args[2], env)))
      P.DP[nm] = math.floor(d)
      return nil
    elseif name == "clear" then
      for _, a in ipairs(n.args) do
        if a.k == "var" then
          V[a.name] = nil
          if a.sub then V[a.name .. "_" .. sub_key(a.sub, env)] = nil end
        end
      end
      return nil
    elseif name == "assume" then return nil
    elseif name == "nintegrate" then                            -- nintegrate(式, x, 下端, 上端)
      local var = n.args[2].name
      local lo, hi = tofloat(val(ev(n.args[3], env))), tofloat(val(ev(n.args[4], env)))
      return nintegrate(function(x) return numval(ev(n.args[1], setmetatable({ [var] = x }, { __index = env }))) end, lo, hi)
    elseif name == "plot" or name == "listplot" or name == "parametricplot" or name == "contourplot" or name == "points"
        or name == "plot3d" or name == "contourplot3d" then
      if name == "points" and P.anim then
        table.insert(P.anim, P.plot_app(name, n, env, true))
        return nil
      end
      table.insert(P.IO.out, { fig = P.plot_app(name, n, env) })
      return nil
    elseif name == "animbegin" then P.anim = {}; return nil
    elseif name == "animend" then
      local fps = n.args[1] and tofloat(val(ev(n.args[1], env))) or 10
      local frames = P.anim or {}
      P.anim = nil
      table.insert(P.IO.out, { fig = P.animate_tex(frames, fps) })
      return nil
    elseif name == "animate" then                              -- animate(作図, 変数, 始, 終, 刻み, fps)
      local inner = n.args[1]
      if inner.k ~= "app" then error("animate の第1引数は plot(...) などの作図です") end
      local var = n.args[2].name
      local lo, hi = tofloat(val(ev(n.args[3], env))), tofloat(val(ev(n.args[4], env)))
      local step = tofloat(val(ev(n.args[5], env)))
      local fps = n.args[6] and tofloat(val(ev(n.args[6], env))) or 5
      local frames, loc = {}, setmetatable({}, { __index = env })
      local k = 0
      while lo + k * step <= hi + 1e-9 do
        loc[var] = lo + k * step
        frames[#frames + 1] = P.plot_app(inner.name, inner, loc, true)
        k = k + 1
      end
      table.insert(P.IO.out, { fig = P.animate_tex(frames, fps) })
      return nil
    elseif name == "dsolve" or name == "ndsolve" then
      return P.solve_ode(name, n, env)
    end
    local args = {}
    for i, a in ipairs(n.args) do args[i] = ev(a, env) end
    if NAMED[name] then return NAMED[name](table.unpack(args)) end
    if F[name] then return P.call(name, args) end
    if #args == 1 then
      local v = env[name]; if v == nil then v = V[name] end
      if v == nil and P.sym and (n.primes or 0) == 0 and not (P.ode and name == P.ode.name) then v = s_sym(name) end
      if v ~= nil then return v * args[1] end
    end
    error("未定義の関数: " .. name)
  elseif k == "mat" then
    local rows = {}
    for i, r in ipairs(n.rows) do
      rows[i] = {}
      for j, cell in ipairs(r) do rows[i][j] = ev(cell, env) end
    end
    return mk_mat(rows)
  elseif k == "cases" then
    for _, r in ipairs(n.rows) do
      if r.cond == nil or ev(r.cond, env) then return ev(r.value, env) end
    end
    error("場合分けのどの条件にも当てはまりません")
  elseif k == "arr" then
    local out, i = {}, 1
    while true do
      local v = V[n.name .. "_" .. i]
      if v == nil then break end
      out[i] = v; i = i + 1
    end
    return setmetatable({ v = out }, Vec)
  elseif k == "deriv" then
    local body = ev(n.body, setmetatable({ [n.var] = s_sym(n.var) }, { __index = env }))
    return NAMED.D(body, s_sym(n.var), n.cnt)
  elseif k == "limit" then
    if not P.mpl then error("\\lim は mathematicapl 環境で使えます (\\begin{mathematicapl})") end
    local a = tofloat(val(ev(n.to, env)))
    return P.mathpl().limit_core(function(x) return numval(ev(n.body, setmetatable({ [n.var] = x }, { __index = env }))) end, a)
  elseif k == "int" then
    local var = n.var
    local loc = setmetatable({ [var] = s_sym(var) }, { __index = env })
    local lo = n.lo and ev(n.lo, env)
    local hi = n.hi and ev(n.hi, env)
    local okF, F = pcall(function() return s_int(ev(n.body, loc), var) end)
    if not n.lo then
      if not okF then error(tostring(F):gsub("^.-:%d+: ", "")) end
      return F
    end
    if okF then
      local function at(x)
        if type(x) == "number" and math.abs(x) == math.huge then
          -- 無限遠での極限: exp(負の定数 × x) の項は 0
          local res = 0
          for _, term in pairs(isS(F) and F.t or {}) do
            local dead = false
            for a in pairs(term.m) do
              local atm = ATOM[a]
              if atm and atm.kind == "fn" and atm.name == "exp" then
                local k = s_D(atm.arg, var)
                if type(k) == "number" and ((x > 0 and k < 0) or (x < 0 and k > 0)) then dead = true end
              end
            end
            if not dead then error("無限遠での極限は未対応です") end
          end
          return res
        end
        return s_subs(F, { [var] = x })
      end
      local ok2, r = pcall(function() return at(hi) - at(lo) end)
      if ok2 then return r end
    end
    local function f(x) return numval(ev(n.body, setmetatable({ [var] = x }, { __index = env }))) end
    return nintegrate(f, numval(lo), numval(hi))
  elseif k == "neg" then return -ev(n[1], env)
  elseif k == "+" then return ev(n[1], env) + ev(n[2], env)
  elseif k == "-" then return ev(n[1], env) - ev(n[2], env)
  elseif k == "*" then return ev(n[1], env) * ev(n[2], env)
  elseif k == "/" then
    local a, b = ev(n[1], env), ev(n[2], env)
    if not isU(b) and not isS(b) and b == 0 then error("0で割りました") end
    if P.fint and isint(a) and isint(b) then                                          -- Fortran: 整数どうしの割り算は 0 に向かって切り捨て
      local q = a // b
      if a % b ~= 0 and ((a < 0) ~= (b < 0)) then q = q + 1 end
      return q
    end
    if P.exact and exact(a) and exact(b) then return Q.__div(a, b) end                 -- 整数どうしは分数のまま (sym)
    return a / b
  elseif k == "%" then return math.fmod(val(ev(n[1], env)), val(ev(n[2], env)))
  elseif k == "pm" then return U.meas(val(ev(n[1], env)), val(ev(n[2], env)))
  elseif k == "pow" then
    local n1 = n[1]
    if n1.k == "app" and #n1.args == 1 and (n1.primes or 0) == 0 and not NAMED[n1.name] and not F[n1.name]
        and not (P.ode and n1.name == P.ode.name) and not P.pyon then      -- x(x+1)^2 は x * (x+1)^2 (べきは括弧だけにかかる)
      local v = env[n1.name]; if v == nil then v = V[n1.name] end
      if v == nil and P.sym then v = s_sym(n1.name) end
      if v ~= nil then return v * ev({ k = "pow", n1.args[1], n[2] }, env) end
    end
    local b, e = ev(n[1], env), ev(n[2], env)
    if isC(b) or isC(e) then return b ^ e end
    if P.fint and isint(b) and isint(e) and e >= 0 then
      local r, base, k = 1, b, e                      -- 2乗を繰り返して計算
      while k > 0 do
        if k % 2 == 1 then r = r * base end
        base = base * base; k = k // 2
      end
      return r
    end
    if P.exact and exact(b) and exact(e) then return npow(b, e) end
    if type(b) == "number" and type(e) == "number" and b < 0 and e ~= math.floor(e) then error("負数の非整数乗は実数になりません") end
    return b ^ e
  elseif k == "fact" then
    local x = val(ev(n[1], env))
    if x < 0 or x ~= math.floor(x) then error("階乗は 0 以上の整数に対して定義されます") end
    local r = 1
    for i = 2, x do r = r * i end
    return r
  elseif k == "abs" then return NAMED.abs(ev(n[1], env))
  elseif k == "floor" then return math.floor(val(ev(n[1], env)))
  elseif k == "ceil" then return math.ceil(val(ev(n[1], env)))
  elseif k == "root" then
    local r, x = val(ev(n[1], env)), ev(n[2], env)
    if r == 2 then
      if type(x) == "number" and x < 0 and not P.exact then error("負数の平方根は実数になりません") end
      return apply_func("sqrt", x)
    end
    return x ^ (1 / r)
  elseif k == "binom" then
    local a, b = val(ev(n[1], env)), val(ev(n[2], env))
    local r = 1
    for i = 1, b do r = r * (a - b + i) / i end
    return math.floor(r + 0.5)
  elseif k == "call" then
    local name = n.name
    local args = {}
    for i, a in ipairs(n.args) do args[i] = ev(a, env) end
    if name == "min" or name == "max" then
      local r = args[1]
      for i = 2, #args do
        if (name == "min" and val(args[i]) < val(r)) or (name == "max" and val(args[i]) > val(r)) then r = args[i] end
      end
      return r
    elseif name == "sgn" then local x = val(args[1]); return x > 0 and 1 or (x < 0 and -1 or 0)
    elseif name == "gcd" then
      local a, b = math.abs(val(args[1])), math.abs(val(args[2]))
      while b ~= 0 do a, b = b, a % b end
      return a
    end
    if name == "log" and n.sub then return apply_func("ln", args[1]) / math.log(val(ev(n.sub, env))) end
    return apply_func(name, args[1])
  elseif k == "sum" or k == "prod" then
    local lo0, hi0 = ev(n.lo, env), ev(n.hi, env)
    if k == "sum" and (isS(lo0) or isS(hi0)) then return P.sym_sum(n, env, lo0, hi0) end
    local lo, hi = val(lo0), val(hi0)
    if hi == math.huge and k == "sum" and P.exact then return P.inf_sum(n, env, lo0) end
    if hi == math.huge then error("無限和は計算できません") end
    local acc = (k == "sum") and 0 or 1
    local loc = setmetatable({}, { __index = env })
    for i = lo, hi do
      loc[n.var] = i
      local v = ev(n.body, loc)
      if k == "sum" then acc = acc + v else acc = acc * v end
    end
    return acc
  elseif k == "cmp" then
    local a, b = val(ev(n[1], env)), val(ev(n[2], env))
    local op = n.op
    if op == "=" or op == "==" then return math.abs(a - b) <= 1e-12 * math.max(1, math.abs(a), math.abs(b)) end
    if op == "!=" then return math.abs(a - b) > 1e-12 * math.max(1, math.abs(a), math.abs(b)) end
    if op == "<" then return a < b elseif op == ">" then return a > b elseif op == "<=" then return a <= b else return a >= b end
  elseif k == "and" then return (ev(n[1], env) and ev(n[2], env)) and true or false
  elseif k == "or" then return (ev(n[1], env) or ev(n[2], env)) and true or false
  elseif k == "if" then if ev(n[1], env) then return ev(n[2], env) else return ev(n[3], env) end
  elseif P.pynodes and P.pynodes[k] then return P.pynodes[k](n, env)
  end
  error("内部エラー: " .. tostring(k))
end

function P.call(name, args)
  local f = F[name]
  if not f then error("未定義の関数: " .. name) end
  if f.native then return f.native(table.unpack(args)) end                 -- ndsolve の解など
  if #f.params ~= #args then error(name .. " は引数 " .. #f.params .. " 個が必要です") end
  local env = {}
  for i, p in ipairs(f.params) do env[p] = args[i] end
  return ev(f.body, env)
end

----------------------------------------------------------------------
-- 文: 代入・関数定義・≡ ・ブロック (for / while / if)
----------------------------------------------------------------------
local function is_name(ts)
  if #ts == 0 or ts[1].t ~= "id" then return false end
  local p = new_parser(ts)
  p:next()
  if p:eat("sym", "_") then
    local ok = pcall(function() p:script() end)
    if not ok then return false end
  end
  return p:peek().t == "eof"
end

local function equiv_to_assign(toks)
  local idx
  for i, t in ipairs(toks) do if t.t == "sym" and t.v == "EQUIV" then idx = i; break end end
  local left, right = {}, {}
  for i = 1, idx - 1 do left[#left + 1] = toks[i] end
  for i = idx + 1, #toks do right[#right + 1] = toks[i] end
  local r_defined = (#right == 1 and V[right[1].v] ~= nil)
  if #right > 1 then r_defined = true end                      -- T_{ad} や f_{dr,2} のような、複数の記号でできた右辺は、値を読む側 (左を定義する)
                                                               -- (式を読む時点では、前の行がまだ実行されていないので、ここでは評価しない)
  local out = {}
  local function cat(a, b, c) for _, x in ipairs(a) do out[#out + 1] = x end; out[#out + 1] = { t = "sym", v = "=" }; for _, x in ipairs(c) do out[#out + 1] = x end end
  local l_name, r_name = #left > 0 and is_name(left), #right > 0 and is_name(right)
  if l_name and (r_defined or not r_name) then cat(left, nil, right); return out end
  if r_name and not r_defined then cat(right, nil, left); return out end
  if l_name then cat(left, nil, right); return out end
  -- 関数の定義 f(x, y) \equiv ...
  if #left >= 4 and left[1].t == "id" and left[2].t == "sym" and left[2].v == "(" and left[#left].t == "sym" and left[#left].v == ")" then
    local okf = true
    for q = 3, #left - 1 do
      local tk = left[q]
      if not ((q % 2 == 1 and tk.t == "id") or (q % 2 == 0 and tk.t == "sym" and tk.v == ",")) then okf = false end
    end
    if okf then cat(left, nil, right); return out end
  end
  error("\\equiv の片側には、定義する名前 (f など) を書いてください")
end

-- 'x = e' / 'x_i = e' / 'f(x,y) = e' を解析 (違えば nil)
local function parse_assign(toks)
  for _, t in ipairs(toks) do
    if t.t == "sym" and t.v == "EQUIV" then toks = equiv_to_assign(toks); break end
  end
  if #toks == 0 or toks[1].t ~= "id" then return nil end
  local p = new_parser(toks)
  local name = p:next().v
  local sub, params = nil, nil
  if p:eat("sym", "_") then
    local ok, r = pcall(function() return p:script() end)
    if not ok then return nil end
    sub = r
  end
  if p:at("sym", "(") then
    p:next()
    params = {}
    while true do
      local t = p:eat("id")
      if not t then return nil end
      params[#params + 1] = t.v
      if p:eat("sym", ",") then
      elseif p:eat("sym", ")") then break
      else return nil end
    end
  end
  if not p:eat("sym", "=") then return nil end
  local body = p:expr()
  if p:peek().t ~= "eof" then error("余分な入力: " .. tostring(p:peek().v)) end
  return { k = "assign", name = name, sub = sub, params = params, body = body }
end

local TYPES = {}          -- 変数名 -> integer / real / complex (型宣言)
P.types = TYPES
local IO = { out = {}, stdin = {}, readers = {}, written = {}, order = {}, units = {} }   -- print / read / write の状態
local function unit_name(u) return u and (IO.units[u] or ("fort." .. u)) or nil end
P.IO = IO

local function coerce(name, v)
  local t = TYPES[name]
  if t == "integer" and type(v) == "number" then
    local x = v >= 0 and math.floor(v) or math.ceil(v)
    return math.tointeger(x) or x
  elseif t == "real" and type(v) == "number" then return v + 0.0 end
  return v
end

local function exec_assign(st)
  if st.params then F[st.name] = { params = st.params, body = st.body }; return end
  local v = coerce(st.name, ev(st.body, {}))
  local target = st.name
  if st.sub then target = st.name .. "_" .. sub_key(st.sub, {}) end
  V[target] = v
  name_sources(v, target)
  return v
end

-- 1行 -> 文 (ブロックの開始/終了も表す)
local STMT = { ["for"] = 1, ["while"] = 1, ["if"] = 1, ["else if"] = 1, ["else"] = 1, ["end if"] = 1, ["end for"] = 1,
               ["end while"] = 1, ["stop"] = 1, ["print"] = 1, ["read"] = 1, ["write"] = 1, ["integer"] = 1, ["real"] = 1,
               ["double"] = 1, ["complex"] = 1, ["logical"] = 1 }
local function parse_stmt(line)
  local code = trim((split_comment(line)))
  local quiet = code:match(";%s*$") ~= nil
  code = trim((code:gsub(";%s*$", "")))
  code = code:gsub(":=", "=")
  if code == "" then return nil end
  local toks = lex(code)
  if #toks == 0 then return nil end
  if toks[1].t == "text" and STMT[toks[1].v] then
    local kw = toks[1].v
    local rest = {}
    for i = 2, #toks do rest[#rest + 1] = toks[i] end
    local p = new_parser(rest)
    if kw == "for" then
      local var = p:expect("id").v
      p:expect("sym", "=")
      local lo = p:add()
      p:expect("text", "to")
      local hi = p:add()
      local step = p:eat("text", "step") and p:add() or nil
      return { k = "for", var = var, lo = lo, hi = hi, step = step }
    elseif kw == "while" then
      local c = p:logic(); p:eat("text", "do"); return { k = "while", cond = c }
    elseif kw == "if" or kw == "else if" then
      local c = p:logic(); p:expect("text", "then")
      return { k = (kw == "if") and "if" or "elseif", cond = c }
    elseif kw == "else" then return { k = "else" }
    elseif kw:match("^end ") then return { k = "end" }
    elseif kw == "print" then
      local args = {}
      if p:peek().t ~= "eof" then
        args[1] = p:expr()
        while p:eat("sym", ",") do args[#args + 1] = p:expr() end
      end
      if p:peek().t ~= "eof" then error("余分な入力: " .. tostring(p:peek().v)) end
      return { k = "print", args = args }
    elseif kw == "write" then
      local args = {}
      args[1] = p:expr()
      while p:eat("sym", ",") do args[#args + 1] = p:expr() end
      local fname = nil
      if p:eat("text", "to") then fname = p:expect("text").v end
      return { k = "write", args = args, file = fname }
    elseif kw == "read" then
      local targets = { p:post() }
      while p:eat("sym", ",") do targets[#targets + 1] = p:post() end
      local fname = nil
      if p:eat("text", "from") then fname = p:expect("text").v end
      return { k = "read", targets = targets, file = fname }
    elseif kw == "integer" or kw == "real" or kw == "double" or kw == "complex" or kw == "logical" then
      local names = {}
      for _, t in ipairs(rest) do if t.t == "id" then names[#names + 1] = t.v end end
      return { k = "decl", type = (kw == "double") and "real" or kw, names = names }
    else return { k = "nop" } end
  end
  local a = parse_assign(toks)
  if a then a.src = line; a.quiet = quiet; return a end
  local p = new_parser(toks)
  local tree = p:expr()
  if p:peek().t ~= "eof" then error("余分な入力: " .. tostring(p:peek().v)) end
  return { k = "expr", tree = tree, src = line, quiet = quiet }
end

local function build(stmts)
  local root = {}
  local stack = { { body = root } }
  for _, st in ipairs(stmts) do
    local top = stack[#stack]
    if st.k == "for" or st.k == "while" then
      st.body = {}; top.body[#top.body + 1] = st; stack[#stack + 1] = { body = st.body, node = st }
    elseif st.k == "if" then
      local node = { k = "if", branches = { { cond = st.cond, body = {} } } }
      top.body[#top.body + 1] = node
      stack[#stack + 1] = { body = node.branches[1].body, node = node }
    elseif st.k == "elseif" or st.k == "else" then
      local cur = table.remove(stack)
      if not cur.node or cur.node.k ~= "if" then error("対応する if がありません") end
      local br = { cond = st.cond, body = {} }
      cur.node.branches[#cur.node.branches + 1] = br
      stack[#stack + 1] = { body = br.body, node = cur.node }
    elseif st.k == "end" then
      if #stack < 2 then error("余分な end") end
      table.remove(stack)
    else
      top.body[#top.body + 1] = st
    end
  end
  if #stack ~= 1 then error("end が足りません (for / if / while が閉じていません)") end
  return root
end

local exec_body
local BREAK = { "exit" }              -- exit 文 (ループを抜ける) の目印
local CONT = { "continue" }          -- continue 文の目印
P.BREAK, P.CONT = BREAK, CONT

-- 入力の1語を、変数の型に合わせて数値にする
local function convert_token(name, tok)
  tok = tok:gsub("[dD]", "e")
  local x = tonumber(tok)
  if x == nil then error("数値として読めません: " .. tok) end
  local t = TYPES[name]
  if t == "integer" then return math.tointeger(x >= 0 and math.floor(x) or math.ceil(x)) or x end
  if t == "real" or tok:find("[%.eE]") then return x + 0.0 end
  return math.tointeger(x) or x
end

local function open_reader(fname)
  local r = IO.readers[fname]
  if r then return r end
  local f = io.open(fname, "rb")
  if not f then error("ファイルがありません: " .. fname) end
  local text = f:read("*a"); f:close()
  local lines = {}
  for ln in (text .. "\n"):gmatch("([^\r\n]*)\r?\n") do if ln:find("%S") then lines[#lines + 1] = ln end end
  r = { lines = lines, pos = 1 }
  IO.readers[fname] = r
  return r
end

local function do_read(st)
  local need = #st.targets
  local vals = {}
  local fname = st.file or unit_name(st.unit)
  if fname == nil then
    if #IO.stdin < need then error("標準入力のデータが足りません (input= を指定してください)") end
    for i = 1, need do vals[i] = table.remove(IO.stdin, 1) end
  else
    local r = open_reader(fname)
    while #vals < need do
      local ln = r.lines[r.pos]
      if not ln then error(fname .. " のデータが足りません") end
      r.pos = r.pos + 1
      for w in ln:gmatch("[^%s,]+") do vals[#vals + 1] = w end
    end
  end
  for i, tg in ipairs(st.targets) do
    if tg.k ~= "var" then error("read の対象は変数 (x, x_i, a_{i,j}) だけです") end
    local target = tg.name
    if tg.sub then target = tg.name .. "_" .. sub_key(tg.sub, {}) end
    V[target] = convert_token(tg.name, vals[i])
  end
end

-- ファイルに書く行: 数値は %.12g
local function plain(v)
  if isV(v) then v = v.v end
  if type(v) == "string" then return v end
  if isQ(v) then return string.format("%.12g", v.n / v.d) end
  if isS(v) then return skey(v) end
  if isM(v) then
    local rows = {}
    for i, r in ipairs(v.rows) do local c = {}; for j, x in ipairs(r) do c[j] = plain(x) end; rows[i] = "{" .. table.concat(c, ", ") .. "}" end
    return "{" .. table.concat(rows, ", ") .. "}"
  end
  if type(v) == "table" and v.__rule then return v.var .. "->" .. plain(v.val) end
  if type(v) == "boolean" then return v and "true" or "false" end
  if isC(v) then return "(" .. plain(v.re) .. "," .. plain(v.im) .. ")" end
  if isU(v) then return string.format("%.10g ± %.3g", v.v, U.sigma(v)) end
  if type(v) == "table" then
    local t = {}
    for i, x in ipairs(v) do t[i] = plain(x) end
    return "{" .. table.concat(t, ", ") .. "}"
  end
  if v ~= v then return "NaN" end
  if v == math.huge then return "Infinity" elseif v == -math.huge then return "-Infinity" end
  if v == math.floor(v) and math.abs(v) < 1e15 then return string.format("%d", v) end
  return string.format("%.12g", v)
end
P.plain = plain

local function exec_stmt(st)
  local k = st.k
  if k == "decl" then
    for _, nm in ipairs(st.names) do TYPES[nm] = st.type end
  elseif k == "open" then
    local f = tostring(ev(st.file_tree, {}))
    IO.units[st.unit] = f
    IO.readers[f] = nil
  elseif k == "close" then
    local f = IO.units[st.unit]
    if f then IO.readers[f] = nil end
  elseif k == "print" then
    local row = {}
    for i, a in ipairs(st.args) do row[i] = ev(a, {}) end
    IO.out[#IO.out + 1] = row
  elseif k == "read" then do_read(st)
  elseif k == "write" then
    local row = {}
    for i, a in ipairs(st.args) do row[i] = ev(a, {}) end
    local fname = st.file or unit_name(st.unit) or "fort.dat"
    if not IO.written[fname] then IO.written[fname] = {}; IO.order[#IO.order + 1] = fname end
    local cells = {}
    for i, x in ipairs(row) do cells[i] = plain(x) end
    table.insert(IO.written[fname], table.concat(cells, " "))
  elseif k == "assign" then
    local v = exec_assign(st)
    if IO.echo and not st.quiet and v ~= nil and not st.params then
      local label = st.src:match("^(.-)\\equiv") or st.src:match("^(.-)=") or st.name
      table.insert(IO.out, { echo = true, label = trim(label), value = v })
    end
  elseif k == "expr" then
    local v = ev(st.tree, {})
    if IO.echo and not st.quiet and v ~= nil then
      table.insert(IO.out, { echo = true, label = trim((split_comment(st.src))):gsub(";%s*$", ""), value = v })
    end
  elseif k == "for" then
    local lo, hi = val(ev(st.lo, {})), val(ev(st.hi, {}))
    local step = st.step and val(ev(st.step, {})) or 1
    if step == 0 then error("step が 0 です") end
    local i = lo
    while (step > 0 and i <= hi + 1e-12) or (step < 0 and i >= hi - 1e-12) do
      V[st.var] = i
      local okb, eb = pcall(exec_body, st.body)
      if not okb then if eb == BREAK then break elseif eb ~= CONT then error(eb, 0) end end
      i = i + step
    end
    V[st.var] = i
  elseif k == "break" then error(BREAK, 0)
  elseif k == "while" then
    local n = 0
    while ev(st.cond, {}) do
      local okb, eb = pcall(exec_body, st.body)
      if not okb then if eb == BREAK then break elseif eb ~= CONT then error(eb, 0) end end
      n = n + 1
      if n > 1e7 then error("while が終わりません") end
    end
  elseif k == "if" then
    for _, br in ipairs(st.branches) do
      if br.cond == nil or ev(br.cond, {}) then exec_body(br.body); break end
    end
  elseif P.pystmts and P.pystmts[k] then P.pystmts[k](st)
  end
end
exec_body = function(body)
  for _, st in ipairs(body) do
    local ok, e = pcall(exec_stmt, st)
    if not ok and type(e) == "table" then error(e, 0) end        -- break / continue / return は外へ
    if not ok then warn("`" .. trim(st.src or "?") .. "`: " .. tostring(e):gsub("^.-:%d+: ", "")) end
  end
end

-- 複数行の隠しコードを実行
function P.run_hidden(lines)
  local stmts = {}
  for _, ln in ipairs(lines) do
    local ok, st = pcall(parse_stmt, ln)
    if not ok then warn("`" .. trim(ln) .. "`: " .. tostring(st)); st = nil end
    if st then st.src = st.src or ln; stmts[#stmts + 1] = st end
  end
  local ok, tree = pcall(build, stmts)
  if not ok then warn(tostring(tree)); return end
  local ok2, e = pcall(exec_body, tree)
  if not ok2 then warn("実行エラー: " .. tostring(e)) end
end

-- 半コメント文: TeX の式の行と、入れ子の Python / Fortran / Mathematica / tlprogram を、書かれた順に実行する
function P.run_hidden_mixed(buf)
  local cur = {}
  local function flush() if #cur > 0 then P.run_hidden(cur); cur = {} end end
  for _, item in ipairs(buf) do
    if type(item) == "table" then
      flush()
      local hp = item.prog
      if hp.name ~= "data" then                          -- data 環境は、読んだ時点で実行済み (ここは半コメント文の文書用の記録だけ)
        local ok, res = pcall(P.run_program, hp.buf, hp.opts)
        if not ok then warn(hp.name .. ": " .. tostring(res)) end
      end
    else cur[#cur + 1] = item end
  end
  flush()
end

-- ブロック (for/if/while) の深さの変化。%@ 行を1行ずつ実行するときに使う
local function block_delta(line)
  local code = trim((split_comment(line)))
  local ok, toks = pcall(lex, code)
  if not ok or #toks == 0 or toks[1].t ~= "text" then return 0 end
  local kw = toks[1].v
  if kw == "for" or kw == "while" or kw == "if" then return 1 end
  if kw:match("^end ") then return -1 end
  return 0
end

----------------------------------------------------------------------
-- TeX 出力
----------------------------------------------------------------------
local function tex_number(v)
  if v ~= v then return "\\text{NaN}" end
  if v == math.huge then return "\\infty" elseif v == -math.huge then return "-\\infty" end
  if v == math.floor(v) and math.abs(v) < 1e15 then return string.format("%d", v) end
  local s = string.format("%.10g", v)
  if s:find("e") then
    local m, ex = s:match("^(.-)e([+-]?%d+)$")
    return m .. "\\times 10^{" .. tonumber(ex) .. "}"
  end
  return s
end

local function tex_meas(x, o)
  o = o or {}
  local v = val(x)
  local s = isU(x) and U.sigma(x) or nil
  local unit = o.unit and ("\\," .. o.unit) or ""
  local part = o.part or "all"
  if part == "r" then
    if not s or s == 0 or v == 0 then return "0\\,\\%" end
    local sg = o.sig or 2
    local N, q, e = sig_round(100 * s / math.abs(v), sg)
    return fixed(N, q, -q) .. "\\,\\%"
  end
  local vs, ss, f = format_parts(v, s, o.sig, o.digits or 4, o.sci)
  local ex = f and exp_tex(f) or ""
  if part == "u" then return (ss or "0") .. ex .. unit end
  if ss == nil or part == "v" then return vs .. ex .. unit end
  if f == nil then return vs .. " \\pm " .. ss .. unit end
  return "\\left(" .. vs .. " \\pm " .. ss .. "\\right)" .. ex .. unit
end
P.tex_meas = tex_meas

local TEXT_ESC = { ["\\"] = "\\textbackslash{}", ["~"] = "\\textasciitilde{}", ["^"] = "\\textasciicircum{}" }
local function esc_text(s)
  return (s:gsub("[\\&%%$#_{}~^]", function(c) return TEXT_ESC[c] or ("\\" .. c) end))
end

-- 文字式 S ・有理数 Q ・行列 M の TeX
local GREEK = {}
for w in ("alpha beta gamma delta epsilon zeta eta theta iota kappa lambda mu nu xi pi rho sigma tau upsilon phi chi psi omega Gamma Delta Theta Lambda Xi Pi Sigma Phi Psi Omega varepsilon varphi vartheta"):gmatch("%a+") do GREEK[w] = true end
local function sym_tex(name)
  if name == "\1I" then return "\\mathrm{i}" end
  local dec, inner = name:match("^(%a+)%{(.*)%}$")                 -- \bar{x} \vec{v} など
  if dec and P.DECOR[dec] then return "\\" .. dec .. "{" .. sym_tex(inner) .. "}" end
  local b, sub = name:match("^([^_]+)_(.+)$")
  if b then return sym_tex(b) .. "_{" .. sub:gsub("_", ",") .. "}" end
  if GREEK[name] then return "\\" .. name end
  if #name == 1 or name:match("^[\128-\255]+$") then return name end
  return "\\mathrm{" .. name .. "}"
end
local FNTEX = { sin = "\\sin", cos = "\\cos", tan = "\\tan", ln = "\\ln", log = "\\log", exp = "\\exp", arctan = "\\arctan", arcsin = "\\arcsin",
                arccos = "\\arccos", sinh = "\\sinh", cosh = "\\cosh", tanh = "\\tanh" }
local s_tex
local function q_tex(q, abs_only)
  local n, d = qparts(q)
  local s = (n < 0 and not abs_only) and "-" or ""
  return s .. "\\frac{" .. math.abs(n) .. "}{" .. d .. "}"
end
local function atom_tex(a, e)           -- e: 正の指数
  local at = ATOM[a]
  local base
  if not at then base = sym_tex(a)
  elseif at.kind == "fn" then
    if at.name == "sqrt" then
      local rt = "\\sqrt{" .. s_tex(at.arg) .. "}"
      if e == 1 then return rt end
      return rt .. "^{" .. (isQ(e) and q_tex(e) or tostring(e)) .. "}"
    end
    if at.name == "harm" or at.name == "harm2" then
      local h = (at.name == "harm") and "H" or "H^{(2)}"
      if e == 1 then return h .. "_{" .. s_tex(at.arg) .. "}" end
      return "\\left(" .. h .. "_{" .. s_tex(at.arg) .. "}\\right)^{" .. tostring(e) .. "}"
    end
    if at.name == "cbrt" then
      local rt = "\\sqrt[3]{" .. s_tex(at.arg) .. "}"
      if e == 1 then return rt end
      return rt .. "^{" .. (isQ(e) and q_tex(e) or tostring(e)) .. "}"
    end
    if at.name == "exp" then
      if isS(at.arg) then                                   -- exp(k ln q) は q^k と書く
        local lnkey, qv = nil, nil
        for _, term in pairs(at.arg.t) do
          for a, ex in pairs(term.m) do
            local al = ATOM[a]
            if al and al.kind == "fn" and al.name == "ln" and not isS(al.arg) and ex == 1 then lnkey = a; qv = al.arg end
          end
        end
        if lnkey then
          local rest, ok = {}, true
          for k, term in pairs(at.arg.t) do
            if term.m[lnkey] == 1 then
              local m = {}
              for a, ex in pairs(term.m) do if a ~= lnkey then m[a] = ex end end
              rest[mono_key(m)] = { c = term.c, m = m }
            else ok = false end
          end
          if ok then
            local qt = isQ(qv) and ("\\left(" .. q_tex(qv) .. "\\right)") or tex_number(qv)
            return qt .. "^{" .. s_tex(s_norm(rest)) .. "}"
          end
        end
      end
      local ex = s_tex(at.arg)
      return "e^{" .. ex .. "}"
    end
    base = (FNTEX[at.name] or ("\\mathrm{" .. at.name .. "}")) .. "\\left(" .. s_tex(at.arg) .. "\\right)"
    if e ~= 1 then
      local nm = FNTEX[at.name] or ("\\mathrm{" .. at.name .. "}")
      return nm .. "^{" .. (isQ(e) and q_tex(e) or tostring(e)) .. "}\\left(" .. s_tex(at.arg) .. "\\right)"
    end
    return base
  else base = "\\left(" .. s_tex(at.arg) .. "\\right)" end
  if e == 1 then return base end
  if isQ(e) and e.n == 1 and e.d == 2 then return "\\sqrt{" .. (at and s_tex(at.arg) or base) .. "}" end
  return base .. "^{" .. (isQ(e) and q_tex(e) or tostring(e)) .. "}"
end
local function deg_of(m) local d = 0; for _, e in pairs(m) do d = d + tofloat(e) end; return d end
s_tex = function(s)
  if not isS(s) then
    if isQ(s) then return q_tex(s) end
    return tex_number(s)
  end
  local list = {}
  for k, term in pairs(s.t) do list[#list + 1] = { k = k, c = term.c, m = term.m, deg = deg_of(term.m) } end
  table.sort(list, function(a, b) if a.deg ~= b.deg then return a.deg < b.deg end; return a.k < b.k end)
  local out = {}
  for idx, t in ipairs(list) do
    local neg = (tofloat(t.c) < 0)
    local c = neg and -t.c or t.c
    local num, den = {}, {}
    local cn, cd = nil, nil
    if exact(c) then cn, cd = qparts(c) end
    local names = {}
    for a in pairs(t.m) do names[#names + 1] = a end
    table.sort(names)
    for _, a in ipairs(names) do
      local e = t.m[a]
      if tofloat(e) < 0 then den[#den + 1] = atom_tex(a, -e) else num[#num + 1] = atom_tex(a, e) end
    end
    local numtex = table.concat(num, " ")
    local coef_txt = nil
    if cn then
      if cn ~= 1 or #num == 0 then coef_txt = tostring(cn) end
      if cd ~= 1 then den[#den + 1] = tostring(cd) end
    else coef_txt = tex_number(c) end
    if coef_txt then numtex = (numtex ~= "" and (coef_txt .. " " .. numtex) or coef_txt) end
    local body = numtex
    if #den > 0 then body = "\\frac{" .. (numtex ~= "" and numtex or "1") .. "}{" .. table.concat(den, " ") .. "}" end
    if idx == 1 then out[#out + 1] = (neg and "-" or "") .. body
    else out[#out + 1] = (neg and " - " or " + ") .. body end
  end
  return table.concat(out)
end
local function mat_tex(m)
  local rows = {}
  for i, r in ipairs(m.rows) do
    local cells = {}
    for j, c in ipairs(r) do cells[j] = P.tex_any(c) end
    rows[i] = table.concat(cells, " & ")
  end
  return "\\begin{pmatrix}" .. table.concat(rows, " \\\\ ") .. "\\end{pmatrix}"
end

local tex_any
tex_any = function(x, o)
  if isV(x) then x = x.v end
  if isS(x) then return s_tex(x) end
  if isQ(x) then return q_tex(x) end
  if isM(x) then return mat_tex(x) end
  if type(x) == "table" and x.__rule then return (x.lhs and sym_tex(x.lhs:gsub("%(.*$", "")) .. "(" .. (x.lhs:match("%((.*)%)") or "") .. ")" or sym_tex(x.var)) .. " \\to " .. tex_any(x.val, o) end
  if type(x) == "number" and not (o and (o.digits or o.unit or o.sci or o.sig)) then return tex_number(x) end
  if type(x) == "boolean" then return x and "\\text{true}" or "\\text{false}" end
  if type(x) == "string" then return "\\text{" .. esc_text(x) .. "}" end
  if P.hc_mod and P.hc_mod.is(x) then return P.hc_mod.tex(x) end
  if isC(x) then
    local re, im = tex_number(x.re), tex_number(math.abs(x.im))
    return re .. (x.im < 0 and " - " or " + ") .. im .. "\\,\\mathrm{i}"
  end
  if type(x) == "table" and not isU(x) then
    local t = {}
    for i, e in ipairs(x) do t[i] = tex_any(e, o) end
    if P.brackets then return "\\left[" .. table.concat(t, ",\\,") .. "\\right]" end
    return "\\left\\{" .. table.concat(t, ",\\,") .. "\\right\\}"
  end
  return tex_meas(x, o)
end

local function label_tex(label)
  if not label then return "\\cdot" end
  local b, sub = label:match("^([^_]+)_(.+)$")
  if b then
    local bt = (#b == 1) and b or ("\\mathrm{" .. b .. "}")
    return bt .. "_{" .. sub:gsub("_", ",") .. "}"
  end
  return (#label == 1) and label or ("\\mathrm{" .. label .. "}")
end

----------------------------------------------------------------------
-- 式 (TeX ソース) の評価・名前の値・オプション
----------------------------------------------------------------------
local function eval_src(src)
  local toks = lex(src)
  local a = parse_assign(toks)
  if a then
    local v = exec_assign(a)
    return v, a
  end
  local p = new_parser(toks)
  local tree = p:expr()
  if p:peek().t ~= "eof" then error("余分な入力: " .. tostring(p:peek().v)) end
  return ev(tree, {}), nil
end

P.eval_src, P.tex_number = eval_src, tex_number
local function parse_opts(s)
  local o = {}
  if not s or s == "" then return o end
  local parts, d, cur = {}, 0, {}
  for c in s:gmatch(".") do
    if c == "{" then d = d + 1 elseif c == "}" then d = d - 1 end
    if c == "," and d == 0 then parts[#parts + 1] = table.concat(cur); cur = {} else cur[#cur + 1] = c end
  end
  parts[#parts + 1] = table.concat(cur)
  for _, part in ipairs(parts) do
    local k, v = part:match("^%s*([%w_]+)%s*=%s*(.-)%s*$")
    if k then
      if v:sub(1, 1) == "{" and v:sub(-1) == "}" then o[k] = v:sub(2, -2) else o[k] = tonumber(v) or v end
    elseif trim(part) ~= "" then o[trim(part)] = true end
  end
  return o
end

-- 最上位 (括弧の外) の '=' で分割
local function split_all_eq(s)
  local out, cur, d = {}, {}, 0
  for i = 1, #s do
    local c = s:sub(i, i)
    if c == "{" or c == "(" or c == "[" then d = d + 1 elseif c == "}" or c == ")" or c == "]" then d = d - 1 end
    local prev, nxt = s:sub(i - 1, i - 1), s:sub(i + 1, i + 1)
    if c == "=" and d == 0 and not prev:match("[<>!=:]") and nxt ~= "=" then
      out[#out + 1] = table.concat(cur); cur = {}
    else cur[#cur + 1] = c end
  end
  out[#out + 1] = table.concat(cur)
  return out
end

local function split_top(s, sep)
  local out, cur, d = {}, {}, 0
  for i = 1, #s do
    local c = s:sub(i, i)
    if c == "{" then d = d + 1 elseif c == "}" then d = d - 1 end
    if c == sep and d == 0 then out[#out + 1] = table.concat(cur); cur = {} else cur[#cur + 1] = c end
  end
  out[#out + 1] = table.concat(cur)
  return out
end

-- TeX の変数名 (f, T_1, \mathrm{rbar} ...) に対応する定義済みの数値 (なければ nil)
local function name_value(name)
  local ok, toks = pcall(lex, name)
  if not ok or #toks == 0 or toks[1].t ~= "id" then return nil end
  local p = new_parser(toks)
  local ok2, node = pcall(function() return p:primary() end)
  if not ok2 or node.k ~= "var" or p:peek().t ~= "eof" then return nil end
  local nm = node.name
  if node.sub then
    local ok3, key = pcall(sub_key, node.sub, {})
    if not ok3 then return nil end
    nm = node.name .. "_" .. key
  end
  local v = V[nm]
  if (nm == "pi" or nm == "e" or nm == "tau" or nm == "infty") and (v == math.pi or v == math.exp(1) or v == 2 * math.pi or v == math.huge) then return nil end
  if type(v) == "number" or isU(v) then return v end
  return nil
end

-- 定義済みの名前 → 値の TeX (decimals(名前, 桁数) で小数点以下の桁数が登録されていれば、その桁数で固定表示)
P.DP = {}
function P.dp_of(name)
  local ok, toks = pcall(lex, name)
  if ok and #toks > 0 and toks[1].t == "id" then
    local p = new_parser(toks)
    local ok2, node = pcall(function() return p:primary() end)
    if ok2 and node.k == "var" then return P.DP[node.name] end
  end
  return nil
end
function P.show_named(name, got)
  local dp = P.dp_of(name)
  if type(dp) == "number" and (type(got) == "number" or isU(got)) then
    local function f(x) return string.format("%." .. math.floor(dp) .. "f", x) end
    if isU(got) then return f(val(got)) .. " \\pm " .. f(err(got)) end
    return f(got)
  end
  return tex_any(got)
end

-- 数式 (インライン) の中の「= f」 / 「\approx f」 (f は定義済みの名前、後ろに単位があってもよい) を値に置き換える
function P.inline_math(s)
  if s:find("\\pm", 1, true) then return s end
  local best, bl = nil, 0
  for _, sep in ipairs({ "=", "\\approx" }) do
    local init = 1
    while true do
      local a, b = s:find(sep, init, true)
      if not a then break end
      local prev, nxt = s:sub(a - 1, a - 1), s:sub(b + 1, b + 1)
      if not (sep == "=" and (prev:match("[<>!:=\\]") or nxt == "=")) then
        if b > bl then best, bl = { a = a, b = b }, b end
      end
      init = b + 1
    end
  end
  if not best then return s end
  local head, rhs = s:sub(1, best.b), s:sub(best.b + 1)
  local us = rhs:find("%s*\\[,; ]?%s*\\mathrm%b{}%s*$") or rhs:find("%s*\\text%b{}%s*$")
  local core, u
  if us then core, u = trim(rhs:sub(1, us - 1)), trim(rhs:sub(us)) else core, u = trim(rhs), "" end
  if core == "" or not P.PLAIN_NAME(core) then return s end
  local got = name_value(core)
  if got == nil then return s end
  return head .. " " .. P.show_named(core, got) .. (u ~= "" and (" " .. u) or "")
end

function P.inline_eq(code)
  if not code:find("$", 1, true) then return code end
  local out, pos = {}, 1
  while true do
    local a = code:find("$", pos, true)
    if not a or (a > 1 and code:sub(a - 1, a - 1) == "\\") then
      if a then out[#out + 1] = code:sub(pos, a); pos = a + 1; goto cont end
      break
    end
    if code:sub(a + 1, a + 1) == "$" then out[#out + 1] = code:sub(pos, a + 1); pos = a + 2
    else
      local b = code:find("$", a + 1, true)
      if not b then break end
      out[#out + 1] = code:sub(pos, a)
      out[#out + 1] = P.inline_math(code:sub(a + 1, b - 1))
      out[#out + 1] = "$"
      pos = b + 1
    end
    ::cont::
  end
  out[#out + 1] = code:sub(pos)
  return table.concat(out)
end

-- 式のソースに含まれる定義済みの変数を数値に置き換えた TeX
local function subst_values(src)
  src = P.expand_user_macros(src)
  local toks = lex(src)
  local out, pos, i = {}, 1, 1
  while i <= #toks do
    local t = toks[i]
    if t.t == "id" then
      local name, last_e = t.v, t.e
      local nm = name
      local sm = src:match("^_(%b{})", t.e + 1)
      local sm1 = (not sm) and src:match("^_([%w])", t.e + 1)
      local consumed_to = i
      if sm then nm = name .. "_" .. sm:sub(2, -2):gsub(",", "_"):gsub("%s", ""); last_e = t.e + 1 + #sm
      elseif sm1 then nm = name .. "_" .. sm1; last_e = t.e + 2 end
      local v = nil
      local ok, r = pcall(function()
        local raw = V[nm]
        if (nm == "pi" or nm == "e" or nm == "tau" or nm == "infty") and (raw == math.pi or raw == math.exp(1) or raw == 2 * math.pi or raw == math.huge) then return nil end
        if type(raw) == "number" or isU(raw) then return raw end
      end)
      if ok then v = r end
      if v ~= nil then
        out[#out + 1] = src:sub(pos, t.s - 1)
        local prev = table.concat(out):gsub("%s+$", ""):gsub("\\[,;: ]$", "")
        local txt = (function()
          local vs, _, f = format_parts(val(v), isU(v) and U.sigma(v) or nil, nil, 4, nil)
          local s2 = vs .. (f and exp_tex(f) or "")
          if vs:sub(1, 1) == "-" or f then s2 = "\\left(" .. s2 .. "\\right)" end
          return s2
        end)()
        if prev:match("[%d%.]$") or prev:match("\\right%)$") then out[#out + 1] = " \\cdot " end
        out[#out + 1] = txt
        pos = last_e + 1
        -- 添字で消費したトークンを飛ばす
        while i < #toks and toks[i + 1].s <= last_e do i = i + 1 end
      end
    end
    i = i + 1
  end
  out[#out + 1] = src:sub(pos)
  return table.concat(out)
end

----------------------------------------------------------------------
-- \tlcalc / \tlprop
----------------------------------------------------------------------
local function calc(body, optstr)
  local o = parse_opts(optstr)
  local raw = trim((split_comment(body))):gsub(":=", "=")
  local eqs = split_all_eq(raw)
  local lhs, rhs
  if #eqs >= 2 then lhs, rhs = trim(eqs[1]), trim(eqs[#eqs]) else rhs = raw end
  local value
  if lhs then value = eval_src(raw) ; local a = parse_assign(lex(raw)); if a and not a.params then value = V[a.sub and (a.name .. "_" .. sub_key(a.sub, {})) or a.name] end
  else value = eval_src(rhs) end
  local sub = subst_values(rhs)
  local res = tex_any(value, { sig = o.sig, unit = o.unit, digits = o.digits })
  local lines = {}
  lines[#lines + 1] = (lhs and (lhs .. " &= ") or "") .. rhs
  if sub:gsub("%s", "") ~= rhs:gsub("%s", "") then lines[#lines + 1] = "&= " .. sub end
  lines[#lines + 1] = "&= " .. res
  local txt = "\\begin{align*} " .. table.concat(lines, " \\\\ ") .. " \\end{align*}"
  if o.budget and isU(value) and P.mode == "correlated" then
    local rows, tot = {}, U.sigma(value) ^ 2
    if tot > 0 then
      for k, g in pairs(value.d) do rows[#rows + 1] = { SRC[k].label, SRC[k].v, SRC[k].s, (g * SRC[k].s) ^ 2 / tot * 100 } end
      table.sort(rows, function(a, b) return a[4] > b[4] end)
      local trs, rest = {}, 0
      for idx, r in ipairs(rows) do
        if r[4] < 0.1 and idx > 1 then rest = rest + r[4]
        else
          local vs, ss, f = format_parts(r[2], r[3])
          local num = f and ("\\left(" .. vs .. " \\pm " .. ss .. "\\right)\\times 10^{" .. f .. "}") or (vs .. " \\pm " .. ss)
          trs[#trs + 1] = "$" .. label_tex(r[1]) .. "$ & $" .. num .. "$ & $" .. string.format("%.1f", r[4]) .. "\\,\\%$"
        end
      end
      if rest >= 0.05 then trs[#trs + 1] = "その他 & & $" .. string.format("%.1f", rest) .. "\\,\\%$" end
      txt = txt .. " \\begin{center}\\begin{tabular}{lcr}\\hline 量 & 測定値 & 不確かさへの寄与\\\\\\hline "
        .. table.concat(trs, " \\\\ ") .. " \\\\\\hline \\end{tabular}\\end{center}"
    end
  end
  return txt
end

-- 不確かさの伝播: 各測定値への数値微分 (複素ステップではなく、U の偏微分を使う)
local function prop(body, optstr)
  local o = parse_opts(optstr)
  local raw = trim((split_comment(body)))
  local eqs = split_all_eq(raw)
  local name, src = "f", raw
  if #eqs >= 2 then name, src = trim(eqs[1]), trim(eqs[#eqs]) end
  local value = eval_src(src)
  if not isU(value) then error("\\tlprop は不確かさのある値の式に使います") end
  if P.mode ~= "correlated" then error("\\tlprop は uncmode が correlated のときに使えます") end
  local F_ = label_tex(name)
  local terms_sym, terms_num, total = {}, {}, 0
  local rows = {}
  for k, g in pairs(value.d) do rows[#rows + 1] = { k = k, g = g } end
  table.sort(rows, function(a, b) return (SRC[a.k].label or "") < (SRC[b.k].label or "") end)
  for _, r in ipairs(rows) do
    local s_ = SRC[r.k]
    local t = r.g * s_.s
    total = total + t * t
    terms_sym[#terms_sym + 1] = "\\left(\\frac{\\partial " .. F_ .. "}{\\partial " .. label_tex(s_.label) .. "}\\,\\sigma_{" .. label_tex(s_.label) .. "}\\right)^2"
    local ts, _, f = format_parts(math.abs(t), nil, nil, 3)
    terms_num[#terms_num + 1] = "\\left(" .. ts .. (f and exp_tex(f) or "") .. "\\right)^2"
  end
  local ss, _, fs = format_parts(math.sqrt(total), nil, nil, 2)
  local res = ss .. (fs and exp_tex(fs) or "") .. (o.unit and ("\\," .. o.unit) or "")
  local lines = {
    "\\sigma_{" .. F_ .. "} &= \\sqrt{\\sum_i\\left(\\frac{\\partial " .. F_ .. "}{\\partial x_i}\\,\\sigma_{x_i}\\right)^2}",
    "&= \\sqrt{" .. table.concat(terms_sym, " + ") .. "}",
    "&= \\sqrt{" .. table.concat(terms_num, " + ") .. "}",
    "&= " .. res }
  return "\\begin{align*} " .. table.concat(lines, " \\\\ ") .. " \\end{align*}"
end

----------------------------------------------------------------------
-- 行の前処理 (process_input_buffer から呼ばれる)
----------------------------------------------------------------------
local PLAIN_NAME = function(s)
  s = trim(s)
  if s == "" then return false end
  local ok, toks = pcall(lex, s)
  return ok and is_name(toks)
end

P.PLAIN_NAME = PLAIN_NAME
local function strip_unit(rhs)
  rhs = rhs:gsub("[%s]*\\[,;: ]%s*\\mathrm%b{}%s*$", ""):gsub("[%s]*\\quad%s*\\mathrm%b{}%s*$", "")
  rhs = rhs:gsub("%s*\\mathrm%b{}%s*$", ""):gsub("%s*\\text%b{}%s*$", "")
  return rhs
end

-- 数式環境の1行 (\\ で区切られた複数の行を含みうる)
local function auto_row(row)
  if row:find("%%") then return row end
  local extras = row:match("((%s*\\nonumber)*(%s*\\label%b{})*)%s*$") or ""
  local tail = row:match("(%s*)$")
  local main = row:sub(1, #row - #tail)
  -- \nonumber / \label を取り除く
  local ex = ""
  while true do
    local m1 = main:match("(%s*\\nonumber)$") or main:match("(%s*\\notag)$") or main:match("(%s*\\label%b{})$")
    if not m1 then break end
    ex = m1 .. ex
    main = main:sub(1, #main - #m1)
  end
  local s = trim(main)
  if s == "" then return row end
  if s:sub(-1) == "=" then                                    -- 「式 =」: 左辺を計算して結果を書き込む
    local segs = split_all_eq(s:sub(1, -2))
    local last = trim((segs[#segs]:gsub("&", " ")))
    if last == "" then return row end
    local ok, val_ = pcall(function()
      local first = (#segs >= 2) and trim((segs[1]:gsub("&", " "))) or nil
      if first and PLAIN_NAME(first) then
        local v = eval_src(first .. " = " .. last)
        local a = parse_assign(lex(first .. " = " .. last))
        return V[a.sub and (a.name .. "_" .. sub_key(a.sub, {})) or a.name]
      end
      return (eval_src(last))
    end)
    if not ok then
      if not tostring(val_):find("未定義の変数", 1, true) and not s:find("=%s*$") then warn("自動計算できません: `" .. s:sub(-60) .. "` (" .. tostring(val_) .. ")") end
      return row
    end
    if val_ == nil or type(val_) == "boolean" or type(val_) == "string" or (type(val_) == "table" and not isU(val_)) then return row end
    local res = tex_any(val_)
    return main:gsub("%s+$", "") .. " " .. res .. ex .. tail
  end
  local segs_all = split_all_eq(s)
  if #segs_all >= 2 and not s:find("\\pm") then                 -- 「= f」: 右辺が定義済みの名前だけなら値に置き換える
    local lastraw = trim((segs_all[#segs_all]:gsub("&", " ")))
    local us = lastraw:find("%s*\\[,; ]?%s*\\mathrm%b{}%s*$") or lastraw:find("%s*\\text%b{}%s*$")
    local last, unit = lastraw, ""
    if us then last, unit = trim(lastraw:sub(1, us - 1)), " " .. trim(lastraw:sub(us)) end
    if last ~= "" and PLAIN_NAME(last) then
      local got = name_value(last)
      if got ~= nil then
        local pos = #main - #segs_all[#segs_all]
        return main:sub(1, pos):gsub("%s+$", "") .. " " .. P.show_named(last, got) .. unit .. ex .. tail
      end
    end
  end
  if s:find("\\pm") then                                        -- 測定値の定義 (表示はそのまま)
    for _, piece in ipairs(split_top(s, ",")) do
      for sub in (piece .. "\\quad"):gmatch("(.-)\\q?quad") do
        local segs = split_all_eq(sub)
        if #segs == 2 and segs[2]:find("\\pm") then
          local name = trim((segs[1]:gsub("&", " ")))
          local rhs = trim(strip_unit(segs[2]))
          if PLAIN_NAME(name) then
            local ok, e = pcall(eval_src, name .. " = " .. rhs)
            -- 文字 (γ など) を含む式 (解の公式の λ = -γ ± ... など) は、測定値ではなく、ただの数式。未定義の変数が理由なら、警告しない
            if not ok and not tostring(e):find("未定義の変数", 1, true) then warn("測定値として登録できません: `" .. trim(sub) .. "` (" .. tostring(e) .. ")") end
          end
        end
      end
    end
  end
  return row
end

local function auto_math_line(line)
  local parts, i, out = {}, 1, {}
  -- 行を \\ で分けて、それぞれを処理
  local pos = 1
  while true do
    local a, b = line:find("\\\\", pos, true)
    if not a then out[#out + 1] = auto_row(line:sub(pos)); break end
    out[#out + 1] = auto_row(line:sub(pos, a - 1)) .. "\\\\"
    pos = b + 1
  end
  return table.concat(out)
end

local function make_inline(cmd, optstr, body)
  local o = parse_opts(optstr)
  body = trim((split_comment(body)))
  if cmd == "tlcalc" then return calc(body, optstr) end
  if cmd == "tlprop" then return prop(body, optstr) end
  if cmd == "tlfile" then return P.show_file(body) end
  if cmd == "tlplot" then return P.plot_functions(optstr, body) end
  if cmd == "tlplotdata" then return P.plot_data(optstr, body) end
  if cmd == "ps" then                                        -- \ps{式}: 符号つき。負なら「- 絶対値」、正なら「+ 値」 (「+ -1.2」でなく「- 1.2」と書くため)
    local v = eval_src(body)
    if v == nil then error("\\ps{...} には値を返す式を書いてください") end
    local neg = tofloat(val(v)) < 0
    local sign = neg and "\\ensuremath{\\mathbin{-}}" or "\\ensuremath{\\mathbin{+}}"
    return sign .. make_inline("pt", optstr, "\\mathrm{abs}(" .. body .. ")")
  end
  if cmd == "tlprint" then                                   -- 値を1行に並べて表示 (print 文)
    local items = {}
    for _, it in ipairs(split_top(body, ",")) do
      it = trim(it)
      local txt = it:match("^\\text(%b{})$")
      if txt then items[#items + 1] = txt:sub(2, -2)
      elseif it ~= "" then items[#items + 1] = "$" .. tex_any((eval_src(it)), { sig = o.sig, unit = o.unit, digits = o.digits }) .. "$" end
    end
    return "\\par\\noindent " .. table.concat(items, "\\quad ") .. "\\par"
  end
  if cmd == "tlshow" then                                  -- 式 = 値 を別行立てで表示 (代入なら 左辺 = 値)
    local oo = { sig = o.sig, unit = o.unit, digits = o.digits }
    local v, a = eval_src(body)
    if a and a.params then return "" end                   -- 関数定義は表示しない
    local shown = body
    if a then
      local segs = split_all_eq(body)
      shown = trim(segs[1])
    end
    return "\\[ " .. shown .. " = " .. tex_any(v, oo) .. " \\]"
  end
  local v = eval_src(body)
  if v == nil then error("\\" .. cmd .. "{...} には値を返す式を書いてください") end
  local part = ({ pt = "all", tl = "all", tlv = "v", tlu = "u", tlr = "r" })[cmd]
  if o.dp == nil and not (o.sig or o.digits or o.sci) and P.PLAIN_NAME(body) then o.dp = P.dp_of(body) end
  if type(o.dp) == "number" and (type(v) == "number" or isU(v) or isQ(v)) and part ~= "r" then       -- dp=小数点以下の桁数 (固定)
    local function fx_(x) return string.format("%." .. math.floor(o.dp) .. "f", x) end
    local xv = tofloat(val(v))
    local s
    if part == "u" then s = fx_(isU(v) and err(v) or 0)
    elseif part == "v" or not isU(v) then s = fx_(xv)
    else s = fx_(xv) .. " \\pm " .. fx_(err(v)) end
    if o.unit then s = s .. "\\,{" .. tostring(o.unit) .. "}" end
    return "\\ensuremath{" .. s .. "}"
  end
  local oo = { sig = o.sig, unit = o.unit, digits = o.digits, sci = o.sci and true or nil, part = part }
  if type(v) == "number" and part == "all" and not (o.sig or o.unit or o.digits or o.sci) then
    return "\\ensuremath{" .. tex_number(v) .. "}"
  end
  return "\\ensuremath{" .. tex_meas(v, oo) .. "}"
end

-- \pt{式}: \tl と同じ。半コメント文で定義した名前や、それに R などの値を掛けた式の値を、その場に書く (例: \pt{2 \cdot R_{0}})
local INLINE = { pt = 1, ps = 1, tl = 1, tlv = 1, tlu = 1, tlr = 1, tlcalc = 1, tlprop = 1, tlshow = 1, tlprint = 1, tlfile = 1, tlplot = 1, tlplotdata = 1 }

local expand_inline
function P.expand_inline(code) return expand_inline(code) end
expand_inline = function(code)
  local out, pos = {}, 1
  while true do
    local a, b, name = code:find("\\(%a+)", pos)
    while a and not INLINE[name] do a, b, name = code:find("\\(%a+)", b + 1) end
    if not a then break end
    if not INLINE[name] then
      out[#out + 1] = code:sub(pos, b); pos = b + 1
    else
      local k = b + 1
      local optstr = nil
      if code:sub(k, k) == "[" then
        local close, depth = nil, 0                       -- {} の中の ] は閉じ括弧とみなさない
        for q = k + 1, #code do
          local ch = code:sub(q, q)
          if ch == "{" then depth = depth + 1
          elseif ch == "}" then depth = depth - 1
          elseif ch == "]" and depth <= 0 then close = q; break end
        end
        if close then optstr = code:sub(k + 1, close - 1); k = close + 1 end
      end
      while code:sub(k, k) == " " do k = k + 1 end
      if code:sub(k, k) ~= "{" then
        out[#out + 1] = code:sub(pos, b); pos = b + 1
      else
        local close = match_brace(code, k)
        if not close then out[#out + 1] = code:sub(pos, b); pos = b + 1
        else
          out[#out + 1] = code:sub(pos, a - 1)
          local ok, res = pcall(make_inline, name, optstr, code:sub(k + 1, close - 1))
          if ok then out[#out + 1] = res
          else
            warn("\\" .. name .. "{" .. code:sub(k + 1, close - 1) .. "}: " .. tostring(res))
            out[#out + 1] = "\\textbf{[ProTeX: " .. tostring(res):gsub("[\\{}%%#&_^~$]", " ") .. "]}"
          end
          pos = close + 1
        end
      end
    end
  end
  out[#out + 1] = code:sub(pos)
  return table.concat(out)
end

----------------------------------------------------------------------
-- プログラム環境 \begin{tlprogram}[input={3 5}, show=out|code|both] ... \end{tlprogram}
-- (Fortran の演習のような、print / read / write / do / if を使う手続き型のプログラム)
----------------------------------------------------------------------
local function flush_files()
  for _, fname in ipairs(IO.order) do
    local f = io.open(fname, "wb")
    if f then f:write(table.concat(IO.written[fname], "\n"), "\n"); f:close()
    else warn("ファイルに書けません: " .. fname) end
  end
end

local function out_rows(rows)
  local t = {}
  for _, row in ipairs(rows) do
    if row.fig then t[#t + 1] = row.fig
    elseif row.raw then t[#t + 1] = row.raw
    elseif row.echo then t[#t + 1] = "\\ensuremath{" .. row.label .. " = " .. tex_any(row.value) .. "}"
    else
      local cells = {}
      for i, v in ipairs(row) do cells[i] = tex_any(v) end
      t[#t + 1] = (#cells == 0) and "\\ " or ("\\ensuremath{" .. table.concat(cells, "\\;\\;") .. "}")
    end
  end
  return table.concat(t, "\\par ")
end

local function file_block(fname, lines)
  local t = { "\\texttt{" .. esc_text(fname) .. "}:" }
  for _, ln in ipairs(lines) do t[#t + 1] = "\\texttt{" .. esc_text(ln):gsub(" ", "\\ ") .. "}" end
  return table.concat(t, "\\par ")
end

function P.mathpl() if not P.mpl_mod then P.mpl_mod = assert(load(P.mathpl_src, "protex_mathpl"))() end return P.mpl_mod end
function P.calc() if not P.calc_mod then P.calc_mod = assert(load(P.calc_src, "protex_calc"))() end return P.calc_mod end
function P.hyper() if not P.hc_mod then P.hc_mod = assert(load(P.hyper_src, "protex_hyper"))() end return P.hc_mod end
function P.run_program(lines, o)
  if o.lang == "java" or o.lang == "js" then return P.jsjava_run(lines, o, o.lang) end
  if o.lang == "matlab" or o.lang == "julia" or o.lang == "r" then return P.sci_run(lines, o, o.lang) end
  if o.lang == "c" or o.lang == "cpp" then                -- C / C++ (protex_c.lua: ビルド時に末尾へ埋め込まれる。C++ は、使うときだけ変換器を読み込む)
    if not P.run_c then error("C の環境は protexc.sty を読み込んでください") end
    o.cpp = (o.lang == "cpp") or nil
    return P.run_c(lines, o)
  end
  P.brackets = false
  IO.out, IO.readers, IO.written, IO.order, IO.units = {}, {}, {}, {}, {}
  IO.stdin = {}
  local inp = o.input
  if inp ~= nil then for w in tostring(inp):gmatch("[^%s,]+") do IO.stdin[#IO.stdin + 1] = w end end
  for k in pairs(TYPES) do TYPES[k] = nil end
  if o.lang == "fortran" then                                  -- TeX の論理記号 (\land \lor \neg ...) を .and. .or. .not. に直す (Fortran だけ)
    local w = (o.lang == "python") and { " and ", " or ", " not " } or { " .and. ", " .or. ", " .not. " }
    local nl = {}
    for i, ln in ipairs(lines) do
      nl[i] = not ln:find("\\", 1, true) and ln or ln:gsub("\\(%a+)", function(c)
        if c == "land" then return w[1] elseif c == "lor" then return w[2] elseif c == "neg" or c == "lnot" then return w[3] end
      end)
    end
    lines = nl
  end
  local old_sym, old_exact, old_mpl = P.sym, P.exact, P.mpl
  P.mpl = o.mpl and true or nil

  P.sym = o.sym and true or false                      -- sym: 未定義の文字を記号として扱い、整数の割り算を分数にする
  P.exact = P.sym
  IO.echo = o.echo and true or false                   -- echo: 式の値を表示 (Mathematica のセルのように)
  if o.lang == "python" then
    P.brackets = true
    -- Python 環境は自分の変数の世界を持つ (他の環境の x などと混ざらない)。python ブロック同士では引き継ぐ
    local saved = {}
    for k, v in pairs(V) do saved[k] = v end
    P.texvars = saved                                   -- tlval('名前') で TeX 側の変数を読めるように
    if not P.pystate then
      P.pystate = {}
      for _, k in ipairs({ "pi", "e", "tau", "infty", IMAG }) do P.pystate[k] = saved[k] end
    end
    for k in pairs(V) do V[k] = nil end
    for k, v in pairs(P.pystate) do V[k] = v end
    local plines = o.pl and P.pl_prepare(lines, V) or lines
    do                                                         -- fitalign 環境 と「名前 \equiv fit」を、Python の呼び出しに直す
      local need = false
      for _, ln in ipairs(plines) do if ln:find("fitalign", 1, true) or ln:find("\\equiv", 1, true) then need = true; break end end
      if need then
        local np, i = {}, 1
        local function q(s) return '"' .. s:gsub('[\\"]', '\\%0') .. '"' end
        while i <= #plines do
          local ln = plines[i]
          local s = trim(ln)
          local opt = s:match("^\\begin%s*{fitalign}%s*(.*)$")
          local nm, rhs = s:match("^(.-)%s*\\equiv%s*(fit.-)%s*$")
          if opt then
            local body = { opt }
            while i < #plines and not trim(plines[i]):match("^\\end%s*{fitalign}") do i = i + 1; if i <= #plines and not trim(plines[i]):match("^\\end") then body[#body + 1] = plines[i] end end
            np[#np + 1] = "fitalign(" .. q(table.concat(body, " ")) .. ")"
          elseif nm and nm ~= "" and (rhs == "fit" or rhs:match("^fit%(%s*[%w_]+%s*%)$")) then
            local fo = rhs:match("^fit%(%s*([%w_]+)%s*%)$")
            np[#np + 1] = "fitname(" .. q(nm) .. (fo and (", " .. fo) or "") .. ")"
          else np[#np + 1] = ln end
          i = i + 1
        end
        plines = np
      end
    end
    do                                                         -- TeX の微積分 (\int \lim \frac{d}{dx} ...): 該当する行だけ書き換える
      local need = false
      for _, ln in ipairs(plines) do if ln:find("\\", 1, true) and P.calc_needed(ln) then need = true; break end end
      if need then
        local cp = {}
        for i, ln in ipairs(plines) do cp[i] = (ln:find("\\", 1, true) and P.calc_needed(ln)) and P.calc().rewrite(ln, "python") or ln end
        plines = cp
      end
    end
    P.pyplus = o.pl and true or nil
    local okp, ep = pcall(P.python_run, plines)
    P.pyplus = nil
    if not okp then warn("python: " .. tostring(ep)) end
    P.pyon = false
    local newstate = {}
    for k, v in pairs(V) do newstate[k] = v end
    P.pystate = newstate
    for k in pairs(V) do V[k] = nil end
    for k, v in pairs(saved) do V[k] = v end
  elseif o.lang == "fortran" then
    P.fint = true
    local stmts = P.fortran_statements(lines)
    local okb, tree = pcall(build, stmts)
    if not okb then warn(tostring(tree)) else
      local ok2, e2 = pcall(exec_body, tree)
      if not ok2 and e2 ~= BREAK then warn("実行エラー: " .. tostring(e2)) end
    end
    P.fint = false
  else
    P.run_hidden(lines)
  end
  P.sym, P.exact, IO.echo, P.mpl = old_sym, old_exact, false, old_mpl
  flush_files()
  local brackets_used = P.brackets
  P.brackets = false
  P.runs = (P.runs or 0) + 1
  if o.log then                                   -- log オプション: 実行結果を <ジョブ名>.protexout にも書く (照合用)
    local f = io.open((tex and tex.jobname or "protex") .. ".protexout", P.runs == 1 and "wb" or "ab")
    if f then
      for _, row in ipairs(IO.out) do
        local c = {}
        for i, v in ipairs(row) do c[i] = P.plain(v) end
        f:write("protex out ", P.runs, ": ", table.concat(c, " "), "\n")
      end
      f:close()
    end
  end
  local show = o.show or ((o.lang == "fortran" or o.lang == "python") and "both" or "out")
  local parts = {}
  P.brackets = brackets_used
  if (show == "code" or show == "both") and (o.lang == "fortran" or o.lang == "python") then
    local code = {}
    for _, ln in ipairs(lines) do
      code[#code + 1] = "\\texttt{" .. (esc_text(ln:gsub("\t", "    ")):gsub(" ", "\\ ")) .. "}"
    end
    parts[#parts + 1] = "\\begin{tlcode}" .. table.concat(code, "\\par ") .. "\\end{tlcode}"
  elseif show == "code" or show == "both" then
    local code, depth = {}, 0
    for _, ln in ipairs(lines) do
      local src = trim((split_comment(ln)))
      if src ~= "" then
        local d = block_delta(src)
        local kw = src:match("^\\text%s*{%s*([%a ]-)%s*}")
        src = src:gsub("\\text(%b{})", function(g)       -- \text{} の中の ^ _ は文字として出す
          local inner = g:sub(2, -2):gsub("%^", "\\^{}"):gsub("_", "\\_")
          return "\\text{" .. inner .. "}"
        end)
        if kw == "else" or kw == "else if" then depth = depth - 1 end
        if d < 0 then depth = depth + d end
        code[#code + 1] = "\\ensuremath{" .. string.rep("\\quad ", math.max(depth, 0)) .. src .. "}"
        if d > 0 then depth = depth + d end
        if kw == "else" or kw == "else if" then depth = depth + 1 end
      end
    end
    parts[#parts + 1] = "\\begin{tlcode}" .. table.concat(code, "\\par ") .. "\\end{tlcode}"
  end
  if show == "out" or show == "both" then
    local body = { out_rows(IO.out) }
    for _, fname in ipairs(IO.order) do body[#body + 1] = file_block(fname, IO.written[fname]) end
    local s = table.concat(body, "\\par ")
    if s ~= "" then parts[#parts + 1] = "\\begin{tlout}" .. s .. "\\end{tlout}" end
  end
  return table.concat(parts, " ")
end

-- ファイルの中身を表示 (\tlfile{output.dat})
local function show_file(fname)
  local f = io.open(fname, "rb")
  if not f then error("ファイルがありません: " .. fname) end
  local text = f:read("*a"); f:close()
  local lines = {}
  for ln in (text .. "\n"):gmatch("([^\r\n]*)\r?\n") do if ln ~= "" then lines[#lines + 1] = ln end end
  return "\\begin{tlout}" .. file_block(fname, lines) .. "\\end{tlout}"
end
P.show_file = show_file

----------------------------------------------------------------------
-- グラフ: \tlplot[x=0:2\pi, ...]{\sin(x), \cos(x)}   \tlplotdata[...]{xs, ys}   (pgfplots で描く)
----------------------------------------------------------------------
----------------------------------------------------------------------
-- Fortran (自由形式) をそのまま実行する: \usepackage{fortran} と \begin{fortran} ... \end{fortran}
-- Fortran のソースを、上の TeX 数式の言語と同じ文の列に翻訳して実行する (外部の gfortran は使わない)
----------------------------------------------------------------------
do
local FOPS = { gt = ">", lt = "<", ge = ">=", le = "<=", eq = "==", ne = "!=" }
local function flex0(src)
  local toks, i, n = {}, 1, #src
  local function add(t, v) toks[#toks + 1] = { t = t, v = v } end
  while i <= n do
    local c = src:sub(i, i)
    if c:match("%s") then i = i + 1
    elseif c == "'" or c == '"' then
      local j, buf = i + 1, {}
      while j <= n do
        local d = src:sub(j, j)
        if d == c then
          if src:sub(j + 1, j + 1) == c then buf[#buf + 1] = c; j = j + 2 else break end
        else buf[#buf + 1] = d; j = j + 1 end
      end
      add("text", table.concat(buf)); i = j + 1
    elseif c:match("%d") or (c == "." and src:sub(i + 1, i + 1):match("%d")) then
      local intpart = src:match("^%d*", i)
      local j, isreal = i + #intpart, false
      if src:sub(j, j) == "." and not src:match("^%.%a+%.", j) then
        isreal = true; j = j + 1; j = j + #src:match("^%d*", j)
      end
      local ex = src:match("^[eEdD][+-]?%d+", j)
      if ex then isreal = true; j = j + #ex end
      local v = tonumber((src:sub(i, j - 1):gsub("[dD]", "e")))
      if isreal then v = v + 0.0 end
      add("num", v); i = j
    elseif c:match("[%a_]") then
      local id = src:match("^[%w_]+", i); add("id", id:lower()); i = i + #id
    elseif c == "." then
      local op = src:match("^%.(%a+)%.", i)
      if not op then error("解釈できない文字: .") end
      op = op:lower()
      if FOPS[op] then add("sym", FOPS[op]) elseif op == "and" or op == "or" then add("text", op)
      else error("未対応の演算子: ." .. op .. ".") end
      i = i + #op + 2
    else
      local two = src:sub(i, i + 1)
      if two == "**" then error("Fortran でも累乗は ** ではなく ^ で書いてください (例: x^{2})")
      elseif two == "/=" then add("sym", "!="); i = i + 2
      elseif two == "==" or two == "<=" or two == ">=" then add("sym", two); i = i + 2
      elseif two == "::" then add("sym", "::"); i = i + 2
      elseif c:match("[%+%-%*/%(%),=<>:]") then add("sym", c); i = i + 1
      else error("解釈できない文字: " .. c) end
    end
  end
  return toks
end

-- 式は Fortran の書き方でも TeX の数式 (\frac{a}{b}, x^2, \sqrt{d}, \text{...}) でもよい。
-- バックスラッシュ・{}・^・_ があれば TeX として読む
local function flex(src)
  if src:find("[\\{}^]") then return lex(src) end
  return flex0(src)
end

local function split_commas(toks, from, to)       -- 括弧の外のカンマで分ける
  local groups, cur, d = {}, {}, 0
  for i = from or 1, to or #toks do
    local t = toks[i]
    if t.t == "sym" and t.v == "(" then d = d + 1 elseif t.t == "sym" and t.v == ")" then d = d - 1 end
    if d == 0 and t.t == "sym" and t.v == "," then groups[#groups + 1] = cur; cur = {} else cur[#cur + 1] = t end
  end
  if #cur > 0 then groups[#groups + 1] = cur end
  return groups
end

local function fortran_statements(lines)
  local FARR, FUNIT, stmts = {}, {}, {}
  local function fixarr(n)
    if type(n) ~= "table" then return n end
    if n.k == "app" and FARR[n.name] then
      local a = n.args
      local sub = (#a == 1) and a[1] or { k = "tuple", table.unpack(a) }
      n = { k = "var", name = n.name, sub = sub }
    elseif n.k == "var" and n.sub == nil and FARR[n.name] then
      return { k = "arr", name = n.name }
    end
    for key, v in pairs(n) do if type(v) == "table" then n[key] = fixarr(v) end end
    return n
  end
  local function ptree(toks, logic)
    if #toks == 0 then error("式がありません") end
    local p = new_parser(toks)
    local tree = logic and p:logic() or p:expr()
    if p:peek().t ~= "eof" then error("余分な入力: " .. tostring(p:peek().v)) end
    return fixarr(tree)
  end
  local function unit_file(tr)                    -- 装置番号 → ファイル名 (標準入出力は nil)
    if tr.k == "sym" or (tr[1] and tr[1].v == "*") then return nil end
    return nil
  end
  local function unit_of(toks)                    -- 括弧の中の最初の要素 → 装置番号 (標準入出力は nil)
    local g = split_commas(toks)[1] or {}
    if #g == 1 and g[1].t == "num" then
      if g[1].v == 5 or g[1].v == 6 then return nil end
      return math.tointeger(g[1].v)
    end
    if #g >= 3 and g[1].t == "id" and g[1].v == "unit" and g[3].t == "num" then
      if g[3].v == 5 or g[3].v == 6 then return nil end
      return math.tointeger(g[3].v)
    end
    return nil
  end
  local function inner(s)                         -- (...) の中身を字句に
    return flex(s:sub(2, -2))
  end
  local function emit(st, src) st.src = src; stmts[#stmts + 1] = st end

  local function one(s, raw)
    local low = s:lower()
    if low == "" then return end
    if low:match("^program[%s]") or low:match("^end%s*program") or low:match("^implicit") or low:match("^use%s")
       or low == "contains" or low == "end" or low == "stop" or low:match("^stop%s") or low == "return"
       or low:match("^call%s+flush") then return end
    -- 型宣言
    local ty, rest = nil, nil
    if low:match("^double%s+precision%f[^%w_]") then ty = "real"; rest = s:sub(#low:match("^double%s+precision") + 1)
    else
      local w = low:match("^(integer)%f[^%w_]") or low:match("^(real)%f[^%w_]") or low:match("^(complex)%f[^%w_]")
                or low:match("^(logical)%f[^%w_]") or low:match("^(character)%f[^%w_]")
      if w then ty = w; rest = s:sub(#w + 1) end
    end
    if ty and not rest:match("^%s*%(") or (ty and rest:match("^%s*%(") and not rest:match("^%s*%b()%s*=")) then
      rest = rest:gsub("^%s*%b()", ""):gsub("^%s*%*%s*%d+", "")
      local decl = rest:match("::(.*)$") or rest
      for _, g in ipairs(split_commas(flex(decl))) do
        if #g > 0 and g[1].t == "id" then
          local name = g[1].v
          if ty == "integer" or ty == "real" or ty == "complex" then TYPES[name] = ty end
          if g[2] and g[2].t == "sym" and g[2].v == "(" then FARR[name] = true end
          local eq
          for i, t in ipairs(g) do if t.t == "sym" and t.v == "=" then eq = i; break end end
          if eq then
            local body = {}
            for i = eq + 1, #g do body[#body + 1] = g[i] end
            emit({ k = "assign", name = name, body = ptree(body) }, raw)
          end
        end
      end
      return
    end
    local m = low:match("^do%s+while%s*(%b())")
    if m then emit({ k = "while", cond = ptree(inner(s:match("^%a+%s+%a+%s*(%b())")), true) }, raw); return end
    local var, rhs = s:match("^[dD][oO]%s+([%a_][%w_]*)%s*=%s*(.+)$")
    if var then
      local g = split_commas(flex(rhs))
      if #g < 2 then error("do 文は do i = 始, 終 [, 刻み] の形です") end
      emit({ k = "for", var = var:lower(), lo = ptree(g[1]), hi = ptree(g[2]), step = g[3] and ptree(g[3]) or nil }, raw); return
    end
    if low == "end do" or low == "enddo" or low == "end if" or low == "endif" then emit({ k = "end" }, raw); return end
    if low == "else" then emit({ k = "else" }, raw); return end
    local c = s:match("^[eE][lL][sS][eE]%s*[iI][fF]%s*(%b())%s*[tT][hH][eE][nN]$")
    if c then emit({ k = "elseif", cond = ptree(inner(c), true) }, raw); return end
    c = s:match("^[iI][fF]%s*(%b())%s*[tT][hH][eE][nN]$")
    if c then emit({ k = "if", cond = ptree(inner(c), true) }, raw); return end
    c = s:match("^[iI][fF]%s*(%b())%s*(.+)$")
    if c and not low:match("^if%s*%b()%s*then") then
      local after = s:match("^[iI][fF]%s*%b()%s*(.+)$")
      emit({ k = "if", cond = ptree(inner(c), true) }, raw)
      one(after, raw)
      emit({ k = "end" }, raw); return
    end
    if low == "exit" then emit({ k = "break" }, raw); return end
    if low == "cycle" then error("cycle は未対応です") end
    local pr = low:match("^print%f[^%w_]%s*(.*)$")
    if pr then
      local toks = flex(s:sub(#s - #pr + 1))
      local g = split_commas(toks)
      local args = {}
      for i = 2, #g do args[#args + 1] = ptree(g[i]) end
      emit({ k = "print", args = args }, raw); return
    end
    local wr = s:match("^[wW][rR][iI][tT][eE]%s*(%b())%s*(.*)$")
    if wr then
      local after = s:match("^[wW][rR][iI][tT][eE]%s*%b()%s*(.*)$")
      local file = unit_of(inner(wr))
      local args = {}
      for _, g in ipairs(split_commas(flex(after))) do args[#args + 1] = ptree(g) end
      if file then emit({ k = "write", args = args, unit = file }, raw) else emit({ k = "print", args = args }, raw) end
      return
    end
    local rd = s:match("^[rR][eE][aA][dD]%s*(%b())%s*(.*)$")
    local after
    if rd then after = s:match("^[rR][eE][aA][dD]%s*%b()%s*(.*)$"); rd = unit_of(inner(rd))
    elseif low:match("^read%s*%*") then
      after = s:match("^[rR][eE][aA][dD]%s*%*%s*,?%s*(.*)$"); rd = nil
      if not after then error("read の形が読めません") end
    end
    if rd ~= nil or after then
      local targets = {}
      for _, g in ipairs(split_commas(flex(after))) do targets[#targets + 1] = ptree(g) end
      emit({ k = "read", targets = targets, unit = rd }, raw); return
    end
    local op = s:match("^[oO][pP][eE][nN]%s*(%b())")
    if op then
      local g = split_commas(inner(op))
      local unit, ftree
      for i, grp in ipairs(g) do
        if #grp >= 3 and grp[1].t == "id" and grp[2].v == "=" then
          if grp[1].v == "unit" and grp[3].t == "num" then unit = math.tointeger(grp[3].v) end
          if grp[1].v == "file" then
            local body = {}
            for j = 3, #grp do body[#body + 1] = grp[j] end
            ftree = ptree(body)
          end
        elseif i == 1 and #grp == 1 and grp[1].t == "num" then unit = math.tointeger(grp[1].v) end
      end
      if unit and ftree then emit({ k = "open", unit = unit, file_tree = ftree }, raw) end
      return
    end
    local cl = s:match("^[cC][lL][oO][sS][eE]%s*(%b())")
    if cl then
      local u = unit_of(inner(cl))
      if u then emit({ k = "close", unit = u }, raw) end
      return
    end
    -- 代入
    local toks = flex(s)
    local eq, d = nil, 0
    for i, t in ipairs(toks) do
      if t.t == "sym" and t.v == "(" then d = d + 1 elseif t.t == "sym" and t.v == ")" then d = d - 1
      elseif d == 0 and t.t == "sym" and t.v == "=" then eq = i; break end
    end
    if not eq or toks[1].t ~= "id" then error("この文は未対応です: " .. s) end
    local body = {}
    for i = eq + 1, #toks do body[#body + 1] = toks[i] end
    local st = { k = "assign", name = toks[1].v, body = ptree(body) }
    if eq > 1 and toks[2] and toks[2].t == "sym" and toks[2].v == "(" then
      local ix = {}
      for i = 3, eq - 2 do ix[#ix + 1] = toks[i] end
      local gs = split_commas(ix)
      local subs = {}
      for i, gg in ipairs(gs) do subs[i] = ptree(gg) end
      st.sub = (#subs == 1) and subs[1] or { k = "tuple", table.unpack(subs) }
    elseif eq ~= 2 then error("この文は未対応です: " .. s) end
    emit(st, raw)
  end

  -- 行の前処理: コメント除去・継続行・; 区切り
  local joined, pending = {}, ""
  for _, ln in ipairs(lines) do
    local q, cut = nil, nil
    for i = 1, #ln do
      local c = ln:sub(i, i)
      if q then if c == q then q = nil end
      elseif c == "'" or c == '"' then q = c
      elseif c == "!" then cut = i; break end
    end
    if cut then ln = ln:sub(1, cut - 1) end
    ln = trim(ln)
    if ln:sub(-1) == "&" then pending = pending .. ln:sub(1, -2) .. " "
    else
      local full = pending .. ln:gsub("^&", "")
      pending = ""
      joined[#joined + 1] = full
    end
  end
  for _, ln in ipairs(joined) do
    local parts, cur, q = {}, {}, nil
    for i = 1, #ln do
      local c = ln:sub(i, i)
      if q then if c == q then q = nil end; cur[#cur + 1] = c
      elseif c == "'" or c == '"' then q = c; cur[#cur + 1] = c
      elseif c == ";" then parts[#parts + 1] = table.concat(cur); cur = {}
      else cur[#cur + 1] = c end
    end
    parts[#parts + 1] = table.concat(cur)
    for _, s in ipairs(parts) do
      local s2 = trim(s)
      local ok, e = pcall(one, s2, s2)
      if not ok then warn("`" .. s2 .. "`: " .. tostring(e):gsub("^.-:%d+: ", "")) end
    end
  end
  return stmts
end
P.fortran_statements = fortran_statements
end

local PALETTE, num_s, axis_options                -- グラフ部分の局所変数は do ... end の中に閉じ込める (main の局所変数は 200 個まで)
do
PALETTE = { "blue", "red", "teal", "orange", "violet", "brown", "magenta", "black" }

num_s = function(x)
  if x ~= x or x == math.huge or x == -math.huge then return "nan" end
  return string.format("%.6g", x)
end

local function compile_expr(src)
  local toks = lex(src)
  local p = new_parser(toks)
  local tree = p:expr()
  if p:peek().t ~= "eof" then error("余分な入力: " .. tostring(p:peek().v)) end
  return tree
end

axis_options = function(o, series_n, extra)
  local t = { "width=" .. (o.width or "0.8\\linewidth"), "height=" .. (o.height or "0.55\\linewidth"),
              "unbounded coords=jump", "scaled ticks=false", "enlarge x limits=false" }
  -- 副目盛り (主目盛りの間を 5 等分)。目盛りは内向きで、枠の上下左右に付ける
  -- どの言語 (Mathematica / Python / Fortran / C / Gnuplot) の図でも、四辺すべてを枠で囲み、
  -- 四辺すべてに主目盛りと副目盛りを内向きに付ける (副目盛りの個数だけ minor=n で変えられる。0 にしても付ける)
  local mn = tonumber(o.minor)
  if not mn or mn < 1 then mn = 4 end
  t[#t + 1] = "axis lines=box"
  t[#t + 1] = "axis on top"
  t[#t + 1] = "minor tick num=" .. math.floor(mn)
  t[#t + 1] = "xminorticks=true"
  t[#t + 1] = "yminorticks=true"
  t[#t + 1] = "tick align=inside"
  t[#t + 1] = "xtick pos=both"
  t[#t + 1] = "ytick pos=both"
  t[#t + 1] = "tick style={black}"
  t[#t + 1] = "minor tick length=0.1cm"
  t[#t + 1] = "major tick length=0.2cm"
  if o.grid then t[#t + 1] = "grid=major"; t[#t + 1] = "grid style={dotted,gray!60}" end     -- グリッド線は grid=1 のときだけ
  if o.xlabel then t[#t + 1] = "xlabel={" .. o.xlabel .. "}" end
  if o.ylabel then t[#t + 1] = "ylabel={" .. o.ylabel .. "}" end
  if o.title then t[#t + 1] = "title={" .. o.title .. "}" end
  for _, k in ipairs({ "xmin", "xmax", "ymin", "ymax" }) do if o[k] ~= nil then t[#t + 1] = k .. "=" .. tostring(o[k]) end end
  if o.logx then t[#t + 1] = "xmode=log" end
  if o.logy then t[#t + 1] = "ymode=log" end
  if o.equal then t[#t + 1] = "axis equal" end
  if o.legend or series_n > 1 then
    if o.legendpos then t[#t + 1] = "legend pos=" .. o.legendpos .. ",legend style={font=\\small}"
    else t[#t + 1] = "legend style={font=\\small,at={(0.5,1.03)},anchor=south,legend columns=-1}" end    -- 凡例は枠の外 (線に重ならない)
  end
  if o.pgf then t[#t + 1] = o.pgf end
  if extra then t[#t + 1] = extra end
  return table.concat(t, ",")
end

local function legend_names(o)
  local names = {}
  if type(o.legend) == "string" then
    for _, s in ipairs(split_top(o.legend, ",")) do names[#names + 1] = trim(s) end
  end
  return names
end

-- どの言語の図も内蔵の作図で描く (protex_plot_native.lua)。変換できないときは pgfplots のまま (外部の Gnuplot は使わない)
function P.gpfig(fig)
  if os.getenv("PROTEX_PLOT") ~= "pgfplots" then
    if P.axis_to_native then
      local okn, rn = pcall(P.axis_to_native, fig)
      if okn and rn then return rn end
    end
  end
  if P.pgf_loaded == false then                           -- pgfplots を読んでいないので、pgfplots の図にはできない
    warn("図を作れません: 内蔵の作図で描けない図です (axis を直接書くか、\\begin{axis} を含む文書にしてください)")
    return "\\textbf{[図: 内蔵の作図で描けませんでした]}"
  end
  return fig
end
local function figure(body, caption)
  local s = "\\begin{center}" .. P.gpfig(body) .. "\\end{center}"
  return s
end

-- 関数のグラフ
local function plot_functions(optstr, body)
  local o = parse_opts(optstr)
  local var = o.var or "x"
  local lo, hi = -5, 5
  if o[var] and type(o[var]) == "string" then
    local a, b = o[var]:match("^(.-):(.-)$")
    if not a then error(var .. "=始:終 の形で範囲を書いてください") end
    lo, hi = val((eval_src(a))), val((eval_src(b)))
  elseif o.range then
    local a, b = tostring(o.range):match("^(.-):(.-)$")
    lo, hi = val((eval_src(a))), val((eval_src(b)))
  end
  local n = math.floor(tonumber(o.n) or 200)
  local names = legend_names(o)
  local exprs = split_top(body, ",")
  local out = {}
  for si, src in ipairs(exprs) do
    local tree = compile_expr(trim(src))
    local pts = {}
    local loc = {}
    for i = 0, n do
      local x = lo + (hi - lo) * i / n
      loc[var] = x
      local ok, y = pcall(ev, tree, loc)
      y = ok and val(y) or nil
      if type(y) == "number" then pts[#pts + 1] = "(" .. num_s(x) .. "," .. num_s(y) .. ")" else pts[#pts + 1] = "(" .. num_s(x) .. ",nan)" end
    end
    out[#out + 1] = "\\addplot[thick," .. PALETTE[(si - 1) % #PALETTE + 1] .. ",no marks] coordinates {" .. table.concat(pts, " ") .. "};"
    if names[si] then out[#out + 1] = "\\addlegendentry{" .. names[si] .. "}" end
  end
  if o.xmin == nil then o.xmin = lo end                       -- 線が枠の端まで届くように x の範囲をぴったりにする
  if o.xmax == nil then o.xmax = hi end
  return figure("\\begin{tikzpicture}\\begin{axis}[" .. axis_options(o, #exprs) .. "]" .. table.concat(out) .. "\\end{axis}\\end{tikzpicture}")
end

-- フィットの結果 (式・係数・決定係数) を、図の中の文字 (\node) にする。内蔵の作図は、これを図の中に書く。
--   eq=1 式だけ / eq=2 式と、係数 ± 標準不確かさ / eq=3 さらに決定係数 R²。位置は eqpos=nw|ne|sw|se (既定 nw)、または eqx=, eqy= (図の中の割合 0〜1)。
--   yname=V で左辺の文字、eqsig=有効数字 (既定 4)
function P.fit_label_nodes(res, o)
  local FIT = P.FIT
  local lvl = tonumber(o.eq) or 1
  local lines = {}
  local okq, eq = pcall(FIT.eqn, res.expr, res.names, res.r.p, { lhs = o.yname ~= nil and tostring(o.yname) or "y", sig = tonumber(o.eqsig) or 4,
                                                                  xname = o.xname ~= nil and tostring(o.xname) or nil })
  if okq then lines[#lines + 1] = "$" .. eq .. "$" else warn("fit: 式を表示できません: " .. tostring(eq)) end
  if lvl >= 2 then
    local chunk = {}
    for j, nm in ipairs(res.names) do
      chunk[#chunk + 1] = FIT.symtex(nm) .. "=" .. FIT.pm(res.r.p[j], res.r.err[j], tonumber(o.eqsig) or 4)
      if #chunk == 3 or j == #res.names then lines[#lines + 1] = "$" .. table.concat(chunk, ",\\ ") .. "$"; chunk = {} end
    end
  end
  local r2 = res.r.r2
  if lvl >= 3 and type(r2) == "number" and r2 == r2 then lines[#lines + 1] = string.format("$R^{2}=%.4f$", r2) end
  local pos = tostring(o.eqpos or "nw"):lower()
  local east = pos:find("e", 1, true) ~= nil
  local south = pos:find("s", 1, true) ~= nil
  local x = tonumber(o.eqx) or (east and 0.96 or 0.04)
  local step = 0.085
  local out = {}
  for k, text in ipairs(lines) do
    local y
    if tonumber(o.eqy) then y = tonumber(o.eqy) - (k - 1) * step
    elseif south then y = 0.07 + (#lines - k) * step
    else y = 0.93 - (k - 1) * step end
    out[#out + 1] = string.format("\\node[anchor=%s] at (rel axis cs:%.3f,%.3f) {%s};", east and "east" or "west", x, y, text)
  end
  return table.concat(out)
end

-- 測定データの散布図 (不確かさがあれば不確かさの棒、fit=1 で最小二乗直線)
local function plot_data(optstr, body)
  local o = parse_opts(optstr)
  local parts = split_top(body, ",")
  if #parts < 2 then error("\\tlplotdata{x のリスト, y のリスト} の形で書いてください") end
  local function get_list(s)
    s = trim(s)
    if s:match("^[%a][%w]*$") and V[s] ~= nil then return list_items(V[s]) end      -- xs のような複数文字の名前
    return list_items((eval_src(s)))
  end
  local xs, ys = get_list(parts[1]), get_list(parts[2])
  if #xs ~= #ys then error("x と y の個数が違います") end
  local pts, anyerr = {}, false
  local n = #xs
  for i = 1, n do
    local ex, ey = err(xs[i]), err(ys[i])
    if ex > 0 or ey > 0 then anyerr = true end
    pts[#pts + 1] = "(" .. num_s(val(xs[i])) .. "," .. num_s(val(ys[i])) .. ") +- (" .. num_s(ex) .. "," .. num_s(ey) .. ")"
  end
  local mark = "mark=*,mark size=1.6pt,only marks,blue"
  if o.line then mark = "thick,blue,no marks"; anyerr = false end                -- line=1: 点を線でつなぐ (曲線)
  local opt = anyerr and (mark .. ",error bars/.cd,x dir=both,x explicit,y dir=both,y explicit") or mark
  local out = { "\\addplot[" .. opt .. "] coordinates {" .. table.concat(pts, " ") .. "};" }
  local names = legend_names(o)
  if names[1] then out[#out + 1] = "\\addlegendentry{" .. names[1] .. "}" end
  local series = 1
  if o.line and n > 0 then                                                         -- 曲線は x の範囲ぴったりに (線が枠の端まで届く)
    local xa, xb = math.huge, -math.huge
    for i = 1, n do local x = val(xs[i]); xa = math.min(xa, x); xb = math.max(xb, x) end
    if o.xmin == nil then o.xmin = xa end
    if o.xmax == nil then o.xmax = xb end
  end
  if type(o.hline) == "number" and n > 0 then                                     -- hline=値: 水平な基準線
    local xa, xb = math.huge, -math.huge
    for i = 1, n do local x = val(xs[i]); xa = math.min(xa, x); xb = math.max(xb, x) end
    out[#out + 1] = "\\addplot[thick,red,no marks] coordinates {(" .. num_s(xa) .. "," .. num_s(o.hline) .. ") (" .. num_s(xb) .. "," .. num_s(o.hline) .. ")};"
    if names[2] and not o.fit then out[#out + 1] = "\\addlegendentry{" .. names[2] .. "}" end
    series = 2
  end
  local fk = type(o.fit) == "string" and o.fit:lower() or nil
  local lin_fit = o.fit == 1 or o.fit == true or fk == "linear" or fk == "line"
  -- fit=poly2 / exp / expdecay / pow / log / gauss / lorentz / sin / dampsin / {式; a=1,b=2}: 直線以外のフィット (曲線と、eq=1 で式を図に出す)
  if o.fit and not lin_fit and n > 0 then
    local FIT = P.FIT
    if not FIT then warn("fit: フィットの機能が protex.sty に入っていません")
    else
      local fx, fy, fsg, allsig = {}, {}, {}, true
      for i = 1, n do
        local x, y = tofloat(val(xs[i])), tofloat(val(ys[i]))
        if x == x and y == y and math.abs(x) ~= math.huge and math.abs(y) ~= math.huge then
          fx[#fx + 1], fy[#fy + 1] = x, y
          local s = err(ys[i]); fsg[#fsg + 1] = s
          if not (s > 0) then allsig = false end
        end
      end
      local okf, res = pcall(function()
        local expr, names, p0 = FIT.spec(o.fit, fx, fy)
        local f = FIT.compile(expr, names)
        local r = FIT.lm(f, p0, fx, fy, (o.weight and allsig) and fsg or nil)
        return { expr = expr, names = names, f = f, r = r }
      end)
      if not okf then warn("fit: " .. tostring(res))
      else
        local r, pn = res.r, res.names
        local xa, xb = math.huge, -math.huge
        for _, x in ipairs(fx) do xa = math.min(xa, x); xb = math.max(xb, x) end
        local pad = (xb - xa) * 0.05
        local cp = {}
        for k = 0, 200 do
          local x = xa - pad + (xb - xa + 2 * pad) * k / 200
          local y = res.f(x, r.p)
          if y == y and math.abs(y) ~= math.huge then cp[#cp + 1] = "(" .. num_s(x) .. "," .. num_s(y) .. ")" end
        end
        out[#out + 1] = "\\addplot[thick,red,no marks] coordinates {" .. table.concat(cp, " ") .. "};"
        if names[2] then out[#out + 1] = "\\addlegendentry{" .. names[2] .. "}" end
        series = 2
        for j, nm in ipairs(pn) do V["fit_" .. nm] = U.meas(r.p[j], (r.err[j] == r.err[j]) and r.err[j] or 0) end
        V.fit_r2, V.fit_chi2, V.fit_ndf = r.r2, r.chi2, r.ndf
        P.reg_fit(res, o.name)
        if o.eq then out[#out + 1] = P.fit_label_nodes(res, o) end
      end
    end
  elseif o.fit then
    local sx, sy, sxx, sxy = 0, 0, 0, 0
    for i = 1, n do local x, y = val(xs[i]), val(ys[i]); sx = sx + x; sy = sy + y; sxx = sxx + x * x; sxy = sxy + x * y end
    local d = n * sxx - sx * sx
    local a, b = (sxx * sy - sxy * sx) / d, (n * sxy - sx * sy) / d
    local xmin, xmax = math.huge, -math.huge
    for i = 1, n do local x = val(xs[i]); xmin = math.min(xmin, x); xmax = math.max(xmax, x) end
    local pad = (xmax - xmin) * 0.05
    out[#out + 1] = "\\addplot[thick,red,no marks] coordinates {(" .. num_s(xmin - pad) .. "," .. num_s(a + b * (xmin - pad)) .. ") ("
                    .. num_s(xmax + pad) .. "," .. num_s(a + b * (xmax + pad)) .. ")};"
    if names[2] then out[#out + 1] = "\\addlegendentry{" .. names[2] .. "}" end
    series = 2
    do
      local okf, r = pcall(P.linfit, xs, ys)
      if okf then V.fit_a, V.fit_b = r[1], r[2] else V.fit_a, V.fit_b = a, b end    -- 直線 y = fit_a + fit_b x の係数 (標準不確かさつき)
      if o.eq and P.FIT then                                                            -- eq=1: 式を図の中に書く (eq=2: 係数と不確かさ、eq=3: 決定係数も)
        local pv, pe = { tofloat(val(V.fit_a)), tofloat(val(V.fit_b)) }, { err(V.fit_a), err(V.fit_b) }
        local sxm, sym = 0, 0
        for i = 1, n do sxm = sxm + val(xs[i]) / n; sym = sym + val(ys[i]) / n end
        local sst, ssr = 0, 0
        for i = 1, n do
          local y = val(ys[i])
          sst = sst + (y - sym) ^ 2; ssr = ssr + (y - pv[1] - pv[2] * val(xs[i])) ^ 2
        end
        local res = { expr = "a + b*x", names = { "a", "b" }, r = { p = pv, err = pe, r2 = sst > 0 and (1 - ssr / sst) or 0 / 0 } }
        V.fit_r2 = res.r.r2
        P.reg_fit(res, o.name)
        out[#out + 1] = P.fit_label_nodes(res, o)
      end
    end
  end
  return figure("\\begin{tikzpicture}\\begin{axis}[" .. axis_options(o, series) .. "]" .. table.concat(out) .. "\\end{axis}\\end{tikzpicture}")
end
P.plot_functions, P.plot_data = plot_functions, plot_data

-- plot(式, x, 下, 上, オプション...) / listplot / parametricplot : プログラム (tlprogram) の中で使う作図
local COLORS = { black = 1, red = 1, blue = 1, green = 1, orange = 1, purple = 1, gray = 1, brown = 1, cyan = 1, magenta = 1, teal = 1, violet = 1 }
local function style_pgf(str, default_color)
  local words, color = {}, default_color
  for w in tostring(str):gmatch("%S+") do
    local lw = w:lower()
    if COLORS[lw] then color = lw
    elseif lw == "thick" or lw == "thin" or lw == "dashed" or lw == "dotted" then words[#words + 1] = lw end
  end
  table.insert(words, 1, color)
  return table.concat(words, ",")
end
local function label_text(s)
  s = tostring(s)
  if #s == 1 and s:match("%a") then return "$" .. s .. "$" end
  return esc_text(s)
end

local function plot_app_old(name, n, env)
  local o, pos = {}, {}
  for _, a in ipairs(n.args) do
    if a.k == "cmp" and a.op == "=" and a[1].k == "str" then o[a[1].v] = ev(a[2], env) else pos[#pos + 1] = a end
  end
  local ao = {}
  if type(o.yrange) == "table" then ao.ymin, ao.ymax = tofloat(val(o.yrange[1])), tofloat(val(o.yrange[2])) end
  if type(o.xrange) == "table" then ao.xmin, ao.xmax = tofloat(val(o.xrange[1])), tofloat(val(o.xrange[2])) end
  if type(o.labels) == "table" then ao.xlabel, ao.ylabel = label_text(o.labels[1] or ""), label_text(o.labels[2] or "") end
  local styles = {}
  if type(o.style) == "table" then for i, s in ipairs(o.style) do styles[i] = s end elseif o.style then styles[1] = o.style end
  local names = {}
  if type(o.legend) == "table" then for i, s in ipairs(o.legend) do names[i] = label_text(s) end ao.legend = 1 end
  local function sample(tree, var, lo, hi, nn, loc)
    local pts = {}
    for i = 0, nn do
      local t = lo + (hi - lo) * i / nn
      loc[var] = t
      local ok, y = pcall(ev, tree, loc)
      y = ok and tofloat(val(y)) or nil
      pts[#pts + 1] = (type(y) == "number") and { t, y } or { t, 0 / 0 }
    end
    return pts
  end
  local out, series_n = {}, 0
  local function add_series(pts, si, marks)
    local coords = {}
    for _, p in ipairs(pts) do coords[#coords + 1] = "(" .. num_s(p[1]) .. "," .. num_s(p[2]) .. ")" end
    local color = PALETTE[(si - 1) % #PALETTE + 1]
    local st = styles[si] and style_pgf(styles[si], styles[si] and "black" or color) or (color .. ",thick")
    if marks then st = "only marks,mark=*,mark size=1.2pt," .. (styles[si] and style_pgf(styles[si], "black") or color) .. "" end
    out[#out + 1] = "\\addplot[" .. st .. (marks and "" or ",no marks") .. "] coordinates {" .. table.concat(coords, " ") .. "};"
    if names[si] then out[#out + 1] = "\\addlegendentry{" .. names[si] .. "}" end
    series_n = series_n + 1
  end
  local nn = 200
  local loc = setmetatable({}, { __index = env })
  if name == "plot" then
    local var = pos[2].name
    local lo, hi = tofloat(val(ev(pos[3], env))), tofloat(val(ev(pos[4], env)))
    local trees = (pos[1].k == "list") and { table.unpack(pos[1]) } or { pos[1] }
    for si, tree in ipairs(trees) do add_series(sample(tree, var, lo, hi, nn, loc), si, false) end
  elseif name == "parametricplot" then
    local var = pos[2].name
    local lo, hi = tofloat(val(ev(pos[3], env))), tofloat(val(ev(pos[4], env)))
    local groups = {}
    if pos[1].k == "list" and pos[1][1] and pos[1][1].k == "list" then for _, g in ipairs(pos[1]) do groups[#groups + 1] = g end
    else groups[1] = pos[1] end
    for si, g in ipairs(groups) do
      local fx, fy = sample(g[1], var, lo, hi, nn, loc), sample(g[2], var, lo, hi, nn, loc)
      local pts = {}
      for i = 1, #fx do pts[i] = { fx[i][2], fy[i][2] } end
      add_series(pts, si, false)
    end
    ao.equal = nil
  else   -- listplot
    local data = ev(pos[1], env)
    local pts = {}
    for i, d in ipairs(data) do
      if type(d) == "table" and getmetatable(d) == nil then pts[i] = { tofloat(val(d[1])), tofloat(val(d[2])) } else pts[i] = { i, tofloat(val(d)) } end
    end
    add_series(pts, 1, not o.joined)
  end
  return "\\begin{center}" .. P.gpfig("\\begin{tikzpicture}\\begin{axis}[" .. axis_options(ao, series_n) .. "]" .. table.concat(out) .. "\\end{axis}\\end{tikzpicture}") .. "\\end{center}"
end

----------------------------------------------------------------------
-- 微分方程式: dsolve (定数係数の線形: 厳密解) と ndsolve (一般: ルンゲ・クッタ法)
----------------------------------------------------------------------
local function tidy(v)
  if isC(v) then return C(tidy(v.re), tidy(v.im)) end
  if type(v) == "number" and math.type(v) == "float" and v == v and math.abs(v) ~= math.huge then
    local r = math.floor(v + 0.5)
    if math.abs(v - r) < 1e-9 * math.max(1, math.abs(v)) then return math.tointeger(r) or v end
    for d = 2, 360 do
      local nn = v * d
      local rn = math.floor(nn + 0.5)
      if math.abs(nn - rn) < 1e-9 * d * math.max(1, math.abs(v)) then return mkq(math.tointeger(rn), d) end
    end
  end
  return v
end

function P.animate_tex(frames, fps)
  if #frames == 0 then return "" end
  return "\\begin{center}\\begin{animateinline}[autoplay,loop]{" .. num_s(fps) .. "}" .. table.concat(frames, "\\newframe ") .. "\\end{animateinline}\\end{center}"
end

-- 記号的な和 (多項式の和: Faulhaber)。上端・下端が文字でもよい
function P.sym_sum(n, env, lo, hi)
  local loc = setmetatable({ [n.var] = s_sym(n.var) }, { __index = env })
  local body = ev(n.body, loc)
  local cs, deg = poly_coeffs(body, n.var)
  if not cs and isS(body) and not isS(lo) then                 -- 有理式: 調和数 H_n (望遠鏡和は H_n が消える)
    P._ratparts = true
    local okp, parts = pcall(rat_int, body, n.var)
    P._ratparts = false
    if okp and type(parts) == "table" and parts.slots then
      local good, tot = true, 0
      local hs = s_sym("\1dummy")
      local function Hfull(pw, m)                               -- Σ_{t=1}^{m} 1/t^pw (m は数)
        local r = 0
        for t = 1, m do r = r + mkq(1, (pw == 2) and t * t or t) end
        return r
      end
      for _, sl in ipairs(parts.slots) do
        local fc = parts.facs[sl.fi]
        if fc.d ~= 1 then good = false; break end
        local a1, b1 = fc.cf[1], fc.cf[0] or 0
        local sh = gdiv(b1, a1)
        local Bc = parts.sol[sl.B]
        if not isint(sh) or isS(Bc) or sl.j > 2 or val(lo) + sh - 1 < 0 then good = false; break end
        local A = gdiv(Bc, (sl.j == 1) and a1 or a1 * a1)
        -- Σ_{k=lo}^{hi} 1/(k+sh)^j = H^{(j)}_{hi+sh} - H^{(j)}_{lo+sh-1}、H_{hi+sh} を H_hi に直す
        local nm = (sl.j == 1) and "harm" or "harm2"
        local Hh = s_fn(nm, hi)
        local shift = 0
        if sh >= 0 then for t = 1, sh do shift = shift + s_pow(hi + t, -sl.j) end
        else for t = 0, -sh - 1 do shift = shift - s_pow(hi - t, -sl.j) end end
        tot = tot + A * (Hh + shift - Hfull(sl.j, val(lo) + sh - 1))
      end
      if good then return tot end
    end
  end
  if not cs then return P.geo_sum(n, env, lo, hi) end
  local function F(p, nn)                                  -- Σ_{k=1}^{nn} k^p
    local d, acc = {}, 0
    for m = 0, p + 1 do
      if m > 0 then local t = 1; for _ = 1, p do t = t * m end; acc = acc + t end
      d[m] = acc
    end
    local c = {}
    for j = 0, p + 1 do
      c[j] = d[0]
      for i = 0, p - j do d[i] = d[i + 1] - d[i] end  -- 階差
    end
    local res, binom, fact = 0, 1, 1
    for j = 0, p + 1 do
      if j > 0 then binom = binom * (nn - (j - 1)); fact = fact * j end
      res = res + gdiv(c[j], fact) * binom
    end
    return res
  end
  local total = 0
  for p = 0, deg do
    if cs[p] and cs[p] ~= 0 then total = total + cs[p] * (F(p, hi) - F(p, lo - 1)) end
  end
  return total
end

-- 数列 u_j = P(j) r^j (P は多項式) を見つけ、Σ_{j=0}^{m} u_j = r^{m+1} R(m) - R(-1) の R (文字 "\1n" の多項式) と r を返す
function P.geo_fit(u)
  local qs = s_sym("\1q")
  for d = 0, 5 do
    local expr = 0
    for j = 0, d + 1 do
      local b = 1
      for t = 1, j do b = b * (d + 2 - t) // t end
      expr = expr + b * u[j] * s_pow(qs, d + 1 - j) * ((d + 1 - j) % 2 == 1 and -1 or 1)
    end
    local roots = isS(expr) and solve_exact(expr, "\1q") or nil
    for _, r in ipairs(roots or {}) do
      if exact(r) and r ~= 0 and r ~= 1 then
        local ok = true
        for k = 0, 13 - d - 1 do
          local acc = 0
          for j = 0, d + 1 do
            local b = 1
            for t = 1, j do b = b * (d + 2 - t) // t end
            acc = acc + b * u[k + j] * (r ^ (d + 1 - j)) * (((d + 1 - j) % 2 == 1) and -1 or 1)
          end
          if acc ~= 0 then ok = false; break end
        end
        if ok then
          local pv = {}
          for j = 0, d do pv[j] = gdiv(u[j], r ^ j) end
          local ns = s_sym("\1n")
          local diff, dd, Pn, binom, fact = {}, {}, 0, 1, 1
          for j = 0, d do diff[j] = pv[j] end
          for j = 0, d do
            dd[j] = diff[0]
            for i = 0, d - j - 1 do diff[i] = diff[i + 1] - diff[i] end
          end
          for j = 0, d do
            if j > 0 then binom = binom * (ns - (j - 1)); fact = fact * j end
            Pn = Pn + gdiv(dd[j], fact) * binom
          end
          local names, Rn, Rm = {}, 0, 0
          for i = 0, d do
            names[i + 1] = "\1rho" .. i
            local rs = s_sym(names[i + 1])
            Rn = Rn + rs * s_pow(ns, i)
            Rm = Rm + rs * s_pow(ns - 1, i)
          end
          local cs, deg = poly_coeffs(r * Rn - Rm - Pn, "\1n")
          local eqs = {}
          for e = 0, deg do eqs[#eqs + 1] = cs[e] or 0 end
          local sols = P.solve_system(eqs, names, false)
          if #sols ~= 1 then return nil end
          local Rsol = 0
          for i = 0, d do Rsol = Rsol + sols[1][names[i + 1]] * s_pow(ns, i) end
          return r, Rsol
        end
      end
    end
  end
  return nil
end

-- 上端が文字の等比型の和: Σ_{k=lo}^{hi} P(k) r^k
function P.geo_sum(n, env, lo, hi)
  if isS(lo) then error("下端は数にしてください") end
  lo = val(lo)
  local loc = setmetatable({}, { __index = env })
  local u = {}
  for j = 0, 13 do
    loc[n.var] = lo + j
    local t = ev(n.body, loc)
    if not exact(t) then error("この和は記号的には計算できません") end
    u[j] = t
  end
  local r, R = P.geo_fit(u)
  if not r or tofloat(r) <= 0 then error("この和は記号的には計算できません (多項式 × 正の等比数列だけ)") end
  local m = hi - lo
  local key = "ln(" .. tostring(r) .. ")"
  ATOM[key] = { kind = "fn", name = "ln", arg = r }
  local lnr = s_norm({ [key] = { c = 1, m = { [key] = 1 } } })
  local pw = s_fn("exp", (m + 1) * lnr)
  return pw * s_subs(R, { ["\1n"] = m }) - s_subs(R, { ["\1n"] = -1 })
end

-- 無限和: (多項式) × q^k (|q| < 1) は閉じた式、1/k^2, 1/k^4, 1/k^6 は π のべき
function P.inf_sum(n, env, lo)
  lo = val(lo)
  local loc = setmetatable({}, { __index = env })
  local function term(k) loc[n.var] = k; return ev(n.body, loc) end
  -- ゼータ値 ζ(2n) = (-1)^(n+1) B_2n 2^(2n-1) π^(2n) / (2n)!
  if lo >= 1 then
    local B = { [0] = 1 }
    for m = 1, 24 do
      local acc, binom = 0, 1
      for k = 0, m - 1 do
        acc = acc + binom * B[k]
        binom = binom * (m + 1 - k) // (k + 1)
      end
      B[m] = gdiv(-acc, m + 1)
    end
    local zeta = {}
    for nn = 1, 10 do
      local fct = 1
      for t = 2, 2 * nn do fct = fct * t end
      zeta[2 * nn] = ((nn % 2 == 1) and 1 or -1) * B[2 * nn] * (1 << (2 * nn - 1)) / fct
    end
    for p, c in pairs(zeta) do
      local match = true
      for j = 0, 5 do
        local k = lo + j
        local t = term(k)
        local kp = 1
        for _ = 1, p do kp = kp * k end
        if not (exact(t) and t * kp == 1) then match = false; break end
      end
      if match then
        local res = c * s_pow(s_sym("pi"), p)
        for k = 1, lo - 1 do local kp = 1; for _ = 1, p do kp = kp * k end; res = res - mkq(1, kp) end
        return res
      end
    end
  end
  -- 有理式の和 (部分分数に分けて、望遠鏡和・調和数・ζ(2) に)
  do
    local okb, bodyS = pcall(function()
      local lc = setmetatable({ [n.var] = s_sym(n.var) }, { __index = env })
      return ev(n.body, lc)
    end)
    if okb and isS(bodyS) then
      P._ratparts = true
      local okp, parts = pcall(rat_int, bodyS, n.var)
      P._ratparts = false
      if okp and type(parts) == "table" and parts.slots then
        local sumA1, tot, good = 0, 0, true
        local function H(m, pw) local r = 0; for t = 1, m do r = r + mkq(1, (pw == 2) and t * t or t) end; return r end
        for _, sl in ipairs(parts.slots) do
          local fc = parts.facs[sl.fi]
          if fc.d ~= 1 then good = false; break end
          local a1, b1 = fc.cf[1], fc.cf[0] or 0
          local sh = gdiv(b1, a1)
          local Bc = parts.sol[sl.B]
          if not isint(sh) or lo + sh - 1 < 0 or isS(Bc) then good = false; break end
          if sl.j == 1 then
            local A = gdiv(Bc, a1)
            sumA1 = sumA1 + A
            tot = tot - A * H(lo + sh - 1, 1)
          elseif sl.j == 2 then
            local A = gdiv(Bc, a1 * a1)
            tot = tot + A * (mkq(1, 6) * s_pow(s_sym("pi"), 2) - H(lo + sh - 1, 2))
          else good = false; break end
        end
        if good and sumA1 == 0 then return tot end
      end
    end
  end
  -- 多項式 × 等比数列
  local u = {}
  for j = 0, 13 do
    local t = term(lo + j)
    if not exact(t) then error("この無限和は計算できません (厳密な数の列だけ)") end
    u[j] = t
  end
  local qs = s_sym("\1q")
  for d = 0, 5 do
    local expr = 0
    for j = 0, d + 1 do
      local b = 1
      for t = 1, j do b = b * (d + 2 - t) // t end          -- C(d+1, j)
      expr = expr + b * u[j] * s_pow(qs, d + 1 - j) * ((d + 1 - j) % 2 == 1 and -1 or 1)
    end
    local roots = isS(expr) and solve_exact(expr, "\1q") or nil
    for _, r in ipairs(roots or {}) do
      if exact(r) and r ~= 0 then
        local ok = true
        for k = 0, 13 - d - 1 do
          local acc = 0
          for j = 0, d + 1 do
            local b = 1
            for t = 1, j do b = b * (d + 2 - t) // t end
            acc = acc + b * u[k + j] * (r ^ (d + 1 - j)) * (((d + 1 - j) % 2 == 1) and -1 or 1)
          end
          if acc ~= 0 then ok = false; break end
        end
        if ok then
          if math.abs(tofloat(r)) >= 1 then error("この無限和は発散します") end
          local pv = {}
          for j = 0, d do pv[j] = gdiv(u[j], r ^ j) end
          local ns = s_sym("\1n")
          local Pn, diff, binom = 0, {}, 1
          for j = 0, d do diff[j] = pv[j] end
          local dd = {}
          for j = 0, d do
            dd[j] = diff[0]
            for i = 0, d - j - 1 do diff[i] = diff[i + 1] - diff[i] end
          end
          local fact = 1
          for j = 0, d do
            if j > 0 then binom = binom * (ns - (j - 1)); fact = fact * j end
            Pn = Pn + gdiv(dd[j], fact) * binom
          end
          local names, Rn, Rm = {}, 0, 0
          for i = 0, d do
            names[i + 1] = "\1rho" .. i
            local rs = s_sym(names[i + 1])
            Rn = Rn + rs * s_pow(ns, i)
            Rm = Rm + rs * s_pow(ns - 1, i)
          end
          local E = r * Rn - Rm - Pn
          local cs, deg = poly_coeffs(E, "\1n")
          local eqs = {}
          for e = 0, deg do eqs[#eqs + 1] = cs[e] or 0 end
          local sols = P.solve_system(eqs, names, false)
          if #sols ~= 1 then error("この無限和は計算できません") end
          local Rm1 = 0
          for i = 0, d do Rm1 = Rm1 + sols[1][names[i + 1]] * ((-1) ^ i) end
          return tidy(-Rm1)
        end
      end
    end
  end
  error("この無限和は計算できません")
end

-- 変数分離形 y' = f(x) g(y): ∫dy/g = ∫f dx + C を、対数・逆正接の形なら y について解く
function P.separable(E, x, ics)
  local Y0, Y1 = "\1Y0", "\1Y1"
  local c1s, d1 = poly_coeffs(E, Y1)
  if not c1s or d1 ~= 1 then return nil end
  local a = c1s[1]
  if depends(a, Y0) then return nil end
  local ai = isS(a) and s_pow(a, -1) or gdiv(1, a)
  local Fxy = -(c1s[0] or 0) * ai
  local cs, deg = poly_coeffs(Fxy, Y0)
  if not cs then return nil end
  local fx
  for e = 0, deg do if cs[e] and cs[e] ~= 0 then fx = cs[e]; break end end
  if not fx then return nil end
  local ys = s_sym(Y0)
  local gy = 0
  for e = 0, deg do
    local ce = cs[e]
    if ce and ce ~= 0 then
      local rr = numval(s_subs(ce, { [x] = 1.37 })) / numval(s_subs(fx, { [x] = 1.37 }))
      gy = gy + tidy(rr) * s_pow(ys, e)
    end
  end
  if Fxy - fx * gy ~= 0 then return nil end
  local Gy = s_int(s_pow(gy, -1), Y0)
  local Fi = s_int(fx, x)
  if not isS(Gy) then return nil end
  local lns, ats = {}, {}
  for _, term in pairs(Gy.t) do
    local only, cnt = nil, 0
    for ak, ex in pairs(term.m) do only = ak; cnt = cnt + 1 end
    local at = only and ATOM[only]
    if cnt ~= 1 or not at or at.kind ~= "fn" or term.m[only] ~= 1 then return nil end
    if at.name == "ln" then lns[#lns + 1] = { k = term.c, h = at.arg }
    elseif at.name == "arctan" then ats[#ats + 1] = { k = term.c, h = at.arg }
    else return nil end
  end
  local Csym = s_sym("C_1")
  local Cv = Csym
  if #ics == 1 and ics[1].order == 0 then
    local y0 = tofloat(val(ics[1].v))
    Cv = tidy(numval(s_subs(Gy, { [Y0] = y0 })) - numval(s_subs(Fi, { [x] = ics[1].x0 })))
  elseif #ics > 0 then return nil end
  local T = Fi + Cv
  local function lin(h)
    local c, d = poly_coeffs(h, Y0)
    if not c or d ~= 1 or isS(c[1]) then return nil end
    return c[1], c[0] or 0
  end
  if #lns == 1 and #ats == 0 then
    local al, be = lin(lns[1].h)
    if not al then return nil end
    return gdiv(s_fn("exp", gdiv(1, lns[1].k) * T) - be, al)
  elseif #lns == 2 and #ats == 0 and lns[1].k == -lns[2].k then
    local a1, b1 = lin(lns[1].h)
    local a2, b2 = lin(lns[2].h)
    if not a1 or not a2 then return nil end
    local Ex = s_fn("exp", gdiv(1, lns[1].k) * T)
    return (b2 * Ex - b1) * s_pow(a1 - a2 * Ex, -1)
  elseif #ats == 1 and #lns == 0 then
    local al, be = lin(ats[1].h)
    if not al then return nil end
    return gdiv(s_fn("tan", gdiv(1, ats[1].k) * T) - be, al)
  end
  return nil
end

-- オイラー型 a x^2 y'' + b x y' + c y = 0
function P.euler(E, x, ics)
  if #ics > 0 then return nil end
  local c2, c1, c0 = s_D(E, "\1Y2"), s_D(E, "\1Y1"), s_D(E, "\1Y0")
  local zero = { ["\1Y0"] = 0, ["\1Y1"] = 0, ["\1Y2"] = 0 }
  if s_subs(E, zero) ~= 0 then return nil end
  local function coef(s, k)
    local cs, d = poly_coeffs(s, x)
    if not cs or d ~= k then return nil end
    for e = 0, d - 1 do if (cs[e] or 0) ~= 0 then return nil end end
    if isS(cs[d]) then return nil end
    return cs[d]
  end
  local a, b = coef(c2, 2), coef(c1, 1)
  local c = isS(c0) and nil or c0
  if not a or not b or c == nil then return nil end
  local xs = s_sym(x)
  local ind = a * s_pow(s_sym("\1r"), 2) + (b - a) * s_sym("\1r") + c
  local old = P.cxsym
  P.cxsym = true
  local rs = isS(ind) and solve_exact(ind, "\1r") or nil
  P.cxsym = old
  if not rs then return nil end
  local function xp(r)
    if isS(r) then return s_fn("exp", r * s_fn("ln", xs)) end
    return s_pow(xs, r)
  end
  local C1, C2 = s_sym("C_1"), s_sym("C_2")
  local same = #rs == 1 or (#rs == 2 and tostring(isS(rs[1]) and skey(rs[1]) or rs[1]) == tostring(isS(rs[2]) and skey(rs[2]) or rs[2]))
  if same then return xp(rs[1]) * (C1 + C2 * s_fn("ln", xs)) end
  if CX.has(rs[1]) then
    local al, be = CX.split(rs[1])
    if tofloat(numval(be)) < 0 then be = -be end
    return xp(al) * (C1 * s_fn("cos", be * s_fn("ln", xs)) + C2 * s_fn("sin", be * s_fn("ln", xs)))
  end
  return C1 * xp(rs[1]) + C2 * xp(rs[2])
end

-- 1 階の方程式 (変数係数の線形 / ベルヌーイ型): E = 0 (E は \1Y0 = y, \1Y1 = y' の式)
function P.first_order(E, x, ics)
  local Y0, Y1 = "\1Y0", "\1Y1"
  local c1s, d1 = poly_coeffs(E, Y1)
  if not c1s or d1 ~= 1 then return nil end
  local a = c1s[1]
  if depends(a, Y0) or depends(a, Y1) then return nil end
  local cs = poly_coeffs(c1s[0] or 0, Y0)
  if not cs then return nil end
  local m
  for e in pairs(cs) do if e ~= 0 and e ~= 1 then if m then return nil end; m = e end end
  local function inv(z) if isS(z) then return s_pow(z, -1) end; return gdiv(1, z) end
  local ai = inv(a)
  local p, q = (cs[1] or 0) * ai, -(cs[0] or 0) * ai
  local r = m and (-cs[m] * ai) or 0
  local pp, qq = p, q
  if m then
    if q ~= 0 then return nil end
    pp, qq = (1 - m) * p, (1 - m) * r
  end
  local xs = s_sym(x)
  local ok, mu, mui, I = pcall(function()
    local Pint = s_int(pp, x)
    local cpow, rest_ = 0, 0
    if isS(Pint) then
      for key, term in pairs(Pint.t) do
        local only, at = nil, nil
        for ak in pairs(term.m) do only = ak; at = ATOM[ak] end
        if at and at.kind == "fn" and at.name == "ln" and term.m[only] == 1 and next(term.m, only) == nil and next(term.m) == only then
          cpow = cpow + term.c
        else rest_ = rest_ + s_norm({ [key] = { c = term.c, m = term.m } }) end
      end
    else rest_ = Pint end
    local mu_, mui_ = s_pow(xs, cpow), s_pow(xs, -cpow)
    if rest_ ~= 0 then mu_ = mu_ * s_fn("exp", rest_); mui_ = mui_ * s_fn("exp", -rest_) end
    return mu_, mui_, s_int(mu_ * qq, x)
  end)
  if not ok then return nil end
  local Cv = s_sym("C_1")
  if #ics == 1 and ics[1].order == 0 then
    local y0 = tofloat(val(ics[1].v))
    local v0 = m and y0 ^ (1 - m) or y0
    local mu0 = numval(s_subs(mu, { [x] = ics[1].x0 }))
    local I0 = numval(s_subs(I, { [x] = ics[1].x0 }))
    Cv = tidy(v0 * mu0 - I0)
  elseif #ics > 0 then return nil end
  -- exp(a) exp(b) → exp(a+b) にまとめる
  local function merge(s)
    if not isS(s) then return s end
    local res = 0
    for _, term in pairs(s.t) do
      local rest, sum_ = {}, 0
      for ak, e in pairs(term.m) do
        local at = ATOM[ak]
        if at and at.kind == "fn" and at.name == "exp" and isint(e) then sum_ = sum_ + e * at.arg else rest[ak] = e end
      end
      local piece = s_norm({ [mono_key(rest)] = { c = term.c, m = rest } })
      if sum_ ~= 0 then piece = piece * s_fn("exp", sum_) end
      res = res + piece
    end
    return res
  end
  local V = merge(mui * (I + Cv))
  if m then return s_pow(V, mkq(1, 1 - m)) end
  return V
end

function P.solve_ode(kind, n, env)
  local fn = n.args[2]
  if fn.k ~= "app" or not fn.args[1] then error(kind .. "(方程式, y(x)) の形で書いてください") end
  local name, var = fn.name, fn.args[1].name
  local items = (n.args[1].k == "list") and n.args[1] or { n.args[1] }
  local odes, ics = {}, {}
  for _, it in ipairs(items) do
    if it.k ~= "cmp" then error("方程式は 左辺 = 右辺 の形で書いてください") end
    local l = it[1]
    if l.k == "app" and l.name == name and l.args[1] and not (l.args[1].k == "var" and l.args[1].name == var) then
      ics[#ics + 1] = { order = l.primes or 0, x0 = tofloat(val(ev(l.args[1], env))), v = ev(it[2], env) }
    else odes[#odes + 1] = it end
  end
  if #odes ~= 1 then error("微分方程式は 1 本だけ指定してください") end
  local ode = odes[1]
  local maxorder = 0
  local function scan(t)
    if type(t) ~= "table" then return end
    if t.k == "app" and t.name == name then maxorder = math.max(maxorder, t.primes or 0) end
    for _, v in pairs(t) do if type(v) == "table" then scan(v) end end
  end
  scan(ode)
  if maxorder == 0 then error("微分方程式に " .. name .. "'(" .. var .. ") が含まれていません") end
  local N = maxorder

  if kind == "ndsolve" then
    local lo, hi = tofloat(val(ev(n.args[3], env))), tofloat(val(ev(n.args[4], env)))
    local init = {}
    for k = 0, N - 1 do
      local found
      for _, c in ipairs(ics) do if c.order == k then found = c end end
      if not found then error("初期条件が足りません (" .. k .. " 階)") end
      init[k + 1] = tofloat(val(found.v))
    end
    local function accel(t, st)
      local loc = setmetatable({ [var] = t }, { __index = env })
      local function E(yn)
        P.ode = { name = name, get = function(k) if k < N then return st[k + 1] end; return yn end }
        local ok, a = pcall(ev, ode[1], loc)
        local ok2, b = pcall(ev, ode[2], loc)
        P.ode = nil
        if not ok then error(a, 0) end
        if not ok2 then error(b, 0) end
        return tofloat(val(a)) - tofloat(val(b))
      end
      local e0, e1 = E(0), E(1)
      return -e0 / (e1 - e0)
    end
    local function f(t, st)
      local d = {}
      for i = 1, N - 1 do d[i] = st[i + 1] end
      d[N] = accel(t, st)
      return d
    end
    local steps = math.max(2000, math.ceil((hi - lo) * 200))
    local h = (hi - lo) / steps
    local ts, ys, st = { lo }, { init[1] }, init
    local t = lo
    for s = 1, steps do
      local function add(a, b, c) local r = {}; for i = 1, N do r[i] = a[i] + b[i] * c end; return r end
      local k1 = f(t, st)
      local k2 = f(t + h / 2, add(st, k1, h / 2))
      local k3 = f(t + h / 2, add(st, k2, h / 2))
      local k4 = f(t + h, add(st, k3, h))
      local nx = {}
      for i = 1, N do nx[i] = st[i] + h / 6 * (k1[i] + 2 * k2[i] + 2 * k3[i] + k4[i]) end
      st, t = nx, lo + s * h
      ts[s + 1], ys[s + 1] = t, st[1]
    end
    F[name] = { params = { var }, native = function(x)
      x = tofloat(val(x))
      if x <= lo then return ys[1] end
      if x >= hi then return ys[#ys] end
      local i = math.floor((x - lo) / h) + 1
      local w = (x - ts[i]) / h
      return ys[i] * (1 - w) + ys[i + 1] * w
    end }
    return nil
  end

  -- dsolve: 定数係数の線形方程式 c_n y^(n) + ... + c_0 y = F(x)
  local old_sym, old_exact, old_cx = P.sym, P.exact, P.cxsym
  P.sym, P.exact, P.cxsym = true, true, false
  local ok, res = pcall(function()
    P.ode = { name = name, get = function(k) return s_sym("\1Y" .. k) end }
    local loc = setmetatable({ [var] = s_sym(var) }, { __index = env })
    local E = ev(ode[1], loc) - ev(ode[2], loc)
    P.ode = nil
    local zero, cs = {}, {}
    for k = 0, N do zero["\1Y" .. k] = 0 end
    local Fx = -s_subs(E, zero)
    for k = 0, N do
      local c = s_D(E, "\1Y" .. k)
      if isS(c) then
        local fo = false
        if N == 1 then
          fo = P.first_order(E, var, ics)
          if not fo then local okk, r = pcall(P.separable, E, var, ics); if okk then fo = r end end
        elseif N == 2 then fo = P.euler(E, var, ics) end
        if fo then return fo end
        error("定数係数の線形な方程式、または 1 階の線形・ベルヌーイ型だけ解けます")
      end
      cs[k] = c
    end
    local s0 = nil
    for k = 0, N do if cs[k] ~= 0 then s0 = k; break end end
    if not s0 then error("方程式が自明です") end
    local xs = s_sym(var)
    -- 特性方程式の根
    local roots = {}                                  -- { re =, im =, mult = }
    local function addroot(re, im, mult)
      local nre, nim = tofloat(numval(re)), (im ~= 0) and tofloat(numval(im)) or 0
      for _, r in ipairs(roots) do
        if math.abs(r.nre - nre) < 1e-7 and math.abs(r.nim - nim) < 1e-7 then r.mult = r.mult + mult; return end
      end
      roots[#roots + 1] = { re = re, im = im, nre = nre, nim = nim, mult = mult }
    end
    if s0 > 0 then addroot(0, 0, s0) end
    local d = N - s0
    local rv = {}
    if d == 1 then rv = { gdiv(-cs[s0], cs[s0 + 1]) }
    elseif d == 2 then
      local rs = s_sym("\1r")
      rv = solve_exact(cs[s0] + cs[s0 + 1] * rs + cs[s0 + 2] * rs ^ 2, "\1r")
    elseif d > 2 then
      local q = {}
      for j = s0, N do q[j - s0] = tofloat(cs[j]) end
      rv = poly_roots(q, d)
    end
    for _, r in ipairs(rv) do
      r = tidy(r)
      if isC(r) then
        if r.im > 0 then addroot(r.re, r.im, 1) elseif r.im == 0 then addroot(r.re, 0, 1) else addroot(r.re, -r.im, 0) end
      else addroot(r, 0, 1) end
    end
    local basis = {}
    for _, r in ipairs(roots) do
      if r.mult > 0 then
        for i = 0, r.mult - 1 do
          local pw = s_pow(xs, i)
          local ex = s_fn("exp", r.re * xs)
          if r.im == 0 then basis[#basis + 1] = pw * ex
          else
            basis[#basis + 1] = pw * ex * s_fn("cos", r.im * xs)
            basis[#basis + 1] = pw * ex * s_fn("sin", r.im * xs)
          end
        end
      end
    end
    if #basis ~= N then error("特性方程式の根を求められませんでした") end
    -- 特殊解 (未定係数法: 多項式・指数・三角関数の強制項)
    local yp = 0
    local function Pn(z, r)                           -- r 階微分した特性多項式を z で評価
      local acc = C(0, 0)
      for j = r, N do
        local ff = 1
        for t = 0, r - 1 do ff = ff * (j - t) end
        acc = acc + toC(tofloat(cs[j]) * ff) * toC(z) ^ (j - r)
      end
      return acc
    end
    local polyk, trig = {}, {}
    local M = -1
    local fterms = {}
    if isS(Fx) then for _, term in pairs(Fx.t) do fterms[#fterms + 1] = term end
    elseif Fx ~= 0 then fterms[1] = { c = Fx, m = {} } end
    for _, term in ipairs(fterms) do
      local m, kk, fnat, fne = 0, term.c, nil, nil
      local restm = {}
      for a, e in pairs(term.m) do
        local at = ATOM[a]
        if a == var then m = e
        elseif at and at.kind == "fn" and depends(at.arg, var) then fnat = at
        else restm[a] = e end
      end
      local k = s_norm({ [mono_key(restm)] = { c = term.c, m = restm } })
      if not fnat then
        if not isint(m) or m < 0 then error("強制項の形が未対応です") end
        polyk[m] = (polyk[m] or 0) + k
        if m > M then M = m end
      else
        local a = s_D(fnat.arg, var)
        if isS(a) or m ~= 0 or isS(k) then error("強制項の形が未対応です") end
        local aval = tofloat(a)
        if fnat.name == "exp" then
          local rr = 0
          while math.abs(Pn(aval, rr).re) < 1e-12 and rr <= N do rr = rr + 1 end
          local den = Pn(aval, rr).re
          yp = yp + gdiv(k, tidy(den)) * s_pow(xs, rr) * s_fn("exp", a * xs)
        else
          local key = tostring(aval)
          trig[key] = trig[key] or { w = aval, A = 0, B = 0 }
          if fnat.name == "cos" then trig[key].A = trig[key].A + k elseif fnat.name == "sin" then trig[key].B = trig[key].B + k
          else error("強制項の形が未対応です") end
        end
      end
    end
    if M >= 0 then
      local av = {}
      local function fall(a, b) local r = 1; for t = 0, b - 1 do r = r * (a - t) end; return r end
      for p = M, 0, -1 do
        local rhs = polyk[p] or 0
        for i = p + 1, M do
          local j = s0 + i - p
          if j <= N then rhs = rhs - av[i] * cs[j] * fall(s0 + i, j) end
        end
        av[p] = gdiv(rhs, cs[s0] * fall(s0 + p, s0))
        yp = yp + av[p] * s_pow(xs, s0 + p)
      end
    end
    for _, tg in pairs(trig) do
      local w = tg.w
      local r = 0
      while Pn(C(0, w), r).re ^ 2 + Pn(C(0, w), r).im ^ 2 < 1e-24 and r <= N do r = r + 1 end
      local Z = (C(tofloat(tg.A), -tofloat(tg.B))) / Pn(C(0, w), r)
      local u, v = tidy(Z.re), tidy(Z.im)
      local wt = tidy(w) * xs
      yp = yp + s_pow(xs, r) * (u * s_fn("cos", wt) - v * s_fn("sin", wt))
    end
    -- 初期条件
    local sol
    if #ics > 0 then
      if #ics ~= N then error("初期条件の個数が方程式の階数 (" .. N .. ") と合いません") end
      local rows, rhs = {}, {}
      for qi, ic in ipairs(ics) do
        local row = {}
        for bi, b in ipairs(basis) do
          local dq = b
          for _ = 1, ic.order do dq = s_D(dq, var) end
          row[bi] = numval(s_subs(dq, { [var] = ic.x0 }))
        end
        local ypq = yp
        for _ = 1, ic.order do ypq = s_D(ypq, var) end
        rows[qi] = row
        rhs[qi] = { tofloat(val(ic.v)) - numval(s_subs(ypq, { [var] = ic.x0 })) }
      end
      local Cm = mat_inverse(mk_mat(rows)) * mk_mat(rhs)
      sol = yp
      for bi, b in ipairs(basis) do sol = sol + tidy(Cm.rows[bi][1]) * b end
    else
      sol = yp
      for bi, b in ipairs(basis) do sol = sol + s_sym("C_" .. bi) * b end
    end
    return sol
  end)
  P.ode = nil
  P.sym, P.exact, P.cxsym = old_sym, old_exact, old_cx
  if not ok then error(tostring(res):gsub("^.-:%d+: ", ""), 0) end
  return { { __rule = true, var = name, lhs = name .. "(" .. var .. ")", val = res } }
end

-- 作図 (改訂版): 文字式・リスト・ODE の解も描ける。bare=true なら center で包まない (アニメの1コマ用)
function P.plot_app(name, n, env, bare)
  local o, pos = {}, {}
  for _, a in ipairs(n.args) do
    if a.k == "cmp" and a.op == "=" and a[1].k == "str" then o[a[1].v] = ev(a[2], env) else pos[#pos + 1] = a end
  end
  local ao = {}
  if type(o.yrange) == "table" then ao.ymin, ao.ymax = tofloat(val(o.yrange[1])), tofloat(val(o.yrange[2])) end
  if type(o.xrange) == "table" then ao.xmin, ao.xmax = tofloat(val(o.xrange[1])), tofloat(val(o.xrange[2])) end
  if type(o.labels) == "table" then ao.xlabel, ao.ylabel = label_text(o.labels[1] or ""), label_text(o.labels[2] or "") end
  if o.title then ao.title = esc_text(tostring(o.title)) end
  local styles = {}
  if type(o.style) == "table" then for i, s in ipairs(o.style) do styles[i] = s end elseif o.style then styles[1] = o.style end
  local names = {}
  if type(o.legend) == "table" then for i, s in ipairs(o.legend) do names[i] = label_text(s) end ao.legend = 1 end
  local function wrap(inner)
    local fig = "\\begin{tikzpicture}\\begin{axis}[" .. inner .. "\\end{axis}\\end{tikzpicture}"
    if bare then return fig end                           -- アニメの 1 コマは pgfplots のまま
    return "\\begin{center}" .. P.gpfig(fig) .. "\\end{center}"
  end
  local function pick(y, idx, var, t)
    if type(y) == "table" and getmetatable(y) == nil and idx then y = y[idx] end
    if type(y) == "table" and y.__rule then y = y.val end
    if isS(y) then local ok, r = pcall(s_num, y, { [var] = t }); y = ok and r or nil end
    if y == nil then return nil end
    local ok, f = pcall(function() return tofloat(val(y)) end)
    return ok and type(f) == "number" and f or nil
  end
  local function sample(tree, var, lo, hi, nn, loc, idx)
    local pts = {}
    for i = 0, nn do
      local t = lo + (hi - lo) * i / nn
      loc[var] = t
      local ok, y = pcall(ev, tree, loc)
      y = ok and pick(y, idx, var, t) or nil
      pts[#pts + 1] = { t, y or 0 / 0 }
    end
    return pts
  end
  local out, series_n = {}, 0
  local function add_series(pts, marks)
    series_n = series_n + 1
    local si = series_n
    local coords = {}
    for _, p in ipairs(pts) do coords[#coords + 1] = "(" .. num_s(p[1]) .. "," .. num_s(p[2]) .. ")" end
    local color = PALETTE[(si - 1) % #PALETTE + 1]
    local st
    if marks then st = "only marks,mark=*,mark size=1.2pt," .. (styles[si] and style_pgf(styles[si], "black") or color)
    else st = styles[si] and style_pgf(styles[si], "black") or (color .. ",thick"); st = st .. ",no marks" end
    out[#out + 1] = "\\addplot[" .. st .. "] coordinates {" .. table.concat(coords, " ") .. "};"
    if names[si] then out[#out + 1] = "\\addlegendentry{" .. names[si] .. "}" end
  end
  local nn = 200
  local loc = setmetatable({}, { __index = env })
  local function numarg(i) return tofloat(val(ev(pos[i], env))) end
  if name == "plot" then
    local var = pos[2].name
    local lo, hi = numarg(3), numarg(4)
    local trees = (pos[1].k == "list") and { table.unpack(pos[1]) } or { pos[1] }
    for _, tree in ipairs(trees) do
      loc[var] = lo
      local okp, probe = pcall(ev, tree, loc)
      if okp and type(probe) == "table" and getmetatable(probe) == nil then
        for j = 1, #probe do add_series(sample(tree, var, lo, hi, nn, loc, j), false) end
      else add_series(sample(tree, var, lo, hi, nn, loc), false) end
    end
  elseif name == "parametricplot" then
    local var = pos[2].name
    local lo, hi = numarg(3), numarg(4)
    local groups = {}
    if pos[1].k == "list" and pos[1][1] and pos[1][1].k == "list" then for _, g in ipairs(pos[1]) do groups[#groups + 1] = g end
    else groups[1] = pos[1] end
    for _, g in ipairs(groups) do
      local fx, fy = sample(g[1], var, lo, hi, nn, loc), sample(g[2], var, lo, hi, nn, loc)
      local pts = {}
      for i = 1, #fx do pts[i] = { fx[i][2], fy[i][2] } end
      add_series(pts, false)
    end
  elseif name == "listplot" then
    local data = ev(pos[1], env)
    local pts = {}
    for i, d in ipairs(data) do
      if type(d) == "table" and getmetatable(d) == nil then pts[i] = { tofloat(val(d[1])), tofloat(val(d[2])) } else pts[i] = { i, tofloat(val(d)) } end
    end
    add_series(pts, not o.joined)
  elseif name == "points" then                       -- points(座標のリスト, 色, 座標のリスト, 色, ...): 点だけの図 (アニメの1コマ)
    local i = 1
    while pos[i] do
      local data = ev(pos[i], env)
      local color = pos[i + 1] and pos[i + 1].k == "var" and pos[i + 1].name or "black"
      local coords = {}
      for _, d in ipairs(data) do coords[#coords + 1] = "(" .. num_s(tofloat(val(d[1]))) .. "," .. num_s(tofloat(val(d[2]))) .. ")" end
      out[#out + 1] = "\\addplot[only marks,mark=*,mark size=2pt," .. color .. "] coordinates {" .. table.concat(coords, " ") .. "};"
      series_n = series_n + 1
      i = i + 2
    end
    ao.legend = nil
  elseif name == "contourplot" then                  -- 濃淡図 (等高線の代わりにカラーマップ)
    local xv, yv = pos[2].name, pos[5].name
    local x0, x1, y0, y1 = numarg(3), numarg(4), numarg(6), numarg(7)
    local g = 40
    local pts = {}
    local lc = setmetatable({}, { __index = env })
    for j = 0, g do
      for i = 0, g do
        local x, y = x0 + (x1 - x0) * i / g, y0 + (y1 - y0) * j / g
        lc[xv], lc[yv] = x, y
        local ok, z = pcall(ev, pos[1], lc)
        z = ok and pick(z, nil, xv, x) or 0 / 0
        pts[#pts + 1] = "(" .. num_s(x) .. "," .. num_s(y) .. "," .. num_s(z) .. ")"
      end
    end
    local extra = "view={0}{90},colorbar,colormap/viridis"
    if type(o.zrange) == "table" then extra = extra .. ",point meta min=" .. num_s(tofloat(val(o.zrange[1]))) .. ",point meta max=" .. num_s(tofloat(val(o.zrange[2]))) end
    ao.legend = nil
    return wrap(axis_options(ao, 1, extra .. ",mesh/cols=" .. (g + 1)) .. "]\\addplot3[surf,shader=interp] coordinates {" .. table.concat(pts, " ") .. "};")
  elseif name == "plot3d" or name == "contourplot3d" then   -- plot3d(式, x, 始, 終, y, 始, 終): 曲面。contourplot3d は等高線つき
    local xv, yv = pos[2].name, pos[5].name
    local x0, x1, y0, y1 = numarg(3), numarg(4), numarg(6), numarg(7)
    local g = 30
    local zs, zlo, zhi = {}, math.huge, -math.huge
    local lc = setmetatable({}, { __index = env })
    for j = 0, g do
      zs[j] = {}
      for i = 0, g do
        local x, y = x0 + (x1 - x0) * i / g, y0 + (y1 - y0) * j / g
        lc[xv], lc[yv] = x, y
        local ok, z = pcall(ev, pos[1], lc)
        z = ok and pick(z, nil, xv, x) or nil
        if z ~= nil and z == z and math.abs(z) < 1e30 then zlo = math.min(zlo, z); zhi = math.max(zhi, z) else z = 0 / 0 end
        zs[j][i] = z
      end
    end
    if type(o.zrange) == "table" then zlo, zhi = tofloat(val(o.zrange[1])), tofloat(val(o.zrange[2])) end
    local pts = {}
    for j = 0, g do
      for i = 0, g do
        pts[#pts + 1] = "(" .. num_s(x0 + (x1 - x0) * i / g) .. "," .. num_s(y0 + (y1 - y0) * j / g) .. "," .. num_s(zs[j][i]) .. ")"
      end
    end
    local extra = "view={-35}{30},colormap/viridis,colorbar,point meta min=" .. num_s(zlo) .. ",point meta max=" .. num_s(zhi)
    if type(o.labels) == "table" and o.labels[3] then extra = extra .. ",zlabel={" .. label_text(o.labels[3]) .. "}" end
    local body = "\\addplot3[surf,shader=" .. ((name == "plot3d") and "faceted interp" or "interp") .. ",mesh/cols=" .. (g + 1) .. "] coordinates {" .. table.concat(pts, " ") .. "};"
    if name == "contourplot3d" and zhi > zlo then
      local nl = 10
      local segs = {}
      for L = 1, nl - 1 do
        local lev = zlo + (zhi - zlo) * L / nl
        for j = 0, g - 1 do
          for i = 0, g - 1 do
            local cx = { { i, j }, { i + 1, j }, { i + 1, j + 1 }, { i, j + 1 } }
            local pt = {}
            for e = 1, 4 do
              local a, b = cx[e], cx[e % 4 + 1]
              local za, zb = zs[a[2]][a[1]], zs[b[2]][b[1]]
              if za == za and zb == zb and ((za - lev) * (zb - lev) < 0) then
                local t = (lev - za) / (zb - za)
                pt[#pt + 1] = { x0 + (x1 - x0) * (a[1] + t * (b[1] - a[1])) / g, y0 + (y1 - y0) * (a[2] + t * (b[2] - a[2])) / g }
              end
            end
            if #pt >= 2 then
              segs[#segs + 1] = "\\addplot3[black,thin,no marks] coordinates {(" .. num_s(pt[1][1]) .. "," .. num_s(pt[1][2]) .. "," .. num_s(lev) .. ") (" .. num_s(pt[2][1]) .. "," .. num_s(pt[2][2]) .. "," .. num_s(lev) .. ")};"
              if #pt == 4 then
                segs[#segs + 1] = "\\addplot3[black,thin,no marks] coordinates {(" .. num_s(pt[3][1]) .. "," .. num_s(pt[3][2]) .. "," .. num_s(lev) .. ") (" .. num_s(pt[4][1]) .. "," .. num_s(pt[4][2]) .. "," .. num_s(lev) .. ")};"
              end
            end
          end
        end
      end
      body = body .. table.concat(segs)
    end
    ao.legend = nil
    return wrap(axis_options(ao, 1, extra) .. "]" .. body)
  else error(name .. " は未対応の作図です")
  end
  return wrap(axis_options(ao, series_n) .. "]" .. table.concat(out))
end

end   -- (グラフ部分の局所変数をここで閉じる)

----------------------------------------------------------------------
-- Python の文法をそのまま実行する (\begin{python} ... \end{python}): 外部の Python は使わず、この Lua が実行する
--   def / return / if-elif-else / for-in / while / break / continue、リスト・内包表記・f文字列・lambda、
--   math / numpy (配列全体の演算) / matplotlib (plt.plot → pgfplots の図) / 不確かさ (meas, mean, stdev)
----------------------------------------------------------------------
do
local function py_truthy(x)
  if x == nil or x == false or x == 0 or x == "" then return false end
  if type(x) == "table" and getmetatable(x) == nil and #x == 0 then return false end
  if isV(x) and #x.v == 0 then return false end
  return true
end

-- Python の式を TeX の数式の書き方 (\frac \sqrt \sum \cdot ^ _ \mathrm{名前} \pi \sin(...) など) でも書けるようにする変換。
-- 文字列リテラルの中は触らない。TeX の記法を含む行 (\ か ^ がある行) だけを、Python の式に直してから実行する。
local TX = {}
TX.FN = { sin = "sin", cos = "cos", tan = "tan", exp = "exp", ln = "log", log = "log10", sinh = "sinh", cosh = "cosh",
                tanh = "tanh", arcsin = "asin", arccos = "acos", arctan = "atan", max = "max", min = "min" }
TX.SYM = { cdot = " * ", times = " * ", div = " / ", le = " <= ", leq = " <= ", ge = " >= ", geq = " >= ", ne = " != ", neq = " != ",
                 bmod = " % ", mod = " % ", oplus = " ^^ ", wedge = " && ", vee = " || ", ll = " << ", gg = " >> ", lambda = "lam", quad = " ", qquad = " ", infty = "inf" }
TX.KW = { ["for"] = 1, ["in"] = 1, ["if"] = 1, ["else"] = 1, ["and"] = 1, ["or"] = 1, ["not"] = 1, ["is"] = 1, ["elif"] = 1 }
TX.conv = function(s)
  local o, i, n = {}, 1, #s
  local function skipws(j) while j <= n and s:sub(j, j):match("%s") do j = j + 1 end; return j end
  local function grp(j)                                     -- s[j] == "{" の中身と、次の位置
    local d, k = 0, j
    while k <= n do
      local c = s:sub(k, k)
      if c == "{" then d = d + 1 elseif c == "}" then d = d - 1; if d == 0 then return s:sub(j + 1, k - 1), k + 1 end end
      k = k + 1
    end
    return s:sub(j + 1), n + 1
  end
  while i <= n do
    local c = s:sub(i, i)
    if c == "\\" then
      local name = s:match("^\\(%a+)", i)
      if not name then o[#o + 1] = " "; i = i + 2
      else
        local j = i + 1 + #name
        if name == "left" or name == "right" then i = j
        elseif name == "frac" or name == "dfrac" or name == "tfrac" then
          j = skipws(j)
          local a, j2 = grp(j)
          local b, j3 = grp(skipws(j2))
          o[#o + 1] = "((" .. TX.conv(a) .. ")/(" .. TX.conv(b) .. "))"; i = j3
        elseif name == "binom" then
          j = skipws(j)
          local a, j2 = grp(j)
          local b, j3 = grp(skipws(j2))
          o[#o + 1] = "comb(" .. TX.conv(a) .. ", " .. TX.conv(b) .. ")"; i = j3
        elseif name == "sqrt" then
          j = skipws(j)
          local idx
          if s:sub(j, j) == "[" then local k = s:find("]", j, true) or n; idx = s:sub(j + 1, k - 1); j = skipws(k + 1) end
          local a, j2 = grp(j)
          if idx then o[#o + 1] = "((" .. TX.conv(a) .. ")**(1/(" .. TX.conv(idx) .. ")))"
          else o[#o + 1] = "sqrt(" .. TX.conv(a) .. ")" end
          i = j2
        elseif name == "sum" or name == "prod" then
          j = skipws(j)
          local var, lo, hi
          if s:sub(j, j) == "_" then
            local g, j2 = grp(skipws(j + 1))
            var, lo = g:match("^%s*([%w_]+)%s*=%s*(.+)$")
            j = skipws(j2)
          end
          if s:sub(j, j) == "^" then local g, j2 = grp(skipws(j + 1)); hi = g; j = skipws(j2) end
          local k, d = j, 0                                 -- 項: 深さ 0 の次の + - , までの範囲
          while k <= n do
            local ch = s:sub(k, k)
            if ch == "(" or ch == "{" or ch == "[" then d = d + 1
            elseif ch == ")" or ch == "}" or ch == "]" then if d == 0 then break end; d = d - 1
            elseif d == 0 and k > j and (ch == "+" or ch == "-") and s:sub(k - 1, k - 1) ~= "^" then break
            elseif d == 0 and ch == "," then break end
            k = k + 1
          end
          if not (var and lo and hi) then error("\\" .. name .. "_{k=下端}^{上端} の形で書いてください") end
          o[#o + 1] = name .. "([" .. TX.conv(s:sub(j, k - 1)) .. " for " .. var .. " in range(" .. TX.conv(lo) .. ", (" .. TX.conv(hi) .. ") + 1)])"
          i = k
        elseif name == "mathrm" or name == "text" or name == "mathit" or name == "operatorname" or name == "mathbf" then
          local a, j2 = grp(skipws(j))
          o[#o + 1] = (a:gsub("%s+", "")); i = j2
        elseif TX.FN[name] then o[#o + 1] = TX.FN[name]; i = j
        elseif TX.SYM[name] then o[#o + 1] = TX.SYM[name]; i = j
        else o[#o + 1] = name; i = j end                     -- \pi \theta \alpha ... は名前のまま
      end
    elseif c == "^" then
      i = skipws(i + 1)
      if s:sub(i, i) == "{" then
        local g, j = grp(i); o[#o + 1] = "**(" .. TX.conv(g) .. ")"; i = j
      else
        local tok = s:match("^%-?[%w_%.]+", i) or s:match("^\\%a+", i) or s:sub(i, i)
        o[#o + 1] = "**" .. TX.conv(tok); i = i + #tok
      end
    elseif c == "_" and s:sub(i + 1, i + 1) == "{" then
      local g, j = grp(i + 1)
      o[#o + 1] = "_" .. g:gsub("[%s{}\\]", ""):gsub(",", "_"); i = j
    elseif c == "{" then
      local g, j = grp(i); o[#o + 1] = "(" .. TX.conv(g) .. ")"; i = j
    elseif c == "}" then i = i + 1
    else o[#o + 1] = c; i = i + 1 end
  end
  return table.concat(o)
end

function TX.run(text)
  if not (text:find("\\", 1, true) or text:find("^", 1, true) or text:find("_{", 1, true)) then return text end
  local had_tex = text:find("\\", 1, true) ~= nil
  local strs = {}
  local prot = text:gsub("(['\"])(.-)%1", function(q, body) strs[#strs + 1] = q .. body .. q; return "\2" .. #strs .. "\3" end)
  local ok, res = pcall(TX.conv, prot)
  if not ok then warn("TeX の式を Python に直せません: `" .. text .. "` (" .. tostring(res) .. ")"); return text end
  if had_tex then                                          -- 省略された掛け算: 2x → 2*x、(a)(b) → (a)*(b)
    res = res:gsub("(%f[%w_.]%d+%.?%d*)([%a_%(])()", function(num, ch, pos)
      if (ch == "e" or ch == "E") and res:sub(pos, pos):match("[%d%+%-]") then return nil end
      return num .. "*" .. ch
    end)
    res = res:gsub("%)%s*([%(%w_])", function(ch) return ")*" .. ch end)
    res = res:gsub("%)%*([%a_]+)", function(w) if TX.KW[w] then return ") " .. w end end)
  end
  res = res:gsub("\2(%d+)\3", function(k) return strs[tonumber(k)] end)
  return res
end

-- 論理行: コメント除去・括弧の中の改行をつなぐ・字下げを数える
local function py_logical(lines)
  local out, buf, depth, indent = {}, {}, 0, 0
  for _, raw in ipairs(lines) do
    local ln = raw:gsub("\t", "    ")
    local q, cut, i = nil, nil, 1
    while i <= #ln do
      local c = ln:sub(i, i)
      if q then
        if c == "\\" then i = i + 1 elseif c == q then q = nil end
      elseif c == "'" or c == '"' then q = c
      elseif c == "#" then cut = i; break
      elseif c == "(" or c == "[" or c == "{" then depth = depth + 1
      elseif c == ")" or c == "]" or c == "}" then depth = depth - 1 end
      i = i + 1
    end
    if cut then ln = ln:sub(1, cut - 1) end
    if #buf == 0 then
      if ln:find("%S") then indent = #ln:match("^ *"); buf[1] = trim(ln) end
    else buf[#buf + 1] = trim(ln) end
    if depth <= 0 and #buf > 0 then
      local text = table.concat(buf, " ")
      if text:sub(-1) == "\\" then buf = { text:sub(1, -2) } else
        out[#out + 1] = { indent = indent, text = TX.run(text) }
        buf, depth = {}, 0
      end
    end
  end
  if #buf > 0 then out[#out + 1] = { indent = indent, text = TX.run(table.concat(buf, " ")) } end
  return out
end

local PY2 = { ["<<"] = 1, [">>"] = 1, ["^^"] = 1, ["&&"] = 1, ["||"] = 1, ["**"] = 1, ["//"] = 1, ["=="] = 1, ["!="] = 1, ["<="] = 1, [">="] = 1, ["+="] = 1, ["-="] = 1, ["*="] = 1, ["/="] = 1, ["%="] = 1, ["->"] = 1 }
local function plex(src)
  local toks, i, n = {}, 1, #src
  local function add(t, v, extra) toks[#toks + 1] = { t = t, v = v, x = extra } end
  while i <= n do
    local c = src:sub(i, i)
    if c:match("%s") then i = i + 1
    elseif c:match("%d") or (c == "." and src:sub(i + 1, i + 1):match("%d")) then
      local j = i
      while src:sub(j, j):match("[%d_]") do j = j + 1 end
      local isf = false
      if src:sub(j, j) == "." and src:sub(j + 1, j + 1):match("%d") or (src:sub(j, j) == "." and not src:sub(j + 1, j + 1):match("[%a_]")) then
        isf = true; j = j + 1
        while src:sub(j, j):match("[%d_]") do j = j + 1 end
      end
      local ex = src:match("^[eE][+-]?%d+", j)
      if ex then isf = true; j = j + #ex end
      local text = src:sub(i, j - 1):gsub("_", "")
      local v = tonumber(text)
      if isf then v = v + 0.0 end
      add("num", v); i = j
    elseif c:match("[%a_]") then
      local id = src:match("^[%a_][%w_]*", i)
      local j = i + #id
      local nx = src:sub(j, j)
      if (nx == "'" or nx == '"') and (id == "f" or id == "F" or id == "r" or id == "R" or id == "b" or id == "rb" or id == "fr" or id == "rf") then
        i = j; c = nx
        local k = i + 1
        local buf = {}
        while k <= n and src:sub(k, k) ~= c do
          if src:sub(k, k) == "\\" and id:lower():find("r") == nil then k = k + 1 end
          buf[#buf + 1] = src:sub(k, k); k = k + 1
        end
        add(id:lower():find("f") and "fstr" or "str", table.concat(buf)); i = k + 1
      else
        while src:sub(j, j) == "." and src:sub(j + 1, j + 1):match("[%a_]") do
          local more = src:match("^%.[%a_][%w_]*", j)
          id = id .. more; j = j + #more
        end
        add("id", id); i = j
      end
    elseif c == "'" or c == '"' then
      local k, buf = i + 1, {}
      if src:sub(i, i + 2) == c:rep(3) then k = i + 3; while k <= n and src:sub(k, k + 2) ~= c:rep(3) do buf[#buf + 1] = src:sub(k, k); k = k + 1 end; add("str", table.concat(buf)); i = k + 3
      else
        while k <= n and src:sub(k, k) ~= c do
          if src:sub(k, k) == "\\" then
            k = k + 1
            local e = src:sub(k, k)
            buf[#buf + 1] = (e == "n") and "\n" or (e == "t") and "\t" or e
          else buf[#buf + 1] = src:sub(k, k) end
          k = k + 1
        end
        add("str", table.concat(buf)); i = k + 1
      end
    else
      local three, two = src:sub(i, i + 2), src:sub(i, i + 1)
      if three == "**=" or three == "//=" then add("sym", three); i = i + 3
      elseif PY2[two] then add("sym", two); i = i + 2
      elseif c:match("[%(%)%[%]{},:=%+%-%*/%%<>%.;@]") then add("sym", c); i = i + 1
      else error("解釈できない文字: " .. c) end
    end
  end
  return toks
end

-- 式の構文解析 (Python の優先順位)
local PP = {}
PP.__index = PP
local function new_pp(toks) return setmetatable({ t = toks, i = 1 }, PP) end
function PP:peek(o) return self.t[self.i + (o or 0)] or { t = "eof", v = "" } end
function PP:next() local t = self:peek(); self.i = self.i + 1; return t end
function PP:isid(v) local t = self:peek(); return t.t == "id" and t.v == v end
function PP:issym(v) local t = self:peek(); return t.t == "sym" and t.v == v end
function PP:eatsym(v) if self:issym(v) then self.i = self.i + 1; return true end end
function PP:eatid(v) if self:isid(v) then self.i = self.i + 1; return true end end
function PP:expectsym(v) if not self:eatsym(v) then error("'" .. v .. "' が必要です (" .. tostring(self:peek().v) .. ")") end end

function PP:expr()
  if self:isid("lambda") then
    self:next()
    local params = {}
    while not self:issym(":") do
      if self:peek().t == "eof" then error("lambda に : が必要です") end
      params[#params + 1] = self:next().v
      self:eatsym(",")
    end
    self:expectsym(":")
    return { k = "lambda", params = params, body = self:expr() }
  end
  local a = self:orx()
  if self:isid("if") then
    self:next()
    local c = self:orx()
    if not self:eatid("else") then error("三項演算に else が必要です") end
    return { k = "if", { k = "truth", c }, a, self:expr() }
  end
  return a
end
function PP:orx()
  local a = self:andx()
  while self:isid("or") do self:next(); a = { k = "por", a, self:andx() } end
  return a
end
function PP:andx()
  local a = self:notx()
  while self:isid("and") do self:next(); a = { k = "pand", a, self:notx() } end
  return a
end
function PP:notx()
  if self:isid("not") and not (self:peek(1).t == "id" and self:peek(1).v == "in") then self:next(); return { k = "not", self:notx() } end
  return self:cmpx()
end
local PCMP = { ["<"] = 1, [">"] = 1, ["<="] = 1, [">="] = 1, ["=="] = 1, ["!="] = 1 }
function PP:cmpx()
  local left = self:sum()
  local result
  while true do
    local t = self:peek()
    local node
    if t.t == "sym" and PCMP[t.v] then
      self:next()
      local right = self:sum()
      node = { k = "pcmp", op = t.v, left, right }
      left = right
    elseif t.t == "id" and t.v == "in" then
      self:next(); local right = self:sum(); node = { k = "in", left, right }; left = right
    elseif t.t == "id" and t.v == "not" and self:peek(1).v == "in" then
      self:next(); self:next(); local right = self:sum(); node = { k = "not", { k = "in", left, right } }; left = right
    elseif t.t == "id" and t.v == "is" then
      self:next()
      local neg = self:eatid("not")
      local right = self:sum()
      node = { k = "pcmp", op = neg and "!=" or "==", left, right }; left = right
    else break end
    result = result and { k = "pand", result, node } or node
  end
  return result or left
end
function PP:sum()                                  -- TeX の記号で書くビット演算 (\oplus \wedge \vee \ll \gg): pythonpl だけ
  if not P.pyplus then return self:sum0() end
  local a = self:sum0()
  while self:issym("<<") or self:issym(">>") or self:issym("&&") or self:issym("||") or self:issym("^^") do
    local op = self:next().v
    a = { k = "pbit", op = op, a, self:sum0() }
  end
  return a
end
function PP:sum0()
  local a = self:term()
  while self:issym("+") or self:issym("-") do
    local op = self:next().v
    local b = self:term()
    a = (op == "+") and { k = "padd", a, b } or { k = "-", a, b }
  end
  return a
end
function PP:term()
  local a = self:factor()
  while self:issym("*") or self:issym("/") or self:issym("//") or self:issym("%") do
    local op = self:next().v
    local b = self:factor()
    if op == "*" then a = { k = "pmul", a, b }
    elseif op == "/" then a = { k = "pdiv", a, b }
    elseif op == "//" then a = { k = "idiv", a, b }
    else a = { k = "pmod", a, b } end
  end
  return a
end
function PP:factor()
  if self:eatsym("-") then return { k = "neg", self:factor() } end
  if self:eatsym("+") then return self:factor() end
  return self:power()
end
function PP:power()
  local base = self:postfix()
  if self:eatsym("**") then return { k = "ppow", base, self:factor() } end
  return base
end
function PP:args()
  local args, kw = {}, {}
  while not self:issym(")") do
    local t, t2 = self:peek(), self:peek(1)
    if t.t == "id" and t2.t == "sym" and t2.v == "=" then
      self:next(); self:next(); kw[t.v] = self:expr()
    else args[#args + 1] = self:expr() end
    if not self:eatsym(",") then break end
  end
  self:expectsym(")")
  return args, kw
end
function PP:postfix()
  local a = self:atom()
  while true do
    if self:issym("(") then
      self:next()
      local args, kw = self:args()
      if a.k ~= "var" then error("呼び出せない式です") end
      a = { k = "app", name = a.name, args = args, kw = kw, py = true }
    elseif self:issym("[") then
      self:next()
      local lo, hi
      local sl = false
      if not self:issym(":") then lo = self:expr() end
      if self:eatsym(":") then sl = true; if not self:issym("]") then hi = self:expr() end end
      self:expectsym("]")
      a = sl and { k = "slice", a, lo, hi } or { k = "index", a, lo }
    else break end
  end
  return a
end
function PP:fstring(s)
  local parts, i = {}, 1
  while i <= #s do
    local a = s:find("[{}]", i)
    if not a then parts[#parts + 1] = s:sub(i); break end
    if a > i then parts[#parts + 1] = s:sub(i, a - 1) end
    local c = s:sub(a, a)
    if c == "}" then parts[#parts + 1] = "}"; i = a + (s:sub(a + 1, a + 1) == "}" and 2 or 1)
    elseif s:sub(a + 1, a + 1) == "{" then parts[#parts + 1] = "{"; i = a + 2
    else
      local depth, j = 1, a + 1
      while j <= #s and depth > 0 do
        local d = s:sub(j, j)
        if d == "{" then depth = depth + 1 elseif d == "}" then depth = depth - 1 end
        j = j + 1
      end
      local inner = s:sub(a + 1, j - 2)
      local ex, spec = inner, nil
      local colon
      local dd = 0
      for k = 1, #inner do
        local d = inner:sub(k, k)
        if d == "(" or d == "[" then dd = dd + 1 elseif d == ")" or d == "]" then dd = dd - 1
        elseif d == ":" and dd == 0 then colon = k; break end
      end
      if colon then ex, spec = inner:sub(1, colon - 1), inner:sub(colon + 1) end
      local sub = new_pp(plex(ex))
      parts[#parts + 1] = { tree = sub:expr(), spec = spec }
      i = j
    end
  end
  return { k = "fstr", parts = parts }
end
function PP:atom()
  local t = self:next()
  if t.t == "num" then return { k = "num", v = t.v } end
  if t.t == "str" then
    local s = t.v
    while self:peek().t == "str" do s = s .. self:next().v end
    return { k = "str", v = s }
  end
  if t.t == "fstr" then return self:fstring(t.v) end
  if t.t == "id" then return { k = "var", name = t.v } end
  if t.t == "sym" and t.v == "(" then
    if self:eatsym(")") then return { k = "list" } end
    local e = self:expr()
    if self:issym(",") then
      local items = { e }
      while self:eatsym(",") do if self:issym(")") then break end; items[#items + 1] = self:expr() end
      self:expectsym(")")
      return { k = "list", table.unpack(items) }
    end
    self:expectsym(")")
    return e
  end
  if t.t == "sym" and t.v == "[" then
    if self:eatsym("]") then return { k = "list" } end
    local e = self:expr()
    if self:isid("for") then                     -- 内包表記 [式 for 変数 in 反復 if 条件]
      self:next()
      local vars = {}
      repeat vars[#vars + 1] = self:next().v until not self:eatsym(",")
      if not self:eatid("in") then error("内包表記に in が必要です") end
      local iter = self:orx()
      local cond
      if self:eatid("if") then cond = self:orx() end
      self:expectsym("]")
      return { k = "comp", expr = e, vars = vars, iter = iter, cond = cond }
    end
    local items = { e }
    while self:eatsym(",") do if self:issym("]") then break end; items[#items + 1] = self:expr() end
    self:expectsym("]")
    return { k = "list", table.unpack(items) }
  end
  error("式の途中に " .. tostring(t.v ~= "" and t.v or "行末") .. " があります")
end

local function py_expr(toks)
  local p = new_pp(toks)
  local e = p:expr()
  if p:peek().t ~= "eof" then error("余分な入力: " .. tostring(p:peek().v)) end
  return e
end

-- 文の構文解析 (字下げでブロック)
local function split_top(toks, sepfn)           -- 括弧の外で分ける
  local groups, cur, d = {}, {}, 0
  for _, t in ipairs(toks) do
    if t.t == "sym" and (t.v == "(" or t.v == "[" or t.v == "{") then d = d + 1
    elseif t.t == "sym" and (t.v == ")" or t.v == "]" or t.v == "}") then d = d - 1 end
    if d == 0 and sepfn(t) then groups[#groups + 1] = cur; cur = {} else cur[#cur + 1] = t end
  end
  groups[#groups + 1] = cur
  return groups
end

local py_block
local function py_simple(text)
  local toks = plex(text)
  if #toks == 0 then return nil end
  local first = toks[1]
  if first.t == "id" then
    local w = first.v
    if w == "pass" then return { k = "nop" } end
    if w == "break" then return { k = "pybreak" } end
    if w == "continue" then return { k = "pycont" } end
    if w == "import" or w == "from" or w == "global" or w == "nonlocal" or w == "del" then return { k = "nop" } end
    if w == "return" then
      local rest = {}
      for i = 2, #toks do rest[#rest + 1] = toks[i] end
      return { k = "pyreturn", value = (#rest > 0) and py_expr(rest) or nil }
    end
  end
  -- 代入 / 累算代入 / 式
  local d, eq, aug = 0, nil, nil
  for i, t in ipairs(toks) do
    if t.t == "sym" then
      if t.v == "(" or t.v == "[" or t.v == "{" then d = d + 1
      elseif t.v == ")" or t.v == "]" or t.v == "}" then d = d - 1
      elseif d == 0 and t.v == "=" and not eq then eq = i
      elseif d == 0 and (t.v == "+=" or t.v == "-=" or t.v == "*=" or t.v == "/=" or t.v == "//=" or t.v == "**=" or t.v == "%=") and not aug then aug = i end
    end
  end
  local function target(tk)
    local p = new_pp(tk)
    local node = p:postfix()
    if p:peek().t ~= "eof" then error("代入の左辺が読めません") end
    return node
  end
  if aug then
    local left, right = {}, {}
    for i = 1, aug - 1 do left[#left + 1] = toks[i] end
    for i = aug + 1, #toks do right[#right + 1] = toks[i] end
    local op = toks[aug].v:sub(1, -2)
    local tnode = target(left)
    local kind = ({ ["+"] = "padd", ["-"] = "-", ["*"] = "pmul", ["/"] = "pdiv", ["//"] = "idiv", ["**"] = "ppow", ["%"] = "pmod" })[op]
    return { k = "pyassign", targets = { tnode }, body = { k = kind, tnode, py_expr(right) } }
  end
  if eq then
    local left, right = {}, {}
    for i = 1, eq - 1 do left[#left + 1] = toks[i] end
    for i = eq + 1, #toks do right[#right + 1] = toks[i] end
    local targets = {}
    for _, g in ipairs(split_top(left, function(t) return t.t == "sym" and t.v == "," end)) do
      if #g > 0 then targets[#targets + 1] = target(g) end
    end
    local rhs
    -- a, b = 1, 2 の右辺はタプル (カンマ区切り)
    local rg = split_top(right, function(t) return t.t == "sym" and t.v == "," end)
    if right[1] and right[1].t == "id" and right[1].v == "lambda" then rg = { right }             -- f = lambda t, a, b: ... (lambda の引数のカンマは、タプルではない)
    end
    if #rg > 1 then local items = {}; for i, g in ipairs(rg) do if #g > 0 then items[#items + 1] = py_expr(g) end end; rhs = { k = "list", table.unpack(items) }
    else rhs = py_expr(right) end
    return { k = "pyassign", targets = targets, body = rhs, multi = #targets > 1 }
  end
  local ex = py_expr(toks)
  return { k = "pyexpr", tree = ex, src = text }
end

local function colon_split(text)                 -- 'if x: y' → 見出し, 同じ行の本体
  local q, d = nil, 0
  for i = 1, #text do
    local c = text:sub(i, i)
    if q then if c == q then q = nil end
    elseif c == "'" or c == '"' then q = c
    elseif c == "(" or c == "[" or c == "{" then d = d + 1
    elseif c == ")" or c == "]" or c == "}" then d = d - 1
    elseif c == ":" and d == 0 then
      local nx = text:sub(i + 1, i + 1)
      if nx ~= "=" then return trim(text:sub(1, i - 1)), trim(text:sub(i + 1)) end
    end
  end
  return text, nil
end

py_block = function(lines, idx, indent)
  local body = {}
  while idx <= #lines do
    local ln = lines[idx]
    if ln.indent < indent then break end
    if ln.indent > indent then error("字下げが合いません: " .. ln.text) end
    local text = ln.text
    local head, same = colon_split(text)
    local kw = head:match("^(%a+)")
    local function sub_body()
      if same and same ~= "" then
        local b = py_simple(same)
        idx = idx + 1
        return { b }
      end
      local nextln = lines[idx + 1]
      if not nextln or nextln.indent <= indent then error("字下げされたブロックが必要です: " .. text) end
      local b, ni = py_block(lines, idx + 1, nextln.indent)
      idx = ni
      return b
    end
    local ok, err = pcall(function()
      if kw == "if" and head:match("^if%s") then
        local node = { k = "pyif", branches = {} }
        local cond = new_pp(plex(head:sub(3))):expr()
        node.branches[1] = { cond = cond, body = sub_body() }
        while lines[idx] and lines[idx].indent == indent do
          local h2, s2 = colon_split(lines[idx].text)
          if h2:match("^elif%s") then
            local c2 = new_pp(plex(h2:sub(5))):expr()
            text, same = lines[idx].text, s2
            node.branches[#node.branches + 1] = { cond = c2, body = sub_body() }
          elseif h2 == "else" then
            text, same = lines[idx].text, s2
            node.branches[#node.branches + 1] = { body = sub_body() }
            break
          else break end
        end
        body[#body + 1] = node
      elseif kw == "while" and head:match("^while%s") then
        local cond = new_pp(plex(head:sub(6))):expr()
        body[#body + 1] = { k = "pywhile", cond = cond, body = sub_body() }
      elseif kw == "for" and head:match("^for%s") then
        local toks = plex(head:sub(4))
        local vars, i = {}, 1
        while toks[i] and not (toks[i].t == "id" and toks[i].v == "in") do
          if toks[i].t == "id" then vars[#vars + 1] = toks[i].v end
          i = i + 1
        end
        local rest = {}
        for j = i + 1, #toks do rest[#rest + 1] = toks[j] end
        body[#body + 1] = { k = "pyfor", vars = vars, iter = py_expr(rest), body = sub_body() }
      elseif kw == "def" and head:match("^def%s") then
        local name = head:match("^def%s+([%a_][%w_]*)")
        local plist = head:match("%((.*)%)")
        local params, defaults = {}, {}
        for _, g in ipairs(split_top(plex(plist or ""), function(t) return t.t == "sym" and t.v == "," end)) do
          if #g > 0 then
            params[#params + 1] = g[1].v
            if g[2] and g[2].v == "=" then
              local dt = {}
              for j = 3, #g do dt[#dt + 1] = g[j] end
              defaults[#params] = py_expr(dt)
            end
          end
        end
        body[#body + 1] = { k = "pydef", name = name, params = params, defaults = defaults, body = sub_body() }
      elseif kw == "class" or kw == "try" or kw == "with" then
        error(kw .. " は未対応です")
      else
        for _, part in ipairs((function() local r, cur, q, d = {}, {}, nil, 0
          for ch in text:gmatch(".") do
            if q then if ch == q then q = nil end; cur[#cur + 1] = ch
            elseif ch == "'" or ch == '"' then q = ch; cur[#cur + 1] = ch
            elseif ch == "(" or ch == "[" then d = d + 1; cur[#cur + 1] = ch
            elseif ch == ")" or ch == "]" then d = d - 1; cur[#cur + 1] = ch
            elseif ch == ";" and d == 0 then r[#r + 1] = table.concat(cur); cur = {}
            else cur[#cur + 1] = ch end
          end
          r[#r + 1] = table.concat(cur); return r end)()) do
          local st = py_simple(trim(part))
          if st then st.src = st.src or trim(part); body[#body + 1] = st end
        end
        idx = idx + 1
      end
    end)
    if not ok then
      warn("`" .. text .. "`: " .. tostring(err):gsub("^.-:%d+: ", ""))
      idx = idx + 1
      while lines[idx] and lines[idx].indent > indent do idx = idx + 1 end
    end
  end
  return body, idx
end

function P.python_parse(lines)
  local logical = py_logical(lines)
  local body = py_block(logical, 1, logical[1] and logical[1].indent or 0)
  return body
end

----------------------------------------------------------------------
-- Python の実行 (ノード・文・組込み関数)
----------------------------------------------------------------------
local function pyfmt(v, spec)
  if v == nil then return "None" end
  if type(v) == "boolean" then return v and "True" or "False" end
  if isQ(v) then v = tofloat(v) end
  if isU(v) then v = v.v end
  if spec and spec ~= "" then
    local align, width, prec, conv = spec:match("^([<>^]?)(%d*)%.?(%d*)([a-zA-Z%%]?)$")
    if conv == "d" then return (align == "<" and "%-" or "%") .. (width ~= "" and width or "") .. "d" and string.format((align == "<" and "%-" or "%") .. width .. "d", math.floor(v)) end
    if conv == "f" or conv == "e" or conv == "g" or conv == "E" or conv == "G" then
      return string.format((align == "<" and "%-" or "%") .. width .. "." .. (prec ~= "" and prec or "6") .. conv, v)
    end
    if conv == "%" then return string.format("%." .. (prec ~= "" and prec or "6") .. "f%%", v * 100) end
    if conv == "s" or conv == "" then
      local s = (type(v) == "number") and string.format("%.12g", v) or tostring(v)
      if width ~= "" then return (align == ">" and ("%" .. width .. "s") or ("%-" .. width .. "s")):format(s) end
      return s
    end
  end
  if type(v) == "number" then
    if math.type(v) == "integer" then return tostring(v) end
    if v ~= v then return "nan" end
    if v == math.huge then return "inf" elseif v == -math.huge then return "-inf" end
    local s = string.format("%.15g", v)
    if tonumber(s) ~= v then s = string.format("%.17g", v) end
    if not s:find("[%.eEn]") then s = s .. ".0" end
    return s
  end
  if type(v) == "string" then return v end
  if isV(v) then
    local t = {}
    for i, x in ipairs(v.v) do t[i] = pyfmt(x) end
    return "[" .. table.concat(t, " ") .. "]"
  end
  if type(v) == "table" and getmetatable(v) == nil then
    local t = {}
    for i, x in ipairs(v) do t[i] = (type(x) == "string") and ("'" .. x .. "'") or pyfmt(x) end
    return "[" .. table.concat(t, ", ") .. "]"
  end
  return plain(v)
end

local function pylist(x)                       -- 反復できる値 → Lua の配列
  if isV(x) then return x.v end
  if type(x) == "string" then local t = {}; for ch in x:gmatch(utf8.charpattern) do t[#t + 1] = ch end; return t end
  if type(x) == "table" and getmetatable(x) == nil then return x end
  if isM(x) then return x.rows end
  error("反復できない値です")
end

local function pynum(x) if isU(x) then return x.v end; return tofloat(x) end

local PYN = {}
P.pynodes = PYN
PYN.truth = function(n, env) return py_truthy(ev(n[1], env)) end
PYN["not"] = function(n, env) return not py_truthy(ev(n[1], env)) end
PYN.pand = function(n, env) local a = ev(n[1], env); if not py_truthy(a) then return a end; return ev(n[2], env) end
PYN.por = function(n, env) local a = ev(n[1], env); if py_truthy(a) then return a end; return ev(n[2], env) end
PYN.pcmp = function(n, env)
  local a, b, op = ev(n[1], env), ev(n[2], env), n.op
  if op == "==" or op == "!=" then
    local eq
    if type(a) == "number" and type(b) == "number" then eq = (a == b) else eq = (rawequal(a, b) or a == b) end
    if isQ(a) or isQ(b) then eq = (pynum(a) == pynum(b)) end
    if op == "==" then return eq else return not eq end
  end
  if type(a) ~= "string" then a = pynum(a) end
  if type(b) ~= "string" then b = pynum(b) end
  if op == "<" then return a < b elseif op == ">" then return a > b elseif op == "<=" then return a <= b else return a >= b end
end
PYN["in"] = function(n, env)
  local a, c = ev(n[1], env), ev(n[2], env)
  if type(c) == "string" then return c:find(tostring(a), 1, true) ~= nil end
  for _, x in ipairs(pylist(c)) do if x == a or (type(x) == "number" and type(a) == "number" and x == a) then return true end end
  return false
end
PYN.padd = function(n, env)
  local a, b = ev(n[1], env), ev(n[2], env)
  if type(a) == "string" and type(b) == "string" then return a .. b end
  if type(a) == "table" and getmetatable(a) == nil and type(b) == "table" and getmetatable(b) == nil then
    local r = {}
    for _, x in ipairs(a) do r[#r + 1] = x end
    for _, x in ipairs(b) do r[#r + 1] = x end
    return r
  end
  return a + b
end
PYN.pmul = function(n, env)
  local a, b = ev(n[1], env), ev(n[2], env)
  if type(a) == "string" and type(b) == "number" then return a:rep(math.floor(b)) end
  if type(b) == "string" and type(a) == "number" then return b:rep(math.floor(a)) end
  if type(a) == "table" and getmetatable(a) == nil and type(b) == "number" then
    local r = {}
    for _ = 1, math.floor(b) do for _, x in ipairs(a) do r[#r + 1] = x end end
    return r
  end
  return a * b
end
PYN.pdiv = function(n, env)
  local a, b = ev(n[1], env), ev(n[2], env)
  if type(b) == "number" and b == 0 then error("ZeroDivisionError: division by zero") end
  if type(a) == "number" and type(b) == "number" then return a / b end
  return a / b
end
PYN.idiv = function(n, env)
  local a, b = ev(n[1], env), ev(n[2], env)
  if b == 0 then error("ZeroDivisionError: integer division or modulo by zero") end
  local q = a // b
  if math.type(q) == "float" then return q end
  return q
end
PYN.pbit = function(n, env)
  local x, y = ev(n[1], env), ev(n[2], env)
  if math.type(x) ~= "integer" or math.type(y) ~= "integer" then error("ビット演算は整数にだけ使えます") end
  local op = n.op
  if op == "<<" then return x << y elseif op == ">>" then return x >> y elseif op == "&&" then return x & y elseif op == "||" then return x | y end
  return x ~ y
end
PYN.pmod = function(n, env)
  local a, b = ev(n[1], env), ev(n[2], env)
  if type(a) == "string" then return a end
  if b == 0 then error("ZeroDivisionError: integer division or modulo by zero") end
  return a % b
end
PYN.ppow = function(n, env)
  local b, e = ev(n[1], env), ev(n[2], env)
  if math.type(b) == "integer" and math.type(e) == "integer" and e >= 0 then
    local r, base, k = 1, b, e
    while k > 0 do if k % 2 == 1 then r = r * base end; base = base * base; k = k // 2 end
    return r
  end
  if type(b) == "number" and type(e) == "number" and b < 0 and e ~= math.floor(e) then
    return C(b, 0) ^ e
  end
  return b ^ e
end
PYN.index = function(n, env)
  local a, i = ev(n[1], env), ev(n[2], env)
  if isU(i) then i = i.v end
  if type(a) == "table" and a.__dict then return a[i] end
  if isM(a) then
    i = math.floor(i); if i < 0 then i = #a.rows + i end
    local row = a.rows[i + 1]
    if not row then error("IndexError: list index out of range") end
    return (#row == 1) and row[1] or { table.unpack(row) }
  end
  local items = pylist(a)
  local cnt = #items
  if type(a) == "string" then items = pylist(a); cnt = #items end
  i = math.floor(i)
  if i < 0 then i = cnt + i end
  local item = items[i + 1]
  if item == nil then error("IndexError: list index out of range") end
  if type(a) == "string" then return item end
  return item
end
PYN.slice = function(n, env)
  local a = ev(n[1], env)
  local items = pylist(a)
  local cnt = #items
  local lo = n[2] and math.floor(ev(n[2], env)) or 0
  local hi = n[3] and math.floor(ev(n[3], env)) or cnt
  if lo < 0 then lo = cnt + lo end
  if hi < 0 then hi = cnt + hi end
  local r = {}
  for k = lo + 1, math.min(hi, cnt) do r[#r + 1] = items[k] end
  if type(a) == "string" then return table.concat(r) end
  if isV(a) then return setmetatable({ v = r }, Vec) end
  return r
end
PYN.fstr = function(n, env)
  local out = {}
  for _, p in ipairs(n.parts) do
    if type(p) == "string" then out[#out + 1] = p else out[#out + 1] = pyfmt(ev(p.tree, env), p.spec) end
  end
  return table.concat(out)
end
PYN.comp = function(n, env)
  local res = {}
  local loc = setmetatable({}, { __index = env })
  for _, item in ipairs(pylist(ev(n.iter, env))) do
    if #n.vars == 1 then loc[n.vars[1]] = item
    else for i, v in ipairs(n.vars) do loc[v] = pylist(item)[i] end end
    if not n.cond or py_truthy(ev(n.cond, loc)) then res[#res + 1] = ev(n.expr, loc) end
  end
  return res
end
function P.py_ast_expr(lam, env)          -- lambda の本体を、フィット用の式 (第 1 引数は x) の文字列にする
  local isp = {}
  for i, p in ipairs(lam.params) do isp[p] = i end
  local function cv(n)
    local k = n.k
    if k == "num" then return string.format("%.17g", n.v)
    elseif k == "var" then
      local nm = n.name:match("([^.]+)$")
      if isp[n.name] == 1 then return "x" end
      if isp[n.name] then return n.name end
      if nm == "pi" then return "pi" end
      local v = env[n.name]; if v == nil then v = V[n.name] end
      if v == nil then error("未定義: " .. n.name) end
      return "(" .. string.format("%.17g", pynum(v)) .. ")"
    elseif k == "padd" then return "(" .. cv(n[1]) .. "+" .. cv(n[2]) .. ")"
    elseif k == "-" then return "(" .. cv(n[1]) .. "-" .. cv(n[2]) .. ")"
    elseif k == "pmul" then return "(" .. cv(n[1]) .. "*" .. cv(n[2]) .. ")"
    elseif k == "pdiv" then return "(" .. cv(n[1]) .. "/" .. cv(n[2]) .. ")"
    elseif k == "ppow" then return "(" .. cv(n[1]) .. "^" .. cv(n[2]) .. ")"
    elseif k == "neg" then return "(-" .. cv(n[1]) .. ")"
    elseif k == "app" then
      local args = {}
      for i, a in ipairs(n.args) do args[i] = cv(a) end
      return n.name:match("([^.]+)$") .. "(" .. table.concat(args, ",") .. ")"
    end
    error("式にできません: " .. tostring(k))
  end
  return cv(lam.body)
end
PYN.lambda = function(n, env)
  local oke, expr = pcall(P.py_ast_expr, n, env)
  return { np = #n.params, pnames = n.params, expr = oke and expr or nil, __fn = function(...)
    local loc = setmetatable({}, { __index = env })
    for i, p in ipairs(n.params) do loc[p] = (select(i, ...)) end
    return ev(n.body, loc)
  end }
end

-- 文
local PYS = {}
P.pystmts = PYS
local RET = { "return" }
local function py_assign_to(t, value, env)
  if t.k == "var" then
    V[t.name] = value
  elseif t.k == "index" then
    local base = ev(t[1], {})
    local i = math.floor(pynum(ev(t[2], {})))
    if isV(base) then
      if i < 0 then i = #base.v + i end
      base.v[i + 1] = value
    elseif type(base) == "table" and getmetatable(base) == nil then
      if i < 0 then i = #base + i end
      base[i + 1] = value
    else error("この値には代入できません") end
  else error("代入の左辺が読めません") end
end
PYS.nop = function() end
PYS.pybreak = function() error(BREAK, 0) end
PYS.pycont = function() error(CONT, 0) end
PYS.pyreturn = function(st) error({ ret = true, value = st.value and ev(st.value, {}) }, 0) end
PYS.pyexpr = function(st)
  local v = ev(st.tree, {})
  if IO.echo and v ~= nil then table.insert(IO.out, { echo = true, label = st.src, value = v }) end
end
PYS.pyassign = function(st)
  local v = ev(st.body, {})
  if st.multi then
    local items = pylist(v)
    for i, t in ipairs(st.targets) do py_assign_to(t, items[i], {}) end
  else
    for _, t in ipairs(st.targets) do py_assign_to(t, v, {}) end
  end
end
PYS.pyif = function(st)
  for _, br in ipairs(st.branches) do
    if br.cond == nil or py_truthy(ev(br.cond, {})) then exec_body(br.body); return end
  end
end
PYS.pywhile = function(st)
  local n = 0
  while py_truthy(ev(st.cond, {})) do
    local ok, e = pcall(exec_body, st.body)
    if not ok then if e == BREAK then break elseif e ~= CONT then error(e, 0) end end
    n = n + 1
    if n > 2e7 then error("while が終わりません") end
  end
end
PYS.pyfor = function(st)
  local iter = ev(st.iter, {})
  for _, item in ipairs(pylist(iter)) do
    if #st.vars == 1 then V[st.vars[1]] = item
    else local sub = pylist(item); for i, v in ipairs(st.vars) do V[v] = sub[i] end end
    local ok, e = pcall(exec_body, st.body)
    if not ok then if e == BREAK then break elseif e ~= CONT then error(e, 0) end end
  end
end
PYS.pydef = function(st)
  F[st.name] = { params = st.params, native = function(...)
    local args = { ... }
    local saved = {}
    for k, v in pairs(V) do saved[k] = v end
    for i, p in ipairs(st.params) do
      local a = args[i]
      if a == nil and st.defaults[i] then a = ev(st.defaults[i], {}) end
      V[p] = a
    end
    local ok, e = pcall(exec_body, st.body)
    for k in pairs(V) do V[k] = nil end
    for k, v in pairs(saved) do V[k] = v end
    if ok then return nil end
    if type(e) == "table" and e.ret then return e.value end
    error(e, 0)
  end }
end

-- 組込み関数・numpy・matplotlib
local PYF = {}
local PLT = { series = {}, labels = {} }
local function plt_reset() PLT = { series = {}, labels = {}, pend = false } end
plt_reset()
local function pyvec(x)
  if isV(x) then return x end
  return setmetatable({ v = pylist(x) }, Vec)
end
function P.plt_make(PLT)
  local out, names = {}, {}
  for si, s in ipairs(PLT.series) do
    local coords = {}
    for i = 1, #s.x do coords[i] = "(" .. num_s(pynum(s.x[i])) .. "," .. num_s(pynum(s.y[i])) .. ")" end
    local st
    local color = s.color or PALETTE[(si - 1) % #PALETTE + 1]
    if s.scatter then st = "only marks,mark=*,mark size=1.5pt," .. color
    else st = color .. (s.dash and ("," .. s.dash) or "") .. ",thick,no marks" end
    out[#out + 1] = "\\addplot[" .. st .. "] coordinates {" .. table.concat(coords, " ") .. "};"
    if s.label then out[#out + 1] = "\\addlegendentry{" .. (esc_text(tostring(s.label)):gsub("{}", "")) .. "}" end
  end
  if PLT.nodes then out[#out + 1] = PLT.nodes end
  local ao = {}
  if PLT.labels.x then ao.xlabel = (esc_text(PLT.labels.x):gsub("{}", "")) end
  if PLT.labels.y then ao.ylabel = (esc_text(PLT.labels.y):gsub("{}", "")) end
  if PLT.labels.title then ao.title = (esc_text(PLT.labels.title):gsub("{}", "")) end
  if PLT.xlim then ao.xmin, ao.xmax = PLT.xlim[1], PLT.xlim[2] end
  if PLT.ylim then ao.ymin, ao.ymax = PLT.ylim[1], PLT.ylim[2] end
  ao.legend = PLT.legend and 1 or nil
  return "\\begin{center}" .. P.gpfig("\\begin{tikzpicture}\\begin{axis}[" .. axis_options(ao, PLT.legend and 2 or 1) .. "]" .. table.concat(out) .. "\\end{axis}\\end{tikzpicture}") .. "\\end{center}"
end
local function plt_flush()
  if #PLT.series == 0 then plt_reset(); return end
  table.insert(IO.out, { fig = P.plt_make(PLT) })
  plt_reset()
end
P.plt_flush = plt_flush

local COLORMAP = { r = "red", g = "green", b = "blue", k = "black", y = "orange", m = "magenta", c = "cyan" }
local function plt_add(a, kw, scatter)
  local x, y, fmt
  local nums = {}
  for _, v in ipairs(a) do if type(v) == "string" then fmt = v else nums[#nums + 1] = v end end
  if #nums == 1 then y = pylist(nums[1]); x = {}; for i = 1, #y do x[i] = i - 1 end
  else x, y = pylist(nums[1]), pylist(nums[2]) end
  local s = { x = x, y = y, scatter = scatter, label = kw.label }
  if fmt then
    local col = fmt:match("^(%a)") or fmt:match("(%a)$")
    if col and COLORMAP[col] then s.color = COLORMAP[col] end
    if fmt:find("%-%-") then s.dash = "dashed" elseif fmt:find(":") then s.dash = "dotted" end
    if fmt:find("[o%.%*x%+]") and not fmt:find("%-") then s.scatter = true end
  end
  if kw.color and type(kw.color) == "string" then s.color = COLORMAP[kw.color] or kw.color end
  if kw.linestyle == "--" then s.dash = "dashed" end
  table.insert(PLT.series, s)
  if s.label then PLT.legend = true end
end

local function def_math(names)
  for _, nm in ipairs(names) do PYF[nm] = function(a) return NAMED[nm](table.unpack(a)) end end
end
def_math({ "sin", "cos", "tan", "exp", "sinh", "cosh", "tanh", "sqrt", "asin", "acos", "atan", "log10", "atan2" })
PYF.log = function(a) if a[2] then return apply_func("ln", a[1]) / math.log(pynum(a[2])) end; return NAMED.log(a[1]) end
PYF.arcsin, PYF.arccos, PYF.arctan = PYF.asin, PYF.acos, PYF.atan
PYF.fabs = function(a) return math.abs(pynum(a[1])) end
PYF.abs = function(a) return NAMED.abs(a[1]) end
-- 半コメント文 (TeX 側) で定義した変数の値を Python から読む: tlval('名前') / tllist('名前')
PYF.tlval = function(a)
  local v = (P.texvars or V)[a[1]]
  if v == nil then error("tlval: 未定義の変数 " .. tostring(a[1])) end
  return tofloat(val(v))
end
-- tlset('名前', 値 [, 小数点以下の桁数]): Python で求めた値を TeX 側の変数にする (本文で \tl{名前} や「= 名前」で呼べる)
PYF.tlset = function(a)
  local name, v = a[1], a[2]
  if isV(v) then v = v.v end
  local dst = P.texvars or V
  dst[name] = v
  if a[3] ~= nil then P.DP[name] = math.floor(tofloat(val(a[3]))) end
  return nil
end
PYF.tllist = function(a)
  local v = (P.texvars or V)[a[1]]
  if type(v) ~= "table" then error("tllist: リストではありません " .. tostring(a[1])) end
  local out = {}
  for i, e in ipairs(v) do out[i] = tofloat(val(e)) end
  return out
end
PYF.floor = function(a) return math.floor(pynum(a[1])) end
PYF.ceil = function(a) return math.ceil(pynum(a[1])) end
PYF.radians = function(a) return pynum(a[1]) * math.pi / 180 end
PYF.degrees = function(a) return pynum(a[1]) * 180 / math.pi end
PYF.pow = function(a) return a[1] ^ a[2] end
PYF.factorial = function(a) local r = 1; for i = 2, pynum(a[1]) do r = r * i end; return r end
PYF.comb = function(a)
  local n, k = pynum(a[1]), pynum(a[2])
  if k < 0 or k > n then return 0 end
  local r = 1
  for i = 1, k do r = r * (n - k + i) // i end
  return r
end
PYF.prod = function(a) local r = 1; for _, x in ipairs(pylist(a[1])) do r = r * x end; return r end
PYF.len = function(a) if type(a[1]) == "string" then return #pylist(a[1]) end; return #pylist(a[1]) end
PYF.range = function(a)
  local lo, hi, st = 0, nil, 1
  if #a == 1 then hi = a[1] else lo, hi, st = a[1], a[2], a[3] or 1 end
  local r = {}
  if st > 0 then for i = lo, hi - 1, st do r[#r + 1] = i end else for i = lo, hi + 1, st do r[#r + 1] = i end end
  return r
end
PYF.int = function(a) local x = a[1]; if type(x) == "string" then x = tonumber(x) end; x = pynum(x); local r = x >= 0 and math.floor(x) or math.ceil(x); return math.tointeger(r) or r end
PYF.float = function(a) local x = a[1]; if type(x) == "string" then x = tonumber(x) end; return pynum(x) + 0.0 end
PYF.str = function(a) return pyfmt(a[1]) end
PYF.bool = function(a) return py_truthy(a[1]) end
PYF.round = function(a)
  local x, nd = pynum(a[1]), a[2] and pynum(a[2]) or nil
  if nd then local m = 10 ^ nd; local r = math.floor(x * m + 0.5) / m; return r end
  local r = math.floor(x + 0.5)
  if x + 0.5 == r and r % 2 == 1 then r = r - 1 end      -- 偶数への丸め
  return math.tointeger(r) or r
end
PYF.sum = function(a) local t = a[2] or 0; for _, x in ipairs(pylist(a[1])) do t = t + x end; return t end
PYF.min = function(a)
  local items = (#a == 1) and pylist(a[1]) or a
  local r = items[1]
  for i = 2, #items do if pynum(items[i]) < pynum(r) then r = items[i] end end
  return r
end
PYF.max = function(a)
  local items = (#a == 1) and pylist(a[1]) or a
  local r = items[1]
  for i = 2, #items do if pynum(items[i]) > pynum(r) then r = items[i] end end
  return r
end
PYF.sorted = function(a) local r = {}; for i, x in ipairs(pylist(a[1])) do r[i] = x end; table.sort(r, function(p, q) return pynum(p) < pynum(q) end); return r end
PYF.reversed = function(a) local items, r = pylist(a[1]), {}; for i = #items, 1, -1 do r[#r + 1] = items[i] end; return r end
PYF.list = function(a) local r = {}; for i, x in ipairs(pylist(a[1])) do r[i] = x end; return r end
PYF.enumerate = function(a) local r = {}; for i, x in ipairs(pylist(a[1])) do r[i] = { i - 1, x } end; return r end
PYF.zip = function(a)
  local r, n = {}, math.huge
  for _, l in ipairs(a) do n = math.min(n, #pylist(l)) end
  for i = 1, n do local t = {}; for j, l in ipairs(a) do t[j] = pylist(l)[i] end; r[i] = t end
  return r
end
PYF.all = function(a) for _, x in ipairs(pylist(a[1])) do if not py_truthy(x) then return false end end; return true end
PYF.any = function(a) for _, x in ipairs(pylist(a[1])) do if py_truthy(x) then return true end end; return false end
PYF.print = function(a, kw)
  local row = {}
  for i, v in ipairs(a) do row[i] = v end
  table.insert(IO.out, row)
end
PYF.emit = function(a) table.insert(IO.out, { raw = tostring(a[1]) }) end
PYF.input = function(a) local v = table.remove(IO.stdin, 1); return v or "" end
-- numpy
PYF.linspace = function(a)
  local lo, hi, n = pynum(a[1]), pynum(a[2]), math.floor(a[3] and pynum(a[3]) or 50)
  local r = {}
  for i = 0, n - 1 do r[i + 1] = lo + (hi - lo) * i / math.max(n - 1, 1) end
  return setmetatable({ v = r }, Vec)
end
PYF.arange = function(a) return setmetatable({ v = PYF.range(#a == 1 and { a[1] + 0.0 } or a) }, Vec) end
PYF.array = function(a) return setmetatable({ v = (function() local r = {}; for i, x in ipairs(pylist(a[1])) do r[i] = x end; return r end)() }, Vec) end
PYF.zeros = function(a) local r = {}; for i = 1, math.floor(pynum(a[1])) do r[i] = 0.0 end; return setmetatable({ v = r }, Vec) end
PYF.ones = function(a) local r = {}; for i = 1, math.floor(pynum(a[1])) do r[i] = 1.0 end; return setmetatable({ v = r }, Vec) end
PYF.mean = function(a) local items = pylist(a[1]); local t = 0; for _, x in ipairs(items) do t = t + pynum(x) end; return t / #items end
PYF.std = function(a) local items, m = pylist(a[1]), PYF.mean(a); local t = 0; for _, x in ipairs(items) do t = t + (pynum(x) - m) ^ 2 end; return math.sqrt(t / #items) end
PYF.cumsum = function(a) local r, t = {}, 0; for i, x in ipairs(pylist(a[1])) do t = t + pynum(x); r[i] = t end; return setmetatable({ v = r }, Vec) end
do   -- (局所変数を増やさないよう、ブロックで囲む)
-- フィット (scipy.optimize.curve_fit / numpy.polyfit 相当、と ProTeX の fitplot)。計算は protex_fit.lua
local function fit_numlist(t) local r = {}; for i, v in ipairs(pylist(t)) do r[i] = pynum(v) end; return r end
local function fit_callable(f)
  if type(f) == "table" and f.__fn then return f.__fn, f.np end
  if type(f) == "table" and f.native then return f.native, f.params and #f.params end
  error("curve_fit: 第 1 引数は関数 (lambda または def) にしてください", 0)
end
PYF.curve_fit = function(a, kw)                      -- popt, pcov = curve_fit(lambda x, a, b: ..., x, y, p0=[...], sigma=[...])
  if not P.FIT then error("フィットの機能が protex.sty に入っていません", 0) end
  local fn, np = fit_callable(a[1])
  local xs, ys = fit_numlist(a[2]), fit_numlist(a[3])
  local p0 = kw.p0 or a[4]
  if p0 then p0 = fit_numlist(p0)
  else
    if not np then error("curve_fit: p0 (初期値) を指定してください", 0) end
    p0 = {}
    for i = 1, np - 1 do p0[i] = 1.0 end
  end
  local r = P.FIT.lm(function(x, p) return pynum(fn(x, table.unpack(p))) end, p0, xs, ys, kw.sigma and fit_numlist(kw.sigma) or nil)
  local f1 = a[1]
  if type(f1) == "table" and f1.expr and f1.pnames and #f1.pnames - 1 == #r.p then      -- fitalign や名前 (\equiv) で式を出せるように覚える
    local nm = {}
    for i = 2, #f1.pnames do nm[#nm + 1] = f1.pnames[i] end
    f1.lastfit = { expr = f1.expr, names = nm, r = r }
    P.reg_fit(f1.lastfit, kw.name)
  end
  return { setmetatable({ v = r.p }, Vec), r.cov }
end
PYF.polyfit = function(a)                            -- np.polyfit(x, y, 次数): 係数は高次から
  local xs, ys, deg = fit_numlist(a[1]), fit_numlist(a[2]), math.floor(pynum(a[3]))
  local expr, names, p0 = P.FIT.spec("poly" .. deg, xs, ys)
  local r = P.FIT.lm(P.FIT.compile(expr, names), p0, xs, ys, nil)
  local out = {}
  for i = #r.p, 1, -1 do out[#out + 1] = r.p[i] end
  P.reg_fit({ expr = expr, names = names, r = r })
  return setmetatable({ v = out }, Vec)
end
PYF.polyval = function(a)
  local c = fit_numlist(a[1])
  local function one(x) local t = 0; for _, k in ipairs(c) do t = t * x + k end; return t end
  if type(a[2]) == "table" then
    local out = {}
    for i, x in ipairs(pylist(a[2])) do out[i] = one(pynum(x)) end
    return setmetatable({ v = out }, Vec)
  end
  return one(pynum(a[2]))
end
PYF.diag = function(a)
  local m, out = pylist(a[1]), {}
  for i, row in ipairs(m) do out[i] = pynum(pylist(row)[i]) end
  return setmetatable({ v = out }, Vec)
end
PYF.fitname = function(a)                          -- F_1 \equiv fit  /  F_1 \equiv fit(f): 直前 (または f) のフィットに名前を付ける
  local fo = a[2]
  local res = (type(fo) == "table" and fo.lastfit) or P.last_fit
  if not res then error("fitname: フィットの結果がありません", 0) end
  P.name_fit(res, tostring(a[1]))
  return nil
end
PYF.fitalign = function(a)                           -- \begin{fitalign}[F_1, bottomright, r2] ... \end{fitalign}: 図の中 (plt.show の前) か、本文 (後) に式を出す
  local o = P.FIT.align_opts(tostring(a[1] or ""))
  local res
  if o.names then
    for _, nm in ipairs(o.names) do res = res or (P.fit_names or {})[P.fit_key(nm)] end
    if not res then error("fitalign: その名前のフィットがありません", 0) end
  else
    local list = P.fit_list or {}
    res = o.n and list[o.n] or list[#list]
  end
  if not res then error("fitalign: フィットの結果がありません", 0) end
  if #PLT.series > 0 then
    if not res.expr then error("fitalign: この関数は式にできません (lambda で書く)", 0) end
    local lvl = o.r2 and 3 or (o.params and 2 or 1)
    local eo = { eq = lvl, eqpos = (o.top and "n" or "s") .. (o.left and "w" or "e"), eqx = o.x, eqy = o.y, yname = o.lhs, eqsig = o.sig }
    PLT.nodes = (PLT.nodes or "") .. P.fit_label_nodes(res, eo)
  else
    table.insert(IO.out, { raw = P.FIT.align_body(res, o) })
  end
  return nil
end
-- fitplot(x, y, 'expdecay' | 'poly2' | 'A*exp(-x/t)+C; A=1,t=2,C=0', label='data', fitlabel='fit', eq=1..3, eqpos='ne', yname='V')
--   データの点・フィットの曲線・式 (eq) を 1 つの図にして、 popt, perr を返す
PYF.fitplot = function(a, kw)
  if not P.FIT then error("フィットの機能が protex.sty に入っていません", 0) end
  local xs, ys = fit_numlist(a[1]), fit_numlist(a[2])
  local expr, names, p0 = P.FIT.spec(tostring(a[3] or kw.model or "poly1"), xs, ys)
  local f = P.FIT.compile(expr, names)
  local r = P.FIT.lm(f, p0, xs, ys, kw.sigma and fit_numlist(kw.sigma) or nil)
  table.insert(PLT.series, { x = xs, y = ys, scatter = true, label = kw.label })
  if kw.label then PLT.legend = true end
  local xa, xb = math.huge, -math.huge
  for _, x in ipairs(xs) do xa = math.min(xa, x); xb = math.max(xb, x) end
  local cx, cy = {}, {}
  for k = 0, 200 do local x = xa + (xb - xa) * k / 200; cx[#cx + 1] = x; cy[#cy + 1] = f(x, r.p) end
  table.insert(PLT.series, { x = cx, y = cy, scatter = false, label = kw.fitlabel, color = "red" })
  if kw.fitlabel then PLT.legend = true end
  if kw.eq then
    local o = { eq = kw.eq, eqpos = kw.eqpos, eqx = kw.eqx, eqy = kw.eqy, yname = kw.yname, xname = kw.xname, eqsig = kw.eqsig }
    PLT.nodes = (PLT.nodes or "") .. P.fit_label_nodes({ expr = expr, names = names, r = r }, o)
  end
  P.reg_fit({ expr = expr, names = names, r = r }, kw.name)
  return { setmetatable({ v = r.p }, Vec), setmetatable({ v = r.err }, Vec) }
end
end
-- pythonpl: 複素数・4 元数 (protex_hyper.lua を、使うときだけ読み込む)
function P.pl_prepare(lines, Vt)
  local H = P.hyper()
  if not P.pl_installed then
    P.pl_installed = true
    local function hv(v) if isV(v) then return v.v end return v end
    local function wrap(name, hf)
      local orig = PYF[name]
      PYF[name] = function(a, kw)
        local x = a[1]
        if H.is(x) then return hf(x) end
        if isV(x) then
          local out = {}
          for i, e in ipairs(x.v) do out[i] = H.is(e) and hf(e) or orig({ e }, kw) end
          return setmetatable({ v = out }, Vec)
        end
        return orig(a, kw)
      end
    end
    PYF.complex = function(a) return H.new(pynum(a[1] or 0), pynum(a[2] or 0), 0, 0, 2) end
    PYF.quat = function(a) return H.new(pynum(a[1] or 0), pynum(a[2] or 0), pynum(a[3] or 0), pynum(a[4] or 0), 4) end
    PYF.conj = function(a) return H.conj(a[1]) end
    PYF.conjugate = PYF.conj
    PYF.real = function(a) return H.real(a[1]) end
    PYF.imag = function(a) return H.imag(a[1]) end
    PYF.norm = function(a) if H.is(a[1]) then return H.abs(a[1]) end local t = 0; for _, x in ipairs(pylist(a[1])) do t = t + pynum(x) ^ 2 end return math.sqrt(t) end
    PYF.arg = function(a) return H.arg(a[1]) end
    PYF.phase = PYF.arg
    PYF.inv = function(a) return H.inv(a[1]) end
    PYF.unit = function(a) return H.unit(a[1]) end
    PYF.vec = function(a) return H.vec(a[1]) end
    PYF.qaxis = function(a) return H.axis(pynum(a[1]), pynum(a[2]), pynum(a[3]), pynum(a[4])) end
    PYF.qrotate = function(a) local v = pylist(a[2]); local x, y, z = H.rotate(a[1], pynum(v[1]), pynum(v[2]), pynum(v[3])); return { x, y, z } end
    PYF.qdot = function(a) return H.dot(a[1], a[2]) end
    PYF.qcross = function(a) return H.cross(a[1], a[2]) end
    PYF.slerp = function(a) return H.slerp(a[1], a[2], pynum(a[3])) end
    wrap("abs", H.abs); wrap("sqrt", H.sqrt); wrap("exp", H.exp); wrap("log", H.log); wrap("sin", H.sin); wrap("cos", H.cos)
    PYF.cj = function(a) return H.new(0, pynum(a[1]), 0, 0, 2) end        -- 2j は、前処理で cj(2) になる
  end
  Vt.qi, Vt.qj, Vt.qk = H.I, H.J, H.K
  local out = {}
  for i, ln in ipairs(lines) do
    out[i] = ln:gsub("(%f[%w_%.]%d[%d%.eE]*)[jJ]%f[^%w_]", "cj(%1)"):gsub("\\(%a+)", function(c)
      if c == "land" then return " and " elseif c == "lor" then return " or " elseif c == "neg" or c == "lnot" then return " not " end
    end)
  end
  return out
end
function P.pyfn(f) if type(f) == "table" and f.__fn then return f.__fn end error("関数ではありません") end
PYF.__int = function(a) local f = P.pyfn(a[1]); return P.calc().nint(function(x) return pynum(f(x)) end, pynum(a[2]), pynum(a[3])) end
PYF.__int_indef = function(a) local f = P.pyfn(a[1]); return { __fn = function(x) return P.calc().nint(function(t) return pynum(f(t)) end, 0, pynum(x)) end } end
PYF.__lim = function(a) local f = P.pyfn(a[1]); return P.calc().nlim(function(x) return pynum(f(x)) end, pynum(a[2])) end
PYF.__d = function(a) local f = P.pyfn(a[1]); return P.calc().nder(function(x) return pynum(f(x)) end, pynum(a[2]), a[3] and math.floor(pynum(a[3])) or 1) end
function P.calc_needed(s) return P.calc_src ~= nil and P.calc().needed(s, "python") end
PYF.dot = function(a) local t = 0; local p, q = pylist(a[1]), pylist(a[2]); for i = 1, #p do t = t + pynum(p[i]) * pynum(q[i]) end; return t end
-- 不確かさ・記号計算 (この言語の機能) はそのまま使える
for _, nm in ipairs({ "meas", "stdev", "sem", "val", "err", "relerr", "meanval" }) do PYF[nm] = function(a) return NAMED[nm](table.unpack(a)) end end
PYF.ufloat = function(a) return U.meas(pynum(a[1]), pynum(a[2])) end
-- matplotlib
PYF.plot = function(a, kw) plt_add(a, kw, false) end
PYF.scatter = function(a, kw) plt_add(a, kw, true) end
PYF.xlabel = function(a) PLT.labels.x = tostring(a[1]) end
PYF.ylabel = function(a) PLT.labels.y = tostring(a[1]) end
PYF.title = function(a) PLT.labels.title = tostring(a[1]) end
PYF.set_xlabel, PYF.set_ylabel, PYF.set_title = PYF.xlabel, PYF.ylabel, PYF.title
PYF.legend = function() PLT.legend = true end
PYF.grid = function() end
PYF.figure = function() end
PYF.xlim = function(a) PLT.xlim = { pynum(a[1]), pynum(a[2]) } end
PYF.ylim = function(a) PLT.ylim = { pynum(a[1]), pynum(a[2]) } end
PYF.set_xlim, PYF.set_ylim = PYF.xlim, PYF.ylim
PYF.show = function() plt_flush() end
PYF.savefig = function() plt_flush() end
PYF.close = function() plt_flush() end
PYF.tight_layout = function() end
PYF.subplots = function() return { { __plt = true }, { __plt = true } } end

function P.pycall(n, env)
  local name = n.name
  -- ユーザー定義関数・lambda
  local fobj = env[name]; if fobj == nil then fobj = V[name] end
  if type(fobj) == "table" and fobj.__fn then
    local args = {}
    for i, a in ipairs(n.args) do args[i] = ev(a, env) end
    return true, fobj.__fn(table.unpack(args))
  end
  if F[name] and F[name].native then
    local args = {}
    for i, a in ipairs(n.args) do args[i] = ev(a, env) end
    return true, F[name].native(table.unpack(args))
  end
  local short = name:match("([^.]+)$")
  -- リストのメソッド  lst.append(x)
  if name:find(".", 1, true) then
    local obj, meth = name:match("^(.-)%.([^.]+)$")
    local ov = env[obj]; if ov == nil then ov = V[obj] end
    if type(ov) == "table" and getmetatable(ov) == nil then
      if meth == "append" then ov[#ov + 1] = ev(n.args[1], env); return true, nil end
      if meth == "pop" then return true, table.remove(ov, n.args[1] and (pynum(ev(n.args[1], env)) + 1) or #ov) end
      if meth == "sort" then table.sort(ov, function(p, q) return pynum(p) < pynum(q) end); return true, nil end
      if meth == "reverse" then local r = {}; for i = #ov, 1, -1 do r[#r + 1] = ov[i] end; for i = 1, #ov do ov[i] = r[i] end; return true, nil end
    end
    if isV(ov) then
      if meth == "sum" then return true, PYF.sum({ ov }) end
      if meth == "mean" then return true, PYF.mean({ ov }) end
      if meth == "tolist" then return true, ov.v end
    end
    if type(ov) == "string" then
      if meth == "upper" then return true, ov:upper() elseif meth == "lower" then return true, ov:lower() end
      if meth == "format" then
        local args, i = {}, 0
        for k, a in ipairs(n.args) do args[k] = ev(a, env) end
        return true, (ov:gsub("{([^}]*)}", function(spec) i = i + 1; return pyfmt(args[i], spec:match(":(.*)$")) end))
      end
    end
  end
  local f = PYF[short]
  if not f then return false end
  local args, kw = {}, {}
  for i, a in ipairs(n.args) do args[i] = ev(a, env) end
  for k, t in pairs(n.kw or {}) do kw[k] = ev(t, env) end
  return true, f(args, kw)
end

function P.python_run(lines)
  local body = P.python_parse(lines)
  P.pyon = true
  V.True, V.False = true, false
  local ok, e = pcall(exec_body, body)
  P.pyon = false
  plt_flush()
  if not ok and not (type(e) == "table") then warn("実行エラー: " .. tostring(e)) end
end
end   -- (Python 実行部分の局所変数をここで閉じる)

----------------------------------------------------------------------
-- 物理シミュレーション: \begin{simulation}[kind=pendulum, T=8, fps=20, ...] (旧 pysim / tlsim も同じ)
--   pendulum / projectile / spring / orbit: 運動方程式をルンゲ-クッタ法 (RK4) で解き、TikZ のアニメーションにする
--   grs: 木星の大赤斑 (2次元渦度方程式 + 受動トレーサー、擬スペクトル法 + RK4)。雲の色は PNG で書き出す
-- 結果は _protex_sim/<種類>_<ハッシュ>/ に保存し、同じ指定なら 2 回目からは計算しない。
----------------------------------------------------------------------
do
local SUB = 8
local function fx(x) return string.format("%.3f", x) end
local function gnum(v) return string.format("%.3g", v) end

local function sim_hash(s)
  local h = 5381
  for i = 1, #s do h = (h * 33 + s:byte(i)) % 4294967296 end
  return string.format("%08x", h)
end

local function rk4(f, y0, dt, n)
  local m = #y0
  local Y, y = {}, {}
  for j = 1, m do y[j] = y0[j] end
  for i = 1, n do
    local c = {}
    for j = 1, m do c[j] = y[j] end
    Y[i] = c
    local k1 = f(y)
    local t = {}
    for j = 1, m do t[j] = y[j] + dt / 2 * k1[j] end
    local k2 = f(t)
    t = {}
    for j = 1, m do t[j] = y[j] + dt / 2 * k2[j] end
    local k3 = f(t)
    t = {}
    for j = 1, m do t[j] = y[j] + dt * k3[j] end
    local k4 = f(t)
    for j = 1, m do y[j] = y[j] + dt / 6 * (k1[j] + 2 * k2[j] + 2 * k3[j] + k4[j]) end
  end
  return Y
end

local function polyline(pts, style)
  if #pts < 2 then return "" end
  local s = {}
  for i, p in ipairs(pts) do s[i] = "(" .. fx(p[1]) .. "," .. fx(p[2]) .. ")" end
  return "\\draw[" .. style .. "] " .. table.concat(s, "--\n") .. ";\n"
end

local function seg(x1, y1, x2, y2, style)
  return "\\draw[" .. style .. "] (" .. fx(x1) .. "," .. fx(y1) .. ")--(" .. fx(x2) .. "," .. fx(y2) .. ");\n"
end

local function label(x, y, anchor, text, extra)
  return "\\node[font=\\scriptsize,anchor=" .. anchor .. (extra and ("," .. extra) or "") .. "] at (" .. fx(x) .. "," .. fx(y) .. "){" .. text .. "};\n"
end

-- 右側の「時間変化」のグラフ。vs[k] は k-1 コマ目の値 (k=1..i+1 まで描く)
local function tplot(vs, i, fps, T, lo, hi, xl, yl, col)
  local x0, y0, w, h = 7.0, 0.0, 5.4, 3.2
  local o = { "\\draw[gray] (" .. fx(x0) .. "," .. fx(y0) .. ") rectangle (" .. fx(x0 + w) .. "," .. fx(y0 + h) .. ");\n" }
  if lo < 0 and hi > 0 then
    local zy = y0 + h * (0 - lo) / (hi - lo)
    o[#o + 1] = seg(x0, zy, x0 + w, zy, "gray!50,dashed")
  end
  local pts, stride = {}, math.max(1, (i + 1) // 100)
  for k = 1, i + 1, stride do
    local v = math.max(lo, math.min(hi, vs[k]))
    pts[#pts + 1] = { x0 + w * ((k - 1) / fps) / T, y0 + h * (v - lo) / (hi - lo) }
  end
  o[#o + 1] = polyline(pts, "thick," .. col)
  o[#o + 1] = label(x0, y0, "north", "0") .. label(x0 + w, y0, "north", gnum(T))
  o[#o + 1] = label(x0, y0, "east", gnum(lo)) .. label(x0, y0 + h, "east", gnum(hi))
  o[#o + 1] = label(x0 + w / 2, y0 - 0.35, "north", xl)
  o[#o + 1] = label(x0 - 0.75, y0 + h / 2, "south", yl, "rotate=90")
  return table.concat(o)
end

local SIMS = {}

SIMS.pendulum = { T = 8, def = { theta0 = 1.2, L = 1.0, g = 9.81, c = 0.0 },
  title = "$\\ddot\\theta=-\\frac{g}{L}\\sin\\theta-c\\,\\dot\\theta$",
  build = function(p, n, fps, T)
    local Y = rk4(function(y) return { y[2], -p.g / p.L * math.sin(y[1]) - p.c * y[2] } end, { p.theta0, 0 }, 1 / (fps * SUB), n * SUB)
    local sc, ox, oy = 2.0 / p.L, 2.6, 2.6
    local vs = {}
    for k = 1, n do vs[k] = Y[(k - 1) * SUB + 1][1] end
    local m = math.abs(p.theta0) * 1.2
    local function pos(th) return ox + sc * p.L * math.sin(th), oy - sc * p.L * math.cos(th) end
    return function(i)
      local tr = {}
      for k = math.max(0, i - 40), i do local a, b = pos(vs[k + 1]); tr[#tr + 1] = { a, b } end
      local x, y = pos(vs[i + 1])
      return polyline(tr, "red!35,thick") .. seg(ox, oy, x, y, "very thick")
        .. "\\fill[red] (" .. fx(x) .. "," .. fx(y) .. ") circle(0.22);\\fill (" .. fx(ox - 0.08) .. "," .. fx(oy - 0.08) .. ") rectangle +(0.16,0.16);\n"
        .. tplot(vs, i, fps, T, -m, m, "$t$ [s]", "$\\theta$ [rad]", "blue")
    end
  end }

SIMS.projectile = { T = 8, def = { v0 = 20.0, angle = 45.0, g = 9.81, k = 0.0 },
  title = "$\\ddot{\\mathbf{r}}=-g\\,\\hat{y}-k|\\mathbf{v}|\\mathbf{v}$",
  build = function(p, n, fps, T)
    local a = math.rad(p.angle)
    local Y = rk4(function(y)
      local v = math.sqrt(y[3] ^ 2 + y[4] ^ 2)
      return { y[3], y[4], -p.k * v * y[3], -p.g - p.k * v * y[4] }
    end, { 0, 0, p.v0 * math.cos(a), p.v0 * math.sin(a) }, 1 / (fps * SUB), n * SUB)
    for s = 2, #Y do                                   -- 着地後は静止
      if Y[s][2] < 0 then
        local last = Y[s - 1]
        for r = s, #Y do Y[r] = { last[1], last[2], 0, 0 } end
        break
      end
    end
    local xmax, ymax = 1e-9, 1e-9
    for _, s in ipairs(Y) do xmax = math.max(xmax, s[1]); ymax = math.max(ymax, s[2]) end
    xmax, ymax = xmax * 1.05 + 1e-9, ymax * 1.2 + 1e-9
    local W, H = 5.2, 3.2
    local function map(x, y) return W * x / xmax, H * (y + 0.05 * ymax) / (1.05 * ymax) end
    local sp = {}
    for k = 1, n do local s = Y[(k - 1) * SUB + 1]; sp[k] = math.sqrt(s[3] ^ 2 + s[4] ^ 2) end
    return function(i)
      local tr = {}
      for k = 0, i do local s = Y[k * SUB + 1]; local a1, b1 = map(s[1], s[2]); tr[#tr + 1] = { a1, b1 } end
      local s = Y[i * SUB + 1]
      local x, y = map(s[1], s[2])
      local _, gy = map(0, 0)
      return "\\draw[gray] (0,0) rectangle (" .. fx(W) .. "," .. fx(H) .. ");\n" .. seg(0, gy, W, gy, "thick")
        .. polyline(tr, "red!50,thick") .. "\\fill[red] (" .. fx(x) .. "," .. fx(y) .. ") circle(0.18);\n"
        .. label(0, 0, "north", "0") .. label(W, 0, "north", gnum(xmax)) .. label(W / 2, -0.35, "north", "$x$ [m]")
        .. label(-0.1, H, "east", gnum(ymax)) .. label(-0.75, H / 2, "south", "$y$ [m]", "rotate=90")
        .. tplot(sp, i, fps, T, 0, p.v0 * 1.1, "$t$ [s]", "$|v|$ [m/s]", "blue")
    end
  end }

SIMS.spring = { T = 10, def = { k = 10.0, m = 1.0, x0 = 1.0, c = 0.3 },
  title = "$m\\ddot x=-kx-c\\dot x$",
  build = function(p, n, fps, T)
    local Y = rk4(function(y) return { y[2], (-p.k * y[1] - p.c * y[2]) / p.m } end, { p.x0, 0 }, 1 / (fps * SUB), n * SUB)
    local vs = {}
    for k = 1, n do vs[k] = Y[(k - 1) * SUB + 1][1] end
    local A = math.abs(p.x0) * 1.3
    local sc = 5.2 / (2.5 * A)
    local ox, oy = 5.2 / 2, 1.6
    local function X(x) return ox + sc * x end
    return function(i)
      local pos = vs[i + 1]
      local zz = {}
      local x1, x2 = -A * 1.15, pos - 0.12 * A
      for q = 0, 28 do
        local xx = x1 + (x2 - x1) * q / 28
        local yy = 0
        if q >= 1 and q <= 27 then yy = (q % 2 == 1) and 0.08 * A or -0.08 * A end
        zz[#zz + 1] = { X(xx), oy + sc * yy }
      end
      return seg(X(-A * 1.15), oy - 0.3 * A * sc, X(-A * 1.15), oy + 0.3 * A * sc, "line width=2pt")
        .. polyline(zz, "thick")
        .. "\\fill[red] (" .. fx(X(pos - 0.12 * A)) .. "," .. fx(oy - 0.12 * A * sc) .. ") rectangle (" .. fx(X(pos + 0.12 * A)) .. "," .. fx(oy + 0.12 * A * sc) .. ");\n"
        .. tplot(vs, i, fps, T, -A, A, "$t$ [s]", "$x$ [m]", "blue")
    end
  end }

SIMS.orbit = { T = 12, def = { v = 0.8, GM = 1.0 },
  title = "$\\ddot{\\mathbf{r}}=-GM\\,\\mathbf{r}/|\\mathbf{r}|^{3}$",
  build = function(p, n, fps, T)
    local GM = p.GM
    local Y = rk4(function(y)
      local r3 = (y[1] ^ 2 + y[2] ^ 2) ^ 1.5
      return { y[3], y[4], -GM * y[1] / r3, -GM * y[2] / r3 }
    end, { 1.0, 0, 0, p.v * math.sqrt(GM) }, 1 / (fps * SUB), n * SUB)
    local R = 1e-9
    for _, s in ipairs(Y) do R = math.max(R, math.abs(s[1]), math.abs(s[2])) end
    R = R * 1.15
    local E = {}
    for k = 1, n do
      local s = Y[(k - 1) * SUB + 1]
      E[k] = 0.5 * (s[3] ^ 2 + s[4] ^ 2) - GM / math.sqrt(s[1] ^ 2 + s[2] ^ 2)
    end
    local e0 = E[1]
    local sc, cx, cy = 3.2 / (2 * R), 2.6, 1.6
    return function(i)
      local tr = {}
      for k = 0, i do local s = Y[k * SUB + 1]; tr[#tr + 1] = { cx + sc * s[1], cy + sc * s[2] } end
      local s = Y[i * SUB + 1]
      return "\\draw[gray] (" .. fx(cx - 1.6) .. ",0) rectangle (" .. fx(cx + 1.6) .. ",3.2);\n"
        .. polyline(tr, "blue!50,thick") .. "\\fill[yellow!80!orange,draw=black] (" .. fx(cx) .. "," .. fx(cy) .. ") circle(0.2);\n"
        .. "\\fill[red] (" .. fx(cx + sc * s[1]) .. "," .. fx(cy + sc * s[2]) .. ") circle(0.1);\n"
        .. tplot(E, i, fps, T, e0 - math.abs(e0) * 0.5 - 1e-3, e0 + math.abs(e0) * 0.5 + 1e-3, "$t$", "energy", "green!50!black")
    end
  end }

-- ---- 木星の大赤斑 --------------------------------------------------
local function mkfft(n)
  local lg = 0
  while (1 << lg) < n do lg = lg + 1 end
  if (1 << lg) ~= n then error("grs: nx, ny は 2 のべきにしてください") end
  local rev, cs, sn = {}, {}, {}
  for i = 0, n - 1 do
    local r, x = 0, i
    for _ = 1, lg do r = (r << 1) | (x & 1); x = x >> 1 end
    rev[i] = r
  end
  for k = 0, n // 2 - 1 do cs[k] = math.cos(2 * math.pi * k / n); sn[k] = math.sin(2 * math.pi * k / n) end
  return function(re, im, sign)
    for i = 0, n - 1 do
      local j = rev[i]
      if j > i then re[i], re[j] = re[j], re[i]; im[i], im[j] = im[j], im[i] end
    end
    local len = 2
    while len <= n do
      local half, step = len // 2, n // len
      for s = 0, n - 1, len do
        local k = 0
        for a = s, s + half - 1 do
          local b = a + half
          local wr, wi = cs[k], sign * sn[k]
          local xr = re[b] * wr - im[b] * wi
          local xi = re[b] * wi + im[b] * wr
          re[b] = re[a] - xr; im[b] = im[a] - xi
          re[a] = re[a] + xr; im[a] = im[a] + xi
          k = k + step
        end
      end
      len = len * 2
    end
  end
end

local function mkfft2(NX, NY)
  local f1, f2 = mkfft(NX), mkfft(NY)
  local rr, ri, cr, ci = {}, {}, {}, {}
  return function(re, im, sign)
    for j = 0, NY - 1 do
      local o = j * NX
      for i = 0, NX - 1 do rr[i] = re[o + i]; ri[i] = im[o + i] end
      f1(rr, ri, sign)
      for i = 0, NX - 1 do re[o + i] = rr[i]; im[o + i] = ri[i] end
    end
    for i = 0, NX - 1 do
      for j = 0, NY - 1 do cr[j] = re[j * NX + i]; ci[j] = im[j * NX + i] end
      f2(cr, ci, sign)
      for j = 0, NY - 1 do re[j * NX + i] = cr[j]; im[j * NX + i] = ci[j] end
    end
  end
end

local function be32(v) return string.char((v >> 24) & 255, (v >> 16) & 255, (v >> 8) & 255, v & 255) end
local function write_png(path, W, H, raw)
  local function chunk(t, d) return be32(#d) .. t .. d .. be32(zlib.crc32(0, t .. d)) end
  local f = io.open(path, "wb")
  if not f then return false end
  f:write("\137PNG\r\n\26\n", chunk("IHDR", be32(W) .. be32(H) .. "\8\2\0\0\0"), chunk("IDAT", zlib.compress(raw)), chunk("IEND", ""))
  f:close()
  return true
end

local JUP = { { 0, 246, 239, 224 }, { .25, 233, 211, 176 }, { .5, 185, 133, 88 }, { .75, 196, 103, 62 }, { 1, 179, 38, 30 } }
local LUT = {}
for q = 0, 255 do
  local v = q / 255
  local c1, c2 = JUP[1], JUP[#JUP]
  for s = 1, #JUP - 1 do if v >= JUP[s][1] and v <= JUP[s + 1][1] then c1, c2 = JUP[s], JUP[s + 1] end end
  local t = (c2[1] == c1[1]) and 0 or (v - c1[1]) / (c2[1] - c1[1])
  LUT[q] = string.char(math.floor(c1[2] + t * (c2[2] - c1[2]) + .5), math.floor(c1[3] + t * (c2[3] - c1[3]) + .5), math.floor(c1[4] + t * (c2[4] - c1[4]) + .5))
end

SIMS.grs = { T = 8, def = { U = 1.0, A = 15.0, n = 1.0, a = 0.17, b = 0.10, beta = 0.0, kd2 = 20.0, lx = 3.0, nx = 128, ny = 32,
                           mu = 0.5, nu = 2e-4, speed = 0.4, scale = 3, dtmax = 0.008 },
  title = "Jupiter's Great Red Spot -- 2D vorticity model + passive tracer",
  build = function(p, n, fps, T, dir)
    local NX, NY, LX, LY = math.floor(p.nx), math.floor(p.ny), p.lx, 1.0
    local N = NX * NY
    local fft2, fy1 = mkfft2(NX, NY), mkfft(NY)
    local KX, KY = {}, {}
    for i = 0, NX - 1 do KX[i] = 2 * math.pi * ((i <= NX // 2) and i or i - NX) / LX end
    for j = 0, NY - 1 do KY[j] = 2 * math.pi * ((j <= NY // 2) and j or j - NY) / LY end
    local kxmax, kymax = 2 * math.pi * (NX // 2) / LX, 2 * math.pi * (NY // 2) / LY
    local K2, K2i, mask = {}, {}, {}
    for j = 0, NY - 1 do for i = 0, NX - 1 do
      local id = j * NX + i
      K2[id] = KX[i] ^ 2 + KY[j] ^ 2
      local den = K2[id] + p.kd2
      K2i[id] = (den == 0) and 0 or 1 / den
      mask[id] = (math.abs(KX[i]) < 2 / 3 * kxmax and math.abs(KY[j]) < 2 / 3 * kymax) and 1 or 0
    end end
    local y0 = 23.0 / 45.0
    local function field(fn)
      local re, im = {}, {}
      for j = 0, NY - 1 do for i = 0, NX - 1 do re[j * NX + i] = fn(i * LX / NX, j * LY / NY); im[j * NX + i] = 0.0 end end
      return re, im
    end
    local function spec(fn) local re, im = field(fn); fft2(re, im, -1); return re, im end
    local function ph(y) return 2 * math.pi * p.n * (y - y0) / LY end
    local function zjf(x, y) return p.U * (2 * math.pi * p.n / LY) * math.cos(ph(y)) end
    local function r2f(x, y) return ((x - LX / 2) / p.a) ^ 2 + ((y - y0) / p.b) ^ 2 end
    local function c0f(x, y) return 0.30 - 0.22 * math.cos(ph(y)) end
    local zjr, zji = spec(zjf)
    local c0r, c0i = spec(c0f)
    local zr, zi = spec(function(x, y) return zjf(x, y) + p.A * math.exp(-r2f(x, y)) end)
    local cr, ci = spec(function(x, y)
      local w = math.exp(-r2f(x, y) / 0.8)
      return c0f(x, y) * (1 - w) + 0.97 * w
    end)
    local zmax = -1e30
    do
      local a, b = field(function(x, y) return zjf(x, y) + p.A * math.exp(-r2f(x, y)) end)
      for id = 0, N - 1 do zmax = math.max(zmax, a[id]) end
    end
    local tau = 4 * math.pi / zmax
    -- 帯状平均の東西風 (i = 0 の列から)
    local ur, ui = {}, {}
    local function zonal_u(zre, zim)
      for j = 0, NY - 1 do
        local id = j * NX
        local pr, pi = -zre[id] * K2i[id], -zim[id] * K2i[id]
        ur[j] = KY[j] * pi; ui[j] = -KY[j] * pr          -- -i ky psi
      end
      fy1(ur, ui, 1)
      local out = {}
      for j = 0, NY - 1 do out[j] = ur[j] / N end
      return out
    end
    local ujet = zonal_u(zjr, zji)
    local Ur, Ui, Zr, Zi, Cr, Ci, Hr, Hi = {}, {}, {}, {}, {}, {}, {}, {}
    local mu, nu, kap, beta = p.mu, p.nu, 1e-4, p.beta
    local invN = 1.0 / N
    local function rhs(a1, a2, a3, a4, d1, d2, d3, d4)
      for id = 0, N - 1 do
        local i, j = id % NX, id // NX
        local m, kxv, kyv = mask[id], KX[i], KY[j]
        local q = K2i[id] * m
        local pr, pi = -a1[id] * q, -a2[id] * q
        Ur[id] = kyv * pi - kxv * pr
        Ui[id] = -kyv * pr - kxv * pi
        local x, y = a1[id] * m, a2[id] * m
        Zr[id] = -kxv * y - kyv * x
        Zi[id] = kxv * x - kyv * y
        x, y = a3[id] * m, a4[id] * m
        Cr[id] = -kxv * y - kyv * x
        Ci[id] = kxv * x - kyv * y
      end
      fft2(Ur, Ui, 1); fft2(Zr, Zi, 1); fft2(Cr, Ci, 1)
      for id = 0, N - 1 do
        local u, v = Ur[id] * invN, Ui[id] * invN
        Hr[id] = u * Zr[id] * invN + v * Zi[id] * invN
        Hi[id] = u * Cr[id] * invN + v * Ci[id] * invN
      end
      fft2(Hr, Hi, -1)
      for id = 0, N - 1 do
        local i, j = id % NX, id // NX
        local nid = ((NY - j) % NY) * NX + ((NX - i) % NX)
        local h1r, h1i, h2r, h2i = Hr[id], Hi[id], Hr[nid], -Hi[nid]
        local m, kxv = mask[id], KX[i]
        local Ahr, Ahi = (h1r + h2r) / 2, (h1i + h2i) / 2
        local Bhr, Bhi = (h1i - h2i) / 2, -(h1r - h2r) / 2
        local zon = (i == 0) and 1 or 0
        local pr, pi = -a1[id] * K2i[id] * m, -a2[id] * K2i[id] * m
        d1[id] = -Ahr * m + beta * kxv * pi - mu * zon * (a1[id] - zjr[id]) - nu * K2[id] * a1[id]
        d2[id] = -Ahi * m - beta * kxv * pr - mu * zon * (a2[id] - zji[id]) - nu * K2[id] * a2[id]
        d3[id] = -Bhr * m - kap * K2[id] * a3[id] - 0.2 * zon * (a3[id] - c0r[id])
        d4[id] = -Bhi * m - kap * K2[id] * a4[id] - 0.2 * zon * (a4[id] - c0i[id])
      end
    end
    local function newset()
      local t = {}
      for a = 1, 4 do local x = {}; for i = 0, N - 1 do x[i] = 0.0 end; t[a] = x end
      return t
    end
    local St, Tm, k1, k2, k3, k4 = { zr, zi, cr, ci }, newset(), newset(), newset(), newset(), newset()
    local function R(s, o) rhs(s[1], s[2], s[3], s[4], o[1], o[2], o[3], o[4]) end
    local function comb(base, k, h) for a = 1, 4 do local d, b, kk = Tm[a], base[a], k[a]; for i = 0, N - 1 do d[i] = b[i] + h * kk[i] end end end
    local dt_frame = p.speed / fps
    local nsub = math.max(1, math.ceil(dt_frame / (type(p.dtmax) == "number" and p.dtmax or 0.008)))
    local dt = dt_frame / nsub
    -- 画像 (PNG)
    local sc = math.max(1, math.floor(p.scale))
    local W, H = NX * sc, NY * sc
    local tr, ti = {}, {}
    local function snapshot(i)
      for id = 0, N - 1 do tr[id] = St[3][id]; ti[id] = St[4][id] end
      fft2(tr, ti, 1)
      local rows = {}
      for r = 0, H - 1 do
        local fy = (NY - 1) - ((r + 0.5) / sc - 0.5)
        fy = math.max(0, math.min(NY - 1, fy))
        local j0 = math.floor(fy); local j1 = math.min(NY - 1, j0 + 1); local ty = fy - j0
        local row = { "\0" }
        for X = 0, W - 1 do
          local gx = (X + 0.5) / sc - 0.5
          local i0 = math.floor(gx); local tx = gx - i0
          local ia, ib = i0 % NX, (i0 + 1) % NX
          local v = (tr[j0 * NX + ia] * (1 - tx) + tr[j0 * NX + ib] * tx) * (1 - ty) + (tr[j1 * NX + ia] * (1 - tx) + tr[j1 * NX + ib] * tx) * ty
          v = v * invN
          if v < 0 then v = 0 elseif v > 1 then v = 1 end
          row[#row + 1] = LUT[math.floor(v * 255 + .5)]
        end
        rows[#rows + 1] = table.concat(row)
      end
      write_png(string.format("%s/f%04d.png", dir, i), W, H, table.concat(rows))
    end
    local winds = {}
    for i = 0, n - 1 do
      snapshot(i)
      local uz = zonal_u(St[1], St[2])
      winds[i + 1] = uz
      for _ = 1, nsub do
        R(St, k1); comb(St, k1, dt / 2); R(Tm, k2); comb(St, k2, dt / 2); R(Tm, k3); comb(St, k3, dt); R(Tm, k4)
        for a = 1, 4 do
          local s, A1, A2, A3, A4 = St[a], k1[a], k2[a], k3[a], k4[a]
          for id = 0, N - 1 do s[id] = s[id] + dt / 6 * (A1[id] + 2 * A2[id] + 2 * A3[id] + A4[id]) end
        end
      end
      if i % 10 == 0 and texio and texio.write_nl then texio.write_nl("protex: grs " .. i .. "/" .. n) end
    end
    local pw, ph_, px0 = 9.6, 3.2, 10.4
    local function wind(u, style)
      local pts = {}
      for j = 0, NY - 1 do
        local v = math.max(-1.4, math.min(1.4, u[j]))
        pts[#pts + 1] = { px0 + 3.0 * (v + 1.4) / 2.8, ph_ * (j + 0.5) / NY }
      end
      return polyline(pts, style)
    end
    return function(i)
      local o = { "\\node[anchor=south west,inner sep=0] at (0,0){\\includegraphics[width=" .. fx(pw) .. "cm,height=" .. fx(ph_) .. "cm]{" .. string.format("%s/f%04d.png", dir, i) .. "}};\n",
        "\\draw[gray] (0,0) rectangle (" .. fx(pw) .. "," .. fx(ph_) .. ");\n" }
      for _, lat in ipairs({ -40, -30, -20, -10 }) do o[#o + 1] = label(0, ph_ * (lat + 45) / 45, "east", tostring(lat)) end
      for _, lon in ipairs({ 0, 45, 90, 135 }) do o[#o + 1] = label(pw * lon / 135, 0, "north", tostring(lon)) end
      o[#o + 1] = label(pw / 2, -0.35, "north", "longitude [deg] (local plane)")
      o[#o + 1] = label(-0.75, ph_ / 2, "south", "latitude [deg]", "rotate=90")
      o[#o + 1] = label(0.1, ph_ - 0.1, "north west", string.format("$t=%.1f$ rotations of the vortex core", i * dt_frame / tau), "fill=white,fill opacity=0.7,text opacity=1")
      o[#o + 1] = "\\draw[gray] (" .. fx(px0) .. ",0) rectangle (" .. fx(px0 + 3) .. "," .. fx(ph_) .. ");\n"
      o[#o + 1] = seg(px0, ph_ * 23 / 45, px0 + 3, ph_ * 23 / 45, "black!50,thin")
      o[#o + 1] = seg(px0 + 1.5, 0, px0 + 1.5, ph_, "gray!40,dashed")
      o[#o + 1] = wind(ujet, "gray,dashed") .. wind(winds[i + 1], "red,thick")
      o[#o + 1] = label(px0 + 1.5, -0.35, "north", "$\\bar u$ (zonal wind)")
      return table.concat(o)
    end
  end }

-- 実行: 文書に \input する TeX を作り (キャッシュ済みなら計算しない)、\input の行を返す
function P.run_sim(kind, opts)
  local sim = SIMS[kind]
  if not sim then
    warn("simulation: 未知の種類 " .. tostring(kind) .. " (pendulum / projectile / spring / orbit / grs)")
    return ""
  end
  local p = {}
  for k, v in pairs(sim.def) do p[k] = (type(opts[k]) == "number") and opts[k] or v end
  local fps = (type(opts.fps) == "number") and opts.fps or 20
  local T = (type(opts.T) == "number") and opts.T or sim.T
  local n = math.max(2, math.floor(T * fps))
  local keys = {}
  for k in pairs(sim.def) do keys[#keys + 1] = k .. "=" .. tostring(p[k]) end
  table.sort(keys)
  local dir = "_protex_sim/" .. kind .. "_" .. sim_hash("v1|" .. table.concat(keys, ",") .. "|" .. fps .. "|" .. T)
  local out = dir .. "/out.tex"
  local g = io.open(out, "rb")
  if g then g:close(); return "\\input{" .. out .. "}" end
  if lfs then lfs.mkdir("_protex_sim"); lfs.mkdir(dir) end
  local frame = sim.build(p, n, fps, T, dir)
  local fr = {}
  for i = 0, n - 1 do
    fr[#fr + 1] = "\\begin{tikzpicture}\n\\useasboundingbox (-1.1,-1.0) rectangle (13.6,4.1);\n"
      .. "\\node[font=\\small] at (6.2,3.75){" .. sim.title .. "};\n" .. frame(i) .. "\\end{tikzpicture}\n"
  end
  local f = io.open(out, "wb")
  if not f then warn("simulation: " .. dir .. " に書けません"); return "" end
  f:write("\\begin{center}\\begin{animateinline}[autoplay,loop]{", num_s(fps), "}\n", table.concat(fr, "\\newframe\n"), "\\end{animateinline}\\end{center}\n")
  f:close()
  return "\\input{" .. out .. "}"
end
end   -- (シミュレーションの局所変数をここで閉じる)

----------------------------------------------------------------------
-- python.sty (旧): 本物の Python を呼ぶ橋渡し (環境 pyext / pysim / pyanim)。純TeX の \begin{python} とは別
--   \begin{python}   Python のコードそのもの (emit(...) で文書に書く、figure(fig) で図を入れる)
--   \begin{pyprog}   TeX の数式で書くプログラム (旧 tlprog)    \begin{pysym}  同じく記号計算 (sympy: 因数分解・積分・微分方程式など)
--   \begin{pysim}    物理シミュレーションのアニメーション      \begin{pyanim} Python コードで作るアニメーション
-- 初回だけ Python を起動し (lualatex の -shell-escape が必要)、結果は _protex_py/ に保存する。
-- 文書を変えなければ、2 回目からは Python も -shell-escape も要らない。
----------------------------------------------------------------------
local PYENV = { pyext = "tlpython", pyanim = "tlpy" }
local function djb2(s)
  local h = 5381
  for i = 1, #s do h = (h * 33 + s:byte(i)) % 4294967296 end
  return string.format("%08x", h)
end

function P.py_prepare()
  if P.py_ready then return end
  P.py_ready = true
  local fname = (status and status.filename) or ""
  local f = io.open(fname, "rb")
  if not f and tex and tex.jobname then f = io.open(tex.jobname .. ".tex", "rb") end
  if not f then warn("python: 文書ファイルを読めません"); return end
  local text = f:read("*a"); f:close()
  local chunks, cur = {}, nil
  for ln in (text .. "\n"):gmatch("([^\r\n]*)\r?\n") do
    local s = trim(ln)
    if cur then
      if s:match("^\\end%s*{" .. cur.name .. "}") then
        local body = table.concat(cur.lines, "\n")
        local env = PYENV[cur.name]
        if cur.name == "pysim" or cur.name == "pyanim" then
          chunks[#chunks + 1] = "\\" .. env .. (cur.opts and ("[" .. cur.opts .. "]") or "") .. "{" .. body .. "\n}"
        else
          chunks[#chunks + 1] = "\\begin{" .. env .. "}" .. (cur.opts and ("[" .. cur.opts .. "]") or "") .. "\n" .. body .. "\n\\end{" .. env .. "}"
        end
        cur = nil
      else cur.lines[#cur.lines + 1] = ln end
    else
      local nm, rest = s:match("^\\begin%s*{(%a+)}%s*(.*)$")
      if nm and PYENV[nm] then cur = { name = nm, lines = {}, opts = rest:match("^%[(.*)%]%s*$") } end
    end
  end
  if #chunks == 0 then return end
  local hash = djb2(table.concat(chunks, "\0"))
  P.py_dir = "_protex_py/" .. hash
  P.py_count = #chunks
  local cached = true
  for i = 1, #chunks do
    local g = io.open(P.py_dir .. "/out_" .. i .. ".tex", "rb")
    if g then g:close() else cached = false; break end
  end
  if cached then return end
  if not (status and status.shell_escape == 1) then
    P.py_error = "Python を実行するには lualatex に -shell-escape が必要です (latexmk なら、文書のフォルダに .latexmkrc を置く)"
    warn("python: " .. P.py_error)
    return
  end
  if lfs then lfs.mkdir("_protex_py"); lfs.mkdir(P.py_dir) end
  local cf = io.open(P.py_dir .. "/chunks.txt", "wb")
  if not cf then warn("python: _protex_py に書けません"); return end
  for _, c in ipairs(chunks) do cf:write("@@CHUNK\n", c, "\n") end
  cf:close()
  local home = os.getenv("PROTEX_HOME")
  if (not home or home == "") and token and token.get_macro then home = token.get_macro("protexpyhome") end
  if not home or home == "" then warn("python: 旧Python版のフォルダが分かりません (環境変数 PROTEX_HOME を設定してください)"); return end
  os.setenv("PYTHONPATH", home)
  os.setenv("PYTHONIOENCODING", "utf-8")
  local p = io.popen("python -m pybridge " .. P.py_dir .. "/chunks.txt " .. P.py_dir .. " 2>&1")
  if not p then warn("python: Python を起動できません"); return end
  local out = p:read("*a"); p:close()
  if out and out:find("%S") then warn("python: " .. out:gsub("%s+$", "")) end
end

function P.py_include(idx)
  if not P.py_dir then return "\\textbf{[python: 実行できませんでした" .. (P.py_error and (" -- " .. esc_text(P.py_error)) or "") .. "]}" end
  local path = P.py_dir .. "/out_" .. idx .. ".tex"
  local g = io.open(path, "rb")
  if not g then return "\\textbf{[python: 結果がありません " .. esc_text(path) .. "]}" end
  g:close()
  return "\\input{" .. path .. "}"
end

-- 状態
local S = { hide = false, hidebuf = nil, comment = false, math = false, pend = nil, depth = 0, prog = nil, py = nil, pyn = 0 }
P.S = S
local MATHENV = { align = 1, ["align*"] = 1, alignat = 1, ["alignat*"] = 1, equation = 1, ["equation*"] = 1, gather = 1,
                  ["gather*"] = 1, multline = 1, ["multline*"] = 1, flalign = 1, ["flalign*"] = 1, eqnarray = 1, ["eqnarray*"] = 1 }

function P.process_line(line)
  local stripped = trim(line)
  -- 普通のコメント環境
  if S.comment then
    if stripped:match("^\\end%s*{t?l?comment}") then S.comment = false end
    return ""
  end
  if stripped:match("^\\begin%s*{t?l?comment}") then S.comment = true; return "" end
  -- ユーザーが書いた \newcommand / \def は、式の中でも使えるように覚えておく (行はそのまま TeX にも渡す)
  if stripped:sub(1, 1) == "\\" and not S.hide and not S.prog and not S.sim then pcall(P.capture_macro, stripped) end
  -- gnuplot 環境の中身は集めて、終わりで gnuplot に渡す
  if S.gp then
    if stripped:match("^\\end%s*{gnuplot}") then
      local gp = S.gp
      S.gp = nil
      if not P.gp_run then warn("gnuplot: protex.sty に入っていません"); return "" end
      for gi, gl in ipairs(gp.lines) do                          -- 図の中の文字に \pt{式} / \tl{式} が書ける (値や不確かさを図に入れる)
        if gl:find("\\pt", 1, true) or gl:find("\\tl", 1, true) then gp.lines[gi] = P.expand_inline(gl) end
      end
      local ok, res = pcall(P.gp_run, gp.lines, gp.opts)
      if ok then return res end
      warn("gnuplot: " .. tostring(res))
      return ""
    end
    S.gp.lines[#S.gp.lines + 1] = line
    return "%"
  end
  -- calcu 環境: align の上位互換。ふつうの align と同じに書けて (& \\ \label \notag \text …)、行の中の
  --   {k}{R} =           → k R = 値 (半コメント文で定義した文字の積を計算して、= の右に自動で書く)
  --   {k}{R} \approx[2]  → 小数第 2 位まで ([n] を省くと自然な桁数)
  --   定義していない文字は、その文字のまま残す。\begin{calcu}[num] で式番号をつける。
  -- fitalign 環境 (本文): 直前のフィットの式・係数・R^2 を align* で書く
  if S.fitalign then
    if stripped:match("^\\end%s*{fitalign}") then
      local fa = S.fitalign
      S.fitalign = nil
      local ok, res = pcall(function()
        local o = P.FIT.align_opts(fa.opt .. " " .. table.concat(fa.lines, " "))
        local list = P.fit_list or {}
        local fr = o.n and list[o.n] or list[#list]
        if o.names then
          fr = nil
          for _, nm in ipairs(o.names) do fr = fr or (P.fit_names or {})[P.fit_key(nm)] end
          if not fr then error("名前 " .. table.concat(o.names, ",") .. " のフィットがありません (\\equiv で名前を付ける)") end
        end
        if not fr then error("フィットの結果がありません (先に gnuplot の fit か \\tlplotdata[fit=...] を書く)") end
        return P.FIT.align_body(fr, o)
      end)
      if ok then return res end
      warn("fitalign: " .. tostring(res))
      return ""
    end
    S.fitalign.lines[#S.fitalign.lines + 1] = stripped
    return "%"
  end
  do
    local fb = stripped:match("^\\begin%s*{fitalign}%s*(.*)$")
    if fb and not S.hide and not S.prog then
      S.fitalign = { lines = {}, opt = fb }
      return "%"
    end
  end
  if S.calcu then
    if stripped:match("^\\end%s*{calcu}") then
      local cc = S.calcu
      S.calcu = nil
      local ok, res = pcall(P.calcu_build, cc.lines, cc.opts)
      if ok then return res end
      warn("calcu: " .. tostring(res))
      return ""
    end
    S.calcu.lines[#S.calcu.lines + 1] = line
    return "%"
  end  do
    local cb = stripped:match("^\\begin%s*{calcu}%s*(.*)$")
    if cb and not S.hide and not S.prog then
      S.calcu = { lines = {}, opts = parse_opts(cb:match("^%[(.*)%]%s*$")) }
      return "%"
    end
  end
  -- data 環境: \import{Excel}  \sheet{シート}  \data{名前 = K1:K3}  (範囲が 2 次元なら行列になる)
  if S.data then
    if stripped:match("^\\end%s*{data}") then
      local d = S.data
      S.data = nil
      local ok, drows = pcall(P.data_run, d.lines)
      if not ok then warn("data: " .. tostring(drows)); drows = nil end
      if S.hide and S.hidebuf then S.hidebuf[#S.hidebuf + 1] = { prog = { name = "data", buf = d.lines, rows = drows } } end   -- 半コメント文の文書にも載せる (読んだ値をすべて)
      return "%"
    end
    S.data.lines[#S.data.lines + 1] = stripped
    return "%"
  end
  if stripped:match("^\\begin%s*{data}") then
    S.data = { lines = {} }
    return "%"
  end
  do
    local gb = stripped:match("^\\begin%s*{gnuplot}%s*(.*)$")
    if gb and not S.hide and not S.prog then
      S.gp = { lines = {}, opts = parse_opts(gb:match("^%[(.*)%]%s*$")) }
      return "%"
    end
  end
  -- \protexdata{ファイル.xlsx}{シート名}: Excel の既定のファイル (式の中の K1:K3 が読む)
  do
    local df, sh = stripped:match("^\\protexdata%s*{([^}]*)}%s*{?([^}]*)}?")
    if df and P.XL then
      P.XL.file = trim(df); P.XL.sheet = (sh and trim(sh) ~= "") and trim(sh) or nil
      P.XL.cache = {}
      return "%"
    end
  end
  -- 半コメント文の中の Python / Fortran / Mathematica / tlprogram: 実行するが出力しない (順番どおりに実行される)
  if S.hide then
    if S.hideprog then
      local hp = S.hideprog
      if stripped:match("^\\end%s*{" .. hp.name .. "}") then
        S.hidebuf[#S.hidebuf + 1] = { prog = hp }
        S.hideprog = nil
      else hp.buf[#hp.buf + 1] = line end
      return ""
    end
    local pn, pb = stripped:match("^\\begin%s*{(%a+)}%s*(.*)$")
    if pn == "tlprogram" or pn == "fortran" or pn == "mathematica" or pn == "python" or pn == "pyprog" or pn == "pysym" or pn == "c" or pn == "Cplpl" or pn == "cpp" or pn == "java" or pn == "javascript" or pn == "js" or pn == "matlab" or pn == "octave" or pn == "julia" or pn == "R" or pn == "pythonpl" or pn == "mathematicapl" then
      local opts = parse_opts(pb:match("^%[(.*)%]%s*$"))
      if pn == "fortran" then opts.lang = "fortran" end
      if pn == "c" then opts.lang = "c" end
      if pn == "Cplpl" or pn == "cpp" then opts.lang = "cpp" end
      if pn == "java" then opts.lang = "java" end
      if pn == "javascript" or pn == "js" then opts.lang = "js" end
      if pn == "matlab" or pn == "octave" then opts.lang = "matlab" end
      if pn == "julia" then opts.lang = "julia" end
      if pn == "R" then opts.lang = "r" end
      if pn == "python" then opts.lang = "python" end
      if pn == "pythonpl" then opts.lang = "python"; opts.pl = true end
      if pn == "mathematicapl" then opts.mpl = true end
      if pn == "mathematica" or pn == "pysym" or pn == "mathematicapl" then
        if opts.sym == nil then opts.sym = true end
        if opts.echo == nil then opts.echo = true end
      end
      S.hideprog = { name = pn, opts = opts, buf = {} }
      return ""
    end
  end
  -- プログラム環境 (print / read / write を使う手続き型)
  if S.sim then                                         -- simulation 環境 (kind は opts か本文の1行目)
    if stripped:match("^\\end%s*{" .. S.sim.name .. "}") then
      local sm = S.sim
      S.sim = nil
      local kind = sm.opts.kind
      if type(kind) ~= "string" then
        for _, l in ipairs(sm.lines) do
          local w = trim((l:gsub("%%.*$", "")))
          if w ~= "" then kind = w; break end
        end
      end
      local ok, res = pcall(P.run_sim, kind, sm.opts)
      if ok then return res end
      warn("simulation: " .. tostring(res))
      return ""
    end
    S.sim.lines[#S.sim.lines + 1] = stripped
    return "%"
  end
  do
    local sn, sr = stripped:match("^\\begin%s*{(%a+)}%s*(.*)$")
    if sn == "simulation" or sn == "pysim" or sn == "tlsim" then
      S.sim = { name = sn, lines = {}, opts = parse_opts(sr:match("^%[(.*)%]%s*$")) }
      return "%"
    end
  end
  if S.py then                                          -- python.sty の環境: 中身は Python に渡す (ここでは読み飛ばす)
    if stripped:match("^\\end%s*{" .. S.py .. "}") then
      S.pyn = S.pyn + 1
      S.py = nil
      return P.py_include(S.pyn)
    end
    return "%"
  end
  do
    local yn = stripped:match("^\\begin%s*{(%a+)}")
    if yn and PYENV[yn] then
      P.py_prepare()
      S.py = yn
      return "%"
    end
  end
  if S.prog then
    if stripped:match("^\\end%s*{" .. S.prog.name .. "}") then
      local pr = S.prog
      S.prog = nil
      local ok, res = pcall(P.run_program, pr.buf, pr.opts)
      if ok then return res end
      warn("tlprogram: " .. tostring(res))
      return ""
    end
    S.prog.buf[#S.prog.buf + 1] = line
    return "%"
  end
  local pname, pbeg = stripped:match("^\\begin%s*{(%a+)}%s*(.*)$")
  if pname == "tlprogram" or pname == "fortran" or pname == "mathematica" or pname == "python" or pname == "pyprog" or pname == "pysym" or pname == "c" or pname == "Cplpl" or pname == "cpp" or pname == "java" or pname == "javascript" or pname == "js" or pname == "matlab" or pname == "octave" or pname == "julia" or pname == "R" or pname == "pythonpl" or pname == "mathematicapl" then
    local optstr = pbeg:match("^%[(.*)%]%s*$")
    local opts = parse_opts(optstr)
    if pname == "fortran" then opts.lang = "fortran" end
    if pname == "c" then opts.lang = "c" end
    if pname == "Cplpl" or pname == "cpp" then opts.lang = "cpp" end
    if pname == "java" then opts.lang = "java" end
    if pname == "javascript" or pname == "js" then opts.lang = "js" end
    if pname == "matlab" or pname == "octave" then opts.lang = "matlab" end
    if pname == "julia" then opts.lang = "julia" end
    if pname == "R" then opts.lang = "r" end
    if pname == "python" then opts.lang = "python" end
    if pname == "pythonpl" then opts.lang = "python"; opts.pl = true end
    if pname == "mathematicapl" then opts.mpl = true end
    if pname == "mathematica" or pname == "pysym" or pname == "mathematicapl" then                   -- Mathematica 風: 記号計算モード・各行の値を表示 (式は TeX で書く)
      if opts.sym == nil then opts.sym = true end
      if opts.echo == nil then opts.echo = true end
    end
    S.prog = { buf = {}, opts = opts, name = pname }
    return "%"
  end
  -- 半コメント文 (実行するが出力しない)
  if S.hide then
    if stripped:match("^\\end%s*{halfcomment}") or stripped:match("^\\end%s*{tlhide}") then
      S.hide = false
      P.record_half("halfcomment", S.hidebuf)
      P.run_hidden_mixed(S.hidebuf)
      S.hidebuf = nil
    else
      S.hidebuf[#S.hidebuf + 1] = line
    end
    return ""
  end
  if stripped:match("^\\begin%s*{halfcomment}") or stripped:match("^\\begin%s*{tlhide}") then
    S.hide = true; S.hidebuf = {}; return ""
  end
  -- %@ 行
  local atcode = stripped:match("^%%@%s?(.*)$")
  if atcode then
    P.record_half("at", { atcode })
    if S.pend then
      S.pend[#S.pend + 1] = atcode
      S.depth = S.depth + block_delta(atcode)
      if S.depth <= 0 then P.run_hidden(S.pend); S.pend = nil; S.depth = 0 end
    else
      local d = block_delta(atcode)
      if d > 0 then S.pend = { atcode }; S.depth = d
      else P.run_hidden({ atcode }) end
    end
    return line
  end
  if stripped:sub(1, 1) == "%" then return line end
  -- 通常の行
  local code, comment = split_comment(line)
  -- 数式環境の追跡
  local ob = code:match("\\begin%s*{([%a%*]+)}")
  local oe = code:match("\\end%s*{([%a%*]+)}")
  local in_math_now = S.math
  if ob and MATHENV[ob] then
    S.math = true
    local after = code:match("\\begin%s*{[%a%*]+}%s*(.*)$")
    if after and trim(after) ~= "" then
      local head = code:sub(1, #code - #after)
      code = head .. auto_math_line(after)
    end
    in_math_now = false
  elseif oe and MATHENV[oe] then
    S.math = false
    in_math_now = false
  elseif (function() local a = code:find("\\[", 1, true); return a and not code:sub(a + 2, a + 2):match("%a") end)() and not code:find("\\]", 1, true) then
    S.math = true
    in_math_now = false
  elseif code:find("\\]", 1, true) then
    S.math = false
    in_math_now = false
  end
  if in_math_now then code = auto_math_line(code) else code = P.inline_eq(code) end
  code = expand_inline(code)
  return code .. comment
end

----------------------------------------------------------------------
-- 半コメント文だけの文書: <ジョブ名>-half.tex を書き出す (数式を分数・斜体などの組版で目視確認するため)
----------------------------------------------------------------------
-- calcu 環境の中身: align の上位互換
--   ふつうの align と同じに書ける (& \\ \label \notag \text …)。そのうえで、行の中の  {A}{B}{C} =  /  {A}{B} \approx[n]  は
--   「定義した文字の積」として計算して、= の右に値を自動で書く。定義していない文字は、その文字のまま残す (例: 3.50 \pm 0.10 x)。
do
  local BUILTIN_CONST = { pi = 1, e = 1, tau = 1, infty = 1 }
  local function calcu_value(groups, rel, dp)
    local defined, undef, anyU = {}, {}, false
    for _, g in ipairs(groups) do
      local ok, v = pcall(eval_src, g)
      if ok and (type(v) == "number" or isU(v) or isQ(v)) then
        defined[#defined + 1] = g
        if isU(v) then anyU = true end
      else undef[#undef + 1] = g end
    end
    local shown = table.concat(groups, "\\,")
    if #defined == 0 then return shown, nil end
    local parts = {}
    for i, g in ipairs(defined) do parts[i] = "(" .. g .. ")" end
    local value = make_inline("pt", dp and ("dp=" .. dp) or nil, table.concat(parts, " \\cdot "))
    if #undef > 0 then
      if anyU then value = "\\left(" .. value .. "\\right)" end
      value = value .. "\\," .. table.concat(undef, "\\,")
    end
    return shown, value
  end
  function P.calcu_row(s, addamp)
    local res, i, n, changed = {}, 1, #s, false
    while i <= n do
      local c = s:sub(i, i)
      local prev = s:sub(i - 1, i - 1)
      if c == "{" and not (i > 1 and prev:match("[%w_^\\}]")) then
        local groups, j = {}, i
        while s:sub(j, j) == "{" do
          local close = match_brace(s, j)
          if not close then break end
          groups[#groups + 1] = trim(s:sub(j + 1, close - 1))
          j = close + 1
          local k = j
          while s:sub(k, k):match("%s") do k = k + 1 end
          if s:sub(k, k) == "{" then j = k else break end
        end
        local k = j
        while s:sub(k, k):match("%s") do k = k + 1 end
        local rel, dp, e
        if s:sub(k, k) == "=" and s:sub(k + 1, k + 1) ~= "=" then rel = "="; e = k + 1
        elseif s:sub(k, k + 6) == "\\approx" then
          rel = "\\approx"; e = k + 7
          local d = s:match("^%[(%d+)%]", e)
          if d then dp = d; e = e + #d + 2 end
        end
        if rel and #groups >= 1 and groups[1] ~= "" then
          local stop = n + 1
          for _, pat in ipairs({ "\\\\", "\\label", "\\notag", "\\nonumber" }) do
            local p = s:find(pat, e, true)
            if p and p < stop then stop = p end
          end
          local shown, value = calcu_value(groups, rel, dp)
          changed = true
          if value then res[#res + 1] = shown .. (addamp and " &" or " ") .. rel .. " " .. value .. " "
          else res[#res + 1] = shown .. " " end
          i = stop
        else
          res[#res + 1] = s:sub(i, j - 1); i = j        -- 関係のない { } は、そのまま
        end
      else res[#res + 1] = c; i = i + 1 end
    end
    return table.concat(res), changed
  end
  function P.calcu_build(lines, opts)
    local cleaned = {}
    for _, ln in ipairs(lines) do
      local s = trim((split_comment(ln)))
      if s ~= "" then cleaned[#cleaned + 1] = s end
    end
    local explicit = false
    for _, s in ipairs(cleaned) do
      if s:match("\\\\%s*$") or s:match("\\\\%[[^%]]*%]%s*$") then explicit = true end
    end
    local out = {}
    for idx, s in ipairs(cleaned) do
      local row, changed = P.calcu_row(s, not s:find("&", 1, true))
      row = P.expand_inline(row)                                   -- \pt{…} \tl{…} などもそのまま使える
      if not changed then row = auto_math_line(row) end          -- {…}{…} = の行は上で計算済み。ほかの行は、ふつうの align と同じ自動計算
      out[#out + 1] = row
      if not explicit and idx < #cleaned then out[#out + 1] = " \\\\ " end
    end
    local env = opts.num and "align" or "align*"
    return "\\begin{" .. env .. "} " .. table.concat(out, " ") .. " \\end{" .. env .. "}"
  end
end

P.half = {}
P.half_pre = {}
function P.record_half(kind, items)
  local copy = {}
  for _, it in ipairs(items) do
    if type(it) == "table" and it.prog then copy[#copy + 1] = { name = it.prog.name, lines = { table.unpack(it.prog.buf) }, rows = it.prog.rows }
    else copy[#copy + 1] = it end
  end
  local last = P.half[#P.half]
  if kind == "at" and last and last.kind == "at" then
    for _, it in ipairs(copy) do last.items[#last.items + 1] = it end
  else
    P.half[#P.half + 1] = { kind = kind, items = copy }
  end
end

local HALF_SKIP_PKG = { protex = 1, mathematica = 1, python = 1, fortran = 1, protexc = 1, protexmath = 1, protexpy = 1, protexfortran = 1, hyperref = 1 }
local function half_keep_preamble(s)
  if s:sub(1, 1) ~= "\\" then return false end
  local o, c = 0, 0
  for ch in s:gsub("\\.", ""):gmatch("[{}]") do if ch == "{" then o = o + 1 else c = c + 1 end end
  if o ~= c then return false end
  local pk = s:match("^\\usepackage%s*%b[]%s*{([^}]*)}") or s:match("^\\usepackage%s*{([^}]*)}")
  if pk then
    for w in pk:gmatch("[^,%s]+") do if HALF_SKIP_PKG[w] then return false end end
    return true
  end
  return s:match("^\\newcommand") or s:match("^\\renewcommand") or s:match("^\\providecommand")
      or s:match("^\\def\\") or s:match("^\\DeclareMathOperator") or false
end
function P.collect_half_preamble(text)
  P.half_pre = {}
  for ln in (text .. "\n"):gmatch("([^\r\n]*)\r?\n") do
    if ln:match("^%s*\\begin%s*{document}") then break end
    local s = trim(ln)
    if half_keep_preamble(s) then P.half_pre[#P.half_pre + 1] = s end
  end
end

-- 半コメント文の PDF: 「名前 = 式」の行を「名前 = 式 = 数値を代入した式 = 値」に広げる
--   (例)  c = a \times b   →   c = a \times b = 3.5 \times 10.0 = 35.0
--   代入できる名前だけで書かれた式 (数・\mathrm{名前}・1 文字・ギリシャ文字・添字つき) に限る。リスト・関数などを含む式はそのまま。
--   広げた値が、実際に計算された値と合わないとき (あとで書き換えた変数など) も、そのまま。
do
  local GREEK = { alpha = 1, beta = 1, gamma = 1, delta = 1, epsilon = 1, varepsilon = 1, zeta = 1, eta = 1, theta = 1, kappa = 1, lambda = 1,
                  mu = 1, nu = 1, xi = 1, rho = 1, sigma = 1, phi = 1, varphi = 1, chi = 1, psi = 1, omega = 1, Delta = 1, Omega = 1, Sigma = 1 }
  local KEEP = { pi = 1, cdot = 1, times = 1, frac = 1, dfrac = 1, sqrt = 1, left = 1, right = 1, ln = 1, log = 1, exp = 1, sin = 1, cos = 1, tan = 1,
                 arcsin = 1, arccos = 1, arctan = 1, sinh = 1, cosh = 1, tanh = 1, quad = 1, qquad = 1, mathrm = 1 }
  local function scalar_tex(v)
    if type(v) == "number" then
      local s = tex_number(v)
      if v < 0 then s = "\\left(" .. s .. "\\right)" end
      return s
    elseif isU(v) or isQ(v) then return "\\left(" .. tex_any(v) .. "\\right)" end
  end
  local function strip_pt(s)
    local prev
    repeat
      prev = s
      s = s:gsub("\\pt%s*(%b{})", function(g)
        local inner = g:sub(2, -2)
        if inner:match("^[%w\\{}_ ]+$") then return inner end
        return "\\left(" .. inner .. "\\right)"
      end)
    until s == prev
    return s
  end
  -- 名前 (\mathrm{abc} / k / \mathrm{R}_{0} / R_0 / \alpha) の最初の位置から読み取る。戻り値: キー, 読んだあとの位置
  local function read_name(s, i)
    local base, j
    local m = s:match("^\\mathrm%s*{(%a%w*)}", i)
    if m then base = m; j = i + #s:match("^\\mathrm%s*{%a%w*}", i)
    else
      local g = s:match("^\\(%a+)", i)
      if g then
        if not GREEK[g] then return nil end
        base = g; j = i + 1 + #g
      else
        local l = s:match("^%a", i)
        if not l then return nil end
        base = l; j = i + 1
      end
    end
    local rmcmd, rmlab = s:match("^_{\\(%a+){(%w+)}}", j)                      -- T_{\ma{ad}} / T_{\mathrm{ad}}: 立体のラベル
    if rmlab and (rmcmd == "ma" or rmcmd == "mathrm") then return base .. "_" .. rmlab, j + #rmcmd + #rmlab + 6 end
    local rmcmd2, rmlab2, rmrest = s:match("^_{\\(%a+){(%w+)},([^{}]*)}", j)    -- T_{\ma{ad},i}: ラベルと番号 (リストの i 番目)
    if rmlab2 and (rmcmd2 == "ma" or rmcmd2 == "mathrm") then return base .. "_" .. rmlab2, j + #rmcmd2 + #rmlab2 + #rmrest + 7 end
    local sub = s:match("^_{(%w+)}", j)
    if sub then return base .. "_" .. sub, j + #sub + 3 end
    sub = s:match("^_(%w)", j)
    if sub then return base .. "_" .. sub, j + 2 end
    return base, j
  end
  function P.half_expand(code)
    if code:find("&", 1, true) or code:find("\\pm", 1, true) then return code end
    local eq, eqe = code:find("\\equiv", 1, true)                  -- 定義は \equiv (= も、これまで通り読む)
    local sep = " \\equiv "
    if not eq then eq, eqe, sep = code:find("=", 1, true), nil, " = "; eqe = eq end
    if not eq or code:find("=", eqe + 1, true) or code:find("\\equiv", eqe + 1, true) or code:match("[<>]") then return code end
    local lhs, rhs = trim(code:sub(1, eq - 1)), trim(code:sub(eqe + 1))
    if lhs == "" or rhs == "" then return code end
    for _, bad in ipairs({ "\\data", "table", "\\{", "\\sum", "\\prod", "\\int", "\\text", "\\begin", "\\lim", "\\mathrm{xl}" }) do
      if rhs:find(bad, 1, true) then return code end
    end
    rhs = strip_pt(rhs)
    local lk, lj = read_name(lhs, 1)
    if not lk or lj <= #lhs or V[lk] == nil or not scalar_tex(V[lk]) then return code end
    local out, i, n, subs, bail = {}, 1, #rhs, 0, false
    local pv = false                                              -- 直前が値 (数・代入した値・閉じ括弧) か。値が続くときは \cdot を入れる
    local function put(s) if pv then out[#out + 1] = " \\cdot " end; out[#out + 1] = s; pv = true end
    while i <= n and not bail do
      local c = rhs:sub(i, i)
      if c == "\\" then
        local cmd = rhs:match("^\\(%a+)", i)
        local fn, arg, fe = rhs:match("^\\mathrm%s*{(%a+)}%s*%((.-)%)()", i)
        if cmd and (KEEP[cmd] and cmd ~= "mathrm") then out[#out + 1] = "\\" .. cmd; i = i + 1 + #cmd; pv = (cmd == "pi")
        elseif fn == "abs" or fn == "min" or fn == "max" then out[#out + 1] = "\\mathrm{" .. fn .. "}"; i = i + #("\\mathrm{" .. fn .. "}"); pv = false
        elseif (fn == "val" or fn == "err") and arg then            -- val(名前) / err(名前): 値と不確かさを数にする
          local ak, aj = read_name(arg, 1)
          local av = ak and aj > #arg and V[ak]
          if av == nil or av == false or not (type(av) == "number" or isU(av)) then bail = true
          else
            local x = (fn == "val") and val(av) or err(av)
            put((x < 0) and ("\\left(" .. tex_number(x) .. "\\right)") or tex_number(x)); subs = subs + 1; i = fe
          end
        else
          local k, j = read_name(rhs, i)
          local v = k and V[k]
          if v == nil or not scalar_tex(v) or rhs:match("^%s*%(", j) then bail = true
          else put(scalar_tex(v)); subs = subs + 1; i = j end
        end
      elseif c:match("%a") then
        local k, j = read_name(rhs, i)
        local v = k and V[k]
        if v == nil or not scalar_tex(v) or rhs:match("^%s*%(", j) then bail = true
        else put(scalar_tex(v)); subs = subs + 1; i = j end
      else
        out[#out + 1] = c; i = i + 1
        if c:match("[%d%.%)}]") then pv = true elseif not c:match("%s") then pv = false end
      end
    end
    if bail or subs == 0 then return code end
    local sub = table.concat(out)
    local rk, rj = read_name(rhs, 1)
    if rk and rj > #rhs then          -- 「b = a」のような、名前 1 つだけの右辺
      return lhs .. sep .. rhs .. " = " .. tex_any(V[lk])
    end
    local ok, v = pcall(eval_src, rhs)
    if not ok or v == nil or type(v) == "table" and not isU(v) then return code end
    local a, b = tofloat(val(v)), tofloat(val(V[lk]))
    if a ~= a or b ~= b or math.abs(a - b) > 1e-9 * math.max(1, math.abs(b)) then return code end
    return lhs .. sep .. rhs .. " = " .. sub .. " = " .. tex_any(V[lk])
  end
end

-- 半コメント文の PDF の表示: 関数名のままでなく、手書きの数式のように書く
--   \mathrm{abs}(x) → |x|    \mathrm{val}(x) → x̄ (最良値)    \mathrm{err}(x) → σ_x (不確かさ)
--   \mathrm{table}(式, i, 1, n) → {式}_{i=1}^{n}
do
  local function find_args(str, i)
    local open_len
    if str:sub(i, i + 5) == "\\left(" then open_len = 6 elseif str:sub(i, i) == "(" then open_len = 1 else return nil end
    local depth, j = 1, i + open_len
    while j <= #str do
      if str:sub(j, j + 5) == "\\left(" then depth = depth + 1; j = j + 6
      elseif str:sub(j, j + 6) == "\\right)" then
        depth = depth - 1
        if depth == 0 and open_len == 6 then return str:sub(i + open_len, j - 1), j + 7 end
        j = j + 7
      elseif str:sub(j, j) == "(" then depth = depth + 1; j = j + 1
      elseif str:sub(j, j) == ")" then
        depth = depth - 1
        if depth == 0 and open_len == 1 then return str:sub(i + 1, j - 1), j + 1 end
        j = j + 1
      else j = j + 1 end
    end
  end
  local function split_args(inner)
    local out, depth, cur, i = {}, 0, {}, 1
    while i <= #inner do
      local c = inner:sub(i, i)
      if c == "\\" then cur[#cur + 1] = inner:sub(i, i + 1); i = i + 2
      else
        if c == "(" or c == "{" or c == "[" then depth = depth + 1 elseif c == ")" or c == "}" or c == "]" then depth = depth - 1 end
        if c == "," and depth == 0 then out[#out + 1] = table.concat(cur); cur = {} else cur[#cur + 1] = c end
        i = i + 1
      end
    end
    out[#out + 1] = table.concat(cur)
    return out
  end
  function P.half_pretty(s)
    local out, pos = {}, 1
    while true do
      local a, b, fn = s:find("\\mathrm%s*{(%a+)}", pos)
      if not a then break end
      local inner, nxt
      if fn == "abs" or fn == "val" or fn == "err" or fn == "table" then inner, nxt = find_args(s, b + 1) end
      if inner then
        out[#out + 1] = s:sub(pos, a - 1)
        inner = P.half_pretty(inner)
        local piece
        if fn == "abs" then piece = "\\left|" .. inner .. "\\right|"
        elseif fn == "val" then piece = "\\bar{" .. trim(inner) .. "}"       -- (\overline は、行が多いと LuaTeX が落ちることがあった)
        elseif fn == "err" then
          local t = trim(inner)
          piece = "\\sigma_{" .. t .. "}"                    -- 不確かさは σ (標準不確かさ): err(x) → σ_x
        else
          local args = split_args(inner)
          if #args >= 4 then piece = "\\left\\{" .. trim(args[1]) .. "\\right\\}_{" .. trim(args[2]) .. "=" .. trim(args[3]) .. "}^{" .. trim(args[4]) .. "}"
          else piece = s:sub(a, nxt - 1) end
        end
        out[#out + 1] = piece
        pos = nxt
      else
        out[#out + 1] = s:sub(pos, b); pos = b + 1
      end
    end
    out[#out + 1] = s:sub(pos)
    return table.concat(out)
  end
end

-- 長い行 (ページの幅を超えそうな式) は、演算子のところで改行する
--   幅の見積り: 分数は分子・分母の長い方、\sqrt は中身、そのほかは 1 文字を 1 とする。1 行が約 100 を超えたら、真ん中あたりの
--   (括弧・{} の外の) = \equiv \pm + - \cdot \times で折る。折れない (分数 1 つだけなど) ときは、そのまま。
do
  local function width(s)
    local w, i, n = 0, 1, #s
    while i <= n do
      local c = s:sub(i, i)
      if c == "\\" then
        local cmd = s:match("^\\(%a+)", i)
        if cmd == "frac" or cmd == "dfrac" then
          local j = i + #cmd + 1
          local function grp(k)
            while s:sub(k, k):match("%s") do k = k + 1 end
            if s:sub(k, k) ~= "{" then return "", k end
            local d, e = 0, k
            while e <= n do
              local ch = s:sub(e, e)
              if ch == "\\" then e = e + 1
              elseif ch == "{" then d = d + 1
              elseif ch == "}" then d = d - 1; if d == 0 then break end end
              e = e + 1
            end
            return s:sub(k + 1, e - 1), e + 1
          end
          local num, k2 = grp(j)
          local den, k3 = grp(k2)
          w = w + math.max(width(num), width(den)) + 1
          i = k3
        elseif cmd == "left" or cmd == "right" or cmd == "ma" or cmd == "mathrm" or cmd == "quad" then
          i = i + 1 + #cmd; if cmd == "quad" then w = w + 2 end
        elseif cmd then w = w + 1; i = i + 1 + #cmd
        else i = i + 2 end
      elseif c == "{" or c == "}" or c == "_" or c == "^" or c == " " or c == "&" then i = i + 1
      else w = w + 1; i = i + 1 end
    end
    return w
  end
  P.half_width = width
  -- 括弧・{} の外にある折り位置 (演算子の直前または = の直前) を探す。戻り値: { 位置, 優先度 } の並び
  local function break_points(s)
    local pts, depth, i, n = {}, 0, 1, #s
    while i <= n do
      local c = s:sub(i, i)
      if c == "\\" then
        local cmd = s:match("^\\(%a+)", i)
        if cmd == "left" then depth = depth + 1; i = i + 5
        elseif cmd == "right" then depth = depth - 1; i = i + 6
        elseif cmd and depth == 0 and (cmd == "equiv" or cmd == "pm" or cmd == "cdot" or cmd == "times") and i > 1 then
          pts[#pts + 1] = { i, (cmd == "equiv") and 1 or ((cmd == "pm") and 2 or 4) }; i = i + 1 + #cmd
        elseif cmd then i = i + 1 + #cmd
        else i = i + 2 end
      elseif c == "{" or c == "(" or c == "[" then depth = depth + 1; i = i + 1
      elseif c == "}" or c == ")" or c == "]" then depth = depth - 1; i = i + 1
      elseif depth == 0 and (c == "=" or c == "+" or c == "-") and i > 1 and s:sub(i - 1, i - 1) ~= "{" then
        pts[#pts + 1] = { i, (c == "=") and 1 or 3 }; i = i + 1
      else i = i + 1 end
    end
    return pts
  end
  function P.half_split(code, limit)
    limit = limit or 72
    if width(code) <= limit then return { code } end
    local pts = break_points(code)
    local best, bestscore
    for _, p in ipairs(pts) do
      local left = width(code:sub(1, p[1] - 1))
      local right = width(code:sub(p[1]))
      if left >= 12 and right >= 8 then
        local score = math.abs(left - right) + p[2] * 3            -- 真ん中に近く、= \equiv を優先
        if not bestscore or score < bestscore then best, bestscore = p[1], score end
      end
    end
    if not best then return { code } end
    local first, rest = trim(code:sub(1, best - 1)), trim(code:sub(best))
    local out = { first }
    for _, r in ipairs(P.half_split(rest, limit - 4)) do out[#out + 1] = r end
    return out
  end
end

local function half_rows(lines)
  local rows = {}
  for _, ln in ipairs(lines) do
    local code, comment = split_comment(ln)
    code = P.half_expand(code)
    code = P.half_pretty(code)
    local lead = (code:match("^[ \t]*") or ""):gsub("\t", "    ")
    code = trim(code)
    local ctext = trim((comment:gsub("^%%+", "")))
    local row
    if code ~= "" then
      local segs = P.half_split(code)
      for si = 1, #segs - 1 do
        rows[#rows + 1] = (si == 1 and "& " or "& \\qquad ") .. segs[si]
      end
      code = segs[#segs]
      row = (#segs == 1) and "& " or "& \\qquad "
      if #segs == 1 and #lead > 0 then row = row .. "\\hspace*{" .. string.format("%.1f", #lead * 0.5) .. "em}" end
      row = row .. code
      if ctext ~= "" then
        if utf8.len(ctext) and utf8.len(ctext) > 12 then          -- 長い説明は、式の下の行に (幅に合わせて折り返す)
          rows[#rows + 1] = row
          row = "& \\qquad\\parbox[t]{0.8\\textwidth}{\\footnotesize " .. esc_text(ctext) .. "}"
        else row = row .. "\\quad\\text{\\footnotesize " .. esc_text(ctext) .. "}" end
      end
    elseif ctext ~= "" then
      row = "& \\parbox[t]{0.9\\textwidth}{\\footnotesize " .. esc_text(ctext) .. "}"      -- 説明の行は、幅に合わせて折り返す
    end
    if row then rows[#rows + 1] = row end
  end
  return rows
end

function P.write_half()
  local jn = tex and tex.jobname
  if not jn or jn == "" then return end
  local out = {}
  local function add(s) out[#out + 1] = s end
  add("% ProTeX が自動で作った、半コメント文だけの文書です。直接は編集しないでください。")
  add("\\documentclass[a4paper,11pt]{ltjsarticle}")
  add("\\usepackage{amsmath,amssymb,bm}")
  add("\\usepackage[margin=18mm]{geometry}")
  for _, l in ipairs(P.half_pre) do add(l) end
  add("\\allowdisplaybreaks")
  add("\\providecommand{\\pt}[1]{#1}")                                     -- \pt{名前}: 斜体の名前そのもの (半コメント文では文字は斜体)
  add("\\providecommand{\\data}[1]{\\operatorname{data}\\left(\\text{#1}\\right)}")
  add("\\begin{document}")
  add("\\section*{半コメント文（" .. esc_text(jn) .. ".tex）}")
  if #P.half == 0 then add("半コメント文はありません。") end
  for n, blk in ipairs(P.half) do
    add("\\subsection*{" .. (blk.kind == "at" and "\\%@ 行 " or "半コメント文 ") .. n .. "}")
    local rows = {}
    local function flush()
      if #rows > 0 then
        add("\\begin{flalign*}")
        add(table.concat(rows, " & \\\\\n") .. " &")
        add("\\end{flalign*}")
        rows = {}
      end
    end
    local pend = {}
    local function flush_lines()
      for _, r in ipairs(half_rows(pend)) do rows[#rows + 1] = r end
      pend = {}
    end
    for _, it in ipairs(blk.items) do
      if type(it) == "table" then
        flush_lines(); flush()
        if it.name == "data" and it.rows then
          add("\\par\\smallskip\\noindent{\\footnotesize\\textsf{data}}")
          for _, r in ipairs(it.rows) do rows[#rows + 1] = r end
          flush()
        elseif it.name == "python" or it.name == "fortran" or it.name == "c" or it.name == "data" then
          add("\\par\\smallskip\\noindent{\\footnotesize\\textsf{" .. it.name .. "}}")
          add("\\begin{quote}\\small\\begin{verbatim}")
          for _, l in ipairs(it.lines) do add((l:gsub("\\end{verbatim}", ""))) end
          add("\\end{verbatim}\\end{quote}")
        else
          add("\\par\\smallskip\\noindent{\\footnotesize\\textsf{" .. it.name .. "}}")
          for _, r in ipairs(half_rows(it.lines)) do rows[#rows + 1] = r end
          flush()
        end
      else pend[#pend + 1] = it end
    end
    flush_lines(); flush()
  end
  add("\\end{document}")
  local text = table.concat(out, "\n") .. "\n"
  local path = jn .. "-half.tex"
  local f = io.open(path, "rb")
  if f then
    local old = f:read("*a"); f:close()
    if old == text then return end
  end
  local w = io.open(path, "wb")
  if w then w:write(text); w:close() end
end
-- コールバックへの登録 (メインの .tex ファイルだけを処理する)
function P.install()
  if not (luatexbase and luatexbase.add_to_callback) then return end
  -- \usepackage の直後の 1 行は、ProTeX が入る前に TeX が先読みしてしまう。そのため、プリアンブルの \newcommand / \def は、
  -- メインの .tex を先に読んで拾っておく (その行を通りそこなっても大丈夫なように)
  do
    local jn = tex and tex.jobname
    local f = jn and io.open(jn .. ".tex", "rb")
    if f then
      local whole = f:read("*a")
      pcall(P.collect_half_preamble, whole)
      for ln in (whole .. "\n"):gmatch("([^\r\n]*)\r?\n") do
        if ln:match("^%s*\\begin%s*{document}") then break end
        local s = trim(ln)
        if s:sub(1, 1) == "\\" then pcall(P.capture_macro, s) end
      end
      f:close()
    end
  end
  P.prof = { lines = 0, n = 0, half = 0 }
  luatexbase.add_to_callback("stop_run", function()
    local t0 = os.clock()
    pcall(P.write_half)
    P.prof.half = os.clock() - t0
    if os.getenv("PROTEX_PROFILE") then
      io.stderr:write(string.format("[ProTeX profile] 行の処理 %.2f s (%d 行) / 半コメント文の書き出し %.2f s / gnuplot %.2f s / 全体 %.2f s\n",
        P.prof.lines, P.prof.n, P.prof.half, P.prof.gp or 0, os.clock()))
    end
  end, "protex.half")
  luatexbase.add_to_callback("process_input_buffer", function(buf)
    local fn = status and status.filename or ""
    if fn and fn:match("%.tex$") and not fn:match("texmf") and not fn:match("tex/latex") then
      -- LuaTeX-ja は日本語を含む行の末尾に印の文字 (U+FFFFF など) を付ける。解析の邪魔なので外し、あとで戻す
      local tail = ""
      local a = buf:find("\xF3\xBF\xBF\xBF$") or buf:find("\xF4\x8F\xBF\xBF$")
      if a then tail = buf:sub(a); buf = buf:sub(1, a - 1) end
      local t0 = os.clock()
      local ok, res = pcall(P.process_line, buf)
      P.prof.lines = P.prof.lines + (os.clock() - t0); P.prof.n = P.prof.n + 1
      if ok then
        if res == "%" then return res end
        return res .. tail
      end
      warn("内部エラー: " .. tostring(res))
    end
    return buf
  end, "protex.process")
end

P.lex, P.parse_assign, P.eval_src, P.tex_any, P.U = lex, parse_assign, eval_src, tex_any, U
-- 1 文を実行してみる (開発用): 成功なら true, 結果。ブロックの開始/終了は構文だけ確認
function P.try_stmt(line)
  local ok, st = pcall(parse_stmt, line)
  if not ok then return false, tostring(st) end
  if not st then return true end
  if st.k == "for" or st.k == "while" or st.k == "if" or st.k == "elseif" or st.k == "else" or st.k == "end" then return true end
  local ok2, e = pcall(exec_stmt, st)
  if not ok2 then return false, tostring(e) end
  return true
end
return P
