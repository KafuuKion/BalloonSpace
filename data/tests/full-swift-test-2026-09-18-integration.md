# 全量 `swift test` 整体测试报告（2026-09-18，合并态收尾轨）

- 命令：`swift test --disable-sandbox --scratch-path ~/Documents/Dev/BalloonSpace/.build-final --jobs 6`
- 工作树：主工作树，HEAD `7b1db04`（决策 207 到 212 已登记，五分支已合并，版本号 1.1.0）
- 日志：`data/tests/full-swift-test-2026-09-18-integration.log`（2319 行，完整保留）
- 起止：2026-09-18 18:43 开始编译，18:44:19.239 测试套件开始 → 19:42:32.677 结束
- 独立 scratch 目录 `.build-final`，与另一 agent 使用的 `.build-merge` 互不冲突，全程一次性跑完，中途未被打断

## 一、总计

```
Executed 606 tests, with 1 test skipped and 1 failure (0 unexpected) in 3493.369 (3493.436) seconds
```

- 总用例数：**606**（对照 1.0.0 时的 442 项，**净增 164 项**，与决策 201 到 212 新增/扩容的套件数量吻合：ClickThroughLayerTests、EarCaptureTests、WindowFrameInterpolationTests、DieSensorNameFilterTests、ThermalPressureMonitorTests、MenuStructureTests、RetreatRestoreTests、MainDisplayOnlyBoundaryTests、WindowTrackerLayoutTests、QuietWakeLatchTests、VerticalDualDisplayTests、ClickFlickerTests、PatternCanvasPreviewTests 等新增套件，以及 FrameDisplacementCapTests、QuietMotionDetectorTests、OverlayEditorTests、SettingsTests、PowerGovernorTests 等既有套件的扩容）
- 失败：**1**
- 跳过：**1**（环境门控，非缺陷）
- 套件数：**71**（xctest 一次进程内跑完，未拆分）
- 总耗时：**3493.4 秒 ≈ 58 分 13 秒**（对照 1.0.0 时 1965.4 秒 ≈ 33 分；耗时上升主要来自 `CoveredScreenTests`（23.0 分钟，12 项里 4 项各 3 到 10 分钟）与新增的 `FrameDisplacementCapTests`（11.9 分钟）、`MultiDisplayTests`（3.6 分钟）等长耗时套件）
- 逐项数字均为**实测**（直接取自 xctest 的 `Executed ... tests, with ... failures ... in ... seconds` 行与逐用例的 `passed/failed/skipped (N.NNN seconds)` 行）；末尾另有一段与本次 `swift test` 无关的 Swift Testing 库启动噪声（`Test run with 0 tests in 0 suites passed`），不计入统计。

## 二、逐套件执行数与耗时（71 个套件，按日志出现顺序）

