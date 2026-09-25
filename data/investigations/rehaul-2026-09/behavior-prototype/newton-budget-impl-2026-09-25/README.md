# Newton outer上限的实施：NB-I1至NB-I3（2026-09-25）

日期2026-09-25，Claude Opus 5.5，worktree分支`claude/v2-newton-impl-2026-09-25`，基点`7ba0d24`（main上P3-A、P3-C1、P3-D1、边界阻力与补做，加SSF-Q67资产与第二批预览的合并，WorldTests 129门，红控273个）。设计是`docs/handoff/v2-newton-budget-policy-design-2026-09-24.md`（下称「设计」，经审查B1至B8修订），设计的原型与普查在`../newton-budget-2026-09-24/`（下称「设计证据」）。本目录记设计第8节的NB-I1至NB-I3：NB-I2是Kernel的上限参数与W1、W50重锚、GS11、W66与W58改写、其余触发门的新值记录（见「NB-I2」一节），NB-I3是红控RN1至RN5与既有红控diff的重生（见「NB-I3」一节）。独立审查的发现N1至N3都成立，已修改并定向验证（见「独立审查N1至N3」一节）。全量红控未跑，由编排者跑（任务标识P3-NEWTON-RED，命令见「NB-I3」）。

提交：`808333c`（实施与NB1至NB5，默认上限32）、`ec4284b`（C=32的普查与逐门对照）、`d17857b`（按编排者裁决16把默认上限改为64）、`5ac2ca2`（C=64的普查、四份绿门日志与本文的NB-I1部分）；NB-I2：`d93c820`（Kernel参数、门的改写与`math-i2/`的日志）、`1a0f075`（NB-I2一节与对NB-I1红控核对的更正）；NB-I3：`4243f44`（登记表与diff重生、RN1至RN5、`math-i3/run-math.sh`）、`5d68753`（单独验证的日志与NB-I3一节）；审查修改：`3e47e61`（源码与门、`math-rv/`的绿门日志）、`c414e04`（RN6至RN10与diff重生、单独验证）、本README所在的提交（「独立审查N1至N3」一节）。

## 结论

- **实施。** `WorldConfiguration.outerIterationCap`（默认64）、`commitAtCap`（data诊断，默认关，任何门都不设）；`WorldStopReason.outerBudgetExhausted`；`solveIsland`的outer循环上界由名义预算B=8改为上限C，用满C次仍未收敛时以`outerBudgetExhausted`返回，段失败，走已有的对半拆分，只提交收敛的段。名义预算B只剩统计口径。
- **裁决16：改取64。** 在实施源码（边界阻力合入之后）上重跑普查，C=32下有4个门靠`outerBudgetExhausted`拆到深度3（data最后一层）才收敛：设计列出的W23、W51、W66，以及设计之后随边界阻力集成加入的W72（「piece-start order with the rotation settings and the boundary drag」，是W66的边界阻力版本，同样要求第一段不拆分，C=32下h、h/2、h/4三层都用尽32次）。W72在W23、W51、W66之外，按裁决16改取C=64（`d17857b`）。C=64下没有任何门或动态的用尽上限落到深度2以后，W66与W72转绿（h下47次收敛，不拆分），W23与W51在深度2以33次收敛。
- **动态。** 32条动态在实施源码上C=32与C=64逐值相同，也与「预算64照常提交」参照逐值相同，都没有一次用尽上限；全部帧、全部子步`converged`，0交叉。它们与设计原型(e)臂重做在`7ba0d24`上的结果逐值相同（32/32）。边界阻力合入后FD5 100/100在基线下不再于第75帧停轨（整段完成，第75帧第2子步有1次seed三角不可行的拆分），所以设计里「动态中唯一一次用尽上限」的FD5一段在默认配置下不再出现。
- **位级不变。** 实施取`outerIterationCap = 8`加`commitAtCap = true`（即旧规则「预算8、照常提交」）时，32条动态与`7ba0d24`逐值相同，129个既有门的逐门输出与`7ba0d24`的`green-dh.log`逐行相同。默认上限下，95个不触发的门（基线普查里没有未收敛提交）逐行相同。
- **NB-I2之后（`d93c820`）。** 四份WorldTests日志都是133/133（W58删去，由NB3取代）；确定性哈希下95个不触发门与`7ba0d24`逐行相同；KernelTests两后端59/59、P3-M接触12/12与`7ba0d24`逐字节相同。详见「NB-I2」。
- **NB-I3之后。** 统一登记表278个红控（原273个加RN1至RN5），diff全部重生到实施源码并以fuzz 0打得上；RN1至RN5与全部重锚、手工的红控，以及点名改写过的门（W1、W50、GS11、W72、NB3）的红控，共41个逐个单独运行都使预定门变红。详见「NB-I3」。
- **审查修改之后（`3e47e61`、`c414e04`）。** WorldTests 134门（新增NB6），四份日志都是134/134；与`d93c820`相比只有W23、NB4的新增读数与新门NB6不同，其余门逐行相同（不带确定性哈希时W2那一行照旧不稳定）。登记表283个红控（加RN6至RN10），283个diff以fuzz 0全部打得上；新增的5个与受改动门影响的5个单独运行，预定门都FAIL。W72改用默认上限，默认值改回32时W23、W72变红（RN6）。
- **门（NB-I1时）。** 四份WorldTests日志都是131/134：NB1至NB5通过；红的是W1、W50、GS11，与设计第5.2节在C=64下的预计相同（W1比较World与写死预算8的Kernel单体步，W50是对旧提交的逐位哈希，GS11要求结口事件run不拆分），它们的改写属于NB-I2。KernelTests两后端59/59、P3-M接触12/12，与`7ba0d24`的日志逐字节相同（Kernel.swift没有改）。

## 实施

`World.swift`：

