#!/usr/bin/env python3
"""P3-D1 gas dynamics summary: results-cycle.ndjson against ../oracle/cycle-1x.ndjson (same protocol, record k = state
after frame k), and the grab and move runs. Writes gas-dynamics-summary.json next to the results."""
import json, math, os, sys

here = sys.argv[1] if len(sys.argv) > 1 else os.path.dirname(os.path.abspath(__file__))

def load(path):
    rows = [json.loads(l) for l in open(path) if l.strip()]
    return rows[0], [r for r in rows[1:]]

summary = {}
header, cycle = load(os.path.join(here, 'results-cycle.ndjson'))
oracle = [json.loads(l) for l in open(os.path.join(here, '..', 'oracle', 'cycle-1x.ndjson')) if l.strip()]
n_std = header['standardMoles']
phases = {'toStandard ramp': (0, 59), 'standard hold': (60, 179), 'toMax ramp': (180, 239), 'max hold': (240, 359),
          'toEmpty ramp': (360, 419), 'empty hold': (420, 540)}
by = {r['index']: r for r in cycle}
orc = {r['frame']: r for r in oracle}
def span(key2, key1, lo, hi, relative=None):
    worst = 0.0
    for k in range(lo, hi + 1):
        if k not in by or k not in orc: continue
        d = abs(by[k][key2] - orc[k][key1])
        if relative: d /= relative(k)
        worst = max(worst, d)
    return worst
compare = {}
for name, (lo, hi) in phases.items():
    compare[name] = {
        'molesAbsMaxOverNstd': span('moles', 'moles', lo, hi) / n_std,
        'fillRatioAbsMax': span('standardRatio', 'fillRatio', lo, hi),
        'deltaPvs1xReferenceAbsMaxPa': span('pressureDeltaPa', 'referencePressureDeltaPa', lo, hi),
        'deltaPvs1xSnapshotAbsMaxPa': span('pressureDeltaPa', 'pressureDeltaPa', lo, hi),
        'deltaP2xAtEnd': by[hi]['pressureDeltaPa'] if hi in by else None,
        'deltaP1xReferenceAtEnd': orc[hi]['referencePressureDeltaPa'],
        'deltaP1xSnapshotAtEnd': orc[hi]['pressureDeltaPa'],
        'moles2xAtEnd': by[hi]['moles'] if hi in by else None,
        'moles1xAtEnd': orc[hi]['moles'],
        'netAreaOverGoalAtEnd': by[hi]['netArea'] / by[hi]['areaGoal'] if hi in by else None,
        'netArea2xAtEnd': by[hi]['netArea'] if hi in by else None,
        'chamberArea1xAtEnd': orc[hi]['chamberArea'],
    }
tied_mismatch = [k for k in by if k in orc and by[k]['tied'] != orc[k]['tied']]
untie2 = [r['index'] for r in cycle if 'autoUntie' in r['events']]
untie1 = [k for k in range(1, len(oracle)) if orc[k - 1]['tied'] and not orc[k]['tied']]
events = [(r['index'], e) for r in cycle for e in r['events']]
last = cycle[-1]
summary['cycle'] = {
    'frames': len(cycle), 'status': last['stopReason'], 'splitsTotal': sum(r['splits'] for r in cycle),
    'maxCrossings': max(r['crossings'] for r in cycle), 'maxInverted': max(r['inverted'] for r in cycle),
    'standardMoles': n_std, 'limitMoles': header['limitMoles'], 'limitMoles1x': header['limitMoles1x'], 'initialMoles': header['initialMoles'],
    'events': events, 'untieFrame2x': untie2, 'untieFrame1x': untie1, 'tiedMismatchFrames': tied_mismatch,
    'compare1x': compare,
    'gasInputWorkTotalJ': sum(r['gasInputWorkJ'] for r in cycle),
    'massAccretionLossTotalJ': sum(r['massAccretionLossJ'] for r in cycle),
    'massOutflowKineticTotalJ': sum(r['massOutflowKineticJ'] for r in cycle),
    'residualFinalJ': last['residualJ'], 'residualMaxAbsJ': max(abs(r['residualJ']) for r in cycle), 'bookedScaleJ': last['bookedScaleJ'],
    'inertialMassRangeKg': [min(r['inertialMassKg'] for r in cycle), max(r['inertialMassKg'] for r in cycle)],
    'weightRatioRange': [min(r['weightRatio'] for r in cycle), max(r['weightRatio'] for r in cycle)],
    'branchesSeen': sorted(set(r['branch'] for r in cycle)),
    'limitBranchFrames': [r['index'] for r in cycle if r['branch'] == 'limit'][:3] + ['...'] if any(r['branch'] == 'limit' for r in cycle) else [],
    'cpuMeanSeconds': sum(r['cpuSeconds'] for r in cycle) / len(cycle),
    'maxFrameAreaChangeOverGoalChange': None,
}
# Per phase: residual change, largest single-frame area change against the largest single-frame goal change (no
# causeless jump: the area never moves more in a frame than twice the fastest prescribed goal change), booked rows.
def phase_rows(rows, lo, hi):
    prev = rows[lo - 1] if lo > 0 else None
    da = max(abs(rows[k]['netArea'] - rows[k - 1]['netArea']) for k in range(max(lo, 1), hi + 1))
    dg = max(abs(rows[k]['areaGoal'] - rows[k - 1]['areaGoal']) for k in range(max(lo, 1), hi + 1))
    return {
        'residualChangeJ': rows[hi]['residualJ'] - (prev['residualJ'] if prev else 0.0),
        'gasInputWorkJ': sum(rows[k]['gasInputWorkJ'] for k in range(lo, hi + 1)),
        'massAccretionLossJ': sum(rows[k]['massAccretionLossJ'] for k in range(lo, hi + 1)),
        'massOutflowKineticJ': sum(rows[k]['massOutflowKineticJ'] for k in range(lo, hi + 1)),
        'materialJ': sum(rows[k]['materialJ'] for k in range(lo, hi + 1)),
        'maxFrameAreaChange': da, 'maxFrameGoalChange': dg,
        'kineticMaxJ': max(rows[k]['kineticJ'] for k in range(lo, hi + 1)),
    }
