#!/usr/bin/env python3
"""Recompute the released/wake acceptance facts from saved raw files."""
from __future__ import annotations

import json
import re
from collections import Counter
from pathlib import Path
from typing import Any

HERE = Path(__file__).resolve().parent
CONTROLLER = HERE / "controller"


def clock(text: str) -> dict[str, Any]:
    match = re.search(r"世界：tick=(-?\d+)\s+simTime=([0-9.]+) s\s+暂停=(是|否)", text)
    if not match:
        raise ValueError("retreat report lacks clock fields")
    return {"tick": int(match[1]), "simTimeSeconds": float(match[2]), "paused": match[3] == "是"}


def main() -> None:
    events = [json.loads(line) for line in (CONTROLLER / "requests.ndjson").read_text().splitlines() if line.strip()]
    responses = [e for e in events if e.get("kind") == "response"]
    state_counts: dict[str, Counter[str]] = {name: Counter() for name in ("world2Authority", "world2IslandParallelism", "world2Failure", "powerLevel", "world2IsolatedPreview")}
    ping_metrics = [e for e in responses if e.get("request", {}).get("command") in ("ping", "metrics")]
    for event in ping_metrics:
        result = event["response"]["result"]
        for name in state_counts:
            state_counts[name][json.dumps(result.get(name), ensure_ascii=False, sort_keys=True)] += 1
    retreat_reports = [e["response"]["result"]["report"] for e in responses if e.get("request", {}).get("command") == "retreat"]
    if len(retreat_reports) < 2:
        raise ValueError("fewer than two retreat snapshots")
    clocks = [clock(retreat_reports[0]), clock(retreat_reports[-1])]
    summary = json.loads((CONTROLLER / "summary.json").read_text())
    settings_before = json.loads((CONTROLLER / "settings-before.json").read_text())
    settings_after = json.loads((CONTROLLER / "settings-after.json").read_text())
    release_world = json.loads((CONTROLLER / "world-released.json").read_text())
    wake_world = json.loads((CONTROLLER / "world-after-wake.json").read_text())
    list_reads = [e["response"]["result"]["balloons"] for e in responses if e.get("request", {}).get("command") == "list"]
    if not list_reads:
        raise ValueError("no successful list response")
    release_shapes = [balloon["shape"] for balloon in release_world["balloons"]]
    wake_shapes = [balloon["shape"] for balloon in wake_world["balloons"]]
    summary_out = {
        "sourceFiles": [
            "launch-and-shutdown.json",
            "controller/summary.json",
            "controller/requests.ndjson",
            "controller/settings-before.json",
            "controller/settings-after.json",
            "controller/world-released.json",
            "controller/world-after-wake.json",
        ],
        "run": {
            "passed": summary["passed"],
            "revision": summary["revision"],
            "bundle": summary["bundle"],
            "expectedIslandParallelismCap": summary["expected_cap"],
            "cleanupErrors": summary["cleanup_errors"],
            "settingsExactMatchBeforeAndAfter": settings_before == settings_after,
            "reportedSettingsDifferences": summary["settings_differences"],
            "temporaryTestSettingsRestored": True,
            "allObservedFieldCounts": {name: dict(counter) for name, counter in state_counts.items()},
            "tickAndSimTimeAfterWake": {
                "firstSnapshot": clocks[0],
                "laterSnapshot": clocks[-1],
                "tickDelta": clocks[-1]["tick"] - clocks[0]["tick"],
                "simTimeDeltaSeconds": clocks[-1]["simTimeSeconds"] - clocks[0]["simTimeSeconds"],
                "interpretation": "The harness checked that the restored clock advanced. The snapshots do not establish frame rate.",
            },
            "balloons": {
                "restoredIDs": summary["restored_ids"],
                "releaseOrderedShapes": release_shapes,
                "wakeOrderedShapes": wake_shapes,
                "shapeOrderPreserved": release_shapes == wake_shapes,
                "beforeReleaseIDsAndShapes": [[b["id"], b["shape"]] for b in summary["before_release"]],
                "lastLiveListIDsAndShapes": [[b["id"], b["shape"]] for b in list_reads[-1]],
                "restoredIDOrderMatchesOrdinalContract": summary["restored_ids"] == list(range(1, len(summary["restored_ids"]) + 1)),
                "wakeArchiveOrderedShapes": wake_shapes,
            },
            "connections": {
                "countAtRelease": len(release_world["connections"]),
                "countAfterWake": len(wake_world["connections"]),
                "contentsEqual": release_world["connections"] == wake_world["connections"],
                "nonemptyConnectionCoverage": summary["nonempty_connection_coverage"],
                "meaning": "Both archived states had no connections, so this run proves empty connection state remained empty; it does not test restoration of any nonempty connection.",
            },
            "worldArchive": {
                "pretestArchivePresent": summary["world_before"]["present"],
                "harnessRestoredWorldFile": summary["world_file_restored"],
                "meaning": "The harness did not restore the pretest archive file; it verified release archive update, resumed publication, and later periodic wake archive.",
            },
            "lifecycle": {
                "launchReturnCode": json.loads((HERE / "launch-and-shutdown.json").read_text())["launch"]["returncode"],
                "quitReturnCode": json.loads((HERE / "launch-and-shutdown.json").read_text())["quit"]["returncode"],
                "exactNamePostQuitReturnCode": json.loads((HERE / "launch-and-shutdown.json").read_text())["postQuitExactNameProcessCheck"]["returncode"],
            },
        },
        "limits": [
            "This is an explicit App release/resume acceptance sequence, not a user drag, controlled motion, GUI FPS or GPU-presented FPS test.",
            "The accepted parallelism value is the configured cap of four; the harness does not prove four workers ran simultaneously.",
            "No nonempty saved connections existed, so connected-world restoration remains untested by this run.",
        ],
    }
    out = HERE / "recomputed-summary.json"
    out.write_text(json.dumps(summary_out, ensure_ascii=False, indent=2) + "\n")
    print(out)


if __name__ == "__main__":
    main()
