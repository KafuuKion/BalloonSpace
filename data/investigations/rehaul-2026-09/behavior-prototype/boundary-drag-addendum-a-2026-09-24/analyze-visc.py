#!/usr/bin/env python3
"""Boundary drag addendum A summary: the low-speed viscous BFD term (run-visc.sh) against the batch-1 records of the same
scenarios in ../boundary-drag-b1-2026-09-24 (suffix -f1: BFD without the viscous term; -f0: decision 270 only). Writes
visc-summary.json and prints it.

Conventions follow analyze-bfd-b1.py: rotation is the unwrapped mass-weighted rigid-fit angle, omega = L / I about the
mass centroid; a swing is a sign change of omega with a 1e-3 rad/s dead band; the settle time is the last record with
|omega| >= 0.05 rad/s. New here: for the post-stop spin, the time after the stop (t = 0.5 s) to that last record and the
rotation after the stop; for the steady moves, the extrema relative to the angle at the end of the motion, the count of
those above 2 deg ("significant swings") and the damping ratio from the log decrement of the first three extrema above
0.5 deg, compared with the linearisation zeta_BFD + k_lin / (2 omega_n), k_lin = k_n v_n + k_t v_t from
scripts/lin_table.json and omega_n, zeta_BFD from the batch-1 bm9-table.json. Dents: the GD6 window (0.2 s to the end of
the motion; the whole motion at 3 m/s), batch-1 readings. Batch-1 phi_f = 0 dents are below 1.5e-15 m, so a dent here is
also the drag-attributed dent.
"""
import gzip, json, math, os, re, sys
import numpy as np

HERE = sys.argv[1] if len(sys.argv) > 1 else os.path.dirname(os.path.abspath(__file__))
B1 = os.path.join(HERE, '..', 'boundary-drag-b1-2026-09-24')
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
    status = re.search(r'status=(\S+)', text.strip().splitlines()[-1])
    return {'cpuMeanMs': float(m[3]), 'newtonMean': float(m[5]), 'newtonMax': int(m[6]), 'status': status[1] if status else None}


def mine(run):
    return load(os.path.join(HERE, f'results-{run}.ndjson.gz')), totals(os.path.join(HERE, f'run-{run}.log'))


def batch1(base, f):
    return load(os.path.join(B1, f'results-{base}-f{f}.ndjson.gz')), totals(os.path.join(B1, f'run-{base}-f{f}.log'))


def interp(rows, key, t):
    ts = [r['time'] for r in rows]
    return float(np.interp(t, ts, [r[key] for r in rows]))


def health(rows):
    return {'maxCrossings': max(r['crossings'] for r in rows), 'maxInverted': max(r['inverted'] for r in rows),
            'splits': sum(r['splits'] for r in rows), 'allConverged': all(r['stopReason'] in ('converged', 'completed') for r in rows)}


def spin(rows):
    om_stop = interp(rows, 'omega', STOP); th_stop = interp(rows, 'rotation', STOP)
    above = [r['time'] for r in rows if r['time'] > STOP + 1e-9 and abs(r['omega']) >= 0.05]
    settled = not above or above[-1] < rows[-1]['time'] - 1e-9
    return {'omegaAtStop': om_stop, 'angleAtStopDeg': th_stop * DEG,
            'settleAfterStopS': (above[-1] - STOP if above else 0.0) if settled else None,
            'rotationAfterStopDeg': (rows[-1]['rotation'] - th_stop) * DEG, 'finalOmega': rows[-1]['omega'], 'endTimeS': rows[-1]['time']}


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
    sig = [e for e in ext if abs(e[1]) > 2.0]
    usable = [e for e in ext if abs(e[1]) > 0.5][:3]
    zeta = period = None
    if len(usable) >= 2:
        dec = [math.log(abs(a[1]) / abs(b[1])) for a, b in zip(usable, usable[1:])]
        delta = 2.0 * float(np.mean(dec))
        zeta = delta / math.sqrt(4 * math.pi ** 2 + delta ** 2)
        period = 2.0 * float(np.mean(np.diff([e[0] for e in usable])))
    above = [r['time'] for r in rows if r['time'] <= t_end + 1e-9 and abs(r['omega']) >= 0.05]
    k = max(range(len(rows)), key=lambda i: abs(rows[i]['rotation']))
    return {'finalAngleDeg': final * DEG, 'maxAngleDeg': rows[k]['rotation'] * DEG, 'maxAngleAtS': rows[k]['time'],
            'extremaRelDeg': [[round(t, 3), round(a, 3)] for t, a in ext], 'significantSwings': len(sig),
            'firstOvershootDeg': abs(ext[0][1]) if ext else 0.0, 'settleDuringMotionS': above[-1] if above else 0.0,
            'dampingRatioFirstExtrema': zeta, 'periodFirstExtremaS': period}


