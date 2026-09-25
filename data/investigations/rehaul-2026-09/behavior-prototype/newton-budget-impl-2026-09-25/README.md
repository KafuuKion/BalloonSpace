# Newton outer上限的实施：NB-I1（2026-09-25）

日期2026-09-25，Claude Opus 5.5，worktree分支`claude/v2-newton-impl-2026-09-25`，基点`7ba0d24`（main上P3-A、P3-C1、P3-D1、边界阻力与补做，加SSF-Q67资产与第二批预览的合并，WorldTests 129门，红控273个）。设计是`docs/handoff/v2-newton-budget-policy-design-2026-09-24.md`（下称「设计」，经审查B1至B8修订），设计的原型与普查在`../newton-budget-2026-09-24/`（下称「设计证据」）。本批做设计第8节的NB-I1；NB-I2（Kernel的上限参数与W1、W50重锚、GS11与W58改写、其余触发门的新值记录）与NB-I3（红控RN1至RN5与既有红控diff重生）未做。全量红控未跑（由编排者跑）。

提交：`808333c`（实施与NB1至NB5，默认上限32）、`ec4284b`（C=32的普查与逐门对照）、`d17857b`（按编排者裁决16把默认上限改为64）、本README所在的提交（C=64的普查、四份绿门日志与本文）。

## 结论

- **实施。** `WorldConfiguration.outerIterationCap`（默认64）、`commitAtCap`（data诊断，默认关，任何门都不设）；`WorldStopReason.outerBudgetExhausted`；`solveIsland`的outer循环上界由名义预算B=8改为上限C，用满C次仍未收敛时以`outerBudgetExhausted`返回，段失败，走已有的对半拆分，只提交收敛的段。名义预算B只剩统计口径。
- **裁决16：改取64。** 在实施源码（边界阻力合入之后）上重跑普查，C=32下有4个门靠`outerBudgetExhausted`拆到深度3（data最后一层）才收敛：设计列出的W23、W51、W66，以及设计之后随边界阻力集成加入的W72（「piece-start order with the rotation settings and the boundary drag」，是W66的边界阻力版本，同样要求第一段不拆分，C=32下h、h/2、h/4三层都用尽32次）。W72在W23、W51、W66之外，按裁决16改取C=64（`d17857b`）。C=64下没有任何门或动态的用尽上限落到深度2以后，W66与W72转绿（h下47次收敛，不拆分），W23与W51在深度2以33次收敛。
- **动态。** 32条动态在实施源码上C=32与C=64逐值相同，也与「预算64照常提交」参照逐值相同，都没有一次用尽上限；全部帧、全部子步`converged`，0交叉。它们与设计原型(e)臂重做在`7ba0d24`上的结果逐值相同（32/32）。边界阻力合入后FD5 100/100在基线下不再于第75帧停轨（整段完成，第75帧第2子步有1次seed三角不可行的拆分），所以设计里「动态中唯一一次用尽上限」的FD5一段在默认配置下不再出现。
- **位级不变。** 实施取`outerIterationCap = 8`加`commitAtCap = true`（即旧规则「预算8、照常提交」）时，32条动态与`7ba0d24`逐值相同，129个既有门的逐门输出与`7ba0d24`的`green-dh.log`逐行相同。默认上限下，95个不触发的门（基线普查里没有未收敛提交）逐行相同。
- **门。** 四份WorldTests日志都是131/134：NB1至NB5通过；红的是W1、W50、GS11，与设计第5.2节在C=64下的预计相同（W1比较World与写死预算8的Kernel单体步，W50是对旧提交的逐位哈希，GS11要求结口事件run不拆分），它们的改写属于NB-I2。KernelTests两后端59/59、P3-M接触12/12，与`7ba0d24`的日志逐字节相同（Kernel.swift没有改）。

## 实施

`World.swift`：

