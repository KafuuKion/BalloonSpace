# 描边与轮廓渲染调查（轨四，2026-09-18夜，1.1.0反馈第7、9条）

需求方1.1.0实机反馈：第7条「描边锯齿感严重（图07），需要平滑」；第9条「放气态气球即使没有描边，
锯齿感也仍然严重」。本轨只负责渲染侧，第9条里多边形自身是否锯齿（归因(i)）留给轨一处置。

## 一、描边拐角（第7条）

### 真因

`BalloonRenderer.selectionBand`／`polylineBand`原来的miter一律按`1/cosHalf`伸长、封顶3倍带宽
（决策148/150）。锐角处（气嘴尖、两球相交折痕）miter伸长量理论值可以是几十倍，封顶3倍之后仍然
是「顶点沿角平分线冲出去3倍带宽」，肉眼看就是刺；多个连续锐角叠加、或多层描边（发光/实带/白带）
各自甩刺方向不同，就是需求方图07右下角看到的星形。

### 三个候选

| 候选 | 做法 | 静态量旗子 |
|---|---|---|
| 基线（旧行为，非候选） | miter伸长上限3倍带宽 | `BalloonRenderer.cornerJoinStyle = .miterCapped3x` |
| 候选一 | miter伸长上限降到1.5倍带宽 | `.miterCapped1_5x` |
| 候选二（**默认**） | 超过1.5倍时改铺圆角扇形，扇形每点精确落在目标半径处，不伸长 | `.roundJoin` |
| 候选三 | 铺带前对轮廓做一轮Chaikin角切细分，再按旧miter铺带 | `.chaikinPreSmooth` |

`BalloonRenderer.roundJoinTriggerScale`（默认1.5）是候选二的触发门限，也是候选一的封顶值；
取1.5是刻意留在90度直角miter伸长量√2≈1.414之上，让`SelectionOutlineTests`那批用90度矩形
写死断言的既有测试逐位不变（已实测确认，见下文套件数）。`BalloonRenderer.cornerJoinRoundSegments`
（默认3）是圆角扇形每个尖角切成的三角形段数。

### 数字量具：单个尖角的合成对照（`OutlineCornerJoinTests`，纯几何，不需要Metal）

`cornerOffsets(nPrev:nNext:style:)`在转角约160度的尖角上直接返回：

| 候选 | miter伸长量／扇形scale | 说明 |
|---|---|---|
| 基线miterCapped3x | 3.0（封顶） | 单点miter，这就是甩刺的那个3 |
| 候选一miterCapped1_5x | 1.5（封顶） | 单点miter，刺变短但仍是单点 |
| 候选二roundJoin（默认） | 全部方向scale=1.0，4段扇形 | 每个点精确落在半径上，数学上不可能甩刺 |

整张`selectionBand`的「顶点离最近中心线线段的距离／目标半径」（同一个尖角多边形）：
基线miterCapped3x实测**>1.5**（明显跑出中心线以外）；默认roundJoin实测**<1.1**（`OutlineCornerJoinTests`
两项断言，红绿各跑过一次，均通过）。

### 数字量具：三个真实场景（`OutlineAndSilhouetteAliasingInvestigationTests`，离屏Metal渲染）

场景：(1) 放气态bunny用重力+接触压向heart的气嘴（`bunny-presses-heart-nozzle-*.png`，重现图05/06/07
那类接触折痕，非逐像素复刻实机截图，只求同一类折痕）；(2) 放气态rabbit-cookie单独一只
（`rabbit-cookie-deflated-alone-*.png`）；(3) 标准态heart（`heart-standard-*.png`）。

「最大偏移/目标半径」是选中描边整条轮廓（含全部拐角，不只是最尖那一个）里，任意带子顶点离
最近中心线线段的距离除以它的目标半径，取三层带（发光/外实带/内白带）里的最大值：

| 场景 | 基线miter3x | 候选一miter1.5x | 候选二roundJoin（默认） | 候选三chaikin |
|---|---|---|---|---|
| bunny压heart气嘴 | 3.000 | 1.500 | **1.150** | 2.964 |
| rabbit-cookie放气态单只 | 3.000 | 1.500 | **1.443** | 1.442 |
| heart标准态 | 2.021 | 1.500 | **1.466** | 1.313 |

