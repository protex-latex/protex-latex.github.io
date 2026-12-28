import subprocess, base64, sys, os
K = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "shared", "pxkernel", "kernel.py")
tests = [
 "x^2 + y^2 /. x -> 3",
 "{1, 2, 3} /. 2 -> 20",
 "Sin[a] + Sin[b] /. Sin[u_] :> u",
 "f[3] + f[4] /. f[n_] :> n^2",
 "Cases[{1, 2.5, \"s\", 3, -4}, x_Integer /; x > 0]",
 "Cases[{1, 2, 3, 4}, x_ /; EvenQ[x]]",
 "Cases[{1, 2, 3}, n_ :> n^2]",
 "Select[{1, 2, 3, 4}, EvenQ]",
 "MatchQ[5, _Integer]",
 "MatchQ[{1, 2}, {_, _}]",
 "g[x_ /; x > 0] := Sqrt[x]; g[4]",
 "h[x_] /; x < 0 := -x; h[-3]",
 "k[0] = 1; k[n_] := n k[n - 1]; k[5]",
 "a^2 + b^2 /. {a -> 1, b -> 2}",
 "x^3 + 2 x /. x^n_ :> n",
 "Count[{1, 2, 3, 2, 2}, 2]",
 "FreeQ[x + y, z]",
 "m[x_?NumericQ] := x + 1; {m[2], m[q]}",
 "Position[{5, 6, 7, 6}, 6]",
 "{a, b} /. {a -> 1}",
 "1 + 2 x + x^2 //. x -> 1",
 "DeleteCases[{1, 2, 3, 2}, 2]",
 "Switch[3, 1, \"a\", 3, \"c\", _, \"z\"]",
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

