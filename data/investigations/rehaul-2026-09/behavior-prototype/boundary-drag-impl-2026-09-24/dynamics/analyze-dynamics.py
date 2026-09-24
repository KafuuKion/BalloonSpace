#!/usr/bin/env python3
"""Boundary drag implementation dynamics summary (run-dynamics.sh, task BFD-IMPL). Conventions of the batch 1 and
addendum A analyses (analyze-bfd-b1.py, analyze-review.py): rotation = unwrapped mass-weighted rigid fit against t = 0,
omega = L/I about the mass centroid, settle = last record with |omega| >= 0.05 rad/s, dents in the GD6 window (0.2 s to
the end of the motion; the whole motion when it is shorter than 0.25 s). Every gate of design section 9 and addendum
A.3.2 that these runs exercise gets a 'pass' flag with its threshold; readings that the design only registers have none.
References: the batch 1 records (../../boundary-drag-b1-2026-09-24, -f1 BFD, -f0 decision 270, bm9-table.json) and the
addendum review scratch runs (../../boundary-drag-addendum-a-2026-09-24/review, __n0.003_0.003_0.6[_norow]).
Writes dynamics-summary.json and prints the gate table."""
import gzip, json, math, os, re, sys
import numpy as np

HERE = sys.argv[1] if len(sys.argv) > 1 else os.path.dirname(os.path.abspath(__file__))
PROTO = os.path.abspath(os.path.join(HERE, '..', '..'))
B1 = os.path.join(PROTO, 'boundary-drag-b1-2026-09-24')
REV = os.path.join(PROTO, 'boundary-drag-addendum-a-2026-09-24', 'review')
DEG = 180.0 / math.pi
KW = 0.6
# A.1.2 table: k_n, k_t (normal, deflated); default v_n = v_t = 0.003.
KLIN = {'round': ((0.652, 0.198), (2.627, 0.721)), 'notes': ((0.540, 0.152), (1.516, 0.378)), 'heart': ((0.603, 0.166), (2.361, 0.616)),
        'bunny': ((1.687, 0.830), (2.289, 0.617)), 'treble': ((0.885, 0.245), (1.626, 0.427))}
TABLES = {t['shape']: t for t in json.load(open(os.path.join(B1, 'bm9-table.json')))}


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
    return {'cpuMeanMs': float(m[3]), 'newtonMean': float(m[5]), 'newtonMax': int(m[6])} if m else None


def interp(rows, key, t):
    return float(np.interp(t, [r['time'] for r in rows], [r[key] for r in rows]))


def health(rows):
    return {'maxCrossings': max(r['crossings'] for r in rows), 'maxInverted': max(r['inverted'] for r in rows),
            'splits': sum(r['splits'] for r in rows), 'allConverged': all(r['stopReason'] in ('converged', 'completed') for r in rows)}


def klin(shape, state):
    kn, kt = KLIN[shape]
    i = 1 if state == 'deflated' else 0
    return 0.003 * (kn[i] + kt[i])


def decay_rate(rows, stop):
    pts = [(r['time'], r['omega']) for r in rows if r['time'] >= stop + 0.5 and 0.06 <= abs(r['omega']) <= 1.0]
    if len(pts) < 10 or len({1 if w > 0 else -1 for _, w in pts}) > 1: return None
    t = np.array([p[0] for p in pts]); y = np.log(np.abs([p[1] for p in pts]))
    return float(-np.polyfit(t, y, 1)[0])


def spin(rows, stop):
    om = interp(rows, 'omega', stop); th = interp(rows, 'rotation', stop)
    above = [r['time'] for r in rows if r['time'] > stop + 1e-9 and abs(r['omega']) >= 0.05]
    settled = not above or above[-1] < rows[-1]['time'] - 1e-9
    after = [r for r in rows if r['time'] >= stop]
    return {'omegaAtStop': om, 'settleAfterStopS': (above[-1] - stop if above else 0.0) if settled else None,
            'rotationAfterStopDeg': (rows[-1]['rotation'] - th) * DEG, 'maxAbsRotationAfterStopDeg': max(abs(r['rotation'] - th) for r in after) * DEG,
            'finalOmega': rows[-1]['omega'], 'decayRateFit': decay_rate(rows, stop), 'maxAbsRotationDeg': max(abs(r['rotation']) for r in rows) * DEG}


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
    k = max(range(len(rows)), key=lambda i: abs(rows[i]['rotation']) if rows[i]['time'] <= t_end + 1e-9 else -1)
    return {'finalAngleDeg': final * DEG, 'maxAngleDeg': rows[k]['rotation'] * DEG, 'significantSwings': len([e for e in ext if abs(e[1]) > 2.0]),
            'firstOvershootDeg': abs(ext[0][1]) if ext else 0.0, 'settleDuringMotionS': above[-1] if above else 0.0,
            'dampingRatioFirstExtrema': zeta, 'angleAt1.5sDeg': interp(rows, 'rotation', 1.5) * DEG}


def motion_end(header):
    return header['travel'] / header['speed'] + 0.5 * header.get('ramp', 0.0) if header['speed'] > 0 else 0.0


def dents(rows, header):
    end = motion_end(header)
    whole = [r for r in rows if r['time'] <= end + 1e-9]
    gd = [r for r in whole if r['time'] >= 0.2 - 1e-9] if end > 0.25 else whole
    return {'dent': max(r['windwardDent'] for r in gd), 'bodyDent': max(r['bodyDent'] for r in gd), 'leewardBulge': max(r['leewardBulge'] for r in whole),
            'width': header['width'], 'followError': max(r['hands'][0]['followError'] for r in gd if r['hands']),
            'maxAbsRotationDeg': max(abs(r['rotation']) for r in whole) * DEG}


