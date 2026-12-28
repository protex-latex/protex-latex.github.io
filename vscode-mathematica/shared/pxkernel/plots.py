# -*- coding: utf-8 -*-
"""図 (Plot, Plot3D, ContourPlot3D ...)・書き出し (Export)・Manipulate / Animate。matplotlib を使う。"""
import os, io, math, base64
import numpy as np
import sympy as sp
import matplotlib
matplotlib.use('Agg')
import matplotlib.pyplot as plt
from matplotlib.colors import LinearSegmentedColormap
from core import *
import core
from builtins_wl import *
import builtins_wl

TEMPMAP = LinearSegmentedColormap.from_list('TemperatureMap', [(0, '#2f55ff'), (0.3, '#7f9bff'), (0.48, '#eef2ff'), (0.55, '#ffffff'), (0.7, '#ffe36a'), (0.85, '#ff9a1f'), (1, '#e3231b')])
CMAPS = {'TemperatureMap': TEMPMAP, 'Rainbow': plt.get_cmap('gist_rainbow'), 'SunsetColors': plt.get_cmap('YlOrRd'), 'BlueGreenYellow': plt.get_cmap('viridis'),
         'DeepSeaColors': plt.get_cmap('GnBu'), 'GrayTones': plt.get_cmap('gray'), 'ThermometerColors': plt.get_cmap('coolwarm'), 'Pastel': plt.get_cmap('Pastel1')}
PALETTE = ['#5e81b5', '#e19c24', '#8fb032', '#eb6235', '#8778b3', '#c56e1a', '#5d9ec7', '#ffbf00', '#a5609d', '#929600']


def optdict(vals):
    o = {}
    for v in vals:
        if isinstance(v, Rule):
            o[wl(v.l).strip('"') if not isinstance(v.l, str) else v.l] = v.r
    return o


def split_opts(args):
    pos = [a for a in args if not isinstance(a, Rule)]
    return pos, optdict([a for a in args if isinstance(a, Rule)])


def find_font(opts):
    base = opts.get('BaseStyle')
    fam = None
    for r in (base if isinstance(base, list) else [base]):
        if isinstance(r, Rule) and getattr(r.l, 'name', r.l) == 'FontFamily':
            fam = r.r
    for k in ('LabelStyle', 'TicksStyle'):
        v = opts.get(k)
        for r in (v if isinstance(v, list) else [v]):
            if isinstance(r, Rule) and getattr(r.l, 'name', r.l) == 'FontFamily':
                fam = r.r
    size = 11
    for r in (base if isinstance(base, list) else [base]):
        if isinstance(r, Rule) and getattr(r.l, 'name', r.l) == 'FontSize':
            size = float(r.r)
    return fam, size


def apply_font(opts):
    fam, size = find_font(opts)
    rc = matplotlib.rcParams
    if fam:
        rc['font.family'] = [fam, 'DejaVu Serif']
        rc['mathtext.fontset'] = 'stix' if 'Times' in fam or 'Serif' in fam else 'dejavusans'
    else:
        rc['font.family'] = ['Times New Roman', 'DejaVu Serif']
        rc['mathtext.fontset'] = 'stix'
    rc['font.size'] = size
    return fam, size


def label_text(x):
    if isinstance(x, Styled):
        t = label_text(x.obj)
        return '$' + t + '$' if 'Italic' in x.opts and not t.startswith('$') and len(t) <= 3 else t
    if isinstance(x, str):
        return x
    if isinstance(x, sp.Basic):
        return '$' + sp.latex(x) + '$'
    return wl(x)


@func('Style')
def f_style(x, *a):
    return Styled(x, [t if isinstance(t, str) else t for t in a])


@func('Rotate', 'Text')
def f_text(x, *a):
    return x


def fig_size(opts, aspect):
    w = opts.get('ImageSize')
    if isinstance(w, list):
        w = w[0]
    try:
        w = float(sp.N(w))
    except Exception:
        w = 360.0
    return w, w * aspect


def new_fig(opts, aspect=0.62):
    apply_font(opts)
    w, h = fig_size(opts, aspect)
    fig = plt.figure(figsize=(w / 72, h / 72))
    return fig, w


def to_bytes(fig, fmt, dpi=110):
    buf = io.BytesIO()
    kw = {'format': fmt}
    if fmt in ('png', 'jpg', 'jpeg'):
        kw['dpi'] = dpi
    if fmt == 'pdf':
        matplotlib.rcParams['pdf.fonttype'] = 42
    fig.savefig(buf, bbox_inches='tight', pad_inches=0.08, **kw) if fmt != 'pdf' else fig.savefig(buf, bbox_inches='tight', pad_inches=0.08, **kw)
    plt.close(fig)
    return buf.getvalue()


