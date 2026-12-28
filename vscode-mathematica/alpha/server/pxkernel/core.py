# -*- coding: utf-8 -*-
"""ProTeX カーネル: Mathematica のライセンスなしで動く、Wolfram 言語の計算エンジン (Python + SymPy + NumPy + matplotlib)。
wlserver.wls と同じ会話の仕方をする:  標準入力  RUN:<base64 のコード> / FRAME:<base64 の JSON>
標準出力  <<PX:種類:base64>>  (text tex png gif x3d manip frame stdout) と <<PXREADY>> <<PXEND>>。"""
import sys, os, io, json, base64, math, time, traceback, builtins
sys.setrecursionlimit(6000)
HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import sympy as sp
import numpy as np
from parser import parse, ParseError
import mpmath

OUT = sys.stdout.buffer


def emit(kind, s):
    if isinstance(s, str):
        s = s.encode('utf8')
    OUT.write(b'<<PX:' + kind.encode() + b':' + base64.b64encode(s) + b'>>\n')
    OUT.flush()


def emit_line(s):
    OUT.write(s.encode('utf8') + b'\n')
    OUT.flush()


# ---------------------------------------------------------------- 値の種類
class Rule:
    def __init__(self, l, r, delayed=False):
        self.l, self.r, self.delayed = l, r, delayed


class PyFunc:
    def __init__(self, params, body, env):
        self.params, self.body, self.env = params, body, env


class Around:
    def __init__(self, v, e):
        self.v, self.e = sp.nsimplify(v) if False else v, e


class Image:
    def __init__(self, png):
        self.png = png


class Gfx:
    """図。draw(fmt, dpi) -> bytes (png/pdf/svg/eps)。mesh は 3D の回せる図 (X3D の文字列)。"""
    def __init__(self, draw, mesh=None, size=288):
        self.draw, self._m, self.size = draw, mesh, size

    @property
    def mesh(self):
        if callable(self._m):
            self._m = self._m()
        return self._m

    @mesh.setter
    def mesh(self, v):
        self._m = v


class Styled:
    def __init__(self, obj, opts):
        self.obj, self.opts = obj, opts


class Blank:
    pass


class Held(Exception):
    pass


class WLError(Exception):
    pass


# ---------------------------------------------------------------- 環境
class Env:
    def __init__(self, parent=None):
        self.d = {}
        self.parent = parent
        self.slots = None

    def find(self, name):
        e = self
        while e is not None:
            if name in e.d:
                return e
            e = e.parent
        return None

    def get(self, name, default=None):
        e = self.find(name)
        return e.d[name] if e else default

    def set(self, name, v):
        e = self.find(name)
        (e or GLOBAL).d[name] = v

    def slot_env(self):
        e = self
        while e is not None:
            if e.slots is not None:
                return e.slots
            e = e.parent
        return []


GLOBAL = Env()
DEFS = {}
CONSTS = {'Pi': sp.pi, 'E': sp.E, 'I': sp.I, 'Infinity': sp.oo, 'True': True, 'False': False, 'Null': None,
          'Degree': sp.pi / 180, 'GoldenRatio': sp.GoldenRatio, 'EulerGamma': sp.EulerGamma, 'All': 'All', 'Automatic': 'Automatic',
          'None': 'None', 'Italic': 'Italic', 'Bold': 'Bold', 'Red': (0.9, 0.1, 0.1), 'Blue': (0.1, 0.2, 0.9), 'Green': (0.1, 0.6, 0.2),
          'Black': (0, 0, 0), 'Gray': (0.5, 0.5, 0.5), 'Orange': (1, 0.5, 0), 'Purple': (0.5, 0, 0.5), 'White': (1, 1, 1),
          'Pink': (1, 0.5, 0.5), 'Brown': (0.6, 0.4, 0.2), 'Cyan': (0, 0.8, 0.8), 'Magenta': (1, 0, 1), 'Yellow': (1, 0.9, 0)}
HELD = {}
FUNCS = {}
LISTABLE = set()


def held(*names):
    def deco(f):
        for n in names:
            HELD[n] = f
        return f
    return deco


def func(*names, listable=False):
    def deco(f):
        for n in names:
            FUNCS[n] = f
            if listable:
                LISTABLE.add(n)
        return f
    return deco


# ---------------------------------------------------------------- 評価
def num(s):
    if '*^' in s:
        a, b = s.split('*^')
        return num(a) * sp.Integer(10) ** int(b)
    if '.' in s:
        return sp.Float(s, 15) if len(s.replace('.', '').replace('-', '').lstrip('0')) <= 15 else sp.Float(s, 30)
    return sp.Integer(int(s))


