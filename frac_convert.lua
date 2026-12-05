-- texlua 開発用\frac_convert.lua [--apply] ファイル...
-- ProTeX の TeX 記法の式のうち、半コメント文 (halfcomment) と %@ 行の中だけの「a/b」を \frac{a}{b} に直す。本文は触らない。
-- 既定は確認だけ (ファイルは変えない)。--apply を付けると書き換える (元は .bak-before-frac に控える)。
local apply = false
local files = {}
for _, a in ipairs(arg) do if a == "--apply" then apply = true else files[#files + 1] = a end end

local function esc(s, j) return j > 1 and s:sub(j - 1, j - 1) == "\\" end
local PAIR = { [")"] = "(", ["}"] = "{", ["]"] = "[" }
local function back_group(s, q)
  local close = s:sub(q, q); local open = PAIR[close]
  local d, j = 0, q
  while j >= 1 do
    local c = s:sub(j, j)
    if c == close and not esc(s, j) then d = d + 1
    elseif c == open and not esc(s, j) then d = d - 1; if d == 0 then return j end end
    j = j - 1
  end
end
local function fwd_group(s, i)
  local open = s:sub(i, i); local close = ({ ["("] = ")", ["{"] = "}", ["["] = "]" })[open]
  local d, j = 0, i
  while j <= #s do
    local c = s:sub(j, j)
    if c == open and not esc(s, j) then d = d + 1
    elseif c == close and not esc(s, j) then d = d - 1; if d == 0 then return j end end
    j = j + 1
  end
end

-- 左の因子の先頭の位置
local function left_factor(s, p)
  while p >= 1 and s:sub(p, p):match("%s") do p = p - 1 end
  if p < 1 then return nil end
  local q = p
  while q >= 1 do                                    -- 上付き・下付き
    local c = s:sub(q, q)
    if c == "}" then
      local o = back_group(s, q); if not o then return nil end
      local pre = s:sub(o - 1, o - 1)
      if pre == "^" or pre == "_" then q = o - 2 else break end
    elseif c:match("%w") and s:sub(q - 1, q - 1):match("[%^_]") then q = q - 2
    else break end
  end
  if q < 1 then return nil end
  local c = s:sub(q, q)
  if c == ")" then
    local o = back_group(s, q); if not o then return nil end
    local b = o - 1
    if s:sub(b, b) == "}" then
      local o2 = back_group(s, b)
      if o2 then
        local cmd = s:sub(1, o2 - 1):match("\\(%a+)$")
        if cmd == "mathrm" or cmd == "operatorname" then return o2 - #cmd - 1 end
      end
    else
      local cmd = s:sub(1, b):match("\\(%a+)$")
      if cmd then return b - #cmd end
    end
    return o
  elseif c == "}" then
    local o = back_group(s, q); if not o then return nil end
    local b = o - 1
    if s:sub(b, b) == "}" then
      local o2 = back_group(s, b)
      if o2 then local cmd = s:sub(1, o2 - 1):match("\\(%a+)$"); if cmd then return o2 - #cmd - 1 end end
    end
    local cmd = s:sub(1, o - 1):match("\\(%a+)$")
    if cmd then return o - #cmd - 1 end
    if s:sub(b, b) == "]" then
      local o3 = back_group(s, b)
      if o3 then local cmd2 = s:sub(1, o3 - 1):match("\\(%a+)$"); if cmd2 then return o3 - #cmd2 - 1 end end
    end
    return o
  else
    local j = q
    while j >= 1 and s:sub(j, j):match("[%w%.]") do j = j - 1 end
    if j == q then return nil end
    if s:sub(j, j) == "\\" then return j end
    return j + 1
  end
end

-- 右の因子の終わりの位置
local function right_factor(s, p)
  local i = p
  while s:sub(i, i):match("%s") do i = i + 1 end
  if s:sub(i, i) == "-" or s:sub(i, i) == "+" then
    i = i + 1
    while s:sub(i, i):match("%s") do i = i + 1 end
  end
  local c = s:sub(i, i)
  local e
  if c == "(" or c == "{" then e = fwd_group(s, i)
  elseif c == "\\" then
    local cmd = s:match("^\\(%a+)", i)
    if not cmd then return nil end
    local j = i + 1 + #cmd
    if s:sub(j, j) == "[" then local g = fwd_group(s, j); if not g then return nil end; j = g + 1 end
    if s:sub(j, j) == "{" then
      local g = fwd_group(s, j); if not g then return nil end
      j = g + 1
      if (cmd == "frac" or cmd == "dfrac" or cmd == "tfrac" or cmd == "binom") and s:sub(j, j) == "{" then
        g = fwd_group(s, j); if not g then return nil end
        j = g + 1
      end
      if (cmd == "mathrm" or cmd == "operatorname") and s:sub(j, j) == "(" then
        g = fwd_group(s, j); if not g then return nil end
        j = g + 1
      end
    elseif s:sub(j, j) == "(" then
      local g = fwd_group(s, j); if not g then return nil end
      j = g + 1
    end
    e = j - 1
  elseif c:match("[%w%.]") then
    local j = i
    while s:sub(j + 1, j + 1):match("[%w%.]") do j = j + 1 end
    e = j
  else return nil end
  if not e then return nil end
  while true do                                      -- 上付き・下付き
    local n = e + 1
    local ch = s:sub(n, n)
    if ch == "^" or ch == "_" then
      local nx = s:sub(n + 1, n + 1)
      if nx == "{" then local g = fwd_group(s, n + 1); if not g then break end; e = g
      elseif nx:match("%w") then e = n + 1
      elseif nx == "\\" then local cmd = s:match("^\\%a+", n + 1); e = n + #cmd
      else break end
    else break end
  end
  return e
end

local function unparen(x)
  if x:sub(1, 1) == "(" and fwd_group(x, 1) == #x then return x:sub(2, -2) end
  return x
end

-- 1 つの式を直す。戻り値: 新しい式, 直せなかった理由 (nil なら成功)
local function convert_expr(s)
  if not s:find("/", 1, true) then return s end
  if s:find("\\left", 1, true) or s:find("\\right", 1, true) then return s, "\\left \\right を含むので手で直してください" end
  -- \text{...} \mathrm{...} の中の / は文字なので守る
  s = s:gsub("(\\text%b{})", function(g) return (g:gsub("/", "\1")) end)
  s = s:gsub("(\\mathrm%b{})", function(g) return (g:gsub("/", "\1")) end)
  local guard = 0
  while true do
    guard = guard + 1
    if guard > 200 then return (s:gsub("\1", "/")), "変換が終わりませんでした" end
    local k = s:find("/", 1, true)
    if not k then break end
    local ls = left_factor(s, k - 1)
    local re = right_factor(s, k + 1)
    if not ls or not re then return (s:gsub("\1", "/")), "/ の前後の式を読み取れませんでした" end
    local lstr, rstr = s:sub(ls, (s:sub(1, k - 1):match("^(.-)%s*$")):len()), s:sub(k + 1, re):match("^%s*(.-)$")
    s = s:sub(1, ls - 1) .. "\\frac{" .. unparen(lstr) .. "}{" .. unparen(rstr) .. "}" .. s:sub(re + 1)
  end
  return (s:gsub("\1", "/"))
end

local function split_comment(line)
  local i, n = 1, #line
  while i <= n do
    local c = line:sub(i, i)
    if c == "\\" then
      if line:sub(i, i + 5) == "\\text{" then local g = fwd_group(line, i + 5); i = (g or n) + 1 else i = i + 2 end
    elseif c == "%" then return line:sub(1, i - 1), line:sub(i)
    else i = i + 1 end
  end
  return line, ""
end

local function convert_line(line)
  local cr = line:match("\r$") and "\r" or ""
  local body = line:gsub("\r$", "")
  local prefix, rest = "", body
  local at = body:match("^(%s*%%@%s?)")
  if at then prefix = at; rest = body:sub(#at + 1) end
  local code, comment = split_comment(rest)
  local new, why = convert_expr(code)
  return prefix .. new .. comment .. cr, why
end


local CODEENV = { python = 1, fortran = 1, c = 1 }

for _, path in ipairs(files) do
  local f = assert(io.open(path, "rb")); local data = f:read("*a"); f:close()
  local bom = data:sub(1, 3) == "\239\187\191"
  if bom then data = data:sub(4) end
  local out, changed, problems = {}, 0, {}
  local in_half, in_code, in_comment = false, nil, false
  local no = 0
  for line in (data):gmatch("([^\n]*\n?)") do
    if line == "" then break end
    no = no + 1
    local body = line:gsub("[\r\n]+$", "")
    local nl = line:sub(#body + 1)
    local s = body:match("^%s*(.-)%s*$")
    local newbody = body
    if in_comment then
      if s:match("^\\end%s*{t?l?comment}") then in_comment = false end
    elseif s:match("^\\begin%s*{t?l?comment}") then in_comment = true
    elseif in_code then
      if s:match("^\\end%s*{" .. in_code .. "}") then in_code = nil end
    else
      local en = s:match("^\\begin%s*{(%a+)}")
      if en and CODEENV[en] and in_half then in_code = en
      elseif s:match("^\\begin%s*{halfcomment}") or s:match("^\\begin%s*{tlhide}") then in_half = true
      elseif s:match("^\\end%s*{halfcomment}") or s:match("^\\end%s*{tlhide}") then in_half = false
      elseif in_half or s:match("^%%@") then
        if not s:match("^\\begin") and not s:match("^\\end") then
          local nb, why = convert_line(body)
          if why then problems[#problems + 1] = no .. " 行目: " .. why .. "  | " .. body:sub(1, 90) end
          if nb ~= body then
            changed = changed + 1
            if not apply then print(("%d 行目:\n  - %s\n  + %s"):format(no, body:sub(1, 160), nb:sub(1, 160))) end
          end
          newbody = nb
        end
      end
    end
    out[#out + 1] = newbody .. nl
  end
  print(("%s: %d 行を直しました%s"):format(path, changed, apply and "" or " (確認だけ)"))
  for _, p in ipairs(problems) do print("  要確認: " .. p) end
  if apply and changed > 0 then
    local bf = io.open(path .. ".bak-before-frac", "wb"); bf:write((bom and "\239\187\191" or "") .. data); bf:close()
    local w = io.open(path, "wb"); w:write((bom and "\239\187\191" or "") .. table.concat(out)); w:close()
  end
end
