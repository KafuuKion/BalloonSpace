#!/usr/bin/env python3
"""Summarize build4 read-only IPC and sample top-of-stack evidence."""
from __future__ import annotations
import json, re, statistics
from datetime import datetime
from pathlib import Path
from typing import Any

ROOT = Path(__file__).resolve().parents[3]
BASE = ROOT / "data/investigations/startup-2026-09-30"
RUNTIME = BASE / "build4-native-startup/records.ndjson"
METADATA = BASE / "build4-native-startup/metadata.json"
FEEDBACK = BASE / "build4-native-startup/user-feedback.json"
PROFILE = BASE / "build4-native-sample.txt"
VERIFY = BASE / "build4-verification.json"
SHUTDOWN = BASE / "build4-native-shutdown.json"
OUTPUT = BASE / "build4-native-review.json"

def load_records(path: Path) -> list[dict[str, Any]]:
    return [json.loads(line) for line in path.read_text().splitlines() if line.strip()]

def normalize(symbol: str) -> str:
    value = symbol.strip()
    for prefix in ("specialized static ", "specialized ", "static "):
        if value.startswith(prefix):
            return value[len(prefix):]
    return value

def numeric(values: list[Any]) -> dict[str, Any]:
    xs = [v for v in values if isinstance(v, (int, float))]
    return {"count": len(xs), "min": min(xs) if xs else None, "median": statistics.median(xs) if xs else None, "max": max(xs) if xs else None}

def profile_summary(text: str) -> tuple[dict[str, Any], list[dict[str, Any]]]:
    pid = re.search(r"Analysis of sampling .*?\(pid (\d+)\)", text)
    date = re.search(r"^Date/Time:\s*(.+)$", text, re.MULTILINE)
    physics = re.search(r"^\s*(\d+) Thread_\d+: BalloonSpace\.Physics\s*$", text, re.MULTILINE)
    marker = "Sort by top of stack, same collapsed (when >= 5):"
    start = text.find(marker)
    entries = []
    row_re = re.compile(r"^\s{8,}(?P<symbol>.+?)\s+\(in (?P<image>.+?)\)\s+(?P<count>\d+)\s*$")
    if start >= 0:
        for line in text[start + len(marker):].splitlines():
            m = row_re.match(line)
            if m:
                raw = m.group("symbol").strip()
                entries.append({"raw_symbol": raw, "normalized_symbol": normalize(raw), "image": m.group("image").strip(), "top_of_stack_sample_count": int(m.group("count"))})
            elif entries and not line.strip():
                break
    return ({
        "pid": int(pid.group(1)) if pid else None,
        "date_time_local": date.group(1).strip() if date else None,
        "physics_thread_reported_sample_count": int(physics.group(1)) if physics else None,
        "selection": "Only raw rows in sample's explicit top-of-stack table with count >=5 are captured.",
        "normalization": "Strip one leading specialized static, specialized, or static prefix; raw symbols retained; normalized duplicates not merged.",
        "call_graph_percentages": "not calculated; inclusive/inline call graph counts are not exclusive function costs.",
        "parsed_rows": len(entries),
    }, entries)

