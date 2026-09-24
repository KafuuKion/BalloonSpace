#!/usr/bin/env python3
"""Physical comparison of the frame records of a policy with a reference policy (task NB).

Usage: physcompare.py [--json <out>] <reference label> <label> [<label> ...]
Reads results/<label>/<run>.ndjson (P3-A FrictionMain records, or P-STRUCT ProfileMain records for pstruct-*).
Per run: frames written, completed or failed, strict crossings (self, cross-body, wall) and inverted triangles summed
over frames, the largest and the end centroid distance to the reference over the common frames and bodies, the end
energy residual and its largest positive value (a positive residual is energy the ledger does not account for), the
restitution of the rebound runs ((v_b - v_a) at the last frame over the initial closing speed 1 m/s), and for the squeeze
runs the smallest ball-ball gap 0.042 s after the release (t = 1.5 s for the prescribed protocol) and at the end.
"""
import glob
import json
import math
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
RESULTS = os.path.join(os.environ.get("TMPDIR", "/tmp"), "balloon-v2-newton-budget", "results")


def load(label, run):
    path = f"{RESULTS}/{label}/{run}.ndjson"
    if not os.path.exists(path):
        return None, None
    lines = [json.loads(l) for l in open(path) if l.strip()]
    header = lines[0] if lines and "frames" in lines[0] and "bodies" in lines[0] and "frame" not in lines[0] else None
    return header, [l for l in lines if "frame" in l and "bodies" in l and isinstance(l["bodies"], list) and l["bodies"] and "centroid" in l["bodies"][0]]


def num(v):
    return float(v) if isinstance(v, (int, float)) else float("nan")


def stats(run, header, frames):
    res = [num(f.get("energyResidualJ")) for f in frames]
    out = {
        "frames": len(frames),
        "failed": any(f.get("stopReason") not in ("completed", "converged") for f in frames),
        "crossings": sum(b.get("strictSelfCrossings", 0) for f in frames for b in f["bodies"])
        + sum(f.get("crossBodyCrossings", 0) for f in frames) + sum(f.get("wallCrossings", 0) for f in frames),
        "inverted": sum(b.get("invertedTriangles", 0) for f in frames for b in f["bodies"]),
        "residualEnd": res[-1] if res else float("nan"),
        "residualMaxPositive": max((r for r in res if not math.isnan(r)), default=float("nan")),
        "splits": sum(f.get("splits", 0) for f in frames),
        "outers": sum(sum(f.get("outerIterations", [])) for f in frames),
    }
    if "rebound" in run and frames:
        last = frames[-1]["bodies"]
        out["restitution"] = last[1]["centroidVelocity"][0] - last[0]["centroidVelocity"][0]
        if header and all("inertialMassKg" in b for b in header["bodies"]):
            ke0 = sum(0.5 * b["inertialMassKg"] * 0.25 for b in header["bodies"])
            out["residualOverKE0"] = out["residualEnd"] / ke0
    if "squeeze" in run and "hold0" not in run and frames and "pairs" in frames[0]:
        def gap(t):
            best = None
            for f in frames:
                if f["timeSeconds"] >= t - 1e-9:
                    gaps = [p["gapMeters"] for p in f.get("pairs", [])]
                    best = min(gaps) if gaps else None
                    break
            return best
        out["gapRelease+0.042s"] = gap(1.5 + 0.042)
        out["gapEnd"] = min((p["gapMeters"] for p in frames[-1].get("pairs", [])), default=None)
    return out


def compare(ref_label, label, run):
    hr, a = load(ref_label, run)
    hb, b = load(label, run)
    if a is None or b is None or not a or not b:
        return None
    n = min(len(a), len(b))
    dc = 0.0
    for i in range(n):
        for p, q in zip(a[i]["bodies"], b[i]["bodies"]):
            dc = max(dc, math.dist(p["centroid"], q["centroid"]))
    end = max(math.dist(p["centroid"], q["centroid"]) for p, q in zip(a[n - 1]["bodies"], b[n - 1]["bodies"]))
    return {"run": run, "label": label, "reference": ref_label, "ref": stats(run, hr, a), "arm": stats(run, hb, b),
            "maxCentroidDiff": dc, "endCentroidDiff": end, "commonFrames": n}


def main():
    args = sys.argv[1:]
    out = None
    if args and args[0] == "--json":
        out, args = args[1], args[2:]
    ref, labels = args[0], args[1:]
    runs = sorted(os.path.basename(p)[:-len(".ndjson")] for p in glob.glob(f"{RESULTS}/{ref}/*.ndjson") if not p.endswith(".census.ndjson"))
    rows = []
    for label in labels:
        for run in runs:
            r = compare(ref, label, run)
            if r is None:
                continue
            rows.append(r)
            s, t = r["ref"], r["arm"]
            extra = ""
            if "restitution" in t:
                extra += f" e {s['restitution']:.5f}->{t['restitution']:.5f}"
                if "residualOverKE0" in t:
                    extra += f" resid/KE0 {s['residualOverKE0']:.2e}->{t['residualOverKE0']:.2e}"
            if "gapEnd" in t:
                extra += f" gap+0.042 {t['gapRelease+0.042s']} end {t['gapEnd']}"
            print(f"{label:18s} {run:28s} frames {s['frames']}/{t['frames']}{' FAILED' if t['failed'] else ''} cross {t['crossings']} inv {t['inverted']} "
                  f"dC max {r['maxCentroidDiff']:.2e} end {r['endCentroidDiff']:.2e} resid end {s['residualEnd']:.2e}/{t['residualEnd']:.2e} "
                  f"max+ {s['residualMaxPositive']:.2e}/{t['residualMaxPositive']:.2e} outers {s['outers']}/{t['outers']}{extra}")
    if out:
        json.dump(rows, open(out, "w"), indent=1)


if __name__ == "__main__":
    main()
