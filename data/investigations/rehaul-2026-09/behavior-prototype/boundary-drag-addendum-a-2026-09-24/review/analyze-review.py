#!/usr/bin/env python3
"""Boundary drag addendum A, review X1/X2 summary (run-review.sh): the rigid-rotation drag D_w with the small isotropic
linear term against the batch-1 records (../../boundary-drag-b1-2026-09-24, suffix -f1 BFD, -f0 decision 270) and the
addendum's first choice (0.02, 0.2) m/s (../results-*-v0.02-0.2 or the n0.02_0.2_0 runs here). Conventions as
analyze-visc.py (rotation = unwrapped mass-weighted rigid fit, omega = L/I, settle = last record with |omega| >= 0.05
rad/s). New: post-release spin (throwspin), glide distance after a slow push (glide), near-neutral terminal speed
(neutral: speed at 10 s or 30 s while the knot-down pose still holds within 5 deg), and the D_w row against the variant without it (norow). Writes
review-summary.json and prints it."""
import gzip, json, math, os, re, sys
import numpy as np

HERE = sys.argv[1] if len(sys.argv) > 1 else os.path.dirname(os.path.abspath(__file__))
ADD = os.path.join(HERE, '..')
B1 = os.path.join(HERE, '..', '..', 'boundary-drag-b1-2026-09-24')
DEG = 180.0 / math.pi
STOP = 0.5


def load(path):
    header, rows = None, []
    with (gzip.open(path, 'rt') if path.endswith('.gz') else open(path)) as f:
        for line in f:
            r = json.loads(line)
            if r['kind'] == 'header': header = r
            elif r['kind'] == 'step': rows.append(r)
    return header, rows


def totals(log):
    text = open(log).read()
    m = re.search(r'TOTALS steps=(\d+) cpuTotalS=(\S+) cpuMeanMs=(\S+) newtonTotal=(\d+) newtonMean=(\S+) newtonMax=(\d+)', text)
    return {'cpuMeanMs': float(m[3]), 'newtonMean': float(m[5]), 'newtonMax': int(m[6])}


def interp(rows, key, t):
    return float(np.interp(t, [r['time'] for r in rows], [r[key] for r in rows]))


def health(rows):
    return {'maxCrossings': max(r['crossings'] for r in rows), 'maxInverted': max(r['inverted'] for r in rows),
            'splits': sum(r['splits'] for r in rows), 'allConverged': all(r['stopReason'] in ('converged', 'completed') for r in rows)}


def spin(rows, stop=STOP):
    om = interp(rows, 'omega', stop); th = interp(rows, 'rotation', stop)
    above = [r['time'] for r in rows if r['time'] > stop + 1e-9 and abs(r['omega']) >= 0.05]
    settled = not above or above[-1] < rows[-1]['time'] - 1e-9
    return {'omegaAtStop': om, 'settleAfterStopS': (above[-1] - stop if above else 0.0) if settled else None,
            'rotationAfterStopDeg': (rows[-1]['rotation'] - th) * DEG, 'finalOmega': rows[-1]['omega'],
            'maxOmegaAfterStop': max(abs(r['omega']) for r in rows if r['time'] >= stop),
            'omegaAt5sAfterStop': interp(rows, 'omega', stop + 5.0), 'decayRateFit': decay_rate(rows, stop)}


def decay_rate(rows, stop):
    """Exponential decay rate of |omega| from a least-squares fit of ln|omega| on the records from 0.5 s after the stop with
    0.06 <= |omega| <= 1 rad/s (None with fewer than 10 records or a sign change inside the window)."""
    pts = [(r['time'], r['omega']) for r in rows if r['time'] >= stop + 0.5 and 0.06 <= abs(r['omega']) <= 1.0]
    if len(pts) < 10 or len({1 if w > 0 else -1 for _, w in pts}) > 1: return None
    t = np.array([p[0] for p in pts]); y = np.log(np.abs([p[1] for p in pts]))
    return float(-np.polyfit(t, y, 1)[0])


