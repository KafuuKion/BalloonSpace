#!/usr/bin/env python3
"""Review already completed native runs without launching or modifying an App."""
import hashlib
import json
from pathlib import Path

HERE = Path(__file__).resolve().parent
BASE = HERE.parent
ROOT = BASE.parents[2]


def read_json(path):
    return json.loads(path.read_text())


def events(version, pid):
    path = BASE / f"native-component-fixture-{version}" / "runtime/native-events.jsonl"
    return [json.loads(line) for line in path.read_text().splitlines() if json.loads(line)["pid"] == pid]


def run(version, name, pid):
    result = read_json(BASE / f"native-component-fixture-{version}" / "runs" / name / "execution.json")
    assert result["pid"] == pid and result["exit_code"] == 0 and result["pid_exited"]
    lifecycle = events(version, pid)
    assert lifecycle[0]["event"] == "started" and lifecycle[-1]["event"] == "exiting"
    return result, lifecycle


v7_edit_run, v7_edit_events = run("v7", "20261001T163538-18062", 18063)
v7_select_run, v7_select_events = run("v7", "20261001T164050-25204", 25205)
v8_run, v8_events = run("v8", "20261001T164911-42270", 42271)
edits = [json.loads(e["shape_overlays"])["round"] for e in v7_edit_events if e["event"] == "settings-changed"]
assert edits[-1]["slots"][0]["halfWidth"] == 0.20
assert edits[-1]["slots"][0]["rotationDegrees"] == 27.5
assert any(e["event"] == "reopened-from-disk" for e in v7_edit_events)
v7_saved = read_json(BASE / "native-component-fixture-v7/runtime/settings.json")["shapeOverlays"]["round"]
assert v7_saved["slots"][0]["halfWidth"] == 0.20 and v7_saved["slots"][0]["rotationDegrees"] == 27.5
selections = [json.loads(e["shape_overlays"])["round"]["selection"] for e in v8_events if e["event"] == "settings-changed"]
assert selections[0] == {"mode": "fixed", "ids": []}
assert selections[1] == {"mode": "fixed", "ids": ["B89E3654-12DB-43A7-9B7C-7EA96D517A5E"]}
assert selections[2] == {"mode": "randomSubset", "lower": 1, "upper": 2}
assert selections[3] == {"mode": "randomOne"}
assert any(e["event"] == "reopened-from-disk" for e in v8_events)
v8_saved = read_json(BASE / "native-component-fixture-v8/runtime/settings.json")["shapeOverlays"]["round"]
assert v8_saved["selection"] == {"mode": "randomOne"}
old_source = (BASE / "native-component-fixture-v7/source-baseline/SettingsTabs.swift").read_bytes()
new_source = (ROOT / "Sources/BalloonSpace/SettingsTabs.swift").read_bytes()
old_marker = b".pickerStyle(.segmented)\n        if case let .randomSubset"
new_marker = b".pickerStyle(.menu)\n        if case let .randomSubset"
assert old_source.count(old_marker) == 1 and new_source == old_source.replace(old_marker, new_marker)
report = {
    "reviewed_completed_runs": [v7_edit_run, v7_select_run, v8_run],
    "v7_edited_layer_persisted": True,
    "v8_selection_sequence": selections,
    "v8_random_one_persisted_after_reopen": True,
    "production_change": "selectionPicker style segmented to menu only",
    "before_source_sha256": hashlib.sha256(old_source).hexdigest(),
    "after_source_sha256": hashlib.sha256(new_source).hexdigest(),
    "visual_observations": "cua-observations.json",
    "v7_provenance_limit": "Original aggregate declaration SHA was not recorded at compilation. Later reconstruction cannot retroactively prove those aggregate bytes; original manifest and correction are retained.",
    "excluded_runs": [9586, 29294],
    "full_product_acceptance": False,
    "physics_or_performance_test": False,
    "apps_started_by_this_review": False,
}
(HERE / "native-review.json").write_text(json.dumps(report, ensure_ascii=False, indent=2) + "\n")
print(json.dumps({"review_passed": True, "owned_gui_runs": 3, "source_change_lines": 1, "full_product_acceptance": False}))
