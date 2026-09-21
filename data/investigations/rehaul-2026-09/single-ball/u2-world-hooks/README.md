# 轨U2：World接线、旧路径拆分与接触行抽取

任务包`docs/handoff/fable-single-ball-batch-2026-09-19.md`第六节。本目录只放本轨的原始输出与命令，不复述任务包。

## 机器与构建

|项|值|
|---|---|
|机器|Apple M5、macOS 26.5.1|
|工具链|Apple Swift 6.3.3（swiftlang-6.3.3.1.3）、target arm64-apple-macosx26.0|
|worktree基点|main提交`2849210`（`284921070c59b9fe25c15101d90968edd0f533f6`）|
|本轨提交|分支`worktree-agent-a08ad8c0200014f1b`，提交`fef0a9b`（README里这一行由该提交之后的一次补记写入）|
|构建目录|`--scratch-path .build-agent-u2`；探针用`swiftc -O`合并单文件|
|探针种子|`RandomSource(seed: 7)`；显示区2.317×1.506 m，dt = 1/60 s，子步按`PhysicsWorld.substepDuration`切（每帧4个）|

## 改了什么

|文件|改动|
|---|---|
|`Sources/BalloonCore/SoftBalloon.swift`|`beginSubstep`拆成`predictSubstep`（质量、外力、阻力、积分）加`projectLegacyMembrane`（旧膜投影），切点唯一在`updateRegionGeometry()`之后、膜`switch`之前；`endSubstep`加unified分支：独立判定`freshSelfCrossingCount()`、三档形变速度RMS与`clampSpeeds`命中顶点数|
|`Sources/BalloonCore/GasEnvironment.swift`|`SolverOptions.PositionSolver`（`.legacy`/`.unified`）与`positionSolver`字段，默认legacy。6行|
|`Sources/BalloonCore/PhysicsWorld.swift`|静态`positionSolver`、`unifiedDriver`、`unifiedNotWired`、`diagnosticUnifiedKnotDisplacement`、`lastUnifiedReport`；`currentOptions()`注入路径；原`substep`第4步（接触整段）原样搬进新私有方法`projectLegacyContacts`，调用点按路径分支；新增`solveUnified`与`unifiedGrabContext`；`applyGrabSpring`、`projectInternalConstraints`、6.5的`clampEdgeStretch`、`unfoldInvertedRegions`全部加legacy条件；unified分支下`projectKnot`前后量一次最大顶点位移。diff为+202/-69（净增133行），其中约100行是接触整段的搬运|
|`Sources/BalloonCore/ContactSolver.swift`|只新增只读入口`contactRowGeometry(_:balloons:)`与`ContactRowGeometry`，`project`一字未动。+126行|
|`Sources/BalloonCore/UnifiedDriver.swift`|新建：`UnifiedSubstepDriver`协议、`UnifiedSubstepContext`（含`recordContact`）、`UnifiedGrabContext`|
|`Sources/BalloonCore/UnifiedContactRows.swift`|新建：`wallRows`、`selfContactRows`（两者同时产出`WindowContactObservation`）、`hardViolation`、`maxFeasibleStep(from:to:)`（逐顶点环符号）、`loopSignedArea`|
|`scripts/dev/unified_main.swift`|新建探针，S1到S6，`--solver`接legacy或unified|
|`Tests/BalloonCoreTests/UnifiedWorldHookTests.swift`|新建，7项|

对现有源文件的改动范围就是上表前四行；`project`、`projectMembrane*`、`projectGasArea`、`projectEdges`、`projectShapeMatching`、`clampEdgeStretch`、`unfoldInvertedRegions`的函数体一行未改。

## 0. 按复核R1的修订（编排者2026-09-19夜下发，全部已落地）

