#!/usr/bin/env python3
"""Summarises the profiler output of run-profile.sh.

Usage: analyze-profile.py [--arms instr-portable,instr-accelerate,...] [--out profile-summary.json]

For every arm directory in results/ and every run: per-frame step time (process CPU, thread CPU, wall), the exclusive
wall time of every call-tree node inside "step" and its calls per frame, the task categories (prediction and seed,
Newton assembly, line-search assembly, pattern and symbolic analysis, factorization and solves, line-search CCD and
triangles, acceptance, ledger, islands, diagnostics, other), the outer-iteration distribution per substep, and for arm
pairs the per-frame recordHash equality. Shares are of the summed step wall time of the run (the profiler charges wall
time; thread CPU is reported next to it to show how much of the wall time was lost to preemption).
"""
import argparse
import json
import os
import statistics

HERE = os.path.dirname(os.path.abspath(__file__))
RUNS = ["cost-1", "cost-2", "cost-3", "cost-5", "drop-round-normal", "drop-treble-normal", "rebound-0.04-2"]

ASSEMBLY_PARTS = {
    "inertiaDrag": "inertia+drag",
    "distance": "knot distance rows",
    "material": "material (shape+dissipation)",
    "shape": "material (shape+dissipation)",
    "dissip": "material (shape+dissipation)",
    "area": "area row",
    "selfContact": "self contact",
    "kernelSystem": "per-body system overhead",
    "merge": "island merge of body systems",
    "cross": "cross-body contact",
    "addContact": "cross-body contact",
    "external": "external contact",
    "ground": "ground contact",
    "assemble": "island assembly overhead",
}


def load(path):
    frames, nodes = [], None
    with open(path) as handle:
        for line in handle:
            record = json.loads(line)
            if record["kind"] == "frame":
                frames.append(record)
            else:
                nodes = record
    return frames, nodes


def percentile(values, q):
    ordered = sorted(values)
    if not ordered:
        return None
    k = (len(ordered) - 1) * q
    lower = int(k)
    upper = min(lower + 1, len(ordered) - 1)
    return ordered[lower] + (ordered[upper] - ordered[lower]) * (k - lower)


def category(path):
    """Task category and sub-item of a node path below step (list of names)."""
    p = path[1:]  # drop "step"
    if not p:
        return ("other", "step exclusive")
    leaf = p[-1]
    if p[0] == "endState":
        return ("other", "pre-step state check")
    if p[0] != "segment":
        return ("other", "/".join(p))
    q = p[1:]
    if not q:
        return ("other", "segment exclusive")
    head = q[0]
    if head == "predict":
        return ("prediction and seed", "inertial prediction y")
    if head == "seed":
        sub = q[1] if len(q) > 1 else "seed exclusive"
        name = {"ccd": "seed space-time CCD", "nnls": "seed NNLS projection", "triangle": "seed triangle check",
                "layout": "seed layout", "path": "seed relative path"}.get(sub, "seed exclusive")
        return ("prediction and seed", name)
    if head == "solve":
        if len(q) == 1:
            return ("islands", "solveSegment exclusive")
        sub = q[1]
        if sub in ("islandBuild", "mergeSearch"):
            return ("islands", {"islandBuild": "island union-find", "mergeSearch": "path-box merge search"}[sub])
        if sub == "layout":
            return ("islands", "island layout")
        if sub == "island":
            r = q[2:]
            if not r:
                return ("other", "solveIsland exclusive")
            if r[0] == "assemble":
                return ("Newton assembly", ASSEMBLY_PARTS.get(leaf, leaf))
            if r[0] == "lineEnergy":
                if len(r) == 1:
                    return ("line-search assembly", "lineEnergy exclusive")
                return ("line-search assembly", ASSEMBLY_PARTS.get(leaf, leaf))
            if r[0] == "pattern":
                return ("pattern and symbolic", {"patternBuild": "pattern build (Set/Dictionary)", "symbolic": "symbolic analysis"}.get(leaf, "pattern exclusive"))
            if r[0] == "linear":
                return ("factorization and solves", {"values": "value scatter", "numeric": "numeric factorization",
                        "rhsDense": "dense right-hand side", "rhsLowRank": "low-rank right-hand sides",
                        "schur": "small Schur build and solve", "schurUpdate": "Schur update", "residual": "residual check",
                        "linear": "linear exclusive"}.get(leaf, leaf))
            if r[0] in ("ccd", "triangle"):
                return ("line-search CCD and triangles", {"ccd": "line-search CCD", "triangle": "material-scale triangles"}[r[0]])
            return ("other", "island/" + "/".join(r))
        return ("other", "solve/" + "/".join(q[1:]))
    if head == "accept":
        if len(q) == 1:
            return ("acceptance", "accept exclusive")
        if q[1] == "endState":
            return ("acceptance", "end state")
        if q[1] == "pathCheck":
            return ("acceptance", "chord " + (q[2] if len(q) > 2 else "exclusive"))
        if q[1] == "polyline":
            return ("acceptance", "polyline " + (q[3] if len(q) > 3 else "exclusive"))
        return ("acceptance", "/".join(q[1:]))
    if head == "ledger":
        if len(q) == 1:
            return ("ledger", "ledger exclusive")
        if q[1] == "assemble":
            return ("ledger", "dissipation assemblies")
        if q[1] in ("endWork", "pathWork"):
            return ("ledger", {"endWork": "end-point external work", "pathWork": "path external work"}[q[1]])
        return ("ledger", q[1])
    if head == "diagnostic":
        return ("diagnostics", "segment diagnostic (contact state, momentum)")
    if head in ("reference", "admission", "commit"):
        return ("other", {"reference": "inflation reference update", "admission": "window pair admission", "commit": "commit"}[head])
    return ("other", "/".join(q))


