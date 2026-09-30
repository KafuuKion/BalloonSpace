#!/usr/bin/env python3
"""Capture short read-only RAM/CPU samples for one red_runner job tree."""

from __future__ import annotations

import argparse
import json
import re
import subprocess
import sys
import time
from datetime import datetime, timezone
from pathlib import Path
from typing import Any


def run(argv: list[str]) -> dict[str, Any]:
    try:
        result = subprocess.run(argv, capture_output=True, text=True, check=False)
        return {
            "available": True,
            "returncode": result.returncode,
            "stdout": result.stdout.strip(),
            "stderr": result.stderr.strip(),
        }
    except OSError as exc:
        return {"available": False, "returncode": None, "stdout": "", "stderr": str(exc)}


def parse_pids(result: dict[str, Any]) -> list[int]:
    if not result["available"] or result["returncode"] not in (0, 1):
        return []
    return [int(value) for value in re.findall(r"(?m)^\s*(\d+)\s*$", result["stdout"])]


def process_tree(job_path: str) -> dict[str, Any]:
    # Match only the specified runner and job path. Never print or persist other processes.
    root_query = run(["pgrep", "-f", rf"red_runner\.py.*{re.escape(job_path)}"])
    roots = parse_pids(root_query)
    pids: set[int] = set(roots)
    frontier = list(roots)
    child_queries: list[dict[str, Any]] = []
    while frontier:
        parent = frontier.pop()
        query = run(["pgrep", "-P", str(parent)])
        child_queries.append({"parent_pid": parent, **query})
        children = parse_pids(query)
        for child in children:
            if child not in pids:
                pids.add(child)
                frontier.append(child)

    if pids:
        ps = run(["ps", "-p", ",".join(str(pid) for pid in sorted(pids)), "-o", "pid=,ppid=,rss=,%cpu=,comm="])
        processes = []
        if ps["available"] and ps["returncode"] == 0:
            for line in ps["stdout"].splitlines():
                fields = line.split(None, 4)
                if len(fields) == 5:
                    processes.append({
                        "pid": int(fields[0]),
                        "ppid": int(fields[1]),
                        "rss_kb": int(fields[2]),
                        "cpu_percent": float(fields[3]),
                        "command": fields[4],
                    })
    else:
        ps = {"available": False, "returncode": None, "stdout": "", "stderr": "No target PID discovered; process details not queried."}
        processes = []

    return {
        "target_job_path": job_path,
        "root_query": root_query,
        "root_pids": roots,
        "child_queries": child_queries,
        "pid_set": sorted(pids),
        "ps_query": ps,
        "processes": processes,
    }


def system_memory() -> dict[str, Any]:
    total = run(["sysctl", "-n", "hw.memsize"])
    vm = run(["vm_stat"])
    swap = run(["sysctl", "vm.swapusage"])
    total_bytes = None
    if total["available"] and total["returncode"] == 0:
        try:
            total_bytes = int(total["stdout"].strip())
        except ValueError:
            pass
    vm_summary: dict[str, Any] = {}
    if vm["available"] and vm["returncode"] == 0:
        page_size_match = re.search(r"page size of ([\d,]+) bytes", vm["stdout"])
        if page_size_match:
            vm_summary["page_size_bytes"] = int(page_size_match.group(1).replace(",", ""))
        for label, value in re.findall(r"(?m)^([^\n:]+):\s*([\d,]+)\.?\s*$", vm["stdout"]):
            key = label.strip().lower().replace(" ", "_").replace("-", "_").replace('"', "")
            vm_summary[key] = int(value.replace(",", ""))
    return {
        "total_ram_bytes": total_bytes,
        "total_ram_query": total,
        "vm_stat_summary": vm_summary,
        "vm_stat": vm,
        "swap_usage": swap,
    }


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--job-path", default="/private/tmp/balloon-red-full-20260930-29b328d")
    parser.add_argument("--samples", type=int, default=5)
    parser.add_argument("--interval-seconds", type=float, default=1.0)
    parser.add_argument("--output", type=Path, default=Path("data/investigations/island-parallel-2026-09-30/red-resource-sample.json"))
    args = parser.parse_args()
    if args.samples < 1 or args.interval_seconds < 0:
        parser.error("samples must be >= 1 and interval-seconds must be >= 0")

    snapshots = []
    for index in range(args.samples):
        snapshots.append({
            "sample_index": index + 1,
            "sampled_at_utc": datetime.now(timezone.utc).isoformat(),
            "target_process_tree": process_tree(args.job_path),
            "system_memory": system_memory(),
        })
        if index + 1 < args.samples:
            time.sleep(args.interval_seconds)

    report = {
        "schema_version": 1,
        "purpose": "Read-only short RAM/CPU sample scoped to one red_runner job tree; system totals are aggregate only.",
        "samples_requested": args.samples,
        "interval_seconds": args.interval_seconds,
        "sampling_started_at_utc": snapshots[0]["sampled_at_utc"] if snapshots else None,
        "sampling_ended_at_utc": snapshots[-1]["sampled_at_utc"] if snapshots else None,
        "job_path": args.job_path,
        "sampled_at_utc": datetime.now(timezone.utc).isoformat(),
        "target_process_tree_access": "available" if any(s["target_process_tree"]["processes"] for s in snapshots) else "unavailable",
        "snapshots": snapshots,
    }
    output = args.output.expanduser().resolve()
    output.parent.mkdir(parents=True, exist_ok=True)
    output.write_text(json.dumps(report, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")
    print(json.dumps({
        "output": str(output),
        "samples": len(snapshots),
        "target_process_tree_access": report["target_process_tree_access"],
        "total_ram_bytes": [s["system_memory"]["total_ram_bytes"] for s in snapshots],
    }, indent=2, ensure_ascii=False))
    return 0


if __name__ == "__main__":
    sys.exit(main())
