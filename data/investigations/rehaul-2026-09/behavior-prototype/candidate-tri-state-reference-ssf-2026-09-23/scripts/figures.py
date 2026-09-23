"""Figures for stage A/C (reads generated-assets and results; no generation here).

figures/tri-<name>.png         D/N/M overlay in one world frame, same mm scale for every shape, root/lip/knot marked,
                               with two nozzle insets at one common zoom (normal+deflated, max).
figures/holes-treble-donut.png treble and donut holes: world frame, and centroid-aligned against the pure-similarity reference.
figures/synthetic-overview.png every synthetic input, D/N/M, verdict in the title.
"""
import json
import math
import os
import sys

import matplotlib
matplotlib.use('Agg')
import matplotlib.pyplot as plt  # noqa: E402
import numpy as np  # noqa: E402

HERE = os.path.dirname(os.path.abspath(__file__))
BASE = os.path.dirname(HERE)
GA = os.path.join(BASE, 'generated-assets')
FIG = os.path.join(BASE, 'figures')
RES = os.path.join(BASE, 'results')
COL = dict(D='#d9822b', N='#222222', M='#2b6cd9')
SEVEN = ['round', 'treble', 'notes', 'bunny', 'donut', 'heart', 'rabbit-cookie']
NEW = ['new-flower6', 'new-star5', 'new-tadpole', 'new-glasses', 'new-cloud-nodecal']
SYN = ['syn-disc', 'syn-ellhole25', 'syn-ellhole5', 'syn-offcentre', 'syn-thinring', 'syn-chole', 'syn-uarm']


def load(name):
    with open(os.path.join(GA, name + '.balloonmesh')) as f:
        a = json.load(f)
    K = {k: np.array([[p['x'], p['y']] for p in a['keyframes'][kk]]) * 1e3 for k, kk in (('D', 'deflated'), ('N', 'standard'), ('M', 'max'))}
    return a, K


def rings(a):
    return [np.arange(L['start'], L['start'] + L['count']) for L in a['loops']]


def draw(ax, a, K, lw=1.0, marks=True, ms=4):
    for st in ('D', 'N', 'M'):
        for ids in rings(a):
            P = K[st][np.r_[ids, ids[:1]]]
            ax.plot(P[:, 0], P[:, 1], color=COL[st], lw=lw)
    if marks:
        noz = a['nozzle']
        nzt = [t for t in a['throats'] if t['isNozzle']][0]
        root = [nzt['vertexIDs'][0], nzt['vertexIDs'][-1]]
        for st in ('D', 'N', 'M'):
            B = K[st]
            ax.plot(B[root, 0], B[root, 1], 's', mfc='none', mec=COL[st], ms=ms)
            ax.plot(B[noz['knot'], 0], B[noz['knot'], 1], '^', mfc='none', mec=COL[st], ms=ms)
            ax.plot(B[noz['lips'], 0], B[noz['lips'], 1], 'o', mfc=COL[st], mec=COL[st], ms=ms * 0.7)


def simfit(A, B):
    """similarity (s, R, t) minimising |s R A + t - B| (Umeyama)."""
    ca, cb = A.mean(0), B.mean(0)
    a, b = A - ca, B - cb
    U, S, Vt = np.linalg.svd(a.T @ b)
    D = np.diag([1, np.sign(np.linalg.det(Vt.T @ U.T))])
    R = Vt.T @ D @ U.T
    s = np.trace(np.diag(S) @ D) / np.sum(a * a)
    return s, R, cb - s * (R @ ca)


def verdicts():
    d = json.load(open(os.path.join(RES, 'stageA-default.json')))
    return d['inputs']


def window_size(names):
    span = 0.0
    for n in names:
        a, K = load(n)
        allp = np.vstack([K['D'], K['N'], K['M']])
        span = max(span, *(allp.max(0) - allp.min(0)))
    return span * 1.08