- `WorldConfiguration`：`outerIterationBudget`保留（名义B，默认8，注释改为只作统计与延长额度的口径）；新增`outerIterationCap`（默认64，`World.init`要求`outerIterationBudget > 0`且`outerIterationCap >= outerIterationBudget`，否则`invalidSegmentControl`）与`commitAtCap`（默认false：为true时到上限仍未收敛的求解以`completed`返回并照常做接受检查与提交，只用于复现旧参照）。
- `WorldStopReason.outerBudgetExhausted`（`isSuccess`为false）。`commitAtCap`为false时World不再产生`completed`，成功的`WorldStepResult.stopReason`恒为`converged`。
- `solveIsland`：`for outerIteration in 0..<configuration.outerIterationCap`；循环只在收敛、`stalled`、分解失败时提前结束，所以循环正常结束即用满C次未收敛，此时停止原因改为`outerBudgetExhausted`（`commitAtCap`时保持`completed`）。候选方向、滑移预测、限步、线搜索、舍入下限都不变，B次内收敛的求解执行相同的浮点运算。
- 诊断（`WorldDiagnostics.outerConvergence`，默认开，`.none`关；只读线性解，不回馈任何决定）：`WorldOuterDiagnostic`的`maximumCorrection`、`maximumCorrectionByBody`（岛内各球，岛内顺序）、`maximumSlipCorrection`、`correctionRatio`（q）、`newtonDecrement`（-g·d，J）。
- Newton工作量：`WorldIslandSolveRecord`（岛成员、outer数、停止原因、是否被合并取代）按求解顺序记在`WorldSegmentSolution.islandSolves`与`WorldSegmentDiagnostic.islandSolves`里，被合并取代的求解也记；段诊断另有`maximumOuterIterations`、`extendedOuterIterations`（全部岛求解的max(0,n-B)之和）、`nominalBudgetFilledSolves`（用满B次的求解数，即设计普查的「名义预算用满」）。
- 失败链：`WorldFailedPiece`（段起点、局部h、拆分深度、原因、outer数、岛求解记录），`WorldStepResult.failedPieces`按顺序列出本步所有失败段（被拆分的与最终返回的），`failedOuterIterations`是它们的outer之和。`WorldFrozenSegment`附`islandSolves`、`outerIterations`，在`outerBudgetExhausted`时附`exhaustedIsland`（失败岛成员、逐outer的q与每只球的最大修正，供离线复现与产品F4点名）。审查N3之后，`exhaustedIsland`的q与各球最大修正不再取自诊断字段，而由`solveIsland`每次outer无条件从线性解算出（`IslandResult.correctionRatios`、`maximumCorrectionByBody`），诊断关（`WorldDiagnostics.none`）时也有，与诊断开逐位相同。

调用者迁移（设计4.1节）：

- `WorldTests.swift`的`reboundWorld(budget:balloon:)`与`frictionRebound(budget:...)`改为`cap:`参数（nil即默认上限）；W58的预算64参照改为`cap: 64`，预算8的调用去掉参数。W58本身在NB-I2由NB3取代，本批保留，按新语义运行（输出改变，仍过）。
- P3-A的`FrictionMain.swift`：`--outer-budget n`同时设名义预算与上限为n，新增`--commit-at-cap`（「--outer-budget n --commit-at-cap」即旧的「预算n、照常提交」）与`--boundary-drag decision270`（诊断，决策270的各向同性阻力，即边界阻力合入前的World）。
- P-STRUCT的`perf-struct-2026-09-24/arms/outer.py`没有改：它按旧循环文字替换，在新源码上找不到锚点会直接报错，不会悄悄换含义；P-STRUCT的旧结果只能在旧提交上复现。

## 新增门NB1至NB6

读数取自`math/green-dh.log`（`d17857b`，Accelerate，确定性哈希），NB4的合并链与NB6取自`math-rv/green-dh.log`（`3e47e61`）；其余三份日志的NB行相同。

|门|夹具与判据|读数|
|---|---|---|
|NB1|FD5规定挤压，球间与窗口滑块100/100（μ_cap=24.75），P3-A runner的构造（`runnerBody`，含runner的「绕质心转0」取整），`boundaryDrag = .decision270`，前80帧：每帧推进，每个提交段与每次岛求解都`converged`，至少一次`outerBudgetExhausted`并被拆分，各帧提交态最小三角面积比≥0.2，`endStateViolation`为nil（无交叉）|第75帧第1子步（t0=0.61667s，深度0）64次用尽，拆成两半收敛；拆分1次；单岛最多15次（提交段）；最小面积比0.2947（设计原型0.295）|
|NB2|单球落地（round normal，runner构造，默认World与默认摩擦，最低点离地20mm，60帧）分别以C=8与默认上限运行：两边全部求解≤8次且不拆分，逐帧位置与速度位模式相同|120次求解，最多8次，逐位相同|
|NB3|W58改写：D13回弹（默认摩擦与无摩擦），默认上限下没有非`converged`的段，恢复系数与两倍默认上限（128）的参照相差≤1e-3相对；有摩擦时摩擦段≥6|e=0.1348553968998899（两者相同），无摩擦e=0.13486455997180988；摩擦段11；不拆分|
|NB4|NB1、NB3夹具与P-STRUCT 3只（三只互不接触、各自一个岛，`boundaryDrag = .decision270`）的第一帧（2个子步），审查N2后另加合并链夹具（见「独立审查N1至N3」）：每次岛求解≤C；每段`extendedOuterIterations`、`maximumOuterIterations`、`nominalBudgetFilledSolves`与岛求解记录一致；每个最终岛的求解记录与它那一串逐outer记录（从第0次起）一致；每步`failedOuterIterations`等于失败段outer之和；用尽的失败段最后一次求解用满C次；P-STRUCT 3只要求延长出现在非最后一个岛上|3只第2子步三个岛11、11、1次，延长6，非最后岛6（设计`rn5sim.py`的值）；挤压延长17、失败outer 64；回弹延长4；合并链求解[0]5、[1]1、[2]1、[0,1]15（均被取代）、[0,1,2]21，延长20，其中被取代的7|
|NB6（审查N3新增）|NB1夹具取`maxSplitDepth = 0`，诊断开与`WorldDiagnostics.none`各跑一次：前74帧不拆分推进，第75帧以`outerBudgetExhausted`冻结；冻结现场只有一次岛求解[0,1]且用满C次，`exhaustedIsland`点名[0,1]，q与各球最大修正各C项、每项2只球且有限，每项q不小于最大修正除以1e-7m，末项q大于1；两次运行第74帧末的状态哈希相同，`exhaustedIsland`逐位相同|t0=0.61667s，64项，首项q 6.8e7，最小1.9e4，末项2.6e4，末项各球最大修正7.93e-6m与4.36e-6m|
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