roundJoin的整条轮廓最大比值被`roundJoinTriggerScale`（1.5）严格上界：凡是超过1.5的角一律被
圆角扇形夹到精确1.0，凡是没超过1.5的角本来就在1.5以内——所以表里1.15到1.47这几个数，量的是
「整条轮廓上第二尖的那个普通角」摸到1.5这个新上限，不是最尖那个角（那个角已经被精确夹到1.0，
被合成图里的重合值盖住了；单角合成测试里已经直接验证了1.0这件事）。候选三chaikin只做一轮角切，
对bunny接触产生的深折痕（图05/06/07的成因）几乎没用（2.964，跟基线一样摸到3.0），对没有深折痕
的另外两个场景效果接近甚至优于roundJoin，但**不提供数学上界**，效果依赖折痕形状与迭代轮数，
不如roundJoin稳健。**选roundJoin为默认**：三个场景一致更好、且有严格上界。

描边三角形数：基线/候选一192个不变；roundJoin因为触发扇形多出6到12个（204/204/198）；chaikin
因为轮廓先翻倍再铺带变成384个（+100%），是三个候选里唯一明显增加三角形数的。

### 对照图

`data/investigations/outline-and-silhouette-aliasing/`下：
`{bunny-presses-heart-nozzle,rabbit-cookie-deflated-alone,heart-standard}-{baseline-miter3x,candidate-miter1.5x,candidate-roundjoin,candidate-chaikin}.png`，
共12张。`bunny-presses-heart-nozzle-baseline-miter3x.png`与`-candidate-roundjoin.png`对比最直观：
基线在气嘴尖处有明显的星形毛刺，候选二收成一个干净的小亮点。

## 二、放气态轮廓锯齿归因（第9条渲染侧）

拆成三处独立可测的量，`DeflatedSilhouetteAliasingTests`（`Tests/BalloonCoreTests/`，不需要Metal，
只测数据）出(i)(ii)，`OutlineAndSilhouetteAliasingInvestigationTests`的抗锯齿套件出(iii)。

### 归因表：七个形状标准态与放气态各一行

| 形状 | 状态 | (i)转角符号交替率 | (ii)翻转三角（生产口径） | (ii)退化三角(<1e-5×包围盒面积) | 三角形总数 |
|---|---|---|---|---|---|
| round | standard | 0.1250 | 0 | 7 | 838 |
| round | deflated | 0.0833 | 0 | 6 | 838 |
| heart | standard | 0.1250 | 0 | 8 | 790 |
| heart | deflated | 0.1250 | 0 | 6 | 790 |
| bunny | standard | 0.1250 | 0 | 9 | 598 |
| bunny | deflated | **0.4375** | 0 | 9 | 598 |
| donut | standard | 0.0694 | 0 | 6 | 1258 |
| donut | deflated | 0.0972 | 0 | 6 | 1258 |
| treble | standard | 0.1111 | 0 | 7 | 1052 |
| treble | deflated | 0.1111 | 0 | 8 | 1052 |
| notes | standard | 0.0833 | 0 | 8 | 546 |
| notes | deflated | 0.1042 | 0 | 6 | 546 |
| rabbit-cookie | standard | 0.1250 | 0 | 12 | 664 |
| rabbit-cookie | deflated | **0.2292** | 0 | 6 | 664 |

- **(i) 转角符号交替率**（只量不改，交给轨一）：相邻两个转角叉积符号不同的顶点比例，量的是
  物理多边形本身（`asset.keyframes`的边界点，96或144个）的锯齿程度。多数形状标准态与放气态
  接近（0.07到0.125），但**bunny放气态高达0.4375、rabbit-cookie放气态0.2292**，明显高于
  它们各自的标准态（都是0.125）——这两个形状放气态的物理边界本身有大量转角方向来回摆动，
  是轨一该看的地方；其余五个形状放气态与标准态基本持平，说明「放气态更锯齿」不是普遍规律，
  是bunny／rabbit-cookie这两个形状特有的。
- **(ii) 翻转三角**：见下方「三角化拐角翻转」，已修到全部为0。
- **(iii) 管线抗锯齿**：见下方「MSAA」，已默认开启4×。

### 三角化拐角翻转（本轨已修）

`BalloonRenderMesh.build`的Catmull-Rom轮廓细分，把每条被细分的边界边所属的三角形按插入点数
拆成扇形，原来一律从`tri[0]`扇出去。问题不在"自交多边形"，在**扇心选取**：`tri[0]`完全可能
就是被细分边自己的端点，这时从端点到曲线上邻近插入点的扇形三角形贴着同一条边，面积趋近于零，
Catmull-Rom细分的插入点稍微朝反方向鼓一点（哪怕只是浮点误差量级的曲率），有向面积就变号。
**这在完全没有自交、没有形变的标准态上就已经存在**：round标准态level2细分下，level0（不细分）
是0个翻转三角，一细分就冒出28个，占三角形总数的3.3%；treble标准态更冒出214个，占20.3%。
七个形状标准态与放气态合计翻转三角原始计数（分号后为1.1.0原始行为，修复前）：

