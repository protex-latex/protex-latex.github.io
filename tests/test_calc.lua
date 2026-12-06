-- 開発用\test_cpp.lua : Cplpl (C++) の変換器とインタプリタの試験。 texlua 開発用\test_cpp.lua
kpse.set_program_name("texlua")
local f = io.open(kpse.find_file("protex.sty", "tex"), "rb"); local src = f:read("*a"); f:close()
local buf = {}
for ln in (src .. "\n"):gmatch("([^\n]*)\n") do if ln:sub(1, 2) == "%|" then buf[#buf + 1] = (ln:sub(3):gsub("\r$", "")) end end
tex = tex or {}; tex.jobname = "x"
assert(load(table.concat(buf, "\n"), "protex.sty"))()
local P = protex
local fails = 0
local function lines(c) local l = {}; for x in (c .. "\n"):gmatch("([^\n]*)\n") do l[#l + 1] = x end return l end
local function check(name, got, want)
  if got ~= want then fails = fails + 1; print("NG  " .. name .. "\n    got : " .. tostring(got):gsub("\n", "|") .. "\n    want: " .. want:gsub("\n", "|"))
  else print("OK  " .. name) end
end
local function jj(lang, c) P.jsjava_run(lines(c), { show = "out" }, lang); return P.c_last_output end
local function sci(lang, c) P.sci_run(lines(c), { show = "out" }, lang); return P.c_last_output end
check("js", jj("js", [[console.log(\int_{0}^{2} (3x^2+2x)\,dx, \lim_{x \to 0} \frac{\sin(x)}{x}, \sum_{k=1}^{10} k^2, \prod_{k=1}^{5} k);
let x = 2; console.log(\frac{d}{dx} x^3, \frac{d^2}{dx^2} x^3, \int_{0}^{\infty} e^{-t} dt);]]), "12 1 385 120\n12 12 1\n")
check("java", jj("java", [[public class M { public static void main(String[] a){ double x = 2; System.out.println(\int_{0}^{2} (3x^2+2x)\,dx + " " + \sum_{k=1}^{10} k^2 + " " + \frac{d}{dx} x^3); } }]]), "12 385 12\n")
check("matlab", sci("matlab", "x = 2;\ndisp(\\int_{0}^{2} (3*x^2+2*x)\\,dx)\ndisp(\\lim_{x \\to 0} \\frac{\\sin(x)}{x})\ndisp(\\sum_{k=1}^{10} k^2)\ndisp(\\frac{d}{dx} x^3)"), "12\n1\n385\n12\n")
check("julia", sci("julia", "x = 2\nprintln(\\int_{0}^{\\pi} \\sin(x) \\, dx, \" \", \\sum_{k=1}^{10} k^2, \" \", \\frac{d}{dx} x^3, \" \", \\lim_{x \\to 1} \\frac{x^2-1}{x-1})"), "2 385 12 2\n")
check("R", sci("r", "x <- 2\ncat(\\int_{0}^{1} x^2 \\, dx, \\frac{d}{dx} x^3, \\sum_{k=1}^{4} k, \"\\n\")"), "0.3333333 12 10 \n")
check("python", (P.run_program(lines("x = 2\nprint(\\int_{0}^{2} (3*x**2+2*x)\\,dx, \\frac{d}{dx} x**3, \\lim_{x \\to 0} \\frac{sin(x)}{x})"), { lang = "python", show = "out" }):gsub("\\;", " ")), "\\begin{tlout}\\ensuremath{12  12  1}\\end{tlout}")
check("indef js", jj("js", "const F = \\int x^2 \\, dx; console.log(F(3));"), "9\n")
check("indef julia", sci("julia", "F = \\int x^2 \\, dx\nprintln(F(3))"), "9\n")
check("indef matlab", sci("matlab", "F = \\int x^2 \\, dx;\ndisp(F(3))"), "9\n")
check("indef R", sci("r", "F <- \\int x^2 \\, dx\ncat(F(3), \"\\n\")"), "9 \n")
check("indef python", (P.run_program(lines("F = \\int x**2 \\, dx\nprint(F(3))"), { lang = "python", show = "out" }):gsub("\\;", " ")), "\\begin{tlout}\\ensuremath{9}\\end{tlout}")
print(fails == 0 and "ALL OK" or (fails .. " failed"))