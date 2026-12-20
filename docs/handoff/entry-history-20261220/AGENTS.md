# BalloonSpace project workflow

Shared instructions for every agent working in this repository. Current user instructions override this file, historical task envelopes and older docs. The original text of this file before the 2026-12-07 reorganisation is kept byte-for-byte in [docs/handoff/entry-history-20261207/AGENTS.md](docs/handoff/entry-history-20261207/AGENTS.md).

## Read first

1. [PROJECT_STATUS.md](PROJECT_STATUS.md). It distinguishes local integrated code, cloud experiments, bounded test evidence and open acceptance gates.
2. [Current requirements](docs/requirements/confirmed-current.md) and [constraints](docs/requirements/constraints.md).
3. [PROJECT_LAYOUT.md](PROJECT_LAYOUT.md): directory responsibilities and data lifecycle.
4. [Persistent user principles and requirements](docs/requirements/user-guidance-20261030/README.md): the project-resident user guidance and source precedence.
5. [docs/development-guide.md](docs/development-guide.md): engineering conventions.
6. For the active 2D engine line (branch `claude/2d-continuation`, since 2026-12-02): [HANDOFF-PROGRESS.md](HANDOFF-PROGRESS.md) (current state and new entries) and [docs/handoff/takeover-guide.md](docs/handoff/takeover-guide.md) (hard rules, exact commands, procedures).

Historical handoffs (`docs/handoff/**` other than the takeover guide and `threads/`, and `data/investigations/**`) remain provenance; they do not restart superseded work.

## Ownership and coordination

- Preserve other owners' dirty work; assign one mutation owner per file set. Coordination must name disjoint mutation sets for any continuation and restoration work.
- Do not change product priorities while organizing storage.
- An overall parent workflow reservation survives individual phase completion. A phase `COMPLETED.json` does not release the whole topic when its parent guard remains active. Keep current source, fixtures and useful build values available between short phases; retire them only after the owner explicitly closes that overall reservation.

## Storage, caches and worktrees

- Follow [data/README.md](data/README.md) for retained project data.
- Use `data/build-cache/swiftpm/main` or `dev` through project build scripts (`scripts/build_app.sh` defaults there). `BALLOON_SWIFTPM_SCRATCH_PATH` puts a build in the system temporary directory instead; the 2D line builds that way, and `scripts/dev/run_release_tests.sh` defaults to it. Isolated task caches belong under `data/build-cache/swiftpm/tasks/<task-slug>` with a task-variants ledger entry.
- Do not create root `.build-*`, root task-output directories, agent-specific data silos or another external data root.
- Registered Git worktrees belong under ignored `data/worktrees/` and require supported Git lifecycle operations.
- Keep at least 10 GiB free throughout local work.
- Storage checks use review ceilings of 4 GiB for SwiftPM caches and 1 GiB for local GitAI logs. These are warnings for an owner review, with no automatic expiry or deletion. Incomplete scans fail.
- Many evidence links in `docs/requirements/**` and `data/**` point to gitignored or local-only data that exists on the original Mac or Drive and was never committed (`git log --all -- <path>` is empty). Its absence in another checkout is expected; do not delete such links as broken.

## Test data (latest user override, 2026-10-29)

**Latest user override:** New test data defaults to the system/execution environment temporary directory (tmp). Only higher-value data belongs in project-local untracked test-data; promote to tracked only after writing and confirming extremely high value. Existing project-local test data remains a cleanup priority.

Ordinary new test data defaults to a task-specific directory under the system/execution environment temporary directory, obtained through its temporary-directory API. Higher-value test data goes to ignored `data/test-data/untracked/<task>`. Only after writing and confirming extremely high value may it move to `data/test-data/tracked/<task>`, with its reason and source recorded by the promotion helper. Both tmp and untracked test data are high-priority cleanup; currently necessary work stays protected until a recoverable point. Unique checkpoints, source and necessary recovery inputs belong in their durable canonical topic, not generic temporary test output.

Use `scripts/dev/test_output_paths.py`. The pre-commit guard (`scripts/dev/check_test_data_tracking.py`) rejects staged tmp/untracked payloads and checks promotion provenance; it is installed per checkout with `python3 scripts/dev/install_test_data_hook.py` and is not active until then. See the [test-data policy](data/test-data/README.md). Ignore rules do not untrack historical data. Superseded data cleanup keeps conclusions and data descriptions; unique/unrecoverable data or Git-history removal follows its specific authorized batch. Do not rewrite shared history or remove necessary recovery points as a side effect of ordinary output cleanup.

## Session close: settle new data

At every session close, actively settle the newly produced or newly released data in the assigned scope; do not defer this work to a later full audit.

