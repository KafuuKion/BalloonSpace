#!/usr/bin/env python3
"""Read-only checks for BalloonSpace's current storage layout; never cleans files."""

import argparse
import ast
from collections import defaultdict
import hashlib
import json
import math
import os
from pathlib import Path
import re
import stat
import subprocess
import sys
import time
from urllib.parse import unquote, urlsplit

GIB = 1024 ** 3
MIB = 1024 ** 2
CACHE = Path("data/build-cache/swiftpm")
LEDGER = CACHE / "task-variants.json"
DATA_LIFECYCLE = Path("data/indexes/data-lifecycle.json")
LOCAL_EXPORT_LEDGER = Path("data/exports/lifecycle.json")
# These ignored output directories are created on demand and absent on a fresh clone.
# Their ledger entries and all referenced documents must still be valid.
LOCAL_OUTPUT_ROOTS = {"data/build-cache", "data/build-evidence", "data/exports", "data/worktrees"}
DATA_DIRECTORIES = {
    "archives", "assets", "build-cache", "build-evidence", "exports", "indexes",
    "investigations", "perf", "physics", "research", "source-candidates", "tests", "test-data", "tmp", "worktrees",
}
ARCHIVE_SUFFIXES = (".tar", ".zip", ".xz", ".gz", ".zst", ".tgz")
GIT = "/usr/bin/git"  # Bypass the GitAI wrapper for these metadata-only probes.
CURRENT_DOCUMENTS = (
    "README.md", "AGENTS.md", "PROJECT_LAYOUT.md", "PROJECT_MAP.md", "PROJECT_STATUS.md",
    "docs/development-guide.md", "docs/requirements/confirmed-current.md",
    "docs/requirements/constraints.md", "data/README.md", "data/archives/README.md",
    "data/investigations/storage-consolidation-20261014/README.md",
)
ROOT_DIRECTORIES = {
    ".git", ".agents", ".codex", ".claude", ".kiro", ".aws", ".swiftpm", ".vscode",
    "Sources", "Tests", "Resources", "balloon-assets", "scripts", "packaging", "docs",
    "data", "build", "__deprecated",
}
COMPILER_SUFFIXES = (".o", ".a", ".pcm", ".dylib", ".swiftmodule", ".swiftdoc",
                     ".swiftsourceinfo", ".abi.json", ".air", ".metallib")
TASK_SUFFIXES = (".log", ".csv", ".json", ".ndjson", ".sqlite", ".trace", ".xctest",
                 ".app", ".tar", ".zip", ".xz", ".gz", ".zst", ".tgz", ".mp4", ".mov", ".png")
SLUG = re.compile(r"^[a-z0-9]+(?:-[a-z0-9]+)*$")
LINK = re.compile(r"!?\[[^\]\n]*\]\(\s*(<[^>\n]+>|[^\s)]+)(?:\s+[^)]*)?\)")
RESTORE_RECIPE_MAX_FILES = 512
RESTORE_RECIPE_MAX_BYTES = 8 * MIB
RESTORE_RECIPE_MAX_FILE_BYTES = 256 * 1024
RESTORE_RECIPE_MAX_ENTRIES = 20000


def issue(report, level, code, message, paths=()):
    report["issues"].append(dict(level=level, code=code, message=message, paths=list(paths)))


def relative(root, value):
    path = Path(value)
    if ".." in path.parts:
        raise ValueError("Path must not contain '..': " + str(value))
    path = Path(os.path.abspath(path if path.is_absolute() else root / path))
    return path.relative_to(root)


def local_file(root, name, limit=4 * MIB):
    """Read only bounded regular project files, never external/symlink targets."""
    rel = relative(root, name)
    path = root
    for part in rel.parts:
        path /= part
        if path.is_symlink():
            raise ValueError("Refusing a symlink input: " + str(rel))
    info = path.stat()
    if not stat.S_ISREG(info.st_mode) or info.st_size > limit:
        raise ValueError("Input must be a bounded regular file: " + str(rel))
    return path.read_bytes()


def check_root(root, report, pre_build=False):
    caches, outputs = [], []
    for path in sorted(root.iterdir()):
        if path.name.startswith(".build"):
            caches.append(path.name)
        elif (path.is_dir() or path.is_symlink()) and path.name not in ROOT_DIRECTORIES:
            outputs.append(path.name)
        elif path.name.endswith(COMPILER_SUFFIXES + TASK_SUFFIXES):
            outputs.append(path.name)
    report["root_build_paths"] = caches
    report["orphan_root_outputs"] = outputs
    if caches:
        issue(report, "error", "root_build_cache", "Root .build* paths must be reviewed and moved into the cache root.", caches)
    if outputs:
        # The legacy top-level handover folder is indexed by the current task
        # handoff. Its placement is a storage-inventory concern, not a reason
        # to block an otherwise safe main/dev build. Full acceptance still
        # reports it as an error and asks for lifecycle reconciliation.
        handover = [name for name in outputs if pre_build and name == "handover"]
        blocking = [name for name in outputs if name not in handover]
        if handover:
            issue(report, "warning", "orphan_root_output", "Legacy handover placement is recorded for storage review; it does not block a canonical build.", handover)
        if blocking:
            issue(report, "error", "orphan_root_output", "Task outputs need a topic directory and index instead of the project root.", blocking)


def check_data_roots(root, report):
    """The top-level taxonomy is exact; a date/topic name does not add a domain."""
    directory = root / "data"
    children = sorted(directory.iterdir()) if directory.is_dir() and not directory.is_symlink() else []
    invalid = []
    for path in children:
        if path.name in {"README.md", ".DS_Store"} and path.is_file() and not path.is_symlink():
            continue
        if path.name in DATA_DIRECTORIES and path.is_dir() and not path.is_symlink():
            continue
        invalid.append(str(path.relative_to(root)))
    report["data_structure"] = dict(direct_children=[path.name for path in children], invalid=invalid,
                                    allowed_domains=sorted(DATA_DIRECTORIES))
    if directory.is_symlink() or not directory.is_dir():
        issue(report, "error", "invalid_data_root", "data/ must be a real project directory.", ["data"])
    if invalid:
        issue(report, "error", "noncanonical_data_child",
              "Use a canonical data domain. Task/topic directories map to data/investigations/<topic>; __deprecated belongs only at the project root.",
              [name + " -> " + ("__deprecated/<batch>" if Path(name).name == "__deprecated" else "data/investigations/" + Path(name).name)
               for name in invalid])


