-- texlua 開発用\rename_names.lua [--apply] ファイル.tex
-- 半コメント文・%@ 行・data 環境で定義した 2 文字以上の名前 \mathrm{Tad} を、「1 文字 + 添え字」 T_{ad} に直す。
--   \mathrm{Tad}      → T_{ad}
--   \mathrm{Tad}_{i}  → T_{ad,i}      (リストの i 番目)
-- 本文の \tl{\mathrm{Tad}} や gnuplot の data= の中の名前も同じに直す。--apply なしは確認だけ。元は .bak-before-rename に控える。
local apply, path = false, nil
for _, a in ipairs(arg) do if a == "--apply" then apply = true else path = a end end
local f = assert(io.open(path, "rb")); local data = f:read("*a"); f:close()
local bom = data:sub(1, 3) == "\239\187\191"
if bom then data = data:sub(4) end

local names, order = {}, {}
local function add(nm) if #nm >= 2 and not names[nm] then names[nm] = true; order[#order + 1] = nm end end
local funcs = {}
for ln in (data .. "\n"):gmatch("([^\n]*)\n") do
  local s = ln:gsub("\r$", "")
  local fn = s:match("^%s*\\mathrm{(%w+)}%s*%(")        -- 関数の定義 \mathrm{vres}(v) = ...
  if fn then funcs[fn] = true end
  local nm = s:match("^%s*%%?@?%s*\\mathrm{(%w+)}%s*=") or s:match("^%s*\\data{%s*(%w+)%s*=")
  if nm then add(nm) end
end
for fn in pairs(funcs) do names[fn] = nil end

local function split(nm) return nm:sub(1, 1), nm:sub(2) end
-- 衝突の確認: 添え字が 1 文字で、その文字が別の変数名 (1 文字) と同じだと、添え字が値に読まれてしまう
local single = {}
for ln in (data .. "\n"):gmatch("([^\n]*)\n") do
  local s = ln:gsub("\r$", "")
  local one = s:match("^%s*%%?@?%s*\\mathrm{(%w)}%s*=") or s:match("^%s*%%?@?%s*(%a)%s*=[^=]") or s:match("^%s*\\data{%s*(%w)%s*=")
  if one then single[one] = true end
