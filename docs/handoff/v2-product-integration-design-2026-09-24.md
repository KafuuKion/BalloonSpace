# 2.x产品接入设计：在PhysicsWorld契约后面替换内核

2026-09-24，Claude Opus 5.5，分支`claude/v2-integ-design-2026-09-24`（基点main `32e8405`）。本文只写设计，没有改代码，也没有新跑计算。文中「已合入」指main `32e8405`上的内容（决策253至279），「在飞」指同日仍在各自worktree进行的P3-A摩擦、P3-C1层级与延迟加入、P3-D1单气室气体、边界迎风阻力实施（BFD加增补A，含Q62两个旋转设置项），以及刚开工的SSF Swift移植与性能结构两轨。本文取代第三阶段设计（`docs/handoff/v2-world-phase3-design-2026-09-23.md`）J节中「P3-J PhysicsWorld适配层，另行设计」一行；该文I节的命令与快照对应是本文第2节的起点，本文补齐现状、缺口与批次。1.x保持1.2.2build16，本文任何设计都不改已发布1.x包的行为。数字凡未注明来源的，均取自对应决策与证据README，不是本文新测。

## 0 结论摘要

- 目标架构：新增只依赖Foundation的库target `BalloonKernel`，把data原型的`Kernel.swift`、`World.swift`、`PortableSparseCholesky.swift`、`P3ContactMath.swift`、`P3GasMediumMath.swift`（及其后各批新文件）原样迁入，只改可见性并去掉Accelerate、Darwin与后端选择；`BalloonCore`保留命令、快照、设置、资产、层级与退避策略等世界语义，`PhysicsWorld`改写为包住`BalloonKernel.World`的一层。公开契约（`init(settings:rng:)`、`step(realElapsed:obstacles:commands:maxSubsteps:)`、`WorldCommand`、`WorldSnapshot`）不变，只加少数快照字段。legacy软体、接触、气体网络、附着与退避状态机整体移出编译。
- 不设双内核：不做运行时设置切换，也不做编译开关。与1.x的对比靠版本化旧包（`build/BalloonSpace-1.2.2.app`按开发指引2.5保留）。main保持可发1.x；PhysicsWorld的切换在长期整合分支上做，2.0验收后合入main。内核源码在四条在飞轨合入后一次移交到`Sources/BalloonKernel/`（在main上不被任何产品target依赖），此后第三阶段剩余批次直接在那里开发，data脚本改为编译Sources路径，任何时刻只有一份内核源码。
- 命令与快照：抓取、移动与窗口几何（离线关键帧、resize、延迟加入）已合入；摩擦、层级、单气室气体与旋转设置在飞；连接、多气室、气嘴流出、介质、柔软度、液体与退避尚未开工。本文另查出第三阶段计划没有覆盖、但产品必须有的六个内核缺口N1至N6：运行期增删球与空世界、窗口的流式关键帧与移除、显示器边界的侧墙与天花板及多显示器、分岛独立提交、诊断关闭时仍要给出的快照读数、分岛并行。
- 整步失败：data原型拆分3层仍失败即停，产品不能停。推荐的组合是「分岛独立提交」为前提，依次「失败岛局部加深拆分（有每帧工作上限）」「冻结该岛一段（位置不变、速度清零、记账）」「下一段起点失去合法性的对转入延迟加入」「同一球连续冻结K段后按当前质心与朝向从参考几何重建并记录」，拒绝降刚度、速度帽、全局阻尼与提交未经接受检查的迭代点。冻结与重建的可见程度与K值是需求方裁决点。
- 性能：data单只round每1/120s约4.2ms、两只约10.9ms、5只约48ms（决策278），即单球已占半个核，产品默认最大20只。多球成本是接入产品的阻塞项；本文只定接口（核内确定性、分岛并行不改结果、负载调速在App侧），成本上限的行为合同交需求方。
- 现在就能并行或提早开始的步骤见10.2：可移植Cholesky先行移交与XCTest化、产品版资产适配器（在data以新文件写）、产品规模成本基线、产品场景失败频率普查、整合分支的1.x测试处置清单。

## 1 目标架构

### 1.1 边界

- `BalloonKernel`：纯数值。粒子、材料三角、共享腔、空气阻力、材料耗散、自接触与跨球接触势垒、外部几何（窗口外切折线、地面、边界墙）、CCD与接受检查、稀疏分解、输入调度与账本，以及第三阶段各批的摩擦、抓取锚点、层级过滤、气体Φ表、介质、柔软度、连接等式约束。只import Foundation；不认识`BalloonShape`、颜色、层级枚举、窗口ID等产品概念，只认body与external的整数下标。
- `BalloonCore`：世界语义。`PhysicsWorld`门面、命令翻译、出生位置、层级与退避策略（`RetreatController`）、资产到参考几何的适配、快照构建、设置映射、气体种类注册、渲染几何层。仍然只import Foundation（开发指引3.1、10.1不变量）。
- 依赖方向：`BalloonKernel` ← `BalloonCore` ← `BalloonMeshKit`、`BalloonSpace`、`balloonc`、`balloonbench`。SSF认证器要在Kernel实际回放路径上检查（决策274），所以`BalloonMeshKit`的SSF Swift移植经`BalloonCore`传递依赖`BalloonKernel`。
- 可见性：门面要用的World与Kernel接口从`internal`改为`package`（swift-tools 5.10支持，包内跨模块可见、包外不可见），不设`public`；测试用`@testable import`。data harness把Sources文件与测试main一起交给swiftc编成一个模块，`package`与`internal`在那里没有区别，data门照常访问内部成员。

### 1.2 新文件与类型

|位置|文件|来源与内容|
|---|---|---|
|`Sources/BalloonKernel/`|`Kernel.swift`|data `Kernel.swift`原样迁入；去掉`import Accelerate`、`import Darwin`、`BALLOON_SPARSE_BACKEND`环境变量与Accelerate分支（portable唯一），`clock()`计时改为可注入的计时闭包（缺省不计时）|
||`World.swift`|data `World.swift`原样迁入，同样去掉Accelerate与Darwin；N1至N6在此实现（第2.3节）|
||`SparseCholesky.swift`|data `PortableSparseCholesky.swift`（决策276）|
||`ContactMath.swift`、`GasMediumMath.swift`|data `P3ContactMath.swift`、`P3GasMediumMath.swift`，去掉`P3`前缀只改文件名，类型名暂不改以免牵动在飞分支|
||第三阶段后续各批新文件|摩擦行、层级过滤、气体网络、BFD、连接等，按各批实际拆分|
|`Sources/BalloonCore/`|`PhysicsWorld.swift`（重写）|门面：持有`World`、资产参考库、每球产品元数据（ID、形状、颜色、图案、层级显式标记、禁用退避、选中）、失败策略状态、出生队列与`RandomSource`；`step`按第2节翻译|
||`KernelAssetAdapter.swift`（新）|`BalloonMeshAsset`→`ReferenceShape`、初态、质量、阻力系数、`weightRatio`、气嘴与颈规格；取代`data/.../probe/AssetAdapter.swift`；按（形状，尺寸倍率）缓存|
||`ObstacleBridge.swift`（新）|`ObstacleSnapshot`→窗口流式关键帧、边界墙、层级过滤输入（N2、N3）|
||`SnapshotBuilder.swift`（新）|World已提交状态→`BalloonSnapshot`各字段（第2.2节）|
||`RetreatController.swift`|data `P3RetreatController.swift`迁入（P3-H接线）；App现用的`RetreatStateMachine.canHoldManualMove`、`coverageReleaseThreshold`、`squeezeReleaseMaxOverlap`在此给出同义纯函数|
||`RopeChain.swift`|从`Attachments.swift`拆出的珠链视觉（Q58第14条：绳重只作视觉）|

### 1.3 1.x模块的去留

