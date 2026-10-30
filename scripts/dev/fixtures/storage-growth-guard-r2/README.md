# Persistent synthetic fixture for storage_preflight.py

This small fixture contains only synthetic bytes. It is intentionally retained; no auto-cleanup or TemporaryDirectory is used.

- `candidate/arm64-apple-macosx/debug/module-cache.bin` is a tiny physical target tree.
- `candidate/debug` is a one-hop relative SwiftPM-style alias to that tree.
- `escape-candidate/escape` points outside its candidate to `escape-target.bin` and must be refused.
- `budget-ledger.json` is a local synthetic ledger for a negative proposed-budget refusal check.

Run the helper with `PYTHONDONTWRITEBYTECODE=1 python3 -B scripts/dev/storage_preflight.py --project-root "$(pwd -P)" --candidate scripts/dev/fixtures/storage-growth-guard-r2/candidate`. The CLI itself writes only JSON to stdout.
