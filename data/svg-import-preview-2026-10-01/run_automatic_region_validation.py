#!/usr/bin/env python3
"""Build once, test standard neck boundary plus cut/coordinate/Reader dependencies, preserve evidence."""
from datetime import datetime, timezone
import hashlib
import json
import os
from pathlib import Path
import re
import subprocess
import sys
import time
import xml.etree.ElementTree as ET

ROOT = Path(__file__).resolve().parents[2]
OUT = Path(__file__).resolve().parent / (sys.argv[1] if len(sys.argv) > 1 else "integration-release-v16-automatic-region")
OUT.mkdir(parents=True, exist_ok=False)
ENV = os.environ.copy()
for key in list(ENV):
    if key.startswith(("BALLOON_", "WORLD2_", "G_PRODUCT_")):
        ENV.pop(key)
ENV["SWIFTPM_MODULECACHE_OVERRIDE"] = str(ROOT / ".build/module-cache")
ENV["CLANG_MODULE_CACHE_PATH"] = str(ROOT / ".build/module-cache")
SUITES = {name: ROOT / "Tests/BalloonSpaceTests" / (name + ".swift") for name in ["CustomShapeAutomaticRegionPreparationTests", "CustomShapeStandardMeshSeedExporterTests", "CustomShapeStandardMeshBuilderTests", "CustomShapeStandardNeckBoundaryTests", "CustomShapeNeckCutGeometryTests", "CustomShapeGeometryInputTests"]}
SUITES["SVGOutlineReaderTests"] = ROOT / "Tests/BalloonMeshKitTests/SVGOutlineReaderTests.swift"
EXPECTED = {suite + "/" + method for suite, path in SUITES.items() for method in re.findall(r"func\s+(test\w+)\s*\(", path.read_text())}
FILTER = r"(^|\.)(" + "|".join(SUITES) + r")/"

def save(path, value):
    path.write_text(json.dumps(value, indent=2) + "\n")

def inputs():
    paths = [ROOT / "Package.swift"]
    for folder in ["Sources", "Tests", "Resources"]:
        paths += [p for p in (ROOT / folder).rglob("*") if p.is_file()]
    return {str(p.relative_to(ROOT)): hashlib.sha256(p.read_bytes()).hexdigest() for p in sorted(paths)}

before = inputs()
save(OUT / "inputs-before.json", before)
previous = json.loads((Path(__file__).resolve().parent / "integration-release-v15b-standard-seed/inputs-after.json").read_text())
old_drift = sorted(p for p, h in previous.items() if before.get(p) != h)
new_paths = sorted(set(before) - set(previous))
assert old_drift == ["Sources/BalloonSpace/CustomShapeStandardMeshBuilder.swift"], old_drift
assert new_paths == ["Sources/BalloonMeshKit/PreservingPartitioner.swift", "Sources/BalloonSpace/CustomShapeAutomaticRegionPreparation.swift", "Tests/BalloonSpaceTests/CustomShapeAutomaticRegionPreparationTests.swift"], new_paths
record = {"startedUTC": datetime.now(timezone.utc).isoformat(), "baselineHEAD": json.loads((Path(__file__).resolve().parent / "integration-release-v15b-standard-seed/execution.json").read_text())["baselineHEAD"], "buildWorkers": 4, "testWorkers": 9, "appStarted": False, "physicsOrPerformanceTests": False, "onlyApprovedOldInputChanged": old_drift == ["Sources/BalloonSpace/CustomShapeStandardMeshBuilder.swift"], "approvedOldInputChanged": old_drift, "newInputPaths": new_paths, "expectedMethods": sorted(EXPECTED), "stages": []}
commands = [("build", ["swift", "build", "--disable-sandbox", "-c", "release", "--build-tests", "--jobs", "4", "-Xswiftc", "-enable-testing"], 900), ("tests", ["swift", "test", "--disable-sandbox", "-c", "release", "--skip-build", "-Xswiftc", "-enable-testing", "--parallel", "--num-workers", "9", "--filter", FILTER, "--xunit-output", str(OUT / "tests.xml")], 300)]
for name, command, timeout in commands:
    print("Starting " + name, flush=True)
    t0 = time.monotonic()
    with (OUT / (name + ".log")).open("w") as log:
        try:
            code = subprocess.run(command, cwd=ROOT, env=ENV, stdout=log, stderr=subprocess.STDOUT, timeout=timeout).returncode
        except subprocess.TimeoutExpired:
            code = "timeout"
    record["stages"].append({"name": name, "command": command, "exitCode": code, "elapsedSeconds": time.monotonic() - t0})
    save(OUT / "execution.json", record)
    print("Finished " + name + ": " + str(code), flush=True)
    if code != 0:
        break
after = inputs()
save(OUT / "inputs-after.json", after)
record.update(finishedUTC=datetime.now(timezone.utc).isoformat(), inputsUnchanged=before == after, changedInputs=sorted(p for p in set(before) | set(after) if before.get(p) != after.get(p)))
save(OUT / "execution.json", record)
summary = {"expected": sorted(EXPECTED), "executionComplete": len(record["stages"]) == 2 and all(s["exitCode"] == 0 for s in record["stages"]), "inputsUnchanged": before == after, "onlyApprovedOldInputChanged": old_drift == ["Sources/BalloonSpace/CustomShapeStandardMeshBuilder.swift"], "approvedOldInputChanged": old_drift}
if (OUT / "tests.xml").exists():
    cases = list(ET.parse(OUT / "tests.xml").getroot().iter("testcase"))
    actual = [c.get("classname", "").split(".")[-1] + "/" + c.get("name", "") for c in cases]
    summary.update(executed=len(cases), actual=actual, missing=sorted(EXPECTED - set(actual)), unexpected=sorted(set(actual) - EXPECTED), failures=sum(len(c.findall("failure")) for c in cases), errors=sum(len(c.findall("error")) for c in cases), skipped=sum(len(c.findall("skipped")) for c in cases))
    summary["passed"] = summary["executionComplete"] and before == after and set(actual) == EXPECTED and len(actual) == len(EXPECTED) and summary["failures"] == summary["errors"] == summary["skipped"] == 0
else:
    summary["passed"] = False
save(OUT / "summary.json", summary)
print(json.dumps({k: v for k, v in summary.items() if k not in ["actual", "expected"]}), flush=True)
raise SystemExit(0 if summary["passed"] else 1)
