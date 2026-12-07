# -*- coding: utf-8 -*-
"""Wolfram 言語の組み込み関数の追加分: 文字列・リスト・線形代数・統計・数論・特殊関数・変換・連想配列・Dynamic など。"""
import math, itertools, re, random
import sympy as sp
import numpy as np
from core import *
import core
from builtins_wl import *
import builtins_wl as B


def isnum(x):
    return isinstance(x, (int, float)) or (isinstance(x, sp.Basic) and x.is_number)


def fl(x):
    return float(sp.N(x))


# ------------------------------------------------------------ パターン (型だけの簡易版)
def pat_match(p, v):
    """p: ('blank', 名前, 頭) か 値。頭は Integer / Real / String / List / Symbol など"""
    if isinstance(p, Blank):
        return True
    if isinstance(p, PatHead):
        h = p.head
        if h == 'Integer':
            return isinstance(v, (int, sp.Integer))
        if h == 'Real':
            return isinstance(v, (float, sp.Float))
        if h == 'Rational':
            return isinstance(v, sp.Rational) and not isinstance(v, sp.Integer)
        if h == 'String':
            return isinstance(v, str)
        if h == 'List':
            return isinstance(v, list)
        if h == 'Symbol':
            return isinstance(v, sp.Symbol)
        if h == 'Complex':
            return isinstance(v, sp.Basic) and v.has(sp.I)
        return False
    if isinstance(v, (list, str)) or isinstance(p, (list, str)):
        return v == p
    try:
        return bool(sp.simplify(sp.sympify(v) - sp.sympify(p)) == 0)
    except Exception:
        return wl(v) == wl(p)


class PatHead:
    def __init__(self, head):
        self.head = head


_old_ev_b = core.ev


def ev_b(n, env):
    if n[0] == 'blank':
        return PatHead(n[2]) if n[2] else Blank()
    if n[0] == 'assoc':
        d = {}
        for it in n[1]:
            if it[0] == 'call' and it[1] == ('sym', 'Rule'):
                d[hkey(ev_b(it[2][0], env))] = ev_b(it[2][1], env)
        return Assoc(d)
    return _old_ev_b(n, env)


class Assoc(dict):
    pass


def hkey(k):
    if isinstance(k, list):
        return tuple(hkey(i) for i in k)
    return k


core.ev = ev_b
B.ev = ev_b
ev = ev_b


@func('Cases')
def f_cases(l, p, *a):
    return [x for x in l if pat_match(p, x)]


@func('DeleteCases')
def f_deletecases(l, p, *a):
    return [x for x in l if not pat_match(p, x)]


@func('MatchQ')
def f_matchq(x, p):
    return pat_match(p, x)


@func('FreeQ')
def f_freeq(e, x):
    return not (isinstance(e, sp.Basic) and e.has(x))


@func('Head')
def f_head(x):
    if isinstance(x, list):
        return S('List')
    if isinstance(x, str):
        return S('String')
    if isinstance(x, sp.Integer):
        return S('Integer')
    if isinstance(x, sp.Rational):
        return S('Rational')
    if isinstance(x, sp.Float):
        return S('Real')
    if isinstance(x, sp.Symbol):
        return S('Symbol')
    if isinstance(x, sp.Add):
        return S('Plus')
    if isinstance(x, sp.Mul):
        return S('Times')
    if isinstance(x, sp.Pow):
        return S('Power')
    return S(type(x).__name__)


# ------------------------------------------------------------ 連想配列
@func('Association')
def f_assoc(*rules):
    return Assoc({hkey(r.l): r.r for r in flatten_all(list(rules))})


@func('Keys')
def f_keys(a):
    return list(a.keys()) if isinstance(a, dict) else [r.l for r in a]


@func('Values')
def f_values(a):
    return list(a.values()) if isinstance(a, dict) else [r.r for r in a]


@func('Lookup')
def f_lookup(a, k, default=None):
    return a.get(hkey(k), default)


@func('KeyExistsQ')
def f_keyexists(a, k):
    return hkey(k) in a


