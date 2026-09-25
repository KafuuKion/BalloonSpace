"""RN2-2026-09-25 figures (cm, three states aligned at the knot pair midpoint, nozzle axis down).

  python3 figures_v2.py
figures/v2-vs-B0-L17.png   rows: v2 (this batch, fix round), the previous round's v2 (761a90b) and RN-2026-09-25 B0-L17 (the
                           Q72 base); columns: three states overlaid with
                           body width and height; the deflated, normal and max neck, each with its widths (shoulder,
                           flare middle, u_J, cylinder 50 %, closing top, waist, knot pair) and the centreline lengths
                           (closing, cylinder / neck body, flare, and both neck readings of RN2-V2: the tube, knot -> u_J,
                           and the neck with the flare, knot -> shoulder); readings from measure_v2.py.
figures/v2-overlay.png     v2 three states overlaid (solid) with the previous round's v2 (dashed), and the neck zoom.
"""
import json
import os
import sys

import numpy as np

HERE = os.path.dirname(os.path.abspath(__file__))
BASE = os.path.dirname(HERE)
sys.path.insert(0, HERE)
import matplotlib  # noqa: E402
matplotlib.use('Agg')
import matplotlib.pyplot as plt  # noqa: E402
from matplotlib import font_manager  # noqa: E402

import measure_v2 as MV  # noqa: E402

for f in ('PingFang SC', 'Heiti SC', 'STHeiti', 'Arial Unicode MS', 'Hiragino Sans GB'):
    if any(f == x.name for x in font_manager.fontManager.ttflist):
        plt.rcParams['font.family'] = f
        break
plt.rcParams['axes.unicode_minus'] = False
COL = dict(D='#2e8b57', N='#1f5fbf', M='#c0392b')
CN = dict(D='放气', N='标准', M='极限')


def geometry(path, rule, fd=None):
    A = MV.C.Asset(path)
    jn, levels, waist_top = MV.frame(A, rule, fd)
    secs = dict([('root', ((A.root[0], A.root[0], 0.0), (A.root[1], A.root[1], 0.0)))] + [(nm, MV.section(A, jn, lv)) for nm, lv in levels])
    wl = [MV.section(A, jn, lv) for lv in np.arange(jn['u_r'], waist_top, -1e-4)]
    wl = [s for s in wl if s is not None]
    n = A.loops[0]['count']
    out = {}
    for s, X in (('D', A.D), ('N', A.N), ('M', A.M)):
        k = (X[A.noz['knot'][0]] + X[A.noz['knot'][1]]) / 2
        ax = A.ax
        pp = np.array([-ax[1], ax[0]])

        def loc(P):
            return np.stack([(P - k) @ pp, -(P - k) @ ax], -1) * 100.0   # cm, y up
        B = loc(X[:n])
        st = {nm: tuple(loc(np.array(MV.pts(X, sc)))) for nm, sc in secs.items()}
        widths = [float(np.linalg.norm(np.subtract(*MV.pts(X, sc)))) for sc in wl]
        iw = int(np.argmin(widths))
        st['waist'] = tuple(loc(np.array(MV.pts(X, wl[iw]))))
        st['knot'] = tuple(loc(np.array([X[A.noz['knot'][0]], X[A.noz['knot'][1]]])))
        out[s] = dict(B=np.vstack([B, B[:1]]), st=st)
    return out


def hdim(ax, a, b, text, color, dy=0.0, side='above', fs=8):
    y = 0.5 * (a[1] + b[1]) + dy
    x0, x1 = sorted((a[0], b[0]))
    ax.annotate('', xy=(x0, y), xytext=(x1, y), arrowprops=dict(arrowstyle='<->', color=color, lw=0.8, shrinkA=0, shrinkB=0))
    ax.text(x1 + 0.02 * (ax.get_xlim()[1] - ax.get_xlim()[0]), y, text, color=color, fontsize=fs, va='center', ha='left')


def vdim(ax, x, y0, y1, text, color, fs=8, left=True):
    ax.annotate('', xy=(x, y0), xytext=(x, y1), arrowprops=dict(arrowstyle='<->', color=color, lw=0.8, shrinkA=0, shrinkB=0))
    ax.plot([x - 0.15, x + 0.15], [y0, y0], color=color, lw=0.6)
    ax.plot([x - 0.15, x + 0.15], [y1, y1], color=color, lw=0.6)
    ax.text(x - 0.25 if left else x + 0.25, 0.5 * (y0 + y1), text, color=color, fontsize=fs, va='center',
            ha='right' if left else 'left', rotation=90)


