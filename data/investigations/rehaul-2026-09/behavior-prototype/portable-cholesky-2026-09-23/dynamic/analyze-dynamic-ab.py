#!/usr/bin/env python3
"""Decision 273 dynamic A/B analysis. Reads the scratch runs of run-dynamic-ab.sh (arms accelerate, portable-1,
portable-2; cases two-ball-a/b, wall-push-0.3/1.0, tri-state-round/treble/donut) and writes dynamic-ab.json and
position-difference.png next to this script.

  * integrity: stop reasons, crossings and inverted triangles of every arm, from the runners' own per-frame fields.
  * bitwise: every record with the timing fields (cpuSeconds, elapsedSeconds, kernelElapsedSecondsSum) removed, dumped
    as canonical JSON; Python prints floats in shortest round-trip form, so equal text means equal bits.
  * position difference: per frame, the largest vertex distance between the accelerate and portable-1 positions.
  * key statistics: the runners' own analyzers (analyze-two-ball.py, analyze-wall-push.py run on copies of the arm's
    files in a temporary directory; analyze_dynamic.analyse imported read-only) on each arm, compared leaf by leaf.
  * per-frame CPU: clock() time of each stepped frame, median and 99th percentile.
  * archive check: the accelerate arm against the archived world-contact results (same Kernel and World code as
    cc8d354) with timing and the added positions removed, and the tri-state frames against the archived SSF runs.
"""
import importlib.util
import json
import math
import os
import shutil
import subprocess
import sys
import tempfile

import numpy as np

HERE = os.path.dirname(os.path.abspath(__file__))
PROTOTYPE = os.path.dirname(os.path.dirname(HERE))
RUNS = sys.argv[1]
ARMS = ['accelerate', 'portable-1', 'portable-2']
CASES = ['two-ball-a', 'two-ball-b', 'wall-push-0.3', 'wall-push-1.0', 'tri-state-round', 'tri-state-treble', 'tri-state-donut']
TIMING = {'cpuSeconds', 'elapsedSeconds', 'kernelElapsedSecondsSum'}
ALLOWED_STOPS = {'converged', 'completed', 'initial'}


def path(arm, case):
    return os.path.join(RUNS, arm, case + ('.jsonl' if case.startswith('tri-state') else '.ndjson'))


def load(arm, case):
    return [json.loads(line) for line in open(path(arm, case))]


def frames_of(records):
    return [r for r in records if r.get('record', r.get('kind')) not in ('header', 'summary', 'failure')]


def canonical(record, drop=TIMING):
    return json.dumps({k: v for k, v in record.items() if k not in drop}, sort_keys=True)


def positions(frame):
    return np.array(frame['positionsMeters'], float).reshape(-1, 2)


def integrity(case, frames):
    stops = sorted({f['stopReason'] for f in frames})
    substeps = sorted({s for f in frames for s in f.get('substepStopReasons', [])})
    if case.startswith('two-ball'):
        crossings = sum(sum(f['strictSelfCrossings']) + f['strictCrossBodyCrossings'] for f in frames)
        inverted = sum(sum(f['invertedTriangles']) for f in frames)
    elif case.startswith('wall-push'):
        crossings = sum(f['strictSelfCrossings'] + f['wallCrossings'] for f in frames)
        inverted = sum(f['invertedTriangles'] for f in frames)
    else:
        crossings = sum(f['strictCrossings'] for f in frames)
        inverted = sum(f['invertedTriangles'] for f in frames)
    bad = [f['frame'] for f in frames if f['stopReason'] not in ALLOWED_STOPS or f.get('failure')]
    return dict(frames=len(frames), stopReasons=stops, substepStopReasons=substeps, failedStopFrames=bad,
                crossingsTotal=int(crossings), invertedTrianglesTotal=int(inverted))


def flatten(value, prefix=''):
    if isinstance(value, dict):
        out = {}
        for k, v in value.items():
            out.update(flatten(v, f'{prefix}.{k}' if prefix else str(k)))
        return out
    if isinstance(value, list):
        out = {}
        for i, v in enumerate(value):
            out.update(flatten(v, f'{prefix}[{i}]'))
        return out
    return {prefix: value}


