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
- 结果 4 的方向（用户第二条回复）：方案 d（求解器层限制单帧压入深度）如果能同时解决数个问题，可直接做。用户另提一个想法要求评估：单球因挤压被拒时，退回上一个可用帧再触发退避。要回答两点：这能否解决大部分计算死胡同；会不会造成过多退避。评估要结合目前测试里最容易出错的情况。允许上屏测试。可直接用多个 subagent（Ultracode）。
- 「退回上一帧再退避」改的是保护语义（原来整个世界停），评估结论报给用户之前不并入产品源。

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
| `data/test-data/untracked/h1-continuation-20261030/harness/` | H1 无头复现（约 50 KB）：`flow/` 为 539 检查点起的 1800 步长流，`cover/` 为四种覆盖场景；`run.sh` 自动从上面的 hotfix zip 取检查点 | 忽略目录，本地保留 |
| `data/test-data/untracked/liquid-unified-bulk-app-20261029/recovery/17029.json` | 复现用设置（用户实际设置快照） | 忽略目录，本地保留 |
| `data/worktrees/svg-next-native-20261028/packaging/liquid/runtime-seed/recorded-obstacles.json` 与同目录 `state/custom-shape-authoring/candidates/007775ae-…/revisions/a114507c-…/generated.balloonmesh` | 复现用窗口障碍与自定义形状网格（检查点里 id 6 的原资产） | worktree 内，勿随 worktree 整体清掉 |
| `data/test-data/untracked/h1-continuation-20261030/repro-logs/` | partial80、sweep 停世界日志，含完整 `r141-mixed-first-refusal` JSON | 忽略目录，本地保留 |
| `data/test-data/untracked/h1-continuation-20261030/eval-rollback/` | 「退回上一帧再退避」与方案 d 评估：a1 回退原型、a2 历史拒绝分类、a3 求解器根因、a4 密集场景压力、v 复核，各含 README | 忽略目录，本地保留 |
| `data/worktrees/h1-solver-d-20261030/`、`data/build-cache/swiftpm/tasks/h1-solver-d-20261030/` | a3 插桩用独立 worktree（detached ba026a827）与构建缓存（台账 active） | 忽略，方案 d 定案后按台账清 |

## 计划
- 阶段 0：可构建基线（恢复 build-profile，SwiftPM release 构建 Core/MeshKit/World2/App）。
- 阶段 1：H1 稳定性。539 检查点回放加 1800 步长流；在 HEAD 复核 Donut 非正面积停世界、Notes–Bunny 10.7 mm 穿入、耳根硬折、late 零步锁、覆盖卡顿；找共同根因。逐球局部/刚性回退替代停世界属保护语义变化，采用前先报用户。覆盖卡顿按用户解法直接退避。
- 阶段 2：worktree 并行轨（`data/worktrees/`）A：H3 ⌘拉扯与触控板压力；B：性能与可见帧率；C：H2 多屏。随后 H5、M1、M2。H4 待全部 2D 完成。
- 阶段 3：集成，`./build/` 新 .app，安全启动退出，校验状态 hash，回报。

## 当前状态
- 阶段 0 完成：SwiftPM release 全部产品可构建（尚未组装 .app）。
- 覆盖退避按用户解法改完并验证（见结果 3）。
- H1 找到两条可稳定复现的停世界（见结果 4）。用户已回复方向（见「用户本轮决定」末两条）。
- 进行中：多 agent 评估「退回上一帧再退避」与方案 d（workflow `wf_b0bcb0d5-6f4`）。a1 回退原型与代价 → a4 密集场景压力 → v 复核；并行 a2 历史拒绝分类、a3 求解器根因与方案 d。只用无头复现与独立 worktree，不改主工作树产品源。产出在 `eval-rollback/` 各子目录 README。
- a1 于 17:07 因 API 流中断退出，未写产出；a4 因此自建了回退包装器并完成压力测试。a1 已单独重开（brief 在 job tmp `a1/BRIEF.md`），只补 a4 未覆盖的部分：回退代价拆分与更便宜的回退路径、回退瞬间的画面跳动、变体、1800 流一致性、App 集成约束。

