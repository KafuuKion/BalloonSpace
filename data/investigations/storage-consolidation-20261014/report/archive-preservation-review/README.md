# Archive preservation review: 33 protected batches

Completed 2026-10-14. The machine-readable [33-batch disposition index](all-33-batch-dispositions.json) covers every `protect-*.json` receipt under `data/archives/preservation-review-20261014/move-receipts/`. It records each source/protected path, counts, file types, largest payloads, hashes, evidence, actual disposition, current path, and source-retirement or root-deletion receipt. No protected source remains in the review staging directory; it now contains receipts, an index, README and empty structure only.

## Actual dispositions

- 27 evidence batches are archived, fully restored and source-staged into the new `__deprecated/archive-reviewed-20261014/` boundary. Their xz packages, indexes, detailed proofs, and recovery recipes remain outside that boundary.
- 2 exact duplicate batches, 1 duplicate-readback/cache batch, 1 inactive rebuildable-cache batch, 1 layout-only-link batch and 1 Finder-metadata-only batch have specific reviewed dispositions and move/deletion receipts. Finder-only data is classified unneeded; no valuable project payload depends on it.
- The three previously retained sources now have final actual dispositions: connected496 and ordinary-material are fully archived and restored, then moved intact into distinct reviewed deprecated paths after fresh liveness checks; Kafuu's gzip duplicate is covered by an existing smaller canonical XZ, both carriers were fully restored, and the exact gzip-only capture manifest is preserved as a report sidecar before the gzip and test restores were moved. No protected batch remains merely labelled “retain” or “pending review.”
- Five reviewed source destinations are still staged in `__deprecated` after the already completed root release phases; the parent/root owner owns their next exact cleanup plan. Staging does not claim space reclaimed. This review performed no deletion.

## Preservation and proof

Detailed archive reports are `native-payloads-01.json`, `native-payloads-02.json`, `native-payloads-03.json`, `svg-import-foundation.json`, `cache-support-04.json`, `delivery-donut-integration-05.json`, `native-diagnostics-06-09.json`, `notes-c1-native-acceptance.json`, `ordinary368-default-off.json`, `ordinary-material-duplicate-archive.json`, `exact-duplicates.json`, `curve-editor-layout-links.json`, `dsstore-storage-review-20261005.json`, and `kafuuairv-storage-inventory.json`.

New final evidence for the three resolved sources is in `connected496-full-restoration-proof.json`, `ordinary-material-full-restoration-proof.json`, `kafuuairv-archive-comparison.json`, `kafuuairv-full-restoration-proof.json`, `kafuuairv-xz-full-restoration-proof.json`, and `kafuuairv-source-mtime-full-restoration-proof.json`. Kafuu's original gzip capture manifest is retained byte-for-byte in `kafuuairv-original-gzip-capture-manifest.json`; the 308 payload members match the existing export XZ path/size/SHA exactly. A fresh XZ extraction also matches all 308 payload modes, owners, and manifest microsecond mtimes. The two root-owned archive control documents restore as current user in unprivileged test copies; this owner mismatch is recorded explicitly, while the original tar headers remain in the retained archive. The independent test archives and source move receipts record metadata checks and exact path transitions. See [Kafuu recovery and disposition](kafuuairv-recovery-and-disposition.md) for the restore procedure and canonical carrier.

The large diagnostic batch uses four sub-250 MiB xz archives and an assembled restore comparison. Ordinary-material uses three sub-225 MiB xz archives, a complete 4,846-entry restore, and a retry recipe that creates a fresh isolated task cache rather than reviving the old warm cache. Connected496 uses eight bounded parts and an assembled full restore. None of these results establishes an unreported performance claim or changes product priorities.

## Root cleanup receipts and space

Root-owned completion records are `data/investigations/storage-consolidation-20261014/root/release-deprecated-completed-20261014.json`, `release-reviewed-cold-stage3-20261014.completed.json`, and `release-reviewed-cold-stage4-20261014.completed.json`. They separately record 4,985,976,473, 3,266,486,872 and 12,032,877,504 logical bytes removed (20,285,340,849 combined). Their matching source destinations are attached per item in `all-33-batch-dispositions.json`; five later staged paths are explicitly excluded from those old receipts.

`python3 scripts/dev/storage_check.py` remains the project-wide final read-only check. The canonical archive index and root cleanup plan are parent-owned and must include the new connected496, ordinary-material and Kafuu receipts before final cleanup.