- `WorldConfiguration`：`outerIterationBudget`保留（名义B，默认8，注释改为只作统计与延长额度的口径）；新增`outerIterationCap`（默认64，`World.init`要求`outerIterationBudget > 0`且`outerIterationCap >= outerIterationBudget`，否则`invalidSegmentControl`）与`commitAtCap`（默认false：为true时到上限仍未收敛的求解以`completed`返回并照常做接受检查与提交，只用于复现旧参照）。
- `WorldStopReason.outerBudgetExhausted`（`isSuccess`为false）。`commitAtCap`为false时World不再产生`completed`，成功的`WorldStepResult.stopReason`恒为`converged`。
- `solveIsland`：`for outerIteration in 0..<configuration.outerIterationCap`；循环只在收敛、`stalled`、分解失败时提前结束，所以循环正常结束即用满C次未收敛，此时停止原因改为`outerBudgetExhausted`（`commitAtCap`时保持`completed`）。候选方向、滑移预测、限步、线搜索、舍入下限都不变，B次内收敛的求解执行相同的浮点运算。
- 诊断（`WorldDiagnostics.outerConvergence`，默认开，`.none`关；只读线性解，不回馈任何决定）：`WorldOuterDiagnostic`的`maximumCorrection`、`maximumCorrectionByBody`（岛内各球，岛内顺序）、`maximumSlipCorrection`、`correctionRatio`（q）、`newtonDecrement`（-g·d，J）。
- Newton工作量：`WorldIslandSolveRecord`（岛成员、outer数、停止原因、是否被合并取代）按求解顺序记在`WorldSegmentSolution.islandSolves`与`WorldSegmentDiagnostic.islandSolves`里，被合并取代的求解也记；段诊断另有`maximumOuterIterations`、`extendedOuterIterations`（全部岛求解的max(0,n-B)之和）、`nominalBudgetFilledSolves`（用满B次的求解数，即设计普查的「名义预算用满」）。
- 失败链：`WorldFailedPiece`（段起点、局部h、拆分深度、原因、outer数、岛求解记录），`WorldStepResult.failedPieces`按顺序列出本步所有失败段（被拆分的与最终返回的），`failedOuterIterations`是它们的outer之和。`WorldFrozenSegment`附`islandSolves`、`outerIterations`，在`outerBudgetExhausted`时附`exhaustedIsland`（失败岛成员、逐outer的q与每只球的最大修正，供离线复现与产品F4点名）。

调用者迁移（设计4.1节）：

- `WorldTests.swift`的`reboundWorld(budget:balloon:)`与`frictionRebound(budget:...)`改为`cap:`参数（nil即默认上限）；W58的预算64参照改为`cap: 64`，预算8的调用去掉参数。W58本身在NB-I2由NB3取代，本批保留，按新语义运行（输出改变，仍过）。
- P3-A的`FrictionMain.swift`：`--outer-budget n`同时设名义预算与上限为n，新增`--commit-at-cap`（「--outer-budget n --commit-at-cap」即旧的「预算n、照常提交」）与`--boundary-drag decision270`（诊断，决策270的各向同性阻力，即边界阻力合入前的World）。
- P-STRUCT的`perf-struct-2026-09-24/arms/outer.py`没有改：它按旧循环文字替换，在新源码上找不到锚点会直接报错，不会悄悄换含义；P-STRUCT的旧结果只能在旧提交上复现。

## 新增门NB1至NB5

读数取自`math/green-dh.log`（`d17857b`，Accelerate，确定性哈希）；其余三份日志的NB行相同。

|门|夹具与判据|读数|
|---|---|---|
|NB1|FD5规定挤压，球间与窗口滑块100/100（μ_cap=24.75），P3-A runner的构造（`runnerBody`，含runner的「绕质心转0」取整），`boundaryDrag = .decision270`，前80帧：每帧推进，每个提交段与每次岛求解都`converged`，至少一次`outerBudgetExhausted`并被拆分，各帧提交态最小三角面积比≥0.2，`endStateViolation`为nil（无交叉）|第75帧第1子步（t0=0.61667s，深度0）64次用尽，拆成两半收敛；拆分1次；单岛最多15次（提交段）；最小面积比0.2947（设计原型0.295）|
|NB2|单球落地（round normal，runner构造，默认World与默认摩擦，最低点离地20mm，60帧）分别以C=8与默认上限运行：两边全部求解≤8次且不拆分，逐帧位置与速度位模式相同|120次求解，最多8次，逐位相同|
|NB3|W58改写：D13回弹（默认摩擦与无摩擦），默认上限下没有非`converged`的段，恢复系数与两倍默认上限（128）的参照相差≤1e-3相对；有摩擦时摩擦段≥6|e=0.1348553968998899（两者相同），无摩擦e=0.13486455997180988；摩擦段11；不拆分|
|NB4|NB1、NB3夹具与P-STRUCT 3只（三只互不接触、各自一个岛，`boundaryDrag = .decision270`）的第一帧（2个子步）：每次岛求解≤C；每段`extendedOuterIterations`、`maximumOuterIterations`、`nominalBudgetFilledSolves`与岛求解记录一致；每个最终岛的求解记录与它那一串逐outer记录（从第0次起）一致；每步`failedOuterIterations`等于失败段outer之和；用尽的失败段最后一次求解用满C次；P-STRUCT 3只要求延长出现在非最后一个岛上|3只第2子步三个岛11、11、1次，延长6，非最后岛6（设计`rn5sim.py`的值）；挤压延长17、失败outer 64；回弹延长4|
|NB5|NB1与NB3夹具的统一账本（W67口径，零重力：ΔKE+ΔΠ+Σ耗散-Σ输入）：每帧后的累计残差≤0，逐帧正增量≤1e-4J|挤压：累计-0.0521J，最大累计-0.0494J，8帧为正，最大跳升1.911e-5J（第68帧，设计原型1.91e-5J）；回弹两种都是最大跳升5e-18J|

