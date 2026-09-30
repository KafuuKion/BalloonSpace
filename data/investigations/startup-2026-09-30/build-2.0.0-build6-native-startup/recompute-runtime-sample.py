#!/usr/bin/env python3
"""Offline summary of the captured 2.1.0 build1 read-only IPC sample."""
from __future__ import annotations

import json
import math
import re
import statistics
from datetime import datetime
from pathlib import Path
from typing import Any

HERE = Path(__file__).resolve().parent
INPUT = HERE / "release-runtime-sample.json"
OUTPUT = HERE / "recomputed-summary.json"


def parsed(record: dict[str, Any], command: str) -> dict[str, Any]:
    return record["commands"][command]["parsed_json"]["result"]


def distribution(values: list[float]) -> dict[str, Any]:
    ordered = sorted(values)
    def nearest_rank(p: float) -> float:
        return ordered[math.ceil(p * len(ordered)) - 1]
    return {
        "count": len(ordered),
        "min": min(ordered),
        "mean": statistics.mean(ordered),
        "p50_nearest_rank": nearest_rank(0.50),
        "p95_nearest_rank": nearest_rank(0.95),
        "p99_nearest_rank": nearest_rank(0.99),
        "max": max(ordered),
    }


def parse_retreat_report(text: str) -> dict[str, Any]:
    tick = re.search(r"世界：tick=(\d+)", text)
    sim = re.search(r"simTime=([0-9.]+) s", text)
    if not tick or not sim:
        raise ValueError("retreat report lacks tick/simTime")
    return {"tick": int(tick.group(1)), "simTimeSeconds": float(sim.group(1))}


