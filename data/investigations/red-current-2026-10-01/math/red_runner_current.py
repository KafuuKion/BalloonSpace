#!/usr/bin/env python3
"""Timed World red controls. All logs and build products stay under --output."""

from __future__ import annotations

import argparse
import concurrent.futures
import csv
from datetime import datetime, timezone
import hashlib
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import time
import threading
import traceback


HERE = Path(__file__).resolve().parent
PROTOTYPE = HERE.parent.parent
ROOT = PROTOTYPE.parents[3]
DEFAULT_REGISTRY = PROTOTYPE / "phase3-integration-bfd-2026-09-24/math"
Q77_RETIRED_MARKER = "【退役Q77】"
CORE = ["Kernel.swift", "PortableSparseCholesky.swift", "P3ContactMath.swift", "P3GasMediumMath.swift"]
EXTRA = ["WorldGas.swift", "World.swift", "WorldTests.swift", "probe/AssetAdapter.swift", "probe/Metrics.swift", "candidate-local-inflation/CandidateLocalInflationAdapter.swift", "candidate-shared-inflation-reference/SharedInflationAdapter.swift"]


# Bound subprocesses, not their physical threads. Accelerate runs keep their existing ENV1 contract.
PROCESS_SLOTS = threading.BoundedSemaphore(9)
BUILD_SLOTS = threading.BoundedSemaphore(4)


def call_output(*args, **kwargs):
    with PROCESS_SLOTS:
        return subprocess.check_output(*args, **kwargs)


def compile_call(*args, **kwargs):
    with BUILD_SLOTS:
        return call(*args, **kwargs)


def scheduled_controls(rows, compile_fn, run_fn, build_jobs, run_jobs):
    """Publish each compiled binary immediately; never occupy run workers waiting for initial builds."""
    with concurrent.futures.ThreadPoolExecutor(max_workers=build_jobs) as builds, \
         concurrent.futures.ThreadPoolExecutor(max_workers=run_jobs) as runs:
        futures = {builds.submit(compile_fn, row): (row, True) for row in rows}
        while futures:
            done, _ = concurrent.futures.wait(futures, return_when=concurrent.futures.FIRST_COMPLETED)
            for future in done:
                row, building = futures.pop(future)
                if building and future.exception() is None:
                    futures[runs.submit(run_fn, row, future.result())] = (row, False)
                else:
                    yield row, future


def sources() -> list[str]:
    optional = [name for name in ["P3RetreatController.swift", "BoundedIslandExecutor.swift"]
                if (PROTOTYPE / name).exists()]
    return CORE + optional + EXTRA


def registry_rows(registry: Path) -> list[dict[str, str]]:
    with (registry / "red-registry.tsv").open() as handle:
        rows = list(csv.DictReader(handle, delimiter="\t"))
    for row in rows:
        if Q77_RETIRED_MARKER in row["diff重生"]:
            row["状态"] = "retired"
        else:
            row["状态"] = row.get("状态") or "active"
    return rows


def call(argv: list[str], cwd: Path, log: Path, env: dict[str, str] | None = None) -> tuple[float, int]:
    start = time.monotonic()
    with PROCESS_SLOTS, log.open("wb") as handle:
        result = subprocess.run(argv, cwd=cwd, env=env, stdout=handle, stderr=subprocess.STDOUT, check=False)
    code = result.returncode
    if code == 0 and Path(argv[0]).name in ("swiftc", "swift-frontend"):
        # The shipping SwiftPM build emits the legacy CLAPACK deprecations as warnings.
        # Preserve those two diagnostics verbatim; reject every other compiler warning.
        warnings = [line for line in log.read_text(errors="replace").splitlines() if ": warning:" in line]
        unexpected = [line for line in warnings if re.search(r"warning: '(dpotrf_|dpotrs_)' was deprecated in macOS 13\.3", line) is None]
        if unexpected:
            with log.open("a") as audit:
                audit.write("\nREJECTED unexpected compiler warning(s):\n" + "\n".join(unexpected) + "\n")
            code = 90
    return time.monotonic() - start, code


