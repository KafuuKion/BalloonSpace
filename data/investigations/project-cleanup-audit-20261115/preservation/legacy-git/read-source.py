#!/usr/bin/env python3
"""Print one saved legacy source: read-source.py COMMIT PATH [candidate|readback]."""
from __future__ import annotations

import hashlib
import json
import lzma
import sys
import tarfile
from pathlib import Path


ROOT = Path(__file__).resolve().parent


def open_snapshot(path: Path):
    if path.is_file():
        return path.open("r", encoding="utf-8")
    compressed = Path(str(path) + ".xz")
    if compressed.is_file():
        return lzma.open(compressed, "rt", encoding="utf-8")
    raise RuntimeError(f"snapshot not found: {path} or {compressed}")


def read_body(sha: str) -> bytes:
    if len(sha) != 64 or any(ch not in "0123456789abcdef" for ch in sha.lower()):
        raise RuntimeError(f"invalid SHA256 in snapshot: {sha}")
    digest = sha.lower()
    direct = ROOT / "pool" / digest[:2] / digest
    if direct.is_file() and "__deprecated" not in direct.parts:
        body = direct.read_bytes()
        if hashlib.sha256(body).hexdigest() != digest:
            raise RuntimeError(f"SHA256 mismatch: {direct}")
        return body

    archive_path = ROOT / "pool.tar.xz"
    if not archive_path.is_file():
        raise RuntimeError(f"normal pool archive not found: {archive_path}")
    suffixes = (f"{digest[:2]}/{digest}", f"pool/{digest[:2]}/{digest}")
    with tarfile.open(archive_path, mode="r|xz") as archive:
        for member in archive:
            normalized = member.name.replace("\\", "/").lstrip("./")
            if not member.isfile() or not any(normalized == s or normalized.endswith("/" + s) for s in suffixes):
                continue
            stream = archive.extractfile(member)
            if stream is None:
                continue
            with stream:
                body = stream.read()
            if hashlib.sha256(body).hexdigest() != digest:
                raise RuntimeError(f"SHA256 mismatch in {archive_path}#{member.name}")
            return body
    raise RuntimeError(f"body not found in normal pool archive: {digest}")


def main() -> int:
    if len(sys.argv) not in (3, 4):
        raise SystemExit("Usage: read-source.py COMMIT PATH [candidate|readback]")
    prefix, wanted_path = sys.argv[1:3]
    store = sys.argv[3] if len(sys.argv) == 4 else None
    if store not in (None, "candidate", "readback"):
        raise SystemExit("STORE must be candidate or readback")

    commits_path = ROOT / "commits.jsonl"
    commits = [json.loads(line) for line in commits_path.read_text(encoding="utf-8").splitlines()]
    matches = [row for row in commits if row.get("commit", "").startswith(prefix) and (store is None or row.get("store") == store)]
    unique = {row["commit"]: row for row in matches}
    if len(unique) != 1:
        raise SystemExit("Commit not found or ambiguous")
    commit = next(iter(unique.values()))

    snapshot = ROOT / commit["snapshot"]
    with open_snapshot(snapshot) as stream:
        for line in stream:
            row = json.loads(line)
            if row.get("path") == wanted_path:
                sys.stdout.buffer.write(read_body(str(row.get("sha256", ""))))
                return 0
    raise SystemExit("Path not selected; check review-paths.jsonl and selection rules")


if __name__ == "__main__":
    try:
        raise SystemExit(main())
    except (OSError, RuntimeError, lzma.LZMAError, tarfile.TarError) as exc:
        sys.stderr.write(f"error: {exc}\n")
        raise SystemExit(2)