def ev(n, env):
    k = n[0]
    if k == 'num':
        return num(n[1])
    if k == 'str':
        return n[1]
    if k == 'sym':
        name = n[1]
        v = env.get(name, KeyError)
        if v is not KeyError:
            return v
        if name in CONSTS:
            return CONSTS[name]
        return sp.Symbol(name)
    if k == 'slot':
        s = env.slot_env()
        if n[1] == 0:
            return list(s)
        return s[n[1] - 1] if n[1] - 1 < len(s) else sp.Symbol('#')
    if k == 'list':
        return [ev(x, env) for x in n[1]]
    if k == 'blank':
        return Blank()
    if k == 'part':
        v = ev(n[1], env)
        for i in n[2]:
            v = part(v, ev(i, env))
        return v
    if k == 'call':
        return call(n, env)
    raise WLError('評価できない式: ' + str(n))


def part(v, i):
    if isinstance(v, (list, tuple)):
        if isinstance(i, list):
            return [part(v, j) for j in i]
        i = int(i)
        if i == 0:
            return sp.Symbol('List')
        return v[i - 1] if i > 0 else v[i]
    if isinstance(v, sp.MatrixBase):
        return part(v.tolist(), i)
    if isinstance(v, sp.Basic):
        args = v.args
        return args[int(i) - 1]
    raise WLError('Part: 取り出せません')


def call(n, env):
    h = n[1]
    args = n[2]
    if h[0] == 'sym':
        name = h[1]
        if name in HELD:
            return HELD[name](args, env)
        if name not in DEFS and name in FUNCS:
            vals = [ev(a, env) for a in args]
            f = FUNCS[name]
            if name in LISTABLE and any(isinstance(v, list) for v in vals):
                return thread(f, vals)
            return f(*vals)
        vals = [ev(a, env) for a in args]
        if name in DEFS:
            r = apply_defs(name, vals, env)
            if r is not KeyError:
                return r
        local = env.get(name, KeyError)
        if local is not KeyError and isinstance(local, PyFunc):
            return apply(local, vals)
        if local is not KeyError and (isinstance(local, dict) or type(local).__name__ == 'Interp'):
            if isinstance(local, dict):
                k = vals[0]
                return local.get(tuple(k) if isinstance(k, list) else k)
            return sp.Float(local.fn(float(sp.N(vals[0]))))
        if name in FUNCS:
            return FUNCS[name](*vals)
        return unevaluated(name, vals)
    if h[0] == 'deriv':
        vals = [ev(a, env) for a in args]
        if isinstance(vals[0], sp.Basic) and vals[0].is_number:
            t_ = sp.Dummy('t')
            return sp.Subs(sp.Derivative(sp.Function(h[2][1])(t_), (t_, h[1])), t_, vals[0])
        return sp.Derivative(sp.Function(h[2][1])(*vals), (vals[0], h[1]))
    f = ev(h, env)
    vals = [ev(a, env) for a in args]
    if isinstance(f, PyFunc):
        return apply(f, vals)
    if isinstance(f, dict):
        k = vals[0]
        return f.get(tuple(k) if isinstance(k, list) else k)
    if type(f).__name__ == 'Interp':
        return sp.Float(f.fn(float(sp.N(vals[0]))))
    if isinstance(f, sp.Symbol):
        return unevaluated(f.name, vals)
    raise WLError('関数として呼べません')


def unevaluated(name, vals):
    try:
        return sp.Function(name)(*[v if isinstance(v, sp.Basic) else sp.sympify(v) for v in vals])
    except Exception:
        return Raw(name, vals)


class Raw:
    def __init__(self, head, args):
        self.head, self.args = head, args


def thread(f, vals):
    ln = max(len(v) for v in vals if isinstance(v, list))
    out = []
    for i in range(ln):
        out.append(f(*[(v[i] if isinstance(v, list) else v) for v in vals]))
    return [thread(f, [o]) if False else o for o in out]


def apply(fn, vals):
    e = Env(fn.env)
    if fn.params is None:
        e.slots = vals
    else:
        for p, v in zip(fn.params, vals):
            e.d[p] = v
    return ev(fn.body, e)


def apply_defs(name, vals, env):
    for params, body in DEFS[name]:
        if len(params) != len(vals):
            continue
        e = Env(GLOBAL)
        ok = True
        for p, v in zip(params, vals):
            if p[0] == 'blank':
                if p[2] == 'Integer' and not isinstance(v, (int, sp.Integer)):
                    ok = False
                    break
                if p[2] == 'Real' and not isinstance(v, (float, sp.Float)):
                    ok = False
                    break
                if p[1]:
                    e.d[p[1]] = v
            else:
                try:
                    if not sp.simplify(ev(p, GLOBAL) - v) == 0:
                        ok = False
                        break
                except Exception:
                    if ev(p, GLOBAL) != v:
                        ok = False
                        break
        if ok:
            return ev(body, e)
    return KeyError


