# BalloonSpace temporary recovery archives (2026-10-05)

This topic README is discoverable through the existing PROJECT_MAP.md entry for data/archives. The archive package and verification material were migrated into this project archive directory on 2026-10-15; source trees and Git worktree registrations were not removed:

~/Documents/Dev/BalloonSpace/data/archives/temporary-recovery-2026-10-05

No original source was removed. All six relocated worktrees remain registered. The exact removal review list is in verification-report.json; only the non-worktree deprecated-preservation folder and the 28 current index roots passed a full unprivileged metadata round trip. Registered native/G2 worktrees are blocked by ownership restoration and require a separately authorized Git worktree action.

| Archive | Bytes | Source logical bytes | Archive/source | SHA-256 | Members | Restore result |
|---|---:|---:|---:|---|---:|---|
| BalloonSpace-deprecated-preserved-2026-10-05.tar.xz | 103,328,380 | 381,573,821 | 0.2708 | 5c869338d1b2ee86858e871e45d18896b9bc6eae85def2039f03e0ea62bcd014 | 3029 | full content + metadata readback passed |
| BalloonSpace-g2-fluid-raw-2026-10-05.tar.xz | 303,204 | 4,504,544 | 0.0673 | fadc900a361f6cb71159e9983220f0581f184fc45105731edbedd99f63bb4dac | 28 | content/path passed; gid=0 not restored |
| BalloonSpace-native-baseline-changes-2026-10-05.tar.xz | 17,053,108 | 94,587,529 | 0.1803 | 5ff528af620f84f44e36b5510a3ad60ddf0de6628e505f3dd6a07c58de5660bc | 466 | content/path passed; gid=0 not restored |
| BalloonSpace-temp-index-snapshots-2026-10-05.tar.xz | 451,360 | 17,985,160 | 0.0251 | 348a76ed7b0ac1a0aca3cb931cbef0edb3f0084d09c99da3bcdb720ee9372689 | 13708 | full content + metadata readback passed |

## Find and verify an archive

Each archive has a SHA-256, restore-context.json and source-manifest.jsonl in metadata/. The same manifest and a short README are embedded in the archive under __BALLOON_ARCHIVE_METADATA_20261005__. XZ CRC, member inventory, separate extraction, file hashes, modes, uid/gid, nanosecond mtime, macOS file flags, xattr values and ACL entries were checked. Six AppleDouble sidecars in the deprecated archive and 6,824 in the index archive carry macOS metadata; extraction restored and verified those xattrs. No source symlinks or external hardlink aliases were present.

To inspect an archive, extract it into a new empty temporary directory; do not extract over a live project or execute files from it:

    restore_root="$(mktemp -d /tmp/BalloonSpace-restore.XXXXXX)"
    /usr/bin/tar -xpf "/absolute/path/to/archive.tar.xz" -C "$restore_root" --mac-metadata --acls -p

For a fresh detached Git checkout, apply only the archived native/G2 worktree payload using its NUL-delimited member list, which omits archive controls:

    /usr/bin/tar -xpf "~/Documents/Dev/BalloonSpace/data/archives/temporary-recovery-2026-10-05/BalloonSpace-native-baseline-changes-2026-10-05.tar.xz" -C "$FRESH_CHECKOUT" --mac-metadata --acls -p --null -T "~/Documents/Dev/BalloonSpace/data/archives/temporary-recovery-2026-10-05/metadata/BalloonSpace-native-baseline-changes-2026-10-05.members0"
    /usr/bin/tar -xpf "~/Documents/Dev/BalloonSpace/data/archives/temporary-recovery-2026-10-05/BalloonSpace-g2-fluid-raw-2026-10-05.tar.xz" -C "$FRESH_CHECKOUT" --mac-metadata --acls -p --null -T "~/Documents/Dev/BalloonSpace/data/archives/temporary-recovery-2026-10-05/metadata/BalloonSpace-g2-fluid-raw-2026-10-05.members0"

The Git overlays were applied to disposable detached checkouts at the recorded commits and the resulting changed/ignored path sets matched exactly. These overlays depend on the existing BalloonSpace repository, common object store and recorded HEAD/ref; they are not standalone Git repositories.

## Restore dependencies and blockers

- The deprecated archive documents the 28 items historically moved out of `__deprecated`; its earlier restore recipe is not authorization to restore them into the live checkout. The current `__deprecated/.DS_Store` and `__deprecated/storage-review-2026-10-05/` are excluded from the dated 2026-10-05 32-root cleanup batch; the staging path is not a general future queue. Keep archive controls outside the project tree.
- The index archive restores the 28 current index files and all 6,796 empty object-prefix directories. It contains zero Git object files. The historical estimated 17.32 GiB object payloads were already absent and are not recoverable from this archive.
- Native-baseline preserves 394 modified/untracked paths. It excludes 420 ignored, rebuildable build/Python cache entries. Its readback matched contents and other checked metadata but all 432 payload entries retained source gid=0 while this account extracted them with gid=20. G2 has the same gid limitation on 23 payload entries. Running tar with --same-owner as this user returned Operation not permitted. A privileged restore command is documented only as a future option; it was not executed or validated, so neither worktree is a lossless deletion candidate.
- Git worktree list confirmed all six target worktrees remain registered with their prior HEADs/branches. Do not use rm -rf on them. No git worktree remove, source deletion, Trash operation, git add, or commit occurred.

Failed attempt files are retained for audit and must not be used as backups: *.failed-*.partial.xz and *.partial.xz. The native failed-attempt xz file is truncated; the deprecated failed-attempt xz file has duplicate control entries. The four final .tar.xz files above passed xz -t.

Full evidence: ~/Documents/Dev/BalloonSpace/data/archives/temporary-recovery-2026-10-05/verification-report.json
Per-archive manifests, restore contexts, readback mismatch evidence and NUL member lists: ~/Documents/Dev/BalloonSpace/data/archives/temporary-recovery-2026-10-05/metadata


## Codex migration (2026-10-15)

The complete archive directory, all four final `.tar.xz` packages, metadata controls, verification report, and progress/preflight evidence now live in this directory. The original Codex folder contains only a migration pointer. The two Git overlay archives retain an explicit gid=0 metadata restoration limitation and do not authorize retiring their registered worktrees.


## Expanded cold-restore copies moved (2026-10-15)

The verified expanded restore copy of `BalloonSpace-deprecated-preserved-2026-10-05` and 28 verified `tmp.*` index snapshot roots were moved from the Codex `2026-10-05/task-4/cold-restore/` tree to the public user-clear area at `~/Documents/Codex/__deprecated/2026-10-05/20261015-confirmed-cold-restore/`. The corresponding six embedded archive-control files were retained here, under `metadata/cold-restore-expanded-controls-2026-10-15/`, outside the public deprecated area. Restore payloads remain recoverable from the four validated `.tar.xz` archives and their manifests above. The 17.32 GiB historical Git object payload gap remains unresolved and is not covered by the index archive. Exact original-to-destination paths and file identity checks are recorded in the Codex maintenance batch.
