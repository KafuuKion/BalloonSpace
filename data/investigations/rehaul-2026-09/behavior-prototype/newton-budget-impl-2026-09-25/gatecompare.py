#!/usr/bin/env python3
"""newton-budget implementation NB-I1: per-gate comparison of WorldTests outputs with the base (from
../newton-budget-2026-09-24/gatecompare.py; the base and the trigger census change).
Usage: gatecompare.py <label> [...]
- base output: ../phase3-integration-ssf-2026-09-25/math/green-dh.log (7ba0d24's sources, the whole run, Accelerate,
  deterministic hashing; the NB-I1 base point, same Swift sources as e7ea3d9);
- "triggered": the base-rule census of that gate (label c8commit: the implementation with cap 8 and commitAtCap, i.e.
  budget 8 committed as before) has an island solve that used 8 outers without converging (stop "completed");
- for every label, math/green-<label>.log (one gate at a time, run-set.sh) is compared gate by gate with the base lines.
Gates the base does not have (NB1-NB5) are listed apart."""
import json, os, re, sys
here = os.path.dirname(os.path.abspath(__file__))
RESULTS = os.path.join(os.environ.get("TMPDIR", "/tmp"), "balloon-v2-newton-impl", "results")
def blocks(path):
    res, pending = {}, []
    for line in open(path):
        m = re.match(r"^(PASS|FAIL) (\S+)", line)
        pending.append(line)
        if m:
            res[m.group(2)] = pending
            pending = []
    return res
def triggered(gate):
    p = f"{RESULTS}/c8commit-worldtests/{gate}.census.ndjson"
    if not os.path.exists(p):
        return False
    for l in open(p):
        r = json.loads(l)
        if any(i["stop"] == "completed" for i in r.get("islands", [])):
            return True
    return False
base = blocks(f"{here}/../phase3-integration-ssf-2026-09-25/math/green-dh.log")
trig = sorted(g for g in base if triggered(g))
print(f"base gates {len(base)}, triggered {len(trig)}: {', '.join(trig)}")
for label in sys.argv[1:]:
    other = blocks(f"{here}/math/green-{label}.log")
    rows = {"untriggered identical": [], "untriggered DIFFERENT": [], "triggered identical": [], "triggered changed, PASS": [], "triggered FAIL": []}
    for gate, lines in base.items():
        t = gate in trig
        got = other.get(gate)
        same = got == lines
        failed = got is None or got[-1].startswith("FAIL")
        if not t:
            rows["untriggered identical" if same else "untriggered DIFFERENT"].append(gate + ("" if same else (" (FAIL)" if failed else " (PASS, changed)")))
        else:
            rows["triggered identical" if same else ("triggered FAIL" if failed else "triggered changed, PASS")].append(gate)
    new = [g + (" FAIL" if other[g][-1].startswith("FAIL") else " PASS") for g in other if g not in base]
    passes = sum(1 for g in other if not other[g][-1].startswith("FAIL"))
    print(f"== {label}: {passes}/{len(other)} PASS")
    for k, v in rows.items():
        print(f"  {k}: {len(v)}" + (": " + ", ".join(v) if v and k != "untriggered identical" else ""))
    print(f"  gates not in the base: {', '.join(new)}")
