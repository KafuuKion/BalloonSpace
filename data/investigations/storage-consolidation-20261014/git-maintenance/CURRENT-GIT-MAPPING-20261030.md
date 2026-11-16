## 2026-11-16后继入口

以下保留2026-10-30形成时的映射与状态。现行主树已是1.5.17 build43，10月30日两轮与11月15日映射由项目根`python3 -B scripts/dev/history_identity.py <旧ID或ref>`统一连接；历史尝试见[现行查询入口](../../../indexes/experiment-history.md)。原完整映射已保全于[首轮载体](../../project-cleanup-audit-20261115/followup-review/raw/map-20261030.json.xz)和[第二轮载体](../../project-cleanup-audit-20261115/followup-review/raw/map-060601.json.xz)，原SHA和来源见[审计清单](../../project-cleanup-audit-20261115/followup-review/AUDIT-ARTIFACTS.json)。旧ref名称与分支推进按各轮身份分别解析。

# Current Git history mapping — 2026-10-30

User-run transaction reports completed, old store removed. Current HEAD `dd249e94dda60e103bb8ffed643163961dca45b5`; prior `2e929372f0067f2fbe210bafdd84fd3292d93856` maps to it. The [actual mapping](../../external-agent-handover-20261030/git-cleanup-20261030T041459Z/ID-MAPPINGS.json) has SHA256 `c9624815173317cec5c941f52d4ab92d125181639b6abb23287dc0434e1088c5` and records 1,380 commit mappings, 6,777 tree mappings, 223 ref mappings, 1,380 native replace refs and 30 index records. See [verification](../../external-agent-handover-20261030/git-cleanup-20261030T041459Z/VERIFICATION.json), [transaction](../../external-agent-handover-20261030/git-cleanup-20261030T041459Z/TRANSACTION.json), and [recovery instructions](../../external-agent-handover-20261030/git-cleanup-20261030T041459Z/RECOVERY.md). Verification reports 139 data blobs removed, zero remaining approved OIDs, and 87,204 non-target blobs preserved; these are the executor verification results, not a separately repeated full audit. Old data bytes cannot be recovered from ID mappings.

Current `.git` du was 3,681,880 KiB. Nine retained formal Apps were present. Unstaged name/status counts remained M27/D17589, with the same three source-scope name/status entries; this is not a byte-for-byte comparison of user edits. No Git apply or Git write was performed by this session. User IDE/background writer state remains unverified.

## Subsequent approved local cleanup

The approved old bare recipient `data/build-evidence/main-cache-extras/incremental-final-recipient/74262c55adc7.git` was removed after preserving its two ref names and verifying mapped commits in the current object store. See [receipt](approved-cleanup-execution-20261030/approved-248-bare-recipient-receipt-20261030.json). The original bare repository bytes are not claimed recoverable. The user-approved owner-write change for 69 listed directories and subsequent nine-scope cleanup are recorded in the same execution directory. Five registered worktrees remain; their administrative removal requires an authorized Git write.
