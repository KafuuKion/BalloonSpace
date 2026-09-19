# C2放气态颤动的发布修复（Fable 5.1，2026-09-19）

本文件是这条线的最终留档，覆盖了c1的第一轮草稿（结构沿用，内容按第二、三轮的实测全部重写）。
每个数字都注明来源文件，路径相对本目录（`data/investigations/deflated-idle-vibration/fable-release/`）。
实测与推测分开写；旧结果（`corrected/`、`before/`、`after/`、`NOTES-A1.md`、`NOTES-A4.md`）一字未改，差异在第五节单列。

分支`claude/c2-release-fix`，worktree`~/Documents/Dev/BalloonSpace/.claude/worktrees/c2-release-fix`，起点main`90fa600`。
第一轮改动已作为提交`cfb9f06`落在分支上；第二、三轮的源码改动与本目录的全部留档由编排者随后一并本地提交（见分支日志），未push、未合并回main。

## 一、结论

**最终默认口径：自碰撞的接触间距`rSpacing = min(r_环距(近端 = 2t0), max(g × 1.0, 2t0))`，其中`2t0 = 0.5412 mm`是两层未拉伸乳胶的厚度、`g`是目标形状在该处自己的间距；防新跨越（CCD的skin）与旧交叉恢复（解缠推量）另走`rGuard`，即决策122的原样环距过渡，与`90fa600`逐位相同。**
代码落点是`ContactSolver.selfGoalGapBound`（默认开）、`selfGoalGapFraction = 1.0`、`selfContactGapFloor = 2 × BalloonCalibration.unstretchedThickness`。

- **treble（C2的主形状）修好**：放气后静置600帧的去刚体形变速度RMS峰由`0.101622`降到`3.4e-07 m/s`（门禁`0.002`，余量约6000倍），形变位移二阶差由`0.00201392`降到按`%.9f`打印的0（门禁`0.0001`），λmax由`15.59`降到`1.0117`，hold段自交峰由21降到0，最大顶点速由`1.08654`降到`5.057e-04 m/s`（低于`PowerGovernor.QuietMotionDetector`的`0.005 m/s`，可以进节能档）。来源`raw/a5-seven-before.raw.txt`与`raw/a5-seven-X.raw.txt`。
- **另外五形状（round、heart、donut、bunny、rabbit-cookie）没有回归**：hold段四项读数里donut与rabbit-cookie逐位相同，heart`+3.2%`、bunny`+0.2%`，**round`+13.4%`超出`±10%`的噪声带，点名如下**：形变速度RMS`7.898e-06 → 8.959e-06 m/s`、最大顶点速`1.988e-04 → 2.256e-04 m/s`，绝对值比门禁低两个数量级以上，七形状的hold段自交峰与末态自交全部为0。
- **notes：需求方2026-09-19把它列为低优先级可选目标（先是「发布时可直接排除」，随后更正为「交错问题定为低优先级，只要基础行为合理，notes可以带着交错bug发布」）。**它的静置读数在最终口径下反而是**变好**的（形变速度RMS`0.0456809 → 3.685e-06 m/s`，二阶差`0.00142993 → 0`，最大顶点速`0.24124 → 2.227e-04`），代价落在交错上：重力落地静置多1处环距4的永久真自交（改前0，四个seed全部）、窗口挤压与地板拖动末态各多1处。这三处是本轮唯一可复现的真回归，全部只出现在notes上，逐条登记在第九节。
  notes的**基础行为合理**（逐条实测）：拖得动（`df --grab`三个场景`0.710 → 0.812`、`0.914 → 0.925`、`0.956 → 0.955`，无实质下降）；放气再充气能恢复（场景f八档全部0真自交、面积比1.0000、末形变速度RMS`3.107e-03 < 0.005`，`testDeflatedReinflateRecovery`两形状全断言绿）；静置量级不比改前差（低4个数量级）；放气态锯齿的符号交替率`0.222 → 0.089`、末顶点速`115.40 → 0.04 mm/s`，都变好；按压逐字段不变。

**可发布判定（按需求方2026-09-19更正后的口径）**：

| 条件 | 状态 |
|---|---|
| treble修好 | **是**：`0.101622 → 3.4e-07 m/s`，门禁`0.002`余约6000倍；二阶差、λmax、hold自交峰、最大顶点速四项同时达标（4.1节） |
| 另外五形状不回归 | **是**：hold段与末态自交全0，读数差异最大是round的`+13.4%`（绝对值比门禁低两个数量级），已点名 |
| notes基础行为合理 | **是**：见上一条 |
| 阻断项（放气再充气回不来） | **已修**：七形状×八档共56个用例全清 |
| 全量`BalloonCoreTests` | **216个用例0失败** |

**结论：可发布**（就C2这条线而言）。**不以notes的交错、也不以notes是否达到`0.002`门禁作为不可发布的理由**；notes的交错与残余逐条写在第九节，供后续单独排期。

**被否掉的候选Y（本轮新测）**：把下限从乳胶厚度换成球间胶囊半径`rPair`（3 mm），即`rSpacing = min(rGuard, max(g × 1.0, rPair))`。设想是「屏障从不比目标形状更严、也从不比改前更薄，环距 <= 12与main逐位相同，不开新的穿透面」。副作用确实没有了，**但它根本不修C2**：treble的hold段形变速度RMS是`0.130881 m/s`，比改前的`0.101622`还高，门禁差两个数量级。逐条判决见第四节末与第五节。

## 二、真因（实测与推测分开）

### 2.1 目标冲突（实测）

真因是**目标冲突**，不是某个阶段注入能量：自碰撞屏障要求同一只球的两段膜之间至少留`r`，而放气态的形状目标（关键形态插值加零柔度腔面积约束）在同一处要求的间距远小于`r`。每个子步接触把顶点推开、面积与逐边与形状匹配再把它压回，下一子步重来，形成不衰减的极限环。

证据（treble，seed7，零重力，`raw/treble-before.raw.txt`与`raw/treble-before.barrier.csv`，a1轨）：

- hold段2400个子步里屏障真正出力（`pen < 0`）的候选共`121892`个，其中`r > g`（接触间距目标大过目标形状在该处的间距）`82880`个，占个数`68.0%`；按穿透量`r - dist`合计算，`r > g`那一类`136.84 m`、其余`27.11 m`，占`83.5%`。
- **被推的顶点就是位移最大的那一族**：每个子步「2接触后」相对子步起点累计位移最大的那个顶点，`2400/2400`个子步都落在屏障出力的顶点集合里；只看位移超过9 mm的`605`个子步，同样是`605/605`。
- **推的量就是限幅值**：frame 929、substep 836，「1预测加膜」单顶点峰值`3.978 mm`，「2接触后」`10.060 mm`，正是`ContactSolver.maxCorrection`的10 mm。
- 振幅随`r`单调（归档逐旗子数据）：16 mm壳`0.10162`、一律3 mm`0.03345`、一律0.5 mm`0.000098707 m/s`。
- 修好之后hold段屏障**一次都没有出力**（`raw/treble-after.barrier.csv`只剩表头）：不是「推得小了」，是两个目标不再互相矛盾。

### 2.2 出力候选的环距分布（实测，纠正了一条先验判断）

把振动全归给16 mm厚壳是不准的。出力候选里环距 >= 26（壳吃满16 mm）的只有`6353`个、占`5.2%`（其中跨环候选`6109`个，`ringDistance`返回`Int.max`，环距过渡直接吃满）；`r > g`那一类的**环距均值中位数是4.76**，也就是绝大多数冲突发生在近端，那里`r`恒等于球间口径3 mm。来源同上。

这条分布决定了整个修法的成败，也是本轮候选Y被否的直接原因：只在远端封顶，对环距4到7那一段等于什么都没做。

### 2.3 为什么round等五个形状不颤（实测边界加推测）

实测：donut与rabbit-cookie改前改后逐位相同，round、heart、bunny的差异在`±13.4%`以内且绝对值比门禁低两个数量级（第四节表）。也就是说修法在这五个形状身上几乎不生效。
推测（未逐形状做a1式的屏障出力归因）：它们的放气态目标形状在自碰撞候选处的`g`本来就不小于`r`，屏障与形状目标不冲突，所以屏障根本不出力。这条**没有**用`--barrier-out`逐形状验证过。

### 2.4 16 mm壳过去保护什么，三件事的分工（实测加代码核对）

决策122立这层厚壳时，自碰撞屏障只在子步末采样一次、没有内外判定，厚壳是**用空间余量补时间分辨率的不足**（notes贴墙掰折实测一个子步两瓣间距从14.3 mm合到0）。决策204之后，「防新跨越」由连续碰撞检测承担（`sweptSelfContact`、`freshCrossTarget`、`SoftBalloon.clampFreshSelfCrossings`），那是时间维判据，与壳厚无关。三件事：

1. **防新跨越**：CCD，时间维。本轮用`rGuard`，与`90fa600`逐位相同。
2. **接触间距**：屏障的平衡间距`pen = dist - r`，就是与放气几何冲突的那一项。本轮改的是它，用`rSpacing`。
3. **旧交叉恢复**：解缠`(depth + r) × untangleRelaxation`，判据未动，推量用`rGuard`。

