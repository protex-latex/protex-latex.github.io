-- protex_xl.lua : Excel (.xlsx) の読み込み (K1:K3) と Gnuplot の図 (環境 gnuplot)
-- build_sty.ps1 が protex.sty の末尾に埋め込む。 (P, esc_text, warn) を受け取る。
local P, esc_text, warn = ...

----------------------------------------------------------------------
-- Excel
--   \protexdata{データ.xlsx}            既定のファイルを決める。書かなければ、フォルダに .xlsx が 1 つだけのときそれを使う
--   \protexdata{データ.xlsx}{Sheet2}    既定のシートも決める
--   式の中で  K1:K3   Sheet2!K1:K3   と書くと、その範囲の数のリストになる。 \mathrm{mean}(K1:K3) で平均 ± 不確かさ
----------------------------------------------------------------------
local XL = { cache = {} }
P.XL = XL

local function col_num(s)
  local n = 0
  for i = 1, #s do n = n * 26 + (s:byte(i) - 64) end
  return n
end
XL.col_num = col_num

local function unxml(s)
  s = s:gsub("&lt;", "<"):gsub("&gt;", ">"):gsub("&quot;", '"'):gsub("&apos;", "'")
  s = s:gsub("&#(%d+);", function(d) return utf8.char(tonumber(d)) end)
  s = s:gsub("&#x(%x+);", function(d) return utf8.char(tonumber(d, 16)) end)
  return (s:gsub("&amp;", "&"))
end

local function read_entry(z, name)
  local f = z:open(name)
  if not f then return nil end
  local data = f:read("*a")
  f:close()
  return data
end

