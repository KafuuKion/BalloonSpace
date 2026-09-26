#!/usr/bin/env python3
"""Timed World red controls. All logs and build products stay under --output."""

from __future__ import annotations

import argparse
import concurrent.futures
import csv
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import time


HERE = Path(__file__).resolve().parent
PROTOTYPE = HERE.parent.parent
ROOT = PROTOTYPE.parents[3]
DEFAULT_REGISTRY = PROTOTYPE / "phase3-integration-bfd-2026-09-24/math"
CORE = ["Kernel.swift", "PortableSparseCholesky.swift", "P3ContactMath.swift", "P3GasMediumMath.swift"]
EXTRA = ["WorldGas.swift", "World.swift", "WorldTests.swift", "probe/AssetAdapter.swift", "probe/Metrics.swift", "candidate-local-inflation/CandidateLocalInflationAdapter.swift", "candidate-shared-inflation-reference/SharedInflationAdapter.swift"]


def sources() -> list[str]:
    return CORE + (["P3RetreatController.swift"] if (PROTOTYPE / "P3RetreatController.swift").exists() else []) + EXTRA


def registry_rows(registry: Path) -> list[dict[str, str]]:
    with (registry / "red-registry.tsv").open() as handle:
        return list(csv.DictReader(handle, delimiter="\t"))


def call(argv: list[str], cwd: Path, log: Path, env: dict[str, str] | None = None) -> tuple[float, int]:
    start = time.monotonic()
    with log.open("wb") as handle:
        result = subprocess.run(argv, cwd=cwd, env=env, stdout=handle, stderr=subprocess.STDOUT, check=False)
    return time.monotonic() - start, result.returncode


def prepare(name: str, registry: Path, dest: Path) -> tuple[dict[str, Path], list[str]]:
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
    return ["swiftc", "-swift-version", "6", "-O", "-warnings-as-errors", "-framework", "Accelerate", "-module-cache-path", str(cache)]


def frontend_flags(cache: Path) -> list[str]:
    frontend = subprocess.check_output(["xcrun", "--find", "swift-frontend"], text=True).strip()
    sdk = subprocess.check_output(["xcrun", "--show-sdk-path"], text=True).strip()
    return [frontend, "-swift-version", "6", "-O", "-warnings-as-errors", "-sdk", sdk, "-module-cache-path", str(cache)]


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


def run_one(row: dict[str, str], mode: str, out: Path, registry: Path, src: list[str], base: dict[str, Path] | None, cache: Path) -> dict[str, object]:
    name = row["新编号"]
    gates = row["预定变红的门"].split()
    folder = out / name
    paths, changed = prepare(name, registry, folder)
    binary = folder / "world-tests"
    start = time.monotonic()
    if mode == "legacy":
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
    run_s = 0.0
    status = "CHECK FAILED"
    observed = ""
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
                seconds, _ = call([str(binary)], PROTOTYPE, folder / f"run-{gate}.log", env)
                run_s += seconds
                data = (folder / f"run-{gate}.log").read_text(errors="replace")
                if not re.search(r"RESULT passed=\d+ failed=\d+ total=1$", data, re.M):
                    observed = f"invalid-selection:{gate}"
                    break
                if re.search(rf"^FAIL {re.escape(gate)} ", data, re.M):
                    observed = gate
                    status = "ok"
                    break
                observed = f"no-kill:{gate}"
    else:
        observed = "compile-error"
    return {"name": name, "mode": mode, "patch_target": changed[0], "named_gates": " ".join(gates), "observed": observed, "compile_s": round(compile_s, 3), "run_s": round(run_s, 3), "total_s": round(time.monotonic() - start, 3), "status": status}


def main() -> None:
    global PROTOTYPE, ROOT
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--mode", choices=["legacy", "fast"], required=True)
    parser.add_argument("--output", type=Path, required=True)
    parser.add_argument("--evidence", type=Path, help="Copy timings and raw text logs here; no binaries")
    parser.add_argument("--prototype", type=Path, default=PROTOTYPE, help="Prototype tree to test, useful for a hold-branch comparison")
    parser.add_argument("--registry", type=Path, help="Registry directory; defaults to the selected prototype's integration registry")
    parser.add_argument("--only", nargs="*", help="Control IDs; omit for all active controls")
    parser.add_argument("--jobs", type=int, default=4)
    args = parser.parse_args()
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
    else:
        rows = [r for r in rows if r.get("状态", "active") == "active"]
    if not rows:
        raise SystemExit("no selected controls")
    src = sources()
    cache = out / "module-cache"
    cache.mkdir(exist_ok=True)
    base = None
    base_s = 0.0
    if args.mode == "fast":
        base, base_s = base_objects(out, src, cache)
    meta = {"commit": subprocess.check_output(["git", "rev-parse", "HEAD"], cwd=ROOT, text=True).strip(), "mode": args.mode, "selected": [r["新编号"] for r in rows], "jobs": args.jobs, "base_build_s": round(base_s, 3)}
    (out / "metadata.json").write_text(json.dumps(meta, indent=2, ensure_ascii=False) + "\n")
    with concurrent.futures.ThreadPoolExecutor(max_workers=args.jobs) as pool:
        futures = [pool.submit(run_one, row, args.mode, out, registry, src, base, cache) for row in rows]
        results = []
        for future in concurrent.futures.as_completed(futures):
            result = future.result()
            results.append(result)
            print(f"{result['name']}: compile={result['compile_s']}s run={result['run_s']}s observed={result['observed']} | {result['status']}", flush=True)
    results.sort(key=lambda r: r["name"])
    with (out / "timings.tsv").open("w", newline="") as handle:
        writer = csv.DictWriter(handle, fieldnames=list(results[0]), delimiter="\t")
        writer.writeheader()
        writer.writerows(results)
    if args.evidence:
        evidence = args.evidence.resolve()
        evidence.mkdir(parents=True, exist_ok=True)
        for name in ("metadata.json", "timings.tsv", "base-build.log"):
            if (out / name).exists():
                shutil.copy2(out / name, evidence / name)
        for result in results:
            source_dir = out / str(result["name"])
            target_dir = evidence / str(result["name"])
            target_dir.mkdir(exist_ok=True)
            for log in source_dir.glob("*.log"):
                shutil.copy2(log, target_dir / log.name)
    if any(r["status"] != "ok" for r in results):
        raise SystemExit(1)


if __name__ == "__main__":
    main()
