# BalloonSpace 技术架构

> 〔2026-12-07 状态注〕2026-09-14 的架构稿（v1.3）。只有第 5 节「设置→物理参数」表仍在维护（最近一次 2026-12-06）；其余各节记的是当时的模块与计划，第 10 节 P0–P7 计划已被 2D 接续线取代（PROJECT_STATUS.md）。现行模块以 Package.swift 为准：另有 BalloonWorld2、OrientationEnvironment、balloonctl、sidepress-probe，没有 balloonc 目标；Package 用 Swift 5 语言模式（tools 5.10）。文中「开发指引4.1/10.1」指 docs/handoff/entry-history-20261116/docs/development-guide.md。

- 版本：v1.3（2026-09-14，吸收Q31到Q35平台决策；开发计划与分工已确认，执行指引见`docs/development-guide.md`）
- 状态：设计稿。物理算法细节见`docs/physics-algorithm-design.md`；平台可行性结论沿用`docs/macos26-feasibility.md`与Spike A实测。本文回答「模块怎么切、数据怎么流、设置怎么落到参数、资产是什么格式、先做什么」。
- 明确不在本文范围：光照与材质渲染算法、设置界面视觉设计、Windows移植细节。

## 1. 技术栈与平台决定

| 层 | 选择 | 理由 |
|---|---|---|
| 语言 | Swift 6，Swift Package | 现有Spike A即此结构；`BalloonCore`无UI依赖可单元测试，并作为未来跨平台核心 |
| 窗口与生命周期 | AppKit | 需要无边框、穿透、多层级、多显示器透明窗口，AppKit控制力最完整 |
| 设置界面 | SwiftUI窗口，普通层级，出现在Dock | 需求4.1.2 |
| 渲染 | Metal，每块显示器每层一个`CAMetalLayer` | 动态形变网格、逐顶点透明度、后续HDR |
| 窗口几何 | Core Graphics窗口列表 + 辅助功能事件，低频全量校准 | 可行性调研结论，Spike A验证30 Hz轮询可用。Q31：首次运行说明后请求辅助功能授权，拒绝则退回30 Hz轮询并在设置提供再次授权入口；P6实测若事件模式CPU明确更低则默认采用事件模式 |
| 可选采色 | ScreenCaptureKit低分辨率、5到15 Hz | 只在用户开启「窗口参与光照」时启用 |
| 持久化 | JSON文件（设置、颜色配置、气球快照）置于Application Support | 便于CLI读写与其他Agent检查 |
| CLI | 独立可执行`balloonctl`，经本机Unix域套接字与主进程通信 | 需求4.3.1「支持CLI以便其他应用控制」 |
| 资产管线 | 独立命令行`balloonc`（Swift），输出`*.balloonmesh` | 运行时不解析SVG |

## 2. 进程与线程

```mermaid
flowchart LR
  subgraph App[BalloonSpace.app主进程]
    UI[主线程：AppKit窗口、菜单、右键菜单、设置SwiftUI、快捷键]
    WT[窗口追踪线程：CG窗口列表轮询 + AX事件 → 障碍物快照]
    PH[物理线程：固定子步时钟 → 世界快照]
    RD[渲染：每显示器每层CAMetalLayer，CVDisplayLink驱动]
    IPC[IPC线程：Unix域套接字，接受balloonctl命令]
    PM[性能监视：CPU/GPU采样、警报状态机]
  end
  CLI[balloonctl] --> IPC
  WT -- 障碍物快照(三缓冲) --> PH
  UI -- 命令队列(无锁) --> PH
  IPC -- 命令队列 --> PH
  PH -- 世界快照(三缓冲) --> RD
  PH -- 状态事件 --> UI
  PM -- 减速/暂停/中止/退出 --> UI
```

线程间只传不可变快照或命令，物理线程是唯一写世界状态的线程。命令包括：新增/移除气球、充放气、气体更换、连接、抓取开始/移动/结束、暂停、设置变更（整包）。

## 3. 模块划分

### 3.1 BalloonCore（纯Swift，无平台依赖）

