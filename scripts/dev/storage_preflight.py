#!/usr/bin/env python3
"""Read-only, project-scoped storage snapshot. No files are written or removed."""
import argparse
import json
import math
import os
from pathlib import Path
import stat
import sys
import time

GIB = 1024 ** 3
FLOOR = 10 * GIB
MAX_JSON = 1024 * 1024


class Refused(ValueError):
    pass


def integer(value, label, minimum=0):
    if isinstance(value, bool) or not isinstance(value, int) or value < minimum:
        raise Refused(label + " must be an integer >= " + str(minimum))
    return value


def parts(value):
    p = Path(value)
    if p.is_absolute() or not p.parts or any(x in ("..", ".") for x in p.parts):
        raise Refused("Use a nonempty project-relative path without '..': " + str(value))
    return p.parts


def directory_at(fd, components):
    """Walk directory descriptors, never following any symlink component."""
    result = os.dup(fd)
    try:
        for component in components:
            nxt = os.open(component, os.O_RDONLY | os.O_DIRECTORY | os.O_NOFOLLOW,
                          dir_fd=result)
            os.close(result)
            result = nxt
        return result
    except BaseException:
        os.close(result)
        raise


def open_root(value):
    path = Path(os.path.abspath(value))
    start = os.open(path.anchor, os.O_RDONLY | os.O_DIRECTORY)
    try:
        return path, directory_at(start, path.parts[1:])
    finally:
        os.close(start)


def read_json(fd, relative):
    components = parts(relative)
    parent = directory_at(fd, components[:-1])
    try:
        f = os.open(components[-1], os.O_RDONLY | os.O_NOFOLLOW | os.O_NONBLOCK,
                    dir_fd=parent)
        with os.fdopen(f, "rb") as stream:
            if not stat.S_ISREG(os.fstat(stream.fileno()).st_mode):
                raise Refused("JSON input must be a regular file")
            raw = stream.read(MAX_JSON + 1)
        if len(raw) > MAX_JSON:
            raise Refused("JSON input exceeds 1 MiB")
        value = json.loads(raw)
        if not isinstance(value, dict):
            raise Refused("JSON input must be an object")
        return value, raw
    finally:
        os.close(parent)


def fresh(timestamp, now, max_age):
    if (isinstance(timestamp, bool) or not isinstance(timestamp, (float, int))
            or not math.isfinite(timestamp) or timestamp > now
            or now - timestamp > max_age):
        raise Refused("Accounting is stale, future-dated, or missing a valid timestamp")


def reservations(ledger, root, device, now, max_age, proposed_owner):
    if ledger.get("schema") != 1 or ledger.get("project_root") != str(root) or ledger.get("device") != device:
        raise Refused("Accounting schema/project/device mismatch")
    fresh(ledger.get("observed_at"), now, max_age)
    if not isinstance(ledger.get("generation"), str) or not ledger["generation"]:
        raise Refused("Accounting needs a nonempty generation")
    entries = ledger.get("reservations")
    if not isinstance(entries, list):
        raise Refused("Accounting needs a reservations list, even if empty")
    seen, total = set(), 0
    for entry in entries:
        if not isinstance(entry, dict):
            raise Refused("Invalid reservation")
        owner = entry.get("owner")
        if not isinstance(owner, str) or not owner or owner in seen or owner == proposed_owner:
            raise Refused("Duplicate/missing owner, or proposed owner already reserved")
        seen.add(owner)
        fresh(entry.get("observed_at"), now, max_age)
        # Never silently expire a reservation. A stale owner must be reconciled.
        total += integer(entry.get("remaining_bytes"), "remaining_bytes")
    return total


