# ordinary-material-activation-caches-20261014

## Current standalone recovery recipe — 2026-10-14

This supersedes the earlier generic extraction-only recipe below. A successful tar exit does not establish owner/group conservation on macOS. These commands preserve the immutable archive and source manifest, extract into a new image, restore every stored opaque attribute, and apply/check source UID/GID, mode and exact nanosecond mtime.

Run as original source owner UID 504. Pass an absolute NEW child path for `<empty-directory>` beneath a parent owned by that user. The preparation command creates the empty destination with GID 20 (staff), so macOS tar’s unprivileged group inheritance matches the source. It refuses any existing destination.

From this packet directory:

```bash
shasum -a 256 -c SHA256SUMS
xz -t ordinary-material-activation-caches-20261014.tar.xz
python3 restore_ownership.py --prepare <empty-directory>
tar -xJpf ordinary-material-activation-caches-20261014.tar.xz -C <empty-directory>
python3 restore_xattrs.py <empty-directory>
python3 restore_ownership.py <empty-directory>
```

The metadata companion pins this packet’s immutable source-manifest SHA-256, checks the complete declared path/type/link inventory and original UID before mutation, walks without following symbolic links, and rejects unexpected flags or incorrect group-0 inheritance. Afterward verify all file-body hashes and literal link targets against source-manifest.json. External symbolic-link targets are not included merely because the literal link is preserved. Never execute restored products during verification. ACLs and undocumented source flags/birth times are outside this packet’s declared conservation scope.

The original README byte preimage, SHA and actual old/new standalone-command receipts are indexed in [standalone restore acceptance](../../investigations/storage-consolidation-20261014/report/standalone-restore-acceptance/README.md). The immutable archive/source-manifest/verification receipts are unchanged.

## Earlier recipe and provenance — superseded for invocation

Verified xz -9 cold preservation. Original data may be deleted only after this archive, source-manifest.json and verification.json are preserved. Full inventory and per-file hashes verified, then extracted into a fresh directory and checked byte-for-byte with modes and owners.

Restore into a new empty directory with `tar -xJpf ordinary-material-activation-caches-20261014.tar.xz -C <empty-directory>`. Check all paths/types/modes and SHA-256 against source-manifest.json. Never extract over the live project or execute archived binaries during verification.

Source paths in the manifest describe provenance before consolidation, not current invocation locations. Recovery limitations: file contents, links, mode, uid/gid and inventory checked; ACLs are not stored; the caller must confirm zero source ACLs. Reviewed FinderInfo/TextEncoding attributes are stored in the archive metadata member and restored with the companion script.

Reviewed FinderInfo/TextEncoding extended attributes ARE preserved in the archive metadata member and source manifest. After extraction run `python3 restore_xattrs.py <empty-directory>`; the actual restoration test applied and verified every value. No ACL preservation claim: the caller must verify zero source ACL entries before original retirement.

## Provenance and current location

This is an exact cold preservation of the package's former `data/exports/ordinary-material-activation-20261011-01a128a6/__deprecated/` subtree. The owning package's frozen `RESULT.md` and `evidence/CLEANUP-RELOCATION.json` identify the already completed source/result recovery: the Drive source/result archive is 25,652,152 bytes, SHA-256 `18d1ab7ba50aca51cc4b8830b7975f7502fac761f399522f744ac894c948e598`, with 954 members verified. This cloud-recovered source/result bundle is separate from the exact cache/build preservation here; no cache rebuildability is claimed.

The source subtree is conserved at `__deprecated/nested-caches-20261014/ordinary-material-activation-20261011-01a128a6/` by a verified same-volume move. The per-path move receipt is `data/investigations/storage-consolidation-20261014/report/data-lifecycle/action/receipts/ordinary-material-activation-caches-20261014-move.json`; the compact action record is beside it. The move preserved all path types, file hashes, modes, uid/gid and four reviewed extended attributes. The source tree had zero ACL entries. Extended attributes are limited to `com.apple.FinderInfo` and `com.apple.TextEncoding`; their values are carried and restored from the companion metadata member, with name/length/SHA verification. No app was run. The archive's member list contains no `.app`, `_CodeSignature`, `CodeResources`, or `.provisionprofile` paths.

The former 8,849-byte owner-receipt difference is reconciled: 653 bytes are `tmp/final-transfer-spec.json` (mtime 2026-10-11 10:22:55 +0800, after the cleanup receipt's 10:21:30 mtime), and 8,196 bytes are the top-level `.DS_Store` (mtime 2026-10-14 16:52:05 +0800). Fresh no-follow coverage confirms both sizes.

Recovery: extract the archive into a new empty directory so its project-relative member paths remain under that directory, then run this package's `restore_xattrs.py <empty-directory>`. Verify path inventory, types, modes, uid/gid and SHA-256 against `source-manifest.json`. The complete restoration was tested at `data/investigations/storage-consolidation-20261014/root/restoration/ordinary-material-activation-caches-20261014/`. Do not extract over the live project or execute recovered binaries. The original remains conserved; this action did not delete data or reclaim filesystem blocks.
