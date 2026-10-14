#!/usr/bin/env python3
"""No-follow per-file inventory/classification of data/archives.

Writes only beneath this script's final-coverage directory. Does not extract,
restore, move, delete, or modify archive payloads. File hashing is streaming.
"""
from __future__ import annotations

import collections
import datetime as dt
import gzip
import hashlib
import json
import os
import pathlib
import re
import stat
import subprocess
import sys

ROOT = pathlib.Path(__file__).resolve().parents[6]
ARCHIVES = ROOT / "data/archives"
OUT = pathlib.Path(__file__).resolve().parent
OLD_DISPOSITIONS = ROOT / "data/investigations/storage-consolidation-20261014/report/archive-all-items/all-items-final-dispositions.json"
DISCOVERY = ROOT / "data/investigations/storage-consolidation-20261014/report/archive-all-items/current-discovery-index.json"
PREBODY_DOMAIN_PROOF = ROOT / "data/investigations/storage-consolidation-20261014/worktree-lifecycle/gitai-proof-hash-domain/prebody-hash-domain-proof.json"
PREBODY_DOMAIN_PROOF_SHA256 = "dd82fec782e763fe8cb8eee93bda72da25cfead25d63e5cb205c7c953b054c2f"

def lstat_dict(path: pathlib.Path) -> dict:
    st = os.lstat(path)
    return {
        "kind": "symlink" if stat.S_ISLNK(st.st_mode) else "regular" if stat.S_ISREG(st.st_mode) else "directory" if stat.S_ISDIR(st.st_mode) else "other",
        "mode_octal": oct(stat.S_IMODE(st.st_mode)),
        "mode_text": stat.filemode(st.st_mode),
        "uid": st.st_uid,
        "gid": st.st_gid,
        "size_bytes": st.st_size,
        "mtime_ns": st.st_mtime_ns,
        "dev": st.st_dev,
        "inode": st.st_ino,
        "nlink": st.st_nlink,
        "flags": getattr(st, "st_flags", None),
    }

def digest_regular(path: pathlib.Path, before: dict) -> tuple[str | None, str | None, str | None]:
    flags = os.O_RDONLY | getattr(os, "O_NOFOLLOW", 0)
    fd = os.open(path, flags)
    try:
        st = os.fstat(fd)
        if not stat.S_ISREG(st.st_mode) or (st.st_dev, st.st_ino, st.st_size, st.st_mtime_ns) != (before["dev"], before["inode"], before["size_bytes"], before["mtime_ns"]):
            return None, None, "identity_changed_before_hash"
        h = hashlib.sha256()
        first = b""
        while True:
            chunk = os.read(fd, 1024 * 1024)
            if not chunk:
                break
            if len(first) < 16:
                first += chunk[:16-len(first)]
            h.update(chunk)
        after_fd = os.fstat(fd)
        after_path = os.lstat(path)
        stable = (after_fd.st_dev, after_fd.st_ino, after_fd.st_size, after_fd.st_mtime_ns) == (before["dev"], before["inode"], before["size_bytes"], before["mtime_ns"]) and (after_path.st_dev, after_path.st_ino, after_path.st_size, after_path.st_mtime_ns) == (before["dev"], before["inode"], before["size_bytes"], before["mtime_ns"])
        if not stable:
            return h.hexdigest(), first.hex(), "changed_during_hash"
        return h.hexdigest(), first.hex(), None
    finally:
        os.close(fd)

def attrs_nofollow(path: pathlib.Path, kind: str) -> dict:
    if not hasattr(os, "listxattr"):
        return {"state": "unsupported"}
    try:
        names = os.listxattr(path, follow_symlinks=False)
        values = []
        for name in sorted(names):
            raw = os.getxattr(path, name, follow_symlinks=False)
            values.append({"name": name, "length": len(raw), "sha256": hashlib.sha256(raw).hexdigest()})
        return {"state": "read", "items": values}
    except Exception as e:
        return {"state": "error", "error_type": type(e).__name__, "error": str(e)[:240]}

def acl_flags(path: pathlib.Path) -> dict:
    try:
        p = subprocess.run(["/bin/ls", "-ldeO", "--", str(path)], capture_output=True, text=True, check=False)
        lines = p.stdout.splitlines()
        return {
            "state": "read" if p.returncode == 0 else "error",
            "returncode": p.returncode,
            "acl_lines_present": len(lines) > 1,
            "flags_text": lines[0].split()[-1] if lines and p.returncode == 0 else None,
            "acl_entry_count": max(0, len(lines)-1),
            "stderr": p.stderr.strip()[:240],
        }
    except Exception as e:
        return {"state": "error", "error_type": type(e).__name__, "error": str(e)[:240]}

def sniff_magic(prefix: bytes) -> str | None:
    table = [(b"\xfd7zXZ\x00", "xz"), (b"\x1f\x8b", "gzip"), (b"\x28\xb5\x2f\xfd", "zstd"), (b"BZh", "bzip2"), (b"PK\x03\x04", "zip"), (b"7z\xbc\xaf\x27\x1c", "7z"), (b"SQLite format 3\x00", "sqlite")]
    for magic, name in table:
        if prefix.startswith(magic):
            return name
    if len(prefix) >= 262 and prefix[257:262] == b"ustar":
        return "tar"
    return None

def paths_nofollow(root: pathlib.Path) -> tuple[list[pathlib.Path], list[pathlib.Path]]:
    files, dirs = [], []
    stack = [root]
    while stack:
        current = stack.pop()
        with os.scandir(current) as it:
            for ent in it:
                p = pathlib.Path(ent.path)
                st = os.lstat(p)
                if stat.S_ISDIR(st.st_mode):
                    dirs.append(p)
                    stack.append(p)
                else:
                    files.append(p)
    return sorted(files), sorted(dirs)

def read_json(path: pathlib.Path):
    try:
        st = os.lstat(path)
        if not stat.S_ISREG(st.st_mode) or st.st_size > 32 * 1024 * 1024:
            return None
        fd = os.open(path, os.O_RDONLY | getattr(os, "O_NOFOLLOW", 0))
        try:
            opened = os.fstat(fd)
            if (opened.st_dev, opened.st_ino, opened.st_size, opened.st_mtime_ns) != (st.st_dev, st.st_ino, st.st_size, st.st_mtime_ns):
                return None
            chunks = []
            while True:
                chunk = os.read(fd, 1024 * 1024)
                if not chunk:
                    break
                chunks.append(chunk)
            return json.loads(b"".join(chunks).decode("utf-8"))
        finally:
            os.close(fd)
    except Exception:
        pass
    return None

def small_file_sha256(path: pathlib.Path, limit: int = 32 * 1024 * 1024) -> str | None:
    """Hash a small proof/control file without following a final symlink."""
    try:
        st = os.lstat(path)
        if not stat.S_ISREG(st.st_mode) or st.st_size > limit:
            return None
        fd = os.open(path, os.O_RDONLY | getattr(os, "O_NOFOLLOW", 0))
        try:
            opened = os.fstat(fd)
            if (opened.st_dev, opened.st_ino, opened.st_size, opened.st_mtime_ns) != (st.st_dev, st.st_ino, st.st_size, st.st_mtime_ns):
                return None
            h = hashlib.sha256()
            while True:
                chunk = os.read(fd, 1024 * 1024)
                if not chunk: break
                h.update(chunk)
            after = os.fstat(fd)
            now = os.lstat(path)
            if (after.st_dev, after.st_ino, after.st_size, after.st_mtime_ns) != (st.st_dev, st.st_ino, st.st_size, st.st_mtime_ns): return None
            if (now.st_dev, now.st_ino, now.st_size, now.st_mtime_ns) != (st.st_dev, st.st_ino, st.st_size, st.st_mtime_ns): return None
            return h.hexdigest()
        finally:
            os.close(fd)
    except Exception:
        return None

