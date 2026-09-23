#!/usr/bin/env python3
"""Summarize D2 two-ball NDJSON outputs into two-ball-summary.json (one entry per variant)."""
import json
import math
from pathlib import Path

HERE = Path(__file__).resolve().parent
H_CONTACT = 1e-5
summary = {}
for variant in ["a", "b"]:
    lines = [json.loads(line) for line in (HERE / f"results-{variant}.ndjson").read_text().splitlines()]
    header, frames = lines[0], lines[1:]
    mass = header["totalInertialMassKg"]
    speed = header["speedMetersPerSecond"]
    contact = [f for f in frames if f["maxCrossRowsDuringSolve"] > 0 or f["crossRows"] > 0]
    first_contact, last_contact = contact[0]["frame"], contact[-1]["frame"]
    separation = next(f["frame"] for f in frames if f["frame"] > last_contact and f["crossRows"] == 0 and f["minimumCrossGapMeters"] > H_CONTACT)
    before = next(f for f in frames if f["frame"] == first_contact - 1)
    end = frames[-1]
    relative_before = before["centroidVelocities"][1][0] - before["centroidVelocities"][0][0]
    relative_after = end["centroidVelocities"][1][0] - end["centroidVelocities"][0][0]
    momentum_scale = 2.0 * mass * speed
    orbital_scale = 2.0 * mass * speed * 0.5 * header["initialGapMeters"]
    angular = [f["angularMomentum"] - header["initialAngularMomentum"] for f in frames]
    post = [f for f in frames if f["frame"] > separation]
    deformation = [(max(f["rigidRemovedDeformationMeters"]), f["frame"]) for f in frames]
    peak_deformation = max(deformation)
    summary[variant] = {
        "sourceCommit": header["sourceCommit"],
        "airDragCoefficient": header["airDragCoefficient"],
        "materialRelaxationTime": header["materialRelaxationTime"],
        "totalInertialMassKgPerBall": mass,
        "framesRun": end["frame"],
        "firstContactFrame": first_contact,
        "lastContactFrame": last_contact,
        "separationFrame": separation,
        "framesAfterSeparation": end["frame"] - separation,
        "recontactAfterSeparation": any(f["crossRows"] > 0 or f["maxCrossRowsDuringSolve"] > 0 for f in post),
        "peakCrossRows": max(max(f["crossRows"], f["maxCrossRowsDuringSolve"]) for f in frames),
        "minimumCrossGapDuringContactMeters": min(f["minimumCrossGapMeters"] for f in contact),
        "minimumCrossGapAfterSeparationMeters": min(f["minimumCrossGapMeters"] for f in post),
        "centroidVelocityBeforeContact": before["centroidVelocities"],
        "centroidVelocityEnd": end["centroidVelocities"],
        "restitutionCentroidVelocity": -relative_after / relative_before,
        "maxAbsLinearMomentum": max(math.hypot(*f["linearMomentum"]) for f in frames),
        "maxAbsLinearMomentumRelativeToOneBall": max(math.hypot(*f["linearMomentum"]) for f in frames) / (mass * speed),
        "maxAbsAngularMomentumDrift": max(abs(a) for a in angular),
        "angularMomentumDriftEnd": angular[-1],
        "angularMomentumDriftRelativeToMassSpeedHalfGap": max(abs(a) for a in angular) / orbital_scale,
        "spinAngularVelocityEnd": end["spinAngularVelocity"],
        "spinAngularMomentumEnd": end["spinAngularMomentum"],
        "kineticEnergyInitialJ": header["initialKineticEnergyJ"],
        "kineticEnergyAtSeparationJ": next(f["kineticEnergyJ"] for f in frames if f["frame"] == separation),
        "kineticEnergyEndJ": end["kineticEnergyJ"],
        "translationalKineticEnergyEndJ": end["translationalKineticEnergyJ"],
        "spinKineticEnergyEndJ": end["spinKineticEnergyJ"],
        "peakRigidRemovedDeformationMeters": peak_deformation[0],
        "peakRigidRemovedDeformationFrame": peak_deformation[1],
        "endRigidRemovedDeformationMeters": end["rigidRemovedDeformationMeters"],
        "minimumTriangleAreaRatio": min(min(f["minimumTriangleAreaRatio"]) for f in frames),
        "peakStrictSelfCrossings": max(max(f["strictSelfCrossings"]) for f in frames),
        "peakStrictCrossBodyCrossings": max(f["strictCrossBodyCrossings"] for f in frames),
        "peakInvertedTriangles": max(max(f["invertedTriangles"]) for f in frames),
        "stopReasons": sorted({r for f in frames for r in f["substepStopReasons"]}),
        "budgetExhaustedSubsteps": sum(r == "completed" for f in frames for r in f["substepStopReasons"]),
        "maxOuterIterations": max(max(f["outerIterations"]) for f in frames),
        "splitsTotal": sum(f["splits"] for f in frames),
        "seedConstrainedSubsteps": sum(c > 0 for f in frames for c in f["seedConstraints"]),
        "maxSeedRounds": max(max(f["seedRounds"]) for f in frames),
        "maxSeedConstraints": max(max(f["seedConstraints"]) for f in frames),
        "maxRelativeLinearResidual": max(f["maxRelativeLinearResidual"] for f in frames),
        "islandMerges": sum(sum(f["islandMerges"]) for f in frames),
        "jointIslandFrames": [f["frame"] for f in frames if any(len(i) == 1 for i in f["islands"])],
        "cpuSecondsTotal": sum(f["cpuSeconds"] for f in frames),
        "cpuSecondsPerFrameMax": max(f["cpuSeconds"] for f in frames),
        "cpuSecondsPerFrameContactMean": sum(f["cpuSeconds"] for f in contact) / len(contact),
        "contactFrames": [
            {k: f[k] for k in ["frame", "crossRows", "maxCrossRowsDuringSolve", "minimumCrossGapMeters", "centroidVelocities",
                               "rigidRemovedDeformationMeters", "minimumTriangleAreaRatio", "kineticEnergyJ", "outerIterations",
                               "substepStopReasons", "cpuSeconds"]}
            for f in frames if first_contact - 1 <= f["frame"] <= separation
        ],
    }
out = HERE / "two-ball-summary.json"
out.write_text(json.dumps(summary, indent=2, sort_keys=True) + "\n")
for variant, s in summary.items():
    print(variant, {k: s[k] for k in ["firstContactFrame", "separationFrame", "framesRun", "restitutionCentroidVelocity", "maxAbsLinearMomentumRelativeToOneBall",
                                      "maxAbsAngularMomentumDrift", "peakRigidRemovedDeformationMeters", "minimumTriangleAreaRatio", "peakCrossRows",
                                      "minimumCrossGapDuringContactMeters", "minimumCrossGapAfterSeparationMeters", "recontactAfterSeparation",
                                      "peakStrictSelfCrossings", "peakStrictCrossBodyCrossings", "peakInvertedTriangles", "stopReasons",
                                      "budgetExhaustedSubsteps", "kineticEnergyInitialJ", "kineticEnergyAtSeparationJ", "kineticEnergyEndJ",
                                      "translationalKineticEnergyEndJ", "spinKineticEnergyEndJ", "spinAngularVelocityEnd", "cpuSecondsTotal", "cpuSecondsPerFrameMax"]})
