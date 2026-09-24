#!/usr/bin/env python3
"""Compares the deterministic-hashing WorldTests logs of this integration with those of the merged tracks, gate by gate:
every output line of a gate (its reading lines and its PASS line) is attributed to the gate id at the line start or after
PASS/FAIL, and the lines of each gate of a track log must equal the integration's lines of that gate. Gates are taken
from P3-B (W1-W51, G1-G9), P3-A (W52-W61), P3-C1 (C*) and P3-D1 (GS*). Prints one line per log pair and track."""
import os, re, sys
math = os.path.dirname(os.path.abspath(__file__))
proto = os.path.dirname(os.path.dirname(math))

def gates(path):
    out, current = {}, None
    for line in open(path).read().split("\n"):
        m = re.match(r"^(?:PASS |FAIL )?([A-Z]+\d+[a-z]?)\b", line)
        if m: current = m.group(1)
        if not line or line.startswith("RESULT") or current is None: continue
        out.setdefault(current, []).append(line)
    return out

tracks = [("P3-B", "phase3-p3b-grab-2026-09-24", lambda g: re.match(r"^(W([1-9]|[1-4]\d|5[01])|G\d)$", g)),
          ("P3-A", "phase3-p3a-friction-2026-09-24", lambda g: re.match(r"^W(5[2-9]|6[01])$", g)),
          ("P3-C1", "phase3-p3c1-layers-2026-09-24", lambda g: re.match(r"^C\d+$", g)),
          ("P3-D1", "phase3-p3d1-gas-2026-09-24", lambda g: g.startswith("GS"))]
for log in ("green-dh.log", "green-portable-dh.log"):
    mine = gates(os.path.join(math, log))
    covered = set()
    for name, directory, select in tracks:
        ref = gates(os.path.join(proto, directory, "math", log))
        chosen = sorted(g for g in ref if select(g))
        differ = [g for g in chosen if ref[g] != mine.get(g)]
        covered |= set(chosen)
        print("%s %s: %d gates compared, %d differ %s" % (log, name, len(chosen), len(differ), differ or ""))
    print("%s: gates only in the integration: %s" % (log, " ".join(sorted(set(mine) - covered))))
