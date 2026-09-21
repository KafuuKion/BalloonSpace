#!/usr/bin/env python3
"""Reuse the prior offline geometry oracle on the constant-shear first step."""

import importlib.util
import json
from pathlib import Path


HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[4]
ORACLE = HERE.parent / "candidate-feasible-step" / "analyze-and-render.py"


def main():
    spec = importlib.util.spec_from_file_location("feasible_geometry_oracle", ORACLE)
    oracle = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(oracle)
    asset = json.loads((ROOT / "Resources/meshes/treble.balloonmesh").read_text())
    report = next(item for item in json.loads((HERE / "first-step.json").read_text()) if item["shape"] == "treble")
    normal = oracle.material_positions(asset, "standard")
    result = {
        "date": "2026-09-21",
        "method": "offline geometry from persisted first-step positions; no solver rerun",
        "shape": "treble",
        "failure": report.get("failure"),
        "areaResidualSquareMeters": report["areaResidualSquareMeters"],
        "boundaryProperCrossings": oracle.crossings(asset, report["finalPositions"]),
        "triangleGeometry": oracle.triangle_stats(asset, report["finalPositions"], normal),
    }
    (HERE / "offline-geometry.json").write_text(json.dumps(result, indent=2, sort_keys=True) + "\n")
    print(f"crossings={len(result['boundaryProperCrossings'])} nonpositive={result['triangleGeometry']['nonpositiveCount']}")


if __name__ == "__main__":
    main()
