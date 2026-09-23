# 2.x三态参考几何事实简报（给三位独立设计者）

范围：本简报只记录可以核实的事实，不提出候选算法。代码基线是 main `64c6e0c`（2026-09-23）。除特别注明外，行号都指这一版本。实测只读取了 `Resources/meshes/*.balloonmesh`，没有运行生成器或动力学。实测脚本在 `/var/folders/61/xkzbh2bd0v7_m0vjv_cr0q940000gr/T/tri-state-brief/`，包括 `measure.py`、`measure_helpers.py`、`gaps_fit.py`、`triratio.py`、`nozzle_profile.py`，原始输出在 `results.json`。

## 1 现有资产管线与三态生成

### 1.1 从SVG到normal

- **主体与孔的提取**：`Sources/balloonc/SVGOutline.swift:174-190` 取包围盒面积最大的填充path作为主体。主体内面积最大的环是外环；其余环只要顶点均值落在外环内就算孔。`fill-rule`不参与判断。
- **结口装饰与气嘴基点**：同文件 `191-225` 把「面积小于主体bbox 5%的最小填充path」当作结口装饰。基点取外环上离装饰中心最近的点；方向取基点两侧各约3%点所成切向的外法向。没有装饰时，基点取最低点，方向是 `(0,-1)`。
- **尺寸换算**：`Sources/balloonc/main.swift:145,155` 按主体净面积等于12英寸圆面积（π·0.1524²）换算米制。
- **逐形状覆盖**：`main.swift:156-166,192-204` 从 `balloon-assets/overrides/<shape>.json` 读取覆盖。可覆盖项包括顶点数、喉道、λ_std、颈参数、`maxLambdaFraction`、`deflatedEllipseAxisRatio` 等，字段定义在 `main.swift:12-48`。七个形状中六个有覆盖文件：七个都设 `neckWidth=0.0215`；round设 `maxLambdaFraction=0.995`、`deflatedEllipseAxisRatio=1.35`、`neckLength=0.042`；treble设 `0.985` 和 `nozzleKnotWidthRatio=0.3`；donut设 `0.985`、结口比0.40、结口位置0.80；bunny设结口比0.45；notes与rabbit-cookie只改颈长。
- **合成颈**：有装饰时，`main.swift:173-185` 调用 `NozzleSynthesis.insertNeck`（`Sources/BalloonMeshKit/NozzleSynthesis.swift:35-90`）。
  - 它删除基点 ±w/2 内的原顶点，插入六个控制点 `rootA, knotA, lipA, lipB, knotB, rootB`。
  - 默认值（`8-33`）：knot位于0.85倍颈长处、宽0.35·root；lip位于颈长末端、宽0.9·root。
  - 返回的提示基点是lip中点，宽度为 `l + 0.9w/2`（`88-89`）。
- **重采样**：`Partitioner.swift:84-96` 调用 `Resampler.resample`（`Resampler.swift:47-108`）。
  - 外环默认96点，孔环48点（`Partitioner.swift:8-11`）。
  - 加权弧长采样：曲率加密 `curvatureBoost=0.5`；基点 ±span 内按 `span/2.5` 的间距加密（`79-88`）。
  - 基点落在顶点 n-1 与 0 的正中（`93-97`）。
- **normal就是重采样结果**：`KeyframeGenerator.swift:387-388` 令 `standard = plan.positions`，之后没有任何形变。

### 1.2 顶点语义（Partitioner）

- **六个气嘴顶点**：`Partitioner.swift:101-107` 固定为 `[n-3,n-2,n-1,0,1,2]`，其中 `lips=[n-1,0]`、`knot=[n-2,1]`。气嘴喉道的 `vertexIDs` 首尾 `(n-3, 2)` 被2.x当作root（`AssetAdapter.swift:305`）。
- **这些标签只是索引角色，不对应合成控制点。** 实测七个资产的normal都满足：
  - 六点都落在颈末端约3到9mm内。例如round中，93距lip中点轴向 -3.8mm、94为 -0.3mm；treble中93为 -6.2mm。
  - 「knot」对（94,1）比「lip」对（95,0）更宽，位置接近合成的lip角点。
  - 合成颈身由主体顶点90到92、3到5覆盖（`nozzle_profile.py`）。
  - `data/.../neck-geometry-provenance/README.md` 与 `balloon-assets/overrides/notes.json` 的记录与此一致。资产里没有「颈开始点」或主体与颈交界的标签。
