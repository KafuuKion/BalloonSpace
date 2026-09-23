#!/usr/bin/env python3
"""Pools the samples of run-bench.sh and writes bench.json and bench.png next to this script.

Per scenario, phase and arm: median and 90th percentile of every sample of every captured system of that scenario
(all rounds pooled), the per-system medians, and the CPU/wall ratio (process CPU over the sampled wall time; above 1
means Accelerate used more than one thread). Ratios are every other arm over Accelerate single-threaded, and the
portable S2 code over the portable S1 code (arm portable-s1) of the same run. The per-frame CPU
median and 99th percentile of the dynamic runs are copied from ../dynamic/dynamic-ab.json.
"""
import glob
import json
import os
import sys

import numpy as np

HERE = os.path.dirname(os.path.abspath(__file__))
SAMPLES = sys.argv[1]
ARMS = ['accelerate-1', 'accelerate-default', 'portable', 'portable-s1']
PHASES = ['symbolic', 'numeric', 'denseSolve', 'lowRankSolve', 'kernelSolve', 'patternBuild']
SCENARIOS = ['round-drop', 'treble-drop', 'notes-drop', 'donut-drop', 'two-round']


def main():
    records = [json.loads(l) for p in sorted(glob.glob(os.path.join(SAMPLES, '*.ndjson'))) for l in open(p)]
    out = dict(note='Wall-clock samples of single calls, concurrent with the other track (world contact stage 2) unless '
                    'run.log shows an idle machine. Ratios are over accelerate-1, and portable (S2 code) over '
                    'portable-s1 (S1 code, cb50d96) of the same run.', scenarios={})
    for scenario in SCENARIOS:
        rs = [r for r in records if r['scenario'] == scenario]
        first = next(r for r in rs if r['label'] == 'portable')
        entry = dict(n=first['n'], nnzA=first['nnzA'], systems=len({r['frame'] for r in rs}),
                     lowRankRowsRange=[min(r['lowRankRows'] for r in rs), max(r['lowRankRows'] for r in rs)], phases={})
        for phase in PHASES:
            ph = {}
            for arm in ARMS:
                arm_records = [r for r in rs if r['label'] == arm and phase in r['samplesMicroseconds']]
                pooled = np.concatenate([r['samplesMicroseconds'][phase] for r in arm_records])
                ph[arm] = dict(samples=int(len(pooled)), medianMicroseconds=float(np.median(pooled)),
                               p90Microseconds=float(np.percentile(pooled, 90)),
                               perSystemMedianMicroseconds={str(f): float(np.median(np.concatenate(
                                   [r['samplesMicroseconds'][phase] for r in arm_records if r['frame'] == f])))
                                   for f in sorted({r['frame'] for r in arm_records})},
                               cpuOverWallMedian=float(np.median([r['cpuOverWall'][phase] for r in arm_records])))
            for arm in ARMS[1:]:
                ph[f'{arm}/accelerate-1'] = dict(median=ph[arm]['medianMicroseconds'] / ph['accelerate-1']['medianMicroseconds'],
                                                 p90=ph[arm]['p90Microseconds'] / ph['accelerate-1']['p90Microseconds'])
            ph['portable/portable-s1'] = dict(median=ph['portable']['medianMicroseconds'] / ph['portable-s1']['medianMicroseconds'],
                                              p90=ph['portable']['p90Microseconds'] / ph['portable-s1']['p90Microseconds'])
            entry['phases'][phase] = ph
        out['scenarios'][scenario] = entry
    dynamic_path = os.path.join(HERE, '..', 'dynamic', 'dynamic-ab.json')
    if os.path.exists(dynamic_path):
        dynamic = json.load(open(dynamic_path))
        out['dynamicFrameCPU'] = {case: e['frameCPU'] for case, e in dynamic['cases'].items()}
    json.dump(out, open(os.path.join(HERE, 'bench.json'), 'w'), indent=1, sort_keys=True)
    open(os.path.join(HERE, 'bench.json'), 'a').write('\n')
    for scenario, e in out['scenarios'].items():
        cells = []
        for phase in PHASES:
            p = e['phases'][phase]
            cells.append(f"{phase} " + '/'.join(f"{p[a]['medianMicroseconds']:.1f}" for a in ARMS)
                         + f" (P/A1 x{p['portable/accelerate-1']['median']:.2f}, p90 x{p['portable/accelerate-1']['p90']:.2f}, "
                         f"S1/A1 x{p['portable-s1/accelerate-1']['median']:.2f}, S2/S1 x{p['portable/portable-s1']['median']:.2f}, "
                         f"cpu/wall default {p['accelerate-default']['cpuOverWallMedian']:.2f})")
        print(scenario, f"n={e['n']}", '; '.join(cells))
    plot(out)


