#!/usr/bin/env python3
"""Create an observation-only World copy from the frozen product revision."""
import difflib
import json
import subprocess
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[2]
REVISION = "955608d6356656a406f73a9c2e8a39c7d924ce54"
RESIDUAL = "--linear-residual" in sys.argv
DEST = HERE / ("diagnostic-residual-sources" if RESIDUAL else "diagnostic-sources")
DEST.mkdir(exist_ok=True)
paths = subprocess.check_output(["git", "ls-tree", "-r", "--name-only", REVISION, "Sources/BalloonWorld2"], cwd=ROOT, text=True).splitlines()
for path in paths:
    if path.endswith(".swift"):
        content = subprocess.check_output(["git", "show", REVISION + ":" + path], cwd=ROOT, text=True)
        (DEST / Path(path).name).write_text(content)
original = (DEST / "World.swift").read_text()
source = original
def replace(old, new):
    global source
    if source.count(old) != 1:
        raise RuntimeError(f"expected one occurrence, got {source.count(old)}: {old[:100]}")
    source = source.replace(old, new, 1)

replace("        let slipTolerance = World.frictionCorrectionFraction * configuration.frictionCreepSpeed * h", '''        func observation(_ kind: String, _ fields: [String: Any]) {
            var row = fields
            row["kind"] = kind
            row["worldTime"] = time
            row["h"] = h
            row["bodies"] = layout.bodyIndices
            row["utc"] = ISO8601DateFormatter().string(from: Date())
            for (key, value) in row { if let d = value as? Double, !d.isFinite { row[key] = String(describing: d) } }
            if var data = try? JSONSerialization.data(withJSONObject: row, options: [.sortedKeys]) {
                data.append(10)
                try? FileHandle.standardError.write(contentsOf: data)
            }
        }
        let slipTolerance = World.frictionCorrectionFraction * configuration.frictionCreepSpeed * h''')
replace("            carried = nil\n            let bindRows = bindEqualities(layout: layout, positions: positions, at: time + h)", '''            carried = nil
            var observedTrialCount = 0
            var observedCandidate = -1
            observation("outer-start", ["outer": outerIteration, "energy": system.energy, "lowRankRows": system.lowRankRows.count, "materialRows": system.rows.count, "externalRows": counts.externalRows, "groundRows": counts.groundRows, "selfRows": counts.selfRows, "crossRows": counts.crossRows, "frictionRows": counts.frictionRows, "frictionFrames": friction.count])
            let bindRows = bindEqualities(layout: layout, positions: positions, at: time + h)''')
replace("            func diagnostic(after: Double, scale: Double, residual: Double, relative: Double) -> WorldOuterDiagnostic {\n                WorldOuterDiagnostic(", '''            func diagnostic(after: Double, scale: Double, residual: Double, relative: Double) -> WorldOuterDiagnostic {
                observation("outer-end", ["outer": outerIteration, "acceptedScale": scale, "energyDelta": after - system.energy, "trialCount": observedTrialCount, "candidate": observedCandidate, "relativeResidual": relative])
                return WorldOuterDiagnostic(''')
replace("            correctionRatios.append(readings.ratio)\n            maximumCorrectionByBody.append(readings.byBody)", '''            correctionRatios.append(readings.ratio)
            maximumCorrectionByBody.append(readings.byBody)
            observation("linear", ["outer": outerIteration, "ratio": readings.ratio, "maximumCorrection": readings.correction, "maximumSlipCorrection": readings.slip, "decrement": readings.decrement, "correctionTolerance": correctionTolerance, "slipTolerance": slipTolerance])''')
replace("            for (candidate, direction) in candidates.enumerated() {\n                var displacements", '''            for (candidate, direction) in candidates.enumerated() {
                observedCandidate = candidate
                var displacements''')
replace("                var acceptedScale = feasibilityScale\n                var acceptedPositions", '''                observation("candidate", ["outer": outerIteration, "candidate": candidate, "predicted": direction.predicted, "maximumCorrection": maximumCorrection, "slipCorrection": slipCorrection, "materialScale": materialScale, "feasibilityScale": feasibilityScale])
                var acceptedScale = feasibilityScale
                var acceptedPositions''')
replace("                while acceptedScale >= Double.ulpOfOne {\n                    let trial", '''                while acceptedScale >= Double.ulpOfOne {
                    observedTrialCount += 1
                    let trial''')
replace("                    if acceptsTrial {\n                        acceptedPositions", '''                    observation("trial", ["outer": outerIteration, "candidate": candidate, "trialCount": observedTrialCount, "scale": acceptedScale, "energyDelta": trialEnergy - system.energy, "accepted": acceptsTrial])
                    if acceptsTrial {
                        acceptedPositions''')
if RESIDUAL:
    replace("equalities: bindRows, residualCheck: diagnostics.linearResidual) else {", "equalities: bindRows, residualCheck: true) else {")
    replace('"correctionTolerance": correctionTolerance, "slipTolerance": slipTolerance])', '"correctionTolerance": correctionTolerance, "slipTolerance": slipTolerance, "linearResidualNorm": linear.residualNorm, "relativeLinearResidual": linear.relativeResidual])')
(DEST / "World.swift").write_text(source)
label = "solver-residual-trace" if RESIDUAL else "solver-trace"
(HERE / (label + ".diff")).write_text("".join(difflib.unified_diff(original.splitlines(True), source.splitlines(True), fromfile="World.swift@" + REVISION, tofile=DEST.name + "/World.swift")))
(HERE / (label + "-input.json")).write_text(json.dumps({"sourceRevision": REVISION, "linearResidualReadback": RESIDUAL, "changes": "Observation only. No state fields, energies, budgets, convergence tolerances or contact layout changes. Residual computation occurs after the existing solution is formed and does not alter it.", "sourceFiles": paths}, indent=2) + "\n")
print(DEST)