def indexed_path(root, value, *, directory=False):
    """Validate a canonical project path without opening its payload."""
    if not isinstance(value, str) or not value.strip():
        raise ValueError("Expected a nonempty project-relative path")
    if Path(value).is_absolute():
        raise ValueError("Index paths must be project-relative: " + value)
    rel = relative(root, value)
    if str(rel) != value.rstrip("/") or not rel.parts:
        raise ValueError("Index path must be normalized: " + value)
    path = root
    for part in rel.parts:
        path /= part
        if path.is_symlink():
            raise ValueError("Index path must not use symlinks: " + value)
    info = path.stat()
    if directory:
        if not stat.S_ISDIR(info.st_mode):
            raise ValueError("Index path must be a directory: " + value)
    elif not stat.S_ISREG(info.st_mode) or not info.st_size:
        raise ValueError("Index entry point must be a nonempty regular file: " + value)
    return rel


def lifecycle_entries(root, entries, label, *, allow_archive_files=False):
    if not isinstance(entries, list):
        raise ValueError(label + " must be a list")
    result = {}
    for entry in entries:
        if not isinstance(entry, dict):
            raise ValueError(label + " entries must be objects")
        value = entry.get("path")
        is_archive = allow_archive_files and isinstance(value, str) and value.endswith(ARCHIVE_SUFFIXES)
        if (label == "roots" and isinstance(value, str) and value in LOCAL_OUTPUT_ROOTS
                and not os.path.lexists(root / value)):
            path = value
        else:
            path = str(indexed_path(root, value, directory=not is_archive))
        if path in result:
            raise ValueError("Duplicate lifecycle path: " + path)
        for field in ("purpose", "lifecycle", "owner"):
            if not isinstance(entry.get(field), str) or not entry[field].strip():
                raise ValueError(path + " needs a nonempty " + field)
        identity = entry.get("source_identity")
        if not ((isinstance(identity, str) and identity.strip()) or (isinstance(identity, dict) and identity)):
            raise ValueError(path + " needs source_identity")
        indexed_path(root, entry.get("recovery"))
        references = entry.get("references")
        if not isinstance(references, list) or not references:
            raise ValueError(path + " needs references to current entry points")
        for reference in references:
            indexed_path(root, reference)
        result[path] = entry
    return result


def check_data_lifecycle(root, report):
    """Validate small governance records, not the identity or content of large payloads."""
    summary = report["data_lifecycle"] = dict(index=str(DATA_LIFECYCLE), covered_roots=[], covered_packages=[], scan_exclusions=[])
    try:
        ledger = json.loads(local_file(root, DATA_LIFECYCLE))
        if not isinstance(ledger, dict) or ledger.get("schema") != 1:
            raise ValueError("Expected data lifecycle schema=1")
        roots = lifecycle_entries(root, ledger.get("roots"), "roots")
        packages = lifecycle_entries(root, ledger.get("packages"), "packages", allow_archive_files=True)
        # Distribution archives stay on the machine that built them. Require the
        # same provenance and recovery fields as tracked packages, with no shadowing.
        if os.path.lexists(root / LOCAL_EXPORT_LEDGER):
            exports = json.loads(local_file(root, LOCAL_EXPORT_LEDGER))
            if not isinstance(exports, dict) or exports.get("schema") != 1:
                raise ValueError("Expected local export lifecycle schema=1")
            local = lifecycle_entries(root, exports.get("packages"), "local exports", allow_archive_files=True)
            for name in local:
                if Path(name).parent != LOCAL_EXPORT_LEDGER.parent or name in packages:
                    raise ValueError("Expected a unique local export under data/exports: " + name)
            packages.update(local)
            summary["local_exports"] = sorted(local)
        if any(Path(name).parent != Path("data") or Path(name).name not in DATA_DIRECTORIES for name in roots):
            raise ValueError("roots must name exact canonical data domains")
        if any(Path(name).parent not in {Path("data/exports"), Path("data/investigations"), Path("data/archives")} for name in packages):
            raise ValueError("packages must name immediate export, investigation or archive topics/packages")
        summary.update(covered_roots=sorted(roots), covered_packages=sorted(packages))
        present_roots = {"data/" + name for name in DATA_DIRECTORIES if (root / "data" / name).is_dir()}
        missing_roots = sorted(present_roots - roots.keys())
        present_packages = set()
        for domain in ("exports", "investigations", "archives"):
            parent = root / "data" / domain
            if parent.is_dir() and not parent.is_symlink():
                present_packages.update(str(path.relative_to(root)) for path in parent.iterdir()
                                        if (path.is_dir() and not path.is_symlink()) or
                                        (domain in {"exports", "archives"} and path.name.endswith(ARCHIVE_SUFFIXES)))
        missing_packages = sorted(present_packages - packages.keys())
        summary.update(unindexed_roots=missing_roots, unindexed_packages=missing_packages)
        if missing_roots or missing_packages:
            issue(report, "error", "unindexed_data_purpose", "Every data domain, immediate export/investigation/archive topic and loose export/archive package needs purpose, owner, source identity, recovery and lifecycle.", missing_roots + missing_packages)
        pending = [name for name, entry in {**roots, **packages}.items()
                   if any(word in entry["lifecycle"].lower() for word in ("pending", "blocked"))]
        if pending:
            issue(report, "warning", "pending_data_lifecycle", "Recorded pending/blocked dispositions need owner follow-up; retention is not cleanup acceptance.", pending)
        indexes = ledger.get("indexes")
        if not isinstance(indexes, dict):
            raise ValueError("indexes must discover archives, duplicates and worktrees")
        for name in ("archives", "duplicates", "worktrees"):
            indexed_path(root, indexes.get(name))
        if indexes["archives"] != "data/archives/README.md":
            raise ValueError("archives discovery must use data/archives/README.md")
        duplicate_index = json.loads(local_file(root, indexes["duplicates"]))
        if not isinstance(duplicate_index, dict) or duplicate_index.get("schema") != 1:
            raise ValueError("Duplicate discovery index needs schema=1 (payload verification is separate)")
        summary["indexes"] = indexes
        exclusions = ledger.get("scan_exclusions", [])
        if not isinstance(exclusions, list):
            raise ValueError("scan_exclusions must be a list")
        for entry in exclusions:
            if not isinstance(entry, dict) or not isinstance(entry.get("purpose"), str) or not entry["purpose"].strip():
                raise ValueError("Each frozen scan exclusion needs a purpose and receipt")
            path = indexed_path(root, entry.get("path"), directory=True)
            if len(path.parts) < 3 or path.parts[0] != "data" or path.parts[1] not in DATA_DIRECTORIES or "__deprecated" in path.parts:
                raise ValueError("Frozen scan exclusions must be below canonical data domains: " + str(path))
            if path.parts[1] in {"exports", "investigations"} and len(path.parts) < 4:
                raise ValueError("Frozen exclusions must not hide a whole active export/investigation topic: " + str(path))
            indexed_path(root, entry.get("reference"))
            summary["scan_exclusions"].append(dict(path=str(path), purpose=entry["purpose"], reference=entry["reference"]))
        mappings = ledger.get("path_migrations", [])
        if not isinstance(mappings, list):
            raise ValueError("path_migrations must be a list")
        for entry in mappings:
            if not isinstance(entry, dict):
                raise ValueError("Path migration must be an object")
            source = entry.get("source")
            if not isinstance(source, str) or Path(source).is_absolute() or str(relative(root, source)) != source or Path(source).parent != Path("data") or Path(source).name in DATA_DIRECTORIES:
                raise ValueError("Path migration source must name a former direct data topic")
            target = indexed_path(root, entry.get("target"), directory=True)
            if target.parent != Path("data/investigations"):
                raise ValueError("Former direct data topics must map to data/investigations/<topic>")
            if (root / source).exists() or (root / source).is_symlink():
                issue(report, "error", "legacy_data_topic", "Former direct data topic has recurred; use its mapped target.", [source + " -> " + str(target)])
        summary["path_migrations"] = mappings
        return ledger
    except (OSError, ValueError, TypeError, AttributeError) as exc:
        issue(report, "error", "invalid_data_lifecycle_index", str(exc), [str(DATA_LIFECYCLE)])
        return None


