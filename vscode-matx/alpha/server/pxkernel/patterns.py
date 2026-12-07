# -*- coding: utf-8 -*-
"""パターン照合: x_  x_Integer  x_?NumericQ  a|b  pat /; cond  f[x_, y_]  {a_, b_}  x_^n_ など。
ReplaceAll (/.)・ReplaceRepeated (//.)・Cases・DeleteCases・MatchQ・Count・Position・関数定義の引数に使う。"""
import itertools
import sympy as sp
from core import *
import core
from builtins_wl import *
import builtins_wl as B
import builtins2 as B2

NOMATCH = object()
core.NOMATCH = NOMATCH

HEAD_CLASSES = {'Plus': sp.Add, 'Times': sp.Mul, 'Power': sp.Pow}
FN_BY_NAME = {'Sin': sp.sin, 'Cos': sp.cos, 'Tan': sp.tan, 'Exp': sp.exp, 'Log': sp.log, 'Sqrt': sp.sqrt, 'Abs': sp.Abs,
              'Sinh': sp.sinh, 'Cosh': sp.cosh, 'Tanh': sp.tanh, 'ArcTan': sp.atan}


def head_ok(h, v):
    if h is None:
        return True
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
    if h in HEAD_CLASSES:
        return isinstance(v, HEAD_CLASSES[h])
    if h in FN_BY_NAME:
        return isinstance(v, FN_BY_NAME[h])
    return isinstance(v, sp.Basic) and type(v).__name__.lower() == h.lower()


def bind_name(name, v, b):
    if name is None:
        return True
    if name in b:
        return same(b[name], v)
    b[name] = v
    return True


def same(a, c):
    try:
        if isinstance(a, list) or isinstance(c, list) or isinstance(a, str) or isinstance(c, str):
            return a == c
        return sp.simplify(sp.sympify(a) - sp.sympify(c)) == 0
    except Exception:
        return wl(a) == wl(c)


def match(pat, v, b, env):
    """pat: 構文木。b: 束縛 (破壊的に更新)。成功なら True"""
    k = pat[0]
    if k == 'blank':
        return head_ok(pat[2], v) and bind_name(pat[1], v, b)
    if k == 'ptest':
        if not match(pat[1], v, b, env):
            return False
        fn = ev(pat[2], env)
        return truthy(callf(fn, [v]))
    if k == 'list':
        if not isinstance(v, list) or len(v) != len(pat[1]):
            return False
        nb = dict(b)
        for p_, x in zip(pat[1], v):
            if not match(p_, x, nb, env):
                return False
        b.update(nb)
        return True
    if k == 'call':
        h = pat[1]
        if h == ('sym', 'Condition'):
            nb = dict(b)
            if not match(pat[2][0], v, nb, env):
                return False
            e = Env(env)
            e.d.update(nb)
            if not truthy(ev(pat[2][1], e)):
                return False
            b.update(nb)
            return True
        if h == ('sym', 'Alternatives'):
            for alt in pat[2]:
                nb = dict(b)
                if match(alt, v, nb, env):
                    b.update(nb)
                    return True
            return False
        if h[0] == 'sym':
            name = h[1]
            args = pat[2]
            if name in ('Plus', 'Times'):
                cls = sp.Add if name == 'Plus' else sp.Mul
                if not isinstance(v, cls):
                    return False
                vargs = list(v.args)
                if len(vargs) != len(args):
                    return False
                for perm in itertools.permutations(vargs):
                    nb = dict(b)
                    if all(match(p_, x, nb, env) for p_, x in zip(args, perm)):
                        b.update(nb)
                        return True
                return False
            if name == 'Power':
                if isinstance(v, sp.Pow) and len(args) == 2:
                    nb = dict(b)
                    if match(args[0], v.args[0], nb, env) and match(args[1], v.args[1], nb, env):
                        b.update(nb)
                        return True
                if isinstance(v, sp.exp) and len(args) == 2:
                    nb = dict(b)
                    if match(args[0], sp.E, nb, env) and match(args[1], v.args[0], nb, env):
                        b.update(nb)
                        return True
                return False
            if head_ok(name, v) and isinstance(v, sp.Basic) and len(v.args) == len(args):
                nb = dict(b)
                if all(match(p_, x, nb, env) for p_, x in zip(args, v.args)):
                    b.update(nb)
                    return True
                return False
            if isinstance(v, sp.core.function.AppliedUndef) and type(v).__name__ == name and len(v.args) == len(args):
                nb = dict(b)
                if all(match(p_, x, nb, env) for p_, x in zip(args, v.args)):
                    b.update(nb)
                    return True
            return False
    # リテラル
    try:
        lit = ev(pat, env)
    except Exception:
        return False
    return same(lit, v)


