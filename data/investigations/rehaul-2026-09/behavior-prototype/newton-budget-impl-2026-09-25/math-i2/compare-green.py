#!/usr/bin/env python3
"""newton-budget implementation NB-I2: the four WorldTests logs of math-i2/ (whole runs after NB-I2) gate by gate (detail
lines plus the PASS/FAIL line) against (a) the same four logs of the base 7ba0d24 (../../phase3-integration-ssf-2026-09-25/math/)
and (b) those of NB-I1 d17857b (../math/). "Triggered" gates are those whose base-rule census (results/c8commit-worldtests,
Accelerate, NB-I1) has an unconverged committed island solve. With --values it prints, for every gate that differs from
the base in green-dh.log, the base and the NB-I2 detail lines (the record of the new values)."""
import json, os, re, sys
here = os.path.dirname(os.path.abspath(__file__))
base_dir = os.path.join(here, "..", "..", "phase3-integration-ssf-2026-09-25", "math")
i1_dir = os.path.join(here, "..", "math")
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
names = ["green.log", "green-portable.log", "green-dh.log", "green-portable-dh.log"]
if "--values" in sys.argv:
    b, c = blocks(os.path.join(base_dir, "green-dh.log")), blocks(os.path.join(here, "green-dh.log"))
    for g in c:
        if c.get(g) == b.get(g): continue
        print(f"== {g} ({'new' if g not in b else 'triggered' if triggered(g) else 'untriggered'})")
        for line in b.get(g, []): print("  7ba0d24: " + line.rstrip())
        for line in c[g]: print("  NB-I2:   " + line.rstrip())
    gone = [g for g in b if g not in c]
    print("removed gates: " + (", ".join(gone) or "-"))
    sys.exit(0)
for name in names:
    b, i1, c = blocks(os.path.join(base_dir, name)), blocks(os.path.join(i1_dir, name)), blocks(os.path.join(here, name))
    fails = [g for g in c if c[g][-1].startswith("FAIL")]
    common = [g for g in b if g in c]
    same = [g for g in common if c[g] == b[g]]
    diff_untrig = [g for g in common if c[g] != b[g] and not triggered(g)]
    diff_trig = [g for g in common if c[g] != b[g] and triggered(g)]
    gone = [g for g in b if g not in c]
    new = [g for g in c if g not in b]
    vs_i1 = [g for g in c if c.get(g) != i1.get(g)]
    untrig = [g for g in b if not triggered(g)]
    same_trig = [g for g in b if triggered(g) and c.get(g) == b[g]]
    print(f"{name}: {sum(1 for g in c if not c[g][-1].startswith('FAIL'))}/{len(c)} PASS (FAIL {', '.join(fails) or '-'}); "
          f"against 7ba0d24: identical {len(same)}/{len(common)} common gates, changed untriggered {len(diff_untrig)}"
          f"{': ' + ', '.join(diff_untrig) if diff_untrig else ''}, changed triggered {len(diff_trig)} ({', '.join(diff_trig)}), "
          f"untriggered identical {sum(1 for g in untrig if c.get(g) == b[g])}/{len(untrig)}, triggered identical {', '.join(same_trig) or '-'}, "
          f"removed {', '.join(gone) or '-'}, new {', '.join(new) or '-'}; against NB-I1 d17857b: changed {', '.join(vs_i1) or '-'}")
