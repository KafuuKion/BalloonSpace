# BalloonBoard 开发指引与标准（交接版）

- 版本：v1.3，2026-09-14（P1第二批：本机`swift test`通过、软体`PhysicsWorld`与全部P1子项落地、4.1决策8到42、第10节接口契约v1.0冻结与10.2、10.3 API、11节命令更新）
- 读者：接手推进开发的任何agent或工程师。本文假定读者没有参与此前的任何对话。
- 权威来源顺序：需求原文 > 已确认口径清单 > 算法设计v1.3 > 技术架构v1.3 > 本文。本文与前四者冲突时以前者为准，并把冲突记进`PROJECT_STATUS.md`。
- 当前状态：口径Q1到Q35全部已确认，Q36、Q37按建议默认实现待确认；材料参数已按实测标定（算法文档附录E）。P1软体内核全部子项已在`Sources/BalloonCore/`落地并在Mac本机`swift test`通过（47项），参考对照A到E与Python逐位一致（`data/tests/p1-reference-comparison.md`），密排试验见`data/perf/`。Spike A原型改名`LegacyPhysicsWorld`保留为L4档与回归基准；App目标仍是Spike A，等P3接入。

## 1. 先读什么，按什么顺序

1. `PROJECT_STATUS.md`：当前阶段、已确认决策、后续入口。每次开工先读，收工必更新。
2. `PROJECT_MAP.md`：文件在哪。
3. `docs/requirements/BalloonBoard-requirements-v1.md`：需求原文，机械转换自Word，不要改写。
4. `docs/requirements-open-questions.md`：Q1到Q35与C1到C5的确认结论。需求原文与它冲突时以它为准（例如C3「后方」是笔误）。
5. `docs/physics-algorithm-design.md`：物理算法v1.3。第3节口径、5.3与5.4的约束定义、第6节试验数字、附录A符号表是实现时要逐字对照的部分。
6. `docs/technical-architecture.md`：模块、线程、设置到参数映射、资产格式、开发计划P0到P7。
7. `scripts/physics/xpbd_ring_experiment.py`：算法的最小可运行实现，是Swift实现的参考答案。文件头记录了v1到v5的演进与每次失败的原因。
8. `docs/reviews/physics-algorithm-review-2026-09-14.md`：独立审阅报告，理解「为什么是现在这样」时读。
9. `docs/macos26-feasibility.md`与`data/tests/`：平台可行性与Spike A实测。

## 2. 工作规范（来自需求方，必须遵守）

### 2.1 文档与留档

- 一切决策与项目最新状态落在md里。口头或对话中的决定不算落档。
- 过程文件按类别放子目录：`docs/`设计与说明、`data/`取得的数据与试验结果、`scripts/`脚本、`data/tests/`人工实测记录、`docs/reviews/`审阅报告。需要新类别可自行创建并写进`PROJECT_MAP.md`。
- 任何结论都要能回溯到原始数据和处理脚本。脚本生成的文件（如`data/physics/derived-defaults.md`）不要手改，改脚本重跑。
- 删除文件的方式是移动到项目根目录的`__deprecated/`子目录，不要真删。
- 每个阶段结束更新`PROJECT_STATUS.md`（当前阶段、本轮产出、结论、等待确认事项、后续入口）与`PROJECT_MAP.md`。
- 遇到需求空白或矛盾：在`docs/requirements-open-questions.md`新增编号条目，写清「问题、影响、建议默认」，按建议默认继续实现，不要停工等答复，也不要静默自定。
- 不要静默跳过设计文档规定的步骤；认为某步不必要时先在状态文件写明理由，征得需求方同意再调整。

### 2.2 中文排版

- 不使用破折号（「——」「—」「–」或用作破折号的「-」）。需要停顿或补充说明时用冒号、括号或拆句。
- 中文引号用「」。
- 中文与英文、中文与数字之间不加空格。结构性编号与标题之间的空格视为豁免（如「5.3 球皮模型」「Q19 标题」）。
- 负号用ASCII减号`-`，不用U+2212。
- 不手动折行；长段落、表格单元格内长文本保持单行，由编辑器自动换行。
- 文档中不得出现针对agent的对话指令原文（如「修复xx问题」「大白话解释」）。
- 代码注释与文档字符串可用中文，同样遵守上述约定；代码本身不受限。
- 需求方使用中、英、日三语；项目文档统一中文，可夹英文术语，不用日文。

### 2.3 源代码管理

- 本地Git仓库，默认分支`main`。按阶段或按可验证的完整改动提交，提交说明用中文一句话说明「做了什么、验证了什么」。
- 不push到任何远端，除非需求方明确要求。
- 生成产物（`build/`、`.build/`、`__pycache__/`）不入库，`.gitignore`已配置。
- 在不允许删除文件的沙箱里运行git（Cowork类环境）：提交能成功，但会留下`.git/index.lock`、`.git/HEAD.lock`与`.git/objects/*/tmp_obj_*`无法清理。处理办法：把它们`mv`到`.git/__stale/`，提交后用`git status`确认工作区干净，并在状态文件里提醒需求方在本机删除`.git/__stale/`。

## 3. 技术标准

### 3.1 语言与工程

- Swift 6，Swift Package（`Package.swift`已有）。目标：`BalloonCore`（纯Swift，无AppKit/Metal依赖）、`BalloonBoard`（AppKit应用）、后续新增`balloonc`（资产管线）与`balloonctl`（CLI）两个可执行目标。
- `BalloonCore`必须能在Linux或任何无GUI环境下`swift test`。这是它能被其他agent在沙箱里验证的前提，也是未来Windows移植的边界。
- 严格并发检查开启。物理世界只在物理线程写；跨线程只传值类型快照与命令。
- 单位一律SI（m、kg、s、Pa、mol）。屏幕坐标只在`BalloonBoard`目标里出现，进出`BalloonCore`时经`DisplayManager`换算。
- 变量与类型命名对照算法文档附录A符号表：`lambdaStd`、`areaEquilibrium`、`throatRegion`、`equilibriumPressure`等，不要自创同义词。
- 确定性：固定子步长；出生位置等随机数用可注入种子的生成器；同一输入序列必须得到同一轨迹，否则与Python参考的对照无法进行。

### 3.2 物理实现的硬性规则（违反任何一条都会重现试验中已经踩过的坑）

1. 约束顺序固定为：膜跨度与弯曲（决策79，在预测积分之后）→ 接触 → 腔面积 → 逐边均匀化 → 逐边上限 → 形状匹配 → 附着。接触不得放到最后（面积会被吃掉）；膜跨度与弯曲必须在接触之前（否则它会把接触的修正顶回去，窗口直接插进球皮几厘米）。优先级由此是「腔面积 > 接触 > 膜 > 形状匹配」。
2. 腔面积约束零柔度，目标是A_eq，不是A_free。A_eq由一维方程解出，区间上界含A_max。
3. 喉道区不记气体、不施加面积约束；它的拉伸目标由参考几何的lambda_at_pressure给出，不用当前多边形自相似缩放。
4. 管状区（喉道区）的有效深度用旋转体口径D = πA/ℓ_膜，不用等效球公式。
5. 逐边均匀化目标是平衡拉伸比λ_eq（腔：ℓ_now√(A_eq/A_now)/ℓ0；喉道区：lambda_at_pressure），不是当前周长的拉伸比。
6. 形状匹配簇 = 腔顶点 + 相邻喉道区全部顶点；质心与协方差质量加权；所有簇目标位移求出后减去整只气球的质量加权平均位移。β下限0.01。
7. 压差读数只用平衡压差n RT/V(A_eq) - p_env。当前面积代入气体定律的值只能出现在调试输出里。
8. 腔间流动用线性化隐式更新（或K×K隐式解），不用显式。
9. 大幅气量与环境设置变更必须经过过渡（设置项，默认与最低0.5 s）。单次充气按设置平滑（默认0.1 s）。
10. 附加质量计入顶点惯性质量；阻力隐式更新。缺任一条在水环境下都会发散。
11. 不要试图把非线性张力做成逐边距离约束，也不要做成腔级周长约束。两者的失败机理在算法文档5.4，不必重试。膜的局部刚度由决策79的多尺度跨度约束提供：目标来自目标形状而不是当前多边形，逐跨度Jacobi累加后欠松弛施加，各边刚度一致（不是各边割线刚度），因此不会重现那两种失败。
12. 渲染阶段对顶点做窗口矩形外投影、对λ_e做min(λ_e, λ_max)截断。这两步是必要的，不是可选美化。

### 3.3 测试标准

- 单元测试用XCTest，放`Tests/BalloonCoreTests/`。现有5项Spike A回归必须始终通过。
- 参考对照：把`data/physics/xpbd-experiment-results.json`与`data/physics/pressure-curve.csv`作为测试夹具复制到`Tests/BalloonCoreTests/Fixtures/`（保留来源说明），Swift实现按同一设置复现试验A到E，逐项对照：

| 试验 | 对照项 | 容差 |
|---|---|---|
| A | 28个充气点的平衡压差 vs `dP_analytic_Pa` | 相对0.5%（Python为0.12%；v1.3参数下标准状态4072 Pa） |
| A | 腔内边λ极差 | ≤1×10^-3 |
| B | 左腔达60%标准面积时刻、右腔达60%时刻 | 各±1.0 s；顺序必须为左 → 右 |
| B | 末态三区域平衡压差 | 两两相差≤1% |
| C | 面积最小比值 | ≥0.93（Python参考0.9425：挤到直径46%时气体被压缩约6%面积；旧值0.97对应v1.2前的参数，2026-09-14修正） |
| C | 最大穿墙 | ≤12 mm世界尺度 |
| C | 动能上限 | ≤1×10^-3 J |
| D | 四种过渡到低气压的末态边λ | ≤λ_max×1.01；顶点速度<0.1 m/s |
| E | 0.5 s过渡三种情形的最大顶点速度 | ≤1.5 m/s（Python参考：标准→极限0.00，1次充气→标准0.27，标准→未充气1.16） |

- 新增行为（附着、共享气嘴粒子、层级分组碰撞、出生位置）各写至少一个确定性单元测试。
- 每次改动物理代码后全部测试必须通过，并在`PROJECT_STATUS.md`记录测试时间与结果。

### 3.4 性能测量协议

- 构建：`swift build -c release`。
- 场景：20只、60只、200只标准气球，密排（全部出生在一块13.6英寸等效区域内）；每场景跑60 s。
- 指标：物理线程每帧耗时的中位数与99分位、峭壁数（>16.7 ms的帧数）、窗口追踪线程占用、GPU时间（P3之后）。
- 工具：Instruments Time Profiler与Points of Interest；数据以csv落`data/perf/`，结论写进算法文档7.1的表格并标注「实测」替换「估算」。
- 达不到预算时先启用架构文档7.2的L1到L3降级，再考虑改算法；改算法必须回到3.2的规则重新验证。

### 3.5 代码审查清单

- 是否改变了3.2的任一规则？改了就必须附试验证据。
- 新增设置项是否同时更新了架构文档第5节映射表与`SettingsStore`校验规则（全角转半角、非法输入回退）？
- 新增公共类型是否有文档注释写明单位？
- 是否有屏幕坐标泄漏进`BalloonCore`？
- 是否有随机数未经注入种子？
- 是否使用了私有API（CGS、SkyLight）？禁止。
- 提交前`swift test`是否全绿？

## 4. P1 详细任务分解：BalloonCore软体内核

目标：在无GUI环境下，用Swift复现Python试验A到E并通过3.3的容差；完成密排试验；保留Spike A回归。不做渲染、不做资产管线（P1用程序生成的圆与哑铃几何）。

