"""RN32-2026-09-25: figures of the round v3.2 (task 5).

  python3 figures_v32.py      (after render_kin.sh / run_v32; reads results/kinematic-*.json)
    figures/zone-sequences.png     each timeline at the 12 stills, outline coloured by zone (tube / waist / body), tube top,
                                   waist top marked
    figures/front-sequences.png    12 instants per timeline, outline coloured by the front profile F, front centre
    figures/width-profiles.png     half-width profile w(zeta, t): curves and the w / w_max map with the waist top
    figures/curvature-map.png      R / (c_zone w) per row over time (gate: >= 1), per timeline
    figures/parked-zoom.png        (c) at the park: the long balloon, the waist, the lower-body bulge against the body alone
    figures/v31-vs-v32-c.png       v3.1 and v3.2 very soft timelines at the instants of the v3.1 findings (red: vertices
                                   below the curvature gate, orange: concave above the widest row)
    figures/front-timing.png       front centre, body progress, tube minimum, waist top over t
    figures/closing-comparison.png max-state closings (main, round alternative, v3, v2) and their slope angle
    results/parked-waist.json      the lower-body bulge at the park (area ratio, affected height)
The key frames are those of v3.1 (the three-state overlays and measurements are in round-neck-v31-2026-09-25/figures and
results/measurements.md).
"""
import json
import os
import sys

import numpy as np
import matplotlib
matplotlib.use('Agg')
import matplotlib.pyplot as plt  # noqa: E402
from matplotlib import font_manager  # noqa: E402

for f in ('PingFang SC', 'Heiti SC', 'STHeiti', 'Arial Unicode MS', 'Hiragino Sans GB'):
    if any(f == x.name for x in font_manager.fontManager.ttflist):
        plt.rcParams['font.family'] = f
        break
plt.rcParams['axes.unicode_minus'] = False

HERE = os.path.dirname(os.path.abspath(__file__))
BASE = os.path.dirname(HERE)
PROTO = os.path.dirname(BASE)
sys.path.insert(0, HERE)
import closing_v32 as CL  # noqa: E402
import build_asset_v32 as BA  # noqa: E402
import model_v32 as MV  # noqa: E402

V3 = os.path.join(PROTO, 'round-neck-v3-2026-09-25')
V2_ASSET = os.path.join(PROTO, 'round-neck-v2-2026-09-25', 'assets', 'round-v2', 'round.balloonmesh')
LAB = {'a': '(a) 默认', 'b': '(b) 调低', 'ci': '(c-i) 很软：球身整体鼓', 'cii': '(c-ii) 很软：球身自下而上'}
ZC = dict(tube='#2e86c1', waist='#e67e22', body='#27ae60')
COL = dict(D='#7f8c8d', N='#2e86c1', M='#c0392b')
SN = dict(D='放气', N='标准', M='极限')


def outline(path):
    a = json.load(open(path))
    return {k: np.array([[p['x'], p['y']] for p in a['keyframes'][k]]) for k in ('deflated', 'standard', 'max')}, a


def closing_profile(X, n):
    """max-state neck side A: (height above the knot pair midpoint, half-width) of rows 3..30 (cm)"""
    nrow = n // 2
    A = X[:nrow]
    B = X[n - 1 - np.arange(nrow)]
    kn = 0.5 * (X[1] + X[n - 2])
    h = (0.5 * (A[:, 1] + B[:, 1]) - kn[1]) * 100
    w = 0.5 * (A[:, 0] - B[:, 0]) * 100
    return h[:32], w[:32]


