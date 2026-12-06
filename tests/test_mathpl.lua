-- 開発用\test_cpp.lua : Cplpl (C++) の変換器とインタプリタの試験。 texlua 開発用\test_cpp.lua
kpse.set_program_name("texlua")
local f = io.open(kpse.find_file("protex.sty", "tex"), "rb"); local src = f:read("*a"); f:close()
local buf = {}
for ln in (src .. "\n"):gmatch("([^\n]*)\n") do if ln:sub(1, 2) == "%|" then buf[#buf + 1] = (ln:sub(3):gsub("\r$", "")) end end
tex = tex or {}; tex.jobname = "x"
assert(load(table.concat(buf, "\n"), "protex.sty"))()
local P = protex
local fails = 0
local function mp(code)
  local out = P.run_program({ code }, { sym = true, echo = true, mpl = true, show = "out" })
  return (out:gsub("^.-= ", ""):gsub("}\\end{tlout}$", ""))
end
local function check(name, got, want)
  if got ~= want then fails = fails + 1; print("NG  " .. name .. "\n    got : " .. tostring(got) .. "\n    want: " .. want)
  else print("OK  " .. name) end
end
check("integrate def", mp("\\mathrm{integrate}(3x^2+2x, x, 0, 2)"), "12")
check("integrate indef", mp("\\mathrm{integrate}(x^2, x)"), "\\frac{x^{3}}{3}")
check("limit", mp("\\mathrm{limit}((x^2-1)/(x-1), x, 1)"), "2")
check("sum", mp("\\mathrm{sum}(k^2, k, 1, 10)"), "385")
check("det", mp("\\mathrm{det}(\\{\\{1,2\\},\\{3,4\\}\\})"), "-2")
check("eigen", mp("\\mathrm{eigenvalues}(\\{\\{2,1\\},\\{1,2\\}\\})"), "\\left\\{3,\\,1\\right\\}")
check("quaternion", mp("\\mathrm{quaternion}(0,1,0,0) * \\mathrm{quaternion}(0,0,1,0)"), "0 + 0\\,\\mathrm{i} + 0\\,\\mathrm{j} + 1\\,\\mathrm{k}")
check("TeX int", mp("\\int_{0}^{2} (3x^2+2x)\\,dx"), "12")
check("TeX lim", mp("\\lim_{x \\to 0} \\frac{\\sin(x)}{x}"), "1")
check("TeX d/dx", mp("\\frac{d}{dx} x^3"), "3 x^{2}")
check("TeX partial", mp("\\partial_x (x^2 y)"), "2 x y")
check("TeX d2", mp("\\frac{d^2}{dx^2} x^3"), "6 x")
-- 通常の mathematica 環境では、強化版の関数は使えない (軽いまま)
local plain = P.run_program({ "\\mathrm{limit}(x, x, 0)" }, { sym = true, echo = true, show = "out" })
check("plain has no limit", tostring(not plain:find("= 0", 1, true)), "true")
print(fails == 0 and "ALL OK" or (fails .. " failed"))