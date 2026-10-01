#!/usr/bin/env python3
"""Build the real draft controllers without the main App or user storage helpers."""
import argparse
import hashlib
import json
import plistlib
import re
import subprocess
from pathlib import Path

HERE = Path(__file__).resolve().parent
PROJECT = HERE.parents[2]
parser = argparse.ArgumentParser()
parser.add_argument("--output-label", default="build-v7")
parser.add_argument("--validation-label", default="integration-release-v9-product-drafts-close-focus")
args = parser.parse_args()
assert Path(args.output_label).name == args.output_label
assert Path(args.validation_label).name == args.validation_label
OUTPUT = HERE / args.output_label
OUTPUT.mkdir(exist_ok=False)
CACHE = PROJECT / ".build-svg-draft-product-native-ui-v1"
CACHE.mkdir(exist_ok=True)
RELEASE = PROJECT / ".build/arm64-apple-macosx/release"
sha = lambda path: hashlib.sha256(path.read_bytes()).hexdigest()
validation = HERE.parent / args.validation_label
assert json.loads((validation / "summary.json").read_text())["passed"]
validated = json.loads((validation / "inputs-after.json").read_text())
names = ["CustomShapeDraftLibrary.swift", "CustomShapeDraftWizard.swift", "CustomShapeImportPreviewView.swift", "CustomShapeImportPreviewModel.swift", "CustomShapeStore.swift", "CustomShapeModel.swift", "Localization.swift"]
sources = [PROJECT / "Sources/BalloonSpace" / name for name in names]
assert all(sha(path) == validated[str(path.relative_to(PROJECT))] for path in sources)
extracted = []
settings = PROJECT / "Sources/BalloonSpace/AppSettings.swift"
text = settings.read_text()
match = re.search(r"enum AppLanguage[^\{]+\{[^}]+\}", text)
assert match
language = match.group(0)
extracted.append({"path": str(settings.relative_to(PROJECT)), "sha256": sha(settings), "declaration": "AppLanguage", "extracted_sha256": hashlib.sha256(language.encode()).hexdigest()})
pattern = PROJECT / "Sources/BalloonSpace/PatternImageLibrary.swift"
text = pattern.read_text()
start = text.index("static func sha256Hex(")
opening = text.index("{", start)
end, balance = opening + 1, 1
while balance:
    balance += (text[end] == "{") - (text[end] == "}")
    end += 1
digest = text[start:end]
extracted.append({"path": str(pattern.relative_to(PROJECT)), "sha256": sha(pattern), "declaration": "sha256Hex", "extracted_sha256": hashlib.sha256(digest.encode()).hexdigest()})
rotate = re.search(r"private static func rotr[^\n]+", text).group(0)
extracted.append({"path": str(pattern.relative_to(PROJECT)), "sha256": sha(pattern), "declaration": "rotr", "extracted_sha256": hashlib.sha256(rotate.encode()).hexdigest()})
support = OUTPUT / "ExtractedDeclarations.swift"
support.write_text("import Foundation\n" + language + "\nenum PatternImageLibrary {\n" + digest + "\n" + rotate + "\n}\n")
objects = sorted(path for target in ["BalloonCore", "BalloonMeshKit"] for path in (RELEASE / (target + ".build")).glob("*.o"))
assert objects
response = CACHE / "objects.txt"
response.write_text("\n".join(map(str, objects)) + "\n")
app = OUTPUT / "CustomShapeDraftFixture.app"
contents = app / "Contents"
(contents / "MacOS").mkdir(parents=True)
binary = contents / "MacOS/CustomShapeDraftFixture"
command = ["swiftc", "-O", "-num-threads", "4", "-I", str(RELEASE / "Modules"), "-module-cache-path", str(CACHE / "module-cache"), *map(str, sources), str(support), str(HERE / "main.swift"), "@" + str(response), "-o", str(binary)]
before = {str(path.relative_to(PROJECT)): sha(path) for path in sources + [settings, pattern, HERE / "main.swift"]}
with (OUTPUT / "compile.log").open("wb") as log:
    result = subprocess.run(command, cwd=PROJECT, stdout=log, stderr=subprocess.STDOUT, timeout=300)
if result.returncode == 0:
    with (contents / "Info.plist").open("wb") as file:
        plistlib.dump({"CFBundleIdentifier": "dev.kion.balloonspace.svg-draft-ui-fixture", "CFBundleExecutable": "CustomShapeDraftFixture", "CFBundleName": "CustomShapeDraftFixture", "CFBundlePackageType": "APPL", "CFBundleVersion": "1", "LSMinimumSystemVersion": "14.0", "NSHighResolutionCapable": True}, file)
after = {str(path.relative_to(PROJECT)): sha(path) for path in sources + [settings, pattern, HERE / "main.swift"]}
record = {"command": command, "exit_code": result.returncode, "inputs_before": before, "inputs_after": after, "inputs_unchanged": before == after, "unchanged_extracted_declarations": extracted, "objects": [{"path": str(path.relative_to(PROJECT)), "sha256": sha(path)} for path in objects], "binary_sha256": sha(binary) if binary.exists() else None, "app_path": str(app), "gui_started": False, "main_app_or_settings_store_linked": False, "purpose": "real Library/Wizard/Preview UI only; no AppDelegate, settings entry or world"}
(OUTPUT / "execution.json").write_text(json.dumps(record, indent=2) + "\n")
print(json.dumps({key: record[key] for key in ["exit_code", "inputs_unchanged", "app_path"]}), flush=True)
raise SystemExit(result.returncode if before == after else 2)
