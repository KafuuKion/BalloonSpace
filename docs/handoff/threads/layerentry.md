# 线程 BI：进入前/后层后的位置上限 `retreatLayerEntryBound`（R15）

> 〔2026-12-07 收尾注〕本页提到的 `$TMPDIR/balloonspace-claude/layerentry2/` 已删除；其中的脚本、诊断摘录与闸门汇总保存在 [data/investigations/layerentry2-20261207/](../../../data/investigations/layerentry2-20261207/README.md)，大体积输出可用其中的 `run-gates.sh` 重跑。

由主线程按线程 BI 的最终报告整理（2026-12-06 22:35）。BI 在收到写说明的通知前已结束。

## 目标与需求

- 用户需求 R15：退避不许突然把球抛出去。〔注 2026-12-12：窗口深挤压后快速移开时用户接受突然弹起，按`docs/requirements/confirmed-current.md`最新条目执行。〕
- 线程 BH 的只读审计（HANDOFF 2026-12-06 22:20 条 ⑥）发现两处缺口：
  1. 挤压、拥挤、遮盖、压扁退避后，球在另一层回胀。`limitRetreatSpeed` 只夹速度，同帧的面积、边、膜、墙隙 pass 仍可大幅移位：面积 0.85 时 47 mm/帧，遮盖后压扁 85–190 mm/帧。
  2. 命令换层不受限。`setLayer(sticky:)` 会 `retreat.reset()`，贴住或抓起提升也一样。被压扁的球换到后层时一帧弹开。

## 提交与状态

- 分支 `claude/2d-layerentry`，工作树 `data/worktrees/layerentry`，基于 `0c2cf26d`。
- 提交 `62a81681`，22:40 已摘到 `claude/2d-continuation`（主线提交 `80468a1b`）。合入后编译通过；选项关时 ident-g 对合入前探针 ALL IDENTICAL（`p-f148c055` 对 `p-0f8c2937`）。
- **续做（2026-12-07 00:20 起，Opus 子线程）**：分支 `claude/2d-layerentry2`，工作树 `data/worktrees/layerentry2`，基于 `421f0de1`（Sources 与 `a3bfac88` 相同）。做了下面第 2–6 步，结果写在各步之下与文末「第 5、6 步闸门结果」。**没有改物理**：模式 2 的推测被实测否定，按时间盒没有另起修法。**12-07 09:50 主线程已摘取合入**：`67b6e215 1714296a 62d3e189 849ae0d7` → `db24b83f 2d6a45a4 8697b790 9d0d5420`（只有测试诊断、说明与数据，Sources 不变）；`RetreatLayerEntryBoundTests` 通过，已知问题 1 个（模式 2 的 47.4 mm，见第 2 步）。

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
   - **2026-12-07 已跑 feelknobs、vscore+vcmp、rpop；结果见下节。尖刺变多，判据未全过，所以按约定没跑 wsweep；edge 矩阵与 48 个慢速贴边例也没跑。**
6. **模式 2**：用 `layerentry=2` 重复第 5 步。
   - **2026-12-07 同上，见下节**。模式 2 是未改的原版（第 2 步没有改它）。
7. **与 AT 组合**：`layerentry=1,rcvend=1` 跑 wsweep edge，确认没有重复封顶，AT 的数字（每顶点 ≤ 40 mm/帧）不变。**未跑。**
8. 可选：`layerentry=1,wallpinch=2`。**未跑。**
9. **交用户**：结果写进待决定页（新开一项），由用户决定默认。**未做**：照现在的数字，两种模式都不能推荐为默认（见下节「结论」），先由主线程定下一步。

## 第 5、6 步闸门结果（2026-12-07 00:41–01:29）

