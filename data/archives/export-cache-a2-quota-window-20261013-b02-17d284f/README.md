# export-cache-a2-quota-window-20261013-b02-17d284f

## Current standalone recovery recipe — 2026-10-14

This supersedes the earlier generic extraction-only recipe below. A successful tar exit does not establish owner/group conservation on macOS. These commands preserve the immutable archive and source manifest, extract into a new image, restore every stored opaque attribute, and apply/check source UID/GID, mode and exact nanosecond mtime.

Run as original source owner UID 504. Pass an absolute NEW child path for `<empty-directory>` beneath a parent owned by that user. The preparation command creates the empty destination with GID 20 (staff), so macOS tar’s unprivileged group inheritance matches the source. It refuses any existing destination.

From this packet directory:

```bash
shasum -a 256 -c SHA256SUMS
xz -t export-cache-a2-quota-window-20261013-b02-17d284f.tar.xz
python3 restore_ownership.py --prepare <empty-directory>
tar -xJpf export-cache-a2-quota-window-20261013-b02-17d284f.tar.xz -C <empty-directory>
python3 restore_xattrs.py <empty-directory>
python3 restore_ownership.py <empty-directory>
```

The metadata companion pins this packet’s immutable source-manifest SHA-256, checks the complete declared path/type/link inventory and original UID before mutation, walks without following symbolic links, and rejects incorrect group-0 inheritance. Afterward verify all file-body hashes and literal link targets against source-manifest.json. External symbolic-link targets are not included merely because the literal link is preserved. Never execute restored products during verification. ACLs and undocumented source flags/birth times are outside this packet’s declared conservation scope.

The original README byte preimage, SHA and actual old/new standalone-command receipts are indexed in [standalone restore acceptance](../../investigations/storage-consolidation-20261014/report/standalone-restore-acceptance/README.md). The immutable archive/source-manifest/verification receipts are unchanged.

### Preserved diagnostic signature limitation

This packet preserves a historical diagnostic/staging App whose executable carries a compiler linker-signed ad-hoc signature (`flags=0x20002`) but whose immutable source inventory has no sealed CodeResources envelope and no bound Info.plist. All current restoration commands conserve its declared bodies and metadata. Strict App-bundle verification fails with that original unsealed structure; the exact SourceManifest-pinned MachO body copied outside the bundle separately passes strict signature verification. This does not establish a valid or releasable App envelope. No product was executed, resigned, or supplied with synthetic resources. Original strict failure and standalone success receipts are indexed in [the diagnostic classification](../../investigations/storage-consolidation-20261014/report/standalone-restore-acceptance/README.md).

## Earlier recipe and provenance — superseded for invocation

Verified xz -9 cold preservation. Original data may be deleted only after this archive, source-manifest.json and verification.json are preserved. Full inventory and per-file hashes verified, then extracted into a fresh directory and checked byte-for-byte with modes and owners.

Restore into a new empty directory with `tar -xJpf export-cache-a2-quota-window-20261013-b02-17d284f.tar.xz -C <empty-directory>`. Check all paths/types/modes and SHA-256 against source-manifest.json. Never extract over the live project or execute archived binaries during verification.

Source paths in the manifest describe provenance before consolidation, not current invocation locations. Recovery limitations: file contents, links, mode, uid/gid and inventory checked; ACLs are not stored; the caller must confirm zero source ACLs. Reviewed FinderInfo/TextEncoding attributes are stored in the archive metadata member and restored with the companion script.

Reviewed extended attribute names: com.apple.FinderInfo, com.apple.TextEncoding, com.apple.macl, com.apple.provenance. Values are preserved in the archive metadata member and source manifest. After extraction run `python3 restore_xattrs.py <empty-directory>`; the actual restoration test applied and verified every value. No ACL preservation claim: the caller must verify zero source ACL entries before original retirement.
