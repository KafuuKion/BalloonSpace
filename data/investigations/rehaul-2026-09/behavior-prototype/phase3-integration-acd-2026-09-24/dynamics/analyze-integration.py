#!/usr/bin/env python3
"""Integration dynamics summary (P3-INTEG-ACD) from results-*.ndjson of run-integration-dynamics.sh: completion, splits,
crossings, inverted triangles, the one-ledger residual with its rows, friction totals, and for combo the contact spans,
hand force readings, gas moles and inertial mass. Writes integration-summary.json."""
import json, math, os, sys

BARRIER_ACTIVATION = 1e-5

def load(path):
    header, rows = None, []
    for line in open(path):
        r = json.loads(line)
        if r['kind'] == 'header': header = r
        elif r['kind'] == 'step': rows.append(r)
    return header, rows

def norm(v): return math.hypot(v[0], v[1])

def summary(header, rows):
    s = {
        'steps': len(rows), 'endTime': rows[-1]['time'], 'stopped': [r['stopReason'] for r in rows if r['stopReason'] not in ('converged', 'completed')][:1],
        'splits': sum(r['splits'] for r in rows), 'maxCrossings': max(r['crossings'] for r in rows), 'maxInverted': max(r['inverted'] for r in rows),
        'balloonFriction': header['balloonFriction'], 'windowFriction': header['windowFriction'],
        'sourceCommit': header['sourceCommit'], 'taskID': header['taskID'], 'startedAt': header['startedAt'],
        'residualJ': rows[-1]['residualJ'], 'rowsJ': {k: v for k, v in rows[-1]['rows'].items() if v != 0.0},
        'minPieceFrictionDissipationJ': min(r['frictionDissipationJ'] for r in rows),
        'frictionFramesMax': max(r['frictionFrames'] for r in rows),
        'meanCPUms': 1e3 * sum(r['cpuSeconds'] for r in rows) / len(rows),
    }
    scale = sum(abs(v) for v in s['rowsJ'].values())
    s['residualOverRowScale'] = s['residualJ'] / scale if scale > 0 else None
    for key in ('minimumCrossGap', 'minimumGroundGap', 'minimumExternalGap'):
        values = [r[key] for r in rows if r.get(key) is not None]
        if values: s[key + 'Min'] = min(values)
    return s

def combo(header, rows, s):
    release = 0.090 / 0.3 + 0.5
    hold = [r for r in rows if 0.090 / 0.3 + 0.25 <= r['time'] <= release]
    drag = [r for r in rows if r['time'] <= release]
    after = [r for r in rows if r['time'] > release + 1e-9]
    contact = [r for r in rows if r.get('pairDistance') is not None and r['pairDistance'] < BARRIER_ACTIVATION]
    spans, previous = [], False
    for r in rows:
        inside = r.get('pairDistance') is not None and r['pairDistance'] < BARRIER_ACTIVATION
        if inside and not previous: spans.append([r['time'], r['time']])
        if inside: spans[-1][1] = r['time']
        previous = inside
    s['contactSpans'] = spans
    s['contactNormalFirst'] = contact[0]['pairDirection'] if contact else None
    spring = [norm(r['hands'][0]['spring']) for r in drag if r['hands']]
    damping = [norm(r['hands'][0]['damping']) for r in drag if r['hands']]
    s['handSpringMaxN'] = max(spring); s['handDampingMaxN'] = max(damping)
    s['handHoldSpringN'] = [min(norm(r['hands'][0]['spring']) for r in hold), max(norm(r['hands'][0]['spring']) for r in hold)]
    s['handHoldSpringMeanXY'] = [sum(r['hands'][0]['spring'][k] for r in hold) / len(hold) for k in (0, 1)]
    s['handAtRelease'] = {'spring': drag[-1]['hands'][0]['spring'], 'damping': drag[-1]['hands'][0]['damping'], 'followError': drag[-1]['hands'][0]['followError']}
    s['followErrorMax'] = max(r['hands'][0]['followError'] for r in drag if r['hands'])
    s['frictionDissipationHoldJ'] = sum(r['frictionDissipationJ'] for r in hold)
    s['frictionDissipationDragJ'] = sum(r['frictionDissipationJ'] for r in drag)
    s['frictionDissipationAfterJ'] = sum(r['frictionDissipationJ'] for r in after)
    s['gasMoles'] = [rows[0]['gasMoles'], drag[-1]['gasMoles'], rows[-1]['gasMoles']]
    s['gasInertialMassKg'] = [min(r['gasInertialMassKg'] for r in rows), max(r['gasInertialMassKg'] for r in rows)]
    s['gasWeightRatio'] = [min(r['gasWeightRatio'] for r in rows), max(r['gasWeightRatio'] for r in rows)]
    s['aDisplacement'] = [rows[-1]['centroids'][0][k] - rows[0]['centroids'][0][k] for k in (0, 1)]
    s['bDisplacement'] = [rows[-1]['centroids'][1][k] - rows[0]['centroids'][1][k] for k in (0, 1)]
    s['bRotationDeg'] = [math.degrees(min(r['handledRotation'] for r in rows)), math.degrees(max(r['handledRotation'] for r in rows))]
    s['pairDistanceAtRelease'] = drag[-1]['pairDistance']
    s['pairDistanceAfterRelease'] = {f"{r['time'] - release:.3f}": r['pairDistance'] for r in after if round((r['time'] - release) * 240) % 48 == 0}
    s['centroidVelocitiesEnd'] = rows[-1]['centroidVelocities']
    return s

def main(directory):
    out = {}
    for name in sorted(os.listdir(directory)):
        if not (name.startswith('results-') and name.endswith('.ndjson')): continue
        header, rows = load(os.path.join(directory, name))
        if not rows: continue
        run = name[len('results-'):-len('.ndjson')]
        s = summary(header, rows)
        if header['mode'] == 'combo': s = combo(header, rows, s)
        out[run] = s
    json.dump(out, open(os.path.join(directory, 'integration-summary.json'), 'w'), indent=1, sort_keys=True)
    for run, s in out.items():
        print(run, json.dumps({k: v for k, v in s.items() if k not in ('sourceCommit', 'taskID', 'startedAt')}, sort_keys=True))

main(sys.argv[1] if len(sys.argv) > 1 else os.path.dirname(os.path.abspath(__file__)))
