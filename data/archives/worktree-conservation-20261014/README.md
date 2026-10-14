# Worktree conservation — 2026-10-14

This is the durable recovery set for 33 project-owned non-main worktrees. The main checkout is not retired. Twenty ordinary internal checkouts (18,244,838,205 logical bytes) and six historical external checkouts (6,987,339,233 logical bytes) were moved using native Git to their exact project-root `__deprecated/storage-consolidation-20261014/` destinations after actual recovery and independent full verification. Only the root coordinator performs final deletion after its separate fresh conservation/CAS/zero-handles checks. All 26 ordinary checkout directories were subsequently deleted under that process; their recovery set remains here. Original branch refs and `.git/worktrees/<admin_id>` records remain; missing checkout paths after deprecated deletion are historical registrations, not permission to run `git worktree prune` or `remove`.

The shared history preserves all 33 HEADs, 30 branch identities, two product baselines and 245 distinct commits outside both baselines. Raw indexes, index flags, 25,100 absent skip-worktree paths, six trees' 48 unstaged changes, 703 untracked files and 4,596 ignored file instances are conserved. No staged changes existed in the frozen capture. Two additional per-worktree reflog commits are in the small supplemental bundle. All 232 standard Git IDs referenced by preserved admin controls were verified present after base-then-supplement import.

| Durable file | Bytes | SHA-256 |
| --- | ---: | --- |
| `shared-worktree-history.bundle` | 673268417 | `ffd65160de093e15db151a72a5662a0730755ff3d255b991ffc1c5de5f128b50` |
| `shared-worktree-admin-reflog-extra.bundle` | 86768 | `903f9adcc3ca1f1394c12867702481901caf2ee573ac4826ed8bd53e164128b7` |
| `unique-working-values.tar.xz` | 178694096 | `53ea276df395ddb5dd4a279e883eebb9a7583558e97e035ce14e07131c6b618b` |
| `worktree-metadata.tar.xz` | 64420316 | `a3e9daa6aeeb273b627efd71a6b64b7f1f6df6d3458aa0420e5e575e2b0c9fae` |
| `git-controls.tar.xz` | 3140216 | `c3f0ef61e9abf7696ee61e1b0cb9006f98719ddd92594f5a0d1cac4d887c9813` |
| `native-project-ignore.tar.xz` | 844 | `29d180d9fdcc0f3766443dafff180d697ab47442a4161260254657e0701a6ecb` |
| `dirty-working-tree-patches.tar.xz` | 10101844 | `522006845ae2c9886eed73de704f6d242d30c600ed03d7fab6fe68519f056b0b` |

The base metadata packet is frozen before final relocation receipts. The later final evidence packet is identified separately and does not replace it. Member manifests pin every archive file body. Git controls contain known project controller UUIDs and environment-config path pointers; recovery never follows those pointers or loads global/personal GitAI configuration. The screened credential-like filenames are scan readbacks and public SDK compiler records, not private credential inputs.

Actual isolated recovery imported both bundles into an empty native repository, ran full `fsck`, restored 17,100 unique Git blob bodies and 4,586 deduplicated working-value bodies, then constructed all 33 checkouts using only those recovered pools. An independent review verified 428,426 regular payloads / 32,303,210,862 bytes, 1,902 symlinks, pathsets, private inodes, modes, flags, birthtime, ACLs, xattrs, native HEAD/branch/raw index/status and sparse absences. Twenty-seven initial checkouts passed exact ownership. The six historical external checkouts were subsequently restored again from the archives under a retained project-owned GID-0 parent; all 145,861 present entries passed exact UID/GID and full metadata review. Native parent-group inheritance solved the prior user-capability blocker without sudo or changing originals. All 33 original identities now have complete content, native state and ownership recovery proof. Seven Codex-managed originals remain protected pending supported owner/app lifecycle release.

Captured original atime/mtime values remain normative in the metadata archive. An independent immediate per-entry restoration/lstat verified all 471,910 present entries at nanosecond precision. Later access-time-only changes caused by readers are volatile and do not invalidate byte or restorable-metadata conservation; no other mismatch was accepted.

The expanded test repositories, checkouts, pools, extracted metadata/controls and failed-attempt scratch are reproducible duplicates. Their audited supported relocation goes to `__deprecated/storage-consolidation-20261014/worktree-recovery-tests/`; those are not recovery prerequisites. The meaningful archives, member manifests and recipes here remain outside that disposable boundary.

## Fresh recovery