def registered_worktrees(root):
    paths = [Path(os.fsdecode(value[len(b"worktree "):])) for value in git(root, "worktree", "list", "--porcelain", "-z").split(b"\0")
             if value.startswith(b"worktree ")]
    return sorted(path for path in paths if path != root)


def check_worktree_lifecycle(root, ledger, registered, report):
    """The dedicated index is required even for externally registered worktrees."""
    summary = report["worktree_lifecycle"] = dict(registered=[str(path) for path in registered],
        active_registered=[], retired_admin_retained=[], orphan_directories=[], unindexed=[])
    directory = root / "data/worktrees"
    if directory.is_dir() and not directory.is_symlink():
        orphan = sorted(str(path.relative_to(root)) for path in directory.iterdir()
                        if path.name != ".DS_Store" and (path.is_dir() or path.is_symlink()) and path not in registered)
        summary["orphan_directories"] = orphan
        if orphan:
            issue(report, "error", "orphan_worktree_directory", "A data/worktrees child has no Git registration; resolve its source/recovery identity using supported Git lifecycle operations.", orphan)
    if ledger is None:
        return
    name = ledger["indexes"]["worktrees"]
    try:
        index = json.loads(local_file(root, name))
        if not isinstance(index, dict) or index.get("schema") != 1 or not isinstance(index.get("worktrees"), list):
            raise ValueError("Worktree lifecycle index needs schema=1 and worktrees list")
        entries, pending = {}, []
        for entry in index["worktrees"]:
            if not isinstance(entry, dict) or not isinstance(entry.get("path"), str) or not entry["path"]:
                raise ValueError("Worktree entry needs path")
            path = Path(entry["path"])
            if not path.is_absolute():
                path = root / relative(root, path)
            if ".." in path.parts or path in entries:
                raise ValueError("Invalid/duplicate worktree path: " + str(path))
            for field in ("purpose", "owner", "lifecycle"):
                if not isinstance(entry.get(field), str) or not entry[field].strip():
                    raise ValueError("Worktree needs " + field + ": " + str(path))
            identity = entry.get("source_identity")
            if not ((isinstance(identity, str) and identity.strip()) or (isinstance(identity, dict) and identity)):
                if not isinstance(entry.get("head"), str) or not re.fullmatch(r"[0-9a-f]{40,64}", entry["head"]) or "branch" not in entry:
                    raise ValueError("Worktree needs source_identity or exact head/branch: " + str(path))
            indexed_path(root, entry.get("recovery"))
            references = entry.get("references")
            if not isinstance(references, list) or not references:
                raise ValueError("Worktree needs discoverable references: " + str(path))
            for reference in references:
                indexed_path(root, reference)
            entries[path] = entry
            retired_admin = "retired" in entry["lifecycle"].lower() and "admin_retained" in entry["lifecycle"].lower()
            if retired_admin:
                summary["retired_admin_retained"].append(str(path))
            elif path in registered:
                summary["active_registered"].append(str(path))
            if path in registered and (entry["lifecycle"].lower() == "frozen" or any(word in entry["lifecycle"].lower() for word in ("pending", "blocked"))):
                pending.append(str(path))
        missing = sorted(str(path) for path in registered if path not in entries)
        summary.update(index=name, unindexed=missing, indexed=len(entries))
        summary["active_registered"].sort()
        summary["retired_admin_retained"].sort()
        if missing:
            issue(report, "error", "unindexed_worktree", "Every registered worktree requires a discoverable owner, source/recovery identity and lifecycle decision.", missing)
        if pending:
            issue(report, "warning", "pending_worktree_disposition", "Worktrees retained with pending/blocked disposition remain an explicit lifecycle gate.", pending)
    except (OSError, ValueError, TypeError, AttributeError) as exc:
        issue(report, "error", "invalid_worktree_lifecycle_index", str(exc), [name])


