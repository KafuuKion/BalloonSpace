#!/usr/bin/env python3
"""Recompute frozen-damping pressure comparisons from raw NDJSON and provenance."""
from __future__ import annotations
import hashlib, json, math, statistics
from pathlib import Path
HERE=Path(__file__).resolve().parent
PAIRS={
 "singleBallStrongPressure":(
  HERE/"current-allocation-cost/bunny-ground-angle90-036-frame40.ndjson",
  HERE/"current-frozen-damping/bunny-ground-angle90-036-frame40.ndjson",
 ),
 "fourBallCollision":(
  HERE/"four-ball-collision/allocation-cost/grab-chain-12-frames-0.36mps.ndjson",
  HERE/"four-ball-collision/frozen-damping/grab-chain-12-frames-0.36mps.ndjson",
 ),
}
OUTPUT=HERE/"current-frozen-damping/comparison-summary.json"
def read(p): return [json.loads(x) for x in p.read_text().splitlines() if x.strip()]
def sha(p): return hashlib.sha256(p.read_bytes()).hexdigest()
def frames(rows): return [x for x in rows if x.get("kind")=="frame"]
def boundary_diff(a,b): return max(math.dist(x,y) for x,y in zip(a["boundary"],b["boundary"]))
def metric_single(path):
 rows=read(path); fs=frames(rows); ts=[x["dateWallSeconds"] for x in fs]
 return rows,fs,{"frames":len(fs),"complete":rows[-1].get("kind")=="complete","failures":sum(x.get("kind")=="failure" for x in rows),"stepWallSecondsSum":sum(ts),"stepWallSecondsMedian":statistics.median(ts),"stepWallSecondsMax":max(ts),"maxFrame":fs[ts.index(max(ts))]["frame"],"totalSplitCount":sum(x["splitCount"] for x in fs),"totalFrozenIslands":sum(x["frozenIslands"] for x in fs),"totalDeferrals":sum(x["deferrals"] for x in fs)}
def metric_four(path):
 rows=read(path); fs=frames(rows); ts=[x["wallMilliseconds"] for x in fs]; phases={}
 for phase in sorted({x["phase"] for x in fs}):
  group=[x for x in fs if x["phase"]==phase]; v=[x["wallMilliseconds"] for x in group]
  phases[phase]={"frames":len(group),"stepWallMsSum":sum(v),"stepWallMsMedian":statistics.median(v),"stepWallMsMax":max(v)}
 release=next((x for x in rows if x.get("kind")=="releaseState"),{})
 complete=next((x for x in rows if x.get("kind")=="complete"),{})
 return rows,fs,{"frames":len(fs),"facadeStepWallMsSum":sum(ts),"facadeStepWallMsMedian":statistics.median(ts),"facadeStepWallMsMax":max(ts),"maxFramePhase":fs[ts.index(max(ts))]["phase"],"maxFrameIndex":fs[ts.index(max(ts))]["index"],"phases":phases,"firstNonzeroCrossRow":next(({"phase":x["phase"],"index":x["index"],"rows":x["activeCrossContactRows"]} for x in fs if x["activeCrossContactRows"]>0),None),"maxCrossRows":max(x["activeCrossContactRows"] for x in fs),"maxSolvedIslandBodies":max(x["maximumSolvedIslandBodyCount"] for x in fs),"allGrabbedFlagsCleared":release.get("allGrabbedFlagsCleared"),"rejectedBeforeRelease":release.get("rejectedBeforeRelease"),"rejectedFrameObserved":complete.get("rejectedFrameObserved"),"maxSplit":max(x["splitCount"] for x in fs),"maxFrozen":max(x["frozenIslands"] for x in fs),"maxDeferrals":max(x["deferrals"] for x in fs)}

def main():
 report={"method":"Recomputed only from source NDJSON plus recorded object provenance; no earlier summary JSON used for result values.","timingSemantics":{"singleBall":"Date wall interval around scene.step plus frame/body/near-band extraction; JSON serialization and file write occur after timer and are excluded.","fourBall":"Monotonic wall interval around facade.step only; writing the frame record follows the stop timestamp."},"comparisons":{}}
 for label,(base,candidate) in PAIRS.items():
  fn=metric_single if label=="singleBallStrongPressure" else metric_four
  ar,af,am=fn(base); br,bf,bm=fn(candidate)
  if label=="singleBallStrongPressure":
   keys=("worldTime","windowPairReading","splitCount","frozenIslands","deferrals","admittedWindows")
   diffs={k:[i+1 for i,(x,y) in enumerate(zip(af,bf)) if x.get(k)!=y.get(k)] for k in keys}
   point=max(boundary_diff(x,y) for x,y in zip(af,bf))
   percent=100*(1-bm["stepWallSecondsSum"]/am["stepWallSecondsSum"])
   delta=am["stepWallSecondsSum"]-bm["stepWallSecondsSum"]
  else:
   keys=("worldTime","advancedTime","activeCrossContactRows","splitCount","frozenIslands","deferrals","maximumSolvedIslandBodyCount","islandSolveCount","pairs")
   diffs={k:[{"phase":x["phase"],"index":x["index"]} for x,y in zip(af,bf) if x.get(k)!=y.get(k)] for k in keys}
   point=max(boundary_diff(xb,yb) for x,y in zip(af,bf) for xb,yb in zip(x["bodies"],y["bodies"]))
   percent=100*(1-bm["facadeStepWallMsSum"]/am["facadeStepWallMsSum"])
   delta=am["facadeStepWallMsSum"]-bm["facadeStepWallMsSum"]
  report["comparisons"][label]={"baselineFile":str(base.relative_to(HERE)),"baselineSHA256":sha(base),"candidateFile":str(candidate.relative_to(HERE)),"candidateSHA256":sha(candidate),"baseline":am,"candidate":bm,"reductionPercent":percent,"sumReduction":delta,"maxBoundaryPointDifferenceMeters":point,"stateDifferences":diffs}
 prov=read(HERE/"four-ball-collision/frozen-damping/object-source-provenance.json") if False else json.loads((HERE/"four-ball-collision/frozen-damping/object-source-provenance.json").read_text())
 report["fourBallObjectSourceProvenance"]={"objectSetsEqual":prov.get("objectSetsEqual"),"moduleSetsEqual":prov.get("moduleSetsEqual"),"objectCount":prov.get("objectCount"),"sourceScope":prov.get("sourceScope"),"record":str((HERE/"four-ball-collision/frozen-damping/object-source-provenance.json").relative_to(HERE))}
 report["limits"]=["Both are synthetic pressure scenes, not native user trajectory replay.","Measured values are wall duration around step calls, not process CPU time or GUI FPS.","These results do not establish 60fps motion, removal of native user-visible latency, or release acceptance."]
 OUTPUT.write_text(json.dumps(report,ensure_ascii=False,indent=2)+"\n")
 print(json.dumps(report,ensure_ascii=False,indent=2))
if __name__=="__main__": main()