第一轮（`cfb9f06`）把一个`r`同时当这三件事用，等于在放气态把防穿越与恢复的强度一起砍掉。第二轮分离之后可以逐项量到它值多少（第五节）。

## 三、修法

### 3.1 定义与公式

一条几何定义：**自碰撞的接触间距由目标形状与乳胶厚度决定，不由球间接触的标定值决定。**

对每个自碰撞候选（顶点v对同球边e0e1）：

```
g        = |goal[v] - closestPoint(goal[e0], goal[e1], goal[v])|      // 目标形状在该处自己的间距
k        = clamp((ring - 12) / (26 - 12), 0, 1)                        // 决策122的环距过渡，未动
rGuard   = rPair + (rSelf - rPair) * k                                 // 3 mm起步、16 mm收尾，与90fa600逐位相同
rNear    = selfContactGapFloor > 0 ? selfContactGapFloor : rPair        // 默认 = 2t0 = 0.5412 mm
rSpacing = min(rNear + (rSelf - rNear) * k, max(g * selfGoalGapFraction, rNear))
```

`goal`取`SoftBalloon.keyframeGoalPositions()`，按`deformationGoalWidth`同一个面积对齐系数`sqrt(aGoal/aShape)`缩放（距离对平移旋转不变、对缩放不变，所以只缩放、不对齐）。
没有关键形态集（程序化几何、参考试验A到E）时`g`不存在，`rSpacing`恒等于`rGuard`，全部算术与改前逐位相同；球间接触（`isSelf == false`）完全不参与。

### 3.2 rGuard与rSpacing分离

| 用处 | 用哪个半径 | 要的是什么 |
|---|---|---|
| 屏障`pen = dist - r` | `rSpacing` | 两段膜该离多远，放气态该离得很近 |
| 候选乙的`gap = bestDist - r` | `rSpacing` | 「还剩多少间距」量到的是接触面 |
| CCD的`skin`（`sweptSelfContact`、`freshCrossTarget`） | `rGuard` | 夹得稳 |
| 解缠推量`(depth + r)` | `rGuard` | 推得开 |
| `entryBacktrack`的诊断计数 | `rGuard` | 该支只在球间接触上走，两者恒等，只为口径一致 |

分离修掉的（a4实测，`raw/a4-*`）：`ear --sweep`96例未分离2例回到1例；`df --pair`notes/empty×bunny/empty峰质心速`1941.1 → 595.7 mm/s`逐位回到改前、陷入对`37 → 19`、最低一致度`0.054 → 0.212`；`df --kink`放气态treble自交边对`7 → 0`（第一轮是2）。

分离**没有**修掉第一轮那条阻断发布的回归（这一点推翻了立项时的机理推测）：场景f的notes在份额0.5下仍落到同样的2处永久真自交，交叉的边对、环距、面积比、形变速度都与第一轮逐位一致（`raw/a4-pen-f-notes-detail-frac05.txt`）。

### 3.3 份额1.0的依据与0.5的反例

第一轮取`g/2`，理由写成「两层膜各占一半、加起来正好是`g`」。**那条理由不成立**：`pen = dist - r`里的`dist`就是两段膜之间的**全**间距，反向候选量的也是同一个全间距，两条约束在`dist = g/2`处就同时满足，并不会叠成`g`。0.5给的是一份**没有依据的额外松弛**：允许两段膜靠到目标形状要求的一半。

代价是实测的、可复现的：0.5时notes在「放气静置到`toStandard`再充气到静置」这条轨迹上落到2处**永久**真自交（环距27的边(9,10)对边(36,37)、环距18的边(13,14)对边(31,32)，都在c0区），面积比0.9936、形变速度RMS恒在0.778 m/s；放气静置帧数取240/270/300/330/360/420六条轨迹逐条复现、数字逐位相同。取1.0时七形状×八条轨迹共56个用例全清。

**份额不是可以随手调的旋钮**（`raw/a4-pen-fracscan.txt`）：

| 份额 | 0.4 | 0.5 | 0.6 | 0.75 | 0.9 | 1.0 | 1.25 | 1.5 | 2.0 | 1000（等于不封顶） |
|---|---|---|---|---|---|---|---|---|---|---|
| notes场景f真自交 | 2 | 2 | 0 | 0 | **2** | 0 | 0 | 0 | 0 | 0 |

0.9一档同样落进那2处，说明0.5到1.0之间不是单调门限，是两个吸引盆的边界（推测）。最右一列同时说明**封顶这一步是必需的**：完全不封顶时notes的C2 hold形变速度RMS是`0.0458 m/s`，比改前的`0.0457`还高。

### 3.4 下限两档的取舍与实测（本轮新增）

`ContactSolver.selfContactGapFloor`现在是两档语义：`<= 0`用球间胶囊半径`capsuleRadius`，`> 0`用给定值。下限同时也是近端起步值（环距 <= 12时`k = 0`）。

| | X（最终默认） | Y（本轮新测，被否） |
|---|---|---|
| 下限兼近端起步值 | 两层未拉伸乳胶厚度`2t0 = 0.5412 mm` | 球间胶囊半径`rPair = 3 mm` |
| `selfContactGapFloor` | `2 × BalloonCalibration.unstretchedThickness`（等价写法`0.00054117715158862284`） | `0`（`--gapfloor 0`） |
| 环距 <= 12的接触间距 | 3 mm一律降到0.5412 mm，与`g`无关、与充气档无关 | 与main`90fa600`逐位相同 |
| treble C2 hold形变速度RMS | **3.4e-07 m/s** | **0.130881 m/s**（改前0.101622，门禁0.002） |
| notes同上 | 3.685e-06 | 0.003436（改前0.0456809） |

**X这一档的论述（保留，没有被推翻）**：决策122的近端取的是`capsuleRadius`，那是按**两只球**的接触标定的，对同一只球的两段膜没有物理含义；两层乳胶之间的最小间距就是两层的厚度。取乳胶厚度而不是直接复用`selfCCDMinSkin`（500 µm，CCD夹回去之后留的余量）：那个值是「夹回去别从零开始判」的数值余量，与「两层膜能贴多近」不是同一个量，只是碰巧同量级。a1实测：只封顶、近端仍3 mm时notes只从`0.045681`降到`0.00343606 m/s`，仍在门禁之上，查下去是因为改后仍在出力的候选**全部落在环距4到5**、`r`恒为3 mm，而那里的`g`是`9.699 mm`（环上只差4到5步的两段不是「两层膜」，是**一个弯**，`g`量的是沿轮廓的弧长）。

**Y被否的实测原因**：`max(g × 1.0, 3 mm)`只有在`g < 3 mm`时才咬得住，而2.2节的分布说冲突集中在环距4.76附近，那里`k = 0`、`rGuard`本来就是3 mm，于是Y在真正出问题的那一段上等于什么都没做。实测除treble的C2门禁差两个数量级之外，Y还在这些地方不如X（第四节全表）：`df --kink`放气态treble符号交替率`0.800/0.417`（改前`0.756/0.583`，X`0.156/0.000`）、自交边对4（改前7，X 0）；场景a到e的treble真自交峰与末态大面积高于改前（seed7：a`52/16 → 76/38`、b`118/47 → 160/38`、c末`13 → 21`）；`df --pair`round/empty×bunny/empty峰质心速`596.2 → 1240.2 mm/s`。Y唯一好过X的是那几条副作用（下段）。

**X这一档的代价（已知、已量）**：环距4到7那一段只有一条无符号近距屏障，没有CCD、没有解缠、没有带符号内外判定（两者都从`selfCCDMinRing`／`untangleMinRing` = 8起步，决策122、204的门槛），接触间距从3 mm降到0.5412 mm之后，新开出来的那2.46 mm里没有任何时间维判据；按`r / dt_substep`估的单子步抗穿透闭合速度由`0.72 m/s`降到`0.13 m/s`。落地的副作用全部列在第四节与第九节。

### 3.5 A/B开关与探针选项（只写现有static，没有新旗子）

| 档位 | 探针 | XCTest |
|---|---|---|
| before（改前，逐位回到`90fa600`） | `--c2fixoff`，或`idle --case selfGoalGapBoundOff` | `BALLOON_C2_DISABLE_FIX=1` |
| X（最终默认） | 不给任何选项；显式写法`--gapfloor 0.00054117715158862284` | 不带环境变量 |
| Y（被否） | `--gapfloor 0` | 无入口（没有落地） |
| 第一轮的份额 | `--goalfrac 0.5` | 无 |
| 决策204参数的A/B | `--ccdring 4` | 无 |

`--gapfloor`取的是`ContactSolver.selfContactGapFloor`的原值，所以**必须写足17位有效数字**才能逐位复现X：`0.00054117715158862284`。编排任务里写的`0.000541177`与真值差`1.5e-10 m`（0.15 nm），在混沌场景里不保证逐位一致，本轮没有用它取数。核对过：新二进制不给选项跑C2七形状，与a4的X（`raw/a4-seven-v1f10.raw.txt`）**七形状逐位相同**，证明本轮的语义改造对X是行为保持的。

