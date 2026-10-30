# 外部高难续做进展（2026-10-30 起）

本文件是本轮外部 agent 的进展记录，按 `handover/external-agent-guidance-20261030/docs/PROGRESS-AND-RETURN.md` 字段写。额度中断时，原 agent 从「当前状态 / 下一步」接手即可。

## 用户本轮决定（2026-10-30 原话要点）
- 清理工作先完整 commit 一次再开工：已做，见下方基线。
- 工作推进必要的文件在记录中列出，避免后续 agent 再次清理：见「勿清理清单」。
- 独立 worktree 保持存储干净，低价值文件不进已追踪目录。
- 新提交直接到当前分支，不单独拆分（拆分会产生重复文件和清理成本）。没有其他 agent 并行。
- 额度：本 agent 无法自查。用户可能在无工具运行时中断输出、通知安全收尾。因此每完成一个可验证步骤就提交检查点，并更新本文件。
- 长期未解问题之间优先级无明显差异。
- 「被窗口覆盖时严重卡顿」：用户已给出解法，即被覆盖就直接触发退避，不反复计算。先前 agent 未反馈也未解决，本轮需明确实现并回报。

## 基线
- 分支 `codex/v2-c2-g-integration-2026-09-27`，开工前 HEAD `dd249e94d`。
- `a154f600e` Record approved storage cleanup and handover guidance baseline：提交已批准的清理删除（17,594 D）、28 M、139 个小文件新增（约 1.9 MB：需求与指引、scripts/dev 新脚本、归档 README/恢复脚本、git 清理映射与收据）。大载体 zip、重复的 apply 目录、取证清单经 `handover/.gitignore` 留在本地不追踪。
- 未提交、刻意保留：`.swiftpm/`、`data/investigations/` 下旧载荷（约 19.5k 文件 / 1.09 GB，多为 10-29 前），未动。
- `CLAUDE.md` 由清理方删除（原内容只是指向 AGENTS.md），随基线提交。

## 勿清理清单（工作推进必要）
| 路径 | 用途 | 追踪 |
|---|---|---|
| `packaging/liquid/build-profile.json` | Package.swift 读取的源列表与 defines；缺失则无法构建。从 config v2 补件恢复（15,341 B，sha256 前缀 e2b153121c82） | 追踪 |
| `handover/build-config-supplement/`、`handover/BalloonSpace-build-config-supplement-v2-20261030.zip` | build-profile 的来源与重建说明 | 追踪 |
| `data/build-evidence/r16-material-union-20261029/external-handoff/BalloonSpace-rigid-retirement-hotfix-20261030.zip` | H1 复现：539 检查点、tail-main.swift 无头尾流、基线/修复日志 | 忽略目录，本地保留 |
| `data/build-evidence/r16-material-union-20261029/*.md` | 1.5.12 build 38 构建与诊断交接 | 忽略目录，本地保留 |
| `data/build-cache/swiftpm/tasks/h1-continuation-20261030/` | 本轮 SwiftPM 构建缓存（台账 `task-variants.json` 中 active） | 忽略，任务结束后按台账清 |
| `data/tmp/test-data/r16-union-20261029/hotfix/` | 1.5.12 原生 swiftc argv，SwiftPM 路径验证前作参考 | 忽略，SwiftPM 构建验证后可清 |
| `build/` 下九个正式 App、用户状态（settings / checkpoint） | 用户指定保护 | 不动 |
| `Tests/`、`scripts/` 引用的 rehaul-2026-09 夹具（ssf-q67 资产、phase3-product-integration） | 已随批准清理删除；Package.swift 无测试目标，当前构建不需要。恢复测试目标时从 `dd249e94d` 取回 | git 历史 |

## 计划
- 阶段 0：可构建基线（恢复 build-profile，SwiftPM release 构建 Core/MeshKit/World2/App）。
- 阶段 1：H1 稳定性。539 检查点回放加 1800 步长流；在 HEAD 复核 Donut 非正面积停世界、Notes–Bunny 10.7 mm 穿入、耳根硬折、late 零步锁、覆盖卡顿；找共同根因。逐球局部/刚性回退替代停世界属保护语义变化，采用前先报用户。覆盖卡顿按用户解法直接退避。
- 阶段 2：worktree 并行轨（`data/worktrees/`）A：H3 ⌘拉扯与触控板压力；B：性能与可见帧率；C：H2 多屏。随后 H5、M1、M2。H4 待全部 2D 完成。
- 阶段 3：集成，`./build/` 新 .app，安全启动退出，校验状态 hash，回报。

## 当前状态
- 阶段 0 进行中：SwiftPM release 构建已启动（scratch 为上述任务缓存）。

## 下一步
1. 构建完成后修错并记录结果。
2. H1：解出 hotfix zip 到系统 tmp，跑 tail-main.swift 回放；复核覆盖退避代码路径。

## 结果记录
（按步骤追加：命令、输入、输出位置、完成/失败/未验证分开。）
