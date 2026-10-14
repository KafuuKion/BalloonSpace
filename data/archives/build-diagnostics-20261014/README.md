# build-diagnostics-20261014

Verified xz -9 cold preservation. Original data may be deleted only after this archive, source-manifest.json and verification.json are preserved. Full inventory and per-file hashes verified, then extracted into a fresh directory and checked byte-for-byte with modes and owners.

Restore into a new empty directory with `tar -xJpf build-diagnostics-20261014.tar.xz -C <empty-directory>`. Check all paths/types/modes and SHA-256 against source-manifest.json. Never extract over the live project or execute archived binaries during verification.

Source paths in the manifest describe provenance before consolidation, not current invocation locations. Recovery limitations: file contents, links, mode, uid/gid and inventory checked; ACLs/extended attributes are not promised by this Python archive.
