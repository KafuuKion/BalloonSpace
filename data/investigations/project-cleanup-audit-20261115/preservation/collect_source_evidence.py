#!/usr/bin/env python3
"""Select source, conditions and short conclusions from the existing audit scans.

Default mode is a read-only metadata dry-run.  --collect writes content-addressed
copies and manifests under this topic's preservation directory; it never changes
or removes a source path.  Git status is taken from the audit receipts, not by
running Git against the live workspace.
"""
from __future__ import annotations

import argparse
import csv
import datetime as dt
import gzip
import hashlib
import io
import json
import lzma
import os
import plistlib
import re
import shutil
import sqlite3
import stat
import sys
import tarfile
import time
import uuid
import zipfile
from pathlib import Path
from typing import Any, BinaryIO, Iterable


SCRIPT = Path(__file__).resolve()
PRESERVATION = SCRIPT.parent
AUDIT = PRESERVATION.parent
REPO = AUDIT.parents[2]
POOL = PRESERVATION / "pool" / "sha256"
SCAN_NAMES = (
    "project-scan.ndjson",
    "external-scan.ndjson",
    "external-extra-scan.ndjson",
    "external-supplement-scan.ndjson",
    "codex-additional-scan.ndjson",
)
WORKTREE_REVIEW = AUDIT / "worktrees-review.json"
CODEX_GIT_REVIEW = AUDIT / "codex-carrier-git-review.json"
REVIEW_BATCHES = AUDIT / "review-batches.csv"
ADDITIONAL_WORKTREES = AUDIT / "codex-additional-worktree-roots.json"
A_GATE_SUMMARY = PRESERVATION / "A-gate-summary.json"
LESSONS_MATRIX = PRESERVATION / "local-experiment-lessons.json"
LEGACY_GIT_POOL = PRESERVATION / "legacy-git" / "pool"
ARCHIVE_SOURCE_POOL = PRESERVATION / "archive-sources" / "pool"
LEGACY_GIT_VERIFICATION = PRESERVATION / "legacy-git" / "verification.json"
PRE_PROMOTION_MANIFEST = PRESERVATION / "pre-promotion-author-inputs.json"
ACTIVE_RELEASE_MANIFEST = PRESERVATION / "active-release-inputs.json"

SOURCE_EXTS = {
    ".swift", ".h", ".hh", ".m", ".mm", ".c", ".cc", ".cpp", ".metal",
    ".py", ".sh", ".bash", ".zsh", ".rs", ".go", ".js", ".ts", ".jsx",
    ".tsx", ".html", ".css", ".svg",
}
PATCH_EXTS = {".patch", ".diff"}
DOC_EXTS = {".md", ".markdown", ".rst", ".txt"}
CONFIG_EXTS = {
    ".json", ".plist", ".yaml", ".yml", ".toml", ".ini", ".cfg", ".conf",
    ".xml", ".csv", ".tsv", ".jsonl", ".ndjson",
}
ARCHIVE_EXTS = {".zip", ".tar", ".gz", ".xz", ".tgz", ".bz2"}
BINARY_EXTS = {
    ".a", ".app", ".bundle", ".dylib", ".exe", ".framework", ".o", ".pcm",
    ".so", ".dSYM", ".xctest", ".png", ".jpg", ".jpeg", ".heic", ".mov",
    ".mp4", ".psd", ".pdf", ".bin", ".sqlite", ".db",
}
EXCLUDED_DIRS = {
    ".git", ".build", ".module-cache", "modulecache", "modulecache.noindex",
    "vendor", "vendors", "third_party", "third-party", "generatedsources",
    "generated-sources", "discoveredtest", "discoveredtests", "discovered-tests",
    "swift-scratch", "deriveddata", "__pycache__", "node_modules", "build",
    "build-default", "build-trial", "builds", "products", "clang-module-cache",
    "swiftpm-cache", ".tmp",
}
RAW_WORDS = {
    "trajectory", "trajectories", "frames", "frame-trace", "trace", "traces",
    "residual-trace", "raw", "vertices", "stream", "full-results", "samples",
}
REPEATED_RAW_WORDS = {"trajectory", "trajectories", "frames", "frame-trace", "trace", "traces", "residual-trace", "stream", "history"}
INITIAL_WORDS = {
    "initial", "initial-state", "baseline", "counterexample", "start-cp", "seed",
    "fixture", "input", "inputs",
}
CONFIG_WORDS = {
    "config", "configuration", "settings", "parameters", "profile", "profiles",
    "fixture", "fixtures", "input", "inputs", "initial", "baseline", "seed",
    "manifest", "source-pins", "contract", "identity", "receipt", "metadata",
    "checkpoint",
}
SUMMARY_WORDS = {"result", "results", "summary", "final", "report", "receipt", "status", "decision"}
CONDITION_KEY_RE = re.compile(
    r"(condition|seed|geometry|material|mode|solver|profile|frame.?rate|time.?step|\bdt\b|\bfps\b|"
    r"angle|fill|gas|pressure|temperature|energy|mass|radius|height|width|baseline|checkpoint|"
    r"input|source|version|commit|branch|threshold|tolerance|budget|iterations?)",
    re.IGNORECASE,
)
ARRAY_SEQUENCE_RE = re.compile(r"(frame|trajectory|history|trace|residual|sample|stream|position|state)", re.IGNORECASE)
MAX_JSON_INSPECT_BYTES = 64 * 1024 * 1024
MAX_INLINE_SUMMARY_VALUES = 256
MAX_ARRAY_SUMMARY_ITEMS = 100_000
MAX_EXACT_INITIAL_INPUT_BYTES = 128 * 1024 * 1024
PROGRESS_EVERY_FILES = 100
PROGRESS_EVERY_SECONDS = 10.0
MAX_ROWS_PER_PREVIEW = 8


def iso_now() -> str:
    return dt.datetime.now().astimezone().isoformat(timespec="seconds")


def rel_to_repo(path: Path) -> str:
    try:
        return path.relative_to(REPO).as_posix()
    except ValueError:
        return str(path)


def safe_json(path: Path, default: Any = None) -> Any:
    try:
        with path.open("r", encoding="utf-8") as stream:
            return json.load(stream)
    except (OSError, ValueError, UnicodeDecodeError):
        return default


def write_json_atomic(path: Path, value: Any) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    tmp = path.with_name(path.name + f".{uuid.uuid4().hex}.tmp")
    with tmp.open("w", encoding="utf-8") as stream:
        json.dump(value, stream, ensure_ascii=False, indent=2)
        stream.write("\n")
        stream.flush()
        os.fsync(stream.fileno())
    os.replace(tmp, path)


def append_jsonl(stream: BinaryIO, row: dict[str, Any]) -> None:
    stream.write((json.dumps(row, ensure_ascii=False, sort_keys=True) + "\n").encode("utf-8"))
    stream.flush()


def absolute_scan_path(root: str, relative: str) -> str:
    if relative in ("", "."):
        return os.path.normpath(root)
    return os.path.normpath(os.path.join(root, relative))


def path_parts(path: str) -> list[str]:
    return [part.lower() for part in Path(path).parts]


def path_is_within(path: str, root: str) -> bool:
    return path == root or path.startswith(root.rstrip(os.sep) + os.sep)


