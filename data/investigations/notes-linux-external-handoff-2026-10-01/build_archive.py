#!/usr/bin/env python3
"""Build and audit the Notes Linux handoff archive from package-manifest.json."""
import hashlib
import json
import os
import re
import shlex
import subprocess
import sys
import tarfile
import tempfile
import time
from pathlib import Path, PurePosixPath

ROOT = Path(__file__).resolve().parents[3]
HANDOFF = ROOT / "data/investigations/notes-linux-external-handoff-2026-10-01"
MANIFEST_PATH = HANDOFF / "package-manifest.json"
AUDIT_PATH = HANDOFF / "archive-audit.json"
ARCHIVE = ROOT / "exports/BalloonSpace-Notes-linux-handoff-5621d86-2026-10-01.tar.xz"
BASE = "714bf8d04bf8d380e200f73e54d29854df7444e1"
TARGET = "5621d86ab84daa4de6357b1df440e40b59c2c19a"
SECRET_PATTERNS = [
    ("private-key", re.compile(r"-----BEGIN (?:RSA |EC |OPENSSH |DSA )?PRIVATE KEY-----")),
    ("aws-access-key", re.compile(r"\b(?:AKIA|ASIA)[A-Z0-9]{16}\b")),
    ("github-token", re.compile(r"\b(?:gh[pousr]_[A-Za-z0-9]{30,}|github_pat_[A-Za-z0-9_]{40,})\b")),
    ("slack-token", re.compile(r"\bxox[baprs]-[A-Za-z0-9-]{20,}\b")),
    ("bearer-credential", re.compile(r"(?i)\bBearer\s+[A-Za-z0-9._~+/=-]{20,}")),
    ("credential-assignment", re.compile(r"(?i)(?:password|passwd|secret|api[_-]?key|access[_-]?token|refresh[_-]?token)\s*[\"']?\s*[:=]\s*[\"']?[A-Za-z0-9._~+/=-]{16,}")),
]


def sha256(data):
    return hashlib.sha256(data).hexdigest()


def persist(audit):
    tmp = AUDIT_PATH.with_suffix(".json.tmp")
    tmp.write_text(json.dumps(audit, ensure_ascii=False, indent=2) + "\n")
    tmp.replace(AUDIT_PATH)


