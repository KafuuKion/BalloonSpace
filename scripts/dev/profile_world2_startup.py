#!/usr/bin/env python3
"""Run the explicit archived-world Release fixture and preserve per-frame measurements."""
import argparse
import csv
import datetime
import hashlib
import json
import os
from pathlib import Path
import re
import statistics
import subprocess

parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument("--frames", type=int, default=600)
parser.add_argument("--workers", type=int, nargs="+", default=[1, 4])
parser.add_argument("--label", default="startup")
args = parser.parse_args()
if args.frames <= 0 or any(worker not in range(1, 9) for worker in args.workers):
    parser.error("frames must be positive and workers must be in 1...8")
if not args.label or any(char not in "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-_" for char in args.label):
    parser.error("label must contain letters, numbers, hyphens or underscores")
root = Path(__file__).resolve().parents[2]
directory = root / "data/investigations/startup-2026-09-30"
bundle = root / "data/build-cache/swiftpm/main/arm64-apple-macosx/release/BalloonSpacePackageTests.xctest"
binary = bundle / "Contents/MacOS/BalloonSpacePackageTests"
xctest = subprocess.check_output(["xcrun", "--find", "xctest"], text=True).strip()
records = []
for workers in args.workers:
    label = f"profile-{args.label}-{args.frames}-workers-{workers}"
    env = os.environ.copy()
    env.update(VECLIB_MAXIMUM_THREADS="1", BALLOON_STARTUP_PROFILE="1", BALLOON_STARTUP_PROFILE_FRAMES=str(args.frames), BALLOON_STARTUP_PROFILE_WORKERS=str(workers), BALLOON_STARTUP_PROFILE_OUTPUT=label + ".csv")
    command = [xctest, "-XCTest", "BalloonSpaceTests.StartupRecoveryTests/testArchivedStartupProfileWhenRequested", str(bundle)]
    started = datetime.datetime.now(datetime.timezone.utc).isoformat()
    with (directory / (label + ".log")).open("w") as output:
        code = subprocess.run(command, stdout=output, stderr=subprocess.STDOUT, env=env, cwd=root).returncode
    rows = list(csv.DictReader((directory / (label + ".csv")).open()))
    walls = sorted(float(row["wall_ms"]) for row in rows)
    record = {"task": label, "workers": workers, "frames": len(rows), "last_world_time": rows[-1]["world_time"] if rows else None, "exit_code": code, "started_utc": started, "ended_utc": datetime.datetime.now(datetime.timezone.utc).isoformat(), "runtime_binary_sha256": hashlib.sha256(binary.read_bytes()).hexdigest(), "sparse_backend": env.get("BALLOON_SPARSE_BACKEND", "accelerate"), "veclib_maximum_threads": env["VECLIB_MAXIMUM_THREADS"], "command": command}
    runtime = re.search(r"startup-profile activeCPUs=(\d+) thermalState=(\d+) qos=(\d+)", (directory / (label + ".log")).read_text())
    if runtime:
        record.update(active_cpus_at_start=int(runtime[1]), thermal_state_at_start=int(runtime[2]), process_qos=int(runtime[3]))
    history = re.search(r"startup-profile windowHistory=(\S+)", (directory / (label + ".log")).read_text())
    if history:
        record["window_history_protocol"] = history[1]
    if walls:
        record.update(p50_ms=statistics.median(walls), p95_ms=walls[int(.95 * len(walls)) - 1], p99_ms=walls[int(.99 * len(walls)) - 1], max_ms=walls[-1])
        for phase, selected in [("first_3_sim_seconds", [row for row in rows if float(row["world_time"]) <= 3]), ("after_3_sim_seconds", [row for row in rows if float(row["world_time"]) > 3])]:
            samples = sorted(float(row["wall_ms"]) for row in selected)
            if samples:
                record[phase] = {"frames": len(samples), "p50_ms": statistics.median(samples), "p95_ms": samples[max(0, int(.95 * len(samples)) - 1)], "max_ms": samples[-1]}
        if "sleeping_balloons" in rows[0]:
            record.update(maximum_sleeping_balloons=max(int(row["sleeping_balloons"]) for row in rows), final_sleeping_balloons=int(rows[-1]["sleeping_balloons"]), first_sleep_world_time=next((row["world_time"] for row in rows if int(row["sleeping_balloons"]) > 0), None), maximum_boundary_speed_m_s=max(float(row["max_boundary_speed_m_s"]) for row in rows))
            fully_sleeping = [row for row in rows if int(row["balloons"]) > 0 and int(row["sleeping_balloons"]) == int(row["balloons"])]
            samples = sorted(float(row["wall_ms"]) for row in fully_sleeping)
            if samples:
                record["fully_sleeping_phase"] = {"frames": len(samples), "first_world_time": fully_sleeping[0]["world_time"], "p50_ms": statistics.median(samples), "p95_ms": samples[max(0, int(.95 * len(samples)) - 1)], "max_ms": samples[-1], "maximum_island_solve_records": max(int(row["island_solve_count"]) for row in fully_sleeping)}
    records.append(record)
    print(json.dumps(record), flush=True)
    (directory / f"profile-{args.label}-{args.frames}-summary.json").write_text(json.dumps(records, indent=2) + "\n")
    if code:
        raise SystemExit(code)
