"""RN31-2026-09-25: red controls of the v3.1 per-frame gates (task G: every gate has a red control; the v3 implementation is
one of them).

  python3 red_controls_v31.py [--frames 300]      -> results/red-controls.json, prints the table

Model faults (run_v31 --fault, the same timelines and gates, 300 frames per mode):
  neg_lateral     a sign error in the lateral interpolation of three tube rows             -> simple, orient
  linear_front    the front profile linear in x (a cone front)                             -> turning
  closing v3      the v3 max closing (concave foot + convex shoulder) as the max key frame  -> reversal (closing), turning
                  (allowances of the v3.1 key frames)
  overshoot       the bulged state 5 % wider than the max key frame                        -> edgesD, triArea
  no_ratchet      edges may shorten behind the front (no meridional ratchet)               -> edgesTime
  undershoot      an S profile that dips below the unbulged state at its foot              -> edgesD, progress
  no_axial_front  axial increments at the row progress (no meridional axial front)         -> triStretch
  mesh v3         the v3 asset's interior mesh (sparse rows, triangles over up to 8 rows)  -> triStretch, triArea
  nonmonotone     the control runs backwards for a while                                   -> progress
  short_front     front length x 0.3                                                       -> frontLength
  start_in_tube   (a)(b): the front centre starts inside the tube                          -> frontThroughBand
  body_creeps     (c): the body creeps to 0.13 while the front fills the neck chain       -> bodyBeforeBand
  no_fade         (c-i): the parked front's rows frozen while the body grows               -> parkedNarrowingFades, endAtMax
The v3 implementation (round-neck-v3-2026-09-25/scripts/kinematic_v3.py, its asset and interior mesh) through the same
gates with the v3.1 allowances: F1 (shoulder: reversal), F2 (triangles), F3 (front length), F4 (front starts in the tube),
F5 (body before the band), F7 (turning), and time monotonicity.
"""
import argparse
import json
import os
import sys

import numpy as np

HERE = os.path.dirname(os.path.abspath(__file__))
BASE = os.path.dirname(HERE)
PROTO = os.path.dirname(BASE)
sys.path.insert(0, HERE)
import model_v31 as MV  # noqa: E402
import run_v31 as R  # noqa: E402

FAULTS = [('neg_lateral', {}, ['simple', 'orient']),
          ('linear_front', {}, ['turning']),
          ('closing_v3', dict(closing='v3'), ['reversal', 'turning']),
          ('overshoot', {}, ['edgesD', 'triArea']),
          ('no_ratchet', {}, ['edgesTime']),
          ('undershoot', {}, ['edgesD', 'progress']),
          ('no_axial_front', {}, ['triStretch']),
          ('mesh_v3', dict(mesh='v3'), ['triStretch', 'triArea']),
          ('nonmonotone', {}, ['progress']),
          ('short_front', {}, ['frontLength']),
          ('start_in_tube', {}, ['frontThroughBand']),
          ('body_creeps', {}, ['bodyBeforeBand']),
          ('no_fade', {}, ['parkedNarrowingFades', 'endAtMax'])]


def run_fault(name, kw, frames):
    m = MV.Model(**kw)
    m.calibrate()
    ref = MV.Model()
    m.turn_allow, m.rev_allow = ref.turn_allow, ref.rev_allow
    fault = None if name in ('closing_v3', 'mesh_v3') else name
    times = np.linspace(0.0, 1.0, frames)
    out = {}
    for md in ('a', 'b', 'ci', 'cii'):
        g = R.run_mode(m, md, times, fault)
        P = R.passed(m, md, g)
        out[md] = dict(failed=[k for k, v in P.items() if not v],
                       readings={k: g[k] for k in ('turnMax', 'revBody', 'revClosing', 'edgeMinD', 'edgeMaxD', 'timeEdgeMin', 'triSqrtAreaMax',
                                                    'triMinOther', 'triMinTube', 'triMinClose', 'progressDrop', 'frontLenMin', 'frontLenMax',
                                                    'bodyBeforeBandMax', 'endDeviation_mm')})
    return out


