#!/usr/bin/env python3
"""Find and read source bodies from the BalloonSpace preservation indexes."""
from __future__ import annotations

import argparse
import hashlib
import io
import json
import lzma
import os
import re
import subprocess
import sys
import tarfile
from pathlib import Path, PurePosixPath
from typing import Any, Iterator


SCRIPT = Path(__file__).resolve()
PRESERVATION = SCRIPT.parent
AUDIT = PRESERVATION.parent
REPO = AUDIT.parents[2]
LEGACY = PRESERVATION / "legacy-git"
ACTIVE_RELEASE = PRESERVATION / "active-release-inputs.json"
ACTIVE_SOURCE = PRESERVATION / "active-source-1.5.17.json"
PRE_PROMOTION = PRESERVATION / "pre-promotion-author-inputs.json"


def open_text(path: Path):
    if path.suffix == ".xz":
        return lzma.open(path, "rt", encoding="utf-8")
    return path.open("r", encoding="utf-8")


def index_path(path: Path) -> Path | None:
    if path.is_file():
        return path
    compressed = Path(str(path) + ".xz")
    return compressed if compressed.is_file() else None


def jsonl_rows(path: Path) -> Iterator[dict[str, Any]]:
    actual = index_path(path)
    if actual is None:
        return
    with open_text(actual) as stream:
        for line_no, line in enumerate(stream, 1):
            try:
                row = json.loads(line)
            except json.JSONDecodeError as exc:
                raise RuntimeError(f"invalid JSONL at {actual}:{line_no}: {exc}") from exc
            if isinstance(row, dict):
                yield row


def read_json(path: Path, default: Any = None) -> Any:
    try:
        with path.open("r", encoding="utf-8") as stream:
            return json.load(stream)
    except (OSError, ValueError, UnicodeDecodeError):
        return default


def sha256(data: bytes) -> str:
    return hashlib.sha256(data).hexdigest()


def norm_path(path: str | Path) -> str:
    return os.path.normcase(os.path.normpath(os.path.abspath(str(path))))


def clean_pool_ref(value: str | None) -> str | None:
    if not value:
        return None
    # Known-reference indexes append explanatory provenance after the path.
    return re.sub(r"\s+\((?:active release manifest|pre-promotion|legacy Git)[^)]*\)$", "", value)


def is_deprecated_path(path: Path) -> bool:
    return any(part.lower() == "__deprecated" for part in path.parts)


def run_manifests() -> Iterator[Path]:
    runs = PRESERVATION / "runs"
    if not runs.is_dir():
        return
    for run in sorted((p for p in runs.iterdir() if p.is_dir()), reverse=True):
        for name in ("source-manifest.jsonl", "document-manifest.jsonl", "config-manifest.jsonl"):
            candidate = index_path(run / name)
            if candidate:
                yield candidate


def normal_indexes() -> Iterator[Path]:
    for relative in (
        "remaining-inputs/members.jsonl",
        "E-extra-source/members.jsonl",
        "archive-sources/members.jsonl",
        "external-archive-sources/members.jsonl",
        "structure-inputs-20261116/members.jsonl",
        "test-inputs-20261116/members.jsonl",
    ):
        candidate = index_path(PRESERVATION / relative)
        if candidate:
            yield candidate


