# -*- coding: utf-8 -*-
"""Wolfram 言語の組み込み関数 (代数・微積・リスト・文字列・ファイル)。"""
import os, math, time, itertools, functools, glob
import sympy as sp
import numpy as np
import mpmath
from core import *
import core


def S(name):
    return sp.Symbol(name)


def lst(v):
    return v if isinstance(v, list) else [v]


def truthy(v):
    if v is True or v is sp.true:
        return True
    if v is False or v is sp.false or v is None:
        return False
    try:
        return bool(v)
    except Exception:
        return False


def bind(env, **kw):
    e = Env(env)
    e.d.update(kw)
    return e


# ================================================================ 基本演算
def around_op(op, a, b):
    ea = a.e if isinstance(a, Around) else 0
    eb = b.e if isinstance(b, Around) else 0
    va = a.v if isinstance(a, Around) else a
    vb = b.v if isinstance(b, Around) else b
    if op == '+':
        return Around(va + vb, sp.sqrt(ea ** 2 + eb ** 2))
    if op == '*':
        v = va * vb
        return Around(v, sp.sqrt((vb * ea) ** 2 + (va * eb) ** 2))
    if op == '^':
        v = va ** vb
        return Around(v, abs(vb * va ** (vb - 1)) * ea)


@func('Plus')
def f_plus(*a):
    if len(a) and any(isinstance(x, Around) for x in a):
        r = a[0]
        for x in a[1:]:
            r = around_op('+', r, x) if isinstance(r, Around) or isinstance(x, Around) else r + x
        return r
    if any(isinstance(x, list) for x in a):
        return thread(f_plus, list(a))
    if any(isinstance(x, str) for x in a):
        raise WLError('Plus: 文字列は足せません')
    return sp.Add(*[sp.sympify(x) for x in a])


@func('Times')
def f_times(*a):
    if any(isinstance(x, Around) for x in a):
        r = a[0]
        for x in a[1:]:
            r = around_op('*', r, x) if isinstance(r, Around) or isinstance(x, Around) else r * x
        return r
    if any(isinstance(x, list) for x in a):
        return thread(f_times, list(a))
    return sp.Mul(*[sp.sympify(x) for x in a])


@func('Power')
def f_power(a, b):
    if isinstance(a, Around):
        return around_op('^', a, b)
    if isinstance(a, list) or isinstance(b, list):
        return thread(f_power, [a, b])
    if isinstance(a, sp.MatrixBase):
        return a ** int(b)
    return sp.Pow(sp.sympify(a), sp.sympify(b))


@func('Subtract')
def f_sub(a, b):
    return f_plus(a, f_times(-1, b))


@func('Divide')
def f_div(a, b):
    return f_times(a, f_power(b, -1))


@func('Minus')
def f_minus(a):
    return f_times(-1, a)


@func('Sqrt', listable=True)
def f_sqrt(a):
    return sp.sqrt(a) if not isinstance(a, Around) else around_op('^', a, sp.Rational(1, 2))


@func('Dot')
def f_dot(a, b):
    A = sp.Matrix(a) if isinstance(a, list) else a
    B = sp.Matrix(b) if isinstance(b, list) else b
    r = A * B
    if isinstance(r, sp.MatrixBase) and (isinstance(b, list) and not (b and isinstance(b[0], list))):
        return r.T.tolist()[0] if r.shape[1] == 1 else r.tolist()
    return r.tolist() if isinstance(r, sp.MatrixBase) else r


def mathfun(name, f):
    @func(name, listable=True)
    def g(x, f=f):
        if isinstance(x, Around):
            v = f(x.v)
            d = sp.Symbol('t')
            return Around(v, abs(sp.diff(f(d), d).subs(d, x.v)) * x.e)
        return f(sp.sympify(x))
    return g


for _n, _f in [('Sin', sp.sin), ('Cos', sp.cos), ('Tan', sp.tan), ('Cot', sp.cot), ('Sec', sp.sec), ('Csc', sp.csc),
               ('ArcSin', sp.asin), ('ArcCos', sp.acos), ('Sinh', sp.sinh), ('Cosh', sp.cosh), ('Tanh', sp.tanh),
               ('ArcSinh', sp.asinh), ('ArcCosh', sp.acosh), ('ArcTanh', sp.atanh), ('Exp', sp.exp), ('Abs', sp.Abs),
               ('Erf', sp.erf), ('Erfc', sp.erfc), ('Gamma', sp.gamma), ('Sign', sp.sign), ('Re', sp.re), ('Im', sp.im),
               ('Conjugate', sp.conjugate), ('Arg', sp.arg), ('Floor', sp.floor), ('Ceiling', sp.ceiling),
               ('SinIntegral', sp.Si), ('CosIntegral', sp.Ci), ('ExpIntegralEi', sp.Ei), ('Zeta', sp.zeta)]:
    mathfun(_n, _f)


@func('ArcTan', listable=True)
def f_atan(x, y=None):
    return sp.atan(x) if y is None else sp.atan2(y, x)


