#!/usr/bin/env python3
"""Read-only, bounded IPC sampling for an already running BalloonSpace release app."""

from __future__ import annotations

import argparse
import datetime as dt
import json
import pathlib
import re
import subprocess
import sys
import time
from typing import Any


COMMANDS = (
    ("ping", ()),
    ("metrics", ()),
    ("list", ()),
    ("retreat", ("--write", "false")),
)
COMMAND_TIMEOUT_SECONDS = 5


def utc_now() -> str:
    return dt.datetime.now(dt.timezone.utc).isoformat(timespec="milliseconds").replace("+00:00", "Z")


def decode_output(value: str | bytes | None) -> str:
    if value is None:
        return ""
    if isinstance(value, bytes):
        return value.decode("utf-8", errors="replace")
    return value


def invoke(ctl: pathlib.Path, command: str, args: tuple[str, ...]) -> dict[str, Any]:
    argv = [str(ctl), command, *args, "--raw"]
    started = utc_now()
    try:
        completed = subprocess.run(
            argv,
            capture_output=True,
            text=True,
            timeout=COMMAND_TIMEOUT_SECONDS,
            check=False,
        )
        stdout = completed.stdout
        stderr = completed.stderr
        returncode: int | None = completed.returncode
        timed_out = False
    except subprocess.TimeoutExpired as exc:
        stdout = decode_output(exc.stdout)
        stderr = decode_output(exc.stderr)
        returncode = None
        timed_out = True
    except OSError as exc:
        stdout = ""
        stderr = f"{type(exc).__name__}: {exc}"
        returncode = None
        timed_out = False

    parsed: Any = None
    parse_error: str | None = None
    if stdout.strip():
        try:
            parsed = json.loads(stdout)
        except json.JSONDecodeError as exc:
            parse_error = str(exc)
    return {
        "command": command,
        "argv": argv,
        "started_at_utc": started,
        "finished_at_utc": utc_now(),
        "timeout_seconds": COMMAND_TIMEOUT_SECONDS,
        "timed_out": timed_out,
        "returncode": returncode,
        "stdout": stdout,
        "stderr": stderr,
        "parsed_json": parsed,
        "json_parse_error": parse_error,
    }


def response_result(command_record: dict[str, Any]) -> dict[str, Any] | None:
    parsed = command_record.get("parsed_json")
    if not isinstance(parsed, dict) or parsed.get("ok") is not True:
        return None
    result = parsed.get("result")
    return result if isinstance(result, dict) else None


def parallelism_matches(result: dict[str, Any] | None, expected: int | None) -> bool | None:
    if result is None:
        return None
    value = result.get("world2IslandParallelism")
    if expected is None:
        return value is None
    return value == expected


def retreat_clock(result: dict[str, Any] | None) -> tuple[int | None, float | None]:
    if result is None:
        return None, None
    report = result.get("report")
    if not isinstance(report, str):
        return None, None
    match = re.search(r"世界：tick=(-?\d+).*?simTime=([0-9.eE+-]+)\s*s", report)
    if match is None:
        return None, None
    try:
        return int(match.group(1)), float(match.group(2))
    except ValueError:
        return None, None


def sample_summary(commands: dict[str, dict[str, Any]], expected_revision: str,
                   expected_parallelism: int | None) -> dict[str, Any]:
    ping = response_result(commands.get("ping", {}))
    metrics = response_result(commands.get("metrics", {}))
    balloon_list = response_result(commands.get("list", {}))
    retreat = response_result(commands.get("retreat", {}))
    tick, sim_time = retreat_clock(retreat)
    frame_statistics = (ping or metrics or {}).get("frameStatistics")
    callback_fps = re.search(r"渲染([0-9]+)\s*fps", frame_statistics) if isinstance(frame_statistics, str) else None

    revision = ping.get("build") if ping else None
    ids: list[int | str] | None = None
    if balloon_list is not None and isinstance(balloon_list.get("balloons"), list):
        ids = sorted(
            (balloon.get("id") for balloon in balloon_list["balloons"] if isinstance(balloon, dict)),
            key=lambda item: (str(type(item)), str(item)),
        )

    return {
        "target_revision": revision,
        "target_revision_matches": revision == expected_revision if revision is not None else False,
        "world2_authority": (ping or metrics or {}).get("world2Authority"),
        "world2_failure": (ping or metrics or {}).get("world2Failure"),
        "power_level": (ping or metrics or {}).get("powerLevel"),
        "slow_down_factor": (ping or metrics or {}).get("slowDownFactor"),
        "frame_statistics": frame_statistics,
        "render_callback_fps_from_status": int(callback_fps.group(1)) if callback_fps else None,
        "render_callback_fps_is_gpu_presented_fps": False,
        "island_parallelism": {
            "expected": expected_parallelism,
            "ping": (ping or {}).get("world2IslandParallelism"),
            "metrics": (metrics or {}).get("world2IslandParallelism"),
            "ping_matches": parallelism_matches(ping, expected_parallelism),
            "metrics_matches": parallelism_matches(metrics, expected_parallelism),
        },
        "balloon_count": balloon_list.get("count") if balloon_list else None,
        "balloon_ids": ids,
        "physics_step_milliseconds": metrics.get("physicsStepMilliseconds") if metrics else None,
        "physics_step_milliseconds_is_fps": False,
        "tick": tick,
        "sim_time": sim_time,
    }


