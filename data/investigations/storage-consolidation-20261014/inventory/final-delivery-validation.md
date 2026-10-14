# Final delivery validation — 2026-10-14

Independent read-only validation of the two new delivery-validation retirement receipts and the mode-preserving restore fix. Details and hashes are recorded in [final-delivery-validation.json](final-delivery-validation.json). No Git index, ref, or object writes were performed.

Both receipt SHA pins match the 61-entry migration ledger. I checked all 194 current destination entries, including file type, size, SHA-256, mode, uid, and gid; the 69,789,033 bytes of files hashed with zero mismatches. Both destinations are inside `__deprecated/storage-consolidation-20261014/delivery-validation/`. Valuable source data remains outside that disposable boundary.

The original Word source remains 33,772 bytes, mode `0400`, SHA-256 `cce2addf0672a01e267ce074a47c190ffb7e9afa92f30b597b894706b82d74e1`. The updated delivery verifier requires a new destination, rejects unsafe or duplicate member paths, checks archive member content/modes, restores and verifies payload bytes, then applies the exact safe ordinary mode only to the newly extracted copy with `follow_symlinks=False`. It does not chmod or otherwise mutate the original source.

The resolver’s immediate duplicate-export proof is present at `root/duplicate-export-verification.json` (1,101 bytes; SHA-256 `2afe28ad862d931c6c44c51e61227ff0d1dc5060b1daf3ecd3e66864a843bad5`) and contains three duplicate-to-retained identity records.
