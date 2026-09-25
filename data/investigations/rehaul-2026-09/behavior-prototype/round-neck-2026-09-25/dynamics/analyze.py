"""Round-neck batch (RN-2026-09-25): readings of the inflate-round sequences (record.sh).

  python3 analyze.py [SEQ_DIR] [COMBO]    -> ../results/dynamics.json, ../results/dynamics.md
Per sequence: status, CPU, split steps and largest outer count (manifest); from the frame file the round-neck reading
(neck-sections/<tag>.json: centreline knot -> shoulder, knot -> u_J, widths at 50 % and at u_J) at t = 3.25 s (standard,
before toMax), 7.25 s (about 2 s at the limit) and the last frame, with n / n_std and dP; the same readings of the
asset key frames (normal and max) for comparison.
"""
import json
import os
import sys

import numpy as np

HERE = os.path.dirname(os.path.abspath(__file__))
BASE = os.path.dirname(HERE)
PROTO = os.path.dirname(BASE)
SEQ = sys.argv[1] if len(sys.argv) > 1 else os.path.join(os.environ.get('TMPDIR', '/tmp'), 'rn-2026-09-25', 'seq')
COMBO = sys.argv[2] if len(sys.argv) > 2 else 'B1-L17'
ASSET = dict(current=os.path.join(PROTO, 'ssf-q67-2026-09-25', 'assets', 'round.balloonmesh'),
             **{COMBO: os.path.join(BASE, 'assets', COMBO, 'round.balloonmesh')})


def reading(P, ns):
    k0, k1 = ns['knot']
    prev = (P[k0] + P[k1]) / 2
    run, out = 0.0, {}
    for name, (l, r) in zip(ns['names'], ns['sections']):
        pl = (1 - l[2]) * P[l[0]] + l[2] * P[l[1]]
        pr = (1 - r[2]) * P[r[0]] + r[2] * P[r[1]]
        m = (pl + pr) / 2
        run += float(np.linalg.norm(m - prev))
        prev = m
        out[name] = (run, float(np.linalg.norm(pl - pr)))
    return dict(neck_to_shoulder_cm=out['shoulder'][0] * 100, neck_to_uJ_cm=out['top'][0] * 100,
                width_q50_cm=out['q50'][1] * 100, width_uJ_cm=out['top'][1] * 100, width_shoulder_cm=out['shoulder'][1] * 100)


res = {}
for tag in ('current', COMBO):
    stem = os.path.join(SEQ, 'rn-' + tag)
    man = json.load(open(stem + '.json'))
    ns = json.load(open(os.path.join(HERE, 'neck-sections', tag + '.json')))
    vc = man['bodies'][0]['vertexCount']
    per = 7 + 4 + 2 * vc
    F = np.fromfile(stem + '.bin', dtype='<f4').reshape(man['frameCount'], per).astype(float)
    rd = [json.loads(l) for l in open(stem + '.readings.ndjson')]
    a = json.load(open(ASSET[tag]))
    kf = {k: np.array([[p['x'], p['y']] for p in a['keyframes'][k]]) for k in ('standard', 'max', 'deflated')}
    row = dict(status=man['status'], cpuSeconds=man['cpuSeconds'], splitSteps=man['splitSteps'], maxSplits=man['maxSplits'],
               maxOuterIterations=man['maxOuterIterations'], frames=man['frameCount'],
               keyframes={k: reading(v, ns) for k, v in kf.items()}, samples={})
    for t in (3.25, 7.25, None):
        i = man['frameCount'] - 1 if t is None else int(round(t / man['frameInterval']))
        P = F[i, 11:].reshape(vc, 2)
        b = rd[i]['bodies'][0]
        row['samples']['end' if t is None else '%.2f' % t] = dict(time=rd[i]['time'], n_over_nstd=b['standardRatio'],
                                                                   dP_kPa=b['pressureDeltaPa'] / 1000, fill=b['fill'], **reading(P, ns))
    res[tag] = row
os.makedirs(os.path.join(BASE, 'results'), exist_ok=True)
json.dump(res, open(os.path.join(BASE, 'results', 'dynamics.json'), 'w'), indent=1, ensure_ascii=False)
L = ['|资产|状态|CPU s|拆分步/单步最多拆分|最多outer|时刻|n/n_std|ΔP kPa|颈长（结口到肩部）cm|结口到u_J cm|颈宽50%处 cm|颈宽u_J cm|', '|' + '---|' * 12]
for tag, r in res.items():
    for key, s in r['samples'].items():
        L.append(f"|{tag}|{r['status'][0]}|{r['cpuSeconds']:.1f}|{r['splitSteps']}/{r['maxSplits']}|{r['maxOuterIterations']}|{s['time']:.2f}|"
                 f"{s['n_over_nstd']:.2f}|{s['dP_kPa']:.1f}|{s['neck_to_shoulder_cm']:.1f}|{s['neck_to_uJ_cm']:.1f}|{s['width_q50_cm']:.1f}|{s['width_uJ_cm']:.1f}|")
    for k in ('standard', 'max'):
        q = r['keyframes'][k]
        L.append(f"|{tag}|关键帧{dict(standard='标准', max='极限')[k]}| | | | | | |{q['neck_to_shoulder_cm']:.1f}|{q['neck_to_uJ_cm']:.1f}|{q['width_q50_cm']:.1f}|{q['width_uJ_cm']:.1f}|")
open(os.path.join(BASE, 'results', 'dynamics.md'), 'w').write('\n'.join(L) + '\n')
print('\n'.join(L))
