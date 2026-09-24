#!/usr/bin/env python3
"""Compares the deterministic-hashing WorldTests logs of this integration (P3-INTEG-SSF) gate by gate with the two merged
sides (adapted from phase3-integration-bfd-2026-09-24/math/compare-green.py). Every output line is attributed to the gate
id at the line start or after PASS/FAIL; the SSF-Q67 reading lines "GS6-Q67 ..." and "GS7-Q67 ..." count as their own
entries (the gate GS6 or GS7 itself keeps its legacy reading line and its PASS line). References:
- the boundary drag integration at 53cd666 (phase3-integration-bfd-2026-09-24/math/green-dh.log and
  green-portable-dh.log, read from git at 53cd666): all 129 gates must be equal line by line;
- the SSF-Q67 batch at d3dbe8b (ssf-q67-2026-09-25/results/worldtests-green.log, Accelerate single-threaded,
  deterministic hashing, read from git at d3dbe8b): GS6-Q67 and GS7-Q67 must be equal line by line (its other 101 gates
  are reported too). That branch has no portable log, so the portable GS6-Q67 and GS7-Q67 lines are compared with the
  Accelerate lines of this integration and the difference is reported.
Prints one line per comparison."""
import os, re, subprocess
math = os.path.dirname(os.path.abspath(__file__))
proto = os.path.dirname(os.path.dirname(math))
root = subprocess.run(["git", "-C", math, "rev-parse", "--show-toplevel"], capture_output=True, text=True, check=True).stdout.strip()
rel = os.path.relpath(proto, root)
NEW = ("GS6-Q67", "GS7-Q67")

def gates(text):
    out, current = {}, None
    for line in text.split("\n"):
        m = re.match(r"^(?:PASS |FAIL )?([A-Z]+\d+[a-z]?(?:-Q67)?)(?![\w-])", line)
        if m: current = m.group(1)
        if not line or line.startswith("RESULT") or current is None: continue
        out.setdefault(current, []).append(line)
        if current in NEW: current = current.split("-")[0]
    return out

def show(commit, path):
    return subprocess.run(["git", "-C", root, "show", "%s:%s/%s" % (commit, rel, path)], capture_output=True, text=True, check=True).stdout

def order(g):
    return (re.sub(r"\d.*", "", g), int(re.sub(r"\D", "", g.split("-")[0]) or 0), g)

for log in ("green-dh.log", "green-portable-dh.log"):
    mine = gates(open(os.path.join(math, log)).read())
    base = gates(show("53cd666", "phase3-integration-bfd-2026-09-24/math/" + log))
    differ = [g for g in base if base[g] != mine.get(g)]
    print("%s BFD integration 53cd666: %d gates compared, %d differ %s" % (log, len(base), len(differ), differ or ""))
    extra = sorted(set(mine) - set(base), key=order)
    print("%s: entries only in this integration: %s" % (log, " ".join(extra)))
    if log == "green-dh.log":
        ssf = gates(show("d3dbe8b", "ssf-q67-2026-09-25/results/worldtests-green.log"))
        for label, keys in (("new entries", [g for g in NEW]), ("other gates", [g for g in ssf if g not in NEW])):
            differ = [g for g in keys if ssf.get(g) != mine.get(g)]
            print("%s SSF-Q67 d3dbe8b %s: %d compared, %d differ %s" % (log, label, len(keys), len(differ), differ or ""))
    else:
        accel = gates(open(os.path.join(math, "green-dh.log")).read())
        for g in NEW:
            a, p = accel.get(g), mine.get(g)
            print("%s %s vs this integration's green-dh.log: %s" % (log, g, "equal" if a == p else "differ"))
            if a != p and a and p:
                for x, y in zip(a, p):
                    if x != y:
                        fx, fy = x.split(), y.split()
                        print("  " + " ".join("%s->%s" % (u, v) for u, v in zip(fx, fy) if u != v))
