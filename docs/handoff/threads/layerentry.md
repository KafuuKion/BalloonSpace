# 线程 BI：进入前/后层后的位置上限 `retreatLayerEntryBound`（R15）

由主线程按线程 BI 的最终报告整理（2026-12-06 22:35）。BI 在收到写说明的通知前已结束。

## 目标与需求

- 用户需求 R15：退避不许突然把球抛出去。
- 线程 BH 的只读审计（HANDOFF 2026-12-06 22:20 条 ⑥）发现两处缺口：
  1. 挤压、拥挤、遮盖、压扁退避后，球在另一层回胀。`limitRetreatSpeed` 只夹速度，同帧的面积、边、膜、墙隙 pass 仍可大幅移位：面积 0.85 时 47 mm/帧，遮盖后压扁 85–190 mm/帧。
  2. 命令换层不受限。`setLayer(sticky:)` 会 `retreat.reset()`，贴住或抓起提升也一样。被压扁的球换到后层时一帧弹开。

## 提交与状态

- 分支 `claude/2d-layerentry`，工作树 `data/worktrees/layerentry`，基于 `0c2cf26d`。
- 提交 `62a81681`，22:40 已摘到 `claude/2d-continuation`（主线提交 `80468a1b`）。合入后编译通过；选项关时 ident-g 对合入前探针 ALL IDENTICAL（`p-f148c055` 对 `p-0f8c2937`）。
- **续做（2026-12-07 00:20 起，Opus 子线程）**：分支 `claude/2d-layerentry2`，工作树 `data/worktrees/layerentry2`，基于 `421f0de1`（Sources 与 `a3bfac88` 相同）。做了下面第 2–6 步，结果写在各步之下与文末「第 5、6 步闸门结果」。**没有改物理**：模式 2 的推测被实测否定，按时间盒没有另起修法。未合入 `claude/2d-continuation`，由主线程审阅。

## 设计

选项 `PhysicsWorld.retreatLayerEntryBound`（Int，默认 0）：

- **0**：关。
- **1**：球进入前/后层后 0.35 s 内，只要未被抓住且不在 L3 层，每子步在最后一个位置 pass 之后套用线程 AT 的上限：`boundCorridorRetreatRecovery`，每子步 `maxFrameDisplacement / 子步数`。
- **2**：同 1，但上限从「子步起点 + v̄·dt」量起，从而保留抛入时已有的动量，只封顶新产生的位移。
  - v̄ 是预测前的刚体速度（`rigidVelocity().vc`）。
  - 平移后的起点会缩短到仍在静态屏墙之内（`layerEntryCarryInsideWalls`）。
- **进入的检测**：层与 `lastFrameEndLayer` 不同即算进入。检测放在三处：
  - 帧首，`applyCrowdingRetreat` 之后：覆盖 setLayer、贴住、抓起恢复、forceRetreat，以及拥挤、遮盖、压扁退避；
  - 每子步上限之前：子步内发生的退避；
  - `recordFrameEndLayer` 覆盖帧末层之前：帧末的定时挤压退避。
- **计数**：`BalloonInstance.layerEntryBoundRemaining`。
  - 帧首倒数，在正常层时清 0（正常层入口不管，理由见下）。
  - 已加入回滚快照 `transactionalCapture`（手工添加），也加入自有检查点（`layerEntryBound: Double?`，为 0 时为 nil，不写出）。
- **与 AT 选项的关系**：两者都开时，AT 在本子步已封顶的球跳过，不会封两次。AT 的代码未改。
- **正常层入口为什么排除**：在正常层把顶点往子步起点拉，可能把它拉回窗口里。决策 181 的位置夹因此被移除。正常层入口已有退避返回挤出上限（`retreatReturnExtrusion`）。
- **探针旋钮**：`layerentry=0|1|2`（`scripts/dev/sidepress-probe/main.swift`，在 `rcvend` 旁边）。

## 为什么关时逐位不变

- 所有会改状态的新步骤都只在 `retreatLayerEntryBound != 0` 时执行；模式 2 的速度采集只在 `== 2` 时执行。
- 计数只经回滚与检查点恢复（`?? 0`）触及，关时始终为 0。
- 检查点字段为 nil 时 Codable 不写出，检查点字节不变。
- `boundCorridorRetreatRecovery` 新增了 `carry: Vector2? = nil` 参数；现有调用不传它，起点不变。
- 以上是 BI 的推理，**必须用 ident-g 证实**。

