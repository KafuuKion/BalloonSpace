"""No-sink control assets for limited stage B (task TSR-SSF-B-2026-09-23; regenerated in round 2, TSR-SSF-R2-2026-09-23,
with the round-2 generator: no hole field at all, round-2 deflated neck frame).

Calls the unmodified stage A generator (../scripts/ssf_generator.py) with its existing parameter sink=False (stage A
review R6: removing the hole-region sink, not rho_H = 1, is the variant in which the author geometry does not shrink
the hole; the max hole ratio then equals rho_A). All other parameters stay at their defaults. Writes
assets-nosink/<shape>.balloonmesh and .ssf.json, and a report-only certificate to results/nosink-certificates.json.
"""
import json
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
BASE = os.path.dirname(HERE)
ROOT = os.path.abspath(os.path.join(BASE, '..', '..', '..', '..', '..'))
sys.path.insert(0, os.path.join(BASE, 'scripts'))
import ssf_generator as gen  # noqa: E402
import ssf_certifier as cert  # noqa: E402

out = {}
for shape in ('treble', 'donut'):
    src = os.path.join(ROOT, 'Resources', 'meshes', shape + '.balloonmesh')
    asset, sidecar, _ = gen.generate(src, dict(sink=False))
    gen.write_asset(asset, os.path.join(HERE, 'assets-nosink', shape + '.balloonmesh'))
    gen.write_sidecar(sidecar, os.path.join(HERE, 'assets-nosink', shape + '.ssf.json'))
    r = cert.certify(asset, 'generator', sidecar, src)
    out[shape] = dict(params=sidecar['params'], holeRatioMax=sidecar['holeRatioMax'], netRatioMax=sidecar['netRatioMax'],
                      kappa=sidecar['kappa'], failed=r['failed'], passedAll=r['passedAll'],
                      passedAllWithC2=r.get('passedAllWithC2'),
                      authorContribution=r['report']['authorContribution'])
    print(shape, 'holeRatioMax', sidecar['holeRatioMax'], 'net', sidecar['netRatioMax'], 'failed', r['failed'])
json.dump(out, open(os.path.join(HERE, 'results', 'nosink-certificates.json'), 'w'), indent=1, default=float)
