"""RN32-2026-09-25: figures and measurements of the round v3.1 (task H).

  python3 figures_v32.py      (after run_v32 / render_kin.sh; reads results/kinematic-*.json)
    -> results/measurements.json, results/measurements.md (the v3 measure_v3 readings of v3.1 main / round, v3, v2, B0-L17)
       figures/v31-vs-v3-vs-v2.png      three-state overlays with dimensions: v3.1 main, v3.1 round, v3, v2
       figures/closing-comparison.png   max-state closings (v3.1 main, round, v3, v2) and their slope angle to the axis
       figures/front-sequences.png      12 instants of each timeline (outline coloured by the front profile F, front
                                        centre marked, segment / height / front length written)
       figures/width-profiles.png       half-width profile w(zeta, t): curves at 12 instants and the w / w_max map
       figures/front-timing.png         front centre height, body progress, band minimum, equator progress over t
"""
import json
import os
import shutil
import sys
import tempfile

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
LAB = {'a': '(a) 默认', 'b': '(b) 调低', 'ci': '(c-i) 很软：前沿停在交界', 'cii': '(c-ii) 很软：前沿沿球身推进'}
COL = dict(D='#7f8c8d', N='#2e86c1', M='#c0392b')
SN = dict(D='放气', N='标准', M='极限')


def outline(path):
    a = json.load(open(path))
    return {k: np.array([[p['x'], p['y']] for p in a['keyframes'][k]]) for k in ('deflated', 'standard', 'max')}, a


def measure_all(tmp):
    sys.path.insert(0, os.path.join(V3, 'scripts'))
    import measure_v3 as M3
    res = {}
    for name, closing in (('v3.1 主方案', 'main'), ('v3.1 更圆备选', 'round')):
        d = os.path.join(tmp, closing)
        os.makedirs(d, exist_ok=True)
        asset = BA.build(closing)
        json.dump(asset, open(os.path.join(d, 'round.balloonmesh'), 'w'))
        shutil.copy(os.path.join(V3, 'assets', 'round-v3', 'round.ssf.json'), d)   # the normal-frame sections (N is unchanged)
        res[name] = M3.measure(os.path.join(d, 'round.balloonmesh'), 'cylneck')
    old = json.load(open(os.path.join(V3, 'results', 'measurements.json')))
    res['v3'] = old['v3']
    res['v2'] = old['v2']
    res['B0-L17'] = old['B0-L17']
    return res


def closing_profile(X, n):
    """max-state neck side A: (height above the knot pair midpoint, half-width) of rows 3..30 (cm)"""
    nrow = n // 2
    A = X[:nrow]
    B = X[n - 1 - np.arange(nrow)]
    kn = 0.5 * (X[1] + X[n - 2])
    h = (0.5 * (A[:, 1] + B[:, 1]) - kn[1]) * 100
    w = 0.5 * (A[:, 0] - B[:, 0]) * 100
    return h[:32], w[:32]


def fig_overlays(meas, keys):
    rows = [('v3.1 主方案', BA.build('main')), ('v3.1 更圆备选', BA.build('round')),
            ('v3', json.load(open(os.path.join(V3, 'assets', 'round-v3', 'round.balloonmesh')))),
            ('v2', json.load(open(V2_ASSET)))]
    fig, ax = plt.subplots(len(rows), 4, figsize=(17, 5.2 * len(rows)), gridspec_kw=dict(width_ratios=[1.4, 1, 1, 1]))
    for r, (name, a) in enumerate(rows):
        K = {k: np.array([[p['x'], p['y']] for p in a['keyframes'][k]]) for k in ('deflated', 'standard', 'max')}
        n = len(K['max'])
        ms = meas.get(name)
        for j, (k, s) in enumerate((('deflated', 'D'), ('standard', 'N'), ('max', 'M'))):
            X = K[k]
            kn = 0.5 * (X[1] + X[n - 2])
            P = (np.vstack([X, X[:1]]) - kn) * 100
            ax[r, 0].plot(P[:, 0], P[:, 1], color=COL[s], lw=1.3, label=SN[s])
            A = ax[r, j + 1]
            A.plot(P[:, 0], P[:, 1], color=COL[s], lw=1.4)
            A.set_aspect('equal')
            A.set_xlim(-12, 12)
            A.set_ylim(-1, 22)
            A.grid(alpha=0.3)
            if ms is not None:
                st = ms['states'][s]
                sg = st['segments']
                wd = st['widths']
                txt = ['颈长(结口到肩部) %.1f' % (sg['neckToShoulder'] / 10), '颈管(结口到u_J) %.1f' % (sg['neckTube'] / 10),
                       '收口 %.1f  圆柱 %.1f  flare %.1f' % (sg['closing'] / 10, sg['cylinder'] / 10, sg['flare'] / 10),
                       '颈宽 管中 %.1f / u_J %.1f / 肩 %.1f' % (wd['q50'] / 10, wd['top'] / 10, wd['shoulder'] / 10),
                       '球身宽 %.1f  总高 %.1f' % (st['bodyWidth'] / 10, st['totalHeight'] / 10)]
                A.text(-11.5, 21.5, '\n'.join(txt), fontsize=8, va='top', family=plt.rcParams['font.family'])
            A.set_title('%s  %s（颈部放大，cm）' % (name, SN[s]), fontsize=10)
        ax[r, 0].set_aspect('equal')
        ax[r, 0].legend(fontsize=8, loc='upper left')
        ax[r, 0].set_title('%s 三态叠放（cm，结口为原点）' % name, fontsize=11)
        ax[r, 0].grid(alpha=0.3)
    fig.suptitle('round v3.1 与 v3、v2 的三态与尺寸（v3、v2为各自目录的资产；尺寸为measure_v3的同一口径，cm）', fontsize=13)
    fig.tight_layout(rect=(0, 0, 1, 0.98))
    fig.savefig(os.path.join(BASE, 'figures', 'v31-vs-v3-vs-v2.png'), dpi=90)
    plt.close(fig)


