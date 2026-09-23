#!/usr/bin/env python3
"""Optimization prototype D (perf profile 2026-09-24): diagnostic quantities off, as a product path would run.

1. advanceSegment skips segmentLedger (end-point and path external work, drag and material dissipation, two full
   assemblies per segment); the segment diagnostic reports 0 for these four fields.
2. solveIsland skips the full assembly that only reports energyAfter of the converged outer iteration (NaN instead).
Neither value feeds back into any state, step choice or acceptance, so positions and velocities (stateHash) must be
bit-identical to the unchanged sources; the frame record differs only in the ledger fields.
The segment diagnostic (contact state and momentum) stays on because the rebound harness stops on its cross-body gap.
Usage: diagoff.py <dir>
"""
import sys

directory = sys.argv[1]


def replace_once(text, old, new, label):
    count = text.count(old)
    if count != 1:
        raise SystemExit(f"{label}: expected 1 match, found {count}")
    return text.replace(old, new)


path = f"{directory}/World.swift"
w = open(path).read()
w = replace_once(w,
    "        let ledger = trial.segmentLedger(x0: x0, x1: x, from: frames0, to: frames1, h: h, polylineSeed: accepted.polylineLegs > 0 ? z : nil)",
    "        let ledger = (external: 0.0, path: 0.0, drag: 0.0, material: 0.0)  // diagnostic ledger off",
    "ledger")
w = replace_once(w,
    "                outerDiagnostics.append(diagnostic(after: energy(trial), scale: 1.0, residual: linear.residualNorm, relative: linear.relativeResidual))",
    "                outerDiagnostics.append(diagnostic(after: .nan, scale: 1.0, residual: linear.residualNorm, relative: linear.relativeResidual))",
    "converged energy")
open(path, "w").write(w)
print("diagoff applied", directory)