def prepare(name: str, registry: Path, dest: Path) -> tuple[dict[str, Path], list[str]]:
    if dest.exists():
        shutil.rmtree(dest)
    dest.mkdir(parents=True)
    diff = registry / f"red-{name}.diff"
    changed = re.findall(r"^\+\+\+ b/(.*)$", diff.read_text(), re.M)
    if len(changed) != 1:
        raise RuntimeError(f"{name}: expected exactly one changed file, got {changed}")
    paths = {name: PROTOTYPE / name for name in sources()}
    target = changed[0]
    if target not in paths:
        raise RuntimeError(f"{name}: unrecognized target {target}")
    # patch expects the root-relative source path; copy only the changed file.
    patched = dest / target
    patched.parent.mkdir(parents=True, exist_ok=True)
    shutil.copy2(paths[target], patched)
    patch_time, patch_code = call(["patch", "-s", "-p1", "-i", str(diff)], dest, dest / "patch.log")
    if patch_code:
        raise RuntimeError(f"{name}: patch failed in {patch_time:.3f}s; see {dest / 'patch.log'}")
    if target == "WorldTests.swift":
        # Its #filePath is the fixture root. Keep the same mirrored relative path as the legacy runner.
        mirror = dest / "data/investigations/rehaul-2026-09/behavior-prototype"
        mirror.mkdir(parents=True)
        (dest / "Resources").symlink_to(ROOT / "Resources")
        for entry in PROTOTYPE.iterdir():
            if entry.name != "WorldTests.swift":
                (mirror / entry.name).symlink_to(entry)
        shutil.move(patched, mirror / target)
        patched = mirror / target
    paths[target] = patched
    return paths, changed


def swift_flags(cache: Path) -> list[str]:
    return ["swiftc", "-swift-version", "6", "-O", "-framework", "Accelerate", "-module-cache-path", str(cache)]


def frontend_flags(cache: Path) -> list[str]:
    frontend = call_output(["xcrun", "--find", "swift-frontend"], text=True).strip()
    sdk = call_output(["xcrun", "--show-sdk-path"], text=True).strip()
    return [frontend, "-swift-version", "6", "-O", "-sdk", sdk, "-module-cache-path", str(cache)]


def base_objects(out: Path, src: list[str], cache: Path) -> tuple[dict[str, Path], float]:
    folder = out / "base-objects"
    folder.mkdir(parents=True, exist_ok=True)
    argv = swift_flags(cache) + ["-c", "-parse-as-library", "-module-name", "main"] + [str(PROTOTYPE / s) for s in src]
    seconds, code = call(argv, folder, out / "base-build.log")
    if code:
        raise RuntimeError(f"base object build failed; see {out / 'base-build.log'}")
    objects = {s: folder / f"{Path(s).stem}.o" for s in src}
    missing = [str(v) for v in objects.values() if not v.exists()]
    if missing:
        raise RuntimeError(f"base object build omitted {missing}")
    return objects, seconds


def classify_legacy(log: Path, gates: list[str]) -> str:
    data = log.read_text(errors="replace")
    return "ok" if all(re.search(rf"^FAIL {re.escape(g)} ", data, re.M) for g in gates) else "CHECK FAILED"


def _compile_one_unlimited(row: dict[str, str], mode: str, out: Path, registry: Path, src: list[str], base: dict[str, Path] | None, cache: Path):
    name = row["新编号"]
    folder = out / name
    paths, changed = prepare(name, registry, folder)
    binary = folder / "world-tests"
    start = time.monotonic()
    if mode in ("legacy", "gates"):
        argv = swift_flags(cache) + [str(paths[s]) for s in src] + ["-o", str(binary)]
        compile_s, compile_code = call(argv, folder, folder / "build.log")
    else:
        assert base is not None
        target = changed[0]
        variant_obj = folder / f"{Path(target).stem}.o"
        argv = frontend_flags(cache) + ["-c", "-parse-as-library", "-module-name", "main", "-primary-file", str(paths[target])] + [str(paths[s]) for s in src if s != target] + ["-o", str(variant_obj)]
        variant_s, compile_code = call(argv, folder, folder / "build.log")
        compile_s = variant_s
        if compile_code == 0:
            objects = [variant_obj if s == target else base[s] for s in src]
            link_s, compile_code = call(["swiftc", "-framework", "Accelerate", "-module-cache-path", str(cache)] + [str(p) for p in objects] + ["-o", str(binary)], folder, folder / "link.log")
            compile_s += link_s
    return paths, changed, binary, folder, start, compile_s, compile_code



def compile_one(*args, **kwargs):
    with BUILD_SLOTS:
        return _compile_one_unlimited(*args, **kwargs)


