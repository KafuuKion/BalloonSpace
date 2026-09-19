# 1.2.1当前物理内核接入地图

## 范围与结论

本文件按main提交`8b836630b8883db774338e40e5448f92271f650e`只读核对。1.2.1是最新定性行为比较基线；`701b9a5eefb609b5cee2e9f809b8616759308118`及`baseline-legacy/`只保留历史证据，不由新结果覆盖。本轮没有编译、运行、改产品源码或扫描参数。

当前源码没有名为`explicit`的枚举。下文所称旧显式路径是`SolverOptions.MembraneSolver.iterative`的多尺度Jacobi位置投影。历史的`.implicitArea`已经实现膜与腔面积KKT，决策97也已证明「面积KKT本身可行但被后续面积投影和欠松弛部分抵消」（`docs/development-guide.md:382-405`）。新原型应复用该结论和算子，不再重造KKT候选。

核心缺口已经由代码证明：当前每个子步依次做膜、接触、腔面积与边、附着及多个兜底，每一段都能继续改同一组位置；只有最后才统一回算速度。接触无法看见其后面积、边和附着新造成的穿入，膜与腔也无法在接触位置上共同收敛。新求解器的最小目标是让膜、腔、抓取和接触在同一预测位置上反复线性化与迭代，位置只提交一次，随后统一回算速度。旧求解器保持原分支，可回退。

## 当前子步与可复用量

|阶段|当前入口与单位|可复用部分|真实缺口|
|---|---|---|---|
|世界公开入口|`PhysicsWorld.step`位于`Sources/BalloonCore/PhysicsWorld.swift:248-299`，公开契约见`docs/development-guide.md:959-966`。位置m、时间s、质量kg、力N、压强Pa|命令处理、生成队列、固定子步切分、`WorldSnapshot`生成全部保留|不得改变`WorldCommand`、`WorldSnapshot`或`.balloonmesh`字段|
|气体与外力|`PhysicsWorld.substep`先更新气体网络和喷流，再施加表面力与抓取力（`PhysicsWorld.swift:2312-2346`）|`GasNetwork.update`、静压、重力、浮力、阻力、喷流仍可生成预测所需外力|抓取在`applyGrabSpring`中只按子步起点求一次力，随后不再看接触或膜的新位置（`PhysicsWorld.swift:1538-1618`），不满足「抓取与接触共同迭代」|
|预测与旧膜|`SoftBalloon.beginSubstep`保存`previousPositions`、积分到预测位置，并立即运行`iterative`或`implicit/implicitArea`（`SoftBalloon.swift:1613-1651`）|质量更新`updateMasses`（`SoftBalloon.swift:481-499`）、预测积分、`prepareBending`（`SoftBalloon.swift:2840-2921`）可复用|预测和膜必须拆开。新路径若调用现有`beginSubstep`，会在统一系统前先改一遍位置|
|膜行|迭代版与隐式版共用关键形态目标、跨度、张力和拉伸模量。`prepareBending`给出`F=2T(λ)D`和`2T'(λ)D`，单位均为N，跨度与弦长约束值为m（`SoftBalloon.swift:2840-2897`）|关键形态插值、松弛淡出、跨度表、目标缩放、质量、`BandedCholesky`均可复用|跨区域跨度仍用中心顶点的单一`σ`，源码已标明目标不自洽（`SoftBalloon.swift:2667-2669`）。这项必须作为真实形状场景的失败信号处理，不能重新扫描历史已否决的均值或逐顶点σ方案|
|现有膜隐式解|组装`(M/dt²+Σk∇C∇Cᵀ)δ=-ΣkC∇C`，`M/dt²`单位kg/s²，长度行的`k`单位N/m（`SoftBalloon.swift:2593-2656`）|多尺度带状组装、Cholesky与刚体分量清零可直接抽到新装配器|它只按单个轮廓链求解，无法容纳跨球接触；切口跨越的膜行会被略去|
|腔面积目标|`Region.volume(A)`：blob为`c'(A-A_defl)^(3/2)`，tube为`π(A-A_defl)²/(2L_std)`，输入m²、输出m³（`Region.swift:158-180`）。`equilibriumArea`求`nRT/(V(A)-V_liq)-p_env = T(λ)·tensionScale·thicknessScale·P/A`，两侧均Pa（`Region.swift:239-277`）|`volume`、逆映射、`liquidOnlyArea`、`equilibriumArea`和面积梯度都可复用|当前只提供一维平衡根与目标面积，没有供联合Newton使用的标量势能、压力残差导数或一致切线。新原型可先把`A-A_eq=0`作为行，但不能把它宣传成完整能量模型|
|现有面积KKT|`implicitArea`已有`Aδ+Gλ=rhs`、`Gᵀδ=-C_A`的Schur补，`C_A`单位m²、面积梯度单位m（`SoftBalloon.swift:2703-2769`）|面积梯度、Schur补与小稠密解全部复用|只接整条边界落在同一链内的腔，跨环腔跳过（`SoftBalloon.swift:2714-2722`）。KKT在`beginSubstep`读取上个子步留下的`targetArea`，本子步的新平衡目标要到后面的`projectGasArea`才写入，全仓只有`SoftBalloon.swift:2295、2312`两处赋值；随后旧面积投影又无条件解一次（`SoftBalloon.swift:1654-1665、2308-2335`）。目标滞后一子步与重复投影共同污染当前结果|
|边与形态|`projectEdges`是软XPBD边长行加`λ_max`硬上限，`C`单位m、柔度`1/k`单位m/N，分母为`1/kg+compliance/dt²`（`SoftBalloon.swift:2339-2414`）；形态目标见`SoftBalloon.swift:2923-2972`|边拥有关系、静息长度、厚度、关键形态和目标面积可复用|`.implicitArea`未被视作「隐式膜已拥有边」，所以它还会再跑软边目标，条件只认`.implicit`（`SoftBalloon.swift:2355-2359`）。新路径必须把所需边行放入同一系统，不能在提交后再跑旧投影|
|接触候选|`ContactSolver.buildCandidates`按层级、排除集和一帧速度余量生成顶点对边候选（`ContactSolver.swift:372-410`）|层级过滤、共享气嘴排除、网格候选及最近边几何可复用|候选只在`beginFrame`建一次并跨全部子步复用（`PhysicsWorld.swift:2220-2301`）。统一非线性迭代中若大位移生成新接触，活动集不会新增|
|接触投影|接触行是`C=dist-rSpacing≥0`，梯度作用于1个顶点和边的2个端点，按逆质量分配；单位m（`ContactSolver.swift:1115-1160`）|最近特征、法向、环距、目标间距、摩擦和质量权重可复用|`ContactSolver.project`同时做活动集、位置累加、限幅、摩擦、解缠、诊断与`previousPositions`搬运（`ContactSolver.swift:779-826、1174-1246`），没有只读「生成约束行」入口，不能直接并入共同迭代|
|接触之后|接触后依次再跑面积、边、形态（`PhysicsWorld.swift:2462-2465`）、贴住/橡皮筋/结口/共享节点（`:2467-2489`）、二次边长兜底和翻转复位（`:2491-2500`）|附着对象及结口几何仍可复用|这些步骤会在最后一次接触之后再改位置。产品级统一求解若仍把它们留在提交后，就不能声称位置集合已共同收敛|
|速度提交|`endSubstep`最后用`v=(x-x_previous)/dt`统一回算，再做阻尼与速度上限（`SoftBalloon.swift:1806-1839`）|这一提交点应保留为新路径唯一速度更新|多处旧修法先同步改`previousPositions`以把位置修正当作搬运，例如`clampEdgeStretch`（`SoftBalloon.swift:742-768、925-954`）和接触搬运。这会从速度中抹掉求解器位移，不能混入新路径|

