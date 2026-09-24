#!/usr/bin/env python3
"""perf-struct: per-scene comparison of result directories against a reference arm.

Usage: compare.py <reference dir> <arm dir> [<arm dir> ...]  (directories under results/)
Per scene: frames, per-frame stateHash/recordHash equality with the reference (first differing frame), total
instruction ratio (all threads of the process), per-frame thread CPU and wall medians and p99 (ms), effective GHz,
outer iterations per substep (mean, max) and their ratio to the reference.
"""
import gzip, json, os, statistics as st, sys

HERE = os.path.dirname(os.path.abspath(__file__))
SCENES = ["cost-1", "cost-2", "cost-3", "cost-5", "rebound-0.04-2", "squeeze", "stack", "push-round"]


def lines(path):
    """The lines of results/<arm>/profile-<scene>.ndjson, or of its committed gzip copy (.ndjson.gz)."""
    if os.path.exists(path):
        return open(path).read().splitlines()
    if os.path.exists(path + ".gz"):
        return gzip.open(path + ".gz", "rt").read().splitlines()
    return None


def load(arm, scene):
    raw = lines(os.path.join(HERE, "results", arm, f"profile-{scene}.ndjson"))
    if raw is None:
        return None
    frames = [json.loads(l) for l in raw]
    return [f for f in frames if f.get("kind") == "frame"]


def pct(values, q):
    s = sorted(values)
    return s[min(len(s) - 1, int(q * len(s)))]


def summary(frames):
    ins = [f["instructions"] for f in frames]
    thread = [1e3 * f["threadCPUSeconds"] for f in frames]
    wall = [1e3 * f["wallSeconds"] for f in frames]
    ghz = [f["cycles"] / f["threadCPUSeconds"] / 1e9 for f in frames if f["threadCPUSeconds"] > 0]
    outers = [o for f in frames for o in f["outerIterations"]]
    return dict(frames=len(frames), instructions=sum(ins), insPerFrame=st.median(ins) / 1e6,
                threadMedian=st.median(thread), threadP99=pct(thread, 0.99), threadMax=max(thread),
                wallMedian=st.median(wall), wallP99=pct(wall, 0.99), wallMax=max(wall), ghz=st.median(ghz),
                outerMean=st.mean(outers), outerMax=max(outers), outerTotal=sum(outers))


def compare(reference, arm):
    rows = {}
    for scene in SCENES:
        a, b = load(reference, scene), load(arm, scene)
        if a is None or b is None:
            continue
        n = min(len(a), len(b))
        state = next((a[i]["frame"] for i in range(n) if a[i]["stateHash"] != b[i]["stateHash"]), None)
        record = next((a[i]["frame"] for i in range(n) if a[i]["recordHash"] != b[i]["recordHash"]), None)
        sa, sb = summary(a[:n]), summary(b[:n])
        rows[scene] = dict(reference=sa, arm=sb, framesReference=len(a), framesArm=len(b),
                           firstStateDiff=state, firstRecordDiff=record,
                           instructionRatio=sb["instructions"] / sa["instructions"],
                           outerRatio=sb["outerTotal"] / sa["outerTotal"])
    return rows


if __name__ == "__main__":
    ref = sys.argv[1]
    for arm in sys.argv[2:]:
        print(f"== {arm} vs {ref}")
        for scene, r in compare(ref, arm).items():
            s, t = r["reference"], r["arm"]
            same = "state same" if r["firstStateDiff"] is None else f"state differs from f{r['firstStateDiff']}"
            same += ", record same" if r["firstRecordDiff"] is None else f", record differs from f{r['firstRecordDiff']}"
            print(f"  {scene:15s} frames {r['framesReference']}/{r['framesArm']} {same}; ins {r['instructionRatio']:.3f} "
                  f"({s['insPerFrame']:.0f}->{t['insPerFrame']:.0f}M/frame); thread med {s['threadMedian']:.1f}->{t['threadMedian']:.1f} "
                  f"p99 {s['threadP99']:.1f}->{t['threadP99']:.1f}; wall med {s['wallMedian']:.1f}->{t['wallMedian']:.1f} "
                  f"p99 {s['wallP99']:.1f}->{t['wallP99']:.1f}; GHz {s['ghz']:.2f}/{t['ghz']:.2f}; outer mean {s['outerMean']:.2f}->{t['outerMean']:.2f} max {s['outerMax']}->{t['outerMax']}")
