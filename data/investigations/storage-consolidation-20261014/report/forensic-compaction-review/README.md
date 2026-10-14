# Forensic compaction census — 2026-10-14

Read-only inventory of the consolidation evidence areas. No source files, proofs, plans, or archives were modified; no compressor, archive creation, restore, move, or deletion was run. Full regular-file paths, sizes, SHA-256 values, duplicate groups, archive-member crosswalk, and the 20 largest files per area are recorded in candidate-inventory.json.

## Coverage

| Area | Regular files | Logical bytes |
|---|---:|---:|
| root | 1,438 | 2,727,965,114 |
| report | 338 | 1,299,951,130 |
| git | 233 | 309,281,444 |
| git-maintenance | 108 | 152,197,009 |
| gitai-maintenance | 51 | 46,559,827 |
| worktree-lifecycle | 652 | 349,094,471 |
| root direct report files | 998 | 2,389,113,396 |
| root nested restoration payloads (excluded) | 440 | 338,851,718 |

## Minimal candidate preservation sets

- coverage-duplicate-raw — 4 files, 1,146,820,766 logical bytes. The JSON inventory has each exact path, size, and SHA-256.
- completed-release-plan-action — 16 files, 1,568,513,311 logical bytes. The JSON inventory has each exact path, size, and SHA-256.
- git-before-after-inventory — 42 files, 304,741,014 logical bytes. The JSON inventory has each exact path, size, and SHA-256.

These are candidates for lossless xz -9 packaging only after relevant owner release. The top-level consolidation README still says overall coverage and duplicate/disposition review is in progress, so the coverage/duplicate group is gated and is not ready to compact. The completed-stage plans match the SHA fields in their closed receipts; action-journal hashes are not directly pinned there, so a new package would need its own full member manifest. Keep sources in place until root separately reviews restoration proof; compression itself grants no deletion permission. Keep canonical summaries, approvals, scripts, completion receipts, and central ledgers live.

The root transaction candidate group includes stages 3, 4, 5, 6, 7, 8, and 9 with an adjacent completion receipt in a closed state. Stage 6 is explicitly resumed, so the original and resume plan/journal belong together. Each large plan SHA matches a hash field in its completion receipt. The completion receipts do not directly hash-pin the action journals; the planned archive manifest must. Small request, summary, and completion receipts stay live. No release-stage plan was found without a closed receipt in this bounded check.

The git group is 21 per-worktree files-before and 21 files-after JSONL snapshots; keep the README, relocation map, journal, prevention review, and concise controls live. No byte-identical duplicates were found among the selected before/after snapshots; their separate hashes and exact sizes are recorded.

The final xz-9 worktree packet already conserves 603 exact current lifecycle files (342,741,195 bytes), matched path by path to its member manifest; packet SHA-256 a6a92e3160ea91aea59e5145a04b7626cd074f78c396c75786d8443bedd4e890, member-manifest SHA-256 c8062376715ed1c14d5a8d8c6573dc6ff4fc558a8cb97cadeec2486045ff0863. This suggests no second archive for those exact bytes. Unmatched current paths are listed separately in JSON. Retirement still requires lifecycle-owner release and root's own batch review.

git-maintenance/ (108 files) and gitai-maintenance/ (51 files) were inventoried and excluded under the active owner boundary. Root restoration payloads are reported separately and excluded. Compiler-output census versions are deferred together pending owner confirmation of canonical version/cross-references.

The existing packet source directories worktree-lifecycle/status-mapping, history, and file-mapping are already absent locally; their full evidence member prefixes remain present in the final packet. No second archive is suggested for them.

The required project storage checker was run. It returned ok=false (exit 1): one error says completed task ledger entry notes-core-timing-20261014 lacks completed_at and disposition. Three warnings report pending data lifecycle at data/exports/curve-native-acceptance-20261013, seven retained worktrees with pending/blocked disposition, and two unindexed archive topics (compiler-census-a2-residual-mixed-20261014 and gitai-current-preservation-20261014). These are recorded for the coordinator; this census did not alter those paths.

This report contains no storage-savings estimate and does not authorize deletion.