def speed_at(rows, t):
    ts = [r['time'] for r in rows]
    return float(math.hypot(np.interp(t, ts, [r['centroidVelocities'][0][0] for r in rows]), np.interp(t, ts, [r['centroidVelocities'][0][1] for r in rows])))


def pos_at(rows, t):
    ts = [r['time'] for r in rows]
    return np.array([np.interp(t, ts, [r['centroids'][0][0] for r in rows]), np.interp(t, ts, [r['centroids'][0][1] for r in rows])])


def table_force(shape, phi):
    rows = TABLES[shape]['rows360']
    x = (phi * DEG) % 360.0
    i = int(x) % 360; j = (i + 1) % 360; a = x - int(x)
    return np.array(rows[i]['force']) * (1 - a) + np.array(rows[j]['force']) * a


def predict_throw(shape, rows, M, C, bfd, linear):
    """v' = F/M from the release state with the recorded theta(t): BFD the BM9 cubic table (|V| = 1, scaled by |v|^2) plus
    the isotropic linear term -2.310 v C |v| v (v_n = v_t = v; beta P / C = 1/((4/(3 pi))(1 + kappa_t))), decision 270
    -C |v| v."""
    t = np.array([r['time'] for r in rows]); th = np.array([r['rotation'] for r in rows])
    v = np.array(rows[0]['centroidVelocities'][0], float)
    out = {0.0: v.copy()}
    tt, dt = t[0], 1.0 / 2400.0
    lin = linear / ((4.0 / (3.0 * math.pi)) * 1.02)

    def acc(time, vel):
        speed = np.linalg.norm(vel)
        if not bfd: return -C * speed * vel / M
        theta = float(np.interp(time, t, th))
        phi = math.atan2(vel[1], vel[0]) - theta
        fb = table_force(shape, phi)
        c, s = math.cos(theta), math.sin(theta)
        return (np.array([c * fb[0] - s * fb[1], s * fb[0] + c * fb[1]]) * speed ** 2 - lin * C * vel) / M
    for mark in (0.5, 1.0, 2.0):
        while tt < t[0] + mark - 1e-12:
            h = min(dt, t[0] + mark - tt)
            k1 = acc(tt, v); k2 = acc(tt + h / 2, v + h / 2 * k1); k3 = acc(tt + h / 2, v + h / 2 * k2); k4 = acc(tt + h, v + h * k3)
            v = v + h / 6 * (k1 + 2 * k2 + 2 * k3 + k4); tt += h
        out[mark] = v.copy()
    return out


def throw(rows, header):
    end = motion_end(header)
    after = [r for r in rows if r['time'] > end + 1e-9]
    bfd = header['formDragShare'] > 0
    pred = predict_throw(header['shape'], after, header['inertialMassKg'], header['airDragC'], bfd, header.get('viscousNormalSpeed', 0.0) if bfd else 0.0)
    t0 = after[0]['time']
    tr = np.array([r['time'] for r in after]); vel = np.array([r['centroidVelocities'][0] for r in after])
    res = {}
    for mark in (0.5, 1.0, 2.0):
        vm = np.array([np.interp(t0 + mark, tr, vel[:, 0]), np.interp(t0 + mark, tr, vel[:, 1])]); vp = pred[mark]
        res[str(mark)] = {'speed': float(np.linalg.norm(vm)), 'predictionError': float(np.linalg.norm(vm) / np.linalg.norm(vp) - 1.0),
                          'directionDeg': float(math.atan2(vm[1], vm[0]) * DEG), 'predictedDirectionDeg': float(math.atan2(vp[1], vp[0]) * DEG)}
    return res | {'omegaEnd': rows[-1]['omega'], 'releaseRatio': float(np.linalg.norm(after[0]['centroidVelocities'][0]) / header['speed'])}


def drop(rows):
    y0 = rows[0]['centroids'][0][1]; out = {}
    for i in range(1, len(rows)):
        d0, d1 = y0 - rows[i - 1]['centroids'][0][1], y0 - rows[i]['centroids'][0][1]
        if d1 >= 1.0 > d0:
            a = (1.0 - d0) / (d1 - d0)
            v0, v1 = np.array(rows[i - 1]['centroidVelocities'][0]), np.array(rows[i]['centroidVelocities'][0])
            out['speedAt1m'] = float(np.linalg.norm(v0 + a * (v1 - v0))); out['rotationAt1mDeg'] = rows[i]['rotation'] * DEG; break
    out['rotationAt2sDeg'] = interp(rows, 'rotation', 2.0) * DEG
    return out


def glide(rows, header):
    rel = motion_end(header); p0 = pos_at(rows, rel)
    return {'speedAtRelease': speed_at(rows, rel), 'distance2s': float(np.linalg.norm(pos_at(rows, rel + 2.0) - p0)),
            'distance5s': float(np.linalg.norm(pos_at(rows, rel + 5.0) - p0))}


def terminal(rows, t_ref):
    return {'speedAtRef': speed_at(rows, t_ref), 'rotationAtRefDeg': interp(rows, 'rotation', t_ref) * DEG, 'tRef': t_ref}


