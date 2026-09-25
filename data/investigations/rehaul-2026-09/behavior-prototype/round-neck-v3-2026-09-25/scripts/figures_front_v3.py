"""RN3-2026-09-25: figures of the front model and of the max closing.

  python3 figures_front_v3.py     (after dynamics/render_kin.sh, which copies results/kinematic-*.json)
figures/front-sequences.png   three timelines (rows) x nine instants: outline (cm, knot at the origin), vertices coloured
                              by the front profile F (blue unbulged, red bulged), the front centre (F = 1/2) marked on both
                              sides with its segment, height above the knot, front length over the local bulged diameter
figures/front-timing.png      per timeline: front centre height above the knot, body progress q_b and global progress g
                              (normalised enclosed area) against time; the largest per-vertex turning of the chain per time
figures/closing-variants.png  max closing (knot -> tube) of v3, v2, a v3 variant with c_H 5 and a hemisphere of the tube
                              radius, with the slope bound of the 2D only-stretch rule tan(phi) < sqrt(s^2 - 1)
"""
import json
import math
import os
import sys

import numpy as np

HERE = os.path.dirname(os.path.abspath(__file__))
BASE = os.path.dirname(HERE)
PROTO = os.path.dirname(BASE)
sys.path.insert(0, HERE)
sys.path.insert(0, os.path.join(PROTO, 'candidate-tri-state-reference-ssf-2026-09-23', 'scripts'))
import matplotlib  # noqa: E402
matplotlib.use('Agg')
import matplotlib.pyplot as plt  # noqa: E402
from matplotlib import font_manager  # noqa: E402

for f in ('PingFang SC', 'Heiti SC', 'STHeiti', 'Arial Unicode MS', 'Hiragino Sans GB'):
    if any(f == x.name for x in font_manager.fontManager.ttflist):
        plt.rcParams['font.family'] = f
        break
plt.rcParams['axes.unicode_minus'] = False

LAB = {'a': '(a) 默认', 'b': '(b) 调低', 'c': '(c) 很软'}