| 编号 | 任务 | 交付物 | 验收 |
|---|---|---|---|
| P1.1 | 几何与数据结构：`Vector2`扩展、多边形面积与梯度、`BalloonBody`（顶点、边、L0、质量）、`Chamber`、`ThroatRegion`、簇定义、程序化生成圆与哑铃（含颈部细分，每侧≥3边，四角共享） | Swift源码 + 单元测试 | 哑铃三区域膜边数之和等于总边数；共享顶点集合正确 |
| P1.2 | 材料律与A_eq：`LatexLaw`（T(λ)、H(λ)、峰谷检测）、`SoftnessMapping`、`areaEquilibrium`（保护Newton，失败退二分，上界含A_max）、`lambdaAtPressure`、`equilibriumPressure` | 源码 + 测试 | 压力曲线与`pressure-curve.csv`逐点相对误差≤0.1%；A_eq在p_env=0时返回A_max以下 |
| P1.3 | 约束求解：接触（半平面与圆角矩形）、腔面积零柔度、均匀化到λ_eq、上限、重叠簇形状匹配（质量加权、去动量）、固定顺序子步循环 | 源码 + 试验A复现测试 | 3.3表A行 |
| P1.4 | 气体网络：物种记账、`GasNetwork`隐式流动、漏气、过充恢复、自动充气、喷射推力、`Transition`（气量与设置的线性过渡） | 源码 + 试验B、E复现测试 | 3.3表B、E行 |
| P1.5 | 外力：重力、浮力、附加质量、隐式阻力、液体静压（可先只做接口与单测）、广域横向吸引 | 源码 + 试验C、D复现测试 | 3.3表C、D行 |
| P1.6 | 迁移Spike A：退避状态机、扫掠碰撞、5项回归测试迁到新`World`，旧`PhysicsWorld`保留为L4档 | 源码 | 5项回归通过 |
| P1.7 | 附着与连接：抓住（框架局部锚）、贴住（不锁转动）、移动（整体平移）、橡皮筋、共享气嘴粒子、打结与自动解结 | 源码 + 单测 | 共享粒子质量守恒；解结在n<1%标准量时触发 |
| P1.8 | 气球间与自碰撞：按层级分组的空间网格、顶点对胶囊、摩擦映射 | 源码 + 单测 | 两球正碰动量守恒（阻尼关闭时）；不同层级不产生接触 |
| P1.9 | 密排试验：60只与200只在13.6英寸等效区域内持续互压60 s | `data/perf/`csv + 状态更新 | 无发散（边λ≤λ_max×1.2，动能有界）；耗时写入算法文档7.1 |
| P1.10 | 参考对照工具：从`xpbd-experiment-results.json`读取期望值的测试夹具与对照报告生成器 | 源码 + `data/tests/p1-reference-comparison.md` | 全部容差通过 |

P1完成定义：上表全部验收通过；`swift test`全绿；`PROJECT_STATUS.md`更新；算法文档第6节增加「Swift复现」一列；提交到Git。

### 4.1 P1进展与核心模块agent自行做出的决策（2026-09-14）

第一批（在线编译核验，对应P1.1、P1.2、P1.3求解器主体、P1.5的重力/浮力/附加质量/隐式阻力、P1.10对照工具）：

| 文件 | 内容 |
|---|---|
| `Sources/BalloonCore/PhysicsConstants.swift` | 常数与`GasSpecies`（摩尔质量、环境密度） |
| `Sources/BalloonCore/LatexLaw.swift` | `LatexLaw`（T(λ)、H(λ)、球压差、切线斜率）、`BalloonCalibration`（Q18实测标定）、`SoftnessMapping`（k(s)、β(s)、摩擦映射） |
| `Sources/BalloonCore/DefaultDerivation.swift` | `DerivedDefaults.derive`，与`derive_defaults.py`逐式对应，含峰谷扫描 |
| `Sources/BalloonCore/GeometryExtras.swift` | `Vector2`运算扩展、`PolygonMath`（鞋带面积、子多边形面积、点到线段）、`RoundedRectSDF`（圆角矩形符号距离，供窗口接触用，尚未接入求解器） |
| `Sources/BalloonCore/GasEnvironment.swift` | `GasEnvironment`、`SolverOptions`、`HalfPlaneWall` |
| `Sources/BalloonCore/Region.swift` | `Region`（腔/喉道区）：体积映射、深度、自由面积、A_eq二分、喉道λ(Δp)、平衡压差读数 |
| `Sources/BalloonCore/SoftBalloon.swift` | 顶点环软体：质量分配、子步固定顺序（预测 → 隐式阻力 → 积分 → 墙接触 → 外部接触回调 → 腔面积零柔度 → 逐边均匀化与上限 → 重叠簇形状匹配去动量 → 速度回算 → virial读数） |
| `Sources/BalloonCore/ShapeBuilders.swift` | 程序化圆与哑铃（颈部每侧细分、四角共享）、簇合并 |
| `Sources/BalloonCore/ReferenceExperiments.swift` | 试验A到E，与Python v5逐步对应，返回`Codable`结果结构 |
| `Tests/BalloonCoreTests/ReferenceExperimentTests.swift` + `Fixtures/` | XCTest对照（夹具复制自`data/physics/`，`Package.swift`已加`resources`），尚未本机运行 |
| `scripts/dev/amalgamate.py`、`scripts/dev/harness_main.swift`、`scripts/dev/compare_reference.py` | 单文件合并、驱动程序、对照报告生成器（见11节） |

第二批（本机开发代理模式，2026-09-14，对应P1.3剩余、P1.4、P1.5剩余、P1.6到P1.10）：

| 文件 | 内容 |
|---|---|
| `Sources/BalloonCore/Obstacles.swift` | `BalloonLayer`、`WindowObstacle`（含阻挡层级与圆角，米）、`DisplayRegion`、`ObstacleSnapshot` |
| `Sources/BalloonCore/RandomSource.swift` | SplitMix64确定性随机源 |
| `Sources/BalloonCore/PhysicsSettings.swift` | `PhysicsSettings`（技术架构第5节映射表的值类型）与`BoundaryMode`、`GasPlacement`、`DeflatePlacement`、`RecoveryLocation`；派生量（摩擦系数、挤压门限、有效过渡时长、退避概率） |
| `Sources/BalloonCore/WorldCommand.swift` | `BalloonShape`、`BalloonColor`、`InflateMode`、`WorldCommand`（含`applySettings`） |
| `Sources/BalloonCore/WorldSnapshot.swift` | `WorldSnapshot`、`BalloonSnapshot`、`NozzleSnapshot`、`ContactNormalSnapshot`、`ConnectionSnapshot`、`SharedNozzleNodeSnapshot` |
| `Sources/BalloonCore/Transition.swift` | `LinearTransition`、`EnvironmentTransition`（气压、重力、柔软程度、介质密度按过渡时长线性过渡） |
| `Sources/BalloonCore/GasNetwork.swift` | `GasMixture`物种向量记账、`GasRamp`气量斜坡、`GasNetwork`（单次与大幅充放气、自动充气、球皮与气嘴漏气、过充恢复、喷射、K×K线性化隐式流动、喉道施加压差）、`JetState` |
| `Sources/BalloonCore/Attachments.swift` | `SoftAnchor`（高斯权重锚）、`PointAttachment`（抓住、贴住，刚体响应）、`RubberBand`、`SharedNozzleNode` |
| `Sources/BalloonCore/ContactSolver.swift` | `SpatialHash`、`ContactSolver`（按层级分组、顶点对胶囊取最近特征、库仑摩擦、深穿透速度上限、共享气嘴邻域排除） |
| `Sources/BalloonCore/RetreatStateMachine.swift` | 退避状态机（对向接触、挤压量q、0.16 s门限、安全区返回） |
| `Sources/BalloonCore/PhysicsWorld.swift` | 软体世界（10.1契约）：命令、出生、设置过渡、子步固定顺序、边界与窗口接触（含采样间扫掠）、气球间接触、喷流对他球、附着、打结与自动解结、退避与返回、移除、快照 |
| `Sources/BalloonCore/LegacyPhysicsWorld.swift` | Spike A刚体世界（由`PhysicsWorld.swift`改名），L4最低档与回归基准；App目标仍用它 |
| `Sources/balloonbench/main.swift` | 密排试验与每帧耗时基准（P1.9、3.4协议），写`data/perf/` |
| 改动的第一批文件 | `Region`（液体体积、混合摩尔质量、刚体冻结面积、零张力、s_key）、`SoftBalloon`（子步拆为`beginSubstep`/`projectInternalConstraints`/`endSubstep`、气嘴描述、静压、广域吸引、打结、逐顶点λ、气嘴顶点分享腔质量、按秒阻尼选项）、`ShapeBuilders.roundWithNozzle`、`PolygonMath.areaBelow`、`Vector2`/`BoardRect`加`Codable`与`Hashable` |
| `Tests/BalloonCoreTests/` | 新增`ShapeBuilderTests`、`GasNetworkTests`、`ContactTests`、`HydrostaticsTests`、`AttachmentTests`、`WorldTests`（Spike A的5项回归迁到软体世界 + 确定性、出生、数量、暂停、快照字段）；`PhysicsWorldTests`改名`LegacyPhysicsWorldTests`；`ReferenceExperimentTests`试验B恢复60 s全程 |

对照结果：`data/tests/p1-reference-comparison.md`（Swift输出`data/tests/swift-reference-run-2026-09-15-local.json`，本机`swiftc -O`；与P1完成时的`swift-reference-run-2026-09-14-local.json`逐位相同，说明P2、P3对`SoftBalloon`的改动未触及参考路径），A到E全部指标通过，与Python相对偏差1e-8量级（逐位一致，受8位有效数字裁剪限制）。本机测试：`swift test --disable-sandbox`47项全部通过，debug构建约12 s（含试验B全程60 s）。性能与密排试验（20 / 60 / 200只60 s：每帧中位数1.440 / 3.254 / 11.593 ms，全程最大边λ 6.91 / 6.03 / 6.03，无发散）见`data/perf/dense-pack-summary-2026-09-15.md`与算法文档7.1。

P2核心（2026-09-15，`Sources/BalloonMeshKit/`，库目标`BalloonMeshKit`依赖`BalloonCore`）：`MeshTypes`（输入、覆盖、`RegionPlan`、`Keyframes`、`AreaTable`、`InteriorMesh`、`BalloonMeshAsset`v1.1）、`Resampler`（弧长重采样、曲率加密、气嘴基点锚定）、`Partitioner`（内向弦宽度、喉道检测、弧段并查集、扇区、气嘴）、`KeyframeGenerator`（极限与未充气形态、由划分建`SoftBalloon`与`GasNetwork`）、`AreaTableBuilder`、`Triangulator`（Delaunay + Steiner + 约束边恢复 + 均值坐标）、`MeshPipeline`与`MeshInstantiation`（资产加载为软体并装上`KeyframeSet`）；`SoftBalloon`新增多环与`keyframeSet`三帧混合形状匹配。测试`Tests/BalloonMeshKitTests/MeshKitTests.swift`6项：圆形（1腔 + 气嘴）、哑铃（2腔 + 喉道每侧≥3膜边 + 4共享角点）、环形（2环6扇区、膜边全部归属、扇区直连）、三帧与面积表（极限面积比≈(0.985λ_max/λ_std)²、未充气周长≈ℓ0且单调）、三角化（覆盖材料面积1%内、边界边齐全、均值坐标复现内部点到1e-6）、资产JSON往返与加载后60 s无碰撞悬停（无漂移、λ在4.0到4.6、末速<0.05 m/s）。尚缺：真实SVG轮廓（模块开发agent的`balloonc`外围）、7种形状的人工审阅与预览PNG、treble的人工覆盖。

P3接入与P6核心（2026-09-15，`Sources/BalloonBoard/`）：`DisplayManager`（`CGDisplayScreenSize`取物理尺寸，1:8换算米与点，无EDID退回按13.6英寸宽，显示器区域）、`WindowTracker`重写（独立线程与运行循环、米制`ObstacleSnapshot`、`layer`与圆角、事件模式：`AXObserver`监听移动/缩放/创建/销毁/最小化/激活加2 Hz校准，事件合并到运行循环末尾刷新；轮询30 Hz回退；线程CPU计量；`--measure-tracking`测量模式）、`LayerManager`（每显示器三张透明穿透表面：后方桌面层之上、窗口层浮动、前方状态栏之下，各持一个`CAMetalLayer`供渲染管线使用，另有CoreGraphics占位层按快照`layer`画软体多边形与连接线，Metal到位后移除）、`AppDelegate`（物理线程60 Hz推进`PhysicsWorld`，带锁交接障碍物、命令与快照，主线程按显示刷新绘制，菜单提供新增/充气/换氦/重置/请求辅助功能）。Spike A的`OverlayCoordinator`移入`__deprecated/`。烟雾测试：`.app`启动6 s存活、无标准错误输出。Q31实测见口径清单。尚缺：Metal渲染管线（模块开发agent，消费`BalloonMeshBuffers`与`LayerManager.metalLayer`）、交互（P4）、设置（P5）、多显示器五模式区域与性能监视（P6其余）、事件模式的授权后实测。

P1各子项状态：P1.1到P1.8全部完成并有单元测试；P1.9密排试验已跑（60只与200只超容量自动进入L3，三种规模60 s无发散，结论见状态文件与算法文档7.1）；P1.10对照报告已生成。P1完成定义各项已满足。App目标（`Sources/BalloonBoard/`）仍是Spike A，接入软体世界属P3。

