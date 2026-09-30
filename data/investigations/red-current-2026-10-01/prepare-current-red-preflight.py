#!/usr/bin/env python3
"""Freeze current production World2 sources and perform patch-only red preflight; never compiles or runs tests."""
from __future__ import annotations

import csv
import hashlib
import json
from pathlib import Path
import re
import shutil
import subprocess
import sys
import tempfile

ROOT = Path(__file__).resolve().parents[3]
HIST = ROOT / "data/investigations/rehaul-2026-09/behavior-prototype"
FREEZE = ROOT / "data/investigations/red-current-2026-10-01/behavior-prototype"
REGISTRY_NAME = "phase3-integration-bfd-2026-09-24"
REGISTRY = HIST / REGISTRY_NAME / "math"
OUT = ROOT / "data/investigations/red-current-2026-10-01"
MIRRORS = [
    "Kernel.swift", "PortableSparseCholesky.swift", "P3ContactMath.swift",
    "P3GasMediumMath.swift", "WorldGas.swift", "World.swift",
    "BoundedIslandExecutor.swift", "P3RetreatController.swift",
]
EXTRA_SOURCES = [
    "WorldTests.swift", "probe/AssetAdapter.swift", "probe/Metrics.swift",
    "candidate-local-inflation/CandidateLocalInflationAdapter.swift",
    "candidate-shared-inflation-reference/SharedInflationAdapter.swift",
]


def sha(path: Path) -> str:
    return hashlib.sha256(path.read_bytes()).hexdigest()


def copy_file(source: Path, destination: Path) -> None:
    destination.parent.mkdir(parents=True, exist_ok=True)
    shutil.copy2(source, destination)


def freeze_sources() -> dict:
    if FREEZE.exists():
        raise SystemExit(f"Refusing to replace existing freeze: {FREEZE}")
    FREEZE.mkdir(parents=True)
    copied = {}
    for relative in MIRRORS:
        source = ROOT / "Sources/BalloonWorld2" / relative
        destination = FREEZE / relative
        copy_file(source, destination)
        copied[relative] = {"from": str(source.relative_to(ROOT)), "sha256": sha(destination), "frozen": True}
    for relative in EXTRA_SOURCES:
        source = HIST / relative
        destination = FREEZE / relative
        copy_file(source, destination)
        copied[relative] = {"from": str(source.relative_to(ROOT)), "sha256": sha(destination), "frozen": True}

    registry_target = FREEZE / REGISTRY_NAME / "math"
    registry_target.mkdir(parents=True)
    for item in sorted(REGISTRY.iterdir(), key=lambda p: p.name):
        if item.is_file() and (item.name == "red-registry.tsv" or (item.name.startswith("red-") and item.suffix == ".diff")):
            copy_file(item, registry_target / item.name)
    registry_files = sorted(p for p in registry_target.iterdir() if p.is_file())

    # WorldTests.swift resolves fixture paths from its own #filePath. The red runner
    # relocates it under a mirrored tree and symlinks each immediate prototype entry.
    # Keep those non-source historical fixtures read-only and explicit in the manifest.
    linked = []
    frozen_top = {Path(p).parts[0] for p in [*MIRRORS, *EXTRA_SOURCES, REGISTRY_NAME]}
    for item in sorted(HIST.iterdir(), key=lambda p: p.name):
        if item.name in frozen_top or item.name == "phase3-integration-bfd-2026-09-24":
            continue
        link = FREEZE / item.name
        link.symlink_to(item, target_is_directory=item.is_dir())
        linked.append({"path": str(link.relative_to(ROOT)), "target": str(item.relative_to(ROOT)), "frozen": False, "reference_only": True})

    # The exact suite inputs are the 8 production snapshot sources plus the 5
    # historical harness sources recorded by the previous 13-source red runner.
    manifest = {
        "purpose": "production-source frozen copy for patch-only red preflight; no compile or test execution",
        "created_from_head": subprocess.check_output(["git", "rev-parse", "HEAD"], cwd=ROOT, text=True).strip(),
        "production_mirrors": copied,
        "historical_harness_sources": EXTRA_SOURCES,
        "registry_source": str(REGISTRY.relative_to(ROOT)),
        "registry_frozen_copy": str(registry_target.relative_to(ROOT)),
        "registry_sha256": sha(registry_target / "red-registry.tsv"),
        "registry_file_count": len(registry_files),
        "fixture_resolution": {
            "WorldTests.swift_uses": "#filePath parent for prototype fixtures; four parents above relocated test for ROOT/Resources",
            "runner_behavior": "red_runner.prepare relocates WorldTests.swift under each variant's data/investigations/rehaul-2026-09/behavior-prototype and links ROOT/Resources to repository Resources",
            "non_frozen_historical_fixture_links": linked,
        },
    }
    (OUT / "freeze-manifest.json").write_text(json.dumps(manifest, indent=2, ensure_ascii=False) + "\n")
    return manifest


