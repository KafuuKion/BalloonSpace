# 2.x产品接入设计：在PhysicsWorld契约后面替换内核

2026-09-24，Claude Opus 5.5，分支`claude/v2-integ-design-2026-09-24`（基点main `32e8405`，第二轮修订时合入main `92be2c5`）。本文只写设计，没有改代码，也没有新跑计算。文中「已合入」指main `32e8405`上的内容（决策253至279），「在飞」指同日仍在各自worktree进行的P3-A摩擦、P3-C1层级与延迟加入、P3-D1单气室气体、边界迎风阻力实施（BFD加增补A，含Q62两个旋转设置项），以及刚开工的SSF Swift移植与性能结构两轨。同日经独立审查与对抗核验后修订两轮，逐条记录见第11节；第二轮据main `92be2c5`反映了需求方裁决Q63（去掉多气室气体网络，P3-D2改为单腔局部充盈分配，设计另写于`docs/handoff/v2-single-cavity-local-fill-design-2026-09-24.md`，在飞）与1.x冻结定向（编排者裁决15：2.x效果好则冻结1.x，差异集中记在`docs/v2-vs-v1-differences.md`，在飞）。本文取代第三阶段设计（`docs/handoff/v2-world-phase3-design-2026-09-23.md`）J节中「P3-J PhysicsWorld适配层，另行设计」一行；该文I节的命令与快照对应是本文第2节的起点，本文补齐现状、缺口与批次。1.x保持1.2.2build16，本文任何设计都不改已发布1.x包的行为。数字凡未注明来源的，均取自对应决策与证据README，不是本文新测。

## 0 结论摘要

- 目标架构：新增只依赖Foundation的库target `BalloonKernel`，由data原型的`Kernel.swift`、`World.swift`、`PortableSparseCholesky.swift`、`P3ContactMath.swift`、`P3GasMediumMath.swift`（及其后各批新文件）组成，只改可见性并去掉Accelerate、Darwin与后端选择；2.0合入main之前这些文件留在data原来的路径，target用SPM的`path:`与`sources:`直接指向data（1.5）；`BalloonCore`保留命令、快照、设置、资产、层级与退避策略等世界语义，`PhysicsWorld`改写为包住`BalloonKernel.World`的一层。公开契约（`init(settings:rng:)`、`step(realElapsed:obstacles:commands:maxSubsteps:)`、`WorldCommand`、`WorldSnapshot`）不变，只加少数快照字段。legacy软体、接触、气体网络、附着与退避状态机整体移出编译。
- 不设双内核：不做运行时设置切换，也不做编译开关。与1.x的对比靠版本化旧包（`build/BalloonSpace-1.2.2.app`按开发指引2.5保留）。main保持可发1.x（按编排者裁决15，2.x效果好则冻结1.x，只接受严重bug修正）；PhysicsWorld的切换在长期整合分支上做，2.0验收后合入main。1.x与2.x的差异按10.4第12条登记进`docs/v2-vs-v1-differences.md`。按需求方2026-09-21版本线定案（CLAUDE.md「合入产品前留在data原型」、开发指引2.6「在实验分支推进」），内核源码在2.0合入前不进main的`Sources/`：整合分支的`Package.swift`把`BalloonKernel`指向data路径，第三阶段剩余批次与N1至N7照常在data开发并经main合进整合分支，任何时刻只有一份内核源码，在飞各轨的脚本路径不受影响；2.0合入时才`git mv`到`Sources/BalloonKernel/`。原稿的「在飞四轨合入后先移交到main的Sources」与该定案冲突，列为10.4第11条待需求方裁决，裁决前不采用。
- 命令与快照：抓取、移动与窗口几何（离线关键帧、resize、延迟加入）已合入；摩擦、层级、单气室气体与旋转设置在飞；连接、单腔局部充盈分配（Q63，取代原多气室）、气嘴流出、介质、柔软度、液体与退避尚未开工。本文另查出第三阶段计划没有覆盖、但产品必须有的七个内核缺口N1至N7：运行期增删球与空世界、窗口的流式关键帧与移除、显示器边界的侧墙与天花板及多显示器、分岛独立提交、诊断关闭时仍要给出的快照读数、分岛并行、seed不可行证书输出。
- 整步失败：data原型拆分3层仍失败即停，产品不能停。推荐的组合是「分岛独立提交」为前提，依次「失败岛局部加深拆分（有每帧工作上限）」「冻结该岛一段（位置不变、速度清零、记账）」「下一段起点失去合法性的对转入延迟加入」「同一球连续冻结K段后按当前质心与朝向从参考几何重建并记录」，拒绝降刚度、速度帽、全局阻尼与提交未经接受检查的迭代点。分岛提交本身要补冻结岛与成功岛的重叠复核、按岛seed与接受检查（2.3 N4），不是无风险的重排；密排时整堆球是一个联合岛，冻结的是整堆。冻结与重建的可见程度、K值与兜底后允许的可见交叠是需求方裁决点。
- 性能：data单只round每1/120s约4.2ms、两只约10.9ms、5只约48ms（决策278），即单球已占半个核，产品最大气球数默认20只、用户可设到200只（Q33，`AppSettings`钳在1至200）。多球成本是接入产品的阻塞项；本文只定接口（核内确定性、分岛并行不改结果、负载调速在App侧），成本上限的行为合同交需求方。
- 物理步长：门面用定步长累加器，World每次只以h=1/240s整步推进（Q33与第三阶段设计I节），超出子步上限的时间丢弃而不放大h（2.1、7.3）。物理线程不与显示刷新锁定，纯floor取步数会让每帧步数在3、4、5之间跳、在不插值时造成周期性顿挫；2.0默认用容差取整吸收额定步数附近的抖动（记作小的时间伸缩，由新读数`achievedTimeScale`报告），额定步数不是整数的设置下仍有交替，彻底消除要靠渲染插值，取舍列入10.4第3条（2.1末段）。
- 现在就能并行或提早开始的步骤见10.2：产品版资产适配器（在data以新文件写）、产品规模成本基线与产品场景失败频率普查（两者需串行机时）、`balloonmesh/2`字段对齐、整合分支1.x测试处置清单草稿；可移植Cholesky的XCTest化在编排者确认整合分支口径后开始，不移动文件。

## 1 目标架构

### 1.1 边界

- `BalloonKernel`：纯数值。粒子、材料三角、共享腔、空气阻力、材料耗散、自接触与跨球接触势垒、外部几何（窗口外切折线、地面、边界墙）、CCD与接受检查、稀疏分解、输入调度与账本，以及第三阶段各批的摩擦、抓取锚点、层级过滤、气体Φ表、介质、柔软度、连接等式约束。只import Foundation；不认识`BalloonShape`、颜色、层级枚举、窗口ID等产品概念，只认body与external的整数下标。
- `BalloonCore`：世界语义。`PhysicsWorld`门面、命令翻译、出生位置、层级与退避策略（`RetreatController`）、资产到参考几何的适配、快照构建、设置映射、气体种类注册、渲染几何层。仍然只import Foundation（开发指引3.1、10.1不变量）。
- 依赖方向：`BalloonKernel` ← `BalloonCore` ← `BalloonMeshKit`、`BalloonSpace`、`balloonc`、`balloonbench`。SSF认证器要在Kernel实际回放路径上检查（决策274），所以`BalloonMeshKit`的SSF Swift移植经`BalloonCore`传递依赖`BalloonKernel`。
- 可见性：现状是`Kernel.swift`已有44个顶层`public`声明（`Kernel`、`Vec2`、`ParticleState`、`Ring`等），门面要用的这些类型不变；`World.swift`没有`public`声明（`World`、`WorldConfiguration`、`KinematicWindow`等都是`internal`），只把门面要用的World类型与成员、以及`P3ContactMath.swift`与`P3GasMediumMath.swift`中门面要用的项从`internal`改为`package`（swift-tools 5.10支持，包内跨模块可见、包外不可见），不新增`public`；测试用`@testable import`。SPM（tools 5.10）会自动传`-package-name`，但data harness直接调swiftc：源码里一旦出现`package`声明，缺`-package-name`就编译失败（审查时在`$TMPDIR`复现，报「the package access level used on 'Foo' requires a package name」，加`-package-name BK`后正常）。所以引入`package`的同一提交要给data的在用脚本加`-package-name BalloonSpace`。在用的判定规则：编译清单里含`World.swift`或`PortableSparseCholesky.swift`的脚本，即决策270至279与在飞各轨的门、动态与红控回放；审查时按此规则数得22个（`world-contact-*`、`portable-cholesky-*`、`phase3-*`、`perf-opt-*`、`perf-profile-*`、`boundary-drag-b1-*`下），此后在飞轨新增的脚本同样计入。data里另有57个只编译`Kernel.swift`的`.sh`（`candidate-*`、`startup-diagnosis`、根目录的`run.sh`与`run-*.sh`等），属于决策270之前的归档证据，不改；在`behavior-prototype/README.md`注明I0b之后重跑它们要加这个参数。为避免再次逐个改脚本，建议I0b同时在data加一个共用的编译参数文件（例如`behavior-prototype/swiftc-flags.sh`，定义`SWIFTC_FLAGS`），在用脚本改为引用它。同步编排者派工模板里的标准data编译命令（CLAUDE.md与开发指引里没有这条命令，不需要改）。加了这个参数后，data把内核文件与测试main编成一个模块，`package`与`internal`成员在那里都可访问，data门不用改。备选是不用`package`：门面需要的World与Kernel接口改`public`只会扩大可见面，不推荐；把内核文件编进`BalloonCore`同一个target可以保留`internal`，但会失去「BalloonKernel只认下标、不认产品概念」的模块边界，也不推荐。

### 1.2 新文件与类型

|位置|文件|来源与内容|
|---|---|---|
|`BalloonKernel`（2.0合入前为data `behavior-prototype/`，合入时移到`Sources/BalloonKernel/`，见1.5）|`Kernel.swift`|data `Kernel.swift`；去掉`import Accelerate`、`import Darwin`、`BALLOON_SPARSE_BACKEND`环境变量与Accelerate分支（portable唯一），`clock()`计时改为可注入的计时闭包（缺省不计时）|
||`World.swift`|data `World.swift`，同样去掉Accelerate与Darwin；N1至N7在data此文件中实现（第2.3节）|
||`PortableSparseCholesky.swift`|原文件（决策276）；合入时可改名`SparseCholesky.swift`|
||`P3ContactMath.swift`、`P3GasMediumMath.swift`|原文件；2.0合入时可去掉`P3`前缀只改文件名，类型名暂不改以免牵动在飞分支|
||第三阶段后续各批新文件|摩擦行、层级过滤、局部充盈分配（Q63）、BFD、连接等，按各批实际拆分|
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
|`WorldSnapshot.swift`|扩展|加`interiorVertices`、失败计数、`achievedTimeScale`与`worldAdvanceCV`（已有的`effectiveTimeScale`含义不变），删`frameDisplacementClampCount`|
|`Transition.swift`|删除|环境与柔软度过渡改走InputSchedule目标通道；`LinearTransition`与`EnvironmentTransition`在BalloonSpace、balloonc、BalloonMeshKit中没有引用（本次grep核对）|
|`PhysicsWorld.swift`|重写|见1.2|
|`SoftBalloon.swift`、`Region.swift`、`ContactSolver.swift`、`GasNetwork.swift`、`UnifiedRows.swift`、`Attachments.swift`（除珠链）、`RetreatStateMachine.swift`、`LegacyPhysicsWorld.swift`、`ShapeBuilders.swift`、`ReferenceExperiments.swift`|移出编译|按开发指引2.1移到`__deprecated/legacy-1x-core/`并写README（原路径、停用原因、替代口径、最后一个1.x提交）；`LegacyPhysicsWorld`在App中已无引用，只有Obstacles中的注释；`ReferenceExperiments`的A到E按决策235改写成2.x的物理含义测试（8.3）|
|`BalloonMeshKit`：`Partitioner`、`Resampler`、`Triangulator`、`NozzleSynthesis`|保留|区域划分（Q63后不再是气室，改作局部充盈分配与`regionShape`的区域；是否沿用`Partitioner`的划分由Q63设计定）、颈与结口合成、三角化仍需要|
|`BalloonMeshKit`：`KeyframeGenerator`、`MeshPipeline`中调用它的部分与`public extension MeshInstantiation`|删除|`KeyframeGenerator`依赖`SoftBalloon`与`GasNetwork`做极限态准静态生成与65点面积表，2.x改由SSF生成三态（第6节，待裁决）；`MeshPipeline.swift`第29行的`MeshInstantiation`扩展（`plan(from:)`，全仓无调用）随`MeshInstantiation`一起删除，若I7的`balloonc`需要从资产取划分视图，改为`RegionPlan`上的静态函数|
|`balloonc`：`main.swift`|改写|调SSF生成器与认证器，写`balloonmesh/2`|
|`balloonc`：`RuntimePreview.swift`、`KnotReport.swift`|改写|经`PhysicsWorld`门面与快照出图，不再读`debugBody`|
|`balloonbench`|重写|场景取`perf-opt-2026-09-24/ProfileMain.swift`，加产品规模密排（第7节）|
|`BalloonSpace`|小改|`AppDelegate`删`PhysicsWorld.membraneIterations`调参，物理线程循环不变；设置三件套（第5节）；`BalloonRenderer`（第4节）；`MenuStructure`、`DisplayDiagnostics`改引`RetreatController`；`RenderPreview`去掉`debugBody`；`PowerGovernor`的bench段去掉1.x调参；其余对`PhysicsWorld`静态成员的依赖见下表|