def neck_panel(ax, g, m, s, title, span):
    """one state's neck with dimension lines; span = (x half-range, y top) in cm"""
    q = m['states'][s]
    W, L = q['widths'], q['lengthFromKnot']
    c = COL[s]
    B = g[s]['B']
    ax.plot(B[:, 0], B[:, 1], color=c, lw=1.3)
    ax.fill(B[:, 0], B[:, 1], color=c, alpha=0.06)
    xr, ytop = span
    ax.set_xlim(-xr, xr * 1.9)
    ax.set_ylim(-0.08 * ytop, ytop)
    ax.set_aspect('equal')
    ax.grid(alpha=0.25)
    st = g[s]['st']
    fs = 8
    names = [('shoulder', '肩部'), ('flareMid', 'flare中'), ('top', 'u_J'), ('q50', '圆柱50%' if 'closing' in W else '颈身50%'),
             ('rampTop', '收口上缘')] + ([('closing', '收口顶')] if 'closing' in W else [])
    for nm, lab in names:
        a, b = st[nm]
        if a[1] > ytop * 0.98:
            continue
        ax.plot([a[0], b[0]], [a[1], b[1]], color=c, lw=0.5, ls=':')
        hdim(ax, a, b, f'{lab} {W[nm] / 10:.1f}', c, fs=fs)
    a, b = st['waist']
    hdim(ax, a, b, f'腰 {q["waist"] / 10:.1f}', '#555555', fs=fs)
    a, b = st['knot']
    hdim(ax, a, b, f'结对 {q["knotWidth"] / 10:.1f}', '#555555', dy=-0.03 * ytop, fs=fs)
    # centreline lengths on the left
    ysh = 0.5 * (st['shoulder'][0][1] + st['shoulder'][1][1])
    yJ = 0.5 * (st['top'][0][1] + st['top'][1][1])
    yr = 0.5 * (st['rampTop'][0][1] + st['rampTop'][1][1])
    x1 = -0.62 * xr
    x2 = -0.9 * xr
    if yr < ytop:
        vdim(ax, x1, 0, yr, f'收口 {q["segments"]["closing"] / 10:.1f}', c, fs=fs)
    if yJ < ytop:
        vdim(ax, x1, yr, yJ, f'{"圆柱段" if "closing" in W else "颈身"} {q["segments"]["cylinder"] / 10:.1f}', c, fs=fs)
    if ysh < ytop:
        vdim(ax, x1, yJ, ysh, f'flare {q["segments"]["flare"] / 10:.1f}', c, fs=fs)
        vdim(ax, x2, 0, ysh, f'含flare {q["segments"]["neckToShoulder"] / 10:.1f}', 'k', fs=fs)
    if yJ < ytop:
        vdim(ax, 0.5 * (x1 + x2), 0, yJ, f'颈管 {q["segments"]["neckTube"] / 10:.1f}', '#7a4a00', fs=fs)
    ax.set_title(title, fontsize=10)


def full_panel(ax, g, m, title):
    for s in ('M', 'N', 'D'):
        B = g[s]['B']
        ax.plot(B[:, 0], B[:, 1], color=COL[s], lw=1.2, label=CN[s])
        ax.fill(B[:, 0], B[:, 1], color=COL[s], alpha=0.05)
    ax.set_aspect('equal')
    ax.grid(alpha=0.25)
    ax.set_xlim(-24, 30)
    ax.set_ylim(-2, 68)
    for k_, s in enumerate(('M', 'N', 'D')):
        q = m['states'][s]
        B = g[s]['B']
        top = B[:, 1].max()
        i0, i1 = int(np.argmin(B[:, 0])), int(np.argmax(B[:, 0]))
        y = 0.5 * (B[i0, 1] + B[i1, 1])
        ax.annotate('', xy=(B[i0, 0], y), xytext=(B[i1, 0], y), arrowprops=dict(arrowstyle='<->', color=COL[s], lw=0.8))
        ax.text(0, y + 0.8, f'宽 {q["bodyWidth"] / 10:.1f}', color=COL[s], fontsize=8, ha='center')
        ysh = 0.5 * (g[s]['st']['shoulder'][0][1] + g[s]['st']['shoulder'][1][1])
        x = 22 + 2.6 * k_
        ax.annotate('', xy=(x, ysh), xytext=(x, top), arrowprops=dict(arrowstyle='<->', color=COL[s], lw=0.8))
        ax.plot([B[i1, 0] * 0 + 0.3, x], [top, top], color=COL[s], lw=0.4, ls=':')
        ax.text(x + 0.3, 0.5 * (ysh + top), f'高 {q["bodyHeight"] / 10:.1f}', color=COL[s], fontsize=7, rotation=90, va='center')
    ax.legend(loc='upper left', fontsize=8)
    ax.set_title(title, fontsize=11)
    ax.set_xlabel('cm（结口在原点，高 = 球顶到肩部）', fontsize=8)


