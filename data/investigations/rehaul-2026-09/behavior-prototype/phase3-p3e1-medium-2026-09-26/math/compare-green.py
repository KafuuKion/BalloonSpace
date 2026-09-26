#!/usr/bin/env python3
"""P3-E1 (environment medium, per-particle masses): the four WorldTests logs here gate by gate (detail lines plus the
PASS/FAIL line) against those of the P3-H follow-up's review (base 488bad3, the logs in ../../phase3-p3h-hold-2026-09-25/math):
the 148 gates there must be identical (without deterministic hashing W2's legacy-oracle fields follow the process hash
seed and are reported apart), and the nine P3-E1 gates are added and must PASS. Prints one line per log. The copied
docstring of the P3-H follow-up follows.
P3-H follow-up (rigid-mode hold): copy of ../../phase3-p3h-retreat-2026-09-25/math/compare-green.py ..."""
import os, re
here = os.path.dirname(os.path.abspath(__file__))
ref_dir = os.path.join(here, "..", "..", "phase3-p3h-hold-2026-09-25", "math")
new_gates = ["E1", "E2", "E3", "E4", "E5", "ED1", "EM1", "EM2", "EM3"]
def blocks(path):
    res, pending = {}, []
    for line in open(path):
        pending.append(line)
        m = re.match(r"^(PASS|FAIL) (\S+)", line)
        if m:
            res[m.group(2)] = pending
            pending = []
    return res
def w2(lines):
    return [re.sub(r" (bitwiseThisCall|baseRel|legacyRowOrdersOver40|legacyEnergyBitPatterns|currentDistinct)=\S+", "", l) for l in lines]
for name in ["green.log", "green-portable.log", "green-dh.log", "green-portable-dh.log"]:
    path = os.path.join(here, name)
    if not os.path.exists(path):
        print(f"{name}: missing"); continue
    r, c = blocks(os.path.join(ref_dir, name)), blocks(path)
    fails = [g for g in c if c[g][-1].startswith("FAIL")]
    old = [g for g in c if g in r]
    changed = [g for g in old if c[g] != r[g]]
    unstable = [g for g in changed if g == "W2" and "-dh" not in name and w2(c[g]) == w2(r[g])]
    added = [g for g in c if g not in r]
    print(f"{name}: {len(c) - len(fails)}/{len(c)} PASS (FAIL {', '.join(fails) or '-'}); the {len(r)} gates of base 488bad3 (P3-H follow-up logs): "
          f"identical {len(old) - len(changed)}/{len(old)}, changed {', '.join(g for g in changed if g not in unstable) or '-'}"
          f"{' (and W2 hash-seeded legacy-oracle fields only, not stable without deterministic hashing)' if unstable else ''}, "
          f"missing {', '.join(g for g in r if g not in c) or '-'}; added {' '.join(added)}"
          f"{'' if added == new_gates else ' CHECK FAILED (expected ' + ' '.join(new_gates) + ')'}")
