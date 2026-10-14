#!/usr/bin/env python3
"""Read-only checks for BalloonSpace's current storage layout; never cleans files."""

import argparse
from collections import defaultdict
import hashlib
import json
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
GIT = "/usr/bin/git"  # Bypass the GitAI wrapper for these metadata-only probes.
CURRENT_DOCUMENTS = (
    "README.md", "CLAUDE.md", "PROJECT_LAYOUT.md", "PROJECT_MAP.md", "PROJECT_STATUS.md",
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


def check_root(root, report):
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
        issue(report, "error", "orphan_root_output", "Task outputs need a topic directory and index instead of the project root.", outputs)


def task_entries(root, report):
    tasks = root / CACHE / "tasks"
    names = sorted(path.name for path in tasks.iterdir() if path.name != ".DS_Store") if tasks.is_dir() and not tasks.is_symlink() else []
    entries = {}
    if not (root / LEDGER).exists():
        if names:
            issue(report, "error", "missing_task_ledger", "Named task caches require task-variants.json.", [str(LEDGER)])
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
        issue(report, "error", "invalid_task_ledger", str(exc), [str(LEDGER)])
    missing = [str(CACHE / "tasks" / name) for name in names if name not in entries]
    if missing:
        issue(report, "error", "unregistered_task_cache", "Register task purpose/evidence and record completion before retaining a task cache.", missing)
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


def cache_usage(root, max_entries, max_seconds):
    """Bounded metadata scan. Aliases/hardlinks are charged once; links are not followed."""
    cache = root / CACHE
    total = dict(logical_bytes=0, allocated_bytes=0, entries=0, complete=True)
    if not cache.exists():
        return total
    parent = root
    for part in CACHE.parts:
        parent /= part
        if parent.is_symlink():
            raise ValueError("Cache root must not contain a forwarding symlink")
    seen, pending, iterators = set(), [cache], []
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
    entries, names = task_entries(root, report)
    check_legacy(root, report)
    report["task_variants"] = dict(present=names, active=sorted(name for name, entry in entries.items() if entry["status"] == "active"), completed=sorted(name for name, entry in entries.items() if entry["status"] == "completed"))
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
            issue(report, "warning", "cache_scan_incomplete", "Metadata scan bound reached; usage is a lower bound. Use storage_preflight.py for an explicit complete inventory.", [str(CACHE)])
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
            if not path.exists():
                broken.append(dict(document=str(document), line=line, target=target))
    report["current_links"] = dict(checked=checked, broken=broken, documents=list(documents), scope="Explicit Markdown links in current entrance files; no recursive historical/snapshot/worktree scan.")
    if broken:
        issue(report, "error", "broken_current_link", "Current internal Markdown links need a valid target.", [f"{row['document']}:{row['line']} -> {row['target']}" for row in broken])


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
        if location.parts and path.exists():
            indexed.add(location.parts[0])
    undiscoverable = [name for name in topics if name not in indexed]
    report["archives"] = dict(topics=topics, unindexed=undiscoverable)
    if undiscoverable:
        issue(report, "warning", "unindexed_archive", "Archive topics need a discoverable entry in data/archives/README.md.", ["data/archives/" + name for name in undiscoverable])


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
    check_root(root, report)
    check_cache(root, args, report)
    if not args.pre_build:
        try:
            check_staged(root, args, report)
        except (OSError, ValueError, subprocess.SubprocessError) as exc:
            issue(report, "error", "git_probe_failed", str(exc))
        check_links(root, args.document or CURRENT_DOCUMENTS, report)
        check_archives(root, report)
        duplicate_manifests(root, args.manifest, report)
    report["ok"] = not any(row["level"] == "error" for row in report["issues"])
    return report


def parser():
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("--project-root", default=str(Path(__file__).resolve().parents[2]))
    p.add_argument("--pre-build", action="store_true", help="Only check layout, cache/task paths and free space")
    p.add_argument("--scratch-path", help="Validate main/dev or a registered active temporary cache")
    p.add_argument("--document", action="append", help="Override current entrance Markdown files; repeat")
    p.add_argument("--manifest", action="append", default=[], help="Explicit relative manifest to check for duplicates; repeat")
    p.add_argument("--max-cache-gib", type=int, default=40, help="Cache usage review ceiling; warning only")
    p.add_argument("--max-staged-file-mib", type=int, default=10)
    p.add_argument("--max-staged-total-mib", type=int, default=50)
    p.add_argument("--max-entries", type=int, default=250000)
    p.add_argument("--max-seconds", type=float, default=10)
    return p


def main():
    p = parser()
    args = p.parse_args()
    if min(args.max_cache_gib, args.max_staged_file_mib, args.max_staged_total_mib, args.max_entries, args.max_seconds) <= 0:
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