def run_compiled(row, mode, src, cache, compiled):
    paths, changed, binary, folder, start, compile_s, compile_code = compiled
    name = row["新编号"]
    gates = row["预定变红的门"].split()
    run_s = 0.0
    status = "CHECK FAILED"
    observed = ""
    fallback = ""
    if compile_code == 0:
        env = os.environ.copy()
        env["BALLOON_SPARSE_BACKEND"] = "accelerate"
        env["VECLIB_MAXIMUM_THREADS"] = "1"
        if mode == "legacy":
            run_s, _ = call([str(binary)], PROTOTYPE, folder / "run.log", env)
            status = classify_legacy(folder / "run.log", gates)
            observed = " ".join(re.findall(r"^FAIL (\S+) ", (folder / "run.log").read_text(errors="replace"), re.M))
        else:
            for gate in gates:
                env["WORLD_TESTS_ONLY"] = gate
                seconds, run_code = call([str(binary)], PROTOTYPE, folder / f"run-{gate}.log", env)
                run_s += seconds
                data = (folder / f"run-{gate}.log").read_text(errors="replace")
                # A killed gate calls exit(1) after printing RESULT. That is a valid red hit, not a bad binary.
                # Rebuild the whole module only when the fast link produced no single-gate RESULT line.
                if mode == "fast" and re.search(r"RESULT passed=\d+ failed=\d+ total=1$", data, re.M) is None:
                    # Cross-file optimization can make a reused object incompatible with a variant.
                    # Recompile this variant as one unit before judging its registered gate.
                    fallback = "gates"
                    fallback_s, fallback_code = compile_call(swift_flags(cache) + [str(paths[s]) for s in src] + ["-o", str(binary)],
                                                     folder, folder / "fallback-build.log")
                    compile_s += fallback_s
                    if fallback_code != 0:
                        observed = f"fallback-compile-error:{gate}"
                        break
                    seconds, run_code = call([str(binary)], PROTOTYPE, folder / f"run-{gate}-fallback.log", env)
                    run_s += seconds
                    data = (folder / f"run-{gate}-fallback.log").read_text(errors="replace")
                if not re.search(r"RESULT passed=\d+ failed=\d+ total=1$", data, re.M):
                    observed = f"invalid-selection:{gate}:exit={run_code}"
                    break
                if re.search(rf"^FAIL {re.escape(gate)} ", data, re.M):
                    observed = gate
                    status = "ok"
                    break
                observed = f"no-kill:{gate}"
    else:
        observed = "compile-error"
    return {"name": name, "mode": mode, "patch_target": changed[0], "named_gates": " ".join(gates), "observed": observed, "fallback": fallback, "compile_s": round(compile_s, 3), "run_s": round(run_s, 3), "total_s": round(time.monotonic() - start, 3), "status": status}


TIMING_FIELDS = ["name", "mode", "patch_target", "named_gates", "observed", "fallback", "compile_s", "run_s", "total_s", "status"]


def write_timings(path: Path, results: list[dict[str, object]]) -> None:
    if not results:
        return
    with path.open("w", newline="") as handle:
        writer = csv.DictWriter(handle, fieldnames=TIMING_FIELDS, delimiter="\t", lineterminator="\n", extrasaction="ignore")
        writer.writeheader()
        writer.writerows(sorted(results, key=lambda r: str(r["name"])))


def archive_logs(out: Path, evidence: Path, name: str) -> None:
    source_dir = out / name
    target_dir = evidence / name
    target_dir.mkdir(parents=True, exist_ok=True)
    for log in source_dir.glob("*.log"):
        shutil.copy2(log, target_dir / log.name)