def fig_closing():
    items = [('v3.2 主方案（74°）', BA.build('main'), '#c0392b'), ('更圆备选（80°，时间线门未过，只作静态对比）', BA.build('round'), '#8e44ad'),
             ('v3', json.load(open(os.path.join(V3, 'assets', 'round-v3', 'round.balloonmesh'))), '#2e86c1'),
             ('v2', json.load(open(V2_ASSET)), '#7f8c8d')]
    fig, ax = plt.subplots(1, 3, figsize=(16, 6.5))
    for name, a, c in items:
        X = np.array([[p['x'], p['y']] for p in a['keyframes']['max']])
        n = len(X)
        kn = 0.5 * (X[1] + X[n - 2])
        P = (np.vstack([X, X[:1]]) - kn) * 100
        ax[0].plot(P[:, 0], P[:, 1], color=c, lw=1.5, label=name)
        h, w = closing_profile(X, n)
        phi = np.degrees(np.arctan2(np.diff(w), np.diff(h)))
        hm = 0.5 * (h[1:] + h[:-1])
        ax[1].plot(phi[3:30], hm[3:30], '-o', ms=2.5, color=c, label=name)
        ax[2].plot(w[:30], h[:30], '-o', ms=2.5, color=c, label=name)
    ax[0].set_xlim(-6, 6)
    ax[0].set_ylim(-0.5, 12)
    ax[0].set_aspect('equal')
    ax[0].set_title('极限态收口（结口为原点，cm）')
    ax[1].set_xlabel('轮廓与颈轴夹角（°，向外为正）')
    ax[1].set_ylabel('距结口高度（cm）')
    ax[1].set_ylim(0, 12)
    ax[1].set_title('收口坡角：主方案与更圆备选单调递减（穹顶）\nv3先升后降（内凹小脚加凸肩，F6）')
    ax[2].set_xlabel('半宽（cm）')
    ax[2].set_ylabel('距结口高度（cm）')
    ax[2].set_ylim(0, 12)
    ax[2].set_title('半宽随高度（每点一行）')
    for A in ax:
        A.grid(alpha=0.3)
        A.legend(fontsize=9)
    fig.tight_layout()
    fig.savefig(os.path.join(BASE, 'figures', 'closing-comparison.png'), dpi=100)
    plt.close(fig)


def fig_fronts():
    fr = json.load(open(os.path.join(BASE, 'results', 'kinematic-fronts.json')))
    xi = np.array(fr['xi'])
    L = fr['landXi']
    modes = fr['modes']
    nc = max(len(fr['fronts'][m]) for m in modes)
    fig, ax = plt.subplots(len(modes), nc, figsize=(2.05 * nc, 4.3 * len(modes)))
    for i, md in enumerate(modes):
        for j, f in enumerate(fr['fronts'][md]):
            A = ax[i, j]
            B = np.array(f['B'])
            kn = 0.5 * (B[1] + B[164])
            P = (B - kn) * 100
            A.plot(np.r_[P[:, 0], P[0, 0]], np.r_[P[:, 1], P[0, 1]], color='k', lw=0.8)
            F = np.array(f['F'])
            k = np.arange(83)
            A.scatter(P[k, 0], P[k, 1], c=F, s=5, cmap='viridis', vmin=0, vmax=1, zorder=3)
            A.scatter(P[165 - k, 0], P[165 - k, 1], c=F, s=5, cmap='viridis', vmin=0, vmax=1, zorder=3)
            rowh = 0.5 * (P[k, 1] + P[165 - k, 1])
            txt = []
            if f['active'] or f['stage'] in ('parked', 'rise'):
                hc = float(np.interp(f['zf'], xi, rowh))
                if f['zf'] >= 0:
                    A.axhline(hc, color='#e67e22', ls='--', lw=1)
                    txt.append('前沿中心 %s' % f['seg'])
                    txt.append('距结口 %.1f cm' % hc)
                if f.get('frontLen') is not None:
                    txt.append('前沿长 %.2f 鼓起直径' % f['frontLen'])
                if f['stage'] in ('parked', 'rise'):
                    txt.append('（前沿停住，腰上方）')
            elif f['stage'] == 'micro':
                txt.append('整体微鼓')
            elif f['stage'] == 'done':
                txt.append('前沿已出结口')
            A.text(0.03, 0.98, '\n'.join(txt), transform=A.transAxes, fontsize=7, va='top', color='#d35400')
            A.set_xlim(-22, 22)
            A.set_ylim(-1, 66)
            A.set_aspect('equal')
            A.tick_params(labelsize=6)
            A.set_title('%s\nt=%.2f  球身q=%.2f' % (LAB[md], f['t'], f['qb']), fontsize=8)
        for j in range(len(fr['fronts'][md]), nc):
            ax[i, j].axis('off')
    fig.suptitle('鼓起前沿序列（点色为前沿轮廓F：紫=未鼓侧，黄=已鼓侧；橙色虚线为前沿中心；t为充气时间，q为球身进度，0放气、0.5标准、1极限）',
                 fontsize=12)
    fig.tight_layout(rect=(0, 0, 1, 0.97))
    fig.savefig(os.path.join(BASE, 'figures', 'front-sequences.png'), dpi=85)
    plt.close(fig)


