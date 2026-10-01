#!/usr/bin/env python3
"""Audit changed Git blobs across every commit in a base..tip interval.

Reuses the filename/build and content-signature rules from
scripts/dev/export_source_handoff.py. It records match labels and redacted
status only; it never emits matched bytes or snippets.
"""
import argparse
import hashlib
import importlib.util
import json
from pathlib import Path
import re
import subprocess

ROOT = Path(__file__).resolve().parents[3]
EXPORT_RULES = ROOT / "scripts/dev/export_source_handoff.py"


def git(*args):
    return subprocess.check_output(["git", "-C", str(ROOT), *args])


def load_export_rules():
    spec = importlib.util.spec_from_file_location("source_handoff_rules", EXPORT_RULES)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


def private_runtime_path(path):
    lowered = path.lower()
    return any(marker in lowered for marker in ("settings.original", "world.original"))


def build_artifact(path, data, rules):
    reason = rules.excluded(path)
    if reason in {"build_or_local_cache", "compiler_product"}:
        return reason
    if data.startswith(rules.MAGIC_BUILD):
        return "compiled_binary_signature"
    return None


def commit_paths(commit):
    parents = git("rev-list", "--parents", "-n", "1", commit).decode().split()
    before = parents[1] if len(parents) > 1 else None
    if before is None:
        args = ["diff-tree", "--root", "--no-commit-id", "--name-only", "-r", "-z", commit]
    else:
        args = ["diff-tree", "--no-commit-id", "--name-only", "-r", "-z", before, commit]
    names = git(*args).decode("utf-8", errors="surrogateescape").split("\0")
    return sorted({name for name in names if name})


def audit(base, tip):
    rules = load_export_rules()
    base_oid = git("rev-parse", base + "^{commit}").decode().strip()
    tip_oid = git("rev-parse", tip + "^{commit}").decode().strip()
    ancestor = subprocess.run(["git", "-C", str(ROOT), "merge-base", "--is-ancestor", base_oid, tip_oid], check=False)
    if ancestor.returncode != 0:
        raise RuntimeError("Base is not an ancestor of tip")
    commits = git("rev-list", "--reverse", base_oid + ".." + tip_oid).decode().splitlines()
    summary = {"commits": [], "scanned_blob_sightings": 0, "unique_blob_objects": 0,
               "credential_matches": 0, "private_runtime_state_paths": 0,
               "build_artifact_paths": 0, "credential_filename_paths": 0,
               "findings": []}
    seen_oids = set()
    for commit in commits:
        paths = commit_paths(commit)
        commit_row = {"commit": commit, "changed_paths": len(paths), "blob_sightings": 0}
        for path in paths:
            try:
                oid = git("rev-parse", commit + ":" + path).decode().strip()
                obj_type = git("cat-file", "-t", oid).decode().strip()
            except subprocess.CalledProcessError:
                continue  # Deleted path has no blob in this commit tree.
            if obj_type != "blob":
                continue
            data = git("cat-file", "blob", oid)
            commit_row["blob_sightings"] += 1
            summary["scanned_blob_sightings"] += 1
            seen_oids.add(oid)
            reasons = []
            if private_runtime_path(path):
                reasons.append("private_user_runtime_state")
                summary["private_runtime_state_paths"] += 1
            build_reason = build_artifact(path, data, rules)
            if build_reason:
                reasons.append(build_reason)
                summary["build_artifact_paths"] += 1
            credential = rules.content_exclusion(data)
            if credential and credential.startswith("credential_content:"):
                summary["credential_matches"] += 1
                reasons.append(credential)
            elif rules.excluded(path) == "credential_file":
                reasons.append("credential_filename")
                summary["credential_filename_paths"] += 1
            if reasons:
                summary["findings"].append({
                    "commit": commit,
                    "path": path,
                    "blob_oid": oid,
                    "bytes": len(data),
                    "categories": reasons,
                    "matched_content": "[REDACTED]" if credential else None,
                })
        summary["commits"].append(commit_row)
    summary["unique_blob_objects"] = len(seen_oids)
    return {
        "schema": "balloonspace-incremental-git-blob-audit-v1",
        "base": base_oid,
        "tip": tip_oid,
        "commit_count": len(commits),
        "credential_rules": "scripts/dev/export_source_handoff.py:42-68 exact path and byte-signature rules; values/snippets are never recorded",
        **summary,
    }


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--base", required=True)
    parser.add_argument("--tip", required=True)
    parser.add_argument("--output", required=True, type=Path)
    args = parser.parse_args()
    result = audit(args.base, args.tip)
    args.output.parent.mkdir(parents=True, exist_ok=True)
    args.output.write_text(json.dumps(result, ensure_ascii=False, indent=2) + "\n")
    print(json.dumps({k: result[k] for k in ("base", "tip", "commit_count", "scanned_blob_sightings", "unique_blob_objects", "credential_matches", "credential_filename_paths", "private_runtime_state_paths", "build_artifact_paths")}, ensure_ascii=False))
    for finding in result["findings"]:
        print(json.dumps({k: finding[k] for k in ("commit", "path", "bytes", "categories", "matched_content")}, ensure_ascii=False))


if __name__ == "__main__":
    main()
