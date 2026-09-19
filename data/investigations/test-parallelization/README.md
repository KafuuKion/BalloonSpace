# 全量测试提效（方案B15）

背景：`docs/handoff/next-round-plan-2026-09-19.md` B15 行。需求方2026-09-19提出：全量`swift test`
串行约50分钟，单进程只吃一核，机器整体空闲。物理与资产套件是确定性单线程模拟，天然可并行；
少数套件开真实`NSWindow`/`NSScreen`/`CAMetalLayer.nextDrawable`或已知在高负载下假阳性
（决策196、207：`CoveredScreenTests`负载偏高时曾整进程退出），不能无条件塞进并行池。

对照基线：`data/tests/full-swift-test-2026-09-18-night-integration.md`第七节「确认性全量」——
`swift test --scratch-path .build-merge --disable-sandbox --jobs 10`，串行，
**694项、1跳过、3处断言失败、83套件、2811.278秒（约46分51秒）**。三处失败是
`SqueezeReleaseThresholdTests`（2处，按口径留红交需求方定夺）与`PerformanceMonitorTests`
（1处，用例自身不稳，非负载引起）；本文档下面的「试跑数字」一节即对照这三处。

## 零、设计走过的弯路（先说结论，避免下一个人重踩）

**第一版设计是错的**：把全部(c)类「长时」套件（8个单跑超60秒的 + `FullscreenCornerAreaTests`）
连同(a)类「真窗口/真屏幕/真GPU drawable」套件一起挪进第二层串行。试跑结果：第二层单独耗时
**2648秒**（44分钟，因为`CoveredScreenTests`一个套件单跑就要1098秒，8个长套件加起来在第二层
是纯串行叠加），加上第一层339秒，合计2987秒——**比串行基线2811秒还长**，完全没有提效，见下面
「试跑数字」第一节的原始记录。

真因：`swift test --parallel`是按**单条测试方法**调度到各worker（日志里`[n/N] Testing
Target.Class/method`逐条打印，不是整个套件绑一个worker），所以「套件本身很慢」不等于「留在并行
池里会拖慢别人」——一个600秒的套件如果拆成12条方法分散到6个worker，对整体墙钟的影响可能只有
100秒量级，比挪出去之后纯串行叠加的600秒好得多。**真正需要挪出并行池的，只有那些有「跨进程资源
冲突」的套件**——多个worker进程同时开真实`NSWindow`/抢同一块物理屏幕的`CAMetalLayer.nextDrawable`
才会互相打架；纯CPU密集型的物理模拟套件不管多慢都不冲突，留在并行池里反而更快。

修正后的设计（当前版本，见下面分类表与`scripts/dev/test_fast.sh`）：
- **第二层只放6个真正有资源冲突的套件**（(a)类，单跑合计约6秒，串行代价可以忽略）。
- **8个单纯慢但没有资源冲突的套件留在第一层**，靠并行调度自然摊薄。
- **3个探针型慢套件**（`CoveredScreenTests`等）也留在第一层，只靠`BALLOON_SLOW_TESTS`环境变量
  门控要不要跑；不跑时`XCTSkipUnless`让它们近乎0耗时，跑的时候和其他套件一起被并行调度，
  不会独占一个worker到底——这也是为什么`docs/handoff`原文说「不拆`CoveredScreenTests`就是17
  分钟」：只要不把它整个搬出并行池，它的1098秒会被拆成12条方法分散掉，而不是给整体墙钟加上
  一整段1098秒。

## 一、套件分类（83个，按名字排序，与基线表同序）

分类依据（按`docs/handoff`B15行给的三条grep）：
- **(a)** 开真实`NSWindow`、建真实`CAMetalLayer`并调用`nextDrawable()`、或挂在真实`NSScreen`上的
  `CADisplayLink`——`grep NSWindow(、NSScreen、nextDrawable、Process(、CGDisplay、SCStream`，
  逐条核实是否为真实调用（很多命中只是文档注释或字符串字面量，不算）。这是**唯一真正需要挪出
  并行池**的分类（跨进程资源冲突）。