def fig_profiles():
    pr = json.load(open(os.path.join(BASE, 'results', 'kinematic-profiles.json')))
    zeta = np.array(pr['zeta']) * 100
    wM = np.array(pr['wM'])
    modes = pr['modes']
    fig, ax = plt.subplots(2, len(modes), figsize=(4.6 * len(modes), 11))
    for i, md in enumerate(modes):
        P = pr['profiles'][md]
        ts = np.array([q['t'] for q in P])
        cmap = plt.get_cmap('plasma')
        pick = np.linspace(0, len(P) - 1, 13).astype(int)
        for j in pick:
            q = P[j]
            h = np.array(q['h']) * 100
            w = np.array(q['w']) * 100
            ax[0, i].plot(w, h - h[1], color=cmap(q['t']), lw=1.2)
        ax[0, i].set_xlabel('半宽 w（cm）')
        ax[0, i].set_ylabel('距结口高度（cm，当前形态）')
        ax[0, i].set_title('%s：半宽剖面随时间（色=充气时间t）' % LAB[md], fontsize=10)
        ax[0, i].set_ylim(0, 30)
        ax[0, i].set_xlim(0, 21)
        ax[0, i].grid(alpha=0.3)
        Wn = np.array([np.array(q['w']) / wM for q in P])   # rows x time
        im = ax[1, i].imshow(Wn.T[:70], origin='lower', aspect='auto', extent=(ts[0], ts[-1], zeta[0], zeta[69]), cmap='viridis',
                             vmin=0, vmax=1)
        zf = np.array([q['zf'] for q in P])
        xi = np.array(pr['xi'])
        ax[1, i].plot(ts, np.interp(zf, xi, zeta), color='#e67e22', lw=1.2, label='前沿中心')
        ax[1, i].set_ylim(zeta[0], zeta[69])
        ax[1, i].set_xlabel('充气时间 t')
        ax[1, i].set_ylabel('放气态颈轴坐标 ζ（cm，结口起）')
        ax[1, i].set_title('w(ζ,t)/w_max(ζ)（行0到69）', fontsize=10)
        for name, z in (('收口顶', pr['land']['closingTop']), ('u_J', pr['land']['tubeTop']), ('过渡段顶', pr['land']['bandTop'])):
            pass
        kw = np.array([q['kWaist'] for q in P])
        ax[1, i].plot(ts, zeta[np.maximum(kw, 48)], color='#e74c3c', lw=1.0, ls='--', label='腰顶（max(过渡段顶, 腰构造所改的最高行)）')
        for k, name in ((19, '收口顶'), (22, '颈管顶u_J'), (48, '过渡段顶'), (65, '赤道')):
            ax[1, i].axhline(zeta[k], color='w', lw=0.6, ls=':')
            ax[1, i].text(ts[0] + 0.01, zeta[k] + 0.05, name, color='w', fontsize=7)
        ax[1, i].legend(fontsize=7, loc='lower right')
    fig.colorbar(im, ax=ax[1, :].tolist(), shrink=0.7, label='w / w_max')
    fig.suptitle('半宽剖面 w(ζ) 随时间：上排为当前形态的剖面，下排为按放气态颈轴坐标ζ的宽度比图', fontsize=13)
    fig.savefig(os.path.join(BASE, 'figures', 'width-profiles.png'), dpi=85, bbox_inches='tight')
    plt.close(fig)


