#!/usr/bin/env python3
"""Recompute 2.1 product-island benchmark and paired four-ball gates from raw files."""
from __future__ import annotations

import csv
import hashlib
import json
import math
import statistics
from pathlib import Path
from typing import Any

ROOT = Path(__file__).resolve().parents[3]
ISLAND = ROOT / "data/investigations/island-parallel-2026-09-30"
WINDOW = ROOT / "data/investigations/window-contact-2026-09-30/four-ball-collision/v2-1-product"
RUNS = ISLAND / "v2.1-product-measurement/runs.json"
CSV_PATH = ISLAND / "product-islands-2026-09-30T16-08-04Z-83534.csv"
OUTPUT = ISLAND / "v2.1-product-measurement/recomputed-summary.json"
FOUR_BALL_BASE = WINDOW / "grab-chain-12-frames-0.36mps.ndjson"
FOUR_BALL_CAP4 = WINDOW / "grab-chain-12-frames-0.36mps-cap4.ndjson"


def sha(path: Path) -> str:
    return hashlib.sha256(path.read_bytes()).hexdigest()


def nearest_rank(values: list[float], p: float) -> float | None:
    if not values:
        return None
    ordered = sorted(values)
    return ordered[math.ceil(p * len(ordered)) - 1]


def distribution(values: list[float]) -> dict[str, Any]:
    return {
        "n": len(values),
        "sum": sum(values) if values else None,
        "p50_nearest_rank": nearest_rank(values, 0.50),
        "p95_nearest_rank": nearest_rank(values, 0.95),
        "p99_nearest_rank": nearest_rank(values, 0.99),
        "max": max(values) if values else None,
        "mean": statistics.mean(values) if values else None,
    }


def bool_column(rows: list[dict[str, str]], column: str) -> bool:
    return bool(rows) and all(row.get(column, "").lower() == "true" for row in rows)


def product_island_summary() -> dict[str, Any]:
    with CSV_PATH.open(newline="") as f:
        rows = list(csv.DictReader(f))
    groups: dict[tuple[str, int], list[dict[str, str]]] = {}
    for row in rows:
        groups.setdefault((row["scenario"], int(row["configured_parallelism"])), []).append(row)
    configs = []
    distributions: dict[tuple[str, int], dict[str, Any]] = {}
    for (scenario, cap), group in sorted(groups.items()):
        times = [float(row["wall_ms"]) for row in group]
        timing = distribution(times)
        distributions[(scenario, cap)] = timing
        frame_ids = [int(row["frame"]) for row in group]
        configs.append({
            "scenario": scenario,
            "configuredParallelismCap": cap,
            "frames": len(group),
            "frameIndexRange": [min(frame_ids), max(frame_ids)],
            "wallMilliseconds": timing,
            "stateGates": {
                "trajectoryEqualEveryFrame": bool_column(group, "trajectory_equal"),
                "committedSegmentsValues": sorted({int(row["committed_segments"]) for row in group}),
                "splitCountValues": sorted({int(row["split_count"]) for row in group}),
                "frozenIslandValues": sorted({int(row["frozen_islands"]) for row in group}),
                "recoveryValues": sorted({int(row["recoveries"]) for row in group}),
                "islandSolveCountValues": sorted({int(row["island_solve_count"]) for row in group}),
                "maximumSolvedIslandBodyValues": sorted({int(row["maximum_solved_island_bodies"]) for row in group}),
                "maximumFinalAwakeIslandValues": sorted({int(row["maximum_final_awake_islands"]) for row in group}),
                "predictedWorkerCountBoundValues": sorted({int(row["predicted_worker_count_bound"]) for row in group}),
            },
        })
    summary_file = ISLAND / "product-islands-2026-09-30T16-08-04Z-83534-summary.json"
    summary = json.loads(summary_file.read_text())
    runs = json.loads(RUNS.read_text())
    comparisons = []
    for scenario in sorted({s for s, _ in distributions}):
        one, four = distributions[(scenario, 1)], distributions[(scenario, 4)]
        comparisons.append({
            "scenario": scenario,
            "cap1": one,
            "cap4": four,
            "cap4MinusCap1Milliseconds": {k: four[k] - one[k] for k in ("p50_nearest_rank", "p95_nearest_rank", "p99_nearest_rank", "max")},
            "cap4PercentChange": {k: (four[k] / one[k] - 1.0) * 100.0 for k in ("p50_nearest_rank", "p95_nearest_rank", "p99_nearest_rank", "max")},
        })
    return {
        "csv": str(CSV_PATH.relative_to(ROOT)),
        "csvSHA256": sha(CSV_PATH),
        "summaryForMetadataOnly": str(summary_file.relative_to(ROOT)),
        "rawRows": len(rows),
        "completedFlagFromRecordedSummary": summary.get("completed"),
        "summaryTrajectoryEqualFlagFromRecordedSummary": summary.get("trajectory_equal", summary.get("trajectory_equal")),
        "revision": summary.get("revision"),
        "warmupFrames": summary.get("warmup_frames"),
        "measuredFramesPerConfiguration": summary.get("measured_frames_per_configuration"),
        "VECLIB_MAXIMUM_THREADS": summary.get("veclib_maximum_threads"),
        "measurementCommandsAllExitedZero": all(item.get("returnCode") == 0 for item in runs.get("runs", [])) and len(runs.get("runs", [])) == 3,
        "measurementRuns": [{"startedUTC": item.get("startedUTC"), "finishedUTC": item.get("finishedUTC"), "returnCode": item.get("returnCode")} for item in runs.get("runs", [])],
        "configurationsRecomputedFromCSV": configs,
        "cap1VersusCap4": comparisons,
        "meaning": "Nearest-rank p50/p95/p99 computed from raw per-frame wall_ms values; CSV trajectory and state columns independently checked.",
    }


