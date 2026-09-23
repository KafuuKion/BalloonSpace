#!/usr/bin/env python3
import json
import math
from pathlib import Path

ROOT = Path(__file__).resolve().parent


def summarize(mode):
    report = json.loads((ROOT / f"{mode}-results.json").read_text())
    outer = report["outerDiagnostics"]
    accepted = [value for value in outer if value["acceptedScale"] > 0.0]
    output_displacements = [
        math.hypot(after[0] - before[0], after[1] - before[1])
        for before, after in zip(report["inputPositionsMeters"], report["outputPositionsMeters"])
    ]
    return {
        "mode": mode,
        "stopReason": report["stopReason"],
        "failure": report.get("failure"),
        "outerCount": len(outer),
        "acceptedOuterCount": len(accepted),
        "totalPhiDecreaseJoules": sum(value["actualDecreaseJoules"] for value in outer),
        "maximumOutputDisplacementMeters": max(output_displacements),
        "minimumBoundaryGapMeters": report["minimumBoundaryGapMeters"],
        "strictCrossingCount": report["strictCrossingCount"],
        "invertedTriangleCount": report["invertedTriangleCount"],
        "unscaledNewtonMaximumDisplacementRangeMeters": [min(value["unscaledNewtonMaximumDisplacementMeters"] for value in outer), max(value["unscaledNewtonMaximumDisplacementMeters"] for value in outer)],
        "gradientDotDirectionRangeJoules": [min(value["gradientDotDirectionJoules"] for value in outer), max(value["gradientDotDirectionJoules"] for value in outer)],
        "materialScaleRange": [min(value["materialScale"] for value in outer), max(value["materialScale"] for value in outer)],
        "ccdFractionRange": [min(value["ccdFraction"] for value in outer), max(value["ccdFraction"] for value in outer)],
        "feasibilityScaleBeforeLineSearchRange": [min(value["feasibilityScaleBeforeLineSearch"] for value in outer), max(value["feasibilityScaleBeforeLineSearch"] for value in outer)],
        "lineSearchHalvingRange": [min(value["lineSearchHalvings"] for value in outer), max(value["lineSearchHalvings"] for value in outer)],
        "acceptedScaleRange": [min(value["acceptedScale"] for value in outer), max(value["acceptedScale"] for value in outer)],
        "positiveCurvatureRowCountRange": [min(value["positiveCurvatureRowCount"] for value in outer), max(value["positiveCurvatureRowCount"] for value in outer)],
        "fixedEdgeDegenerateContactCountRange": [min(value["fixedEdgeDegenerateContactCount"] for value in outer), max(value["fixedEdgeDegenerateContactCount"] for value in outer)],
        "positiveCurvatureDirectionalIncrementRangeJoules": [min(value["positiveCurvatureDirectionalIncrementJoules"] for value in outer), max(value["positiveCurvatureDirectionalIncrementJoules"] for value in outer)],
        "relativeLinearResidualRange": [min(value["relativeLinearResidual"] for value in outer), max(value["relativeLinearResidual"] for value in outer)],
    }


def main():
    output = {
        "date": "2026-09-22",
        "taskID": "contact-geometric-curvature-freeze-2026-09-22",
        "sameFrozenInput": True,
        "summaries": [summarize("base"), summarize("candidate")],
    }
    (ROOT / "comparison.json").write_text(json.dumps(output, indent=2, sort_keys=True) + "\n")


if __name__ == "__main__":
    main()