@func('AssociationQ')
def f_assocq(a):
    return isinstance(a, dict)


# ------------------------------------------------------------ 文字列
@func('StringReplace')
def f_strrep(s, rules):
    for r in lst(rules):
        s = s.replace(r.l, r.r)
    return s


@func('StringSplit')
def f_strsplit(s, sep=None):
    return s.split(sep) if sep else s.split()


@func('StringTake')
def f_strtake(s, n):
    if isinstance(n, list):
        return s[int(n[0]) - 1:int(n[1])]
    n = int(n)
    return s[:n] if n >= 0 else s[n:]


@func('StringDrop')
def f_strdrop(s, n):
    n = int(n)
    return s[n:] if n >= 0 else s[:n]


@func('ToUpperCase')
def f_upper(s):
    return s.upper()


@func('ToLowerCase')
def f_lower(s):
    return s.lower()


@func('Characters')
def f_chars(s):
    return list(s)


@func('StringReverse')
def f_strrev(s):
    return s[::-1]


@func('StringContainsQ')
def f_strcont(s, t):
    return t in s


@func('StringStartsQ')
def f_strstarts(s, t):
    return s.startswith(t)


@func('StringEndsQ')
def f_strends(s, t):
    return s.endswith(t)


@func('StringPosition')
def f_strpos(s, t):
    return [[sp.Integer(m.start() + 1), sp.Integer(m.end())] for m in re.finditer(re.escape(t), s)]


@func('StringRepeat')
def f_strrepeat(s, n):
    return s * int(n)


@func('FromCharacterCode')
def f_fromcc(c):
    return ''.join(chr(int(i)) for i in lst(c))


@func('ToCharacterCode')
def f_tocc(s):
    return [sp.Integer(ord(c)) for c in s]


@func('NumberForm', 'ScientificForm', 'EngineeringForm', 'AccountingForm', 'Defer', 'HoldForm', 'Print_')
def f_numberform(x, *a):
    return x


@func('SetPrecision', 'SetAccuracy')
def f_setprec(x, p):
    return sp.N(x, int(p)) if p != sp.oo else x


@func('Chop')
def f_chop(x, tol=1e-10):
    if isinstance(x, list):
        return [f_chop(i, tol) for i in x]
    try:
        return sp.Integer(0) if abs(complex(sp.N(x))) < float(tol) else x
    except Exception:
        return x


@func('Rationalize')
def f_rationalize(x, tol=None):
    if isinstance(x, list):
        return [f_rationalize(i, tol) for i in x]
    return sp.nsimplify(x, rational=True, tolerance=float(tol) if tol is not None else 1e-9)


@func('ToExpression_')
def f_unused(x):
    return x


# ------------------------------------------------------------ リスト・配列
@func('Array')
def f_array(f, n, *a):
    if isinstance(n, list):
        return [[callf(f, [sp.Integer(i), sp.Integer(j)]) for j in range(1, int(n[1]) + 1)] for i in range(1, int(n[0]) + 1)]
    return [callf(f, [sp.Integer(i)]) for i in range(1, int(n) + 1)]


@func('ConstantArray')
def f_constarray(x, n):
    if isinstance(n, list):
        return [[x for _ in range(int(n[1]))] for _ in range(int(n[0]))]
    return [x for _ in range(int(n))]


@func('Dimensions')
def f_dimensions(l):
    d = []
    while isinstance(l, list):
        d.append(sp.Integer(len(l)))
        l = l[0] if l else None
    return d


@func('SortBy')
def f_sortby(l, f):
    return sorted(l, key=lambda v: fl(callf(f, [v])) if isnum(callf(f, [v])) else wl(callf(f, [v])))


@func('Ordering')
def f_ordering(l, n=None):
    idx = sorted(range(len(l)), key=lambda i: fl(l[i]))
    r = [sp.Integer(i + 1) for i in idx]
    return r if n is None else r[:int(n)]


@func('MinMax')
def f_minmax(l):
    return [f_min(l), f_max(l)]


@func('Cumulative', 'FoldList_')
def f_cumul(l):
    return f_accum(l)


