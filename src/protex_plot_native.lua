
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
                       white = { 1, 1, 1 }, steelblue = { 0.275, 0.510, 0.706 }, skyblue = { 0.529, 0.808, 0.922 }, navy = { 0, 0, 0.5 },
                       darkgreen = { 0, 0.392, 0 }, forest = { 0.133, 0.545, 0.133 }, olive = { 0.5, 0.5, 0 }, gold = { 1, 0.843, 0 },
                       salmon = { 0.98, 0.5, 0.447 }, pink = { 1, 0.753, 0.796 }, crimson = { 0.863, 0.078, 0.235 }, tomato = { 1, 0.388, 0.278 },
                       lightblue = { 0.678, 0.847, 0.902 }, lightgreen = { 0.565, 0.933, 0.565 }, lightgray = { 0.827, 0.827, 0.827 },
                       lightgrey = { 0.827, 0.827, 0.827 }, darkgray = { 0.663, 0.663, 0.663 }, darkgrey = { 0.663, 0.663, 0.663 },
                       darkred = { 0.545, 0, 0 }, darkblue = { 0, 0, 0.545 }, orchid = { 0.855, 0.439, 0.839 }, turquoise = { 0.251, 0.878, 0.816 },
                       ["dark-green"] = { 0, 0.392, 0 }, ["dark-red"] = { 0.545, 0, 0 }, ["dark-blue"] = { 0, 0, 0.545 },
                       ["light-blue"] = { 0.678, 0.847, 0.902 }, ["light-green"] = { 0.565, 0.933, 0.565 } }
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

  -- 棒の幅: 指定 (set boxwidth) がなければ、x の間隔のいちばん小さいもの
  local function box_w(s)
    if s.bw_cache then return s.bw_cache end
    local w = s.boxw
    if not w then
      local xs = {}
      for _, p in ipairs(s.pts) do if finite(p[1]) then xs[#xs + 1] = p[1] end end
      table.sort(xs)
      for i = 2, #xs do
        local d = xs[i] - xs[i - 1]
        if d > 1e-12 and (not w or d < w) then w = d end
      end
      w = (w or 1) * 0.8                                          -- 棒の間に少しすき間をあける (set boxwidth で変えられる)
    end
    s.bw_cache = w
    return w
  end
  -- 軸の範囲
  local function data_range(idx, log)
    local lo, hi = math.huge, -math.huge
    for _, s in ipairs(series) do
      local bx = (s.style == "boxes" or s.style == "impulses")
      if bx and idx == 2 and not log then
        if 0 < lo then lo = 0 end
        if 0 > hi then hi = 0 end
      end
      for _, p in ipairs(s.pts) do
        local v = p[idx]
        local e = p[idx + 2] or 0
        if bx and idx == 1 and s.style == "boxes" then e = box_w(s) * 0.75 end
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
  local xtl_lab                                                          -- 棒グラフの目盛りの名前 (xtic(1))
  if spec.xtl then
    xmaj, xmin_t, xtl_lab = {}, {}, {}
    for _, t in ipairs(spec.xtl) do
      if not xtl_lab[t.x] then xmaj[#xmaj + 1] = t.x; xtl_lab[t.x] = t.text end
    end
  end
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
    if style == "boxes" or style == "impulses" then
      local d = s.fill or 1
      local half = box_w(s) / 2
      for _, p in ipairs(s.pts) do
        local x, y = p[1], p[2]
        if finite(x) and finite(y) then
          local base = my(math.max(ymin, math.min(ymax, p.base or (spec.ylog and ymin or 0))))
          local top = my(math.max(ymin, math.min(ymax, y)))
          if style == "impulses" then
            add(string.format("%s RG %s w 0 J [] 0 d %s %s m %s %s l S", rgbf, n2(lw), n2(mx(x)), n2(base), n2(mx(x)), n2(top)))
          else
            local x1, x2 = mx(x - half), mx(x + half)
            local rect = string.format("%s %s %s %s re", n2(math.min(x1, x2)), n2(math.min(base, top)), n2(math.abs(x2 - x1)), n2(math.abs(top - base)))
            if d > 0 then
              local f = { c[1] * d + (1 - d), c[2] * d + (1 - d), c[3] * d + (1 - d) }
              add(string.format("%.3f %.3f %.3f rg %s f", f[1], f[2], f[3], rect))
            end
            add(string.format("%s RG %s w 0 J 0 j [] 0 d %s S", rgbf, n2(lw * 0.6), rect))
          end
        end
      end
    end
    if style == "dots" then
      add(string.format("%s rg", rgbf))
      for _, p in ipairs(s.pts) do
        if finite(p[1]) and finite(p[2]) then add(circle(mx(p[1]), my(p[2]), 0.8)) end
      end
    end
    if style == "filledcurves" then                                   -- 曲線と y=0 (なければ下端) のあいだを塗る
      local d = s.fill or 1
      local base = my(math.max(ymin, math.min(ymax, spec.ylog and ymin or 0)))
      local pp = {}
      for _, p in ipairs(s.pts) do if finite(p[1]) and finite(p[2]) then pp[#pp + 1] = { mx(p[1]), my(math.max(ymin - (ymax - ymin), math.min(ymax + (ymax - ymin), p[2]))) } end end
      if #pp >= 2 then
        add(string.format("%.3f %.3f %.3f rg", c[1] * d + (1 - d), c[2] * d + (1 - d), c[3] * d + (1 - d)))
        add(string.format("%s %s m", n2(pp[1][1]), n2(base)))
        for _, q in ipairs(pp) do add(string.format("%s %s l", n2(q[1]), n2(q[2]))) end
        add(string.format("%s %s l h f", n2(pp[#pp][1]), n2(base)))
        add(string.format("%s RG %s w 1 J 1 j [] 0 d", rgbf, n2(lw * 0.7)))
        add(string.format("%s %s m", n2(pp[1][1]), n2(pp[1][2])))
        for i = 2, #pp do add(string.format("%s %s l", n2(pp[i][1]), n2(pp[i][2]))) end
        add("S")
      end
    end
    if style == "steps" or style == "fsteps" or style == "histeps" then   -- 階段
      add(string.format("%s RG %s w 0 J 0 j [] 0 d", rgbf, n2(lw)))
      local pts = {}
      for _, p in ipairs(s.pts) do if finite(p[1]) and finite(p[2]) then pts[#pts + 1] = { p[1], p[2] } end end
      if #pts >= 1 then
        local path = {}
        local function pt(x, y) path[#path + 1] = string.format("%s %s %s", n2(mx(x)), n2(my(y)), #path == 0 and "m" or "l") end
        if style == "steps" then
          pt(pts[1][1], pts[1][2])
          for i = 2, #pts do pt(pts[i][1], pts[i - 1][2]); pt(pts[i][1], pts[i][2]) end
        elseif style == "fsteps" then
          pt(pts[1][1], pts[1][2])
          for i = 2, #pts do pt(pts[i - 1][1], pts[i][2]); pt(pts[i][1], pts[i][2]) end
        else
          local e = {}
          for i = 1, #pts + 1 do
            if i == 1 then e[i] = pts[1][1] - ((pts[2] or { pts[1][1] + 1 })[1] - pts[1][1]) / 2
            elseif i == #pts + 1 then e[i] = pts[#pts][1] + (pts[#pts][1] - (pts[#pts - 1] or { pts[#pts][1] - 1 })[1]) / 2
            else e[i] = (pts[i - 1][1] + pts[i][1]) / 2 end
          end
          for i = 1, #pts do pt(e[i], pts[i][2]); pt(e[i + 1], pts[i][2]) end
        end
        add(table.concat(path, " ") .. " S")
      end
    end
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

  for _, v in ipairs(xmaj) do put(mx(v), B - 3, "t", xtl_lab and xtl_lab[v] or ("$" .. ticklabel(v) .. "$")) end
  for _, v in ipairs(ymaj) do put(L - 4, my(v), "r", "$" .. ticklabel(v) .. "$") end
  if spec.xlabel then put(L + PW / 2, 3, "b", spec.xlabel) end
  if spec.ylabel then
    txt[#txt + 1] = string.format("\\put(%s,%s){\\rotatebox{90}{\\makebox(0,0){%s}}}", n2(11), n2(B + PH / 2), spec.ylabel)
  end
  if spec.title then put(L + PW / 2, H - 2, "t", spec.title) end
  for _, ar in ipairs(spec.arrows or {}) do                            -- set arrow from … to …
    local function pos(m, x, y) if m == "graph" then return L + x * PW, B + y * PH end return mx(x), my(y) end
    local x1, y1 = pos(ar.fm, ar.x1, ar.y1)
    local x2, y2 = pos(ar.tm, ar.x2, ar.y2)
    local col = ar.color or { 0, 0, 0 }
    local rgbf = string.format("%.3f %.3f %.3f", col[1], col[2], col[3])
    add(string.format("q %s RG %s rg %s w [] 0 d %s %s m %s %s l S", rgbf, rgbf, n2((ar.lw or 1) * 0.8), n2(x1), n2(y1), n2(x2), n2(y2)))
    local function head(xa, ya, xb, yb)                                -- (xb,yb) に、(xa,ya) からの向きの矢じり
      local dx, dy = xb - xa, yb - ya
      local len = math.sqrt(dx * dx + dy * dy)
      if len < 1e-6 then return end
      local ux, uy = dx / len, dy / len
      local hl, hw = 6, 2.2
      add(string.format("%s %s m %s %s l %s %s l h f", n2(xb), n2(yb), n2(xb - ux * hl - uy * hw), n2(yb - uy * hl + ux * hw),
        n2(xb - ux * hl + uy * hw), n2(yb - uy * hl - ux * hw)))
    end
    if ar.head then head(x1, y1, x2, y2) end
    if ar.both then head(x2, y2, x1, y1) end
    add("Q")
  end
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
      if style == "lines" or style == "linespoints" or style == "steps" or style == "fsteps" or style == "histeps" then add(string.format("%s %s m %s %s l S", n2(x), n2(y), n2(x + len), n2(y))) end
      if style == "dots" then add(circle(x + len / 2, y, 1)) end
      if style == "boxes" or style == "filledcurves" then
        local d = s.fill or 1
        local rect = string.format("%s %s %s %s re", n2(x + 2), n2(y - 3), n2(len - 4), n2(6))
        if d > 0 then add(string.format("%.3f %.3f %.3f rg %s f", c[1] * d + (1 - d), c[2] * d + (1 - d), c[3] * d + (1 - d), rect)) end
        add(rect .. " S")
      elseif style == "impulses" then add(string.format("%s %s m %s %s l S", n2(x + len / 2), n2(y - 3), n2(x + len / 2), n2(y + 3))) end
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
  local series, pos, labels = {}, 1, {}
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
      local n1, n2e, anc, nx, ny = rest:find("^\\node%[anchor=(%a+)%]%s*at%s*%(rel axis cs:([%-%d%.]+),([%-%d%.]+)%)%s*{", pos)
      if n1 then                                                   -- 図の中の文字 (フィットの式など)。{ } の対応を数えて取り出す
        local depth, k = 1, n2e + 1
        while k <= #rest and depth > 0 do
          local c = rest:sub(k, k)
          if c == "{" then depth = depth + 1 elseif c == "}" then depth = depth - 1 end
          k = k + 1
        end
        if depth ~= 0 then return nil end
        labels[#labels + 1] = { mode = "graph", x = tonumber(nx), y = tonumber(ny), text = rest:sub(n2e + 1, k - 2), align = (anc == "east") and "r" or "l" }
        pos = k
        if rest:sub(pos, pos) == ";" then pos = pos + 1 end
      else
        local l1, l2, name = rest:find("^\\addlegendentry{(.-)}", pos)
        if not l1 or not series[#series] then return nil end
        series[#series].title = name
        pos = l2 + 1
      end
    end
  end
  if #series == 0 then return nil end
  local w = length_cm(ax.width, 12.8) * 28.3465
  local h = length_cm(ax.height, w / 28.3465 * 0.69) * 28.3465
  local spec = { w = w, h = h, series = series, labels = (#labels > 0) and labels or nil, xlabel = ax.xlabel, ylabel = ax.ylabel, title = ax.title,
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
                  tanh = function(x) local a, b = math.exp(x), math.exp(-x); return (a - b) / (a + b) end, floor = math.floor,
                  ceil = math.ceil, int = function(x) return x >= 0 and math.floor(x) or math.ceil(x) end,
                  sgn = function(x) return x > 0 and 1 or (x < 0 and -1 or 0) end, min = math.min, max = math.max,
                  __T = function(c, a, b) if c and c ~= 0 then return a else return b end end,
                  __B = function(c) if c then return 1 else return 0 end end }
-- gnuplot の式を Lua の式に直す: 三項演算子 (c ? a : b)、比較 (== != < > <= >=)、&& || !、** 。
-- 比較は、数として使えるよう 0/1 にする。
local GP_EXPR_BAD = "[^%w%s%.%+%-%*/%^%(%)_,eE<>=!&|%?:~%$]"
local function gp_tr(e)
  e = e:gsub("%*%*", "^")
  local depth, qpos, nest = 0, nil, 0
  for i = 1, #e do
    local ch = e:sub(i, i)
    if ch == "(" then depth = depth + 1 elseif ch == ")" then depth = depth - 1
    elseif depth == 0 then
      if ch == "?" then
        if not qpos then qpos = i else nest = nest + 1 end
      elseif ch == ":" and qpos then
        if nest == 0 then
          return "__T(" .. gp_tr(e:sub(1, qpos - 1)) .. "," .. gp_tr(e:sub(qpos + 1, i - 1)) .. "," .. gp_tr(e:sub(i + 1)) .. ")"
        else nest = nest - 1 end
      end
    end
  end
  if e:find("[<>=!&|]") then
    e = e:gsub("!=", "~="):gsub("&&", " and "):gsub("||", " or "):gsub("!([^=])", " not %1")
    -- 比較を含む式 (括弧のないもの) 全体を 0/1 に
    if e:find("[<>]") or e:find("==", 1, true) or e:find("~=", 1, true) then
      if not e:find(" and ", 1, true) and not e:find(" or ", 1, true) and not e:find(" not ", 1, true) then e = "__B(" .. e .. ")" end
    end
  end
  return e
end
local function gp_func(expr, env)
  if expr:find(GP_EXPR_BAD) then return nil end                         -- 文字列などは対応しない
  expr = gp_tr(expr)
  env = env or setmetatable({}, { __index = MATHENV })
  local f = load("return function(x) return " .. expr .. " end", "gp", "t", env)
  if not f then return nil end
  local ok, fn = pcall(f)
  if not ok then return nil end
  local ok2 = pcall(fn, 1)
  if not ok2 then return nil end
  return fn
end

local STYLE_MAP = { points = "points", p = "points", lines = "lines", l = "lines", linespoints = "linespoints", lp = "linespoints",
                    boxes = "boxes", box = "boxes", impulses = "impulses", i = "impulses", dots = "dots", d = "dots",
                    steps = "steps", fsteps = "fsteps", histeps = "histeps", filledcurves = "filledcurves", fil = "filledcurves",
                    histograms = "histograms", histogram = "histograms",
                    yerrorbars = "yerr", yerr = "yerr", xerrorbars = "xerr", xyerrorbars = "xyerr", xyerr = "xyerr", errorbars = "yerr" }
local function colval(row, cc, ri)                                 -- using の 1 つの項の値: 列の番号 / 0 (行の番号) / ($2+$3) の式
  if type(cc) == "table" then
    local ok, v = pcall(cc.f, row)
    return ok and tonumber(v) or 0 / 0
  end
  if cc == 0 then return ri - 1 end
  return row[cc]
end

function NATIVE.from_script(text, w_cm, h_cm)
  local pre_fa                                                       -- \begin{fitalign}[位置, params, r2] ... \end{fitalign}: フィットの式を図の中に書く
  do
    local function take(opt, body)
      if P.FIT then
        local o = P.FIT.align_opts((opt or "") .. " " .. (body or ""))
        pre_fa = { x = o.x, y = o.y, right = not o.left, bottom = not o.top, params = o.params, r2 = o.r2, noeq = not o.eq, names = o.names }
      end
      return ""
    end
    text = text:gsub("\\begin%s*{fitalign}%s*(%b[])(.-)\\end%s*{fitalign}", take)
    text = text:gsub("\\begin%s*{fitalign}()(.-)\\end%s*{fitalign}", function(_, body) return take(nil, body) end)
  end  local blocks = {}
  local stmts = {}
  local cur_block
  local pending = ""
  for ln in (text .. "\n"):gmatch("([^\n]*)\n") do
    local s = ln:gsub("\r$", "")
    if cur_block then
      if s:match("^%s*EOD%s*$") then cur_block = nil
      else
        local row = {}
        row.s = {}                                         -- 数でない語 (棒グラフの目盛りの名前) は row.s[列] に取っておく
        local k = 0
        for w1 in s:gmatch("%S+") do
          k = k + 1
          row[k] = (w1 == "nan") and (0 / 0) or tonumber(w1)
          row.s[k] = (w1:gsub('^"(.*)"$', "%1"))
        end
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
            local cur2, q2 = {}, nil                      -- 「;」で区切った複数の文 (引用符の中は区切らない)
            for ch in full:gmatch(".") do
              if q2 then if ch == q2 then q2 = nil end; cur2[#cur2 + 1] = ch
              elseif ch == "'" or ch == '"' then q2 = ch; cur2[#cur2 + 1] = ch
              elseif ch == ";" then
                local one = table.concat(cur2):match("^%s*(.-)%s*$")
                if one ~= "" then stmts[#stmts + 1] = one end
                cur2 = {}
              else cur2[#cur2 + 1] = ch end
            end
            local one = table.concat(cur2):match("^%s*(.-)%s*$")
            if one ~= "" then stmts[#stmts + 1] = one end
          end
        end
      end
    end
  end
  local spec = { w = w_cm * 28.3465, h = h_cm * 28.3465, series = {}, key = "tr" }
  local plots
  -- 変数・関数・文字列 (f(x) = a*x + b / a = 1 / s = sprintf("%.2f", a)) と、フィット (fit f(x) $d using 1:2 via a, b)
  local vars, funcs, fdefs, svars = {}, {}, {}, {}
  local genv = setmetatable({}, { __index = function(_, k)
    local v = vars[k]
    if v ~= nil then return v end
    if funcs[k] then return funcs[k] end
    if MATHENV[k] ~= nil then return MATHENV[k] end
    return P.FIT and P.FIT.MATH[k] or nil
  end })
  local function gp_num(expr)
    if expr:find(GP_EXPR_BAD) or expr:find("$", 1, true) then return nil end
    expr = gp_tr(expr)
    local f = load("return (" .. expr .. ")", "gp", "t", genv)
    if not f then return nil end
    local ok, v = pcall(f)
    if ok and type(v) == "number" then return v end
    return nil
  end
  local function split_concat(s)                         -- 文字列の連結 ( "a" . b . "c" ): 括弧・引用符の外の「 . 」で分ける
    local out, cur, depth, q = {}, {}, 0, nil
    local i = 1
    while i <= #s do
      local ch = s:sub(i, i)
      if q then
        if ch == q then q = nil end
        cur[#cur + 1] = ch
      elseif ch == "'" or ch == '"' then q = ch; cur[#cur + 1] = ch
      else
        if ch == "(" then depth = depth + 1 elseif ch == ")" then depth = depth - 1 end
        if ch == "." and depth == 0 and s:sub(i - 1, i - 1):match("%s") and s:sub(i + 1, i + 1):match("%s") then
          out[#out + 1] = table.concat(cur); cur = {}
        else cur[#cur + 1] = ch end
      end
      i = i + 1
    end
    out[#out + 1] = table.concat(cur)
    return out
  end
  local gp_str
  gp_str = function(arg)                                 -- 'text' / "text" / 文字列の変数 / sprintf(fmt, 数, ...) / それらの連結。読めなければ nil
    arg = arg:match("^%s*(.-)%s*$")
    local parts = split_concat(arg)
    if #parts > 1 then
      local acc = {}
      for _, p1 in ipairs(parts) do
        local v = gp_str(p1)
        if v == nil then return nil end
        acc[#acc + 1] = v
      end
      return table.concat(acc)
    end
    local q = arg:sub(1, 1)
    if (q == "'" or q == '"') and arg:sub(-1) == q and #arg >= 2 then return gp_unquote(arg) end
    if svars[arg] ~= nil then return svars[arg] end
    local inner = arg:match("^sprintf%s*(%b())$")
    if inner then
      local items = gp_split_commas(inner:sub(2, -2))
      local fmt = gp_str(items[1] or "")
      if not fmt then return nil end
      local vals = {}
      for k = 2, #items do
        local sv = gp_str(items[k])
        local nv = (sv == nil) and gp_num(items[k]) or nil
        if sv == nil and nv == nil then return nil end
        vals[#vals + 1] = (nv ~= nil) and nv or sv
      end
      local out, k, i = {}, 0, 1
      while i <= #fmt do
        local c = fmt:sub(i, i)
        if c ~= "%" then out[#out + 1] = c; i = i + 1
        elseif fmt:sub(i + 1, i + 1) == "%" then out[#out + 1] = "%"; i = i + 2
        else
          local flags, conv = fmt:match("^%%([%-%+ #0]*%d*%.?%d*)([diuxXeEfgGs])", i)
          if not flags then return nil end
          k = k + 1
          local v = vals[k]
          if v == nil then return nil end
          local okf, s
          if conv == "d" or conv == "i" or conv == "u" then okf, s = pcall(string.format, "%" .. flags:gsub("%..*$", "") .. ".0f", v)
          elseif conv == "s" then okf, s = true, tostring(v)
          else okf, s = pcall(string.format, "%" .. flags .. conv, v) end
          if not okf then return nil end
          out[#out + 1] = s
          i = i + 1 + #flags + 1
        end
      end
      return table.concat(out)
    end
    return nil
  end
  local function def_func(name, expr)
    if expr:find(GP_EXPR_BAD) or expr:find("$", 1, true) then return false end
    expr = gp_tr(expr)
    local f = load("return function(x) return " .. expr .. " end", "gp", "t", genv)
    if not f then return false end
    local ok, fn = pcall(f)
    if not ok then return false end
    funcs[name] = fn; fdefs[name] = expr
    return true
  end
  local LABEL_KW = { left = 1, right = 1, center = 1, font = 1, tc = 1, textcolor = 1, rotate = 1, front = 1, back = 1, point = 1, nopoint = 1, offset = 1 }
  local PLOT_KW = { with = 1, w = 1, wi = 1, wit = 1, lw = 1, lc = 1, pt = 1, ps = 1, dt = 1, lt = 1, linewidth = 1, linecolor = 1, pointtype = 1,
                    pointsize = 1, dashtype = 1, notitle = 1, title = 1, t = 1, using = 1, u = 1 }
  local function cut_str_expr(after, kws)                -- 文字列の式の部分だけを取り出す (set label: left / right / font ... の手前まで。plot の title: with / lw ... の手前まで)
    kws = kws or LABEL_KW
    local depth, q = 0, nil
    local i = 1
    while i <= #after do
      local ch = after:sub(i, i)
      if q then if ch == q then q = nil end
      elseif ch == "'" or ch == '"' then q = ch
      elseif ch == "(" then depth = depth + 1
      elseif ch == ")" then depth = depth - 1
      elseif depth == 0 and ch:match("%s") and after:sub(i):match("^%s+(%a+)") then
        local w2 = after:sub(i):match("^%s+(%a+)")
        local nxtc = after:sub(i):match("^%s+%a+%s*(.?)")                -- a * w + b の w は式の一部 (後ろが演算子)
        if kws[w2] and (w2 == "notitle" or not nxtc:match("[%+%-%*/%^=%)]")) then return after:sub(1, i - 1), after:sub(i) end
      end
      i = i + 1
    end
    return after, ""
  end
  local fitres, fitlabel
  local fitbyfn, fitnamed = {}, {}
  fitlabel = pre_fa
  local function do_fit(rest)
    local rng, tail = rest:match("^(%[[^%]]*%])%s*(.*)$")
    if not rng then tail = rest end
    local fname, tail2 = tail:match("^([%a_][%w_]*)%s*%(%s*x%s*%)%s*(.*)$")
    if not fname or not funcs[fname] then return false end
    local dname, tail3 = tail2:match("^%$([%w_]+)%s*(.*)$")
    if not dname or not blocks[dname] then return false end
    local cols, tail4 = tail3:match("^u[sing]*%s+([%d:]+)%s*(.*)$")
    if not cols then cols, tail4 = "1:2", tail3 end
    local c = {}
    for nn in cols:gmatch("%d+") do c[#c + 1] = tonumber(nn) end
    if #c < 2 then return false end
    local names = {}
    local via = tail4:match("%f[%w]via%s+(.*)$")
    if not via then return false end
    for nm in via:gmatch("[^,%s]+") do
      if not nm:match("^[%a_][%w_]*$") then return false end
      names[#names + 1] = nm
    end
    if #names == 0 then return false end
    local lo, hi
    if rng then
      local a, b = rng:match("^%[%s*([^:%]]*)%s*:%s*([^%]]*)%s*%]$")
      lo, hi = tonumber(a or ""), tonumber(b or "")
    end
    local fx, fy, fs = {}, {}, {}
    local haveerr = (#c >= 3)
    for _, row in ipairs(blocks[dname]) do
      local x, y = row[c[1]], row[c[2]]
      if finite(x) and finite(y) and (not lo or x >= lo) and (not hi or x <= hi) then
        fx[#fx + 1], fy[#fy + 1] = x, y
        fs[#fs + 1] = haveerr and row[c[3]] or nil
      end
    end
    if #fx == 0 then return false end
    for _, nm in ipairs(names) do if vars[nm] == nil then vars[nm] = 1 end end
    local p0 = {}
    for i, nm in ipairs(names) do p0[i] = vars[nm] end
    local fn = funcs[fname]
    local function model(x, p)
      for i, nm in ipairs(names) do vars[nm] = p[i] end
      local okm, v = pcall(fn, x)
      return okm and type(v) == "number" and v or 0 / 0
    end
    local okfit, r = pcall(P.FIT.lm, model, p0, fx, fy, haveerr and fs or nil)
    if not okfit then
      warn("gnuplot: fit に失敗しました: " .. tostring(r))
      for i, nm in ipairs(names) do vars[nm] = p0[i] end
      return true
    end
    for i, nm in ipairs(names) do vars[nm] = r.p[i]; vars[nm .. "_err"] = r.err[i] end
    vars.FIT_NDF, vars.FIT_WSSR, vars.FIT_STDFIT, vars.FIT_R2, vars.fit_r2 = r.ndf, r.chi2, r.rms, r.r2, r.r2
    local en, ev, isn = {}, {}, {}
    for i, nm in ipairs(names) do en[i], ev[i], isn[nm] = nm, r.p[i], true end
    for id in fdefs[fname]:gmatch("[%a_][%w_]*") do                  -- 固定した定数 (omega など) も、数にして式に入れる
      if id ~= "x" and not isn[id] and type(vars[id]) == "number" then isn[id] = true; en[#en + 1] = id; ev[#ev + 1] = vars[id] end
    end
    local okq, eq = pcall(P.FIT.eqn, fdefs[fname], en, ev, { lhs = "y", sig = 4 })
    svars.fit_eq = okq and ("$" .. eq .. "$") or ""
    svars.fit_par = "$" .. P.FIT.params_tex(names, r.p, r.err, 4) .. "$"
    svars.fit_r2s = (r.r2 == r.r2) and string.format("$R^{2}=%.4f$", r.r2) or ""
    fitres = { names = names, r = r, expr = fdefs[fname], enames = en, evals = ev }
    P.reg_fit(fitres)
    fitbyfn[fname] = fitres
    return true
  end
  for _, st in ipairs(stmts) do
    local cmd, rest = st:match("^(%a+)%s*(.*)$")
    local dfn, dexpr = st:match("^([%a_][%w_]*)%s*%(%s*x%s*%)%s*=%s*(.+)$")
    local avar, aexpr = st:match("^([%a_][%w_]*)%s*=%s*([^=].*)$")
    local eqn_name, eqn_rhs = st:match("^(.-)%s*\\equiv%s*(.-)%s*$")
    if eqn_name and eqn_name ~= "" then                                  -- F_1 \equiv f(x)  (または fit): 直前のフィットに名前を付ける
      local fnm = eqn_rhs:match("^([%a_][%w_]*)%s*%(%s*x%s*%)$") or eqn_rhs:match("^([%a_][%w_]*)$")
      local fr = (fnm and fitbyfn[fnm]) or fitres
      if not fr then return nil end
      P.reg_fit(fr, eqn_name)
      fitnamed[P.fit_key(eqn_name)] = fr
    elseif dfn then
      if not def_func(dfn, dexpr) then return nil end
    elseif avar and avar ~= "set" and avar ~= "unset" and avar ~= "plot" and avar ~= "fit" then
      local sv = gp_str(aexpr)
      if sv ~= nil then svars[avar] = sv
      else
        local nv = gp_num(aexpr)
        if nv == nil then return nil end
        vars[avar] = nv
      end
    elseif cmd == "fit" then
      if not P.FIT or not do_fit(rest) then return nil end
    elseif cmd == "set" and rest:match("^fitlabel") then          -- set fitlabel [at graph x,y] [right] [bottom] [params] [r2]: フィットの式を図の中に書く
      local a = rest:gsub("^fitlabel%s*", "")
      local fx0, fy0 = a:match("at%s+graph%s+([%-%d%.]+)%s*,%s*([%-%d%.]+)")
      fitlabel = { x = tonumber(fx0 or ""), y = tonumber(fy0 or ""), right = a:find("%f[%a]right%f[%A]") ~= nil, bottom = a:find("%f[%a]bottom%f[%A]") ~= nil,
                   params = a:find("%f[%a]params%f[%A]") ~= nil, r2 = a:find("%f[%a]r2%f[%A]") ~= nil }
    elseif cmd == "set" or cmd == "unset" then
      local what, arg = rest:match("^(%a+)%s*(.*)$")
      if not what then return nil end
      if cmd == "set" and (what == "xlabel" or what == "ylabel" or what == "title") then
        local a0 = (arg:gsub("%s+font%s+.*$", ""))
        spec[what] = gp_str(a0) or gp_unquote(a0)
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
        local mode, xs, ys, after, label, rest2
        if body:match("^at%s") then                                    -- set label at graph x,y 'text' (座標が先)
          mode, xs, ys, after = body:match("^at%s+(%a+)%s+([%-%+%d%.eE]+)%s*,%s*([%-%+%d%.eE]+)%s*(.*)$")
          if not mode then xs, ys, after = body:match("^at%s+([%-%+%d%.eE]+)%s*,%s*([%-%+%d%.eE]+)%s*(.*)$"); mode = "first" end
          if not xs then return nil end
          local texpr
          texpr, rest2 = cut_str_expr(after)
          label = gp_str(texpr)
        else                                                           -- set label "text" at graph x,y (gnuplot の普通の書き方。text は sprintf や fit_eq でもよい)
          local init = 1
          while true do
            local s1, e1 = body:find("%s+at%s", init)
            if not s1 then return nil end
            local cand = gp_str(body:sub(1, s1 - 1))
            if cand ~= nil then
              local tail = body:sub(e1 + 1)
              mode, xs, ys, after = tail:match("^(%a+)%s+([%-%+%d%.eE]+)%s*,%s*([%-%+%d%.eE]+)%s*(.*)$")
              if not mode then xs, ys, after = tail:match("^([%-%+%d%.eE]+)%s*,%s*([%-%+%d%.eE]+)%s*(.*)$"); mode = "first" end
              if not xs then return nil end
              label, rest2 = cand, after
              break
            end
            init = e1
          end
        end
        if not xs or label == nil then return nil end
        if mode ~= "graph" and mode ~= "first" then return nil end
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
      elseif cmd == "set" and what == "boxwidth" then
        local bw = tonumber(arg:match("^([%d%.]+)"))
        if bw then spec.boxw = bw end
      elseif cmd == "set" and what == "style" and arg:match("^fill") then
        local d = arg:match("solid%s*([%d%.]*)")
        if d then spec.fill = tonumber(d) or 1 elseif arg:find("empty", 1, true) then spec.fill = 0 end
      elseif cmd == "set" and what == "style" and arg:match("^data") then          -- set style data histograms / boxes / lines ...
        local w = arg:match("^data%s+(%a+)")
        spec.datastyle = w and STYLE_MAP[w] or nil
      elseif cmd == "set" and what == "style" and arg:match("^hist") then          -- set style histogram rowstacked
        if arg:find("rowstacked", 1, true) then spec.hist_stack = "rowstacked" else spec.hist_stack = nil end
      elseif cmd == "set" and what == "arrow" then                                 -- set arrow from x,y to x,y [nohead] [lc ..] [lw ..]
        local fm, fx, fy, tm, tx, ty = arg:match("from%s+(%a*)%s*([%-%+%d%.eE]+)%s*,%s*([%-%+%d%.eE]+)%s+r?to%s+(%a*)%s*([%-%+%d%.eE]+)%s*,%s*([%-%+%d%.eE]+)")
        if not fx then return nil end
        local colr = arg:match("%f[%w]lc%s+rgb%s+(['\"][^'\"]*['\"])") or arg:match("%f[%w]lc%s+(['\"][^'\"]*['\"])")
        local ar = { fm = (fm == "graph") and "graph" or "first", tm = (tm == "graph") and "graph" or "first", x1 = tonumber(fx), y1 = tonumber(fy),
                     x2 = tonumber(tx), y2 = tonumber(ty), head = not arg:find("nohead", 1, true), both = arg:find("heads", 1, true) ~= nil,
                     lw = tonumber(arg:match("%f[%w]lw%s+([%d%.]+)") or "") }
        if colr then ar.color = rgb_of(gp_unquote(colr)) end
        spec.arrows = spec.arrows or {}
        spec.arrows[#spec.arrows + 1] = ar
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
    local fq, fafter = s:match("^(['\"][^'\"]+['\"])%s*(.*)$")          -- plot 'data.dat' using ... (ファイルを直接読む)
    local tstart
    if dname or fq then
      if dname then
        src = blocks[dname]
        if not src then return nil end
        tail = after
      else
        local fname = gp_unquote(fq)
        src = blocks["file:" .. fname]
        if not src then
          local fh = io.open(fname, "r")
          if not fh then return nil end
          src = {}
          for ln in fh:lines() do
            ln = ln:gsub("\r$", ""):gsub("%s*#.*$", "")
            if ln:match("%S") then
              local row = { s = {} }
              local k = 0
              for w1 in ln:gsub(",", " "):gmatch("%S+") do
                k = k + 1
                row[k] = (w1 == "nan") and (0 / 0) or tonumber(w1)
                row.s[k] = (w1:gsub('^"(.*)"$', "%1"))
              end
              src[#src + 1] = row
            end
          end
          fh:close()
          blocks["file:" .. fname] = src
        end
        tail = fafter
      end
      -- using の指定: 列の番号、($2+$3) のような式、xtic(1) / xticlabels(1) (目盛りの名前)
      local items = {}
      local us, ue = tail:find("^u[sing]*%s+")
      if us then
        local k, depth, cur = ue + 1, 0, {}
        while k <= #tail do
          local ch = tail:sub(k, k)
          if ch == "(" then depth = depth + 1 elseif ch == ")" then depth = depth - 1 end
          if depth == 0 and (ch:match("%s")) then break end
          if depth == 0 and ch == ":" then items[#items + 1] = table.concat(cur); cur = {}
          else cur[#cur + 1] = ch end
          k = k + 1
        end
        items[#items + 1] = table.concat(cur)
        tail = tail:sub(k):match("^%s*(.*)$")
      else items = { "1", "2" } end
      local c = {}
      for _, it in ipairs(items) do
        local tn = it:match("^xtic[a-z]*%((%d+)%)$")
        if tn then sr.xtic = tonumber(tn)
        elseif it:match("^%d+$") then c[#c + 1] = tonumber(it)
        else
          local ex = it:match("^%((.*)%)$") or it
          ex = ex:gsub("%$(%d+)", "c[%1]"):gsub("column%s*%(%s*(%d+)%s*%)", "c[%1]")
          local f = load("return function(c) return " .. gp_tr(ex) .. " end", "gpcol", "t", genv)
          if not f then return nil end
          local okf, fn = pcall(f)
          if not okf then return nil end
          c[#c + 1] = { f = fn }
        end
      end
      if sr.xtic and #c == 1 then table.insert(c, 1, 0) end             -- using 2:xtic(1): x は 0,1,2,… (行の番号)
      if #c == 1 then table.insert(c, 1, 0) end                         -- using 2: x は 0,1,2,…
      sr.cols = c
      sr.src = src
      sr.default = "points"
    else
      -- 式 (x の関数)。with / title などの手前まで
      local e, t2 = cut_str_expr(s, PLOT_KW)
      e = e:match("^%s*(.-)%s*$")
      if t2 ~= "" then t2 = t2:match("^%s*(.-)%s*$") end
      if e:find("^['\"]") then return nil end            -- ファイルは対応しない
      sr.fn = gp_func(e, genv)
      if not sr.fn then return nil end
      tail = t2
      sr.default = "lines"
    end
    -- 見た目の指定
    local style
    local w1 = tail:match("%f[%w]w[ith]*%s+(%a+)")
    if w1 then
      style = STYLE_MAP[w1]
      if not style then return nil end
    end
    sr.style = style or (sr.src and spec.datastyle) or sr.default
    if sr.style == "yerr" and tail:find("filledcurves", 1, true) then sr.style = "filledcurves" end
    do                                                             -- 塗り: fs solid [濃さ] / fill solid / empty
      local fsd = tail:match("%f[%w]fs%s+solid%s*([%d%.]*)") or tail:match("%f[%w]fill%s+solid%s*([%d%.]*)")
      if fsd then sr.fill = tonumber(fsd) or 1
      elseif tail:match("%f[%w]fs%s+empty") or tail:match("%f[%w]fill%s+empty") then sr.fill = 0 end
      local bw = tail:match("%f[%w]boxwidth%s+([%d%.]+)")
      if bw then sr.boxw = tonumber(bw) end
    end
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
    local ti
    do
      local tt = tail:match("%f[%w]t[itle]*%s+(.*)$")
      if tt and not tt:match("^w[ith]*%s") and not tt:match("^l[wct]%s") then
        local te = cut_str_expr(tt, PLOT_KW)
        local ts = gp_str(te)
        if ts ~= nil then ti = ts; sr.title = ts end
      end
    end
    if not ti and not tail:find("notitle", 1, true) and sr.fn then sr.title = nil end
    specs[#specs + 1] = sr
  end
  -- 関数の描く範囲: xrange があればそれ、なければ、ほかの系列のデータ範囲 (なければ -10:10)
  local lo, hi = spec.xmin, spec.xmax
  if not lo or not hi then
    local dlo, dhi = math.huge, -math.huge
    for _, sr in ipairs(specs) do
      if sr.src then
        for ri, row in ipairs(sr.src) do
          local x = colval(row, sr.cols[1], ri)
          if finite(x) then if x < dlo then dlo = x end; if x > dhi then dhi = x end end
        end
      end
    end
    if dlo == math.huge then dlo, dhi = -10, 10 end
    lo = lo or dlo; hi = hi or dhi
  end
  for _, sr in ipairs(specs) do
    local out = { style = sr.style, lw = sr.lw, ps = sr.ps, dt = sr.dt, color = sr.color, title = sr.title, pts = {},
                  fill = sr.fill or spec.fill, boxw = sr.boxw or spec.boxw }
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
      for ri, row in ipairs(sr.src) do
        local x, y = colval(row, c[1], ri), colval(row, c[2], ri)
        if sr.xtic then
          spec.xtl = spec.xtl or {}
          spec.xtl[#spec.xtl + 1] = { x = x, text = row.s and row.s[sr.xtic] or tostring(x) }
        end
        local a, b
        if st == "yerr" then b = colval(row, c[3], ri)
        elseif st == "xerr" then a = colval(row, c[3], ri)
        elseif st == "xyerr" then a, b = colval(row, c[3], ri), colval(row, c[4], ri) end
        out.pts[#out.pts + 1] = { x or 0 / 0, y or 0 / 0, a, b }
      end
    end
    out.histo = (sr.style == "histograms")
    spec.series[#spec.series + 1] = out
  end
  -- ヒストグラム (with histograms / set style data histograms): 系列を、行ごとに横に並べる (clustered) か、積む (rowstacked)
  do
    local hs = {}
    for _, s in ipairs(spec.series) do if s.histo then hs[#hs + 1] = s end end
    if #hs > 0 then
      local n = #hs
      local gapw = 0.8
      local bw = (spec.boxw and spec.hist_stack ~= "rowstacked") and spec.boxw or (gapw / (spec.hist_stack == "rowstacked" and 1 or n))
      local nrow = #hs[1].pts
      for k, s in ipairs(hs) do
        s.style = "boxes"
        s.boxw = bw
        if not s.fill then s.fill = 0.6 end
        local pts = {}
        for i = 1, nrow do
          local p = s.pts[i]
          local xi = i - 1
          if spec.hist_stack == "rowstacked" then
            local base = 0
            for j = 1, k - 1 do base = base + (hs[j].pts[i] and hs[j].pts[i][2] or 0) end
            pts[i] = { xi, base + (p and p[2] or 0), nil, nil, base = base }
          else
            pts[i] = { xi + (k - (n + 1) / 2) * bw, p and p[2] or 0 / 0 }
          end
        end
        s.pts = pts
      end
      -- 目盛りは、xtic で名前がついたものだけ。位置は 0,1,2,…
      if spec.xtl then
        local seen, uniq = {}, {}
        for _, t in ipairs(spec.xtl) do local key = t.text .. "|" .. t.x; if not seen[key] then seen[key] = 1; uniq[#uniq + 1] = t end end
        spec.xtl = uniq
      end
    end
  end
  if fitlabel and fitres then                                  -- set fitlabel: 式 (と、係数・決定係数) を図の中に書く
    local lines = {}
    local use = fitres
    if fitlabel.names then
      use = nil
      for _, nm in ipairs(fitlabel.names) do use = use or fitnamed[P.fit_key(nm)] or (P.fit_names or {})[P.fit_key(nm)] end
      if not use then warn("fitalign: その名前のフィットがありません"); use = fitres end
    end
    local q_eq, q_par, q_r2 = svars.fit_eq, svars.fit_par, svars.fit_r2s
    if use ~= fitres and use then
      local okq, eq = pcall(P.FIT.eqn_of, use, { lhs = "y", sig = 4 })
      q_eq = okq and ("$" .. eq .. "$") or ""
      q_par = "$" .. P.FIT.params_tex(use.names, use.r.p, use.r.err, 4) .. "$"
      q_r2 = (use.r.r2 == use.r.r2) and string.format("$R^{2}=%.4f$", use.r.r2) or ""
    end
    if not fitlabel.noeq then lines[1] = q_eq end
    if fitlabel.params then
      for _, ch in ipairs(P.FIT.params_chunks((use or fitres).names, (use or fitres).r.p, (use or fitres).r.err, 4, 2)) do lines[#lines + 1] = ch end
    end
    if fitlabel.r2 and q_r2 ~= "" then lines[#lines + 1] = q_r2 end
    local x0 = fitlabel.x or (fitlabel.right and 0.96 or 0.04)
    spec.labels = spec.labels or {}
    for k, text in ipairs(lines) do
      local y0
      if fitlabel.y then y0 = fitlabel.y - (k - 1) * 0.085
      elseif fitlabel.bottom then y0 = 0.07 + (#lines - k) * 0.085
      else y0 = 0.93 - (k - 1) * 0.085 end
      spec.labels[#spec.labels + 1] = { mode = "graph", x = x0, y = y0, text = text, align = fitlabel.right and "r" or "l" }
    end
  end
  local ok, tex = pcall(NATIVE.render, spec)
  if not ok then return nil end
  return tex
end
