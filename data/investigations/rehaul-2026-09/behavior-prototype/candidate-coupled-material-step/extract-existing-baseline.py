#!/usr/bin/env python3
"""Extract the persisted shared-X sequential baseline without rerunning it."""

import csv
import json
from pathlib import Path


HERE = Path(__file__).resolve().parent
SOURCE = HERE.parent / "candidate-shared-inflation-reference" / "expanded"


def optional_float(row, key):
    value = row[key]
    return float(value) if value else None


def frame_record(row):
    return {
        "frame": int(row["frame"]),
        "fill": float(row["fill"]),
        "areaGoalSquareMeters": float(row["area_goal_m2"]),
        "actualNetAreaSquareMeters": float(row["actual_area_m2"]),
        "areaResidualSquareMeters": float(row["area_residual_m2"]),
        "trueCrossings": int(row["true_crossings"]),
        "newTrueCrossings": int(row["new_true_crossings"]),
        "invertedTriangles": int(row["inverted_triangles"]),
        "minimumTriangleSignedAreaRatio": float(row["minimum_triangle_signed_area_ratio"]),
        "boundaryRigidRemovedDeformationMeters": optional_float(row, "boundary_rigid_removed_deformation_rms_m"),
        "completedSubsteps": int(row["substeps_completed"]),
        "stepCostSeconds": float(row["step_cost_s"]),
        "substepCostSeconds": optional_float(row, "substep_cost_s"),
        "failure": row["failure"] or None,
    }


def main():
    shapes = []
    for shape in ("round", "treble"):
        source = SOURCE / f"{shape}-inflation-cycle.csv"
        with source.open(newline="") as handle:
            rows = list(csv.DictReader(handle))
        selected = [row for row in rows if int(row["frame"]) <= 3]
        if [int(row["frame"]) for row in selected] != [0, 1, 2, 3]:
            raise RuntimeError(f"{source} does not contain the complete initial state and frames 1-3")
        shapes.append({
            "shape": shape,
            "source": str(source.relative_to(HERE.parents[4])),
            "initial": frame_record(selected[0]),
            "frames": [frame_record(row) for row in selected[1:]],
        })

    payload = {
        "date": "2026-09-21",
        "evidenceCommit": "39fbe9f",
        "kernelAndAdapterCommitRecordedBySource": "2a45d5ff142cfe4163e1ae92144e5ad1327d7090",
        "method": "offline extraction from persisted shared-X sequential inflation CSV; solver was not rerun",
        "budget": {"dtSeconds": 1.0 / 120.0, "substeps": 2, "iterations": 8},
        "outerMaterialMetrics": "not available in the sequential row solver baseline",
        "neckPressureGate": "not satisfied because the fill-dependent reference geometry changes the neck reference metric",
        "shapes": shapes,
    }
    (HERE / "baseline-existing.json").write_text(json.dumps(payload, indent=2, ensure_ascii=False) + "\n")


if __name__ == "__main__":
    main()