def summarise(directory, run):
    path = os.path.join(directory, f"profile-{run}.ndjson")
    if not os.path.exists(path):
        return None
    frames, nodes = load(path)
    summary = {
        "frames": len(frames),
        "cpuSecondsPerFrame": {k: percentile([f["cpuSeconds"] for f in frames], q) for k, q in (("median", 0.5), ("p99", 0.99))},
        "threadCPUSecondsPerFrame": {k: percentile([f["threadCPUSeconds"] for f in frames], q) for k, q in (("median", 0.5), ("p99", 0.99))},
        "wallSecondsPerFrame": {k: percentile([f["wallSeconds"] for f in frames], q) for k, q in (("median", 0.5), ("p99", 0.99))},
        "maxThreadCPUSecondsPerFrame": max(f["threadCPUSeconds"] for f in frames),
        "instructionsPerFrame": {k: percentile([f["instructions"] for f in frames], q) for k, q in (("median", 0.5), ("p99", 0.99))},
        "cyclesPerFrame": {k: percentile([f["cycles"] for f in frames], q) for k, q in (("median", 0.5), ("p99", 0.99))},
        "totalInstructions": sum(f["instructions"] for f in frames),
        "totalThreadCPUSeconds": sum(f["threadCPUSeconds"] for f in frames),
        "totalWallSeconds": sum(f["wallSeconds"] for f in frames),
        "recordHashes": [f["recordHash"] for f in frames],
    }
    outer = [n for f in frames for n in f["outerIterations"]]
    summary["outerPerSubstep"] = {
        "substeps": len(outer), "min": min(outer), "median": percentile(outer, 0.5), "p90": percentile(outer, 0.9), "max": max(outer),
        "mean": statistics.mean(outer), "histogram": {str(k): outer.count(k) for k in sorted(set(outer))},
    }
    summary["maxIslandDOF"] = max(max(d) for f in frames for d in f["islandDOFs"])
    if not nodes or not frames[0]["nanoseconds"]:
        return summary
    names, parents = nodes["names"], nodes["parents"]
    n = len(names)
    total = [0] * n
    calls = [0] * n
    for f in frames:
        for i, t in enumerate(f["nanoseconds"]):
            total[i] += t
        for i, c in enumerate(f["calls"]):
            calls[i] += c

    def node_path(i):
        out = []
        while i > 0:
            out.append(names[i])
            i = parents[i]
        return list(reversed(out))

    step = names.index("step")
    inside = [i for i in range(n) if node_path(i)[:1] == ["step"]]
    step_total = sum(total[i] for i in inside)
    nodes_out = []
    categories = {}
    for i in inside:
        p = node_path(i)
        cat, item = category(p)
        nodes_out.append({"path": "/".join(p), "share": total[i] / step_total, "msPerFrame": total[i] / len(frames) * 1e-6,
                          "callsPerFrame": calls[i] / len(frames), "category": cat, "item": item})
        c = categories.setdefault(cat, {"share": 0.0, "msPerFrame": 0.0, "items": {}})
        c["share"] += total[i] / step_total
        c["msPerFrame"] += total[i] / len(frames) * 1e-6
        it = c["items"].setdefault(item, {"share": 0.0, "msPerFrame": 0.0})
        it["share"] += total[i] / step_total
        it["msPerFrame"] += total[i] / len(frames) * 1e-6
    by_name = lambda name: sum(calls[i] for i in inside if names[i] == name) / len(frames)
    summary["profiledStepWallSeconds"] = step_total * 1e-9
    summary["callsPerFrame"] = {
        "segments": calls[names.index("segment")] / len(frames) if "segment" in names else 0,
        "islandSolves": by_name("island"),
        "patternBuilds": by_name("patternBuild"),
        "newtonAssemblies": sum(calls[i] for i in inside if names[i] == "assemble" and names[parents[i]] == "island") / len(frames),
        "lineSearchAssemblies": by_name("lineEnergy"),
        "linearSolves": by_name("linear"),
        "ccdCalls": by_name("ccd"),
        "triangleChecks": by_name("triangle"),
        "allAssemblies": by_name("assemble"),
        "kernelSystems": by_name("kernelSystem"),
        "biContactCalls": by_name("biContact"),
    }
    summary["categories"] = dict(sorted(categories.items(), key=lambda kv: -kv[1]["share"]))
    for c in summary["categories"].values():
        c["items"] = dict(sorted(c["items"].items(), key=lambda kv: -kv[1]["share"]))
    summary["nodes"] = sorted(nodes_out, key=lambda x: -x["share"])
    return summary


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--arms", default=None)
    parser.add_argument("--out", default=os.path.join(HERE, "profile-summary.json"))
    args = parser.parse_args()
    results = os.path.join(HERE, "results")
    arms = args.arms.split(",") if args.arms else sorted(d for d in os.listdir(results) if os.path.isdir(os.path.join(results, d)))
    out = {"arms": {}}
    for arm in arms:
        out["arms"][arm] = {}
        for run in RUNS:
            s = summarise(os.path.join(results, arm), run)
            if s:
                out["arms"][arm][run] = s
    # Output identity between arms (per-frame record hash without timing fields).
    identity = {}
    for a in arms:
        for b in arms:
            if a >= b:
                continue
            same = {}
            for run in RUNS:
                ha = out["arms"][a].get(run, {}).get("recordHashes")
                hb = out["arms"][b].get(run, {}).get("recordHashes")
                if ha and hb:
                    first = next((i for i, (x, y) in enumerate(zip(ha, hb)) if x != y), None)
                    same[run] = {"identical": ha == hb, "frames": [len(ha), len(hb)], "firstDifferentFrame": None if first is None else first + 1}
            identity[f"{a} vs {b}"] = same
    out["identity"] = identity
    for arm in out["arms"].values():
        for run in arm.values():
            run.pop("recordHashes", None)
    with open(args.out, "w") as handle:
        json.dump(out, handle, indent=1, sort_keys=False)
    # Console summary.
    for arm, runs in out["arms"].items():
        print(f"== {arm}")
        for run, s in runs.items():
            t = s["threadCPUSecondsPerFrame"]
            line = f"{run:20s} thread CPU/frame median {t['median']*1e3:7.2f} ms p99 {t['p99']*1e3:7.2f} ms  Minstr/frame {s['instructionsPerFrame']['median']*1e-6:8.1f}  outer/substep med {s['outerPerSubstep']['median']} max {s['outerPerSubstep']['max']}"
            print(line)
            for cat, c in s.get("categories", {}).items():
                print(f"    {c['share']*100:5.1f}% {c['msPerFrame']:7.2f} ms  {cat}")
    for pair, runs in identity.items():
        print(pair, {r: v["identical"] for r, v in runs.items()})


if __name__ == "__main__":
    main()