def dents(rows, header):
    speed, travel = header['speed'], header['travel']
    end = travel / speed
    whole = [r for r in rows if r['time'] <= end + 1e-9]
    gd = [r for r in whole if r['time'] >= 0.2 - 1e-9] if end > 0.25 else whole
    return {'dentGD6Window': max(r['windwardDent'] for r in gd), 'bodyDentGD6Window': max(r['bodyDent'] for r in gd),
            'leewardBulgeWholeMotion': max(r['leewardBulge'] for r in whole), 'width': header['width'],
            'followErrorMaxAfter0.2s': max(r['hands'][0]['followError'] for r in gd if r['hands'])}


def drop(rows):
    y0 = rows[0]['centroids'][0][1]
    out = {}
    for i in range(1, len(rows)):
        d0, d1 = y0 - rows[i - 1]['centroids'][0][1], y0 - rows[i]['centroids'][0][1]
        if d1 >= 1.0 > d0:
            a = (1.0 - d0) / (d1 - d0)
            v0, v1 = np.array(rows[i - 1]['centroidVelocities'][0]), np.array(rows[i]['centroidVelocities'][0])
            out['speedAt1m'] = float(np.linalg.norm(v0 + a * (v1 - v0)))
            out['rotationAt1mDeg'] = (rows[i - 1]['rotation'] + a * (rows[i]['rotation'] - rows[i - 1]['rotation'])) * DEG
            break
    ts = [r['time'] for r in rows]
    vy = [r['centroidVelocities'][0][1] for r in rows]; vx = [r['centroidVelocities'][0][0] for r in rows]
    out['speedAt2s'] = float(math.hypot(np.interp(2.0, ts, vx), np.interp(2.0, ts, vy)))
    out['rotationAt2sDeg'] = interp(rows, 'rotation', 2.0) * DEG
    return out


def throw(rows, header):
    release = header['travel'] / header['speed']
    ts = [r['time'] for r in rows]
    out = {}
    for mark in (0.0, 0.5, 1.0, 2.0):
        t = release + mark
        vx = np.interp(t, ts, [r['centroidVelocities'][0][0] for r in rows]); vy = np.interp(t, ts, [r['centroidVelocities'][0][1] for r in rows])
        out[str(mark)] = float(math.hypot(vx, vy))
    out['rotationEndDeg'] = rows[-1]['rotation'] * DEG
    out['omegaEnd'] = rows[-1]['omega']
    return out


