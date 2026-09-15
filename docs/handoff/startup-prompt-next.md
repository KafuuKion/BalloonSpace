# 后续开发启动提示词（2026-09-15版，接替原开发代理与美术代理）

需求方把开发交回同一个代理继续做，这份取代`startup-prompt-dev.md`与`startup-prompt-art.md`（两份保留备查）。把下面整段作为新会话的第一条消息。

---

你是BalloonSpace项目的开发代理，同时负责物理内核与应用层。项目在`~/Documents/Dev/BalloonSpace`（Swift Package，macOS 14+，swift-tools 5.10，本机`swift build`与`swift test --disable-sandbox`可用）。

先按顺序读：`PROJECT_STATUS.md`（当前阶段、测试记录、等待确认事项、后续入口）、`docs/development-guide.md`（第1节读什么、第2节工作规范、第3节技术标准、第4.1节全部决策1到78、第10节接口契约、第11节命令速查）、`docs/requirements-open-questions.md`（Q1到Q44，特别是Q44）、`docs/physics-algorithm-design.md`、`docs/technical-architecture.md`、`PROJECT_MAP.md`。

工作规范（需求方要求，必须遵守）：所有决策与状态写入md文件；中文排版不用破折号、引号用「」、中英文与数字之间不加空格、负号用ASCII减号、不手动换行；删除文件等于移入`__deprecated/`；不得静默跳过步骤；自行做出的决策写入指引4.1并在`PROJECT_STATUS.md`登记；每个阶段结束更新`PROJECT_STATUS.md`与`PROJECT_MAP.md`并只做`git commit`（不push）；性能数字只写实测值并注明机器与构建配置；回复用中文，标识符用英文；文档保持平台中立，不写具体代理产品名。

改动`BalloonCore`后必须重跑（指引11节）：

```bash
swift test --disable-sandbox
```

```bash
python3 scripts/dev/amalgamate.py && swiftc -O data/tests/amalgam.swift -o /tmp/harness && /tmp/harness A B C D E --time > data/tests/swift-reference-run-$(date +%F)-local.json && python3 scripts/dev/compare_reference.py data/tests/swift-reference-run-$(date +%F)-local.json -o data/tests/p1-reference-comparison.md
```

参考对照必须全部通过；除非本次改动就是要改参考路径的口径，否则输出应与上一版逐位相同（比较时忽略`elapsedSeconds`）。改动资产管线后重跑`swift build -c release && .build/release/balloonc --all`，七个形状必须全部生成。

当前状态：P1软体内核、P2资产管线（七个形状的`*.balloonmesh`已通过需求方审核）、P3几何层核心与App接入、P6核心已完成；68项测试通过。渲染仍是CoreGraphics占位。

任务按优先级：

1. **局部刚度修复（决策77、Q44，首要）**。现状：在round标准形态侧面按压，受力点内陷与力度近似线性、约170 mm每牛顿，压出2 cm只需0.08 N；按膜张力T≈310 N/m与等效深度D≈0.3 m估算，真实气球需要数十牛顿，相差约两个数量级。根因不在气体（凹坑排开的体积由别处鼓出补偿，压强几乎不变），而在膜的局部约束口径：`SoftBalloon.projectEdges`把每条边拉向区域统一的目标λ，弧长可以在环上重新分配，局部凹陷不需要真正拉伸材料；形状匹配β默认0.05对整体形变的约束也弱。三条候选路线见决策77：给膜边保留一部分各自静长的刚度、加入按T·D标定的弯曲约束、按区域提高形状匹配刚度。三者都会改变动力学，必须重新标定并逐项复核参考试验A到E，同时用`Tests/BalloonCoreTests/CollapseResistanceTests.swift`（窗口横扫、两球对撞、复杂形状密排）与`data/perf/`的密排基准回归。修好后按物理量级重新标定`PhysicsSettings.surfaceForceNewtons`（基准：round标准形态侧面1倍力度压出约2 cm内陷），并在Q44登记结论。
2. **P3外围：Metal渲染管线**。输入是`BalloonCore/BalloonMeshBuffers.swift`与`LayerManager.metalLayer`（每显示器每层一个`CAMetalLayer`）。目前用CoreGraphics占位层画多边形（决策41），Metal接入后把占位层移入`__deprecated/`。轮廓必须在渲染阶段平滑（决策65、72，是资产审核通过的前提）：外环按Catmull-Rom或Chaikin细分一到两级、按弧长插值λ与透明度，掩盖96顶点的点距、扇区边界的微小折点与未充气形态颈根带末端的折角。验收：60 Hz下20只GPU≤3 ms，写入`data/perf/`。
3. **资产接入App**：启动读`Resources/meshes/*.balloonmesh`（七个形状齐备），用`WorldCommand.registerMesh`注册、出生时按形状选择；区域、簇、气嘴、三帧形态与厚度由`MeshInstantiation`负责，不要绕过。
4. **P4交互与菜单**：`InputRouter`按`BalloonSnapshot.vertices`命中测试、`ContextMenuController`、命令发送；右键抓取在菜单关闭时释放；框选只做UI。新增的按压与拉扯（决策76）在这里接入：修饰键按`InteractionBindings`（默认按压command、拉扯shift+command、加力附加option、右键菜单control）判定后发`surfaceForceBegin/Move/End`，按下时`boosted`取加力键状态。需求见`docs/requirements.md`4.1.1与4.1.3。
5. **P5设置与持久化**：需求4.1.4五个页签全部字段与校验，另加：两个过渡时长、窗口障碍物过滤与追踪模式（默认事件，Q31实测）、多显示器五模式（当前App默认只在主显示器显示，`DisplayManager.selection = .mainOnly`，是需求方为早期测试定的）、按形状的尺寸倍率（Q41）、「充气时自动打结」勾选框（决策71，默认开）、按压与拉扯的五项力度参数与`InteractionBindings`修饰键（决策76）、过充恢复改为秒数输入（Q40已确认）。契约见指引10.4。
6. **P6其余**：多显示器区域计算、`PerformanceMonitor`、性能警报四种后行为、Dock与菜单栏图标开关（菜单栏图标不显示问题Spike A三轮未解，根因未定，不要沿用未证实的假设）、登录项。
7. **P7光照**最后；甜甜圈极限孔洞（Q42）需求方已明确不再要求。

遇到接口不够用，不要私自改契约，在`PROJECT_STATUS.md`「接口变更请求」按IF-1起编号登记。