def main() -> None:
    global PROTOTYPE, ROOT, BUILD_SLOTS
    run_start = time.monotonic()
    started_at = datetime.now(timezone.utc).isoformat()
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--mode", choices=["legacy", "gates", "fast"], required=True)
    parser.add_argument("--output", type=Path, required=True)
    parser.add_argument("--evidence", type=Path, help="Copy timings and raw text logs here; no binaries")
    parser.add_argument("--base-from", type=Path, help="Reuse base objects from an earlier fast run on this exact commit")
    parser.add_argument("--resume", action="store_true", help="Resume completed controls from --output after an interrupted run")
    parser.add_argument("--prototype", type=Path, default=PROTOTYPE, help="Prototype tree to test, useful for a hold-branch comparison")
    parser.add_argument("--registry", type=Path, help="Registry directory; defaults to the selected prototype's integration registry")
    parser.add_argument("--only", nargs="*", help="Control IDs; omit for all active controls")
    parser.add_argument("--include-retired", action="store_true", help="Include retired controls for the historical all-control comparison")
    parser.add_argument("--jobs", type=int, default=8, help="Test run workers (1..9)")
    parser.add_argument("--build-jobs", type=int, default=4, help="Concurrent variant/full fallback builds (1..8)")
    args = parser.parse_args()
    if not 1 <= args.jobs <= 9 or not 1 <= args.build_jobs <= 8:
        raise SystemExit("--jobs must be 1..9 and --build-jobs must be 1..8")
    BUILD_SLOTS = threading.BoundedSemaphore(args.build_jobs)
    PROTOTYPE = args.prototype.resolve()
    ROOT = PROTOTYPE.parents[3]
    out = args.output.resolve()
    out.mkdir(parents=True, exist_ok=True)
    registry = (args.registry or PROTOTYPE / "phase3-integration-bfd-2026-09-24/math").resolve()
    rows = registry_rows(registry)
    if args.only:
        wanted = set(args.only)
        rows = [r for r in rows if r["新编号"] in wanted]
        if set(r["新编号"] for r in rows) != wanted:
            raise SystemExit(f"unknown controls: {sorted(wanted - set(r['新编号'] for r in rows))}")
    elif not args.include_retired:
        rows = [r for r in rows if r.get("状态", "active") == "active"]
    missing_diff = [r["新编号"] for r in rows if not (registry / f"red-{r['新编号']}.diff").exists()]
    if missing_diff:
        print(f"missing diff, not selected: {' '.join(missing_diff)}", flush=True)
        rows = [r for r in rows if r["新编号"] not in set(missing_diff)]
    if not rows:
        raise SystemExit("no selected controls")
    src = sources()
    starting_commit = call_output(["git", "rev-parse", "HEAD"], cwd=ROOT, text=True).strip()
    source_sha256 = {s: hashlib.sha256((PROTOTYPE / s).read_bytes()).hexdigest() for s in src}
    registry_sha256 = hashlib.sha256((registry / "red-registry.tsv").read_bytes()).hexdigest()
    diff_sha256 = {r["新编号"]: hashlib.sha256((registry / f"red-{r['新编号']}.diff").read_bytes()).hexdigest() for r in rows}
    prior_meta = None
    previous: dict[str, dict[str, object]] = {}
    if (out / "metadata.json").exists():
        if not args.resume:
            raise SystemExit(f"{out} has a previous run; choose a fresh --output or use --resume")
        prior_meta = json.loads((out / "metadata.json").read_text())
        if prior_meta.get("commit") != starting_commit or prior_meta.get("source_sha256") != source_sha256 or prior_meta.get("registry_sha256") != registry_sha256 or prior_meta.get("diff_sha256") != diff_sha256 or prior_meta.get("mode") != args.mode or prior_meta.get("selected") != [r["新编号"] for r in rows]:
            raise SystemExit("resume input differs from the previous run")
        if (out / "progress.jsonl").exists():
            lines = (out / "progress.jsonl").read_text().splitlines()
            valid = []
            for index, line in enumerate(lines):
                try:
                    item = json.loads(line)
                except json.JSONDecodeError:
                    if index != len(lines) - 1:
                        raise
                    break
                valid.append(line)
                previous[str(item["name"])] = item
            if len(valid) != len(lines):
                (out / "progress.jsonl").write_text("\n".join(valid) + ("\n" if valid else ""))
        if len(previous) == len(rows) and all(item["status"] == "ok" for item in previous.values()) and (out / "timings.tsv").exists() and (out / "run-summary.json").exists():
            if args.evidence:
                completed_evidence = args.evidence.resolve()
                completed_evidence.mkdir(parents=True, exist_ok=True)
                for name in ("metadata.json", "timings.tsv", "timings-partial.tsv", "progress.jsonl", "base-build.log", "run-summary.json"):
                    if (out / name).exists():
                        shutil.copy2(out / name, completed_evidence / name)
                for name in previous:
                    archive_logs(out, completed_evidence, name)
            print(f"already complete: {len(rows)} controls at {starting_commit}")
            return
    elif args.resume:
        raise SystemExit(f"no previous run metadata at {out}")
    cache = out / "module-cache"
    cache.mkdir(exist_ok=True)
    base = None
    base_s = 0.0
    if args.mode == "fast":
        if args.base_from:
            prior = args.base_from.resolve()
            base_meta = json.loads((prior / "metadata.json").read_text())
            if base_meta["commit"] != starting_commit:
                raise SystemExit(f"base object commit mismatch: {base_meta['commit']} vs {starting_commit}")
            if "source_sha256" in base_meta and base_meta["source_sha256"] != source_sha256:
                raise SystemExit("base object source hashes differ")
            base = {s: prior / "base-objects" / f"{Path(s).stem}.o" for s in src}
            if any(not item.exists() for item in base.values()):
                raise SystemExit("base object directory is incomplete")
        elif prior_meta and all((out / "base-objects" / f"{Path(s).stem}.o").exists() for s in src):
            base = {s: out / "base-objects" / f"{Path(s).stem}.o" for s in src}
            base_s = float(prior_meta["base_build_s"])
        else:
            base, base_s = base_objects(out, src, cache)
    elif args.base_from:
        raise SystemExit("--base-from only applies to fast mode")
    meta = prior_meta or {"commit": starting_commit, "mode": args.mode, "selected": [r["新编号"] for r in rows], "missing_diff": missing_diff, "jobs": args.jobs, "base_build_s": round(base_s, 3), "base_from": str(args.base_from.resolve()) if args.base_from else None, "source_sha256": source_sha256, "registry_sha256": registry_sha256, "diff_sha256": diff_sha256}
    meta.update({"jobs": args.jobs, "run_jobs": args.jobs, "build_jobs": args.build_jobs, "process_slots": 9})
    (out / "metadata.json").write_text(json.dumps(meta, indent=2, ensure_ascii=False) + "\n")
    evidence = args.evidence.resolve() if args.evidence else None
    if evidence:
        evidence.mkdir(parents=True, exist_ok=True)
        shutil.copy2(out / "metadata.json", evidence / "metadata.json")
        if (out / "base-build.log").exists():
            shutil.copy2(out / "base-build.log", evidence / "base-build.log")
        for name, item in previous.items():
            if item["status"] == "ok":
                archive_logs(out, evidence, name)
    pending = [row for row in rows if previous.get(row["新编号"], {}).get("status") != "ok"]
    results = [item for item in previous.values() if item["status"] == "ok"]
    compile_fn = lambda row: compile_one(row, args.mode, out, registry, src, base, cache)
    run_fn = lambda row, compiled: run_compiled(row, args.mode, src, cache, compiled)
    for row, future in scheduled_controls(pending, compile_fn, run_fn, args.build_jobs, args.jobs):
        try:
            result = future.result()
        except Exception:
            name = row["新编号"]
            folder = out / name
            folder.mkdir(parents=True, exist_ok=True)
            (folder / "runner-error.log").write_text(traceback.format_exc())
            result = {"name": name, "mode": args.mode, "patch_target": "", "named_gates": row["预定变红的门"], "observed": "runner-error", "fallback": "", "compile_s": 0.0, "run_s": 0.0, "total_s": 0.0, "status": "CHECK FAILED"}
        results.append(result)
        print(f"{result['name']}: compile={result['compile_s']}s run={result['run_s']}s observed={result['observed']} | {result['status']}", flush=True)
        with (out / "progress.jsonl").open("a") as handle:
            handle.write(json.dumps(result, ensure_ascii=False) + "\n")
        write_timings(out / "timings-partial.tsv", results)
        if evidence:
            archive_logs(out, evidence, str(result["name"]))
            shutil.copy2(out / "progress.jsonl", evidence / "progress.jsonl")
            shutil.copy2(out / "timings-partial.tsv", evidence / "timings-partial.tsv")
    write_timings(out / "timings.tsv", results)
    if evidence:
        shutil.copy2(out / "timings.tsv", evidence / "timings.tsv")
    end_commit = call_output(["git", "rev-parse", "HEAD"], cwd=ROOT, text=True).strip()
    end_sources = {s: hashlib.sha256((PROTOTYPE / s).read_bytes()).hexdigest() for s in src}
    end_registry = hashlib.sha256((registry / "red-registry.tsv").read_bytes()).hexdigest()
    end_diffs = {r["新编号"]: hashlib.sha256((registry / f"red-{r['新编号']}.diff").read_bytes()).hexdigest() for r in rows}
    if (end_commit, end_sources, end_registry, end_diffs) != (starting_commit, source_sha256, registry_sha256, diff_sha256):
        (out / "input-drift.txt").write_text("Source commit, source bytes, registry, or selected diffs changed during the run.\n")
        if evidence:
            shutil.copy2(out / "input-drift.txt", evidence / "input-drift.txt")
        raise SystemExit("run input changed; results cannot be used for same-commit comparison")
    summary = {"commit": starting_commit, "selected_count": len(rows), "ok_count": sum(r["status"] == "ok" for r in results), "base_build_s": round(base_s, 3), "runner_wall_s": round(time.monotonic() - run_start, 3), "started_at_utc": started_at, "finished_at_utc": datetime.now(timezone.utc).isoformat(), "resumed": args.resume}
    (out / "run-summary.json").write_text(json.dumps(summary, indent=2, ensure_ascii=False) + "\n")
    if evidence:
        shutil.copy2(out / "run-summary.json", evidence / "run-summary.json")
    if any(r["status"] != "ok" for r in results):
        raise SystemExit(1)


if __name__ == "__main__":
    main()