def exact_paths_from_review() -> tuple[set[str], set[str], list[dict[str, Any]]]:
    required: set[str] = set()
    lesson_refs: set[str] = set()
    absent: list[dict[str, Any]] = []

    def canonical(value: Any, source: str) -> None:
        if not isinstance(value, str):
            return
        raw = value.split("#", 1)[0]
        if not raw or raw.startswith(("decision ", "1.2.", "the ")):
            return
        path = Path(raw)
        if not path.is_absolute():
            path = REPO / path
        normalized = os.path.normpath(str(path))
        if os.path.isfile(normalized):
            (required if source == "A-gate" else lesson_refs).add(normalized)
        elif "/" in raw or Path(raw).suffix:
            absent.append({"path": normalized, "source": source, "status": "not-found-at-collector-plan-time"})

    gate = safe_json(A_GATE_SUMMARY, {}) or {}
    for path in gate.get("required_small_files", []):
        canonical(path, "A-gate")
    for route in gate.get("supported_invalid_routes", []):
        for path in route.get("must_preserve", []):
            canonical(path, "A-gate")

    lessons = safe_json(LESSONS_MATRIX, {}) or {}
    for route in lessons.get("routes", []):
        for field in ("evidence", "must_preserve", "source_files", "input_files"):
            for item in route.get(field, []) or []:
                canonical(item, "local-experiment-lessons")
    return required, lesson_refs, absent


def load_scope() -> tuple[dict[str, set[str]], dict[str, list[str]], set[str], set[str], list[dict[str, Any]]]:
    roots: dict[str, set[str]] = {}
    source_names: dict[str, list[str]] = {}

    with REVIEW_BATCHES.open("r", encoding="utf-8", newline="") as stream:
        for row in csv.DictReader(stream):
            group = row.get("batch")
            raw = row.get("path", "")
            if group not in {"C", "D"} or not os.path.isabs(raw):
                continue
            root = os.path.normpath(raw)
            roots.setdefault(root, set()).add(group)
            source_names.setdefault(root, []).append("review-batches.csv")

    for raw in safe_json(ADDITIONAL_WORKTREES, []) or []:
        if isinstance(raw, str) and os.path.isabs(raw):
            root = os.path.normpath(raw)
            roots.setdefault(root, set()).add("D")
            source_names.setdefault(root, []).append("codex-additional-worktree-roots.json")

    for name in ("investigations", "exports", "archives", "source-candidates", "build-evidence"):
        root = os.path.normpath(str(REPO / "data" / name))
        roots.setdefault(root, set()).add("E")
        source_names.setdefault(root, []).append("E-approved-data-domain")

    required_paths, lesson_refs, absent_refs = exact_paths_from_review()
    for path in required_paths:
        roots.setdefault(path, set()).add("A-gate-required")
        source_names.setdefault(path, []).append("A-gate-summary.json")
    for path in lesson_refs:
        roots.setdefault(path, set()).add("lesson-evidence")
        source_names.setdefault(path, []).append("local-experiment-lessons.json")
    return roots, source_names, required_paths, lesson_refs, absent_refs


def groups_for_path(path: str, roots: dict[str, set[str]]) -> set[str]:
    result: set[str] = set()
    current = Path(path)
    candidates = [str(current)] + [str(p) for p in current.parents]
    for ancestor in candidates:
        groups = roots.get(ancestor)
        if groups:
            result.update(groups)
    return result


def load_git_status() -> tuple[list[dict[str, Any]], dict[str, dict[str, Any]]]:
    rows: list[dict[str, Any]] = []
    roots: dict[str, dict[str, Any]] = {}
    review = safe_json(WORKTREE_REVIEW, {}) or {}
    for item in review.get("physical_worktrees", []):
        root = os.path.normpath(item.get("path", ""))
        if not root:
            continue
        row = {
            "root": root,
            "head": item.get("head"),
            "branch": item.get("branch"),
            "dirty_counts": item.get("dirty_counts", {}),
            "dirty_paths": item.get("dirty_paths", []),
            "source": "worktrees-review.json",
        }
        roots[root] = row
        for dirty in item.get("dirty_paths", []):
            value = str(dirty)
            status = value[:2].strip() or value[:2]
            rel = value[3:].strip() if len(value) > 3 else ""
            rows.append({"root": root, "path": os.path.normpath(os.path.join(root, rel)) if rel else root, "status": status, "source": row["source"]})

    review = safe_json(CODEX_GIT_REVIEW, {}) or {}
    candidate = review.get("candidate_common", {})
    summary = candidate.get("status_summary", {})
    modified_root = summary.get("modified_worktree")
    if modified_root:
        root = os.path.normpath(modified_root)
        roots.setdefault(root, {"root": root, "head": None, "branch": None, "source": "codex-carrier-git-review.json"})
        for rel in summary.get("modified_tracked_paths", []):
            rows.append({"root": root, "path": os.path.normpath(os.path.join(root, rel)), "status": "M", "source": "codex-carrier-git-review.json"})
        for rel in summary.get("untracked_paths", []):
            rows.append({"root": root, "path": os.path.normpath(os.path.join(root, rel)), "status": "??", "source": "codex-carrier-git-review.json"})
    readback = review.get("readback_common", {})
    readback_root = readback.get("worktree_path")
    if readback_root:
        root = os.path.normpath(readback_root)
        status = readback.get("readback_checkout_status", {})
        roots.setdefault(root, {"root": root, "head": None, "branch": None, "source": "codex-carrier-git-review.json"})
        for rel in status.get("untracked_paths", []):
            rows.append({"root": root, "path": os.path.normpath(os.path.join(root, rel)), "status": "??", "source": "codex-carrier-git-review.json"})

    return rows, roots


def status_for_path(path: str, dirty_rows: list[dict[str, Any]], git_roots: dict[str, dict[str, Any]], dirty_by_path: dict[tuple[str, str], dict[str, Any]] | None = None) -> dict[str, Any]:
    if dirty_by_path is None:
        dirty_by_path = {(item["root"], item["path"]): item for item in dirty_rows}
    current = os.path.normpath(path)
    root = None
    while current:
        if current in git_roots:
            root = current
            break
        parent = os.path.dirname(current)
        if parent == current:
            break
        current = parent
    if root is None:
        return {"state": "not-in-current-Git-status-register", "git_root": None}
    info = git_roots[root]
    dirty = dirty_by_path.get((root, path))
    if dirty:
        return {"state": dirty["status"], "git_root": root, "head": info.get("head"), "branch": info.get("branch"), "status_source": dirty.get("source")}
    return {"state": "no-dirty-entry-in-review" if info.get("dirty_counts") else "clean-or-not-detailed", "git_root": root, "head": info.get("head"), "branch": info.get("branch"), "status_source": info.get("source")}