def check_deprecated_boundaries(root, args, ledger, registered, report):
    """Bounded metadata walk of active data; never follows links or reads payloads."""
    excluded = {path for path in registered if path.is_relative_to(root / "data")}
    if ledger:
        excluded.update(root / entry["path"] for entry in ledger.get("scan_exclusions", []))
    summary = report["deprecated_boundaries"] = dict(canonical="__deprecated/<batch>", nested=[],
        skipped_roots=sorted(str(path.relative_to(root)) for path in excluded), directories=0, entries=0, complete=True,
        scope="Active canonical data directories only; symlinks, registered worktree source trees and indexed frozen restoration/source objects are not traversed. Root __deprecated contents are not active data.")
    pending, iterators = [root / "data"], []
    deadline = time.monotonic() + args.max_seconds
    try:
        while pending or iterators:
            if summary["entries"] >= args.max_entries or time.monotonic() > deadline:
                summary["complete"] = False
                break
            if pending:
                path = pending.pop()
            else:
                try:
                    entry = next(iterators[-1])
                except StopIteration:
                    iterators.pop().close()
                    continue
                summary["entries"] += 1
                is_directory = entry.is_dir(follow_symlinks=False)
                if entry.name == "__deprecated" and is_directory:
                    summary["nested"].append(str(Path(entry.path).relative_to(root)))
                if not is_directory:
                    continue
                path = Path(entry.path)
            if path in excluded or path.name == "__deprecated" or path.is_symlink():
                continue
            summary["directories"] += 1
            iterators.append(os.scandir(path))
    except OSError as exc:
        summary["complete"] = False
        issue(report, "error", "data_structure_scan_failed", str(exc))
    finally:
        for iterator in iterators:
            iterator.close()
    summary["nested"].sort()
    if summary["nested"]:
        issue(report, "error", "nested_deprecated_boundary", "Only the root __deprecated/<batch> boundary is disposable. Preserve valuable recovery inputs before reconciling nested boundaries.", summary["nested"])
    if not summary["complete"]:
        issue(report, "error", "data_structure_scan_incomplete", "Metadata scan bound reached; nested-boundary coverage is incomplete. Run an explicit complete inventory before structural acceptance.", ["data"])


def task_entries(root, report, pre_build=False):
    tasks = root / CACHE / "tasks"
    names = sorted(path.name for path in tasks.iterdir() if path.name != ".DS_Store") if tasks.is_dir() and not tasks.is_symlink() else []
    entries = {}
    if not (root / LEDGER).exists():
        if names:
            issue(report, "warning" if pre_build else "error", "missing_task_ledger", "Named task caches require task-variants.json.", [str(LEDGER)])
        return entries, names
    try:
        ledger = json.loads(local_file(root, LEDGER, MIB))
        if ledger.get("schema") != 1 or not isinstance(ledger.get("variants"), list):
            raise ValueError("Expected schema=1 and a variants list")
        for entry in ledger["variants"]:
            if not isinstance(entry, dict):
                raise ValueError("Variant entries must be objects")
            name = entry.get("name", "")
            if not isinstance(name, str) or not SLUG.fullmatch(name) or name in entries:
                raise ValueError("Invalid/duplicate task slug: " + str(name))
            if entry.get("status") not in ("active", "completed") or not entry.get("started_at"):
                raise ValueError("Task needs status and started_at: " + name)
            evidence = relative(root, entry.get("evidence", ""))
            if not str(evidence).startswith(("data/investigations/", "data/archives/", "data/build-evidence/")) or not (root / evidence).exists():
                raise ValueError("Missing project task evidence: " + name)
            if entry["status"] == "completed" and (not entry.get("completed_at") or entry.get("disposition") not in ("retained", "moved", "removed")):
                raise ValueError("Completed task needs completed_at and disposition: " + name)
            if name in names and entry.get("disposition") in ("removed", "moved"):
                raise ValueError("Task cache still exists despite its disposition: " + name)
            entries[name] = entry
    except (OSError, ValueError, TypeError, AttributeError) as exc:
        issue(report, "warning" if pre_build else "error", "invalid_task_ledger", str(exc), [str(LEDGER)])
    missing = [str(CACHE / "tasks" / name) for name in names if name not in entries]
    if missing:
        issue(report, "warning" if pre_build else "error", "unregistered_task_cache", "Register task purpose/evidence and record completion before retaining a task cache.", missing)
    return entries, names


def check_scratch(root, value, entries, report):
    try:
        path = relative(root, value)
        allowed = path in (CACHE / "main", CACHE / "dev")
        if not allowed and path.parent == CACHE / "tasks":
            allowed = path.name in entries and entries[path.name]["status"] == "active"
        if not allowed:
            raise ValueError("Use main, dev, or a registered active tasks/<task-slug> cache")
        parent = root
        for part in path.parts:
            parent /= part
            if parent.is_symlink():
                raise ValueError("Scratch path must not use a forwarding symlink")
        report["scratch_path"] = str(path)
    except (ValueError, TypeError) as exc:
        issue(report, "error", "invalid_scratch_path", str(exc), [str(value)])


