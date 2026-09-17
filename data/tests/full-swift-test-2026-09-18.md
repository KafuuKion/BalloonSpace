# 1.0.0 收尾全量测试结果（2026-09-18）

## 命令与环境

```
swift test --disable-sandbox --scratch-path ~/Documents/Dev/BalloonSpace/.build-final --jobs 6
```

- 原始日志：`data/tests/full-swift-test-2026-09-18.log`
- HEAD（测试时）：`1841d47`（决策200，节能第三批合并）；工作树另有 `Tests/BalloonCoreTests/RenderMeshTests.swift`（他人已改，见下）与 `packaging/Info.plist`（1.0.0 / build 12）未提交改动
- 机器：本机（Apple Silicon），`--jobs 6`，独立 scratch-path，全程无其他构建/测试并行
- 工具链：`swift-driver version: 1.148.6`，Apple Swift 6.3.3（`swiftlang-6.3.3.1.3 clang-2100.1.1.101`），`arm64-apple-macosx26.0`
- 命令壳层起止时间（实测，来自后台任务包裹的 `date` 输出）：`2026-09-18 04:25:19 +08` → `04:58:28 +08`，总耗时 **约 1989 秒（33 分 9 秒）**，含 `swift build` 编译阶段（约 22 秒，"Build complete! (21.61s)"）
- `swift test` 内部报告耗时（XCTest harness 自计时）：**1965.420 秒（约 32 分 45 秒）**
- 退出码：`0`

## 总行

```
Executed 442 tests, with 0 failures (0 unexpected) in 1965.420 (1965.451) seconds
```

- 执行数：**442**
- 失败数：**0**
- 套件数：**56**（`Test Suite 'All tests'` 与 `'BalloonSpacePackageTests.xctest'` 两条聚合行不计入下表）
- 另有 swift-testing（新 Testing 框架）额外运行一次：`Test run with 0 tests in 0 suites passed after 0.001 seconds`（本仓库全部用例走的是 XCTest，这条是工具链自带的空跑，非异常）

## 失败清单

**无失败**。442 项全部通过，含此前唯一已知的红灯 `RenderMeshTests.testSmoothingReducesKinks`——工作树里已有的 `Tests/BalloonCoreTests/RenderMeshTests.swift` 改动（其他 agent 所做、未改动源码，未被本次任务触碰）把 `radius()` 的采样范围改为排除 `asset.nozzle.vertices`（气嘴/结口点集），对应 `data/investigations/rendermesh-kinks-regression/README.md` 给出的「更根本的改法」（选项2，而非简单放宽容差到1.5%）。该改动使 `RenderMeshTests` 套件（3项）本次全部通过，判定为**既有问题已修复**，不是本轮引入的新回归。

## 套件表（按名称排序，全部 passed）