summary['cycle']['phases'] = {name: phase_rows(cycle, lo, hi) for name, (lo, hi) in phases.items()}
summary['cycle']['maxFrameAreaChangeOverGoalChange'] = max(abs(cycle[k]['netArea'] - cycle[k - 1]['netArea']) for k in range(1, len(cycle))) \
    / max(abs(cycle[k]['areaGoal'] - cycle[k - 1]['areaGoal']) for k in range(1, len(cycle)))
summary['cycle']['residualLastFramesOfToEmptyJ'] = cycle[421]['residualJ'] - cycle[416]['residualJ']
path8 = os.path.join(here, 'results-cycle8.ndjson')
if os.path.exists(path8):
    h8, c8 = load(path8)
    summary['cycle8'] = {
        'frames': len(c8), 'status': c8[-1]['stopReason'], 'splitsTotal': sum(r['splits'] for r in c8),
        'maxCrossings': max(r['crossings'] for r in c8), 'maxInverted': max(r['inverted'] for r in c8),
        'residualFinalJ': c8[-1]['residualJ'], 'bookedScaleJ': c8[-1]['bookedScaleJ'],
        'residualLastFramesOfToEmptyJ': c8[421]['residualJ'] - c8[416]['residualJ'],
        'phases': {name: phase_rows(c8, lo, hi) for name, (lo, hi) in phases.items()},
        'events': [(r['index'], e) for r in c8 for e in r['events']],
        'molesMaxAbsDiffVsCycleOverNstd': max(abs(a['moles'] - b['moles']) for a, b in zip(c8, cycle)) / n_std,
    }

for mode in ['grab', 'move']:
    path = os.path.join(here, 'results-%s.ndjson' % mode)
    if not os.path.exists(path): continue
    h, rows = load(path)
    last = rows[-1]
    def at(t):
        return min(rows, key=lambda r: abs(r['time'] - t))
    summary[mode] = {
        'pieces': len(rows), 'status': last['stopReason'], 'splitsTotal': sum(r['splits'] for r in rows),
        'maxCrossings': max(r['crossings'] for r in rows), 'maxInverted': max(r['inverted'] for r in rows),
        'inertialMassRangeKg': [min(r['inertialMassKg'] for r in rows), max(r['inertialMassKg'] for r in rows)],
        'massAccretionLossTotalJ': sum(r['massAccretionLossJ'] for r in rows),
        'massOutflowKineticTotalJ': sum(r['massOutflowKineticJ'] for r in rows),
        'gasInputWorkTotalJ': sum(r['gasInputWorkJ'] for r in rows),
        'handWorkTotalJ': sum(r['handWorkJ'] for r in rows), 'handDissipationTotalJ': sum(r['handDissipationJ'] for r in rows),
        'residualFinalJ': last['residualJ'], 'bookedScaleJ': last['bookedScaleJ'],
        'followErrorMax': max(r['followError'] for r in rows if r['followError'] is not None),
        'followErrorAt': {str(t): at(t)['followError'] for t in [0.19, 0.45, 0.7, 0.89, 1.15, 1.4, 1.5]},
        'centroidVelocityXAt': {str(t): at(t)['centroidVelocity'][0] for t in [0.19, 0.21, 0.3, 0.45, 0.7, 0.89, 0.91, 1.15, 1.4, 1.5]},
        'momentumXAt': {str(t): at(t)['momentum'][0] for t in [0.19, 0.21, 0.3, 0.45, 0.7, 0.89, 0.91, 1.15, 1.4, 1.5]},
        'massAt': {str(t): at(t)['inertialMassKg'] for t in [0.19, 0.45, 0.7, 0.89, 1.15, 1.4]},
        'handForceXMax': max(abs(r['handSpring'][0] + r['handDamping'][0]) for r in rows if r['handSpring']),
        'handForceXAt': {str(t): at(t)['handSpring'][0] + at(t)['handDamping'][0] for t in [0.19, 0.3, 0.45, 0.7, 0.89, 1.0, 1.15, 1.4]},
        'accretionPieces': sum(1 for r in rows if r['massAccretionLossJ'] > 0), 'outflowPieces': sum(1 for r in rows if r['massOutflowKineticJ'] < 0),
        'cpuMeanSeconds': sum(r['cpuSeconds'] for r in rows) / len(rows),
    }
json.dump(summary, open(os.path.join(here, 'gas-dynamics-summary.json'), 'w'), indent=1, sort_keys=True)
print(json.dumps(summary, indent=1, sort_keys=True))
