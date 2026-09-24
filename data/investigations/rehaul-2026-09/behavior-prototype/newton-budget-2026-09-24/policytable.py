#!/usr/bin/env python3
"""Policy comparison over the 32 dynamic runs (task NB): Markdown table on stdout.
Usage: policytable.py <label> ...  (census of results/<label>, physcompare-acc.json for the deviation to ref-acc)
Columns: runs not completed; committed segments whose island solve ran out of its budget unconverged; failed segments
(each one is halved by the split mechanism); island solves beyond 8 outers that converged; largest outer count of one
island solve; worst outers of one frame (committed and failed segments) and its run; total outers over the base policy
(all runs); median over runs of the largest centroid distance to ref-acc, and the number of runs where it exceeds that
of the base policy by more than 2x; rebound-0.04-2 restitution."""
import glob, json, os, statistics, sys
here = os.path.dirname(os.path.abspath(__file__))
RESULTS = os.path.join(os.environ.get("TMPDIR", "/tmp"), "balloon-v2-newton-budget", "results")
sys.path.insert(0, here)
from census import summarize
phys = json.load(open(f"{here}/summaries/physcompare-acc.json"))
dev = {(r["label"], r["run"]): r for r in phys}
def agg(label):
    notdone = ex = fails = extconv = 0; maxo = 0; worst = (0, ""); outers = 0
    for f in sorted(glob.glob(f"{RESULTS}/{label}/*.census.ndjson")):
        run = os.path.basename(f)[:-len(".census.ndjson")]
        s = summarize(f, 1.0 / 120.0)
        log = open(f[:-len(".census.ndjson")] + ".log").read()
        notdone += "status=completed" not in log
        ex += s["exhaustedIslands"]; fails += sum(s["failedSegments"].values())
        extconv += sum(1 for l in open(f) for i in json.loads(l).get("islands", []) if i["outers"] > 8 and i["stop"] == "converged")
        maxo = max(maxo, s["maxOutersPerIslandSolve"])
        if (s["outersPerFrameMax"] or 0) > worst[0] and "rebound-0.04-8" not in run:
            worst = (s["outersPerFrameMax"], run)
        outers += s["outers"]
    return notdone, ex, fails, extconv, maxo, worst, outers
base = agg("policy-base")
print("|策略|未完成run|用尽预算照常提交的岛|失败段（拆分）|超过8次后收敛的岛|单岛最多outer|单帧最多outer（run）|outer合计/基线|对ref-acc质心偏差中位（m）|偏差超过基线2倍的run|回弹e|")
print("|---|---|---|---|---|---|---|---|---|---|---|")
for label in sys.argv[1:]:
    notdone, ex, fails, extconv, maxo, worst, outers = agg(label)
    runs = [r for (l, _), r in dev.items() if l == label]
    med = statistics.median(r["maxCentroidDiff"] for r in runs) if runs else float("nan")
    worse = sum(1 for r in runs if r["maxCentroidDiff"] > 2 * dev[("policy-base", r["run"])]["maxCentroidDiff"]) if label != "policy-base" and runs else 0
    e = dev.get((label, "rebound-0.04-2"), {}).get("arm", {}).get("restitution")
    print(f"|{label}|{notdone}|{ex}|{fails}|{extconv}|{maxo}|{worst[0]}（{worst[1]}）|{outers / base[6]:.3f}|{med:.2e}|{worse}|{e:.5f}|" if e else f"|{label}|{notdone}|{ex}|{fails}|{extconv}|{maxo}|{worst[0]}（{worst[1]}）|{outers / base[6]:.3f}|{med:.2e}|{worse}|-|")
