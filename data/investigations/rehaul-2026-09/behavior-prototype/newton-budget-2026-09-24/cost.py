#!/usr/bin/env python3
"""Cost of the cost-<label> runs (task NB): per run, frames, total outer iterations, total and per-frame worst work.

Usage: cost.py [--json <out>] <base label> <label> [...]
P-STRUCT runs (pstruct-*): retired instructions of the process per frame from the profile lines in
$TMPDIR/balloon-v2-newton-budget/scratch/<label>/profile-<run>.ndjson (a work measure that does not depend on the load);
P3-A runs: process CPU seconds per frame from the frame records (cpuSeconds, concurrent load, indicative only).
Ratios are against the base label over the frames both runs have.
"""
import json
import os
import statistics
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
RESULTS = os.path.join(os.environ.get("TMPDIR", "/tmp"), "balloon-v2-newton-budget", "results")
SCRATCH = os.path.join(os.environ.get("TMPDIR", "/tmp"), "balloon-v2-newton-budget", "scratch")


def frames(label, run):
    if run.startswith("pstruct-"):
        path = f"{SCRATCH}/{label}/profile-{run}.ndjson"
        key = "instructions"
    else:
        path = f"{RESULTS}/{label}/{run}.ndjson"
        key = "cpuSeconds"
    if not os.path.exists(path):
        return None, key
    rows = [json.loads(l) for l in open(path) if l.strip()]
    rows = [r for r in rows if r.get("kind", "frame") == "frame" and "frame" in r and key in r]
    return [(r[key], sum(r.get("outerIterations", []))) for r in rows], key


def main():
    args = sys.argv[1:]
    out = None
    if args and args[0] == "--json":
        out, args = args[1], args[2:]
    base, labels = args[0], args[1:]
    runs = sorted({f[len("profile-"):-len(".ndjson")] for f in os.listdir(f"{SCRATCH}/cost-{base}") if f.startswith("profile-")}
                  | {f[:-len(".ndjson")] for f in os.listdir(f"{RESULTS}/cost-{base}") if f.endswith(".ndjson") and not f.startswith("pstruct")})
    rows = []
    for run in runs:
        b, key = frames(f"cost-{base}", run)
        for label in [base] + labels:
            a, _ = frames(f"cost-{label}", run)
            if a is None:
                continue
            n = min(len(a), len(b)) if b else len(a)
            work = [w for w, _ in a]
            row = {"run": run, "label": label, "measure": key, "frames": len(a), "outers": sum(o for _, o in a),
                   "workTotal": sum(work), "workPerFrameMedian": statistics.median(work), "workPerFrameMax": max(work),
                   "workPerFrameP99": sorted(work)[int(0.99 * (len(work) - 1))], "outersPerFrameMax": max(o for _, o in a),
                   "ratioToBaseCommonFrames": sum(w for w, _ in a[:n]) / sum(w for w, _ in b[:n]) if b and n else None,
                   "baseFrames": len(b) if b else None}
            rows.append(row)
            unit = 1e6 if key == "instructions" else 1e-3
            print(f"{run:24s} {label:10s} frames {row['frames']:4d} outers {row['outers']:6d} {key} total {row['workTotal'] / unit:10.1f} "
                  f"median/p99/max per frame {row['workPerFrameMedian'] / unit:8.1f}/{row['workPerFrameP99'] / unit:8.1f}/{row['workPerFrameMax'] / unit:8.1f} "
                  f"({'M instr' if key == 'instructions' else 'ms CPU'}) outers/frame max {row['outersPerFrameMax']:3d} "
                  f"ratio {row['ratioToBaseCommonFrames']:.3f} over {min(row['frames'], row['baseFrames'] or 0)} frames")
    if out:
        json.dump(rows, open(out, "w"), indent=1)


if __name__ == "__main__":
    main()