def has_blank(ast):
    if not isinstance(ast, tuple):
        return False
    if ast and ast[0] in ('blank', 'ptest'):
        return True
    for x in ast[1:]:
        if isinstance(x, tuple) and has_blank(x):
            return True
        if isinstance(x, list) and any(has_blank(y) for y in x if isinstance(y, tuple)):
            return True
    return False


class PatRule:
    def __init__(self, lhs, rhs, env, delayed):
        self.lhs, self.rhs, self.env, self.delayed = lhs, rhs, env, delayed

    def apply(self, v):
        b = {}
        if not match(self.lhs, v, b, self.env):
            return NOMATCH
        e = Env(self.env)
        e.d.update(b)
        return ev(self.rhs, e)


def mk_rule(delayed):
    def h(args, env):
        if has_blank(args[0]):
            return PatRule(args[0], args[1], env, delayed)
        if delayed:
            return Rule(ev(args[0], env), PyFunc([], args[1], env), True)
        return Rule(ev(args[0], env), ev(args[1], env))
    return h


HELD['Rule'] = mk_rule(False)
HELD['RuleDelayed'] = mk_rule(True)


def apply_rules(v, rules):
    for r in rules:
        if isinstance(r, PatRule):
            out = r.apply(v)
            if out is not NOMATCH:
                return out, True
        elif isinstance(r, Rule):
            if same_obj(r.l, v):
                return (callf(r.r, []) if r.delayed else r.r), True
    return v, False


def same_obj(a, b):
    if isinstance(a, sp.Basic) and isinstance(b, sp.Basic):
        return a == b
    return a == b if not isinstance(a, sp.Basic) and not isinstance(b, sp.Basic) else False


def replace_all(v, rules):
    out, ok = apply_rules(v, rules)
    if ok:
        return out
    if isinstance(v, list):
        return [replace_all(x, rules) for x in v]
    if isinstance(v, sp.Basic) and v.args and not isinstance(v, (sp.Symbol, sp.Number)):
        try:
            new = [replace_all(a, rules) for a in v.args]
            return v.func(*new)
        except Exception:
            return v
    return v


@func('ReplaceAll')
def f_replaceall_p(e, rules):
    if isinstance(rules, list) and rules and isinstance(rules[0], list):
        return [f_replaceall_p(e, r) for r in rules]
    rl = lst(rules)
    interp = [r for r in rl if isinstance(r, Rule) and isinstance(r.r, B.Interp)]
    for r in interp:
        e = B.subs_interp(e, r.l.name, r.r)
    rest = [r for r in rl if r not in interp]
    return replace_all(e, rest) if rest else e


@func('ReplaceRepeated')
def f_replacerep(e, rules):
    for _ in range(100):
        n = f_replaceall_p(e, rules)
        if wl(n) == wl(e):
            return n
        e = n
    return e


@func('Replace')
def f_replace(e, rules):
    out, ok = apply_rules(e, lst(rules))
    return out


@func('ReplacePart')
def f_replacepart2(l, r):
    l = list(l)
    for rr in lst(r):
        l[int(rr.l if not isinstance(rr.l, list) else rr.l[0]) - 1] = rr.r
    return l


