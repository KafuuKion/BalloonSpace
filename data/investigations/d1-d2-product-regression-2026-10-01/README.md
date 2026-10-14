# D1与D2功能回归计划

最新状态：Root已完成独占4路Release编译与9路功能回归，315通过、1单屏跳过、0失败，123个必须覆盖的方法全部通过。见`runs/initial/final-verification.json`及原始日志。初始执行器在测试成功结束后因缺少串行XML报错，另发现多类文件的方法归属错误；记录已复核修正，保留原始失败证据，没有重跑测试。以下保留最初执行前计划，不代表当前仍在准备。

最初状态：执行前计划。当前菜单/手势/设置/Governor等源码正在并行修改；必须等所有相关Source和Test冻结、文件名核准后再构建运行。本记录没有启动SwiftPM、App或测试，也没有改脚本或生产代码。

## 构建和分层

建议先独占4路Release测试构建：`swift build -c release --build-tests --jobs 4 -Xswiftc -enable-testing`。构建必须先结束且exit 0，再启动功能测试；期间不与其他构建或性能任务共用`.build`。之后每个测试调用都传`--skip-build`，避免测试层隐式重编。功能用例没有屏幕共享、Metal绘制或长时性能要求的部分用9 workers并行；右键菜单/AppKit菜单和既有共享屏幕/Metal套件串行。

`scripts/dev/test_fast.sh`是正确的快速测试入口。它会先做构建，当前默认构建2 workers，然后把6个真实窗口/Metal/屏幕套件串行。其余D1/D2测试在常规并行池中，不足以满足本轮将ContextMenu/AppKit单独串行的要求；整脚本还会运行更大范围测试，因此本轮应使用一次4路Release build，加针对性`swift test -c release --skip-build`阶段，而不是整包`test_fast.sh --slow`。本轮只核功能关联，不重跑旧的完整数学红或全量回归。

## 首轮候选筛选

并行功能门当前已存在套件：`InputRouterTests|ConnectionRestorationTests|PersistenceAndIPCTests|PowerGovernorTests|PowerRuntimeControllerTests|SettingsTests|WindowLifecycleEventTests|WindowLifecycleSceneTests|World2SnapshotReadbackTests`。这些覆盖手势选择意图、现有连接/存档恢复、节能原因合并、Governor与运行时策略、设置兼容、窗口生命周期和World2快照。待Source/Test冻结后，把新增edge anchor几何/World2集成测试、应用运行监视器状态机与设置持久化测试的真实`XCTestCase`类名追加到同一过滤器。不要在新类名尚未落盘前猜名字，也不要只测纯几何helper而漏掉World2命令/快照/保存恢复链。

串行功能/资源门候选筛选：`ContextMenuTests|MenuStructureTests|DisplayRebuildTests|ClickFlickerTests|SameFrameSkipTests|VerticalDualDisplayTests|RenderSurfaceTests|FrameLoopProbeTests|WindowContactRendererGeometryTests`。`ContextMenuTests`和同文件的`MenuStructureTests`使用AppKit菜单对象，本轮明确放入串行阶段；后七项来自既有Release runner的GUI/Metal/共享屏幕串行约定。World2中的纯合成几何类`WindowContactRenderGeometryTests`与BalloonSpace真实渲染类名称不同；若本轮新增suite使用Metal或真实屏幕，也应加入串行过滤器并从并行阶段排除。

执行时对并行过滤器、串行过滤器分别生成唯一`--xunit-output`文件。已经存在的有效SwiftPM XCTest XML样例为`data/investigations/sparse-refactor-research-2026-10-01/candidate-input-signature-v2/short-gates/short-gates.xml`，实际含`<testsuite tests="21" failures="0">`及逐项`<testcase classname="…" name="…">`。本轮应以XML testcases的真实类名/方法、failure/error/skipped字段核执行数；终端并行的`[n/N] Testing`是调度进度，不能当成实际通过总数。串行层另核最终`Executed … tests, with … skipped`和XML。每层留原始日志、XML、命令、环境关键值、UTC起止与真实进程exit。

本轮筛选明确不包含`IslandParallelReleaseBenchmarkTests`、`CohortNilObserverBenchmarkTests`、`SparseBufferNilObserverBenchmarkTests`等计时/benchmark suite，不设置`BALLOON_*_BENCH=1`，不包含既有全量数学或长时性能门。除非新D1/D2行为测试本身另有显式计时属性，否则不设置`BALLOON_SLOW_TESTS=1`；`VECLIB_MAXIMUM_THREADS=1`固定以免并行测试内再启BLAS线程。通过本轮只说明功能回归覆盖，不代表App实机验收。

## 源码与测试落点

- D1菜单与输入：`ContextMenuControllerTests`所在现有`Tests/BalloonSpaceTests/ContextMenuTests.swift`、`Tests/BalloonSpaceTests/InputRouterTests.swift`。
- D1端点和恢复：`Tests/BalloonWorld2Tests/WindowLifecycleSceneTests.swift`、`Tests/BalloonWorld2Tests/World2SnapshotReadbackTests.swift`、`Tests/BalloonSpaceTests/ConnectionRestorationTests.swift`、`Tests/BalloonSpaceTests/PersistenceAndIPCTests.swift`，以及新增anchor/World2 connection tests（冻结后填入准确名称）。
- D2设置和独立节能原因：`Tests/BalloonSpaceTests/SettingsTests.swift`、`PowerGovernorTests.swift`、`PowerRuntimeControllerTests.swift`，以及新增app-monitor lifecycle/state tests（冻结后填入准确名称）。
- 窗口生命周期事件：`Tests/BalloonCoreTests/WindowLifecycleEventTests.swift`和`Tests/BalloonWorld2Tests/WindowLifecycleSceneTests.swift`现有。

## 启动前确认

1. Source/Test冻结，按冻结后的`rg --files Tests`列出新测试类，并检查每个测试类真实测试方法和是否建NSWindow/Metal/NSScreen。
2. 针对性过滤器与串行过滤器无重复测试，所有选定suite均有实际匹配；计时/benchmark/environment-gated测试不在范围内。
3. 4路Release测试构建exit 0。并行和串行阶段仅`--skip-build`复用同一构建产物，`VECLIB_MAXIMUM_THREADS=1`。
4. 每层XML中expected testcase没有missing/duplicate/unexpected，实际失败、错误和skip逐项记录；不得把SwiftPM并行进度行当作测试通过数。
5. 任一构建或功能层失败即停止下一阶段并保存失败证据；不修改实现迎合旧行为。