def shape_figure(name, W, V, zoom=70.0):
    a, K = load(name)
    allp = np.vstack([K['D'], K['N'], K['M']])
    c = 0.5 * (allp.max(0) + allp.min(0))
    fig = plt.figure(figsize=(13.5, 8.6))
    ax = fig.add_axes([0.05, 0.06, 0.55, 0.86])
    draw(ax, a, K, lw=1.1, ms=3)
    ax.set_xlim(c[0] - W / 2, c[0] + W / 2)
    ax.set_ylim(c[1] - W / 2, c[1] + W / 2)
    ax.set_aspect('equal')
    ax.set_xlabel('x (mm)')
    ax.set_ylabel('y (mm)')
    ax.grid(alpha=0.25)
    v = V.get(name, {})
    s = v.get('summary', {})
    hole = ', '.join(f"{h['ratioM']:.4f}" for h in s.get('C5_holes', []))
    verdict = 'C1-C7 pass, C2>0' if s.get('passedAllWithC2') else (f"fail {s.get('failed')}" if s.get('failed') else 'C1-C7 pass, C2<=0')
    ax.set_title(f"{name}: deflated (orange) / normal (black) / max (blue), world frame, {W:.0f} mm window\n"
                 f"net D/N {s.get('C4_netRatio_D_M', [0, 0])[0]:.4f}, M/N {s.get('C4_netRatio_D_M', [0, 0])[1]:.4f}"
                 + (f", hole M/N {hole}" if hole else '') + f"; {verdict}", fontsize=9)
    noz = a['nozzle']
    lip = noz['lips']
    ax_dir = np.array([noz['axis']['x'], noz['axis']['y']])
    for k, (st, box) in enumerate((('N', [0.63, 0.66, 0.17, 0.27]), ('M', [0.81, 0.66, 0.17, 0.27]))):
        ia = fig.add_axes(box)
        draw(ia, a, K, lw=1.2, ms=6)
        cen = 0.5 * (K[st][lip[0]] + K[st][lip[1]]) - ax_dir * zoom * 0.25
        ia.set_xlim(cen[0] - zoom / 2, cen[0] + zoom / 2)
        ia.set_ylim(cen[1] - zoom / 2, cen[1] + zoom / 2)
        ia.set_aspect('equal')
        ia.grid(alpha=0.25)
        ia.tick_params(labelsize=6)
        ia.set_title(('normal + deflated nozzle' if k == 0 else 'max nozzle') + f', {zoom:.0f} mm\nsquare root, triangle knot, dot lip', fontsize=8)
    # deflated shape check: similarity fit of the deflated body (outer vertices below the neck band, u < u_J - L_b)
    # onto normal, applied to the whole deflated frame; the body then coincides and the neck band shows as the deviation
    ia = fig.add_axes([0.63, 0.06, 0.35, 0.52])
    sc = json.load(open(os.path.join(GA, name + '.ssf.json')))
    nk = sc['neck']
    n_out = [l for l in a['loops'] if l['kind'] == 'outer'][0]['count']
    O = np.array(nk['O']) * 1e3
    u = (K['N'][:n_out] - O) @ ax_dir
    body = np.nonzero(u < (nk['uJ'] - nk['Lb']) * 1e3)[0]
    s_, Rm, t_ = simfit(K['D'][body], K['N'][body])
    for ids in rings(a):
        P = K['N'][np.r_[ids, ids[:1]]]
        ia.plot(P[:, 0], P[:, 1], color=COL['N'], lw=1.0)
        Q = (s_ * (Rm @ K['D'][np.r_[ids, ids[:1]]].T)).T + t_
        ia.plot(Q[:, 0], Q[:, 1], color=COL['D'], lw=1.0)
    ia.set_aspect('equal')
    ia.grid(alpha=0.25)
    ia.tick_params(labelsize=6)
    ia.set_title(f'deflated mapped back by the similarity fitted on its body (x{s_:.3f}, orange) over normal (black):\n'
                 'body coincides by construction; neck band shear and neck length show as deviation', fontsize=8)
    out = os.path.join(FIG, f'tri-{name}.png')
    fig.savefig(out, dpi=110)
    plt.close(fig)
    return out


