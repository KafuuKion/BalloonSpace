#!/usr/bin/env python3
"""Link the standalone diagnostic against existing release objects without rebuilding product sources."""
import json
import subprocess
from pathlib import Path

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[2]
BUILD = ROOT / ".build/arm64-apple-macosx/release"
OBJECTS = list((BUILD / "BalloonCore.build").glob("*.o")) + list((BUILD / "BalloonWorld2.build").glob("*.o"))
COMMAND = ["swiftc", "-O", "-parse-as-library", "-module-cache-path", "/tmp/window-contact-modules-20260930", "-I", str(BUILD / "Modules"), str(HERE / "WindowContactProbe.swift")] + [str(x) for x in OBJECTS] + ["-framework", "Accelerate", "-o", "/tmp/window-contact-probe-20260930"]
(HERE / "compile-command.json").write_text(json.dumps(COMMAND, indent=2) + "\n")
result = subprocess.run(COMMAND, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True)
(HERE / "compile.log").write_text(result.stdout)
print(result.stdout, end="")
raise SystemExit(result.returncode)