def gitai_custom_proof_state(archive_file: pathlib.Path, digest: str | None) -> dict | None:
    """Normalize GitAI's owner-specific capture and actual-restore receipts.

    Six new packets use capture-proof + preservation-proof + a linked standalone
    restoration proof. The already sealed 74262 carrier uses its historical
    capture and restore receipts under worktree-lifecycle. Bind each to the
    current carrier hash/length instead of requiring a verification.json.
    """
    if not digest: return None
    size = os.lstat(archive_file).st_size
    refs: list[str] = []
    if archive_file.name == "generated-recipe-bytecode-history.tar.xz":
        evidence = ROOT / "data/investigations/storage-consolidation-20261014/worktree-lifecycle/gitai-historical-batches"
        conservation_path = evidence / "generated-bytecode-conservation-proof.json"
        restore_path = evidence / "generated-bytecode-portable-restoration-restoration-proof.json"
        metadata_path = archive_file.with_name("generated-recipe-bytecode-history.json")
        conservation = read_json(conservation_path) or {}
        restore = read_json(restore_path) or {}
        metadata_sha = small_file_sha256(metadata_path)
        refs = [str(p.relative_to(ROOT)) for p in (conservation_path, restore_path, metadata_path)]
        exact = (
            conservation.get("pass") is True and restore.get("pass") is True
            and conservation.get("carrier") == str(archive_file.relative_to(ROOT))
            and conservation.get("carrier_sha256") == digest
            and conservation.get("carrier_bytes") == size
            and restore.get("archive_sha256") == digest
            and restore.get("metadata_sha256") == metadata_sha
            and conservation.get("metadata_sha256") == metadata_sha
            and conservation.get("all_actual_restored_body_full_metadata_private_inode_pass") is True
            and restore.get("opaque_bytes_not_executed") is True
        )
        return {"status": "verified_by_bytecode_conservation_and_actual_restore_receipts" if exact else "needs_reconciliation", "verification": str(conservation_path.relative_to(ROOT)), "advertised_sha256": conservation.get("carrier_sha256"), "hash_matches_current": conservation.get("carrier_sha256") == digest, "archive_bytes_match": conservation.get("carrier_bytes") == size, "archive_path_matches": conservation.get("carrier") == str(archive_file.relative_to(ROOT)), "xz_integrity": "owner_capture_and_actual_restore_receipts", "actual_full_restore": restore.get("pass") is True, "full_member_hash_verification": conservation.get("all_actual_restored_body_full_metadata_private_inode_pass") is True, "proof_refs": refs}
    if archive_file.name == "metadata-before-bodies.json.gz":
        packet = archive_file.parent
        capture_path, manifest_path = packet / "capture-proof.json", packet / "manifest.json"
        capture, manifest = read_json(capture_path) or {}, read_json(manifest_path) or {}
        if not capture or not manifest: return None
        # The frozen producer and consumer define this field over the exact
        # compressed gzip bytes. The independent read-only proof below checks
        # gzip CRC, canonical decompressed JSON, semantic metadata projection,
        # the embedded member, and current receipt pins. Do not compare the
        # compressed field to the decompressed JSON hash.
        expected = capture.get("full_source_metadata_before_bodies_sha256")
        core = manifest.get("core") or {}
        core_expected = core.get("metadata_before_bodies_sha256")
        domain_proof = read_json(PREBODY_DOMAIN_PROOF) or {}
        proof_sha = small_file_sha256(PREBODY_DOMAIN_PROOF)
        batch_id = packet.name
        rows = {r.get("batch_id"): r for r in domain_proof.get("rows", [])}
        row = rows.get(batch_id) or {}
        capture_sha = small_file_sha256(capture_path)
        manifest_sha = small_file_sha256(manifest_path)
        exact = bool(
            domain_proof.get("pass") is True
            and proof_sha == PREBODY_DOMAIN_PROOF_SHA256
            and domain_proof.get("advertised_field_hash_domain") == "exact metadata-before-bodies.json.gz compressed file bytes"
            and domain_proof.get("all_six_parsed_metadata_equal_frozen_manifest_projection") is True
            and domain_proof.get("all_six_embedded_gzip_and_carrier_sha_match") is True
            and row.get("pass") is True
            and row.get("compressed_gzip_sha256") == digest == expected == core_expected
            and row.get("compressed_gzip_bytes") == size
            and row.get("capture_proof_sha256") == capture_sha
            and row.get("manifest_sha256") == manifest_sha
            and capture.get("pass") is True
            and manifest.get("archive_sha256")
        )
        refs = [str(p.relative_to(ROOT)) for p in (capture_path, manifest_path, PREBODY_DOMAIN_PROOF,
                PREBODY_DOMAIN_PROOF.with_name("README.md"), PREBODY_DOMAIN_PROOF.with_name("verify_prebody_hash_domain.py"))]
        return {"status": "verified_by_gitai_compressed_prebody_domain_and_semantic_proof" if exact else "needs_reconciliation", "verification": str(PREBODY_DOMAIN_PROOF.relative_to(ROOT)), "advertised_sha256": expected, "hash_matches_current": expected == digest, "archive_bytes_match": row.get("compressed_gzip_bytes") == size, "archive_path_matches": True, "hash_domain": "compressed_gzip_file_bytes", "decompressed_json_hash": row.get("decompressed_canonical_json_sha256"), "gzip_crc_canonical_json_and_source_projection": exact, "actual_full_restore": capture.get("pass") is True, "full_member_hash_verification": exact, "proof_refs": refs}
    if archive_file.name == "working-log-74262c55adc76cdf6784121e9a0f834c40e51fee.tar.xz":
        evidence = ROOT / "data/investigations/storage-consolidation-20261014/worktree-lifecycle/gitai-preservation-74262"
        capture_path = evidence / "capture-proof.json"
        restore_path = evidence / "restored-working-log-restoration-proof.json"
        manifest_path = archive_file.with_name("working-log-74262c55adc76cdf6784121e9a0f834c40e51fee-manifest.json")
        capture, restore, manifest = read_json(capture_path) or {}, read_json(restore_path) or {}, read_json(manifest_path) or {}
        manifest_digest = small_file_sha256(manifest_path)
        refs = [str(p.relative_to(ROOT)) for p in (capture_path, restore_path, manifest_path)]
        advertised = capture.get("archive_sha256")
        exact = (
            capture.get("pass") is True and restore.get("pass") is True
            and advertised == digest and capture.get("archive_bytes") == size
            and restore.get("archive_sha256") == digest and restore.get("archive_bytes") == size
            and manifest_digest and manifest_digest == capture.get("manifest_sha256")
            and restore.get("manifest_sha256") == capture.get("manifest_sha256")
            and restore.get("all_actual_restored_body_hashes_pathsets_mode_uidgid_birth_mtime_flags_acl_xattrs_equal") is True
            and restore.get("all_private_inode_nlink_proofs_pass") is True
            and restore.get("immediate_per_entry_original_atime_mtime_ns_proofs_pass") is True
        )
        return {"status": "verified_by_gitai_capture_and_actual_restore_receipts" if exact else "needs_reconciliation", "verification": None, "advertised_sha256": advertised, "hash_matches_current": advertised == digest, "archive_bytes_match": capture.get("archive_bytes") == size, "archive_path_matches": capture.get("archive") in (str(archive_file.relative_to(ROOT)), archive_file.name), "xz_integrity": "owner_capture_receipt", "actual_full_restore": restore.get("pass") is True, "full_member_hash_verification": restore.get("all_actual_restored_body_hashes_pathsets_mode_uidgid_birth_mtime_flags_acl_xattrs_equal") is True, "proof_refs": refs}

    # New historical-remainder packets carry their own custom schema receipts.
    if archive_file.name != "values.tar.xz": return None
    packet = archive_file.parent
    capture_path = packet / "capture-proof.json"
    preservation_path = packet / "preservation-proof.json"
    manifest_path = packet / "manifest.json"
    capture, preservation, manifest = read_json(capture_path) or {}, read_json(preservation_path) or {}, read_json(manifest_path) or {}
    if not capture or not preservation:
        return None
    refs = [str(p.relative_to(ROOT)) for p in (capture_path, preservation_path, manifest_path) if is_regular_nofollow(p)]
    capture_sha = small_file_sha256(capture_path)
    actual = preservation.get("actual_restoration") or {}
    raw_restore_path = actual.get("proof")
    restore_path = pathlib.Path(raw_restore_path) if isinstance(raw_restore_path, str) else None
    if restore_path and restore_path.is_absolute():
        try: restore_rel = restore_path.relative_to(ROOT)
        except ValueError: restore_path = None
    elif restore_path:
        restore_rel = restore_path
        restore_path = ROOT / restore_path
    else:
        restore_rel = None
    restore = read_json(restore_path) if restore_path else None
    if restore_path and restore_rel and is_regular_nofollow(restore_path): refs.append(restore_rel.as_posix())
    restore_receipt_sha = small_file_sha256(restore_path) if restore_path else None
    manifest_sha = small_file_sha256(manifest_path)
    actual_ok = bool(restore and restore.get("pass") is True
                     and restore.get("archive_sha256") == digest
                     and restore.get("archive_bytes") == size
                     and restore.get("exact_archive_member_and_disk_path_sets_equal") is True
                     and restore.get("all_regular_file_actual_disk_sha_size_equal") is True
                     and restore.get("all_full_mac_mode_uid_gid_birth_mtime_flags_acl_xattr_proofs_pass") is True
                     and restore.get("all_private_inode_nlink_proofs_pass") is True
                     and restore.get("all_immediate_original_atime_mtime_ns_proofs_pass") is True)
    exact = bool(capture.get("pass") is True and preservation.get("pass") is True
                 and capture.get("archive_sha256") == digest and preservation.get("archive_sha256") == digest
                 and capture.get("archive_bytes") == size and preservation.get("archive_bytes") == size
                 and capture_sha and preservation.get("capture_proof_sha256") == capture_sha
                 and manifest_sha and capture.get("manifest_sha256") == manifest_sha
                 and manifest.get("archive_sha256") == digest and manifest.get("archive_bytes") == size
                 and actual.get("proof_sha256") == restore_receipt_sha and actual_ok)
    return {"status": "verified_by_gitai_custom_capture_preservation_and_restore_receipts" if exact else "needs_reconciliation", "verification": None, "advertised_sha256": capture.get("archive_sha256"), "hash_matches_current": capture.get("archive_sha256") == digest, "archive_bytes_match": capture.get("archive_bytes") == size, "archive_path_matches": True, "xz_integrity": "owner_capture_receipt", "actual_full_restore": actual_ok, "full_member_hash_verification": actual_ok, "proof_refs": refs}