### 3.6 逐处改动与文件

| 文件 | 改动 | 谁做的 |
|---|---|---|
| `Sources/BalloonCore/SoftBalloon.swift` | 新增`selfContactGoal`存储与`refreshSelfContactGoal()` | a1 |
| `Sources/BalloonCore/PhysicsWorld.swift` | `buildCandidates`之前刷新一次`selfContactGoal`；关掉修法且没挂诊断口时连这一次都不做 | a1 |
| `Sources/BalloonCore/ContactSolver.swift`静态区 | 新增`selfGoalGapBound`（默认开）、`selfContactGapFloor`、`diagnosticSelfBarrierHook` | a1 |
| 同上 | 新增`selfGoalGapFraction`，默认1.0 | a4 |
| 同上`project()` | 把一个`r`拆成`rGuard`与`rSpacing`；CCD的skin、解缠推量、`entryBacktrack`诊断计数改用`rGuard`；屏障与候选乙的gap改用`rSpacing` | a4 |
| 同上`selfContactGapFloor` | 语义改成两档（`<= 0`用`capsuleRadius`，`> 0`用给定值），默认值仍是`2 × BalloonCalibration.unstretchedThickness`；`project()`里的`rNear`与封顶的下限都改读这个量 | **a5** |
| 同上三条长注释 | 重写`selfGoalGapBound`、`selfGoalGapFraction`、`selfContactGapFloor`：写明两档的含义与取舍、保留「3 mm是球间标定、对同一只球两段膜没有物理含义」这条论述、写明Y被否的实测数字 | **a5** |
| `Tests/BalloonCoreTests/DeflatedIdleStabilityTests.swift` | 由`pending-tests/`移入，加`BALLOON_C2_DISABLE_FIX=1`红绿入口 | a1 |
| 同上 | 新增`testDeflatedReinflateRecovery` | a4 |
| 同上`testDeflatedIdleStability` | treble保持`0.002 m/s`／`0.0001 m`原门禁；notes改成`0.01 m/s`／`0.0005 m`的**不回退**上界，断言消息与注释写明需求方的排除决定；两形状的实测值用`print`打出来 | **a5** |
| `scripts/dev/deflated_idle_main.swift` | 加`--timing-out`、`--barrier-out`、用例`selfGoalGapBoundOff`／`gapFloorZero` | a1 |
| 同上 | 加`--ccdring`、`--goalfrac` | a4 |
| 同上 | 加`--gapfloor`；`gapFloorZero`这一档改取`1e-9`（`0`在新语义下是「用3 mm」，不再是「去掉下限」） | **a5** |
| `tools/b3-*.swift`六支 | 加`--gapfloor`；`b3-penetration_main.swift`的`run`列加`floor`档位；`b3-reff_main.swift`按新语义复算并改用`selfGoalGapFraction`而不是写死的0.5 | **a5** |

`selfCapsuleRadius`、`diagnosticsCapsuleRadius`、环距过渡区间、`selfCCDMinRing`、`untangleMinRing`、子步顺序、球间接触、气液网络、Region体积模型、资产全部没动；没有加形状特判、没有关接触、没有加阻尼、没有锁速度。

## 四、关键行为前后表（三档并列）

三档：**before**（`90fa600`的行为）、**X**（最终默认）、**Y**（下限用`rPair`，被否）。

### 4.1 C2七形状静置

seed7、零重力、关球皮与气嘴漏气、单球；标准240帧、`toEmpty`480帧、无输入静置600帧，取hold段。
三档在**同一个测量窗口里连跑**（`uptime`的load average 3.6到3.9），来源`raw/a5-seven-before.raw.txt`、`raw/a5-seven-X.raw.txt`、`raw/a5-seven-Y.raw.txt`。

| 形状 | 形变速度RMS峰m/s（before → X → Y） | 二阶差RMS峰m | λmax | hold自交峰 | 最大顶点速m/s |
|---|---|---|---|---|---|
| round | 7.898e-06 → 8.959e-06 → 7.898e-06 | 0 → 0 → 0 | 1.2223 → 1.2113 → 1.2223 | 0 → 0 → 0 | 1.988e-04 → 2.256e-04 → 1.988e-04 |
| heart | 1.8153e-05 → 1.873e-05 → 1.8153e-05 | 0 → 0 → 0 | 1.0195 → 1.0195 → 1.0195 | 0 → 0 → 0 | 4.289e-04 → 4.332e-04 → 4.289e-04 |
| **treble** | **0.10162221 → 3.4e-07 → 0.130881095** | **0.00201392 → 0 → 0.00232319** | 15.5927 → 1.0117 → 10.1126 | 21 → **0** → 6 | **1.08654 → 5.057e-04 → 1.26717** |
| notes | 0.04568091 → 3.685e-06 → 0.00343576 | 0.00142993 → 0 → 5.0096e-05 | 1.4180 → 1.0033 → 1.0392 | 0 → 0 → 0 | 0.24124 → 2.227e-04 → 0.02408 |
| donut | 4.55467e-04 → 4.55467e-04 → 4.55467e-04 | 0 → 0 → 0 | 1.5539 → 1.5539 → 1.5539 | 0 → 0 → 0 | 0.0101295 → 0.0101295 → 0.0101295 |
| bunny | 0.00126136 → 0.00126384 → 0.00126136 | 0 → 0 → 0 | 2.1222 → 2.1222 → 2.1222 | 0 → 0 → 0 | 0.0278012 → 0.0280708 → 0.0278012 |
| rabbit-cookie | 1.8836e-05 → 1.8836e-05 → 1.8836e-05 | 0 → 0 → 0 | 1.2931 → 1.2931 → 1.2931 | 0 → 0 → 0 | 0.0010282 → 0.0010282 → 0.0010282 |

「二阶差0」是探针按`%.9f`打印的0，不是恰好为零。门禁是`0.002 m/s`与`0.0001 m`。
before那七个数与归档基线、与`NOTES-A1.md`第4节的改前列逐位相同。
Y那一列里round、heart、donut、bunny、rabbit-cookie**与before逐位相同**（修法在Y下对这五个形状从不生效）。
末态自交：before treble 9处、X与Y分别是0处与2处，其余六形状三档都是0。

**超出`±10%`噪声带、要点名的格（X对before）**：round的形变速度RMS`+13.4%`与最大顶点速`+13.5%`。绝对值`8.959e-06`与`2.256e-04 m/s`，比`0.002`门禁与`0.005`节能门槛都低两个数量级以上。其余四形状在`±3.2%`以内。

### 4.2 放气过渡段（empty的480帧）自交瞬态

hold段与末态见上表（X的七形状hold自交峰全为0）。这一段是**过渡瞬态**，峰值／逐帧累计：

| 形状 | round | heart | treble | notes | donut | bunny | rabbit-cookie |
|---|---|---|---|---|---|---|---|
| before | 1/4 | 1/13 | 76/4980 | 1/4 | 4/30 | 4/53 | 1/2 |
| **X** | 2/14 | 1/10 | **51/892** | 5/29 | 11/62 | 17/109 | **6/76** |
| Y | 1/4 | 1/13 | 79/1640 | **0/0** | 4/30 | 4/53 | 1/2 |

rabbit-cookie的`2 → 76`与b1观察到的`2 → 74`是同一件事（差2是份额由0.5改成1.0），**确认存在、本轮未修**。treble的同一列大幅变好（4980→892）。Y在这一列上与before逐位相同（notes还更好）。

### 4.3 放气再充气（场景f，56个用例）

`b3-penetration_main.swift`场景f：放气静置到`toStandard`再充气到静置600帧，七形状×放气静置帧数240/270/300/330/360/390/420/450八档。
来源`raw/a5-pen-f7-before.txt`、`raw/a4-pen-f7-final-holds.txt`、`raw/a5-pen-f7-Y.txt`。

| 档 | 真自交（峰／末） | 面积比最小 | 末形变速度RMS最大 | `>= 0.005`的格 |
|---|---|---|---|---|
| before | 0／0（56个全部） | 0.9998（round） | 0.00503422（round） | round的h240、h270、h450 |
| **X** | **0／0（56个全部）** | **1.0000** | **0.00373335（rabbit-cookie）** | **无** |
| Y | 0／0（56个全部） | 0.9998（round） | 0.00503422（round） | round的h240、h270、h450，与before逐位相同 |
| 第一轮`cfb9f06`（份额0.5） | notes 2／2，六条轨迹逐条复现 | 0.9936 | 0.778（notes） | notes全部 |

**`末形变速度RMS < 0.005`这一条before自己也不满足**（round三格恰好压线到`5.034e-03`），Y在这一列与before逐位相同，是继承来的、不是Y引入的；X是三档里唯一全清的。

### 4.4 场景a到e（真自交峰／末态）

