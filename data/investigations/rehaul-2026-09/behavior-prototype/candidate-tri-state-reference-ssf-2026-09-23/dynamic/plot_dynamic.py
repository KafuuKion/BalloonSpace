"""Limited stage B figures (task TSR-SSF-B-2026-09-23; round 2 TSR-SSF-R2-2026-09-23 adds heart and rabbit-cookie, and generated-only
contours of syn-chole and new-cloud-nodecal). Reads only runs/*-full.jsonl and the assets named in their
headers; no physics. Contour figures: all panels share one world frame and one mm scale (no registration, no per-frame
scaling). Deflated zoom: same mm scale, each panel centred on its own state. Hole zoom: world rows plus rows where each
hole contour is translated to its own centroid (no scaling or rotation). Writes figures/stageB-<shape>-contours.png, figures/stageB-deflated-zoom.png, figures/stageB-holes-zoom.png.
Knot zoom (review F1): outer vertices n-5..4 around the nozzle, each state translated to its own knot midpoint and rotated
so its own root-midpoint -> knot-midpoint axis points up (no scaling), one mm scale for every panel; writes
figures/stageB-knot-zoom.png.
"""
import json
import os

import matplotlib
matplotlib.use('Agg')
import matplotlib.pyplot as plt  # noqa: E402
import numpy as np  # noqa: E402

HERE = os.path.dirname(os.path.abspath(__file__))
FIG = os.path.join(HERE, 'figures')
SHAPES = ('round', 'treble', 'donut', 'notes', 'bunny', 'heart', 'rabbit-cookie')
# round 2: generated-only extra runs (no legacy asset exists): the C-shaped synthetic hole and the undecorated new SVG
EXTRA = ('syn-chole', 'new-cloud-nodecal')
KEY = (0, 90, 180, 240, 270)
COL = dict(legacy='#b2182b', generated='#2166ac', nosink='#1b7837')


def load(arm, shape):
    p = os.path.join(HERE, 'runs', f'{arm}-{shape}-full.jsonl')
    if not os.path.exists(p):
        return None
    head, pos = None, {}
    for line in open(p):
        r = json.loads(line)
        if r['record'] == 'header':
            head = r
        elif r['record'] == 'frame' and r.get('positionsMeters') and r['frame'] in KEY:
            pos[r['frame']] = np.array(r['positionsMeters'])[:head['vertexCount']] * 1e3
    a = json.load(open(head['assetPath']))
    kf = {k: np.array([[q['x'], q['y']] for q in a['keyframes'][k]]) * 1e3 for k in ('deflated', 'standard', 'max')}
    return dict(head=head, pos=pos, kf=kf, loops=a['loops'], noz=a['nozzle'])


def draw(ax, B, loops, **kw):
    for L in loops:
        Q = B[L['start']:L['start'] + L['count']]
        Q = np.vstack([Q, Q[:1]])
        ax.plot(Q[:, 0], Q[:, 1], **kw)


def arms_for(shape):
    return [a for a in ('legacy', 'generated', 'nosink') if load(a, shape) is not None]


def contours(shape):
    arms = arms_for(shape)
    data = {a: load(a, shape) for a in arms}
    allp = np.vstack([p for d in data.values() for p in d['pos'].values()])
    lo, hi = allp.min(0) - 8, allp.max(0) + 8
    fig, axs = plt.subplots(len(arms), len(KEY), figsize=(3.2 * len(KEY), 3.4 * len(arms)), squeeze=False)
    for i, a in enumerate(arms):
        d = data[a]
        for j, f in enumerate(KEY):
            ax = axs[i, j]
            draw(ax, d['kf']['standard'], d['loops'], color='0.8', lw=0.8, ls='--')
            draw(ax, d['pos'][f], d['loops'], color=COL[a], lw=1.1)
            B = d['pos'][f]
            k, l = d['noz']['knot'], d['noz']['lips']
            ax.plot(B[k, 0], B[k, 1], 'k^', ms=3)
            ax.plot(B[l, 0], B[l, 1], 'ko', ms=2)
            ax.set_xlim(lo[0], hi[0])
            ax.set_ylim(lo[1], hi[1])
            ax.set_aspect('equal')
            ax.tick_params(labelsize=6)
            ax.set_title(f'{a} f{f}', fontsize=8)
    fig.suptitle(f'{shape}: actual contours (world frame, mm, all panels same scale); grey dashed = normal keyframe', fontsize=9)
    fig.tight_layout()
    fig.savefig(os.path.join(FIG, f'stageB-{shape}-contours.png'), dpi=110)
    plt.close(fig)