end
for lp in data:gmatch(",%s*(%a)%s*,%s*[%w%-%+]+%s*,%s*[%w%-%+]+%s*[%),]") do single[lp] = true end
local problems = {}
local keys = {}
for _, nm in ipairs(order) do
  if names[nm] then
    local b, rest = split(nm)
    local key = b .. "_" .. rest
    if keys[key] then problems[#problems + 1] = nm .. " は " .. keys[key] .. " と同じ T_{..} になります" end
    keys[key] = nm
    if #rest == 1 and single[rest] then problems[#problems + 1] = nm .. " → " .. b .. "_{" .. rest .. "}: 添え字 " .. rest .. " が変数名と同じです" end
  end
end

local count = 0
local function conv(nm, idx)
  local b, rest = split(nm)
  count = count + 1
  if idx then return b .. "_{" .. rest .. "," .. idx .. "}" end
  return b .. "_{" .. rest .. "}"
end
local out = data
-- \mathrm{名前}_{添字} と \mathrm{名前}_x
out = out:gsub("\\mathrm{(%w+)}_(%b{})", function(nm, g)
  if names[nm] then return conv(nm, g:sub(2, -2)) end
end)
out = out:gsub("\\mathrm{(%w+)}_(%w)", function(nm, c)
  if names[nm] then return conv(nm, c) end
end)
out = out:gsub("\\mathrm{(%w+)}", function(nm)
  if names[nm] then return conv(nm) end
end)
-- \data{名前 = ...} と gnuplot の data= (キーの形 T_ad)
out = out:gsub("\\data{(%s*)(%w+)(%s*=)", function(sp, nm, eq)
  if names[nm] then local b, rest = split(nm); return "\\data{" .. sp .. b .. "_{" .. rest .. "}" .. eq end
end)
out = out:gsub("(\\begin{gnuplot}%[)([^\r\n]*)(%])", function(a, opts, c)
  local o2 = opts:gsub("(data%d*=)([^,]*)", function(k, v)
    local ws = {}
    for w in v:gmatch("%S+") do
      if names[w] then local b, rest = split(w); w = b .. "_" .. rest end
      ws[#ws + 1] = w
    end
    return k .. table.concat(ws, " ")
  end)
  return a .. o2 .. c
end)

-- 定義は \equiv で書く: 半コメント文と %@ 行の「名前 = 式」の最初の = を \equiv に直す (\data{名前 = 範囲} も)
local function first_eq(s)
  local depth = 0
  local i = 1
  while i <= #s do
    local c = s:sub(i, i)
    if c == "\\" then i = i + 2
    else
      if c == "{" or c == "(" or c == "[" then depth = depth + 1
      elseif c == "}" or c == ")" or c == "]" then depth = depth - 1
      elseif c == "=" and depth == 0 then
        local p, n = s:sub(i - 1, i - 1), s:sub(i + 1, i + 1)
        if p ~= "<" and p ~= ">" and p ~= "!" and p ~= "=" and n ~= "=" then return i end
      end
      i = i + 1
    end
  end
end
local equiv_count = 0
do
  local lines, in_half = {}, false
  for ln in (out .. "\n"):gmatch("([^\n]*)\n") do lines[#lines + 1] = ln end
  if lines[#lines] == "" then lines[#lines] = nil end
  for k, ln in ipairs(lines) do
    local cr = ln:match("\r$") and "\r" or ""
    local s = ln:gsub("\r$", "")
    local t = s:match("^%s*(.-)%s*$")
    if t:match("^\\begin%s*{halfcomment}") then in_half = true
    elseif t:match("^\\end%s*{halfcomment}") then in_half = false
    elseif t:match("^\\data{") then
      local i = first_eq(t:sub(7))
      if i and not t:find("\\equiv", 1, true) then
        local pre = s:match("^%s*")
        local body = t:sub(7)
        lines[k] = pre .. "\\data{" .. body:sub(1, i - 1):gsub("%s+$", "") .. " \\equiv " .. body:sub(i + 1):gsub("^%s+", "") .. cr
        equiv_count = equiv_count + 1
      end
    elseif (in_half or t:match("^%%@")) and not t:match("^%%[^@]") and not t:match("^\\begin") and not t:match("^\\end") and not t:match("^\\text")
           and not t:match("^\\import") and not t:match("^\\sheet") and not t:find("\\equiv", 1, true) then
      local pre = s:match("^%s*%%@%s?") or s:match("^%s*")
      local body = s:sub(#pre + 1)
      local i = first_eq(body)
      if i and body:sub(1, i - 1):match("^[%a\\]") and not body:sub(1, i - 1):match("^\\text") then
        lines[k] = pre .. body:sub(1, i - 1):gsub("%s+$", "") .. " \\equiv " .. body:sub(i + 1):gsub("^%s+", "") .. cr
        equiv_count = equiv_count + 1
      end
    end
  end
  out = table.concat(lines, "\n") .. "\n"
  if not data:match("\n$") then out = out:sub(1, -2) end
end

print(("\\equiv に直した定義 %d 行"):format(equiv_count))
print(("名前 %d 個 (2 文字以上で定義されたもの), 置き換え %d か所"):format(#order - (function() local n = 0 for fn in pairs(funcs) do n = n + 1 end return n end)(), count))
for _, p in ipairs(problems) do print("要確認: " .. p) end
if not apply then
  local shown = 0
  for _, nm in ipairs(order) do if names[nm] and shown < 25 then local b, r = split(nm); print("  " .. nm .. " → " .. b .. "_{" .. r .. "}"); shown = shown + 1 end end
else
  local bf = io.open(path .. ".bak-before-rename", "wb"); bf:write((bom and "\239\187\191" or "") .. data); bf:close()
  local w = io.open(path, "wb"); w:write((bom and "\239\187\191" or "") .. out); w:close()
  print("書き換えました")
end
