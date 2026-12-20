# BalloonSpace project workflow

Shared instructions for every agent working in this repository. Current user instructions override this file and older docs. Prior snapshots are kept byte-for-byte in [docs/handoff/entry-history-20261220/AGENTS.md](docs/handoff/entry-history-20261220/AGENTS.md) and [docs/handoff/entry-history-20261207/AGENTS.md](docs/handoff/entry-history-20261207/AGENTS.md).

## Read first

**Core (read first):**
1. [PROJECT_STATUS.md](PROJECT_STATUS.md) — integrated code, baseline builds, bounded evidence, and open gates.
2. [Current requirements](docs/requirements/confirmed-current.md) and [constraints](docs/requirements/constraints.md).
3. [HANDOFF-PROGRESS.md](HANDOFF-PROGRESS.md) — current 2D state and dated progress entries.

**On demand (read when relevant):**
- Layout & conventions: [PROJECT_LAYOUT.md](PROJECT_LAYOUT.md), [docs/development-guide.md](docs/development-guide.md), [user guidance (2026-10-30)](docs/requirements/user-guidance-20261030/README.md).
- Branch history & retired V2 lessons (avoid repeating dead ends): [remote-branch-cleanup-20261220.md](data/indexes/remote-branch-cleanup-20261220.md), [world2-lessons-and-pitfalls.md](data/indexes/world2-lessons-and-pitfalls.md).
- Storage cleanup, cold archiving & data recovery: [Storage & Cleanup SOP](docs/storage-and-cleanup-sop.md), [cold-archive-20261219.md](data/indexes/cold-archive-20261219.md).
- Historical 2D continuation notes: [docs/handoff/takeover-guide.md](docs/handoff/takeover-guide.md) (superseded where it cites retired `claude/2d-*` branches). Historical `docs/handoff/**` and `data/investigations/**` remain provenance and do not restart superseded work.

## Branching and refactoring discipline (2026-12-20)

- **Remote cap (≤ 2 active branches):** Keep `origin` to `main` (always buildable, shippable baseline) plus at most **one** active refactor branch (e.g., `refactor/2d-solver`). Delete the refactor branch immediately once merged or retired.
- **No remote branch sprawl:** Parallel subagent/worktree experiments stay on local temporary branches (or behind default-off switches on the refactor branch). Never push throwaway experiment branches to `origin`; if a temporary remote branch is ever unavoidable, delete it on `origin` immediately upon merge or retirement.
- **Tags for bookmarks, not branches:** Mark pre-refactor baselines, milestones, and handoff snapshots with annotated Git tags (e.g., `2d-pre-refactor-20261220`) instead of leaving archived branches on `origin`.
- **Distill before retiring:** When an abandoned experiment or refactor direction is retired, extract its conclusions and reusable math/code into a canonical index note (see [remote-branch-cleanup-20261220.md](data/indexes/remote-branch-cleanup-20261220.md)) rather than keeping dead remote branches.

## Ownership and workspace safety

- Preserve other owners' dirty work; assign disjoint mutation sets to parallel subagents/worktrees. Do not change product priorities during storage/maintenance work.
- Never delete genuinely unneeded, unrecoverable data or Git history without listing exact objects, reasons, impact, and irrecoverability and obtaining user approval first.

## Storage, test data & cleanup (prevent local disk waste)

- **Always follow [Storage & Cleanup SOP](docs/storage-and-cleanup-sop.md)** (along with [data/README.md](data/README.md) and [data/test-data/README.md](data/test-data/README.md)) for **storage cleanup, temporary/untracked test-data pruning, cold archiving, and session-close data settlement** so local disk space is not wasted.
- **Builds & test outputs default to `$TMPDIR`:** Prefer `BALLOON_SWIFTPM_SCRATCH_PATH` in `$TMPDIR` (`scripts/dev/run_release_tests.sh` defaults there; `scripts/build_app.sh` otherwise uses `data/build-cache/swiftpm/`). Put ordinary new test outputs in a task folder in `$TMPDIR` via `scripts/dev/test_output_paths.py`; only higher-value data belongs in ignored `data/test-data/untracked/<task>`, and tracked `data/test-data/tracked/<task>` requires confirmed extreme value plus promotion provenance. The pre-commit guard (`scripts/dev/check_test_data_tracking.py`) enforces this (install on fresh checkouts with `python3 scripts/dev/install_test_data_hook.py`).
- **Hard guardrails:** Keep ≥ 10 GiB free; never create root `.build-*`, root task-output directories, or external data silos; place registered Git worktrees under ignored `data/worktrees/`; keep source separate from large raw outputs/binaries; actively clean disposable tmp/untracked artifacts at session close and run `python3 scripts/dev/storage_check.py` at milestones (review ceilings: 4 GiB SwiftPM cache, 1 GiB `.git/ai`).
- **Historical Git/GitAI & cold-archive boundaries:** Missing local-only evidence links in `docs/requirements/**` and `data/**` (`git log --all -- <path>` empty) are expected on non-origin checkouts — do not delete as broken. Before checking out pre-2026-10-14 history or touching GitAI namespaces, follow [gitai-current-preservation-20261014/README.md](data/archives/gitai-current-preservation-20261014/README.md) and [Storage & Cleanup SOP](docs/storage-and-cleanup-sop.md). Never overwrite newer external/cloud results with a local storage snapshot.

## Models (general policy)

Prefer lighter/mid-tier models or subagents for routine lookups, audits, summaries, and indexing; reserve strongest reasoning models for high-difficulty physics, architecture, and refactoring decisions. Do not interrupt an active necessary task merely to switch models.