def validate_alias(candidate_fd, parent, component, relative_parent, info, device):
    """Inventory one internal alias without traversing or charging its target."""
    source_parent = directory_at(candidate_fd, relative_parent)
    try:
        actual, expected = os.fstat(parent), os.fstat(source_parent)
        if (actual.st_dev, actual.st_ino) != (expected.st_dev, expected.st_ino):
            raise Refused("Alias parent changed during verification")
    finally:
        os.close(source_parent)
    target = os.readlink(component, dir_fd=parent)
    if not target or target.startswith("/"):
        raise Refused("Descendant alias must have an internal relative target")
    chunks = target.split("/")
    if len(chunks) + len(relative_parent) > 128:
        raise Refused("Alias target path bound reached")
    resolved = list(relative_parent)
    # Verify every traversed directory before normalizing a following '..'.
    # This prevents normalizing away a symlink or a nonexistent component.
    for position, chunk in enumerate(chunks):
        if chunk == "..":
            if not resolved:
                raise Refused("Alias escapes its candidate")
            resolved.pop()
        elif chunk not in ("", "."):
            resolved.append(chunk)
        if position < len(chunks) - 1:
            checked = directory_at(candidate_fd, resolved)
            try:
                if os.fstat(checked).st_dev != device:
                    raise Refused("Alias crosses a filesystem")
            finally:
                os.close(checked)
    target_parent = directory_at(candidate_fd, resolved[:-1])
    try:
        name = resolved[-1] if resolved else "."
        before = os.stat(name, dir_fd=target_parent, follow_symlinks=False)
        if before.st_dev != device or not (stat.S_ISREG(before.st_mode) or stat.S_ISDIR(before.st_mode)):
            raise Refused("Alias target must be a same-device regular file or directory")
        if stat.S_ISDIR(before.st_mode) and list(relative_parent)[:len(resolved)] == resolved:
            raise Refused("Ancestor/self directory aliases are not supported")
        fingerprint = lambda st: (st.st_dev, st.st_ino, st.st_mode, st.st_mtime_ns, st.st_ctime_ns)
        if stat.S_ISDIR(before.st_mode):
            opened = directory_at(target_parent, (name,))
            try:
                if fingerprint(before) != fingerprint(os.fstat(opened)):
                    raise Refused("Alias directory target changed during verification")
            finally:
                os.close(opened)
        # Never open a regular target: it could be swapped to a device/FIFO
        # after lstat. Two no-follow metadata checks avoid that side effect.
        after = os.stat(name, dir_fd=target_parent, follow_symlinks=False)
        if fingerprint(before) != fingerprint(after):
            raise Refused("Alias target changed during verification")
    finally:
        os.close(target_parent)
    after_link = os.stat(component, dir_fd=parent, follow_symlinks=False)
    if (info.st_dev, info.st_ino, info.st_mode, info.st_size, info.st_mtime_ns, info.st_ctime_ns) != (after_link.st_dev, after_link.st_ino, after_link.st_mode, after_link.st_size, after_link.st_mtime_ns, after_link.st_ctime_ns) or os.readlink(component, dir_fd=parent) != target:
        raise Refused("Alias changed during verification")


def scan(fd, candidates, max_entries, seconds):
    device = os.fstat(fd).st_dev
    deadline, count, seen = time.monotonic() + seconds, 0, set()
    results = {}
    for name in candidates:
        cparts = parts(name)
        for old in results:
            oparts = parts(old)
            if cparts[:len(oparts)] == oparts or oparts[:len(cparts)] == cparts:
                raise Refused("Candidates overlap: " + name + " / " + old)
        totals = {"logical_bytes": 0, "allocated_bytes": 0, "entries": 0,
                  "internal_aliases": 0}
        candidate_fd = None

        def walk(parent, component, depth, relative_parent=()):
            nonlocal count, candidate_fd
            count += 1
            if count > max_entries or time.monotonic() > deadline or depth > 128:
                raise Refused("Metadata scan bound reached; no complete snapshot/admission")
            info = os.stat(component, dir_fd=parent, follow_symlinks=False)
            if stat.S_ISLNK(info.st_mode):
                if depth == 0:
                    raise Refused("Requested candidate cannot be a symlink: " + name)
                validate_alias(candidate_fd, parent, component, relative_parent, info, device)
                if time.monotonic() > deadline:
                    raise Refused("Metadata scan time bound reached")
                totals["internal_aliases"] += 1
            if info.st_dev != device:
                raise Refused("Candidate crosses a filesystem: " + name)
            if not (stat.S_ISREG(info.st_mode) or stat.S_ISDIR(info.st_mode) or stat.S_ISLNK(info.st_mode)):
                raise Refused("Special file encountered in candidate: " + name)
            totals["entries"] += 1
            key = (info.st_dev, info.st_ino)
            if key in seen:
                return
            seen.add(key)
            totals["logical_bytes"] += info.st_size
            totals["allocated_bytes"] += info.st_blocks * 512
            if stat.S_ISDIR(info.st_mode):
                child = directory_at(parent, (component,))
                try:
                    current = os.fstat(child)
                    if (current.st_dev, current.st_ino) != key:
                        raise Refused("Directory changed during scan")
                    if depth == 0:
                        candidate_fd = child
                    with os.scandir(child) as entries:
                        for entry in entries:
                            walk(child, entry.name, depth + 1,
                                 relative_parent + ((component,) if depth else ()))
                finally:
                    os.close(child)

        parent = directory_at(fd, cparts[:-1])
        try:
            walk(parent, cparts[-1], 0)
        finally:
            os.close(parent)
        results[name] = totals
    return results


