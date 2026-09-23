#!/usr/bin/env python3
"""Optimization arms against the unchanged sources (perf profile 2026-09-24).

Usage: compare-opt.py [--rounds r1,r2a,r3,r4] [--backend portable] [--reference base-portable] [--out opt-summary.json]

For every arm results/<arm>-<backend>-<round>/ and run: median, p99 and total thread CPU per frame and the ratio of the
median to base-<backend>-<round> of the same round (the arms of a round ran back to back: r1 base and the first seven
arms, r2a base and the material arms, r3 and r4 base and five arms each at a lower load); the total retired-instruction and cycle ratios to that base; the frames that ran
on a performance core (cycles per thread-CPU second >= P_CORE_GHZ), their median time and the median per-frame time
ratio over frames where arm and base both ran on a performance core; the same with all rounds pooled (per frame the median
over the rounds in which it ran on a performance core); and bit identity against the reference arm
(default results/base-portable, the first base run): recordHash (frame record without timing fields) and stateHash (bit
patterns of all positions and velocities) of every frame.
"""
import argparse
import json
import os
import statistics

HERE = os.path.dirname(os.path.abspath(__file__))
RUNS = ["cost-1", "cost-2", "cost-3", "cost-5", "drop-round-normal", "drop-treble-normal", "rebound-0.04-2"]
ARMS = ["base", "opt-pattern", "opt-reuse", "opt-ccd", "opt-material", "opt-diagoff", "opt-pattern+reuse+ccd",
        "opt-pattern+reuse+ccd+diagoff", "opt-pattern+reuse+ccd+material", "opt-pattern+reuse+ccd+material+diagoff"]


def frames(directory, run):
    path = os.path.join(HERE, "results", directory, f"profile-{run}.ndjson")
    if not os.path.exists(path):
        return None
    with open(path) as handle:
        return [r for r in (json.loads(line) for line in handle) if r["kind"] == "frame"]


P_CORE_GHZ = 3.6


def paired_ratio(f, base):
    """Median over frames where the arm and the base both ran at >= P_CORE_GHZ of the per-frame thread-CPU ratio."""
    if not base or len(base) != len(f):
        return None
    ratios = [x["threadCPUSeconds"] / y["threadCPUSeconds"] for x, y in zip(f, base)
              if x["cycles"] / x["threadCPUSeconds"] >= P_CORE_GHZ * 1e9 and y["cycles"] / y["threadCPUSeconds"] >= P_CORE_GHZ * 1e9]
    return {"frames": len(ratios), "median": statistics.median(ratios) if len(ratios) >= 20 else None}


