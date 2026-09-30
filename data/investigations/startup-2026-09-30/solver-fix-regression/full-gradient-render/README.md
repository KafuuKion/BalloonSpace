# Full-gradient與窗口接觸渲染回歸準備

本目录保存第二轮Release回归的独立入口和完整证据，不覆盖`solver-fix-regression/`上一轮脚本或证据。执行顺序、原始日志和最终结果见下文。

开始执行前会记录HEAD、完整tracked diff和工作树状态，复制所有untracked `Sources/`、`Tests/`下的Swift源码并记录SHA256。固定顺序为4路Release enable-testing构建；9路定向门；设置`BALLOON_SLOW_TESTS=1 VECLIB_MAXIMUM_THREADS=1`后9路完整Package并行门；最后串行共享屏幕/渲染门。每步记录UTC开始结束、真实进程exit与原始输出；构建、定向或并行层失败时停止后续层。所有test调用使用`--skip-build`，不在测试层嵌套触发构建。

定向门包括`SchurForceBalanceTests`、`WindowContactRenderGeometryTests`，以及上一轮通过的`WorldContactRowReadbackTests`、`AcceleratedSchurSolveTests`、`StaticBoundaryBoundsTests`、`TrialEnergyOnlyTests`、`WindowTrackerSessionTests`、`WindowTrackerLayoutTests`、`DockGeometryTests`、`ClickThroughLayerTests`和`InputRouterTests`。这对应本轮full-gradient Schur数学等价变换、`World.frictionDirection`与`model.gradient`同步、World contact-row读取及tracker/Dock回归。

串行门保留原六个共享屏幕/渲染套件，并增加`WindowContactRendererGeometryTests`。该套件会初始化Metal device，因此既从9路并行层排除，也在串行层用OR过滤加入。World2纯几何套件`WindowContactRenderGeometryTests`留在定向门，不与Metal初始化套件混淆。

本轮代码范围的接手说明：Core已解几何布尔、World2墙体标记、MeshBuffers避免二次单点投影，以及Kernel full-gradient Schur变换和`World.frictionDirection`同步，具体修改以执行开始时保存的tracked diff为准。并行SwiftPM压缩进度只记runner进度，不转写为XCTest实际执行或skip总数；串行层若有跳过，按XCTest给出的测试名与原因记录。结果通过自动化门不能代替App启动、性能或接触手感验收。

## 2026-09-30执行结果

统一回归从UTC13:39:42到13:42:41，HEAD为`955608d6356656a406f73a9c2e8a39c7d924ce54`，起点tracked diff SHA256为`64d78ebef827639e16c480506a1749417ea9e900688247993d763b6e3c965451`。4路Release enable-testing构建13:39:42至13:41:34、exit0；9路定向门13:41:34至13:41:44、exit0，SwiftPM进度96/96；slow9路完整Package并行层13:41:44至13:42:35、exit0，SwiftPM进度1084/1084。这两个进度数仅为SwiftPM runner进度，不代表XCTest实际执行或skip总数。七个共享屏幕/渲染套件串行层13:42:35至13:42:41、exit0；XCTest报告38项、1项跳过、0失败。唯一跳过是`VerticalDualDisplayTests.testWindowInitInterpretsContentRectInScreenSpace`，因为单屏设备没有非(0,0)原点的第二块屏幕。完整UTC、进程exit和分阶段日志见`run-metadata.txt`、`release-build.log`、`targeted.log`、`parallel.log`及`gui-serial.log`；机器可读汇总为`results-summary.json`。

`SchurForceBalanceTests`的3个力平衡/高曲率/KKT方法出现在定向及全量并行输出，定向和完整回归进程exit0。`WindowContactRenderGeometryTests`的3个World2路径方法包括已解场景、本身保留的legacy默认单点投影，以及bunny/heart新场景对新窗口单点投影不变的对照；legacy红控明确证明旧路径会移动接触顶点，新路径保留已解顶点。新增`windowGeometrySolved`从`World2FixedScene`发布快照，并被MeshBuffers和Renderer几何测试消费；另一个带Metal设备初始化的`WindowContactRendererGeometryTests`已移入串行层，实际执行1项并通过。这里验证的是场景数据到CPU几何准备的接口合同，既不是系统窗口上的原生压力测试，也不是交互卡顿验收。

本轮自动化回归通过支持full-gradient Schur数学、friction方向梯度同步和场景到渲染几何标记的集成检查。它没有证明build3观测到的`outerBudgetExhausted`、运动低帧率、多球停顿或用户报告的窗口接触手感已修复，也不构成2.0正式发布验收；后续独占pressure/cost实测由主执行者安排。
