"""Round-neck batch (RN-2026-09-25): static tri-state figures (deflated, normal, max overlaid, cm).

  python3 figures.py     -> figures/<combo>.png (one per candidate and the two references), figures/overview.png
Each state is drawn with its knot pair midpoint at the origin and the nozzle axis pointing down (the key frames share the
orientation). Section marks from results/measurements.json: shoulder (upper edge of the shoulder band), u_J (upper end of
the neck region) and the ramp top (upper end of the knot closing).
"""
import json
import os
import sys

import matplotlib
matplotlib.use('Agg')
import matplotlib.pyplot as plt  # noqa: E402
import numpy as np  # noqa: E402

HERE = os.path.dirname(os.path.abspath(__file__))
BASE = os.path.dirname(HERE)
PROTO = os.path.dirname(BASE)
WT = os.path.abspath(os.path.join(PROTO, '..', '..', '..', '..'))
sys.path.insert(0, HERE)
sys.path.insert(0, os.path.join(PROTO, 'candidate-tri-state-reference-ssf-2026-09-23', 'scripts'))
import ssf_certifier_rn as C  # noqa: E402
from build_assets import BODIES, TARGETS, combos  # noqa: E402

plt.rcParams['font.family'] = ['Hiragino Sans GB', 'Arial Unicode MS']
COL = dict(D='#2e8b57', N='#1f5fbf', M='#c0392b')
NAME = dict(D='放气', N='标准', M='极限')
REFS = [('1.x', os.path.join(WT, 'Resources', 'meshes', 'round.balloonmesh'), 'neck', '1.x round（现产品资产）'),
        ('SSF-Q67', os.path.join(PROTO, 'ssf-q67-2026-09-25', 'assets', 'round.balloonmesh'), 'neck', 'SSF-Q67 round（第二批预览）')]


def load(path, rule):
    A = C.Asset(path)
    jn = C.junction(A, C.FRAME_DEFAULTS['beta_J'], rule=rule)
    secs = dict(C.region_sections(A, jn))
    n = [L for L in A.loops if L['kind'] == 'outer'][0]['count']
    return A, jn, secs, n


def pt(X, c):
    i, j, t = c
    return (1 - t) * X[i] + t * X[j]


def draw(ax, A, secs, n, mz, labels=True, lw=1.2):
    k0, k1 = A.noz['knot']
    for s, X in (('M', A.M), ('N', A.N), ('D', A.D)):
        k = (X[k0] + X[k1]) / 2
        B = (np.vstack([X[:n], X[:1]]) - k) * 100   # cm, knot at the origin
        ax.fill(B[:, 0], B[:, 1], color=COL[s], alpha=0.08)
        ax.plot(B[:, 0], B[:, 1], color=COL[s], lw=lw, label=NAME[s] if labels else None)
        q = mz['states'][s]
        # section marks and the neck centreline
        mids = [np.zeros(2)]
        for name in ('root', 'ramp', 'q25', 'q50', 'q75', 'top', 'shoulder'):
            l, r = secs[name]
            pl, pr = (pt(X, l) - k) * 100, (pt(X, r) - k) * 100
            mids.append((pl + pr) / 2)
            if name in ('ramp', 'top', 'shoulder'):
                ls = dict(ramp=':', top='--', shoulder='-')[name]
                ax.plot([pl[0], pr[0]], [pl[1], pr[1]], color=COL[s], lw=0.9, ls=ls)
        mids = np.array(mids)
        ax.plot(mids[:, 0], mids[:, 1], color=COL[s], lw=0.6, alpha=0.7)
    ax.plot([0], [0], 'k.', ms=4)
    ax.set_aspect('equal')


