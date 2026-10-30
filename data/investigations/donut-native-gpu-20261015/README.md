# Donut native GPU validation and recovery

Current overall-workflow overlay (2026-10-14): the parent keeps the entire Donut topic ACTIVE until explicit overall closure. Individual phase completion does not retire this topic. Continuation inputs, current fixtures and preserved GPU executable/dSYM values are available again at their original paths; Core/CPU/SDK cache containers require the pinned rebuild commands. See the [exact restored-path report](../storage-consolidation-20261014/report/donut-active-continuation-restore-20261014/README.md). The cold snapshot and frozen phase receipts below remain valid historical preservation; do not overwrite current source when restoring.

**Gate A open; Gate B not run.** [Measured results and precise limits](RESULTS.md) distinguish native compilation, immutable GPU fixture parity, unresolved boundary/raster/field contracts and actual-App acceptance. This is the canonical reserved topic; product sources/defaults were not changed.

- [Original reservation](RESERVED.json),[initial storage/lease check](receipts/preflight.json),[completion](COMPLETED.json).
- Original handoff is a verified cold member at `inputs/extracted/donut-full1920-next-gates-r1/handoff-payload/NATIVE-HANDOFF.md`; see restoration below. [Archive identity](receipts/input-archive.json),[294 payload verification](receipts/payload-verification.json).
- [Current implementation contract](source/transport_contract.md),[independent bounds](review/arithmetic-review.md),[independent coverage review](review/coverage-review.md),[actual-App recipe](review/actual-app-gate.md),[next-consumer contract proposal](review/next-consumer-contract.md).
- [Numeric ownership/field summary](prepared/validation-summary.json),[omitted impulse summary](prepared/impulse-validation-summary.json),[coverage witnesses](prepared/ideal-coverage.json),[rounded boundary refusals](receipts/boundary-refusals.json).
- `source/` retains all new harnesses and preparation/oracle scripts. Cold members at `results/native/frame-NNNN/` contain immutable five-attachment raw views and GPU receipts; `results/impulses/` contains synthetic controls. `prepared/current-v1-final/` is the cold actual immutable table set; v1/v1b remain precursor recovery only. The linked numeric and witness summaries remain readable.
- [Standalone build/cache disposition](BUILD-CACHE.json),[storage checker](receipts/storage-check.json),[Drive recovery receipt](preservation/DRIVE-RECEIPT.json). There is no SwiftPM cache ledger entry because the task uses isolated direct swiftc under the explicit subtree exception.

## Readable commands

Run from `~/Documents/Dev/BalloonSpace`. All harnesses stay off unless explicitly selected. Existing output directories are refused; recorded results are never overwritten. Repeating GPU capture requires a fresh task-local output and a renewed resource/output forecast; these commands describe evidence rather than request another run.

Restore into a new task-local destination first and run the restored scripts from that topic. Large tables, raw results, extracted input and standalone cache were conserved and retired after the owner released its lease. The original commands/receipts remain frozen provenance.

```bash
python3 data/investigations/donut-native-gpu-20261015/source/build_native.py
```

This reproduces the CryptoKit smoke and unchanged exact-definition Core/eight-file CPU module compile with local absolute file lists. [Toolchain and target](receipts/toolchain.json) bind arm64 macOS14 and SDK26.5. The actual commands and logs are in `receipts/compile-{core,appCPU}.json` and matching logs.

The fixture preparer requires `--version current-chart-fixture-metal/1` and a new task-local destination (see its `--help`). The recorded execution used `prepared/current-v1-final/`. Each GPU command is recorded in `receipts/native-gpu-frame-NNNN.json`, including executable/shader hashes,120s cap and exact manifest pin. `source/run_gpu.py` describes the8×3 matrix and stops on first refusal. It requires offscreen Metal hardware access; sandbox device-unavailable failure is preserved separately. `source/run_impulses.py` describes the169 separate omitted-contributor queries. Both executables return64 with no explicit opt-in.

```bash
python3 data/investigations/donut-native-gpu-20261015/source/validate_current.py --help
python3 data/investigations/donut-native-gpu-20261015/source/validate_impulses.py --help
python3 data/investigations/donut-native-gpu-20261015/source/coverage_current.py
python3 scripts/dev/storage_check.py
```

The final field measurements do not define a numerical tolerance. The exact ideal-center comparator reports14missing/12extra samples and does not silently excuse them. No later full native1920 capture should occur until the next-contract and actual-App gates are ready; then capture all required imagery in one run.

## Restoring a preserved task

The main evidence archive contains original compressed Drive input,all new source/reviews/receipts/prepared tables and raw results. Reproducible `build/` cache/objects are excluded. `preservation/DRIVE-RECEIPT.json` records actual archive ID,size,SHA,member count and fresh-download verification. Original frozen file names,source identities and payload hashes remain intact.

The main carrier is `preservation/BalloonSpace-Donut-native-current-fixture-metal-v1-20261014.tar.xz`; the compact postrelease supplement is `preservation/donut-postrelease-metadata-20261014.tar.xz`. [Archive seals](preservation/POSTRELEASE-ARCHIVES.json) bind their sizes and SHA256. The original small closeout archive and Drive receipts remain separate.

```bash
python3 data/investigations/donut-native-gpu-20261015/source/restore_postrelease.py \
  data/investigations/donut-native-gpu-20261015/preservation/restored-new
```

The destination must not exist. This verifies all851 main members/850 payloads, actually extracts the original295-member/294-pin input, applies the17-member supplement and restores/verifies all1,280 current snapshot paths/1,160 files including mode,uid,gid,nanosecond mtime,flags and all known macOS attributes. It preserves the exact GPU executable/debug traces whose compiler invocation was not recorded. SDK module cache and recorded direct-swiftc objects/modules are reproducible and excluded. Restoration of cached products is optional for diagnostic reuse; new physical evidence still requires the open acceptance gates. No Git reset/checkout or user-store restore is involved.

The original [COMPLETED.json](COMPLETED.json) is frozen task closeout, releasing the owner lease with Gate A open and Gate B not run. Subsequent storage conservation moved only verified raw payloads, reproducible cache and duplicate carriers into the exact root batch `__deprecated/donut-postrelease-storage-20261014`; the worker performed no deletion. [Postrelease report](../storage-consolidation-20261014/report/donut-postrelease-storage/README.md) records actual full restoration, per-file before/after identities and disposition. The existing main/closeout Drive readbacks remain verified; the metadata supplement's offsite status is recorded separately and is not inferred from them.

## 2026-10-29 fixture restore mapping

The duplicate `prepared/current-v1-final` tree was retired after independently restoring and SHA-verifying all 194 files from the retained `preservation/BalloonSpace-Donut-native-current-fixture-metal-v1-20261014.tar.xz`. Before using historical commands that reference that tree, run `python3 data/investigations/storage-consolidation-20261014/git-maintenance/restore-donut-gpu-fixture-20261029.py` from the project root. It verifies the carrier and each member, restores recorded metadata and refuses overwrite. This does not change the bounded historical eight-frame result or current product acceptance.