def read_ndjson(path: Path) -> list[dict[str, Any]]:
    return [json.loads(line) for line in path.read_text().splitlines() if line.strip()]


def frame_items(rows: list[dict[str, Any]]) -> list[dict[str, Any]]:
    return [row for row in rows if row.get("kind") == "frame"]


def first_value_difference(a: Any, b: Any, path: str = "") -> list[str]:
    if isinstance(a, dict) and isinstance(b, dict):
        diffs = []
        for key in sorted(set(a) | set(b)):
            if key not in a or key not in b:
                diffs.append(f"{path}.{key}:missing")
            else:
                diffs.extend(first_value_difference(a[key], b[key], f"{path}.{key}"))
        return diffs
    if isinstance(a, list) and isinstance(b, list):
        if len(a) != len(b):
            return [f"{path}:length {len(a)} != {len(b)}"]
        diffs = []
        for i, (x, y) in enumerate(zip(a, b)):
            diffs.extend(first_value_difference(x, y, f"{path}[{i}]"))
        return diffs
    if isinstance(a, (int, float)) and not isinstance(a, bool) and isinstance(b, (int, float)) and not isinstance(b, bool):
        return [] if float(a) == float(b) else [f"{path}:{a} != {b}"]
    return [] if a == b else [f"{path}:{a!r} != {b!r}"]