def front_sequences():
    d = json.load(open(os.path.join(BASE, 'results', 'kinematic-fronts.json')))
    ck = json.load(open(os.path.join(BASE, 'results', 'kinematic-checks.json')))
    modes = d['modes']
    zeta = np.array(d['zeta'])
    fr0 = d['fronts'][modes[0]]
    ncol = len(fr0)
    fig, axs = plt.subplots(len(modes), ncol, figsize=(3.0 * ncol, 5.6 * len(modes)))
    for r, m in enumerate(modes):
        pf = ck['perFrame'][m]
        for c, f in enumerate(d['fronts'][m]):
            ax = axs[r, c]
            B = np.array(f['B'])
            kn = (B[d['knot'][0]] + B[d['knot'][1]]) / 2
            X = (B - kn) * 100
            ax.fill(X[:, 0], X[:, 1], color='#dfe6f0', zorder=0)
            ax.plot(np.r_[X[:, 0], X[0, 0]], np.r_[X[:, 1], X[0, 1]], 'k-', lw=0.8)
            F = np.array(f['F'])
            ax.scatter(X[:, 0], X[:, 1], c=F, cmap='coolwarm', s=5, vmin=0, vmax=1, zorder=3)
            zf = f['zf']
            txt = []
            k = int(np.argmin(np.abs(np.array(pf['t']) - f['t'])))
            if f.get('parked'):
                txt.append('前沿已停：颈部与过渡段极限，球身充气')
            if f['frontHeight_cm'] is not None and zeta.min() <= zf <= zeta.max():
                pts = []
                for ch in (d['chainA'], d['chainB']):
                    ch = np.array(ch)
                    z = zeta[ch]
                    if z[0] <= zf <= z[-1]:
                        pts.append([np.interp(zf, z, X[ch, 0]), np.interp(zf, z, X[ch, 1])])
                if len(pts) == 2:
                    pts = np.array(pts)
                    ax.plot(pts[:, 0], pts[:, 1], color='#d35400', lw=1.4, ls='--', zorder=4)
                    ax.plot(pts[:, 0], pts[:, 1], 'o', color='#d35400', ms=4, zorder=5)
                txt.append('前沿中心：%s' % f['frontSegment'])
                txt.append('距结口 %.1f cm' % f['frontHeight_cm'])
                ratio = pf['frontLengthOverBulgeDiameter'][k]
                if ratio is not None and pf['frontSegment'][k] in ('颈管', '过渡段', '收口'):
                    txt.append('前沿长/鼓起径 %.1f' % ratio)
            ax.set_title('%s  t=%.2f\nq_b=%.2f  g=%.2f' % (LAB[m], f['t'], f['qb'], pf['g'][k]), fontsize=9)
            ax.text(0.02, 0.98, '\n'.join(txt), transform=ax.transAxes, fontsize=7.5, va='top', color='#d35400')
            ax.set_aspect('equal')
            ax.set_xlim(-22, 22)
            ax.set_ylim(-2, 66)
            ax.grid(alpha=0.2)
            ax.tick_params(labelsize=7)
    fig.suptitle('round v3 前沿序列（运动学示意，不是物理）：颜色为前沿轮廓F（蓝=未鼓，红=已鼓），橙色虚线为前沿中心F=1/2；'
                 't为充气时间，q_b为球身进度（0放气、0.5标准、1极限），g为归一化面积（气量）', fontsize=12)
    plt.tight_layout(rect=(0, 0, 1, 0.97))
    out = os.path.join(BASE, 'figures', 'front-sequences.png')
    plt.savefig(out, dpi=80)
    plt.close(fig)
    # timing
    fig, axs = plt.subplots(2, 3, figsize=(18, 9))
    for c, m in enumerate(modes):
        pf = ck['perFrame'][m]
        t = np.array(pf['t'])
        h = np.array([np.nan if v is None else v for v in pf['frontHeight_cm']])
        ax = axs[0, c]
        ax.plot(t, h, color='#d35400', label='前沿中心距结口（cm，左轴）')
        ax2 = ax.twinx()
        ax2.plot(t, pf['qb'], color='#1f5fbf', label='球身进度 q_b（右轴）')
        ax2.plot(t, pf['g'], color='#2e8b57', ls='--', label='全局进度 g（面积，右轴）')
        ax2.set_ylim(0, 1.02)
        ax.set_title(LAB[m] + '：前沿位置与进度')
        ax.set_xlabel('充气时间 t')
        ax.grid(alpha=0.3)
        h1, l1 = ax.get_legend_handles_labels()
        h2, l2 = ax2.get_legend_handles_labels()
        ax.legend(h1 + h2, l1 + l2, fontsize=8, loc='upper left')
        ax = axs[1, c]
        ax.plot(t, pf['turnMaxDeg'], color='k', label='颈部链最大每顶点转角（度）')
        ax.axhline(23.5, color='r', ls=':', label='门限 23.5°（标准态最尖顶点21.5°+2°）')
        ax.plot(t, np.array(pf['waistDepth']) * 100, color='#8e44ad', label='腰深（%）')
        ax.set_ylim(0, 40)
        ax.set_xlabel('充气时间 t')
        ax.grid(alpha=0.3)
        ax.legend(fontsize=8)
    plt.tight_layout()
    plt.savefig(os.path.join(BASE, 'figures', 'front-timing.png'), dpi=80)
    plt.close(fig)
    return out