- **(b)** 往`data/`或仓库内写文件——`grep FileManager、write(to、data/perf、data/investigations`，
  逐条核实目标路径是否唯一（`NSTemporaryDirectory()`/`UUID()`临时目录不算风险，固定仓库路径才算；
  固定路径但各套件互不重叠，也不构成并行冲突，只是标注供B12参考）。
- **(c)** 长时：基线单跑超过60秒的8个套件，加`FullscreenCornerAreaTests`（任务口径明确要求，
  尽管它这次基线只有0.093秒——它是探针类，产出留档报告，跟另外两个投资型探针同族）。**这一类
  单纯是慢，不代表有资源冲突**，见上面「设计走过的弯路」——不挪出并行池，只有3个投资型探针
  额外加`BALLOON_SLOW_TESTS`门控（日常跳过，出包前跑）。

「去向」列：`L1`=留在第一层并行（含只受`BALLOON_SLOW_TESTS`门控、不受层级影响的3个探针套件，
标`L1(慢)`）；`L2`=挪进第二层串行（只有6个真正有资源冲突的(a)类套件）。

| 套件 | target | 执行数 | 跳过 | 耗时(s) | a | b | c | 去向 | 备注 |
|---|---|---|---|---|---|---|---|---|---|
| AppIconRenderTests | BalloonSpaceTests | 2 | 0 | 6.350 | | 写唯一临时目录 | | L1 | |
| AssetRuntimeTests | BalloonMeshKitTests | 2 | 0 | 190.967 | | | ✓ | L1 | 单跑191s，纯CPU模拟，无资源冲突，留并行池 |
| AttachmentTests | BalloonCoreTests | 10 | 0 | 21.669 | | | | L1 | |
| ClickFlickerTests | BalloonSpaceTests | 7 | 0 | 0.339 | ✓ | | | L2 | 建真实CAMetalLayer经`LayerManager`绑定物理屏幕，`nextDrawable()`前置检查依赖真实NSScreen（决策106离屏但仍占用真实表面） |
| ClickThroughLayerTests | BalloonSpaceTests | 9 | 0 | 0.001 | | | | L1 | |
| CollapseResistanceTests | BalloonCoreTests | 4 | 0 | 46.616 | | | | L1 | 与MembraneDegradationTests同文件，类各自独立跑 |
| ConnectionBandTests | BalloonSpaceTests | 4 | 0 | 0.001 | | | | L1 | |
| ContactTests | BalloonCoreTests | 4 | 0 | 0.241 | | | | L1 | |
| ContextMenuTests | BalloonSpaceTests | 32 | 0 | 0.108 | | | | L1 | |
| CoveredScreenTests | BalloonCoreTests | 12 | 0 | 1097.555 | | | ✓ | L1(慢) | 单跑18.3分钟，决策196/207记过高负载下（多重活套件并发）曾整进程退出，本轮加`BALLOON_SLOW_TESTS`门控；留并行池按单条测试方法调度，不整体占一个worker |
| CustomGasTests | BalloonSpaceTests | 11 | 0 | 0.291 | | 写唯一临时目录 | | L1 | |
| DeflatedGrabTests | BalloonCoreTests | 4 | 0 | 178.312 | | | ✓ | L1 | 单跑178s，纯CPU模拟，无资源冲突，留并行池 |
| DeflatedSilhouetteAliasingTests | BalloonCoreTests | 1 | 0 | 0.249 | | | | L1 | |
| DieSensorNameFilterTests | BalloonSpaceTests | 3 | 0 | 0.003 | | | | L1 | 与ThermalPressureMonitorTests同文件 |
| DisplayRebuildTests | BalloonSpaceTests | 4 | 0 | 0.082 | ✓ | | | L2 | 建真实`LayerManager`/`DisplayManager`表面，读`NSScreen.screens`+`CGDisplayScreenSize`，`nextDrawable`前置检查 |
| DisplayReconfigurationTests | BalloonSpaceTests | 15 | 0 | 0.005 | | | | L1 | grep命中`NSScreen`/`nextDrawable`均在文档注释里，未见真实调用 |
| DragBrakeOrientationTests | BalloonCoreTests | 2 | 0 | 0.152 | | | | L1 | |
| EDRHighlightTests | BalloonSpaceTests | 5 | 0 | 43.144 | | | | L1 | 未见真实NSWindow/nextDrawable命中 |
| EarCaptureTests | BalloonCoreTests | 3 | 0 | 50.386（改判据后102.0） | | | | L1 | |
| FoldThroughTests | BalloonCoreTests | 2 | 0 | 13.937 | | | | L1 | |
| FrameDisplacementCapTests | BalloonCoreTests | 12 | 0 | 356.388 | | | ✓ | L1 | 单跑356s，全库最慢功能套件，纯CPU模拟，无资源冲突，留并行池 |
| FrameLoopProbeTests | BalloonSpaceTests | 3 | 0 | 5.547 | ✓ | | | L2 | 建真实`CADisplayLink`挂在`NSScreen.main`上，vsync回调受真实屏幕刷新率影响 |
| FullscreenCornerAreaTests | BalloonSpaceTests | 1 | 0 | 0.093 | | 写`data/perf`固定文件名 | ✓ | L1(慢) | 探针型，B12指出的「改写留档文件」问题之一，本轮加`BALLOON_SLOW_TESTS`门控 |
| FullscreenPauseEvaluatorTests | BalloonSpaceTests | 10 | 0 | 0.001 | | | | L1 | |
| GasNetworkTests | BalloonCoreTests | 11 | 0 | 1.900 | | | | L1 | |
| GasRegistryTests | BalloonCoreTests | 9 | 0 | 0.750 | | | | L1 | |
| GrabAnchorTests | BalloonCoreTests | 3 | 0 | 47.830 | | | | L1 | |
| HitTestTests | BalloonCoreTests | 4 | 0 | 5.032 | | | | L1 | |
| HydrostaticsTests | BalloonCoreTests | 3 | 0 | 0.001 | | | | L1 | |
| ImplicitSolverTests | BalloonCoreTests | 3 | 0 | 124.485 | | | ✓ | L1 | 单跑124s，纯CPU模拟，无资源冲突，留并行池 |
| InputRouterTests | BalloonSpaceTests | 18 | 0 | 0.006 | | | | L1 | |
| LatexPropertiesTests | BalloonCoreTests | 4 | 0 | 0.000 | | | | L1 | |
| LegacyPhysicsWorldTests | BalloonCoreTests | 5 | 0 | 0.001 | | | | L1 | |
| LightingTests | BalloonSpaceTests | 16 | 0 | 0.389 | | 写`data/investigations/window-lighting-visibility`固定目录 | | L1 | 只读`NSScreen.screens.isEmpty`门控，无真实建窗；写入路径与其他套件不重叠，未观察到并行冲突 |
| LiquidOutflowTests | BalloonCoreTests | 8 | 0 | 4.684 | | | | L1 | |
| MainDisplayOnlyBoundaryTests | BalloonSpaceTests | 4 | 0 | 0.001 | | | | L1 | |
| MaterialTests | BalloonSpaceTests | 19 | 0 | 0.002 | | | | L1 | |
| MembraneDegradationTests | BalloonCoreTests | 1 | 0 | 119.370 | | | ✓ | L1 | 单跑119s，纯CPU模拟，无资源冲突，留并行池 |
| MenuStructureTests | BalloonSpaceTests | 7 | 0 | 0.002 | | | | L1 | 与ContextMenuTests同文件 |
| MeshKitTests | BalloonMeshKitTests | 6 | 0 | 6.234 | | | | L1 | |
| MultiDisplayTests | BalloonSpaceTests | 14 | 0 | 181.554 | | | ✓ | L1 | 单跑182s；grep命中`NSScreen`只是报告文本里的字面量`needle`，非真实建窗，无资源冲突；已有自带的`BALLOON_MULTIDISPLAY=full`全矩阵开关（另一件事，未改动） |
| NeckRootStretchTests | BalloonCoreTests | 1 | 0 | 22.653 | | | | L1 | |
| NozzleSqueezeTests | BalloonCoreTests | 3 | 0 | 59.460 | | | | L1 | 59.46s，未过60s门槛，留在第一层 |
| OutlineAndSilhouetteAliasingInvestigationTests | BalloonSpaceTests | 3 | 0 | 166.406 | | 写`data/investigations/outline-and-silhouette-aliasing`固定文件名 | ✓ | L1(慢) | 探针型，B12指出的「改写留档文件」问题之二，本轮加`BALLOON_SLOW_TESTS`门控；用Metal离屏渲染、不碰真实窗口，留并行池安全 |
| OutlineCornerJoinTests | BalloonSpaceTests | 9 | 0 | 0.001 | | | | L1 | 纯几何，不需要Metal |
| OverlayCanvasRealPreviewTests | BalloonSpaceTests | 1 | 0 | 0.007 | | | | L1 | 与PatternCanvasPreviewTests同文件 |
| OverlayEditorTests | BalloonSpaceTests | 29 | 0 | 6.220 | | 写`PatternImageLibrary.fileURL(for: UUID)` | | L1 | 文件名按UUID区分，并行下不同worker生成的id不会撞车 |
| OverlayPlacementTests | BalloonCoreTests | 10 | 0 | 0.412 | | | | L1 | |
| PatternCanvasPreviewTests | BalloonSpaceTests | 11 | 0 | 10.166 | | 同上（UUID文件名） | | L1 | |
| PatternImageTests | BalloonSpaceTests | 12 | 0 | 0.008 | | 写唯一临时目录 | | L1 | |
| PatternRenderPreviewTests | BalloonSpaceTests | 2 | 0 | 6.300 | | | | L1 | 与PatternCanvasPreviewTests同文件 |
| PatternUVStabilityTests | BalloonMeshKitTests | 2 | 0 | 27.461 | | | | L1 | |
| PerformanceMonitorTests | BalloonSpaceTests | 5 | 0 | 0.007 | | | | L1 | 基线自身1处不稳（`sample()`两次调用间墙钟太短），与并行无关，不移动 |
| PersistenceAndIPCTests | BalloonSpaceTests | 27 | 0 | 8.107 | | 写唯一临时目录 | | L1 | |
| PowerGovernorTests | BalloonSpaceTests | 32 | 0 | 0.003 | | | | L1 | |
| PowerRuntimeControllerTests | BalloonSpaceTests | 7 | 0 | 0.001 | | | | L1 | |
| QuietMotionDetectorTests | BalloonSpaceTests | 13 | 0 | 0.002 | | | | L1 | |
| QuietWakeLatchTests | BalloonSpaceTests | 6 | 0 | 0.001 | | | | L1 | |
| ReferenceExperimentTests | BalloonCoreTests | 7 | 0 | 7.406 | | | | L1 | |
| RenderMeshTests | BalloonCoreTests | 4 | 0 | 0.192 | | | | L1 | |
| RenderSurfaceTests | BalloonSpaceTests | 5 | 0 | 0.009 | ✓ | | | L2 | 直接调用真实`CAMetalLayer.nextDrawable()`两次（决策98回归），锁屏下nextDrawable侧本不可靠（见`lockscreen-test-scope`记忆），移到串行层单跑 |
| RetreatCoverageTests | BalloonCoreTests | 5 | 0 | 24.626 | | | | L1 | 类名`RetreatCoverageTests`，文件`RetreatTests.swift` |
| RetreatFlickerHysteresisTests | BalloonCoreTests | 9 | 0 | 0.003 | | | | L1 | |
| RetreatRestoreTests | BalloonCoreTests | 8 | 0 | 5.597 | | | | L1 | |
| RotationInvariantWidthReportTests | BalloonCoreTests | 3 | 0 | 0.706 | | | | L1 | |
| SameFrameSkipTests | BalloonSpaceTests | 9 | 0 | 0.057 | ✓ | | | L2 | 同ClickFlickerTests：真实`LayerManager`/`DisplayManager`表面+`nextDrawable`前置检查，`suppressesOrderFrontForTesting`只压制上屏，不压制真实表面/驱动 |
| ScaleChangeFollowersTests | BalloonSpaceTests | 5 | 0 | 0.001 | | | | L1 | |
| SelectionOutlineTests | BalloonSpaceTests | 5 | 0 | 0.001 | | | | L1 | |
| SettingsTests | BalloonSpaceTests | 48 | 0 | 0.068 | | 写唯一临时目录 | | L1 | 读`NSScreen.screens.count`一处，只读 |
| ShapeBuilderTests | BalloonCoreTests | 2 | 0 | 0.001 | | | | L1 | |
| SpawnFitTests | BalloonCoreTests | 6 | 0 | 8.524 | | | | L1 | |
| SqueezeReleaseThresholdTests | BalloonCoreTests | 2 | 0 | 17.516 | | | | L1 | 基线自带2处失败（留红交需求方定夺，与并行无关） |
| StartupDisplayScaleTests | BalloonSpaceTests | 5 | 0 | 5.514 | | 写唯一临时目录 | | L1 | |
| SubstepCapTests | BalloonCoreTests | 3 | 0 | 4.420 | | | | L1 | |
| SurfaceForceTests | BalloonCoreTests | 13 | 0 | 53.347 | | | | L1 | 53.3s，未过60s门槛 |
| ThermalPressureMonitorTests | BalloonSpaceTests | 22 | 0 | 0.006 | | | | L1 | |
| VerticalDualDisplayTests | BalloonSpaceTests | 9 | 1 | 0.010 | ✓ | | | L2 | 直接`NSWindow(contentRect:...)`构造两个真实窗口对照坐标解释，跳过项是环境门控（单屏机器） |
| WindowCrowdingUnionTests | BalloonCoreTests | 8 | 0 | 13.861 | | | | L1 | |
| WindowFrameInterpolationTests | BalloonCoreTests | 10 | 0 | 0.001 | | | | L1 | |
| WindowLightSamplerTests | BalloonSpaceTests | 12 | 0 | 19.539 | | | | L1 | `import ScreenCaptureKit`只用于构造模拟「拒绝授权」的`NSError`，未做真实屏幕捕获 |
| WindowTrackerLayoutTests | BalloonSpaceTests | 9 | 0 | 0.001 | | | | L1 | |
| WorldMeshTests | BalloonMeshKitTests | 2 | 0 | 2.442 | | | | L1 | |
| WorldTests | BalloonCoreTests | 13 | 0 | 20.819（改判据后同） | | | | L1 | |

