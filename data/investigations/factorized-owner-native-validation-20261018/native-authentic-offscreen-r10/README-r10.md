# Factorized-owner authentic offscreen campaign R10

**Status: STOPPED at the first non-PASS stage.** The pinned orientation and Core stages passed. The MeshKit compile failed, so World2, App, and runtime were not launched. No retry or source repair was performed.

## Reviewed source and host

- Source carrier: Drive file `14EU0G7wC1YE9AdHJb-Rn9P4ULLeHTL_S`, 4,203,176 bytes, SHA-256 `c426753cd4ebdb97d3bc7edb7c6b75806a43ab7e95519a9ee81cec6dcd3d22ab`.
- Active source manifest: SHA-256 `20205cd18ec1e2147e3a2a7210ba6d83b698a876f79dfe019f5b440b346124f8`; recipe `b0d7785fc37d02bdccd5aac6fa694f556ee8ed7f628df9037595ccd5ac61ca88`; command manifest `7c2d91e3866a5e2d44c1b34fafcd1f8af9721195cc7cb6a2af897a83b85b64b4`; exact recipe review `95b4a95e431452cfa3b1ddc082f30a26213d43c2bad03b7b01e285f02bb7bc4f`.
- Transfer closure: 383 extracted files (382 transfer-pinned payloads plus the transfer manifest); all transfer, bundle, source, host, supervisor-support, runtime-input, and advancement pins passed. See `SOURCE-VERIFICATION.json`.
- Host: Apple M5, 10 GPU cores, Metal 4; macOS 26.5.2 (25F84); arm64; Apple Swift 6.3.3, clang 21.0.0, Python 3.14.6. Fresh kernel pressure was normal twice, no compiler process was active, and free space was about 47.7 GiB. No app was launched.

## Stage results

| Stage | Supervisor result | Evidence |
|---|---|---|
| Orientation | PASS, exit 0, 0.189 s | `STAGE-GATE-orientation.json`; output `OrientationEnvironment.o`, 552 bytes, SHA-256 `89fbbc9d4e1d0c075226faa23cc9dc03c1796b76926d3ba1b4690c704e796883` |
| Core | PASS, exit 0, 136.975 s | `STAGE-GATE-core.json`; four outputs below; compiler stderr has 24 warning lines and no errors |
| MeshKit | CHILD_FAILED, exit 1, 2.055 s | `STAGE-GATE-meshkit.json`; original compiler stderr is 3,941 bytes, SHA-256 `e250a7e266802b52ea289caaf909b5924cc4dec1431df5f549bcd421bda3bd45` |

The MeshKit diagnostics are in the preserved compiler stderr:

- `KeyframeGenerator.swift:48:19`: `GasNetwork(balloon:law:)` can throw but the call is not marked with `try`.
- `KeyframeGenerator.swift:111:57` and `:161:26`: `SoftBalloon.regions` is inaccessible because it is `private`.

The supervisor reaped the MeshKit leader and reported empty task-path findings. No GPU completion was pending. The first non-PASS ended the campaign. The exact supervisor argv, wrapper stdout/stderr and process exit records are under `RUNNER-EVIDENCE/`; all stage logs and partial products remain under `WORK/`.

Core output hashes:

- `BalloonCore.o`: 12,854,296 bytes, SHA-256 `04045fdc09609dc29bd1ce7f5b9becef2d51ea84266a07cc8b752b0c88e9a84a`
- `BalloonCore.swiftdoc`: 592,672 bytes, SHA-256 `2fbf0113c950d9db3bad48ca65c315fbddf9bfb85c337a5338dee863823dd196`
- `BalloonCore.swiftmodule`: 5,549,576 bytes, SHA-256 `b6a671210bd1e828eccade3d81720110eb0bc302aa2aaddbc6d32b45e66382d7`
- `BalloonCore.swiftsourceinfo`: 1,246,976 bytes, SHA-256 `f57be1f26aee6184e19cb84c0c8d8a1f940025d286d805c22ec2577bee7d17a2`

No linked diagnostic executable was produced. The authentic numerical checks and GPU microtiming did not run; this result establishes neither GPU correctness nor performance, App rendering, or release acceptance.

## Recovery

`WORK/` and the immutable source carrier are preserved. The source-verification and host-observation receipts, preflight-checker corrections, stage gates, raw logs, and exact stage receipts are retained alongside them. Do not resume this recipe: the reviewed release requires a new parent release before another attempt after a failed stage.

## Storage and retained task caches

The overall parent reservation remains active. Per the project lifecycle guard, the stopped task caches and useful build values remain in place until the owner closes that reservation. The only nonempty task module caches are `WORK/products/module-cache-core` (55 files; 31,365,307 logical / 31,494,144 allocated bytes) and `WORK/products/module-cache-meshkit` (55 files; 31,366,387 logical / 31,494,144 allocated bytes). The task-local `WORK/products/clang-module-cache` and `WORK/products/module-cache-orientation` are empty. These module-cache paths are technically clearable after parent release, but are retained now. No paths were moved: 0 logical bytes moved, 0 allocated bytes moved, 0 archive bytes moved, and 0 B physically freed. Raw build products, inputs and results remain outside Git.

The xz-9 carrier preserves the useful cold task result. The final project scan is `STORAGE-CHECK-FINAL-r10.json` (exit 0 / `ok=true`). It completed the 40,129-entry SwiftPM cache scan, checked 456 current Markdown links with zero broken links, reported zero unindexed roots or packages, and found no root build paths or orphan root outputs. The only warnings were the shared SwiftPM cache above its 4 GiB review ceiling and pre-existing pending data-lifecycle/worktree dispositions; no cleanup was implied. The exact available bytes and full findings are in the scan JSON. Lifecycle registration is in `data/indexes/data-lifecycle.json`, with a short topic index entry in `data/README.md`.

The parent later reported a full 18,431,096-byte download of Drive carrier `1HfvtTLTqXd75fzbL5zf2LUSHuQ-VYxjF`; manifest verification is still in progress. See `PARENT-READBACK-UPDATE-r10.md`. No raw hash-match claim is made before that verification completes.

## 2026-10-29 local chunk mapping

The five local upload chunks and first readback copy were retired after verifying them against exact offsets of retained `result-carrier-r10.tar.xz` and independently restoring all six. Before historical commands need those paths, run `python3 data/investigations/storage-consolidation-20261014/git-maintenance/restore-factorized-chunks-20261029.py` from the project root; it verifies the carrier and chunk hashes and refuses overwrite. The full remote carrier was not reverified by this local action; the original readback limits and historical result remain unchanged.
