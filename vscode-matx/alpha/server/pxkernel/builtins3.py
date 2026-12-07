# -*- coding: utf-8 -*-
"""組み込み関数の追加分 (その 2): 逆三角・双曲線、集合、関数合成、Reap/Sow、特殊関数など。"""
import math
import sympy as sp
import numpy as np
import mpmath
from core import *
import core
from builtins_wl import *
import builtins_wl as B
import builtins2 as B2


def _f(name, fn):
    FUNCS[name] = fn
    LISTABLE.add(name)


_f('ArcCot', lambda x: sp.acot(x))
_f('ArcCsc', lambda x: sp.acsc(x))
_f('ArcSec', lambda x: sp.asec(x))
_f('Coth', lambda x: sp.coth(x))
_f('Csch', lambda x: sp.csch(x))
_f('Sech', lambda x: sp.sech(x))
_f('CubeRoot', lambda x: sp.real_root(x, 3))
_f('Erfi', lambda x: sp.erfi(x))
_f('LogGamma', lambda x: sp.loggamma(x))
_f('PolyGamma', lambda n, x=None: sp.polygamma(0, n) if x is None else sp.polygamma(n, x))
_f('DirichletEta', lambda s: sp.dirichlet_eta(s))
_f('FresnelS', lambda x: sp.fresnels(x))
_f('FresnelC', lambda x: sp.fresnelc(x))
_f('AiryAi', lambda x: sp.airyai(x))
_f('AiryBi', lambda x: sp.airybi(x))
_f('ExpIntegralE', lambda n, x: sp.expint(n, x))
_f('InverseErf', lambda x: sp.erfinv(x))
_f('Haversine', lambda x: sp.sin(x / 2) ** 2)
_f('Gudermannian', lambda x: 2 * sp.atan(sp.tanh(x / 2)))
_f('Truncate', lambda x: sp.Integer(int(float(sp.N(x)))))
_f('IntegerPart', lambda x: sp.Integer(int(float(sp.N(x)))))
_f('FractionalPart', lambda x: sp.sympify(x) - sp.Integer(int(float(sp.N(x)))))
_f('Subfactorial', lambda n: sp.subfactorial(n))
_f('Surd', lambda x, n: sp.real_root(x, int(n)))
_f('ComplexExpand', lambda x: sp.expand_complex(x))
_f('PowerExpand', lambda x: sp.powdenest(sp.expand_power_base(x, force=True), force=True))
_f('TrigToExp', lambda x: x.rewrite(sp.exp))
_f('ExpToTrig', lambda x: x.rewrite(sp.cos))
FUNCS['Hypergeometric2F1'] = lambda a, b, c, z: sp.hyper([a, b], [c], z)
FUNCS['Hypergeometric1F1'] = lambda a, b, z: sp.hyper([a], [b], z)
FUNCS['HypergeometricPFQ'] = lambda a, b, z: sp.hyper(a, b, z)
FUNCS['JacobiP'] = lambda n, a, b, x: sp.jacobi(n, a, b, x)
FUNCS['GegenbauerC'] = lambda n, l, x: sp.gegenbauer(n, l, x)
FUNCS['JacobiSymbol'] = lambda n, m: sp.Integer(sp.jacobi_symbol(int(n), int(m)))
FUNCS['StruveH'] = lambda n, x: sp.Float(str(mpmath.struveh(float(sp.N(n)), float(sp.N(x)))))
FUNCS['DirectedInfinity'] = lambda d=1: sp.oo if float(sp.N(d)) > 0 else -sp.oo
FUNCS['Rational'] = lambda a, b: sp.Rational(a, b)
FUNCS['List'] = lambda *a: list(a)


# ---- 述語
FUNCS['NumberQ'] = lambda x: isinstance(x, (int, float)) or (isinstance(x, sp.Basic) and x.is_number and x.is_real is not False or isinstance(x, sp.Basic) and x.is_number)
FUNCS['AtomQ'] = lambda x: not isinstance(x, list) and not (isinstance(x, sp.Basic) and x.args)
FUNCS['ListQ'] = lambda x: isinstance(x, list)
FUNCS['VectorQ'] = lambda x: isinstance(x, list) and not any(isinstance(i, list) for i in x)
FUNCS['MatrixQ'] = lambda x: isinstance(x, list) and bool(x) and all(isinstance(r, list) for r in x)
FUNCS['Negative'] = lambda x: bool(sp.sympify(x) < 0)
FUNCS['NonNegative'] = lambda x: bool(sp.sympify(x) >= 0)
FUNCS['Between'] = lambda x, r: bool(r[0] <= x <= r[1])
FUNCS['PossibleZeroQ'] = lambda x: sp.simplify(x) == 0