|模块|处置|说明|
|---|---|---|
|`Geometry.swift`、`GeometryExtras.swift`、`HitTest.swift`、`InteractionBindings.swift`、`BalloonDecor.swift`、`GasRegistry.swift`、`Obstacles.swift`、`WindowFrameInterpolation.swift`、`RandomSource.swift`、`PhysicsConstants.swift`、`DefaultDerivation.swift`|保留|与内核无关，或为标准态构造公式（决策275的质量口径与之逐例对照）|
|`BalloonRenderMesh.swift`|保留|细分与预平滑只作用于渲染副本|
|`BalloonMeshBuffers.swift`|改写|内部顶点来源与外投影，见第4节|
|`MeshAsset.swift`|改写|`balloonmesh/2`（第6节），删`MeshInstantiation`|
|`GasEnvironment.swift`|改写|保留环境密度读法，删`SolverOptions`与`HalfPlaneWall`|
|`LatexLaw.swift`|改写|与`GasMediumMath.swift`的`P3LatexLaw`合成一份律（两者标定相同）；`SoftnessMapping`只留摩擦映射与柔软度映射（F节）|
|`PhysicsSettings.swift`|改写|删2.x无作用字段，加Q62两项，见第5节|
|`WorldCommand.swift`|保留|命令集不变|
|`WorldSnapshot.swift`|扩展|加`interiorVertices`与失败计数，删`frameDisplacementClampCount`|
|`Transition.swift`|删除|环境与柔软度过渡改走InputSchedule目标通道；`LinearTransition`与`EnvironmentTransition`在BalloonSpace、balloonc、BalloonMeshKit中没有引用（本次grep核对）|
|`PhysicsWorld.swift`|重写|见1.2|
|`SoftBalloon.swift`、`Region.swift`、`ContactSolver.swift`、`GasNetwork.swift`、`UnifiedRows.swift`、`Attachments.swift`（除珠链）、`RetreatStateMachine.swift`、`LegacyPhysicsWorld.swift`、`ShapeBuilders.swift`、`ReferenceExperiments.swift`|移出编译|按开发指引2.1移到`__deprecated/legacy-1x-core/`并写README（原路径、停用原因、替代口径、最后一个1.x提交）；`LegacyPhysicsWorld`在App中已无引用，只有Obstacles中的注释；`ReferenceExperiments`的A到E按决策235改写成2.x的物理含义测试（8.3）|
|`BalloonMeshKit`：`Partitioner`、`Resampler`、`Triangulator`、`NozzleSynthesis`|保留|气室划分、颈与结口合成、三角化仍需要|
|`BalloonMeshKit`：`KeyframeGenerator`、`MeshPipeline`中调用它的部分|删除|它依赖`SoftBalloon`与`GasNetwork`做极限态准静态生成与65点面积表，2.x改由SSF生成三态（第6节，待裁决）|
|`balloonc`：`main.swift`|改写|调SSF生成器与认证器，写`balloonmesh/2`|
|`balloonc`：`RuntimePreview.swift`、`KnotReport.swift`|改写|经`PhysicsWorld`门面与快照出图，不再读`debugBody`|
|`balloonbench`|重写|场景取`perf-opt-2026-09-24/ProfileMain.swift`，加产品规模密排（第7节）|
|`BalloonSpace`|小改|`AppDelegate`删`PhysicsWorld.membraneIterations`调参，物理线程循环不变；设置三件套（第5节）；`BalloonRenderer`（第4节）；`MenuStructure`、`DisplayDiagnostics`改引`RetreatController`；`RenderPreview`去掉`debugBody`；`PowerGovernor`的bench段去掉1.x调参|

### 1.4 过渡期是否双内核

|方案|做法|好处|代价|结论|
|---|---|---|---|---|
|A运行时设置切换|两个内核编进同一App，设置里选|同一个包里A/B|两套快照语义与测试、App各处分支、1.x补丁与调参量继续编译维护；违背开发指引2.4「不为不发生的情况加兼容层」|否|
|B编译开关|`#if`二选一|包内只含一个内核|源码分叉，测试要跑两遍，门面两套|否|
|C整合分支原地替换|main保持1.x；在长期分支`claude/v2-product-<日期>`上原地替换PhysicsWorld并删legacy；开发包出自该分支；main定期合进整合分支|零兼容层；1.x随时可在main修正并发布；对比用保留的旧版本包|整合分支要跟进main；第三阶段期间main只改data与`Sources/BalloonKernel/`，与App冲突少|推荐|
|D直接在main切换|切换提交落main|分支最少|从切换到2.0验收之间main不能发1.x，1.x修正要另开release分支|备选|

最小方案即C加「内核源码先移交」：`BalloonKernel`在main上是一个不被任何产品target依赖的库（1.x包的二进制不含它），整合分支上`BalloonCore`才依赖它。这样没有任何「两个内核可选」的代码路径，1.x与2.x的差别完全落在分支上。

### 1.5 内核源码移交步骤（I0b）

1. 前提：P3-A、P3-C1、P3-D1、BFD实施四条轨合入main，且没有打开的分支再改data的`Kernel.swift`与`World.swift`；SSF Swift与性能结构两轨若也改这两个文件，先合入或在移交后改基点重放。由编排者确认。
2. 一次提交：`git mv`到`Sources/BalloonKernel/`，`Package.swift`加库target与测试target，按1.2去掉Accelerate、Darwin与后端选择，`internal`按需改`package`。不改任何数值代码。
3. 门：data现行数学门脚本（各轨`run-math.sh`）改为编译Sources路径，KernelTests、WorldTests、PortableCholeskyTests与P3两组门在portable后端下与移交前同一提交的portable运行日志逐行相同；红控diff改指新路径，全量重跑一次（约30分钟，交编排者跑）。此后data所有新运行都是portable后端；决策276已证明两后端解的相对差不超过2.2e-14，历史Accelerate证据只作归档，不再重跑。
4. 对照开关（`inputHoldMode`、`newtonStart: .committedStart`、`patternCacheCapacity: 0`、`reuseAcceptedAssembly: false`）与Kernel中World路径到不了的XPBD `step`、`.localCells`等，暂不删，第三阶段逐位对照门还要用；到I8移植测试时连同只测它们的门一起删，剩余门逐行不变。

## 2 命令与快照逐项映射

状态一列以main `32e8405`为准；「批次」指第三阶段设计J节的批号或本文第10节的I批。

### 2.1 命令

