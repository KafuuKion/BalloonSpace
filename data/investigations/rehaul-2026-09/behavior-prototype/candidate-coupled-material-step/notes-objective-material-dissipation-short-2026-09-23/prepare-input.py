#!/usr/bin/env python3
"""Extract the actual full-D f264 state and existing no-tau release observations."""
import json
from pathlib import Path

HERE = Path(__file__).resolve().parent
source = HERE.parent / "notes-release-full-d-2026-09-23/full-results.json"
report = json.loads(source.read_text())
frames = {frame["frame"]: frame for frame in report["frames"]}
assert report["executionStatus"] == "ran-to-requested-end"
assert report["fixedSupportVertices"] == [84, 83] and report["grabVertex"] == 41
assert report["totalInertialMassKg"] == 0.03084323217333517
assert report["airDragCoefficient"] == 0.020702087025012555
assert report["dampingRatePerSecond"] == 0
assert frames[264]["phase"] == "hold" and frames[265]["phase"] == "release"
assert frames[265].get("targetMeters") is None
assert frames[264]["resultState"]["positionsMeters"] == frames[265]["entryState"]["positionsMeters"]
assert frames[264]["resultState"]["velocitiesMetersPerSecond"] == frames[265]["entryState"]["velocitiesMetersPerSecond"]
entry = {
    "sourceFullDCommit": "d183bc4928086bab0aed2925c93e3a7968ae56f1",
    "sourceFullDPath": str(source.relative_to(HERE.parents[5])),
    "sourceKernelCommit": report["kernelSourceCommit"],
    "sourceFrame": 264,
    "fill": 0.5,
    "fixedSupportVertices": report["fixedSupportVertices"],
    "grabVertex": report["grabVertex"],
    "f264GrabTargetMeters": frames[264]["targetMeters"],
    "f264ResultState": frames[264]["resultState"],
    "f265EntryState": frames[265]["entryState"],
    "f264BoundarySpeedRMSMetersPerSecond": frames[264]["boundarySpeedRMSMetersPerSecond"],
    "f264RigidRemovedDeformationFromNormalMeters": frames[264]["boundaryRigidRemovedDeformationMeters"],
}
controls = {
    "sourceFullDCommit": entry["sourceFullDCommit"],
    "sourceFullDPath": entry["sourceFullDPath"],
    "frames": [{key: item.get(key) for key in (
        "frame", "actualNetAreaSquareMeters", "areaGoalSquareMeters", "sharedCavityPressureNewtonsPerMeter",
        "boundaryRigidRemovedDeformationMeters", "boundarySpeedRMSMetersPerSecond", "boundarySpeedMaxMetersPerSecond",
        "grabPositionMeters", "maximumParticleDisplacementFromFrameEntryMeters", "minimumNonAdjacentBoundaryGapMeters",
        "minimumMaterialJacobian", "invertedTriangles", "stopReason", "strictAllCrossings",
    )} for item in (frames[number] for number in range(265, 285))],
}
(HERE / "input/f264-full-d.json").write_text(json.dumps(entry, indent=2) + "\n")
(HERE / "input/no-tau-f265-f284.json").write_text(json.dumps(controls, indent=2) + "\n")
print("saved actual full-D f264 state and archived no-tau f265..284 observations")
