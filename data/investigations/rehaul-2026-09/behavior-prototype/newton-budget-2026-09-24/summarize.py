#!/usr/bin/env python3
"""One table line per run of a label: census summary (census.py) plus the run's end status.
Usage: summarize.py <label> [<label> ...]  (reads results/<label>/*.census.ndjson and *.log)"""
import glob, json, os, subprocess, sys
here = os.path.dirname(os.path.abspath(__file__))
RESULTS = os.path.join(os.environ.get("TMPDIR", "/tmp"), "balloon-v2-newton-budget", "results")
sys.path.insert(0, here)
from census import summarize
for label in sys.argv[1:]:
    for f in sorted(glob.glob(f"{RESULTS}/{label}/*.census.ndjson")):
        run = os.path.basename(f)[:-len(".census.ndjson")]
        s = summarize(f, 1.0 / 120.0)
        log = open(f[:-len(".census.ndjson")] + ".log").read().strip() if os.path.exists(f[:-len(".census.ndjson")] + ".log") else ""
        status = "ok" if "status=completed" in log else ("FAILED " + log.split("status=failed")[-1].strip() if "failed" in log else log)
        print(f"{label:18s} {run:28s} seg {s['committedSegments']:5d} ex {s['exhaustedCommittedSegments']:3d} cert {s['exhaustedCertified']:3d} "
              f"fail {sum(s['failedSegments'].values()):3d} depth {s['committedByDepth']} outers {s['outers']:6d} maxO {s['maxOutersPerIslandSolve']:3d} "
              f"o/f med {s['outersPerFrameMedian']} max {s['outersPerFrameMax'] or 0:4d} minTri {s['minCommittedTriangleRatio'] or float('nan'):.3g} {status}")
