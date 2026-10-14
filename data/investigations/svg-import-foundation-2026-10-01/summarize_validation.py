#!/usr/bin/env python3
"""Check actual XCTest cases against the authored storage methods."""
import json
from pathlib import Path
import sys
import xml.etree.ElementTree as ET

p = Path(__file__).resolve().parent / (sys.argv[1] if len(sys.argv) > 1 else "release-validation-v2")
execution = json.loads((p / "execution.json").read_text())
cases = list(ET.parse(p / "tests.xml").getroot().iter("testcase"))
names = [case.get("name", "") for case in cases]
missing = [name for name in execution["expected_methods"] if not any(name in actual for actual in names)]
summary = {"expected_methods": len(execution["expected_methods"]), "executed_methods": len(cases), "missing": missing, "failures": sum(len(case.findall("failure")) for case in cases), "errors": sum(len(case.findall("error")) for case in cases), "skipped": sum(len(case.findall("skipped")) for case in cases), "stages": execution["stages"], "inputs_unchanged": execution["inputs_unchanged"], "input_count": len(json.loads((p / "inputs-before.json").read_text()))}
(p / "summary.json").write_text(json.dumps(summary, indent=2) + "\n")
print(json.dumps(summary, indent=2))
raise SystemExit(0 if len(cases) == 13 and not missing and not summary["failures"] and not summary["errors"] and not summary["skipped"] and summary["inputs_unchanged"] else 1)
