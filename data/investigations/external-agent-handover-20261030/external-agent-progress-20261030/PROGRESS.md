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
- 用户看完评估后的决定（2026-10-30 傍晚）：
  - 「可以做成兜底，因为暂停的用户体验代价非常大，需要尽量避免。」退回加退避作为最后兜底，替代整世界暂停，已获批准。
  - 「也需要看下现在算法是否存在过多兜底和补救/修正。」要审一遍现有算法里的兜底、补救与修正层。
  - 「目前 GPT 已将性能问题从完全没法用的状态解决到了接近 60 fps 但未达到的程度，所以请你在探索的过程中也注意性能开销。」探索和设计都要计入每帧开销。按 a1 的测量，每帧存一次检查点（7.2 ms）太贵，不能照搬。
  - 用户清空输入框时误按 Ctrl-C，停掉了重开的 a1，要求恢复。原 agent 无法续接，已按磁盘产出另起一个 agent 接着做。
- 用户看完 a1 结论后（2026-10-30 晚）：「a1接受内存快照。」即采用 Core 帧起点内存快照加回滚，不用 JSON 检查点或备用世界的折中做法。workflow 5 正按此实现。
- 用户另问决策 173 的新窗口斜坡与窗口联合求解是什么（已解释）。随后决定：「取消决策173的斜坡是可接受的，但不一定要走联合求解，可以和拒绝则退避一起做，避免几帧时间推到边缘、摊开气球且难以恢复。……相对于强行让气球被推开，冒着形状失真且难以恢复的风险做这样的高计算量特殊处理，我认为不如直接退避。」即：去掉新窗口斜坡；新窗口深压在球上时在任何接触求解之前直接退避，浅压的当帧全额修正；剩下的拒绝由退回加退避兜底。轨 D（新窗口进联合求解）不做。按此开 workflow 6。
- 用户看完 workflow 4 回报后（2026-10-30 夜）：「你的两个假设都合理。」即新窗口退避的两条假设成立：不能退避的球暂保留旧斜坡；出生斜坡与移动窗口不变。又说：「由于额度消耗快于预期，请你专注于解决高难问题。那些难度稍微低一些的可以仍然留着，你先不做，在你完成后再交给其他agent做。」本 agent 只做 H 项、核心根因及其合入，较易项列入下面「移交清单」，不做。在跑的 workflow 5、6、7 照常跑完。
- 同晚：「cover999: 接受你的建议」。即 `retreatAvoidsOccupiedLayer` 打开时，某一侧概率为 0% 不越过，此时的穿入交给兜底；概率不为 0 时，抽中的层被同伴占着而另一层空着就换层。
- 同晚：「请记得及时清理生成的数据和工作树，以控制空间占用。在一项任务完成，并且有价值的数据已经按照项目约束保全后，工作树本身也可以直接删除。另外，因为额度消耗较快，当前这些subagent/workflow完成后，请转为串行工作，并及时记录进展」。做法：
  - 每个 workflow 结束、有价值的产出（README、patch、日志、脚本）已落盘后，立即删它的 worktree、构建缓存、job tmp 草稿与可重建的二进制，并在台账标 completed。
  - workflow 5、6、7 跑完后一次只做一件事，不再开并行 agent 或 workflow；每完成一个可验证步骤就更新本文件并提交。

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
| `data/worktrees/h1-zerostep-20261030/`、`data/build-cache/swiftpm/tasks/h1-zerostep-20261030/`、`data/test-data/untracked/h1-continuation-20261030/eval-zerostep/`、`eval-solver-d/` | 轨 Z（零步锁）worktree 与缓存；轨 Z、轨 D 产出 | 忽略，合入后按台账清 worktree 与缓存，产出保留 |
| `data/test-data/untracked/h1-continuation-20261030/eval-audit/` | 兜底与修正层审计产出（scout、m1 剖析、m2 触发计数与 `counters.patch`、逐段目录、REPORT、VERIFY） | 忽略，产出保留 |
| `data/test-data/untracked/h1-continuation-20261030/eval-gate2/`、`eval-cover999/` | 轨 G（gate 2 压扁球冻世界）、轨 C（cover7095 第 999 帧拒绝）产出。轨 G 接着用 zerostep worktree。轨 C 重置 solver-d worktree 被权限拒绝，改在 job tmp 的 `c/tree` 自建树；轨 D 已搁置，diff 存为 `eval-solver-d/window-joint.patch` |  忽略，产出保留 |
| `data/worktrees/h1-rollback-20261030/`、`data/build-cache/swiftpm/tasks/h1-rollback-20261030/`、`data/test-data/untracked/h1-continuation-20261030/eval-txn/` | 退回加退避兜底的实现（workflow 5）：worktree（detached 86ee90e47，未提交改动）、构建缓存（台账 active）、产出（inventory、Design、harness、patch、复核） | 忽略；合入后按台账清 worktree 与缓存，产出保留 |
| `data/test-data/untracked/h1-continuation-20261030/eval-pin/`（含 `base-z-plus-gate2-dormant.diff`、`pin.patch`、`full.patch`、`from-job-tmp/`） | workflow 7 产出：方案 a（不合入）与 newton 分解冻结诊断、最小修法的 numpy 重放。zerostep worktree 当前是「Z 加 gate2 开关全关加 pin」，反打 `pin.patch` 即回到基线快照 | 忽略，产出保留；zerostep worktree 与缓存留作 newton 修法的基底 |
| `data/worktrees/h1-newwin-20261030/`、`data/build-cache/swiftpm/tasks/h1-newwin-20261030/`、`data/test-data/untracked/h1-continuation-20261030/eval-newwin/` | 新窗口直接退避替代决策 173 斜坡（workflow 6）：worktree（detached b78b8eaf0，未提交改动）、构建缓存（台账 active）、产出（Design、标定场景与 harness、patch、复核） | 忽略；合入后按台账清 worktree 与缓存，产出保留 |

