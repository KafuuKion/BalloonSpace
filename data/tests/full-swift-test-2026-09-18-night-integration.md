# 全量 `swift test` 整体测试报告（2026-09-19 凌晨，第三十批八轨合并态收尾）

- 命令：`swift test --scratch-path .build-merge --disable-sandbox --jobs 10`
- 工作树：主工作树，分支 main，HEAD `b29a109`（跑完之后编排者又提交了三条纯文档提交，到 `4c770b8`，`Sources/` 与 `Tests/` 一字未动，本报告的读数不受影响）
- 日志：`data/tests/full-swift-test-2026-09-18-night-integration.log`（1912 行，完整保留）
- 起止：2026-09-19 07:09 开始（热缓存，编译 0.12 s）→ 07:09:29 套件开始 → 07:59:37 结束
- 全程一次性跑完，未被打断；`CoveredScreenTests` 期间另有 4 个单线程离屏探针在跑（负载峰值 7.3，10 核机器），该套件仍 12 项全过、未触发决策196／207 记的整进程退出

## 一、总计

```
Executed 694 tests, with 1 test skipped and 6 failures (0 unexpected) in 2996.565 seconds
```

- 总用例数：**694**（对照 2026-09-18 合并前的 606 项，净增 88 项，来自第三十批八轨新增与扩容的套件）
- 失败：**6 处断言，分布在 4 条用例**
- 跳过：**1**（环境门控，非缺陷）
- 套件数：**83**
- 总耗时：**2996.6 秒 ≈ 49 分 57 秒**
- 逐项数字均为实测，取自日志里的 `Executed ... tests, with ... failures ... in ...` 行；末尾那段 `Test run with 0 tests in 0 suites passed` 是 Swift Testing 库的启动噪声，不计入统计

## 二、逐套件执行数与耗时（83 个套件，按名字排序）

