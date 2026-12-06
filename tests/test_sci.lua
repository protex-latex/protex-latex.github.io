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
print(fails == 0 and "ALL OK" or (fails .. " failed"))