def extrema(rows, t_end):
    out, sign = [], 0
    for r in rows:
        if r['time'] > t_end + 1e-9: break
        w = r['omega']
        if abs(w) < 1e-3: continue
        s = 1 if w > 0 else -1
        if sign != 0 and s != sign: out.append((r['time'], r['rotation']))
        sign = s
    return out


def vane(rows, t_end):
    final = interp(rows, 'rotation', t_end)
    ext = [(t, (a - final) * DEG) for t, a in extrema(rows, t_end)]
    usable = [e for e in ext if abs(e[1]) > 0.5][:3]
    zeta = None
    if len(usable) >= 2:
        dec = [math.log(abs(a[1]) / abs(b[1])) for a, b in zip(usable, usable[1:])]
        delta = 2.0 * float(np.mean(dec)); zeta = delta / math.sqrt(4 * math.pi ** 2 + delta ** 2)
    above = [r['time'] for r in rows if r['time'] <= t_end + 1e-9 and abs(r['omega']) >= 0.05]
    k = max(range(len(rows)), key=lambda i: abs(rows[i]['rotation']))
    return {'finalAngleDeg': final * DEG, 'maxAngleDeg': rows[k]['rotation'] * DEG, 'significantSwings': len([e for e in ext if abs(e[1]) > 2.0]),
            'firstOvershootDeg': abs(ext[0][1]) if ext else 0.0, 'settleDuringMotionS': above[-1] if above else 0.0,
            'dampingRatioFirstExtrema': zeta, 'angleAt1.5sDeg': interp(rows, 'rotation', 1.5) * DEG}


def dents(rows, header):
    end = header['travel'] / header['speed']
    whole = [r for r in rows if r['time'] <= end + 1e-9]
    gd = [r for r in whole if r['time'] >= 0.2 - 1e-9] if end > 0.25 else whole
    return {'dent': max(r['windwardDent'] for r in gd), 'bodyDent': max(r['bodyDent'] for r in gd),
            'leewardBulge': max(r['leewardBulge'] for r in whole), 'width': header['width'],
            'followError': max(r['hands'][0]['followError'] for r in gd if r['hands'])}


def drop(rows):
    y0 = rows[0]['centroids'][0][1]; out = {}
    for i in range(1, len(rows)):
        d0, d1 = y0 - rows[i - 1]['centroids'][0][1], y0 - rows[i]['centroids'][0][1]
        if d1 >= 1.0 > d0:
            a = (1.0 - d0) / (d1 - d0)
            v0, v1 = np.array(rows[i - 1]['centroidVelocities'][0]), np.array(rows[i]['centroidVelocities'][0])
            out['speedAt1m'] = float(np.linalg.norm(v0 + a * (v1 - v0))); break
    out['rotationAt2sDeg'] = interp(rows, 'rotation', 2.0) * DEG
    return out


def speed_at(rows, t):
    ts = [r['time'] for r in rows]
    return float(math.hypot(np.interp(t, ts, [r['centroidVelocities'][0][0] for r in rows]), np.interp(t, ts, [r['centroidVelocities'][0][1] for r in rows])))


def pos_at(rows, t):
    ts = [r['time'] for r in rows]
    return np.array([np.interp(t, ts, [r['centroids'][0][0] for r in rows]), np.interp(t, ts, [r['centroids'][0][1] for r in rows])])


def throw(rows, header):
    rel = header['travel'] / header['speed']
    return {str(mk): speed_at(rows, rel + mk) for mk in (0.0, 0.5, 1.0, 2.0)} | {'omegaEnd': rows[-1]['omega']}


def glide(rows, header):
    rel = header['travel'] / header['speed']; p0 = pos_at(rows, rel)
    return {'speedAtRelease': speed_at(rows, rel), 'distance2s': float(np.linalg.norm(pos_at(rows, rel + 2.0) - p0)),
            'distance5s': float(np.linalg.norm(pos_at(rows, rel + 5.0) - p0)), 'speed2s': speed_at(rows, rel + 2.0)}


