#!/usr/bin/env python3
"""Census table of the base policy (task NB): one Markdown row per run or gate with at least one island solve.
Usage: censustable.py <label> [<label>-worldtests]   -> Markdown on stdout
Columns: committed segments; island solves (committed segments only); solves that used all 8 outers (converged at the
8th or not converged); of those, not converged (budget exhausted, committed); committed segments with such a solve;
the not-converged solves' last q = max(|d|/1e-7 m, slip/(1e-3 eps)) min / median / max; how many of them had their
last accepted step shortened (CCD, triangle or line search); failed segments (all causes, before the split mechanism)."""
import glob, json, os, statistics, sys
here = os.path.dirname(os.path.abspath(__file__))
RESULTS = os.path.join(os.environ.get("TMPDIR", "/tmp"), "balloon-v2-newton-budget", "results")
def row(path):
    seg = solves = full = ex = exseg = short = fails = 0
    q = []
    for l in open(path):
        r = json.loads(l)
        if r["kind"] == "fail":
            fails += 1
        if r["kind"] != "commit":
            continue
        seg += 1
        final = [i for i in r["islands"] if sorted(i["bodies"]) in [sorted(g) for g in r["groups"]]]
        hit = False
        for i in final:
            solves += 1
            if i["outers"] >= 8 and (i["stop"] == "completed" or i["outers"] == 8):
                full += 1
            if i["stop"] == "completed":
                ex += 1; hit = True
                q.append(i["q"][-1])
                if i["scale"][-1] is not None and i["scale"][-1] < 1.0:
                    short += 1
        exseg += hit
    return seg, solves, full, ex, exseg, q, short, fails
print("|场景|提交段|island求解|用满8次|其中未收敛（用尽预算照常提交）|含未收敛岛的段|末次q最小/中位/最大|末步被缩短|失败段（拆分前）|")
print("|---|---|---|---|---|---|---|---|---|")
tot = [0] * 8
for label in sys.argv[1:]:
    for f in sorted(glob.glob(f"{RESULTS}/{label}/*.census.ndjson")):
        name = os.path.basename(f)[:-len(".census.ndjson")]
        seg, solves, full, ex, exseg, q, short, fails = row(f)
        if solves == 0 and fails == 0:
            continue
        qs = "-" if not q else f"{min(q):.3g}/{statistics.median(q):.3g}/{max(q):.3g}"
        print(f"|{name}|{seg}|{solves}|{full}|{ex}|{exseg}|{qs}|{short}|{fails}|")