- **局部宽度与骨架脚点**：`inwardChord` 从顶点沿材料侧法向射线，打到最近的非邻边（`57-80`），得到 `localWidths` 与 `skeletonFeet`（`109-125`）。这两项只存在编译期的 `RegionPlan` 里，不写入资产（`MeshTypes.swift:60-66`）。
- **扇区划分还是团块**：外环内向弦打到孔的比例称为「环形度」，≥0.6 时走扇区划分（`127-146`，`sectorPartition` 在 `428-516`）。donut为6个ringSector，treble走团块（记录值为donut 91.7%、treble 26.0%，见 `Partitioner.swift:22-28`）。
- **喉道与腔**：喉道检测在 `344-424`；弧段经并查集成腔（`195-239`）；末端附肢并入喉道（`296-328`）。
- **钥匙孔接法**：团块形状的孔环整环并入最近的腔，桥接边正反各走一遍（`251-275`）。所以treble的c0包含全部48个孔顶点。
- **七形状的分区**：
  - round、notes、heart：各1个blob腔（92顶点）。
  - treble：c0，142顶点，含孔。
  - bunny：c1（55顶点）加喉道t0、t1。
  - rabbit-cookie：c1（69顶点）加喉道t0。
  - donut：s0到s5。
  - 所有形状都另有nozzle喉道。

### 1.3 内点与三角形（Triangulator）

只在normal上构建一次（`MeshPipeline.swift:19`、`main.swift:240`）：

- **Steiner点**：六角格，间距 h = 平均边界边长 × 1.6；只保留材料内、离边界 > 0.55h 的格点（`Triangulator.swift:7-13,197-216`）。
- **三角化**：Bowyer-Watson Delaunay（`79-113`），再用Sloan翻转恢复全部边界边，恢复失败就抛错（`219-229`）。
- **裁剪**：按质心是否在材料内去掉多余三角形（`231-234`）。
- **均值坐标**：每个内点对全部边界顶点求多环均值坐标（Hormann & Floater，`155-182,236-243`）。
- **其他字段**：`boundaryDistance` 是到边界距离除以全局最大值，`uv` 是按包围盒归一的坐标（`244-253`）。
- **没有正向保证**：代码不检查或保证非normal态的三角形仍为正。

### 1.4 max的生成（依赖legacy求解器）

`KeyframeGenerator.generateMax`（`61-85`）的流程：

1. 用plan建立legacy的 `SoftBalloon` 与 `GasNetwork`（`43-49`）。
2. 设 `isTied=false`，关闭皮漏、嘴漏和过充回落（`63-70`）。
3. 在0.5秒内把各腔气量 `rampTotal` 升到 `.maximum`，再静置1.5秒。求解按60fps、每帧4子步；关闭重力与浮力，开启阻力，速度保留率0.4/s（`51-58,71-72`）。
4. 每个子步执行 `gas.update(nozzleOpen:false)`、`balloon.substep`，再对颈根带（颈根宽×3以内的主体顶点，`287-309`）做0.1强度的弯曲平滑（`73-81`）。
5. 取最终顶点，经无缩放Procrustes刚体对齐到standard（`356-375,390`）。

目标气量由各腔 `maxLambdaFraction × λ_max` 决定（`Sources/BalloonCore/GasNetwork.swift:347`）。团块腔默认值为0.985（`Region.swift:26`）。

来源核查（`raw-keyframe-provenance-2026-09-23/README.md:9`）已记录：`makeBalloon` 没有装三态目标；legacy在无 `keyframeSet` 时，以「标准形状 × √(A_goal/A_rest)」作为区域形状匹配的目标。因此孔与外环共享同一个近似统一的缩放目标。

