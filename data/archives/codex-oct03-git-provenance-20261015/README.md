# October03 Git provenance conservation

Four ordinary standalone bare recovery repositories have been independently reconstructed and verified, then staged at `~/Documents/Codex/__deprecated/2026-10-03/20261015-standalone-git-object-consolidation/`. Their original 157 files total **2,135,694,965 logical bytes**. No deletion occurred; same-volume staging freed zero blocks.

| Original relative to `2026-10-03/task/` | Objects | Original logical bytes |
|---|---:|---:|
| `optical-native/bundle-verify.git` | 17,886 | 852,648,743 |
| `endpoint-native/final-package-restore.git` | 19,662 | 427,840,801 |
| `recovery-native/delivery-restore.git` | 19,665 | 427,606,062 |
| `pixel-diagnostic/followup-restore.git` | 19,928 | 427,599,359 |

## Required recovery carriers

Keep this complete directory and the existing [scene-native base archive](../scene-native-existing-object-rescue-20261015/README.md). No staged original, active checkout, external object store, alternate, manager registration or previous verification scratch directory is needed for recovery.

| Carrier | Bytes | SHA-256 |
|---|---:|---|
| `controls.tar.xz` | 539,456 | `7e44c5024fcbde4b97f6e69d2a3c937b21732870a753a06581357dc9e990aa75` |
| `additional-objects.tar.xz` | 7,240,664 | `6cbc9a624cd2a7024dd60e7f90885b038298bcb8753a0109233b3ab7f204db85` |
| Existing `../scene-native-existing-object-rescue-20261015/bundle-verify.git.tar.xz` | 416,662,868 | `24027008fdcbfbaa187b8b98f7c4d8eda399022da36f462e0575ffd4c6056cfc` |

The new xz -9 carriers total **7,780,120 bytes**; the existing base was reused unchanged. Their 20,063-object union adds only 2,774 objects to that base. The supplemental archive also contains all four original file inventories, object OID/type/size inventories, Git state and source-to-repository identities under `recovery/`.

## Restore and verify

From the BalloonSpace root, as the original user (UID 504, staff GID 20), choose an absolute **new** destination beneath an existing owned parent:

```bash
python3 data/archives/codex-oct03-git-provenance-20261015/restore.py /absolute/new/oct03-restore
```

The command verifies all three carriers, restores the shared donor, reconstructs each exact native-object set in a separate bare repository under `repos/`, applies exact macOS creation timestamps, and checks every object, ref, shallow boundary, control file and recorded control metadata. Modes, ownership, mtime, creation time, flags, ACLs and extended attributes must match. `verification.json` must contain four zero-mismatch results. Source `fsck --full` and `fsck --unreachable` results are reproduced exactly. All four source and restored full fscks exit 0 with their original shallow files; the pixel repository's existing dangling commit is preserved. No archived hook or product binary is executed.

## Representation and history limits

All 232 source filesystem entries have an explicit disposition: 171 control/directory entries are preserved exactly, and 61 `.pack`, `.idx` and `.rev` storage files are represented by the exact native object sets and regenerated indexes. Original container hashes, sizes, modes and metadata remain in the inventories. **Original pack/index/reverse-index byte layout is deliberately not retained or promised by restoration.** Native object content, including unreachable values, is conserved; non-object file bytes and metadata are exact. This avoids storing four redundant packed copies of the same large history.

Shallow boundaries remain historical boundaries, not proof of complete ancestry. The reused scene archive still contains its documented missing parent `b6e79768f8fa19ae6e3cfb8985ec179620c936ca` and 543 unreachable objects; this task neither repairs nor relabels that archive. GitAI `ai/` directories in these four sources were empty and were preserved as metadata, not interpreted.

The shared/managed `recovered-native/candidate`, `recovered-native/bundle-readback.git`, and `recovered-native/patch-readback` stay in place. No worktree or manager lifecycle operation was attempted. Full restoration, source stability, activity, same-inode moves and path mappings are indexed in the [October03 report](../../investigations/storage-consolidation-20261014/report/codex-oct03-20261015/README.md). Local conservation does not establish offsite backup.

## October03 continuation: ordinary source library and historical capsules

The four-repository carriers and their successful tests above are unchanged. The continuation reused them to build the canonical standalone library at `data/investigations/storage-consolidation-20261014/report/codex-oct03-20261015/object-library.git`, adding only **285 objects**. All **20,348 current shared-source object records** are present, preserved refs/shallow boundaries are available, no alternates or worktree/manager administration were copied, and `fsck` exits 0. This does not repair older missing ancestry or authorize release of any registered checkout.

Additional carriers are `shared-native-additions.tar.xz` (348,712 B) and `shared-native-controls.json.xz` (479,716 B); exact hashes and the reused base/supplement identities are in `object-library-identity.json`. Rebuild only when needed, into a new owned directory:

```bash
python3 data/archives/codex-oct03-git-provenance-20261015/restore_object_library.py /absolute/new/native-source-library
```

The actual canonical library was constructed and verified with these operations; no duplicate library was materialized merely to rerun the wrapper. It is a durable current dependency of two unregistered ordinary proof stores in the canonical snapshot. Keep it available or rebuild it before using those stores.

Twelve ordinary historical `__deprecated` directories were separately preserved in `ordinary-capsules.tar.xz` (21,048,764 B) and `ordinary-capsules-metadata.json.xz` (42,760 B), both xz -9. All 622 files / 715 entries / 88,777,918 logical B passed a complete independent content and macOS metadata restoration. Their exact hashes, original roots and source metadata are in `ordinary-capsules-identity.json` and the metadata carrier. They are historical evidence, not an inherited deletion authority. The originals are now in the precise new continuation batch. Four historical `__deprecated` symbolic links were preserved as link values, not followed or treated as directories.

```bash
python3 data/archives/codex-oct03-git-provenance-20261015/restore_capsules.py /absolute/new/historical-capsules
```

The output recreates original October03 relative paths. Restore these cold children when reconstructing the exact historical layout of `ordinary-snapshot`; the normalized retained snapshot intentionally does not contain those directory payloads. Never overlay a live checkout or protected identity.

The continuation also records a new representation change in the later ordinary verifier `consolidated-source-native/fresh-restore/patch.git/index`: a `git write-tree` check refreshed its index. The original semantic tree is unchanged and pinned by the original package receipt, but exact old index bytes were not captured and are not promised. That exception does **not** affect the four fully restored repositories above. See the [remaining-path matrix](../../investigations/storage-consolidation-20261014/report/codex-oct03-20261015/REMAINING-PATH-MATRIX.md) and explicit index-change receipt.