## 普查

`run-set.sh`在`$TMPDIR/balloon-v2-newton-impl/`里编译并逐条运行，普查臂`arms/census.py`只在实施源码的副本上加日志与两个环境变量默认值（`NB_CAP`、`NB_COMMIT_AT_CAP`），不改求解。标签：`c8commit`（C=8加commitAtCap，即旧规则，`808333c`）、`c32`（默认32，`808333c`）、`c64`（`NB_CAP=64`，`808333c`）、`c64commit`（C=64加commitAtCap，即设计的`ref-b64`）、`i64`（默认64，`d17857b`）、`base`（`7ba0d24`原样）、`p-extend32`（设计原型nb.py在`7ba0d24`上，`NB_POLICY=extend NB_CAP=32`）。

逐值对照（`summaries/framecompare.log`，浮点按JSON文本逐位，跳过提交号、时间与CPU字段）：`base`对`c8commit` 32/32相同；`p-extend32`对`c32` 32/32；`c32`对`c64` 32/32；`c64commit`对`c64` 32/32；`c64`对`i64` 32/32；`base`对`c32`只有4/32相同（其余是触发的run）。

动态（`summaries/census-dynamics-i64.md`，旧规则对实施）：

- 旧规则：45338次岛求解，764次用满8次，其中513次未收敛照常提交（末次q都大于1，最大到FD5 80/60的2.0e8）。
- 实施：45363次求解，524次超过8次，单岛最多22次（treble max落地），延长合计1297次，outer合计1.013倍；没有一次用尽上限，失败段只有两条FD5挤压各1次seed三角不可行（旧规则同样有）。每帧最坏outer：P-STRUCT 5只36到59，FD5 80/60 24到53，P-STRUCT挤压16到36。
- 对旧规则的质心偏差（`summaries/centroiddiff-base-c32.log`）：32条中位5.5e-5m，最大P-STRUCT挤压4.85e-2m、FD5 100/100 1.15e-2m（未收敛提交改变了其后的轨迹）；实施的run全部0交叉，全部子步`converged`。

WorldTests（`summaries/census-worldtests-i64.md`、`census-worldtests-c32.md`、`exhausted.log`）：旧规则下34个门有未收敛提交（设计在`479169a`上是30个；多出的来自之后加入的门，如W68、W72、BM18、BM19，以及边界阻力改变的路径）。用尽上限的求解：

|门|C=32|C=64|
|---|---|---|
|W23|1次，h=1/960s深度2，第32次q=1.03，拆到深度3收敛|无（深度2以33次收敛）|
|W51|6次，同W23（W51的6个诊断变体）|无|
|W66|两个run各3次，h、h/2、h/4都用尽（末次q 86、475、2.3），深度3收敛|无（h下47次收敛）|
|W72|三个run各3次，h、h/2、h/4都用尽（末次q 93.2、612、1.45），深度3收敛|无（h下47次收敛）|
|GS11|1次，h深度0，拆一次收敛|1次，同|
|GS13|1次，h=1/960s深度0，拆一次收敛|1次，同|
|W67|1次，h=1/960s深度0，拆一次收敛|1次，同|
|NB1、NB4、NB5（FD5 decision270）|第75帧1次，深度0，拆一次收敛|1次，同（64次仍在周期2循环中）|