def tree_usage(root, relative_path, max_entries, max_seconds):
    """Bounded no-follow metadata scan of one project-relative directory tree."""
    relative_path = Path(relative_path)
    if relative_path.is_absolute() or ".." in relative_path.parts or not relative_path.parts:
        raise ValueError("Tree path must be a nonempty project-relative path")
    total = dict(logical_bytes=0, allocated_bytes=0, entries=0, complete=True, present=False)
    path = root
    for part in relative_path.parts:
        path /= part
        try:
            info = path.lstat()
        except FileNotFoundError:
            return total
        if stat.S_ISLNK(info.st_mode):
            raise ValueError("Tree root must not contain a forwarding symlink: " + str(relative_path))
        if path != root / relative_path and not stat.S_ISDIR(info.st_mode):
            raise ValueError("Tree parent must be a real directory: " + str(path.relative_to(root)))
    if not stat.S_ISDIR(info.st_mode):
        raise ValueError("Tree root must be a real directory: " + str(relative_path))
    tree = path
    total["present"] = True
    seen, pending, iterators = set(), [tree], []
    deadline = time.monotonic() + max_seconds
    try:
        while pending or iterators:
            # Check before asking a directory iterator for its next child.
            if total["entries"] >= max_entries or time.monotonic() > deadline:
                total["complete"] = False
                break
            if pending:
                path = pending.pop()
            else:
                try:
                    path = Path(next(iterators[-1]).path)
                except StopIteration:
                    iterators.pop().close()
                    continue
            info = path.lstat()
            total["entries"] += 1
            key = info.st_dev, info.st_ino
            if key in seen:
                continue
            seen.add(key)
            total["logical_bytes"] += info.st_size
            total["allocated_bytes"] += info.st_blocks * 512
            if stat.S_ISDIR(info.st_mode):
                iterators.append(os.scandir(path))
    finally:
        for iterator in iterators:
            iterator.close()
    return total


def cache_usage(root, max_entries, max_seconds):
    """Bounded metadata scan. Aliases/hardlinks are charged once; links are not followed."""
    return tree_usage(root, CACHE, max_entries, max_seconds)


def check_git_ai_usage(root, args, report):
    """Review .git/ai size without opening payloads or treating size as cleanup authority."""
    path = Path(".git/ai")
    try:
        git_admin = root / ".git"
        try:
            git_info = git_admin.lstat()
        except FileNotFoundError:
            git_info = None
        if git_info is not None and stat.S_ISREG(git_info.st_mode):
            report["git_ai_footprint"] = dict(
                path=str(path), present=False, logical_bytes=0, allocated_bytes=0,
                entries=0, complete=True, review_ceiling_bytes=int(args.max_gitai_gib * GIB),
                allocation_method="sum of lstat st_blocks * 512; hard-linked inodes counted once",
                physical_space_note="APFS clone/shared physical blocks are not measured; this is a metadata estimate.",
                scope_note=".git is a regular Git worktree pointer; the shared common Git directory is not followed.")
            return
        usage = tree_usage(root, path, args.max_entries, args.max_seconds)
        report["git_ai_footprint"] = dict(
            path=str(path), present=usage["present"], logical_bytes=usage["logical_bytes"],
            allocated_bytes=usage["allocated_bytes"], entries=usage["entries"],
            complete=usage["complete"], review_ceiling_bytes=int(args.max_gitai_gib * GIB),
            allocation_method="sum of lstat st_blocks * 512; hard-linked inodes counted once",
            physical_space_note="APFS clone/shared physical blocks are not measured; this is a metadata estimate.",
            scope_note="Only the project's literal .git/ai path is scanned; external/common Git directories are not followed.")
        if not usage["complete"]:
            issue(report, "error", "gitai_scan_incomplete",
                  "The .git/ai metadata walk hit its entry/time bound; its footprint is only a lower bound.", [str(path)])
        if usage["logical_bytes"] > args.max_gitai_gib * GIB:
            issue(report, "warning", "gitai_storage_review",
                  ".git/ai logical size exceeds the review ceiling; review ownership and retention. No cleanup is performed.", [str(path)])
    except (OSError, ValueError) as exc:
        report["git_ai_footprint"] = dict(path=str(path), present=False, logical_bytes=0,
            allocated_bytes=0, entries=0, complete=False, review_ceiling_bytes=int(args.max_gitai_gib * GIB),
            allocation_method="sum of lstat st_blocks * 512; hard-linked inodes counted once",
            physical_space_note="APFS clone/shared physical blocks are not measured; this is a metadata estimate.",
            scope_note="Only the project's literal .git/ai path is scanned; external/common Git directories are not followed.")
        issue(report, "error", "gitai_scan_failed", str(exc), [str(path)])


def check_legacy(root, report):
    legacy = root / CACHE / "legacy"
    names = sorted(path.name for path in legacy.iterdir() if path.name != ".DS_Store") if legacy.is_dir() and not legacy.is_symlink() else []
    report["legacy_variants"] = names
    if not names:
        return
    try:
        ledger = json.loads(local_file(root, LEDGER, MIB))
        entries = ledger.get("legacy_variants")
        if not isinstance(entries, list):
            raise ValueError("Retained legacy caches need a legacy_variants list in task-variants.json")
        indexed = set()
        for entry in entries:
            name = entry.get("name")
            if not isinstance(name, str) or not SLUG.fullmatch(name) or name in indexed:
                raise ValueError("Invalid/duplicate legacy name: " + str(name))
            evidence = relative(root, entry.get("evidence", ""))
            if not str(evidence).startswith(("data/investigations/", "data/archives/", "data/build-evidence/")) or not (root / evidence).exists():
                raise ValueError("Legacy cache needs a closed evidence/index entry: " + name)
            indexed.add(name)
        missing = [str(CACHE / "legacy" / name) for name in names if name not in indexed]
        if missing:
            issue(report, "error", "unindexed_legacy_cache", "Legacy payloads require a closed evidence/index ledger entry; use tasks/<slug> for new work.", missing)
    except (OSError, ValueError, TypeError, AttributeError) as exc:
        issue(report, "error", "invalid_legacy_ledger", str(exc), [str(LEDGER)])