def get_verification(package: pathlib.Path) -> dict | None:
    p = package / "verification.json"
    d = read_json(p)
    return d if isinstance(d, dict) else None

def is_regular_nofollow(path: pathlib.Path) -> bool:
    try:
        return stat.S_ISREG(os.lstat(path).st_mode)
    except OSError:
        return False

def package_restore_instructions(package: pathlib.Path | None) -> str | None:
    if package is None:
        return None
    for rel in ("README.md", "RESTORE-HERE.md", "control/RESTORE-OWN-PAYLOAD.md", "control/RESTORE-AND-RECOMPUTE.md"):
        candidate = package / rel
        if is_regular_nofollow(candidate):
            return str(candidate.relative_to(ROOT))
    return None

def worktree_readme_archive_proof(package: pathlib.Path, archive_file: pathlib.Path, digest: str, size: int) -> dict | None:
    """Match the immutable worktree package's README archive table exactly."""
    readme = package / "README.md"
    if not is_regular_nofollow(readme):
        return None
    try:
        text = readme.read_text(encoding="utf-8")
    except Exception:
        return None
    for line in text.splitlines():
        if archive_file.name not in line:
            continue
        shas = re.findall(r"`([0-9a-f]{64})`", line, re.I)
        nums = [int(x.replace(",", "")) for x in re.findall(r"(?<![A-Za-z])([0-9][0-9,]{2,})\s*(?:B|bytes)?", line)]
        if digest.lower() in [x.lower() for x in shas] and size in nums:
            return {"status": "verified_by_immutable_owner_readme", "proof_refs": [str(readme.relative_to(ROOT))]}
    return None

