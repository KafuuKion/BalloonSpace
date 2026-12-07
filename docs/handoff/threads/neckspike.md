# 线程 AU：膜最小弯曲半径 `membraneBendLimit`（结口与颈部的可见尖刺）

由主线程按线程 AU 的 22:35 报告、其 RESUME 笔记与分支上的文档注释整理（2026-12-06）。AU 在 22:40 为节省配额被停止。

## 目标与需求

- 目标：减少结口（knot）和颈部（neck）的可见尖刺（针、钩），不改变 1.2.2 的手感。
- 基线是 `2db9faf2`；下文的「基线」「默认」都指它。
- 本线程的待决定项是待决定页第 7 项（takeover-guide.md 第 11.4 节）。

## 提交与状态

- 分支 `claude/2d-neckspike`，工作树 `data/worktrees/neckspike`，基于 `2db9faf2`。
- 分支上自 `2db9faf2` 起的提交，**全部默认关**：
  - `00fac376`：`membraneBendLimit`，选项本体与探针旋钮。
  - `7016a2b1`：面积守卫与合并边旋钮。
  - `18b97575`：步长上限旋钮 `bendlimmax`。
  - `31eed846`：文档里的最终数字。
  - `fa9e09b2`：`membraneBendLimitMaxWindowDepth`，旋钮 `bendlimdepth`。实测为负面：针的收益丢失（1206–1487 帧，对比 492），不要用。
  - `c13e883f`：`membraneBendLimitScope` 4 与 5（屏墙范围），关。能到达地板上的结针，但会改变手感，不可用。
- **与委托说明的出入**：说明称范围 4/5 未提交。实际核对：工作树干净，`HEAD` 就是 `c13e883f`，`git diff --stat` 无输出。RESUME 笔记 22:40 条也写已提交，且 ident-g 全同。
- AU 的验证：
  - 选项关时，ident-g 对 `2db9faf2` 为 ALL IDENTICAL（`00fac376`、`18b97575`、`c8`、`c9` 的二进制都核过）。
  - 定向测试通过：WindowCrowdingUnion+WindowEdgeAnchor 13 个；ClosingWallPinch、FoldThrough、WindowLifecycleEvent、WindowFrameInterpolation 共 20 个。
- **独立审查（线程 BB）确认两处缺陷，仍待修**（见接手步骤第 1 步）。
- 工作树里还有 AU 的 tmp 目录 `$TMPDIR/balloonspace-claude/neckspike`（含 `RESUME.md`、冻结探针、闸门输出）。tmp 目录随时可能被清；有就读，没有就用下面的数字重跑。

## 设计

选项 `SoftBalloon.membraneBendLimit`（度，默认 0 = 关；探针旋钮 `bendlim`）。代码在 `Sources/BalloonCore/SoftBalloon.swift` 的 MARK「Membrane bend limit」一节，文档注释很长，里面有全部实测数字，先读它。

- **规则**：
  - 一个顶点处的外轮廓转角，按两侧各 2 mm 弧长的臂（`membraneBendLimitArm`）读取。
  - 上限是 `max(bendlim, |目标形状在该处的转角| + bendlimover)`。
  - **只作用于「窗口压过该转角跨度内某个顶点」的情形**（`membraneBendLimitScope = 2`，跨度指两臂端之间）。
- **修正方式**：
  - 把顶点移到使转角恰为上限的位置，臂内顶点按帐篷权重跟随。
  - 位置与历史一起移动（`membraneBendLimitTransport`），所以不增加速度。
  - 被压住的顶点（`membraneBendLimitPressed = 1`）可沿面滑动或离开，不可进入面内。屏墙压住的顶点留在原处（`membraneBendLimitWallsHold`）。
  - Gauss-Seidel，每子步在所有晚期接触 pass 之后交替扫 `membraneBendLimitPasses`（4）次，各族相同。