### 1.5 deflated的生成（legacy松弛）

`generateDeflated`（`91-185`）的流程：

1. **可选椭圆化**：只对「单环、单团块腔、除气嘴外无喉道」的形状生效（`206-284`）。实际只有round，轴比1.35。椭圆化是等面积的，只作为本函数内部的参考几何。
2. **按区域收缩**：每个腔和非气嘴喉道绕自身顶点均值按 1/λ_std 收缩（`109-118`）。λ_std取运行时推导值，资产里各腔 `lambdaStd` 为4.354。
3. **气嘴与颈根带**：
   - 气嘴六点绕主体收缩后的基点按 1/λ_nozzle 相似缩放（`126-133`）。
   - 颈根带在颈坐标系内只修改横向宽度，从颈半宽用smoothstep过渡到主体宽度。带长在3到8倍根宽之间，遇到主体半宽 ≥1.3倍颈半宽处截止（`134-155`）。
   - 气嘴与颈根带随后被钉住。
4. **准静态松弛**：零气体、形状匹配β=0.2、关闭面积约束、保持打结状态；0.3秒×60fps×4子步；每子步做0.02弯曲平滑，并把速度清零（`157-184`）。
5. **对齐**：只对齐质心（`378-385,389`）。

注释记录的失败历史：

- 设计中「向骨架脚点收缩」的做法在颈根和尖角处会造成自交（`89-90`）。
- 不开形状匹配时，非凸形状塌成V形（`165-166`）。
- `isTied=false` 时bunny头部出现锯齿并被拉成柄（`158-159`）。
- 「细长部位的进一步压扁留给美术覆盖」（`90`）。

### 1.6 面积表与三态对应要求

`AreaTableBuilder`（`396-431`）按 `s∈[-1,1]` 取65个采样点：`s≤0` 时在deflated与standard之间线性插值，`s>0` 时在standard与max之间线性插值。它对每个区域做鞋带面积，腔允许回落0.2%，喉道允许10%，超出就抛错。

必须在三态之间一一对应的数据：

- 三态顶点数与环索引。
- 气嘴的六个索引及root、knot、lip角色。
- 腔和喉道的 `vertexIDs`，其中包括钥匙孔的重复桥点。
- 内点的均值坐标权重与三角形连接：只存一份，三态共用。
- `unstretchedEdgeLength`：逐边存储。

## 2 .balloonmesh中与三态有关的字段，以及2.x实际读取了什么

### 2.1 资产格式 `balloonmesh/1.1`

定义在 `Sources/BalloonCore/MeshAsset.swift:209-224`。与三态有关的字段：

- **keyframes**：`deflated`、`standard`、`max`，每态都是 vertexCount 个点（`136-146`）。
- **loops**：`start`、`count`、`kind`。
- **nozzle**：`regionName`、`vertices`、`lips`、`knot`、`axis`（`113-133`）。可选字段 `tipThickening`、`maxStretchRatio`、`transitionLength` 在现有资产中都没有保存。
- **chambers**：`vertexIDs`、`kind`、`lambdaStd`、`maxLambdaFraction`、`adjacentThroats`、`adjacentChambers`。
- **throats**：`vertexIDs`、`sideRanges`、`isNozzle`、`neighbors`、`lambdaStd`。
- **areaTables**：每个区域65个值（`149-176`）。
- **unstretchedEdgeLength**：来自legacy `balloon.restEdgeLengths`（`MeshPipeline.swift:20-22`）。
- **interior**：`triangles`、`interiorPoints`（normal位置）、`meanValueWeights`、`boundaryDistance`、`uv`（`178-200`）。
- `lambdaMax`。
- **sourceSHA256**：实际只记录 `bytes=N`（`main.swift:187-190`）。

1.x运行时在 `MeshAsset.swift:385-404` 装入三态与面积表，组成 `KeyframeSet`。

### 2.2 2.x AssetAdapter实际读取了什么

