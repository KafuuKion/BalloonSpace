# Supplemental compiler-census dispositions — 2026-10-14

This report closes the supplemental non-SVG paths that remained in the Stage 8 compiler-output census after the first assigned export-cache batches. It preserves mixed build/test evidence as cold, valuable material; it does not classify these roots as disposable caches or claim they can be rebuilt. The exact archive manifests retain the historical source and toolchain identity evidence. A profile not explicitly established by that evidence remains unknown.

## Disposition batches

| Batch | Roots | Logical bytes | Archive bytes | SHA-256 | Result |
|---|---:|---:|---:|---|---|
| `compiler-census-supplement-b-20261014` | 48 | 672,079,348 | 89,248,192 | `0aba75d73e8d167f15d950af5f5bc33a9cfa18b90089d76f01cbdbdf22269137` | xz integrity, all member hashes, full extraction, exact nanosecond mtime reapplication, independent type/mode/uid/gid/hash/xattr comparison passed; 48 source roots and 48 matched full restores moved. |
| `compiler-census-a2-residual-mixed-20261014` | 50 | 969,048,969 | 94,758,024 | `fd0443c0c2475faa1551db96041f3c19c7eec76890f50840b7d7343f26b54e7a` | Same full proof; 50 source roots and 50 matched full restores moved. |

The second batch was separately classified as **valuable cold mixed build/test evidence**, not cache-only. It contains residual XCTest, dSYM, resource and generated-build leaves from A2-owned topic packages, excluding all 123 exact A2-assigned original paths. A2's completion and no-follow final-path audit were checked first; its exact assigned originals were absent. The receipts and crosswalk remain cited in the batch status.

Both archives are under `data/archives/`. Source and full restore copies are staged under the new exact boundary `__deprecated/supplement-census-reviewed-20261014/<label>/{source,restore}/`. Nothing was deleted and no physical space was reclaimed by these same-volume moves. The two helper restoration metadata trees, containing only their xattr recovery member plus preserved directory shells, were moved with fresh full-manifest receipts to `__deprecated/supplement-census-reviewed-20261014/remaining-restore-metadata/<label>/`. Original per-entry nanosecond mtimes are sealed in the archive manifests and restored for the full test before moves. Fresh lsof, ACL, file-flag, uid/gid and xattr checks passed before archive/moves; all roots were uid/gid 504:20. There were no xattrs in either source batch.

The first batch included two exactly empty directory trees (`data/investigations/quota-window-20261013/gas-replacement-native/native-diagnostic` and `data/investigations/release-contract-g0-g3-math-red-2026-10-01/local-builds`). Their current empty-shell metadata was preserved in the manifests and staged copies; stale census logical-byte estimates for those paths are not claimed as recovered space.

## Census reconciliation and remaining owner

The Stage 8 census snapshot currently contains 138 rows. A fresh no-follow existence check found 136 absent and exactly two present:

* `data/exports/svg-authoring-successor-20261013-r1/chain/build`
* `data/exports/svg-authoring-successor-20261013-r1/successor-chain/build`

Both remaining paths belong to the excluded SVG topic and are owned by the residual storage audit. No SVG path or ancestor was modified by this batch. The snapshot SHA-256 and current path checks are in `supplemental-closure.json`. A2's assigned 123 exact paths were already absent per A2's final source-path audit; its separate 114 moved roots remain staged in A2's own deprecated namespace under its owner receipts.

The root owner retains all final deletion authority. These supplemental sources and restores remain reviewable in the quarantine boundary until root's pinned-control and fresh-CAS checks authorize any later disposal.

## Verification and handoff

Per-path movement receipts use `migrate.move` and preserve complete SHA/inode/mode/owner manifests. The batch status JSON documents archive hashes, member counts, liveness checks, restoration roots, and per-root source/restore destinations. Archive controls are separate from RootDep. Helper sidecar move receipts are `data/investigations/storage-consolidation-20261014/root/supplement-restore-meta-7a3c8d1ba4636341.json` and `.../supplement-restore-meta-6f7bc6b2848ec33e.json`.

`python3 scripts/dev/storage_check.py` was run read-only. It reported 40.85 GB free, no root output directories, no broken current links, no staged additions, and no nested active-data boundary. It returned `ok: false` for pre-existing or separately owned findings: an invalid `notes-core-timing-20261014` task-ledger row; pending `curve-native-acceptance-20261013` and registered-worktree dispositions; and the archive index needs a discoverable entry for this second archive. The first archive was already indexed. The root owner owns `data/archives/README.md` and should add the second stable archive listing. Full JSON result: `storage-check-result.json`.