def check_cache(root, args, report):
    cache = root / CACHE
    parent = root
    for part in CACHE.parts:
        parent /= part
        if parent.is_symlink():
            issue(report, "error", "cache_scan_failed", "Cache root must not contain a forwarding symlink.", [str(parent.relative_to(root))])
            return
    for name in ("main", "dev", "tasks", "legacy"):
        path = cache / name
        if path.is_symlink() or (path.exists() and not path.is_dir()):
            issue(report, "error", "invalid_cache_variant", "Canonical variants must be real directories, without forwarding symlinks.", [str(CACHE / name)])
    for group in ("tasks", "legacy"):
        directory = cache / group
        if directory.is_dir() and not directory.is_symlink():
            invalid = [str(CACHE / group / path.name) for path in directory.iterdir()
                       if path.name != ".DS_Store" and (path.is_symlink() or not path.is_dir())]
            if invalid:
                issue(report, "error", "invalid_cache_variant", "Task/legacy variants must be real directories, without forwarding symlinks.", invalid)
    entries, names = task_entries(root, report, pre_build=args.pre_build)
    check_legacy(root, report)
    active = sorted(name for name, entry in entries.items() if entry["status"] == "active")
    report["task_variants"] = dict(present=names, active=active,
        completed=sorted(name for name, entry in entries.items() if entry["status"] == "completed"),
        leases=[dict(name=name, cache_present=name in names, started_at=entries[name].get("started_at"),
                     owner=entries[name].get("owner"), source_identity=entries[name].get("source_identity"),
                     max_new_bytes=entries[name].get("max_new_bytes"),
                     storage_budget_note=entries[name].get("storage_budget_note")) for name in active])
    if args.scratch_path:
        check_scratch(root, args.scratch_path, entries, report)
    if cache.is_dir():
        unexpected = sorted(str(CACHE / path.name) for path in cache.iterdir() if path.name not in {"main", "dev", "tasks", "legacy", "task-variants.json", ".DS_Store"})
        if unexpected:
            issue(report, "error", "unexpected_cache_variant", "Only main/dev, indexed legacy payloads and named tasks belong in the SwiftPM root.", unexpected)
    try:
        usage = cache_usage(root, args.max_entries, args.max_seconds)
        report["cache_usage"] = usage
        report["cache_review_ceiling_bytes"] = args.max_cache_gib * GIB
        if usage["allocated_bytes"] > args.max_cache_gib * GIB:
            issue(report, "warning", "excessive_cache_usage", "Cache usage exceeds the review ceiling; inspect evidence and ownership before any move or cleanup.", [str(CACHE)])
        if not usage["complete"]:
            issue(report, "error", "cache_scan_incomplete", "Metadata scan bound reached; usage is a lower bound. Use storage_preflight.py for an explicit complete inventory before accepting storage coverage.", [str(CACHE)])
    except (OSError, ValueError) as exc:
        issue(report, "error", "cache_scan_failed", str(exc), [str(CACHE)])


def git(root, *arguments, input=None):
    env = os.environ.copy()
    env["GIT_OPTIONAL_LOCKS"] = "0"
    return subprocess.run([GIT, "-C", str(root), *arguments], input=input, stdout=subprocess.PIPE,
                          stderr=subprocess.PIPE, check=True, timeout=20, env=env).stdout


def check_staged(root, args, report):
    """Inspect the index's blob IDs/sizes, without staging or reading file contents."""
    report["staged_limits"] = dict(per_file_bytes=args.max_staged_file_mib * MIB,
                                   total_bytes=args.max_staged_total_mib * MIB)
    raw = git(root, "diff", "--cached", "--raw", "--no-abbrev", "--no-renames", "--no-ext-diff", "--no-textconv", "--diff-filter=ACMT", "-z").split(b"\0")
    objects, paths = [], []
    for position in range(0, len(raw) - 1, 2):
        header, path = raw[position], raw[position + 1]
        if not header:
            continue
        fields = header.split()
        objects.append(fields[3])
        paths.append(os.fsdecode(path))
    if not objects:
        report["staged_additions"] = dict(files=0, bytes=0, oversized=[])
        return
    sizes = git(root, "cat-file", "--batch-check=%(objectsize)", input=b"\n".join(objects) + b"\n").splitlines()
    records = [dict(path=path, bytes=int(size)) for path, size in zip(paths, sizes)]
    oversized = [row for row in records if row["bytes"] > args.max_staged_file_mib * MIB]
    total = sum(row["bytes"] for row in records)
    report["staged_additions"] = dict(files=len(records), bytes=total, oversized=oversized)
    if oversized:
        issue(report, "error", "oversized_staged_file", "A staged blob exceeds the per-file limit; review whether it belongs in Git.", [row["path"] for row in oversized])
    if total > args.max_staged_total_mib * MIB:
        issue(report, "error", "oversized_staged_batch", "Staged additions exceed the batch size limit; use an indexed archive for large evidence.", paths)
    generated = [path for path in paths if path.startswith("data/build-cache/") or path.endswith(COMPILER_SUFFIXES) or ".app/" in path]
    if generated:
        issue(report, "error", "staged_build_output", "Generated compiler/cache/App outputs should not enter Git.", generated)


def markdown_targets(content):
    fence = False
    for number, line in enumerate(content.splitlines(), 1):
        if line.lstrip().startswith(("```", "~~~")):
            fence = not fence
        if not fence:
            for match in LINK.finditer(line):
                yield number, match.group(1).strip("<>")


def check_links(root, documents, report):
    broken, checked = [], 0
    for document in documents:
        try:
            content = local_file(root, document).decode("utf-8")
        except (OSError, ValueError, UnicodeError) as exc:
            issue(report, "error", "current_document_unreadable", str(exc), [str(document)])
            continue
        for line, target in markdown_targets(content):
            parsed = urlsplit(target)
            if parsed.scheme or parsed.netloc or not parsed.path or parsed.path.startswith("/"):
                continue
            path = Path(os.path.abspath(root / Path(document).parent / unquote(parsed.path)))
            try:
                path.relative_to(root)
            except ValueError:
                continue  # External archive roots have their own restore verification.
            checked += 1
            if not exists_without_symlinks(root, path):
                broken.append(dict(document=str(document), line=line, target=target))
    report["current_links"] = dict(checked=checked, broken=broken, documents=list(documents), scope="Explicit Markdown links in current entrance files; no recursive historical/snapshot/worktree scan.")
    if broken:
        issue(report, "error", "broken_current_link", "Current internal Markdown links need a valid target.", [f"{row['document']}:{row['line']} -> {row['target']}" for row in broken])