## NB-I2

`d93c820`，只改`Kernel.swift`（一个参数）与`WorldTests.swift`；`World.swift`与`d17857b`相同。日志在`math-i2/`（`run-green.sh`是`math/run-green.sh`的拷贝，只改了头注释；构建目录`$TMPDIR/balloon-v2-newton-impl/math-i2`）。

### 改动

- **Kernel（设计4.2）。** `stepGlobalMaterialExperiment`加参数`outerIterationCap: Int = 8`（须>0），取代写死的`outerIterationBudget = 8`；到上限仍未收敛照常以`completed`返回（Kernel没有拆分，只作对照）。默认8下KernelTests两后端59/59与`7ba0d24`的日志逐字节相同，P3-M接触12/12也相同；没有其它调用者传这个参数，旧data runner不变。
- **W1。** 三个夹具的Kernel步都传World的`outerIterationCap`（64）。notch第0、1子步在World里要超过8次才收敛（最多22次），原先Kernel停在8次以`completed`提交、6个粒子不同；现在两边逐位相同，并加严为notch各子步Kernel都须`converged`（旧门允许`completed`）。输出加`cap=64`与`maxOuter=22`，stop由`[completed, completed, converged×4]`变为全部`converged`。
- **W50（重锚）。** 装配、K0模式、两种稀疏解、CCD五项仍对`1098087`；四个场景哈希（Accelerate与portable的轨迹和末态）改锚到`d17857b`（NB-I1默认上限64，由该门在那里打印，四份日志一致）：`scenario-accelerate` `ef2783ea58772ce`→`bd5dd938dc201e5f`、`scenario-final-state-accelerate` `13f3db7a2d3f7b59`→`d82580b272675955`、`scenario-portable` `8cf65deef4f85e4`→`84d5c51196a9ced3`、`scenario-final-state-portable` `b2a092ad0eaa80dd`→`506ee84ce7ed85be`，旧值留在注释里。门名改为「W50 assembly, pattern, solves and CCD bitwise against 1098087, scenario against d17857b」，仍按场景逐位检查，红控含义不变（R84等点名W50的红控依然有效；红控脚本只按门号匹配）。
- **GS11（慢尾部的已知夹具）。** 事件run原要求`splits == 0`；改为每帧`stopReason == converged`、全部失败段的原因都是`outerBudgetExhausted`、每个提交段与其全部未被合并取代的岛求解都`converged`，事件序列与解结位置的判据不变。实测第124、125帧各有一段在h（深度0）用满64次，拆一次后收敛；事件序列与`7ba0d24`相同，解结所在段（前0.01667 n_std、后0.00833 n_std）相同到第13位。NB-I1的普查记为1次，是因为旧判据在第一次拆分就抛出，门没有走到第125帧。
- **W66（设计「该门单独取C=64」）。** 门自己设`outerIterationCap = 64`，不依赖默认值；(i)的首段要求不拆分，h下46次收敛（q约0.72）。输出加`cap=64 maxOuter=46`。**W72**（设计之后加入的W66同类门，h下47次）当时同样处理，输出加`cap=64 maxOuter=47`；这一条不在设计5.2节的清单里。审查N1后W72改用默认上限（输出不变），见「独立审查N1至N3」。
- **W58（由NB3取代）。** 删去W58（门数134→133）。为了不丢W58的两项检查，NB3补上：末态位置与两倍上限参照相差≤1e-5m（W58原界，实测0）；W58「滑移状态预测下用尽预算8的段数不超过无摩擦加4」改为工作量界「有摩擦的延长outer之和不超过无摩擦加8」，实测4对2，RA13（只用精确方向）为47，所以RA13在NB3上变红（`math-i2/red-RA13-only-NB3-NB4-NB5.log`：NB3、NB4红，NB5过；NB4红是因为RA13还改变了挤压夹具，使它不再用尽上限）。界为无摩擦的2加8即10，正确值4，RA13为47。

### 门

四份日志（`math-i2/green*.log`）都是133/133。逐门对照（`math-i2/compare-green.log`，对`7ba0d24`与对NB-I1的`d17857b`）：

|日志|对7ba0d24：不触发门|触发门：相同/改变|对d17857b改变的门|
|---|---|---|---|
|Accelerate确定性哈希|95/95逐行相同|5/28|W1、W50、GS11、W66、W72、NB3|
|portable确定性哈希|95/95|6/27（W34在portable上不变）|同上|
|Accelerate|94/95，W2不同|5/28|同上加W2|
|portable|94/95，W2不同|6/27|同上|

不带确定性哈希时W2不同的只有旧实现对照行的`bitwiseThisCall`（true变false），这一行在不带确定性哈希时本来就不稳定（SSF集成README、NB-I1已记），两份确定性哈希日志中它相同。触发门中仍逐行相同的是W42、W57、C8、BM18、BM19（portable另有W34）。

### 其余触发门的新值