## 计划
- 阶段 0：可构建基线（恢复 build-profile，SwiftPM release 构建 Core/MeshKit/World2/App）。
- 阶段 1：H1 稳定性。539 检查点回放加 1800 步长流；在 HEAD 复核 Donut 非正面积停世界、Notes–Bunny 10.7 mm 穿入、耳根硬折、late 零步锁、覆盖卡顿；找共同根因。逐球局部/刚性回退替代停世界属保护语义变化，采用前先报用户。覆盖卡顿按用户解法直接退避。
- 阶段 2：worktree 并行轨（`data/worktrees/`）A：H3 ⌘拉扯与触控板压力；B：性能与可见帧率；C：H2 多屏。随后 H5、M1、M2。H4 待全部 2D 完成。
- 阶段 3：集成，`./build/` 新 .app，安全启动退出，校验状态 hash，回报。

## 当前状态
- 阶段 0 完成：SwiftPM release 全部产品可构建（尚未组装 .app）。
- 覆盖退避按用户解法改完并验证（见结果 3）。
- H1 找到两条可稳定复现的停世界（见结果 4）。
- 「退回上一帧再退避」与方案 d 的评估完成（见结果 5），已回报用户。用户批准做成兜底。
- a1 续做已完成（见结果 6、结果 8），实现规格在 `eval-rollback/a1-prototype/README.md` 的 D 节。
- workflow 3（审计，`wf_b588f61b-f9b`）已结束：报告 `eval-audit/REPORT.md`，对抗复核 `eval-audit/VERIFY.md`，见结果 9。报告写入被子 agent 写工具拒绝，由编排者从 journal 原文落盘。
- 进行中（workflow 5，`wf_99374a4e-90f`，上下文在 job tmp `wf5/CONTEXT.md`）：实现退回加退避兜底，worktree `data/worktrees/h1-rollback-20261030`，产出 `eval-txn/`。
  - 三个只读 inventory：world、body、子系统里 stepOwned 会改的状态
  - Core 实现：帧起点内存快照、rollbackRefusedFrame、forceRetreat、恢复策略，加 harness 的逐帧往返一致性、场景矩阵与配对开销
  - App 接线：advance() 的 catch 改为调 Core 恢复，fail() 只作最后手段，加只能无头触发的拒绝夹具
  - 三路对抗复核：漏存状态、场景与性能、App 集成；有阻断问题就修，最多两轮
  - 放回时的同伴重叠检查改的是无拒绝路径，做成默认关的开关，要用户批准
