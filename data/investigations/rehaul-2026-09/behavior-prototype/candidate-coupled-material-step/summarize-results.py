#!/usr/bin/env python3
"""Flatten the persisted coupled-material JSON into reviewable CSV tables."""

import csv
import json
from pathlib import Path


HERE = Path(__file__).resolve().parent


def write_csv(path, rows):
    with path.open("w", newline="") as handle:
        writer = csv.DictWriter(handle, fieldnames=list(rows[0]), lineterminator="\n")
        writer.writeheader()
        writer.writerows(rows)


def main():
    report = json.loads((HERE / "results.json").read_text())
    frame_rows = []
    outer_rows = []
    for shape in report["shapes"]:
        for frame in shape["frames"]:
            outer = frame["outerDiagnostics"]
            positive_scales = [row["acceptedStepScale"] for row in outer if row["acceptedStepScale"] > 0.0]
            frame_rows.append({
                "shape": shape["shape"],
                "frame": frame["frame"],
                "fill": frame["fill"],
                "stop_reason": frame["stopReason"],
                "failure": frame.get("failure", ""),
                "area_goal_m2": frame["areaGoalSquareMeters"],
                "curve_area_goal_m2": frame["curveAreaGoalSquareMeters"],
                "area_goal_difference_m2": frame["areaGoalDifferenceSquareMeters"],
                "actual_net_area_m2": frame["actualNetAreaSquareMeters"],
                "area_residual_m2": frame["areaResidualSquareMeters"],
                "net_area_growth_from_initial_m2": frame["netAreaGrowthFromInitialSquareMeters"],
                "true_crossings": len(frame["trueCrossings"]),
                "inverted_triangles": frame["invertedTriangles"],
                "minimum_detF_relative_current_X": frame["minimumDeterminantFRelativeToCurrentX"],
                "boundary_deformation_from_deflated_m": frame["boundaryRigidRemovedDeformationFromDeflatedMeters"],
                "boundary_deformation_from_current_X_m": frame["boundaryRigidRemovedDeformationFromCurrentXMeters"],
                "completed_substeps": frame["completedSubsteps"],
                "outer_rows": len(outer),
                "minimum_positive_accepted_step_scale": min(positive_scales) if positive_scales else "",
                "converged_zero_scale_rows": sum(row["acceptedStepScale"] == 0.0 for row in outer),
                "maximum_relative_linear_residual": max(row["relativeLinearResidual"] for row in outer),
                "wall_elapsed_s": frame["elapsedSeconds"],
                "outer_cpu_s": frame["outerCPUSeconds"],
                "solver_area_pressure_available": frame["solverAreaPressureAvailable"],
                "neck_pressure_gate_status": frame["neckPressureGateStatus"],
            })
            for row in outer:
                outer_rows.append({
                    "shape": shape["shape"],
                    "frame": frame["frame"],
                    "fill": frame["fill"],
                    "substep_index": row["substepIndex"],
                    "outer_iteration": row["outerIteration"],
                    "phi_before": row["phiBefore"],
                    "phi_after": row["phiAfter"],
                    "accepted_step_scale": row["acceptedStepScale"],
                    "linear_residual_norm": row["linearResidualNorm"],
                    "relative_linear_residual": row["relativeLinearResidual"],
                    "cpu_s": row["cpuSeconds"],
                })
    write_csv(HERE / "frames.csv", frame_rows)
    write_csv(HERE / "outer-diagnostics.csv", outer_rows)


if __name__ == "__main__":
    main()