# ---- 集合
@func('Intersection')
def f_intersection(*ls):
    keys = [set(wl(v) for v in l) for l in ls]
    common = set.intersection(*keys)
    seen, out = set(), []
    for v in ls[0]:
        k = wl(v)
        if k in common and k not in seen:
            seen.add(k)
            out.append(v)
    return B2.f_sort(out)


@func('Complement')
def f_complement(a, *ls):
    ex = set(wl(v) for l in ls for v in l)
    return B2.f_sort([v for v in B2.f_dd(a) if wl(v) not in ex])


@func('Pick')
def f_pick(l, sel):
    return [v for v, s in zip(l, sel) if s is True or s is sp.true]


@func('ReverseSort')
def f_revsort(l):
    return list(reversed(B2.f_sort(l)))


@func('Ratios')
def f_ratios(l):
    return [l[i + 1] / l[i] for i in range(len(l) - 1)]


@func('Key')
def f_key(k):
    return k


@func('Inner')
def f_inner(f, a, b, g=None):
    g = g if g is not None else S('Plus')
    return callf(g, [callf(f, [x, y]) for x, y in zip(a, b)])


@func('KroneckerProduct')
def f_kron_(a, b):
    return sp.kronecker_product(sp.Matrix(a), sp.Matrix(b)).tolist()


@func('MatrixExp')
def f_matexp(m):
    return sp.simplify(sp.Matrix(m).exp()).tolist()


@func('ArrayReshape')
def f_reshape(l, dims):
    flat = B.flatten_all(l)
    dims = [int(d) for d in dims]
    if len(dims) == 1:
        return flat[:dims[0]]
    n = dims[1]
    return [flat[i * n:(i + 1) * n] for i in range(dims[0])]


# ---- 関数を扱う
@func('Composition')
def f_composition(*fs):
    def run(*a):
        r = callf(fs[-1], list(a))
        for f in reversed(fs[:-1]):
            r = callf(f, [r])
        return r
    return PyFunc(None, ('pycall', run), GLOBAL)


_prev_ev = core.ev


def ev_c(n, env):
    if n[0] == 'pycall':
        return n[1](*env.slot_env())
    return _prev_ev(n, env)


core.ev = ev_c
B.ev = ev_c
B2.ev = ev_c
ev = ev_c


@func('Through')
def f_through(fs, *a):
    return [callf(f, list(a)) for f in (fs if isinstance(fs, list) else [fs])]


@func('MapThread')
def f_mapthread(f, lists, *a):
    return [callf(f, list(t)) for t in zip(*lists)]


@func('MapIndexed')
def f_mapindexed(f, l):
    return [callf(f, [x, [sp.Integer(i + 1)]]) for i, x in enumerate(l)]


@func('Scan')
def f_scan(f, l):
    for x in l:
        callf(f, [x])
    return None


@func('NestWhile')
def f_nestwhile(f, x, test, *a):
    for _ in range(100000):
        if not truthy(callf(test, [x])):
            break
        x = callf(f, [x])
    return x


@func('FixedPoint')
def f_fixedpoint(f, x, n=1000):
    for _ in range(int(n)):
        y = callf(f, [x])
        if wl(y) == wl(x):
            return y
        x = y
    return x


@func('DigitCount')
def f_digitcount(n, b=10, d=None):
    digs = B2.f_intdigits(n, b)
    if d is None:
        return [sp.Integer(sum(1 for x in digs if int(x) == k)) for k in list(range(1, int(b))) + [0]]
    return sp.Integer(sum(1 for x in digs if int(x) == int(d)))


@func('Part')
def f_part(v, *idx):
    for i in idx:
        v = part(v, i)
    return v


@held('AppendTo', 'PrependTo')
def h_appendto(args, env):
    cur = ev(args[0], env)
    new = ev(args[1], env)
    r = cur + [new]
    env.set(args[0][1], r)
    return r


_REAP = []


@held('Reap')
def h_reap(args, env):
    _REAP.append([])
    try:
        r = ev(args[0], env)
    finally:
        items = _REAP.pop()
    return [r, [items] if items else []]


@func('Sow')
def f_sow(x, *tag):
    if _REAP:
        _REAP[-1].append(x)
    return x


@held('Inactive')
def h_inactive(args, env):
    return None


@held('Dt')
def h_dt(args, env):
    f = ev(args[0], env)
    v = ev(args[1], env)
    return sp.diff(f, v)
