# BalloonSpace layout and recovery

Canonical local root: `~/Documents/Dev/BalloonSpace`. Project-owned data is consolidated under `data/`. This supersedes the 2026-10-05 copy-only external-root convention; cloud machines choose their own project root and use the same relative layout.

| Location | Responsibility |
|---|---|
| `Sources/`, `Tests/`, `Package.swift` | Product source, tests and SwiftPM configuration. |
| `Resources/`, `balloon-assets/` | Runtime assets and their artwork sources. |
| `scripts/`, `packaging/` | Repeatable development/build/verification scripts and package metadata. |
| `docs/requirements/` | Confirmed current product requirements, constraints and the complete input supplement, with historical provenance. |
| `PROJECT_STATUS.md`, `PROJECT_MAP.md` | Current progress and source map; cloud experimental state is distinguished from local integration. |
| `docs/handoff/`, `docs/reviews/` | Historical handoffs and design reviews. Read dates and scope before reusing decisions. |
| `build/` | Existing versioned application deliverables; preserve version identity and follow the development guide. |
| `data/` | One data discovery entry: [data/README.md](data/README.md). |
| `data/build-cache/swiftpm/` | One ignored cache root. Reusable `main`/`dev`, ledger-controlled `tasks/`, and indexed legacy payloads awaiting provenance review. |
| `data/worktrees/` | Ignored registered research worktrees, relocated using Git with source and dirty-state conservation. Experimental branches remain independent. |
| `data/exports/` | Existing outbound archives, source recovery bundles and delivery receipts. |
| `data/archives/` | Cold preservation packages plus manifests, verification and restoration instructions: [archive index](data/archives/README.md). |
| `data/investigations/<topic>/` | Topic-owned evidence, experiments and review reports. Existing task topics remain discoverable. |
| `__deprecated/<batch>/` | Disposable only after preservation/rebuild proof. No rollback guarantee and no automatic deletion. |
| `.claude/settings.local.json` | Tool configuration only; useful project work is in the shared data organization. |

Build scratch paths are absolute when scripts invoke SwiftPM. Relocated build databases may still contain their historical absolute input paths; those files are frozen provenance. Do not edit binary databases to fabricate a successful rebuild. Rebuild canonical caches through current scripts as needed.

The 2026-10-14 execution ledger, exact paths and conservation receipts are in [the consolidation report](data/investigations/storage-consolidation-20261014/README.md). Historical references to `exports/`, root `.build*`, `.claude/worktrees/` and `BalloonSpace-data` resolve through that ledger. Current scripts and entry documents use the new paths; frozen evidence retains the path that was actually used.

Existing recovery archives outside the project remain at their documented project-owned locations where earlier reports prohibit moving their control sets. Follow [temporary recovery](data/archives/temporary-recovery-2026-10-05/README.md) and [GitAI preservation](data/archives/git-ai-fixed19-preservation-2026-10-05/README.md); neither establishes that all historical GitAI state or worktree metadata is deletable. Current worktree registration and uncommitted work are retained.

Use `python3 scripts/dev/storage_check.py` at task completion. It reports root cache/output proliferation, staged large files, current broken links, manifest duplication, archive discoverability and storage pressure without deleting anything. No root forwarding symlinks are part of the target layout.
