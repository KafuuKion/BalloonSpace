#!/usr/bin/env python3
"""Integrate reviewed package records into the one current discovery index.

This does not infer disposability from a package name or validate archive bodies.
Those proofs remain in the linked owner reports.
"""
import json
from pathlib import Path
from datetime import datetime, timezone

BASE = Path(__file__).resolve().parents[4]
REPORT = BASE / "data/investigations/storage-consolidation-20261014"


def load(path):
    return json.loads((BASE / path).read_text())


def write(path, data):
    target = BASE / path
    target.parent.mkdir(parents=True, exist_ok=True)
    target.write_text(json.dumps(data, ensure_ascii=False, indent=2) + "\n")


def regular(value):
    p = BASE / value
    return p.is_file() and not p.is_symlink() and p.stat().st_size > 0


domains = {
    "archives": "Conserved historical source, requirements and verified cold recovery packages.",
    "assets": "Supporting asset reviews; shipping assets remain in the product input directories.",
    "build-cache": "Active reusable SwiftPM caches and explicitly owned temporary task variants.",
    "build-evidence": "Frozen compiler and diagnostic evidence with source provenance and recovery limitations.",
    "exports": "Outbound result deliveries, recovery packets and their original verification receipts.",
    "indexes": "Compact canonical discovery and lifecycle records; original verification receipts remain provenance.",
    "investigations": "Task experiments, native validation and compact evidence/progress summaries.",
    "perf": "Existing performance references and measurements with bounded source identities.",
    "physics": "Existing physics research and test evidence.",
    "research": "Existing project research and reference inputs.",
    "source-candidates": "Unmerged source candidates with preserved branch/source identity.",
    "tests": "Existing test inputs and validation evidence.",
    "worktrees": "Registered independent Git worktrees managed by supported Git lifecycle operations.",
}
roots = []
for name, purpose in domains.items():
    recovery = "data/archives/README.md" if name == "archives" else "data/README.md"
    roots.append(dict(path="data/" + name, purpose=purpose, lifecycle="canonical-domain",
                      source_identity="Existing project domain; per-topic source identities are recorded separately.",
                      recovery=recovery, owner="project maintainers", references=[recovery, "PROJECT_LAYOUT.md"]))

source = load("data/investigations/storage-consolidation-20261014/report/data-lifecycle/exports-investigations-index-entries.json")
packages = {}
fields = ("path", "purpose", "lifecycle", "source_identity", "recovery", "owner", "references",
          "recovery_assessment", "unique_value", "disposition_reason", "classification_warning")
for row in source["packages"]:
    if (BASE / row["path"]).is_dir():
        item = {k: row[k] for k in fields if k in row}
        item["assessment_record"] = "data/investigations/storage-consolidation-20261014/report/data-lifecycle/exports-investigations-index-entries.json"
        packages[item["path"]] = item