- 进行中（workflow 6，`wf_7237368e-af9`，上下文在 job tmp `wf6/CONTEXT.md`）：按用户决定把决策 173 的新窗口斜坡换成直接退避，worktree `data/worktrees/h1-newwin-20261030`，产出 `eval-newwin/`。
  - 规则：本帧首次见到的同层窗口与可退避球的重叠比（与挤压放回同一量法、同一 18 mm 安全区）超过门限就在 applyCrowdingRetreat 里直接退避，种类同挤压，经 observeRetreated 放回；门限先取放回门限 0.30，用标定数据定。浅压的当帧全额修正。不能退避的球（禁用退避、钉住、被拖、移除中）暂保留旧斜坡；出生斜坡、移动窗口不变。静态开关默认开，关时须与 HEAD 逐帧一致。
  - 并行：实现与构建；「出现」标定场景（目标球 4、6，上、侧、角、内四方向，重叠 0.10–0.75，HEAD 斜坡 0.25 与 0 两档）。之后评估（定门限、A4 矩阵、p80、逐帧一致、配对帧耗时），两路对抗复核，最多两轮修复。
- workflow 2（轨 D、轨 Z）已结束，结论见结果 7。轨 D 搁置不合入。轨 Z 的 gate 1 修复正确，但要等 gate 2 一起合。
- 清理（2026-10-30 夜）：删掉 h1-solver-d、h1-audit-count 的 worktree 与构建缓存（diff 已存为 `window-joint.patch`、`counters.patch`，逐字节核对过），台账标 completed；job tmp 删掉已结束各轨的草稿（5.2 GB→3.1 GB）；`eval-solver-d/bin` 的可重建二进制 79 MB 删掉。留着的是在跑的 workflow 还会用的：job tmp 的 a1、a4、c、g、z、wf2/4/5/6/7，zerostep、rollback、newwin 三个 worktree 与缓存，h1-continuation 缓存（HEAD 基线）。
- workflow 4（`wf_a5161528-bdc`，轨 G、轨 C）已结束，见结果 10。gate 2 没解决；cover999 找到根因，可默认关合入。
- workflow 7（`wf_7ccb5068-e92`）已结束，见结果 11。方案 a 解决不了 gate 2，不合入（patch 保留）。冻世界的两类（钉住、newton 分解）同根：扁球边界在零距离处贴着自己。
- 清理（2026-10-31 凌晨）：job tmp 删掉 wf7、g、z、c（共约 3.2 GB）。删前把其中独有的脚本与笔记（约 460 KB）存进对应 eval 目录的 `from-job-tmp/`；源码树副本与 HEAD 相同，没存。核对过 `eval-pin/full.patch` 与 zerostep worktree 的 diff 逐字节一致。a1、a4 留着（workflow 5 的脚本拿它们当 TMPDIR）。

## 下一步（本 agent，只做高难）
1. 等 workflow 5（兜底）、6（新窗口退避）结论；看 workflow 5 时核对 stepOwned 前置拒绝（不走世界 catch、直接让 App 暂停）有没有被兜底接住。之后串行，不再开并行。
2. 合入：兜底、新窗口退避、cover999.patch（默认关，合入时顺带加上「0% 不越过」的条件）。zero-step.patch 必须和 gate 2 的修复一起合；gate 2 的方向等用户定（结果 11）。几个 patch 都改 PhysicsWorld 退避与求解代码，交互复杂，由本 agent 合。合后跑受影响红控、全量红控与配对帧耗时。
3. newton 分解冻结的最小修法（结果 11）：在 zerostep worktree 先反打 `eval-pin/pin.patch`，回到「Z 加 gate2 开关全关」，再加默认关的开关，跑 sweep1.2 comb-0.6、sweep0.3、dragcorner comb-0.7、multi comb-0.7，数 Z 帧有多少变成移动、有没有变成钉住。
4. 其余 H1 项：Donut 非正面积、Notes–Bunny 10.7 mm 穿入、耳根硬折。先补复现场景（检查点只在 Drive 包里），再找根因。
5. 阶段 2 的高难项：H3（⌘整体固定加局部拉扯、触摸板压力）、H2（多显示器与生命周期）、H5（光照、HDR/EDR、背景模糊）。H4 排在全部 2D 之后。额度紧，按串行做，不再大并行。