@func('Log', listable=True)
def f_log(a, b=None):
    return sp.log(a) if b is None else sp.log(b) / sp.log(a)


@func('Round', listable=True)
def f_round(x):
    return sp.Integer(int(round(float(sp.N(x)))))


@func('Max')
def f_max(*a):
    flat = flatten_all(list(a))
    return sp.Max(*flat)


@func('Min')
def f_min(*a):
    return sp.Min(*flatten_all(list(a)))


def flatten_all(x):
    out = []
    for i in x:
        if isinstance(i, list):
            out += flatten_all(i)
        else:
            out.append(i)
    return out


@func('N')
def f_n(x, d=None):
    prec = 15 if d is None else int(d)
    if isinstance(x, list):
        return [f_n(i, d) for i in x]
    if isinstance(x, Around):
        return x
    if isinstance(x, sp.MatrixBase):
        return x.evalf(prec)
    if isinstance(x, sp.Basic):
        return sp.N(x, prec)
    return x


@func('Around')
def f_around(v, e):
    return Around(v, e)


@func('Equal')
def f_equal(a, b=None, *rest):
    if b is None:
        return True
    if isinstance(a, (list, str)) or isinstance(b, (list, str)):
        return a == b
    r = sp.Eq(a, b)
    return r


@func('Unequal')
def f_ne(a, b):
    return sp.Ne(a, b)


def cmp(op):
    def g(a, b):
        r = op(sp.sympify(a), sp.sympify(b))
        return r
    return g


FUNCS['Less'] = cmp(lambda a, b: sp.Lt(a, b))
FUNCS['Greater'] = cmp(lambda a, b: sp.Gt(a, b))
FUNCS['LessEqual'] = cmp(lambda a, b: sp.Le(a, b))
FUNCS['GreaterEqual'] = cmp(lambda a, b: sp.Ge(a, b))
FUNCS['And'] = lambda *a: all(truthy(x) for x in a)
FUNCS['Or'] = lambda *a: any(truthy(x) for x in a)
FUNCS['Not'] = lambda a: not truthy(a)
FUNCS['SameQ'] = lambda a, b: wl(a) == wl(b)
FUNCS['UnsameQ'] = lambda a, b: wl(a) != wl(b)


@held('And')
def h_and(args, env):
    for a in args:
        if not truthy(ev(a, env)):
            return False
    return True


@held('Or')
def h_or(args, env):
    for a in args:
        if truthy(ev(a, env)):
            return True
    return False


@func('Rule')
def f_rule(a, b):
    return Rule(a, b)


@held('RuleDelayed')
def h_ruledelayed(args, env):
    return Rule(ev(args[0], env), PyFunc([], args[1], env), True)


@held('CompoundExpression')
def h_compound(args, env):
    r = None
    for a in args:
        r = ev(a, env)
    return r


@held('Set')
def h_set(args, env):
    lhs, rhs = args
    if lhs[0] == 'sym':
        v = ev(rhs, env)
        env.set(lhs[1], v)
        return v
    if lhs[0] == 'call' and lhs[1][0] == 'sym':
        if all(a[0] == 'blank' for a in lhs[2]):
            DEFS.setdefault(lhs[1][1], []).append((lhs[2], rhs))
            return None
        v = ev(rhs, env)
        DEFS.setdefault(lhs[1][1], []).insert(0, (lhs[2], ('call', ('sym', 'Identity'), [('sym', '__val')]) if False else rhs_const(v)))
        return v
    if lhs[0] == 'part':
        v = ev(rhs, env)
        base = ev(lhs[1], env)
        idx = [int(ev(i, env)) for i in lhs[2]]
        t = base
        for i in idx[:-1]:
            t = t[i - 1]
        t[idx[-1] - 1] = v
        return v
    if lhs[0] == 'list':
        v = ev(rhs, env)
        for t, x in zip(lhs[1], v):
            env.set(t[1], x)
        return v
    raise WLError('代入できません')


CONSTVAL = {}


def rhs_const(v):
    k = ('const', len(CONSTVAL))
    CONSTVAL[k] = v
    return ('constval', k)


_old_ev = core.ev


def ev2(n, env):
    if n[0] == 'constval':
        return CONSTVAL[n[1]]
    return _old_ev(n, env)


core.ev = ev2
ev = ev2


@held('SetDelayed')
def h_setdelayed(args, env):
    lhs, rhs = args
    if lhs[0] == 'call' and lhs[1][0] == 'sym':
        params = lhs[2]
        DEFS.setdefault(lhs[1][1], [])
        if all(p[0] == 'blank' for p in params):
            DEFS[lhs[1][1]] = [d for d in DEFS[lhs[1][1]] if [p[1] for p in d[0]] != [p[1] for p in params] or not all(p0[0] == 'blank' for p0 in d[0])] + [(params, rhs)]
        else:
            DEFS[lhs[1][1]].insert(0, (params, rhs))
        return None
    if lhs[0] == 'sym':
        env.set(lhs[1], ev(rhs, env))
        return None
    return h_set(args, env)


