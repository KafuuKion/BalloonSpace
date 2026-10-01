#!/usr/bin/env python3
"""Link the already verified production objects; exclude the production main entrypoint."""
import hashlib
import json
from pathlib import Path
import subprocess
ROOT = Path(__file__).resolve().parents[3]
DATA = Path(__file__).resolve().parent
CACHE = ROOT / ".build-svg-preview-native-ui"
CACHE.mkdir(exist_ok=True)
RELEASE = ROOT / ".build/arm64-apple-macosx/release"
objects = sorted(p for target in ["BalloonSpace", "BalloonCore", "BalloonMeshKit", "BalloonWorld2"] for p in (RELEASE / (target + ".build")).glob("*.o") if p.name != "main.swift.o")
assert any(p.name == "CustomShapeImportPreviewView.swift.o" for p in objects)
response = CACHE / "production-objects.txt"
response.write_text("\n".join(str(p) for p in objects) + "\n")
command = ["swiftc", "-O", "-I", str(RELEASE / "Modules"), "-module-cache-path", str(CACHE / "module-cache"), str(DATA / "main.swift"), "@" + str(response), "-framework", "Accelerate", "-o", str(CACHE / "SVGPreviewUITest")]
result = subprocess.run(command, cwd=ROOT, capture_output=True)
(DATA / "build.log").write_bytes(result.stdout + result.stderr)
(DATA / "build-execution.json").write_text(json.dumps({"command": command, "exit_code": result.returncode, "object_count": len(objects), "objects_reused": [{"path": str(p.relative_to(ROOT)), "sha256": hashlib.sha256(p.read_bytes()).hexdigest()} for p in objects], "excluded_entrypoint": "BalloonSpace.build/main.swift.o", "production_source_changed": False}, indent=2) + "\n")
print(json.dumps({"exit_code": result.returncode, "object_count": len(objects), "binary": str(CACHE / "SVGPreviewUITest")}))
if result.returncode: print(result.stderr.decode()[-5000:])
raise SystemExit(result.returncode)