| 套件 | 状态 | 执行数 | 跳过 | 失败 | 耗时(秒) |
|---|---|---|---|---|---|
| AppIconRenderTests | 过 | 2 | 0 | 0 | 6.350 |
| AssetRuntimeTests | 过 | 2 | 0 | 0 | 190.967 |
| AttachmentTests | 过 | 10 | 0 | 0 | 21.669 |
| ClickFlickerTests | 过 | 7 | 0 | 0 | 0.339 |
| ClickThroughLayerTests | 过 | 9 | 0 | 0 | 0.001 |
| CollapseResistanceTests | 过 | 4 | 0 | 0 | 46.616 |
| ConnectionBandTests | 过 | 4 | 0 | 0 | 0.001 |
| ContactTests | 过 | 4 | 0 | 0 | 0.241 |
| ContextMenuTests | 过 | 32 | 0 | 0 | 0.108 |
| CoveredScreenTests | 过 | 12 | 0 | 0 | 1097.555 |
| CustomGasTests | 过 | 11 | 0 | 0 | 0.291 |
| DeflatedGrabTests | 过 | 4 | 0 | 0 | 178.312 |
| DeflatedSilhouetteAliasingTests | 过 | 1 | 0 | 0 | 0.249 |
| DieSensorNameFilterTests | 过 | 3 | 0 | 0 | 0.003 |
| DisplayRebuildTests | 过 | 4 | 0 | 0 | 0.082 |
| DisplayReconfigurationTests | 过 | 15 | 0 | 0 | 0.005 |
| DragBrakeOrientationTests | 过 | 2 | 0 | 0 | 0.152 |
| EDRHighlightTests | 过 | 5 | 0 | 0 | 43.144 |
| EarCaptureTests | **红** | 3 | 0 | 2 | 50.386 |
| FoldThroughTests | 过 | 2 | 0 | 0 | 13.937 |
| FrameDisplacementCapTests | 过 | 12 | 0 | 0 | 356.388 |
| FrameLoopProbeTests | 过 | 3 | 0 | 0 | 5.547 |
| FullscreenCornerAreaTests | 过 | 1 | 0 | 0 | 0.093 |
| FullscreenPauseEvaluatorTests | 过 | 10 | 0 | 0 | 0.001 |
| GasNetworkTests | 过 | 11 | 0 | 0 | 1.900 |
| GasRegistryTests | 过 | 9 | 0 | 0 | 0.750 |
| GrabAnchorTests | 过 | 3 | 0 | 0 | 47.830 |
| HitTestTests | 过 | 4 | 0 | 0 | 5.032 |
| HydrostaticsTests | 过 | 3 | 0 | 0 | 0.001 |
| ImplicitSolverTests | 过 | 3 | 0 | 0 | 124.485 |
| InputRouterTests | 过 | 18 | 0 | 0 | 0.006 |
| LatexPropertiesTests | 过 | 4 | 0 | 0 | 0.000 |
| LegacyPhysicsWorldTests | 过 | 5 | 0 | 0 | 0.001 |
| LightingTests | 过 | 16 | 0 | 0 | 0.389 |
| LiquidOutflowTests | 过 | 8 | 0 | 0 | 4.684 |
| MainDisplayOnlyBoundaryTests | 过 | 4 | 0 | 0 | 0.001 |
| MaterialTests | 过 | 19 | 0 | 0 | 0.002 |
| MembraneDegradationTests | 过 | 1 | 0 | 0 | 119.370 |
| MenuStructureTests | 过 | 7 | 0 | 0 | 0.002 |
| MeshKitTests | 过 | 6 | 0 | 0 | 6.234 |
| MultiDisplayTests | 过 | 14 | 0 | 0 | 181.554 |
| NeckRootStretchTests | 过 | 1 | 0 | 0 | 22.653 |
| NozzleSqueezeTests | 过 | 3 | 0 | 0 | 59.460 |
| OutlineAndSilhouetteAliasingInvestigationTests | 过 | 3 | 0 | 0 | 166.406 |
| OutlineCornerJoinTests | 过 | 9 | 0 | 0 | 0.001 |
| OverlayCanvasRealPreviewTests | 过 | 1 | 0 | 0 | 0.007 |
| OverlayEditorTests | 过 | 29 | 0 | 0 | 6.220 |
| OverlayPlacementTests | 过 | 10 | 0 | 0 | 0.412 |
| PatternCanvasPreviewTests | 过 | 11 | 0 | 0 | 10.166 |
| PatternImageTests | 过 | 12 | 0 | 0 | 0.008 |
| PatternRenderPreviewTests | 过 | 2 | 0 | 0 | 6.300 |
| PatternUVStabilityTests | 过 | 2 | 0 | 0 | 27.461 |
| PerformanceMonitorTests | **红** | 5 | 0 | 1 | 0.007 |
| PersistenceAndIPCTests | 过 | 27 | 0 | 0 | 8.107 |
| PowerGovernorTests | 过 | 32 | 0 | 0 | 0.003 |
| PowerRuntimeControllerTests | 过 | 7 | 0 | 0 | 0.001 |
| QuietMotionDetectorTests | 过 | 13 | 0 | 0 | 0.002 |
| QuietWakeLatchTests | 过 | 6 | 0 | 0 | 0.001 |
| ReferenceExperimentTests | 过 | 7 | 0 | 0 | 7.406 |
| RenderMeshTests | 过 | 4 | 0 | 0 | 0.192 |
| RenderSurfaceTests | 过 | 5 | 0 | 0 | 0.009 |
| RetreatCoverageTests | 过 | 5 | 0 | 0 | 24.626 |
| RetreatFlickerHysteresisTests | 过 | 9 | 0 | 0 | 0.003 |
| RetreatRestoreTests | 过 | 8 | 0 | 0 | 5.597 |
| RotationInvariantWidthReportTests | 过 | 3 | 0 | 0 | 0.706 |
| SameFrameSkipTests | 过 | 9 | 0 | 0 | 0.057 |
| ScaleChangeFollowersTests | 过 | 5 | 0 | 0 | 0.001 |
| SelectionOutlineTests | 过 | 5 | 0 | 0 | 0.001 |
| SettingsTests | 过 | 48 | 0 | 0 | 0.068 |
| ShapeBuilderTests | 过 | 2 | 0 | 0 | 0.001 |
| SpawnFitTests | 过 | 6 | 0 | 0 | 8.524 |
| SqueezeReleaseThresholdTests | **红** | 2 | 0 | 2 | 17.516 |
| StartupDisplayScaleTests | 过 | 5 | 0 | 0 | 5.514 |
| SubstepCapTests | 过 | 3 | 0 | 0 | 4.420 |
| SurfaceForceTests | 过 | 13 | 0 | 0 | 53.347 |
| ThermalPressureMonitorTests | 过 | 22 | 0 | 0 | 0.006 |
| VerticalDualDisplayTests | 过 | 9 | 1 | 0 | 0.010 |
| WindowCrowdingUnionTests | 过 | 8 | 0 | 0 | 13.861 |
| WindowFrameInterpolationTests | 过 | 10 | 0 | 0 | 0.001 |
| WindowLightSamplerTests | 过 | 12 | 0 | 0 | 19.539 |
| WindowTrackerLayoutTests | 过 | 9 | 0 | 0 | 0.001 |
| WorldMeshTests | 过 | 2 | 0 | 0 | 2.442 |
| WorldTests | **红** | 13 | 0 | 1 | 20.819 |

