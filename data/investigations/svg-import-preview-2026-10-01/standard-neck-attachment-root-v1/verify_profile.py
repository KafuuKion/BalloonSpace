#!/usr/bin/env python3
"""Recheck frozen standard-only Swift profile against actual reference JSON, without generation."""
import hashlib
import json
from pathlib import Path
import re
import struct
ROOT = Path(__file__).resolve().parents[4]
source_path = ROOT / "Sources/BalloonSpace/FrozenRoundStandardNeckProfile.swift"
source = source_path.read_text()
mesh_path = ROOT / "data/investigations/svg-import-preview-2026-10-01/static-reference-port-v1/frozen/references/round-final/round.balloonmesh"
raw = mesh_path.read_bytes()
assert hashlib.sha256(raw).hexdigest() == "719c32043bfbc8c777c28e6caf27145a50c3c11e05dc4f760e5e48ed895c9eb3"
a = json.loads(raw)
points = a["keyframes"]["standard"]
profile = {}
for side in ["left", "right"]:
    ids = [int(x) for x in re.search(r"static let " + side + r"OriginalIDs = \[(.*?)\]", source).group(1).split(",")]
    section = re.search(r"static let " + side + r": \[Vector2\] = \[(.*?)\n    \]", source, re.S).group(1)
    values = [(float(x), float(y)) for x, y in re.findall(r"Vector2\(x: ([^,]+), y: ([^)]+)\)", section)]
    assert len(ids) == len(values) == 22
    profile[side] = ids, values
origin = [(points[profile["left"][0][-1]][k]+points[profile["right"][0][-1]][k])/2 for k in ["x", "y"]]
for side, (ids, values) in profile.items():
    for i, value in zip(ids, values):
        expected = points[i]["x"]-origin[0], points[i]["y"]-origin[1]
        assert [struct.pack("d", x) for x in value] == [struct.pack("d", x) for x in expected], (side, i)
for role, offset in [("lips", 0), ("knot", 1)]:
    assert [profile[s][0][offset] for s in ["left", "right"]] == a["nozzle"][role]
throat = next(t for t in a["throats"] if t["isNozzle"])
assert [profile[s][0][2] for s in ["left", "right"]] == [throat["vertexIDs"][0], throat["vertexIDs"][-1]]
print(json.dumps(dict(referenceSHA256=hashlib.sha256(raw).hexdigest(), productionProfileSHA256=hashlib.sha256(source_path.read_bytes()).hexdigest(), exactFloatBitsVerified=44, semanticIDsVerified=True, passed=True)))
