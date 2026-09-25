#!/usr/bin/env python3
"""newton-budget implementation NB-I1: the four WorldTests logs of this directory (math/green*.log, whole runs of the
implementation) against the same four logs of the base 7ba0d24 (../phase3-integration-ssf-2026-09-25/math/, same Swift
sources as e7ea3d9), gate by gate (the detail lines and the PASS/FAIL line of each gate). "Triggered" gates are those whose
base-rule census (results/c8commit-worldtests, Accelerate) has an unconverged committed island solve."""
import json, os, re
here = os.path.dirname(os.path.abspath(__file__))
base_dir = os.path.join(here, "..", "..", "phase3-integration-ssf-2026-09-25", "math")
R = os.path.join(os.environ.get("TMPDIR", "/tmp"), "balloon-v2-newton-impl", "results", "c8commit-worldtests")
def blocks(path):
    res, pending = {}, []
    for line in open(path):
        pending.append(line)
        m = re.match(r"^(PASS|FAIL) (\S+)", line)
        if m:
            res[m.group(2)] = pending
            pending = []
    return res
def triggered(gate):
    p = f"{R}/{gate}.census.ndjson"
    return os.path.exists(p) and any(any(i["stop"] == "completed" for i in json.loads(l).get("islands", [])) for l in open(p))
for name in ["green.log", "green-portable.log", "green-dh.log", "green-portable-dh.log"]:
    b, c = blocks(os.path.join(base_dir, name)), blocks(os.path.join(here, name))
    same = [g for g in b if c.get(g) == b[g]]
    diff_untrig = [g for g in b if c.get(g) != b[g] and not triggered(g)]
    diff_trig = [g for g in b if c.get(g) != b[g] and triggered(g)]
    fails = [g for g in c if c[g][-1].startswith("FAIL")]
    new = [g for g in c if g not in b]
    print(f"{name}: {sum(1 for g in c if not c[g][-1].startswith('FAIL'))}/{len(c)} PASS (FAIL {', '.join(fails) or '-'}); "
          f"base gates identical {len(same)}/{len(b)}; changed untriggered {len(diff_untrig)}{': ' + ', '.join(diff_untrig) if diff_untrig else ''}; "
          f"changed triggered {len(diff_trig)}; new gates {', '.join(new)}")
