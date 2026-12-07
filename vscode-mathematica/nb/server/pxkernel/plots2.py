# -*- coding: utf-8 -*-
"""図の追加分: Graphics (点・線・円など)・Show・GraphicsRow/Column/Grid・対数軸のグラフ・ParametricPlot3D・Histogram・BarChart・
ListPlot3D・ArrayPlot・VectorPlot・StreamPlot・RegionPlot・ListContourPlot・Plot の Filling / Frame / 凡例 など。"""
import io, math
import numpy as np
import sympy as sp
import matplotlib
matplotlib.use('Agg')
import matplotlib.pyplot as plt
from matplotlib.patches import Circle as MCircle, Rectangle as MRect, Polygon as MPoly, Ellipse, FancyArrowPatch
from core import *
import core
from builtins_wl import *
import builtins_wl
from plots import *
import plots as P1


class Prim:
    def __init__(self, kind, args):
        self.kind, self.args = kind, args


for _n in ('Point', 'Line', 'Circle', 'Disk', 'Rectangle', 'Polygon', 'Arrow', 'Text', 'Ellipse', 'Triangle'):
    FUNCS[_n] = (lambda n: (lambda *a: Prim(n, list(a))))(_n)
for _n, _v in (('Thick', ('lw', 2.4)), ('Thin', ('lw', 0.6)), ('Dashed', ('ls', '--')), ('Dotted', ('ls', ':')), ('DotDashed', ('ls', '-.')), ('Large', 14), ('Small', 8), ('Medium', 11)):
    CONSTS[_n] = _v
for _n in ('AbsoluteThickness', 'Thickness'):
    FUNCS[_n] = (lambda *a: ('lw', float(sp.N(a[0])) * (1.0 if True else 1)))
FUNCS['PointSize'] = lambda a: ('ps', float(sp.N(a)))
FUNCS['AbsolutePointSize'] = lambda a: ('ps', float(sp.N(a)))
FUNCS['Dashing'] = lambda *a: ('ls', '--')
FUNCS['EdgeForm'] = lambda *a: ('edge', a)
FUNCS['FaceForm'] = lambda *a: ('face', a)


def paint_prims(ax, prims, state=None):
    st = dict(color=(0, 0, 0), lw=1.2, ls='-', ps=6, alpha=1.0, edge=None, face=None) if state is None else state
    for p in prims:
        if isinstance(p, list):
            paint_prims(ax, p, dict(st))
            continue
        if isinstance(p, tuple):
            if len(p) == 3 and not isinstance(p[0], str):
                st['color'] = p
            elif p and p[0] == 'lw':
                st['lw'] = p[1]
            elif p and p[0] == 'ls':
                st['ls'] = p[1]
            elif p and p[0] == 'ps':
                st['ps'] = p[1]
            elif p and p[0] == 'opacity':
                st['alpha'] = p[1]
            continue
        if not isinstance(p, Prim):
            continue
        a = p.args
        c = st['color']
        if p.kind == 'Point':
            pts = np.array([[fl(v) for v in q] for q in (a[0] if isinstance(a[0][0], list) else [a[0]])])
            ax.plot(pts[:, 0], pts[:, 1], 'o', color=c, ms=st['ps'], alpha=st['alpha'])
        elif p.kind == 'Line':
            pts = np.array([[fl(v) for v in q] for q in a[0]])
            ax.plot(pts[:, 0], pts[:, 1], color=c, lw=st['lw'], ls=st['ls'], alpha=st['alpha'])
        elif p.kind in ('Circle', 'Disk'):
            ctr = (fl(a[0][0]), fl(a[0][1])) if a else (0, 0)
            r = fl(a[1]) if len(a) > 1 else 1.0
            ax.add_patch(MCircle(ctr, r, fill=(p.kind == 'Disk'), color=c, lw=st['lw'], ls=st['ls'], alpha=st['alpha']))
        elif p.kind == 'Ellipse':
            ctr = (fl(a[0][0]), fl(a[0][1]))
            ax.add_patch(Ellipse(ctr, 2 * fl(a[1][0]), 2 * fl(a[1][1]), fill=False, color=c, lw=st['lw']))
        elif p.kind == 'Rectangle':
            (x0, y0), (x1, y1) = [(fl(q[0]), fl(q[1])) for q in a[:2]]
            ax.add_patch(MRect((x0, y0), x1 - x0, y1 - y0, color=c, alpha=st['alpha'], lw=st['lw']))
        elif p.kind in ('Polygon', 'Triangle'):
            pts = [(fl(q[0]), fl(q[1])) for q in a[0]]
            ax.add_patch(MPoly(pts, color=c, alpha=st['alpha'], lw=st['lw']))
        elif p.kind == 'Arrow':
            pts = [(fl(q[0]), fl(q[1])) for q in a[0]]
            ax.add_patch(FancyArrowPatch(pts[0], pts[-1], arrowstyle='-|>', mutation_scale=12, color=c, lw=st['lw']))
        elif p.kind == 'Text':
            txt = a[0]
            pos = a[1] if len(a) > 1 else [0, 0]
            ax.text(fl(pos[0]), fl(pos[1]), label_text(txt), ha='center', va='center', color=c)