@func('FoldList')
def f_foldlist(f, x, l):
    out = [x]
    for v in l:
        x = callf(f, [x, v])
        out.append(x)
    return out


@func('MovingAverage')
def f_movavg(l, n):
    n = int(n)
    return [sum(l[i:i + n]) / n for i in range(len(l) - n + 1)]


@func('Rescale')
def f_rescale(l, *a):
    lo, hi = min(fl(v) for v in l), max(fl(v) for v in l)
    return [sp.Float((fl(v) - lo) / (hi - lo)) for v in l]


@func('Outer')
def f_outer(f, a, b):
    return [[callf(f, [x, y]) for y in b] for x in a]


@func('Tuples')
def f_tuples(l, n=None):
    if n is None:
        return [list(t) for t in itertools.product(*l)]
    return [list(t) for t in itertools.product(l, repeat=int(n))]


@func('Permutations')
def f_perms(l):
    return [list(t) for t in itertools.permutations(l)]


@func('Subsets')
def f_subsets(l, n=None):
    out = []
    for k in range(len(l) + 1):
        if n is not None and ((isinstance(n, list) and k != int(n[0])) or (not isinstance(n, list) and k > int(n))):
            continue
        out += [list(t) for t in itertools.combinations(l, k)]
    return out


@func('Riffle')
def f_riffleL(l, x):
    out = []
    for i, v in enumerate(l):
        out.append(v)
        if i < len(l) - 1:
            out.append(x)
    return out


@func('Insert')
def f_insert(l, x, i):
    i = int(i)
    return l[:i - 1] + [x] + l[i - 1:] if i > 0 else l + [x]


@func('Delete')
def f_delete(l, i):
    i = int(i)
    return l[:i - 1] + l[i:]


@func('ReplacePart')
def f_replacepart(l, r):
    l = list(l)
    l[int(r.l if not isinstance(r.l, list) else r.l[0]) - 1] = r.r
    return l


@func('RotateLeft')
def f_rotl(l, n=1):
    n = int(n) % len(l)
    return l[n:] + l[:n]


@func('RotateRight')
def f_rotr(l, n=1):
    n = int(n) % len(l)
    return l[-n:] + l[:-n] if n else l


@func('Last_')
def f_unused2(x):
    return x


@func('Boole')
def f_boole(x):
    return sp.Integer(1 if truthy(x) else 0)


@func('GroupBy')
def f_groupby(l, f):
    d = Assoc()
    for v in l:
        d.setdefault(hkey(callf(f, [v])), []).append(v)
    return d


@func('Counts')
def f_counts(l):
    d = Assoc()
    for v in l:
        k = hkey(v)
        d[k] = d.get(k, 0) + 1
    return Assoc({k: sp.Integer(v) for k, v in d.items()})


@func('Total_')
def f_unused3(x):
    return x


@func('Quantile')
def f_quantile(l, q):
    s = sorted(fl(v) for v in l)
    k = max(0, min(len(s) - 1, int(math.ceil(fl(q) * len(s))) - 1))
    return sp.Float(s[k])


@func('Correlation')
def f_corr(a, b):
    return sp.Float(np.corrcoef([fl(x) for x in a], [fl(x) for x in b])[0, 1])


@func('Covariance')
def f_cov(a, b):
    return sp.Float(np.cov([fl(x) for x in a], [fl(x) for x in b])[0, 1])


@func('Skewness')
def f_skew(l):
    x = np.array([fl(v) for v in l])
    m = x.mean()
    return sp.Float(((x - m) ** 3).mean() / ((x - m) ** 2).mean() ** 1.5)


@func('RootMeanSquare')
def f_rms(l):
    return sp.sqrt(sum(v ** 2 for v in l) / len(l))


@func('GeometricMean')
def f_gmean(l):
    return sp.Mul(*l) ** sp.Rational(1, len(l))


@func('HarmonicMean')
def f_hmean(l):
    return len(l) / sum(1 / sp.sympify(v) for v in l)


@func('StandardDeviation')
def f_std2(l):
    return B.f_std(l)


@func('Chop_')
def f_unused4(x):
    return x


