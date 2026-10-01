# 七形状冻结放气快照输入审查

日期：2026-10-01

## 数据范围

逐份读取`data/investigations/deflated-render-smoothing/baseline/*-runtime-snapshot.json`中的`lambdaPerVertex`、`fillRatio`和`regionShape`。统计表、逐形状原始值范围及方法记录见同目录`frozen-input-review.json`。

七种形状的lambda均值约为0.998至2.946。除treble外，其余六形状所有顶点lambda都低于1.35；treble的144个顶点也都低于3.0，范围约1.658至2.974。七份快照fillRatio都接近0，范围约1.1e-17至2.46e-12。regionShape样本长度为2至7，所有值都约为-1，donut最宽到约-0.999967。这里按JSON原值汇报，不把regionShape额外解释成物理量或将其改写为别的单位。

这组输入能覆盖新`stretch`曲线的低端和接近高端区域：六形状检查低lambda中心行为，treble显示高lambda端逐渐接近原alpha的行为。因规则是逐顶点lambda函数，建议目视检查也加入一个normal/交互快照中的低lambda局部，不能假定变化只发生在`fillRatio`接近0的整球放气态。

## 既有读快照出图方法

`Tests/BalloonSpaceTests/DeflatedRenderSmoothingInvestigationTests.swift`的`frozenSnapshot(_:)`直接解码上述保存JSON并构建`BalloonSnapshot`（第35至58行）。`testFrozenSnapshotsAfterSmoothing`从七份JSON读入快照，注册现有mesh asset后直接调用生产`BalloonRenderer.render`（第262至330行），该测试方法本身不建立或推进`PhysicsWorld`。因此适合沿用它的快照加载和渲染流程检查真实放气几何。

该测试类`setUpWithError`要求环境变量`BALLOON_A7_BASELINE=1`（第67至70行），输出目录由`BALLOON_A7_OUTPUT`指定（第32至39行）。在旧版源码和新版源码下分别用相同测试、资产和冻结快照执行，分别设置不同输出目录，例如：

```sh
BALLOON_A7_BASELINE=1 BALLOON_A7_OUTPUT=/private/tmp/deflated-opacity-old swift test --filter 'BalloonSpaceTests.DeflatedRenderSmoothingInvestigationTests/testFrozenSnapshotsAfterSmoothing'
BALLOON_A7_BASELINE=1 BALLOON_A7_OUTPUT=/private/tmp/deflated-opacity-new swift test --filter 'BalloonSpaceTests.DeflatedRenderSmoothingInvestigationTests/testFrozenSnapshotsAfterSmoothing'
```

该测试输出每种形状的`before.png`与`after.png`，分别表示平滑附加迭代为0和6。old/new严格比较时须在各自版本中比较同一侧文件，例如old `round-after.png`与new `round-after.png`；不能将输出中before当旧版、after当新版，因为它们是同一源码版本的两个几何设置。可用相同视窗、颜色和背景并排人工核对中心alpha视觉变化。当前测试固定`.ice`颜色、4×MSAA并输出透明背景PNG；若验收要求特定实机背景，应另加固定背景的离屏合成场景。

已有`OutlineAndSilhouetteAliasingInvestigationTests.testAntialiasingBeforeAfterOnDeflatedShapes`也会逐个形状调用`RenderPreview.settle(...mode: .toEmpty...)`并即时推进求解器，因此不是仅读冻结快照的方法，不应用来隔离本次渲染代码变化。既有`*-runtime-deflated.png`是历史产物，也不是当前shader旧/新严格对照；old/new图像应在相同冻结输入和测试流程下分别重新渲染。

上面命令仅是后续可复现方法，本次未执行。正在进行的统一构建结束且Root确认源码版本准备好后，再按其编排执行；该Metal测试创建900×900纹理并修改共享`DeflatedRenderSmoothing.additionalIterations`，须独立串行运行，避免与写共享渲染参数的Metal套件并发。