def follow_error(rows, t_from, t_to):
    vals = [r['hands'][0]['followError'] for r in rows if t_from - 1e-9 <= r['time'] <= t_to + 1e-9 and r['hands']]
    return max(vals) if vals else None


def envelope_tau(rows, t0, t1, window=0.25):
    """Decay time constant of the envelope of the de-rigidified boundary mean displacement after the release t0: the
    maximum over consecutive `window` s windows in [t0 + 0.1, t1], fitted by ln; also the envelope values."""
    sel = [r for r in rows if t0 + 0.1 <= r['time'] <= t1]
    env = []
    start = sel[0]['time']
    while start < t1 - 1e-9:
        block = [r['deRigidMean'] for r in sel if start <= r['time'] < start + window]
        if block: env.append((start + 0.5 * window, max(block)))
        start += window
    t = np.array([p[0] for p in env]); y = np.log([p[1] for p in env])
    slope = np.polyfit(t, y, 1)[0]
    return (float(-1.0 / slope) if slope < 0 else None), [round(v * 1e3, 4) for _, v in env]


def window_mean_omega(rows, t_end, window):
    sel = [r['omega'] for r in rows if t_end - window - 1e-9 <= r['time'] <= t_end + 1e-9]
    return float(np.mean(sel))


def rel(a, b):
    return a / b - 1.0 if b else None


def b1(base, which):
    p = os.path.join(B1, f'results-{base}-{which}.ndjson.gz')
    return load(p) if os.path.exists(p) else None


def review(name):
    p = os.path.join(REV, f'results-{name}.ndjson.gz')
    return load(p) if os.path.exists(p) else None


runs = sorted(n[len('results-'):-len('.ndjson.gz')] for n in os.listdir(HERE) if n.startswith('results-') and n.endswith('.ndjson.gz'))
data = {run: load(os.path.join(HERE, f'results-{run}.ndjson.gz')) for run in runs}
tot = {run: totals(os.path.join(HERE, f'run-{run}.log')) for run in runs}
S = {'health': {}, 'gates': {}, 'readings': {}, 'cost': {}, 'reproduction': {}}
gates = S['gates']


def get(name):
    return data.get(name)


for run, (header, rows) in data.items():
    S['health'][run] = health(rows) | {'kernel': {k: header[k] for k in ('formDragShare', 'viscousNormalSpeed', 'viscousTangentialSpeed', 'rotationalDampingRate', 'lockMove', 'lockGrab')},
                                        'sourceCommit': header['sourceCommit'], 'startedAt': header['startedAt']}
S['allHealthy'] = all(h['maxCrossings'] == 0 and h['maxInverted'] == 0 and h['allConverged'] for h in S['health'].values())

# BD1 / BD15 dents
windows = {'bd1-move-notes-1.0': (0.07e-3, 1.65e-3), 'bd1-move-notes-3.0': (0.6e-3, 15e-3), 'bd1-move-round-1.0': (0.07e-3, 1.7e-3)}
for base, (lo, hi) in windows.items():
    f0, de, lm = get(f'{base}__f0'), get(f'{base}__def'), get(f'{base}__def__lm')
    if not (f0 and de): continue
    d0, dd = dents(f0[1], f0[0]), dents(de[1], de[0])
    e = {'deltaDent': dd['dent'] - d0['dent'], 'window': [lo, hi], 'bodyDelta': dd['bodyDent'] - d0['bodyDent'], 'leewardBulge': dd['leewardBulge'],
         'followError': dd['followError'], 'followError270': d0['followError'], 'width': dd['width']}
    e['pass'] = lo <= e['deltaDent'] <= hi and e['deltaDent'] <= 0.1 * dd['width'] and (base != 'bd1-move-round-1.0' or e['bodyDelta'] >= 3.4e-6)
    ref1 = b1(base, 'f1')
    if ref1: e['batch1DeltaDent'] = dents(ref1[1], ref1[0])['dent'] - d0['dent']
    if lm:
        dl = dents(lm[1], lm[0])
        e['locked'] = {'deltaDent': dl['dent'] - d0['dent'], 'maxAbsRotationDeg': dl['maxAbsRotationDeg'], 'followError': dl['followError'],
                       'pass': lo <= dl['dent'] - d0['dent'] <= hi and dl['followError'] <= 1.1 * dd['followError']}
    gates[f'BD1/BD15 {base}'] = e

# BD2
for base, limit in (('bd2-follow-round-0.3', 2.3e-3), ('bd2-follow-round-1.0', 6.2e-3)):
    f0, de = get(f'{base}__f0'), get(f'{base}__def')
    if not (f0 and de): continue
    d0, dd = dents(f0[1], f0[0]), dents(de[1], de[0])
    e = {'followError': dd['followError'], 'limit': limit, 'deltaDent': dd['dent'] - d0['dent'], 'anchorDent270': d0['dent'], 'rotation': vane(de[1], motion_end(de[0]) + 0.5)}
    e['pass'] = dd['followError'] <= limit
    e['deltaDentLowerBound'] = 0.03e-3 if base.endswith('1.0') else None
    e['deltaDentPass'] = (e['deltaDent'] >= 0.03e-3) if base.endswith('1.0') else None
    gates[f'BD2 {base}'] = e
lv, lv0 = get('vane-follow-round-1.0__def'), get('vane-follow-round-1.0__f0')
if lv and lv0:
    gates['BD2 long vane-follow-round-1.0 (5 m)'] = {'deltaDent': dents(lv[1], lv[0])['dent'] - dents(lv0[1], lv0[0])['dent'], 'follow': vane(lv[1], 5.0),
                                                      'follow270': vane(lv0[1], 5.0), 'batch1': vane(b1('vane-follow-round-1.0', 'f1')[1], 5.0)}