|契约项|2.x内部对应|现状|批次|
|---|---|---|---|
|`init(settings:rng:)`|门面持有空`World`（零个body）、资产参考库与`RandomSource`；设置经`applySettings`同一路径生效|data `World.init`要求构造时给全部Kernel，没有空世界|N1，I2a|
|`step`的`realElapsed`、`timeScale`、`maxSubsteps`|帧长Δ=min(realElapsed,帧长上限)×effectiveTimeScale，n=ceil(Δ/(1/240))，上限取`maxSubsteps`或32；调`World.step(dt:Δ,substeps:n,gravity:)`|`World.step`已有；帧长上限见7.3|I1|
|`pause`、`resume`|暂停时不调`World.step`；恢复后首帧截成一个子步（架构4.2）|门面外层状态|I1|
|`ObstacleSnapshot.windows`移动与resize|每帧把「World已提交的矩形→本帧插值后的矩形」作为该窗口的两个关键帧追加，裁掉已提交时间之前的关键帧并重定区间号；resize按边独立分段线性（决策275）|第二阶段只支持构造时给定的全程关键帧|N2，I2a|
|新窗口、`previousFrame==nil`、不连续跳变|`insertWindow`延迟加入（决策275）；App在Space切换或显示器重排（`pendingObstacleDiscontinuity`）时把该帧窗口的`previousFrame`置nil，门面按「移除再加入」处理，不把整段跳变当成扫掠|`insertWindow`已合入；「不连续即重新加入」的约定未做|N2，I2a|
|窗口消失|移除窗口几何与该窗口的全部对；拴在它上面的橡皮筋`isActive=false`（第三阶段I节）|缺`removeWindow`|N2，I2a|
|`cornerRadius`|`KinematicWindow.radius`，外切折线段数按决策275；半径变化按移除再加入|已合入（固定半径）|I2a|
|`WindowObstacle.layer`|C节层级过滤|在飞|P3-C1|
|`displays`与`boundaryMode`|每块显示器四条半平面（地面、天花板、左右墙），每球按最近显示器选取（1.x `wallsFor`口径），换显示器时新墙对走延迟加入；`connected`与`wideArea`按1.x开边；`soft`下被拖的球排除墙；`isRemoving`排除墙|data只有单一`Ground(y)`，没有侧墙、天花板与多显示器|N3，I2b|
|`addBalloon`|出生位置沿用1.x语义（随机、避开被追踪窗口、找不到时退回最少重叠，Q22），按资产参考几何与标准气量构造Kernel并插入World；初态若与已有物体交叠，交叠对延迟加入|缺运行期`insertBody`|N1，I2a；出生规则I1|
|`restoreBalloon`|同上；`fill`按D节换成摩尔数，`tied`、`autoInflating`、`layer`、`layerIsExplicit`、`retreatDisabled`直接成为已提交状态|依赖D1与C1|I6|
|`removeBalloon`|`isRemoving`：排除边界墙与球球对，窗口照常作用，出界后`removeBody`，同时移除连接|缺`removeBody`|N1，I2a；P3-C1|
|`inflate`、`inflateHoldBegin/Set/End`、`autoInflate`|D节速率通道；刚体模式与禁止过充规则保持|单气室在飞；多气室未开工|P3-D1、P3-D2|
|`openNozzle`、`tieNozzle`，流出、推力与喷流|D节状态事件与段起点冻结的流出|未开工|P3-D3|
|`setGas`、`setNextGas`|D、E节物种与摩尔质量|D1在飞，E1未开工|P3-D1、P3-E1|
|`applySettings`中的气压、介质、重力|InputSchedule目标通道，按过渡时长斜坡|通道类型已有，未接入|P3-E1|
|`applySettings`中的柔软度|F节三条映射加快照混合|未开工|P3-F|
|`applySettings`中的两个摩擦滑块|A节光滑库仑耗散势|在飞|P3-A|
|`grabBegin/Move/End`|B节抓取锚点（边界弧长高斯权重，Huber弹簧加相对手速度Huber阻尼），光标铺成帧内斜坡|已合入（决策279）|门面接线I1|
|`dragBegin/Move/End`|B节质心锚点|已合入|门面接线I1|
|Q62「拖移过程中允许气球旋转」「抓取时允许气球自转」|抓取与移动输入上可选的朝向保持势；边界阻力中与设置无关的低速粘性阻尼|在飞（BFD轨增补A）|BFD轨，I5|
|`surfaceForceBegin/Move/Set/End`|后置；2.0内暂映射为cursorPull风格的抓取，或关闭入口（10.4第7条）|后置|I5|
|`pin`、`unpin`|G节贴住锚点（B只留了接口）|未开工|P3-G|
|`connect`、`connectToWindow`、`bindForever`、`disconnect`|G节；共享气嘴排除属C2|未开工|P3-G、P3-C2|
|`setLayer`、`setRetreatDisabled`|C、H节层级转换|C1在飞，H未开工|P3-C1、P3-H|
|自动退避与返回|`RetreatController`（H节）|纯函数已合入，未接入|P3-H|
|`registerMesh`|`KernelAssetAdapter`把资产转成参考几何，按（形状，尺寸倍率）缓存；尺寸倍率只作用于之后出生的球（1.x口径）|data适配器只在probe里|I1、I7|
|`setColor`、`setDecor`、`selectionChanged`|门面外层状态，透传快照|与内核无关|I1|
|存档恢复后的连接|App的`WorldPersistence.connectionCommandsIfReady`不变|依赖G|P3-G后|

### 2.2 快照

|字段|2.x来源|批次|
|---|---|---|
|`vertices`、`loopSizes`|Kernel粒子的前`vertexCount`个即边界，按资产环序（外环逆时针在前，孔环顺时针在后），与`probe/AssetAdapter.swift`口径一致|I1|
|`interiorVertices`（新增）|其余粒子，与资产`interior.interiorPoints`同序（第4节）|I1、I4|
|`lambdaPerVertex`|边界边当前长度除以资产`unstretchedEdgeLength`，顶点取相邻两边平均，截到λ_max，喉道插值按Q25|I1|
|`regionShape`|s=(f-0.5)/0.5，按含喉道的`regions`顺序；D2之前全部区域取同一f，喉道取两侧气室插值|I1、P3-D2|
|`nozzle`|唇与结口粒子位置；轴向为结口中点指向唇中点；唇宽为两唇距离；是否打结来自D节状态|I1|
|`contactNormals`|已加入窗口对在x1的势垒梯度方向，带`windowID`；诊断全关时也要给（N5）|I1|
|`centroid`|质量加权质心|I1|
|`layer`、`layerIsExplicit`、`isGrabbed`、`isPinned`、`isAutoInflating`、`retreatDisabled`、`isSelected`|门面或World已提交状态|随批|
|`pressureDeltaPa`、`totalMoles`、`fillRatio`、`dominantSpecies`、`gasSpeciesInUse`|D节读数，`pressureDeltaPa`为气嘴所连气室的平衡压差（1.x口径）|P3-D1|
|`liquidSurfaces`|仅在Q58第7条保留静水势时给出|P3-E2|
|`connections`、`sharedNozzleNodes`|G节状态，珠链点沿用`RopeChain`|P3-G|
|`retreatDiagnostics`|H节原因与计时器，字段含义沿用1.x；`speedLimitRemaining`恒为0|P3-H|
|`frameDisplacementClampCount`|删除（2.x没有位移夹取）；App侧`DisplayDiagnostics`与测试的引用一并删去|I1|
|`stepDuration`|墙上时钟，确定性比较时忽略（不变）|I1|
|`heldSegmentCount`、`recoveryCount`（新增）|第3节失败策略的累计计数，诊断用|I2c|

### 2.3 第三阶段计划之外的内核缺口

- N1 运行期增删球与空世界：`World`增加`insertBody`与`removeBody`，body下标在删除后压紧并同步`pairAdmitted`、`inputs`、`hands`、`inputStartFills`等全部按body排列的数组；门面维护`BalloonID`到下标的映射。插入时初态若与其它物体交叠，交叠对延迟加入（与P3-C1的球球延迟同一机制）。
- N2 窗口流式关键帧、移除与不连续：`KinematicWindow`只保留[已提交时间, 本帧末]的关键帧；`windowIntervals`按裁剪重定；`removeWindow`删几何、对与积分节点；「不连续」按移除再加入。
- N3 显示器边界：把`Ground`推广为半平面列表（法向任意，地面、天花板、左右墙），每球按最近显示器取一组；五种边界模式的开边与排除按1.x；多显示器的L形允许区由各显示器的半平面组合出，不做一般折线房间。
- N4 分岛独立提交：data `advanceSegment`对全部body一起提交，任何一个island失败则整段失败；产品改为每个island各自seed、Newton、接受检查与提交，一个岛失败不影响其它岛。依据：island按Newton路径包围盒外扩h互不重叠，岛间在本段内不可能接触。这是第3节与第7节分岛并行的前提。
- N5 诊断关闭时的读数：产品用`WorldDiagnostics.none`（决策278），但快照要的接触法向、抓取状态、面积残差等不能随诊断消失，改由段提交时单独给出（不影响状态与接受）。
- N6 分岛并行：见7.2。

## 3 产品里整步失败的处理（Q58第12条）

### 3.1 失败的来源与data现状

`WorldStopReason`里的失败有：`stalled`、`factorizationFailed`、`nonFiniteState`、`invalidTopology`、`crossBodyIntersection`、`obstacleIntersection`、`groundPenetration`、`seedStartInContact`、`seedInfeasible`、`seedBudgetExhausted`、`seedTriangleInfeasible`、`seedSolverFailed`、`acceptPathContact`、`acceptTriangleInfeasible`。data World对失败段最多对半拆3层（局部h最小1/1920s），仍失败则该段起点状态逐位不变、返回冻结现场并停止该轨（决策273）；Newton用尽outer预算但通过全部接受检查的段照常提交。第二阶段后，接触距离上沿凸角切向滑移导致的拆分已由折线路径认证消除（决策275）。data门只覆盖策划夹具，产品场景（20只随机出生、窗口快速拖过密排、甩出撞墙、恢复存档）的失败频率未知，10.2第4项建议先普查。

