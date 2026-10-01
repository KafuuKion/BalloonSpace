# 放气态透明度改动的测试范围审查

日期：2026-10-01

## 审查对象与结论

审查Root拟定的shader改动：复用`stretch = smoothstep(1.35, 3.0, max(v.lambda, 1.0))`，令中心材质倍率为`material.z + max(material.y - material.z, 0) * (1 - stretch)`；高光继续乘同一个`stretch`。本轮只读，没有运行测试或编译。

当前Tests中未发现直接断言放气态中心alpha必须等于旧值的回归门。用户本次提出的放气态中心更不透明是新的正向需求，取代任何将旧放气态alpha视觉结果视为必须逐像素不变的解释；这不等于取消旧测试的其他判据，也不授权重写旧测试合同。`MaterialTests.testCrystalIsUnchanged`只断言`materialSurface`返回的材质参数逐位不变，其代码断言仍有效；测试注释中「观感一个像素都不该变」若被理解为所有lambda状态的最终像素，则不再适用于放气态中心。

## 最小有意义的测试方法

1. 新增一个聚焦的Metal shader像素alpha回归：固定几何、`boundaryDistance`、颜色和材质，只改变各顶点lambda或以固定lambda重渲染。至少覆盖低拉伸、过渡区、`lambda >= 3.0`三个状态。在中心采样验证低拉伸时中心倍率向边缘倍率靠拢、过渡连续、`lambda >= 3.0`还原旧中心倍率；在轮廓采样验证边缘不变。用非1用户alpha覆盖乘法仍生效，并针对水晶及一个中心倍率已接近边缘的材质验证适用面。图案状态应至少带一个pattern，因为组装逻辑会将`material.z`改为`min(z * 1.25, y)`。
2. 同一测试可验证共用shader的中性uniform路径仍不变：`(1,1,1,1)`在alpha项恒等；`(1,0,1,1)`窗口辉光的中心与边缘淡出仍由原来的`centerness`决定。若测试夹具无法在同一GPU测试里安全覆盖这些uniform路径，则继续用现有专门的轮廓/辉光GPU回归门验证，不必额外造通用shader测试框架。
3. 保留至少一项现有高光离屏验证，确认normal及EDR超白高光机制未回归。`EDRHighlightTests.testEDRTargetActuallyExceedsOneWhileSDRClamps`是相关机制门；若现有默认高光比较含normal状态，也可一并保留。
4. 复用现有各形状放气态离屏出图人工检查来确认非圆形、孔、凹部和附属部位的观感，不应把现有抗锯齿数值门改成透明度门。另以液面渲染的一个代表性场景核对新alpha与沉水着色合成，确认液面边界和颜色判据仍表达当前产品合同。

## 现有套件的适用性

