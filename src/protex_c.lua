-- ProTeX の C 言語 (サブセット) インタプリタ。 (P, esc_text, warn) を受け取り run_c(lines, opts) を返す。
-- 構文を読みながら Lua の関数 (クロージャ) に変換して実行する。外部のコンパイラは使わない。
local P, esc_text, warn = ...
local mtype, floor, ceil, sbyte, schar, sformat = math.type, math.floor, math.ceil, string.byte, string.char, string.format
local RET, BRK, CONT = 3, 1, 2
local S                                   -- 実行ごとの状態
local TK, TP = {}, 1                      -- トークン列と現在位置

----------------------------------------------------------------------
-- 型
----------------------------------------------------------------------
local function mkint(bits, uns) return { k = "i", bits = bits, uns = uns or false } end
local TINT, TCHAR, TLONG = mkint(32), mkint(8), mkint(64)
local TDBL, TFLT, TVOID = { k = "f", bits = 64 }, { k = "f", bits = 32 }, { k = "v" }
local function ptrto(t) return { k = "p", to = t } end
local function arrof(t, n) return { k = "a", to = t, n = n } end
local function decay(t)
  if not t then return TINT end
  if t.k == "a" then return ptrto(t.to) end
  return t
end

local sizeof
local function alignof(t)
  if t.k == "a" then return alignof(t.to) end
  if t.k == "s" then
    local a = 1
    for _, f in ipairs(t.sd.fields) do local x = alignof(f.t); if x > a then a = x end end
    return a
  end
  return math.min(sizeof(t), 8)
end
sizeof = function(t)
  local k = t.k
  if k == "i" then return t.bits == 1 and 1 or t.bits // 8
  elseif k == "f" then return t.bits // 8
  elseif k == "p" then return 8
  elseif k == "v" then return 1
  elseif k == "a" then return (t.n or 0) * sizeof(t.to)
  elseif k == "s" then
    local off, al = 0, 1
    for _, f in ipairs(t.sd.fields) do
      local a = alignof(f.t); if a > al then al = a end
      off = (off + a - 1) // a * a + sizeof(f.t)
    end
    return (off + al - 1) // al * al
  end
  return 4
end

----------------------------------------------------------------------
-- 値の変換・基本演算
----------------------------------------------------------------------
local function toint(v)
  if mtype(v) == "integer" then return v end
  if type(v) ~= "number" then return v end
  if v ~= v then return 0 end
  if v >= 9.2233720368547758e18 or v <= -9.2233720368547758e18 then return math.mininteger end
  local r = (v >= 0) and floor(v) or ceil(v)
  return math.tointeger(r) or r
end

local function copy_val(v)
  if type(v) == "table" then
    if v.st then
      local a = {}
      for k, x in pairs(v.a) do a[k] = copy_val(x) end
      return { st = v.st, a = a }
    elseif v.arr then
      local a = {}
      for k = 0, v.n - 1 do a[k] = copy_val(v.a[k]) end
      return { arr = true, a = a, n = v.n, es = v.es }
    end
  end
  return v
end

local function convfn(t)
  local k = t.k
  if k == "i" then
    local bits, uns = t.bits, t.uns
    if bits == 1 then return function(v) if type(v) == "table" then return 1 end return (v ~= 0) and 1 or 0 end end
    if bits == 64 then return function(v) if mtype(v) == "float" then return toint(v) end return v end end
    local mask = (1 << bits) - 1
    local half = 1 << (bits - 1)
    if uns then
      return function(v)
        if mtype(v) ~= "integer" then if type(v) == "table" then return v end v = toint(v) end
        return v & mask
      end
    end
    return function(v)
      if mtype(v) ~= "integer" then if type(v) == "table" then return v end v = toint(v) end
      v = v & mask
      if v >= half then v = v - mask - 1 end
      return v
    end
  elseif k == "f" then
    if t.bits == 32 then
      return function(v)
        if type(v) ~= "number" then return v end
        return (string.unpack("<f", string.pack("<f", v)))
      end
    end
    return function(v) if type(v) == "number" then return v + 0.0 end return v end
  elseif k == "p" then
    local sd = t.to and t.to.k == "s" and t.to.sd or nil
    local es = (t.to and t.to.k ~= "v") and sizeof(t.to) or nil
    return function(v)
      if type(v) == "table" then
        if v.arr then return { p = true, a = v.a, i = 0, es = v.es, sd = sd } end
        if v.p then
          if sd then v.sd = sd end
          if es and not v.es then v.es = es end
        end
      end
      return v
    end
  elseif k == "s" then
    return copy_val
  end
  return nil
end

local ZMT = { __index = function() return 0 end }     -- malloc した領域: 未使用の要素は 0

local zero
local function newstruct(sd, fr)
  local a = {}
  for _, f in ipairs(sd.fields) do a[f.name] = zero(f.t, fr) end
  return { st = sd, a = a }
end
local function newarray(t, fr)
  local n = t.n or (t.dynf and t.dynf(fr)) or 0
  if mtype(n) ~= "integer" then n = toint(n) end
  if n < 0 then error("配列の大きさが負です") end
  local a, et = {}, t.to
  if et.k == "a" or et.k == "s" then
    for j = 0, n - 1 do a[j] = zero(et, fr) end
  else
    local zv = (et.k == "f") and 0.0 or 0
    for j = 0, n - 1 do a[j] = zv end
  end
  return { arr = true, a = a, n = n, es = sizeof(et) }
end
zero = function(t, fr)
  local k = t.k
  if k == "a" then return newarray(t, fr)
  elseif k == "s" then return newstruct(t.sd, fr)
  elseif k == "f" then return 0.0 end
  return 0
end

local function topt(v)
  if type(v) == "table" and v.arr then return { p = true, a = v.a, i = 0, es = v.es } end
  return v
end

-- TeX の命令で、C の記号を書く (TeX と記号が重なる ^ などの代わり)
local TEXOPS = { oplus = "^", veebar = "^", land = "&&", lor = "||", wedge = "&", vee = "|", neg = "!", lnot = "!", bmod = "%", mod = "%", ll = "<<", gg = ">>",
  le = "<=", leq = "<=", ge = ">=", geq = ">=", ne = "!=", neq = "!=", cdot = "*", times = "*", div = "/" }
local function idiv(a, b)
  if b == 0 then error("整数を 0 で割りました") end
  local q = a // b
  if q < 0 and q * b ~= a then q = q + 1 end
  return q
end

local function bad() error("この値にはその演算ができません") end
local function c_add(a, b)
  if mtype(a) and mtype(b) then return a + b end
  a, b = topt(a), topt(b)
  if type(a) == "table" and a.p and mtype(b) == "integer" then return { p = true, a = a.a, i = a.i + b, es = a.es, sd = a.sd } end
  if type(b) == "table" and b.p and mtype(a) == "integer" then return { p = true, a = b.a, i = b.i + a, es = b.es, sd = b.sd } end
  bad()
end
local function c_sub(a, b)
  if mtype(a) and mtype(b) then return a - b end
  a, b = topt(a), topt(b)
  if type(a) == "table" and a.p then
    if mtype(b) == "integer" then return { p = true, a = a.a, i = a.i - b, es = a.es, sd = a.sd } end
    if type(b) == "table" and b.p then return a.i - b.i end
  end
  bad()
end
local function c_eq(a, b)
  if mtype(a) and mtype(b) then return a == b end
  a, b = topt(a), topt(b)
  if type(a) == "table" and type(b) == "table" then
    if a.fnobj and b.fnobj then return a.name == b.name end
    return a.p and b.p and a.a == b.a and a.i == b.i
  end
  return false
end
local function c_cmp(op, a, b)
  a, b = topt(a), topt(b)
  if type(a) == "table" and type(b) == "table" and a.p and b.p then a, b = a.i, b.i
  elseif not (mtype(a) and mtype(b)) then bad() end
  if op == "<" then return a < b elseif op == ">" then return a > b elseif op == "<=" then return a <= b else return a >= b end
end

local function numchk(x, y) if not (mtype(x) and mtype(y)) then bad() end end
local BIN = {}
BIN["+"] = c_add
BIN["-"] = c_sub
BIN["*"] = function(x, y) numchk(x, y); return x * y end
BIN["/"] = function(x, y)
  numchk(x, y)
  if mtype(x) == "integer" and mtype(y) == "integer" then return idiv(x, y) end
  return x / y
end
BIN["%"] = function(x, y)
  numchk(x, y)
  if mtype(x) == "integer" and mtype(y) == "integer" then
    if y == 0 then error("整数を 0 で割りました") end
    return math.fmod(x, y)
  end
  return math.fmod(x, y)
end
local function ints2(x, y) numchk(x, y); return toint(x), toint(y) end
BIN["&"] = function(x, y) x, y = ints2(x, y); return x & y end
BIN["|"] = function(x, y) x, y = ints2(x, y); return x | y end
BIN["^"] = function(x, y) x, y = ints2(x, y); return x ~ y end
BIN["<<"] = function(x, y) x, y = ints2(x, y); return x << y end
BIN[">>"] = function(x, y)
  x, y = ints2(x, y)
  if x >= 0 then return x >> y end
  return ~((~x) >> y)
end

local function bin_type(op, ta, tb)
  if op == "<" or op == ">" or op == "<=" or op == ">=" or op == "==" or op == "!=" or op == "&&" or op == "||" then return TINT end
  ta, tb = decay(ta), decay(tb)
  if op == "<<" or op == ">>" then return ta end
  if op == "+" then
    if ta.k == "p" then return ta elseif tb.k == "p" then return tb end
  elseif op == "-" then
    if ta.k == "p" then if tb.k == "p" then return TLONG end return ta end
  end
  if ta.k == "f" or tb.k == "f" then
    if (ta.k == "f" and ta.bits == 64) or (tb.k == "f" and tb.bits == 64) or ta.k ~= "f" and tb.k ~= "f" then return TDBL end
    return TDBL
  end
  if (ta.k == "i" and ta.bits == 64) or (tb.k == "i" and tb.bits == 64) then return TLONG end
  return TINT