def main() -> None:
    data = json.loads(INPUT.read_text())
    rows = data["records"]
    successful_metrics = [
        (row, parsed(row, "metrics"))
        for row in rows
        if row["commands"]["metrics"]["returncode"] == 0
        and parsed(row, "metrics").get("physicsStepMilliseconds") is not None
    ]
    values = [float(m["physicsStepMilliseconds"]) for _, m in successful_metrics]
    first, last = rows[0], rows[-1]
    start_utc = datetime.fromisoformat(first["started_at_utc"].replace("Z", "+00:00"))
    end_utc = datetime.fromisoformat(last["finished_at_utc"].replace("Z", "+00:00"))
    wall_seconds = (end_utc - start_utc).total_seconds()
    start_report = parse_retreat_report(parsed(first, "retreat")["report"])
    end_report = parse_retreat_report(parsed(last, "retreat")["report"])
    tick_delta = end_report["tick"] - start_report["tick"]
    sim_delta = end_report["simTimeSeconds"] - start_report["simTimeSeconds"]

    metric_fields = ("world2Authority", "world2IslandParallelism", "world2IsolatedPreview", "world2Failure", "powerLevel", "slowDownFactor", "displayLinkPaused")
    field_counts: dict[str, dict[str, int]] = {}
    for field in metric_fields:
        counts: dict[str, int] = {}
        for _, m in successful_metrics:
            key = json.dumps(m.get(field), ensure_ascii=False, sort_keys=True)
            counts[key] = counts.get(key, 0) + 1
        field_counts[field] = counts

    successful_lists = [row for row in rows if row["commands"]["list"]["returncode"] == 0]
    lists = [parsed(row, "list")["balloons"] for row in successful_lists]
    id_vectors = [[int(balloon["id"]) for balloon in balloons] for balloons in lists]
    start_balloons, end_balloons = lists[0], lists[-1]
    end_by_id = {int(balloon["id"]): balloon for balloon in end_balloons}
    balloon_changes = []
    for balloon in start_balloons:
        bid = int(balloon["id"])
        end_balloon = end_by_id[bid]
        balloon_changes.append({
            "id": bid,
            "shape": balloon.get("shape"),
            "start": {k: balloon.get(k) for k in ("x", "y", "layer", "selected", "pinned", "tied", "autoInflating")},
            "end": {k: end_balloon.get(k) for k in ("x", "y", "layer", "selected", "pinned", "tied", "autoInflating")},
            "deltaXY": [end_balloon["x"] - balloon["x"], end_balloon["y"] - balloon["y"]],
        })

    retreat_states = []
    for row in rows:
        result = parsed(row, "retreat")
        retreat_states.append({
            "sampleIndex": row["sample_index"],
            "count": result.get("count"),
            "suspicious": result.get("suspicious"),
            "balloons": [{k: b.get(k) for k in ("id", "layer", "layerIsExplicit", "pinned", "retreated", "reason", "coverage", "worstSqueeze", "releaseSatisfied", "enteredTick", "retreatedSeconds")} for b in result.get("balloons", [])],
        })

    report = {
        "inputs": {
            "runtimeSample": str(INPUT.relative_to(HERE.parents[3])),
            "launchAndShutdown": "data/investigations/startup-2026-09-30/build-2.1.0-build1-native-startup/launch-and-shutdown.json",
            "bundleVerification": "data/investigations/startup-2026-09-30/build-2.1.0-build1-verification.json",
        },
        "app": {
            "revision": data["expected_revision"],
            "expectedIslandParallelismCap": data["expected_parallelism"],
            "sampleIntervalSeconds": data["interval_seconds"],
            "recordsRequested": data["samples_requested"],
            "recordsCaptured": data["samples_recorded"],
            "allSamplesTargetInstanceMatch": all(row.get("target_instance_match") is True for row in rows),
            "allSampleCommandsExitZero": all(row["commands"][name]["returncode"] == 0 for row in rows for name in ("ping", "metrics", "list", "retreat")),
            "guiFPSVerifiedBySampler": data["gui_fps_verified"],
            "dockClickVerifiedBySampler": data["dock_click_verified"],
        },
        "capture": {
            "startedAtUTC": first["started_at_utc"],
            "finishedAtUTC": last["finished_at_utc"],
            "observedWallSpanSeconds": wall_seconds,
        },
        "physicsStepMilliseconds": distribution(values),
        "sampledSimulationProgress": {
            "startRetreatSnapshot": start_report,
            "endRetreatSnapshot": end_report,
            "tickDelta": tick_delta,
            "simTimeDeltaSeconds": sim_delta,
            "wallSpanSeconds": wall_seconds,
            "simTimeDeltaPerObservedWallSecond": sim_delta / wall_seconds if wall_seconds else None,
            "tickDeltaPerObservedWallSecond": tick_delta / wall_seconds if wall_seconds else None,
            "interpretation": "tick and simTime were parsed from read-only retreat report text at the first and last samples. They are snapshots, not a continuous clock trace; wall span includes sequential IPC and sampler pacing, so the ratio is descriptive only.",
        },
        "ipcReportedFieldCounts": field_counts,
        "balloonLists": {
            "successfulListReads": len(lists),
            "IDsStable": bool(id_vectors) and all(ids == id_vectors[0] for ids in id_vectors),
            "IDs": id_vectors[0] if id_vectors else [],
            "startEndState": balloon_changes,
        },
        "retreatState": {
            "sampleCount": len(retreat_states),
            "allSamplesFourBalloons": all(s["count"] == 4 and len(s["balloons"]) == 4 for s in retreat_states),
            "allSamplesNoSuspiciousBalloon": all(s["suspicious"] == 0 for s in retreat_states),
            "allBalloonsNormalLayerAndNotRetreated": all(b["layer"] == "normal" and b["retreated"] is False for s in retreat_states for b in s["balloons"]),
            "allBalloonsReasons": sorted({str(b["reason"]) for s in retreat_states for b in s["balloons"]}),
            "firstAndLast": [retreat_states[0], retreat_states[-1]],
        },
        "limits": [
            "physicsStepMilliseconds is a sampled per-step physics duration, not FPS or whole-app wall time.",
            "frameStatistics is a render callback statistic; this sample does not verify balloon-motion FPS, presented GPU FPS, or Dock click behavior.",
            "world2IslandParallelism is the configured cap, not proof that four workers were active.",
            "Only first/last retreat snapshots expose tick and simTime in this capture; no continuous tick/simTime trace was recorded.",
            "The short run used the default four-ball scene and no deliberate motion stimulus; positions changed but this does not validate interaction latency or performance acceptance.",
        ],
    }
    OUTPUT.write_text(json.dumps(report, ensure_ascii=False, indent=2) + "\n")
    print(OUTPUT)


if __name__ == "__main__":
    main()