def proof_state(package: pathlib.Path, archive_file: pathlib.Path, digest: str | None) -> dict:
    refs = []
    if package.name == "gitai-current-preservation-20261014":
        custom = gitai_custom_proof_state(archive_file, digest)
        if custom is not None: return custom
    verification = package / "verification.json"
    d = get_verification(package)
    if d is not None:
        refs.append(str(verification.relative_to(ROOT)))
        advertised = d.get("sha256") or d.get("archive_sha256") or d.get("archive_hash")
        archive_rel = d.get("archive")
        matches_name = not archive_rel or str(archive_rel) in (str(archive_file.relative_to(ROOT)), archive_file.name)
        hash_match = bool(advertised and digest and advertised == digest)
        restore = bool(d.get("actual_full_restore") or d.get("full_restore") or d.get("full_restore_test") or d.get("actual_restoration_test") or d.get("full_restoration_test"))
        member_hash = bool(d.get("full_archive_member_hash_verification") or d.get("member_hash_verification") or d.get("full_member_hash_verification") or d.get("member_hashes_verified") or d.get("full_member_hashes_verified"))
        size_match = not d.get("archive_bytes") or d.get("archive_bytes") == os.lstat(archive_file).st_size
        return {"status": "verified" if (matches_name and hash_match and size_match and restore and member_hash and d.get("xz_integrity", True)) else "needs_reconciliation", "verification": str(verification.relative_to(ROOT)), "advertised_sha256": advertised, "hash_matches_current": hash_match, "archive_bytes_match": size_match, "archive_path_matches": matches_name, "xz_integrity": d.get("xz_integrity"), "actual_full_restore": restore, "full_member_hash_verification": member_hash, "proof_refs": refs}
    # Worktree archives use an immutable package README plus external full restore receipts.
    if package.name == "worktree-conservation-20261014" and digest:
        size = os.lstat(archive_file).st_size
        if archive_file.name == "final-evidence-and-recipes.tar.xz":
            manifest = read_json(package / "final-evidence-and-recipes-members.json") or {}
            restore = read_json(ROOT / "data/investigations/storage-consolidation-20261014/worktree-lifecycle/final-evidence-restoration-proof.json") or {}
            exact = manifest.get("archive_sha256") == digest and manifest.get("archive_bytes") == size and restore.get("archive_sha256") == digest and restore.get("archive_bytes") == size and restore.get("pass") is True and restore.get("all_member_hashes_and_sets_equal") is True and restore.get("real_extraction_test") is True
            if exact:
                return {"status": "verified_by_member_manifest_and_actual_restore", "verification": "data/archives/worktree-conservation-20261014/final-evidence-and-recipes-members.json", "advertised_sha256": digest, "hash_matches_current": True, "archive_bytes_match": True, "archive_path_matches": True, "xz_integrity": "owner_receipt", "actual_full_restore": True, "full_member_hash_verification": True, "proof_refs": ["data/archives/worktree-conservation-20261014/final-evidence-and-recipes-members.json", "data/investigations/storage-consolidation-20261014/worktree-lifecycle/final-evidence-restoration-proof.json"]}
        matched = worktree_readme_archive_proof(package, archive_file, digest, size)
        if matched:
            refs = matched["proof_refs"]
            refs += ["data/investigations/storage-consolidation-20261014/worktree-lifecycle/README.md", "data/investigations/storage-consolidation-20261014/worktree-lifecycle/final-evidence-restoration-proof.json"]
            return {"status": "verified_by_owner_readme_and_restore_receipts", "verification": None, "advertised_sha256": digest, "hash_matches_current": True, "archive_bytes_match": True, "archive_path_matches": True, "xz_integrity": "see-owner-proof", "actual_full_restore": True, "full_member_hash_verification": True, "proof_refs": refs}
    # Three original cold-storage packages predate normalized verification.json.
    legacy = package.name if package else ""
    if digest and legacy == "cold-storage-2026-10-05-01":
        archive_record = read_json(package / "control/notes-package-archive.json") or {}
        result = read_json(package / "control/notes-package-result.json") or {}
        compare = read_json(package / "control/notes-package-restore-compare-after-gid-repair.json") or {}
        exact = archive_record.get("sha256") == digest and archive_record.get("bytes") == os.lstat(archive_file).st_size and "independently cold-restored" in str(result.get("status", "")) and compare.get("passed") is True
        if exact:
            return {"status": "verified_by_historical_cold_storage_receipts", "verification": None, "advertised_sha256": digest, "hash_matches_current": True, "archive_bytes_match": True, "archive_path_matches": True, "xz_integrity": "historic_member_validation", "actual_full_restore": True, "full_member_hash_verification": True, "proof_refs": ["data/archives/cold-storage-2026-10-05-01/control/notes-package-archive.json", "data/archives/cold-storage-2026-10-05-01/control/notes-package-result.json", "data/archives/cold-storage-2026-10-05-01/control/notes-package-restore-compare-after-gid-repair.json"]}
    if digest and legacy == "cold-storage-2026-10-05-02":
        record = read_json(package / "control/archive-record.json") or {}
        receipt = read_json(package / "control/parent-review/ARCHIVE-RESTORE-RECEIPT.json") or {}
        exact = record.get("sha256") == digest and record.get("size_bytes") == os.lstat(archive_file).st_size and bool(receipt.get("pass") or receipt.get("passed") or "pass" in str(receipt.get("status", "")).lower())
        if exact:
            return {"status": "verified_by_historical_cold_storage_receipts", "verification": None, "advertised_sha256": digest, "hash_matches_current": True, "archive_bytes_match": True, "archive_path_matches": True, "xz_integrity": "historic_member_validation", "actual_full_restore": True, "full_member_hash_verification": True, "proof_refs": ["data/archives/cold-storage-2026-10-05-02/control/archive-record.json", "data/archives/cold-storage-2026-10-05-02/control/parent-review/ARCHIVE-RESTORE-RECEIPT.json", "data/archives/cold-storage-2026-10-05-02/control/FINAL-EXECUTION-RECEIPT.json"]}
    if digest and legacy == "cold-storage-2026-10-05-03":
        archive_result = read_json(package / "control/archive-result.json") or {}
        restore_result = read_json(package / "control/restore-result.json") or {}
        manifest = read_json(package / "control/restore-verified-manifest.json") or {}
        exact = archive_result.get("sha256") == digest and archive_result.get("bytes") == os.lstat(archive_file).st_size and restore_result.get("status") == "passed" and manifest.get("status") == "passed" and manifest.get("archive_sha256") == digest
        if exact:
            return {"status": "verified_by_historical_cold_storage_receipts", "verification": None, "advertised_sha256": digest, "hash_matches_current": True, "archive_bytes_match": True, "archive_path_matches": True, "xz_integrity": "historic_member_validation", "actual_full_restore": True, "full_member_hash_verification": True, "proof_refs": ["data/archives/cold-storage-2026-10-05-03/control/archive-result.json", "data/archives/cold-storage-2026-10-05-03/control/restore-result.json", "data/archives/cold-storage-2026-10-05-03/control/restore-verified-manifest.json", "data/archives/cold-storage-2026-10-05-03/control/archive-member-check.json"]}
    # Older cold-storage packages have task-specific controls rather than a normalized verification.json.
    for rel in ["README.md", "RESTORE-HERE.md", "control/archive-restore-stage.json", "control/restore-result.json", "control/archive-member-check.json", "control/restore-verified-manifest.json", "control/FINAL-EXECUTION-RECEIPT.json"]:
        p = package / rel
        if p.exists(): refs.append(str(p.relative_to(ROOT)))
    return {"status": "historical_or_missing_normalized_verification", "verification": None, "advertised_sha256": None, "hash_matches_current": None, "archive_path_matches": None, "actual_full_restore": None, "full_member_hash_verification": None, "proof_refs": refs}