|复核条目|落地方式|
|---|---|
|h0、h1 切点|切点唯一在`updateRegionGeometry()`之后、膜`switch`之前；`previousPositions = positions`与`selfPenetrationFade`三行归零都在预测段。预测段**保持**调`updateRegionGeometry()`（只刷面积），没有换成`refreshRegionGeometry()`——换了legacy的`prepareBending`就会读到新周长（`lam = perimeter*sqrt(aT/area)/perimeter0`），A到E当场对不上。函数注释里写了这条|
|h3 阶段标签|见下面「一处与指示不同的做法」|
|h4 自交计数|`freshSelfCrossingCount()`改为**独立**判定：遍历全部边对（排除共享顶点、排除气嘴区、环距门槛与`hasTrueSelfIntersection`一致），要求「现在相交且子步起点不相交」。不再依赖`selfCCDWatch`（unified下它恒为空，原计数永远是0）。逐子步对数进`SoftBalloon.diagnosticUnifiedFreshPairs`，触发过的子步数进`diagnosticUnifiedFreshCrossings`|
|h5 速度级读数|unified分支在速度回算直后、`dampVibration`之后、`clampSpeeds`之后各记一次形变速度RMS，并记`clampSpeeds`改过速度的顶点数（比较夹前夹后的速度数组得到，没动`clampSpeeds`本身）。四个读数进探针每一帧的CSV|
|g3 接触观测|`wallRows`与`selfContactRows`除行外同时产出`WindowContactObservation`；`UnifiedSubstepContext`加`recordContact`闭包，World在里面按legacy的去重口径写`BalloonInstance.frameContacts`。不这么做的话unified下`frameContacts`恒空、`RetreatStateMachine.observe`在`contacts.isEmpty`处短路，退避语义整个失效|
|g5 闭包划分|新增`UnifiedContactRows.hardViolation(...)`：只算最大违约不算Jacobian，线搜索每个候选调一次。函数注释里写明**材料极限也是硬单向行、但由U1的能量项产出**，违约统计必须同时扫两处|
|g5 签名|`maxFeasibleStep(balloon:from:to:)`参数固定为线段两端|
|e2 孔环|面积符号检查改为按`loopRanges`**逐环**做（要求与起点同号且非零，对资产即外环>0、每个孔环<0），不再按区域净面积。新增`testMaxFeasibleStepProtectsHoleLoop`守它|
|h5、B2 探针|S4加「与放空关键形态刚体对齐RMS」；S1到S6每帧加三档RMS、帽命中数、新自交对数、`maxForceResidual`、`maxUnilateralViolation`、外层轮数、`converged`；S3与S4的汇总加`static_residual_gate_N`（按3.5的速度形式`r*h/m*k/(1-k) <= 0.002 m/s`，取最小顶点质量算的最严一档）|
|不动的|`UnifiedRows.swift`一字未改；没有新增跨球行或摩擦界接口|

**一处与指示不同的做法，理由在这里**：h3要求「膜段另发一个新标签（例如"1.5膜后"）供unified计数，legacy的hook序列逐字不变」。这两句在本仓不能同时成立——`deflated_idle_main`把`diagnosticStageHook`收到的**每一个**标签都打成一行`STAGE,...`，legacy多发一个标签就会多一行，第1项「整份输出逐字节相同」当场作废。所以改成：新标签`"1预测后"`发在`predictSubstep`末尾，且**只在`positionSolver == .unified`时发**。这样legacy的hook序列逐字不变（已由第1项证据验证），unified仍拿到「预测确实跑了」的肯定信号，与「整个`beginSubstep`都没跑」区分得开，正是h3要的那个能力。若编排者坚持标签要在legacy也发，那第1项证据的口径需要同时改成「剔除新增STAGE行后逐字节相同」，这属于口径变更，留给编排者裁决。

## 1. legacy逐位不变的三件证据（实测）

拆分前跑一次、拆分后跑一次，原始输出在`before/`与`after/`。

