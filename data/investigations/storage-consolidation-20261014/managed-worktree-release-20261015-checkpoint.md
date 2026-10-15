# Managed worktree release checkpoint, 2026-10-15

This checkpoint records the state after applying the project cleanup specification to the already user-approved managed-worktree set. It does not expand the authorized paths or claim an archive has completed when the manager has only queued it.

## Confirmed scope and recovery source

The user approved the exact seven worktree targets previously listed for this cleanup. Existing recovery evidence remains the 33-worktree conservation and actual-restore proof at `data/archives/worktree-conservation-20261014/README.md`; do not repeat the full audit or restore suite. The manager attachment list in this task contains exact identities for the P3C2 and World2 G targets below. The requested N3 path does not match its attached identity and is therefore retained.

## P3C2 managed worktree

- Exact attached identity: `~/.codex/worktrees/v2-p3c2-integration-2026-09-27/BalloonSpace`.
- Before archive: detached HEAD `25db25b5aa84ff89ea9931608ac91752b7b4f396`; clean tracked, untracked, and ignored state; no initialized submodules; no active reservation marker or open file handle found. The existing lifecycle record reports no unique commits and verified recovery.
- Manager action: `archive_worktree` was called for the exact identity at 2026-10-15 01:31 UTC. It returned `{"type":"queued"}`. The manager attachment ID changed from `01a0e02a-1269-7773-9dbe-760c0733b6a6` to `01a13d2d-1e20-7782-b86a-19bb3ef1d5e2`, but the local checkout remained registered at the same HEAD after the request. No archive-status endpoint is available in the enabled tools. Treat completion as unconfirmed; do not repeat the request. Verify the manager result before starting another archive.

## World2 G app experiment

- Exact attached identity: `~/.codex/worktrees/world2-g-app-experiment/BalloonSpace`.
- Last verified HEAD: `c41d21e8eb261c7f7a58cc76f17c1a0446021718`, branch `codex/world2-global-softness-2026-09-27`; no tracked or nonignored untracked changes, no initialized submodules, no active reservation marker or open file handle found. Five ignored files are `.DS_Store` Finder metadata and were not judged necessary source or evidence.
- Archive has not been requested. Keep this item pending until the P3C2 manager operation is confirmed, then recheck the exact target and use `archive_worktree` if still eligible.

## N3 path mismatch

Requested target: `~/Documents/Dev/BalloonSpace/data/worktrees/v2-n3-product-bridge-2026-09-26`.

The attached identity is `~/.codex/worktrees/v2-n3-product-bridge-2026-09-26/BalloonSpace`, which is a different path. No substitution or archive request was made. Retain both until the requested identity is explicitly attached or the user clarifies the target.

## Next action

Check whether the queued P3C2 archive completed using the manager-visible state and local worktree registration. If completed, update the existing recovery/migration index and write the final receipt before processing World2 G. If the queue remains unresolved, stop the archive sequence and report the precise blocker. Preserve all unrelated dirty files in the main checkout, especially the active Donut investigation. No source changes, builds, or tests were made for this cleanup.

## Read-only project check

`python3 scripts/dev/storage_check.py` completed with exit code 0 and `ok=true` at 2026-10-15 01:32 UTC. It reported 268 recovery recipes checked with no errors, no broken current links, no orphan worktree directories, and 104.88 GiB available against the 10 GiB floor. Its sole warning is the expected `pending_worktree_disposition` gate for the seven approved managed targets; this does not mean the requested archive completed.