### 3.2 原则

- 已提交状态永远合法：严格正间隙、材料三角全正、无交叉。任何兜底都不能提交未经接受检查的点。
- 兜底只能是可记账的离散事件，不能是连续起作用的补丁：不降刚度、不加速度帽或位移夹取、不加全局阻尼、不搬点（第三阶段0.2的禁止项）。
- 一只球的失败不能让整个世界停下；兜底的影响范围限于失败的island。
- 每次兜底都留下可重放的冻结现场（`WorldFrozenSegment`），产品内存里保留最近若干个，`balloonctl`可导出，data harness能按现场离线复现。

### 3.3 候选

|候选|做法|风险|
|---|---|---|
|F0 分岛独立提交（前提）|N4|无行为风险；实现要保证岛划分与提交顺序确定|
|F1 局部加深拆分|失败岛在3层之后继续对半拆到6层（局部h最小1/15360s），只对失败的那一段；每帧额外段数设上限（例如64），超出即转F2|失败段的成本最多放大2^6倍，罕见时可接受，连续发生会拖垮帧预算；更小h下势垒与分解的条件数变差，不保证能过|
|F2 冻结该岛一段|该岛x1=x0，按隐式Euler的v1=(x1-x0)/h得速度为0；输入与外部几何照常推进到t1，其开关能量按`admissionEnergy`口径入账，丢掉的动能记为`heldKineticLoss`；其它岛照常|该球在这一段（1/240s）停住，速度归零，连续发生时像被「冻住」；窗口仍在移动，下一段起点可能与该球交叠，需要F3|
|F3 失去合法性的对转入延迟加入|任何对在段起点不再严格合法时（窗口扫过被冻结的球、冻结后被别的球压入），该对转为deferred，合法后再加入（决策275窗口延迟与P3-C1球球延迟同一机制）；不再像data那样以`endStateViolation`停轨|延迟期间两物体可见交叠，靠P3-C1的`E_sep`或窗口离开恢复；Q58第10条「无解让位」即此路径的一例|
|F4 持续失败后重建|同一球连续冻结K段（建议K=24，即0.1s）后，把该球按当前气量从参考几何重建：以质心与主轴朝向做刚体对齐放回原处，速度为0，它的全部对延迟加入，事件写日志与`recoveryCount`|可见的形状跳变（从卡住的形变恢复到无应力形态）；等价于1.x的`recoverCollapsedBalloon`但不换层|
|F5 全局减小子步|失败后接下来若干帧对全部球减半h|所有岛成本翻倍，换来的只是失败岛的机会；不推荐|
|拒绝|降刚度或换材料模式、速度帽、位移夹取、全局阻尼、跳过接受检查、外推提交|违反3.2或第三阶段0.2|

### 3.4 推荐组合

F0为前提；段失败时按F1（在每帧上限内）→F2→（下一段起点）F3→连续K段后F4的顺序处理。`seedInfeasible`且NNLS给出不可行证书时直接走Q58第10条的「无解让位」（该球与该窗口的对延迟加入，不计为失败、不改层），不先走F1。`nonFiniteState`与`factorizationFailed`不做F1（更小h通常无助），直接F2。账本新增`heldKineticLoss`与`recoveryEnergy`两行，快照给出累计计数，`balloonctl metrics`报告最近的失败原因分布。data门的口径不变：data里仍以「失败即红」判门，兜底只存在于产品门面与N4，不能用来让data门变绿。

### 3.5 需求方裁决点

1. 冻结一段（速度清零）是否可接受：它会在极端情形下让某只球瞬间停住。
2. K与是否允许重建：重建会有可见跳变；不允许重建时该球可能一直停在失败状态（例如被窗口持续夹住），直到外界条件改变。
3. 加深拆分的层数与每帧额外段数上限：决定极端情形下的卡顿程度。
4. 是否向用户提示：建议只写日志与诊断计数，不弹提示。

## 4 渲染

### 4.1 顶点来源

2.x的Kernel粒子就是资产的边界顶点加内部点，材料三角就是资产`interior.triangles`（`probe/AssetAdapter.swift`已按此构造，并核对三角总面积等于normal净面积）。建议渲染直接用快照的`interiorVertices`作内部顶点，`BalloonMeshBuffers.build`不再用均值坐标重建内部位置；均值坐标权重仍留在资产里，只用于把边界λ插值到内部顶点（透明度t=t0/λ²与1.x同口径）。这样花纹随材料实际应变拉伸，而不是随边界的调和插值。三角索引、UV、到边界距离与面内法向（决策136）不变。

### 4.2 插值

- 默认不插值：产品`physicsHz`与`maxRenderFPS`默认都是60，渲染取最新快照（1.x现状）。
- 若渲染频率高于物理频率（120Hz显示或节能降低演算频率），可选在最近两份快照间按顶点直线插值，落后一个物理帧。直弦插值可能切进另一物体：决策275测得接触距离上沿凸角滑移时直弦切进角点1.0至3.8µm，而实际认证路径最小间隙2.7至8.5µm。按屏幕尺度1pt约0.1至0.2mm，这一重叠约为0.02像素，不可见，不做几何修正。
- 不跨离散事件插值：换层、出生、移除、F4重建、延迟加入开始或结束的那一帧直接取新快照；不外推。
- `idle`档物理5Hz时不插值（插值会带来200ms滞后）。
- 建议2.0先不实现插值，开发包目检若看出抖动再加；这不影响物理契约。

### 4.3 三态与放气态外观

外观全部来自快照，资产三态只决定物理参考。放气态平滑（`DeflatedRenderSmoothing`按`-regionShape`取强度）沿用，s改由fill换算（2.2）。需求(g)「放气态不能有锯齿」在2.x要重新验：2.x的放气态轮廓来自SSF放气参考与三角材料，锯齿来源与1.x不同；`DeflatedSilhouetteAliasingTests`的量具（与内核无关的部分）保留，离屏预览（`--render-preview`七形状×三态）改为从2.x世界静置帧出图，逐张目检。

### 4.4 孔与花纹

环序（外环逆时针在前、孔环顺时针在后）与`loopSizes`不变，donut孔内侧法向的处理（决策136）不变。花纹叠加位按标准态资产配置、UV来自资产，与内核无关；改用物理内部粒子后，`PatternUVStabilityTests`改为在2.x静置、拖拽与三态周期中检查渲染三角不翻转、UV雅可比有界。孔在max时适度缩小（Q55默认ρ_H=0.72，SSF动态孔比0.7115）只能在开发包中目检。

### 4.5 窗口外投影与λ截断

2.x的球不会进入窗口的外切折线，真实圆角矩形在折线之内，所以物理上不存在穿窗；1.x的外投影（开发指引3.2第12条）在2.x只剩掩盖「渲染时窗口位置比物理新约一帧」的作用：普通层表面浮在应用窗口之上，窗口快速压向球时，球边会画在窗口边上约「窗口速度×滞后」的宽度。外投影只移动接触边界点，配合物理内部粒子可能使贴边的细三角翻折，半透明下出现双重混合。建议2.0保留1.x外投影不变（现有契约、改动最小），同时在I4加一条离屏检查：窗口推球的动态里统计外投影后渲染三角的翻折数，为零才保留；若出现翻折，改为只做λ截断、不做外投影，并在开发包目检窗口压球时的重叠是否可见。λ截断保留。

### 4.6 换层契约

沿用1.x `LayerManager`的原子换层：任意一帧、任意一只球只画在一张表面上，这一帧新拿到球的表面先于交出球的表面提交（`ClickFlickerTests`、`SameFrameSkipTests`钉着）。2.x的层级变化只在World段提交时发生，快照的`layer`是帧末值；一帧内先换后换回，渲染看不到变化，这是正确的。若启用4.2的插值，层级取较新的快照。

## 5 设置界面

