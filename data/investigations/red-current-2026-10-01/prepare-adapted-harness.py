"""Preserve the original freeze; adapt only two obsolete harness assumptions in a fresh sibling tree."""
import csv
import difflib
import hashlib
import json
from pathlib import Path
import re
import shutil
import subprocess

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[2]
ORIGINAL = HERE / "behavior-prototype"
ADAPTED = HERE / "behavior-prototype-adapted"
REGISTRY = "phase3-integration-bfd-2026-09-24/math"
PATCHES = [HERE / "w50-data-harness-reanchor-proposal.diff", HERE / "gs6-registration-harness-fix-v3.diff"]
MIRRORS = ["Kernel.swift", "PortableSparseCholesky.swift", "P3ContactMath.swift", "P3GasMediumMath.swift", "WorldGas.swift", "World.swift", "BoundedIslandExecutor.swift", "P3RetreatController.swift"]


def sha(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def main():
    if ADAPTED.exists():
        raise SystemExit("Fresh adapted tree required; original evidence must never be overwritten")
    meta = json.loads((HERE / "pilot-compat/metadata.json").read_text())
    original_hashes = {name: sha(ORIGINAL / name) for name in meta["source_sha256"]}
    if original_hashes != meta["source_sha256"]:
        raise SystemExit("Original source freeze differs from completed pilot")
    if any(sha(ROOT / "Sources/BalloonWorld2" / name) != original_hashes[name] for name in MIRRORS):
        raise SystemExit("Production differs from the frozen eight mathematical sources")
    shutil.copytree(ORIGINAL, ADAPTED, symlinks=True)
    applied = []
    for patch in PATCHES:
        if re.search(r"^@@ -\d", patch.read_text(), re.M) is None:
            raise SystemExit(f"Not a unified patch: {patch}")
        command = ["patch", "--batch", "--forward", str(ADAPTED / "WorldTests.swift"), str(patch)]
        result = subprocess.run(command, capture_output=True, text=True)
        applied.append({"patch": str(patch), "sha256": sha(patch), "command": command, "exit_code": result.returncode, "stdout": result.stdout, "stderr": result.stderr})
        if result.returncode:
            (HERE / "harness-adaptation-error.json").write_text(json.dumps(applied, indent=2) + "\n")
            raise SystemExit(result.returncode)
    new_hashes = {name: sha(ADAPTED / name) for name in original_hashes}
    changed = [name for name in original_hashes if original_hashes[name] != new_hashes[name]]
    if changed != ["WorldTests.swift"]:
        raise SystemExit(f"Unexpected adapted source changes: {changed}")
    delta = difflib.unified_diff((ORIGINAL / "WorldTests.swift").read_text().splitlines(True), (ADAPTED / "WorldTests.swift").read_text().splitlines(True), fromfile="a/WorldTests.swift", tofile="b/WorldTests.swift")
    (HERE / "harness-adaptation-applied.diff").write_text("".join(delta))
    registry = ADAPTED / REGISTRY
    rows = list(csv.DictReader((registry / "red-registry.tsv").open(), delimiter="\t"))
    active = [row for row in rows if "【退役Q77】" not in row["diff重生"] and row.get("状态", "active") != "retired"]
    missing = [row["新编号"] for row in active if not (registry / f"red-{row['新编号']}.diff").is_file()]
    scratch = ROOT / "build/harness-adaptation-patch-preflight"
    scratch.mkdir(exist_ok=False)
    preflight = []
    for row in active:
        name = row["新编号"]
        patch = registry / f"red-{name}.diff"
        if name in missing:
            continue
        target = re.findall(r"^\+\+\+ b/(.*)$", patch.read_text(), re.M)
        if len(target) != 1:
            raise SystemExit(f"Expected one patch target: {name}")
        folder = scratch / name
        file = folder / target[0]
        file.parent.mkdir(parents=True)
        shutil.copy2(ADAPTED / target[0], file)
        result = subprocess.run(["patch", "--batch", "--forward", "--dry-run", "-p1", "-i", str(patch)], cwd=folder, capture_output=True, text=True)
        preflight.append({"control": name, "target": target[0], "exit_code": result.returncode, "stdout": result.stdout, "stderr": result.stderr})
    unchanged_original = original_hashes == {name: sha(ORIGINAL / name) for name in original_hashes}
    manifest = {"commit": subprocess.check_output(["git", "rev-parse", "HEAD"], cwd=ROOT, text=True).strip(), "original": str(ORIGINAL), "adapted": str(ADAPTED), "original_source_sha256": original_hashes, "source_sha256": new_hashes, "changed_source_names": changed, "original_freeze_unchanged": unchanged_original, "production_mirrors_unchanged": all(sha(ROOT / "Sources/BalloonWorld2" / name) == new_hashes[name] for name in MIRRORS), "patches": applied, "registry_sha256": sha(registry / "red-registry.tsv"), "missing_diff": missing, "preflight_controls": len(preflight), "preflight_ok": sum(row["exit_code"] == 0 for row in preflight), "compiled": False, "tests_run": False, "reason": "Six changed historical numeric anchors plus obsolete donut refusal; retain all bitwise assertions, unchanged anchors, and generic six-chamber rejection"}
    (HERE / "harness-adaptation-manifest.json").write_text(json.dumps(manifest, indent=2) + "\n")
    (HERE / "harness-adaptation-preflight.json").write_text(json.dumps(preflight, indent=2) + "\n")
    print(json.dumps({key: manifest[key] for key in ["changed_source_names", "original_freeze_unchanged", "production_mirrors_unchanged", "preflight_controls", "preflight_ok", "missing_diff"]}))
    if not unchanged_original or manifest["preflight_ok"] != len(preflight):
        raise SystemExit(1)


if __name__ == "__main__":
    main()