## 移交清单（较易，留给其他 agent；本 agent 不做）
- 打开 `retreatAvoidsOccupiedLayer`（cover999，结果 10）。口径用户已定：某一侧概率为 0% 时不越过，此时的穿入交给兜底；这个条件由本 agent 合入 cover999 时加上，开关仍默认关。接手者补测一次挤压退避、一次湿增长退避，并与 Z、G、兜底一起重跑 A4 矩阵，都通过后把默认改为开。
- 提速（结果 9 复核口径）：排名 1（终端值采集与 virtual partition 记录，实测 -1.46 ms）、3（环境变量缓存）、4（组合目标校验按目标内容做缓存键）、5（PAV 与 staticSidesPenetrate 用脏标记）。排名 6、8 不做。
- 死层：约 10 组从不触发的层，App 实跑核对后再删（`eval-audit/REPORT.md`）。
- 把各 workflow README 里的「Doc draft」决策文字写进 `docs/development-guide.md`（新窗口退避取代决策 173 的部分、gate 1 收敛判据等）。
- M1（设置、持久化、全部产品入口）、M2（液体/混合与自定义 SVG）、M3（整 App 可见 60 fps）。
- 阶段 3：在 `./build/` 组装新 .app，安全启动退出，校验状态 hash。
- 收尾清理：`git worktree prune` 只清本 agent 的两条失效登记（h1-solver-d、h1-audit-count 的目录已删，`.git/worktrees/` 下的登记被权限拦下没删；同一列表里还有其他 agent 的 prunable 登记，不是本 agent 的，先问用户）。h1-continuation 构建缓存在本 agent 合入后由本 agent 清。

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
5. **「退回上一帧再退避」评估（workflow `wf_b0bcb0d5-6f4`，详见 `eval-rollback/` 各 README）**：
   - 原型（a4 自建、v 复核）：每次被拒退回上一帧，强制该球按「压扁」退避。partial80、sweep 及压力场景的停世界全部变成继续运行；无循环（同帧多次回退 0、同球 60 帧内重复 0）；未见对未受压球的误退避。
   - 频率：密集拖窗口时每 1000 帧被拒 1–6.4 次（0.3 m/s 1.04、0.6 m/s 1.42、1.2 m/s 6.38、三窗口 2.32、拖球进角落加窗口 3.70）；静止或缩放遮盖到 95% 为 0。被拒来自「窗口穿过已被挤压的球」，与遮盖比无关。
   - 代价与副作用：
     - 每帧存检查点约 590 KB JSON，耗时 7–22 ms。一次回退 0.2–1.3 s（fresh world 加 restore 0.18–0.75 s），即 20–60 帧可见卡顿。测量时机器负载 5–17。
     - 强制退避跳过决策 169 的 3 s 可见挤压中剩余的 1.2–3.0 s（19 次里 13 次计时已在跑，9 次只跑了 ≤0.12 s）。
     - 1.2 m/s 下 ball 3 有 12 次退避，约 20 次/分钟。另有「放回普通层、下一帧又被拒」的一帧闪烁。
     - 被强制退避的球 17 次里 16 次之后长时间逐位不动，扁着停住（亏空 0.6–1.0，37–399 帧或到结束）；只有 partial80 恢复。
     - restore 不是逐位一致：有绳时两帧后差 0.19–1.0 mm，到 1800 步差 0.2–0.4 m；删除中的球退场晚 6 帧。
   - 历史分类（a2）：硬停 12 类；与挤压、窗口相关 8 类；退回加退避干净解决 3 类、部分 5 类、不适用 4 类。卡顿、零步锁、观感问题因为不抛错都不会触发。
   - 方案 d 根因（a3）：每帧 0.04 m 的深度预算已存在（联合求解 `numericalWindowRecoveryBudget`），但「刚出现（决策 173 斜坡未满）」和「正在移动」的窗口绕过联合求解，走逐点投影，把每个顶点单独推到最近出口，孔环被压到零面积。两种情况都有合法空间，拒绝是求解器造成的。实验开关（patch `eval-rollback/a3-solver/a3-window-joint-flags.patch`，默认关）：
     - 斜坡只按出生算：partial80 通过，亏空峰 0.50（HEAD 0.92），帧均 19 ms。
     - 移动窗口进联合求解：sweep 越过 610，627 遮盖退避，634 body 6 又被拒。
     - 1800 流逐帧一致。d 与 Donut 非正面积、Notes–Bunny 10.7 mm、耳根硬折无关。
   - 共同现象：HEAD、回退、d 三种跑法都出现「球扁着整段逐位不动」（HEAD 无回退跑法从第 643 帧起整世界逐位一致 71–177 帧）。这很可能就是 late 零步锁，也可能是用户感到「卡顿」的另一来源，是下一步首要根因目标。