|设置|2.x含义|界面处理|
|---|---|---|
|气球间摩擦、窗口摩擦|Q13映射μ=0.25·(f/100)/(1-f/100)，滑块100取μ(99)=24.75（Q58第1条）；球地面与屏幕边界墙沿用窗口摩擦（1.x口径）|不变；FD2实测若默认80几乎不滑，报需求方选「改映射」或「改默认值」|
|全局气球柔软程度|F节：响应张力比、材料模量比与s<5的快照冻结；0时禁用完全充气，100为零张力但保留0.316倍材料刚度（Q58第8、9条）|不变|
|「拖移过程中允许气球旋转」「抓取时允许气球自转」（新增）|Q62：各为抓取或移动输入上可选的朝向保持势，关闭时不生成；默认都开|新增两个勾选框，`AppSettings`、`PhysicsSettings`、持久化键、`balloonctl settings`同时加（开发指引10.4）|
|边界迎风阻力|BFD的λ=1、κ_t=0.02与低速粘性阻尼是内核常量，不设用户项（Q59至Q61按建议默认）|无|
|充放气、漏气、自动充气、过充、气体类型、环境三项、时间速度、过渡时长、最大气球数、边界模式、退避各项、最大挤压量、尺寸倍率、球皮拉伸性质|按第三阶段I节各自进入模型|不变|
|「单帧位移上限」（`maxFrameDisplacementMM`）|2.x没有位移夹取|从界面、`AppSettings`与映射中删除（10.4第10条）；`AppSettings`按键容缺解码，旧配置文件里的键被忽略，不需要兼容层|
|按压与拉扯组（力度、加力倍率、受力面宽度、斜坡、最大内陷比例、手势风格）|`surfaceForce*`后置|10.4第7条裁决前隐藏该组；`surfaceForceHandMass`、`surfaceForceBodyDamping`、`surfaceForceDamping`、`surfaceForceMaxSpeed`、`retreatMaxSpeed`、`maxContactTransportPerFrame`从`PhysicsSettings`删除|
|诊断|产品构造World用`WorldDiagnostics.none`，账本、收敛后能量、线性残差与段状态全关（决策278证明关闭时状态逐位相同）|不设用户开关；`balloonctl`只报告失败计数、成本与冻结现场|
|内核调参量|`PhysicsWorld.membraneIterations`等1.x静态量随legacy删除|`AppDelegate`与`balloonbench`里的调参代码删除|

## 6 资产管线

- SSF三态生成器：现为Python（`candidate-tri-state-reference-ssf-2026-09-23/scripts/ssf_generator.py`与`ssf_certifier.py`，边界元孔流`hole_bem.py`）；Swift移植轨（`claude/v2-ssf-swift-2026-09-24`）并行进行。移植完成后放进`BalloonMeshKit`，`balloonc`默认调用它生成三态，认证器C1至C10在`BalloonKernel`的实际回放路径上检查（依赖1.1的依赖方向）。决策274的两项产品移植修正在此落地：多孔时ρ_tube的f取全部孔的总份额；κ按净面积修正后的s_m重算。
- 资产格式`balloonmesh/2`：保留环、边界与内部三角、UV、到边界距离、均值坐标权重（只作λ插值）、气室与喉道划分、气嘴与颈规格、未拉伸边长；三态关键帧改为同时给边界与内部点（SSF的流对材料内全部点积分，比按均值坐标重建更准）；删除65点`areaTables`（2.x用三态面积与Φ表，Φ表在注册时按P3-D1计算）。2.x运行时只读`balloonmesh/2`；1.x包自带旧格式资产，互不影响，不做双格式解码。
- 七个现有资产：两条路。其一，改用SSF默认三态重新生成（阶段A七资产C1至C10全过，有限阶段B generated动态孔比0.7115，孔形保持）；其二，保留legacy三态作为手动三态（阶段C七个legacy三态在手动模式全过，但treble与donut的legacy动态孔比约1.70，即max时孔变大，未满足「孔适度缩小」）。建议取其一并删除`KeyframeGenerator`，由需求方在开发包目检七形状三态（10.4第4条）。
- 用户导入SVG：需求原文把「用户导入标准态SVG、算法推出另两态」列为未来能力。2.0内的路径是`balloonc`命令行：SVG→SSF三态→`balloonmesh/2`→放进资源目录，App启动时加载；无结口装饰的SVG按Q56在最低点合成标准颈。App内导入需要把封闭枚举`BalloonShape`改为开放标识并加导入界面，属于新功能，是否进2.0范围待裁决（10.4第9条）。已知限制：两孔SVG（`syn-twohole`）在legacy关键帧路径报`areaTableNotMonotonic`，删除面积表后这一拒绝理由消失，但两孔的气室划分（Partitioner只用第一个孔驱动扇区划分）仍待验证。
- 程序化圆形回退：1.x未登记资产的形状退回程序化圆形；2.x需要三角材料与三态，建议删除回退，App总是随包带七个资产，测试从`Resources/meshes`读夹具。

## 7 性能与线程

### 7.1 线程模型（不变）

主线程（AppKit、菜单、设置、`CADisplayLink`驱动的渲染提交）、窗口追踪线程（`ObstacleSnapshot`）、物理线程（唯一写世界的线程，`AppDelegate.startPhysicsThread`的循环：取命令与障碍物、窗口帧插值、`world.step`、在锁内交出快照、按档位等待）、IPC线程。2.x只替换`world.step`内部；快照多了内部顶点，拷贝量约为1.x的两倍，仍是值类型。`World`是值类型，`WorldPatternCache`是World持有的非线程安全缓存，只在物理线程用。

### 7.2 成本、预算与接口

- 现状（决策278，portable、与其它轨并发，每1/120s即2个子步的帧中位）：1只round 4.2ms，2只10.9ms，两球相撞11.2ms，5只48.1ms（p99 141ms）。产品60Hz下每帧4个子步，单球约8.4ms/16.7ms，约半个核；架构文档第9节的旧预算（20只≤3%单核）对2.x不再成立，需要新预算（10.4第2条）。
- 核内确定性：同一命令、障碍物与`realElapsed`序列产生逐位相同的快照（10.1不变量）。因此任何按墙钟做的负载决策只能在App侧，通过改变喂给`step`的`realElapsed`实现，核内不读墙钟做决定。
- 分岛并行（N6）：N4之后各岛独立，可用`DispatchQueue.concurrentPerform`按岛并行求解，每个worker一份pattern缓存，结果按岛下标顺序提交；门：1个与N个worker逐位相同。worker数经`PhysicsWorld.init`的可选参数给出（缺省1），不进设置界面。不改变行为，不需要合同。
- 负载调速（App侧）：物理线程按`stepDuration`的滑动均值估计负载，超预算时把`realElapsed`乘以r（r有下限，例如0.25），世界以慢动作运行，并交`PerformanceMonitor`的既有警报；这改变的是「世界时间与墙钟的比例」，不改变核内规则。代价是多球时整体变慢、抓取跟手变差。
- 岛休眠：对无输入、无外部几何变化、速度与残差低于阈值持续一段时间的岛跳过求解，有任何输入、接近或接触变化即唤醒。它会让极小的运动停下，属于行为改变，按编排者裁决10须先定合同。
- 结构性优化（扁平行存储、减少outer迭代等）由性能结构轨负责；其中减少outer迭代会改变数值，同样要合同。
- 本文定的接口只有：`init`的worker数参数、快照已有的`stepDuration`、App侧负载调速的位置，以及成本上限合同确定后`PhysicsSettings`里对应的字段。

### 7.3 卡顿后的帧长上限

1.x把`realElapsed`截在0.1s（最多24个子步）。2.x下一次卡顿后的下一帧会付出6倍成本，容易形成恶性循环。建议2.x把每次`step`的模拟时长上限降到1/30s（最多8个子步），多出的时间丢弃，即卡顿后世界短暂慢动作而不追赶（10.4第3条）。节能档`idle`喂固定1/60s、`reduced`封顶4个子步的既有做法不变。

## 8 测试与回归计划

### 8.1 data门移植为XCTest

新测试target `BalloonKernelTests`（`@testable import BalloonKernel`）：

