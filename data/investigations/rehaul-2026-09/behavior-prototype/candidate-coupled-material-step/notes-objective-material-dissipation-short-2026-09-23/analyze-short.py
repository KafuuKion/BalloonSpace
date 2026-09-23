#!/usr/bin/env python3
"""Summarize one saved tau run against the archived full-D no-tau frames."""
import json
from pathlib import Path

import numpy as np

HERE = Path(__file__).resolve().parent
report = json.loads((HERE / "tau-004-substeps.json").read_text())
control = json.loads((HERE / "input/no-tau-f265-f284.json").read_text())
steps = report["substeps"]
frames = {row["frame"]: row for row in report["frames"]}
old = {row["frame"]: row for row in control["frames"]}
angles = np.asarray([angle for row in steps for angle in row["trianglePolarRotationAnglesDegrees"]], dtype=float)
absolute_angles = np.abs(angles)
assert report["executionStatus"] == "ran-to-40-substeps" and len(steps) == 40
assert report["f264PositionJumpMeters"] == 0 and report["f264VelocityJumpMetersPerSecond"] == 0
assert all(row["materialDissipationWorkJ"] <= 0 for row in steps)
assert all(abs(row["materialDissipationWorkJ"] + 2 * row["materialDissipationPotentialJ"]) < 1e-12 for row in steps)
assert max(row["velocityReconstructionMaximumErrorMetersPerSecond"] for row in steps) == 0
assert max(row["strictCrossings"] for row in steps) == max(row["invertedTriangles"] for row in steps) == 0

selected = {}
for number in (264, 265, 266, 267, 284):
    row = frames[number]
    older = old.get(number)
    selected[str(number)] = {
        "tau": {key: row[key] for key in (
            "areaSquareMeters", "contactEnergyJ", "triangleEnergyJ", "kineticEnergyJ", "mechanicalEnergyJ",
            "boundaryRigidRemovedDeformationFromNormalMeters", "boundaryRigidRemovedDeformationFromF264Meters",
            "boundarySpeedRMSMetersPerSecond", "boundarySpeedMaxMetersPerSecond", "maximumFrameDisplacementMeters",
        )},
        "noTauArchived": None if older is None else {key: older.get(key) for key in (
            "actualNetAreaSquareMeters", "sharedCavityPressureNewtonsPerMeter", "boundaryRigidRemovedDeformationMeters",
            "boundarySpeedRMSMetersPerSecond", "boundarySpeedMaxMetersPerSecond", "maximumParticleDisplacementFromFrameEntryMeters",
        )},
    }

maximum_frame = max(frames.values(), key=lambda row: row["maximumFrameDisplacementMeters"])
old_maximum_frame = max(old.values(), key=lambda row: row["maximumParticleDisplacementFromFrameEntryMeters"])
summary = {
    "sourceKernelCommit": report["kernelSourceCommit"],
    "sourceSnapshotCommit": report["sourceSnapshotCommit"],
    "sourceSnapshotPath": report["sourceSnapshotPath"],
    "tauSeconds": report["materialRelaxationTimeSeconds"],
    "totalMassKg": report["totalMassKg"],
    "airDragCoefficient": report["airDragCoefficient"],
    "dampingRatePerSecond": report["dampingRatePerSecond"],
    "executionStatus": report["executionStatus"],
    "substepCount": len(steps),
    "firstFailure": report.get("firstFailure"),
    "f264PositionJumpMeters": report["f264PositionJumpMeters"],
    "f264VelocityJumpMetersPerSecond": report["f264VelocityJumpMetersPerSecond"],
    "f264MechanicalEnergyJ": frames[264]["mechanicalEnergyJ"],
    "f284MechanicalEnergyJ": frames[284]["mechanicalEnergyJ"],
    "materialDissipationWork40SubstepsJ": sum(row["materialDissipationWorkJ"] for row in steps),
    "materialDissipationPotential40SubstepsJ": sum(row["materialDissipationPotentialJ"] for row in steps),
    "largestMaterialWorkSingleSubstepJ": max(row["materialDissipationWorkJ"] for row in steps),
    "airDragWork40SubstepsJ": sum(row["airDragWorkJ"] for row in steps),
    "maximumPositiveMechanicalEnergyIncrementJ": max(0, *(row["mechanicalChangeJ"] for row in steps)),
    "maximumVelocityReconstructionErrorMetersPerSecond": max(row["velocityReconstructionMaximumErrorMetersPerSecond"] for row in steps),
    "peakStrictCrossings": max(row["strictCrossings"] for row in steps),
    "peakInvertedTriangles": max(row["invertedTriangles"] for row in steps),
    "trianglePolarRotationAbsoluteDegrees": {
        "count": int(absolute_angles.size),
        "median": float(np.percentile(absolute_angles, 50)),
        "p95": float(np.percentile(absolute_angles, 95)),
        "p99": float(np.percentile(absolute_angles, 99)),
        "maximum": float(absolute_angles.max()),
    },
    "tauMaximumFrameDisplacement": {"frame": maximum_frame["frame"], "meters": maximum_frame["maximumFrameDisplacementMeters"]},
    "noTauArchivedMaximumFrameDisplacement": {"frame": old_maximum_frame["frame"], "meters": old_maximum_frame["maximumParticleDisplacementFromFrameEntryMeters"]},
    "selectedFrames": selected,
}
(HERE / "analysis-summary.json").write_text(json.dumps(summary, indent=2) + "\n")
print("saved analysis-summary.json")