**解码**（`AssetAdapter.swift:65-76`）：只解码 `schema`、`shape`、`units`、`vertexCount`、`loops`、`keyframes`、`nozzle`、`throats`、`unstretchedEdgeLength`，以及 interior 中的 `interiorPoints`、`triangles`、`meanValueWeights`。不读 `chambers`、`areaTables`、`boundaryDistance`、`uv`、`lambdaStd`、`maxLambdaFraction`。

**校验**（`269-311`）：

- schema必须是 `balloonmesh/1.1`。
- 三态长度都等于 vertexCount。
- 各环覆盖全部顶点且不重叠。
- `knot` 与 `lips` 各有2个元素，并存在 isNozzle 的喉道。
- root取该喉道 `vertexIDs` 的首尾。

**内点按三态重建**：`materialPositions(boundary:)`（`316-331`）用同一组均值坐标权重，分别作用于deflated、normal、max三态的边界，得到 `materialDeflated`、`materialNormal`、`materialMax`（`335-337`）。存储的 `interiorPoints` 只用于数量核对（`332`）。实测按normal重建的内点与存储值最大差 ≤1.05e-12mm。

**材料三角与质量**：

- 三角形连接三态共用，都是 `raw.interior.triangles`（`396`）。
- 只在normal上检查非退化，并要求三角面积和等于normal净面积（`341-355`）。
- 材料质量按normal三角面积分配（`356-364`）。
- 边界质量按 `unstretchedEdgeLength` 分配（`365-383`）。

**ReferenceShape**：

- `makeReferenceShape`（`132-189`）：`restPositions` 用normal；`fillCurve` 用三态净面积（`178-182`）；knot跨边的rest长度取 **deflated** 态knot两点的距离，EA=100（`166-172`）；`NeckSpec` 由root、lip、knot组成（`183-187`）。
- `makeLocalShapeReference`（`200-225`）：三角形状约束的参考是 `materialNormal`。
- `candidate-local-inflation/CandidateLocalInflationAdapter.swift:4-35`：逐三角面积目标取三态材料位置的有向面积，求和须等于三态净面积。
- `candidate-shared-inflation-reference/SharedInflationAdapter.swift:3-12`：把三态材料位置交给 `InflationReferenceGeometry`。

**Kernel的使用方式**（`data/.../behavior-prototype/Kernel.swift`）：

- `positions(at:)`（`334-349`）：fill≤0.5 时在deflated与normal之间线性插值，fill>0.5 时在normal与max之间线性插值。
- 269模式的 `materialPositions`（`351-362`）：fill>0.5 时按顶点均值中心做整体 √(A_n/A_raw) 缩放。
- `TriangleAreaConstraint`（`367-395`）：三态目标面积都必须 >1e-12 m²。
- 校验（`2767-2804`）：每个材料三角形沿两段线性路径的有向面积二次式最小值都必须 >0（`2807-2830`），否则拒收。
- `NeckSpec.measure`（`466-478`）：轴长 = |lip中点 − root中点|，root宽与tip宽为两点距离。

## 3 七资产三态实测

### 3.1 脚本关键逻辑

- 按loop用鞋带公式求外环面积与孔面积，净面积 = 外环 − 孔。
- root = nozzle喉道 `vertexIDs` 的首尾，lip与knot取 `nozzle` 字段；轴长按 `NeckSpec.measure` 计算。
- 材料点 = 边界 + 均值坐标重建的内点（与AssetAdapter相同），三角有向面积为 `½·cross(b−a, c−a)`。
- 路径最小值沿用Kernel的二次式公式。
- 间隙：
  - 「非邻」指两条边界边不共享顶点；若两边严格相交则间隙记0。
  - 另报「环距≥5边」的间隙，用来排除局部相邻的伪最小值。
- 相似拟合用SVD Procrustes加最小二乘统一缩放。

### 3.2 面积（mm²）