def deflated_zoom():
    """Each panel is centred on its own f0/f270 bounding box; every panel uses the same half-width, so the mm scale is
    uniform across the figure (legacy and generated deflated states sit at different world positions)."""
    fig, axs = plt.subplots(2, len(SHAPES), figsize=(3.4 * len(SHAPES), 7.0), squeeze=False)
    span = 0.0
    boxes = {}
    for s in SHAPES:
        for a in ('legacy', 'generated'):
            P = np.vstack([load(a, s)['pos'][f] for f in (0, 270)])
            boxes[(s, a)] = (P.min(0) + P.max(0)) / 2
            span = max(span, float(np.max(P.max(0) - P.min(0))))
    half = span / 2 + 3
    for j, s in enumerate(SHAPES):
        for i, a in enumerate(('legacy', 'generated')):
            d = load(a, s)
            ax = axs[i, j]
            draw(ax, d['kf']['deflated'], d['loops'], color='0.75', lw=2.2)
            draw(ax, d['pos'][0], d['loops'], color='k', lw=0.8, ls='--')
            draw(ax, d['pos'][270], d['loops'], color=COL[a], lw=1.0)
            c = boxes[(s, a)]
            ax.set_xlim(c[0] - half, c[0] + half)
            ax.set_ylim(c[1] - half, c[1] + half)
            ax.set_aspect('equal')
            ax.tick_params(labelsize=6)
            ax.set_title(f'{s} {a}: f0 dashed, f270 colour', fontsize=8)
    fig.suptitle('deflated state zoom (world mm, same scale in every panel, each panel centred on its own state); thick grey = deflated keyframe', fontsize=9)
    fig.tight_layout()
    fig.savefig(os.path.join(FIG, 'stageB-deflated-zoom.png'), dpi=130)
    plt.close(fig)


def holes_zoom():
    """Rows per shape: world frame (same window for the three arms), then centroid-registered (each hole contour
    translated so its own centroid is at 0; no scaling or rotation; same window for every panel of the row)."""
    arms = ('legacy', 'generated', 'nosink')
    fig, axs = plt.subplots(4, 3, figsize=(11, 14), squeeze=False)

    def area(B, hl):
        return sum(abs(0.5 * np.sum(B[L['start']:L['start'] + L['count'], 0] * np.roll(B[L['start']:L['start'] + L['count'], 1], -1)
                                    - np.roll(B[L['start']:L['start'] + L['count'], 0], -1) * B[L['start']:L['start'] + L['count'], 1])) for L in hl)

    def hole_pts(B, hl):
        return np.vstack([B[L['start']:L['start'] + L['count']] for L in hl])

    for i, s in enumerate(('treble', 'donut')):
        data = {a: load(a, s) for a in arms}
        hl = [L for L in data['legacy']['loops'] if L['kind'] == 'hole']
        P = np.vstack([hole_pts(B, hl) for d in data.values() for B in (d['pos'][90], d['pos'][180], d['kf']['max'])])
        c = (P.min(0) + P.max(0)) / 2
        half = float(np.max(P.max(0) - P.min(0))) / 2 + 3
        R = np.vstack([hole_pts(B, hl) - hole_pts(B, hl).mean(0) for d in data.values() for B in (d['pos'][90], d['pos'][180], d['kf']['max'])])
        rhalf = float(np.max(np.abs(R))) + 2
        for j, a in enumerate(arms):
            d = data[a]
            r = area(d['pos'][180], hl) / area(d['pos'][90], hl)
            ax = axs[2 * i, j]
            draw(ax, d['kf']['max'], hl, color='0.6', lw=1.0, ls='--')
            draw(ax, d['pos'][90], hl, color='k', lw=1.2)
            draw(ax, d['pos'][180], hl, color=COL[a], lw=1.4)
            ax.set_xlim(c[0] - half, c[0] + half)
            ax.set_ylim(c[1] - half, c[1] + half)
            ax.set_aspect('equal')
            ax.tick_params(labelsize=6)
            ax.set_title(f'{s} {a} (world): hole f180/f90 = {r:.3f}', fontsize=9)
            ax = axs[2 * i + 1, j]
            for B, kw in ((d['kf']['max'], dict(color='0.6', lw=1.0, ls='--')), (d['kf']['standard'], dict(color='0.6', lw=2.4, alpha=0.5)),
                          (d['pos'][90], dict(color='k', lw=1.2)), (d['pos'][180], dict(color=COL[a], lw=1.4))):
                draw(ax, B - hole_pts(B, hl).mean(0), hl, **kw)
            ax.set_xlim(-rhalf, rhalf)
            ax.set_ylim(-rhalf, rhalf)
            ax.set_aspect('equal')
            ax.tick_params(labelsize=6)
            ax.set_title(f'{s} {a} (centroid-registered)', fontsize=9)
    fig.suptitle('hole zoom, mm: black f90, colour f180, grey dashed raw max keyframe, thick light grey normal keyframe (registered rows only)', fontsize=9)
    fig.tight_layout()
    fig.savefig(os.path.join(FIG, 'stageB-holes-zoom.png'), dpi=110)
    plt.close(fig)


