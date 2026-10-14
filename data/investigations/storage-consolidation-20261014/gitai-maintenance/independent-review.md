# Independent review: GitAI COW dedup

Review completed 2026-10-14. **No unresolved findings remain in the reviewed implementation or completed batch.** Earlier findings and the first birth-time mismatch were resolved before the successful apply. This was an independent metadata/content-hash audit; no payload bodies were interpreted.

## Final batch checks

- Plan SHA-256 `d20de9548d4ef228c567273a731a0e86e65feb74b6efcd186b430507b028ed4b` matches the plan and apply summary. The plan covers 3,565 sources, 4,209 targets, 21,875 candidate paths, 420 pinned archive markers, and 244,492,716 duplicate logical bytes.
- Parsed all 12,627 journal rows. Every one of the 4,209 targets has exactly one `intent`, `complete`, and `redundant_original_retired` event in that order. Source/target digests, pre-metadata, and staged-original digest agree with the plan. No journal consistency errors were found.
- Independently sampled 20 deterministic random targets. Every live target’s SHA-256 matched its hash-named blob and its preserved metadata matched the plan, including exact `birthtime_ns`, ACL digest, and xattr digests.
- The final verification summary reports all 4,209 target payload hashes and metadata preserved, all 32,337 blob paths retained, all 4,741 control paths byte/path/metadata-equal, all target inodes independent, zero unresolved staging files, and no errors. It records `passed: true`.
- Independently compared the full control snapshots: all 4,741 records are exactly equal, with matching snapshot SHA-256 `e31307629821758ff21d5e1f62de433ed5c8d58831a51683029dc876029b4d6`. Before/after blob path sets are equal at 32,337 paths.
- The scoped open-handle preflight reports zero rows. The apply summary reports 4,209 completed targets and `controls_or_main_git_objects_modified: false`.

## Physical-savings limit

Free space increased from 29,122,191,360 to 29,357,068,288 bytes during apply, a measured delta of 234,876,928 bytes. That delta cannot be attributed to this operation because APFS snapshots and parallel user/main-Git activity may affect free space. The native clone operation proves the method creates COW clones; logical duplicate bytes and per-file allocated-block totals do not establish uniquely reclaimed extents. Actual physical savings remain unknown.

## Resolved implementation findings

- The original archive-marker check was strengthened before apply: only `old-<40-hex>` logs with numeric archive timestamps at least 24 hours old enter the plan; marker hashes and metadata are pinned and rechecked, registered admin IDs are excluded/rechecked, and scoped handle evidence is required.
- The original replacement crash window and path race were addressed with a durable intent before directory-fd-relative `RENAME_SWAP`, verification that the original target inode remains staged, a durable completion event, and a non-mutating reconciliation path. Replacement file and staging directory fsyncs now occur before their corresponding completion/retirement records.
- The first attempt stopped before any intent or exchange because `fcopyfile` did not preserve nanosecond birth time exactly. Its empty journal is retained. The implementation now reads/writes `ATTR_CMN_CRTIME` through the local SDK `fgetattrlist`/`fsetattrlist` ABI; headers confirm the attrlist layout, bitmap count, mask, function signatures, and buffer layout. A fixture with distinct source/target birth times passes exact nanosecond preservation, ACL/xattr checks, COW write isolation, and swap inode retention.

These results cover the strict inactive archived-namespace duplicate-blob batch only. They do not establish physical space reclaimed or any broader GitAI cleanup eligibility.