def prim_extent(prims):
    xs, ys = [], []

    def walk(l):
        for p in l:
            if isinstance(p, list):
                walk(p)
            elif isinstance(p, Prim):
                a = p.args
                try:
                    if p.kind in ('Point',):
                        pts = a[0] if isinstance(a[0][0], list) else [a[0]]
                    elif p.kind in ('Line', 'Polygon', 'Arrow', 'Triangle'):
                        pts = a[0]
                    elif p.kind in ('Circle', 'Disk'):
                        r = fl(a[1]) if len(a) > 1 else 1.0
                        c = a[0] if a else [0, 0]
                        pts = [[fl(c[0]) - r, fl(c[1]) - r], [fl(c[0]) + r, fl(c[1]) + r]]
                    elif p.kind == 'Rectangle':
                        pts = a[:2]
                    elif p.kind == 'Text':
                        pts = [a[1]] if len(a) > 1 else [[0, 0]]
                    else:
                        pts = []
                    for q in pts:
                        xs.append(fl(q[0]))
                        ys.append(fl(q[1]))
                except Exception:
                    pass
    walk(prims)
    return xs, ys


@func('Graphics')
def f_graphics(prims, *a):
    _, opts = split_opts(a)
    prims = lst(prims)

    def build(fig):
        ax = fig.add_subplot(111)
        paint_prims(ax, prims)
        xs, ys = prim_extent(prims)
        pr = opts.get('PlotRange')
        if isinstance(pr, list) and len(pr) == 2 and isinstance(pr[0], list):
            ax.set_xlim(fl(pr[0][0]), fl(pr[0][1]))
            ax.set_ylim(fl(pr[1][0]), fl(pr[1][1]))
        elif xs:
            pad = 0.1 * max(max(xs) - min(xs), max(ys) - min(ys), 1e-9)
            ax.set_xlim(min(xs) - pad, max(xs) + pad)
            ax.set_ylim(min(ys) - pad, max(ys) + pad)
        ar = opts.get('AspectRatio')
        ax.set_aspect('equal' if ar in (None, 'Automatic') else 1 / fl(ar), adjustable='datalim' if False else 'box')
        if opts.get('Axes') is not True and opts.get('Frame') is not True:
            ax.axis('off')
        style_axes(ax, opts)
    return mk_gfx(build, opts, 0.8)


class FigProxy:
    """Show・GraphicsRow で、複数の図を 1 つの軸や格子に重ねるための、add_subplot の差し替え"""
    def __init__(self, fig, axes):
        self.fig, self.axes, self.k = fig, axes, 0

    def add_subplot(self, *a, **kw):
        ax = self.axes[min(self.k, len(self.axes) - 1)]
        return ax

    def __getattr__(self, n):
        return getattr(self.fig, n)


