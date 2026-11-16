#!/usr/bin/env python3
"""Approved, no-clobber structure moves. Product inputs and Git are outside its scope."""
import argparse
import ctypes
import datetime
import hashlib
import json
import lzma
import os
from pathlib import Path
import shutil
import stat
import subprocess
import tarfile
import tempfile

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[4]
AUDIT = ROOT / "data/investigations/project-cleanup-audit-20261115"
INDEX = ROOT / "data/indexes/structure-migrations-20261116.json"
NORMAL = AUDIT / "preservation/structure-inputs-20261116"
LIBC = ctypes.CDLL(None, use_errno=True)
RENAME = LIBC.renamex_np
RENAME.argtypes = [ctypes.c_char_p, ctypes.c_char_p, ctypes.c_uint]
RENAME.restype = ctypes.c_int


def sha(path):
    digest = hashlib.sha256()
    with path.open("rb") as stream:
        for block in iter(lambda: stream.read(1024 * 1024), b""):
            digest.update(block)
    return digest.hexdigest()


def log(record):
    with (HERE / "moves.jsonl").open("a") as stream:
        stream.write(json.dumps({"at": datetime.datetime.now(datetime.timezone.utc).isoformat(), **record}, ensure_ascii=False) + "\n")
        stream.flush()
        os.fsync(stream.fileno())


def project_path(name):
    path = Path(name)
    if path.is_absolute() or ".." in path.parts or not path.parts:
        raise ValueError("Expected a project-relative path: " + name)
    current = ROOT
    for part in path.parts[:-1]:
        current /= part
        if current.is_symlink():
            raise ValueError("Symlinked parent: " + str(current))
    return ROOT / path


def move(source, destination, kind, recovery, usage):
    src, dst = project_path(source), project_path(destination)
    if not destination.startswith("__deprecated/project-structure-20261116/"):
        raise ValueError("Unexpected retirement destination")
    if not os.path.lexists(src):
        if os.path.lexists(dst):
            return
        raise FileNotFoundError(source)
    before = src.lstat()
    if before.st_dev != ROOT.stat().st_dev:
        raise ValueError("Cross-volume source")
    meta = (before.st_dev, before.st_ino, before.st_mode, before.st_size, before.st_mtime_ns)
    dst.parent.mkdir(parents=True, exist_ok=True)
    row = {"source": source, "destination": destination, "kind": kind, "recovery": recovery,
           "metadata": list(meta), **usage, "physical_reclamation_bytes": 0}
    log({"action": "rename_intent", **row})
    if RENAME(os.fsencode(src), os.fsencode(dst), 4):
        error = ctypes.get_errno()
        raise OSError(error, os.strerror(error), source)
    after = dst.lstat()
    if meta != (after.st_dev, after.st_ino, after.st_mode, after.st_size, after.st_mtime_ns):
        raise RuntimeError("Moved object metadata changed: " + source)
    log({"action": "rename_complete", **row})
    data = json.loads(INDEX.read_text())
    data["records"].append(row)
    INDEX.write_text(json.dumps(data, ensure_ascii=False, indent=2) + "\n")


def preserve_runtime(rows, normal=None, purpose=None):
    normal = normal or NORMAL
    purpose = purpose or "Third-party runtime reference/license metadata; original incomplete environment retired."
    receipt = normal / "verification.json"
    if receipt.is_file():
        return json.loads(receipt.read_text())
    normal.mkdir(parents=True, exist_ok=True)
    work = Path(tempfile.mkdtemp(prefix="balloon-structure-runtime-"))
    records = []
    unique = {}
    for row in rows:
        path = project_path(row["source"])
        info = path.stat()
        record = {"source_path": str(path), "sha256": row["source_sha256"], "size": info.st_size,
                  "pool_path": str(normal / "pool/sha256" / row["source_sha256"][:2] / (row["source_sha256"] + ".blob")),
                  "mode": stat.S_IMODE(info.st_mode), "mtime_ns": info.st_mtime_ns,
                  "uid": info.st_uid, "gid": info.st_gid,
                  "purpose": purpose}
        records.append(record)
        unique.setdefault(record["sha256"], (path, info))
    raw_tar = work / "runtime-reference.tar"
    with tarfile.open(raw_tar, "w", format=tarfile.PAX_FORMAT) as archive:
        for identity, (path, info) in unique.items():
            member = archive.gettarinfo(str(path), arcname=f"pool/sha256/{identity[:2]}/{identity}.blob")
            member.pax_headers["mtime"] = f"{info.st_mtime_ns // 10**9}.{info.st_mtime_ns % 10**9:09d}"
            with path.open("rb") as source:
                archive.addfile(member, source)
    carrier = normal / "pool.tar.xz"
    with carrier.open("xb") as out:
        subprocess.run([shutil.which("xz"), "-9", "-T1", "--memlimit-compress=1GiB", "-c", str(raw_tar)], stdout=out, check=True)
    restored = work / "restore"
    restored.mkdir()
    with tarfile.open(carrier, "r:xz") as archive:
        for member in archive:
            identity = Path(member.name).stem
            source, original = unique[identity]
            target = restored / identity
            target.write_bytes(archive.extractfile(member).read())
            os.chmod(target, member.mode)
            os.utime(target, ns=(original.st_mtime_ns, original.st_mtime_ns))
            if sha(target) != identity or target.stat().st_size != original.st_size or target.stat().st_mtime_ns != original.st_mtime_ns or stat.S_IMODE(target.stat().st_mode) != member.mode:
                raise RuntimeError("Runtime reference restore mismatch: " + identity)
    (normal / "members.jsonl").write_text("".join(json.dumps(r, ensure_ascii=False) + "\n" for r in records))
    result = {"source_files": len(records), "unique_members": len(unique), "source_bytes": sum(r["size"] for r in records),
              "carrier": str(carrier.relative_to(ROOT)), "carrier_bytes": carrier.stat().st_size,
              "sha256": sha(carrier), "verification": "Independent Python tar/lzma full restore; every member SHA/size/mode/nanosecond mtime matched.",
              "temporary_restore": str(work)}
    receipt.write_text(json.dumps(result, ensure_ascii=False, indent=2) + "\n")
    return result


