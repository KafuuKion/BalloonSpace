# Cold archives and recovery index

Use each topic recovery entry and its pinned hashes. An archive is not deletion permission. Original frozen manifests retain provenance; current migrated locations are recorded in [the consolidation ledger](../investigations/storage-consolidation-20261014/README.md).

| Topic | Recovery entry and scope |
|---|---|
| `behavior-prototype` | [README.md](behavior-prototype/README.md) |
| `build-diagnostics-20261014` | [README.md](build-diagnostics-20261014/README.md) |
| `cold-storage-2026-10-05-01` | [RESTORE-HERE.md](cold-storage-2026-10-05-01/RESTORE-HERE.md) |
| `cold-storage-2026-10-05-02` | [RESTORE-HERE.md](cold-storage-2026-10-05-02/RESTORE-HERE.md) |
| `cold-storage-2026-10-05-03` | [RESTORE-HERE.md](cold-storage-2026-10-05-03/RESTORE-HERE.md) |
| `git-ai-fixed19-preservation-2026-10-05` | [README.md](git-ai-fixed19-preservation-2026-10-05/README.md) |
| `startup-prompts-2026-09` | [README.md](startup-prompts-2026-09/README.md) |
| `temporary-recovery-2026-10-05` | [README.md](temporary-recovery-2026-10-05/README.md) |
| `unified-single-ball` | [README.md](unified-single-ball/README.md) |
| `workflow-scripts-202609` | [README.md](workflow-scripts-202609/README.md) |

Historical central chronology: [project status](project-status-through-20261013.md) and [project map](project-map-through-20261013.md). Existing archived source topics include behavior-prototype, unified-single-ball and startup-prompts-2026-09.

Verified new xz -9 archives have `source-manifest.json`, `verification.json` and `SHA256SUMS`; verification includes full member hashes and actual extraction into a fresh directory. Useful recovery data always remains outside `__deprecated/`. Existing temporary recovery and GitAI preservation packages outside the project remain at the locations specified in their original indexes.

New verified source inventories: [workflow source-manifest.json](workflow-scripts-202609/source-manifest.json) and [diagnostic source-manifest.json](build-diagnostics-20261014/source-manifest.json).

Current 2026-10-14 Git audit metadata: [conservation and recovery guidance](../investigations/storage-consolidation-20261014/git-maintenance/README.md), [verified metadata archive receipt](../investigations/storage-consolidation-20261014/git-maintenance/final-evidence-archive.json), and [complete member inventory](../investigations/storage-consolidation-20261014/git-maintenance/final-evidence-member-inventory.json). This packet preserves audit metadata, not native object payloads; the installed and isolated native packs remain protected project data. GitAI COW controls and recovery are indexed in [the GitAI handoff](../investigations/storage-consolidation-20261014/gitai-maintenance/README.md).