def fig_timing():
    ch = json.load(open(os.path.join(BASE, 'results', 'kinematic-checks.json')))
    fig, ax = plt.subplots(1, 3, figsize=(17, 5))
    for md, c in zip(('a', 'b', 'ci', 'cii'), ('#16a085', '#2e86c1', '#c0392b', '#8e44ad')):
        pf = ch['gates'][md]['perFrame']
        t = np.array(pf['t'])
        zf = np.array(pf['zf']) * 100
        ax[0].plot(t, zf, color=c, label=LAB[md])
        ax[1].plot(t, pf['qb'], color=c, label=LAB[md] + ' 球身q')
        ax[1].plot(t, pf['pEq'], color=c, ls=':', label=LAB[md] + ' 赤道行p')
        ax[2].plot(t, np.array(pf['kWaist']), color=c, label=LAB[md])
    Lx = ch.get('landmarksXi_cm') or {}
    for name, z in (('收口顶', ch['landmarks_cm']['closingTop']), ('u_J', ch['landmarks_cm']['tubeTop']), ('过渡段顶', ch['landmarks_cm']['bandTop'])):
        ax[0].axhline(z, color='k', lw=0.6, ls=':')
        ax[0].text(0.01, z + 0.05, name + '（前沿坐标ξ）', fontsize=8)
    ax[0].set_ylabel('前沿中心 ξ_f（cm，前沿坐标）')
    ax[0].set_title('前沿中心随时间')
    ax[1].axhline(0.05, color='k', lw=0.6, ls='--')
    ax[1].set_title('球身进度q（c-ii为颈管顶行）与赤道行进度（很软档：颈管到极限前≤0.05）')
    ax[2].axhline(48, color='k', lw=0.6, ls='--')
    ax[2].set_title('腰构造改动的最高行（22=未改动；48=过渡段顶）')
    for A in ax:
        A.set_xlabel('充气时间 t')
        A.grid(alpha=0.3)
        A.legend(fontsize=7)
    fig.tight_layout()
    fig.savefig(os.path.join(BASE, 'figures', 'front-timing.png'), dpi=90)
    plt.close(fig)


def zone_of_rows(kw):
    """per row: 'tube' (knot block, closing, tube: rows 0..22), 'waist' (23..max(48, the waist construction's top row)),
    'body' above"""
    top = max(MV.ROW_BAND_TOP, int(kw))
    return ['tube' if k <= MV.ROW_TUBE_TOP else 'waist' if k <= top else 'body' for k in range(MV.NROW)]


def draw_zones(A, B, kw, lw=1.6):
    kn = 0.5 * (B[1] + B[164])
    P = (np.asarray(B) - kn) * 100
    z = zone_of_rows(kw)
    order = list(range(MV.NV)) + [0]
    for i in range(MV.NV):
        j = (i + 1) % MV.NV
        ri = i if i < MV.NROW else MV.NV - 1 - i
        rj = j if j < MV.NROW else MV.NV - 1 - j
        zz = z[max(ri, rj)] if z[ri] != z[rj] else z[ri]
        A.plot([P[i, 0], P[j, 0]], [P[i, 1], P[j, 1]], color=ZC[zz], lw=lw, solid_capstyle='round')
    for k, c, ls in ((MV.ROW_TUBE_TOP, '#2e86c1', '-'), (max(MV.ROW_BAND_TOP, int(kw)), '#e67e22', '--')):
        A.plot([P[k, 0], P[MV.NV - 1 - k, 0]], [P[k, 1], P[MV.NV - 1 - k, 1]], color=c, lw=0.8, ls=ls)
    return P


def fig_zones():
    fr = json.load(open(os.path.join(BASE, 'results', 'kinematic-fronts.json')))
    modes = fr['modes']
    nc = max(len(fr['fronts'][m]) for m in modes)
    fig, ax = plt.subplots(len(modes), nc, figsize=(2.05 * nc, 4.3 * len(modes)))
    for i, md in enumerate(modes):
        for j, f in enumerate(fr['fronts'][md]):
            A = ax[i, j]
            P = draw_zones(A, np.array(f['B']), f['kWaist'])
            A.set_xlim(-22, 22)
            A.set_ylim(-1, 66)
            A.set_aspect('equal')
            A.tick_params(labelsize=6)
            A.set_title('%s\nt=%.2f  球身q=%.2f' % (LAB[md], f['t'], f['qb']), fontsize=8)
        for j in range(len(fr['fronts'][md]), nc):
            ax[i, j].axis('off')
    from matplotlib.lines import Line2D
    h = [Line2D([], [], color=ZC['tube'], lw=2, label='颈管（结块、收口、颈管，到颈管顶u_J，蓝实线）'),
         Line2D([], [], color=ZC['waist'], lw=2, label='腰（颈管顶到腰顶，橙虚线；腰顶=max(过渡段顶, 腰构造改动的最高行)）'),
         Line2D([], [], color=ZC['body'], lw=2, label='球身')]
    fig.legend(handles=h, loc='upper center', ncol=3, fontsize=10, bbox_to_anchor=(0.5, 0.985))
    fig.suptitle('分区着色的轮廓序列（cm，结口为原点；t为充气时间，q为球身进度：0放气、0.5标准、1极限）', fontsize=12, y=1.0)
    fig.tight_layout(rect=(0, 0, 1, 0.965))
    fig.savefig(os.path.join(BASE, 'figures', 'zone-sequences.png'), dpi=85)
    plt.close(fig)


