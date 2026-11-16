#!/usr/bin/env python3
"""Settle reviewed links, Finder metadata and empty subtrees with no-clobber moves."""
import json
import lzma
import os
from pathlib import Path
import stat

from apply_structure import HERE, ROOT, INDEX, move


def empty_tree(path):
    records = []
    for base, dirs, files in os.walk(path, followlinks=False):
        if files or any((Path(base) / name).is_symlink() for name in dirs):
            return None
        p = Path(base)
        info = p.lstat()
        records.append({"path": p.relative_to(ROOT).as_posix(), "mode": stat.S_IMODE(info.st_mode),
                        "mtime_ns": info.st_mtime_ns, "uid": info.st_uid, "gid": info.st_gid})
    return records


def main():
    review = json.loads((HERE / "retirement-review/retirement-review.json").read_text())
    seeds = set()
    counts = {"broken_links": 0, "finder_metadata": 0, "empty_roots": 0, "empty_directories": 0}
    for row in review["move_candidates"]["broken_symlinks"]:
        source = ROOT / row["source"]
        if not source.is_symlink():
            continue
        if os.readlink(source) != row["original_target_literal"] or source.exists():
            raise RuntimeError("Reviewed broken link changed: " + row["source"])
        info = source.lstat()
        move(row["source"], row["destination"], "obsolete-broken-alias",
             {"kind": "symlink-definition", "target": row["original_target_literal"],
              "definition_index": str((HERE / "retirement-review/retirement-review.json").relative_to(ROOT))},
             {"files": 0, "links": 1, "logical_bytes": info.st_size, "allocated_bytes": info.st_blocks * 512})
        seeds.add(source.parent)
        counts["broken_links"] += 1
    candidates = []
    with lzma.open(HERE.parent / "raw/project-inventory.jsonl.xz", "rt") as stream:
        for line in stream:
            row = json.loads(line)
            path = Path(row["path"])
            if path.name == ".DS_Store" and path.parts[0] not in {"build", ".git", "Resources", "scripts", "__deprecated"}:
                candidates.append(row)
    protected = {r["path"] for r in json.loads((HERE / "raw/execution-baseline.json").read_text())["protected_inputs"]}
    for row in candidates:
        if row["path"] in protected:
            continue
        source = ROOT / row["path"]
        if not source.is_file() or source.is_symlink():
            continue
        info = source.stat()
        move(row["path"], "__deprecated/project-structure-20261116/finder-metadata/" + row["path"], "finder-metadata",
             {"kind": "unneeded-finder-metadata", "source_metadata_index": "data/investigations/project-cleanup-audit-20261115/followup-review/raw/project-inventory.jsonl.xz"},
             {"files": 1, "logical_bytes": info.st_size, "allocated_bytes": info.st_blocks * 512})
        seeds.add(source.parent)
        counts["finder_metadata"] += 1
    with lzma.open(HERE.parent / "raw/structure-retirement-candidates.json.xz", "rt") as stream:
        snapshot = json.load(stream)
    seeds.update(ROOT / row["path"] for row in snapshot["empty_leaf_directories"])
    for row in json.loads(INDEX.read_text())["records"]:
        seeds.add((ROOT / row["source"]).parent)
    protected_dirs = {ROOT, ROOT / "data", ROOT / "docs", ROOT / "Sources", ROOT / "Tests", ROOT / ".kiro", ROOT / ".claude", ROOT / ".swiftpm"}
    lifecycle_path = ROOT / "data/indexes/data-lifecycle.json"
    ledger = json.loads(lifecycle_path.read_text())
    protected_dirs.update(ROOT / row["path"] for row in ledger["roots"]
                          if row["path"] not in {"data/tmp", "data/worktrees"})
    empty = set()
    pending = []
    for path in seeds:
        if path in protected_dirs or not path.is_dir() or path.is_symlink():
            continue
        try:
            if not any(path.iterdir()):
                empty.add(path)
                pending.append(path)
        except PermissionError:
            continue
    while pending:
        child = pending.pop()
        parent = child.parent
        if parent in protected_dirs or parent in empty or not parent.is_relative_to(ROOT):
            continue
        if parent.parts[len(ROOT.parts)] not in {"data", "docs", ".swiftpm"}:
            continue
        entries = list(parent.iterdir())
        if entries and all(p in empty for p in entries):
            empty.add(parent)
            pending.append(parent)
    roots = sorted((p for p in empty if p.parent not in empty), key=str)
    members_path = HERE / "raw/empty-directory-metadata.jsonl"
    with members_path.open("a") as stream:
        for path in roots:
            records = empty_tree(path)
            if records is None:
                raise RuntimeError("Empty subtree gained data: " + str(path))
            for record in records:
                stream.write(json.dumps(record, ensure_ascii=False) + "\n")
            stream.flush()
            source = path.relative_to(ROOT).as_posix()
            destination = "__deprecated/project-structure-20261116/empty-directories/" + source
            if os.path.lexists(ROOT / destination):
                destination = "__deprecated/project-structure-20261116/empty-parent-directories/" + source
            move(source, destination, "empty-subtree",
                 {"kind": "empty-directory-definitions", "index": str(members_path.relative_to(ROOT))},
                 {"files": 0, "directories": len(records), "logical_bytes": 0, "allocated_bytes": 0})
            counts["empty_roots"] += 1
            counts["empty_directories"] += len(records)
    retired = []
    kept = []
    for row in ledger["packages"]:
        if not (ROOT / row["path"]).exists():
            retired.append({**row, "disposition": "Empty topic retired in approved 2026-11-16 structure batch", "migration_index": "data/indexes/structure-migrations-20261116.json"})
        else:
            kept.append(row)
    ledger["packages"] = kept
    ledger.setdefault("retired_empty_packages_20261116", []).extend(retired)
    retired_roots = [row for row in ledger["roots"] if not (ROOT / row["path"]).exists()]
    ledger["roots"] = [row for row in ledger["roots"] if (ROOT / row["path"]).exists()]
    ledger.setdefault("retired_empty_roots_20261116", []).extend(retired_roots)
    lifecycle_path.write_text(json.dumps(ledger, ensure_ascii=False, indent=2) + "\n")
    (HERE / "empty-link-disposition.json").write_text(json.dumps({**counts, "retained_historical_fixture_links": review["retain"]["broken_symlinks"], "retired_empty_packages": [r["path"] for r in retired]}, ensure_ascii=False, indent=2) + "\n")
    print(json.dumps(counts))


if __name__ == "__main__":
    main()