| 测试套件 | 用例数 | 失败数 | 耗时(秒) |
|---|---|---|---|
| AppIconRenderTests | 2 | 0 | 6.841 |
| AssetRuntimeTests | 2 | 0 | 147.882 |
| AttachmentTests | 10 | 0 | 20.050 |
| CollapseResistanceTests | 4 | 0 | 39.314 |
| ConnectionBandTests | 4 | 0 | 0.000 |
| ContactTests | 4 | 0 | 0.222 |
| ContextMenuTests | 20 | 0 | 0.144 |
| CoveredScreenTests | 9 | 0 | 854.840 |
| CustomGasTests | 11 | 0 | 0.263 |
| DisplayRebuildTests | 4 | 0 | 0.175 |
| DragBrakeOrientationTests | 2 | 0 | 0.105 |
| EDRHighlightTests | 3 | 0 | 17.194 |
| FrameDisplacementCapTests | 6 | 0 | 233.734 |
| FullscreenCornerAreaTests | 1 | 0 | 0.073 |
| FullscreenPauseEvaluatorTests | 10 | 0 | 0.001 |
| GasNetworkTests | 11 | 0 | 1.888 |
| GasRegistryTests | 9 | 0 | 0.751 |
| GrabAnchorTests | 3 | 0 | 45.655 |
| HitTestTests | 4 | 0 | 4.987 |
| HydrostaticsTests | 3 | 0 | 0.001 |
| ImplicitSolverTests | 3 | 0 | 128.489 |
| InputRouterTests | 13 | 0 | 0.002 |
| LatexPropertiesTests | 4 | 0 | 0.000 |
| LegacyPhysicsWorldTests | 5 | 0 | 0.001 |
| LightingTests | 7 | 0 | 0.004 |
| MaterialTests | 19 | 0 | 0.002 |
| MembraneDegradationTests | 1 | 0 | 107.928 |
| MeshKitTests | 6 | 0 | 6.048 |
| MultiDisplayTests | 14 | 0 | 168.562 |
| NeckRootStretchTests | 1 | 0 | 19.778 |
| OverlayEditorTests | 16 | 0 | 5.706 |
| OverlayPlacementTests | 10 | 0 | 0.360 |
| PatternImageTests | 12 | 0 | 0.010 |
| PatternUVStabilityTests | 2 | 0 | 23.086 |
| PersistenceAndIPCTests | 21 | 0 | 7.716 |
| PowerGovernorTests | 32 | 0 | 0.005 |
| PowerRuntimeControllerTests | 7 | 0 | 0.001 |
| QuietMotionDetectorTests | 10 | 0 | 0.001 |
| ReferenceExperimentTests | 7 | 0 | 7.224 |
| RenderMeshTests | 3 | 0 | 0.093 |
| RenderSurfaceTests | 5 | 0 | 0.006 |
| RetreatCoverageTests | 5 | 0 | 20.054 |
| RotationInvariantWidthReportTests | 3 | 0 | 0.750 |
| SameFrameSkipTests | 9 | 0 | 0.092 |
| ScaleChangeFollowersTests | 5 | 0 | 0.003 |
| SelectionOutlineTests | 5 | 0 | 0.001 |
| SettingsTests | 41 | 0 | 0.042 |
| ShapeBuilderTests | 2 | 0 | 0.000 |
| SpawnFitTests | 6 | 0 | 6.129 |
| SqueezeReleaseThresholdTests | 2 | 0 | 8.221 |
| StartupDisplayScaleTests | 5 | 0 | 4.866 |
| SubstepCapTests | 3 | 0 | 4.037 |
| SurfaceForceTests | 13 | 0 | 49.540 |
| ThermalPressureMonitorTests | 8 | 0 | 0.001 |
| WorldMeshTests | 2 | 0 | 2.456 |
| WorldTests | 13 | 0 | 20.083 |
| **合计（56 套件）** | **442** | **0** | 内部计时 1965.420 |

耗时最长的五个套件：`CoveredScreenTests`（854.840 s，窗口覆盖/退避场景）、`FrameDisplacementCapTests`（233.734 s）、`MultiDisplayTests`（168.562 s）、`AssetRuntimeTests`（147.882 s）、`ImplicitSolverTests`（128.489 s）——均属已知的长耗时物理/资产回归套件，与 `PROJECT_STATUS.md` 历次全量记录的量级一致。

## 判定依据

- 交接文档 `PROJECT_STATUS.md`「交接状态（2026-09-18 晨）」明确本轮（决策180到200）是把队列剩余项「全部做完或做到有数字的边界」，且 2026-09-17 夜间到 2026-09-18 各批次记录（决策188/189/190/191/192/193/194/195/196/197/198/199/200）均以「N 项 0 失败」「A 到 E 逐位不变」收尾，未留任何已知会导致全量失败的项。
- 全量交接段唯一提到的悬而未决的红灯是 `RenderMeshTests.testSmoothingReducesKinks`（`data/investigations/rendermesh-kinks-regression/README.md` 的调查对象），本次实测该套件全绿，与工作树里已经存在的测试文件改动（选择了调查报告给出的「排除气嘴点集」方案）吻合。
- 本次运行没有出现任何其他失败，因此没有需要判断「既有 vs 本轮引入」的其他条目。
