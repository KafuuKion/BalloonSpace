# Root scratch retirement review — 2026-10-14

Reviewed only `data/investigations/storage-consolidation-20261014/root/restoration`, `/tmp/kafuuairv-original-capture-xz9-test.tar.xz`, and (per parent’s follow-up) `data/investigations/storage-consolidation-20261014/root/cold-stage2-drive-readback.tar.xz`.

Moved all 33 nonempty restoration subtrees: 438 regular files / 338,836,624 logical bytes. Also moved the exact xz-9 trial file (4,951,712 bytes) and the cold-stage2 Drive readback archive (37,525,832 bytes). All 35 verified same-volume moves used `root/migrate.py`; the original restoration tree now contains zero regular files and seven empty directories. Renames do not free disk blocks; the parent owns final deletion.

Every current payload file matched a verified canonical archive/source-manifest by relative path, size, and SHA-256 (the cold-stage2 packet matched its PACKET-MANIFEST and full-restore receipt). Canonical archive sizes/SHA values and full-restore/member receipts were checked. The cold-stage2 readback and retained export are byte-identical (`e4475034…`), and xz integrity passed. The Kafuuairv trial SHA is `eaf2cd53…`; its comparison receipt records payload coverage by the retained gzip/canonical XZ and that the trial saved only 124 bytes while omitting newer manifest content.

For the 11 xattr fixture/rehearsal subtrees, complete current path metadata and current xattr values were preserved outside `__deprecated` in `residual-metadata-xattr-snapshots.json` (195,762 bytes). `residual-source-verification.json` records all xattr readback differences and confirms each test body/sidecar against its canonical archive/source manifest. These are failed-test snapshots, not claims that the xattr restoration passed. Stage10’s 483 retained proofs have no exact-path intersection with `root/restoration`. Fresh lsof preflight returned no open rows for all 35 moves.

The earlier forensic inventory reported 440 files / 338,851,718 bytes and had no exact path list. Live migration receipts accounted for 438 files / 338,836,624 bytes (2 fewer files / 15,094 fewer bytes); paths were not inferred from the older aggregate.

See `disposition.json` for the exact old/new paths, move receipt IDs/hashes, per-source archive identity, and checksums of metadata/source verification.

`python3 scripts/dev/storage_check.py` returned exit 1. Findings: archive `data/archives/consolidation-stage10-action-records-20261014` lacks purpose/lifecycle metadata and an archive README index entry; `worktree-lifecycle/lifecycle-plan.json` references missing `worktree-lifecycle/recovery-image-review/07-7e16d5c74826-review.json`. These are recorded for parent/root, which owns central indexes.