def run(args):
    integer(args.max_entries, "max_entries", 1)
    if not math.isfinite(args.max_seconds) or args.max_seconds <= 0:
        raise Refused("max_seconds must be finite and positive")
    integer(args.max_accounting_age, "max_accounting_age", 1)
    if args.proposed_bytes is not None:
        integer(args.proposed_bytes, "proposed_bytes")
        if not args.accounting or not args.owner:
            raise Refused("A proposed build needs accounting and a unique owner")
    root, fd = open_root(args.project_root)
    try:
        device = os.fstat(fd).st_dev
        ledger, raw = read_json(fd, args.accounting) if args.accounting else (None, None)
        if ledger is not None and "storage_budget" in ledger:
            ledger = ledger["storage_budget"]
            if not isinstance(ledger, dict):
                raise Refused("storage_budget must be an object")
        before = os.fstatvfs(fd)
        candidates = sorted(str(Path(x)) for x in args.candidate)
        current = scan(fd, candidates, args.max_entries, args.max_seconds)
        result = {"schema": 1, "project_root": str(root), "device": device,
                  "observed_at": time.time(), "candidates": current,
                  "mode": "read_only_report", "admission": "not_requested",
                  "floor_bytes": FLOOR, "snapshot_atomic": False}
        if args.baseline:
            baseline, _ = read_json(fd, args.baseline)
            if (baseline.get("schema") != 1 or baseline.get("project_root") != str(root)
                    or baseline.get("device") != device or not isinstance(baseline.get("candidates"), dict)
                    or set(baseline["candidates"]) != set(current)):
                raise Refused("Baseline must match project, device and exact candidate set")
            fresh(baseline.get("observed_at"), time.time(), float("inf"))
            result["growth_since_baseline"] = {}
            for name, values in current.items():
                old = baseline["candidates"][name]
                if not isinstance(old, dict):
                    raise Refused("Invalid baseline candidate")
                result["growth_since_baseline"][name] = {
                    key: values[key] - integer(old.get(key), "baseline " + key)
                    for key in ("allocated_bytes", "logical_bytes")}
        after = os.fstatvfs(fd)
        available = min(before.f_bavail * before.f_frsize, after.f_bavail * after.f_frsize)
        result["available_bytes"] = available
        result["totals"] = {key: sum(x[key] for x in current.values())
                            for key in ("logical_bytes", "allocated_bytes", "entries", "internal_aliases")}
        if ledger is not None:
            reserved = reservations(ledger, root, device, time.time(), args.max_accounting_age, args.owner)
            _, reread = read_json(fd, args.accounting)
            if reread != raw:
                raise Refused("Accounting changed during scan; retry under the scheduler lock")
            result["reserved_remaining_bytes"] = reserved
            result["accounting_generation"] = ledger["generation"]
            if args.proposed_bytes is not None:
                needed = FLOOR + reserved + args.proposed_bytes
                result.update(proposed_bytes=args.proposed_bytes, required_bytes=needed,
                              headroom_bytes=available-needed)
                result["admission"] = "refused" if available < needed else "conditional_budget_fit"
                result["condition"] = "Not a reservation. Scheduler must serialize check, reservation publication and build launch; account for all writers on this volume."
        return result
    finally:
        os.close(fd)


def main():
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("--project-root", required=True)
    p.add_argument("--candidate", action="append", required=True,
                   help="Explicit project-relative cache/task directory; repeat as needed")
    p.add_argument("--baseline", help="Project-relative previous stdout JSON snapshot")
    p.add_argument("--accounting", help="Project-relative reservation ledger JSON")
    p.add_argument("--owner")
    p.add_argument("--proposed-bytes", type=int)
    p.add_argument("--max-accounting-age", type=int, default=300)
    p.add_argument("--max-entries", type=int, default=100000)
    p.add_argument("--max-seconds", type=float, default=10)
    args = p.parse_args()
    try:
        result = run(args)
        print(json.dumps(result, indent=2, sort_keys=True))
        return 2 if result["admission"] == "refused" else 0
    except (OSError, ValueError, TypeError, KeyError, RecursionError) as exc:
        print(json.dumps({"admission": "refused", "error": str(exc)}))
        return 2


if __name__ == "__main__":
    sys.exit(main())