# BD3 / BD16 throw
for base in ('bd3-throw-round-1.0', 'bd3-throw-notes-1.0', 'bd3-throw-round-3.0', 'bd3-throw-notes-3.0'):
    f0, de = get(f'{base}__f0'), get(f'{base}__def')
    if not (f0 and de): continue
    t, t0 = throw(de[1], de[0]), throw(f0[1], f0[0])
    e = {'predictionError': {m: t[m]['predictionError'] for m in ('0.5', '1.0', '2.0')}, 'relTo270': {m: rel(t[m]['speed'], t0[m]['speed']) for m in ('0.5', '1.0', '2.0')},
         'deflectionDeg': {m: t[m]['directionDeg'] - t0[m]['directionDeg'] for m in ('0.5', '1.0', '2.0')},
         'predictedDeflectionSign': {m: math.copysign(1, t[m]['predictedDirectionDeg'] - t0[m]['directionDeg']) == math.copysign(1, t[m]['directionDeg'] - t0[m]['directionDeg']) for m in ('0.5', '1.0', '2.0')},
         'omegaEnd': t['omegaEnd'], 'releaseRatio': t['releaseRatio'], 'predictionError270': {m: t0[m]['predictionError'] for m in ('0.5', '1.0', '2.0')}}
    ref1 = b1(base, 'f1')
    if ref1: e['batch1RelTo270'] = {m: rel(throw(ref1[1], ref1[0])[m]['speed'], t0[m]['speed']) for m in ('0.5', '1.0', '2.0')}
    e['pass'] = all(abs(v) <= 0.05 for v in e['predictionError'].values())
    gates[f'BD3/BD16 {base}'] = e

# BD4 / BD16 drop
for base, center in (('bd4-drop-round', 0.089), ('bd4-drop-bunny', 0.186)):
    f0, de = get(f'{base}__f0'), get(f'{base}__def')
    if not (f0 and de): continue
    d, d0 = drop(de[1]), drop(f0[1])
    e = {'speedAt1m': d['speedAt1m'], 'relTo270': rel(d['speedAt1m'], d0['speedAt1m']), 'center': center, 'rotationAt1mDeg': d['rotationAt1mDeg'], 'rotationAt2sDeg': d['rotationAt2sDeg']}
    ref1 = b1(base, 'f1')
    if ref1: e['batch1RelTo270'] = rel(drop(ref1[1])['speedAt1m'], d0['speedAt1m'])
    e['pass'] = abs(e['relTo270'] - center) <= 0.05
    gates[f'BD4/BD16 {base}'] = e

# BD7
for base, limit in (('bd7-follow-round-deflated-1.0', 7.3e-3), ('bd7-follow-notes-deflated-1.0', 5.9e-3)):
    f0, de = get(f'{base}__f0'), get(f'{base}__def')
    if not (f0 and de): continue
    e = {'followError': dents(de[1], de[0])['followError'], 'followError270': dents(f0[1], f0[0])['followError'], 'limit': limit,
         'cpuRatio': tot[f'{base}__def']['cpuMeanMs'] / tot[f'{base}__f0']['cpuMeanMs'], 'newtonRatio': tot[f'{base}__def']['newtonMean'] / tot[f'{base}__f0']['newtonMean'],
         'newtonMax': [tot[f'{base}__def']['newtonMax'], tot[f'{base}__f0']['newtonMax']]}
    e['pass'] = e['followError'] <= limit and e['newtonRatio'] <= 1.2
    gates[f'BD7 {base}'] = e
f0, de = get('bd7-drop-round-deflated__f0'), get('bd7-drop-round-deflated__def')
if f0 and de:
    gates['BD7 bd7-drop-round-deflated'] = {'relTo270': rel(drop(de[1])['speedAt1m'], drop(f0[1])['speedAt1m']),
                                            'newtonRatio': tot['bd7-drop-round-deflated__def']['newtonMean'] / tot['bd7-drop-round-deflated__f0']['newtonMean']}

# BD12 stop and release spin
for base, shape, state in (('spin-move-round-1.0', 'round', 'normal'), ('spin-move-notes-1.0', 'notes', 'normal'),
                           ('spin-move-round-deflated-1.0', 'round', 'deflated'), ('spin-move-notes-deflated-1.0', 'notes', 'deflated')):
    de = get(f'{base}__def')
    if not de: continue
    k = KW + klin(shape, state)
    s = spin(de[1], 0.5)
    s['k'] = k
    s['predictedSettleS'] = math.log(abs(s['omegaAtStop']) / 0.05) / k if abs(s['omegaAtStop']) > 0.05 else 0.0
    ok = s['settleAfterStopS'] is not None and s['settleAfterStopS'] <= 6.0 and (state == 'deflated' or abs(s['rotationAfterStopDeg']) <= 90.0)
    rate_ok = s['decayRateFit'] is not None and abs(s['decayRateFit'] / k - 1.0) <= 0.10
    pred_ok = s['settleAfterStopS'] is not None and s['predictedSettleS'] > 0 and abs(s['settleAfterStopS'] / s['predictedSettleS'] - 1.0) <= 0.20
    s['pass'] = ok and rate_ok and pred_ok
    s['passParts'] = {'settleAndAngle': ok, 'decayRate': rate_ok, 'prediction': pred_ok}
    ref1 = b1(base, 'f1')
    if ref1: s['batch1'] = spin(ref1[1], 0.5)
    rv = review(f'{base}__n0.003_0.003_0.6')
    if rv: s['addendumScratch'] = spin(rv[1], 0.5)
    gates[f'BD12 {base}'] = s
