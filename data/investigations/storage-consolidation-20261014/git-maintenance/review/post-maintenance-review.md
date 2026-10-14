# Independent post-maintenance Git conservation check

The final maintenance receipts pass independent checks recorded in [post-maintenance-review.json](post-maintenance-review.json).

- All 61,814 sorted, unique native object IDs match before and after; their IDs, types, and expanded sizes match exactly.
- The dry-run set exactly matched the 61,813 selected loose IDs; `prune-packed` and post-maintenance full fsck both exited 0. No loose object files remain, and the dangling-object report is unchanged.
- Ref, reflog, all 34 index-store, and worktree-admin snapshots match the frozen before snapshot through after-fsck.
- Original pack/index hashes, candidate pack hashes and installed hardlinks, retained maintenance-lock metadata, object-store namespace, and both `.keep` marker hashes/sizes match recorded evidence.
- Native-file allocated-footprint reduction: 1,423,773,696 bytes.

The source and after metadata receipts use different field counts: the initial file also includes on-disk size. The comparison used the shared object ID, type, and expanded-size fields for every object. Volume free-space change is reported separately because concurrent work and APFS shared extents affect it.