def load_scan_index(roots: dict[str, set[str]]) -> tuple[sqlite3.Connection, dict[str, Any]]:
    conn = sqlite3.connect(":memory:")
    conn.execute("CREATE TABLE files(path TEXT PRIMARY KEY, scan TEXT, root TEXT, rel TEXT, size INTEGER, allocated INTEGER, mtime_ns INTEGER, device INTEGER, inode INTEGER, mode INTEGER, groups_json TEXT)")
    stats = {"scan_files": [], "records_seen": 0, "scoped_file_records": 0, "duplicate_path_records": 0, "path_metadata_conflicts": 0, "scan_errors": []}
    insert = "INSERT OR IGNORE INTO files VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)"
    for scan_name in SCAN_NAMES:
        scan_path = AUDIT / scan_name
        if not scan_path.is_file():
            stats["scan_errors"].append({"path": str(scan_path), "error": "missing scan file"})
            continue
        stats["scan_files"].append(str(scan_path))
        with scan_path.open("r", encoding="utf-8") as stream:
            for line_no, line in enumerate(stream, 1):
                stats["records_seen"] += 1
                try:
                    row = json.loads(line)
                except json.JSONDecodeError as exc:
                    stats["scan_errors"].append({"path": str(scan_path), "line": line_no, "error": str(exc)})
                    continue
                if row.get("kind") != "file":
                    continue
                path = absolute_scan_path(row.get("root", ""), row.get("path", ""))
                if path == str(AUDIT) or path_is_within(path, str(AUDIT)):
                    continue
                groups = groups_for_path(path, roots)
                if not groups:
                    continue
                stats["scoped_file_records"] += 1
                values = (
                    path, scan_name, row.get("root", ""), row.get("path", ""),
                    int(row.get("logical_bytes", 0)), int(row.get("allocated_bytes", 0)),
                    int(row.get("mtime_ns", 0)), int(row.get("device", 0)),
                    int(row.get("inode", 0)), int(row.get("mode", 0)),
                    json.dumps(sorted(groups)),
                )
                cursor = conn.execute(insert, values)
                if cursor.rowcount == 0:
                    stats["duplicate_path_records"] += 1
                    old = conn.execute("SELECT size, mtime_ns, device, inode FROM files WHERE path=?", (path,)).fetchone()
                    if old and old != (values[4], values[6], values[7], values[8]):
                        stats["path_metadata_conflicts"] += 1
    conn.commit()
    return conn, stats


def add_exact_scope_paths(conn: sqlite3.Connection, required_paths: set[str], lesson_refs: set[str], stats: dict[str, Any]) -> None:
    """Add only named evidence paths absent from the existing scans; never walk their parents."""
    added = 0
    failures: list[dict[str, str]] = []
    existing = {row[0] for row in conn.execute("SELECT path FROM files")}
    exact_groups = [(path, "A-gate-required") for path in required_paths] + [(path, "lesson-evidence") for path in lesson_refs]
    for path, group in exact_groups:
        if path in existing or path == str(AUDIT) or path_is_within(path, str(AUDIT)):
            continue
        try:
            st = os.lstat(path)
        except OSError as exc:
            failures.append({"path": path, "error": str(exc)})
            continue
        if not stat.S_ISREG(st.st_mode):
            failures.append({"path": path, "error": "not a regular file"})
            continue
        conn.execute(
            "INSERT OR IGNORE INTO files VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)",
            (path, "exact-required-path-metadata", str(Path(path).parent), Path(path).name,
             st.st_size, getattr(st, "st_blocks", 0) * 512, st.st_mtime_ns, st.st_dev,
             st.st_ino, st.st_mode, json.dumps([group])),
        )
        existing.add(path)
        added += 1
    conn.commit()
    stats["exact_scope_paths_added"] = added
    stats["exact_scope_path_errors"] = failures


def classify_metadata(path: str, size: int, base_root: str | None = None) -> tuple[str, str]:
    relative = path
    if base_root and path_is_within(path, base_root):
        relative = os.path.relpath(path, base_root)
    parts = path_parts(relative)
    name = Path(path).name.lower()
    stem = Path(path).stem.lower()
    ext = Path(path).suffix.lower()

    if any(part in EXCLUDED_DIRS for part in parts):
        return "excluded", "generated/cache/vendor path component"
    if any(part.endswith(".app") or part.endswith(".xctest") or part.endswith(".dsym") for part in parts):
        return "excluded", "built application or debug product"
    if ext in ARCHIVE_EXTS or name.endswith((".tar.gz", ".tar.xz", ".tar.bz2")):
        return "archive", "member-level review required; carrier itself is not copied"
    if ext in BINARY_EXTS:
        return "raw_or_binary", "binary or asset input; inspect as condition candidate, do not copy automatically"
    if ext in SOURCE_EXTS:
        if re.search(r"(^|[._-])generated([._-]|$)", name):
            return "excluded", "generated source filename"
        return "source", "authored source candidate"
    if ext in PATCH_EXTS:
        return "patch", "authored patch/diff candidate"
    if ext in DOC_EXTS:
        if ext == ".txt" and any(word in name for word in RAW_WORDS):
            return "raw_text", "sample/trace-like text; summarize conditions if needed"
        return "document", "README/report/experiment text candidate"
    if ext in {".log", ".out", ".err", ".stderr", ".stdout"}:
        return "log", "generated output log; retain only if a reviewed conclusion is absent"
    if ext in CONFIG_EXTS:
        if ext in {".jsonl", ".ndjson", ".csv", ".tsv"}:
            if any(word in name for word in INITIAL_WORDS) or any("fixture" in p for p in parts):
                return "condition_input_review", "input/fixture table; inspect schema and preserve exact when it is a bounded condition input"
            return "structured_data_review", "row/trace data; inspect name/schema before deciding"
        if any(word in name or word.replace("-", "") in stem for word in CONFIG_WORDS | SUMMARY_WORDS):
            return "structured_config_review", "configuration/result/checkpoint; inspect structure before copying"
        if any(part in {"config", "configs", "configuration", "settings", "profiles", "packaging", "fixtures", "fixture", "inputs", "input"} for part in parts):
            return "structured_config_review", "configuration/input directory; inspect structure before copying"
        return "unknown_config", "configuration-like extension without a clear purpose; retain in place pending review"
    return "unknown_object", "unclassified file; retain in place pending review"


def lstat_matches(path: str, row: dict[str, Any]) -> tuple[bool, str | None]:
    try:
        st = os.lstat(path)
    except OSError as exc:
        return False, f"stat:{exc}"
    if not stat.S_ISREG(st.st_mode):
        return False, "not-regular-file-or-symlink"
    checks = {
        "device": (st.st_dev, row["device"]),
        "inode": (st.st_ino, row["inode"]),
        "size": (st.st_size, row["size"]),
        "mtime_ns": (st.st_mtime_ns, row["mtime_ns"]),
    }
    different = [k for k, (actual, scanned) in checks.items() if actual != scanned]
    if different:
        return False, "metadata-changed:" + ",".join(different)
    return True, None


