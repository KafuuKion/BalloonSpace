#!/usr/bin/env python3
"""Per-gate comparison of a policy's WorldTests output with the base policy (task NB).
Usage: gatecompare.py <label> [...]: for every gate of math/green-policy-base.log, whether the base census of that gate
(results/policy-base-worldtests/<gate>.census.ndjson) has an island solve that ran out of the outer budget 8 without
converging ("triggered"), and whether the gate's output lines under <label> (math/green-<label>.log) are identical to
the base lines. The policy is required to leave every untriggered gate line for line identical."""
import json, os, re, sys
here = os.path.dirname(os.path.abspath(__file__))
RESULTS = os.path.join(os.environ.get("TMPDIR", "/tmp"), "balloon-v2-newton-budget", "results")
def gates(path):
    out, cur = {}, None
    for line in open(path):
        m = re.match(r"^(PASS|FAIL) (\S+)", line)
        if m:
            out.setdefault(m.group(2), []).append(line)
            cur = None
        else:
            # detail lines precede their PASS/FAIL line; attach to the next gate
            out.setdefault("_pending", []).append(line)
    return out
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
    p = f"{RESULTS}/policy-base-worldtests/{gate}.census.ndjson"
    if not os.path.exists(p):
        return False
    for l in open(p):
        r = json.loads(l)
        for i in r.get("islands", []):
            if i["stop"] == "completed":
                return True
    return False
base = blocks(f"{here}/math/green-policy-base.log")
for label in sys.argv[1:]:
    other = blocks(f"{here}/math/green-{label}.log")
    rows = {"untriggered identical": [], "untriggered DIFFERENT": [], "triggered identical": [], "triggered different": []}
    for gate, lines in base.items():
        t = triggered(gate)
        same = other.get(gate) == lines
        key = ("triggered " if t else "untriggered ") + ("identical" if same else ("different" if t else "DIFFERENT"))
        rows[key].append(gate + ("" if same else (" (FAIL)" if other.get(gate, [""])[-1].startswith("FAIL") else " (PASS, changed)")))
    print(f"== {label}")
    for k, v in rows.items():
        print(f"  {k}: {len(v)}" + (": " + ", ".join(v) if v and "identical" not in k or (v and k.startswith("triggered identical")) else ""))