for domain in ("exports", "investigations", "archives"):
    for p in sorted((BASE / "data" / domain).iterdir()):
        rel = str(p.relative_to(BASE))
        archive_file = p.is_file() and p.name.endswith((".tar", ".xz", ".gz", ".zip", ".tgz", ".zst"))
        if p.is_symlink() or not (p.is_dir() or archive_file) or rel in packages:
            continue
        candidates = [rel + "/" + n for n in ("README.md", "RESTORE-HERE.md", "verification.json", "index.json")] if p.is_dir() else []
        recovery = next((x for x in candidates if regular(x)), "data/" + domain + "/README.md")
        if not regular(recovery):
            recovery = "data/README.md"
        purpose = "Existing " + domain + " package; original per-file provenance and recovery limitations are preserved in the linked review."
        identity = "Original source identity is not inferred from its filename; consult the linked original receipts."
        lifecycle = "retained-reviewed-discovery; payload disposition is recorded in the linked owner report"
        refs = [recovery]
        if domain == "archives":
            refs.append("data/archives/README.md")
            if rel.endswith("worktree-conservation-20261014"):
                purpose = "Conserving Git history, unique dirty/untracked bodies, native administrative records and complete worktree reconstruction evidence."
                refs.append("data/investigations/storage-consolidation-20261014/worktree-lifecycle/README.md")
                lifecycle = "retained-verified-native-conservation; seven managed originals await supported owner release"
            elif rel.endswith("preservation-review-20261014"):
                purpose = "Historical data removed from the disposable boundary and individually reviewed for compression, exact duplicates and safe retirement."
                lifecycle = "retained-reviewed-provenance; all33 individual dispositions are in the dated report"
            elif regular(rel + "/verification.json"):
                proof = load(rel + "/verification.json")
                identity = {k: proof[k] for k in ("sha256", "archive_bytes", "member_count", "full_restore") if k in proof}
                purpose = "Verified cold preservation with complete member hashes and an actual restoration test; reviewed metadata scope is in the recovery instructions."
                lifecycle = "retained-verified-cold-preservation"
        if rel.endswith("storage-consolidation-20261014"):
            purpose = "Consolidation decisions, migration ledger, source conservation, verification and final storage accounting."
            lifecycle = "active-owned-investigation"
            if regular(rel + "/report/final-acceptance.json") and load(rel + "/report/final-acceptance.json").get("accepted") is True:
                lifecycle = "completed-local-consolidation; external publication and managed-worktree gates explicit"
        if rel.endswith(("notes-core-timing-20261014", "notes-core-native-20261014")):
            purpose = "Reserved isolated Notes Core native timing task with exact source/profile pins required before compile."
            lifecycle = "active-reservation-excluded-from-consolidation"
            identity = "Source/profile pending the separate parent-dispatched task; no timing claim from the reservation."
            if rel.endswith("notes-core-timing-20261014"):
                purpose = "Closed empty precursor reservation; actual parent-dispatched native task used notes-core-native-20261014."
                lifecycle = "completed-superseded-unused"
                identity = "No compilation or timing occurred here; completed exact source/timing evidence is in notes-core-native-20261014."
                refs += ["data/investigations/notes-core-native-20261014/RESULTS.md"]
            if rel.endswith("notes-core-native-20261014") and regular(rel + "/COMPLETED.json"):
                lease = load(rel + "/COMPLETED.json")
                if lease.get("reservationReleased") is True:
                    purpose = "Completed isolated Notes Core timing: exact native parity, bounded per-phase timings, cross-platform divergence and verified Drive recovery."
                    lifecycle = "completed-reviewed-results; reproducible cache retired by original task owner"
                    identity = "Exact 13730934 baseline and fcfccd11 candidate source pins are in RESULTS.md; 1000 native parity checks passed, performance remains over budget."
                    refs += [rel + "/COMPLETED.json", rel + "/RESULTS.md"]
        packages[rel] = dict(path=rel, purpose=purpose, lifecycle=lifecycle, source_identity=identity,
                             recovery=recovery, owner="project maintainers; original task provenance remains linked", references=list(dict.fromkeys(refs)))

# A live parallel owner is authoritative over the generic reviewed-topic label.
# Exact reservations protect their inputs; they do not establish test success.
reservation_path = REPORT / "root/active-task-reservations.json"
if reservation_path.is_file():
    for reservation in json.loads(reservation_path.read_text())["reservations"]:
        name = reservation["path"]
        if (reservation.get("exclude_from_migration_compression_deletion") is True
                and reservation.get("state") in ("reserved-owner-protected", "active", "running")
                and name in packages):
            item = packages[name]
            item.update(purpose=reservation["purpose"], owner=reservation["owner"],
                        lifecycle="active-reservation-excluded-from-consolidation",
                        source_identity="Parent-owned parallel task; exact source/profile and execution claims belong to its owner receipts.",
                        assessment_record=str(reservation_path.relative_to(BASE)))
            item["references"] += [name + "/" + leaf for leaf in
                                   ("RESERVED.json", "RUNNING.json") if regular(name + "/" + leaf)]
        elif reservation.get("state") == "completed-released" and name in packages:
            item = packages[name]
            completion = reservation.get("release_evidence")
            if completion and regular(completion):
                proof = load(completion)
                if proof.get("lease") == "released":
                    item.update(lifecycle="completed-bounded-evidence; owner lease released",
                                purpose="Completed parent-dispatched native validation with explicitly open acceptance gates; storage disposition follows its owner preservation receipts.",
                                source_identity={k: proof[k] for k in ("sourceIdentity", "nativeAdapterIdentity", "GateA", "GateB") if k in proof},
                                owner=reservation["owner"])
                    item["references"].append(completion)
                    if regular(name + "/RESULTS.md"):
                        item["references"].append(name + "/RESULTS.md")