## 下一步
1. 汇总评估，回报用户：退回加退避能覆盖哪些已知失败、退避频率、代价。方案 d 若判定能同时解决数个问题就直接实施。
2. 其余 H1 项（Donut 非正面积、Notes–Bunny 10.7 mm、耳根硬折、late 零步锁）补复现场景，核对是否同一根因。
3. 阶段 2 并行轨。

## 结果记录
1. **构建（阶段 0）**：`xcrun swift build -c release --disable-sandbox --scratch-path data/build-cache/swiftpm/tasks/h1-continuation-20261030 -j 4 --product BalloonSpace -Xswiftc -enable-testing`。必须带 `-enable-testing`：App 里 `PressureDepthMapping.swift` 用 `@testable import BalloonCore`，不带就报「module 'BalloonCore' was not compiled for testing」。全量约 500 s，改 PhysicsWorld 后增量约 290 s。
2. **H1 长流（HEAD f31a21983）**：539→1800 步通过（握 Heart、两次拖绳、改尺寸、删加 Heart/Round/Bunny、移动窗口、握 Bunny），无拒绝。无同层活体穿透；Notes、Bunny 全程在后层，**这条流没有覆盖到 Notes–Bunny 10.7 mm 场景**。小发现：自定义形状 id 6 贴地时 422 个采样帧里有 5 帧出现约 1 mm 局部自交（顶点 27–36 附近）。
3. **覆盖退避（用户解法「被覆盖住直接退避，不反复计算」）**：
   - 原逻辑：遮盖比 ≥「退避遮盖阈值」（设置页滑块，默认 90%）后，还要挤压量过阈值，或在数值路径上判定预算内没有局部出口，二者之一成立才算遮盖；走挤压那条还要再攒 0.6 s。
   - 改为：遮盖比 ≥ 阈值即在本帧子步之前换层，不看挤压量、不试局部出口、不等驻留期。同时拥挤又被盖住时记为「遮盖」，按遮盖比与滞回放回，避免拥挤一解除就回普通层、下一帧又退、并重抽前后层。拥挤与压扁的驻留期、全局/逐球开关、pin 例外、前后概率、返回滞回不变。删除不再使用的 `hasLocalCoveredExit` 与 `numericalWindowRecoveryStalled`。位置 `Sources/BalloonCore/PhysicsWorld.swift` 的 `applyCrowdingRetreat`（产品编译分支）。
   - 验证：覆盖场景 `full`（窗口突然盖住 id 4、id 6）与 `top`（盖住上半，合并区域后遮盖比 1.0）均在出现那一帧退避，覆盖期间帧耗时中位 13.6–13.7 ms，与覆盖前相同（同负载对比；本机 load 8.8，个别轮次整体偏慢不计）。1800 步长流与改动前 422 个采样帧逐点比对完全一致（最大点差 0.0，层级、绳索相同）。
   - 说明：产品路径上，盖满且预算内无出口的情况在 10-25 已直接退避。按几何推算，≥90% 遮盖时出口距离至少约为球宽的九成，远超每帧 0.04 m 预算；改动前的二进制在 `full` 场景也是第一帧退避。所以这次在产品路径上的行为变化很小，用户实际看到的卡顿更可能来自下面结果 4。
4. **H1 停世界复现（与本次改动无关：两种场景里普通层球遮盖比都低于 0.9，不进改动分支）**：
   - `partial80`：普通层窗口突然盖住 Treble（id 4）包围盒的 82.8%，球没有出路（右侧是 id 6 和屏幕边）。13 帧内面积亏空到 0.922（挤压量读数 0.000），第 573 步 `reference_current_endpoint_holeOutsideOuter`。
   - `sweep`：窗口以 0.6 m/s 横扫，把 id 4 推向 id 6 与屏幕边。挤压量 0.29→0.59、亏空 0.67，在挤压退避 0.16 s 驻留期满之前，第 610 步 `reference_current_endpoint_wrongWinding`。
   - App 里任何一步抛错都走 `fail()`，`paused = true`（`R141OwnedAppRuntime.swift:1813`），整个世界停住，用户看到的是冻结或严重卡顿。
   - 复现：`bash data/test-data/untracked/h1-continuation-20261030/harness/build-harness.sh <harness>/cover/main.swift <out>`，再 `COVER_MODE=partial80 bash <harness>/run.sh <out> <log>`。