def closing_variants():
    import ssf_generator_rn3 as G
    import measure_v3 as MV
    fig, axs = plt.subplots(1, 2, figsize=(16, 8))
    ax = axs[0]
    cols = {'v3': '#c0392b', 'v2': '#7f8c8d'}
    for name in ('v3', 'v2'):
        A = MV.C.Asset(MV.asset_path(name))
        X = A.M
        n = A.loops[0]['count']
        kn = (X[A.noz['knot'][0]] + X[A.noz['knot'][1]]) / 2
        pp = np.array([-A.ax[1], A.ax[0]])
        x = ((X[:n] - kn) @ pp) * 1e3
        y = (-(X[:n] - kn) @ A.ax) * 1e3
        xs_, ys_ = np.where(y < 70, x, np.nan), np.where(y < 70, y, np.nan)
        ax.plot(xs_, ys_, '.-', color=cols[name], ms=3, lw=1, label=name + ' 极限态')
    # v3 variant with c_H 5 (ramp table only, placed at the v3 closing top)
    sc = json.load(open(os.path.join(BASE, 'assets', 'round-v3', 'round.ssf.json')))
    nk = sc['neck']
    a_c = nk['a_c']
    p = dict(G.DEFAULTS)
    SB = G.LMAX * 0.995 / G.LSTD
    lref = SB * G.LSTD
    Xr, Xc = SB * p['beta_u'] * a_c, lref * p['sigma_lat'] * a_c
    A = MV.C.Asset(MV.asset_path('v3'))
    X = A.M
    kn = (X[A.noz['knot'][0]] + X[A.noz['knot'][1]]) / 2
    n = A.loops[0]['count']
    y_all = (-(X[:n] - kn) @ A.ax) * 1e3
    x_all = np.abs((X[:n] - kn) @ np.array([-A.ax[1], A.ax[0]])) * 1e3
    y0 = float(np.interp(Xr * 1e3, np.sort(x_all[y_all < 20]), y_all[y_all < 20][np.argsort(x_all[y_all < 20])]))
    for cH, ls in ((4.0, ':'), (5.0, '--')):
        T = G.ramp_table_v3(dict(p, c_H=cH), Xr, Xc, a_c)
        xx, yy = T['X'] * 1e3, y0 + T['eta'] * T['H'] * 1e3
        lab = 'v3律 c_H=%.0f（%s）' % (cH, '本资产' if cH == 4.0 else '变体，收口更高更圆')
        ax.plot(np.r_[xx, xx[-1]], np.r_[yy, yy[-1] + 20], ls, color='#e67e22' if cH == 5 else '#c0392b', lw=1.5, label=lab)
        ax.plot(-np.r_[xx, xx[-1]], np.r_[yy, yy[-1] + 20], ls, color='#e67e22' if cH == 5 else '#c0392b', lw=1.5)
    R = Xc * 1e3
    th = np.linspace(0, math.pi / 2, 60)
    ax.plot(R * np.sin(th), y0 + R - R * np.cos(th), color='#27ae60', lw=1.2, label='半球端（半径=极限管半径3.6cm，长条气球吹口端的参照）')
    ax.set_aspect('equal')
    ax.set_xlim(-45, 45)
    ax.set_ylim(0, 70)
    ax.grid(alpha=0.3)
    ax.legend(fontsize=8, loc='upper left')
    ax.set_title('极限态收口（mm，结口在原点）：v3、v2、v3变体与半球参考')
    ax = axs[1]
    for cH, ls in ((4.0, '-'), (5.0, '--')):
        T = G.ramp_table_v3(dict(p, c_H=cH), Xr, Xc, a_c)
        ax.plot(T['X'] * 1e3, np.degrees(T['phi']), ls, color='#c0392b' if cH == 4 else '#e67e22', label='v3律 c_H=%.0f 的坡角' % cH)
    xs = np.linspace(Xr, Xc, 200)
    s = xs / a_c
    ax.plot(xs * 1e3, np.degrees(np.arctan(np.sqrt(np.maximum(s * s - 1, 0)))), 'k:', label='二维只拉伸上限 atan(sqrt(s²-1))，s=X/a_c')
    ax.plot(xs * 1e3, np.degrees(np.arccos(np.clip(xs / Xc, -1, 1))), color='#27ae60', label='半球端的坡角（结口端趋于90°）')
    ax.set_xlabel('极限态半宽 X（mm）')
    ax.set_ylabel('坡角（与轴线夹角，度）')
    ax.set_ylim(0, 95)
    ax.grid(alpha=0.3)
    ax.legend(fontsize=8)
    ax.set_title('坡角随半宽：结口附近的坡角受二维内部三角只拉伸约束')
    plt.tight_layout()
    out = os.path.join(BASE, 'figures', 'closing-variants.png')
    plt.savefig(out, dpi=85)
    plt.close(fig)
    return out


if __name__ == '__main__':
    print(front_sequences())
    print(closing_variants())