- **面积守卫**（`membraneBendLimitKeepsAreas`、`membraneBendLimitAreaGuard`，默认 2）：一次调用若让某区域（本体、结口片）面积变为无，或让下一子步会被拒的干区域（"nonpositive numerical area"）更差，则整次撤销。
- **候选旋钮**：`bendlim=120,bendlimover=0,bendlimscope=2`。
- **其他旋钮**（探针里都有，文档注释有说明）：`bendlimarm`、`bendlimpass`、`bendlimpress`、`bendlimconvex`、`bendlimtr`、`bendlimwall`、`bendlimmerged`、`bendlimmax`、`bendlimareag`、`bendlimarea`、`bendlimdepth`。
- **范围枚举**：0 全部；1 不在屏墙接触附近；2 仅窗口压过且无屏墙；3 与 2 相同但别的球也算窗口；4 窗口或屏墙；5 仅屏墙。
- **范围 0 为什么不行**：即使上限 150°，也改变 1.2.2 手感（回弹 37.1 → 35.3 mm，拖拽滞后 19.2 → 7.7 mm）。被拖的 Round 的结在地板上和空中会对着颈折 180°，Heart 压住时窗口附近有 180° 的 Z 折；参考手感里就包含这些折。范围 2 在手感场景里没有窗口，所以逐位等于默认。

### 候选的实测数字（对基线 2db9faf2；`7016a2b1` 起带面积守卫）

| 项 | 基线 → 候选 |
|---|---|
| 手感（四个回弹，mm） | 37.1/18.5/15.6/13.0 不变；拖拽滞后 19.2 不变 |
| vscore 可见外凸帧 | 1849 → 495，峰值 9.7 → 6.2 px |
| 结针 | 1728 → 492（窗口 1270 → 362，自由 458 → 130） |
| 其他外凸 | 121 → 3 |
| 内凹 | 611 → 441（峰值 12.0 不变） |
| 小幅上升 | Notes wrestn 外凸峰值 3.3 → 4.1 px；Treble wrest/wrestn 内凹峰值 2.2 → 2.6 px |
| 侧压接缝 | Heart 1.70 → 1.69 mm（最坏跳变 34 → 26 mm）；gdonut 1.87 → 1.75 mm（其最坏单点最大值 19.7 → 20.9 mm） |
| rpop | pops 0/0；多一次恢复的拒帧（RC cover r g0 D0.4 f210，"nonpositive numerical area"，窗口消失时球被全部 226 个顶点压住）；push 出现 2 个自交例与 2 个尖刺帧（4.1 px），默认为 0 |
| wsweep（840 例） | 外凸帧 5209 → 4609，内凹 924 → 935，峰值两边都 12 px；有些行峰值更高，如 Treble snap-l-full-g0-d0.2，结从 0 变为 11.7 px |

- 具体画面：Treble f182 尖端转角 161° → 96°；Rabbit-Cookie f165 156° → 121°；Heart f176 的针变成 1 px 的小疙瘩。
- 步长上限 `bendlimmax` 能避开上面的拒帧，但丢掉收益：0.2 mm 配 1 个 pass 时结针 1438（峰值 9.4 px）；0.5 mm 时 705（8.0 px）。所以不是默认。
- 深度跳过 `bendlimdepth` 能把 snap 例与拒帧例都恢复到默认结果（1.5、3、10 mm），但结针收益丢失（3 mm 1363；1.5 mm 1487；10 mm 1206，对比 492）。
- 地板上的结针（无窗口，如 Heart edge r full g1 0.1，closingWallPinch 2）：范围 2 不作用。范围 4/5 能到达（可见帧 65 → 44/48，峰值 7.1 → 3.4/3.2 px），但手感变（回弹 36.3/17.6/15.1/13.2，滞后 18.8；范围 5 配 over30 为 37.1/18.4/15.9/13.8，滞后 20.0）。**不可用**。

**建议**：默认保持关；先让用户上屏看候选的样子，再决定。

## 为什么关时逐位不变

- 选项为 0 时，新代码不执行（调用处先判 `membraneBendLimit > 0`）。
- 接触记录 `mouthContactNotesWanted` 里新增了 `|| membraneBendLimit > 0`，关时该项为假，记录的开关不变。
- 以上是 AU 的推理，**证据是 AU 对 `00fac376`、`18b97575`、`c8`、`c9`（即 `c13e883f` 的二进制）跑过的 ident-g，均 ALL IDENTICAL**。合入到别的基线上必须重跑。

## 接手步骤（按顺序，每步不过就停）