|证据|拆分前|拆分后|
|---|---|---|
|A到E `compare_reference`|68项0失败|68项0失败|
|A到E 紧凑口径md5（去`elapsedSeconds`后`json.dumps(sort_keys=True, separators=(',',':'))`）|`5f3d81379cfd2a76207b7d702f27de96`|`5f3d81379cfd2a76207b7d702f27de96`|
|A到E 默认口径md5（去`elapsedSeconds`后`json.dumps(sort_keys=True)`）|`bdcf5a12deee0385682f45ed7305dacd`|`bdcf5a12deee0385682f45ed7305dacd`|
|`press --quasi --grab 5` 内陷|20.09 mm|20.09 mm（整份输出`diff`为空）|
|同上 `max_lambda`|5.957|5.957|
|同上 质心漂移／面积比／角速度|27.78 mm／0.9962／0.01|同左，逐字符相同|
|`deflated_idle_main --shape treble --case baseline`|1333行|1333行；**1330行逐字节相同**|

两个md5与门禁基线相同（决策193与决策199记的同一对值）。

`press --quasi --grab 5`在本基点实测是20.09 mm，不是20.10 mm。20.09与20.10两个值在决策215里都出现过（同一命令、干净HEAD 20.10、改后20.09，差-0.05%）；本轨要保的是「拆分前后不变」，前后都是20.09且整份输出`diff`为空。

`deflated_idle`那份**没有**做到整文件逐字节相同：差的只有3行`TIMING,...median_us=...`，即每帧`step`的墙上时钟耗时（拆分前standard中位627.354 µs、拆分后636.812 µs，其余两段同量级）。这三行按定义不可复现，与A到E的`elapsedSeconds`是同一类（决策199已记过这条）。剔除`TIMING,`前缀的3行之后`cmp`为空，1330行物理读数（1320行逐帧CSV加SPECTRUM加STAGE）一位不差。判断依据不是「差值小」，而是「差的是墙上时钟、不是物理量」。

命令：

```bash
python3 scripts/dev/amalgamate.py -o <tmp>/amalgam.swift
swiftc -O <tmp>/amalgam.swift -o <tmp>/harness
<tmp>/harness A B C D E --time > before/swift-reference-run.json
python3 scripts/dev/compare_reference.py before/swift-reference-run.json -o before/p1-reference-comparison.md
python3 scripts/dev/amalgamate.py --harness scripts/dev/press_main.swift -o <tmp>/press.swift
swiftc -O <tmp>/press.swift -o <tmp>/press && <tmp>/press --quasi --grab 5
python3 scripts/dev/amalgamate.py --harness scripts/dev/deflated_idle_main.swift -o <tmp>/idle.swift
swiftc -O <tmp>/idle.swift -o <tmp>/idle && <tmp>/idle --shape treble --case baseline
```

## 2. 探针S1到S6的legacy基线（实测）

```bash
python3 scripts/dev/amalgamate.py --harness scripts/dev/unified_main.swift -o <tmp>/unified.swift
swiftc -O <tmp>/unified.swift -o <tmp>/unified
<tmp>/unified --solver legacy --out legacy-baseline --summary-out legacy-baseline/summary.json
```

逐帧CSV `legacy-baseline/legacy-S{1..6}.csv`，汇总`legacy-baseline/summary.json`。设置：`PhysicsSettings()`默认加`gravity = 0`、`skinLeakEnabled = false`、`nozzleLeakEnabled = false`；S1与S2另加`surfaceForceRampSeconds = 1.5`与`surfaceGestureStyle = .normalPress`。

