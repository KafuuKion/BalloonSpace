#!/usr/bin/env python3
"""User-operated, exact dated batch cleanup. Default is read-only verification."""
import argparse
import hashlib
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
import time

ROOT = Path(__file__).resolve().parents[2]
REPORT = ROOT / "data/investigations/storage-consolidation-20261014"
sys.path.insert(0, str(REPORT / "root"))
from migrate import manifest, digest

CONFIG = REPORT / "root/user-cleanup-batch-20261014.json"
PIN = REPORT / "root/user-cleanup-batch-20261014.sha256"

def comparable(rows):
    keys = ("path", "type", "mode", "uid", "gid", "dev", "inode", "target", "bytes", "sha256")
    return [{k: row[k] for k in keys if k in row} for row in rows]

def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--execute", action="store_true", help="Permanently delete ONLY the exact verified dated targets after all checks pass.")
    args = parser.parse_args()
    assert digest(CONFIG) == PIN.read_text().split()[0], "Batch manifest changed; stop."
    config = json.loads(CONFIG.read_text())
    assert config["schema"] == 1 and config["project_root"] == str(ROOT)
    assert config["valuable_worktree_originals_included"] is False
    for proof in config["retained_files"]:
        path = ROOT / proof["path"]
        assert path.is_relative_to(ROOT) and ".." not in path.parts
        assert path.is_file() and not path.is_symlink() and digest(path) == proof["sha256"], f"Recovery changed: {path}"
    selected = []
    for item in config["targets"]:
        path = ROOT / item["path"]
        assert path.parts[len(ROOT.parts)] == "__deprecated" and ".." not in path.parts
        assert path != ROOT / "__deprecated" and path.is_dir() and not path.is_symlink()
        for parent in path.parents:
            if parent == ROOT:
                break
            assert not parent.is_symlink(), "Symlink ancestor; stop."
        current = manifest(path)
        assert comparable(current) == comparable(item["manifest"]), f"Target changed: {path}"
        for row in current:
            if row["type"] == "dir":
                directory = path if row["path"] == "." else path / row["path"]
                assert os.access(directory, os.W_OK | os.X_OK), f"No deletion permission: {directory}"
        handles = subprocess.run(["/usr/sbin/lsof", "-t", "+D", str(path)], capture_output=True, text=True)
        assert handles.returncode == 1 and not handles.stdout and not handles.stderr, f"Open handles or lsof error: {path}"
        selected.append((path, item, current))
    total = sum(row.get("bytes", 0) for _, _, rows in selected for row in rows)
    print(f"Verified {len(selected)} exact subtrees; {total:,} logical bytes ({total / 1024**3:.3f} GiB).")
    if not args.execute:
        print("Read-only check passed. Add --execute only when you choose to permanently delete this exact batch.")
        return
    fs = os.statvfs(ROOT)
    journal = {"schema": 1, "started": time.time(), "operator": "explicit --execute invocation after action-specific approval", "uid": os.getuid(), "manifest_sha256": digest(CONFIG), "volume_free_before": fs.f_bavail * fs.f_frsize, "deleted": []}
    journal_path = REPORT / "root/user-cleanup-execution-20261014.json"
    assert not journal_path.exists(), "Prior execution receipt exists; do not duplicate this operation."
    journal_path.write_text(json.dumps(journal, indent=2) + "\n")
    for path, item, prior in selected:
        assert comparable(manifest(path)) == comparable(prior), f"Target changed after verification: {path}"
        journal["next_target"] = item["path"]
        journal_path.write_text(json.dumps(journal, indent=2) + "\n")
        shutil.rmtree(path)
        journal["deleted"].append({"path": item["path"], "logical_bytes": sum(x.get("bytes", 0) for x in prior), "completed": time.time()})
        journal_path.write_text(json.dumps(journal, indent=2) + "\n")
    fs = os.statvfs(ROOT)
    journal.update(completed=time.time(), volume_free_after=fs.f_bavail * fs.f_frsize, deleted_logical_bytes=total, physical_reclamation_note="Volume change includes other parallel tasks and APFS effects; deleted logical bytes are not a physical-free-space attribution.")
    journal.pop("next_target", None)
    journal_path.write_text(json.dumps(journal, indent=2) + "\n")
    print(f"Deleted only the {len(selected)} verified subtrees. Receipt: {journal_path}")

if __name__ == "__main__":
    main()