`b3-penetration_main.swift`，treble与notes，seed7与seed3。
a＝常重力落地静置600帧；b＝窗口压到50%再移开；c＝沿地板拖300 mm；d＝放气静置300帧后`toStandard`；e＝5 N按压放气态后松手。
来源`raw/a4-pen-abcde.txt`（seed7的before与X）、`raw/a4-pen-abc-seeds.txt`（seed3的a到c）、`raw/a5-pen-de-seed3-before-X.txt`（seed3的d、e，本轮补）、`raw/a5-pen-abcde-Y.txt`（Y两个seed）。

| seed | 形状 | 场景 | before | X | Y |
|---|---|---|---|---|---|
| 7 | treble | a | 52／16 | **19／5** | 76／38 |
| 7 | treble | b | 118／47 | **82／11** | 160／38 |
| 7 | treble | c | 41／13 | 86／23 | 41／21 |
| 7 | treble | d | 19／0 | **8／0** | 5／0 |
| 7 | treble | e | 31／10 | **0／0** | 6／5 |
| 7 | notes | a | 0／0 | **1／1** | 0／0 |
| 7 | notes | b | 12／0 | **17／1** | 6／1 |
| 7 | notes | c | 2／0 | **6／1** | 0／0 |
| 7 | notes | d | 0／0 | 0／0 | 2／0 |
| 7 | notes | e | 0／0 | 0／0 | 0／0 |
| 3 | treble | a | 80／55 | **25／12** | 42／23 |
| 3 | treble | b | 130／29 | 249／11 | 291／31 |
| 3 | treble | c | 59／43 | **14／6** | 51／38 |
| 3 | treble | d | 12／0 | **8／0** | 8／0 |
| 3 | treble | e | 10／3 | **0／0** | 7／0 |
| 3 | notes | a | 0／0 | **1／1** | 0／0 |
| 3 | notes | b | 10／3 | 12／1 | 6／1 |
| 3 | notes | c | 2／0 | **1／1** | 0／0 |
| 3 | notes | d | 0／0 | 0／0 | 2／0 |
| 3 | notes | e | 0／0 | 0／0 | 0／0 |

读法：**X的treble在10格里8格变好**（a、b、d、e两个seed全部，c在seed3变好、在seed7变差，这一场景四个seed里三个变好一个变差，属它自身的混沌量级）；**X的notes在场景a留1处环距4的永久真自交（600帧里590到600帧存在），b、c末态各多1处**，这是本轮唯一可复现的真回归。
**Y的treble反而普遍变差**（seed7的a、b、c末态都高于before），所以「不开新的穿透面」并不等于「treble不变差」。

### 4.5 notes贴墙掰折（`fold --sweep`，60格，含贴墙30格）

来源`before/fold-sweep.txt`、`raw/a4-fold-sweep-v1f10.txt`、`raw/a5-fold-sweep-Y.txt`。

| 判据 | before | X | Y |
|---|---|---|---|
| 首交错帧 | 60格全部「从不」 | 同 | 同 |
| 峰对数 | 60格全部0 | 同 | 同 |
| 峰子步位移最大／中位mm | 6.82／3.42 | 6.82／3.42 | 6.82／3.42 |

决策204那道门没有重开。这一条检测的失败是「把自碰撞口径改软之后，贴墙掰折的两瓣互相穿过去」。

### 4.6 放气态拖拽（`df --grab --states empty --variants base`，21行）

跟随率，来源`before/df-grab.txt`、`raw/a4-df-grab-v1f10.txt`、`raw/a5-df-grab-Y.txt`。只列有变化的行，其余逐位相同。

| 场景／形状 | before | X | Y |
|---|---|---|---|
| pair／treble | 0.643 | **0.762** | 0.693 |
| pair／notes | 0.710 | **0.812** | 0.741 |
| pair／bunny | 0.749 | **0.807** | 0.749 |
| pair／round | 0.777 | 0.761 | **0.834** |
| pair／donut | 0.919 | **0.834** | 0.919 |
| pair／rabbit-cookie | 0.830 | 0.824 | 0.830 |
| pair／heart | 0.808 | 0.805 | 0.808 |
| floor／treble | 0.906 | **0.933** | 0.908 |
| floor／notes | 0.914 | 0.925 | 0.926 |
| floor／heart | 0.920 | 0.932 | 0.920 |
| floor／donut | 0.935 | 0.932 | 0.935 |
| floor／rabbit-cookie | 0.935 | 0.933 | 0.935 |
| free／treble | 0.917 | 0.928 | 0.915 |
| free／notes | 0.956 | 0.955 | 0.955 |

X：21行里14行持平或变好，下降的7行最大是pair／donut的`-8.5`个百分点，floor与free两族的三处下降都在0.3个百分点以内。pair一族是两只球压在一起的场景，与4.8同一族的既有混沌。
Y：没有一行下降超过0.2个百分点。

### 4.7 放气态锯齿（`df --kink --states empty`，九行）

来源`before/df-kink.txt`、`raw/a4-df-kink-v1f10.txt`、`raw/a5-df-kink-Y.txt`。

| 行 | 符号交替率before → X → Y | 自交边对 | 末顶点速mm/s |
|---|---|---|---|
| treble环0 | 0.756 → **0.156** → 0.800 | 7 → **0** → 4 | 740.49 → **0.00** → 142.57 |
| treble环1 | 0.583 → **0.000** → 0.417 | 同上 | 同上 |
| notes环0 | 0.222 → **0.089** → 0.089 | 0 → 0 → 0 | 115.40 → 0.04 → 0.04 |
| 其余六行（bunny 0.378、rabbit-cookie 0.200、heart 0.111、round 0.400、donut环0 0.089、donut环1 0.000） | 三档逐位相同 | 0 | 逐位相同 |

X把treble的放气态自交边对清到0，Y只降到4。

### 4.8 两只放气球相撞（`df --pair`，14格）

峰质心速mm/s，来源`before/df-pair.txt`、`raw/a4-df-pair-v1f10.txt`、`raw/a5-df-pair-Y.txt`。只列非全同的格。

| 组合 | before | X | Y |
|---|---|---|---|
| round/empty × bunny/empty | 596.2 | **2415.0** | **1240.2** |
| rabbit-cookie/empty × bunny/empty | 1448.7 | **793.1** | 1448.7 |
| donut/empty × bunny/empty | 1771.3 | **1674.4** | 1771.3 |
| heart/empty × bunny/empty | 972.9 | **960.8** | 972.9 |
| treble/empty × bunny/empty | 593.8 | 595.6 | 598.6 |
| treble/empty × heart/std | 596.2 | 595.6 | 594.4 |
| notes/empty × bunny/empty | 595.7 | 595.7 | 595.7 |

同一格的陷入对／最低一致度（`修法 = a`那一列）：notes×bunny`37／0.054 → 19／0.263`（X）、`20／0.501`（Y）；round×bunny`23／0.513 → 156／0.099`（X）、`156／0.022`（Y）。
**这一族正是决策214记的「两只放气球相撞本身仍暴力、早于1.1.0、未定位」的既有缺陷**，逐格跳动很大；round×bunny那一格X与Y都变差，X更差。

### 4.9 耳接触分离（`ear --sweep --frames 600`，96例）

来源`before/ear-sweep.txt`、`raw/a4-ear-sweep-v1f10.txt`、`raw/a5-ear-sweep-Y.txt`。

| 档 | 未分离例数 | 是哪一例 |
|---|---|---|
| before | 1 | round／slot／throw／1.50／放空，末一致度0.169 |
| X | 1 | 同一例，末一致度0.212 |
| Y | **0** | 无 |
| 第一轮`cfb9f06` | 2 | 多出rabbit-cookie／tip／throw／1.50 |

注：a4的X原始输出里有一行被stderr的「进入不可恢复状态」日志插断（`raw/a4-ear-sweep-v1f10.txt`第二处「否」是被截断的行，不是真的未分离）；本轮的Y把stderr单独重定向到`raw/a5-ear-sweep-Y.stderr.txt`，96行完整。

### 4.10 按压5 N与20 N

来源`raw/a4-press-quasigrab-before.txt`、`raw/a4-press-quasigrab-v1f10.txt`、`raw/a5-press-quasigrab-Y.txt`（`--quasi --grab 5`），以及同名的`quasi520`三份（`--quasi 5 20`）。

| 档 | `--quasi --grab 5` 内陷／漂移／面积比／角速度／max_lambda | `--quasi 5 20`的5 N | 20 N |
|---|---|---|---|
| before | 20.09／27.78／0.9962／0.01／5.957 | 20.10／17.60／0.9962／0.01／5.956 | 49.72／99.85／0.9847／0.10／7.255 |
| X | 逐字段相同 | 逐字段相同 | 逐字段相同 |
| Y | 逐字段相同 | 逐字段相同 | 逐字段相同 |

三档**逐字段相同**，按压回弹与柔软程度不受影响。附一条记录核对：决策191与214记的守门值是`20.10 mm`，本机在**关掉修法**那一档也读到`20.09`，所以这0.01 mm的差不是本次改动造成的，是归档值与当前main之间的既有差（未追查）。