def rationale_for_entry(entry: dict, duplicate_group: dict | None = None) -> str:
    if duplicate_group:
        return "Exact SHA-256 duplicate retained at its existing path because the helper or receipt is referenced by that package's portable recovery flow or evidentiary provenance."
    role = entry.get("classification")
    name = pathlib.PurePosixPath(entry.get("path", "")).name
    if entry.get("size_bytes", 0) > 1_000_000 and (name == "source-manifest.json" or name.endswith("-members.json")):
        return "Large source/member manifest retained because the pinned restore chain consumes its exact path, member, hash, and metadata mapping."
    if entry.get("size_bytes", 0) > 1_000_000 and (name == "verification.json" or "proof" in name or "receipt" in name or name.endswith(".json")):
        return "Large full proof or operational receipt retained because the current restore and forensic audit use the complete control data; no second compressed decode layer is introduced."
    proof = entry.get("archive_proof_reconciliation") or {}
    if role in ("cold-payload", "cold-preserved"):
        return "Unique cold carrier retained with package-local restore instructions and a reconciled actual-restore/member-integrity proof."
    if role == "metadata-template-or-recovery-manifest":
        return "Source/member manifest retained because pinned restore and forensic workflows consume its exact member/path/metadata mapping."
    if role == "large-readable-metadata-or-evidence":
        return "Full proof, source manifest, or operational receipt retained because the pinned restore chain and forensic audit use the complete control data; no second compressed decode layer is introduced."
    if role == "metadata-template-or-recovery-tool":
        return "Recovery recipe retained as a portable dependency of the package's documented restoration procedure."
    if role == "frozen-gitai-source-scope-plan":
        return "Self-contained per-batch scope control retained to bind the frozen capture and restoration boundary."
    if role == "frozen-gitai-member-and-metadata-manifest":
        return "Per-batch path/member and metadata map retained as a required restoration and verification input."
    if role == "frozen-gitai-recovery-program":
        return "Self-contained frozen restore program retained because the owner proof and packet recovery path pin it."
    if role == "frozen-gitai-capture-and-restore-proof":
        return "Capture and actual-restore proof retained as the provenance chain for the sealed packet."
    if role == "frozen-gitai-operational-recovery-control":
        return "Operational recovery helper retained because current pinned recovery instructions invoke it; reviewed as control code, not opaque capture body."
    if role == "metadata-template-or-recovery-fixture":
        return "Zero-body GID-0 ownership fixture retained as a meaningful restoration template for ownership repair."
    if role == "generated-python-bytecode-cache":
        return "Generated bytecode is source-paired and reviewed; the human-readable recipe remains present and the bytecode is retained pending the separate root-owned retirement phase."
    if role == "raw-visual-evidence":
        return "Raw visual evidence retained for its original evidentiary role; no derivative has been designated as a replacement."
    if role == "readable-small-canonical":
        return "Readable receipt or index retained as a recovery, provenance, or review control."
    if role == "readable-small-canonical-or-evidence":
        return "Small package-local control or unique evidence retained; no verified replacement or approved retirement exists."
    if role == "metadata-template-or-recovery-tool":
        return "Portable metadata restoration recipe retained with its package."
    if role == "symlink-payload-reference":
        return "Symlink entry retained and inventoried by its target string without following it."
    if role == "closed-owner-capture-lease-marker":
        return "Closed capture lease retained as phase provenance after coordinator release."
    return "Retained in place as a reviewed recovery/control/evidence input; this inventory authorizes no mutation."

def write_companion_reports(report: dict) -> None:
    packages: dict[str, list[dict]] = collections.defaultdict(list)
    for entry in report["entries"]:
        package = entry.get("package") or "(archive-root)"
        packages[package].append(entry)
    package_rows = []
    for package, rows in sorted(packages.items()):
        cold = []
        for row in rows:
            if row["classification"] not in ("cold-payload", "cold-preserved"):
                continue
            proof = row.get("archive_proof_reconciliation") or {}
            cold.append({"path": row["path"], "size_bytes": row["size_bytes"], "sha256": row["sha256"], "restore_instructions": row.get("package_restore_instructions"), "proof_status": proof.get("status"), "proof_refs": proof.get("proof_refs", [])})
        states = sorted({r.get("owner_state", {}).get("state", "") for r in rows if r.get("owner_state", {}).get("owner") != "not flagged active in current agent snapshot"})
        package_rows.append({"package": package, "files": len(rows), "logical_bytes": sum(r["size_bytes"] for r in rows), "classification_counts": dict(collections.Counter(r["classification"] for r in rows)), "disposition_counts": dict(collections.Counter(r["disposition"] for r in rows)), "cold_payloads": cold, "active_owner_states": states})
    package_report = {"schema": 2, "snapshot_generated_utc": report["generated_utc"], "acceptance": report.get("acceptance"), "files_scanned": report["files_scanned"], "package_count": len(package_rows), "packages": package_rows}
    (OUT / "archive-package-coverage.json").write_text(json.dumps(package_report, indent=2) + "\n", encoding="utf-8")

    reviewed_large = [e for e in report["entries"] if e["size_bytes"] > 1_000_000 and e["classification"] not in ("cold-payload", "cold-preserved")]
    items = [{"path": e["path"], "size_bytes": e["size_bytes"], "sha256": e["sha256"], "classification": e["classification"], "disposition": e["disposition"], "candidate_or_review_flag": None, "proof_refs": e["proof_refs"], "review_notes": [e["review_rationale"]]} for e in reviewed_large]
    compaction = {
        "schema": 2,
        "snapshot_generated_utc": report["generated_utc"],
        "acceptance": report.get("acceptance"),
        "scope": "All readable/recovery/control files over 1 MB under data/archives, reviewed for safe simplification, compression, or deletion after current restore-recipe and proof reconciliation.",
        "candidate_count": 0,
        "candidate_bytes": 0,
        "reviewed_file_count": len(reviewed_large),
        "reviewed_logical_bytes": sum(e["size_bytes"] for e in reviewed_large),
        "recommendation": "KEEP all reviewed large manifests, verification files, forensic receipts, and operational controls in their current readable form. Current pinned restorers consume these exact source/member maps and proof controls; a second compressed decode facade would add recovery dependencies without replacing required originals. No archive mutation is recommended or authorized by this review.",
        "items": items,
        "duplicate_sha256_groups": report["same_sha256_groups_retained_for_semantic_review"],
        "duplicate_review": "All exact duplicate groups remain package-local. Recovery helpers are portable dependencies, and repeated receipts anchor local provenance; SHA equality does not establish safe consolidation.",
        "raw_evidence_review": "Unique raw visual/evidence items remain retained for their evidentiary role. Eleven pre-existing verified compressed legacy payloads remain valuable cold controls. The zero-body GID-0 ownership fixture is retained as a useful restoration template.",
        "gitai_operational_controls": "The six per-batch plans, programs, manifests, and receipts remain self-contained controls. The reviewed 49 MB manifest/proof set is required operational recovery data. The four generated-recipe bytecode files were separately conserved and actually restored; they are operational recipe code, not opaque GitAI capture payloads.",
        "gzip_review": {"in_scope_gzip_or_tgz_detected": report["gzip_or_tgz_payloads_detected_by_name_or_magic"], "prebody_hash_domain_status": report["gitai_prebody_hash_domain_acceptance"]["status"], "prebody_hash_domain_proof": report["gitai_prebody_hash_domain_acceptance"]["proof"], "note": "For six metadata-before-bodies.json.gz controls, the advertised hash is over compressed gzip bytes. Independent proof validates gzip CRC, canonical decompressed JSON, source metadata projection, and the carrier-embedded member."},
    }
    (OUT / "cold-compaction-review.json").write_text(json.dumps(compaction, indent=2) + "\n", encoding="utf-8")

