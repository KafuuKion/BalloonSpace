# Independent storage move and archive validation

Generated 2026-10-14T06:45:43Z (read-only validation).

Validated 35 completed move/retire receipts: 35 pass, 0 fail. Each recorded destination entry was checked for type, mode, uid/gid, inode/device, file size and SHA-256, or symlink target. The receipt’s original root was checked for absence.

All destination entries match their receipt metadata and content hashes; every moved original root is absent.

Both cold archives passed `xz -t` and full tar-member comparison against `source-manifest.json`, including every regular file SHA-256, mode, uid/gid, type and link target. Archive byte count and SHA-256 also match each `verification.json`. The preserved verification receipts record a successful full restore into a separate recovery directory; no additional restore copy was created. Both READMEs are present and state restoration steps, provenance limits, and the condition for retiring originals.

- `workflow-scripts-202609`: 10 members, 9 regular files hashed; xz `PASS`, manifest `PASS`, archive receipt hash `True`, recorded prior restore `True`.
- `build-diagnostics-20261014`: 53 members, 26 regular files hashed; xz `PASS`, manifest `PASS`, archive receipt hash `True`, recorded prior restore `True`.

The current Notes generator exists at `~/Documents/Dev/BalloonSpace/data/notes-current-asset-neck-ssf-plan-2026-10-01/scripts/generate_current_notes.py` (SHA-256 `4ee3d8bfdab4728120995c955bdc67a407e98aaad5531aee9e21d1cb3f7e9d90`); its README invocation uses that relocated path. No stale invocation reference was found in maintained `docs/`, `scripts/`, or `PROJECT_LAYOUT.md`.

Pending checks: the 58 GB exports relocation remained in flight (an incomplete receipt with zero after entries appeared during scanning), so it was excluded and not scanned or rehashed; the separate Git worktree validation was also pending.
