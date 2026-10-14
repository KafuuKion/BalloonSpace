#!/usr/bin/env python3
"""Build once, then run independent storage tests; never start the application."""
import hashlib
import json
import os
from pathlib import Path
import re
import subprocess
import sys
import time
from datetime import datetime, timezone

PROJECT = Path(__file__).resolve().parents[3]
OUTPUT = Path(__file__).resolve().parent / (sys.argv[1] if len(sys.argv) > 1 else "release-validation-v1")
OUTPUT.mkdir(parents=True, exist_ok=False)
ENV = os.environ.copy()
ENV["SWIFTPM_MODULECACHE_OVERRIDE"] = str(PROJECT / ".build/module-cache")
ENV["CLANG_MODULE_CACHE_PATH"] = str(PROJECT / ".build/module-cache")

def fingerprints():
    paths = [PROJECT / "Package.swift"]
    for folder in ["Sources", "Tests", "Resources"]:
        paths.extend(p for p in (PROJECT / folder).rglob("*") if p.is_file())
    return {str(p.relative_to(PROJECT)): hashlib.sha256(p.read_bytes()).hexdigest() for p in sorted(paths)}

before = fingerprints()
(OUTPUT / "inputs-before.json").write_text(json.dumps(before, indent=2) + "\n")
expected = re.findall(r"func (test\w+)\(", (PROJECT / "Tests/BalloonSpaceTests/CustomShapeStoreTests.swift").read_text())
execution = {"started_utc": datetime.now(timezone.utc).isoformat(), "head": subprocess.check_output(["git", "rev-parse", "HEAD"], cwd=PROJECT, text=True).strip(), "expected_methods": expected, "app_started": False, "build_workers": 4, "test_workers": 9, "cache_environment": {key: ENV[key] for key in ["SWIFTPM_MODULECACHE_OVERRIDE", "CLANG_MODULE_CACHE_PATH"]}, "stages": []}

commands = [
    ("build", ["swift", "build", "--disable-sandbox", "-c", "release", "--build-tests", "--jobs", "4", "-Xswiftc", "-enable-testing"], 900),
    ("storage-tests", ["swift", "test", "--disable-sandbox", "-c", "release", "--skip-build", "-Xswiftc", "-enable-testing", "--parallel", "--num-workers", "9", "--filter", "(^|\\.)CustomShapeStoreTests/", "--xunit-output", str(OUTPUT / "tests.xml")], 300),
]
for name, command, timeout in commands:
    started = time.monotonic()
    print("Starting " + name, flush=True)
    with (OUTPUT / (name + ".log")).open("w") as log:
        try:
            result = subprocess.run(command, cwd=PROJECT, env=ENV, stdout=log, stderr=subprocess.STDOUT, timeout=timeout)
            code = result.returncode
        except subprocess.TimeoutExpired:
            code = "timeout"
    execution["stages"].append({"name": name, "command": command, "exit_code": code, "elapsed_seconds": time.monotonic() - started})
    (OUTPUT / "execution.json").write_text(json.dumps(execution, indent=2) + "\n")
    print(f"Completed {name}: {code}", flush=True)
    if code != 0:
        break
after = fingerprints()
(OUTPUT / "inputs-after.json").write_text(json.dumps(after, indent=2) + "\n")
execution["finished_utc"] = datetime.now(timezone.utc).isoformat()
execution["inputs_unchanged"] = before == after
execution["changed_inputs"] = sorted(k for k in set(before) | set(after) if before.get(k) != after.get(k))
(OUTPUT / "execution.json").write_text(json.dumps(execution, indent=2) + "\n")
raise SystemExit(0 if len(execution["stages"]) == 2 and all(stage["exit_code"] == 0 for stage in execution["stages"]) and before == after else 1)
