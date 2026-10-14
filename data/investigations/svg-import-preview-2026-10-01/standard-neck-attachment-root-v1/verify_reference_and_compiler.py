#!/usr/bin/env python3
"""Read-only source/provenance verification; writes this directory's readback only."""
import hashlib
import json
import math
from pathlib import Path
import subprocess
ROOT = Path(__file__).resolve().parents[4]
OUT = Path(__file__).resolve().parent
manifest_path = ROOT / "data/investigations/svg-import-preview-2026-10-01/standard-mesh-compiler-contract-audit-v1/source-manifest.json"
m = json.loads(manifest_path.read_text())
base = m["auditHEAD"]
def digest(raw): return hashlib.sha256(raw).hexdigest()
def git_bytes(revision, path): return subprocess.check_output(["git", "show", revision + ":" + path], cwd=ROOT)
counts = dict(historicalSwift=0, currentCorrespondingSwift=0, currentOnlySwift=0, frozenArtifacts=0, currentSSFModules=0)
for f in m["historicalSwiftTargets"]["files"]:
    raw = git_bytes(f["historicalRevision"], f["path"])
    assert len(raw) == f["historicalBytes"] and digest(raw) == f["historicalSha256"], f["path"]
    counts["historicalSwift"] += 1
    if f["trackedAtHEAD"]:
        raw = git_bytes(base, f["path"])
        assert len(raw) == f["headBytes"] and digest(raw) == f["headSha256"], f["path"]
        assert (ROOT / f["path"]).read_bytes() == raw
        counts["currentCorrespondingSwift"] += 1
for f in m["historicalSwiftTargets"]["currentHeadOnlyFiles"]:
    raw = (ROOT / f["path"]).read_bytes()
    assert len(raw) == f["bytes"] and digest(raw) == f["sha256"] and git_bytes(base, f["path"]) == raw
    counts["currentOnlySwift"] += 1
for f in m["frozenHistoricalArtifacts"]:
    raw = (ROOT / f["frozenPath"]).read_bytes()
    assert len(raw) == f["bytes"] and digest(raw) == f["sha256"]
    assert (ROOT / f["sourcePath"]).read_bytes() == raw == git_bytes(base, f["frozenPath"])
    counts["frozenArtifacts"] += 1
for f in m["standardSSFCurrentSource"]:
    raw = (ROOT / f["path"]).read_bytes()
    assert len(raw) == f["bytes"] and digest(raw) == f["sha256"] and git_bytes(base, f["path"]) == raw
    counts["currentSSFModules"] += 1
mesh_path = ROOT / "data/investigations/svg-import-preview-2026-10-01/static-reference-port-v1/frozen/references/round-final/round.balloonmesh"
raw = mesh_path.read_bytes()
assert digest(raw) == "719c32043bfbc8c777c28e6caf27145a50c3c11e05dc4f760e5e48ed895c9eb3"
a = json.loads(raw)
points = a["keyframes"]["standard"]
nozzle = a["nozzle"]
throat = next(t for t in a["throats"] if t["isNozzle"])
def pair(ids):
    ps = [points[i] for i in ids]
    u, v = [(p["x"], p["y"]) for p in ps]
    return dict(ids=ids, points=ps, widthMeters=math.dist(u, v), midpoint=dict(x=(u[0]+v[0])/2, y=(u[1]+v[1])/2))
actual = dict(sourcePath=str(mesh_path.relative_to(ROOT)), sourceSHA256=digest(raw), semanticLips=pair(nozzle["lips"]), semanticKnot=pair(nozzle["knot"]), semanticNozzleRoot=pair([throat["vertexIDs"][0], throat["vertexIDs"][-1]]), referenceAxis=nozzle["axis"], geometricPairs=[pair([k,len(points)-1-k]) for k in [3,7,8,17,21,22]], limitations="Read-only geometry. Exact historical compiler resampling not rerun; no new boundary or certification.")
assert json.loads((OUT / "reference-readback.json").read_text()) == actual
report = dict(auditHEAD=base, manifestSHA256=digest(manifest_path.read_bytes()), counts=counts, frozenReferenceMatchesSavedMeasurement=True, compilationPerformed=False, normalRecovered=False, passed=True)
(OUT / "combined-readback.json").write_text(json.dumps(report, ensure_ascii=False, indent=2) + "\n")
print(json.dumps(report, ensure_ascii=False))