def fig_curvature():
    ch = json.load(open(os.path.join(BASE, 'results', 'kinematic-checks.json')))
    modes = ('a', 'b', 'ci', 'cii')
    fig, ax = plt.subplots(1, 4, figsize=(19, 6.2))
    from matplotlib.colors import LogNorm
    for i, md in enumerate(modes):
        pf = ch['gates'][md]['perFrame']
        t = np.array(pf['t'])
        Q = np.clip(np.array(pf['curvRow']), 0.2, 50.0)          # frames x rows (the smaller of the two sides)
        im = ax[i].imshow(Q.T, origin='lower', aspect='auto', extent=(t[0], t[-1], -0.5, MV.NROW - 0.5), cmap='RdYlGn',
                          norm=LogNorm(vmin=0.25, vmax=4.0))
        ax[i].contour(t, np.arange(MV.NROW), Q.T, levels=[1.0], colors='k', linewidths=0.8)
        for k, name in ((3, '结块'), (19, '收口顶'), (22, '颈管顶'), (48, '过渡段顶'), (65, '赤道')):
            ax[i].axhline(k, color='k', lw=0.5, ls=':')
            ax[i].text(t[0] + 0.01, k + 0.6, name, fontsize=7)
        g = ch['gates'][md]
        ax[i].set_title('%s\n最小 R/(c·w) = %.2f（t=%.2f，顶点%d；门≥1）' % (LAB[md], g['curvWorst'], g['curvWorstT'], g['curvWorstAt']), fontsize=10)
        ax[i].set_xlabel('充气时间 t')
        ax[i].set_ylabel('行（0唇到82顶）')
    fig.colorbar(im, ax=ax.tolist(), shrink=0.8, label='R_i /(c_区 · w_i)，两侧取小；黑线为门=1')
    fig.suptitle('分区离散曲率半径比的时空图：R_i=(|e_{i-1}|+|e_i|)/2/θ_i，c=0.5（颈管、过渡段、球身、穹顶），结块0.31、收口0.56（0.9×关键帧最小）', fontsize=12)
    fig.savefig(os.path.join(BASE, 'figures', 'curvature-map.png'), dpi=85, bbox_inches='tight')
    plt.close(fig)


def parked_state(m):
    mem = {}
    for t in np.linspace(0.0, MV.S_C2, 541):
        p, info = m.control('ci', t)
        B = m.state(p, info, mem)
    return B, p, info