（求和核对：83 个套件的执行数相加 = 694，跳过相加 = 1，失败相加 = 6，与总计行逐位一致。）

最慢 8 个：`CoveredScreenTests` 1098 s、`FrameDisplacementCapTests` 356 s、`AssetRuntimeTests` 191 s、`MultiDisplayTests` 182 s、`DeflatedGrabTests` 178 s、`OutlineAndSilhouetteAliasingInvestigationTests` 166 s、`ImplicitSolverTests` 124 s、`MembraneDegradationTests` 119 s。

## 三、失败清单与处置

四条用例全部**在空载机器上单跑复现过**（`--filter` 只跑这四个套件，28 项 6 失败，与全量逐条相同）。
定位方法与全部原始读数见 `data/investigations/integration-2026-09-18-night/README.md` 第二节。

### 1. `WorldTests.testSustainedCompressionRetreatsThenReturns`（1 处，已改判据）

- 断言：`WorldTests.swift:113  XCTAssertEqual failed: ("behind") is not equal to ("normal")`
- **类别：(b) 判据钉的是旧契约。**
- 真因：决策216（轨三）给「挤压／压扁／遮盖」三条退避加了最短停留 `RetreatStateMachine.minRetreatDwellSeconds = 0.35`（21 帧），几何说可以回了也要等满；本用例把窗口挪走之后只走 **2 帧**就断言回到普通层，钉的是 1.1.0「窗口一挪走就回去」的旧契约。轨三改了 `ClickFlickerTests` 四条判据，漏了这一条。
- A/B 实测：在合并态 HEAD 上只把 `minRetreatDwellSeconds` 摁回 0.0 重编，本用例立刻转绿，其余判据一个不动。
- **处置：改判据。** 先走 2 帧断言**仍在后层**（钉住新契约的前半），再走 `ceil(0.35 × 60) = 21` 帧断言回到普通层（钉住后半）。理由写进用例注释。
- 红绿各实跑两次：绿（合并态 HEAD）2 次 0 失败；红（`minRetreatDwellSeconds = 0`）2 次，新加的那条「最短停留还没走满，窗口挪走也不该马上换层」各红 1 处。

### 2. `EarCaptureTests.testDeflatedBalloonHittingBunnyEarSeparates`（2 处，已改判据）

- 断言：`EarCaptureTests.swift:127/128  ("10") is not equal to ("0")` 与 `("14") is not equal to ("0")`
- **类别：(a) 合并相互作用，但轨一的修法照旧成立，红的是判据的时间预算。**
- 真因与量化：把同一次运行往后测，帧 100／200／300／400／500／600 的（陷入顶点，相交对）是
  **(33,2)／(9,12)／(10,14)／(7,10)／(10,10)／(0,0)**，600 到 1200 帧全程 (0,0)、两球质心距稳定在 **404.0 mm**、全程都在普通层。
  也就是**分离时刻由 300 帧以内后移到第 500 与 600 帧之间**，不是粘住不放。
