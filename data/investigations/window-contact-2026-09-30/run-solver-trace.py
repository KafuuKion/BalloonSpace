#!/usr/bin/env python3
"""Bounded one-run diagnostic with explicit child PID, UTC and partial-output preservation."""
import datetime
import json
import subprocess
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[2]
frames = int(sys.argv[1]) if len(sys.argv) > 1 else 22
name = "bunny-ground-angle90-036-first-slow-trace" if frames == 22 else f"bunny-ground-angle90-036-frame{frames}-trace"
command = ["/tmp/window-contact-traced-probe-20260930", str(ROOT), "bunny", "0.36", str(frames), str(HERE / (name + ".ndjson")), "free", "90", str(1 / 60), "wide", "0", "ground", "0"]
utc = lambda: datetime.datetime.now(datetime.timezone.utc).isoformat()
metadata = {"taskID": "WINDOW-CONTACT-FIRST-SLOW-20260930", "startedUTC": utc(), "command": command, "wallTimeLimitSeconds": 30, "sourceRevision": "955608d6356656a406f73a9c2e8a39c7d924ce54", "framesRequested": frames}
with (HERE / (name + "-outer.ndjson")).open("w") as stderr:
    child = subprocess.Popen(command, stdout=subprocess.PIPE, stderr=stderr, text=True)
    metadata["pid"] = child.pid
    (HERE / (name + "-run.json")).write_text(json.dumps(metadata, indent=2) + "\n")
    try:
        child.communicate(timeout=30)
        metadata["status"] = "completed" if child.returncode == 0 else "failed"
    except subprocess.TimeoutExpired:
        child.terminate()
        child.communicate(timeout=5)
        metadata["status"] = "interrupted-at-wall-time-limit"
    metadata["returnCode"] = child.returncode
metadata["finishedUTC"] = utc()
(HERE / (name + "-run.json")).write_text(json.dumps(metadata, indent=2) + "\n")
print(json.dumps(metadata, indent=2))