def hole_figure():
    fig, axs = plt.subplots(2, 2, figsize=(10, 10))
    for row, name in enumerate(('treble', 'donut')):
        a, K = load(name)
        L = [l for l in a['loops'] if l['kind'] == 'hole'][0]
        ids = np.arange(L['start'], L['start'] + L['count'])
        ax = axs[row, 0]
        for st in ('D', 'N', 'M'):
            P = K[st][np.r_[ids, ids[:1]]]
            ax.plot(P[:, 0], P[:, 1], color=COL[st], lw=1.2, label=st)
        allh = np.vstack([K[st][ids] for st in ('D', 'N', 'M')])
        cN = 0.5 * (allh.max(0) + allh.min(0))
        ext = 1.15 * np.ptp(allh, axis=0).max()
        ax.set_xlim(cN[0] - ext / 2, cN[0] + ext / 2)
        ax.set_ylim(cN[1] - ext / 2, cN[1] + ext / 2)
        ax.set_aspect('equal')
        ax.grid(alpha=0.25)
        ax.set_title(f'{name} hole rings D/N/M, world frame (mm)', fontsize=9)
        ax.legend(fontsize=8)
        ax = axs[row, 1]
        HN = K['N'][ids] - K['N'][ids].mean(0)
        HM = K['M'][ids] - K['M'][ids].mean(0)
        HD = K['D'][ids] - K['D'][ids].mean(0)
        rN = abs(0.5 * np.sum(HN[:, 0] * np.roll(HN[:, 1], -1) - np.roll(HN[:, 0], -1) * HN[:, 1]))
        rM = abs(0.5 * np.sum(HM[:, 0] * np.roll(HM[:, 1], -1) - np.roll(HM[:, 0], -1) * HM[:, 1]))
        sim = HN * math.sqrt(rM / rN)
        for P, lab, col, ls in ((HN, 'normal', COL['N'], '-'), (HM, 'max', COL['M'], '-'), (sim, 'normal scaled to max area (similar reference)', '#999999', '--'),
                                (HD * math.sqrt(rN / abs(0.5 * np.sum(HD[:, 0] * np.roll(HD[:, 1], -1) - np.roll(HD[:, 0], -1) * HD[:, 1]))), 'deflated scaled to normal area', COL['D'], ':')):
            Q = np.vstack([P, P[:1]])
            ax.plot(Q[:, 0], Q[:, 1], color=col, ls=ls, lw=1.2, label=lab)
        e = 1.15 * np.abs(HN).max()
        ax.set_xlim(-e, e)
        ax.set_ylim(-e, e)
        ax.set_aspect('equal')
        ax.grid(alpha=0.25)
        ax.set_title(f'{name} hole, centroid aligned (mm); area M/N {rM / rN:.4f}', fontsize=9)
        ax.legend(fontsize=7, loc='lower left')
    fig.tight_layout()
    out = os.path.join(FIG, 'holes-treble-donut.png')
    fig.savefig(out, dpi=110)
    plt.close(fig)
    return out