|场景|读数|值|
|---|---|---|
|S1 按压5 N|内陷／对侧位移／对侧占比|11.10 mm／0.241 mm／0.0217|
||质心漂移／面积比／max λ|14.65 mm／0.9901／6.354|
||每子步耗时 均值／峰值|153.7 µs／178.5 µs|
|S1 按压14 N|内陷／对侧位移／对侧占比|26.21 mm／0.814 mm／0.0310|
||质心漂移／面积比／max λ|107.96 mm／0.9775／8.709|
||每子步耗时 均值／峰值|171.6 µs／249.3 µs|
|S1 按压20 N|内陷／对侧位移／对侧占比|37.54 mm／0.860 mm／0.0229|
||质心漂移／面积比／max λ|187.53 mm／0.9643／8.709|
||每子步耗时 均值／峰值|205.4 µs／406.1 µs|
|S2 20 N按1.5 s后松手|峰值内陷|37.41 mm|
||回弹峰速（最大顶点速度）|3.911 m/s|
||形变速度RMS降到0.002 m/s的时刻|**未达到**（松手后6 s内最小值0.002851 m/s）|
||末态与按压前刚体对齐RMS|0.00200 mm|
||末态面积比／max λ|1.000003／4.437|
|S3 treble标准态静置240帧|末帧与关键形态对齐RMS／全程最大|0.1233 mm／3.4167 mm|
||末帧形变速度RMS／全程最大|0.000721 m/s／0.1157 m/s|
||末帧面积比／真自交|0.999999／0|
||静置残差门（3.5的速度形式，取最小顶点质量）|3.55e-7 N|
|S4 treble放空静置600帧|末帧形变速度RMS／全程最大|3.40e-7 m/s／3.40e-7 m/s|
||真自交 末帧／全程最大|0／0|
||面积÷A_defl|1.00379|
||包围框 宽×高|85.68×96.97 mm|
||与放空关键形态刚体对齐RMS|0.0981 mm|
||静置残差门（3.5的速度形式，取最小顶点质量）|3.0e-9 N|
|S5 由S4末态再充到标准480帧|面积恢复比|0.999999|
||末帧与关键形态对齐RMS|0.1233 mm|
||全程最大λ|17.775|
||真自交 末帧／全程最大|0／**17**|
||末帧形变速度RMS|0.000721 m/s|
|S6 抓取拖动0.3 m用时1 s|跟随误差 峰值／末态|19.38 mm／5.13 mm|
||抓点局部凹陷 峰值／末态|0.115 mm／-0.00018 mm|
||抓取力峰值|0.1117 N|
||质心实际位移|234.51 mm|

对这批数字的说明（哪些是实测、哪些是推测）：

- 以上全部是实测读数，直接来自上面那条命令的输出。
- S1的内陷与`press --quasi --grab 5`的20.09 mm**不可直接比**：守门那条命令带`--grab`（抓住不让球跑）、棋盘2.4×1.6、另有`press_main`自己的手质量设定；S1按任务包要求量质心漂移，所以不抓，球被推着走，同样5 N只陷11.10 mm。两者各自内部可比，跨命令比没有意义。
- S2「形变速度RMS降到0.002 m/s的时刻」在legacy上6 s内没有达到，汇总JSON记`settle_frame_after_release = -1`、秒数为`null`。这是legacy的实测事实，不是探针缺陷：`legacy-S2.csv`的release段最小值0.002851 m/s出现在末尾，仍在缓慢下降。U3拿unified对照时这一项要么给出具体时刻、要么同样记未达到，两种都算有效对照。
- S5全程最大真自交17对、最大λ 17.775是**再充气瞬态**，末帧都回到0与4.4量级。这条正是内核地图说的「接触之后还有面积与形态在改位置」的痕迹，留给U3用unified对照。
- S6的抓取力读的是`PhysicsWorld.diagnosticGrabForce`，只有legacy的`applyGrabSpring`写它；unified路径不走那条，抓取力峰值要由driver自己记录后再填进汇总（汇总JSON里已经写明这条口径）。
- 每子步耗时是`step`墙钟除以该帧子步数，不同机器与不同负载之间不可比；本机跑这批时另有agent在编译，20 N那一档两轮实测均值163.1与205.4 µs，差的是机器负载不是代码。物理读数两轮**逐位相同**（同种子、同设置），可以直接当确定性基线用。

unified模式本轨只验到「能构建、driver缺席时明确报错」：

```
$ <tmp>/unified --solver unified
未接线：PhysicsWorld.unifiedDriver为nil，统一求解没有实现可调用，本探针不跑任何场景。
实现由轨U3提供，协议与上下文见Sources/BalloonCore/UnifiedDriver.swift。
$ echo $?
3
```