def source_rows_for_path(path: str) -> list[dict[str, Any]]:
    if "#" in path:
        carrier, member = path.split("#", 1)
        wanted_carrier = norm_path(carrier)
        wanted_member = member.replace("\\", "/").lstrip("./")
        rows: list[dict[str, Any]] = []
        pre, pre_by_path = prepromotion_rows()
        pre_archive = PRESERVATION / str(pre.get("archive", "pre-promotion-author-inputs.tar.xz"))
        if norm_path(pre_archive) == wanted_carrier:
            record = pre_by_path.get(wanted_member)
            if record:
                rows.append({
                    "source_path": path,
                    "sha256": record.get("sha256"),
                    "size": record.get("bytes"),
                    "pool_path": str(pre_archive) + "#" + wanted_member,
                    "archive_member": wanted_member,
                    "index": str(PRE_PROMOTION),
                    "preservation_kind": "pre-promotion-author-input",
                })
        for index in normal_indexes():
            if index.parent.name not in {"archive-sources", "external-archive-sources"}:
                continue
            for row in jsonl_rows(index):
                actual_member = str(row.get("member", "")).replace("\\", "/").lstrip("./")
                if norm_path(str(row.get("carrier", ""))) == wanted_carrier and actual_member == wanted_member:
                    pool = str(row.get("pool", ""))
                    pool_ref = pool if Path(pool).is_absolute() else str(AUDIT / pool)
                    rows.append({
                        **row,
                        "source_path": path,
                        "pool_path": pool_ref,
                        "index": str(index),
                        "preservation_kind": "archive-member",
                    })
        return rows
    wanted = norm_path(path)
    rows: list[dict[str, Any]] = []
    for index in run_manifests():
        for row in jsonl_rows(index):
            source = row.get("source_path")
            if isinstance(source, str) and norm_path(source) == wanted:
                rows.append({**row, "index": str(index), "preservation_kind": "expanded-source"})
    for index in normal_indexes():
        for row in jsonl_rows(index):
            source = row.get("source_path")
            if isinstance(source, str) and norm_path(source) == wanted:
                rows.append({**row, "index": str(index), "preservation_kind": index.parent.name})
    handover = REPO / "data/indexes/handover-migrations-20261116.json"
    relative = repo_relative(path)
    for row in (read_json(handover, {}) or {}).get("records", []):
        if row.get("source") == relative:
            rows.insert(0, {**row, "source_path": path, "size": row.get("bytes"),
                         "pool_path": str(REPO / row["destination"]),
                         "index": str(handover), "preservation_kind": "handover-git-original"})
    return rows


def repo_relative(path: str) -> str | None:
    try:
        return Path(norm_path(path)).relative_to(REPO).as_posix()
    except ValueError:
        # The manifest's original root is a source identity, including on a
        # machine that materializes the project at a different checkout path.
        original_root = (read_json(ACTIVE_RELEASE, {}) or {}).get("root")
        if isinstance(original_root, str) and Path(original_root).is_absolute():
            try:
                return Path(norm_path(path)).relative_to(Path(norm_path(original_root))).as_posix()
            except ValueError:
                pass
        return None


def prepromotion_rows() -> tuple[dict[str, Any], dict[str, dict[str, Any]]]:
    manifest = read_json(PRE_PROMOTION, {}) or {}
    by_path = {str(row.get("path")): row for row in manifest.get("records", []) if isinstance(row, dict) and row.get("path")}
    return manifest, by_path


def active_rows() -> tuple[dict[str, Any], dict[str, dict[str, Any]]]:
    manifest = read_json(ACTIVE_RELEASE, {}) or {}
    by_path = {str(row.get("path")): row for row in manifest.get("files", []) if isinstance(row, dict) and row.get("path")}
    return manifest, by_path


def add_path_match_candidates(path: str, rows: list[dict[str, Any]]) -> list[dict[str, Any]]:
    rel = repo_relative(path)
    if rel is None:
        return rows
    pre, pre_by_path = prepromotion_rows()
    pre_row = pre_by_path.get(rel)
    if pre_row:
        rows.append({
            "source_path": path,
            "sha256": pre_row.get("sha256"),
            "size": pre_row.get("bytes"),
            "pool_path": str(PRE_PROMOTION.parent / pre.get("archive", "")),
            "archive_member": rel,
            "preservation_kind": "pre-promotion-author-input",
            "index": str(PRE_PROMOTION),
        })
    active, active_by_path = active_rows()
    active_row = active_by_path.get(rel)
    if active_row:
        rows.append({
            "source_path": path,
            "sha256": active_row.get("sha256"),
            "size": active_row.get("bytes"),
            "pool_path": path,
            "active_root": active.get("root", str(REPO)),
            "active_relative_path": rel,
            "preservation_kind": "active-release-input",
            "index": str(ACTIVE_RELEASE),
        })
    return rows


