# connected496-cold-cache-xz9-20261014

The original gzip carrier was fully verified before this conversion. `COLD-CACHES-20261011-0201.tar.xz` is an xz -9 recompression of the exact decompressed TAR byte stream: member inventory, each regular-file SHA, member type, mode, UID/GID, and symlink targets were checked, and a fresh full restore passed. The original gzip carrier is preserved byte-for-byte under RootDep with its SHA and container metadata in `source-manifest.json`; no bit-exact gzip regeneration claim is made.

See `verification.json` for the archive SHA, actual restore and source CAS. The archive is not a build cache lease. Restore its payload to an empty staging location for recovery; inspect `source-manifest.json` first.