def terminal(rows, t_ref):
    """Near-neutral fall: speed and rotation at t_ref, while the knot-down pose still holds (round knot-down is not the
    stable pose; later the BFD runs start to turn and the speed follows the pose), and the mean speed of the last 2 s."""
    tail = [r for r in rows if r['time'] >= rows[-1]['time'] - 2.0]
    return {'speedAtRef': speed_at(rows, t_ref), 'rotationAtRefDeg': interp(rows, 'rotation', t_ref) * DEG, 'tRef': t_ref,
            'meanSpeedLast2s': float(np.mean([math.hypot(*r['centroidVelocities'][0]) for r in tail])),
            'rotationEndDeg': rows[-1]['rotation'] * DEG}


def rel(a, b):
    return a / b - 1.0 if b else None


lin = json.load(open(os.path.join(ADD, 'scripts', 'lin_table.json')))
table = {t['shape']: t for t in json.load(open(os.path.join(B1, 'bm9-table.json')))}
runs = sorted(n[len('results-'):-len('.ndjson.gz')] for n in os.listdir(HERE) if n.startswith('results-') and n.endswith('.ndjson.gz'))
data = {}
for run in runs:
    data[run] = (load(os.path.join(HERE, f'results-{run}.ndjson.gz')), totals(os.path.join(HERE, f'run-{run}.log')))


def ref(base, which):
    """which: f0 / f1 (batch 1) or visc (addendum first choice v0.02-0.2)."""
    if which == 'visc':
        p = os.path.join(ADD, f'results-{base}-v0.02-0.2.ndjson.gz')
        return (load(p), totals(os.path.join(ADD, f'run-{base}-v0.02-0.2.log'))) if os.path.exists(p) else None
    p = os.path.join(B1, f'results-{base}-{which}.ndjson.gz')
    return (load(p), totals(os.path.join(B1, f'run-{base}-{which}.log'))) if os.path.exists(p) else None


def local(base, coeff):
    return data.get(f'{base}__{coeff}')