App与工具对`PhysicsWorld`静态成员的依赖（审查时对`Sources/BalloonSpace`、`balloonc`、`balloonbench`按`PhysicsWorld\.[a-zA-Z]+`grep得到）及去向：

|静态成员|使用处|去向|
|---|---|---|
|`crushReleaseMaxOverlap`|`MenuStructure.canHoldManualMove`默认参数、`DisplayDiagnostics`（共3处）|并入`RetreatController`，作为与`squeezeReleaseMaxOverlap`并列的常量，调用处改引|
|`liquidSurfacesEnabled`|`AppDelegate`物理线程每帧写（第838行附近）|Q58第7条保留静水势时，改为门面实例属性或`PhysicsSettings`字段（不再用全局静态量）；不保留时连同`liquidSurfaces`快照字段删除|
|`spawnPosition`|只在`DisplayDiagnostics`注释中出现|注释改指门面的出生函数|
|`membraneIterations`|`AppDelegate`调参（第1162行附近）、`balloonbench`|删除|
|`membraneBendingScale`、`membraneSolver`、`implicitMaxStride`、`membraneFullQualityCount`、`membraneHalfQualityCount`|`balloonbench`|删除（`balloonbench`重写后不再需要）|
|`maxSubsteps`、`substepDuration`、`maxSpawnsPerTick`等契约常量|门面内部与测试|保留；`substepDuration`即h=1/240s（2.1）|
|`deepOverlap*`、`untangle*`、`nozzleShapeStiffnessScale`、`contactNormalDamping`等1.x机制量|`PhysicsWorld`内部与1.x测试|随legacy删除；I1删除前对全部target（含`Tests/`下三个测试目标）再grep一次，确认产品target与留下的测试无引用|

### 1.4 过渡期是否双内核

|方案|做法|好处|代价|结论|
|---|---|---|---|---|
|A运行时设置切换|两个内核编进同一App，设置里选|同一个包里A/B|两套快照语义与测试、App各处分支、1.x补丁与调参量继续编译维护；违背开发指引2.4「不为不发生的情况加兼容层」|否|
|B编译开关|`#if`二选一|包内只含一个内核|源码分叉，测试要跑两遍，门面两套|否|
|C整合分支原地替换|main保持1.x；在长期分支`claude/v2-product-<日期>`上原地替换PhysicsWorld并删legacy；开发包出自该分支；main定期合进整合分支|零兼容层；1.x只接受严重bug修正（编排者裁决15的1.x冻结定向），需要时仍可在main修正并出包；对比用保留的旧版本包，差异集中记在`docs/v2-vs-v1-differences.md`（10.4第12条）|整合分支要跟进main；第三阶段期间main只改data，与App冲突少|推荐|
|D直接在main切换|切换提交落main|分支最少|从切换到2.0验收之间main不能发1.x，1.x修正要另开release分支；且2.x在合入产品前就进了main，与版本线定案冲突|否|

最小方案即C加「target指向data」：内核源码在2.0合入前一直留在data原来的路径（CLAUDE.md与开发指引2.6的版本线定案），main的`Package.swift`不变；整合分支的`Package.swift`加`.target(name: "BalloonKernel", path: "data/investigations/rehaul-2026-09/behavior-prototype", exclude: [...], sources: ["Kernel.swift", "World.swift", ...])`，`BalloonCore`依赖它。内核的一切修改（第三阶段各批、N1至N7、1.5的就地产品化）都在data做、先进main，再由main合进整合分支；整合分支自己不改内核文件。这样没有任何「两个内核可选」的代码路径，任何时刻只有一份内核源码，1.x与2.x的差别完全落在分支上，在飞各轨引用data路径的脚本与红控diff也不失效。2.0验收合入main时才一次`git mv`到`Sources/BalloonKernel/`。

审查时在`$TMPDIR`用最小包核对：tools 5.10下target的`path:`指向包内任意子目录、`sources:`只列白名单文件可以编译，依赖它的target与`@testable import`它的测试target都正常，`swift test -c release`执行通过；目录里其余未列入的文件会得到「found N file(s) which are unhandled」警告，所以`exclude:`要列出`behavior-prototype/`下其它文件与子目录（现有51项，data新增根目录文件时要同步，否则只多一条警告，不影响编译）。

原稿方案是在飞四轨合入后先把内核`git mv`到main上新建的`Sources/BalloonKernel/`（不被产品target依赖），此后各批在那里开发。它与「合入产品前留在data原型」的定案冲突，即使不被产品依赖也不算留在data；是否允许这样做列为10.4第11条交需求方裁决，裁决前按本段方案。

### 1.5 内核就地产品化步骤（I0b）

1. 前提：P3-A、P3-C1、P3-D1、BFD实施四条轨合入main，且没有打开的分支再改data的`Kernel.swift`与`World.swift`；SSF Swift与性能结构两轨若也改这两个文件，先合入或在I0b后改基点重放。由编排者确认。文件不移动，所以不需要其它引用data路径的脚本改路径。
2. 在main的data里一次提交：按1.2去掉`import Accelerate`、`import Darwin`与后端选择（portable唯一），计时改为可注入闭包，`internal`按需改`package`；同一提交给data在用脚本（1.1的判定规则）加`-package-name BalloonSpace`，归档脚本不改只在README注明，并同步派工模板里的标准编译命令。不改任何数值代码。
3. 门：KernelTests、WorldTests、PortableCholeskyTests与P3两组门在portable后端下与I0b前同一提交的portable运行日志逐行相同；红控diff按改动后的源码重放一次（全量约30分钟，交编排者跑）。此后data所有新运行都是portable后端；决策276已证明两后端解的相对差不超过2.2e-14，历史Accelerate证据只作归档，不再重跑。
4. 整合分支合进这一提交后，`Package.swift`的`BalloonKernel` target `sources:`加入全部内核文件，整合分支上`swift build`通过。`World.swift`依赖`P3ContactMath.swift`里的`HuberAnchor`，所以`sources:`至少同时列`Kernel.swift`、`World.swift`、`PortableSparseCholesky.swift`、`P3ContactMath.swift`、`P3GasMediumMath.swift`；审查时这五个文件在`-parse-as-library`下能一起独立通过类型检查（Swift 5与6两种模式都是0条诊断）。
5. 2.0合入main时再`git mv`到`Sources/BalloonKernel/`，data脚本与红控diff一次改指新路径；那时已无在飞轨。
6. 对照开关（`inputHoldMode`、`newtonStart: .committedStart`、`patternCacheCapacity: 0`、`reuseAcceptedAssembly: false`）与Kernel中World路径到不了的XPBD `step`、`.localCells`等，暂不删，第三阶段逐位对照门还要用；到I8移植测试时连同只测它们的门一起删，剩余门逐行不变。

## 2 命令与快照逐项映射

状态一列以main `32e8405`为准；「批次」指第三阶段设计J节的批号或本文第10节的I批。

### 2.1 命令

|契约项|2.x内部对应|现状|批次|
|---|---|---|---|
|`init(settings:rng:)`|门面持有空`World`（零个body）、资产参考库与`RandomSource`；设置经`applySettings`同一路径生效|data `World.init`要求构造时给全部Kernel，没有空世界|N1，I2a|
|`step`的`realElapsed`、`timeScale`、`maxSubsteps`|定步长累加器，h固定为1/240s（Q33「物理固定240 Hz子步」、第三阶段设计I节）。每帧A+=min(realElapsed,帧长上限)×s，s为设置倍率`settings.effectiveTimeScale`（`PhysicsSettings`第311行的计算属性，钳在0至10，与快照读数不是同一个量）；步数n按下面的容差取整规则定，再取n=min(n,`maxSubsteps`或32)；调`World.step(dt:n·h,substeps:n,gravity:)`；n=0的帧不调World，快照不变。容差取整（2.0默认，理由见本表下一段）：m=round(A/h)，若m≥1且|A-m·h|≤τ·h且|A-m·h|≤ρ·A（建议初值τ=0.5、ρ=0.1），则n=m，并把A清零，即把这点差额记作一次小的时间伸缩而不带到下一帧；否则n=floor(A/h)，A-=n·h，只带不足一步的余量。子步上限截掉的整步部分同样丢弃（A截到A-floor(A/h)·h），不追赶。不再用1.x的dt=Δ/n（那会让h逐帧变化、在低帧率或高倍速下大于1/240s，而data的门与动态只在h=1/240s及其对半拆分上验证过）。丢弃与伸缩的时间即慢动作或微小的时间伸缩；Q14要求显示有效倍率。1.x快照已有`effectiveTimeScale`字段，含义是「暂停为0，否则为钳位后的设置倍率」（`WorldSnapshot`第271行、`PhysicsWorld`第3019行，6个App测试文件用它构造快照），不是实测值；本文不改它的含义，另加`achievedTimeScale`读数（2.2），即本帧推进的世界时间n·h除以喂入的`realElapsed`：1倍速60Hz下每帧4步、读数1，10倍速60Hz需要40步、封顶32步时读数8。帧长上限、节能档与2秒保险的后果见7.3|`World.step`已有；累加器在门面|I1|
|`pause`、`resume`|暂停时不调`World.step`并清空累加器；暂停期间物理线程照常运行、窗口插值器照常推进，只是门面不调World，所以恢复时按下一行的「不连续」处理全部窗口（移除再加入），再从恢复后首帧起只推进一个h（架构4.2），不把暂停期间的窗口位移当成一个h内的扫掠|门面外层状态|I1、I2a|
|`ObstacleSnapshot.windows`移动与resize|每帧把「World已提交的矩形→本帧插值后的矩形」作为该窗口的两个关键帧追加，裁掉已提交时间之前的关键帧并重定区间号；resize按边独立分段线性（决策275）|第二阶段只支持构造时给定的全程关键帧|N2，I2a|
|新窗口、`previousFrame==nil`、不连续跳变|`insertWindow`延迟加入（决策275）；不连续时门面按「移除再加入」处理该窗口（或全部窗口），不把整段跳变当成扫掠。触发源列全：（1）追踪线程从冻结档恢复（`AppDelegate`第1255行置`pendingObstacleDiscontinuity`）；（2）点与米的换算比例变化，窗口米坐标整体跳变（第2162行置同一标志）；（3）用户暂停后恢复（上一行，门面自己知道）；（4）Space切换、显示器重排、窗口最小化后还原等单帧大跳位：1.x不置标志，只体现为原始帧差（第776至800行注释），2.x须由App在对应系统通知处置位，或由门面按单帧位移阈值判定，二者取舍与阈值在I2a定。（1）（2）两处现在只让插值器丢状态，2.x要同时把标志传进`step`（例如`ObstacleSnapshot`加一个不连续标记），门面据此对全部窗口移除再加入；门：构造四类触发各一个夹具，要求没有一个h内的整段扫掠，红控为忽略该标志|`insertWindow`已合入；「不连续即重新加入」的约定与标志传递未做|N2，I2a|
|窗口消失|移除窗口几何与该窗口的全部对；拴在它上面的橡皮筋`isActive=false`（第三阶段I节）|缺`removeWindow`|N2，I2a|
|`cornerRadius`|`KinematicWindow.radius`，外切折线段数按决策275；半径变化按移除再加入|已合入（固定半径）|I2a|
|`WindowObstacle.layer`|C节层级过滤|在飞|P3-C1|
|`displays`与`boundaryMode`|每块显示器四条半平面（地面、天花板、左右墙），每球按最近显示器选取（1.x `wallsFor`口径），换显示器时新墙对走延迟加入；`connected`与`wideArea`按1.x开边；`soft`下被拖的球排除墙；`isRemoving`排除墙|data只有单一`Ground(y)`，没有侧墙、天花板与多显示器|N3，I2b|
|`addBalloon`|出生位置沿用1.x语义（随机、避开被追踪窗口、找不到时退回最少重叠，Q22），按资产参考几何与标准气量构造Kernel并插入World；初态若与已有物体交叠，交叠对延迟加入|缺运行期`insertBody`|N1，I2a；出生规则I1|
|`restoreBalloon`|同上；`fill`按D节换成摩尔数，`tied`、`autoInflating`、`layer`、`layerIsExplicit`、`retreatDisabled`直接成为已提交状态|依赖D1与C1|I6|
|`removeBalloon`|`isRemoving`：排除边界墙与球球对，窗口照常作用，出界后`removeBody`，同时移除连接|缺`removeBody`|N1，I2a；P3-C1|
|`inflate`、`inflateHoldBegin/Set/End`、`autoInflate`|D节速率通道；刚体模式与禁止过充规则保持|单气室在飞；局部充盈分配未开工。Q63：每球一个共享腔（一个气量、一个压强），另加随注入点变化且有历史的局部充盈分配，注入点为气嘴或光标（1.x `inflatePlacement`、`deflatePlacement`两项设置沿用，门面把它们翻译成注入点），没有腔间流动方程；接线细节以Q63设计文档为准|P3-D1、P3-D2（局部充盈分配，设计另写）|
|`openNozzle`、`tieNozzle`，流出、推力与喷流|D节状态事件与段起点冻结的流出|未开工|P3-D3|
|`setGas`、`setNextGas`|D、E节物种与摩尔质量|D1在飞，E1未开工|P3-D1、P3-E1|
|`applySettings`中的气压、介质、重力|InputSchedule目标通道，按过渡时长斜坡|通道类型已有，未接入|P3-E1|
|`applySettings`中的柔软度|F节三条映射加快照混合|未开工|P3-F|
|`applySettings`中的两个摩擦滑块|A节光滑库仑耗散势|在飞|P3-A|
|`grabBegin/Move/End`|B节抓取锚点（边界弧长高斯权重，Huber弹簧加相对手速度Huber阻尼），光标铺成帧内斜坡|已合入（决策279）|门面接线I1|
|`dragBegin/Move/End`|B节质心锚点|已合入|门面接线I1|
|Q62「拖移过程中允许气球旋转」「抓取时允许气球自转」|设置为允许（默认）时不生成朝向保持势；设置为不允许时在移动或抓取输入上生成朝向保持势；另有边界阻力中与设置无关的低速粘性阻尼|在飞（BFD轨增补A）|BFD轨，I5|
|`surfaceForceBegin/Move/Set/End`|后置；2.0内暂映射为cursorPull风格的抓取，或关闭入口（10.4第7条）|后置|I5|
|`pin`、`unpin`|G节贴住锚点（B只留了接口）|未开工|P3-G|
|`connect`、`connectToWindow`、`bindForever`、`disconnect`|G节；共享气嘴排除属C2|未开工|P3-G、P3-C2|
|`setLayer`、`setRetreatDisabled`|C、H节层级转换|C1在飞，H未开工|P3-C1、P3-H|
|自动退避与返回|`RetreatController`（H节）|纯函数已合入，未接入|P3-H|
|`registerMesh`|`KernelAssetAdapter`把资产转成参考几何，按（形状，尺寸倍率）缓存；尺寸倍率只作用于之后出生的球（1.x口径）|data适配器只在probe里|I1、I7|
|`setColor`、`setDecor`、`selectionChanged`|门面外层状态，透传快照|与内核无关|I1|
|存档恢复后的连接|App的`WorldPersistence.connectionCommandsIfReady`不变|依赖G|P3-G后|