## 接手步骤（按顺序，每步不过就停）

1. **合入（已完成）**：见上「提交与状态」。下面第 2 步的测试也已跑过一次。
   - 编译错误最可能出在 `private struct OwnedSavedInteraction` 新增的带默认值的可选字段（成员初始化器与 Codable）。若报错，给初始化调用补上该参数，或去掉默认值后在所有构造处显式传 nil。
2. **新测试**：`--filter 'RetreatLayerEntryBoundTests'`，测试名 `squeezedRoundMovedBehindReinflatesWithinTheFrameBound`。
   - 场景：无重力的 Round，设置里关闭退避。1.2 m 宽的窗口把它压向右屏边，直到间隙为静置宽度的 0.7，保持 30 帧。然后 `.setLayer(ids:[id], layer:.behind, sticky:true)`，再跑 40 帧。
   - 期望：
     - 两次运行中压扁后面积都 < 0.97；
     - 最后都在 `.behind`、无丢帧；
     - 选项关时最大单帧顶点位移 > 41 mm（对照）；
     - 模式 1、2 时 ≤ 41 mm，最终面积 > 0.9。
   - 「关时 > 41 mm」是审计的预期，不是实测。若不成立，先调测试里的 `gap`（压得更深），**不要据此下结论或改选项**。
   - **首次运行结果（22:51，主线 f148c055）**：
     - 关：> 41 mm 成立（对照有效）。
     - 模式 1：≤ 41 mm，末面积 > 0.9，通过。
     - **模式 2：47.4 mm，超过 41 mm**。原因推测：球开始时静止，但贴着右屏边回胀、整体向左扩，下一帧把这次回胀自己产生的刚体速度当动量外推，叠在上限之上（未追查确认）。
     - 处理：测试里模式 2 那一条改成 `withKnownIssue` 并写明实测值，其余期望不变。
   - 接手时先确认这一推测：在 `run(mode:)` 里打印每帧的 v̄ 与位移。若推测成立，模式 2 的外推要改成「进入那一刻的速度，之后不再更新」。改动仍放在模式 2 内，模式 1 不动；做完重跑本测试，把 `withKnownIssue` 去掉。
   - **2026-12-07 实测：推测不成立，未改物理（提交 `67b6e215`）。**
     - 做法：测试里加了按需诊断。环境变量 `BS_LAYERENTRY_DIAG=1` 时，`run(mode:)` 从 `.setLayer` 前 2 帧到后 25 帧每帧打一行 `LEDIAG`：最大顶点位移、顶点均值位移、面积比、入层上限跑了几个子步、每个子步开头（阶段 `0外力`，紧接在模式 2 读速度之后）的刚体速度及其 ×子步长（mm）。只有一只球，钩子不改步进路径（并行/融合阶段要 6 只球）。不设该变量时测试不装钩子、不打印。
     - 命令：`BS_LAYERENTRY_DIAG=1` 加第 3 节的定向测试命令，`--filter 'RetreatLayerEntryBoundTests'`。输出 `$TMPDIR/balloonspace-claude/layerentry2/tests-diag.log`，摘出的行在同目录 `lediag-20261207.txt`。
     - 数字（三种模式在 `.setLayer` 之前完全相同）：

       | 帧（相对 `.setLayer`） | 关：最大位移 | 模式 1 | 模式 2 | 模式 2 每子步外推（mm） |
       |---|---|---|---|---|
       | −2、−1 | 1.6 | 1.6 | 1.6 | 2.09–2.12（尚未生效） |
       | 0（进入帧） | 89.5 | 39.9 | **47.4** | 2.12、1.59、1.66、2.10，x 合计 −7.44 |
       | +1 | 55.8 | 38.9 | **42.2** | 2.75、3.49、4.20、4.47 |
       | +2 | 52.8 | 33.4 | 35.6 | 4.45–4.31 |

     - 机理：压扁的 Round 被窗口顶在右屏边，`.setLayer` 前两帧顶点均值每帧只动 (+0.39, −0.99) mm，但刚体速度读数是 (−0.50, −0.06) m/s。这是球朝窗口的推挤，被接触在每个子步抵消掉，速度场里却一直留着。模式 2 把它当动量外推，每子步约 2.1 mm。所以 **最大值在进入帧本身**：47.4 ≈ 40 + 7.4。回胀自己产生的速度从 +1 帧起才进入外推（42.2 mm），不是最大值。
     - 结论：改成「进入那一刻的速度，之后不更新」也是每子步 2.12 mm，进入帧约 48 mm，仍超过 41 mm，所以没有做。`withKnownIssue` 保留，文字改为实测原因。
     - **下一步候选（未实现、未测，交主线程或用户定）**：
       - (a) 模式 2 的外推改用球在进入前一帧**实际**的质心位移 ÷ 帧长，不用重建速度；**进入时取一次，之后不更新**（若每帧更新，+1 帧就会外推进入帧的回胀位移约 7.8 mm，又超限）。帧首 `frameStartCentroid` 被覆盖之前，`solverCentroid − frameStartCentroid` 就是上一帧的实际位移；子步内与帧末的进入要另找取值点。本例前一帧约 0.4 mm，估计进入帧约 40.4 mm（**未测**）。抛出的球实际位移就是它的动量，模式 2 的本意不变。仍要默认关，做成模式 3 或替换模式 2，再跑 ident-g 与第 5 步闸门。
       - (b) 认为测试对模式 2 的期望不对：模式 2 按定义允许「40 mm + 进入时速度 × 帧长」。那就把模式 2 的期望改成 ≤ 40 + |v̄|·帧长，不改物理。
       - 二选一属于设计取舍。按 takeover-guide.md 第 10 节，不要在模式 2 上叠补偿规则。