def _net_area(B, loops):
    a = 0.0
    for L in loops:
        Q = B[L['start']:L['start'] + L['count']]
        v = abs(0.5 * np.sum(Q[:, 0] * np.roll(Q[:, 1], -1) - np.roll(Q[:, 0], -1) * Q[:, 1]))
        a += v if L['kind'] == 'outer' else -v
    return a


def knot_zoom():
    arms = ('legacy', 'generated')
    fig, axs = plt.subplots(len(arms), len(SHAPES), figsize=(3.3 * len(SHAPES), 3.0 * len(arms)), squeeze=False)
    for j, shape in enumerate(SHAPES):
        for i, a in enumerate(arms):
            d = load(a, shape)
            n = [L for L in d['loops'] if L['kind'] == 'outer'][0]['count']
            k0, k1 = d['noz']['knot']
            l0, l1 = d['noz']['lips']
            ids = [(n - 5 + t) % n for t in range(10)]
            r0, r1 = (k0 - 1) % n, (k1 + 1) % n
            lam = np.sqrt(_net_area(d['kf']['max'], d['loops']) / _net_area(d['kf']['standard'], d['loops']))

            def frame(B):
                km = (B[k0] + B[k1]) / 2
                ax_ = km - (B[r0] + B[r1]) / 2
                ax_ = ax_ / np.linalg.norm(ax_)
                R = np.array([[ax_[1], -ax_[0]], [ax_[0], ax_[1]]])
                return ((B - km) @ R.T)
            ax = axs[i, j]
            for B, kw in ((d['kf']['standard'], dict(color='0.75', lw=2.2, label='normal')),
                          (d['kf']['max'] / lam, dict(color='0.4', lw=0.9, ls='--', label='mat max')),
                          (d['pos'][90], dict(color='k', lw=0.9, label='f90')),
                          (d['pos'][180], dict(color=COL[a], lw=1.3, label='f180'))):
                F = frame(B)
                ax.plot(F[ids, 0], F[ids, 1], marker='.', ms=3, **kw)
                if kw.get('label') == 'f180':
                    ax.plot(F[[k0, k1], 0], F[[k0, k1], 1], '^', color=COL[a], ms=5)
                    ax.plot(F[[l0, l1], 0], F[[l0, l1], 1], 'o', color=COL[a], ms=4, mfc='none')
            ax.set_xlim(-14, 14)
            ax.set_ylim(-9, 5)
            ax.set_aspect('equal')
            ax.grid(True, lw=0.3, color='0.9')
            ax.set_title(f'{a} {shape}', fontsize=8)
            ax.tick_params(labelsize=6)
            if i == 0 and j == 0:
                ax.legend(fontsize=6, loc='lower left')
    fig.suptitle('knot zoom: nozzle n-5..4, each state at its own knot midpoint, root->knot axis up, mm (triangles knot, circles lip at f180)', fontsize=8)
    fig.tight_layout()
    fig.savefig(os.path.join(FIG, 'stageB-knot-zoom.png'), dpi=150)
    plt.close(fig)


if __name__ == '__main__':
    os.makedirs(FIG, exist_ok=True)
    for s in SHAPES + EXTRA:
        contours(s)
    deflated_zoom()
    holes_zoom()
    knot_zoom()
