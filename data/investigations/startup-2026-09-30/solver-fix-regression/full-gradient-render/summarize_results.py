#!/usr/bin/env python3
"""Summarize completed second-round regression logs; run only after root authorizes readback."""

from __future__ import annotations

import json
import pathlib
import re

ROOT = pathlib.Path(__file__).resolve().parents[5]
OUT = pathlib.Path(__file__).resolve().parent


def read_text(name: str) -> str:
    path = OUT / name
    if not path.is_file():
        raise SystemExit(f"Required stage evidence is missing: {path}")
    return path.read_text(errors="replace")


metadata_text = read_text("run-metadata.txt")
metadata = {}
for line in metadata_text.splitlines():
    if "=" in line:
        key, value = line.split("=", 1)
        metadata[key] = value

required_fields = [
    "head", "start_utc", "build_start_utc", "build_end_utc", "build_exit",
    "targeted_start_utc", "targeted_end_utc", "targeted_exit",
    "parallel_start_utc", "parallel_end_utc", "parallel_exit",
    "serial_start_utc", "serial_end_utc", "serial_exit", "overall_exit", "run_end_utc",
]
missing = [field for field in required_fields if field not in metadata]
if missing:
    raise SystemExit("Run is not complete; metadata fields missing: " + ", ".join(missing))

logs = {name: read_text(name) for name in ("release-build.log", "targeted.log", "parallel.log", "gui-serial.log")}


def progress_endpoint(log: str):
    matches = re.findall(r"^\[(\d+)/(\d+)\]", log, flags=re.MULTILINE)
    if not matches:
        return None
    current, total = max((int(current), int(total)) for current, total in matches)
    return {"current": current, "total": total, "meaning": "SwiftPM runner progress only; not XCTest execution or skip totals"}


serial_test_summaries = re.findall(
    r"Executed\s+(\d+)\s+tests?,\s+with\s+(\d+)\s+tests?\s+skipped\s+and\s+(\d+)\s+failures?",
    logs["gui-serial.log"],
)
if not serial_test_summaries:
    raise SystemExit("Serial XCTest summary not found; preserve logs and inspect manually")
reported_count, skipped_count, failure_count = map(int, serial_test_summaries[-1])
skip_lines = [line.strip() for line in logs["gui-serial.log"].splitlines() if "Test skipped -" in line]

stages = {
    "build": {key: metadata[key] for key in ("build_start_utc", "build_end_utc", "build_exit")},
    "targeted": {key: metadata[key] for key in ("targeted_start_utc", "targeted_end_utc", "targeted_exit")},
    "parallel": {
        **{key: metadata[key] for key in ("parallel_start_utc", "parallel_end_utc", "parallel_exit")},
        "swiftpm_progress": progress_endpoint(logs["parallel.log"]),
    },
    "serial": {
        **{key: metadata[key] for key in ("serial_start_utc", "serial_end_utc", "serial_exit")},
        "xctest_reported_test_count_including_skips": reported_count,
        "xctest_skipped": skipped_count,
        "xctest_failures": failure_count,
        "skip_details": skip_lines,
    },
}

targeted_progress = progress_endpoint(logs["targeted.log"])
result = {
    "head": metadata["head"],
    "start_utc": metadata["start_utc"],
    "end_utc": metadata["run_end_utc"],
    "overall_exit": int(metadata["overall_exit"]),
    "stages": stages,
    "targeted_swiftpm_progress": targeted_progress,
    "interpretation_boundary": (
        "SwiftPM progress is reported separately and is not converted to executed/skip counts. "
        "Only the final serial XCTest summary supplies an actual reported count, skip count, and failure count."
    ),
}

(OUT / "results-summary.json").write_text(json.dumps(result, indent=2, ensure_ascii=False) + "\n")
print(json.dumps(result, indent=2, ensure_ascii=False))