for base in ('spin-move-round-0.3', 'spin-move-round-3.0'):
    de = get(f'{base}__def')
    if de: S['readings'][f'BD12 variant {base}'] = spin(de[1], motion_end(de[0]))
for base, shape in (('throwspin-round-deflated-1.0', 'round'), ('throwspin-notes-deflated-1.0', 'notes')):
    de = get(f'{base}__def')
    if not de: continue
    k = KW + klin(shape, 'deflated')
    rel_t = motion_end(de[0])
    w_rel = interp(de[1], 'omega', rel_t)
    late = max(abs(r['omega']) for r in de[1] if rel_t + 5.0 <= r['time'] <= rel_t + 10.0)
    gates[f'BD12 {base}'] = {'omegaAtRelease': w_rel, 'maxOmega5to10s': late, 'limit': 2.0 * math.exp(-5.0 * k) * abs(w_rel),
                             'rotationAfterReleaseDeg': (de[1][-1]['rotation'] - interp(de[1], 'rotation', rel_t)) * DEG,
                             'pass': late <= 2.0 * math.exp(-5.0 * k) * abs(w_rel)}

# BD13 vane during motion
b1_over = {'vane-move-round-1.0': 36.1, 'vane-move-round-110deg': 12.0, 'vane-move-notes-1.0': 16.6}
for base, shape in (('vane-move-round-1.0', 'round'), ('vane-move-round-110deg', 'round'), ('vane-move-notes-1.0', 'notes')):
    de = get(f'{base}__def')
    if not de: continue
    v = vane(de[1], 15.0)
    stable = [z for z in TABLES[shape]['zeroTorque'] if z['stable']][0]
    zeta = stable['dampingRatio'] + (KW + klin(shape, 'normal')) / (2 * stable['naturalFrequency'])
    v['linearisedZeta'] = zeta
    v['batch1FirstOvershootDeg'] = b1_over[base]
    v['pass'] = (v['significantSwings'] <= (3 if shape == 'round' else 1) and v['firstOvershootDeg'] <= 0.6 * b1_over[base]
                 and v['dampingRatioFirstExtrema'] is not None and abs(v['dampingRatioFirstExtrema'] / zeta - 1.0) <= 0.15 and v['settleDuringMotionS'] <= 7.0)
    ref1 = b1(base, 'f1')
    if ref1: v['batch1'] = vane(ref1[1], 15.0)
    rv = review(f'{base}__n0.003_0.003_0.6')
    if rv: v['addendumScratch'] = vane(rv[1], 15.0)
    gates[f'BD13 {base}'] = v
for base, shape in (('vane-move-heart-0.3', 'heart'), ('vane-move-treble-0.3', 'treble')):
    de = get(f'{base}__def')
    if not de: continue
    v = vane(de[1], 15.0)
    stable = [z['angleDeg'] for z in TABLES[shape]['zeroTorque'] if z['stable']]
    S['readings'][f'BD13 slow {base}'] = v | {'cubicStableDirectionsDeg': stable}

# BD14 settings
for base, limit in (('vane-move-round-1.0', 1.0), ('vane-move-round-110deg', 1.0), ('vane-move-notes-1.0', 1.0), ('move-round-3.0', 3.0), ('move-notes-3.0', 3.0)):
    lm, de = get(f'{base}__def__lm'), get(f'{base}__def')
    if not (lm and de): continue
    end = motion_end(lm[0])
    th = max(abs(r['rotation']) for r in lm[1] if r['time'] <= end + 1e-9) * DEG
    err, err0 = follow_error(lm[1], 0.2, end), follow_error(de[1], 0.2, end)
    gates[f'BD14a {base}'] = {'maxAbsRotationDeg': th, 'limit': limit, 'followError': err, 'followErrorAllowed': err0,
                              'unlockedMaxAbsRotationDeg': max(abs(r['rotation']) for r in de[1] if r['time'] <= end + 1e-9) * DEG,
                              'pass': th <= limit and err <= 1.1 * err0}
for base in ('spin-move-round-1.0', 'spin-move-notes-1.0', 'spin-move-round-deflated-1.0', 'spin-move-notes-deflated-1.0'):
    lm = get(f'{base}__def__lm')
    if not lm: continue
    th = max(abs(r['rotation']) for r in lm[1]) * DEG
    gates[f'BD14a hold {base}'] = {'maxAbsRotationDeg': th, 'pass': th <= 1.0}
for base in ('spinrel-move-round-1.0', 'spinrel-move-notes-1.0', 'spinrel0g-move-round-1.0', 'spinrel0g-move-notes-1.0'):
    lm = get(f'{base}__def__lm')
    if not lm: continue
    rel_t = lm[0]['releaseTime']
    # Released while held still (gravity on): within 1 s of the release |omega| < 0.05 rad/s (no spin from the release);
    # afterwards the free fall turns the round knot-down pose (the unstable fall direction of BM9), registered.
    first = [r for r in lm[1] if rel_t - 1e-9 <= r['time'] <= rel_t + 1.0 + 1e-9]
    w = max(abs(r['omega']) for r in first)
    gates[f'BD14a release {base}'] = {'releaseTime': rel_t, 'maxOmegaWithin1sAfterRelease': w, 'maxAbsRotationBeforeReleaseDeg': max(abs(r['rotation']) for r in lm[1] if r['time'] <= rel_t) * DEG,
                                      'rotationAfterReleaseDeg': (lm[1][-1]['rotation'] - interp(lm[1], 'rotation', rel_t)) * DEG,
                                      'maxOmegaLaterFall': max(abs(r['omega']) for r in lm[1] if r['time'] > rel_t + 1.0), 'pass': w < 0.05}
