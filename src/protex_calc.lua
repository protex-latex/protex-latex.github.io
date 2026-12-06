-- ProTeX の「TeX の書き方の微積分」を、プログラムの言語 (Python・JavaScript・Java・MATLAB・Julia・R) で使えるようにする。
--   \int_{a}^{b} f(x) \, dx    \sum_{k=1}^{n} f(k)    \prod_{k=1}^{n} f(k)    \lim_{x \to a} f(x)
--   \frac{d}{dx} f(x)   \frac{d^2}{dx^2} f(x)   \frac{\partial}{\partial x} f   \partial_x f
-- 文字列の書き換えで、__int(関数, a, b) などの呼び出しに直す。計算は数値 (積分は適応シンプソン法、微分は中心差分)。
-- 該当する命令がある行だけを処理するので、ふつうのプログラムは軽いまま。使うときだけ読み込まれる。
local M = {}
local floor, abs, huge = math.floor, math.abs, math.huge

----------------------------------------------------------------------
-- 数値の道具
----------------------------------------------------------------------
local function tidy(v, sig)
  if type(v) ~= "number" or v ~= v or v == huge or v == -huge then return v end
  local r = tonumber(string.format("%." .. (sig or 10) .. "g", v))
  if abs(r - floor(r + 0.5)) < 10 ^ -(sig or 10) * math.max(1, abs(r)) * 10 then local k = floor(r + 0.5); return math.tointeger(k) or k end
  return r
end
M.tidy = tidy

function M.nint(f0, lo, hi)
  lo, hi = lo + 0.0, hi + 0.0
  local f = function(x) return f0(x + 0.0) end
  local g = f
  local sign = 1
  if lo > hi then lo, hi = hi, lo; sign = -1 end
  if lo == -huge and hi == huge then
    g = function(t) local u = 1 - t * t; return f(t / u) * (1 + t * t) / (u * u) end; lo, hi = -1 + 1e-9, 1 - 1e-9
  elseif hi == huge then
    local a = lo
    g = function(t) local u = 1 - t; return f(a + t / u) / (u * u) end; lo, hi = 0, 1 - 1e-9
  elseif lo == -huge then
    local b = hi
    g = function(t) local u = 1 - t; return f(b - t / u) / (u * u) end; lo, hi = 0, 1 - 1e-9
  end
  local function simpson(a, b, fa, fm, fb) return (b - a) / 6 * (fa + 4 * fm + fb) end
  local function rec(a, b, fa, fm, fb, whole, eps, depth)
    local m = (a + b) / 2
    local lm, rm = (a + m) / 2, (m + b) / 2
    local flm, frm = g(lm), g(rm)
    local left, right = simpson(a, m, fa, flm, fm), simpson(m, b, fm, frm, fb)
    if depth <= 0 or abs(left + right - whole) <= 15 * eps then return left + right + (left + right - whole) / 15 end
    return rec(a, m, fa, flm, fm, left, eps / 2, depth - 1) + rec(m, b, fm, frm, fb, right, eps / 2, depth - 1)
  end
  local fa, fb, fm = g(lo), g(hi), g((lo + hi) / 2)
  return tidy(sign * rec(lo, hi, fa, fm, fb, simpson(lo, hi, fa, fm, fb), 1e-11, 40), 10)
end

function M.nder(f, x, n)
  n = n or 1
  x = x + 0.0
  if n == 1 then
    local h = 1e-3 * math.max(1, abs(x))
    return tidy((8 * (f(x + h) - f(x - h)) - (f(x + 2 * h) - f(x - 2 * h))) / (12 * h), 7)
  elseif n == 2 then
    local h = 2e-2 * math.max(1, abs(x))
    local d2 = function(hh) return (f(x + hh) - 2 * f(x) + f(x - hh)) / (hh * hh) end
    return tidy((4 * d2(h / 2) - d2(h)) / 3, 6)
  end
  error("微分は 2 階までです (\\frac{d^n}{dx^n} の n は 1 か 2)", 0)
end

