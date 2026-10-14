#!/usr/bin/env python3
"""Classify project GitAI namespaces from metadata and exact nonsecret OID markers.

No archive, GitAI command, Git mutation, blob-body read, transcript lookup, or
private control parsing is implemented here. Outputs stay beside this script.
"""

from collections import Counter, defaultdict
import csv
from datetime import datetime, timezone
import hashlib
import json
import os
from pathlib import Path
import re
import shutil
import stat
import subprocess


PROJECT = Path(__file__).resolve().parents[5]
OUT = Path(__file__).resolve().parent
AI = PROJECT / ".git" / "ai"
PLAN = OUT.parent / "lifecycle-plan.json"
ENV = dict(os.environ, GIT_OPTIONAL_LOCKS="0", GIT_TERMINAL_PROMPT="0")
CAPTURE_PATH = ".git/ai/working_logs/74262c55adc76cdf6784121e9a0f834c40e51fee"
CAPTURE_PID = "24523"
RESERVE_BYTES = 5905580032
BATCH_LIMIT = 512 * 1024**2


def git(args):
    r = subprocess.run(["/usr/bin/git", "--no-optional-locks", "-c", "gc.auto=0",
                        "-c", "maintenance.auto=false", *args], cwd=PROJECT,
                       env=ENV, capture_output=True, text=True)
    if r.returncode:
        raise RuntimeError(f"Native read failed: {args}: {r.stderr}")
    return r.stdout


def rel(p):
    return str(p.relative_to(PROJECT))


def metadata(p):
    s = p.lstat()
    return {"kind": "regular" if stat.S_ISREG(s.st_mode) else
            "directory" if stat.S_ISDIR(s.st_mode) else
            "symlink" if stat.S_ISLNK(s.st_mode) else "other",
            "size": s.st_size, "allocated_bytes": s.st_blocks * 512,
            "device": s.st_dev, "inode": s.st_ino, "mode": oct(stat.S_IMODE(s.st_mode)),
            "mtime_ns": s.st_mtime_ns, "ctime_ns": s.st_ctime_ns}


def tree_metadata(p):
    digest = hashlib.sha256()
    counts = Counter()
    logical = allocated = 0
    control_rows = []
    role_counts = Counter()
    for base, ds, fs in os.walk(p, followlinks=False):
        ds.sort()
        fs.sort()
        for name in [*ds, *fs]:
            q = Path(base) / name
            m = metadata(q)
            digest.update(json.dumps({"path": str(q.relative_to(p)), **m},
                                     sort_keys=True).encode() + b"\n")
            counts[m["kind"]] += 1
            if m["kind"] != "regular":
                continue
            logical += m["size"]
            allocated += m["allocated_bytes"]
            role = "blob_payload" if q.parent.name == "blobs" else q.name
            role_counts[role] += 1
            if role != "blob_payload":
                control_rows.append({"path": str(q.relative_to(p)), **m})
    return {"logical_bytes": logical, "allocated_bytes": allocated,
            "entry_counts": dict(counts), "role_counts": dict(role_counts),
            "control_metadata": control_rows, "metadata_signature": digest.hexdigest(),
            "body_hashes_verified": False}


def oid_marker(p):
    q = p / ".committed_as"
    if not q.exists():
        return {"exists": False, "valid_exact40hex": False, "oid": None}
    m = metadata(q)
    if m["kind"] != "regular" or m["size"] != 40:
        return {"exists": True, "valid_exact40hex": False, "oid": None,
                "metadata": m, "reason": "not a regular exact40-byte marker; value not read"}
    with q.open("rb") as h:
        value = h.read(41)
    valid = bool(re.fullmatch(rb"[0-9a-f]{40}", value))
    return {"exists": True, "valid_exact40hex": valid,
            "oid": value.decode() if valid else None, "metadata": m,
            "read_limit_bytes": 41, "nonsecret_oid_only": True}