1. Place useful source, documentation, evidence and recovery inputs in the existing canonical topic directory. Record what was integrated, its source identity and remaining acceptance gates; do not turn a fixture pass into release acceptance.
2. Classify each new or changed payload by owner/activity, uniqueness/value, reproducibility and recovery source. Preserve unique or still valuable content before retiring any duplicate or cache.
3. Keep source and large raw data separate: concise useful source/scripts/docs, summaries and restoration entry points belong in Git; large generated outputs, binaries, cold carriers and full forensic inventories stay ignored, indexed and linked from the existing topic/archive indexes.
4. For valuable cold data, use `xz -9` only when space and expected benefit justify it; never recompress an existing verified `.xz` without a specific reason. Verify the carrier, member hashes/metadata and an independent restore before retiring the source.
5. Update live invocation paths, migration maps and the existing lifecycle/recovery indexes. Frozen receipts keep their original bytes and old path strings; explain old-to-current mappings in the current index. Transitional symlinks require an explicit purpose and removal condition.
6. For stopped project data, verified recoverable redundant files may be cleaned without another approval when an exact normal recovery source is preserved and current work is protected. A no-clobber move to `__deprecated/<batch>/` is also available and does not free blocks. Reproducibility alone is not proof that original bytes can be recovered. For deletion of genuinely unneeded, unrecoverable data or Git history, list exact objects, reasons, impact and irrecoverability in a small review batch and obtain user approval before execution. Never bypass read-only boundaries or permissions; do not empty Trash or destroy a sole copy under the recoverable-cleanup rule.
7. Record exact retained and technically clearable paths, logical bytes moved, allocated bytes, archive-carrier bytes, and actual free space before/after. Moves do not free disk blocks: a same-volume move is 0 B physical reclamation; do not equate path sizes with deduplicated or physically reclaimable space.
8. Close out incrementally from the existing inventory and last receipt: compare only newly created, changed or newly released paths; use metadata first, hash only changed/new payloads, and repeat archive restore only for a new or changed carrier. Reuse prior manifests when source identity is unchanged instead of rereading or hashing stable trees. Run `python3 scripts/dev/storage_check.py` at an explicit milestone/final acceptance and include its findings.

## Git history and GitAI preservation

- The user's 2026-10-14 project Git/GitAI maintenance approval (`data/investigations/storage-consolidation-20261014/root/user-git-maintenance-approval.json`, local data on the original Mac, not in Git) authorizes historical object organization when valuable data is verified conserved and each action is traceable. Fully conserving maintenance within that scope does not require repeated approval. Loss of valuable history/data, blanket expiry or unrelated project/global-service changes remains outside that approval. Follow the assigned mutation owner, quiescence checks and conservation invariants. Temporary freezes are phase-specific; read [the dated maintenance/consolidation report](data/investigations/storage-consolidation-20261014/README.md) and its owner's release receipt, rather than inheriting a permanent refs/index prohibition.
- Historical GitAI namespaces are preserved opaquely with a manual restoration gate. Before checking out or resetting to a conserved historical context, follow [its exact restoration entry](data/archives/gitai-current-preservation-20261014/README.md) and rehydrate the required namespace at its original path without overwriting an existing one. Local conservation does not establish offsite backup; the dated Drive receipt states actual readback or a blocked transfer.

## Branching and refactoring discipline (2026-12-20)

- **Remote cap (≤ 2 active branches):** Keep `origin` to `main` (always buildable, shippable baseline) plus at most **one** active refactor branch (e.g., `refactor/2d-solver`). Delete the refactor branch immediately once merged or retired.
- **No remote branch sprawl:** Parallel subagent/worktree experiments stay on local temporary branches (or behind default-off switches on the refactor branch). Never push throwaway experiment branches to `origin`; if a temporary remote branch is ever unavoidable, delete it on `origin` immediately upon merge or retirement.
- **Tags for bookmarks, not branches:** Mark pre-refactor baselines, milestones, and handoff snapshots with annotated Git tags (e.g., `2d-pre-refactor-20261220`) instead of leaving archived branches on `origin`.
- **Distill before retiring:** When an abandoned experiment or refactor direction is retired, extract its conclusions and reusable math/code into a canonical index note (see [data/indexes/remote-branch-cleanup-20261220.md](data/indexes/remote-branch-cleanup-20261220.md)) rather than keeping dead remote branches.

## Cloud synchronization

Cloud synchronization uses the existing Drive CURRENT handoff/catalog identities. Record revision, source IDs and hashes for each exchange; never overwrite newer cloud experiments with a local storage snapshot. Update central requirements when user-confirmed changes arrive and surface conflicts explicitly.

## Models (user default, 2026-10-29)

Prefer Luna/Terra for routine local work, summaries and indexes. Use 6.1 Sol only for tasks with clearly high difficulty; do not interrupt an active necessary task merely to change models.