# ------------------------------------------------------------ 最小二乗・当てはめ
class FitModel:
    def __init__(self, expr, var, params, extra):
        self.expr, self.var, self.params, self.extra = expr, var, params, extra


@func('LinearModelFit')
def f_lmf(data, basis, x):
    pts = [(fl(d[0]), fl(d[1])) for d in data] if isinstance(data[0], list) else [(i + 1.0, fl(d)) for i, d in enumerate(data)]
    basis = lst(basis)
    A = np.array([[fl(b.subs(x, p[0])) for b in basis] for p in pts])
    y = np.array([p[1] for p in pts])
    c, *_ = np.linalg.lstsq(A, y, rcond=None)
    return sum(sp.Float(ci) * b for ci, b in zip(c, basis))


@func('NonlinearModelFit')
def f_nlmf(data, model, params, x):
    from scipy.optimize import curve_fit
    pts = np.array([[fl(d[0]), fl(d[1])] for d in data])
    ps = [p[0] if isinstance(p, list) else p for p in lst(params)]
    p0 = [fl(p[1]) if isinstance(p, list) else 1.0 for p in lst(params)]
    fn = sp.lambdify([x] + ps, model, 'numpy')
    popt, _ = curve_fit(lambda xx, *a: fn(xx, *a), pts[:, 0], pts[:, 1], p0=p0, maxfev=20000)
    return model.subs({p: sp.Float(v) for p, v in zip(ps, popt)})


@func('FindFit')
def f_findfit(data, model, params, x):
    r = f_nlmf(data, model, params, x)
    ps = [p[0] if isinstance(p, list) else p for p in lst(params)]
    from scipy.optimize import curve_fit
    pts = np.array([[fl(d[0]), fl(d[1])] for d in data])
    p0 = [fl(p[1]) if isinstance(p, list) else 1.0 for p in lst(params)]
    fn = sp.lambdify([x] + ps, model, 'numpy')
    popt, _ = curve_fit(lambda xx, *a: fn(xx, *a), pts[:, 0], pts[:, 1], p0=p0, maxfev=20000)
    return [Rule(p, sp.Float(v)) for p, v in zip(ps, popt)]


@func('Minimize', 'NMinimize', 'FindMinimum')
def f_minimize(f, *vars_):
    from scipy.optimize import minimize
    vs = []
    x0 = []
    for v in vars_:
        if isinstance(v, list):
            vs.append(v[0])
            x0.append(fl(v[1]) if len(v) > 1 else 0.0)
        else:
            vs.append(v)
            x0.append(0.0)
    fn = sp.lambdify(vs, f, 'numpy')
    r = minimize(lambda a: float(fn(*a)), x0)
    return [sp.Float(r.fun), [Rule(v, sp.Float(a)) for v, a in zip(vs, r.x)]]


@func('Maximize', 'NMaximize', 'FindMaximum')
def f_maximize(f, *vars_):
    r = f_minimize(-f, *vars_)
    return [-r[0], r[1]]


# ------------------------------------------------------------ 線形代数
@func('LinearSolve')
def f_linsolve(A, b):
    M = sp.Matrix(A)
    x = M.LUsolve(sp.Matrix(b))
    return list(x)


@func('NullSpace')
def f_nullspace(A):
    return [list(v) for v in sp.Matrix(A).nullspace()]


@func('RowReduce')
def f_rowreduce(A):
    return sp.Matrix(A).rref()[0].tolist()


@func('MatrixRank')
def f_rank(A):
    return sp.Integer(sp.Matrix(A).rank())


@func('Eigenvectors')
def f_eigvecs(A):
    out = []
    for val, mult, vs in sp.Matrix(A).eigenvects():
        out += [list(v) for v in vs]
    return out


@func('CharacteristicPolynomial')
def f_charpoly(A, x):
    return sp.Matrix(A).charpoly(x).as_expr()


@func('SingularValueDecomposition')
def f_svd(A):
    U, s, Vt = np.linalg.svd(np.array([[fl(v) for v in r] for r in A]))
    return [U.tolist(), np.diag(s).tolist(), Vt.T.tolist()]