def percentile(values, q):
    ordered = sorted(values)
    k = (len(ordered) - 1) * q
    lower = int(k)
    upper = min(lower + 1, len(ordered) - 1)
    return ordered[lower] + (ordered[upper] - ordered[lower]) * (k - lower)


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--rounds", default="r1,r2a,r3,r4")
    parser.add_argument("--backend", default="portable")
    parser.add_argument("--reference", default="base-portable")
    parser.add_argument("--out", default=os.path.join(HERE, "opt-summary.json"))
    args = parser.parse_args()
    rounds = args.rounds.split(",")
    out = {"reference": args.reference, "rounds": rounds, "runs": {}}
    for run in RUNS:
        reference = frames(args.reference, run)
        entry = {}
        for arm in ARMS:
            arm_entry = {"rounds": {}}
            for r in rounds:
                f = frames(f"{arm}-{args.backend}-{r}", run)
                base = frames(f"base-{args.backend}-{r}", run)
                if f is None or base is None:
                    continue
                t = [x["threadCPUSeconds"] for x in f]
                bt = [x["threadCPUSeconds"] for x in base] if base else None
                ins = sum(x["instructions"] for x in f)
                bins = sum(x["instructions"] for x in base) if base else None
                cyc = sum(x["cycles"] for x in f)
                bcyc = sum(x["cycles"] for x in base) if base else None
                arm_entry["rounds"][r] = {
                    "frames": len(f),
                    "medianMs": statistics.median(t) * 1e3, "p99Ms": percentile(t, 0.99) * 1e3, "totalS": sum(t),
                    "medianRatioToBase": statistics.median(t) / statistics.median(bt) if bt else None,
                    "totalRatioToBase": sum(t) / sum(bt) if bt else None,
                    "instructionsPerFrameMillions": ins / len(f) * 1e-6,
                    "instructionRatioToBase": ins / bins if bins else None,
                    "cycleRatioToBase": cyc / bcyc if bcyc else None,
                    "gigacyclesPerCPUSecond": cyc / sum(t) * 1e-9,
                    # Frames whose cycles per thread-CPU second show a performance core near full clock.
                    "performanceCoreFrames": len(pf := [x for x in f if x["cycles"] / x["threadCPUSeconds"] >= P_CORE_GHZ * 1e9]),
                    "performanceCoreMedianMs": statistics.median(x["threadCPUSeconds"] for x in pf) * 1e3 if len(pf) >= 20 else None,
                    "pairedPerformanceCoreRatio": paired_ratio(f, base),
                    "medianCyclesPerFrameMillions": statistics.median(x["cycles"] for x in f) * 1e-6,
                    "recordIdentical": reference is not None and [x["recordHash"] for x in f] == [x["recordHash"] for x in reference],
                    "stateIdentical": reference is not None and [x["stateHash"] for x in f] == [x["stateHash"] for x in reference],
                }
            # All rounds pooled: per frame, the median thread CPU over the rounds in which that frame ran on a performance
            # core; the frame pairs with the base pooled the same way (every round is the same trajectory).
            def pooled(name):
                per_frame = {}
                for r in rounds:
                    g = frames(f"{name}-{args.backend}-{r}", run)
                    if g is None:
                        continue
                    for k, x in enumerate(g):
                        if x["cycles"] / x["threadCPUSeconds"] >= P_CORE_GHZ * 1e9:
                            per_frame.setdefault(k, []).append(x["threadCPUSeconds"])
                return {k: statistics.median(v) for k, v in per_frame.items()}
            mine, theirs = pooled(arm), pooled("base")
            common = sorted(set(mine) & set(theirs))
            arm_entry["pooled"] = {
                "performanceCoreFrames": len(mine),
                "performanceCoreMedianMs": statistics.median(mine.values()) * 1e3 if len(mine) >= 20 else None,
                "performanceCoreP99Ms": percentile(list(mine.values()), 0.99) * 1e3 if len(mine) >= 20 else None,
                "pairedFrames": len(common),
                "pairedRatio": statistics.median(mine[k] / theirs[k] for k in common) if len(common) >= 20 else None,
            }
            entry[arm] = arm_entry
        out["runs"][run] = entry
    with open(args.out, "w") as handle:
        json.dump(out, handle, indent=1)
    for run, entry in out["runs"].items():
        print(f"== {run}")
        for arm, a in entry.items():
            cells = []
            for r, v in a["rounds"].items():
                pc = v["performanceCoreMedianMs"]
                pr = v["pairedPerformanceCoreRatio"]
                pc_text = "-" if pc is None else f"{pc:.2f}"
                pair_text = "-" if not pr or pr["median"] is None else f"x{pr['median']:.2f}"
                cells.append(f"{r}: {v['medianMs']:7.2f} ms (x{v['medianRatioToBase']:.2f}, instr x{v['instructionRatioToBase']:.3f}, {v['gigacyclesPerCPUSecond']:.2f}GHz, P {v['performanceCoreFrames']} fr {pc_text} ms pair {pair_text}) rec={'Y' if v['recordIdentical'] else 'n'} state={'Y' if v['stateIdentical'] else 'n'}")
            pl = a["pooled"]
            cells.append(f"pooled P {pl['performanceCoreFrames']} fr {'-' if pl['performanceCoreMedianMs'] is None else round(pl['performanceCoreMedianMs'], 2)} ms paired {pl['pairedFrames']} x{'-' if pl['pairedRatio'] is None else round(pl['pairedRatio'], 3)}")
            print(f"  {arm:32s} " + " | ".join(cells))


if __name__ == "__main__":
    main()