def detect_regressions(summaries: list[dict[str, Any]]) -> None:
    previous: dict[str, Any] | None = None
    for summary in summaries:
        summary["tick_regressed"] = False
        summary["sim_time_regressed"] = False
        if not summary.get("target_revision_matches"):
            summary["target_instance_match"] = False
            continue
        summary["target_instance_match"] = True
        if previous is not None:
            tick = summary.get("tick")
            previous_tick = previous.get("tick")
            sim_time = summary.get("sim_time")
            previous_sim_time = previous.get("sim_time")
            summary["tick_regressed"] = (
                isinstance(tick, (int, float)) and isinstance(previous_tick, (int, float))
                and tick < previous_tick
            )
            summary["sim_time_regressed"] = (
                isinstance(sim_time, (int, float)) and isinstance(previous_sim_time, (int, float))
                and sim_time < previous_sim_time
            )
            summary["balloon_ids_changed"] = summary.get("balloon_ids") != previous.get("balloon_ids")
            summary["balloon_count_changed"] = summary.get("balloon_count") != previous.get("balloon_count")
        else:
            summary["balloon_ids_changed"] = False
            summary["balloon_count_changed"] = False
        previous = summary


def parse_args() -> argparse.Namespace:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--ctl", required=True, type=pathlib.Path, help="显式balloonctl可执行文件路径")
    parser.add_argument("--expected-revision", required=True, help="与ping.result.build匹配的BuildInfo revision")
    parser.add_argument(
        "--expected-parallelism", required=True,
        help="期望的world2IslandParallelism整数，2.0未提供该字段时填写empty",
    )
    parser.add_argument("--output-dir", required=True, type=pathlib.Path, help="新建或已有的结果目录")
    parser.add_argument("--samples", type=int, default=5, help="样本数，默认5")
    parser.add_argument("--interval-seconds", type=float, default=2.0, help="样本间隔秒数，默认2")
    args = parser.parse_args()
    if args.samples < 1:
        parser.error("--samples必须大于0")
    if args.interval_seconds < 0:
        parser.error("--interval-seconds不能小于0")
    if args.expected_parallelism == "empty":
        args.expected_parallelism_value = None
    else:
        try:
            args.expected_parallelism_value = int(args.expected_parallelism)
        except ValueError:
            parser.error("--expected-parallelism应为整数或empty")
        if args.expected_parallelism_value < 1:
            parser.error("--expected-parallelism整数必须大于0")
    return args


def main() -> int:
    args = parse_args()
    ctl = args.ctl.expanduser().resolve()
    if not ctl.is_file() or not ctl.stat().st_mode & 0o111:
        print(f"balloonctl不存在或不可执行：{ctl}", file=sys.stderr)
        return 2

    args.output_dir = args.output_dir.expanduser().resolve()
    args.output_dir.mkdir(parents=True, exist_ok=True)
    started = utc_now()
    records: list[dict[str, Any]] = []
    summaries: list[dict[str, Any]] = []
    stop_reason: str | None = None

    for sample_index in range(args.samples):
        sample_started = utc_now()
        commands: dict[str, dict[str, Any]] = {}
        for command, command_args in COMMANDS:
            command_record = invoke(ctl, command, command_args)
            commands[command] = command_record
            if command == "ping":
                ping_result = response_result(command_record)
                revision = ping_result.get("build") if ping_result else None
                if revision != args.expected_revision:
                    stop_reason = "ping revision不匹配；停止后续IPC，未将其他实例的数据归入目标包"
                    break
            if command_record["returncode"] != 0 or command_record["timed_out"]:
                stop_reason = f"{command}调用失败或超时；停止本次后续IPC"
                break
        summary = sample_summary(commands, args.expected_revision, args.expected_parallelism_value)
        summaries.append(summary)
        records.append({
            "sample_index": sample_index + 1,
            "started_at_utc": sample_started,
            "finished_at_utc": utc_now(),
            "target_instance_match": summary["target_revision_matches"],
            "commands": commands,
            "summary": summary,
        })
        if stop_reason is not None:
            break
        if sample_index + 1 < args.samples:
            time.sleep(args.interval_seconds)

    detect_regressions(summaries)
    for record, summary in zip(records, summaries):
        record["summary"] = summary

    report = {
        "schema_version": 1,
        "purpose": "只读release运行态IPC采样；不修改设置、不控制App、不操作UI",
        "created_at_utc": started,
        "completed_at_utc": utc_now(),
        "ctl_path": str(ctl),
        "expected_revision": args.expected_revision,
        "expected_parallelism": args.expected_parallelism_value,
        "samples_requested": args.samples,
        "samples_recorded": len(records),
        "interval_seconds": args.interval_seconds,
        "command_timeout_seconds": COMMAND_TIMEOUT_SECONDS,
        "commands_used": [
            "ping --raw", "metrics --raw", "list --raw", "retreat --write false --raw"
        ],
        "stop_reason": stop_reason,
        "gui_fps_verified": False,
        "dock_click_verified": False,
        "physics_step_milliseconds_note": "物理步耗时不是GUI FPS",
        "records": records,
    }
    output_path = args.output_dir / "release-runtime-sample.json"
    output_path.write_text(json.dumps(report, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    print(f"只读采样记录：{output_path}")
    print(f"样本数：{len(records)}/{args.samples}；目标revision匹配：{all(s.get('target_revision_matches') for s in summaries)}")
    if stop_reason:
        print(f"停止原因：{stop_reason}")
    print("GUI FPS与Dock点击：未验证；physicsStepMilliseconds不是FPS")
    return 0 if stop_reason is None else 1


if __name__ == "__main__":
    raise SystemExit(main())