判据都没有改，只记录新值；逐行的旧值与新值在`math-i2/new-values.log`（`compare-green.py --values`，Accelerate确定性哈希日志对`7ba0d24`）。与NB-I1的`d17857b`相比这些门的输出没有变。要点：

|门|变化|
|---|---|
|W17、W18、W25|提交段的停止原因由`completed`变为`converged`；W17的W_ext 4.3070e-4→4.3055e-4J、minStripX-plateFace在第6位变，W18的minStripAdvance在第6位变|
|W23|停止原因全变`converged`，gap 3.46e-6→4.58e-6m；C=64下在h=1/960s深度2以33次收敛，离data的最后一层（深度3）还有一层余量（C=32下没有）|
|W51|W23变体的`polylinePieces` 3→4，其余不变；拆分深度同W23|
|W34|force在第14位、rel在第7位变，maxSpeed 3.840e-14→3.829e-14（portable不变）|
|W35|pushed 0.065562→0.065576，endKE 2.65e-9→3.51e-9J|
|W36|minCrossGap 8.3100e-6→8.3102e-6m，内环速度x在第6位变、y -5.58e-4→-5.52e-4m/s，外环速度y 1.512e-5→1.494e-5m/s|
|W43|handWork与expected同时在第7位变（差分规则仍相符）|
|W47、W49、W56|末态哈希`13f3db7a2d3f7b59`→`d82580b272675955`（即W50的场景末态），W47 outers 114→117，W49 convergedOuters 17→20|
|G4|maxTotal在第9位、finalSpring在第10位变，minExternalGap 5.5710e-6→5.5711e-6m|
|W53|比值1.10e-13→8.37e-14（界不变）|
|W55|earlyVcm在第9位、rel在第6位变|
|W59|回弹检查段9→11，worstMove 1.99e-9→3.70e-9m，worstSlip 2.2e-12→6.3e-12m（界1e-7m与4.2e-10m）|
|W61|检查段215→216，worstRestartMove 7.1e-9→1.56e-8m（界1e-7m）|
|C2|endKE 3.88e-9→3.98e-9J，separating 5.571e-4→5.641e-4|
|C10|状态哈希`89afdd501290c001`→`94e35a02012e61a6`|
|GS13|residual8 -5.64e-7→-5.77e-7J，ratio 1.613→1.651|
|W65|endVx在第14位变|
|W67|residual(16)在第6位变，residual(8) -2.954e-7→-2.990e-7J|
|W68|37项中27项变（decay270 0.2036928→0.2036935、decayCubic 0.1658753→0.1657668、decayDefault 0.2626093→0.2625997等）|

Accelerate确定性哈希下改变的28个触发门＝设计5.2节「其余22个」（都在上表）＋设计之后加入的W68、W72＋改写的W1、W50、GS11、W66。

## 红控

NB-I1与NB-I2都不跑全量红控，也没有新增RN1至RN5（NB-I3，见下一节）。NB-I2时已核对：

- **更正NB-I1的核对。** NB-I1写的「273个红控diff在`d17857b`上全部能打上」不对。NB-I2在`d93c820`的源码上逐个`patch --dry-run -p1`，269个能打上（没有fuzz），R6、R7、R15、R57四个打不上：它们的hunk在`World.swift`的`advance`与`advancePiece`里，而`808333c`给这两个函数加了`failed: &failed`参数（失败链），上下文变了。NB-I2没有改`World.swift`，所以`d17857b`上也是这四个。这四个要在NB-I3按`regen.sh`的做法重生（故障本身不变：R6部分提交、R7不切段、R15后半段用整段h、R57失败段仍推进inputTime）。NB-I3的`regen.sh`按fuzz 0判定，受影响的比这里多四个（R77、RF3、RA15、RX7），见「NB-I3」。
- NB-I1时W1、W50、GS11为红，只点名它们的红控为空（R84点名W50，RD16、RD17、RD25、RD34、RD36点名GS11）；NB-I2后这三个门都绿，这些红控恢复作用。登记表里点名W58的只有RA13，W58删去后要在NB-I3改点名NB3（本批已确认RA13使NB3变红）。
- `c8commit`（旧规则）的逐门运行相当于RN1：NB1、NB3、NB4、NB5变红，与设计对RN1的预定（NB1、NB3）一致并更多。
- RA13（关掉滑移状态预测，点名W58）在`d17857b`上W58、NB3、NB5都通过：C=64下回弹在38次内收敛，e=0.1348554与正确值相同，只是延长由4次增到47次、单岛最多38次。上限使这一方向缺陷不再改变结果，只增加工作量。NB-I2给NB3加了工作量界（见「NB-I2」），RA13在`d93c820`上使NB3、NB4变红；登记表的改点名留给NB-I3。

## NB-I3

`4243f44`与本README所在的提交，不改任何Swift源码（`World.swift`、`Kernel.swift`、`WorldTests.swift`与`d93c820`相同）。统一登记表仍是`../phase3-integration-bfd-2026-09-24/math/red-registry.tsv`，diff与重生工具也在那里；本批的运行脚本与日志在`math-i3/`。

### 登记表与diff重生

用BFD集成目录的`regen.sh`（`REGEN_OUT=$TMPDIR/balloon-v2-newton-impl/regen`）把273个红控从各自的来源版本（集成ACD的diff，R23、R59、R73、R94、R110另有BFD分支的版本）重生到实施源码。`regen.py`要求新diff的改动行与来源版本逐字相同：先按fuzz 0打，打不上时按删去行在新源码中唯一定位重锚，都不行就交手工。结果（`regen-status.log`）：

