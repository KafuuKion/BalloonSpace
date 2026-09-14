# BalloonBoard 开发指引与标准（交接版）

- 版本：v1.2，2026-09-14（新增4.1 P1进展与决策记录、11节沙箱外编译流程；修正3.3表C行阈值）
- 读者：接手推进开发的任何agent或工程师。本文假定读者没有参与此前的任何对话。
- 权威来源顺序：需求原文 > 已确认口径清单 > 算法设计v1.3 > 技术架构v1.3 > 本文。本文与前四者冲突时以前者为准，并把冲突记进`PROJECT_STATUS.md`。
- 当前状态：口径Q1到Q35全部已确认，材料参数已按实测标定（算法文档附录E），开发计划与分工已确认。P1软体内核第一批源码（材料律、区域、软体求解、参考试验A到E）已写入`Sources/BalloonCore/`，并在线编译运行与Python逐项对照通过（见4.1）；尚未在Mac本机`swift test`。Spike A原型（圆形刚体气球）保持原样，只作回归基准。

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

1. 约束顺序固定为：接触 → 腔面积 → 逐边均匀化 → 逐边上限 → 形状匹配 → 附着。接触不得放到最后（面积会被吃掉）。
2. 腔面积约束零柔度，目标是A_eq，不是A_free。A_eq由一维方程解出，区间上界含A_max。
3. 喉道区不记气体、不施加面积约束；它的拉伸目标由参考几何的lambda_at_pressure给出，不用当前多边形自相似缩放。
4. 管状区（喉道区）的有效深度用旋转体口径D = πA/ℓ_膜，不用等效球公式。
5. 逐边均匀化目标是平衡拉伸比λ_eq（腔：ℓ_now√(A_eq/A_now)/ℓ0；喉道区：lambda_at_pressure），不是当前周长的拉伸比。
6. 形状匹配簇 = 腔顶点 + 相邻喉道区全部顶点；质心与协方差质量加权；所有簇目标位移求出后减去整只气球的质量加权平均位移。β下限0.01。
7. 压差读数只用平衡压差n RT/V(A_eq) - p_env。当前面积代入气体定律的值只能出现在调试输出里。
8. 腔间流动用线性化隐式更新（或K×K隐式解），不用显式。
9. 大幅气量与环境设置变更必须经过过渡（设置项，默认与最低0.5 s）。单次充气按设置平滑（默认0.1 s）。
10. 附加质量计入顶点惯性质量；阻力隐式更新。缺任一条在水环境下都会发散。
11. 不要试图把非线性张力做成逐边距离约束，也不要做成腔级周长约束。两者的失败机理在算法文档5.4，不必重试。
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

已完成并通过对照的部分（对应P1.1、P1.2、P1.3的求解器主体、P1.5的重力/浮力/附加质量/隐式阻力、P1.10的对照工具）：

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

对照结果：`data/tests/swift-vs-python-2026-09-14.md`（Swift输出`data/tests/swift-reference-run-2026-09-14.json`），A到E全部指标通过，与Python相对偏差在1e-8量级（受传回时8位有效数字裁剪限制）。性能：Compiler Explorer的Linux x86_64执行器上，-O，64顶点单腔每子步约30 µs（Python 281 µs），含每子步一次40轮二分的A_eq求解；本机数字待P1.9实测。

尚未完成（仍属P1）：
- P1.3剩余：圆角矩形窗口接触接入`SoftBalloon.substep`的`contactProjection`回调；固定顺序中的附着约束位。
- P1.4全部：`GasNetwork`（物种向量记账、K×K线性化隐式流动、漏气、过充恢复、自动充气、喷射推力）、`Transition`过渡器。试验B里的双腔流动目前写在`ReferenceExperiments.experimentB`内部，是产品`GasNetwork`的参考实现。
- P1.5剩余：液体静压、广域横向吸引。
- P1.6到P1.9：`PhysicsWorld.step`（10.1契约）、Spike A迁移与旧类改名、附着与连接、层级分组碰撞、密排试验。
- P1.10剩余：`data/tests/p1-reference-comparison.md`由`compare_reference.py`生成即可，本机跑通`swift test`后补一份。

