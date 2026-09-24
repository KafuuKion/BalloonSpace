#!/usr/bin/env python3
"""Boundary drag batch 1 summary (design docs/handoff/v2-boundary-drag-design-2026-09-24.md, BD1-BD4, BD7, BM9) from the
results-*.ndjson.gz, run-*.log, cpu-repeat.log and bm9-table.json written by run-bfd-b1.sh. Writes bfd-b1-summary.json and prints it.

Conventions (see README): dents are the largest values over the stated window of the per-record readings (GD6 rule:
windward = reference normal . motion direction > 0.5, nozzle vertices {0,1,2,93,94,95} excluded; body = also farther than
15 % of the perimeter in arc from the nozzle point); the drag-attributed dent is dent(phi_f = 1) - dent(phi_f = 0) of the
same scenario, read two ways: the difference of the two window maxima (design BD1) and the largest same-time difference
dent_1(t) - dent_0(t) (records aligned by step). The dynamic dents re-select the windward set every record from the rotated
reference normals against the centroid velocity, so they follow a turning body. Rotation is the unwrapped mass-weighted rigid-fit angle, omega = L / I about the mass centroid. A swing is
a sign change of omega counted with a 1e-3 rad/s dead band. The settle time is the last record with |omega| >= 0.05 rad/s
(None when the run ends above it). CPU and Newton iterations come from the TOTALS line of the log (every step, also for the
decimated long runs).
"""
import gzip, json, math, os, re, sys
import numpy as np

HERE = sys.argv[1] if len(sys.argv) > 1 else os.path.dirname(os.path.abspath(__file__))
DEG = 180.0 / math.pi


def load(path):
    header, rows = None, []
    with (gzip.open(path, 'rt') if path.endswith('.gz') else open(path)) as f:
        for line in f:
            r = json.loads(line)
            if r['kind'] == 'header': header = r
            elif r['kind'] == 'step': rows.append(r)
    return header, rows


def totals(run):
    text = open(os.path.join(HERE, f'run-{run}.log')).read()
    m = re.search(r'TOTALS steps=(\d+) cpuTotalS=(\S+) cpuMeanMs=(\S+) newtonTotal=(\d+) newtonMean=(\S+) newtonMax=(\d+) newtonMaxStep=(\d+)', text)
    done = re.search(r'status=(\S+)', text.strip().splitlines()[-1])
    return {'steps': int(m[1]), 'cpuMeanMs': float(m[3]), 'newtonMean': float(m[5]), 'newtonMax': int(m[6]), 'newtonMaxStep': int(m[7]),
            'status': done[1] if done else 'unknown'}


def window(rows, t0, t1):
    return [r for r in rows if t0 - 1e-9 <= r['time'] <= t1 + 1e-9]


def spectrum(signal, fs):
    x = np.asarray(signal, float)
    t = np.arange(len(x))
    x = (x - np.polyval(np.polyfit(t, x, 1), t)) * np.hanning(len(x))
    return np.fft.rfftfreq(len(x), 1.0 / fs), np.abs(np.fft.rfft(x)) ** 2


