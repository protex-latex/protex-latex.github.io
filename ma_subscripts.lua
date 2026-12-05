-- texlua 開発用\ma_subscripts.lua [--apply] ファイル.tex
-- 添え字が物理量でない (ラベルの) ときは立体なので、T_{ad} → T_{\ma{ad}}、T_{ad,i} → T_{\ma{ad},i} に直す。
--   対象: 半コメント文の中、%@ 行、\data{...}、\pt{...} \ps{...} \tl{...} の中。(本文の普通の数式には触らない)
--   添え字が 1 文字の i j k l m n は番号 (変数) なので、そのまま。数字・\infty などもそのまま。
local apply, path = false, nil
for _, a in ipairs(arg) do if a == "--apply" then apply = true else path = a end end
local f = assert(io.open(path, "rb")); local data = f:read("*a"); f:close()
local bom = data:sub(1, 3) == "\239\187\191"
if bom then data = data:sub(4) end

local GREEK = {}
for w in ("alpha beta gamma delta epsilon varepsilon zeta eta theta kappa lambda mu nu xi rho sigma phi varphi chi psi omega Delta Omega Sigma"):gmatch("%a+") do GREEK[w] = true end
local INDEX = { i = 1, j = 1, k = 1, l = 1, m = 1, n = 1 }
local count = 0

local function match_brace(s, i)
  local d = 0
  for j = i, #s do
    local c = s:sub(j, j)
    if c == "\\" then -- skip
    elseif c == "{" then d = d + 1
    elseif c == "}" then d = d - 1; if d == 0 then return j end end
  end
end

local function conv(s)
  local out, pos = {}, 1
  while true do
    local a, b, base = s:find("(\\?%a+)_{", pos)
    if not a then break end
    local close = match_brace(s, b)
    local ok = false
    local label, rest
    if close then
      local inner = s:sub(b + 1, close - 1)
      label, rest = inner:match("^(%a[%w]*)(.*)$")
      if label and (rest == "" or rest:sub(1, 1) == ",") then
        if base:sub(1, 1) == "\\" then ok = GREEK[base:sub(2)] or false
        else
          ok = (#base == 1)
          local prev = s:sub(a - 1, a - 1)
          if a > 1 and prev:match("[%a\\]") then ok = false end          -- 2T_{bd} の 2 のように数字が前にあるのはよい
        end
        if ok and #label == 1 and INDEX[label] and rest == "" then ok = false end
      end
    end
    if ok then
      count = count + 1
      out[#out + 1] = s:sub(pos, b) .. "\\ma{" .. label .. "}" .. conv(rest) .. "}"      -- 続き (i+n_{hd} など) の中も直す
      pos = close + 1
    else
      out[#out + 1] = s:sub(pos, b); pos = b + 1
    end
  end
  out[#out + 1] = s:sub(pos)
  return table.concat(out)
end

-- コメント (% 以降、\% は除く) を分ける
local function split_comment(line)
  local i = 1
  while i <= #line do
    local c = line:sub(i, i)
    if c == "\\" then i = i + 2
    elseif c == "%" then return line:sub(1, i - 1), line:sub(i)
    else i = i + 1 end
  end
  return line, ""
end

local function conv_commands(s)       -- 本文: \pt{..} \ps{..} \tl..{..} の中だけ
  local out, pos = {}, 1
  while true do
    local a, b = s:find("\\(%a+)", pos)
    if not a then break end
    local name = s:sub(a + 1, b)
    if name == "pt" or name == "ps" or name:match("^tl%a*$") then
      local k = b + 1
      if s:sub(k, k) == "[" then local e = s:find("]", k, true); if e then k = e + 1 end end
      while s:sub(k, k) == " " do k = k + 1 end
      if s:sub(k, k) == "{" then
        local close = match_brace(s, k)
        if close then
          out[#out + 1] = s:sub(pos, k)
          out[#out + 1] = conv(s:sub(k + 1, close - 1))
          out[#out + 1] = "}"
          pos = close + 1
          goto continue
        end
      end
    end
    out[#out + 1] = s:sub(pos, b); pos = b + 1
    ::continue::
  end
  out[#out + 1] = s:sub(pos)
  return table.concat(out)
end

local lines, in_half = {}, false
for ln in (data .. "\n"):gmatch("([^\n]*)\n") do lines[#lines + 1] = ln end
if lines[#lines] == "" then lines[#lines] = nil end
for k, ln in ipairs(lines) do
  local cr = ln:match("\r$") and "\r" or ""
  local s = ln:gsub("\r$", "")
  local t = s:match("^%s*(.-)%s*$")
  local new = s
  if t:match("^\\begin%s*{halfcomment}") then in_half = true
  elseif t:match("^\\end%s*{halfcomment}") then in_half = false
  elseif t:match("^\\begin") or t:match("^\\end") or t:match("^\\import") or t:match("^\\sheet") then
    -- そのまま
  elseif in_half or t:match("^%%@") or t:match("^\\data{") then
    local code, comment = split_comment(s)
    if t:match("^%%@") then
      local pre = s:match("^%s*%%@%s?")
      new = pre .. conv(s:sub(#pre + 1))
    else new = conv(code) .. comment end
  elseif s:find("\\pt", 1, true) or s:find("\\ps", 1, true) or s:find("\\tl", 1, true) then
    new = conv_commands(s)
  end
  lines[k] = new .. cr
end
local out = table.concat(lines, "\n") .. "\n"
if not data:match("\n$") then out = out:sub(1, -2) end
print(("添え字を \\ma{} に直した箇所: %d"):format(count))
if apply then
  local bf = io.open(path .. ".bak-before-ma", "wb"); bf:write((bom and "\239\187\191" or "") .. data); bf:close()
  local w = io.open(path, "wb"); w:write((bom and "\239\187\191" or "") .. out); w:close()
  print("書き換えました")
end