def main() -> None:
    rows = load_records(RUNTIME)
    meta = json.loads(METADATA.read_text())
    feedback = json.loads(FEEDBACK.read_text())
    verification = json.loads(VERIFY.read_text())
    shutdown = json.loads(SHUTDOWN.read_text())
    sample_text = PROFILE.read_text(errors="replace")
    profile_meta, top_stack = profile_summary(sample_text)
    metrics = [r["commands"]["metrics"].get("json", {}).get("result", {}) for r in rows]
    pings = [r["commands"]["ping"].get("json", {}).get("result", {}) for r in rows]
    lists = [r["commands"]["list"].get("json", {}).get("result", {}) for r in rows]
    fps = []
    medians = []
    for item in metrics:
        line = item.get("frameStatistics", "")
        m = re.search(r"渲染\s*(\d+(?:\.\d+)?)\s*fps", line)
        if m: fps.append(float(m.group(1)))
        m = re.search(r"物理中位\s*(\d+(?:\.\d+)?)\s*ms", line)
        if m: medians.append(float(m.group(1)))
    ids = [[b.get("id") for b in item.get("balloons", [])] for item in lists]
    failures = [
        {"index": r["index"], "startedUTC": r["startedUTC"], "failure": pings[i].get("world2Failure"), "authority": pings[i].get("world2Authority")}
        for i, r in enumerate(rows) if pings[i].get("world2Failure") is not None
    ]
    started = datetime.fromisoformat(rows[0]["startedUTC"])
    ended = datetime.fromisoformat(rows[-1]["startedUTC"])
    report = {
        "build": {"version": "2.0.0", "build": "4", "revision": meta.get("revision"), "verificationPassed": verification.get("passed"), "verificationCheckCount": len(verification.get("checks", [])), "buildLog": str((BASE / "build4-build.log").relative_to(ROOT)), "buildJobs": 4, "buildDurationSeconds": 93.49},
        "inputs": {"runtimeRecords": str(RUNTIME.relative_to(ROOT)), "runtimeMetadata": str(METADATA.relative_to(ROOT)), "userFeedback": str(FEEDBACK.relative_to(ROOT)), "nativeSample": str(PROFILE.relative_to(ROOT)), "verification": str(VERIFY.relative_to(ROOT)), "shutdownCheck": str(SHUTDOWN.relative_to(ROOT))},
        "runtimeCapture": {"startedUTC": meta.get("startedUTC"), "finishedUTC": meta.get("finishedUTC"), "samples": len(rows), "intervalSeconds": meta.get("intervalSeconds"), "elapsedFirstToLastSampleSeconds": round((ended-started).total_seconds(), 6), "readOnly": meta.get("readOnly"), "screenCapture": meta.get("screenCapture"), "targetRevisionMatchesAll": all(p.get("build") == meta.get("revision") for p in pings), "motionFPSVerified": meta.get("motionFPSVerified"), "nativeCollisionVerified": meta.get("nativeCollisionVerified")},
        "world2": {"authorityCounts": {v: sum(p.get("world2Authority") == v for p in pings) for v in sorted({p.get("world2Authority") for p in pings}, key=str)}, "failureCount": len(failures), "failures": failures, "balloonCountStable": len({x.get("balloons") for x in metrics}) == 1, "balloonIDsStable": len({tuple(x or []) for x in ids}) == 1, "balloonIDs": ids[0] if ids else [], "targetBuildStable": len({p.get("build") for p in pings}) == 1},
        "series": {"physicsStepMilliseconds": {"stats": numeric([m.get("physicsStepMilliseconds") for m in metrics]), "meaning": "IPC duration measurement, not FPS or a wall-clock solve limit."}, "cpuPercent": numeric([m.get("cpuPercent") for m in metrics]), "gpuPercent": numeric([m.get("gpuPercent") for m in metrics]), "slowDownFactor": numeric([m.get("slowDownFactor") for m in metrics]), "frameStatisticsRenderCallbackFPS": {"stats": numeric(fps), "meaning": "Frame callback statistic; not balloon motion FPS and not verified GPU-presented FPS."}, "frameStatisticsPhysicsMedianMilliseconds": numeric(medians)},
        "userFeedback": feedback,
        "shutdownCheck": {"quitCommandExit": shutdown.get("returnCode"), "quitStderr": shutdown.get("stderr"), "exactNameProcessCheck": shutdown.get("exactNameProcessCheck"), "interpretation": "Exact-name pgrep found no running app at check time; failed IPC quit is not evidence that quit caused process exit."},
        "nativeSample": {"nominalDurationSeconds": 3, "sampleIntervalMilliseconds": 1, "profile": profile_meta, "rawTopOfStackCounts": top_stack},
        "limits": ["48 read-only samples show World2 state and reported step durations during this interval; they do not verify motion FPS or a controlled multi-ball collision delay.", "User feedback reports noticeable improvement with residual latency, and accepts window-squeeze contact geometry with no single-point deformation; this is user-reported behavior, not a quantified benchmark.", "Do not sum top-of-stack rows into CPU percentages or treat inclusive call-graph samples as exclusive function costs."]
    }
    OUTPUT.write_text(json.dumps(report, ensure_ascii=False, indent=2) + "\n")
    print(OUTPUT)

if __name__ == "__main__": main()
