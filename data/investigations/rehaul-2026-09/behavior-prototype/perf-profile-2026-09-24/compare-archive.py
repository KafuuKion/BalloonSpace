#!/usr/bin/env python3
"""Full frame records of an unchanged-source arm against the archived decision-275 runs (perf profile 2026-09-24).

Usage: compare-archive.py [<scratch full-records directory>]
Default directory: $TMPDIR/balloon-v2-perf-profile/829598d-base/full-base-accelerate (run-profile.sh ARM=base
BACKEND=accelerate). The archive is world-contact-phase2-2026-09-23/multi-asset/results-<run>.ndjson (Accelerate
single-threaded). Timing fields, the new stateHash/threadCPUSeconds/wallSeconds fields and the header's start time,
commit and task are left out; every other field of every line is compared.
"""
import json
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
ARCHIVE = os.path.join(HERE, "..", "world-contact-phase2-2026-09-23", "multi-asset")
RUNS = ["cost-1", "cost-2", "cost-3", "cost-5", "drop-round-normal", "drop-treble-normal", "rebound-0.04-2"]
DROP = {"cpuSeconds", "newtonCPUSeconds", "segmentCPUSeconds", "ledgerCPUSeconds", "threadCPUSeconds", "wallSeconds",
        "stateHash", "startedAt", "sourceCommit", "taskID"}

directory = sys.argv[1] if len(sys.argv) > 1 else os.path.join(
    os.environ.get("TMPDIR", "/tmp"), "balloon-v2-perf-profile", "829598d-base", "full-base-accelerate")
for run in RUNS:
    archived = [json.loads(line) for line in open(os.path.join(ARCHIVE, f"results-{run}.ndjson"))]
    current = [json.loads(line) for line in open(os.path.join(directory, f"results-{run}.ndjson"))]
    differing = []
    for index, (a, b) in enumerate(zip(archived, current)):
        a = {k: v for k, v in a.items() if k not in DROP}
        b = {k: v for k, v in b.items() if k not in DROP}
        if a != b:
            differing.append((index, sorted(k for k in set(a) | set(b) if a.get(k) != b.get(k))))
    print(f"{run}: lines archived {len(archived)} current {len(current)}, differing {len(differing)} {differing[:3]}")