def apps(review):
    preservation = preserve_runtime(review["promote"])
    expected = {r["path"]: r for r in review["recovery_evidence"]["app_members"]}
    snapshot = {}
    with lzma.open(HERE.parent / "raw/project-inventory.jsonl.xz", "rt") as stream:
        for line in stream:
            row = json.loads(line)
            if row["path"] in expected:
                snapshot[row["path"]] = row
    app_roots = [r["source"] for r in review["move_candidates"]["app_outer_roots"]]
    with lzma.open(HERE.parent / "raw/symlink-review.json.xz", "rt") as stream:
        links = json.load(stream)
    for link in links:
        if not link["target_exists"]:
            continue
        target = link["resolved_without_following"]
        if any(target == str(ROOT / app) or target.startswith(str(ROOT / app) + "/") for app in app_roots) and not any(link["path"].startswith(app + "/") for app in app_roots):
            raise RuntimeError("Live external alias needs canonical relocation before App retirement: " + link["path"])
    durable = []
    for path, row in expected.items():
        recovery = row["recovery"]
        if row["disposition"].startswith("promote") or recovery.get("type") not in ("active_release_input", "preserved_source"):
            if any(r["source"] == path for r in review["promote"]):
                recovery = {"type": "preserved_runtime_reference", "source_path": str(ROOT / path), "sha256": row["sha256"],
                            "index": str((NORMAL / "members.jsonl").relative_to(ROOT)), "carrier": preservation["carrier"]}
        durable.append({"path": path, "sha256": row["sha256"], "size": row["size"], "recovery": recovery})
    (HERE / "app-preservation.json").write_text(json.dumps({"members": durable, "runtime": preservation}, ensure_ascii=False, indent=2) + "\n")
    for item in review["move_candidates"]["app_outer_roots"]:
        src = project_path(item["source"])
        if not src.exists() and os.path.lexists(project_path(item["destination"])):
            continue
        current = {}
        for base, dirs, files in os.walk(src, followlinks=False):
            for name in files:
                path = Path(base) / name
                if path.is_file() and not path.is_symlink():
                    current[path.relative_to(ROOT).as_posix()] = path.lstat()
        selected = {p: r for p, r in expected.items() if p.startswith(item["source"] + "/")}
        if set(current) != set(selected):
            raise RuntimeError("App member set changed: " + item["source"])
        for name, info in current.items():
            old = snapshot[name]
            if (info.st_dev, info.st_ino, info.st_size, info.st_mtime_ns) != (old["device"], old["inode"], old["logical_bytes"], old["mtime_ns"]):
                if sha(ROOT / name) != expected[name]["sha256"]:
                    raise RuntimeError("Changed App member: " + name)
        move(item["source"], item["destination"], "incomplete-app", {"index": str((HERE / "app-preservation.json").relative_to(ROOT))},
             {"files": len(current), "logical_bytes": sum(s.st_size for s in current.values()), "allocated_bytes": sum(s.st_blocks * 512 for s in current.values())})
    print(json.dumps({"app_roots": len(app_roots), "members": len(expected), "runtime": preservation}, ensure_ascii=False))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--phase", choices=("apps",), required=True)
    parser.add_argument("--apply", action="store_true")
    args = parser.parse_args()
    review = json.loads((HERE / "retirement-review/retirement-review.json").read_text())
    if not args.apply:
        print(json.dumps({"phase": args.phase, "app_roots": len(review["move_candidates"]["app_outer_roots"]), "runtime_references": len(review["promote"])}))
        return
    apps(review)


if __name__ == "__main__":
    main()
