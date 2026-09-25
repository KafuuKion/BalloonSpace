"""Round-neck batch (RN-2026-09-25): material neck sections for the renderer label (RNRenderMain --neck-sections).

  python3 neck_sections.py -> neck-sections/current.json (SSF-Q67 round, rule 'neck'), neck-sections/<combo>.json ('fullneck')
"""
import json
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
BASE = os.path.dirname(HERE)
PROTO = os.path.dirname(BASE)
sys.path.insert(0, os.path.join(BASE, 'scripts'))
sys.path.insert(0, os.path.join(PROTO, 'candidate-tri-state-reference-ssf-2026-09-23', 'scripts'))
import ssf_certifier_rn as C  # noqa: E402
from build_assets import combos  # noqa: E402

os.makedirs(os.path.join(HERE, 'neck-sections'), exist_ok=True)
jobs = [('current', os.path.join(PROTO, 'ssf-q67-2026-09-25', 'assets', 'round.balloonmesh'), 'neck')]
jobs += [(n, os.path.join(BASE, 'assets', n, 'round.balloonmesh'), 'fullneck') for n, _, _ in combos()]
for tag, path, rule in jobs:
    A = C.Asset(path)
    jn = C.junction(A, C.FRAME_DEFAULTS['beta_J'], rule=rule)
    secs = C.region_sections(A, jn)
    out = dict(knot=[int(v) for v in A.noz['knot']], names=[n for n, _ in secs],
               sections=[[[int(l[0]), int(l[1]), float(l[2])], [int(r[0]), int(r[1]), float(r[2])]] for _, (l, r) in secs])
    with open(os.path.join(HERE, 'neck-sections', tag + '.json'), 'w') as f:
        json.dump(out, f, indent=1)
print('ok', len(jobs))
