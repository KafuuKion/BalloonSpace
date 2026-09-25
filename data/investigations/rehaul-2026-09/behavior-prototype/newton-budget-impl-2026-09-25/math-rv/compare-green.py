#!/usr/bin/env python3
"""Newton outer cap, review fixes N1-N3: the four WorldTests logs of math-rv/ gate by gate (detail lines plus the PASS/FAIL
line) against those of NB-I2 in ../math-i2 (d93c820; NB-I3 changed no source). Expected: W23 changes only by the new
exhaustedDepths field, NB4 only by the new mergeChain reading, NB6 is new; every other gate identical. Without
deterministic hashing W2's old-implementation line (bitwiseThisCall) is not stable (NB-I1, NB-I2). Prints one line per
log, and with --diff the changed lines."""
import os, re, sys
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
def normalized(gate, lines):
    # The only intended changes of the review fixes: W23's new field and NB4's new fixture reading.
    if gate == "W23": return [l.replace(" exhaustedDepths=[]", "") for l in lines]
    if gate == "NB4": return [re.sub(r" mergeChain\[.*\]$", "", l.rstrip("\n")) + "\n" if l.startswith("NB4 ") else l for l in lines]
    # W2's bitwiseThisCall (and with it baseRel) of the old-implementation line is not stable without deterministic
    # hashing (NB-I1, NB-I2); compare the line without these fields.
    if gate == "W2": return [re.sub(r" (bitwiseThisCall|baseRel)=\S+", "", l) for l in lines]
    return lines
for name in ["green.log", "green-portable.log", "green-dh.log", "green-portable-dh.log"]:
    r, c = blocks(os.path.join(ref_dir, name)), blocks(os.path.join(here, name))
    fails = [g for g in c if c[g][-1].startswith("FAIL")]
    changed = [g for g in c if g in r and c[g] != r[g]]
    unexpected = [g for g in changed if normalized(g, c[g]) != normalized(g, r[g]) or (g == "W2" and "-dh" in name)]
    print(f"{name}: {len(c) - len(fails)}/{len(c)} PASS (FAIL {', '.join(fails) or '-'}); against NB-I2 d93c820: "
          f"identical {len(c) - len(changed) - len([g for g in c if g not in r])}/{len(c)}, changed {', '.join(changed) or '-'} "
          f"(beyond the intended fields: {', '.join(unexpected) or '-'}), new {', '.join(g for g in c if g not in r) or '-'}, "
          f"missing {', '.join(g for g in r if g not in c) or '-'}")
    if "--diff" in sys.argv:
        for g in unexpected:
            for a, b in zip(r[g], c[g]):
                if a != b: print(f"  {g}\n    -{a.rstrip()}\n    +{b.rstrip()}")
