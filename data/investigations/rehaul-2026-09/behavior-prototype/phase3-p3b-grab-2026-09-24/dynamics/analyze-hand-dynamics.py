#!/usr/bin/env python3
"""P3-B hand dynamics summary (design B.4 GD1-GD7) from the results-*.ndjson of run-hand-dynamics.sh.

Windows start 0.25 s after the grab and after every cursor event (motion start, stop) so the switch transients are
excluded; they are listed per run. Jitter (GD2): per anchor-neighbourhood vertex the de-rigidified velocity (both
components, linear trend removed, Hann window) and its share of spectral power at 20 Hz and above, the number of reversals
(consecutive samples with a negative dot product) per second, and the hand force along its mean direction (trend
removed, Hann window) with its 20 Hz+ share. Samples are the piece ends (240 Hz).
"""
import json, math, sys, os
import numpy as np

BARRIER_ACTIVATION = 1e-5  # SelfContactBarrier.activationDistance (m)

def load(path):
    header, rows = None, []
    with open(path) as f:
        for line in f:
            r = json.loads(line)
            if r['kind'] == 'header': header = r
            elif r['kind'] == 'step': rows.append(r)
    return header, rows

def window(rows, t0, t1):
    return [r for r in rows if t0 - 1e-9 <= r['time'] <= t1 + 1e-9]

def spectrum(signal, fs):
    """Power spectrum of the signal with its linear trend removed and a Hann window (a smooth decaying or drifting
    signal would otherwise leak into the high band through the jump of its periodic extension)."""
    x = np.asarray(signal, float)
    t = np.arange(len(x))
    x = (x - np.polyval(np.polyfit(t, x, 1), t)) * np.hanning(len(x))
    return np.fft.rfftfreq(len(x), 1.0 / fs), np.abs(np.fft.rfft(x)) ** 2

def high_share(signal, fs):
    if len(signal) < 8: return float('nan')
    f, p = spectrum(signal, fs)
    total = p[1:].sum()
    return float(p[f >= 20.0].sum() / total) if total > 0 else 0.0

def jitter(rows, dt):
    fs = 1.0 / dt
    v = np.array([r['neighbourhoodVelocities'] for r in rows])  # samples x (2 n)
    n = v.shape[1] // 2
    shares, reversals, rms = [], [], []
    duration = len(rows) * dt
    for i in range(n):
        vx, vy = v[:, 2 * i], v[:, 2 * i + 1]
        # combined share over both components
        def power(sig):
            f, p = spectrum(sig, fs)
            return p[1:].sum(), p[f >= 20.0].sum()
        tx, hx = power(vx); ty, hy = power(vy)
        shares.append(float((hx + hy) / (tx + ty)) if tx + ty > 0 else 0.0)
        dots = vx[1:] * vx[:-1] + vy[1:] * vy[:-1]
        reversals.append(float((dots < 0).sum() / duration))
        rms.append(float(np.sqrt(np.mean(vx ** 2 + vy ** 2))))
    forces = np.array([np.add(r['hands'][0]['spring'], r['hands'][0]['damping']) for r in rows if r['hands']])
    mean = forces.mean(axis=0)
    direction = mean / np.linalg.norm(mean) if np.linalg.norm(mean) > 0 else np.array([1.0, 0.0])
    along = forces @ direction
    return {
        'samples': len(rows), 'vertices': n,
        'maxVertexHighShare': max(shares), 'medianVertexHighShare': float(np.median(shares)),
        'maxReversalsPerSecond': max(reversals), 'medianReversalsPerSecond': float(np.median(reversals)),
        'maxVertexRMSSpeed': max(rms), 'medianVertexRMSSpeed': float(np.median(rms)),
        'handForceAlongMeanN': float(along.mean()), 'handForceHighShare': high_share(along, fs),
        'passShare': max(shares) <= 0.05, 'passReversals': max(reversals) <= 2.0, 'passForce': high_share(along, fs) <= 0.05,
    }

def base(header, rows):
    return {
        'steps': len(rows), 'endTime': rows[-1]['time'], 'status': 'completed' if all(r['stopReason'] in ('converged', 'completed') for r in rows) else 'stopped',
        'splits': sum(r['splits'] for r in rows), 'maxCrossings': max(r['crossings'] for r in rows), 'maxInverted': max(r['inverted'] for r in rows),
        'meanCPUms': 1e3 * sum(r['cpuSeconds'] for r in rows) / len(rows),
        'sourceCommit': header['sourceCommit'], 'taskID': header['taskID'], 'startedAt': header['startedAt'],
        'stiffness': header['stiffness'], 'forceCap': header['forceCap'], 'width': header['width'],
    }

