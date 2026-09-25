"""RN32-2026-09-25: the v3.1 round asset = the v3 asset (round-neck-v3-2026-09-25/assets/round-v3) with
  * the max key frame's neck rows 3..24 rebuilt by closing_v32.dome (the convex closing dome, task F; variant 'main' or
    'round'), everything else of the max key frame unchanged;
  * the F8 fix: boundaryDistance of the on-axis interior points of the neck made strictly increasing along the axis.

F8 (faint horizontal highlight band on the lower max tube): the render normal of an interior vertex is -grad(boundaryDistance)
normalised (BalloonMeshBuffers.build, decision 136). In the neck the row interior map puts one interior point per row on the
axis, and the asset's boundaryDistance (Triangulator: distance to the boundary in the reference shape, normalised) is the
same value 0.0477 on all of them from the closing to the band (the reference tube is straight). There the axial gradient is
exactly zero, the lateral one is round-off of the asymmetric triangle fans (1e-18 to 1e-6), and the normalised in-plane
normal flips between "down" (closing side, like its neighbours) and +/- lateral on a few rows (interior points 483..486, max
height 4.3 to 6.4 cm): with the light from the upper left the flipped rows shade differently = the horizontal band. Fix
(asset data only, no Sources change): the on-axis neck points 473..489 get a boundaryDistance linear in their deflated
height between the first (0.0350) and the last (0.0484) of the run, so the axial gradient dominates and every row's normal
points the same way. The product-side fix for P3-D2b/the renderer: blend the in-plane normal to zero where |grad| is below a
threshold (or build boundaryDistance on a reference with a monotone neck), see README section 7.

  python3 build_asset_v32.py [--closing main|round] [--no-bd-fix] --out PATH
"""
import argparse
import json
import os
import sys

import numpy as np

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import closing_v32 as CL  # noqa: E402

AXIS_RUN = (473, 489)   # on-axis interior points of the neck (global vertex ids), closing to band (v3 interior mesh)
AXIS_RAMP = 0.004
KNOT_ROWS = 3           # rows 2..KNOT_ROWS (knot block, waist) carry no interior points
BOUNDARY_MARGIN = 0.006  # v3.2 (task 4): the outermost row points keep 6 mm (standard state) from the outline, see README 6
LADDER_ASPECT = 2.0     # ladder mesh: lateral spacing of the row points about this x the deflated row gap


def point_segment_distance(p, A, B):
    d = B - A
    t = np.clip((((p - A) * d).sum(1)) / np.maximum((d * d).sum(1), 1e-30), 0.0, 1.0)
    q = A + t[:, None] * d
    return np.sqrt(((q - p) ** 2).sum(1)).min()