def aug(op):
    def g(args, env):
        cur = ev(args[0], env)
        v = ev(args[1], env)
        r = FUNCS[op](cur, v)
        env.set(args[0][1], r)
        return r
    return g


HELD['AddTo'] = aug('Plus')
HELD['SubtractFrom'] = aug('Subtract')
HELD['TimesBy'] = aug('Times')
HELD['DivideBy'] = aug('Divide')


@held('Increment')
def h_inc(args, env):
    v = ev(args[0], env)
    env.set(args[0][1], v + 1)
    return v


@held('Decrement')
def h_dec(args, env):
    v = ev(args[0], env)
    env.set(args[0][1], v - 1)
    return v


@held('Function')
def h_function(args, env):
    if len(args) == 2:
        ps = args[0]
        names = [p[1] for p in ps[1]] if ps[0] == 'list' else [ps[1]]
        return PyFunc(names, args[1], env)
    return PyFunc(None, args[0], env)


@held('Module', 'Block', 'With')
def h_module(args, env):
    e = Env(env)
    for d in args[0][1]:
        if d[0] == 'sym':
            e.d[d[1]] = S(d[1])
        elif d[0] == 'call' and d[1] == ('sym', 'Set'):
            e.d[d[2][0][1]] = ev(d[2][1], env)
        elif d[0] == 'call' and d[1] == ('sym', 'SetDelayed'):
            e.d[d[2][0][1]] = ev(d[2][1], env)
    return ev(args[1], e)


@held('If')
def h_if(args, env):
    c = ev(args[0], env)
    if truthy(c):
        return ev(args[1], env)
    if len(args) > 2:
        return ev(args[2], env)
    return None


@held('Which')
def h_which(args, env):
    for i in range(0, len(args) - 1, 2):
        if truthy(ev(args[i], env)):
            return ev(args[i + 1], env)
    return None


@held('Do')
def h_do(args, env):
    for e in iterate(args[1:], env):
        ev(args[0], e)
    return None


@held('While')
def h_while(args, env):
    n = 0
    while truthy(ev(args[0], env)):
        ev(args[1], env)
        n += 1
        if n > 10 ** 7:
            raise WLError('While: 回数が多すぎます')
    return None


@held('For')
def h_for(args, env):
    ev(args[0], env)
    while truthy(ev(args[1], env)):
        ev(args[3], env)
        ev(args[2], env)
    return None


@held('Print')
def h_print(args, env):
    emit_line(' '.join(('%s' % a if isinstance(a, str) else wl(a)) for a in (ev(x, env) for x in args)))
    return None


def iterate(specs, env):
    """Table / Do / Sum の反復子  {i,a,b,s} {i,a,b} {i,b} {n} {i,{...}} を、環境の列にする"""
    if not specs:
        yield env
        return
    sp_ = specs[0]
    rest = specs[1:]
    if sp_[0] == 'list':
        it = sp_[1]
        if len(it) == 1:
            for _ in range(int(ev(it[0], env))):
                yield from iterate(rest, env)
            return
        name = it[0][1]
        if len(it) == 2:
            v = ev(it[1], env)
            if isinstance(v, list):
                vals = v
            else:
                vals = [sp.Integer(i) for i in range(1, int(v) + 1)]
        else:
            a, b = ev(it[1], env), ev(it[2], env)
            s = ev(it[3], env) if len(it) > 3 else sp.Integer(1)
            vals = frange(a, b, s)
        for x in vals:
            e = Env(env)
            e.d[name] = x
            yield from iterate(rest, e)
        return
    for _ in range(int(ev(sp_, env))):
        yield from iterate(rest, env)


def frange(a, b, s):
    out = []
    a, b, s = sp.sympify(a), sp.sympify(b), sp.sympify(s)
    if s == 0:
        raise WLError('Range: 刻みが 0 です')
    n = int(sp.floor(sp.N((b - a) / s) + sp.Float('1e-9'))) + 1
    for i in range(max(n, 0)):
        out.append(a + i * s)
    return out


@held('Table')
def h_table(args, env):
    out = []
    if len(args) == 2 and args[1][0] == 'list' and len(args[1][1]) == 1:
        pass
    specs = args[1:]
    if len(specs) == 1:
        return [ev(args[0], e) for e in iterate(specs, env)]

    def rec(sp_list, e):
        if not sp_list:
            return ev(args[0], e)
        res = []
        for e2 in iterate(sp_list[:1], e):
            res.append(rec(sp_list[1:], e2))
        return res
    return rec(specs, env)


@held('Sum', 'Product')
def h_sum(args, env):
    # 記号の総和 (無限大も) は SymPy に任せる
    return None