| 子模块 | 职责 | 关键类型 |
|---|---|---|
| Geometry | 向量、矩形、圆角矩形SDF、多边形面积、均值坐标求值 | `Vector2` `BoardRect` `RoundedRectSDF` |
| Material | 张力律T(λ)、压力曲线、柔软度映射、面积表反查 | `LatexLaw` `SoftnessMapping` |
| Gas | 物种表、腔气体记账、A_eq求解（保护Newton）、喉道区拉伸目标、腔间隐式流动（K×K）、漏气、喷射、液面求解、气量与设置变更的过渡调度 | `GasSpecies` `ChamberGas` `ThroatRegion` `GasNetwork` `Transition` |
| SoftBody | 顶点环、腔、喉道区、气嘴、关键形态混合、重叠簇形状匹配（质量加权、去动量）、均匀化到平衡拉伸比、上限、刚体模式冻结 | `BalloonBody` `Chamber` `ThroatRegion` `KeyframeBlend` |
| Contacts | 空间网格、顶点对胶囊、顶点对圆角矩形、扫掠、库仑摩擦 | `SpatialHash` `ContactSolver` |
| Attachments | 抓取、贴住、橡皮筋、共享气嘴粒子、打结 | `Attachment` `SharedNozzleNode` |
| World | 子步循环、约束顺序、外力、边界模式、退避状态机、休眠、LOD | `PhysicsWorld` `RetreatStateMachine` |
| Snapshot | 渲染快照与序列化（气球数、气量、颜色、类型、连接） | `WorldSnapshot` `PersistedWorld` |

Spike A的圆形刚体世界已改名`LegacyPhysicsWorld`（P1.6，2026-09-14）保留为L4最低档与回归测试基准；软体世界`PhysicsWorld`按开发指引10.1契约实现，退避状态机（`RetreatStateMachine`）与采样间扫掠已迁入。P1实现与本表的对应：Gas → `GasMixture` `GasNetwork` `JetState` `GasRamp`（`Transition.swift`承担设置过渡）；SoftBody → `SoftBalloon` `Region` `NozzleDescriptor`（关键形态混合待P2）；Contacts → `SpatialHash` `ContactSolver`；Attachments → `SoftAnchor` `PointAttachment` `RubberBand` `SharedNozzleNode`；World → `PhysicsWorld` `RetreatStateMachine`（休眠与LOD未做）；Snapshot → `WorldSnapshot`系列（`PersistedWorld`属P5）。

### 3.2 BalloonSpace（AppKit应用）

| 模块 | 职责 |
|---|---|
| `AppDelegate` / `AppState` | 生命周期、Dock与菜单栏图标开关、登录项、语言 |
| `DisplayManager` | 枚举显示器、物理尺寸、缩放比、插拔与分辨率变化、五种多显示器模式的允许区域 |
| `LayerManager` | 每显示器三张透明穿透表面（后方 = 桌面层 + 1、窗口层 = 浮动、前方 = 状态栏 - 1），各持一个`CAMetalLayer`；按快照里每只气球的`layer`在帧边界迁移绘制归属；Space、全屏、Stage Manager下的可见性策略。2026-09-15已实现表面创建、归属切换与CoreGraphics占位绘制（`Sources/BalloonSpace/LayerManager.swift`） |
| `WindowTracker` | 独立线程：30 Hz轮询或辅助功能事件触发 + 2 Hz校准（Q31，2026-09-15已实现，事件模式待授权实测）；输出米制`ObstacleSnapshot`（含`layer`、圆角、上一矩形与速度）；障碍物过滤按设置项「窗口障碍物过滤」逐类别判定（Q32，待P5），自身表面始终排除 |
| `InputRouter` | 命中测试（先AABB，再点在多边形内），左键/右键/拖动/框选分派；不在气球上的事件不捕获 |
| `ContextMenuController` | 需求4.1.3全部菜单项与二级/三级菜单，启用状态由世界快照决定 |
| `HotkeyManager` | 全局快捷键注册、冲突检测与高亮、非全局时的本地响应 |
| `SettingsStore` | 设置模型、校验（全角转半角、非法输入回退）、持久化、变更广播 |
| `Renderer` | Metal管线、三角化与均值坐标顶点生成、逐顶点透明度、装饰UV、光照（另文）、残余穿透的渲染期矫正、HDR开关预留 |
| `PerformanceMonitor` | CPU/GPU占用采样、>100%阈值、缓冲计时、四种后行为、系统通知 |
| `IPCServer` | 套接字协议（JSON行），命令与查询 |
| `Localization` | 中英日字串、跟随系统 |

