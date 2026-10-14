# Project data index

This is the shared project data entry point. Small current requirements and status live in Git at [PROJECT_STATUS.md](../PROJECT_STATUS.md) and [current requirements](../docs/requirements/confirmed-current.md); this directory contains their evidence and recovery inputs.

| Location | What to find |
|---|---|
| `investigations/<topic>/` | Existing experiments, native validation, provenance, raw results and concise topic summaries. |
| `research/`, `physics/`, `perf/`, `tests/` | Existing domain research, reference inputs, performance and validation evidence. |
| `assets/` | Asset reviews and supporting evidence; product inputs remain in `Resources/` and `balloon-assets/`. |
| `source-candidates/`, `source-handoff-2026-10-01/` | Unmerged candidate source and source handoff verification. Preserve branch/source identity. |
| `exports/` | Outbound delivery and recovery bundles. Archives and raw deliveries are ignored. |
| `archives/` | [Cold archive and recovery index](archives/README.md). |
| `build-cache/swiftpm/` | Ignored canonical `main`/`dev` caches and temporary task variants with completion ledger. |
| `build-evidence/` | Ignored frozen binary/diagnostic evidence where provenance is incomplete or current rebuild is insufficient. |
| `worktrees/` | Ignored registered independent Git worktrees, indexed by the conservation report. |
| `indexes/` | Existing compact copy/verification receipts, retained as provenance rather than a competing status document. |
| Existing date/topic directories | Their original task README and receipts; use topic search instead of duplicating their data elsewhere. |

The [2026-10-14 consolidation report](investigations/storage-consolidation-20261014/README.md) maps former external/root/agent paths and records disposal boundaries, hashes and limitations. Frozen historical manifests retain the paths that were used then.

Future tasks must put outputs in an existing topic or one named investigation, integrate useful source and concise current summaries, then close their temporary cache ledger. Preserve any valuable data and verified restoration instructions before moving originals into `__deprecated/`. It is disposable and provides no recovery guarantee.
