#!/usr/bin/env python3
"""Inventory red controls by patched-source identity and registered kill gates."""

from collections import Counter, defaultdict
import argparse
import csv
import hashlib
from pathlib import Path
import re
import shutil
import subprocess
import tempfile

from red_runner import PROTOTYPE, registry_rows


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--prototype", type=Path, default=PROTOTYPE)
    parser.add_argument("--output", type=Path, default=Path(__file__).parent.parent / "data/registry-inventory.tsv")
    args = parser.parse_args()
    prototype = args.prototype.resolve()
    registry = prototype / "phase3-integration-bfd-2026-09-24/math"
    output = args.output.resolve()
    entries = []
    with tempfile.TemporaryDirectory(prefix="balloon-red-inventory-") as temp:
        root = Path(temp)
        for row in registry_rows(registry):
            name = row["新编号"]
            diff = registry / f"red-{name}.diff"
            targets = re.findall(r"^\+\+\+ b/(.*)$", diff.read_text(), re.M)
            if len(targets) != 1:
                raise RuntimeError(f"{name}: target count {len(targets)}")
            target = targets[0]
            source = root / target
            source.parent.mkdir(parents=True, exist_ok=True)
            shutil.copy2(prototype / target, source)
            result = subprocess.run(["patch", "-s", "-p1", "-i", str(diff)], cwd=root, capture_output=True, text=True)
            if result.returncode:
                raise RuntimeError(f"{name}: patch failed: {result.stderr}")
            digest = hashlib.sha256(source.read_bytes()).hexdigest()
            source.unlink()
            entries.append({"name": name, "target": target, "gates": row["预定变红的门"], "gate_count": len(row["预定变红的门"].split()), "patched_sha256": digest, "description": row["故障"]})
    with output.open("w", newline="") as handle:
        writer = csv.DictWriter(handle, fieldnames=list(entries[0]), delimiter="\t", lineterminator="\n")
        writer.writeheader()
        writer.writerows(entries)
    by_patch = defaultdict(list)
    by_both = defaultdict(list)
    for row in entries:
        by_patch[(row["target"], row["patched_sha256"])].append(row["name"])
        by_both[(row["target"], row["patched_sha256"], row["gates"])].append(row["name"])
    print(f"controls={len(entries)}; target_counts={dict(Counter(row['target'] for row in entries))}")
    print(f"gate_count_distribution={dict(sorted(Counter(row['gate_count'] for row in entries).items()))}")
    print(f"identical_mutant_groups={[x for x in by_patch.values() if len(x)>1]}")
    print(f"identical_mutant_and_gate_groups={[x for x in by_both.values() if len(x)>1]}")
    print(f"water_text_matches={[row['name'] for row in entries if re.search(r'水内容物|液体|liquid|water', row['description'], re.I)]}")
    print(f"retired_controls={[row['新编号'] for row in registry_rows(registry) if row['状态'] == 'retired']}")
    print(f"inventory={output}")


if __name__ == "__main__":
    main()