def fig_closing():
    items = [('v3.1 主方案', BA.build('main'), '#c0392b'), ('v3.1 更圆备选', BA.build('round'), '#8e44ad'),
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
    ax[1].set_title('收口坡角：v3.1单调递减（穹顶，无内凹小脚）\nv3先升后降（内凹小脚加凸肩，F6）')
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
            if f['active'] or f['stage'] == 'parked':
                hc = float(np.interp(f['zf'], xi, rowh))
                if f['zf'] >= 0:
                    A.axhline(hc, color='#e67e22', ls='--', lw=1)
                    txt.append('前沿中心 %s' % f['seg'])
                    txt.append('距结口 %.1f cm' % hc)
                if f.get('frontLen') is not None:
                    txt.append('前沿长 %.2f 鼓起直径' % f['frontLen'])
                if f['stage'] == 'parked':
                    txt.append('（前沿停在交界）')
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
        for k, name in ((19, '收口顶'), (22, 'u_J'), (48, '过渡段顶'), (65, '赤道')):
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
        ax[2].plot(t, pf['bandMin'], color=c, label=LAB[md])
    Lx = ch.get('landmarksXi_cm') or {}
    for name, z in (('收口顶', ch['landmarks_cm']['closingTop']), ('u_J', ch['landmarks_cm']['tubeTop']), ('过渡段顶', ch['landmarks_cm']['bandTop'])):
        ax[0].axhline(z, color='k', lw=0.6, ls=':')
        ax[0].text(0.01, z + 0.05, name + '（前沿坐标ξ）', fontsize=8)
    ax[0].set_ylabel('前沿中心 ξ_f（cm，前沿坐标）')
    ax[0].set_title('前沿中心随时间')
    ax[1].axhline(0.05, color='k', lw=0.6, ls='--')
    ax[1].set_title('球身进度q与赤道行进度（很软档：过渡段到极限前≤0.05）')
    ax[2].axhline(0.99, color='k', lw=0.6, ls='--')
    ax[2].set_title('过渡段各行最小进度')
    for A in ax:
        A.set_xlabel('充气时间 t')
        A.grid(alpha=0.3)
        A.legend(fontsize=7)
    fig.tight_layout()
    fig.savefig(os.path.join(BASE, 'figures', 'front-timing.png'), dpi=90)
    plt.close(fig)


def write_measurements(meas):
    json.dump(meas, open(os.path.join(BASE, 'results', 'measurements.json'), 'w'), ensure_ascii=False, indent=1)
    lines = ['# 三态尺寸（cm）', '', '口径：round-neck-v3-2026-09-25/scripts/measure_v3.py（同一标准态截面；v3.1的放气与标准态与v3相同，只改了极限态）。'
             '颈长(结口到肩部)即17cm量法；收口 = 结口到收口上缘；圆柱 = 收口上缘到u_J；flare = u_J到肩部。', '',
             '|资产|态|球身宽|总高|颈长含flare|颈管|收口|圆柱|flare|颈宽 管中/u_J/flare中/肩部|结对宽|', '|---|---|---|---|---|---|---|---|---|---|---|']
    for name in ('v3.1 主方案', 'v3.1 更圆备选', 'v3', 'v2', 'B0-L17'):
        for s in ('D', 'N', 'M'):
            st = meas[name]['states'][s]
            sg, wd = st['segments'], st['widths']
            lines.append('|%s|%s|%.1f|%.1f|%.1f|%.1f|%.1f|%.1f|%.1f|%.1f/%.1f/%.1f/%.1f|%.1f|' % (
                name, SN[s], st['bodyWidth'] / 10, st['totalHeight'] / 10, sg['neckToShoulder'] / 10, sg['neckTube'] / 10,
                sg.get('closing', float('nan')) / 10, sg.get('cylinder', float('nan')) / 10, sg['flare'] / 10,
                wd['q50'] / 10, wd['top'] / 10, wd['flareMid'] / 10, wd['shoulder'] / 10, st['knotWidth'] / 10))
    open(os.path.join(BASE, 'results', 'measurements.md'), 'w').write('\n'.join(lines) + '\n')


def main():
    os.makedirs(os.path.join(BASE, 'figures'), exist_ok=True)
    tmp = tempfile.mkdtemp(prefix='rn31-meas-')
    meas = measure_all(tmp)
    write_measurements(meas)
    fig_overlays(meas, None)
    fig_closing()
    fig_fronts()
    fig_profiles()
    fig_timing()
    shutil.rmtree(tmp)
    print('figures written')


if __name__ == '__main__':
    main()