6. **a1 回退代价拆分（R1，无窗口，539 检查点场景，substeps 1，load 6.5–6.8；详见 `eval-rollback/a1-prototype/README.md`）**：
   - 正常一步：均值 15.4 ms，p95 18.1 ms。
   - `captureOwnedCheckpoint`：均值 7.2 ms（p95 7.7），每帧 594–598 KB。其中 5 个 reference 球内层 JSON 编码占 3.9 ms。每帧都存会让一帧接近 23 ms，不可用。
   - fresh world 本身几乎不花时间（0.08 ms）。网格、策略、donut 配方在进程启动时一次备好（348 ms），App 也是这样缓存的。
   - v2 恢复到新世界：均值 180.5 ms（p95 194）。外层 JSON 解码 0.7 ms，内层 5.0 ms，约 170 ms 花在逐球 spawn 构造骨架上。
   - v1 原地恢复到 id 与形状列表一致的备用世界：均值 8.6 ms（p95 9.3），跳过 spawn。
   - 恢复后第一步 17.2 ms（平常 15.4 ms）。
   - 确定性：600 帧处从三种方式恢复出的跟随世界，与主世界同步跑 40 帧，最大差 0。
   - 推论（待 a1 续做验证）：假如平时有便宜的存档方式，恢复又走「备用世界加 v1 原地恢复」，那么一次回退约为恢复 9 ms 加重算一步 17 ms，卡一到两帧，不再是 20–60 帧。还没解决的有两点：平时怎么便宜地存档；增删球之后备用世界怎么保持同步。
7. **workflow 2（`wf_a407bc13-e22`）：轨 D 与轨 Z，各带独立复核（产出 `eval-solver-d/`、`eval-zerostep/`，各含 `verify/`）**：
   - 轨 D（窗口联合求解）：只保留「新窗口不走决策 173 斜坡、直接进联合求解」（d1）。移动窗口进联合求解（d2）实测更糟，弃用：穿入达 195–286 mm，HEAD 只有 2.9 mm。
     - 好处：partial80 跑到结束，零拒绝。
     - 复核纠正：球 4 仍在 6 帧内面积减半（亏空 0.51），质心每帧移 26–64 mm，超过 0.04 m 预算；137 帧自交；在窗口旁扁着冻住到窗口移走。
     - 坏处：
       - 决策 173 对所有产品球实际被取消，属设计变化
       - cover7095 新增第 999 帧拒绝
       - multi 自交帧 8→20、亏空峰 0.59→0.88
       - dragcorner 后段 749/1002 帧整世界不动
     - sweep 各档与 HEAD 逐位一致，没有改善。
     - 决定：搁置不合入。有了退回加退避兜底后，partial80 那次拒绝会变成退回加退避；D 剩下的收益不抵它的代价。patch 保留为 `eval-solver-d/window-joint.patch`。
   - 轨 Z（零步锁）：找到两个闸门，都是「一个球让整个世界冻住」。
     - gate 1（已修，不动保护）：球自身材料层贴边（3 mm 支撑）让直接目标不可接受，于是退到全体联合 QP。QP 的收敛判据用绝对容差（约 1e-9），比整个目标值（约 1e-10）还大，第 4 次迭代就把「零步」当收敛接受。下一帧输入相同，形成死点。修法：最佳结果仍是零步、且跟踪项非零时不许宣告收敛（`ContactSolver.swift` ~2443），继续迭代（上限同为 40）。复核确认离线重放第 6 次收敛、可行。
     - gate 1 的效果：idle 冻结帧 158→0，dragcorner 177→0，corner 428→0。1800 流的 01ea 晚期全局锁（HEAD 1383–1677、1767–1800 逐位不动）消失。1362 帧前逐位一致，1365 起分叉。
     - gate 1 的代价：日常场景帧耗时在噪声内。sweep0.3 的 IPM 迭代从 3,001 涨到 11,828，因为这段 gate 2 的帧更多；单次求解没有撞到 40 次上限。
     - gate 2（未修）：sweep0.3 里球 2 被移动窗口扫成一条线（面积 0.0014，正常约 0.078；267 个顶点里 251 个在 x=2.73），自身边相碰，`limitMaterialDirection` 给全体步长比例 0。HEAD 是到 1241 拒绝；单合 gate 1 会变成 1250 起整个世界永久冻住，没有拒绝可报。复核纠正：遮盖退避其实触发了（Z 1216 帧），但那时面积已经塌了，退避后照样冻住。
     - 合入条件：gate 1 必须和 gate 2 的修复一起合，不能单合。
   - cover7095 第 999 帧（body 5 前层与 body 6 同层穿入 43 mm，当时无窗口）：Z 单独、D 单独都会走到这里。HEAD 因 643–798 冻住所以没走到，是被冻结掩盖的潜在问题。