### 第二层清单（供`scripts/dev/test_fast.sh`直接引用）

只有6个真正有跨进程资源冲突的(a)类套件，全部不随`--slow`门控（第二层总会跑到，但单跑合计
约6秒，代价可忽略）：

```
DisplayRebuildTests  ClickFlickerTests  SameFrameSkipTests
VerticalDualDisplayTests  RenderSurfaceTests  FrameLoopProbeTests
```

其余 **77个套件**留在第一层并行池（含8个单纯慢的套件——它们不移动；含3个探针型慢套件——
只受`BALLOON_SLOW_TESTS`门控，不随层级搬动）。

## 二、`scripts/dev/test_fast.sh`用法

```bash
scripts/dev/test_fast.sh                 # 日常：3个慢探针套件跳过（近乎0耗时）
scripts/dev/test_fast.sh --slow          # 出包前：3个慢探针套件也跑，数目与串行全量基线逐位对齐
scripts/dev/test_fast.sh --workers 6     # 覆盖并行worker数（默认 核数-2；机器不空闲时手动调低）
scripts/dev/test_fast.sh --scratch-path .build-x
scripts/dev/test_fast.sh --filter Foo    # 追加透传给两层各自的swift test（不覆盖脚本自带的清单）
scripts/dev/test_fast.sh --skip Bar      # 追加透传给第一层
```