- **探针**：三组都用冻结探针 `p-a3bfac88`，基线不加旋钮，另两组分别加 `layerentry=1`、`layerentry=2`。本分支没有改物理，这个探针就是本分支的代码。
- **命令**：脚本 `$TMPDIR/balloonspace-claude/layerentry2/run-gates.sh`，内容就是第 3 节的闸门命令，`BS_GATE_TMP=$TMPDIR/balloonspace-claude/layerentry2/gates`，一次只跑一个重活。负载 1 分钟值 2–13，计时可信，但这里没有计时比较。
  - 输出目录：`gates/` 下的 `vs-base`、`vs-le1`、`vs-le2`、`rp-base`、`rp-le1`、`rp-le2`。
  - 摘要：`feel-*.txt`、`vcmp-le*.txt`、`rpsumm-*.txt`、`rows-*.csv`（`rpop-summ.py --rows`）。
- **rpop 怎么数**：入层上限作用在退避**进入**那一刻，它发生在释放窗口之外，所以「jerk ≥ 60、面积 < 0.7」按 `cases.csv` 的 `jerkMaxOut_mm`、`areaMinOut` 数（每例一次）。释放窗内另按 `rel.csv` 的 `jerkMax_mm`、`areaMin` 数。全帧尖刺用 `vsp/*.events.csv` 中 `visible=1`、外凸或非作者凹口（与 rpop-summ.py 同一判据）的帧数。辅助脚本是同目录的 `rpcount.py`、`rpbreak.py`、`relcmp.py`（tmp，未入库）。

| 闸门 | 基线 | 模式 1 | 模式 2 |
|---|---|---|---|
| 手感 feelknobs | 37.1/18.5/15.6/13.0；滞后 19.2（最大 28.7）；压缩 27.9 | 完全相同 | 完全相同 |
| 尖刺普查 vscore | 外凸 1849 帧，峰 9.7 px；内凹 611 帧，峰 12.0 px | 98 个 events 文件与基线逐字节相同 | 同左，逐字节相同 |
| rpop 392 例：pops/failed/drops/throws/recovered | 0/0/0/0/0 | 0/0/0/0/0 | 0/0/0/0/0 |
| rpop 释放次数；结束不在普通层 | 115；13 | 112；15 | 114；13 |
| 释放窗外 jerk ≥ 60 的例数（最大） | 149（966.4） | **98**（966.4） | **98**（966.4） |
| 释放窗外面积 < 0.7 的例数（最小） | 84（0.154） | 82（0.246） | 83（**0.129**） |
| 释放窗内 jerk 最大；面积 < 0.7 | 14.5；0 | 11.8；0 | 17.8；0 |
| 释放窗内可见尖刺帧（峰） | 41（8.5 px） | **146**（8.5 px） | **71**（12.0 px） |
| 释放时仍有顶点在窗口内的释放数 | 50 | **104** | **76** |
| 释放窗内有自交的释放数 | 3（只在 cover 遮盖） | **9**（lid、push、squeeze2 也出现） | **11** |
| 全帧可见尖刺帧（峰） | 14209（12.0 px） | **15358**（12.0） | **14928**（12.0） |

- **尖刺普查不变的原因**：vscore 的场景（cycle、neck0/100、hsqz、soft100、wrest、wrestn）里没有球进入前/后层，所以选项在那里不起作用。它不能说明本选项对尖刺无害；本选项的尖刺只能看 rpop（和未跑的 wsweep）。
- **收益**：
  - 退避进入时的抛出确实被压住，最大的几例都是 lid、push 的 f0.25。例如 round-lid-r-g0-d0.02 的 jerk 127.6 → 16.5（模式 1）。
  - rabbit-cookie-cover-r-g0-d0.4 在模式 1 下 jerk 192.2 → 41.9，面积 0.154 → 0.764。
  - 最大值 966.4（donut-flick-l-g1-d0.9）不变：flick 不经过入层。
