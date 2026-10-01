"""NC7-2026-09-26 task 3: red controls of the rewritten certifier items (nc_cert.py) on the round final asset (and, with
--shape heart, on the heart asset). Each control changes the asset in one way and must fail its target.
Holed shapes (donut, third executor): the generic controls act on the outer loop (ctx['n'] outer vertices; a max rebuilt by the
dome keeps the hole at kn + 0.99 (v3 hole - kn)), plus the hole controls HOLE_CONTROLS (the C5 / C7 / C11 / C12 items
re-derived for holes, nc_cert.py header).

  python3 red_cert_nc.py [--shape round|heart]   -> results/red-cert-<shape>.json
"""
import argparse
import copy
import json
import os
import sys
import time

import numpy as np

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import neckchain as NC  # noqa: E402
import closing_nc as CN  # noqa: E402
import ncasset as NA  # noqa: E402
import ncmesh as MESH  # noqa: E402
import nc_cert as NCC  # noqa: E402

BASE = os.path.dirname(HERE)


def rows(nv, nrow, k):
    return [k, nv - 1 - k]


def set_max(a, X):
    a['keyframes']['max'] = NA.pts(X)


def c_no_headroom(a, ctx):
    X = NA.kf(a, 'max')
    kn = 0.5 * (X[1] + X[ctx['n'] - 2])
    set_max(a, kn + (X - kn) / NA.MAX_SCALE)          # the v3.2 dome without the 0.99, Delta as declared


def c_delta_v3(a, ctx):
    a['maxNeckDisplacement'] = ctx['v3delta']       # v3.2 as published: the v3 Q67 field kept


def c_closing_v3(a, ctx):
    X = ctx['v3max']
    kn = 0.5 * (X[1] + X[ctx['n'] - 2])
    set_max(a, kn + NA.MAX_SCALE * (X - kn))        # the v3 closing (concave foot + shoulder), scaled


def dome_full(ctx, **kw):
    n = ctx['n']
    X, _ = CN.dome(dict(deflated=ctx['D'][:n], max=ctx['v3max'][:n]), nrow=ctx['nrow'], **kw)
    kn = 0.5 * (X[1] + X[n - 2])
    return np.vstack([X, kn + NA.MAX_SCALE * (ctx['v3max'][n:] - kn)])


def c_funnel(a, ctx):
    set_max(a, dome_full(ctx, theta0=45.0, q=1.0, k_e=19, W_rule='top'))


def c_kink(a, ctx):
    X = NA.kf(a, 'max')
    nv = ctx['n']
    for i, sg in ((10, 1), (nv - 11, -1)):
        X[i, 0] += sg * 0.0015
    set_max(a, X)


def c_knot_scale(a, ctx):
    X = NA.kf(a, 'max')
    nv = ctx['n']
    ids = [nv - 2, nv - 1, 0, 1]
    kn = 0.5 * (X[1] + X[nv - 2])
    X[ids] = kn + 1.01 * (X[ids] - kn)
    set_max(a, X)


def c_thin_tube(a, ctx):
    X = NA.kf(a, 'max')
    nv = ctx['n']
    kn = 0.5 * (X[1] + X[nv - 2])
    for k in range(17, 25):
        for i in rows(nv, ctx['nrow'], k):
            X[i, 0] = kn[0] + 0.85 * (X[i, 0] - kn[0])
    set_max(a, X)


def c_gathered(a, ctx):
    set_max(a, dome_full(ctx, theta0=80.0, q=0.9, k_e=18, W_rule='top'))


def c_top_ear(a, ctx):
    D, N = NA.kf(a, 'deflated'), NA.kf(a, 'standard')
    pts, wts, rowpts, tris = MESH.ladder(D, N, ctx['nrow'], top_fix=False)
    a['interior']['triangles'] = tris


def c_body_sliver(a, ctx):
    """NC7 second executor: a body boundary triangle flipped (its interior vertex moved to 1 mm outside the midpoint of its boundary
    edge, standard state) -> renderFlipOK, also at the round's absolute threshold (rabbit-cookie adaptation)"""
    nv = a['vertexCount']
    no = ctx['n']
    nrow = ctx['nrow']
    T = a['interior']['triangles']
    I = a['interior']['interiorPoints']
    N = NA.kf(a, 'standard')
    for t in T:
        b = [v for v in t if v < nv]
        ins = [v for v in t if v >= nv]
        if len(b) == 2 and len(ins) == 1 and nrow + 5 <= min(b) and max(b) < no - nrow - 5 and abs(b[0] - b[1]) == 1:
            mid = 0.5 * (N[b[0]] + N[b[1]])
            q = np.array([I[ins[0] - nv]['x'], I[ins[0] - nv]['y']])
            d = q - mid
            p = mid - 1e-3 * d / np.linalg.norm(d)
            I[ins[0] - nv] = dict(x=float(p[0]), y=float(p[1]))
            return


def c_tube_dip(a, ctx):
    X = NA.kf(a, 'max')
    nv = ctx['n']
    kn = 0.5 * (X[1] + X[nv - 2])
    for i in rows(nv, ctx['nrow'], 21):
        X[i, 0] = kn[0] + 0.99 * (X[i, 0] - kn[0])
    set_max(a, X)