原始xctest输出落`data/tests/test-fast-<日期>.log`（另有`test-fast-layer1-<日期>.log`/
`test-fast-layer2-<日期>.log`两份分层日志），跑完在stdout打印两层各自墙钟、worker数与汇总行。

`--skip`/`--filter`均可重复传入并按或（OR）叠加——本机SwiftPM（swift-driver 1.148.6，
Swift 6.3.3）实测确认：多个`--skip`各自排除，多个`--filter`各自纳入，二者组合是
「先按全部`--filter`并集选中，再按全部`--skip`并集排除」，未见版本差异，脚本按这一行为写。
（`--list-tests`在本机SwiftPM上已弃用且不接受`--skip`/`--filter`，改用`swift test`直接跑
一个极小子集来验证参数语义。）

`swift test --parallel`不打印整体的`Executed N tests, with S skipped and F failures`汇总行
（只打`[n/N] Testing Target.Class/method`压缩进度，失败或崩溃的用例事后被单独隔离重跑一次、
各自打一段独立汇总）——`summarize()`函数对并行日志改成「进度计数到N项 + 隔离重跑合计失败数」，
**跳过数在这种压缩格式里不出现**（本轮试跑时发现的SwiftPM行为，不是脚本bug）：日常模式下第一层
如果有跳过的用例（目前全库唯一的跳过`VerticalDualDisplayTests`那条在第二层，第一层理论上应为0），
`summarize()`报不出跳过数，需要人工核对`data/tests/test-fast-layer1-<日期>.log`里`Test skipped`
出现的次数作为交叉验证。