function M.nlim(f, a)
  if a == huge or a == -huge then
    local sg = a > 0 and 1 or -1
    local v1, v2 = f(sg * 1e5), f(sg * 1e6)
    if abs(v1 - v2) > 1e-3 * math.max(1, abs(v2)) then error("極限が収束しません", 0) end
    return tidy(v2, 8)
  end
  a = a + 0.0
  local s = math.max(1, abs(a))
  local function g(h) return (f(a + h) + f(a - h)) / 2 end
  local r = (4 * g(1e-3 * s / 2) - g(1e-3 * s)) / 3
  local l1, r1 = f(a - 1e-5 * s), f(a + 1e-5 * s)
  if abs(l1 - r1) > 1e-3 * math.max(1, abs(r1)) then
    error(string.format("左右の極限が一致しません (%.6g と %.6g)", l1, r1), 0)
  end
  return tidy(r, 8)
end

----------------------------------------------------------------------
-- 書き換え
----------------------------------------------------------------------
local LAMBDA = {
  js = "(%s) => (%s)", java = "(%s) -> (%s)", matlab = "@(%s) (%s)", julia = "(%s) -> (%s)",
  r = "function(%s) (%s)", python = "lambda %s: (%s)",
}
local function skipsp(s, i) while s:sub(i, i):match("%s") do i = i + 1 end return i end
local function group(s, i)              -- s[i] == "{" : 対応する } までの中身と、その次の位置
  local d, j = 0, i
  while j <= #s do
    local c = s:sub(j, j)
    if c == "{" then d = d + 1 elseif c == "}" then d = d - 1; if d == 0 then return s:sub(i + 1, j - 1), j + 1 end end
    j = j + 1
  end
  error("TeX の { } が閉じていません", 0)
end
local function token(s, i)              -- {…} か、1 文字・\命令・数
  i = skipsp(s, i)
  if s:sub(i, i) == "{" then return group(s, i) end
  local cmd = s:match("^\\%a+", i)
  if cmd then return cmd, i + #cmd end
  local w = s:match("^[%w_%.]+", i)
  if w then return w, i + #w end
  return s:sub(i, i), i + 1
end
local function limits(s, i)
  local lo, hi
  while true do
    i = skipsp(s, i)
    local c = s:sub(i, i)
    if c == "_" then lo, i = token(s, i + 1)
    elseif c == "^" then hi, i = token(s, i + 1)
    else break end
  end
  return lo, hi, i
end
local function term_end(s, i)           -- 項の終わり: 深さ 0 の + - , ; ) = < > & か、行末
  local d, j = 0, i
  while j <= #s do
    local c = s:sub(j, j)
    if c == "(" or c == "[" or c == "{" then d = d + 1
    elseif c == ")" or c == "]" or c == "}" then
      if d == 0 then return j end
      d = d - 1
    elseif d == 0 and (c == "," or c == ";" or c == "=" or c == "<" or c == ">" or c == "&" or c == "\n") then return j
    elseif d == 0 and (c == "+" or c == "-") and j > i then
      local prev = s:sub(1, j - 1):match("(%S)%s*$")
      if prev ~= "^" and prev ~= "_" and prev ~= "(" and prev ~= "*" and prev ~= "/" then return j end
    end
    j = j + 1
  end
  return j
end
local function int_end(s, i)            -- 被積分関数の終わり: 深さ 0 の  d<変数>   (戻り値: 終わりの位置, 変数, 次の位置)
  local d, j = 0, i
  while j <= #s do
    local c = s:sub(j, j)
    if c == "(" or c == "[" or c == "{" then d = d + 1
    elseif c == ")" or c == "]" or c == "}" then d = d - 1
    elseif d == 0 and c == "d" then
      local m = s:match("^d%s*%a", j)
      local var = s:match("^d%s*(%a)%f[^%w_]", j)
      local prevc = s:sub(j - 1, j - 1)
      local before = s:sub(math.max(1, j - 2), j - 1)
      if var and m and (before:match("\\[,;!:]$") or prevc:match("[%s%)%}%]]") or j == i) then return j, var, j + #m end
    end
    j = j + 1
  end
  error("\\int の dx (積分変数) が見つかりません", 0)
end

local function trim(x) return (x:gsub("^%s+", ""):gsub("%s+$", "")) end

