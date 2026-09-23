#!/usr/bin/env python3
"""Summarize already saved 270-frame runs without invoking the simulation."""
import json
import math
from pathlib import Path

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[5]
OUT = {"date": "2026-09-23", "source": "round-full.json and treble-full.json", "shapes": {}}
SECTIONS = ("root", "q25", "q50", "q75", "shoulder", "knot", "lip")

for shape in ("round", "treble"):
    report = json.loads((HERE / f"{shape}-full.json").read_text())
    static = json.loads((HERE / f"{shape}-static.json").read_text())
    mesh = json.loads((ROOT / f"Resources/meshes/{shape}.balloonmesh").read_text())
    frames = report["frames"]
    selected = {}
    for number in (0, 30, 60, 90, 120, 150, 180, 210, 240, 270):
        frame = frames[number]
        selected[f"f{number}"] = {
            "fill": frame["fill"],
            "rawGoalAreaSquareMeters": frame["rawGoalAreaSquareMeters"],
            "materialReferenceAreaSquareMeters": frame["materialReferenceAreaSquareMeters"],
            "actualAreaSquareMeters": frame["actualNetAreaSquareMeters"],
            "pressureNewtonsPerMeter": frame["actualPressureNewtonsPerMeter"],
            "holeAreaSquareMeters": frame["holeAreaSquareMeters"],
            "actualNeckLengthRootToShoulderMeters": frame["actualNeckLengthsMeters"]["shoulder"],
            "rawReferenceNeckLengthRootToShoulderMeters": frame["rawReferenceNeckLengthsMeters"]["shoulder"],
            "materialReferenceNeckLengthRootToShoulderMeters": frame["materialReferenceNeckLengthsMeters"]["shoulder"],
            "actualWidthsMeters": {name: frame["actualSectionWidthsMeters"][name] for name in SECTIONS},
            "rawReferenceWidthsMeters": {name: frame["rawReferenceSectionWidthsMeters"][name] for name in SECTIONS},
            "materialReferenceWidthsMeters": {name: frame["materialReferenceSectionWidthsMeters"][name] for name in SECTIONS},
            "boundarySpeedRMSMetersPerSecond": frame["boundarySpeedRMSMetersPerSecond"],
            "boundarySpeedMaxMetersPerSecond": frame["boundarySpeedMaxMetersPerSecond"],
            "minimumMaterialJacobianRelativeToActiveReference": frame["minimumMaterialJacobianRelativeToActiveReference"],
        }
    before, after = frames[90], frames[180]
    start = frames[0]["positionsMeters"]
    end = frames[270]["positionsMeters"]
    end_displacements = [math.dist(a, b) for a, b in zip(start, end)]
    largest_move = max(frames, key=lambda f: f["maximumFrameDisplacementMeters"])
    largest_speed = max(frames, key=lambda f: f["boundarySpeedMaxMetersPerSecond"])
    largest_rms_speed = max(frames, key=lambda f: f["boundarySpeedRMSMetersPerSecond"])
    raw_max = mesh["keyframes"]["max"]
    raw_holes = []
    for loop in mesh["loops"]:
        if loop["kind"] != "hole":
            continue
        ring = raw_max[loop["start"]:loop["start"] + loop["count"]]
        signed_twice_area = sum(a["x"] * b["y"] - b["x"] * a["y"] for a, b in zip(ring, ring[1:] + ring[:1]))
        raw_holes.append(abs(signed_twice_area) * 0.5)
    raw_hole_area = sum(raw_holes)
    lambda_squared = after["actualNetAreaSquareMeters"] / before["actualNetAreaSquareMeters"]
    pressure_prediction = static["triangleMu2D"] * (1.0 - 1.0 / lambda_squared)
    actual_to_raw_area_ratio = after["actualNetAreaSquareMeters"] / after["rawGoalAreaSquareMeters"]
    hole_scale_ratio = after["holeAreaSquareMeters"] / (raw_hole_area * actual_to_raw_area_ratio) if raw_hole_area > 0 else None
    OUT["shapes"][shape] = {
        "executionStatus": report["executionStatus"],
        "frameCount": len(frames),
        "stopReasons": sorted({f["stopReason"] for f in frames}),
        "totalStrictCrossings": sum(f["strictCrossings"] for f in frames),
        "totalInvertedTriangles": sum(f["invertedTriangles"] for f in frames),
        "minimumActiveReferenceJacobian": min(f["minimumMaterialJacobianRelativeToActiveReference"] for f in frames),
        "minimumNonAdjacentBoundaryGapMeters": min(f["minimumNonAdjacentBoundaryGapMeters"] for f in frames),
        "maximumFrameDisplacement": {"frame": largest_move["frame"], "meters": largest_move["maximumFrameDisplacementMeters"], "vertex": largest_move["maximumFrameDisplacementVertex"]},
        "maximumBoundarySpeed": {"frame": largest_speed["frame"], "metersPerSecond": largest_speed["boundarySpeedMaxMetersPerSecond"]},
        "maximumBoundarySpeedRMS": {"frame": largest_rms_speed["frame"], "metersPerSecond": largest_rms_speed["boundarySpeedRMSMetersPerSecond"]},
        "maximumRawGoalVsKernelGoalDifferenceSquareMeters": max(abs(f["rawGoalAreaSquareMeters"] - f["kernelAreaGoalSquareMeters"]) for f in frames),
        "maximumRawPressureVsKernelPressureDifferenceNewtonsPerMeter": max(abs(f["actualPressureNewtonsPerMeter"] - f["kernelDiagnosticPressureNewtonsPerMeter"]) for f in frames),
        "f0ToF270DirectAllMaterialPositionRMSMeters": math.sqrt(sum(x*x for x in end_displacements) / len(end_displacements)),
        "f0ToF270DirectAllMaterialPositionMaxMeters": max(end_displacements),
        "f90ToF180ActualNeckLengthChangeMeters": after["actualNeckLengthsMeters"]["shoulder"] - before["actualNeckLengthsMeters"]["shoulder"],
        "f90ToF180ActualWidthChangesMeters": {name: after["actualSectionWidthsMeters"][name] - before["actualSectionWidthsMeters"][name] for name in SECTIONS},
        "f90ToF180ActualHoleAreaChangeSquareMeters": after["holeAreaSquareMeters"] - before["holeAreaSquareMeters"],
        "isotropicFaceAreaPressureCheck": {
            "derivation": "for F=lambda I, P=[mu(lambda-1/lambda)-p lambda]I=0, hence p=mu(1-1/lambda^2)",
            "assumptions": "uniform isotropic face strain, no knot force; comparison only, not a new pass criterion",
            "triangleMu2D": static["triangleMu2D"],
            "lambdaSquaredFromActualF180OverActualF90Area": lambda_squared,
            "predictedPressureNewtonsPerMeter": pressure_prediction,
            "measuredPressureNewtonsPerMeter": after["actualPressureNewtonsPerMeter"],
            "measuredMinusPredictedNewtonsPerMeter": after["actualPressureNewtonsPerMeter"] - pressure_prediction,
            "rawMaxHoleAreaSquareMeters": raw_hole_area,
            "actualToRawMaxNetAreaRatio": actual_to_raw_area_ratio,
            "actualHoleOverRawMaxHoleTimesNetAreaRatio": hole_scale_ratio,
        },
        "sumKernelElapsedSeconds": sum(f["elapsedSeconds"] for f in frames),
        "selected": selected,
    }

(HERE / "cycle-analysis.json").write_text(json.dumps(OUT, indent=2) + "\n")
print("wrote cycle-analysis.json from saved full runs")