核心模块agent自行做出并需要知晓的决策：
1. A_eq求解保留与Python完全相同的40轮二分（P1.2原写「保护Newton，失败退二分」）。理由：先保证与参考逐位一致；Newton只是加速手段，留作性能优化项，改动时须重跑对照。注意二分区间在极端揉皱时可能上界小于下界，此时从上方收敛到下界，与Python一致，不要加提前返回（本机曾加过，试验E的0.2 s阶跃情形随即偏离6%，已撤回）。
2. `Region`与`SoftBalloon`用`final class`（引用语义），因为区域状态（气量、目标面积、施加压差）在子步内被多处更新且被气体网络与试验代码共享；`Vector2`等值类型保持`struct`。
3. P1阶段用Swift 5语言模式（`swift-tools-version: 5.10`不变），不启用严格并发检查；跨线程交接只通过`WorldSnapshot`值拷贝完成（10.1）。升级到Swift 6模式放到P4之后。本机工具链为Swift 6.3.3（Xcode），编译通过。
4. 试验B的XCTest原缩短到20 s；本机实测debug构建下60 s全程约3 s，已恢复为60 s并加末态三区域压差两两相差≤1%的断言（3.3表B行）。
5. 3.3表C行阈值由0.97改为0.93，见表内说明。
6. 旧`PhysicsWorld`已改名`LegacyPhysicsWorld`（P1.6），App与测试同步更新；`amalgamate.py`不再需要`--exclude`。
7. 沙箱外编译流程（Compiler Explorer）已被本机工具链取代，只作历史记录；`amalgamate.py` + `swiftc -O`仍是生成对照JSON的正式路径（11节）。
8. 接触的深穿透速度上限：世界用的`resolveContact`与`ContactSolver`在位置修正时，只让抵消相对接近速度所需的那部分位移进入速度回算，其余同步移动子步起点（当作搬运）；两侧按同一比例处理，动量守恒不受影响。理由：突然出现或跳变的窗口把顶点搬出10 cm会在一个子步内产生24 m/s的速度并使气球爆散（本机复现）。参考试验用的`projectWall`保持原样以维持与Python逐位一致。
9. 气球间接触取「最近特征」的符号距离：一个顶点对另一只气球的所有近邻边分为一组，子步内取最近的边（垂足在端点时用端点伪法向）决定内外与法向；自碰撞对称处理，只在距离不足胶囊半径时沿顶点当前一侧推开。理由：细长特征（气嘴、喉道）两侧的膜边互为「半平面内侧」，逐边带符号距离会把外侧顶点误判为穿透并推穿膜面（本机复现为气嘴区一帧内揉成负面积并爆散）。
10. 喷射反向推力按质量比例分摊到整只气球，方向沿气嘴轴；设计5.2写「施于气嘴顶点」，但4个气嘴顶点总质量约1 g，0.3 N会让它们每子步获得米每秒级速度增量并被甩进主体。统一公式F = ṅ·M·v_jet同时用于开嘴喷射、向外放气、过充从气嘴恢复与气嘴自然漏气；由此气嘴自然漏气4.3 mL/s的推力约4×10^-4 N（设计原写约10^-6 N，按v_jet≈81 m/s修正，算法文档5.2已改），空气中终速约0.14 m/s。
11. 程序化圆形气球的气嘴：主体60顶点 + 气嘴区4顶点（区域6顶点含两个共享角点，Q15），根部宽16 mm、结处宽12 mm、唇宽8 mm（Q26）、长30 mm；气嘴区预拉伸比取1.15（设计5.9第6步），形状匹配刚度倍率4（结口比膜硬），气嘴所连腔的气体与附加质量份额同时分给气嘴顶点（否则6个顶点只有约35 mg，接触中承担绝大部分修正而被甩飞）。
12. 附着锚点用固定归一化高斯权重（σ = 0.3×等效半径）的边界顶点加权和表示，等价于随形变与转动的局部坐标；抓住与贴住的修正按刚体响应分摊（把气球视为质量M、转动惯量I的刚体，在锚点施加冲量使锚点到达目标，得到整体平移加绕质心转动），局部形变交给形状匹配与惯性；锚点追赶速度上限10 m/s，超出部分按搬运处理（否则每子步把上限位移换成速度增量而无限加速，本机复现40 m/s）。拖动为整体平移使锚点跟随光标，同样限速。
13. 贴住后的层级按退避概率抽签（Q36）；过充恢复速率、最大挤压量、退避概率的默认值需求未给，暂取0、50、后方启用100%（Q37）。
14. 腔间流动按子步进行（与Python参考一致，不是设计7.1写的每帧一次），K×K隐式解用部分主元高斯消元；导通率带喉道宽度w³因子，以喉道当前面积与标准面积之比的1.5次方近似并裁剪到0.01到4，参考对照时关闭（`throatWidthDependence`）。
15. 液体（P1）不在腔间流动；静压力也施于腔的闭合弦并把力分给弦端点，使净力恰等于液体重量（高斯定理），单元测试核对到1e-3。
16. 新增可执行目标`balloonbench`（不属3.1列出的四个目标，仅开发工具），用`swift build -c release`构建后直接运行。
17. 没有显示器区域时：出生放在原点，移除立即销毁；有显示器时移除的气球解除边界后AABB离开全部显示器才销毁。
18. `connectToWindow`的`localPoint`为点击点相对窗口矩形原点的偏移（米），世界自行求结中点到点击点连线与矩形边界的交点作为锚，并以相对矩形原点的偏移保存。
19. 障碍物快照中缺失的窗口：橡皮筋保留但不施力（Q10「切Space保留不施力」）；窗口关闭或最小化由App层发`disconnect`，世界无法从快照区分两者。
20. 退避判定中显示器边界墙的接触可作为「方向相反的两个接触」之一（气球被窗口压向屏幕边缘也退避），致压窗口集合只含窗口；退避瞬间速度乘0.55（Spike A口径）。
21. 时间速度触顶（子步数>32）时Δ全部积分、子步长变长，快照报告设置倍率；`stepDuration`（墙上时钟）加入快照供性能监视，确定性比较时须忽略它。
22. 「永远在一起」绑定时相距很远的结顶点按「大幅变更过渡时长」折算的速度靠拢（下限0.2 m/s，靠拢位移当作搬运不注入速度），到齐后成为硬约束；直接瞬移会把气嘴顶点搬半屏并撕裂气球。
23. 自动解结（Q24）只在气量从≥1%降到<1%标准量的瞬间触发一次；用户可在未充气状态重新打结。
24. 出生位置在避开窗口的基础上尽量避开已有普通层气球的包围盒（深度重叠出生超出顶点对胶囊接触的解算范围），避不开时只避窗口。
25. 同一障碍物快照被连续两个tick消费（追踪30 Hz、物理60 Hz）时，只对本tick新出现的矩形变化做采样间扫掠。
26. 设置整包经`WorldCommand.applySettings`传入，保持10.1「除`step`外没有任何会改变世界状态的方法」的不变量；`PhysicsWorld.debugBody(of:)`为只读诊断入口。
27. 深穿透（超过约3.5 cm候选余量）的气球间重叠不产生接触（设计5.6顶点对胶囊的既有边界），密排试验里表现为互相嵌入而不是爆散；是否需要点在多边形内的推出作为L级补充由P1.9结论决定。
28. `SpatialHash`对非有限或跨越超过64格（约1.3 m）的边与查询直接跳过，候选生成的速度余量上限0.05 m，速度超过100 m/s或非有限的气球不参与接触：发散状态不再表现为挂死（本机曾因此把测试跑到10分钟），而是测试失败或诊断可见。
29. 接触修正限幅（世界用）：每个顶点每子步累计的接触修正最多1 cm（`ContactSolver.maxCorrection`）。腔面积约束不限幅（`SolverOptions.maxAreaCorrection`保留为选项但世界设无限大）：曾试过5 mm限幅，60只以上密排时接触每子步赢过面积，几十帧内塌缩到负面积；超容量时必须让面积约束赢、接触让步（互相嵌入而不是塌缩），这正是3.2第2条零柔度的含义。
30. 深度重叠的整体分离：两球质心距离小于等效半径之和的0.85倍时，该对不做顶点对胶囊接触，改为沿质心连线按质量比例整体推开（每子步最多1 cm，当作搬运不注入速度）。理由：顶点对胶囊只能解算边界约3.5 cm带内的穿透，更深时被推出的只有靠近对方边界的一圈顶点，气球被撕开；200只密排（5.7倍超容量）必然深度重叠，整体分离让它们在无处可去时只是互相嵌入地挤着，不发散。这是设计5.6顶点对胶囊方案的补充，也是7.2「L3包围圆」的局部版本。
31. 「新增N只」每tick最多出生2只（`maxSpawnsPerTick`），出生位置随机64次不成再按半格点阵（带随机相位）找空位，都不成时只避窗口。理由：20只同时出生在13.6英寸等效区域时随机放置避不开重叠（包围盒填充率57%），深度重叠出生曾直接爆散。
32. 试验E的0 s与0.2 s阶跃情形是混沌的快速塌缩，`compare_reference.py`只要求同量级或5%；A_eq二分区间的任何改动都会让它们偏离（见决策1），0.5 s情形与Python逐位一致才是3.3的要求。
33. 喉道区目标面积单子步最大变化倍率1.05（世界对气嘴区设置；参考试验默认不限）：环境气压降到约0.3 atm时气嘴施加压差越过峰值，`lambda_at_pressure`跳到高分支使目标面积一步跳12倍、气嘴顶点约5 m/s；限幅后「脖子鼓起」约0.2 s完成，主体顶点速度保持在1.5 m/s以下（`WorldTests.testApplySettingsTransitionsAmbientPressure`）。
34. 接触投影改为Jacobi累加：所有候选的法向与摩擦修正先累加到顶点，再按1 cm限幅一次施加；超过顶点沿修正方向接近速度所需的部分当作搬运。理由：Gauss-Seidel逐个施加时，被多个邻球同时压住的顶点或被多个顶点撞到的边端点在一个子步内累计位移可达几厘米，60只密排在一秒内撕成λ 90（本机复现）。两球正碰动量守恒测试仍到1e-6（未触限幅时各修正成对相反）。
35. L3自动降级（技术架构7.2）按层判定：某层气球标准面积之和超过允许区域面积的70%时，该层进入L3：气球间碰撞退化为整体分离（质心距离小于等效半径之和即分离，每对每子步最多2 mm、每球累计最多4 mm，当作搬运），显示器边界与窗口也按包围圆整体推出（位移当作搬运、接近的法向速度改为接触体速度），该层不生成任何顶点对胶囊候选（含自碰撞）；低于70%时用顶点对胶囊加深度重叠分离（决策30）。理由：无处可去时逐顶点接触与零柔度面积约束只会互相拉扯；只做气球间整体分离而保留逐顶点墙接触时，200只密排60 s内被墙压扁到总面积0.4%（`data/perf/before-csr-hoist/`留档）；全部整体化后200只（4.2倍超容量）与60只（1.25倍）60 s边λ≤4.8、动能有界（`data/perf/dense-pack-summary-2026-09-15.md`）。P6性能监视可据`PhysicsWorld.l3ActiveLayers`显示状态；退避判定在L3下仍由整体推出的接触法向驱动。
36. 候选生成用稠密计数网格（CSR）、时间戳去重与排序分组，替代字典网格与`Set`去重：60只密排时哈希曾占每帧95%（`sample`实测）；热循环先把各气球的`positions`取到局部数组、深度重叠对用n×n布尔矩阵而不是`Set`（`sample`显示类属性的动态独占检查与整数哈希各占约一成）。20只每帧中位数由2.96 ms降到1.60 ms。
37. P1程序化气嘴把结上（角点到结）与结下（结到唇）两部分算作同一个喉道区、同一个目标面积，过充时唇部小叶也一起鼓起；需求「结以上照常拉伸」只应作用于结上部分。P2资产管线定义气嘴区时应在结处拆成两个区域（结下部分不承压），P1不再改程序化几何。
38. 程序化圆形气球的主腔形状匹配簇不含气嘴顶点（设计5.5「腔簇 = 腔 + 相邻喉道区」针对连接两个腔的喉道，气嘴是末端）：主腔按√(A_eq/A_rest)≈1.3缩放的气嘴目标与气嘴区自身按压差缩放（0.2 atm过充时4.6）的目标对同一批顶点取平均会持续拉锯，共享角点抖到约4 m/s；改后0.2 atm过渡中主体顶点速度≤1.5 m/s。同时：打结时两个结顶点的形状匹配目标取平均（参考形状里它们相距12 mm，各自目标与打结约束互相抵消）；气嘴刚度倍率随λ从1到2线性退回1（鼓起的脖子只是膜）。P2资产形状的簇定义按设计5.5，气嘴区同样不并入主腔簇。
39. P2核心（`BalloonMeshKit`）的算法取舍：骨架半径用「内向弦」近似（顶点沿材料侧法向的射线到最近非邻边的距离，弦中点为骨架脚点），喉道 = 平滑宽度低于两侧峰值0.55倍的连续段且两段的射线互相命中；腔 = 环被喉道两侧与气嘴块切成的弧经并查集合成（每个喉道把「A侧前弧与B侧后弧」「A侧后弧与B侧前弧」各并为一腔），多边形按环序拼接、以喉道弦闭合；气嘴块两侧各n/8个顶点不参与喉道判定（尖端本身就细）；有孔时不检测喉道，按角度分4或6个扇区（气嘴居于某扇区中央），扇区间直接相邻、导通率取10倍口径（`GasNetwork`自动为共享≥2个顶点的腔对建直连）；同时带孔与喉道的形状（treble）需人工覆盖。未充气形态：脚点沿外环做±5逐坐标中值滤波后收缩(1 - 1/λ)，气嘴随主体角点平移并按1/1.15缩放，再以零气体、无面积约束、形状匹配关闭、只有膜边L0与弯曲平滑的准静态迭代（每步清零速度）松弛0.3 s；直接按设计做动力学松弛时零气体顶点只有微克级质量，会振荡并把周长拉到ℓ0的数倍（本机复现）。极限形态：用`GasNetwork.rampTotal(.maximum)`0.5 s过渡加1.5 s稳定，气嘴不打结但不喷气。三角化：边界 + 六角格Steiner点的Bowyer-Watson，缺失的边界边用Sloan翻转恢复，质心不在材料内的三角形去掉；均值坐标用Hormann-Floater的多环形式。
40. `SoftBalloon`支持多环（`loops`参数，孔环顺时针排在外环之后，`nextVertex`/`prevVertex`/`ringDistance`），单环时与原实现逐位一致；`SoftBalloon.substep`便捷封装在附着约束位调用`projectKnot(dt:)`，打结合并位置的同时把两个结顶点的速度并为质量加权平均（共享粒子语义；只合位置时膜边每子步把结顶点拉开半毫米再合回，速度读数留下约0.13 m/s伪抖动，本机复现），`SharedNozzleNode`合并后同样统一速度。
41. App接入用CoreGraphics占位层画软体多边形（透明度随平均λ线性下降），是为了在Metal管线（模块开发agent）到位前能观察物理、追踪与层级迁移；占位层与`CAMetalLayer`并存于同一表面，Metal接入后删除占位层即可。占位绘制整屏透明层开销大，空表面不重绘、显示链路60 Hz。窗口级别：后方 = 桌面层 + 1，窗口层 = `.floating`，前方 = 状态栏级别 - 1。
42. Q34首发策略在App里的落点：表面`collectionBehavior`为`canJoinAllSpaces + stationary + ignoresCycle`（不带`fullScreenAuxiliary`，原生全屏Space内不显示气球）；锁屏（`com.apple.screenIsLocked`分布式通知）、屏幕休眠、会话切换时向世界发`pause`，恢复时发`resume`；Mission Control没有公开通知，不处理；Stage Manager不做专门适配。多Space下同一批气球同一状态由「同一世界、表面跨Space」自然满足；实测归P6人工清单。

