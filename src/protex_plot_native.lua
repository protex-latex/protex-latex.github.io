
----------------------------------------------------------------------
-- 内蔵の作図 (外部のプログラムもファイルも要らない)
--   グラフを PDF の描画命令で直接描く (LuaTeX の \pdfextension literal)。文字 (目盛りの数・ラベル・凡例) は TeX で書くので、
--   本文と同じ書体になる。\tlplot / plot / listplot / plt.plot の図と、\begin{gnuplot} の中の対応した書き方 (set xlabel ... / plot ...) を、
--   この描画で作る。対応していない書き方のときだけ、外部の Gnuplot を呼ぶ (あれば)。
--   どの図も、四辺すべてが枠で、四辺すべてに主目盛りと副目盛りが内向きに付く。
----------------------------------------------------------------------
local NATIVE = {}
P.NATIVE = NATIVE

local DEFAULT_COLORS = { { 0.580, 0.000, 0.827 }, { 0.000, 0.620, 0.451 }, { 0.337, 0.706, 0.914 }, { 0.902, 0.624, 0.000 },
                         { 0.941, 0.894, 0.259 }, { 0.000, 0.447, 0.698 }, { 0.898, 0.118, 0.063 }, { 0.000, 0.000, 0.000 } }
local NAMED_COLORS = { blue = { 0, 0, 1 }, red = { 1, 0, 0 }, black = { 0, 0, 0 }, green = { 0, 0.5, 0 }, orange = { 1, 0.5, 0 },
                       violet = { 0.5, 0, 0.5 }, purple = { 0.5, 0, 0.5 }, brown = { 0.6, 0.3, 0 }, magenta = { 1, 0, 1 },
                       teal = { 0, 0.5, 0.5 }, gray = { 0.5, 0.5, 0.5 }, grey = { 0.5, 0.5, 0.5 }, cyan = { 0, 1, 1 }, yellow = { 1, 1, 0 },
                       white = { 1, 1, 1 } }
local function rgb_of(c)
  if type(c) == "table" then return c end
  c = tostring(c):lower():gsub("^['\"]", ""):gsub("['\"]$", "")
  if NAMED_COLORS[c] then return NAMED_COLORS[c] end
  local r, g, b = c:match("^#?(%x%x)(%x%x)(%x%x)$")
  if r then return { tonumber(r, 16) / 255, tonumber(g, 16) / 255, tonumber(b, 16) / 255 } end
  return nil
end

local function n2(v) return string.format("%.2f", v) end
local function finite(v) return type(v) == "number" and v == v and v ~= math.huge and v ~= -math.huge end

-- 見やすい刻み (1, 2, 5 × 10^k)
local function nice_step(range, target)
  if not (range > 0) then return 1 end
  local raw = range / target
  local mag = 10 ^ math.floor(math.log(raw, 10))
  local f = raw / mag
  local nf = (f < 1.5 and 1) or (f < 3.5 and 2) or (f < 7.5 and 5) or 10
  return nf * mag
end
local MINOR_N = { [1] = 5, [2] = 4, [5] = 5, [10] = 5 }

local function ticklabel(v)
  if math.abs(v) < 1e-12 then return "0" end
  local s = string.format("%.10g", v)
  local m, e = s:match("^(.-)e([%+%-]%d+)$")
  if m then return m .. "\\times10^{" .. tostring(tonumber(e)) .. "}" end
  return s
end

-- 文字の幅の見積り [bp] (凡例の位置合わせ用)
local function text_width(s)
  local w = 0
  local plain = tostring(s):gsub("%$.-%$", "xx"):gsub("\\%a+", "x")
  for _, c in utf8.codes(plain, true) do w = w + ((c < 128) and 5.5 or 10) end
  return w
end