def fig_parked():
    m = MV.Model()
    m.calibrate()
    B, p, info = parked_state(m)
    Bu = m.state(info['pU'])                          # the same instant without the waist and front: the body alone
    (xa, ya), (xb, yb) = m.sides(B)
    w, h = 0.5 * (xa + xb), 0.5 * (ya + yb)
    (xa, ya), (xb, yb) = m.sides(Bu)
    wu, hu = 0.5 * (xa + xb), 0.5 * (ya + yb)
    wU = np.asarray(info['wU'])
    kt = int(info['kWaist'])
    k0 = MV.ROW_BAND_TOP
    rows = np.arange(k0, kt + 1)
    raised = rows[w[rows] > wu[rows] * 1.01]
    body = m.body_readings(B)['bodyArea']
    bodyU = m.body_readings(Bu)['bodyArea']
    kn = 0.5 * (B[1] + B[164])
    knu = 0.5 * (Bu[1] + Bu[164])
    # the body polygon above the band top in the parked state and the same rows at their own (unbulged) widths, same heights
    hh = h[k0:kt + 1]
    a_park = 2 * np.trapezoid(w[k0:kt + 1], hh)
    a_body = 2 * np.trapezoid(wu[k0:kt + 1], hh)
    res = dict(t=MV.S_C2, kWaist=kt, sigma_cm=float(info['sigma']) * 100, W_T_cm=m.W_T * 100,
               bodyAreaAboveBandTop_cm2=body * 1e4, bodyAreaAboveBandTopWithoutWaist_cm2=bodyU * 1e4, bodyAreaRatio=body / bodyU,
               lowerBodyRows=[int(k0), kt], lowerBodyAreaRatio=float(a_park / a_body),
               raisedRows=[int(raised.min()), int(raised.max())] if len(raised) else None,
               raisedHeight_cm=float((h[raised.max()] - h[raised.min()]) * 100) if len(raised) else 0.0,
               raisedFromKnot_cm=[float((h[raised.min()] - kn[1]) * 100), float((h[raised.max()] - kn[1]) * 100)] if len(raised) else None,
               bandTopWidth_park_cm=float(w[k0] * 100), bandTopWidth_body_cm=float(wu[k0] * 100), bandTopRatio=float(w[k0] / wu[k0]),
               equatorWidth_cm=float(w[m.row_eq] * 100), totalHeight_cm=float((h.max() - kn[1]) * 100),
               waist=m.waist_readings(B, to_equator=True))
    json.dump(res, open(os.path.join(BASE, 'results', 'parked-waist.json'), 'w'), ensure_ascii=False, indent=1, default=float)
    fig, ax = plt.subplots(1, 4, figsize=(19, 7.5), gridspec_kw=dict(width_ratios=[1, 1, 1.5, 1.3]))
    draw_zones(ax[0], B, kt, lw=2)
    ax[0].set_title('停住时（t=%.2f）：分区着色\n颈管半宽%.2f cm，腰顶第%d行' % (MV.S_C2, m.W_T * 100, kt), fontsize=10)
    P = (Bu - knu) * 100
    ax[1].plot(np.r_[P[:, 0], P[0, 0]], np.r_[P[:, 1], P[0, 1]], color='#7f8c8d', lw=1.5)
    ax[1].set_title('同一时刻的球身自身状态（不加腰、不加前沿）', fontsize=10)
    for A in ax[:2]:
        A.set_aspect('equal')
        A.set_xlim(-8, 8)
        A.set_ylim(-1, 30)
        A.grid(alpha=0.3)
    ax[2].plot(w * 100, (h - kn[1]) * 100, '-o', ms=2.5, color='k', label='停住时的半宽')
    ax[2].plot(wU[k0:] * 100, (h[k0:] - kn[1]) * 100, '-o', ms=2.5, color='#7f8c8d', label='球身自身半宽（放在同一高度）')
    ax[2].axvline(m.W_T * 100, color=ZC['tube'], ls=':', label='颈管极限半宽 %.2f cm' % (m.W_T * 100))
    ax[2].axvline(1.05 * m.W_T * 100, color='r', ls=':', lw=0.8, label='1.05倍（鼓包门）')
    for k, name in ((22, '颈管顶'), (48, '过渡段顶'), (kt, '腰顶'), (m.row_eq, '赤道')):
        ax[2].axhline((h[k] - kn[1]) * 100, color='k', lw=0.5, ls='--')
        ax[2].text(0.1, (h[k] - kn[1]) * 100 + 0.2, name, fontsize=8)
    ax[2].set_xlabel('半宽（cm）')
    ax[2].set_ylabel('距结口高度（cm）')
    ax[2].set_xlim(0, 5.5)
    ax[2].set_ylim(0, 30)
    ax[2].legend(fontsize=8, loc='lower right')
    ax[2].grid(alpha=0.3)
    ax[2].set_title('半宽剖面：颈管到赤道单调不减（无收腰、无鼓包）', fontsize=10)
    ax[3].axis('off')
    wr = res['waist']
    txt = ['很软档停住时（t=%.2f，球身q=%.2f）' % (MV.S_C2, info['qb']),
           '',
           '门：颈管顶到赤道半宽无局部极小（收腰 %.1e×颈管半宽）' % wr['waistDip'],
           '    无超过1.05倍颈管半宽的局部极大（%s）' % ('无' if wr['waistBumpAt'] is None else '%.3f' % wr['waistBump']),
           '',
           '球身最下部的鼓起量（与同一时刻的球身自身状态比）：',
           '  过渡段顶以上被腰抬起的行：第%d到%d行' % tuple(res['raisedRows']),
           '  影响高度 %.1f cm（距结口 %.1f 到 %.1f cm）' % (res['raisedHeight_cm'], *res['raisedFromKnot_cm']),
           '  过渡段顶半宽 %.2f → %.2f cm（×%.2f）' % (res['bandTopWidth_body_cm'], res['bandTopWidth_park_cm'], res['bandTopRatio']),
           '  过渡段顶到腰顶的面积 ×%.2f' % res['lowerBodyAreaRatio'],
           '  过渡段顶以上整个球身面积 %.0f → %.0f cm²（×%.2f）' % (res['bodyAreaAboveBandTopWithoutWaist_cm2'], res['bodyAreaAboveBandTop_cm2'], res['bodyAreaRatio']),
           '  赤道半宽 %.2f cm（不变）' % res['equatorWidth_cm'],
           '',
           '腰：cmax_σ(球身半宽, 颈管半宽)，σ=%.2f cm' % res['sigma_cm'],
           '总高 %.1f cm' % res['totalHeight_cm']]
    ax[3].text(0.0, 1.0, '\n'.join(txt), va='top', fontsize=10, transform=ax[3].transAxes)
    fig.suptitle('很软档停住时刻放大：整体是一根末端接着未充气球身的长条形气球（运动学示意）', fontsize=13)
    fig.tight_layout(rect=(0, 0, 1, 0.95))
    fig.savefig(os.path.join(BASE, 'figures', 'parked-zoom.png'), dpi=90)
    plt.close(fig)
    return res