3. **既有测试**：`--filter 'CollapsedFrameEndTests|ClosingWallPinchTests'`，确认 AT 与 V 的选项行为不变。
   - **2026-12-07**：`--filter 'RetreatLayerEntryBoundTests|CollapsedFrameEndTests|ClosingWallPinchTests'`，日志显示筛中 3 个套件 7 项，全部通过，1 个已知问题（模式 2，同上）。日志 `$TMPDIR/balloonspace-claude/layerentry2/tests-step3.log`。
4. **逐位不变**：ident-g，选项关，对合入前的冻结探针。必须 `ALL IDENTICAL`。
   - **2026-12-07**：本分支没有改物理（`git diff a3bfac88 HEAD -- Sources scripts/dev/sidepress-probe scripts/dev/visible-spike Package.swift Resources` 为空），所以没有另建探针，闸门全部用冻结探针 `p-a3bfac88`（由 `$TMPDIR/balloonspace-claude/main/frozen/` 复制）。用它对自身跑 ident-g 作完整性检查：四个顶点哈希都等于默认常数（many3 `94115aa5c70af7a6` 等），**ALL IDENTICAL**。
5. **闸门**：`layerentry=1` 跑 feelknobs、vscore+vcmp、`matrix.sh rpop`、`matrix.sh wsweep`。
   - wsweep 还要加 edge 矩阵和 V 的 48 个慢速贴边例；做法见 HANDOFF 2026-12-06 21:33 条、17:08 条。
   - 判据见 takeover-guide.md 流程 B：手感不变；rpop jerk ≥ 60 与面积 < 0.7 的例数下降；无新增拒帧或丢帧；尖刺不变多。
6. **模式 2**：用 `layerentry=2` 重复第 5 步。
7. **与 AT 组合**：`layerentry=1,rcvend=1` 跑 wsweep edge，确认没有重复封顶，AT 的数字（每顶点 ≤ 40 mm/帧）不变。
8. 可选：`layerentry=1,wallpinch=2`。
9. **交用户**：结果写进待决定页（新开一项），由用户决定默认。

## 已知的行为与风险

- **模式 1**：退避中的球被抛出时（抓起恢复会改层），0.35 s 内被限在约 2.4 m/s。模式 2 就是为避免这一点。
- **子步内进入的球**：第一个子步没有动量外推。
- **0.35 s 到时仍被压扁的球**：可能弹开（AT 也见过）。若闸门显示这一点，可以考虑「仍被封顶时延长」，与线程 BJ 对退避返回挤出入口的修法同理。**不要**把时长简单加长。
- **不要做的事**：
  - 不要把上限用到正常层入口；
  - 不要按族调参数；
  - 不要在闸门变差时叠第二个补偿规则（见 takeover-guide.md 第 10 节）。
