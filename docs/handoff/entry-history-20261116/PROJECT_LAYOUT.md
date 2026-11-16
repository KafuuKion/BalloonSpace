## 2026-11-15 当前本机布局

项目暂停，全部活动检出集中到本主工作树。历史源码、输入条件与结论通过[本轮检索入口](data/investigations/project-cleanup-audit-20261115/preservation/README.md)读取；旧环境和缓存已退役。旧七棵受保护工作树、旧owner预留及本轮已列载体按A-G批准释放，以下相关内容保留形成时的历史语境。当前空间与清空范围见[最终报告](data/investigations/project-cleanup-audit-20261115/FINAL-REPORT.md)。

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
| `build/` | Five explicitly retained raw version/dev/reference Apps. Seventeen older exact signed bundles are cold-preserved under `data/archives/historical-versioned-apps-20261014/`; restore their exact versions before reuse. |
| `data/` | One data discovery entry: [data/README.md](data/README.md). |
| `data/build-cache/swiftpm/` | One ignored cache root. Reusable `main`/`dev` and ledger-controlled temporary `tasks/`; completion closes each temporary variant. |
| `data/worktrees/` | Ignored registered research worktrees, relocated using Git with source and dirty-state conservation. Experimental branches remain independent. |
| `data/exports/` | Existing outbound archives, source recovery bundles and delivery receipts. |
| `data/archives/` | Cold preservation packages plus manifests, verification and restoration instructions: [archive index](data/archives/README.md). |
| `data/investigations/<topic>/` | Topic-owned evidence, experiments and review reports. Existing task topics remain discoverable. |
| `__deprecated/<batch>/` | Disposable at any time: useful data and recovery instructions must already survive elsewhere. Deletion requires the applicable user authorization; no automatic cleanup policy. |
| `.claude/settings.local.json` | Tool configuration only; useful project work is in the shared data organization. |

Build scratch paths are absolute when scripts invoke SwiftPM. Relocated build databases may still contain their historical absolute input paths; those files are frozen provenance. Do not edit binary databases to fabricate a successful rebuild. Rebuild canonical caches through current scripts as needed.

The 2026-10-14 execution ledger, exact paths and conservation receipts are in [the consolidation report](data/investigations/storage-consolidation-20261014/README.md). Historical references to `exports/`, root `.build*`, `.claude/worktrees/` and `BalloonSpace-data` resolve through that ledger. Current scripts and entry documents use the new paths; frozen evidence retains the path that was actually used.

Existing recovery archives outside the project remain at their documented project-owned locations where earlier reports prohibit moving their control sets. Follow [temporary recovery](data/archives/temporary-recovery-2026-10-05/README.md) and [GitAI preservation](data/archives/git-ai-fixed19-preservation-2026-10-05/README.md); neither establishes that all historical GitAI state or worktree metadata is deletable. The native history, administrative records and all unique dirty/untracked values are conserved. Twenty-six ordinary historical working directories have been retired after actual reconstruction tests; seven managed originals remain protected for their supported manager release.

Project Git/GitAI historical object organization now has [explicit conditional user approval](data/investigations/storage-consolidation-20261014/root/user-git-maintenance-approval.json): verify valuable-data conservation and preserve action traceability. Conserving maintenance is not generally awaiting another approval; destructive history/data loss remains outside this scope. Any temporary refs/index freeze belongs to a dated owner phase; its current status and release come from the consolidation report and native maintenance receipt, not a permanent layout rule.

For native handoffs, the authoritative main checkout is this project root and its main SwiftPM scratch is `data/build-cache/swiftpm/main/`. [The exact worktree path map](data/investigations/storage-consolidation-20261014/git/worktree-relocation-map.json) records branch/source destinations; its relocation journal, not the map alone, records execution. Experimental App validation must choose its intended branch/source/profile explicitly, rather than assuming the historical 60999dd product baseline. Lock status is dated in the owner's receipt; completing migration does not create a permanent filesystem or Git freeze. The historical empty September14 `maintenance.lock` is preserved provenance, not a lock created by this consolidation.

Use `python3 scripts/dev/storage_check.py` at task completion. Archive Python restoration entrypoints receive bounded syntax checks; recovery commands and metadata ownership conditions are separately tested in the dated standalone restore report. It reports root cache/output proliferation, staged large files, current broken links, manifest duplication, archive discoverability, bounded GitAI footprint and storage pressure without deleting anything. SwiftPM 4 GiB and GitAI 1 GiB are configurable review ceilings; complete scans and a 10 GiB free-space floor are required in normal work. No root forwarding symlinks are part of the target layout.

## Current document source map

`docs/requirements/document-sources.json` records cloud r75 identities, source hashes, native materialization status and the small cloud-documents reconciliation. The exact native/cloud document packages, safe restore instructions and import receipt are under `data/investigations/current-document-handoff-20261014/` and `data/investigations/storage-consolidation-20261014/cloud/current-document-handoff-20261014/`. Cloud-relative work paths are provenance only; use the verified Drive IDs or native paths recorded in the source map.