第三批（2026-09-15，P2外围、环形资产与厚度因子）：

43. `balloonc`外围（SVG解析、命令行、预览PNG、覆盖JSON、报告）原分工给模块开发agent（第9节），需求方2026-09-15要求核心模块agent一并完成以尽早拿到可审素材；分工表不改，此项记为已完成。实现：`Sources/balloonc/`（`SVGOutline`用`XMLParser`解析path的M/L/H/V/C/Q/Z与translate/scale/rotate；主体 = 面积最大的填充path，孔 = 主体内其他填充path，结口装饰 = 面积最小且小于外接框5%的填充path；`Preview`用CoreGraphics画regions/deflated/standard/max四张PNG；`--trace`逐帧打印极限形态生成过程）。
44. 合成气嘴颈（`BalloonMeshKit/NozzleSynthesis`）：美术SVG只有主体与结口装饰、没有颈，直接按最低点检测气嘴会把主体的一段当作气嘴，标准形态一开始就不平衡。管线按装饰尺寸合成颈（根宽 = 装饰宽，长 = 装饰高×1.5，唇宽0.5倍根宽，结宽0.75倍根宽在55%长处），移除根部w/2内的原轮廓点，`NozzleHint`带宽度让重采样在根部两侧加密（`Resampler`锚点加密到span/2.5）。颈的粗细待需求方审核（Q39）。
45. 三帧形态的生成改为：极限帧用Procrustes刚体对齐回标准帧（`alignToStandard`），未充气帧用质心对齐；未充气帧不再按设计5.9第6步「向骨架脚点收缩」（真实轮廓上内向弦落点在颈根与尖角处跳变，收缩后多边形自交、松弛解不开，本机复现），改为每个区域绕自身质心按1/λ_std均匀收缩（气嘴绕根部按1/1.15），再以零气体、无面积约束、形状匹配关闭、只有膜边L0与弯曲平滑（气嘴顶点冻结）的准静态松弛0.3 s。团块腔按1/λ整体缩小与平铺气球剪影一致（12英寸球平铺7 cm）。`SolverOptions.areaConstraintEnabled`与`SoftBalloon.setUniformVelocity`为此加入。
46. 末端喉道合并：细颈末端的小腔（面积小于最大腔的8%且只邻接一个喉道）并入该喉道成为一段附肢（bunny的两只耳朵、rabbit-cookie的一只脚），喉道顶点改为连续的环段，`plan.warnings`记录。原因：末端小腔的气量与面积表在λ_std口径下不自洽，极限时先炸。
47. 环形（有孔）资产的稳定口径：扇区簇取整个环的顶点（`MeshInstantiation.makeRegions`），共享至少2个顶点的腔对建立直接流动链路（电导10倍）；环形扇区用管状体积映射`RegionVolumeModel.tube`（V = (π/2)(A - A_defl)²/ℓ_膜,std，深度D = π(A - A_defl)/ℓ_膜,std，团块腔仍用等效球），并且每腔的n_std、n_max改为按自身几何自洽定义（`Region.molesForEquilibrium(atLambda:)`：n_std使A_eq恰等于A_std，n_max对应λ = 0.985λ_max；圆形腔退化为原来的球公式，参考对照逐位不变）。扇区膨胀不自相似：外弧先到λ_max而面积目标仍要求更大，硬面积约束与边上限（0.999λ_max）互相拉扯，在极限气量下1.5 s后整体发散（`--trace`复现：f=102帧外环面积从0.135跳到0.073，边λ到14），因此扇区的n_max定义在0.9λ_max（`Region.maxLambdaFraction`），甜甜圈极限/标准面积比1.44（团块形状1.72）。
48. 两个内核缺陷修复（均在环形资产上暴露）：（a）`Region.lambda(atPressure:)`的64步扫描从λ = 1 + 1e-6起找「由负变正」，当施加压差小于该点的膜张力压差（约0.1 Pa以下）时永远找不到变号而返回高分支0.98λ_max，气嘴目标面积瞬间变成极限值、顶点第一子步被甩出2.6 cm；现在扫描起点已为正时直接返回λ≈1。Python参考`lambda_at_pressure`同步修改，对照逐位不变（正常压差路径不受影响）。（b）`SoftBalloon`构造后区域`perimeter`为0，`GasNetwork`首次读数把膜张力项当作0（A_eq退化为自由面积、腔压≈0，正是触发(a)的输入）；产品路径在`GasNetwork`构造时先调`refreshRegionGeometry()`，参考试验路径保持原行为以逐位对照。
49. 球皮厚度因子（需求方2026-09-15提出：真实复杂形状的气球在薄弱处或需稳定处加厚）：`Region.thicknessScale`乘在本区域膜张力上，进入腔的一维平衡、喉道的压差到λ反推与n_std、n_max定义（默认1.0，乘1.0逐位不变）；资产`chambers[].thicknessScale`、`throats[].thicknessScale`可选，覆盖JSON字段`thicknessByRegion`。气嘴默认自动定厚（`autoThickness`）：使气嘴在所连腔的标准压差下恰为λ_std = 1.15，否则细颈气嘴k0 = ℓ0/A_defl很大、几kPa只能撑到λ≈1.03，标准形态一开始就缩，极限形态面积表在标准处回落（甜甜圈复现）。`treble`仍失败（小孔周围四个面积不到主腔十分之一的扇区从第一帧发散）；探索方案：先由美术用`thicknessByRegion`给小扇区加厚1.5到3、`sectorCount`减到4或放大孔试验；若仍不行，内核侧的候选是把面积约束在λ接近λ_max时改为有柔度（XPBD α随硬化因子增大）或让扇区面积目标取min(A_eq, 膜边上限能围出的面积)，两者都要重跑对照，属核心模块工作。
50. 其他：Q37默认值写入`PhysicsSettings`（过充恢复60 s从极限回标准即滑杆值100×0.2/60，后方退避90%、前方10%；`GasNetworkTests`相关用例显式把恢复设为0）；`KeyframeGenerator.generateMax`把恢复关掉（否则极限形态被抽气）；需求方要求早期测试只在主显示器显示，`DisplayManager.Selection.mainOnly`为App默认；打包签名改为带固定identifier的designated requirement（`codesign --identifier dev.kion.balloonboard --requirements '=designated => identifier "dev.kion.balloonboard"'`），否则每次重建cdhash变化、辅助功能授权失效（Q31实测前踩到）；Q31实测事件模式0.89%对轮询7.7%单核，默认事件模式。

第四批（2026-09-15，需求方审核round极限与bunny、rabbit-cookie未充气预览后的修正）：

51. 气嘴口径改为「厚度决定λ_std」。审核发现round极限形态在气嘴与主体连接处异常收窄：`--trace`显示极限气压约37 kPa（n_max定义在0.985λ_max，处于硬化段，是标准4.3 kPa的9倍），决策49的自动定厚为了让λ_std = 1.15成立把气嘴定成0.29倍薄膜，37 kPa下按压差反推λ落到高分支0.98λ_max，气嘴目标面积变成标准的24倍，鼓成比主体颈部还宽的六边形（结宽5 cm）。现在气嘴厚度是物理参数（默认`MeshInstantiation.nozzleThicknessDefault = 4.0`，覆盖`thicknessByRegion.nozzle`可调），λ_std由厚度反推：`Region.derivesLambdaStdFromThickness`为真时`GasNetwork`构造中用`Region.lambdaAtStandardPressure`解T(λ)·k_t = p_std·A_std/ℓ_std（与未充气几何无关），再由`SoftBalloon.resetLambdaStd`同步A_defl、膜边L0、ℓ0与乳胶质量分布。默认厚度下气嘴标准λ≈1.01、极限λ≈1.09到1.15，颈几乎不随充气变化，主体呈梨形收进颈部（round极限预览重生成）。设计5.9的「气嘴λ_std = 1.15」不再作为物理口径，`Partitioner.Options.nozzleLambdaStd`只是划分时的占位值；未充气帧的气嘴内部顶点按反推的λ_std收缩。喉道区（含气嘴）面积表容差放宽到10%（`AreaTableBuilder.build(throatTolerance:)`）：厚气嘴标准到极限几乎不变，两帧对齐的微小错位会让插值面积回落几个百分点，抹平即可。
52. 未充气松弛保留形状匹配（`KeyframeGenerator.Options.deflatedShapeMatchingBeta = 0.2`，目标 = 各区域参考形状按1/λ_std缩放的刚体拟合）。决策45关掉形状匹配后，只靠膜边L0与弯曲平滑的非凸形状会塌成V形（bunny头部拉成尖底、耳朵成细长刺，rabbit-cookie同样，审核未过）；形状匹配让各区域保持自身剪影、只在共享角点处重新接上，bunny与rabbit-cookie未充气帧成为等比缩小的兔子与饼干。
53. Q41尺寸倍率在内核落地：`PhysicsSettings.shapeSizeScale: [String: Double]`（键为`BalloonShape.rawValue`，`sizeScale(for:)`限0.25到4，缺省1），`MeshInstantiation.makeBalloon(asset:…sizeScale:)`三帧坐标乘s、面积表乘s²（膜边L0与λ_std由缩放后的几何自动得到，压差口径不变），程序化圆形半径乘s。P5只需暴露设置项，10.4契约补此字段。
54. 未实现、留给核心模块的设计方案「逐边厚度场」（对应需求方审核第1条的过渡平滑与第3条甜甜圈极限孔洞变小，后者非刚性要求）：`SoftBalloon.edgeThickness[e]`（默认1）与预计算权重ω_e = T⁻¹(T(λ_std)/t_e)/λ_std（均匀张力下厚边少拉伸；t_e = 1时ω_e取精确1.0），`projectEdges`中边目标λ_e = λ_target·(ℓ0/Σl0·ω)·ω_e、刚度k乘t_e，边上限不变；有任一t_e ≠ 1时才走新路径，否则原路径逐位不变。厚度来源：所属区域`thicknessScale`、气嘴过渡带（离气嘴角点环距d < L_t的外环边按平滑步从1升到T_n，默认L_t = 3倍颈根宽、T_n = 2.5）、孔环边乘`holeEdgeThickness`（甜甜圈取1.5则内弧少拉伸、极限时孔洞比标准小）。资产与覆盖各加三个可选字段，运行时开销只多一次乘法。实施后重跑对照与全部资产。