定步长与顿挫（审查I16）：物理线程按档位用信号量超时等待，不与显示刷新锁定，每帧`realElapsed`取自`systemUptime`差值（`AppDelegate`第767至771行），带有抖动。若只用n=floor(A/h)并带余量，余量每帧按r'=(r+ε) mod h游走，越过边界的那一帧n变成3或5，世界推进量比正常帧差±25%；4.2默认不插值、渲染直接取最新快照，于是匀速拖动与甩出时出现周期性顿挫，1m/s下单帧多走或少走一个h约4mm。1.x的dt=Δ/n让每帧世界时间与墙钟一致，没有这个问题。本轮修订用Python模拟（每帧elapsed服从N(1/60,σ)，截到1/30s，6000帧，同一随机种子），比较纯floor与上表的容差取整（τ=0.5、ρ=0.1）：

|情形|纯floor：n=3/4/5帧数，每帧推进量变异系数|容差取整：n分布，变异系数，实测倍率|
|---|---|---|
|σ=0.2ms|88/5825/87，0.043|全为4，0，1.000|
|σ=0.5ms|285/5432/283，0.077|4/5994/2（n=3/4/5），0.008，1.000|
|σ=1ms|573/4858/569，0.109|340/5371/289，0.081，0.998|
|无抖动、每帧固定慢0.3%|0/5929/71（约每85帧一次5步帧），0.027|全为4，0，0.997|
|`physicsHz`=50（额定每帧4.8步），σ=0.5ms|（本轮未模拟）|n=5占5904帧，0.025，1.039|
|时间速度30%（额定每帧1.2步），σ=0.5ms|（本轮未模拟）|n=1/2为4702/1298，0.339，1.014|

这是推导与模拟，没有在App里实测，物理线程的真实抖动也还没量过（I1在开发包里用`balloonctl metrics`记录`realElapsed`的分布）。结论：（a）容差取整（2.0默认）吸收额定步数附近约ρ倍额定推进量以内的抖动，每帧推进量恒定，代价是世界时间相对墙钟有小的伸缩，平均伸缩等于抖动的均值偏差，额定步数不是整数时伸缩最多ρ（上例50Hz为3.9%），由`achievedTimeScale`报告；它消不掉超过这个范围的大抖动，也消不掉额定步数本身不是整数且差得较远时的交替（时间速度30%时1、2步交替；`physicsHz`可设1至1000，时间速度0至1000%连续可调），ρ上限保证慢动作倍率只被取整改动至多ρ（上例30%倍速实测偏1.4%），不会把1.2步取成1步。（b）按余量α=A/h在两份快照间做渲染插值，能同时消除两种顿挫，但4.2的离屏重叠实测变成前置门，而不是可选项。取舍与τ、ρ并入10.4第3条。门：I1加离屏门，喂N(1/60,0.5ms)的合成`realElapsed`序列，要求默认设置下`worldAdvanceCV`不超过0.01，红控为改回纯floor后该门变红（模拟约0.077）；8.5加一行「匀速拖动时有无周期顿挫」。

### 2.2 快照

|字段|2.x来源|批次|
|---|---|---|
|`vertices`、`loopSizes`|Kernel粒子的前`vertexCount`个即边界，按资产环序（外环逆时针在前，孔环顺时针在后），与`probe/AssetAdapter.swift`口径一致|I1|
|`interiorVertices`（新增）|其余粒子，与资产`interior.interiorPoints`同序（第4节）|I1、I4|
|`lambdaPerVertex`|边界边当前长度除以资产`unstretchedEdgeLength`，顶点取相邻两边平均，截到λ_max，喉道插值按Q25|I1|
|`regionShape`|按区域充盈比：s=(f_r-0.5)/0.5，按资产`regions`顺序；P3-D2之前每球只有一个f，全部区域取同一值；P3-D2之后f_r取局部充盈分配给出的各区域充盈比，窄处区域取其两侧区域的插值（渲染几何插值，不再对应气室）；区域划分以Q63设计为准|I1、P3-D2|
|`nozzle`|唇与结口粒子位置；轴向为结口中点指向唇中点；唇宽为两唇距离；是否打结来自D节状态|I1|
|`contactNormals`|已加入窗口对在x1的势垒梯度方向，带`windowID`；诊断全关时也要给（N5）|I1|
|`centroid`|质量加权质心|I1|
|`layer`、`layerIsExplicit`、`isGrabbed`、`isPinned`、`isAutoInflating`、`retreatDisabled`、`isSelected`|门面或World已提交状态|随批|
|`pressureDeltaPa`、`totalMoles`、`fillRatio`、`dominantSpecies`、`gasSpeciesInUse`|D节读数，`pressureDeltaPa`为该球唯一共享腔的压差（Q63每球一个压强）|P3-D1|
|`liquidSurfaces`|仅在Q58第7条保留静水势时给出|P3-E2|
|`connections`、`sharedNozzleNodes`|G节状态，珠链点沿用`RopeChain`|P3-G|
|`retreatDiagnostics`|H节原因与计时器，字段含义沿用1.x；`speedLimitRemaining`恒为0|P3-H|
|`frameDisplacementClampCount`|删除（2.x没有位移夹取）；App侧`DisplayDiagnostics`与测试的引用一并删去|I1|
|`stepDuration`|墙上时钟，确定性比较时忽略（不变）|I1|
|`effectiveTimeScale`（已有，含义不变）|暂停为0，否则为钳位后的设置倍率（1.x口径，`PhysicsWorld`第3019行）|不变|
|`achievedTimeScale`（新增）|本帧实际推进的世界时间（n·h）除以喂入的`realElapsed`，并给滑动平均；用于Q14的有效倍率显示与App侧负载调速；另给`worldAdvanceCV`（最近若干帧每帧世界推进量的变异系数），供2.1容差取整的离屏门与开发包诊断|I1|
|`heldSegmentCount`、`recoveryCount`（新增）|第3节失败策略的累计计数，诊断用|I2c|

### 2.3 第三阶段计划之外的内核缺口

- N1 运行期增删球与空世界：`World`增加`insertBody`与`removeBody`，body下标在删除后压紧并同步`pairAdmitted`、`inputs`、`hands`、`inputStartFills`等全部按body排列的数组；门面维护`BalloonID`到下标的映射。插入时初态若与其它物体交叠，交叠对延迟加入（与P3-C1的球球延迟同一机制）。
- N2 窗口流式关键帧、移除与不连续：`KinematicWindow`只保留[已提交时间, 本帧末]的关键帧；`windowIntervals`按裁剪重定；`removeWindow`删几何、对与积分节点；「不连续」按移除再加入。
- N3 显示器边界：把`Ground`推广为半平面列表（法向任意，地面、天花板、左右墙），每球按最近显示器取一组；五种边界模式的开边与排除按1.x；多显示器的L形允许区由各显示器的半平面组合出，不做一般折线房间。
- N4 分岛独立提交（需设计与门，不是无风险的重排）：data现状是`solveSegment`先按x0、y与seed z的包围盒外扩h分岛，逐岛求解，只要一个岛失败就立即返回段起点，路径盒合并检查还没执行（`World.swift`第1650至1694行）；`feasibleSeed`与`acceptance`在`advanceSegment`里对全部body统一做一次。所以「岛间在本段内不可能接触」只在全部岛都成功、合并检查已做完时成立。产品算法：
  1. 预分组：按x0与y（惯性目标）的包围盒外扩h分组，不依赖seed。
  2. 按组seed：每组只对组内body与组内对、组内body与外部几何的对做`feasibleSeed`；再按seed盒外扩h复核，两组seed盒相交则合并并对合并组重做seed，按最小body下标的确定顺序迭代到不动点。
  3. 逐岛求解与按岛接受检查：CCD路径、材料三角与交叉检查只对岛内对与岛对外部几何做；岛间对由步骤4的盒分离认证。任一项失败即该岛失败。
  4. 冻结岛复核：失败岛冻结在x0，整段占据它的x0盒；成功岛的路径盒两两之间、以及与每个冻结岛的x0盒之间再做外扩h的重叠检查。成功岛与成功岛相交按data口径合并重解。成功岛与冻结岛相交时不合并：冻结岛本段固定在x0，几何已知，把它作为本段的静态外部几何（与窗口走同一接触路径，参与该成功岛的seed、CCD与接受检查），只对成功岛从段起点重解一次；仍失败才冻结该成功岛。这样正在接近冻结球的运动球（例如甩出的球靠近一只卡住的球）可以继续运动并被它挡住，冻结不会经复核传给接近者。若合并重解去做，合并后的问题包含那个已确定性失败过的子问题，大概率仍失败，接近者会逐段停在空中直到F4重建。终止性：每次成功岛合并使岛数减一，每次「对冻结岛重解后仍失败」使冻结岛数加一、成功岛数减一，所以每段最多处理「岛数减一」次；最坏情况是全世界冻结一段，与data现状（整段失败）相同，不会更差。重解计入第3.4节的每帧额外段数上限。
  5. 提交：按岛的最小body下标升序提交，账本按岛分行后求和，结果与岛的求解顺序无关（第7.2节并行门）。
  - 门与红控：（1）构造成功岛在段内扫进冻结岛x0盒的夹具，要求走「以冻结岛为静态几何重解」或冻结，而不是无认证提交；红控为去掉步骤4的冻结岛复核，该门必须变红。（2）「运动球靠近冻结球」夹具：一只球被强制失败冻结（例如在夹具里注入该岛的失败），另一只以1m/s接近，要求接近者不被冻结、在冻结球的x0几何外停住或滑开、且全程接受检查通过；红控为改回「合并后重解、仍失败则整体冻结」，该门必须变红。
  - 局限：密排或互相接触的一堆球在分组时就是一个联合岛（决策275的最大联合岛为3240 DOF），N4对它不带来隔离，失败时冻结的是整堆（3.5）。这是第3节与第7节分岛并行的前提。