def scoped_handles():
    argv = ["/usr/sbin/lsof", "-nP", "-Fpcfan", "+D", str(AI)]
    r = subprocess.run(argv, cwd=PROJECT, capture_output=True, text=True)
    handles = []
    current = {}
    pid = cmd = None
    for line in r.stdout.splitlines():
        if not line:
            continue
        key, value = line[0], line[1:]
        if key == "p":
            pid, current = value, {}
        elif key == "c":
            cmd = value
        elif key == "f":
            current = {"pid": pid, "command": cmd, "fd": value}
        elif key == "a":
            current["access"] = value
        elif key == "n":
            q = Path(value)
            if q == AI or AI in q.parents:
                row = {**current, "path": rel(q),
                       "owned_parent_capture": pid == CAPTURE_PID,
                       "write_capable": current.get("access") in {"w", "u"}}
                handles.append(row)
    return {"argv": argv, "exit_code": r.returncode, "stdout": r.stdout,
            "stderr": r.stderr, "handles": handles,
            "interpretation": "Exit1 can coexist with matching handles; evaluate structured output. No-FD observations do not prove queue quiescence."}


def main():
    started = datetime.now(timezone.utc).isoformat()
    if shutil.disk_usage(PROJECT).free < RESERVE_BYTES:
        raise SystemExit("Current user5.5GiB reserve not met; no output written")
    plan_bytes = PLAN.read_bytes()
    plan = json.loads(plan_bytes)
    by_admin = {w["admin_id"]: w for w in plan["worktrees"] if w.get("admin_id")}
    registry = git(["worktree", "list", "--porcelain"])
    heads = []
    for chunk in registry.strip().split("\n\n"):
        fields = dict(line.partition(" ")[::2] for line in chunk.splitlines())
        if "worktree" not in fields:
            continue
        p = Path(fields["worktree"])
        if p == PROJECT:
            admin = "main"
        elif p.is_dir() and (p / ".git").exists():
            native_dir = git(["-C", str(p), "rev-parse", "--absolute-git-dir"]).strip()
            admin = Path(native_dir).name
        else:
            admin = next((w["admin_id"] for w in plan["worktrees"]
                          if w.get("path") == str(p)), None)
        heads.append({"path": str(p), "head": fields.get("HEAD"), "admin_id": admin,
                      "prunable": "prunable" in fields, "exists": p.is_dir(),
                      "main": p == PROJECT,
                      "native_readable": p == PROJECT or
                      (p.is_dir() and (p / ".git").exists() and "prunable" not in fields)})
    active = {h["admin_id"]: h for h in heads if h["native_readable"]}
    managed = {a for a, h in active.items() if a != "main"}
    handle_info = scoped_handles()
    writer_paths = [h["path"] for h in handle_info["handles"] if h["write_capable"]]
    ref_text = git(["for-each-ref", "--format=%(objectname) %(refname)", "refs/heads",
                    "refs/conservation/worktree-lifecycle-20261014"])
    refs = defaultdict(list)
    for line in ref_text.splitlines():
        oid, name = line.split(" ", 1)
        refs[oid].append(name)
    rows = []
    roots = [("main", AI / "working_logs")]
    roots.extend((p.parent.name, p) for p in sorted((AI / "worktrees").glob("*/working_logs")))
    for admin, root in roots:
        for p in sorted(root.iterdir()):
            if not p.is_dir() or p.is_symlink():
                continue
            base = p.name.removeprefix("old-")
            oid_ok = bool(re.fullmatch(r"[0-9a-f]{40}", base))
            m = tree_metadata(p)
            marker = oid_marker(p)
            workflow = by_admin.get(admin)
            current = active.get(admin)
            writer = any(x == rel(p) or x.startswith(rel(p) + "/") for x in writer_paths)
            row = {"namespace_id": admin + "/" + p.name, "path": rel(p),
                   "admin_id": admin, "base_commit_id": base if oid_ok else None,
                   "namespace_form": "old" if p.name.startswith("old-") else "plain",
                   "committed_as": marker, "archived_at_marker_exists": (p / ".archived_at").exists(),
                   "metadata": m, "native_admin_directory_exists":
                   admin == "main" or (PROJECT / ".git" / "worktrees" / admin).is_dir(),
                   "source_workflow": {k: workflow.get(k) for k in
                       ["path", "head", "purpose", "lifecycle", "owner", "codex_managed",
                        "retirement_blocker", "recovery", "content_recovery_verified"]}
                       if workflow else None,
                   "current_admin_head": current["head"] if current else None,
                   "base_current_head_associations": [h for h in active.values() if h["head"] == base],
                   "base_registered_head_associations": [h for h in heads if h["head"] == base],
                   "committed_current_head_associations": [h for h in active.values()
                        if marker["oid"] and h["head"] == marker["oid"]],
                   "base_ref_head_associations": refs.get(base, []),
                   "observed_write_capable_handle": writer,
                   "private_control_bodies_parsed": False}
            if row["path"] == CAPTURE_PATH:
                category = "parent_capture_74262_excluded"
                reason = "Assigned parent owner is already capturing this exact namespace; no duplicate candidate archive."
            elif writer:
                category = "observed_writer_protected"
                reason = "Matching write-capable scoped descriptor requires exact writer resolution."
            elif not oid_ok or m["entry_counts"].get("symlink", 0) or (
                    marker["exists"] and not marker["valid_exact40hex"]):
                category = "invalid_or_unclosed_metadata_protected"
                reason = "Malformed ID/marker or symlink requires specific metadata/closure resolution."
            elif current and base == current["head"]:
                category = "current_plain_head_protected"
                reason = "Exact installed HEAD consumer selects this base in its current namespace."
            elif current and marker["oid"] == current["head"]:
                category = "current_commit_reset_context_protected"
                reason = "Installed historical-reset lookup uses this old-base marker for the current commit."
            elif admin in managed and not (
                    row["namespace_form"] == "old" and marker["valid_exact40hex"]):
                category = "unconsumed_managed_workflow_protected"
                reason = "Existing managed owner remains blocked_owner_release; ordinary/unmarked log may retain unconsumed workflow state."
            elif admin in managed:
                category = "historical_consumed_managed_manual_gate"
                reason = "Exact old-base committed marker is historical to this owner; future HEAD/reset use needs exact rehydration first, with owner batch admission."
            elif admin == "main" and row["namespace_form"] == "old" and marker["valid_exact40hex"]:
                category = "historical_consumed_main_manual_gate"
                reason = "Consumed historical main context; no current HEAD/reset match; restore before future historical checkout/reset."
            elif admin == "main":
                category = "historical_main_plain_manual_gate"
                reason = "Historical main base distinct from current HEAD; preserve unconsumed bytes and restore before historical HEAD use."
            else:
                category = "historical_inactive_admin_manual_gate"
                reason = "Admin is outside seven existing managed workflows; exact historical identity retained; absence/age alone is not deletion proof."
            row.update({"classification": category, "classification_reason": reason,
                        "cold_candidate": category.endswith("manual_gate"),
                        "fully_conserved_for_retirement": False,
                        "future_operation_gate": "Rehydrate exact original namespace before matching HEAD/worktree revival or GitAI reset/replay; protect shared Git objects and root/admin controls."})
            rows.append(row)
    ids = sorted({r["base_commit_id"] for r in rows if r["base_commit_id"]} |
                 {r["committed_as"]["oid"] for r in rows if r["committed_as"]["oid"]})
    checked = subprocess.run(["/usr/bin/git", "--no-optional-locks", "cat-file",
                              "--batch-check=%(objectname) %(objecttype) %(objectsize)"],
                             cwd=PROJECT, env=ENV, input="\n".join(ids) + "\n",
                             capture_output=True, text=True)
    objects = {}
    for line in checked.stdout.splitlines():
        parts = line.split()
        objects[parts[0]] = {"type": parts[1], "size": int(parts[2]) if len(parts) == 3 else None}
    for row in rows:
        row["base_shared_object_metadata"] = objects.get(row["base_commit_id"])
        row["committed_shared_object_metadata"] = objects.get(row["committed_as"]["oid"])
    groups = defaultdict(list)
    for row in rows:
        groups[row["admin_id"]].append(row)
    admin_rows = []
    for p in sorted((AI / "worktrees").iterdir()):
        if not p.is_dir() or p.is_symlink():
            continue
        admin = p.name
        workflow = by_admin.get(admin)
        admin_rows.append({"admin_id": admin, "path": rel(p),
                           "log_namespace_ids": [r["namespace_id"] for r in groups.get(admin, [])],
                           "metadata": tree_metadata(p),
                           "current_head": active.get(admin, {}).get("head"),
                           "source_workflow": {k: workflow.get(k) for k in
                               ["path", "head", "purpose", "lifecycle", "owner",
                                "retirement_blocker", "content_recovery_verified"]}
                               if workflow else None,
                           "classification": "current_managed_shared_controls_protected"
                           if admin in managed else "historical_admin_manual_gate",
                           "fully_conserved_for_retirement": False})
    units = []
    for admin, logs in sorted(groups.items()):
        all_candidate = all(r["cold_candidate"] for r in logs)
        if admin not in managed and admin != "main" and all_candidate:
            p = AI / "worktrees" / admin
            units.append({"path": rel(p), "unit_kind": "whole_inactive_admin_namespace",
                          "log_namespace_ids": [r["namespace_id"] for r in logs],
                          "metadata": tree_metadata(p), "source_workflow": logs[0]["source_workflow"]})
        else:
            for row in logs:
                if row["cold_candidate"]:
                    units.append({"path": row["path"], "unit_kind": "single_historical_working_log",
                                  "log_namespace_ids": [row["namespace_id"]],
                                  "metadata": row["metadata"], "source_workflow": row["source_workflow"]})
    for row in admin_rows:
        if not row["log_namespace_ids"] and row["admin_id"] not in managed:
            units.append({"path": row["path"], "unit_kind": "whole_inactive_empty_log_admin_namespace",
                          "log_namespace_ids": [], "metadata": row["metadata"],
                          "source_workflow": row["source_workflow"]})
    batches = []
    batch = []
    size = 0
    for unit in sorted(units, key=lambda r: (-r["metadata"]["logical_bytes"], r["path"])):
        amount = unit["metadata"]["logical_bytes"]
        if batch and size + amount > BATCH_LIMIT:
            batches.append(batch)
            batch, size = [], 0
        batch.append(unit)
        size += amount
    if batch:
        batches.append(batch)
    batch_rows = []
    for i, items in enumerate(batches, 1):
        logical = sum(v["metadata"]["logical_bytes"] for v in items)
        allocated = sum(v["metadata"]["allocated_bytes"] for v in items)
        entries = sum(sum(v["metadata"]["entry_counts"].values()) for v in items)
        overhead = max(16 * 1024**2, entries * 2048)
        name = f"historical-remainder-{i:03d}"
        batch_rows.append({"batch_id": name, "original_paths": [v["path"] for v in items],
                           "log_namespace_ids": [n for v in items for n in v["log_namespace_ids"]],
                           "unit_count": len(items), "logical_bytes": logical,
                           "allocated_bytes": allocated, "metadata_tar_budget_bytes": overhead,
                           "estimated_max_archive_new_bytes": logical + overhead,
                           "estimated_full_restore_new_bytes": allocated + overhead,
                           "incremental_reserved_new_bytes": logical + allocated + 2 * overhead,
                           "minimum_available_bytes_before_batch":
                           RESERVE_BYTES + logical + allocated + 2 * overhead,
                           "xz_policy": "xz -9, one owner batch at a time; no implicit multithread oversubscription",
                           "proposed_archive_directory": "data/archives/gitai-current-preservation-20261014/" + name,
                           "proposed_disposable_boundary": "__deprecated/storage-consolidation-20261014/gitai-cold-manual-gate/" + name,
                           "retirement_accepted": False,
                           "admission_gates": ["Parent-assigned exact mutation owner and batch reservation",
                               "Fresh source no-writer/race/queue admission; unknown global queue is not cleared by this review",
                               "Opaque full bodies plus metadata xz9 archive and complete actual restoration",
                               "Original/source IDs and hashes survive outside root __deprecated",
                               "Exact original-path rehydration ledger gate before future HEAD/worktree/reset use",
                               "Current/protected/admin shared controls and shared Git objects conserved"],
                           "units": items})
        for unit in items:
            unit["proposed_disposable_path"] = batch_rows[-1]["proposed_disposable_boundary"] + "/" + unit["path"].removeprefix(".git/ai/")
            unit["exact_rehydration_target"] = unit["path"]
    counts = Counter(r["classification"] for r in rows)
    bytes_by = Counter()
    for row in rows:
        bytes_by[row["classification"]] += row["metadata"]["logical_bytes"]
    summary = {"started_at_utc": started, "completed_at_utc": datetime.now(timezone.utc).isoformat(),
               "registry_sha256": hashlib.sha256(registry.encode()).hexdigest(),
               "lifecycle_plan_sha256": hashlib.sha256(plan_bytes).hexdigest(),
               "lifecycle_plan_updated_utc": plan.get("updated_utc"),
               "log_directory_count": len(rows),
               "distinct_base_commit_ids": len({r["base_commit_id"] for r in rows}),
               "classification_counts": dict(counts), "classification_logical_bytes": dict(bytes_by),
               "current_heads": list(active.values()), "current_managed_admin_ids": sorted(managed),
               "shared_object_id_count": len(objects),
               "shared_object_type_counts": dict(Counter(v["type"] for v in objects.values())),
               "candidate_unit_count": len(units), "candidate_batch_count": len(batch_rows),
               "candidate_logical_bytes": sum(b["logical_bytes"] for b in batch_rows),
               "worktree_admin_namespace_count": len(admin_rows),
               "worktree_admin_namespaces_without_logs": sum(not r["log_namespace_ids"] for r in admin_rows),
               "historical_admin_namespaces_without_logs_included": sum(
                   not r["log_namespace_ids"] and r["admin_id"] not in managed for r in admin_rows),
               "current_phase_reserve_bytes": RESERVE_BYTES,
               "free_bytes": shutil.disk_usage(PROJECT).free,
               "raw_mutations_or_archives_created": False, "space_freed_bytes": 0,
               "queue_state": "Unknown: no permitted project-scoped read-only queue contract established; global daemon/config/session state not inspected.",
               "age_or_expiry_used_as_classification_predicate": False,
               "scoped_lsof": handle_info,
               "registry_after_equal": registry == git(["worktree", "list", "--porcelain"])}
    (OUT / "all-namespace-classification.json").write_text(json.dumps(
        {"summary": summary, "registered_heads": heads, "rows": rows,
         "admin_namespaces": admin_rows,
         "root_shared_controls_policy": "Retain .git/ai root rewrite_log, locks, post_commit_processed, logs, root metadata, and worktrees/.DS_Store; no cold batch includes these common live controls."}, indent=2) + "\n")
    (OUT / "cold-candidate-batches.json").write_text(json.dumps(
        {"summary": summary, "batches": batch_rows}, indent=2) + "\n")
    with (OUT / "all-namespace-index.csv").open("w", newline="") as h:
        writer = csv.DictWriter(h, fieldnames=["namespace_id", "path", "admin_id", "base_commit_id",
              "committed_as", "classification", "logical_bytes", "allocated_bytes", "regular_files",
              "current_admin_head", "source_workflow_head", "source_workflow_lifecycle"])
        writer.writeheader()
        for row in rows:
            workflow = row["source_workflow"] or {}
            writer.writerow({"namespace_id": row["namespace_id"], "path": row["path"],
                "admin_id": row["admin_id"], "base_commit_id": row["base_commit_id"],
                "committed_as": row["committed_as"]["oid"], "classification": row["classification"],
                "logical_bytes": row["metadata"]["logical_bytes"],
                "allocated_bytes": row["metadata"]["allocated_bytes"],
                "regular_files": row["metadata"]["entry_counts"].get("regular", 0),
                "current_admin_head": row["current_admin_head"],
                "source_workflow_head": workflow.get("head"),
                "source_workflow_lifecycle": workflow.get("lifecycle")})
    print(json.dumps({k: v for k, v in summary.items() if k != "scoped_lsof"}, indent=2))


if __name__ == "__main__":
    main()