8. **a1 续做（`eval-rollback/a1-prototype/README.md`）**：
   - 被拒的那一帧不是事务：被拒前世界计数、命令、出生、气体、退避计时、前面几个球的端点都已推进，被拒球停在半步姿态，世界随后进入毒锁（`PhysicsWorld.swift:12948`）。
   - JSON 检查点漏状态：窗口接触下，从检查点重放会在第 2 帧起与原运行分叉，p80 里重放到 572 还会被拒（原运行接受）。疑为 ContactSolver 跨帧记忆与 OwnedRuntimeBody 的 episode。
   - 帧起点内存快照（普通数组与结构体，约 0.24 MB）每帧约 20 µs，占步长 0.05–0.06 %，对比每帧存 JSON 检查点 7.2 ms（24–46 %）。
   - 现有接口的折中做法（按风险触发存档加备用世界原地恢复）：平静 0 %、轻覆盖 4–6 %、压力 14–18 %、最坏约 45 %，每次拒绝卡 80–300 ms。不作最终方案。
   - 原型在 p80、sweep、两个抓取场景里把全部拒绝救回，0 次放弃。为此要有三件补充：
     - 换层重试：前层又被拒就试后层。
     - 放回否决：放回后 2 帧内被拒就退回到放回之前。
     - 松手：被抓的球在前层又被拒，就结束抓取后退到后层。
   - 「放回就又被拒」的根因：压扁放回的判据只看窗口，球在后层时与同层球已经交叠（4–8 处边相交），一放回就穿入。
   - 可见跳动：K=1 时被退避的球 0.023 m，最坏 0.105 m（被挤扁的球退避后弹回原形）。K>1 跳得更大，重放还会漂移，不推荐。
   - 推荐方案（已按此开 workflow 5）：Core 里做事务帧（帧起点快照加回滚）、世界级强制退避、放回时检查同伴重叠，App 的 catch 改调恢复。
9. **兜底与修正层审计（workflow 3，`eval-audit/REPORT.md`，复核 `eval-audit/VERIFY.md`）**：
   - 层数：约 150 层，在测过的场景里约 45 层会触发。
   - 每步耗时占比（估算）：
     - 实际在修或夹的层：13–15 %
     - 只做检查的层：18–20 %
     - 无条件诊断：12–14 %。其中 OwnedTerminalValueCapture 一项 9 %，实测关掉后 16.01→14.55 ms，1800 帧流逐帧一致。App 里它一直开着，因为 bootstrap 会清掉所有 `BALLOON_*` 环境变量。
   - 行为问题：
     - 掩盖：逐点窗口投影压平环、拖拽角速度夹掩盖拖拽棘轮
     - 互相顶：深对穿推力总在 2 mm 上限、从不解决，与材料求解对冲
     - 冻世界：gate 1、gate 2
     - 「放回就又被拒」：覆盖放回 0.75 时窗口仍重叠，1.2 m/s 下每分钟约 62 次覆盖事件
   - 不改保护语义的提速候选（报告第 3 节）：
     - 关掉终端值采集与 virtual partition 记录（实测 -1.46 ms）
     - 缓存环境变量读取
     - 每子步的组合目标校验缓存一次
     - 合并重复的帧校验与 provenance 校验
     - 收窄 early buildCandidates
     - limitMaterialDirection 先做宽相剔除
     除第一项外都是估算，合计约 3–4 ms/16 ms。
   - 死层：约 10 组从不触发，删了不省时间，先做 App 实跑核对后再清。
   - 要用户批准的：覆盖放回加 0.30 重叠门（结束「放回又被拒」循环）、方案 d 的 d1（先修好回归）。
   - 对抗复核的更正（VERIFY.md）：
     - 占比按 M1 栈并集重算：只做检查的层约 26–28 %，在修或夹的层约 10–11 %。
     - 排名 1 合计 1.46 ms（#64 已在同一开关下），逐帧一致只验了 540→900。它只作用于带许可的参考体（539 检查点场景），不作用于 ownedProduction 体。
     - 驳回：#10 updateWorldFreeze 每帧都在跑，不是死代码；#21 拖拽角速度夹是决策 112 选定的修法；#36 early buildCandidates 有多处消费者，收窄会改物理；#35 深对穿推力与材料求解同向，不是对冲；#55 宽相早已存在。
     - 排名 1、3–7 合计应为约 2.2–3.0 ms（估算，只有 1.46 ms 实测）。
     - 「放回就又被拒」每次运行在移动窗口下只出现几次，不是每分钟 62 次；0.30 门对拒绝的影响未测。
     - zero-step.patch 改求解容差，会新增 cover7095 第 999 帧拒绝，并把 sweep0.3 的拒绝变成 1250–1500 整世界 gate 2 冻结，须修好 cover999 后再合，合前报用户。
     - 报告漏掉的层：深对穿位移推送（每对每子步 2 mm、每球 4 mm）、逐顶点 checkProvenanceBodyFailures、stepOwned 前置拒绝不走世界 catch 直接让 App 暂停（兜底须覆盖这条，合入 workflow 5 前核对）。
