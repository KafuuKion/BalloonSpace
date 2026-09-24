#!/usr/bin/env python3
"""P3-D1 gas dynamics summary: results-cycle.ndjson against ../oracle/cycle-1x.ndjson (same protocol, record k = state
after frame k), the ledger residual of the cycle with 2, 8 and 32 substeps, and the grab, move and coast runs. Writes
gas-dynamics-summary.json next to the results."""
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
# Moles monotone inside each ramp (up for toStandard and toMax, down for toEmpty).
def monotone(rows, lo, hi, sign):
    return all(sign * (rows[k]['moles'] - rows[k - 1]['moles']) >= 0 for k in range(max(lo, 1), hi + 1))
summary['cycle']['molesMonotoneInRamps'] = {'toStandard': monotone(cycle, 0, 59, 1), 'toMax': monotone(cycle, 180, 239, 1), 'toEmpty': monotone(cycle, 360, 419, -1)}
# Frames whose residual change exceeds 1% of the booked rows of the whole cycle (where the residual concentrates).
summary['cycle']['residualFramesOver1PercentOfScale'] = [(r['index'], r['residualJ'] - (cycle[r['index'] - 1]['residualJ'] if r['index'] > 0 else 0.0))
    for r in cycle if abs(r['residualJ'] - (cycle[r['index'] - 1]['residualJ'] if r['index'] > 0 else 0.0)) > 0.01 * cycle[-1]['bookedScaleJ']]
for name, count in [('cycle8', 8), ('cycle32', 32)]:
    path8 = os.path.join(here, 'results-%s.ndjson' % name)
    if not os.path.exists(path8): continue
    h8, c8 = load(path8)
    summary[name] = {
        'frames': len(c8), 'status': c8[-1]['stopReason'], 'splitsTotal': sum(r['splits'] for r in c8),
        'maxCrossings': max(r['crossings'] for r in c8), 'maxInverted': max(r['inverted'] for r in c8),
        'residualFinalJ': c8[-1]['residualJ'], 'bookedScaleJ': c8[-1]['bookedScaleJ'],
        'residualLastFramesOfToEmptyJ': c8[421]['residualJ'] - c8[416]['residualJ'],
        'phases': {name: phase_rows(c8, lo, hi) for name, (lo, hi) in phases.items()},
        'events': [(r['index'], e) for r in c8 for e in r['events']],
        'molesMaxAbsDiffVsCycleOverNstd': max(abs(a['moles'] - b['moles']) for a, b in zip(c8, cycle)) / n_std,
        'molesAtEndOverNstd': c8[-1]['moles'] / n_std, 'pressureDeltaAtEndPa': c8[-1]['pressureDeltaPa'], 'branchAtEnd': c8[-1]['branch'],
    }
# Residual per phase against the substeps (implicit Euler numerical dissipation and the end-point input rule, O(h)).
conv = {}
for name, (lo, hi) in phases.items():
    row = {'2': summary['cycle']['phases'][name]['residualChangeJ']}
    for k in ['cycle8', 'cycle32']:
        if k in summary: row[k[5:]] = summary[k]['phases'][name]['residualChangeJ']
    conv[name] = row
summary['residualConvergence'] = conv

pathc = os.path.join(here, 'results-coast.ndjson')
if os.path.exists(pathc):
    hc, rows = load(pathc)
    m0 = hc['initialInertialMassKg']
    p0 = 0.3 * m0
    # Growing: up to the last piece with an accretion loss; shrinking: every later piece (recovery, then toStandard).
    peak = max(r['index'] for r in rows if r['massAccretionLossJ'] > 0)
    grow = [r for r in rows if 24 <= r['index'] <= peak]
    shrink = [r for r in rows if r['index'] > peak]
    summary['coast'] = {
        'pieces': len(rows), 'status': rows[-1]['stopReason'], 'splitsTotal': sum(r['splits'] for r in rows),
        'maxCrossings': max(r['crossings'] for r in rows), 'maxInverted': max(r['inverted'] for r in rows),
        'initialMomentumX': p0, 'massRangeKg': [min(r['inertialMassKg'] for r in rows), max(r['inertialMassKg'] for r in rows)],
        'lastAccretionPiece': peak, 'firstOutflowPiece': min(r['index'] for r in rows if r['massOutflowKineticJ'] < 0),
        'momentumRelDevMaxWhileGrowing': max(abs(r['momentum'][0] - p0) / p0 for r in rows if r['index'] <= peak),
        'centroidVxAtStart': rows[0]['centroidVelocity'][0], 'centroidVxAtPeakMass': rows[peak]['centroidVelocity'][0],
        'massAtPeakKg': rows[peak]['inertialMassKg'], 'p0OverPeakMass': p0 / rows[peak]['inertialMassKg'],
        'centroidVxRelDevMaxWhileShrinking': max(abs(r['centroidVelocity'][0] - rows[peak]['centroidVelocity'][0]) / rows[peak]['centroidVelocity'][0] for r in shrink),
        'momentumXOverMassRelDevMaxWhileShrinking': max(abs(r['momentum'][0] / r['inertialMassKg'] - rows[peak]['centroidVelocity'][0]) / rows[peak]['centroidVelocity'][0] for r in shrink),
        'centroidVxEnd': rows[-1]['centroidVelocity'][0], 'momentumXEnd': rows[-1]['momentum'][0],
        'massAccretionLossTotalJ': sum(r['massAccretionLossJ'] for r in rows), 'massOutflowKineticTotalJ': sum(r['massOutflowKineticJ'] for r in rows),
        'gasInputWorkTotalJ': sum(r['gasInputWorkJ'] for r in rows),
        'residualFinalJ': rows[-1]['residualJ'], 'bookedScaleJ': rows[-1]['bookedScaleJ'],
        'kineticStartJ': 0.5 * m0 * 0.3 ** 2, 'kineticEndJ': rows[-1]['kineticJ'],
        'accretionPieces': sum(1 for r in rows if r['massAccretionLossJ'] > 0), 'outflowPieces': sum(1 for r in rows if r['massOutflowKineticJ'] < 0),
    }
    # 1.x oracle recovery-1x.ndjson: record k is the 1.x state after frame k (two 1/240 s substeps), the 2.x piece 2k+1.
    rec = [json.loads(l) for l in open(os.path.join(here, '..', 'oracle', 'recovery-1x.ndjson')) if l.strip()]
    pairs = [(r, rows[2 * r['frame'] + 1]) for r in rec if 2 * r['frame'] + 1 < len(rows)]
    summary['coast']['compare1xRecovery'] = {
        'frames': len(pairs),
        'molesAbsMaxOverNstd': max(abs(a['moles'] - b['moles']) for a, b in pairs) / n_std,
        'fillRatioAbsMax': max(abs(a['fillRatio'] - b['standardRatio']) for a, b in pairs),
        'deltaPAbsMaxPa': max(abs(a['pressureDeltaPa'] - b['pressureDeltaPa']) for a, b in pairs),
        'moles1xEnd': pairs[-1][0]['moles'], 'moles2xEnd': pairs[-1][1]['moles'],
        'fillRatio1xEnd': pairs[-1][0]['fillRatio'], 'fillRatio2xEnd': pairs[-1][1]['standardRatio'],
        'deltaP1xEndPa': pairs[-1][0]['pressureDeltaPa'], 'deltaP2xEndPa': pairs[-1][1]['pressureDeltaPa'],
        'tiedMismatch': sum(1 for a, b in pairs if a['tied'] != b['tied']),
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