def high_share(rows, dt):
    """P3-B GD2 rule: per anchor-neighbourhood vertex, 20 Hz+ share of the de-rigidified velocity power (both
    components, trend removed, Hann window); the largest over the vertices."""
    if len(rows) < 16: return None
    v = np.array([r['neighbourhoodVelocities'] for r in rows])
    shares = []
    for i in range(v.shape[1] // 2):
        tot = high = 0.0
        for sig in (v[:, 2 * i], v[:, 2 * i + 1]):
            f, p = spectrum(sig, 1.0 / dt)
            tot += p[1:].sum(); high += p[f >= 20.0].sum()
        shares.append(high / tot if tot > 0 else 0.0)
    return float(max(shares))


def rotation_readings(rows, t_end_motion=None):
    t = np.array([r['time'] for r in rows]); th = np.array([r['rotation'] for r in rows]); om = np.array([r['omega'] for r in rows])
    k = int(np.argmax(np.abs(th)))
    swings, sign = 0, 0
    extrema = []
    for i, w in enumerate(om):
        if abs(w) < 1e-3: continue
        s = 1 if w > 0 else -1
        if sign != 0 and s != sign:
            swings += 1
            extrema.append((float(t[i]), float(th[i])))
        sign = s
    above = np.nonzero(np.abs(om) >= 0.05)[0]
    settle = None if len(above) and above[-1] == len(om) - 1 else (float(t[above[-1]]) if len(above) else 0.0)
    out = {'maxAngleDeg': float(th[k] * DEG), 'maxAngleAtS': float(t[k]), 'swings': swings, 'settleTimeS': settle,
           'finalAngleDeg': float(th[-1] * DEG), 'finalOmega': float(om[-1]), 'maxAbsOmega': float(np.max(np.abs(om))),
           'extrema': extrema}
    def at(time):
        if time > t[-1] + 1e-9: return None
        return float(np.interp(time, t, th) * DEG)
    out['angleAt1.5sDeg'] = at(1.5)
    if t_end_motion is not None:
        m = t <= t_end_motion + 1e-9
        above_m = np.nonzero((np.abs(om) >= 0.05) & m)[0]
        out['motionEndS'] = t_end_motion
        out['angleAtMotionEndDeg'] = at(t_end_motion)
        out['omegaAtMotionEnd'] = float(np.interp(t_end_motion, t, om))
        out['settleDuringMotionS'] = None if len(above_m) and above_m[-1] == np.nonzero(m)[0][-1] else (float(t[above_m[-1]]) if len(above_m) else 0.0)
    return out


def oscillation(extrema, theta_eq_deg):
    """Damped period and damping ratio from successive extrema of theta about theta_eq."""
    if len(extrema) < 3: return None
    times = [e[0] for e in extrema]; amps = [abs(e[1] * DEG - theta_eq_deg) for e in extrema]
    half = np.diff(times)
    dec = [math.log(a / b) for a, b in zip(amps, amps[1:]) if a > 0 and b > 0]
    if not dec: return None
    delta = 2.0 * float(np.mean(dec))
    zeta = delta / math.sqrt(4 * math.pi ** 2 + delta ** 2)
    return {'periodS': 2.0 * float(np.mean(half)), 'dampingRatio': zeta, 'extremaCount': len(extrema), 'amplitudesDeg': amps}


table = json.load(open(os.path.join(HERE, 'bm9-table.json')))
tables = {t['shape']: t for t in table}


def table_force(shape, phi):
    rows = tables[shape]['rows360']
    x = (phi * DEG) % 360.0
    i = int(x) % 360; j = (i + 1) % 360; a = x - int(x)
    return np.array(rows[i]['force']) * (1 - a) + np.array(rows[j]['force']) * a


def predict_throw(shape, rows, M, C, bfd):
    """Integrate v' = F(v)/M from the release state with the recorded theta(t): BFD uses the BM9 table force at the
    body-frame direction (|V| = 1, scaled by |v|^2), decision 270 uses -C |v| v."""
    t = np.array([r['time'] for r in rows]); th = np.array([r['rotation'] for r in rows])
    v = np.array(rows[0]['centroidVelocities'][0], float)
    out = {0.0: v.copy()}
    marks = [0.5, 1.0, 2.0]
    tt, dt = t[0], 1.0 / 2400.0
    def acc(time, vel):
        speed = np.linalg.norm(vel)
        if not bfd: return -C * speed * vel / M
        theta = float(np.interp(time, t, th))
        phi = math.atan2(vel[1], vel[0]) - theta
        fb = table_force(shape, phi)
        c, s = math.cos(theta), math.sin(theta)
        return np.array([c * fb[0] - s * fb[1], s * fb[0] + c * fb[1]]) * speed ** 2 / M
    for mark in marks:
        while tt < t[0] + mark - 1e-12:
            h = min(dt, t[0] + mark - tt)
            k1 = acc(tt, v); k2 = acc(tt + h / 2, v + h / 2 * k1); k3 = acc(tt + h / 2, v + h / 2 * k2); k4 = acc(tt + h, v + h * k3)
            v = v + h / 6 * (k1 + 2 * k2 + 2 * k3 + k4); tt += h
        out[mark] = v.copy()
    return out


summary = {'table': {s: {k: t[k] for k in ('referencePerimeter', 'beta', 'identityRelative', 'average72', 'average360', 'alongRange', 'lateralMax',
                                         'leverArmMax', 'angularAccelerationMax', 'alongMinusY', 'momentOfInertia', 'zeroTorque', 'airDragC', 'inertialMassKg')}
                     for s, t in tables.items()}}
runs = sorted(n[len('results-'):-len('.ndjson.gz')] for n in os.listdir(HERE) if n.startswith('results-') and n.endswith('.ndjson.gz'))
data = {}
series = {}
for run in runs:
    header, rows = load(os.path.join(HERE, f'results-{run}.ndjson.gz'))
    series[run] = rows
    s = totals(run)
    s.update({'maxCrossings': max(r['crossings'] for r in rows), 'maxInverted': max(r['inverted'] for r in rows), 'splits': sum(r['splits'] for r in rows),
              'allConverged': all(r['stopReason'] in ('converged', 'completed') for r in rows), 'width': header['width'],
              'formDragShare': header['formDragShare'], 'beta': header['formDragBeta'], 'recordedSteps': len(rows),
              'sourceCommit': header['sourceCommit'], 'taskID': header['taskID'], 'startedAt': header['startedAt']})
    mode, speed, travel = header['mode'], header['speed'], header['travel']
    motion_end = travel / speed if mode in ('move', 'follow', 'throw') else None
    s['rotation'] = rotation_readings(rows, motion_end)
    if mode in ('move', 'follow'):
        whole = window(rows, 0.0, motion_end)
        gd = window(rows, 0.2, motion_end) if motion_end > 0.25 else whole
        s['dentWholeMotion'] = max(r['windwardDent'] for r in whole)
        s['dentGD6Window'] = max(r['windwardDent'] for r in gd)
        s['dentAllWindwardGD6Window'] = max(r['windwardIndentation'] for r in gd)
        s['bodyDentWholeMotion'] = max(r['bodyDent'] for r in whole)
        s['bodyDentGD6Window'] = max(r['bodyDent'] for r in gd)
        s['dynamicDentGD6Window'] = max(r['dynamicWindwardDent'] for r in gd)
        s['dynamicBodyDentGD6Window'] = max(r['dynamicBodyDent'] for r in gd)
        s['gd6Window'] = [gd[0]['time'], gd[-1]['time']]
        s['leewardBulgeWholeMotion'] = max(r['leewardBulge'] for r in whole)
        late = window(rows, 0.5 * motion_end, motion_end)
        s['dentSecondHalfMean'] = float(np.mean([r['windwardDent'] for r in late]))
        s['leewardSecondHalfMean'] = float(np.mean([r['leewardBulge'] for r in late]))
        s['dentWholeRun'] = max(r['windwardDent'] for r in rows)
        s['followErrorMaxAfter0.2s'] = max(r['hands'][0]['followError'] for r in gd if r['hands'])
        s['nearPressOverMeanMax'] = max(r['deRigidNearPress'] / r['deRigidMean'] for r in gd if r['deRigidMean'] > 1e-12) if any(r['deRigidMean'] > 1e-12 for r in gd) else None
        s['deRigidMaxMotion'] = max(r['deRigidMax'] for r in whole)
        if header['dt'] == 1.0 / 240.0 and len(rows) == s['steps']:
            s['highShare20Hz'] = high_share(window(rows, 0.25, motion_end), header['dt']) if motion_end > 0.4 else high_share(window(rows, 0.0, motion_end + 0.5), header['dt'])
    if mode == 'throw':
        after = [r for r in rows if r['time'] > motion_end + 1e-9]
        M, C = header['inertialMassKg'], header['airDragC']
        pred = predict_throw(header['shape'], after, M, C, header['formDragShare'] > 0)
        t0 = after[0]['time']
        tr = np.array([r['time'] for r in after]); vel = np.array([r['centroidVelocities'][0] for r in after])
        res = {}
        for mark in (0.0, 0.5, 1.0, 2.0):
            vm = np.array([np.interp(t0 + mark, tr, vel[:, 0]), np.interp(t0 + mark, tr, vel[:, 1])])
            vp = pred[mark]
            res[f'{mark}'] = {'measured': vm.tolist(), 'predicted': vp.tolist(), 'speedMeasured': float(np.linalg.norm(vm)), 'speedPredicted': float(np.linalg.norm(vp)),
                              'relativeError': float(np.linalg.norm(vm) / np.linalg.norm(vp) - 1.0),
                              'directionDegMeasured': float(math.atan2(vm[1], vm[0]) * DEG), 'directionDegPredicted': float(math.atan2(vp[1], vp[0]) * DEG)}
        s['releaseVelocity'] = after[0]['centroidVelocities'][0]
        s['releaseRatio'] = float(np.linalg.norm(after[0]['centroidVelocities'][0]) / speed)
        s['throw'] = res
    if mode == 'drop':
        t = np.array([r['time'] for r in rows]); y = np.array([r['centroids'][0][1] for r in rows]); vy = np.array([r['centroidVelocities'][0][1] for r in rows])
        vx = np.array([r['centroidVelocities'][0][0] for r in rows]); th = np.array([r['rotation'] for r in rows])
        drop = y[0] - y
        s['drop'] = {'endDropM': float(drop[-1]), 'endSpeed': float(math.hypot(vx[-1], vy[-1]))}
        if drop[-1] >= 1.0:
            k = int(np.argmax(drop >= 1.0)); a = (1.0 - drop[k - 1]) / (drop[k] - drop[k - 1])
            s['drop'].update({'timeAt1mS': float(t[k - 1] + a * (t[k] - t[k - 1])), 'speedAt1m': float(math.hypot(vx[k - 1] + a * (vx[k] - vx[k - 1]), vy[k - 1] + a * (vy[k] - vy[k - 1]))),
                              'rotationAt1mDeg': float((th[k - 1] + a * (th[k] - th[k - 1])) * DEG), 'lateralVxAt1m': float(vx[k])})
    data[run] = s

summary['runs'] = data
# Paired comparisons (phi_f = 1 against phi_f = 0 of the same scenario).
pairs = {}
for run in runs:
    if not run.endswith('-f1') or run[:-1] + '0' not in data: continue
    a, b = data[run], data[run[:-1] + '0']
    base = run[:-3]
    p = {'cpuRatio': a['cpuMeanMs'] / b['cpuMeanMs'], 'newtonMeanRatio': a['newtonMean'] / b['newtonMean'], 'newtonMax': [a['newtonMax'], b['newtonMax']],
         'cpuMeanMs': [a['cpuMeanMs'], b['cpuMeanMs']], 'newtonMean': [a['newtonMean'], b['newtonMean']]}
    for key in ('dentWholeMotion', 'dentGD6Window', 'bodyDentWholeMotion', 'bodyDentGD6Window', 'leewardBulgeWholeMotion', 'dentSecondHalfMean', 'leewardSecondHalfMean',
                'dynamicDentGD6Window', 'dynamicBodyDentGD6Window'):
        if key in a: p['delta_' + key] = a[key] - b[key]; p[key] = [a[key], b[key]]
    if 'gd6Window' in a:
        # Same-time difference (records aligned by step): the largest dent(phi_f=1)(t) - dent(phi_f=0)(t) in the GD6 window.
        t0, t1 = a['gd6Window']
        ra = [r for r in series[run] if t0 - 1e-9 <= r['time'] <= t1 + 1e-9]
        rb = [r for r in series[run[:-1] + '0'] if t0 - 1e-9 <= r['time'] <= t1 + 1e-9]
        assert all(abs(x['time'] - y['time']) < 1e-9 for x, y in zip(ra, rb))
        for key in ('windwardDent', 'bodyDent', 'dynamicWindwardDent', 'dynamicBodyDent', 'leewardBulge'):
            p['sameTimeDeltaMax_' + key] = max(x[key] - y[key] for x, y in zip(ra, rb))
    for key in ('followErrorMaxAfter0.2s', 'highShare20Hz', 'nearPressOverMeanMax', 'releaseRatio'):
        if key in a: p[key] = [a.get(key), b.get(key)]
    if 'drop' in a and 'speedAt1m' in a['drop'] and 'speedAt1m' in b['drop']:
        p['speedAt1mRatioMinus1'] = a['drop']['speedAt1m'] / b['drop']['speedAt1m'] - 1.0
    if 'drop' in a and 'drop' in b:
        p['endSpeedRatioMinus1'] = a['drop']['endSpeed'] / b['drop']['endSpeed'] - 1.0
    if 'throw' in a:
        p['throwSpeedRatioMinus1'] = {m: a['throw'][m]['speedMeasured'] / b['throw'][m]['speedMeasured'] - 1.0 for m in a['throw']}
    pairs[base] = p
summary['pairs'] = pairs
# phi_iso fallback probe (G2 material): partial shares phi_f in {0.25, 0.5} against phi_f = 0 of the same scenario.
partial = {}
for run in runs:
    m = re.match(r'(.*)-f(0\.\d+)$', run)
    if not m or m[1] + '-f0' not in data: continue
    a, b = data[run], data[m[1] + '-f0']
    entry = {'formDragShare': float(m[2]), 'rotation': {k: v for k, v in a['rotation'].items() if k != 'extrema'}}
    for key in ('dentGD6Window', 'bodyDentGD6Window', 'leewardBulgeWholeMotion'):
        if key in a: entry['delta_' + key] = a[key] - b[key]
    partial[run] = entry
summary['partialShare'] = partial
# Oscillation of the steady-move turning runs against the BM9 linearisation (design 3.2).
osc = {}
for run in runs:
    if not (run.startswith('vane-move') and run.endswith('-f1')): continue
    shape = 'notes' if 'notes' in run else 'round'
    psi = 110.0 if '110deg' in run else 0.0
    stable = [z for z in tables[shape]['zeroTorque'] if z['stable']][0]
    final = data[run]['rotation']['angleAtMotionEndDeg']
    eq = psi - stable['angleDeg']
    eq += 360.0 * round((final - eq) / 360.0)
    ext = [e for e in data[run]['rotation']['extrema'] if e[0] <= data[run]['rotation']['motionEndS']]
    zeta, wn = stable['dampingRatio'], stable['naturalFrequency']
    osc[run] = {'thetaEqDeg': eq, 'initialOffsetDeg': 0.0 - eq, 'measured': oscillation(ext, eq),
                'linearised': {'periodS': 2 * math.pi / (wn * math.sqrt(1 - zeta ** 2)), 'dampingRatio': zeta, 'naturalFrequency': wn}}
summary['oscillation'] = osc
# CPU repeat: mean over the three alternating repetitions per scenario and phi_f.
cpu = {}
path = os.path.join(HERE, 'cpu-repeat.log')
if os.path.exists(path):
    for line in open(path):
        m = re.search(r'mode=(\S+) shape=(\S+) state=(\S+) speed=(\S+) formShare=(\S+) TOTALS .*cpuMeanMs=(\S+) newtonTotal=\d+ newtonMean=(\S+)', line)
        key = f'{m[1]}-{m[2]}-{m[3]}-{m[4]}'
        cpu.setdefault(key, {'f1': [], 'f0': [], 'newton_f1': [], 'newton_f0': []})
        cpu[key]['f' + m[5]].append(float(m[6])); cpu[key]['newton_f' + m[5]].append(float(m[7]))
    for key, c in cpu.items():
        c['cpuRatioOfMeans'] = float(np.mean(c['f1']) / np.mean(c['f0']))
        c['cpuRatioPerRepetition'] = [a / b for a, b in zip(c['f1'], c['f0'])]
        c['newtonRatio'] = float(np.mean(c['newton_f1']) / np.mean(c['newton_f0']))
summary['cpuRepeat'] = cpu
json.dump(summary, open(os.path.join(HERE, 'bfd-b1-summary.json'), 'w'), indent=1, sort_keys=True)
print(json.dumps({'pairs': pairs, 'oscillation': osc, 'cpuRepeat': cpu, 'partialShare': partial}, indent=1, sort_keys=True))
for run, s in data.items():
    print(run, json.dumps({k: v for k, v in s.items() if k not in ('sourceCommit', 'taskID', 'startedAt')}, sort_keys=True))