# ---- パターンを「そのまま」受け取る関数 (引数 2 番目を式として評価せず、構文木で照合する)
def mk_pat_fn(fn):
    def h(args, env):
        data = ev(args[0], env)
        pat = args[1]
        return fn(data, pat, env, [ev(a, env) for a in args[2:]])
    return h


def matches(pat, x, env):
    return match(pat, x, {}, env)


HELD['Cases'] = mk_pat_fn(lambda d, p, env, r: _cases(d, p, env, r))
HELD['DeleteCases'] = mk_pat_fn(lambda d, p, env, r: [x for x in d if not matches(p, x, env)])
HELD['MatchQ'] = mk_pat_fn(lambda d, p, env, r: matches(p, d, env))
HELD['Count'] = mk_pat_fn(lambda d, p, env, r: sp.Integer(sum(1 for x in d if matches(p, x, env))))
HELD['Position'] = mk_pat_fn(lambda d, p, env, r: [[sp.Integer(i + 1)] for i, x in enumerate(d) if matches(p, x, env)])
HELD['FreeQ'] = mk_pat_fn(lambda d, p, env, r: not _anywhere(d, p, env))


def _cases(d, p, env, r):
    if p[0] == 'call' and p[1] == ('sym', 'Rule') or (p[0] == 'call' and p[1] == ('sym', 'RuleDelayed')):
        rule = PatRule(p[2][0], p[2][1], env, True)
        out = []
        for x in d:
            o = rule.apply(x)
            if o is not NOMATCH:
                out.append(o)
        return out
    return [x for x in d if matches(p, x, env)]


def _anywhere(e, p, env):
    if matches(p, e, env):
        return True
    if isinstance(e, list):
        return any(_anywhere(x, p, env) for x in e)
    if isinstance(e, sp.Basic):
        return any(_anywhere(a, p, env) for a in e.args)
    return False


# ---- 関数定義: 引数に複雑なパターン・条件 (f[x_ /; x > 0] := ... / f[x_] /; cond := ...)
def apply_defs_p(name, vals, env):
    for ent in DEFS[name]:
        params, body = ent[0], ent[1]
        if len(params) != len(vals):
            continue
        b = {}
        if not all(match(p, v, b, GLOBAL) for p, v in zip(params, vals)):
            continue
        e = Env(GLOBAL)
        e.d.update(b)
        r = ev(body, e)
        if r is NOMATCH:
            continue
        return r
    return KeyError


core.apply_defs = apply_defs_p
core.apply_defs_p = apply_defs_p
B.apply_defs = apply_defs_p
B.core.apply_defs = apply_defs_p

_old_ev = core.ev


def ev_pat(n, env):
    if n[0] == 'cond_body':
        return ev_pat(n[2], env) if truthy(_old_ev(n[1], env)) else NOMATCH
    if n[0] == 'ptest':
        return Blank()
    return _old_ev(n, env)


core.ev = ev_pat
B.ev = ev_pat
B2.ev = ev_pat
ev = ev_pat

_old_setdelayed = HELD['SetDelayed']


@held('SetDelayed')
def h_setdelayed_p(args, env):
    lhs, rhs = args
    if lhs[0] == 'call' and lhs[1] == ('sym', 'Condition'):
        inner, cond = lhs[2]
        if inner[0] == 'call' and inner[1][0] == 'sym':
            name = inner[1][1]
            DEFS.setdefault(name, []).insert(0, (inner[2], ('cond_body', cond, rhs)))
            return None
    if lhs[0] == 'call' and lhs[1][0] == 'sym' and any(p[0] != 'blank' for p in lhs[2]):
        # リテラルや条件つきパターンを含む定義
        name = lhs[1][1]
        DEFS.setdefault(name, []).insert(0, (lhs[2], rhs))
        return None
    return _old_setdelayed(args, env)


@held('Set')
def h_set_p(args, env):
    lhs, rhs = args
    if lhs[0] == 'call' and lhs[1][0] == 'sym' and any(has_blank(p) for p in lhs[2]):
        DEFS.setdefault(lhs[1][1], []).insert(0, (lhs[2], rhs))
        return None
    return B.h_set(args, env)
