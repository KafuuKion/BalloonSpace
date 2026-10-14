"""Compile production Localization and verify the new UI's actual three-language lookups."""
from pathlib import Path
import subprocess
import hashlib
import json
import re

ROOT = Path(__file__).resolve().parents[4]
HERE = Path(__file__).resolve().parent / "localization-validation-product-ui"
HERE.mkdir(exist_ok=False)
BUILD = ROOT / ".build-svg-product-draft-localization"
BUILD.mkdir(exist_ok=False)
source = ROOT / "Sources/BalloonSpace/Localization.swift"
settings = ROOT / "Sources/BalloonSpace/AppSettings.swift"
language = re.search(r"enum AppLanguage: String, Codable, CaseIterable \{[^}]+\}", settings.read_text()).group(0)
entries = json.loads((HERE.parent / "localization-installed.json").read_text())["entries"]
fixtures = json.dumps(entries, ensure_ascii=False)
main = 'import Foundation\n' + language + '\n' + 'let input = Data(#"' + fixtures + '"#.utf8)\n' + '''let entries = try JSONSerialization.jsonObject(with: input) as! [[String: String]]
for (language, key) in [(AppLanguage.zh, "zh"), (.en, "en"), (.ja, "ja")] {
    Localization.current = language
    for entry in entries { precondition(L(entry["zh"]!) == entry[key]!) }
    print(language.rawValue + ": " + String(entries.count) + " lookups passed")
}
'''
(HERE / "main.swift").write_text(main)
digest = lambda path: hashlib.sha256(path.read_bytes()).hexdigest()
report = {"source_sha256": digest(source), "settings_sha256": digest(settings), "keys_per_language": len(entries), "app_started": False, "stages": []}
for name, command in [("compile", ["swiftc", "-module-cache-path", str(BUILD / "module-cache"), str(source), str(HERE / "main.swift"), "-o", str(BUILD / "lookup")]), ("lookup", [str(BUILD / "lookup")])]:
    result = subprocess.run(command, cwd=ROOT, capture_output=True, text=True, timeout=90)
    (HERE / (name + ".log")).write_text(result.stdout + result.stderr)
    report["stages"].append({"name": name, "command": command, "exit_code": result.returncode})
    if result.returncode:
        break
report["passed"] = len(report["stages"]) == 2 and all(stage["exit_code"] == 0 for stage in report["stages"]) and digest(source) == report["source_sha256"]
(HERE / "execution.json").write_text(json.dumps(report, indent=2) + "\n")
print(json.dumps(report))
raise SystemExit(0 if report["passed"] else 1)
