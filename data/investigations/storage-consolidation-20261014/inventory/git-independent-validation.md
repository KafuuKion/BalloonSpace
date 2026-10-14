# Independent Git conservation validation

Generated 2026-10-14T06:50:52Z.

The move journal is complete and covers 21 worktrees, 250,767 filesystem entries, 21,847,222,086 logical bytes, and 6 symlinks. For each worktree, both full file-manifest SHA-256 pins match the journal. Before/after manifest comparisons found identical path sets, file types and content hashes, modes, ownership, inodes, ACLs and xattrs; the only differences were the receipt-pinned allowances: the moved tree root `ctime_ns`, `.git` pointer `mtime_ns`/`ctime_ns`, and administrative `gitdir` pointer `mtime_ns`/`ctime_ns`/size/SHA-256 changes.

Fresh `/usr/bin/git worktree list --porcelain` matched the after-registration capture exactly (34 registered worktrees, including all 21 relocated paths); the 21 old locations are absent from the registry, while the other 13 registered worktrees remain. Branch/tag refs match both captured snapshots and the fresh ref listing. Fresh HEAD, branch, dirty-status hash, index hash/size and submodule status matched both before and after captures for 21/21 relocated worktrees.

- Sample `data/worktrees/.build-agent-v2-curvature-probe/Package.swift` (.build-agent-v2-curvature-probe): SHA-256, size, mode, uid and gid match the after manifest: True.
- Sample `data/worktrees/agent-a5fa54fe74a13a76b/Package.swift` (agent-a5fa54fe74a13a76b): SHA-256, size, mode, uid and gid match the after manifest: True.
- Sample `data/worktrees/external-neck-docs-2026-09-27/Package.swift` (external-neck-docs-2026-09-27): SHA-256, size, mode, uid and gid match the after manifest: True.

Storage boundary check: `.claude/worktrees` is absent; its root `.claude` parent remains. There are 21 directories under `data/worktrees`. No root `.build*` paths or forwarding symlinks remain. The sibling `BalloonSpace-data` directory is absent. Its `retire-external-empty-skeleton.json` receipt is `verified` and records a same-volume move of the empty 2-file, 16,392-byte skeleton into `__deprecated/storage-consolidation-20261014/empty-external-root`.

The root baseline lists 11 dirty source paths across `Sources/`, `Tests/`, and `scripts/`; all 11 still exist and remain dirty. This check confirms paths were not lost; it cannot establish content equality where the baseline did not record per-file hashes. Known project documentation/script owners were outside the 21-worktree move set.

Scope: the 21 GB payload was not rehashed a third time. The journal’s two prior full before/after hashes were checked against their SHA-pinned manifests; I compared the full captured metadata/content manifests and freshly checked Git registrations, refs, worktree state and three small physical-file samples. No GitAI, prune, or UI activity occurred.
