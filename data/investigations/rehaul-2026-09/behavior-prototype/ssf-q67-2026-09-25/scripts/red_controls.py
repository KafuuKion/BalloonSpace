"""SSF-Q67 batch: static red controls R-LF13 to R-LF13g and R-LF14d (local-fill design section 8), each on the seven
shapes. Red assets come from the Python generator with the fault parameters of ssf_generator.py (header); every asset
is certified by the Python certifier and by the Swift certifier (ssf certcases, product rules), both at the design
fraction. R-LF14b and R-LF14c belong to the P3ChamberResponse harness (lf0c/).

Review fixes (S1, S4): three asset mutants of the design asset (MUTANTS), certified the same way:
  R-S1a  max and maxNeckDisplacement both halved (neck term x 0.5), certified without a sidecar: C7, C8 and C11 red;
  R-S1b  the R-LF13 asset (no neck term, no field) certified without a sidecar: C7, C8, C11 and C12 red;
  R-S4   M_SSF body rows (u < u_J - L_b, certifier frame) stretched 1% along the nozzle axis about their centroid, the
         cross factor solved so that the net area of M_SSF is unchanged, Delta unchanged, sidecar given: C12 red through body269OK on the hole-free
         shapes; on treble and donut the body term is report only (no closed form), recorded but not required.

  python3 red_controls.py <tmp>      writes ../results/red-controls.json and prints one line per control and shape
"""
import json
import math
import os
import subprocess
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
BASE = os.path.dirname(HERE)
PROTO = os.path.dirname(BASE)
WT = os.path.abspath(os.path.join(PROTO, '..', '..', '..', '..'))
sys.path.insert(0, os.path.join(PROTO, 'candidate-tri-state-reference-ssf-2026-09-23', 'scripts'))
import ssf_generator as gen  # noqa: E402
import ssf_certifier as cert  # noqa: E402

SEVEN = ['round', 'notes', 'bunny', 'heart', 'treble', 'rabbit-cookie', 'donut']
SB = math.sqrt(gen.RHO_A)
LREF = SB * gen.LSTD
# (id, description, generator params, the checks that must turn red)
CONTROLS = [
    ('R-LF13', 'max kept proportional (SSF round-2 max, no neck term)', dict(neck_max=False), ['C11', 'C12']),
    ('R-LF13b', 'neck stretch capped at 0.8 LREF', dict(fault_neck_sigma_max=0.8 * LREF * gen.SIGMA_NECK), ['C11', 'C12']),
    ('R-LF13c', 'the revised draft +20% bulge (neck max/normal 1.2 S_B)', dict(fault_neck_sigma_max=1.2 * SB), ['C11', 'C12']),
    ('R-LF13d', 'knot block also stretched to LREF', dict(fault_knot_sigma_max=LREF * gen.DEFAULTS['sigma_n']), ['C11', 'C12']),
    ('R-LF13e', 'tie ramp 0.05 L_k in the max only, sidecar Lk_factor 1', dict(fault_neck_ramp_Lk=0.05), ['C11']),
    ('R-LF13f', 'Lk_factor 0.05, declared in the sidecar', dict(Lk_factor=0.05), ['C8', 'C11']),
    ('R-LF13g', 'rest reference = unstretchedEdgeLength (sigma_neck = sigma_b)', dict(sigma_neck=gen.SIGMA_B), ['C12']),
    ('R-LF14d', 'Q67 max aligned to rho_A by the whole net area', dict(fault_area_rescale=True), ['C8']),
]


def _mut_half_neck(a):
    for P, Q in zip(a['keyframes']['max'], a['maxNeckDisplacement']):
        P['x'] -= 0.5 * Q['x']
        P['y'] -= 0.5 * Q['y']
        Q['x'] *= 0.5
        Q['y'] *= 0.5
    return a


def _mut_body_stretch(a, e=0.01):
    A = cert.Asset(a)
    jn = cert.junction(A, cert.FRAME_DEFAULTS['beta_J'])
    Lb = cert.FRAME_DEFAULTS['Lb_factor'] * 2 * jn['a1']
    u = (A.N - jn['O']) @ A.ax
    body = [i for i in range(A.nb) if u[i] < jn['uJ'] - Lb]
    c = A.MS[body].mean(0)
    target = A.net(A.MS)

    def moved(k):
        X = A.MS.copy()
        for i in body:
            r = A.MS[i] - c
            X[i] = c + (1 + e) * (r @ A.ax) * A.ax + k * (r @ A.pp) * A.pp
        return X
    # cross factor k by the secant method so that the net area of M_SSF is kept exactly (C8 and the C6 body scale then
    # see no change; the knot block is not a body row)
    k0, k1 = 1 / (1 + e), 1 / (1 + e) * 0.999
    f0, f1 = A.net(moved(k0)) - target, A.net(moved(k1)) - target
    for _ in range(50):
        if f1 == f0:
            break
        k0, k1, f0 = k1, k1 - f1 * (k1 - k0) / (f1 - f0), f1
        f1 = A.net(moved(k1)) - target
        if abs(f1) <= 1e-15 * target:
            break
    X = moved(k1)
    for i in body:
        q = X[i] + A.Dx[i]
        a['keyframes']['max'][i] = dict(x=float(q[0]), y=float(q[1]))
    return a