## 最小接入方案

1. 在`PhysicsWorld.substep`保留现有分支不动。新增内部求解器模式只改变子步内部调度，不改变公开命令、快照或资产。局部原型仍标为可行性验证，未过真实行为和性能前不设为默认。
2. 将`SoftBalloon.beginSubstep`拆成「更新质量与预测位置」和「旧膜投影」两段。旧分支按原顺序调用；新分支只得到预测位置`x*`、子步起点`x_n`、质量和外力。
3. 新分支在同一位置数组上装配膜跨度/边、腔面积、抓取和活动接触行。膜复用`prepareBending`；腔复用`equilibriumArea`与已有面积梯度；接触复用候选过滤和最近特征。抓取不能先调用`applyGrabSpring`再宣称联合求解，应把同一锚点权重、有限刚度、阻尼和力上限写成该次求解的行或残差，并在每轮读当前锚点位置。
4. 每轮先按当前迭代位置刷新区域面积/周长和活动接触。首个原型可复用宽候选集并重选最近特征；若修正能越过候选余量，则在外层轮次重建候选。否则「面积或抓取推出新接触」仍会漏检。
5. 收敛后一次性提交位置，然后只调用一次现有速度回算与明确的速度耗散。新分支不得再调用旧`projectMembrane*`、`projectGasArea`、`projectEdges`、`ContactSolver.project`、`clampEdgeStretch`或以`shiftPrevious`实现的搬运。某项旧兜底只有在其原失败场景由新行覆盖后才能移出默认路径。
6. 贴住、橡皮筋、结口、共享气嘴节点和翻转复位若暂未装配，原型场景必须明确排除它们。默认切换前需把会改位置的这些步骤并入同一外层迭代，或在它们之后再次解接触与膜；否则统一提交的性质不成立。

