# Independent Git pack conservation review

The conservation gate passed before installation, and the supported install/prune completed successfully. This report supersedes the initial attempt-01 findings below while preserving that original note at [historical-attempt01-pack-conservation-review.md](historical-attempt01-pack-conservation-review.md), SHA-256 `d520543ddb74f508a22d483817e231e3d98fe7997366853751502d4a4b3939c1`.

## Pre-install approval

I reviewed the candidate generator, verifier, recovery proof, and final pinned install script. The candidate represented the exact 61,813 selected loose IDs. All 61,814 original native object IDs, types, and expanded sizes were recovered from an isolated store with no alternates; refs matched, the isolated full fsck and original full fsck both exited 0, all 603 GitAI marker IDs were present, and source/restored bytes matched for a 4,113-byte blob and a 547,088,510-byte blob. The original pack/index and candidate artifacts were hash-checked, and recovery links shared the expected inodes.

The passing approval is preserved at [approval.json](approval.json). It pins proof SHA-256 `020595449087693cce7a39badba112f98e9a56ddb20581b3ad808926f68c083f` and install script SHA-256 `330647850a56e65e30c7cf5ac00bba9759c8a26272b32dfd78c7c643997ed0ba`. The initial retry's write block was preserved as evidence; a later supported run generated the candidate without changing source objects.

## Post-maintenance verification

The exact dry-run scope contained all 61,813 selected IDs and no others. `prune-packed` exited 0. Independent comparison confirmed all 61,814 original IDs remain with the same object types and expanded sizes; no loose objects remain. The before/after metadata files differ in field count because the initial inventory also recorded on-disk size, so this comparison used their shared ID/type/expanded-size fields.

The post-maintenance full fsck exited 0, and its dangling-object report matches the original. Captured refs, reflogs, all 34 index stores, and worktree administration state match the before snapshot through the final fsck. The original pack/index hashes, retained maintenance-lock metadata, and both `.keep` marker hashes and sizes match their receipts. The final namespace has only the original `info`, retained `maintenance.lock`, and `pack` entries at object-store top level; the removed two-hex directories were empty after pruning. Candidate and installed pack artifacts retain matching hashes and inodes.

The measured native-file allocated-footprint reduction is 1,423,773,696 bytes (about 1.33 GiB). This is a file-allocation calculation; the recorded volume free-space change is not attributed to this action because other authorized work and APFS shared extents can affect it.

Detailed independent checks and receipt hashes are in [post-maintenance-review.json](post-maintenance-review.json). No Git object, ref, index, worktree, pack, or marker was changed by this reviewer.
