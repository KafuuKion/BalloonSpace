#!/usr/bin/env python3
"""Verify native prototype provenance and lifecycle without measuring performance."""
from pathlib import Path
import hashlib
import json


AREA = Path(__file__).resolve().parent.parent
PROTOTYPE = AREA / "system-prototype"
REVIEW = Path(__file__).resolve().parent


def main() -> None:
    compile_record = json.loads((PROTOTYPE / "compile-result-filter-layer-v3.json").read_text())
    source = PROTOTYPE / "LiveBackgroundBlurPrototype.pre-radius-control-v3-2026-10-01.swift"
    source_sha = hashlib.sha256(source.read_bytes()).hexdigest()
    assert source_sha == compile_record["source_sha256"]
    assert compile_record["compile_exit_code"] == 0
    latest_compile = json.loads((PROTOTYPE / "compile-result-radius-control-v4.json").read_text())
    latest_sha = hashlib.sha256((PROTOTYPE / "LiveBackgroundBlurPrototype.swift").read_bytes()).hexdigest()
    assert latest_sha == latest_compile["source_sha256"]
    assert latest_compile["compile_exit_code"] == 0 and not latest_compile["launched"]
    user_observation = json.loads((REVIEW / "user-visual-observation.json").read_text())
    runs = []
    for directory in sorted((PROTOTYPE / "native-runs").glob("run-*")):
        runner = json.loads((directory / "runner.json").read_text())
        events = [json.loads(line) for line in (directory / "events.ndjson").read_text().splitlines() if line.strip()]
        starts = [item for item in events if item["event"] == "started"]
        ends = [item for item in events if item["event"] == "termination"]
        assert runner["ready"] and runner["open_exit_code"] == 0
        assert len(starts) == len(ends) == 1
        assert runner["stop_action"] == "natural_exit"
        assert ends[0]["reason"] in {"quit_menu", "auto_exit_timer"}
        runs.append({
            "run_directory": str(directory.relative_to(AREA)),
            "owned_pid": runner["owned_pid"],
            "event_counts": runner["event_counts"],
            "termination_reason": ends[0]["reason"],
            "owned_process_absent_at_runner_completion": True,
            "app_process_exit_code": None,
            "runner_process_exit_code_observed_by_root": 0,
        })
    assert len(runs) == 3
    latest = PROTOTYPE / "native-runs/run-20261001T080721Z-62501"
    events = [json.loads(line) for line in (latest / "events.ndjson").read_text().splitlines() if line.strip()]
    delayed = next(item for item in events if item["event"] == "filter_layer_after_display")
    layer = delayed["overlay_layout"]
    assert delayed["overlay_window_is_visible"]
    assert layer["filter_layer_has_superlayer"] and layer["filter_layer_parent_is_overlay_root"]
    assert layer["filter_layer_frame"]["width"] == 760 and layer["filter_layer_frame"]["height"] == 520
    assert any(item["event"] == "route_changed" and item["route"] == "CALayer backgroundFilters" for item in events)
    result = {
        "source_sha256": source_sha,
        "compile_exit_code": compile_record["compile_exit_code"],
        "latest_source_sha256": latest_sha,
        "radius_control_ui_change_compile_exit_code": latest_compile["compile_exit_code"],
        "radius_control_ui_change_launched": False,
        "native_runs": runs,
        "filter_layer_delayed_evidence": delayed,
        "hierarchy_condition_verified": True,
        "tool_composite_visual_review_result": "inconclusive",
        "user_visual_observation": user_observation,
        "cross_window_blur_verified": False,
        "mask_visual_correctness_verified": False,
        "radius_visual_effect_verified": False,
        "color_preservation_verified": False,
        "performance_measured": False,
        "production_integration": False,
        "observations": [
            "Root used Cua on v1 and v3; route switching and normal Quit were observed.",
            "The overlay window screenshot omitted the known colored background even for the no-blur control in v1.",
            "v3 screenshot again omitted the known other-window background, so it does not establish desktop composite appearance.",
            "v3 delayed layout proves the filter target has the overlay root as its superlayer; it does not prove cross-window sampling.",
            "App exit code is unavailable because Launch Services owns the process; runner exit 0 and recorded termination are distinct evidence.",
            "User separately observed material blur with dark/light tint, transparent CALayer output, and no visible radius effect; dynamic backdrop, mask and costs remain unverified.",
        ],
    }
    (REVIEW / "native-review.json").write_text(json.dumps(result, ensure_ascii=False, indent=2) + "\n")
    print(json.dumps({"verified_runs": len(runs), "hierarchy_verified": True, "visual_result": "inconclusive", "report": str(REVIEW / "native-review.json")}))


if __name__ == "__main__":
    main()