| 套件 | 与此次改动的关系 | 建议 |
|---|---|---|
| `MaterialTests` | `testCrystalIsUnchanged`锁的是纯材质uniform数值，不是渲染器输出alpha；`testUserAlphaPassesThroughUntouched`锁`opacity.w`透传；材质表面高光/粗糙度、花纹种类和种子也是各自独立合同。此次不改材质工厂，因此这些断言保留。`testCrystalIsUnchanged`的「观感一个像素都不该变」不能再覆盖deflated中心最终画面。 | 保留。新增shader alpha像素门，不把材质输入元组改成新值。 |
| `DeflatedRenderSmoothingTests`、`DeflatedRenderSmoothingInvestigationTests` | 前者测放气网格预平滑、面积、接触点和法线；后者通过七形状离屏读alpha量轮廓抗锯齿。均未把中心alpha定为旧合同。Investigations中的alpha过渡宽度报告会因新中心alpha梯度改变读数，但该记录用于对比MSAA轮廓均匀度，不应被解释成alpha需保持旧值。 | 几何门原样保留。运行alpha边缘测量时分清中心着色梯度与MSAA覆盖；关注CV/覆盖解释，不要求像素输出旧值。 |
| `OutlineAndSilhouetteAliasingInvestigationTests` | `testAntialiasingBeforeAfterOnDeflatedShapes`和`testAntialiasingUnderEDRPixelFormat`对放气画面逐像素取alpha，输出过渡宽度报告，无固定alpha快照断言；中心alpha剖面变化会改变其量测。 | 可作旁证，不能单独验收中心透明度；看报告时标注新着色alpha会影响扫描曲线。无需因数值变化调整MSAA合同。 |
| `SelectionOutlineTests`、`OutlineCornerJoinTests` | 描边测试在全1或中性材质下检查alpha与轮廓覆盖；`OutlineCornerJoinTests`含共享shader的选中遮罩、抗锯齿和金属高光测试。拟定公式在`y=z=1`时不变，`(1,0,1,1)`中`max(y-z,0)=0`也不变。 | 保留alpha直通、遮罩和连续性回归，至少跑`testAlphaIsUsedVerbatim`及`OutlineCornerJoinTests`的选中mask覆盖相关门。 |
| `LightingTests` | CPU光源几何门不受影响。GPU窗口辉光用neutral材质路径，依公式不变；气球自身灯光的测试会经过新的中心alpha，辉光单独画出的`testRenderedGlowHasNoHardEdge`不测气球alpha。 | 保留一项辉光GPU门和必要的气球+灯光目视检查。不要将辉光alpha读数误解为气球材质alpha。 |
| `EDRHighlightTests` | 覆盖默认高光与SDR/EDR输出。由于高光仍乘同一个stretch且lambda>=3时alpha回到旧材质中心值，normal/超白机制预期不变；低lambda高光仍关闭。 | 保留高光机制门，尤其`testEDRTargetActuallyExceedsOneWhileSDRClamps`。不需要因本次alpha需求重设EDR管线合同。 |
| `EDRMSAACoverageTests` | 使用production metal材质，metal的`material.y == material.z == 1.15`，公式对其不改变中心倍率；用alpha通道只量MSAA轮廓覆盖。 | 原样保留，是不受此公式影响的轮廓覆盖控制。 |
| `LiquidSurfaceRenderTests`、`LiquidSurfaceFieldTestRenderTests` | liquid层叠加在气球底色/alpha上；低lambda时基础球皮alpha变化可能改变沉水区域最终颜色。现有测试主要看底色色相、沉水区别、遮罩、腔室和水线，不是deflated alpha合同。 | 保留关键色相/遮罩门并检查一张代表性低lambda液面图。若渲染夹具lambda不低或颜色比较先除以alpha，数值门可能本来就隔离了alpha，不能据此断言最终合成不变。 |
| `RenderSurfaceTests`、`EDRLayerContractTests`、`WindowContactRendererGeometryTests` | 分别检验设备/Drawable、layer配置、窗口接触几何，与中心alpha公式无直接耦合。 | 不列入此次最小针对性回归；在常规完整回归中保留即可。 |

## 公式影响的真实路径

- 这是逐顶点lambda逻辑，没有离散的deflated状态检查。因此不仅`toEmpty`全帧受影响，任何形状/局部区域里`lambda < 3.0`的顶点也会沿曲线变化；即使球整体在normal或交互状态，低拉伸局部也可能受影响。建议同一真实资产检查一帧normal局部lambda跨过该区间的画面。
- `material.y > material.z`时低拉伸中心向边缘倍率靠拢。当前水晶(1.22,0.66)与珠光(1.16,1.05)有变化；图案路径把中心`z`乘1.25并封顶到`y`，所以带图案水晶也会变化。哑光(1.10,1.12)和金属(1.15,1.15)满足`max(y-z,0)=0`，中心不变。不同形状共享同一规则，具体画面差异来自各自lambda与centerness分布。
- `material.w`仍只在中心项乘用户透明度，`material.y`轮廓项仍不乘该用户透明度；普通气球边缘alpha不变。新增中心alpha会改预乘RGB及其与后景、液面或相邻气球的合成，故不能只看alpha数值，至少需看固定背景最终画面。
- 窗口辉光`material=(1,0,1,1)`时，`max(material.y-material.z,0)=0`，其alpha现有的中心/边缘插值保持不变。selection描边中使用中性uniform `(1,1,1,1)`时也保持不变。需用具体路径确认这些uniform仍按预期传入，但公式本身不会给它们带来alpha变化。
- EDR/MSAA当前覆盖套件以金属为alpha探针，而金属中心与边缘倍率相等，正好隔离了此次中心alpha变化；该套件依然有意义。

## Metal并行安排

至少把会写共享静态渲染参数的测试作为串行组：`EDRMSAACoverageTests`、`OutlineAndSilhouetteAliasingInvestigationTests`和`OutlineCornerJoinTests`会变更`BalloonRenderer.antialiasSampleCount`；`DeflatedRenderSmoothingTests`与`OutlineCornerJoinTests`会变更`DeflatedRenderSmoothing.additionalIterations`。这些静态值由同一测试进程中的所有`BalloonRenderer`实例读取，所以运行上述改写者时，任何并发Metal渲染测试都可能读到临时值。调度上将需要Metal渲染的相关组放在单独阶段串行执行，或确保其与静态值改写者不并发；CPU纯输入映射类测试可单独并行。Metal渲染类还会申请大纹理与命令缓冲，遵守仓库既有内存/测试并发上限。

## 本轮未执行事项

未运行任何测试或编译，未改Tests、生产源码或其他文件。此文件为测试范围建议，不是测试结果。