## 3. 测试

```bash
swift test --scratch-path .build-agent-u2 --filter "UnifiedWorldHookTests|ReferenceExperimentTests|WorldTests|LegacyPhysicsWorldTests|ContactTests|SurfaceForceTests|CollapseResistanceTests|GrabAnchorTests|DeflatedIdleStabilityTests"
```

|套件|项数|结果|
|---|---:|---|
|UnifiedWorldHookTests（新增）|7|0失败|
|ReferenceExperimentTests|7|0失败|
|WorldTests|13|0失败|
|LegacyPhysicsWorldTests|5|0失败|
|ContactTests|4|0失败|
|SurfaceForceTests|13|0失败|
|CollapseResistanceTests|4|0失败|
|GrabAnchorTests|3|0失败|
|DeflatedIdleStabilityTests|2|0失败|
|合计|**58**|**0失败**|

新增7项各自检测的具体失败：

1. `testPredictPlusLegacyMembraneEqualsBeginSubstep`：拆分引入顺序或状态差异。同一初速度与外力下跑3个子步，`beginSubstep`与「`predictSubstep`加`projectLegacyMembrane`」的`positions`、`previousPositions`、`velocities`按`accuracy: 0`逐位比，三种`membraneSolver`各一遍。
2. `testUnifiedPathSkipsLegacyProjections`：unified仍在跑旧投影，或driver缺席时静默退回legacy。用`diagnosticStageHook`数阶段：legacy八个阶段都到齐；unified里「1预测+膜」到「6兜底后」计数必须为0、`7附着+再兜底后`必须大于0、`unifiedNotWired`必须为真。
3. `testWallRowGapAndGradient`：墙行的值或梯度写错。64个顶点全部出行，值与`n·x - offset`比到1e-15，梯度与中心差分比到1e-9。
4. `testSelfContactRowGapAndGradient`：自接触行的间隙口径或梯度写错。压扁的round上取两个候选，一个环距远（走带符号内外判定、量到直线的距离、端点权重用未夹持t），一个环距近（走无符号最近点距离、夹持t）；行的值与只读查询的`gap`比到1e-15，3个参与顶点×2轴共12个梯度分量与中心差分（h = 1e-6）比到1e-6。
5. `testMaxFeasibleStepRejectsAreaFlip`：可行步长判据整个失效（恒返回1）。绕质心镜像的整步必须返回小于1，小位移必须返回1，且函数返回后`balloon.positions`逐位复原。
6. `testMaxFeasibleStepProtectsHoleLoop`：孔环被单步跨过去而判据一声不吭。用真treble资产，把孔环单独镜像（外环一位不动），实测区域净面积几乎不变（断言比值在1.0的5%以内），逐环检查必须缩步。
7. `testContactRowsAlsoProduceObservations`：行有了、接触观测没了。压住的墙必须恰好留一条观测（法向即行的Jacobian方向、`windowID`为nil、`isBalloon`为false），够不着的墙一条都不许留。

**红绿实跑**（源码改完即还原，提交前核对工作区无残留）：

- 把`selfContactRows`里边端点的雅可比符号翻正、并让`projectInternalConstraints`在unified下也跑：第2、4两项如期变红——自接触梯度报`有限差分-0.9968008858与解析梯度+0.9968008858不符`（幅值一位不差、只差符号，说明解析梯度本身精确），unified报「仍在跑旧阶段2接触后／3面积后／4边后／5形状后／6兜底后」各20次。
- 把`maxFeasibleStep`的逐环符号检查换回按区域净面积检查：第6项变红，`alpha`返回1.0（孔翻过来被判可行），`hasTrueSelfIntersection`同样没拦住——这就是复核e2那条「按区域净面积检查对孔环的保护是零」的实跑证据。

两次还原后7项全绿。

## 4. 接口：U3实现driver时需要的上下文与调用顺序

`UnifiedSubstepDriver.solve(_ context: UnifiedSubstepContext) -> UnifiedSolveReport`，World每子步对每只球调用一次。

