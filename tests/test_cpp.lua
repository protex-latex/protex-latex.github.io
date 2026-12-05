-- 開発用\test_cpp.lua : Cplpl (C++) の変換器とインタプリタの試験。 texlua 開発用\test_cpp.lua
kpse.set_program_name("texlua")
local f = io.open(kpse.find_file("protex.sty", "tex"), "rb"); local src = f:read("*a"); f:close()
local buf = {}
for ln in (src .. "\n"):gmatch("([^\n]*)\n") do if ln:sub(1, 2) == "%|" then buf[#buf + 1] = (ln:sub(3):gsub("\r$", "")) end end
tex = tex or {}; tex.jobname = "x"
assert(load(table.concat(buf, "\n"), "protex.sty"))()
local P = protex
local fails = 0
local function run(code, input)
  local lines = {}
  for l in (code .. "\n"):gmatch("([^\n]*)\n") do lines[#lines + 1] = l end
  P.run_c(lines, { cpp = true, show = "out", input = input })
  return P.c_last_output
end
local function check(name, got, want)
  if got ~= want then fails = fails + 1; print("NG  " .. name .. "\n    got : " .. tostring(got):gsub("\n", "|") .. "\n    want: " .. want:gsub("\n", "|"))
  else print("OK  " .. name) end
end
check("cout", run([[#include <iostream>
using namespace std;
int main() { int a = 3; double x = 2.5; char c = 'Z'; bool ok = a < 4;
  cout << "a=" << a << " x=" << x << " c=" << c << " ok=" << ok << endl; return 0; }]]), "a=3 x=2.5 c=Z ok=1\n")
check("fixed/setprecision/setw", run([[#include <iostream>
#include <iomanip>
using namespace std;
int main() { cout << fixed << setprecision(3) << 2.0 << " " << setw(5) << 42 << endl; return 0; }]]), "2.000    42\n")
check("参照渡し", run([[#include <iostream>
using namespace std;
void sw(int& a, int& b) { int t = a; a = b; b = t; }
int main() { int a = 1, b = 2; sw(a, b); cout << a << b << endl; return 0; }]]), "21\n")
check("vector と範囲 for", run([[#include <iostream>
#include <vector>
using namespace std;
int main() { vector<int> v; for (int i = 1; i <= 4; i++) v.push_back(i * i);
  int s = 0; for (int x : v) s += x; cout << v.size() << " " << s << " " << v.back() << endl; return 0; }]]), "4 30 16\n")
check("string", run([[#include <iostream>
#include <string>
using namespace std;
int main() { string a = "ab", b = "cd"; string c = a + b + "!"; cout << c << " " << c.size() << " " << (a == b) << " " << c.substr(1, 2) << endl; return 0; }]]), "abcd! 5 0 bc\n")
check("class", run([[#include <iostream>
using namespace std;
class C { public: int n; C(int s) : n(s) {} void add(int d) { n += d; } int get() { return n; } };
int main() { C c(10); c.add(5); C* p = new C(1); p->add(2); cout << c.get() << " " << p->get() << endl; delete p; return 0; }]]), "15 3\n")
check("cin と while", run([[#include <iostream>
using namespace std;
int main() { int x, n = 0, s = 0; while (cin >> x) { n++; s += x; } cout << n << " " << s << endl; return 0; }]], "1 2 3 4"), "4 10\n")
check("auto と既定の引数", run([[#include <iostream>
using namespace std;
double area(double r, double pi = 3.14) { return pi * r * r; }
int main() { auto x = 2; auto y = 2.5; cout << x << " " << y << " " << area(1.0) << endl; return 0; }]]), "2 2.5 3.14\n")
check("struct の初期化", run([[#include <iostream>
using namespace std;
struct P { double x, y; };
int main() { P p = {1.0, 2.0}; p.x += 3; cout << p.x << " " << p.y << endl; return 0; }]]), "4 2\n")
check("割り算 / と \\frac", run([[#include <iostream>
using namespace std;
int main() { int a = 7, b = 2; double d = 9.0; cout << a / b << " " << \frac{a}{b} << " " << d / 2 << endl; return 0; }]]), "3 3 4.5\n")
print(fails == 0 and "全部OK" or ("失敗 " .. fails))