### 3.3 balloonc（离线资产管线）

输入：`balloon-assets/<shape>-<color>-front.svg`（主体 = 面积最大的填充path，孔 = 主体内的其他填充path，结口装饰 = 面积最小且小于外接框5%的填充path；支持M/L/H/V/C/Q/Z与translate/scale/rotate）、可选覆盖JSON`balloon-assets/overrides/<shape>.json`（字段见`Sources/balloonc/main.swift`的`OverridesFile`：重采样点数、扇区数、显式喉道两侧区间、按区域预拉伸比、按区域球皮厚度因子、米每像素、合成颈尺寸）。输出：`Resources/meshes/<shape>.balloonmesh`、预览PNG`data/assets/preview/<shape>-{regions,deflated,standard,max}.png`、报告`data/assets/balloonc-report.md`。步骤：SVG解析 → 米制缩放（默认材料面积等于12英寸圆）→ 按结口装饰合成气嘴颈（`NozzleSynthesis`）→ 重采样与划分（`Partitioner`）→ 三帧形态（`KeyframeGenerator`，极限用气体网络升到n_max后稳定、未充气用逐区域收缩加准静态松弛）→ 面积表 → 三角化与均值坐标 → 写资产。`--trace`逐帧打印极限形态生成的面积、压力、边λ。2026-09-15实现状态：七个形状中六个生成，`treble`待覆盖（Q41）。

## 4. 数据流与时序

### 4.1 帧循环

1. 窗口追踪线程按「窗口捕获频率」产出障碍物快照（矩形、上一矩形、速度、窗口ID、层级）。
2. 物理线程按「物理演算频率」醒来，取最新障碍物快照与命令队列，把自上次以来的实际时长乘时间速度切成≤1/240 s子步（上限32），逐子步执行算法文档5.4的固定顺序；之后更新气体网络（流动、漏气、喷射、自动充气、过充恢复）、退避状态机、休眠判定；写出世界快照（每气球：顶点、λ、腔s、气嘴框架、层级、颜色、类型、连接、选中态）。
3. 渲染按每显示器的`CVDisplayLink`节奏（受「最大渲染帧率」限制）取最新快照，在GPU上生成内部顶点、填色、光照；桌面层与窗口层分别绘制各自归属的气球；层级迁移在同一帧边界完成，保证视觉连续。
4. 主线程根据快照更新菜单启用状态、设置界面中实时回填的数值（前方退避概率等）。

### 4.2 暂停、中止、重启

「暂停」：停止窗口追踪与渲染，物理线程挂起，系统菜单等交互不受影响；「解除暂停」恢复并把首帧时长截断为一个子步防止跳跃。「中止」：销毁渲染表面与Metal资源，物理线程保存快照后退出，仅保留主进程与设置窗口；「重启渲染」反向重建。时间速度设为0等同暂停，解除后恢复100%。

### 4.3 持久化

设置与颜色配置每次变更即写；世界快照（气球数、类型、颜色、气量、位置、连接）在退出、中止和每60秒写一次。「启动时重置气球数量」未勾选时从快照恢复。

## 5. 设置项到物理参数映射

