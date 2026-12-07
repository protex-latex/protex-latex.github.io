import subprocess, base64, sys, os
K = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "shared", "pxkernel", "kernel.py")
tests = [
 "1+2*3",
 "Integrate[x^2 Sin[x], x]",
 "D[Sin[x]^2, x]",
 "Solve[x^2 - 3x + 2 == 0, x]",
 "f[x_] := x^2 + 1; f[3]",
 "Table[i^2, {i, 1, 5}]",
 "Sum[1/n^2, {n, 1, Infinity}]",
 "Series[Exp[x], {x, 0, 4}]",
 "Limit[Sin[x]/x, x -> 0]",
 "Det[{{1,2},{3,4}}]",
 "Map[#^2 &, {1,2,3}]",
 "N[Pi, 20]",
 "Around[1.2, 0.1] * 2",
 "Plot[Sin[x], {x, 0, 6}, AxesLabel -> {\"x\", \"y\"}]",
 "Plot3D[Sin[x] Cos[y], {x, -3, 3}, {y, -3, 3}]",
 "rho[t_,x_,y_,z_] := (4 Pi t)^(-3/2) Exp[-(x^2+y^2+z^2)/(4 t)]; rho[1, 0, 0, 0]",
 "Animate[Plot[Sin[a x], {x, 0, 6}], {a, 1, 3, 0.5}]",
 "Factor[x^4 - 1]",
 "Mean[{1,2,3,4}]",
 "Sqrt[2] + Sqrt[8]",
]
p = subprocess.Popen([sys.executable, K], stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.PIPE)
print(p.stdout.readline())
for t in tests:
    p.stdin.write(b"RUN:" + base64.b64encode(t.encode()) + b"\n"); p.stdin.flush()
    out = []
    while True:
        l = p.stdout.readline().decode('utf8', 'replace').strip()
        if l == "<<PXEND>>" or not l and p.poll() is not None: break
        if l.startswith("<<PX:"):
            k, b = l[5:-2].split(":", 1)
            out.append(k + "=" + (base64.b64decode(b).decode('utf8', 'replace')[:70] if k not in ('png', 'x3d', 'manip') else "(%d bytes)" % len(b)))
        else: out.append(l[:120])
    print(t[:50].ljust(52), " | ".join(out))
p.stdin.write(b"QUIT\n"); p.stdin.flush()
print(p.stderr.read().decode('utf8','replace')[:1500])

