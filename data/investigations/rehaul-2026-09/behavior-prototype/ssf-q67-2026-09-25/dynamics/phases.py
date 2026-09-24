"""Where the Newton events of the cycle runs happen: census lines grouped by protocol phase (frames 0-179 toStandard
from the deflated state, 180-359 toMax and the limit, 360-540 toEmpty) and by fill band of the committed state.

  python3 phases.py <label-arm> [...]   reads $TMPDIR/ssf-q67-dyn/results/<label-arm>/<shape>-cycle.{census.ndjson,ndjson}
"""
import json
import math
import os
import sys
from collections import Counter

RES = os.path.join(os.environ.get('TMPDIR', '/tmp'), 'ssf-q67-dyn', 'results')
SHAPES = ['round', 'notes', 'bunny', 'heart', 'treble', 'rabbit-cookie']


def phase(frame):
    return 'toStandard' if frame < 180 else ('toMax' if frame < 360 else 'toEmpty')


def main():
    out = {}
    for label in sys.argv[1:]:
        for s in SHAPES:
            p = os.path.join(RES, label, f'{s}-cycle.census.ndjson')
            if not os.path.exists(p):
                continue
            fills = {}
            for line in open(os.path.join(RES, label, f'{s}-cycle.ndjson')):
                r = json.loads(line)
                fills[r['frame']] = r['fill']
            c = Counter()
            for line in open(p):
                r = json.loads(line)
                if r['kind'] == 'seedTriangle':
                    continue
                fr = math.floor(r['t0'] * 120 + 1e-6)
                ph = phase(fr)
                f = fills.get(fr, float('nan'))
                band = 'f<0.5' if f < 0.5 else ('0.5<=f<0.95' if f < 0.95 else 'f>=0.95')
                if r['kind'] == 'commit':
                    final = [isl for isl in r['islands'] if sorted(isl['bodies']) in [sorted(g) for g in r['groups']]]
                    if any(isl['stop'] == 'completed' for isl in final):
                        c[(ph, band, 'notConverged')] += 1
                    if any(isl['outers'] >= 8 for isl in final):
                        c[(ph, band, 'used8')] += 1
                else:
                    c[(ph, band, 'fail:' + r['reason'])] += 1
            out[f'{label}/{s}'] = {' '.join(k): v for k, v in sorted(c.items())}
            print(label, s, dict(sorted(((' '.join(k), v) for k, v in c.items()))))
    return out


if __name__ == '__main__':
    main()
