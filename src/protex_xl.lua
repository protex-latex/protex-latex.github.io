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
    -- Excel で開いたままだと、zip.open では読めないことがある。ファイルを丸ごとメモリに読んで、zip を自分で解く (写しのファイルは作らない)
    local data
    local f = io.open(path, "rb")
    if f then data = f:read("*a"); f:close() end
    if (not data or #data == 0) and status and status.shell_escape == 1 then
      local p = io.popen('powershell -NoProfile -Command "$s=[IO.File]::Open(\'' .. path:gsub("'", "''") .. '\',\'Open\',\'Read\',\'ReadWrite\'); $m=New-Object IO.MemoryStream; $s.CopyTo($m); $s.Close(); [Convert]::ToBase64String($m.ToArray())" 2>nul')
      if p then
        local b = (p:read("*a") or ""):gsub("%s", ""); p:close()
        local tbl, alpha = {}, "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"
        for i = 1, 64 do tbl[alpha:byte(i)] = i - 1 end
        local out, acc, nb = {}, 0, 0
        for i = 1, #b do
          local v = tbl[b:byte(i)]
          if v then
            acc = acc * 64 + v; nb = nb + 6
            if nb >= 8 then nb = nb - 8; out[#out + 1] = string.char(math.floor(acc / 2 ^ nb) % 256); acc = acc % 2 ^ nb end
          end
        end
        data = table.concat(out)
      end
    end
    if data and #data > 22 and zlib and zlib.decompress then
      local ents = {}
      local eocd
      for i = #data - 21, math.max(1, #data - 65557), -1 do
        if data:sub(i, i + 3) == "PK\5\6" then eocd = i; break end
      end
      if eocd then
        local n, _, off = string.unpack("<I2I4I4", data, eocd + 10)
        local pos = off + 1
        for _ = 1, n do
          local _, _, _, _, meth, _, _, _, csz, _, nl, el, cl = string.unpack("<I4I2I2I2I2I2I4I4I4I2I2I2", data, pos)
          local lho = string.unpack("<I4", data, pos + 42)
          ents[data:sub(pos + 46, pos + 45 + nl)] = { meth = meth, csz = csz, lho = lho }
          pos = pos + 46 + nl + el + cl
        end
        z = { open = function(_, name)
          local e = ents[name]
          if not e then return nil end
          local nl2, el2 = string.unpack("<I2I2", data, e.lho + 27)
          local raw = data:sub(e.lho + 31 + nl2 + el2, e.lho + 30 + nl2 + el2 + e.csz)
          local s = e.meth == 0 and raw or zlib.decompress(raw, -15)
          return { read = function() return s end, close = function() end }
        end }
      end
    end
    if not z and status and status.shell_escape == 1 and lfs then
      -- 最後の手段: 写し (_protex_xl/book.xlsx) を作って読む (引用の仕方は同じ)
      lfs.mkdir("_protex_xl")
      local p = io.popen('powershell -NoProfile -Command "$s=[IO.File]::Open(\'' .. path:gsub("'", "''") .. '\',\'Open\',\'Read\',\'ReadWrite\'); $o=[IO.File]::Create(\'_protex_xl/book.xlsx\'); $s.CopyTo($o); $o.Close(); $s.Close()" 2>&1')
      if p then p:read("*a"); p:close() end
      z = zip.open("_protex_xl/book.xlsx")
    end
    if not z then
      error("Excel のファイルを開けません: " .. path .. " (Excel を閉じるか、-shell-escape で組版してください)")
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
  if P.NATIVE then
    local okn, texn = pcall(P.NATIVE.from_script, datatxt .. "\n" .. body, w, h)
    if okn and texn then
      if o.nocenter then return texn end
      return "\\begin{center}" .. texn .. "\\end{center}"
    end
  end
  warn("gnuplot: 内蔵の作図で描けない書き方です (対応: set xlabel/ylabel/title/xrange/yrange/logscale/key, plot ... with points/lines/linespoints/boxes/histograms/impulses/steps/fsteps/histeps/filledcurves/dots/yerrorbars/xerrorbars/xyerrorbars, set arrow/boxwidth/style fill)")
  return "\\textbf{[gnuplot: 内蔵の作図で描けない書き方です]}"
end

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