def color_of(c, i):
    if isinstance(c, tuple):
        return c
    return PALETTE[i % len(PALETTE)]


def mk_gfx(build, opts, aspect, mesh=None):
    def draw(fmt='png', dpi=110):
        fig, w = new_fig(opts, aspect)
        build(fig)
        return to_bytes(fig, fmt, dpi)
    g = Gfx(draw, mesh, 360)
    g.build = build
    g.opts = opts
    g.aspect = aspect
    return g


def numeric_fn(expr, var):
    f = sp.lambdify(var, expr, [dict(builtins_wl.INTERPS, Heaviside=lambda x: np.heaviside(x, 0.5)), 'numpy'])

    def g(x):
        try:
            r = f(x)
            return np.broadcast_to(np.asarray(r, dtype=float), np.shape(x)).copy()
        except Exception:
            out = []
            for xv in np.atleast_1d(x):
                try:
                    out.append(float(sp.N(expr.subs(var, float(xv)))))
                except Exception:
                    out.append(np.nan)
            return np.array(out)
    return g


def range_of(opts, key, default):
    v = opts.get(key)
    if isinstance(v, list) and len(v) == 2 and not isinstance(v[0], list):
        return [float(sp.N(v[0])), float(sp.N(v[1]))] if key == 'PlotRange' and False else v
    return default


def style_axes(ax, opts, three=False):
    al = opts.get('AxesLabel')
    if isinstance(al, list):
        ax.set_xlabel(label_text(al[0]))
        if len(al) > 1:
            (ax.set_zlabel if False else ax.set_ylabel)(label_text(al[1]))
    pl = opts.get('PlotLabel')
    if pl is not None:
        ax.set_title(label_text(pl))
    if opts.get('GridLines') not in (None, 'None'):
        ax.grid(True, alpha=0.3)


def yrange(opts):
    pr = opts.get('PlotRange')
    if isinstance(pr, list):
        if len(pr) == 2 and isinstance(pr[0], list):
            return [float(sp.N(v)) for v in pr[1]] if isinstance(pr[1], list) else None
        if len(pr) == 2 and not isinstance(pr[0], list):
            return [float(sp.N(pr[0])), float(sp.N(pr[1]))]
    return None


def specs_env(specs, env):
    e = Env(env)
    for s in specs:
        if s[0] == 'list' and s[1] and s[1][0][0] == 'sym':
            e.d[s[1][0][1]] = sp.Symbol(s[1][0][1])
    return e


@held('Plot', 'LogPlot')
def h_plot(args, env):
    e = specs_env(args[1:2], env)
    spec = ev(args[1], e)
    opts = optdict([ev(a, e) for a in args[2:]])
    return plot2d(ev(args[0], e), spec, opts)


def plot2d(f, spec, opts):
    var, a, b = spec[0], float(sp.N(spec[1])), float(sp.N(spec[2]))
    fl = f if isinstance(f, list) else [f]
    x = np.linspace(a, b, 600)
    ys = [numeric_fn(sp.sympify(e), var)(x) for e in fl]
    styles = opts.get('PlotStyle')
    leg = opts.get('PlotLegends')

    def build(fig):
        ax = fig.add_subplot(111)
        for i, y in enumerate(ys):
            st = (styles[i] if isinstance(styles, list) and i < len(styles) else styles) if styles else None
            ax.plot(x, y, color=color_of(st, i), lw=1.6, label=wl(fl[i]) if leg else None)
        yr = yrange(opts)
        if yr:
            ax.set_ylim(yr)
        ax.set_xlim(a, b)
        style_axes(ax, opts)
        if opts.get('Frame') is True:
            pass
        if leg:
            ax.legend(frameon=False)
    return mk_gfx(build, opts, 0.62)


@held('ParametricPlot')
def h_paramplot(args, env):
    env = specs_env(args[1:2], env)
    f = ev(args[0], env)
    spec = ev(args[1], env)
    _, opts = split_opts([ev(a, env) for a in args[2:]])
    t = np.linspace(float(sp.N(spec[1])), float(sp.N(spec[2])), 600)
    fx, fy = numeric_fn(f[0], spec[0])(t), numeric_fn(f[1], spec[0])(t)

    def build(fig):
        ax = fig.add_subplot(111)
        ax.plot(fx, fy, color=PALETTE[0], lw=1.6)
        ax.set_aspect('equal', adjustable='datalim')
        style_axes(ax, opts)
    return mk_gfx(build, opts, 0.8)