def find_hits(fragment: str, limit: int) -> list[dict[str, Any]]:
    needle = fragment.casefold()
    hits: list[dict[str, Any]] = []
    seen: set[tuple[str, str, str]] = set()

    def add(hit: dict[str, Any], identity: str = "") -> None:
        path = str(hit.get("source_path") or hit.get("member") or hit.get("path") or "")
        sha = str(hit.get("sha256") or "")
        key = (path, sha, identity)
        if key not in seen:
            seen.add(key)
            hits.append(hit)

    for index in run_manifests():
        for row in jsonl_rows(index):
            source = str(row.get("source_path", ""))
            if needle in source.casefold() or needle in str(row.get("kind", "")).casefold():
                add({**row, "index": str(index), "preservation_kind": "expanded-source"})

    for index in normal_indexes():
        for row in jsonl_rows(index):
            searchable = " ".join(str(row.get(k, "")) for k in ("source_path", "carrier", "member", "pool", "purpose", "kind"))
            if needle in searchable.casefold():
                add({**row, "index": str(index), "preservation_kind": index.parent.name})

    for manifest_path, records_key in ((PRE_PROMOTION, "records"), (ACTIVE_RELEASE, "files")):
        manifest = read_json(manifest_path, {}) or {}
        root = manifest.get("root", str(REPO))
        for row in manifest.get(records_key, []):
            rel = str(row.get("path", ""))
            source = os.path.join(root, rel)
            if needle in source.casefold() or needle in rel.casefold():
                add({**row, "source_path": source, "index": str(manifest_path), "preservation_kind": manifest_path.stem})

    route_index = PRESERVATION / "runs"
    if route_index.is_dir():
        for run in sorted((p for p in route_index.iterdir() if p.is_dir()), reverse=True):
            route_path = index_path(run / "route-bindings.jsonl")
            if not route_path:
                continue
            for row in jsonl_rows(route_path):
                route_matches = needle in json.dumps(row, ensure_ascii=False).casefold()
                refs = row.get("evidence_refs", [])
                if route_matches and not refs:
                    add({**row, "preservation_kind": "experiment-route-binding", "index": str(route_path)}, str(row.get("route_id")))
                for ref in refs:
                    searchable = " ".join(str(ref.get(k, "")) for k in ("reference", "path", "sha256"))
                    if route_matches or needle in searchable.casefold():
                        add({"preservation_kind": "experiment-route-binding", "route_id": row.get("route_id"), "input_conditions": row.get("input_conditions"), "finding": row.get("finding"), "evidence_ref": ref, "index": str(route_path)}, str(row.get("route_id")))

    # Historical Git snapshots and commits are small, explicit indexes. No Git command is run here.
    commits_path = index_path(LEGACY / "commits.jsonl")
    if commits_path:
        for commit in jsonl_rows(commits_path):
            snapshot_name = str(commit.get("snapshot", ""))
            snapshot = index_path(LEGACY / snapshot_name) if snapshot_name else None
            if snapshot is None:
                continue
            for row in jsonl_rows(snapshot):
                rel = str(row.get("path", ""))
                if needle in rel.casefold():
                    add({**row, "source_path": rel, "commit": commit.get("commit"), "store": commit.get("store"), "tree": commit.get("tree"), "index": str(snapshot), "preservation_kind": "legacy-git-snapshot"}, str(commit.get("commit")))
    return hits[:limit]


