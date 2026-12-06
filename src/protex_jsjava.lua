-- ProTeX の JavaScript / Java (サブセット) インタプリタ: \begin{javascript} (別名 js) と \begin{java}。
-- 式の書き方は TeX: 累乗は ^ (XOR ではない)、割り算は \frac か /、\sqrt{x}、\cdot \times、\pi、\le \ge \ne、論理積 \land (\wedge)、
-- 論理和 \lor (\vee)、排他的論理和 \oplus、否定 \neg (\lnot)、シフト \ll \gg、剰余 \bmod、絶対値 |x|、階乗 n!。
-- Java・JavaScript の記号が TeX と重なるときは、TeX の意味を優先する (^ は累乗、! は階乗、| は絶対値、% の代わりに \bmod)。
-- 使うときだけ読み込まれる (protex.sty の中に文字列として入っている)。
local P, esc_text, warn = ...
local M = {}
local S
local mtype, sformat, floor, sbyte, schar = math.type, string.format, math.floor, string.byte, string.char

local NULL = setmetatable({}, { __tostring = function() return "null" end })
local UNDEF = setmetatable({}, { __tostring = function() return "undefined" end })
local Char = {}
local function mkchar(c) return setmetatable({ ch = c }, Char) end
local function ischar(v) return getmetatable(v) == Char end
local function throw(msg, line) error({ jserr = true, msg = msg, line = line }, 0) end
local function perr(msg, line) error(string.format("%d 行目: %s", line or 0, msg), 0) end

----------------------------------------------------------------------
-- 字句
----------------------------------------------------------------------
local OPS3 = { ["==="] = 1, ["!=="] = 1, [">>>"] = 1, ["<<="] = 1, [">>="] = 1, ["..."] = 1, ["**="] = 1 }
local OPS2 = { ["=="] = 1, ["!="] = 1, ["<="] = 1, [">="] = 1, ["&&"] = 1, ["||"] = 1, ["++"] = 1, ["--"] = 1, ["+="] = 1, ["-="] = 1, ["*="] = 1,
  ["/="] = 1, ["%="] = 1, ["&="] = 1, ["^="] = 1, ["<<"] = 1, [">>"] = 1, ["=>"] = 1, ["->"] = 1, ["?."] = 1, ["??"] = 1, ["**"] = 1, ["::"] = 1 }
-- TeX の命令 → 演算子・記号
local CMD_OP = {
  cdot = "*", times = "*", div = "/", le = "<=", leq = "<=", ge = ">=", geq = ">=", ne = "!=", neq = "!=",
  land = "and", wedge = "and", lor = "or", vee = "or", oplus = "xor", veebar = "xor", ll = "<<", gg = ">>", ggg = ">>>",
  bmod = "%", mod = "%", ["to"] = "->", rightarrow = "->", Rightarrow = "=>", Longrightarrow = "=>", mapsto = "->", pm = "pm",
  lnot = "neg", neg = "neg", sim = "neg", lbrace = "{", rbrace = "}", lvert = "|", rvert = "|", vert = "|",
}
local SKIPCMD = { left = 1, right = 1, [","] = 1, [";"] = 1, [" "] = 1, [":"] = 1, ["!"] = 1, quad = 1, qquad = 1, displaystyle = 1, mathrm = 0, text = 0 }