def data_xy(d):
    if d and isinstance(d[0], list):
        return [float(sp.N(p[0])) for p in d], [p[1] for p in d]
    return list(range(1, len(d) + 1)), list(d)


@func('ListPlot', 'ListLinePlot')
def f_listplot(data, *a):
    _, opts = split_opts(a)
    joined = opts.get('Joined') is True
    series = data if data and isinstance(data[0], list) and data[0] and isinstance(data[0][0], list) else [data]

    def build(fig):
        ax = fig.add_subplot(111)
        for i, d in enumerate(series):
            xs, ys = data_xy(d)
            if any(isinstance(y, Around) for y in ys):
                ax.errorbar(xs, [float(sp.N(y.v)) for y in ys], yerr=[float(sp.N(y.e)) for y in ys], fmt='o', ms=4, color=PALETTE[i % 10], capsize=2)
            else:
                yv = [float(sp.N(y)) for y in ys]
                if joined:
                    ax.plot(xs, yv, color=PALETTE[i % 10], lw=1.6)
                else:
                    ax.plot(xs, yv, 'o', ms=4, color=PALETTE[i % 10])
        yr = yrange(opts)
        if yr:
            ax.set_ylim(yr)
        style_axes(ax, opts)
    return mk_gfx(build, opts, 0.62)


FUNCS['ListLinePlot'] = lambda data, *a: f_listplot(data, Rule('Joined', True), *a)


@held('ContourPlot', 'DensityPlot')
def h_contour(args, env):
    env = specs_env(args[1:3], env)
    f = ev(args[0], env)
    xs, ys = ev(args[1], env), ev(args[2], env)
    _, opts = split_opts([ev(a, env) for a in args[3:]])
    X = np.linspace(float(sp.N(xs[1])), float(sp.N(xs[2])), 120)
    Y = np.linspace(float(sp.N(ys[1])), float(sp.N(ys[2])), 120)
    XX, YY = np.meshgrid(X, Y)
    if isinstance(f, sp.Equality):
        f = f.lhs - f.rhs
    fn = sp.lambdify([xs[0], ys[0]], f, 'numpy')
    Z = np.broadcast_to(np.asarray(fn(XX, YY), dtype=float), XX.shape)

    def build(fig):
        ax = fig.add_subplot(111)
        cm = CMAPS.get(opts.get('ColorFunction'), plt.get_cmap('viridis'))
        c = ax.contourf(XX, YY, Z, 20, cmap=cm)
        fig.colorbar(c, ax=ax)
        ax.set_xlabel(wl(xs[0]))
        ax.set_ylabel(wl(ys[0]))
        style_axes(ax, opts)
    return mk_gfx(build, opts, 0.8)


# ---------------------------------------------------------------- 3D (回せる X3D と、書き出し用の matplotlib)
def axes_tag(opts, rng):
    al = opts.get('AxesLabel')
    names = [plain_label(a) for a in al] if isinstance(al, list) else ['x', 'y', 'z']
    names += [''] * (3 - len(names))
    tk = opts.get('Ticks')
    ticks = []
    for k in range(3):
        if isinstance(tk, list) and len(tk) == 3 and isinstance(tk[k], list):
            ticks.append([float(sp.N(v if not isinstance(v, list) else v[0])) for v in tk[k]])
        else:
            ticks.append(tick_values(rng[k][0], rng[k][1], 5))
    fam, _ = find_font(opts)
    return "<PXAxes names='%s' x='%s' y='%s' z='%s' font='%s'/>" % ('|'.join(names[:3]), ' '.join('%g' % v for v in ticks[0]), ' '.join('%g' % v for v in ticks[1]), ' '.join('%g' % v for v in ticks[2]), fam or '')


def plain_label(a):
    if isinstance(a, Styled):
        return plain_label(a.obj)
    return a if isinstance(a, str) else ('rho' if False else wl(a))


