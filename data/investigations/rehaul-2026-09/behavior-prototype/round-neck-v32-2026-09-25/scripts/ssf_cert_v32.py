"""RN32-2026-09-25 (task 4): the v3 SSF certifier (round-neck-v3-2026-09-25/scripts/ssf_certifier_rn3.py, C1..C12, generator
mode with the v3 sidecar round.ssf.json, no normal-compile reference) on the v3 asset, the v3.1 asset and the v3.2 asset.

  python3 ssf_cert_v32.py      -> results/ssf-cert.json (failed checks, C8 key readings, every C12 *OK flag and the C12
                                   sub-reports onlyStretch, renderFlip, lambdaMax, kink, closingShape, knot / turn numbers)
"""
import json
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
BASE = os.path.dirname(HERE)
PROTO = os.path.dirname(BASE)
sys.path.insert(0, os.path.join(PROTO, 'round-neck-v3-2026-09-25', 'scripts'))
sys.path.insert(0, os.path.join(PROTO, 'candidate-tri-state-reference-ssf-2026-09-23', 'scripts'))
import ssf_certifier_rn3 as CERT  # noqa: E402

ASSETS = (('v3', os.path.join(PROTO, 'round-neck-v3-2026-09-25', 'assets', 'round-v3', 'round.balloonmesh')),
          ('v3.1', os.path.join(PROTO, 'round-neck-v31-2026-09-25', 'assets', 'round-v31', 'round.balloonmesh')),
          ('v3.2', os.path.join(BASE, 'assets', 'round-v32', 'round.balloonmesh')))


def main():
    sc = json.load(open(os.path.join(PROTO, 'round-neck-v3-2026-09-25', 'assets', 'round-v3', 'round.ssf.json')))
    out = {}
    for tag, path in ASSETS:
        c = CERT.certify(path, 'generator', sc, None)
        c12, c8 = c['checks']['C12'], c['checks']['C8']
        r = dict(failed=c['failed'], passed={k: v.get('passed') for k, v in c['checks'].items() if isinstance(v, dict)},
                 C8={k: c8.get(k) for k in ('passed', 'netRatio_M', 'netRatio_Mactual', 'netRatioRelDev', 'designMapDev',
                                            'declaredMatchesDesign', 'frameConstantsAtDesignDefault')},
                 C12={k: v for k, v in c12.items() if k.endswith('OK')})
        for kk, v in c12.items():
            if isinstance(v, dict) and kk in ('onlyStretch', 'renderFlip', 'lambdaMax', 'kink', 'closingShape', 'triangleClasses'):
                r['C12'][kk] = json.loads(json.dumps(v, default=lambda o: o.tolist() if hasattr(o, 'tolist') else str(o)))
        for kk in ('knotSimilarityDev', 'knotTriangleMaxStretch', 'turnIncreaseMaxDeg', 'turnAbsMaxDeg', 'turnAbsMaxDegNormal'):
            r['C12'][kk] = c12.get(kk)
        out[tag] = r
        print(tag, 'failed', c['failed'], {k: v for k, v in r['C12'].items() if k.endswith('OK') and not v})
    json.dump(out, open(os.path.join(BASE, 'results', 'ssf-cert.json'), 'w'), indent=1, default=float)


if __name__ == '__main__':
    main()
