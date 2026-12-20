#!/usr/bin/env python3
"""Read-only lookup of conserved Git identities and historical document paths."""
from __future__ import annotations

import argparse
from functools import lru_cache
import json
import lzma
import os
from pathlib import Path
import re
import subprocess

GIT = "/usr/bin/git"
AUDIT = Path("data/investigations/project-cleanup-audit-20261115")
OID = re.compile(r"^[0-9a-fA-F]{7,40}$")


def read_json(path: Path):
    with (lzma.open(path, "rt", encoding="utf-8") if path.suffix == ".xz" else path.open(encoding="utf-8")) as stream:
        return json.load(stream)


def git_read(root: Path, *args: str) -> str | None:
    result = subprocess.run(
        [GIT, "-C", str(root), *args], capture_output=True, text=True,
        env={**os.environ, "GIT_OPTIONAL_LOCKS": "0", "GIT_NO_REPLACE_OBJECTS": "1"},
    )
    return result.stdout.strip() if result.returncode == 0 else None


@lru_cache(maxsize=4)
def mapping_stages(root_name: str):
    root = Path(root_name)
    stages = []
    for name, canonical, fallback in (
        ("20261030T041459Z", Path("data/investigations/external-agent-handover-20261030/git-cleanup-20261030T041459Z/ID-MAPPINGS.json"), AUDIT / "followup-review/raw/map-20261030.json.xz"),
        ("20261030T060601Z", Path("data/investigations/external-agent-handover-20261030/git-cleanup-20261030T060601Z/ID-MAPPINGS.json"), AUDIT / "followup-review/raw/map-060601.json.xz"),
    ):
        relative = canonical if (root / canonical).is_file() else fallback
        data = read_json(root / relative)
        stages.append({"name": name, "source": str(relative), "commit": data["old_to_new_commits"],
                       "tree": data["old_to_new_trees"], "tag": data.get("old_to_new_tags", {}),
                       "refs": data.get("refs", {})})
    final = AUDIT / "execution/git-transaction/run-final"
    tree_index = Path("data/indexes/git-tree-map-20261115.json")
    if not (root / tree_index).is_file():
        tree_index = final / "tree-map.json.xz"
    refs = read_json(root / final / "ref-map.json")
    stages.append({"name": "20261115", "source": str(final),
                   "commit": read_json(root / final / "commit-map.json"),
                   "tree": read_json(root / tree_index), "tree_source": str(tree_index), "tag": {},
                   "refs": {r["old_ref"]: {"old": r["old_oid"], "new": r["new_oid"],
                                            "new_ref": r["new_ref"]} for r in refs}})
    return stages


def map_oid(root: Path, value: str, kind: str) -> tuple[str, list[dict]]:
    current, chain = value, []
    for stage in mapping_stages(str(root)):
        mapped = stage[kind].get(current)
        if mapped and mapped != current:
            chain.append({"stage": stage["name"], "from": current, "to": mapped,
                          "source": stage.get("tree_source", stage["source"]) if kind == "tree" else stage["source"]})
            current = mapped
    return current, chain


def resolve_identity(root: Path, value: str, kind: str | None = None) -> dict:
    """Resolve in the main Git identity space; never mutates refs or restores objects."""
    root = Path(root).resolve()
    stages = mapping_stages(str(root))
    if not OID.fullmatch(value):
        names = [value] if value.startswith("refs/") else [value, "refs/heads/" + value, "refs/tags/" + value]
        historical = []
        for stage in stages:
            for name in names:
                if name in stage["refs"]:
                    historical.append({"stage": stage["name"], "ref": name, **stage["refs"][name]})
        current = git_read(root, "rev-parse", "--verify", "--end-of-options", value)
        if not (current and re.fullmatch(r"[0-9a-f]{40}", current)) and (not value.startswith("refs/") or value.startswith("refs/heads/")):
            conserved = "refs/conservation/branches-20261118/" + value.removeprefix("refs/heads/")
            current = git_read(root, "rev-parse", "--verify", "--end-of-options", conserved)
        if current and re.fullmatch(r"[0-9a-f]{40}", current):
            result = resolve_identity(root, current, kind)
            result.update(query=value, current_ref_oid=current, historical_ref_points=historical)
            return result
        if not historical:
            raise ValueError("Unknown main Git ref or identity: " + value)
        first = historical[0]["old"]
        result = resolve_identity(root, first, kind)
        result.update(query=value, current_ref_oid=None, historical_ref_points=historical)
        return result
    prefix = value.lower()
    candidates: dict[str, set[str]] = {}
    for stage in stages:
        for object_kind in ("commit", "tree", "tag"):
            for old, new in stage[object_kind].items():
                for identity in (old, new):
                    if identity.startswith(prefix):
                        candidates.setdefault(identity, set()).add(object_kind)
    physical = git_read(root, "rev-parse", "--disambiguate=" + prefix) or ""
    for identity in physical.splitlines():
        object_kind = git_read(root, "cat-file", "-t", identity)
        if object_kind:
            candidates.setdefault(identity, set()).add(object_kind)
    if kind:
        candidates = {k: v for k, v in candidates.items() if kind in v}
    if not candidates:
        raise ValueError("No conserved " + (kind or "object") + " identity matches " + value)
    if len(candidates) != 1:
        raise ValueError("Ambiguous identity prefix; use a full ID: " + json.dumps(sorted(candidates)))
    original, kinds = next(iter(candidates.items()))
    selected = kind or next((k for k in ("commit", "tree", "tag", "blob") if k in kinds))
    final, chain = map_oid(root, original, selected) if selected != "blob" else (original, [])
    actual_type = git_read(root, "cat-file", "-t", final)
    return {"query": value, "store": "main", "kind": selected, "original_oid": original,
            "resolved_oid": final, "mapping_chain": chain,
            "original_physical_type": git_read(root, "cat-file", "-t", original),
            "resolved_physical_type": actual_type, "readable": actual_type == selected}


