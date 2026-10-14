# Storage prevention validation — 2026-10-14

## Scope and result

Independent review covered `scripts/dev/storage_check.py` and `scripts/dev/test_storage_check.py`. The checker remains read-only; it does not remove files, mutate Git state, or follow symlink targets during its nested-data and current-link checks.

Three prevention improvements were made:

- Entry/time-bounded scans of active data and the SwiftPM cache now fail structural acceptance when incomplete. The report still includes the partial counts and scope; run a complete explicit inventory before accepting coverage.
- Current internal Markdown links and archive discovery links are checked with `lstat` at each path component. A symlink cannot make a missing or external target appear like a valid in-project recovery reference. Nested `__deprecated` discovery likewise counts real directories only and does not follow symlinks.
- The report exposes active task-cache leases (owner, source identity, start, declared budget and whether the cache directory exists) and separates registered active worktrees from index rows explicitly marked `retired.../admin_retained`. This preserves historical Git admin evidence without treating it as an active source tree. The checker continues to compare actual Git registrations with the index and flags unindexed registrations and unregistered `data/worktrees` children.

The current task-variants record still identifies `notes-core-timing-20261014` as an active reservation. This checker reports the lease and does not close it. The completed `notes-core-native-20261014` lease must be reflected by the owner in the final ledger before the integrated whole-project check.

The archive index, duplicate-manifest review, root build/output checks, staged blob limits, free-space floor, active-cache usage ceiling, explicit scan exclusions and task-cache ledger checks were retained. No automatic cleanup was added. The existing per-file and total staged-addition thresholds remain 10 MiB and 50 MiB by default; excessive cache usage remains a review warning, while an incomplete measurement is now an error.

## Verification

`python3 scripts/dev/test_storage_check.py -v` passed all 35 storage-check tests. The suite had 32 tests at the start of this focused change; three new tests cover symlink-safe link/archive discovery, active-versus-retired worktree reporting, and visibility of a reserved active lease without an allocated cache directory. Existing checks were preserved. The incomplete-scan test was strengthened to require a failing result, and the nested-boundary test also includes a symlink named `__deprecated`.

`python3 -m py_compile scripts/dev/storage_check.py scripts/dev/test_storage_check.py` and `git diff --check -- scripts/dev/storage_check.py scripts/dev/test_storage_check.py` passed.

The local Git registry inspection showed seven retained ordinary managed worktrees plus 26 historical registrations under the exact retired batch. The latter carry explicit `retired_working_directory_deleted_with_archived_recovery/admin_retained` lifecycle rows; they are reported separately and are not pruned or removed. This is a bounded metadata observation, not a substitute for the owner's source/bundle restoration proofs.

## Integration gate

The full live-project `storage_check.py` result is intentionally pending the parent task's final index/README integration and outstanding owner payload moves. Do not call the overall structure clean while any unindexed archive/topic, nested deprecated boundary, scan-incomplete error, worktree-index mismatch, or other error remains. The final handoff should include the integrated `python3 scripts/dev/storage_check.py` result and its findings; that final run is outside this owner report.
