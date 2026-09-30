#!/usr/bin/env python3
"""Run each unique registered gate once against an already-linked, unmodified baseline binary."""
import argparse
from concurrent.futures import ThreadPoolExecutor, as_completed
import csv
import hashlib
import json
import os
from pathlib import Path
import re
import subprocess
import sys
from datetime import datetime, timezone
import time

ROOT = Path(__file__).resolve().parents[3]
DEFAULT_PROTOTYPE = ROOT / "data/investigations/red-current-2026-10-01/behavior-prototype"
DEFAULT_REGISTRY = ROOT / "data/investigations/rehaul-2026-09/behavior-prototype/phase3-integration-bfd-2026-09-24/math"
DEFAULT_TESTS = DEFAULT_PROTOTYPE / "WorldTests.swift"
DEFAULT_BINARY = ROOT / "build/red-current-2026-10-01-pilot-compat/unmodified-world-tests"
DEFAULT_BASE_OBJECTS = ROOT / "build/red-current-2026-10-01-pilot-compat/base-objects"
SOURCE_PATHS = [
    "Kernel.swift", "PortableSparseCholesky.swift", "P3ContactMath.swift", "P3GasMediumMath.swift",
    "P3RetreatController.swift", "BoundedIslandExecutor.swift", "WorldGas.swift", "World.swift",
    "WorldTests.swift", "probe/AssetAdapter.swift", "probe/Metrics.swift",
    "candidate-local-inflation/CandidateLocalInflationAdapter.swift",
    "candidate-shared-inflation-reference/SharedInflationAdapter.swift",
]
BASE_OBJECT_NAMES = ["Kernel", "PortableSparseCholesky", "P3ContactMath", "P3GasMediumMath", "P3RetreatController", "BoundedIslandExecutor", "WorldGas", "World", "WorldTests", "AssetAdapter", "Metrics", "CandidateLocalInflationAdapter", "SharedInflationAdapter"]
GATE_DECLARATION = re.compile(r'^\s*\("([^\"]+)"\s*,', re.M)
RESULT_LINE = re.compile(r"^RESULT passed=(\d+) failed=(\d+) total=(\d+)$", re.M)