| 形状 | 外环 D/N/M | 孔 D/N/M | 净面积 D/N/M | 净 d/n | 净 m/n | 孔 d/n | 孔 m/n |
|---|---|---|---|---|---|---|---|
| round | 3989/73536/129515 | 0 | 同外环 | 0.05425 | 1.76124 | – | – |
| treble | 3981/73870/127556 | 37.2/705.9/1218.4 | 3943/73164/126338 | 0.05390 | 1.72678 | 0.05267 | 1.72590 |
| notes | 3934/73149/126290 | 0 | 同外环 | 0.05378 | 1.72649 | – | – |
| bunny | 4419/73435/126587 | 0 | 同外环 | 0.06018 | 1.72379 | – | – |
| donut | 4615/78574/135606 | 271.1/5148.0/8879.0 | 4344/73426/126727 | 0.05916 | 1.72592 | 0.05266 | 1.72473 |
| heart | 3965/73431/126768 | 0 | 同外环 | 0.05399 | 1.72636 | – | – |
| rabbit-cookie | 4186/73074/125876 | 0 | 同外环 | 0.05729 | 1.72259 | – | – |

- 1/λ_std² = 0.05274。
- max/normal的线性比 = maxLambdaFraction × λ_max / λ_std。取0.985时为1.3133，对应面积比约1.7248；round取0.995时为1.3267，对应面积比约1.760。实测值与这一关系一致。
- 相似拟合的结果：
  - 孔环单独拟合：deflated的缩放为0.22948（treble，RMS 0.0013mm）与0.22947（donut，RMS 0.0010mm），即1/λ_std的刚性相似缩小；max为1.31356（RMS 0.0032mm）与1.31329（RMS 0.0039mm）。
  - 全边界拟合max：缩放1.313到1.328，RMS 0.48到0.98mm。
  - 全边界拟合deflated：缩放0.229到0.263，RMS 1.16到7.49mm；bunny 7.49mm、donut 5.67mm、rabbit-cookie 5.13mm。

### 3.3 气嘴（mm，AssetAdapter节点：root=(93,2)，knot=(94,1)，lip=(95,0)）

| 形状 | root宽 D/N/M | lip宽 D/N/M | knot宽 D/N/M | 轴长 D/N/M | 按269归一后的max root/轴长 |
|---|---|---|---|---|---|
| round | 11.35/11.53/18.67 | 11.15/11.33/11.90 | 17.90/18.19/23.27 | 4.18/4.25/9.51 | 14.07/7.16 |
| treble | 7.77/7.99/12.91 | 11.92/12.27/12.88 | 13.43/13.82/20.75 | 7.00/7.21/13.09 | 9.83/9.96 |
| notes | 8.43/8.67/13.36 | 10.06/10.34/10.86 | 15.35/15.78/19.94 | 5.41/5.56/11.12 | 10.16/8.46 |
| bunny | 10.20/10.47/17.25 | 11.51/11.82/12.41 | 15.23/15.63/21.33 | 8.26/8.48/14.58 | 13.14/11.11 |
| donut | 12.22/12.45/17.57 | 10.83/11.04/11.59 | 18.09/18.44/21.45 | 4.29/4.37/9.51 | 13.38/7.24 |
| heart | 9.77/9.92/16.15 | 11.06/11.24/11.80 | 17.37/17.64/20.55 | 4.27/4.34/10.12 | 12.29/7.71 |
| rabbit-cookie | 8.07/8.16/9.10 | 10.69/10.81/10.91 | 16.97/17.17/18.01 | 3.16/3.20/4.17 | 6.93/3.18 |

- **deflated/normal**：六点所有量的比值在同一形状内完全一致，为0.972到0.989，即 1/λ_nozzle 的相似缩放。
- **max/normal（raw）**：root 1.12到1.65，lip ≈1.05（rabbit-cookie为1.009），轴长1.30到2.34。
- **归一后**：root 0.85到1.26，轴长0.99到1.78。
- 这里的轴长不同于268、269报告的「上颈root→肩」长度，后者round为38.428mm、treble为14.895mm。那个长度用的是逐形状域文件 `candidate-face-only-neck-2026-09-23/domain-{round,treble}.json` 中手设的 `shoulderSMeters`，round为0.03842、treble为0.01489。