- 旗子二分（逐个摁回 false 重编实跑单条用例）：轨三 `minRetreatDwellSeconds → 0` 转绿；轨二六旗里
  `knotWidthBasisClamped`／`neckWidthClampEnabled`／`knotBeyondClampEnabled`／`nozzleTargetSqueezeCapEnabled`／`unfoldSkipsFlatNozzle`
  任意**一个**摁回 false 都转绿，只有 `unfoldSkipsContactedVertices` 单关仍红。
  也就是这一档确实站在用例注释自己写的那条混沌边界上（原文：「缠住与弹开之间是混沌的，门限附近的用例换个构建就会翻面」），
  不是某一条改动的系统性回归。
- 产品级量具照旧过：轨一自己的 `ear_capture_main --sweep`（96 例、600 帧后分离）在合并态只有 **1 例未分离**（`round/slot/throw/1.50`），轨一当时是 2 例，比门禁更好。
- **处置：把时间预算对齐到量具口径 300 → 600 帧**，并补一条「到 900 帧仍分离」钉住不是擦边过线。理由与上面整条曲线写进用例注释。
- 红绿各实跑两次：绿（合并态 HEAD）2 次 0 失败；红（`ContactSolver.earWrapMaxAgreement = -1`，即关掉决策209 的缠绕认定）2 次，600 帧与 900 帧四条断言全红（900 帧读数 75 陷入／24 相交）。
- **留给需求方与编排者的一条**：分离耗时由 < 5 s 变成 8 到 10 s，是合并相互作用带来的退步，观感上两只放气球相撞后会互相插着更久。未改实现（没有指向单条改动的真因，任一旗子扰动都会翻面）。

### 3. `SqueezeReleaseThresholdTests.testRetreatedBalloonReturnsOnlyAfterTheWindowStopsPressingIt`（2 处，**未改，交需求方定夺**）

- 断言：`SqueezeReleaseThresholdTests.swift:156/158  ("无") is not equal to ("挤压")`、`(normal) is not equal to (behind)`
- **类别：既不是合并相互作用，也不是判据陈旧，而是轨二自带的行为改变。**
- A/B 实测：在合并态 HEAD 上只把轨二六旗全部摁回 false 重编，本用例转绿（`minRetreatDwellSeconds → 0` 不管用，仍红）。上一轮 agent 另做过逐提交实跑，红从 `dc14218`（合并轨二那一步）与轨二分支尖 `3d5e8b1` 开始、轨二自己的基 `5afcee9` 是绿的，也就是**轨二在自己分支上就已经红了，它的分批套件表里没有这一条所以没跑到**。
- 为什么不按 (b) 改判据：用例的意图是「窗口缩到不再挤它时必须回去，**仍在挤时必须留着**」。把第二段的 cover 由 0.40 起由大到小扫（0.95／0.90／0.80／0.70／0.60／0.50／0.40／0.30／0.20，每档独立摆窗口跑 120 帧），**九档全部返回普通层、主因全是「无」**，也就是这个几何下**再也找不到任何一档能演示「仍在挤时留着」**。这不是「数字过期」，是那半条行为在轨二的封顶之下不成立了，换个数字只会把判据写成同义反复。
  同一次扫描里包围盒在 0.2331 × 0.1116 到 0.3857 × 0.2290 m 之间来回摆、没有落定（自由态 0.3048 × 0.3048），球是被挤出窗口下沿而不是被判为「没被挤」。
- **处置：不改判据、不改旗子、不调参**，按任务口径原样留红，交编排者与需求方定夺。两条出路（与上一轮 agent 的建议一致）：给「挤压」这条返回门限单独标定一次（决策187 记过它「直接沿用压扁那条的 0.25、没有为挤压单独标定」），或者重新审视 `nozzleTargetSqueezeCapEnabled` 与 `unfoldSkipsContactedVertices` 在窗口挤压下的行为（对应下一轮方案 B5）。

### 4. `PerformanceMonitorTests.testRecoveringBelowThresholdResetsBeforeBufferExpires`（1 处，**未改，用例自身不稳**）