1. **〔2026-12-07 主线程已完成第 1、2、4 步〕** 两处缺陷都已修复：
   - 回滚快照现在捕获和恢复 `mouthFloor*` 的五项；新测试 `MouthContactNotesRollbackTests` 覆盖这一点。
   - 范围遍历两侧都走到 `.k`。依据：`armPoint` 返回的 `j` 是臂内最后一个顶点，`k` 是臂外第一个顶点，臂端点落在边 (j, k) 上，所以转角的跨度两侧都包括 `k`。帐篷遍历（`sb.j : sa.j`）是臂内权重，本来就对，没有改。
   - 冻结探针 `p-neckfix` 对 `p-a3bfac88`（源码同 421f0de1）跑 ident-g：**ALL IDENTICAL**，常数都对。
   - 第 4 步的六个套件加上新测试，共 7 个套件 34 项，全部通过。
   - **接手从第 5 步开始**（候选开的闸门）。原写法如下，供对照：

   **先修审查发现的两处缺陷**（都是小改动；写成对应的默认关路径内的修复，选项关时不得改变任何东西）：
   1. `mouthFloorContactNormal`、`mouthFloorContactStamp`、`mouthFloorContactKind`、`mouthFloorContactOffset` 与 `mouthFloorSubstep` 没有加进 `SoftBalloon.transactionalCapture()`（约 15569 行）。被重试的帧会读到过期的接触记录。这恰好影响范围 2 在扫窗帧里的行为。
      - 修法：加入捕获与恢复，写法照该函数里手工添加的其他项。
      - 通过判据：编译通过；ident-g 仍全同。
   2. 范围遍历（分支上约 17145 行：`let forward = side == 1, end = forward ? sb.k : sa.j`）两侧不对称。
      - 修法：改成 `end = forward ? sb.k : sa.k`。
      - 通过判据：编译通过。**先确认**：读懂 `sa`、`sb` 的含义再改，不确定就停下，在 HANDOFF 记下。
2. **构建探针并冻结**：按 takeover-guide.md 第 3 节。ident-g 关选项对 `2db9faf2` 的冻结探针（或最近的基线），**必须 `ALL IDENTICAL`**。
   - 不过：先查第 1 步的修改是否在关时有副作用。修不了就撤第 1 步，在 HANDOFF 记。
3. **合入（已完成，22:45 更正）**：主线程已在 `claude/2d-continuation` 上摘取前五个提交：`00fac376` → `4cbc13ac`，`7016a2b1` → `d7e29528`，`18b97575` → `70d9d415`，`31eed846` → `0fae8ac9`，`fa9e09b2` → `26f66402`。合入后的探针、ident-g 与测试结果见 HANDOFF-PROGRESS.md 当日最后一条与 takeover-guide.md 第 7 节。
   - **`c13e883f`（范围 4/5）没有合入，也不要合入**：它改变手感（见上文「地板上的结针」），只留在分支上作记录。
   - 因此第 1 步的两处缺陷修复**直接在 `claude/2d-continuation` 上做**，不要再回分支。行号以主线上的 `SoftBalloon.swift` 为准（用 `grep -n 'mouthFloorContactNormal\|end = forward' Sources/BalloonCore/SoftBalloon.swift` 定位）。
   - `SoftBalloon.swift` 合并时的冲突：主线同时保留了线程 BA 的 `selectedDryAreaCollapsed(rigid:environment:tensionScale:)` 与 AU 的无参 `selectedDryAreaCollapsed()`、`selectedDryNumericalAreas(in:)`、`selectedDryAreaCollapsed(in:)`，各自带一份结尾。改面积守卫时别把两者混成一个。
4. **既有测试**：`--filter 'WindowCrowdingUnionTests|WindowEdgeAnchorTests|ClosingWallPinchTests|FoldThroughTests|WindowLifecycleEventTests|WindowFrameInterpolationTests'`（套件名以代码里的为准，AU 记录的是 WindowCrowdingUnion+WindowEdgeAnchor 13 个、其余四个套件共 20 个）。
   - 判据：全部通过。
   - 注：AU 的第一次 filter 没匹配到任何测试（`ContactTests|NozzleSqueezeTests` 等名字不对）。先确认日志里确实有被筛中的套件，不要把「0 个测试」当作通过。