# ---------------------------------------------------------------- 式の書き出し
FN_OUT = {'sin': 'Sin', 'cos': 'Cos', 'tan': 'Tan', 'cot': 'Cot', 'sec': 'Sec', 'csc': 'Csc', 'asin': 'ArcSin', 'acos': 'ArcCos',
          'atan': 'ArcTan', 'sinh': 'Sinh', 'cosh': 'Cosh', 'tanh': 'Tanh', 'asinh': 'ArcSinh', 'acosh': 'ArcCosh', 'atanh': 'ArcTanh',
          'log': 'Log', 'exp': 'Exp', 'Abs': 'Abs', 'sqrt': 'Sqrt', 'erf': 'Erf', 'erfc': 'Erfc', 'gamma': 'Gamma', 'factorial': 'Factorial',
          'floor': 'Floor', 'ceiling': 'Ceiling', 'sign': 'Sign', 're': 'Re', 'im': 'Im', 'conjugate': 'Conjugate', 'atan2': 'ArcTan',
          'besselj': 'BesselJ', 'bessely': 'BesselY', 'Max': 'Max', 'Min': 'Min', 'binomial': 'Binomial', 'zeta': 'Zeta', 'arg': 'Arg',
          'Ei': 'ExpIntegralEi', 'Si': 'SinIntegral', 'Ci': 'CosIntegral', 'polylog': 'PolyLog', 'airyai': 'AiryAi', 'DiracDelta': 'DiracDelta',
          'Heaviside': 'HeavisideTheta', 'LambertW': 'ProductLog', 'elliptic_k': 'EllipticK', 'elliptic_e': 'EllipticE'}


def fnum(x):
    x = float(x)
    if x != x:
        return 'Indeterminate'
    if math.isinf(x):
        return 'Infinity' if x > 0 else '-Infinity'
    if x == int(x) and abs(x) < 1e15:
        return str(int(x)) + '.'
    s = '%.6g' % x
    if 'e' in s:
        m, ex = s.split('e')
        return '%s*^%d' % (m, int(ex))
    return s


def prec_of(e):
    if isinstance(e, sp.Add):
        return 1
    if isinstance(e, sp.Mul):
        return 2
    if isinstance(e, sp.Pow):
        return 3
    return 4


def wl(v, p=0):
    """値を Wolfram 言語の入力形式の文字列にする"""
    if v is None:
        return 'Null'
    if isinstance(v, bool):
        return 'True' if v else 'False'
    if isinstance(v, str):
        return '"' + v + '"'
    if isinstance(v, (int,)):
        return str(v)
    if isinstance(v, float):
        return fnum(v)
    if isinstance(v, dict):
        return '<|' + ', '.join('%s -> %s' % (wl(list(k) if isinstance(k, tuple) else k), wl(x)) for k, x in v.items()) + '|>'
    if isinstance(v, (list, tuple)):
        return '{' + ', '.join(wl(x) for x in v) + '}'
    if isinstance(v, Rule):
        return wl(v.l) + (' :> ' if v.delayed else ' -> ') + wl(v.r)
    if isinstance(v, Around):
        return wl(v.v) + ' ± ' + wl(v.e)
    if type(v).__name__ == 'Interp':
        return 'InterpolatingFunction[{{%s, %s}}, <>]' % (fnum(v.rng[0]), fnum(v.rng[1]))
    if isinstance(v, PyFunc):
        return 'Function[<>]'
    if isinstance(v, Image):
        return '-Image-'
    if isinstance(v, Gfx):
        return '-Graphics-'
    if isinstance(v, Raw):
        return v.head + '[' + ', '.join(wl(a) for a in v.args) + ']'
    if isinstance(v, sp.MatrixBase):
        return wl(v.tolist())
    if isinstance(v, np.ndarray):
        return wl(v.tolist())
    if isinstance(v, (np.floating, np.integer)):
        return wl(v.item())
    if isinstance(v, complex):
        return wl(sp.sympify(v))
    return wls(v, p)