|方式|数量|红控|
|---|---|---|
|上下文匹配（fuzz 0）|235|其余全部|
|按改动行重锚|21|R7、R22、R55、R77、R94、R101、R102、RF3、RA15、RD33、RX4、RX5、RX8至RX14、RX17、RB27；其中R7、R77、RF3、RA15是本批新增的重锚，其余17个在`7ba0d24`上已是重锚|
|手工（`tools/manual/<名>.py`，经`mkdiff.py`）|5|R6、R15、R57、RX7（本批新增），RB6（原有）|
|替换写出的集成新增红控|12|RY1至RY12，照旧由`tools/manual/RY*.py`写出|
|本批新增|5|RN1至RN5|

合计278个。四个新增手工的原因：

- R6、R57是纯插入，插在`advancePiece`的`case .failed(let record):`之后；`808333c`在这一行后加了失败链的`failed.append(...)`，fuzz 0的上下文对不上，而`regen.py`的重锚只按删去行定位，纯插入无法定位。手工插在同一行之后，改动行与来源相同。
- RX7有两组改动，第一组是纯插入，原因同上；改动行与来源相同。
- R15要改的那一行本身多了`failed: &failed`参数，改动行只能比来源多这个参数，`regen.py`按字面比较，所以交手工。故障不变（拆分的第二半段用整段h）。

与`7ba0d24`上的diff逐个比较：38个逐字节相同，227个只变hunk行号，7个上下文变了而改动行相同（R6、R7、R57、R77、RF3、RA15、RX7），1个改动行变了（R15，只多上面那个参数）。重生后的278个diff在实施源码上逐个`patch -p1 -F0 --dry-run`都能打上。

设计5.3节提醒「随候选方向循环缩进的一类（R78、R81、R87等）要按新循环上界重生」。实际上除RN1、RN2外，没有任何diff的改动行含outer循环上界那一行，原有的273个diff也都不引用`outerIterationBudget`；R78、R81、R87都是上下文匹配，只变hunk行号，所以不用按新上界改写。

登记表（`tools/registry.py`）的改动：

- RA13的预定门由已删去的W58改为NB3。NB3继承了W58的滑移预测检查，已改写为「有摩擦延长outer不超过无摩擦加8」。
- R6、R15、R57、RX7的「diff重生」一栏改记手工。
- `gate_override`改为带理由的形式，RX7那一行原来的文字不变。
- 新增RN1至RN5五行（原轨「Newton上限」）。
- 其余行的故障与预定门不变。

### RN1至RN5

都改`World.swift`，diff由`tools/manual/RN*.py`写出。单独运行的日志在`math-i3/named-only/`。

|红控|改动|预定门|单独运行（NAMED_ONLY）|
|---|---|---|---|
|RN1|outer循环上界改回`outerIterationBudget`，并删去「用满即`outerBudgetExhausted`」那一行，即旧规则「预算8、照常提交」|NB1、NB3|NB1：第75帧seed三角不可行，拆到深度3后停轨，即设计1.2节的基线失败；NB3：有摩擦回弹有2段不是`converged`|
|RN2|循环上界写成`outerIterationCap * 8`|NB4|挤压第75帧一次岛求解用了101次（超过64；它在第101次收敛）|
|RN3|上限大于B时，前B次outer跳过主收敛判定|NB2、W50|NB2：C=64的落地第1帧`stalled`；W50：`scenario-accelerate`为`f93509a5d74d0366`，锚值为`bd5dd938dc201e5f`|
|RN4|拆分的guard加`record.reason != .outerBudgetExhausted`，用尽上限直接停轨|NB1|第75帧以`outerBudgetExhausted`停轨|
|RN5|`extendedOuterIterations`只取最后一次岛求解|NB4|P-STRUCT 3只第2子步延长记为0，正确值6（求解11、11、1次）|

设计要求实施批实际跑一次RN5确认变红，这一条已满足。

### 单独验证

共41个红控，逐个以`SKIP_GREEN=1 NAMED_ONLY=1 JOBS=1 RED_LIST=...`运行`math-i3/run-math.sh`，只跑各自的预定门：

- RN1至RN5；
- 全部21个重锚和5个手工的红控；
- 点名改写过的门的红控，共10个：RA13（NB3）、R78（W1、W47、W50；同样点名W1的R77已在重锚之列）、R84（W50）、RD16、RD17、RD25、RD34、RD36（GS11）、RY8、RY9（W72）。

41个都是ok：每个预定门都FAIL（`math-i3/named-only.log`，逐个日志在`math-i3/named-only/`）。每个约1至1.5分钟，其中编译约1分钟。

改写过的门FAIL的都是故障本身对应的判据，不是新加的上限判据：

- R78使W1在notch第0子步有11个粒子与Kernel不同；
- R84使W50的assembly哈希（仍锚`1098087`）不同；
- GS11的五个红控都在事件序列判据上FAIL，例如RD16的「standard: tied and armed」、RD25的「the untie fires once」；
- RY8、RY9使W72的第一段在两种顺序下不再逐位相同；
- RA13使NB3的延长为47，界是10。

没有单独验证的是另外232个：它们在`7ba0d24`上的diff已经逐字节相同或只变hunk行号，且预定门的判据没有改。其中点名W50的红控较多，W50的场景哈希已重锚，含义不变。这232个由全量红控覆盖。

### 交编排者的全量红控（P3-NEWTON-RED）

在本worktree根目录运行一行命令：

```
cd ~/Documents/Dev/BalloonSpace/.claude/worktrees/v2-newton-impl-2026-09-25 && D=data/investigations/rehaul-2026-09/behavior-prototype/newton-budget-impl-2026-09-25/math-i3 && S=$(date +%Y%m%d-%H%M%S) && echo "P3-NEWTON-RED start $S commit $(git rev-parse --short HEAD) output $D/full-red-P3-NEWTON-RED-$S.log" && MATH_SCRATCH="${TMPDIR:-/tmp}/balloon-v2-newton-red-$S" JOBS=4 bash $D/run-math.sh 2>&1 | tee "$D/full-red-P3-NEWTON-RED-$S.log"; echo "P3-NEWTON-RED end $(date +%Y%m%d-%H%M%S)"
```