def resolve_commit(root: Path, oid: str) -> str:
    result = resolve_identity(root, oid, "commit")
    if not result["readable"]:
        raise ValueError("Mapped commit is not physically readable: " + result["resolved_oid"])
    return result["resolved_oid"]


def legacy_identity(root: Path, prefix: str, store: str | None) -> dict:
    if not OID.fullmatch(prefix):
        raise ValueError("Legacy lookup requires a full ID or at least seven hexadecimal characters")
    path = root / AUDIT / "preservation/legacy-git/commits.jsonl"
    if not path.is_file():
        path = path.with_name(path.name + ".xz")
    with (lzma.open(path, "rt", encoding="utf-8") if path.suffix == ".xz" else path.open()) as stream:
        rows = [r for line in stream if (r := json.loads(line)).get("commit", "").startswith(prefix.lower())
                and (store is None or r.get("store") == store)]
    if not rows:
        raise ValueError("No legacy-store commit matches " + prefix)
    return {"store": "legacy", "query": prefix, "matches": rows,
            "reader": str(AUDIT / "preservation/read_preserved_source.py"),
            "note": "Independent Git snapshots; do not treat these IDs as main-store history."}


def locate_path(root: Path, value: str) -> dict:
    """Locate current and frozen document contexts and any exact cleanup migration."""
    original, _, fragment = value.partition("#")
    path = Path(original)
    if path.is_absolute():
        try:
            original = path.relative_to(root).as_posix()
        except ValueError:
            pass
    result = {"query": value, "original_path": original, "fragment": fragment, "locations": []}
    current = root / original
    if "__deprecated" not in Path(original).parts and current.exists():
        result["locations"].append({"kind": "current", "path": original})
    mapping = root / "data/indexes/document-history-map.json"
    if mapping.is_file():
        for entry in read_json(mapping).get("files", []):
            if entry["original_path"] == original:
                result["locations"].append({"kind": "frozen-document", "path": entry["snapshot_path"],
                                            "sha256": entry["sha256"], "original_context": original,
                                            "fragment": fragment})
    handover = root / "data/indexes/handover-migrations-20261116.json"
    if handover.is_file():
        for entry in read_json(handover).get("records", []):
            if entry["source"] == original:
                result["locations"].append({"kind": "historical-handover", "path": entry["destination"],
                                            "sha256": entry["sha256"], "git_blob": entry["git_blob"],
                                            "original_context": original, "fragment": fragment})
    migration = root / "data/indexes/structure-migrations-20261116.json"
    if migration.is_file():
        migration_data = read_json(migration)
        entries = list(migration_data.get("records", []))
        details = migration_data.get("details_file")
        # The tracked records stand alone. A restored audit can supply more detail.
        path = root / details if details else None
        if path and not path.is_file() and path.suffix != ".xz":
            path = path.with_name(path.name + ".xz")
        if path and path.is_file():
            with (lzma.open(path, "rt", encoding="utf-8") if path.suffix == ".xz" else path.open()) as stream:
                known = {entry["source"] for entry in entries}
                for line in stream:
                    entry = json.loads(line)
                    if entry["source"] not in known:
                        entries.append(entry)
        for entry in entries:
            source = entry["source"]
            if original == source or original.startswith(source.rstrip("/") + "/"):
                if "__deprecated" in Path(entry.get("destination", "")).parts:
                    result["locations"].append({"kind": "retired", "source": source,
                                                "migration_kind": entry.get("kind")})
                else:
                    result["locations"].append({**entry, "kind": "cleanup-migration", "migration_kind": entry.get("kind")})
    result["preserved_source_reader"] = str(AUDIT / "preservation/read_preserved_source.py")
    result["source_lookup"] = ["python3", result["preserved_source_reader"], "--source",
                               str(root / original) if not Path(original).is_absolute() else original]
    return result


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("value", nargs="?")
    parser.add_argument("--root", type=Path, default=Path(__file__).resolve().parents[2])
    parser.add_argument("--kind", choices=("commit", "tree", "tag", "blob"))
    parser.add_argument("--store", choices=("main", "legacy", "gitai"), default="main")
    parser.add_argument("--legacy-store", choices=("candidate", "readback"))
    parser.add_argument("--path", help="Original project path, optionally with a historical fragment")
    args = parser.parse_args()
    root = args.root.resolve()
    try:
        if args.path:
            result = locate_path(root, args.path)
        elif args.store == "gitai":
            result = {"store": "gitai", "manual_restoration_entry": "data/archives/gitai-current-preservation-20261014/README.md",
                      "note": "Opaque namespaces retain their original paths and explicit restoration procedure."}
        elif not args.value:
            parser.error("provide an identity or --path")
        elif args.store == "legacy":
            result = legacy_identity(root, args.value, args.legacy_store)
        else:
            result = resolve_identity(root, args.value, args.kind)
        print(json.dumps(result, ensure_ascii=False, indent=2))
        return 0
    except (OSError, ValueError, KeyError, lzma.LZMAError) as exc:
        parser.exit(2, "error: " + str(exc) + "\n")


if __name__ == "__main__":
    raise SystemExit(main())