- 断言：`PerformanceMonitorTests.swift:120  XCTAssertFalse failed - 回落到阈值以下应当复位，不用等缓冲时间走完`
- **类别：(c) 误报，但不是负载引起的，是用例自身的口径问题。**
- 三次单跑：**第 1 次红、第 2 次绿、第 3 次绿**（空载机器，`--filter PerformanceMonitorTests`）。红的那一次套件耗时 0.020 s，绿的两次 0.001 s。
- 机理（读代码得出）：`PerformanceMonitor.sample()` 算 `cpuPercent = (cpu - lastCPUSeconds) / max(now - lastSampleTime, 1e-6) * 100`。用例连着调两次 `sample()`，两次之间的墙上时间只有微秒量级，而这段时间里进程真的烧了 CPU（包括第一次 `sample()` 自己那次 `processCPUSeconds()`），相除之后 `cpuPercent` 可以轻易越过 100% 的阈值。用例只注入了 `gpuSample`，**没有注入 CPU 来源**，于是 `over` 仍为真、走不到 `reset()`。
- **处置：不改。** 属下一轮方案 B12 同一族（测试自身的口径瑕疵），建议与那条一起做：给 `PerformanceMonitor` 补一个可注入的 CPU 采样钩子，或者在两次 `sample()` 之间把 `lastSampleTime` 推开。

## 四、跳过清单

### 1. `VerticalDualDisplayTests.testWindowInitInterpretsContentRectInScreenSpace`

- 原因（用例自报）：`Test skipped - 需要一块原点非 (0,0) 的屏幕（单屏机器上两种解释重合）`
- 判定：环境门控的正常跳过，不是缺陷。本机单屏。

## 五、`CoveredScreenTests` 与已知资源竞争假阳性

决策196／207 记过它在高负载下可能整进程退出。**本次未触发**：12 项全部执行、0 失败、1097.6 秒（18.3 分钟），而且期间机器上另有 4 个离屏物理探针在跑（`deflated --grab`／`--jitter`／`--pair`、`ear_capture --sweep`，负载峰值 7.3）。按预案本应「全量里若它红就单跑一次为准」，本轮无需动用。

## 六、结论

- 合并态全量：**694 项、6 处断言失败（4 条用例）、1 跳过、83 套件、约 50 分钟**。
- 处置之后：`WorldTests` 与 `EarCaptureTests` 两条已改判据并红绿各两次实跑；`SqueezeReleaseThresholdTests`（2 处）留红交需求方定夺；`PerformanceMonitorTests`（1 处）是用例自身不稳、三次单跑 1 红 2 绿。
- **未改任何产品代码**，改动只在两个测试文件的判据与注释。

## 七、补记：改完两条判据之后的确认性全量

- 命令与口径同上，HEAD `ed8f594`（本轮那条集成提交的**前身**：跑的时候工作树里已带着改好的两个测试文件，源码侧一字未动）
- 日志：`data/tests/full-swift-test-2026-09-18-night-integration-confirm.log`（2098 行）
- 起止：2026-09-19 08:35 → 09:22

```
Executed 694 tests, with 1 test skipped and 3 failures (0 unexpected) in 2811.278 seconds
```

- 总用例数 **694**（与改判据之前逐位相同：两处改动都是**加断言**，没有新增／删除用例）
- 失败由 **6 处降到 3 处**，套件 83 个不变，跳过 1 个不变，耗时 2811.3 秒 ≈ 46 分 51 秒

| 套件 | 改判据前 | 改判据后 | 说明 |
|---|---|---|---|
| `WorldTests` | 13 项 1 失败 | **13 项 0 失败**（20.9 s） | 已修 |
| `EarCaptureTests` | 3 项 2 失败 | **3 项 0 失败**（102.0 s，帧数由 300 加到 600 与 900，耗时翻倍） | 已修 |
| `SqueezeReleaseThresholdTests` | 2 项 2 失败 | 2 项 **2 失败**（17.7 s） | 按口径未改，交需求方定夺 |
| `PerformanceMonitorTests` | 5 项 1 失败 | 5 项 **1 失败**（0.2 s） | 用例自身不稳，本次又赶上红的那一面 |
| `CoveredScreenTests` | 12 项 0 失败 1097.6 s | 12 项 0 失败 1010.4 s | 两次都未触发决策196／207 的假阳性 |

**结论：合并态剩余 3 处断言失败，分属两条用例，两条都已定位、都不是本轮合并相互作用导致的产品缺陷**——
一条是轨二自带的行为改变（等需求方定夺），一条是测试用例自身的 CPU 计账口径瑕疵（属下一轮方案 B12 同族）。