def _hole(a, ctx):
    X = NA.kf(a, 'max')
    ids = np.arange(ctx['n'], len(X))
    c = X[ids].mean(0)
    return X, ids, c


def c_hole_ratio_v3(a, ctx):
    X, ids, c = _hole(a, ctx)            # the max hole at the v3 hole ratio (not x 0.99^2): C5 band, C7 law
    X[ids] = c + (X[ids] - c) / NA.MAX_SCALE
    set_max(a, X)


def c_hole_place(a, ctx):
    X, ids, c = _hole(a, ctx)            # the max hole moved 2 mm sideways: C5 placement, C11 (b)
    X[ids, 0] += 0.002
    set_max(a, X)


def c_hole_aniso(a, ctx):
    X, ids, c = _hole(a, ctx)            # the max hole 3 % wider than tall (area kept): C11 (b) against the v3-law source flow
    X[ids, 0] = c[0] + 1.03 * (X[ids, 0] - c[0])
    X[ids, 1] = c[1] + (X[ids, 1] - c[1]) / 1.03
    set_max(a, X)


def c_hole_shrink(a, ctx):
    X, ids, c = _hole(a, ctx)            # the max hole 10 % smaller: its edges off the hole law, triangles next to it stretched more
    X[ids] = c + 0.9 * (X[ids] - c)
    set_max(a, X)


def c_body_over(a, ctx):
    X = NA.kf(a, 'max')                  # the max body (above the band top) 4 % larger about the hole centre: over the reference
    n = ctx['n']
    c = X[n:].mean(0)
    sel = np.r_[np.arange(ctx['nrow'] - 10, n - ctx['nrow'] + 10), np.arange(n, len(X))]
    X[sel] = c + 1.04 * (X[sel] - c)
    set_max(a, X)


HOLE_CONTROLS = [('hole_ratio_v3', c_hole_ratio_v3, ['C5', 'C7']), ('hole_place', c_hole_place, ['C5']),
                 ('hole_aniso', c_hole_aniso, ['C11']), ('hole_shrink', c_hole_shrink, ['onlyStretchOK']),
                 ('body_over', c_body_over, ['lambdaMaxOK'])]

CONTROLS = [('no_headroom', c_no_headroom, ['C8']), ('delta_v3', c_delta_v3, ['C11']),
            ('closing_v3', c_closing_v3, ['closingShapeOK']), ('funnel', c_funnel, ['closingShapeOK']),
            ('kink', c_kink, ['kinkOK']), ('knot_scale', c_knot_scale, ['knotOK']),
            ('thin_tube', c_thin_tube, ['classOK', 'neckUniformOK']), ('gathered', c_gathered, ['onlyStretchOK']),
            ('top_ear', c_top_ear, ['renderFlipOK']), ('tube_dip', c_tube_dip, ['waistOK']),
            ('body_sliver', c_body_sliver, ['renderFlipOK'])]


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--shape', default='round')
    ap.add_argument('--names', default=None)
    a = ap.parse_args()
    if a.shape == 'round':
        path = os.path.join(BASE, 'assets', 'round-final', 'round.balloonmesh')
        sc = json.load(open(os.path.join(BASE, 'assets', 'round-final', 'round.ssf.json')))
        v3 = json.load(open(os.path.join(NC.PROTO, 'round-neck-v3-2026-09-25', 'assets', 'round-v3', 'round.balloonmesh')))
        nrow = 83
    else:
        import shapes
        path, scp, v3p, nrow = shapes.asset_paths(a.shape)
        sc = json.load(open(scp))
        v3 = json.load(open(v3p))
    base = json.load(open(path))
    n_out = [L for L in base['loops'] if L['kind'] == 'outer'][0]['count']
    holed = n_out < base['vertexCount']
    ctx = dict(v3delta=v3['maxNeckDisplacement'], v3max=NA.kf(v3, 'max'), D=NA.kf(base, 'deflated'), nrow=nrow, n=n_out)
    v3path = path.replace('.balloonmesh', '-v3law.balloonmesh')
    outp = os.path.join(BASE, 'results', 'red-cert-%s.json' % a.shape)
    res = json.load(open(outp)) if os.path.exists(outp) else {}
    for name, fn, target in CONTROLS + (HOLE_CONTROLS if holed else []):
        if a.names and name not in a.names.split(','):
            continue
        if a.shape != 'round' and name == 'top_ear':
            continue
        if name == 'body_sliver' and a.shape in ('round', 'heart'):
            continue
        t0 = time.time()
        d = copy.deepcopy(base)
        fn(d, ctx)
        c = NCC.certify(d, sc, v3law=v3path if holed else None)
        c12bad = [k for k, v in c['checks']['C12'].items() if k.endswith('OK') and not v]
        red = [t for t in target if t in c['failed'] or t in c12bad]
        res[name] = dict(target=target, failed=c['failed'], C12failed=c12bad, red=red, allTargetsRed=len(red) == len(target))
        print('%-12s target %-28s failed %s C12 %s  (%.0fs)' % (name, ','.join(target), c['failed'], c12bad, time.time() - t0), flush=True)
        json.dump(res, open(outp, 'w'), indent=1)


if __name__ == '__main__':
    main()
