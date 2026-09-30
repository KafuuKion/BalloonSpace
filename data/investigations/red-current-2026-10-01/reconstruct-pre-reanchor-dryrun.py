#!/usr/bin/env python3
"""Reconstruct the original old-diff dry-run against the unchanged production-source freeze."""
import csv
import hashlib
import json
from pathlib import Path
import re
import shutil
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[3]
FREEZE = ROOT / "data/investigations/red-current-2026-10-01/behavior-prototype"
OLD_REGISTRY = ROOT / "data/investigations/rehaul-2026-09/behavior-prototype/phase3-integration-bfd-2026-09-24/math"
OUT = ROOT / "data/investigations/red-current-2026-10-01"
MIRRORS = ["Kernel.swift", "PortableSparseCholesky.swift", "P3ContactMath.swift", "P3GasMediumMath.swift", "WorldGas.swift", "World.swift", "BoundedIslandExecutor.swift", "P3RetreatController.swift"]

manifest = json.loads((OUT / "freeze-manifest.json").read_text())
for name in MIRRORS:
    expected = manifest["production_mirrors"][name]["sha256"]
    actual = hashlib.sha256((FREEZE / name).read_bytes()).hexdigest()
    if actual != expected:
        raise SystemExit(f"freeze source differs from manifest: {name}")

with (OLD_REGISTRY / "red-registry.tsv").open(newline="") as handle:
    rows = list(csv.DictReader(handle, delimiter="\t"))
active = [row for row in rows if "【退役Q77】" not in row.get("diff重生", "") and row.get("状态", "active") != "retired"]
missing = [row["新编号"] for row in active if not (OLD_REGISTRY / f"red-{row['新编号']}.diff").is_file()]
active = [row for row in active if row["新编号"] not in set(missing)]
results, failures = [], []
for row in active:
    name = row["新编号"]
    patch = OLD_REGISTRY / f"red-{name}.diff"
    diff_text = patch.read_text(errors="replace")
    targets = re.findall(r"^\+\+\+ b/(.*)$", diff_text, re.M)
    if len(targets) != 1:
        code, output, target = 3, f"expected one target, found {targets}", ""
    else:
        target = targets[0]
        source = FREEZE / target
        if not source.is_file():
            code, output = 4, f"frozen target missing: {target}"
        else:
            with tempfile.TemporaryDirectory(prefix=f"old-red-dry-{name}-", dir=OUT) as temp:
                target_copy = Path(temp) / target
                target_copy.parent.mkdir(parents=True, exist_ok=True)
                shutil.copyfile(source, target_copy)
                run = subprocess.run(["patch", "--dry-run", "-p1", "-i", str(patch)], cwd=temp, text=True, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, check=False)
                code, output = run.returncode, run.stdout.strip()
    result = {"control": name, "exit_code": code, "status": "patchable" if code == 0 else "landing_mismatch", "target": target, "expected_semantics": row.get("故障", ""), "expected_gate": row.get("预定变红的门", ""), "old_diff_sha256": hashlib.sha256(patch.read_bytes()).hexdigest(), "output": output}
    results.append(result)
    if code:
        failures.append(result | {"diff": diff_text})

tsv = OUT / "red-patch-preflight-before-reanchor-reconstructed-20261001.tsv"
with tsv.open("w", newline="") as handle:
    fields = ["control", "exit_code", "status", "target", "expected_semantics", "expected_gate", "old_diff_sha256", "output"]
    writer = csv.DictWriter(handle, fieldnames=fields, delimiter="\t", lineterminator="\n")
    writer.writeheader()
    writer.writerows(results)
summary = {
    "reconstructed_after_original_first_result_was_overwritten": True,
    "source_freeze": str(FREEZE.relative_to(ROOT)),
    "source_hashes_checked_against_freeze_manifest": True,
    "registry": str(OLD_REGISTRY.relative_to(ROOT)),
    "active_rows": len(results) + len(missing),
    "diffs_checked": len(results),
    "patchable": sum(item["exit_code"] == 0 for item in results),
    "landing_mismatch": len(failures),
    "missing_diff_controls": missing,
    "compiled": False,
    "tests_run": False,
    "controls_executed": False,
    "source_mutated": False,
    "registry_mutated": False,
    "qualification": "Reconstructed patch-only result using the pre-reanchor canonical diffs against the frozen current production source; it is a new rerun, not the overwritten original TSV.",
}
(OUT / "red-patch-preflight-before-reanchor-reconstructed-20261001.json").write_text(json.dumps(summary, indent=2, ensure_ascii=False) + "\n")
if failures:
    lines = ["# 重算的重锚前旧diff落点失败", "", "这是使用canonical旧diff对current production freeze重新执行的patch-only dry-run，不是首次结果原文件。", ""]
    for item in failures:
        lines += [f"## {item['control']}，{item['target']}", "", f"登记语义：{item['expected_semantics']}；预定门：{item['expected_gate']}；patch输出：{item['output']}", "", "完整旧补丁：", "```diff", item["diff"].rstrip(), "```", ""]
    (OUT / "red-patch-preflight-before-reanchor-reconstructed-20261001-failures.md").write_text("\n".join(lines))
print(json.dumps({key: value for key, value in summary.items() if key not in {"qualification"}}, ensure_ascii=False))
