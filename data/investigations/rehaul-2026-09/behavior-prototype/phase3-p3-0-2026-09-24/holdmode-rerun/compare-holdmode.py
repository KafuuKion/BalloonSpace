#!/usr/bin/env python3
"""compare-holdmode.py <rerun dir> <commit> <run>...: compares hold-mode reruns with the committed phase 2 output of the same
run (push-* against multi-asset/review-rerun, the others against multi-asset/). Every key is compared exactly except CPU
times, the header's start time, commit and task; header differences are listed with both values. Writes compare-holdmode.log next to this script."""
import json
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
PHASE2 = HERE.parent.parent / "world-contact-phase2-2026-09-23" / "multi-asset"
SKIP = {"cpuSeconds", "newtonCPUSeconds", "segmentCPUSeconds", "ledgerCPUSeconds", "startedAt", "sourceCommit", "taskID"}


def strip(value):
    if isinstance(value, dict):
        return {k: strip(v) for k, v in value.items() if k not in SKIP}
    if isinstance(value, list):
        return [strip(v) for v in value]
    return value


directory = Path(sys.argv[1])
lines = [f"commit={sys.argv[2]}"]
for run in sys.argv[3:]:
    reference = PHASE2 / ("review-rerun" if run.startswith("push-") else ".") / f"results-{run}.ndjson"
    before = [json.loads(l) for l in reference.read_text().splitlines()]
    after = [json.loads(l) for l in (directory / f"results-{run}.ndjson").read_text().splitlines()]
    differing = [n for n, (a, b) in enumerate(zip(before, after)) if n > 0 and strip(a) != strip(b)]
    header = sorted(k for k in set(before[0]) | set(after[0]) if k not in SKIP and strip(before[0].get(k)) != strip(after[0].get(k)))
    detail = {k: (before[0].get(k), after[0].get(k)) for k in header}
    lines.append(f"{run}: reference={reference.relative_to(PHASE2.parent)} ({before[0].get('sourceCommit')}) records {len(before)}/{len(after)} "
                 f"differingFrameRecords={len(differing)} first={differing[0] if differing else None} differingHeaderKeys={detail}")
(HERE / "compare-holdmode.log").write_text("\n".join(lines) + "\n")
print("\n".join(lines))
