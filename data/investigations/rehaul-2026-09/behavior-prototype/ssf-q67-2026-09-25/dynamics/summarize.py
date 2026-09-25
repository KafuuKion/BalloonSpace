"""Summaries of the limit runs (run-set.sh): the runner's last line (failures, crossings, inverted triangles, splits,
limit reached) and the Newton census of the nb arm (newton-budget-2026-09-24/arms/nb.py format).

  python3 summarize.py <label> [<label> ...]   reads $TMPDIR/ssf-q67-dyn/results/<label>-{base,extend32}/, prints a
                                               markdown table and writes ../results/limit-<label>.json

Census columns: committed segments; segments in which an island solve used the whole nominal budget of 8 outers
(converged at the 8th or not); segments with an island solve beyond 8 (only under the cap-32 prototype); non-converged
commits (island stop 'completed': budget used up, committed after the acceptance checks); failed segments by reason and
split depth; seed-triangle events; split commits (depth > 0); the largest outer count of one island solve.
"""
import json
import os
import sys
from collections import Counter

HERE = os.path.dirname(os.path.abspath(__file__))
RES = os.path.join(os.environ.get('TMPDIR', '/tmp'), 'ssf-q67-dyn', 'results')
SHAPES = ['round', 'notes', 'bunny', 'heart', 'treble', 'rabbit-cookie']
MODES = ['tomax', 'tomax10', 'cycle']


def census(path):
    c = dict(committed=0, used8=0, beyond8=0, notConverged=0, fails=Counter(), seedTriangle=0, splitCommits=0, maxOuters=0)
    for line in open(path):
        line = line.strip()
        if not line:
            continue
        r = json.loads(line)
        if r['kind'] == 'seedTriangle':
            c['seedTriangle'] += 1
            continue
        outers = [isl['outers'] for isl in r['islands']]
        if outers:
            c['maxOuters'] = max(c['maxOuters'], max(outers))
        if r['kind'] == 'commit':
            c['committed'] += 1
            if r['depth'] > 0:
                c['splitCommits'] += 1
            final = [isl for isl in r['islands'] if sorted(isl['bodies']) in [sorted(g) for g in r['groups']]]
            if any(isl['outers'] >= 8 for isl in final):
                c['used8'] += 1
            if any(isl['outers'] > 8 for isl in final):
                c['beyond8'] += 1
            if any(isl['stop'] == 'completed' for isl in final):
                c['notConverged'] += 1
        else:
            c['fails'][f"{r['reason']}@{r['depth']}"] += 1
    c['fails'] = dict(c['fails'])
    return c


def main():
    out = {}
    print('|fraction run|shape|mode|arm|status|frames|fill max|dP max kPa|crossings|inverted|min tri ratio|committed|used 8|beyond 8|not converged|failed|seed tri|split commits|max outers|')
    print('|' + '---|' * 19)
    for label in sys.argv[1:]:
        for s in SHAPES:
            for m in MODES:
                for arm in ('base', 'extend32'):
                    d = os.path.join(RES, f'{label}-{arm}')
                    lp = os.path.join(d, f'{s}-{m}.log')
                    if not os.path.exists(lp):
                        continue
                    last = json.loads(open(lp).read().strip().splitlines()[-1])
                    cz = census(os.path.join(d, f'{s}-{m}.census.ndjson'))
                    out[f'{label}/{s}/{m}/{arm}'] = dict(run=last, census=cz)
                    print(f"|{label}|{s}|{m}|{arm}|{last['status']}|{last['frames']}|{last['maxFill']}|{last['maxPressureDeltaKPa']}|{last['maxCrossings']}|"
                          f"{last['maxInverted']}|{last['minTriangleRatio']}|{cz['committed']}|{cz['used8']}|{cz['beyond8']}|{cz['notConverged']}|"
                          f"{sum(cz['fails'].values())} {cz['fails'] or ''}|{cz['seedTriangle']}|{cz['splitCommits']}|{cz['maxOuters']}|")
        with open(os.path.join(HERE, '..', 'results', f'limit-{label}.json'), 'w') as f:
            json.dump({k: v for k, v in out.items() if k.startswith(label + '/')}, f, indent=1)


if __name__ == '__main__':
    main()