def plot(out):
    import matplotlib
    matplotlib.use('Agg')
    import matplotlib.pyplot as plt
    surface, ink, muted, grid = '#fcfcfb', '#0b0b0b', '#52514e', '#e4e3df'
    colors = {'accelerate-1': '#2a78d6', 'accelerate-default': '#eb6834', 'portable': '#1baf7a', 'portable-s1': '#8f8b84'}
    titles = dict(symbolic='symbolic analysis', numeric='numeric factorization', denseSolve='one dense right-hand side',
                  lowRankSolve='per low-rank right-hand side', kernelSolve='whole Kernel global solve',
                  patternBuild='Kernel pattern build + symbolic')
    fig, axes = plt.subplots(2, 4, figsize=(16, 7.6), facecolor=surface)
    flat = axes.ravel()
    x = np.arange(len(SCENARIOS))
    width = 0.2
    for ax, phase in zip(flat, PHASES):
        ax.set_facecolor(surface)
        for i, arm in enumerate(ARMS):
            med = [out['scenarios'][s]['phases'][phase][arm]['medianMicroseconds'] for s in SCENARIOS]
            p90 = [out['scenarios'][s]['phases'][phase][arm]['p90Microseconds'] for s in SCENARIOS]
            pos = x + (i - 1.5) * width
            ax.bar(pos, med, width * 0.9, color=colors[arm], label={'portable': 'portable S2', 'portable-s1': 'portable S1 (cb50d96)'}.get(arm, arm))
            ax.errorbar(pos, med, yerr=[np.zeros(len(med)), np.array(p90) - np.array(med)], fmt='none', ecolor=muted, lw=1, capsize=2)
        ax.set_title(titles[phase] + ' (us)', color=ink, fontsize=10, loc='left')
        ax.set_xticks(x, [s.replace('-drop', '') for s in SCENARIOS], color=muted, fontsize=8)
        ax.grid(True, axis='y', color=grid, lw=0.8)
        ax.set_axisbelow(True)
        ax.tick_params(colors=muted)
        for spine in ax.spines.values():
            spine.set_color(grid)
    flat[0].legend(frameon=False, labelcolor=ink, fontsize=8)
    # dynamic per-frame CPU, accelerate-1 vs portable-1
    if 'dynamicFrameCPU' in out:
        for ax, stat, title in ((flat[6], 'medianSeconds', 'dynamic runs: per-frame CPU median (ms)'),
                                (flat[7], 'p99Seconds', 'dynamic runs: per-frame CPU p99 (ms)')):
            ax.set_facecolor(surface)
            cases = list(out['dynamicFrameCPU'])
            xx = np.arange(len(cases))
            for i, (arm, label) in enumerate((('accelerate', 'accelerate-1'), ('portable-1', 'portable'))):
                ax.bar(xx + (i - 0.5) * 0.36, [out['dynamicFrameCPU'][c][arm][stat] * 1e3 for c in cases], 0.33,
                       color=colors[label], label=label)
            ax.set_title(title, color=ink, fontsize=10, loc='left')
            ax.set_xticks(xx, [c.replace('tri-state-', 'ssf-').replace('wall-push-', 'wall ').replace('two-ball-', 'D2 ') for c in cases],
                          rotation=35, ha='right', color=muted, fontsize=8)
            ax.grid(True, axis='y', color=grid, lw=0.8)
            ax.set_axisbelow(True)
            ax.tick_params(colors=muted)
            for spine in ax.spines.values():
                spine.set_color(grid)
        flat[6].legend(frameon=False, labelcolor=ink, fontsize=8)
    fig.suptitle('Sparse Cholesky phase timing on real systems: bar = median, whisker = p90 (concurrent with another track)',
                 color=ink, fontsize=12, x=0.01, ha='left')
    fig.tight_layout()
    fig.savefig(os.path.join(HERE, 'bench.png'), dpi=120, facecolor=surface)


if __name__ == '__main__':
    main()