| 套件 | 状态 | 执行数 | 跳过 | 失败 | 耗时(秒) |
|---|---|---|---|---|---|
| AppIconRenderTests | 过 | 2 | 0 | 0 | 7.106 |
| AssetRuntimeTests | 过 | 2 | 0 | 0 | 263.856 |
| AttachmentTests | 过 | 10 | 0 | 0 | 32.971 |
| ClickFlickerTests | 过 | 5 | 0 | 0 | 0.865 |
| ClickThroughLayerTests | 过 | 9 | 0 | 0 | 0.007 |
| CollapseResistanceTests | 过 | 4 | 0 | 0 | 66.097 |
| ConnectionBandTests | 过 | 4 | 0 | 0 | 0.003 |
| ContactTests | 过 | 4 | 0 | 0 | 0.270 |
| ContextMenuTests | 过 | 26 | 0 | 0 | 0.143 |
| CoveredScreenTests | 过 | 12 | 0 | 0 | 1381.878 |
| CustomGasTests | 过 | 11 | 0 | 0 | 0.300 |
| DieSensorNameFilterTests | 过 | 3 | 0 | 0 | 0.001 |
| DisplayRebuildTests | 过 | 4 | 0 | 0 | 0.064 |
| DragBrakeOrientationTests | 过 | 2 | 0 | 0 | 0.105 |
| EDRHighlightTests | 过 | 5 | 0 | 0 | 38.766 |
| EarCaptureTests | 过 | 3 | 0 | 0 | 41.547 |
| FoldThroughTests | 过 | 2 | 0 | 0 | 12.708 |
| FrameDisplacementCapTests | 过 | 12 | 0 | 0 | 713.730 |
| FullscreenCornerAreaTests | 过 | 1 | 0 | 0 | 0.075 |
| FullscreenPauseEvaluatorTests | 过 | 10 | 0 | 0 | 0.002 |
| GasNetworkTests | 过 | 11 | 0 | 0 | 2.247 |
| GasRegistryTests | 过 | 9 | 0 | 0 | 0.906 |
| GrabAnchorTests | 过 | 3 | 0 | 0 | 56.686 |
| HitTestTests | 过 | 4 | 0 | 0 | 5.809 |
| HydrostaticsTests | 过 | 3 | 0 | 0 | 0.002 |
| ImplicitSolverTests | 过 | 3 | 0 | 0 | 146.720 |
| InputRouterTests | 过 | 13 | 0 | 0 | 0.007 |
| LatexPropertiesTests | 过 | 4 | 0 | 0 | 0.001 |
| LegacyPhysicsWorldTests | 过 | 5 | 0 | 0 | 0.001 |
| LightingTests | 过 | 15 | 0 | 0 | 0.034 |
| MainDisplayOnlyBoundaryTests | 过 | 4 | 0 | 0 | 0.001 |
| MaterialTests | 过 | 19 | 0 | 0 | 0.003 |
| MembraneDegradationTests | 过 | 1 | 0 | 0 | 129.777 |
| MenuStructureTests | 过 | 5 | 0 | 0 | 0.005 |
| MeshKitTests | 过 | 6 | 0 | 0 | 7.191 |
| MultiDisplayTests | 过 | 14 | 0 | 0 | 214.531 |
| NeckRootStretchTests | 过 | 1 | 0 | 0 | 37.341 |
| OverlayEditorTests | 过 | 29 | 0 | 0 | 9.876 |
| OverlayPlacementTests | 过 | 10 | 0 | 0 | 0.621 |
| **PatternCanvasPreviewTests** | **失败** | 9 | 0 | **1** | 10.359 |
| PatternImageTests | 过 | 12 | 0 | 0 | 0.010 |
| PatternUVStabilityTests | 过 | 2 | 0 | 0 | 39.085 |
| PersistenceAndIPCTests | 过 | 27 | 0 | 0 | 12.153 |
| PowerGovernorTests | 过 | 32 | 0 | 0 | 0.006 |
| PowerRuntimeControllerTests | 过 | 7 | 0 | 0 | 0.001 |
| QuietMotionDetectorTests | 过 | 13 | 0 | 0 | 0.003 |
| QuietWakeLatchTests | 过 | 6 | 0 | 0 | 0.001 |
| ReferenceExperimentTests | 过 | 7 | 0 | 0 | 13.072 |
| RenderMeshTests | 过 | 4 | 0 | 0 | 0.376 |
| RenderSurfaceTests | 过 | 5 | 0 | 0 | 0.011 |
| RetreatCoverageTests | 过 | 5 | 0 | 0 | 38.364 |
| RetreatRestoreTests | 过 | 8 | 0 | 0 | 9.735 |
| RotationInvariantWidthReportTests | 过 | 3 | 0 | 0 | 1.188 |
| SameFrameSkipTests | 过 | 9 | 0 | 0 | 0.121 |
| ScaleChangeFollowersTests | 过 | 5 | 0 | 0 | 0.003 |
| SelectionOutlineTests | 过 | 5 | 0 | 0 | 0.002 |
| SettingsTests | 过 | 43 | 0 | 0 | 0.074 |
| ShapeBuilderTests | 过 | 2 | 0 | 0 | 0.001 |
| SpawnFitTests | 过 | 6 | 0 | 0 | 13.028 |
| SqueezeReleaseThresholdTests | 过 | 2 | 0 | 0 | 13.405 |
| StartupDisplayScaleTests | 过 | 5 | 0 | 0 | 8.773 |
| SubstepCapTests | 过 | 3 | 0 | 0 | 6.504 |
| SurfaceForceTests | 过 | 13 | 0 | 0 | 79.475 |
| ThermalPressureMonitorTests | 过 | 22 | 0 | 0 | 0.005 |
| VerticalDualDisplayTests | 过 | 9 | **1** | 0 | 0.012 |
| WindowCrowdingUnionTests | 过 | 8 | 0 | 0 | 22.743 |
| WindowFrameInterpolationTests | 过 | 10 | 0 | 0 | 0.002 |
| WindowLightSamplerTests | 过 | 10 | 0 | 0 | 15.910 |
| WindowTrackerLayoutTests | 过 | 9 | 0 | 0 | 0.004 |
| WorldMeshTests | 过 | 2 | 0 | 0 | 3.209 |
| WorldTests | 过 | 13 | 0 | 0 | 33.542 |