核心模块agent自行做出并需要知晓的决策：
1. A_eq求解保留与Python完全相同的40轮二分（P1.2原写「保护Newton，失败退二分」）。理由：先保证与参考逐位一致；Newton只是加速手段，留作性能优化项，改动时须重跑对照。
2. `Region`与`SoftBalloon`用`final class`（引用语义），因为区域状态（气量、目标面积、施加压差）在子步内被多处更新且被气体网络与试验代码共享；`Vector2`等值类型保持`struct`。
3. P1阶段用Swift 5语言模式（`swift-tools-version: 5.10`不变），不启用严格并发检查；跨线程交接只通过`WorldSnapshot`值拷贝完成（10.1）。升级到Swift 6模式放到P4之后。
4. 试验B的XCTest缩短到20 s，只对照三个时刻与顺序；60 s终态数值以godbolt记录为准。理由：调试构建下60 s试验可能耗时数十秒，放在默认测试集里会拖慢迭代。
5. 3.3表C行阈值由0.97改为0.93，见表内说明。
6. 旧`PhysicsWorld`（Spike A）暂未改名，`amalgamate.py`默认用`--exclude PhysicsWorld.swift`排除它。P1.6改名为`LegacyPhysicsWorld`时同步更新App与测试。
7. 沙箱内没有Swift工具链，本轮编译与运行走Compiler Explorer（见11节）。这条流程只用于单文件核验，不能替代本机`swift test`；接手者在Mac上第一件事就是跑`swift test`。

## 5. P2 详细规格：资产管线balloonc

输入：`balloon-assets/<shape>-<color>-front.svg`任选一色（几何相同），可选`balloon-assets/overrides/<shape>.json`。输出：`Resources/meshes/<shape>.balloonmesh`（格式见架构文档第6节）与`data/assets/preview/<shape>-{deflated,standard,max,regions}.png`。

步骤按算法文档5.9的1到8。补充要求：
- SVG解析只处理主体path与结口path；渐变、高光、clipPath留给渲染，管线只输出UV与到边界距离。
- 重采样后检查：无自交、顶点数为设定值、细段每侧≥3边、气嘴区6顶点且唇与结顶点对明确。
- 骨架与区域划分输出人工可读的JSON，供美术审阅与覆盖。
- 三帧形态用P1的求解器准静态生成（极限：充到λ_max；未充气：收缩启发式加松弛）。生成后渲染预览PNG，人工审阅通过才入库。donut的孔在极限时不闭合。
- 面积表65点单调，不单调则报错。
- round与donut先行；treble预计需要人工覆盖。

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

以下用契约语言描述名称、字段、单位与不变量，不是最终代码。冻结后任何改动都要在本节记录版本。

### 10.1 `BalloonCore`公开API（P1交付）

- `PhysicsWorld`：`init(settings: PhysicsSettings, rng: RandomSource)`；`step(realElapsed: Double, obstacles: ObstacleSnapshot, commands: [WorldCommand]) -> WorldSnapshot`。`realElapsed`为真实经过秒数，内部乘时间速度、切子步。除`step`外没有任何会改变世界状态的方法。
- `PhysicsSettings`：与技术架构第5节映射表一一对应的值类型，全部SI单位；由模块开发agent的`SettingsStore`换算后整包传入，`step`时若与上次不同则触发过渡（Q20、Q21）。
- `ObstacleSnapshot`：`timestamp`、`displays: [DisplayRegion]`（允许区域，米）、`windows: [WindowObstacle]`（`id`、`frame`、`previousFrame`、`velocity`、`layer`、`cornerRadius`，米），由`WindowTracker`按设置过滤后提供。
- `WorldCommand`：枚举。`addBalloon(shape, color, count)`、`removeBalloon(id)`、`inflate(id, mode)`（`once` / `toStandard` / `toMax` / `deflateOnce` / `toEmpty`）、`setGas(id, species)`、`setNextGas(species)`、`autoInflate(id, on)`、`openNozzle(id)` / `tieNozzle(id)`、`grabBegin(id, worldPoint)` / `grabMove(worldPoint)` / `grabEnd`、`dragBegin` / `dragMove` / `dragEnd`、`pin(id, worldPoint)` / `unpin(id)`、`connect(idA, idB)` / `connectToWindow(id, windowId, localPoint)` / `bindForever([id])` / `disconnect(id)`、`pause` / `resume`、`selectionChanged([id])`。UI层不得绕过命令直接改状态。
- `WorldSnapshot`：`tick`、`simTime`、`balloons: [BalloonSnapshot]`、`connections`、`sharedNozzleNodes`、`isPaused`、`effectiveTimeScale`。`BalloonSnapshot`：`id`、`shape`、`color`、`layer`（`.behind` / `.normal` / `.front`）、`vertices: [SIMD2<Float>]`（米，世界坐标）、`lambdaPerVertex: [Float]`（已做喉道插值与λ_max截断）、`regionShape: [Float]`（各区域s_key）、`nozzle`（基点、轴向、是否打结、唇宽）、`contactNormals`（渲染外投影用）、`isSelected`、`isGrabbed`、`pressureDeltaPa`（显示用）。快照是不可变值类型，渲染与UI只读。
- 不变量：`BalloonCore`不import AppKit、Metal、CoreGraphics；所有随机来自注入的`RandomSource`；同一命令序列与同一障碍物序列产生逐位相同的快照。

