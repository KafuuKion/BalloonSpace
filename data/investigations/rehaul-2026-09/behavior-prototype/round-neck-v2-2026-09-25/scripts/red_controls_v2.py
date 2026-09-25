"""RN2-2026-09-25 red controls of the v2 round certification (results/red-controls.json).

  python3 red_controls_v2.py [--balloonc PATH]
  RN2-R1  RN-2026-09-25 B0-L17 (the Q72 base) read with the new kink and edge gates in its own frame ('fullneck': zone
          u_J - L_b <= u < u_r - L_k, above its closing ramp and waist) -> must be red (kink and edges over lambda_max);
  RN2-R2  v2 generated with the old-style max ramp (fault_ramp='smoothstep_hk': smoothsteps of the axial and lateral scale
          over L_k = h_k) -> C11 and C12 (kinkOK, lambdaMaxOK) red;
  RN2-R3  v2 outline compiled without the neck densification (balloonc default: 96 vertices, curvature-weighted sampling,
          grid Steiner points only) -> C12 red (kinkOK) or generation / C1 failure;
  RN2-R4  v2 generated with the Q57 isotropic neck rest (sigma_ax = sigma_lat = lambda_std^-1/2) -> C8 and C12
          (neckUniformOK) red;
  RN2-R5  v2 generated without the Q67 neck term (neck_max=False) -> C11 and C12 red.
"""
import argparse
import json
import os
import sys
import tempfile

import numpy as np

HERE = os.path.dirname(os.path.abspath(__file__))
BASE = os.path.dirname(HERE)
PROTO = os.path.dirname(BASE)
sys.path.insert(0, HERE)
sys.path.insert(0, os.path.join(PROTO, 'candidate-tri-state-reference-ssf-2026-09-23', 'scripts'))
import build_v2 as B  # noqa: E402
import outlines_v2 as OL  # noqa: E402
import ssf_certifier_rn2 as C  # noqa: E402
import ssf_generator_rn2 as G  # noqa: E402

sys.path.insert(0, os.path.join(PROTO, 'round-neck-2026-09-25', 'scripts'))
import ssf_certifier_rn as C1  # noqa: E402


def gates_old_frame(path):
    """kink and edge gates of the v2 certifier applied to an RN-2026-09-25 asset in its own 'fullneck' frame"""
    A = C.Asset(path)
    jn = C1.junction(A, C1.FRAME_DEFAULTS['beta_J'], rule='fullneck')
    n = A.loops[0]['count']
    u = (A.N[:n] - jn['O']) @ A.ax
    thM = np.degrees(C.turning(A, A.M))
    # above its closing ramp u_r - L_k (the waist corner below exists in the normal key frame too)
    zone = np.nonzero((u >= jn['uJ'] - jn['Lb']) & (u < jn['u_r'] - jn['Lk']))[0]
    kmax = float(np.max(np.abs(thM[zone])))
    at = int(zone[int(np.argmax(np.abs(thM[zone])))])
    k = (A.M[A.noz['knot'][0]] + A.M[A.noz['knot'][1]]) / 2
    height_mm = float(-(A.M[at] - k) @ A.ax * 1e3)
    lam = [float(np.linalg.norm(A.M[(i + 1) % n] - A.M[i]) / np.linalg.norm(A.D[(i + 1) % n] - A.D[i])) for i in range(n)]
    lmax = A.d['lambdaMax']
    return dict(kinkMaxTurnDegM=kmax, kinkAt=at, kinkHeightAboveKnot_mm=height_mm, kinkOK=kmax <= C.KINK_MAX_DEG,
                edgeStretchMaxOverLambdaMax=max(lam) / lmax, edgesOver=[i for i, v in enumerate(lam) if v > lmax],
                edgeOK=max(lam) <= lmax, red=bool(kmax > C.KINK_MAX_DEG or max(lam) > lmax))


