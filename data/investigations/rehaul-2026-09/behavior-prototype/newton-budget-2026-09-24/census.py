#!/usr/bin/env python3
"""Summaries of NB_CENSUS files (one JSON line per committed or failed segment, arms/nb.py).

Usage: census.py [--frame-dt 1/120] <label>=<census.ndjson> ...   (prints one JSON object per file)

Per file: committed segments; committed segments with an island solve that used its whole budget without converging
("exhausted", stop reason completed; with NB_SOFT some of them are certified commits, counted apart); those islands'
last decrement lambda^2 / (tol^2 sum m / h^2) and whether their last accepted step was shortened; their last q (|d|_inf / tol, or the slip ratio when larger) as min /
median / max; exhausted islands whose last q <= 1 (the last direction was within tolerance but its step was limited or
predicted, so the solve had not declared convergence); failed segments by reason and split depth; island solves and
outer iterations in total (committed and failed segments, i.e. the work spent), the largest outer count of one island
solve, and per frame (t0 grouped by --frame-dt) the largest total outer count of the frame.
"""
import json
import math
import statistics
import sys
from collections import Counter, defaultdict


def summarize(path, frame_dt):
    committed = exhausted_segments = 0
    exhausted_islands = 0
    last_q = []
    last_dec = []
    certified = 0
    last_limited = 0
    within = 0
    fails = Counter()
    island_solves = outers = 0
    max_outers = 0
    per_frame = defaultdict(int)
    depth_commits = Counter()
    min_triangle = math.inf
    stop_counts = Counter()
    for line in open(path):
        line = line.strip()
        if not line:
            continue
        r = json.loads(line)
        if r["kind"] == "seedTriangle":
            continue
        frame = math.floor(r["t0"] / frame_dt + 1e-6)
        seg_outers = 0
        for isl in r["islands"]:
            island_solves += 1
            outers += isl["outers"]
            seg_outers += isl["outers"]
            max_outers = max(max_outers, isl["outers"])
            stop_counts[isl["stop"]] += 1
        per_frame[frame] += seg_outers
        if r["kind"] == "commit":
            committed += 1
            depth_commits[r["depth"]] += 1
            min_triangle = min(min_triangle, min(r["minTriangleRatio"]))
            final = [isl for isl in r["islands"] if sorted(isl["bodies"]) in [sorted(g) for g in r["groups"]]]
            ex = [isl for isl in final if isl["stop"] == "completed"]
            if ex:
                exhausted_segments += 1
            for isl in ex:
                exhausted_islands += 1
                q = [v for v in isl["q"] if v is not None]
                if isl.get("certified"):
                    certified += 1
                dec = [v for v in isl.get("dec", []) if v is not None]
                if dec:
                    last_dec.append(dec[-1])
                if isl["scale"] and isl["scale"][-1] is not None and isl["scale"][-1] < 1.0:
                    last_limited += 1
                if q:
                    last_q.append(q[-1])
                    if q[-1] <= 1.0:
                        within += 1
        else:
            fails[f'{r["reason"]}@{r["depth"]}'] += 1
    frames = sorted(per_frame.values())
    return {
        "committedSegments": committed,
        "committedByDepth": dict(sorted(depth_commits.items())),
        "exhaustedCommittedSegments": exhausted_segments,
        "exhaustedIslands": exhausted_islands,
        "exhaustedLastQ": None if not last_q else [min(last_q), statistics.median(last_q), max(last_q)],
        "exhaustedLastQWithinTolerance": within,
        "exhaustedCertified": certified,
        "exhaustedLastStepLimited": last_limited,
        "exhaustedLastDecrement": None if not last_dec else [min(last_dec), statistics.median(last_dec), max(last_dec)],
        "failedSegments": dict(sorted(fails.items())),
        "islandSolves": island_solves,
        "islandStops": dict(sorted(stop_counts.items())),
        "outers": outers,
        "maxOutersPerIslandSolve": max_outers,
        "frames": len(frames),
        "outersPerFrameMedian": statistics.median(frames) if frames else None,
        "outersPerFrameMax": frames[-1] if frames else None,
        "minCommittedTriangleRatio": min_triangle if min_triangle < math.inf else None,
    }


def main():
    args = sys.argv[1:]
    frame_dt = 1.0 / 120.0
    if args and args[0] == "--frame-dt":
        num, _, den = args[1].partition("/")
        frame_dt = float(num) / float(den or 1)
        args = args[2:]
    for arg in args:
        label, _, path = arg.partition("=")
        print(json.dumps({"label": label, **summarize(path, frame_dt)}))


if __name__ == "__main__":
    main()