5. **〔2026-12-07 10:20 主线程已完成〕** 结果与脚本在 [data/investigations/neckspike-step5-20261207/](../../../data/investigations/neckspike-step5-20261207/README.md)。按下面的判据：
   - 手感不变：通过。
   - 外凸帧 1849 → 482（修前 495）：通过；峰值 9.7 → 7.7 px（修前 6.2）不升：通过。
   - rpop 没有新增拒帧：通过。仍是那一次被恢复的拒帧，与修前相同。
   - **Heart 接缝不大于基线：按样本加权均值不通过**（1.70 → 1.82 mm，修前 1.69）。逐例均值的平均持平（1.74 → 1.73），最坏单例最大 16.6 → 18.1 mm。
   - 结论不变：保持默认关，先上屏看。已写进待决定页第 7 项。第 6 步各项仍未查。

   原写法如下，供对照。

   **闸门，候选开**（修完缺陷之后重跑，旧数字作对照）：`bendlim=120,bendlimover=0,bendlimscope=2`。
   - feelknobs；vscore + vcmp；`matrix.sh rpop`；`matrix.sh wsweep`；侧压接缝（Heart、gdonut）。
   - 判据按 takeover-guide.md 流程 B，并对照上表：手感不变（37.1/18.5/15.6/13.0，滞后 19.2）；可见外凸帧与结针明显下降、峰值不升；Heart 接缝不大于基线（约 1.7 mm）；rpop 不新增拒帧。
   - **已知：上表的 rpop 本来就多一次恢复的拒帧（RC cover r g0 D0.4 f210）**。修缺陷后是否仍有，未知/待测。如实记录，不要为了消掉它去调旋钮（`bendlimmax`、`bendlimdepth`、`bendlimmerged`、`bendlimpress` 都试过，见「不要做的事」）。
6. **审查里「可信但未确认」的问题**（每个先写复现或探针再动手，见 takeover-guide.md 第 10 节；每个都是未知/待测）：
   - 面积守卫不检查每个环的绕向符号，翻转的 Donut/Treble 洞可能通过。
   - 帐篷里未被压住的顶点，在一个子步内可能留在窗口或墙内。
   - `teleport` 不写接触记录。
   - 很短的环（< 2 × 臂）两臂会重叠。
   - 省算力：没有任何顶点带窗口记录时提前返回。这是纯性能项，必须 ident-g 证实不改物理，开关两边都要对。
7. **交用户**：把第 5 步的数字写进待决定页第 7 项，附开发方建议（保持关；先上屏看候选），由用户决定默认。**不要自己改默认。**

## 已知的行为与风险

- 候选在 wsweep 里并非处处更好：51 个文件的峰值升高超过 2 px，94 个降低；Treble snap-l-full-g0-d0.2 的结从 0 变 11.7 px（该例中候选把球甩到了左屏边并在那里压扁，轨迹在 snap 处分叉）。
- rpop 的拒帧例是混沌的：基线与候选从 f150 起轨迹相差 2.5 mm，到 f209 相差最多 140 mm。每个滑动变体、面积守卫和 `bendlimmerged` 都仍会遇到它；只有 `bendlimpress=0` 能避开，但那样结针只从 1728 降到 1638。
- 地板上无窗口的结针（Heart 落下时结先着地并向左滑约 5 mm/帧）与参考手感里的 Round 结折叠属于同类，是产品取舍，由用户决定，不是本选项能修的。
- **不要做的事**：
  - 不要把候选改成默认，也不要改范围枚举的含义；
  - 不要用范围 4/5 或范围 0（改手感）；
  - 不要用 `bendlimdepth`（实测负面）；
  - 不要为消除 rpop 的那一次拒帧再加规则或调旋钮；时间盒规则见 takeover-guide.md 第 10 节；
  - 第 11.4 节列出的死路（`mcap`、`gasAreaMouthRigid`、`mfloor`、可见转角上限、`asarc`、`areasmooth` 12、窗面并点留最小间距、颈目标随颈弯、喉道面积下限、整环凹角裁剪）不要重做；
  - 不要碰 BalloonBox 项目的任何文件或进程。