def main():
    res = json.load(open(os.path.join(BASE, 'results', 'measurements.json')))
    os.makedirs(os.path.join(BASE, 'figures'), exist_ok=True)
    rows = [('v2', '本轮v2修正（单调flare，逐边逐三角只拉伸）'), ('v2-prev', '上一轮v2（761a90b，核查RN2-V1..V5所指）'),
            ('B0-L17', 'RN-2026-09-25 B0-L17（Q72基准）')]
    fig, axs = plt.subplots(3, 4, figsize=(24, 25.5), gridspec_kw=dict(width_ratios=[1.25, 0.8, 1.0, 1.25]))
    for r, (name, title) in enumerate(rows):
        rule = [ru for n_, _, ru, _ in MV.ASSETS if n_ == name][0]
        g = geometry(MV.asset_path(name), rule, MV.asset_fd(name))
        m = res[name]
        full_panel(axs[r, 0], g, m, f'{title}：三态叠放')
        neck_panel(axs[r, 1], g, m, 'D', f'{name} 放气态颈部', (2.2, 6.0))
        neck_panel(axs[r, 2], g, m, 'N', f'{name} 标准态颈部', (5.5, 11.0))
        neck_panel(axs[r, 3], g, m, 'M', f'{name} 极限态颈部', (8.5, 21.0))
    fig.suptitle('round三态尺寸（cm）：颈长两种读法——颈管 = 结口（结对中点）沿中线到u_J（flare起点）；含flare = 结口到肩部'
                 '（颈圈过渡带上缘，17cm量法）；宽为同一材料截面在各态的宽度', fontsize=13)
    plt.tight_layout(rect=(0, 0, 1, 0.97))
    out = os.path.join(BASE, 'figures', 'v2-vs-B0-L17.png')
    plt.savefig(out, dpi=90)
    plt.close(fig)
    # quick overlay
    fig, axs = plt.subplots(1, 2, figsize=(14, 9), gridspec_kw=dict(width_ratios=[1.2, 1]))
    g = geometry(MV.asset_path('v2'), 'cylneck')
    gp = geometry(MV.asset_path('v2-prev'), 'cylneck', MV.asset_fd('v2-prev'))
    for s in ('M', 'N', 'D'):
        for a in axs:
            a.plot(g[s]['B'][:, 0], g[s]['B'][:, 1], color=COL[s], lw=1.2, label=CN[s] + '（本轮）')
            a.plot(gp[s]['B'][:, 0], gp[s]['B'][:, 1], color=COL[s], lw=0.8, ls='--', alpha=0.7, label=CN[s] + '（上一轮）')
    axs[0].set_xlim(-23, 23)
    axs[0].set_ylim(-1, 67)
    axs[1].set_xlim(-10, 10)
    axs[1].set_ylim(-0.5, 22)
    for a in axs:
        a.set_aspect('equal')
        a.grid(alpha=0.3)
    axs[0].legend(fontsize=8)
    axs[0].set_title('v2三态叠放（cm，结口对齐；虚线为上一轮v2）')
    axs[1].set_title('颈部放大')
    plt.tight_layout()
    plt.savefig(os.path.join(BASE, 'figures', 'v2-overlay.png'), dpi=90)
    print(out)


if __name__ == '__main__':
    main()