def pool_archive_candidates(pool_ref: str, expected_sha: str) -> list[tuple[Path, set[str]]]:
    result: list[tuple[Path, set[str]]] = []
    raw = clean_pool_ref(pool_ref) or ""
    normalized = raw.replace("\\", "/")
    marker = "/data/investigations/project-cleanup-audit-20261115/preservation/"
    pos = normalized.rfind(marker)
    if pos < 0:
        pos = normalized.rfind("/preservation/")
        marker = "/preservation/"
    if pos >= 0:
        suffix = PurePosixPath(normalized[pos + len(marker):])
        parts = list(suffix.parts)
        pool_indices = [i for i, part in enumerate(parts) if part == "pool"]
        if pool_indices:
            idx = pool_indices[-1]
            member_parts = parts[idx + 1:]
            if member_parts:
                pool_rel = Path(*parts[:idx + 1])
                archive = PRESERVATION / pool_rel.parent / "pool.tar.xz"
                result.append((archive, {"/".join(member_parts)}))
    sha = expected_sha.lower()
    generic = {
        f"{sha[:2]}/{sha}", f"pool/{sha[:2]}/{sha}",
        f"{sha[:2]}/{sha}.blob", f"pool/{sha[:2]}/{sha}.blob",
        f"sha256/{sha[:2]}/{sha}.blob", f"pool/sha256/{sha[:2]}/{sha}.blob",
    }
    if not result and ("/pool/" in normalized or normalized.startswith("pool/")):
        for rel in ("pool.tar.xz", "legacy-git/pool.tar.xz", "archive-sources/pool.tar.xz", "remaining-inputs/pool.tar.xz", "E-extra-source/pool.tar.xz"):
            archive = PRESERVATION / rel
            if archive.is_file():
                result.append((archive, generic))
    unique: dict[str, tuple[Path, set[str]]] = {}
    for archive, members in result:
        if archive.is_file():
            key = str(archive)
            unique[key] = (archive, members)
    return list(unique.values())


def tar_member_matches(name: str, candidates: set[str]) -> bool:
    normalized = name.replace("\\", "/").lstrip("./")
    return any(normalized == candidate or normalized.endswith("/" + candidate) for candidate in candidates)


def read_pool_archive(archive_path: Path, member_candidates: set[str], expected_sha: str) -> tuple[bytes, str] | None:
    try:
        with tarfile.open(archive_path, mode="r|xz") as archive:
            for member in archive:
                if not member.isfile() or not tar_member_matches(member.name, member_candidates):
                    continue
                stream = archive.extractfile(member)
                if stream is None:
                    continue
                with stream:
                    data = stream.read()
                actual = sha256(data)
                if actual != expected_sha.lower():
                    raise RuntimeError(f"SHA256 mismatch in {archive_path}#{member.name}: expected {expected_sha}, got {actual}")
                return data, member.name
    except (OSError, tarfile.TarError, lzma.LZMAError) as exc:
        raise RuntimeError(f"cannot read archive {archive_path}: {exc}") from exc
    return None


def read_verified_file(path: Path, expected_sha: str) -> bytes | None:
    if is_deprecated_path(path) or not path.is_file():
        return None
    try:
        flags = os.O_RDONLY | getattr(os, "O_NOFOLLOW", 0)
        fd = os.open(path, flags)
        with os.fdopen(fd, "rb") as stream:
            data = stream.read()
    except OSError:
        return None
    actual = sha256(data)
    if actual != expected_sha.lower():
        return None
    return data


def read_pool_body(sha_value: str, pool_ref: str | None) -> tuple[bytes, str] | None:
    expected = sha_value.lower()
    clean = clean_pool_ref(pool_ref)
    if clean:
        if "#" in clean:
            carrier, member = clean.split("#", 1)
            archive = Path(carrier)
            if archive.is_file() and not is_deprecated_path(archive):
                archived = read_pool_archive(archive, {member, "./" + member}, expected)
                if archived is not None:
                    data, member_name = archived
                    return data, f"{archive}#{member_name}"
        direct = Path(clean)
        data = read_verified_file(direct, expected)
        if data is not None:
            return data, str(direct)
        for archive, members in pool_archive_candidates(clean, expected):
            archived = read_pool_archive(archive, members, expected)
            if archived is not None:
                data, member_name = archived
                return data, f"{archive}#{member_name}"
    return None