def sha(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as handle:
        for block in iter(lambda: handle.read(1024 * 1024), b""):
            h.update(block)
    return h.hexdigest()


def input_hashes(binary: Path, prototype: Path, tests_source: Path, registry: Path, base_objects: Path) -> dict:
    source_hashes = {name: sha(prototype / name) for name in SOURCE_PATHS}
    diff_hashes = {path.name: sha(path) for path in sorted(registry.glob("red-*.diff")) if path.is_file()}
    return {
        "binary": sha(binary),
        "tests_source": sha(tests_source),
        "sources": source_hashes,
        "registry_tsv": sha(registry / "red-registry.tsv"),
        "registry_diffs": diff_hashes,
        "base_objects": {f"{name}.o": sha(base_objects / f"{name}.o") for name in BASE_OBJECT_NAMES},
    }


def registry_gates(registry: Path) -> tuple[list[dict], list[str], list[dict]]:
    with (registry / "red-registry.tsv").open(newline="") as handle:
        records = list(csv.DictReader(handle, delimiter="\t"))
    active = [r for r in records if "【退役Q77】" not in r.get("diff重生", "") and r.get("状态", "active") != "retired"]
    missing = [r["新编号"] for r in active if not (registry / f"red-{r['新编号']}.diff").is_file()]
    gates: dict[str, list[str]] = {}
    for row in active:
        if row["新编号"] in missing:
            continue
        for gate in row.get("预定变红的门", "").split():
            gates.setdefault(gate, []).append(row["新编号"])
    mapping = [{"gate": gate, "control_count": len(ids), "controls": " ".join(ids)} for gate, ids in gates.items()]
    return mapping, missing, active


def declared_gates(test_source: Path) -> set[str]:
    source = test_source.read_text()
    if "#if !GOLDEN_BASE" not in source or "#else" not in source:
        raise ValueError("Could not isolate the normal (non-GOLDEN_BASE) test table")
    normal = source.split("#if !GOLDEN_BASE", 1)[1].split("#else", 1)[0]
    return {match.group(1).split()[0] for match in GATE_DECLARATION.finditer(normal)}


def write_gate_map(output: Path, registry: Path, tests_source: Path) -> dict:
    mapping, missing, active = registry_gates(registry)
    declared = declared_gates(tests_source)
    unregistered = sorted({item["gate"] for item in mapping} - declared)
    if unregistered:
        raise SystemExit(f"Registered gate IDs are absent from the normal WorldTests table: {unregistered}")
    output.parent.mkdir(parents=True, exist_ok=True)
    with output.open("w", newline="") as handle:
        writer = csv.DictWriter(handle, fieldnames=["gate", "control_count", "controls"], delimiter="\t", lineterminator="\n")
        writer.writeheader()
        writer.writerows(mapping)
    return {"unique_gate_count": len(mapping), "active_rows": len(active), "diff_controls": sum(1 for r in active if r["新编号"] not in set(missing)), "missing_diff_controls": missing, "test_source_gate_count": len(declared), "registered_gates_missing_from_tests": unregistered, "gate_map_tsv": str(output)}


def run_one(binary: Path, prototype: Path, output: Path, gate: str, timeout_seconds: float) -> dict:
    env = os.environ.copy()
    env["WORLD_TESTS_ONLY"] = gate
    env["VECLIB_MAXIMUM_THREADS"] = "1"
    env["BALLOON_SPARSE_BACKEND"] = "accelerate"
    started = datetime.now(timezone.utc).isoformat()
    tick = time.monotonic()
    timed_out = False
    try:
        proc = subprocess.run([str(binary)], cwd=prototype, env=env, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, errors="replace", check=False, timeout=timeout_seconds)
        return_code = proc.returncode
        output_text = proc.stdout
    except subprocess.TimeoutExpired as error:
        timed_out = True
        return_code = None
        output_text = error.stdout or ""
        if isinstance(output_text, bytes):
            output_text = output_text.decode(errors="replace")
        output_text += f"\nBASELINE_GATE_TIMEOUT after {timeout_seconds:.3f}s\n"
    log = output / "gates" / f"{gate}.log"
    log.parent.mkdir(parents=True, exist_ok=True)
    log.write_text(output_text)
    result_lines = RESULT_LINE.findall(output_text)
    all_pass_lines = [line for line in output_text.splitlines() if line.startswith("PASS ")]
    gate_pass_lines = [line for line in all_pass_lines if line.startswith(f"PASS {gate} ")]
    any_fail_lines = [line for line in output_text.splitlines() if line.startswith("FAIL ")]
    selected_totals = {int(item[2]) for item in result_lines}
    exact_success = (
        not timed_out
        and return_code == 0
        and len(result_lines) == 1
        and result_lines[0] == ("1", "0", "1")
        and len(gate_pass_lines) == 1
        and len(all_pass_lines) == 1
        and not any_fail_lines
        and selected_totals == {1}
    )
    return {
        "gate": gate,
        "status": "timeout" if timed_out else ("baseline_pass" if exact_success else "baseline_failed_or_invalid"),
        "exit_code": return_code,
        "result_line_count": len(result_lines),
        "result": " ".join(result_lines[0]) if len(result_lines) == 1 else "",
        "pass_line_count": len(gate_pass_lines),
        "fail_lines": " | ".join(any_fail_lines),
        "log": str(log),
        "started_at_utc": started,
        "finished_at_utc": datetime.now(timezone.utc).isoformat(),
        "wall_s": round(time.monotonic() - tick, 6),
        "timeout_seconds": timeout_seconds,
    }


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--binary", type=Path, default=DEFAULT_BINARY, help="Already-linked unmodified baseline WorldTests executable; this script never builds it")
    parser.add_argument("--output", type=Path, required=True)
    parser.add_argument("--registry", type=Path, default=DEFAULT_REGISTRY)
    parser.add_argument("--prototype", type=Path, default=DEFAULT_PROTOTYPE, help="Directory used as the test process working directory")
    parser.add_argument("--tests-source", type=Path, default=DEFAULT_TESTS)
    parser.add_argument("--base-objects", type=Path, default=DEFAULT_BASE_OBJECTS, help="13 baseline .o files used to link --binary; hashes are captured before and after")
    parser.add_argument("--only", nargs="+", help="Run only these gate IDs; each still runs in its own process")
    parser.add_argument("--jobs", type=int, default=9)
    parser.add_argument("--timeout-seconds", type=float, default=180.0, help="Per-gate process timeout; timeout is recorded as non-pass")
    parser.add_argument("--list-gates", action="store_true", help="Write only the static registry-to-gate map; do not run a binary")
    args = parser.parse_args()
    if args.jobs < 1 or args.jobs > 9:
        raise SystemExit("--jobs must be between 1 and 9")
    if args.timeout_seconds <= 0:
        raise SystemExit("--timeout-seconds must be positive")
    args.output = args.output.resolve()
    if not args.list_gates and args.output.exists() and any(args.output.iterdir()):
        raise SystemExit(f"output directory must be new or empty: {args.output}")
    map_path = args.output / "baseline-gate-map.tsv" if args.list_gates else args.output / "gate-map.tsv"
    static = write_gate_map(map_path, args.registry.resolve(), args.tests_source.resolve())
    if args.list_gates:
        print(json.dumps(static, ensure_ascii=False))
        return
    binary = args.binary.resolve()
    if not binary.is_file() or not os.access(binary, os.X_OK):
        raise SystemExit(f"baseline binary is not an executable file: {binary}")
    base_objects = args.base_objects.resolve()
    missing_objects = [f"{name}.o" for name in BASE_OBJECT_NAMES if not (base_objects / f"{name}.o").is_file()]
    if missing_objects:
        raise SystemExit(f"missing baseline object files: {missing_objects}")
    mapping, missing, active = registry_gates(args.registry.resolve())
    if args.only:
        wanted = set(args.only)
        known = {item["gate"] for item in mapping}
        unknown = wanted - known
        if unknown:
            raise SystemExit(f"--only contains gates not selected by current active diff controls: {sorted(unknown)}")
        mapping = [item for item in mapping if item["gate"] in wanted]
    declared = declared_gates(args.tests_source.resolve())
    for item in mapping:
        if item["gate"] not in declared:
            raise SystemExit(f"unregistered test gate in current WorldTests: {item['gate']}")
    args.output.mkdir(parents=True, exist_ok=True)
    run_started = datetime.now(timezone.utc).isoformat()
    run_tick = time.monotonic()
    before_hashes = input_hashes(binary, args.prototype.resolve(), args.tests_source.resolve(), args.registry.resolve(), base_objects)
    captured_environment = {
        "BALLOON_SPARSE_BACKEND": "accelerate",
        "VECLIB_MAXIMUM_THREADS": "1",
        "ACCELERATE_NEW_LAPACK_inherited": os.environ.get("ACCELERATE_NEW_LAPACK"),
    }
    results = []
    with ThreadPoolExecutor(max_workers=args.jobs) as pool:
        future_to_gate = {pool.submit(run_one, binary, args.prototype.resolve(), args.output, row["gate"], args.timeout_seconds): row["gate"] for row in mapping}
        for future in as_completed(future_to_gate):
            result = future.result()
            results.append(result)
            with (args.output / "baseline-progress.jsonl").open("a") as handle:
                handle.write(json.dumps(result, ensure_ascii=False) + "\n")
    by_gate = {item["gate"]: item for item in results}
    ordered = [by_gate[row["gate"]] for row in mapping]
    with (args.output / "baseline-gates.tsv").open("w", newline="") as handle:
        fields = ["gate", "status", "exit_code", "result_line_count", "result", "pass_line_count", "fail_lines", "log", "started_at_utc", "finished_at_utc", "wall_s", "timeout_seconds"]
        writer = csv.DictWriter(handle, fieldnames=fields, delimiter="\t", lineterminator="\n")
        writer.writeheader()
        writer.writerows(ordered)
    after_hashes = input_hashes(binary, args.prototype.resolve(), args.tests_source.resolve(), args.registry.resolve(), base_objects)
    input_drift = before_hashes != after_hashes
    if input_drift:
        for item in ordered:
            if item["status"] == "baseline_pass":
                item["status"] = "input_drift_invalid"
        with (args.output / "baseline-gates.tsv").open("w", newline="") as handle:
            fields = ["gate", "status", "exit_code", "result_line_count", "result", "pass_line_count", "fail_lines", "log", "started_at_utc", "finished_at_utc", "wall_s", "timeout_seconds"]
            writer = csv.DictWriter(handle, fieldnames=fields, delimiter="\t", lineterminator="\n")
            writer.writeheader()
            writer.writerows(ordered)
    run_finished = datetime.now(timezone.utc).isoformat()
    summary = {
        "binary": str(binary), "base_objects": str(base_objects),
        "inputs_before": before_hashes, "inputs_after": after_hashes,
        "input_drift": input_drift,
        "started_at_utc": run_started, "finished_at_utc": run_finished,
        "wall_s": round(time.monotonic() - run_tick, 6),
        "environment": captured_environment,
        "unique_gates": len(mapping), "active_rows": len(active),
        "diff_controls": static["diff_controls"], "missing_diff_controls": missing,
        "jobs": args.jobs, "world_tests_only_one_gate_per_process": True,
        "only": [item["gate"] for item in mapping], "timeout_seconds_per_gate": args.timeout_seconds,
        "strict_success_rule": "exit 0, exactly one RESULT passed=1 failed=0 total=1 line, exactly one PASS for this gate, and no FAIL lines",
        "baseline_pass": sum(item["status"] == "baseline_pass" for item in ordered) if not input_drift else 0,
        "baseline_failed_or_invalid": sum(item["status"] != "baseline_pass" for item in ordered),
        "compiled": False, "controls_mutated": False,
    }
    (args.output / "baseline-summary.json").write_text(json.dumps(summary, indent=2, ensure_ascii=False) + "\n")
    print(json.dumps(summary, ensure_ascii=False))
    if summary["baseline_failed_or_invalid"]:
        sys.exit(1)


if __name__ == "__main__":
    main()