table = {t['shape']: t for t in json.load(open(os.path.join(B1, 'bm9-table.json')))}
lin = json.load(open(os.path.join(HERE, 'scripts', 'lin_table.json')))
runs = sorted(n[len('results-'):-len('.ndjson.gz')] for n in os.listdir(HERE) if n.startswith('results-') and n.endswith('.ndjson.gz'))
summary = {'runs': {}, 'reproduction': None}
for run in runs:
    (header, rows), tot = mine(run)
    coeff = run.rsplit('-v', 1)[1]; vn, vt = (float(x) for x in coeff.split('-', 1))
    base = run.rsplit('-v', 1)[0]
    entry = {'vn': vn, 'vt': vt, 'health': health(rows), 'totals': tot, 'sourceCommit': header['sourceCommit'], 'taskID': header['taskID'], 'startedAt': header['startedAt']}
    (h1, r1), t1 = batch1(base, 1)
    (h0, r0), t0 = batch1(base, 0)
    entry['batch1Totals'] = {'f1': t1, 'f0': t0}
    entry['cpuRatioToBatch1BFD'] = tot['cpuMeanMs'] / t1['cpuMeanMs']
    entry['newtonRatioToBatch1BFD'] = tot['newtonMean'] / t1['newtonMean']
    mode = header['mode']
    if base.startswith('spin'):
        entry['spin'] = {'visc': spin(rows), 'bfd': spin(r1), 'd270': spin(r0)}
    if base.startswith('vane-move'):
        shape = header['shape']
        stable = [z for z in table[shape]['zeroTorque'] if z['stable']][0]
        k_lin = lin[shape]['kn'] * vn + lin[shape]['kt'] * vt
        wn, z0 = stable['naturalFrequency'], stable['dampingRatio']
        zeta = z0 + k_lin / (2.0 * wn)
        entry['vane'] = {'visc': vane(rows, 15.0), 'bfd': vane(r1, 15.0),
                         'linearised': {'omegaN': wn, 'zetaBFD': z0, 'kLin': k_lin, 'zeta': zeta,
                                        'dampedPeriodS': 2 * math.pi / (wn * math.sqrt(1 - zeta ** 2)) if zeta < 1 else None}}
    if base.startswith('vane-follow'):
        entry['follow'] = {'visc': vane(rows, 5.0), 'bfd': vane(r1, 5.0), 'd270': vane(r0, 5.0)}
    if mode in ('move', 'follow') and not base.startswith(('spin', 'vane')):
        entry['dent'] = {'visc': dents(rows, header), 'bfd': dents(r1, h1), 'd270': dents(r0, h0)}
    if mode == 'drop':
        entry['drop'] = {'visc': drop(rows), 'bfd': drop(r1), 'd270': drop(r0)}
        for key in ('speedAt1m', 'speedAt2s'):
            if key in entry['drop']['visc'] and key in entry['drop']['d270']:
                entry['drop'][key + 'RelTo270'] = entry['drop']['visc'][key] / entry['drop']['d270'][key] - 1.0
                if key in entry['drop']['bfd']: entry['drop'][key + 'BFDRelTo270'] = entry['drop']['bfd'][key] / entry['drop']['d270'][key] - 1.0
    if mode == 'throw':
        v, b, d = throw(rows, header), throw(r1, h1), throw(r0, h0)
        entry['throw'] = {'visc': v, 'bfd': b, 'd270': d,
                          'viscRelTo270': {m: v[m] / d[m] - 1.0 for m in ('0.5', '1.0', '2.0')},
                          'bfdRelTo270': {m: b[m] / d[m] - 1.0 for m in ('0.5', '1.0', '2.0')}}
    if run.endswith('-v0-0'):
        # Zero coefficients must reproduce the batch-1 BFD record bit for bit.
        diff = 0.0
        for a, b in zip(rows, r1):
            for key in ('rotation', 'omega'):
                diff = max(diff, abs(a[key] - b[key]))
            diff = max(diff, max(abs(p - q) for p, q in zip(a['centroids'][0], b['centroids'][0])))
        summary['reproduction'] = {'run': run, 'records': [len(rows), len(r1)], 'maxDifference': diff}
    summary['runs'][run] = entry
json.dump(summary, open(os.path.join(HERE, 'visc-summary.json'), 'w'), indent=1, sort_keys=True)
print(json.dumps(summary, indent=1, sort_keys=True))