10. **workflow 4（`wf_a5161528-bdc`）：轨 G 与轨 C，各带独立复核（产出 `eval-gate2/`、`eval-cover999/`，各含 `verify/`）**：
   - 轨 G（gate 2）：两条规则都做成默认关的开关，关时与 Z 逐帧一致、无开销。两条都没解决 gate 2，不建议开。
     - G1 `severeCrushBypassDeficit`（PhysicsWorld）：亏空过阈值就跳过 3 s 压扁驻留期直接退避。退避后球仍扁着、被钉住，世界照样冻（sweep0.6 G1-0.6 冻 990 帧）。复核：亏空退避后不降，按最小驻留期 0.35 s 反复放回又退避，约每 10 s 换层 57 次，超出决策 216 的 30 次上限；拒绝挪到放回那一帧（p80 第 701 帧，75.5 mm）；Z 本来不拒也不冻的球也被退避了。
     - G2 `perIslandMaterialFraction`（ContactSolver）：按接触岛各自取步长比例，一个球卡住不再拖住整个世界。它针对的整世界零步冻结全部消失，但被扫扁的球本身仍然一动不动。1800 流从第 582 帧起分叉，treble 自交 2 帧（Z 为 0）。复核：新增一种拒绝 `world_hard_window_penetration`（球被钉住，窗口继续往里压），一帧位移 43.9 mm 超过决策 181 的 40 mm 上限；gate 帧耗时为平常 3.6–4.7 倍。
     - 两条合用（comb-0.55）最好：拒绝 7→5，sweep0.3、multi、sweep0、sweep0.6 无冻结帧，但乒乓与误退避仍在。
     - 根因（复核确认）：被扫扁的球自身两条边在 t=0 已经相贴或共线，不算「正在相交」，于是 `limitMaterialDirection` 把它当成新穿入，步长比例给 0，球把自己钉住。这和「旧的相交要能自由恢复」的原则相反。HEAD、回退原型和 G1 里「扁着逐位不动」大概都是它。
     - 另一种冻结：sweep1.2 comb-0.6 冻 358 帧，`material_newton_factor` 分解失败，发生在限步之前，与上面无关。
     - 修法两选一（都没做）：(a) t=0 已相贴、之后不更深的同体边对按旧相交放行；(b) 退避时把球恢复原形。按「核心问题先自行解决」，已开 workflow 7 先做 (a)，默认关，做完报数据再请用户批准。
   - 轨 C（cover7095 第 999 帧）：根因是 `retreatLayer` 按概率抽前后层时不看那一层是否已有球，抽中的层与同伴重叠就直接穿入。
     - 修法 `PhysicsWorld.retreatAvoidsOccupiedLayer`（默认关，`eval-cover999/cover999.patch`）：照常抽签；抽中的层与同伴重叠而另一层空着，就换到另一层。开时 cover7095 跑到 1890 无拒绝；复核改用 50/50、0/100 概率又找到 5 次同类问题，开后全部消失。关时与 Z 逐帧一致，开销测不出。
     - 风险：开了会压过用户设置的前后概率（后层 0% 时也可能去后层）。覆盖、拥挤、压扁、湿增长、挤压退避都走这里，后两种没测。放回普通层与抓取回前层两条路也不看同伴（coverresize 第 819 帧 69.3 mm），兜底的放回同伴检查管的就是这里。
     - 复核结论：默认关合入。开之前补测挤压、湿增长退避，并与 Z、G、兜底一起重跑矩阵。
   - 轨 D 的 worktree 重置被权限拒绝，未改动；轨 C 改在 job tmp 自建树做。
