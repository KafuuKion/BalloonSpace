# cold-02 restore and recompute guide

Archive: `~/Documents/Dev/BalloonSpace-data/archives/cold-storage-2026-10-05-02/NotesCreep-build4-module-caches-2026-10-05.tar.xz` (SHA-256 `532ab37b5bbed7acae5ab778cc3ec2c87e99c302cbdf7dfe98612a9d992265a9`). The archive contains only the four compiler module-cache roots, under the relative paths listed in `current-storage-index.json`.

To restore a verified copy, choose a new empty directory outside the project and run:

```sh
mkdir -p /path/to/new-empty-restore
/usr/bin/tar -xpf '~/Documents/Dev/BalloonSpace-data/archives/cold-storage-2026-10-05-02/NotesCreep-build4-module-caches-2026-10-05.tar.xz' -C /path/to/new-empty-restore --mac-metadata --acls --xattrs --fflags
```

Then compare the restored paths and SHA-256 values against `current-storage-index.json` and the per-root source manifests before using them. The archive's path layout is `current-build4-{preflight,executable}/{core,world}-module-cache`.

For recomputation, the retained source snapshots and original compiler commands remain in `runs/current-build4-executable/build.json`, `execution-provenance.json`, and `RESULTS.md`; the preflight compiler command remains in `runs/current-build4-preflight/build.json`. Those records identify source revision `87305378c22ed039380a589662613958d7df5b3a` and the original `-module-cache-path` outputs. No build was run here. The historical total compile interval was 65.243 seconds. Use those unchanged records and review their commands before choosing to rebuild; generated build outputs remain outside this cold-02 unit.

The archive is preserved outside the user-clearable queue. Final removal of any copies is the user's action only.
