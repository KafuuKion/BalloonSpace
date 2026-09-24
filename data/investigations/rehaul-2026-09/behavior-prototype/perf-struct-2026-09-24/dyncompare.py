#!/usr/bin/env python3
"""perf-struct: physical comparison of an arm's full frame records with a reference arm (for the arms that change numbers).

Usage: dyncompare.py <reference arm>:<result name> <arm>:<result name> [...]   e.g. base:base-portable-diagon opt-outer:tol1e-6
The full records live in $TMPDIR/balloon-v2-perf-struct/arm-<arm>/full-<result name>/results-<scene>.ndjson (written by
run-struct.sh); the summary lines printed here are what the README quotes, and --json <file> writes them.
Per scene: frames and stop reasons, splits, strict crossings (self, cross-body, wall) and inverted triangles, the
largest centroid and centroid-velocity difference to the reference over all frames and bodies, the end difference, the
mean kinetic energy and boundary velocity RMS over the last 30 frames, the end energy-ledger residual and the largest
|residual| (diagnostics on), and for rebound the restitution from the relative centroid velocity before and after contact.
"""
import json, math, os, sys

SCRATCH = os.path.join(os.environ.get("TMPDIR", "/tmp"), "balloon-v2-perf-struct")
SCENES = ["cost-1", "cost-2", "cost-3", "cost-5", "rebound-0.04-2", "squeeze", "stack", "push-round"]


def load(spec, scene):
    arm, name = spec.split(":")
    path = os.path.join(SCRATCH, f"arm-{arm}", f"full-{name}", f"results-{scene}.ndjson")
    if not os.path.exists(path):
        return None
    lines = [json.loads(l) for l in open(path)]
    return [l for l in lines if l.get("kind") != "header"]


def num(v):
    return float(v) if not isinstance(v, str) else float("nan")


def stats(frames):
    last = frames[-30:]
    ke = sum(sum(b["kineticEnergyJ"] for b in f["bodies"]) for f in last) / len(last)
    vb = max(b["boundaryVelocityRMS"] for f in last for b in f["bodies"])
    res = [num(f.get("energyResidualJ", float("nan"))) for f in frames]
    return dict(
        frames=len(frames), stops=sorted(set(f["stopReason"] for f in frames)), splits=sum(f["splits"] for f in frames),
        selfCross=sum(b["strictSelfCrossings"] for f in frames for b in f["bodies"]),
        inverted=sum(b["invertedTriangles"] for f in frames for b in f["bodies"]),
        crossBody=sum(f["crossBodyCrossings"] for f in frames), wall=sum(f["wallCrossings"] for f in frames),
        keLast30=ke, boundaryVelocityLast30Max=vb,
        residualEnd=res[-1], residualMaxAbs=max((abs(r) for r in res if not math.isnan(r)), default=float("nan")),
        outerTotal=sum(sum(f["outerIterations"]) for f in frames),
        maxDeformation=max(b["rigidRemovedDeformationMeters"] for f in frames for b in f["bodies"]),
    )


def restitution(frames):
    v = [[f["bodies"][k]["centroidVelocity"][0] for k in range(2)] for f in frames]
    before = v[0][0] - v[0][1]
    after = v[-1][0] - v[-1][1]
    return -after / before if before else float("nan")


def compare(ref, arm, scene):
    a, b = load(ref, scene), load(arm, scene)
    if a is None or b is None:
        return None
    n = min(len(a), len(b))
    dc = dv = 0.0
    for i in range(n):
        for p, q in zip(a[i]["bodies"], b[i]["bodies"]):
            dc = max(dc, math.dist(p["centroid"], q["centroid"]))
            dv = max(dv, math.dist(p["centroidVelocity"], q["centroidVelocity"]))
    end = max(math.dist(p["centroid"], q["centroid"]) for p, q in zip(a[n - 1]["bodies"], b[n - 1]["bodies"]))
    row = dict(scene=scene, reference=stats(a), arm=stats(b), maxCentroidDiff=dc, maxCentroidVelocityDiff=dv, endCentroidDiff=end)
    if scene.startswith("rebound"):
        row["restitution"] = [restitution(a), restitution(b)]
    return row


if __name__ == "__main__":
    args = sys.argv[1:]
    out = None
    if "--json" in args:
        i = args.index("--json")
        out = args[i + 1]
        args = args[:i] + args[i + 2:]
    ref = args[0]
    rows = []
    for arm in args[1:]:
        print(f"== {arm} vs {ref}")
        for scene in SCENES:
            r = compare(ref, arm, scene)
            if r is None:
                continue
            rows.append(dict(spec=arm, **r))
            s, t = r["reference"], r["arm"]
            extra = f" e {r['restitution'][0]:.4f}->{r['restitution'][1]:.4f}" if "restitution" in r else ""
            print(f"  {scene:15s} frames {s['frames']}/{t['frames']} stops {s['stops']}/{t['stops']} splits {s['splits']}/{t['splits']} "
                  f"cross {s['selfCross']}+{s['crossBody']}+{s['wall']}/{t['selfCross']}+{t['crossBody']}+{t['wall']} inv {s['inverted']}/{t['inverted']}; "
                  f"dCentroid max {r['maxCentroidDiff']:.2e} end {r['endCentroidDiff']:.2e} dVel max {r['maxCentroidVelocityDiff']:.2e}; "
                  f"KE30 {s['keLast30']:.3e}/{t['keLast30']:.3e} vB30 {s['boundaryVelocityLast30Max']:.2e}/{t['boundaryVelocityLast30Max']:.2e}; "
                  f"resid end {s['residualEnd']:.2e}/{t['residualEnd']:.2e} max {s['residualMaxAbs']:.2e}/{t['residualMaxAbs']:.2e}; "
                  f"outer {s['outerTotal']}/{t['outerTotal']}{extra}")
    if out:
        json.dump(rows, open(out, "w"), indent=1)