所以C=32下「靠用尽上限拆到深度3」的门是W23、W51、W66、W72，C=64下没有；动态在两种上限下都没有。按裁决16改取64。

C=32与C=64的工作量（WorldTests每帧最坏outer）：W66 282对166，W72 417对244，W23 126对89，W51 882对660（C=64少用拆分）；FD5循环段NB1 59对91，GS11 51对83，GS13 178对210（到上限也不收敛的一类，C=64多花一倍）。动态两者相同。

逐门对照（`summaries/gatecompare.log`，对`7ba0d24`的`green-dh.log`）：

|标签|PASS|不触发的95个门|触发的34个门：相同/改变仍过/变红|
|---|---|---|---|
|c8commit（旧规则）|130/134|95个逐行相同|34/0/0（NB1、NB3、NB4、NB5红）|
|c32|129/134|95个逐行相同|5/24/5（W1、W50、GS11、W66、W72）|
|c64与i64|131/134|95个逐行相同|6/25/3（W1、W50、GS11）|

四份整体运行日志（`math/compare-green.log`）：129个既有门中，Accelerate的两份各101个与基线逐行相同、改变的28个都是触发门，portable确定性哈希的一份102个相同、改变的27个都是触发门；portable不带确定性哈希的一份101个相同，改变的是27个触发门与W2的旧实现对照行（`bitwiseThisCall`，这一行在不带确定性哈希时本来就不稳定，SSF集成README已记）。

## 红控

本批不跑全量红控，也没有新增RN1至RN5（NB-I3）。已核对：

- 登记表的273个红控diff在`d17857b`源码上`patch --dry-run`全部能打上（至多行号偏移），没有失败或fuzz。
- 当前绿门里W1、W50、GS11为红，所以只点名这些门的红控在NB-I2之前是空的：R84（W50）、RD16、RD17、RD25、RD34、RD36（GS11）。全量红控应在NB-I2改写这三个门之后再跑。
- `c8commit`（旧规则）的逐门运行相当于RN1：NB1、NB3、NB4、NB5变红，与设计对RN1的预定（NB1、NB3）一致并更多。
- RA13（关掉滑移状态预测，点名W58）在`d17857b`上W58、NB3、NB5都通过：C=64下回弹在38次内收敛，e=0.1348554与正确值相同，只是延长由4次增到47次、单岛最多38次。上限使这一方向缺陷不再改变结果，只增加工作量；RA13在NB-I3要改点名到检查工作量的门（例如NB3加「有摩擦时单岛最多outer与延长次数的上界」），否则它会变成空红控。

## 与设计的出入

1. 上限默认64而不是设计推荐的32：裁决16的条件成立（W72，见上）。设计第3.2节列出的代价随之成立：单帧最坏outer在FD5循环段由59到91（NB1），到上限也不收敛的一类多花一倍；产品延长额度（容量64）下一次C=64的循环求解会耗尽该球的额度。这些属于NB-I4与产品裁决。
2. NB1用`boundaryDrag = .decision270`：默认的边界阻力下FD5 100/100前80帧（以及整条run）没有一次用尽上限，基线也不再停轨，门就失去了它要检的事件；decision270即边界阻力合入前的World，NB1在其上复现了设计的第75帧（用尽后拆分、最小面积比0.2947）。NB4的P-STRUCT 3只同样用decision270，以保留设计`rn5sim.py`的11、11、1次。
3. NB2比较C=8与默认上限（设计写C=8与C=32）；NB3的参照是两倍默认上限（设计写C=64，而默认已是64）。
4. NB5要求每帧后的累计残差都≤0（设计写「累计残差≤0」，这里取每帧都检，比只检末帧更严，两个夹具都满足）。
5. W58本批保留并迁移（`frictionRebound(cap:)`），由NB3取代的删除留给NB-I2；W72是设计之后加入的门，C=64下通过（输出改变）。
6. 诊断比设计4.1节多：`WorldIslandSolveRecord`列表（NB4要核对含合并前求解的延长，段诊断原先不保留被合并取代的求解）、`nominalBudgetFilledSolves`、`WorldStepResult.failedPieces`失败链、`WorldDiagnostics.outerConvergence`开关、逐outer的`maximumCorrectionByBody`。
7. FrictionMain另加`--boundary-drag decision270`（诊断）；P-STRUCT的`outer.py`没有迁移（见「实施」）。
8. 普查的数与设计不同，因为基点换成边界阻力合入之后：动态里未收敛提交由489变为513、用尽上限由1次变为0次；WorldTests触发门由30个变为34个。

