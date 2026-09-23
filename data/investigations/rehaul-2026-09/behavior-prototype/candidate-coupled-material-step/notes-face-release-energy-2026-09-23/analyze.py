"""Summarize the two saved short release diagnostics without changing their data."""

import json
from pathlib import Path


HERE = Path(__file__).resolve().parent
primary = {item["variant"]: item for item in json.loads((HERE / "release-substeps.json").read_text())}
repeat = {item["variant"]: item for item in json.loads((HERE / "release-substeps-repeat.json").read_text())}
summary = {}
for name, item in primary.items():
    rows = item["substeps"]
    repeated = repeat[name]["substeps"]
    matches = item["frameMatches"]
    maximum_position_error = max(match["maximumPositionDifferenceMeters"] for match in matches)
    maximum_velocity_error = max(match["maximumVelocityDifferenceMetersPerSecond"] for match in matches)
    assert len(rows) == len(repeated) == 40
    assert maximum_position_error < 1e-8 and maximum_velocity_error < 1e-6
    assert item["f264PositionJumpMeters"] == item["f264VelocityJumpMetersPerSecond"] == 0.0
    by_frame = {}
    for frame in (265, 266, 267):
        frame_rows = [row for row in rows if row["frame"] == frame]
        frame_match = next((match for match in matches if match["frame"] == frame), None)
        by_frame[str(frame)] = {
            "endMechanicalJ": frame_rows[-1]["after"]["mechanicalWithoutGrabJ"],
            "endKineticJ": frame_rows[-1]["after"]["kineticJ"],
            "endTriangleJ": frame_rows[-1]["after"]["triangleJ"],
            "endMassWeightedSpeedRMSMetersPerSecond": frame_rows[-1]["massWeightedSpeedRMSMetersPerSecond"],
            "maximumSubstepSpeedMetersPerSecond": max(row["maximumParticleSpeedMetersPerSecond"] for row in frame_rows),
            "maximumFrameDisplacementMeters": frame_match["maximumFrameDisplacementMeters"] if frame_match else None,
            "maximumFrameDisplacementVertex": frame_match["maximumFrameDisplacementVertex"] if frame_match else None,
        }
    summary[name] = {
        "sourceCommit": item["sourceCommit"],
        "freeMassKg": item["freeMassKg"],
        "f264BeforeRemoval": item["f264WithGrab"],
        "f264AfterRemoval": item["f264AfterGrabRemoval"],
        "removedGrabEnergyJ": item["f264WithGrab"]["grabJ"],
        "f264ToF265StatePositionJumpMeters": item["f264PositionJumpMeters"],
        "f264ToF265StateVelocityJumpMetersPerSecond": item["f264VelocityJumpMetersPerSecond"],
        "maximumSavedFramePositionDifferenceMeters": maximum_position_error,
        "maximumSavedFrameVelocityDifferenceMetersPerSecond": maximum_velocity_error,
        "maximumFixedPointDisplacementMeters": max(row["fixedPointMaximumDisplacementMeters"] for row in rows),
        "maximumVelocityReconstructionErrorMetersPerSecond": max(row["velocityReconstructionMaximumErrorMetersPerSecond"] for row in rows),
        "releaseInitialMechanicalJ": item["f264AfterGrabRemoval"]["mechanicalWithoutGrabJ"],
        "releaseAfter40MechanicalJ": rows[-1]["after"]["mechanicalWithoutGrabJ"],
        "repeatAfter40MechanicalJ": repeated[-1]["after"]["mechanicalWithoutGrabJ"],
        "maximumSubstepEnergyChangeJ": max(row["mechanicalChangeJ"] for row in rows),
        "positiveEnergyChangeCount": sum(row["mechanicalChangeJ"] > 0.0 for row in rows),
        "positiveEnergyChangeCountRepeat": sum(row["mechanicalChangeJ"] > 0.0 for row in repeated),
        "maximumSubstepParticleDisplacementMeters": max(row["maximumParticleDisplacementMeters"] for row in rows),
        "maximumSubstepParticleSpeedMetersPerSecond": max(row["maximumParticleSpeedMetersPerSecond"] for row in rows),
        "maximumMassWeightedSpeedRMSMetersPerSecond": max(row["massWeightedSpeedRMSMetersPerSecond"] for row in rows),
        "firstReleaseSubstep": rows[0],
        "secondReleaseSubstep": rows[1],
        "frames": by_frame,
    }

(HERE / "energy-summary.json").write_text(json.dumps(summary, indent=2) + "\n")
for name, item in summary.items():
    print(name, "start", item["releaseInitialMechanicalJ"], "end40", item["releaseAfter40MechanicalJ"], "positive", item["positiveEnergyChangeCount"])
