#!/usr/bin/env python3
"""Launch the isolated AppKit fixture and record the owned child PID and exit status."""

import argparse
import datetime as dt
import json
import os
import plistlib
import subprocess
import uuid
from pathlib import Path


HERE = Path(__file__).resolve().parent
DEFAULT_APP = HERE / "build" / "CustomShapeDraftFixture.app"


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--app", type=Path, default=DEFAULT_APP)
    parser.add_argument("--timeout-seconds", type=int, default=305)
    args = parser.parse_args()
    if not 1 <= args.timeout_seconds <= 305:
        parser.error("timeout must be between 1 and 305 seconds")

    app = args.app.expanduser().resolve()
    info_path = app / "Contents" / "Info.plist"
    executable_path = app / "Contents" / "MacOS" / "CustomShapeDraftFixture"
    with info_path.open("rb") as stream:
        info = plistlib.load(stream)
    bundle_id = info.get("CFBundleIdentifier")
    if bundle_id != "dev.kion.balloonspace.svg-draft-ui-fixture":
        raise SystemExit(f"unexpected bundle identifier: {bundle_id!r}")
    if not executable_path.is_file():
        raise SystemExit(f"missing fixture executable: {executable_path}")

    stamp = dt.datetime.now(dt.timezone.utc).strftime("%Y%m%dT%H%M%S.%fZ")
    run_dir = HERE / "runs" / f"{stamp}-{uuid.uuid4().hex[:8]}"
    run_dir.mkdir(parents=True, exist_ok=False)
    environment = os.environ.copy()
    for key in list(environment):
        if key.startswith(("BALLOON_", "WORLD2_", "G_PRODUCT_")):
            environment.pop(key)
    environment["BALLOON_DRAFT_FIXTURE_RUN_DIR"] = str(run_dir)
    started = dt.datetime.now(dt.timezone.utc)
    log = (run_dir / "app.log").open("w")
    process = subprocess.Popen([str(executable_path)], cwd=HERE, env=environment, stdout=log, stderr=subprocess.STDOUT)
    initial = {"pid": process.pid, "run_directory": str(run_dir), "started_at": started.isoformat(), "app_path": str(app), "bundle_id": bundle_id}
    (run_dir / "launch.json").write_text(json.dumps(initial, indent=2) + "\n")
    print(json.dumps(initial), flush=True)
    timed_out = False
    try:
        exit_code = process.wait(timeout=args.timeout_seconds)
    except subprocess.TimeoutExpired:
        timed_out = True
        process.terminate()
        try:
            exit_code = process.wait(timeout=5)
        except subprocess.TimeoutExpired:
            process.kill()
            exit_code = process.wait()
    finished = dt.datetime.now(dt.timezone.utc)
    log.close()

    result = {
        "bundle_id": bundle_id,
        "app_path": str(app),
        "pid": process.pid,
        "started_at": started.isoformat(),
        "finished_at": finished.isoformat(),
        "exit_code": exit_code,
        "timed_out": timed_out,
        "runner_timeout_seconds": args.timeout_seconds,
        "automatic_app_timeout_seconds": 300,
        "event_log": str(run_dir / "native-events.jsonl"),
        "run_directory": str(run_dir),
    }
    (run_dir / "execution.json").write_text(json.dumps(result, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    print(json.dumps(result, ensure_ascii=False, indent=2))
    return 124 if timed_out else (exit_code or 0)


if __name__ == "__main__":
    raise SystemExit(main())