-- ファイルを探す (文書のフォルダ)
local function find_xlsx()
  if XL.file then return XL.file end
  local found = {}
  if lfs then
    for fn in lfs.dir(".") do
      if fn:lower():match("%.xlsx$") and not fn:match("^~%$") then found[#found + 1] = fn end
    end
  end
  if #found == 1 then return found[1] end
  if #found == 0 then error("Excel のファイルがありません。文書の先頭近くに \\protexdata{ファイル名.xlsx} と書いてください") end
  error("フォルダに .xlsx が " .. #found .. " 個あります。どれを使うか、\\protexdata{ファイル名.xlsx} と書いてください")
end

local function load_book(path)
  if XL.cache[path] then return XL.cache[path] end
  if not zip or not zip.open then error("この LuaTeX には zip が無く、Excel を読めません") end
  local z = zip.open(path)
  if not z then
    -- Excel で開いたままだと、ファイルが占有されて読めない。そのときは PowerShell で写しを作って読む
    if status and status.shell_escape == 1 and lfs then
      lfs.mkdir("_protex_xl")
      local copy = "_protex_xl/book.xlsx"
      local p = io.popen('powershell -NoProfile -Command "Copy-Item -LiteralPath \'' .. path:gsub("'", "''") .. '\' -Destination \'' .. copy .. '\' -Force" 2>&1')
      if p then p:read("*a"); p:close() end
      z = zip.open(copy)
    end
    if not z then
      error("Excel のファイルを開けません: " .. path .. " (Excel で開いたままなら閉じるか、文書のフォルダに .latexmkrc を置いて -shell-escape で組版してください)")
    end
  end
  local book = { sheets = {}, order = {}, strings = {} }
  local ss = read_entry(z, "xl/sharedStrings.xml")
  if ss then
    for si in ss:gmatch("<si>(.-)</si>") do
      local t = {}
      for x in si:gmatch("<t[^>]*>(.-)</t>") do t[#t + 1] = unxml(x) end
      book.strings[#book.strings + 1] = table.concat(t)
    end
  end
  local wb = read_entry(z, "xl/workbook.xml") or ""
  local rels = read_entry(z, "xl/_rels/workbook.xml.rels") or ""
  local target = {}
  for tag in rels:gmatch("<Relationship%s([^>]-)/?>") do
    local id, tg = tag:match('Id="([^"]*)"'), tag:match('Target="([^"]*)"')
    if id and tg then target[id] = tg end
  end
  for tag in wb:gmatch("<sheet%s([^>]-)/?>") do
    local nm = tag:match('name="([^"]*)"')
    local rid = tag:match('r:id="([^"]*)"')
    if nm and rid and target[rid] then
      local tg = target[rid]:gsub("^/", ""):gsub("^xl/", "")
      book.order[#book.order + 1] = { name = unxml(nm), part = "xl/" .. tg }
    end
  end
  book.z = z
  XL.cache[path] = book
  return book
end

local function load_sheet(book, sh)
  if sh.cells then return sh.cells end
  local xml = read_entry(book.z, sh.part)
  if not xml then error("シートを読めません: " .. sh.name) end
  local cells, decs = {}, {}
  for attrs, body in xml:gmatch("<c%s([^>]-)>(.-)</c>") do
    local ref, ty = attrs:match('r="([A-Z]+%d+)"'), attrs:match('t="(%a+)"')
    if ref then
      local v = body:match("<v>(.-)</v>")
      local val
      if ty == "s" and v then val = book.strings[tonumber(v) + 1]
      elseif ty == "inlineStr" then val = unxml(body:match("<t[^>]*>(.-)</t>") or "")
      elseif ty == "str" or ty == "e" then val = v and unxml(v)
      elseif ty == "b" then val = (v == "1") and 1 or 0
      elseif v then val = tonumber(v) end
      -- 数の形をした文字セル ("1234.30") は数にし、書かれた小数の桁を覚える (末尾の 0 も有効数字)
      if type(val) == "string" then
        local s = val:match("^%s*(.-)%s*$")
        if s:match("^[-+]?%d+%.?%d*$") or s:match("^[-+]?%.%d+$") or s:match("^[-+]?%d*%.?%d+[eE][-+]?%d+$") then
          local n = tonumber(s)
          if n then
            val = n
            decs[ref] = #(s:match("^[^eE]*%.(%d+)") or "")
          end
        end
      end
      if val ~= nil then cells[ref] = val end
    end
  end
  sh.decs = decs
  sh.cells = cells
  return cells
end

-- "Sheet!K1:K3" や "K1:K3" → 数のリスト (1 列か 1 行)。2 次元のときは行ごとのリストのリスト
function XL.range(spec)
  spec = spec:gsub("%$", "")
  local sheet, c1, r1, c2, r2 = spec:match("^(.-)!?([A-Z]+)(%d+):([A-Z]+)(%d+)$")
  if not c1 then error("Excel の範囲を読めません: " .. spec .. " (例: K1:K3)") end
  if sheet == "" then sheet = nil end
  local path = find_xlsx()
  local book = load_book(path)
  local sh
  local want = sheet or XL.sheet
  if want then
    for _, s in ipairs(book.order) do if s.name == want then sh = s end end
    if not sh then error("シート「" .. want .. "」がありません (" .. path .. ")") end
  else sh = book.order[1] end
  if not sh then error("シートがありません: " .. path) end
  local cells = load_sheet(book, sh)
  local a, b = col_num(c1), col_num(c2)
  local ra, rb = tonumber(r1), tonumber(r2)
  if a > b then a, b = b, a end
  if ra > rb then ra, rb = rb, ra end
  local function colname(n)
    local s = ""
    while n > 0 do local m = (n - 1) % 26; s = string.char(65 + m) .. s; n = (n - 1 - m) // 26 end
    return s
  end
  local rows = {}
  for r = ra, rb do
    local row = {}
    for c = a, b do
      local v = cells[colname(c) .. r]
      if v == nil then error("空のセルがあります: " .. colname(c) .. r .. " (" .. path .. ")") end
      row[#row + 1] = v
    end
    rows[#rows + 1] = row
  end
  -- 不確かさのない測定値には、「最小の目盛り / (2√3)」を不確かさとして付ける (√3 は数値にする: 2√3 = 3.4641016)。
  -- 最小の目盛りは、範囲の中で最も細かい小数の桁 (81 と 75.8 が並ぶ列なら 0.1)。数でないセルはそのまま。
  if XL.auto_unc == true then                                   -- 既定では付けない (読んだ値は、そのままの数)
    local dec = 0
    local any = false
    for _, row in ipairs(rows) do
      for _, v in ipairs(row) do
        if type(v) == "number" then
          any = true
          local t = string.format("%.10g", v)
          local mant = t:match("^[^e]+")
          local d = #(mant:match("%.(%d+)") or "")
          if d > dec then dec = d end
        end
      end
    end
    if any then
      local u = 10 ^ (-dec) / 3.4641016151377544
      for _, row in ipairs(rows) do
        for i, v in ipairs(row) do
          if type(v) == "number" then row[i] = P.NAMED.meas(v, u) end
        end
      end
    end
  end
  local maxdec = 0
  for r = ra, rb do for c = a, b do
    local d = sh.decs and sh.decs[colname(c) .. r]
    if d and d > maxdec then maxdec = d end
  end end
  if a == b and ra == rb then return rows[1][1] end              -- 1 セルは、そのまま数 (リストにしない)
  if a == b then local out = {}; for i, row in ipairs(rows) do out[i] = row[1] end; out.dec = maxdec; return out end
  if ra == rb then local out = rows[1]; out.dec = maxdec; return out end
  return rows
end

-- data 環境の中身を実行する。
--   \import{ファイル.xlsx}   (\inport も可)   読むファイル
--   \sheet{シート名}                          既定のシート
--   \data{T_{ad} \equiv B21:B37}   範囲の値をすべて読んで、名前 T_{ad} に定義する (名前を省くと data, data2, ...)
--   式の中では、\data{B21:B37} と書くとその範囲の値になる (例: T_{ad} \equiv \data{B21:B37})
--   範囲が 1 列 / 1 行ならリスト、2 次元なら行列 (A_{行,列} で取れる)
-- 戻り値: 半コメント文の PDF に載せる行 (読んだ値をすべて文字で出す)
function P.data_run(lines)
  local unnamed = 0
  local rows = {}
  local function val_tex(x)
    if type(x) == "number" then return P.tex_number(x) end
    return "\\text{" .. esc_text(tostring(x)) .. "}"
  end
  for _, ln in ipairs(lines) do
    local s = ln:gsub("%%.*$", "")
    local cmd, arg = s:match("^%s*\\(%a+)%s*{(.*)}%s*$")
    if cmd == "import" or cmd == "inport" then
      XL.file = arg:match("^%s*(.-)%s*$"); XL.cache = {}
      rows[#rows + 1] = "& \\text{\\footnotesize " .. esc_text("\\import{" .. XL.file .. "}") .. "}"
    elseif cmd == "sheet" then
      XL.sheet = arg:match("^%s*(.-)%s*$")
      if XL.sheet == "" then XL.sheet = nil end
    elseif cmd == "data" then
      local name, rng = arg:match("^%s*(.-)%s*\\equiv%s*(.-)%s*$")
      if not name then name, rng = arg:match("^%s*([^=]-)%s*=%s*(.-)%s*$") end
      if not name then
        rng = arg:match("^%s*(.-)%s*$")
        unnamed = unnamed + 1
        name = unnamed == 1 and "data" or ("data" .. unnamed)
      end
      if name:match("^%a%w+$") then name = "\\mathrm{" .. name .. "}" end
      local v = P.eval_src(name .. " \\equiv \\mathrm{xl}(\\text{" .. rng .. "})")
      local head = name .. " \\equiv \\data{" .. rng .. "} = "
      if type(v) == "table" and v.rows then
        rows[#rows + 1] = "& " .. head .. P.tex_any(v)
      elseif type(v) ~= "table" then
        rows[#rows + 1] = "& " .. head .. val_tex(v)
      else
        local items = {}
        for i, x in ipairs(v) do items[i] = val_tex(x) end
        local per = 8
        local nrow = math.max(1, math.ceil(#items / per))
        for r = 1, nrow do
          local chunk = table.concat(items, ",\\,", (r - 1) * per + 1, math.min(r * per, #items))
          local lead = (r == 1) and ("& " .. head .. "\\{") or "& \\qquad "
          rows[#rows + 1] = lead .. chunk .. ((r == nrow) and "\\}" or ",")
        end
      end
    elseif s:match("%S") then
      warn("data: 読めない行: " .. s)
    end
  end
  return rows
end
-- 式の文字列の中の  K1:K3 / Sheet!K1:K3  を  \mathrm{xl}(\text{...})  に書き換える (lex の最初に呼ぶ)
function P.xl_rewrite(src)
  if not src:find(":", 1, true) then return src end
  src = src:gsub("\\data%s*{%s*([^{}]-)%s*}", function(r)           -- \data{B21:B37} → その範囲の値
    if r:match("^[%w_\128-\255]*!?%$?%u%u?%u?%$?%d+:%$?%u%u?%u?%$?%d+$") then return "\\mathrm{xl}(\\text{" .. r .. "})" end
  end)
  local function sub(sheet, c1, r1, c2, r2)
    return "\\mathrm{xl}(\\text{" .. (sheet or "") .. c1 .. r1 .. ":" .. c2 .. r2 .. "})"
  end
  local pat1 = "\\mathrm%s*{%s*([%w_\128-\255]*!?)%$?(%u%u?%u?)%$?(%d+):%$?(%u%u?%u?)%$?(%d+)%s*}"
  src = src:gsub(pat1, function(sh, c1, r1, c2, r2) return sub(sh ~= "" and sh or nil, c1, r1, c2, r2) end)
  -- すでに \text{..} の中にあるものは触らない (\x01 で守る)
  src = src:gsub("(\\text%b{})", function(g) return (g:gsub(":", "\1")) end)
  src = src:gsub("%f[%w_\128-\255]([%w_\128-\255]-!?)%$?(%u%u?%u?)%$?(%d+):%$?(%u%u?%u?)%$?(%d+)%f[^%w]",
    function(sh, c1, r1, c2, r2)
      if sh ~= "" and not sh:match("!$") then return nil end
      return sub(sh ~= "" and sh or nil, c1, r1, c2, r2)
    end)
  return (src:gsub("\1", ":"))
end

----------------------------------------------------------------------
-- Gnuplot
--   \begin{gnuplot}[width=12, height=8, data=x y y.err, data2=...]
--     set xlabel '$x$'
--     plot $data using 1:2:3 with yerrorbars, f(x)
--   \end{gnuplot}
--   data= には ProTeX の変数 (リスト) の名前を並べる。「名前.err」はその不確かさ。$data / $data2 ... として使える。
--   図は、どの図も四辺すべてが枠で、四辺すべてに主目盛りと副目盛りが内向きに付く。
----------------------------------------------------------------------
local function djb2(s)
  local h = 5381
  for i = 1, #s do h = (h * 33 + s:byte(i)) % 4294967296 end
  return string.format("%08x", h)
end

local function gnuplot_exe()
  local e = os.getenv("PROTEX_GNUPLOT")
  if e and e ~= "" then return e end
  for _, d in ipairs({ "C:/Program Files/gnuplot/bin", "C:/Program Files (x86)/gnuplot/bin" }) do
    local f = io.open(d .. "/gnuplot.exe", "rb")
    if f then f:close(); return d .. "/gnuplot.exe" end
  end
  return "gnuplot"
end

local function column(name)
  local want_err = false
  local base = name
  local b2 = name:match("^(.+)%.err$")
  if b2 then base, want_err = b2, true end
  local x = P.V[base]
  if x == nil then error("変数 " .. base .. " がありません") end
  local items = P.list_items(x)
  local out = {}
  for i, it in ipairs(items) do
    if want_err then out[i] = P.NAMED.err(it) else out[i] = P.NAMED.val(it) end
    out[i] = P.tofloat(out[i])
  end
  return out
end

-- 枠 (四辺) と目盛り (四辺・主と副) の既定。ユーザーの行はこの後に続くので、上書きもできる。
local FRAME = [[
set border 15 lw 1
set tics in
set xtics mirror
set ytics mirror
set mxtics 5
set mytics 5
unset grid
set key top right
]]

-- この文書で pgfplots が要るか (読み込みに約 2 秒かかるので、要らなければ読まない)
--   要る: axis を直接書いた / animate を使う / PROTEX_PLOT=pgfplots / 図の命令があるのに Gnuplot が見つからない
--   要らない: 図が無い、または図があって Gnuplot が使える (図は Gnuplot で描くので)
function P.need_pgfplots()
  P.pgf_loaded = true
  if os.getenv("PROTEX_PLOT") == "pgfplots" then return true end
  local jn = tex and tex.jobname
  local f = jn and io.open(jn .. ".tex", "rb")
  if not f then return true end
  local s = f:read("*a"); f:close()
  if s:find("\\begin{axis}", 1, true) or s:find("pgfplots", 1, true) or s:find("animate", 1, true) then return true end
  P.pgf_loaded = false                                       -- 図は内蔵の作図で描くので、pgfplots は読まない
  return false
end

function P.gp_run(lines, o)
  local w = tonumber((tostring(o.width or "12"):gsub("cm", ""))) or 12
  local h = tonumber((tostring(o.height or ""):gsub("cm", ""))) or w * 0.7
  local parts = {}
  local keys = {}
  for k in pairs(o) do if type(k) == "string" and k:match("^data%d*$") then keys[#keys + 1] = k end end
  table.sort(keys)
  for _, k in ipairs(keys) do
    local names = {}
    for w1 in tostring(o[k]):gmatch("[^%s,]+") do names[#names + 1] = w1 end
    local cols, n = {}, 0
    for _, nm in ipairs(names) do
      local mx = P.V[nm]
      if type(mx) == "table" and mx.rows then            -- 行列は、列ごとに並べる
        for j = 1, #mx.rows[1] do
          local c = {}
          for i2, row in ipairs(mx.rows) do c[i2] = P.tofloat(P.NAMED.val(row[j])) end
          cols[#cols + 1] = c
        end
      else cols[#cols + 1] = column(nm) end
    end
    for _, c in ipairs(cols) do n = math.max(n, #c) end
    parts[#parts + 1] = "$" .. k .. " << EOD"
    for r = 1, n do
      local row = {}
      for i = 1, #cols do row[i] = string.format("%.12g", cols[i][r] or 0 / 0) end
      parts[#parts + 1] = table.concat(row, " ")
    end
    parts[#parts + 1] = "EOD"
  end
  local body = table.concat(lines, "\n")
  local datatxt = table.concat(parts, "\n")
  -- 内蔵の作図で描ける書き方なら、外部の Gnuplot もファイルも -shell-escape も使わない
  if os.getenv("PROTEX_PLOT") ~= "gnuplot" and P.NATIVE then
    local okn, texn = pcall(P.NATIVE.from_script, datatxt .. "\n" .. body, w, h)
    if okn and texn then
      if o.nocenter then return texn end
      return "\\begin{center}" .. texn .. "\\end{center}"
    end
  end
  local key = djb2(string.format("%g %g\n", w, h) .. FRAME .. datatxt .. "\n" .. body)
  local dir = "_protex_gp/" .. key
  local out = dir .. "/fig.tex"
  local g = io.open(out, "rb")
  local function wrap(s) if o.nocenter then return s end; return "\\begin{center}" .. s .. "\\end{center}" end
  if g then g:close(); return wrap("\\input{" .. out .. "}") end
  if not (status and status.shell_escape == 1) then
    if o.fallback then return nil, "-shell-escape が必要です" end
    warn("gnuplot: 図を作るには lualatex に -shell-escape が必要です (文書のフォルダに .latexmkrc を置く)")
    return "\\textbf{[gnuplot: -shell-escape が必要です]}"
  end
  if lfs then lfs.mkdir("_protex_gp"); lfs.mkdir(dir) end
  local script = string.format("set terminal cairolatex pdf input color size %gcm,%gcm\nset output '%s'\nset fit quiet\nset fit logfile '%s/fit.log'\n",
    w, h, out, dir) .. FRAME .. datatxt .. "\n" .. body .. "\nset output\n"
  local sf = io.open(dir .. "/fig.gp", "wb")
  if not sf then warn("gnuplot: " .. dir .. " に書けません"); return "" end
  sf:write(script); sf:close()
  local exe = gnuplot_exe()
  local bin = exe:match("^(.*)[/\\][^/\\]+$")
  if bin and os.setenv then os.setenv("PATH", bin:gsub("/", "\\") .. ";" .. (os.getenv("PATH") or "")) end
  local p = io.popen("gnuplot " .. dir .. "/fig.gp 2>&1")
  if not p then warn("gnuplot: 起動できません"); return o.fallback and nil or "" end
  local msg = p:read("*a"); p:close()
  local f = io.open(out, "rb")
  if msg and msg:find("%S") and not (o.fallback and f) then warn("gnuplot: " .. msg:gsub("%s+$", "")) end
  if not f then
    if o.fallback then return nil, msg end
    return "\\textbf{[gnuplot: 図ができませんでした]}"
  end
  f:close()
  return wrap("\\input{" .. out .. "}")
end

----------------------------------------------------------------------
-- すべての図を Gnuplot で描く: 各言語 (tlplot / plot / listplot / plt.plot ...) が作る pgfplots の図を、
-- 同じ内容の Gnuplot の図に置き換える。変換できない図 (3 次元など) と、Gnuplot が動かないときは pgfplots のまま。
----------------------------------------------------------------------
local function gq(s) return "'" .. tostring(s):gsub("'", "''") .. "'" end
local LEGPOS = { ["north east"] = "top right", ["north west"] = "top left", ["south east"] = "bottom right", ["south west"] = "bottom left",
                 ["north"] = "top center", ["south"] = "bottom center", ["east"] = "center right", ["west"] = "center left" }

local function split_opts(s)
  local out, depth, cur = {}, 0, {}
  for ch in s:gmatch(".") do
    if ch == "{" or ch == "(" then depth = depth + 1 elseif ch == "}" or ch == ")" then depth = depth - 1 end
    if ch == "," and depth == 0 then out[#out + 1] = table.concat(cur); cur = {}
    else cur[#cur + 1] = ch end
  end
  out[#out + 1] = table.concat(cur)
  return out
end

local function parse_axis(optstr)
  local o = {}
  for _, item in ipairs(split_opts(optstr)) do
    local k, v = item:match("^%s*([^=]-)%s*=%s*(.-)%s*$")
    if k then
      if v:sub(1, 1) == "{" and v:sub(-1) == "}" then v = v:sub(2, -2) end
      o[k] = v
    else o[item:match("^%s*(.-)%s*$")] = true end
  end
  return o
end

local function length_cm(v, default)
  if not v then return default end
  local f = tostring(v):match("^([%d%.]+)\\linewidth") or tostring(v):match("^([%d%.]+)\\textwidth")
  if f then return tonumber(f) * 16 end
  local c = tostring(v):match("^([%d%.]+)cm")
  return c and tonumber(c) or default
end

function P.axis_to_gnuplot(fig)
  local s0, e0 = fig:find("\\begin{tikzpicture}\\begin{axis}[", 1, true)
  if not s0 then return nil end
  local es, ee = fig:find("\\end{axis}\\end{tikzpicture}", e0, true)
  if not es then return nil end
  local inner = fig:sub(e0 + 1, es - 1)
  local optstr, rest = inner:match("^(.-)%]\\addplot(.*)$")
  if optstr then rest = "\\addplot" .. rest
  else optstr, rest = inner:match("^(.-)%]$"), "" end
  if not optstr then return nil end
  local ax = parse_axis(optstr)
  -- 系列を取り出す。\addplot と \addlegendentry 以外が入っていたら、変換しない
  local series = {}
  local pos = 1
  while pos <= #rest do
    local a1, a2, sty = rest:find("^\\addplot%[([^%]]*)%]", pos)
    if a1 then
      local c1, c2 = rest:find("^%s*coordinates%s*{", a2 + 1)
      if not c1 then return nil end
      local close = rest:find("};", c2, true)
      if not close then return nil end
      local pts = {}
      local body = rest:sub(c2 + 1, close - 1)
      local i = 1
      while true do
        local p1, p2, xy = body:find("%(([^()]*)%)", i)
        if not p1 then break end
        local x, y = xy:match("^%s*([^,]+),%s*([^,]+)%s*$")
        if not x then return nil end
        local ex, ey
        local q1, q2, e = body:find("^%s*%+%-%s*%(([^()]*)%)", p2 + 1)
        if q1 then ex, ey = e:match("^%s*([^,]+),%s*([^,]+)%s*$"); p2 = q2 end
        pts[#pts + 1] = { x, y, ex, ey }
        i = p2 + 1
      end
      series[#series + 1] = { style = sty, pts = pts }
      pos = close + 2
    else
      local l1, l2, name = rest:find("^\\addlegendentry{(.-)}", pos)
      if not l1 then return nil end
      local sr = series[#series]
      if not sr then return nil end
      sr.title = name
      pos = l2 + 1
    end
  end
  if #series == 0 then return nil end
  local L = {}
  local function add(x) L[#L + 1] = x end
  local w = length_cm(ax.width, 12.8)
  local h = length_cm(ax.height, w * 0.69)
  if ax.xlabel then add("set xlabel " .. gq(ax.xlabel)) end
  if ax.ylabel then add("set ylabel " .. gq(ax.ylabel)) end
  if ax.title then add("set title " .. gq(ax.title)) end
  if ax.xmode == "log" then add("set logscale x") end
  if ax.ymode == "log" then add("set logscale y") end
  add(string.format("set xrange [%s:%s]", ax.xmin or "*", ax.xmax or "*"))
  add(string.format("set yrange [%s:%s]", ax.ymin or "*", ax.ymax or "*"))
  if ax["axis equal"] then add("set size ratio -1") end
  if ax.grid then add("set grid") end
  add("set datafile missing 'nan'")
  local anytitle = false
  for _, sr in ipairs(series) do if sr.title then anytitle = true end end
  if anytitle or #series > 1 then
    local lp = ax["legend pos"]
    if lp then add("set key " .. (LEGPOS[lp] or "top right") .. " box opaque")
    else add("set key outside top center horizontal") end
  else add("unset key") end
  local plots = {}
  for i, sr in ipairs(series) do
    local color = sr.style:match("%f[%a](%a+)%f[%A]") and nil
    for w1 in sr.style:gmatch("%a+") do
      if w1 == "blue" or w1 == "red" or w1 == "teal" or w1 == "orange" or w1 == "violet" or w1 == "brown" or w1 == "magenta"
         or w1 == "black" or w1 == "green" or w1 == "gray" or w1 == "cyan" or w1 == "purple" then color = w1; break end
    end
    color = color or "black"
    local errs = false
    add("$d" .. i .. " << EOD")
    for _, p in ipairs(sr.pts) do
      if p[3] then errs = true; add(table.concat({ p[1], p[2], p[3], p[4] }, " "))
      else add(p[1] .. " " .. p[2]) end
    end
    add("EOD")
    local marks = sr.style:find("only marks", 1, true)
    local with
    if errs and marks then with = "using 1:2:3:4 with xyerrorbars pt 7 ps 0.6 lw 1 lc rgb '" .. color .. "'"
    elseif marks then with = "using 1:2 with points pt 7 ps 0.6 lc rgb '" .. color .. "'"
    else
      local dt = sr.style:find("dashed", 1, true) and " dt 2" or (sr.style:find("dotted", 1, true) and " dt 3" or "")
      local lw = sr.style:find("thick", 1, true) and 2 or (sr.style:find("thin", 1, true) and 0.8 or 1.5)
      with = "using 1:2 with lines lw " .. lw .. dt .. " lc rgb '" .. color .. "'"
    end
    plots[#plots + 1] = "$d" .. i .. " " .. with .. (sr.title and (" title " .. gq(sr.title)) or " notitle")
  end
  add("plot " .. table.concat(plots, ", \\\n     "))
  local res = P.gp_run(L, { width = w, height = h, nocenter = true, fallback = true })
  if not res then return nil end
  return fig:sub(1, s0 - 1) .. res .. fig:sub(ee + 1)
end
