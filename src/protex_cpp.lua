-- ProTeX の C++ (サブセット) 変換器: \begin{Cplpl} ... \end{Cplpl} の中身を、C のインタプリタ (protex_c.lua) が読める C に直す。
-- 使うときだけ読み込まれる (C の環境や、ほかの機能には影響しない)。
--   対応: iostream (cout / cin / endl / getline / fixed / setprecision / setw)、using namespace / std::、bool / true / false / nullptr、
--         auto (簡単な初期化式)、参照渡し (T& / const T&)・参照変数、new / delete、class / struct (メンバ関数・コンストラクタ・this)、
--         vector<int|double|char|long|bool>、string (簡単な操作)、範囲 for、既定の引数
--   非対応: テンプレート、継承・仮想関数、演算子のオーバーロード、デストラクタ、名前空間の定義、例外、STL の map / set など
local M = {}

local KW_TYPES = { int = 1, double = 1, float = 1, char = 1, bool = 1, long = 1, short = 1, unsigned = 1, signed = 1, void = 1, size_t = 1, auto = 1 }
local MATHF = { sqrt = 1, pow = 1, sin = 1, cos = 1, tan = 1, exp = 1, log = 1, log10 = 1, fabs = 1, floor = 1, ceil = 1, atan = 1, atan2 = 1, asin = 1, acos = 1, sinh = 1, cosh = 1, tanh = 1, cbrt = 1, hypot = 1, fmod = 1 }

local function fail(msg, line) error(string.format("%d 行目: C++ (Cplpl): %s", line or 0, msg), 0) end

----------------------------------------------------------------------
-- 字句
----------------------------------------------------------------------
local OPS3 = { ["<<="] = 1, [">>="] = 1, ["..."] = 1 }
local OPS2 = { ["<<"] = 1, [">>"] = 1, ["->"] = 1, ["++"] = 1, ["--"] = 1, ["&&"] = 1, ["||"] = 1, ["=="] = 1, ["!="] = 1, ["<="] = 1, [">="] = 1,
  ["+="] = 1, ["-="] = 1, ["*="] = 1, ["/="] = 1, ["%="] = 1, ["&="] = 1, ["|="] = 1, ["^="] = 1, ["::"] = 1 }
