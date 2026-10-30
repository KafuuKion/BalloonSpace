# BalloonSpace project workflow

Start with [PROJECT_STATUS.md](PROJECT_STATUS.md), [current requirements](docs/requirements/confirmed-current.md), [constraints](docs/requirements/constraints.md), and [PROJECT_LAYOUT.md](PROJECT_LAYOUT.md). The status distinguishes local integrated code, cloud experiments, bounded test evidence and open acceptance gates. Historical handoffs remain provenance; they do not restart superseded work.

Read [persistent user principles and requirements](docs/requirements/user-guidance-20261030/README.md) for the project-resident user guidance and source precedence.

Use [docs/development-guide.md](docs/development-guide.md) for engineering conventions. Respect current user instructions over historical task envelopes. Preserve other owners' dirty work; assign one mutation owner per file set. Do not change product priorities while organizing storage.

All project data belongs under `data/`; follow [data/README.md](data/README.md). Use `data/build-cache/swiftpm/main` or `dev` through project build scripts. Isolated task caches belong under `data/build-cache/swiftpm/tasks/<task-slug>` with a task-variants ledger entry. Do not create root `.build-*`, root task-output directories, agent-specific data silos or another external data root. Registered Git worktrees belong under ignored `data/worktrees/` and require supported Git lifecycle operations.

At every session close, actively settle the newly produced or newly released data in the assigned scope; do not defer this work to a later full audit.

1. Place useful source, documentation, evidence and recovery inputs in the existing canonical topic directory. Record what was integrated, its source identity and remaining acceptance gates; do not turn a fixture pass into release acceptance.
2. Classify each new or changed payload by owner/activity, uniqueness/value, reproducibility and recovery source. Preserve unique or still valuable content before retiring any duplicate or cache.
3. Keep source and large raw data separate: concise source/scripts/docs belong in Git; large binaries, cold carriers and forensic inventories stay ignored, indexed and linked from the existing topic/archive indexes.
4. For valuable cold data, use `xz -9` only when space and expected benefit justify it; never recompress an existing verified `.xz` without a specific reason. Verify the carrier, member hashes/metadata and an independent restore before retiring the source.
5. Update live invocation paths, migration maps and the existing lifecycle/recovery indexes. Frozen receipts keep their original bytes and old path strings; explain old-to-current mappings in the current index.
6. For stopped project data, verified recoverable redundant files may be cleaned without another approval when an exact normal recovery source is preserved and current work is protected. A no-clobber move to `__deprecated/<batch>/` is also available and does not free blocks. Reproducibility alone is not proof that original bytes can be recovered. For deletion of genuinely unneeded, unrecoverable data or Git history, list exact objects, reasons, impact and irrecoverability in a small review batch and obtain user approval before execution. Never bypass read-only boundaries or permissions; do not empty Trash or destroy a sole copy under the recoverable-cleanup rule.
7. Record exact retained and technically clearable paths, logical bytes moved, allocated bytes, archive-carrier bytes, and actual free space before/after. A same-volume move is 0 B physical reclamation; do not equate path sizes with deduplicated or physically reclaimable space.
8. Close out incrementally from the existing inventory and last receipt: compare only newly created, changed or newly released paths; use metadata first, hash only changed/new payloads, and repeat archive restore only for a new or changed carrier. Reuse prior manifests when source identity is unchanged instead of rereading or hashing stable trees. Run `python3 scripts/dev/storage_check.py` at an explicit milestone/final acceptance and include its findings. Keep at least 10 GiB free throughout local work.

An overall parent workflow reservation survives individual phase completion. A phase `COMPLETED.json` does not release the whole topic when its parent guard remains active. Keep current source, fixtures and useful build values available between short phases; retire them only after the owner explicitly closes that overall reservation. Coordination must name disjoint mutation sets for any continuation and restoration work.

The user's [2026-10-14 project Git/GitAI maintenance approval](data/investigations/storage-consolidation-20261014/root/user-git-maintenance-approval.json) authorizes historical object organization when valuable data is verified conserved and each action is traceable. Fully conserving maintenance within that scope does not require repeated approval. Loss of valuable history/data, blanket expiry or unrelated project/global-service changes remains outside that approval. Follow the assigned mutation owner, quiescence checks and conservation invariants. Temporary freezes are phase-specific; read [the dated maintenance/consolidation report](data/investigations/storage-consolidation-20261014/README.md) and its owner's release receipt, rather than inheriting a permanent refs/index prohibition.

Moves do not free disk blocks. Cold preservation uses `xz -9`, inventory/hash verification and a full restoration test before original retirement. Keep historical references intact in frozen evidence and resolve them through the migration ledger; update live invocation paths. Transitional symlinks require an explicit purpose and removal condition.

Storage checks use review ceilings of 4 GiB for SwiftPM caches and 1 GiB for local GitAI logs. These are warnings for an owner review, with no automatic expiry or deletion. Incomplete scans fail. Large generated outputs, cold carriers and full forensic inventories stay ignored and indexed; retain concise useful source, summaries and restoration entry points in Git.

Historical GitAI namespaces are preserved opaquely with a manual restoration gate. Before checking out or resetting to a conserved historical context, follow [its exact restoration entry](data/archives/gitai-current-preservation-20261014/README.md) and rehydrate the required namespace at its original path without overwriting an existing one. Local conservation does not establish offsite backup; the dated Drive receipt states actual readback or a blocked transfer.

Cloud synchronization uses the existing Drive CURRENT handoff/catalog identities. Record revision, source IDs and hashes for each exchange; never overwrite newer cloud experiments with a local storage snapshot. Update central requirements when user-confirmed changes arrive and surface conflicts explicitly.

## Latest test-data and local-model defaults (2026-10-29)

**Latest user override:** New test data defaults to the system/execution environment temporary directory (tmp). Only higher-value data belongs in project-local untracked test-data; promote to tracked only after writing and confirming extremely high value. Existing project-local test data remains a cleanup priority.


Test data defaults to `data/tmp/test-data/<task>`. Higher-value test data goes to ignored `data/test-data/untracked/<task>`. Only after writing and confirming extremely high value may it move to `data/test-data/tracked/<task>`, with its reason and source recorded by the promotion helper. Both tmp and untracked test data are high-priority cleanup; currently necessary work stays protected until a recoverable point. Unique checkpoints, source and necessary recovery inputs belong in their durable canonical topic, not generic temporary test output.

Use `scripts/dev/test_output_paths.py`; the repository pre-commit guard rejects staged tmp/untracked payloads and checks promotion provenance. See [test-data policy](data/test-data/README.md). Ignore rules do not untrack historical data. Superseded data cleanup keeps conclusions and data descriptions; unique/unrecoverable data or Git-history removal follows its specific authorized batch. Do not rewrite shared history or remove necessary recovery points as a side effect of ordinary output cleanup.

Prefer Luna/Terra for routine local work, summaries and indexes. Use 6.1 Sol only for tasks with clearly high difficulty; do not interrupt an active necessary task merely to change models.