@func('QRDecomposition')
def f_qr(A):
    Q, R = np.linalg.qr(np.array([[fl(v) for v in r] for r in A]))
    return [Q.T.tolist(), R.tolist()]


@func('Orthogonalize')
def f_orth(vs):
    return [list(v) for v in sp.GramSchmidt([sp.Matrix(v) for v in vs], True)]


@func('Normalize')
def f_normalize(v):
    n = sp.sqrt(sum(sp.Abs(x) ** 2 for x in v))
    return [x / n for x in v]


@func('Outer_')
def f_unused5(x):
    return x


@func('Total_2')
def f_unused6(x):
    return x


@func('VectorAngle')
def f_vangle(a, b):
    A, Bv = sp.Matrix(a), sp.Matrix(b)
    return sp.acos(A.dot(Bv) / (A.norm() * Bv.norm()))


@func('Projection')
def f_proj(a, b):
    A, Bv = sp.Matrix(a), sp.Matrix(b)
    return list(A.dot(Bv) / Bv.dot(Bv) * Bv)


@func('Curl')
def f_curl(F, vs):
    x, y, z = vs
    return [sp.diff(F[2], y) - sp.diff(F[1], z), sp.diff(F[0], z) - sp.diff(F[2], x), sp.diff(F[1], x) - sp.diff(F[0], y)]


@func('Div')
def f_div_(F, vs):
    return sum(sp.diff(f, v) for f, v in zip(F, vs))


@func('Grad')
def f_grad(f, vs):
    return [sp.diff(f, v) for v in vs]


@func('Laplacian')
def f_laplacian(f, vs):
    return sum(sp.diff(f, v, 2) for v in vs)


# ------------------------------------------------------------ 数論
@func('PrimePi')
def f_primepi(n):
    return sp.Integer(sp.primepi(n))


@func('NextPrime')
def f_nextprime(n):
    return sp.nextprime(n)


@func('EulerPhi')
def f_eulerphi(n):
    return sp.totient(n)


@func('Divisors')
def f_divisors(n):
    return sp.divisors(int(n))


@func('DivisorSigma')
def f_divsigma(k, n):
    return sp.divisor_sigma(int(n), int(k))


@func('IntegerDigits')
def f_intdigits(n, b=10):
    n = abs(int(n))
    b = int(b)
    d = []
    while n:
        d.append(sp.Integer(n % b))
        n //= b
    return list(reversed(d)) or [sp.Integer(0)]


@func('FromDigits')
def f_fromdigits(d, b=10):
    r = 0
    for x in d:
        r = r * int(b) + int(x)
    return sp.Integer(r)


@func('PowerMod')
def f_powermod(a, b, m):
    return sp.Integer(pow(int(a), int(b), int(m)))


@func('ChineseRemainder')
def f_crt(r, m):
    from sympy.ntheory.modular import crt
    return sp.Integer(crt([int(x) for x in m], [int(x) for x in r])[0])


@func('Fibonacci')
def f_fib(n):
    return sp.fibonacci(n)


@func('Log2')
def f_log2(x):
    return sp.log(x, 2)


@func('Log10')
def f_log10(x):
    return sp.log(x, 10)


@func('Beta')
def f_beta(a, b):
    return sp.beta(a, b)


@func('Multinomial')
def f_multinomial(*a):
    return sp.factorial(sum(a)) / sp.Mul(*[sp.factorial(x) for x in a])


@func('LegendreP')
def f_legendre(n, x):
    return sp.legendre(n, x)


@func('HermiteH')
def f_hermite(n, x):
    return sp.hermite(n, x)


@func('LaguerreL')
def f_laguerre(n, x):
    return sp.laguerre(n, x)


@func('ChebyshevT')
def f_cheb(n, x):
    return sp.chebyshevt(n, x)


@func('BesselJ')
def f_besselj(n, x):
    return sp.besselj(n, x)


@func('BesselY')
def f_bessely(n, x):
    return sp.bessely(n, x)


@func('BesselI')
def f_besseli(n, x):
    return sp.besseli(n, x)


