import json, math, sys
baseline_path, optimized_path = sys.argv[1:]
with open(baseline_path) as f: baseline = json.load(f)
with open(optimized_path) as f: optimized = json.load(f)
report = {"shapes": []}
for left_shape, right_shape in zip(baseline["shapes"], optimized["shapes"]):
    assert left_shape["shape"] == right_shape["shape"]
    item = {
        "shape": left_shape["shape"],
        "frameCountEqual": len(left_shape["frames"]) == len(right_shape["frames"]),
        "outerCountsEqual": True,
        "statusesEqual": True,
        "maxPositionAbsoluteDifferenceMeters": 0.0,
        "maxPhiBeforeAbsoluteDifference": 0.0,
        "maxPhiAfterAbsoluteDifference": 0.0,
        "maxAcceptedScaleAbsoluteDifference": 0.0,
        "maxAreaResidualAbsoluteDifferenceSquareMeters": 0.0,
        "maxRelativeLinearResidualDifference": 0.0,
    }
    for left, right in zip(left_shape["frames"], right_shape["frames"]):
        item["statusesEqual"] &= (left["stopReason"], left.get("failure")) == (right["stopReason"], right.get("failure"))
        item["maxAreaResidualAbsoluteDifferenceSquareMeters"] = max(item["maxAreaResidualAbsoluteDifferenceSquareMeters"], abs(left["areaResidualSquareMeters"] - right["areaResidualSquareMeters"]))
        for lp, rp in zip(left["positionsMeters"], right["positionsMeters"]):
            item["maxPositionAbsoluteDifferenceMeters"] = max(item["maxPositionAbsoluteDifferenceMeters"], abs(lp[0]-rp[0]), abs(lp[1]-rp[1]))
        lo, ro = left["outerDiagnostics"], right["outerDiagnostics"]
        item["outerCountsEqual"] &= len(lo) == len(ro)
        for a, b in zip(lo, ro):
            item["maxPhiBeforeAbsoluteDifference"] = max(item["maxPhiBeforeAbsoluteDifference"], abs(a["phiBefore"]-b["phiBefore"]))
            item["maxPhiAfterAbsoluteDifference"] = max(item["maxPhiAfterAbsoluteDifference"], abs(a["phiAfter"]-b["phiAfter"]))
            item["maxAcceptedScaleAbsoluteDifference"] = max(item["maxAcceptedScaleAbsoluteDifference"], abs(a["acceptedStepScale"]-b["acceptedStepScale"]))
            item["maxRelativeLinearResidualDifference"] = max(item["maxRelativeLinearResidualDifference"], abs(a["relativeLinearResidual"]-b["relativeLinearResidual"]))
    report["shapes"].append(item)
print(json.dumps(report, indent=2, sort_keys=True))