def scan_structured_file(path: Path, size: int, scope: str) -> dict[str, Any]:
    ext = path.suffix.lower()
    name = path.name.lower()
    parts = path_parts(str(path))
    result: dict[str, Any] = {"path": str(path), "extension": ext, "size": size, "inspection": "not-inspected"}
    if ext in {".jsonl", ".ndjson", ".csv", ".tsv"}:
        try:
            with path.open("rb") as stream:
                preview = stream.read(16 * 1024)
            result["preview_bytes"] = len(preview)
            result["preview_text"] = preview[:4096].decode("utf-8", errors="replace")
            result["inspection"] = "header-prefix-only"
        except OSError as exc:
            result["inspection_error"] = str(exc)
        return result

    if size > MAX_JSON_INSPECT_BYTES:
        try:
            with path.open("rb") as stream:
                prefix = stream.read(128 * 1024)
            result["prefix_keys"] = sorted(set(re.findall(rb"[\"']([A-Za-z0-9_. -]{1,80})[\"']\s*:", prefix)))[:128]
            result["inspection"] = "header-prefix-only-large-structure"
        except OSError as exc:
            result["inspection_error"] = str(exc)
        return result

    try:
        raw = path.read_bytes()
        if ext == ".plist":
            obj = plistlib.loads(raw)
        else:
            obj = json.loads(raw.decode("utf-8"))
        result["inspection"] = "parsed"
    except (OSError, ValueError, UnicodeDecodeError, plistlib.InvalidFileException) as exc:
        result["inspection"] = "parse-failed"
        result["inspection_error"] = str(exc)
        return result

    result["top_level_keys"] = list(obj.keys())[:256] if isinstance(obj, dict) else []
    scalars: list[dict[str, Any]] = []
    arrays: list[dict[str, Any]] = []
    sequence_array = False

    def walk(value: Any, keypath: str, depth: int = 0) -> None:
        nonlocal sequence_array
        if depth > 12:
            return
        if isinstance(value, dict):
            for key, child in list(value.items())[:2048]:
                next_path = f"{keypath}.{key}" if keypath else str(key)
                if isinstance(child, (str, int, float, bool)) or child is None:
                    if CONDITION_KEY_RE.search(str(key)) and len(scalars) < MAX_INLINE_SUMMARY_VALUES:
                        scalar = child
                        if isinstance(scalar, str) and len(scalar) > 512:
                            scalar = scalar[:512] + "…"
                        scalars.append({"key": next_path, "value": scalar})
                else:
                    walk(child, next_path, depth + 1)
        elif isinstance(value, list):
            if len(arrays) < 512:
                arrays.append({"key": keypath, "length": len(value), "element_types": sorted({type(v).__name__ for v in value[:32]})})
            if ARRAY_SEQUENCE_RE.search(keypath):
                if len(value) > 64 or any(isinstance(v, (list, dict)) for v in value[:8]):
                    sequence_array = True
            if len(value) <= 64:
                for index, child in enumerate(value):
                    if isinstance(child, dict):
                        walk(child, f"{keypath}[{index}]", depth + 1)

    walk(obj, "")
    result["condition_scalars"] = scalars
    result["arrays"] = arrays
    result["repeated_sequence_candidate"] = sequence_array or any(word in name for word in RAW_WORDS)
    result["initial_or_fixture_candidate"] = any(word in name for word in INITIAL_WORDS) or any("fixture" in p for p in parts)
    return result


def select_config(path: Path, size: int) -> tuple[str, dict[str, Any] | None, str]:
    name = path.name.lower()
    parts = path_parts(str(path))
    ext = path.suffix.lower()
    raw_hint = any(word in name for word in RAW_WORDS) or any(part in {"raw", "trajectory", "frames", "traces", "history"} for part in parts)
    repeated_hint = any(word in name for word in REPEATED_RAW_WORDS) or any(part in REPEATED_RAW_WORDS for part in parts)
    initial_hint = any(word in name for word in INITIAL_WORDS) or any(part in {"fixtures", "fixture", "inputs", "input"} for part in parts)

    if ext in {".jsonl", ".ndjson"}:
        summary = scan_structured_file(path, size, "condition-summary")
        return "condition_summary", summary, "line-oriented data is not copied as a whole"
    if ext in {".csv", ".tsv"}:
        summary = scan_structured_file(path, size, "condition-summary")
        if initial_hint and not repeated_hint and size <= MAX_EXACT_INITIAL_INPUT_BYTES:
            return "exact_input", summary, "named initial/baseline/fixture input table; content SHA deduplicates copies"
        return "condition_summary", summary, "table schema retained; row payload held for review"

    summary = scan_structured_file(path, size, "configuration")
    repeated = bool(summary.get("repeated_sequence_candidate")) or repeated_hint
    if repeated and not (initial_hint and not repeated_hint):
        return "condition_summary", summary, "repeated frame/trajectory-like arrays summarized without values"
    if summary.get("inspection") in {"parse-failed", "header-prefix-only-large-structure"}:
        if initial_hint and not raw_hint:
            return "unknown_config", summary, "condition-looking structure needs manual review; original stays in place"
        return "unknown_config", summary, "structure could not be fully classified; original stays in place"
    if initial_hint or any(word in name or word.replace("-", "") in name for word in CONFIG_WORDS | SUMMARY_WORDS):
        return "exact_config", summary, "named condition/configuration/result document"
    if any(part in {"config", "configs", "configuration", "settings", "profiles", "packaging", "fixtures", "fixture", "inputs", "input"} for part in parts):
        return "exact_config", summary, "configuration/input directory"
    return "unknown_config", summary, "configuration-like file without a clear purpose; original stays in place"


def classify(row: dict[str, Any]) -> tuple[str, str]:
    path = row["path"]
    kind, reason = classify_metadata(path, row["size"], row.get("root"))
    if kind not in {"structured_config_review", "condition_input_review", "structured_data_review", "unknown_config"}:
        return kind, reason
    return kind, reason


def planned_records(conn: sqlite3.Connection, dirty_rows: list[dict[str, Any]], git_roots: dict[str, dict[str, Any]], required_paths: set[str], lesson_refs: set[str], scope_groups: set[str]) -> tuple[list[dict[str, Any]], dict[str, Any]]:
    plans: list[dict[str, Any]] = []
    by_group: dict[str, dict[str, int]] = {g: {} for g in scope_groups}
    changed: list[dict[str, Any]] = []
    dirty_by_path = {(item["root"], item["path"]): item for item in dirty_rows}
    records = conn.execute("SELECT path,scan,root,rel,size,allocated,mtime_ns,device,inode,mode,groups_json FROM files ORDER BY path")
    for (path, scan, root, rel, size, allocated, mtime_ns, device, inode, mode, groups_json) in records:
        row = {"path": path, "scan": scan, "root": root, "rel": rel, "size": size, "allocated": allocated, "mtime_ns": mtime_ns, "device": device, "inode": inode, "mode": mode, "groups": json.loads(groups_json)}
        class_name, reason = classify(row)
        required_override = path in required_paths
        if required_override:
            ext = Path(path).suffix.lower()
            if ext in SOURCE_EXTS:
                class_name, reason = "source", "A-gate required file: preserve exact bytes"
            elif ext in PATCH_EXTS:
                class_name, reason = "patch", "A-gate required file: preserve exact bytes"
            elif ext in DOC_EXTS:
                class_name, reason = "document", "A-gate required file: preserve exact bytes"
            else:
                class_name, reason = "required_config", "A-gate required file: preserve exact bytes"
        per_group = row["groups"]
        for group in per_group:
            c = by_group[group].setdefault(class_name, 0)
            by_group[group][class_name] = c + 1
        current_ok, mismatch = lstat_matches(path, row)
        row["metadata_current"] = current_ok
        if not current_ok:
            row["changed_reason"] = mismatch
            changed.append({"path": path, "scan": scan, "reason": mismatch, "size_scanned": size})
        row["class"] = class_name
        row["reason"] = reason
        row["git_source"] = status_for_path(path, dirty_rows, git_roots, dirty_by_path)
        row["required_override"] = required_override
        row["lesson_evidence"] = path in lesson_refs
        plans.append(row)
    return plans, {"by_group_class_file_counts": by_group, "changed_since_scan_count": len(changed), "changed_since_scan_sample": changed[:50]}


def class_stats(plans: list[dict[str, Any]]) -> dict[str, Any]:
    out: dict[str, dict[str, Any]] = {}
    for row in plans:
        key = row["class"]
        slot = out.setdefault(key, {"files": 0, "logical_bytes": 0, "allocated_bytes": 0, "unchanged_files": 0, "changed_files": 0})
        slot["files"] += 1
        slot["logical_bytes"] += row["size"]
        slot["allocated_bytes"] += row["allocated"]
        slot["unchanged_files"] += int(row["metadata_current"])
        slot["changed_files"] += int(not row["metadata_current"])
    return out


