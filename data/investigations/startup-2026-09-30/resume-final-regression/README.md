# 2026-09-30恢复后Release回归

本目录保存当前Frozen source的Release验证命令、原始日志和状态。所有测试均使用已完成的Release test build，命令参数为`-c release --skip-build --disable-sandbox`，环境变量为`BALLOON_SLOW_TESTS=1 VECLIB_MAXIMUM_THREADS=1`。没有在测试间重建Debug或其他configuration。

## Dock AX展开边界

原始只读数据由主执行者采集并存于`data/investigations/startup-2026-09-30/resume-runtime/ax-dock-expanded.json`与`cg-dock-expanded.json`：AXList候选从屏幕边缘外延，Dock的CG窗口ID18则为当前onScreen整屏容器。生产接线只把AX候选经过既有`DockGeometry.backgroundRect`屏幕裁剪后的可见矩形反变换到CG坐标，再用于唯一容器归属，不在生产路径中使用本机坐标或尺寸。合成用例覆盖1000×800、1512×982、1710×1112三种显示尺寸的底/左/右边外延，以及负X起点上方屏幕，并覆盖可见区域不能被唯一完整包含时的拒绝。1710×1112属于本次本机回归输入之一，生产实现没有写入该具体值。

`DockGeometry.swift`中的32、260、12、80和1.7是本项目已有的保守识别阈值，本次没有改动；它们不是系统规格，也没有保证识别所有极端Dock比例。过于薄、短、厚或远离边缘的极端矩形仍可能被拒绝。通过纯函数测试只能确认这些合成几何的映射，不代表BalloonSpace原生App的权限、AX采样和点击/物理验收通过。

## 定向Release门

命令：`BALLOON_SLOW_TESTS=1 VECLIB_MAXIMUM_THREADS=1 swift test -c release --skip-build --disable-sandbox --parallel --num-workers 9 --filter 'FixedSceneFrameTests|World2BackendCandidateTests|InputRouterTests|DockGeometryTests|ClickThroughLayerTests|SqueezeReleaseThresholdTests'`。原始输出保留在`resume-recovery-targeted-tests.log`，结果时间在`targeted-result.txt`。

SwiftPM压缩进度到125/125；这只记录runner进度，不推导XCTest跳过数或「125项全通过」。唯一报告失败的测试方法为新增的`DockGeometryTests.testNativeAXListBindsClippedVisibleBackgroundAcrossSizesAndEdges`，包含8条断言错误。原因是测试用例在同一screen的多个edge间递增期望CG ID，却重复使用该screen初始CG ID；另有AppKit/CG浮点坐标往返产生约1e-13差异，矩形精确相等过严。未发现`squeeze`两条测试报告失败；尤其`SqueezeReleaseThresholdTests.testRetreatedBalloonReturnsOnlyAfterTheWindowStopsPressingIt`位于125/125压缩进度内且无失败报告。由于Dock测试方法失败，本轮没有运行全量slow门。

仅修正`DockGeometryTests.swift`新增fixture：每个edge使用对应descriptor ID，并把矩形的四个分量改为1e-9 accuracy比较。该修正尚未编译或运行验证。当前待主agent安排一次增量Release测试构建，之后重跑定向门；只有定向门通过才启动`run-release-regression.sh`的全量9路并行和6套件串行流程。测试未全部通过前不宣称全量成功。

## 全量Release命令

`run-release-regression.sh`先9路并行并排除`DisplayRebuildTests`、`ClickFlickerTests`、`SameFrameSkipTests`、`VerticalDualDisplayTests`、`RenderSurfaceTests`和`FrameLoopProbeTests`，再将这6个共享真实屏幕/GPU资源的套件一次用OR过滤表达式串行运行。执行前记录HEAD、工作树状态和tracked diff；执行后记录两层日志及UTC边界。

## 启动恢复定向门结果

2026-09-30T11:48:37Z以Release现有build运行9路定向过滤：`FixedSceneFrameTests|World2BackendCandidateTests|InputRouterTests|DockGeometryTests|ClickThroughLayerTests|SqueezeReleaseThresholdTests|PerformanceMonitorTests|BirthWorkStateTests|PendingBirthTests`，环境为`BALLOON_SLOW_TESTS=1 VECLIB_MAXIMUM_THREADS=1`，参数`--skip-build --disable-sandbox`。进度到135/135，进程exit0；日志`resume-startup-targeted-tests.log`、时间及exit记录在`targeted-run-metadata.txt`。这里只记录SwiftPM压缩进度和进程状态，不从进度推算实际skip数或方法通过数。该轮包括修复后的Dock用例、legacy squeeze门、启动调度、birth work state及pending birth targeted coverage。本轮通过后仍需遵从主agent指示，先完成因子与时间上限边界审阅，暂不启动全量slow回归。

## Release包脚本静态审阅

只读审阅`../..`下的`scripts/build_app.sh`和`scripts/dev/verify_release_app.py`。验证脚本共有16项：app目录1项、Info.plist版本与build各1项、BuildInfo revision与configuration各1项、主App与balloonctl可执行文件各1项、7个mesh与源文件SHA256匹配各1项、codesign verify及codesign display各1项。版本、build和revision都是显式必填参数；因此同一检查逻辑可用于2.0.0 build3以及后续2.1.0 build1，只要传入对应版本、build、该包记录的短revision和versioned `.app`路径。当前`packaging/Info.plist`为2.0.0 build3；这只决定下一次`build_app.sh release`的命名与Info.plist，不证明现有build目录中的包已重打成build3。

`build_app.sh`对正式包从`packaging/Info.plist`读取short version，拷贝release的BalloonSpace及balloonctl，写入short HEAD revision，并以固定`dev.kion.balloonspace` identifier和`designated => identifier "dev.kion.balloonspace"`表达式进行ad hoc签名。该命令不依赖2.0或2.1版本值，因此未来build3与2.1.0 build1都走同一稳定签名身份。

检查边界：验证脚本虽然保存`codesign -dv --verbose=4`输出，但`codesign_display`只判断命令可用且exit0，没有把预期identifier或designated requirement作为pass条件，也没有调用`codesign -dr -`读取并比较DR正文。`codesign --verify --deep --strict`通过只能证明包签名结构通过该命令，不能单独证明重签后DR保持稳定。此为现有脚本的静态覆盖缺口，本次按要求没有修改脚本。当前也未对2.0.0 build3或2.1.0 build1新包运行16项验证或启动App，不能标记二者包验收已通过。

## 最终Release回归结果

2026-09-30T11:54:39Z至11:55:40Z运行脚本，HEAD为`e23b6e9e192cff345c75095b85f8264e9b0ba6c7`。启动前tracked diff快照SHA256为`fa25bcd7c8792713ba0f54785def4886f42132d274d2531f1e3e4c8d46545ebb`。参数与环境为Release、`--skip-build --disable-sandbox`、9路并行，`BALLOON_SLOW_TESTS=1 VECLIB_MAXIMUM_THREADS=1`；未在本流程重建。并行层exit0，SwiftPM进度到1058/1058；这只是runner进度，不等同于XCTest实际执行数，也不据此推算skip数。串行层exit0，XCTest合计执行37项，1项跳过、0失败；跳过原因是`VerticalDualDisplayTests.testWindowInitInterpretsContentRectInScreenSpace`需要原点非(0,0)的屏幕，单屏设备上两种坐标解释重合。整体exit0。完整脚本为`run-release-regression.sh`，原始输出分别保留在`parallel.log`和`gui-serial.log`，准确执行边界及命令参数见`run-metadata.txt`。本轮测试结果不代表App打包、启动或原生AX权限验收。