@func('Show')
def f_show2(*a):
    gs = [x for x in a if isinstance(x, Gfx)]
    _, opts = split_opts([x for x in a if isinstance(x, Rule)])
    if len(gs) == 1 and not opts:
        return gs[0]
    base_opts = dict(gs[0].opts) if gs else {}
    base_opts.update(opts)
    is3d = any(g.mesh for g in gs)

    def build(fig):
        ax = fig.add_subplot(111, projection='3d') if is3d else fig.add_subplot(111)
        pf = FigProxy(fig, [ax])
        for g in gs:
            g.build(pf)
        if not is3d:
            yr = yrange(base_opts)
            if yr:
                ax.set_ylim(yr)
            style_axes(ax, base_opts)
    return mk_gfx(build, base_opts, gs[0].aspect if gs else 0.62)


def grid_gfx(items, nrows, ncols, opts):
    def build(fig):
        axes = []
        for k in range(len(items)):
            axes.append(fig.add_subplot(nrows, ncols, k + 1, projection='3d') if items[k].mesh else fig.add_subplot(nrows, ncols, k + 1))
        for g, ax in zip(items, axes):
            g.build(FigProxy(fig, [ax]))
        fig.tight_layout()
    return mk_gfx(build, opts, 0.62 * nrows / max(ncols, 1) * (1.0))


@func('GraphicsRow')
def f_grow(items, *a):
    _, opts = split_opts(a)
    return grid_gfx(items, 1, len(items), opts)


@func('GraphicsColumn')
def f_gcol(items, *a):
    _, opts = split_opts(a)
    return grid_gfx(items, len(items), 1, opts)


@func('GraphicsGrid')
def f_ggrid(rows, *a):
    _, opts = split_opts(a)
    flat = [g for r in rows for g in r]
    return grid_gfx(flat, len(rows), len(rows[0]), opts)


# ---------------------------------------------------------------- 軸の尺度を変えたグラフ
def with_scale(g, xs=None, ys=None):
    def build(fig):
        pf = FigProxy(fig, [fig.add_subplot(111)])
        g.build(pf)
        ax = pf.axes[0]
        if xs:
            ax.set_xscale(xs)
        if ys:
            ax.set_yscale(ys)
    return mk_gfx(build, g.opts, g.aspect)


@func('ListLogPlot')
def f_listlogplot(d, *a):
    return with_scale(f_listplot(d, *a), None, 'log')


@func('ListLogLogPlot')
def f_listloglogplot(d, *a):
    return with_scale(f_listplot(d, *a), 'log', 'log')


@func('ListLogLinearPlot')
def f_listloglinplot(d, *a):
    return with_scale(f_listplot(d, *a), 'log', None)


@held('LogLogPlot', 'LogLinearPlot', 'LogPlot')
def h_logplot(args, env):
    return None


def mk_logplot(xs, ys):
    def h(args, env):
        e = specs_env(args[1:2], env)
        spec = ev(args[1], e)
        opts = optdict([ev(a, e) for a in args[2:]])
        f = ev(args[0], e)
        if xs:
            lo, hi = float(sp.N(spec[1])), float(sp.N(spec[2]))
            spec = [spec[0], sp.Float(lo), sp.Float(hi)]
        return with_scale(plot2d_log(f, spec, opts, xs), 'log' if xs else None, 'log' if ys else None)
    return h


def plot2d_log(f, spec, opts, xlog):
    var, a, b = spec[0], float(sp.N(spec[1])), float(sp.N(spec[2]))
    fl_ = f if isinstance(f, list) else [f]
    x = np.logspace(math.log10(a), math.log10(b), 500) if xlog else np.linspace(a, b, 500)
    ys = [numeric_fn(sp.sympify(e), var)(x) for e in fl_]

    def build(fig):
        ax = fig.add_subplot(111)
        for i, y in enumerate(ys):
            ax.plot(x, y, color=PALETTE[i % 10], lw=1.6)
        style_axes(ax, opts)
    return mk_gfx(build, opts, 0.62)