for base in ('ramp-follow-round-1.0', 'ramp-follow-notes-1.0'):
    lg, de = get(f'{base}__def__lg'), get(f'{base}__def')
    if not (lg and de): continue
    end = motion_end(lg[0])
    th = max(abs(r['rotation']) for r in lg[1] if r['time'] <= end + 1e-9) * DEG
    th_late = max(abs(r['rotation']) for r in lg[1] if 0.5 - 1e-9 <= r['time'] <= end + 1e-9) * DEG
    err, err0 = follow_error(lg[1], 0.45, end), follow_error(de[1], 0.45, end)
    gates[f'BD14b {base}'] = {'maxAbsRotationDeg': th, 'maxAbsRotationAfterRampPlus0.25sDeg': th_late, 'followError': err, 'followErrorAllowed': err0,
                              'unlockedMaxAbsRotationDeg': max(abs(r['rotation']) for r in de[1] if r['time'] <= end + 1e-9) * DEG,
                              'pass': th <= 2.0 and th_late <= 1.0 and err <= 1.1 * err0}
st = get('step-follow-round-1.0__def__lg')
if st: S['readings']['BD14b step start (registered)'] = {'maxAbsRotationDeg': max(abs(r['rotation']) for r in st[1] if r['time'] <= motion_end(st[0])) * DEG,
                                                          'afterRampPlus0.25sDeg': max(abs(r['rotation']) for r in st[1] if 0.25 <= r['time'] <= motion_end(st[0])) * DEG}
for base in ('side-hold-round', 'side-hold-notes'):
    lg, de = get(f'{base}__def__lg'), get(f'{base}__def')
    if not (lg and de): continue
    th = max(abs(r['rotation']) for r in lg[1]) * DEG
    gates[f'BD14b {base}'] = {'maxAbsRotationDeg': th, 'unlockedMaxAbsRotationDeg': max(abs(r['rotation']) for r in de[1]) * DEG, 'pass': th <= 1.0}
tg = get('vane-move-round-1.0__def__tg')
if tg:
    a1 = interp(tg[1], 'rotation', 1.0)
    dev = max(abs(r['rotation'] - a1) for r in tg[1] if 1.0 <= r['time'] <= 6.0) * DEG
    gates['BD14c vane-move-round-1.0 toggle 1 s / 6 s'] = {'deviationWhileLockedDeg': dev, 'angleAt1sDeg': a1 * DEG, 'afterUnlock': vane([r for r in tg[1] if r['time'] >= 6.0], 15.0), 'pass': dev <= 1.0}

# BD17 cost (single pass, four runs in parallel: magnitudes only)
for run in runs:
    if run.endswith('__def') and f'{run[:-5]}__bfd' in tot:
        S['cost'][f'lowSpeed {run[:-5]}'] = {'cpuRatio': tot[run]['cpuMeanMs'] / tot[f'{run[:-5]}__bfd']['cpuMeanMs'], 'newtonRatio': tot[run]['newtonMean'] / tot[f'{run[:-5]}__bfd']['newtonMean'],
                                             'newtonMax': [tot[run]['newtonMax'], tot[f'{run[:-5]}__bfd']['newtonMax']]}
    if run.endswith(('__def__lm', '__def__lg')) and run[:-4] in tot:
        S['cost'][f'hold {run}'] = {'cpuRatio': tot[run]['cpuMeanMs'] / tot[run[:-4]]['cpuMeanMs'], 'newtonRatio': tot[run]['newtonMean'] / tot[run[:-4]]['newtonMean'],
                                    'newtonMax': [tot[run]['newtonMax'], tot[run[:-4]]['newtonMax']]}
    if run.endswith('__def') and f'{run[:-5]}__f0' in tot:
        S['cost'][f'vs270 {run[:-5]}'] = {'cpuRatio': tot[run]['cpuMeanMs'] / tot[f'{run[:-5]}__f0']['cpuMeanMs'], 'newtonRatio': tot[run]['newtonMean'] / tot[f'{run[:-5]}__f0']['newtonMean']}

# BD18 low-speed translation
for base in ('glide-round-0.1', 'glide-round-0.3', 'glide-notes-0.3'):
    f0, bf, de = get(f'{base}__f0'), get(f'{base}__bfd'), get(f'{base}__def')
    if not (f0 and bf and de): continue
    g, g0, gb = glide(de[1], de[0]), glide(f0[1], f0[0]), glide(bf[1], bf[0])
    e = {'relToBFD': {k: rel(g[k], gb[k]) for k in ('distance2s', 'distance5s')}, 'relTo270': {k: rel(g[k], g0[k]) for k in ('distance2s', 'distance5s')},
         'bfdRelTo270': {k: rel(gb[k], g0[k]) for k in ('distance2s', 'distance5s')}}
    e['pass'] = all(v >= -0.05 for v in e['relToBFD'].values())
    gates[f'BD18 {base}'] = e