@func('BesselK')
def f_besselk(n, x):
    return sp.besselk(n, x)


@func('SphericalHarmonicY')
def f_ylm(l, m, th, ph):
    return sp.Ynm(l, m, th, ph).expand(func=True)


@func('EllipticK')
def f_ellk(m):
    return sp.elliptic_k(m)


@func('EllipticE')
def f_elle(m):
    return sp.elliptic_e(m)


@func('LambertW', 'ProductLog')
def f_lambertw(x):
    return sp.LambertW(x)


@func('HeavisideTheta')
def f_heaviside(x):
    return sp.Heaviside(x)


@func('DiracDelta')
def f_dirac(x):
    return sp.DiracDelta(x)


@func('KroneckerDelta')
def f_kron(a, b):
    return sp.KroneckerDelta(a, b)


@func('UnitStep')
def f_unitstep(x):
    return sp.Heaviside(x, 1)


@func('Sinc')
def f_sinc(x):
    return sp.sinc(x)


@func('Clip')
def f_clip(x, rng=None):
    lo, hi = (-1, 1) if rng is None else rng[:2]
    return sp.Min(sp.Max(x, lo), hi)


@func('Piecewise')
def f_piecewise(cases, default=0):
    return sp.Piecewise(*[(v, c) for v, c in cases], (default, True))


@func('Min_')
def f_unused7(x):
    return x


# ------------------------------------------------------------ 積分変換
@func('LaplaceTransform')
def f_laplace(f, t, s):
    return sp.laplace_transform(f, t, s, noconds=True)


@func('InverseLaplaceTransform')
def f_ilaplace(F, s, t):
    return sp.inverse_laplace_transform(F, s, t)


@func('FourierTransform')
def f_fourier(f, t, w, *a):
    return sp.fourier_transform(f, t, -w / (2 * sp.pi)) / sp.sqrt(2 * sp.pi) * sp.sqrt(2 * sp.pi) / sp.sqrt(2 * sp.pi)


@func('Fourier')
def f_fft(l):
    x = np.fft.fft([complex(sp.N(v)) for v in l]) / math.sqrt(len(l))
    return [sp.sympify(complex(v)) for v in x]


@func('Residue')
def f_residue(f, spec):
    x, a = spec
    return sp.residue(f, x, a)


@func('Convolve')
def f_convolve(a, b, *r):
    return [sp.Float(v) for v in np.convolve([fl(x) for x in a], [fl(x) for x in b])]


@func('ListConvolve')
def f_listconv(k, l, *r):
    return [sp.Float(v) for v in np.convolve([fl(x) for x in l], [fl(x) for x in k], mode='valid')]


@func('Interpolation')
def f_interpolation(data, *a):
    pts = sorted([(fl(d[0]), fl(d[1])) for d in data])
    xs = np.array([p[0] for p in pts])
    ys = np.array([p[1] for p in pts])
    it = Interp('interp%d' % len(INTERPS), lambda t: float(np.interp(t, xs, ys)), (xs[0], xs[-1]))
    return it


@func('Eliminate')
def f_eliminate(eqs, vs):
    eqs = lst(eqs)
    vs = lst(vs)
    sol = sp.solve(eqs, vs, dict=True)
    return sp.simplify(eqs[0]) if not sol else sp.And(*[sp.Eq(a.lhs.subs(sol[0]), a.rhs.subs(sol[0])) for a in eqs])


@func('Assuming', 'Refine')
def f_assuming(*a):
    return a[-1]


@func('Simplify_')
def f_unused8(x):
    return x


@func('Exponent')
def f_exponent(p, x):
    return sp.Integer(sp.degree(p, x))


@func('PolynomialQ')
def f_polyq(p, x=None):
    try:
        sp.Poly(p, x) if x is not None else sp.Poly(p)
        return True
    except Exception:
        return False


@func('PolynomialQuotient')
def f_polyquo(a, b, x):
    return sp.quo(a, b, x)


@func('PolynomialRemainder')
def f_polyrem(a, b, x):
    return sp.rem(a, b, x)


