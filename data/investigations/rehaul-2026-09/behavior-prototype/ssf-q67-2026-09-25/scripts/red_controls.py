"""SSF-Q67 batch: static red controls R-LF13 to R-LF13g and R-LF14d (local-fill design section 8), each on the seven
shapes. Red assets come from the Python generator with the fault parameters of ssf_generator.py (header); every asset
is certified by the Python certifier and by the Swift certifier (ssf certcases, product rules), both at the design
fraction. R-LF14b and R-LF14c belong to the P3ChamberResponse harness (lf0c/).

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


def jsonable(x):
    return json.loads(json.dumps(x, default=lambda o: o.tolist() if hasattr(o, 'tolist') else float(o)))


def summary(c):
    k = c['checks']
    out = dict(failed=c['failed'])
    if 'C8' in k:
        out['C8'] = dict(netRatioRelDev=k['C8'].get('netRatioRelDev'), frameConstantsAtDesignDefault=k['C8'].get('frameConstantsAtDesignDefault'),
                         declaredMatchesDesign=k['C8'].get('declaredMatchesDesign'), designMapDev=k['C8'].get('designMapDev'))
    if 'C11' in k:
        out['C11'] = dict(hasField=k['C11']['hasField'], maxDevRelA1=k['C11'].get('maxDevRelA1'))
    if 'C12' in k:
        c12 = k['C12']
        tc = c12.get('triangleClasses', {})
        out['C12'] = dict(devFromLREF={n: tc[n]['devFromLREF'] for n in tc}, knotSimilarityDev=c12.get('knotSimilarityDev'),
                          knotPairRatioMax=max(c12['knotPairRatios']) if c12.get('knotPairRatios') else None,
                          eL=(c12.get('upperNeck') or {}).get('eL'), eW50=((c12.get('upperNeck') or {}).get('eW') or {}).get('q50'),
                          turnIncreaseMaxDeg=c12.get('turnIncreaseMaxDeg'), chainJumpRatio=c12.get('chainJumpRatio'),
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
    res['allRed'] = allred
    with open(os.path.join(BASE, 'results', 'red-controls.json'), 'w') as f:
        json.dump(res, f, indent=1, default=float)
    print('all red', allred)


if __name__ == '__main__':
    main()