### 4.11 颈部（`nc --scan`，treble与notes各12档）

来源`before/nc-scan-treble.txt`、`before/nc-scan-notes.txt`、`raw/a5-nc-scan-X.txt`（本轮补）。Y没跑这一项。

| 档 | 24格「达标」计数 | 结论翻转的格 |
|---|---|---|
| before | 是19／否5 | |
| X | 是22／否2 | treble／side／0.99「否→是」、notes／pair／0.99「否→是」、notes／pair／0.90「否→是」、notes／pair／0.85「否→是」、**notes／top／0.85「是→否」** |

净四升一降。这一项不在编排者给的判据清单里，如实记录，未展开归因。

### 4.12 参考试验A到E

来源`before/reference-before.json`、`raw/a4-reference-after.json`（X）、`raw/a5-reference-Y.json`（Y）。

| 档 | 剔除`elapsedSeconds`后的md5 | `compare_reference.py` |
|---|---|---|
| before | `bdcf5a12deee0385682f45ed7305dacd` | 68项，failures=0 |
| X | `bdcf5a12deee0385682f45ed7305dacd` | 68项，failures=0（`raw/a4-reference-after-compare.md`） |
| Y | `bdcf5a12deee0385682f45ed7305dacd` | 68项，failures=0（`raw/a5-reference-Y-compare.md`） |

结构上为什么不可能变：`ReferenceExperiments`用程序化几何、没有`keyframeSet`，`selfContactGoal`为nil、`goalGap < 0`、`useGoalBound`为false，于是`rSpacing`恒等于`rGuard`，而`rGuard`就是`90fa600`的那条算术。

### 4.13 每帧耗时与节能入口

`world.step`墙钟，µs，**中位数**（p99不可比，见第七节）。三档在同一个测量窗口里连跑，来源`raw/a5-seven-{before,X,Y}.raw.txt`的`TIMING`行与同名`.timing.csv`。

| 形状 | standard（b→X→Y） | empty | hold |
|---|---|---|---|
| round | 414→413→413 | 516→531→531 | 538→546→543 |
| heart | 406→409→416 | 492→495→495 | 517→512→509 |
| treble | 613→622→636 | **1713→1013→1769** | **1764→1042→1780** |
| notes | 418→417→415 | 650→569→580 | **664→577→612** |
| donut | 647→655→685 | 881→894→898 | 902→919→908 |
| bunny | 330→332→327 | 464→489→463 | 473→499→476 |
| rabbit-cookie | 390→390→381 | 495→489→488 | 510→499→510 |

能说的：X把treble的hold段中位数降了41%、empty段降41%、notes的hold段降13%，来源是屏障不再出力；其余五形状的变化在`±6%`以内，与本机噪声同量级。Y在treble上没有任何改善（`1764 → 1780`）。

**节能入口**（`PowerGovernor.QuietMotionDetector`要求最大顶点速低于`0.005 m/s`）：

| 形状 | before | X | 能否进节能档（X） |
|---|---|---|---|
| treble | 1.08654 | 5.057e-04 | **能（改前不能）** |
| notes | 0.24124 | 2.227e-04 | **能（改前不能）** |
| round | 1.988e-04 | 2.256e-04 | 能 |
| heart | 4.289e-04 | 4.332e-04 | 能 |
| rabbit-cookie | 0.0010282 | 0.0010282 | 能 |
| donut | 0.0101295 | 0.0101295 | **不能（改前也不能，本修法对它不生效）** |
| bunny | 0.0278012 | 0.0280708 | **不能（同上）** |

### 4.14 判据逐条（编排者给Y的清单，同时给X填了对照）

每条先写它检测哪种具体失败。「Y」列是本轮判决用的，「X」列是最终默认档的实际状况。

| # | 判据（检测什么失败） | Y | X |
|---|---|---|---|
| 1 | treble hold形变速度RMS`< 0.002`、二阶差`< 0.0001`、最大顶点速`< 0.005`（放气后无输入仍颤动、且降不下CPU） | **不过**：`0.130881`／`0.00232319`／`1.26717`，三条全红，比改前还差 | 过：`3.4e-07`／0／`5.057e-04` |
| 2 | 场景f七形状×八档全清：真自交0、面积比`>= 0.999`、末形变速度RMS`< 0.005`（放气再充气之后永久损坏） | 部分：真自交0、面积比0.9998过线，但round三格末形变速度RMS`5.034e-03`超`0.005`。**这三格与before逐位相同，是继承的** | **全清**（56／56） |
| 3 | 场景a到e的treble真自交峰与末态不高于改前（重力落地／窗口挤压／拖动／再充气／按压后残留穿透） | **不过**：seed7的a`52/16 → 76/38`、b峰`118 → 160`、c末`13 → 21` | 10格里8格变好；c在seed7`41/13 → 86/23`变差、在seed3`59/43 → 14/6`变好（该场景四个seed三好一差，属自身混沌） |
| 4 | round／heart／donut／bunny／rabbit-cookie的hold段读数不高于改前（`±10%`噪声带） | 过：五形状与before**逐位相同** | 过，但**round`+13.4%`超带要点名**（绝对值低两个数量级） |
| 4b | 同五形状的empty段自交累计不高于改前 | 过：与before逐位相同 | **不过**：round`4 → 14`、donut`30 → 62`、bunny`53 → 109`、rabbit-cookie`2 → 76`（heart`13 → 10`变好）。这是放气过渡瞬态，hold段与末态都是0 |
| 5 | 贴墙30格0交错（决策204那道门有没有被重开） | 过 | 过 |
| 6 | 5 N与20 N按压逐字段相同（把球压软或压硬） | 过 | 过 |
| 7 | 耳96例未分离`<= 1`（细部相互接触之后分不分得开） | 过：**0例** | 过：1例，与改前同一例 |
| 8 | `df --pair`与`df --grab`不出现新的大幅变差（两只放气球相撞被弹飞／放气球拖不动） | round×bunny峰质心速`596.2 → 1240.2`变差；`df --grab`无一行降超0.2个百分点 | round×bunny`596.2 → 2415.0`变差、pair／donut跟随率`-8.5`个百分点；同时rabbit-cookie×bunny`1448.7 → 793.1`、pair／treble`0.643 → 0.762`等多处变好。**这一族是决策214记的既有混沌** |
| 9 | A到E的md5（参考试验有没有被动到） | 过 | 过 |
| notes | 只记录，不作判据（需求方已排除） | 静置`0.0457 → 0.00344`变好但仍超`0.002`；场景a、c回到0／0，b末态仍多1处；场景d多2处峰；empty段自交与before逐位相同 | 静置`0.0457 → 3.685e-06`**大幅变好**；场景a、b、c各多1处末态真自交（**变差**）；empty段自交累计`4 → 29`（变差）；`df --grab`pair／notes`0.710 → 0.812`、`df --kink`交替率`0.222 → 0.089`（变好） |

**判决**：Y在第1条上差两个数量级，按编排者给的口径「Y不满足treble那几条 → 保持X为默认」，**X为最终默认**，Y的表留档在本节各表的第三列。

## 五、迭代记录

### 5.1 第一轮（a1，提交`cfb9f06`）

定义：`r_eff = min(r_环距(近端 = r_floor), max(g/2, r_floor))`，`r_floor = 2t0`；`r_eff`用在该候选**全部**用到`r`的地方（屏障、解缠、CCD的skin、候选乙的gap）。
成果：treble`0.101622 → 2.9761e-05`、notes`0.0456809 → 6.124e-06 m/s`，C2门禁过，A到E逐位不变，按压三档逐字段相同。
留下的两条理由后来被推翻：（一）「`g/2`是两层各占一半、加起来正好是`g`」不成立（3.3节）；（二）「近端由目标形状与乳胶厚度决定」这句在近端其实与`g`无关，是一次无条件替换（b3逐对复算`raw/b3-reff.txt`，七形状三个充气档下环距4到11的桶里「g封顶起作用对数」全为0）。

### 5.2 b3找到的阻断项

`b3-penetration_main.swift`场景f：notes放气后再充气不再恢复，2处永久真自交（环距27与18，都在c0区），面积比0.9933，末600帧形变速度RMS恒在0.807 m/s，四个seed确定性复现。同一轨迹在`90fa600`上七形状全清。这条被认定为blocks-release。
b3同时记了另外三条：`ear --sweep`未分离1→2、`df --pair`notes×bunny峰质心速595.7→1941.1、场景a的notes新增1处环距4的永久真自交。

### 5.3 第二轮（a4）：分离与份额

