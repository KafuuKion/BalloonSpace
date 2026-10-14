#!/usr/bin/env python3
"""Read-only project GitAI metadata review; never opens GitAI payload bodies."""

from collections import Counter, defaultdict
from datetime import datetime, timezone
import hashlib
import json
import os
from pathlib import Path
import re
import shutil
import stat
import subprocess


PROJECT = Path(__file__).resolve().parents[5]
OUTPUT = Path(__file__).resolve().parent
AI = PROJECT / ".git" / "ai"
ENV = dict(os.environ, GIT_OPTIONAL_LOCKS="0", GIT_TERMINAL_PROMPT="0")


def command(args, cwd=PROJECT):
    result = subprocess.run(args, cwd=cwd, env=ENV, capture_output=True, text=True)
    return {"argv": args, "exit_code": result.returncode,
            "stdout": result.stdout, "stderr": result.stderr}


def identity(p):
    s = p.lstat()
    return {"kind": "regular" if stat.S_ISREG(s.st_mode) else
            "directory" if stat.S_ISDIR(s.st_mode) else
            "symlink" if stat.S_ISLNK(s.st_mode) else "other",
            "size": s.st_size, "allocated_bytes": s.st_blocks * 512,
            "mode": oct(stat.S_IMODE(s.st_mode)), "uid": s.st_uid,
            "gid": s.st_gid, "device": s.st_dev, "inode": s.st_ino,
            "nlink": s.st_nlink, "mtime_ns": s.st_mtime_ns,
            "ctime_ns": s.st_ctime_ns,
            "birthtime": getattr(s, "st_birthtime", None),
            "flags": getattr(s, "st_flags", None)}


def role(path):
    if path.parent.name == "blobs":
        return "blob_payload"
    return {"INITIAL": "initial_control", "checkpoints.jsonl": "checkpoint_control",
            "CARRYOVER_CHECKPOINTS.jsonl": "carryover_control",
            ".committed_as": "committed_object_id_control",
            ".archived_at": "archive_time_control", "rewrite_log": "rewrite_control",
            "HEAD": "head_pointer"}.get(path.name, "other")