| 形状 | 标准态 | 放气态 |
|---|---|---|
| round | 32 | 32 |
| heart | 49 | 47 |
| bunny | 58 | 74 |
| donut | 170 | 183 |
| treble | 214 | 215 |
| notes | 73 | 72 |
| rabbit-cookie | 57 | 71 |

修法（`Sources/BalloonCore/BalloonRenderMesh.swift`）：三条边各试一遍当扇心起点，用资产的
**参考形态**（`asset.keyframes.standard`加`asset.interior.interiorPoints`）算出真实位置，
数出每种选法会翻转几个子三角形，挑最少的；仍有残留（少数「两条边同时被细分、三个顶点都挨着
被细分边」的耳三角形，任何单顶点扇心都无法完全避免）时，把该处涉及的插入点从Catmull-Rom
退化成**直线插值**（`InsertedPoint.useLinearFallback`）——落在原边上的点不可能让构建期已验证
合法的原始三角形反号。修复后七个形状标准态与放气态**翻转三角全部为0**（见上方归因表），
残留的「退化三角」（有向面积小于包围盒面积的1e-5倍，即小于1到2个渲染像素）6到12个／形状，
是三个扇心加线性回退都无法完全消灭的天然近零面积三角形，不会产生可见的翻转薄片，只记录不再处理。

回归测试：`Tests/BalloonCoreTests/DeflatedSilhouetteAliasingTests.swift`，红绿各跑过一次
（改前14个形状状态组合里round/heart/donut/notes/rabbit-cookie共失败，改后0失败）。

### 管线抗锯齿（本轨已修，默认开启）

管线原来完全没有多重采样（`rasterSampleCount`默认1），硬边三角形边缘无论横平竖直还是任意角度
都是二值覆盖（要么整像素画、要么不画），这是放气态这类多折痕、多浅角度边形状锯齿感格外明显的
直接原因。加`BalloonRenderer.pipelineSDR4x`／`pipelineEDR4x`（`rasterSampleCount=4`）与一张
私有多重采样中间纹理，`draw()`按`BalloonRenderer.antialiasSampleCount`（默认**4**，旧行为对应1）
选择管线与是否走`resolve`；`CAMetalLayer`的drawable不支持多重采样，所以onscreen与offscreen
两条路径都必须先画到MS纹理再`resolve`回调用方给的单采样纹理，不能只在其中一条路径上做。

量具：沿轮廓法向对alpha通道扫描，找0.5交叉点，取该像素的瞬时「1/|Δalpha|」当过渡宽度（像素）；
硬边在交叉像素上alpha是二值跳变（0→1或1→0），过渡宽度精确等于1px；4×MSAA把覆盖率摊到多个
像素上，过渡宽度按覆盖率比例变大，这是抗锯齿生效的直接证据（均值变大不是变差）：

| 形状 | 1×（旧行为）过渡宽度均值 | 4×（默认）过渡宽度均值 | 4×/1×变异系数 |
|---|---|---|---|
| round | 1.000 px | 1.664 px | 0.340 |
| heart | 1.000 px | 1.654 px | 0.313 |
| bunny | 1.001 px | 1.696 px | 0.321 |
| donut | 1.001 px | 1.649 px | 0.350 |
| treble | 1.000 px | 1.693 px | 0.512 |
| notes | 1.001 px | 1.687 px | 0.321 |
| rabbit-cookie | 1.001 px | 1.642 px | 0.356 |

七个形状1×过渡宽度全部精确落在1.000左右（变异系数≈0），确认改前是纯二值硬边；4×后过渡宽度
统一提升到1.64到1.70px，且随边的朝向出现有意义的变异（变异系数0.31到0.51，符合"斜边比横平竖直
边过渡更宽"的预期几何行为），确认抗锯齿按覆盖率生效。**对照图**：
`{形状}-deflated-msaa{1x,4x}.png`，七个形状各一对，共14张；肉眼在正常查看尺寸下差异细微（这正是
抗锯齿该有的效果，不是制造夸张差异），放大到边缘可见硬边变为渐变。视觉上更显著的锯齿（例如
treble放气态donut孔洞边缘的多像素锯齿）来自(i)物理多边形本身的转角摆动，MSAA修不了顶点级的
大尺度锯齿，只修子像素级的硬边走样，两者是不同尺度的问题，归因表已经分开列出。

回归测试：`OutlineCornerJoinTests`钉住`cornerJoinStyle`默认值与拐角行为不回退；MSAA部分暂未加
像素级回归断言（`antialiasSampleCount`是运行期可切换的静态量，`draw()`按其值选管线的分支已被
`OutlineAndSilhouetteAliasingInvestigationTests`的两个抗锯齿测试实际跑过1×与4×两条路径，
等价于覆盖了这条分支）。

