-- 開発用\test_cpp.lua : Cplpl (C++) の変換器とインタプリタの試験。 texlua 開発用\test_cpp.lua
kpse.set_program_name("texlua")
local f = io.open(kpse.find_file("protex.sty", "tex"), "rb"); local src = f:read("*a"); f:close()
local buf = {}
for ln in (src .. "\n"):gmatch("([^\n]*)\n") do if ln:sub(1, 2) == "%|" then buf[#buf + 1] = (ln:sub(3):gsub("\r$", "")) end end
tex = tex or {}; tex.jobname = "x"
assert(load(table.concat(buf, "\n"), "protex.sty"))()
local P = protex
local fails = 0
local function run(lang, code, input)
  local lines = {}
  for l in (code .. "\n"):gmatch("([^\n]*)\n") do lines[#lines + 1] = l end
  P.jsjava_run(lines, { show = "out", input = input }, lang)
  return P.c_last_output
end
local function check(name, got, want)
  if got ~= want then fails = fails + 1; print("NG  " .. name .. "\n    got : " .. tostring(got):gsub("\n", "|") .. "\n    want: " .. want:gsub("\n", "|"))
  else print("OK  " .. name) end
end
check("js basic", run("js", [[let a = 3; const b = 2^{10}; console.log(a, b, 7 \bmod 3, 5!, |-4|, \frac{1}{4});]]), "3 1024 1 120 4 0.25\n")
check("js logic", run("js", [[console.log(5 \land 3, 5 \lor 3, 5 \oplus 3, 1 \ll 4, \neg true, 3 \neq 4, 3 \le 3);]]), "1 7 6 16 false true true\n")
check("js func", run("js", [[function f(n){ return n<2? n : f(n-1)+f(n-2); } const xs=[1,2,3].map(x=>x^2); console.log(f(15), xs, `s=${\sqrt{16}}`);]]), "610 [ 1, 4, 9 ] s=4\n")
check("js class", run("js", [[class A{constructor(x){this.x=x;} get2(){return this.x*2;}} class B extends A{ get2(){return super.get2()+1;}} const o=new B(5); console.log(o.get2(), {a:1,b:[2]});]]), "11 { a: 1, b: [ 2 ] }\n")
check("js try", run("js", [[try { throw new Error("bad"); } catch(e){ console.log(e.message); } finally { console.log("f"); }]]), "bad\nf\n")
check("java basic", run("java", [[public class M { public static void main(String[] a){ int x = 7; double y = x / 2; System.out.println(x + " " + y + " " + 2^{3} + " " + \frac{7}{2} + " " + (7 \bmod 3)); } }]]), "7 3.0 8 3 1\n")
check("java class", run("java", [[class P{ int v; P(int v){this.v=v;} int dbl(){return v*2;} } public class M{ public static void main(String[] a){ P p=new P(4); System.out.printf("%d %.2f%n", p.dbl(), 3.14159); int[] arr={3,1,2}; java.util.Arrays.sort(arr); System.out.println(java.util.Arrays.toString(arr)); } }]]), "8 3.14\n[1, 2, 3]\n")
check("java scanner", run("java", [[import java.util.*; public class M{ public static void main(String[] a){ Scanner s=new Scanner(System.in); int n=s.nextInt(); long f=1; for(int i=1;i<=n;i++) f*=i; System.out.println(f + " " + n!); } }]], "5"), "120 120\n")
check("assign ops", run("js", [[let a=5; a \oplus= 3; let b=6; b \land= 3; let c=1; c \lor= 4; let d=2; d ^= 3; let e=17; e \bmod= 5; let g=-8; g \ggg= 28; console.log(a,b,c,d,e,g);]]), "6 2 5 8 2 15\n")
print(fails == 0 and "ALL OK" or (fails .. " failed"))