进入`solve`时的状态（`PhysicsWorld.substep`保证）：

|量|从哪里读|含义|
|---|---|---|
|`context.start`|`balloon.previousPositions`|子步起点x_n，m|
|`context.predicted`|`balloon.positions`|预测位置y，m。只经过`predictSubstep`，没有被任何投影改过|
|`context.masses`|`balloon.masses`|本子步惯性质量（乳胶加气体加液体加附加质量），kg|
|`context.dt`|—|子步时长h，s|
|`context.env`|—|环境压强、密度、温度、重力|
|`context.options`|—|本子步`SolverOptions`（`tensionScale`、`shapeMatchingBeta`等都在里面）|
|`context.walls`|`wallsFor(b)`|已按legacy口径剔除（被拖或被抓且边界模式`.soft`时为空数组）|
|`context.selfCandidates`|`frameCandidates`过滤|顶点球与边球都是本球的候选，下标已是本球内下标|
|`context.grab`|`PhysicsWorld.grab`|`weights`、`target`、`angularFrequency`、`dampingRatio`；nil表示本子步没抓取|
|区域几何|`balloon.regions[k].area`等|已按预测位置刷新过一次（`predictSubstep`末尾`updateRegionGeometry`）|

实现要点：

1. **提交位置**用`balloon.setPositions(solved, resetVelocity: false)`。它顺带刷新区域几何，不动`previousPositions`，正是统一提交要的语义。**不要**用`shiftPrevious`／`teleport`／`translate`：那三个会同步搬子步起点，把求解位移从速度里抹掉（决策147）。
2. **每个外层迭代重建硬行**：`UnifiedContactRows.wallRows(balloon:positions:walls:activationMargin:into:)`与`UnifiedContactRows.selfContactRows(balloon:balloonIndex:candidates:solver:activationMargin:into:)`。自接触那条要一个配置好的`ContactSolver`（半径口径取`PhysicsWorld.diagnosticsCapsuleRadius`、`selfCapsuleRadius`、`selfRadiusNearRing`、`selfRadiusFarRing`，与`beginFrame`里给`contactSolver`的那几行一致）。`activationMargin`默认5 mm，是活动集前瞻余量不是限幅：单向行乘子非负，多出来的行乘子为0。
3. **行的梯度约定**：`C = signedDistance - spacing >= 0`，`J_v = n`、`J_e0 = -(1-t)·n`、`J_e1 = -t·n`。这是精确梯度（测试4已用有限差分核对）。带符号那一档t是未夹持的投影参数，无符号那一档是夹持到[0,1]的最近点参数，`ContactRowGeometry.t`已经给的是该用的那个。
4. **可行步长**`UnifiedContactRows.maxFeasibleStep(balloon:from:to:)`返回alpha ∈ [0,1]：全部区域有向面积保号加`hasTrueSelfIntersection`为假，整步不行就折半，最多20次，到底返回0（调用方应拒绝该候选）。它内部会临时把候选位置写进球再还原，返回时位置逐位复原；**首版是落点判据不是连续时间CCD**，只保证落点可行。
5. **调用顺序**（`PhysicsWorld.substep`，unified路径）：气体网络与喷流 → 表面力累加外力 → （抓取**不**再在这里施力）→ `predictSubstep` → 拖动整体平移 → **driver** → 附着（pin、橡皮筋、`projectKnot`、共享节点）→ `endSubstep`。也就是说driver之后**还有**`projectKnot`会改位置：单球阶段它是唯一还在改的一项，World已把它造成的最大顶点位移记进`PhysicsWorld.diagnosticUnifiedKnotDisplacement`（本轨legacy基线里恒为0，因为legacy分支不走那段计数）。U3要在报告里带上这个数。
6. **接触观测必须回灌**：把`wallRows`／`selfContactRows`的`observations`出参逐条交给`context.recordContact`。不回灌的话`BalloonInstance.frameContacts`恒空，`RetreatStateMachine.observe`在`contacts.isEmpty`处直接`decay`返回，退避整条语义在unified下失效（复核g3）。World那一侧的去重与legacy一致。
7. **周长与形态目标两条口径**（复核h1、h2）：`region.perimeter`在unified的整个子步里都是上一子步末尾的旧值（`projectGasArea`被跳过，唯一更新点是`endSubstep`末尾的`updateVirialPressure`），要当前周长就用`balloon.regionPerimeter(_:)`按当前位置算；`prepareBending`在预测之后、外层循环**之前**调一次并把目标与刚度快照下来，放进每轮`appendRows`会让形态刚度随凹陷加深而变硬，而S1的现有输出项一个都看不出来。
8. **违约统计要扫两处**：`UnifiedContactRows.hardViolation`只覆盖墙与自接触；材料极限同样是硬单向行、由U1的材料能量项产出，线搜索与`maxUnilateralViolation`必须把`terms`吐出的`.unilateral`行一并算进去，否则读数偏乐观（复核g5）。
9. **诊断量**：`SoftBalloon.diagnosticUnifiedFreshCrossings`／`diagnosticUnifiedFreshPairs`（本子步新造出的真自交边对数）、`diagnosticUnifiedVelocityRMSRaw`／`Damped`／`Clamped`与`diagnosticUnifiedSpeedClampHits`、`PhysicsWorld.lastUnifiedReport`、`PhysicsWorld.unifiedNotWired`、`PhysicsWorld.diagnosticUnifiedKnotDisplacement`。全是进程级static，跑完记得还原（测试的`tearDown`里有例子）。
10. **S3与S4的判绿看残差不看RMS**：产品的`velocityRetention`（0.4/s）、`dampVibration`（0.40、tau 0.08）与`clampSpeeds`会把低于`static_residual_gate_N`量级的相干残差压到读不出来（S3实测门3.55e-7 N、S4实测门3.0e-9 N，见第2节表）。三档RMS与帽命中数是旁证，判据是`UnifiedSolveReport.maxForceResidual`。
7. **未收敛就拒绝**：按原理文件§五保留输入位置并在`UnifiedSolveReport`里写明，不要靠限幅或复位判绿。unified路径下`clampEdgeStretch`、`unfoldInvertedRegions`、`clampFreshSelfCrossings`、`ContactSolver.project`都已经不跑了，没有任何旧兜底会替你把结果擦干净。