这个接入点保留现有世界边界：`step`仍是唯一产品状态入口，`WorldCommand`、`WorldSnapshot`与`.balloonmesh`无字段变化。现有`iterative`、`implicit`、`implicitArea`继续作为完整旧路径回退。

## 会污染新路径的旧限幅与搬运

|旧调用|代码位置|对新求解判断的影响|新路径处理|
|---|---|---|---|
|膜单顶点位移帽`maxBendingCorrection`、欠松弛`membraneRelax`、搬运`membraneTransport`|`SoftBalloon.swift:2778-2795`；产品值在`PhysicsWorld.swift:1965-2001、2028-2045`|会把残差不收敛伪装成「稳定」，并把部分膜位移从速度中删除|首批解析行不用这些帽；若动态需要全局化，记录真实残差与步长，不能把旧帽夹在统一解之后|
|面积单顶点位移帽`maxAreaCorrection`|`SoftBalloon.swift:2325-2335`|面积与接触冲突时只截面积一方，继续形成顺序优先级|共同系统内用残差/线搜索处理，不调用旧面积投影|
|逐边硬回拉与颈宽帽|`SoftBalloon.swift:742-768、925-954`，每子步两次调用见`PhysicsWorld.swift:2491-2496`|直接改`positions`和`previousPositions`，能掩盖边行失败并绕过接触|材料极限作为共同单向行；未装配前不能用其结果宣称新solver稳定|
|接触`maxCorrection`、接触搬运与法向阻尼|`ContactSolver.swift:1115-1120、1174-1217`|帽会留下穿透，搬运会抹速度，二者混合后无法从位置残差判断收敛|原型行只保留真实单向约束；耗散在统一速度阶段明确处理|
|深重叠、耳朵整体推出|`PhysicsWorld.swift:2387-2459`|质心搬运绕过膜与接触活动集，会把缠绕问题转成瞬移|两个真实形状场景通过前不得靠该搬运判绿|
|翻转复位`unfoldInvertedRegions`|`PhysicsWorld.swift:2497-2500`；历史代价见`docs/development-guide.md:462`|按静息刚体拟合搬位置，可穿过别的轮廓；会掩盖膜/接触本身是否阻止翻转|作为失败诊断计数保留，首批新路径一旦触发即判该场景未解决|
|末端新自交夹持`clampFreshSelfCrossings`|`SoftBalloon.swift:1806-1818`，成因说明见`ContactSolver.swift:1221-1233`|把接触后由面积/形态造成的新交叉回退，恰好掩盖共同迭代缺失|新路径首批真实场景中关闭其判绿作用，只记录是否本会触发；不能直接删旧路径|
|形变和刚体速度帽|`SoftBalloon.swift:1830-1837`|不改本子步位置，但能遮住不稳定求解产生的异常速度|允许作为产品最终安全边界；验收同时记录帽前速度或命中次数，命中即查求解残差|

## 水和多腔边界

区域层已经按腔保存`moles`与`liquidVolume`（`Region.swift:67-85`），面积目标也使用本腔`V_liq`。因此共同位置求解可以让各腔的目标面积与膜、接触同时收敛，但它不能决定水应在哪个腔。

当前液体搬运由`GasNetwork.transferLiquid`单独按液面高度、通道截面、堰和库存/容量限制执行（`GasNetwork.swift:1094-1153`）；喉道本身按设计不记内容物（`Region.swift:3-6`）。`LiquidCommandTests`还明确覆盖「气嘴腔无水、其他腔有水」这一可达状态（`Tests/BalloonCoreTests/LiquidCommandTests.swift:475-492`）。所以用户反馈的「混相部分腔无水」不能预先归因于位置求解器：若命令或输送后库存仍在错误腔，应修`GasNetwork`的放置/输送；若库存正确而轮廓、压力或水位画面不对，才进入联合位置求解或渲染。失败后的动作由逐腔库存先行区分，不为新solver增加猜测性水行。

## 首批解析回归

以下3例来自`codex/solver-feasibility`提交`d7c03b164b617d946b5f59e718007b6f0d40a53b`，原型文件为`coupled-linearized/ConstraintRows.swiftfrag`，独立检查为`check_rows.py`。它们只验证统一行算子的累计柔度与接触互补，不证明实际solver可用。

