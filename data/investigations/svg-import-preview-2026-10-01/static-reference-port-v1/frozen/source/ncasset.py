"""NC7-2026-09-26: the v3.2 max law shared by all neck-chain assets (README "方法").

  * the v3 generator law (round-neck-v3-2026-09-25/scripts/ssf_generator_rn3.py, frame 'cylneck') gives the deflated and the
    v3 max key frames from the standard one: knot block sigma_n / S_B, closing, tube (sigma_ax, sigma_lat), band ('arc'
    rule), body sigma_b / the source-flow max (a similarity for hole-free shapes), plus the Q67 term Delta_v3;
  * the v3.2 closing (closing_nc.dome, round final parameters neckchain.ROUND_FINAL): the max rows 3..24 rebuilt as the
    convex dome, then the whole max key frame x MAX_SCALE (0.99) about the knot tie point;
  * maxNeckDisplacement (the max without the neck term, M_SSF = M - Delta, feeds the cavity law and the certifier):
    Delta = M - (kn + MAX_SCALE (M_ssf - kn)), i.e. M_SSF is the source-flow max scaled like the rest (hole-free: a
    similarity of the standard key frame with scale MAX_SCALE S_B); Delta = 0 on the body rows;
  * area tables rebuilt from (D, N, M) (areatable_replica, as the generator).
"""
import json
import os
import sys

import numpy as np

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import neckchain as NC  # noqa: E402
import closing_v32 as CL  # noqa: E402
import closing_nc as CN  # noqa: E402

sys.path.insert(0, os.path.join(NC.PROTO, 'candidate-tri-state-reference-ssf-2026-09-23', 'scripts'))
from areatable_replica import build as build_area_tables  # noqa: E402

MAX_SCALE = CL.MAX_SCALE


def kf(asset, k):
    return np.array([[p['x'], p['y']] for p in asset['keyframes'][k]], float)


def pts(X):
    return [dict(x=float(p[0]), y=float(p[1])) for p in X]


def apply_v32_max(asset, nrow, closing=None):
    """asset: the v3-law asset (deflated, standard, max = M_ssf + Delta_v3, maxNeckDisplacement = Delta_v3). Rewrites the max key
    frame by the v3.2 law, maxNeckDisplacement and the area tables; returns info"""
    closing = closing or NC.ROUND_FINAL
    D, N, M3 = kf(asset, 'deflated'), kf(asset, 'standard'), kf(asset, 'max')
    dv3 = np.array([[p['x'], p['y']] for p in asset['maxNeckDisplacement']], float)
    Mssf = M3 - dv3
    X, info = CN.dome(dict(deflated=D, max=M3), nrow=nrow, **closing)
    nv = len(X)
    kn = 0.5 * (X[1] + X[nv - 2])
    delta = X - (kn + MAX_SCALE * (Mssf - kn))
    asset['keyframes']['max'] = pts(X)
    asset['maxNeckDisplacement'] = pts(delta)
    chambers = [(c['name'], c['vertexIDs']) for c in asset['chambers']]
    throats = [(t['name'], t['vertexIDs']) for t in asset['throats']]
    tabs, err = build_area_tables(chambers, throats, [tuple(q) for q in D.tolist()], [tuple(q) for q in N.tolist()],
                                  [tuple(q) for q in X.tolist()])
    if err is not None:
        raise ValueError('area tables: %s' % err)
    by = {t['regionName']: t['values'] for t in tabs}
    asset['areaTables'] = [dict(regionName=a['regionName'], values=by[a['regionName']]) for a in asset['areaTables']]
    info = dict(info, maxScale=MAX_SCALE, deltaRule='M - (kn + MAX_SCALE (M_ssf - kn))')
    return info