（审查修改之后以本节为准：WorldTests 134门，登记表283个红控，绿门对照`math-rv`。）

- **耗时。** 先跑绿门，约10分钟：KernelTests两后端、四份WorldTests、P3-M接触。然后是283个红控，每个是完整的WorldTests运行，约3至3.5分钟，JOBS=4时合计约3.5至4小时。
- **增量保存。** 每个红控完成即写`math-i3/red-<名>.log`，并往汇总日志追加一行。中断后可以用`SKIP_GREEN=1 RED_LIST="..."`补跑缺的红控。
- **预期结果。**
  - 绿门：`compare-green.log`四份日志都是134/134，都与`math-rv`（`3e47e61`）逐门相同；不带确定性哈希的两份，只允许W2那一行的`bitwiseThisCall`、`baseRel`不同。
  - 红控：283行都以`| ok`结尾。
- **构建目录。** 构建目录按时间戳独立，不与其它运行共用。
- **不在本命令内的。** P3-M气体的红控（`../../phase3-integration-ssf-2026-09-25/math/p3m-gas.sh`）只打`P3GasMediumMath.swift`，本实施没有改它，不必重跑。

## 独立审查N1至N3

三条都成立，都已修改。源码与门在`3e47e61`，红控在`c414e04`。

### N1（major）：默认上限64没有门守住

**成立。** W66、W72当时都在门内写死`outerIterationCap = 64`，而C=32下会变红的只有这两个门，所以没有门能区分默认32与默认64。原「限制」一节写「W66、W72……C若改小到46以下会变红」，这句不对：它说的是门内的上限，不是默认值。

**修改：**

- **W72改用默认上限。** 它是使裁决16改取64的门：C=32下首段在h、h/2、h/4都用尽上限。默认64下读数不变，仍是`cap=64 maxOuter=47`；默认小于47时首段拆分，门变红。
- **W66不变。** 仍按设计5.2节「该门单独取C=64」。
- **W23加严。** `fast`首帧中，因`outerBudgetExhausted`失败的片，其拆分深度都须小于`maxSplitDepth - 1`，即不得靠用尽上限拆到data的最后一层。C=64下没有这样的片，读数`exhaustedDepths=[]`；C=32下深度2用尽，变红。W51的6个变体用的是W23的夹具，因此由W23这一条同时覆盖。
- **登记表新增RN6。** 故障是默认上限改回32，预定门是W23、W72。单独运行两门都FAIL，W23的消息为「with the default cap 32 no piece may exhaust the cap at split depth >= 2: [2]」，W72的首段拆分。「限制」一节已改正。

### N2（minor）：NB4没有岛合并

**成立。** 普查（`$TMPDIR/.../results/i64*`）里，被合并取代的求解只出现在W12、W51、BM18，最多5次，32条动态里一次也没有。所以原有的NB4夹具与W12都不会发生「被取代的求解超过B」，漏计或漏标都抓不到。

**新增夹具：合并链**（`mergeChainWorld`）。

- **布置。** 三只round normal排成一行（runner构造，`boundaryDrag = .decision270`，零重力，静止），A到B间隔3mm，B到C间隔1mm。一次抓取把A最右顶点拉向右方20mm，抓取柔度2e-5 m/N，一个h内完成。
- **求解顺序。** 首段先各自求解A、B、C；A的路径碰到B，合并为[0,1]求解，15次；B被推动后路径碰到C，再合并为[0,1,2]求解，21次。
- **读数。** 被取代的是[0]、[1]、[2]、[0,1]，`extendedOuterIterations`=20，其中来自被取代求解的有7。

NB4在这个夹具上做以下核对：

- 照常核对簿记，并要求`islands == [[0,1,2]]`、合并2次，被取代的求解依次为[0]、[1]、[2]、[0,1]；
- 至少一个被取代的求解超过B，`extendedOuterIterations`等于被取代部分与最终岛部分之和；
- 每条被取代的记录，与这些球单独组成的World中那一次求解的逐outer记录数逐一相等，例如[0,1]取A、B两只球的World，最终岛15次。三只球的x0/y包围盒互不相邻，各岛都从y=x0起步，所以这是独立来源的核对，不是同一公式。

**新增红控。** RN8：延长不计被取代的求解，NB4报「extendedOuterIterations 13 must be 20」。RN9：合并不标superseded，NB4报「superseded marks」。两者单独运行，NB4都FAIL。

审查指出，失败片上`outerIterations == sum(islandSolves)`一类检查与实现同源。对此，NB6对单岛的用尽片直接要求`outerIterations == C`，且岛求解记录恰为一条[0,1]用满C次。

### N3（minor）：冻结现场的exhaustedIsland无门覆盖、诊断关时为NaN或空

**成立。** 原实现从`WorldOuterDiagnostic`拷贝q与各球最大修正，而这两个字段只在`diagnostics.outerConvergence`开时填写。

**修改（`World.swift`）。** `solveIsland`每次outer都调用`outerConvergence`，只读线性解，结果记进`IslandResult.correctionRatios`与`maximumCorrectionByBody`。梯度恰为0时记0，分解失败时记NaN与空。诊断字段仍只在开关开时填写，`exhaustedIsland`则总取这两列。新增的只是每次outer一遍O(自由度+摩擦行)的读数，不回馈任何决定；四份WorldTests中W51（诊断关的各变体与诊断开逐项相等）照常通过，除下述新增字段外各门逐行不变。

**新增门NB6。** 见「新增门NB1至NB6」的表。诊断关的一次，就是审查所说P-STRUCT退休指令的「诊断关」口径。

**新增红控。** RN7：不填`exhaustedIsland`。RN10：改回取诊断字段，即审查前的代码，诊断关时各球最大修正为空。两者单独运行，NB6都FAIL。

### 验证