def mk_sum(is_sum):
    def g(args, env):
        specs = args[1:]
        it = specs[0][1]
        name = it[0][1]
        lo, hi = ev(it[1], env), ev(it[2], env) if len(it) > 2 else None
        if len(it) == 2:
            lo, hi = sp.Integer(1), ev(it[1], env)
        sym = S(name)
        e = Env(env)
        e.d[name] = sym
        body = ev(args[0], e)
        if len(specs) > 1:
            inner = ('call', ('sym', 'Sum' if is_sum else 'Product'), [args[0]] + specs[1:])
            body = ev(inner, e)
        if hi == sp.oo or lo == -sp.oo or not isinstance(hi, (sp.Integer, int)) and not sp.sympify(hi).is_number:
            return (sp.Sum if is_sum else sp.Product)(body, (sym, lo, hi)).doit()
        r = (sp.summation if is_sum else sp.product)(body, (sym, lo, hi))
        return sp.simplify(r) if isinstance(r, sp.Basic) and r.free_symbols else r
    return g


HELD['Sum'] = mk_sum(True)
HELD['Product'] = mk_sum(False)


@func('Range')
def f_range(a, b=None, s=1):
    if b is None:
        a, b = 1, a
    return frange(a, b, s)


# ================================================================ 代数
def to_sp(x):
    if isinstance(x, list):
        return [to_sp(i) for i in x]
    return x


@func('Simplify', 'FullSimplify')
def f_simplify(x, *a):
    if isinstance(x, list):
        return [f_simplify(i) for i in x]
    return sp.simplify(x) if isinstance(x, sp.Basic) else x


@func('Expand')
def f_expand(x, *a):
    if isinstance(x, list):
        return [f_expand(i) for i in x]
    return sp.expand(x)


@func('ExpandAll')
def f_expandall(x):
    return sp.expand(x, deep=True)


@func('Factor')
def f_factor(x, *a):
    return sp.factor(x)


@func('Together')
def f_together(x):
    return sp.together(x)


@func('Apart')
def f_apart(x, v=None):
    return sp.apart(x, v) if v is not None else sp.apart(x)


@func('Cancel')
def f_cancel(x):
    return sp.cancel(x)


@func('Collect')
def f_collect(x, v):
    return sp.collect(sp.expand(x), v)


@func('TrigExpand')
def f_trigexp(x):
    return sp.expand_trig(x)


@func('TrigReduce')
def f_trigred(x):
    return sp.simplify(sp.fu(x)) if False else sp.trigsimp(x)


@func('Coefficient')
def f_coeff(e, v, n=1):
    return sp.Poly(sp.expand(e), v).coeff_monomial(v ** int(n)) if n != 0 else sp.expand(e).subs(v, 0)


@func('Numerator')
def f_numer(x):
    return sp.fraction(sp.together(x))[0]


@func('Denominator')
def f_denom(x):
    return sp.fraction(sp.together(x))[1]


def var_of(a):
    return a if isinstance(a, sp.Symbol) else a


@func('D')
def f_d(f, *vars_):
    if isinstance(f, list):
        return [f_d(i, *vars_) for i in f]
    r = f
    for v in vars_:
        if isinstance(v, list):
            r = sp.diff(r, v[0], int(v[1]))
        else:
            r = sp.diff(r, v)
    return r


@func('Integrate')
def f_integrate(f, *specs):
    if isinstance(f, list):
        return [f_integrate(i, *specs) for i in f]
    r = f
    for s in reversed(specs):
        if isinstance(s, list):
            r = sp.integrate(r, (s[0], s[1], s[2]))
        else:
            r = sp.integrate(r, s)
    if isinstance(r, sp.Integral):
        return r
    return sp.simplify(r) if r.free_symbols else r


@func('NIntegrate')
def f_nintegrate(f, *specs):
    syms = [s[0] for s in specs]
    fn = sp.lambdify(syms, f, 'mpmath')
    lims = [[mpmath.mpf(str(sp.N(s[1], 30))) if s[1] not in (sp.oo, -sp.oo) else (mpmath.inf if s[1] == sp.oo else -mpmath.inf)] + [mpmath.mpf(str(sp.N(s[2], 30))) if s[2] not in (sp.oo, -sp.oo) else (mpmath.inf if s[2] == sp.oo else -mpmath.inf)] for s in specs]
    r = mpmath.quad(fn, *lims)
    return sp.Float(str(r), 15)


@func('Limit')
def f_limit(f, rule, *opts):
    v, a = rule.l, rule.r
    dirn = '+-'
    for o in opts:
        if isinstance(o, Rule) and o.l == 'Direction':
            dirn = '+' if sp.sympify(o.r) < 0 else '-'
    return sp.limit(f, v, a, dirn) if dirn != '+-' else sp.limit(f, v, a)


@func('Series')
def f_series(f, spec):
    v, a, n = spec[0], spec[1], int(spec[2])
    return sp.series(f, v, a, n + 1)


@func('Normal')
def f_normal(x):
    return x.removeO() if hasattr(x, 'removeO') else x