def x3d_text(shapes, axes=''):
    # shapes の要素: (点, 面, 色, 不透明度, 線, 頂点ごとの色 (省略可))
    out = ['<X3D><Scene>' + axes]
    for sh in shapes:
        pts, tris, color, alpha, lines = sh[:5]
        vcol = sh[5] if len(sh) > 5 else None
        out.append('<Shape><Appearance><Material diffuseColor=\'%.4f %.4f %.4f\' transparency=\'%.3f\'/></Appearance>' % (color[0], color[1], color[2], 1 - alpha))
        if lines:
            out.append('<IndexedLineSet coordIndex=\'%s\'><Coordinate point=\'%s\'/></IndexedLineSet>' % (' '.join(map(str, lines)), ' '.join('%.5g' % v for v in pts)))
        else:
            colt = ("<Color color='%s'/>" % ' '.join('%.3f' % v for v in vcol)) if vcol is not None else ''
            out.append("<IndexedFaceSet coordIndex='%s'><Coordinate point='%s'/>%s</IndexedFaceSet>" % (' '.join(map(str, tris)), ' '.join('%.5g' % v for v in pts), colt))
        out.append('</Shape>')
    out.append('</Scene></X3D>')
    return ''.join(out)


def box_lines(x0, x1, y0, y1, z0, z1):
    pts = []
    for z in (z0, z1):
        for y in (y0, y1):
            for x in (x0, x1):
                pts += [x, y, z]
    idx = [0, 1, -1, 2, 3, -1, 4, 5, -1, 6, 7, -1, 0, 2, -1, 1, 3, -1, 4, 6, -1, 5, 7, -1, 0, 4, -1, 1, 5, -1, 2, 6, -1, 3, 7, -1]
    return pts, idx


def tick_values(a, b, n=6):
    span = b - a
    raw = span / n
    mag = 10 ** math.floor(math.log10(raw))
    step = min((s * mag for s in (1, 2, 2.5, 5, 10) if s * mag >= raw), default=mag)
    t = math.ceil(a / step - 1e-9) * step
    out = []
    while t <= b + 1e-9:
        out.append(round(t, 10))
        t += step
    return out


def surface_x3d(X, Y, Z, zr, cmap, zrange_color):
    """曲面を、頂点ごとに色をつけた 1 つの面にする (なめらかなグラデーション)"""
    ny, nx = Z.shape
    pts = np.stack([X, Y, Z], axis=-1).reshape(-1, 3)
    idx = np.arange(ny * nx).reshape(ny, nx)
    a, b, c, d = idx[:-1, :-1].ravel(), idx[:-1, 1:].ravel(), idx[1:, 1:].ravel(), idx[1:, :-1].ravel()
    ok = np.isfinite(Z.ravel()[a]) & np.isfinite(Z.ravel()[b]) & np.isfinite(Z.ravel()[c]) & np.isfinite(Z.ravel()[d])
    a, b, c, d = a[ok], b[ok], c[ok], d[ok]
    tri = np.stack([a, b, c, -np.ones_like(a), a, c, d, -np.ones_like(a)], axis=1).ravel().tolist()
    zlo, zhi = zrange_color
    t = np.clip((np.nan_to_num(pts[:, 2], nan=zlo) - zlo) / (zhi - zlo + 1e-30), 0, 1)
    if cmap is not None:
        col = cmap(t)[:, :3]
    else:
        col = np.stack([0.45 + 0.2 * t, 0.6 + 0.15 * t, 0.9 - 0.1 * t], axis=1)
    P = np.nan_to_num(pts, nan=0).ravel()
    return [(P, tri, (0.7, 0.7, 0.7), 1.0, None, col.ravel())]

