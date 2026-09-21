#!/usr/bin/env python3
"""Render the authorized normal-Dm control from persisted first-step positions."""

import importlib.util
import json
from pathlib import Path


HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[4]
ORACLE = HERE.parent / "candidate-feasible-step" / "analyze-and-render.py"


def main():
    spec = importlib.util.spec_from_file_location("geometry_oracle", ORACLE)
    oracle = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(oracle)
    asset = json.loads((ROOT / "Resources/meshes/treble.balloonmesh").read_text())
    report = next(item for item in json.loads((HERE / "normal-Dm-control-first-step.json").read_text()) if item["shape"] == "treble")
    crossings = oracle.crossings(asset, report["finalPositions"])
    destination = HERE / "treble-normal-Dm-control.svg"
    oracle.render_svg(asset, report["initialPositions"], report["finalPositions"], crossings, report["areaResidualSquareMeters"], destination)
    svg = destination.read_text().replace("首个失败step返回态", "同面积目标、normal Dm对照首步")
    destination.write_text(svg)
    output = {
        "date": "2026-09-21",
        "method": "offline proper-crossing check from persisted control positions; no solver rerun",
        "boundaryProperCrossings": crossings,
    }
    (HERE / "normal-Dm-control-crossings.json").write_text(json.dumps(output, indent=2, sort_keys=True) + "\n")
    print(f"control crossings={len(crossings)}")


if __name__ == "__main__":
    main()
