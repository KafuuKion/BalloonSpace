#!/usr/bin/env python3
"""Summarize the immutable build3 native IPC series and its macOS sample profile."""
from __future__ import annotations

import json
import re
import statistics
from datetime import datetime
from pathlib import Path
from typing import Any

ROOT = Path(__file__).resolve().parents[3]
BASE = ROOT / "data/investigations/startup-2026-09-30"
RUNTIME_PATH = BASE / "build3-collision-native/release-runtime-sample.json"
PROFILE_PATH = BASE / "build3-collision-native-sample.txt"
OUTPUT_PATH = BASE / "build3-collision-native-summary.json"


def parse_utc(value: str) -> datetime:
    return datetime.fromisoformat(value.replace("Z", "+00:00"))


def value_runs(records: list[dict[str, Any]], key: str) -> list[dict[str, Any]]:
    runs: list[dict[str, Any]] = []
    current: list[dict[str, Any]] = []
    current_value: Any = object()
    for record in records:
        value = record.get("summary", {}).get(key)
        if current and value == current_value:
            current.append(record)
        else:
            if len(current) > 1:
                runs.append(describe_run(current, key, current_value))
            current = [record]
            current_value = value
    if len(current) > 1:
        runs.append(describe_run(current, key, current_value))
    return runs


def describe_run(records: list[dict[str, Any]], key: str, value: Any) -> dict[str, Any]:
    start = parse_utc(records[0]["started_at_utc"])
    end = parse_utc(records[-1]["started_at_utc"])
    return {
        "value": value,
        "first_sample_index": records[0]["sample_index"],
        "last_sample_index": records[-1]["sample_index"],
        "sample_count": len(records),
        "first_started_at_utc": records[0]["started_at_utc"],
        "last_started_at_utc": records[-1]["started_at_utc"],
        "elapsed_between_first_and_last_sample_seconds": round((end - start).total_seconds(), 6),
    }


def normalize_symbol(symbol: str) -> str:
    # Preserve the raw name separately. Normalize only leading Swift specialization/static markers.
    value = symbol.strip()
    for prefix in ("specialized static ", "specialized ", "static "):
        if value.startswith(prefix):
            value = value[len(prefix):]
            break
    return value


def parse_top_stack(text: str) -> tuple[dict[str, Any], list[dict[str, Any]]]:
    pid_match = re.search(r"Analysis of sampling .*?\(pid (\d+)\)", text)
    date_match = re.search(r"^Date/Time:\s*(.+)$", text, re.MULTILINE)
    thread_match = re.search(r"^\s*(\d+) Thread_\d+: BalloonSpace\.Physics\s*$", text, re.MULTILINE)
    marker = "Sort by top of stack, same collapsed (when >= 5):"
    start = text.find(marker)
    if start < 0:
        return ({"parse_status": "marker_not_found"}, [])
    entries: list[dict[str, Any]] = []
    row_re = re.compile(r"^\s{8,}(?P<symbol>.+?)\s+\(in (?P<image>.+?)\)\s+(?P<count>\d+)\s*$")
    for line in text[start + len(marker):].splitlines():
        if not line.strip():
            if entries:
                break
            continue
        match = row_re.match(line)
        if not match:
            continue
        raw = match.group("symbol").strip()
        entries.append({
            "raw_symbol": raw,
            "normalized_symbol": normalize_symbol(raw),
            "image": match.group("image").strip(),
            "top_of_stack_sample_count": int(match.group("count")),
        })
    return ({
        "parse_status": "parsed_raw_sample_tool_table",
        "pid": int(pid_match.group(1)) if pid_match else None,
        "date_time_local": date_match.group(1).strip() if date_match else None,
        "physics_thread_reported_sample_count": int(thread_match.group(1)) if thread_match else None,
        "selection": "Only the sample tool's explicit 'Sort by top of stack' table (rows with count >= 5) is reported.",
        "call_graph_aggregation": "not performed: call graph counts are inclusive and contain recursive/inline frames; no percentage is inferred.",
        "static_prefix_normalization": "normalized_symbol strips one leading 'specialized static ', 'specialized ', or 'static ' prefix; raw_symbol is retained.",
        "duplicate_normalized_symbols_are_not_merged": True,
    }, entries)