@func('CoefficientList')
def f_coefflist(p, x):
    return list(reversed(sp.Poly(p, x).all_coeffs()))


@func('Roots', 'RootsOf')
def f_roots(eq, x):
    return [sp.Eq(x, r) for r in sp.solve(eq, x)]


@func('NRoots')
def f_nroots(p, x):
    return [sp.Eq(x, r) for r in sp.Poly(p, x).nroots()]


@func('Variables')
def f_variables(e):
    return sorted(e.free_symbols, key=lambda s: s.name)


@func('Hold_')
def f_unused9(x):
    return x


# ------------------------------------------------------------ Dynamic など (画面の外では、ただ評価する)
@held('Dynamic')
def h_dynamic(args, env):
    return ev(args[0], env)


@held('DynamicModule')
def h_dynmod(args, env):
    return HELD['Module'](args, env)


@held('Switch')
def h_switch(args, env):
    v = ev(args[0], env)
    for i in range(1, len(args) - 1, 2):
        p = ev(args[i], env)
        if pat_match(p, v) if isinstance(p, (Blank, PatHead)) else wl(p) == wl(v):
            return ev(args[i + 1], env)
    return None


@held('Return', 'Break', 'Continue')
def h_ret(args, env):
    return ev(args[0], env) if args else None


@held('TrueQ_')
def h_unused10(args, env):
    return None


@func('TrueQ')
def f_trueq(x):
    return x is True


@func('Panel', 'Framed', 'Pane', 'Column', 'Row', 'Grid', 'Spacer', 'Tooltip', 'Labeled', 'Magnify', 'Dataset')
def f_layout(x=None, *a):
    return x


@func('Slider', 'Checkbox', 'InputField', 'Setter', 'SetterBar', 'RadioButtonBar', 'PopupMenu', 'Button', 'Locator', 'ControlActive')
def f_control(*a):
    return a[0] if a else None


@func('Date', 'Now', 'AbsoluteTime', 'DateList', 'DateString')
def f_date(*a):
    import time
    return sp.Float(time.time())


@func('SeedRandom')
def f_seedrandom(s=None):
    random.seed(int(s) if s is not None else None)
    np.random.seed(int(s) if s is not None else None)
    return None


@func('RandomChoice')
def f_randchoice(l, n=None):
    if n is None:
        return random.choice(l)
    return [random.choice(l) for _ in range(int(n))]


@func('RandomSample')
def f_randsample(l, n=None):
    return random.sample(l, int(n) if n is not None else len(l))


@func('RandomVariate')
def f_randvariate(dist, n=1):
    name, args = dist
    if name == 'NormalDistribution':
        mu, sg = (fl(args[0]), fl(args[1])) if args else (0, 1)
        return [sp.Float(v) for v in np.random.normal(mu, sg, int(n))]
    if name == 'UniformDistribution':
        return [sp.Float(v) for v in np.random.uniform(0, 1, int(n))]
    raise WLError('RandomVariate: 未対応の分布')


@func('NormalDistribution')
def f_normaldist(*a):
    return ['NormalDistribution', list(a)]


@func('UniformDistribution')
def f_unifdist(*a):
    return ['UniformDistribution', list(a)]


@func('PDF')
def f_pdf(dist, x):
    mu, sg = (dist[1][0], dist[1][1]) if dist[1] else (0, 1)
    return sp.exp(-(x - mu) ** 2 / (2 * sg ** 2)) / (sg * sp.sqrt(2 * sp.pi))


@func('CDF')
def f_cdf(dist, x):
    mu, sg = (dist[1][0], dist[1][1]) if dist[1] else (0, 1)
    return (1 + sp.erf((x - mu) / (sg * sp.sqrt(2)))) / 2


@func('Unitize', 'Sign_')
def f_unitize(x):
    return sp.Integer(0) if x == 0 else sp.Integer(1)


@func('Sec_')
def f_unused11(x):
    return x


@func('Unevaluated', 'Evaluate_')
def f_unev(x):
    return x


@func('UnitConvert', 'Quantity')
def f_quantity(*a):
    return a[0]