def exists_without_symlinks(root, path):
    """Check an in-project path with lstat at every component; never traverse links."""
    try:
        rel = path.relative_to(root)
    except ValueError:
        return False
    current = root
    try:
        for part in rel.parts:
            current /= part
            info = current.lstat()
            if stat.S_ISLNK(info.st_mode):
                return False
        return True
    except OSError:
        return False


def check_archives(root, report):
    directory = root / "data/archives"
    topics = sorted(path.name for path in directory.iterdir() if path.is_dir() and not path.is_symlink()) if directory.is_dir() else []
    try:
        content = local_file(root, "data/archives/README.md").decode("utf-8")
    except (OSError, ValueError, UnicodeError):
        issue(report, "error", "missing_archive_index", "data/archives/README.md must name archive topics and their restore entry points.", ["data/archives/README.md"])
        return
    indexed = set()
    for _, target in markdown_targets(content):
        parsed = urlsplit(target)
        if parsed.scheme or parsed.netloc or not parsed.path or parsed.path.startswith("/"):
            continue
        path = Path(os.path.abspath(directory / unquote(parsed.path)))
        try:
            location = path.relative_to(directory)
        except ValueError:
            continue
        if location.parts and exists_without_symlinks(root, path):
            indexed.add(location.parts[0])
    undiscoverable = [name for name in topics if name not in indexed]
    report["archives"] = dict(topics=topics, unindexed=undiscoverable)
    if undiscoverable:
        issue(report, "warning", "unindexed_archive", "Archive topics need a discoverable entry in data/archives/README.md.", ["data/archives/" + name for name in undiscoverable])
    check_archive_restore_recipes(root, directory, content, report)


def check_archive_restore_recipes(root, directory, archive_index, report):
    """Parse only named archive restore helpers; never execute or descend into payloads."""
    summary = dict(checked_count=0, checked_paths=[], errors=[], complete=True,
                   scope="Topic-level restore*.py/preserve*.py and recovery-recipes/*.py linked by the current archive index/topic README; AST syntax only.")
    report["restore_recipes"] = summary
    candidates, current_readmes, current_topics = set(), set(), set()
    entries_seen = 0
    total_bytes = RESTORE_RECIPE_MAX_BYTES

    def incomplete(path, reason):
        summary["complete"] = False
        summary["errors"].append(dict(path=str(path), error=reason))

    def relative_target(base, target):
        parsed = urlsplit(target)
        if parsed.scheme or parsed.netloc or not parsed.path or parsed.path.startswith("/"):
            return None
        resolved = Path(os.path.abspath(base / unquote(parsed.path)))
        try:
            return resolved.relative_to(root)
        except ValueError:
            return None

    # Topic-level named helpers are the recurring small restoration entrypoints.
    topic_dirs = []
    try:
        if directory.is_symlink():
            raise ValueError("refused symlink archive root")
        with os.scandir(directory) as topics:
            for item in topics:
                entries_seen += 1
                if entries_seen > RESTORE_RECIPE_MAX_ENTRIES:
                    incomplete("data/archives", "archive recipe directory-entry budget reached")
                    break
                if item.is_dir(follow_symlinks=False):
                    topic_dirs.append(directory / item.name)
        topic_dirs.sort(key=lambda path: path.name)
    except OSError as exc:
        incomplete("data/archives", str(exc))
    except ValueError as exc:
        incomplete("data/archives", str(exc))
    for topic in topic_dirs:
        if entries_seen >= RESTORE_RECIPE_MAX_ENTRIES:
            incomplete(topic.relative_to(root), "archive recipe directory-entry budget reached")
            break
        try:
            with os.scandir(topic) as children:
                for child in children:
                    entries_seen += 1
                    if entries_seen > RESTORE_RECIPE_MAX_ENTRIES:
                        incomplete(topic.relative_to(root), "archive recipe directory-entry budget reached")
                        break
                    if not (child.name.startswith(("restore", "preserve")) and child.name.endswith(".py")):
                        continue
                    rel = Path("data/archives") / topic.name / child.name
                    if child.is_symlink():
                        incomplete(rel, "refused symlink restore entrypoint")
                    elif child.is_file(follow_symlinks=False):
                        candidates.add(str(rel))
        except OSError as exc:
            incomplete(topic.relative_to(root), str(exc))
        if entries_seen > RESTORE_RECIPE_MAX_ENTRIES:
            break

    # Current archive entries link to topic READMEs. Only explicit recipe links in
    # those READMEs make a recovery-recipes helper current.
    for _, target in markdown_targets(archive_index):
        rel = relative_target(directory, target)
        if rel and len(rel.parts) >= 3 and rel.parts[0:2] == ("data", "archives"):
            topic_path = directory / rel.parts[2]
            if topic_path.is_dir() and not topic_path.is_symlink():
                current_topics.add(rel.parts[2])
            if len(rel.parts) == 3 and rel.name.lower() == "readme.md":
                current_readmes.add(str(rel))
    current_readmes.update("data/archives/" + topic + "/README.md" for topic in current_topics)
    for name in sorted(current_readmes):
        try:
            payload = local_file(root, name, min(4 * MIB, total_bytes))
            total_bytes -= len(payload)
            text = payload.decode("utf-8")
        except FileNotFoundError:
            continue
        except (OSError, ValueError, UnicodeError) as exc:
            incomplete(name, "current archive README unavailable: " + str(exc))
            continue
        for _, target in markdown_targets(text):
            rel = relative_target(root / Path(name).parent, target)
            if (rel and len(rel.parts) == 5 and rel.parts[0:2] == ("data", "archives")
                    and rel.parts[3] == "recovery-recipes" and rel.suffix == ".py"):
                candidates.add(str(rel))

    ordered = sorted(candidates)
    if len(ordered) > RESTORE_RECIPE_MAX_FILES:
        for name in ordered[RESTORE_RECIPE_MAX_FILES:]:
            incomplete(name, "restore recipe file-count budget reached")
        ordered = ordered[:RESTORE_RECIPE_MAX_FILES]
    for name in ordered:
        try:
            payload = local_file(root, name, RESTORE_RECIPE_MAX_FILE_BYTES)
            if len(payload) > total_bytes:
                incomplete(name, "restore recipe total-byte budget reached")
                continue
            total_bytes -= len(payload)
            summary["checked_paths"].append(name)
            summary["checked_count"] += 1
            ast.parse(payload.decode("utf-8"), filename=name)
        except SyntaxError as exc:
            error = dict(path=name, error=f"syntax error at line {exc.lineno}: {exc.msg}")
            summary["errors"].append(error)
            issue(report, "error", "invalid_archive_restore_recipe", "A current archive restore recipe has invalid Python syntax.", [name])
        except (OSError, ValueError, UnicodeError) as exc:
            incomplete(name, str(exc))
    if not summary["complete"]:
        issue(report, "error", "archive_restore_recipe_scan_incomplete",
              "The bounded archive restore recipe scan could not fully inspect its scoped candidates.",
              [row["path"] for row in summary["errors"] if "syntax" not in row.get("error", "")])