def candidate_to_copy(row: dict[str, Any]) -> bool:
    return (row["metadata_current"] or row.get("required_override")) and row["class"] in {"source", "patch", "document", "required_config"}


def get_json_manifest_entries(path: Path, max_bytes: int = 32 * 1024 * 1024) -> list[dict[str, Any]]:
    try:
        if path.stat().st_size > max_bytes:
            return []
        obj = json.loads(path.read_text(encoding="utf-8"))
    except (OSError, ValueError, UnicodeDecodeError):
        return []
    entries: list[dict[str, Any]] = []

    def walk(node: Any, parent_key: str = "") -> None:
        if isinstance(node, dict):
            hash_value = node.get("sha256") or node.get("SHA256") or node.get("sha_256")
            member = node.get("path") or node.get("file") or node.get("name") or node.get("member") or node.get("relative_path")
            if not member and parent_key and ("/" in parent_key or Path(parent_key).suffix):
                member = parent_key
            if isinstance(hash_value, str) and re.fullmatch(r"[0-9a-fA-F]{64}", hash_value) and isinstance(member, str):
                entries.append({"member": member, "sha256": hash_value.lower(), "size": node.get("bytes") or node.get("size")})
            for key, value in node.items():
                walk(value, str(key))
        elif isinstance(node, list):
            for value in node:
                walk(value, parent_key)
    walk(obj)
    return entries


