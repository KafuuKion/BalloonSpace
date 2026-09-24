#!/usr/bin/env python3
"""Frame-by-frame comparison of the F5 runs with the committed phase 2 D5/D6 results, all fields except CPU times."""
import json
import os

HERE = os.path.dirname(os.path.abspath(__file__))
PHASE2 = os.path.join(HERE, "..", "..", "world-contact-phase2-2026-09-23", "ground-hole")


def strip(value):
    if isinstance(value, dict):
        return {k: strip(v) for k, v in value.items() if "cpu" not in k.lower()}
    if isinstance(value, list):
        return [strip(v) for v in value]
    return value


for mode in ["drop", "ground-push"]:
    new = [json.loads(line) for line in open(os.path.join(HERE, "results-%s.ndjson" % mode))]
    old = [json.loads(line) for line in open(os.path.join(PHASE2, "results-%s.ndjson" % mode))]
    header_new = {k: v for k, v in new[0].items() if k not in ("startedAt", "sourceCommit", "taskID")}
    header_old = {k: v for k, v in old[0].items() if k not in ("startedAt", "sourceCommit", "taskID")}
    frames_equal = sum(strip(a) == strip(b) for a, b in zip(new[1:], old[1:]))
    first_diff = next((a["frame"] for a, b in zip(new[1:], old[1:]) if strip(a) != strip(b)), None)
    print("%s: header(other than time, commit, task) equal=%s frames new=%d old=%d equal=%d firstDifferentFrame=%s old commit=%s new commit=%s"
          % (mode, header_new == header_old, len(new) - 1, len(old) - 1, frames_equal, first_diff, old[0].get("sourceCommit"), new[0].get("sourceCommit")))