第五批（2026-09-15，需求方复审通过主体后对气嘴与treble的进一步要求）：

55. 气嘴口径再调（需求方：真实气球颈与主体厚度接近，极限时颈的膨胀比应与主体接近，只在结口端逐渐增厚以形成梨形与平滑过渡）。2D近似下颈的λ_std≈1而主体4.35，同样厚度下颈的膨胀比会远大于主体（厚度1时极限λ≈3.5），所以气嘴区厚度默认取2.5（`MeshInstantiation.nozzleThicknessDefault`）：标准λ≈1.02、极限λ≈1.35，宽度膨胀比≈1.3与主体的1.31相当。结口端逐级增厚用逐边因子`Region.edgeThicknessFactors`（膜边起点编号→倍数）：角点到结的两条边取1（与颈体同厚，随主体一起鼓起），结到唇的两条边取2，唇边取4（`nozzleTipThickeningDefault = [2, 4]`，覆盖`nozzleTipThickening`，资产`nozzle.tipThickening`）；`projectGasArea`每子步为加厚边算目标λ比例（λ(dp/f)/λ(dp)，`tipLambdaScale`），`projectEdges`把边目标λ乘该比例、刚度乘f。字典为空时路径逐位不变。另加`Region.lambdaCap`：气嘴λ上限 = λ_std×1.5（`nozzleMaxStretchRatio`）。原因：T(λ)·k0/λ在λ≈1.5到2有局部峰，极限气压高于峰值时按物理会跳到高分支（真实气球颈部鼓出第二个泡），随结口装饰尺寸不同时有时无（heart出现、round没有），视觉不可接受；`min(x, .infinity)`对参考路径逐位不变。round与heart极限预览重生成待复审。
56. 压力一致的标准状态（Q43落地，多腔形状）：`GasNetwork`构造时以标准面积最大的腔为基准压差p_std = T(λ_std)·ℓ_std/A_std，其余腔（`PlannedChamber.lambdaStdExplicit != true`，即未被覆盖指定λ_std的）按T(λ)·k_t = p_std·A_r/ℓ_r反推λ_std并由`SoftBalloon.resetLambdaStd`同步（`Region.lambdaAtStandardPressure`）；未充气帧的逐区域收缩改用推导后的λ_std。否则同一λ_std下ℓ/A大的小腔标准压差高出数倍，网络一开始就从小腔向大腔猛灌。甜甜圈六个扇区由此在标准气量下压差一致（4.88到4.92 kPa）；treble的小扇区λ_std推导为1.7到2.4。
57. 整环簇的缩放比与s_key按全部扇区面积之和算（`projectShapeMatching`的`.tube`分支）：每个扇区都用自己的面积比去缩放整环簇时，扇区面积悬殊的形状六个整环目标互相矛盾。对甜甜圈（扇区相近）结果不变，对treble是必要但不充分的修正。
58. treble现状与已排除项（本轮未收敛，交后续）：`balloonc treble --trace`显示在标准气量的第一帧（4个子步内）就发散（maxV 2.6 m/s，边λ 0.81到6.66），早于极限升压，所以不是气量问题。已排除：喉道λ高分支（决策48）、周长未初始化（48）、扇区标准压差不一致（56）、整环簇缩放矛盾（57）、气嘴鼓胀（55）。仍可疑：五个扇区中四个是0.005 m²的薄片（主体0.05 m²），薄片多边形由两条短弧加两条长弦组成，硬面积约束的梯度几乎全在弦上（与相邻扇区共享的顶点）；孔环48个顶点围着很小的孔，孔环边极短。建议下一步（按顺序、每步跑`--trace`）：（a）在`MeshKitTests`里用treble的SVG外形做决策48那样的分阶段位移二分（begin / area / edges / shape / knot各阶段后打印位移最大的顶点与所属区域）；（b）覆盖`sectorCount`为2或4、`holeVertexCount`减到24；（c）把薄片扇区合并进主体（划分器给「扇区面积小于最大扇区的15%则并入相邻扇区」的规则）；（d）若都不行，treble改为无孔处理（SVG里把孔填上，孔只作为装饰层绘制），这是产品上可接受的退路。（e）需求方2026-09-15补充的方向（本轮未试）：当前行为符合真实物理，气体从压力高的小腔流向压力低的大腔使形状难以收敛；可给两类腔体设不同厚度（覆盖`thicknessByRegion`：小扇区s2到s4减薄、或主腔s0加厚。同一拉伸比下压差与厚度成正比，薄的小腔压差更低，升压时气体不再倾向流向大腔）；决策60后扇区不再按压力推导λ_std，厚度差是treble唯一剩下的口径手段。

59. 气嘴厚度默认改为1.0（需求方：气嘴鼓起仍不足，厚度应接近主体，只在末端逐渐增厚）。厚度接近主体时颈的压力曲线T(λ)·k0/λ在λ≈1.5到3.5之间几乎平坦（峰谷差约5%，峰值压差约8 kPa），极限37 kPa下整个气嘴都在高分支，视觉由上限决定：颈根边上限λ_std×2.0（`nozzleMaxStretchRatio`），加厚边上限随厚度开方递减（cap/√f：结边1.41倍、唇边1.0倍），保证极限时结口端始终比颈根细、有锥度；`Region.lambda(atPressure:…applyCap:)`供加厚边取不限幅值。round极限：颈根宽1.67到2.25 cm（×1.35，与主体×1.31相当）、结宽1.07到1.54 cm（×1.44）、唇宽不变，气嘴面积×2.9（决策55的2.5倍厚度时只有×1.4）。三个参数都可覆盖：`thicknessByRegion.nozzle`、`nozzleTipThickening`、`nozzleMaxStretchRatio`（资产`nozzle.maxStretchRatio`，`Region.lambdaCapRatio`；需求方2026-09-15要求做成字段）。
60. 决策56的压力一致推导限定为团块腔（`PlannedChamber.kind == .blob`）。环形扇区是同一根管子的任意切片，ℓ/A随切法略有不同，各自推导出略不同的λ_std后每个扇区的边目标λ不同，极限轮廓在扇区边界出现台阶（donut极限预览复现，round与heart复审通过后检查其余形状时发现）；扇区共用标定值或覆盖值。treble的扇区标准压差因此回到不一致（4.6到11.7 kPa），但决策56对treble本来就不充分（第一帧仍发散）；治本方向见决策58(e)。其余形状（bunny、rabbit-cookie、notes）的极限预览按同一逻辑检查：末端喉道（耳、脚）与主体同厚、极限时按施加压差取高分支λ≈5.6，膨胀比≈1.29与主体一致，未另加上限；连接处的台阶留待逐边厚度场（决策54）。

第六批（2026-09-15，需求方审核气嘴与交界处后的修正）：

61. 颈根过渡带（`SoftBalloon.applyNozzleTransition`、`NozzleDescriptor.transitionLength`、资产`nozzle.transitionLength`）已实现但默认不启用。试验结论：主体颈根附近的膜边把L0从气嘴λ_std过渡到主体λ_std在物理上正确，但2D环没有弯曲刚度，加长的边在极限气压下折成锯齿（round、notes极限复现）；只用于未充气推导时又因形状匹配把顶点拉回窄漏斗而无效；把带内顶点几何构造后钉死则耳朵等末端喉道把主体拉成柄、环面起锯齿（bunny、rabbit-cookie复现）。保留代码与字段供有弯曲约束后再启用（决策54一并考虑）。
62. 未充气推导的气嘴处理定稿：气嘴6个顶点随所连腔绕腔质心按1/λ_std,腔整体缩小（未充气剪影 = 等比缩小的平铺气球，需求方已通过这一口径），松弛期间气嘴内部顶点（结、唇）按初始方向、以当前两角点中点为基点刚性重放，角点不钉死也不重设（钉死或重设角点都会让末端喉道把主体拉成柄、环面起锯齿或把气嘴顶进主体，bunny、rabbit-cookie复现）；打结状态保持。这样结顶点不再被合并成X形、颈根不再凸起。残留：缩到约4 mm的气嘴因两角点被主体漏斗不对称地带动而略歪（放大图可见），整图尺度下不明显，渲染阶段的轮廓平滑与结口装饰会盖住；若需求方仍不接受，方向是给未充气推导加角点间距的软约束。运行时气嘴膜边L0仍按真实λ_std（约1.05），未充气时由形状匹配（结口刚度倍率4）与膜边折中，属可接受的不一致。
63. 合成颈的形状与方向：唇宽0.9倍根宽、结处0.8倍（原0.5、0.75的锥形看起来像已打结的吹嘴）；颈方向改取主体轮廓在基点处的外法向（基点两侧各约3%的点求切向），不再用质心到装饰的方向，覆盖`nozzleDirection: [dx, dy]`可指定。原因：颈斜着长在倾斜轮廓上时一侧成锐角，极限时该侧内折成尖刺（notes复现，需求方建议调方向）。
64. 极限推导中颈根带（颈根宽×3）内的主体顶点每子步做弯曲平滑（强度0.1，`Options.maxNeckSmoothing`、`maxNeckSmoothingBandRatio`）：极限时颈根处密集短边会内折成尖刺或形成直角台阶（notes、rabbit-cookie复现）。只影响关键形态几何，不改运行时求解。
65. 甜甜圈极限轮廓在扇区边界顶点处的微小折点（需求方指出上方偏右一处）：共享顶点上两个扇区的面积约束梯度各含一条径向弦的分量，与外法向不一致，均衡后该点略偏。算法侧不再处理；按需求方意见在渲染阶段做轮廓平滑：`BalloonMeshBuffers`输出外环时以Catmull-Rom或Chaikin细分一到两级并按弧长插值λ与透明度（P3任务，写入开发代理提示词与10.2待办）。点距本身（96顶点、12英寸球每边约1 cm）也由该细分掩盖。

第七批（2026-09-15，未充气气嘴修复、运行时连续性测试、环形资产与treble收敛）：

