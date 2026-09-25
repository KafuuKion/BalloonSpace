#!/usr/bin/env python3
"""Newton outer cap, full red run P3-NEWTON-RED: the four WorldTests logs of math-i3/ gate by gate (detail lines plus the
PASS/FAIL line) against those of the review fixes N1-N3 in ../math-rv (3e47e61; the later commits change no Swift source).
Without deterministic hashing W2's old-implementation line (bitwiseThisCall, baseRel) is not stable (NB-I1, NB-I2), so it
is reported separately. Prints one line per log."""
import os, re
here = os.path.dirname(os.path.abspath(__file__))
ref_dir = os.path.join(here, "..", "math-rv")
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
    return [re.sub(r" (bitwiseThisCall|baseRel)=\S+", "", l) for l in lines]
for name in ["green.log", "green-portable.log", "green-dh.log", "green-portable-dh.log"]:
    r, c = blocks(os.path.join(ref_dir, name)), blocks(os.path.join(here, name))
    fails = [g for g in c if c[g][-1].startswith("FAIL")]
    changed = [g for g in c if c[g] != r.get(g)]
    unstable = [g for g in changed if g == "W2" and "-dh" not in name and w2(c[g]) == w2(r[g])]
    print(f"{name}: {len(c) - len(fails)}/{len(c)} PASS (FAIL {', '.join(fails) or '-'}); against the review fixes 3e47e61: "
          f"identical {len(c) - len(changed)}/{len(c)}, changed {', '.join(g for g in changed if g not in unstable) or '-'}"
          f"{' (and W2 bitwiseThisCall only, not stable without deterministic hashing)' if unstable else ''}, "
          f"missing {', '.join(g for g in r if g not in c) or '-'}")