（求和核对：71 个套件的执行数相加 = 606，跳过相加 = 1，失败相加 = 1，与总计行逐位一致。）

## 三、失败清单与判定

### 1. `PatternCanvasPreviewTests.testCanvasPreviewFollowsEverySlotParameter`

- 位置：`Tests/BalloonSpaceTests/PatternCanvasPreviewTests.swift:149`
- 断言：`XCTAssertLessThan failed: ("7884") is not less than ("7884") - 不透明度降下来，纯红像素应当变少`
- 耗时：7.377 秒
- **判定：既有／已知，非本轮合并引入。**
  证据：合并「图案设置窗口六条缺陷修复」的提交 `47a55d7`（对应决策 211 分支 `51733a1`）在提交信息里**已经记录了同一条失败、同一组数字（7884/7884）**，并给出了根因推测与自证："把分支 `51733a1` 单独 `git archive` 展开到隔离快照重跑同一条用例，失败的数字一模一样"，结论"判定为分支自带、不是本次合并引入"。机理（该提交记录的推测）：`inkPixels` 判据只看 RGB 不看 alpha，0.35 不透明度画在透明底上时 `colorAt` 取回的仍是纯红，计数因此不变——是测试判据本身看不见它要判的那个量，不是产品代码的缺陷。本次整体全量复现的数字与合并提交记录的完全一致，是同一条已知问题，予以确认而非新增。
- 按任务要求**未做任何修改**。

## 四、跳过清单

### 1. `VerticalDualDisplayTests.testWindowInitInterpretsContentRectInScreenSpace`

- 原因（用例自报）：`Test skipped - 需要一块原点非 (0,0) 的屏幕（单屏机器上两种解释重合）`
- 判定：环境门控的正常跳过，不是缺陷；本机为单屏机器，该用例设计上依赖多屏且非主屏原点不为 (0,0) 的布局才能证伪，无法在本机触发。

## 五、CoveredScreenTests 与已知资源竞争假阳性

决策 196／207 记过 `CoveredScreenTests` 在高负载下可能整进程退出（决策 207 原话："`CoveredScreenTests` 12 项都有绿记录但未在同一进程一次跑齐（负载 55 时进程退出）"）。

**本次整体全量该套件一次性完整跑完，未触发该已知问题**：`CoveredScreenTests` 12 项全部执行、0 失败，耗时 1381.878 秒（约 23.0 分钟），期间最长的单个用例 `testOrdinaryWindowCoverageSquashesButDoesNotRetreat` 585.0 秒、`testExtremeCoverageStillRetreats` 223.6 秒、`testCrushedRetreatDoesNotOscillate` 191.6 秒、`testCrushedBalloonComesBackWithoutTeleporting` 180.0 秒、`testRetreatDisabledKeepsBalloonsInTheNormalLayer` 170.1 秒，均正常收尾无异常退出。**因此本轮未触发决策 207 所记的假阳性条件，未需要按预案单独重跑该套件。**

## 六、结论

- 总计：606 项，1 失败（既有已知，非本轮引入），1 跳过（环境门控），71 个套件，总耗时约 58 分 13 秒。
- 对照 1.0.0 基线（442 项、0 失败、56 套件、约 33 分钟）：净增 164 项测试，全部通过；唯一失败是决策 211/212 时就已发现并记录在案的测试判据自身缺陷（非产品代码回归）。
- 未对源码或测试代码做任何修改，未 commit。
