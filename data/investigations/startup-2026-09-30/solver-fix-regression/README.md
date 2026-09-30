# Release回归准备

本目录为本轮物理求解修复准备可重放的Release回归入口。当前仅完成脚本核对与准备，尚未运行构建或测试。执行前应由主执行者确认源码已冻结；脚本开始时会记录HEAD、工作树状态、tracked diff和UTC时间。

执行入口为`bash data/investigations/startup-2026-09-30/solver-fix-regression/run-release-regression.sh`。它只构建一次：`swift build -c release --build-tests --jobs 4 -Xswiftc -enable-testing`。构建成功后全部测试步骤使用`--skip-build`，不会在测试阶段触发隐式构建。第一道定向门以9 workers运行`WorldContactRowReadbackTests`、`StaticBoundaryBoundsTests`、`TrialEnergyOnlyTests`、`WindowTrackerSessionTests`、`WindowTrackerLayoutTests`、`DockGeometryTests`、`ClickThroughLayerTests`和`InputRouterTests`。覆盖World跨接触行语义、物理边界/能量与窗口追踪、Dock及相关输入路径。定向门失败时脚本停止，不启动全量回归。

定向门通过后，环境设置为`BALLOON_SLOW_TESTS=1 VECLIB_MAXIMUM_THREADS=1`，完整Package回归以9 workers运行，并排除六个共享真实屏幕/渲染资源的套件：`DisplayRebuildTests`、`ClickFlickerTests`、`SameFrameSkipTests`、`VerticalDualDisplayTests`、`RenderSurfaceTests`和`FrameLoopProbeTests`。随后用单个OR过滤表达式串行运行这六套件。

构建、定向、并行和串行各自的原始输出将分别写入`release-build.log`、`targeted.log`、`parallel.log`和`gui-serial.log`；`run-metadata.txt`记录每阶段UTC起止和进程exit，另有开始与结束工作树快照。SwiftPM并行压缩进度不是XCTest实际执行数；结果整理时须以原始XCTest摘要和明确的skip原因为准，不从进度数推算通过或跳过数量。脚本不自动改写项目状态文档。

套件名已与当前源文件核对：新增的`WorldContactRowReadbackTests`、`WindowTrackerSessionTests`，以及已有`StaticBoundaryBoundsTests`、`TrialEnergyOnlyTests`、`WindowTrackerLayoutTests`、`DockGeometryTests`、`ClickThroughLayerTests`、`InputRouterTests`均存在。GUI六套件与上一轮已完成的Release全量脚本保持一致。

## 2026-09-30执行结果

统一执行窗口为UTC13:09:38至13:12:36，HEAD为`955608d6356656a406f73a9c2e8a39c7d924ce54`，tracked diff SHA256为`53690f66ee0ab1ad139ed893c81ebf15abe9c9fffaf5e3db13f5f573b20d4a99`。Release测试构建4路、`-Xswiftc -enable-testing`，13:09:39至13:11:27、exit0；定向门9 workers于13:11:27至13:11:38、exit0，输出包含`AcceleratedSchurSolveTests`全部7个方法及World contact row、energy、boundary、tracker、Dock和输入套件。慢门为`BALLOON_SLOW_TESTS=1 VECLIB_MAXIMUM_THREADS=1`；完整Package的9 workers并行层13:11:38至13:12:29、exit0，SwiftPM进度终点1078/1078；这只是runner进度，日志没有可据以声称1078项XCTest实际执行或统计跳过数的最终摘要。六个共享真实屏幕/渲染资源套件串行层13:12:29至13:12:36、exit0；XCTest明确执行37项、1项跳过、0失败。唯一跳过是`VerticalDualDisplayTests.testWindowInitInterpretsContentRectInScreenSpace`，当前单屏机器需要非(0,0)原点屏幕才可区分两种坐标解释。各阶段真实进程exit及UTC边界以`run-metadata.txt`为准，原始日志为`release-build.log`、`targeted.log`、`parallel.log`、`gui-serial.log`。

执行开始记录的HEAD、tracked diff快照、状态及新增Swift源清单位于本目录。初版脚本的Swift扩展名筛选写错，导致当时`source-at-start-files.txt`为空；检查文件时间后确认3个untracked测试源均早于构建开始。测试完成后立即从冻结的同一工作树补存其原相对路径副本与SHA256到`source-at-start/`、`source-at-start-sha256.txt`，并修正脚本筛选为`\.swift$`。该复制是运行后补档，清单和哈希可审阅；实际构建开始时由SwiftPM使用的源码未单独快照，因此不把事后副本描述为构建瞬间取样。

此回归覆盖新增物理求解器数值门及World接触行只读语义门，结果支持这些自动化门在本轮构建通过。它不证明build3的原生`outerBudgetExhausted`已消失，也未解决用户报告的运动性能或窗口挤压接触差异；当前没有性能、接触卡点已修复的结论。