66. 未充气形态的气嘴与颈根带定稿：气嘴按自身λ_std（约1.03，厚橡胶几乎不收缩）保持近全尺寸，主体仍按1/λ_std,主体缩小；颈根带内的主体顶点只在垂直于颈轴的方向从颈半宽渐变到自身宽度（轴向保持主体自身进程），带长取「主体自身半宽超过颈半宽1.3倍处」，下限3倍颈根宽、上限8倍。松弛时气嘴与带整体钉住。实测：未充气气嘴由1到2.5 mm深的扁片（角点被膜边拉回十几毫米而结与唇按小比例重放，交叉成线）恢复为全尺寸颈，notes的气嘴从几乎不可见恢复到15.2 mm宽。曾试过两种构造并否决：绕颈根基点按比例渐变（比例下降与半径增长几乎抵消，带内起波浪，round实测y向±3 mm锯齿）、沿轮廓逐边积分（两侧向内积分越过中线，颈被相似变换拉成上千毫米）。
67. 管状区（环形扇区）的平衡面积与边目标λ改用未充气参考几何：A_eq的二分中取λ = √(A/A_defl)、ℓ = ℓ0·λ，`projectEdges`的边目标λ同口径。原因：扇区细长且面积由与相邻扇区共享的弦角点决定，用当前多边形自相似估λ时，形状一变形就把λ推高、A_eq随之下降、下一子步形状更差，形成塌缩正反馈（甜甜圈出生后40帧内塌到A_defl、λ到23，本机实测）。与喉道区`lambda(atPressure:)`的理由相同。团块腔保持原路径，参考对照逐位不变。修复后甜甜圈充气是全部形状里最平滑的（2.3 mm每帧，λ 5.22）。
68. 气嘴的形态参数s_key在[-1, 0]上病态：未充气与标准的气嘴只差约5%（λ_std≈1.03），面积表与解析式的分母都是这5%，任何微小压差变化都会让s在-1与0之间翻转。两端几何几乎相同（1.5 cm的颈相差0.7 mm，按1:8缩放到屏幕不足0.1 mm），不构成可见跳变，因此运行时连续性测试只对腔断言形态参数，不对喉道断言。渲染方若要平滑可对喉道的s做限幅或直接取max(s, 0)。
69. 环形扇区按厚度对齐标准压差（需求方2026-09-15口径「小腔减薄」）：`GasNetwork`构造时以标准面积最大的扇区为基准，其余未被覆盖指定厚度的扇区取t = p_基准/dp_自身(λ_std)，同一λ下压差与厚度成正比，因此细小扇区取更薄的皮。不改λ_std（决策60：各自推导λ_std会让极限轮廓在扇区边界出现台阶），也不改标准形态几何。理由：treble的小扇区在同一λ_std下标准压差是主扇区的2.4倍，标准状态一开始就从小扇区向大扇区流，形状立刻偏离美术原图，极限时s1反而缩小、面积表不单调。需求方确认「气从小腔流向大腔符合物理，只需保证标准状态形状符合预期」，厚度对齐正是让标准状态成为平衡态。**treble由此收敛，七个形状全部生成。**
70. 新增运行时连续性测试`Tests/BalloonMeshKitTests/AssetRuntimeTests.swift`（需求方2026-09-15要求确认「实际渲染中是否会出现异常或跳变」）：对七个资产逐一走产品路径`PhysicsWorld`，`registerMesh`加出生，再依次充到极限、回标准、放空、重新打结后充到标准，逐帧检查快照顶点非有限值、逐顶点λ不越界、相对质心的单帧形变位移小于6 cm、腔的形态参数单帧变化小于0.35。注意放空到1%以下会按Q24自动解结，再充气前必须`tieNozzle`，否则气边充边从开口喷出、气球被推力带飞（这是设计行为，不是资产问题；排查时误判过一次）。
71. 新增设置项「充气时自动打结」（需求方2026-09-15确定，默认开）：`PhysicsSettings.autoTieOnInflate`，对`.once`、`.toStandard`、`.toMax`三种增加气量的操作先把气嘴打结再进气，同时清掉自动解结的待发状态（刚打结时气量仍在1%以下，不清的话同一子步末尾又会被解开）。放气操作不打结。关掉时保持原行为（放空自动解结后再充气会边充边喷气、气球被推力带飞）。P5设置页需要一个勾选框，契约见10.4。
72. 未充气形态在颈根带末端的宽度台阶（需求方2026-09-15指出donut与treble）：带内按平滑步渐变到主体自身宽度，但主体在该处的相邻顶点间距很大（donut实测带末端一条边轴向跨16 mm，宽度18.5到22.6 mm），于是读成一个折角。需求方确认可由渲染阶段平滑，故不在资产侧处理；决策65的轮廓细分需覆盖这一处（外环按弧长细分后折角自然圆化）。
73. 卷边（吹嘴）只占颈末端（需求方2026-09-15：现实气球只有末端很小一段预先卷起加厚，其余颈身可膨胀）：`NeckSpec.knotPosition`由0.55改为0.85（覆盖字段`nozzleKnotPosition`），结宽比0.8改0.85。加厚只作用在结到唇的边（决策55的逐边厚度因子[2, 4]），因此现在只有末端15%是硬的。实测round的颈根宽由标准16.6 mm到极限27.0 mm（1.63倍），结宽17.3到21.1 mm，唇宽10.0到10.5 mm几乎不变，正是「颈身鼓起、卷边不动」。预览里的红色是整个气嘴区，蓝色盖住的是与腔共享的那一段，读图时红色band的高度≈卷边长度。
    需求方同时明确：颈身的额外膨胀主要发生在标准到极限之间，标准状态下颈身本来就可以略宽，不得为了让标准形态的颈平直而在未充气阶段收窄颈身。
    当前口径正合此意：未充气的颈按自身λ_std放置（占标准的95%到98%，几乎不收窄），极限时颈根占标准的117%到165%（团块形状约1.62倍、环形约1.17倍）。
74. 喉道区（耳、脚、腔间细颈，气嘴除外）按厚度对齐标准压差（与决策69同口径）：喉道的目标面积由施加压差经`lambda(atPressure:)`反推，用的是自身k0 = ℓ0/A_defl；细长附肢的k0很大，同一λ_std下所需压差远高于腔的标准压差。取t = p_基准/dp_自身(λ_std)后，标准腔压下的平衡拉伸比恰为λ_std。资产或覆盖指定过厚度的喉道不动。
75. 压差到λ的分支跟随（`Region.branchLambda`，资产喉道取自身λ_std，其余为nil保持原行为）：dp_mem(λ) = T(λ)·k_t·k0/λ先升后降再升，同一压差可能有两个根，原实现取上升分支第一个根。bunny耳朵的λ_std = 4.35，而标准腔压4255 Pa下第一个根只有1.35，目标面积只剩A_std的10%，耳朵出生时就只鼓到32%、放空再充也回不来（需求方2026-09-15指出「不能无论如何都不鼓」）。加锚点后从λ_std出发找最近的根：dp大于锚点处的压差就向上找，小于就向下找，压差到λ的映射在锚点附近连续单调、无迟滞，因此不存在「充不起来」的死状态。实测耳朵在标准腔压下目标面积恰为A_std，极限形态明显大于标准（见`data/assets/preview/bunny-max.png`）。参考试验与程序化圆形的喉道不设锚点，对照逐位不变。
76. 按压与拉扯球皮（需求方2026-09-15新增交互）：`WorldCommand.surfaceForceBegin/Move/End`与`SurfaceForceMode.press/pull`。受力面是一段约三指宽（`surfaceForcePatchWidth`默认0.06 m）的弧，权重为抬升余弦；方向取受力面两端弦的法向（光标在球外时与「光标到最近边缘的连线」一致），按压向内、拉扯向外；力按`surfaceForceRampSeconds`（默认0.15 s）逐渐加满，不是瞬时。整体自平衡：扣掉按质量分摊的净力与按转动惯量分摊的净力矩，等价于「整体抓住气球」，气球只形变、不因这股力平移或自转。三个稳定措施都只在瞬态起作用、不改变稳态：受力面在按下时固定（每子步按最近顶点重取时，凹坑一形成法向就乱跳并注入能量，0.3 N即把气球抖到1.5 m/s）、受力面局部阻尼、推进速度上限（自碰撞接触半径3 mm，推进过快会直接穿过对侧球皮）与深度上限（现实中手指会碰到对侧）。修饰键绑定见`InteractionBindings`（默认：按压command、拉扯shift+command、加力附加option、右键菜单control），是P5设置项。
77. 局部刚度偏软，力度默认值暂按当前模型标定（需求方2026-09-15指出「0.08 N不符合物理现实」，记为Q44）：实测在round标准形态侧面，受力点内陷与力度近似线性，约170 mm每牛顿（0.02 N→7 mm、0.08 N→20.5 mm、0.2 N→39 mm），因此`surfaceForceNewtons`默认取0.08 N以满足「2 cm内陷」的标定基准。按膜张力T≈310 N/m与等效深度D≈0.3 m估算，真实气球压出2 cm需要数十牛顿，相差约两个数量级。原因不在气体：凹坑排开的体积会由别处鼓出补偿，总体积几乎不变，压强也几乎不变（真实气球同样如此）；软的是膜的局部约束口径：`projectEdges`把每条边拉向区域统一的目标λ（「逐边均匀化」），弧长因此可以在环上重新分配，局部凹陷不需要真正拉伸材料；形状匹配β默认0.05，对整体形变的约束也弱。修复方向（留给后续，必须重跑参考对照）：(a)给膜边加入各自静长的保持项（在均匀化之外保留一部分个体刚度）；(b)加入弯曲约束，刚度由T·D标定；(c)提高形状匹配β并按区域给刚度。三者都会改变动力学，需重新标定λ_std族参数并逐项复核参考试验A到E。
78. 抗塌缩基线测试`Tests/BalloonCoreTests/CollapseResistanceTests.swift`（需求方2026-09-15要求）：窗口以0.6 m/s横扫、两球以1.5 m/s对撞、8只复杂形状密排落地三个场景，逐帧要求腔面积不低于目标面积的50%到60%、顶点有限、逐顶点λ不越界。当前实现三项全过，是后续改动局部刚度时的回归基准。2026-09-15随决策79增加第四个场景「挤压后回弹」。
79. **局部刚度修复：膜跨度与弯曲约束（决策77的路线(a)与(b)合并，Q44）。** 需求方2026-09-15确认验收口径为「形变幅度符合物理实际，2 cm内陷是数十牛顿量级，不能是2到3 N」，并要求松手后由气体推动的回弹（两只气球互相挤压后弹开）同样作为验收项。

    **根因。** 逐边均匀化的目标λ_eq = ℓ_now√(A_eq/A_now)/ℓ0跟着当前周长走，于是「整环周长一起变长」与「弧长在环上重新分配」都不花代价：按压时凹坑需要的那点额外弧长由全环均匀伸长1.26%提供，而目标同步升高1.26%，残差恰好为零。真正抵抗凹陷的两项（张力乘曲率、材料自身的拉伸模量）在原模型里都没有对应的约束，只剩形状匹配β=0.05，实测刚度5.9 N每米（170 mm每牛顿）。

    **做法。** 新增`SoftBalloon.projectMembraneBending`：对每个顶点、每个跨度s（由粗到细的2的幂，上限为最短环顶点数的四分之一），取跨度两端p = i-s与q = i+s，约束两件事，目标都来自「目标形状（关键形态按s_key插值，无关键形态时为参考形状）等比缩放到目标面积」，与当前多边形的凹凸无关：
    - 矢高（弯曲）：顶点相对两端弦的法向偏移，柔度按膜线张力F = 2T(λ_eq)·D标定（张力弦的横向刚度k = F(1/ℓ1 + 1/ℓ2)）。
    - 跨度弦长（拉伸）：两端距离，柔度按材料拉伸模量2T'(λ_eq)·D与跨度的未拉伸弧长标定。只抗拉不抗压（膜受压起皱）。

    多尺度是必须的：单一跨度时局部矢高算子是高通的，宽凹坑是它的慢模态，一次扫掠只收敛不到两成，实测2 cm仍只需0.09 N。由粗到细走一遍等价于多重网格的粗网格修正。

    **稳定性措施（每一条都对应一次本机复现的失败）。**
    (a) 同一跨度内Jacobi累加后一次施加、欠松弛0.3；逐个施加（Gauss-Seidel）的扫掠顺序本身就激励波长2个顶点的锯齿模态，静置气球2 s内抖到12 m/s、边λ到17。
    (b) 缩放比σ按目标形状的面积比推导，不用当前弦长；用当前弦长时顶点在弧上聚拢就能无代价地弯下去（Q44要修的问题在弯曲项上的翻版）。
    (c) 弧长与弦长不能混用：跨度大时圆弧的弧弦比可达1.12，拿材料弧长比目标弦长会给每个顶点一个系统性向外的目标，边λ到9。
    (d) 交界死区：跨度落在气嘴或喉道附近时按`membraneDeadBand`（0.25倍跨度长）容忍偏差。关键形态在这里与平衡形态本来就有毫米级差异（颈根带折角交渲染阶段平滑，决策72）。早先的做法是把交界附近刚度淡出到0，结果颈根成了整只气球唯一的软处，按压主体时形变全跑到颈根、边λ到9.9。
    (e) 喉道区（气嘴、耳脚细颈）不参与：它们的2D剪影由自身λ(Δp)律决定，硬拽向关键形态会让bunny与rabbit-cookie放空后再也充不回来。
    (f) 接近放空时按目标面积线性淡出（`slackAreaFraction` 0.6，smoothstep）：球皮此时是皱的，2D剪影不由它决定。
    (g) 一部分修正当作搬运（`membraneTransport` 0.25，不进入速度回算），相当于给膜的形变模态加阻尼：膜变硬后凹坑模态约60 Hz、阻尼极弱，一次扫掠的近似求解会把能量打进去。
    (h) 顺序：放在`beginSubstep`末尾、接触之前，保持既有优先级「腔面积 > 接触 > 膜」。放在接触之后时膜会把接触的修正顶回去（0.20 m宽的窗口缝里气球停在0.259 m宽，窗口插进球皮3 cm）；放在腔面积之后时按压会把腔面积压掉8%。

    **交互侧配套。** `PhysicsSettings.surfaceForceHandMass`（0.3 kg，只进惯性不受重力）：受力面只有约两克，20 N直接作用其上时一个子步就给它几十米每秒的速度增量，按压穿过对侧球皮、拉扯把整只气球「游」出去（质心到6 m/s）。自平衡的分摊改用气球自身质量（扣掉手的质量），力矩绕质量中心而不是顶点平均（绕顶点平均时Σ(-perp(r)·α·m)不为零，等于每子步注入净力，实测拉扯时气球以1.3 m/s飞出），扣完再收一次净力。子步末把受力面沿受力方向的速度限到`surfaceForceMaxSpeed`，多出的动量按质量还给整只气球。

    **结果（本机实测，`scripts/dev/press_main.swift`，round标准形态侧面、准静态）。** 按压14 N内陷13.3 mm、18 N内陷17.7 mm、**20 N内陷21.0 mm**、22 N内陷23.9 mm，30 N以上向深度上限饱和而不穿透；拉扯20 N外凸27.1 mm。局部刚度由5.9 N每米提高到约1000 N每米（170倍），`surfaceForceNewtons`由0.08 N重标为20 N（加力倍率2.0改1.5）。挤压回弹：拖着一只把角落里的另一只挤住再松手，相对分离速度峰值由0.19 m/s升到0.43 m/s。

    **与物理估算的差距。** 按T≈310 N/m、D≈0.3 m估算，2 cm内陷的力约100到250 N（2D剪影口径下受力面是横贯整只气球深度的一条线）。当前模型的20 N是估算值的十分之一到五分之一。差距来自位置约束每子步的收敛程度：稳态下k_eff = (m/dt²)·γ/(1-γ)，γ是每子步约束被满足的比例，要到物理刚度需要γ≈0.997，即把膜子系统改成带状矩阵的隐式直接解（每子步O(n)）。当前4轮多尺度扫掠对应γ≈0.97。这条路线记在Q44，不在本轮。

    **代价与降级。** 20 / 60 / 200只密排每帧中位数由1.440 / 3.254 / 11.593 ms变为4.846 / 8.580 / 22.288 ms（后两个已含降级）。扫掠次数按气球数降级（架构7.2的L梯度）：不超过24只用4轮，不超过60只用2轮，再多用1轮。

    **参考试验不受影响。** `SolverOptions.membraneBendingScale`默认0，参考试验A到E与资产管线（`balloonc`）走的都是默认值，对照输出除耗时字段外逐位不变，七个形状的`*.balloonmesh`与预览逐位不变。运行时与关键形态的偏离实测：标准与极限形态RMS 0.7到2.2 mm（外接半径差≤1.3%），与修复前同一量级；未充气形态bunny由1.7 mm增至4.2 mm、donut外接半径由-4.7%变为-7.2%（放空后是皱缩的一团，屏幕上不足0.5 mm）。