@held('Plot3D')
def h_plot3d(args, env):
    env = specs_env(args[1:3], env)
    f = ev(args[0], env)
    xs, ys = ev(args[1], env), ev(args[2], env)
    _, opts = split_opts([ev(a, env) for a in args[3:]])
    n = int(sp.N(opts.get('PlotPoints', 60))) if not isinstance(opts.get('PlotPoints'), list) else int(sp.N(opts['PlotPoints'][0]))
    n = max(20, min(n, 120))
    x0, x1, y0, y1 = [float(sp.N(v)) for v in (xs[1], xs[2], ys[1], ys[2])]
    X, Y = np.meshgrid(np.linspace(x0, x1, n), np.linspace(y0, y1, n))
    fn = sp.lambdify([xs[0], ys[0]], f, 'numpy')
    with np.errstate(all='ignore'):
        Z = np.broadcast_to(np.asarray(fn(X, Y), dtype=float), X.shape).copy()
    pr = opts.get('PlotRange')
    zr = None
    if isinstance(pr, list):
        if len(pr) == 3 and isinstance(pr[2], list):
            zr = [float(sp.N(v)) for v in pr[2]]
            x0, x1 = float(sp.N(pr[0][0])), float(sp.N(pr[0][1]))
            y0, y1 = float(sp.N(pr[1][0])), float(sp.N(pr[1][1]))
        elif len(pr) == 2 and not isinstance(pr[0], list):
            zr = [float(sp.N(pr[0])), float(sp.N(pr[1]))]
    if zr is None:
        zr = [float(np.nanmin(Z)), float(np.nanmax(Z))]
    Zc = Z.copy()
    if opts.get('ClippingStyle') in ('None',):
        Zc[(Z > zr[1]) | (Z < zr[0])] = np.nan
    else:
        Zc = np.clip(Z, zr[0], zr[1])
    cf = opts.get('ColorFunction')
    cmap = CMAPS.get(cf) if isinstance(cf, str) else None
    if opts.get('ColorFunctionScaling') is False:
        crange = (zr[0], zr[1])
    else:
        crange = (float(np.nanmin(Zc)), float(np.nanmax(Zc))) if np.isfinite(Zc).any() else (zr[0], zr[1])
    def mesh():
        shapes = surface_x3d(X, Y, Zc, zr, cmap, crange)
        bp, bi = box_lines(x0, x1, y0, y1, zr[0], zr[1])
        shapes.append((bp, None, (0.2, 0.2, 0.2), 1.0, bi))
        return x3d_text(shapes, axes_tag(opts, [(x0, x1), (y0, y1), (zr[0], zr[1])]))

    def build(fig):
        ax = fig.add_subplot(111, projection='3d')
        Zp = np.ma.masked_invalid(Zc)
        norm = plt.Normalize(crange[0], crange[1])
        cm = cmap or plt.get_cmap('Blues')
        ax.plot_surface(X, Y, Zp, facecolors=cm(norm(np.nan_to_num(Zc, nan=crange[0]))), rstride=1, cstride=1, linewidth=0, antialiased=True, shade=False)
        ax.set_xlim(x0, x1)
        ax.set_ylim(y0, y1)
        ax.set_zlim(zr[0], zr[1])
        al = opts.get('AxesLabel')
        if isinstance(al, list):
            ax.set_xlabel(label_text(al[0]))
            ax.set_ylabel(label_text(al[1]))
            if len(al) > 2:
                ax.set_zlabel(label_text(al[2]))
        tk = opts.get('Ticks')
        if isinstance(tk, list) and len(tk) == 3:
            ax.set_xticks([float(sp.N(v)) for v in tk[0]])
            ax.set_yticks([float(sp.N(v)) for v in tk[1]])
            ax.set_zticks([float(sp.N(v)) for v in tk[2]])
        wl_box(ax, (1, 1, 0.5))
    return mk_gfx(build, opts, 0.77, mesh)


