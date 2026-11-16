#!/usr/bin/env python3
"""Settle this implementation's new evidence; verified old carriers are untouched."""
import hashlib
import json
import lzma
import os
from pathlib import Path
import shutil
import subprocess
import tarfile
import tempfile

from apply_structure import HERE, ROOT, INDEX, RENAME, move, sha, log


def retire_scratch(source, name):
    source = source.resolve()
    destination = ROOT / "__deprecated/project-structure-20261116/verification-temporary" / name
    if not source.exists():
        return
    if not source.name.startswith("balloon-structure-") or source.stat().st_dev != ROOT.stat().st_dev:
        raise ValueError("Unexpected verification scratch: " + str(source))
    destination.parent.mkdir(parents=True, exist_ok=True)
    if RENAME(os.fsencode(source), os.fsencode(destination), 4):
        raise RuntimeError("No-clobber scratch move failed")
    log({"action": "verification_scratch_retired", "source": str(source), "destination": str(destination.relative_to(ROOT)), "physical_reclamation_bytes": 0})


def compress(path, receipts):
    before = path.stat()
    expected = sha(path)
    carrier = path.with_name(path.name + ".xz")
    with carrier.open("xb") as output:
        subprocess.run([shutil.which("xz"), "-9", "-T1", "--memlimit-compress=1GiB", "-c", str(path)], stdout=output, check=True)
    restored_hash = hashlib.sha256()
    size = 0
    with lzma.open(carrier, "rb") as stream:
        for block in iter(lambda: stream.read(1024 * 1024), b""):
            restored_hash.update(block)
            size += len(block)
    if expected != restored_hash.hexdigest() or size != before.st_size:
        raise RuntimeError("New evidence readback mismatch: " + str(path))
    receipts.append({"source": str(path.relative_to(ROOT)), "sha256": expected, "logical_bytes": before.st_size,
                     "carrier": str(carrier.relative_to(ROOT)), "carrier_bytes": carrier.stat().st_size,
                     "carrier_sha256": sha(carrier), "verification": "Full independent Python lzma decoder readback; SHA/size matched."})
    source = path.relative_to(ROOT).as_posix()
    move(source, "__deprecated/project-structure-20261116/evidence-originals/" + source, "compressed-evidence-original",
         {"carrier": str(carrier.relative_to(ROOT)), "sha256": expected},
         {"files": 1, "logical_bytes": before.st_size, "allocated_bytes": before.st_blocks * 512})
    return carrier


