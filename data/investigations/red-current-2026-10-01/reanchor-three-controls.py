#!/usr/bin/env python3
"""Preserve three historical mutation semantics against the frozen production source only."""
from pathlib import Path
import difflib
import hashlib
import json
import subprocess
import tempfile


base = Path(__file__).resolve().parent
frozen = base / "behavior-prototype"
registry = frozen / "phase3-integration-bfd-2026-09-24/math"
old = base / "pre-reanchor"
old.mkdir(exist_ok=False)
records = []
for name, target in (("R27", "World.swift"), ("R78", "World.swift"), ("R83", "Kernel.swift")):
    source = (frozen / target).read_text()
    mutated = source
    if name == "R27":
        before = "margin: { displacements[$0].length + shift }"
        assert mutated.count(before) == 1
        mutated = mutated.replace(before, "margin: { _ in 0.0 * shift }")
        meaning = "Remove the window CCD displacement margin, retaining the new particleRange argument."
    elif name == "R78":
        line = next(line for line in source.splitlines(True) if "let trialEnergy = trialAssembly?.system.energy" in line)
        assert source.count(line) == 1
        mutated = mutated.replace(line, line + "                    if acceptedAssembly == nil { acceptedAssembly = trialAssembly }\n")
        line = next(line for line in source.splitlines(True) if "acceptedAssembly = trialAssembly ?? assemble" in line)
        assert source.count(line) == 1
        mutated = mutated.replace(line, "")
        meaning = "Carry the first assembled line-search trial instead of the accepted trial, retaining current frozen damping arguments."
    else:
        before = "            result.append(GlobalEnergyJacobianEntry(dof: b0, value: g.i0.x))\n            result.append(GlobalEnergyJacobianEntry(dof: b0 + 1, value: g.i0.y))\n"
        assert mutated.count(before) == 1
        mutated = mutated.replace(before, "            result.append(GlobalEnergyJacobianEntry(dof: b0 + 1, value: g.i0.y))\n            result.append(GlobalEnergyJacobianEntry(dof: b0, value: g.i0.x))\n")
        meaning = "Swap the append order of the first vertex x/y Jacobian entries exactly as the old patch; do not invent a new value or DOF swap."
    patch = registry / f"red-{name}.diff"
    prior = patch.read_bytes()
    (old / patch.name).write_bytes(prior)
    new = "".join(difflib.unified_diff(source.splitlines(True), mutated.splitlines(True), fromfile=f"a/{target}", tofile=f"b/{target}"))
    patch.write_text(new)
    with tempfile.TemporaryDirectory(prefix="balloon-reanchor-dry-") as tmp:
        (Path(tmp) / target).write_text(source)
        p = subprocess.run(["patch", "--dry-run", "-s", "-p1", "-i", str(patch)], cwd=tmp, capture_output=True, text=True)
    assert p.returncode == 0, p.stdout + p.stderr
    sha = lambda data: hashlib.sha256(data).hexdigest()
    records.append({"control": name, "target": target, "meaning": meaning,
                    "source_sha256": sha(source.encode()), "old_patch_sha256": sha(prior),
                    "new_patch_sha256": sha(new.encode()), "mutated_source_sha256": sha(mutated.encode()),
                    "dry_run_returncode": p.returncode, "dry_run_output": p.stdout + p.stderr})
(base / "reanchor-three-controls.json").write_text(json.dumps(records, ensure_ascii=False, indent=2) + "\n")
print(json.dumps({"reanchored": [r["control"] for r in records], "canonical_sources_and_registry_changed": False}))
