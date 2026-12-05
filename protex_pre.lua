-- protex_pre.lua : ProTeX の前処理 (どの TeX でも使えるようにする)
--
--   texlua protex_pre.lua 入力.tex [--engine=lualatex|uplatex|platex|xelatex|pdflatex] [-o 出力.tex]
--
-- ProTeX は LuaLaTeX の中で、TeX が行を読む前に Lua で書き換えて動く。この前処理は、同じ書き換えを texlua
-- (TeX Live に必ず入っている) で先に行い、「ProTeX を使っていない、ふつうの .tex」を作る。
-- できた .tex は、LuaLaTeX 以外 (upLaTeX / pLaTeX / XeLaTeX / pdfLaTeX) でも組める。
--   * \usepackage{protex} (mathematica, python, protexc, fortran …) は protexcompat に置き換える
--   * ltjsarticle は、bxjsarticle (どのエンジンでも使える日本語クラス) に置き換える (--engine が lualatex 以外のとき)
--   * 図は pgfplots で描く (内蔵の描画は LuaLaTeX 専用)
--   * 半コメント文の PDF 用の <入力>-half.tex も同じように書き出す
local args, opts = {}, {}
for _, a in ipairs(arg) do
  local k, v = a:match("^%-%-(%w+)=(.*)$")
  local flag = a:match("^%-%-(%w+)$")
  if k then opts[k] = v elseif flag then opts[flag] = true else args[#args + 1] = a end
end
local input = args[1]
if not input then io.stderr:write("使い方: texlua protex_pre.lua 入力.tex [--engine=uplatex] [-o 出力.tex]\n"); os.exit(1) end
local output
for i, a in ipairs(args) do if a == "-o" then output = args[i + 1] end end
local engine = opts.engine or "lualatex"
local base = input:gsub("%.tex$", ""):gsub("^.*[/\\]", "")
output = output or (input:gsub("%.tex$", "") .. "-pre.tex")

-- protex.sty の Lua (行頭が %| の行) を取り出す
local here = (arg[0] or ""):match("^(.*)[/\\][^/\\]*$") or "."
local function find_sty()
  if kpse then
    kpse.set_program_name("texlua")
    local p = kpse.find_file("protex.sty", "tex")
    if p then return p end
  end
  for _, d in ipairs({ here .. "/..", here, "." }) do
    local f = io.open(d .. "/protex.sty", "rb")
    if f then f:close(); return d .. "/protex.sty" end
  end
end
local sty = find_sty()
if not sty then io.stderr:write("protex.sty が見つかりません\n"); os.exit(1) end
local f = assert(io.open(sty, "rb")); local src = f:read("*a"); f:close()
local buf = {}
for ln in (src .. "\n"):gmatch("([^\n]*)\n") do
  if ln:sub(1, 2) == "%|" then buf[#buf + 1] = (ln:sub(3):gsub("\r$", "")) end
end
local chunk, e = load(table.concat(buf, "\n"), "protex.sty")
if not chunk then io.stderr:write("protex.sty の Lua を読めません: " .. tostring(e) .. "\n"); os.exit(1) end

tex = tex or {}
tex.jobname = base
if engine ~= "lualatex" and not os.getenv("PROTEX_PLOT") then os.setenv("PROTEX_PLOT", "pgfplots") end
chunk()
local P = protex

local fi = assert(io.open(input, "rb")); local whole = fi:read("*a"); fi:close()
whole = whole:gsub("^\xEF\xBB\xBF", "")
pcall(P.collect_half_preamble, whole)
for ln in (whole .. "\n"):gmatch("([^\r\n]*)\r?\n") do
  if ln:match("^%s*\\begin%s*{document}") then break end
  local s = ln:match("^%s*(.-)%s*$")
  if s:sub(1, 1) == "\\" then pcall(P.capture_macro, s) end
end

local COMPAT = { protex = 1, mathematica = 1, python = 1, protexc = 1, fortran = 1, protexmath = 1, protexpy = 1, protexfortran = 1 }
local out = {}
for ln in (whole .. "\n"):gmatch("([^\r\n]*)\r?\n") do
  local ok, res = pcall(P.process_line, ln)
  if not ok then io.stderr:write("protex_pre: 内部エラー: " .. tostring(res) .. "\n"); res = ln end
  -- パッケージの読み込みを置き換える (オプション [..] は付いていても付いていなくてもよい)
  local function swap_pkg(o, names)
    local keep, had = {}, false
    for nm in names:gmatch("[^,%s]+") do
      if COMPAT[nm] then had = true else keep[#keep + 1] = nm end
    end
    if not had then return nil end
    local s = "\\usepackage{protexcompat}"
    if #keep > 0 then s = s .. "\\usepackage" .. o .. "{" .. table.concat(keep, ",") .. "}" end
    return s
  end
  res = res:gsub("\\usepackage%s*(%b[])%s*{([^}]*)}", swap_pkg)
  res = res:gsub("\\usepackage%s*{([^}]*)}", function(n) return swap_pkg("", n) end)
  if engine ~= "lualatex" then
    for _, k in ipairs({ "article", "report", "book" }) do
      local dv = (engine == "uplatex" or engine == "platex") and "dvipdfmx," or ""      -- dvi を dvipdfmx で PDF にする
      res = res:gsub("\\documentclass%s*(%b[])%s*{ltjs" .. k .. "}", function(o) return "\\documentclass[" .. dv .. o:sub(2, -2) .. "]{bxjs" .. k .. "}" end)
      res = res:gsub("\\documentclass%s*{ltjs" .. k .. "}", (dv ~= "" and "\\documentclass[dvipdfmx]" or "\\documentclass") .. "{bxjs" .. k .. "}")
    end
  end  out[#out + 1] = res
end
pcall(P.write_half)

if opts.body then   -- 本文だけを出す (\begin{document} の次の行から \end{document} の前まで)。LaTeX 側の protexbridge が読み込む
  local s, e
  for i, l in ipairs(out) do
    if not s and l:match("^%s*\\begin%s*{document}") then s = i end
    if l:match("^%s*\\end%s*{document}") then e = i end
  end
  if s and e then
    local body = {}
    for i = s + 1, e - 1 do body[#body + 1] = out[i] end
    out = body
  end
end
local text = table.concat(out, "\n") .. "\n"
if text:find("\\begin{axis}", 1, true) or text:find("\\begin{tikzpicture}", 1, true) then   -- 図があるときだけ pgfplots を読む
  text = text:gsub("\\usepackage{protexcompat}", "\\usepackage{protexcompat}\\usepackage{pgfplots}\\pgfplotsset{compat=newest}", 1)
end
if opts.graphicspath then   -- 作り直した図 (dvipdfmx / xdvipdfmx が読めない PDF の対策) があれば、そちらを使う
  local dir = opts.graphicspath
  local function swap_fig(name)
    local nm = name:match("^%s*(.-)%s*$")
    for _, cand in ipairs({ nm, nm .. ".pdf" }) do
      local fh = io.open(dir .. "/" .. cand, "rb")
      if fh then fh:close(); return dir .. "/" .. nm end
    end
  end
  text = text:gsub("\\includegraphics%s*(%b[])%s*{([^}]*)}", function(o, n) local r = swap_fig(n); if r then return "\\includegraphics" .. o .. "{" .. r .. "}" end end)
  text = text:gsub("\\includegraphics%s*{([^}]*)}", function(n) local r = swap_fig(n); if r then return "\\includegraphics{" .. r .. "}" end end)
end
if engine == "xelatex" then   -- XeLaTeX は日本語フォントを指定しないと、日本語が出ない
  text = text:gsub("\\usepackage{protexcompat}", "\\usepackage{protexcompat}\\usepackage[haranoaji]{zxjafont}", 1)
end
local fo = assert(io.open(output, "wb"))
fo:write(text)
fo:close()
print("protex_pre: " .. output .. " を書き出しました (エンジン: " .. engine .. ")")
