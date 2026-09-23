#!/usr/bin/env python3
"""Summarize the one bounded release replay without changing its data."""

import argparse
import json
import math
from pathlib import Path


def maximum_point_difference(left, right):
    return max(math.dist(a, b) for a, b in zip(left, right))


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("substeps", type=Path)
    parser.add_argument("replay", type=Path)
    parser.add_argument("original", type=Path)
    parser.add_argument("output", type=Path)
    args = parser.parse_args()
    rows = [json.loads(line) for line in args.substeps.read_text().splitlines()]
    replay = json.loads(args.replay.read_text())
    original = json.loads(args.original.read_text())
    if len(rows) != 22 * 2 * 2:
        raise ValueError(f"Expected 88 boundary states, found {len(rows)}")

    substeps = []
    bridge_position_difference = 0.0
    bridge_velocity_difference = 0.0
    for index in range(0, len(rows), 2):
        begin, end = rows[index:index + 2]
        if begin["boundary"] != "begin" or end["boundary"] != "end" or begin["frame"] != end["frame"] or begin["substep"] != end["substep"]:
            raise ValueError(f"Unexpected boundary order at row {index}")
        substeps.append({
            "frame": begin["frame"],
            "substep": begin["substep"],
            "beginMechanicalJ": begin["totalMechanicalEnergyJ"],
            "endMechanicalJ": end["totalMechanicalEnergyJ"],
            "deltaMechanicalJ": end["totalMechanicalEnergyJ"] - begin["totalMechanicalEnergyJ"],
            "beginKineticJ": begin["kineticJ"],
            "endKineticJ": end["kineticJ"],
            "beginPotentialJ": begin["potentialJ"],
            "endPotentialJ": end["potentialJ"],
        })
        if index + 2 < len(rows):
            next_begin = rows[index + 2]
            bridge_position_difference = max(bridge_position_difference, maximum_point_difference(end["positionsMeters"], next_begin["positionsMeters"]))
            bridge_velocity_difference = max(bridge_velocity_difference, maximum_point_difference(end["velocitiesMetersPerSecond"], next_begin["velocitiesMetersPerSecond"]))

    def row(frame, substep, boundary):
        return next(item for item in rows if item["frame"] == frame and item["substep"] == substep and item["boundary"] == boundary)

    hold_end = row(264, 1, "end")
    release_begin = row(265, 0, "begin")
    release_end = row(265, 1, "end")
    release_substeps = [item for item in substeps if item["frame"] >= 265]
    release_entry_energy = release_begin["totalMechanicalEnergyJ"]
    maximum_release_substep_gain = max(release_substeps, key=lambda item: item["deltaMechanicalJ"])
    highest_release_energy = max(max(item["beginMechanicalJ"], item["endMechanicalJ"]) for item in release_substeps)
    highest_release_exit_energy = max(item["endMechanicalJ"] for item in release_substeps)
    original_agreement = {}
    for frame in [264, 265]:
        original_state = original["frames"][frame]["resultState"]
        recorded = row(frame, 1, "end")
        original_agreement[str(frame)] = {
            "maximumPositionDifferenceMeters": maximum_point_difference(original_state["positionsMeters"], recorded["positionsMeters"]),
            "maximumVelocityDifferenceMetersPerSecond": maximum_point_difference(original_state["velocitiesMetersPerSecond"], recorded["velocitiesMetersPerSecond"]),
        }

    summary = {
        "taskId": "notes-contact-release-energy-diagnostic-2026-09-23",
        "replaySourceCommit": replay["sourceCommit"],
        "replayStatus": replay["executionStatus"],
        "recordedFrames": [rows[0]["frame"], rows[-1]["frame"]],
        "boundaryStateCount": len(rows),
        "substepCount": len(substeps),
        "freeMassKg": hold_end["freeMassKg"],
        "dampingRatePerSecond": hold_end["dampingRatePerSecond"],
        "holdEnd": {key: hold_end[key] for key in ["kineticJ", "edgeJ", "materialJ", "sharedAreaJ", "contactJ", "grabJ", "potentialJ", "totalMechanicalEnergyJ"]},
        "releaseBegin": {key: release_begin[key] for key in ["kineticJ", "edgeJ", "materialJ", "sharedAreaJ", "contactJ", "grabJ", "potentialJ", "totalMechanicalEnergyJ"]},
        "releaseFirstFrameEnd": {key: release_end[key] for key in ["kineticJ", "edgeJ", "materialJ", "sharedAreaJ", "contactJ", "grabJ", "potentialJ", "totalMechanicalEnergyJ"]},
        "grabRemovalEnergyDifferenceJ": release_begin["totalMechanicalEnergyJ"] - hold_end["totalMechanicalEnergyJ"],
        "releaseFirstFrameNetMechanicalChangeJ": release_end["totalMechanicalEnergyJ"] - release_begin["totalMechanicalEnergyJ"],
        "releaseSubstepCount": len(release_substeps),
        "maximumReleaseSubstepGain": maximum_release_substep_gain,
        "highestReleaseEnergyIncludingEntryJ": highest_release_energy,
        "highestReleaseEnergyIncludingEntryOverEntry": highest_release_energy / release_entry_energy,
        "highestReleaseSubstepExitEnergyJ": highest_release_exit_energy,
        "highestReleaseSubstepExitEnergyOverEntry": highest_release_exit_energy / release_entry_energy,
        "positiveSubstepChangesAbove1e-9J": [item for item in substeps if item["deltaMechanicalJ"] > 1e-9],
        "maximumComponentResidualJ": max(abs(item["componentResidualJ"]) for item in rows),
        "maximumVelocityReconstructionErrorMetersPerSecond": max(item["maximumVelocityReconstructionErrorMetersPerSecond"] for item in rows),
        "maximumFixedPointDisplacementMeters": max(item["maximumFixedPointDisplacementMeters"] for item in rows),
        "maximumBridgePositionDifferenceMeters": bridge_position_difference,
        "maximumBridgeVelocityDifferenceMetersPerSecond": bridge_velocity_difference,
        "original384Agreement": original_agreement,
        "substeps": substeps,
    }
    args.output.write_text(json.dumps(summary, indent=2, sort_keys=True) + "\n")


if __name__ == "__main__":
    main()