HELD['LogLogPlot'] = mk_logplot(True, True)
HELD['LogLinearPlot'] = mk_logplot(True, False)
HELD['LogPlot'] = mk_logplot(False, True)


# ---------------------------------------------------------------- Plot の追加機能 (Filling, Frame, 凡例, Epilog ...)
_plot2d_old = P1.plot2d


def plot2d_new(f, spec, opts):
    var, a, b = spec[0], float(sp.N(spec[1])), float(sp.N(spec[2]))
    fl_ = f if isinstance(f, list) else [f]
    x = np.linspace(a, b, 700)
    ys = [numeric_fn(sp.sympify(e), var)(x) for e in fl_]
    styles = opts.get('PlotStyle')
    leg = opts.get('PlotLegends')
    fill = opts.get('Filling')
    markers = opts.get('PlotMarkers')
    epilog = opts.get('Epilog')

    def build(fig):
        ax = fig.add_subplot(111)
        for i, y in enumerate(ys):
            st = (styles[i] if isinstance(styles, list) and i < len(styles) else styles) if styles else None
            col, ls, lw = PALETTE[i % 10], '-', 1.6
            for s in (st if isinstance(st, list) else [st]):
                if isinstance(s, tuple) and len(s) == 3 and not isinstance(s[0], str):
                    col = s
                elif isinstance(s, tuple) and s and s[0] == 'ls':
                    ls = s[1]
                elif isinstance(s, tuple) and s and s[0] == 'lw':
                    lw = s[1]
            label = None
            if isinstance(leg, list) and i < len(leg):
                label = label_text(leg[i])
            elif leg == 'Expressions':
                label = '$' + sp.latex(fl_[i]) + '$'
            ax.plot(x, y, color=col, lw=lw, ls=ls, label=label, marker='o' if markers is not None and markers != 'None' else None, ms=3, markevery=35)
            if fill in ('Axis', 'Bottom') or (isinstance(fill, Rule)):
                ax.fill_between(x, y, 0, color=col, alpha=0.25)
        yr = yrange(opts)
        if yr:
            ax.set_ylim(yr)
        pr = opts.get('PlotRange')
        if isinstance(pr, list) and len(pr) == 2 and isinstance(pr[0], list):
            ax.set_xlim(fl(pr[0][0]), fl(pr[0][1]))
        else:
            ax.set_xlim(a, b)
        fr = opts.get('Frame')
        al = opts.get('AxesLabel')
        if opts.get('FrameLabel') is not None and isinstance(opts.get('FrameLabel'), list):
            fla = opts['FrameLabel']
            ax.set_xlabel(label_text(fla[0]))
            if len(fla) > 1:
                ax.set_ylabel(label_text(fla[1]))
        elif isinstance(al, list):
            ax.set_xlabel(label_text(al[0]))
            if len(al) > 1:
                ax.set_ylabel(label_text(al[1]))
        pl = opts.get('PlotLabel')
        if pl is not None:
            ax.set_title(label_text(pl))
        gl = opts.get('GridLines')
        if gl not in (None, 'None'):
            ax.grid(True, alpha=0.3)
        ar = opts.get('AspectRatio')
        if ar not in (None, 'Automatic') and not isinstance(ar, str):
            ax.set_box_aspect(fl(ar))
        if fr is False:
            ax.spines['top'].set_visible(True)
        if leg is not None and leg != 'None':
            ax.legend(frameon=False)
        if epilog is not None:
            paint_prims(ax, lst(epilog))
        sf = opts.get('ScalingFunctions')
        if sf == 'Log':
            ax.set_yscale('log')
    g = mk_gfx(build, opts, 0.62)
    return g


