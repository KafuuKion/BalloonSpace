#!/usr/bin/env python3
"""compare-rerun.py <rerun dir relative to multi-asset> <run>...: compares a rerun at a later code commit with the
committed output of the same run in multi-asset/. Every key is compared exactly except CPU times and the header's start
time, commit and task; for the first differing record it also lists the differing keys, and it sums pathExternalWorkJ
and externalWorkJ over the frames on both sides. Writes <dir>/compare-rerun.log."""
import json
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
SKIP = {"cpuSeconds", "newtonCPUSeconds", "segmentCPUSeconds", "ledgerCPUSeconds", "startedAt", "sourceCommit", "taskID"}


def strip(value):
    if isinstance(value, dict):
        return {k: strip(v) for k, v in value.items() if k not in SKIP}
    if isinstance(value, list):
        return [strip(v) for v in value]
    return value


directory = HERE / sys.argv[1]
lines = []
for run in sys.argv[2:]:
    before = [json.loads(l) for l in (HERE / f"results-{run}.ndjson").read_text().splitlines()]
    after = [json.loads(l) for l in (directory / f"results-{run}.ndjson").read_text().splitlines()]
    differing = [n for n, (a, b) in enumerate(zip(before, after)) if strip(a) != strip(b)]
    keys = sorted(k for k in set(before[differing[0]]) | set(after[differing[0]]) if strip(before[differing[0]].get(k)) != strip(after[differing[0]].get(k))) if differing else []
    work = [[sum(f.get(key, 0.0) for f in side if f.get("kind") != "header") for key in ("pathExternalWorkJ", "externalWorkJ")] for side in (before, after)]
    lines.append(f"{run}: records {len(before)}/{len(after)} differingRecords={len(differing)} first={differing[0] if differing else None} keys={keys} "
                 f"pathExternalWorkJ {work[0][0]!r}/{work[1][0]!r} externalWorkJ {work[0][1]!r}/{work[1][1]!r}")
(directory / "compare-rerun.log").write_text("\n".join(lines) + "\n")
print("\n".join(lines))
