-- ProTeX の理系向け言語: \begin{matlab} (別名 octave)・\begin{julia}・\begin{R} (サブセット)。
-- 式は TeX の書き方: 累乗は ^、割り算は / か \frac、\sqrt{x}、\cdot \times、\pi、\le \ge \ne、論理積 \land、論理和 \lor、
-- 排他的論理和 \oplus、否定 \neg、剰余 \bmod、転置 A^{\top}、階乗 n!、絶対値 |x|。
-- 3 つの言語で、ベクトル・行列・範囲 (1:n)・関数・if/for/while を共通の木にして実行する。使うときだけ読み込まれる。
local P, esc_text, warn = ...
local M = {}
local mtype, sformat, floor = math.type, string.format, math.floor
local LANG, OUT, S
local function ishc(v) return type(v) == "table" and P.hc_mod ~= nil and P.hc_mod.is(v) end
local function perr(msg, line) error(string.format("%d 行目: %s", line or 0, msg), 0) end
local function rerr(msg, line) error({ rt = true, msg = msg, line = line }, 0) end
local function emit(s) OUT[#OUT + 1] = s end

----------------------------------------------------------------------
-- 字句
----------------------------------------------------------------------
local CMD_OP = { cdot = "*", times = "*", div = "/", le = "<=", leq = "<=", ge = ">=", geq = ">=", ne = "!=", neq = "!=",
  land = "&&", wedge = "&&", lor = "||", vee = "||", oplus = "xor", veebar = "xor", neg = "not", lnot = "not", bmod = "%mod", mod = "%mod",
  ["top"] = "top", intercal = "top", lbrace = "{", rbrace = "}" }
local SKIPCMD = { left = 1, right = 1, quad = 1, qquad = 1, displaystyle = 1, [","] = 1, [";"] = 1, [" "] = 1, [":"] = 1, ["!"] = 1 }
local OPS3 = { ["%*%"] = 1, ["%/%"] = 1, [".^'"] = nil }
local OPS2 = { ["=="] = 1, ["!="] = 1, ["~="] = 1, ["<="] = 1, [">="] = 1, ["&&"] = 1, ["||"] = 1, [".*"] = 1, ["./"] = 1, [".^"] = 1, ["+="] = 1, ["-="] = 1,
  ["*="] = 1, ["/="] = 1, ["<-"] = 1, ["->"] = 1, ["%%"] = 1, ["::"] = 1, [".'"] = 1, ["=>"] = 1 }

local function lex(src)
  local T, i, n, line = {}, 1, #src, 1
  local function add(t, v, sp) T[#T + 1] = { t = t, v = v, l = line, sp = sp } end
  local sp = false
  while i <= n do
    local c = src:sub(i, i)
    local start_sp = sp; sp = false
    if c == "\n" then add("nl", "\n"); line = line + 1; i = i + 1
    elseif c == " " or c == "\t" or c == "\r" then i = i + 1; sp = true
    elseif c == "#" or (c == "%" and LANG == "matlab" and not src:sub(i + 1, i + 1):match("[%*/%%]")) then local e = src:find("\n", i, true); i = e or (n + 1)
    elseif src:sub(i, i + 2) == "..." and LANG == "matlab" then local e = src:find("\n", i, true); line = line + 1; i = (e or n) + 1
    elseif c == '"' or (c == "'" and not (LANG == "matlab" and #T > 0 and not start_sp and (T[#T].t == "id" or T[#T].t == "num" or (T[#T].t == "op" and (T[#T].v == ")" or T[#T].v == "]" or T[#T].v == "'"))))) then
      local q, j, buf = c, i + 1, {}
      while j <= n and src:sub(j, j) ~= q do
        local ch = src:sub(j, j)
        if ch == "\\" and not (LANG == "matlab" and q == "'") then
          local nx = src:sub(j + 1, j + 1); local m = { n = "\n", t = "\t", r = "\r" }
          buf[#buf + 1] = m[nx] or nx; j = j + 2
        elseif ch == "'" and q == "'" and LANG == "matlab" and src:sub(j + 1, j + 1) == "'" then buf[#buf + 1] = "'"; j = j + 2
        else if ch == "\n" then line = line + 1 end buf[#buf + 1] = ch; j = j + 1 end
      end
      add("str", table.concat(buf), start_sp); T[#T].q = q; i = j + 1
    elseif c == "'" then add("op", "'", start_sp); i = i + 1
    elseif c == "\\" then
      local nx = src:sub(i + 1, i + 1)
      if nx:match("%a") then
        local name = src:match("^%a+", i + 1); i = i + 1 + #name
        if name == "text" or name == "mathrm" or name == "mathit" or name == "mathbf" then
          if src:sub(i, i) == "{" then local e = src:find("}", i, true); add("id", src:sub(i + 1, (e or n + 1) - 1), start_sp); i = (e or n) + 1 end
        elseif SKIPCMD[name] then
        elseif CMD_OP[name] then add("op", CMD_OP[name], start_sp)
        else add("cmd", name, start_sp) end
      elseif nx == "{" then add("op", "{", start_sp); i = i + 2
      elseif nx == "}" then add("op", "}", start_sp); i = i + 2
      elseif nx == "|" then add("op", "|", start_sp); i = i + 2
      elseif nx == "%" then add("op", "%mod", start_sp); i = i + 2
      else i = i + 2 end
    elseif c:match("%d") or (c == "." and src:sub(i + 1, i + 1):match("%d")) then
      local s = src:match("^%d*%.?%d*[eE][+-]?%d+", i) or src:match("^%d*%.?%d*", i)
      -- 1:n の 1. や、1.*x の . を、数の一部にしない
      if s:sub(-1) == "." and src:sub(i + #s, i + #s):match("[%*/%^']") then s = s:sub(1, -2) end
      local v = tonumber(s)
      i = i + #s
      if LANG == "r" and src:sub(i, i) == "L" then i = i + 1 end
      if LANG ~= "julia" then v = v + 0.0
      elseif not s:find("[%.eE]") then v = math.tointeger(v) or v end
      local iu = (LANG == "julia") and src:match("^im%f[^%w_]", i) or ((LANG ~= "julia") and src:match("^[ij]%f[^%w_]", i) and (LANG == "matlab" or src:sub(i, i) == "i") and src:sub(i, i))
      if iu then v = P.hyper().new(0, v, 0, 0, 2); i = i + #iu end
      add("num", v, start_sp)
    elseif c:match("[%a_]") then
      local s = src:match("^[%w_%.]+", i)
      if LANG ~= "r" then s = src:match("^[%w_]+", i) end
      if LANG == "julia" and src:sub(i + #s, i + #s) == "!" and src:sub(i + #s + 1, i + #s + 1) == "(" then s = s .. "!" end
      i = i + #s
      while src:sub(i, i + 1) == "_{" do
        local e = src:find("}", i + 2, true); if not e then break end
        s = s .. "_" .. src:sub(i + 2, e - 1):gsub("[^%w_]", ""); i = e + 1
      end
      add("id", s, start_sp)
    elseif c == "@" and LANG ~= "r" then i = i + 1; add("op", "@", start_sp)
    else
      local o3, o2 = src:sub(i, i + 2), src:sub(i, i + 1)
      if LANG == "r" and OPS3[o3] then add("op", o3, start_sp); i = i + 3
      elseif OPS2[o2] and not (o2 == "%%" and LANG ~= "r") and not (o2 == "->" and LANG ~= "julia") then add("op", o2, start_sp); i = i + 2
      else add("op", c, start_sp); i = i + 1 end
    end
  end
  add("eof", "<終わり>")
  return T
end

----------------------------------------------------------------------
-- 構文解析 (3 つの言語で同じ木を作る)
----------------------------------------------------------------------
local TK, TP, INMAT, INIDX, INTERN
local function peek(k) return TK[TP + (k or 0)] or TK[#TK] end
local function isop(v, k) local t = peek(k); return t.t == "op" and t.v == v end
local function isid(v, k) local t = peek(k); return t.t == "id" and t.v == v end
local function nxt() local t = TK[TP]; TP = TP + 1; return t end
local function accept(v) if isop(v) then TP = TP + 1; return true end return false end
local function expect(v) if not accept(v) then local t = peek(); perr("`" .. v .. "` が必要です (`" .. tostring(t.v == "\n" and "改行" or t.v) .. "` の所)", t.l) end end
local function skipnl() while peek().t == "nl" or isop(";") or (isop(",") and not INMAT) do TP = TP + 1 end end
local function skipnl_only() while peek().t == "nl" do TP = TP + 1 end end
local function node(k, t, ...) return { k = k, l = t and t.l or 0, ... } end

local parse_expr, parse_unary, parse_block, parse_stmt
local KW_END = { ["end"] = 1, ["endif"] = 1, ["endfor"] = 1, ["endwhile"] = 1, ["endfunction"] = 1 }

local function group_brace() expect("{"); local e = parse_expr(); expect("}"); return e end
local FUNCS = { sin = 1, cos = 1, tan = 1, arcsin = "asin", arccos = "acos", arctan = "atan", sinh = 1, cosh = 1, tanh = 1, exp = 1, ln = "log", lg = "log10", log = 1,
  max = 1, min = 1, gcd = 1, sec = 1, csc = 1, cot = 1, det = 1 }

local function parse_args(close)
  local args, names = {}, {}
  local si, sm = INIDX, INMAT
  INIDX = (close == ")" or close == "]") and (INIDX or 0) + 1 or INIDX; INMAT = false
  skipnl_only()
  while not isop(close) do
    local nm
    if peek().t == "id" and isop("=", 1) and not isop("=", 2) and LANG ~= "matlab" then nm = nxt().v; TP = TP + 1 end
    if isop(":") and (isop(",", 1) or isop(close, 1)) then TP = TP + 1; args[#args + 1] = node("colon", peek(-1))
    else args[#args + 1] = parse_expr() end
    names[#args] = nm
    skipnl_only()
    if not accept(",") then break end
    skipnl_only()
  end
  expect(close)
  INIDX, INMAT = si, sm
  return args, names
end

local function parse_matrix(close)
  local t = peek(-1)
  local si, sm = INIDX, INMAT
  INMAT = true; INIDX = nil
  local rows, row = {}, {}
  while true do
    while peek().t == "nl" and #row == 0 and #rows == 0 do TP = TP + 1 end
    if isop(close) then break end
    if isop(";") or peek().t == "nl" then
      TP = TP + 1; if #row > 0 then rows[#rows + 1] = row; row = {} end
    elseif isop(",") then TP = TP + 1
    elseif peek().t == "eof" then perr("] が閉じていません", t.l)
    elseif isid("for") and #row == 1 and LANG == "julia" then
      TP = TP + 1; local var = nxt().v; TP = TP + 1
      local coll = parse_expr()
      local cond; if isid("if") then TP = TP + 1; cond = parse_expr() end
      expect(close); INMAT, INIDX = sm, si
      return node("comp", t, row[1], var, coll, cond)
    else row[#row + 1] = parse_expr() end
  end
  if #row > 0 then rows[#rows + 1] = row end
  expect(close)
  INMAT, INIDX = sm, si
  return node("matrix", t, rows, LANG == "julia" and #rows == 1 and TK[TP - 2] and (function()
    -- Julia: [1, 2, 3] は縦ベクトル、[1 2 3] は横ベクトル。コンマがあれば縦
    local d, q = 0, TP - 2
    while q > 0 do
      local x = TK[q]
      if x.t == "op" and (x.v == "]" or x.v == ")") then d = d + 1 elseif x.t == "op" and (x.v == "[" or x.v == "(") then if d == 0 then break end d = d - 1
      elseif d == 0 and x.t == "op" and x.v == "," then return true end
      q = q - 1
    end
    return false end)() or false)
end

local function parse_params()
  local params = {}
  expect("(")
  while not isop(")") do
    local p = { name = nxt().v }
    if p.name == "..." then p.name = "..." end
    if (isop("=") ) then TP = TP + 1; p.default = parse_expr() end
    if isop("::") then TP = TP + 1; nxt() end
    params[#params + 1] = p
    if not accept(",") then break end
  end
  expect(")")
  return params
end

local function parse_primary()
  local t = peek()
  if t.t == "num" then TP = TP + 1; return node("num", t, t.v)
  elseif t.t == "str" then
    TP = TP + 1
    if LANG == "julia" and t.q == '"' and t.v:find("%$") then
      local parts, pos = {}, 1
      while true do
        local a = t.v:find("%$", pos)
        if not a then parts[#parts + 1] = { s = t.v:sub(pos) }; break end
        if a > pos then parts[#parts + 1] = { s = t.v:sub(pos, a - 1) } end
        local src2, nextpos
        if t.v:sub(a + 1, a + 1) == "(" then
          local d, k = 0, a + 1
          repeat local ch = t.v:sub(k, k); if ch == "(" then d = d + 1 elseif ch == ")" then d = d - 1 end; k = k + 1 until d == 0 or k > #t.v
          src2, nextpos = t.v:sub(a + 2, k - 2), k
        else src2 = t.v:match("^[%a_][%w_]*", a + 1) or ""; nextpos = a + 1 + #src2 end
        local sTK, sTP = TK, TP
        TK, TP = lex(src2), 1
        local e = parse_expr()
        TK, TP = sTK, sTP
        parts[#parts + 1] = { e = e }; pos = nextpos
      end
      return node("tpl", t, parts)
    end
    return node("str", t, t.v)
  elseif t.t == "cmd" then
    TP = TP + 1
    local name = t.v
    if name == "frac" or name == "dfrac" or name == "tfrac" then local a = group_brace(); local b = group_brace(); return node("bin", t, "/", a, b)
    elseif name == "sqrt" then
      local idx; if accept("[") then idx = parse_expr(); expect("]") end
      local a = group_brace()
      if idx then return node("bin", t, "^", a, node("bin", t, "/", node("num", t, 1.0), idx)) end
      return node("call", t, node("id", t, "sqrt"), { a }, {})
    elseif name == "pi" then return node("num", t, math.pi)
    elseif name == "infty" then return node("num", t, math.huge)
    elseif name == "lfloor" then local e = parse_expr(); TP = TP + 1; return node("call", t, node("id", t, "floor"), { e }, {})
    elseif name == "lceil" then local e = parse_expr(); TP = TP + 1; return node("call", t, node("id", t, "ceil"), { e }, {})
    elseif FUNCS[name] then
      local fname = (type(FUNCS[name]) == "string") and FUNCS[name] or name
      local args
      if isop("(") then TP = TP + 1; args = parse_args(")")
      elseif isop("{") then args = { group_brace() }
      else args = { parse_unary() } end
      return node("call", t, node("id", t, fname), args, {})
    end
    perr("対応していない TeX の命令です: \\" .. name, t.l)
  elseif t.t == "id" then
    TP = TP + 1
    local v = t.v
    if v == "function" and LANG == "r" then
      local params = parse_params(); skipnl_only()
      local body
      if isop("{") then TP = TP + 1; body = parse_block("}"); expect("}") else body = { k = "block", l = t.l, node("expr", t, parse_expr()) } end
      return node("func", t, params, body)
    end
    if v == "if" and LANG == "r" then
      expect("("); local c = parse_expr(); expect(")"); skipnl_only()
      local a = parse_expr()
      local save = TP; skipnl_only()
      local b
      if isid("else") then TP = TP + 1; skipnl_only(); b = parse_expr() else TP = save end
      return node("cond", t, c, a, b)
    end
    if v == "TRUE" and LANG == "r" or v == "true" and LANG == "julia" then return node("lit", t, true) end
    if v == "FALSE" and LANG == "r" or v == "false" and LANG == "julia" then return node("lit", t, false) end
    if (v == "true" or v == "false") and LANG == "matlab" then return node("lit", t, v == "true") end
    if v == "end" and INIDX then return node("endidx", t) end
    -- Julia の x -> ...
    if LANG == "julia" and isop("->") then TP = TP + 1; skipnl_only(); return node("func", t, { { name = v } }, { k = "block", l = t.l, node("expr", t, parse_expr()) }) end
    return node("id", t, v)
  elseif t.t == "op" then
    local v = t.v
    if v == "(" and LANG == "julia" then
      local d, q = 0, TP
      while TK[q] do local x = TK[q]; if x.t == "op" and x.v == "(" then d = d + 1 elseif x.t == "op" and x.v == ")" then d = d - 1; if d == 0 then break end elseif x.t == "eof" then break end q = q + 1 end
      local a = TK[q + 1]
      if a and a.t == "op" and a.v == "->" then
        local params = {}
        TP = TP + 1
        while not isop(")") do params[#params + 1] = { name = nxt().v }; if not accept(",") then break end end
        expect(")"); TP = TP + 1; skipnl_only()
        return node("func", t, params, { k = "block", l = t.l, node("expr", t, parse_expr()) })
      end
    end
    if v == "(" then
      TP = TP + 1
      local si, sm = INIDX, INMAT; INMAT = false
      local e = parse_expr()
      INIDX, INMAT = si, sm
      expect(")")
      return node("paren", t, e)
    elseif v == "[" and LANG ~= "r" then TP = TP + 1; return parse_matrix("]")
    elseif v == "@" and LANG == "matlab" then
      TP = TP + 1
      if isop("(") then
        local params = {}
        TP = TP + 1
        while not isop(")") do params[#params + 1] = { name = nxt().v }; if not accept(",") then break end end
        expect(")")
        return node("func", t, params, { k = "block", l = t.l, node("expr", t, parse_expr()) })
      end
      return node("id", t, nxt().v)
    elseif v == "\\" and LANG == "r" then
      TP = TP + 1; local params = parse_params()
      return node("func", t, params, { k = "block", l = t.l, node("expr", t, parse_expr()) })
    elseif v == "|" then
      TP = TP + 1
      local si = INMAT; INMAT = false
      local e = parse_expr()
      INMAT = si
      expect("|")
      return node("call", t, node("id", t, "abs"), { e }, {})
    elseif v == ":" and INIDX then TP = TP + 1; return node("colon", t)
    elseif v == "!" or v == "~" then perr("否定は " .. v .. " ではなく \\neg で書いてください (TeX では ! は階乗です)", t.l)
    elseif v == "||" and not t.sp then perr("|| は使えません。論理和は \\lor で書いてください", t.l)
    elseif v == "**" then perr("累乗は ** ではなく ^ で書いてください", t.l)
    end
  end
  perr("式が必要です (`" .. tostring(t.v == "\n" and "改行" or t.v) .. "` の所)", t.l)
end

local function parse_postfix()
  local n = parse_primary()
  while true do
    local t = peek()
    if t.t ~= "op" then break end
    local v = t.v
    if INMAT and t.sp and (v == "(" or v == "[" or v == "'") then break end
    if v == "(" and LANG ~= "r" or v == "(" and LANG == "r" then
      TP = TP + 1; local args, names = parse_args(")"); n = node("call", t, n, args, names)
    elseif v == "[" and LANG ~= "matlab" then
      TP = TP + 1
      if LANG == "r" and isop("[") then TP = TP + 1; local args = parse_args("]"); expect("]"); n = node("index", t, n, args)
      else local args = parse_args("]"); n = node("index", t, n, args) end
    elseif v == "'" and LANG == "matlab" or v == ".'" then TP = TP + 1; n = node("transpose", t, n)
    elseif v == "!" and not (peek(1).t == "op" and peek(1).v == "=") then TP = TP + 1; n = node("fact", t, n)
    elseif v == "$" and LANG == "r" then TP = TP + 1; n = node("member", t, n, nxt().v)
    else break end
  end
  return n
end

local function parse_power()
  local base = parse_postfix()
  local t = peek()
  if t.t == "op" and (t.v == "^" or t.v == ".^") and not (INMAT and t.sp and false) then
    TP = TP + 1
    local ex
    if isop("{") then
      -- A^{\top}: 転置
      if peek(1).t == "op" and peek(1).v == "top" and isop("}", 2) then TP = TP + 3; return node("transpose", t, base) end
      ex = group_brace()
    elseif isop("top") then TP = TP + 1; return node("transpose", t, base)
    elseif isop("-") then TP = TP + 1; ex = node("neg", t, parse_power())
    else ex = parse_postfix() end
    if isop("^") then TP = TP + 1; local ex2 = isop("{") and group_brace() or parse_postfix(); ex = node("bin", t, "^", ex, ex2) end
    return node("bin", t, t.v == ".^" and ".^" or "^", base, ex)
  end
  return base
end

local function parse_range_r()
  local a = parse_unary()
  if isop(":") and not INIDX or (isop(":") and LANG == "r") then
    local t = nxt(); local b = parse_unary(); return node("range", t, a, nil, b)
  end
  return a
end

parse_unary = function()
  local t = peek()
  if t.t == "op" then
    if t.v == "-" then TP = TP + 1; return node("neg", t, parse_unary())
    elseif t.v == "+" then TP = TP + 1; return parse_unary()
    elseif t.v == "not" then TP = TP + 1; return node("not", t, parse_unary()) end
  end
  return parse_power()
end

local function parse_mul()
  local left = (LANG == "r") and parse_range_r() or parse_unary()
  while true do
    local t = peek()
    local op = t.t == "op" and t.v or nil
    if not (op == "*" or op == "/" or op == ".*" or op == "./" or op == "%mod" or op == "%%" or op == "%*%" or op == "%/%") then
      -- TeX の省略した掛け算: 3x, 2\pi, 2(x+1)  (数のすぐあとに、空白なしで続く名前・命令・括弧)
      if left.k == "num" and not t.sp and (t.t == "id" or t.t == "cmd" or (t.t == "op" and t.v == "(")) and not INMAT then
        local right = (LANG == "r") and parse_range_r() or parse_unary()
        left = node("bin", t, "*", left, right)
        goto continue
      end
      break
    end
    if INMAT and t.sp and not peek(1).sp and false then break end
    TP = TP + 1
    local right = (LANG == "r") and parse_range_r() or parse_unary()
    left = node("bin", t, op == "%%" and "%mod" or op, left, right)
    ::continue::
  end
  return left
end
local function parse_add()
  local left = parse_mul()
  while true do
    local t = peek()
    if not (t.t == "op" and (t.v == "+" or t.v == "-")) then break end
    if INMAT and t.sp and not peek(1).sp then break end             -- [1 -2] は 2 つの要素
    TP = TP + 1
    left = node("bin", t, t.v, left, parse_mul())
  end
  return left
end
local function parse_range()
  local a = parse_add()
  if LANG ~= "r" and isop(":") and not INTERN and not (INIDX and (isop(",", 1) or isop(")", 1) or isop("]", 1))) then
    local t = nxt()
    local b = parse_add()
    if isop(":") and not (isop(",", 1) or isop(")", 1) or isop("]", 1)) then TP = TP + 1; local c = parse_add(); return node("range", t, a, b, c) end
    return node("range", t, a, nil, b)
  end
  return a
end
local function parse_cmp()
  local left = parse_range()
  local t = peek()
  if t.t == "op" and (t.v == "==" or t.v == "!=" or t.v == "~=" or t.v == "<" or t.v == ">" or t.v == "<=" or t.v == ">=") then
    TP = TP + 1
    local right = parse_range()
    return node("bin", t, t.v == "~=" and "!=" or t.v, left, right)
  end
  return left
end
local function parse_and()
  local left = parse_cmp()
  while isop("&&") or isop("&") do local t = nxt(); left = node("bin", t, "and", left, parse_cmp()) end
  return left
end
local function parse_or()
  local left = parse_and()
  while true do
    local t = peek()
    if t.t == "op" and t.v == "||" then TP = TP + 1; left = node("bin", t, "or", left, parse_and())
    elseif t.t == "op" and t.v == "xor" then TP = TP + 1; left = node("bin", t, "xor", left, parse_and())
    else break end
  end
  return left
end
parse_expr = function()
  local c = parse_or()
  if isop("?") and LANG == "julia" then
    local t = nxt()
    local si = INTERN; INTERN = true
    local a = parse_expr()
    INTERN = si
    expect(":")
    local b = parse_expr()
    return node("cond", t, c, a, b)
  end
  return c
end

-- 文 ------------------------------------------------------------------
local function at_end()
  local t = peek()
  if t.t == "eof" then return true end
  if t.t == "id" and (KW_END[t.v] or t.v == "else" or t.v == "elseif" or t.v == "catch") and LANG ~= "r" then return true end
  if t.t == "op" and t.v == "}" and LANG == "r" then return true end
  return false
end

parse_block = function(closer)
  local list = {}
  local t = peek()
  while true do
    skipnl()
    if at_end() then break end
    if closer == "}" and isop("}") then break end
    list[#list + 1] = parse_stmt()
  end
  return { k = "block", l = t.l, table.unpack(list) }
end

local function expect_end()
  local t = peek()
  if t.t == "id" and KW_END[t.v] then TP = TP + 1; return end
  perr("`end` が必要です (`" .. tostring(t.v) .. "` の所)", t.l)
end

local function parse_cond_r()
  expect("("); local c = parse_expr(); expect(")"); return c
end
local function suppressed()
  -- 文の終わり: ; があれば出力を抑える
  local sup = false
  if isop(";") then sup = true; TP = TP + 1 end
  if isop(",") then TP = TP + 1 end
  return sup
end

parse_stmt = function()
  local t = peek()
  if LANG == "matlab" and t.t == "id" and (t.v == "hold" or t.v == "grid" or t.v == "close" or t.v == "figure" or t.v == "clf" or t.v == "format" or t.v == "clc" or t.v == "clear") and (peek(1).t == "id" or peek(1).t == "nl" or isop(";", 1) or peek(1).t == "eof") then
    while peek().t ~= "nl" and peek().t ~= "eof" and not isop(";") do TP = TP + 1 end
    return node("block", t)
  end
  if t.t == "id" then
    local v = t.v
    if LANG == "r" then
      if v == "if" then
        TP = TP + 1; local c = parse_cond_r(); skipnl_only()
        local a; if isop("{") then TP = TP + 1; a = parse_block("}"); expect("}") else a = { k = "block", l = t.l, parse_stmt() } end
        local save = TP; skipnl_only()
        local b
        if isid("else") then
          TP = TP + 1; skipnl_only()
          if isid("if") then b = { k = "block", l = t.l, parse_stmt() }
          elseif isop("{") then TP = TP + 1; b = parse_block("}"); expect("}") else b = { k = "block", l = t.l, parse_stmt() } end
        else TP = save end
        return node("if", t, c, a, b)
      elseif v == "for" then
        TP = TP + 1; expect("("); local var = nxt().v
        if not isid("in") then perr("for (x in ...) の in が必要です", t.l) end
        TP = TP + 1; local coll = parse_expr(); expect(")"); skipnl_only()
        local body; if isop("{") then TP = TP + 1; body = parse_block("}"); expect("}") else body = { k = "block", l = t.l, parse_stmt() } end
        return node("for", t, var, coll, body)
      elseif v == "while" then
        TP = TP + 1; local c = parse_cond_r(); skipnl_only()
        local body; if isop("{") then TP = TP + 1; body = parse_block("}"); expect("}") else body = { k = "block", l = t.l, parse_stmt() } end
        return node("while", t, c, body)
      elseif v == "break" then TP = TP + 1; return node("break", t)
      elseif v == "next" then TP = TP + 1; return node("continue", t)
      end
    else
      if v == "function" then
        TP = TP + 1
        local outs, name = {}, nil
        if LANG == "matlab" then
          if isop("[") then
            TP = TP + 1
            while not isop("]") do if peek().t == "id" then outs[#outs + 1] = nxt().v else TP = TP + 1 end end
            TP = TP + 1; expect("=")
            name = nxt().v
          else
            local n1 = nxt().v
            if isop("=") then TP = TP + 1; outs[1] = n1; name = nxt().v else name = n1 end
          end
        else name = nxt().v end
        local params = {}
        if isop("(") then
          TP = TP + 1
          while not isop(")") do params[#params + 1] = { name = nxt().v }; if isop("=") and LANG == "julia" then TP = TP + 1; params[#params].default = parse_expr() end; if isop("::") then TP = TP + 2 end; if not accept(",") then break end end
          expect(")")
        end
        local body = parse_block()
        expect_end()
        return node("fundecl", t, name, node("func", t, params, body, outs), outs)
      elseif v == "if" then
        TP = TP + 1
        local c = parse_expr()
        local a = parse_block()
        local b
        if isid("elseif") then
          local sub = parse_stmt_elseif()
          b = { k = "block", l = t.l, sub }
        elseif isid("else") then TP = TP + 1; b = parse_block(); expect_end()
        else expect_end() end
        return node("if", t, c, a, b)
      elseif v == "for" then
        TP = TP + 1
        local paren = accept("(")
        local var = nxt().v
        if not (isid("in") or isop("=") or isop("∈")) then perr("for の in か = が必要です", t.l) end
        TP = TP + 1
        local coll = parse_expr()
        if paren then expect(")") end
        local body = parse_block(); expect_end()
        return node("for", t, var, coll, body)
      elseif v == "while" then
        TP = TP + 1; local c = parse_expr(); local body = parse_block(); expect_end()
        return node("while", t, c, body)
      elseif v == "break" then TP = TP + 1; return node("break", t)
      elseif v == "continue" then TP = TP + 1; return node("continue", t)
      elseif v == "return" then
        TP = TP + 1
        local e; if peek().t ~= "nl" and not isop(";") and peek().t ~= "eof" and not at_end() then e = parse_expr() end
        suppressed(); return node("return", t, e)
      elseif (v == "global" or v == "local") and LANG == "julia" then TP = TP + 1; return parse_stmt()
      end
    end
  end
  -- 代入・式
  -- Matlab: [a, b] = f(...)
  if LANG == "matlab" and isop("[") then
    local save = TP
    TP = TP + 1
    local names = {}
    local ok = true
    while not isop("]") do
      if peek().t == "id" then names[#names + 1] = nxt().v elseif isop(",") then TP = TP + 1 else ok = false; break end
    end
    if ok and isop("]") and isop("=", 1) and not isop("=", 2) then
      TP = TP + 2
      local e = parse_expr()
      local sup = suppressed()
      return node("multiassign", t, names, e, sup)
    end
    TP = save
  end
  local e = parse_expr()
  local tt = peek()
  if tt.t == "op" and (tt.v == "=" or tt.v == "<-" or tt.v == "+=" or tt.v == "-=" or tt.v == "*=" or tt.v == "/=") then
    TP = TP + 1
    if e.k == "paren" then perr("代入の左辺が正しくありません", tt.l) end
    local rhs = parse_expr()
    local sup = suppressed()
    if tt.v ~= "=" and tt.v ~= "<-" then rhs = node("bin", tt, tt.v:sub(1, 1), e, rhs) end
    -- Julia の f(x) = ... は関数の定義
    if LANG == "julia" and e.k == "call" and e[1].k == "id" and tt.v == "=" then
      local params = {}
      for _, a in ipairs(e[2]) do if a.k == "id" then params[#params + 1] = { name = a[1] } else perr("関数の引数が正しくありません", tt.l) end end
      return node("fundecl", t, e[1][1], node("func", t, params, { k = "block", l = t.l, node("expr", t, rhs) }, {}), {})
    end
    if e.k ~= "id" and e.k ~= "index" and not (e.k == "call" and LANG == "matlab") and e.k ~= "member" then perr("代入の左辺が変数ではありません", tt.l) end
    if e.k == "call" then e = node("index", e, e[1], e[2]) end
    return node("assign", t, e, rhs, sup)
  end
  local sup = suppressed()
  return node("expr", t, e, sup)
end

function parse_stmt_elseif()
  local t = nxt()                                  -- elseif
  local c = parse_expr()
  local a = parse_block()
  local b
  if isid("elseif") then b = { k = "block", l = t.l, parse_stmt_elseif() }
  elseif isid("else") then TP = TP + 1; b = parse_block(); expect_end()
  else expect_end() end
  return node("if", t, c, a, b)
end

----------------------------------------------------------------------
-- 値
----------------------------------------------------------------------
local function mk(r, c, d) d = d or {}; d.arr = true; d.r = r; d.c = c; return d end
local function numel(a) return a.r * a.c end
local function isarr(v) return type(v) == "table" and v.arr end
local function isfn(v) return type(v) == "table" and v.fn end
local function row(list, vec) local a = mk(1, #list); for i, x in ipairs(list) do a[i] = x end; a.vec = vec; return a end
local function col(list) local a = mk(#list, 1); for i, x in ipairs(list) do a[i] = x end; return a end
local function shortest(x) for p = 1, 17 do local s = sformat("%." .. p .. "g", x); if tonumber(s) == x then return s end end return sformat("%.17g", x) end

local fmt_scalar
fmt_scalar = function(v)
  local ty = type(v)
  if ty == "table" and ishc(v) then
    if LANG == "matlab" then return P.hc_mod.plain(v, function(x) if x == floor(x) and math.abs(x) < 1e15 then return sformat("%d", x) end return sformat("%.4f", x) end, "i", true)
    elseif LANG == "julia" then return P.hc_mod.plain(v, fmt_scalar, "im", true) end
    return P.hc_mod.plain(v, fmt_scalar, "i", false)
  end
  if ty == "string" then return v end
  if ty == "boolean" then
    if LANG == "julia" then return tostring(v) elseif LANG == "r" then return v and "TRUE" or "FALSE" end
    return v and "1" or "0"
  end
  if ty == "nil" then return "" end
  if ty ~= "number" then return tostring(v) end
  if v ~= v then return "NaN" end
  if v == math.huge then return "Inf" elseif v == -math.huge then return "-Inf" end
  if mtype(v) == "integer" then return tostring(v) end
  local integral = v == floor(v) and math.abs(v) < 1e15
  if LANG == "julia" then
    local a = math.abs(v)
    if a ~= 0 and (a >= 1e16 or a < 1e-4) then
      local s = sformat("%." .. 16 .. "e", v)
      for p = 0, 16 do local t = sformat("%." .. p .. "e", v); if tonumber(t) == v then s = t; break end end
      local m, e = s:match("^(.-)e([+-]%d+)$")
      if not m:find("%.") then m = m .. ".0" end
      return m .. "e" .. tostring(tonumber(e))
    end
    local s = shortest(v)
    if s:find("e") then s = sformat("%.17f", v):gsub("0+$", "") end
    if not s:find("%.") then s = s .. ".0" end
    return (s:gsub("%.$", ".0"))
  elseif LANG == "matlab" then
    if integral then return sformat("%d", v) end
    return sformat("%.4f", v)
  else
    if integral then return sformat("%d", v) end
    local s = sformat("%.7g", v)
    return s
  end
end

local function fmt_matlab_block(a)
  local allint = true
  for i = 1, numel(a) do local x = a[i]; if type(x) == "number" and (x ~= floor(x) or x ~= x) then allint = false end end
  local lines = {}
  local w = 0
  local cells = {}
  for i = 1, a.r do
    cells[i] = {}
    for j = 1, a.c do
      local x = a[(j - 1) * a.r + i]
      local s
      if type(x) == "number" and not allint then s = x == 0 and "0" or ((x == x and math.abs(x) ~= math.huge) and sformat("%.4f", x) or fmt_scalar(x)) else s = fmt_scalar(x) end
      cells[i][j] = s; local ln = #(s:gsub("^%-", "")); if ln > w then w = ln end
    end
  end
  w = w + 3
  for i = 1, a.r do
    local p = {}
    for j = 1, a.c do p[j] = string.rep(" ", math.max(0, w - #cells[i][j])) .. cells[i][j] end
    lines[i] = table.concat(p)
  end
  return table.concat(lines, "\n")
end
local function fmt_r_vec(a)
  local nd = 0
  local allint = true
  for i = 1, numel(a) do local x = a[i]; if type(x) == "number" and x == x and x ~= floor(x) then allint = false end end
  local strs = {}
  if not allint then
    for i = 1, numel(a) do
      local x = a[i]
      if type(x) == "number" then
        local s = fmt_scalar(x); local d = s:match("%.(%d+)$"); if d and #d > nd then nd = #d end
      end
    end
  end
  local w = 0
  for i = 1, numel(a) do
    local x = a[i]
    local s
    if type(x) == "number" and not allint and x == x and math.abs(x) ~= math.huge then s = sformat("%." .. nd .. "f", x)
    elseif type(x) == "string" then s = '"' .. x .. '"' else s = fmt_scalar(x) end
    strs[i] = s; if #s > w then w = #s end
  end
  return strs, w
end
local function fmt_value(v, top)
  if type(v) == "table" then
    if v.arr then
      if LANG == "julia" then
        if numel(v) == 0 then return "Float64[]" end
        local p = {}
        if v.r == 1 and v.c > 1 or v.c == 1 then
          for i = 1, numel(v) do p[i] = type(v[i]) == "string" and (top and v[i] or ('"' .. v[i] .. '"')) or fmt_scalar(v[i]) end
          return "[" .. table.concat(p, v.c == 1 and ", " or " ") .. "]"
        end
        local rows = {}
        for i = 1, v.r do local q = {}; for j = 1, v.c do q[j] = fmt_scalar(v[(j - 1) * v.r + i]) end; rows[i] = table.concat(q, " ") end
        return "[" .. table.concat(rows, "; ") .. "]"
      elseif LANG == "matlab" then return fmt_matlab_block(v)
      else
        if numel(v) == 0 then return "numeric(0)" end
        if v.mat or v.r > 1 and v.c > 1 then
          local strs, w = fmt_r_vec(v)
          local out = {}
          local hdr = { string.rep(" ", #sformat("[%d,]", v.r)) }
          for j = 1, v.c do local h = sformat("[,%d]", j); hdr[#hdr + 1] = string.rep(" ", math.max(0, w - #h)) .. h end
          out[1] = table.concat(hdr, " ")
          for i = 1, v.r do
            local q = { sformat("[%d,]", i) }
            for j = 1, v.c do local s = strs[(j - 1) * v.r + i]; q[#q + 1] = string.rep(" ", math.max(0, #hdr[j + 1] - #s)) .. s end
            out[#out + 1] = table.concat(q, " ")
          end
          return table.concat(out, "\n")
        end
        local strs, w = fmt_r_vec(v)
        local p, lines = {}, {}
        for i = 1, #strs do p[i] = string.rep(" ", w - #strs[i]) .. strs[i] end
        local perline = math.max(1, floor((80 - 5) / (w + 1)))
        local out = {}
        for s = 1, #p, perline do
          local seg = {}
          for k = s, math.min(#p, s + perline - 1) do seg[#seg + 1] = p[k] end
          out[#out + 1] = sformat("[%d] ", s) .. table.concat(seg, " ")
        end
        return table.concat(out, "\n")
      end
    end
    if v.fn then return "function" end
    if v.list then local p = {}; for i, x in ipairs(v.items) do p[i] = fmt_value(x) end return table.concat(p, " ") end
  end
  if type(v) == "string" and not top and LANG == "r" then return '[1] "' .. v .. '"' end
  if LANG == "r" and not top then return "[1] " .. fmt_scalar(v) end
  return fmt_scalar(v)
end

----------------------------------------------------------------------
-- 配列の計算
----------------------------------------------------------------------
local function tonum(v, line)
  if type(v) == "number" then return v end
  if ishc(v) then return v end
  if type(v) == "boolean" then return v and (LANG == "julia" and 1 or 1.0) or (LANG == "julia" and 0 or 0.0) end
  rerr("数として使えない値です: " .. tostring(type(v) == "string" and '"' .. v .. '"' or v), line)
end
local function floormod(x, y, line)
  if y == 0 then if mtype(x) == "integer" and mtype(y) == "integer" then rerr("0 での剰余", line) end return 0 / 0 end
  if mtype(x) == "integer" and mtype(y) == "integer" then return x - (x // y) * y end
  return x - floor(x / y) * y
end
local function powop(x, y)
  if mtype(x) == "integer" and mtype(y) == "integer" and y >= 0 then local r = 1; for _ = 1, y do r = r * x end return r end
  if x < 0 and y ~= floor(y) then return 0 / 0 end
  return (x + 0.0) ^ y
end
local function pw(x, y)
  if ishc(x) or ishc(y) then return x ^ y end
  if type(x) == "number" and type(y) == "number" and x < 0 and y ~= floor(y) and LANG ~= "r" then return P.hyper().new(x, 0, 0, 0, 2) ^ y end
  return powop(x, y)
end
local SC = {
  ["+"] = function(a, b, l) return tonum(a, l) + tonum(b, l) end, ["-"] = function(a, b, l) return tonum(a, l) - tonum(b, l) end,
  ["*"] = function(a, b, l) return tonum(a, l) * tonum(b, l) end, [".*"] = function(a, b, l) return tonum(a, l) * tonum(b, l) end,
  ["/"] = function(a, b, l) a, b = tonum(a, l), tonum(b, l); return a / b end, ["./"] = function(a, b, l) a, b = tonum(a, l), tonum(b, l); return a / b end,
  ["^"] = function(a, b, l) return pw(tonum(a, l), tonum(b, l)) end, [".^"] = function(a, b, l) return pw(tonum(a, l), tonum(b, l)) end,
  ["%mod"] = function(a, b, l) return floormod(tonum(a, l), tonum(b, l), l) end,
  ["%/%"] = function(a, b, l) a, b = tonum(a, l), tonum(b, l); return floor(a / b) end,
  ["=="] = function(a, b) return a == b end, ["!="] = function(a, b) return a ~= b end,
  ["<"] = function(a, b, l) if type(a) == "string" and type(b) == "string" then return a < b end return tonum(a, l) < tonum(b, l) end,
  [">"] = function(a, b, l) if type(a) == "string" and type(b) == "string" then return a > b end return tonum(a, l) > tonum(b, l) end,
  ["<="] = function(a, b, l) return tonum(a, l) <= tonum(b, l) end, [">="] = function(a, b, l) return tonum(a, l) >= tonum(b, l) end,
  ["and"] = function(a, b) return (a ~= false and a ~= 0) and (b ~= false and b ~= 0) end,
  ["or"] = function(a, b) return (a ~= false and a ~= 0) or (b ~= false and b ~= 0) end,
  ["xor"] = function(a, b) return ((a ~= false and a ~= 0) ~= (b ~= false and b ~= 0)) end,
}
local function broadcast(f, a, b, line)
  local aa, ba = isarr(a), isarr(b)
  if not aa and not ba then return f(a, b, line) end
  if aa and not ba then local r = mk(a.r, a.c); r.vec, r.mat = a.vec, a.mat; for i = 1, numel(a) do r[i] = f(a[i], b, line) end return r end
  if ba and not aa then local r = mk(b.r, b.c); r.vec, r.mat = b.vec, b.mat; for i = 1, numel(b) do r[i] = f(a, b[i], line) end return r end
  if a.r == b.r and a.c == b.c then local r = mk(a.r, a.c); r.vec, r.mat = a.vec, a.mat; for i = 1, numel(a) do r[i] = f(a[i], b[i], line) end return r end
  if numel(a) == 1 then return broadcast(f, a[1], b, line) end
  if numel(b) == 1 then return broadcast(f, a, b[1], line) end
  if (a.c == 1 and b.r == 1) or (a.r == 1 and b.c == 1) then
    local R, C = math.max(a.r, b.r), math.max(a.c, b.c)
    local r = mk(R, C)
    for j = 1, C do for i = 1, R do
      local x = a[((a.c == 1 and 1 or j) - 1) * a.r + (a.r == 1 and 1 or i)]
      local y = b[((b.c == 1 and 1 or j) - 1) * b.r + (b.r == 1 and 1 or i)]
      r[(j - 1) * R + i] = f(x, y, line)
    end end
    return r
  end
  if LANG == "r" and (numel(a) % numel(b) == 0 or numel(b) % numel(a) == 0) then          -- R の循環
    local n = math.max(numel(a), numel(b)); local r = mk(1, n)
    for i = 1, n do r[i] = f(a[(i - 1) % numel(a) + 1], b[(i - 1) % numel(b) + 1], line) end
    return r
  end
  rerr(string.format("配列の大きさが合いません (%d×%d と %d×%d)", a.r, a.c, b.r, b.c), line)
end
local function matmul(a, b, line)
  if a.c ~= b.r then rerr(string.format("行列の積の大きさが合いません (%d×%d と %d×%d)", a.r, a.c, b.r, b.c), line) end
  local r = mk(a.r, b.c)
  for i = 1, a.r do for j = 1, b.c do
    local s = 0
    for k = 1, a.c do s = s + a[(k - 1) * a.r + i] * b[(j - 1) * b.r + k] end
    r[(j - 1) * a.r + i] = s
  end end
  return r
end
local function transpose(a)
  if not isarr(a) then return a end
  local r = mk(a.c, a.r); r.vec, r.mat = a.vec, a.mat
  for i = 1, a.r do for j = 1, a.c do r[(i - 1) * a.c + j] = a[(j - 1) * a.r + i] end end
  return r
end
local function identity(n) local r = mk(n, n); for i = 1, n * n do r[i] = 0.0 end for i = 1, n do r[(i - 1) * n + i] = 1.0 end return r end
local function binop(op, a, b, line)
  if op == "*" and isarr(a) and isarr(b) and numel(a) > 1 and numel(b) > 1 and LANG ~= "r" then return matmul(a, b, line) end
  if op == "%*%" then return matmul(isarr(a) and a or row({ a }), isarr(b) and b or col({ b }), line) end
  if op == "^" and isarr(a) and LANG ~= "r" and a.r == a.c and a.r > 1 and not isarr(b) and b == floor(b) and b >= 0 then
    local r = identity(a.r); for _ = 1, b do r = matmul(r, a, line) end return r
  end
  if op == "/" and isarr(b) and numel(b) > 1 then rerr("行列の割り算には対応していません (要素ごとは ./)", line) end
  if op == "+" and (type(a) == "string" or type(b) == "string") then rerr("文字列の連結に + は使えません", line) end
  local f = SC[op]
  if not f then rerr("演算子に対応していません: " .. op, line) end
  return broadcast(f, a, b, line)
end
local function mapf(f, v, line)
  if isarr(v) then local r = mk(v.r, v.c); r.vec, r.mat = v.vec, v.mat; for i = 1, numel(v) do r[i] = f(tonum(v[i], line)) end return r end
  return f(tonum(v, line))
end
local function seq_range(a, s, b, line)
  a, s, b = tonum(a, line), tonum(s or 1, line), tonum(b, line)
  if s == 0 then rerr("範囲の刻みが 0 です", line) end
  local list = {}
  local n = floor((b - a) / s + 1e-10)
  for k = 0, n do list[#list + 1] = a + k * s end
  if LANG == "julia" and mtype(a) == "integer" and mtype(s) == "integer" then else
    if LANG ~= "julia" then for i, x in ipairs(list) do list[i] = x + 0.0 end end
  end
  local r = row(list, true)
  return r
end

-- 添字 -----------------------------------------------------------------
local COLON = {}
local function idx_list(ix, n, line)
  -- 添字 (数・配列・論理配列・COLON) → 1 から n の整数の並び
  if ix == COLON then local l = {}; for i = 1, n do l[i] = i end return l end
  if isarr(ix) then
    local l = {}
    if type(ix[1]) == "boolean" then for i = 1, numel(ix) do if ix[i] then l[#l + 1] = i end end return l end
    if LANG == "r" then
      local neg = false
      for i = 1, numel(ix) do if tonum(ix[i]) < 0 then neg = true end end
      if neg then
        local ex = {}; for i = 1, numel(ix) do ex[-tonum(ix[i])] = true end
        for i = 1, n do if not ex[i] then l[#l + 1] = i end end
        return l
      end
    end
    for i = 1, numel(ix) do l[i] = math.tointeger(tonum(ix[i], line)) or rerr("添字が整数ではありません", line) end
    return l
  end
  if type(ix) == "boolean" then return ix and { 1 } or {} end
  local k = math.tointeger(tonum(ix, line))
  if not k then rerr("添字が整数ではありません", line) end
  if LANG == "r" and k < 0 then local l = {}; for i = 1, n do if i ~= -k then l[#l + 1] = i end end return l end
  return { k }
end
local function get_index(base, args, line)
  if type(base) == "string" then return base end
  if not isarr(base) then
    if type(base) == "table" and base.list then local k = tonum(args[1]); return base.items[math.tointeger(k)] end
    if not isarr(base) and #args == 1 and (args[1] == 1 or args[1] == 1.0) then return base end
    rerr("添字を付けられない値です", line)
  end
  local n = numel(base)
  if #args == 1 then
    local ix = args[1]
    local l = idx_list(ix, n, line)
    for _, k in ipairs(l) do if k < 1 or k > n then rerr(string.format("添字が範囲外です (%d、長さ %d)", k, n), line) end end
    if not isarr(ix) and ix ~= COLON and type(ix) ~= "boolean" then return base[l[1]] end
    local r
    if ix == COLON then r = mk(n, 1) elseif base.r == 1 or base.c == 1 and base.r > 1 and false then r = mk(1, #l) elseif base.c == 1 then r = mk(#l, 1)
    elseif isarr(ix) and ix.c == 1 and ix.r > 1 then r = mk(#l, 1) else r = mk(1, #l) end
    if LANG == "r" and base.r == 1 then r = mk(1, #l) end
    r.vec = base.vec
    for i, k in ipairs(l) do r[i] = base[k] end
    return r
  elseif #args == 2 then
    local rl, cl = idx_list(args[1], base.r, line), idx_list(args[2], base.c, line)
    for _, k in ipairs(rl) do if k < 1 or k > base.r then rerr("行の添字が範囲外です", line) end end
    for _, k in ipairs(cl) do if k < 1 or k > base.c then rerr("列の添字が範囲外です", line) end end
    if #rl == 1 and #cl == 1 and not isarr(args[1]) and not isarr(args[2]) then return base[(cl[1] - 1) * base.r + rl[1]] end
    local r = mk(#rl, #cl); r.mat = base.mat
    for j, cj in ipairs(cl) do for i, ri in ipairs(rl) do r[(j - 1) * #rl + i] = base[(cj - 1) * base.r + ri] end end
    return r
  end
  rerr("3 次元以上の添字には対応していません", line)
end
local function set_index(base, args, val, line)
  if not isarr(base) then rerr("添字では代入できません", line) end
  local function setone(k, v)
    if k > numel(base) then
      if base.r > 1 and base.c > 1 then rerr("添字が範囲外です", line) end
      local n = numel(base)
      for q = n + 1, k do base[q] = 0.0 end
      if base.c == 1 and base.r >= 1 and not (base.r == 1) then base.r = k else base.c = k; base.r = 1 end
    end
    if k < 1 then rerr("添字は 1 以上です", line) end
    base[k] = v
  end
  if #args == 1 then
    local l = idx_list(args[1], numel(base), line)
    if isarr(val) then if numel(val) ~= #l then rerr("代入する個数が合いません", line) end for i, k in ipairs(l) do setone(k, val[i]) end
    else for _, k in ipairs(l) do setone(k, val) end end
  else
    local rl, cl = idx_list(args[1], base.r, line), idx_list(args[2], base.c, line)
    if base.r < (rl[#rl] or 0) or base.c < (cl[#cl] or 0) then
      local R, C = math.max(base.r, rl[#rl] or 0), math.max(base.c, cl[#cl] or 0)
      local nb = mk(R, C); for i = 1, R * C do nb[i] = 0.0 end
      for j = 1, base.c do for i = 1, base.r do nb[(j - 1) * R + i] = base[(j - 1) * base.r + i] end end
      for k = 1, R * C do base[k] = nb[k] end; base.r, base.c = R, C
    end
    local q = 0
    for _, cj in ipairs(cl) do for _, ri in ipairs(rl) do
      q = q + 1
      base[(cj - 1) * base.r + ri] = isarr(val) and val[q] or val
    end end
  end
end

----------------------------------------------------------------------
-- 評価
----------------------------------------------------------------------
local ev, exec, call_fn, vals
local G
local function new_env(parent) return { vars = {}, parent = parent } end
local function lookup(env, name)
  local e = env
  while e do local v = e.vars[name]; if v ~= nil then return v, e end e = e.parent end
end
local function truth(v, line)
  if isarr(v) then
    if numel(v) == 0 then rerr("条件が空です", line) end
    for i = 1, numel(v) do if v[i] == false or v[i] == 0 then return false end end
    return true
  end
  if type(v) == "boolean" then return v end
  if type(v) == "number" then return v ~= 0 end
  rerr("条件が真偽値ではありません", line)
end

local function ret(v) return { ret = true, v = v } end
call_fn = function(fn, args, names, line)
  if type(fn) == "function" then return fn(args, names or {}, line) end
  if not isfn(fn) then rerr("関数ではありません", line) end
  if fn.native then return fn.native(args, names or {}, line) end
  local env = new_env(fn.env)
  local used = {}
  local ps = fn.params
  for i, p in ipairs(ps) do
    local v
    if names and names[i] == nil then end
    v = args[i]
    if names then for k = 1, #args do if names[k] == p.name then v = args[k] end end end
    if v == nil and p.default then v = ev(p.default, env) end
    if v == nil and LANG == "r" then v = nil end
    env.vars[p.name] = v
  end
  if #ps == 0 or true then env.vars["..."] = nil end
  S.depth = S.depth + 1
  if S.depth > 400 then S.depth = 0; rerr("再帰が深すぎます", line) end
  local sig, val = exec(fn.body, env, true)
  S.depth = S.depth - 1
  if sig == "return" then return val end
  if fn.outs and #fn.outs > 0 then
    if #fn.outs == 1 then return env.vars[fn.outs[1]] end
    local multi = { multi = true }
    for i, o in ipairs(fn.outs) do multi[i] = env.vars[o] end
    return multi
  end
  return val                                       -- Julia と R: 最後の式の値
end

ev = function(n, env)
  local k = n.k
  if k == "num" or k == "str" or k == "lit" then return n[1]
  elseif k == "id" then
    local name = n[1]
    local v = lookup(env, name)
    if v ~= nil then return v end
    local g = G[name]
    if g ~= nil then return g end
    if LANG == "matlab" and (name == "i" or name == "j") then rerr("虚数単位には対応していません", n.l) end
    rerr("未定義の名前: " .. name, n.l)
  elseif k == "paren" then return ev(n[1], env)
  elseif k == "cond" then if truth(ev(n[1], env), n.l) then return ev(n[2], env) end if n[3] then return ev(n[3], env) end return nil
  elseif k == "tpl" then
    local out = {}
    for _, p in ipairs(n[1]) do out[#out + 1] = p.s or fmt_value(ev(p.e, env), true) end
    return table.concat(out)
  elseif k == "comp" then
    local coll = ev(n[3], env); local out = {}
    for _, it in ipairs(vals(coll)) do
      local e2 = new_env(env); e2.vars[n[2]] = it
      if not n[4] or truth(ev(n[4], e2), n.l) then out[#out + 1] = ev(n[1], e2) end
    end
    return col(out)
  elseif k == "colon" then return COLON
  elseif k == "endidx" then
    local ctx = env.endctx
    if not ctx then rerr("end は添字の中でだけ使えます", n.l) end
    return ctx
  elseif k == "matrix" then
    local rows = n[1]
    if #rows == 0 then return mk(0, 0) end
    local rmats = {}
    for i, rw in ipairs(rows) do
      local parts = {}
      for j, e in ipairs(rw) do parts[j] = ev(e, env) end
      -- 横に連結
      local h, total = 0, 0
      local blocks = {}
      for _, p in ipairs(parts) do
        if isarr(p) then blocks[#blocks + 1] = p; if p.r > h then h = p.r end; total = total + p.c
        else blocks[#blocks + 1] = mk(1, 1, { p }); if h < 1 then h = 1 end; total = total + 1 end
      end
      local m = mk(h, total)
      local cc = 0
      for _, b in ipairs(blocks) do
        if b.r ~= h and b.r ~= 0 then rerr("行の高さが合いません", n.l) end
        for j = 1, b.c do cc = cc + 1; for ii = 1, b.r do m[(cc - 1) * h + ii] = b[(j - 1) * b.r + ii] end end
      end
      rmats[i] = m
    end
    if #rmats == 1 then
      local m = rmats[1]
      if n[2] then local c = mk(numel(m), 1); for i = 1, numel(m) do c[i] = m[i] end return c end
      return m
    end
    local w = rmats[1].c
    local R = 0
    for _, m in ipairs(rmats) do if m.c ~= w then rerr("列の数が合いません", n.l) end R = R + m.r end
    local out = mk(R, w)
    local ro = 0
    for _, m in ipairs(rmats) do
      for j = 1, w do for ii = 1, m.r do out[(j - 1) * R + ro + ii] = m[(j - 1) * m.r + ii] end end
      ro = ro + m.r
    end
    return out
  elseif k == "range" then
    local a = ev(n[1], env); local s = n[2] and ev(n[2], env); local b = ev(n[3], env)
    return seq_range(a, s, b, n.l)
  elseif k == "func" then return { fn = true, params = n[1], body = n[2], env = env, outs = n[3] }
  elseif k == "bin" then
    local op = n[1]
    if op == "and" or op == "or" then
      local a = ev(n[2], env)
      if not isarr(a) then
        local at = (a ~= false and a ~= 0)
        if op == "and" and not at then return false elseif op == "or" and at then return true end
        local b = ev(n[3], env)
        if isarr(b) then return broadcast(SC[op], a, b, n.l) end
        return (b ~= false and b ~= 0)
      end
      return broadcast(SC[op], a, ev(n[3], env), n.l)
    end
    return binop(op, ev(n[2], env), ev(n[3], env), n.l)
  elseif k == "neg" then local v = ev(n[1], env); return isarr(v) and mapf(function(x) return -x end, v, n.l) or -tonum(v, n.l)
  elseif k == "not" then
    local v = ev(n[1], env)
    if isarr(v) then local r = mk(v.r, v.c); for i = 1, numel(v) do r[i] = not (v[i] ~= false and v[i] ~= 0) end return r end
    return not (v ~= false and v ~= 0)
  elseif k == "fact" then
    local v = ev(n[1], env)
    local function fa(x) x = math.tointeger(tonum(x, n.l)); if not x or x < 0 then rerr("階乗は 0 以上の整数にだけ使えます", n.l) end
      if x > 20 then local f = 1.0; for i = 2, x do f = f * i end return f end
      local r = 1; for i = 2, x do r = r * i end return LANG == "julia" and r or r + 0.0 end
    return isarr(v) and mapf(fa, v, n.l) or fa(v)
  elseif k == "transpose" then return transpose(ev(n[1], env))
  elseif k == "call" or k == "index" then
    local callee = n[1]
    local fnv
    if callee.k == "id" then
      fnv = lookup(env, callee[1]); if fnv == nil then fnv = G[callee[1]] end
      if fnv == nil then rerr("未定義の名前: " .. callee[1], n.l) end
    else fnv = ev(callee, env) end
    local argn = n[2]
    -- 呼び出し (関数) か、添字か
    if isfn(fnv) or type(fnv) == "function" then
      local av, names = {}, {}
      for i, a in ipairs(argn) do av[i] = ev(a, env) end
      if n[3] then for i, nm in pairs(n[3]) do names[i] = nm end end
      return call_fn(fnv, av, names, n.l)
    end
    local av = {}
    local base = fnv
    for i, a in ipairs(argn) do
      local e2 = new_env(env)
      local total = isarr(base) and (#argn == 1 and numel(base) or (i == 1 and base.r or base.c)) or 1
      e2.endctx = total
      e2.vars = setmetatable({}, { __index = function() return nil end })
      av[i] = ev(a, setmetatable({ vars = {}, parent = env, endctx = total }, nil))
    end
    return get_index(base, av, n.l)
  elseif k == "member" then
    local o = ev(n[1], env)
    if type(o) == "table" and o.list then for i, nm in ipairs(o.names) do if nm == n[2] then return o.items[i] end end end
    rerr("メンバが見つかりません: " .. n[2], n.l)
  end
  rerr("内部エラー: 未対応の式 " .. tostring(k), n.l)
end

local function show(name, v)
  if LANG == "matlab" then
    if isarr(v) and numel(v) ~= 1 then emit(name .. " =\n\n" .. fmt_value(v, true) .. "\n\n")
    else emit(name .. " = " .. fmt_value(isarr(v) and v[1] or v, true) .. "\n") end
  elseif LANG == "r" then emit(fmt_value(v) .. "\n") end
end

local function assign_target(target, val, env)
  if target.k == "id" then
    local name = target[1]
    local _, e = lookup(env, name)
    -- 関数の中では、外の変数に代入せず、局所の変数を作る (R の <-、Julia・Matlab のふつうの規則)
    if LANG == "julia" and e and e ~= env and e.parent == nil then e.vars[name] = val else env.vars[name] = val end
  elseif target.k == "index" then
    local bnode = target[1]
    local base
    if bnode.k == "id" and lookup(env, bnode[1]) == nil and G[bnode[1]] == nil then base = nil else base = ev(bnode, env) end
    local av = {}
    for i, a in ipairs(target[2]) do av[i] = ev(a, setmetatable({ vars = {}, parent = env, endctx = isarr(base) and numel(base) or 1 }, nil)) end
    if not isarr(base) then base = mk(1, 0); if bnode.k == "id" then env.vars[bnode[1]] = base end end
    -- 値渡し (コピーしてから書き換える)
    if bnode.k == "id" then
      local cp = mk(base.r, base.c); cp.vec, cp.mat = base.vec, base.mat
      for i = 1, numel(base) do cp[i] = base[i] end
      set_index(cp, av, val, target.l)
      local _, e = lookup(env, bnode[1]); (e or env).vars[bnode[1]] = cp
    else set_index(base, av, val, target.l) end
  elseif target.k == "member" then rerr("メンバへの代入には対応していません", target.l)
  end
end

exec = function(n, env, infn)
  local k = n.k
  S.steps = S.steps + 1
  if S.steps > S.maxsteps then rerr("実行が長すぎます (無限ループかもしれません)", n.l) end
  if k == "block" then
    local sig, val
    for _, st in ipairs(n) do
      sig, val = exec(st, env, infn)
      if sig then return sig, val end
    end
    return nil, val
  elseif k == "expr" then
    local v = ev(n[1], env)
    if (LANG == "matlab" and not n[2] and not infn and v ~= nil) then
      if not (n[1].k == "call" and (v == nil)) then show("ans", v); env.vars.ans = v end
    elseif LANG == "r" and not infn and v ~= nil and not S.invisible and n[1].k ~= "call" or (LANG == "r" and not infn and n[1].k == "call" and v ~= nil and not S.invisible) then
      emit(fmt_value(v) .. "\n")
    end
    S.invisible = false
    return nil, v
  elseif k == "assign" then
    local v = ev(n[2], env)
    if type(v) == "table" and v.multi then v = v[1] end
    if isarr(v) and n[2].k ~= "matrix" and n[2].k ~= "call" and n[2].k ~= "range" and n[2].k ~= "bin" then
      local cp = mk(v.r, v.c); cp.vec, cp.mat = v.vec, v.mat; for i = 1, numel(v) do cp[i] = v[i] end; v = cp
    end
    assign_target(n[1], v, env)
    if not n[3] and LANG == "matlab" and not infn and n[1].k == "id" then show(n[1][1], v)
    elseif not n[3] and LANG == "matlab" and not infn and n[1].k == "index" and n[1][1].k == "id" then show(n[1][1][1], lookup(env, n[1][1][1])) end
    return nil, v
  elseif k == "multiassign" then
    local v = ev(n[2], env)
    for i, nm in ipairs(n[1]) do
      local x = type(v) == "table" and v.multi and v[i] or (i == 1 and v or nil)
      if x == nil then rerr("戻り値の数が足りません", n.l) end
      env.vars[nm] = x
      if not n[3] and not infn then show(nm, x) end
    end
  elseif k == "fundecl" then
    local f = n[2]
    local fv = { fn = true, params = f[1], body = f[2], env = env, outs = f[3], name = n[1] }
    env.vars[n[1]] = fv
    -- 同じ階層の関数は、あとで定義するものも呼べるように、大域にも置く
    if env.parent == nil then G[n[1]] = fv end
  elseif k == "if" then
    if truth(ev(n[1], env), n.l) then return exec(n[2], env, infn) elseif n[3] then return exec(n[3], env, infn) end
  elseif k == "while" then
    while truth(ev(n[1], env), n.l) do
      local sig, val = exec(n[2], env, infn)
      if sig == "break" then break elseif sig == "return" then return sig, val end
    end
  elseif k == "for" then
    local coll = ev(n[2], env)
    local items = {}
    if isarr(coll) then
      if coll.r > 1 and coll.c > 1 and LANG == "matlab" then for j = 1, coll.c do local c = mk(coll.r, 1); for i = 1, coll.r do c[i] = coll[(j - 1) * coll.r + i] end items[#items + 1] = c end
      else for i = 1, numel(coll) do items[i] = coll[i] end end
    elseif type(coll) == "table" and coll.list then items = coll.items
    else items = { coll } end
    for _, it in ipairs(items) do
      env.vars[n[1]] = it
      local sig, val = exec(n[3], env, infn)
      if sig == "break" then break elseif sig == "return" then return sig, val end
    end
  elseif k == "return" then return "return", n[1] and ev(n[1], env) or nil
  elseif k == "break" then return "break"
  elseif k == "continue" then return "continue"
  end
  return nil
end

----------------------------------------------------------------------
-- 組込み関数
----------------------------------------------------------------------
vals = function(v) if isarr(v) then local t = {}; for i = 1, numel(v) do t[i] = v[i] end return t end return { v } end
local function flat_args(args) local t = {}; for _, a in ipairs(args) do for _, x in ipairs(vals(a)) do t[#t + 1] = x end end return t end
local function cfmt(fmt, list, cycle)
  local out, ai = {}, 1
  local function once()
    local i, n = 1, #fmt
    local used = false
    while i <= n do
      local j = fmt:find("%", i, true)
      if not j then out[#out + 1] = fmt:sub(i); break end
      if j > i then out[#out + 1] = fmt:sub(i, j - 1) end
      local flags, width, prec, conv, e = fmt:match("^([-+ #0]*)(%d*)(%.?%d*)([a-zA-Z%%])()", j + 1)
      if not conv then error({ rt = true, msg = "書式が正しくありません" }, 0) end
      i = e
      if conv == "%" then out[#out + 1] = "%"
      else
        local v = list[ai]; ai = ai + 1; used = true
        if conv == "d" or conv == "i" then
          if v == nil then v = 0 end
          local x = tonum(v); if x ~= floor(x) then out[#out + 1] = sformat("%" .. flags .. width .. (prec ~= "" and prec or "") .. "f", x) else out[#out + 1] = sformat("%" .. flags .. width .. "d", floor(x)) end
        elseif conv == "f" or conv == "e" or conv == "E" or conv == "g" or conv == "G" then out[#out + 1] = sformat("%" .. flags .. width .. prec .. conv, tonum(v == nil and 0 or v) + 0.0)
        elseif conv == "s" then out[#out + 1] = sformat("%" .. flags .. width .. "s", v == nil and "" or fmt_scalar(v))
        elseif conv == "x" or conv == "X" or conv == "o" then out[#out + 1] = sformat("%" .. flags .. width .. conv, floor(tonum(v)))
        else error({ rt = true, msg = "書式の変換 %" .. conv .. " には対応していません" }, 0) end
      end
    end
    return used
  end
  once()
  if cycle then while ai <= #list do if not once() then break end end end
  return table.concat(out)
end

local function hcwrap_apply(nm, hn, a, n, l, o)
  local x = a[1]
  local hf = P.hyper()[hn]
  if ishc(x) then return hf(x) end
  local r = mk(x.r, x.c)
  for i = 1, numel(x) do r[i] = ishc(x[i]) and hf(x[i]) or o({ x[i] }, n, l) end
  return r
end

local function install()
  G = {}
  G.pi = math.pi; G.Inf = math.huge; G.inf = math.huge; G.NaN = 0 / 0; G.nan = 0 / 0; G.NA = 0 / 0
  if LANG == "matlab" then G.eps = 2.220446049250313e-16 end
  if LANG == "julia" then G["π"] = math.pi; G.ℯ = math.exp(1); G.Float64 = nil end
  G.e = (LANG == "matlab" or LANG == "julia") and math.exp(1) or nil
  local function def(names, f) for nm in names:gmatch("%S+") do G[nm] = f end end
  local function unary(names, f) def(names, function(a, _, l) return mapf(f, a[1], l) end) end
  unary("sqrt", function(x) if x < 0 then if LANG == "julia" then rerr("sqrt に負の数は使えません") end return 0 / 0 end return math.sqrt(x) end)
  unary("sin", math.sin); unary("cos", math.cos); unary("tan", math.tan); unary("asin", math.asin); unary("acos", math.acos); unary("atan", math.atan)
  unary("sinh", function(x) return (math.exp(x) - math.exp(-x)) / 2 end); unary("cosh", function(x) return (math.exp(x) + math.exp(-x)) / 2 end)
  unary("tanh", function(x) local p, q = math.exp(x), math.exp(-x); return (p - q) / (p + q) end)
  unary("sec", function(x) return 1 / math.cos(x) end); unary("csc", function(x) return 1 / math.sin(x) end); unary("cot", function(x) return 1 / math.tan(x) end)
  unary("exp", math.exp); unary("log10", function(x) return math.log(x, 10) end); unary("log2", function(x) return math.log(x, 2) end)
  unary("abs", function(x) return x < 0 and -x or x end)
  unary("floor", function(x) local r = floor(x); return LANG == "julia" and (math.tointeger(r) or r) or r + 0.0 end)
  unary("ceil", function(x) local r = math.ceil(x); return LANG == "julia" and (math.tointeger(r) or r) or r + 0.0 end)
  unary("fix trunc", function(x) local r = x >= 0 and floor(x) or math.ceil(x); return LANG == "julia" and (math.tointeger(r) or r) or r + 0.0 end)
  G.round = function(a, names, l)
    local d = a[2] and tonum(a[2]) or 0
    local m = 10 ^ d
    return mapf(function(x) local r = floor(x * m + 0.5) / m; if d == 0 and LANG == "julia" then return math.tointeger(r) or r end return r end, a[1], l)
  end
  G.log = function(a, _, l)
    if a[2] then return mapf(function(x) return math.log(x) / math.log(tonum(a[2])) end, a[1], l) end
    return mapf(math.log, a[1], l)
  end
  G.atan2 = function(a, _, l) return math.atan(tonum(a[1]), tonum(a[2])) end
  G.mod = function(a, _, l) return broadcast(SC["%mod"], a[1], a[2], l) end
  G.rem = function(a, _, l) return broadcast(function(x, y) return math.fmod(tonum(x), tonum(y)) end, a[1], a[2], l) end
  G.sign = function(a, _, l) return mapf(function(x) return x > 0 and 1 or (x < 0 and -1 or 0) end, a[1], l) end
  G.hypot = function(a) return math.sqrt(tonum(a[1]) ^ 2 + tonum(a[2]) ^ 2) end
  G.div = function(a, _, l) return broadcast(function(x, y) return floor(tonum(x) / tonum(y)) end, a[1], a[2], l) end
  G.gcd = function(a) local x, y = floor(math.abs(tonum(a[1]))), floor(math.abs(tonum(a[2]))); while y ~= 0 do x, y = y, x % y end return x end
  G.factorial = function(a, _, l) return mapf(function(x) local r = 1; for i = 2, floor(x) do r = r * i end return r end, a[1], l) end
  local function reduce(f, init)
    return function(a, _, l)
      local v = a[1]
      if isarr(v) and v.r > 1 and v.c > 1 and LANG ~= "r" then
        local r = mk(1, v.c)
        for j = 1, v.c do local acc = init; for i = 1, v.r do acc = f(acc, tonum(v[(j - 1) * v.r + i])) end r[j] = acc end
        return r
      end
      local acc = init
      for _, x in ipairs(flat_args(a)) do if type(x) ~= "table" then acc = f(acc, tonum(x, l)) end end
      return acc
    end
  end
  G.sum = reduce(function(x, y) return x + y end, LANG == "julia" and 0 or 0.0)
  G.prod = reduce(function(x, y) return x * y end, LANG == "julia" and 1 or 1.0)
  G.mean = function(a, _, l) local t = flat_args({ a[1] }); local s = 0.0; for _, x in ipairs(t) do s = s + tonum(x, l) end return s / #t end
  G.median = function(a) local t = {}; for i, x in ipairs(flat_args({ a[1] })) do t[i] = tonum(x) end table.sort(t); local n = #t; if n % 2 == 1 then return t[(n + 1) // 2] end return (t[n // 2] + t[n // 2 + 1]) / 2 end
  local function variance(a)
    local t = flat_args({ a[1] }); local n = #t; local m = G.mean({ a[1] }); local s = 0.0
    for _, x in ipairs(t) do s = s + (tonum(x) - m) ^ 2 end
    return s / (n - 1)
  end
  G.var = function(a) return variance(a) end
  G.std = function(a) return math.sqrt(variance(a)) end
  G.sd = G.std
  local function ext(cmp)
    return function(a, _, l)
      if #a == 2 and not isarr(a[2]) or (#a == 2 and isarr(a[1]) and isarr(a[2])) then return broadcast(function(x, y) x, y = tonum(x), tonum(y); return cmp(x, y) and x or y end, a[1], a[2], l) end
      local t = flat_args(a); local m
      for _, x in ipairs(t) do x = tonum(x, l); if m == nil or cmp(x, m) then m = x end end
      return m
    end
  end
  G.max = ext(function(x, y) return x > y end); G.min = ext(function(x, y) return x < y end)
  G.maximum = G.max; G.minimum = G.min
  G.cumsum = function(a) local r = mk(a[1].r, a[1].c); local s = 0; for i = 1, numel(a[1]) do s = s + a[1][i]; r[i] = s end r.vec = a[1].vec return r end
  G.cumprod = function(a) local r = mk(a[1].r, a[1].c); local s = 1; for i = 1, numel(a[1]) do s = s * a[1][i]; r[i] = s end r.vec = a[1].vec return r end
  G.diff = function(a) local v = a[1]; local r = mk(1, numel(v) - 1); for i = 1, numel(v) - 1 do r[i] = v[i + 1] - v[i] end r.vec = v.vec return r end
  G.dot = function(a) local s = 0; for i = 1, numel(a[1]) do s = s + a[1][i] * a[2][i] end return s end
  G.norm = function(a) local s = 0; for i = 1, numel(a[1]) do s = s + a[1][i] ^ 2 end return math.sqrt(s) end
  G.sort = function(a, names)
    local v = a[1]; local t = vals(v)
    local desc = false
    for i, nm in pairs(names or {}) do if (nm == "decreasing" or nm == "rev") and a[i] then desc = true end end
    if a[2] == "descend" then desc = true end
    table.sort(t, function(x, y) if desc then return x > y end return x < y end)
    local r = mk(v.r, v.c); for i, x in ipairs(t) do r[i] = x end r.vec = v.vec return r
  end
  G.reverse = function(a) local v = a[1]; local r = mk(v.r, v.c); local n = numel(v); for i = 1, n do r[i] = v[n + 1 - i] end r.vec = v.vec return r end
  G.rev = G.reverse; G.fliplr = G.reverse
  G.length = function(a) local v = a[1]; if isarr(v) then return LANG == "julia" and numel(v) or (LANG == "matlab" and math.max(v.r, v.c) + 0.0 or numel(v) + 0.0) end if type(v) == "string" then return #v end return 1 end
  G.numel = function(a) return isarr(a[1]) and numel(a[1]) or 1 end
  G.size = function(a, names)
    local v = a[1]; local r, c = isarr(v) and v.r or 1, isarr(v) and v.c or 1
    if a[2] then local d = tonum(a[2]); return d == 1 and r or c end
    if LANG == "julia" then return row({ r, c }) end
    return row({ r + 0.0, c + 0.0 })
  end
  G.nrow = function(a) return a[1].r + 0.0 end; G.ncol = function(a) return a[1].c + 0.0 end
  G.isempty = function(a) return isarr(a[1]) and numel(a[1]) == 0 end
  G.zeros = function(a) local r, c = tonum(a[1]), a[2] and tonum(a[2]) or (LANG == "matlab" and tonum(a[1]) or 1); local m = mk(r, c); for i = 1, r * c do m[i] = LANG == "julia" and 0.0 or 0.0 end return m end
  G.ones = function(a) local r, c = tonum(a[1]), a[2] and tonum(a[2]) or (LANG == "matlab" and tonum(a[1]) or 1); local m = mk(r, c); for i = 1, r * c do m[i] = 1.0 end return m end
  G.eye = function(a) return identity(tonum(a[1])) end
  G.diag = function(a) local v = a[1]; local n = numel(v); local m = mk(n, n); for i = 1, n * n do m[i] = 0.0 end for i = 1, n do m[(i - 1) * n + i] = v[i] end return m end
  G.linspace = function(a) local x0, x1, n = tonum(a[1]), tonum(a[2]), a[3] and tonum(a[3]) or 100; local r = mk(1, n); for i = 1, n do r[i] = x0 + (x1 - x0) * (i - 1) / (n - 1) end r.vec = true return r end
  G.seq = function(a, names)
    local by
    for i, nm in pairs(names or {}) do if nm == "by" then by = a[i] elseif nm == "length.out" or nm == "length" then local n = tonum(a[i]); local x0, x1 = tonum(a[1]), tonum(a[2]); local r = mk(1, n); for k = 1, n do r[k] = x0 + (x1 - x0) * (k - 1) / (n - 1) end r.vec = true return r end end
    if not by and a[3] then by = a[3] end
    return seq_range(a[1], by, a[2])
  end
  G.rep = function(a, names) local t = vals(a[1]); local times = tonum(a[2] or 1); local out = {}; for _ = 1, times do for _, x in ipairs(t) do out[#out + 1] = x end end return row(out, true) end
  G.c = function(a) local t = flat_args(a); return row(t, true) end
  G.vector = function(a) return row({}, true) end
  G.numeric = function(a) local n = tonum(a[1] or 0); local r = mk(1, n); for i = 1, n do r[i] = 0.0 end r.vec = true return r end
  G.matrix = function(a, names)
    local data = vals(a[1]); local nr, nc, byrow
    for i, nm in pairs(names or {}) do if nm == "nrow" then nr = tonum(a[i]) elseif nm == "ncol" then nc = tonum(a[i]) elseif nm == "byrow" then byrow = a[i] end end
    if not nr and not nc then nr = #data; nc = 1 elseif not nr then nr = math.ceil(#data / nc) elseif not nc then nc = math.ceil(#data / nr) end
    local m = mk(nr, nc); m.mat = true
    for q = 1, nr * nc do
      local v = data[(q - 1) % #data + 1]
      if byrow then local i, j = (q - 1) // nc + 1, (q - 1) % nc + 1; m[(j - 1) * nr + i] = v else m[q] = v end
    end
    return m
  end
  G.reshape = function(a) local v = a[1]; local m = mk(tonum(a[2]), tonum(a[3])); for i = 1, numel(m) do m[i] = v[i] end return m end
  G.t = function(a) return transpose(a[1]) end; G.transpose = G.t
  G.rand = function(a) S.rnd = (S.rnd * 1103515245 + 12345) % 2147483648; return S.rnd / 2147483648 end
  G.det = function(a)
    local m = a[1]; local n = m.r; local A = {}
    for i = 1, n do A[i] = {}; for j = 1, n do A[i][j] = m[(j - 1) * n + i] + 0.0 end end
    local d = 1.0
    for c = 1, n do
      local p = c
      for i = c + 1, n do if math.abs(A[i][c]) > math.abs(A[p][c]) then p = i end end
      if A[p][c] == 0 then return 0.0 end
      if p ~= c then A[p], A[c] = A[c], A[p]; d = -d end
      d = d * A[c][c]
      for i = c + 1, n do local f = A[i][c] / A[c][c]; for j = c, n do A[i][j] = A[i][j] - f * A[c][j] end end
    end
    return d
  end
  local function solve_inv(m)
    local n = m.r; local A = {}
    for i = 1, n do A[i] = {}; for j = 1, n do A[i][j] = m[(j - 1) * n + i] + 0.0 end for j = 1, n do A[i][n + j] = (i == j) and 1.0 or 0.0 end end
    for c = 1, n do
      local p = c
      for i = c + 1, n do if math.abs(A[i][c]) > math.abs(A[p][c]) then p = i end end
      if math.abs(A[p][c]) < 1e-14 then rerr("行列が特異です (逆行列がありません)") end
      A[p], A[c] = A[c], A[p]
      local d = A[c][c]; for j = 1, 2 * n do A[c][j] = A[c][j] / d end
      for i = 1, n do if i ~= c then local f = A[i][c]; for j = 1, 2 * n do A[i][j] = A[i][j] - f * A[c][j] end end end
    end
    local r = mk(n, n); for i = 1, n do for j = 1, n do r[(j - 1) * n + i] = A[i][n + j] end end
    return r
  end
  G.inv = function(a) return solve_inv(a[1]) end; G.solve = function(a) if a[2] then return matmul(solve_inv(a[1]), a[2]) end return solve_inv(a[1]) end
  G.any = function(a) for _, x in ipairs(vals(a[1])) do if x ~= false and x ~= 0 then return true end end return false end
  G.all = function(a) for _, x in ipairs(vals(a[1])) do if x == false or x == 0 then return false end end return true end
  G.find = function(a) local l = {}; for i, x in ipairs(vals(a[1])) do if x ~= false and x ~= 0 then l[#l + 1] = i + 0.0 end end return row(l, true) end
  G.which = G.find
  G.isnan = function(a) return mapf(function(x) return x ~= x end, a[1]) end
  G.xor = function(a, _, l) return broadcast(SC.xor, a[1], a[2], l) end
  G.append = function(a) local t = flat_args(a); return row(t, true) end
  G["push!"] = function(a) local v = a[1]; v[numel(v) + 1] = a[2]; if v.c == 1 and v.r >= 1 and not (v.r == 1) then v.r = v.r + 1 else v.c = v.c + 1; v.r = 1 end return v end
  G.nchar = function(a) return #a[1] + 0.0 end
  G.upper = function(a) return a[1]:upper() end; G.toupper = G.upper; G.uppercase = G.upper; G.lower = function(a) return a[1]:lower() end; G.tolower = G.lower; G.lowercase = G.lower
  G.strlength = G.length
  G.num2str = function(a) local v = a[1]; if type(v) == "number" and v ~= floor(v) then return (sformat("%.4f", v):gsub("0+$", ""):gsub("%.$", "")) end return fmt_scalar(v) end
  G.str2num = function(a) return tonumber(a[1]) or 0 / 0 end; G.str2double = G.str2num; G.parse = function(a) return tonumber(a[2]) end
  G.as_numeric = G.str2num; G["as.numeric"] = G.str2num
  G.string = function(a) local p = {}; for i, x in ipairs(a) do p[i] = fmt_value(x, true) end return table.concat(p) end
  G.repeat_ = nil
  G["rep_len"] = nil
  G.paste = function(a, names)
    local sep, collapse = " ", nil
    local parts = {}
    for i, v in ipairs(a) do
      local nm = names and names[i]
      if nm == "sep" then sep = v elseif nm == "collapse" then collapse = v else parts[#parts + 1] = v end
    end
    local n = 1
    for _, p in ipairs(parts) do if isarr(p) and numel(p) > n then n = numel(p) end end
    local out = {}
    for i = 1, n do
      local q = {}
      for j, p in ipairs(parts) do local x = isarr(p) and p[(i - 1) % numel(p) + 1] or p; q[j] = fmt_scalar(x) end
      out[i] = table.concat(q, sep)
    end
    if collapse then return table.concat(out, collapse) end
    if #out == 1 then return out[1] end
    return row(out, true)
  end
  G.paste0 = function(a, names) local nn = {}; for k, v in pairs(names or {}) do nn[k] = v end; local b = {}; for i, v in ipairs(a) do b[i] = v end; b[#b + 1] = ""; nn[#b] = "sep"; return G.paste(b, nn) end
  G.sprintf = function(a) local list = {}; for i = 2, #a do for _, x in ipairs(vals(a[i])) do list[#list + 1] = x end end return cfmt(a[1], list, false) end
  G.format = function(a, names)
    local v = a[1]
    local nsmall; for i, nm in pairs(names or {}) do if nm == "nsmall" then nsmall = tonum(a[i]) end end
    if nsmall and type(v) == "number" then return sformat("%." .. floor(nsmall) .. "f", v) end
    return fmt_value(v, true)
  end
  G.tostring = function(a) return fmt_value(a[1], true) end
  -- 出力
  local function out_unescape(s) return (s:gsub("\\n", "\n"):gsub("\\t", "\t")) end
  if LANG == "matlab" then
    G.disp = function(a) local v = a[1]; if isarr(v) and numel(v) ~= 1 then emit(fmt_value(v, true) .. "\n") else emit(fmt_value(isarr(v) and v[1] or v, true) .. "\n") end S.invisible = true end
    G.fprintf = function(a) local list = {}; for i = 2, #a do for _, x in ipairs(vals(a[i])) do list[#list + 1] = x end end
      if type(a[1]) ~= "string" then emit(fmt_scalar(a[1])) else emit(cfmt(out_unescape(a[1]), list, true)) end end
    G.printf = G.fprintf
    G.display = G.disp
  elseif LANG == "julia" then
    G.println = function(a) local p = {}; for i, x in ipairs(a) do p[i] = fmt_value(x, true) end emit(table.concat(p) .. "\n") end
    G.print = function(a) local p = {}; for i, x in ipairs(a) do p[i] = fmt_value(x, true) end emit(table.concat(p)) end
    G.printf = function(a) local list = {}; for i = 2, #a do for _, x in ipairs(vals(a[i])) do list[#list + 1] = x end end emit(cfmt(a[1], list, false)) end
    G.display = G.println
    G.collect = function(a) return a[1] end
    G.sum_ = nil
  else
    G.print = function(a) emit(fmt_value(a[1]) .. "\n"); S.invisible = true; return nil end
    G.cat = function(a, names)
      local sep = " "
      local p = {}
      for i, x in ipairs(a) do
        if names and names[i] == "sep" then sep = x else for _, y in ipairs(vals(x)) do p[#p + 1] = fmt_scalar(y) end end
      end
      emit(table.concat(p, sep)); S.invisible = true
    end
    G.message = function() end
    G.invisible = function(a) S.invisible = true; return a[1] end
    G["return"] = function(a) error({ retsig = true, v = a[1] }, 0) end
    G.round = G.round
    G.is_null = nil
  end
  local function cf(fn, l) return function(x) local v = call_fn(fn, { x }, {}, l); return tonum(v, l) end end
  G.__int = function(a, _, l) return P.calc().nint(cf(a[1], l), tonum(a[2]), tonum(a[3])) end
  G.__int_indef = function(a, _, l) local fn = a[1]; return function(b, _, l2) return P.calc().nint(cf(fn, l2), 0, tonum(b[1])) end end
  G.__lim = function(a, _, l) return P.calc().nlim(cf(a[1], l), tonum(a[2])) end
  G.__d = function(a, _, l) return P.calc().nder(cf(a[1], l), tonum(a[2]), a[3] and floor(tonum(a[3])) or 1) end
  G.__sum = function(a, _, l) local acc = (LANG == "julia") and 0 or 0.0; for i = floor(tonum(a[2])), floor(tonum(a[3])) do acc = acc + tonum(call_fn(a[1], { (LANG == "julia") and i or i + 0.0 }, {}, l), l) end return acc end
  G.__prod = function(a, _, l) local acc = (LANG == "julia") and 1 or 1.0; for i = floor(tonum(a[2])), floor(tonum(a[3])) do acc = acc * tonum(call_fn(a[1], { (LANG == "julia") and i or i + 0.0 }, {}, l), l) end return acc end
  G.exit = function() error({ exitsig = true }, 0) end
  G.error = function(a) rerr(tostring(a[1])) end
  G.stop = G.error
  G.sum_sq = nil
  G.numel = G.numel
  G.mapply = nil
  G.sapply = function(a, _, l) local out = {}; for i, x in ipairs(vals(a[1])) do out[i] = call_fn(a[2], { x }, {}, l) end return row(out, true) end
  G.lapply = G.sapply; G.map = function(a, _, l) return G.sapply({ a[2], a[1] }, nil, l) end
  G.arrayfun = function(a, _, l) return G.sapply({ a[2], a[1] }, nil, l) end
  G.cellfun = G.arrayfun
  G.Reduce = function(a, _, l) local acc = nil; for _, x in ipairs(vals(a[2])) do if acc == nil then acc = x else acc = call_fn(a[1], { acc, x }, {}, l) end end return acc end
  G.Filter = function(a, _, l) local out = {}; for _, x in ipairs(vals(a[2])) do if truth(call_fn(a[1], { x }, {}, l)) then out[#out + 1] = x end end return row(out, true) end
  G.filter = function(a, _, l) return G.Filter({ a[1], a[2] }, nil, l) end
  G.is_function = nil
  ---------------------------------------------------------------- 複素数・4 元数
  local function H() return P.hyper() end
  local function hcwrap(name, hf)
    local orig = G[name]
    G[name] = function(a, n, l)
      local x = a[1]
      if ishc(x) then return hf(x) end
      if isarr(x) then
        local any = false
        for i = 1, numel(x) do if ishc(x[i]) then any = true end end
        if any then
          local r = mk(x.r, x.c)
          for i = 1, numel(x) do r[i] = ishc(x[i]) and hf(x[i]) or (orig and orig({ x[i] }, n, l) or x[i]) end
          return r
        end
      end
      if orig == nil then rerr("関数が使えない値です: " .. name, l) end
      return orig(a, n, l)
    end
  end
  for nm, fn in pairs({ sqrt = "sqrt", exp = "exp", log = "log", sin = "sin", cos = "cos", abs = "abs" }) do
    local hn = fn
    local o = G[nm]
    G[nm] = function(a, n, l)
      local x = a[1]
      if ishc(x) or (isarr(x) and (function() for i = 1, numel(x) do if ishc(x[i]) then return true end end return false end)()) then
        return hcwrap_apply(nm, hn, a, n, l, o)
      end
      if nm == "sqrt" and LANG == "matlab" and type(x) == "number" and x < 0 then return H().sqrt(x) end
      return o(a, n, l)
    end
  end
  G.real = function(a) local x = a[1]; if ishc(x) then return H().real(x) end return x end
  G.imag = function(a) local x = a[1]; if ishc(x) then return H().imag(x) end return 0.0 end
  G.conj = function(a) local x = a[1]; if ishc(x) then return H().conj(x) end return x end
  G.angle = function(a) return H().arg(a[1]) end; G.arg = G.angle
  G.Re, G.Im, G.Conj, G.Arg, G.Mod = G.real, G.imag, G.conj, G.angle, function(a) return H().abs(a[1]) end
  G.complex = function(a, names)
    local re, im = a[1], a[2]
    for i, nm in pairs(names or {}) do if nm == "real" then re = a[i] elseif nm == "imaginary" or nm == "imag" then im = a[i] end end
    return H().new(tonum(re or 0), tonum(im or 0), 0, 0, 2)
  end
  G["as.complex"] = function(a) return H().new(tonum(a[1]), 0, 0, 0, 2) end; G.as_complex = G["as.complex"]
  G.quat = function(a) return H().new(tonum(a[1] or 0), tonum(a[2] or 0), tonum(a[3] or 0), tonum(a[4] or 0), 4) end
  G.quaternion = G.quat
  G.vec = function(a) return H().vec(a[1]) end
  G.unit = function(a) return H().unit(a[1]) end
  G.qaxis = function(a) return H().axis(tonum(a[1]), tonum(a[2]), tonum(a[3]), tonum(a[4])) end
  G.qrotate = function(a)
    local v = a[2]; local x, y, z = H().rotate(a[1], tonum(v[1]), tonum(v[2]), tonum(v[3]))
    return row({ x, y, z })
  end
  G.qdot = function(a) return H().dot(a[1], a[2]) end
  G.qcross = function(a) return H().cross(a[1], a[2]) end
  G.slerp = function(a) return H().slerp(a[1], a[2], tonum(a[3])) end
  local oinv, onorm = G.inv, G.norm
  G.inv = function(a, n, l) if ishc(a[1]) then return H().inv(a[1]) end return oinv(a, n, l) end
  G.norm = function(a, n, l) if ishc(a[1]) then return H().abs(a[1]) end return onorm(a, n, l) end
  setmetatable(G, { __index = function(_, k)
    if k == "qi" then return H().I elseif k == "qj" then return H().J elseif k == "qk" then return H().K end
    if (LANG == "matlab" and (k == "i" or k == "j")) or (LANG == "julia" and k == "im") then return H().i2 end
  end })
  ---------------------------------------------------------------- 図 (内蔵の作図)
  S.plt = { series = {}, labels = {} }
  local CMAP = { r = "red", g = "green", b = "blue", k = "black", y = "orange", m = "magenta", c = "cyan" }
  local function nums(v) local t = {}; for i, x in ipairs(vals(v)) do t[i] = tonum(x) end return t end
  local function add_series(a, names, scatter)
    local x, y, fmt
    local arrs = {}
    for _, v in ipairs(a) do if type(v) == "string" then fmt = fmt or v elseif isarr(v) or type(v) == "number" then arrs[#arrs + 1] = v end end
    if #arrs == 1 then y = nums(arrs[1]); x = {}; for i = 1, #y do x[i] = i end else x, y = nums(arrs[1]), nums(arrs[2]) end
    local s = { x = x, y = y, scatter = scatter }
    if fmt and #fmt <= 4 and fmt:match("^[rgbkymcw%-%.:%*ox%+s^v<>d]*$") then
      local col = fmt:match("^(%a)") or fmt:match("(%a)$")
      if col and CMAP[col] then s.color = CMAP[col] end
      if fmt:find("%-%-") then s.dash = "dashed" elseif fmt:find(":") then s.dash = "dotted" end
      if fmt:find("[o%*x%+]") and not fmt:find("%-") then s.scatter = true end
    end
    for i, nm in pairs(names or {}) do
      local v = a[i]
      if nm == "label" then s.label = v; S.plt.legend = true
      elseif nm == "col" or nm == "color" then s.color = CMAP[v] or v
      elseif nm == "type" and v == "p" then s.scatter = true
      elseif nm == "xlab" then S.plt.labels.x = v elseif nm == "ylab" then S.plt.labels.y = v elseif nm == "main" then S.plt.labels.title = v
      elseif nm == "xlim" and isarr(v) then S.plt.xlim = { v[1], v[2] } elseif nm == "ylim" and isarr(v) then S.plt.ylim = { v[1], v[2] } end
    end
    S.plt.series[#S.plt.series + 1] = s
  end
  G.plot = function(a, names) add_series(a, names, false) end
  G.lines = G.plot; G["plot!"] = G.plot
  G.scatter = function(a, names) add_series(a, names, true) end; G["scatter!"] = G.scatter
  G.points = G.scatter
  G.xlabel = function(a) S.plt.labels.x = tostring(a[1]) end; G.ylabel = function(a) S.plt.labels.y = tostring(a[1]) end
  G.title = function(a) S.plt.labels.title = tostring(a[1]) end
  G["xlabel!"], G["ylabel!"], G["title!"] = G.xlabel, G.ylabel, G.title
  G.xlim = function(a) local v = a[1]; S.plt.xlim = { v[1], v[2] } end; G.ylim = function(a) local v = a[1]; S.plt.ylim = { v[1], v[2] } end
  G.legend = function(a, names)
    S.plt.legend = true
    local labs = {}
    local POS = { topright = 1, topleft = 1, bottomright = 1, bottomleft = 1, best = 1, northeast = 1, northwest = 1, southeast = 1, southwest = 1, off = 1, on = 1 }
    for i, v in ipairs(a) do if type(v) == "string" and not (names and names[i]) and not POS[v] then labs[#labs + 1] = v end end
    for i, nm in pairs(names or {}) do if nm == "legend" then labs = vals(a[i]) end end
    for i, s in ipairs(S.plt.series) do if labs[i] then s.label = tostring(labs[i]) end end
  end
  for nm in ("figure hold grid close clf axis drawnow subplot savefig box display on off all dev.off png pdf"):gmatch("%S+") do if G[nm] == nil then G[nm] = function() end end end
end

local function run_lang(lines, o, lang)
  LANG = lang
  OUT = {}
  S = { depth = 0, steps = 0, maxsteps = tonumber(o.maxsteps) or 3000000, rnd = 12345 }
  install()
  local src = table.concat(lines, "\n")
  if src:find("\\", 1, true) and P.calc().needed(src, lang) then src = P.calc().rewrite(src, lang) end
  local errmsg
  local ok, e = pcall(function()
    TK, TP, INMAT, INIDX = lex(src), 1, false, nil
    local list = {}
    while true do
      skipnl()
      if peek().t == "eof" then break end
      if at_end() then perr("対応する開始がない `" .. tostring(peek().v) .. "` があります", peek().l) end
      list[#list + 1] = parse_stmt()
    end
    local prog = { k = "block", l = 1, table.unpack(list) }
    local env = new_env(nil)
    -- 関数は、使う前に呼べるように、先に定義する
    for _, st in ipairs(prog) do if st.k == "fundecl" then exec(st, env) end end
    local sig = nil
    for _, st in ipairs(prog) do
      if st.k ~= "fundecl" then
        local s = exec(st, env, false)
        if s then break end
      end
    end
  end)
  if not ok then
    if type(e) == "table" and e.exitsig then
    elseif type(e) == "table" and e.retsig then
    elseif type(e) == "table" and e.rt then errmsg = tostring(e.msg) .. ((e.line and e.line > 0) and (" (" .. e.line .. " 行目)") or "")
    else errmsg = tostring(e) end
  end
  return table.concat(OUT), errmsg, S.plt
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
local NAMES = { matlab = "MATLAB/Octave", julia = "Julia", r = "R" }

function M.run(lines, o, lang)
  o = o or {}
  local text, errmsg, plt = run_lang(lines, o, lang)
  if errmsg then warn(NAMES[lang] .. ": " .. errmsg) end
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
  if plt and #plt.series > 0 and show ~= "code" then parts[#parts + 1] = P.plt_make(plt) end
  return table.concat(parts, " ")
end

return M
