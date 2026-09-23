#!/usr/bin/env python3
"""Summarises systems.ndjson and steps/*.ndjson of run-real-systems.sh into summary.json and a printed table."""
import glob
import json
import os
import statistics
import struct

HERE = os.path.dirname(os.path.abspath(__file__))


def load(path):
    with open(path) as handle:
        return [json.loads(line) for line in handle if line.strip()]


def bits(value):
    return struct.pack("<d", value)


systems = load(os.path.join(HERE, "systems.ndjson"))
scenarios = []
for record in systems:
    if record["scenario"] not in scenarios:
        scenarios.append(record["scenario"])

summary = {"systems": {}, "steps": {}}
print("system capture (median of %d timings per system; Accelerate single-threaded)" % systems[0]["repetitions"])
print("scenario n nnzA nnzL accelerateStorage lowRank maxRelDiff maxResA maxResP solveP/A factorP/A analysisP/A pattern+analysisP/A")
for name in scenarios:
    rows = [r for r in systems if r["scenario"] == name]
    first = rows[0]
    entry = {
        "captures": len(rows),
        "frames": [r["frame"] for r in rows],
        "bodies": first["bodies"],
        "n": first["n"],
        "nnzA": first["nnzA"],
        "nnzL": first["nnzL"],
        "accelerateFactorDoubles": first["accelerateFactorDoubles"],
        "k0Rows": sorted({r["k0Rows"] for r in rows}),
        "lowRankRows": [min(r["lowRankRows"] for r in rows), max(r["lowRankRows"] for r in rows)],
        "maxLowRankRowEntries": max(r["maxLowRankRowEntries"] for r in rows),
        "maxCrossRows": max(r["crossRows"] for r in rows),
        "maxGroundRows": max(r["groundRows"] for r in rows),
        "maxRelativeSolutionDifference": max(r["relativeSolutionDifference"] for r in rows),
        "maxAccelerateRelativeResidual": max(r["accelerateRelativeResidual"] for r in rows),
        "maxPortableRelativeResidual": max(r["portableRelativeResidual"] for r in rows),
    }
    for key, a, p in [
        ("solve", "accelerateSolveMicroseconds", "portableSolveMicroseconds"),
        ("factor", "accelerateFactorMicroseconds", "portableFactorMicroseconds"),
        ("analysis", "accelerateAnalysisMicroseconds", "portableAnalysisMicroseconds"),
        ("patternAndAnalysis", "accelerateSymbolicMicroseconds", "portableSymbolicMicroseconds"),
    ]:
        entry[key + "MicrosecondsAccelerate"] = statistics.median(r[a] for r in rows)
        entry[key + "MicrosecondsPortable"] = statistics.median(r[p] for r in rows)
        entry[key + "RatioPortableOverAccelerate"] = statistics.median(r[p] / r[a] for r in rows)
    entry["portableTriangularSolvesMicroseconds"] = statistics.median(r["portableTriangularSolvesMicroseconds"] for r in rows)
    summary["systems"][name] = entry
    print(
        f"{name} {entry['n']} {entry['nnzA']} {entry['nnzL']} {entry['accelerateFactorDoubles']} "
        f"{entry['lowRankRows'][0]}-{entry['lowRankRows'][1]} {entry['maxRelativeSolutionDifference']:.2e} "
        f"{entry['maxAccelerateRelativeResidual']:.1e} {entry['maxPortableRelativeResidual']:.1e} "
        f"{entry['solveRatioPortableOverAccelerate']:.2f} {entry['factorRatioPortableOverAccelerate']:.2f} "
        f"{entry['analysisRatioPortableOverAccelerate']:.2f} {entry['patternAndAnalysisRatioPortableOverAccelerate']:.2f}"
    )

steps = {}
for path in sorted(glob.glob(os.path.join(HERE, "steps", "*.ndjson"))):
    backend, run = os.path.basename(path)[: -len(".ndjson")].rsplit("-", 1)
    for record in load(path):
        steps.setdefault(record["scenario"], {}).setdefault(backend, {})[int(run)] = record

print("whole World steps (CPU seconds per run, median over runs; runs alternate the backends)")
print("scenario frames outer(A/P) cpuA cpuP P/A runsBitwiseA runsBitwiseP finalMaxDiff[m]")
for name, backends in steps.items():
    a_runs, p_runs = backends["accelerate"], backends["portable"]

    def flat(record):
        return [c for body in record["finalPositions"] for point in body for c in point]

    def same(runs):
        reference = flat(runs[min(runs)])
        return all([bits(x) for x in flat(r)] == [bits(x) for x in reference] for r in runs.values())

    a_first, p_first = a_runs[min(a_runs)], p_runs[min(p_runs)]
    difference = max(abs(x - y) for x, y in zip(flat(a_first), flat(p_first)))
    cpu_a = statistics.median(r["totalCPUSeconds"] for r in a_runs.values())
    cpu_p = statistics.median(r["totalCPUSeconds"] for r in p_runs.values())
    entry = {
        "runsPerBackend": len(a_runs),
        "frames": [a_first["frames"], p_first["frames"]],
        "outerIterations": [a_first["outerIterations"], p_first["outerIterations"]],
        "stopReasonsEqual": a_first["stopReasons"] == p_first["stopReasons"],
        "cpuSecondsAccelerate": [r["totalCPUSeconds"] for r in a_runs.values()],
        "cpuSecondsPortable": [r["totalCPUSeconds"] for r in p_runs.values()],
        "medianCPURatioPortableOverAccelerate": cpu_p / cpu_a,
        "accelerateRunsBitwiseEqual": same(a_runs),
        "portableRunsBitwiseEqual": same(p_runs),
        "finalPositionMaxDifferenceMeters": difference,
        "maxRelativeLinearResidual": [a_first["maxRelativeLinearResidual"], p_first["maxRelativeLinearResidual"]],
    }
    summary["steps"][name] = entry
    print(
        f"{name} {a_first['frames']} {a_first['outerIterations']}/{p_first['outerIterations']} {cpu_a:.4f} {cpu_p:.4f} "
        f"{entry['medianCPURatioPortableOverAccelerate']:.3f} {entry['accelerateRunsBitwiseEqual']} "
        f"{entry['portableRunsBitwiseEqual']} {difference:.3e}"
    )

with open(os.path.join(HERE, "summary.json"), "w") as handle:
    json.dump(summary, handle, indent=2, sort_keys=True)
    handle.write("\n")