for base, tr in (('neutral-round-0.3', 10.0), ('neutral-round-0.1', 30.0)):
    f0, bf, de = get(f'{base}__f0'), get(f'{base}__bfd'), get(f'{base}__def')
    if not (f0 and bf and de): continue
    t, t0, tb = terminal(de[1], tr), terminal(f0[1], tr), terminal(bf[1], tr)
    gates[f'BD18 {base}'] = {'relToBFD': rel(t['speedAtRef'], tb['speedAtRef']), 'relTo270': rel(t['speedAtRef'], t0['speedAtRef']), 'bfdRelTo270': rel(tb['speedAtRef'], t0['speedAtRef']),
                             'rotationAtRefDeg': t['rotationAtRefDeg'], 'pass': rel(t['speedAtRef'], tb['speedAtRef']) >= -0.05}

# BD9 REL
rels = {c: get(f'rel-notes-1.0__{c}') for c in ('f0', 'def', 'iso25')}
if all(rels.values()):
    taus = {c: envelope_tau(v[1], motion_end(v[0]), motion_end(v[0]) + 4.0) for c, v in rels.items()}
    e = {'tau': {c: t[0] for c, t in taus.items()}, 'envelopeMm': {c: t[1] for c, t in taus.items()}}
    if taus['f0'][0] and taus['def'][0]: e['ratioDefTo270'] = taus['def'][0] / taus['f0'][0]
    if taus['f0'][0] and taus['iso25'][0]: e['ratioIso25To270'] = taus['iso25'][0] / taus['f0'][0]
    e['pass'] = e.get('ratioDefTo270') is not None and e['ratioDefTo270'] <= 1.5
    gates['BD9 rel-notes-1.0'] = e

# BD6 bunny spin, window-mean omega at 8 s (1 s and 2 s windows)
bd6 = {}
for c in ('def', 'bfd'):
    for suffix, label in (('', 'lambda1'), ('__l0', 'lambda0'), ('__t0', 'lambda1-tau0'), ('__l0t0', 'lambda0-tau0')):
        base = get(f'spin-bunny-0__{c}{suffix}')
        if not base: continue
        for r in ('0.1', '0.25'):
            m = get(f'spin-bunny-{r}__{c}{suffix}')
            if not m: continue
            for win in (1.0, 2.0):
                w_m, w_0 = window_mean_omega(m[1], 8.0, win), window_mean_omega(base[1], 8.0, win)
                bd6[f'{c} {label} rms{r} window{win}'] = {'omegaBar8sDegS': w_m * DEG, 'omegaBar8sNoModesDegS': w_0 * DEG, 'deltaDegS': (w_m - w_0) * DEG, 'omega0DegS': base[1][0]['omega'] * DEG}
if bd6:
    e = {'variants': bd6}
    checks = []
    for c in ('def', 'bfd'):
        for r in ('0.1', '0.25'):
            for win in (1.0, 2.0):
                for one_label, zero_label in (('lambda1', 'lambda0'), ('lambda1-tau0', 'lambda0-tau0')):
                  one, zero = bd6.get(f'{c} {one_label} rms{r} window{win}'), bd6.get(f'{c} {zero_label} rms{r} window{win}')
                  if one and zero:
                    checks.append({'case': f'{c} {one_label} rms{r} window{win}', 'delta1': one['deltaDegS'], 'delta0': zero['deltaDegS'],
                                   # |Delta_1| <= 0.1 |Delta_0| where the control is measurable (|Delta_0| >= 0.05 deg/s), always |Delta_1| <= 0.05.
                                   'pass': (abs(zero['deltaDegS']) < 0.05 or abs(one['deltaDegS']) <= 0.1 * abs(zero['deltaDegS'])) and abs(one['deltaDegS']) <= 0.05
                                           and one['omegaBar8sDegS'] <= 1.02 * one['omega0DegS']})
    e['checks'] = checks
    e['controlMeasurable'] = any(abs(v['deltaDegS']) >= 0.05 for k, v in bd6.items() if 'lambda0' in k)
    e['pass'] = e['controlMeasurable'] and all(ch['pass'] for ch in checks)
    gates['BD6 spin-bunny'] = e

# BD5 notes release
bd5 = {}
for g in ('f0-tau0', 'f0-tau0.04', 'def-tau0', 'def-tau0.04'):
    p = os.path.join(HERE, f'bd5-{g}.json')
    if os.path.exists(p):
        j = json.load(open(p))
        bd5[g] = {k: j[k] for k in ('stops', 'holdEndDeformation', 'holdEndGrabForce', 'holdEndSpeed', 'releaseEndDeformation', 'releaseEndSpeed', 'peakGrabForce',
                                     'maximumFrameDisplacement', 'maximumFrameDisplacementFrame')} | {'maxCrossings': max(f['crossings'] for f in j['frames']), 'maxInverted': max(f['inverted'] for f in j['frames'])}