def read_pre_promotion(member: str, expected_sha: str) -> tuple[bytes, str] | None:
    manifest, _ = prepromotion_rows()
    archive_path = PRESERVATION / str(manifest.get("archive", "pre-promotion-author-inputs.tar.xz"))
    if not archive_path.is_file():
        return None
    with tarfile.open(archive_path, mode="r:xz") as archive:
        candidates = (member, "./" + member, "Sources/" + member.removeprefix("Sources/"))
        for name in candidates:
            try:
                info = archive.getmember(name)
            except KeyError:
                continue
            stream = archive.extractfile(info)
            if stream is None:
                continue
            with stream:
                data = stream.read()
            if sha256(data) != expected_sha.lower():
                raise RuntimeError(f"SHA256 mismatch in {archive_path}#{name}")
            return data, f"{archive_path}#{name}"
    return None


def load_commit_map(explicit: str | None, active: dict[str, Any]) -> Any:
    candidates: list[Path] = []
    if explicit:
        candidates.append(Path(explicit))
    for key in ("commit_map_path", "commit_map"):
        raw = active.get(key)
        values = raw if isinstance(raw, list) else [raw]
        for value in values:
            if isinstance(value, str):
                p = Path(value)
                candidates.append(p if p.is_absolute() else REPO / p)
    candidates.extend((PRESERVATION / "commit-map.json", PRESERVATION / "G" / "commit-map.json", PRESERVATION / "git" / "commit-map.json"))
    for path in candidates:
        if path.is_file():
            if path.suffix == ".jsonl":
                return list(jsonl_rows(path))
            return read_json(path, {})
    return None


def mapped_commit_candidates(active: dict[str, Any], commit_map: Any) -> list[str]:
    direct = (active.get("active_commit_after_history_mapping") or active.get("active_commit")
              or active.get("active_source_commit") or active.get("mapped_active_commit") or active.get("source_commit"))
    found: list[str] = []
    if isinstance(direct, str) and re.fullmatch(r"[0-9a-fA-F]{7,40}", direct):
        found.append(direct)
    if not commit_map:
        return found
    target_names = ("mapped_commit", "target_commit", "active_commit", "resolved_commit", "commit", "to")
    source_names = ("source_commit", "original_commit", "from_commit", "old_commit", "from")

    def walk(node: Any) -> None:
        if isinstance(node, dict):
            for source_key in source_names:
                source = node.get(source_key)
                if isinstance(source, str) and isinstance(direct, str) and direct.startswith(source[:7]):
                    for target_key in target_names:
                        target = node.get(target_key)
                        if isinstance(target, str) and re.fullmatch(r"[0-9a-fA-F]{7,40}", target):
                            found.append(target)
            if isinstance(direct, str):
                for key, value in node.items():
                    if isinstance(key, str) and direct.startswith(key[:7]) and isinstance(value, str) and re.fullmatch(r"[0-9a-fA-F]{7,40}", value):
                        found.append(value)
            for value in node.values():
                walk(value)
        elif isinstance(node, list):
            for value in node:
                walk(value)
    walk(commit_map)
    return list(dict.fromkeys(found))


def read_active_git(rel: str, expected_sha: str, commit_map_path: str | None) -> tuple[bytes, str] | None:
    active = read_json(ACTIVE_SOURCE, {}) or {}
    commit_map = load_commit_map(commit_map_path, active)
    commits = mapped_commit_candidates(active, commit_map)
    for commit in commits:
        env = os.environ.copy()
        env["GIT_OPTIONAL_LOCKS"] = "0"
        env["GIT_NO_REPLACE_OBJECTS"] = "1"
        result = subprocess.run(
            ["/usr/bin/git", "-C", str(REPO), "show", f"{commit}:{rel}"],
            stdout=subprocess.PIPE, stderr=subprocess.PIPE, env=env, check=False,
        )
        if result.returncode == 0 and sha256(result.stdout) == expected_sha.lower():
            return result.stdout, f"git show {commit}:{rel} (active 1.5.17 mapped commit)"
    return None