## 三、试跑数字

试跑机器：本机（10核，`sysctl -n hw.ncpu`），试跑时主工作树另有一个agent在跑物理探针与五个套件，
且本次试跑前作者误留了一个占着默认`.build`的全量串行进程（已由协调者指出并现场kill，见下），
机器并不空闲，故按任务口径把worker数摁到6；**这次试跑的墙钟不能当「空载」基线用，下一轮机器
空闲时应重跑一次核对**。

### 第一次试跑（设计一，已废弃）——把8个长套件也挪进第二层串行

命令：`scripts/dev/test_fast.sh --slow --scratch-path .build2 --workers 6`（用`.build2`是因为
默认`.build`被作者误启的全量串行进程占住，详见下）。

| | 墙钟 | worker | 用例 | 跳过 | 失败 |
|---|---|---|---|---|---|
| 第一层（并行，跳过15个套件） | 339s | 6 | 605（进度计数） | 0 | 2（`SqueezeReleaseThresholdTests`那条已知失败，2处断言同属1个测试方法） |
| 第二层（串行，15个套件） | 2648s | - | 89 | 1 | 0 |
| **合计** | **2987s** | | 694 | 1 | 2 |

对比串行基线2811.278s：**2987s反而更长（1.06倍），完全没有提效**——原因见「零、设计走过的
弯路」。这次试跑仍有价值：证明了694/1的用例总数与跳过数对得上、失败集合是基线三处失败之一
（`SqueezeReleaseThresholdTests`留红，`PerformanceMonitorTests`这次跑绿，基线本身记它「3次单跑
1红2绿」的不稳定性），**没有出现任何并行造成的假红**（唯一的失败是基线已知的、单跑也复现的）。
按此发现改成设计二（当前版本），重跑。