# Frozen assessment references are provenance; the current discovery index must
# point to current regular entry points after completed cache/evidence retirement.
reference_repairs = []
for name, item in packages.items():
    previous = list(item.get("references", []))
    current = [value for value in previous if regular(value)]
    recovery = item.get("recovery")
    if not isinstance(recovery, str) or not regular(recovery):
        candidates = [name + "/" + n for n in ("README.md", "RESULTS.md", "index.json", "verification.json")] if (BASE / name).is_dir() else []
        domain = Path(name).parts[1]
        candidates += ["data/" + domain + "/README.md", "data/README.md"]
        recovery = next(value for value in candidates if regular(value))
        reference_repairs.append(dict(package=name, old_recovery=item.get("recovery"), current_recovery=recovery,
                                     reason="Current discovery after verified disposition; frozen source assessment remains unchanged."))
        item["recovery"] = recovery
    if recovery not in current:
        current.append(recovery)
    if previous != current:
        reference_repairs.append(dict(package=name, old_references=previous, current_references=current,
                                     reason="Missing historical endpoints remain in the frozen assessment; current links resolve to retained regular recovery entries."))
    item["references"] = current
write("data/investigations/storage-consolidation-20261014/report/structure/current-index-reference-repairs.json",
      dict(schema=1, repairs=reference_repairs))

duplicates = dict(schema=1, purpose="One discovery index for the exact-hash duplicate census and completed dispositions.",
                  census="data/investigations/storage-consolidation-20261014/report/duplicates/summary.json",
                  groups="data/investigations/storage-consolidation-20261014/report/duplicates/duplicate-groups.jsonl",
                  disposition="data/investigations/storage-consolidation-20261014/migration-ledger.json",
                  caveat="Byte equality alone does not establish disposability or erase source provenance; use current conservation receipts.")
forensic = "data/archives/consolidation-forensic-records-20261014"
if regular(forensic + "/verification.json"):
    duplicates.update(groups=forensic + "/consolidation-forensic-records-20261014.tar.xz",
                      groups_member="data/investigations/storage-consolidation-20261014/report/duplicates/duplicate-groups.jsonl",
                      raw_member_inventory=forensic + "/source-manifest.json",
                      restore_entry=forensic + "/README.md",
                      instructions="Historical full hash census is cold. Extract only needed members into a NEW empty directory, verify the original member SHA, and query that disposable extraction; current compact summary and dispositions stay live.")
write("data/indexes/duplicates.json", duplicates)
exclusions = load("data/investigations/storage-consolidation-20261014/root/lifecycle-scan-exclusions.json")["rows"]
write("data/indexes/data-lifecycle.json", dict(schema=1, generated_utc=datetime.now(timezone.utc).isoformat(),
      roots=roots, packages=[packages[k] for k in sorted(packages)],
      indexes=dict(archives="data/archives/README.md", duplicates="data/indexes/duplicates.json",
                   worktrees="data/investigations/storage-consolidation-20261014/worktree-lifecycle/lifecycle-plan.json"),
      scan_exclusions=[{k: r[k] for k in ("path", "purpose", "reference")} for r in exclusions],
      acceptance="Discovery coverage is distinct from archive/restoration/disposal acceptance. Consult the current owner proofs; incomplete work is explicit."))
print(json.dumps(dict(roots=len(roots), packages=len(packages), scan_exclusions=len(exclusions))))
