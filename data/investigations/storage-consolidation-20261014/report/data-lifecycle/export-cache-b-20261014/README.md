# Export-cache batch B disposition

Date: 2026-10-14. This report covers only the B-owned export compiler/output roots after the parent split; A2 topics, the four retained topic prefixes, nested `__deprecated` roots, source/evidence inputs, worktrees, and other concurrently assigned areas are outside this scope.

## Result

All 188 B-owned candidate roots (18,374,054,495 logical bytes) completed archive verification, full restoration proof, and same-volume disposition. The refreshed `progress.json` reports 42/42 batches and roots moved, zero pending moves, zero unprocessed bytes, and state `completed`. Original roots and complete restore copies are together under the exact new boundary `__deprecated/export-cache-b-reviewed-20261014`; no deletion was performed. The root task retains sole final-deletion ownership.

The worker-A active-material archive was adopted only after comparing its independent validation receipt, then its six source roots and six complete restore roots were moved by B. The archive SHA-256 is `9c888e6e10c389f1dfd13335242e91140af00f447235a7619fccd881ffd34fea`; the per-batch receipt is `batch-active-material-adoption.json`.

Every archive batch has an xz-9 archive, sealed inventory and hashes, successful full extraction/restoration, exact nanosecond source mtime reapplication, and independent source/restore type, mode, uid/gid, content hash, and xattr comparison before sources were moved. The initial metadata preflight covered 226,221 entries / 28,555,624,624 bytes in the original larger B assignment; it found no ACLs, nonzero flags, hardlinks, or special files. Unknown historic source/toolchain profile identity was kept explicit in `source-identity-index.json`; no candidate was declared rebuildable from its filename.

After all batch moves, 42 extraction helper namespaces remained, each containing its xattr recovery JSON and empty extraction parents. Their fresh ACL/flags/owner/xattr/lsof preflight passed; all 42 were moved without deletion to `__deprecated/export-cache-b-reviewed-20261014/remaining-restore-metadata/<label>`. The complete before/after receipt is `remaining-restore-metadata-disposition.json` (450 entries / 54,847 bytes).

## Audit trail

`progress.json` is the current B-only denominator and status. Per-batch archive/member/restore/move receipts use the `batch-*.json` and `custom-disposition-*.json` names. `metadata-preflight.json`, `source-identity-index.json`, `execution-plan.json`, and the immutable parent queue hash in `progress.json` preserve the preflight, identity, grouping, and queue provenance. `assignment.json`, `b-assignment.json`, `A2-assignment.json`, and `topic-ownership.json` record the partition; the root-owned topic registry was not edited by B.

The final read-only `scripts/dev/storage_check.py` run reported `ok: false` because 23 B archive labels were not indexed in the central archive index at check time (16 A2 labels and two other labels were also unindexed). This worker did not modify the central index. It reported no root build paths, orphan root outputs, staged additions, or manifest duplicates; the `notes-core-timing-20261014` task variant was active with its reserved cache as expected. Root should reconcile index coverage and rerun the checker after other assigned batches finish.
