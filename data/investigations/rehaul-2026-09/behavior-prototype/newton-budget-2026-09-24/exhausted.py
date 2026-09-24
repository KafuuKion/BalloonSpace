#!/usr/bin/env python3
"""newton-budget 2026-09-24 (task NB, review B5): every island solve that reached the cap unconverged (budgetExhausted in
the census) in the runs of one or more labels, with its segment start, local h (in 1/960 s), split depth, outer count
and last q, followed by the committed pieces of the same run at depth > 0, so that the split depth at which it converged is
visible. Usage: exhausted.py <label> [<label> ...]
"""
import glob, json, os, sys

R = os.path.join(os.environ.get("TMPDIR", "/tmp"), "balloon-v2-newton-budget", "results")
for label in sys.argv[1:]:
    print(f"== {label}")
    total = 0
    for path in sorted(glob.glob(f"{R}/{label}/*.census.ndjson")):
        run = os.path.basename(path)[:-len(".census.ndjson")]
        hits, deepest = [], 0
        for line in open(path):
            s = json.loads(line)
            if s["kind"] not in ("commit", "fail"): continue
            if s["kind"] == "commit": deepest = max(deepest, s["depth"])
            for x in s["islands"]:
                if x["stop"] == "budgetExhausted":
                    hits.append(f"t0={s['t0']:.5f} h={s['h'] * 960:g}/960 depth={s['depth']} outers={x['outers']} q={x['q'][-1]:.3g}")
        if hits:
            total += len(hits)
            print(f"  {run}: {len(hits)} exhausted, deepest committed depth {deepest}")
            for h in hits: print(f"    {h}")
    print(f"  total {total}")
