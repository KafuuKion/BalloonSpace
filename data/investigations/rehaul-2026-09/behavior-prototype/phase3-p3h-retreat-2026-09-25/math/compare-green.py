#!/usr/bin/env python3
"""P3-H: the four WorldTests logs here gate by gate (detail lines plus the PASS/FAIL line) against those of the Newton cap's
review fixes in ../../newton-budget-impl-2026-09-25/math-rv (3e47e61, the base 3340018 changes no Swift source after it):
the 134 gates there must be identical (without deterministic hashing W2's legacy-oracle fields bitwiseThisCall, baseRel,
legacyRowOrdersOver40, legacyEnergyBitPatterns and currentDistinct follow the process hash seed and are reported apart),
and the 12 P3-H gates (11 plus HF1 of the independent review) must be present and PASS. Prints one line per log."""
import os, re
here = os.path.dirname(os.path.abspath(__file__))
ref_dir = os.path.join(here, "..", "..", "newton-budget-impl-2026-09-25", "math-rv")
new_gates = ["H2", "HD1", "HD2", "HD3", "HD4", "HD5", "HD6", "C13", "C14", "C15", "C16", "HF1"]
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
    print(f"{name}: {len(c) - len(fails)}/{len(c)} PASS (FAIL {', '.join(fails) or '-'}); the {len(r)} gates of 3e47e61: "
          f"identical {len(old) - len(changed)}/{len(old)}, changed {', '.join(g for g in changed if g not in unstable) or '-'}"
          f"{' (and W2 hash-seeded legacy-oracle fields only, not stable without deterministic hashing)' if unstable else ''}, "
          f"missing {', '.join(g for g in r if g not in c) or '-'}; added {' '.join(added)}"
          f"{'' if added == new_gates else ' CHECK FAILED (expected ' + ' '.join(new_gates) + ')'}")
