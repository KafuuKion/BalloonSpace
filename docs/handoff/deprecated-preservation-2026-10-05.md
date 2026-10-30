# Deprecated preservation migration record — 2026-10-05

## Historical move

At 2026-10-05T15:21:09+08:00, 28 direct items (1,818 regular files; 381,091,653 logical bytes) were moved from `~/Documents/Dev/BalloonSpace/__deprecated` to `~/Documents/Codex/2026-10-05/task/BalloonSpace-deprecated-preserved-2026-10-05` on the same filesystem. The destination path is retained here as a historical fact; it is not the current archive discovery or restore entry. At the time, `file-manifest.jsonl` recorded per-file size, mtime and pre-move SHA-256, and `verification.json` recorded the post-move comparison. No deletion or compression occurred during that migration.

## Current archive and recovery entry

For the current verified preservation archive and its recovery instructions, follow [`PROJECT_LAYOUT.md`](../../PROJECT_LAYOUT.md) to [`data/archives/temporary-recovery-2026-10-05/README.md`](../../data/archives/temporary-recovery-2026-10-05/README.md). That index points to the project-local archive directory and its manifests, restore context and verification report. The archives and controls were moved from Codex on 2026-10-15; the current path mapping is recorded in the [Codex cleanup batch](../../../../Codex/_maintenance/codex-storage-cleanup-2026-10-15/README.md).

For a read-only cold check, extract the archive into a newly created empty temporary directory; never extract over the live project or execute archived files:

```bash
restore_root="$(mktemp -d /tmp/BalloonSpace-restore.XXXXXX)"
/usr/bin/tar -xpf "~/Documents/Dev/BalloonSpace/data/archives/temporary-recovery-2026-10-05/BalloonSpace-deprecated-preserved-2026-10-05.tar.xz" -C "$restore_root" --mac-metadata --acls -p
```

Verify the archive's listed entries against its `~/Documents/Dev/BalloonSpace/data/archives/temporary-recovery-2026-10-05/metadata/BalloonSpace-deprecated-preserved-2026-10-05.source-manifest.jsonl` and restore context using a read-only cold check in an empty temporary directory. The archive includes preservation controls as well as the original selected items; keep archive-control files under `data/archives/`, outside live source trees and `__deprecated`. Do not use this historical archive to recreate the already-migrated files in the live checkout or in a new cleanup batch.

The archived `.DS_Store` was one of those 28 historical items. It differs from the current `~/Documents/Dev/BalloonSpace/__deprecated/.DS_Store`; do not overwrite or include the current file in the dated cleanup batch. `~/Documents/Dev/BalloonSpace/__deprecated/storage-review-2026-10-05/` was explicitly excluded from the archive selection and is also excluded from this batch.

## Current cleanup batch boundary

This is a record of the specific 32-root ordinary-data cleanup batch dated 2026-10-05. Only the individually designated items for this batch may be moved to `~/Documents/Dev/BalloonSpace/__deprecated/storage-cleanup-2026-10-05/`; the user performs any final deletion. The date-named directory is not a permanent intake location, and no new items should be appended after the user has been told they may clear it. Any future cleanup batch needs its own exact path list and separate review. This does not authorize treating all of `__deprecated/` as clearable.

Keep archive packages, manifests, indexes and control files outside `__deprecated`; preserve the existing temporary-recovery archive set and GitAI `attempt-02` package at their documented external locations. Do not move or rewrite those recovery packages as part of this or a future cleanup batch.

## Other archive limits

The Native and G2 payload archives retain source `gid=0`, which an ordinary-user restore did not reproduce; their readback reported 432 and 23 gid mismatches. Both corresponding Git worktrees remain registered and must be retained. Do not treat those packages as lossless deletion backups or remove the worktrees. The temporary-index archive covers only the 28 current index roots, 6,796 empty object-prefix directories and zero Git object files. The historical estimated 17.32 GiB object payloads were already absent and are not recoverable from that archive.
