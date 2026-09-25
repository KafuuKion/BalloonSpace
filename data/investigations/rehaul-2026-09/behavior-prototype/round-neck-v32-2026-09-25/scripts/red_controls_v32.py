"""RN32-2026-09-25: red controls of the v3.2 per-frame gates (every gate has at least one red control).

  python3 red_controls_v32.py [--frames 300] [--part faults|impl|all]   -> results/red-controls.json (merged), prints the table

Model faults (run_v32 fault names, the same timelines and gates, --frames per mode, allowances of the v3.2 main model):
  neg_lateral     sign error in the lateral interpolation of three tube rows                   -> simple, orient
  linear_front    the front profile linear in x (a cone front)                                 -> curvature
  closing_v3      the v3 max closing (concave foot + convex shoulder) as the max key frame      -> reversal, curvature
  overshoot       the bulged state 5 % wider than the max key frame                            -> edgesD, triArea
  no_ratchet      edges may shorten behind the front                                           -> edgesTime
  undershoot      an S profile that dips below the unbulged state at its foot                  -> edgesD, progress
  no_axial_front  axial increments at the row progress (no meridional axial front)             -> triStretch
  mesh_v3         the v3 asset's interior mesh                                                 -> triStretch, triArea
  nonmonotone     the control runs backwards for a while                                       -> progress
  short_front     front length x 0.3                                                           -> frontLength
  start_in_tube   (a)(b): the front centre starts inside the tube                              -> frontThroughBand
  body_creeps     (c): the body creeps to 0.13 while the front fills the tube                  -> bodyBeforeTube
  no_waist        (c): the v3.1 bulged side (band at its max flare, no waist construction)     -> parkedWaist, noWaistAfterPark
  sharp_waist     (c): the waist with sigma = 0 (plain maximum, a corner at the join)          -> curvature
  no_fade         (c-i): the parked front's rows above the tube frozen while the body grows    -> noWaistAfterPark, endAtMax
  steep_cii       (c-ii): the bottom-up exponent x 4 (a steep progress gradient)               -> noFront (or convex)
Implementations through the v3.2 gates (allowances of the v3.2 main model):
  v3.1  round-neck-v31-2026-09-25/scripts/model_v31.py (its timelines a, b, ci, cii): I1 c-ii 9.60 s (t = 0.75) pointed
        dome and the t ~ 0.37 row-50 fold (curvature, convex, noFront), I2 c-i narrowing after the park (noWaistAfterPark
        / reversal without an exempt zone), the parked bulge above the band top (parkedWaist)
  v3    round-neck-v3-2026-09-25/scripts/kinematic_v3.py: F7 (the 22.4 deg corner where the front meets the closing ->
        curvature), F1..F5 as before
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
import model_v32 as MV  # noqa: E402
import run_v32 as R  # noqa: E402

FAULTS = [('neg_lateral', {}, ['simple', 'orient']),
          ('linear_front', {}, ['curvature']),
          ('closing_v3', dict(closing='v3'), ['reversal', 'curvature']),
          ('overshoot', {}, ['edgesD', 'triArea']),
          ('no_ratchet', {}, ['edgesTime']),
          ('undershoot', {}, ['edgesD', 'progress']),
          ('no_axial_front', {}, ['triStretch']),
          ('mesh_v3', dict(mesh='v3'), ['triStretch', 'triArea']),
          ('nonmonotone', {}, ['progress']),
          ('short_front', {}, ['frontLength']),
          ('start_in_tube', {}, ['frontThroughBand']),
          ('body_creeps', {}, ['bodyBeforeTube']),
          ('no_waist', {}, ['parkedWaist', 'noWaistAfterPark']),
          ('sharp_waist', {}, ['curvature']),
          ('no_fade', {}, ['noWaistAfterPark', 'endAtMax']),
          ('steep_cii', {}, ['noFront', 'convex'])]
READ = ('curvWorst', 'curvWorstT', 'curvWorstAt', 'curvZoneMin', 'convexMin', 'convexT', 'frontGMax', 'frontGT', 'waistDipMax',
        'waistBumpMax', 'waistT', 'parkedAt', 'turnMax', 'revBody', 'revClosing', 'edgeMinD', 'edgeMaxD', 'timeEdgeMin',
        'triSqrtAreaMax', 'triMinOther', 'triMinTube', 'triMinClose', 'progressDrop', 'frontLenMin', 'frontLenMax',
        'bodyBeforeBandMax', 'endDeviation_mm')


def ref_allowances(m, ref):
    m.turn_allow, m.rev_allow, m.c_zone = ref.turn_allow, ref.rev_allow, ref.c_zone


def run_fault(name, kw, frames, ref):
    m = MV.Model(**kw)
    m.calibrate()
    ref_allowances(m, ref)
    fault = None if name in ('closing_v3', 'mesh_v3') else name
    times = np.linspace(0.0, 1.0, frames)
    out = {}
    for md in ('a', 'b', 'ci', 'cii'):
        g = R.run_mode(m, md, times, fault)
        P = R.passed(m, md, g)
        out[md] = dict(failed=[k for k, v in P.items() if not v], readings={k: g.get(k) for k in READ})
    return out


class V31Source:
    """model_v31 timelines as a run_v32 source: stage 'body front' (the v3.1 c-ii front running up the body) is a moving
    front after the park (stage 'rise' for the post-park gates, still exempt from the reversal gate as a moving front),
    the waist top is the band top"""
    def __init__(self):
        sys.path.insert(0, os.path.join(PROTO, 'round-neck-v31-2026-09-25', 'scripts'))
        import model_v31 as M1
        self.m = M1.Model()
        self.m.calibrate()

    def control(self, mode, s, fault=None):
        p, info = self.m.control(mode, s)
        info = dict(info)
        if info['stage'] == 'body front':
            info['stage'] = 'rise'
            info['active'] = True
        elif info['stage'] == 'parked':
            info['active'] = False
        info.setdefault('kWaist', MV.ROW_BAND_TOP)
        return p, info

    def state(self, p, info, mem=None):
        i2 = dict(info)
        if i2['stage'] == 'rise':
            i2['stage'] = 'body front'
        return self.m.state(p, i2, mem)


def instant(m, src, mode, t, n=None):
    """gate readings of one instant (ratchet run from 0)"""
    mem = {}
    n = n or max(2, int(600 * t) + 2)
    for tt in np.linspace(0.0, t, n):
        p, info = src.control(mode, tt)
        B = src.state(p, info, mem)
    r = m.check(B, info)
    we = m.waist_readings(B, to_equator=True)
    return dict(t=t, waistDipToEquator=we['waistDip'], waistBumpToEquator=we['waistBump'], waistBumpAtToEquator=we['waistBumpAt'], curvWorst=r['curvWorst'], curvWorstAt=r['curvWorstAt'], curvZone={MV.ZONES[z]: r['curvZone'][z] for z in range(len(MV.ZONES))},
                convexMin=r['convexMin'], convexAt=r['convexAt'], frontG=r['frontG'], waistDip=r['waistDip'], waistBump=r['waistBump'],
                waistBumpAt=r['waistBumpAt'], revBodyAll=r['revBodyAll'])


def run_v31(frames, ref):
    src = V31Source()
    m = MV.Model()
    m.calibrate()
    ref_allowances(m, ref)
    times = np.linspace(0.0, 1.0, frames)
    res = {}
    for md in ('a', 'b', 'ci', 'cii'):
        g = R.run_mode(m, md, times, None, src=src)
        P = R.passed(m, md, g)
        res[md] = dict(failed=[k for k, v in P.items() if not v], readings={k: g.get(k) for k in READ})
    res['instants'] = {'cii t=0.75 (9.60 s)': instant(m, src, 'cii', 0.75),
                       'cii t=0.64 (top 16.9 deg)': instant(m, src, 'cii', 0.64),
                       'ci t=0.385 (row 50 fold)': instant(m, src, 'ci', 0.385),
                       'ci t=0.45 (parked bulge)': instant(m, src, 'ci', 0.45),
                       'ci t=0.615 (post-park narrowing peak)': instant(m, src, 'ci', 0.615)}
    return res


def run_v3(frames, ref):
    """the v3 kinematic model through the v3.2 gates (v3 asset, v3 interior mesh, v3.2 allowances)"""
    sys.path.insert(0, os.path.join(PROTO, 'round-neck-v3-2026-09-25', 'scripts'))
    import kinematic_v3 as K3
    C3 = K3.Chain(K3.ASSET)
    C3.init_cap()
    m3 = MV.Model(closing='v3', mesh='v3')
    ref_allowances(m3, ref)
    band = np.arange(MV.ROW_TUBE_TOP, MV.ROW_BAND_TOP + 1)
    res = {}
    for md in ('a', 'b', 'c'):
        g = dict(curvWorst=9.0, curvWorstT=None, curvWorstAt=None, convexMin=90.0, revBody=0.0, revClosing=0.0, triMinOther=9.0,
                 triMinTube=9.0, triSqrtAreaMax=0.0, timeEdgeMin=9.0, frontLenMin=9.0, frontLenMax=0.0, bodyBeforeBandMax=0.0,
                 simple=True, orient=True, turnMax=0.0)
        prev = None
        for n, s in enumerate(np.linspace(0.0, 1.0, frames)):
            P, info = C3.control(md, s)
            B = C3.state(P)
            F = np.asarray(info['F'])[:MV.NROW]
            i3 = dict(F=F, pB=info['PB'], pU=info['PU'], active=bool(info['active']), stage='front')
            r = m3.check(B, i3, prev)
            if r['curvWorst'] < g['curvWorst']:
                g['curvWorst'], g['curvWorstT'], g['curvWorstAt'] = r['curvWorst'], float(s), r['curvWorstAt']
            g['convexMin'] = min(g['convexMin'], r['convexMin'])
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
        if g['curvWorst'] < 1.0:
            failed.append('curvature')
        if g['convexMin'] < -MV.CONVEX_TOL:
            failed.append('convex')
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
            failed.append('bodyBeforeTube')
        if md in ('a', 'b'):
            g['frontStartZeta'] = float(C3.zeta_start)
            g['bandTopZeta'] = float(C3.land['bandTop'])
            if C3.zeta_start < C3.land['bandTop'] - 1e-9:
                failed.append('frontThroughBand')
        res[md] = dict(failed=failed, readings=g)
    # F7: the frame of the 22.4 deg corner (t = 0.138, vertex 147 at the closing / front junction)
    P, info = C3.control('c', 0.138)
    B = C3.state(P)
    ratio, Rr, wref, th = m3.curvature(B - 0.5 * (B[0] + B[MV.NV - 1]))
    q = ratio / m3.c_zone[m3.vzone]
    res['F7'] = dict(t=0.138, vertex=147, turnDeg=float(th[147]), ratio=float(ratio[147]), c=float(m3.c_zone[m3.vzone[147]]),
                     gateValue=float(q[147]), red=bool(q[147] < 1.0))
    return res


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--frames', type=int, default=300)
    ap.add_argument('--part', default='all')
    ap.add_argument('--names', default='', help='comma-separated fault names (default all)')
    a = ap.parse_args()
    path = os.path.join(BASE, 'results', 'red-controls.json')
    out = json.load(open(path)) if os.path.exists(path) and a.part != 'all' else dict(frames=a.frames, faults={})
    ref = MV.Model()
    if a.part in ('all', 'faults'):
        for name, kw, targets in FAULTS:
            if a.names and name not in a.names.split(','):
                continue
            r = run_fault(name, kw, a.frames, ref)
            red = {md: [t for t in targets if t in r[md]['failed']] for md in r}
            out['faults'][name] = dict(targets=targets, results=r, targetRed=red, red=bool(any(len(v) > 0 for v in red.values())))
            print('%-15s targets %-36s red in %s  (all failed: %s)' % (name, ','.join(targets), {md: v for md, v in red.items() if v},
                                                                       {md: r[md]['failed'] for md in r if r[md]['failed']}), flush=True)
    if a.part in ('all', 'impl'):
        out['v31'] = run_v31(a.frames, ref)
        for md in ('a', 'b', 'ci', 'cii'):
            print('v3.1 (%s) failed %s' % (md, out['v31'][md]['failed']), flush=True)
        for k, v in out['v31']['instants'].items():
            print('   v3.1', k, json.dumps({kk: (round(vv, 3) if isinstance(vv, float) else vv) for kk, vv in v.items() if kk != 'curvZone'}), flush=True)
        out['v3'] = run_v3(a.frames, ref)
        for md in ('a', 'b', 'c'):
            print('v3 (%s) failed %s' % (md, out['v3'][md]['failed']), flush=True)
        print('   v3 F7', out['v3']['F7'])
    with open(path, 'w') as f:
        json.dump(out, f, ensure_ascii=False, indent=1, default=float)


if __name__ == '__main__':
    main()