### 第二次试跑（设计二，当前版本）——只把6个真资源冲突套件挪进第二层

命令：`scripts/dev/test_fast.sh --slow --scratch-path .build --workers 6`（kill掉误留进程、
`.build`锁已释放后改回默认路径）。原始日志：`data/tests/test-fast-2026-09-19.log`
（另有`test-fast-layer1-2026-09-19.log`/`test-fast-layer2-2026-09-19.log`分层日志）。

| | 墙钟 | worker | 用例（进度计数/清点） | 跳过 | 失败 |
|---|---|---|---|---|---|
| 第一层（并行，跳过6个套件） | 1641s | 6 | 657 | 0（压缩输出里不打印跳过，人工核对`grep -c "Test skipped" test-fast-layer1-2026-09-19.log`=0） | 2（`SqueezeReleaseThresholdTests.testRetreatedBalloonReturnsOnlyAfterTheWindowStopsPressingIt`一条用例2处断言，与基线逐字节相同，唯一一次隔离重跑） |
| 第二层（串行，6个套件） | 7s | - | 37 | 1（`VerticalDualDisplayTests`已知环境门控跳过） | 0 |
| **合计** | **1648s** | | **694** | **1** | **2** |

对照串行基线**2811.278s**：1648s ≈ 基线的**58.6%**，即**约1.71倍提速**（省下约1163秒／19.4分钟）。
694/1逐位对齐；失败集合（`SqueezeReleaseThresholdTests`那条已知留红）是基线3处失败的真子集——
缺的那一处是`PerformanceMonitorTests`，基线文档自己记它「3次单跑1红2绿」，本次恰好跑绿，不是
并行引入的差异。**未发现任何并行造成的假红**：全程只有一次隔离重跑（`SqueezeReleaseThresholdTests`），
且断言文本、行号与基线完全一致；`CoveredScreenTests`的全部12项在并行池里正常跑完、无一失败，
决策196/207记的「高负载下整进程退出」这次没有触发（原始日志`grep -n CoveredScreenTests
test-fast-layer1-2026-09-19.log`可见12条`Testing`行、无`error:`/无隔离重跑）。