# (id, description, generator params, mutator, certify with the sidecar, must-fail checks, extra flag that must be False,
#  shapes where it is required)
MUTANTS = [
    ('R-S1a', 'neck term halved (max and maxNeckDisplacement), no sidecar', dict(), _mut_half_neck, False, ['C7', 'C8', 'C11'], None, SEVEN),
    ('R-S1b', 'R-LF13 asset (no neck term, no field), no sidecar', dict(neck_max=False), None, False, ['C7', 'C8', 'C11', 'C12'], None, SEVEN),
    ('R-S4', 'M_SSF body rows stretched 1% along the axis, area kept, Delta unchanged', dict(), _mut_body_stretch, True, ['C12'],
     'body269OK', [s for s in SEVEN if s not in ('treble', 'donut')]),
]


def jsonable(x):
    return json.loads(json.dumps(x, default=lambda o: o.tolist() if hasattr(o, 'tolist') else float(o)))


def summary(c):
    k = c['checks']
    out = dict(failed=c['failed'])
    if 'C8' in k:
        out['C8'] = dict(netRatioRelDev=k['C8'].get('netRatioRelDev'), frameConstantsAtDesignDefault=k['C8'].get('frameConstantsAtDesignDefault'),
                         declaredMatchesDesign=k['C8'].get('declaredMatchesDesign'), designMapDev=k['C8'].get('designMapDev'))
    if 'C11' in k:
        out['C11'] = dict(hasField=k['C11']['hasField'], maxDevRelA1=k['C11'].get('maxDevRelA1'), sidecarMissing=k['C11'].get('sidecarMissing'))
    for x in ('C7', 'C8'):
        if k.get(x, {}).get('sidecarMissing'):
            out.setdefault(x, {})['sidecarMissing'] = True
    if 'C12' in k:
        c12 = k['C12']
        tc = c12.get('triangleClasses', {})
        out['C12'] = dict(devFromLREF={n: tc[n]['devFromLREF'] for n in tc}, knotSimilarityDev=c12.get('knotSimilarityDev'),
                          knotPairRatioMax=max(c12['knotPairRatios']) if c12.get('knotPairRatios') else None,
                          eL=(c12.get('upperNeck') or {}).get('eL'), eW50=((c12.get('upperNeck') or {}).get('eW') or {}).get('q50'),
                          turnIncreaseMaxDeg=c12.get('turnIncreaseMaxDeg'), chainJumpRatio=c12.get('chainJumpRatio'),
                          body269DevFromOne=c12.get('body269DevFromOne'), bodySimilarityResidualRelA1=c12.get('bodySimilarityResidualRelA1'),
                          flags={f: c12.get(f) for f in ('classOK', 'knotOK', 'c1OK', 'waistOK', 'flareOK', 'turnOK', 'chainJumpOK', 'body269OK', 'visibilityOK')})
    return out