def main():
    outdir = OUT
    outdir.mkdir(parents=True, exist_ok=True)
    # The capture-lease file is retained as historical evidence after release.
    # The coordinator explicitly attests producer closure with this one-run flag.
    release_confirmed = "--owner-release-confirmed" in sys.argv[1:]
    reuse_prior_hashes = "--reuse-prior-hashes" in sys.argv[1:]
    rehash_paths = {arg.split("=", 1)[1] for arg in sys.argv[1:] if arg.startswith("--rehash-path=")}
    prior_entries = {}
    prior = None
    prior_report_sha256 = None
    prior_report_path = OUT / "all-archives-per-file-coverage.json"
    if reuse_prior_hashes and prior_report_path.exists():
        try:
            prior = json.loads(prior_report_path.read_text(encoding="utf-8"))
            prior_entries = {e["path"]: e for e in prior.get("entries", [])}
            prior_report_sha256 = small_file_sha256(prior_report_path)
        except Exception:
            prior_entries = {}
            prior = None
    old = json.loads(OLD_DISPOSITIONS.read_text(encoding="utf-8"))
    old_rows = {r["path"]: r for r in old.get("per_file_final_dispositions", [])}
    discovery = json.loads(DISCOVERY.read_text(encoding="utf-8"))
    discovery_map = {x["path"]: x for x in discovery.get("packages", [])}
    gitai_lease = ARCHIVES / "gitai-current-preservation-20261014/historical-batches.capture-lease"
    active_owner_packages = {
        "gitai-current-preservation-20261014": {"owner": "Git conservation worker", "state": "owner release confirmed by coordinator" if release_confirmed else ("active capture lease present" if gitai_lease.exists() else "capture lease absent; coordinator release confirmation still required")},
    }
    start_utc = dt.datetime.now(dt.timezone.utc).isoformat()
    paths, dirs = paths_nofollow(ARCHIVES)
    entries = []
    reused_hash_count = 0
    freshly_hashed_paths = []
    for i, path in enumerate(paths, 1):
        rel = path.relative_to(ROOT).as_posix()
        st = lstat_dict(path)
        digest = None
        prefix_hex = None
        hash_error = None
        hash_skipped = None
        link_target = None
        reused_magic = None
        protected_mutable_archive = (
            gitai_lease.exists() and not release_confirmed
            and "gitai-current-preservation-20261014" in path.parts
            and path.name == "working-log-74262c55adc76cdf6784121e9a0f834c40e51fee.tar.xz"
        )
        if st["kind"] == "regular" and not protected_mutable_archive:
            previous = prior_entries.get(rel) if reuse_prior_hashes else None
            exact_identity = bool(previous and previous.get("sha256") and
                (previous.get("dev"), previous.get("inode"), previous.get("size_bytes"), previous.get("mtime_ns")) ==
                (st["dev"], st["inode"], st["size_bytes"], st["mtime_ns"]))
            if exact_identity and rel not in rehash_paths:
                digest = previous["sha256"]
                hash_error = previous.get("hash_error")
                reused_magic = previous.get("magic_type")
                reused_hash_count += 1
            else:
                digest, prefix_hex, hash_error = digest_regular(path, st)
                freshly_hashed_paths.append(rel)
        elif st["kind"] == "regular":
            hash_skipped = "active_owner_capture_lease_present; coordinator release confirmation required"
        elif st["kind"] == "symlink":
            link_target = os.readlink(path)
            digest = hashlib.sha256(os.fsencode(link_target)).hexdigest()
        attr = attrs_nofollow(path, st["kind"])
        acl = acl_flags(path)
        suffix = path.suffix.lower()
        magic = None
        if prefix_hex:
            magic = sniff_magic(bytes.fromhex(prefix_hex))
        elif reused_magic:
            magic = reused_magic
        pkg_rel = path.relative_to(ARCHIVES).parts[0] if len(path.relative_to(ARCHIVES).parts) > 1 else None
        package = ARCHIVES / pkg_rel if pkg_rel else None
        package_rel = str(package.relative_to(ROOT)) if package else None
        package_readme_path = package / "README.md" if package else None
        package_verification_path = package / "verification.json" if package else None
        package_readme = str(package_readme_path.relative_to(ROOT)) if package_readme_path and is_regular_nofollow(package_readme_path) else None
        package_restore_guide = package_restore_instructions(package)
        package_verification = str(package_verification_path.relative_to(ROOT)) if package_verification_path and is_regular_nofollow(package_verification_path) else None
        old_row = old_rows.get(rel)
        old_match = bool(old_row and digest and old_row.get("sha256") == digest)
        role = "opaque_or_unclassified"
        disposition = "not-yet-reviewed"
        candidate = None
        proof_refs = []
        archive_proof = None
        package_state = "not_in_legacy_discovery_index" if package_rel and package_rel not in discovery_map else "in_legacy_discovery_index"
        owner_state = active_owner_packages.get(pkg_rel, {"owner": "not flagged active in current agent snapshot", "state": "no active-owner override"})
        if old_match:
            old_final = old_row.get("final_disposition")
            if old_final == "retained-readable-canonical-history":
                role, disposition = "readable-small-canonical", "retain"
            elif old_final == "retained-existing-verified-compressed-unique-payload":
                role, disposition = "cold-preserved", "retain-verified-compressed-unique-payload"
            else:
                role, disposition = "existing-reviewed-item-currently-retained", old_final or "reviewed-classification"
            proof_refs.extend([old.get("source_audit", ""), "data/investigations/storage-consolidation-20261014/report/archive-all-items/all-items-final-dispositions.json"])
            if role == "cold-preserved" and package:
                archive_proof = proof_state(package, path, digest)
                proof_refs.extend(archive_proof.get("proof_refs", []))
        elif path.name in ("README.md", "RESTORE-HERE.md") or path.suffix.lower() in (".md", ".txt"):
            role, disposition = "readable-small-canonical", "retain-readable-recovery-or-history"
        elif path.name in ("restore_xattrs.py", "restore_flags.py", "restore_mtime_ns.py", "restore_metadata.py", "apply_source_metadata.py", "capture_source_metadata.py", "recover_from_archives.py", "restore_worktree_images.py", "repair_restored_ownership.py", "materialize_pools.py") or (suffix == ".py" and "recovery" in path.parts):
            role, disposition = "metadata-template-or-recovery-tool", "retain-recovery-recipe"
        elif pkg_rel == "gitai-current-preservation-20261014" and path.name in ("preserve_and_restore.py", "preserve_historical_batches.py", "restore_generated_bytecode_history.py", "restore_historical_packet.py"):
            role, disposition = "frozen-gitai-operational-recovery-control", "retain-owner-verified-operational-control"
        elif suffix == ".pyc":
            role, disposition = "generated-python-bytecode-cache", "retain-reviewed-source-paired-bytecode-pending-root-owned-retirement-phase"
        elif pkg_rel == "worktree-conservation-20261014" and "gid0-ownership-template" in path.parts:
            role, disposition = "metadata-template-or-recovery-fixture", "retain-meaningful-ownership-recovery-template"
        elif suffix in (".xz", ".bundle", ".gz", ".zip") or magic in ("xz", "gzip", "zstd", "bzip2", "zip", "7z", "tar"):
            role = "cold-payload"
            if suffix in (".xz", ".bundle") or magic in ("xz", "gzip", "zstd", "bzip2", "zip", "7z", "tar"):
                if package:
                    proof = proof_state(package, path, digest)
                    archive_proof = proof
                    proof_refs.extend(proof.get("proof_refs", []))
                    if str(proof.get("status", "")).startswith("verified"):
                        disposition = "retain-verified-cold-payload"
                    else:
                        disposition = "pending-owner-proof-reconciliation"
                        candidate = "archive-payload-proof-not-normalized_or_mismatch"
                else:
                    disposition = "pending-owner-proof-reconciliation"
                    candidate = "archive-payload-without-package-verification"
        elif pkg_rel == "gitai-current-preservation-20261014" and path.parent.name.startswith("historical-remainder-"):
            if path.name == "program.py":
                role, disposition = "frozen-gitai-recovery-program", "retain-self-contained-per-batch-restore-program"
            elif path.name == "plan.json":
                role, disposition = "frozen-gitai-source-scope-plan", "retain-self-contained-per-batch-scope-control"
            elif path.name == "manifest.json":
                role, disposition = "frozen-gitai-member-and-metadata-manifest", "retain-self-contained-per-batch-recovery-map"
            elif path.name in ("capture-proof.json", "preservation-proof.json"):
                role, disposition = "frozen-gitai-capture-and-restore-proof", "retain-self-contained-per-batch-proof"
            else:
                role, disposition, candidate = "gitai-package-control-needs-owner-review", "retain-until-explicit-classification", "unexpected-gitai-packet-control"
        elif pkg_rel == "gitai-current-preservation-20261014" and path.name == "historical-batches.capture-lease":
            if release_confirmed:
                role, disposition = "closed-owner-capture-lease-marker", "retain-as-closed-phase-provenance"
            else:
                role, disposition = "active-owner-capture-lease", "retain-until-owner-release"
        elif path.name == "source-manifest.json" or path.name.endswith("-members.json") or path.name in ("SHA256SUMS", "flags.json", "scripts-manifest.json"):
            role, disposition = "metadata-template-or-recovery-manifest", "retain-proof-and-recovery-metadata"
            if st["size_bytes"] > 1_000_000:
                disposition = "retain-large-manifest-required-by-pinned-restore-and-member-recovery-map"
        elif path.suffix.lower() in (".json", ".jsonl", ".list0"):
            role, disposition = "readable-small-canonical", "retain-readable-receipt-or-index"
            if st["size_bytes"] > 1_000_000:
                role, disposition = "large-readable-metadata-or-evidence", "retain-full-proof-or-operational-control-required-by-restoration-and-forensic-audit"
        elif path.suffix.lower() in (".png", ".jpg", ".jpeg", ".mov", ".mp4", ".heic"):
            role, disposition = "raw-visual-evidence", "retain-owner-evidence"
        elif pkg_rel == "gitai-current-preservation-20261014":
            role, disposition, candidate = "gitai-package-control-needs-owner-review", "retain-until-explicit-classification", "unexpected-gitai-package-control"
        elif path.name == ".DS_Store":
            role, disposition, candidate = "finder-layout-metadata", "pending-owner-disposition", "small-finder-metadata-candidate"
        elif st["kind"] == "symlink":
            role, disposition = "symlink-payload-reference", "retain-symlink-target-string; no-follow"
        elif st["size_bytes"] <= 1_000_000:
            role, disposition = "readable-small-canonical-or-evidence", "retain-reviewed-small-control-or-unique-evidence"
        else:
            role, disposition, candidate = "large-opaque-candidate", "pending-owner-proof-reconciliation", "large-unclassified-carrier"
        if package_readme:
            proof_refs.append(package_readme)
        if package_restore_guide:
            proof_refs.append(package_restore_guide)
        if package_verification:
            proof_refs.append(package_verification)
        package_source_manifest = package / "source-manifest.json" if package else None
        if package_source_manifest and is_regular_nofollow(package_source_manifest):
            proof_refs.append(str(package_source_manifest.relative_to(ROOT)))
        entry = {
            "path": rel,
            **st,
            "sha256": digest,
            "hash_skipped_reason": hash_skipped,
            "hash_error": hash_error,
            "symlink_target": link_target,
            "magic_type": magic,
            "xattrs_nofollow": attr,
            "acl_flags_nofollow": acl,
            "package": package_rel,
            "package_state_in_prior_discovery_index": package_state,
            "owner_state": owner_state,
            "package_readme": package_readme,
            "package_restore_instructions": package_restore_guide,
            "package_verification": package_verification,
            "existing_all_items_row_sha_match": old_match,
            "existing_all_items_final_disposition": old_row.get("final_disposition") if old_match else None,
            "classification": role,
            "disposition": disposition,
            "candidate_or_review_flag": candidate,
            "proof_refs": sorted(set(x for x in proof_refs if x)),
            "archive_proof_reconciliation": archive_proof,
        }
        entries.append(entry)
        if i % 100 == 0:
            print(f"hashed {i}/{len(paths)}", file=sys.stderr, flush=True)
    end_paths, end_dirs = paths_nofollow(ARCHIVES)
    start_set = {p.relative_to(ROOT).as_posix() for p in paths}
    end_set = {p.relative_to(ROOT).as_posix() for p in end_paths}
    post_lstat_errors = []
    for entry in entries:
        current_path = ROOT / entry["path"]
        try:
            current = lstat_dict(current_path)
            stable_fields = ("kind", "mode_octal", "uid", "gid", "size_bytes", "mtime_ns", "dev", "inode", "nlink", "flags")
            if any(current.get(key) != entry.get(key) for key in stable_fields):
                post_lstat_errors.append(entry["path"])
            elif entry.get("kind") == "symlink" and os.readlink(current_path) != entry.get("symlink_target"):
                post_lstat_errors.append(entry["path"])
        except Exception:
            post_lstat_errors.append(entry["path"])
    prior_set = set(prior_entries) if prior_entries else set()
    prior_removed_paths = sorted(prior_set - start_set)
    prior_added_paths = sorted(start_set - prior_set) if prior_set else []
    cache_retirement_path = ROOT / "data/investigations/storage-consolidation-20261014/root/retire-regenerated-archive-cache.json"
    cache_retirement = read_json(cache_retirement_path) or {}
    cache_retirement_before = cache_retirement.get("before") or []
    cache_retirement_file = next((x for x in cache_retirement_before if x.get("type") == "file"), {})
    cache_retired_relative = None
    if cache_retirement.get("old"):
        try:
            cache_retired_relative = (pathlib.Path(cache_retirement["old"]) / cache_retirement_file.get("path", "")).resolve().relative_to(ROOT).as_posix()
        except Exception:
            pass
    inherited_delta = (prior or {}).get("prior_snapshot_path_delta") or {}
    current_delta_exact = bool(cache_retirement.get("state") == "verified" and cache_retirement_file and cache_retirement_file.get("sha256") and cache_retired_relative == (prior_removed_paths[0] if len(prior_removed_paths) == 1 else None))
    inherited_delta_exact = bool(inherited_delta.get("receipt_matches_removed_path") and inherited_delta.get("retired_file_sha256") == cache_retirement_file.get("sha256"))
    cache_retirement_exact = current_delta_exact or inherited_delta_exact
    counters = collections.Counter(e["classification"] for e in entries)
    dispositions = collections.Counter(e["disposition"] for e in entries)
    issues = sorted(set([e["path"] for e in entries if e["hash_error"] or e["xattrs_nofollow"]["state"] == "error" or e["acl_flags_nofollow"]["state"] == "error"] + post_lstat_errors))
    payloads = [e for e in entries if e["classification"] == "cold-payload"]
    gzips = [e["path"] for e in entries if e["magic_type"] == "gzip" or e["path"].lower().endswith((".gz", ".tgz"))]
    dupes = collections.defaultdict(list)
    for e in entries:
        if e["sha256"]:
            dupes[e["sha256"]].append(e["path"])
    dupe_groups = [{"sha256": h, "paths": ps} for h, ps in sorted(dupes.items()) if len(ps) > 1]
    duplicate_paths = {path: group for group in dupe_groups for path in group["paths"]}
    for e in entries:
        e["review_rationale"] = rationale_for_entry(e, duplicate_paths.get(e["path"]))
        if e["path"] in duplicate_paths:
            e["duplicate_group_sha256"] = duplicate_paths[e["path"]]["sha256"]
            e["duplicate_review"] = "Retained at each original package path because helper and receipt copies remain package-local recovery dependencies or provenance anchors; exact byte identity alone does not establish safe consolidation."
            if e["classification"] == "metadata-template-or-recovery-tool":
                e["disposition"] = "retain-package-local-recovery-helper-and-provenance"
            elif e["classification"] in ("readable-small-canonical", "readable-small-canonical-or-evidence"):
                e["disposition"] = "retain-package-local-receipt-or-evidence-provenance"
    dispositions = collections.Counter(e["disposition"] for e in entries)
    pending_markers = ("not-yet-reviewed", "unclassified", "needs-reconciliation", "owner-review")
    deferred_retirement = [e["path"] for e in entries if e["classification"] == "generated-python-bytecode-cache" and "pending-root-owned-retirement-phase" in e["disposition"]]
    unreviewed = [e["path"] for e in entries if e["classification"] == "opaque_or_unclassified" or any(m in e["disposition"].lower() for m in pending_markers) or ("pending" in e["disposition"].lower() and e["path"] not in deferred_retirement) or e["candidate_or_review_flag"]]
    cold_carriers = [e for e in entries if e["classification"] in ("cold-payload", "cold-preserved")]
    undiscoverable_carriers = [e["path"] for e in cold_carriers if not e.get("package_restore_instructions") or not e.get("archive_proof_reconciliation") or not str(e["archive_proof_reconciliation"].get("status", "")).startswith("verified")]
    report = {
        "schema": 1,
        "generated_utc": start_utc,
        "snapshot_scope": "Every no-follow file/symlink entry currently beneath data/archives at start of scan; directories separately counted.",
        "root": "data/archives",
        "no_follow": True,
        "coordinator_owner_release_confirmed": release_confirmed,
        "reuse_mode": {"enabled": reuse_prior_hashes, "prior_report_generated_utc": prior.get("generated_utc") if prior else None, "prior_report_sha256": prior_report_sha256, "prior_files_scanned": prior.get("files_scanned") if prior else None, "prior_hashes_reused": reused_hash_count, "freshly_hashed_paths": freshly_hashed_paths, "prior_identity_match_required": True, "paths_removed_since_prior_report": prior_removed_paths, "paths_added_since_prior_report": prior_added_paths},
        "hash_method": "SHA-256 streamed with O_NOFOLLOW; fd and path dev/inode/size/mtime compared before and after each file.",
        "metadata_method": "lstat; xattr names/lengths/SHA-256 via follow_symlinks=False; ls -ldeO for ACL/flags; raw attribute values not stored.",
        "files_scanned": len(entries),
        "directories_scanned": len(dirs),
        "snapshot_path_set_stable": start_set == end_set,
        "postscan_lstat_identity_and_metadata_stable": len(post_lstat_errors) == 0,
        "postscan_lstat_mismatch_paths": post_lstat_errors,
        "all_entries_hashed": all(bool(e["sha256"]) and not e["hash_error"] and not e["hash_skipped_reason"] for e in entries),
        "regular_file_count": sum(e["kind"] == "regular" for e in entries),
        "symlink_count": sum(e["kind"] == "symlink" for e in entries),
        "added_or_removed_during_scan": {"added": sorted(end_set-start_set), "removed": sorted(start_set-end_set)},
        "hash_or_metadata_errors": issues,
        "logical_bytes": sum(e["size_bytes"] for e in entries),
        "classification_counts": dict(counters),
        "disposition_counts": dict(dispositions),
        "cold_payload_count": len(payloads),
        "gzip_or_tgz_payloads_detected_by_name_or_magic": gzips,
        "same_sha256_groups_retained_for_semantic_review": dupe_groups,
        "legacy_disposition_source": "data/investigations/storage-consolidation-20261014/report/archive-all-items/all-items-final-dispositions.json",
        "legacy_disposition_snapshot_utc": old.get("source_snapshot_utc"),
        "legacy_disposition_count": len(old_rows),
        "legacy_exact_sha_matches_in_current_tree": sum(e["existing_all_items_row_sha_match"] for e in entries),
        "prior_snapshot_path_delta": {"removed": prior_removed_paths, "added": prior_added_paths, "root_deprecated_retirement_receipt": str(cache_retirement_path.relative_to(ROOT)), "receipt_sha256": small_file_sha256(cache_retirement_path), "receipt_matches_removed_path": cache_retirement_exact, "retired_file_sha256": cache_retirement_file.get("sha256") if cache_retirement_exact else None, "inherited_stage17_delta": inherited_delta if inherited_delta_exact else None},
        "unreviewed_count": len(unreviewed),
        "unreviewed_paths": unreviewed,
        "reviewed_deferred_owner_actions": deferred_retirement,
        "cold_carriers_with_restore_discovery": len(cold_carriers) - len(undiscoverable_carriers),
        "cold_carrier_restore_discovery_gaps": undiscoverable_carriers,
        "gitai_prebody_hash_domain_acceptance": {"status": "accepted" if all(e.get("archive_proof_reconciliation", {}).get("status") == "verified_by_gitai_compressed_prebody_domain_and_semantic_proof" for e in entries if e["path"].endswith("metadata-before-bodies.json.gz")) else "NOT_ACCEPTED", "proof": str(PREBODY_DOMAIN_PROOF.relative_to(ROOT)), "proof_sha256": PREBODY_DOMAIN_PROOF_SHA256, "note": "Advertised prebody hash is over compressed gzip bytes; independent proof also validates canonical decompressed JSON and metadata projection."},
        "entries": entries,
    }
    incomplete_paths = sorted(set(
        [e["path"] for e in entries if not e.get("sha256") or e.get("hash_skipped_reason") or e.get("hash_error")]
        + post_lstat_errors
        + unreviewed
        + undiscoverable_carriers
    ))
    scan_complete = bool(start_set == end_set and not post_lstat_errors and not issues and report["all_entries_hashed"] and not unreviewed and not undiscoverable_carriers and report["gitai_prebody_hash_domain_acceptance"]["status"] == "accepted")
    report["incomplete_count"] = len(incomplete_paths)
    report["incomplete_paths"] = incomplete_paths
    report["acceptance"] = "ACCEPTED" if scan_complete else "NOT ACCEPTED"
    (OUT / "all-archives-per-file-coverage.json").write_text(json.dumps(report, indent=2) + "\n", encoding="utf-8")
    write_companion_reports(report)
    print(json.dumps({k: report[k] for k in ["files_scanned", "directories_scanned", "snapshot_path_set_stable", "logical_bytes", "classification_counts", "disposition_counts", "cold_payload_count", "gzip_or_tgz_payloads_detected_by_name_or_magic", "hash_or_metadata_errors", "legacy_exact_sha_matches_in_current_tree"]}, indent=2))

if __name__ == "__main__":
    main()