-- spec: { w, h [bp], xlabel, ylabel, title, xmin, xmax, ymin, ymax, xlog, ylog, grid, key = "out" | "tr" | "tl" | "br" | "bl" | "none",
--         equal, series = { { pts = { {x, y, ex, ey} }, style = "points" | "lines" | "linespoints", color = {r,g,b}, lw, dt, ps, title, errx, erry } } }
function NATIVE.render(spec)
  local W, H = spec.w, spec.h
  local series = spec.series
  local titles = 0
  for _, s in ipairs(series) do if s.title then titles = titles + 1 end end
  local key = spec.key or ((titles > 0 or #series > 1) and "out" or "none")
  if titles == 0 and key ~= "none" and #series <= 1 then key = "none" end
  local legend_out = (key == "out") and titles > 0
  local L = spec.ylabel and 44 or 32
  local R = 10
  local B = spec.xlabel and 34 or 22
  local T = 8 + (spec.title and 14 or 0) + (legend_out and 16 or 0)
  local PW, PH = W - L - R, H - B - T
  if PW < 40 or PH < 30 then error("図が小さすぎます") end

  -- 軸の範囲
  local function data_range(idx, log)
    local lo, hi = math.huge, -math.huge
    for _, s in ipairs(series) do
      for _, p in ipairs(s.pts) do
        local v = p[idx]
        local e = p[idx + 2] or 0
        if finite(v) and (not log or v - e > 0 or v > 0) then
          local a, b = v - e, v + e
          if log and a <= 0 then a = v end
          if a < lo then lo = a end
          if b > hi then hi = b end
        end
      end
    end
    if lo == math.huge then lo, hi = 0, 1 end
    return lo, hi
  end
  local function axis_range(idx, vmin, vmax, log, len)
    local lo, hi = data_range(idx, log)
    if vmin ~= nil and vmax ~= nil then return vmin, vmax end
    if log then
      lo = 10 ^ math.floor(math.log(lo, 10) + 1e-9); hi = 10 ^ math.ceil(math.log(hi, 10) - 1e-9)
      if hi <= lo then hi = lo * 10 end
    else
      if hi == lo then local d = (lo == 0) and 1 or math.abs(lo) * 0.5; lo, hi = lo - d, hi + d end
      local st = nice_step(hi - lo, math.max(4, math.floor(len / 70)))
      lo, hi = math.floor(lo / st + 1e-9) * st, math.ceil(hi / st - 1e-9) * st
    end
    return vmin or lo, vmax or hi
  end
  local xmin, xmax = axis_range(1, spec.xmin, spec.xmax, spec.xlog, PW)
  local ymin, ymax = axis_range(2, spec.ymin, spec.ymax, spec.ylog, PH)
  if xmax == xmin then xmax = xmin + 1 end
  if ymax == ymin then ymax = ymin + 1 end
  if spec.equal and not spec.xlog and not spec.ylog then
    local s = math.min(PW / (xmax - xmin), PH / (ymax - ymin))
    PW, PH = s * (xmax - xmin), s * (ymax - ymin)
  end
  local function mx(x)
    if spec.xlog then return L + (math.log(x, 10) - math.log(xmin, 10)) / (math.log(xmax, 10) - math.log(xmin, 10)) * PW end
    return L + (x - xmin) / (xmax - xmin) * PW
  end
  local function my(y)
    if spec.ylog then return B + (math.log(y, 10) - math.log(ymin, 10)) / (math.log(ymax, 10) - math.log(ymin, 10)) * PH end
    return B + (y - ymin) / (ymax - ymin) * PH
  end

  -- 目盛り (主・副)
  local function ticks(lo, hi, log, len)
    local major, minor = {}, {}
    if log then
      local k0, k1 = math.floor(math.log(lo, 10) + 1e-9), math.ceil(math.log(hi, 10) - 1e-9)
      for k = k0, k1 do
        local d = 10 ^ k
        if d >= lo * (1 - 1e-9) and d <= hi * (1 + 1e-9) then major[#major + 1] = d end
        for m = 2, 9 do local v = m * d; if v > lo and v < hi then minor[#minor + 1] = v end end
      end
    else
      local st = nice_step(hi - lo, math.max(4, math.floor(len / 70)))
      local mant = math.floor(st / 10 ^ math.floor(math.log(st, 10)) + 0.5)
      local nm = MINOR_N[mant] or 5
      local sub = st / nm
      local first = math.ceil(lo / sub - 1e-9)
      local last = math.floor(hi / sub + 1e-9)
      for i = first, last do
        local v = i * sub
        if math.abs(v / st - math.floor(v / st + 0.5)) < 1e-7 then major[#major + 1] = math.floor(v / st + 0.5) * st
        else minor[#minor + 1] = v end
      end
    end
    return major, minor
  end
  local xmaj, xmin_t = ticks(xmin, xmax, spec.xlog, PW)
  local ymaj, ymin_t = ticks(ymin, ymax, spec.ylog, PH)

  local lit = {}
  local function add(s) lit[#lit + 1] = s end
  local txt = {}
  local function put(x, y, pos, body) txt[#txt + 1] = string.format("\\put(%s,%s){\\makebox(0,0)[%s]{%s}}", n2(x), n2(y), pos, body) end

  -- 格子 (指定のとき)
  if spec.grid then
    add("q 0.8 0.8 0.8 RG 0.3 w")
    for _, v in ipairs(xmaj) do add(string.format("%s %s m %s %s l S", n2(mx(v)), n2(B), n2(mx(v)), n2(B + PH))) end
    for _, v in ipairs(ymaj) do add(string.format("%s %s m %s %s l S", n2(L), n2(my(v)), n2(L + PW), n2(my(v)))) end
    add("Q")
  end

  -- 系列 (枠の中に切り取る)
  add(string.format("q %s %s %s %s re W n", n2(L), n2(B), n2(PW), n2(PH)))
  local function circle(cx, cy, r)
    local k = 0.5523 * r
    return string.format("%s %s m %s %s %s %s %s %s c %s %s %s %s %s %s c %s %s %s %s %s %s c %s %s %s %s %s %s c f",
      n2(cx + r), n2(cy),
      n2(cx + r), n2(cy + k), n2(cx + k), n2(cy + r), n2(cx), n2(cy + r),
      n2(cx - k), n2(cy + r), n2(cx - r), n2(cy + k), n2(cx - r), n2(cy),
      n2(cx - r), n2(cy - k), n2(cx - k), n2(cy - r), n2(cx), n2(cy - r),
      n2(cx + k), n2(cy - r), n2(cx + r), n2(cy - k), n2(cx + r), n2(cy))
  end
  for si, s in ipairs(series) do
    local c = s.color or DEFAULT_COLORS[(si - 1) % #DEFAULT_COLORS + 1]
    local lw = (s.lw or 1.5) * 0.8
    local style = s.style or "lines"
    local rgbf = string.format("%.3f %.3f %.3f", c[1], c[2], c[3])
    if style == "lines" or style == "linespoints" then
      add(string.format("%s RG %s w 1 J 1 j", rgbf, n2(lw)))
      if s.dt == 2 then add("[4 3] 0 d") elseif s.dt == 3 then add("[1.5 3] 0 d") else add("[] 0 d") end
      local open = false
      for _, p in ipairs(s.pts) do
        local x, y = p[1], p[2]
        local ok = finite(x) and finite(y) and (not spec.xlog or x > 0) and (not spec.ylog or y > 0)
        if ok then
          add(string.format("%s %s %s", n2(mx(x)), n2(my(y)), open and "l" or "m"))
          open = true
        elseif open then add("S"); open = false end
      end
      if open then add("S") end
      add("[] 0 d")
    end
  end
  add("Q q")
  for si, s in ipairs(series) do
    local c = s.color or DEFAULT_COLORS[(si - 1) % #DEFAULT_COLORS + 1]
    local style = s.style or "lines"
    local rgbf = string.format("%.3f %.3f %.3f", c[1], c[2], c[3])
    if style == "points" or style == "linespoints" or s.errx or s.erry then
      add(string.format("%s rg %s RG 0.6 w", rgbf, rgbf))
      local r = 3 * (s.ps or 0.6)
      for _, p in ipairs(s.pts) do
        local x, y = p[1], p[2]
        local inx = finite(x) and x >= xmin - (xmax - xmin) * 1e-9 and x <= xmax + (xmax - xmin) * 1e-9
        local iny = finite(y) and y >= ymin - (ymax - ymin) * 1e-9 and y <= ymax + (ymax - ymin) * 1e-9
        if inx and iny and (not spec.xlog or x > 0) and (not spec.ylog or y > 0) then
          local px, py = mx(x), my(y)
          if s.erry and finite(p[4]) and p[4] > 0 then
            local y1, y2 = my(math.max(y - p[4], spec.ylog and ymin or -math.huge)), my(y + p[4])
            add(string.format("%s %s m %s %s l S %s %s m %s %s l S %s %s m %s %s l S", n2(px), n2(y1), n2(px), n2(y2),
              n2(px - 2), n2(y1), n2(px + 2), n2(y1), n2(px - 2), n2(y2), n2(px + 2), n2(y2)))
          end
          if s.errx and finite(p[3]) and p[3] > 0 then
            local x1, x2 = mx(math.max(x - p[3], spec.xlog and xmin or -math.huge)), mx(x + p[3])
            add(string.format("%s %s m %s %s l S %s %s m %s %s l S %s %s m %s %s l S", n2(x1), n2(py), n2(x2), n2(py),
              n2(x1), n2(py - 2), n2(x1), n2(py + 2), n2(x2), n2(py - 2), n2(x2), n2(py + 2)))
          end
          if style == "points" or style == "linespoints" then add(circle(px, py, r)) end
        end
      end
    end
  end
  add("Q")

  -- 枠と、四辺の目盛り (内向き。主 4bp, 副 2bp)
  add("q 0 0 0 RG 0 0 0 rg 0.6 w")
  add(string.format("%s %s %s %s re S", n2(L), n2(B), n2(PW), n2(PH)))
  local function xtick(v, len)
    local x = mx(v)
    add(string.format("%s %s m %s %s l S %s %s m %s %s l S", n2(x), n2(B), n2(x), n2(B + len), n2(x), n2(B + PH), n2(x), n2(B + PH - len)))
  end
  local function ytick(v, len)
    local y = my(v)
    add(string.format("%s %s m %s %s l S %s %s m %s %s l S", n2(L), n2(y), n2(L + len), n2(y), n2(L + PW), n2(y), n2(L + PW - len), n2(y)))
  end
  for _, v in ipairs(xmin_t) do xtick(v, 2) end
  for _, v in ipairs(ymin_t) do ytick(v, 2) end
  for _, v in ipairs(xmaj) do xtick(v, 4) end
  for _, v in ipairs(ymaj) do ytick(v, 4) end
  add("Q")

  for _, v in ipairs(xmaj) do put(mx(v), B - 3, "t", "$" .. ticklabel(v) .. "$") end
  for _, v in ipairs(ymaj) do put(L - 4, my(v), "r", "$" .. ticklabel(v) .. "$") end
  if spec.xlabel then put(L + PW / 2, 3, "b", spec.xlabel) end
  if spec.ylabel then
    txt[#txt + 1] = string.format("\\put(%s,%s){\\rotatebox{90}{\\makebox(0,0){%s}}}", n2(11), n2(B + PH / 2), spec.ylabel)
  end
  if spec.title then put(L + PW / 2, H - 2, "t", spec.title) end
  for _, lb in ipairs(spec.labels or {}) do                            -- set label ... at graph x,y / at first x,y
    local px, py
    if lb.mode == "graph" then px, py = L + lb.x * PW, B + lb.y * PH else px, py = mx(lb.x), my(lb.y) end
    put(px, py, lb.align or "l", lb.text)
  end

  -- 凡例
  if titles > 0 and key ~= "none" then
    local items = {}
    for si, s in ipairs(series) do
      if s.title then items[#items + 1] = { s = s, si = si, w = text_width(s.title) } end
    end
    local function sample(s, si, x, y, len)
      local c = s.color or DEFAULT_COLORS[(si - 1) % #DEFAULT_COLORS + 1]
      local rgbf = string.format("%.3f %.3f %.3f", c[1], c[2], c[3])
      local style = s.style or "lines"
      add(string.format("q %s RG %s rg %s w", rgbf, rgbf, n2((s.lw or 1.5) * 0.8)))
      if style == "lines" or style == "linespoints" then add(string.format("%s %s m %s %s l S", n2(x), n2(y), n2(x + len), n2(y))) end
      if style == "points" or style == "linespoints" or s.erry or s.errx then add(circle(x + len / 2, y, 3 * (s.ps or 0.6))) end
      add("Q")
    end
    if key == "out" then
      local total = 0
      for _, it in ipairs(items) do total = total + 20 + it.w + 14 end
      local x = L + PW / 2 - total / 2
      local y = B + PH + 11
      for _, it in ipairs(items) do
        sample(it.s, it.si, x, y, 16)
        put(x + 19, y, "l", it.s.title)
        x = x + 20 + it.w + 14
      end
    else
      local wmax = 0
      for _, it in ipairs(items) do wmax = math.max(wmax, it.w) end
      local bw, bh = 24 + wmax + 8, #items * 13 + 6
      local bx = (key == "tl" or key == "bl") and (L + 6) or (L + PW - bw - 6)
      local by = (key == "bl" or key == "br") and (B + 6) or (B + PH - bh - 6)
      add(string.format("q 1 g 0 G 0.5 w %s %s %s %s re B Q", n2(bx), n2(by), n2(bw), n2(bh)))
      for k, it in ipairs(items) do
        local y = by + bh - 3 - (k - 1) * 13 - 6.5
        sample(it.s, it.si, bx + 5, y, 16)
        put(bx + 24, y, "l", it.s.title)
      end
    end
  end

  return "\\begingroup\\setlength{\\unitlength}{1bp}\\begin{picture}(" .. n2(W) .. "," .. n2(H) .. ")(0,0)"
    .. "\\put(0,0){\\pdfextension literal{" .. table.concat(lit, " ") .. "}}" .. table.concat(txt) .. "\\end{picture}\\endgroup"
end

----------------------------------------------------------------------
-- \tlplot / plot / listplot / plt.plot が作る pgfplots の図を、内蔵の作図に置き換える
----------------------------------------------------------------------
local PGF_LEG = { ["north east"] = "tr", ["north west"] = "tl", ["south east"] = "br", ["south west"] = "bl" }
function P.axis_to_native(fig)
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
  local series, pos = {}, 1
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
      local haserr = false
      while true do
        local p1, p2, xy = body:find("%(([^()]*)%)", i)
        if not p1 then break end
        local x, y = xy:match("^%s*([^,]+),%s*([^,]+)%s*$")
        if not x then return nil end
        local ex, ey
        local q1, q2, e = body:find("^%s*%+%-%s*%(([^()]*)%)", p2 + 1)
        if q1 then ex, ey = e:match("^%s*([^,]+),%s*([^,]+)%s*$"); p2 = q2; haserr = true end
        pts[#pts + 1] = { tonumber(x) or 0 / 0, tonumber(y) or 0 / 0, tonumber(ex or ""), tonumber(ey or "") }
        i = p2 + 1
      end
      local color
      for w1 in sty:gmatch("%a+") do
        local c = NAMED_COLORS[w1]
        if c and w1 ~= "white" then color = c; break end
      end
      local marks = sty:find("only marks", 1, true)
      local sr = { pts = pts, color = color or { 0, 0, 0 } }
      if marks then sr.style = "points" else sr.style = "lines" end
      if haserr then sr.errx, sr.erry = true, true end
      sr.lw = sty:find("thick", 1, true) and 2 or (sty:find("thin", 1, true) and 0.8 or 1.5)
      sr.dt = sty:find("dashed", 1, true) and 2 or (sty:find("dotted", 1, true) and 3 or nil)
      series[#series + 1] = sr
      pos = close + 2
    else
      local l1, l2, name = rest:find("^\\addlegendentry{(.-)}", pos)
      if not l1 or not series[#series] then return nil end
      series[#series].title = name
      pos = l2 + 1
    end
  end
  if #series == 0 then return nil end
  local w = length_cm(ax.width, 12.8) * 28.3465
  local h = length_cm(ax.height, w / 28.3465 * 0.69) * 28.3465
  local spec = { w = w, h = h, series = series, xlabel = ax.xlabel, ylabel = ax.ylabel, title = ax.title,
                 xmin = tonumber(ax.xmin or ""), xmax = tonumber(ax.xmax or ""), ymin = tonumber(ax.ymin or ""), ymax = tonumber(ax.ymax or ""),
                 xlog = ax.xmode == "log", ylog = ax.ymode == "log", grid = ax.grid and true or false, equal = ax["axis equal"] and true or false }
  local lp = ax["legend pos"]
  spec.key = lp and (PGF_LEG[lp] or "tr") or nil
  local ok, tex = pcall(NATIVE.render, spec)
  if not ok then return nil end
  return fig:sub(1, s0 - 1) .. tex .. fig:sub(ee + 1)
end

----------------------------------------------------------------------
-- \begin{gnuplot} の中身 (set ... / plot ...) の、対応している書き方を、内蔵の作図で描く。対応していなければ nil。
--   対応: set xlabel/ylabel/title/xrange/yrange/logscale/grid/key、plot の  $data using 1:2[:3[:4]]  with points|lines|linespoints|
--         yerrorbars|xyerrorbars  pt ps lw lc dt  title/notitle、式 (x の関数)。枠・目盛りの set は無視 (いつも四辺・主副)。
----------------------------------------------------------------------
local GP_IGNORE = { border = 1, tics = 1, xtics = 1, ytics = 1, mxtics = 1, mytics = 1, terminal = 1, output = 1, fit = 1, datafile = 1,
                    format = 1, samples = 1, style = 1, size = 1, mx2tics = 1, my2tics = 1, ticscale = 1, bmargin = 1, lmargin = 1, rmargin = 1, tmargin = 1 }
local function gp_unquote(s)
  s = s:match("^%s*(.-)%s*$")
  local q = s:sub(1, 1)
  if (q == "'" or q == '"') and s:sub(-1) == q then
    s = s:sub(2, -2)
    if q == "'" then s = s:gsub("''", "'") end
  end
  return s
end
local function gp_split_commas(s)
  local out, depth, cur, q = {}, 0, {}, nil
  for ch in s:gmatch(".") do
    if q then
      if ch == q then q = nil end
      cur[#cur + 1] = ch
    elseif ch == "'" or ch == '"' then q = ch; cur[#cur + 1] = ch
    else
      if ch == "(" or ch == "[" or ch == "{" then depth = depth + 1 elseif ch == ")" or ch == "]" or ch == "}" then depth = depth - 1 end
      if ch == "," and depth == 0 then out[#out + 1] = table.concat(cur); cur = {} else cur[#cur + 1] = ch end
    end
  end
  out[#out + 1] = table.concat(cur)
  return out
end
local MATHENV = { sin = math.sin, cos = math.cos, tan = math.tan, exp = math.exp, sqrt = math.sqrt, abs = math.abs, pi = math.pi,
                  asin = math.asin, acos = math.acos, atan = math.atan, log = math.log, log10 = function(x) return math.log(x, 10) end,
                  sinh = function(x) return (math.exp(x) - math.exp(-x)) / 2 end, cosh = function(x) return (math.exp(x) + math.exp(-x)) / 2 end,
                  tanh = function(x) local a, b = math.exp(x), math.exp(-x); return (a - b) / (a + b) end, floor = math.floor }
local function gp_func(expr)
  expr = expr:gsub("%*%*", "^")
  if expr:find("[^%w%s%.%+%-%*/%^%(%)_,eE]") then return nil end      -- 比較・三項演算子・文字列などは対応しない
  local env = setmetatable({}, { __index = MATHENV })
  local f = load("return function(x) return " .. expr .. " end", "gp", "t", env)
  if not f then return nil end
  local ok, fn = pcall(f)
  if not ok then return nil end
  local ok2 = pcall(fn, 1)
  if not ok2 then return nil end
  return fn
end

function NATIVE.from_script(text, w_cm, h_cm)
  local blocks = {}
  local stmts = {}
  local cur_block
  local pending = ""
  for ln in (text .. "\n"):gmatch("([^\n]*)\n") do
    local s = ln:gsub("\r$", "")
    if cur_block then
      if s:match("^%s*EOD%s*$") then cur_block = nil
      else
        local row = {}
        for w1 in s:gmatch("%S+") do row[#row + 1] = (w1 == "nan") and (0 / 0) or tonumber(w1) end
        cur_block[#cur_block + 1] = row
      end
    else
      local name = s:match("^%s*%$([%w_]+)%s*<<%s*EOD%s*$")
      if name then cur_block = {}; blocks[name] = cur_block
      else
        s = s:gsub("%s*#.*$", "")
        if s:match("\\%s*$") then pending = pending .. s:gsub("\\%s*$", " ")
        else
          local full = (pending .. s):match("^%s*(.-)%s*$")
          pending = ""
          if full ~= "" then
            stmts[#stmts + 1] = full
          end
        end
      end
    end
  end
  local spec = { w = w_cm * 28.3465, h = h_cm * 28.3465, series = {}, key = "tr" }
  local plots
  for _, st in ipairs(stmts) do
    local cmd, rest = st:match("^(%a+)%s*(.*)$")
    if cmd == "set" or cmd == "unset" then
      local what, arg = rest:match("^(%a+)%s*(.*)$")
      if not what then return nil end
      if cmd == "set" and (what == "xlabel" or what == "ylabel" or what == "title") then spec[what] = gp_unquote(arg:gsub("%s+font%s+.*$", ""))
      elseif cmd == "set" and (what == "xrange" or what == "yrange") then
        local a, b = arg:match("^%[%s*([^:%]]*)%s*:%s*([^%]]*)%s*%]")
        if not a then return nil end
        local lo, hi = tonumber(a), tonumber(b)
        if what == "xrange" then spec.xmin, spec.xmax = lo, hi else spec.ymin, spec.ymax = lo, hi end
      elseif cmd == "set" and what == "logscale" then
        local ax2 = arg:match("^(%a*)")
        if ax2 == "" then spec.xlog, spec.ylog = true, true else
          if ax2:find("x") then spec.xlog = true end
          if ax2:find("y") then spec.ylog = true end
        end
      elseif cmd == "set" and what == "label" then
        local body = arg:gsub("^%d+%s+", "")
        local mode, xs, ys, after = body:match("^at%s+(%a+)%s+([%-%+%d%.eE]+)%s*,%s*([%-%+%d%.eE]+)%s*(.*)$")
        if not mode then xs, ys, after = body:match("^at%s+([%-%+%d%.eE]+)%s*,%s*([%-%+%d%.eE]+)%s*(.*)$"); mode = "first" end
        if not xs then return nil end
        if mode ~= "graph" and mode ~= "first" then return nil end
        local text = after:match("^(%b' )") or after:match("^('[^']*)")
        local q1 = after:match("^%s*(['\"])")
        if not q1 then return nil end
        local close = after:find(q1, after:find(q1, 1, true) + 1, true)
        if not close then return nil end
        local label = after:sub(after:find(q1, 1, true) + 1, close - 1)
        local rest2 = after:sub(close + 1)
        local al = rest2:find("right", 1, true) and "r" or (rest2:find("center", 1, true) and "" or "l")
        spec.labels = spec.labels or {}
        spec.labels[#spec.labels + 1] = { mode = mode, x = tonumber(xs), y = tonumber(ys), text = label, align = al }
      elseif cmd == "set" and what == "grid" then spec.grid = true
      elseif cmd == "unset" and what == "grid" then spec.grid = false
      elseif cmd == "unset" and what == "key" then spec.key = "none"
      elseif cmd == "set" and what == "key" then
        if arg:find("outside", 1, true) then spec.key = "out"
        else
          local v = (arg:find("bottom", 1, true) and "b" or "t") .. (arg:find("left", 1, true) and "l" or "r")
          spec.key = v
        end
      elseif cmd == "set" and what == "size" then
        if arg:find("ratio%s+%-1") or arg:find("square") then spec.equal = true end
      elseif GP_IGNORE[what] then -- 枠・目盛りは、いつも四辺・主副
      elseif cmd == "unset" and GP_IGNORE[what] then
      else return nil end
    elseif cmd == "plot" then
      plots = rest
    else return nil end
  end
  if not plots then return nil end
  -- plot の各系列
  local specs = {}
  local ci = 0
  for _, item in ipairs(gp_split_commas(plots)) do
    local s = item:match("^%s*(.-)%s*$")
    local sr = { pts = {} }
    local src, tail
    local dname, after = s:match("^%$([%w_]+)%s*(.*)$")
    local tstart
    if dname then
      src = blocks[dname]
      if not src then return nil end
      tail = after
      local cols = tail:match("^using%s+([%d:]+)") or tail:match("^u%s+([%d:]+)")
      if not cols then cols = "1:2" else tail = tail:gsub("^u[sing]*%s+[%d:]+%s*", "", 1) end
      local c = {}
      for n in cols:gmatch("%d+") do c[#c + 1] = tonumber(n) end
      sr.cols = c
      sr.src = src
      sr.default = "points"
    else
      -- 式 (x の関数)。with / title などの手前まで
      local e, t2 = s:match("^(.-)%s+(w[ith]*%s.*)$")
      if not e then e, t2 = s:match("^(.-)%s+(t[itle]*%s.*)$") end
      if not e then e, t2 = s:match("^(.-)%s+(notitle.*)$") end
      if not e then e, t2 = s, "" end
      if e:find("^['\"]") then return nil end            -- ファイルは対応しない
      sr.fn = gp_func(e)
      if not sr.fn then return nil end
      tail = t2
      sr.default = "lines"
    end
    -- 見た目の指定
    local style
    local w1 = tail:match("%f[%w]w[ith]*%s+(%a+)")
    if w1 then
      local m = { points = "points", p = "points", lines = "lines", l = "lines", linespoints = "linespoints", lp = "linespoints",
                  yerrorbars = "yerr", yerr = "yerr", xerrorbars = "xerr", xyerrorbars = "xyerr", xyerr = "xyerr", errorbars = "yerr" }
      style = m[w1]
      if not style then return nil end
    end
    sr.style = style or sr.default
    local lw = tail:match("%f[%w]lw%s+([%d%.]+)")
    if lw then sr.lw = tonumber(lw) end
    local ps = tail:match("%f[%w]ps%s+([%d%.]+)")
    if ps then sr.ps = tonumber(ps) end
    local dt = tail:match("%f[%w]dt%s+(%d+)")
    if dt then sr.dt = tonumber(dt) end
    local lc = tail:match("%f[%w]lc%s+rgb%s+(['\"][^'\"]*['\"])") or tail:match("%f[%w]lc%s+(['\"][^'\"]*['\"])")
    if lc then
      sr.color = rgb_of(gp_unquote(lc))
      if not sr.color then return nil end
    end
    local ti = tail:match("%f[%w]t[itle]*%s+(['\"][^'\"]*['\"])")
    if ti then sr.title = gp_unquote(ti) end
    if not ti and not tail:find("notitle", 1, true) and sr.fn then sr.title = nil end
    specs[#specs + 1] = sr
  end
  -- 関数の描く範囲: xrange があればそれ、なければ、ほかの系列のデータ範囲 (なければ -10:10)
  local lo, hi = spec.xmin, spec.xmax
  if not lo or not hi then
    local dlo, dhi = math.huge, -math.huge
    for _, sr in ipairs(specs) do
      if sr.src then
        for _, row in ipairs(sr.src) do
          local x = row[sr.cols[1]]
          if finite(x) then if x < dlo then dlo = x end; if x > dhi then dhi = x end end
        end
      end
    end
    if dlo == math.huge then dlo, dhi = -10, 10 end
    lo = lo or dlo; hi = hi or dhi
  end
  for _, sr in ipairs(specs) do
    local out = { style = sr.style, lw = sr.lw, ps = sr.ps, dt = sr.dt, color = sr.color, title = sr.title, pts = {} }
    if sr.fn then
      local n = 300
      for i = 0, n do
        local x = lo + (hi - lo) * i / n
        local ok, y = pcall(sr.fn, x)
        out.pts[#out.pts + 1] = { x, ok and y or 0 / 0 }
      end
      out.style = (sr.style == "points") and "points" or sr.style
    else
      local c = sr.cols
      local st = sr.style
      if st == "yerr" then out.style = "points"; out.erry = true
      elseif st == "xerr" then out.style = "points"; out.errx = true
      elseif st == "xyerr" then out.style = "points"; out.errx = true; out.erry = true end
      for _, row in ipairs(sr.src) do
        local x, y = row[c[1]], row[c[2]]
        local a, b
        if st == "yerr" then b = row[c[3]]
        elseif st == "xerr" then a = row[c[3]]
        elseif st == "xyerr" then a, b = row[c[3]], row[c[4]] end
        out.pts[#out.pts + 1] = { x or 0 / 0, y or 0 / 0, a, b }
      end
    end
    spec.series[#spec.series + 1] = out
  end
  local ok, tex = pcall(NATIVE.render, spec)
  if not ok then return nil end
  return tex
end