- N5 诊断关闭时的读数：产品用`WorldDiagnostics.none`（决策278），但快照要的接触法向、抓取状态、面积残差等不能随诊断消失，改由段提交时单独给出（不影响状态与接受）。
- N6 分岛并行：见7.2。
- N7 不可行证书输出：3.4的「无解让位」要从NNLS不可行证书里取权重最大的（球，窗口）对，F4要按证书所涉body计数，但data World不输出证书：`SeedProjection.infeasible`不带载荷（`World.swift`第1842至1846行）；单位化前范数为0的行（只含已知位移的约束）不经NNLS直接判不可行（第1858至1859行），根本没有权重；`seedInfeasible`分支只返回`failingEvent: constraint`（第2050至2051行），`SeedOutcome`（第1974至1980行）只有`constraints`与`failingEvent`。做法：`seedProjection`在不可行时返回NNLS解的支撑集与权重（行号与权重），范数为0的情形单独标记对应的那一行、权重记为未定义；World把行号映射回（body，外部几何或body）对，写进失败事件与`WorldFrozenSegment`。数学门：构造已知证书的小问题（例如两条互斥的半平面约束夹住一个点、再加一条无关约束），要求返回的支撑集恰为互斥的两条、权重与解析解一致，范数为0的构造单独标记；红控为证书改成只返回`failingEvent`，此时「让位对象选错」的夹具（证书中权重最大的是另一窗口对，而最后加入的约束是球球对）必须变红。证书缺失（范数为0或NNLS失败）时的退路：取`failingEvent`所涉的对（3.4）。批次I2c。

## 3 产品里整步失败的处理（Q58第12条）

### 3.1 失败的来源与data现状

`WorldStopReason`里的失败有：`infeasibleStart`（`committedStart`对照模式下起点不可行）、`stalled`、`factorizationFailed`、`nonFiniteState`、`invalidTopology`、`crossBodyIntersection`、`obstacleIntersection`、`groundPenetration`、`seedStartInContact`、`seedInfeasible`、`seedBudgetExhausted`、`seedTriangleInfeasible`、`seedSolverFailed`、`acceptPathContact`、`acceptTriangleInfeasible`。data World对失败段最多对半拆3层（局部h最小1/1920s），仍失败则该段起点状态逐位不变、返回冻结现场并停止该轨（决策273）；Newton用尽outer预算但通过全部接受检查的段照常提交。第二阶段后，接触距离上沿凸角切向滑移导致的拆分已由折线路径认证消除（决策275）。data门只覆盖策划夹具，产品场景（20只随机出生、窗口快速拖过密排、甩出撞墙、恢复存档）的失败频率未知，10.2第3项建议先普查。

### 3.2 原则

- 已加入的对严格合法：已提交状态中，每一对已加入的接触对严格正间隙，材料三角全正，已加入对之间无交叉。延迟中的对（新窗口、出生交叠、F3、F4）不在此列，可能可见交叠，直到合法后加入。任何兜底都不能提交未经接受检查的点。
- 兜底只能是可记账的离散事件，不能是连续起作用的补丁：不降刚度、不加速度帽或位移夹取、不加全局阻尼、不搬点（第三阶段0.2的禁止项）。
- 一个岛的失败不能让其它岛停下；兜底的影响范围限于失败的island。注意岛不等于球：密排时整堆是一个岛（2.3 N4局限）。
- 每次兜底都留下可重放的冻结现场（`WorldFrozenSegment`），产品内存里保留最近若干个，`balloonctl`可导出，data harness能按现场离线复现。

### 3.3 候选

|候选|做法|风险|
|---|---|---|
|F0 分岛独立提交（前提）|N4（含按组seed、按岛接受检查与冻结岛复核）|需设计与门：冻结岛复核漏做会无认证提交，岛划分与提交顺序要确定；对联合岛不带来隔离|
|F1 局部加深拆分|失败岛在3层之后继续对半拆到6层（局部h最小1/15360s），只对失败的那一段；每帧额外段数设上限（例如64），超出即转F2|失败段的成本最多放大2^6倍，罕见时可接受，连续发生会拖垮帧预算；更小h下惯性项M/h²增大、Hessian更对角占优，分解与Newton一般更容易，seed与CCD的路径也更短，但不保证能过，按失败原因分列的拆分成功率要由10.2第3项普查给出|
|F2 冻结该岛一段|该岛x1=x0，按隐式Euler的v1=(x1-x0)/h得速度为0；输入与外部几何照常推进到t1，其开关能量按`admissionEnergy`口径入账，丢掉的动能记为`heldKineticLoss`；其它岛照常|该岛的全部球（密排时是整堆）在这一段（1/240s）停住，速度归零，连续发生时像被「冻住」；窗口仍在移动，下一段起点可能与该岛交叠，需要F3|
|F3 失去合法性的对转入延迟加入|任何对在段起点不再严格合法时（窗口扫过被冻结的球、冻结后被别的球压入），该对转为deferred，合法后再加入（决策275窗口延迟与P3-C1球球延迟同一机制）；不再像data那样以`endStateViolation`停轨|延迟期间两物体可见交叠，靠P3-C1的`E_sep`或窗口离开恢复；窗口扫过被冻结的球时表现为「窗口穿过球」，正是2.x要消除的观感，所以允许到什么程度是3.5的裁决点；Q58第10条「无解让位」在其限定条件下（3.4）走同一机制|
|F4 持续失败后重建|按body计数：每次冻结，只给失败事件点名的body加1（接受检查失败时为出问题的对所涉body，`seedInfeasible`时为不可行证书所涉body（N7；证书缺失时取`failingEvent`所涉body））；事件点不出body（`stalled`、`factorizationFailed`、`nonFiniteState`）时给岛内全部body加1。某body连续K段（建议K=24，即0.1s）被计数后，把它按当前气量从参考几何重建：以质心与主轴朝向做刚体对齐放回原处，速度为0，它的全部对延迟加入，事件写日志与`recoveryCount`；同一段最多重建一只（计数最高者，并列取材料应变能密度最大者），重建后下一段重新判定，避免一次把整堆都换成无应力形态|可见的形状跳变（从卡住的形变恢复到无应力形态）；等价于1.x的`recoverCollapsedBalloon`但不换层|
|F5 全局减小子步|失败后接下来若干帧对全部球减半h|所有岛成本翻倍，换来的只是失败岛的机会；不推荐|
|拒绝|降刚度或换材料模式、速度帽、位移夹取、全局阻尼、跳过接受检查、外推提交|违反3.2或第三阶段0.2|

### 3.4 推荐组合

F0为前提；段失败时按F1（在每帧上限内）→F2→（下一段起点）F3→连续K段后F4的顺序处理。Q58第10条的「无解让位」只在其原文条件下适用：`seedInfeasible`、NNLS不可行证书中含窗口约束、且当前设置为最大挤压100与退避关闭；此时让位对象取证书中权重最大的那一个（球，窗口）对，该对延迟加入，不计为失败、不改层，不先走F1；证书来自N7，证书缺失（范数为0的行直接判不可行，或NNLS失败）时退回取`failingEvent`所涉的对，若它不是（球，窗口）对则不让位、按F1至F4处理。F4的「证书所涉body」同样有这条退路。退避开启时同样的情形交H节退避控制器（改层），不让位；证书不含窗口约束（只涉及球球、地面或边界墙）或设置不满足时，按F1至F4处理。这一分支的判定与让位对象的选法列入3.5第5条。所有失败原因（含`factorizationFailed`与`nonFiniteState`）都先保留data现有的3层对半拆分（`World.swift`第2601至2610行的`advancePiece`不区分原因）；3层之后是否对某类原因加深到6层（F1）或直接F2，等10.2第3项普查按原因统计拆分后的成功率再定，普查前按统一口径全部走F1。原稿「这两类不做F1（更小h通常无助）」没有数据也没有推导，且与「隐式Euler的M/h²随h减小而增大、Hessian更对角占优」这一一般判断相反，已撤回。账本新增`heldKineticLoss`与`recoveryEnergy`两行，快照给出累计计数，`balloonctl metrics`报告最近的失败原因分布。data门的口径不变：data里仍以「失败即红」判门，兜底只存在于产品门面与N4，不能用来让data门变绿。

### 3.5 需求方裁决点

1. 冻结一段（速度清零）是否可接受：它会在极端情形下让失败的岛瞬间停住；密排时这个岛是整堆互相接触的球，不是一只球。
2. K与是否允许重建：重建会有可见跳变；不允许重建时该球可能一直停在失败状态（例如被窗口持续夹住），直到外界条件改变。多球岛里按F4的点名规则归责，每段最多重建一只。
3. 加深拆分的层数与每帧额外段数上限：决定极端情形下的卡顿程度。
4. 是否向用户提示：建议只写日志与诊断计数，不弹提示。
5. 兜底后允许的可见交叠：F3、F4与「无解让位」都会提交延迟中的对，表现为物体可见交叠，典型是窗口扫过被冻结的球时「窗口穿过球」。要裁的是允许的持续时长上限（例如超过若干段仍未合法就改走退避换层）与谁穿过谁（窗口穿过球，还是球被推到窗口上层）。建议默认：只允许延迟到合法为止，不设额外处理，由8.5目检看是否可见；「无解让位」严格按Q58第10条原文条件。

## 4 渲染

### 4.1 顶点来源

2.x的Kernel粒子就是资产的边界顶点加内部点，材料三角就是资产`interior.triangles`（`probe/AssetAdapter.swift`已按此构造，并核对三角总面积等于normal净面积）。建议渲染直接用快照的`interiorVertices`作内部顶点，`BalloonMeshBuffers.build`不再用均值坐标重建内部位置；均值坐标权重仍留在资产里，只用于把边界λ插值到内部顶点（透明度t=t0/λ²与1.x同口径）。这样花纹随材料实际应变拉伸，而不是随边界的调和插值。三角索引、UV、到边界距离与面内法向（决策136）不变。

### 4.2 插值

- 默认不插值：产品`physicsHz`与`maxRenderFPS`默认都是60，渲染取最新快照（1.x现状）。前提是2.1的容差取整让默认设置下每帧推进量恒定；它管不到的情形（额定步数不是整数、大抖动）会有周期顿挫，见2.1末段。
- 若渲染频率高于物理频率（120Hz显示或节能降低演算频率），可选在最近两份快照间按顶点直线插值，落后一个物理帧。直弦插值可能切进另一物体，重叠量级目前未知，可能达到亚毫米。决策275的「直弦切进角点1.0至3.8µm」是接受检查里单个1/240s段（及其拆分）内的量，不能搬到帧间：渲染插值跨两份物理快照，60Hz物理下跨4段，节能档跨得更多；直弦偏离大约随扫过弧长的平方增长。例如一个边界点在一帧内绕过窗口外切折线的圆角（半径约为窗口圆角半径，数毫米）转过90°时，直弦最多切进约r(1-cos45°)≈0.3r，即亚毫米，按1pt约0.1至0.2mm约为数pt；球旋转时球与球之间也会出现类似情形。（原稿把3.8µm换算成「0.02像素」，按同一换算应是约0.02至0.04pt，也不是像素。）启用插值前要先做离屏实测：窗口快速扫过贴角的球、两球贴着旋转，统计插值帧中跨物体的最小有符号间隙；若出现可见交叠，再定修正方案，候选为只插值非接触顶点而接触顶点取较新快照、或插值后对窗口做外投影（4.5），不做实测就不定。
- 不跨离散事件插值：换层、出生、移除、F4重建、延迟加入开始或结束的那一帧直接取新快照；不外推。
- `idle`档物理5Hz时不插值（插值会带来200ms滞后）。
- 建议2.0先不实现插值，靠2.1的容差取整保证默认设置下不顿挫；若需求方要求非整数额定步数的设置（例如时间速度30%、`physicsHz`=50）也不顿挫，或开发包目检看出顿挫，就改用按余量α=A/h的插值（2.1方案b），此时上面的离屏重叠实测是前置门，不做实测不启用。这不影响物理契约。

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
|「拖移过程中允许气球旋转」「抓取时允许气球自转」（新增）|Q62：「拖移过程中允许气球旋转」对应移动输入，「抓取时允许气球自转」对应抓取输入；设置为允许（默认）时不生成朝向保持势，设置为不允许时生成朝向保持势；两项默认都是允许|新增两个勾选框，`AppSettings`、`PhysicsSettings`、持久化键、`balloonctl settings`同时加（开发指引10.4）；8.4第4条分别钉住两种极性|
|边界迎风阻力|BFD的λ=1、κ_t=0.02与低速粘性阻尼是内核常量，不设用户项（Q59至Q61按建议默认）|无|
|充放气、漏气、自动充气、过充、气体类型、环境三项、时间速度、过渡时长、最大气球数、边界模式、退避各项、最大挤压量、尺寸倍率、球皮拉伸性质|按第三阶段I节各自进入模型|不变|
|`PhysicsSettings.gasFlowConductanceScale`（气室间导流倍率，只在`PhysicsWorld`第1105、1148行传给`MeshInstantiation.makeBalloon`与`GasNetwork`）|Q63去掉多气室气体网络，没有腔间导流，无作用|从`PhysicsSettings`删除；它没有界面项，也不在`AppSettings`与`SettingsStore`映射中（审查第二轮grep核对），只需删字段与两处调用（后者随legacy删除）|
|「单帧位移上限」（`maxFrameDisplacementMM`）|2.x没有位移夹取|从界面、`AppSettings`与映射中删除（10.4第10条）；`AppSettings`按键容缺解码，旧配置文件里的键被忽略，不需要兼容层|
|按压与拉扯组（力度、加力倍率、受力面宽度、斜坡、最大内陷比例、手势风格）|`surfaceForce*`后置|10.4第7条裁决前隐藏该组；`surfaceForceHandMass`、`surfaceForceBodyDamping`、`surfaceForceDamping`、`surfaceForceMaxSpeed`、`retreatMaxSpeed`、`maxContactTransportPerFrame`从`PhysicsSettings`删除|
|诊断|产品构造World用`WorldDiagnostics.none`，账本、收敛后能量、线性残差与段状态全关（决策278证明关闭时状态逐位相同）|不设用户开关；`balloonctl`只报告失败计数、成本与冻结现场|
|内核调参量|`PhysicsWorld.membraneIterations`等1.x静态量随legacy删除|`AppDelegate`与`balloonbench`里的调参代码删除|

