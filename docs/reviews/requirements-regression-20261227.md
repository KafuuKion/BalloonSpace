# 9组需求修复与持续充气倍率回归

本页保留初轮结果。后续修复和最终验收见[2.0.2版本记录](../releases/2.0.2.md)。

2026-12-27。对照版本为[2.0.1 build 177](https://github.com/KafuuKion/BalloonSpace/commit/815efb917f0dfa2b4bfa7a6d153df0e64ff01331)，修复版为本机工作区源码。原始复现记录位于本机`data/build-evidence/requirements-20261227/README.md`，编号沿用该记录。正式App保持原版。

## 哪些需求改了物理计算

| 需求 | 实现和影响 | 回归 |
| --- | --- | --- |
| 6. 同层窗口推弯橡皮筋 | [整段检测](../../Sources/BalloonSolverV3/V3RopeChain.swift)补上节点之间漏掉的窗口，按绕行弧长和端点方向计算张力。拖拽位置跟随绳上的原握点。保留原10个节点、10轮约束迭代和弹性参数。 | [窄窗、圆角、端点移动、相邻窗口、释放、连续移动稳定性](../../Tests/BalloonSolverV3Tests/RopeRoutingRegressionTests.swift) |
| 7. 允许过充时由材料决定伸展 | [手动充气](../../Sources/BalloonSolverV3/SolverV3RuntimeWorld+Commands.swift)移除50倍MAX气量截断。为落实[蓝图第5条](../refactor/v3-refactor-blueprint-and-constraints.md#L64)，同时移除[球身和颈部](../../Sources/BalloonSolverV3/SolverV3Balloon.swift)数值搜索的固定上界及[材料曲线](../../Sources/BalloonSolverV3/MaterialModel.swift)的指数24截断，保持能量、张力和斜率一致，保留数值溢出保护。后两处超出单独复现51倍气量所需，适用于所有达到极端拉伸的状态，包括深挤压和自定义曲线。日常范围的材料参数未调。 | [49、50、51、100倍及极端拉伸、自动停止、异常值](../../Tests/BalloonSolverV3Tests/OverMaxRegressionTests.swift) |
| 9. 液态水等体积替换 | 换水时取实时三维体积，清空实际气体，保留驱动轮廓的等效充盈量。按[水密度和体积计算质量及静水压力](../../Sources/BalloonSolverV3/SolverV3Balloon+SelfContactAndHydrostatics.swift)，满水时取消自由液面晃动。共享气嘴只转移供方实际可用气体。保留原有部分注水入口。 | [重复换水、质量、缩放、追加、排空、共享气嘴和落地](../../Tests/BalloonSolverV3Tests/WetHydrostaticsTests.swift) |

对照差异未修改气球之间以及气球和窗口之间的接触求解、时间积分、步长、重力、阻尼或渲染着色器。以下项目修改状态、输入或资产。

| 需求 | 修复与回归 |
| --- | --- |
| 1. 降低数量上限 | 上限控制新增，保留已有ID和连接。恢复已有世界沿用支持的200只上限。[数量与存档测试](../../Tests/BalloonSpaceAppTests/SessionInventoryRegressionTests.swift) |
| 2. 恢复0只 | 关闭启动重置时恢复有效空世界，首次启动和开启「启动时重置气球数量」后按默认数生成。[恢复逻辑](../../Sources/BalloonSpace/BalloonPersistenceCoordinator.swift) |
| 3. 保存混气和少量水 | 自动存档和另存世界副本保留各气体成分、水量及充盈量，兼容旧单成分记录。同步缩放各成分。[存档往返测试](../../Tests/BalloonSpaceAppTests/SessionInventoryRegressionTests.swift) |
| 4. 自动充气时打结 | 需要补气且设置开启时只在启动时打结，涓流第一步保持打结，允许中途手动解结。[打结测试](../../Tests/BalloonSolverV3Tests/AutoTieRegressionTests.swift) |
| 5. ⌘重按加力 | 同一手势下抓取和[局部力](../../Sources/BalloonSolverV3/SolverV3RuntimeWorld+ForcesAndRetreat.swift)使用同一加力倍率，保留原有力分布和独立纵深按压。[两种手势及复位测试](../../Tests/BalloonSolverV3Tests/PressureAmplificationRegressionTests.swift) |
| 8. SVG生成和添加 | 颈长进入真实网格，处理显式闭合重复点，通过[静态和动态检查](../../Sources/BalloonSpace/CustomShapeV2Validation.swift)后允许选用。星形、双孔各0.6倍和1.5倍颈长均可添加、回读和生成气球。坏XML、自交和无效气嘴选择被拒绝。[导入测试](../../Tests/BalloonSpaceAppTests/SVGImportRegressionTests.swift) |
| 新增持续充气倍率 | [设置](../../Sources/BalloonSpace/SettingsTabs.swift#L387)位于「气球与互动」下的「漏气与自动充气」。按住和自动充气按每只球从deflated到MAX的气量进度线性加速，超过MAX保持设定值。默认1倍，暂取1-20倍，支持小数。设5倍时中点为3倍。单次充气、排气和停止目标不变。[倍率与实际流量测试](../../Tests/BalloonSolverV3Tests/ContinuousInflationTests.swift) |

## 物理改动复核

- 旧绳子只检测节点，40mm窄窗能穿过相邻两节点的连线。最终实现仅对相交绳段沿窗口外侧补接触点，比较两个方向的长度。两侧都有障碍时合并所遇窗口的外轮廓，复用同一计算。去掉首轮实现的全局可见图寻路和单独包围盒分支，绳子文件相对2.0.1的新增行由407行降至207行。移动测试覆盖40mm和100mm宽窗口各360帧，逐帧检查穿透、绕行方向和稳定后绳长的变化。
- 原材料实现将指数截在24。到25和26时，张力不再增长，但默认材料仍返回约6.54×10¹³的正斜率。取消截断后，解析斜率与用两侧张力差求得的斜率一致。原截断点以下，默认曲线和自定义浴缸曲线各10,000个采样点的张力、斜率、能量逐字节一致。边界点最大相对差7.25×10⁻¹⁵以内。沿用原有公式和参数。
- 原换水命令保留气体并反复追加水。换成等体积水后，用原轮廓体积固定质量，避免挤压时水的重量随投影面积漂移。仅在存在实测水体积时采用该分支，未引入新流体求解器。

## 回归与性能

从基线提交隔离提取源文件、测试、资源和物理数据。两版各用独立SwiftPM缓存，以`BALLOON_TEST_JOBS=6 bash scripts/dev/run_release_tests.sh`串行运行。原版197项通过，修复版227项通过，均0项失败，均按原配置跳过1项`testGasMolarMassOverride`。修复版含App 94项、求解器80项、网格26项、Core 28项（含跳过项）。原淘汰旧球测试改为保留旧球，原半水球测试通过追加水的入口构造，保留原下垂和晃动断言。未放宽性能阈值。

默认倍率下，7种内置气球每种240帧，覆盖下落、持续充气、窗口挤压和撤窗。全部顶点和气量逐字节一致。另有45条去掉计时的物理观测记录一致。七形状、肩部透明度、SVG三张Metal图片及甜甜圈接触视频文件哈希一致。半水球样例改了构造方式，单独按物理断言验证。

### 独立计时

- 单独取三球接触的180步计时段，交替运行20对。原版和修复版的每步耗时中位数分别为1.283和1.2795ms，峰值速度均为1.225m/s。
- 1080p三球接触使用相同Metal测试场景。原测试每次仅30帧，首轮修改版11次短测的每轮P95中位数由0.769升至1.652ms。为核实波动，最终版延长至每轮600帧，两版各4轮、交替顺序。每版合并2,400个读数后，帧耗时中位数从0.403到0.402ms，P95从2.077到1.207ms，预热后均无新增帧缓冲分配。
- 单绳单步单独计时，每组15次各240步，取每组中位数。40mm窄窗使600mm直绳绕行至699.9mm。另加20个远处窗口时，原版两组为0.0024和0.0020ms，修复版为0.0054和0.0053ms。整段绕行每根绳每步多用约0.003ms。只放20个远处窗口时，两版都约0.0022ms。

### 同机回归对照

每版全量1轮加最终交替复测6轮，均通过。下表是每版7个读数的中位数，单位为毫秒/步。全量单轮、复测和独立计时分别留档，机器负载有波动。

| 场景 | 2.0.1 | 最终版 | 现有门槛 |
| --- | ---: | ---: | ---: |
| 三球接触 | 1.555 | 1.536 | <3 |
| 角落挤压 | 1.657 | 1.488 | <2.5 |
| 三球和20个窗口 | 2.067 | 1.674 | <3 |
| 三球和20个窗口P95 | 2.552 | 2.187 | 观察值 |

单看6对复测，三球接触的每步中位数从1.472到1.5585ms。独立20对和含全量的7轮结果没有同向变化。最终全量30帧GPU短测的中位数从0.766到0.767ms，P95从0.769到1.583ms，长采样见上节。首轮精简前的交替测试中，原版曾有两次角落挤压和一次20窗口计时超过门槛，修复版均通过。完整保留两批数据。

## 本机证据和验收范围

本机目录为`data/build-evidence/repair-nine-20261227/`。源码清单见`source-sha256.txt`，两版测试结果见`baseline.log`、`full.log`，性能和轨迹见`comparison.json`、`paired.log`、`*-trajectory.json`、`contact.log`、`rope.log`、`steady.log`、`material.log`及同名脚本。精简前的数据单列于`initial/`。存储核查见`storage.json`和`settlement.json`。

以上覆盖程序化输入和离屏Metal渲染。触控板真实重按手感、桌面多窗连续操作仍需实机体验。固定绳端被窗口覆盖或多窗完全围死时，端点仍固定，可能有局部穿透。