11. **workflow 7（`wf_7ccb5068-e92`）：钉住的扁球（方案 a）与 newton 分解冻结诊断（产出 `eval-pin/`，含 `newton/`、`eval/`、`verify/recheck1`、`verify/recheck2`）**：
   - 钉住机制：扁球的边界贴着一条静态平面来回折（multi 267 个顶点里 181 个、sweep0.3 里 251 个在同一平面上），层叠先后没有记录。t=0 已相贴的自身边对，离开方向的导数只有舍入量（3.3e-17），被算成「正在进入」，`limitMaterialDirection` 给步长比例 0。跨球边对从不钉住。
   - 方案 a（开关 `touchingSelfPairRecovery`，默认关；`pin.patch`，全量 `full.patch`）：只放行穿入深度在舍入量（gap·√eps ≈ 7.45e-13 m）以内的相贴边对。球没有被放开：真正挡住零步的是 0.1–2 mm 深的真实自交；不设上限的放行会接受到 2.2 mm。
   - 两轮修复堵住了开关打开后的保护缺口：舍入量放行的边对下一步变成「旧相交」后越陷越深；放行的岛上 ring ≤ 12 的近邻边对没有检查。修完后开关在任何场景都消不掉冻结：sweep0.3 整世界冻 251 帧，与基线相同；multi 与基线逐位一致。另有几处变坏：
     - sqbunny：兔子被压扁、冻 290 帧、不跟抓取
     - sweep0.6 回退版：4/6 两球重叠约 4 mm 冻 898 帧，基线退到 0.28 mm（跨球边对只有闭合对受检查，这是基线缺口）
     - A 加组合开关：一帧弹 178–484 mm
     关时与基线逐帧一致（A4、1800 流）。
   - 结论：方案 a 不合入，也不作为默认关的代码合入（没有收益）；patch 保留。
   - 评估矩阵（11 场景 × 8 变体，88 次）：单开 G2 最好。ROLLBACK=0 下 11 个场景整世界冻结帧都是 0（基线合计 251），拒绝 7（基线 7），最坏单球冻 35 帧，换层每 10 s 13 次。复核更正：ROLLBACK=1（带回退兜底原型）时 G2 在 sweep1.2 第 834 帧放弃，sweep0.3 球 3 冻住，sweep0.6 整世界冻 884 帧；1800 流从 582 帧起分叉。G1 不建议。不开 G1 时扁球都不会复原。
   - newton 分解冻结（Z 类，`newton/README.md`）：与 G 开关无关，sweep0.3 基线就有 45 帧。
     - 机制：扁球在零距离处同一张面被看两次、法向相反，成了成对的反向硬约束（目标 0，等于把等式写成两条不等式），845 帧有 38 对，另有 183 条近乎重复的平行行。内点法失去严格内点，条件数 3.7e16，Cholesky 第 42 个主元为负（`ContactSolver.swift` 2481）。硬误差停在 8.07e-11，高于可行容差 7.5e-13，最佳解停在原点。
     - 为什么是冻世界：求解器把分解失败当合法结果返回零步，PhysicsWorld 不读这个失败。6 个球共用一次求解，且已先恢复到起点姿态（PhysicsWorld 16662），所以全部不动。没有拒绝，兜底也接不到。
   - 与钉住同根：都是一个球的边界在零距离处贴着自己。在这些场景里，来源是窗口逐点投影把环的两侧都推到窗口平面上。
   - newton 最小修法（只在 numpy 重放里验证过）：迭代结束仍无可行解时，取最后的迭代点，只对违反的硬约束做最小范数修正，再用原可行性与能量判据检查，通过才接受，否则照旧取原点。四个捕获系统都变成可行、能量更低的移动（maxcoef 0.06–0.15）。容差不放宽；多一步计算，按规则放在默认关的开关后。
   - 根部做法候选（都要用户定）：静态平面投影保留层次顺序；方向对每层重合面都给约束；退避时恢复原形（用户偏好直接退避，不推荐）。
   - 编排者改了 README 第 515 行附近一句过度结论（复核唯一阻断项）：放开的岛不会比基线走得更远，这句不对，基线停在舍入量阻挡处。
## 本机续接核查（2026-10-31）

结果与边界见 [本机续接记录](LOCAL-CONTINUATION-20261031.md)。
