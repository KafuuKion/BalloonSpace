#!/usr/bin/env python3
"""HD7 per-frame readings of the round runs (hold follow-up): for results-<run>.ndjson files, the mass-centroid speed and
per-frame mass-centroid step of the first frames after the (first) retreat of ball k, the largest of both from the third
frame on, and the top of the outline over the whole window. Usage: hd7-frames.py <files>."""
import json, sys, math
for path in sys.argv[1:]:
    rows = [json.loads(l) for l in open(path)]
    fr = [r for r in rows if r["kind"] == "frame"]
    s = rows[-1]
    for rel in s.get("holdReleases", []):
        k, t = rel["body"], rel["retreatFrame"]
        prev = fr[t - 1]["bodies"][k]["centroid"]
        speeds, steps = [], []
        for f in fr[t:]:
            b = f["bodies"][k]
            speeds.append(math.hypot(*b["centroidVelocity"]))
            steps.append(math.hypot(b["centroid"][0] - prev[0], b["centroid"][1] - prev[1]))
            prev = b["centroid"]
        print(f"{path[8:-7]} ball {k}: first frames speed {[round(v, 3) for v in speeds[:3]]} m/s step {[round(1000 * d, 2) for d in steps[:3]]} mm | from the third frame: peak speed {max(speeds[2:]):.3f} m/s, max step {1000 * max(steps[2:]):.2f} mm | frames {len(speeds)}")