把driver接上去只要一行：`PhysicsWorld.unifiedDriver = <实现>`，再把`PhysicsWorld.positionSolver = .unified`（探针有`--solver unified`）。

## 5. 未做与接续点

- driver本身（求解实现）不属于本轨，unified路径目前只能报「未接线」并以退出码3结束。
- 摩擦没有进接触行：`projectWall`的库仑摩擦与`ContactSolver`的切向项都留在legacy。单球阶段的六个场景没有滑移判绿项，所以不补；接触阶段要补。
- `maxFeasibleStep`是落点判据（面积保号加事后自交检查），不是连续时间CCD。任务包允许首版这样做，双球与窗口阶段要换。
- 球间接触（`vertexBalloon != edgeBalloon`）的行没有写：本批只做单球，按复核g2跨球行与摩擦界留到接触阶段。`ContactSolver.contactRowGeometry`本身已经支持两球候选（分支与`project`一致），加一个`pairContactRows`即可。
- `recordContact`真的写进了`frameContacts`这一步**没有**自动断言：`PhysicsWorld.balloons`是私有的，测试拿不到`BalloonInstance`，仓里也没有公开读`frameContacts`的入口。自动覆盖到的是「行与观测同源」（`testContactRowsAlsoProduceObservations`）与World侧那6行闭包的人工核对。U3第一次跑带墙的场景时请顺手确认退避观测非空。
- 窗口SDF接触、贴住、橡皮筋、共享气嘴节点在unified下都还没有对应的行；单球场景里它们是空的，双球与窗口阶段之前不能把unified设成默认。