-- 書き換えの 1 回分。見つかれば新しい文字列、対応しない形なら nil と飛ばす長さ
local function once(s, lang)
  local best
  for _, pat in ipairs({ "\\int", "\\sum", "\\prod", "\\lim", "\\frac%s*{%s*d", "\\frac%s*{%s*\\partial", "\\partial%s*_" }) do
    local p = s:find(pat)
    if p and (not best or p < best.p) then best = { p = p, pat = pat } end
  end
  if not best then return nil end
  local p = best.p
  local lam = LAMBDA[lang]
  local function mk(var, body) return string.format(lam, var, body) end
  local pre = s:sub(1, p - 1)
  if best.pat == "\\int" then
    local lo, hi, i = limits(s, p + 4)
    local i0 = skipsp(s, i)
    local j, var, after = int_end(s, i0)
    local body = trim((s:sub(i0, j - 1):gsub("\\[,;!:]%s*$", "")))
    if not lo then return pre .. "__int_indef(" .. mk(var, body) .. ")" .. s:sub(after) end
    return pre .. "__int(" .. mk(var, body) .. ", " .. lo .. ", " .. hi .. ")" .. s:sub(after)
  elseif best.pat == "\\sum" or best.pat == "\\prod" then
    if lang == "python" then return nil, p + #best.pat end
    local lo, hi, i = limits(s, p + #best.pat)
    local var, a = (lo or ""):match("^%s*([%a][%w_]*)%s*=%s*(.-)%s*$")
    if not var then error(best.pat .. " の下端は k=1 の形で書いてください", 0) end
    i = skipsp(s, i)
    local j = term_end(s, i)
    return pre .. "__" .. best.pat:sub(2) .. "(" .. mk(var, trim(s:sub(i, j - 1))) .. ", " .. a .. ", " .. (hi or "") .. ")" .. s:sub(j)
  elseif best.pat == "\\lim" then
    local lo, _, i = limits(s, p + 4)
    local var, a = (lo or ""):match("^%s*([%a][%w_]*)%s*\\to%s*(.-)%s*$")
    if not var then var, a = (lo or ""):match("^%s*([%a][%w_]*)%s*\\rightarrow%s*(.-)%s*$") end
    if not var then error("\\lim の下は x \\to a の形で書いてください", 0) end
    i = skipsp(s, i)
    local j = term_end(s, i)
    return pre .. "__lim(" .. mk(var, trim(s:sub(i, j - 1))) .. ", " .. a .. ")" .. s:sub(j)
  end
  -- 微分
  local var, n, i
  if best.pat == "\\partial%s*_" then
    var, i = token(s, s:find("_", p, true) + 1)
    n = 1
  else
    local a, i1 = group(s, s:find("{", p, true))
    local b, i2 = group(s, skipsp(s, i1))
    local an, ac = a:match("^%s*\\?(%a+)%s*%^?{?(%d*)}?%s*$")
    if an ~= "d" and an ~= "partial" then return nil, p + 5 end
    local v1, c1 = b:match("^%s*d%s*(%a)%s*%^?{?(%d*)}?%s*$")
    if not v1 then v1, c1 = b:match("^%s*\\partial%s*(%a)%s*%^?{?(%d*)}?%s*$") end
    if not v1 then return nil, p + 5 end
    var, n, i = v1, tonumber(c1 ~= "" and c1 or "1") or 1, i2
  end
  i = skipsp(s, i)
  local j = term_end(s, i)
  return pre .. "__d(" .. mk(var, trim(s:sub(i, j - 1))) .. ", " .. var .. ", " .. n .. ")" .. s:sub(j)
end

local TRIGGERS = { "\\int", "\\sum", "\\prod", "\\lim", "\\frac{d", "\\frac{\\partial", "\\frac {d", "\\partial" }
function M.needed(s, lang)
  for _, t in ipairs(TRIGGERS) do
    if s:find(t, 1, true) and not (lang == "python" and (t == "\\sum" or t == "\\prod")) then return true end
  end
  return false
end

function M.rewrite(s, lang)
  local guard, from = 0, 1
  while true do
    guard = guard + 1
    if guard > 300 then error("TeX の微積分の書き換えが終わりません", 0) end
    local head, tail = s:sub(1, from - 1), s:sub(from)
    local new, skip = once(tail, lang)
    if new then s = head .. new
    elseif skip then from = from + skip
    else break end
  end
  return s
end

return M
