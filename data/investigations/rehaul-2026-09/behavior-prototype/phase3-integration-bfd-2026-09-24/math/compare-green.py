#!/usr/bin/env python3
"""Compares the deterministic-hashing WorldTests logs of this integration with those of the two merged branches, gate by
gate (copied from phase3-integration-acd-2026-09-24/math/compare-green.py): every output line of a gate (its reading lines
and its PASS line) is attributed to the gate id at the line start or after PASS/FAIL, and the lines of each gate of a
branch log must equal this integration's lines of that gate. References: the ACD integration (W1-W67, G, C, GS; its
portable deterministic-hashing log stopped at d22b81e, before its review fixes of W62, W64 and W67, so those three are
compared with its portable log at 479169a, whose lines of these gates carry no hash) and the boundary drag branch (W1-W51,
G, BM). Prints one line per log pair."""
import os, re, subprocess
math = os.path.dirname(os.path.abspath(__file__))
proto = os.path.dirname(os.path.dirname(math))
# Follow-up branch (2026-09-25): W67 (e) appends its piece-by-piece readings " perPiece32: ..." to the carried entry; the
# lines are compared without that addition. The integration's own logs at 9e3bfd4 are a third reference (W72 changes
# with the orientation rebase on the gas mass, W73 is new).
ADDED = re.compile(r" perPiece32: [^|]*$")

def gates(path, text=None):
    out, current = {}, None
    for line in (open(path).read() if text is None else text).split("\n"):
        line = ADDED.sub("", line)
        m = re.match(r"^(?:PASS |FAIL )?([A-Z]+\d+[a-z]?)\b", line)
        if m: current = m.group(1)
        if not line or line.startswith("RESULT") or current is None: continue
        out.setdefault(current, []).append(line)
    return out

acd = os.path.join(proto, "phase3-integration-acd-2026-09-24", "math")
bfd = os.path.join(proto, "boundary-drag-impl-2026-09-24", "math")
for log in ("green-dh.log", "green-portable-dh.log"):
    mine = gates(os.path.join(math, log))
    covered = set()
    refs = [("ACD", gates(os.path.join(acd, log)), None), ("BFD", gates(os.path.join(bfd, log)), None)]
    if log == "green-portable-dh.log":
        stale = {"W62", "W64", "W67"}
        refs[0] = ("ACD", {g: v for g, v in refs[0][1].items() if g not in stale}, None)
        refs.append(("ACD portable 479169a (W62 W64 W67)", {g: v for g, v in gates(os.path.join(acd, "green-portable.log")).items() if g in stale}, None))
    base = subprocess.run(["git", "-C", math, "show", "9e3bfd4:./" + log], capture_output=True, text=True, check=True).stdout
    refs.append(("BFD integration 9e3bfd4", gates(None, base), None))
    for name, ref, _ in refs:
        differ = [g for g in ref if ref[g] != mine.get(g)]
        covered |= set(ref)
        print("%s %s: %d gates compared, %d differ %s" % (log, name, len(ref), len(differ), differ or ""))
    print("%s: gates only in this integration: %s" % (log, " ".join(sorted(set(mine) - covered, key=lambda g: (re.sub(r"\d.*", "", g), int(re.sub(r"\D", "", g) or 0))))))
