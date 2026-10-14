# BalloonSpace project workflow

Start with [PROJECT_STATUS.md](PROJECT_STATUS.md), [current requirements](docs/requirements/confirmed-current.md), [constraints](docs/requirements/constraints.md), and [PROJECT_LAYOUT.md](PROJECT_LAYOUT.md). The status distinguishes local integrated code, cloud experiments, bounded test evidence and open acceptance gates. Historical handoffs remain provenance; they do not restart superseded work.

Use [docs/development-guide.md](docs/development-guide.md) for engineering conventions. Respect current user instructions over historical task envelopes. Preserve other owners' dirty work; assign one mutation owner per file set. Do not change product priorities while organizing storage.

All project data belongs under `data/`; follow [data/README.md](data/README.md). Use `data/build-cache/swiftpm/main` or `dev` through project build scripts. Isolated task caches belong under `data/build-cache/swiftpm/tasks/<task-slug>` with a task-variants ledger entry. Do not create root `.build-*`, root task-output directories, agent-specific data silos or another external data root. Registered Git worktrees belong under ignored `data/worktrees/` and require supported Git lifecycle operations.

At task completion:

1. Integrate useful source and concise current documentation into canonical locations. Record actual integration, tests, source identity and remaining gates; do not promote a fixture pass to release acceptance.
2. Index evidence and recovery inputs in the existing topic directory. Preserve original receipts, hashes and source provenance. Large binaries/raw evidence/archives stay ignored; small canonical docs and scripts stay in Git.
3. Close temporary cache ledger entries and record disposition. Move only verified reproducible or redundant payloads into a new exact `__deprecated/<batch>/` boundary. Valuable data and restoration instructions must already survive outside that disposable directory.
4. Run `python3 scripts/dev/storage_check.py` and include its findings in the handoff. The checker performs no cleanup or Git maintenance. Maintain at least 10 GiB free during local work.

An overall parent workflow reservation survives individual phase completion. A phase `COMPLETED.json` does not release the whole topic when its parent guard remains active. Keep current source, fixtures and useful build values available between short phases; retire them only after the owner explicitly closes that overall reservation. Coordination must name disjoint mutation sets for any continuation and restoration work.

The user's [2026-10-14 project Git/GitAI maintenance approval](data/investigations/storage-consolidation-20261014/root/user-git-maintenance-approval.json) authorizes historical object organization when valuable data is verified conserved and each action is traceable. Fully conserving maintenance within that scope does not require repeated approval. Loss of valuable history/data, blanket expiry or unrelated project/global-service changes remains outside that approval. Follow the assigned mutation owner, quiescence checks and conservation invariants. Temporary freezes are phase-specific; read [the dated maintenance/consolidation report](data/investigations/storage-consolidation-20261014/README.md) and its owner's release receipt, rather than inheriting a permanent refs/index prohibition.

Moves do not free disk blocks. Cold preservation uses `xz -9`, inventory/hash verification and a full restoration test before original retirement. Keep historical references intact in frozen evidence and resolve them through the migration ledger; update live invocation paths. Transitional symlinks require an explicit purpose and removal condition.

Storage checks use review ceilings of 4 GiB for SwiftPM caches and 1 GiB for local GitAI logs. These are warnings for an owner review, with no automatic expiry or deletion. Incomplete scans fail. Large generated outputs, cold carriers and full forensic inventories stay ignored and indexed; retain concise useful source, summaries and restoration entry points in Git.

Historical GitAI namespaces are preserved opaquely with a manual restoration gate. Before checking out or resetting to a conserved historical context, follow [its exact restoration entry](data/archives/gitai-current-preservation-20261014/README.md) and rehydrate the required namespace at its original path without overwriting an existing one. Local conservation does not establish offsite backup; the dated Drive receipt states actual readback or a blocked transfer.

Cloud synchronization uses the existing Drive CURRENT handoff/catalog identities. Record revision, source IDs and hashes for each exchange; never overwrite newer cloud experiments with a local storage snapshot. Update central requirements when user-confirmed changes arrive and surface conflicts explicitly.