- **编排者给的机理被实测推翻**：把CCD的skin与解缠推量换回`rGuard`之后，场景f的notes**一字不差地照样坏**（交叉边对、环距、面积比、形变速度逐项相同）。所以阻断项的成因不是「skin只有0.54 mm夹不稳、解缠推不开」。
- 顺带否掉第二条推测：怀疑过CCD与解缠的「外层先用最近那条边的环距过门槛」写错了，加临时static只留内层逐边那一道，notes仍是2／2、环距18、面积比0.9935。**推翻了，那个static已经从代码里删掉**，不留无用开关。
- 真正的成因是份额：取回1.0之后56个用例全清（3.3节）。
- 分离本身修掉的是b3的另外三条（3.2节）。
- a4跑过的其余档（`--ccdring 4`的V2两档）因为`df --pair`与场景f bunny出局，且要动决策204的参数，见`NOTES-A4.md`第4节。

### 5.4 第三轮（a5，本轮）：下限两档

按需求方新给的优先级（notes可排除）重测了候选Y：下限用`rPair`。结论是**Y不修C2**（treble`0.130881 m/s`，比改前还高），第3.4节已述。判决按编排者给的口径「Y不满足treble那几条 → 保持X为默认，并把Y的表留档」执行。
Y的正面价值也一并留档：它在副作用那一侧确实干净（`df --grab`无一行下降超过0.2个百分点、`ear --sweep`未分离0例、empty段自交瞬态与before逐位相同、场景a到c的notes回到0／0），这说明那些副作用确实是近端从3 mm降到0.5412 mm换来的，不是别的改动带来的。

### 5.5 a3反驳里被证实与被证伪的各条

- **被证伪**：a3判定`infeasible`的第一条论据（notes「一律3 mm」档`0.003436 m/s`过不了门禁、按「振幅随r单调」推断采用版也过不了）。原因是a3算的是「近端仍3 mm、只封顶`g/2`」这个中间版本，而落地版本额外把近端换成`0.5412 mm`。b3独立复跑C2门禁绿测（`raw/b3-xctest-green.log`）证明门禁确实过了。
  **本轮补了一条注脚**：a3那个中间版本在份额1.0下正是本轮的候选Y，实测treble`0.130881 m/s`，所以a3关于「只封顶不够」的**方向**是对的，只是它据此推断的「采用版也不行」的结论错了。
- **被证实**：a3风险3（环距4到7失去CCD／解缠／带符号判定的回收路径）属实，并已兑现为真实缺陷（4.4节notes场景a）。
- **`record-only`**：a3风险4（候选乙的gap与半径耦合）实测`--sweep`判据列逐格不变；风险11（`r_floor`由静态`BalloonCalibration.unstretchedThickness`算一次，不跟随可配置的`PhysicsSettings.unstretchedThickness`）按代码确认属实，未构造反例。
- **仍开放**：a3其余5条`needs-verification`级风险（喉道区sKey偏大、tube区共享sKey、气嘴区目标未打结、目标与当前位形未配准、区域缺面积表）无人逐条验证。

### 5.6 记录更正（三条，都在本目录里复现过）

1. **A到E的md5口径**：`harness A B C D E`输出的JSON顶层带`elapsedSeconds`（墙钟秒数），整份JSON直接md5每次都不同（同一个二进制连跑两次实测`45a8ee22e41821a5910a3a84da030b8d`与`fff08e2a18366e105e72d8c97242015f`），任务里一度写的期望值`5f3d81379cfd2a76207b7d702f27de96`在那个口径下本来就不可复现。剔除`elapsedSeconds`之后是`bdcf5a12deee0385682f45ed7305dacd`，正是决策187以来一直在用的值。
2. **`corrected/stage/treble-baseline.stage.csv`的阶段峰值**与a1在**同一条轨迹**上复算的不一致：归档「2接触后」`0.000723694 m`／`9.707 mm`@frame1315，a1`0.001026220 m`／`10.060 mm`@frame929；而逐帧CSV与`corrected/treble-baseline.csv`零处差异。差别在归档那份阶段记录的探针版本，不在物理，两者支持同一条结论。**旧结果保留，未覆盖。**
3. **`deformation_second_difference_rms_m`这一列与`corrected/baseline-seven.csv`不一致**（a2查明）：当前`scripts/dev/deflated_idle_main.swift`只在`phase == "hold"`时算这一列，`standard`／`empty`恒为0，而归档那份在这两个阶段有非零值；即使在hold段内数值也不同（treble/hold/frame1320本次`0.000921491`、归档`0.001879000`，约2.04倍）。除这一列外9240条数据行逐字节相同，含本线最关心的`deformation_velocity_rms_mps`与`max_speed_mps`。说明`corrected/baseline-seven.csv`不是用`90fa600`上的当前探针原样生成的。**旧结果保留，未覆盖。**

## 六、测试

### 6.1 红绿

命令（worktree根目录）：

```bash
BALLOON_C2_DISABLE_FIX=1 swift test --disable-sandbox --scratch-path .build-agent-c2-a5 --jobs 4 --filter DeflatedIdleStabilityTests
swift test --disable-sandbox --scratch-path .build-agent-c2-a5 --jobs 4 --filter DeflatedIdleStabilityTests
```

| 档 | 结果 | 日志 |
|---|---|---|
| 红（`BALLOON_C2_DISABLE_FIX=1`） | 执行**2个用例、4处断言失败**，212.7秒。treble`0.1128030648831409 m/s`与`0.0024043353002538496 m`（撞`0.002`／`0.0001`门禁），notes`0.045680904626794264 m/s`与`0.001429925823132377 m`（撞`0.01`／`0.0005`不回退上界）。四个数与a1的`raw/xctest-red.log`、与归档`old-core-deflated-idle-xctest-red.log`**逐位相同**，这同时证明`selfGoalGapBound = false`这一档与`90fa600`逐位相同。`testDeflatedReinflateRecovery`在这一档**通过**，这是对的：它是针对修法自身的回归护栏，改前本来就绿 | `raw/a5-xctest-red.log` |
| 绿（去掉环境变量） | 执行**2个用例、0失败**，161.8秒。用例自己打印的实测值：treble`3.4035361703423616e-07 m/s`／`8.361901509606964e-12 m`，notes`3.6853431043232284e-06 m/s`／`4.4305059809404525e-11 m` | `raw/a5-xctest-green.log` |

**门禁余量**：treble在`0.002`上余5876倍、在`0.0001`上余1.2e7倍。notes虽然只被要求守`0.01`／`0.0005`的不回退上界，实测值同样远低于原来的`0.002`／`0.0001`门禁（余543倍／2257倍），**放宽是需求方的优先级决定，不是因为数值过不了**。
探针与测试的去刚体口径略有差别（探针用`rigidVelocity()`的刚体中心，测试用`centroid`），所以两者的绝对值不完全相等：改前同一条轨迹探针读`0.101622`、测试读`0.112803`。两种口径都远离门禁，没有余量不足2倍的项。

### 6.2 两个用例的判据

**`testDeflatedIdleStability`**：seed7、零重力、关球皮与气嘴漏气，标准240帧（首帧`tieNozzle`）、`toEmpty`480帧、静置600帧；断言hold段去刚体形变速度RMS峰与形变位移二阶差RMS峰。
treble`< 0.002 m/s`与`< 0.0001 m`（原门禁不动）；notes`< 0.01 m/s`与`< 0.0005 m`（不回退上界，改前是`0.0457`／`0.00143`）。
**它检测的失败**：放气后无任何输入球仍持续形变颤动。失败了意味着放空的球在桌面上一直抖，而且最大顶点速卡在节能门槛之上、CPU降不下来。

**`testDeflatedReinflateRecovery`**：同一起手式，`toEmpty`480帧到静置300帧到`toStandard`480帧到静置600帧；断言末600帧内`hasTrueSelfIntersection()`**始终**为false、末态非throat腔面积／标准面积`>= 0.999`、末600帧去刚体形变速度RMS峰`< 0.005 m/s`。两形状全断言，不放宽。
**它检测的失败**：放气再充回来之后球永久卡在自交位形上、回不到标准形状。失败了意味着「放气再充气」这条最常见的用户动作会把球弄坏且不可恢复。
两头都跑过（a4）：`cfb9f06`上红（1个用例3处断言失败，notes 600帧全有真自交、面积比0.9931、形变速度RMS峰0.8102），`90fa600`上绿（1个用例0失败）。所以它量到的是第一轮引入的回归，不是既有缺陷。

### 6.3 全量Core套件（最终默认档）

```bash
scripts/dev/test_fast.sh --scratch-path .build-agent-c2-a5 --workers 4 --filter BalloonCoreTests
```

**执行216个用例、0失败**，第一层墙钟627秒（worker=4，隔离重跑合计失败0）、第二层4秒（那6个开真实窗口／GPU的套件不属于`BalloonCoreTests`，按filter正确跳过，执行0项）、合计631秒。
b2在第一轮那次记的是215项，本轮216项，差的1项正是a4新增的`testDeflatedReinflateRecovery`。
日志`raw/a5-test-fast-2026-09-19.log`、`raw/a5-test-fast-layer1-2026-09-19.log`、`raw/a5-test-fast-layer2-2026-09-19.log`。脚本按日期固定文件名写进**受版本控制**的`data/tests/`，跑完已用`git show HEAD:<path> > <path>`把那三个文件恢复原样（`git status`已确认干净），副本留在`raw/`。

