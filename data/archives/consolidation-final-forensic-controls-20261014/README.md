# consolidation-final-forensic-controls-20261014

## Current standalone recovery recipe — 2026-10-14

The following supersedes the earlier generic extraction-only invocation. A successful tar exit does not establish UID/GID conservation on macOS. Run as original source owner UID 504. Use an absolute NEW child path beneath a parent owned by that user. Preparation creates the empty destination with GID 20 (staff), matching this packet source group; it refuses an existing destination.

From this packet directory:

```bash
shasum -a 256 -c SHA256SUMS
xz -t consolidation-final-forensic-controls-20261014.tar.xz
python3 restore_ownership.py --prepare <empty-directory>
tar -xJpf consolidation-final-forensic-controls-20261014.tar.xz -C <empty-directory>
python3 restore_ownership.py <empty-directory>
```

The ownership companion pins the immutable source manifest, checks the complete declared path/type/literal-link inventory without following symbolic links, then applies and verifies source UID/GID, mode and exact nanosecond mtime. Check all file-body hashes against source-manifest.json afterward. External symbolic-link target availability, ACLs, undocumented source flags and birth times are outside this packet conservation scope. Never execute restored products during verification. The internal archive verification receipt remains bounded to the checks it actually ran.

## Earlier recipe and provenance — superseded for invocation

Verified xz -9 cold preservation. Original data may be deleted only after this archive, source-manifest.json and verification.json are preserved. Full inventory and per-file hashes verified, then extracted into a fresh directory and checked byte-for-byte with modes and owners.

Restore into a new empty directory with `tar -xJpf consolidation-final-forensic-controls-20261014.tar.xz -C <empty-directory>`. Check all paths/types/modes and SHA-256 against source-manifest.json. Never extract over the live project or execute archived binaries during verification.

Source paths in the manifest describe provenance before consolidation, not current invocation locations. Recovery limitations: file contents, links, mode, uid/gid and inventory checked; ACLs/extended attributes are not promised by this Python archive.

## Reviewed value and actual documented restoration

This packet preserves 145 superseded original/first-correction restore-member proofs, two superseded full filesystem censuses and the completed Stage14 exact-delete plan/actions:149 files,273,985,779 source bytes. The current133-packet acceptance and current member proofs remain readable in the report. All original failed-attempt facts and hashes remain provenance. Source ACLs, xattrs and flags were verified zero before retirement. The current documented CLI was then actually run into a separate fresh directory:149/149 body/type/mode/UID/GID/exact nanosecond mtime checks passed; see [actual CLI receipt](../../investigations/storage-consolidation-20261014/root/final-forensic-documented-cli-proof.json). Original and both successful restore images were retired only after these proofs. Historical report paths resolve through the central migration/archive ledger.