def fig_v31_compare():
    import red_controls_v32 as RC
    src31 = RC.V31Source()
    m = MV.Model()
    m.calibrate()
    cases = [('ci', 0.385, 'c t=0.385（v3.1第50行折角）'), ('ci', 0.45, 'c-i t=0.45 停住'), ('ci', 0.615, 'c-i t=0.615（v3.1停住后收窄峰值）'),
             ('cii', 0.64, 'c-ii t=0.64（v3.1顶端变尖）'), ('cii', 0.75, 'c-ii t=0.75（9.60 s）')]
    fig, ax = plt.subplots(2, len(cases), figsize=(3.6 * len(cases), 11))
    for r, (name, src) in enumerate((('v3.1', src31), ('v3.2', m))):
        for j, (md, t, lab) in enumerate(cases):
            mem = {}
            for tt in np.linspace(0.0, t, int(600 * t) + 2):
                p, info = src.control(md, tt)
                B = src.state(p, info, mem)
            rr = m.check(B, info)
            we = m.waist_readings(B, to_equator=t <= MV.S_C2 + 1e-9)     # to the equator up to the park, to the widest row after
            A = ax[r, j]
            kn = 0.5 * (B[1] + B[164])
            P = (B - kn) * 100
            A.plot(np.r_[P[:, 0], P[0, 0]], np.r_[P[:, 1], P[0, 1]], color='k', lw=1.0)
            bad = rr['curvQ'] < 1.0
            A.scatter(P[bad, 0], P[bad, 1], color='r', s=14, zorder=4, label='曲率门未过')
            tr = MV.CL.turning(B) * m.convex_sign
            kw = rr['widestRow']
            idx = np.r_[np.arange(kw + 1, MV.NROW), MV.NV - 1 - np.arange(kw + 1, MV.NROW)]
            cc = idx[tr[idx] < -MV.CONVEX_TOL]
            A.scatter(P[cc, 0], P[cc, 1], color='#f39c12', s=10, zorder=3, label='最宽处以上内凹')
            A.set_aspect('equal')
            A.set_xlim(-21, 21)
            A.set_ylim(-1, 64)
            A.grid(alpha=0.25)
            A.set_title('%s  %s\n曲率 %.2f  外凸 %.1f°  G %.2f  反折 %.1f°\n收腰 %.3f  鼓包 %s' % (name, lab, rr['curvWorst'], rr['convexMin'], rr['frontG'],
                        rr['revBodyAll'], we['waistDip'], '%.2f' % we['waistBump'] if we['waistBumpAt'] else '无'), fontsize=8)
            if r == 0 and j == 0:
                A.legend(fontsize=7, loc='upper left')
    fig.suptitle('很软档v3.1与v3.2在v3.1核查时刻的对比（门：曲率≥1、外凸≥-0.02°、G≤1、反折≤2.0°、收腰≤0.002、鼓包≤1.05；收腰/鼓包在停住前后分别量到赤道/最宽行）', fontsize=12)
    fig.tight_layout(rect=(0, 0, 1, 0.96))
    fig.savefig(os.path.join(BASE, 'figures', 'v31-vs-v32-c.png'), dpi=85)
    plt.close(fig)


def main():
    os.makedirs(os.path.join(BASE, 'figures'), exist_ok=True)
    fig_closing()
    fig_zones()
    fig_fronts()
    fig_profiles()
    fig_curvature()
    fig_timing()
    fig_parked()
    fig_v31_compare()
    print('figures written')


if __name__ == '__main__':
    main()