def main():
    audit = {"date": "2026-10-01", "archive": str(ARCHIVE.relative_to(ROOT)), "manifest": str(MANIFEST_PATH.relative_to(ROOT)), "steps": [], "credentialScan": {}, "members": [], "result": "running"}
    manifest_bytes = MANIFEST_PATH.read_bytes()
    manifest = json.loads(manifest_bytes)
    entries = manifest["files"]
    failures = []
    total = 0
    for entry in entries:
        rel = entry["path"]
        p = ROOT / rel
        if not p.is_file():
            failures.append({"path": rel, "error": "missing-or-not-file"})
            continue
        data = p.read_bytes()
        total += len(data)
        if len(data) != entry["bytes"] or sha256(data) != entry["sha256"]:
            failures.append({"path": rel, "error": "manifest-size-or-sha-mismatch"})
    audit["steps"].append({"name": "manifest-file-verification", "command": "Python read each package-manifest.json files entry; compare existence, bytes, SHA-256", "exitCode": 1 if failures else 0, "entryCount": len(entries), "totalBytes": total, "failures": failures})
    if failures:
        audit["result"] = "failed"
        persist(audit)
        return 1

    scan_hits = []
    scan_paths = [e["path"] for e in entries] + [str(MANIFEST_PATH.relative_to(ROOT))]
    for rel in scan_paths:
        raw = (ROOT / rel).read_bytes()
        text = raw.decode("utf-8", errors="ignore")
        for rule, pattern in SECRET_PATTERNS:
            for match in pattern.finditer(text):
                line = text.count("\n", 0, match.start()) + 1
                scan_hits.append({"path": rel, "line": line, "rule": rule, "matchedValue": "[redacted]"})
    audit["credentialScan"] = {"method": "content scan for private-key headers, AWS access-key forms, GitHub/Slack token forms, bearer credentials, and credential assignments", "scannedFileCount": len(scan_paths), "hits": scan_hits, "exitCode": 1 if scan_hits else 0}
    if scan_hits:
        audit["steps"].append({"name": "credential-format-scan", "command": "Python regex scan of all manifest files and package manifest; matched values redacted", "exitCode": 1, "hitCount": len(scan_hits)})
        audit["result"] = "failed-credential-review-required"
        persist(audit)
        return 2
    audit["steps"].append({"name": "credential-format-scan", "command": "Python regex scan of all manifest files and package manifest; matched values redacted", "exitCode": 0, "hitCount": 0})

    if ARCHIVE.exists():
        audit["steps"].append({"name": "archive-create", "command": "refused to overwrite existing archive", "exitCode": 1})
        audit["result"] = "failed-existing-archive"
        persist(audit)
        return 3
    ARCHIVE.parent.mkdir(parents=True, exist_ok=True)
    names = [e["path"] for e in entries] + [str(MANIFEST_PATH.relative_to(ROOT))]
    for name in names:
        q = PurePosixPath(name)
        if q.is_absolute() or ".." in q.parts or "" in q.parts:
            audit["steps"].append({"name": "member-path-check", "command": "validate relative POSIX archive member paths", "exitCode": 1, "badPath": name})
            audit["result"] = "failed-path-check"
            persist(audit)
            return 4
    list_hash = sha256(("\n".join(names) + "\n").encode())
    audit["steps"].append({"name": "member-path-check", "command": "validate relative POSIX archive member paths", "exitCode": 0, "memberCount": len(names), "memberListSHA256": list_hash})

    with tempfile.NamedTemporaryFile(mode="w", encoding="utf-8", prefix="notes-handoff-members-", suffix=".txt", delete=False) as f:
        f.write("\n".join(names) + "\n")
        list_path = f.name
    command = f"tar -cf - -T {shlex.quote(list_path)} | nice -n 19 xz -9e -T2 --memlimit-compress=2GiB > {shlex.quote(str(ARCHIVE))}"
    started = time.time()
    proc = subprocess.run(["/bin/bash", "-o", "pipefail", "-c", command], cwd=ROOT, env={**os.environ, "XZ_OPT": ""}, capture_output=True, text=True)
    Path(list_path).unlink(missing_ok=True)
    step = {"name": "archive-create", "command": command, "exitCode": proc.returncode, "durationSeconds": round(time.time() - started, 3), "stdout": proc.stdout[-2000:], "stderr": proc.stderr[-4000:]}
    if ARCHIVE.exists():
        b = ARCHIVE.read_bytes()
        step.update({"archiveBytes": len(b), "archiveSHA256": sha256(b)})
    audit["steps"].append(step)
    persist(audit)
    if proc.returncode:
        audit["result"] = "failed-compression"
        persist(audit)
        return proc.returncode

    expected = set(names)
    found = []
    seen = set()
    member_errors = []
    started = time.time()
    try:
        with tarfile.open(ARCHIVE, mode="r|xz") as tf:
            for member in tf:
                name = member.name
                q = PurePosixPath(name)
                if q.is_absolute() or ".." in q.parts:
                    member_errors.append({"path": name, "error": "path-traversal"})
                    continue
                if name in seen:
                    member_errors.append({"path": name, "error": "duplicate-member"})
                    continue
                seen.add(name)
                if name not in expected:
                    member_errors.append({"path": name, "error": "unexpected-member"})
                    continue
                if not member.isfile():
                    member_errors.append({"path": name, "error": "non-file-member"})
                    continue
                f = tf.extractfile(member)
                if f is None:
                    member_errors.append({"path": name, "error": "unreadable-member"})
                    continue
                h = hashlib.sha256()
                size = 0
                while True:
                    block = f.read(1024 * 1024)
                    if not block:
                        break
                    h.update(block)
                    size += len(block)
                expected_entry = next((x for x in entries if x["path"] == name), None)
                if name == str(MANIFEST_PATH.relative_to(ROOT)):
                    expected_size = len(manifest_bytes)
                    expected_sha = sha256(manifest_bytes)
                else:
                    expected_size = expected_entry["bytes"] if expected_entry else -1
                    expected_sha = expected_entry["sha256"] if expected_entry else ""
                member_result = {"path": name, "bytes": size, "sha256": h.hexdigest(), "matchesManifest": size == expected_size and h.hexdigest() == expected_sha}
                found.append(member_result)
                if not member_result["matchesManifest"]:
                    member_errors.append({"path": name, "error": "extracted-content-mismatch"})
    except Exception as exc:
        member_errors.append({"error": "archive-stream-read-failed", "type": type(exc).__name__, "message": str(exc)[:500]})
    missing = sorted(expected - seen)
    if missing:
        member_errors.append({"error": "missing-members", "paths": missing})
    audit["members"] = found
    audit["steps"].append({"name": "stream-extract-and-member-audit", "command": "Python tarfile r|xz streamed each member; checked exact member set, relative paths, file type, byte count, SHA-256", "exitCode": 1 if member_errors else 0, "durationSeconds": round(time.time() - started, 3), "memberCount": len(found), "errors": member_errors})
    if ARCHIVE.exists():
        b = ARCHIVE.read_bytes()
        audit["archiveBytes"] = len(b)
        audit["archiveSHA256"] = sha256(b)
    audit["result"] = "passed" if not member_errors else "failed-member-audit"
    persist(audit)
    return 0 if not member_errors else 5


if __name__ == "__main__":
    raise SystemExit(main())
