# 自定义形状接入准备度

日期：2026-09-22。此记录只审查现有「SVG→balloonmesh→2.x原型」链路，不实现导入器或运行真实资产。`docs/physics-v2-behavior-model.md:47-61`已界定目标是简单闭合主体与简单孔，并明确三态生成尚需由2.x承担。本次核对后的结论是：现有资产管线可为一类受限SVG生成通用几何数据，2.x原型也可从`balloonmesh/1.1`通用读取这些数据；但新形状还不能被称为已接入2.x，因为三态参考仍来自legacy生成，气嘴语义和自接触刚度仍受采样结果影响。随后归档的`candidate-coupled-material-step/seven-shape-normal-smoke/`显示七个既有资产各12帧normal零重力静置均converged、0严格交叉、0材料反向，面积和位移约1e-16；它只支持同一adapter和Kernel路径下的初始化与基础静置，不是新SVG泛化或完整观感证据。

## 2026-09-23当前状态更新

本页关于旧`areaWeightedBarrier`的内部三角面积份额反例是历史候选证据，不再表示当前data原型仍在使用该接触定义。决策266已由`boundaryIntegratedBarrier`替换该候选并完成限定数学与notes动态门；当前原型权重取normal参考边界弧长，允许有限节点求积产生正常重采样误差。不同源SVG边界采样下的实际软硬和接触收敛仍未验证，因此也不能宣称采样影响已消失。完整现状见`docs/handoff/v2-contact-discretization-review-2026-09-23.md`及`docs/development-guide.md`§4.1决策266。

## 已能通用复用

|能力|源码证据|判断|
|---|---|---|
|外环、孔和变换|`Sources/balloonc/SVGOutline.swift:65-76`读取`path`并继承元素transform，`174-190`从主体path取最大环与其内部环；`Sources/BalloonMeshKit/MeshPipeline.swift:11-24`把`OutlineInput`传入划分、三态、面积表和内部三角化。|当前可用，前提是一个无歧义的主体path，孔也是该path内的闭合子路径。|
|可计算的通用元数据|`Sources/BalloonMeshKit/Partitioner.swift:84-107`重采样外环和孔并生成气嘴顶点语义，`Sources/BalloonMeshKit/Triangulator.swift:186-255`从边界生成Steiner点、受约束三角形和均值坐标。|当前可用。2.x适配器读取环、三态、气嘴、rest边长、内部三角形和均值权重，随后重建内点、质量和材料三角形，见`data/investigations/rehaul-2026-09/behavior-prototype/probe/AssetAdapter.swift:65-75,313-364`。|
|不依赖七形状名的2.x适配|`AssetAdapter.swift:132-188`按资产的环、气嘴和三态建立`ReferenceShape`，`269-400`按schema和数据一致性校验。|适配本身没有`round`或`treble`分支。`balloonc`的`--all`才固定列出七个名，见`Sources/balloonc/main.swift:67-89`；单个形状可作为位置参数传入。|

## 2026-09-22审查时识别的阻塞（部分状态已由后续决策更新）

|问题|源码证据|当前必须|以后可做|
|---|---|---|---|
|SVG输入范围不是完整SVG|解析器只进入`path`，路径实际支持`M/m,L/l,H/h,V/v,C/c,Q/q,Z/z`，见`SVGOutline.swift:69-76,102-158`；变换只识别translate、scale、rotate，见`16-42`。主体按最大包围盒的填充path选取，孔只取同path且质心在外环内的子路径，见`174-190`，记录的`fill-rule`未参与提取。|首版导入合同应限定为一个闭合填充path与简单孔，并在进入管线前让用户修正不符合该语义的图形。多主体、重叠孔、clipPath、`<use>`、arc和matrix/skew不能按现有代码承诺。|扩展SVG覆盖面。|
|三态参考仍是legacy产物|`balloonc`在`Sources/balloonc/main.swift:191-245`调用`KeyframeGenerator.generate`并写入deflated、standard、max；2.x适配器只读取三帧并线性构成面积目标，见`AssetAdapter.swift:28-32,173-188`。|为编辑期确定2.x拥有的三态参考生成职责或明确暂时继续消费legacy资产。受支持SVG的默认导入通常须自动生成合理三态，不能要求用户每次手改。仅有`OutlineInput`不能直接形成2.x可运行输入。|用户手动修改三态是独立产品能力，需单独验收，不能作为默认三态自动生成失败时的兜底。|
|气嘴、结口和颈部依赖采样后的六个固定角色|无结口装饰时SVG解析把气嘴设为最低点，见`SVGOutline.swift:191-225`；有装饰时按最小小path的包围盒推断基点。合成颈从根宽、长度和比例构造6点，见`Sources/BalloonMeshKit/NozzleSynthesis.swift:4-6,35-90`。划分器把外环`n-3...2`固定解释为root、knot、lip，见`Partitioner.swift:101-107`；适配器要求knot、lip和nozzle throat映射，见`AssetAdapter.swift:300-311`。|新形状须显式给出气嘴位置和颈参数，或先接受该自动推断并审阅三态预览。不能把任意主体外装饰自动当作结口。|将气嘴和颈参数做成编辑输入。|
|采样密度会改变分区和当前自接触刚度|外环和孔默认固定为96、48点，见`Partitioner.swift:8-20,84-95`；气嘴附近加密取决于颈宽，见`Resampler.swift:42-107`。现有逐形状覆盖按文件名加载，能覆盖顶点数、喉道区间、颈参数和材料区，见`Sources/balloonc/main.swift:12-48,156-184`。`balloon-assets/overrides/rabbit-cookie.json:1-5`记录过颈长和顶点分配改变喉道数的实测。|新形状必须先固定采样密度与自动分区结果，再把这些结果作为该资产的可审阅数据，不能宣称节点密度已与手感分离。|在有跨密度实测后再决定是否把密度选择做成稳定的用户参数或自动规则。|
|内部细分会触达旧areaWeightedBarrier（历史反例）|内核以每个材料三角形面积的`1/3`累积到顶点，见`Kernel.swift:1235-1242`，并将该份额直接用于`kappa=mu*share/dHat²`，见`994-1001,1407-1418`。接触对只由边界ring的顶点和边生成，见`2335-2355`，接触能量使用该边界顶点的kappa，见`1818-1840`。|`self-contact-area-share-counterexample.py`给出解析反例：把一个边界三角形在内部插重心并分成3片，原边界顶点的面积份额和kappa都会从原值降到`2/3`，新增内点并不进入边界接触对。该反例仅适用于旧areaWeightedBarrier候选，不是notes动态失败的已证实原因，也不代表边界积分候选在任意采样下逐值不变；当前替代定义及有限积分边界见上方状态更新。|用同轮廓、同接触位形的跨细分实验衡量当前权重的实际影响，再决定是否调整求积口径。|

## 最小后续验证

取一个新的单主体、一个简单孔、显式气嘴和颈参数的SVG，先只生成`balloonmesh`及默认三态、区域和内部网格预览。审阅外环与孔、nozzle的root/knot/lip映射、腔和喉道数量、默认三态面积及三角形覆盖；再独立审阅用户修改三态后仍能形成有效资产。然后以同一轮廓至少两档边界与内部采样密度，比较相同边界接触位形的areaWeightedBarrier响应。上述两步通过前，不扩大到任意SVG，也不把新形状的2.x动态行为写为已验证。
