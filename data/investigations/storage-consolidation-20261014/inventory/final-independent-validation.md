# Final independent storage validation

Generated 2026-10-14T07:10:45Z (read-only).

All 59 migration-ledger receipt SHA-256 pins match; each receipt’s label, source, destination, state, file count and logical bytes agree with the ledger. For 23 late move receipts, physical type, mode, uid/gid, inode/device, size, symlink target and regular-file SHA-256 were checked at the final chained destination. 22 passed; one has a post-verification `.DS_Store` content drift described below. 23,794 late-move regular files were hashed.

The exports receipt matches its ledger SHA. Its 444,819 before and after records are exactly equal, covering 359,817 regular files and 58,007,496,878 bytes. Three files under 1 MB were independently hashed and match their records. The 58 GB payload was not rehashed.

The main-cache and all 21 worktree manifests were resolved through later longest-prefix moves and 286,415 current filesystem entries were checked for path, type, mode, owner, inode/device, size and link target; there were no missing entries or metadata mismatches. Current HEAD, branch, dirty-status hash, index hash/size and submodule state still match the post-cache-move captures for all 21/21 moved worktrees.

- Legacy resolver `build_binary`: True — `verified_cold_archive` resolves to the expected archive/current path/retained duplicate.
- Legacy resolver `incremental_recipient`: True — `current_path` resolves to the expected archive/current path/retained duplicate.
- Legacy resolver `claude_source`: True — `current_path` resolves to the expected archive/current path/retained duplicate.
- Legacy resolver `external_duplicate`: True — `retained_duplicate` resolves to the expected archive/current path/retained duplicate.

All 12 checked recovery archive/index entries exist outside `__deprecated`; all 3 canonical duplicate-retention files exist outside that disposable area. Resolver examples cover a known `.build` binary, the incremental recipient, a former `.claude/worktrees` source, and the external export duplicate.

One discrepancy remains. `retire-external-empty-skeleton.json` records the source and destination `.DS_Store` SHA-256 as `64b1bc64052683d7f488b1651db7c7ceb8af5174ec6028cb22685c3ae0f1c0b4`; the physical file now hashes to `bb4971f843e0698583a98a63ff16df856a553e9ebefb49fd3ab9c4e975622b1b` on two reads. Size (10,244 bytes), inode, mode and uid/gid still match. This is Finder metadata in the empty external scaffold; it is the only strict all-member receipt mismatch. The receipt was not edited and no file was moved or deleted. Valuable data, archives, canonical duplicate retention, exports conservation, worktree state and chained cache metadata all pass.

The root project organization commit advanced the main branch after the relocation baseline, as reported by the coordinator; it staged no `Sources/` or `Tests/` files. The 11 dirty source paths present in the earlier root baseline remain present and dirty.
