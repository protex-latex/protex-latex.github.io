-- ProTeX の超複素数: 複素数 (kind 2) と 4 元数 (kind 4)。\begin{pythonpl} と、matlab・julia・R の環境で使う。使うときだけ読み込まれる。
-- 値は { w, x, y, z } = w + x i + y j + z k。積は Hamilton の積 (4 元数は交換しない)。割り算 a/b は a * b^{-1}。
local M = {}
local floor, sqrt, sin, cos, exp, log, abs, atan = math.floor, math.sqrt, math.sin, math.cos, math.exp, math.log, math.abs, math.atan
local HC = {}
HC.__index = HC
M.HC = HC
local function ishc(v) return getmetatable(v) == HC end
M.is = ishc
local function mk(w, x, y, z, kind) return setmetatable({ w = w, x = x or 0, y = y or 0, z = z or 0, kind = kind or 2 }, HC) end
M.new = mk
local function to(v)
  if ishc(v) then return v end
  if type(v) == "number" then return setmetatable({ w = v, x = 0, y = 0, z = 0, kind = 1 }, HC) end
  if type(v) == "boolean" then return setmetatable({ w = v and 1 or 0, x = 0, y = 0, z = 0, kind = 1 }, HC) end
  error("超複素数と演算できない型: " .. type(v), 0)
end
local function kindof(a, b) local k = math.max(a.kind, b.kind); return k < 2 and 2 or k end
HC.__add = function(a, b) a, b = to(a), to(b); return mk(a.w + b.w, a.x + b.x, a.y + b.y, a.z + b.z, kindof(a, b)) end
HC.__sub = function(a, b) a, b = to(a), to(b); return mk(a.w - b.w, a.x - b.x, a.y - b.y, a.z - b.z, kindof(a, b)) end
HC.__unm = function(a) return mk(-a.w, -a.x, -a.y, -a.z, a.kind) end
HC.__mul = function(a, b)
  a, b = to(a), to(b)
  return mk(a.w * b.w - a.x * b.x - a.y * b.y - a.z * b.z,
            a.w * b.x + a.x * b.w + a.y * b.z - a.z * b.y,
            a.w * b.y - a.x * b.z + a.y * b.w + a.z * b.x,
            a.w * b.z + a.x * b.y - a.y * b.x + a.z * b.w, kindof(a, b))
end
local function n2(a) return a.w * a.w + a.x * a.x + a.y * a.y + a.z * a.z end
local function conj(a) a = to(a); return mk(a.w, -a.x, -a.y, -a.z, math.max(a.kind, 2)) end
local function inv(a)
  a = to(a)
  local d = n2(a)
  if d == 0 then error("0 で割りました (逆元がありません)", 0) end
  return mk(a.w / d, -a.x / d, -a.y / d, -a.z / d, math.max(a.kind, 2))
end
HC.__div = function(a, b) return HC.__mul(to(a), inv(b)) end
local function vlen(a) return sqrt(a.x * a.x + a.y * a.y + a.z * a.z) end
local function hexp(a)
  a = to(a)
  local s = vlen(a); local e = exp(a.w)
  if s == 0 then return mk(e * 1.0, 0.0, 0.0, 0.0, math.max(a.kind, 2)) end
  local f = e * sin(s) / s
  return mk(e * cos(s), a.x * f, a.y * f, a.z * f, math.max(a.kind, 2))
end
local function hlog(a)
  a = to(a)
  local r = sqrt(n2(a)); local s = vlen(a)
  if r == 0 then error("0 の対数は定義できません", 0) end
  if s == 0 then
    if a.w > 0 then return mk(log(r), 0.0, 0.0, 0.0, math.max(a.kind, 2)) end
    return mk(log(r), math.pi, 0.0, 0.0, math.max(a.kind, 2))          -- 負の実数: i 軸 (複素数の場合と同じ)
  end
  local th = atan(s, a.w) / s
  return mk(log(r), a.x * th, a.y * th, a.z * th, math.max(a.kind, 2))
end
HC.__pow = function(a, p)
  if ishc(p) then return hexp(HC.__mul(p, hlog(a))) end
  a = to(a)
  if p == floor(p) and abs(p) <= 256 then
    local r, base, k = mk(1, 0, 0, 0, math.max(a.kind, 2)), a, abs(p)
    while k > 0 do if k % 2 == 1 then r = HC.__mul(r, base) end base = HC.__mul(base, base); k = k // 2 end
    if p < 0 then return inv(r) end
    return r
  end
  return hexp(HC.__mul(mk(p, 0, 0, 0, 1), hlog(a)))
end
HC.__eq = function(a, b) return a.w == b.w and a.x == b.x and a.y == b.y and a.z == b.z end

local function clean(v) if abs(v) < 1e-12 then return 0 end return v end
local function numstr(v, nf)
  v = clean(v)
  if nf then return nf(v) end
  if v == floor(v) and abs(v) < 1e15 then return string.format("%d", v) end
  local s = string.format("%.6g", v)
  return s