## 6 资产管线

- SSF三态生成器：现为Python（`candidate-tri-state-reference-ssf-2026-09-23/scripts/ssf_generator.py`与`ssf_certifier.py`，边界元孔流`hole_bem.py`）；Swift移植轨（`claude/v2-ssf-swift-2026-09-24`）并行进行。移植完成后放进`BalloonMeshKit`，`balloonc`默认调用它生成三态，认证器C1至C10在`BalloonKernel`的实际回放路径上检查（依赖1.1的依赖方向）。决策274的两项产品移植修正在此落地：多孔时ρ_tube的f取全部孔的总份额；κ按净面积修正后的s_m重算。
- 资产格式`balloonmesh/2`：保留环、边界与内部三角、UV、到边界距离、均值坐标权重（只作λ插值）、区域与窄处划分（Q63后不再是气室，供局部充盈分配与`regionShape`，具体字段以Q63设计为准）、气嘴与颈规格、未拉伸边长；三态关键帧改为同时给边界与内部点（SSF的流对材料内全部点积分，比按均值坐标重建更准）；删除65点`areaTables`（2.x用三态面积与Φ表，Φ表在注册时按P3-D1计算）。2.x运行时只读`balloonmesh/2`；1.x包自带旧格式资产，互不影响，不做双格式解码。
- 七个现有资产：两条路。其一，改用SSF默认三态重新生成（阶段A七资产C1至C10全过，有限阶段B generated动态孔比0.7115，孔形保持）；其二，保留legacy三态作为手动三态（阶段C七个legacy三态在手动模式全过，但treble与donut的legacy动态孔比约1.70，即max时孔变大，未满足「孔适度缩小」）。建议取其一并删除`KeyframeGenerator`，由需求方在开发包目检七形状三态（10.4第4条）。
- 用户导入SVG：需求原文把「用户导入标准态SVG、算法推出另两态」列为未来能力。2.0内的路径是`balloonc`命令行：SVG→SSF三态→`balloonmesh/2`→放进资源目录，App启动时加载；无结口装饰的SVG按Q56在最低点合成标准颈。App内导入需要把封闭枚举`BalloonShape`改为开放标识并加导入界面，属于新功能，是否进2.0范围待裁决（10.4第9条）。已知限制：两孔SVG（`syn-twohole`）在legacy关键帧路径报`areaTableNotMonotonic`，删除面积表后这一拒绝理由消失，但两孔的气室划分（Partitioner只用第一个孔驱动扇区划分）仍待验证。
- 程序化圆形回退：1.x未登记资产的形状退回程序化圆形；2.x需要三角材料与三态，建议删除回退，App总是随包带七个资产，测试从`Resources/meshes`读夹具。

## 7 性能与线程

### 7.1 线程模型（不变）

主线程（AppKit、菜单、设置、`CADisplayLink`驱动的渲染提交）、窗口追踪线程（`ObstacleSnapshot`）、物理线程（唯一写世界的线程，`AppDelegate.startPhysicsThread`的循环：取命令与障碍物、窗口帧插值、`world.step`、在锁内交出快照、按档位等待）、IPC线程。2.x只替换`world.step`内部；快照多了内部顶点：七个资产的内部点与边界点之比为0.85至2.38（notes 82/96、round 228/96、donut 341/144），顶点拷贝量为1.x的约1.9至3.4倍，仍是值类型。`World`是值类型，`WorldPatternCache`是World持有的非线程安全缓存，只在物理线程用。

### 7.2 成本、预算与接口

- 现状（决策278，portable、与其它轨并发，每1/120s即2个子步的帧中位）：1只round 4.2ms，2只10.9ms，两球相撞11.2ms，5只48.1ms（p99 141ms）。产品60Hz下每帧4个子步，单球约8.4ms/16.7ms，约半个核；架构文档第9节的旧预算（20只≤3%单核）对2.x不再成立，需要新预算（10.4第2条）。成本讨论不能只看默认20只：Q33确认用户可把最大气球数设到200只（`AppSettings`第780行钳在1至200），按决策278的增长，5只已约为60Hz帧预算的6倍，200只时即使慢动作下限0.25也远不够，所以上限本身是否为2.x收紧、以及超出预算后的行为（拒绝出生、提示或继续慢动作）要一并裁决。
- 核内确定性：同一命令、障碍物与`realElapsed`序列产生逐位相同的快照（10.1不变量）。因此任何按墙钟做的负载决策只能在App侧，通过改变喂给`step`的`realElapsed`实现，核内不读墙钟做决定。
- 分岛并行（N6）：N4之后各岛独立，可用`DispatchQueue.concurrentPerform`按岛并行求解，每个worker一份pattern缓存；N4步骤4的合并与冻结复核在一轮全部岛求解完成后按最小body下标的确定顺序串行做，结果按岛下标顺序提交；对密排的单个联合岛没有加速；门：1个与N个worker逐位相同。worker数经`PhysicsWorld.init`的可选参数给出（缺省1），不进设置界面。不改变行为，不需要合同。
- 负载调速（App侧）：物理线程按`stepDuration`的滑动均值估计负载，超预算时把`realElapsed`乘以r（r有下限，例如0.25），世界以慢动作运行，并交`PerformanceMonitor`的既有警报；这改变的是「世界时间与墙钟的比例」，不改变核内规则。代价是多球时整体变慢、抓取跟手变差。
- 岛休眠：对无输入、无外部几何变化、速度与残差低于阈值持续一段时间的岛跳过求解，有任何输入、接近或接触变化即唤醒。它会让极小的运动停下，属于行为改变，按编排者裁决10须先定合同。
- 结构性优化（扁平行存储、减少outer迭代等）由性能结构轨负责；其中减少outer迭代会改变数值，同样要合同。
- 本文定的接口只有：`init`的worker数参数、快照已有的`stepDuration`、App侧负载调速的位置，以及成本上限合同确定后`PhysicsSettings`里对应的字段。

### 7.3 卡顿后的帧长上限

1.x的物理线程把`elapsed`截在0.1s（`AppDelegate`第771行），再在`step`里乘时间速度、按dt=Δ/n切子步。2.x下一次卡顿后的下一帧会付出很大成本，容易形成恶性循环。建议2.x把喂给`step`的`realElapsed`上限降到1/30s（在乘时间速度之前），与2.1的定步长累加器一起：
- h始终是1/240s，任何档位与倍速都不放大h。
- 1倍速：每帧最多8步（1/30s÷h）；卡顿多出的时间丢弃，世界短暂慢动作而不追赶。
- 时间速度（Q14，最高10倍）：每帧目标步数为min(realElapsed,1/30)×倍率÷h，最多32步（Q14子步上限），超出部分丢弃，快照的`achievedTimeScale`报告有效倍率。60Hz下10倍速要40步，封顶后有效约8倍；卡顿帧（1/30s）下10倍速要80步，封顶后有效4倍。倍速越高成本越按比例上升，按决策278单球每步约2.1ms，32步约67ms，单球10倍速已无法实时，这是成本上限合同（10.4第2条）的一部分。
- 节能档：`idle`平常每次喂固定1/`physicsHz`（默认1/60s，即4步）的做法不变。`idle`每2秒有一次「2秒保险」（`AppDelegate`第816至822行，`PowerGovernor.quietCatchUpInterval`=2），喂真实`elapsed`，防止漏气一类缓慢过程被无限期搁置；1.x下它最多追0.1s，1/30s上限下只追1/30s。以5Hz的`idle`算，1.x每2秒世界推进约9×1/60+0.1≈0.25s，2.x约9×1/60+1/30≈0.18s，缓慢过程在`idle`下再慢约27%，但「不被无限期搁置」的原意仍成立。两个选项：接受只追1/30s（建议默认，`idle`下成本最低），或给保险这一次单独放宽到0.1s（24步，单球约50ms，多球按比例放大）；列入10.4第3条。`reduced`现为真实`elapsed`加子步封顶4（`AppDelegate`第816至834行，注释说明`reduced`不能像`idle`那样慢动作）。在固定h下，`reduced`档物理频率低于60Hz时，封顶4步只推进1/60s，世界会变成慢动作，与其既有意图冲突；若去掉封顶，则每次调用的步数随频率降低而增加，每模拟秒的内核成本不变，节能只来自调用次数与渲染。两者都改变1.x节能档的行为，列入10.4第3条裁决；在此之前不采用「放大h」的第三种做法。
- 节能档只允许减少调用次数或丢时间，不改变h。

## 8 测试与回归计划

### 8.1 data门移植为XCTest

新测试target `BalloonKernelTests`（`@testable import BalloonKernel`）：

|data门|移植|
|---|---|
|PortableCholeskyTests P1至P12|全部移植，另加两进程逐位相同（测试内起两次独立求解比哈希，跨进程由脚本跑）|
|KernelTests 59项|只移植World路径用到的部分（材料、阻力、材料耗散、自接触势垒、CCD、有限差分导数门等）；只测XPBD `step`与`.localCells`的项随I8删除，数目以I0b时核对为准|
|WorldTests（W1至W51、G1至G9及后续各批新增）|全部移植，除W2（与旧实现对照）与依赖对照开关的逐位对照门，后者在删开关时一并删除|
|P3ContactMathTests 12项、P3GasMediumTests 37项|全部移植|
|动态短门|选一组产品冒烟门：两球相撞分离、直墙推球、窗口角点压球、三态周期、抓取跟随与甩出、贴墙保持；判据取各证据README（0交叉0反向、分离、跟随误差上界），放在`BALLOON_SLOW_TESTS`慢门里|

数值门在debug（-Onone）下很慢。`swift test -c release`配合`@testable import`在本机工具链可用（审查时在`$TMPDIR`最小包实测「Executed 1 test, with 0 failures」），所以重数值门可以放release配置跑；剩下的只是时长问题：I8实测全部数值门在release下的用时，超出快门预算的归入慢门，由`scripts/dev/test_fast.sh --slow`在出包前跑（10.4另列测试时长预算）。

### 8.2 红控

红控保留在data，形式仍是对源码的补丁（`red-R*.diff`）；2.0合入前内核文件不移动，补丁路径不变，2.0合入`git mv`时一次改指Sources路径。I8移植完成后做一次「补丁回放」：逐个把红控补丁打到内核源码副本上跑对应的XCTest，要求全部变红，结果记入移植README。此后按开发指引2.4不在每次提交重跑，只在某个门本身改动时重跑其红控。

### 8.3 1.x测试的处置

现有测试数（按`func test`计）：BalloonCoreTests 237项、BalloonMeshKitTests 12项、BalloonSpaceTests 514项。