|data门|移植|
|---|---|
|PortableCholeskyTests P1至P12|全部移植，另加两进程逐位相同（测试内起两次独立求解比哈希，跨进程由脚本跑）|
|KernelTests 59项|只移植World路径用到的部分（材料、阻力、材料耗散、自接触势垒、CCD、有限差分导数门等）；只测XPBD `step`与`.localCells`的项随I8删除，数目以移交时核对为准|
|WorldTests（W1至W51、G1至G9及后续各批新增）|全部移植，除W2（与旧实现对照）与依赖对照开关的逐位对照门，后者在删开关时一并删除|
|P3ContactMathTests 12项、P3GasMediumTests 37项|全部移植|
|动态短门|选一组产品冒烟门：两球相撞分离、直墙推球、窗口角点压球、三态周期、抓取跟随与甩出、贴墙保持；判据取各证据README（0交叉0反向、分离、跟随误差上界），放在`BALLOON_SLOW_TESTS`慢门里|

数值门在debug（-Onone）下很慢，I8要实测`swift test -c release`能否配合`@testable import`，不行则把重数值门归入慢门，由`scripts/dev/test_fast.sh --slow`在出包前跑（10.4另列测试时长预算）。

### 8.2 红控

红控保留在data，形式仍是对源码的补丁（`red-R*.diff`）；I0b移交时改指Sources路径。I8移植完成后做一次「补丁回放」：逐个把红控补丁打到Sources副本上跑对应的XCTest，要求全部变红，结果记入移植README。此后按开发指引2.4不在每次提交重跑，只在某个门本身改动时重跑其红控。

### 8.3 1.x测试的处置

现有测试数（按`func test`计）：BalloonCoreTests 237项、BalloonMeshKitTests 12项、BalloonSpaceTests 514项。

|类别|文件|处置|
|---|---|---|
|与内核无关，保留|`GasRegistryTests`、`HitTestTests`、`LatexPropertiesTests`、`OverlayPlacementTests`、`RenderMeshTests`、`WindowFrameInterpolationTests`、`DeflatedSilhouetteAliasingTests`（量具部分）、`MeshKitTests`|随出生路径改动小修，判据不变|
|行为语义保留，经门面改写|`WorldTests`（确定性与命令语义）、`GrabAnchorTests`（B）、`AttachmentTests`（G）、`GasNetworkTests`（D）、`ContactTests`（不穿透、层级不互碰）、`SubstepCapTests`（子步切分与`maxSubsteps`）、`RetreatTests`、`RetreatRestoreTests`、`RetreatFlickerHysteresisTests`、`CoveredScreenTests`、`WindowCrowdingUnionTests`、`SpawnFitTests`（H、C与出生）、`LiquidCommandTests`、`HydrostaticsTests`、`WaterGrabTests`（按Q58第7条的保留范围）、`AssetRuntimeTests`、`WorldMeshTests`、`PatternUVStabilityTests`|按2.x语义重写判据；依据开发指引2.4的持续授权，区分未撤销的产品正向需求与旧实现数字，每条写明依据|
|按决策235改写|`ReferenceExperimentTests`（A到E）|按各试验的物理含义与适当容差用2.x重做：A压力曲线对P3-D1的Φ映射，B两腔先后对P3-D2，C挤压面积比与不穿透，D低气压过渡不发散，E过渡后的顶点速度|
|1.x机制专属，删除|`CollapseResistanceTests`、`DeflatedGrabTests`、`DeflatedIdleStabilityTests`、`DragBrakeOrientationTests`、`RotationInvariantWidthReportTests`、`EarCaptureTests`、`FoldThroughTests`、`FrameDisplacementCapTests`、`ImplicitSolverTests`、`NeckRootStretchTests`、`NozzleSqueezeTests`、`SqueezeReleaseThresholdTests`、`SurfaceForceTests`、`LiquidOutflowTests`（E2定后重写）、`LegacyPhysicsWorldTests`、`ShapeBuilderTests`|所测机制（刹车、位移夹取、深重叠分离、耳朵捕获修正等）在2.x不移植；其中仍然有效的正向要求（放气态可拖、静置衰减、耳朵不吸住）由8.1动态门与8.5目检承担；删除的测试移到`__deprecated/legacy-1x-core/Tests/`|
|App测试，照常跑|其余BalloonSpaceTests（约500项），含直接构造`PhysicsWorld`的`PersistenceAndIPCTests`、`CustomGasTests`、`ConnectionRestorationTests`、`MultiDisplayTests`、`StartupDisplayScaleTests`、`OverlayEditorTests`、`EDRHighlightTests`、`OutlineAndSilhouetteAliasingInvestigationTests`、`WindowLightSamplerTests`|作为回归网；编码了1.x轨迹数字的断言按2.4授权改判据并留记录|

### 8.4 受影响产品路径的回归清单

1. 启动与资产加载：`registerMesh`、七形状出生、尺寸倍率、启动随机类型与颜色。
2. 物理线程与节能：`full`、`reduced`、`idle`、`frozen`四档，`maxSubsteps`，静止判据读快照（`PowerGovernorTests`、`PowerRuntimeControllerTests`、`QuietMotionDetectorTests`、`QuietWakeLatchTests`）。
3. 命中测试、右键菜单启用状态、框选（`InputRouterTests`、`ContextMenuTests`、`HitTestTests`）。
4. 抓取、拖动、右键抓取在菜单关闭时释放、Q62两项开关。
5. 充放气（单次、按住、自动）、换气体、自定义气体（`CustomGasTests`）。
6. 窗口追踪到障碍物、窗口帧插值、不连续（`WindowTrackerLayoutTests`、`WindowFrameInterpolationTests`）。
7. 多显示器五模式与重排（`MultiDisplayTests`、`VerticalDualDisplayTests`、`MainDisplayOnlyBoundaryTests`、`DisplayReconfigurationTests`、`DisplayRebuildTests`、`StartupDisplayScaleTests`）。
8. 层级与换层（`ClickFlickerTests`、`ClickThroughLayerTests`、`SameFrameSkipTests`）。
9. 退避与返回（第8.3改写的一组）。
10. 连接与珠链（`ConnectionBandTests`、`ConnectionRestorationTests`）。
11. 存档与IPC、`balloonctl`全部命令与查询（`PersistenceAndIPCTests`）。
12. 渲染：轮廓、选中辉光、放气态平滑、EDR、光照、窗口采光、液面（`OutlineCornerJoinTests`、`SelectionOutlineTests`、`DeflatedRenderSmoothingTests`、`EDRHighlightTests`、`EDRMSAACoverageTests`、`LightingTests`、`WindowLightSamplerTests`、`LiquidSurface*`）。
13. 设置（`SettingsTests`）与性能监视（`PerformanceMonitorTests`、`B17FrameCostBreakdownTests`）。
14. 离屏出图`--render-preview`、`--render-bench`与`balloonbench`。

### 8.5 开发包目检清单

