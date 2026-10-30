# Mac SDK/Clang cache recovery, 2026-10-28

The bounded release plan, retained source/products, live progress, exact per-cache
restoration method and any remaining work are recorded in
[the existing storage-consolidation topic](../../investigations/storage-consolidation-20261014/root/mac-module-cache-release-20261028/README.md).

Each `*.MANIFEST.json` records the original relative path and member SHA/size/mode.
Each completed `*.RECEIPT.json` records carrier SHA/bytes and independent full restore
verification. Only `rawDerivativeRetired=true` receipts establish completed release.
An archive without that receipt may still be in progress: do not use it as recovery
evidence. `RESULT.json` in the topic is emitted when the original bounded supervisor
finishes; the four-cache additional supervisor has `RESULT-ADDITION.json`.

Never overwrite a newly recreated live cache during restoration. Current source,
objects, emitted product modules, Apps and runners were not selected for retirement.