|类别|文件|处置|
|---|---|---|
|与内核无关，保留|`GasRegistryTests`、`HitTestTests`、`LatexPropertiesTests`、`OverlayPlacementTests`、`RenderMeshTests`、`WindowFrameInterpolationTests`、`DeflatedSilhouetteAliasingTests`（量具部分）|随出生路径改动小修，判据不变|
|拆开处理|`MeshKitTests`（6项）|夹具`roundInput`、`dumbbellInput`、`annulusInput`用`ShapeBuilders`，辅助`edgeCoverage`调`KeyframeGenerator.makeBalloon`，两者都随1.3删除或移出编译，所以不能原样保留。`testRoundPartition`、`testDumbbellPartitionFindsNeck`保留判据，夹具改为测试文件内自带的圆与哑铃构造，`edgeCoverage`改为只从`RegionPlan`数边归属；`testAnnulusSectors`保留划分部分，删去`makeBalloon`与气体连接断言（环形扇区相邻关系改由`plan.chambers[].adjacentChambers`断言）；`testTriangulationCoversPolygonAndMeanValueCoordinatesReproducePoints`保留（只换夹具）；`testRoundKeyframesAndAreaTables`测的是要删除的关键帧生成与面积表，删除；`testAssetRoundTripAndHoverStability`改写为`balloonmesh/2`往返加经`PhysicsWorld`门面的2.x悬停静置|
|行为语义保留，经门面改写|`WorldTests`（确定性与命令语义）、`GrabAnchorTests`（B）、`AttachmentTests`（G）、`ContactTests`（不穿透、层级不互碰）、`SubstepCapTests`（子步切分与`maxSubsteps`）、`RetreatTests`、`RetreatRestoreTests`、`RetreatFlickerHysteresisTests`、`CoveredScreenTests`、`WindowCrowdingUnionTests`、`SpawnFitTests`（H、C与出生）、`LiquidCommandTests`、`HydrostaticsTests`、`WaterGrabTests`（按Q58第7条的保留范围）、`AssetRuntimeTests`、`WorldMeshTests`、`PatternUVStabilityTests`|按2.x语义重写判据；依据开发指引2.4的持续授权，区分未撤销的产品正向需求与旧实现数字，每条写明依据|
|按决策235改写|`ReferenceExperimentTests`（A到E）|按各试验的物理含义与适当容差用2.x重做：A压力曲线对P3-D1的Φ映射，B改为局部先充的物理含义：从注入点（气嘴或光标）起，注入点附近区域先鼓起、饱满后再越过窄处，对P3-D2局部充盈分配（Q63，判据以其设计文档为准），C挤压面积比与不穿透，D低气压过渡不发散，E过渡后的顶点速度|
|1.x机制专属，删除|`CollapseResistanceTests`、`DeflatedGrabTests`、`DeflatedIdleStabilityTests`、`DragBrakeOrientationTests`、`RotationInvariantWidthReportTests`、`EarCaptureTests`、`FoldThroughTests`、`FrameDisplacementCapTests`、`ImplicitSolverTests`、`NeckRootStretchTests`、`NozzleSqueezeTests`、`SqueezeReleaseThresholdTests`、`SurfaceForceTests`、`LiquidOutflowTests`（E2定后重写）、`LegacyPhysicsWorldTests`、`ShapeBuilderTests`、`GasNetworkTests`（Q63去掉多气室气体网络，腔间传质与喉道导流不再存在）|所测机制（刹车、位移夹取、深重叠分离、耳朵捕获修正、腔间传质等）在2.x不移植；「按局部阻力先后鼓起」的正向要求（需求4.2.1）改由P3-D2局部充盈分配的门与改写后的ReferenceExperiment B承担；其中仍然有效的正向要求（放气态可拖、静置衰减、耳朵不吸住）由8.1动态门与8.5目检承担；删除的测试移到`__deprecated/legacy-1x-core/Tests/`|
|App测试中直接用legacy类型的用例|`ContextMenuTests`第376行附近的用例直接构造`RetreatStateMachine()`（`RetreatStateMachine.swift`随1.3移出编译）|改为调用`RetreatController`的同义纯函数（1.2），判据不变；与I1的legacy删除同一提交，否则BalloonSpaceTests编译失败|
|App测试，照常跑|其余BalloonSpaceTests（约500项），含直接构造`PhysicsWorld`的`PersistenceAndIPCTests`、`CustomGasTests`、`ConnectionRestorationTests`、`MultiDisplayTests`、`StartupDisplayScaleTests`、`OverlayEditorTests`、`EDRHighlightTests`、`OutlineAndSilhouetteAliasingInvestigationTests`、`WindowLightSamplerTests`|作为回归网；编码了1.x轨迹数字的断言按2.4授权改判据并留记录|

审查第二轮按被删类型名（`RetreatStateMachine`、`SoftBalloon`、`GasNetwork`、`ContactSolver`、`KeyframeGenerator`、`LegacyPhysicsWorld`、`debugBody`、`ShapeBuilders`、`MeshInstantiation`）对`Tests/`三个目标grep：BalloonCoreTests与BalloonMeshKitTests中命中的文件都已在上表的改写、拆开或删除类里；BalloonSpaceTests只有`ContextMenuTests`一处真实引用（上表单列），`FullscreenCornerAreaTests`只在报告字符串里提到`ContactSolver`，不影响编译。I1删除前按同一清单再grep一次。

### 8.4 受影响产品路径的回归清单

1. 启动与资产加载：`registerMesh`、七形状出生、尺寸倍率、启动随机类型与颜色。
2. 物理线程与节能：`full`、`reduced`、`idle`、`frozen`四档，`maxSubsteps`，静止判据读快照（`PowerGovernorTests`、`PowerRuntimeControllerTests`、`QuietMotionDetectorTests`、`QuietWakeLatchTests`）。
3. 命中测试、右键菜单启用状态、框选（`InputRouterTests`、`ContextMenuTests`、`HitTestTests`）。
4. 抓取、拖动、右键抓取在菜单关闭时释放、Q62两项开关：每项分别钉住两种极性，设置为允许时World里没有朝向保持势（输入项计数为0）且球可转，设置为不允许时有朝向保持势且朝向变化有界。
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
|BEHAVIOR第5行，Q58第4、5条，Q63|notes一侧气嘴从未充气充到极限，再放气；打开「在光标位置充气」，在bunny耳朵或notes右侧圆形处充气|注入点附近先鼓起，饱满后越过窄处；光标处充气时该部位先单独鼓起；喷流沿气嘴方向，来源球有反向推力，被喷球受力有界|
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
|第3节|密排、窗口快速扫过密排、甩向屏幕角；甩出的球撞向一只卡住的球|有没有看得见的「冻住」或重建跳变；接近卡住球的球是否照常被挡住而不跟着停住|
|2.1末段|匀速拖动一只球横穿屏幕、甩出，再在时间速度30%与`physicsHz`=50下重复|有无周期性顿挫；默认设置下应没有|
|第7节|逐步加到默认最大20只，再按10.4第2条裁决后的上限试更多只|成本上限合同下的观感（慢动作、跟手）与超出预算后的行为|

## 9 Windows移植边界

- 已满足：`BalloonKernel`与`BalloonCore`只import Foundation；稀疏分解已由可移植Cholesky替代（决策276），不用线程与fma；热路径里的`Dictionary`遍历只剩与顺序无关的累加（见本节第4条）；随机数全部来自注入的`RandomSource`。
- I0b时去除：data `Kernel.swift`与`World.swift`的`import Accelerate`、`import Darwin`（`clock()`与`clock_t`只用于CPU计时诊断）、`ProcessInfo`环境变量选后端。
- 仍依赖平台的部分：`PhysicsWorld.step`的`DispatchTime`（Windows上由swift-corelibs-libdispatch提供）；超越函数（`sin`、`cos`、`acos`、`exp`、`log`、`pow`）来自各平台libm，结果可能差1ulp，所以逐位确定只在同一平台同一二进制上成立，跨平台只能要求统计等价（决策276已注明跨CPU架构与Windows的逐位一致未测）。若将来要求跨平台逐位，需要自带确定性数学函数，这是另一项工作。
- Swift的`Dictionary`与`Set`按进程随机种子哈希，遍历顺序每次启动不同：I0b时逐处核对热路径没有「按字典遍历顺序累加浮点」的写法（决策278已从pattern构建中去掉，World里剩下的按DOF键累加，例如`World.swift`第1415行`for (dof, value) in contact.gradient { total.gradient[dof] += value }`，是逐键加到另一个字典，每个键在一次遍历里只加一次，结果与遍历顺序无关），并以两进程逐位相同门钉住。
- `BalloonMeshKit`只import Foundation；`balloonc`的预览PNG用CoreGraphics、ImageIO与CoreText，工具只在macOS上跑，移植时换成纯Swift的PNG写出或跳过预览；SSF生成器的Swift移植应保持只依赖Foundation。
- `balloonctl`的Unix域套接字在Windows 10 1803以后可用，但默认路径`~/Library/Application Support`要换；BalloonSpace全部（AppKit、Metal、CoreGraphics窗口列表、辅助功能事件、ScreenCaptureKit、ServiceManagement、Carbon快捷键、IOKit电源、UserNotifications）按架构文档第11节重写，不在本文范围。

## 10 分批实施、估计、风险与待登记需求空白

### 10.1 批次

|批|内容|依赖|估计|
|---|---|---|---|
|I0a|在整合分支建`BalloonKernel`库target（`path:`指向data，`sources:`先只列`PortableSparseCholesky.swift`，不移动文件）与`BalloonKernelTests`骨架，移植P1至P12与两进程确定性门|编排者确认整合分支口径（1.4）；性能结构轨若改该文件，XCTest以其合入后的版本为准|2至3小时|
|I0b|内核就地产品化（1.5）：data里去Accelerate、Darwin与后端选择，加`package`与data脚本的`-package-name`，portable逐行对照，全量红控一次；整合分支`sources:`补全|在飞四轨合入|4至6小时（全量约30分钟交编排者）|
|I1|`PhysicsWorld`门面核心：`registerMesh`与适配器、`addBalloon`与出生规则、`removeBalloon`、`step`翻译（含2.1容差取整、`achievedTimeScale`与`worldAdvanceCV`及其离屏门）、快照构建（2.2中I1各项）、抓取与移动接线、设置映射骨架|I0b、I2a|9至11小时|
|I2a|N1运行期增删球与空世界、N2窗口流式关键帧、移除与不连续（2.1所列四类触发源与标志传递），各带数学门与红控|I0b|6至8小时|
|I2b|N3显示器半平面墙与五种边界模式|I2a|5至7小时|
|I2c|N4分岛独立提交（含以冻结岛为静态几何的复核）、N7不可行证书输出与第3节失败策略（F1至F4、冻结现场环形缓冲、`balloonctl`导出）|I2a，第3.5节裁决|7至10小时|
|I3|第三阶段各批合入后的门面接线（A、C1、C2、D1、D2局部充盈分配、D3、E1、E2、F、G、H）|各批合入|每批1至2小时|
|I4|渲染：内部顶点、放气态平滑、外投影翻折检查、离屏预览改从2.x出图|I1|5至7小时|
|I5|设置：删无效项、加Q62两项、按压组处置、诊断关闭|I1，10.4第7、10条|3至4小时|
|I6|存档恢复与IPC：`restoreBalloon`、连接恢复、`metrics`与失败现场导出|I1、P3-D1、P3-C1|3至4小时|
|I7|资产：SSF Swift生成器与认证器进`BalloonMeshKit`与`balloonc`，`balloonmesh/2`，七资产重新生成，删`KeyframeGenerator`|SSF Swift轨，10.4第4条|5至8小时|
|I8|测试：8.1移植、8.2补丁回放、8.3处置、删对照开关|I1至I7|10至14小时|
|I9|性能：分岛并行、App侧负载调速、`balloonbench`重写、产品规模基准|性能结构轨，10.4第2条|6至10小时|
|I10|整合分支出开发包，8.4回归全量，8.5目检清单交需求方|全部|2至3小时加需求方目检|

合计约78至117小时（按各行下限与上限相加，I3按11批、每批1至2小时计），不含第三阶段剩余批次。第三阶段剩余批次中，P3-D2按Q63已由多气室改为单腔局部充盈分配（设计另写，在飞），J节原来的8小时不再适用，工时待该设计给出；其余批次（C2 3、D3 4、E1 4、E2 5、F 4至5、G 6至7、H 7、I 5至6）按J节合计约38至41小时；J节自注「仍可能偏乐观」，本文按约1.2至1.3倍上浮为46至53小时作计划余量，另加D2待定，上浮系数是本文的判断，没有实测依据。I1依赖I2a（I2a只依赖I0b），建议同一轨先做I2a再做I1。

### 10.2 现在就能并行或提早开始的步骤

以下各项都不改data的`Kernel.swift`、`World.swift`与`PortableSparseCholesky.swift`，也不移动任何被在飞轨脚本引用的文件。data里至少18个在用的`run-*.sh`或README（其中有在飞的`boundary-drag-b1-2026-09-24/run-bfd-b1.sh`与`perf-opt-2026-09-24`的脚本）和13个红控diff按data路径引用`PortableSparseCholesky.swift`，所以原稿「先把它移交到Sources」会让在飞各轨合入或改基点后脚本失效，已撤回（1.4）。

立即可以开始：

1. 产品版资产适配器：在data目录以新文件写`KernelAssetAdapter`的原型（读`balloonmesh/1.1`与SSF生成副本，给出`ReferenceShape`、初态、质量、阻力系数与`weightRatio`），门：七资产三态下与`probe/AssetAdapter.swift`及第二阶段质量表逐位相同；它属于`BalloonCore`的产品代码，I1时由整合分支复制进`Sources/BalloonCore/`并删去data原型。约2至3小时。
2. 产品规模成本基线：用`perf-opt-2026-09-24/ProfileMain.swift`的场景写法加「20只在13.6英寸等效区域密排」与「5只加一个快速移动窗口」两个场景，只读World，每个场景数秒模拟时长，先估算再跑（按每帧约0.2s估，3s模拟约72s）。需要串行机时：四条在飞轨同时在跑编译与动态，并发下计时会受干扰（决策278已注明「与其它轨并发」），要在其它重计算空闲时单独跑，或把结果标为并发计时、只作量级。适用范围：没有摩擦、层级与气体，结论只能外推到「接触与材料部分的成本」，合入这些批次后要复测。结果交性能结构轨作目标。约1小时。
3. 产品场景失败频率普查：同样只读World，跑随机出生、窗口快速扫过、甩向角落、存档式交叠初态（初态交叠在N1之前只能构造为合法初态）各若干秒，统计拆分深度与失败原因分布，为第3节的K、加深层数与每帧上限提供依据。同样需要串行机时（拆分深度不受计时影响，但总用时估计受影响），且没有摩擦、层级与气体，摩擦与延迟加入会改变失败分布，结论只限所测版本。单场景预计不超过20分钟，超过则交编排者。约2小时。
4. 整合分支处置清单草稿：先在本设计分支或data目录写本文8.3的处置清单与`__deprecated/legacy-1x-core/`的README草稿，不删代码（删除与I1同批，否则分支不可编译）。约1小时。
5. SSF Swift轨与本文第6节对齐`balloonmesh/2`字段（尤其三态内部点与去掉面积表），避免移植完成后再改格式。只需在该轨派工提示中补一句。