共同参数：一维质量`m=1kg`、`dt=0.1s`、弹簧`k=100N/m`，后向欧拉位置解为`x=(m·x_pred/dt²+k·x_rest)/(m/dt²+k)`。

|解析例|独立expected|检测的具体失败|失败后的动作|
|---|---|---|---|
|自由弹簧：`x_pred=-0.1m`、`x_rest=-0.2m`|`x=-0.15m`|累计乘子漏掉`compliance/dt²·lambda`会错误趋向`-0.2m`|只修行更新与累计状态，不进真实形状|
|同一弹簧加墙`x≥0`|接触激活，`x=0m`；按原型符号约定接触乘子≤0|失败表示单向投影、质量权重或互补条件错误|只修接触行符号与活动条件|
|释放方向：`x_pred=-0.1m`、`x_rest=0.2m`、同一墙|自由解`x=0.05m`，墙不激活，接触乘子为0|若墙仍有乘子，说明接触黏着或活动集不释放|修活动集释放，不加分离速度或容差帽掩盖|

这3例没有腔面积或多自由度，不能替代已有`implicitArea`历史。下一阶段若增加面积解析例，应直接复用现有面积梯度和Schur补，以独立几何expected验证新装配，而不是复制一套KKT名称。

## 首批两个真实形状场景

|场景与现有入口|应观察的正向行为|检测的具体失败与处理|
|---|---|---|
|两只放空球接触：`scripts/dev/deflated_main.swift:3-18、817-820`的`--pair --scenarios dd`，一只放空形状以0.6m/s撞静止的放空bunny|两层松弛球皮接触、压扁和滑移后能自然分离；不持续缠斗，不靠整体瞬移，不因稳定而变成硬壳|若出现真交叉、持续被包含、异常质心加速或触发深重叠/翻转兜底，统一接触活动集尚未解决当前反馈。先看共同残差和接触方向，不恢复旧耳朵整体推出|
|放空rabbit-cookie撞标准bunny耳朵：`scripts/dev/ear_capture_main.swift:241-278、443-458、477-489`，`--shape rabbit-cookie --aim tip|slot --mode throw|drag`|bunny耳朵可柔软弯曲，cookie可接触与滑出，末态无顶点被耳槽持续包含、无真交叉；两球保持可辨识形状并自然衰减|若只靠统一法向仍因四面法向抵消而卡住，需改活动接触/非线性更新；若只能靠提高刚度通过，则未满足柔软正向行为，不能判绿|

这两个场景覆盖当前「放空双球缠斗」与「放空rabbit-cookie/标准bunny耳」反馈。混相部分腔无水先走上一节的逐腔库存分流，不把第三个上游模型问题塞进位置solver的首批形状门。

## 设计边界

- 决策123证明翻转复位可能增加跨轮廓穿行（`docs/development-guide.md:462`）；决策147证明只改位置或同步搬`previousPositions`会让真实路径和速度读数分离（`docs/development-guide.md:510`）；决策149和151证明抓取产品路径是有限力弹簧，旧位置式抓取已失效（`docs/development-guide.md:514、518`）。新接入必须按这些已知事实工作。
- 解析3例通过只代表行算子符号和累计柔度正确。没有真实资产、非线性接触、抓取、腔目标、结口、液体或性能结果时，只能称局部原型。
- 默认切换仍需按`INVARIANTS.md`的正向行为验证柔软、弹性、自然回弹、颈部伸长变宽、3D物体观感和水球重量形态。1.2.1旧数字用于定位变化，不作为新模型必须复制的精确轨迹。

## 补充：2D膜边、面积与气流压力入口

本节只核对当前2D模型，不调查3D。

### 物理膜边与区域边界

`SoftBalloon`把每个轮廓顶点`i`对应的物理膜边定义为`i→nextVertex[i]`；outer环逆时针、hole环顺时针（`SoftBalloon.swift:168-173、216-250`）。区域的`vertexIDs`则是用于有符号面积的闭合多边形，允许在两段真实轮廓之间用虚拟弦闭合。构造时只有相邻outer顶点，或按反向遍历的相邻hole顶点，才进入`Region.edgeIDs`和`edgeOwner`；其余闭合段不是膜边（`SoftBalloon.swift:260-290`）。`regionPerimeter`只累加这些`edgeIDs`（`SoftBalloon.swift:514-517`）。因此：

