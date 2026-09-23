#!/usr/bin/env python3
"""Decompose only saved boundary velocity vectors into equal-weight rigid and residual parts."""
import json
import math
import statistics
from pathlib import Path

import numpy as np

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[5]
n = json.loads((ROOT / "Resources/meshes/notes.balloonmesh").read_text())["vertexCount"]


def decompose(state, stored_rms):
    positions = np.asarray(state["positionsMeters"][:n], dtype=float)
    velocities = np.asarray(state["velocitiesMetersPerSecond"][:n], dtype=float)
    center = positions.mean(axis=0)
    translation = velocities.mean(axis=0)
    r = positions - center
    rotation_basis = np.column_stack((-r[:, 1], r[:, 0]))
    omega = float(np.sum(rotation_basis * (velocities - translation)) / np.sum(r * r))
    rotation = omega * rotation_basis
    residual = velocities - translation - rotation
    translation_rms = float(np.linalg.norm(translation))
    rotation_rms = math.sqrt(float(np.mean(np.sum(rotation * rotation, axis=1))))
    nonrigid_rms = math.sqrt(float(np.mean(np.sum(residual * residual, axis=1))))
    total_rms = math.sqrt(float(np.mean(np.sum(velocities * velocities, axis=1))))
    closure = translation_rms**2 + rotation_rms**2 + nonrigid_rms**2 - total_rms**2
    assert abs(total_rms - stored_rms) < 1e-12
    assert abs(closure) < 1e-12
    return {
        "boundaryVelocityRMSMetersPerSecond": total_rms,
        "translationVelocityMetersPerSecond": translation.tolist(),
        "translationRMSMetersPerSecond": translation_rms,
        "angularVelocityRadiansPerSecond": omega,
        "rotationRMSMetersPerSecond": rotation_rms,
        "nonrigidRMSMetersPerSecond": nonrigid_rms,
        "squaredRMSClosureError": closure,
    }


results = {}
for label, path in (
    ("tau004", HERE / "full-results.json"),
    ("noTauArchived", HERE.parent / "notes-release-full-d-2026-09-23/full-results.json"),
):
    report = json.loads(path.read_text())
    frames = {row["frame"]: row for row in report["frames"]}
    saved = {
        264: frames[264]["resultState"],
        383: frames[384]["entryState"],
        384: frames[384]["resultState"],
    }
    results[label] = {
        "sourcePath": str(path.relative_to(ROOT)),
        "method": "Equal weight per boundary vertex: v_i = V + omega J(x_i-c) + residual_i; V and c are arithmetic means. The three components are orthogonal in this same equal-weight metric.",
        "availableFrames": {str(number): decompose(saved[number], frames[number]["boundarySpeedRMSMetersPerSecond"]) for number in (264, 383, 384)},
        "late30StoredScalarOnly": {
            "frames": [355, 384],
            "equalWeightBoundaryVelocityRMSMeanMetersPerSecond": statistics.mean(frames[number]["boundarySpeedRMSMetersPerSecond"] for number in range(355, 385)),
            "massWeightedRigidResidualRMSMeanMetersPerSecondDifferentWeighting": statistics.mean(frames[number]["boundaryResidualSpeedMetersPerSecond"] for number in range(355, 385)),
            "note": "Frames 355..382 lack per-vertex positions and velocities. The mass-weighted residual cannot be subtracted in quadrature from the equal-weight total, and the three equal-weight components cannot be reconstructed for the full late-30 window.",
        },
    }
(HERE / "velocity-decomposition.json").write_text(json.dumps(results, indent=2) + "\n")
for label, value in results.items():
    print(label)
    for number, row in value["availableFrames"].items():
        print(number, {key: round(row[key], 6) for key in ("boundaryVelocityRMSMetersPerSecond", "translationRMSMetersPerSecond", "rotationRMSMetersPerSecond", "nonrigidRMSMetersPerSecond", "angularVelocityRadiansPerSecond")})