local function lex(src)
  local T, i, n, line = {}, 1, #src, 1
  local function add(t, v) T[#T + 1] = { t = t, v = v, l = line } end
  while i <= n do
    local c = src:sub(i, i)
    if c == "\n" then line = line + 1; i = i + 1
    elseif c:match("%s") then i = i + 1
    elseif src:sub(i, i + 1) == "//" then
      local e = src:find("\n", i, true); i = e or (n + 1)
    elseif src:sub(i, i + 1) == "/*" then
      local e = src:find("*/", i + 2, true) or n
      for _ in src:sub(i, e):gmatch("\n") do line = line + 1 end
      i = e + 2
    elseif c == "#" then
      local e = src:find("\n", i, true) or (n + 1)
      local l = src:sub(i, e - 1)
      while l:sub(-1) == "\\" and e <= n do                                -- 行をまたぐ #define
        local e2 = src:find("\n", e + 1, true) or (n + 1)
        line = line + 1; l = l:sub(1, -2) .. " " .. src:sub(e + 1, e2 - 1); e = e2
      end
      add("pp", l); i = e
    elseif c == '"' then
      local j = i + 1
      while j <= n and src:sub(j, j) ~= '"' do if src:sub(j, j) == "\\" then j = j + 1 end j = j + 1 end
      add("str", src:sub(i, j)); i = j + 1
    elseif c == "'" then
      local j = i + 1
      while j <= n and src:sub(j, j) ~= "'" do if src:sub(j, j) == "\\" then j = j + 1 end j = j + 1 end
      add("chr", src:sub(i, j)); i = j + 1
    elseif c == "\\" and src:sub(i + 1, i + 1):match("%a") then       -- \frac / \dfrac (TeX の割り算) は、1 つの名前として扱う
      local s = src:match("^\\%a+", i); add("id", s); i = i + #s
    elseif c:match("[%a_]") then
      local s = src:match("^[%w_]+", i); add("id", s); i = i + #s
    elseif c:match("%d") or (c == "." and src:sub(i + 1, i + 1):match("%d")) then
      local s = src:match("^0[xX]%x+[uUlL]*", i) or src:match("^%d*%.?%d*[eE][+-]?%d+[fFlL]?", i) or src:match("^%d*%.?%d*[fFuUlL]*", i)
      add("num", s); i = i + #s
    else
      local o3, o2 = src:sub(i, i + 2), src:sub(i, i + 1)
      if OPS3[o3] then add("op", o3); i = i + 3
      elseif OPS2[o2] then add("op", o2); i = i + 2
      else add("op", c); i = i + 1 end
    end
  end
  return T
end

local function V(t) return t and t.v end
local function isop(t, v) return t ~= nil and t.t == "op" and t.v == v end
local function isid(t, v) return t ~= nil and t.t == "id" and (v == nil or t.v == v) end

-- 対応する閉じ括弧の位置 (開き括弧の位置 i から)。< > は、型の中だけで使う (match_angle)
local function match_close(T, i)
  local open = T[i].v
  local close = (open == "(" and ")") or (open == "{" and "}") or "]"
  local d = 0
  for j = i, #T do
    local t = T[j]
    if t.t == "op" then
      if t.v == open then d = d + 1 elseif t.v == close then d = d - 1; if d == 0 then return j end end
    end
  end
  fail("括弧が閉じていません", T[i].l)
end
local function match_angle(T, i)                 -- vector< ... > の > の位置
  local d = 0
  for j = i, #T do
    local t = T[j]
    if isop(t, "<") then d = d + 1
    elseif isop(t, ">") then d = d - 1; if d == 0 then return j end
    elseif isop(t, ">>") then d = d - 2; if d <= 0 then return j end
    elseif isop(t, ";") or isop(t, "{") then break end
  end
  return nil
end

local function slice(T, a, b) local r = {}; for i = a, b do r[#r + 1] = T[i] end return r end
local function cat(...) local r = {}; for _, x in ipairs({ ... }) do for _, t in ipairs(x) do r[#r + 1] = t end end return r end
local function tk(v, l) local t = (v:match("^[%a_][%w_]*$") and "id") or (v:match("^%d") and "num") or "op"; return { t = t, v = v, l = l or 0 } end
local function toks(s, l) return lex(s) end

-- コンマ区切り (深さ 0) で分ける。T[a..b]
local function split_commas(T, a, b)
  local parts, cur, d = {}, {}, 0
  for i = a, b do
    local t = T[i]
    if t.t == "op" then
      if t.v == "(" or t.v == "[" or t.v == "{" then d = d + 1
      elseif t.v == ")" or t.v == "]" or t.v == "}" then d = d - 1
      elseif t.v == "," and d == 0 then parts[#parts + 1] = cur; cur = {}; goto continue end
    end
    cur[#cur + 1] = t
    ::continue::
  end
  if #cur > 0 or #parts > 0 then parts[#parts + 1] = cur end
  return parts
end

----------------------------------------------------------------------
-- 状態
----------------------------------------------------------------------
local ST   -- 変換ごとの状態

local function cname(ty)                         -- 型 → C の型名
  if ty == "string" then return "char*" end
  local el = ty:match("^vec:(.+)$")
  if el then ST.vecs[el] = true; return "vec_" .. el:gsub("[^%w]", "_") end
  local cl = ty:match("^cls:(.+)$")
  if cl then return cl end
  local p = ty:match("^ptr:(.+)$")
  if p then return cname(p) .. "*" end
  if ty == "bool" then return "int" end
  return ty
end

-- 型の字句 (T[i..]) を読む。成功すれば、{ ty=, ref=, ptr=, cdecl= (C の型の文字列) }, 次の位置
local function read_type(T, i)
  local t = T[i]
  if not t or t.t ~= "id" then return nil end
  local words = {}
  local const, static = false, false
  local j = i
  while T[j] and T[j].t == "id" and (T[j].v == "const" or T[j].v == "static" or T[j].v == "constexpr" or T[j].v == "inline") do
    if T[j].v == "static" then static = true end
    const = const or T[j].v ~= "static"; j = j + 1
  end
  t = T[j]
  if not t or t.t ~= "id" then return nil end
  local ty
  if t.v == "vector" and isop(T[j + 1], "<") then
    local e = match_angle(T, j + 1)
    if not e then return nil end
    local inner = read_type(T, j + 2)
    local el = (inner and inner.ty) or "int"
    if el:match("^vec:") then fail("vector<vector<...>> には対応していません", t.l) end
    if el == "bool" then el = "int" end
    if el == "long long" or el == "long" then el = "long" end
    if not (el == "int" or el == "double" or el == "float" or el == "char" or el == "long" or el == "string") then fail("vector<" .. el .. "> には対応していません (int / double / char / long / string)", t.l) end
    ty = "vec:" .. el; j = e + 1
  elseif t.v == "string" then ty = "string"; j = j + 1
  elseif KW_TYPES[t.v] then
    local ws = {}
    while T[j] and T[j].t == "id" and (KW_TYPES[T[j].v] and T[j].v ~= "auto" or T[j].v == "const") do
      if T[j].v ~= "const" then ws[#ws + 1] = T[j].v end
      j = j + 1
    end
    if #ws == 0 then
      if t.v == "auto" then ty = "auto"; j = j + 1 else return nil end
    else
      local s = table.concat(ws, " ")
      if s == "size_t" then s = "unsigned long" end
      if s == "bool" then s = "bool" end
      ty = s
    end
  elseif ST.classes[t.v] then ty = "cls:" .. t.v; j = j + 1
  elseif t.v == "struct" and T[j + 1] and T[j + 1].t == "id" and ST.classes[T[j + 1].v] then ty = "cls:" .. T[j + 1].v; j = j + 2
  else return nil end
  while T[j] and T[j].t == "id" and T[j].v == "const" do j = j + 1 end
  local ptr = 0
  while isop(T[j], "*") do ptr = ptr + 1; j = j + 1 end
  local ref = false
  if isop(T[j], "&") then ref = true; j = j + 1 end
  for _ = 1, ptr do ty = "ptr:" .. ty end
  return { ty = ty, ref = ref, const = const, static = static }, j
end

----------------------------------------------------------------------
-- 式の型の推定 (簡単な推定。cout の出力の形と auto に使う)
----------------------------------------------------------------------
local FN_RET = {}      -- 利用者の関数名 → 戻り値の型
local function var_type(name)
  local v = ST.sym[name]
  if v then return v.ty end
  return nil
end

local function elem_type(ty)
  if not ty then return nil end
  local el = ty:match("^vec:(.+)$"); if el then return el end
  if ty == "string" then return "char" end
  local p = ty:match("^ptr:(.+)$"); if p then return p end
  local a = ty:match("^arr:(.+)$"); if a then return a end
  return nil
end

local RANK = { char = 1, int = 2, bool = 2, long = 3, float = 4, double = 5, string = 9 }
local function norm_ty(ty)
  if not ty then return nil end
  if ty == "unsigned int" or ty == "short" or ty == "unsigned" or ty == "signed" or ty == "signed int" or ty == "short int" or ty == "unsigned short" then return "int" end
  if ty == "long long" or ty == "long int" or ty == "unsigned long" or ty == "long long int" or ty == "unsigned long long" then return "long" end
  if ty == "signed char" or ty == "unsigned char" then return "char" end
  return ty
end

local CMP = { ["=="] = 1, ["!="] = 1, ["<"] = 1, [">"] = 1, ["<="] = 1, [">="] = 1, ["&&"] = 1, ["||"] = 1, ["!"] = 1 }
local function infer(T, a, b)
  while a < b and isop(T[a], "(") and match_close(T, a) == b do a = a + 1; b = b - 1 end
  do                                                 -- 比較・論理演算の結果は int (bool)
    local d = 0
    for q = a, b do
      local x = T[q]
      if x.t == "op" then
        if x.v == "(" or x.v == "[" then d = d + 1 elseif x.v == ")" or x.v == "]" then d = d - 1
        elseif d == 0 and CMP[x.v] then return "int" end
      end
    end
  end
  local best, bestr = nil, 0
  local i = a
  local function consider(ty)
    ty = norm_ty(ty)
    if not ty then return end
    local r = RANK[ty] or 0
    if r > bestr then best, bestr = ty, r end
    if r == 0 and not best then best = ty; bestr = 0.5 end
  end
  local only = (b - a == 0)
  while i <= b do
    local t = T[i]
    if t.t == "num" then
      local v = t.v
      if not v:match("^0[xX]") and (v:find("[%.eE]") or v:match("[fF]$")) then consider("double") else consider("int") end
    elseif t.t == "chr" then consider("char")
    elseif t.t == "str" then consider("string")
    elseif t.t == "id" then
      local nx = T[i + 1]
      if t.v == "true" or t.v == "false" then consider("int")
      elseif isop(nx, "(") then
        local e = match_close(T, i + 1)
        local fr = FN_RET[t.v]
        if fr then consider(fr)
        elseif MATHF[t.v] then consider("double")
        elseif t.v == "to_string" then consider("string")
        else consider("int") end
        i = e
      elseif isop(nx, "[") then
        local e = match_close(T, i + 1)
        consider(elem_type(var_type(t.v)) or "int")
        i = e
      elseif isop(nx, ".") and T[i + 2] and T[i + 2].t == "id" then
        local m = T[i + 2].v
        local vt = var_type(t.v)
        if m == "size" or m == "length" or m == "find" or m == "count" then consider("int")
        elseif m == "substr" or m == "c_str" then consider("string")
        elseif m == "back" or m == "front" or m == "at" then consider(elem_type(vt) or "int")
        elseif vt and vt:match("^cls:") then
          local cd = ST.classes[vt:sub(5)]
          consider(cd and cd.methods[m] and cd.methods[m].rt or "int")
        else consider("int") end
        i = i + 2
        if isop(T[i + 1], "(") then i = match_close(T, i + 1) end
      else
        local vt = var_type(t.v)
        if vt then
          if vt:match("^vec:") or vt:match("^cls:") then consider(vt) else consider(vt) end
        else
          local c = ST.cur and ST.cur.members and ST.cur.members[t.v]
          if c then consider(c.ty) end
        end
      end
    end
    i = i + 1
  end
  if best == "auto" then best = nil end
  if only and best then return best end
  if best == "char" and not only then return "int" end
  return best
end

----------------------------------------------------------------------
-- 式の書き換え: std:: の除去、文字列の演算、メソッド呼び出し、new / delete、参照
----------------------------------------------------------------------
local function is_string_expr(T, a, b)
  if a > b then return false end
  return infer(T, a, b) == "string"
end

-- 深さ 0 の区切り (T[a..b] を、op の列で分ける) → 区間の列
local function split_top(T, a, b, set)
  local out, s, d = {}, a, 0
  for i = a, b do
    local t = T[i]
    if t.t == "op" then
      if t.v == "(" or t.v == "[" or t.v == "{" then d = d + 1
      elseif t.v == ")" or t.v == "]" or t.v == "}" then d = d - 1
      elseif d == 0 and set[t.v] then out[#out + 1] = { s, i - 1, t.v, i }; s = i + 1 end
    end
  end
  out[#out + 1] = { s, b }
  return out
end

-- 文字列の + と比較を、関数呼び出しに直す (T[a..b] の式。再帰)
local function rewrite_string_ops(T)
  -- 括弧の中を先に直す
  local res = {}
  local i = 1
  while i <= #T do
    local t = T[i]
    if isop(t, "(") or isop(t, "[") then
      local e = match_close(T, i)
      local inner = rewrite_string_ops(slice(T, i + 1, e - 1))
      res[#res + 1] = t
      for _, x in ipairs(inner) do res[#res + 1] = x end
      res[#res + 1] = T[e]
      i = e + 1
    else res[#res + 1] = t; i = i + 1 end
  end
  T = res
  -- コンマ・代入・?: ・<< ・&& ・|| で区切った断片ごとに、+ の連なりと比較を見る
  local pieces = split_top(T, 1, #T, { [","] = 1, ["="] = 1, ["+="] = 1, ["?"] = 1, [":"] = 1, ["<<"] = 1, ["&&"] = 1, ["||"] = 1, [";"] = 1 })
  local out = {}
  for pi, p in ipairs(pieces) do
    local a, b = p[1], p[2]
    local seg = slice(T, a, b)
    if #seg > 0 then
      -- 比較 (== != < > <= >=) で、両側が文字列
      local cmps = split_top(seg, 1, #seg, { ["=="] = 1, ["!="] = 1, ["<"] = 1, [">"] = 1, ["<="] = 1, [">="] = 1 })
      if #cmps == 2 and is_string_expr(seg, cmps[1][1], cmps[1][2]) and is_string_expr(seg, cmps[2][1], cmps[2][2]) then
        local op = cmps[1][3]
        local l, r = slice(seg, cmps[1][1], cmps[1][2]), slice(seg, cmps[2][1], cmps[2][2])
        local c = { tk("strcmp", seg[1].l), tk("(") }
        c = cat(c, l, { tk(",") }, r, { tk(")"), tk(op), tk("0") })
        seg = c
      else
        -- + の連なり
        local adds = split_top(seg, 1, #seg, { ["+"] = 1 })
        if #adds > 1 then
          local anystr = false
          for _, x in ipairs(adds) do if is_string_expr(seg, x[1], x[2]) then anystr = true end end
          if anystr then
            local acc = slice(seg, adds[1][1], adds[1][2])
            for k = 2, #adds do
              acc = cat({ tk("__sadd", seg[1].l), tk("(") }, acc, { tk(",") }, slice(seg, adds[k][1], adds[k][2]), { tk(")") })
            end
            seg = acc
          end
        end
      end
    end
    for _, x in ipairs(seg) do out[#out + 1] = x end
    if p[3] then out[#out + 1] = T[p[4]] end
  end
  return out
end

-- vector の使い方・文字列のメソッド・オブジェクトのメソッドを、関数呼び出しに直す
local function class_of(name)
  local v = ST.sym[name]
  if v and v.ty:match("^cls:") then return v.ty:sub(5), v end
  if ST.cur and ST.cur.members and ST.cur.members[name] and ST.cur.members[name].ty:match("^cls:") then return ST.cur.members[name].ty:sub(5), ST.cur.members[name], true end
  return nil
end

local function addr_of(name, v)                  -- オブジェクト名 → ポインタ式 (参照なら、そのまま)
  if v and v.ref then return { tk(name) } end
  return { tk("&"), tk(name) }
end

local function rewrite_methods(T)
  local out = {}
  local i = 1
  while i <= #T do
    local t = T[i]
    local nx, nx2 = T[i + 1], T[i + 2]
    if t.t == "id" and (isop(nx, ".") or isop(nx, "->")) and nx2 and nx2.t == "id" then
      local name, m, arrow = t.v, nx2.v, isop(nx, "->")
      local v = ST.sym[name]
      local vty = v and v.ty or (ST.cur and ST.cur.members and ST.cur.members[name] and ST.cur.members[name].ty)
      local args_open = isop(T[i + 3], "(")
      local args, e = {}, i + 2
      if args_open then
        e = match_close(T, i + 3)
        args = split_commas(T, i + 4, e - 1)
        for ai, a in ipairs(args) do args[ai] = rewrite_methods(a) end
      end
      local function selfref()
        if arrow then return { tk(name) } end
        local isref = v and v.ref
        if ST.cur and ST.cur.members and ST.cur.members[name] and not v then return { tk("&"), tk("this"), tk("->"), tk(name) } end
        if isref then return { tk(name) } end
        return { tk("&"), tk(name) }
      end
      local function lval() return arrow and { tk(name), tk("->") } or { tk(name), tk(".") } end
      local function mem(field) local r = (v and v.ref) and { tk("("), tk("*"), tk(name), tk(")"), tk(".") , tk(field) } or { tk(name), tk(arrow and "->" or "."), tk(field) }; return r end
      local handled = false
      if vty and vty:match("^vec:") and args_open then
        local el = vty:sub(5)
        local vn = "vec_" .. el:gsub("[^%w]", "_")
        ST.vecs[el] = true
        local sr = selfref()
        if m == "push_back" or m == "emplace_back" then
          out = cat(out, { tk(vn .. "__push", t.l), tk("(") }, sr, { tk(",") }, args[1] or {}, { tk(")") }); handled = true
        elseif m == "size" then out = cat(out, { tk("(") }, mem("n"), { tk(")") }); handled = true
        elseif m == "empty" then out = cat(out, { tk("(") }, mem("n"), { tk("=="), tk("0"), tk(")") }); handled = true
        elseif m == "clear" then out = cat(out, { tk("("), }, mem("n"), { tk("="), tk("0"), tk(")") }); handled = true
        elseif m == "pop_back" then out = cat(out, { tk("(") }, mem("n"), { tk("="), }, mem("n"), { tk("-"), tk("1"), tk(")") }); handled = true
        elseif m == "back" then out = cat(out, mem("d"), { tk("[") }, mem("n"), { tk("-"), tk("1"), tk("]") }); handled = true
        elseif m == "front" then out = cat(out, mem("d"), { tk("["), tk("0"), tk("]") }); handled = true
        elseif m == "at" then out = cat(out, mem("d"), { tk("[") }, args[1] or {}, { tk("]") }); handled = true
        elseif m == "resize" then out = cat(out, { tk(vn .. "__resize", t.l), tk("(") }, sr, { tk(",") }, args[1] or {}, { tk(")") }); handled = true
        end
      elseif vty == "string" and args_open then
        local sv = { tk(name) }
        if m == "size" or m == "length" then out = cat(out, { tk("strlen", t.l), tk("(") }, sv, { tk(")") }); handled = true
        elseif m == "empty" then out = cat(out, { tk("(strlen("), tk(name), tk(")"), tk("=="), tk("0"), tk(")") }); handled = true
        elseif m == "c_str" then out = cat(out, sv); handled = true
        elseif m == "substr" then
          local a2 = args[2] or { tk("100000000") }
          out = cat(out, { tk("__ssub", t.l), tk("(") }, sv, { tk(",") }, args[1] or { tk("0") }, { tk(",") }, a2, { tk(")") }); handled = true
        elseif m == "find" then out = cat(out, { tk("__sfind", t.l), tk("(") }, sv, { tk(",") }, args[1] or {}, { tk(")") }); handled = true
        elseif m == "append" then out = cat(out, { tk("("), tk(name), tk("="), tk("__sadd"), tk("("), tk(name), tk(",") }, args[1] or {}, { tk(")"), tk(")") }); handled = true
        elseif m == "back" then out = cat(out, { tk(name), tk("["), tk("strlen"), tk("("), tk(name), tk(")"), tk("-"), tk("1"), tk("]") }); handled = true
        end
      else
        local cn = vty and vty:match("^cls:(.+)$")
        if not cn and vty and vty:match("^ptr:cls:") then cn = vty:match("^ptr:cls:(.+)$"); arrow = true end
        if cn and ST.classes[cn] and ST.classes[cn].methods[m] and args_open then
          local sr
          if arrow and vty:match("^ptr:") then sr = { tk(name) } else sr = selfref() end
          local call = cat({ tk(cn .. "__" .. m, t.l), tk("(") }, sr)
          for _, a in ipairs(args) do call = cat(call, { tk(",") }, a) end
          out = cat(out, call, { tk(")") }); handled = true
        end
      end
      if handled then i = e + 1 else out[#out + 1] = t; i = i + 1 end
    elseif t.t == "id" and isop(nx, "[") and var_type(t.v) and var_type(t.v):match("^vec:") then
      local e = match_close(T, i + 1)
      local idx = rewrite_methods(slice(T, i + 2, e - 1))
      local v = ST.sym[t.v]
      local base = (v and v.ref) and { tk("("), tk("*"), tk(t.v), tk(")"), tk("."), tk("d") } or { tk(t.v), tk("."), tk("d") }
      out = cat(out, base, { tk("[") }, idx, { tk("]") })
      i = e + 1
    else out[#out + 1] = t; i = i + 1 end
  end
  return out
end

-- 利用者の関数の呼び出し: 参照渡しの引数に & を付け、既定の引数を補う
local function rewrite_calls(T)
  local out, i = {}, 1
  while i <= #T do
    local t = T[i]
    local fd = t.t == "id" and ST.funcs[t.v]
    local prev = T[i - 1]
    if fd and isop(T[i + 1], "(") and not (prev and (isop(prev, ".") or isop(prev, "->"))) and not (prev and prev.t == "id" and (KW_TYPES[prev.v] or prev.v == "string" or prev.v == "void")) then
      local e = match_close(T, i + 1)
      local args = split_commas(T, i + 2, e - 1)
      for ai = 1, #args do args[ai] = rewrite_calls(args[ai]) end
      while #args < #fd.params do
        local p = fd.params[#args + 1]
        if not p.default then break end
        args[#args + 1] = p.default
      end
      out[#out + 1] = t; out[#out + 1] = T[i + 1]
      for ai, a in ipairs(args) do
        if ai > 1 then out[#out + 1] = tk(",") end
        local p = fd.params[ai]
        if p and p.ref then
          if #a == 1 and a[1].t == "id" and ST.sym[a[1].v] and ST.sym[a[1].v].ref then out[#out + 1] = a[1]
          else out = cat(out, { tk("&"), tk("(") }, a, { tk(")") }) end
        else out = cat(out, a) end
      end
      out[#out + 1] = T[e]
      i = e + 1
    else out[#out + 1] = t; i = i + 1 end
  end
  return out
end

-- 参照変数 (本当はポインタ) の読み書きを (*名前) にする
local function deref_refs(T)
  local out = {}
  for i, t in ipairs(T) do
    local prev = T[i - 1]
    if t.t == "id" and ST.sym[t.v] and ST.sym[t.v].ref and not (prev and (isop(prev, ".") or isop(prev, "->"))) and not (T[i + 1] and isop(T[i + 1], "(") and ST.funcs[t.v]) then
      -- & の直後 (&name) は、ポインタそのものなので * を付けない: "&" "(" "*" name ")" も同じ意味なのでそのまま (*name) にする
      out[#out + 1] = tk("("); out[#out + 1] = tk("*"); out[#out + 1] = t; out[#out + 1] = tk(")")
    else out[#out + 1] = t end
  end
  return out
end

-- クラスのメンバ名 → this->名前、メンバ関数 → Class__f(this, ...) (メンバ関数の本体の中)
local function rewrite_members(T)
  local cur = ST.cur
  if not (cur and cur.members) then return T end
  local out, i = {}, 1
  while i <= #T do
    local t = T[i]
    local prev = T[i - 1]
    if t.t == "id" and not (prev and (isop(prev, ".") or isop(prev, "->") or isop(prev, "::"))) then
      if ST.sym[t.v] == nil and cur.members[t.v] and not isop(T[i + 1], "(") then
        out[#out + 1] = tk("this"); out[#out + 1] = tk("->"); out[#out + 1] = t; i = i + 1
        goto continue
      elseif cur.methods[t.v] and isop(T[i + 1], "(") and ST.sym[t.v] == nil then
        local e = match_close(T, i + 1)
        local args = split_commas(T, i + 2, e - 1)
        out[#out + 1] = tk(cur.name .. "__" .. t.v, t.l); out[#out + 1] = tk("("); out[#out + 1] = tk("this")
        for _, a in ipairs(args) do out[#out + 1] = tk(","); for _, x in ipairs(rewrite_members(a)) do out[#out + 1] = x end end
        out[#out + 1] = tk(")")
        i = e + 1
        goto continue
      end
    end
    out[#out + 1] = t; i = i + 1
    ::continue::
  end
  return out
end

-- new / delete / nullptr / std:: / to_string / 型の読み替え
local function rewrite_misc(T)
  local out, i = {}, 1
  while i <= #T do
    local t = T[i]
    if t.t == "id" and t.v == "std" and isop(T[i + 1], "::") then i = i + 2
    elseif isop(t, "::") and not (T[i - 1] and T[i - 1].t == "id") then i = i + 1
    elseif t.t == "id" and t.v == "nullptr" then out[#out + 1] = tk("0", t.l); i = i + 1
    elseif t.t == "id" and t.v == "NULL" then out[#out + 1] = t; i = i + 1
    elseif t.t == "id" and t.v == "delete" then
      local j = i + 1
      if isop(T[j], "[") then j = match_close(T, j) + 1 end
      out[#out + 1] = tk("free", t.l); out[#out + 1] = tk("(")
      local e = j
      while T[e] and not isop(T[e], ";") do e = e + 1 end
      for k = j, e - 1 do out[#out + 1] = T[k] end
      out[#out + 1] = tk(")"); i = e
    elseif t.t == "id" and t.v == "new" then
      local ty, j = read_type(T, i + 1)
      if not ty then fail("new の型が読めません", t.l) end
      local cty = cname(ty.ty)
      if isop(T[j], "[") then
        local e = match_close(T, j)
        local n = slice(T, j + 1, e - 1)
        out = cat(out, { tk("("), tk(cty), tk("*"), tk(")"), tk("malloc", t.l), tk("(") }, { tk("(") }, n, { tk(")"), tk("*"), tk("sizeof"), tk("("), tk(cty), tk(")"), tk(")") })
        i = e + 1
      else
        local cn = ty.ty:match("^cls:(.+)$")
        local args = {}
        if isop(T[j], "(") then local e = match_close(T, j); args = split_commas(T, j + 1, e - 1); j = e + 1 end
        if cn and ST.classes[cn] and ST.classes[cn].ctors[#args] then
          out = cat(out, { tk(cn .. "__new" .. #args, t.l), tk("(") })
          for ai, a in ipairs(args) do if ai > 1 then out[#out + 1] = tk(",") end; out = cat(out, a) end
          out[#out + 1] = tk(")")
        else
          out = cat(out, { tk("("), tk(cty), tk("*"), tk(")"), tk("malloc", t.l), tk("("), tk("sizeof"), tk("("), tk(cty), tk(")"), tk(")") })
        end
        i = j
      end
    elseif t.t == "id" and t.v == "to_string" and isop(T[i + 1], "(") then out[#out + 1] = tk("__tos", t.l); i = i + 1
    elseif t.t == "id" and (t.v == "stoi" or t.v == "stol") and isop(T[i + 1], "(") then out[#out + 1] = tk("atoi", t.l); i = i + 1
    elseif t.t == "id" and t.v == "stod" and isop(T[i + 1], "(") then out[#out + 1] = tk("atof", t.l); i = i + 1
    else out[#out + 1] = t; i = i + 1 end
  end
  return out
end

local function fix_expr(T)
  T = rewrite_misc(T)
  T = rewrite_string_ops(T)
  T = rewrite_methods(T)
  T = rewrite_members(T)
  T = rewrite_calls(T)
  T = deref_refs(T)
  return T
end

----------------------------------------------------------------------
-- 文: cout / cin / 宣言 / 範囲 for
----------------------------------------------------------------------
local function emit_cout(T, a, b, stream)
  -- T[a..b] は "cout << x << y ..." (; を含まない)
  local parts = split_top(T, a, b, { ["<<"] = 1 })
  local out = {}
  local err = (stream == "cerr" or stream == "clog")
  for k = 2, #parts do
    local p = parts[k]
    local seg = slice(T, p[1], p[2])
    if #seg == 0 then fail("<< の右側がありません", T[a].l) end
    local first = seg[1]
    local code
    if #seg == 1 and first.t == "id" and first.v == "endl" then code = '__cos("\\n")'
    elseif #seg == 1 and first.t == "id" and first.v == "fixed" then code = "__cfixed(1)"
    elseif #seg == 1 and first.t == "id" and (first.v == "defaultfloat" or first.v == "scientific") then code = (first.v == "scientific") and "__cfixed(2)" or "__cfixed(0)"
    elseif #seg == 1 and first.t == "id" and (first.v == "boolalpha" or first.v == "noboolalpha" or first.v == "flush") then code = nil
    elseif first.t == "id" and first.v == "setprecision" and isop(seg[2], "(") then
      code = "__cprec(" .. (function() local s = {} for _, x in ipairs(fix_expr(slice(seg, 3, #seg - 1))) do s[#s + 1] = x.v end return table.concat(s, " ") end)() .. ")"
    elseif first.t == "id" and first.v == "setw" and isop(seg[2], "(") then
      code = "__cw(" .. (function() local s = {} for _, x in ipairs(fix_expr(slice(seg, 3, #seg - 1))) do s[#s + 1] = x.v end return table.concat(s, " ") end)() .. ")"
    else
      local ty = infer(seg, 1, #seg)
      local expr = fix_expr(seg)
      local es = {}
      for _, x in ipairs(expr) do es[#es + 1] = x.v end
      local e = table.concat(es, " ")
      if ty == "string" then code = "__cos(" .. e .. ")"
      elseif ty == "char" then code = "__coc(" .. e .. ")"
      else code = "__co(" .. e .. ")" end
    end
    if code and not err then out[#out + 1] = code .. ";" end
  end
  return toks(table.concat(out, " "), T[a].l)
end

local function type_decl_name(ty) return cname(ty) end

----------------------------------------------------------------------
-- 本体の変換 (関数の中)
----------------------------------------------------------------------
local convert_block

local function stmt_end(T, i)                      -- 文の終わり (; または、{ ... } の後) の位置
  local d = 0
  local j = i
  while T[j] do
    local t = T[j]
    if t.t == "op" then
      if t.v == "(" or t.v == "[" then d = d + 1
      elseif t.v == ")" or t.v == "]" then d = d - 1
      elseif t.v == ";" and d == 0 then return j
      elseif t.v == "{" and d == 0 then
        if T[j - 1] and T[j - 1].t == "id" and T[j - 1].v:sub(1, 1) == "\\" then       -- \frac{..}{..} の { は、文の本体ではない
          j = match_close(T, j)
          if isop(T[j + 1], "{") then j = match_close(T, j + 1) end
        else return j end
      end
    end
    j = j + 1
  end
  return #T
end

local function add_all(out, list) for _, x in ipairs(list) do out[#out + 1] = x end end

local function declare(name, info, ty)
  ST.sym[name] = { ty = ty, ref = info.ref }
end

-- 宣言文 (関数の中・大域): 型 名前 [= 初期化 | (引数) | {初期化リスト}] [, 名前 ...] ;
local function convert_decl(T, i, ty, j, e, out, in_class)
  -- T[i..] が型で始まり、型の次が j。文の終わり (;) は e
  local first = true
  local k = j
  local info = ty
  local base_ty = info.ty
  while k <= e do
    local ptr = 0
    while isop(T[k], "*") do ptr = ptr + 1; k = k + 1 end
    local isref = info.ref
    if isop(T[k], "&") then isref = true; k = k + 1 end
    local nm = T[k]
    if not nm or nm.t ~= "id" then fail("宣言の名前が読めません", T[i].l) end
    k = k + 1
    local vty = base_ty
    for _ = 1, ptr do vty = "ptr:" .. vty end
    local arr
    if isop(T[k], "[") then
      local ce = match_close(T, k)
      arr = slice(T, k, ce)
      k = ce + 1
      vty = "arr:" .. vty
    end
    -- 初期化
    local init_toks, init_kind
    if isop(T[k], "=") then
      local s, d = k + 1, 0
      local q = s
      while q <= e do
        local t = T[q]
        if t.t == "op" then
          if t.v == "(" or t.v == "[" or t.v == "{" then d = d + 1
          elseif t.v == ")" or t.v == "]" or t.v == "}" then d = d - 1
          elseif (t.v == "," or t.v == ";") and d == 0 then break end
        end
        q = q + 1
      end
      init_toks = slice(T, s, q - 1); init_kind = "="; k = q
    elseif isop(T[k], "(") and not in_class then
      local ce = match_close(T, k)
      init_toks = slice(T, k + 1, ce - 1); init_kind = "()"; k = ce + 1
    elseif isop(T[k], "{") then
      local ce = match_close(T, k)
      init_toks = slice(T, k + 1, ce - 1); init_kind = "{}"; k = ce + 1
    end
    if arr then
      if #arr == 3 and arr[2].t == "num" then ST.arrlen[nm.v] = tonumber(arr[2].v)
      elseif #arr == 3 and arr[2].t == "id" and ST.consts[arr[2].v] then ST.arrlen[nm.v] = ST.consts[arr[2].v]
      elseif #arr == 2 and init_toks and init_kind == "{}" then ST.arrlen[nm.v] = #split_commas(init_toks, 1, #init_toks) end
    end
    if info.const and init_toks and #init_toks == 1 and init_toks[1].t == "num" and tonumber(init_toks[1].v) then ST.consts[nm.v] = math.tointeger(tonumber(init_toks[1].v)) end
    -- auto の型を決める
    if base_ty == "auto" then
      if not init_toks then fail("auto には初期化式が必要です", nm.l) end
      local it = infer(init_toks, 1, #init_toks)
      if not it then fail("auto の型を決められません (int / double / char / string / vector のどれかになる式で初期化してください)", nm.l) end
      vty = it
      if it == "string" then vty = "string" end
    end
    local cty = cname(vty:match("^arr:(.+)$") or vty)
    local symty = vty
    if isref then
      declare(nm.v, { ref = true }, symty)
    else declare(nm.v, { ref = false }, symty) end
    local cn = symty:match("^cls:(.+)$")
    local ctor_call
    local line = nm.l
    if isref then
      -- T& r = x;  →  T* r = &(x);
      local e2 = init_toks and fix_expr(init_toks) or {}
      if not init_toks then fail("参照変数には初期化が必要です", nm.l) end
      local keep = ST.sym[nm.v]; ST.sym[nm.v] = nil
      e2 = fix_expr(init_toks)
      ST.sym[nm.v] = keep
      local d = { tk(cty, line), tk("*"), tk(nm.v) , tk("="), tk("&"), tk("(") }
      add_all(d, e2); d[#d + 1] = tk(")"); d[#d + 1] = tk(";")
      add_all(out, d)
    elseif symty:match("^vec:") then
      local el = symty:sub(5)
      local vn = "vec_" .. el:gsub("[^%w]", "_")
      ST.vecs[el] = true
      add_all(out, toks(vn .. " " .. nm.v .. " = { 0, 0 };", line))
      if init_kind == "()" and #init_toks > 0 then
        local parts = split_commas(init_toks, 1, #init_toks)
        local a1 = fix_expr(parts[1])
        local s1 = {}; for _, x in ipairs(a1) do s1[#s1 + 1] = x.v end
        local fill = "0"
        if parts[2] then local a2 = fix_expr(parts[2]); local s2 = {}; for _, x in ipairs(a2) do s2[#s2 + 1] = x.v end; fill = table.concat(s2, " ") end
        add_all(out, toks(vn .. "__fill(&" .. nm.v .. ", " .. table.concat(s1, " ") .. ", " .. fill .. ");", line))
      elseif (init_kind == "{}" or init_kind == "=") and init_toks and #init_toks > 0 then
        local items = init_toks
        if init_kind == "=" and isop(items[1], "{") then items = slice(items, 2, #items - 1) end
        for _, p in ipairs(split_commas(items, 1, #items)) do
          local ex = fix_expr(p); local s = {}; for _, x in ipairs(ex) do s[#s + 1] = x.v end
          add_all(out, toks(vn .. "__push(&" .. nm.v .. ", " .. table.concat(s, " ") .. ");", line))
        end
      end
    elseif cn and ST.classes[cn] then
      local cd = ST.classes[cn]
      if init_toks and (init_kind == "{}" or (init_kind == "=" and isop(init_toks[1], "{"))) then
        local items = init_toks
        if init_kind == "=" then items = slice(init_toks, 2, #init_toks - 1) end
        local ss = {}; for _, x in ipairs(fix_expr(items)) do ss[#ss + 1] = x.v end
        add_all(out, toks(cn .. " " .. nm.v .. " = { " .. table.concat(ss, " ") .. " };", line))
        goto next_decl
      end
      add_all(out, toks(cn .. " " .. nm.v .. ";", line))
      local args = {}
      if init_kind == "()" then args = (#init_toks > 0) and split_commas(init_toks, 1, #init_toks) or {}
      elseif init_kind == "=" and init_toks[1] and init_toks[1].t == "id" and init_toks[1].v == cn and isop(init_toks[2], "(") then
        local ce = match_close(init_toks, 2); args = (ce > 3) and split_commas(init_toks, 3, ce - 1) or {}
      end
      if cd.ctors[#args] then
        local s = { cn .. "__init" .. #args .. "(&" .. nm.v }
        for _, a in ipairs(args) do local ex = fix_expr(a); local ss = {}; for _, x in ipairs(ex) do ss[#ss + 1] = x.v end; s[#s + 1] = ", " .. table.concat(ss, " ") end
        add_all(out, toks(table.concat(s) .. ");", line))
      elseif #args > 0 then fail("クラス " .. cn .. " に、引数 " .. #args .. " 個のコンストラクタがありません", line) end
    elseif vty:match("^arr:") then
      local d = { tk(cty, line), tk(nm.v) }
      add_all(d, arr)
      if init_toks then d[#d + 1] = tk("="); if init_kind == "{}" then d[#d + 1] = tk("{"); add_all(d, fix_expr(init_toks)); d[#d + 1] = tk("}") else add_all(d, fix_expr(init_toks)) end end
      d[#d + 1] = tk(";"); add_all(out, d)
    else
      local d = { tk(cty, line) }
      for _ = 1, ptr do d[#d + 1] = tk("*") end
      if symty == "string" then d = { tk("char", line), tk("*") } end
      d[#d + 1] = tk(nm.v)
      if init_toks then
        d[#d + 1] = tk("=")
        if init_kind == "{}" then add_all(d, fix_expr(init_toks)) else add_all(d, fix_expr(init_toks)) end
      end
      d[#d + 1] = tk(";")
      add_all(out, d)
    end
    ::next_decl::
    if isop(T[k], ",") then k = k + 1 else break end
  end
  return e
end

-- cin の文
local function emit_cin(T, a, b)
  local parts = split_top(T, a, b, { [">>"] = 1 })
  local out = {}
  for k = 2, #parts do
    local seg = slice(T, parts[k][1], parts[k][2])
    local ty = infer(seg, 1, #seg)
    local e = {}; for _, x in ipairs(fix_expr(seg)) do e[#e + 1] = x.v end
    local es = table.concat(e, " ")
    local sym = (#seg == 1 and seg[1].t == "id") and ST.sym[seg[1].v] or nil
    if ty == "string" and sym then out[#out + 1] = es .. " = __getword();"
    elseif ty == "double" or ty == "float" then out[#out + 1] = 'scanf("%lf", &' .. es .. ");"
    elseif ty == "char" then out[#out + 1] = 'scanf(" %c", &' .. es .. ");"
    elseif ty == "long" then out[#out + 1] = 'scanf("%ld", &' .. es .. ");"
    else out[#out + 1] = 'scanf("%d", &' .. es .. ");" end
  end
  return toks(table.concat(out, " "), T[a].l)
end

-- 条件の中の "cin >> x" → (scanf(...) == 1)
local function cond_cin(T)
  local out, i = {}, 1
  while i <= #T do
    if T[i].t == "id" and T[i].v == "cin" and isop(T[i + 1], ">>") then
      local j = i
      while T[j] and not (isop(T[j], ")")) and not isop(T[j], ";") do j = j + 1 end
      local parts = split_top(T, i, j - 1, { [">>"] = 1 })
      local seg = slice(T, parts[2][1], parts[2][2])
      local ty = infer(seg, 1, #seg)
      local e = {}; for _, x in ipairs(fix_expr(seg)) do e[#e + 1] = x.v end
      local es = table.concat(e, " ")
      local fmt = (ty == "double" or ty == "float") and "%lf" or (ty == "char" and " %c") or (ty == "long" and "%ld") or "%d"
      if ty == "string" then add_all(out, toks("__getwordok(&" .. es .. ")", T[i].l))
      else add_all(out, toks('(scanf("' .. fmt .. '", &' .. es .. ") == 1)", T[i].l)) end
      i = j
    else out[#out + 1] = T[i]; i = i + 1 end
  end
  return out
end

convert_block = function(T, a, b, out)
  -- T[a..b]: 文の並び ({ } の中身)
  local i = a
  while i <= b do
    local t = T[i]
    local line = t.l
    if t.t == "pp" then out[#out + 1] = t; i = i + 1
    elseif isop(t, "{") then
      local e = match_close(T, i)
      out[#out + 1] = t
      local saved = {}
      for k, v in pairs(ST.sym) do saved[k] = v end
      convert_block(T, i + 1, e - 1, out)
      ST.sym = saved
      out[#out + 1] = T[e]
      i = e + 1
    elseif isop(t, ";") then out[#out + 1] = t; i = i + 1
    elseif t.t == "id" and (t.v == "using" or t.v == "namespace") then
      local e = i; while T[e] and not isop(T[e], ";") do e = e + 1 end
      i = e + 1
    elseif t.t == "id" and (t.v == "cout" or t.v == "cerr" or t.v == "clog") and isop(T[i + 1], "<<") then
      local e = i; while T[e] and not isop(T[e], ";") do e = e + 1 end
      add_all(out, emit_cout(T, i, e - 1, t.v)); i = e + 1
    elseif t.t == "id" and t.v == "cin" and isop(T[i + 1], ">>") then
      local e = i; while T[e] and not isop(T[e], ";") do e = e + 1 end
      add_all(out, emit_cin(T, i, e - 1)); i = e + 1
    elseif t.t == "id" and t.v == "getline" and isop(T[i + 1], "(") then
      local e = match_close(T, i + 1)
      local parts = split_commas(T, i + 2, e - 1)
      local es = {}; for _, x in ipairs(fix_expr(parts[2])) do es[#es + 1] = x.v end
      add_all(out, toks(table.concat(es, " ") .. " = __getline();", line)); i = e + 1; if isop(T[i], ";") then i = i + 1 end
    elseif t.t == "id" and t.v == "for" and isop(T[i + 1], "(") then
      local pe = match_close(T, i + 1)
      -- 範囲 for:  for (T x : v)
      local colon
      local d = 0
      for q = i + 2, pe - 1 do
        local x = T[q]
        if x.t == "op" then
          if x.v == "(" or x.v == "[" or x.v == "{" then d = d + 1 elseif x.v == ")" or x.v == "]" or x.v == "}" then d = d - 1
          elseif x.v == ":" and d == 0 then colon = q; break end
        end
      end
      local saved = {}
      for k, v in pairs(ST.sym) do saved[k] = v end
      if colon then
        local ty, j = read_type(T, i + 2)
        if not ty or T[j].t ~= "id" then fail("範囲 for の書き方が読めません", line) end
        local var = T[j].v
        local cont = slice(T, colon + 1, pe - 1)
        local cty0 = infer(cont, 1, #cont)
        local cname0 = (#cont == 1 and cont[1].t == "id") and cont[1].v or nil
        local el = elem_type(cty0)
        if not el then fail("範囲 for の対象 (vector・配列・文字列) の型が分かりません", line) end
        local idx = "__i" .. line .. "_" .. #out
        local isvec = cty0 and cty0:match("^vec:")
        local contexpr = {}
        for _, x in ipairs(fix_expr(cont)) do contexpr[#contexpr + 1] = x.v end
        local ce = table.concat(contexpr, " ")
        local lenx, elx
        if isvec then lenx = "(" .. ce .. ").n"; elx = "(" .. ce .. ").d[" .. idx .. "]"
        elseif cty0 == "string" then lenx = "strlen(" .. ce .. ")"; elx = ce .. "[" .. idx .. "]"
        else
          local sz = cname0 and ST.arrlen[cname0]
          if not sz then fail("範囲 for で配列を使うときは、要素数の分かる配列 (int a[5] など) にしてください", line) end
          lenx = tostring(sz); elx = ce .. "[" .. idx .. "]"
        end
        local ec = cname(el == "bool" and "int" or el)
        local hdr = "for (int " .. idx .. " = 0; " .. idx .. " < " .. lenx .. "; " .. idx .. " = " .. idx .. " + 1)"
        add_all(out, toks(hdr, line))
        local body_start = pe + 1
        if ty.ref then
          declare(var, { ref = true }, el)
          out[#out + 1] = tk("{"); add_all(out, toks(ec .. "* " .. var .. " = &(" .. elx .. ");", line))
        else
          declare(var, { ref = false }, (ty.ty == "auto") and el or ty.ty)
          out[#out + 1] = tk("{"); add_all(out, toks(((ty.ty == "auto") and ec or cname(ty.ty)) .. " " .. var .. " = " .. elx .. ";", line))
        end
        if isop(T[body_start], "{") then
          local e = match_close(T, body_start)
          convert_block(T, body_start + 1, e - 1, out); out[#out + 1] = tk("}"); i = e + 1
        else
          local e = stmt_end(T, body_start)
          convert_block(T, body_start, e, out); out[#out + 1] = tk("}"); i = e + 1
        end
      else
        -- 通常の for: ( 初期化 ; 条件 ; 更新 )  初期化には宣言が書ける
        local s1 = i + 2
        local init_out = {}
        local ty, j = read_type(T, s1)
        local e1 = s1; while not isop(T[e1], ";") do e1 = e1 + 1 end
        out[#out + 1] = t; out[#out + 1] = T[i + 1]
        if ty then
          local tmp = {}
          convert_decl(T, s1, ty, j, e1, tmp)
          -- 宣言は 1 つの文 ("int i = 0;") のままで出す (for の ( の中)
          add_all(out, tmp)
        else
          add_all(out, fix_expr(slice(T, s1, e1 - 1))); out[#out + 1] = T[e1]
        end
        local e2 = e1 + 1; while not isop(T[e2], ";") do e2 = e2 + 1 end
        add_all(out, cond_cin(fix_expr(slice(T, e1 + 1, e2 - 1)))); out[#out + 1] = T[e2]
        add_all(out, fix_expr(slice(T, e2 + 1, pe - 1))); out[#out + 1] = T[pe]
        local body_start = pe + 1
        if isop(T[body_start], "{") then i = body_start
        else
          local e = stmt_end(T, body_start)
          out[#out + 1] = tk("{"); convert_block(T, body_start, e, out); out[#out + 1] = tk("}"); i = e + 1
        end
      end
      ST.sym = saved
      if colon then goto continue end
    elseif t.t == "id" and (t.v == "if" or t.v == "while" or t.v == "switch") and isop(T[i + 1], "(") then
      local pe = match_close(T, i + 1)
      out[#out + 1] = t; out[#out + 1] = T[i + 1]
      add_all(out, cond_cin(fix_expr(slice(T, i + 2, pe - 1)))); out[#out + 1] = T[pe]
      i = pe + 1
      if not isop(T[i], "{") and not (T[i] and T[i].t == "id" and false) then
        -- 本体が 1 文のとき
        local e = stmt_end(T, i)
        if isop(T[e], "{") then
          -- 文の途中に { (たとえば、無名の波括弧): そのまま
        else
          out[#out + 1] = tk("{"); convert_block(T, i, e, out); out[#out + 1] = tk("}"); i = e + 1
        end
      end
    elseif t.t == "id" and t.v == "else" then
      out[#out + 1] = t; i = i + 1
      if not (isop(T[i], "{") or (T[i] and T[i].t == "id" and T[i].v == "if")) then
        local e = stmt_end(T, i)
        out[#out + 1] = tk("{"); convert_block(T, i, e, out); out[#out + 1] = tk("}"); i = e + 1
      end
    elseif t.t == "id" and t.v == "do" then out[#out + 1] = t; i = i + 1
    elseif t.t == "id" and (t.v == "return" or t.v == "break" or t.v == "continue" or t.v == "case" or t.v == "default" or t.v == "goto") then
      local e = i; while T[e] and not isop(T[e], ";") and not isop(T[e], ":") do e = e + 1 end
      if t.v == "return" then
        if ST.cur and ST.cur.retref then
          -- (T& を返す関数は、ポインタを返す: 対応していません)
        end
        out[#out + 1] = t
        add_all(out, cond_cin(fix_expr(slice(T, i + 1, e - 1))))
        out[#out + 1] = T[e]; i = e + 1
      else
        for q = i, e do out[#out + 1] = T[q] end
        i = e + 1
      end
    else
      local ty, j = read_type(T, i)
      if ty and T[j] and (T[j].t == "id" or isop(T[j], "*") or isop(T[j], "&")) and not isop(T[j + 1], "(") or (ty and T[j] and T[j].t == "id" and isop(T[j + 1], "(") and (ST.classes[ty.ty:match("^cls:(.+)$") or ""] or ty.ty == "string" or ty.ty:match("^vec:"))) then
        local e = i; local d = 0
        while T[e] do
          local x = T[e]
          if x.t == "op" then
            if x.v == "(" or x.v == "[" or x.v == "{" then d = d + 1 elseif x.v == ")" or x.v == "]" or x.v == "}" then d = d - 1
            elseif x.v == ";" and d == 0 then break end
          end
          e = e + 1
        end
        convert_decl(T, i, ty, j, e, out)
        i = e + 1
      else
        -- 式の文
        local e = i; local d = 0
        while T[e] do
          local x = T[e]
          if x.t == "op" then
            if x.v == "(" or x.v == "[" or x.v == "{" then d = d + 1 elseif x.v == ")" or x.v == "]" or x.v == "}" then d = d - 1
            elseif x.v == ";" and d == 0 then break end
          end
          e = e + 1
        end
        local seg = slice(T, i, e - 1)
        -- 文字列の += : s += x;  →  s = __sadd(s, x);
        if #seg >= 3 and seg[1].t == "id" and isop(seg[2], "+=") and var_type(seg[1].v) == "string" and not (ST.sym[seg[1].v] and ST.sym[seg[1].v].ref) then
          local rhs = slice(seg, 3, #seg)
          seg = cat({ seg[1], tk("="), tk("__sadd"), tk("("), seg[1], tk(",") }, rhs, { tk(")") })
        end
        add_all(out, fix_expr(seg))
        if T[e] then out[#out + 1] = T[e] end
        i = e + 1
      end
    end
    ::continue::
  end
end

----------------------------------------------------------------------
-- 大域: クラス・関数・変数
----------------------------------------------------------------------
local function parse_params(T, a, b)              -- 関数の引数 T[a..b]
  local params = {}
  if a > b then return params end
  for _, p in ipairs(split_commas(T, a, b)) do
    if #p == 1 and isid(p[1], "void") then return params end
    local ty, j = read_type(p, 1)
    if not ty then fail("引数の型が読めません", p[1] and p[1].l) end
    local name
    if p[j] and p[j].t == "id" then name = p[j].v; j = j + 1 end
    local isarr = false
    if isop(p[j], "[") then isarr = true; j = j + 1 + (isop(p[j + 1], "]") and 1 or 0) end
    local def
    if isop(p[j], "=") then def = slice(p, j + 1, #p) end
    params[#params + 1] = { ty = ty.ty, ref = ty.ref, name = name, default = def, arr = isarr }
  end
  return params
end

local function params_c(params)
  local s = {}
  for _, p in ipairs(params) do
    local cty = cname(p.ty)
    if p.ref then cty = cty .. "*" end
    if p.arr then s[#s + 1] = cty .. " " .. (p.name or "") .. "[]"
    else s[#s + 1] = cty .. " " .. (p.name or "") end
  end
  return table.concat(s, ", ")
end

local function reg_params(params)
  for _, p in ipairs(params) do
    if p.name then ST.sym[p.name] = { ty = p.arr and ("arr:" .. p.ty) or p.ty, ref = p.ref } end
  end
end

local function convert_function_body(T, bs, be, out)
  local saved = ST.sym
  convert_block(T, bs + 1, be - 1, out)
  ST.sym = saved
end

local function convert_class(T, i, out)
  local kw = T[i].v
  local nm = T[i + 1]
  if not nm or nm.t ~= "id" then fail("クラスの名前が読めません", T[i].l) end
  local name = nm.v
  local j = i + 2
  if isop(T[j], ":") then fail("継承には対応していません", T[j].l) end
  if not isop(T[j], "{") then
    if isop(T[j], ";") then return j + 1 end
    return nil
  end
  local ce = match_close(T, j)
  local cd = ST.classes[name]
  -- 本体を読む: データメンバ・メンバ関数・コンストラクタ
  local fields, methods = {}, {}
  local k = j + 1
  while k < ce do
    local t = T[k]
    if (t.v == "public" or t.v == "private" or t.v == "protected") and isop(T[k + 1], ":") then k = k + 2
    elseif t.t == "id" and t.v == "template" then fail("テンプレートには対応していません", t.l)
    elseif t.t == "id" and t.v == "virtual" then fail("仮想関数には対応していません", t.l)
    elseif t.t == "id" and t.v == name and isop(T[k + 1], "(") then
      -- コンストラクタ
      local pe = match_close(T, k + 1)
      local params = parse_params(T, k + 2, pe - 1)
      local q = pe + 1
      local inits = {}
      if isop(T[q], ":") then
        q = q + 1
        while not isop(T[q], "{") do
          local mname = T[q].v
          local oe = match_close(T, q + 1)
          inits[#inits + 1] = { name = mname, expr = slice(T, q + 2, oe - 1) }
          q = oe + 1
          if isop(T[q], ",") then q = q + 1 end
        end
      end
      local be = match_close(T, q)
      cd.ctors[#params] = { params = params, inits = inits, bs = q, be = be }
      k = be + 1
      if isop(T[k], ";") then k = k + 1 end
    elseif isop(t, "~") then fail("デストラクタには対応していません", t.l)
    elseif t.t == "id" and t.v == "operator" then fail("演算子のオーバーロードには対応していません", t.l)
    else
      local ty, q = read_type(T, k)
      if not ty then fail("クラスのメンバが読めません (`" .. tostring(t.v) .. "`)", t.l) end
      while true do
        local ptr = 0
        local nm2 = T[q]
        if not nm2 or nm2.t ~= "id" then fail("メンバの名前が読めません", t.l) end
        if isop(T[q + 1], "(") then
          -- メンバ関数
          local pe = match_close(T, q + 1)
          local params = parse_params(T, q + 2, pe - 1)
          local r = pe + 1
          while T[r] and T[r].t == "id" and (T[r].v == "const" or T[r].v == "override") do r = r + 1 end
          if isop(T[r], "{") then
            local be = match_close(T, r)
            cd.methods[nm2.v] = { params = params, rt = norm_ty(ty.ty), rty = ty, bs = r, be = be }
            k = be + 1
            if isop(T[k], ";") then k = k + 1 end
          else
            k = r + 1   -- 宣言だけ (本体は外): 対応していません
            fail("メンバ関数の本体は、クラスの中に書いてください", t.l)
          end
          break
        else
          local fty = ty.ty
          local fcty = cname(fty)
          local arrx
          local q2 = q + 1
          if isop(T[q2], "[") then local ce2 = match_close(T, q2); arrx = slice(T, q2, ce2); q2 = ce2 + 1; fty = "arr:" .. fty end
          local init
          if isop(T[q2], "=") then
            local e2 = q2 + 1; local d = 0
            while T[e2] do
              local x = T[e2]
              if x.t == "op" then if x.v == "(" or x.v == "{" or x.v == "[" then d = d + 1 elseif x.v == ")" or x.v == "}" or x.v == "]" then d = d - 1 elseif (x.v == "," or x.v == ";") and d == 0 then break end end
              e2 = e2 + 1
            end
            init = slice(T, q2 + 1, e2 - 1); q2 = e2
          end
          cd.members[nm2.v] = { ty = fty, cty = fcty, arr = arrx, init = init }
          fields[#fields + 1] = nm2.v
          if isop(T[q2], ",") then q = q2 + 1 else k = q2 + 1; break end
        end
      end
    end
  end
  cd.fields = fields
  return ce + 1
end

local function emit_class(T, name, out)
  local cd = ST.classes[name]
  -- struct 宣言
  local s = { "struct " .. name .. " {" }
  for _, f in ipairs(cd.fields) do
    local m = cd.members[f]
    local base = m.ty:match("^arr:(.+)$") or m.ty
    local arrs = ""
    if m.arr then local x = {}; for _, tt in ipairs(m.arr) do x[#x + 1] = tt.v end; arrs = table.concat(x, "") end
    s[#s + 1] = " " .. cname(base) .. " " .. f .. arrs .. ";"
  end
  if #cd.fields == 0 then s[#s + 1] = " int __dummy;" end
  s[#s + 1] = " };"
  s[#s + 1] = " typedef struct " .. name .. " " .. name .. ";"
  add_all(out, toks(table.concat(s, ""), 0))
  -- 関数の宣言 (前方参照のため)
  for mname, m in pairs(cd.methods) do
    local ps = params_c(m.params)
    add_all(out, toks(cname(m.rty.ty) .. (m.rty.ref and "*" or "") .. " " .. name .. "__" .. mname .. "(" .. name .. "* this" .. (#ps > 0 and ", " .. ps or "") .. ");", 0))
  end
  for n, c in pairs(cd.ctors) do
    local ps = params_c(c.params)
    add_all(out, toks("void " .. name .. "__init" .. n .. "(" .. name .. "* this" .. (#ps > 0 and ", " .. ps or "") .. ");", 0))
    add_all(out, toks(name .. "* " .. name .. "__new" .. n .. "(" .. ps .. ");", 0))
  end
  -- メンバ関数の本体
  local function body(bs, be, params, header, inits)
    local saved_sym, saved_cur = ST.sym, ST.cur
    ST.sym = {}
    reg_params(params)
    ST.cur = cd
    add_all(out, toks(header, T[bs].l))
    out[#out + 1] = tk("{")
    if inits then
      for _, f in ipairs(cd.fields) do
        local m = cd.members[f]
        local ie
        for _, it in ipairs(inits) do if it.name == f then ie = it.expr end end
        local src = ie or m.init
        if src then
          local ex = fix_expr(src)
          local ss = {}; for _, x in ipairs(ex) do ss[#ss + 1] = x.v end
          add_all(out, toks("this->" .. f .. " = " .. table.concat(ss, " ") .. ";", T[bs].l))
        end
      end
    end
    local tmp = {}
    convert_block(T, bs + 1, be - 1, tmp)
    add_all(out, tmp)
    out[#out + 1] = tk("}")
    ST.sym, ST.cur = saved_sym, saved_cur
  end
  for mname, m in pairs(cd.methods) do
    local ps = params_c(m.params)
    body(m.bs, m.be, m.params, cname(m.rty.ty) .. (m.rty.ref and "*" or "") .. " " .. name .. "__" .. mname .. "(" .. name .. "* this" .. (#ps > 0 and ", " .. ps or "") .. ")", nil)
  end
  for n, c in pairs(cd.ctors) do
    local ps = params_c(c.params)
    body(c.bs, c.be, c.params, "void " .. name .. "__init" .. n .. "(" .. name .. "* this" .. (#ps > 0 and ", " .. ps or "") .. ")", c.inits)
    local names = {}
    for _, p in ipairs(c.params) do names[#names + 1] = p.name end
    add_all(out, toks(name .. "* " .. name .. "__new" .. n .. "(" .. ps .. ") { " .. name .. "* p = (" .. name .. "*)malloc(sizeof(" .. name .. ")); " .. name .. "__init" .. n .. "(p" .. (#names > 0 and ", " .. table.concat(names, ", ") or "") .. "); return p; }", 0))
  end
end

local function vec_prelude(el)
  local vn = "vec_" .. el:gsub("[^%w]", "_")
  local cty = (el == "string") and "char*" or el
  local fill = (el == "double" or el == "float") and "0.0" or ((el == "string") and "0" or "0")
  return string.format([[
typedef struct %s { %s* d; int n; } %s;
void %s__push(%s* v, %s x) { if (v->n == 0) { v->d = (%s*)malloc(sizeof(%s)); } v->d[v->n] = x; v->n = v->n + 1; }
void %s__fill(%s* v, int n, %s x) { int i; v->d = (%s*)malloc(sizeof(%s)); for (i = 0; i < n; i++) { v->d[i] = x; } v->n = n; }
void %s__resize(%s* v, int n) { int i; if (v->n == 0) { v->d = (%s*)malloc(sizeof(%s)); } for (i = v->n; i < n; i++) { v->d[i] = %s; } v->n = n; }
]], vn, cty, vn, vn, vn, cty, cty, cty, vn, vn, cty, cty, cty, vn, vn, cty, cty, fill)
end

local STR_PRELUDE = [[
char* __sadd(char* a, char* b) { char* r = (char*)malloc(strlen(a) + strlen(b) + 1); strcpy(r, a); strcat(r, b); return r; }
char* __ssub(char* s, int p, int n) { int L = strlen(s); int i; char* r = (char*)malloc(L + 1); if (p > L) { p = L; } if (p + n > L) { n = L - p; } for (i = 0; i < n; i++) { r[i] = s[p + i]; } r[n] = 0; return r; }
int __sfind(char* s, char* t) { char* q = strstr(s, t); if (q == 0) { return -1; } return q - s; }
]]

function M.translate(src)
  ST = { sym = {}, classes = {}, funcs = {}, vecs = {}, arrlen = {}, consts = {}, cur = nil }
  local T = lex(src)
  -- 1 回目: クラスの名前と、関数の名前・引数 (参照・既定の引数)・戻り値の型を集める
  local depth, i = 0, 1
  while i <= #T do
    local t = T[i]
    if depth == 0 and t.t == "id" and (t.v == "class" or t.v == "struct") and T[i + 1] and T[i + 1].t == "id" and (isop(T[i + 2], "{") or isop(T[i + 2], ":")) then
      ST.classes[T[i + 1].v] = { name = T[i + 1].v, members = {}, methods = {}, ctors = {}, fields = {} }
    end
    if isop(t, "{") then depth = depth + 1 elseif isop(t, "}") then depth = depth - 1 end
    i = i + 1
  end
  depth, i = 0, 1
  while i <= #T do
    local t = T[i]
    if isop(t, "{") then depth = depth + 1; i = i + 1
    elseif isop(t, "}") then depth = depth - 1; i = i + 1
    elseif depth == 0 and t.t == "id" and (t.v == "class" or t.v == "struct") and ST.classes[T[i + 1] and T[i + 1].v or ""] and isop(T[i + 2], "{") then
      i = match_close(T, i + 2) + 1
    elseif depth == 0 and t.t == "id" then
      local ty, j = read_type(T, i)
      if ty and T[j] and T[j].t == "id" and isop(T[j + 1], "(") then
        local pe = match_close(T, j + 1)
        local ok, params = pcall(parse_params, T, j + 2, pe - 1)
        if ok and (isop(T[pe + 1], "{") or isop(T[pe + 1], ";")) then
          ST.funcs[T[j].v] = { params = params, rt = ty }
          FN_RET[T[j].v] = norm_ty(ty.ty)
        end
        i = pe + 1
      else i = i + 1 end
    else i = i + 1 end
  end
  -- 2 回目: 変換
  local out = {}
  ST.sym = {}
  i = 1
  local pre = {}
  while i <= #T do
    local t = T[i]
    if t.t == "pp" then
      local v = t.v
      if v:match("^#%s*include") then
        local hdr = v:match("<(.-)>") or ""
        local map = { cmath = "math.h", cstdio = "stdio.h", cstdlib = "stdlib.h", cstring = "string.h", cctype = "ctype.h", ctime = "time.h", climits = "limits.h", cfloat = "float.h" }
        if map[hdr] then pre[#pre + 1] = { t = "pp", v = "#include <" .. map[hdr] .. ">", l = t.l } end
      else
        local dn, dv = v:match("^#%s*define%s+([%w_]+)%s+(%d+)%s*$")
        if dn then ST.consts[dn] = tonumber(dv) end
        out[#out + 1] = t
      end
      i = i + 1
    elseif t.t == "id" and (t.v == "using") then
      local e = i; while T[e] and not isop(T[e], ";") do e = e + 1 end
      i = e + 1
    elseif t.t == "id" and t.v == "namespace" then
      fail("namespace の定義には対応していません (using namespace std; は使えます)", t.l)
    elseif t.t == "id" and t.v == "template" then
      fail("テンプレートには対応していません", t.l)
    elseif t.t == "id" and (t.v == "class" or t.v == "struct") and ST.classes[T[i + 1] and T[i + 1].v or ""] and (isop(T[i + 2], "{") or isop(T[i + 2], ":")) then
      local nxt = convert_class(T, i, out)
      emit_class(T, T[i + 1].v, out)
      i = nxt
      if isop(T[i], ";") then i = i + 1 end
    else
      local ty, j = read_type(T, i)
      if ty and T[j] and T[j].t == "id" and isop(T[j + 1], "(") and ST.funcs[T[j].v] then
        -- 関数の定義・宣言
        local fd = ST.funcs[T[j].v]
        local pe = match_close(T, j + 1)
        local rty = cname(ty.ty)
        local hdr = rty .. (ty.ref and "*" or "") .. " " .. T[j].v .. "(" .. params_c(fd.params) .. ")"
        if isop(T[pe + 1], ";") then
          add_all(out, toks(hdr .. ";", t.l)); i = pe + 2
        else
          local be = match_close(T, pe + 1)
          local saved_sym = ST.sym
          ST.sym = {}
          reg_params(fd.params)
          ST.cur = nil
          add_all(out, toks(hdr, t.l)); out[#out + 1] = tk("{")
          convert_block(T, pe + 2, be - 1, out)
          out[#out + 1] = tk("}")
          ST.sym = saved_sym
          i = be + 1
        end
      elseif ty then
        -- 大域変数
        local e = i; local d = 0
        while T[e] do
          local x = T[e]
          if x.t == "op" then
            if x.v == "(" or x.v == "[" or x.v == "{" then d = d + 1 elseif x.v == ")" or x.v == "]" or x.v == "}" then d = d - 1
            elseif x.v == ";" and d == 0 then break end
          end
          e = e + 1
        end
        convert_decl(T, i, ty, j, e, out)
        i = e + 1
      else
        out[#out + 1] = t; i = i + 1
      end
    end
  end
  -- 出力 (行番号をなるべく保つ)
  local buf, line = {}, 1
  local function put(s) buf[#buf + 1] = s end
  for _, p in ipairs(pre) do put(p.v); put("\n") end
  local pre_lines = #pre
  line = 1 + pre_lines
  local def_order = {}
  for _, t in ipairs(out) do
    if t.t == "pp" then put("\n" .. t.v .. "\n"); line = line + 2
    else
      if t.l and t.l > 0 and t.l > line - pre_lines then
        while line - pre_lines < t.l do put("\n"); line = line + 1 end
      end
      put(t.v); put(" ")
    end
  end
  local body = table.concat(buf)
  local pro = {}
  if body:find("__sadd", 1, true) or body:find("__ssub", 1, true) or body:find("__sfind", 1, true) then pro[#pro + 1] = (STR_PRELUDE:gsub("\n", " ")) end
  local els = {}
  for el in pairs(ST.vecs) do els[#els + 1] = el end
  table.sort(els)
  for _, el in ipairs(els) do pro[#pro + 1] = (vec_prelude(el):gsub("\n", " ")) end
  local text = "#include <stdio.h>\n#include <stdlib.h>\n#include <string.h>\n#include <math.h>\n" .. body
  if #pro > 0 then
    -- 補助の関数は、本体の前に 1 行で置く (本体の行番号は、ほぼ保たれる)
    text = "#include <stdio.h>\n#include <stdlib.h>\n#include <string.h>\n#include <math.h>\n" .. table.concat(pro, " ") .. "\n" .. body
  end  return text
end

return M