def four_ball_summary() -> dict[str, Any]:
    base_rows, cap_rows = read_ndjson(FOUR_BALL_BASE), read_ndjson(FOUR_BALL_CAP4)
    base_frames, cap_frames = frame_items(base_rows), frame_items(cap_rows)
    base_times = [float(row["wallMilliseconds"]) for row in base_frames]
    cap_times = [float(row["wallMilliseconds"]) for row in cap_frames]
    trajectory_diffs = []
    max_boundary_point_diff = 0.0
    max_centroid_difference = 0.0
    max_world_time_diff = 0.0
    max_advanced_time_diff = 0.0
    compared_frames = min(len(base_frames), len(cap_frames))
    for i, (a, b) in enumerate(zip(base_frames, cap_frames)):
        # Timing and UTC are intentionally excluded; compare every other recorded field.
        state_a = {k: v for k, v in a.items() if k not in {"wallMilliseconds", "utc"}}
        state_b = {k: v for k, v in b.items() if k not in {"wallMilliseconds", "utc"}}
        diffs = first_value_difference(state_a, state_b)
        if diffs:
            trajectory_diffs.append({"frameOrdinal": i, "phase": a.get("phase"), "index": a.get("index"), "firstDifferences": diffs[:8], "differenceCount": len(diffs)})
        max_world_time_diff = max(max_world_time_diff, abs(float(a["worldTime"]) - float(b["worldTime"])))
        max_advanced_time_diff = max(max_advanced_time_diff, abs(float(a["advancedTime"]) - float(b["advancedTime"])))
        for body_a, body_b in zip(a["bodies"], b["bodies"]):
            max_centroid_difference = max(max_centroid_difference, math.dist(body_a["centroid"], body_b["centroid"]))
            for point_a, point_b in zip(body_a["boundary"], body_b["boundary"]):
                max_boundary_point_diff = max(max_boundary_point_diff, math.dist(point_a, point_b))

    base_release = next((x for x in base_rows if x.get("kind") == "releaseState"), {})
    cap_release = next((x for x in cap_rows if x.get("kind") == "releaseState"), {})
    base_complete = next((x for x in base_rows if x.get("kind") == "complete"), {})
    cap_complete = next((x for x in cap_rows if x.get("kind") == "complete"), {})
    base_run = json.loads((WINDOW / "grab-chain-12-frames-0.36mps-run.json").read_text())
    cap_run = json.loads((WINDOW / "grab-chain-12-frames-0.36mps-cap4-run.json").read_text())
    build = json.loads((WINDOW / "build.json").read_text())
    changes = {}
    for field in ("sum", "p50_nearest_rank", "p95_nearest_rank", "p99_nearest_rank", "max"):
        before, after = distribution(base_times)[field], distribution(cap_times)[field]
        changes[field] = {"cap4MinusCap1": after - before, "cap4PercentChange": (after / before - 1.0) * 100.0 if before else None}
    return {
        "inputs": {
            "cap1": str(FOUR_BALL_BASE.relative_to(ROOT)),
            "cap1SHA256": sha(FOUR_BALL_BASE),
            "cap4": str(FOUR_BALL_CAP4.relative_to(ROOT)),
            "cap4SHA256": sha(FOUR_BALL_CAP4),
            "sameExecutablePath": base_run.get("command", [None])[0] == cap_run.get("command", [None])[0],
            "sameSettingsSHA256": base_run.get("settingsSHA256") == cap_run.get("settingsSHA256"),
            "VECLIB_MAXIMUM_THREADS_cap1": base_run.get("environment", {}).get("VECLIB_MAXIMUM_THREADS"),
            "VECLIB_MAXIMUM_THREADS_cap4": cap_run.get("environment", {}).get("VECLIB_MAXIMUM_THREADS"),
            "executableSHA256": build.get("binarySHA256"),
        },
        "cap1": {
            "configuredParallelismCap": json.loads(FOUR_BALL_BASE.read_text().splitlines()[0])["islandParallelism"],
            "stepWallMilliseconds": distribution(base_times),
            "releaseState": base_release,
            "completeStatus": base_run.get("status"),
            "returnCode": base_run.get("returnCode"),
            "rejectedFrameObserved": base_complete.get("rejectedFrameObserved"),
        },
        "cap4": {
            "configuredParallelismCap": json.loads(FOUR_BALL_CAP4.read_text().splitlines()[0])["islandParallelism"],
            "stepWallMilliseconds": distribution(cap_times),
            "releaseState": cap_release,
            "completeStatus": cap_run.get("status"),
            "returnCode": cap_run.get("returnCode"),
            "rejectedFrameObserved": cap_complete.get("rejectedFrameObserved"),
        },
        "pairedFrameState": {
            "cap1FrameCount": len(base_frames),
            "cap4FrameCount": len(cap_frames),
            "comparedFrameCount": compared_frames,
            "exactEqualityAcrossAllNonTimingRecordedFrameFields": not trajectory_diffs and len(base_frames) == len(cap_frames),
            "differences": trajectory_diffs[:10],
            "maxWorldTimeDifferenceSeconds": max_world_time_diff,
            "maxAdvancedTimeDifferenceSeconds": max_advanced_time_diff,
            "maxBodyCentroidDifference": max_centroid_difference,
            "maxBoundaryPointDistance": max_boundary_point_diff,
            "phaseCounts": {phase: sum(row.get("phase") == phase for row in base_frames) for phase in sorted({row.get("phase") for row in base_frames})},
            "maxCrossContactRows": max((int(row.get("activeCrossContactRows", 0)) for row in base_frames), default=0),
            "maxSolvedIslandBodyCount": max((int(row.get("maximumSolvedIslandBodyCount", 0)) for row in base_frames), default=0),
            "maxSplitCount": max((int(row.get("splitCount", 0)) for row in base_frames), default=0),
            "maxFrozenIslands": max((int(row.get("frozenIslands", 0)) for row in base_frames), default=0),
            "maxDeferrals": max((int(row.get("deferrals", 0)) for row in base_frames), default=0),
        },
        "cap4TimingChange": changes,
        "timingMeaning": "DispatchTime monotonic wall elapsed around facade.step; excludes later NDJSON encoding/write; not CPU or GUI FPS.",
    }


def main() -> None:
    report = {
        "method": "All percentile values are recalculated from raw CSV or raw NDJSON. Nearest-rank uses sorted[ceil(p*N)-1]. No prior summary percentile is used to calculate results.",
        "productIslandBenchmark": product_island_summary(),
        "fourBallCapComparison": four_ball_summary(),
        "limits": [
            "The product island benchmark runs a fixed synthetic real-mesh scene with a 1Hz grab; it is not native UI input or 60fps product acceptance.",
            "CSV predicted worker count bounds and constructed island counts do not prove actual worker thread occupancy.",
            "The connected four-ball chain forms one joint island, so cap4 is not expected to accelerate that single-island solve.",
            "Four-ball timings are synthetic step wall times, not process CPU or GUI motion FPS.",
        ],
    }
    OUTPUT.write_text(json.dumps(report, ensure_ascii=False, indent=2) + "\n")
    print(OUTPUT)


if __name__ == "__main__":
    main()