|对应|动作|看什么|
|---|---|---|
|BEHAVIOR第1行，需求4.2.2.2、4.2.2.3，Q44|按压、拉扯|2.0内按压后置；若入口保留为cursorPull抓取，看局部内陷与回弹，不能整只刚性搬动（10.4第7条）|
|BEHAVIOR第2行，Q44|把一只球挤住另一只后松手|由储能自然分离、逐渐收敛；恢复系数h→0约0.19（决策275），看是否偏闷|
|BEHAVIOR第3行，需求4.1.1、4.2.2.9，Q59、Q62|抓住普通、放气态、贴墙、贴球的球拖动与甩出；两项旋转设置分别开关|跟手、不抽动；3m/s以上甩出时迎风面有毫米级凹陷；开旋转时转到颈与结口拖尾，关时不转；停手后不持续自转|
|BEHAVIOR第4行|贴住、连接到窗口或另一球、解除|贴住稳定、连接在气嘴、解除后不瞬移|
|BEHAVIOR第5行，Q58第4、5条|notes一侧气嘴从未充气充到极限，再放气|先填阻力小的局部（单室前提下看整体）；喷流沿气嘴方向，来源球有反向推力，被喷球受力有界|
|BEHAVIOR第6行|挤压颈与结口，看标准到极限|颈同时伸长变宽，结口三角不鼓起，交界无硬折|
|BEHAVIOR第7行，Q57|放气态bunny耳朵拖进主腔、放气态球互碰与贴墙，松手静置|小、软、可折叠，不吸住，静置衰减；放气态颈长比例|
|BEHAVIOR第8行|notes一侧拖向另一侧或窗口边后松手|折叠与展开，轮廓可辨，无交错|
|BEHAVIOR第9行，Q55、Q56|七形状三态与材质|放气小软透明低，充气后轮廓可辨，孔在max时适度缩小（第6节七资产取舍）；导入无装饰SVG时颈的观感|
|BEHAVIOR第10行，Q3、Q4，Q58第8、9条|柔软度拖到0、100与中间值|连续弹性差异；0冻结当时形态且禁用完全充气；100零张力但轮廓可辨；过渡无跳变|
|BEHAVIOR第11行，Q58第7条，定案(a)(b)(d)|换水、拖动、打开气嘴|重量感、下坠扁化、简化出水；删减项（晃荡、腔间转移、精确排水时长）按Q58第7条|
|BEHAVIOR第12行，Q58第10、11、18、19条|窗口移到球上再移开，分别用允许变形与退避设置|先连续压扁或滑移，达到设置后退层；移开后有迟滞地返回，无同帧双画、闪动、瞬间巨大变形或钻窄缝；释放速度峰值|
|BEHAVIOR重量与介质补充，Q58第13、20条|空气、氦、水内容物与水环境，轻推与投掷|氦浮升且结口朝下回正；空气球明显减速；水环境强浮力强阻力；切到水时不凭空注入动量|
|BEHAVIOR接触补充，Q58第1、21条|两只软球相遇、斜靠|接触处压扁、能抵住并相互滑移再分离；默认摩擦80是否过粘；斜靠是否可见蠕变|
|定案(c)(e)(f)(g)|结口统一、notes柔软、温度迟滞、放气态锯齿|与内核无关的(f)照旧；(g)在2.x放气轮廓上重看|
|Q60、Q61|放气态下落与甩出；donut孔内对喷|放气态比标准态下落更快是否可接受；孔边不凹陷|
|第3节|密排、窗口快速扫过密排、甩向屏幕角|有没有看得见的「冻住」或重建跳变|
|第7节|逐步加到默认最大20只|成本上限合同下的观感（慢动作、跟手）|

## 9 Windows移植边界

- 已满足：`BalloonKernel`与`BalloonCore`只import Foundation；稀疏分解已由可移植Cholesky替代（决策276），不用Dictionary或Set遍历、线程与fma；随机数全部来自注入的`RandomSource`。
- 移交时去除：data `Kernel.swift`与`World.swift`的`import Accelerate`、`import Darwin`（`clock()`与`clock_t`只用于CPU计时诊断）、`ProcessInfo`环境变量选后端。
- 仍依赖平台的部分：`PhysicsWorld.step`的`DispatchTime`（Windows上由swift-corelibs-libdispatch提供）；超越函数（`sin`、`cos`、`acos`、`exp`、`log`、`pow`）来自各平台libm，结果可能差1ulp，所以逐位确定只在同一平台同一二进制上成立，跨平台只能要求统计等价（决策276已注明跨CPU架构与Windows的逐位一致未测）。若将来要求跨平台逐位，需要自带确定性数学函数，这是另一项工作。
- Swift的`Dictionary`与`Set`按进程随机种子哈希，遍历顺序每次启动不同：I0b移交时逐处核对热路径没有「按字典遍历顺序累加浮点」的写法（决策278已从pattern构建中去掉，World里剩下的按DOF键累加每个键只加一次，顺序无关），并以两进程逐位相同门钉住。
- `BalloonMeshKit`只import Foundation；`balloonc`的预览PNG用CoreGraphics、ImageIO与CoreText，工具只在macOS上跑，移植时换成纯Swift的PNG写出或跳过预览；SSF生成器的Swift移植应保持只依赖Foundation。
- `balloonctl`的Unix域套接字在Windows 10 1803以后可用，但默认路径`~/Library/Application Support`要换；BalloonSpace全部（AppKit、Metal、CoreGraphics窗口列表、辅助功能事件、ScreenCaptureKit、ServiceManagement、Carbon快捷键、IOKit电源、UserNotifications）按架构文档第11节重写，不在本文范围。

## 10 分批实施、估计、风险与待登记需求空白

### 10.1 批次

|批|内容|依赖|估计|
|---|---|---|---|
|I0a|建`BalloonKernel`库target与`BalloonKernelTests`骨架，先移交`PortableSparseCholesky.swift`（已稳定），移植P1至P12与两进程确定性门|确认性能结构轨与SSF Swift轨不改该文件|2至3小时|
|I0b|内核源码移交（1.5），data脚本改路径，portable逐行对照，全量红控一次|在飞四轨合入|4至6小时（全量约30分钟交编排者）|
|I1|`PhysicsWorld`门面核心：`registerMesh`与适配器、`addBalloon`与出生规则、`removeBalloon`、`step`翻译、快照构建（2.2中I1各项）、抓取与移动接线、设置映射骨架|I0b、I2a|8至10小时|
|I2a|N1运行期增删球与空世界、N2窗口流式关键帧、移除与不连续，各带数学门与红控|I0b|6至8小时|
|I2b|N3显示器半平面墙与五种边界模式|I2a|5至7小时|
|I2c|N4分岛独立提交与第3节失败策略（F1至F4、冻结现场环形缓冲、`balloonctl`导出）|I2a，第3.5节裁决|6至8小时|
|I3|第三阶段各批合入后的门面接线（A、C1、C2、D1、D2、D3、E1、E2、F、G、H）|各批合入|每批1至2小时|
|I4|渲染：内部顶点、放气态平滑、外投影翻折检查、离屏预览改从2.x出图|I1|5至7小时|
|I5|设置：删无效项、加Q62两项、按压组处置、诊断关闭|I1，10.4第7、10条|3至4小时|
|I6|存档恢复与IPC：`restoreBalloon`、连接恢复、`metrics`与失败现场导出|I1、P3-D1、P3-C1|3至4小时|
|I7|资产：SSF Swift生成器与认证器进`BalloonMeshKit`与`balloonc`，`balloonmesh/2`，七资产重新生成，删`KeyframeGenerator`|SSF Swift轨，10.4第4条|5至8小时|
|I8|测试：8.1移植、8.2补丁回放、8.3处置、删对照开关|I1至I7|10至14小时|
|I9|性能：分岛并行、App侧负载调速、`balloonbench`重写、产品规模基准|性能结构轨，10.4第2条|6至10小时|
|I10|整合分支出开发包，8.4回归全量，8.5目检清单交需求方|全部|2至3小时加需求方目检|

合计约70至100小时，不含第三阶段剩余批次（C2、D2、D3、E1、E2、F、G、H、I，按其J节约55至65小时，且该估计已被证明偏乐观）。I1与I2a互相依赖，建议同一轨先做I2a再做I1。

### 10.2 现在就能并行或提早开始的步骤

以下各项都不改data的`Kernel.swift`与`World.swift`，可与在飞四轨同时进行：

1. I0a：可移植Cholesky先行移交与XCTest化。前提是编排者确认性能结构轨与SSF Swift轨不改`PortableSparseCholesky.swift`；若性能结构轨要改它，则推迟到该轨合入后。
2. 产品版资产适配器：在data目录以新文件写`KernelAssetAdapter`的原型（读`balloonmesh/1.1`与SSF生成副本，给出`ReferenceShape`、初态、质量、阻力系数与`weightRatio`），门：七资产三态下与`probe/AssetAdapter.swift`及第二阶段质量表逐位相同；I0b时一起进`Sources/BalloonCore/`。约2至3小时。
3. 产品规模成本基线：用`perf-opt-2026-09-24/ProfileMain.swift`的场景写法加「20只在13.6英寸等效区域密排」与「5只加一个快速移动窗口」两个场景，只读World，每个场景数秒模拟时长，先估算再跑（按每帧约0.2s估，3s模拟约72s）；结果交性能结构轨作目标。约1小时。
4. 产品场景失败频率普查：同样只读World，跑随机出生、窗口快速扫过、甩向角落、存档式交叠初态（初态交叠在N1之前只能构造为合法初态）各若干秒，统计拆分深度与失败原因分布，为第3节的K、加深层数与每帧上限提供依据。单场景预计不超过20分钟，超过则交编排者。约2小时。
5. 整合分支准备：建`claude/v2-product-<日期>`（基点为I0b之后的main），先落本文8.3的处置清单与`__deprecated/legacy-1x-core/`的README草稿，不删代码（删除与I1同批，否则分支不可编译）。约1小时。
6. SSF Swift轨与本文第6节对齐`balloonmesh/2`字段（尤其三态内部点与去掉面积表），避免移植完成后再改格式。只需在该轨派工提示中补一句。

