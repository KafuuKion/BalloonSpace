#!/usr/bin/env python3
"""Compile once, then check pending candidate bundle/storage and unchanged SVG draft/parser behavior."""
import hashlib
import json
import os
from pathlib import Path
import re
import subprocess
import sys
import time
from datetime import datetime, timezone
import xml.etree.ElementTree as ET

PROJECT = Path(__file__).resolve().parents[2]
OUTPUT = Path(__file__).resolve().parent / (sys.argv[1] if len(sys.argv) > 1 else "integration-release-v11-candidate-bundle-storage")
OUTPUT.mkdir(parents=True, exist_ok=False)
ENV = os.environ.copy()
for key in list(ENV):
    if key.startswith(("BALLOON_", "WORLD2_", "G_PRODUCT_")):
        ENV.pop(key)
ENV["SWIFTPM_MODULECACHE_OVERRIDE"] = str(PROJECT / ".build/module-cache")
ENV["CLANG_MODULE_CACHE_PATH"] = str(PROJECT / ".build/module-cache")
SUITES = {"CustomShapeStoreTests": PROJECT / "Tests/BalloonSpaceTests/CustomShapeStoreTests.swift", "CustomShapeImportPreviewTests": PROJECT / "Tests/BalloonSpaceTests/CustomShapeImportPreviewTests.swift", "SVGOutlineReaderTests": PROJECT / "Tests/BalloonMeshKitTests/SVGOutlineReaderTests.swift"}
SUITES.update({name: PROJECT / f"Tests/BalloonSpaceTests/{name}.swift" for name in ["CustomShapeDraftStoreTests", "CustomShapeDraftUIModelTests"]})
SUITES["CustomShapeGeometryInputTests"] = PROJECT / "Tests/BalloonSpaceTests/CustomShapeGeometryInputTests.swift"
SUITES.update({name: PROJECT / f"Tests/BalloonSpaceTests/{name}.swift" for name in ["CustomShapeCandidateBundleTests", "CustomShapeCandidateStoreTests"]})
GEOMETRY = ["testRoundPartition", "testDumbbellPartitionFindsNeck", "testAnnulusSectors", "testRoundKeyframesAndAreaTables", "testTriangulationCoversPolygonAndMeanValueCoordinatesReproducePoints"]
EXPECTED = {suite + "/" + method for suite, path in SUITES.items() for method in re.findall(r"func (test\w+)\(", path.read_text())} | {"MeshKitTests/" + method for method in GEOMETRY}
FILTER = r"(^|\.)((" + "|".join(SUITES) + r")/|MeshKitTests/(" + "|".join(GEOMETRY) + r")$)"

def inputs():
    paths = [PROJECT / "Package.swift"]
    for folder in ["Sources", "Tests", "Resources"]:
        paths.extend(path for path in (PROJECT / folder).rglob("*") if path.is_file())
    return {str(path.relative_to(PROJECT)): hashlib.sha256(path.read_bytes()).hexdigest() for path in sorted(paths)}

before = inputs()
(OUTPUT / "inputs-before.json").write_text(json.dumps(before, indent=2) + "\n")
execution = {"started_utc": datetime.now(timezone.utc).isoformat(), "head": subprocess.check_output(["git", "rev-parse", "HEAD"], cwd=PROJECT, text=True).strip(), "build_workers": 4, "test_workers": 9, "cache_environment": {key: ENV[key] for key in ["SWIFTPM_MODULECACHE_OVERRIDE", "CLANG_MODULE_CACHE_PATH"]}, "expected_methods": sorted(EXPECTED), "app_started": False, "physics_or_performance_tests": False, "stages": []}
commands = [("build", ["swift", "build", "--disable-sandbox", "-c", "release", "--build-tests", "--jobs", "4", "-Xswiftc", "-enable-testing"], 900), ("tests", ["swift", "test", "--disable-sandbox", "-c", "release", "--skip-build", "-Xswiftc", "-enable-testing", "--parallel", "--num-workers", "9", "--filter", FILTER, "--xunit-output", str(OUTPUT / "tests.xml")], 300)]
for name, command, timeout in commands:
    print("Starting " + name, flush=True)
    started = time.monotonic()
    with (OUTPUT / (name + ".log")).open("w") as log:
        try:
            code = subprocess.run(command, cwd=PROJECT, env=ENV, stdout=log, stderr=subprocess.STDOUT, timeout=timeout).returncode
        except subprocess.TimeoutExpired:
            code = "timeout"
    execution["stages"].append({"name": name, "command": command, "exit_code": code, "elapsed_seconds": time.monotonic() - started})
    (OUTPUT / "execution.json").write_text(json.dumps(execution, indent=2) + "\n")
    print(f"Completed {name}: {code}", flush=True)
    if code != 0:
        break
after = inputs()
(OUTPUT / "inputs-after.json").write_text(json.dumps(after, indent=2) + "\n")
execution["finished_utc"] = datetime.now(timezone.utc).isoformat()
execution["inputs_unchanged"] = before == after
execution["changed_inputs"] = sorted(key for key in set(before) | set(after) if before.get(key) != after.get(key))
(OUTPUT / "execution.json").write_text(json.dumps(execution, indent=2) + "\n")
summary = {"expected": sorted(EXPECTED), "execution_complete": len(execution["stages"]) == 2 and all(stage["exit_code"] == 0 for stage in execution["stages"]), "inputs_unchanged": before == after}
if (OUTPUT / "tests.xml").exists():
    cases = list(ET.parse(OUTPUT / "tests.xml").getroot().iter("testcase"))
    actual = [case.get("classname", "").split(".")[-1] + "/" + case.get("name", "") for case in cases]
    summary.update(executed=len(cases), actual=actual, missing=sorted(EXPECTED - set(actual)), unexpected=sorted(set(actual) - EXPECTED), failures=sum(len(case.findall("failure")) for case in cases), errors=sum(len(case.findall("error")) for case in cases), skipped=sum(len(case.findall("skipped")) for case in cases))
    summary["passed"] = summary["execution_complete"] and before == after and set(actual) == EXPECTED and len(actual) == len(EXPECTED) and summary["failures"] == summary["errors"] == summary["skipped"] == 0
else:
    summary["passed"] = False
(OUTPUT / "summary.json").write_text(json.dumps(summary, indent=2) + "\n")
print(json.dumps({key: value for key, value in summary.items() if key not in ["actual", "expected"]}), flush=True)
raise SystemExit(0 if summary["passed"] else 1)
