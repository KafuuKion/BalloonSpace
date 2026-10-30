# BalloonSpace G2 fluid demonstrator — preserved delivery

- Source root before staging: ~/Documents/Codex/2026-10-02/task-2
- Preserved source tree: ~/Documents/Dev/BalloonSpace/data/archives/g2-fluid-demonstrator-20261002/source/task-2
- Original Codex tree, staged after verification: ~/Documents/Codex/__deprecated/2026-10-02/20261015-balloonspace-g2-package-verified/2026-10-02/task-2
- Original contents: 310 regular files, 31880410 logical bytes; full tree metadata/SHA-256 inventory is source-tree-manifest.json.
- The package's own delivery-manifest.json has 290 member entries; all were independently matched by size and SHA-256. candidate.bundle SHA-256 matches its recorded value.
- restore-verification.json records an independent restore of the preserved tree and successful comparison of every file plus directory metadata.
- No product build or application was run. Same-volume staging does not itself reclaim disk space.

## Provenance and limitation

The recorded delivery branch is codex/v1-g2-fluid-demonstrator-20261002, base 9e9428fedc552281ebcfeb0db09cf72b5627e122, delivery 2563dd9990bd70150d78f5906d3e5fb5b40b802d. The delivery commit/tree is readable in the BalloonSpace archived-history repository. Its historical worktree registration is marked prunable because the gitdir target is missing; this archive therefore preserves the current readable package but does not claim recovery of unknown dirty/untracked material from that old worktree. The historical worktree and Git manager metadata were not changed.

## Restore

Restore the original package subtree with:

    /usr/bin/ditto --rsrc --extattr --qtn --acl --preserveHFSCompression \
      "~/Documents/Dev/BalloonSpace/data/archives/g2-fluid-demonstrator-20261002/source/task-2" \
      "~/Documents/Codex/2026-10-02/task-2"

Verify the restored tree and all recorded file/metadata values with:

    python3 "~/Documents/Dev/BalloonSpace/data/archives/g2-fluid-demonstrator-20261002/verify_source_tree.py" \
      "~/Documents/Codex/2026-10-02/task-2" \
      "~/Documents/Dev/BalloonSpace/data/archives/g2-fluid-demonstrator-20261002/source-tree-manifest.json"

The verifier compares the complete path set, SHA-256, mode, owner/group, mtime, birthtime, flags, ACL entries, and xattr value digests.