Use macOS, native `/usr/bin/git`, and Python 3 as the same UID-504 project user. Start with a new named destination. The recipe verifies all seven archive hashes, extracts checked members, imports base then supplemental bundle into a new repository with no alternates/global config, restores pool bodies and reconstructs present/absent files, symlinks and raw indexes. The recipe was separately tested in a fresh namespace and independently verified on representative image 13; the full 33-image recovery and independent review use the same reconstruction implementation.

```sh
python3 data/archives/worktree-conservation-20261014/recovery-recipes/recover_from_archives.py \
  --archives data/archives/worktree-conservation-20261014 \
  --destination data/archives/worktree-conservation-20261014/new-recovery-20261015
```

This creates independent recovery registries, not replacements for the original source Git registrations. Raw archived `.git` and admin pointer controls stay quarantined; native pointers in new images intentionally refer to the new isolated repository. Historical source index/HEAD/status/branch identities are checked against archived metadata. Uncommitted values are reconstructed directly from their checked bodies; binary patches additionally support review and native reverse-apply checks.

## Exact group-0 recovery without sudo

The retained `gid0-ownership-template/` is a small meaningful recovery input: its directory is owned by UID 504/GID 0. Newly created children inherit group 0 on this macOS/APFS volume. The six historical restores and a fixture containing a file, directory, symlink and native private clone proved this capability. It must remain outside deprecated. Verify the template itself still has GID 0 before creating a NEW recovery namespace:

```sh
python3 -c "import os; assert os.lstat('data/archives/worktree-conservation-20261014/gid0-ownership-template').st_gid == 0"
python3 data/archives/worktree-conservation-20261014/recovery-recipes/recover_from_archives.py \
  --archives data/archives/worktree-conservation-20261014 \
  --destination data/archives/worktree-conservation-20261014/gid0-ownership-template/new-six-recovery-20261015 \
  --identities 07-7e16d5c74826 08-6dfd2ef687ec 09-e0db1963fc2f 10-1acb487fe46f 11-4eb3f6838698 12-7cf646ce7a39
```

The same implementation actually reconstructed these six in `archive-only-six-recovery-20261014` and passed full independent body/native/metadata/ownership and immediate nanosecond time checks. That expanded test namespace is reproducible and may be retired; use a NEW name for future restores. Group-20 project metadata is explicitly restored to group 20, which this user can set. No original file ownership is normalized.

`ownership-restore-plan-historical-20261014.json` and `privileged-ownership-plan-template-20261015.json` retain the earlier capability limitation and exact fallback plan as historical evidence. Their former expanded paths are not current recovery instructions. On a different machine lacking a writable group-0 parent, restoring the template's recorded ownership needs an appropriately privileged operator; no existing original checkout is a target for that operation.

[Lifecycle receipts and independent reviews](../../investigations/storage-consolidation-20261014/worktree-lifecycle/README.md) provide dated evidence and actual dispositions. Physical reclamation belongs to the coordinator's deletion receipts; moves are attributed zero freed bytes and global free-space changes may include other local tasks.

## Final evidence and current cold disposition

`final-evidence-and-recipes.tar.xz` is a separate frozen packet: 213,595,288 bytes, SHA256 `a6a92e3160ea91aea59e5145a04b7626cd074f78c396c75786d8443bedd4e890`. Its manifest pins 1,623 members / 977,281,754 expanded bytes; a complete real extraction verified every body and path. The final packet and all seven source artifacts have verified Google Drive Dot backups. The final packet reassembly index is `1YbcwjkNIrDDEPV-Gzy6HbrV64xsKI2Oo`, SHA256 `65268ea406fd822f665a2117ba67ce1aacd3f12274bd0befe6be73413c71e6ed`; the parent Drive manifest records all payload IDs and checksums.

Expanded initial and later group-0 recovery images, pools and raw metadata were independently proven reproducible, moved with supported private Git operations or exact filesystem rename, and subsequently deleted by the root coordinator (Stages7/10). They are not recovery inputs. Retired expanded evidence remains recoverable from final-packet members `evidence/<original worktree-lifecycle relative path>`, with original member SHA/size retained in the lifecycle migration records. [The current compact conservation summary](../../investigations/storage-consolidation-20261014/worktree-lifecycle/recovery-proof-current-summary.json) and [current lifecycle references](../../investigations/storage-consolidation-20261014/worktree-lifecycle/lifecycle-plan.json) stay live. Restore full historical evidence to a NEW empty namespace; do not overwrite current checkout/index/admin controls or execute frozen cleanup scripts.

The durable group-0 ownership template and current recovery recipes remain meaningful retained inputs. Every package item has been reviewed: native Git bundles hold unique history, xz9 packages hold unique overlays/metadata/control/patch evidence, member manifests and recipes support tested restoration, and expanded duplicate tests/raw evidence have explicit cold dispositions.