def main() -> None:
    runtime = json.loads(RUNTIME_PATH.read_text())
    profile_text = PROFILE_PATH.read_text(errors="replace")
    records = runtime["records"]
    profile_meta, top_stack = parse_top_stack(profile_text)

    def series(field: str) -> list[dict[str, Any]]:
        items = []
        for record in records:
            metrics = record.get("commands", {}).get("metrics", {}).get("parsed_json", {}).get("result", {})
            items.append({
                "sample_index": record.get("sample_index"),
                "started_at_utc": record.get("started_at_utc"),
                "value": metrics.get(field),
            })
        return items

    def numeric_stats(items: list[dict[str, Any]]) -> dict[str, Any]:
        values = [item["value"] for item in items if isinstance(item["value"], (int, float))]
        if not values:
            return {"count": 0, "min": None, "median": None, "max": None}
        return {
            "count": len(values),
            "min": min(values),
            "median": statistics.median(values),
            "max": max(values),
        }

    failures = []
    authorities: dict[str, int] = {}
    ids_by_sample = []
    target_matches = []
    parsed_records = []
    for record in records:
        summary = record.get("summary", {})
        failure = summary.get("world2_failure")
        if failure:
            failures.append({
                "sample_index": record.get("sample_index"),
                "started_at_utc": record.get("started_at_utc"),
                "authority": summary.get("world2_authority"),
                "failure": failure,
            })
        authority = summary.get("world2_authority")
        authorities[authority or "null"] = authorities.get(authority or "null", 0) + 1
        ids_by_sample.append(summary.get("balloon_ids"))
        target_matches.append(record.get("target_instance_match"))
        parsed_records.append({
            "sample_index": record.get("sample_index"),
            "started_at_utc": record.get("started_at_utc"),
            "world2_authority": authority,
            "world2_failure": failure,
            "tick": summary.get("tick"),
            "sim_time_seconds": summary.get("sim_time"),
            "balloon_count": summary.get("balloon_count"),
            "balloon_ids": summary.get("balloon_ids"),
            "render_callback_fps_from_status": summary.get("render_callback_fps_from_status"),
            "physics_step_milliseconds": summary.get("physics_step_milliseconds"),
        })

    profile_local = profile_meta.get("date_time_local")
    probe_notes = {
        "ground_probe_intervals_utc": [
            {"label": "bunny 90 degrees", "start": "2026-09-30T12:34:24Z", "end": "2026-09-30T12:35:55Z"},
            {"label": "heart 90 degrees", "start": "2026-09-30T12:35:55Z", "end": "2026-09-30T12:36:49Z"},
            {"label": "heart -90 degrees", "start": "2026-09-30T12:36:49Z", "end": "approximately 2026-09-30T12:37:24Z"},
        ],
        "interpretation": "The other Sol ground probe occupied a single thread. The 32-row IPC series overlapped the bunny 90-degree probe; the approximately 15-second native sample began during that same probe. The later heart probes followed the IPC interval. Treat this as a resource-confounded observation, not an exclusive performance measurement. Observed World2 rejected-frame/failure states remain factual; CPU contention may have affected timings and no causal attribution is made.",
        "profile_timestamp_from_source": profile_local,
    }

    report = {
        "source_revision": runtime.get("expected_revision"),
        "target_pid": 77333,
        "runtime_input": str(RUNTIME_PATH.relative_to(ROOT)),
        "native_sample_input": str(PROFILE_PATH.relative_to(ROOT)),
        "runtime_capture": {
            "created_at_utc": runtime.get("created_at_utc"),
            "completed_at_utc": runtime.get("completed_at_utc"),
            "duration_seconds": round((parse_utc(runtime["completed_at_utc"]) - parse_utc(runtime["created_at_utc"])).total_seconds(), 6),
            "samples_requested": runtime.get("samples_requested"),
            "samples_recorded": len(records),
            "interval_seconds": runtime.get("interval_seconds"),
            "target_revision_matches_all": all(record.get("target_instance_match") for record in records),
            "gui_fps_verified": runtime.get("gui_fps_verified"),
            "physics_step_milliseconds_is_fps": False,
        },
        "world2": {
            "authority_counts": authorities,
            "failure_record_count": len(failures),
            "failure_records": failures,
            "failure_message_counts": {
                message: sum(1 for item in failures if item["failure"] == message)
                for message in sorted({item["failure"] for item in failures})
            },
            "first_failure": failures[0] if failures else None,
            "last_failure": failures[-1] if failures else None,
            "failure_sample_index_runs": [
                {"first_sample_index": first, "last_sample_index": last,
                 "sample_count": last - first + 1}
                for first, last in _integer_runs([f["sample_index"] for f in failures])
            ],
            "tick_unchanged_runs": value_runs(records, "tick"),
            "sim_time_unchanged_runs": value_runs(records, "sim_time"),
            "tick_min": min((r["tick"] for r in parsed_records if r["tick"] is not None), default=None),
            "tick_max": max((r["tick"] for r in parsed_records if r["tick"] is not None), default=None),
            "sim_time_min_seconds": min((r["sim_time_seconds"] for r in parsed_records if r["sim_time_seconds"] is not None), default=None),
            "sim_time_max_seconds": max((r["sim_time_seconds"] for r in parsed_records if r["sim_time_seconds"] is not None), default=None),
        },
        "balloon_identity": {
            "ids_stable_across_all_records": bool(ids_by_sample) and all(ids == ids_by_sample[0] for ids in ids_by_sample),
            "stable_ids": ids_by_sample[0] if ids_by_sample else [],
            "count_stable_across_all_records": len({len(ids or []) for ids in ids_by_sample}) <= 1,
            "target_instance_match_all": bool(target_matches) and all(target_matches),
        },
        "runtime_series": {
            "cpu_percent": {"stats": numeric_stats(series("cpuPercent")), "raw": series("cpuPercent")},
            "gpu_percent": {"stats": numeric_stats(series("gpuPercent")), "raw": series("gpuPercent")},
            "slow_down_factor": {"stats": numeric_stats(series("slowDownFactor")), "raw": series("slowDownFactor")},
            "physics_step_milliseconds": {"stats": numeric_stats(series("physicsStepMilliseconds")), "raw": series("physicsStepMilliseconds"), "meaning": "IPC-reported physical step duration in milliseconds; not FPS and not a time cap."},
            "render_callback_fps_from_frame_statistics": {"stats": numeric_stats([{"value": r.get("render_callback_fps_from_status")} for r in parsed_records]), "raw": [{"sample_index": r["sample_index"], "started_at_utc": r["started_at_utc"], "value": r["render_callback_fps_from_status"]} for r in parsed_records], "meaning": "UI/frame callback rate from frameStatistics; not motion FPS and not verified GPU-presented FPS."},
        },
        "physics_call_limit": {
            "max_substeps_per_physics_thread_call": 4,
            "world2_fixed_substep_seconds": 1.0 / 240.0,
            "max_world2_simulated_time_per_full_mode_call_seconds_at_factor_1": 4.0 / 240.0,
            "source": "Sources/BalloonSpace/AppDelegate.swift sets maxSubstepsForStep = 4 and passes it to PhysicsWorld and World2 backend calls; Sources/BalloonWorld2/World2FixedScene.swift uses fixedSubstep = 1/240 and caps substeps by maxSubsteps.",
            "scope": "Per-call simulation step-count/world-time cap; it does not cap wall-clock duration of a solve. The reported physics_step_milliseconds can exceed one frame interval.",
        },
        "native_sample": {
            "nominal_duration_seconds": 15,
            "sampling_interval_reported": "1 millisecond",
            "sample_file_reported_physics_thread_samples": profile_meta.get("physics_thread_reported_sample_count"),
            "top_of_stack_method": "Use only the sample tool's raw 'Sort by top of stack' counts (threshold >=5); normalize leading Swift static/specialization labels while retaining original names. Do not sum rows into percentages.",
            "call_graph_interpretation": profile_meta,
            "raw_top_stack_counts": top_stack,
        },
        "measurement_concurrency": probe_notes,
        "records": parsed_records,
        "limits": [
            "The record series observes fixed-candidate behavior during the captured interval; it does not isolate the ground-probe CPU contention.",
            "Observed outerBudgetExhausted rejections are real records. The data does not establish whether CPU contention caused or worsened them.",
            "frameStatistics callback FPS is not motion FPS or verified GPU presentation. physicsStepMilliseconds is a duration, not FPS.",
        ],
    }
    OUTPUT_PATH.write_text(json.dumps(report, ensure_ascii=False, indent=2) + "\n")
    print(OUTPUT_PATH)


def _integer_runs(values: list[int]) -> list[tuple[int, int]]:
    runs: list[tuple[int, int]] = []
    if not values:
        return runs
    first = previous = values[0]
    for value in values[1:]:
        if value == previous + 1:
            previous = value
            continue
        runs.append((first, previous))
        first = previous = value
    runs.append((first, previous))
    return runs


if __name__ == "__main__":
    main()
