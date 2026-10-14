# GitAI generated-cache and helper disposition review

Read-only review of `data/archives/gitai-current-preservation-20261014`. No archive content was changed. Review date: 2026-10-14. The six new historical-remainder packets are still being produced, so cleanup candidates remain staged until the root confirms all six sealed and the final coverage report pins their exact manifests.

## Safe generated-cache candidates after source pairing

Each `.pyc` below is generated Python bytecode with a same-directory `.py` source of the same stem. These files are not named by the README restore procedure or `recovery-recipes/scripts-manifest.json`; the human-readable sources and recipe values remain available. The five cache files total 218,574 bytes.

| Candidate path | Bytes | SHA-256 | Paired source to retain |
| --- | ---: | --- | --- |
| `data/archives/gitai-current-preservation-20261014/__pycache__/preserve_and_restore.cpython-314.pyc` | 30,137 | `7216afc39106b01e19dc7b61eb6ed9acb904632860735f65d7de8aa494b071cc` | `data/archives/gitai-current-preservation-20261014/preserve_and_restore.py` |
| `data/archives/gitai-current-preservation-20261014/__pycache__/preserve_historical_batches.cpython-314.pyc` | 95,816 | `371b4f4289d0191bb68b8f020dd3e7f1b60601cd4a69d2b1874e29be6fd792bc` | `data/archives/gitai-current-preservation-20261014/preserve_historical_batches.py` |
| `data/archives/gitai-current-preservation-20261014/recovery-recipes/__pycache__/apply_source_metadata.cpython-314.pyc` | 38,965 | `79e43dcee3c0cf6b09a1c5a033aecfb796bfdf398dc15e3c04a09459b7e11245` | `data/archives/gitai-current-preservation-20261014/recovery-recipes/apply_source_metadata.py` |
| `data/archives/gitai-current-preservation-20261014/recovery-recipes/__pycache__/capture_source_metadata.cpython-314.pyc` | 49,243 | `fc17e32e5e7175e933903c52a2c0e19abc9eb55bd70b44381e4a5cb8136676b1` | `data/archives/gitai-current-preservation-20261014/recovery-recipes/capture_source_metadata.py` |
| `data/archives/gitai-current-preservation-20261014/recovery-recipes/__pycache__/restore_metadata.cpython-314.pyc` | 4,413 | `40557a99c3b3ed131ec23bbf1877ee67c01daf5e51398887a3f99e32cef042b0` | `data/archives/gitai-current-preservation-20261014/recovery-recipes/restore_metadata.py` |

Disposition: eligible for removal only after all six batches are sealed and the final inventory records their SHA-256 values. Preserve the `.py` sources listed above.

## Draft capture helper, needed until release

`data/archives/gitai-current-preservation-20261014/preserve_historical_batches.py` (64,290 bytes; SHA-256 `58050f871b6faa816169fc2a008dcafb03e1b82e4a06a5485df7febf260f10aa`) and `DRAFT-BATCH-HELPER.md` (9,344 bytes; SHA-256 `6c5729b39002bfe0b17fea4a4c3a5e9455db6f9d3bec06615ddafcc704975328`) are the capture implementation and its operational draft. Both are still needed while the six captures are unfinished. After release, they become cleanup candidates only if the final batch packets contain the exact pinned frozen program, manifests, receipts, and restore instructions, and the root report keeps a concise provenance/recovery pointer. Do not remove the helper before the all-six seal.

The helper’s embedded source and batch plan are provenance, not bytecode. If root wants a durable source record outside the archive package, keep or move it to the canonical investigation report before removing its archive copy.

## Recovery values and manifests to retain

Keep the following paths; they are actual recovery/control values rather than generated caches or unrun capture drafts:

- `data/archives/gitai-current-preservation-20261014/preserve_and_restore.py` — the README's manual restore entry point for the sealed 74262 carrier.
- `data/archives/gitai-current-preservation-20261014/recovery-recipes/apply_source_metadata.py`
- `data/archives/gitai-current-preservation-20261014/recovery-recipes/capture_source_metadata.py`
- `data/archives/gitai-current-preservation-20261014/recovery-recipes/restore_metadata.py`
- `data/archives/gitai-current-preservation-20261014/recovery-recipes/scripts-manifest.json` — exact recipe source hashes required by the README restore gate.
- `data/archives/gitai-current-preservation-20261014/README.md` and the carrier manifest/proof files — manual rehydration contract, source binding, and recovery discoverability.

The 74262 actual restoration receipt proves exact body/path-set/metadata equality, but the later all-six final inventory must still reconcile the current carrier file size/hash to the pinned owner receipt. This review does not authorize archive mutation and does not treat a draft's “not run” statement as proof of packet completeness.