def cert(asset, sc, normal):
    c = C.certify(asset, 'generator', sc, normal)
    c12 = c['checks'].get('C12', {})
    return dict(failed=c['failed'], passedAllWithC2=c['passedAllWithC2'],
                c12Gates={k: v for k, v in c12.items() if k.endswith('OK')},
                kink=c12.get('kink'), edgeStretchMaxOverLambdaMax=c12.get('overLambdaMax', {}).get('edgeStretchMaxOverLambdaMax'),
                triangleStretchMaxOverLambdaMax=c12.get('overLambdaMax', {}).get('triangleStretchMaxOverLambdaMax'))


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--balloonc', default=B.default_balloonc())
    a = ap.parse_args()
    sc0 = json.load(open(os.path.join(BASE, 'assets', 'round-v2', 'round.ssf.json')))
    design = sc0['candidate']['design']
    out = {}
    r1 = gates_old_frame(os.path.join(PROTO, 'round-neck-2026-09-25', 'assets', 'B0-L17', 'round.balloonmesh'))
    out['RN2-R1'] = dict(fault='RN-2026-09-25 B0-L17 read with the v2 kink and edge gates (own fullneck frame)', must='red', **r1)
    with tempfile.TemporaryDirectory(prefix='rn2-red-') as tmp:
        normal, info, ov = B.compile_normal(a.balloonc, os.path.join(tmp, 'n'), design)
        for key, fault, params, must in (
                ('RN2-R2', 'old-style max ramp (smoothsteps over L_k = h_k)', dict(fault_ramp='smoothstep_hk'), 'C11, C12 red'),
                ('RN2-R4', 'Q57 isotropic neck rest sigma_ax = sigma_lat = lambda_std^-1/2',
                 dict(sigma_ax=G.LSTD ** -0.5, sigma_lat=G.LSTD ** -0.5), 'C8, C12 red'),
                ('RN2-R5', 'no Q67 neck term (neck_max False)', dict(neck_max=False), 'C11, C12 red')):
            try:
                asset, sc, _ = G.generate(normal, params)
                r = cert(asset, sc, normal)
                r['red'] = not r['passedAllWithC2']
            except G.GenerationFailure as e:
                r = dict(generationFailure=e.code, red=True)
            out[key] = dict(fault=fault, must=must, **r)
        # RN2-R3: the same outline compiled with the default balloonc sampling
        work = os.path.join(tmp, 'r3')
        for sub in ('svg', 'ov', 'out', 'prev'):
            os.makedirs(os.path.join(work, sub), exist_ok=True)
        right, _ = OL.outline(design)
        OL.write_svg(right, os.path.join(work, 'svg', 'round-ice-front.svg'))
        for k in ('vertexCount', 'neckSpacing', 'steinerSpacing', 'extraSteinerPoints'):
            ov.pop(k, None)
        with open(os.path.join(work, 'ov', 'round.json'), 'w') as f:
            json.dump(ov, f)
        import subprocess
        p = subprocess.run([a.balloonc, 'round', '--assets', os.path.join(work, 'svg'), '--overrides', os.path.join(work, 'ov'),
                            '--out', os.path.join(work, 'out'), '--preview', os.path.join(work, 'prev'), '--report',
                            os.path.join(work, 'report.md')], capture_output=True, text=True)
        if p.returncode:
            out['RN2-R3'] = dict(fault='default sampling (96 vertices)', must='C12 red', compileFailure=p.stderr[-300:], red=True)
        else:
            n3 = os.path.join(work, 'out', 'round.balloonmesh')
            try:
                asset, sc, _ = G.generate(n3)
                r = cert(asset, sc, n3)
                r['red'] = not r['passedAllWithC2']
                r['vertexCount'] = asset['vertexCount']
            except G.GenerationFailure as e:
                r = dict(generationFailure=e.code, detail=str(e.detail), red=True)
            out['RN2-R3'] = dict(fault='default sampling (96 vertices, no neck densification, grid Steiner points)', must='C12 red', **r)
    out['allRed'] = all(v['red'] for k, v in out.items() if k.startswith('RN2-'))
    with open(os.path.join(BASE, 'results', 'red-controls.json'), 'w') as f:
        json.dump(json.loads(json.dumps(out, default=float)), f, indent=1, ensure_ascii=False)
    for k, v in out.items():
        if k.startswith('RN2-'):
            print(k, 'red' if v['red'] else 'GREEN', v.get('failed'), v.get('c12Gates') and {g: x for g, x in v['c12Gates'].items() if not x},
                  v.get('generationFailure'), v.get('kinkMaxTurnDegM'), v.get('edgeStretchMaxOverLambdaMax'))
    print('allRed', out['allRed'])


if __name__ == '__main__':
    main()