@func('Solve', 'NSolve', 'Reduce')
def f_solve(eqs, vars_=None, *a):
    eqs = lst(eqs)
    if vars_ is None:
        vs = sorted(set().union(*[e.free_symbols for e in eqs if isinstance(e, sp.Basic)]), key=lambda s: s.name)
    else:
        vs = lst(vars_)
    sol = sp.solve(eqs, vs, dict=True)
    return [[Rule(k, v) for k, v in d.items()] for d in sol]


@func('FindRoot')
def f_findroot(f, spec, *a):
    v, x0 = spec[0], spec[1]
    if isinstance(f, sp.Equality):
        f = f.lhs - f.rhs
    r = sp.nsolve(f, v, x0)
    return [Rule(v, r)]


@func('DSolve')
def f_dsolve(eq, f, x):
    fn = f.func if isinstance(f, sp.Function) or hasattr(f, 'func') else f
    sol = sp.dsolve(eq, f)
    return [[Rule(sol.lhs, sol.rhs)]]


@func('Det')
def f_det(m):
    return sp.Matrix(m).det()


@func('Inverse')
def f_inv(m):
    return sp.Matrix(m).inv().tolist()


@func('Transpose')
def f_transpose(m):
    return sp.Matrix(m).T.tolist()


@func('Eigenvalues')
def f_eigvals(m):
    ev_ = sp.Matrix(m).eigenvals()
    out = []
    for k, c in ev_.items():
        out += [k] * c
    return sorted(out, key=lambda x: -abs(complex(sp.N(x))))


@func('Eigensystem')
def f_eigsys(m):
    r = sp.Matrix(m).eigenvects()
    vals, vecs = [], []
    for k, c, vs in r:
        for v in vs:
            vals.append(k)
            vecs.append(list(v))
    return [vals, vecs]


@func('IdentityMatrix')
def f_ident(n):
    return sp.eye(int(n)).tolist()


@func('DiagonalMatrix')
def f_diag(l):
    return sp.diag(*l).tolist()


@func('Tr')
def f_tr(m):
    return sp.Matrix(m).trace()


@func('MatrixForm', 'TableForm', 'Short', 'Style', 'Row')
def f_matrixform(x, *a):
    return x


@func('MatrixPower')
def f_matpow(m, n):
    return (sp.Matrix(m) ** int(n)).tolist()


@func('Cross')
def f_cross(a, b):
    return list(sp.Matrix(a).cross(sp.Matrix(b)))


@func('Norm')
def f_norm(v, p=2):
    return sp.Matrix(v).norm() if p == 2 else sum(abs(x) ** p for x in v) ** (1 / sp.sympify(p))


@func('Factorial')
def f_fact(n):
    return sp.factorial(n)


@func('Binomial')
def f_binom(n, k):
    return sp.binomial(n, k)


@func('Prime')
def f_prime(n):
    return sp.prime(int(n))


@func('PrimeQ')
def f_primeq(n):
    return sp.isprime(n)


@func('FactorInteger')
def f_factorint(n):
    return [[sp.Integer(p), sp.Integer(e)] for p, e in sorted(sp.factorint(int(n)).items())]


@func('GCD')
def f_gcd(*a):
    return sp.gcd_list(a)


@func('LCM')
def f_lcm(*a):
    return sp.ilcm(*a)


@func('Mod')
def f_mod(a, b):
    return sp.Mod(a, b)


@func('Quotient')
def f_quot(a, b):
    return sp.floor(sp.sympify(a) / b)


@func('IntegerQ')
def f_intq(x):
    return isinstance(x, sp.Integer)


@func('NumericQ')
def f_numq(x):
    return isinstance(x, sp.Basic) and x.is_number


@func('EvenQ')
def f_evenq(x):
    return isinstance(x, sp.Integer) and x % 2 == 0


@func('OddQ')
def f_oddq(x):
    return isinstance(x, sp.Integer) and x % 2 == 1


@func('Positive')
def f_pos(x):
    return bool(sp.sympify(x) > 0)


@func('Identity')
def f_identity(x):
    return x


@func('RandomReal')
def f_rr(spec=None, n=None):
    import random
    lo, hi = (0, 1) if spec is None else ((spec[0], spec[1]) if isinstance(spec, list) else (0, spec))
    if n is None:
        return sp.Float(random.uniform(float(lo), float(hi)))
    return [sp.Float(random.uniform(float(lo), float(hi))) for _ in range(int(n))]


@func('RandomInteger')
def f_ri(spec=None, n=None):
    import random
    lo, hi = (0, 1) if spec is None else ((spec[0], spec[1]) if isinstance(spec, list) else (0, spec))
    if n is None:
        return sp.Integer(random.randint(int(lo), int(hi)))
    return [sp.Integer(random.randint(int(lo), int(hi))) for _ in range(int(n))]


@func('Subscript')
def f_subscript(a, b):
    return S(wl(a) + '_' + wl(b))


# ================================================================ リスト
@func('Length')
def f_length(x):
    if isinstance(x, list):
        return sp.Integer(len(x))
    if isinstance(x, str):
        return sp.Integer(len(x))
    return sp.Integer(len(x.args)) if isinstance(x, sp.Basic) else sp.Integer(0)


