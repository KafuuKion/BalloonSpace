# Current recovery entry — cold-storage-2026-10-05-01

2026-10-14: this archive/control set moved byte-for-byte from the former sibling `BalloonSpace-data/archives/` into project `data/archives/`. The original control receipts are frozen provenance; their former absolute paths resolve to this directory. The migration ledger verifies all archive/control hashes.

Archive: `BalloonSpace-notes-missing-files-package-2026-10-05.tar.xz`. Verify its recorded SHA-256 in the preserved control receipts and run `xz -t BalloonSpace-notes-missing-files-package-2026-10-05.tar.xz` before restoration.

Restore into a newly created empty directory. Use macOS `/usr/bin/tar -xpf <archive> -C <empty-directory> --mac-metadata --acls --xattrs --fflags` where the original guide requires metadata restoration. Validate full member inventory and hashes against the preserved source manifests. Do not execute archived binaries or overwrite a live checkout.

The original `control/` contains source manifests, archive creation/restore receipts and limitations. Read its restore guide before restoring: ownership repairs recorded by prior tasks may apply only to the restored copy. Old `current-storage-index.json` paths identify the 2026-10-05 state; use the 2026-10-14 consolidation ledger for relocated archive paths. No earlier Git worktree metadata limitation is waived.