local function lex(src, lang)
  local T, i, n, line = {}, 1, #src, 1
  local function add(t, v) T[#T + 1] = { t = t, v = v, l = line } end
  while i <= n do
    local c = src:sub(i, i)
    if c == "\n" then line = line + 1; i = i + 1
    elseif c:match("%s") then i = i + 1
    elseif src:sub(i, i + 1) == "//" then local e = src:find("\n", i, true); i = e or (n + 1)
    elseif src:sub(i, i + 1) == "/*" then
      local e = src:find("*/", i + 2, true) or n
      for _ in src:sub(i, e):gmatch("\n") do line = line + 1 end
      i = e + 2
    elseif c == '"' or (c == "'" and lang == "js") then
      local q, j, buf = c, i + 1, {}
      while j <= n and src:sub(j, j) ~= q do
        local ch = src:sub(j, j)
        if ch == "\\" then
          local nx = src:sub(j + 1, j + 1)
          local m = { n = "\n", t = "\t", r = "\r", ["0"] = "\0", b = "\b" }
          if nx == "u" and src:match("^%x%x%x%x", j + 2) then buf[#buf + 1] = utf8.char(tonumber(src:sub(j + 2, j + 5), 16)); j = j + 6
          else buf[#buf + 1] = m[nx] or nx; j = j + 2 end
        else buf[#buf + 1] = ch; j = j + 1 end
      end
      add("str", table.concat(buf)); i = j + 1
    elseif c == "'" then                                    -- Java の文字 'a'
      local j = i + 1
      local ch = src:sub(j, j)
      if ch == "\\" then local nx = src:sub(j + 1, j + 1); local m = { n = "\n", t = "\t", r = "\r", ["0"] = "\0" }; ch = m[nx] or nx; j = j + 2
      else
        local u = src:match("^[\192-\253][\128-\191]*", j); if u then ch = u; j = j + #u else j = j + 1 end
      end
      add("chr", utf8.codepoint(ch)); i = j + 1
    elseif c == "`" and lang == "js" then                   -- テンプレートリテラル
      local j, parts, buf = i + 1, {}, {}
      while j <= n and src:sub(j, j) ~= "`" do
        local ch = src:sub(j, j)
        if ch == "\\" then local nx = src:sub(j + 1, j + 1); local m = { n = "\n", t = "\t" }; buf[#buf + 1] = m[nx] or nx; j = j + 2
        elseif ch == "$" and src:sub(j + 1, j + 1) == "{" then
          local d, k = 1, j + 2
          while k <= n and d > 0 do local x = src:sub(k, k); if x == "{" then d = d + 1 elseif x == "}" then d = d - 1 end; k = k + 1 end
          if #buf > 0 then parts[#parts + 1] = { s = table.concat(buf) }; buf = {} end
          parts[#parts + 1] = { e = src:sub(j + 2, k - 2) }; j = k
        else buf[#buf + 1] = ch; if ch == "\n" then line = line + 1 end; j = j + 1 end
      end
      if #buf > 0 then parts[#parts + 1] = { s = table.concat(buf) } end
      add("tpl", parts); i = j + 1
    elseif c == "\\" then
      local nx = src:sub(i + 1, i + 1)
      if nx:match("%a") then
        local name = src:match("^%a+", i + 1); i = i + 1 + #name
        if name == "text" or name == "mathrm" or name == "mathit" or name == "mathbf" then
          -- \text{..} \mathrm{..}: 中身を名前として扱う (添字の \mathrm{ad} など)
          if src:sub(i, i) == "{" then local e = src:find("}", i, true); add("id", src:sub(i + 1, (e or n + 1) - 1)); i = (e or n) + 1 end
        elseif SKIPCMD[name] == 1 then
        elseif CMD_OP[name] then
          local o = CMD_OP[name]
          add("op", o)
          if src:sub(i, i) == "=" and src:sub(i + 1, i + 1) ~= "=" and o ~= "{" and o ~= "}" and o ~= "|" and o ~= "neg" then i = i + 1; T[#T].v = o .. "=" end
        else add("cmd", name) end
      elseif nx == "{" then add("op", "{"); i = i + 2
      elseif nx == "}" then add("op", "}"); i = i + 2
      elseif nx == "|" then add("op", "||norm"); i = i + 2
      elseif nx == "%" then add("op", "%"); i = i + 2
      elseif nx == "&" then add("op", "&"); i = i + 2
      elseif nx == "," or nx == ";" or nx == ":" or nx == "!" or nx == " " then i = i + 2
      else i = i + 2 end
    elseif c:match("%d") or (c == "." and src:sub(i + 1, i + 1):match("%d")) then
      local s = src:match("^0[xX]%x+", i)
      if s then add("num", math.tointeger(tonumber(s))); i = i + #s
      else
        s = src:match("^%d*%.?%d*[eE][+-]?%d+", i) or src:match("^%d*%.?%d*", i)
        local v = tonumber(s)
        local suffix = src:sub(i + #s, i + #s)
        if suffix == "L" or suffix == "l" then v = math.tointeger(v) or v; i = i + 1
        elseif suffix == "f" or suffix == "F" or suffix == "d" or suffix == "D" then v = v + 0.0; i = i + 1
        elseif lang == "js" then
          if mtype(v) == "float" and v == floor(v) and not s:find("[%.eE]") then v = math.tointeger(v) or v end
        end
        if not s:find("[%.eE]") and mtype(v) == "float" and suffix ~= "f" and suffix ~= "F" and suffix ~= "d" and suffix ~= "D" then v = math.tointeger(v) or v end
        add("num", v); i = i + #s
      end
    elseif c:match("[%a_$]") then
      local s = src:match("^[%w_$]+", i); i = i + #s
      -- 添字: x_{12} → x_12 (TeX の書き方)
      while src:sub(i, i + 1) == "_{" do
        local e = src:find("}", i + 2, true)
        if not e then break end
        s = s .. "_" .. src:sub(i + 2, e - 1):gsub("[^%w_]", ""); i = e + 1
      end
      add("id", s)
    else
      local o3, o2 = src:sub(i, i + 2), src:sub(i, i + 1)
      if OPS3[o3] then add("op", o3); i = i + 3
      elseif OPS2[o2] then add("op", o2); i = i + 2
      else add("op", c); i = i + 1 end
    end
  end
  add("eof", "<終わり>")
  return T
end

----------------------------------------------------------------------
-- 構文解析
----------------------------------------------------------------------
local TK, TP, LANG
local PRIMS = { int = 1, long = 1, short = 1, byte = 1, double = 1, float = 1, char = 1, boolean = 1, void = 1 }
local MODS = { public = 1, private = 1, protected = 1, static = 1, final = 1, abstract = 1, synchronized = 1, native = 1, transient = 1, volatile = 1, strictfp = 1 }
local function peek(k) return TK[TP + (k or 0)] or TK[#TK] end
local function isop(v, k) local t = peek(k); return t.t == "op" and t.v == v end
local function isid(v, k) local t = peek(k); return t.t == "id" and t.v == v end
local function nxt() local t = TK[TP]; TP = TP + 1; return t end
local function accept(v) if isop(v) then TP = TP + 1; return true end return false end
local function expect(v) if not accept(v) then local t = peek(); perr("`" .. v .. "` が必要です (`" .. tostring(t.v) .. "` の所)", t.l) end end
local function ident() local t = peek(); if t.t ~= "id" then perr("名前が必要です (`" .. tostring(t.v) .. "` の所)", t.l) end TP = TP + 1; return t.v end

local parse_expr, parse_assign, parse_stmt, parse_block, parse_unary

local function node(k, t, ...) local n = { k = k, l = t and t.l or 0, ... }; return n end

-- 型 (Java): 名前 [<..>] ([])*。成功したら { name=, dims=, gen= }
local function try_type()
  local save = TP
  local t = peek()
  if t.t ~= "id" then return nil end
  local name = t.v
  if name == "final" then TP = TP + 1; local r = try_type(); if not r then TP = save end return r end
  TP = TP + 1
  while isop(".") and peek(1).t == "id" do TP = TP + 1; name = peek().v; TP = TP + 1 end   -- java.util.List など
  local gen
  if isop("<") then
    local d, q = 0, TP
    while TK[q] do
      local x = TK[q]
      if x.t == "op" and x.v == "<" then d = d + 1
      elseif x.t == "op" and x.v == ">" then d = d - 1; if d == 0 then break end
      elseif x.t == "op" and x.v == ">>" then d = d - 2; if d <= 0 then break end
      elseif x.t == "op" and (x.v == ";" or x.v == "(" or x.v == "=" or x.v == "{") then TP = save; return nil end
      q = q + 1
    end
    if not TK[q] then TP = save; return nil end
    gen = true; TP = q + 1
  end
  local dims = 0
  while isop("[") and isop("]", 1) do TP = TP + 2; dims = dims + 1 end
  return { name = name, dims = dims, gen = gen }
end

local function parse_params_java()
  local params = {}
  expect("(")
  if not isop(")") then
    repeat
      while peek().t == "id" and (MODS[peek().v] or peek().v == "final") do TP = TP + 1 end
      local ty = try_type()
      if not ty then perr("引数の型が読めません", peek().l) end
      local vararg = false
      if accept("...") then vararg = true; ty.dims = ty.dims + 1 end
      local name = ident()
      while isop("[") and isop("]", 1) do TP = TP + 2; ty.dims = ty.dims + 1 end
      params[#params + 1] = { name = name, ty = ty, rest = vararg }
    until not accept(",")
  end
  expect(")")
  return params
end
local function parse_params_js()
  local params = {}
  expect("(")
  if not isop(")") then
    repeat
      local p = {}
      if accept("...") then p.rest = true end
      p.name = ident()
      if accept("=") then p.default = parse_assign() end
      params[#params + 1] = p
    until not accept(",")
  end
  expect(")")
  return params
end

local function parse_function_body_or_expr(params, t)
  if isop("{") then
    local body = parse_block()
    return node("func", t, params, body)
  end
  local e = parse_assign()
  return node("func", t, params, { k = "block", l = t.l, { k = "return", l = t.l, e } })
end

local function is_arrow_after_paren()
  -- 現在 ( の位置。対応する ) の次が矢印か
  local d, q = 0, TP
  while TK[q] do
    local x = TK[q]
    if x.t == "op" then
      if x.v == "(" then d = d + 1 elseif x.v == ")" then d = d - 1; if d == 0 then break end end
    elseif x.t == "eof" then return false end
    q = q + 1
  end
  local a = TK[q + 1]
  return a and a.t == "op" and (a.v == "=>" or a.v == "->")
end

local function parse_lambda_params()
  local params = {}
  expect("(")
  if not isop(")") then
    repeat
      if LANG == "java" then
        local save = TP
        local ty = try_type()
        if ty and peek().t == "id" then params[#params + 1] = { name = ident(), ty = ty } else TP = save; params[#params + 1] = { name = ident() } end
      else
        local p = {}
        if accept("...") then p.rest = true end
        p.name = ident(); params[#params + 1] = p
      end
    until not accept(",")
  end
  expect(")")
  return params
end

local function group_brace()                      -- { 式 } (TeX の波括弧の組)
  expect("{")
  local e = parse_expr()
  expect("}")
  return e
end

local FUNCS = { sin = 1, cos = 1, tan = 1, arcsin = 1, arccos = 1, arctan = 1, sinh = 1, cosh = 1, tanh = 1, exp = 1, ln = 1, lg = 1, log = 1,
  max = 1, min = 1, gcd = 1, floor = 1, ceil = 1, sec = 1, csc = 1, cot = 1, det = 1, deg = 1, arg = 1, Pr = 1 }
local CONSTS = { pi = math.pi, infty = math.huge }

local function parse_primary()
  local t = peek()
  if t.t == "num" then TP = TP + 1; return node("num", t, t.v)
  elseif t.t == "str" then TP = TP + 1; return node("str", t, t.v)
  elseif t.t == "chr" then TP = TP + 1; return node("chr", t, t.v)
  elseif t.t == "tpl" then
    TP = TP + 1
    local parts = {}
    for _, p in ipairs(t.v) do
      if p.s then parts[#parts + 1] = { s = p.s } else
        local saveTK, saveTP = TK, TP
        TK, TP = lex(p.e, LANG), 1
        local e = parse_expr()
        TK, TP = saveTK, saveTP
        parts[#parts + 1] = { e = e }
      end
    end
    return node("tpl", t, parts)
  elseif t.t == "cmd" then
    TP = TP + 1
    local name = t.v
    if name == "frac" or name == "dfrac" or name == "tfrac" then
      local a = group_brace(); local b = group_brace()
      return node("bin", t, "/", a, b)
    elseif name == "sqrt" then
      local idx
      if accept("[") then idx = parse_expr(); expect("]") end
      local a = group_brace()
      if idx then return node("bin", t, "root", a, idx) end
      return node("call", t, node("id", t, "__sqrt"), { a })
    elseif name == "lfloor" or name == "lceil" then
      local e = parse_expr()
      TP = TP + 1                                             -- \rfloor / \rceil
      return node("call", t, node("id", t, name == "lfloor" and "__floor" or "__ceil"), { e })
    elseif name == "rfloor" or name == "rceil" then perr("`\\" .. name .. "` の相手がありません", t.l)
    elseif CONSTS[name] then return node("num", t, CONSTS[name])
    elseif FUNCS[name] then
      local base
      if isop("_") then TP = TP + 1; base = isop("{") and group_brace() or parse_primary() end
      local args
      if isop("(") then
        TP = TP + 1; args = {}
        if not isop(")") then repeat args[#args + 1] = parse_assign() until not accept(",") end
        expect(")")
      elseif isop("{") then args = { group_brace() }
      else args = { parse_unary() } end
      if base then return node("call", t, node("id", t, "__logb"), { base, args[1] }) end
      return node("call", t, node("id", t, "__" .. name), args)
    end
    perr("対応していない TeX の命令です: \\" .. name, t.l)
  elseif t.t == "id" then
    TP = TP + 1
    local v = t.v
    if LANG == "java" and v == "new" then
      local ty = try_type_new()
      return ty
    end
    if LANG == "js" and v == "new" then
      local target = parse_postfix_noargs()
      local args = {}
      if accept("(") then if not isop(")") then repeat args[#args + 1] = parse_assign() until not accept(",") end expect(")") end
      return node("new", t, target, args)
    end
    if v == "function" and LANG == "js" then
      local name; if peek().t == "id" then name = ident() end
      local params = parse_params_js()
      local f = parse_function_body_or_expr(params, t); f.name = name; return f
    end
    if LANG == "java" and (v == "java" or v == "javax") and isop(".") then
      while isop(".") and peek(1).t == "id" and peek(1).v:match("^%l") do TP = TP + 2 end
      if isop(".") then TP = TP + 1; return node("id", t, ident()) end
    end
    if v == "true" then return node("lit", t, true) elseif v == "false" then return node("lit", t, false)
    elseif v == "null" then return node("lit", t, NULL)
    elseif v == "undefined" and LANG == "js" then return node("lit", t, UNDEF)
    elseif v == "this" then return node("this", t)
    elseif v == "super" then return node("super", t) end
    -- 矢印関数: x => ..., x -> ...
    if (isop("=>") or isop("->")) then
      TP = TP + 1
      return parse_function_body_or_expr({ { name = v } }, t)
    end
    return node("id", t, v)
  elseif t.t == "op" then
    if t.v == "(" then
      if is_arrow_after_paren() then
        local params = parse_lambda_params()
        TP = TP + 1                                            -- 矢印
        return parse_function_body_or_expr(params, t)
      end
      TP = TP + 1
      local e = parse_expr()
      expect(")")
      return e
    elseif t.v == "[" and LANG == "js" then
      TP = TP + 1
      local items = {}
      if not isop("]") then repeat if isop("]") then break end; if accept("...") then items[#items + 1] = node("spread", t, parse_assign()) else items[#items + 1] = parse_assign() end until not accept(",") end
      expect("]")
      return node("array", t, items)
    elseif t.v == "{" and LANG == "js" then
      TP = TP + 1
      local props = {}
      while not isop("}") do
        local kt = nxt()
        local key
        if kt.t == "id" or kt.t == "str" then key = kt.v elseif kt.t == "num" then key = tostring(kt.v)
        elseif kt.t == "op" and kt.v == "..." then props[#props + 1] = { spread = parse_assign() }; goto cont
        else perr("オブジェクトのキーが読めません", kt.l) end
        if accept(":") then props[#props + 1] = { key = key, val = parse_assign() }
        elseif isop("(") then
          local params = parse_params_js(); local f = parse_function_body_or_expr(params, kt); f.name = key
          props[#props + 1] = { key = key, val = f }
        else props[#props + 1] = { key = key, val = node("id", kt, key) } end
        ::cont::
        if not accept(",") then break end
      end
      expect("}")
      return node("object", t, props)
    elseif t.v == "|" or t.v == "||norm" then
      TP = TP + 1
      local e = parse_expr()
      if not (accept("|") or accept("||norm")) then perr("絶対値の | が閉じていません", t.l) end
      return node("call", t, node("id", t, "__abs"), { e })
    elseif t.v == "!" then perr("論理否定は ! ではなく \\neg x (または \\lnot x) で書いてください (TeX では ! は階乗です)", t.l)
    elseif t.v == "~" then perr("ビットの否定は ~ ではなく \\neg x で書いてください", t.l)
    elseif t.v == "||" then perr("|| は使えません (TeX では | は絶対値の記号です)。論理和は \\lor (\\vee) で書いてください", t.l)
    elseif t.v == "**" then perr("累乗は ** ではなく ^ で書いてください (例: x^{2})", t.l)
    end
  end
  perr("式が必要です (`" .. tostring(t.v) .. "` の所)", t.l)
end

-- Java の new
function try_type_new()
  local t = peek(-1)
  local name = ident()
  local gen
  if isop("<") then local d = 0; repeat local x = nxt(); if x.v == "<" then d = d + 1 elseif x.v == ">" then d = d - 1 elseif x.v == ">>" then d = d - 2 end until d <= 0 or x.t == "eof"; gen = true end
  if isop("[") then
    local dimsx = {}
    local nd = 0
    while isop("[") do
      TP = TP + 1
      if isop("]") then TP = TP + 1; nd = nd + 1 else dimsx[#dimsx + 1] = parse_expr(); expect("]"); nd = nd + 1 end
    end
    if isop("{") then                                          -- new int[]{1, 2, 3}
      TP = TP + 1
      local items = {}
      if not isop("}") then repeat if isop("}") then break end; items[#items + 1] = parse_assign() until not accept(",") end
      expect("}")
      return node("array", t, items, name)
    end
    return node("newarray", t, name, dimsx, nd)
  end
  local args = {}
  expect("(")
  if not isop(")") then repeat args[#args + 1] = parse_assign() until not accept(",") end
  expect(")")
  return node("new", t, node("id", t, name), args)
end

function parse_postfix_noargs()
  local t = peek()
  local n = node("id", t, ident())
  while isop(".") do TP = TP + 1; n = node("member", t, n, ident()) end
  return n
end

local function parse_postfix()
  local n = parse_primary()
  while true do
    local t = peek()
    if t.t ~= "op" then break end
    local v = t.v
    if v == "(" then
      TP = TP + 1
      local args = {}
      if not isop(")") then repeat if accept("...") then args[#args + 1] = node("spread", t, parse_assign()) else args[#args + 1] = parse_assign() end until not accept(",") end
      expect(")")
      n = node("call", t, n, args)
    elseif v == "[" then
      TP = TP + 1; local ix = parse_expr(); expect("]"); n = node("index", t, n, ix)
    elseif v == "." or v == "?." then
      TP = TP + 1
      local nt = peek()
      if nt.t == "op" and nt.v == "[" then TP = TP + 1; local ix = parse_expr(); expect("]"); n = node("index", t, n, ix)
      else n = node("member", t, n, ident()); if v == "?." then n.opt = true end end
    elseif v == "::" then TP = TP + 1; n = node("member", t, n, ident())
    elseif v == "++" or v == "--" then TP = TP + 1; n = node("incdec", t, n, v == "++" and 1 or -1, true)
    elseif v == "!" and not (peek(1).t == "op" and peek(1).v == "=") then TP = TP + 1; n = node("fact", t, n)
    else break end
  end
  return n
end

local function parse_power()
  local base = parse_postfix()
  if isop("^") then
    local t = nxt()
    local ex
    if isop("{") then ex = group_brace()
    elseif isop("-") then TP = TP + 1; ex = node("neg", t, parse_power())
    else ex = parse_power() end
    return node("bin", t, "^", base, ex)
  end
  return base
end

parse_unary = function()
  local t = peek()
  if t.t == "op" then
    if t.v == "-" then TP = TP + 1; return node("neg", t, parse_unary())
    elseif t.v == "+" then TP = TP + 1; return parse_unary()
    elseif t.v == "neg" then TP = TP + 1; return node("not", t, parse_unary())
    elseif t.v == "++" or t.v == "--" then TP = TP + 1; return node("incdec", t, parse_unary(), t.v == "++" and 1 or -1, false)
    elseif t.v == "(" and LANG == "java" and peek(1).t == "id" and PRIMS[peek(1).v] and isop(")", 2) then
      TP = TP + 3
      return node("cast", t, peek(-2).v, parse_unary())
    end
  end
  if t.t == "id" and t.v == "typeof" and LANG == "js" then TP = TP + 1; return node("typeof", t, parse_unary()) end
  return parse_power()
end

local PREC = { ["??"] = 1, ["or"] = 2, ["xor"] = 3, ["and"] = 4, ["=="] = 5, ["!="] = 5, ["==="] = 5, ["!=="] = 5,
  ["<"] = 6, [">"] = 6, ["<="] = 6, [">="] = 6, ["<<"] = 7, [">>"] = 7, [">>>"] = 7, ["+"] = 8, ["-"] = 8, ["*"] = 9, ["/"] = 9, ["%"] = 9 }
local function parse_binary(minp)
  local left = parse_unary()
  while true do
    local t = peek()
    local op = t.t == "op" and t.v or nil
    if op == "&&" then op = "and" elseif op == "&" then op = "and" end
    if (t.t == "id" or t.t == "cmd") and left.k == "num" and 9 >= minp and t.v ~= "instanceof" then   -- TeX の省略した掛け算: 3x, 2\pi
      local right = parse_binary(10)
      left = node("bin", t, "*", left, right)
    elseif t.t == "op" and t.v == "(" and left.k == "num" and 9 >= minp then
      local right = parse_binary(10)
      left = node("bin", t, "*", left, right)
    elseif t.t == "id" and t.v == "instanceof" and minp <= 6 then
      TP = TP + 1; local cn = ident(); left = node("instanceof", t, left, cn)
    else
      local p = op and PREC[op]
      if not p or p < minp then break end
      TP = TP + 1
      local right = parse_binary(p + 1)
      left = node("bin", t, op, left, right)
    end
  end
  return left
end

local function parse_ternary()
  local c = parse_binary(1)
  if isop("?") then
    local t = nxt()
    local a = parse_assign(); expect(":"); local b = parse_assign()
    return node("cond", t, c, a, b)
  end
  return c
end

local ASSIGN = { ["="] = 1, ["+="] = "+", ["-="] = "-", ["*="] = "*", ["/="] = "/", ["%="] = "%", ["<<="] = "<<", [">>="] = ">>", ["&="] = "and", ["and="] = "and", ["or="] = "or", ["xor="] = "xor", [">>>="] = ">>>", ["^="] = "^", ["**="] = "^" }
parse_assign = function()
  local left = parse_ternary()
  local t = peek()
  if t.t == "op" and ASSIGN[t.v] then
    TP = TP + 1
    if t.v == "**=" then perr("累乗は ** ではなく ^ で書いてください", t.l) end
    if left.k ~= "id" and left.k ~= "member" and left.k ~= "index" then perr("代入の左辺が変数ではありません", t.l) end
    local right = parse_assign()
    return node("assign", t, left, ASSIGN[t.v], right)
  end
  return left
end
parse_expr = function()
  local e = parse_assign()
  while isop(",") and false do TP = TP + 1 end
  return e
end

-- 文 ------------------------------------------------------------------
local function parse_array_init(ty)
  -- { 1, 2, {3, 4} } (Java の配列の初期化)
  local t = peek()
  expect("{")
  local items = {}
  if not isop("}") then
    repeat
      if isop("}") then break end
      if isop("{") then items[#items + 1] = parse_array_init(ty) else items[#items + 1] = parse_assign() end
    until not accept(",")
  end
  expect("}")
  return node("array", t, items, ty and ty.name)
end

local function parse_declarators(ty, t, kind)
  local decls = {}
  repeat
    local name = ident()
    local mydims = ty and ty.dims or 0
    while isop("[") and isop("]", 1) do TP = TP + 2; mydims = mydims + 1 end
    local init
    if accept("=") then
      if LANG == "java" and isop("{") then init = parse_array_init(ty) else init = parse_assign() end
    end
    decls[#decls + 1] = { name = name, init = init, ty = ty and { name = ty.name, dims = mydims } or nil }
  until not accept(",")
  return node("decl", t, decls, kind)
end

local function parse_class()
  local t = nxt()                                                -- class
  local name = ident()
  local super
  if isid("extends") then TP = TP + 1; super = ident(); if isop("<") then local d = 0; repeat local x = nxt(); if x.v == "<" then d = d + 1 elseif x.v == ">" then d = d - 1 end until d <= 0 end end
  if isid("implements") then while not isop("{") do TP = TP + 1 end end
  if isop("<") then local d = 0; repeat local x = nxt(); if x.v == "<" then d = d + 1 elseif x.v == ">" then d = d - 1 end until d <= 0 end
  expect("{")
  local cls = { k = "class", l = t.l, name = name, super = super, ctors = {}, methods = {}, fields = {} }
  while not isop("}") do
    if accept(";") then goto next end
    local static = false
    while peek().t == "id" and (MODS[peek().v] or (peek().v == "static")) do if peek().v == "static" then static = true end; TP = TP + 1 end
    if LANG == "js" then
      local mt = peek()
      if isid("static") then TP = TP + 1; static = true end
      local key = ident()
      if key == "constructor" and isop("(") then
        local params = parse_params_js(); cls.ctors[#cls.ctors + 1] = { params = params, body = parse_block() }
      elseif isop("(") then
        local params = parse_params_js(); local f = parse_function_body_or_expr(params, mt); f.name = key
        cls.methods[#cls.methods + 1] = { name = key, fn = f, static = static }
      else
        local init; if accept("=") then init = parse_assign() end
        accept(";")
        cls.fields[#cls.fields + 1] = { name = key, init = init, static = static }
      end
    else
      if peek().t == "id" and peek().v == name and isop("(", 1) then
        TP = TP + 1
        local params = parse_params_java()
        while peek().t == "id" and peek().v == "throws" do TP = TP + 2 end
        cls.ctors[#cls.ctors + 1] = { params = params, body = parse_block() }
      else
        local ty = try_type()
        if not ty then perr("クラスのメンバが読めません (`" .. tostring(peek().v) .. "` の所)", peek().l) end
        local mname = ident()
        if isop("(") then
          local params = parse_params_java()
          while peek().t == "id" and peek().v == "throws" do TP = TP + 2 end
          local body
          if isop("{") then body = parse_block() else accept(";") end
          local f = node("func", t, params, body); f.name = mname; f.rty = ty
          cls.methods[#cls.methods + 1] = { name = mname, fn = f, static = static, rty = ty }
        else
          TP = TP - 1
          local d = parse_declarators(ty, t, "field")
          expect(";")
          for _, dd in ipairs(d[1]) do cls.fields[#cls.fields + 1] = { name = dd.name, init = dd.init, static = static, ty = dd.ty } end
        end
      end
    end
    ::next::
  end
  expect("}")
  return cls
end

local STMT_END = { [";"] = 1 }
parse_block = function()
  local t = peek()
  expect("{")
  local list = {}
  while not isop("}") do
    if peek().t == "eof" then perr("{ が閉じていません", t.l) end
    list[#list + 1] = parse_stmt()
  end
  expect("}")
  return { k = "block", l = t.l, table.unpack(list) }
end

local function java_decl_start()
  -- 現在位置から、"型 名前" の宣言が始まるか
  local save = TP
  local ok = false
  while peek().t == "id" and (peek().v == "final") do TP = TP + 1 end
  local t = peek()
  if t.t == "id" and not (t.v == "return" or t.v == "new" or t.v == "throw" or t.v == "else" or t.v == "this" or t.v == "super") then
    local ty = try_type()
    if ty and peek().t == "id" and not (peek().v == "instanceof") then
      local nx = peek(1)
      if nx.t == "op" and (nx.v == "=" or nx.v == ";" or nx.v == "," or nx.v == "[" or nx.v == ":") then ok = true end
    end
  end
  TP = save
  return ok
end

parse_stmt = function()
  local t = peek()
  if t.t == "op" then
    if t.v == "{" then return parse_block() end
    if t.v == ";" then TP = TP + 1; return { k = "block", l = t.l } end
  end
  if t.t == "id" then
    local v = t.v
    if v == "if" then
      TP = TP + 1; expect("(")
      local c = parse_expr(); expect(")")
      local a = parse_stmt(); local b
      if isid("else") then TP = TP + 1; b = parse_stmt() end
      return node("if", t, c, a, b)
    elseif v == "while" then
      TP = TP + 1; expect("("); local c = parse_expr(); expect(")")
      return node("while", t, c, parse_stmt())
    elseif v == "do" then
      TP = TP + 1; local body = parse_stmt()
      if not isid("while") then perr("do の後に while が必要です", t.l) end
      TP = TP + 1; expect("("); local c = parse_expr(); expect(")"); accept(";")
      return node("dowhile", t, c, body)
    elseif v == "for" then
      TP = TP + 1; expect("(")
      -- for-of / for-in (JS), 拡張 for (Java)
      local save = TP
      local kind, var, ty
      if LANG == "js" then
        if (isid("let") or isid("const") or isid("var")) and peek(1).t == "id" and (isid("of", 2) or isid("in", 2)) then
          TP = TP + 1; var = ident(); kind = nxt().v
        elseif peek().t == "id" and (isid("of", 1) or isid("in", 1)) then var = ident(); kind = nxt().v end
      else
        local sv = TP
        while isid("final") do TP = TP + 1 end
        local tt = try_type()
        if tt and peek().t == "id" and isop(":", 1) then ty = tt; var = ident(); kind = "of"; TP = TP + 1 else TP = sv end
      end
      if kind then
        local coll = parse_expr(); expect(")")
        return node("forof", t, var, coll, parse_stmt(), kind, ty)
      end
      TP = save
      local init
      if not isop(";") then
        if LANG == "java" and java_decl_start() then
          while isid("final") do TP = TP + 1 end
          local tt = try_type(); init = parse_declarators(tt, t, "local")
        elseif LANG == "js" and (isid("let") or isid("const") or isid("var")) then
          local kw = nxt().v; init = parse_declarators(nil, t, kw)
        else init = node("expr", t, parse_expr()) end
      end
      expect(";")
      local cond; if not isop(";") then cond = parse_expr() end
      expect(";")
      local upd = {}
      if not isop(")") then repeat upd[#upd + 1] = parse_assign() until not accept(",") end
      expect(")")
      return node("for", t, init, cond, upd, parse_stmt())
    elseif v == "return" then
      TP = TP + 1
      local e; if not isop(";") and not isop("}") then e = parse_expr() end
      accept(";")
      return node("return", t, e)
    elseif v == "break" then TP = TP + 1; if peek().t == "id" and not isop(";") then TP = TP + 1 end; accept(";"); return node("break", t)
    elseif v == "continue" then TP = TP + 1; if peek().t == "id" and not isop(";") then TP = TP + 1 end; accept(";"); return node("continue", t)
    elseif v == "throw" then TP = TP + 1; local e = parse_expr(); accept(";"); return node("throw", t, e)
    elseif v == "try" then
      TP = TP + 1
      local body = parse_block()
      local cvar, cbody, fin
      if isid("catch") then
        TP = TP + 1; expect("(")
        if LANG == "java" then while isid("final") do TP = TP + 1 end; try_type(); while accept("|") do try_type() end end
        if peek().t == "id" then cvar = ident() end
        expect(")"); cbody = parse_block()
      end
      if isid("finally") then TP = TP + 1; fin = parse_block() end
      return node("try", t, body, cvar, cbody, fin)
    elseif v == "switch" then
      TP = TP + 1; expect("("); local d = parse_expr(); expect(")"); expect("{")
      local cases = {}
      while not isop("}") do
        local c = { l = peek().l, body = {} }
        if isid("case") then TP = TP + 1; c.test = parse_expr(); if not (accept(":") or accept("->")) then perr("case の後に : が必要です", t.l) end
        elseif isid("default") then TP = TP + 1; if not (accept(":") or accept("->")) then perr("default の後に : が必要です", t.l) end
        else perr("switch の中は case か default です", peek().l) end
        while not (isid("case") or isid("default") or isop("}")) do c.body[#c.body + 1] = parse_stmt() end
        cases[#cases + 1] = c
      end
      expect("}")
      return node("switch", t, d, cases)
    elseif v == "class" then return parse_class()
    elseif (v == "public" or v == "abstract" or v == "final" or v == "static" or v == "private") and LANG == "java" then
      local sv = TP
      while peek().t == "id" and MODS[peek().v] do TP = TP + 1 end
      if isid("class") then return parse_class() end
      if isid("interface") or isid("enum") then perr("interface / enum には対応していません", t.l) end
      TP = sv; TP = TP + 1
      while peek().t == "id" and MODS[peek().v] do TP = TP + 1 end
      -- static メソッド・フィールドが、クラスの外にある場合 (JavaScript 風の書き方) は、対応しない
    elseif v == "import" or v == "package" then
      while not isop(";") and peek().t ~= "eof" do TP = TP + 1 end
      accept(";"); return { k = "block", l = t.l }
    elseif v == "function" and LANG == "js" and peek(1).t == "id" then
      TP = TP + 1
      local name = ident(); local params = parse_params_js()
      local f = parse_function_body_or_expr(params, t); f.name = name
      return node("fundecl", t, name, f)
    elseif (v == "let" or v == "const" or v == "var") and LANG == "js" and peek(1).t == "id" then
      TP = TP + 1
      local d = parse_declarators(nil, t, v)
      accept(";"); return d
    end
    if LANG == "java" and java_decl_start() then
      while isid("final") do TP = TP + 1 end
      local ty = try_type()
      local d = parse_declarators(ty, t, "local")
      expect(";"); return d
    end
  end
  local e = parse_expr()
  accept(";")
  return node("expr", t, e)
end

local function parse_program()
  local list = {}
  while peek().t ~= "eof" do list[#list + 1] = parse_stmt() end
  return { k = "block", l = 1, table.unpack(list) }
end

----------------------------------------------------------------------
-- 値・表示
----------------------------------------------------------------------
local OUT
local function emit(s) OUT[#OUT + 1] = s end

local function shortest(x)
  for p = 1, 17 do
    local s = sformat("%." .. p .. "g", x)
    if tonumber(s) == x then return s end
  end
  return sformat("%.17g", x)
end
local function fmt_num_js(v)
  if mtype(v) == "integer" then return tostring(v) end
  if v ~= v then return "NaN" end
  if v == math.huge then return "Infinity" elseif v == -math.huge then return "-Infinity" end
  if v == floor(v) and math.abs(v) < 1e21 then return sformat("%d", v) end
  local s = shortest(v)
  local m, e = s:match("^(.-)e([+-]%d+)$")
  if m then
    local ex = tonumber(e)
    if ex >= -7 and ex < 21 then return sformat("%.20f", v):gsub("0+$", ""):gsub("%.$", "") end
    return m .. "e" .. (ex >= 0 and "+" or "-") .. math.abs(ex)
  end
  return s
end
local function fmt_num_java(v)
  if mtype(v) == "integer" then return tostring(v) end
  if v ~= v then return "NaN" end
  if v == math.huge then return "Infinity" elseif v == -math.huge then return "-Infinity" end
  local a = math.abs(v)
  if a == 0 then return (1 / v < 0) and "-0.0" or "0.0" end
  if a >= 1e-3 and a < 1e7 then
    local s = shortest(v)
    if s:find("e") then s = sformat("%.17f", v):gsub("0+$", "") end
    if not s:find("%.") then s = s .. ".0" end
    if s:sub(-1) == "." then s = s .. "0" end
    return s
  end
  local s = sformat("%." .. 16 .. "e", v)
  for p = 0, 16 do local t = sformat("%." .. p .. "e", v); if tonumber(t) == v then s = t; break end end
  local m, e = s:match("^(.-)e([+-]%d+)$")
  if not m:find("%.") then m = m .. ".0" end
  return m .. "E" .. tostring(tonumber(e))
end
local function fmt_num(v) return (LANG == "java") and fmt_num_java(v) or fmt_num_js(v) end

local tostr
local function quote(s) return "'" .. s:gsub("\\", "\\\\"):gsub("'", "\\'"):gsub("\n", "\\n") .. "'" end
local function inspect(v, depth, top)
  local ty = type(v)
  if ty == "string" then return top and v or quote(v) end
  if ty == "table" then
    if v == NULL then return "null" elseif v == UNDEF then return "undefined" end
    if ischar(v) then return utf8.char(v.ch) end
    if v.arr then
      if depth > 3 then return "[Array]" end
      local parts = {}
      for i = 1, v.n do parts[#parts + 1] = inspect(v[i], depth + 1) end
      if #parts == 0 then return "[]" end
      return "[ " .. table.concat(parts, ", ") .. " ]"
    end
    if v.fn then return "[Function" .. (v.name and (": " .. v.name) or " (anonymous)") .. "]" end
    if v.cls and not v.obj then return "[class " .. v.name .. "]" end
    if v.obj then
      if v.cls and v.cls.name ~= "Object" and LANG == "js" then
        local parts = {}
        for _, k in ipairs(v.keys) do parts[#parts + 1] = k .. ": " .. inspect(v.f[k], depth + 1) end
        return v.cls.name .. " { " .. table.concat(parts, ", ") .. " }"
      end
      if depth > 3 then return "[Object]" end
      local parts = {}
      for _, k in ipairs(v.keys) do parts[#parts + 1] = (k:match("^[%a_$][%w_$]*$") and k or quote(k)) .. ": " .. inspect(v.f[k], depth + 1) end
      if #parts == 0 then return "{}" end
      return "{ " .. table.concat(parts, ", ") .. " }"
    end
  end
  if ty == "number" then return fmt_num(v) end
  if ty == "boolean" then return tostring(v) end
  return tostring(v)
end
tostr = function(v)
  local ty = type(v)
  if ty == "string" then return v end
  if ty == "number" then return fmt_num(v) end
  if ty == "boolean" then return tostring(v) end
  if ty == "table" then
    if v == NULL then return "null" elseif v == UNDEF then return "undefined" end
    if ischar(v) then return utf8.char(v.ch) end
    if v.arr then
      if LANG == "js" then local p = {}; for i = 1, v.n do p[#p + 1] = (v[i] == NULL or v[i] == UNDEF) and "" or tostr(v[i]) end return table.concat(p, ",") end
      return v.list and ("[" .. (function() local p = {}; for i = 1, v.n do p[#p + 1] = tostr(v[i]) end return table.concat(p, ", ") end)() .. "]") or "[array]"
    end
    if v.obj then
      if v.cls and v.cls.methods and v.cls.methods.toString then return tostr(M.call_method(v, "toString", {})) end
      if v.cls and v.cls.isError then return (v.f.name or v.cls.name) .. ": " .. tostr(v.f.message or "") end
      return LANG == "js" and "[object Object]" or ((v.cls and v.cls.name or "Object") .. "@1b6d3586")
    end
    if v.fn then return "function" end
  end
  return tostring(v)
end

----------------------------------------------------------------------
-- 評価
----------------------------------------------------------------------
local ev, exec, call_fn, new_scope
local G                                         -- 大域 (組込みと、クラス・関数)

local function truthy(v)
  if v == false or v == NULL or v == UNDEF or v == nil then return false end
  if v == 0 or v == "" then return LANG == "js" and false or true end
  if v ~= v then return false end
  return true
end
local function isnum(v) return type(v) == "number" end
local function numof(v, line)
  if type(v) == "number" then return v end
  if ischar(v) then return v.ch end
  if type(v) == "boolean" then return v and 1 or 0 end
  if v == NULL then if LANG == "js" then return 0 end throw("NullPointerException", line) end
  if v == UNDEF then return 0 / 0 end
  if type(v) == "string" then
    if LANG == "js" then local s = v:match("^%s*(.-)%s*$"); if s == "" then return 0 end return tonumber(s) or (0 / 0) end
    throw("文字列は数として使えません: \"" .. v .. "\"", line)
  end
  if LANG == "js" then return 0 / 0 end
  throw("数として使えない値です", line)
end

local function wrap32(x) x = x & 0xFFFFFFFF; if x >= 0x80000000 then x = x - 0x100000000 end return x end
local function toint(v)
  if mtype(v) == "integer" then return v end
  if type(v) ~= "number" then return v end
  if v ~= v then return 0 end
  if v >= 9.2233720368547758e18 then return math.maxinteger elseif v <= -9.2233720368547758e18 then return math.mininteger end
  return math.tointeger(v >= 0 and floor(v) or math.ceil(v)) or 0
end

local function coerce(ty, v)
  if not ty or ty.dims > 0 then return v end
  local n = ty.name
  if n == "int" then if ischar(v) then return v.ch end return wrap32(toint(v))
  elseif n == "long" then if ischar(v) then return v.ch end return toint(v)
  elseif n == "short" then v = toint(ischar(v) and v.ch or v); v = v & 0xFFFF; if v >= 0x8000 then v = v - 0x10000 end return v
  elseif n == "byte" then v = toint(ischar(v) and v.ch or v); v = v & 0xFF; if v >= 0x80 then v = v - 0x100 end return v
  elseif n == "double" or n == "float" then if ischar(v) then return v.ch + 0.0 end if type(v) == "number" then return v + 0.0 end return v
  elseif n == "char" then if type(v) == "number" then return mkchar(toint(v) & 0xFFFF) end return v end
  return v
end
local function default_of(ty)
  if not ty or ty.dims > 0 then return NULL end
  local n = ty.name
  if n == "int" or n == "long" or n == "short" or n == "byte" then return 0
  elseif n == "double" or n == "float" then return 0.0
  elseif n == "boolean" then return false
  elseif n == "char" then return mkchar(0) end
  return NULL
end

local function new_array(items, elty)
  local a = { arr = true, n = #items, ty = elty }
  for i, x in ipairs(items) do a[i] = x end
  return a
end
local function make_nd(dims, k, elname, rest)
  local n = toint(dims[k])
  if n < 0 then throw("NegativeArraySizeException: " .. n) end
  local a = { arr = true, n = n }
  if k < #dims then for i = 1, n do a[i] = make_nd(dims, k + 1, elname, rest) end
  else
    local dv = (rest > 0) and NULL or default_of({ name = elname, dims = 0 })
    for i = 1, n do a[i] = dv end
  end
  return a
end

local function new_obj(cls)
  return { obj = true, cls = cls, f = {}, keys = {} }
end
local function setf(o, k, v)
  if o.f[k] == nil then o.keys[#o.keys + 1] = k end
  o.f[k] = v
end

local function scope_get(env, name)
  local e = env
  while e do
    local v = e.vars[name]
    if v then return v end
    e = e.parent
  end
end
new_scope = function(parent) return { vars = {}, parent = parent, this = parent and parent.this, cls = parent and parent.cls } end

local function find_method(cls, name)
  local c = cls
  while c do
    local m = c.mtab and c.mtab[name]
    if m then return m, c end
    c = c.superc
  end
end
local function find_static(cls, name)
  local c = cls
  while c do
    if c.statics and c.statics[name] ~= nil then return c.statics, c end
    c = c.superc
  end
end

local BIN_ARITH
local function jstr_add(a, b)
  return tostr(a) .. tostr(b)
end
local function arith(op, a, b, line)
  if op == "+" then
    if type(a) == "string" or type(b) == "string" then return jstr_add(a, b) end
    if LANG == "js" and (type(a) == "table" and a ~= NULL and a ~= UNDEF and not ischar(a) or type(b) == "table" and b ~= NULL and b ~= UNDEF and not ischar(b)) then return jstr_add(a, b) end
    if LANG == "java" and (type(a) == "table" and not ischar(a) and a ~= NULL) then return jstr_add(a, b) end
    if LANG == "java" and a == NULL and type(b) == "string" then return "null" .. b end
    return numof(a, line) + numof(b, line)
  end
  local x, y = numof(a, line), numof(b, line)
  if op == "-" then return x - y
  elseif op == "*" then return x * y
  elseif op == "/" then
    if LANG == "java" and mtype(x) == "integer" and mtype(y) == "integer" then
      if y == 0 then throw("ArithmeticException: / by zero", line) end
      local q = x // y; if q < 0 and q * y ~= x then q = q + 1 end
      return q
    end
    if y == 0 then if x == 0 or x ~= x then return 0 / 0 end return (x > 0) and math.huge or -math.huge end
    return x / y
  elseif op == "%" then
    if mtype(x) == "integer" and mtype(y) == "integer" then
      if y == 0 then if LANG == "java" then throw("ArithmeticException: / by zero", line) end return 0 / 0 end
      return math.fmod(x, y)
    end
    if y == 0 then return 0 / 0 end
    return math.fmod(x, y)
  elseif op == "^" then
    if mtype(x) == "integer" and mtype(y) == "integer" and y >= 0 then
      local r = 1
      for _ = 1, y do r = r * x end
      return r
    end
    return x ^ y
  elseif op == "root" then
    return y == 3 and ((x < 0) and -((-x) ^ (1 / 3)) or x ^ (1 / 3)) or x ^ (1 / y)
  elseif op == "<<" then return LANG == "java" and wrap32(toint(x) << (toint(y) & 31)) or wrap32(toint(x) << (toint(y) & 31))
  elseif op == ">>" then local xi = toint(x); local s = toint(y) & 31; return (xi >> s) | ((xi < 0 and s > 0) and ~(-1 >> s) or 0)
  elseif op == ">>>" then return (toint(x) & 0xFFFFFFFF) >> (toint(y) & 31)
  end
  error("演算子に対応していません: " .. tostring(op))
end

local function eq_loose(a, b)
  if a == b then return true end
  if ischar(a) then a = a.ch end
  if ischar(b) then b = b.ch end
  if a == b then return true end
  if type(a) == "number" and type(b) == "number" then return a == b end
  if LANG == "js" then
    if (a == NULL and b == UNDEF) or (a == UNDEF and b == NULL) then return true end
    if type(a) == "number" and type(b) == "string" then return a == (tonumber(b) or 0 / 0) end
    if type(a) == "string" and type(b) == "number" then return (tonumber(a) or 0 / 0) == b end
    if type(a) == "boolean" and type(b) ~= "boolean" then return eq_loose(a and 1 or 0, b) end
    if type(b) == "boolean" and type(a) ~= "boolean" then return eq_loose(a, b and 1 or 0) end
  end
  return false
end
local function eq_strict(a, b)
  if ischar(a) and ischar(b) then return a.ch == b.ch end
  if mtype(a) and mtype(b) then return a == b end
  return a == b
end

local function factorial(n, line)
  n = toint(numof(n, line))
  if n < 0 then throw("階乗は 0 以上の整数にしか使えません", line) end
  local r = 1
  for i = 2, n do r = r * i end
  if n > 20 then local f = 1.0; for i = 2, n do f = f * i end return f end
  return r
end

local function lookup_this_member(env, name)
  local this = env.this
  if this and this.obj then
    if this.f[name] ~= nil then return this.f, name end
    local m = find_method(this.cls, name)
    if m then return nil, nil, m end
  end
  local c = env.cls
  while c do
    local st = find_static(c, name)
    if st then return st, name end
    c = c.superc
  end
end

call_fn = function(fn, args, this, line)
  if type(fn) == "function" then return fn(args, this) end
  if type(fn) ~= "table" or not fn.fn then throw("関数ではありません", line) end
  if fn.native then return fn.native(args, this) end
  local env = new_scope(fn.env)
  env.this = this ~= nil and this or fn.this
  env.cls = fn.cls or env.cls
  env.fnobj = fn
  local ps = fn.params
  for i, p in ipairs(ps) do
    local v
    if p.rest then
      local rest = {}
      for j = i, #args do rest[#rest + 1] = args[j] end
      v = new_array(rest)
    else
      v = args[i]
      if v == nil then if p.default then v = ev(p.default, env) else v = (LANG == "js") and UNDEF or NULL end end
    end
    if p.ty then v = coerce(p.ty, v) end
    env.vars[p.name] = { v = v, ty = p.ty }
  end
  if LANG == "js" then env.vars.arguments = { v = new_array(args) } end
  S.depth = S.depth + 1
  if S.depth > 800 then S.depth = 0; throw("RangeError: 再帰が深すぎます (Maximum call stack size exceeded)", line) end
  S.steps = S.steps + 1
  if S.steps > S.maxsteps then throw("実行が長すぎます (無限ループかもしれません)", line) end
  local sig, val = exec(fn.body, env)
  S.depth = S.depth - 1
  if sig == "return" then
    if fn.rty then val = coerce(fn.rty, val) end
    return val
  end
  return (LANG == "js") and UNDEF or NULL
end

local function instantiate(cls, args, line)
  local o = new_obj(cls)
  local function init_fields(c)
    if c.superc then init_fields(c.superc) end
    for _, f in ipairs(c.fieldlist or {}) do
      if not f.static then
        local env = new_scope(c.env); env.this = o; env.cls = c
        local v
        if f.init then v = ev(f.init, env); if f.ty then v = coerce(f.ty, v) end
        else v = f.ty and default_of(f.ty) or UNDEF end
        setf(o, f.name, v)
      end
    end
  end
  -- コンストラクタ (引数の数で選ぶ。継承の連鎖は super(...) で呼ぶ)
  local function run_ctor(c, a)
    local pick
    for _, k in ipairs(c.ctors or {}) do if #k.params == #a or (k.params[#k.params] and k.params[#k.params].rest) then pick = k; if #k.params == #a then break end end end
    if not pick then
      for _, k in ipairs(c.ctors or {}) do if #k.params >= #a then pick = k; break end end
    end
    if c.ctors and #c.ctors > 0 and not pick then throw(c.name .. " のコンストラクタの引数が合いません", line) end
    return pick
  end
  local function construct(c, a)
    local k = run_ctor(c, a)
    if c.superc and not (k and k.has_super) then
      if not k then construct(c.superc, LANG == "js" and a or {}) else
        -- 最初の文が super(...) でなければ、引数なしで親を呼ぶ
        local first = k.body[1]
        local issuper = first and first.k == "expr" and first[1].k == "call" and first[1][1].k == "super"
        if not issuper then construct(c.superc, {}) end
      end
    end
    if c.superc == nil or true then
      -- このクラスのフィールドの初期化 (親のあと)
      for _, f in ipairs(c.fieldlist or {}) do
        if not f.static then
          local env = new_scope(c.env); env.this = o; env.cls = c
          local v
          if f.init then v = ev(f.init, env); if f.ty then v = coerce(f.ty, v) end else v = f.ty and default_of(f.ty) or UNDEF end
          setf(o, f.name, v)
        end
      end
    end
    if k then
      local env = new_scope(c.env); env.this = o; env.cls = c
      for i, p in ipairs(k.params) do
        local v = a[i]
        if p.rest then local rest = {}; for j = i, #a do rest[#rest + 1] = a[j] end; v = new_array(rest) end
        if v == nil then v = (LANG == "js") and UNDEF or NULL end
        if p.ty then v = coerce(p.ty, v) end
        env.vars[p.name] = { v = v, ty = p.ty }
      end
      S.depth = S.depth + 1
      exec(k.body, env)
      S.depth = S.depth - 1
    end
  end
  if cls.native_new then return cls.native_new(args, cls) end
  construct(cls, args)
  return o
end

local function call_method(obj, name, args, line)
  local m, c = find_method(obj.cls, name)
  if not m then throw("メソッド " .. tostring(name) .. " がありません", line) end
  local fn = { fn = true, params = m.params, body = m.body, env = c.env, cls = c, name = name, rty = m.rty, this = obj }
  return call_fn(fn, args, obj, line)
end
M.call_method = call_method

-- 文字列・配列の組込みメソッド --------------------------------------------
local function check_idx(a, i, line)
  if i < 0 or i >= a.n then
    if LANG == "java" then throw("ArrayIndexOutOfBoundsException: Index " .. i .. " out of bounds for length " .. a.n, line) end
  end
end
local function str_method(s, name, args, line)
  local a1, a2 = args[1], args[2]
  if name == "length" or name == "size" then return #s
  elseif name == "charAt" then
    local i = toint(numof(a1)); if i < 0 or i >= #s then throw("StringIndexOutOfBoundsException: index " .. i, line) end
    return LANG == "java" and mkchar(sbyte(s, i + 1)) or s:sub(i + 1, i + 1)
  elseif name == "charCodeAt" then return sbyte(s, toint(numof(a1)) + 1) or (0 / 0)
  elseif name == "substring" or name == "slice" then
    local i = toint(numof(a1)); local j = a2 ~= nil and toint(numof(a2)) or #s
    if name == "slice" then if i < 0 then i = #s + i end; if j < 0 then j = #s + j end end
    if i < 0 then i = 0 end; if j > #s then j = #s end
    if LANG == "java" and (i > j) then throw("StringIndexOutOfBoundsException", line) end
    return s:sub(i + 1, j)
  elseif name == "substr" then local i = toint(numof(a1)); local n2 = a2 ~= nil and toint(numof(a2)) or #s; return s:sub(i + 1, i + n2)
  elseif name == "indexOf" then
    local t = tostr(a1); local from = a2 ~= nil and toint(numof(a2)) or 0
    local p = s:find(t, from + 1, true); return p and (p - 1) or -1
  elseif name == "lastIndexOf" then
    local t = tostr(a1); local last = -1; local p = 0
    while true do p = s:find(t, p + 1, true); if not p then break end; last = p - 1 end
    return last
  elseif name == "includes" or name == "contains" then return s:find(tostr(a1), 1, true) ~= nil
  elseif name == "startsWith" then local t = tostr(a1); return s:sub(1, #t) == t
  elseif name == "endsWith" then local t = tostr(a1); return #t == 0 or s:sub(-#t) == t
  elseif name == "toUpperCase" then return s:upper() elseif name == "toLowerCase" then return s:lower()
  elseif name == "trim" or name == "strip" then return (s:gsub("^%s+", ""):gsub("%s+$", ""))
  elseif name == "equals" then return s == tostr(a1)
  elseif name == "equalsIgnoreCase" then return s:lower() == tostr(a1):lower()
  elseif name == "compareTo" then local t = tostr(a1); if s == t then return 0 end return (s < t) and -1 or 1
  elseif name == "isEmpty" then return #s == 0
  elseif name == "concat" then return s .. tostr(a1)
  elseif name == "repeat" then return s:rep(toint(numof(a1)))
  elseif name == "replace" or name == "replaceAll" then
    local from, to = tostr(a1), tostr(a2)
    if from == "" then return s end
    local out, i = {}, 1
    while true do
      local p = s:find(from, i, true)
      if not p then out[#out + 1] = s:sub(i); break end
      out[#out + 1] = s:sub(i, p - 1); out[#out + 1] = to; i = p + #from
      if name == "replace" and LANG == "js" then out[#out + 1] = s:sub(i); break end
    end
    return table.concat(out)
  elseif name == "split" then
    local sep = tostr(a1); local parts = {}
    if sep == "" then for ch in s:gmatch(".") do parts[#parts + 1] = ch end
    else
      local i = 1
      while true do
        local p = s:find(sep, i, true)
        if not p then parts[#parts + 1] = s:sub(i); break end
        parts[#parts + 1] = s:sub(i, p - 1); i = p + #sep
      end
    end
    return new_array(parts)
  elseif name == "toString" or name == "valueOf" or name == "intern" then return s
  elseif name == "padStart" or name == "padEnd" then
    local n2 = toint(numof(a1)); local pad = a2 ~= nil and tostr(a2) or " "
    local need = n2 - #s; if need <= 0 or pad == "" then return s end
    local p = pad:rep(math.ceil(need / #pad)):sub(1, need)
    return name == "padStart" and (p .. s) or (s .. p)
  elseif name == "toCharArray" then local t = {}; for i = 1, #s do t[i] = mkchar(sbyte(s, i)) end return new_array(t)
  end
  throw("String にメソッド " .. name .. " がありません", line)
end

local function sort_array(a, cmpf, line)
  local list = {}
  for i = 1, a.n do list[i] = a[i] end
  local function default_cmp(x, y)
    if type(x) == "number" and type(y) == "number" then return x < y end
    return tostr(x) < tostr(y)
  end
  local f
  if cmpf then f = function(x, y) return numof(call_fn(cmpf, { x, y }, nil, line), line) < 0 end
  else f = default_cmp end
  -- 安定な併合整列 (table.sort は、不整合な比較で止まることがある)
  local function msort(l)
    if #l <= 1 then return l end
    local mid = #l // 2
    local L, R = {}, {}
    for i = 1, mid do L[#L + 1] = l[i] end
    for i = mid + 1, #l do R[#R + 1] = l[i] end
    L, R = msort(L), msort(R)
    local out, i, j = {}, 1, 1
    while i <= #L and j <= #R do
      if f(R[j], L[i]) then out[#out + 1] = R[j]; j = j + 1 else out[#out + 1] = L[i]; i = i + 1 end
    end
    for k = i, #L do out[#out + 1] = L[k] end
    for k = j, #R do out[#out + 1] = R[k] end
    return out
  end
  list = msort(list)
  for i = 1, a.n do a[i] = list[i] end
end

local function arr_method(a, name, args, line)
  local a1, a2 = args[1], args[2]
  if name == "push" or name == "add" or name == "addLast" then
    if name ~= "push" and a2 ~= nil and LANG == "java" then       -- add(index, value)
      local idx = toint(a1)
      for i = a.n, idx + 1, -1 do a[i + 1] = a[i] end
      a[idx + 1] = a2; a.n = a.n + 1; return true
    end
    for _, x in ipairs(args) do a.n = a.n + 1; a[a.n] = x end
    return name == "push" and a.n or true
  elseif name == "pop" then if a.n == 0 then return UNDEF end local v = a[a.n]; a[a.n] = nil; a.n = a.n - 1; return v
  elseif name == "shift" then if a.n == 0 then return UNDEF end local v = a[1]; for i = 1, a.n - 1 do a[i] = a[i + 1] end; a[a.n] = nil; a.n = a.n - 1; return v
  elseif name == "unshift" then for i = a.n, 1, -1 do a[i + #args] = a[i] end; for i, x in ipairs(args) do a[i] = x end; a.n = a.n + #args; return a.n
  elseif name == "size" or name == "length" then return a.n
  elseif name == "get" then local i = toint(numof(a1)); if i < 0 or i >= a.n then throw("IndexOutOfBoundsException: Index " .. i .. " out of bounds for length " .. a.n, line) end return a[i + 1]
  elseif name == "set" then local i = toint(numof(a1)); if i < 0 or i >= a.n then throw("IndexOutOfBoundsException: Index " .. i .. " out of bounds for length " .. a.n, line) end local old = a[i + 1]; a[i + 1] = a2; return old
  elseif name == "isEmpty" then return a.n == 0
  elseif name == "clear" then for i = 1, a.n do a[i] = nil end; a.n = 0; return UNDEF
  elseif name == "contains" or name == "includes" then for i = 1, a.n do if eq_strict(a[i], a1) or (LANG == "java" and eq_loose(a[i], a1)) then return true end end return false
  elseif name == "indexOf" then for i = 1, a.n do if eq_strict(a[i], a1) then return i - 1 end end return -1
  elseif name == "remove" and LANG == "java" then
    if mtype(a1) == "integer" then
      local i = a1; if i < 0 or i >= a.n then throw("IndexOutOfBoundsException: Index " .. i .. " out of bounds for length " .. a.n, line) end
      local v = a[i + 1]; for k = i + 1, a.n - 1 do a[k] = a[k + 1] end; a[a.n] = nil; a.n = a.n - 1; return v
    end
    for i = 1, a.n do if eq_loose(a[i], a1) then for k = i, a.n - 1 do a[k] = a[k + 1] end; a[a.n] = nil; a.n = a.n - 1; return true end end
    return false
  elseif name == "join" then
    local sep = a1 ~= nil and tostr(a1) or ","; local p = {}
    for i = 1, a.n do p[i] = (a[i] == NULL or a[i] == UNDEF) and "" or tostr(a[i]) end
    return table.concat(p, sep)
  elseif name == "reverse" then
    local n = a.n; for i = 1, n // 2 do a[i], a[n + 1 - i] = a[n + 1 - i], a[i] end; return a
  elseif name == "slice" then
    local i = a1 ~= nil and toint(numof(a1)) or 0; local j = a2 ~= nil and toint(numof(a2)) or a.n
    if i < 0 then i = a.n + i end; if j < 0 then j = a.n + j end
    local r = {}; for k = i + 1, math.min(j, a.n) do r[#r + 1] = a[k] end
    return new_array(r)
  elseif name == "concat" then
    local r = {}; for i = 1, a.n do r[#r + 1] = a[i] end
    for _, x in ipairs(args) do if type(x) == "table" and x.arr then for i = 1, x.n do r[#r + 1] = x[i] end else r[#r + 1] = x end end
    return new_array(r)
  elseif name == "map" then local r = {}; for i = 1, a.n do r[i] = call_fn(a1, { a[i], i - 1, a }, nil, line) end return new_array(r)
  elseif name == "filter" then local r = {}; for i = 1, a.n do if truthy(call_fn(a1, { a[i], i - 1, a }, nil, line)) then r[#r + 1] = a[i] end end return new_array(r)
  elseif name == "forEach" then for i = 1, a.n do call_fn(a1, { a[i], i - 1, a }, nil, line) end return UNDEF
  elseif name == "reduce" then
    local acc, start = a2, 1
    if acc == nil then if a.n == 0 then throw("TypeError: Reduce of empty array with no initial value", line) end acc = a[1]; start = 2 end
    for i = start, a.n do acc = call_fn(a1, { acc, a[i], i - 1, a }, nil, line) end
    return acc
  elseif name == "find" then for i = 1, a.n do if truthy(call_fn(a1, { a[i], i - 1, a }, nil, line)) then return a[i] end end return UNDEF
  elseif name == "findIndex" then for i = 1, a.n do if truthy(call_fn(a1, { a[i], i - 1, a }, nil, line)) then return i - 1 end end return -1
  elseif name == "some" then for i = 1, a.n do if truthy(call_fn(a1, { a[i], i - 1, a }, nil, line)) then return true end end return false
  elseif name == "every" then for i = 1, a.n do if not truthy(call_fn(a1, { a[i], i - 1, a }, nil, line)) then return false end end return true
  elseif name == "sort" then sort_array(a, a1, line); return a
  elseif name == "fill" then for i = 1, a.n do a[i] = a1 end; return a
  elseif name == "toString" then return tostr(a)
  end
  throw("配列にメソッド " .. name .. " がありません", line)
end

-- 評価の本体 -------------------------------------------------------------
local function get_member(obj, name, line, opt)
  local ty = type(obj)
  if ty == "string" then
    if name == "length" then return #obj end
    return { fn = true, native = function(args) return str_method(obj, name, args, line) end, name = name }
  elseif ty == "table" then
    if obj == NULL or obj == UNDEF then
      if opt then return UNDEF end
      if LANG == "js" then throw("TypeError: Cannot read properties of " .. tostring(obj) .. " (reading '" .. name .. "')", line) end
      throw("NullPointerException: " .. name, line)
    end
    if obj.arr then
      if name == "length" then return obj.n end
      return { fn = true, native = function(args) return arr_method(obj, name, args, line) end, name = name }
    end
    if obj.cls and obj.obj then
      if obj.f[name] ~= nil then return obj.f[name] end
      local m, c = find_method(obj.cls, name)
      if m then return { fn = true, params = m.params, body = m.body, env = c.env, cls = c, name = name, rty = m.rty, this = obj } end
      if obj.cls.isError then
        if name == "getMessage" or name == "toString" then return { fn = true, native = function() return name == "getMessage" and (obj.f.message or NULL) or tostr(obj) end } end
      end
      if name == "hashCode" then return { fn = true, native = function() return 1 end } end
      if name == "equals" then return { fn = true, native = function(args) return obj == args[1] end } end
      if name == "toString" then return { fn = true, native = function() return tostr(obj) end } end
      return UNDEF
    end
    if obj.obj then
      local v = obj.f[name]
      if v ~= nil then return v end
      if name == "hasOwnProperty" then return { fn = true, native = function(args) return obj.f[tostr(args[1])] ~= nil end } end
      return UNDEF
    end
    if obj.cls then       -- クラス (static)
      local st = find_static(obj, name)
      if st then return st[name] end
      local m, c = find_method(obj, name)
      if m and m.static then return { fn = true, params = m.params, body = m.body, env = c.env, cls = c, name = name, rty = m.rty } end
      if name == "name" then return obj.name end
      return UNDEF
    end
    if ischar(obj) then
      return { fn = true, native = function(args) if name == "equals" then return ischar(args[1]) and args[1].ch == obj.ch end return utf8.char(obj.ch) end }
    end
    if obj.fn then
      if name == "call" then return { fn = true, native = function(args) local t = args[1]; local rest = {}; for i = 2, #args do rest[#rest + 1] = args[i] end; return call_fn(obj, rest, t, line) end } end
      if name == "apply" then return { fn = true, native = function(args) local rest = {}; local ar = args[2]; if ar and ar.arr then for i = 1, ar.n do rest[i] = ar[i] end end; return call_fn(obj, rest, args[1], line) end } end
      if name == "name" then return obj.name or "" end
      return UNDEF
    end
    if obj.lib then return obj.lib[name] ~= nil and obj.lib[name] or UNDEF end
  elseif ty == "number" then
    if name == "toFixed" then return { fn = true, native = function(args) return sformat("%." .. toint(args[1] or 0) .. "f", obj) end } end
    if name == "toString" then return { fn = true, native = function() return fmt_num(obj) end } end
    if name == "intValue" then return { fn = true, native = function() return toint(obj) end } end
    if name == "doubleValue" then return { fn = true, native = function() return obj + 0.0 end } end
    if name == "equals" then return { fn = true, native = function(args) return obj == args[1] end } end
    if name == "toPrecision" then return { fn = true, native = function(args) return sformat("%." .. toint(args[1] or 6) .. "g", obj) end } end
  elseif ty == "boolean" then
    if name == "toString" then return { fn = true, native = function() return tostring(obj) end } end
  end
  return UNDEF
end

local function set_index(base, key, val, line)
  if type(base) == "table" and base.arr then
    local i = toint(numof(key, line))
    if base.ty and LANG == "java" then val = coerce({ name = base.ty, dims = 0 }, val) end
    if i < 0 or (LANG == "java" and i >= base.n) then throw("ArrayIndexOutOfBoundsException: Index " .. i .. " out of bounds for length " .. base.n, line) end
    base[i + 1] = val
    if i >= base.n then for k = base.n + 1, i do base[k] = UNDEF end; base.n = i + 1; base[i + 1] = val end
    return
  end
  if type(base) == "table" and base.obj then setf(base, tostr(key), val); return end
  throw("添字では代入できません", line)
end

local function assign_to(target, val, env, line)
  if target.k == "id" then
    local name = target[1]
    local v = scope_get(env, name)
    if v then
      if v.const then throw("TypeError: Assignment to constant variable.", line) end
      if v.ty then val = coerce(v.ty, val) end
      v.v = val; return val
    end
    local f, key = lookup_this_member(env, name)
    if f then
      local cur = f[key]
      f[key] = val
      if f == env.this.f then if cur == nil then env.this.keys[#env.this.keys + 1] = key end end
      return val
    end
    if G[name] ~= nil and type(G[name]) == "table" and G[name].isvar then G[name].v = val; return val end
    -- JS: 宣言のない代入は大域
    if LANG == "js" then G[name] = { isvar = true, v = val }; return val end
    throw("未定義の変数: " .. name, line)
  elseif target.k == "member" then
    local obj = ev(target[1], env)
    if type(obj) == "table" and obj.obj then
      local fld = target[2]
      local fd = obj.cls and obj.cls.fieldtypes and obj.cls.fieldtypes[fld]
      if fd then val = coerce(fd, val) end
      setf(obj, fld, val); return val
    end
    if type(obj) == "table" and obj.cls and not obj.obj then
      local st = find_static(obj, target[2])
      if st then st[target[2]] = val else obj.statics[target[2]] = val end
      return val
    end
    throw("プロパティに代入できません", line)
  elseif target.k == "index" then
    local base = ev(target[1], env); local key = ev(target[2], env)
    set_index(base, key, val, line); return val
  end
  throw("代入できません", line)
end

local function apply_args(arglist, env)
  local av = {}
  for _, a in ipairs(arglist) do
    if a.k == "spread" then
      local s = ev(a[1], env)
      if type(s) == "table" and s.arr then for i = 1, s.n do av[#av + 1] = s[i] end end
    else av[#av + 1] = ev(a, env) end
  end
  return av
end

ev = function(n, env)
  local k = n.k
  if k == "num" or k == "str" or k == "lit" then return n[1]
  elseif k == "chr" then return mkchar(n[1])
  elseif k == "id" then
    local name = n[1]
    local v = scope_get(env, name)
    if v then return v.v end
    local f, key, m = lookup_this_member(env, name)
    if f then return f[key] end
    if m then
      local c = env.this.cls
      local _, cc = find_method(c, name)
      return { fn = true, params = m.params, body = m.body, env = cc.env, cls = cc, name = name, rty = m.rty, this = env.this }
    end
    local g = G[name]
    if g ~= nil then if type(g) == "table" and g.isvar then return g.v end return g end
    if LANG == "js" and name == "undefined" then return UNDEF end
    throw("ReferenceError: " .. name .. " は定義されていません", n.l)
  elseif k == "tpl" then
    local out = {}
    for _, p in ipairs(n[1]) do out[#out + 1] = p.s or tostr(ev(p.e, env)) end
    return table.concat(out)
  elseif k == "this" then return env.this or UNDEF
  elseif k == "array" then
    local items = {}
    for _, e in ipairs(n[1]) do
      if e.k == "spread" then local s = ev(e[1], env); if type(s) == "table" and s.arr then for i = 1, s.n do items[#items + 1] = s[i] end end
      else items[#items + 1] = ev(e, env) end
    end
    local a = new_array(items, n[2])
    if n[2] and LANG == "java" then for i = 1, a.n do a[i] = coerce({ name = n[2], dims = 0 }, a[i]) end end
    return a
  elseif k == "newarray" then
    local dims = {}
    for i, d in ipairs(n[2]) do dims[i] = ev(d, env) end
    local name = n[1]
    local rest = n[3] - #dims
    local a = make_nd(dims, 1, name, rest)
    if #dims == 1 and rest == 0 then a.ty = name end
    return a
  elseif k == "object" then
    local o = new_obj(G.Object)
    for _, p in ipairs(n[1]) do
      if p.spread then local s = ev(p.spread, env); if type(s) == "table" and s.obj then for _, key in ipairs(s.keys) do setf(o, key, s.f[key]) end end
      else
        local v = ev(p.val, env)
        if type(v) == "table" and v.fn and v.name == nil then v.name = p.key end
        if type(v) == "table" and v.fn and not v.native then v.this = o end
        setf(o, p.key, v)
      end
    end
    return o
  elseif k == "func" then
    return { fn = true, params = n[1], body = n[2], env = env, name = n.name, this = env.this, cls = env.cls, rty = n.rty, arrow = true }
  elseif k == "member" then
    local obj
    if n[1].k == "super" then
      local c = env.cls
      local m, cc = find_method(c.superc, n[2])
      if not m then throw("親クラスにメソッド " .. n[2] .. " がありません", n.l) end
      return { fn = true, params = m.params, body = m.body, env = cc.env, cls = cc, name = n[2], this = env.this }
    end
    obj = ev(n[1], env)
    if n.opt and (obj == NULL or obj == UNDEF) then return UNDEF end
    return get_member(obj, n[2], n.l, n.opt)
  elseif k == "index" then
    local base, key = ev(n[1], env), ev(n[2], env)
    if type(base) == "table" and base.arr then
      local i = key
      if type(i) ~= "number" then i = numof(i, n.l) end
      if mtype(i) == "float" then if i ~= floor(i) then return UNDEF end i = toint(i) end
      if i < 0 or i >= base.n then
        if LANG == "java" then throw("ArrayIndexOutOfBoundsException: Index " .. i .. " out of bounds for length " .. base.n, n.l) end
        return UNDEF
      end
      return base[i + 1]
    elseif type(base) == "string" then
      local i = toint(numof(key)); if i < 0 or i >= #base then return UNDEF end
      return base:sub(i + 1, i + 1)
    elseif type(base) == "table" and base.obj then
      local v = base.f[tostr(key)]; if v == nil then return UNDEF end return v
    end
    throw("添字を付けられない値です", n.l)
  elseif k == "call" then
    local callee = n[1]
    local av = apply_args(n[2], env)
    if callee.k == "super" then
      -- super(...) : 親のコンストラクタ
      local c = env.cls
      local pc = c.superc
      if pc then
        local pick
        for _, kk in ipairs(pc.ctors or {}) do if #kk.params == #av then pick = kk; break end end
        if not pick then for _, kk in ipairs(pc.ctors or {}) do if #kk.params >= #av then pick = kk; break end end end
        local o = env.this
        if pick then
          local e2 = new_scope(pc.env); e2.this = o; e2.cls = pc
          for i, p in ipairs(pick.params) do local v = av[i]; if v == nil then v = NULL end; if p.ty then v = coerce(p.ty, v) end; e2.vars[p.name] = { v = v, ty = p.ty } end
          exec(pick.body, e2)
        end
        for _, f in ipairs(pc.fieldlist or {}) do
          if not f.static and o.f[f.name] == nil then
            local e3 = new_scope(pc.env); e3.this = o; e3.cls = pc
            local v; if f.init then v = ev(f.init, e3) else v = f.ty and default_of(f.ty) or UNDEF end
            setf(o, f.name, v)
          end
        end
      end
      return UNDEF
    end
    local fnv = ev(callee, env)
    if type(fnv) == "table" and fnv.cls and not fnv.obj and not fnv.fn then
      if LANG == "js" then throw("TypeError: クラス " .. fnv.name .. " は new なしで呼べません", n.l) end
    end
    local this
    if callee.k == "member" and callee[1].k ~= "super" then this = ev(callee[1], env) end
    if type(fnv) ~= "table" or not fnv.fn then throw("関数ではありません: " .. (callee.k == "id" and callee[1] or callee.k == "member" and callee[2] or "?"), n.l) end
    return call_fn(fnv, av, (callee.k == "member" and callee[1].k ~= "super") and this or nil, n.l)
  elseif k == "new" then
    local cv = ev(n[1], env)
    local av = apply_args(n[2], env)
    if type(cv) ~= "table" or not cv.cls then
      if type(cv) == "table" and cv.fn and cv.native_ctor then return cv.native_ctor(av) end
      throw("new の対象がクラスではありません", n.l)
    end
    return instantiate(cv, av, n.l)
  elseif k == "bin" then
    local op = n[1]
    if op == "and" then
      local a = ev(n[2], env)
      if type(a) == "number" then return toint(a) & toint(numof(ev(n[3], env), n.l)) end
      if not truthy(a) then return (LANG == "js") and a or false end return ev(n[3], env)
    elseif op == "or" then
      local a = ev(n[2], env)
      if type(a) == "number" then return toint(a) | toint(numof(ev(n[3], env), n.l)) end
      if truthy(a) then return a end return ev(n[3], env)
    elseif op == "xor" then
      local a, b = ev(n[2], env), ev(n[3], env)
      if type(a) == "boolean" and type(b) == "boolean" then return a ~= b end
      return toint(numof(a, n.l)) ~ toint(numof(b, n.l))
    elseif op == "??" then
      local a = ev(n[2], env); if a == NULL or a == UNDEF then return ev(n[3], env) end return a
    end
    local a, b = ev(n[2], env), ev(n[3], env)
    if op == "==" then return eq_loose(a, b) elseif op == "!=" then return not eq_loose(a, b)
    elseif op == "===" then return eq_strict(a, b) elseif op == "!==" then return not eq_strict(a, b)
    elseif op == "<" or op == ">" or op == "<=" or op == ">=" then
      if type(a) == "string" and type(b) == "string" then
        if op == "<" then return a < b elseif op == ">" then return a > b elseif op == "<=" then return a <= b else return a >= b end
      end
      local x, y = numof(a, n.l), numof(b, n.l)
      if op == "<" then return x < y elseif op == ">" then return x > y elseif op == "<=" then return x <= y else return x >= y end
    end
    return arith(op, a, b, n.l)
  elseif k == "neg" then local v = numof(ev(n[1], env), n.l); return -v
  elseif k == "not" then
    local v = ev(n[1], env)
    if type(v) == "boolean" or LANG == "js" then return not truthy(v) end
    return ~toint(numof(v, n.l))
  elseif k == "fact" then return factorial(ev(n[1], env), n.l)
  elseif k == "cond" then if truthy(ev(n[1], env)) then return ev(n[2], env) end return ev(n[3], env)
  elseif k == "cast" then
    local ty = { name = n[1], dims = 0 }
    local v = ev(n[2], env)
    if n[1] == "int" or n[1] == "long" or n[1] == "short" or n[1] == "byte" then v = numof(v, n.l); if mtype(v) == "float" then v = toint(v) end end
    return coerce(ty, v)
  elseif k == "typeof" then
    local v = ev(n[1], env)
    local t = type(v)
    if t == "number" then return "number" elseif t == "string" then return "string" elseif t == "boolean" then return "boolean"
    elseif v == UNDEF then return "undefined" elseif v == NULL then return "object" elseif t == "table" and v.fn then return "function" end
    return "object"
  elseif k == "instanceof" then
    local v = ev(n[1], env)
    if type(v) == "table" and v.obj and v.cls then
      local c = v.cls
      while c do if c.name == n[2] then return true end c = c.superc end
    end
    if n[2] == "String" then return type(v) == "string" end
    return false
  elseif k == "assign" then
    local target, op = n[1], n[2]
    local rhs
    if op == 1 then rhs = ev(n[3], env)
    else
      local cur = ev(target, env)
      local r = ev(n[3], env)
      if op == "and" or op == "or" or op == "xor" then
        if type(cur) == "boolean" then
          if op == "and" then rhs = cur and truthy(r) elseif op == "or" then rhs = cur or truthy(r) else rhs = cur ~= truthy(r) end
        else
          local x, y = toint(numof(cur)), toint(numof(r))
          rhs = (op == "and") and (x & y) or (op == "or" and (x | y) or (x ~ y))
        end
      else rhs = arith(op, cur, r, n.l) end
      -- Java の複合代入は、左辺の型に戻す (暗黙のキャスト): assign_to が coerce する
    end
    if type(rhs) == "table" and rhs.fn and rhs.name == nil and target.k == "id" then rhs.name = target[1] end
    return assign_to(target, rhs, env, n.l)
  elseif k == "incdec" then
    local target, delta, post = n[1], n[2], n[3]
    local cur = ev(target, env)
    local newv
    if ischar(cur) then newv = mkchar(cur.ch + delta) else newv = numof(cur, n.l) + delta end
    assign_to(target, newv, env, n.l)
    if post then return cur end
    return ev(target, env)
  elseif k == "spread" then return ev(n[1], env)
  end
  error("内部エラー: 未対応の式 " .. tostring(k))
end

local function declare(env, name, v, ty, const)
  env.vars[name] = { v = v, ty = ty, const = const }
end

local function hoist(list, env)
  for _, st in ipairs(list) do
    if st.k == "fundecl" then
      env.vars[st[1]] = { v = { fn = true, params = st[2][1], body = st[2][2], env = env, name = st[1], this = nil, cls = env.cls } }
    end
  end
end

local function exec_list(list, env)
  hoist(list, env)
  for _, st in ipairs(list) do
    local sig, val = exec(st, env)
    if sig then return sig, val end
  end
end

local function throw_value(v, line) error({ jsthrow = true, v = v, line = line }, 0) end

exec = function(n, env)
  local k = n.k
  S.steps = S.steps + 1
  if S.steps > S.maxsteps then throw("実行が長すぎます (無限ループかもしれません)", n.l) end
  if k == "expr" then ev(n[1], env)
  elseif k == "decl" then
    local kind = n[2]
    for _, d in ipairs(n[1]) do
      local v
      if d.init then v = ev(d.init, env); if d.ty then v = coerce(d.ty, v) end
        if type(v) == "table" and v.fn and v.name == nil then v.name = d.name end
      else
        if LANG == "js" then v = UNDEF else v = default_of(d.ty) end
      end
      if d.ty and d.ty.dims == 0 and d.ty.name == "var" then d.ty = nil end
      declare(env, d.name, v, (d.ty and d.ty.dims == 0) and d.ty or nil, kind == "const")
    end
  elseif k == "block" then
    local e = new_scope(env)
    return exec_list(n, e)
  elseif k == "fundecl" then
    -- hoist で宣言済み
  elseif k == "if" then
    if truthy(ev(n[1], env)) then return exec(n[2], env) elseif n[3] then return exec(n[3], env) end
  elseif k == "while" then
    while truthy(ev(n[1], env)) do
      local sig, val = exec(n[2], env)
      if sig == "break" then break elseif sig == "return" then return sig, val end
    end
  elseif k == "dowhile" then
    repeat
      local sig, val = exec(n[2], env)
      if sig == "break" then break elseif sig == "return" then return sig, val end
    until not truthy(ev(n[1], env))
  elseif k == "for" then
    local e = new_scope(env)
    if n[1] then exec(n[1], e) end
    while true do
      if n[2] and not truthy(ev(n[2], e)) then break end
      -- JS の let は、反復ごとに別の変数 (クロージャのため)
      local body_env = new_scope(e)
      if LANG == "js" and n[1] and n[1].k == "decl" and n[1][2] ~= "var" then
        for name, v in pairs(e.vars) do body_env.vars[name] = { v = v.v, ty = v.ty, const = v.const } end
      end
      local sig, val = exec(n[4], body_env)
      if LANG == "js" and n[1] and n[1].k == "decl" and n[1][2] ~= "var" then
        for name, v in pairs(body_env.vars) do if e.vars[name] then e.vars[name].v = v.v end end
      end
      if sig == "break" then break elseif sig == "return" then return sig, val end
      for _, u in ipairs(n[3]) do ev(u, e) end
    end
  elseif k == "forof" then
    local var, coll, body, kind, ty = n[1], ev(n[2], env), n[3], n[4], n[5]
    local items = {}
    if kind == "in" then
      if type(coll) == "table" and coll.arr then for i = 1, coll.n do items[#items + 1] = tostring(i - 1) end
      elseif type(coll) == "table" and coll.obj then for _, key in ipairs(coll.keys) do items[#items + 1] = key end end
    else
      if type(coll) == "table" and coll.arr then for i = 1, coll.n do items[#items + 1] = coll[i] end
      elseif type(coll) == "string" then for ch in coll:gmatch(".") do items[#items + 1] = LANG == "java" and mkchar(sbyte(ch)) or ch end
      else throw("for の対象が配列・文字列ではありません", n.l) end
    end
    for _, it in ipairs(items) do
      local e = new_scope(env)
      if ty and ty.name ~= "var" then it = coerce(ty, it) end
      e.vars[var] = { v = it, ty = (ty and ty.dims == 0 and ty.name ~= "var") and ty or nil }
      local sig, val = exec(body, e)
      if sig == "break" then break elseif sig == "return" then return sig, val end
    end
  elseif k == "return" then return "return", n[1] and ev(n[1], env) or ((LANG == "js") and UNDEF or NULL)
  elseif k == "break" then return "break"
  elseif k == "continue" then return "continue"
  elseif k == "throw" then throw_value(ev(n[1], env), n.l)
  elseif k == "try" then
    local ok, sig, val = pcall(exec, n[1], env)
    local result_sig, result_val
    if ok then result_sig, result_val = sig, val
    else
      local err = sig
      if n[3] then
        local ev_value
        if type(err) == "table" and err.jsthrow then ev_value = err.v
        elseif type(err) == "table" and err.jserr then
          local o = new_obj(G.Error); setf(o, "message", err.msg); setf(o, "name", tostring(err.msg):match("^(%w+Exception)") or "Error"); ev_value = o
        else error(err, 0) end
        local e = new_scope(env)
        if n[2] then e.vars[n[2]] = { v = ev_value } end
        local ok2, s2, v2 = pcall(exec, n[3], e)
        if not ok2 then
          if n[4] then exec(n[4], env) end
          error(s2, 0)
        end
        result_sig, result_val = s2, v2
      else
        if n[4] then exec(n[4], env) end
        error(err, 0)
      end
    end
    if n[4] then local fs, fv = exec(n[4], env); if fs then return fs, fv end end
    return result_sig, result_val
  elseif k == "switch" then
    local d = ev(n[1], env)
    local matched = false
    local e = new_scope(env)
    for _, c in ipairs(n[2]) do
      if not matched then
        if c.test == nil then matched = true
        else local tv = ev(c.test, e); if eq_strict(d, tv) or eq_loose(d, tv) and LANG == "java" then matched = true end end
      end
      if matched then
        for _, st in ipairs(c.body) do
          local sig, val = exec(st, e)
          if sig == "break" then return nil end
          if sig then return sig, val end
        end
      end
    end
    if not matched then
      -- default が途中にある場合は、先頭から探し直す
      local found = false
      for _, c in ipairs(n[2]) do
        if c.test == nil then found = true end
        if found then
          for _, st in ipairs(c.body) do
            local sig, val = exec(st, e)
            if sig == "break" then return nil end
            if sig then return sig, val end
          end
        end
      end
    end
  elseif k == "class" then
    local cls = { cls = true, name = n.name, ctors = n.ctors, fieldlist = n.fields, env = env, statics = {}, mtab = {}, fieldtypes = {} }
    if n.super then
      local sc = scope_get(env, n.super); sc = sc and sc.v or G[n.super]
      if type(sc) ~= "table" or not sc.cls then throw("親クラス " .. n.super .. " がありません", n.l) end
      cls.superc = sc
      if sc.isError then cls.isError = true end
    end
    for _, m in ipairs(n.methods) do
      if m.static then cls.mtab[m.name] = { params = m.fn[1], body = m.fn[2], static = true, rty = m.rty }
      else cls.mtab[m.name] = { params = m.fn[1], body = m.fn[2], rty = m.rty } end
    end
    for _, f in ipairs(n.fields) do if f.ty then cls.fieldtypes[f.name] = f.ty end end
    cls.methods = cls.mtab
    declare(env, n.name, cls)
    G[n.name] = cls
    -- static フィールドの初期化
    for _, f in ipairs(n.fields) do
      if f.static then
        local e = new_scope(env); e.cls = cls
        local v; if f.init then v = ev(f.init, e); if f.ty then v = coerce(f.ty, v) end else v = f.ty and default_of(f.ty) or UNDEF end
        cls.statics[f.name] = v
      end
    end
    return nil
  end
  return nil
end

----------------------------------------------------------------------
-- 組込み
----------------------------------------------------------------------
local function native(f, name) return { fn = true, native = function(args, this) return f(args, this) end, name = name } end
local function lib(t) t.lib = t; return { lib = t } end

local function install_globals()
  G = {}
  local function N(x, line) return numof(x, line) end
  local mathlib = {
    PI = math.pi, E = math.exp(1),
    sqrt = native(function(a) return math.sqrt(N(a[1])) end), cbrt = native(function(a) local x = N(a[1]); return x < 0 and -((-x) ^ (1 / 3)) or x ^ (1 / 3) end),
    pow = native(function(a) return N(a[1]) ^ N(a[2]) + 0.0 end), abs = native(function(a) local x = N(a[1]); return x < 0 and -x or x end),
    sin = native(function(a) return math.sin(N(a[1])) end), cos = native(function(a) return math.cos(N(a[1])) end), tan = native(function(a) return math.tan(N(a[1])) end),
    asin = native(function(a) return math.asin(N(a[1])) end), acos = native(function(a) return math.acos(N(a[1])) end),
    atan = native(function(a) return math.atan(N(a[1])) end), atan2 = native(function(a) return math.atan(N(a[1]), N(a[2])) end),
    sinh = native(function(a) local x = N(a[1]); return (math.exp(x) - math.exp(-x)) / 2 end), cosh = native(function(a) local x = N(a[1]); return (math.exp(x) + math.exp(-x)) / 2 end),
    tanh = native(function(a) local x = N(a[1]); local p, q = math.exp(x), math.exp(-x); return (p - q) / (p + q) end),
    exp = native(function(a) return math.exp(N(a[1])) end), log = native(function(a) return math.log(N(a[1])) end), log10 = native(function(a) return math.log(N(a[1]), 10) end),
    log2 = native(function(a) return math.log(N(a[1]), 2) end), hypot = native(function(a) return math.sqrt(N(a[1]) ^ 2 + N(a[2]) ^ 2) end),
    floor = native(function(a) local x = N(a[1]); local r = floor(x); return LANG == "java" and (r + 0.0) or (math.tointeger(r) or r) end),
    ceil = native(function(a) local x = N(a[1]); local r = math.ceil(x); return LANG == "java" and (r + 0.0) or (math.tointeger(r) or r) end),
    round = native(function(a) local x = N(a[1]); local r = floor(x + 0.5); return math.tointeger(r) or r end),
    trunc = native(function(a) local x = N(a[1]); local r = x >= 0 and floor(x) or math.ceil(x); return math.tointeger(r) or r end),
    sign = native(function(a) local x = N(a[1]); return x > 0 and 1 or (x < 0 and -1 or 0) end), signum = native(function(a) local x = N(a[1]); return (x > 0 and 1.0 or (x < 0 and -1.0 or 0.0)) end),
    max = native(function(a)
      if #a == 0 then return -math.huge end
      local m = N(a[1]); local fl = mtype(m) == "float"
      for i = 2, #a do local x = N(a[i]); if mtype(x) == "float" then fl = true end; if x > m then m = x end end
      if LANG == "java" and fl then return m + 0.0 end return m end),
    min = native(function(a)
      if #a == 0 then return math.huge end
      local m = N(a[1]); local fl = mtype(m) == "float"
      for i = 2, #a do local x = N(a[i]); if mtype(x) == "float" then fl = true end; if x < m then m = x end end
      if LANG == "java" and fl then return m + 0.0 end return m end),
    random = native(function() S.rnd = (S.rnd * 1103515245 + 12345) % 2147483648; return S.rnd / 2147483648 end),
    floorMod = native(function(a) local x, y = toint(N(a[1])), toint(N(a[2])); return x - floor(x / y) * y end),
  }
  G.Math = lib(mathlib)
  local function println_args(a, join)
    local p = {}
    for i, x in ipairs(a) do p[i] = inspect(x, 0, true) end
    return table.concat(p, " ")
  end
  G.console = lib({
    log = native(function(a) emit(println_args(a) .. "\n"); return UNDEF end),
    error = native(function(a) return UNDEF end), warn = native(function(a) return UNDEF end), info = native(function(a) emit(println_args(a) .. "\n"); return UNDEF end),
    table = native(function(a) emit(println_args(a) .. "\n"); return UNDEF end),
  })
  local function jformat(a, first)
    local fmt = tostr(a[first]); local ai = first + 1
    local out, i, n = {}, 1, #fmt
    while i <= n do
      local j = fmt:find("%", i, true)
      if not j then out[#out + 1] = fmt:sub(i); break end
      if j > i then out[#out + 1] = fmt:sub(i, j - 1) end
      local flags, width, prec, conv, e = fmt:match("^([-+ #0,(]*)(%d*)(%.?%d*)([a-zA-Z%%])()", j + 1)
      if not conv then error("printf の書式が正しくありません") end
      i = e
      if conv == "n" then out[#out + 1] = "\n"
      elseif conv == "%" then out[#out + 1] = "%"
      else
        local v = a[ai]; ai = ai + 1
        if v == nil then throw("MissingFormatArgumentException: %" .. conv) end
        local comma = flags:find(",", 1, true) ~= nil
        local fl = flags:gsub(",", "")
        if conv == "d" then
          local iv = toint(numof(v)); local s = sformat("%" .. fl .. width .. "d", iv)
          if comma then s = sformat("%d", iv):reverse():gsub("(%d%d%d)", "%1,"):reverse():gsub("^,", "") end
          out[#out + 1] = s
        elseif conv == "f" or conv == "e" or conv == "E" or conv == "g" then
          local fv = numof(v) + 0.0
          if prec == "" then prec = ".6" end
          out[#out + 1] = sformat("%" .. fl .. width .. prec .. conv, fv)
        elseif conv == "s" or conv == "S" then
          local s = tostr(v); if prec ~= "" then s = s:sub(1, tonumber(prec:sub(2))) end
          local r = sformat("%" .. fl .. width .. "s", s); out[#out + 1] = conv == "S" and r:upper() or r
        elseif conv == "c" then out[#out + 1] = ischar(v) and utf8.char(v.ch) or utf8.char(toint(numof(v)))
        elseif conv == "b" then out[#out + 1] = tostring(truthy(v))
        elseif conv == "x" or conv == "X" or conv == "o" then out[#out + 1] = sformat("%" .. fl .. width .. conv, toint(numof(v)))
        else error("printf の変換 %" .. conv .. " には対応していません") end
      end
    end
    return table.concat(out)
  end
  local sysout = lib({
    println = native(function(a) emit((#a > 0 and tostr(a[1]) or "") .. "\n"); return NULL end),
    print = native(function(a) emit(tostr(a[1])); return NULL end),
    printf = native(function(a) emit(jformat(a, 1)); return NULL end),
    format = native(function(a) emit(jformat(a, 1)); return NULL end),
  })
  G.System = lib({ out = sysout, err = lib({ println = native(function() return NULL end), print = native(function() return NULL end), printf = native(function() return NULL end) }),
    ["in"] = lib({}), currentTimeMillis = native(function() return 0 end), nanoTime = native(function() return 0 end), exit = native(function(a) error({ exitcode = toint(a[1] or 0) }, 0) end),
    lineSeparator = native(function() return "\n" end) })
  G.String = lib({
    valueOf = native(function(a) return tostr(a[1]) end), format = native(function(a) return jformat(a, 1) end),
    join = native(function(a) local p = {}; local sep = tostr(a[1]); local c = a[2]
      if type(c) == "table" and c.arr then for i = 1, c.n do p[#p + 1] = tostr(c[i]) end else for i = 2, #a do p[#p + 1] = tostr(a[i]) end end
      return table.concat(p, sep) end),
  })
  G.Integer = lib({ parseInt = native(function(a) local v = tonumber(tostr(a[1]):match("^%s*([+-]?%d+)%s*$")); if not v then throw("NumberFormatException: For input string: \"" .. tostr(a[1]) .. "\"") end return math.tointeger(v) end),
    valueOf = native(function(a) return type(a[1]) == "string" and (math.tointeger(tonumber(a[1])) or throw("NumberFormatException")) or toint(numof(a[1])) end),
    MAX_VALUE = 2147483647, MIN_VALUE = -2147483648, toString = native(function(a) return tostr(a[1]) end),
    toBinaryString = native(function(a) local v = toint(a[1]) & 0xFFFFFFFF; local s = ""; if v == 0 then return "0" end while v > 0 do s = (v % 2) .. s; v = v // 2 end return s end),
    compare = native(function(a) local x, y = numof(a[1]), numof(a[2]); return x < y and -1 or (x > y and 1 or 0) end), sum = native(function(a) return numof(a[1]) + numof(a[2]) end),
    max = native(function(a) return math.max(numof(a[1]), numof(a[2])) end), min = native(function(a) return math.min(numof(a[1]), numof(a[2])) end) })
  G.Long = lib({ parseLong = native(function(a) return math.tointeger(tonumber(tostr(a[1]))) or throw("NumberFormatException") end), MAX_VALUE = math.maxinteger, MIN_VALUE = math.mininteger })
  G.Double = lib({ parseDouble = native(function(a) local v = tonumber(tostr(a[1])); if not v then throw("NumberFormatException: " .. tostr(a[1])) end return v + 0.0 end),
    valueOf = native(function(a) return numof(a[1]) + 0.0 end), MAX_VALUE = 1.7976931348623157e308, MIN_VALUE = 4.9e-324, POSITIVE_INFINITY = math.huge, NEGATIVE_INFINITY = -math.huge,
    isNaN = native(function(a) local x = numof(a[1]); return x ~= x end), compare = native(function(a) local x, y = numof(a[1]), numof(a[2]); return x < y and -1 or (x > y and 1 or 0) end),
    toString = native(function(a) return tostr(numof(a[1]) + 0.0) end) })
  G.Boolean = lib({ parseBoolean = native(function(a) return tostr(a[1]):lower() == "true" end) })
  G.Character = lib({ isDigit = native(function(a) local c = ischar(a[1]) and a[1].ch or sbyte(tostr(a[1])); return c >= 48 and c <= 57 end),
    isLetter = native(function(a) local c = ischar(a[1]) and a[1].ch or sbyte(tostr(a[1])); return (c >= 65 and c <= 90) or (c >= 97 and c <= 122) end),
    isUpperCase = native(function(a) local c = ischar(a[1]) and a[1].ch or 0; return c >= 65 and c <= 90 end), isLowerCase = native(function(a) local c = ischar(a[1]) and a[1].ch or 0; return c >= 97 and c <= 122 end),
    toUpperCase = native(function(a) local c = ischar(a[1]) and a[1].ch or 0; if c >= 97 and c <= 122 then c = c - 32 end return mkchar(c) end),
    toLowerCase = native(function(a) local c = ischar(a[1]) and a[1].ch or 0; if c >= 65 and c <= 90 then c = c + 32 end return mkchar(c) end),
    getNumericValue = native(function(a) local c = ischar(a[1]) and a[1].ch or 0; return c - 48 end) })
  G.Arrays = lib({
    toString = native(function(a) local x = a[1]; local p = {}; for i = 1, x.n do p[i] = tostr(x[i]) end return "[" .. table.concat(p, ", ") .. "]" end),
    sort = native(function(a) sort_array(a[1], a[2]); return NULL end),
    fill = native(function(a) for i = 1, a[1].n do a[1][i] = a[2] end return NULL end),
    asList = native(function(a) local x = new_array({ table.unpack(a) }); x.list = true; return x end),
    copyOf = native(function(a) local x = a[1]; local n = toint(a[2]); local r = { arr = true, n = n, ty = x.ty }; for i = 1, n do r[i] = x[i] ~= nil and x[i] or default_of({ name = x.ty or "int", dims = 0 }) end return r end),
    equals = native(function(a) local x, y = a[1], a[2]; if x.n ~= y.n then return false end for i = 1, x.n do if not eq_strict(x[i], y[i]) then return false end end return true end),
    stream = native(function(a) return a[1] end),
    sum = native(function(a) local s = 0; for i = 1, a[1].n do s = s + a[1][i] end return s end),
  })
  G.Arrays.lib.deepToString = G.Arrays.lib.toString
  G.Object = { cls = true, name = "Object", ctors = {}, fieldlist = {}, statics = {}, mtab = {}, env = nil,
    ["keys"] = nil }
  G.Object.lib = nil
  G.Object.statics.keys = native(function(a) local o = a[1]; local r = {}; if o and o.obj then for _, k in ipairs(o.keys) do r[#r + 1] = k end elseif o and o.arr then for i = 1, o.n do r[#r + 1] = tostring(i - 1) end end return new_array(r) end)
  G.Object.statics.values = native(function(a) local o = a[1]; local r = {}; if o and o.obj then for _, k in ipairs(o.keys) do r[#r + 1] = o.f[k] end end return new_array(r) end)
  G.Object.statics.entries = native(function(a) local o = a[1]; local r = {}; if o and o.obj then for _, k in ipairs(o.keys) do r[#r + 1] = new_array({ k, o.f[k] }) end end return new_array(r) end)
  G.Object.statics.assign = native(function(a) local t = a[1]; for i = 2, #a do local s = a[i]; if s and s.obj then for _, k in ipairs(s.keys) do setf(t, k, s.f[k]) end end end return t end)
  G.Object.statics.freeze = native(function(a) return a[1] end)
  G.Array = { cls = true, name = "Array", ctors = {}, fieldlist = {}, statics = {}, mtab = {}, native_new = function(a) if #a == 1 and type(a[1]) == "number" then local r = { arr = true, n = toint(a[1]) }; for i = 1, r.n do r[i] = UNDEF end return r end return new_array({ table.unpack(a) }) end }
  G.Array.statics.isArray = native(function(a) return type(a[1]) == "table" and a[1].arr == true end)
  G.Array.statics.from = native(function(a) local s = a[1]; local r = {}; if type(s) == "table" and s.arr then for i = 1, s.n do r[i] = s[i] end elseif type(s) == "string" then for ch in s:gmatch(".") do r[#r + 1] = ch end elseif type(s) == "table" and s.obj and s.f.length then for i = 1, toint(s.f.length) do r[i] = UNDEF end end
    if a[2] then for i = 1, #r do r[i] = call_fn(a[2], { r[i], i - 1 }) end end return new_array(r) end)
  G.Array.statics.of = native(function(a) return new_array({ table.unpack(a) }) end)
  local function mkerr(name, parent)
    local c = { cls = true, name = name, ctors = {}, fieldlist = {}, statics = {}, mtab = {}, isError = true, superc = parent,
      native_new = function(a, cls) local o = new_obj(cls); setf(o, "message", a[1] ~= nil and a[1] or ""); setf(o, "name", cls.name); return o end }
    G[name] = c; return c
  end
  local Err = mkerr("Error"); G.Error = Err
  for _, nm in ipairs({ "Exception", "RuntimeException", "TypeError", "RangeError", "ReferenceError", "SyntaxError", "IllegalArgumentException", "IllegalStateException",
    "ArithmeticException", "NullPointerException", "ArrayIndexOutOfBoundsException", "IndexOutOfBoundsException", "NumberFormatException", "UnsupportedOperationException" }) do mkerr(nm, Err) end
  G.parseInt = native(function(a) local s = tostr(a[1]); local base = a[2] and toint(a[2]) or 10; local m = s:match("^%s*([+-]?%w+)"); local v = m and tonumber(m, base); if base == 10 then v = tonumber(s:match("^%s*([+-]?%d+)")) end; if not v then return 0 / 0 end return math.tointeger(v) or toint(v) end)
  G.parseFloat = native(function(a) local v = tonumber(tostr(a[1]):match("^%s*([+-]?%d*%.?%d+[eE]?[+-]?%d*)")); return v and (v) or (0 / 0) end)
  G.Number = native(function(a) return numof(a[1]) end); G.Number.lib = { isInteger = native(function(a) return type(a[1]) == "number" and a[1] == floor(a[1]) end), MAX_SAFE_INTEGER = 9007199254740991,
    EPSILON = 2.220446049250313e-16, isNaN = native(function(a) return type(a[1]) == "number" and a[1] ~= a[1] end), isFinite = native(function(a) return type(a[1]) == "number" and a[1] == a[1] and math.abs(a[1]) ~= math.huge end),
    parseFloat = native(function(a) return tonumber(tostr(a[1])) or (0 / 0) end) }
  G.isNaN = native(function(a) local x = numof(a[1]); return x ~= x end)
  G.Infinity = math.huge; G.NaN = 0 / 0
  G.JSON = lib({ stringify = native(function(a) local function js(v) if type(v) == "string" then return '"' .. v:gsub('"', '\\"') .. '"' elseif type(v) == "table" and v.arr then local p = {}; for i = 1, v.n do p[i] = js(v[i]) end return "[" .. table.concat(p, ",") .. "]" elseif type(v) == "table" and v.obj then local p = {}; for _, k in ipairs(v.keys) do p[#p + 1] = '"' .. k .. '":' .. js(v.f[k]) end return "{" .. table.concat(p, ",") .. "}" elseif v == NULL or v == UNDEF then return "null" else return tostr(v) end end return js(a[1]) end) })
  -- Scanner (System.in)
  local function skipws() local s, p = S.inp, S.ip; while p <= #s and s:sub(p, p):match("%s") do p = p + 1 end S.ip = p end
  local scanner = { cls = true, name = "Scanner", ctors = {}, fieldlist = {}, statics = {}, mtab = {}, native_new = function(a, cls)
    local o = new_obj(cls)
    local function tok() skipws(); local m = S.inp:match("^%S+", S.ip); if not m then throw("NoSuchElementException") end S.ip = S.ip + #m; return m end
    local lib2 = {
      nextInt = native(function() local t = tok(); local v = math.tointeger(tonumber(t)); if not v then throw("InputMismatchException: " .. t) end return v end),
      nextLong = native(function() local t = tok(); return math.tointeger(tonumber(t)) or throw("InputMismatchException") end),
      nextDouble = native(function() local t = tok(); local v = tonumber(t); if not v then throw("InputMismatchException: " .. t) end return v + 0.0 end),
      next = native(function() return tok() end),
      nextBoolean = native(function() return tok():lower() == "true" end),
      nextLine = native(function() if S.ip > #S.inp then throw("NoSuchElementException: No line found") end local e = S.inp:find("\n", S.ip, true); local line = S.inp:sub(S.ip, (e or (#S.inp + 1)) - 1); S.ip = (e or #S.inp) + 1; return (line:gsub("\r$", "")) end),
      hasNext = native(function() skipws(); return S.ip <= #S.inp end),
      hasNextInt = native(function() skipws(); local m = S.inp:match("^[+-]?%d+", S.ip); return m ~= nil end),
      hasNextLine = native(function() return S.ip <= #S.inp end),
      close = native(function() return NULL end),
    }
    for k, v in pairs(lib2) do o.f[k] = v end
    return o
  end }
  G.Scanner = scanner
  G.ArrayList = { cls = true, name = "ArrayList", ctors = {}, fieldlist = {}, statics = {}, mtab = {}, native_new = function(a) local r = { arr = true, n = 0, list = true }; if a[1] and type(a[1]) == "table" and a[1].arr then for i = 1, a[1].n do r.n = r.n + 1; r[r.n] = a[1][i] end end return r end }
  G.List = G.ArrayList; G.LinkedList = G.ArrayList; G.Vector = G.ArrayList
  G.List.statics.of = native(function(a) local x = new_array({ table.unpack(a) }); x.list = true; return x end)
  G.StringBuilder = { cls = true, name = "StringBuilder", ctors = {}, fieldlist = {}, statics = {}, mtab = {}, native_new = function(a, cls)
    local o = new_obj(cls); local buf = { a[1] and tostr(a[1]) or "" }
    local function cur() return table.concat(buf) end
    local lib2 = {
      append = native(function(x) buf[#buf + 1] = tostr(x[1]); return o end),
      toString = native(function() return cur() end), length = native(function() return #cur() end),
      reverse = native(function() local s = cur(); buf = { s:reverse() }; return o end),
      insert = native(function(x) local s = cur(); local i = toint(x[1]); buf = { s:sub(1, i) .. tostr(x[2]) .. s:sub(i + 1) }; return o end),
      charAt = native(function(x) return mkchar(sbyte(cur(), toint(x[1]) + 1)) end),
      setLength = native(function(x) buf = { cur():sub(1, toint(x[1])) }; return NULL end),
      deleteCharAt = native(function(x) local s = cur(); local i = toint(x[1]); buf = { s:sub(1, i) .. s:sub(i + 2) }; return o end),
    }
    for k, v in pairs(lib2) do o.f[k] = v end
    return o
  end }
  G.StringBuffer = G.StringBuilder
  -- TeX の関数 (__sin など)
  local function fn1(f) return native(function(a) return f(numof(a[1])) end) end
  G.__sqrt = fn1(function(x) if x < 0 then return 0 / 0 end return math.sqrt(x) end)
  G.__abs = fn1(function(x) return x < 0 and -x or x end)
  G.__floor = fn1(function(x) local r = floor(x); return math.tointeger(r) or r end)
  G.__ceil = fn1(function(x) local r = math.ceil(x); return math.tointeger(r) or r end)
  G.__sin, G.__cos, G.__tan = fn1(math.sin), fn1(math.cos), fn1(math.tan)
  G.__arcsin, G.__arccos, G.__arctan = fn1(math.asin), fn1(math.acos), fn1(math.atan)
  G.__sinh = fn1(function(x) return (math.exp(x) - math.exp(-x)) / 2 end); G.__cosh = fn1(function(x) return (math.exp(x) + math.exp(-x)) / 2 end)
  G.__tanh = fn1(function(x) local p, q = math.exp(x), math.exp(-x); return (p - q) / (p + q) end)
  G.__exp = fn1(math.exp); G.__ln = fn1(math.log); G.__log = fn1(math.log); G.__lg = fn1(function(x) return math.log(x, 10) end)
  G.__sec = fn1(function(x) return 1 / math.cos(x) end); G.__csc = fn1(function(x) return 1 / math.sin(x) end); G.__cot = fn1(function(x) return 1 / math.tan(x) end)
  G.__logb = native(function(a) return math.log(numof(a[2])) / math.log(numof(a[1])) end)
  G.__max = native(function(a) local m = numof(a[1]); for i = 2, #a do m = math.max(m, numof(a[i])) end return m end)
  G.__min = native(function(a) local m = numof(a[1]); for i = 2, #a do m = math.min(m, numof(a[i])) end return m end)
  G.__gcd = native(function(a) local x, y = toint(numof(a[1])), toint(numof(a[2])); x, y = math.abs(x), math.abs(y); while y ~= 0 do x, y = y, x % y end return x end)
  G.__deg = fn1(function(x) return x * 180 / math.pi end)
  G.e = math.exp(1)
  local function cf(fn, ...) return function(x) return numof(call_fn(fn, { x })) end end
  G.__int = native(function(a) return P.calc().nint(cf(a[1]), numof(a[2]), numof(a[3])) end)
  G.__int_indef = native(function(a) local fn = a[1]; return native(function(b) return P.calc().nint(cf(fn), 0, numof(b[1])) end) end)
  G.__lim = native(function(a) return P.calc().nlim(cf(a[1]), numof(a[2])) end)
  G.__d = native(function(a) return P.calc().nder(cf(a[1]), numof(a[2]), a[3] and toint(numof(a[3])) or 1) end)
  G.__sum = native(function(a) local acc = 0; for i = toint(numof(a[2])), toint(numof(a[3])) do acc = acc + numof(call_fn(a[1], { i })) end return acc end)
  G.__prod = native(function(a) local acc = 1; for i = toint(numof(a[2])), toint(numof(a[3])) do acc = acc * numof(call_fn(a[1], { i })) end return acc end)
  G.__floor_ = nil
end

local function jsgo(lines, o, lang)
  LANG = lang
  OUT = {}
  S = { depth = 0, steps = 0, maxsteps = tonumber(o.maxsteps) or 5000000, inp = tostring(o.input or ""), ip = 1, rnd = 12345 }
  install_globals()
  local src = table.concat(lines, "\n")
  if src:find("\\", 1, true) and P.calc().needed(src, lang) then src = P.calc().rewrite(src, lang) end
  local errmsg
  local ok, e = pcall(function()
    TK, TP = lex(src, lang), 1
    local prog = parse_program()
    local env = new_scope(nil)
    -- 大域のクラス・関数
    if lang == "java" then
      -- クラスを先に定義し、main を探して呼ぶ
      local classes = {}
      for _, st in ipairs(prog) do if st.k == "class" then classes[#classes + 1] = st end end
      for _, st in ipairs(classes) do exec(st, env) end
      local mainfn
      for i = #classes, 1, -1 do
        local c = G[classes[i].name]
        local m = c.mtab.main
        if m and m.static then mainfn = { fn = true, params = m.params, body = m.body, env = c.env, cls = c, name = "main" }; break end
      end
      if not mainfn then error("main メソッド (public static void main(String[] args)) がありません", 0) end
      call_fn(mainfn, { new_array({}) }, nil, 0)
    else
      exec_list(prog, env)
    end
  end)
  if not ok then
    if type(e) == "table" and e.exitcode then
    elseif type(e) == "table" and e.jserr then errmsg = (lang == "java" and "Exception: " or "Error: ") .. tostring(e.msg) .. (e.line and e.line > 0 and (" (" .. e.line .. " 行目)") or "")
    elseif type(e) == "table" and e.jsthrow then
      local v = e.v
      errmsg = (lang == "java" and "Exception: " or "Uncaught ") .. tostr(v) .. (e.line and e.line > 0 and (" (" .. e.line .. " 行目)") or "")
    else errmsg = tostring(e) end
  end
  return table.concat(OUT), errmsg
end

----------------------------------------------------------------------
-- 表示 (C の環境と同じ: ソースと実行結果)
----------------------------------------------------------------------
local function expand_tabs(ln)
  if not ln:find("\t", 1, true) then return ln end
  local out, col = {}, 0
  for ch in ln:gmatch("[%z\1-\127\194-\244][\128-\191]*") do
    if ch == "\t" then local k = 8 - col % 8; out[#out + 1] = string.rep(" ", k); col = col + k else out[#out + 1] = ch; col = col + 1 end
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

function M.run(lines, o, lang)
  o = o or {}
  local text, errmsg = jsgo(lines, o, lang)
  if errmsg then warn((lang == "java" and "Java: " or "JavaScript: ") .. errmsg) end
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

return M
