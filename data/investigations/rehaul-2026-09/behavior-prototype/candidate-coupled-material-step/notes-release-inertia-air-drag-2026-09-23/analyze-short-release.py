#!/usr/bin/env python3
"""Offline rigid-motion and speed decomposition of the four saved release runs."""
import json
import math
from pathlib import Path

import numpy as np

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[5]
ASSET = json.loads((ROOT / "Resources/meshes/notes.balloonmesh").read_text())
SELECTED = (265, 267, 284)

edge = np.asarray(ASSET["unstretchedEdgeLength"], dtype=float)
previous = np.zeros(ASSET["vertexCount"], dtype=int)
for loop in ASSET["loops"]:
    for local in range(loop["count"]):
        vertex = loop["start"] + local
        previous[vertex] = loop["start"] + (local - 1) % loop["count"]
mass = (edge[previous] + edge) / (2 * edge.sum())


def rigid_fit(current, reference):
    """Match ProbeGeometry.rigidRemovedRMS: boundary mass-weighted SE(2), no scale."""
    current_center = np.average(current, axis=0, weights=mass)
    reference_center = np.average(reference, axis=0, weights=mass)
    p = current - current_center
    q = reference - reference_center
    dot = np.sum(mass * np.sum(q * p, axis=1))
    cross = np.sum(mass * (q[:, 0] * p[:, 1] - q[:, 1] * p[:, 0]))
    angle = math.atan2(cross, dot)
    cosine, sine = math.cos(angle), math.sin(angle)
    rotation = np.asarray([[cosine, -sine], [sine, cosine]])
    fitted = q @ rotation.T + current_center
    residual = current - fitted
    return {
        "angleDegrees": math.degrees(angle),
        "massCenterTranslationMeters": (current_center - reference_center).tolist(),
        "boundaryRigidRemovedRMSMeters": math.sqrt(float(np.sum(mass * np.sum(residual * residual, axis=1)))),
        "grabWorldDisplacementMeters": float(np.linalg.norm(current[41] - reference[41])),
        "grabRigidPredictedDisplacementMeters": float(np.linalg.norm(fitted[41] - reference[41])),
        "grabNonrigidResidualMeters": float(np.linalg.norm(residual[41])),
        "grabNonrigidResidualVectorMeters": residual[41].tolist(),
    }


summary = {
    "method": "Boundary mass-weighted least-squares translation and rotation relative to f264, with no scale or nonrigid matching. Signed angle is counterclockwise from f264. The former grab point 41 residual uses the same fit as all boundary vertices.",
    "frames": list(SELECTED),
    "variants": {},
}
for variant in "ABCD":
    report = json.loads((HERE / f"{variant}-substeps.json").read_text())
    frames = {frame["frame"]: frame for frame in report["frames"]}
    reference = np.asarray(frames[264]["positionsMeters"][:ASSET["vertexCount"]], dtype=float)
    selected = {}
    for frame_number in SELECTED:
        frame = frames[frame_number]
        current = np.asarray(frame["positionsMeters"][:ASSET["vertexCount"]], dtype=float)
        fit = rigid_fit(current, reference)
        assert abs(fit["boundaryRigidRemovedRMSMeters"] - frame["boundaryRigidRemovedDeformationFromF264Meters"]) < 1e-12
        substeps = [step for step in report["substeps"] if step["frame"] == frame_number]
        selected[str(frame_number)] = {
            **fit,
            "boundaryRigidRemovedRMSFromNormalMeters": frame["boundaryRigidRemovedDeformationFromNormalMeters"],
            "boundarySpeedRMSMetersPerSecond": frame["boundarySpeedRMSMetersPerSecond"],
            "boundarySingleVertexMaximumSpeedMetersPerSecond": frame["boundarySpeedMaxMetersPerSecond"],
            "allParticlePeakSubstepSpeedMetersPerSecond": max(step["maximumParticleSpeedMetersPerSecond"] for step in substeps),
            "allParticlePeakSubstepSpeedVertex": max(substeps, key=lambda step: step["maximumParticleSpeedMetersPerSecond"])["maximumParticleSpeedVertex"],
            "mechanicalEnergyJ": frame["mechanicalEnergyJ"],
            "maximumFrameDisplacementMeters": frame["maximumFrameDisplacementMeters"],
        }
    summary["variants"][variant] = {
        "condition": {"totalMassKg": report["totalMassKg"], "airDragCoefficient": report["airDragCoefficient"], "dampingRatePerSecond": report["dampingRatePerSecond"]},
        "f264MechanicalEnergyJ": frames[264]["mechanicalEnergyJ"],
        "f264BoundaryRigidRemovedRMSFromNormalMeters": frames[264]["boundaryRigidRemovedDeformationFromNormalMeters"],
        "f284MechanicalEnergyJ": frames[284]["mechanicalEnergyJ"],
        "airDragWork40SubstepsJ": sum(step["airDragWorkJ"] for step in report["substeps"]),
        "largestPositiveMechanicalIncrementJ": max(0.0, *(step["mechanicalChangeJ"] for step in report["substeps"])),
        "maximumVelocityReconstructionErrorMetersPerSecond": max(step["velocityReconstructionMaximumErrorMetersPerSecond"] for step in report["substeps"]),
        "selectedFrames": selected,
    }

(HERE / "comparison-summary.json").write_text(json.dumps(summary, indent=2) + "\n")
for variant, item in summary["variants"].items():
    print(variant)
    for frame_number, frame in item["selectedFrames"].items():
        print(frame_number, "angle", round(frame["angleDegrees"], 3), "RMS-from-f264-mm", round(1000 * frame["boundaryRigidRemovedRMSMeters"], 3), "RMS-from-normal-mm", round(1000 * frame["boundaryRigidRemovedRMSFromNormalMeters"], 3), "grab-residual-mm", round(1000 * frame["grabNonrigidResidualMeters"], 3), "boundary-speed-RMS", round(frame["boundarySpeedRMSMetersPerSecond"], 3), "single-boundary-max", round(frame["boundarySingleVertexMaximumSpeedMetersPerSecond"], 3), "any-particle-substep-peak", round(frame["allParticlePeakSubstepSpeedMetersPerSecond"], 3))