@held('ContourPlot3D')
def h_contour3d(args, env):
    env = specs_env(args[1:4], env)
    f = ev(args[0], env)
    xs, ys, zs = ev(args[1], env), ev(args[2], env), ev(args[3], env)
    _, opts = split_opts([ev(a, env) for a in args[4:]])
    try:
        from skimage import measure
    except Exception:
        raise WLError('ContourPlot3D には scikit-image が必要です (pip install scikit-image)')
    n = int(sp.N(opts.get('PlotPoints', 50))) if not isinstance(opts.get('PlotPoints'), list) else 50
    n = max(24, min(n, 90))
    lo = [float(sp.N(v[1])) for v in (xs, ys, zs)]
    hi = [float(sp.N(v[2])) for v in (xs, ys, zs)]
    ax_ = [np.linspace(lo[i], hi[i], n) for i in range(3)]
    X, Y, Z = np.meshgrid(*ax_, indexing='ij')
    if isinstance(f, sp.Equality):
        lev_default = [float(sp.N(f.rhs))]
        f = f.lhs
    else:
        lev_default = None
    fn = sp.lambdify([xs[0], ys[0], zs[0]], f, 'numpy')
    with np.errstate(all='ignore'):
        V = np.broadcast_to(np.asarray(fn(X, Y, Z), dtype=float), X.shape)
    cs = opts.get('Contours')
    levels = [float(sp.N(c)) for c in cs] if isinstance(cs, list) else (lev_default or [float(np.nanmax(V)) * 0.5])
    cstyle = opts.get('ContourStyle')
    surfs = []
    spacing = [(hi[i] - lo[i]) / (n - 1) for i in range(3)]
    for k, lv in enumerate(levels):
        try:
            verts, faces, _, _ = measure.marching_cubes(V, lv, spacing=spacing)
        except Exception:
            continue
        verts = verts + np.array(lo)
        st = cstyle[k] if isinstance(cstyle, list) and k < len(cstyle) else None
        col, alpha = style_color(st, k, len(levels))
        surfs.append((verts, faces, col, alpha))
    shapes = []
    for verts, faces, col, alpha in surfs:
        idx = []
        for t in faces:
            idx += [int(t[0]), int(t[1]), int(t[2]), -1]
        shapes.append((verts.ravel(), idx, col, alpha, None))
    bp, bi = box_lines(lo[0], hi[0], lo[1], hi[1], lo[2], hi[2])
    shapes.append((bp, None, (0.2, 0.2, 0.2), 1.0, bi))
    mesh = x3d_text(shapes, axes_tag(opts, [(lo[0], hi[0]), (lo[1], hi[1]), (lo[2], hi[2])]))

    def build(fig):
        ax = fig.add_subplot(111, projection='3d')
        for verts, faces, col, alpha in reversed(surfs):
            ax.plot_trisurf(verts[:, 0], verts[:, 1], faces, verts[:, 2], color=col, alpha=alpha, linewidth=0, antialiased=True, shade=True)
        ax.set_xlim(lo[0], hi[0])
        ax.set_ylim(lo[1], hi[1])
        ax.set_zlim(lo[2], hi[2])
        al = opts.get('AxesLabel')
        if isinstance(al, list):
            ax.set_xlabel(label_text(al[0]))
            ax.set_ylabel(label_text(al[1]))
            ax.set_zlabel(label_text(al[2]))
        tk = opts.get('Ticks')
        if isinstance(tk, list) and len(tk) == 3:
            ax.set_xticks([float(sp.N(v)) for v in tk[0]])
            ax.set_yticks([float(sp.N(v)) for v in tk[1]])
            ax.set_zticks([float(sp.N(v)) for v in tk[2]])
        wl_box(ax, (1, 1, 1))
    g = mk_gfx(build, opts, 1.0, mesh)
    return g


def style_color(st, k, n):
    col, alpha = None, 1.0
    for s in (st if isinstance(st, list) else [st]):
        if isinstance(s, tuple):
            col = s
        elif isinstance(s, Rule):
            pass
        elif isinstance(s, Styled):
            pass
    if col is None:
        t = (k + 1) / (n + 1)
        col = (0.2 + 0.2 * t, 0.45 + 0.2 * t, 0.9)
    return col, alpha


@func('RGBColor')
def f_rgb(r, g, b, a=None):
    return (float(sp.N(r)), float(sp.N(g)), float(sp.N(b)))


@func('Opacity')
def f_opacity(a, *c):
    return ('opacity', float(sp.N(a)))


@func('Directive')
def f_directive(*a):
    col = None
    op = 1.0
    for x in a:
        if isinstance(x, tuple) and len(x) == 3:
            col = x
        if isinstance(x, tuple) and len(x) == 2 and x[0] == 'opacity':
            op = x[1]
    return DirectiveVal(col, op)


class DirectiveVal(tuple):
    def __new__(cls, col, op):
        o = super().__new__(cls, col or (0.3, 0.5, 0.9))
        o.alpha = op
        return o


def wl_box(ax, aspect):
    ax.view_init(elev=36, azim=-61.5)
    ax.set_box_aspect(aspect)
    for a in (ax.xaxis, ax.yaxis, ax.zaxis):
        a.pane.fill = False
        a.pane.set_edgecolor((0.3, 0.3, 0.3, 1.0))
        a._axinfo['grid']['linewidth'] = 0
        a._axinfo['axisline']['linewidth'] = 0.6
        a._axinfo['tick']['inward_factor'] = 0.0
        a._axinfo['tick']['outward_factor'] = 0.2
    ax.tick_params(labelsize=8, pad=-1)
    ax.grid(False)
    for a in (ax.xaxis, ax.yaxis, ax.zaxis):
        a.pane.set_visible(False)
    x0_, x1_ = ax.get_xlim3d(); y0_, y1_ = ax.get_ylim3d(); z0_, z1_ = ax.get_zlim3d()
    for (u, v) in [((0,0,0),(1,0,0)),((0,1,0),(1,1,0)),((0,0,1),(1,0,1)),((0,1,1),(1,1,1)),((0,0,0),(0,1,0)),((1,0,0),(1,1,0)),((0,0,1),(0,1,1)),((1,0,1),(1,1,1)),((0,0,0),(0,0,1)),((1,0,0),(1,0,1)),((0,1,0),(0,1,1)),((1,1,0),(1,1,1))]:
        ax.plot([x0_ + u[0]*(x1_-x0_), x0_ + v[0]*(x1_-x0_)], [y0_ + u[1]*(y1_-y0_), y0_ + v[1]*(y1_-y0_)], [z0_ + u[2]*(z1_-z0_), z0_ + v[2]*(z1_-z0_)], color='0.35', lw=0.5)


