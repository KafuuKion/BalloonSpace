#!/usr/bin/env python3
"""Rebuild the 10-scene manifest after the two supported drags are rerun."""

import json
from pathlib import Path


HERE = Path(__file__).resolve().parent
OUTPUT = HERE / "expanded"


def main():
    summaries = []
    for shape in ("round", "treble"):
        for scene in ("static-deflated", "static-normal", "static-max", "inflation-cycle", "anchored-drag-release"):
            path = OUTPUT / f"{shape}-{scene}.json"
            payload = json.loads(path.read_text())
            summary = payload["summary"]
            if shape == "treble":
                summary["holeAreaFinalSquareMeters"] = payload["frames"][-1]["holeAreaSquareMeters"]
            if scene != "anchored-drag-release":
                summary.pop("holeAreaDragEndSquareMeters", None)
                summary.pop("holeAreaReleaseEndSquareMeters", None)
            path.write_text(json.dumps(payload, ensure_ascii=False, indent=2) + "\n")
            summaries.append(payload["summary"])
    source = json.loads((OUTPUT / "manifest.json").read_text())
    source["summaries"] = summaries
    source["sceneCount"] = len(summaries)
    source["ranToEndCount"] = sum(row["executionStatus"] == "ran-to-end" for row in summaries)
    source["failedCount"] = sum(row["executionStatus"] == "failed" for row in summaries)
    source["behaviorPassedCount"] = 0
    (OUTPUT / "manifest.json").write_text(json.dumps(source, ensure_ascii=False, indent=2) + "\n")


if __name__ == "__main__":
    main()
