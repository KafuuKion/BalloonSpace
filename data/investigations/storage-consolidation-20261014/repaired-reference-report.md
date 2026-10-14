# Current reference repairs

- scripts/build_app.sh and scripts/dev/test_fast.sh use explicit absolute main/dev cache roots; temporary variants require ledger registration.
- scripts/dev/profile_world2_startup.py and sample_world2_startup.py use the canonical main XCTest path.
- scripts/dev/export_source_handoff.py defaults to data/exports and excludes cold/cache/worktree/binary and oversized evidence payloads.
- README, AGENTS, CLAUDE adapter, PROJECT_LAYOUT, status/map, development guide and current requirements point to canonical docs/data. Frozen pre-edit status/map and original cloud/input files remain SHA-bound provenance.
- data/notes-current-asset-neck-ssf-plan-2026-10-01/scripts/generate_current_notes.py uses data/worktrees/v2-neck-chain-2026-09-26. Original raw generation manifests retain the old path and resolve via the ledger.
- Three relocated cold archive/control sets have a current RESTORE-HERE.md; old control paths identify prior state and are not edited.
- resolve_legacy_path.py handles ordinary moves, Git maps, chained main-cache extra moves, exact retained duplicate copies and verified cold archive members. It never depends on a disposable original for valuable-data recovery and never mutates files.

Validation: current-link checker scans explicit current entrances; historical/frozen snapshots are intentionally outside that scope. Their preserved paths remain discoverable through mappings. No forwarding symlink was created. An unrecognized missing historical path remains an explicit gap, not a fabricated recovery claim.

The remaining `.claude/settings.local.json` permissions arrays were checked for known moved-path prefixes; no matches were found and no configuration was changed. Other configuration fields were not used or included in delivery. The scoped receipt is `root/tool-config-reference-check.json`.