def holes_synthetic(names):
    """Centroid-aligned hole rings (normal, max, normal scaled to the max area) for the synthetic hole inputs."""
    items = []
    for name in names:
        if not os.path.exists(os.path.join(GA, name + '.balloonmesh')):
            continue
        a, K = load(name)
        for L in [l for l in a['loops'] if l['kind'] == 'hole']:
            items.append((name, a, K, np.arange(L['start'], L['start'] + L['count'])))
    cols = 3
    rows = math.ceil(len(items) / cols)
    fig, axs = plt.subplots(rows, cols, figsize=(5.2 * cols, 5.0 * rows))
    axs = np.ravel(axs)
    for ax in axs[len(items):]:
        ax.axis('off')
    for ax, (name, a, K, ids) in zip(np.atleast_1d(axs), items):
        HN = K['N'][ids] - K['N'][ids].mean(0)
        HM = K['M'][ids] - K['M'][ids].mean(0)
        ar = lambda H: abs(0.5 * np.sum(H[:, 0] * np.roll(H[:, 1], -1) - np.roll(H[:, 0], -1) * H[:, 1]))
        for P, lab, col, ls in ((HN, 'normal', COL['N'], '-'), (HM, 'max', COL['M'], '-'), (HN * math.sqrt(ar(HM) / ar(HN)), 'similar reference', '#999999', '--')):
            Q = np.vstack([P, P[:1]])
            ax.plot(Q[:, 0], Q[:, 1], color=col, ls=ls, lw=1.2, label=lab)
        e = 1.1 * max(np.abs(HN).max(), np.abs(HM).max())
        ax.set_xlim(-e, e)
        ax.set_ylim(-e, e)
        ax.set_aspect('equal')
        ax.grid(alpha=0.25)
        ax.tick_params(labelsize=7)
        ax.set_title(f'{name}: hole M/N {ar(HM) / ar(HN):.4f} (mm)', fontsize=9)
        ax.legend(fontsize=7, loc='lower left')
    fig.tight_layout()
    out = os.path.join(FIG, 'holes-synthetic.png')
    fig.savefig(out, dpi=100)
    plt.close(fig)
    return out


def overview(names, V, fname, title):
    n = len(names)
    cols = 4
    rows = math.ceil(n / cols)
    fig, axs = plt.subplots(rows, cols, figsize=(4 * cols, 4.1 * rows))
    axs = np.atleast_2d(axs)
    for k in range(rows * cols):
        ax = axs[k // cols, k % cols]
        if k >= n:
            ax.axis('off')
            continue
        name = names[k]
        if not os.path.exists(os.path.join(GA, name + '.balloonmesh')):
            ax.text(0.5, 0.5, f'{name}\nballoonc failed:\nsee inputs/compiled/{name}.stderr.txt', ha='center', va='center', fontsize=9)
            ax.axis('off')
            continue
        a, K = load(name)
        draw(ax, a, K, lw=0.9, ms=2.5)
        ax.set_aspect('equal')
        ax.grid(alpha=0.2)
        ax.tick_params(labelsize=6)
        s = V.get(name, {}).get('summary', {})
        ok = 'pass (C2>0)' if s.get('passedAllWithC2') else ('fail ' + ','.join(s.get('failed', [])) if s.get('failed') else 'C1-C7 pass, C2<=0')
        hole = ' '.join(f"{h['ratioM']:.3f}/pca{h['pcaMinor']:.2f}" for h in s.get('C5_holes', []))
        ax.set_title(f'{name}: {ok}\n{hole}', fontsize=8)
    fig.suptitle(title, fontsize=10)
    fig.tight_layout()
    out = os.path.join(FIG, fname)
    fig.savefig(out, dpi=100)
    plt.close(fig)
    return out


def main():
    os.makedirs(FIG, exist_ok=True)
    V = verdicts()
    shapes = SEVEN + NEW
    W = window_size(shapes)
    outs = [shape_figure(n, W, V) for n in shapes]
    outs.append(hole_figure())
    outs.append(holes_synthetic(['syn-ellhole25', 'syn-ellhole5', 'syn-offcentre', 'syn-thinring', 'syn-chole', 'new-glasses']))
    outs.append(overview(SYN + ['syn-twohole'], V, 'synthetic-overview.png',
                         'synthetic inputs, default constants: deflated orange / normal black / max blue (each panel own scale, equal aspect)'))
    print('\n'.join(outs))
    print('window mm', W)


if __name__ == '__main__':
    main()
