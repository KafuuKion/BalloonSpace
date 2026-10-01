#!/usr/bin/env python3
"""Build once, then run a selected render or pure-function regression stage."""
import argparse
from datetime import datetime, timezone
import hashlib
import json
import os
from pathlib import Path
import subprocess
import time
from test_results import read_results

ROOT = Path(__file__).resolve().parents[3]
HERE = Path(__file__).resolve().parent
parser = argparse.ArgumentParser()
parser.add_argument("label", choices=["old-red", "new-green-metal", "new-green-functions"])
parser.add_argument("--filter", required=True)
parser.add_argument("--build", action="store_true")
parser.add_argument("--expect-failures", type=int, default=0)
args = parser.parse_args()
OUT = HERE / args.label
OUT.mkdir(exist_ok=False)


def stamp():
    return datetime.now(timezone.utc).isoformat()


def sha(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def save(name, value):
    (OUT / name).write_text(json.dumps(value, ensure_ascii=False, indent=2) + "\n")


def inputs():
    files = [ROOT / "Package.swift"]
    for name in ["Sources", "Tests", "Resources", "packaging"]:
        files.extend(p for p in (ROOT / name).rglob("*") if p.is_file() and not p.is_symlink() and p.name != ".DS_Store")
    return {str(p.relative_to(ROOT)): sha(p) for p in sorted(files)}


frozen = inputs()
baseline = json.loads((HERE / "implementation/baseline.json").read_text())
source_path = "Sources/BalloonSpace/BalloonRenderer.swift"
if args.label == "old-red":
    assert frozen[source_path] == baseline["source_sha256"], "The old-shader control must precede production changes."
    assert args.expect_failures > 0
else:
    assert frozen[source_path] != baseline["source_sha256"], "Green stages require the actual candidate shader."
    assert args.expect_failures == 0
env = os.environ.copy()
for key in list(env):
    if key.startswith(("BALLOON_", "WORLD2_", "G_PRODUCT_")):
        env.pop(key)
env["SWIFTPM_MODULECACHE_OVERRIDE"] = str(ROOT / ".build/module-cache")
env["CLANG_MODULE_CACHE_PATH"] = str(ROOT / ".build/module-cache")
env["BALLOON_DEFLATED_OPACITY_OUTPUT_DIR"] = str(OUT / "pixels")
save("inputs-before.json", frozen)
workers = 9 if args.label == "new-green-functions" else 1
report = {"started_at": stamp(), "head": subprocess.check_output(["git", "rev-parse", "HEAD"], cwd=ROOT, text=True).strip(), "status": "running", "source_sha256": frozen[source_path], "runner_sha256": sha(Path(__file__)), "build_workers": 4 if args.build else 0, "test_workers": workers, "app_started": False, "physics_or_performance_tests": False, "filter": args.filter, "stages": []}
save("execution.json", report)


def execute(name, command, timeout):
    start = time.monotonic()
    with (OUT / f"{name}.log").open("wb") as log:
        result = subprocess.run(command, cwd=ROOT, env=env, stdout=log, stderr=subprocess.STDOUT, timeout=timeout)
    report["stages"].append({"name": name, "command": command, "exit_code": result.returncode, "elapsed_seconds": time.monotonic() - start})
    save("execution.json", report)
    return result.returncode


try:
    if args.build:
        assert execute("build", ["swift", "build", "--disable-sandbox", "-c", "release", "--build-tests", "--jobs", "4", "-Xswiftc", "-enable-testing"], 600) == 0
    command = ["swift", "test", "--disable-sandbox", "-c", "release", "--skip-build", "-Xswiftc", "-enable-testing", "--filter", args.filter, "--xunit-output", str(OUT / "tests.xml")]
    if workers > 1:
        command.extend(["--parallel", "--num-workers", str(workers)])
    code = execute("tests", command, 300)
    summary = read_results(OUT)
    assert summary["executed"], "A successful process with no matching tests is not evidence."
    summary.update(exit_code=code, expected_failure_count=args.expect_failures)
    plan = json.loads((HERE / "test-plan.json").read_text())[args.label.replace("-", "_")]
    assert set(summary["methods"]) == set(plan["expected_methods"]), "Verify every selected method."
    save("summary.json", summary)
    assert not summary["errors"] and not summary["skipped"]
    assert len(summary["failed_methods"]) == args.expect_failures
    assert code == (1 if args.expect_failures else 0)
    report["status"] = "expected-old-shader-failure-observed" if args.expect_failures else "selected-regressions-passed"
except BaseException as error:
    report.update(status="failed", failure=str(error))
    raise
finally:
    final = inputs()
    report.update(finished_at=stamp(), inputs_unchanged=final == frozen)
    save("inputs-after.json", final)
    save("execution.json", report)
    print(json.dumps(report, ensure_ascii=False), flush=True)
assert report["inputs_unchanged"], "Do not accept results across moving source inputs."