def style_color(st, k, n):  # noqa  (Directive の不透明度も拾う)
    if isinstance(st, DirectiveVal):
        return tuple(st), st.alpha
    if isinstance(st, tuple) and len(st) == 3:
        return st, 1.0
    t = (k + 1) / (n + 1)
    return (0.2 + 0.2 * t, 0.45 + 0.2 * t, 0.9), 0.8


@func('GrayLevel')
def f_gray(g):
    g = float(sp.N(g))
    return (g, g, g)


@func('Hue')
def f_hue(h, *a):
    import colorsys
    return colorsys.hsv_to_rgb(float(sp.N(h)), 1, 1)


# ---------------------------------------------------------------- Rasterize / Export / Show
def render_png(g, dpi=110):
    return g.draw('png', dpi)


@func('Rasterize')
def f_rasterize(g, *a):
    _, opts = split_opts(a)
    dpi = int(sp.N(opts.get('ImageResolution', 110)))
    if isinstance(g, Gfx):
        return Image(g.draw('png', dpi))
    if isinstance(g, Image):
        return g
    raise WLError('Rasterize: 図ではありません')


@func('Show')
def f_show(*a):
    return a[0]


@func('Export')
def f_export(path, obj, *a):
    _, opts = split_opts(a)
    ext = os.path.splitext(path)[1].lower().lstrip('.')
    d = os.path.dirname(path)
    if d:
        os.makedirs(d, exist_ok=True)
    if ext in ('png', 'pdf', 'svg', 'eps', 'jpg', 'jpeg'):
        if isinstance(obj, Image):
            data = obj.png
        else:
            data = obj.draw('jpeg' if ext == 'jpg' else ext, int(sp.N(opts.get('ImageResolution', 110))))
        open(path, 'wb').write(data)
        return path
    if ext == 'gif' or ext == 'apng':
        from PIL import Image as PI
        frames = [PI.open(io.BytesIO(o.png if isinstance(o, Image) else o.draw('png', 110))).convert('P', palette=PI.ADAPTIVE) for o in obj]
        dur = opts.get('DisplayDurations', 0.1)
        dur = float(sp.N(dur[0] if isinstance(dur, list) else dur))
        frames[0].save(path, save_all=True, append_images=frames[1:], duration=int(dur * 1000), loop=0, disposal=2)
        return path
    if ext in ('mp4', 'avi', 'webm', 'mov'):
        import imageio
        fps = opts.get('FrameRate', 12)
        fps = float(sp.N(fps))
        frames = []
        from PIL import Image as PI
        for o in obj:
            im = PI.open(io.BytesIO(o.png if isinstance(o, Image) else o.draw('png', 110))).convert('RGB')
            w, h = im.size
            im = im.crop((0, 0, w - w % 2, h - h % 2))
            frames.append(np.asarray(im))
        h0, w0 = frames[0].shape[:2]
        frames = [f if f.shape[:2] == (h0, w0) else np.asarray(PI.fromarray(f).resize((w0, h0))) for f in frames]
        imageio.mimwrite(path, frames, fps=fps, codec='libx264', quality=8, macro_block_size=1)
        return path
    if ext in ('csv', 'tsv', 'dat', 'txt'):
        sep = '\t' if ext == 'tsv' else ','
        with open(path, 'w', encoding='utf8') as f:
            for r in obj:
                f.write(sep.join(wl(v).strip('"') for v in (r if isinstance(r, list) else [r])) + '\n')
        return path
    if ext in ('json',):
        import json
        open(path, 'w', encoding='utf8').write(json.dumps(obj, default=str))
        return path
    raise WLError('Export: 対応していない形式です: ' + ext)


# ---------------------------------------------------------------- Manipulate / Animate
MANIPS = {}
MANIP_ID = [0]