## 复现

在本worktree根目录：

```
D=data/investigations/rehaul-2026-09/behavior-prototype/newton-budget-impl-2026-09-25
SOURCE_COMMIT=7ba0d24 SKIP_WORLD_TESTS=1 bash $D/build.sh base; SOURCE_COMMIT=7ba0d24 SKIP_WORLD_TESTS=1 bash $D/build.sh proto   # 各约1分钟
SOURCE_COMMIT=808333c bash $D/build.sh census          # C=32的普查臂，约2分钟（C=64的标签i64换成d17857b）
bash $D/run-set.sh base base dynamics                   # 约2.5分钟
NB_POLICY=extend NB_CAP=32 bash $D/run-set.sh proto p-extend32 dynamics
NB_CAP=8 NB_COMMIT_AT_CAP=1 bash $D/run-set.sh census c8commit dynamics; NB_CAP=8 NB_COMMIT_AT_CAP=1 bash $D/run-set.sh census c8commit worldtests
bash $D/run-set.sh census c32 dynamics; bash $D/run-set.sh census c32 worldtests
NB_CAP=64 bash $D/run-set.sh census c64 dynamics; NB_CAP=64 bash $D/run-set.sh census c64 worldtests
NB_CAP=64 NB_COMMIT_AT_CAP=1 bash $D/run-set.sh census c64commit dynamics
SOURCE_COMMIT=d17857b bash $D/build.sh census; bash $D/run-set.sh census i64 dynamics; bash $D/run-set.sh census i64 worldtests
python3 $D/framecompare.py base c8commit   # 其余对照见summaries/framecompare.log
python3 $D/gatecompare.py c8commit c32 c64 i64; python3 $D/exhausted.py c32-worldtests c64-worldtests i64-worldtests c32 c64 i64
python3 $D/censustable.py c8commit i64; python3 $D/censustable.py c8commit-worldtests i64-worldtests; python3 $D/centroiddiff.py base c32
bash $D/math/run-green.sh kernel; bash $D/math/run-green.sh world-plain; bash $D/math/run-green.sh world-dh; bash $D/math/run-green.sh p3m; python3 $D/math/compare-green.py
```

所有运行`VECLIB_MAXIMUM_THREADS=1`，P3-A runner与WorldTests用Accelerate，P-STRUCT用portable；逐门运行加`SWIFT_DETERMINISTIC_HASHING=1`。帧记录与普查在`$TMPDIR/balloon-v2-newton-impl/results/`（不入库）。`math/run-green.sh`是SSF集成`run-math.sh`绿门部分的拷贝，编译命令相同，日志写本目录，WorldTests逐份串行。

## 文件

- `build.sh`、`run-nb.sh`、`run-set.sh`：构建与运行（由设计证据的同名脚本改写：源码提交、臂与临时目录不同）；`arms/census.py`（普查臂）、`arms/common.py`（拷贝）。
- `framecompare.py`、`gatecompare.py`、`exhausted.py`、`censustable.py`、`centroiddiff.py`：汇总，产物在`summaries/`。
- `math/`：`green*.log`、`kernel-tests*.log`、`p3m-contact-green.log`（`d17857b`整体运行）、`compare-green.py`与其日志、`green-<标签>.log`（逐门运行的拼接：c8commit、c32、c64、i64）。

## 限制

- 只有设计证据的32条动态与WorldTests的134个门；窗口resize、多扇窗口、notes与donut带摩擦、气体动态、P3-B手的动态没有跑（同设计）。portable后端只用于P-STRUCT的6个场景与两份WorldTests日志。
- 默认边界阻力下的动态没有一次用尽上限，拆分路径只由WorldTests与decision270的NB1、NB4夹具覆盖。
- NB-I2之前W1、W50、GS11为红，6个只点名它们的红控为空；RA13在上限下失去作用（见「红控」）。成本只按outer次数计，没有测指令或CPU。
- 1.x与2.x差异的登记（设计第9节，`docs/v2-vs-v1-differences.md`）本批没有做。