| 设置项 | 参数 | 公式或规则 |
|---|---|---|
| 温度释放迟滞（决策226） | `AppSettings.thermalReleaseHysteresisCelsius`→`PowerPolicy`→`ThermalPressureMonitor` | 默认2°C，范围0到10°C；已降速后温度低于「温度阈值减迟滞」才释放，进入侧不变 |
| 最大渲染帧率 | 渲染节流 | 跳帧使间隔≥1/f |
| 窗口捕获频率 | 追踪线程周期 | 1/f；AX事件到达时插入即时更新 |
| 物理演算频率 | 物理tick周期 | 1/f；子步长固定≤1/240 s |
| 多显示器行为 | 允许区域与边界约束 | 算法文档5.6 |
| 默认气球大小 / 单位 | 相机缩放 | 逻辑分辨率：pt；百分比：屏宽×百分比；初值由1:8与`CGDisplayScreenSize`算出 |
| 启用过充 | 充气命令过滤 | 关闭时n_target ≤ n_std |
| 大幅变更过渡时长（新增设置项） | 气量与环境设置的线性过渡时长 | 默认0.5 s，最低0.5 s，无上限；适用于完全充气、标准充气、完全放气、批量快捷键、更换气体、p_env、g、柔软程度、环境介质、显示比例（Q20、Q21） |
| 单次充气平滑时长（新增设置项） | 单次充放气的平滑 | 默认0.1 s，可设0 |
| 过充恢复速率 | r | s/100 × (n_max - n_std)/0.2 s |
| 过充恢复位置 | 扣减位置 | 球皮均匀 / 气嘴腔并带推力 |
| 单次充气量 / 放气量 | Δn | mL × 1e-6 × P_env/(R·293.15) |
| 充气位置 / 放气位置 | 目标腔 | 气嘴腔 / 光标所在腔 / 按标准体积比例 |
| 球皮 / 气嘴自然漏气 | 漏率 | mL/s换算mol/s；气嘴带推力 |
| 自动充气位置 / 速率 | 目标腔、进气率 | 到n_std停止 |
| 最大挤压量 | q_th | 滑块/100；100永不退避 |
| 最大气球数 | 数量上限 | 达上限时允许互压，不自动缩放不拒绝（Q19）；不同层级的气球不互碰，空间网格按层级分开 |
| 窗口障碍物过滤（新增设置项，Q32） | `WindowTracker`过滤规则 | 按类别勾选是否作为障碍物：普通应用窗口（默认开，不可关）、浮动面板（默认开）、最小化窗口（默认关）、其他Space窗口（默认关）、菜单与弹出层（默认关）、Dock（默认关）、通知横幅（默认关）、桌面小组件（默认关）、拖拽影像与HUD（默认关）。自身表面永远排除 |
| 窗口追踪模式（新增设置项，Q31） | 追踪器实现 | 「自动」（有辅助功能授权则事件模式，否则轮询）、「事件」、「轮询」；默认「自动」（实测事件0.89%对轮询7.7%）；另有「重新请求授权」按钮 |
| 新增气球 | 出生规则 | 标准气量；在当前显示器允许区域内随机选不与任何被追踪窗口相交的位置，找不到时退回全区域随机；零初速度（Q22） |
| 后方 / 前方退避概率 | 抽签权重 | 两者启用时前方 = 100 - 后方并回填UI |
| 全局气球柔软程度 | k(s), β(s) | k = 10^((50 - s)/25)；β = max(0.01, 0.05·10^((50 - s)/100))；0为刚体模式（形态冻结，气量只改内压与质量，浮力不变），100为零张力模式 |
| 环境重力 | g向量 | 负值翻转；变更按过渡时长设置线性过渡 |
| 环境气压 | p_env | ≥0；0时A_free无穷大，A_eq由A_max截住，腔面积停在极限（试验D验证）；变更按过渡时长设置线性过渡 |
| 环境气体类型 | ρ_env | 理想气体律或998.21；变更按过渡时长设置线性过渡 |
| 时间速度 | 每tick积分时长倍率 | 0等同暂停 |
| 气球间摩擦 / 窗口摩擦 | μ | 0.25·(f/100)/(1 - f/100)，100为不滑动（Q13已确认） |
| 气体类型配置 | 物种表 | 名称、摩尔质量、相态；默认四气一液 |
| 球皮拉伸性质 | T(λ)参数 | 初版只读默认；后续曲线工具编辑单调T(λ) |
| 按压与拉扯力度（新增设置项，决策76、79；2026-12-06 用户改默认与范围） | `surfaceForceNewtons` | 默认30 N、范围0到50 N（App 世界 Round 最宽处约1.3 mm；50 N 以内结口不起折，见 confirmed-current 2026-12-06）；加力键倍率`surfaceForceBoostMultiplier`默认1.5。早先：20 N／0–40 N（2026-09-15 标定），后为5 N／0–20 N |
| 按压受力面宽度 / 斜坡时长 / 深度上限 / 推进速度上限 / 局部阻尼（决策76） | `surfaceForcePatchWidth` `surfaceForceRampSeconds` `surfaceForceMaxDepthFraction` `surfaceForceMaxSpeed` `surfaceForceDamping` | 默认0.06 m / 0.15 s / 0.45 / 0.8 m/s / 60 s^-1 |
| 按压「手的有效质量」（决策79） | `surfaceForceHandMass` | 默认0.3 kg，只进惯性不受重力；0时物理量级的力会在一个子步内把只有两克的受力面推穿球皮 |
| 拖移过程中允许气球旋转、抓取时允许气球自转（Q62、决策284） | `AppSettings.allowRotationWhileMoving`、`allowSpinWhileGrabbed`→`PhysicsSettings.handRotationOptions`→2.x的`HandRotationSettings` | 两项默认开；关闭时分别为移动输入或抓取输入生成`OrientationHold`。App设置已持久化并进入`applySettings`整包，缺键的旧命令按两项都允许解码；当前`Sources/BalloonCore/PhysicsWorld.swift`仍为1.x路径且不消费这两项。2.x适配层接入后须在启动和设置变更时调用`World.setHandRotation`，届时开放界面开关。 |
| 静止气球休眠（Q65） | `AppSettings.balloonSleepEnabled`、`balloonSleepAfterSeconds`→`PhysicsSettings.balloonSleepOptions`→2.x的`World.setSleepConfiguration`（2026-12-07 注：源码中已无此函数，休眠参数经 `PhysicsSettings.balloonSleepOptions` 传入） | 用户偏好默认开启、3s，范围0.5至60s；当前产品仍走1.x世界，静止阈值与稳定接触入睡口径未定，2.x配置的速度阈值为nil，故实际不会休眠。设置入口保持隐藏；待2.x适配与判据定案才开放。此项与1.x的「静止时降低演算频率」分开。 |
| 过载时可选削减求解迭代（Q65） | `AppSettings.reduceSolverIterationsWhenOverloaded`→`PhysicsSettings.reduceSolverIterationsWhenOverloaded`；`PerformanceMonitor.overloadChanged`→`WorldCommand.setOverloaded`→2.x的`World.setOverloaded` | 默认关。原始CPU/GPU超过100%的边沿独立于警报缓冲计时，经命令队列进入世界；1.x世界显式忽略，设置入口因此隐藏。2.x原型放宽收敛容差，并未实测回弹与能量副作用；设置说明引用旧版预算削减原型的20%至47%恢复系数增幅且注明来源。 |
| 交互修饰键（决策76） | `InteractionBindings` | 按压command、拉扯shift+command、加力附加option、右键菜单control |

