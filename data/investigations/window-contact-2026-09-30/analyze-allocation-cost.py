#!/usr/bin/env python3
"""Recompute allocation-cost comparisons from raw one-ball and four-ball NDJSON."""
from __future__ import annotations
import hashlib, json, math, statistics
from pathlib import Path
HERE = Path(__file__).resolve().parent
ONE_BASE = HERE / "current-local-curvature-precision/bunny-ground-angle90-036-frame40.ndjson"
ONE_CANDIDATE = HERE / "current-allocation-cost/bunny-ground-angle90-036-frame40.ndjson"
FOUR_BASE = HERE / "four-ball-collision/build4-valid-settings/grab-chain-12-frames-0.36mps.ndjson"
FOUR_CANDIDATE = HERE / "four-ball-collision/allocation-cost/grab-chain-12-frames-0.36mps.ndjson"
OUTPUT = HERE / "current-allocation-cost/comparison-summary.json"

def read(path: Path):
    return [json.loads(line) for line in path.read_text().splitlines() if line.strip()]
def sha(path: Path): return hashlib.sha256(path.read_bytes()).hexdigest()
def max_boundary_diff(a, b):
    return max(max(math.dist(p, q) for p, q in zip(x["boundary"], y["boundary"])) for x, y in zip(a, b))
def rows_by_kind(rows, kind): return [r for r in rows if r.get("kind") == kind]
def metrics_1ball(path):
    rows = read(path); frames = rows_by_kind(rows, "frame")
    vals = [r["dateWallSeconds"] for r in frames]
    return rows, frames, {"frameCount":len(frames),"complete":rows[-1].get("kind")=="complete","stepWallTimeSumSeconds":sum(vals),"stepWallTimeMedianSeconds":statistics.median(vals),"stepWallTimeMaximumSeconds":max(vals),"maximumFrame":frames[vals.index(max(vals))]["frame"],"failureCount":len(rows_by_kind(rows,"failure")),"totalSplitCount":sum(r["splitCount"] for r in frames),"totalFrozenIslands":sum(r["frozenIslands"] for r in frames),"totalDeferrals":sum(r["deferrals"] for r in frames)}
def metrics_4ball(path):
    rows=read(path); frames=rows_by_kind(rows,"frame"); vals=[r["wallMilliseconds"] for r in frames]
    by_phase={}
    for phase in sorted({r["phase"] for r in frames}):
        rs=[r for r in frames if r["phase"]==phase]; ts=[r["wallMilliseconds"] for r in rs]
        by_phase[phase]={"count":len(rs),"sumWallMilliseconds":sum(ts),"medianWallMilliseconds":statistics.median(ts),"maxWallMilliseconds":max(ts)}
    complete=next((r for r in rows if r.get("kind")=="complete"),{})
    release=next((r for r in rows if r.get("kind")=="releaseState"),{})
    return rows,frames,{"frameCount":len(frames),"sumFacadeStepWallMilliseconds":sum(vals),"medianFacadeStepWallMilliseconds":statistics.median(vals),"maximumFacadeStepWallMilliseconds":max(vals),"peakFramePhase":frames[vals.index(max(vals))]["phase"],"peakFrameIndex":frames[vals.index(max(vals))]["index"],"byPhase":by_phase,"firstNonzeroCrossRowFrame":next(({"phase":r["phase"],"index":r["index"],"activeCrossContactRows":r["activeCrossContactRows"]} for r in frames if r["activeCrossContactRows"]>0),None),"maximumCrossContactRows":max(r["activeCrossContactRows"] for r in frames),"maximumSolvedIslandBodyCount":max(r["maximumSolvedIslandBodyCount"] for r in frames),"rejectedFrameObserved":complete.get("rejectedFrameObserved"),"allGrabbedFlagsCleared":release.get("allGrabbedFlagsCleared"),"releaseStateRejectedBefore":release.get("rejectedBeforeRelease"),"maxSplitCount":max(r["splitCount"] for r in frames),"maxFrozenIslands":max(r["frozenIslands"] for r in frames),"maxDeferrals":max(r["deferrals"] for r in frames)}