def frame_of(v):
    if isinstance(v, Gfx):
        if v.mesh:
            return {'kind': 'x3d', 'data': v.mesh}
        return {'kind': 'png', 'data': base64.b64encode(v.draw('png', 110)).decode()}
    if isinstance(v, Image):
        return {'kind': 'png', 'data': base64.b64encode(v.png).decode()}
    return {'kind': 'text', 'data': wl(v)}


def mk_control(spec_ast, env):
    s = ev(spec_ast, env)
    if not isinstance(s, list):
        return None
    if isinstance(s[0], list):
        name, v0, rest = s[0][0], s[0][1], s[1:]
    else:
        name, v0, rest = s[0], None, s[1:]
    nm = name.name
    if len(rest) >= 3 and getattr(rest[-1], 'name', None) == 'Locator':
        lo, hi = rest[0], rest[1]
        init = v0 if isinstance(v0, list) else [(float(sp.N(lo[0])) + float(sp.N(hi[0]))) / 2, (float(sp.N(lo[1])) + float(sp.N(hi[1]))) / 2]
        return {'name': nm, 'kind': 'locator', 'min': [float(sp.N(lo[0])), float(sp.N(lo[1]))], 'max': [float(sp.N(hi[0])), float(sp.N(hi[1]))], 'init': [float(sp.N(init[0])), float(sp.N(init[1]))]}
    if len(rest) >= 3:
        a, b, d = [float(sp.N(x)) for x in rest[:3]]
        return {'name': nm, 'min': a, 'max': b, 'step': d, 'init': float(sp.N(v0)) if v0 is not None else a}
    if len(rest) == 2 and all(isinstance(x, (sp.Basic, int, float)) for x in rest):
        a, b = [float(sp.N(x)) for x in rest]
        return {'name': nm, 'min': a, 'max': b, 'step': (b - a) / 60, 'init': float(sp.N(v0)) if v0 is not None else a}
    if len(rest) == 1 and isinstance(rest[0], list):
        vals = [x if isinstance(x, (bool, str)) else (float(sp.N(x)) if isinstance(x, (sp.Basic, int, float)) else x) for x in rest[0]]
        i0 = v0 if isinstance(v0, (bool, str)) else (float(sp.N(v0)) if v0 is not None else vals[0])
        return {'name': nm, 'values': vals, 'init': i0}
    return None


def manip_start(args, env, play):
    body = args[0]
    specs = [a for a in args[1:] if not (a[0] == 'call' and a[1] in (('sym', 'Rule'),))]
    ctr = [mk_control(s, env) for s in specs]
    if not ctr or any(c is None for c in ctr):
        return ev(body, env)
    MANIP_ID[0] += 1
    i = MANIP_ID[0]
    MANIPS[i] = (body, env, [c['name'] for c in ctr])
    init = [conv_val(c['init']) for c in ctr]
    first = run_manip(i, init)
    emit('manip', json.dumps({'id': i, 'controls': ctr, 'play': play, 'frame': frame_of(first)}))
    return None


def conv_val(v):
    if isinstance(v, bool) or isinstance(v, str) or isinstance(v, sp.Basic):
        return v
    if isinstance(v, list):
        return [conv_val(x) for x in v]
    return sp.Float(v)


def run_manip(i, vals):
    body, env, names = MANIPS[i]
    e = Env(env)
    for n, v in zip(names, vals):
        e.d[n] = conv_val(v)
    return ev(body, e)


import json


@held('Manipulate')
def h_manipulate(args, env):
    return manip_start(args, env, False)


@held('Animate')
def h_animate(args, env):
    return manip_start(args, env, True)


@func('ListAnimate')
def f_listanimate(frames, *a):
    MANIP_ID[0] += 1
    i = MANIP_ID[0]
    MANIPS[i] = (('listidx', frames), GLOBAL, ['i'])
    emit('manip', json.dumps({'id': i, 'controls': [{'name': 'i', 'min': 1.0, 'max': float(len(frames)), 'step': 1.0, 'init': 1.0}], 'play': True, 'frame': frame_of(frames[0])}))
    return None


_ev3 = core.ev


def ev3(n, env):
    if n[0] == 'listidx':
        return n[1][int(sp.N(env.get('i'))) - 1]
    return _ev3(n, env)


core.ev = ev3
builtins_wl.ev = ev3
ev = ev3


def frame_request(a):
    i = int(a['id'])
    if i not in MANIPS:
        return
    r = run_manip(i, a['values'])
    emit('frame', json.dumps({'id': i, 'frame': frame_of(r)}))