def legacy_snapshot(commit_prefix: str, relative_path: str, store: str | None) -> tuple[dict[str, Any], dict[str, Any]]:
    commits = [row for row in jsonl_rows(LEGACY / "commits.jsonl") if str(row.get("commit", "")).startswith(commit_prefix) and (store is None or row.get("store") == store)]
    unique = {str(row.get("commit")): row for row in commits}
    if len(unique) != 1:
        raise RuntimeError("legacy commit not found or ambiguous; use a longer prefix and optional --store")
    commit = next(iter(unique.values()))
    snapshot = LEGACY / str(commit.get("snapshot", ""))
    for row in jsonl_rows(snapshot):
        if row.get("path") == relative_path:
            return commit, row
    raise RuntimeError(f"path is not selected in legacy commit {commit.get('commit')}: {relative_path}")


def read_legacy_commit(commit_prefix: str, relative_path: str, store: str | None) -> tuple[bytes, dict[str, Any], str]:
    commit, row = legacy_snapshot(commit_prefix, relative_path, store)
    expected = str(row.get("sha256", ""))
    if not re.fullmatch(r"[0-9a-fA-F]{64}", expected):
        raise RuntimeError("legacy snapshot has no valid SHA256")
    pool_ref = str(LEGACY / "pool" / expected[:2] / expected)
    body = read_pool_body(expected, pool_ref)
    if body is None:
        raise RuntimeError(f"legacy body unavailable from normal pool/archive for {expected}")
    return body[0], {"commit": commit.get("commit"), "store": commit.get("store"), "tree": commit.get("tree"), "path": relative_path, "sha256": expected, "size": row.get("size"), "source": body[1]}, str(row.get("mode"))


def emit_body(data: bytes, metadata: dict[str, Any]) -> None:
    sys.stderr.write(json.dumps(metadata, ensure_ascii=False, sort_keys=True) + "\n")
    sys.stdout.buffer.write(data)


def read_source(args: argparse.Namespace) -> int:
    path = args.source
    source_path_only = path.split("#", 1)[0]
    if not Path(source_path_only).is_absolute():
        raise RuntimeError("--source requires an absolute original path")
    if args.commit and "#" not in path:
        rel = repo_relative(path)
        if rel is None:
            raise RuntimeError("legacy commit paths must be within the BalloonSpace repository")
        data, metadata, _ = read_legacy_commit(args.commit, rel, args.store)
        emit_body(data, metadata)
        return 0

    candidates = source_rows_for_path(path)
    if "#" not in path:
        candidates = add_path_match_candidates(path, candidates)
    if args.sha256:
        candidates = [r for r in candidates if str(r.get("sha256", "")).lower() == args.sha256.lower()]
    by_sha: dict[str, dict[str, Any]] = {}
    for row in candidates:
        sha = str(row.get("sha256", "")).lower()
        if re.fullmatch(r"[0-9a-f]{64}", sha):
            by_sha.setdefault(sha, row)
    if not by_sha:
        raise RuntimeError("no preserved body found for this exact path; use --find to inspect candidates")
    if len(by_sha) > 1:
        choices = [{"sha256": sha, "preservation_kind": row.get("preservation_kind"), "index": row.get("index")} for sha, row in by_sha.items()]
        raise RuntimeError("multiple preserved versions match; rerun with --sha256 VALUE: " + json.dumps(choices, ensure_ascii=False))

    expected, row = next(iter(by_sha.items()))
    body: tuple[bytes, str] | None = None
    if row.get("preservation_kind") == "pre-promotion-author-input":
        rel = str(row.get("archive_member", ""))
        body = read_pre_promotion(rel, expected)
    elif row.get("preservation_kind") == "active-release-input":
        active_manifest, _ = active_rows()
        active_root = str(row.get("active_root") or active_manifest.get("root") or REPO)
        rel = str(row.get("active_relative_path") or repo_relative(path) or "")
        body = read_verified_file(Path(path), expected)
        if body is not None:
            body = (body, path)
        else:
            body = read_active_git(rel, expected, args.commit_map)
    else:
        body = read_pool_body(expected, row.get("pool_path"))
        if body is None and row.get("preservation_kind") == "handover-git-original":
            identity = row.get("git_blob", "")
            if re.fullmatch(r"[0-9a-f]{40}", identity):
                result = subprocess.run(["/usr/bin/git", "-C", str(REPO), "cat-file", "blob", identity],
                                        capture_output=True, env={**os.environ, "GIT_OPTIONAL_LOCKS": "0", "GIT_NO_REPLACE_OBJECTS": "1"})
                if result.returncode == 0 and sha256(result.stdout) == expected:
                    body = (result.stdout, "git blob " + identity)
        pool_ref = clean_pool_ref(row.get("pool_path")) or ""
        if body is None and "active release manifest" in str(row.get("pool_path", "")):
            rel = repo_relative(pool_ref)
            if rel:
                body = read_active_git(rel, expected, args.commit_map)
    if body is None:
        raise RuntimeError(f"body with SHA256 {expected} is unavailable from a normal pool or verified carrier")
    metadata = {
        "source_path": path,
        "sha256": expected,
        "size": row.get("size"),
        "preservation_kind": row.get("preservation_kind"),
        "index": row.get("index"),
        "body_source": body[1],
        "route_conditions_index": str(next((p for p in sorted((PRESERVATION / "runs").glob("*/route-bindings.jsonl"), reverse=True) if p.is_file()), "")),
    }
    emit_body(body[0], metadata)
    return 0