def follow(header, rows, travel, move=False):
    s = base(header, rows)
    motion = window(rows, 0.2, travel)
    s['followErrorMaxAfter0.2s'] = max(r['hands'][0]['followError'] for r in motion)
    s['followErrorMeanAfter0.2s'] = sum(r['hands'][0]['followError'] for r in motion) / len(motion)
    s['followErrorFinal'] = rows[-1]['hands'][0]['followError'] if rows[-1]['hands'] else None
    ind = [r['windwardIndentation'] for r in motion]
    s['windwardIndentationMax'] = max(ind); s['windwardIndentationMean'] = sum(ind) / len(ind)
    s['windwardIndentationMaxOverWidth'] = max(ind) / header['width']
    s['deRigidMax'] = max(r['deRigidMax'] for r in motion)
    s['nearPressOverMeanMax'] = max(r['deRigidNearPress'] / r['deRigidMean'] for r in motion if r['deRigidMean'] > 0)
    s['maxHandForceN'] = max(math.hypot(*np.add(r['hands'][0]['spring'], r['hands'][0]['damping'])) for r in rows if r['hands'])
    return s

def main(directory):
    out = {}
    # 1/240 s steps with a command per piece against 1/120 s frames with 2 substeps (same per-piece targets).
    pair = [os.path.join(directory, f'results-follow-round-normal-1.0{suffix}.ndjson') for suffix in ('', '-frame')]
    if all(os.path.exists(p) for p in pair):
        (_, a), (_, b) = load(pair[0]), load(pair[1])
        a_by_time = {round(r['time'] * 240): r for r in a}
        worst = 0.0
        for r in b:
            q = a_by_time[round(r['time'] * 240)]
            worst = max(worst, max(abs(x - y) for x, y in zip(sum(r['centroids'], []) + r['hands'][0]['anchor'], sum(q['centroids'], []) + q['hands'][0]['anchor'])))
        out['scheduleEquivalence'] = {'frames': len(b), 'maxCentroidAndAnchorDifference': worst}
    for name in sorted(os.listdir(directory)):
        if not (name.startswith('results-') and name.endswith('.ndjson')): continue
        run = name[len('results-'):-len('.ndjson')]
        header, rows = load(os.path.join(directory, name))
        if not rows or run.endswith('-frame'): continue
        dt = header['dt']
        mode = header['mode']
        if mode == 'follow':
            travel = 0.5 / header['speed']
            s = follow(header, rows, travel)
            s['windows'] = {'motion': [0.2, travel]}
        elif mode == 'move':
            travel = 0.5 / header['speed']
            s = follow(header, rows, travel, move=True)
        elif mode == 'throw':
            travel = 0.5
            s = follow(header, rows, travel)
            at = min(rows, key=lambda r: abs(r['time'] - travel))
            s['releaseCentroidVx'] = at['centroidVelocities'][0][0]
            s['releaseRatio'] = at['centroidVelocities'][0][0] / 1.0
            after = [r['centroidVelocities'][0][0] for r in rows if r['time'] > travel + 1e-9]
            s['afterReleaseVxMonotoneDecreasing'] = all(b <= a + 1e-12 for a, b in zip(after, after[1:]))
            s['vxEnd'] = after[-1]
        elif mode == 'still':
            s = base(header, rows)
            s['jitterHold'] = jitter(window(rows, 0.25, 2.0), dt)
            s['jitterSlow'] = jitter(window(rows, 2.25, 4.0), dt)
            s['windows'] = {'hold': [0.25, 2.0], 'slow': [2.25, 4.0]}
        elif mode == 'wall':
            s = base(header, rows)
            travel = 0.070 / 0.3
            hold = window(rows, travel + 0.25, travel + 1.0)
            s['jitterHold'] = jitter(hold, dt)
            springs = [math.hypot(*r['hands'][0]['spring']) for r in hold]
            s['holdSpringN'] = [min(springs), max(springs)]
            s['holdFollowError'] = [min(r['hands'][0]['followError'] for r in hold), max(r['hands'][0]['followError'] for r in hold)]
            s['holdMinExternalGap'] = min(r['minimumExternalGap'] for r in hold if r['minimumExternalGap'] is not None)
            s['holdExtentX'] = min(r['extentX'] for r in hold)
            s['holdExtentOverWidth'] = s['holdExtentX'] / header['width']
            after = [r for r in rows if r['time'] > travel + 1.0 + 1e-9]
            gaps = [(r['time'] - travel - 1.0, r['minimumExternalGap']) for r in after]
            s['gapAfterRelease'] = {f'{t:.3f}': gap for t, gap in gaps if abs(t * 240 - round(t * 240)) < 1e-6 and round(t * 240) % 24 == 0}
            sep = [t for t, gap in gaps if gap is not None and gap > 1e-3]
            s['separatedAt1mmAfterRelease'] = sep[0] if sep else None
            s['centroidVxAfterRelease'] = after[-1]['centroidVelocities'][0][0]
            s['windows'] = {'hold': [travel + 0.25, travel + 1.0]}
        elif mode == 'ball':
            s = base(header, rows)
            settle = 0.5
            end = rows[-1]['time']
            drag = window(rows, settle + 0.45, end - 0.5)
            s['jitterDrag'] = jitter(drag, dt)
            s['minCrossGap'] = min(r['minimumCrossGap'] for r in rows if r['minimumCrossGap'] is not None)
            s['minGroundGap'] = min(r['minimumGroundGap'] for r in rows if r['minimumGroundGap'] is not None)
            s['aDisplacement'] = [rows[-1]['centroids'][0][0] - rows[0]['centroids'][0][0], rows[-1]['centroids'][0][1] - rows[0]['centroids'][0][1]]
            s['bFinalMinusA'] = [rows[-1]['centroids'][1][0] - rows[-1]['centroids'][0][0], rows[-1]['centroids'][1][1] - rows[-1]['centroids'][0][1]]
            s['maxFollowError'] = max(r['hands'][0]['followError'] for r in drag)
            s['windows'] = {'drag': [settle + 0.45, end - 0.5]}
            # Contact: A-B pair within the barrier activation distance; pairDirection (closest point of A to closest point
            # of B) is then the contact normal on A, pointing up on A's upper surface.
            contact = [r for r in rows if r['minimumCrossGap'] is not None and r['minimumCrossGap'] < BARRIER_ACTIVATION]
            if contact:
                t0, t1 = contact[0]['time'], contact[-1]['time']
                spans, previous = [], None
                for r in rows:
                    inside = r['minimumCrossGap'] is not None and r['minimumCrossGap'] < BARRIER_ACTIVATION
                    if inside and not previous: spans.append([r['time'], r['time']])
                    if inside: spans[-1][1] = r['time']
                    previous = inside
                s['contactSpans'] = spans
                s['contactNormalYMin'] = min(r['pairDirection'][1] for r in contact)
                s['contactNormalFirst'] = contact[0]['pairDirection']
                s['passContactOnTop'] = s['contactNormalYMin'] >= 0.7
                rel = lambda r: r['centroids'][1][0] - r['centroids'][0][0]
                s['bMinusAxAtContactStartEnd'] = [rel(contact[0]), rel(contact[-1])]
                s['aDisplacementDuringContact'] = [contact[-1]['centroids'][0][k] - contact[0]['centroids'][0][k] for k in (0, 1)]
                force = lambda r: math.hypot(*np.add(r['hands'][0]['spring'], r['hands'][0]['damping']))
                before = window(rows, t0 - 0.5, t0 - 1e-6)
                s['handForceBeforeContactMeanN'] = sum(force(r) for r in before) / len(before)
                s['handForceInContactMinN'] = min(force(r) for r in contact)
                s['bRotationDegDrag'] = [math.degrees(min(r['handledRotation'] for r in drag)), math.degrees(max(r['handledRotation'] for r in drag))]
                s['bRotationDegAtContact'] = math.degrees(contact[0]['handledRotation'])
                s['jitterContact'] = jitter(window(rows, t0, t1), dt)
                s['jitterAroundContact'] = jitter(window(rows, t0 - 0.25, t1 + 0.25), dt)
                s['jitterApproach'] = jitter(window(rows, settle + 0.45, t0 - 0.25), dt)
                s['windows'].update({'contact': [t0, t1], 'aroundContact': [t0 - 0.25, t1 + 0.25], 'approach': [settle + 0.45, t0 - 0.25]})
        else:
            continue
        out[run] = s
    json.dump(out, open(os.path.join(directory, 'hand-dynamics-summary.json'), 'w'), indent=1, sort_keys=True)
    for run, s in out.items():
        print(run, json.dumps({k: v for k, v in s.items() if k not in ('sourceCommit', 'taskID', 'startedAt')}, sort_keys=True))

main(sys.argv[1] if len(sys.argv) > 1 else os.path.dirname(os.path.abspath(__file__)))