膜跨度与弯曲约束（决策79）的求解参数不是用户设置项，属内核常量：`PhysicsWorld.membraneBendingScale`（1.0，按F = 2T·D与2T'·D的物理标定）、`membraneIterations`（4轮，按气球数降级为2轮与1轮）、`membraneRelax`（0.3）、`membraneTransport`（0.25）、`SolverOptions.membraneDeadBand`（0.25）、`maxBendingCorrection`（0.03 m）。

## 6. 资产格式`*.balloonmesh`（JSON，v1）

```json
{
  "schema": "balloonmesh/1",
  "shape": "notes",
  "source": {"svg": "notes-rose-front.svg", "sha256": "..."},
  "vertexCount": 96,
  "loops": [{"kind": "outer", "range": [0, 96]}],
  "keyframes": {"deflated": [[x, y]], "standard": [[x, y]], "max": [[x, y]]},
  "unstretchedEdgeLength": [0.0137],
  "lambdaMax": 5.5,
  "chambers": [
    {"name": "leftHead", "kind": "blob", "vertexRange": [0, 30], "lambdaStd": 3.5, "areaTable": [65 values], "clusterExtra": ["neck"]}
  ],
  "throats": [
    {"name": "neck", "kind": "tube", "sideRanges": [[30, 34], [90, 94]], "neighbors": ["leftHead", "rightHead"], "lambdaStd": 3.5, "areaTable": [65 values]}
  ],
  "nozzle": {"vertices": [44, 45, 46, 47, 48, 49], "lips": [44, 49], "knot": [45, 48], "axis": [0, -1]},
  "triangles": [[i, j, k]],
  "interior": {"count": 120, "meanValueWeights": [{"indices": [..], "weights": [..]}]},
  "uv": [[u, v]],
  "boundaryDistance": [0.0],
  "decor": {"highlights": [...], "knotDecal": {...}},
  "units": "meters, standard keyframe scaled so the 12in round balloon has diameter 0.3048"
}
```