summary = {'runs': {}, 'reproduction': None}
for run, ((header, rows), tot) in data.items():
    base, coeff = run.split('__', 1)
    e = {'health': health(rows), 'totals': tot, 'sourceCommit': header['sourceCommit'], 'taskID': header['taskID'], 'startedAt': header['startedAt']}
    kw = vn = vt = 0.0
    if coeff.startswith('n'):
        vn, vt, kw = (float(x) for x in coeff[1:].replace('_norow', '').split('_'))
    shape = header['shape']
    ktot = kw + lin[shape]['kn'] * vn + lin[shape]['kt'] * vt
    e['kTotalNormal'] = ktot
    b1 = ref(base, 'f1')
    if b1: e['cpuRatioToBatch1BFD'] = tot['cpuMeanMs'] / b1[1]['cpuMeanMs']; e['newtonRatioToBatch1BFD'] = tot['newtonMean'] / b1[1]['newtonMean']
    elif local(base, 'bfd'):
        lb = local(base, 'bfd'); e['cpuRatioToBFD'] = tot['cpuMeanMs'] / lb[1]['cpuMeanMs']; e['newtonRatioToBFD'] = tot['newtonMean'] / lb[1]['newtonMean']
    if base.startswith(('spin', 'throwspin')):
        s = spin(rows)
        s['predictedSettleS'] = math.log(abs(s['omegaAtStop']) / 0.05) / ktot if ktot > 0 and abs(s['omegaAtStop']) > 0.05 else None
        e['spin'] = s
        if b1: e['spinBatch1BFD'] = spin(b1[0][1])
        v = ref(base, 'visc')
        if v: e['spinAddendumFirstChoice'] = spin(v[0][1])
    if base.startswith('vane-move'):
        stable = [z for z in table[shape]['zeroTorque'] if z['stable']][0]
        wn, z0 = stable['naturalFrequency'], stable['dampingRatio']
        e['vane'] = vane(rows, 15.0); e['vaneBatch1BFD'] = vane(b1[0][1], 15.0)
        v = ref(base, 'visc'); e['vaneAddendumFirstChoice'] = vane(v[0][1], 15.0) if v else None
        e['linearised'] = {'omegaN': wn, 'zetaBFD': z0, 'kTotal': ktot, 'zeta': z0 + ktot / (2 * wn)}
    if base.startswith('vane-follow'):
        e['follow'] = vane(rows, 5.0); e['followBatch1BFD'] = vane(b1[0][1], 5.0)
        v = ref(base, 'visc'); e['followAddendumFirstChoice'] = vane(v[0][1], 5.0) if v else None
    if base.startswith(('bd1', 'bd7-follow')):
        e['dent'] = dents(rows, header); e['dentBatch1BFD'] = dents(b1[0][1], b1[0][0])
        v = ref(base, 'visc'); e['dentAddendumFirstChoice'] = dents(v[0][1], v[0][0]) if v else None
    if base.startswith('bd4'):
        d, d0, d1 = drop(rows), drop(ref(base, 'f0')[0][1]), drop(b1[0][1])
        e['drop'] = d | {'speedAt1mRelTo270': rel(d['speedAt1m'], d0['speedAt1m']), 'batch1BFDRelTo270': rel(d1['speedAt1m'], d0['speedAt1m'])}
    if base.startswith('bd3'):
        t, t0 = throw(rows, header), throw(ref(base, 'f0')[0][1], ref(base, 'f0')[0][0])
        v = ref(base, 'visc'); tv = throw(v[0][1], v[0][0]) if v else None
        e['throw'] = {'relTo270': {m: rel(t[m], t0[m]) for m in ('0.5', '1.0', '2.0')},
                      'addendumFirstChoiceRelTo270': {m: rel(tv[m], t0[m]) for m in ('0.5', '1.0', '2.0')} if tv else None,
                      'batch1BFDRelTo270': {m: rel(throw(b1[0][1], b1[0][0])[m], t0[m]) for m in ('0.5', '1.0', '2.0')}, 'omegaEnd': t['omegaEnd']}
    if base.startswith('glide'):
        g = glide(rows, header); e['glide'] = g
        f0 = local(base, 'f0')
        if f0 and coeff != 'f0':
            g0 = glide(f0[0][1], f0[0][0])
            e['glideRelTo270'] = {k: rel(g[k], g0[k]) for k in ('distance2s', 'distance5s', 'speed2s')}
    if base.startswith('neutral'):
        tr = 10.0 if base.endswith('0.3') else 30.0
        tm = terminal(rows, tr); e['terminal'] = tm
        f0 = local(base, 'f0')
        if f0 and coeff != 'f0': e['speedAtRefRelTo270'] = rel(tm['speedAtRef'], terminal(f0[0][1], tr)['speedAtRef'])
        bf = local(base, 'bfd')
        if bf and coeff not in ('f0', 'bfd'): e['speedAtRefRelToBFD'] = rel(tm['speedAtRef'], terminal(bf[0][1], tr)['speedAtRef'])
    if coeff.endswith('_norow'):
        wr = local(base, coeff[:-len('_norow')])
        diff = 0.0
        for a, b in zip(rows, wr[0][1]):
            diff = max(diff, abs(a['rotation'] - b['rotation']), max(abs(p - q) for p, q in zip(a['centroids'][0], b['centroids'][0])))
        e['againstRow'] = {'maxDifference': diff, 'cpuRatio': tot['cpuMeanMs'] / wr[1]['cpuMeanMs'], 'newtonRatio': tot['newtonMean'] / wr[1]['newtonMean'],
                           'newtonMax': [tot['newtonMax'], wr[1]['newtonMax']]}
    if run == 'spin-move-round-1.0__bfd':
        diff = 0.0
        for a, b in zip(rows, b1[0][1]):
            diff = max(diff, abs(a['rotation'] - b['rotation']), abs(a['omega'] - b['omega']), max(abs(p - q) for p, q in zip(a['centroids'][0], b['centroids'][0])))
        summary['reproduction'] = {'run': run, 'records': [len(rows), len(b1[0][1])], 'maxDifference': diff}
    summary['runs'][run] = e
json.dump(summary, open(os.path.join(HERE, 'review-summary.json'), 'w'), indent=1, sort_keys=True)
print(json.dumps(summary, indent=1, sort_keys=True))