### 3.4 材料三角与边界间隙

| 形状 | 内点/三角 | 最小三角有向面积 D/N/M（mm²） | 全正 | 非邻间隙 D/N/M（mm） | 环距≥5间隙 D/N/M（mm） |
|---|---|---|---|---|---|
| round | 228/550 | 1.544/6.317/22.266 | 是 | 0.272/2.595/4.595 | 5.99/8.32/11.73 |
| treble | 238/620 | 0.310/5.825/10.072 | 是 | 0.249/1.085/1.425 | 0.973/4.23/5.56 |
| notes | 82/258 | 3.946/5.537/17.701 | 是 | 1.226/2.126/3.292 | 5.12/8.67/13.36 |
| bunny | 108/310 | 0.320/12.531/15.200 | 是 | 0.967/3.276/4.481 | 6.47/10.47/17.23 |
| donut | 341/826 | 1.118/7.614/22.163 | 是 | 0.472/3.155/4.602 | 4.51/9.40/12.54 |
| heart | 204/502 | 1.279/6.245/18.130 | 是 | 0.525/2.401/3.397 | 4.82/9.17/12.33 |
| rabbit-cookie | 141/376 | 2.190/4.734/6.301 | 是 | 0.703/1.901/2.157 | 5.35/8.16/9.10 |

- 各态三角面积和与净面积之差 ≤5.6e-11 mm²，三态均无严格边界交叉。
- 沿两段线性路径的最小三角面积恰好等于端点中的较小者，路径中间没有低于端点的点。
- **逐三角面积比**：
  - deflated/normal：中位数0.0526到0.0557，最小0.0087（bunny）到0.049（treble）；最大0.94到0.98，出现在气嘴附近的三角。
  - max/normal：中位数1.72到1.76，最大3.1到4.1；bunny最小0.79、treble最小1.06，即bunny有三角在normal→max时面积缩小。
- **间隙位置**：treble的deflated最小间隙都在孔环上，环距≥5时是边98-99对103-104。normal与max的最小间隙多在气嘴两侧（如1-2对95-0）。

## 4 裸Poisson圆环反例与269的职责分离

**Poisson反例**（`v2-reference-authoring-decision-2026-09-23.md:15-19`；`poisson-geometric-growth-audit-2026-09-23/README.md:11-27`）：

- 规则：解 −Δφ=1，自由边界上 φ=0，边界按 v=−∇φ 推进。
- 光滑阶段有 div v=1，所以 A(s)=A₀eˢ。
- 圆环解析解：φ=−r²/4+C·log r+D，C=(R²−a²)/(4log(R/a))，R′=R/2−C/R，a′=a/2−C/a。
- 令 Q=a²/(R²−a²)，则 Q′=−1/log(1+1/Q)，闭孔时间 S=(Q₀+1)log(Q₀+1)−Q₀log Q₀。等价的另一种写法是 q=a²/R²，S=−q₀log q₀/(1−q₀)−log(1−q₀)。
- 例：q₀=0.1 时，净面积只增长到1.398079777倍就闭孔。

资产的等面积圆环：

| 量 | treble | donut |
|---|---|---|
| 初始 R/a | 153.341/14.990mm | 158.148/40.480mm |
| 闭孔 s | 0.05447411573 | 0.25884805640 |
| 目标 log(Amax/An) | 0.5462593581 | 0.5457579587 |
| 闭孔处占行程 | 9.972% | 47.429% |
| 闭孔时净面积比 | 1.055985 | 1.295437 |

- RK4独立积分与解析解的误差 <1.55e-9。
- 这是圆环几何诊断，不是对真实多边形的演化结果。
- 否决结论：「不处理拓扑的裸规则」不能直接作为默认三态生成器。
- 审查同时记录的缺口：
  - 外环上的六个气嘴点也会被场推动，气嘴根、结、唇与自由边界交界处的条件未定义。
  - 生成max时还没有内部网格。
  - 没有Jacobian为正的保证。
  - 倒放会使孔扩张、细部变薄，不能用来生成deflated（合同第4条）。