def single(name, path, rule, title, mz, out):
    A, jn, secs, n = load(path, rule)
    fig = plt.figure(figsize=(13, 8.2))
    ax = fig.add_axes([0.04, 0.08, 0.42, 0.84])
    draw(ax, A, secs, n, mz)
    ax.set_xlim(-24, 24)
    ax.set_ylim(-2, 64)
    ax.grid(alpha=0.25)
    ax.set_xlabel('cm（结口在原点）')
    ax.legend(loc='upper right', fontsize=9)
    ax.set_title(title, fontsize=12)
    az = fig.add_axes([0.50, 0.30, 0.22, 0.62])
    draw(az, A, secs, n, mz, labels=False, lw=1.4)
    az.set_xlim(-10, 10)
    az.set_ylim(-1.5, 24)
    az.grid(alpha=0.25)
    az.set_title('颈部放大（实线 肩部，虚线 u_J，点线 收口上缘）', fontsize=9)
    # dimension labels at the neck in the zoom
    for s in ('D', 'N', 'M'):
        q = mz['states'][s]
        L = q['segments']['neckToShoulder'] / 10
        az.annotate('%s %.1f' % (NAME[s], L), xy=(0, 0), xytext=({'D': -9.5, 'N': -9.5, 'M': -9.5}[s], {'D': 2, 'N': 5.5, 'M': 9}[s]),
                    color=COL[s], fontsize=8)
    tx = fig.add_axes([0.745, 0.08, 0.25, 0.84])
    tx.axis('off')
    y = 0.98
    tx.text(0, y, '尺寸（cm）', fontsize=11, weight='bold', va='top')
    y -= 0.05
    for s in ('M', 'N', 'D'):
        q = mz['states'][s]
        sg, W = q['segments'], q['widths']
        rows = [('球身宽（横）', q['bodyWidth']), ('球身高（竖，顶到肩部）', q['bodyHeight']), ('颈长（结口到肩部）', sg['neckToShoulder']),
                ('  颈部区域（结口到u_J）', sg['neckIncludingClosing']), ('  颈圈过渡带', sg['band']), ('  收口过渡', sg['closingRamp']),
                ('颈宽 50%处', W['q50']), ('颈宽 u_J', W['top']), ('颈宽 肩部', W['shoulder']), ('结口距球顶', q['totalHeight']),
                ('结口：结对宽/唇宽/腰', None)]
        tx.text(0, y, NAME[s] + '态', color=COL[s], fontsize=10, weight='bold', va='top')
        y -= 0.035
        for lab, v in rows:
            val = '%.1f/%.1f/%.1f' % (q['knotWidth'] / 10, q['lipWidth'] / 10, q['waist'] / 10) if v is None else '%.1f' % (v / 10)
            tx.text(0.02, y, lab, fontsize=8, va='top')
            tx.text(0.80, y, val, fontsize=8, va='top', ha='right')
            y -= 0.024
        y -= 0.012
    fig.text(0.50, 0.22, ('颈长按中线口径：结对中点沿颈部截面\n中点连线到肩部截面（颈圈过渡带上缘\nu_J-L_b）。'
                          '「结口距球顶」为球身顶到唇中点的轴向距离。\n三态以结口对齐。'), fontsize=8, va='top', wrap=True)
    fig.savefig(out, dpi=110)
    plt.close(fig)


def overview(mz, out):
    fig, axs = plt.subplots(4, 3, figsize=(15, 22))
    for j, (name, path, rule, title) in enumerate(REFS):
        A, jn, secs, n = load(path, rule)
        draw(axs[0, j], A, secs, n, mz[name], labels=(j == 0))
        q = mz[name]['states']
        axs[0, j].set_title('%s\n颈长 放/标/极 %.1f/%.1f/%.1f cm' % (title, q['D']['segments']['neckToShoulder'] / 10,
                                                               q['N']['segments']['neckToShoulder'] / 10, q['M']['segments']['neckToShoulder'] / 10), fontsize=10)
    axs[0, 0].legend(loc='upper right')
    axs[0, 2].axis('off')
    axs[0, 2].text(0, 0.95, ('候选：每行一种球身（B0现形状水滴、B1乳胶圆\n蛋形、B2近球形），每列一档极限颈长目标\n（15、17、19 cm）。\n'
                             '标准态球身宽均为30.48 cm（1.x为28.05 cm）。\n颈部相同：颈根21.5 mm、收口10 mm、结块同1.x。\n'
                             '实线 肩部，虚线 u_J，点线 收口上缘。'), fontsize=10, va='top')
    for i, b in enumerate(BODIES):
        for j, t in enumerate(TARGETS):
            name = f'{b}-{t}'
            A, jn, secs, n = load(os.path.join(BASE, 'assets', name, 'round.balloonmesh'), 'fullneck')
            draw(axs[i + 1, j], A, secs, n, mz[name], labels=False)
            q = mz[name]['states']
            axs[i + 1, j].set_title('%s %s\n颈长 放/标/极 %.1f/%.1f/%.1f cm' % (name, BODIES[b]['label'], q['D']['segments']['neckToShoulder'] / 10,
                                                                    q['N']['segments']['neckToShoulder'] / 10, q['M']['segments']['neckToShoulder'] / 10), fontsize=10)
    for ax in axs.flat:
        if ax.axison:
            ax.set_xlim(-24, 24)
            ax.set_ylim(-2, 64)
            ax.grid(alpha=0.2)
    fig.tight_layout()
    fig.savefig(out, dpi=80)
    plt.close(fig)


def main():
    mz = json.load(open(os.path.join(BASE, 'results', 'measurements.json')))
    os.makedirs(os.path.join(BASE, 'figures'), exist_ok=True)
    for name, path, rule, title in REFS:
        single(name, path, rule, title, mz[name], os.path.join(BASE, 'figures', name + '.png'))
    for name, b, t in combos():
        single(name, os.path.join(BASE, 'assets', name, 'round.balloonmesh'), 'fullneck',
               '%s  %s，极限颈长目标%d cm' % (name, BODIES[b]['label'], TARGETS[t] / 10), mz[name],
               os.path.join(BASE, 'figures', name + '.png'))
    overview(mz, os.path.join(BASE, 'figures', 'overview.png'))


if __name__ == '__main__':
    main()
