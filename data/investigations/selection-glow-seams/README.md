# B17选中态凹角辉光三角接缝

## 复现与判据

同一份A7平滑后的冻结快照在父版本`b6bcc1f`渲染（留档目录名`parent-7395107/`沿用先前比较批次）。treble的孔内凹角与气嘴两侧、notes的锐凹角、donut的气嘴两侧出现灰蓝三角。它们只在选中外层和辉光出现，未选中球皮没有对应三角，故问题是同一选中带的重复source-over，不是物理轮廓或材质。

对照图严格使用同一冻结快照、同一材质和900×900离屏入口。父版本图在`parent-7395107/`，本次最终图在`final/`。`RenderPreview.write`直接按Metal读回行序写PNG，因此PNG的(x,y)直接对应BGRA纹理行y，白底红通道按`rawR+255-rawA`计算。三个固定点的父版本到最终结果分别为treble(539,602)189到232、notes(804,422)189到197、donut(654,795)189到221。回归保留同一点和下限195、195、215，且同时要求该点原始alpha大于12，空白背景不能通过白底亮度断言。

## 最小修复

`selectionBand`恢复到`b6bcc1f`的完整轮廓带片生成：孔环保留外本色带和辉光，圆角扇形也保留。实际几何可以重叠，但不再直接按半透明颜色重复混合。

每只选中球先把辉光、本色带、白带写入一张RGBA8覆盖图的R、G、B通道。每个通道的Metal blend operation是max，故同球同层的重叠三角只保留一次覆盖。覆盖图按主目标的1x或4x路径光栅化，4x时写入memoryless多重采样附件并resolve到单采样覆盖图，随后nearest读取已解析的覆盖值一次合成，保持实际选择边缘的抗锯齿过渡。macOS11以上的memoryless附件在resolve后不保留4个样本。

性能收口把每球整张屏幕的解析图改为带片世界包围框投影得到的小mask，保留原1px余量。mask的局部世界投影与主目标像素网格对齐，合成着色器按该裁剪UV读取。所有选中球的小mask先完成，再在同一个主目标编码器中按原顺序合成，避免每球主MSAA目标store/load。按本帧轮廓序号复用小纹理槽位，没有新增缓存、atlas或开关；无有效选中球仍走原单pass。

覆盖图按球清除和合成，所以不同选中球仍按输入顺序source-over。旧代码的「所有球辉光，再所有球本色，再所有球白带」全局层序不再逐位相同，新增异色重叠球回归确认两种颜色均留有可识别区域。无有效选中球时渲染器仍使用原先的单编码器路径。

## 验证与边界

父版本实际运行最终像素断言为1项3处红，原始输出`parent-7395107/frozen-seams-red.log`。改后同一断言及其余13项`OutlineCornerJoinTests`、5项`SelectionOutlineTests`已绿，日志在`final/`。`testFrozenSelectedContoursKeepGlowContinuous`和`testSelectionMaskPreserves4xCoverageTransition`是保留孔环与4x覆盖的新正向行为，旧版没有被伪称为红。

`final/`含同一冻结快照的七形状图，人工核对treble、notes、donut的原灰蓝三角已不再加深，孔环辉光与白带仍连续。裁剪和单次合成后的`OutlineCornerJoinTests`14项、`SelectionOutlineTests`5项通过。Apple M5 MacBook Air、16GB、macOS26.5.1上，`swift test -c release`同一1800×1800离屏、12只冻结选中球、4xMSAA、6帧预热加30帧记录的唯一不重叠probe为中位4.382ms、95分位6.245ms，仍高于项目20只球GPU≤3ms预算。因此视觉修复已过，性能收口仍阻塞发布。父版本与第一版覆盖合成的历史结果仍分别是0.897ms/4.845ms和4.401ms/8.716ms。唯一有效新probe原始日志在`final/gpu-release-cropped-final.log`与`final/gpu-release-cropped-final.md`；曾同时写同一路径的两次probe移至`__deprecated/perf-probe-overlap/`，不用于结论。

## 可重跑入口

父版本红测在隔离副本`/private/tmp/balloon-b17-parent-probe`运行，副本的`Tests/BalloonSpaceTests/OutlineCornerJoinTests.swift`复制自最终版，以便断言不变：`scripts/dev/test_fast.sh --filter OutlineCornerJoinTests/testFrozenSelectedContoursDoNotDarkenAtKnownSeams --scratch-path /private/tmp/balloon-b17-parent-probe-build`。最终版同一测试和其余直接回归：`scripts/dev/test_fast.sh --filter OutlineCornerJoinTests --scratch-path /private/tmp/balloon-b17`及`scripts/dev/test_fast.sh --filter SelectionOutlineTests --scratch-path /private/tmp/balloon-b17`。

父版本GPU探针：`BALLOON_B17_GPU_PROBE=1 BALLOON_B17_GPU_OUTPUT=~/Documents/Dev/BalloonSpace/data/investigations/selection-glow-seams/parent-7395107/gpu-before.md swift test -c release --scratch-path /private/tmp/balloon-b17-parent-probe-release --filter BalloonSpaceTests.OutlineCornerJoinTests/testSelectionMaskReleaseGPUProbe`。裁剪版GPU探针：`BALLOON_B17_GPU_PROBE=1 BALLOON_B17_GPU_OUTPUT=data/investigations/selection-glow-seams/final/gpu-release-cropped-final.md swift test -c release --scratch-path /private/tmp/balloon-b17-release --filter BalloonSpaceTests.OutlineCornerJoinTests/testSelectionMaskReleaseGPUProbe`。七形状最终图：`BALLOON_A7_BASELINE=1 BALLOON_A7_OUTPUT=data/investigations/selection-glow-seams/final scripts/dev/test_fast.sh --filter DeflatedRenderSmoothingInvestigationTests/testFrozenSnapshotsAfterSmoothing --scratch-path /private/tmp/balloon-b17`。

未做真实桌面验收，未更新正式bundle。`__deprecated/`保留本轮早期、未使用memoryless最终路径的图，不作为验收对照。
