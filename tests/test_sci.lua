-- 開発用\test_cpp.lua : Cplpl (C++) の変換器とインタプリタの試験。 texlua 開発用\test_cpp.lua
kpse.set_program_name("texlua")
local f = io.open(kpse.find_file("protex.sty", "tex"), "rb"); local src = f:read("*a"); f:close()
local buf = {}
for ln in (src .. "\n"):gmatch("([^\n]*)\n") do if ln:sub(1, 2) == "%|" then buf[#buf + 1] = (ln:sub(3):gsub("\r$", "")) end end
tex = tex or {}; tex.jobname = "x"
assert(load(table.concat(buf, "\n"), "protex.sty"))()
local P = protex
local fails = 0
local function run(lang, code)
  local lines = {}
  for l in (code .. "\n"):gmatch("([^\n]*)\n") do lines[#lines + 1] = l end
  P.sci_run(lines, { show = "out" }, lang)
  return P.c_last_output
end
local function check(name, got, want)
  if got ~= want then fails = fails + 1; print("NG  " .. name .. "\n    got : " .. tostring(got):gsub("\n", "|") .. "\n    want: " .. want:gsub("\n", "|"))
  else print("OK  " .. name) end
end
check("julia basic", run("julia", [[x = 2^{10}; println(x, " ", \frac{1}{4}, " ", 7 \bmod 3, " ", 5!)
v = [1, 2, 3]; println(v .^ 2, " ", sum(v), " ", length(v))
for i in 1:3 print(i, ",") end
println()]]), "1024 0.25 1 120\n[1, 4, 9] 6 3\n1,2,3,\n")
check("julia func", run("julia", [[function f(n)
  n < 2 ? n : f(n-1) + f(n-2)
end
sq(x) = x^2
println(f(10), " ", sq(4), " ", "a=$(sq(3))")]]), "55 16 a=9\n")
check("julia matrix", run("julia", [[A = [1 2; 3 4]; B = A * A; println(B, " ", A^\top, " ", A[2, 1])]]), "[7 10; 15 22] [1 3; 2 4] 3\n")
check("matlab", run("matlab", [[x = 3;
y = x^2 + 1
v = [1 2 3];
disp(v * 2)
fprintf('%d %.2f\n', 7 \bmod 4, \sqrt{2});
for k = 1:3, s(k) = k^2; end
disp(sum(s))
A = [1 2; 3 4];
disp(A^\top)
if x > 2 \land y > 5, disp('big'), else, disp('small'), end]]), "y = 10\n   2   4   6\n3 1.41\n14\n   1   3\n   2   4\nbig\n")
check("matlab func", run("matlab", [[function r = sq(x)
  r = x^2;
end
disp(sq(5))
a = linspace(0, 1, 3);
disp(a)]]), "25\n        0   0.5000   1.0000\n")
check("R basic", run("r", [[x <- c(1, 2, 3)
y <- x^2
print(y)
f <- function(n) if (n < 2) n else f(n - 1) + f(n - 2)
cat("f(10) =", f(10), "\n")
s <- 0
for (i in 1:10) { s <- s + i }
print(s)
mean(x)
print(7 \bmod 3)]]), "[1] 1 4 9\nf(10) = 55 \n[1] 55\n[1] 2\n[1] 1\n")
check("R matrix", run("r", [[m <- matrix(1:6, nrow = 2)
print(m)
print(m[2, 3])]]), "     [,1] [,2] [,3]\n[1,]    1    3    5\n[2,]    2    4    6\n[1] 6\n")
check("julia comp", run("julia", "println([i^2 for i in 1:4 if i \\bmod 2 == 0])"), "[4, 16]\n")
check("matlab misc", run("matlab", "a = [1 2 3]\nb = a'\nz = a(end)\nt = [1 -2]"), "a =\n\n   1   2   3\n\nb =\n\n   1\n   2\n   3\n\nz = 3\nt =\n\n   1  -2\n\n")
check("R misc", run("r", "x <- seq(0, 1, by = 0.25)\nx\nsapply(1:3, function(k) k^2)"), "[1] 0.00 0.25 0.50 0.75 1.00\n[1] 1 4 9\n")
check("matlab complex", run("matlab", "z = (1 + 2i) * (3 - 1i)\nw = sqrt(-4)\ndisp(abs(3+4i))\nq = quat(1,2,3,4);\ndisp(q * qi)\ndisp(conj(q))"), "z = 5 + 5i\nw = 0 + 2i\n5\n-2 + 1i + 4j - 3k\n1 - 2i - 3j - 4k\n")
check("julia complex", run("julia", "z = (1 + 2im)^2\nprintln(z, \" \", abs(z), \" \", real(z))\nprintln(qi * qj)"), "-3 + 4im 5.0 -3\n0 + 0im + 0j + 1k\n")
check("R complex", run("r", "z <- complex(real = 1, imaginary = -1)\nprint(Mod(z))\nprint((1+2i) * (3+1i))\nprint(sqrt(as.complex(-1)))"), "[1] 1.414214\n[1] 1+7i\n[1] 0+1i\n")
check("matlab plot", (function() local l = {"x = 0:0.5:2;", "plot(x, x.^2, 'r--');", "xlabel('x');", "hold on"}; P.sci_run(l, { show = "both" }, "matlab"); return P.c_last_output end)(), "")
local function pl(code) local l = {}; for s in (code .. "\n"):gmatch("([^\n]*)\n") do l[#l + 1] = s end; return (P.run_program(l, { lang = "python", pl = true, show = "out" }):gsub("\\[;,]%a*", " ")) end
check("pythonpl", pl("print(qi * qj, qj * qi, (1 + 2j) * (3 - 1j))"):gsub("%s+", " "), "\\begin{tlout}\\ensuremath{0 + 0 \\mathrm{i} + 0 \\mathrm{j} + 1 \\mathrm{k} 0 + 0 \\mathrm{i} + 0 \\mathrm{j} - 1 \\mathrm{k} 5 + 5 \\mathrm{i}}\\end{tlout}")
check("pythonpl bit ops", (pl("print(2^3, 5 \\wedge 3, 5 \\vee 3, 5 \\oplus 3, 1 \\ll 4, 7 \\bmod 3)"):gsub("%s+", "")), "\\begin{tlout}\\ensuremath{8176161}\\end{tlout}")
print(fails == 0 and "ALL OK" or (fails .. " failed"))