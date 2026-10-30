#!/usr/bin/env python3
"""Reject staged temporary or untracked test data and validate promotions."""

import argparse
import hashlib
import json
from pathlib import Path
import subprocess
import sys


TMP_PREFIX = "data/tmp/"
UNTRACKED_PREFIX = "data/test-data/untracked/"
TRACKED_PREFIX = "data/test-data/tracked/"


class Refused(Exception):
    pass


def git(root, *args):
    result = subprocess.run(["git", "-C", str(root), *args], stdout=subprocess.PIPE,
                            stderr=subprocess.PIPE, check=False)
    if result.returncode:
        raise Refused(result.stderr.decode("utf-8", "replace").strip() or "git command failed")
    return result.stdout


def staged_paths(root):
    raw = git(root, "diff", "--cached", "--name-only", "--diff-filter=ACMR", "-z")
    return [p.decode("utf-8", "surrogateescape") for p in raw.split(b"\0") if p]


def indexed_paths(root):
    raw = git(root, "ls-files", "-z")
    return {p.decode("utf-8", "surrogateescape") for p in raw.split(b"\0") if p}


def staged_bytes(root, path):
    return git(root, "show", f":{path}")


def under(path, prefix):
    return path.startswith(prefix)


def safe_record_path(value):
    if not isinstance(value, str) or not value or "\\" in value:
        return False
    path = Path(value)
    return not path.is_absolute() and all(part not in {"", ".", ".."} for part in path.parts)


def check(root):
    paths = staged_paths(root)
    index = indexed_paths(root)
    prohibited = [p for p in paths if under(p, TMP_PREFIX) or under(p, UNTRACKED_PREFIX)]
    if prohibited:
        raise Refused("temporary or untracked test data is staged: " + ", ".join(prohibited))

    tracked = [p for p in paths if under(p, TRACKED_PREFIX)]
    tasks = sorted({p[len(TRACKED_PREFIX):].split("/", 1)[0] for p in tracked})
    for task in tasks:
        if not task or task in {".", ".."}:
            raise Refused("invalid tracked test-data task path")
        prefix = TRACKED_PREFIX + task + "/"
        manifest_path = prefix + "PROMOTION.json"
        if manifest_path not in paths:
            raise Refused(f"tracked test data for {task} requires a staged {manifest_path}")
        try:
            manifest = json.loads(staged_bytes(root, manifest_path))
        except (ValueError, UnicodeDecodeError) as exc:
            raise Refused(f"invalid staged promotion manifest {manifest_path}: {exc}") from exc
        if (not isinstance(manifest, dict) or manifest.get("schema") != 1 or
                manifest.get("task") != task or manifest.get("veryHighValue") is not True or
                not isinstance(manifest.get("reason"), str) or not manifest["reason"].strip() or
                manifest.get("source") != UNTRACKED_PREFIX + task):
            raise Refused(f"staged promotion manifest lacks valid very-high-value provenance: {manifest_path}")
        records = manifest.get("files")
        if not isinstance(records, list):
            raise Refused(f"staged promotion manifest has no file records: {manifest_path}")
        by_name = {}
        for row in records:
            if not isinstance(row, dict) or not safe_record_path(row.get("path")):
                raise Refused(f"invalid file record in {manifest_path}")
            if row["path"] == "PROMOTION.json" or row["path"] in by_name:
                raise Refused(f"duplicate or reserved file record in {manifest_path}")
            by_name[row["path"]] = row
        payload_paths = [p for p in tracked if p.startswith(prefix) and p != manifest_path]
        if not records:
            raise Refused(f"tracked promotion manifest has no payload records for {task}")
        if not payload_paths and manifest_path in paths:
            # A metadata-only update is valid only when its previously promoted
            # payload is already present in the index.
            payload_paths = [prefix + name for name in by_name if prefix + name in index]
            if not payload_paths:
                raise Refused(f"new tracked promotion has no indexed payload for {task}")
        for name, record in by_name.items():
            path = prefix + name
            if path not in index:
                raise Refused(f"promotion payload is absent from Git index: {path}")
            data = staged_bytes(root, path)
            if record.get("sha256") != hashlib.sha256(data).hexdigest() or record.get("size") != len(data):
                raise Refused(f"staged payload hash or size differs from promotion manifest: {path}")
        for path in payload_paths:
            if path[len(prefix):] not in by_name:
                raise Refused(f"staged payload missing from promotion manifest: {path}")
    return paths


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--project-root", default=".")
    args = parser.parse_args(argv)
    root = Path(args.project_root).resolve()
    try:
        paths = check(root)
    except (Refused, OSError) as exc:
        print(f"test-data tracking check failed: {exc}", file=sys.stderr)
        return 1
    print(f"test-data tracking check passed ({len(paths)} staged paths)")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
