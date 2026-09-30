#!/usr/bin/env python3
"""Recompute build5 versus build4 read-only native sample summaries."""
from __future__ import annotations

import json
import math
import re
import statistics
from pathlib import Path
from typing import Any

ROOT = Path(__file__).resolve().parents[3]
BASE = ROOT / "data/investigations/startup-2026-09-30"
OUTPUT = BASE / "build5-native-startup/build5-vs-build4-summary.json"


def records(build: str) -> list[dict[str, Any]]:
    path = BASE / f"{build}-native-startup/records.ndjson"
    return [json.loads(line) for line in path.read_text().splitlines() if line.strip()]


def result(row: dict[str, Any], command: str) -> dict[str, Any]:
    return row.get("commands", {}).get(command, {}).get("json", {}).get("result", {})


def stats(values: list[float]) -> dict[str, Any]:
    if not values:
        return {"count": 0, "min": None, "median": None, "mean": None, "p90_nearest_rank": None, "max": None}
    ordered = sorted(values)
    return {
        "count": len(values),
        "min": min(values),
        "median": statistics.median(values),
        "mean": statistics.mean(values),
        "p90_nearest_rank": ordered[math.ceil(0.9 * len(ordered)) - 1],
        "max": max(values),
    }


def summarize(build: str, rows: list[dict[str, Any]]) -> dict[str, Any]:
    metrics_rows = [(r, result(r, "metrics")) for r in rows]
    successful = [(r, m) for r, m in metrics_rows if r["commands"]["metrics"].get("exit") == 0 and isinstance(m.get("physicsStepMilliseconds"), (int, float))]
    pings = [result(r, "ping") for r in rows if r["commands"]["ping"].get("exit") == 0]
    fps: list[float] = []
    for p in pings:
        match = re.search(r"渲染\s*(\d+(?:\.\d+)?)\s*fps", p.get("frameStatistics", ""))
        if match:
            fps.append(float(match.group(1)))
    ids_by_row: list[list[int]] = []
    positions: dict[int, list[tuple[float, float]]] = {}
    for row in rows:
        if row["commands"].get("metrics", {}).get("exit") != 0 or row["commands"].get("list", {}).get("exit") != 0:
            continue
        balloons = result(row, "list").get("balloons", [])
        ids_by_row.append(sorted(int(b["id"]) for b in balloons if "id" in b))
        for b in balloons:
            if isinstance(b.get("id"), int) and isinstance(b.get("x"), (int, float)) and isinstance(b.get("y"), (int, float)):
                positions.setdefault(b["id"], []).append((float(b["x"]), float(b["y"])))
    position_changes = {}
    for bid, points in sorted(positions.items()):
        dx, dy = points[-1][0] - points[0][0], points[-1][1] - points[0][1]
        position_changes[str(bid)] = {
            "successfulReadCount": len(points),
            "startXY": list(points[0]),
            "endXY": list(points[-1]),
            "deltaXY": [dx, dy],
            "firstToLastEuclideanCoordinateChange": math.hypot(dx, dy),
        }
    authorities = [m.get("world2Authority") for _, m in successful]
    failures = [m.get("world2Failure") for _, m in successful if m.get("world2Failure") is not None]
    valid_times = [float(m["physicsStepMilliseconds"]) for _, m in successful]
    meta = json.loads((BASE / f"{build}-native-startup/metadata.json").read_text())
    return {
        "revision": meta.get("revision"),
        "capture": {
            "declaredSamples": meta.get("samples"),
            "successfulMetricsSamples": len(successful),
            "firstSuccessfulMetricsIndex": successful[0][0]["index"] if successful else None,
            "lastSuccessfulMetricsIndex": successful[-1][0]["index"] if successful else None,
            "startedUTC": meta.get("startedUTC"),
            "finishedUTC": meta.get("finishedUTC"),
            "intervalSeconds": meta.get("intervalSeconds"),
        },
        "physicsStepMilliseconds": stats(valid_times),
        "world2": {
            "authorityCounts": {str(v): authorities.count(v) for v in sorted(set(authorities), key=str)},
            "failureCount": len(failures),
            "failures": failures,
            "balloonCountValues": sorted({m.get("balloons") for _, m in successful}, key=str),
            "balloonIDsStableAcrossSuccessfulLists": bool(ids_by_row) and all(ids == ids_by_row[0] for ids in ids_by_row),
            "balloonIDs": ids_by_row[0] if ids_by_row else [],
            "successfulListReadCount": len(ids_by_row),
            "positionChanges": position_changes,
        },
        "frameStatisticsRenderCallbackFPS": {
            "stats": stats(fps),
            "meaning": "The app's frameStatistics callback report. It is not verified balloon-motion FPS or GPU-presented FPS.",
        },
        "simTimeAndTick": {
            "reportedByCapturedIPCFields": False,
            "reason": "Captured ping, metrics, list, settings.get, windows, displays, and retreat results contain no simTime or tick counter.",
        },
    }


