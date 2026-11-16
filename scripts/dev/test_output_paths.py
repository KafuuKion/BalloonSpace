#!/usr/bin/env python3
"""Choose and promote durable locations for test data."""

import argparse
import hashlib
import json
import os
from pathlib import Path
import re
import sys
import tempfile


def task_name(value):
    if not re.fullmatch(r"[A-Za-z0-9][A-Za-z0-9._-]{0,79}", value) or value in {".", ".."}:
        raise ValueError("task must be a simple path component (letters, digits, dot, underscore, hyphen)")
    return value


def task_path(root, task, value):
    task = task_name(task)
    if value == "default":
        return Path(tempfile.gettempdir()) / "balloonspace-test-data" / task
    elif value == "high":
        base = "data/test-data/untracked"
    elif value == "tracked":
        base = "data/test-data/tracked"
    else:
        raise ValueError("value must be default, high, or tracked")
    return root / base / task


def sha256(path):
    digest = hashlib.sha256()
    with path.open("rb") as stream:
        for chunk in iter(lambda: stream.read(1024 * 1024), b""):
            digest.update(chunk)
    return digest.hexdigest()


def checked_project_path(root, path):
    """Resolve a project path while refusing symlinked components and escapes."""
    root = root.resolve()
    path = Path(os.path.abspath(path))
    try:
        rel = path.relative_to(root)
    except ValueError as exc:
        raise ValueError("path must stay inside the project") from exc
    cursor = root
    for part in rel.parts:
        cursor = cursor / part
        if cursor.is_symlink():
            raise ValueError(f"symlinked path component is not allowed: {cursor}")
    return path


def promote(root, task, source, reason, confirmation):
    root = Path(root).resolve()
    task = task_name(task)
    if confirmation is not True:
        raise ValueError("promotion requires --very-high-value")
    if not reason or not reason.strip():
        raise ValueError("promotion requires a nonempty --reason")
    source = Path(source)
    expected = task_path(root, task, "high")
    rel = source.relative_to(root) if source.is_absolute() and source.is_relative_to(root) else source
    if rel.parts[:3] != ("data", "test-data", "untracked") or rel.parts[3:4] != (task,):
        raise ValueError("promotion source must be this task's project untracked directory; tmp-to-tracked is forbidden")
    source = checked_project_path(root, root / rel)
    expected = checked_project_path(root, expected)
    if source != expected:
        raise ValueError("promotion source must be the task directory itself")
    if not source.is_dir() or source.is_symlink():
        raise ValueError("promotion source must be an existing real directory")
    files = []
    for path in source.rglob("*"):
        if path.is_symlink():
            raise ValueError(f"nested symlink is not allowed in promotion source: {path}")
        if path.is_dir():
            continue
        if not path.is_file():
            raise ValueError(f"non-regular file is not allowed in promotion source: {path}")
        files.append(path)
    files.sort()
    if not files:
        raise ValueError("cannot promote an empty task directory")
    dest = task_path(root, task, "tracked")
    checked_project_path(root, dest.parent)
    dest.parent.mkdir(parents=True, exist_ok=True)
    dest = checked_project_path(root, dest)
    if dest.exists() or dest.is_symlink():
        raise FileExistsError(f"destination already exists: {dest}")
    manifest_path = source / "PROMOTION.json"
    if manifest_path.exists() or manifest_path.is_symlink():
        raise FileExistsError(f"reserved promotion manifest already exists: {manifest_path}")
    records = []
    for path in files:
        records.append({"path": path.relative_to(source).as_posix(), "sha256": sha256(path), "size": path.stat().st_size})
    manifest = {"schema": 1, "task": task, "source": (Path("data/test-data/untracked") / task).as_posix(),
                "reason": reason.strip(), "veryHighValue": True, "files": records}
    with manifest_path.open("x", encoding="utf-8") as stream:
        stream.write(json.dumps(manifest, indent=2, sort_keys=True) + "\n")
    # Reserve the no-clobber destination. Replacing this empty directory with the
    # source directory is atomic on the project filesystem; failures leave both
    # the original payload and this visible reservation for recovery.
    dest.mkdir()
    os.rename(source, dest)
    return dest


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--project-root", default=".")
    sub = parser.add_subparsers(dest="command", required=True)
    path_cmd = sub.add_parser("path", help="print the default test-data path")
    path_cmd.add_argument("task")
    path_cmd.add_argument("--value", choices=("default", "high"), default="default")
    path_cmd.add_argument("--create", action="store_true")
    promote_cmd = sub.add_parser("promote", help="move a high-value test-data directory into tracked evidence")
    promote_cmd.add_argument("task")
    promote_cmd.add_argument("source")
    promote_cmd.add_argument("--reason", required=True)
    promote_cmd.add_argument("--very-high-value", action="store_true")
    args = parser.parse_args(argv)
    root = Path(args.project_root).resolve()
    try:
        if args.command == "path":
            path = task_path(root, args.task, args.value)
            if args.create:
                path.mkdir(parents=True, exist_ok=True)
            print(path)
        else:
            print(promote(root, args.task, args.source, args.reason, args.very_high_value))
    except (ValueError, FileExistsError, OSError) as exc:
        print(f"test-output policy: {exc}", file=sys.stderr)
        return 2
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