def main():
    tmp = os.path.abspath(sys.argv[1])
    os.makedirs(tmp, exist_ok=True)
    ssf = subprocess.run(['bash', os.path.join(PROTO, 'ssf-swift-port-2026-09-24', 'scripts', 'build.sh')], check=True, capture_output=True,
                         text=True).stdout.split()[-1]
    cases, res = [], dict(lambdaRef=LREF, S_B=SB, controls={})
    for cid, desc, prm, expect in CONTROLS:
        res['controls'][cid] = dict(description=desc, params=prm, mustFail=expect, shapes={})
        for s in SEVEN:
            ref = os.path.join(WT, 'Resources', 'meshes', s + '.balloonmesh')
            a, sc, _ = gen.generate(ref, prm)
            sc = jsonable(sc)
            ap = os.path.join(tmp, f'{cid}-{s}.balloonmesh')
            gen.write_asset(a, ap)
            gen.write_sidecar(sc, os.path.join(tmp, f'{cid}-{s}.ssf.json'))
            r = cert.certify(a, 'generator', sc, ref)
            res['controls'][cid]['shapes'][s] = dict(python=summary(jsonable(r)))
            cases.append(dict(id=f'{cid}-{s}', asset=ap, sidecar=os.path.join(tmp, f'{cid}-{s}.ssf.json'), mode='generator', reference=ref, rules='product'))
    for cid, desc, prm, mut, with_sc, expect, flag, req in MUTANTS:
        res['controls'][cid] = dict(description=desc, params=prm, mustFail=expect, mustBeFalse=flag, requiredOn=req,
                                    sidecarGiven=with_sc, shapes={})
        for s in SEVEN:
            ref = os.path.join(WT, 'Resources', 'meshes', s + '.balloonmesh')
            a, sc, _ = gen.generate(ref, prm)
            a = jsonable(a)
            sc = jsonable(sc)
            if mut is not None:
                a = mut(a)
            ap = os.path.join(tmp, f'{cid}-{s}.balloonmesh')
            with open(ap, 'w') as f:
                json.dump(a, f)
            gen.write_sidecar(sc, os.path.join(tmp, f'{cid}-{s}.ssf.json'))
            r = cert.certify(ap, 'generator', sc if with_sc else None, ref)
            res['controls'][cid]['shapes'][s] = dict(python=summary(jsonable(r)), pythonPassedAll=r['passedAll'])
            cs = dict(id=f'{cid}-{s}', asset=ap, mode='generator', reference=ref, rules='product')
            if with_sc:
                cs['sidecar'] = os.path.join(tmp, f'{cid}-{s}.ssf.json')
            cases.append(cs)
    cp = os.path.join(tmp, 'cases-red.json')
    json.dump(cases, open(cp, 'w'), indent=1)
    subprocess.run([ssf, 'certcases', cp, os.path.join(tmp, 'sw')], check=True, capture_output=True, text=True,
                   env=dict(os.environ, VECLIB_MAXIMUM_THREADS='1'))
    allred = True
    for cid, desc, prm, expect in CONTROLS:
        e = res['controls'][cid]
        red = True
        for s in SEVEN:
            sw = jsonable(json.load(open(os.path.join(tmp, 'sw', f'{cid}-{s}.cert.json'))))
            e['shapes'][s]['swift'] = summary(sw)
            ok = all(x in e['shapes'][s]['python']['failed'] and x in e['shapes'][s]['swift']['failed'] for x in expect)
            e['shapes'][s]['red'] = ok
            red &= ok
            p = e['shapes'][s]['python']
            c12 = p.get('C12', {})
            print(cid, s, 'python', p['failed'], 'swift', e['shapes'][s]['swift']['failed'], 'red' if ok else 'NOT RED',
                  'neck %+.3f band %+.3f' % (c12.get('devFromLREF', {}).get('neck', float('nan')), c12.get('devFromLREF', {}).get('band', float('nan'))) if c12 else '',
                  'knot %.3f' % c12['knotPairRatioMax'] if c12.get('knotPairRatioMax') else '', 'eL %+.3f eW %+.3f' % (c12['eL'], c12['eW50']) if c12.get('eL') is not None else '',
                  'C8dev %.2e' % p['C8']['netRatioRelDev'] if 'C8' in p else '', 'C11 %.2e' % p['C11']['maxDevRelA1'] if p.get('C11', {}).get('maxDevRelA1') is not None else '',
                  flush=True)
        e['allRed'] = red
        allred &= red
    for cid, desc, prm, mut, with_sc, expect, flag, req in MUTANTS:
        e = res['controls'][cid]
        red = True
        for s in SEVEN:
            swc = jsonable(json.load(open(os.path.join(tmp, 'sw', f'{cid}-{s}.cert.json'))))
            e['shapes'][s]['swift'] = summary(swc)
            e['shapes'][s]['swiftPassedAll'] = swc['passedAll']
            p, w = e['shapes'][s]['python'], e['shapes'][s]['swift']
            ok = all(x in p['failed'] and x in w['failed'] for x in expect)
            if flag:
                ok = ok and p['C12']['flags'][flag] is False and w['C12']['flags'][flag] is False
            ok = ok and not e['shapes'][s]['pythonPassedAll'] and not e['shapes'][s]['swiftPassedAll']
            e['shapes'][s]['red'] = ok
            e['shapes'][s]['required'] = s in req
            if s in req:
                red &= ok
            c12p = p.get('C12', {})
            print(cid, s, 'python', p['failed'], 'swift', w['failed'], ('red' if ok else 'NOT RED') + ('' if s in req else ' (not required)'),
                  'body269 %s' % c12p.get('flags', {}).get('body269OK') if c12p else '', flush=True)
        e['allRed'] = red
        allred &= red
    res['allRed'] = allred
    with open(os.path.join(BASE, 'results', 'red-controls.json'), 'w') as f:
        json.dump(res, f, indent=1, default=float)
    print('all red', allred)


if __name__ == '__main__':
    main()