if bd5:
    archive = {'f0-tau0': (6.140e-3, 0.246703), 'f0-tau0.04': (3.648e-3, 0.051699)}
    e = {'groups': bd5, 'archive270_271': {'tau0 (decision 270)': archive['f0-tau0'], 'tau0.04 (decision 271)': archive['f0-tau0.04']}}
    for g, (d, v) in archive.items():
        if g in bd5: e[f'reproduction {g}'] = {'deformationRel': rel(bd5[g]['releaseEndDeformation'], d), 'speedRel': rel(bd5[g]['releaseEndSpeed'], v)}
    if 'def-tau0.04' in bd5:
        b = bd5['def-tau0.04']
        e['groupB'] = {'deformationRelTo271': rel(b['releaseEndDeformation'], archive['f0-tau0.04'][0]), 'speedRelTo271': rel(b['releaseEndSpeed'], archive['f0-tau0.04'][1])}
        e['pass'] = abs(e['groupB']['deformationRelTo271']) <= 0.2 and abs(e['groupB']['speedRelTo271']) <= 0.2
    if 'def-tau0' in bd5:
        a = bd5['def-tau0']
        e['groupA'] = {'deformationRelTo270': rel(a['releaseEndDeformation'], archive['f0-tau0'][0]), 'speedRelTo270': rel(a['releaseEndSpeed'], archive['f0-tau0'][1])}
    gates['BD5 notes release'] = e

# P3-B GD5 (release speed 80 % to 120 % of the cursor) and GD7 (ball: rotation of B) re-run.
for c in ('f0', 'def'):
    g = get(f'gd5-throw-round__{c}')
    if g:
        end = motion_end(g[0])
        after = [r for r in g[1] if r['time'] > end + 1e-9]
        ratio = float(np.linalg.norm(after[0]['centroidVelocities'][0]) / g[0]['speed'])
        gates[f'GD5 re-run {c}'] = {'releaseRatio': ratio, 'pass': 0.8 <= ratio <= 1.2}
    b = get(f'gd7-ball__{c}')
    if b:
        rot = [r['handledRotation'] for r in b[1] if r.get('handledRotation') is not None]
        gap = [r['pairDistance'] for r in b[1] if r.get('pairDistance') is not None]
        S['readings'][f'GD7 re-run {c}'] = {'maxAbsRotationBDeg': max(abs(x) for x in rot) * DEG, 'finalRotationBDeg': rot[-1] * DEG, 'minimumPairDistance': min(gap)}

# BD8 rebound: e = -(v_B - v_A)_x at the end over the value of the first record.
es = {}
for c in ('bd8-collide__f0', 'bd8-collide__def', 'bd8-collide-nodrag__def'):
    g = get(c)
    if g:
        v0 = g[1][0]['centroidVelocities'][1][0] - g[1][0]['centroidVelocities'][0][0]
        v1 = g[1][-1]['centroidVelocities'][1][0] - g[1][-1]['centroidVelocities'][0][0]
        es[c] = -v1 / v0
if len(es) == 3:
    gates['BD8 D2 rebound'] = {'e': es, 'phase2NoDrag': 0.135, 'relDefTo270': rel(es['bd8-collide__def'], es['bd8-collide__f0']),
                               'pass': abs(rel(es['bd8-collide__def'], es['bd8-collide__f0'])) <= 0.10}

# Reproduction: formal default against the addendum scratch without the D_w row, and phi_f = 0 against batch 1 -f0.
for base in ('spin-move-round-1.0', 'vane-move-round-1.0', 'bd1-move-round-1.0'):
    de, rv = get(f'{base}__def'), review(f'{base}__n0.003_0.003_0.6_norow')
    if de and rv:
        diff = 0.0
        for a, b in zip(de[1], rv[1]):
            diff = max(diff, abs(a['rotation'] - b['rotation']), max(abs(p - q) for p, q in zip(a['centroids'][0], b['centroids'][0])))
        S['reproduction'][f'{base} def vs scratch norow'] = {'records': [len(de[1]), len(rv[1])], 'maxDifference': diff}
for base in ('bd1-move-notes-1.0', 'bd4-drop-round', 'bd3-throw-round-1.0'):
    f0, r0 = get(f'{base}__f0'), b1(base, 'f0')
    if f0 and r0:
        diff = 0.0
        for a, b in zip(f0[1], r0[1]):
            diff = max(diff, max(abs(p - q) for p, q in zip(a['centroids'][0], b['centroids'][0])), abs(a['rotation'] - b['rotation']))
        S['reproduction'][f'{base} f0 vs batch1 f0'] = {'records': [len(f0[1]), len(r0[1])], 'maxDifference': diff}
spin_bfd, spin_b1 = get('spin-move-round-1.0__bfd'), b1('spin-move-round-1.0', 'f1')
if spin_bfd and spin_b1:
    diff = max(max(abs(a['rotation'] - b['rotation']), max(abs(p - q) for p, q in zip(a['centroids'][0], b['centroids'][0]))) for a, b in zip(spin_bfd[1], spin_b1[1]))
    S['reproduction']['spin-move-round-1.0 bfd vs batch1 f1'] = {'records': [len(spin_bfd[1]), len(spin_b1[1])], 'maxDifference': diff}

json.dump(S, open(os.path.join(HERE, 'dynamics-summary.json'), 'w'), indent=1, sort_keys=True)
print(f"allHealthy={S['allHealthy']} runs={len(runs)}")
for name, g in gates.items():
    print(f"{'PASS' if g.get('pass') else ('----' if g.get('pass') is None else 'FAIL')} {name}: " + json.dumps({k: v for k, v in g.items() if k not in ('variants', 'groups', 'batch1', 'addendumScratch', 'follow270', 'afterUnlock')}, sort_keys=True, default=str)[:600])
for name, r in S['reproduction'].items(): print(f"REPRO {name}: {r}")
for name, c in S['cost'].items(): print(f"COST {name}: {c}")
for name, r in S['readings'].items(): print(f"READ {name}: {json.dumps(r, sort_keys=True)[:400]}")