## 5. P2 详细规格：资产管线balloonc

核心算法已由`BalloonMeshKit`实现（见4.1与10.3）；外围`balloonc`也已于2026-09-15由核心模块agent实现（4.1决策43），七个形状全部生成（round、heart、bunny、donut、treble、notes、rabbit-cookie；treble于2026-09-15随决策67、69收敛）。本节其余为验收口径。

输入：`balloon-assets/<shape>-<color>-front.svg`任选一色（几何相同），可选`balloon-assets/overrides/<shape>.json`。输出：`Resources/meshes/<shape>.balloonmesh`（格式见架构文档第6节）与`data/assets/preview/<shape>-{deflated,standard,max,regions}.png`。

步骤按算法文档5.9的1到8。补充要求：
- SVG解析只处理主体path与结口path；渐变、高光、clipPath留给渲染，管线只输出UV与到边界距离。
- 重采样后检查：无自交、顶点数为设定值、细段每侧≥3边、气嘴区6顶点且唇与结顶点对明确。
- 骨架与区域划分输出人工可读的JSON，供美术审阅与覆盖。
- 三帧形态用P1的求解器准静态生成（极限：充到λ_max；未充气：收缩启发式加松弛）。生成后渲染预览PNG，人工审阅通过才入库。donut的孔在极限时不闭合。
- 面积表65点单调，不单调则报错。
- round与donut先行；treble曾预计需要人工覆盖，实际由内核口径修复后自动收敛（决策67、69）。

验收：7种形状全部生成、预览经需求方或美术审阅通过、`balloonmesh`能被P1的`BalloonBody`加载并在无碰撞环境下稳定悬停60 s。

## 6. P3到P7 要点

- P3渲染：Metal网格形变、均值坐标内部顶点、逐顶点透明度（t = t0/λ²，边缘伪高度）、装饰UV、窗口矩形外投影、λ截断。验收60 Hz下20只GPU≤3 ms。光照放P7。
- P4交互与菜单：需求4.1.1与4.1.3逐项；右键抓取在菜单关闭时释放；框选只做UI。
- P5设置与持久化：需求4.1.4五个页签全部字段与校验；新增两个设置项（大幅变更过渡时长、单次充气平滑时长）；快捷键冲突检测；`balloonctl`命令与查询协议。
- P6系统集成：双层迁移、多显示器五模式、退避概率、性能警报四种后行为、菜单栏图标问题集中排查（Spike A三轮未解，根因未定，不要沿用未证实假设）。
- P7光照：气球间近似光照，可选ScreenCaptureKit采色；单独计量开销。

## 7. 已知陷阱（都是本项目试验里实际发生过的）

- 把标准大小的环配上少量气体作为初始状态会在一个子步内塌缩并搅乱环。初始几何必须与气量一致（`rescaleToGas`或直接从关键形态生成）。
- 初始拉伸比放在压力曲线峰值附近（λ≈1.36）时，两个相连腔哪个先鼓起由数值噪声决定。试验从λ≈1.1起步。
- 一个腔的多边形闭合弦如果穿过自身轮廓，面积会变负、压差读数爆炸。喉道区每侧膜边不足时会发生；自碰撞缺席时也可能发生。
- 共享顶点的多个硬面积约束会因投影顺序留下系统性残差，读数放大后把源腔气体抽干。所以喉道区不带面积约束。
- 非加权或不去动量的形状匹配会让整只气球以每秒几厘米到几十厘米的速度漂移。
- 面积约束柔度取气体刚度看似「更物理」，实际与A_eq重复计入，并在低气压下失效。
- 二分求A_eq每子步做一次在Python里占四分之一成本；Swift实现每帧一次、上帧解作初值。

## 8. 交接与状态更新协议

- 开工：读第1节清单；在`PROJECT_STATUS.md`「当前阶段」下追加一行「<日期> <agent标识> 开始P<n>.<m>」。
- 过程中：新口径问题进`docs/requirements-open-questions.md`（编号续Q36起），按建议默认继续。
- 收工：更新`PROJECT_STATUS.md`（产出、测试结果与时间、未完成项、下一步）、必要时更新`PROJECT_MAP.md`；本地提交；不push。
- 向需求方汇报时：先结论，再证据路径，再待确认项；内部代号必须带实际含义；不主动推荐具体团队或人员作为对接对象。

## 9. 开发分工（需求方2026-09-14确定）

原则：按模块与算法的耦合程度分工。与物理算法和平台层级强耦合的核心模块由设计本方案的agent（下称「核心模块agent」）开发，因为这些模块的正确性依赖第3.2节规则背后的试验经验；其余模块在核心接口冻结后由模块开发agent（下称「模块开发agent」）接手，可以多人并行。模块开发agent在第10节的接口契约之内工作，不改动核心模块的公开接口与3.2的规则；需要改动时在`PROJECT_STATUS.md`提出，由核心模块agent处理。

| 类别 | 模块 | 阶段 | 归属 | 理由 |
|---|---|---|---|---|
| 核心 | `BalloonCore`软体内核全部（P1.1到P1.10） | P1 | 核心模块agent | 数值稳定性依赖3.2的12条规则，任何偏差都会重现已知失败 |
| 核心 | `balloonc`的算法部分：骨架提取、腔与喉道区划分、三帧形态的准静态生成、面积表、均值坐标 | P2 | 核心模块agent | 与内核共用求解器，划分质量直接决定运行时稳定性 |
| 核心 | 渲染几何层：快照到Metal顶点缓冲的转换、均值坐标内部顶点、逐顶点λ与透明度、窗口外投影、λ截断 | P3 | 核心模块agent | 物理与渲染的耦合面，出错表现为穿窗与撕裂 |
| 核心 | `WindowTracker`事件模式与`LayerManager`双层迁移、退避状态机接入 | P6 | 核心模块agent | 平台行为不可靠，Spike A有未解问题 |
| 其余 | `balloonc`的外围：SVG解析、命令行参数、预览PNG、覆盖JSON读取 | P2 | 模块开发agent | 契约见10.3 |
| 其余 | Metal管线外围：着色器骨架、颜色与材质、装饰UV、HDR开关预留 | P3 | 模块开发agent | 在核心模块agent给出的顶点缓冲格式上工作 |
| 其余 | 交互与菜单：`InputRouter`、`ContextMenuController`、框选、右键抓取释放时机 | P4 | 模块开发agent | 只发命令，不碰物理 |
| 其余 | 设置与持久化：`SettingsStore`五个页签、校验、两个新增过渡时长设置项、窗口障碍物过滤与追踪模式设置项、`HotkeyManager`、`IPCServer`与`balloonctl`、`Localization` | P5 | 模块开发agent | 契约见10.4 |
| 其余 | 多显示器五模式的区域计算、`PerformanceMonitor`、性能警报四种后行为、Dock与菜单栏图标开关、登录项 | P6 | 模块开发agent | 在核心模块agent的层级迁移之上 |
| 其余 | 光照：气球间近似光照、每球光源数上限设置、可选窗口采色 | P7 | 模块开发agent | 首发只含气球间光照（Q35） |
| 其余 | 测试脚手架扩展、`data/perf/`记录、文档维护 | 全程 | 模块开发agent | 按第2节规范 |

顺序：核心模块agent先完成P1，再完成P2与P3的核心部分并冻结第10节接口；此后模块开发agent并行推进P2外围、P3外围、P4、P5；P6由核心模块agent做核心部分、模块开发agent做其余部分；P7最后。

## 10. 接口契约（模块开发agent据此工作；核心模块agent在P1到P3完成时冻结并逐项核对）

以下用契约语言描述名称、字段、单位与不变量。10.1已于2026-09-14按P1实现逐项核对并冻结为v1.0（差异与补充见10.6）；10.2、10.3待P3、P2核心完成时冻结。冻结后任何改动都要在10.6记录版本。

### 10.1 `BalloonCore`公开API（P1交付）

- `PhysicsWorld`：`init(settings: PhysicsSettings, rng: RandomSource)`；`step(realElapsed: Double, obstacles: ObstacleSnapshot, commands: [WorldCommand]) -> WorldSnapshot`。`realElapsed`为真实经过秒数，内部乘时间速度、切子步。除`step`外没有任何会改变世界状态的方法。
- `PhysicsSettings`：与技术架构第5节映射表一一对应的值类型，全部SI单位；由模块开发agent的`SettingsStore`换算后整包传入，`step`时若与上次不同则触发过渡（Q20、Q21）。
- `ObstacleSnapshot`：`timestamp`、`displays: [DisplayRegion]`（允许区域，米）、`windows: [WindowObstacle]`（`id`、`frame`、`previousFrame`、`velocity`、`layer`、`cornerRadius`，米），由`WindowTracker`按设置过滤后提供。
- `WorldCommand`：枚举。`addBalloon(shape, color, count)`、`removeBalloon(id)`、`inflate(id, mode)`（`once` / `toStandard` / `toMax` / `deflateOnce` / `toEmpty`）、`setGas(id, species)`、`setNextGas(species)`、`autoInflate(id, on)`、`openNozzle(id)` / `tieNozzle(id)`、`grabBegin(id, worldPoint)` / `grabMove(worldPoint)` / `grabEnd`、`dragBegin` / `dragMove` / `dragEnd`、`pin(id, worldPoint)` / `unpin(id)`、`connect(idA, idB)` / `connectToWindow(id, windowId, localPoint)` / `bindForever([id])` / `disconnect(id)`、`pause` / `resume`、`selectionChanged([id])`。UI层不得绕过命令直接改状态。
- `WorldSnapshot`：`tick`、`simTime`、`balloons: [BalloonSnapshot]`、`connections`、`sharedNozzleNodes`、`isPaused`、`effectiveTimeScale`。`BalloonSnapshot`：`id`、`shape`、`color`、`layer`（`.behind` / `.normal` / `.front`）、`vertices: [SIMD2<Float>]`（米，世界坐标）、`lambdaPerVertex: [Float]`（已做喉道插值与λ_max截断）、`regionShape: [Float]`（各区域s_key）、`nozzle`（基点、轴向、是否打结、唇宽）、`contactNormals`（渲染外投影用）、`isSelected`、`isGrabbed`、`pressureDeltaPa`（显示用）。快照是不可变值类型，渲染与UI只读。
- 不变量：`BalloonCore`不import AppKit、Metal、CoreGraphics；所有随机来自注入的`RandomSource`；同一命令序列与同一障碍物序列产生逐位相同的快照。

