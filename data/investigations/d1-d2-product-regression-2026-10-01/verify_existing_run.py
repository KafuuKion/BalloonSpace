"""Read back the completed run; do not launch or repeat any test."""
import ast
import hashlib
import json
import re
import subprocess
from pathlib import Path
import xml.etree.ElementTree as ET
from serial_xctest_log import write_xunit
from feature_test_inventory import feature_methods

ROOT = Path(__file__).resolve().parents[3]
HERE = Path(__file__).resolve().parent
RUN = HERE / "runs" / "initial"
sha = lambda p: hashlib.sha256(p.read_bytes()).hexdigest()
execution = json.loads((RUN / "execution.json").read_text())
assert execution["status"] == "failed" and "serial.xml" in execution["failure"]
old_runner = ROOT / "__deprecated/d1-d2-regression-runner-initial-serial-xml-2026-10-01/root_run_features.py"
assert sha(old_runner) == execution["runner_sha256"]
assert all(stage["exit_code"] == 0 and not stage.get("timed_out") for stage in execution["stages"].values())
assert all(sha(RUN / (stage + ".log")) == value["log_sha256"] for stage, value in execution["stages"].items())
before = json.loads((RUN / "source-hashes-before.json").read_text())
assert before == json.loads((RUN / "source-hashes-after.json").read_text())
assert all(sha(ROOT / path) == value for path, value in before.items())
assert subprocess.check_output(["git", "rev-parse", "HEAD"], cwd=ROOT, text=True).strip() == execution["head"]
serial_xml = RUN / "serial-derived.xml"
serial_summary = write_xunit(RUN / "serial.log", serial_xml)
assert serial_summary["failures"] == 0
module = ast.parse(old_runner.read_text())
constants = {node.targets[0].id: ast.literal_eval(node.value) for node in module.body if isinstance(node, ast.Assign)
             and isinstance(node.targets[0], ast.Name) and node.targets[0].id in {"PARALLEL", "SERIAL", "NEW_FILES"}}
required = feature_methods(ROOT, constants["NEW_FILES"])
observed = set()
counts = {}
for name, xml, suites in [("parallel", RUN / "parallel.xml", constants["PARALLEL"]),
                          ("serial", serial_xml, constants["SERIAL"])]:
    cases = ET.parse(xml).findall(".//testcase")
    ids = [(case.attrib["classname"].rsplit(".", 1)[-1], case.attrib["name"]) for case in cases]
    assert ids and len(ids) == len(set(ids)) and not observed & set(ids)
    assert all(cls in suites for cls, _ in ids)
    assert all(case.find("failure") is None and case.find("error") is None for case in cases)
    skipped = {identity for identity, case in zip(ids, cases) if case.find("skipped") is not None}
    assert not skipped & required
    observed.update(ids)
    counts[name] = {"tests": len(ids), "passed": len(ids) - len(skipped), "skipped": len(skipped), "xml_sha256": sha(xml)}
assert required <= observed and len(required) == execution["required_feature_method_count"]
exe = (ROOT / ".build/release/BalloonSpacePackageTests.xctest/Contents/MacOS/BalloonSpacePackageTests").resolve()
report = {"status": "functional-regression-passed-only", "head_at_test": execution["head"],
          "source_input_count": len(before), "inputs_unchanged": True, "stages_exit_zero": True,
          "counts": counts, "required_feature_methods_observed_and_passed": len(required),
          "initial_runner_verification_error_preserved": execution["failure"],
          "verification_only_no_tests_repeated": True, "serial_xml_origin": "derived-from-immutable-serial-xctest-log",
          "test_executable": str(exe), "test_executable_sha256": sha(exe),
          "verifier_sha256": sha(Path(__file__)), "serial_parser_sha256": sha(HERE / "serial_xctest_log.py"),
          "feature_inventory_sha256": sha(HERE / "feature_test_inventory.py"),
          "required_feature_identities": sorted(required),
          "inventory_correction": "Identify each XCTestCase class and extension instead of assigning all methods in a file to its first class."}
destination = RUN / "final-verification.json"
assert not destination.exists()
destination.write_text(json.dumps(report, ensure_ascii=False, indent=2) + "\n")
print(json.dumps(report, ensure_ascii=False))
