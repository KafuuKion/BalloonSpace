# Project data index

This is the shared project data entry point. Small current requirements and status live in Git at [PROJECT_STATUS.md](../PROJECT_STATUS.md) and [current requirements](../docs/requirements/confirmed-current.md); this directory contains their evidence and recovery inputs.

| Location | What to find |
|---|---|
| `investigations/<topic>/` | Existing experiments, native validation, provenance, raw results and concise topic summaries. |
| `research/`, `physics/`, `perf/`, `tests/` | Existing domain research, reference inputs, performance and validation evidence. |
| `assets/` | Asset reviews and supporting evidence; product inputs remain in `Resources/` and `balloon-assets/`. |
| `source-candidates/`, `investigations/source-handoff-2026-10-01/` | Unmerged candidate source and source handoff verification. Preserve branch/source identity. |
| `exports/` | Outbound delivery and recovery bundles. Archives and raw deliveries are ignored. |
| `archives/` | [Cold archive and recovery index](archives/README.md). |
| `build-cache/swiftpm/` | Ignored canonical `main`/`dev` caches and temporary task variants with completion ledger. |
| `build-evidence/` | Ignored frozen binary/diagnostic evidence where provenance is incomplete or current rebuild is insufficient. |
| `worktrees/` | Ignored registered independent Git worktrees, indexed by the conservation report. |
| `indexes/` | The compact current lifecycle/duplicate discovery records, with full historical inventories available as verified cold members. |
| `investigations/<topic>/` task packets | Their original task README and receipts; use the existing topic rather than adding a parallel path directly under `data/`. |

The [2026-10-14 consolidation report](investigations/storage-consolidation-20261014/README.md) maps former external/root/agent paths and records disposal boundaries, hashes and limitations. Frozen historical manifests retain the paths that were used then.

The single disposable boundary is project-root `__deprecated/<batch>/`. Nested `data/__deprecated` and `exports/__deprecated` have been conserved in verified cold archives and moved to that boundary. Migration is separate from storage release: original blocks remain until an approved deletion. Worktree recovery and reviewed ordinary-source retirement have completed. The GitAI historical namespaces and all 133 standard documented restore commands have passed full local conservation. Final independent all-archive coverage and Git path integration are recorded in the dated acceptance report. The complete local 133-package correction packet is verified; its Drive publication is blocked by automatic approval and recorded separately. The Donut overall GPU workflow is parent-reserved until explicit closure. Its v1/v2 phase receipts are frozen completed evidence, while the whole topic remains excluded from retirement. Source, current fixtures and useful preserved GPU build values stay available; prior cold preservation remains valid and required continuation inputs are selectively restored. No new cold move follows a short phase completion. The v2 metadata supplement is verified locally; its separate Drive upload is blocked and is not counted as offsite backup.

Future tasks must put outputs in an existing topic or one named investigation, integrate useful source and concise current summaries, then close their temporary cache ledger. Preserve any valuable data and verified restoration instructions before moving originals into `__deprecated/`. It is disposable and provides no recovery guarantee.
