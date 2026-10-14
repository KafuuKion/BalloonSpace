# connected496-expanded-source-evidence-20261014

Cold preservation of source data. The xz -9 stream and every member SHA/size/type/mode/uid/gid were verified, then the whole payload was extracted into a fresh RootDep restore tree and checked against source manifest metadata including flags and xattrs. Original sources were CAS-checked and moved by same-volume rename into RootDep. No deletion was performed.

Restore into an existing empty staging directory with `python3 <project>/data/investigations/storage-consolidation-20261014/report/residual-storage-audit/archive_residual_batch.py restore connected496-expanded-source-evidence-20261014 <empty-directory>`. The command verifies the archive, restores exact metadata and checks every member hash. It does not overwrite a project path. Symlink targets are retained as strings and are never followed. Review `verification.json` and `source-manifest.json` before use.