def ladder_mesh(asset, margin=None):
    """interior mesh made of rows (task C: the interior map of the profile model). Row k is the outline pair
    (B_k = 165 - k, A_k = k); rows 2..81 carry n_k interior points at lateral fractions j / (n_k + 1) of the segment
    B_k -> A_k (weights (1 - u, u) on the two outline vertices, the same map for all times), n_k from the deflated row
    width over LADDER_ASPECT x the deflated row gap; the bottom polyline is the nozzle edge chain 164, 165, 0, 1 (rows 1 and
    0 are at the same height), the top polyline the outline edge 83, 82. Consecutive polylines are zipped into triangles
    (every triangle spans exactly one row gap, counter-clockwise). uv and boundaryDistance as balloonc's Triangulator: uv
    from the standard outline's bounding box, boundaryDistance = distance to the standard outline over its maximum. Every
    row carries an odd number of interior points, one of them on the axis, and on the neck rows the distance gets a small
    ramp in the deflated height (F8: the render normal -grad(boundaryDistance) of an on-axis point has no lateral part; on
    the flat v3 plateau it flipped with round-off, and with no on-axis point the two sides' lateral normals cancel in the
    fragment interpolation into a thin face-on highlight line; the ramp makes every on-axis normal point down the neck)."""
    n = asset['vertexCount']
    K = {k: np.array([[p['x'], p['y']] for p in asset['keyframes'][k]]) for k in ('deflated', 'standard')}
    D, N = K['deflated'], K['standard']
    nrow = n // 2
    hD = 0.5 * (D[:nrow, 1] + D[n - 1 - np.arange(nrow), 1])
    wD = 0.5 * (D[:nrow, 0] - D[n - 1 - np.arange(nrow), 0])
    gap = np.gradient(hD)
    pts, wts, rowpts = [], [], {}
    margin = BOUNDARY_MARGIN if margin is None else margin
    wN = 0.5 * (N[:nrow, 0] - N[n - 1 - np.arange(nrow), 0])
    for k in range(2, nrow - 1):
        nk = int(max(0, round(2 * wD[k] / (LADDER_ASPECT * max(gap[k], 1e-4))) - 1))
        nk = 2 * (nk // 2) + 1               # odd: every row has a point on the axis (F8, see below)
        if k <= KNOT_ROWS:
            nk = 0                           # the knot block and its waist: outline vertices only (as the v3 asset)
        # v3.2 (render check, README section 6): the outermost row points keep at least `margin` (standard state) from the
        # outline, so the boundary triangles (the only ones the renderer subdivides) stay above its flip threshold
        # (1e-5 x the standard bounding-box area per fan sub-triangle); the inner points keep the aspect spacing
        us = [j / (nk + 1) for j in range(1, nk + 1)]
        u1 = margin / max(2 * wN[k], 1e-9)
        if nk > 1 and u1 > us[0]:
            u1 = min(u1, 0.45)
            m_ = int(round((1 - 2 * u1) * (nk + 1)))
            m_ = max(0, 2 * (m_ // 2))
            nk = m_ + 1
            us = [0.5] if nk == 1 else [u1 + (1 - 2 * u1) * i / m_ for i in range(nk)]
        ids = [n - 1 - k]
        for j in range(1, nk + 1):
            u = us[j - 1]
            wts.append(dict(indices=[n - 1 - k, k], weights=[1.0 - u, u]))
            pts.append((k, u))
            ids.append(n + len(pts) - 1)
        ids.append(k)
        rowpts[k] = ids
    rowpts[1] = [n - 2, n - 1, 0, 1]        # 164, 165, 0, 1
    rowpts[nrow - 1] = [n - nrow, nrow - 1]  # 83, 82
    ni = len(pts)
    Wm = np.zeros((ni, n))
    for i, w in enumerate(wts):
        Wm[i, w['indices']] = w['weights']
    XN = np.vstack([N, Wm @ N])
    XD = np.vstack([D, Wm @ D])

    def frac(ids, X):
        x = X[ids, 0]
        return (x - x[0]) / max(x[-1] - x[0], 1e-12)
    tris = []
    for k in range(1, nrow - 1):
        L, U = rowpts[k], rowpts[k + 1]
        fL, fU = frac(L, XD), frac(U, XD)
        i = j = 0
        while i < len(L) - 1 or j < len(U) - 1:
            if j == len(U) - 1 or (i < len(L) - 1 and fL[i + 1] <= fU[j + 1]):
                tris.append([L[i], L[i + 1], U[j]])
                i += 1
            else:
                tris.append([L[i], U[j + 1], U[j]])
                j += 1
    for X in (XN, XD):
        A, B, C = X[[t[0] for t in tris]], X[[t[1] for t in tris]], X[[t[2] for t in tris]]
        ar = 0.5 * ((B - A)[:, 0] * (C - A)[:, 1] - (B - A)[:, 1] * (C - A)[:, 0])
        if not np.all(ar > 0):
            raise ValueError('ladder mesh: %d non-positive triangles' % int((ar <= 0).sum()))
    # uv (standard outline bounding box, y flipped) and boundaryDistance (standard outline)
    mn, mx = N.min(0), N.max(0)
    uv = [dict(x=float((p[0] - mn[0]) / (mx[0] - mn[0])), y=float(1.0 - (p[1] - mn[1]) / (mx[1] - mn[1]))) for p in XN]
    Aseg, Bseg = N, np.roll(N, -1, axis=0)
    dist = np.zeros(n + ni)
    for i in range(ni):
        dist[n + i] = point_segment_distance(XN[n + i], Aseg, Bseg)
    dist /= dist.max()
    # F8: along the neck rows the distance rises strictly with the deflated height (a ramp of AXIS_RAMP over rows 2..48),
    # so the on-axis points (whose lateral gradient cancels exactly) get a consistent, downward render normal
    for i, (k, u) in enumerate(pts):
        if k <= 48:
            dist[n + i] += AXIS_RAMP * (hD[k] - hD[2]) / (hD[48] - hD[2])
    interior = dict(boundaryDistance=[float(v) for v in dist], interiorPoints=[dict(x=float(p[0]), y=float(p[1])) for p in XN[n:]],
                    meanValueWeights=wts, triangles=tris, uv=uv)
    return interior, dict(interiorPoints=ni, triangles=len(tris), aspect=LADDER_ASPECT)


def fix_bd(asset):
    bd = list(asset['interior']['boundaryDistance'])
    n = asset['vertexCount']
    D = np.array([[p['x'], p['y']] for p in asset['keyframes']['deflated']])
    Wm = np.zeros((len(asset['interior']['meanValueWeights']), n))
    for i, m in enumerate(asset['interior']['meanValueWeights']):
        Wm[i, m['indices']] = m['weights']
    XD = np.vstack([D, Wm @ D])
    a, b = AXIS_RUN
    ids = list(range(a, b + 1))
    h = XD[ids, 1]
    for i in ids:
        if abs(XD[i, 0] - 0.5 * (D[0, 0] + D[n - 1, 0])) > 1e-4:
            raise ValueError('vertex %d is not on the axis' % i)
    t = (h - h[0]) / (h[-1] - h[0])
    if not np.all(np.diff(t) > 0):
        raise ValueError('axis run not ordered')
    old = [bd[i] for i in ids]
    for i, tt in zip(ids, t):
        bd[i] = float(bd[a] + (bd[b] - bd[a]) * tt)
    asset['interior']['boundaryDistance'] = bd
    return dict(ids=ids, old=old, new=[bd[i] for i in ids])


def build(closing='main', bd_fix=True, ladder=True):
    asset, K, Wm, T = CL.load()
    info, lad = {}, None
    if closing != 'v3':
        M, info = CL.dome(K, **CL.VARIANTS[closing])
        asset['keyframes']['max'] = [dict(x=float(p[0]), y=float(p[1])) for p in M]
    if ladder:
        asset['interior'], lad = ladder_mesh(asset)
        fx = 'ladder mesh boundaryDistance with an axial ramp' if bd_fix else None
    else:
        fx = fix_bd(asset) if bd_fix else None
    asset['sourceSVG'] = asset.get('sourceSVG')
    asset['rn32'] = dict(task='RN32-2026-09-25', base='round-neck-v3-2026-09-25/assets/round-v3/round.balloonmesh', closing=closing,
                         closingInfo=info, boundaryDistanceFix=fx, ladderMesh=lad,
                         note='max key frame neck rows 3..24 rebuilt (closing_v32.dome); areaTables / maxNeckDisplacement / '
                              'unstretchedEdgeLength are the v3 values (not read by the offscreen renderer)')
    return asset


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--closing', default='main')
    ap.add_argument('--no-bd-fix', action='store_true')
    ap.add_argument('--v3-mesh', action='store_true', help='keep the v3 interior mesh (only the max key frame and the bd fix)')
    ap.add_argument('--out', required=True)
    a = ap.parse_args()
    asset = build(a.closing, not a.no_bd_fix, not a.v3_mesh)
    os.makedirs(os.path.dirname(os.path.abspath(a.out)), exist_ok=True)
    with open(a.out, 'w') as f:
        json.dump(asset, f, separators=(',', ':'))
    print('wrote', a.out)


if __name__ == '__main__':
    main()
