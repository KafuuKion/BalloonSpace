#!/usr/bin/env python3
"""Run the fixed 40-frame bunny/ground pressure scenario with a 30-second wall limit."""

from __future__ import annotations

import datetime
import json
import pathlib
import subprocess

HERE = pathlib.Path(__file__).resolve().parent
ROOT = HERE.parents[2]
OUT = HERE / "current-local-curvature-precision"
BINARY = pathlib.Path("/tmp/window-contact-probe-local-curvature-precision-20260930")
FRAME_COUNT = 40
NAME = f"bunny-ground-angle90-036-frame{FRAME_COUNT}"
OUTPUT = OUT / f"{NAME}.ndjson"


def utc() -> str:
    return datetime.datetime.now(datetime.timezone.utc).isoformat()


if not (OUT / "build.json").is_file() or not BINARY.is_file():
    raise SystemExit("A successful local-curvature compile record and binary are required")
build = json.loads((OUT / "build.json").read_text())
if build.get("returnCode") != 0 or build.get("baseline") != "740d572":
    raise SystemExit("Compile record does not confirm a successful build against baseline 740d572")
if OUTPUT.exists() or (OUT / f"{NAME}-run.json").exists():
    raise SystemExit(f"Refusing to overwrite existing run evidence for {NAME}")

command = [
    str(BINARY), str(ROOT), "bunny", "0.36", str(FRAME_COUNT), str(OUTPUT),
    "free", "90", str(1.0 / 60.0), "wide", "0", "ground", "0",
]
metadata = {
    "label": "local-curvature precision-guard candidate, same fixed 40-frame condition as current full-gradient pressure run",
    "baseline": "740d572",
    "startedUTC": utc(),
    "command": command,
    "frameCount": FRAME_COUNT,
    "shape": "bunny",
    "speedMetersPerSecond": 0.36,
    "pin": False,
    "rotationDegrees": 90,
    "dtSeconds": 1.0 / 60.0,
    "cornerCase": "wide",
    "tangentSpeedMetersPerSecond": 0.0,
    "ground": True,
    "holdFrames": 0,
    "wallTimeLimitSeconds": 30,
    "timingMetric": "Probe Date wall-clock elapsed fields are not process CPU time",
    "binarySHA256": __import__("hashlib").sha256(BINARY.read_bytes()).hexdigest(),
    "buildRecord": str((OUT / "build.json").relative_to(ROOT)),
}
metadata_path = OUT / f"{NAME}-run.json"
stdout_path = OUT / f"{NAME}-stdout.log"
stderr_path = OUT / f"{NAME}-stderr.log"
with stdout_path.open("w") as stdout, stderr_path.open("w") as stderr:
    child = subprocess.Popen(command, stdout=stdout, stderr=stderr, text=True)
    metadata["pid"] = child.pid
    metadata_path.write_text(json.dumps(metadata, indent=2) + "\n")
    try:
        child.wait(timeout=metadata["wallTimeLimitSeconds"])
        metadata["status"] = "completed" if child.returncode == 0 else "failed"
    except subprocess.TimeoutExpired:
        child.terminate()
        try:
            child.wait(timeout=5)
        except subprocess.TimeoutExpired:
            child.kill()
            child.wait()
        metadata["status"] = "interrupted-at-wall-time-limit"
metadata.update(returnCode=child.returncode, finishedUTC=utc())
metadata_path.write_text(json.dumps(metadata, indent=2) + "\n")
print(json.dumps(metadata, indent=2))