**269的职责分离**（`v2-shape-pressure-separation-2026-09-23.md:11-19`）：

- X_raw 是关键帧插值；fill≤0.5 时沿用共同X。
- fill>0.5 时 X_mat = c + √(A_normal/A_raw)·(X_raw − c)，做整体归一，不逐三角归一。
- 三角材料metric只读 X_mat；腔的A_goal与逐三角面积目标读 X_raw；接触参考读normal。
- 作者几何对长宽的贡献：归一后的max，上颈长round为37.517mm、treble为14.768mm，略短于normal；root宽round从11.531增至14.071mm，treble从7.994增至9.828mm。这部分须与压力的贡献分开报告。
- 268的因果门：固定normal参考时，上颈长宽已经能同增。

## 5 已知失败与限制

1. **treble孔 normal→max 增大约1.726倍**（`raw-keyframe-provenance-2026-09-23/README.md:9,13`）。
   - 实测：孔面积0.000705935 → 0.001218373 m²，比值1.725900；净面积比1.726782；孔/净 = 0.999489。孔环单独拟合的缩放为1.313558，RMS 0.00319mm。
   - 机制：legacy的形状匹配目标是统一缩放，钥匙孔又使孔并入c0同一簇（`Partitioner.swift:251-275`，`MeshAsset.swift:333-345`）。其他求解项没有做关掉单项的实验，所以不能认定单一原因。
   - 269周期中，treble实际孔面积仍增加70.59%。donut raw max孔比为1.72473，同样按整体比例放大。
   - `maxLambdaFraction` 是整腔气量目标，不是孔的参数。单张轮廓本身也不能决定用户希望孔缩小还是扩大。
2. **deflated观感方面的记录**：
   - 除椭圆化的round外，都是按区域1/λ等比收缩再松弛，细长部位留给美术处理（`KeyframeGenerator.swift:87-90`）。
   - round原先水滴形等比缩小后仍是水滴，才加了椭圆覆盖（`187-205`，`overrides/round.json`）。
   - 颈几乎不收缩而主体缩小4.35倍，round由此算出放气态的颈宽占主体宽约29%（`round.json`）。donut的平滑判据中，最远点固定落在颈上（`donut.json`）。
   - 1.x运行时的放气态轮廓有锯齿：treble的转角交替率为0.68，预平滑后为0.57，预平滑还使面积下降4.51%（`data/investigations/deflated-render-smoothing/README.md`）。
   - 需求第30批定案(g)：放气态不能有锯齿。
   - 实测：bunny、donut、rabbit-cookie的deflated全边界相似残差达5到7.5mm；treble孔环在deflated的环距≥5间隙只有0.973mm。
3. **custom-shape-readiness的限制**（`custom-shape-readiness/README.md:19-25`）：
   - SVG只支持 `M L H V C Q Z` 命令，以及translate、scale、rotate变换。不支持arc、matrix/skew、`<use>`、clipPath，不支持多个主体或重叠孔。
   - 三态仍是legacy产物。
   - 气嘴依赖装饰推断，或退回最低点；六个固定角色受采样位置影响。
   - 96/48点的定额与颈参数会改变分区结果。rabbit-cookie的颈长扫描中，喉道数量不连续翻转（`overrides/rabbit-cookie.json`）。
   - 采样密度影响自接触的软硬，尚未做跨密度验证。
   - `balloonc --all` 固定列出七个形状，但adapter本身没有形状名分支。
4. **其他格式层面的事实**：
   - 资产不保存 `localWidths`、`skeletonFeet`、颈肩标签或 `transitionLength`。
   - 内网格只在normal上生成，没有「三态三角全正」的生成期检查；目前的全正只是现有资产的实测结果。
   - 当前阶段不改 `.balloonmesh` 格式（合同第3条）。