坐标为标准形态下的世界米；不同形状按其标准面积与圆形12英寸的面积比确定尺寸，也允许资产声明自身的现实尺寸。

**v1.1（2026-09-15，P2核心实现时定稿，以`Sources/BalloonCore/MeshAsset.swift`的`BalloonMeshAsset`（`Codable`；2026-12-07 更正路径，原写 `Sources/BalloonMeshKit/MeshTypes.swift`）为准）**与上面草案的差异：`schema`为`balloonmesh/1.1`；`loops`每项为`{kind: outer | hole, start, count}`，孔环顶点顺时针排在外环之后；腔（`chambers`）用`vertexIDs`多边形顶点序列（逆时针，含与喉道共享的角点，环形扇区含孔环一段）而不是区间，另有`kind: blob | ringSector`、`adjacentThroats`、`adjacentChambers`；喉道（`throats`）有`vertexIDs`、`sideRanges`、`neighbors`、`isNozzle`，气嘴区本身是一个`isNozzle`喉道；`nozzle`为`{regionName, vertices[6], lips[2], knot[2], axis}`；面积表单独放在`areaTables: [{regionName, values[65]}]`；`interior`含`triangles`、`interiorPoints`（标准形态）、`meanValueWeights`（`indices`与`weights`）、`boundaryDistance`（边界0、最深内部点1）、`uv`；`unstretchedEdgeLength`每条膜边一项（边i从顶点i到该环的下一个顶点）；`source`拆成`sourceSVG`与`sourceSHA256`；`decor`留给外围（未定义）。

**v1.1补充（2026-09-15）**：腔与喉道条目可带可选字段`thicknessScale`（球皮厚度因子，缺省1.0；气嘴缺省时运行时自动定厚），环形扇区（`kind: ringSector`）在运行时用管状体积映射并把极限气量定义在0.9λ_max（见指引4.1决策47、49）。腔条目另有可选`lambdaStdExplicit`（人工覆盖λ_std时为true，运行时不再按压力一致推导，决策56），`nozzle`条目可选`tipThickening`（结口端逐级增厚倍数，决策55）与`maxStretchRatio`（气嘴λ上限倍数，决策59）。旧文件不带这些字段仍可加载。

## 7. 权限与隐私

- 辅助功能：可选但推荐；首次运行用一页说明解释用途后请求；未授权时退回30 Hz轮询并在设置提供再次授权入口（Q31）。
- 屏幕录制：仅「窗口参与光照」需要；开启前提示可能出现系统隐私提醒。
- 不使用私有API。

## 8. 测试策略

| 层 | 内容 |
|---|---|
| 单元（BalloonCore） | 张力律与压力曲线数值对照`data/physics/pressure-curve.csv`；A_eq求解与试验A的28个点对照；均匀化后腔内λ方差；面积守恒（试验C口径按开发指引3.3：≥0.93）；低气压到0不发散（试验D）；气量过渡后顶点速度≤1.5 m/s（试验E，0.5 s过渡）；退避状态机原有5项回归（`LegacyPhysicsWorldTests`）与迁到软体世界的5项（`WorldTests`）；连接与共享粒子的质量守恒；两球正碰动量守恒；液体静压净力等于液体重量；确定性（同一序列逐位相同快照）。2026-09-14共48项，`swift test --disable-sandbox`全部通过 |
| 数值（脚本） | `scripts/physics/xpbd_ring_experiment.py`作为Swift实现的参考结果；Swift实现的同场景输出与之偏差≤1% |
| 集成 | 障碍物快照到渲染快照的端到端延迟；层级迁移无闪烁（截屏比对）；暂停/中止/重启状态机 |
| 性能 | Instruments：20/60/200只气球下物理线程占用、追踪线程占用、GPU时间、能耗；与算法文档7.1的估算对照并回填 |
| 人工 | Spike A的验证清单 + 需求4.1.3每个菜单项 + 多显示器五模式 + Space/全屏/Stage Manager |

