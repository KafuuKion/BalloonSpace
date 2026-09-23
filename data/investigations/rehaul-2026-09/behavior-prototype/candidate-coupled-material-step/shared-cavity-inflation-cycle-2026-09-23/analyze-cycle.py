#!/usr/bin/env python3
"""Summarize the fixed 270-frame fill cycle from its saved frame JSON."""

import argparse
import json
import math
from pathlib import Path


def expected_fill(frame):
    if frame <= 60:
        return 0.5 * frame / 60.0
    if frame <= 90:
        return 0.5
    if frame <= 150:
        return 0.5 + 0.5 * (frame - 90) / 60.0
    if frame <= 180:
        return 1.0
    if frame <= 240:
        return 1.0 - (frame - 180) / 60.0
    return 0.0


def target_shape_metrics(mesh_path):
    mesh = json.loads(mesh_path.read_text())
    holes = [loop for loop in mesh["loops"] if loop["kind"] == "hole"]
    nozzle = next(throat for throat in mesh["throats"] if throat["isNozzle"] and throat["name"] == mesh["nozzle"]["regionName"])
    root_pair = [nozzle["vertexIDs"][0], nozzle["vertexIDs"][-1]]
    lip_pair = mesh["nozzle"]["lips"]
    result = {}
    for state in ["deflated", "standard", "max"]:
        vertices = mesh["keyframes"][state]
        total = 0.0
        for loop in holes:
            points = vertices[loop["start"]:loop["start"] + loop["count"]]
            total += abs(sum(a["x"] * b["y"] - a["y"] * b["x"] for a, b in zip(points, points[1:] + points[:1]))) / 2.0
        def point(index):
            return [vertices[index]["x"], vertices[index]["y"]]

        root_left, root_right = [point(index) for index in root_pair]
        lip_left, lip_right = [point(index) for index in lip_pair]
        root_center = [(a + b) / 2.0 for a, b in zip(root_left, root_right)]
        lip_center = [(a + b) / 2.0 for a, b in zip(lip_left, lip_right)]
        result[state] = {
            "holeAreaSquareMeters": total,
            "neckAxialLengthMeters": math.dist(root_center, lip_center),
            "neckRootWidthMeters": math.dist(root_left, root_right),
            "neckLipWidthMeters": math.dist(lip_left, lip_right),
        }
    return result


def summarize(path, mesh_path):
    raw = json.loads(path.read_text())
    frames = raw["frames"]
    summary = raw["summary"]
    fill_error = max(abs(frame["fill"] - expected_fill(frame["frame"])) for frame in frames)
    keyframes = {}
    for index in [0, 30, 60, 90, 120, 150, 180, 210, 240, 270]:
        if index >= len(frames):
            continue
        frame = frames[index]
        keyframes[str(index)] = {key: frame.get(key) for key in [
            "fill", "targetState", "stopReason", "trueCrossings", "invertedTriangles",
            "actualNetAreaSquareMeters", "areaGoalSquareMeters", "areaResidualSquareMeters",
            "constitutivePressureNewtonsPerMeter", "neckAxialLengthMeters", "neckRootWidthMeters",
            "neckLipWidthMeters", "holeAreaSquareMeters", "boundaryRigidRemovedDeformationMeters",
            "minimumDeterminantFRelativeToCurrentX",
        ]}
    min_j = min(frames, key=lambda frame: frame["minimumDeterminantFRelativeToCurrentX"])
    max_residual = max(frames, key=lambda frame: abs(frame["areaResidualSquareMeters"]))
    max_pressure = max(frames, key=lambda frame: frame["constitutivePressureNewtonsPerMeter"])
    min_pressure = min(frames, key=lambda frame: frame["constitutivePressureNewtonsPerMeter"])
    final = frames[-1]
    initial = frames[0]
    max_state = frames[180] if len(frames) > 180 else None
    target_shapes = target_shape_metrics(mesh_path)
    return {
        "shape": summary["shape"],
        "executionStatus": summary["executionStatus"],
        "frameCount": len(frames),
        "lastFrame": final["frame"],
        "firstFailureFrame": summary.get("firstFailureFrame"),
        "firstFailureReason": summary.get("firstFailureReason"),
        "peakCrossings": summary["peakTrueCrossings"],
        "peakInversions": summary["peakInvertedTriangles"],
        "maximumFillCurveError": fill_error,
        "minimumJ": {"frame": min_j["frame"], "value": min_j["minimumDeterminantFRelativeToCurrentX"]},
        "maximumAbsoluteAreaResidual": {"frame": max_residual["frame"], "valueSquareMeters": max_residual["areaResidualSquareMeters"]},
        "maximumPressure": {"frame": max_pressure["frame"], "valueNewtonsPerMeter": max_pressure["constitutivePressureNewtonsPerMeter"]},
        "minimumPressure": {"frame": min_pressure["frame"], "valueNewtonsPerMeter": min_pressure["constitutivePressureNewtonsPerMeter"]},
        "maxStateAreaActualOverGoal": max_state["actualNetAreaSquareMeters"] / max_state["areaGoalSquareMeters"] if max_state else None,
        "targetShapeMetricsByState": target_shapes,
        "maxStateHoleAreaActualOverTarget": max_state["holeAreaSquareMeters"] / target_shapes["max"]["holeAreaSquareMeters"] if max_state and target_shapes["max"]["holeAreaSquareMeters"] > 0 else None,
        "maxStateNeckActualOverTarget": {
            key: max_state[key] / target_shapes["max"][key] for key in ["neckAxialLengthMeters", "neckRootWidthMeters", "neckLipWidthMeters"]
        } if max_state else None,
        "finalAreaActualMinusInitialSquareMeters": final["actualNetAreaSquareMeters"] - initial["actualNetAreaSquareMeters"],
        "finalHoleAreaMinusInitialSquareMeters": final["holeAreaSquareMeters"] - initial["holeAreaSquareMeters"],
        "finalBoundaryRigidRemovedDeformationMeters": final["boundaryRigidRemovedDeformationMeters"],
        "keyframes": keyframes,
    }


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("directory", type=Path)
    parser.add_argument("assets_directory", type=Path)
    args = parser.parse_args()
    manifest = json.loads((args.directory / "manifest.json").read_text())
    result = {
        "taskId": "shared-cavity-inflation-cycle-2026-09-23",
        "sourceCommit": manifest["sourceCommit"],
        "kernelSourceCommit": manifest["kernelSourceCommit"],
        "areaCoupling": manifest["areaCoupling"],
        "selfContact": manifest["selfContact"],
        "shapeEnergy": manifest["shapeEnergy"],
        "shapes": [summarize(args.directory / f"{shape}-inflation-cycle.json", args.assets_directory / f"{shape}.balloonmesh") for shape in ["round", "treble"]],
    }
    (args.directory / "cycle-analysis.json").write_text(json.dumps(result, indent=2, sort_keys=True) + "\n")


if __name__ == "__main__":
    main()