- **绿门。** `math-rv/`：四份WorldTests都是134/134，`math-rv/compare-green.log`对`math-i2`（`d93c820`）逐门比较。确定性哈希的两份131个门逐行相同，不带确定性哈希的两份130个门逐行相同，另有W2那一行照旧不稳定（`bitwiseThisCall`、`baseRel`）。改变的只有W23的`exhaustedDepths=[]`与NB4的`mergeChain[...]`两个新增字段，另加新门NB6。W72逐行相同。`Kernel.swift`与P3-M接触没有改，KernelTests与P3-M接触没有重跑。
- **diff重生。** 用`regen.sh`重生（`REGEN_OUT=$TMPDIR/balloon-v2-newton-impl/review/regen`），`regen-status.log`与重生前相同。对重生前的diff：61个逐字节相同，217个只变hunk行号，5个新增（RN6至RN10）。283个diff在`3e47e61`的源码副本上以`patch -p1 -F0 --dry-run`全部打得上。
- **单独验证。** 10个红控以`SKIP_GREEN=1 NAMED_ONLY=1 JOBS=1`逐个运行，预定门都FAIL（`math-i3/named-only-review.log`，逐个日志在`math-i3/named-only-review/`）：新增的RN6至RN10，以及点名改动门的RN2、RN5（NB4）、RY8、RY9（W72）、R18（只点名W23）。其余点名W23的红控，其预定门判据只多了一条检查，不会由FAIL变为PASS，留给全量红控。

## 与设计的出入