end

----------------------------------------------------------------------
-- 字句解析 (+ プリプロセッサの #define)
----------------------------------------------------------------------
local ESC = { n = "\n", t = "\t", r = "\r", a = "\a", b = "\b", f = "\f", v = "\v", ["\\"] = "\\", ["'"] = "'", ['"'] = '"', ["?"] = "?" }
local function read_escape(src, i)             -- i: バックスラッシュの次の文字
  local c = src:sub(i, i)
  if c == "x" then
    local h = src:match("^%x+", i + 1)
    if not h then error("\\x の後が 16 進数ではありません", 0) end
    return schar(tonumber(h, 16) & 255), i + 1 + #h
  elseif c:match("[0-7]") then
    local o = src:match("^[0-7]+", i):sub(1, 3)
    return schar(tonumber(o, 8) & 255), i + #o
  end
  return ESC[c] or c, i + 1
end

local OPS3 = { ["<<="] = 1, [">>="] = 1, ["..."] = 1 }
local OPS2 = { ["++"] = 1, ["--"] = 1, ["->"] = 1, ["+="] = 1, ["-="] = 1, ["*="] = 1, ["/="] = 1, ["%="] = 1, ["&="] = 1, ["|="] = 1,
  ["^="] = 1, ["&&"] = 1, ["||"] = 1, ["=="] = 1, ["!="] = 1, ["<="] = 1, [">="] = 1, ["<<"] = 1, [">>"] = 1 }

local function scan(src, macros, allow_dir)
  local toks, i, n, line = {}, 1, #src, 1
  local function add(t, v) toks[#toks + 1] = { t = t, v = v, l = line } end
  while i <= n do
    local c = src:sub(i, i)
    if c == "\n" then line = line + 1; i = i + 1
    elseif c:match("%s") then i = i + 1
    elseif src:sub(i, i + 1) == "//" then i = src:find("\n", i, true) or (n + 1)
    elseif src:sub(i, i + 1) == "/*" then
      local e = src:find("*/", i + 2, true)
      if not e then error(line .. " 行目: コメントが閉じていません", 0) end
      for _ in src:sub(i, e):gmatch("\n") do line = line + 1 end
      i = e + 2
    elseif c == "#" then
      local e = src:find("\n", i, true) or (n + 1)
      local dl = src:sub(i + 1, e - 1)
      while dl:sub(-1) == "\\" and e <= n do
        local e2 = src:find("\n", e + 1, true) or (n + 1)
        dl = dl:sub(1, -2) .. " " .. src:sub(e + 1, e2 - 1); e = e2; line = line + 1
      end
      i = e
      if allow_dir then
        local d, rest = dl:match("^%s*(%a+)%s*(.*)$")
        if d == "define" then
          local name, ps, body = rest:match("^([%a_][%w_]*)%((.-)%)%s*(.*)$")
          if name then
            local pidx, k = {}, 0
            for p in ps:gmatch("[%a_][%w_]*") do k = k + 1; pidx[p] = k end
            macros[name] = { params = true, pidx = pidx, body = scan(body, macros, false) }
          else
            name, body = rest:match("^([%a_][%w_]*)%s*(.*)$")
            if name then macros[name] = { body = scan(body, macros, false) } end
          end
        elseif d == "undef" then macros[rest:match("^[%a_][%w_]*") or ""] = nil end
      end
    elseif c:match("%d") or (c == "." and src:sub(i + 1, i + 1):match("%d")) then
      local s = src:match("^0[xX]%x+", i)
      local v
      if s then v = tonumber(s); i = i + #s
      else
        s = src:match("^%d+%.?%d*[eE][+-]?%d+", i) or src:match("^%.%d+[eE][+-]?%d+", i) or src:match("^%d+%.%d*", i) or src:match("^%.%d+", i)
          or src:match("^0[bB][01]+", i) or src:match("^%d+", i)
        i = i + #s
        if s:match("^0[bB]") then v = tonumber(s:sub(3), 2)
        elseif s:find("[%.eE]") then v = tonumber(s) + 0.0
        elseif #s > 1 and s:sub(1, 1) == "0" then v = tonumber(s, 8) or error(line .. " 行目: 8 進数として読めません: " .. s, 0)
        else v = tonumber(s) end
      end
      local suf = src:match("^[uUlLfF]*", i)
      i = i + #suf
      if suf:find("[fF]") and mtype(v) == "integer" then v = v + 0.0 end
      add("num", v)
    elseif c:match("[%a_]") then
      local id = src:match("^[%w_]+", i); add("id", id); i = i + #id
    elseif c == '"' then
      local buf, j = {}, i + 1
      while true do
        local d = src:sub(j, j)
        if d == "" or d == "\n" then error(line .. " 行目: 文字列が閉じていません", 0) end
        if d == '"' then break end
        if d == "\\" then local s2, nj = read_escape(src, j + 1); buf[#buf + 1] = s2; j = nj
        else buf[#buf + 1] = d; j = j + 1 end
      end
      add("str", table.concat(buf)); i = j + 1
    elseif c == "'" then
      local j, ch = i + 1, nil
      if src:sub(j, j) == "\\" then ch, j = read_escape(src, j + 1)
      else
        local b = src:byte(j)
        local len = (b >= 0xF0 and 4) or (b >= 0xE0 and 3) or (b >= 0xC0 and 2) or 1
        ch = src:sub(j, j + len - 1); j = j + len
      end
      if src:sub(j, j) ~= "'" then error(line .. " 行目: 文字定数が正しくありません", 0) end
      add("num", #ch == 1 and sbyte(ch) or utf8.codepoint(ch)); i = j + 1
    elseif c == "\\" then                                  -- TeX の分数 \frac{a}{b} / \dfrac{a}{b}
      local nm = src:match("^\\(%a+)", i)
      if nm == "frac" or nm == "dfrac" then add("id", "\\frac"); i = i + 1 + #nm
      elseif nm and TEXOPS[nm] then
        local o = TEXOPS[nm]; i = i + 1 + #nm
        if o ~= "!" and src:sub(i, i) == "=" and src:sub(i + 1, i + 1) ~= "=" and not (o == "<=" or o == ">=" or o == "!=" or o == "&&" or o == "||") then o = o .. "="; i = i + 1 end
        add("op", o)
      else error(line .. " 行目: C の式で使えない TeX 命令です: \\" .. tostring(nm) .. " (使えるのは \\frac \\dfrac と、\\oplus \\land \\lor \\wedge \\vee \\neg \\bmod \\ll \\gg \\le \\ge \\ne \\cdot \\times \\div)", 0) end
    else
      local three, two = src:sub(i, i + 2), src:sub(i, i + 1)
      if OPS3[three] then add("op", three); i = i + 3
      elseif OPS2[two] then add("op", two); i = i + 2
      elseif c:match("[%+%-%*/%%&|%^~!<>=%?:;,%.%(%){}%[%]]") then add("op", c); i = i + 1
      else error(line .. " 行目: 解釈できない文字: " .. c, 0) end
    end
  end
  return toks
end

local function expand_macros(toks, macros)
  if next(macros) == nil then return toks end
  local out = {}
  local function ex(list, depth, active)
    local i = 1
    while i <= #list do
      local tk = list[i]
      local m = tk.t == "id" and macros[tk.v] or nil
      if m and not active[tk.v] and depth < 30 then
        if m.params then
          local nx = list[i + 1]
          if nx and nx.t == "op" and nx.v == "(" then
            local args, cur, d, j = {}, {}, 0, i + 2
            while j <= #list do
              local t2 = list[j]
              if t2.t == "op" and t2.v == "(" then d = d + 1; cur[#cur + 1] = t2
              elseif t2.t == "op" and t2.v == ")" then
                if d == 0 then break end
                d = d - 1; cur[#cur + 1] = t2
              elseif t2.t == "op" and t2.v == "," and d == 0 then args[#args + 1] = cur; cur = {}
              else cur[#cur + 1] = t2 end
              j = j + 1
            end
            if #cur > 0 or #args > 0 then args[#args + 1] = cur end
            local body = {}
            for _, bt in ipairs(m.body) do
              local pi = bt.t == "id" and m.pidx[bt.v] or nil
              if pi then for _, at in ipairs(args[pi] or {}) do body[#body + 1] = at end
              else body[#body + 1] = bt end
            end
            active[tk.v] = true; ex(body, depth + 1, active); active[tk.v] = nil
            i = j + 1
          else out[#out + 1] = tk; i = i + 1 end
        else
          active[tk.v] = true; ex(m.body, depth + 1, active); active[tk.v] = nil
          i = i + 1
        end
      else out[#out + 1] = tk; i = i + 1 end
    end
  end
  ex(toks, 0, {})
  return out
end

----------------------------------------------------------------------
-- 構文解析 + クロージャへの変換
----------------------------------------------------------------------
local function peek() return TK[TP] end
local function nxt() local t = TK[TP]; TP = TP + 1; return t end
local function isop(v, k) local t = TK[TP + (k or 0)]; return t ~= nil and t.t == "op" and t.v == v end
local function accept(v) if isop(v) then TP = TP + 1; return true end return false end
local function perr(msg) local t = TK[TP] or TK[#TK]; error(sformat("%d 行目: %s", t and t.l or 0, msg), 0) end
local function expect(v)
  if not accept(v) then local t = TK[TP]; perr("`" .. v .. "` が必要です (`" .. tostring(t and t.v) .. "` の所)") end
end
local function ident()
  local t = TK[TP]
  if not t or t.t ~= "id" then perr("名前が必要です") end
  TP = TP + 1
  return t.v
end

local function push_scope() S.scope = { vars = {}, parent = S.scope } end
local function pop_scope() S.scope = S.scope.parent end
local function lookup(name)
  local sc = S.scope
  while sc do
    local v = sc.vars[name]
    if v then return v end
    sc = sc.parent
  end
  return S.gvars[name]
end

local parse_expr, parse_assign, parse_unary, parse_stmt, parse_block, parse_init, parse_specifiers, parse_declarator, parse_decl_stmt

local TYPEKW = { int = 1, char = 1, short = 1, long = 1, float = 1, double = 1, void = 1, unsigned = 1, signed = 1, const = 1, volatile = 1,
  struct = 1, union = 1, enum = 1, static = 1, extern = 1, register = 1, typedef = 1, inline = 1 }
local function is_type_start(k)
  local t = TK[TP + (k or 0)]
  if not t or t.t ~= "id" then return false end
  if TYPEKW[t.v] then return true end
  if S.typedefs[t.v] then return not lookup(t.v) end
  return false
end

local function const_eval(node)
  local ok, v = pcall(node.f, nil)
  if ok then return v end
  return nil
end

local function mk(f, t, lv) return { f = f, t = t, lv = lv } end
local function constnode(v, t) return { f = function() return v end, t = t or TINT, const = v } end

-- 構造体・列挙体 ----------------------------------------------------
local function parse_struct()
  local kw = nxt().v
  if kw == "union" then perr("union には対応していません") end
  local tag
  if peek().t == "id" then tag = nxt().v end
  local sd = tag and S.structs[tag] or nil
  if isop("{") then
    if not sd or sd.defined then sd = { name = tag, fields = {}, byname = {} }; if tag then S.structs[tag] = sd end end
    nxt()
    while not isop("}") do
      local base = parse_specifiers()
      if not base then perr("構造体のメンバの型が分かりません") end
      repeat
        local name, t = parse_declarator(base)
        if not name then perr("メンバの名前がありません") end
        local f = { name = name, t = t }
        sd.fields[#sd.fields + 1] = f; sd.byname[name] = f
      until not accept(",")
      expect(";")
    end
    expect("}"); sd.defined = true
  elseif not sd then
    sd = { name = tag, fields = {}, byname = {} }
    if tag then S.structs[tag] = sd end
  end
  return { k = "s", sd = sd }
end

local function parse_enum()
  nxt()
  if peek().t == "id" then nxt() end
  if accept("{") then
    local v = 0
    while not isop("}") do
      local name = ident()
      if accept("=") then
        local e = parse_assign()
        local cv = const_eval(e)
        if mtype(cv) ~= "integer" then perr("列挙定数は整数の定数で書いてください") end
        v = cv
      end
      S.consts[name] = v
      v = v + 1
      if not accept(",") then break end
    end
    expect("}")
  end
  return TINT
end

-- 型指定子 ------------------------------------------------------------
parse_specifiers = function()
  local flags = {}
  local uns, sgn, short, nlong, base, basetype, seen = false, false, false, 0, nil, nil, false
  while true do
    local tk = TK[TP]
    if tk.t ~= "id" then break end
    local v = tk.v
    if v == "const" or v == "volatile" or v == "register" or v == "inline" or v == "restrict" then TP = TP + 1; seen = true
    elseif v == "extern" then flags.extern = true; TP = TP + 1; seen = true
    elseif v == "static" then flags.static = true; TP = TP + 1; seen = true
    elseif v == "typedef" then flags.typedef = true; TP = TP + 1; seen = true
    elseif v == "unsigned" then uns = true; TP = TP + 1; seen = true
    elseif v == "signed" then sgn = true; TP = TP + 1; seen = true
    elseif v == "short" then short = true; TP = TP + 1; seen = true
    elseif v == "long" then nlong = nlong + 1; TP = TP + 1; seen = true
    elseif v == "int" or v == "char" or v == "float" or v == "double" or v == "void" then
      if base then break end
      base = v; TP = TP + 1; seen = true
    elseif v == "struct" or v == "union" then
      if basetype or base then break end
      basetype = parse_struct(); seen = true
    elseif v == "enum" then
      if basetype or base then break end
      basetype = parse_enum(); seen = true
    elseif S.typedefs[v] and not basetype and not base and not uns and not sgn and not short and nlong == 0 and not lookup(v) then
      basetype = S.typedefs[v]; TP = TP + 1; seen = true
    else break end
  end
  if not seen then return nil end
  local t
  if basetype then t = basetype
  elseif base == "char" then t = mkint(8, uns)
  elseif base == "float" then t = TFLT
  elseif base == "double" then t = TDBL
  elseif base == "void" then t = TVOID
  else
    local bits = short and 16 or (nlong >= 1 and 64 or 32)
    t = mkint(bits, uns)
  end
  return t, flags
end

-- 宣言子 ----------------------------------------------------------------
local function skip_parens()               -- ( の中身を読み飛ばす
  expect("(")
  local d = 1
  while d > 0 do
    local t = nxt()
    if t.t == "eof" then perr("括弧が閉じていません") end
    if t.t == "op" then if t.v == "(" then d = d + 1 elseif t.v == ")" then d = d - 1 end end
  end
end

parse_declarator = function(base)
  local t = base
  while accept("*") do
    t = ptrto(t)
    while peek().t == "id" and (peek().v == "const" or peek().v == "volatile" or peek().v == "restrict") do TP = TP + 1 end
  end
  if isop("(") and isop("*", 1) then            -- 関数ポインタ  int (*f)(int, int)
    nxt(); nxt()
    while accept("*") do end
    local name
    if peek().t == "id" then name = nxt().v end
    expect(")")
    skip_parens()
    return name, { k = "p", to = TVOID, fn = true }
  end
  local name
  if peek().t == "id" and not TYPEKW[peek().v] then name = nxt().v end
  local dims = {}
  while accept("[") do
    if isop("]") then dims[#dims + 1] = false
    else
      local e = parse_assign()
      local cv = const_eval(e)
      if mtype(cv) == "integer" then dims[#dims + 1] = cv else dims[#dims + 1] = e end
    end
    expect("]")
  end
  for j = #dims, 1, -1 do
    local d = dims[j]
    if type(d) == "table" then t = { k = "a", to = t, dynf = d.f }
    elseif d == false then t = { k = "a", to = t }
    else t = { k = "a", to = t, n = d } end
  end
  return name, t
end

local function parse_type_name()
  local t = parse_specifiers()
  if not t then perr("型が必要です") end
  local _, t2 = parse_declarator(t)
  return t2
end

----------------------------------------------------------------------
-- 式
----------------------------------------------------------------------
local function var_node(v)
  local t = v.t
  if v.kind == "l" then
    local slot = v.slot
    return { f = function(fr) return fr[slot][0] end, t = t, lv = function(fr) return fr[slot], 0 end }
  end
  local a = v.a
  return { f = function() return a[0] end, t = t, lv = function() return a, 0 end }
end

local function read_lv(lv)
  return function(fr)
    local t, k = lv(fr)
    local v = t[k]
    if v == nil then error("範囲外のアクセスです") end
    return v
  end
end

local function str_obj(s)
  local a = {}
  for j = 1, #s do a[j - 1] = sbyte(s, j) end
  a[#s] = 0
  return { arr = true, a = a, n = #s + 1, es = 1 }
end

local function index_node(base, idx)
  local bt = base.t
  if not bt or (bt.k ~= "a" and bt.k ~= "p") then perr("添字を付けられない式です") end
  local bf, xf = base.f, idx.f
  local lv = function(fr)
    local b = bf(fr)
    local i = xf(fr)
    if type(b) ~= "table" then error("NULL ポインタまたは配列でない値に添字を付けました") end
    if b.arr then
      if i < 0 or i >= b.n then error(sformat("配列の範囲外です (添字 %s, 要素数 %d)", tostring(i), b.n)) end
      return b.a, i
    end
    if not b.p then error("ポインタでない値に添字を付けました") end
    return b.a, b.i + i
  end
  return { f = read_lv(lv), t = bt.to, lv = lv }
end

local function member_node(base, name, arrow)
  local bt = base.t
  local sd
  if arrow then
    if bt and (bt.k == "p" or bt.k == "a") and bt.to.k == "s" then sd = bt.to.sd end
  elseif bt and bt.k == "s" then sd = bt.sd end
  if not sd then perr("`" .. name .. "` を持つ構造体ではありません") end
  local fld = sd.byname[name]
  if not fld then perr("構造体に `" .. name .. "` というメンバがありません") end
  local bf, blv = base.f, base.lv
  local lv
  if arrow then
    lv = function(fr)
      local pv = topt(bf(fr))
      if type(pv) ~= "table" or not pv.p then error("NULL ポインタの `->" .. name .. "` を参照しました") end
      local t, k = pv.a, pv.i
      local obj = t[k]
      if type(obj) ~= "table" or not obj.st then
        local sd2 = pv.sd or sd
        obj = newstruct(sd2, fr); t[k] = obj
      end
      return obj.a, name
    end
  elseif blv then
    lv = function(fr) local t, k = blv(fr); return t[k].a, name end
  else
    lv = function(fr) return bf(fr).a, name end
  end
  return { f = read_lv(lv), t = fld.t, lv = lv }
end

local function addr_node(e)
  if e.fname then return e end
  if not e.lv then perr("& の対象は変数・要素・メンバでなければなりません") end
  local lv, et = e.lv, e.t
  if et.k == "a" then
    local f = e.f
    return mk(function(fr) local arr = f(fr); return { p = true, a = arr.a, i = 0, es = arr.es } end, ptrto(et.to))
  end
  local es = sizeof(et)
  local sd = et.k == "s" and et.sd or nil
  return mk(function(fr) local t, k = lv(fr); return { p = true, a = t, i = k, es = es, sd = sd } end, ptrto(et))
end

local function deref_node(e)
  if e.fname or (e.t and e.t.k == "p" and e.t.fn) then return e end
  local et = decay(e.t)
  if et.k ~= "p" then perr("* の対象がポインタではありません") end
  local ef = e.f
  local lv = function(fr)
    local pv = topt(ef(fr))
    if type(pv) ~= "table" or not pv.p then error("NULL ポインタを * で参照しました") end
    return pv.a, pv.i
  end
  return { f = read_lv(lv), t = et.to, lv = lv }
end

local function incdec(e, delta, post)
  if not e.lv then perr("++ / -- の対象が変数ではありません") end
  local lv, cv = e.lv, convfn(e.t)
  return mk(function(fr)
    local t, k = lv(fr)
    local old = t[k]
    local new = c_add(old, delta)
    if cv then new = cv(new) end
    t[k] = new
    if post then return old end
    return new
  end, e.t)
end

local function binop(op, A, B)
  local fa, fb = A.f, B.f
  local t = bin_type(op, A.t, B.t)
  local f
  if op == "+" then
    f = function(fr) local x, y = fa(fr), fb(fr); if mtype(x) and mtype(y) then return x + y end return c_add(x, y) end
  elseif op == "-" then
    f = function(fr) local x, y = fa(fr), fb(fr); if mtype(x) and mtype(y) then return x - y end return c_sub(x, y) end
  elseif op == "*" then
    f = function(fr) local x, y = fa(fr), fb(fr); if mtype(x) and mtype(y) then return x * y end return BIN["*"](x, y) end
  elseif op == "/" then
    f = function(fr)
      local x, y = fa(fr), fb(fr)
      if mtype(x) == "integer" and mtype(y) == "integer" then
        if y == 0 then error("整数を 0 で割りました") end
        local q = x // y
        if q < 0 and q * y ~= x then q = q + 1 end
        return q
      end
      return BIN["/"](x, y)
    end
  elseif op == "%" then
    f = function(fr) local x, y = fa(fr), fb(fr); return BIN["%"](x, y) end
  elseif op == "<" or op == ">" or op == "<=" or op == ">=" then
    if op == "<" then f = function(fr) local x, y = fa(fr), fb(fr); if mtype(x) and mtype(y) then return x < y and 1 or 0 end return c_cmp("<", x, y) and 1 or 0 end
    elseif op == ">" then f = function(fr) local x, y = fa(fr), fb(fr); if mtype(x) and mtype(y) then return x > y and 1 or 0 end return c_cmp(">", x, y) and 1 or 0 end
    elseif op == "<=" then f = function(fr) local x, y = fa(fr), fb(fr); if mtype(x) and mtype(y) then return x <= y and 1 or 0 end return c_cmp("<=", x, y) and 1 or 0 end
    else f = function(fr) local x, y = fa(fr), fb(fr); if mtype(x) and mtype(y) then return x >= y and 1 or 0 end return c_cmp(">=", x, y) and 1 or 0 end end
  elseif op == "==" then
    f = function(fr) return c_eq(fa(fr), fb(fr)) and 1 or 0 end
  elseif op == "!=" then
    f = function(fr) return c_eq(fa(fr), fb(fr)) and 0 or 1 end
  elseif op == "&&" then
    f = function(fr) if fa(fr) ~= 0 then return fb(fr) ~= 0 and 1 or 0 end return 0 end
  elseif op == "||" then
    f = function(fr) if fa(fr) ~= 0 then return 1 end return fb(fr) ~= 0 and 1 or 0 end
  else
    local g = BIN[op]
    f = function(fr) return g(fa(fr), fb(fr)) end
  end
  return mk(f, t)
end

local ASSIGN_OPS = { ["+="] = "+", ["-="] = "-", ["*="] = "*", ["/="] = "/", ["%="] = "%", ["&="] = "&", ["|="] = "|", ["^="] = "^", ["<<="] = "<<", [">>="] = ">>" }

local PREC = { ["||"] = 1, ["&&"] = 2, ["|"] = 3, ["^"] = 4, ["&"] = 5, ["=="] = 6, ["!="] = 6, ["<"] = 7, [">"] = 7, ["<="] = 7, [">="] = 7,
  ["<<"] = 8, [">>"] = 8, ["+"] = 9, ["-"] = 9, ["*"] = 10, ["/"] = 10, ["%"] = 10 }

local function parse_binary(minp)
  local left = parse_unary()
  while true do
    local tk = TK[TP]
    local p = tk.t == "op" and PREC[tk.v] or nil
    if not p or p < minp then break end
    TP = TP + 1
    local right = parse_binary(p + 1)
    left = binop(tk.v, left, right)
  end
  return left
end

local function parse_ternary()
  local c = parse_binary(1)
  if accept("?") then
    local a = parse_expr()
    expect(":")
    local b = parse_ternary()
    local cf, af, bf = c.f, a.f, b.f
    return mk(function(fr) if cf(fr) ~= 0 then return af(fr) end return bf(fr) end, a.t)
  end
  return c
end

parse_assign = function()
  local left = parse_ternary()
  local tk = TK[TP]
  if tk.t == "op" and (tk.v == "=" or ASSIGN_OPS[tk.v]) then
    TP = TP + 1
    if not left.lv then perr("代入の左辺が変数ではありません") end
    local right = parse_assign()
    local lv, rf = left.lv, right.f
    local cv = convfn(left.t)
    if left.t.k == "a" then perr("配列には代入できません") end
    if tk.v == "=" then
      return mk(function(fr)
        local v = rf(fr)
        if cv then v = cv(v) end
        local t, k = lv(fr)
        t[k] = v
        return v
      end, left.t)
    end
    local g = BIN[ASSIGN_OPS[tk.v]]
    return mk(function(fr)
      local r = rf(fr)
      local t, k = lv(fr)
      local v = g(t[k], r)
      if cv then v = cv(v) end
      t[k] = v
      return v
    end, left.t)
  end
  return left
end

parse_expr = function()
  local e = parse_assign()
  while accept(",") do
    local b = parse_assign()
    local af, bf = e.f, b.f
    e = mk(function(fr) af(fr); return bf(fr) end, b.t)
  end
  return e
end

-- 組込み関数・関数の呼び出し -------------------------------------------
local BUILTINS = {}

local function call_fn(fn, args)
  local fr = {}
  local ps = fn.params
  for j = 1, #ps do
    local v = args[j]
    if v == nil then error("関数 " .. tostring(fn.name) .. " の引数が足りません") end
    local cv = ps[j].cv
    if cv then v = cv(v) end
    fr[ps[j].slot] = { [0] = v }
  end
  S.depth = S.depth + 1
  if S.depth > 3000 then error("再帰が深すぎます") end
  S.steps = S.steps + 1
  if S.steps > S.maxsteps then error("実行が長すぎます (無限ループかもしれません)") end
  local sig, val = fn.body(fr)
  S.depth = S.depth - 1
  if sig == RET then return val end
  return 0
end

local function callval(fv, av)
  if type(fv) ~= "table" or not fv.fnobj then error("関数ポインタが正しくありません (NULL?)") end
  local fn = S.funcs[fv.name]
  if fn and fn.body then return call_fn(fn, av) end
  local b = BUILTINS[fv.name]
  if b then return b.f(av) end
  error("未定義の関数: " .. fv.name)
end

local function call_node(n, args)
  local na = #args
  local argf = {}
  for j = 1, na do argf[j] = args[j].f end
  if n.fname then
    local name = n.fname
    local target, builtin
    local ud = S.funcs[name]
    local rt = ud and ud.rt or (BUILTINS[name] and BUILTINS[name].t) or TINT
    local function f(fr)
      local av = {}
      for j = 1, na do av[j] = argf[j](fr) end
      if not target and not builtin then
        target = S.funcs[name]
        if not (target and target.body) then
          target = nil
          builtin = BUILTINS[name]
          if not builtin then error("未定義の関数: " .. name) end
        end
      end
      if target then return call_fn(target, av) end
      return builtin.f(av)
    end
    return mk(f, rt)
  end
  local nf = n.f
  return mk(function(fr)
    local av = {}
    for j = 1, na do av[j] = argf[j](fr) end
    return callval(nf(fr), av)
  end, TINT)
end

-- 一次式・後置 -----------------------------------------------------------
local function parse_primary()
  local tk = TK[TP]
  if tk.t == "num" then
    TP = TP + 1
    return constnode(tk.v, mtype(tk.v) == "float" and TDBL or TINT)
  elseif tk.t == "str" then
    local s = tk.v
    TP = TP + 1
    while TK[TP].t == "str" do s = s .. TK[TP].v; TP = TP + 1 end
    local obj = str_obj(s)
    return mk(function() return obj end, arrof(TCHAR, #s + 1))
  elseif tk.t == "id" and tk.v == "\\frac" then
    TP = TP + 1
    expect("{")
    local a = parse_expr()
    expect("}")
    expect("{")
    local b = parse_expr()
    expect("}")
    return binop("/", a, b)
  elseif tk.t == "id" then
    TP = TP + 1
    local name = tk.v
    local v = lookup(name)
    if v then return var_node(v) end
    local c = S.consts[name]
    if c ~= nil then return constnode(c, mtype(c) == "float" and TDBL or TINT) end
    if S.funcs[name] or BUILTINS[name] or isop("(") then
      local fo = { fnobj = true, name = name }
      local nd = mk(function() return fo end, ptrto(TVOID))
      nd.fname = name
      return nd
    end
    TP = TP - 1
    perr("未定義の名前: " .. name)
  elseif tk.t == "op" and tk.v == "(" then
    TP = TP + 1
    local e = parse_expr()
    expect(")")
    return e
  end
  perr("式が必要です (`" .. tostring(tk.v) .. "` の所)")
end

local function parse_postfix()
  local n = parse_primary()
  while true do
    local tk = TK[TP]
    if tk.t ~= "op" then break end
    local v = tk.v
    if v == "[" then
      TP = TP + 1
      local ix = parse_expr()
      expect("]")
      n = index_node(n, ix)
    elseif v == "(" then
      TP = TP + 1
      local args = {}
      if not isop(")") then
        repeat args[#args + 1] = parse_assign() until not accept(",")
      end
      expect(")")
      n = call_node(n, args)
    elseif v == "." then
      TP = TP + 1
      n = member_node(n, ident(), false)
    elseif v == "->" then
      TP = TP + 1
      n = member_node(n, ident(), true)
    elseif v == "++" then TP = TP + 1; n = incdec(n, 1, true)
    elseif v == "--" then TP = TP + 1; n = incdec(n, -1, true)
    else break end
  end
  return n
end

parse_unary = function()
  local tk = TK[TP]
  if tk.t == "op" then
    local v = tk.v
    if v == "-" then
      TP = TP + 1
      local e = parse_unary(); local ef = e.f
      return mk(function(fr) return -ef(fr) end, decay(e.t))
    elseif v == "+" then TP = TP + 1; return parse_unary()
    elseif v == "!" then
      TP = TP + 1
      local e = parse_unary(); local ef = e.f
      return mk(function(fr) return (ef(fr) == 0) and 1 or 0 end, TINT)
    elseif v == "~" then
      TP = TP + 1
      local e = parse_unary(); local ef = e.f
      return mk(function(fr) return ~toint(ef(fr)) end, decay(e.t))
    elseif v == "*" then TP = TP + 1; return deref_node(parse_unary())
    elseif v == "&" then TP = TP + 1; return addr_node(parse_unary())
    elseif v == "++" then TP = TP + 1; return incdec(parse_unary(), 1, false)
    elseif v == "--" then TP = TP + 1; return incdec(parse_unary(), -1, false)
    elseif v == "(" and is_type_start(1) then
      TP = TP + 1
      local t = parse_type_name()
      expect(")")
      local e = parse_unary()
      local ef = e.f
      if t.k == "v" then return mk(function(fr) ef(fr); return 0 end, t) end
      local cv = convfn(t)
      if not cv then return mk(ef, t) end
      return mk(function(fr) return cv(ef(fr)) end, t)
    end
  elseif tk.t == "id" and tk.v == "sizeof" then
    TP = TP + 1
    local t
    if isop("(") and is_type_start(1) then
      TP = TP + 1
      t = parse_type_name()
      expect(")")
    else
      t = parse_unary().t or TINT
    end
    return constnode(sizeof(t), TLONG)
  end
  return parse_postfix()
end

----------------------------------------------------------------------
-- 初期化子
----------------------------------------------------------------------
parse_init = function(t)
  if t.k == "a" then
    local et = t.to
    if peek().t == "str" and et.k == "i" and et.bits == 8 then
      local s = nxt().v
      while TK[TP].t == "str" do s = s .. nxt().v end
      if not t.n and not t.dynf then t.n = #s + 1 end
      return function(fr)
        local arr = newarray(t, fr)
        for j = 1, math.min(#s, arr.n) do arr.a[j - 1] = sbyte(s, j) end
        return arr
      end
    end
    if accept("{") then
      local items = {}
      while not isop("}") do
        items[#items + 1] = parse_init(et)
        if not accept(",") then break end
      end
      expect("}")
      if not t.n and not t.dynf then t.n = #items end
      return function(fr)
        local arr = newarray(t, fr)
        for j = 1, math.min(#items, arr.n) do arr.a[j - 1] = items[j](fr) end
        return arr
      end
    end
    perr("配列の初期化は { ... } か文字列で書いてください")
  elseif t.k == "s" and isop("{") then
    nxt()
    local sd, items, idx = t.sd, {}, 1
    while not isop("}") do
      if accept(".") then
        local fname = ident()
        expect("=")
        local found
        for j, f in ipairs(sd.fields) do if f.name == fname then found = j end end
        if not found then perr("メンバ " .. fname .. " がありません") end
        idx = found
      end
      local f = sd.fields[idx]
      if not f then perr("初期化子が多すぎます") end
      items[#items + 1] = { name = f.name, init = parse_init(f.t) }
      idx = idx + 1
      if not accept(",") then break end
    end
    expect("}")
    return function(fr)
      local s = newstruct(sd, fr)
      for _, it in ipairs(items) do s.a[it.name] = it.init(fr) end
      return s
    end
  end
  local e = parse_assign()
  local ef, cv = e.f, convfn(t)
  if cv then return function(fr) return cv(ef(fr)) end end
  return ef
end

----------------------------------------------------------------------
-- 文
----------------------------------------------------------------------
local function new_slot()
  S.fn.nslot = S.fn.nslot + 1
  return S.fn.nslot
end

parse_decl_stmt = function()
  local base, flags = parse_specifiers()
  if not base then perr("宣言が読めません") end
  local actions = {}
  if not isop(";") then
    repeat
      local name, t = parse_declarator(base)
      if not name then perr("変数の名前がありません") end
      if flags.typedef then S.typedefs[name] = t
      else
        local init
        local varrec
        if flags.static then
          local a = {}
          varrec = { kind = "g", a = a, t = t }
          S.scope.vars[name] = varrec
          if accept("=") then init = parse_init(t) end
          a[0] = init and init({}) or zero(t, {})
        else
          local slot = new_slot()
          varrec = { kind = "l", slot = slot, t = t }
          S.scope.vars[name] = varrec
          if accept("=") then init = parse_init(t) end
          if init then
            actions[#actions + 1] = function(fr) fr[slot] = { [0] = init(fr) } end
          else
            actions[#actions + 1] = function(fr) fr[slot] = { [0] = zero(t, fr) } end
          end
        end
      end
    until not accept(",")
  end
  expect(";")
  local n = #actions
  if n == 0 then return function() end end
  if n == 1 then return actions[1] end
  return function(fr) for j = 1, n do actions[j](fr) end end
end

local function tick()
  S.steps = S.steps + 1
  if S.steps > S.maxsteps then error("実行が長すぎます (無限ループかもしれません)") end
end

parse_block = function()
  expect("{")
  push_scope()
  local stmts = {}
  while not isop("}") do
    if peek().t == "eof" then perr("} が足りません") end
    stmts[#stmts + 1] = parse_stmt()
  end
  expect("}")
  pop_scope()
  local n = #stmts
  if n == 0 then return function() end end
  if n == 1 then return stmts[1] end
  return function(fr)
    for j = 1, n do
      local s, v = stmts[j](fr)
      if s then return s, v end
    end
  end
end

parse_stmt = function()
  local tk = TK[TP]
  if tk.t == "op" then
    if tk.v == ";" then TP = TP + 1; return function() end end
    if tk.v == "{" then return parse_block() end
  end
  if tk.t == "id" then
    local v = tk.v
    if v == "if" then
      TP = TP + 1
      expect("(")
      local c = parse_expr()
      expect(")")
      local a = parse_stmt()
      local b
      if peek().t == "id" and peek().v == "else" then TP = TP + 1; b = parse_stmt() end
      local cf = c.f
      if b then return function(fr) if cf(fr) ~= 0 then return a(fr) else return b(fr) end end end
      return function(fr) if cf(fr) ~= 0 then return a(fr) end end
    elseif v == "while" then
      TP = TP + 1
      expect("(")
      local c = parse_expr()
      expect(")")
      local body = parse_stmt()
      local cf = c.f
      return function(fr)
        while cf(fr) ~= 0 do
          local s, rv = body(fr)
          if s then if s == BRK then break elseif s == RET then return s, rv end end
          tick()
        end
      end
    elseif v == "do" then
      TP = TP + 1
      local body = parse_stmt()
      if not (peek().t == "id" and peek().v == "while") then perr("do の後に while が必要です") end
      TP = TP + 1
      expect("(")
      local c = parse_expr()
      expect(")")
      expect(";")
      local cf = c.f
      return function(fr)
        repeat
          local s, rv = body(fr)
          if s then if s == BRK then break elseif s == RET then return s, rv end end
          tick()
        until cf(fr) == 0
      end
    elseif v == "for" then
      TP = TP + 1
      expect("(")
      push_scope()
      local init
      if isop(";") then TP = TP + 1
      elseif is_type_start() then init = parse_decl_stmt()
      else
        local e = parse_expr(); expect(";")
        local ef = e.f
        init = function(fr) ef(fr) end
      end
      local cond, step
      if not isop(";") then cond = parse_expr() end
      expect(";")
      if not isop(")") then step = parse_expr() end
      expect(")")
      local body = parse_stmt()
      pop_scope()
      local cf, sf = cond and cond.f, step and step.f
      return function(fr)
        if init then init(fr) end
        while (not cf) or cf(fr) ~= 0 do
          local s, rv = body(fr)
          if s then if s == BRK then break elseif s == RET then return s, rv end end
          if sf then sf(fr) end
          tick()
        end
      end
    elseif v == "return" then
      TP = TP + 1
      if accept(";") then return function() return RET, 0 end end
      local e = parse_expr()
      expect(";")
      local ef = e.f
      local cv = S.fn and S.fn.rt and convfn(S.fn.rt) or nil
      if S.fn and S.fn.rt and S.fn.rt.k == "v" then cv = nil end
      if cv then return function(fr) return RET, cv(ef(fr)) end end
      return function(fr) return RET, ef(fr) end
    elseif v == "break" then TP = TP + 1; expect(";"); return function() return BRK end
    elseif v == "continue" then TP = TP + 1; expect(";"); return function() return CONT end
    elseif v == "goto" then perr("goto には対応していません")
    elseif v == "switch" then
      TP = TP + 1
      expect("(")
      local c = parse_expr()
      expect(")")
      expect("{")
      push_scope()
      local stmts, labels, deflab = {}, {}, nil
      while not isop("}") do
        if peek().t == "eof" then perr("} が足りません") end
        if peek().t == "id" and peek().v == "case" then
          TP = TP + 1
          local e = parse_ternary()
          local cv = const_eval(e)
          if cv == nil then perr("case の値は定数で書いてください") end
          expect(":")
          labels[cv] = #stmts + 1
        elseif peek().t == "id" and peek().v == "default" then
          TP = TP + 1; expect(":")
          deflab = #stmts + 1
        else stmts[#stmts + 1] = parse_stmt() end
      end
      expect("}")
      pop_scope()
      local cf, n = c.f, #stmts
      return function(fr)
        local val = toint(cf(fr))
        local start = labels[val] or deflab
        if not start then return end
        for j = start, n do
          local s, rv = stmts[j](fr)
          if s then
            if s == BRK then return end
            return s, rv
          end
        end
      end
    elseif is_type_start() then
      return parse_decl_stmt()
    end
  end
  local e = parse_expr()
  expect(";")
  local ef = e.f
  return function(fr) ef(fr) end
end

----------------------------------------------------------------------
-- トップレベル (関数・大域変数・struct / typedef)
----------------------------------------------------------------------
local function parse_params()
  expect("(")
  local params = {}
  if isop(")") then
  elseif peek().t == "id" and peek().v == "void" and isop(")", 1) then TP = TP + 1
  else
    repeat
      if accept("...") then break end
      local base = parse_specifiers()
      if not base then perr("引数の型が分かりません") end
      local pname, pt = parse_declarator(base)
      if pt.k == "a" then pt = ptrto(pt.to) end
      params[#params + 1] = { name = pname, t = pt }
    until not accept(",")
  end
  expect(")")
  return params
end

local function parse_toplevel()
  while peek().t ~= "eof" do
    if accept(";") then
    else
      local base, flags = parse_specifiers()
      if not base then perr("解釈できない記述です (`" .. tostring(peek().v) .. "`)") end
      if not accept(";") then
        repeat
          local name, t = parse_declarator(base)
          if not name then perr("名前がありません") end
          if flags.typedef then S.typedefs[name] = t
          elseif isop("(") then
            local params = parse_params()
            local fn = { name = name, rt = t, params = params }
            if isop("{") then
              S.fn = fn
              fn.nslot = 0
              S.scope = { vars = {}, parent = nil }
              for _, p in ipairs(params) do
                if not p.name then perr("引数の名前がありません") end
                p.slot = new_slot()
                p.cv = convfn(p.t)
                S.scope.vars[p.name] = { kind = "l", slot = p.slot, t = p.t }
              end
              S.funcs[name] = fn
              fn.body = parse_block()
              S.fn, S.scope = nil, nil
              goto continue_top
            else
              if not S.funcs[name] then S.funcs[name] = fn end
            end
          else
            local a = {}
            S.gvars[name] = { kind = "g", a = a, t = t }
            S.fn = { nslot = 0 }
            S.scope = { vars = {}, parent = nil }
            local init
            if accept("=") then init = parse_init(t) end
            S.fn, S.scope = nil, nil
            local ok, v = pcall(function() if init then return init({}) end return zero(t, {}) end)
            if not ok then perr("大域変数の初期値は定数で書いてください: " .. tostring(v)) end
            a[0] = v
          end
        until not accept(",")
        expect(";")
      end
    end
    ::continue_top::
  end
end

----------------------------------------------------------------------
-- 組込み関数
----------------------------------------------------------------------
local function def(name, t, f) BUILTINS[name] = { f = f, t = t } end

local function cstr(v)
  v = topt(v)
  if type(v) ~= "table" or not v.p then
    if v == 0 then return "(null)" end
    error("文字列ではありません")
  end
  local a, i, buf = v.a, v.i, {}
  while true do
    local c = a[i]
    if not c or c == 0 then break end
    buf[#buf + 1] = schar(c & 255)
    i = i + 1
  end
  return table.concat(buf)
end

local function write_cstr(dst, s, maxn)
  dst = topt(dst)
  if type(dst) ~= "table" or not dst.p then error("書き込み先がポインタではありません") end
  local n = #s
  if maxn and n > maxn - 1 then n = maxn - 1 end
  for j = 1, n do dst.a[dst.i + j - 1] = sbyte(s, j) end
  dst.a[dst.i + n] = 0
end

local ptr_ids, ptr_next = setmetatable({}, { __mode = "k" }), 0
local function c_format(fmt, av, first)
  local out, ai, i, n = {}, first, 1, #fmt
  local function nextarg()
    local v = av[ai]
    if v == nil then error("printf の引数が足りません") end
    ai = ai + 1
    return v
  end
  while i <= n do
    local j = fmt:find("%", i, true)
    if not j then out[#out + 1] = fmt:sub(i); break end
    if j > i then out[#out + 1] = fmt:sub(i, j - 1) end
    if fmt:sub(j + 1, j + 1) == "%" then out[#out + 1] = "%"; i = j + 2
    else
      local flags, width, prec, len, conv, e = fmt:match("^([-+ #0]*)(%*?%d*)(%.?%*?%d*)([hlLzjt]*)(.)()", j + 1)
      if not conv then error("printf の書式が正しくありません") end
      if width == "*" then width = tostring(toint(nextarg())) end
      if prec == ".*" then prec = "." .. tostring(toint(nextarg())) end
      local long = len:find("[lzjt]") ~= nil
      local spec = "%" .. flags .. width .. prec
      if conv == "d" or conv == "i" then
        local v = toint(nextarg())
        if type(v) ~= "number" then v = 0 end
        if not long then v = v & 0xFFFFFFFF; if v >= 0x80000000 then v = v - 0x100000000 end end
        out[#out + 1] = sformat(spec .. "d", v)
      elseif conv == "u" then
        local v = toint(nextarg())
        if not long then v = v & 0xFFFFFFFF end
        if v < 0 then out[#out + 1] = sformat("%.0f", v + 18446744073709551616.0)
        else out[#out + 1] = sformat(spec .. "d", v) end
      elseif conv == "x" or conv == "X" or conv == "o" then
        local v = toint(nextarg())
        if not long then v = v & 0xFFFFFFFF end
        out[#out + 1] = sformat(spec .. conv, v)
      elseif conv == "c" then
        local v = toint(nextarg())
        out[#out + 1] = sformat("%" .. flags .. width .. "s", (v & 255) == 0 and "" or schar(v & 255))
      elseif conv == "s" then
        out[#out + 1] = sformat(spec .. "s", cstr(nextarg()))
      elseif conv == "f" or conv == "F" or conv == "e" or conv == "E" or conv == "g" or conv == "G" or conv == "a" or conv == "A" then
        local v = nextarg()
        if type(v) ~= "number" then error("実数のはずの引数が数ではありません") end
        out[#out + 1] = sformat(spec .. (conv == "F" and "f" or conv), v)
      elseif conv == "p" then
        local v = topt(nextarg())
        local id = 0
        if type(v) == "table" and v.p then
          if not ptr_ids[v.a] then ptr_next = ptr_next + 1; ptr_ids[v.a] = ptr_next end
          id = 0x55550000 + ptr_ids[v.a] * 0x1000 + (tonumber(v.i) or 0) * (v.es or 1)
        end
        out[#out + 1] = sformat("0x%x", id)
      else error("printf の変換 %" .. conv .. " には対応していません") end
      i = e
    end
  end
  return table.concat(out)
end

local function emit(s) S.out[#S.out + 1] = s end

def("printf", TINT, function(av) local s = c_format(cstr(av[1]), av, 2); emit(s); return #s end)
def("puts", TINT, function(av) emit(cstr(av[1]) .. "\n"); return 0 end)
def("putchar", TINT, function(av) emit(schar(toint(av[1]) & 255)); return av[1] end)
def("fprintf", TINT, function(av)
  local s = c_format(cstr(av[2]), av, 3)
  if av[1] ~= 2 then emit(s) end
  return #s
end)
def("fputs", TINT, function(av) if av[2] ~= 2 then emit(cstr(av[1])) end return 0 end)
def("fputc", TINT, function(av) if av[2] ~= 2 then emit(schar(toint(av[1]) & 255)) end return av[1] end)
def("fflush", TINT, function() return 0 end)
def("sprintf", TINT, function(av) local s = c_format(cstr(av[2]), av, 3); write_cstr(av[1], s); return #s end)
def("snprintf", TINT, function(av)
  local s = c_format(cstr(av[3]), av, 4)
  write_cstr(av[1], s, toint(av[2]))
  return #s
end)

-- 入力 (環境の input オプション)
local function inp_skipws()
  local s, p = S.inp, S.ip
  while p <= #s and s:sub(p, p):match("%s") do p = p + 1 end
  S.ip = p
end
local function do_scanf(fmt, av, first)
  local ai, cnt, i, n = first, 0, 1, #fmt
  while i <= n do
    local c = fmt:sub(i, i)
    if c == "%" then
      local star, w, len, conv = fmt:match("^%%(%*?)(%d*)([hlLzj]*)(.)", i)
      if not conv then break end
      i = i + 1 + #star + #w + #len + 1
      if conv == "%" then
        inp_skipws()
        if S.inp:sub(S.ip, S.ip) == "%" then S.ip = S.ip + 1 else break end
      elseif conv == "c" then
        local ch = S.inp:sub(S.ip, S.ip)
        if ch == "" then if cnt == 0 then return -1 end break end
        S.ip = S.ip + 1
        if star == "" then local dst = topt(av[ai]); ai = ai + 1; dst.a[dst.i] = sbyte(ch); cnt = cnt + 1 end
      else
        inp_skipws()
        local s, p, m = S.inp, S.ip
        if conv == "d" or conv == "i" or conv == "u" then m = s:match("^[+-]?%d+", p)
        elseif conv == "x" or conv == "X" then m = s:match("^[+-]?0?[xX]?%x+", p)
        elseif conv == "f" or conv == "e" or conv == "g" or conv == "E" then
          m = s:match("^[+-]?%d*%.?%d*[eE][+-]?%d+", p) or s:match("^[+-]?%d*%.%d+", p) or s:match("^[+-]?%d+%.?", p)
        elseif conv == "s" then m = s:match("^%S+", p)
        else error("scanf の変換 %" .. conv .. " には対応していません") end
        if not m then
          if p > #s and cnt == 0 then return -1 end
          break
        end
        S.ip = p + #m
        if star == "" then
          local dst = topt(av[ai]); ai = ai + 1
          if type(dst) ~= "table" or not dst.p then error("scanf の引数がポインタではありません (& を付け忘れていませんか)") end
          if conv == "d" or conv == "i" or conv == "u" then dst.a[dst.i] = toint(tonumber(m))
          elseif conv == "x" or conv == "X" then dst.a[dst.i] = tonumber(m) or tonumber(m, 16)
          elseif conv == "s" then write_cstr(dst, m)
          else dst.a[dst.i] = tonumber(m) + 0.0 end
          cnt = cnt + 1
        end
      end
    elseif c:match("%s") then inp_skipws(); i = i + 1
    else
      if S.inp:sub(S.ip, S.ip) == c then S.ip = S.ip + 1; i = i + 1 else break end
    end
  end
  return cnt
end
def("scanf", TINT, function(av) return do_scanf(cstr(av[1]), av, 2) end)
def("sscanf", TINT, function(av)
  local si, sp = S.inp, S.ip
  S.inp, S.ip = cstr(av[1]), 1
  local ok, r = pcall(do_scanf, cstr(av[2]), av, 3)
  S.inp, S.ip = si, sp
  if not ok then error(r, 0) end
  return r
end)
def("getchar", TINT, function()
  local ch = S.inp:sub(S.ip, S.ip)
  if ch == "" then return -1 end
  S.ip = S.ip + 1
  return sbyte(ch)
end)
def("fgets", ptrto(TCHAR), function(av)
  if S.ip > #S.inp then return 0 end
  local e = S.inp:find("\n", S.ip, true)
  local line = S.inp:sub(S.ip, e or #S.inp)
  S.ip = (e or #S.inp) + 1
  write_cstr(av[1], line, toint(av[2]))
  return topt(av[1])
end)

-- C++ (Cplpl) の変換器が使う補助 (名前が __ で始まる)
local function cfmt(v)
  local s
  if mtype(v) == "integer" then s = tostring(v)
  elseif type(v) == "number" then
    local pr = S.cprec or 6
    if S.cfixed == 1 then s = sformat("%." .. pr .. "f", v)
    elseif S.cfixed == 2 then s = sformat("%." .. pr .. "e", v)
    else s = sformat("%." .. pr .. "g", v) end
  else s = "?" end
  if S.cw then local w = S.cw; S.cw = nil; if #s < w then s = string.rep(" ", w - #s) .. s end end
  return s
end
def("__co", TINT, function(av) emit(cfmt(av[1])); return 0 end)
def("__cos", TINT, function(av)
  local s = cstr(av[1])
  if S.cw then local w = S.cw; S.cw = nil; if #s < w then s = string.rep(" ", w - #s) .. s end end
  emit(s); return 0
end)
def("__coc", TINT, function(av) emit(schar(toint(av[1]) & 255)); return 0 end)
def("__cfixed", TINT, function(av) S.cfixed = toint(av[1]); return 0 end)
def("__cprec", TINT, function(av) S.cprec = toint(av[1]); return 0 end)
def("__cw", TINT, function(av) S.cw = toint(av[1]); return 0 end)
def("__tos", ptrto(TCHAR), function(av)
  local v = av[1]
  if mtype(v) == "integer" then return str_obj(tostring(v)) end
  return str_obj(sformat("%f", v))
end)
def("__getline", ptrto(TCHAR), function()
  if S.ip > #S.inp then return str_obj("") end
  local e = S.inp:find("\n", S.ip, true)
  local line = S.inp:sub(S.ip, (e or (#S.inp + 1)) - 1)
  S.ip = (e or #S.inp) + 1
  return str_obj((line:gsub("\r$", "")))
end)
def("__getword", ptrto(TCHAR), function()
  inp_skipws()
  local m = S.inp:match("^%S+", S.ip)
  if not m then return str_obj("") end
  S.ip = S.ip + #m
  return str_obj(m)
end)
-- 終了・メモリ
def("exit", TVOID, function(av) error({ exit = toint(av[1]) }, 0) end)
def("abort", TVOID, function() error("abort() が呼ばれました", 0) end)
def("assert", TVOID, function(av) if av[1] == 0 then error("assert に失敗しました") end return 0 end)
local function alloc(es)
  local a = setmetatable({}, ZMT)
  return { p = true, a = a, i = 0, es = es }
end
def("malloc", ptrto(TVOID), function() return alloc() end)
def("calloc", ptrto(TVOID), function() return alloc() end)
def("realloc", ptrto(TVOID), function(av) local p = topt(av[1]); if p == 0 then return alloc() end return p end)
def("free", TVOID, function() return 0 end)
def("memset", ptrto(TVOID), function(av)
  local p = topt(av[1])
  local es = p.es or 4
  local cnt = toint(av[3]) // es
  local v = toint(av[2])
  if v ~= 0 and es > 1 then v = v & 255 end
  for j = 0, cnt - 1 do
    local old = p.a[p.i + j]
    if old ~= nil or true then p.a[p.i + j] = (mtype(old) == "float") and (v + 0.0) or v end
  end
  return p
end)
local function memcopy(av)
  local d, s = topt(av[1]), topt(av[2])
  local es = s.es or d.es or 4
  local cnt = toint(av[3]) // es
  local tmp = {}
  for j = 0, cnt - 1 do tmp[j] = copy_val(s.a[s.i + j]) end
  for j = 0, cnt - 1 do d.a[d.i + j] = tmp[j] end
  return d
end
def("memcpy", ptrto(TVOID), memcopy)
def("memmove", ptrto(TVOID), memcopy)

-- 文字列
def("strlen", TLONG, function(av) return #cstr(av[1]) end)
def("strcpy", ptrto(TCHAR), function(av) write_cstr(av[1], cstr(av[2])); return topt(av[1]) end)
def("strncpy", ptrto(TCHAR), function(av)
  local s, n = cstr(av[2]), toint(av[3])
  local d = topt(av[1])
  for j = 1, n do d.a[d.i + j - 1] = (j <= #s) and sbyte(s, j) or 0 end
  return d
end)
def("strcat", ptrto(TCHAR), function(av)
  local d = topt(av[1])
  local cur = cstr(d)
  write_cstr({ p = true, a = d.a, i = d.i + #cur }, cstr(av[2]))
  return d
end)
def("strncat", ptrto(TCHAR), function(av)
  local d = topt(av[1])
  local cur = cstr(d)
  write_cstr({ p = true, a = d.a, i = d.i + #cur }, cstr(av[2]):sub(1, toint(av[3])))
  return d
end)
local function strcmp3(a, b) if a == b then return 0 end return (a < b) and -1 or 1 end
def("strcmp", TINT, function(av) return strcmp3(cstr(av[1]), cstr(av[2])) end)
def("strncmp", TINT, function(av) local n = toint(av[3]); return strcmp3(cstr(av[1]):sub(1, n), cstr(av[2]):sub(1, n)) end)
def("strchr", ptrto(TCHAR), function(av)
  local s, c = cstr(av[1]), toint(av[2]) & 255
  local p = topt(av[1])
  if c == 0 then return { p = true, a = p.a, i = p.i + #s, es = 1 } end
  local j = s:find(schar(c), 1, true)
  if not j then return 0 end
  return { p = true, a = p.a, i = p.i + j - 1, es = 1 }
end)
def("strrchr", ptrto(TCHAR), function(av)
  local s, c = cstr(av[1]), schar(toint(av[2]) & 255)
  local p, last = topt(av[1]), nil
  for j = 1, #s do if s:sub(j, j) == c then last = j end end
  if not last then return 0 end
  return { p = true, a = p.a, i = p.i + last - 1, es = 1 }
end)
def("strstr", ptrto(TCHAR), function(av)
  local j = cstr(av[1]):find(cstr(av[2]), 1, true)
  if not j then return 0 end
  local p = topt(av[1])
  return { p = true, a = p.a, i = p.i + j - 1, es = 1 }
end)
def("atoi", TINT, function(av) local m = cstr(av[1]):match("^%s*([+-]?%d+)"); return m and toint(tonumber(m)) or 0 end)
def("atol", TLONG, function(av) local m = cstr(av[1]):match("^%s*([+-]?%d+)"); return m and toint(tonumber(m)) or 0 end)
def("atof", TDBL, function(av) local m = cstr(av[1]):match("^%s*([+-]?%d*%.?%d*[eE]?[+-]?%d*)"); return (tonumber(m) or 0) + 0.0 end)

-- 文字の分類
local function cls(name, pat) def(name, TINT, function(av) local c = toint(av[1]); if c < 0 or c > 255 then return 0 end return schar(c):match(pat) and 1 or 0 end) end
cls("isdigit", "%d"); cls("isalpha", "%a"); cls("isalnum", "%w"); cls("isspace", "%s"); cls("isupper", "%u"); cls("islower", "%l")
cls("ispunct", "%p"); cls("isxdigit", "%x")
def("toupper", TINT, function(av) local c = toint(av[1]); if c >= 97 and c <= 122 then return c - 32 end return c end)
def("tolower", TINT, function(av) local c = toint(av[1]); if c >= 65 and c <= 90 then return c + 32 end return c end)

-- 数学
local function m1(name, f) def(name, TDBL, function(av) return f(av[1] + 0.0) + 0.0 end) end
m1("sqrt", math.sqrt); m1("sin", math.sin); m1("cos", math.cos); m1("tan", math.tan)
m1("asin", math.asin); m1("acos", math.acos); m1("atan", math.atan); m1("exp", math.exp)
m1("log", math.log); m1("log10", function(x) return math.log(x, 10) end); m1("log2", function(x) return math.log(x, 2) end)
m1("fabs", math.abs); m1("floor", function(x) return floor(x) end); m1("ceil", function(x) return ceil(x) end)
m1("trunc", function(x) return (x >= 0) and floor(x) or ceil(x) end)
m1("round", function(x) return (x >= 0) and floor(x + 0.5) or ceil(x - 0.5) end)
m1("sinh", function(x) return (math.exp(x) - math.exp(-x)) / 2 end)
m1("cosh", function(x) return (math.exp(x) + math.exp(-x)) / 2 end)
m1("tanh", function(x) local a, b = math.exp(x), math.exp(-x); return (a - b) / (a + b) end)
m1("cbrt", function(x) if x < 0 then return -((-x) ^ (1 / 3)) end return x ^ (1 / 3) end)
def("pow", TDBL, function(av) return (av[1] + 0.0) ^ (av[2] + 0.0) end)
def("atan2", TDBL, function(av) return math.atan(av[1] + 0.0, av[2] + 0.0) end)
def("fmod", TDBL, function(av) return math.fmod(av[1] + 0.0, av[2] + 0.0) end)
def("hypot", TDBL, function(av) return math.sqrt(av[1] * av[1] + av[2] * av[2]) + 0.0 end)
def("fmin", TDBL, function(av) return math.min(av[1], av[2]) + 0.0 end)
def("fmax", TDBL, function(av) return math.max(av[1], av[2]) + 0.0 end)
def("abs", TINT, function(av) return math.abs(toint(av[1])) end)
def("labs", TLONG, function(av) return math.abs(toint(av[1])) end)
def("llabs", TLONG, function(av) return math.abs(toint(av[1])) end)
def("isnan", TINT, function(av) return (av[1] ~= av[1]) and 1 or 0 end)
def("isinf", TINT, function(av) return (av[1] == math.huge or av[1] == -math.huge) and 1 or 0 end)

-- 乱数・時刻・並べ替え
def("srand", TVOID, function(av) S.rnd = toint(av[1]) & 0x7fffffff; return 0 end)
def("rand", TINT, function()
  S.rnd = (S.rnd * 1103515245 + 12345) & 0x7fffffff
  return S.rnd
end)
def("time", TLONG, function() return os.time() end)
def("clock", TLONG, function() return floor(os.clock() * 1000000) end)

local function msort(list, cmp)
  local n = #list
  if n < 2 then return list end
  local mid = n // 2
  local l, r = {}, {}
  for j = 1, mid do l[#l + 1] = list[j] end
  for j = mid + 1, n do r[#r + 1] = list[j] end
  l, r = msort(l, cmp), msort(r, cmp)
  local out, i, j = {}, 1, 1
  while i <= #l and j <= #r do
    if cmp(r[j], l[i]) < 0 then out[#out + 1] = r[j]; j = j + 1 else out[#out + 1] = l[i]; i = i + 1 end
  end
  while i <= #l do out[#out + 1] = l[i]; i = i + 1 end
  while j <= #r do out[#out + 1] = r[j]; j = j + 1 end
  return out
end
def("qsort", TVOID, function(av)
  local p = topt(av[1])
  local n, es, fv = toint(av[2]), p.es or 4, av[4]
  local items = {}
  for j = 0, n - 1 do items[#items + 1] = p.a[p.i + j] end
  local sd = p.sd
  local function cmp(x, y)
    return toint(callval(fv, { { p = true, a = { [0] = x }, i = 0, es = es, sd = sd }, { p = true, a = { [0] = y }, i = 0, es = es, sd = sd } }))
  end
  items = msort(items, cmp)
  for j = 0, n - 1 do p.a[p.i + j] = items[j + 1] end
  return 0
end)
def("bsearch", ptrto(TVOID), function(av)
  local key, p = topt(av[1]), topt(av[2])
  local n, fv = toint(av[3]), av[5]
  local lo, hi = 0, n - 1
  while lo <= hi do
    local mid = (lo + hi) // 2
    local c = toint(callval(fv, { key, { p = true, a = p.a, i = p.i + mid, es = p.es } }))
    if c == 0 then return { p = true, a = p.a, i = p.i + mid, es = p.es } end
    if c < 0 then hi = mid - 1 else lo = mid + 1 end
  end
  return 0
end)

----------------------------------------------------------------------
-- 実行と表示
----------------------------------------------------------------------
local function new_state(o)
  S = { funcs = {}, gvars = {}, typedefs = {}, structs = {}, consts = {}, out = {}, inp = tostring(o.input or ""), ip = 1,
    depth = 0, steps = 0, maxsteps = tonumber(o.maxsteps) or 30000000, rnd = 1 }
  local c = S.consts
  c.NULL = 0; c.EOF = -1; c.RAND_MAX = 2147483647; c.EXIT_SUCCESS = 0; c.EXIT_FAILURE = 1
  c["true"] = 1; c["false"] = 0
  c.INT_MAX = 2147483647; c.INT_MIN = -2147483648; c.UINT_MAX = 4294967295
  c.LONG_MAX = math.maxinteger; c.LONG_MIN = math.mininteger; c.LLONG_MAX = math.maxinteger; c.LLONG_MIN = math.mininteger
  c.SHRT_MAX = 32767; c.SHRT_MIN = -32768; c.CHAR_BIT = 8; c.CHAR_MAX = 127; c.CHAR_MIN = -128; c.UCHAR_MAX = 255
  c.M_PI = math.pi; c.M_E = math.exp(1); c.M_PI_2 = math.pi / 2; c.M_PI_4 = math.pi / 4; c.M_SQRT2 = math.sqrt(2)
  c.M_LN2 = math.log(2); c.M_LN10 = math.log(10); c.M_LOG2E = 1 / math.log(2)
  c.DBL_MAX = 1.7976931348623157e308; c.DBL_MIN = 2.2250738585072014e-308; c.DBL_EPSILON = 2.220446049250313e-16
  c.FLT_MAX = 3.4028234663852886e38; c.FLT_EPSILON = 1.1920928955078125e-07
  c.INFINITY = math.huge; c.HUGE_VAL = math.huge; c.NAN = 0.0 / 0.0
  c.stdin = 0; c.stdout = 1; c.stderr = 2; c.CLOCKS_PER_SEC = 1000000; c.BUFSIZ = 8192
  local td = S.typedefs
  td.size_t = mkint(64, true); td.ssize_t = TLONG; td.time_t = TLONG; td.clock_t = TLONG; td.FILE = TVOID
  td.bool = mkint(1); td._Bool = mkint(1)
  td.int8_t = mkint(8); td.int16_t = mkint(16); td.int32_t = mkint(32); td.int64_t = TLONG
  td.uint8_t = mkint(8, true); td.uint16_t = mkint(16, true); td.uint32_t = mkint(32, true); td.uint64_t = mkint(64, true)
  td.intptr_t = TLONG; td.ptrdiff_t = TLONG
end

local function expand_tabs(ln)
  if not ln:find("\t", 1, true) then return ln end
  local out, col = {}, 0
  for ch in ln:gmatch("[%z\1-\127\194-\244][\128-\191]*") do
    if ch == "\t" then
      local k = 8 - col % 8
      out[#out + 1] = string.rep(" ", k); col = col + k
    else out[#out + 1] = ch; col = col + 1 end
  end
  return table.concat(out)
end

local CESC = { ["<"] = "\\textless{}", [">"] = "\\textgreater{}", ["|"] = "\\textbar{}", ['"'] = "\\textquotedbl{}" }
local function disp(ln)
  ln = expand_tabs(ln)
  if ln == "" then return "\\ " end
  local s = esc_text(ln):gsub("[<>|\"]", CESC):gsub(" ", "\\ ")
  return "\\texttt{" .. s .. "}"
end

local function run_c(lines, o)
  o = o or {}
  new_state(o)
  local src = table.concat(lines, "\n")
  local errmsg
  if o.cpp then                                    -- C++ (Cplpl): 変換器は、使うときだけ読み込む
    do                                              -- TeX の演算子 (\oplus \land ...) を、変換の前に C の記号へ (文字列の外のみ)
      local map = { oplus = "^", veebar = "^", land = "&&", lor = "||", wedge = "&", vee = "|", neg = "!", lnot = "!", bmod = "%", mod = "%", ll = "<<", gg = ">>", le = "<=", leq = "<=", ge = ">=", geq = ">=", ne = "!=", neq = "!=", cdot = "*", times = "*" }
      local out, inq = {}, false
      for seg in (src .. "\""):gmatch("(.-)\"") do
        if not inq then seg = seg:gsub("\\(%a+)(=?)", function(c, eq) if not map[c] then return nil end if eq == "=" and map[c]:find("^[%^&|%%<>*]+$") and map[c] ~= "&&" and map[c] ~= "||" then return " " .. map[c] .. "= " end return " " .. map[c] .. " " .. eq end) end
        out[#out + 1] = seg; inq = not inq
      end
      src = table.concat(out, "\"")
    end
    local okc, res = pcall(P.cpp_translate, src)
    if okc then src = res else
      warn("C++: " .. tostring(res))
      src = "int main(void) { return 0; }"
      errmsg = "変換エラー: " .. tostring(res)
    end
  end
  local ok, e = pcall(function()
    local macros = {}
    local toks = scan(src, macros, true)
    toks = expand_macros(toks, macros)
    toks[#toks + 1] = { t = "eof", v = "<終わり>", l = (toks[#toks] and toks[#toks].l or 1) }
    TK, TP = toks, 1
    parse_toplevel()
  end)
  if not ok then
    errmsg = "コンパイルエラー: " .. tostring(e)
  else
    local main = S.funcs.main
    if not main or not main.body then errmsg = "main 関数がありません"
    else
      local ok2, e2 = pcall(function()
        local args = {}
        if #main.params >= 1 then args[1] = 1 end
        if #main.params >= 2 then args[2] = { p = true, a = { [0] = str_obj("prog") }, i = 0, es = 8 } end
        call_fn(main, args)
      end)
      if not ok2 then
        if type(e2) == "table" and e2.exit then
        else errmsg = "実行エラー: " .. tostring(e2) end
      end
    end
  end
  if errmsg then warn("C: " .. errmsg) end
  local text = table.concat(S.out)
  local olines = {}
  for ln in (text .. "\n"):gmatch("([^\n]*)\n") do olines[#olines + 1] = ln end
  if text == "" or text:sub(-1) == "\n" then olines[#olines] = nil end
  if errmsg then olines[#olines + 1] = "[" .. errmsg .. "]" end
  P.c_last_output = text
  local show = o.show or "both"
  local parts = {}
  if show == "code" or show == "both" then
    local code = {}
    for _, ln in ipairs(lines) do code[#code + 1] = disp(ln) end
    parts[#parts + 1] = "\\begin{tlcode}" .. table.concat(code, "\\par ") .. "\\end{tlcode}"
  end
  if show == "out" or show == "both" then
    local body = {}
    for _, ln in ipairs(olines) do body[#body + 1] = disp(ln) end
    if #body > 0 then parts[#parts + 1] = "\\begin{tlout}" .. table.concat(body, "\\par ") .. "\\end{tlout}" end
  end
  return table.concat(parts, " ")
end

return run_c