def sha256_file(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as stream:
        for chunk in iter(lambda: stream.read(1024 * 1024), b""):
            h.update(chunk)
    return h.hexdigest()


def pool_relative(sha: str) -> str:
    return (Path("sha256") / sha[:2] / (sha + ".blob")).as_posix()


def copy_stream_to_pool(source: BinaryIO, expected: dict[str, Any] | None = None, known_refs: dict[str, str] | None = None, force_pool: bool = False) -> tuple[str, str, int, bool]:
    staging = POOL / ".staging"
    staging.mkdir(parents=True, exist_ok=True)
    temp = staging / (uuid.uuid4().hex + ".part")
    h = hashlib.sha256()
    size = 0
    try:
        with temp.open("xb") as out:
            while True:
                chunk = source.read(1024 * 1024)
                if not chunk:
                    break
                h.update(chunk)
                size += len(chunk)
                out.write(chunk)
            out.flush()
            os.fsync(out.fileno())
        sha = h.hexdigest()
        if expected and expected.get("sha256") and sha != expected["sha256"].lower():
            temp.unlink(missing_ok=True)
            raise ValueError(f"archive member SHA mismatch: expected={expected['sha256']} actual={sha}")
        if known_refs and sha in known_refs and not force_pool:
            temp.unlink(missing_ok=True)
            return sha, known_refs[sha], size, True
        rel = pool_relative(sha)
        target = PRESERVATION / "pool" / rel
        target.parent.mkdir(parents=True, exist_ok=True)
        if target.exists():
            existing = sha256_file(target)
            if existing != sha:
                temp.unlink(missing_ok=True)
                raise ValueError(f"existing pool object hash mismatch: {target}")
            temp.unlink(missing_ok=True)
            return sha, str(target), size, True
        os.chmod(temp, 0o444)
        os.replace(temp, target)
        return sha, str(target), size, False
    except Exception:
        if temp.exists():
            temp.unlink(missing_ok=True)
        raise


def copy_file_to_pool(row: dict[str, Any], scan_row: dict[str, Any], known_refs: dict[str, str] | None = None) -> tuple[str, str, int, bool]:
    flags = os.O_RDONLY
    if hasattr(os, "O_NOFOLLOW"):
        flags |= os.O_NOFOLLOW
    fd = os.open(row["path"], flags)
    try:
        before = os.fstat(fd)
        row["collection_actual_identity"] = {"device": before.st_dev, "inode": before.st_ino, "size": before.st_size, "mtime_ns": before.st_mtime_ns}
        expected = ({"device": before.st_dev, "inode": before.st_ino, "size": before.st_size, "mtime_ns": before.st_mtime_ns}
                    if row.get("required_override") else scan_row)
        checks = (before.st_dev == expected["device"], before.st_ino == expected["inode"], before.st_size == expected["size"], before.st_mtime_ns == expected["mtime_ns"])
        if not all(checks):
            raise RuntimeError("source changed between plan and open")
        with os.fdopen(fd, "rb", closefd=False) as source:
            sha, target, size, reused = copy_stream_to_pool(source, known_refs=known_refs, force_pool=bool(row.get("required_override")))
        after = os.fstat(fd)
        if (before.st_dev, before.st_ino, before.st_size, before.st_mtime_ns) != (after.st_dev, after.st_ino, after.st_size, after.st_mtime_ns):
            raise RuntimeError("source changed while being copied")
        if size != expected["size"]:
            raise RuntimeError("copied byte count differs from scan metadata")
        row["collection_actual_identity"] = {"device": after.st_dev, "inode": after.st_ino, "size": after.st_size, "mtime_ns": after.st_mtime_ns}
        return sha, target, size, reused
    finally:
        os.close(fd)


def condition_summary(row: dict[str, Any], inspection: dict[str, Any], reason: str) -> dict[str, Any]:
    return {
        "source_path": row["path"],
        "source_group": row["groups"],
        "source_scan": row["scan"],
        "source_identity": {"device": row["device"], "inode": row["inode"], "size": row["size"], "mtime_ns": row["mtime_ns"]},
        "sha256": None,
        "summary_reason": reason,
        "inspection": inspection,
        "git_source": row["git_source"],
        "raw_values_omitted": True,
    }


def safe_member_name(name: str) -> str | None:
    value = name.replace("\\", "/")
    if value.startswith("/") or "\x00" in value:
        return None
    while value.startswith("./"):
        value = value[2:]
    parts = [part for part in value.split("/") if part not in ("", ".")]
    if any(part == ".." for part in parts):
        return None
    return "/".join(parts)


def archive_member_decision(member_name: str, size: int | None) -> tuple[str, str]:
    safe = safe_member_name(member_name)
    if not safe:
        return "unknown", "unsafe archive member path"
    pseudo = "/archive-root/" + safe
    kind, reason = classify_metadata(pseudo, int(size or 0))
    if kind in {"source", "patch", "document"}:
        return kind, reason
    path = Path(safe)
    name = path.name.lower()
    parts = path_parts(safe)
    if kind in {"structured_config_review", "condition_input_review", "structured_data_review", "unknown_config"}:
        if path.suffix.lower() in {".jsonl", ".ndjson", ".csv", ".tsv"}:
            if any(word in name for word in INITIAL_WORDS) or any(part in {"fixtures", "fixture", "inputs", "input"} for part in parts):
                if not any(word in name for word in REPEATED_RAW_WORDS) and int(size or 0) <= MAX_EXACT_INITIAL_INPUT_BYTES:
                    return "config", "small named input/fixture member"
            return "unknown", "structured row data requires schema review before extraction"
        if any(word in name or word.replace("-", "") in name for word in CONFIG_WORDS | SUMMARY_WORDS):
            return "config", "named source/config/result member; inspect structure after selective extraction"
        if any(part in {"config", "configs", "configuration", "settings", "profiles", "packaging", "fixtures", "fixture", "inputs", "input"} for part in parts):
            return "config", "member within configuration/input directory"
    return "unknown", reason


def known_hashes_from_manifest(path: Path) -> dict[str, str]:
    """Read only explicit preservation manifests; do not inspect Git object stores."""
    result: dict[str, str] = {}
    try:
        if path.stat().st_size > 32 * 1024 * 1024:
            return result
        raw = path.read_text(encoding="utf-8")
    except (OSError, UnicodeDecodeError):
        return result
    objects: list[Any] = []
    if path.suffix.lower() in {".jsonl", ".ndjson"}:
        for line in raw.splitlines():
            try:
                objects.append(json.loads(line))
            except json.JSONDecodeError:
                continue
    else:
        try:
            objects.append(json.loads(raw))
        except json.JSONDecodeError:
            return result

    def walk(node: Any) -> None:
        if isinstance(node, dict):
            sha = node.get("sha256") or node.get("SHA256")
            saved = node.get("pool_path") or node.get("saved_path") or node.get("retained_path")
            if isinstance(sha, str) and re.fullmatch(r"[0-9a-fA-F]{64}", sha) and (saved or node.get("retained") is True or node.get("git_commit")):
                result[sha.lower()] = str(saved or node.get("git_commit") or path)
            for value in node.values():
                walk(value)
        elif isinstance(node, list):
            for value in node:
                walk(value)
    for obj in objects:
        if isinstance(obj, dict) and obj.get("release_inputs_sha256") and obj.get("root") == str(REPO) and isinstance(obj.get("files"), list):
            for record in obj["files"]:
                if isinstance(record, dict) and isinstance(record.get("sha256"), str) and re.fullmatch(r"[0-9a-fA-F]{64}", record["sha256"]):
                    rel = str(record.get("path", ""))
                    result[record["sha256"].lower()] = f"{obj['root']}/{rel} (active release manifest {path.name})"
        if isinstance(obj, dict) and obj.get("restore_verified") is True and obj.get("archive") and isinstance(obj.get("records"), list):
            archive_path = path.parent / str(obj["archive"])
            if archive_path.is_file():
                for record in obj["records"]:
                    if isinstance(record, dict) and isinstance(record.get("sha256"), str) and re.fullmatch(r"[0-9a-fA-F]{64}", record["sha256"]):
                        result[record["sha256"].lower()] = f"{archive_path}#{record.get('path', '')}"
        walk(obj)
    return result


def load_preexisting_hashes(extra_manifests: list[str]) -> dict[str, str]:
    refs: dict[str, str] = {}
    for pool_file in (PRESERVATION / "pool" / "sha256").glob("*/*.blob") if (PRESERVATION / "pool" / "sha256").is_dir() else []:
        sha = pool_file.stem.lower()
        if re.fullmatch(r"[0-9a-f]{64}", sha):
            refs[sha] = str(pool_file)
    verification = safe_json(LEGACY_GIT_VERIFICATION, {}) or {}
    if verification.get("all_selected_sha256_and_git_sha1_checked") is True and LEGACY_GIT_POOL.is_dir():
        for pool_file in LEGACY_GIT_POOL.glob("*/*"):
            sha = pool_file.name.lower()
            if pool_file.is_file() and re.fullmatch(r"[0-9a-f]{64}", sha):
                refs.setdefault(sha, str(pool_file))
    if ARCHIVE_SOURCE_POOL.is_dir():
        for pool_file in ARCHIVE_SOURCE_POOL.glob("*/*"):
            sha = pool_file.name.lower()
            if pool_file.is_file() and re.fullmatch(r"[0-9a-f]{64}", sha):
                refs.setdefault(sha, str(pool_file))
    auto = []
    if PRE_PROMOTION_MANIFEST.is_file():
        auto.append(PRE_PROMOTION_MANIFEST)
    if ACTIVE_RELEASE_MANIFEST.is_file():
        auto.append(ACTIVE_RELEASE_MANIFEST)
    paths = [Path(p) for p in extra_manifests] + auto
    for path in paths:
        refs.update(known_hashes_from_manifest(path))
    return refs


def extract_tar_members(archive_path: Path, wanted: dict[str, dict[str, Any]], on_result) -> None:
    found: set[str] = set()
    with tarfile.open(str(archive_path), mode="r|*") as archive:
        for member in archive:
            name = safe_member_name(member.name)
            if not name or name not in wanted or not member.isfile():
                continue
            expected = wanted[name]
            if expected.get("size") is not None and int(expected["size"]) != member.size:
                on_result(name, "unknown", None, f"member size mismatch: manifest={expected['size']} archive={member.size}")
                found.add(name)
                continue
            source = archive.extractfile(member)
            if source is None:
                on_result(name, "unknown", None, "tar member has no regular-file payload")
                found.add(name)
                continue
            with source:
                sha, target, size, reused = copy_stream_to_pool(source, expected)
            on_result(name, "saved" if not reused else "sha-reused", {"sha256": sha, "pool_path": target, "size": size}, None)
            found.add(name)
    for name in set(wanted) - found:
        on_result(name, "unknown", None, "member not found in archive")


def extract_zip_members(archive_path: Path, wanted: dict[str, dict[str, Any]], on_result) -> None:
    found: set[str] = set()
    with zipfile.ZipFile(archive_path, "r") as archive:
        entries = {safe_member_name(info.filename): info for info in archive.infolist() if not info.is_dir() and safe_member_name(info.filename)}
        for name, expected in wanted.items():
            info = entries.get(name)
            if info is None:
                continue
            if expected.get("size") is not None and int(expected["size"]) != info.file_size:
                on_result(name, "unknown", None, f"member size mismatch: manifest={expected['size']} archive={info.file_size}")
                found.add(name)
                continue
            with archive.open(info, "r") as source:
                sha, target, size, reused = copy_stream_to_pool(source, expected)
            on_result(name, "saved" if not reused else "sha-reused", {"sha256": sha, "pool_path": target, "size": size}, None)
            found.add(name)
    for name in set(wanted) - found:
        on_result(name, "unknown", None, "member not found in archive")


def extract_single_compressed_member(archive_path: Path, wanted: dict[str, dict[str, Any]], on_result) -> None:
    suffix = archive_path.suffix.lower()
    member = archive_path.name[:-len(suffix)]
    safe = safe_member_name(member)
    if not safe or safe not in wanted:
        for name in wanted:
            on_result(name, "unknown", None, "single-file compressed carrier has no matching manifest member")
        return
    opener = gzip.open if suffix == ".gz" else lzma.open
    with opener(archive_path, "rb") as source:
        sha, target, size, reused = copy_stream_to_pool(source, wanted[safe])
    on_result(safe, "saved" if not reused else "sha-reused", {"sha256": sha, "pool_path": target, "size": size}, None)


def archive_base_names(path: str) -> set[str]:
    name = Path(path).name.lower()
    out = {name}
    for suffix in (".tar.xz", ".tar.gz", ".tar.bz2", ".tgz", ".zip", ".tar", ".gz", ".xz", ".bz2"):
        if name.endswith(suffix):
            out.add(name[: -len(suffix)])
    return out


def inspect_manifest_candidates(plans: list[dict[str, Any]]) -> tuple[dict[str, list[dict[str, Any]]], list[dict[str, Any]], set[str]]:
    by_parent: dict[str, list[dict[str, Any]]] = {}
    for row in plans:
        if row["metadata_current"]:
            by_parent.setdefault(str(Path(row["path"]).parent), []).append(row)
    archive_entries: dict[str, list[dict[str, Any]]] = {}
    associations: list[dict[str, Any]] = []
    archives_without_index: set[str] = set()
    for archive in (r for r in plans if r["class"] == "archive" and r["metadata_current"]):
        parent = str(Path(archive["path"]).parent)
        siblings = by_parent.get(parent, [])
        archive_bases = archive_base_names(archive["path"])
        nearby_archives = [r for r in siblings if r["class"] == "archive"]
        possible = [
            r for r in siblings
            if r["path"] != archive["path"]
            and any(token in Path(r["path"]).name.lower() for token in ("manifest", "hash", "inventory", "source-pin", "payload", "sha256"))
        ]
        matched: list[dict[str, Any]] = []
        for manifest in possible:
            entries = get_json_manifest_entries(Path(manifest["path"]))
            if not entries:
                continue
            mname = Path(manifest["path"]).name.lower()
            name_matches = any(base and base in mname for base in archive_bases)
            if not name_matches and len(nearby_archives) > 1:
                continue
            matched.append({"path": manifest["path"], "entries": entries})
        if matched:
            all_entries: dict[tuple[str, str], dict[str, Any]] = {}
            for manifest in matched:
                for entry in manifest["entries"]:
                    key = (str(entry["member"]).replace("\\", "/"), entry["sha256"])
                    all_entries[key] = {**entry, "member": key[0], "manifest_path": manifest["path"]}
            archive_entries[archive["path"]] = list(all_entries.values())
            associations.append({"archive": archive["path"], "manifests": [{"path": x["path"], "member_hash_entries": len(x["entries"])} for x in matched]})
        else:
            archives_without_index.add(archive["path"])
    return archive_entries, associations, archives_without_index


def estimate_seconds(rows: list[dict[str, Any]], archive_map: dict[str, list[dict[str, Any]]]) -> dict[str, Any]:
    direct = [r for r in rows if candidate_to_copy(r) or r["class"] in {"structured_config_review", "condition_input_review"}]
    direct_bytes = sum(r["size"] for r in direct if r["metadata_current"])
    row_by_path = {r["path"]: r for r in rows}
    archive_count = len(archive_map)
    archive_bytes = sum(row_by_path[p]["size"] for p in archive_map if p in row_by_path)
    # Conservative local-copy estimate plus per-file open/metadata overhead.
    read_seconds = direct_bytes / (40 * 1024 * 1024)
    archive_seconds = archive_bytes / (15 * 1024 * 1024)
    file_seconds = len(direct) * 0.003
    estimate = read_seconds + archive_seconds + file_seconds
    return {
        "candidate_files": len(direct),
        "candidate_logical_bytes_upper_bound": direct_bytes,
        "manifest_linked_archives": archive_count,
        "manifest_linked_archive_bytes_upper_bound": archive_bytes,
        "estimated_seconds_without_member_extraction": round(estimate, 1),
        "rate_assumption_source_bytes_per_second": 40 * 1024 * 1024,
        "rate_assumption_archive_stream_bytes_per_second": 15 * 1024 * 1024,
        "per_file_open_overhead_seconds": 0.003,
        "note": "Estimate overcounts duplicate source bytes; archives without member SHA manifests are not opened.",
    }


def dry_run(args: argparse.Namespace) -> int:
    roots, root_sources, required_paths, lesson_refs, absent_refs = load_scope()
    conn, scan_stats = load_scan_index(roots)
    dirty_rows, git_roots = load_git_status()
    plans, status = planned_records(conn, dirty_rows, git_roots, required_paths, lesson_refs, {g for labels in roots.values() for g in labels})
    stats = class_stats(plans)
    archive_map, archive_associations, archives_without_index = inspect_manifest_candidates(plans)
    estimate = estimate_seconds(plans, archive_map)
    preview = {
        "mode": "dry-run",
        "observed_at": iso_now(),
        "scope_roots": {group: sum(1 for labels in roots.values() if group in labels) for group in ("C", "D", "E")},
        "scope_root_sources": {k: v for k, v in list(root_sources.items())[:25]},
        "scan_stats": scan_stats,
        "status_stats": status,
        "unique_file_path_count": len(plans),
        "classes": stats,
        "archive_manifest_associations": len(archive_associations),
        "archive_manifest_samples": archive_associations[:40],
        "pre_promotion_manifests": [str(p) for p in [PRE_PROMOTION_MANIFEST] if p.is_file()],
        "active_release_manifests": [str(p) for p in [ACTIVE_RELEASE_MANIFEST] if p.is_file()],
        "legacy_git_pool_verification": safe_json(LEGACY_GIT_VERIFICATION, {}),
        "a_gate_required_file_count": len(required_paths),
        "lesson_evidence_file_count": len(lesson_refs),
        "required_review_paths_not_found": absent_refs,
        "estimate": estimate,
        "notes": [
            "No file contents were copied and no output directory was created.",
            "Source/config content hashes are not known until collect mode.",
            "Unknown configs and archives remain at their original paths.",
            "The live main-tree Sources/Tests/Resources are outside C/D/E; they must be linked by the separate pre-promotion manifest.",
        ],
    }
    json.dump(preview, sys.stdout, ensure_ascii=False, indent=2)
    sys.stdout.write("\n")
    conn.close()
    return 0


def write_record(stream: BinaryIO, record: dict[str, Any]) -> None:
    append_jsonl(stream, record)


def collect(args: argparse.Namespace) -> int:
    run_id = dt.datetime.now(dt.timezone.utc).strftime("%Y%m%dT%H%M%SZ") + "-" + uuid.uuid4().hex[:8]
    progress_path = PRESERVATION / "progress.json"
    started_at = iso_now()
    write_json_atomic(progress_path, {"run_id": run_id, "pid": os.getpid(), "started_at": started_at, "stage": "loading-existing-scan-metadata", "processed": 0, "current_path": None})
    roots, _, required_paths, lesson_refs, absent_refs = load_scope()
    conn, scan_stats = load_scan_index(roots)
    add_exact_scope_paths(conn, required_paths, lesson_refs, scan_stats)
    dirty_rows, git_roots = load_git_status()
    plans, status_stats = planned_records(conn, dirty_rows, git_roots, required_paths, lesson_refs, {g for labels in roots.values() for g in labels})
    # The coordinator completed archive member extraction into archive-sources;
    # this phase is deliberately limited to expanded files and does not open carriers.
    archive_map: dict[str, list[dict[str, Any]]] = {}
    archive_associations: list[dict[str, Any]] = []
    archives_without_index = {row["path"] for row in plans if row["class"] == "archive"}
    estimate = estimate_seconds(plans, archive_map)

    run_dir = PRESERVATION / "runs" / run_id
    run_dir.mkdir(parents=True, exist_ok=False)
    (PRESERVATION / "pool" / "sha256").mkdir(parents=True, exist_ok=True)
    manifest_names = ("source-manifest.jsonl", "document-manifest.jsonl", "config-manifest.jsonl", "condition-summaries.jsonl", "unknown-configs.jsonl", "unknown-objects.jsonl", "unknown-archives.jsonl", "changed-since-scan.jsonl", "collection-errors.jsonl")
    streams = {name: (run_dir / name).open("ab") for name in manifest_names}
    counters: dict[str, Any] = {"run_id": run_id, "pid": os.getpid(), "started_at": started_at, "stage": "collecting-expanded-files", "processed": 0, "total_planned_paths": len(plans), "copied": 0, "reused_sha": 0, "copied_bytes": 0, "unknown_configs": 0, "unknown_objects": 0, "condition_summaries": 0, "archives_pending": 0, "errors": 0, "changed": 0, "current_path": None}
    last_progress = time.monotonic()
    total = len(plans)
    pool_hashes: set[str] = set()
    known_refs = load_preexisting_hashes([])
    manifest_files = [streams[n] for n in ("source-manifest.jsonl", "document-manifest.jsonl", "config-manifest.jsonl")]

    def checkpoint(force: bool = False) -> None:
        nonlocal last_progress
        now = time.monotonic()
        if force or counters["processed"] % PROGRESS_EVERY_FILES == 0 or now - last_progress >= PROGRESS_EVERY_SECONDS:
            counters["updated_at"] = iso_now()
            write_json_atomic(progress_path, counters)
            last_progress = now

    checkpoint(force=True)
    print(json.dumps({"mode": "collect-started", "run_id": run_id, "pid": counters["pid"], "total_planned_paths": total, "estimate": estimate}, ensure_ascii=False), flush=True)

    try:
        for row in plans:
            counters["processed"] += 1
            counters["current_path"] = row["path"]
            if not row["metadata_current"]:
                counters["changed"] += 1
                write_record(streams["changed-since-scan.jsonl"], {"path": row["path"], "scan": row["scan"], "reason": row.get("changed_reason"), "source_identity": {"device": row["device"], "inode": row["inode"], "size": row["size"], "mtime_ns": row["mtime_ns"]}})
                if not row.get("required_override"):
                    checkpoint()
                    continue
            kind = row["class"]
            if kind in {"excluded", "raw_or_binary", "log", "other", "raw_text", "unknown_object", "archive"}:
                if kind in {"raw_or_binary", "log", "other", "raw_text", "unknown_object"}:
                    counters["unknown_objects"] += 1
                    write_record(streams["unknown-objects.jsonl"], {"path": row["path"], "groups": row["groups"], "size": row["size"], "class": kind, "reason": row["reason"], "original_retained": True})
                if kind == "archive":
                    counters["archives_pending"] += 1
                    if row["path"] in archives_without_index:
                        write_record(streams["unknown-archives.jsonl"], {"path": row["path"], "size": row["size"], "groups": row["groups"], "reason": "no adjacent SHA/member manifest found; no archive opened"})
                checkpoint()
                continue

            disposition = kind
            inspection = None
            if kind in {"structured_config_review", "condition_input_review", "structured_data_review", "unknown_config"}:
                disposition, inspection, reason = select_config(Path(row["path"]), row["size"])
                if disposition == "condition_summary":
                    counters["condition_summaries"] += 1
                    write_record(streams["condition-summaries.jsonl"], condition_summary(row, inspection or {}, reason))
                    checkpoint()
                    continue
                if disposition == "unknown_config":
                    counters["unknown_configs"] += 1
                    write_record(streams["unknown-configs.jsonl"], {"path": row["path"], "groups": row["groups"], "size": row["size"], "reason": reason, "inspection": inspection, "git_source": row["git_source"], "original_retained": True})
                    checkpoint()
                    continue
                if disposition not in {"exact_config", "exact_input"}:
                    checkpoint()
                    continue
            try:
                ok, mismatch = lstat_matches(row["path"], row)
                if not ok and not row.get("required_override"):
                    counters["changed"] += 1
                    write_record(streams["changed-since-scan.jsonl"], {"path": row["path"], "scan": row["scan"], "reason": mismatch, "source_identity": {"device": row["device"], "inode": row["inode"], "size": row["size"], "mtime_ns": row["mtime_ns"]}})
                    checkpoint()
                    continue
                sha, pool_path, copied_size, reused = copy_file_to_pool(row, row, known_refs=known_refs)
                pool_hashes.add(sha)
                counters["reused_sha"] += int(reused)
                counters["copied"] += int(not reused)
                counters["copied_bytes"] += copied_size if not reused else 0
                if kind in {"source", "patch"}:
                    manifest_name = "source-manifest.jsonl"
                    final_kind = "author-source" if kind == "source" else "patch-or-diff"
                elif kind == "document":
                    manifest_name = "document-manifest.jsonl"
                    final_kind = "readme-report-or-result-text"
                else:
                    manifest_name = "config-manifest.jsonl"
                    final_kind = "condition-input-or-config"
                record = {
                    "source_path": row["path"],
                    "source_group": row["groups"],
                    "source_scan": row["scan"],
                    "source_root": row["root"],
                    "source_relative_path": row["rel"],
                    "scan_identity": {"device": row["device"], "inode": row["inode"], "size": row["size"], "mtime_ns": row["mtime_ns"]},
                    "actual_identity": row.get("collection_actual_identity"),
                    "scan_metadata_current": row["metadata_current"],
                    "kind": final_kind,
                    "sha256": sha,
                    "size": copied_size,
                    "mode": row["mode"],
                    "mtime_ns": row["mtime_ns"],
                    "device": row["device"],
                    "inode": row["inode"],
                    "pool_path": pool_path,
                    "pool_reused_sha": reused,
                    "git_source": row["git_source"],
                    "inspection": inspection,
                }
                write_record(streams[manifest_name], record)
            except Exception as exc:
                counters["errors"] += 1
                write_record(streams["collection-errors.jsonl"], {"path": row["path"], "class": kind, "error": repr(exc)})
            checkpoint()

    finally:
        for stream in streams.values():
            stream.close()
        counters["finished_at"] = iso_now()
        counters["current_path"] = None
        checkpoint(force=True)
        final = {
            "schema": "balloonspace-source-evidence-collection/1",
            "run_id": run_id,
            "run_dir": str(run_dir),
            "pool": str(PRESERVATION / "pool"),
            "scan_stats": scan_stats,
            "status_stats": status_stats,
            "estimate": estimate,
            "counters": counters,
            "archive_manifest_associations": archive_associations,
            "pre_promotion_manifests": [str(PRE_PROMOTION_MANIFEST)] if PRE_PROMOTION_MANIFEST.is_file() else [],
            "active_release_manifests": [str(ACTIVE_RELEASE_MANIFEST)] if ACTIVE_RELEASE_MANIFEST.is_file() else [],
            "archives_without_member_index_count": len(archives_without_index),
            "archive_member_extraction_status": "deferred; this run collects expanded files only and leaves original archives in place",
            "source_policy": "collection-policy.md",
            "source_files_changed_or_deleted": 0,
            "git_writes": 0,
        }
        write_json_atomic(run_dir / "collection-summary.json", final)
        write_json_atomic(progress_path, counters)
        conn.close()
    json.dump(final, sys.stdout, ensure_ascii=False, indent=2)
    sys.stdout.write("\n")
    return 0 if counters["errors"] == 0 else 2


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    mode = parser.add_mutually_exclusive_group()
    mode.add_argument("--dry-run", action="store_true", help="read existing scan metadata and print a plan; default")
    mode.add_argument("--collect", action="store_true", help="copy selected evidence into the new preservation pool")
    parser.add_argument("--allow-over-30-minutes", action="store_true", help="explicitly allow a plan whose estimate exceeds 30 minutes")
    args = parser.parse_args()
    if args.collect:
        return collect(args)
    return dry_run(args)


if __name__ == "__main__":
    raise SystemExit(main())
