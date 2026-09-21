#!/usr/bin/env python3
"""Flatten the final 10-scene expanded evidence into CSV tables."""

import csv
import json
import sys
from pathlib import Path


HERE = Path(__file__).resolve().parent
OUTPUT = Path(sys.argv[1]) if len(sys.argv) > 1 else HERE / "expanded"


def write_csv(path, rows):
    fieldnames = list(dict.fromkeys(key for row in rows for key in row))
    with path.open("w", newline="") as handle:
        writer = csv.DictWriter(handle, fieldnames=fieldnames, lineterminator="\n")
        writer.writeheader()
        writer.writerows(rows)


def main():
    manifest = json.loads((OUTPUT / "manifest.json").read_text())
    write_csv(OUTPUT / "summaries.csv", manifest["summaries"])
    frame_rows = []
    outer_rows = []
    for summary in manifest["summaries"]:
        payload = json.loads((OUTPUT / f'{summary["shape"]}-{summary["scene"]}.json').read_text())
        for frame in payload["frames"]:
            outer = frame.pop("outerDiagnostics")
            frame["crossingEdges"] = json.dumps(frame["crossingEdges"], separators=(",", ":"))
            frame_rows.append(frame)
            for row in outer:
                outer_rows.append({"shape": summary["shape"], "scene": summary["scene"], "frame": frame["frame"], "fill": frame["fill"], **row})
    write_csv(OUTPUT / "frames.csv", frame_rows)
    write_csv(OUTPUT / "outer-diagnostics.csv", outer_rows)


if __name__ == "__main__":
    main()
