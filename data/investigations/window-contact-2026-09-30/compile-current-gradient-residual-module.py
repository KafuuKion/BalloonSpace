#!/usr/bin/env python3
"""Build an isolated frozen module, preserving WMO specialization ownership."""
import datetime
import json
import subprocess
from pathlib import Path

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[2]
BUILD = ROOT / ".build/arm64-apple-macosx/release"
SOURCES = HERE / "diagnostic-current-gradient-residual-sources"
objectDirectory = Path("/tmp/window-contact-diagnostic-current-gradient-residual-module-20260930")
objectDirectory.mkdir(exist_ok=True)
sourcePaths = sorted(SOURCES.glob("*.swift"))
objectPaths = [objectDirectory / (path.name + ".o") for path in sourcePaths]
outputMap = objectDirectory / "output-file-map.json"
outputMap.write_text(json.dumps({str(source): {"object": str(obj)} for source, obj in zip(sourcePaths, objectPaths)}, indent=2) + "\n")
sdk = subprocess.check_output(["xcrun", "--show-sdk-path"], text=True).strip()
command = ["swiftc", "-c", "-whole-module-optimization", "-num-threads", "4", "-module-name", "BalloonWorld2", "-target", "arm64-apple-macosx14.0", "-sdk", sdk, "-O", "-parse-as-library", "-swift-version", "5", "-D", "SWIFT_PACKAGE", "-D", "BALLOON_PRODUCT_LOCAL_FILL", "-module-cache-path", "/tmp/window-contact-modules-20260930", "-I", str(BUILD / "Modules")] + [str(path) for path in sourcePaths] + ["-output-file-map", str(outputMap)]
metadata = {"sourceRevision": "current-dirty, see solver-current-gradient-source.diff", "startedUTC": datetime.datetime.now(datetime.timezone.utc).isoformat(), "command": command, "compileThreads": 4}
(HERE / "diagnostic-current-gradient-residual-module-build.json").write_text(json.dumps(metadata, indent=2) + "\n")
result = subprocess.run(command, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True)
(HERE / "diagnostic-current-gradient-residual-module-compile.log").write_text(result.stdout)
metadata["compileReturnCode"] = result.returncode
metadata["compiledUTC"] = datetime.datetime.now(datetime.timezone.utc).isoformat()
if result.returncode == 0:
    objects = list((BUILD / "BalloonCore.build").glob("*.o")) + objectPaths
    link = ["swiftc", "-O", "-parse-as-library", "-module-cache-path", "/tmp/window-contact-modules-20260930", "-I", str(BUILD / "Modules"), str(HERE / "WindowContactProbe.swift")] + [str(path) for path in objects] + ["-framework", "Accelerate", "-o", "/tmp/window-contact-current-gradient-residual-probe-20260930"]
    metadata["linkCommand"] = link
    result = subprocess.run(link, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True)
    (HERE / "diagnostic-current-gradient-residual-module-link.log").write_text(result.stdout)
    metadata["linkReturnCode"] = result.returncode
metadata["finishedUTC"] = datetime.datetime.now(datetime.timezone.utc).isoformat()
(HERE / "diagnostic-current-gradient-residual-module-build.json").write_text(json.dumps(metadata, indent=2) + "\n")
print(result.stdout[-4000:])
raise SystemExit(result.returncode)