def run_v3(frames):
    """the v3 kinematic model through the v3.1 gates (v3 asset, v3 interior mesh, v3.1 allowances)"""
    sys.path.insert(0, os.path.join(PROTO, 'round-neck-v3-2026-09-25', 'scripts'))
    import kinematic_v3 as K3
    C3 = K3.Chain(K3.ASSET)
    C3.init_cap()
    m3 = MV.Model(closing='v3', mesh='v3')
    ref = MV.Model()
    m3.turn_allow, m3.rev_allow = ref.turn_allow, ref.rev_allow
    band = np.arange(MV.ROW_TUBE_TOP, MV.ROW_BAND_TOP + 1)
    res = {}
    for md in ('a', 'b', 'c'):
        g = dict(turnMax=0.0, revBody=0.0, revClosing=0.0, triMinOther=9.0, triMinTube=9.0, triSqrtAreaMax=0.0, timeEdgeMin=9.0,
                 frontLenMin=9.0, frontLenMax=0.0, bodyBeforeBandMax=0.0, simple=True, orient=True)
        prev = None
        for n, s in enumerate(np.linspace(0.0, 1.0, frames)):
            P, info = C3.control(md, s)
            B = C3.state(P)
            F = np.asarray(info['F'])[:MV.NROW]
            i3 = dict(F=F, pB=info['PB'], pU=info['PU'], active=bool(info['active']), stage='front')
            r = m3.check(B, i3, prev)
            for k in ('turnMax', 'revBody', 'revClosing', 'triSqrtAreaMax'):
                g[k] = max(g[k], r[k])
            for k in ('triMinOther', 'triMinTube'):
                g[k] = min(g[k], r[k])
            g['orient'] &= r['orient']
            if n % 3 == 0:
                g['simple'] &= m3.simple(B)
            if prev is not None:
                g['timeEdgeMin'] = min(g['timeEdgeMin'], r['timeEdgeMin'])
            prev = B
            rd = C3.readings(B, info)
            fl = rd['frontLengthOverBulgeDiameter']
            if info['active'] and fl is not None:
                g['frontLenMin'] = min(g['frontLenMin'], fl)
                g['frontLenMax'] = max(g['frontLenMax'], fl)
            Pr = np.asarray(P)[:MV.NROW]
            if md == 'c' and Pr[band].min() < 0.99:
                g['bodyBeforeBandMax'] = max(g['bodyBeforeBandMax'], float(Pr[m3.row_eq]))
        failed = []
        if g['turnMax'] > m3.turn_allow:
            failed.append('turning')
        if g['revBody'] > m3.rev_allow['body'] or g['revClosing'] > m3.rev_allow['closing']:
            failed.append('reversal')
        if g['triSqrtAreaMax'] > MV.LMAX:
            failed.append('triArea')
        if g['triMinOther'] < 1 - R.TRI_TOL or g['triMinTube'] < 0.98:
            failed.append('triStretch')
        if g['timeEdgeMin'] < 1 - R.TOL:
            failed.append('edgesTime')
        if g['frontLenMax'] > 0 and not (g['frontLenMin'] >= 0.5 and g['frontLenMax'] <= 1.0):
            failed.append('frontLength')
        if md == 'c' and g['bodyBeforeBandMax'] > 0.05:
            failed.append('bodyBeforeBand')
        if md in ('a', 'b'):
            g['frontStartZeta'] = float(C3.zeta_start)
            g['bandTopZeta'] = float(C3.land['bandTop'])
            if C3.zeta_start < C3.land['bandTop'] - 1e-9:
                failed.append('frontThroughBand')
        res[md] = dict(failed=failed, readings=g)
    return res


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--frames', type=int, default=300)
    a = ap.parse_args()
    out = dict(frames=a.frames, faults={}, v3=None)
    for name, kw, targets in FAULTS:
        r = run_fault(name, kw, a.frames)
        red = {md: [t for t in targets if t in r[md]['failed']] for md in r}
        out['faults'][name] = dict(targets=targets, results=r, targetRed={md: v for md, v in red.items()},
                                   red=bool(any(len(v) > 0 for v in red.values())))
        print('%-15s targets %-40s red in %s' % (name, ','.join(targets), {md: v for md, v in red.items() if v}), flush=True)
    out['v3'] = run_v3(a.frames)
    for md, r in out['v3'].items():
        print('v3 (%s) failed %s' % (md, r['failed']), flush=True)
    with open(os.path.join(BASE, 'results', 'red-controls.json'), 'w') as f:
        json.dump(out, f, ensure_ascii=False, indent=1, default=float)


if __name__ == '__main__':
    main()