def main():
    one_a, one_af, one_am=metrics_1ball(ONE_BASE); one_b, one_bf, one_bm=metrics_1ball(ONE_CANDIDATE)
    four_a, four_af, four_am=metrics_4ball(FOUR_BASE); four_b, four_bf, four_bm=metrics_4ball(FOUR_CANDIDATE)
    one_state_keys=("worldTime","windowPairReading","splitCount","frozenIslands","deferrals","admittedWindows")
    one_diffs={k:[i+1 for i,(a,b) in enumerate(zip(one_af,one_bf)) if a.get(k)!=b.get(k)] for k in one_state_keys}
    four_state_keys=("worldTime","advancedTime","activeCrossContactRows","splitCount","frozenIslands","deferrals","maximumSolvedIslandBodyCount","islandSolveCount","pairs")
    four_diffs={k:[{"phase":a["phase"],"index":a["index"]} for a,b in zip(four_af,four_bf) if a.get(k)!=b.get(k)] for k in four_state_keys}
    body_diffs=[]
    for a,b in zip(four_af,four_bf):
        for ba,bb in zip(a["bodies"],b["bodies"]): body_diffs.append(max_boundary_diff([ba],[bb]))
    report={
      "method":"All displayed comparisons recomputed from raw NDJSON; earlier summary JSON not used as the source of result values.",
      "timingSemantics":{"oneBall":"Per-frame Date wall interval begins immediately before scene.step and is read after step plus Frame/body/near-band metric extraction; JSON serialization, file write and synchronize happen afterward and are excluded. Wall time, not CPU time.","fourBall":"Per-frame monotonic DispatchTime interval around facade.step only; writing the returned frame record happens after the stop timestamp. Wall time, not CPU time."},
      "oneBallStrongPressure":{"baselineSource":str(ONE_BASE.relative_to(HERE)),"baselineSHA256":sha(ONE_BASE),"candidateSource":str(ONE_CANDIDATE.relative_to(HERE)),"candidateSHA256":sha(ONE_CANDIDATE),"baseline":one_am,"allocationCandidate":one_bm,"candidateReductionPercent":100*(1-one_bm["stepWallTimeSumSeconds"]/one_am["stepWallTimeSumSeconds"]),"maxBoundaryPointDifferenceMeters":max_boundary_diff(one_af,one_bf),"stateDifferencesByFrame":one_diffs},
      "fourBallCollision":{"baselineSource":str(FOUR_BASE.relative_to(HERE)),"baselineSHA256":sha(FOUR_BASE),"candidateSource":str(FOUR_CANDIDATE.relative_to(HERE)),"candidateSHA256":sha(FOUR_CANDIDATE),"baseline":four_am,"allocationCandidate":four_bm,"candidateReductionPercent":100*(1-four_bm["sumFacadeStepWallMilliseconds"]/four_am["sumFacadeStepWallMilliseconds"]),"maxBoundaryPointDifferenceMeters":max(body_diffs),"stateDifferencesByFrame":four_diffs,"admittedPairInterpretation":"Pair entries describe admission; aggregate cross-contact rows prove some inter-body contact but do not identify the actual force-bearing pair."},
      "limits":["These are fixed synthetic pressure scenes using real mesh assets, not native user-trajectory replay.","Step/facade times are wall durations around simulation work, not process CPU time and not GUI frame rate.","Lower synthetic step time does not establish native interaction latency, 60fps motion, or release acceptance."]
    }
    OUTPUT.write_text(json.dumps(report,ensure_ascii=False,indent=2)+"\n")
    print(json.dumps(report,ensure_ascii=False,indent=2))
if __name__=="__main__": main()
