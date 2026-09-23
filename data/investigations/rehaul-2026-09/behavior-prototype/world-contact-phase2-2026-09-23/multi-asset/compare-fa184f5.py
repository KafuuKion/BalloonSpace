#!/usr/bin/env python3
"""compare-fa184f5.py <output dir relative to multi-asset> <run>...: compares new run outputs with the fa184f5 runs.

The fa184f5 outputs are read from commit 563ec68 (the saved I3 intermediate state). Every key present in both records is
compared exactly, recursively on the keys both records have (fields added after fa184f5, such as the squeeze approach
or new per-body diagnostics, are left out), except CPU times and the run header's start time, commit and task; failure files, when fa184f5 had
one, are compared on every fa184f5 key. Used for the chord-only rebuild (CHORD_ONLY=1, expected identical to fa184f5)
and for the unsplit runs of the fixed code (expected identical). Writes <dir>/compare-fa184f5.log."""
import json
import subprocess
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
REPO = Path(subprocess.check_output(["git", "-C", str(HERE), "rev-parse", "--show-toplevel"], text=True).strip())
REL = HERE.relative_to(REPO)
SKIP = {"cpuSeconds", "newtonCPUSeconds", "segmentCPUSeconds", "ledgerCPUSeconds", "startedAt", "sourceCommit", "taskID"}


def same(a, b):
    """Exact equality on the keys both sides have (nested records gained fields after fa184f5)."""
    if isinstance(a, dict) and isinstance(b, dict):
        return all(same(a[k], b[k]) for k in a if k in b and k not in SKIP)
    if isinstance(a, list) and isinstance(b, list):
        return len(a) == len(b) and all(same(x, y) for x, y in zip(a, b))
    return a == b


def old(name):
    result = subprocess.run(["git", "-C", str(REPO), "show", f"563ec68:{REL}/{name}"], capture_output=True, text=True)
    return result.stdout if result.returncode == 0 else None


directory = HERE / sys.argv[1]
lines = []
for run in sys.argv[2:]:
    before = [json.loads(l) for l in old(f"results-{run}.ndjson").splitlines()]
    after = [json.loads(l) for l in (directory / f"results-{run}.ndjson").read_text().splitlines()]
    first = None
    compared = 0
    for n, (a, b) in enumerate(zip(before, after)):
        for key in sorted(set(a) & set(b) - SKIP):
            compared += 1
            if not same(a[key], b[key]) and first is None:
                first = (n, key)
    text = f"{run}: records {len(before)}/{len(after)} valuesCompared={compared} firstDifference(record,key)={first}"
    old_failure = old(f"failure-{run}.json")
    if old_failure:
        fa = json.loads(old_failure)
        path = directory / f"failure-{run}.json"
        fb = json.loads(path.read_text()) if path.exists() else {}
        text += f" failureKeysDiffering={[k for k in fa if fa[k] != fb.get(k)]}"
        if fb:
            text += f" failure frame {fb['frame']} depth {fb['splitDepth']} event {fb['failingEvent']}"
    lines.append(text)
(directory / "compare-fa184f5.log").write_text("\n".join(lines) + "\n")
print("\n".join(lines))
