# C4窗口光照连续换边与遮挡

## 真因与修复

`WindowEdgeLighting.glows`原先对每个窗口只取`dx >= dy`的一条最近边。气球穿过角的等距线时，这个二选一结果会在相邻帧整条换边。窗口列表又直接逐个出光，没有扣除前方窗口覆盖的后窗边段，重叠区会看到背景窗口的边光。

现改为保留`CGWindowListCopyWindowInfo`的前到后顺序：先从后窗各边剪掉前窗覆盖区，再计算所有剩余可见边到气球的距离。每条边按`(1-d/reach)^2`归一化分配光强，所有边合计仍使用原最近边的`0.35×(1-d/reach)^2`峰值。因此单一最近边保持原亮度，角落不突变也不增亮。

另有一个可达的遮挡场景：前窗完全包含在后窗内时，后窗源边仍可见，但光斑的朝内矩形可能跨进前窗。红测复现后窗左边光斑深度为0.1100m，超过前窗入口0.0700m。现按前窗在该边上的切向投影分段，并只将对应段进深截到入口距离；`testGlowCapsDepthBeforeContainedFrontWindow`改后通过。该处理只改变有前窗的分段，单窗亮度与几何不变。

跨窗口亮度也保持旧口径：每扇窗口的可见边单独归一化，不能把两扇不重叠窗口的光强合并后各减半。红测`testGlowKeepsPerWindowBrightnessForEquidistantWindows`记录为每窗0.0777778，预期原独立亮度0.1555556；修复后两窗均为0.1555556。原始红绿输出见`per-window-brightness-red.log`与`per-window-brightness-green.log`。

## 红绿回归

2026-09-19定向红测：`LightingTests.testGlowSplitsContinuouslyAcrossEquidistantVisibleEdges`预期2条边，改前只有1条；`testGlowOmitsBackWindowEdgeCoveredByFrontWindow`预期无后窗右边，改前仍有x=2边段。改后两条均通过。

离屏`testWindowLightingContinuityAndOverlapOffscreen`最终版本结果：被前窗覆盖的后窗右边中心alpha为0.0118，未裁剪对照为0.2471，下降95.2%；角平分线两侧总alpha为51.0和51.1，差0.2%。0.0118是前窗外铺光斑的MSAA尾缘，不是后窗边段，几何回归另外断言后窗x=2边不再生成。

`LightingTests`共20条通过。`test_fast.sh`按`LightingTests|RenderSurfaceTests|RenderMeshTests|OutlineCornerJoinTests`跑第一层33项、第二层5项，均无失败，日志见本目录`test-fast-2026-09-19.log`。原有可见性探针仍为：边线峰值0.3500，边线两侧10mm均为0.0875，逐毫米最大变化0.0341，改前同轨迹为0.3159。

## 离屏图

`final/`由每窗独立亮度修复后重录，是本次结论的唯一图像依据。目录根部的同名PNG为该修复前留档，保留供回溯，不用于最终判定。

- [两窗重叠，后窗被遮挡边](~/Documents/Dev/BalloonSpace/data/investigations/window-lighting-continuity/final/c4-overlap-hidden-back-edge.png)
- [角平分线附近的双边连续光](~/Documents/Dev/BalloonSpace/data/investigations/window-lighting-continuity/final/c4-corner-boundary.png)

## B8外铺比例候选

默认仍为`spotOutwardFraction = 0.5`。以下三张通过同一实际离屏渲染入口生成，场景均为两窗重叠且气球贴在前窗右边：

- [0.25](~/Documents/Dev/BalloonSpace/data/investigations/window-lighting-continuity/final/b8-outward-0.25.png)
- [0.5默认](~/Documents/Dev/BalloonSpace/data/investigations/window-lighting-continuity/final/b8-outward-0.5.png)
- [1.0](~/Documents/Dev/BalloonSpace/data/investigations/window-lighting-continuity/final/b8-outward-1.0.png)

出图测试默认写入临时目录，只有明确设置`BALLOON_WINDOW_LIGHTING_OUTPUT_DIR`才会写持久PNG，避免普通测试覆盖本调查。本次未变更默认比例，也未做实机窗口层级采样或其他主题的渲染修改。

## 七形状渲染入口

复用已保存的七形状运行时快照执行`DeflatedRenderSmoothingInvestigationTests.testFrozenSnapshotsAfterSmoothing`，未重跑物理。七个形状均通过生产`BalloonRenderer.render`出图，结果位于`seven-shape-render/`。该套件通过1条测试，七形状面积误差均不超过0.005，运行时翻转三角未增加。

最初3条C4红测的终端输出没有写入文件，只保留了当时观察到的失败结果：角落为1条而非2条、被前窗覆盖的后窗x=2仍出光、包含式前窗前的进深0.1100m超过0.0700m。本文不将这些结果伪称为原始日志；新增的跨窗口红绿已留原始输出。