@func('First')
def f_first(x):
    return x[0]


@func('Last')
def f_last(x):
    return x[-1]


@func('Rest')
def f_rest(x):
    return x[1:]


@func('Most')
def f_most(x):
    return x[:-1]


@func('Take')
def f_take(x, n):
    if isinstance(n, list):
        return x[int(n[0]) - 1:int(n[1])]
    n = int(n)
    return x[:n] if n >= 0 else x[n:]


@func('Drop')
def f_drop(x, n):
    n = int(n)
    return x[n:] if n >= 0 else x[:n]


@func('Reverse')
def f_reverse(x):
    return list(reversed(x))


@func('Sort')
def f_sort(x, *a):
    try:
        return sorted(x, key=lambda v: float(sp.N(v)))
    except Exception:
        return sorted(x, key=wl)


@func('Total')
def f_total(x):
    return f_plus(*x) if x else sp.Integer(0)


@func('Mean')
def f_mean(x):
    return f_total(x) / len(x)


@func('Median')
def f_median(x):
    s = f_sort(x)
    n = len(s)
    return s[n // 2] if n % 2 else (s[n // 2 - 1] + s[n // 2]) / 2


@func('Variance')
def f_var(x):
    m = f_mean(x)
    return sum((v - m) ** 2 for v in x) / (len(x) - 1)


@func('StandardDeviation')
def f_std(x):
    return sp.sqrt(f_var(x))


@func('Join')
def f_join(*a):
    out = []
    for i in a:
        out += i
    return out


@func('Append')
def f_append(l, x):
    return l + [x]


@func('Prepend')
def f_prepend(l, x):
    return [x] + l


@func('Flatten')
def f_flatten(l, *a):
    return flatten_all(l)


@func('Partition')
def f_partition(l, n, *a):
    n = int(n)
    return [l[i:i + n] for i in range(0, len(l) - n + 1, n)]


@func('Transpose2')
def f_t2(m):
    return [list(r) for r in zip(*m)]


@func('Accumulate')
def f_accum(l):
    out, s = [], 0
    for v in l:
        s = s + v
        out.append(s)
    return out


@func('Differences')
def f_diffs(l):
    return [l[i + 1] - l[i] for i in range(len(l) - 1)]


@func('Union')
def f_union(*a):
    seen, out = set(), []
    for l in a:
        for v in l:
            k = wl(v)
            if k not in seen:
                seen.add(k)
                out.append(v)
    return f_sort(out)


@func('DeleteDuplicates')
def f_dd(l):
    seen, out = set(), []
    for v in l:
        k = wl(v)
        if k not in seen:
            seen.add(k)
            out.append(v)
    return out


@func('Position')
def f_position(l, x):
    return [[sp.Integer(i + 1)] for i, v in enumerate(l) if wl(v) == wl(x)]


@func('MemberQ')
def f_memberq(l, x):
    return any(wl(v) == wl(x) for v in l)


@func('Tally')
def f_tally(l):
    d = {}
    for v in l:
        d.setdefault(wl(v), [v, 0])[1] += 1
    return [[a, sp.Integer(b)] for a, b in d.values()]


@func('Thread')
def f_thread(x):
    return x


@func('Map')
def f_map(f, l, *a):
    if isinstance(l, list):
        return [callf(f, [x]) for x in l]
    return callf(f, [l])


@func('Apply')
def f_apply(f, l, *a):
    if isinstance(l, list):
        return callf(f, l)
    return callf(f, list(l.args))


@func('Apply1')
def f_apply1(f, l):
    return [callf(f, x) for x in l]


@func('Select')
def f_select(l, f):
    return [x for x in l if truthy(callf(f, [x]))]


@func('Count')
def f_count(l, x):
    return sp.Integer(sum(1 for v in l if wl(v) == wl(x)))


@func('Fold')
def f_fold(f, x0, l=None):
    if l is None:
        x0, l = l[0], l[1:]
    r = x0
    for v in l:
        r = callf(f, [r, v])
    return r


@func('Nest')
def f_nest(f, x, n):
    for _ in range(int(n)):
        x = callf(f, [x])
    return x


@func('NestList')
def f_nestlist(f, x, n):
    out = [x]
    for _ in range(int(n)):
        x = callf(f, [x])
        out.append(x)
    return out


@func('ReplaceAll')
def f_replaceall(e, rules):
    rs = rules if isinstance(rules, list) and rules and isinstance(rules[0], list) else None
    if rs is not None:
        return [f_replaceall(e, r) for r in rs]
    d = {}
    for r in lst(rules):
        d[r.l] = r.r if not r.delayed else r.r
    return subs_deep(e, d)


def subs_deep(e, d):
    if isinstance(e, list):
        return [subs_deep(x, d) for x in e]
    if isinstance(e, sp.Basic):
        return e.xreplace({k: v for k, v in d.items() if isinstance(k, sp.Basic)}) if all(isinstance(k, sp.Basic) for k in d) else e.subs(d)
    return e


@func('Fit')
def f_fit(data, basis, x):
    A = np.array([[float(sp.N(b.subs(x, d[0] if isinstance(d, list) else i + 1))) for b in basis] for i, d in enumerate(data)])
    y = np.array([float(sp.N(d[1] if isinstance(d, list) else d)) for d in data])
    c, *_ = np.linalg.lstsq(A, y, rcond=None)
    return sum(sp.Float(ci) * b for ci, b in zip(c, basis))


def callf(f, vals):
    if isinstance(f, PyFunc):
        return apply(f, vals)
    if isinstance(f, sp.Symbol):
        n = f.name
        if n in DEFS:
            r = apply_defs(n, vals, GLOBAL)
            if r is not KeyError:
                return r
        if n in FUNCS:
            if n in LISTABLE and any(isinstance(v, list) for v in vals):
                return thread(FUNCS[n], vals)
            return FUNCS[n](*vals)
        return unevaluated(n, vals)
    if isinstance(f, sp.core.function.UndefinedFunction) or callable(f):
        return f(*vals)
    raise WLError('関数として呼べません')


# ================================================================ 文字列・ファイル・その他
@func('StringJoin')
def f_strjoin(*a):
    return ''.join(x if isinstance(x, str) else wl(x) for x in flatten_all(list(a)))


@func('ToString')
def f_tostring(x, *a):
    return x if isinstance(x, str) else wl(x)


@func('StringLength')
def f_strlen(s):
    return sp.Integer(len(s))


@func('StringRiffle')
def f_riffle(l, sep=' '):
    return sep.join(x if isinstance(x, str) else wl(x) for x in l)


@func('ToExpression')
def f_toexpr(s):
    r = None
    for t in parse(s):
        r = ev(t, GLOBAL)
    return r


@func('StringQ')
def f_strq(x):
    return isinstance(x, str)


@func('Directory')
def f_directory():
    return os.getcwd()


@func('SetDirectory')
def f_setdir(d):
    os.chdir(d)
    return os.getcwd()


@func('FileNameJoin')
def f_fnj(l):
    return os.path.join(*[str(x) for x in l])


@func('CreateDirectory')
def f_mkdir(d):
    os.makedirs(d, exist_ok=True)
    return d


@func('FileNames')
def f_filenames(pat='*', d='.', *a):
    return sorted(glob.glob(os.path.join(d, pat)))


@func('FileExistsQ')
def f_fexists(p):
    return os.path.exists(p)


@func('DeleteFile')
def f_delfile(p):
    os.remove(p)
    return None


@func('Pause')
def f_pause(t):
    time.sleep(float(t))
    return None


@held('Timing', 'AbsoluteTiming')
def h_timing(args, env):
    t = time.time()
    r = ev(args[0], env)
    return [sp.Float(time.time() - t), r]


@held('Quiet', 'Check', 'Off', 'On', 'Evaluate', 'Hold', 'N_')
def h_quiet(args, env):
    try:
        return ev(args[0], env)
    except Exception:
        if len(args) > 1:
            return ev(args[1], env)
        raise


@held('Check')
def h_check(args, env):
    try:
        return ev(args[0], env)
    except Exception:
        return ev(args[1], env)


@held('Clear', 'ClearAll')
def h_clear(args, env):
    for a in args:
        if a[0] == 'sym':
            for e in (env, GLOBAL):
                e.d.pop(a[1], None)
            DEFS.pop(a[1], None)
    return None


@held('Unset')
def h_unset(args, env):
    return h_clear(args, env)


@held('Exit', 'Quit')
def h_exit(args, env):
    os._exit(0)


@func('Import')
def f_import(path, *a):
    ext = os.path.splitext(path)[1].lower()
    if ext in ('.csv', '.tsv', '.txt', '.dat'):
        rows = []
        for line in open(path, encoding='utf8', errors='ignore'):
            line = line.strip()
            if not line:
                continue
            parts = line.replace(',', ' ').replace('\t', ' ').split()
            row = []
            for p in parts:
                try:
                    row.append(sp.Float(p) if ('.' in p or 'e' in p.lower()) else sp.Integer(int(p)))
                except Exception:
                    row.append(p)
            rows.append(row)
        return rows
    return open(path, encoding='utf8', errors='ignore').read()


@func('ReadList')
def f_readlist(path, *a):
    r = f_import(path)
    return flatten_all(r)


# ================================================================ 微分方程式 (DSolve / NDSolve)
INTERPS = {}


def interp_class(name, fn):
    def _eval(cls, *args):
        a = args[0]
        if isinstance(a, sp.Basic) and a.is_number:
            return sp.Float(float(fn(float(sp.N(a)))))
        return None
    cls = type(name, (sp.Function,), {'eval': classmethod(_eval), 'fn': staticmethod(fn)})
    INTERPS[name] = fn
    return cls


class Interp:
    def __init__(self, name, fn, rng):
        self.name, self.fn, self.rng = name, fn, rng
        self.cls = interp_class(name + '_interp', fn)


def is_ic(e):
    l = e.lhs
    return isinstance(l, sp.Subs) or (isinstance(l, sp.core.function.AppliedUndef) and all(a.is_number for a in l.args))


def split_conditions(eqs, x):
    odes, ics = [], {}
    for e in lst(eqs):
        if not isinstance(e, sp.Equality):
            continue
        if is_ic(e):
            l = e.lhs
            if isinstance(l, sp.Subs):
                d = l.expr
                key = sp.Subs(sp.Derivative(d.expr.func(x), (x, d.derivative_count)), x, l.point[0])
            else:
                key = l
            ics[key] = e.rhs
        else:
            odes.append(e)
    return odes, ics



@func('DSolve')
def f_dsolve(eqs, f, x, *a):
    odes, ics = split_conditions(eqs, x)
    fn = f if isinstance(f, sp.Basic) and not isinstance(f, sp.Symbol) else None
    if fn is None:
        fn = sp.Function(f.name)(x)
    sol = sp.dsolve(odes if len(odes) > 1 else odes[0], fn, ics=ics or None)
    sols = lst(sol)
    return [[Rule(s.lhs, s.rhs) for s in sols]]


@func('NDSolve')
def f_ndsolve(eqs, f, spec, *a):
    from scipy.integrate import solve_ivp
    x, x0, x1 = spec[0], float(sp.N(spec[1])), float(sp.N(spec[2]))
    fs = lst(f)
    names = [(g.name if isinstance(g, sp.Symbol) else g.func.__name__) for g in fs]
    funcs = [sp.Function(n) for n in names]
    odes, ics = [], []
    for e in lst(eqs):
        (ics if is_ic(e) else odes).append(e)
    # 最高階の微分を数えて、1 階の連立にする
    order = {n: max([d.derivative_count for d in sum([list(o.atoms(sp.Derivative)) for o in odes], []) if d.expr.func.__name__ == n] or [1]) for n in names}
    state = []
    for n in names:
        for k in range(order[n]):
            state.append((n, k))
    dsym = {}
    for n in names:
        for k in range(order[n] + 1):
            dsym[(n, k)] = sp.Symbol('%s__%d' % (n, k))
    tsym = sp.Symbol('t__')

    def conv(expr):
        r = expr
        for d in sorted(r.atoms(sp.Derivative), key=lambda q: -q.derivative_count):
            r = r.xreplace({d: dsym[(d.expr.func.__name__, d.derivative_count)]})
        for n in names:
            for g in r.atoms(sp.core.function.AppliedUndef):
                if g.func.__name__ == n:
                    r = r.xreplace({g: dsym[(n, 0)]})
        return r.xreplace({x: tsym})
    rhs = {}
    for n in names:
        top = dsym[(n, order[n])]
        for o in odes:
            e = conv(o.lhs - o.rhs)
            if e.has(top):
                rhs[n] = sp.solve(e, top)[0]
                break
    y0 = []
    for (n, k) in state:
        val = None
        for c in ics:
            lhs = c.lhs
            if isinstance(lhs, sp.Subs) and lhs.expr.expr.func.__name__ == n and lhs.expr.derivative_count == k:
                val = float(sp.N(c.rhs))
            elif k == 0 and isinstance(lhs, sp.core.function.AppliedUndef) and lhs.func.__name__ == n:
                val = float(sp.N(c.rhs))
        y0.append(0.0 if val is None else val)
    syms = [dsym[s] for s in state]
    exprs = []
    for (n, k) in state:
        exprs.append(dsym[(n, k + 1)] if k + 1 < order[n] else rhs[n])
    lam = sp.lambdify([tsym] + syms, exprs, 'numpy')
    sol = solve_ivp(lambda t, y: lam(t, *y), (x0, x1), y0, dense_output=True, rtol=1e-8, atol=1e-10)
    out = []
    for n in names:
        i = state.index((n, 0))
        out.append(Rule(sp.Symbol(n), Interp(n, (lambda i_: (lambda t: float(sol.sol(t)[i_])))(i), (x0, x1))))
    return [out]


def subs_interp(e, name, it):
    if isinstance(e, list):
        return [subs_interp(v, name, it) for v in e]
    if isinstance(e, sp.Basic):
        return e.replace(lambda g: isinstance(g, sp.core.function.AppliedUndef) and g.func.__name__ == name, lambda g: it.cls(*g.args))
    return e


_old_replaceall = FUNCS['ReplaceAll']


@func('ReplaceAll')
def f_replaceall2(e, rules):
    rs = rules if isinstance(rules, list) and rules and isinstance(rules[0], list) else None
    if rs is not None:
        return [f_replaceall2(e, r) for r in rs]
    out = e
    plain = []
    for r in lst(rules):
        if isinstance(r, Rule) and isinstance(r.r, Interp):
            out = subs_interp(out, r.l.name, r.r)
        else:
            plain.append(r)
    return _old_replaceall(out, plain) if plain else out


@func('InterpolatingFunction')
def f_interpf(x):
    return x