- outer和inner轮廓边都是真实乳胶。donut与treble的hole环不是空白的计算边界，它们是孔洞周围的实际内侧球皮，应进入膜拉伸、弯曲、质量和接触。
- donut相邻扇区之间的径向共享弦，以及普通腔/喉道多边形的闭合弦，不在`nextVertex`拓扑里，不是乳胶，不应进入材料能量或乳胶质量。
- `edgeOwner[e]`与`regions[owner].edgeIDs`是逐物理膜边装配的直接入口。新材料装配可遍历`e∈0..<vertexCount`，读取端点`e,nextVertex[e]`、`restEdgeLengths[e]`、`edgeOwner[e]`及该区域厚度。无需从每个区域多边形再次推断边，也不能把其闭合弦加入膜行。

按上述构造器同一规则静态解析当前7份`.balloonmesh`，结果如下。该检查检测「同一真实轮廓边被多个区域重复计膜」或「没有区域拥有的漏边」；任一非0都应先修资产分区或构造器，再谈材料能量。本批结果均为0，所以不改变设计动作。

|形状|outer物理边|inner物理边|恰好一个owner|重复owner|无owner|
|---|---:|---:|---:|---:|---:|
|bunny|96|0|96|0|0|
|donut|96|48|144|0|0|
|heart|96|0|96|0|0|
|notes|96|0|96|0|0|
|rabbit-cookie|96|0|96|0|0|
|round|96|0|96|0|0|
|treble|96|48|144|0|0|

`edgeOwner`是单值数组，若未来资产真把同一物理边列入两个区域，后声明者会覆盖它，而两个区域的`edgeIDs`仍会各自保留该边。因此默认切换前只需对新资产沿用「每条物理边恰好一个owner」这个现有可达不变量，不需要新增通用防御层。

### 各腔有符号面积梯度

各腔面积入口是`PolygonMath.signedArea(of:indices:)`；当前硬面积投影与`implicitArea`各自内联了同一梯度（`SoftBalloon.swift:2314-2335、2723-2736`）：对区域有序顶点`v_i`，`∂A/∂x_i=0.5(y_next-y_prev)`，`∂A/∂y_i=-0.5(x_next-x_prev)`，梯度单位m，面积残差单位m²。新装配应抽取并复用这一份有符号梯度，不能改成`abs(area)`，否则翻转时方向信息丢失。

面积多边形必须保留虚拟闭合弦，否则donut扇区与喉道面积不再闭合。相邻donut扇区的共享弦不是材料边，但会分别出现在两边的面积梯度中，方向相反；两腔乘子相同时其内部贡献抵消，乘子不同时会留下差值。代码已证明这一数学结构，尚未证明「瞬时压差应否通过虚拟分区端点作用到球皮」的材料解释。联合能量原型应把它作为显式模型选择，不把虚拟弦误称为膜。

### 形态目标与腔间气流

形态匹配当前产品默认开启：`PhysicsSettings.softness`默认50（`PhysicsSettings.swift:97`），`SoftnessMapping.shapeMatchingBeta(50)=0.05`（`LatexLaw.swift:109-119`），`currentOptions`仅在柔软程度0时设为1，其余区间也始终大于0（`PhysicsWorld.swift:2003-2015`）；`projectInternalConstraints`在`beta>0`时每子步调用形态匹配（`SoftBalloon.swift:1654-1665`）。所以新材料原型若不装配shapeMatching，必须明确这是移除当前常驻恢复项，并用七形状三态、颈部和松手恢复验证替代机制，不能称为纯求解器重排。

腔间气流确实由平衡压力驱动。`GasNetwork.update`先把`Region.equilibriumPressure`写入`chamberPressures`供喷流和喉道目标使用（`GasNetwork.swift:977-987、1050-1076`）；`solveFlow`又以`equilibriumPressure(moles:)`计算每腔`dp`，并用有限差分求`∂dp/∂n`装配`(I+dt·L·S)δn=-dt·L·Δp`（`GasNetwork.swift:1156-1195`）。这不是当前几何压力，而是每个试探摩尔数对应的一维平衡面积压力。

若新原理只要验证「固定当前几何下的实际气压是否应驱动腔间流」，最小改动面仅在`solveFlow`的`dp/sens`来源：给`Region`现有`gasLawPressure(env:)`（`Region.swift:367-370`）补一个内部的假设摩尔数参数，按当前`V(A)-V_liq`返回`dp=nRT/V_g-p_env`与解析灵敏度`RT/V_g`，替换`GasNetwork.swift:1164-1170`。喷流与喉道仍可暂时保留现有`chamberPressures`，这样单因果实验只比较腔间流动驱动力；若连喷流/喉道一起换，应另改`:981、1053`，那已不是最小实验。纯液体或`V_g≈0`的定义需由模型实验明确，不能照搬气体导数后宣称混相已解决。