def main():
    started = datetime.now(timezone.utc).isoformat()
    free_before = shutil.disk_usage(PROJECT).free
    if free_before < 10 * 1024**3:
        raise SystemExit("Below 10 GiB floor; no review output written")
    root_head = command(["/usr/bin/git", "rev-parse", "--verify", "HEAD"])
    registry = command(["/usr/bin/git", "worktree", "list", "--porcelain"])
    registrations = []
    for entry in registry["stdout"].strip().split("\n\n"):
        fields = {}
        for line in entry.splitlines():
            name, _, value = line.partition(" ")
            fields[name] = value
        if "worktree" not in fields:
            continue
        p = Path(fields["worktree"])
        fields["exists"] = p.is_dir()
        fields["git_entry_exists"] = (p / ".git").exists()
        if fields["exists"] and fields["git_entry_exists"]:
            fields["native_top_level"] = command(
                ["/usr/bin/git", "-C", str(p), "rev-parse", "--show-toplevel"])
            if fields["native_top_level"]["stdout"].strip() == str(p):
                fields["native_head"] = command(
                    ["/usr/bin/git", "-C", str(p), "rev-parse", "--verify", "HEAD"])
                fields["native_git_dir"] = command(
                    ["/usr/bin/git", "-C", str(p), "rev-parse", "--absolute-git-dir"])
                git_dir = Path(fields["native_git_dir"]["stdout"].strip())
                fields["candidate_gitai_namespace"] = str(
                    AI if git_dir == PROJECT / ".git" else AI / "worktrees" / git_dir.name)
        registrations.append(fields)
    root_stats = {}
    namespace_stats = {}
    controls = []
    blob_names = Counter()
    blob_sizes = defaultdict(set)
    roles = Counter()
    paths_digest = hashlib.sha256()
    counts = Counter()
    for base, directories, files in os.walk(AI, followlinks=False):
        directories.sort()
        files.sort()
        for name in [*directories, *files]:
            p = Path(base) / name
            rel = p.relative_to(AI)
            info = identity(p)
            paths_digest.update(json.dumps({"path": str(rel), **info},
                                           sort_keys=True).encode() + b"\n")
            counts[info["kind"]] += 1
            if len(rel.parts) == 1:
                root_stats[name] = info
            if info["kind"] != "regular":
                continue
            r = role(p)
            roles[r] += 1
            key = rel.parts[0]
            if rel.parts[0] == "working_logs" and len(rel.parts) >= 2:
                key = "/".join(rel.parts[:2])
            elif rel.parts[0] == "worktrees" and len(rel.parts) >= 2:
                key = "/".join(rel.parts[:2])
            row = namespace_stats.setdefault(key, {
                "logical_bytes": 0, "allocated_bytes": 0, "regular_files": 0,
                "role_counts": {}, "latest_file_mtime_ns": 0})
            row["logical_bytes"] += info["size"]
            row["allocated_bytes"] += info["allocated_bytes"]
            row["regular_files"] += 1
            row["latest_file_mtime_ns"] = max(row["latest_file_mtime_ns"], info["mtime_ns"])
            row["role_counts"][r] = row["role_counts"].get(r, 0) + 1
            if r == "blob_payload":
                blob_names[name] += 1
                blob_sizes[name].add(info["size"])
            else:
                controls.append({"path": str(rel), "role": r, **info})
    lsof = command(["/usr/sbin/lsof", "-nP", "-Fpcfan", "+D", str(AI)])
    installed = Path("~/.git-ai/bin/git-ai")
    installed_metadata = identity(installed)
    strings = command(["/usr/bin/strings", str(installed)])
    version_strings = sorted(set(re.findall(
        r"(?m)^\d+\.\d+\.\d+(?:[-+][a-zA-Z0-9.]+)?$", strings["stdout"])))
    same_name_different_size = sum(len(sizes) > 1 for sizes in blob_sizes.values())
    named_unique = sum(next(iter(sizes)) for sizes in blob_sizes.values()
                       if len(sizes) == 1)
    named_total = sum(blob_names[name] * next(iter(sizes))
                      for name, sizes in blob_sizes.items() if len(sizes) == 1)
    result = {
        "started_at_utc": started,
        "completed_at_utc": datetime.now(timezone.utc).isoformat(),
        "review_scope": "Project .git/ai metadata, native registered project HEADs, scoped handles, installed executable metadata/version strings",
        "gitai_payload_bodies_read": False,
        "gitai_commands_invoked": False,
        "git_mutations": False,
        "body_hashes_computed": False,
        "private_transcript_targets_read_or_followed": False,
        "free_before_bytes": free_before,
        "free_after_bytes": shutil.disk_usage(PROJECT).free,
        "root_head": root_head,
        "registry": registry,
        "registrations": registrations,
        "metadata_entry_counts": dict(counts),
        "metadata_signature_sha256": paths_digest.hexdigest(),
        "metadata_signature_purpose": "Detect scope metadata changes between bounded observations; this is not a content conservation hash",
        "root_metadata": root_stats,
        "namespace_metadata": namespace_stats,
        "control_file_metadata": controls,
        "role_counts": dict(roles),
        "filename_dedup_candidate": {
            "blob_paths": sum(blob_names.values()),
            "distinct_blob_names": len(blob_names),
            "duplicate_name_groups": sum(n > 1 for n in blob_names.values()),
            "same_name_different_size_groups": same_name_different_size,
            "single_size_name_unique_logical_bytes": named_unique,
            "single_size_name_total_logical_bytes": named_total,
            "single_size_name_duplicate_logical_bytes": named_total - named_unique,
            "content_equality_verified": False,
            "allocated_space_savings_verified": False},
        "scoped_lsof": lsof,
        "liveness_limit": "No open matching handles at one instant does not prove quiescence, pending work absence, or future consumer absence; no global service/lock/config was inspected",
        "installed_binary": {"path": str(installed), **installed_metadata,
                             "standalone_version_strings": version_strings,
                             "installed_build_source_identity_verified": False},
        "root_head_after": command(["/usr/bin/git", "rev-parse", "--verify", "HEAD"]),
        "registry_after": command(["/usr/bin/git", "worktree", "list", "--porcelain"]),
    }
    name = "metadata-review-" + started[:19].replace(":", "").replace("-", "") + ".json"
    path = OUTPUT / name
    with path.open("x") as handle:
        json.dump(result, handle, indent=2, sort_keys=True)
        handle.write("\n")
    print(json.dumps({"artifact": str(path.relative_to(PROJECT)),
                      "main_head": root_head["stdout"].strip(),
                      "registered_worktrees": len(registrations),
                      "regular_files": counts["regular"],
                      "logical_bytes": sum(r["logical_bytes"] for r in namespace_stats.values()),
                      "allocated_bytes": sum(r["allocated_bytes"] for r in namespace_stats.values()),
                      "scoped_lsof_exit": lsof["exit_code"],
                      "scoped_lsof_matching_output": bool(lsof["stdout"]),
                      "metadata_signature_sha256": result["metadata_signature_sha256"],
                      "free_after_bytes": result["free_after_bytes"]}, indent=2))


if __name__ == "__main__":
    main()
