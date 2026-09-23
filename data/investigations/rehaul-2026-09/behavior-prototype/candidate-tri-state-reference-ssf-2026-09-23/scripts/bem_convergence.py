"""Discretisation convergence of the exterior Neumann hole flow in the generator realisation (hole vertices move with
v_sim, no tangential slip; second-round decision 3). Complements neumann_tests.py, whose vertex-count study only ran
the literal slip flow.

For the synthetic cases of neumann_tests.cases (annulus q0 = 0.1, ellipses of aspect 2.5 and 5, the C hole, two holes)
at hole vertex counts 48 / 96 / 192 and BEM sub-panels 1 / 2 / 4, and for the treble hole of Resources/meshes (fixed 48
vertices) at sub-panels 1 / 2 / 4 / 8:
  * Neumann residual of the BEM solve on the initial hole (8 Gauss points per panel): relative L2 and max against
    max|g|, and the per-hole flux error (sum sigma L / int g - 1);
  * field convergence: grad phi on the outer ring against the finest discretisation of the same case (relative max);
  * endpoint convergence: the RK4 (240 steps, sub 1) outer-ring endpoint of every vertex count against 192 vertices
    (max over outer vertices, mm; the outer ring has 192 vertices in every case, so this is the change of the flow when
    the hole polygon is refined);
  * the hole residual against a similar copy is exactly zero in this realisation (the hole vertices follow v_sim), so
    it is not repeated here (neumann_tests.py reports it at 1e-14).
Writes results/stageA-bem-convergence.json. No shape names beyond the case labels, no per-case constants.
"""
import json
import math
import os
import sys
import time

import numpy as np

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import neumann_tests as nt  # noqa: E402
from hole_bem import HoleSystem  # noqa: E402

OUT = os.path.join(os.path.dirname(HERE), 'results', 'stageA-bem-convergence.json')
NAMES = ('annulus-q0.1', 'ellipse-2.5', 'ellipse-5', 'C-hole', 'two-holes')


def residual(cs, sub):
    hs = HoleSystem(cs.holes, [nt.KAPPA] * len(cs.holes), cs.c, sub=sub)
    r = hs.neumann_residual(npts=8)
    return hs, dict(relL2=r['relL2'], relMax=r['relMax'], fluxRelErr=r['fluxRelErr'], panels=r['panels'])


def main():
    res = dict(task='TSR-SSF-R2-2026-09-23 BEM convergence (generator realisation)', started=time.strftime('%Y-%m-%d %H:%M:%S'),
               kappa=nt.KAPPA, s_m=nt.S_M, cases={})
    for name in NAMES:
        e = dict(residual={}, fieldVsFinest={}, endpointVs192_mm={})
        fields = {}
        ends = {}
        for nh in (48, 96, 192):
            cs, _ = nt.cases(nh)[name]
            for sub in (1, 2, 4):
                hs, r = residual(cs, sub)
                e['residual'][f'{nh}x{sub}'] = r
                fields[(nh, sub)] = hs.grad_phi(cs.outer)
            t0 = time.time()
            P = cs.run('neumann', 240, 1, 'none')
            ends[nh] = P[:len(cs.outer)]
            e.setdefault('rk4Seconds', {})[nh] = time.time() - t0
        ref = fields[(192, 4)]
        scale = float(np.max(np.linalg.norm(ref, axis=1)))
        for k, g in fields.items():
            if k != (192, 4):
                e['fieldVsFinest'][f'{k[0]}x{k[1]}'] = float(np.max(np.linalg.norm(g - ref, axis=1)) / scale)
        for nh in (48, 96):
            e['endpointVs192_mm'][nh] = float(np.max(np.linalg.norm(ends[nh] - ends[192], axis=1)) * 1e3)
        res['cases'][name] = e
        print(name, {k: round(v['relL2'], 4) for k, v in e['residual'].items()}, e['endpointVs192_mm'], flush=True)
        json.dump(res, open(OUT, 'w'), indent=1)
    cs = nt.treble_case()
    e = dict(residual={}, fieldVsFinest={})
    fields = {}
    for sub in (1, 2, 4, 8):
        hs, r = residual(cs, sub)
        e['residual'][f'48x{sub}'] = r
        fields[sub] = hs.grad_phi(cs.outer)
    scale = float(np.max(np.linalg.norm(fields[8], axis=1)))
    for sub in (1, 2, 4):
        e['fieldVsFinest'][f'48x{sub}'] = float(np.max(np.linalg.norm(fields[sub] - fields[8], axis=1)) / scale)
    res['cases']['treble-hole-in-treble'] = e
    print('treble', {k: round(v['relL2'], 4) for k, v in e['residual'].items()}, e['fieldVsFinest'], flush=True)
    res['finished'] = time.strftime('%Y-%m-%d %H:%M:%S')
    json.dump(res, open(OUT, 'w'), indent=1)


if __name__ == '__main__':
    main()