P1.plot2d = plot2d_new
plots_mod = P1
plot2d = plot2d_new


# ---------------------------------------------------------------- そのほかの図
@held('ParametricPlot3D')
def h_param3d(args, env):
    specs = args[1:]
    nspec = sum(1 for s in specs if s[0] == 'list')
    env = specs_env(specs[:nspec], env)
    f = ev(args[0], env)
    sl = [ev(s, env) for s in specs[:nspec]]
    _, opts = split_opts([ev(s, env) for s in specs[nspec:]])
    if nspec == 1:
        u, a, b = sl[0]
        t = np.linspace(fl(a), fl(b), 500)
        fx, fy, fz = [numeric_fn(sp.sympify(c), u)(t) for c in f]

        def build(fig):
            ax = fig.add_subplot(111, projection='3d')
            ax.plot(fx, fy, fz, color=PALETTE[0], lw=1.6)
            wl_box(ax, (1, 1, 1))
        pts = np.stack([fx, fy, fz], axis=1).ravel()
        idx = []
        for i in range(len(fx) - 1):
            idx += [i, i + 1, -1]

        def mesh():
            bp, bi = box_lines(fx.min(), fx.max(), fy.min(), fy.max(), fz.min(), fz.max())
            return x3d_text([(pts, None, (0.2, 0.4, 0.8), 1.0, idx), (bp, None, (0.4, 0.4, 0.4), 1.0, bi)], axes_tag(opts, [(fx.min(), fx.max()), (fy.min(), fy.max()), (fz.min(), fz.max())]))
        return mk_gfx(build, opts, 1.0, mesh)
    (u, ua, ub), (v, va, vb) = sl
    n = 60
    U, V = np.meshgrid(np.linspace(fl(ua), fl(ub), n), np.linspace(fl(va), fl(vb), n))
    fn = [sp.lambdify([u, v], sp.sympify(c), 'numpy') for c in f]
    with np.errstate(all='ignore'):
        X, Y, Z = [np.broadcast_to(np.asarray(g(U, V), dtype=float), U.shape).copy() for g in fn]

    def build(fig):
        ax = fig.add_subplot(111, projection='3d')
        ax.plot_surface(X, Y, Z, color=(0.55, 0.65, 0.9), rstride=1, cstride=1, linewidth=0, antialiased=True)
        wl_box(ax, (1, 1, 1))

    def mesh():
        ny, nx = Z.shape
        pts = np.stack([X, Y, Z], axis=-1).reshape(-1, 3)
        idx = np.arange(ny * nx).reshape(ny, nx)
        a_, b_, c_, d_ = idx[:-1, :-1].ravel(), idx[:-1, 1:].ravel(), idx[1:, 1:].ravel(), idx[1:, :-1].ravel()
        tri = np.stack([a_, b_, c_, -np.ones_like(a_), a_, c_, d_, -np.ones_like(a_)], axis=1).ravel().tolist()
        bp, bi = box_lines(np.nanmin(X), np.nanmax(X), np.nanmin(Y), np.nanmax(Y), np.nanmin(Z), np.nanmax(Z))
        return x3d_text([(np.nan_to_num(pts).ravel(), tri, (0.55, 0.65, 0.9), 1.0, None), (bp, None, (0.4, 0.4, 0.4), 1.0, bi)], axes_tag(opts, [(np.nanmin(X), np.nanmax(X)), (np.nanmin(Y), np.nanmax(Y)), (np.nanmin(Z), np.nanmax(Z))]))
    return mk_gfx(build, opts, 1.0, mesh)