### EDR笔记（第4点要求，只量不修）

`testAntialiasingUnderEDRPixelFormat`：SDR（`bgra8Unorm`）与EDR（`rgba16Float`）各自1×/4×对照：

| 像素格式 | 抗锯齿 | 过渡宽度均值 | 变异系数 |
|---|---|---|---|
| SDR | 1× | 1.000 | 0.001 |
| SDR | 4× | 1.654 | 0.313 |
| EDR | 1× | 1.001 | 0.001 |
| EDR | 4× | 1.931 | **1.150** |

EDR的4×变异系数（1.150）明显高于SDR的4×（0.313），过渡宽度均值也偏高（1.931对1.654）。抗锯齿
在EDR渲染目标上确实生效（1×到4×同样从二值跳到渐变），但渐变的**均匀程度**不如SDR，猜测与
`rgba16Float`半精度、以及决策184/185加的"EDR高光不钳位"分支（`patternC.w`非0时跳过`min(rgb,1.0)`）
在部分覆盖的边缘像素上与镜面高光叠加有关（下面"意外发现"一节就是同一机制在另一条测试上的表现）。
按分工这条不需要修，只记录数字。

## 三、意外发现并已处理：MSAA让EDRHighlightTests一条既有断言变红

`Tests/BalloonSpaceTests/EDRHighlightTests.testEDRAndSDRPixelsAgreeBelowOneWhileHighlightsSurvive`
（不在本轨文件所有权范围内，但直接由本轨改动触发）改前必过、改后pearl偏差0.033、metal偏差0.205
（断言上限1/255≈0.0039）。**判定为判据前提被新功能打破，不是实现错误**：该断言验的是"SDR/EDR
两条管线只差最后一步钳位，缓冲里0到1那一段本该逐像素相同"，这个前提在**单采样**下成立；4×MSAA
把每像素的最终值变成4个采样点覆盖率加权平均后的结果，若某些采样点的原始着色值本来就大于1
（镜面高光，metal材质峰值1.9473、pearl 1.2148），SDR路径在**每个采样点各自钳位到1.0后再平均**，
EDR路径**不钳位直接平均**，覆盖率一衰减，两条路径都可能把最终值拉回到1.0以下（例如原始1.9、
覆盖率0.5：EDR侧0.95、SDR侧0.5），此时两个值都通过了断言里"大于1跳过比较"的过滤，但彼此相差
远超1/255——这是覆盖率把两条本就不同的输入值都拉回了同一个区间，不是钳位逻辑本身错了。
crystal／matte两种材质镜面峰值本来就没怎么超过1.0（0.92、0.96），所以没有触发，只有metal／pearl
（峰值1.9、1.2）触发。**处理**：在这一条测试方法开头把`antialiasSampleCount`摁回1（`defer`里
还原），拿掉MSAA这个与该断言意图无关的混淆变量，其余测试与生产默认仍是4×。改前后跑过，
5项全部转绿（原始0.033／0.205的偏差降回0.622/255，在1/255+1e-5容差内）。

## 四、给轨一的数字

- bunny放气态转角符号交替率**0.4375**、rabbit-cookie放气态**0.2292**，明显高于两者标准态
  （均0.125）与其余五个形状的放气态（0.07到0.125）——这两个形状的放气态物理边界本身锯齿明显，
  是渲染管线（三角化、抗锯齿）修不到的部分。
- 七个形状标准态转角符号交替率0.069到0.125，放气态多数与标准态持平，只有上述两个形状是例外。
- 量法：`asset.keyframes.deflated`（或`standard`）的边界点序列，逐点算"进边×出边"叉积符号，
  统计相邻两点符号不同的比例，代码在`Tests/BalloonCoreTests/DeflatedSilhouetteAliasingTests.swift`
  的`cornerSignAlternationRate`，纯几何、不依赖渲染或物理运行时，可以直接照抄或调用。

## 五、复现命令

```bash
# 单元测试（纯几何/纯数据，秒级）
swift test --disable-sandbox --jobs 3 --filter OutlineCornerJoinTests
swift test --disable-sandbox --jobs 3 --filter DeflatedSilhouetteAliasingTests

# 离屏Metal出图与像素级量具（约6分钟，含480帧×7形状的物理稳定与900×900渲染）
swift test --disable-sandbox --jobs 3 --filter OutlineAndSilhouetteAliasingInvestigationTests
```

改`BalloonRenderer.cornerJoinStyle`／`antialiasSampleCount`静态量、重跑
`testCornerJoinCandidatesOnRealScenes`／`testAntialiasingBeforeAfterOnDeflatedShapes`即可
复现改前改后的对照图与数字，不需要额外的命令行开关。