### 6.4 烟测（a4轨，最终默认档同一份代码）

`swift test --filter "FoldThroughTests|DeflatedGrabTests|EarCaptureTests|ContactTests|DeflatedIdleStabilityTests"`：执行15个用例、0失败，423.6秒（`raw/a4-xctest-smoke.log`）。
这五组正是必须保住的行为：`FoldThroughTests`（notes贴墙掰折不交错，决策204的门）、`EarCaptureTests`（细部相互接触可分离）、`DeflatedGrabTests`（放气态拖得动、被拖处不抽动、两只放气球不被判成缠绕，决策214的门）、`ContactTests`（含自碰撞排除邻边）、`DeflatedIdleStabilityTests`（C2门禁两个方法）。

### 6.5 哪些没跑，以及原因

- **`CoveredScreenTests`之外的`BalloonSpaceTests`与`BalloonMeshKitTests`**：本轮按任务给的`--filter BalloonCoreTests`跑，不在范围内。
- **多球密排（20／60／200只）的每帧耗时**：a1、a3、b3、a4四方一致登记未做，本轮仍未做。修法给每只球每帧多一次`refreshSelfContactGoal()`，又给每个自碰撞候选多算一遍环距壳（`rGuard`与`rSpacing`各一次线性插值），单球场景看不出成本。
- **重力下的放气再充气**：场景f只在零重力下验过（探针场景本身如此），56个用例的覆盖在重力下没有对应物。
- **Y档的XCTest与全量套件**：Y在C2门禁上差两个数量级，跑不出新信息，只跑了探针矩阵。
- **Y档的`nc --scan`**：同上，未跑。

## 七、机器、构建与命令

机器：MacBook Air、Apple M5、10核、16GB，macOS 26.5.1，Apple Swift 6.3.3。
测量期间本机还有别的agent在跑，`uptime`的load average在本轮测量窗口是3.6到4.9；**墙钟与p99不可跨窗口比较，中位数才是可比的量**。4.1与4.13两张表的三档是在同一个窗口里连跑的，所以那两张表内部可比；a4与a1记的绝对耗时比本轮高，是负载差异，不是改动变慢。

```bash
cd ~/Documents/Dev/BalloonSpace/.claude/worktrees/c2-release-fix
R=data/investigations/deflated-idle-vibration/fable-release/raw
D=data/investigations/deflated-idle-vibration/fable-release/tools
T=/private/tmp/balloon-c2-fable/a5
swift build --disable-sandbox --scratch-path .build-agent-c2-a5 --jobs 4

# 探针（全部在本worktree根目录下跑，那里有Resources/meshes）
python3 scripts/dev/amalgamate.py --harness $D/b3-penetration_main.swift  -o $T/pen.swift   && swiftc -O $T/pen.swift   -o $T/pen
python3 scripts/dev/amalgamate.py --harness scripts/dev/deflated_idle_main.swift -o $T/idle.swift && swiftc -O $T/idle.swift -o $T/idle
python3 scripts/dev/amalgamate.py --harness $D/b3-press_main.swift        -o $T/press.swift && swiftc -O $T/press.swift -o $T/press
python3 scripts/dev/amalgamate.py --harness $D/b3-notes_fold_main.swift   -o $T/fold.swift  && swiftc -O $T/fold.swift  -o $T/fold
python3 scripts/dev/amalgamate.py --harness $D/b3-deflated_main.swift     -o $T/df.swift    && swiftc -O $T/df.swift    -o $T/df
python3 scripts/dev/amalgamate.py --harness $D/b3-ear_capture_main.swift  -o $T/ear.swift   && swiftc -O $T/ear.swift   -o $T/ear
python3 scripts/dev/amalgamate.py --harness scripts/dev/neck_contact_main.swift -o $T/nc.swift && swiftc -O $T/nc.swift -o $T/nc
python3 scripts/dev/amalgamate.py                                          -o $T/amalgam.swift && swiftc -O $T/amalgam.swift -o $T/harness

SEVEN=round,heart,treble,notes,donut,bunny,rabbit-cookie
X="--gapfloor 0.00054117715158862284"    # 最终默认档的显式写法；不给任何选项也是这一档
Y="--gapfloor 0"                         # 被否的候选：下限用球间胶囊半径3 mm

# 三档切换：before用 --c2fixoff（idle用 --case selfGoalGapBoundOff），X用默认，Y用 --gapfloor 0
$T/idle --shapes $SEVEN --case selfGoalGapBoundOff --timing-out $R/a5-seven-before.timing.csv > $R/a5-seven-before.raw.txt
$T/idle --shapes $SEVEN                            --timing-out $R/a5-seven-X.timing.csv      > $R/a5-seven-X.raw.txt
$T/idle --shapes $SEVEN $Y                         --timing-out $R/a5-seven-Y.timing.csv      > $R/a5-seven-Y.raw.txt

for h in 240 270 300 330 360 390 420 450; do $T/pen --shapes $SEVEN --scenes f --fhold $h --c2fixoff | grep -v '^run	' | sed "s/^/h$h	/"; done > $R/a5-pen-f7-before.txt
for h in 240 270 300 330 360 390 420 450; do $T/pen --shapes $SEVEN --scenes f --fhold $h $Y          | grep -v '^run	' | sed "s/^/h$h	/"; done > $R/a5-pen-f7-Y.txt
{ echo "## seed 7 (默认)"; $T/pen --shapes treble,notes --scenes a,b,c,d,e $Y; echo "## seed 3"; $T/pen --shapes treble,notes --scenes a,b,c,d,e --seed 3 $Y; } > $R/a5-pen-abcde-Y.txt
{ echo "## before seed3 scenes d,e"; $T/pen --shapes treble,notes --scenes d,e --seed 3 --c2fixoff; echo "## X seed3 scenes d,e"; $T/pen --shapes treble,notes --scenes d,e --seed 3 $X | grep -v '^run	'; } > $R/a5-pen-de-seed3-before-X.txt

$T/df --pair                              $Y > $R/a5-df-pair-Y.txt
$T/df --kink --states empty               $Y > $R/a5-df-kink-Y.txt
$T/df --grab --states empty --variants base $Y > $R/a5-df-grab-Y.txt
$T/ear --sweep --frames 600               $Y > $R/a5-ear-sweep-Y.txt 2> $R/a5-ear-sweep-Y.stderr.txt
$T/press --quasi --grab 5                 $Y > $R/a5-press-quasigrab-Y.txt
$T/press --quasi 5 20                     $Y > $R/a5-press-quasi520-Y.txt
$T/fold --sweep                           $Y > $R/a5-fold-sweep-Y.txt
$T/harness A B C D E > $R/a5-reference-Y.json
python3 scripts/dev/compare_reference.py $R/a5-reference-Y.json -o $R/a5-reference-Y-compare.md
{ echo "## nc --scan treble / notes，最终默认档（X）"; $T/nc --scan --shape treble; $T/nc --scan --shape notes; } > $R/a5-nc-scan-X.txt

# md5（必须剔除elapsedSeconds，见5.6第1条）
python3 -c "import json,hashlib,sys;d=json.load(open(sys.argv[1]));d.pop('elapsedSeconds',None);print(hashlib.md5(json.dumps(d,sort_keys=True).encode()).hexdigest())" $R/a5-reference-Y.json

# 测试
BALLOON_C2_DISABLE_FIX=1 swift test --disable-sandbox --scratch-path .build-agent-c2-a5 --jobs 4 --filter DeflatedIdleStabilityTests
swift test --disable-sandbox --scratch-path .build-agent-c2-a5 --jobs 4 --filter DeflatedIdleStabilityTests
scripts/dev/test_fast.sh --scratch-path .build-agent-c2-a5 --workers 4 --filter BalloonCoreTests
```

a2、b1的改前／改后基线完整命令另见`before/COMMANDS.md`、`after/COMMANDS.md`。

## 八、原始日志索引