@func('ListPlot3D')
def f_listplot3d(data, *a):
    _, opts = split_opts(a)
    arr = np.array([[fl(v) for v in r] for r in data]) if data and not isinstance(data[0][0], list) else None
    if arr is not None:
        ny, nx = arr.shape
        X, Y = np.meshgrid(np.arange(1, nx + 1), np.arange(1, ny + 1))
        Z = arr
    else:
        pts = np.array([[fl(v) for v in p] for p in data])
        from scipy.interpolate import griddata
        gx, gy = np.meshgrid(np.linspace(pts[:, 0].min(), pts[:, 0].max(), 50), np.linspace(pts[:, 1].min(), pts[:, 1].max(), 50))
        X, Y, Z = gx, gy, griddata(pts[:, :2], pts[:, 2], (gx, gy), method='linear')

    def build(fig):
        ax = fig.add_subplot(111, projection='3d')
        ax.plot_surface(X, Y, np.ma.masked_invalid(Z), cmap='viridis', linewidth=0)
        wl_box(ax, (1, 1, 0.6))

    def mesh():
        ny, nx = Z.shape
        pts = np.stack([X, Y, Z], axis=-1).reshape(-1, 3)
        idx = np.arange(ny * nx).reshape(ny, nx)
        a_, b_, c_, d_ = idx[:-1, :-1].ravel(), idx[:-1, 1:].ravel(), idx[1:, 1:].ravel(), idx[1:, :-1].ravel()
        tri = np.stack([a_, b_, c_, -np.ones_like(a_), a_, c_, d_, -np.ones_like(a_)], axis=1).ravel().tolist()
        t = np.clip((np.nan_to_num(pts[:, 2]) - np.nanmin(Z)) / (np.nanmax(Z) - np.nanmin(Z) + 1e-30), 0, 1)
        col = plt.get_cmap('viridis')(t)[:, :3].ravel()
        bp, bi = box_lines(np.nanmin(X), np.nanmax(X), np.nanmin(Y), np.nanmax(Y), np.nanmin(Z), np.nanmax(Z))
        return x3d_text([(np.nan_to_num(pts).ravel(), tri, (0.6, 0.6, 0.6), 1.0, None, col), (bp, None, (0.4, 0.4, 0.4), 1.0, bi)], axes_tag(opts, [(np.nanmin(X), np.nanmax(X)), (np.nanmin(Y), np.nanmax(Y)), (np.nanmin(Z), np.nanmax(Z))]))
    return mk_gfx(build, opts, 1.0, mesh)


@func('Histogram')
def f_histogram(data, *a):
    pos, opts = split_opts(a)
    bins = pos[0] if pos else 'auto'
    vals = [fl(v) for v in data]

    def build(fig):
        ax = fig.add_subplot(111)
        b = 'auto'
        if isinstance(bins, list):
            b = [fl(v) for v in bins] if len(bins) > 2 else np.arange(fl(bins[0]), fl(bins[1]) + 1e-9, fl(bins[2]) if len(bins) > 2 else 1)
        elif isinstance(bins, (sp.Basic, int)):
            b = int(bins)
        ax.hist(vals, bins=b, color=PALETTE[0], edgecolor='white')
        style_axes(ax, opts)
    return mk_gfx(build, opts, 0.62)


@func('BarChart')
def f_barchart(data, *a):
    _, opts = split_opts(a)
    ys = [fl(v) if not isinstance(v, Around) else fl(v.v) for v in data]
    ch = opts.get('ChartLabels')

    def build(fig):
        ax = fig.add_subplot(111)
        ax.bar(range(1, len(ys) + 1), ys, color=PALETTE[0])
        if isinstance(ch, list):
            ax.set_xticks(range(1, len(ys) + 1))
            ax.set_xticklabels([label_text(c) for c in ch])
        style_axes(ax, opts)
    return mk_gfx(build, opts, 0.62)


@func('PieChart')
def f_piechart(data, *a):
    _, opts = split_opts(a)

    def build(fig):
        ax = fig.add_subplot(111)
        ax.pie([fl(v) for v in data], colors=PALETTE)
    return mk_gfx(build, opts, 0.8)


