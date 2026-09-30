#!/usr/bin/env python3
"""Compile a standalone 40-frame pressure probe against one verified Release object set."""

from __future__ import annotations

import datetime
import hashlib
import json
import pathlib
import shutil
import subprocess
import sys

HERE = pathlib.Path(__file__).resolve().parent
ROOT = HERE.parents[2]
OUT = HERE / "current-local-curvature-precision"
BASELINE = "740d572"
BUILD = ROOT / ".build/arm64-apple-macosx/release"
MODULES = BUILD / "Modules"
MODULE_CACHE = pathlib.Path("/tmp/window-contact-local-curvature-precision-modules-20260930")
BINARY = pathlib.Path("/tmp/window-contact-probe-local-curvature-precision-20260930")
SOURCE_DIRS = ("BalloonCore", "BalloonWorld2")


def utc() -> str:
    return datetime.datetime.now(datetime.timezone.utc).isoformat()


def sha256(path: pathlib.Path) -> str:
    return hashlib.sha256(path.read_bytes()).hexdigest()


def git(*arguments: str) -> str:
    return subprocess.check_output(["git", *arguments], cwd=ROOT, text=True)


OUT.mkdir(parents=True, exist_ok=True)
if any((OUT / name).exists() for name in ("build.json", "compile.log", "WindowContactProbe.swift")):
    raise SystemExit(f"Refusing to overwrite existing evidence in {OUT}")
if git("rev-parse", "--short=7", "HEAD").strip() != BASELINE:
    raise SystemExit(f"Expected baseline {BASELINE}; found {git('rev-parse', '--short=7', 'HEAD').strip()}")

reference_probe = HERE / "WindowContactProbe.swift"
probe_text = reference_probe.read_text()
if probe_text.count('"cpuSeconds"') != 2:
    raise SystemExit("Expected exactly two legacy Date timing fields in reference probe")
probe_text = probe_text.replace('"cpuSeconds"', '"dateWallSeconds"')
probe_path = OUT / "WindowContactProbe.swift"
probe_path.write_text(probe_text)

source_files = []
source_pairs = []
for module_name in SOURCE_DIRS:
    source_root = ROOT / "Sources" / module_name
    object_root = BUILD / f"{module_name}.build"
    for source in sorted(source_root.glob("*.swift")):
        object_file = object_root / f"{source.stem}.swift.o"
        if not object_file.is_file():
            raise SystemExit(f"Missing same-build object for source: {source.relative_to(ROOT)} -> {object_file}")
        if source.stat().st_mtime_ns > object_file.stat().st_mtime_ns:
            raise SystemExit(f"source-newer-object check failed: {source.relative_to(ROOT)} is newer than {object_file.relative_to(ROOT)}")
        source_files.append(source)
        source_pairs.append((source, object_file))

for required in ("Kernel.swift.o", "PortableSparseCholesky.swift.o"):
    if not (BUILD / "BalloonWorld2.build" / required).is_file():
        raise SystemExit(f"Required object missing from this Release build: {required}")
module_files = [MODULES / f"{name}.swiftmodule" for name in SOURCE_DIRS]
if not all(path.is_file() for path in module_files):
    raise SystemExit("Required BalloonCore/BalloonWorld2 Release modules are missing")
objects = sorted((BUILD / "BalloonCore.build").glob("*.swift.o")) + sorted((BUILD / "BalloonWorld2.build").glob("*.swift.o"))
if len(objects) != len(source_pairs):
    raise SystemExit(f"Source/object inventory mismatch: {len(source_pairs)} Swift sources vs {len(objects)} objects")

dirty_paths = set()
for line in git("diff", BASELINE, "--name-only", "--", "Sources/BalloonCore", "Sources/BalloonWorld2").splitlines():
    if line.endswith(".swift"):
        dirty_paths.add(line)
for line in git("ls-files", "--others", "--exclude-standard", "Sources/BalloonCore", "Sources/BalloonWorld2").splitlines():
    if line.endswith(".swift"):
        dirty_paths.add(line)
if not {"Sources/BalloonWorld2/Kernel.swift", "Sources/BalloonWorld2/PortableSparseCholesky.swift"}.issubset(dirty_paths):
    raise SystemExit("Dirty source snapshot must include Kernel.swift and PortableSparseCholesky.swift")
(OUT / "source-dirty.diff").write_bytes(
    subprocess.check_output(["git", "diff", BASELINE, "--", "Sources/BalloonCore", "Sources/BalloonWorld2"], cwd=ROOT)
)
for relative in sorted(dirty_paths):
    source = ROOT / relative
    destination = OUT / "source-snapshot" / relative
    destination.parent.mkdir(parents=True, exist_ok=True)
    shutil.copy2(source, destination)
(OUT / "source-dirty-files.txt").write_text("\n".join(sorted(dirty_paths)) + "\n")

command = [
    "swiftc", "-O", "-parse-as-library", "-module-cache-path", str(MODULE_CACHE),
    "-I", str(MODULES), str(probe_path), *map(str, objects),
    "-framework", "Accelerate", "-o", str(BINARY),
]
started = utc()
compile_result = subprocess.run(command, cwd=ROOT, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True)
(OUT / "compile.log").write_text(compile_result.stdout)

metadata = {
    "label": "local-curvature precision-guard candidate against HEAD 740d572 plus dirty production sources",
    "baseline": BASELINE,
    "revision": git("rev-parse", "HEAD").strip(),
    "startedUTC": started,
    "finishedUTC": utc(),
    "returnCode": compile_result.returncode,
    "command": command,
    "binary": str(BINARY),
    "moduleCache": str(MODULE_CACHE),
    "artifactRoot": str(BUILD),
    "probeTemplate": str(reference_probe.relative_to(ROOT)),
    "probeTemplateSHA256": sha256(reference_probe),
    "probeSHA256": sha256(probe_path),
    "timingMetric": "Per-frame Date wall-clock elapsed; not process CPU time",
    "sourceFiles": [
        {"path": str(path.relative_to(ROOT)), "SHA256": sha256(path), "mtimeNs": path.stat().st_mtime_ns}
        for path in source_files
    ],
    "sourceObjectPairs": [
        {"source": str(source.relative_to(ROOT)), "object": str(obj.relative_to(ROOT)), "objectSHA256": sha256(obj), "objectMtimeNs": obj.stat().st_mtime_ns}
        for source, obj in source_pairs
    ],
    "objects": [{"path": str(path.relative_to(ROOT)), "SHA256": sha256(path)} for path in objects],
    "modules": [{"path": str(path.relative_to(ROOT)), "SHA256": sha256(path), "mtimeNs": path.stat().st_mtime_ns} for path in module_files],
    "dirtyFiles": sorted(dirty_paths),
    "sourceNewerObjectCheck": "passed for each Swift source in BalloonCore and BalloonWorld2",
}
(OUT / "build.json").write_text(json.dumps(metadata, indent=2) + "\n")
print(json.dumps({key: value for key, value in metadata.items() if key not in ("command", "sourceFiles", "sourceObjectPairs", "objects", "modules")}, indent=2))
print(compile_result.stdout, end="")
raise SystemExit(compile_result.returncode)
