# B17选中态凹角辉光三角接缝

## 复现与判据

同一份A7平滑后的冻结快照在父版本`b6bcc1f`渲染（留档目录名`parent-7395107/`沿用先前比较批次）。treble的孔内凹角与气嘴两侧、notes的锐凹角、donut的气嘴两侧出现灰蓝三角。它们只在选中外层和辉光出现，未选中球皮没有对应三角，故问题是同一选中带的重复source-over，不是物理轮廓或材质。

对照图严格使用同一冻结快照、同一材质和900×900离屏入口。父版本图在`parent-7395107/`，本次最终图在`final/`。`RenderPreview.write`直接按Metal读回行序写PNG，因此PNG的(x,y)直接对应BGRA纹理行y，白底红通道按`rawR+255-rawA`计算。三个固定点的父版本到最终结果分别为treble(539,602)189到232、notes(804,422)189到197、donut(654,795)189到221。回归保留同一点和下限195、195、215，且同时要求该点原始alpha大于12，空白背景不能通过白底亮度断言。

## 最小修复

`selectionBand`恢复到`b6bcc1f`的完整轮廓带片生成：孔环保留外本色带和辉光，圆角扇形也保留。实际几何可以重叠，但不再直接按半透明颜色重复混合。

每只选中球先把辉光、本色带、白带写入一张RGBA8覆盖图的R、G、B通道。每个通道的Metal blend operation是max，故同球同层的重叠三角只保留一次覆盖。覆盖图按主目标的1x或4x路径光栅化，4x时写入memoryless多重采样附件并resolve到单采样覆盖图，随后nearest读取已解析的覆盖值一次合成，保持实际选择边缘的抗锯齿过渡。macOS11以上的memoryless附件在resolve后不保留4个样本，常驻显存只有RGBA8解析图即4×像素数个字节。

覆盖图按球清除和合成，所以不同选中球仍按输入顺序source-over。旧代码的「所有球辉光，再所有球本色，再所有球白带」全局层序不再逐位相同，新增异色重叠球回归确认两种颜色均留有可识别区域。无有效选中球时渲染器仍使用原先的单编码器路径。

## 验证与边界

父版本实际运行最终像素断言为1项3处红，原始输出`parent-7395107/frozen-seams-red.log`。改后同一断言及其余13项`OutlineCornerJoinTests`、5项`SelectionOutlineTests`已绿，日志在`final/`。`testFrozenSelectedContoursKeepGlowContinuous`和`testSelectionMaskPreserves4xCoverageTransition`是保留孔环与4x覆盖的新正向行为，旧版没有被伪称为红。

`final/`含同一冻结快照的七形状图，人工核对treble、notes、donut的原灰蓝三角已不再加深，孔环辉光与白带仍连续。Apple M5 MacBook Air、16GB、macOS26.5.1上，`swift test -c release`同一1800×1800离屏、12只冻结选中球、4xMSAA、6帧预热加30帧记录的GPU探针，父版本中位0.897ms、95分位4.845ms，最终中位4.401ms、95分位8.716ms，即中位增加3.504ms、95分位增加3.871ms。原始日志及量测结果分别在`parent-7395107/gpu-before.log`、`parent-7395107/gpu-before.md`和`final/gpu-release-final.log`、`final/gpu-release.md`。这是同场景量测到的代价，本轮未继续优化。

## 可重跑入口

父版本红测在隔离副本`/private/tmp/balloon-b17-parent-probe`运行，副本的`Tests/BalloonSpaceTests/OutlineCornerJoinTests.swift`复制自最终版，以便断言不变：`scripts/dev/test_fast.sh --filter OutlineCornerJoinTests/testFrozenSelectedContoursDoNotDarkenAtKnownSeams --scratch-path /private/tmp/balloon-b17-parent-probe-build`。最终版同一测试和其余直接回归：`scripts/dev/test_fast.sh --filter OutlineCornerJoinTests --scratch-path /private/tmp/balloon-b17`及`scripts/dev/test_fast.sh --filter SelectionOutlineTests --scratch-path /private/tmp/balloon-b17`。

父版本GPU探针：`BALLOON_B17_GPU_PROBE=1 BALLOON_B17_GPU_OUTPUT=~/Documents/Dev/BalloonSpace/data/investigations/selection-glow-seams/parent-7395107/gpu-before.md swift test -c release --scratch-path /private/tmp/balloon-b17-parent-probe-release --filter BalloonSpaceTests.OutlineCornerJoinTests/testSelectionMaskReleaseGPUProbe`。最终版GPU探针：`BALLOON_B17_GPU_PROBE=1 BALLOON_B17_GPU_OUTPUT=data/investigations/selection-glow-seams/final/gpu-release.md swift test -c release --filter BalloonSpaceTests.OutlineCornerJoinTests/testSelectionMaskReleaseGPUProbe`。七形状最终图：`BALLOON_A7_BASELINE=1 BALLOON_A7_OUTPUT=data/investigations/selection-glow-seams/final scripts/dev/test_fast.sh --filter DeflatedRenderSmoothingInvestigationTests/testFrozenSnapshotsAfterSmoothing --scratch-path /private/tmp/balloon-b17`。

未做真实桌面验收，未更新正式bundle。`__deprecated/`保留本轮早期、未使用memoryless最终路径的图，不作为验收对照。
