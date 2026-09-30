"""Audit final red hits against actual logs and green baseline; never runs or changes controls."""
import collections
import hashlib
import json
from pathlib import Path
import re

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[2]
FULL = HERE / "full-adapted"
BASE = HERE / "baseline-all-adapted"
PROTOTYPE = HERE / "behavior-prototype-adapted"
REGISTRY = PROTOTYPE / "phase3-integration-bfd-2026-09-24/math"


def sha(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def main():
    summary = json.loads((FULL / "run-summary.json").read_text())
    metadata = json.loads((FULL / "metadata.json").read_text())
    rows = [json.loads(line) for line in (FULL / "progress.jsonl").read_text().splitlines() if line.strip()]
    baseline = json.loads((BASE / "baseline-summary.json").read_text())
    baseline_rows = [json.loads(line) for line in (BASE / "baseline-progress.jsonl").read_text().splitlines() if line.strip()]
    green = {row["gate"] for row in baseline_rows if row["status"] == "baseline_pass" and row["exit_code"] == 0}
    checks = {
        "337_selected": len(metadata["selected"]) == 337,
        "unique_complete_progress": len(rows) == len(set(row["name"] for row in rows)) == len(metadata["selected"]),
        "selected_matches_progress": set(metadata["selected"]) == {row["name"] for row in rows},
        "runner_summary_counts_match": summary["selected_count"] == len(rows) and summary["ok_count"] == sum(row["status"] == "ok" for row in rows),
        "baseline_all_142_green": baseline["unique_gates"] == baseline["baseline_pass"] == len(green) == 142 and baseline["baseline_failed_or_invalid"] == 0,
        "baseline_no_input_drift": baseline["input_drift"] is False,
        "no_runner_input_drift_report": not (FULL / "input-drift.txt").exists(),
        "all_13_current_freeze_hashes_match": all(sha(PROTOTYPE / name) == value for name, value in metadata["source_sha256"].items()),
        "current_registry_hash_matches": sha(REGISTRY / "red-registry.tsv") == metadata["registry_sha256"],
        "all_selected_diff_hashes_match": all(sha(REGISTRY / f"red-{name}.diff") == value for name, value in metadata["diff_sha256"].items()),
    }
    production_rows = []
    for name in ["Kernel.swift", "PortableSparseCholesky.swift", "P3ContactMath.swift", "P3GasMediumMath.swift", "WorldGas.swift", "World.swift", "BoundedIslandExecutor.swift", "P3RetreatController.swift"]:
        source = ROOT / "Sources/BalloonWorld2" / name
        production_rows.append({"name": name, "production_sha256": sha(source), "freeze_sha256": metadata["source_sha256"][name], "equal": sha(source) == metadata["source_sha256"][name]})
    checks["all_8_production_mirrors_match_freeze"] = all(row["equal"] for row in production_rows)
    hits = []
    for row in rows:
        gate = row["observed"]
        log = FULL / row["name"] / f"run-{gate}{'-fallback' if row['fallback'] else ''}.log"
        data = log.read_text(errors="replace") if log.exists() else ""
        results = re.findall(r"^RESULT passed=(\d+) failed=(\d+) total=(\d+)$", data, re.M)
        failures = re.findall(r"^FAIL (\S+) ", data, re.M)
        valid = row["status"] == "ok" and gate in row["named_gates"].split() and gate in green and results == [("0", "1", "1")] and failures == [gate] and not re.search(r"^PASS ", data, re.M)
        hits.append({"control": row["name"], "gate": gate, "valid": valid, "log": str(log.relative_to(ROOT)), "log_sha256": sha(log) if log.exists() else None, "result": results, "failures": failures, "fallback": row["fallback"]})
    checks["all_hits_have_exact_failed_single_gate_logs_and_green_baseline"] = all(row["valid"] for row in hits)
    output = {"passed": all(checks.values()), "checks": checks, "runner_summary": summary, "status_counts": dict(collections.Counter(row["status"] for row in rows)), "valid_hits": sum(row["valid"] for row in hits), "missing_diff_not_selected": metadata["missing_diff"], "production_mirrors": production_rows, "hits": hits, "inputs": {"summary_sha256": sha(FULL / "run-summary.json"), "metadata_sha256": sha(FULL / "metadata.json"), "progress_sha256": sha(FULL / "progress.jsonl"), "baseline_summary_sha256": sha(BASE / "baseline-summary.json")}, "limits": ["Four active rows without diffs are not executed red controls.", "Five retired controls remain excluded by the runner.", "Runner logs do not retain each child exit code; strict failure evidence uses the single-gate FAIL and RESULT lines from the unchanged main that exits 1 on a failure.", "These mathematical controls do not establish native motion FPS or human interaction acceptance."]}
    (HERE / "full-result-recomputed.json").write_text(json.dumps(output, indent=2) + "\n")
    print(json.dumps({key: output[key] for key in ["passed", "checks", "status_counts", "valid_hits", "missing_diff_not_selected"]}, indent=2))
    return 0 if output["passed"] else 1


if __name__ == "__main__":
    raise SystemExit(main())