def show_find(fragment: str, limit: int) -> int:
    hits = find_hits(fragment, limit)
    for hit in hits:
        sys.stdout.write(json.dumps(hit, ensure_ascii=False, sort_keys=True) + "\n")
    sys.stderr.write(json.dumps({"matches_returned": len(hits), "limit": limit, "query": fragment}, ensure_ascii=False) + "\n")
    return 0 if hits else 1


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    action = parser.add_mutually_exclusive_group()
    action.add_argument("--find", help="search preserved paths and archive member names by fragment")
    action.add_argument("--source", help="write the verified body for an absolute original path or carrier-path#archive-member")
    parser.add_argument("legacy_args", nargs="*", help="compatibility form: COMMIT PATH [candidate|readback]")
    parser.add_argument("--limit", type=int, default=100, help="maximum --find results (default: 100)")
    parser.add_argument("--sha256", help="select one preserved version when a path has multiple bodies")
    parser.add_argument("--commit", help="legacy Git commit prefix; use with --source to read that historical snapshot")
    parser.add_argument("--store", choices=("candidate", "readback"), help="limit a legacy commit lookup to one store")
    parser.add_argument("--commit-map", help="optional G-agent commit-map path for active 1.5.17 Git recovery")
    args = parser.parse_args()
    try:
        if args.legacy_args:
            if args.find or args.source or len(args.legacy_args) not in (2, 3):
                parser.error("legacy form is COMMIT PATH [candidate|readback] and cannot be combined with --find/--source")
            commit, legacy_path, *store = args.legacy_args
            args.commit = commit
            args.store = store[0] if store else None
            args.source = legacy_path if Path(legacy_path).is_absolute() else str(REPO / legacy_path)
        if not args.find and not args.source:
            parser.error("choose --find, --source, or legacy COMMIT PATH [candidate|readback]")
        if args.find:
            return show_find(args.find, max(1, args.limit))
        return read_source(args)
    except (OSError, RuntimeError, ValueError, tarfile.TarError, lzma.LZMAError) as exc:
        sys.stderr.write(f"error: {exc}\n")
        return 2


if __name__ == "__main__":
    raise SystemExit(main())
