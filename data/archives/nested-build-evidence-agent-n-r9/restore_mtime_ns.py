#!/usr/bin/env python3
"""Reapply exact source-manifest nanosecond mtimes after extracting this archive.

Usage: python3 restore_mtime_ns.py <extract-root>
Pass the empty directory into which tar extracted the archive. This script
does not change file contents, modes, owners, links, or extended attributes.
"""
import json
import os
import stat
import sys
from pathlib import Path

archive_dir = Path(__file__).resolve().parent
extract_root = Path(sys.argv[1]).resolve()
manifest = json.loads((archive_dir / "source-manifest.json").read_text())

for item in manifest["items"]:
    member_root = Path(item["member_root"])
    assert not member_root.is_absolute() and ".." not in member_root.parts
    root = extract_root / member_root
    # Also support a root moved out of its archive-relative wrapper after a
    # restoration test; in that case the selected member root is the argument.
    if not root.exists():
        root = extract_root
    rows = item["manifest"]
    for row in sorted(rows, key=lambda r: (r["path"].count("/"), r["type"] == "dir"), reverse=True):
        rel = Path(row["path"])
        assert not rel.is_absolute() and ".." not in rel.parts
        path = root if row["path"] == "." else root / rel
        info = path.lstat()
        os.utime(path, ns=(info.st_atime_ns, row["mtime_ns"]), follow_symlinks=False)
    for row in rows:
        rel = Path(row["path"])
        path = root if row["path"] == "." else root / rel
        info = path.lstat()
        kind = "link" if stat.S_ISLNK(info.st_mode) else "dir" if stat.S_ISDIR(info.st_mode) else "file" if stat.S_ISREG(info.st_mode) else "other"
        assert kind == row["type"] and info.st_mtime_ns == row["mtime_ns"], str(path)
print("Exact source-manifest mtime_ns values applied and verified.")
