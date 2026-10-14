#!/usr/bin/env python3
"""Compile actual isolated UI sources; reuse the verified Core/MeshKit objects."""
import hashlib
import json
import re
import plistlib
import shutil
from pathlib import Path
import subprocess
ROOT = Path(__file__).resolve().parents[4]
DATA = Path(__file__).resolve().parent
CACHE = ROOT / ".build-svg-preview-native-ui"
CACHE.mkdir(exist_ok=True)
RELEASE = ROOT / ".build/arm64-apple-macosx/release"
objects = sorted(p for target in ["BalloonCore", "BalloonMeshKit"] for p in (RELEASE / (target + ".build")).glob("*.o"))
sources = [ROOT / "Sources/BalloonSpace" / name for name in ["CustomShapeModel.swift", "CustomShapeStore.swift", "CustomShapeImportPreviewModel.swift", "CustomShapeImportPreviewView.swift", "Localization.swift"]]
# These two declarations are extracted unchanged, rather than importing AppSettings/library startup paths.
settings_source = (ROOT / "Sources/BalloonSpace/AppSettings.swift").read_text()
language = re.search(r"enum AppLanguage[^\{]+\{[^}]+\}", settings_source).group(0)
pattern_source = (ROOT / "Sources/BalloonSpace/PatternImageLibrary.swift").read_text()
start = pattern_source.index("static func sha256Hex(")
opening = pattern_source.index("{", start)
balance = 1
end = opening + 1
while balance:
    if pattern_source[end] == "{": balance += 1
    if pattern_source[end] == "}": balance -= 1
    end += 1
sha_function = pattern_source[start:end]
support = DATA / "ExtractedDeclarations.swift"
rotation = re.search(r"private static func rotr[^\n]+", pattern_source).group(0)
support.write_text("import Foundation\n" + language + "\nenum PatternImageLibrary {\n" + sha_function + "\n" + rotation + "\n}\n")
response = CACHE / "production-objects.txt"
response.write_text("\n".join(str(p) for p in objects) + "\n")
command = ["swiftc", "-O", "-I", str(RELEASE / "Modules"), "-module-cache-path", str(CACHE / "module-cache"), *[str(p) for p in sources], str(support), str(DATA / "main.swift"), "@" + str(response), "-o", str(CACHE / "SVGPreviewUITest")]
result = subprocess.run(command, cwd=ROOT, capture_output=True)
(DATA / "build.log").write_bytes(result.stdout + result.stderr)
(DATA / "build-execution.json").write_text(json.dumps({"command": command, "exit_code": result.returncode, "object_count": len(objects), "objects_reused": [{"path": str(p.relative_to(ROOT)), "sha256": hashlib.sha256(p.read_bytes()).hexdigest()} for p in objects], "real_sources": [{"path": str(p.relative_to(ROOT)), "sha256": hashlib.sha256(p.read_bytes()).hexdigest()} for p in sources], "extracted_support": ["AppSettings.swift AppLanguage enum", "PatternImageLibrary.swift unchanged sha256Hex function"], "excluded_entrypoint": "BalloonSpace main.swift not compiled or linked", "production_source_changed": False}, indent=2) + "\n")
print(json.dumps({"exit_code": result.returncode, "object_count": len(objects), "binary": str(CACHE / "SVGPreviewUITest")}))
if result.returncode: print(result.stderr.decode()[-5000:])
else:
    app = CACHE / "SVGPreviewUITest.app/Contents"
    (app / "MacOS").mkdir(parents=True, exist_ok=True)
    shutil.copy2(CACHE / "SVGPreviewUITest", app / "MacOS/SVGPreviewUITest")
    with (app / "Info.plist").open("wb") as file:
        plistlib.dump({"CFBundleIdentifier": "dev.kion.balloonspace.svg-preview-ui-test", "CFBundleExecutable": "SVGPreviewUITest", "CFBundleName": "SVGPreviewUITest", "CFBundleDisplayName": "SVGPreviewUITest", "CFBundlePackageType": "APPL", "CFBundleVersion": "1", "LSMinimumSystemVersion": "14.0", "NSHighResolutionCapable": True}, file)
raise SystemExit(result.returncode)