@func('ArrayPlot', 'MatrixPlot')
def f_arrayplot(m, *a):
    _, opts = split_opts(a)
    arr = np.array([[fl(v) for v in r] for r in m])

    def build(fig):
        ax = fig.add_subplot(111)
        ax.imshow(arr, cmap='gray_r' if opts.get('ColorFunction') in (None, 'GrayTones') else CMAPS.get(opts.get('ColorFunction'), plt.get_cmap('viridis')))
    return mk_gfx(build, opts, 0.8)


@func('ListContourPlot', 'ListDensityPlot')
def f_listcontour(m, *a):
    _, opts = split_opts(a)
    arr = np.array([[fl(v) for v in r] for r in m])

    def build(fig):
        ax = fig.add_subplot(111)
        c = ax.contourf(arr, 20, cmap=CMAPS.get(opts.get('ColorFunction'), plt.get_cmap('viridis')))
        fig.colorbar(c, ax=ax)
    return mk_gfx(build, opts, 0.8)


@held('VectorPlot', 'StreamPlot')
def h_vectorplot(args, env):
    return None


def mk_vector(stream):
    def h(args, env):
        env = specs_env(args[1:3], env)
        f = ev(args[0], env)
        xs, ys = ev(args[1], env), ev(args[2], env)
        _, opts = split_opts([ev(a, env) for a in args[3:]])
        X, Y = np.meshgrid(np.linspace(fl(xs[1]), fl(xs[2]), 30 if stream else 18), np.linspace(fl(ys[1]), fl(ys[2]), 30 if stream else 18))
        fu = sp.lambdify([xs[0], ys[0]], sp.sympify(f[0]), 'numpy')
        fv = sp.lambdify([xs[0], ys[0]], sp.sympify(f[1]), 'numpy')
        U = np.broadcast_to(np.asarray(fu(X, Y), dtype=float), X.shape)
        V = np.broadcast_to(np.asarray(fv(X, Y), dtype=float), X.shape)

        def build(fig):
            ax = fig.add_subplot(111)
            if stream:
                ax.streamplot(X, Y, U, V, color=PALETTE[0], linewidth=1)
            else:
                ax.quiver(X, Y, U, V, color=PALETTE[0])
            ax.set_aspect('equal')
            style_axes(ax, opts)
        return mk_gfx(build, opts, 0.8)
    return h


HELD['VectorPlot'] = mk_vector(False)
HELD['StreamPlot'] = mk_vector(True)


@held('RegionPlot')
def h_regionplot(args, env):
    env = specs_env(args[1:3], env)
    xs, ys = ev(args[1], env), ev(args[2], env)
    cond = args[0]
    _, opts = split_opts([ev(a, env) for a in args[3:]])
    X, Y = np.meshgrid(np.linspace(fl(xs[1]), fl(xs[2]), 200), np.linspace(fl(ys[1]), fl(ys[2]), 200))
    Z = np.zeros(X.shape)
    for i in range(X.shape[0]):
        for j in range(0, X.shape[1], 1):
            pass
    e = Env(env)
    xv, yv = xs[0], ys[0]
    rel = ev(cond, env)
    fnc = sp.lambdify([xv, yv], rel, 'numpy') if isinstance(rel, sp.Basic) and not isinstance(rel, (sp.logic.boolalg.BooleanTrue, sp.logic.boolalg.BooleanFalse)) else None
    try:
        Z = np.asarray(sp.lambdify([xv, yv], sp.Piecewise((1, rel), (0, True)), 'numpy')(X, Y), dtype=float)
    except Exception:
        Z = np.zeros(X.shape)

    def build(fig):
        ax = fig.add_subplot(111)
        ax.contourf(X, Y, Z, levels=[0.5, 1.5], colors=[PALETTE[0]], alpha=0.6)
        ax.contour(X, Y, Z, levels=[0.5], colors=['k'], linewidths=0.8)
        style_axes(ax, opts)
    return mk_gfx(build, opts, 0.8)