I2a、I2b、I2c都改`World.swift`，是在飞四轨的热点文件，建议等I0b后在Sources上做，不提前在data上并行。

### 10.3 风险

- 多球成本（阻塞级）：单球已占半个核，默认上限20只时差距约一个数量级以上；若性能结构轨与分岛并行达不到，只能靠成本上限合同改变产品行为。
- 失败频率未知：data门只覆盖策划夹具；产品场景下若失败频繁，第3节的冻结与重建会变成可见问题。10.2第4项先量。
- 移交时机：在飞轨一旦拖延，I0b与其后全部I批顺延；若强行在在飞期间移交，各轨要改基点重放。
- 1.x补丁不移植带来的新现象：速度帽、位移夹取、深重叠整体分离、出窗漂移、抓力分摊等在2.x都不存在（第三阶段0.2），它们当年掩盖的情形会以新的形式出现，只能在8.4与8.5里发现。
- 资产切换：七形状改用SSF三态后外观整体变化，需求方目检可能要求回到部分legacy三态。
- 渲染：物理内部粒子加外投影可能翻折细三角（4.5）。
- 测试时长：数值门在debug下可能使`test_fast.sh`明显变慢。
- 跨平台逐位确定不可得（第9节），任何以逐位哈希判的门只能在同平台成立。

### 10.4 待登记需求空白

以下建议由编排者按开发指引2.1登记为新的Q条目（编号续Q63起），按建议默认继续。

1. 产品整步失败的处理（细化Q58第12条）。问题：data失败即停，产品不能停。影响：极端情形下某只球是否会瞬间停住或形状跳变。建议默认：第3.4节组合，K=24（0.1s），加深到6层、每帧额外段数上限64，只记日志与诊断计数、不提示用户。
2. 多球成本上限与实时预算。问题：2.x单球约半个核，架构文档旧预算（20只≤3%单核）不可达，成本上限会改变行为（编排者裁决10）。影响：多球时是慢动作、休眠还是限制数量。建议默认：分岛并行与结构优化先做；仍超预算时App侧负载调速（下限0.25倍速）并交性能警报；不做岛休眠，最大气球数默认值暂不改，等性能结构轨结果再报需求方。
3. 卡顿后的帧长上限。问题：1.x每步最多追赶0.1s，2.x下会放大卡顿。影响：卡顿后世界是追赶还是短暂慢动作。建议默认：每步模拟时长上限1/30s，多余时间丢弃。
4. 七个现有资产的三态来源。问题：legacy三态在treble、donut上max时孔变大（动态孔比约1.70），SSF默认三态孔适度缩小但整体外观会变。影响：七形状三态观感。建议默认：全部改用SSF默认三态并删除legacy关键帧生成器，需求方目检后可对个别形状改用手动三态。
5. 渲染内部顶点与窗口外投影。问题：2.x有物理内部粒子，1.x用均值坐标重建；外投影在2.x只剩掩盖一帧滞后的作用。影响：花纹拉伸方式、窗口压球时边缘的观感。建议默认：用物理内部粒子；保留外投影，若离屏检查出现渲染三角翻折则改为不投影。
6. 2.x开发包的命名。问题：开发指引2.6规定合入产品前不改`packaging/Info.plist`，2.5规定dev变体是不带版本号的一次性包，而需求方可能要保留多个2.x开发包对比。影响：开发包是否被覆盖。建议默认：整合分支上`Info.plist`改为2.0与递增build号，出`build/BalloonSpace-2.0.app`系列；若需求方要求合入前不占2.0，则改用`build/BalloonSpace-2.0-devN.app`手工命名。
7. 按压与拉扯在2.0中的去留。问题：`surfaceForce*`在2.x后置，第三阶段设计建议暂映射为cursorPull风格抓取。影响：Command加左键与Shift加Command的手势在2.0里做什么。建议默认：映射为抓取（与左键抓取相同的锚点），隐藏按压组设置，2.0之后重做按压。
8. 存档是否保存朝向。问题：2.x的球会旋转（Q62），1.x存档只存质心，恢复后一律竖直。影响：重启后球的朝向。建议默认：存档增加可选的朝向角字段（缺省0，旧存档照旧），恢复时按它旋转参考几何。
9. 用户导入SVG的2.0范围。问题：需求把导入列为未来能力；App内导入要求`BalloonShape`改为开放标识并新增界面。影响：2.0是否能在App里导入。建议默认：2.0只支持`balloonc`命令行导入与资源目录加载，App内导入另行立项。
10. 2.x无作用的设置项。问题：「单帧位移上限」与按压手势的阻尼、手质量、速度上限等在2.x没有对应。影响：设置界面项目减少。建议默认：从界面、`AppSettings`、`PhysicsSettings`与映射中删除；`AppSettings`按键容缺解码，旧配置里的键被忽略。

另有三项只需编排者裁决、不涉及产品行为：产品测试的时长预算（重数值门放release配置还是慢门）；删除程序化圆形回退（未登记资产的形状不能出生）；删除`frameDisplacementClampCount`及其App侧引用。

## L 读取来源

`CLAUDE.md`；`PROJECT_STATUS.md`顶部；`docs/handoff/claude-v2-progress-2026-09-23.md`；`docs/handoff/claude-v2-next-stage-2026-09-23.md`；`docs/development-guide.md`§2、§3、§4.1决策270至279、§5至§11（含10.1至10.6）；`docs/technical-architecture.md`；`docs/handoff/v2-world-phase3-design-2026-09-23.md`0节、A.1至A.3、F.1至F.3、I至K节；`docs/handoff/v2-boundary-drag-design-2026-09-24.md`标题结构；`docs/requirements-open-questions.md`Q55至Q62；`data/investigations/rehaul-2026-09/BEHAVIOR-ACCEPTANCE.md`；`Sources/BalloonCore/`的`PhysicsWorld.swift`（实例、`step`与函数目录）、`WorldCommand.swift`、`WorldSnapshot.swift`、`PhysicsSettings.swift`、`Transition.swift`、`Obstacles.swift`、`BalloonMeshBuffers.swift`、`BalloonRenderMesh.swift`、`MeshAsset.swift`、`WindowFrameInterpolation.swift`的注释；`Sources/BalloonMeshKit/KeyframeGenerator.swift`的依赖；`Sources/BalloonSpace/`的`AppDelegate.swift`（物理线程循环、资产加载、帧回调）、`LayerManager.swift`（换层与提交顺序）、`WorldPersistence.swift`、`SettingsStore.swift`（物理设置映射）、`AppSettings.swift`（容缺解码）、`SettingsTabs.swift`（界面项）、`IPCCommands.swift`（命令名）；`Tests/`三个目标的测试文件清单与`func test`计数；data原型`Kernel.swift`、`World.swift`、`PortableSparseCholesky.swift`、`P3ContactMath.swift`、`P3GasMediumMath.swift`、`P3RetreatController.swift`的类型与函数目录及`World`的配置、输入调度、`advanceSegment`与`step`；`probe/AssetAdapter.swift`；`candidate-tri-state-reference-ssf-2026-09-23/README.md`；`phase3-p3b-grab-2026-09-24/math/run-math.sh`。另用一次性grep核对了data原型136个类型名与`BalloonCore`现有类型名没有重名，以及`Transition.swift`在产品其它target中无引用；未运行任何编译或测试。