def compare_statistics(a, b):
    fa, fb = flatten(a), flatten(b)
    numeric, equal, worst = 0, 0, []
    differing_nonnumeric = []
    for key in sorted(set(fa) | set(fb)):
        x, y = fa.get(key), fb.get(key)
        if 'timing' in key or 'cpuSeconds' in key or key.startswith('sourceCommit') or key.endswith('sourceCommit'):
            continue
        if isinstance(x, bool) or isinstance(y, bool) or not isinstance(x, (int, float)) or not isinstance(y, (int, float)):
            if x != y:
                differing_nonnumeric.append([key, x, y])
            continue
        numeric += 1
        if x == y:
            equal += 1
            continue
        scale = max(abs(x), abs(y))
        worst.append([key, x, y, abs(x - y), abs(x - y) / scale if scale > 0 else 0.0])
    worst.sort(key=lambda w: -w[4])
    return dict(numericLeaves=numeric, bitwiseEqualLeaves=equal, differingNonNumeric=differing_nonnumeric,
                largestRelativeDifferences=worst[:8])


def run_script_analyzer(script, files, summary_name):
    """Runs an existing analyzer, which reads fixed file names next to itself, on copies in a temporary directory."""
    with tempfile.TemporaryDirectory() as tmp:
        shutil.copy(script, tmp)
        for source, name in files:
            shutil.copy(source, os.path.join(tmp, name))
        subprocess.run([sys.executable, os.path.join(tmp, os.path.basename(script))], check=True, capture_output=True)
        return json.load(open(os.path.join(tmp, summary_name)))


def key_statistics(arm):
    two = run_script_analyzer(os.path.join(PROTOTYPE, 'world-contact-2026-09-23/two-ball/analyze-two-ball.py'),
                              [(path(arm, f'two-ball-{v}'), f'results-{v}.ndjson') for v in 'ab'], 'two-ball-summary.json')
    wall = run_script_analyzer(os.path.join(PROTOTYPE, 'world-contact-2026-09-23/wall-push/analyze-wall-push.py'),
                               [(path(arm, f'wall-push-{v}'), f'results-{v}.ndjson') for v in ('0.3', '1.0')], 'wall-push-summary.json')
    spec = importlib.util.spec_from_file_location('analyze_dynamic', os.path.join(
        PROTOTYPE, 'candidate-tri-state-reference-ssf-2026-09-23/dynamic/analyze_dynamic.py'))
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    stats = {f'two-ball-{v}': two[v] for v in 'ab'}
    stats.update({f'wall-push-{v}': wall[v] for v in ('0.3', '1.0')})
    for shape in ('round', 'treble', 'donut'):
        stats[f'tri-state-{shape}'] = module.analyse(path(arm, f'tri-state-{shape}'))
    return stats


SELECTED = {
    'two-ball': ['firstContactFrame', 'lastContactFrame', 'separationFrame', 'restitutionCentroidVelocity', 'peakCrossRows',
                 'minimumCrossGapDuringContactMeters', 'centroidVelocityEnd[0][0]', 'kineticEnergyEndJ',
                 'peakRigidRemovedDeformationMeters[0]', 'maxAbsAngularMomentumDrift', 'budgetExhaustedSubsteps'],
    'wall-push': ['firstContactFrame', 'lastContactFrame', 'contactFrames', 'peakCentroidVelocityX', 'centroidVelocityXAtWallStop',
                  'centroidVelocityXFinal', 'longestEpisodeCentroidVelocityXRangeAfter5Frames[0]',
                  'longestEpisodeCentroidVelocityXRangeAfter5Frames[1]', 'contactSideVelocityMaxRelativeDeviationExcludingEpisodeFirstFrames',
                  'minimumExternalGapDuringContactMeters', 'peakRigidRemovedDisplacementMeters[0]', 'finalEnergyResidualOverExternalWork',
                  'spinAngularVelocityFinal', 'gapFinalMeters'],
    'tri-state': ['hole.dynRatio_f180_over_f90', 'hole.dynRatio_f180_over_normal', 'neck.root.Q_dyn_f90', 'neck.root.Q_dyn_f180',
                  'neck.upperNeck.Q_dyn_f90', 'neck.upperNeck.Q_dyn_f180', 'neck.knot.Q_dyn_f180', 'neck.lip.Q_dyn_f180',
                  'neck268Domain.rootToShoulder.f180', 'pressure.f180', 'netArea.180', 'bodySimilarity.180.rms_mm',
                  'returnRMS_f0_f270_mm', 'alternation.f270', 'integrity.minNonAdjacentGap_mm'],
}


def selected(case, stats):
    flat = flatten(stats)
    family = case.rsplit('-', 1)[0] if not case.startswith('tri-state') else 'tri-state'
    return {k: flat[k] for k in SELECTED[family] if k in flat}


