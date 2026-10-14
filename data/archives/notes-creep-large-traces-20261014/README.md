# notes-creep-large-traces-20261014

Cold preservation of source data. The xz -9 stream and every member SHA/size/type/mode/uid/gid were verified, then the whole payload was extracted into a fresh RootDep restore tree and checked against source manifest metadata including flags and xattrs. Original sources were CAS-checked and moved by same-volume rename into RootDep. No deletion was performed.

The archive contains 1,380,573,673 logical bytes in 12 regular-file members; compressed size is 107,348,084 bytes. Archive SHA-256: `491924782a962ce811bef8b0ef511d173084d4a7d6c83a2a4836a1a58341ea0f`. There were no symlinks, xattrs or ACL entries in this batch.

Restore into an existing empty staging directory with `python3 <project>/data/investigations/storage-consolidation-20261014/report/residual-storage-audit/archive_residual_batch.py restore notes-creep-large-traces-20261014 <empty-directory>`. The command verifies the archive, reapplies exact metadata and checks every member hash. It never overwrites a project path. Review `verification.json` and `source-manifest.json` before use.
