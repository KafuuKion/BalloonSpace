#!/usr/bin/env python3
"""The first 240 frames (2 s) of every drop10f0 run (no friction) against the phase 2 D10 records
(world-contact-phase2-2026-09-23/multi-asset/results-drop-<shape>-<state>.ndjson): centroid, centroid velocity, spin,
boundary-velocity RMS and ground force of every frame, compared exactly (the two runners print the same doubles)."""
import json
import os

HERE = os.path.dirname(os.path.abspath(__file__))
PHASE2 = os.path.join(HERE, "..", "..", "world-contact-phase2-2026-09-23", "multi-asset")
KEYS = ["centroid", "centroidVelocity", "spinAngularVelocity", "boundaryVelocityRMS", "groundForceNewton", "minimumTriangleAreaRatio"]
for run in ["round-deflated", "round-normal", "round-max", "treble-normal", "treble-max", "bunny-max", "heart-normal", "heart-max",
            "rabbit-cookie-normal", "rabbit-cookie-max", "bunny-normal", "bunny-deflated"]:
    path = os.path.join(HERE, "results-drop10f0-%s.ndjson" % run)
    if not os.path.exists(path):
        print(run, "missing")
        continue
    new = [json.loads(line) for line in open(path)][1:241]
    old = [json.loads(line) for line in open(os.path.join(PHASE2, "results-drop-%s.ndjson" % run))]
    old = [r for r in old if r.get("kind") != "header"][:240]
    equal = sum(all(a["bodies"][0][k] == b["bodies"][0][k] for k in KEYS) for a, b in zip(new, old))
    print("%s: frames %d/%d equal on %s" % (run, equal, min(len(new), len(old)), ",".join(KEYS)))