def main():
    receipts = []
    # Before-change working copies are useful recovery inputs, not active code.
    directories = [HERE / "tool-before", HERE / "metadata-before"]
    singles = [HERE / "reader-before.py", HERE / "reader-before.json"]
    files = [p for directory in directories for p in directory.rglob("*") if p.is_file()] + singles
    scratch = Path(tempfile.mkdtemp(prefix="balloon-structure-before-"))
    uncompressed = scratch / "before-copies.tar"
    identities = {}
    with tarfile.open(uncompressed, "w", format=tarfile.PAX_FORMAT) as archive:
        for path in files:
            info = path.stat()
            relative = path.relative_to(HERE).as_posix()
            identities[relative] = {"sha256": sha(path), "bytes": info.st_size, "mode": info.st_mode & 0o7777, "mtime_ns": info.st_mtime_ns}
            member = archive.gettarinfo(str(path), arcname=relative)
            member.pax_headers["mtime"] = f"{info.st_mtime_ns // 10**9}.{info.st_mtime_ns % 10**9:09d}"
            with path.open("rb") as stream:
                archive.addfile(member, stream)
    carrier = HERE / "before-copies.tar.xz"
    with carrier.open("xb") as output:
        subprocess.run([shutil.which("xz"), "-9", "-T1", "--memlimit-compress=1GiB", "-c", str(uncompressed)], stdout=output, check=True)
    restored = scratch / "restored"
    with tarfile.open(carrier, "r:xz") as archive:
        archive.extractall(restored, filter="data")
    for name, expected in identities.items():
        target = restored / name
        os.utime(target, ns=(expected["mtime_ns"], expected["mtime_ns"]))
        if sha(target) != expected["sha256"] or target.stat().st_size != expected["bytes"] or target.stat().st_mode & 0o7777 != expected["mode"] or target.stat().st_mtime_ns != expected["mtime_ns"]:
            raise RuntimeError("Before-copy restore mismatch: " + name)
    before_receipt = {"carrier": str(carrier.relative_to(ROOT)), "carrier_bytes": carrier.stat().st_size, "sha256": sha(carrier),
                      "members": identities, "verification": "Independent full tar/lzma restore with SHA/size/mode/nanosecond metadata from captured copies."}
    (HERE / "before-copies.json").write_text(json.dumps(before_receipt, ensure_ascii=False, indent=2) + "\n")
    for path in directories + singles:
        source = path.relative_to(ROOT).as_posix()
        selected = [p for p in files if p == path or p.is_relative_to(path)]
        move(source, "__deprecated/project-structure-20261116/evidence-originals/" + source, "conserved-before-copies",
             {"carrier": str(carrier.relative_to(ROOT)), "manifest": str((HERE / "before-copies.json").relative_to(ROOT))},
             {"files": len(selected), "logical_bytes": sum(p.stat().st_size for p in selected), "allocated_bytes": sum(p.stat().st_blocks * 512 for p in selected)})
    retire_scratch(scratch, "before-copy-restore")
    for folder, label in (("structure-inputs-20261116", "runtime-reference-restore"), ("test-inputs-20261116", "test-input-restore")):
        proof = ROOT / "data/investigations/project-cleanup-audit-20261115/preservation" / folder / "verification.json"
        retire_scratch(Path(json.loads(proof.read_text())["temporary_restore"]), label)
    normal = ROOT / "data/investigations/project-cleanup-audit-20261115/preservation/test-inputs-20261116"
    for path in [normal / "members.jsonl", HERE / "retirement-review/retirement-review.json", *(HERE / "raw").glob("*")]:
        if path.is_file() and path.suffix != ".xz" and path.name != "move-definitions.jsonl":
            compress(path, receipts)
    # The complete journal is the frozen trace; the live index keeps the useful
    # nonempty recovery records and points to a compressed definition stream.
    rows = [json.loads(line) for line in (HERE / "moves.jsonl").read_text().splitlines()]
    completed = {r["source"]: {k: v for k, v in r.items() if k not in {"action", "at"}}
                 for r in rows if r["action"] == "rename_complete"}
    definitions = HERE / "raw/move-definitions.jsonl"
    definitions.write_text("".join(json.dumps(r, ensure_ascii=False) + "\n" for r in completed.values()))
    definitions_carrier = compress(definitions, receipts)
    data = json.loads(INDEX.read_text())
    data["details_file"] = str(definitions_carrier.relative_to(ROOT))
    data["records"] = [r for r in completed.values() if r["kind"] not in {"empty-subtree", "compressed-evidence-original", "conserved-before-copies"}]
    data["empty_subtree_records"] = sum(r["kind"] == "empty-subtree" for r in completed.values())
    for entry in data["records"]:
        index = entry.get("recovery", {}).get("index")
        if index and (ROOT / (index + ".xz")).exists():
            entry["recovery"]["index"] = index + ".xz"
    INDEX.write_text(json.dumps(data, ensure_ascii=False, indent=2) + "\n")
    # Rename the journal directly; recording its own retirement would change it.
    journal = HERE / "moves.jsonl"
    final = journal.with_name(journal.name + ".xz")
    with final.open("xb") as output:
        subprocess.run([shutil.which("xz"), "-9", "-T1", "--memlimit-compress=1GiB", "-c", str(journal)], stdout=output, check=True)
    with lzma.open(final, "rb") as stream:
        digest = hashlib.sha256(stream.read()).hexdigest()
    if digest != sha(journal):
        raise RuntimeError("Journal readback mismatch")
    retired = ROOT / "__deprecated/project-structure-20261116/evidence-originals" / journal.relative_to(ROOT)
    retired.parent.mkdir(parents=True, exist_ok=True)
    if RENAME(os.fsencode(journal), os.fsencode(retired), 4):
        raise RuntimeError("Journal no-clobber move failed")
    receipts.append({"carrier": str(final.relative_to(ROOT)), "sha256": digest, "carrier_sha256": sha(final), "carrier_bytes": final.stat().st_size})
    (HERE / "evidence-compression.json").write_text(json.dumps({"new_carriers_only": True, "artifacts": receipts}, ensure_ascii=False, indent=2) + "\n")
    for path in [normal / "README.md", HERE / "retirement-review/README.md"]:
        path.write_text(path.read_text().replace("members.jsonl", "members.jsonl.xz").replace("retirement-review.json)", "retirement-review.json.xz)"))
    result_path = HERE / "test-data-disposition.json"
    result = json.loads(result_path.read_text())
    result["normal_index"] += ".xz"
    result_path.write_text(json.dumps(result, ensure_ascii=False, indent=2) + "\n")
    print(json.dumps({"compressed_new_evidence_files": len(receipts), "before_copy_members": len(identities), "move_definitions": len(completed), "live_migration_records": len(data["records"])}))


if __name__ == "__main__":
    main()
