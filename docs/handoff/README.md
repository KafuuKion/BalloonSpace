# docs/handoff 目录说明（2026-12-07）

本目录大部分是 2026-09 至 2026-11 各 agent（Astra、Cursor、Codex、Claude、Fable 等）的交接与设计记录。它们是来源证据，**不是现行指令**。文中「当前」「下一步」「可以提交/推送」都只表示写成时的状态。

## 现行的只有这些

| 文件 | 作用 |
|---|---|
| [takeover-guide.md](takeover-guide.md) | 2D 接续线的接手指引：硬规则、命令、流程、逐项建议 |
| [threads/](threads/) | 各工作线程的接手说明 |
| [2d-progress-log-20261202-20261207.md](2d-progress-log-20261202-20261207.md) | 2D 接续线 2026-12-02 至 12-07 的逐条记录（只按时间搜，不要整篇读） |
| [entry-history-20261116/](entry-history-20261116/HISTORY.md)、[entry-history-20261207/](entry-history-20261207/HISTORY.md) | 入口文件整理前的原字节副本 |

现行入口顺序：[AGENTS.md](../../AGENTS.md) → [PROJECT_STATUS.md](../../PROJECT_STATUS.md) → [HANDOFF-PROGRESS.md](../../HANDOFF-PROGRESS.md) → [takeover-guide.md](takeover-guide.md)。

## 历史文件（按来源分组，2026-12-07 审计）

除上表外共 111 个文件，约 1.7 MB。每个文件至少被一处索引（`data/indexes/*`）、源码注释或冻结档案引用，所以都留在原处，不移动。

| 分组 | 文件数 | 谁还引用 |
|---|---|---|
| `v2-*` 设计（09-21 至 09-30） | 24 | `Sources/BalloonWorld2/*.swift` 注释、索引 |
| `claude-*`（09-19 至 09-23） | 8 | data-lifecycle.json |
| `svg-*`（10-01/02） | 12 | experiment-history |
| 2026-09 杂项 | 14 | 索引；`UnifiedRows.swift` 引 solver-principles |
| 2026-10-01/02 杂项 | 26 | data-lifecycle.json |
| 2026-10-05 至 10-14 | 4 | confirmed-current.md、document-sources.json |
| 2026-11 | 4 | 哈希回执 |
| astra、fable、cursor、codex、agent-startup/session、Q65 | 17 | 决策出处、索引、冻结档案 |
| central-status-snapshots-20261015 | 2 | requirements 文档（该目录不全，见下） |

## 读起来像现行指令、但不要照做的文件

| 文件 | 为什么不要照做 |
|---|---|
| root-startup-2026-10-01-current.md | 文件名带 current，内容是当时「继续等待集成」 |
| agent-startup-2026-09-28.md | 「交给下一个 agent」「不推送」「可以提交」等是当时的规则；现行推送规则见 takeover-guide 第 2 节 |
| pause-checkpoint-2026-09-30.md | 「等用户通知恢复、不开新任务」是 09-30 的暂停 |
| source-export-and-private-push-2026-10-01.md | 当时的自主私有推送授权；现行只推 `claude/2d-continuation` 及其旁支 |
| project-memory-2026-09-19.md | 当时的编排规则（每次派发指定模型、不 fork）；现行调度见 confirmed-current.md 顶部补记 |
| codex-v2-high-difficulty-live-2026-09-27.md、claude-v2-progress-2026-09-23.md | 都说「以 PROJECT_STATUS.md 顶部为准」，而那里的内容早已不同；当时内容见 entry-history-20261116/PROJECT_STATUS.md |
| cursor-world2-real-app-debug-2026-09-27.md、fable-orchestrator-rehaul-2026-09-19.md、external-platform-work-package-2026-10-01.md、claude-opus-*/fable-* 任务包 | 给当时某个 agent 的任务提示；cursor 那份要求先读的 CLAUDE.md 已不存在 |
| release-1.2.1-testing-2026-09-19.md、menu-bar-user-troubleshooting-guide-2026-10-01.md | 旧版本的用户测试与排障说明 |

已自带「已取代」标记的：cursor-contingency、cursor-startup、solver-principles、solver-strategy-review、release-scope-audit、astra-session-delta、workspace-consolidation、svg-standard-boundary-next-stage。

## 被引用但仓库里没有的文件

下列目标从未进入任何 Git 提交（`git log --all -- <路径>` 为空），也不在忽略规则里，多半只在原 Mac 本地：

- `central-status-snapshots-20261015/README.md`、`central-status-snapshots-20261015/project-completion-status-through-r3h.md`。引用方是 docs/requirements/project-completion-status.md、visual-asset-baseline-2026-10-17.md、visual-asset-recovery-index-2026-10-17.json。
- `2d-restore-window-v3-2026-11-02.md`、`window-input-fix-2026-11-03.md`、`window-hold-pointer-2026-11-03.md`、`shape-performance-2026-11-03.md`。引用方是 data/indexes/experiment-history.md 与 data-lifecycle.json。
- 冻结文件内部的悬空引用（不改原文）：
  - `PROJECT_STATUS-pre-current-…T0003.md` 引 `PROJECT_STATUS-r163-immutable.md`。
  - `fable-single-ball-batch` 引 `astra-single-ball-response-2-2026-09-20.md`，应为现存的 `-2026-09-21`。
