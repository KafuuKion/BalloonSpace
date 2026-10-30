# October03 performance evidence preservation

The unchanged historical delivery now lives here. Its 1,442 selected evidence files (1,277,059,739 logical bytes, 1,467 filesystem entries) were fully restored independently and matched every content hash, mode, owner/group, mtime, exact creation time, flags, ACL, extended-attribute set and internal inode group. The 11 covered original experiment directories were then staged at `~/Documents/Codex/__deprecated/2026-10-03/20261015-performance-evidence-delivery-covered/`. No deletion occurred. Same-volume migration and staging freed zero blocks.

## Recovery

Keep both carriers, `identity.json`, and `restore.py` together:

| Carrier | Bytes | SHA-256 |
|---|---:|---|
| `BalloonSpace-native-notes-performance-q9-combined-20261003.tar.xz` | 72,680,264 | `e860a2fef8e3d019493c4de0569b69a97e506323ff13c555465d57958f265d4e` |
| `source-metadata.json.xz` | 49,756 | See `identity.json` |

The delivery carrier was reused byte-for-byte from its historical SHA-verified receipt; no redundant full archive was made. The metadata supplement uses xz preset 9. It restores original experiment metadata that the delivery's packaging copies did not retain.

From the BalloonSpace root, as source owner UID 504/GID 20, choose a **new** absolute destination beneath an existing owned parent:

```bash
python3 data/archives/codex-oct03-performance-evidence-20261015/restore.py /absolute/new/oct03-performance-restore
```

Recovered experiments are under `restored/`; `verification.json` must report `status: pass`, 1,442 files, 1,467 entries, zero mismatches, and matching internal hardlink topology. The command hashes the carriers, resolves the delivery's own content-deduplication links, materializes the original distinct inode groups independently, applies captured metadata, and verifies every output. No archived code, scientific experiment or binary is executed. A temporary `content/` directory is generated from 268 unique carrier payloads; it can be regenerated from the carriers.

The verified roots are `baseline-overlapping-source-refusal`, `baseline`, `owned-upload`, `full-audit-control`, `sealed-control`, `full-audit-fingerprints`, `sealed-fingerprints`, `paired-control`, `admission`, `q9-parity-cached`, and `q9-parity-uncached`. Candidate checkouts, `.build`, caches, data/ executables and all other roots remain untouched.

## Scope and limits

Source commit is `72792c91c43b640813aed1b6d17241c148947f9c`, tree `6cf02762d8a6fa66d2c199c234ad1afb22a20f2d`. Historical `pixelGatePassed: false`, default-off admission reuse and the original native testing boundaries remain unchanged. Storage conservation is not product or performance acceptance. The carrier also preserves its original source and nested previous delivery; no new claim is made that every nested historical archive has independently complete ancestry or restoration.

Four selected files had additional hardlinks outside the selected roots. Staging kept their original inode relationships intact. Recovery deliberately produces independent files; it reproduces the complete selected contents, metadata and internal topology, without recreating unowned external link relationships or the original inode numbers/link counts. The original metadata records those identities. Their external aliases were not modified or required for recovery. Allocated or logical sums therefore do not predict physical blocks freed by eventual deletion.

The full restoration test used the original carrier before its same-inode migration here; its SHA was rechecked at the canonical destination. Original archive/source receipts, full verification, exact source-to-destination manifests and no-handle/stability checks are retained in the [October03 report](../../investigations/storage-consolidation-20261014/report/codex-oct03-20261015/README.md). This package is locally conserved; no offsite publication was attempted.