1. 上限默认64而不是设计推荐的32：裁决16的条件成立（W72，见上）。设计第3.2节列出的代价随之成立：单帧最坏outer在FD5循环段由59到91（NB1），到上限也不收敛的一类多花一倍；产品延长额度（容量64）下一次C=64的循环求解会耗尽该球的额度。这些属于NB-I4与产品裁决。
2. NB1用`boundaryDrag = .decision270`：默认的边界阻力下FD5 100/100前80帧（以及整条run）没有一次用尽上限，基线也不再停轨，门就失去了它要检的事件；decision270即边界阻力合入前的World，NB1在其上复现了设计的第75帧（用尽后拆分、最小面积比0.2947）。NB4的P-STRUCT 3只同样用decision270，以保留设计`rn5sim.py`的11、11、1次。
3. NB2比较C=8与默认上限（设计写C=8与C=32）；NB3的参照是两倍默认上限（设计写C=64，而默认已是64）。
4. NB5要求每帧后的累计残差都≤0（设计写「累计残差≤0」，这里取每帧都检，比只检末帧更严，两个夹具都满足）。
5. W58本批保留并迁移（`frictionRebound(cap:)`），由NB3取代的删除留给NB-I2；W72是设计之后加入的门，C=64下通过（输出改变）。
6. 诊断比设计4.1节多：`WorldIslandSolveRecord`列表（NB4要核对含合并前求解的延长，段诊断原先不保留被合并取代的求解）、`nominalBudgetFilledSolves`、`WorldStepResult.failedPieces`失败链、`WorldDiagnostics.outerConvergence`开关、逐outer的`maximumCorrectionByBody`。
7. FrictionMain另加`--boundary-drag decision270`（诊断）；P-STRUCT的`outer.py`没有迁移（见「实施」）。
8. 普查的数与设计不同，因为基点换成边界阻力合入之后：动态里未收敛提交由489变为513、用尽上限由1次变为0次；WorldTests触发门由30个变为34个。
9. （NB-I2）W66按设计取「该门单独取C=64」而不是GS11式的判据，因为W66(i)要检的正是首段不拆分；W72（设计之后加入）同样处理。
10. （NB-I2）NB3除了设计写的判据，还继承了W58的末态位置界与改写成工作量的滑移预测检查，使RA13有门可点；W1加严为notch各子步Kernel须`converged`。
11. （NB-I2）Kernel路径到上限未收敛照常以`completed`返回（同设计4.2）；它的`lastIterations`诊断随参数取上限，默认8下不变。
12. （NB-I3）RN1同时恢复循环上界B与照常提交，即设计所说「到B未收敛照常提交」那一支。只恢复「到C照常提交」时NB3抓不到：回弹在C=64内收敛，而设计要NB3也变红。
13. （NB-I3）RN3写成「上限大于B时前B次跳过主收敛判定」。若在C=8时也跳过，C=8与C=64两边会同样只在第8次判收敛，NB2可能逐位相同而抓不到。
14. （NB-I3）RN2的读数是101次，超过64，不是设计写的「超过32次」，因为默认上限改为64。
15. （NB-I3）设计没有提RA13；本批把它改点名NB3，因为W58已由NB3取代。R6、R15、R57、RX7交手工（原因见「NB-I3」）；设计预计的R78、R81、R87一类反而不用改。
16. （审查）W72不再自取C=64，改用默认上限，以守住裁决16（设计只对W66写了「该门单独取C=64」）；W23加「默认上限下不得在深度≥maxSplitDepth-1用尽上限」。
17. （审查）新增门NB6与红控RN6至RN10，设计5.3节没有；`exhaustedIsland`的q历史不依赖诊断开关（设计4.1节把它列在诊断里，但4.4节要产品F4读它）。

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
# NB-I2（d93c820）：各约4分钟、3分钟、15秒
export MATH_SCRATCH=$TMPDIR/balloon-v2-newton-impl/math-i2
bash $D/math-i2/run-green.sh kernel; bash $D/math-i2/run-green.sh world-plain; bash $D/math-i2/run-green.sh world-dh; bash $D/math-i2/run-green.sh p3m
python3 $D/math-i2/compare-green.py; python3 $D/math-i2/compare-green.py --values
# 审查修改（3e47e61、c414e04）：绿门各约4分钟、3分钟；单独验证每批5个约6分钟
export MATH_SCRATCH=$TMPDIR/balloon-v2-newton-impl/math-rv
bash $D/math-rv/run-green.sh world-plain; bash $D/math-rv/run-green.sh world-dh; python3 $D/math-rv/compare-green.py --diff
# NB-I3：登记表与diff重生（约5秒），单独验证（每个约1至1.5分钟，一次一批不超过约10分钟）
REGEN_OUT=$TMPDIR/balloon-v2-newton-impl/regen bash data/investigations/rehaul-2026-09/behavior-prototype/phase3-integration-bfd-2026-09-24/math/regen.sh
MATH_SCRATCH=$TMPDIR/balloon-v2-newton-impl/math-i3 SKIP_GREEN=1 NAMED_ONLY=1 JOBS=1 RED_LIST="RN1 RN2 RN3 RN4 RN5" bash $D/math-i3/run-math.sh
MATH_SCRATCH=$TMPDIR/balloon-v2-newton-impl/review/math-i3 SKIP_GREEN=1 NAMED_ONLY=1 JOBS=1 RED_LIST="RN6 RN7 RN8 RN9 RN10" bash $D/math-i3/run-math.sh
MATH_SCRATCH=$TMPDIR/balloon-v2-newton-impl/review/math-i3 SKIP_GREEN=1 NAMED_ONLY=1 JOBS=1 RED_LIST="RN2 RN5 RY8 RY9 R18" bash $D/math-i3/run-math.sh
```

`math-i3/run-math.sh`把红控日志写进`math-i3/`，单独验证的日志已移到`math-i3/named-only/`（NB-I3）与`math-i3/named-only-review/`（审查），以免被全量运行覆盖。

所有运行`VECLIB_MAXIMUM_THREADS=1`，P3-A runner与WorldTests用Accelerate，P-STRUCT用portable；逐门运行加`SWIFT_DETERMINISTIC_HASHING=1`。帧记录与普查在`$TMPDIR/balloon-v2-newton-impl/results/`（不入库）。`math/run-green.sh`是SSF集成`run-math.sh`绿门部分的拷贝，编译命令相同，日志写本目录，WorldTests逐份串行。

## 文件

- `build.sh`、`run-nb.sh`、`run-set.sh`：构建与运行（由设计证据的同名脚本改写：源码提交、臂与临时目录不同）；`arms/census.py`（普查臂）、`arms/common.py`（拷贝）。
- `framecompare.py`、`gatecompare.py`、`exhausted.py`、`censustable.py`、`centroiddiff.py`：汇总，产物在`summaries/`。
- `math-i2/`（NB-I2，`d93c820`整体运行）：`run-green.sh`、四份`green*.log`、`kernel-tests*.log`、`p3m-contact-green.log`、`compare-green.py`与`compare-green.log`、`new-values.log`（触发门的旧值与新值）、`red-RA13-only-NB3-NB4-NB5.log`（RA13的diff打在`d93c820`上，只跑NB3至NB5）。
- `math-i3/`（NB-I3）：
  - `run-math.sh`：SSF集成`run-math.sh`的拷贝，只改目录、默认构建目录与绿门对照，读统一登记表；
  - `compare-green.py`：对照`math-i2`的绿门日志；
  - `named-only.log`与`named-only/red-*.log`：41个红控的单独验证（NB-I3）；
  - `named-only-review.log`与`named-only-review/red-*.log`：审查修改后10个红控的单独验证。
- `math-rv/`（审查修改，`3e47e61`整体运行）：`run-green.sh`、四份`green*.log`、`compare-green.py`与`compare-green.log`（对`math-i2`）。
- 统一登记表目录`../phase3-integration-bfd-2026-09-24/math/`（NB-I3改动）：
  - `red-registry.tsv`、`regen-status.log`、283个`red-*.diff`；
  - `regen.sh`与`tools/registry.py`；
  - `tools/manual/`下新增R6、R15、R57、RX7、RN1至RN5，审查后加RN6至RN10。
- `math/`：`green*.log`、`kernel-tests*.log`、`p3m-contact-green.log`（`d17857b`整体运行）、`compare-green.py`与其日志、`green-<标签>.log`（逐门运行的拼接：c8commit、c32、c64、i64）。

## 限制

- 只有设计证据的32条动态与WorldTests的门（普查时134个）；窗口resize、多扇窗口、notes与donut带摩擦、气体动态、P3-B手的动态没有跑（同设计）。portable后端只用于P-STRUCT的6个场景与两份WorldTests日志。
- 默认边界阻力下的动态没有一次用尽上限，拆分路径只由WorldTests与decision270的NB1、NB4夹具覆盖。
- 全量红控没有跑，由编排者跑（P3-NEWTON-RED，见「NB-I3」）。单独验证覆盖41个红控（NB-I3）加审查后的10个；其余只变了hunk行号或逐字节不变，它们仍变红是推论，要由全量运行证实。NB4的合并链与NB6排在各自门的末尾，某个红控若在其中崩溃，只影响其后的门，这一点也由全量运行证实。单独验证只跑预定门，不能说明红控在其它门上的表现。
- 成本只按outer次数计，没有测指令或CPU。
- GS11、W66、W72依赖上限64。GS11每次run有两段用满64次后拆分。W66门内自取C=64，首段要46次，不受默认值影响。W72用默认上限，首段要47次，默认值小于47时首段拆分、W72变红（RN6用32验证）。W23在默认值使深度2用尽时变红。默认值在47至63之间时，W23、W51的深度2与W72都还收敛，这一段没有门区分。
- `exhaustedIsland`在诊断关时也计算q与各球最大修正，每次outer多一遍O(自由度+摩擦行)的读数；P-STRUCT一类的成本测量若要与审查前逐位比较CPU，须注意这一点（结果不变）。
- 1.x与2.x差异的登记（设计第9节，`docs/v2-vs-v1-differences.md`）本批没有做。