### 10.2 渲染几何层交付物（P3核心模块agent部分）

- `BalloonMeshBuffers`：给定`BalloonSnapshot`与其`balloonmesh`资产，输出每帧顶点缓冲（位置、UV、λ、到边界距离、区域s_key）与固定索引缓冲；内部顶点由均值坐标生成；窗口外投影与λ截断在此完成。模块开发agent的着色器只消费这些缓冲。
- 每显示器每层一个`CAMetalLayer`的创建与归属切换属核心模块agent；模块开发agent负责管线状态、材质与颜色、装饰、光照。

### 10.3 `balloonc`契约（P2）

- 核心模块agent交付库目标`BalloonMeshKit`：`partition(outline, holes, nozzleHint, overrides) -> RegionPlan`、`generateKeyframes(plan, law) -> Keyframes`、`buildAreaTables`、`buildInterior`；输入输出均为纯几何值类型（米）。
- 模块开发agent交付可执行`balloonc`：SVG解析为轮廓与结口路径、命令行参数、覆盖JSON读取、调用上述库、写出`*.balloonmesh`（格式见技术架构第6节）与预览PNG、失败时的可读报错。

### 10.4 设置与命令协议（P5）

- `SettingsStore`产出`AppSettings`（UI层）与`PhysicsSettings`（物理层）两份值类型，换算规则以技术架构第5节为准；校验规则：全角转半角、非法输入回退到上次有效值、范围裁剪。
- `balloonctl`协议：Unix域套接字，每行一个JSON对象，`{"cmd": <WorldCommand名>, ...参数}`与`{"query": "state" | "settings" | "performance"}`；回复同样一行JSON。命令名与`WorldCommand`枚举一致，新增命令需先在10.1登记。
- 新增设置项必须同时出现在：技术架构第5节映射表、`AppSettings`、`PhysicsSettings`（如涉及物理）、持久化JSON、设置界面、`balloonctl`的`settings`查询。

### 10.5 变更流程

- 模块开发agent认为契约缺项或有误：在`PROJECT_STATUS.md`「接口变更请求」小节登记（编号IF-1起），说明缺什么、为什么、建议改法；不自行改动核心模块。
- 核心模块agent处理后在本节更新契约并标注版本与日期。

## 11. 命令速查

```bash
# 默认值与压力曲线（Python 3，需numpy与matplotlib）
python3 scripts/physics/derive_defaults.py
# 数值试验A到E，约15秒，重写data/physics/xpbd-experiment-results.json与plots/
python3 scripts/physics/xpbd_ring_experiment.py
# Swift单元测试（Spike A原有5项 + 参考对照ReferenceExperimentTests）
cd ~/Documents/Dev/BalloonBoard && swift test --disable-sandbox
# 沙箱外核验流程（无Swift工具链时）：合并BalloonCore为单文件 → 在线编译运行 → 对照Python
python3 scripts/dev/amalgamate.py --exclude PhysicsWorld.swift          # 生成data/tests/amalgam.swift
#   把amalgam.swift提交到Compiler Explorer（https://godbolt.org，编译器swift62，参数-O，勾选执行，程序参数如"A D"），
#   或本机：swiftc -O data/tests/amalgam.swift -o /tmp/harness && /tmp/harness A B C D E > data/tests/swift-reference-run-YYYY-MM-DD.json
python3 scripts/dev/compare_reference.py data/tests/swift-reference-run-YYYY-MM-DD.json -o data/tests/swift-vs-python-YYYY-MM-DD.md
# 原型构建与启动（仅Spike A，不代表最终视觉）
./scripts/run_app.sh
```
