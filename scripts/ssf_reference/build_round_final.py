"""NC7-2026-09-26 task 2: the round final asset: the v3 asset (round-neck-v3-2026-09-25/assets/round-v3) with the v3.2 max law
of ncasset.apply_v32_max (80 deg closing neckchain.ROUND_FINAL, x 0.99, maxNeckDisplacement = the neck term against the
0.99-scaled source-flow max, area tables rebuilt) and the ladder mesh of ncmesh (v3.2 ladder, 6 mm margin, top pole fix).

  Use ssf_reference.api.generate_round with explicit bytes, or python -m scripts.ssf_reference.
"""
import argparse
import json
import os
import sys

from . import neckchain as NC  # noqa: E402
from . import closing_v32 as CL  # noqa: E402
from . import ncasset as NA  # noqa: E402
from . import ncmesh as MESH  # noqa: E402


def build(source_asset, closing=None, top_fix=True):
    closing = closing or NC.ROUND_FINAL
    import copy
    asset = copy.deepcopy(source_asset)
    info = NA.apply_v32_max(asset, CL.NROW, closing)
    D, N = NA.kf(asset, 'deflated'), NA.kf(asset, 'standard')
    pts, wts, rowpts, tris = MESH.ladder(D, N, CL.NROW, top_fix=top_fix)
    import numpy as np
    Wm = np.zeros((len(wts), len(N)))
    for i, w in enumerate(wts):
        Wm[i, w['indices']] = w['weights']
    k = np.arange(CL.NROW)
    hD = 0.5 * (D[k, 1] + D[len(D) - 1 - k, 1])
    asset['interior'] = MESH.finalize(N, Wm @ N, wts, tris, [p[0] for p in pts], hD, len(N))
    asset['nc7'] = dict(task='NC7-2026-09-26', base='round-neck-v3-2026-09-25/assets/round-v3/round.balloonmesh', closing=closing,
                        closingInfo=info, mesh='ncmesh.ladder (v3.2 ladder, 6 mm margin, top pole fix %s)' % top_fix,
                        note='max key frame rows 3..24 rebuilt (closing_nc.dome, 80 deg), x 0.99 about the knot; maxNeckDisplacement '
                             'and areaTables rebuilt (ncasset); unstretchedEdgeLength = the v3 deflated rest lengths (deflated unchanged)')
    return asset




