#!/usr/bin/env python3
"""Extract reported contact band lengths; these are measurements, not product acceptance thresholds."""
import json
import math
import statistics
import re
from pathlib import Path

HERE = Path(__file__).resolve().parent
BAND = 0.001
summary = []
for path in sorted(HERE.glob("*.ndjson")):
    if path.name.endswith("-outer.ndjson"):
        continue
    rows = [json.loads(line) for line in path.read_text().splitlines()]
    header = next(row for row in rows if row["kind"] == "header")
    frames = [row for row in rows if row["kind"] == "frame"]
    measured = []
    for frame in frames:
        points = frame["boundary"]
        y = frame["windowBottom"]
        left, _, width, _ = header["initialWindow"]
        left += frame["frame"] * header.get("tangentSpeed", 0) * header["dt"]
        right = left + width
        lengths = []
        # Report total arc length and longest connected sequence of edges whose endpoints lie within the band.
        # Single contact points and separate ear tips must not be counted as one flat contact segment.
        for a, b in zip(points, points[1:] + points[:1]):
            near = abs(a[1] - y) <= BAND and abs(b[1] - y) <= BAND and left <= a[0] <= right and left <= b[0] <= right
            lengths.append(math.dist(a, b) if near else 0)
        total = sum(lengths)
        best = current = 0
        for length in lengths + lengths:
            current = current + length if length else 0
            best = max(best, current)
        best = min(best, total)
        measured.append({"frame": frame["frame"], "arcLengthWithin1mm": total, "longestConnectedArcWithin1mm": best, "nearVertexCount": frame["nearCount1mm"], "horizontalSpanWithin1mm": frame["nearWidth1mm"]})
    summary.append({"timingMetric": "Date wall-clock elapsed, not process CPU time; CPU-named fields retain historical schema", "file": path.name, "inputs": {key: value for key, value in header.items() if key not in ["initialBoundary"]}, "frameCount": len(frames), "failures": [row for row in rows if row["kind"] == "failure"], "cpuMedianMilliseconds": 1000 * statistics.median(row["cpuSeconds"] for row in frames) if frames else None, "cpuMaximumMilliseconds": 1000 * max(row["cpuSeconds"] for row in frames) if frames else None, "splitCount": sum(row["splitCount"] for row in frames), "frozenIslandCount": sum(row["frozenIslands"] for row in frames), "admittedToDeferredCount": sum(row["deferrals"] for row in frames), "maximumConnectedArcWithin1mm": max((row["longestConnectedArcWithin1mm"] for row in measured), default=0), "measurements": measured})
(HERE / "summary.json").write_text(json.dumps(summary, indent=2) + "\n")
for run in summary:
    print(run["file"], run["frameCount"], "frames", run["failures"], "max connected band arc mm", run["maximumConnectedArcWithin1mm"] * 1000)

profile = HERE.parent / "startup-2026-09-30/build3-collision-native-sample.txt"
if profile.exists():
    section = profile.read_text().split("Sort by top of stack, same collapsed (when >= 5):", 1)[1].split("Binary Images:", 1)[0]
    samples = []
    for line in section.splitlines():
        match = re.match(r"\s+(.+?)\s+\(in BalloonSpace\)\s+(\d+)\s*$", line)
        if match:
            samples.append({"function": match[1], "topOfStackSamples": int(match[2])})
    (HERE / "collision-stack-top.json").write_text(json.dumps({"source": "../startup-2026-09-30/build3-collision-native-sample.txt", "note": "Top-of-stack sample counts, not percentages. Ground probe was concurrent; absolute native timing was contaminated.", "functions": samples}, indent=2) + "\n")
