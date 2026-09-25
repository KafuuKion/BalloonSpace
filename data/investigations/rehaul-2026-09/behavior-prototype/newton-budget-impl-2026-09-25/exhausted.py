#!/usr/bin/env python3
"""newton-budget implementation NB-I1 (from ../newton-budget-2026-09-24/exhausted.py): every island solve that reached the
cap unconverged (stop outerBudgetExhausted) in the census files of one or more labels, with its segment start, local h
(in 1/960 s), split depth, outer count and last q, the deepest committed depth of the run, and the decision-16 check:
a run "needs depth 3" when an exhausted solve fails a piece at depth >= 2 (its halves are at depth 3, the last data
level, or it is at depth 3 and the run stops). Usage: exhausted.py <label> [<label> ...]  (results/<label>/*.census.ndjson)
"""
import glob, json, os, sys

R = os.path.join(os.environ.get("TMPDIR", "/tmp"), "balloon-v2-newton-impl", "results")
for label in sys.argv[1:]:
    print(f"== {label}")
    total, deep_runs = 0, []
    for path in sorted(glob.glob(f"{R}/{label}/*.census.ndjson")):
        run = os.path.basename(path)[:-len(".census.ndjson")]
        hits, deepest, deep = [], 0, False
        for line in open(path):
            s = json.loads(line)
            if s["kind"] not in ("commit", "fail"): continue
            if s["kind"] == "commit": deepest = max(deepest, s["depth"])
            for x in s["islands"]:
                if x["stop"] == "outerBudgetExhausted":
                    q = [v for v in x["q"] if v is not None]
                    hits.append(f"t0={s['t0']:.5f} h={s['h'] * 960:g}/960 depth={s['depth']} bodies={x['bodies']} outers={x['outers']} q={(format(q[-1], ".3g") if q else "n/a (diagnostics off)")}")
                    if s["depth"] >= 2: deep = True
        if hits:
            total += len(hits)
            if deep: deep_runs.append(run)
            print(f"  {run}: {len(hits)} exhausted, deepest committed depth {deepest}" + ("  NEEDS DEPTH 3" if deep else ""))
            for h in hits: print(f"    {h}")
    print(f"  total {total}; runs whose exhausted solves reach depth 3: {', '.join(deep_runs) or 'none'}")