需确认后才能开始：

6. I0a：在整合分支（基点为当前main即可，因为不移动文件）用指向data的target把`PortableSparseCholesky.swift`编进`BalloonKernel`，移植P1至P12为XCTest。前提是编排者确认1.4的整合分支口径；若需求方对10.4第11条裁决为允许移进main的Sources，则改为与I0b一起移交。只写XCTest移植草稿（不建target）则不需确认，可以归入立即开始。
7. 建整合分支本身：原稿写「基点为I0b之后的main」，与「现在就能开始」矛盾，已改。按1.4方案整合分支可以从当前main建，但它长期存在、要定期合main，建不建、何时建由编排者定。

I2a、I2b、I2c都改`World.swift`，是在飞四轨的热点文件，建议等I0b后在data上按批做（不移动文件），不与在飞轨并行。

### 10.3 风险

- 多球成本（阻塞级）：单球已占半个核，默认上限20只时差距约一个数量级以上；若性能结构轨与分岛并行达不到，只能靠成本上限合同改变产品行为。
- 失败频率未知：data门只覆盖策划夹具；产品场景下若失败频繁，第3节的冻结与重建会变成可见问题。10.2第3项先量。
- 就地产品化时机：在飞轨一旦拖延，I0b与其后全部I批顺延；若强行在在飞期间做I0b，各轨要改基点重放。
- 版本线定案：若需求方对10.4第11条裁决为不允许整合分支编译data里的文件，还要另定方案（例如整合分支上复制一份并由合并agent逐批同步），代价是出现两份源码。
- 1.x补丁不移植带来的新现象：速度帽、位移夹取、深重叠整体分离、出窗漂移、抓力分摊等在2.x都不存在（第三阶段0.2），它们当年掩盖的情形会以新的形式出现，只能在8.4与8.5里发现。
- 资产切换：七形状改用SSF三态后外观整体变化，需求方目检可能要求回到部分legacy三态。
- 渲染：物理内部粒子加外投影可能翻折细三角（4.5）。
- 测试时长：数值门在debug下可能使`test_fast.sh`明显变慢。
- 跨平台逐位确定不可得（第9节），任何以逐位哈希判的门只能在同平台成立。

### 10.4 待登记需求空白

以下建议由编排者按开发指引2.1登记为新的Q条目（编号接main上当时最后一条之后；本轮修订时main最后一条是Q63，所以从Q64起，登记时若别的轨已占用则顺延），按建议默认继续。

1. 产品整步失败的处理（细化Q58第12条）。问题：data失败即停，产品不能停。影响：极端情形下失败的岛（密排时是整堆球）是否会瞬间停住、某只球是否形状跳变，以及兜底后物体可见交叠（窗口穿过被冻结的球）的程度。建议默认：第3.4节组合，K=24（0.1s）且按F4点名规则每段最多重建一只，加深到6层、每帧额外段数上限64，「无解让位」严格按Q58第10条原文条件，兜底后的交叠只延迟到合法为止（3.5第5条），只记日志与诊断计数、不提示用户。
2. 多球成本上限与实时预算。问题：2.x单球约半个核，架构文档旧预算（20只≤3%单核）不可达，成本上限会改变行为（编排者裁决10）。影响：多球时是慢动作、休眠还是限制数量。建议默认：分岛并行与结构优化先做；仍超预算时App侧负载调速（下限0.25倍速）并交性能警报；不做岛休眠，最大气球数默认值暂不改，等性能结构轨结果再报需求方。同一条里还要裁：用户可设的最大气球数上限（Q33确认的200只，`AppSettings`钳在1至200）在2.x是否下调，以及超出预算后的行为（拒绝出生、提示，或继续慢动作到下限之后再怎样）；200只在2.x下即使慢动作0.25倍也远超预算（7.2）。
3. 卡顿后的帧长上限、时间速度与节能档。问题：1.x每帧最多追赶0.1s，并以dt=Δ/n切子步，2.x若照搬会放大卡顿，并让h随帧长变化、大于1/240s（违反Q33「物理固定240 Hz子步」，也超出data证据的步长范围）。影响：卡顿后世界是追赶还是短暂慢动作；高倍速下的有效倍率；`reduced`节能档在固定h下是变成慢动作（保留封顶4步）还是不再省内核成本（去掉封顶）。建议默认：定步长累加器，h固定1/240s；喂入时长上限1/30s，多余时间丢弃；倍速下子步上限32（Q14），超出丢弃并显示有效倍率；`reduced`档去掉4步封顶、只靠减少调用次数节能（保持「不慢动作」的既有意图），待性能结构轨结果再看是否要改；若需求方要求可变h，须先补h敏感性门（接触势垒、隐式Euler耗散与恢复系数都依赖h，决策275）。同一条还要裁两点：（i）步数取整与顿挫（2.1末段）：默认容差取整（τ=0.5、ρ=0.1），世界时间相对墙钟有至多ρ的小伸缩并显示在`achievedTimeScale`里，额定步数不是整数且离整数较远的设置（例如时间速度30%）仍有步数交替；若要求这类设置也不顿挫，改用按余量的渲染插值，前提是4.2的离屏重叠实测通过。（ii）`idle`的2秒保险（7.3）：默认接受在1/30s上限下只追1/30s，缓慢过程在`idle`下约再慢27%；备选是保险这一次单独放宽到0.1s。
4. 七个现有资产的三态来源。问题：legacy三态在treble、donut上max时孔变大（动态孔比约1.70），SSF默认三态孔适度缩小但整体外观会变。影响：七形状三态观感。建议默认：全部改用SSF默认三态并删除legacy关键帧生成器，需求方目检后可对个别形状改用手动三态。
5. 渲染内部顶点与窗口外投影。问题：2.x有物理内部粒子，1.x用均值坐标重建；外投影在2.x只剩掩盖一帧滞后的作用。影响：花纹拉伸方式、窗口压球时边缘的观感。建议默认：用物理内部粒子；保留外投影，若离屏检查出现渲染三角翻折则改为不投影。
6. 2.x开发包的命名。问题：开发指引2.6规定合入产品前不改`packaging/Info.plist`，2.5规定dev变体是不带版本号的一次性包，而需求方可能要保留多个2.x开发包对比。影响：开发包是否被覆盖。建议默认：整合分支上`Info.plist`改为2.0与递增build号，出`build/BalloonSpace-2.0.app`系列；若需求方要求合入前不占2.0，则改用`build/BalloonSpace-2.0-devN.app`手工命名。
7. 按压与拉扯在2.0中的去留。问题：`surfaceForce*`在2.x后置，第三阶段设计建议暂映射为cursorPull风格抓取。影响：Command加左键与Shift加Command的手势在2.0里做什么。建议默认：映射为抓取（与左键抓取相同的锚点），隐藏按压组设置，2.0之后重做按压。
8. 存档是否保存朝向。问题：2.x的球会旋转（Q62），1.x存档只存质心，恢复后一律竖直。影响：重启后球的朝向。建议默认：存档增加可选的朝向角字段（缺省0，旧存档照旧），恢复时按它旋转参考几何。
9. 用户导入SVG的2.0范围。问题：需求把导入列为未来能力；App内导入要求`BalloonShape`改为开放标识并新增界面。影响：2.0是否能在App里导入。建议默认：2.0只支持`balloonc`命令行导入与资源目录加载，App内导入另行立项。
10. 2.x无作用的设置项。问题：「单帧位移上限」、按压手势的阻尼、手质量、速度上限等在2.x没有对应，`PhysicsSettings.gasFlowConductanceScale`在Q63后也没有作用（无界面项）。影响：设置界面项目减少。建议默认：从界面、`AppSettings`、`PhysicsSettings`与映射中删除；`AppSettings`按键容缺解码，旧配置里的键被忽略。
11. 2.x内核源码在合入产品前能否进main的`Sources/`。问题：需求方2026-09-21版本线定案写明2.x「合入产品前留在data原型」（CLAUDE.md），开发指引2.6写明「在实验分支推进」；原稿方案要在在飞四轨合入后把内核`git mv`到main上新建的`Sources/BalloonKernel/`库target（不被产品target依赖），此后各批在那里开发，与该定案冲突。影响：内核在2.0前住在哪里、data脚本与红控diff何时改路径、整合分支是否编译data里的文件。建议默认：不移进main的`Sources/`；内核留在data原路径，整合分支的`Package.swift`用`path:`与`sources:`指向data（1.4，本机工具链已用最小包核对可行），2.0合入时才移到`Sources/BalloonKernel/`。需要确认的一点是「整合分支编译data里的文件」本身是否符合定案；若不允许，另一退路是在整合分支上才做移交并由合并agent逐批同步data的改动，代价是两份源码与同步风险。这一条涉及需求方已有定案，不按「建议默认继续」先行：裁决前不移动任何内核文件，原稿的「先移交到main的Sources」不开始；I0a最多按指向data的方式在整合分支上做，且要编排者确认（10.2第6项）。

12. 1.x与2.x差异的登记。问题：main已登记需求方定向（编排者裁决15）：2.x效果好则冻结1.x（只有严重bug例外），1.x与2.x的需求与行为差异集中记在`docs/v2-vs-v1-differences.md`（另一条轨在写，尚未合入main）。本文的删除项与行为变化是该文档的主要来源之一。影响：差异文档是否完整。建议默认：I1至I8各批合入整合分支时，把本文第5节删除的设置项（「单帧位移上限」、按压组的阻尼与速度上限、`gasFlowConductanceScale`等）、8.3删除的1.x机制（刹车、位移夹取、深重叠分离、耳朵捕获修正、腔间传质等）、第3节兜底的可见行为（冻结、重建、延迟中的可见交叠）、2.1的时间伸缩与节能档变化、第6节资产三态来源的变化，逐项登记进差异文档，各批README写「与1.x的差异」一节，由编排者合并时汇总（与裁决15同一做法）。这一条是执行既有定向，不需要新的需求方裁决，列在这里只为防止漏记。

另有四项只需编排者裁决、不涉及产品行为：产品测试的时长预算（重数值门放release配置还是慢门）；删除程序化圆形回退（未登记资产的形状不能出生）；删除`frameDisplacementClampCount`及其App侧引用；Space切换、显示器重排等单帧大跳位的不连续由App在系统通知处置位还是由门面按单帧位移阈值判定（2.1，I2a定）。

## 11 审查与修复

### 11.1 第一轮

2026-09-24独立审查与对抗核验确认14条问题（7条major、7条minor），第一轮逐条修订如下。修订仍只改本文，没有改代码；为核对I1、I6、I12(d)，在`$TMPDIR`建了最小Swift包与swiftc实验，其余核对是对源码与资产的grep与读数。