def main():
    data = {arm: {case: load(arm, case) for case in CASES} for arm in ARMS}
    stats = {arm: key_statistics(arm) for arm in ARMS}
    result = dict(
        note='All timings ran concurrently with the other track (world contact stage 2) unless run.log says the machine was idle.',
        arms=dict(accelerate='BALLOON_SPARSE_BACKEND=accelerate VECLIB_MAXIMUM_THREADS=1',
                  **{a: 'BALLOON_SPARSE_BACKEND=portable, VECLIB_MAXIMUM_THREADS unset' for a in ARMS[1:]}),
        cases={})
    for case in CASES:
        frames = {arm: frames_of(data[arm][case]) for arm in ARMS}
        entry = dict(integrity={arm: integrity(case, frames[arm]) for arm in ARMS})
        # bitwise identity of the two portable runs, and whether accelerate equals portable at all
        lines = {arm: [canonical(r) for r in data[arm][case]] for arm in ARMS}
        entry['portableRunsBitwise'] = dict(records=len(lines['portable-1']),
                                            differing=sum(x != y for x, y in zip(lines['portable-1'], lines['portable-2']))
                                            + abs(len(lines['portable-1']) - len(lines['portable-2'])))
        entry['accelerateVsPortableDifferingRecords'] = sum(x != y for x, y in zip(lines['accelerate'], lines['portable-1']))
        # discrete decisions: frame stop reason, substep stop reasons, outer iteration counts (where the runner records them)
        decisions = []
        for a, p in zip(frames['accelerate'], frames['portable-1']):
            for key in ('stopReason', 'substepStopReasons', 'outerIterations'):
                if key in a and a[key] != p[key]:
                    decisions.append([a['frame'], key, a[key], p[key]])
        entry['discreteDecisionDifferences'] = decisions
        # per-frame position difference
        pa = {f['frame']: positions(f) for f in frames['accelerate']}
        pp = {f['frame']: positions(f) for f in frames['portable-1']}
        common = sorted(set(pa) & set(pp))
        series = [float(np.linalg.norm(pa[k] - pp[k], axis=1).max()) for k in common]
        first_nonzero = next((k for k, d in zip(common, series) if d > 0), None)
        extent = float(np.ptp(pa[common[0]], axis=0).max())
        entry['positionDifference'] = dict(
            framesCompared=len(common), firstNonzeroFrame=first_nonzero, bodyExtentMeters=extent,
            maxMeters=max(series), maxFrame=common[int(np.argmax(series))], finalMeters=series[-1],
            atFrames={str(k): series[common.index(k)] for k in (1, 3, 5, 10, 20, 50, 100, 150, 200, 240, 270) if k in common},
            perFrameMeters=series, frames=common)
        # key statistics
        entry['keyStatistics'] = {arm: selected(case, stats[arm][case]) for arm in ARMS}
        entry['keyStatisticsComparison'] = compare_statistics(stats['accelerate'][case], stats['portable-1'][case])
        portable_runs = compare_statistics(stats['portable-1'][case], stats['portable-2'][case])
        entry['keyStatisticsPortableRunsEqual'] = (portable_runs['numericLeaves'] == portable_runs['bitwiseEqualLeaves']
                                                   and not portable_runs['differingNonNumeric'])
        # per-frame CPU of stepped frames
        cpu = {}
        for arm in ARMS:
            c = np.array([f['cpuSeconds'] for f in frames[arm] if not (case.startswith('tri-state') and f['frame'] == 0)])
            cpu[arm] = dict(frames=int(len(c)), medianSeconds=float(np.median(c)), p99Seconds=float(np.percentile(c, 99)),
                            maxSeconds=float(c.max()), totalSeconds=float(c.sum()))
        for arm in ARMS[1:]:
            cpu[f'{arm}/accelerate'] = dict(median=cpu[arm]['medianSeconds'] / cpu['accelerate']['medianSeconds'],
                                            p99=cpu[arm]['p99Seconds'] / cpu['accelerate']['p99Seconds'],
                                            total=cpu[arm]['totalSeconds'] / cpu['accelerate']['totalSeconds'])
        entry['frameCPU'] = cpu
        result['cases'][case] = entry
    # archive check of the accelerate arm
    archive = {}
    drop = TIMING | {'positionsMeters', 'sourceCommit'}
    for case, archived in (('two-ball-a', 'two-ball/results-a.ndjson'), ('two-ball-b', 'two-ball/results-b.ndjson'),
                           ('wall-push-0.3', 'wall-push/results-0.3.ndjson'), ('wall-push-1.0', 'wall-push/results-1.0.ndjson')):
        old = [canonical(json.loads(l), drop) for l in open(os.path.join(PROTOTYPE, 'world-contact-2026-09-23', archived))]
        new = [canonical(r, drop) for r in data['accelerate'][case]]
        archive[case] = dict(archived=f'world-contact-2026-09-23/{archived}', records=len(new),
                             differing=sum(x != y for x, y in zip(old, new)) + abs(len(old) - len(new)))
    for shape in ('round', 'treble', 'donut'):
        archived = f'candidate-tri-state-reference-ssf-2026-09-23/dynamic/runs/legacy-{shape}-full.jsonl'
        old = [json.loads(l) for l in open(os.path.join(PROTOTYPE, archived))]
        oldf = {r['frame']: r for r in old if r['record'] == 'frame'}
        newf = {r['frame']: r for r in data['accelerate'][f'tri-state-{shape}'] if r['record'] == 'frame'}
        differing = sum(canonical(oldf[k], drop) != canonical(newf[k], drop) for k in oldf if k in newf)
        saved = [k for k in oldf if oldf[k].get('positionsMeters')]
        pos = max(float(np.abs(positions(oldf[k]) - positions(newf[k])).max()) for k in saved)
        archive[f'tri-state-{shape}'] = dict(archived=archived, kernelCommitArchived=old[0]['kernelSourceCommit'],
                                             framesCompared=len(oldf), differingFrames=differing,
                                             maxPositionDifferenceAtSavedFramesMeters=pos)
    result['accelerateAgainstArchive'] = archive
    out = os.path.join(HERE, 'dynamic-ab.json')
    json.dump(result, open(out, 'w'), indent=1, sort_keys=True)
    open(out, 'a').write('\n')
    for case, e in result['cases'].items():
        i = {a: (e['integrity'][a]['failedStopFrames'], e['integrity'][a]['crossingsTotal'], e['integrity'][a]['invertedTrianglesTotal']) for a in ARMS}
        p = e['positionDifference']
        c = e['frameCPU']
        print(f"{case:17s} integrity(failedStops,cross,inv)={i} portableBitwise={e['portableRunsBitwise']} "
              f"posDiff first={p['firstNonzeroFrame']} max={p['maxMeters']:.2e}@{p['maxFrame']} final={p['finalMeters']:.2e} "
              f"stats equal {e['keyStatisticsComparison']['bitwiseEqualLeaves']}/{e['keyStatisticsComparison']['numericLeaves']} "
              f"cpu median {c['accelerate']['medianSeconds']*1e3:.2f}/{c['portable-1']['medianSeconds']*1e3:.2f}ms "
              f"p99 {c['accelerate']['p99Seconds']*1e3:.2f}/{c['portable-1']['p99Seconds']*1e3:.2f}ms")
    print(json.dumps(archive, indent=1))
    plot(result)


