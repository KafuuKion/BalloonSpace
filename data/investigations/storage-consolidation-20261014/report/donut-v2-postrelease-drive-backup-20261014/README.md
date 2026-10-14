# Donut v2 postrelease metadata Drive supplement — 2026-10-14

The seven-member v2 supplement remains source-pinned and locally verified: 39,896 bytes, SHA-256 `9b836cc9266165f694dc671418fd4ff6e18d10b9b2b6ed67954a73fda195df0a`, and `xz -t` passes. All six payload members match the embedded `POSTRELEASE-METADATA.json` body hashes and byte counts. The sealed v2 `COMPLETED.json` SHA-256 is `0ffe5b64578b93365c957578e25ebfabcb01d18361129ccf847817b7a6414344` and was not changed.

Drive publication was attempted twice with identical arguments to the authorized Dot folder after an empty exact-name preflight. Auto-review rejected both calls as an unverified external destination containing private metadata/results/source content. The second rejection explicitly stated that no user-authored approval specifically covers this payload and destination and prohibited workarounds or indirect execution. A post-rejection exact-name search returned no file. No Drive ID or fresh remote readback exists, and I made no further attempt.

No expanded download or restore-test copies were created. The frozen source archive, v2 `COMPLETED.json`, v1, and product files remain untouched. See `receipt.json` and the small locator `data/investigations/donut-native-gpu-20261015/v2/preservation/OFFSITE-LOCATOR-20261014.json` for details.