def main() -> None:
    old = summarize("build4", records("build4"))
    new = summarize("build5", records("build5"))
    old_med = old["physicsStepMilliseconds"]["median"]
    new_med = new["physicsStepMilliseconds"]["median"]
    old_mean = old["physicsStepMilliseconds"]["mean"]
    new_mean = new["physicsStepMilliseconds"]["mean"]
    shutdown = json.loads((BASE / "build5-native-startup/launch-and-shutdown.json").read_text())
    automation = json.loads((BASE / "keepalive-28-minutes.json").read_text())
    report = {
        "sources": {
            "build4Records": "data/investigations/startup-2026-09-30/build4-native-startup/records.ndjson",
            "build4Metadata": "data/investigations/startup-2026-09-30/build4-native-startup/metadata.json",
            "build5Records": "data/investigations/startup-2026-09-30/build5-native-startup/records.ndjson",
            "build5Metadata": "data/investigations/startup-2026-09-30/build5-native-startup/metadata.json",
            "build5Shutdown": "data/investigations/startup-2026-09-30/build5-native-startup/launch-and-shutdown.json",
            "keepaliveReadback": "data/investigations/startup-2026-09-30/keepalive-28-minutes.json",
        },
        "comparison": {
            "build4": old,
            "build5": new,
            "physicsStepMedianDeltaMilliseconds_build5MinusBuild4": new_med - old_med if old_med is not None and new_med is not None else None,
            "physicsStepMedianRatio_build5OverBuild4": new_med / old_med if old_med else None,
            "physicsStepMeanDeltaMilliseconds_build5MinusBuild4": new_mean - old_mean if old_mean is not None and new_mean is not None else None,
            "interpretation": "Separate short runtime snapshots under un-controlled app state; descriptive comparison only, not a causal performance test.",
        },
        "build5Lifecycle": {
            "launchReturnCode": shutdown.get("launchReturnCode"),
            "quitReturnCode": shutdown.get("quit", {}).get("returnCode"),
            "exactNamePostQuitProcessCheckReturnCode": shutdown.get("postQuitExactNameProcessCheck", {}).get("returnCode"),
            "exactNamePostQuitPIDs": shutdown.get("postQuitExactNameProcessCheck", {}).get("pids"),
            "interpretation": "Launch and quit requests returned success; exact-name process check found no app process afterward.",
        },
        "keepalive": {
            "name": automation.get("fields", {}).get("name"),
            "status": automation.get("fields", {}).get("status"),
            "kind": automation.get("fields", {}).get("kind"),
            "targetThreadId": automation.get("fields", {}).get("target_thread_id"),
            "verifiedUTC": automation.get("verifiedUTC"),
            "purpose": "Resume this thread's authorized BalloonSpace 2.0.0/2.1 work if interrupted, avoid duplicate work, and stop when all authorized work is complete.",
        },
        "limits": [
            "physicsStepMilliseconds is an IPC-reported per-step duration, not FPS.",
            "frameStatistics FPS is a callback statistic and does not establish balloon motion FPS or GPU-presented FPS.",
            "No simTime or tick counter is present in the captured IPC outputs, so progression cannot be measured from these files.",
            "Position differences are first-to-last changes in reported x/y coordinate units during each short capture; they do not establish an intentional motion test.",
            "Build4/build5 snapshots differ in revision and timing and were not controlled or paired; distribution differences do not prove the code caused them.",
        ],
    }
    OUTPUT.write_text(json.dumps(report, ensure_ascii=False, indent=2) + "\n")
    print(OUTPUT)


if __name__ == "__main__":
    main()