def plot(result):
    import matplotlib
    matplotlib.use('Agg')
    import matplotlib.pyplot as plt
    surface, ink, muted, grid = '#fcfcfb', '#0b0b0b', '#52514e', '#e4e3df'
    colors = ['#2a78d6', '#eb6834', '#1baf7a']
    groups = [('D2 two round balls (0.5 m/s each)', ['two-ball-a', 'two-ball-b'], ['a: no drag', 'b: drag']),
              ('D1 straight wall push', ['wall-push-0.3', 'wall-push-1.0'], ['0.3 m/s', '1.0 m/s']),
              ('SSF tri-state cycle, 270 frames', ['tri-state-round', 'tri-state-treble', 'tri-state-donut'], ['round', 'treble', 'donut'])]
    floor = 1e-18
    fig, axes = plt.subplots(1, 3, figsize=(13, 4.2), facecolor=surface)
    for ax, (title, cases, labels) in zip(axes, groups):
        ax.set_facecolor(surface)
        for color, case, label in zip(colors, cases, labels):
            p = result['cases'][case]['positionDifference']
            ax.plot(p['frames'], [max(d, floor) for d in p['perFrameMeters']], color=color, lw=2, label=label)
        ax.set_yscale('log')
        ax.set_ylim(floor * 0.5, 1e-2)
        ax.set_title(title, color=ink, fontsize=11, loc='left')
        ax.set_xlabel('frame (1/120 s)', color=muted)
        ax.grid(True, color=grid, lw=0.8)
        ax.tick_params(colors=muted)
        for spine in ax.spines.values():
            spine.set_color(grid)
        ax.legend(frameon=False, labelcolor=ink, fontsize=9)
    axes[0].set_ylabel('max vertex distance, accelerate vs portable (m)', color=muted)
    fig.suptitle('Portable vs Accelerate (single thread): per-frame position difference; exact zeros drawn at 1e-18',
                 color=ink, fontsize=12, x=0.01, ha='left')
    fig.tight_layout()
    fig.savefig(os.path.join(HERE, 'position-difference.png'), dpi=130, facecolor=surface)


if __name__ == '__main__':
    main()