## 9. 性能预算（目标机MacBook Air M5 16GB，60 Hz）

| 部分 | 预算 | 依据 |
|---|---|---|
| 窗口追踪 | ≤15% CPU（30 Hz轮询实测）；AX事件模式目标≤8% | Spike A实测；2026-09-15追踪线程单独计量（M5，60 s）：轮询7.7%单核（每次查询3.6 ms），辅助功能事件模式0.89%单核（约4 Hz查询，每次7.3 ms），默认事件模式（`data/perf/tracking-*.csv`） |
| 物理（20只） | ≤3%单核 | 算法文档7.1估算；P1实测见`data/perf/dense-pack-summary-2026-09-15.md`与算法文档7.1实测行（未优化的P1实现明显高于估算，优化项列在开发指引4.1） |
| 物理（200只） | 目标≤25%单核；估算25%到50% | P1密排实测见`data/perf/dense-pack-summary-2026-09-15.md`；需要L1到L3降级与A_eq求解优化 |
| 渲染（20只，无窗口采色） | ≤3 ms GPU/帧 | 目标值，待实测 |
| 窗口采色 | 单独计量，允许显著增加 | 需求3.4允许 |

## 10. 开发计划（2026-09-14已确认；交接见`docs/development-guide.md`）

| 阶段 | 内容 | 验收 |
|---|---|---|
| P0 口径确认 | 逐项确认`docs/requirements-open-questions.md` | 回填两份设计文档 |
| P1 BalloonCore软体内核 | 顶点环、腔、喉道区、气体、A_eq、约束顺序、重叠簇形状匹配、气量与设置过渡、单元测试对照脚本 | 试验A到E在Swift复现，偏差≤1%；补做60只与200只密排稳定性与耗时试验。**2026-09-14完成**：对照逐位一致，48项测试通过，密排结论见`data/perf/` |
| P2 资产管线 | balloonc：round与donut先行（一个单环、一个带孔），三帧生成与腔划分预览 | 7种形状通过人工审核 |
| P3 渲染接入 | Metal网格形变、填色、透明度、装饰；替换Spike A的圆形占位 | 60 Hz下20只气球GPU≤3 ms |
| P4 交互与菜单 | 左右键、拖动、框选、右键菜单全部项、连接与绑定 | 需求4.1.1与4.1.3逐项 |
| P5 设置与持久化 | 五个设置页、校验、快捷键、CLI | 需求4.1.4与4.3.1逐项 |
| P6 系统集成 | 双层迁移、多显示器五模式（最多3块，Q33）、退避概率、性能警报、辅助功能事件模式与轮询的CPU对比实测（Q31）、多Space一致性与原生全屏Space不显示、Mission Control/锁屏/屏保暂停（Q34；Stage Manager不做专门适配）、菜单栏图标问题集中排查 | Spike A清单 + 新增场景；事件模式与轮询各60 s的CPU占用csv |
| P7 光照 | 气球间光照与每球光源数上限设置进入首发；窗口采色为首发后可选功能，默认关闭（Q35） | 单独计量开销 |

每阶段结束更新`PROJECT_STATUS.md`，数据与测试记录进`data/`。

## 11. 与Windows移植的边界

`BalloonCore`与`balloonc`不依赖Apple框架，可直接复用。需要重写的是窗口追踪（Win32 `EnumWindows` + `SetWinEventHook`）、层级（桌面层在Windows上要借WorkerW窗口，前方层用置顶穿透窗口）、渲染（Direct3D或Metal替代层）、输入与快捷键、权限模型。移植前不为此做额外抽象，只保证核心无平台依赖。