end
local UNIT = { "", "i", "j", "k" }
-- 文字列 (言語ごとに単位の書き方が違う: imag = "i" か "im"。space: 項の間に空白を入れるか)
function M.plain(a, nf, imag, space)
  local comps = { a.w, a.x, a.y, a.z }
  local last = a.kind >= 4 and 4 or 2
  local parts = {}
  for idx = 1, last do
    local v = clean(comps[idx])
    local u = idx == 1 and "" or (idx == 2 and (imag or "i") or UNIT[idx])
    local s = numstr(abs(v), nf) .. u
    if idx == 1 then parts[#parts + 1] = (v < 0 or (v == 0 and 1 / comps[idx] < 0)) and ("-" .. s) or s
    else
      local sign = (v < 0 or (v == 0 and 1 / comps[idx] < 0)) and "-" or "+"
      parts[#parts + 1] = (space and (" " .. sign .. " ") or sign) .. s
    end
  end
  return table.concat(parts)
end
HC.__tostring = function(a) return M.plain(a, nil, "i", true) end
function M.tex(a)
  local comps = { a.w, a.x, a.y, a.z }
  local last = a.kind >= 4 and 4 or 2
  local parts = {}
  for idx = 1, last do
    local v = clean(comps[idx])
    local neg = v < 0
    local mag = numstr(abs(v))
    local u = idx == 1 and "" or ("\\,\\mathrm{" .. UNIT[idx] .. "}")
    if idx == 1 then parts[#parts + 1] = (neg and "-" or "") .. mag .. u
    else parts[#parts + 1] = (neg and " - " or " + ") .. mag .. u end
  end
  return table.concat(parts)
end

-- 関数 --------------------------------------------------------------------
M.conj = conj
M.inv = inv
M.exp, M.log = hexp, hlog
M.abs = function(a) return sqrt(n2(to(a))) end
M.norm = M.abs
M.real = function(a) return to(a).w end
M.imag = function(a) a = to(a); if a.kind <= 2 then return a.x end return mk(0, a.x, a.y, a.z, 4) end
M.vec = function(a) a = to(a); return mk(0, a.x, a.y, a.z, 4) end
M.arg = function(a) a = to(a); return atan(vlen(a), a.w) end
M.sqrt = function(a) a = to(a); if a.kind < 2 and a.w >= 0 then return sqrt(a.w) end return HC.__pow(a, 0.5) end
M.sin = function(a)
  a = to(a); local s = vlen(a)
  local ch, sh = (exp(s) + exp(-s)) / 2, (exp(s) - exp(-s)) / 2
  if s == 0 then return mk(sin(a.w) * ch, 0.0, 0.0, 0.0, math.max(a.kind, 2)) end
  local f = cos(a.w) * sh / s
  return mk(sin(a.w) * ch, a.x * f, a.y * f, a.z * f, math.max(a.kind, 2))
end
M.cos = function(a)
  a = to(a); local s = vlen(a)
  local ch, sh = (exp(s) + exp(-s)) / 2, (exp(s) - exp(-s)) / 2
  if s == 0 then return mk(cos(a.w) * ch, 0.0, 0.0, 0.0, math.max(a.kind, 2)) end
  local f = -sin(a.w) * sh / s
  return mk(cos(a.w) * ch, a.x * f, a.y * f, a.z * f, math.max(a.kind, 2))
end
M.unit = function(a) a = to(a); local r = sqrt(n2(a)); return mk(a.w / r, a.x / r, a.y / r, a.z / r, math.max(a.kind, 2)) end
-- 軸 (ax, ay, az) のまわりに角度 th (ラジアン) 回す単位 4 元数
M.axis = function(th, ax, ay, az)
  local l = sqrt(ax * ax + ay * ay + az * az)
  local s = sin(th / 2) / l
  return mk(cos(th / 2), ax * s, ay * s, az * s, 4)
end
-- ベクトル v = (x, y, z) を q q^{-1} で回す
M.rotate = function(q, vx, vy, vz)
  q = to(q)
  local r = HC.__mul(HC.__mul(q, mk(0, vx, vy, vz, 4)), inv(q))
  return r.x, r.y, r.z
end
M.dot = function(a, b) a, b = to(a), to(b); return a.w * b.w + a.x * b.x + a.y * b.y + a.z * b.z end
M.cross = function(a, b) a, b = to(a), to(b); return mk(0, a.y * b.z - a.z * b.y, a.z * b.x - a.x * b.z, a.x * b.y - a.y * b.x, 4) end
M.slerp = function(a, b, t)
  a, b = M.unit(a), M.unit(b)
  local d = M.dot(a, b)
  if d < 0 then b = -b; d = -d end
  if d > 0.9995 then return M.unit(a * (1 - t) + b * t) end
  local th = math.acos(d)
  return (a * sin((1 - t) * th) + b * sin(t * th)) / sin(th)
end
M.I, M.J, M.K = mk(0, 1, 0, 0, 4), mk(0, 0, 1, 0, 4), mk(0, 0, 0, 1, 4)
M.i2 = mk(0, 1, 0, 0, 2)
return M
