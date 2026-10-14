# Tracked path reconciliation and staging selection

Read-only staging plan for the root-owned ordinary Git commit. No Git index, refs, commits, product source, or tests were changed. Native `/usr/bin/git` was queried with `GIT_OPTIONAL_LOCKS=0`; no Git mutation was performed.

- Observed HEAD: `afc8c31be3cf166845c12ae7e6e1caac813c9fd8`.
- Refreshed ledger snapshot: `2026-10-14T17:32:37.728839+00:00`; recovery index snapshot: `2026-10-14T17:32:33.696477+00:00`.
- Deleted tracked paths: **1656**, old indexed blobs total **119,061,490 bytes**. `deleted-path-blob-size.nul` stores NUL-terminated triples `(old path, blob OID, decimal size)`; `proposed-delete-oldpaths.nul` is the exact old-path deletion list.
- Reconciled dispositions: `{'current_path': 1316, 'verified_exact_duplicate': 57, 'verified_cold_archive': 283}`. All paths are within project `data/`; no current destinations are missing; all cold and exact duplicate pointers have path-level verification records; gaps: **0**.
- Proposed explicit additions: **216 files**, **2,666,122 bytes**: **{'small_readable_canonical_topic_document': 93, 'small_topic_script_or_reproducible_tool': 111, 'bounded_D1_source_snapshot_referenced_by_canonical_audit': 12}**. Each current path is matched to its old tracked path, blob OID, current SHA-256, size and reason in `proposed-add-crosswalk.jsonl`. `proposed-add-paths.nul` is the exact NUL-delimited add list.
- `source-selection.jsonl` also records every extant moved path as either an add candidate or an explicit exclusion, including generated outputs, fixtures, manifests, old source snapshots and historical attempts.
- Source/Tests status is clean (`0` tracked changes). No Source/Tests paths were written or compiled.
- `source-compiler-identity.json` pins current `Package.swift` by SHA-256, `HEAD`, selected script/source blob IDs and current-file SHA-256 values, and the installed Swift compiler version. It is identity evidence only; no source was compiled or tested.

## Selection policy

All 93 small Markdown files under moved canonical investigation topics are proposed as readable topic documentation. The 111 Python files are small topic scripts or reproducible tools; nine initial/failed/duplicate variants are excluded. Twelve Swift source files from the D1 implementation snapshot are proposed because the canonical D1 audit references that source tree; the neighboring `Tests` snapshots are excluded. Other experimental Swift candidates, baselines, generated fixture applications, and extracted declarations are excluded from ordinary additions. JSON source manifests, compiler manifests, execution outputs and large inventories are excluded unless a separate owner selects a canonical index/control item. Logs, CSV/SVG/PNG/mesh outputs, cold carriers and full source-manifest payloads remain excluded.

Use the exact NUL lists for a normal reversible Git add operation. Root reviews and executes the commit after the GitAI capture hold is released. No history rewrite, broad directory add, or GitAI mutation is proposed.

## Storage check

`python3 scripts/dev/storage_check.py` exited 0 in read-only mode. It reported 109,080,641,536 bytes available (above the 10 GiB floor), a complete SwiftPM scan at 1,038,794,752 allocated bytes (below the 4 GiB review ceiling), `.git/ai` at 8,110,080 allocated bytes (below the 1 GiB ceiling), and no staged additions. The only finding is the existing warning for seven managed worktrees with pending/blocked dispositions. The earlier broken link and GitAI size warnings are absent from this refreshed scan.

## Evidence hash pins

- `data/investigations/storage-consolidation-20261014/migration-ledger.json` SHA-256 `28a1a9bb6b63e4d7a14f793e732b334cc07d4cf29ab426a3bff62a06f4f9e9a6`
- `data/investigations/storage-consolidation-20261014/archive-recovery-index.json` SHA-256 `da4e64cfa4381043bbb62323e86d3411221027560821e61932fe08b23cb6e591`
- `data/investigations/storage-consolidation-20261014/resolve_legacy_path.py` SHA-256 `6d8ac932b3582c999c5f19cd035b8a426aba8a7b03f9e3a03b75c4f6a48ecf32`
- `data/investigations/storage-consolidation-20261014/report/archive-all-items/all-items-final-dispositions.json` SHA-256 `baebfa4b8cc29fab0ac48dd1a5dc3c9034ca3c984fe4de4d4186ce5104118f0b`
- `data/investigations/storage-consolidation-20261014/git-maintenance/object-conservation-after.json` SHA-256 `81d253ac966f44101f37a747f206b051a0b89e010dee18393306a59c2b1891a7`
- `data/investigations/storage-consolidation-20261014/root/user-git-maintenance-approval.json` SHA-256 `7052b23f0503321560ab3defac37979275b9598e13f9af5b28e53c6b69fe2ac2`
- `Package.swift` SHA-256 `9aa897f22de3ed762b542ae4fed5c98d406d3326d996faf25e0cb8d7560d0139`.
- `source-manifest.json` SHA-256 `b0ed40728414c79236645283429f5476fa97c0ad7508a0425b1fc5356c26b3ce`.
- `source-compiler-identity.json` SHA-256 `73487a7e2f437c339c79c46f247aa116ba5030031274b99ffd9c29f5b5eab3f4`.
- `path-crosswalk.jsonl` SHA-256 `3202d0062e06bb1480f0201cf74e1ed4c20d4f27b5443341cd9a82262c11560a`.
- `deleted-path-blob-size.nul` SHA-256 `c9b71d0c55085f4dfe7de4bb8e37b64e3479e8549a17a97a5c03a330e1bd63be`.
- `proposed-add-paths.nul` SHA-256 `b80660421dccafaf4bea1e1789e9199f046ddd86913add9d44a0d6a6fd362631`.
- `proposed-delete-oldpaths.nul` SHA-256 `455154d6476624949658c09a12bd42758a55822892378ba0e65897ed59c54211`.
- `proposed-add-crosswalk.jsonl` SHA-256 `40760cca7d2f73ef1ac25813e8906175fc6812baf312208c1916d56ab0f5077e`.


## Independent final staged review

Read-only verification of the root-owned staged selection against `root/git-final-stage-proof.json` completed with `HEAD` still `afc8c31be3cf166845c12ae7e6e1caac813c9fd8`; the ordinary commit remains pending. All 1,656 inventory paths are staged as deletions or rename sources, with no gaps or extra removed paths, and every old blob ID matches the current `HEAD` tree. The staged index's 835 retained add/modify/rename-destination blobs match the proof exactly by path, blob ID and size (10,466,185 bytes). The staged change set is 1,440 deletions, 216 renames, 585 additions and 34 modifications (2,275 change entries). No product `Sources`, `Tests` or `Resources` paths changed; the only Swift additions are the 12 documented D1 audit snapshot files under `data/`.

`git diff --cached --check` reports only the documented original blank line at EOF in `data/archives/historical-versioned-apps-20261014/recipes/capture_source_metadata.py`; its staged blob remains the pinned immutable `151bc19069ff95d7a5553361a9ef9c5eb9559aa2`. Review candidates for the root: nine staged `*.attemptNN*.py` provenance scripts (several explicitly marked blocked) merit an intentional usefulness decision, and the 227 KB `standalone-restore-acceptance/acceptance.json` plus 431 KB `correction-packet-index.json` are substantial but described by their topic README as canonical acceptance/index controls. The 2.0 MB migration ledger is the only staged blob over 1 MiB and is the current canonical resolver ledger. Detailed paths, pins and checks are in [final-staged-independent-review.json](final-staged-independent-review.json).