|编号|级别|问题|修订|
|---|---|---|---|
|I1|major|内核在2.0合入前移进main的`Sources/`，与「合入产品前留在data原型」定案冲突，却只列为编排者裁决|0节第2条、1.2、1.4、1.5改为「target指向data」：内核文件在2.0前不移动，整合分支的`Package.swift`用`path:`与`sources:`编译data里的内核文件，2.0合入时才`git mv`；最小包实测该写法可编译、可被依赖、可`@testable import`（未列入文件只报「unhandled」警告，需`exclude:`）。原方案与冲突写入10.4第11条交需求方，裁决前不移动任何内核文件；1.4方案D标为「否」；10.3加版本线定案风险；8.2红控路径改为2.0合入时一次改|
|I2|major|step翻译的h随帧长变化并可大于1/240s，违反Q33|2.1改为定步长累加器（h固定1/240s，余量带到下一帧，超出子步上限丢弃），pause清空累加器；2.2与1.3加有效倍率读数（Q14）；7.3重写，写清1/30s喂入上限在乘倍率之前、10倍速下的有效倍率与成本、`reduced`档在固定h下的两难；10.4第3条扩为「帧长上限、时间速度与节能档」，可变h需先补h敏感性门|
|I3|major|「分岛独立提交无行为风险」不成立|2.3 N4补全算法：预分组、按组seed与合并、按岛接受检查、冻结岛x0盒与成功岛路径盒的复核、合并级联上限（每段最多岛数减一次，最坏等于data现状），并给门与红控；写明密排时整堆是一个联合岛。3.2原则改为按岛；3.3 F0风险改为「需设计与门」，F2写明冻结整个岛，F4改为按失败事件点名的body计数、每段最多重建一只；3.5第1、2条同步；7.2并行写明复核串行、联合岛无加速|
|I4|major|「无解让位」被推广到所有`seedInfeasible`|3.4限定为Q58第10条原文条件（证书含窗口约束、最大挤压100、退避关闭），让位对象取证书中权重最大的（球，窗口）对；退避开启交H节，其余按F1至F4；列入3.5第5条|
|I5|major|插值重叠量级用错时间尺度，且把pt写成像素|4.2第2条改为「量级未知，可能亚毫米」，给出跨4段以上与弧长平方增长的理由、圆角绕行的约0.3r估计，更正单位（原数约0.02至0.04pt），并要求启用插值前做离屏实测、再定修正方案；保留「2.0先不实现插值」|
|I6|major|data harness缺`-package-name`时`package`声明编译失败|1.1写明实测报错与修法：引入`package`的同一提交给data全部`run-*.sh`加`-package-name BalloonSpace`，并同步开发指引与CLAUDE.md的标准编译命令；列出不用`package`的两个备选及不推荐的理由；1.5第2步与10.1 I0b同步|
|I7|major|「现在就能开始」里有两项现在不能开始|10.2重写：写明18个脚本或README与13个红控diff按data路径引用`PortableSparseCholesky.swift`（审查时复核为14个`.sh`、4个README、13个diff）；立即可开始的只留资产适配器、成本基线、失败普查、处置清单草稿与字段对齐，成本基线与失败普查注明需要串行机时与适用范围（无摩擦、层级与气体）；I0a与建整合分支移到「需确认后才能开始」，I0a不移动文件；10.1 I0a行同步|
|I8|minor|`MeshKitTests`被归为「保留」，实际依赖要删除的`KeyframeGenerator`等|8.3把`MeshKitTests`单列「拆开处理」，逐项写保留、换夹具、删除与改写|
|I9|minor|App侧对`PhysicsWorld`静态成员的依赖没有列全|1.3加「静态成员去留」表：`crushReleaseMaxOverlap`并入`RetreatController`，`liquidSurfacesEnabled`按Q58第7条保留为实例属性或删除，`spawnPosition`注释改指，`membrane*`与`implicitMaxStride`删除，其余1.x机制量随legacy删除前再grep|
|I10|minor|工时合计与分项不一致，依赖描述矛盾|10.1末段改为约76至114小时；第三阶段剩余批次写J节合计46至49小时，按1.2至1.3倍上浮为55至65小时并注明上浮是判断；依赖改为「I1依赖I2a」|
|I11|minor|「已提交状态永远合法」与F3、F4矛盾；F3的可见穿透未列裁决点|3.2改为「已加入的对严格合法」，写明延迟中的对可能可见交叠；F3风险写明「窗口穿过球」；3.5加第5条「兜底后允许的可见交叠」；10.4第1条同步|
|I12|minor|若干细节与源码不符|(a)3.1补`infeasibleStart`；(b)7.1改为按七资产内部点与边界点之比0.85至2.38，拷贝量约1.9至3.4倍（本次按`Resources/meshes`读数复核）；(c)第9节第1条改为「热路径的字典遍历只剩与顺序无关的累加」，第4条引`World.swift`第1415行并说明为何顺序无关；(d)8.1注明release加`@testable`在本机工具链已确认可用，剩下只是时长|
|I13|minor|Q62设置项与朝向保持势的极性没写明|2.1与第5节写成「设置为允许（默认）时不生成朝向保持势；设置为不允许时生成」；8.4第4条分别钉住两种极性|
|I14|minor|多球成本只按默认20只讨论|0节「性能」一条、7.2写明Q33的200只上限与`AppSettings`钳位；10.4第2条加「上限是否下调、超出预算后的行为」；8.5第7节行同步|

需要裁决、本次不能替决定的：10.4第11条（内核源码能否在合入产品前进main的`Sources/`，以及整合分支编译data文件是否符合定案），属需求方；10.4第3条中`reduced`档在固定h下的取舍，属需求方；10.2第6、7项（I0a与建整合分支的时机），属编排者。

### 11.2 第二轮

同日第二轮独立审查与对抗核验又确认10条问题（3条major、7条minor）。本轮先把设计分支合到main `92be2c5`（无冲突，合入的是Q63、1.x冻结定向与进展记录），再逐条修订。仍只改本文；为I16在`$TMPDIR`用Python模拟了累加器，其余核对是对源码的grep与读数，没有编译或运行项目代码与测试。

|编号|级别|问题|修订|
|---|---|---|---|
|I15|major|没有反映main上的Q63（去掉多气室气体网络），10.4编号与Q63冲突|头注与0节写明合入`92be2c5`与Q63；2.1 `inflate`行改为单腔加局部充盈分配、注入点为气嘴或光标（沿用`inflatePlacement`、`deflatePlacement`）；2.2 `regionShape`改为按区域充盈比、窄处取两侧区域插值，`pressureDeltaPa`改为唯一共享腔压差；1.2、1.3、第6节的「气室划分」「气体网络」改为区域划分与局部充盈分配；第5节加删除`gasFlowConductanceScale`（只在`PhysicsSettings`与`PhysicsWorld`两处调用，无界面项）；8.3把`GasNetworkTests`移入删除类，ReferenceExperiment B改为局部先充；8.5第5行改为「注入点附近先鼓起，饱满后越过窄处」并加光标充气；10.1 I3标D2为局部充盈分配，第三阶段剩余批次去掉D2的8小时、重算为38至41小时、上浮后46至53小时，D2待定；10.4编号改为接main最后一条之后（本轮为Q64起），第10条加`gasFlowConductanceScale`|
|I16|major|定步长累加器加不插值会造成每帧3、4、5步跳动的周期顿挫，没有分析|2.1 `step`行改为容差取整（τ=0.5、ρ=0.1，差额记作小的时间伸缩、A清零）；2.1末段新增「定步长与顿挫」：成因、1.x为何没有、模拟表（纯floor与容差取整在σ=0.2、0.5、1ms，固定慢0.3%，50Hz，30%倍速下的步数分布、变异系数与实测倍率）、两种方案的适用范围与局限（非整数额定步数的交替只能靠插值），并加离屏门（`worldAdvanceCV`≤0.01，红控为纯floor）；2.2加`worldAdvanceCV`；0节与4.2同步，插值在需要时以4.2离屏实测为前置门；8.5加「匀速拖动时有无周期顿挫」；10.4第3条加（i）；10.1 I1工时加1小时。模拟没有在App里实测，物理线程真实抖动待I1测|
|I17|major|「无解让位」与F4依赖的不可行证书data World不输出，缺口清单没列|2.3新增N7（`seedProjection`不可行时返回支撑集与权重，范数为0的行单独标记，World映射回对并写进失败事件与冻结现场），给数学门与红控，归入I2c；3.4与3.3 F4写明证书缺失时退回`failingEvent`所涉的对或body；0节与1.2的缺口数改为七个；10.1 I2c工时改为7至10小时|
|I18|minor|`effectiveTimeScale`在1.x已存在且含义不同，本文说没有对应字段|2.1更正，2.1公式改用`settings.effectiveTimeScale`（设置值）；2.2保留现有`effectiveTimeScale`含义不变，实测比另起名`achievedTimeScale`；1.3、7.3同步|
|I19|minor|`factorizationFailed`与`nonFiniteState`不做加深拆分缺依据|3.4改为所有原因都先保留data的3层拆分，3层之后是否加深按10.2第3项普查的分原因成功率再定，普查前统一走F1；撤回原句并写明理由；3.3 F1风险一格去掉「更小h下条件数变差」，改为M/h²使Hessian更对角占优、但不保证能过|
|I20|minor|不连续与追赶的边界情形没有列全|2.1不连续行列全四类触发源（冻结档恢复、比例变化、用户暂停后恢复、Space切换等单帧大跳位），更正原稿把`pendingObstacleDiscontinuity`归到Space切换与显示器重排的错误，写明标志要传进`step`、给门与红控；`pause`行写明暂停期间窗口仍在推进、恢复时全部窗口移除再加入；7.3写明`idle`的2秒保险在1/30s上限下的行为与两个选项，列入10.4第3条（ii）；单帧大跳位的判定方式列为编排者裁决项；10.1 I2a同步|
|I21|minor|`ContextMenuTests`与`MeshPipeline`的`MeshInstantiation`扩展在legacy移出后编译失败|8.3单列`ContextMenuTests`中直接构造`RetreatStateMachine()`的用例，改到`RetreatController`并与legacy删除同批；1.3删除行加上`MeshPipeline.swift`第29行的扩展（`plan(from:)`全仓无调用）；8.3表后记录本轮对`Tests/`三个目标按被删类型名的grep结果，1.3静态成员表的再grep范围加上测试目标|
|I22|minor|`-package-name`的影响范围与可见性现状写得不准|1.1改为按「编译清单含`World.swift`或`PortableSparseCholesky.swift`」判定在用脚本（本轮数得22个，另有57个只编译`Kernel.swift`的归档脚本不改、在README注明），建议共用编译参数文件；删去CLAUDE.md与开发指引（两处都没有这条命令），改为派工模板；补写`Kernel.swift`已有44个`public`声明不变、只把World等`internal`成员改为`package`；1.5第2、4步同步，第4步写明`sources:`须同时列`P3ContactMath.swift`|
|I23|minor|冻结岛复核用合并重解，会把冻结传给正在接近的球|N4第4步改为把冻结岛作为本段静态外部几何、只重解成功岛，仍失败才冻结该成功岛，并重写终止性论证；门加「运动球靠近冻结球」夹具与红控（改回合并重解后变红）；8.5第3节行加对应目检|
|I24|minor|没有反映main上「2.x效果好则冻结1.x、差异集中记录」的定向|0节与1.4方案C改为「1.x只接受严重bug修正，仍可在main出包」；10.4新增第12条：第5节删除的设置项、8.3删除的1.x机制、第3节兜底的可见行为、2.1的时间伸缩与节能档变化、第6节资产变化逐项登记进`docs/v2-vs-v1-differences.md`（执行既有定向，不需新裁决）|

另顺手更正：3.1与10.3把失败普查写成「10.2第4项」，实为第3项。

本轮需要裁决、不能替决定的：10.4第3条（i）步数取整还是插值与（ii）`idle`保险的上限，属需求方；单帧大跳位的不连续判定方式，属编排者；P3-D2局部充盈分配的工时与接线细节，待Q63设计文档。

## L 读取来源

`CLAUDE.md`；`PROJECT_STATUS.md`顶部；`docs/handoff/claude-v2-progress-2026-09-23.md`；`docs/handoff/claude-v2-next-stage-2026-09-23.md`；`docs/development-guide.md`§2、§3、§4.1决策270至279、§5至§11（含10.1至10.6）；`docs/technical-architecture.md`；`docs/handoff/v2-world-phase3-design-2026-09-23.md`0节、A.1至A.3、F.1至F.3、I至K节；`docs/handoff/v2-boundary-drag-design-2026-09-24.md`标题结构；`docs/requirements-open-questions.md`Q55至Q62；`data/investigations/rehaul-2026-09/BEHAVIOR-ACCEPTANCE.md`；`Sources/BalloonCore/`的`PhysicsWorld.swift`（实例、`step`与函数目录）、`WorldCommand.swift`、`WorldSnapshot.swift`、`PhysicsSettings.swift`、`Transition.swift`、`Obstacles.swift`、`BalloonMeshBuffers.swift`、`BalloonRenderMesh.swift`、`MeshAsset.swift`、`WindowFrameInterpolation.swift`的注释；`Sources/BalloonMeshKit/KeyframeGenerator.swift`的依赖；`Sources/BalloonSpace/`的`AppDelegate.swift`（物理线程循环、资产加载、帧回调）、`LayerManager.swift`（换层与提交顺序）、`WorldPersistence.swift`、`SettingsStore.swift`（物理设置映射）、`AppSettings.swift`（容缺解码）、`SettingsTabs.swift`（界面项）、`IPCCommands.swift`（命令名）；`Tests/`三个目标的测试文件清单与`func test`计数；data原型`Kernel.swift`、`World.swift`、`PortableSparseCholesky.swift`、`P3ContactMath.swift`、`P3GasMediumMath.swift`、`P3RetreatController.swift`的类型与函数目录及`World`的配置、输入调度、`advanceSegment`与`step`；`probe/AssetAdapter.swift`；`candidate-tri-state-reference-ssf-2026-09-23/README.md`；`phase3-p3b-grab-2026-09-24/math/run-math.sh`。另用一次性grep核对了data原型136个类型名与`BalloonCore`现有类型名没有重名，以及`Transition.swift`在产品其它target中无引用；初稿未运行任何编译或测试。审查修订时另读了`World.swift`的`solveSegment`与`WorldStopReason`、`AppDelegate`物理线程的节能档分支、`PhysicsWorld.step`的子步切分、`MeshKitTests.swift`与`Resources/meshes`七个资产的点数，并在`$TMPDIR`做了两个最小编译实验（swiftc的`-package-name`、SPM target指向子目录加`@testable`与`swift test -c release`），没有编译或运行项目本身的代码与测试。第二轮另读了main `92be2c5`上的Q63、`PROJECT_STATUS.md`的1.x冻结定向与进展记录编排者裁决15，`World.swift`的`SeedProjection`、`seedProjection`、`SeedOutcome`与`advancePiece`，`AppDelegate`的`pendingObstacleDiscontinuity`两处置位与`idle`分支，`WorldSnapshot.effectiveTimeScale`、`PhysicsSettings.effectiveTimeScale`与`gasFlowConductanceScale`，`ContextMenuTests`与`MeshPipeline.swift`，并按判定规则数了data的`.sh`。