def duplicate_manifests(root, values, report):
    """Hash only explicit current manifests, including those linked by current indexes."""
    candidates = set(values)
    for document in ("data/README.md", "data/archives/README.md"):
        try:
            content = local_file(root, document).decode("utf-8")
        except (OSError, ValueError, UnicodeError):
            continue
        for _, target in markdown_targets(content):
            parsed = urlsplit(target)
            if not parsed.scheme and "manifest" in Path(parsed.path).name.lower():
                path = Path(os.path.abspath(root / Path(document).parent / unquote(parsed.path)))
                try:
                    candidates.add(str(path.relative_to(root)))
                except ValueError:
                    pass
    groups, checked, skipped, budget = defaultdict(list), [], [], 64 * MIB
    for name in sorted(candidates):
        try:
            size = (root / relative(root, name)).lstat().st_size
            if size > budget:
                raise ValueError("Manifest read budget reached")
            payload = local_file(root, name, 16 * MIB)
            budget -= len(payload)
            groups[(len(payload), hashlib.sha256(payload).hexdigest())].append(name)
            checked.append(name)
        except (OSError, ValueError) as exc:
            skipped.append(dict(path=name, reason=str(exc)))
    duplicates = [dict(bytes=size, paths=names) for (size, _), names in groups.items() if len(names) > 1]
    report["manifests"] = dict(checked=checked, duplicates=duplicates, skipped=skipped, scope="Explicit --manifest paths and manifest links in current data/archive indexes.")
    if duplicates:
        issue(report, "info", "duplicate_manifest", "Identical manifests are reported for review; no file is removed.", [name for group in duplicates for name in group["paths"]])


def run(args):
    root = Path(os.path.abspath(args.project_root))
    report = dict(schema=1, mode="read_only", project_root=str(root), issues=[], git_probe=GIT,
                  observed_at=time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime()))
    filesystem = os.statvfs(root)
    available = filesystem.f_bavail * filesystem.f_frsize
    report.update(available_bytes=available, free_floor_bytes=10 * GIB)
    if available < 10 * GIB:
        issue(report, "error", "free_space_floor", "At least 10 GiB must remain free before another build.")
    check_root(root, report, pre_build=args.pre_build)
    check_data_roots(root, report)
    check_cache(root, args, report)
    if not args.pre_build:
        ledger = check_data_lifecycle(root, report)
        registered = []
        try:
            registered = registered_worktrees(root)
            check_worktree_lifecycle(root, ledger, registered, report)
        except (OSError, ValueError, subprocess.SubprocessError) as exc:
            issue(report, "error", "worktree_probe_failed", str(exc))
        check_deprecated_boundaries(root, args, ledger, registered, report)
        try:
            check_staged(root, args, report)
        except (OSError, ValueError, subprocess.SubprocessError) as exc:
            issue(report, "error", "git_probe_failed", str(exc))
        check_links(root, args.document or CURRENT_DOCUMENTS, report)
        check_archives(root, report)
        duplicate_manifests(root, args.manifest, report)
        check_git_ai_usage(root, args, report)
    report["ok"] = not any(row["level"] == "error" for row in report["issues"])
    return report


def parser():
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("--project-root", default=str(Path(__file__).resolve().parents[2]))
    p.add_argument("--pre-build", action="store_true", help="Check build safety (free space, canonical data/cache paths and selected scratch). Legacy handover/task-ledger findings remain visible as warnings; full lifecycle checks run in the default completion check")
    p.add_argument("--scratch-path", help="Validate main/dev or a registered active temporary cache")
    p.add_argument("--document", action="append", help="Override current entrance Markdown files; repeat")
    p.add_argument("--manifest", action="append", default=[], help="Explicit relative manifest to check for duplicates; repeat")
    p.add_argument("--max-cache-gib", type=int, default=4, help="SwiftPM cache usage review ceiling; warning only")
    p.add_argument("--max-gitai-gib", type=float, default=1.0, help=".git/ai logical-size review ceiling; warning only")
    p.add_argument("--max-staged-file-mib", type=int, default=10)
    p.add_argument("--max-staged-total-mib", type=int, default=50)
    p.add_argument("--max-entries", type=int, default=1500000)
    p.add_argument("--max-seconds", type=float, default=45)
    return p


def main():
    p = parser()
    args = p.parse_args()
    if (min(args.max_cache_gib, args.max_gitai_gib, args.max_staged_file_mib, args.max_staged_total_mib,
            args.max_entries, args.max_seconds) <= 0 or not math.isfinite(args.max_gitai_gib)):
        p.error("Limits must be positive")
    try:
        result = run(args)
        print(json.dumps(result, indent=2, sort_keys=True))
        return 0 if result["ok"] else 1
    except (OSError, ValueError) as exc:
        print(json.dumps(dict(ok=False, mode="read_only", error=str(exc))))
        return 1


if __name__ == "__main__":
    sys.exit(main())