| 文件 | 说明 |
|---|---|
| `NOTES-A1.md` | a1第一轮实施记录：真因证据、近端替换的理由、只封顶时notes残余的来源、逐处改动 |
| `NOTES-A4.md` | a4第二轮实施记录：rGuard／rSpacing分离、份额扫描、判据逐条、遗留 |
| `NOTES-A5.md` | a5第三轮（本轮）过程记录，数字表引用本文件 |
| `before/SUMMARY.md`、`COMMANDS.md`、`MACHINE.md`、`before/*.txt` | a2的改前基线（`90fa600`快照），六探针加A到E加C2七形状 |
| `after/SUMMARY.md`、`COMMANDS.md`、`MACHINE.md`、`after/*.txt` | b1对第一轮`cfb9f06`的复测 |
| `raw/{treble,notes,seven}-{before,after}.*` | a1的单形状／七形状逐帧、屏障出力、耗时 |
| `raw/reference-{after,after-rerun,fix-disabled}.json`、`raw/xctest-*.log` | a1的A到E三份对照与红绿烟测日志 |
| `raw/a3-*.txt` | a3的目标间距逐对表与「一律3 mm」对照（按「只封顶」中间版本，不是落地版本，见5.5） |
| `raw/b2-test-fast-*.log` | b2的BalloonCoreTests全量215项日志（第一轮那次） |
| `raw/b3-*.txt`、`raw/b3-xctest-green.log` | b3的对抗验证：`r_eff`逐对复算、场景a到f穿透表、掰折／拖拽／按压对照、独立scratch绿测 |
| `raw/a4-seven-*.{raw.txt,timing.csv}` | a4的C2七形状四档（before、V1 frac0.5、V1 frac1.0、V2两档） |
| `raw/a4-pen-*.txt` | a4的场景a到f、份额扫描、场景f八档56用例 |
| `raw/a4-{df,ear,fold,press}-*.txt` | a4的六探针三档对照 |
| `raw/a4-reference-after{.json,-compare.md}`、`raw/a4-xctest-*.log` | a4的A到E与红绿、再充气用例两头对照、烟测 |
| `raw/a5-seven-{before,X,Y}.{raw.txt,timing.csv}` | **本轮**：C2七形状三档，同一测量窗口连跑 |
| `raw/a5-pen-f7-{before,Y}.txt` | **本轮**：场景f七形状×八档，before与Y（X用a4那份） |
| `raw/a5-pen-abcde-Y.txt`、`raw/a5-pen-de-seed3-before-X.txt` | **本轮**：场景a到e的Y两个seed，以及before与X在seed3的d、e两格 |
| `raw/a5-{df-pair,df-kink,df-grab,ear-sweep,fold-sweep,press-quasigrab,press-quasi520}-Y.txt` | **本轮**：Y档六探针 |
| `raw/a5-reference-Y{.json,-compare.md}` | **本轮**：Y档A到E |
| `raw/a5-nc-scan-X.txt` | **本轮**：最终默认档的颈部扫描（before在`before/nc-scan-*.txt`） |
| `raw/a5-xctest-{red,green}.log` | **本轮**：红绿两份 |
| `raw/a5-test-fast-*.log` | **本轮**：全量Core套件三份日志的副本（原件在`data/tests/`，已恢复原样） |
| `tools/*.swift` | b3与a3的只读诊断探针源码（不改`Sources/`，独立harness）；本轮给它们加了`--gapfloor` |

## 九、遗留与下一入口

### 9.1 实测未做

- **多球密排（20／60／200只）的每帧耗时**没量。修法给每只球每帧多一次`refreshSelfContactGoal()`（O(顶点数)的关键形态插值加一次`map`分配），又给每个自碰撞候选多算一遍环距壳，单球场景看不出来；200只密排时是200次／帧，建议在性能场景里单独量一次。
- **重力下的「放气再充气」**没有场景f那种56用例的覆盖（探针场景本身是零重力）。
- **`CoveredScreenTests`之外的`BalloonSpaceTests`／`BalloonMeshKitTests`**没跑（按`--filter BalloonCoreTests`）。
- **round、heart、donut、bunny、rabbit-cookie为什么天然不触发屏障出力**，没有逐形状做a1式的`--barrier-out`归因（2.3节标为推测）。
- a3提出的5条`needs-verification`级风险没人逐条验证。

### 9.2 实测有数字、未修

**notes的交错（需求方2026-09-19定为低优先级，允许带着发布，单列在这里供后续排期）**

| 场景 | 判据 | before | X（最终默认） |
|---|---|---|---|
| a＝重力落地静置600帧 | 真自交峰／末态 | 0／0（四个seed） | **1／1（四个seed全部，环距4，600帧里590到600帧存在，永久）** |
| b＝窗口压到50%再移开 | 同上 | seed7 12／0，seed3 10／3 | seed7 17／1，seed3 12／1 |
| c＝沿地板拖300 mm | 同上 | seed7 2／0，seed3 2／0 | seed7 6／1，seed3 1／1 |
| d＝放气静置后`toStandard` | 同上 | 0／0 | 0／0 |
| e＝5 N按压放气态后松手 | 同上 | 0／0 | 0／0 |
| f＝放气再充气（八档） | 同上 | 0／0 | 0／0 |
| C2静置600帧 | hold自交峰／末态 | 0／0 | 0／0 |
| 放气过渡段（empty的480帧） | 自交峰／逐帧累计 | 1／4 | 5／29 |

a、b、c三处的末态真自交是本轮唯一可复现的真回归；d、e、f与静置段都是0。机理见下一条。

**逐条遗留**

- **notes重力落地静置留1处环距4的永久真自交**（场景a，四个seed全部，600帧里590到600帧存在），改前是0。这是本轮唯一可复现的真回归。机理：它落在环距4到7，那一段没有CCD、没有解缠、没有带符号内外判定，所以形成之后拆不掉。份额0.5那一档没有它但有阻断项，两者不可兼得。**建议的下一个入口**：不是调份额，也不是把`selfCCDMinRing`降到4（实测V2能修场景a，但换来`df --pair`那一格2247.4与场景f bunny的抖动，还要动决策204的参数），而是给环距4到7单独补一条时间维判据（例如只在「接触间距被目标形状压到`rPair`以下」的那些候选上开CCD，不动决策204的全局门槛）。这条方向**未验证**。
- **notes窗口挤压（场景b）与地板拖动（场景c）末态各多1处真自交**，峰值b`12 → 17`、c`2 → 6`（seed7）。同一机理。
- **`df --pair`round/empty×bunny/empty峰质心速`596.2 → 2415.0 mm/s`**，同格陷入对`23 → 156`、最低一致度`0.513 → 0.099`。这一族是决策214记的既有混沌缺陷（两只放气球相撞本身仍暴力、早于1.1.0、未定位），逐格跳动很大；Y在同一格也变差（`1240.2`），所以这一格对近端取值很敏感，但不是X独有。
- **`df --grab`pair／donut放气态跟随率`0.919 → 0.834`**（-8.5个百分点，21行里最大的一处）。同属pair一族。
- **放气过渡段（empty的480帧）的自交瞬态**：rabbit-cookie累计`2 → 76`、bunny`53 → 109`、donut`30 → 62`、notes`4 → 29`、round`4 → 14`；treble反向大幅变好（`4980 → 892`）。hold段与末态全部0。这些是过渡瞬态，不是稳态损坏，但b1第一次就观察到了，一直没修。
- **bunny`0.0281`与donut`0.0101 m/s`的最大顶点速仍在`QuietMotionDetector`的`0.005 m/s`之上**，本修法对这两个形状几乎不生效（三档逐位相同）。它们的静置形变速度本来就低于C2门禁，不是C2缺陷，但同样挡住节能档，建议单列一条。
- **`nc --scan`的notes／top／0.85由「达标」变成「不达标」**（同一组另有四格由否变是）。不在判据清单内，未归因。
- **场景f的`末形变速度RMS < 0.005`这一条，`90fa600`自己也不满足**（round三格恰好压线到`5.034e-03`）。X是三档里唯一全清的，但这说明这条判据的阈值对round本来就是临界的。
- **`r_floor`不跟随可配置的`PhysicsSettings.unstretchedThickness`**（a3风险11）：它由静态`BalloonCalibration.unstretchedThickness`在类型初始化时算一次。属实，未构造改`latexMass`的反例。

### 9.3 推测（未验证）

- 份额在0.5到1.0之间不是单调的（0.9会坏），推测是两个吸引盆的边界，不是一条门限；只在场景f上观察到，没在别的场景上验证这个性质。
- `r > g`的候选里有`5.0%`是跨环候选（`ringDistance`返回`Int.max`，环距过渡直接吃满16 mm）。它们同样被封顶，行为没有单独验证过；如果将来有形状靠两条环之间的接触吃饭，这一类要单独看。
- 放气态多边形锯齿本身（决策214的未做项）还在。notes在「只封顶」那一版残余的`0.00344 m/s`就是锯齿把环距4到5的两段压到2.7 mm、屏障按3 mm顶回去的结果；近端改用乳胶厚度只是让屏障不再和它较劲。

### 9.4 回退开关

| 想回到哪里 | 怎么做 |
|---|---|
| `90fa600`逐位相同的行为 | `ContactSolver.selfGoalGapBound = false`；探针`--c2fixoff`（`idle`用`--case selfGoalGapBoundOff`）；测试`BALLOON_C2_DISABLE_FIX=1` |
| 本轮被否的候选Y（副作用干净但不修C2） | `ContactSolver.selfContactGapFloor = 0`；探针`--gapfloor 0` |
| 第一轮的份额（阻断项会回来） | `ContactSolver.selfGoalGapFraction = 0.5`；探针`--goalfrac 0.5` |
| 决策204参数的A/B | `ContactSolver.selfCCDMinRing = 4`；探针`--ccdring 4` |
| 看屏障在任何场景下的出力分布 | 给`ContactSolver.diagnosticSelfBarrierHook`挂闭包（默认nil，参数里的半径是`rSpacing`）；`idle --barrier-out <csv>` |
