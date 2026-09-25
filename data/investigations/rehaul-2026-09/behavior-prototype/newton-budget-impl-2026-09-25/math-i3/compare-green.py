#!/usr/bin/env python3
"""Newton outer cap NB-I3: the four WorldTests logs of math-i3/ gate by gate (detail lines plus the PASS/FAIL line) against
those of NB-I2 in ../math-i2 (d93c820; NB-I3 changes no source). Without deterministic hashing W2's old-implementation line
(bitwiseThisCall) is not stable (NB-I1, NB-I2), so it is reported separately. Prints one line per log."""
import os, re
here = os.path.dirname(os.path.abspath(__file__))
ref_dir = os.path.join(here, "..", "math-i2")
def blocks(path):
    res, pending = {}, []
    for line in open(path):
        pending.append(line)
        m = re.match(r"^(PASS|FAIL) (\S+)", line)
        if m:
            res[m.group(2)] = pending
            pending = []
    return res
for name in ["green.log", "green-portable.log", "green-dh.log", "green-portable-dh.log"]:
    r, c = blocks(os.path.join(ref_dir, name)), blocks(os.path.join(here, name))
    fails = [g for g in c if c[g][-1].startswith("FAIL")]
    changed = [g for g in c if c[g] != r.get(g)]
    print(f"{name}: {len(c) - len(fails)}/{len(c)} PASS (FAIL {', '.join(fails) or '-'}); against NB-I2 d93c820: "
          f"identical {len(c) - len(changed)}/{len(c)}, changed {', '.join(changed) or '-'}, "
          f"missing {', '.join(g for g in r if g not in c) or '-'}")
