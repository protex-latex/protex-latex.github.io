-- texlua 開発用\test_python.lua : Python の文法をそのまま実行する
local P = dofile("protex_core.lua")
local fails = 0
local function run(src, input)
  local lines = {}
  for ln in (src .. "\n"):gmatch("([^\n]*)\n") do lines[#lines + 1] = ln end
  P.run_program(lines, { lang = "python", input = input, show = "out" })
  local out = {}
  for _, row in ipairs(P.IO.out) do
    if row.fig then out[#out + 1] = "FIG"
    elseif row.raw then out[#out + 1] = row.raw
    else
      local c = {}
      for i, v in ipairs(row) do c[i] = P.plain(v) end
      out[#out + 1] = table.concat(c, " ")
    end
  end
  return table.concat(out, "|")
end
local function check(name, got, want)
  if got ~= want then fails = fails + 1; print("NG  " .. name .. "\n    got : " .. got .. "\n    want: " .. want)
  else print("OK  " .. name) end
end

check("print と算術", run([[
x = 7
print("x =", x, x // 2, x % 3, 2 ** 10, 7 / 2)]]), "x = 7 3 1 1024 3.5")
check("def と for", run([[
def fact(n):
    r = 1
    for i in range(1, n + 1):
        r *= i
    return r

print(fact(5), fact(10))]]), "120 3628800")
check("if/elif/else と while", run([[
n = 0
total = 0
while n < 10:
    n += 1
    if n % 2 == 0:
        continue
    elif n > 7:
        break
    else:
        total += n
print(total, n)]]), "16 9")
check("リストと内包表記", run([[
xs = [1, 2, 3, 4]
ys = [x**2 for x in xs if x % 2 == 0]
xs.append(10)
print(ys, len(xs), xs[-1], xs[1:3], sum(xs))]]), "{4, 16} 5 10 {2, 3} 20")
check("f 文字列", run([[
a = 3.14159
name = "pi"
print(f"{name} = {a:.2f}", f"{2*3:4d}")]]), "pi = 3.14    6")
check("numpy と数学関数", run([[
import numpy as np
import math
x = np.linspace(0, 1, 5)
y = x**2 + 1
print(y[2], np.sum(x), math.sqrt(16), np.pi > 3)]]), "1.25 2.5 4 true")
check("タプル代入と lambda", run([[
a, b = 1, 2
a, b = b, a
f = lambda t: t * 2 + a
print(a, b, f(5))]]), "2 1 12")
check("matplotlib", run([[
import matplotlib.pyplot as plt
import numpy as np
x = np.linspace(0, 6, 20)
plt.plot(x, np.sin(x), 'r--', label='sin')
plt.xlabel('x')
plt.legend()
plt.show()
print("done")]]), "FIG|done")
local function pyout(code) local l = {}; for x in (code .. "\n"):gmatch("([^\n]*)\n") do l[#l + 1] = x end; return P.run_program(l, { lang = "python", show = "out" }) end
local function chk(n, code, want) local got = pyout(code):gsub("\\;","")
  if not got:find(want, 1, true) then fails = fails + 1; print("NG  " .. n .. " got " .. got) else print("OK  " .. n) end end
chk("TeX bit ops", "print(2^3, 5 \\wedge 3, 5 \\vee 3, 5 \\oplus 3, 1 \\ll 4, 7 \\bmod 3)", "8176161")
print(fails == 0 and "全部OK" or (fails .. " 件失敗"))