### 10.2 渲染几何层交付物（P3核心模块agent部分）

- `BalloonMeshBuffers`：给定`BalloonSnapshot`与其`balloonmesh`资产，输出每帧顶点缓冲（位置、UV、λ、到边界距离、区域s_key）与固定索引缓冲；内部顶点由均值坐标生成；窗口外投影与λ截断在此完成。模块开发agent的着色器只消费这些缓冲。**v1.0（2026-09-15，`Sources/BalloonCore/BalloonMeshBuffers.swift`）**：`BalloonMeshBuffers.indexBuffer(for: asset) -> [UInt32]`（每资产一次）；`BalloonMeshBuffers.build(snapshot:asset:windows:indices:) -> BalloonMeshBuffers`，其`vertices: [Vertex]`每项含`position: SIMD2<Float>`（米，世界坐标）、`uv: SIMD2<Float>`、`lambda: Float`（≤λ_max）、`boundaryDistance: Float`（边界0、最深1）、`regionShape: Float`（s_key）；边界顶点在前（与快照同序）、内部顶点在后（与资产`interior.interiorPoints`同序）；`indices`为逆时针三角形；`balloonID`与`layer`透传。窗口外投影只对快照`contactNormals`中带`windowID`且仍在该窗口内的顶点沿接触法向推到窗口SDF零等值线外1e-4 m。相机（米到像素、显示器原点）与颜色属渲染管线外围。
- 每显示器每层一个`CAMetalLayer`的创建与归属切换属核心模块agent；模块开发agent负责管线状态、材质与颜色、装饰、光照。

### 10.3 `balloonc`契约（P2）

- 核心模块agent交付库目标`BalloonMeshKit`：`partition(outline, holes, nozzleHint, overrides) -> RegionPlan`、`generateKeyframes(plan, law) -> Keyframes`、`buildAreaTables`、`buildInterior`；输入输出均为纯几何值类型（米）。**P2核心实现（2026-09-15）对应的公开API**：`Partitioner.partition(OutlineInput, overrides: PartitionOverrides, options: Partitioner.Options) throws -> RegionPlan`（`OutlineInput`含`outer`逆时针、`holes`、`NozzleHint(base, direction)`；重采样在内部完成，气嘴基点会落在顶点`n-1`与`0`之间）、`KeyframeGenerator.generate(plan:law:options:) -> Keyframes`、`AreaTableBuilder.build(plan:keyframes:) throws -> [AreaTable]`（不单调抛`areaTableNotMonotonic`）、`Triangulator.build(positions:loops:options:) throws -> InteriorMesh`、一站式`MeshPipeline.build(shape:input:...) throws -> (asset, plan)`，以及加载端`MeshInstantiation.makeBalloon(asset:law:) -> (SoftBalloon, GasNetwork)`（装上`KeyframeSet`使形状匹配按面积表反查s_key混合三帧）。资产结构`BalloonMeshAsset`见技术架构第6节v1.1。模块开发agent的`balloonc`只需：解析SVG为米制轮廓与孔（外环任意方向，内部会整理）、从结口装饰path取`NozzleHint`、读覆盖JSON成`PartitionOverrides`、调用`MeshPipeline.build`、`asset.jsonData()`写文件、按`plan.warnings`报错、渲染预览PNG。
- 模块开发agent交付可执行`balloonc`：SVG解析为轮廓与结口路径、命令行参数、覆盖JSON读取、调用上述库、写出`*.balloonmesh`（格式见技术架构第6节）与预览PNG、失败时的可读报错。

### 10.4 设置与命令协议（P5）


2026-09-15补充：交互修饰键绑定`InteractionBindings`（按压、拉扯、加力附加键、右键菜单，决策76）与力度相关的`PhysicsSettings.surfaceForceNewtons`等五项都需要设置项；`PhysicsSettings.autoTieOnInflate: Bool`（充气时自动打结，默认true，决策71）需要一个勾选框；`PhysicsSettings.shapeSizeScale: [String: Double]`（按形状的尺寸倍率，Q41，决策53）已在内核实现，设置页按形状给浮点数即可；「过充恢复速率」设置页改为「恢复到标准所需秒数」输入并换算为滑杆值（Q40已确认）。
- `SettingsStore`产出`AppSettings`（UI层）与`PhysicsSettings`（物理层）两份值类型，换算规则以技术架构第5节为准；校验规则：全角转半角、非法输入回退到上次有效值、范围裁剪。
- `balloonctl`协议：Unix域套接字，每行一个JSON对象，`{"cmd": <WorldCommand名>, ...参数}`与`{"query": "state" | "settings" | "performance"}`；回复同样一行JSON。命令名与`WorldCommand`枚举一致，新增命令需先在10.1登记。
- 新增设置项必须同时出现在：技术架构第5节映射表、`AppSettings`、`PhysicsSettings`（如涉及物理）、持久化JSON、设置界面、`balloonctl`的`settings`查询。

### 10.6 冻结记录

**10.1 v1.0（2026-09-14，P1完成时核对）。** 以`Sources/BalloonCore/`的公开声明为准，与上文契约语言的差异如下：
- `PhysicsWorld.init(settings:rng:)`与`step(realElapsed:obstacles:commands:) -> WorldSnapshot`按契约实现。设置整包不是`step`参数，而是命令`WorldCommand.applySettings(PhysicsSettings)`（保持「除`step`外没有改状态方法」）；`PhysicsWorld.settings`与`currentEnvironment`为只读；`debugBody(of:)`为只读诊断入口，渲染与UI不得使用。
- `PhysicsSettings`字段：`ambientPressure` `ambientMedium` `gravity`（带符号） `softness` `timeScale` `majorChangeTransitionDuration` `singlePuffSmoothingDuration` `allowOverInflation` `overInflationRecoverySlider` `overInflationRecoveryLocation` `singleInflateVolume` `singleDeflateVolume`（m³） `inflatePlacement` `deflatePlacement` `skinLeakEnabled` `skinLeakRate` `nozzleLeakEnabled` `nozzleLeakRate`（m³/s） `autoInflatePlacement` `autoInflateRate` `gasFlowConductanceScale` `maxSqueezeSlider` `retreatBehindEnabled` `retreatBehindProbability` `retreatFrontEnabled` `retreatFrontProbability` `maxBalloonCount` `boundaryMode` `balloonFrictionSlider` `windowFrictionSlider` `rubberBandStiffness`；全部SI，滑块保留0到100原值由世界内部映射。`Codable`。
- `ObstacleSnapshot`：`timestamp` `displays: [DisplayRegion]`（`id` `frame`） `windows: [WindowObstacle]`（`id` `frame` `previousFrame` `velocity` `layer` `cornerRadius`），米。`layer`表示该窗口阻挡的气球层级，普通应用窗口为`.normal`。
- `WorldCommand`与契约一致，差异：`inflate(id:mode:cursor:)`多一个`cursor: Vector2?`（「鼠标位置」充放气需要）；`dragBegin(id:worldPoint:)` `dragMove(worldPoint:)` `dragEnd`；新增`setColor(id:color:)`与`applySettings(_:)`；`connectToWindow(id:windowID:localPoint:)`的`localPoint`为点击点相对窗口矩形原点的偏移（米），世界自行求边界交点。`Codable`（`balloonctl`协议可直接映射）。
- `WorldSnapshot`：`tick` `simTime` `balloons` `connections: [ConnectionSnapshot]` `sharedNozzleNodes: [SharedNozzleNodeSnapshot]` `isPaused` `effectiveTimeScale`，新增`stepDuration`（墙上时钟耗时，确定性比较时忽略）。
- `BalloonSnapshot`：契约字段全部实现（`vertices: [SIMD2<Float>]` `lambdaPerVertex` `regionShape` `nozzle: NozzleSnapshot` `contactNormals: [ContactNormalSnapshot]` `isSelected` `isGrabbed` `pressureDeltaPa`），新增`isPinned` `isAutoInflating` `totalMoles` `dominantSpecies` `centroid`供菜单启用状态与命中测试使用。
- 类型名：`BalloonID = Int`；`BalloonShape`（与`balloon-assets/manifest.json`一致，`rabbitCookie`的rawValue为`rabbit-cookie`）；`BalloonColor`（`key`与sRGB分量）；`BalloonLayer`（`.behind` `.normal` `.front`）；`InflateMode`（`.once` `.toStandard` `.toMax` `.deflateOnce` `.toEmpty`）。
- 不变量已由测试覆盖：无AppKit/Metal/CoreGraphics依赖（`BalloonCore`只import Foundation）；随机全部来自`RandomSource`；同一命令与障碍物序列产生逐位相同快照（`WorldTests.testDeterministicTrajectories`）。
- **v1.1（2026-09-15，P3几何层）**：新增`WorldCommand.registerMesh(BalloonMeshAsset)`，登记后`addBalloon`该形状用资产几何（未登记退回程序化圆形，`BalloonSnapshot.vertices`的顶点数随资产变化，渲染须以资产的`vertexCount`为准）；`BalloonMeshAsset`及其子类型移入`BalloonCore`（`Sources/BalloonCore/MeshAsset.swift`），`BalloonMeshKit`只保留算法。

### 10.5 变更流程

- 模块开发agent认为契约缺项或有误：在`PROJECT_STATUS.md`「接口变更请求」小节登记（编号IF-1起），说明缺什么、为什么、建议改法；不自行改动核心模块。
- 核心模块agent处理后在本节更新契约并标注版本与日期。

## 11. 命令速查

```bash
# 默认值与压力曲线（Python 3，需numpy与matplotlib）
python3 scripts/physics/derive_defaults.py
# 数值试验A到E，约15秒，重写data/physics/xpbd-experiment-results.json与plots/
python3 scripts/physics/xpbd_ring_experiment.py
# Swift单元测试（47项：Spike A回归、参考对照A到E、形状、气体网络、接触、静压、附着、软体世界）；本机debug约12 s
cd ~/Documents/Dev/BalloonBoard && swift test --disable-sandbox
# 参考对照报告（每次改动物理代码后重跑）：合并BalloonCore为单文件 → swiftc -O → 跑A到E → 对照Python
python3 scripts/dev/amalgamate.py                                        # 生成data/tests/amalgam.swift（含全部源文件与harness）
swiftc -O data/tests/amalgam.swift -o /tmp/harness && /tmp/harness A B C D E --time > data/tests/swift-reference-run-YYYY-MM-DD.json
python3 scripts/dev/compare_reference.py data/tests/swift-reference-run-YYYY-MM-DD.json -o data/tests/p1-reference-comparison.md
#   （无本机工具链时仍可把amalgam.swift提交到Compiler Explorer：编译器swift62，参数-O，勾选执行）
# 密排试验与每帧耗时基准（P1.9，3.4协议）：release构建，20/60/200只各60 s，写data/perf/
swift build -c release && .build/release/balloonbench --count 20,60,200 --seconds 60 --out data/perf
# 局部刚度标定（决策79、Q44）：合并BalloonCore加按压harness，量力度到内陷、充放气循环、挤压回弹、与关键形态的偏离
python3 scripts/dev/amalgamate.py --harness scripts/dev/press_main.swift -o /tmp/press.swift && swiftc -O /tmp/press.swift -o /tmp/press
/tmp/press --quasi 14 20 22      # 按压力度（N）到内陷（mm），准静态斜坡；加--pull量拉扯
/tmp/press --idle                # 静置稳定性对不同强度倍率的扫描
/tmp/press --cycle bunny         # 充到极限/标准/放空/重新充气的单帧形变位移
/tmp/press --keyframes           # 七个形状的运行时形态与资产关键形态的逐顶点偏离
/tmp/press --bounce              # 挤压后松手的回弹（相对分离速度）
# 资产管线：由balloon-assets/*.svg生成Resources/meshes/*.balloonmesh、data/assets/preview/*.png与data/assets/balloonc-report.md
swift build -c release && .build/release/balloonc --all
.build/release/balloonc treble --trace                                   # 单个形状并逐帧打印极限形态生成的面积、压力、边λ
# App（P3接入版：软体世界 + 占位绘制 + 追踪线程）；构建、打包、启动
./scripts/run_app.sh
# Q31实测：只跑窗口追踪线程60 s并把CPU占用写到data/perf/tracking-<mode>-<日期>.csv（event需先在系统设置授权辅助功能）
./scripts/build_app.sh debug && build/BalloonBoard.app/Contents/MacOS/BalloonBoard --measure-tracking polling 60
build/BalloonBoard.app/Contents/MacOS/BalloonBoard --measure-tracking event 60
# 原型构建与启动（仅Spike A，不代表最终视觉）
./scripts/run_app.sh
```
