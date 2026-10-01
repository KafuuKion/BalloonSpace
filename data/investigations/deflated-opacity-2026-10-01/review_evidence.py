"""Recover the completed red control and compare saved Metal outputs without rerunning."""
import hashlib
import json
from pathlib import Path
from test_results import read_results

HERE = Path(__file__).resolve().parent
old = HERE / "old-red"
summary = read_results(old)
plan = json.loads((HERE / "test-plan.json").read_text())["old_red"]
execution = json.loads((old / "execution.json").read_text())
assert set(summary["methods"]) == set(plan["expected_methods"])
assert set(summary["failed_methods"]) == set(plan["expected_failed_methods"])
assert not summary["errors"] and not summary["skipped"] and execution["inputs_unchanged"]
assert execution["stages"][-1]["exit_code"] == 1
summary.update(status="expected-old-shader-failure-observed", exit_code=1, original_recorder_status=execution["status"],
               recorder_limitation="No XML was emitted; verified complete native XCTest case and suite results without rerunning tests.",
               source_sha256=execution["source_sha256"], log_sha256=hashlib.sha256((old / "tests.log").read_bytes()).hexdigest())
(old / "recovered-summary.json").write_text(json.dumps(summary, indent=2) + "\n")
rows = []
new = HERE / "new-green-metal/pixels"
for path in sorted((old / "pixels").glob("*.json")):
    before = json.loads(path.read_text())
    after = json.loads((new / path.name).read_text())
    assert {k: v for k, v in before.items() if k != "probes"} == {k: v for k, v in after.items() if k != "probes"}
    a = max(before["probes"], key=lambda p: p["centerness"])
    b = max(after["probes"], key=lambda p: p["centerness"])
    control = before["lambda"] >= 3 or before["material"] in ["metal", "matte"]
    identical = path.with_suffix(".png").read_bytes() == (new / path.name).with_suffix(".png").read_bytes()
    if control:
        assert identical, path.name
    rows.append({"label": before["label"], "shape": before["shape"], "lambda": before["lambda"], "material": before["material"],
                 "pattern": before["pattern"], "userAlpha": before["userAlpha"], "oldCenterAlpha": a["alpha"], "newCenterAlpha": b["alpha"],
                 "preservationControl": control, "transparentPNGIdentical": identical})
result = {"renderedFramesPerShader": len(rows), "preservationControls": sum(r["preservationControl"] for r in rows),
          "preservationControlsAllIdentical": all(r["transparentPNGIdentical"] for r in rows if r["preservationControl"]), "records": rows}
(HERE / "implementation/pixel-comparison.json").write_text(json.dumps(result, indent=2) + "\n")
print(json.dumps({k: v for k, v in result.items() if k != "records"}))
