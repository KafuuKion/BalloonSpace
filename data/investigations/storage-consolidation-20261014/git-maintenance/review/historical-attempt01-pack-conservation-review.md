# Independent read-only review: native Git pack plan

Reviewed `inventory_and_pack.py`, `authorization-and-plan.json`, `inventory-before.json`, the captured ID/metadata lists, reference-state snapshot, loose-file manifest, preflight, and generation receipt. No Git maintenance or repository mutation was performed by this reviewer.

## Findings

1. **Generation did not produce a candidate pack.** `pack-generation.json` records exit code 128 and an empty `packs` array. The captured stderr ends with `fatal: Unable to create temporary file .../.git/objects/pack/tmp_pack_XXXXXX: Operation not permitted`. Thus no pack coverage, object equivalence, isolated recovery, `.keep`, install, or `prune-packed` proof exists. The script also refuses to run again while `pack-generation.json` exists; any retry needs an explicitly reviewed recovery procedure that preserves the failed receipt and proves the source objects remain intact.

2. **Worktree-index gap was initially suspected, then disproved by path resolution.** I resolved all 34 registered entries (main plus 33 linked worktrees) with `git -C <worktree> rev-parse --git-path index`. Every active index resolved to the main repository’s `.git/index` or `.git/worktrees/<admin-name>/index`, and each path exists. The script’s `.git` walk does cover these index files and hashes/object IDs. The retry can improve traceability by explicitly mapping registrations to these resolved paths, but this is not a present conservation blocker.

3. **The loose namespace scan silently skips unexpected top-level entries.** In `inventory_and_pack.py`, entries under `.git/objects` are ignored unless they are two-hex directories; they are not included in `unrecognized_loose_entries`. It should explicitly classify allowed `info` and `pack` entries and fail on any other top-level item. This is a completeness check, separate from the current recognized loose-object count.

The inventory does have useful conservation foundations: 61,813 loose IDs are selected, the prior pack is hashed and retained, pre-pack `git fsck --full` exited 0, alternates are checked, and no source cleanup was recorded. Those facts do not substitute for the missing candidate-pack/recovery proof. Do not install or prune on the current evidence.