- **代价**：
  - 全帧尖刺增加集中在有重力的 push、lid、squeeze2、cover。模式 1 下 lid g1 710 → 1126 帧、push g1 4594 → 5030、squeeze2 g1 730 → 854、cover g1 890 → 1003。
  - 单例增加最多：heart-push-l-g1-d0.02 28 → 165（模式 2 为 210）、donut-push-l-g1-d0.005 48 → 159、treble-lid-r-g1-d0.005 40 → 134（峰 3.7 → 6.5 px）。
  - 模式 1 jerk 变大的 8 例：round-squeeze2-r-g0 14.6 → 38.5；treble-lid-r-g0-d0.02 50.3 → 73.0，面积 0.685 → 0.411；round-push g1 d0.005 39 → 59。
  - 模式 1 面积变小：rabbit-cookie-cover-r-g1-d0.4 0.689 → 0.481。
  - 模式 2 面积变小：rabbit-cookie-lid-r-g0-d0.02 0.613 → 0.340；rabbit-cookie-cover-r-g0-d0.4 0.154 → 0.129。
  - 6 例的结束层与释放次数变了：squeeze2、lid 的 bunny、notes、round、treble。
- **推测的机理（未追查）**：不加上限时，被压扁的球入层那一帧会弹出窗口覆盖的区域。加了上限，它在窗口后面原地慢慢回胀；退避结束返回时（这些例里退避持续 0.3–3.3 s）它仍与窗口重叠（释放时在窗口内 50 → 104）。返回路径（返回挤出等）再把它挤出来，于是释放窗内出现尖刺和自交。也就是说，代价出在入层上限与返回路径的配合上，不在上限本身。要确认，先用 `BS_RP_TRACE=1` 跑单例 `BS_RP_FAMILIES=heart BS_RP_MOTION=push BS_RP_D_push=0.02 BS_RP_GRAVITY=1`（或 notes lid 0.005），对比基线与模式 1 每帧的层、inside、depth。
- **结论（流程 B）**：
  - 两种模式手感都不变，rpop 都没有拒帧、丢帧、抛出，释放窗外 jerk ≥ 60 都从 149 降到 98。
  - 但释放窗内的可见尖刺与自交、以及全帧尖刺都比基线多，「尖刺不变多」不满足，所以**两种模式现在都不能推荐为默认**。
  - 模式 2 比模式 1 尖刺少，但最小面积更差（0.129），且第 2 步的测试仍超限。
- **未跑**：wsweep（默认集，以及 edge 矩阵与 48 个慢速贴边例）、第 7、8 步。要跑时用 `bash $TMPDIR/balloonspace-claude/layerentry2/run-gates.sh $TMPDIR/balloonspace-claude/layerentry2/p-a3bfac88 ws-base ws-le1 ws-le2 wssumm`（tmp 被清掉时，从本节命令重建）。

## 下一步（建议顺序，交主线程定）

1. 先按上面「推测的机理」追一个单例，确认尖刺来自「返回时仍与窗口重叠」，而不是上限本身在 0.35 s 内留下的轮廓。
2. 若确认：这是入层上限与返回路径的配合问题。按 takeover-guide.md 第 10 节，**不要**在本选项上再叠一条补偿规则。把单例与数字交给返回路径那边，即线程 U 的返回挤出 `retreatReturnExtrusion` 与线程 BJ 的入口修法，或交给用户定。
3. 模式 2 的取舍见第 2 步的 (a)、(b)。做 (a) 之前先看第 1 点：模式 2 的尖刺比模式 1 少，可能正因为它外推了推挤速度，让球离开窗口更快。
4. 只有尖刺问题有了方向，才跑 wsweep 与第 7 步。

## 已知的行为与风险

- **模式 1**：退避中的球被抛出时（抓起恢复会改层），0.35 s 内被限在约 2.4 m/s。模式 2 就是为避免这一点。
- **模式 2 的速度对被顶住的球不是动量**（2026-12-07 实测，见第 2 步）：被窗口顶在屏边的球，质心几乎不动，刚体速度却读出约 0.5 m/s 的推挤。模式 2 把它外推，进入帧多走约 7 mm。
- **子步内进入的球**：第一个子步没有动量外推。
- **0.35 s 到时仍被压扁的球**：可能弹开（AT 也见过）。若闸门显示这一点，可以考虑「仍被封顶时延长」，与线程 BJ 对退避返回挤出入口的修法同理。**不要**把时长简单加长。
- **不要做的事**：
  - 不要把上限用到正常层入口；
  - 不要按族调参数；
  - 不要在闸门变差时叠第二个补偿规则（见 takeover-guide.md 第 10 节）。