def wls(e, p=0):
    if e is sp.true:
        return 'True'
    if e is sp.false:
        return 'False'
    if isinstance(e, sp.Integer):
        s = str(int(e))
        return '(' + s + ')' if (p >= 3 and int(e) < 0) else s
    if isinstance(e, sp.Rational):
        s = '%d/%d' % (e.p, e.q)
        return '(' + s + ')' if p >= 2 else s
    if isinstance(e, sp.Float):
        if e._prec > 60:
            s = str(e).rstrip('0')
            return s if not s.endswith('.') else s + '0'
        s = fnum(float(e))
        return '(' + s + ')' if (p >= 3 and s.startswith('-')) else s
    if e is sp.pi:
        return 'Pi'
    if e is sp.E:
        return 'E'
    if e is sp.I:
        return 'I'
    if e is sp.oo:
        return 'Infinity'
    if e is sp.zoo:
        return 'ComplexInfinity'
    if e is sp.nan:
        return 'Indeterminate'
    if isinstance(e, sp.Symbol):
        return e.name
    if isinstance(e, sp.Add):
        terms = list(reversed(e.as_ordered_terms()))
        out = ''
        for i, t in enumerate(terms):
            c, rest = t.as_coeff_Mul()
            if c < 0 if c.is_real else False:
                s = wls(-t, 2)
                out += (' - ' if i else '-') + s
            else:
                out += (' + ' if i else '') + wls(t, 1)
        return '(' + out + ')' if p >= 2 else out
    if isinstance(e, sp.Mul):
        c, rest = e.as_coeff_Mul()
        num_, den = sp.fraction(e)
        if den != 1:
            s = wls(num_, 2) + '/' + wls(den, 3)
            return '(' + s + ')' if p >= 2 else s
        if c == -1:
            s = '-' + wls(rest, 2)
            return '(' + s + ')' if p >= 2 else s
        facs = e.as_ordered_factors()
        s = '*'.join(wls(f, 2) for f in facs)
        return '(' + s + ')' if p >= 3 else s
    if isinstance(e, sp.Pow):
        b, x = e.args
        if x == sp.Rational(1, 2):
            return 'Sqrt[' + wls(b) + ']'
        if x == -1:
            return '1/' + wls(b, 3)
        if b is sp.E:
            s = 'E^' + wls(x, 3)
        else:
            s = wls(b, 4) + '^' + wls(x, 3)
        return '(' + s + ')' if p >= 4 else s
    if isinstance(e, sp.Function) or isinstance(e, sp.core.function.AppliedUndef):
        nm = type(e).__name__
        args = ', '.join(wl(a) for a in e.args)
        if isinstance(e, sp.core.function.AppliedUndef):
            return nm + '[' + args + ']'
        return FN_OUT.get(nm, FN_OUT.get(nm.lower(), nm[:1].upper() + nm[1:])) + '[' + args + ']'
    if isinstance(e, sp.Derivative):
        f = e.expr
        vs = e.variable_count
        return 'D[' + wl(f) + ', ' + ', '.join(wl(v) if c == 1 else '{%s, %d}' % (wl(v), c) for v, c in vs) + ']'
    if isinstance(e, sp.Integral):
        return 'Integrate[' + wl(e.function) + ', ' + ', '.join('{%s}' % ', '.join(wl(x) for x in lim) if len(lim) > 1 else wl(lim[0]) for lim in e.limits) + ']'
    rel = {sp.Eq: '==', sp.Ne: '!=', sp.Lt: '<', sp.Gt: '>', sp.Le: '<=', sp.Ge: '>='}
    for c, op in rel.items():
        if isinstance(e, c):
            return wl(e.lhs) + ' ' + op + ' ' + wl(e.rhs)
    if isinstance(e, sp.And):
        return ' && '.join(wl(a) for a in e.args)
    if isinstance(e, sp.Or):
        return ' || '.join(wl(a) for a in e.args)
    if isinstance(e, sp.Not):
        return '!' + wl(e.args[0])
    if isinstance(e, sp.Order):
        inner = e.args[0]
        if isinstance(inner, sp.Pow):
            return 'O[' + wl(inner.args[0]) + ']^' + wl(inner.args[1], 3)
        return 'O[' + wl(inner) + ']'
    if isinstance(e, sp.Tuple):
        return '{' + ', '.join(wl(a) for a in e.args) + '}'
    if isinstance(e, sp.Piecewise):
        return 'Piecewise[{' + ', '.join('{%s, %s}' % (wl(a), wl(b)) for a, b in e.args) + '}]'
    return str(e)


def tex_of(v):
    try:
        if isinstance(v, (list, tuple)):
            return r'\left\{' + ', '.join(tex_of(x) or '?' for x in v) + r'\right\}'
        if isinstance(v, bool):
            return r'\text{%s}' % ('True' if v else 'False')
        if isinstance(v, str):
            return r'\text{' + v + '}'
        if isinstance(v, Rule):
            return tex_of(v.l) + r' \to ' + tex_of(v.r)
        if isinstance(v, Around):
            return tex_of(v.v) + r' \pm ' + tex_of(v.e)
        if isinstance(v, sp.MatrixBase):
            return sp.latex(v)
        if isinstance(v, (sp.Basic,)):
            return sp.latex(v)
        if isinstance(v, (int, float)):
            return sp.latex(sp.sympify(v))
    except Exception:
        return None
    return None


# ---------------------------------------------------------------- 数値・変換
def tofloat(v):
    if isinstance(v, Around):
        return float(sp.N(v.v))
    return float(sp.N(v))


def numeric(v, prec=15):
    return sp.N(v, prec)


def fl(x):
    return float(sp.N(x))


def is_list(v):
    return isinstance(v, list)






