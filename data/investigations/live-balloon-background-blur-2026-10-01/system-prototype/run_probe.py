#!/usr/bin/env python3
"""Launch only the isolated blur prototype, bounded to at most 300 seconds."""
from __future__ import annotations

import argparse
import json
import os
from pathlib import Path
import shlex
import signal
import subprocess
import sys
import time
from datetime import datetime, timezone

ROOT = Path(__file__).resolve().parents[4]
AREA = ROOT / "data/investigations/live-balloon-background-blur-2026-10-01/system-prototype"
APP = ROOT / ".build-system-blur-prototype/LiveBackgroundBlurPrototype.app"
BINARY = APP / "Contents/MacOS/LiveBackgroundBlurPrototype"
RUNS = AREA / "native-runs"


def now() -> str:
    return datetime.now(timezone.utc).isoformat()


def matching_pid(evidence: Path) -> int | None:
    result = subprocess.run(["ps", "-axo", "pid=,command="], check=True, capture_output=True, text=True)
    for line in result.stdout.splitlines():
        fields = line.strip().split(maxsplit=1)
        if len(fields) != 2:
            continue
        try:
            pid = int(fields[0])
            argv = shlex.split(fields[1])
        except (ValueError, OSError):
            continue
        if not argv or Path(argv[0]).resolve() != BINARY.resolve():
            continue
        if "--evidence-dir" in argv:
            index = argv.index("--evidence-dir")
            if len(argv) > index + 1 and Path(argv[index + 1]).resolve() == evidence.resolve():
                return pid
        if any(arg == "--evidence-dir=" + str(evidence) for arg in argv):
            return pid
    return None


def process_alive(pid: int, evidence: Path) -> bool:
    try:
        os.kill(pid, 0)
    except ProcessLookupError:
        return False
    return matching_pid(evidence) == pid


def stop_owned_process(pid: int, evidence: Path) -> str:
    if not process_alive(pid, evidence):
        return "already_exited"
    os.kill(pid, signal.SIGTERM)
    deadline = time.monotonic() + 5
    while time.monotonic() < deadline:
        if not process_alive(pid, evidence):
            return "terminated_exact_child"
        time.sleep(0.1)
    if process_alive(pid, evidence):
        os.kill(pid, signal.SIGKILL)
        return "killed_exact_child_after_timeout"
    return "terminated_exact_child"


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--timeout-seconds", type=int, default=300)
    args = parser.parse_args()
    timeout = min(max(args.timeout_seconds, 1), 300)
    if not APP.is_dir() or not BINARY.is_file():
        raise SystemExit("prototype App bundle is missing; run compile.sh first")
    RUNS.mkdir(parents=True, exist_ok=True)
    stamp = datetime.now(timezone.utc).strftime("%Y%m%dT%H%M%SZ")
    evidence = RUNS / f"run-{stamp}-{os.getpid()}"
    evidence.mkdir()
    report_path = evidence / "runner.json"
    auto_exit = max(1, min(timeout - 15, 300))
    report = {
        "started_utc": now(),
        "app_bundle": str(APP),
        "binary": str(BINARY),
        "bundle_identifier": "dev.kion.balloonspace.blur-prototype",
        "evidence_dir": str(evidence),
        "timeout_seconds": timeout,
        "app_auto_exit_seconds": auto_exit,
        "screenshots": False,
        "interaction_injected": False,
        "performance_sampling": False,
    }
    run_started = time.monotonic()
    open_result = subprocess.run(
        ["open", "-n", "-a", str(APP), "--args", "--evidence-dir", str(evidence), f"--auto-exit-seconds={auto_exit}"],
        capture_output=True,
        text=True,
        timeout=15,
    )
    report["open_exit_code"] = open_result.returncode
    report["open_stderr"] = open_result.stderr.strip()
    deadline = run_started + timeout
    pid = None
    ready = False
    stop_action = "natural_exit"
    try:
        while time.monotonic() < deadline:
            pid = matching_pid(evidence)
            try:
                events = [json.loads(line) for line in (evidence / "events.ndjson").read_text(encoding="utf-8").splitlines() if line.strip()]
            except (FileNotFoundError, json.JSONDecodeError):
                events = []
            if pid is not None and any(item.get("event") == "started" for item in events):
                ready = True
                print(f"BLUR_PROTOTYPE_READY {evidence}", flush=True)
                break
            if open_result.returncode != 0:
                break
            time.sleep(0.1)
        report["ready"] = ready
        report["owned_pid"] = pid
        while pid is not None and time.monotonic() < deadline and process_alive(pid, evidence):
            time.sleep(0.25)
        if pid is not None and process_alive(pid, evidence):
            stop_action = stop_owned_process(pid, evidence)
            report["timeout_reached"] = True
    except KeyboardInterrupt:
        if pid is not None:
            stop_action = stop_owned_process(pid, evidence)
        report["interrupted"] = True
    finally:
        report["stop_action"] = stop_action
        report["finished_utc"] = now()
        try:
            events = [json.loads(line) for line in (evidence / "events.ndjson").read_text(encoding="utf-8").splitlines() if line.strip()]
        except (FileNotFoundError, json.JSONDecodeError):
            events = []
        report["event_counts"] = {name: sum(item.get("event") == name for item in events) for name in ("started", "route_changed", "radius_changed", "termination")}
        report["events_file_present"] = (evidence / "events.ndjson").is_file()
        report_path.write_text(json.dumps(report, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
        print(json.dumps({"evidence_dir": str(evidence), "ready": report.get("ready", False), "event_counts": report["event_counts"], "stop_action": stop_action}, ensure_ascii=False), flush=True)
    return 0 if ready and report["event_counts"]["started"] == 1 and report["event_counts"]["termination"] == 1 else 1


if __name__ == "__main__":
    raise SystemExit(main())