**未达到「20分钟上下」的目标**，原因是试跑时机器不空闲：主工作树另一个agent全程在跑物理探针，
外加本次试跑前作者误留过一个占`.build`的全量串行进程（协调者发现后已现场kill，见「零」节）；
`--num-workers`也按协调者指示摁在6（本机10核，空载时按脚本默认应为8）。**下一轮机器空闲、
用默认worker数（核数-2）重跑一次，数字记进本节**，预期会更接近20分钟。

## 四、已知问题与未做的事

- **B12（探针类测试改写留档文件）未在本轮修**：`FullscreenCornerAreaTests`
  （`Tests/BalloonSpaceTests/FullscreenCornerAreaTests.swift:157`，写
  `data/perf/fullscreen-corner-area-2026-09-17.md`）与`OutlineAndSilhouetteAliasingInvestigationTests`
  （`Tests/BalloonSpaceTests/OutlineAndSilhouetteAliasingInvestigationTests.swift:172/255/280`，写
  `data/investigations/outline-and-silhouette-aliasing/*.md`）每次带`--slow`跑都会覆盖同名文件。
  按方案B15任务口径本轮不修，只在此指出位置；本轮加的`BALLOON_SLOW_TESTS`门控只解决「日常全量
  要不要跑它们」，不解决「跑的时候写不写文件」。
- **`NozzleSqueezeTests`（59.460s）、`SurfaceForceTests`（53.347s）与另外8个更慢的套件都留在
  第一层**：按「零、设计走过的弯路」的结论，纯CPU密集、无跨进程资源冲突的套件不移动，靠
  `swift test --parallel`按单条测试方法调度自然摊薄；只有真正有资源冲突的6个套件才进
  `LAYER2_SUITES`。
- **`PerformanceMonitorTests`与`SqueezeReleaseThresholdTests`两条基线自带的失败未处理**：分别是
  用例自身口径不稳、与需求方尚未定案的行为改变，均与本轮并行化无关，不在B15范围内。
- **SwiftPM `--list-tests`已弃用**：本机版本下`swift test list`不接受`--skip`/`--filter`，验证
  参数语义时改用真实跑一个两三条用例的小过滤集替代，脚本本身不依赖`--list-tests`。