def patch_rows() -> tuple[list[dict], list[str]]:
    with (FREEZE / REGISTRY_NAME / "math/red-registry.tsv").open(newline="") as handle:
        rows = list(csv.DictReader(handle, delimiter="\t"))
    active = [r for r in rows if "【退役Q77】" not in r.get("diff重生", "") and r.get("状态", "active") != "retired"]
    missing = [r["新编号"] for r in active if not (FREEZE / REGISTRY_NAME / "math" / f"red-{r['新编号']}.diff").is_file()]
    return [r for r in active if r["新编号"] not in set(missing)], missing


def parse_hunks(diff_text: str) -> str:
    return " | ".join(re.findall(r"^@@[^\n]*@@(?:[^\n]*)?$", diff_text, re.M))


def preflight(manifest: dict) -> None:
    active, missing = patch_rows()
    patch_dir = FREEZE / REGISTRY_NAME / "math"
    results = []
    failures = []
    for row in active:
        red = row["新编号"]
        diff = patch_dir / f"red-{red}.diff"
        with tempfile.TemporaryDirectory(prefix=f"red-dry-{red}-", dir=OUT) as scratch_name:
            scratch = Path(scratch_name)
            diff_text = diff.read_text(errors="replace")
            target_match = re.findall(r"^\+\+\+ b/(.*)$", diff_text, re.M)
            if len(target_match) != 1:
                code, output = 3, f"expected one patch target; found {target_match}"
                target = ""
            else:
                target = target_match[0]
                source = FREEZE / target
                if not source.is_file():
                    code, output = 4, f"frozen target missing: {target}"
                else:
                    copy_file(source, scratch / target)
                    completed = subprocess.run(["patch", "--dry-run", "-p1", "-i", str(diff)], cwd=scratch, text=True, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, check=False)
                    code, output = completed.returncode, completed.stdout.strip()
        result = {
            "control": red,
            "exit_code": code,
            "status": "patchable" if code == 0 else "landing_mismatch",
            "target": target,
            "registry_name": row.get("名称", ""),
            "expected_gate": row.get("预定变红的门", ""),
            "expected_semantics": row.get("故障", ""),
            "diff_path": str(diff.relative_to(ROOT)),
            "hunks": parse_hunks(diff_text),
            "output": output,
        }
        results.append(result)
        if code:
            failures.append({"result": result, "diff_text": diff_text})

    for relative in MIRRORS:
        production = ROOT / "Sources/BalloonWorld2" / relative
        frozen = FREEZE / relative
        if sha(production) != sha(frozen):
            raise SystemExit(f"frozen source drift during preflight: {relative}")
    with (OUT / "red-patch-preflight.tsv").open("w", newline="") as handle:
        fields = ["control", "exit_code", "status", "target", "registry_name", "expected_gate", "expected_semantics", "diff_path", "hunks", "output"]
        writer = csv.DictWriter(handle, fieldnames=fields, delimiter="\t", lineterminator="\n")
        writer.writeheader()
        writer.writerows(results)
    summary = {
        "production_mirror_count": len(MIRRORS),
        "production_mirrors_sha_verified": True,
        "active_registry_rows": len(active) + len(missing),
        "diffs_present_and_checked": len(results),
        "missing_diff_controls": missing,
        "registry_sha256": sha(FREEZE / REGISTRY_NAME / "math/red-registry.tsv"),
        "diff_sha256": {r["新编号"]: sha(patch_dir / f"red-{r['新编号']}.diff") for r in active},
        "patchable": sum(r["exit_code"] == 0 for r in results),
        "landing_mismatch": len(failures),
        "compiled": False,
        "tests_run": False,
        "controls_executed": False,
        "source_mutated": False,
        "registry_mutated": False,
    }
    (OUT / "red-patch-preflight-summary.json").write_text(json.dumps(summary, indent=2, ensure_ascii=False) + "\n")
    if failures:
        lines = ["# Patch预检落点不匹配", "", "以下是完整旧补丁与当前生产源码落点摘要。预检只用临时目标文件执行`patch --dry-run`，没有应用补丁。", ""]
        for item in failures:
            result = item["result"]
            lines += [f"## {result['control']}，{result['target']}", "", f"登记的变异语义：{result['expected_semantics']}；预定门：{result['expected_gate']}。当前patch落点：{result['hunks']}。patch输出：{result['output']}", "", "旧补丁全文：", "```diff", item["diff_text"].rstrip(), "```", ""]
        (OUT / "red-patch-preflight-failures.md").write_text("\n".join(lines))
    print(json.dumps(summary, ensure_ascii=False))


def main() -> None:
    if len(sys.argv) == 1 or sys.argv[1] == "--freeze-and-preflight":
        manifest = freeze_sources()
        preflight(manifest)
    elif sys.argv[1] == "--preflight-existing":
        manifest = json.loads((OUT / "freeze-manifest.json").read_text())
        preflight(manifest)
    else:
        raise SystemExit("usage: prepare-current-red-preflight.py [--freeze-and-preflight|--preflight-existing]")


if __name__ == "__main__":
    main()
