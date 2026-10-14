# Residual storage audit — 2026-10-14

The initial metadata-only, no-follow scan and path classifications are in [residual-audit.json](residual-audit.json). Bounded assigned leaves were then cold-preserved with xz -9, full per-member hashes and metadata, fresh full restores, source CAS, and same-volume moves into RootDep. No direct deletion occurred; same-volume staging returns zero physical bytes until Root's final deletion pass.

Completed cold dispositions:

- Notes-Creep large traces: 1,380,573,673 logical bytes → 107,348,084-byte archive.
- Rope complete `candidate-source`: 1,290,704,477 logical bytes → 380,210,688-byte archive. A 95-topic identity comparison found 79 exact and 16 differing trees; no cherry-picks.
- Rope `wiring-source` revisions r1–r6: 366,347,610 logical bytes → 11,534,356-byte archive. Generated recovery checks r5/r6: 122,195,154 logical bytes → 11,428,464-byte archive. The source variants were preserved whole; historical scripts now have restore-before-use guidance.
- Connected496 expanded source/evidence copies: 48,196,706 logical bytes → 7,367,352-byte archive. The existing 422,955,996-byte cache gzip was independently stream-verified and recompressed to a 238,613,596-byte xz, saving 184,342,400 bytes (43.58%). The exact decompressed TAR stream SHA and all 10,152 archive members matched, and a full fresh restore passed. The original gzip carrier and its metadata are preserved in RootDep.
- SVG frozen heavy attempt/review/runner/recovery trees: 1,312,816,224 logical bytes → 208,538,948-byte archive. The final `chain/build` and `successor-chain/build` roots: 19,874,366 logical bytes → 2,462,792-byte archive. Full restores and source CAS passed.

See the archive-specific `verification.json` and `source-manifest.json`, plus per-batch receipts under `receipts/`, for hashes, exact paths, metadata, and restoration details. SVG and Rope topic READMEs contain restore guidance. Connected496's README now marks the prior hot-cache statement as stale and links the current cold archive.

Remaining blockers are Root-owned active restoration/deletion plans, raw coverage/duplicate inventories, Git pack maintenance, and B/A2-owned compiled candidate roots. These were not changed by this residual owner. Process enumeration remains unavailable in this executor (`ps` denied; `pgrep/sysmond` unavailable); fresh narrow `lsof` checks returned no open handles for the moved source leaves.

`python3 scripts/dev/storage_check.py` ran in read-only mode and its full output is saved as [storage-check.json](storage-check.json). It reported 34,352,357,376 available bytes against the 10 GiB floor, no broken links or root build paths, and `ok: false` due three unindexed archive topics (including this owner's new SVG archive; the other two are Root-owned), a missing data-purpose entry for the new SVG package, and seven pending worktree dispositions. The new SVG package content and recovery proof are complete; Root's central data lifecycle/archive indexes still need the package entry.
