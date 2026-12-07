import subprocess, base64, sys, os
K = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "shared", "pxkernel", "kernel.py")
tests = [
 "as1 = <|\"x\" -> 1, \"y\" -> 2|>; as1[\"y\"]",
 "Keys[as1]",
 "Cases[{1, 2.5, \"s\", 3}, _Integer]",
 "StringReplace[\"hello\", \"l\" -> \"L\"]",
 "Dimensions[{{1,2,3},{4,5,6}}]",
 "LinearSolve[{{1,2},{3,4}}, {5,6}]",
 "Eigenvectors[{{2,0},{0,3}}]",
 "Mean[{1,2,3}] + Variance[{1,2,3,4}]",
 "FactorInteger[360]",
 "IntegerDigits[2024]",
 "LaplaceTransform[Sin[t], t, s]",
 "Minimize[(x-1)^2 + (y+2)^2, {x, 0}, {y, 0}]",
 "NonlinearModelFit[{{1,2.7},{2,7.4},{3,20.1},{4,54.6}}, a Exp[b x], {a, b}, x]",
 "Graphics[{Red, Disk[{0,0}, 1], Blue, Circle[{1,0}, 0.5], Text[\"hi\", {0, 0}]}]",
 "Show[Plot[Sin[x], {x, 0, 6}], ListPlot[{{1, 0.8}, {2, 0.9}}]]",
 "GraphicsRow[{Plot[Sin[x], {x, 0, 6}], Plot[Cos[x], {x, 0, 6}]}]",
 "LogLogPlot[x^2, {x, 1, 100}]",
 "ListLogPlot[{1, 10, 100, 1000}]",
 "Histogram[{1,2,2,3,3,3,4,4,5}, 5]",
 "BarChart[{3, 5, 2}]",
 "ParametricPlot3D[{Cos[t], Sin[t], t}, {t, 0, 6}]",
 "ParametricPlot3D[{Sin[u] Cos[v], Sin[u] Sin[v], Cos[u]}, {u, 0, Pi}, {v, 0, 2 Pi}]",
 "VectorPlot[{-y, x}, {x, -1, 1}, {y, -1, 1}]",
 "RegionPlot[x^2 + y^2 < 1, {x, -1.5, 1.5}, {y, -1.5, 1.5}]",
 "Plot[{Sin[x], Cos[x]}, {x, 0, 6}, PlotLegends -> {\"sin\", \"cos\"}, Filling -> Axis]",
 "Manipulate[Graphics[Disk[p, 0.2], PlotRange -> {{-2, 2}, {-2, 2}}], {{p, {0, 0}}, {-2, -2}, {2, 2}, Locator}]",
 "Manipulate[If[c, Plot[Sin[x], {x, 0, 6}], Plot[Cos[x], {x, 0, 6}]], {{c, True}, {True, False}}]",
 "Dynamic[1 + 1]",
 "f[x_Integer] := x^2; {f[3], f[2.5]}",
]
p = subprocess.Popen([sys.executable, K], stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.PIPE, env=dict(os.environ, PYTHONIOENCODING='utf-8'))
print(p.stdout.readline())
for t in tests:
    p.stdin.write(b"RUN:" + base64.b64encode(t.encode()) + b"\n"); p.stdin.flush()
    out = []
    while True:
        l = p.stdout.readline().decode('utf8', 'replace').strip()
        if l == "<<PXEND>>" or not l and p.poll() is not None: break
        if l.startswith("<<PX:"):
            k, b = l[5:-2].split(":", 1)
            out.append(k + "=" + (base64.b64decode(b).decode('utf8', 'replace')[:90] if k not in ('png', 'x3d', 'manip') else "(%d bytes)" % len(b)))
        else: out.append(l[:140])
    print(t[:46].ljust(48), " | ".join(out))
p.stdin.write(b"QUIT\n"); p.stdin.flush()
print(p.stderr.read().decode('utf8','replace')[:1500])

