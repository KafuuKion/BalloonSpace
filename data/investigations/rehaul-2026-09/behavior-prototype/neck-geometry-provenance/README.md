# 标准态可见长颈的几何来源与材料域入口

静态调查基于主仓库`690b62f0a31071e0bab686141879ae0752fb1ae2`，对象是当前`Resources/meshes/{round,treble}.balloonmesh`。不重建资产，不运行物理或编译，不改变压力或材料模型。前置材料分类与图见[颈部语义审查](../candidate-coupled-material-step/shared-cavity-inflation-cycle-2026-09-23/neck-semantics-audit/README.md)。[静态索引](standard-neck-index.json)由[只读提取脚本](extract-index.py)从两份资产的`keyframes.standard`、`nozzle`和`loops`生成，命令为`python3 data/investigations/rehaul-2026-09/behavior-prototype/neck-geometry-provenance/extract-index.py > data/investigations/rehaul-2026-09/behavior-prototype/neck-geometry-provenance/standard-neck-index.json`。索引中的「对侧样本」只是按外环顺序成对列点，不是已经确认的同一横截面。

## 来源结论

round与treble的root上方轮廓先来自各自[原SVG主体填充path](../../../../../balloon-assets/round-ice-front.svg#L1)和[treble主体填充path](../../../../../balloon-assets/treble-ice-front.svg#L1)，并非三态关键帧新增的颈段。round主体path在底部由两侧曲线收向`(1710,683)`；treble主体path的下端围绕`(167,390)`闭合。SVG提取器选最大填充path为主体、以小填充path作为结口装饰，取装饰附近的主体轮廓点及外法向作为气嘴基点和方向，见[SVGOutline.swift:174-225](../../../../../Sources/balloonc/SVGOutline.swift#L174-L225)。这两份SVG都有结口装饰，所以[balloonc的合成入口:167-185](../../../../../Sources/balloonc/main.swift#L167-L185)调用`NozzleSynthesis.insertNeck`。它以`rootWidth`在原tip附近删除点并插入`rootA,knotA,lipA,lipB,knotB,rootB`六个控制点，连接至两侧留下的原主体外轮廓，见[NozzleSynthesis.swift:35-90](../../../../../Sources/BalloonMeshKit/NozzleSynthesis.swift#L35-L90)。因此紧邻root的连接段同时受切口与重采样影响，不能把每一条保存边逐一说成原SVG的原边；更上游的渐缩外形仍由原主体path决定。

[Partitioner.swift:84-107](../../../../../Sources/BalloonMeshKit/Partitioner.swift#L84-L107)将合成后的外环按锚点重采样为96点，固定六点索引`[93,94,95,0,1,2]`。treble另有48点孔环，所以资产总点数144。`KeyframeGenerator.generate`的`standard = plan.positions`，[源码:387-391](../../../../../Sources/BalloonMeshKit/KeyframeGenerator.swift#L387-L391)直接证明标准态没有后续颈部过渡。`generateDeflated`会对颈根附近主体点作横向构造与松弛，[源码:91-155](../../../../../Sources/BalloonMeshKit/KeyframeGenerator.swift#L91-L155)；`generateMax`会对颈根带弯曲平滑，[源码:60-84](../../../../../Sources/BalloonMeshKit/KeyframeGenerator.swift#L60-L84)。这些改变其它关键帧，不是标准态长段的来源。

## 当前顶点与可调来源

两份资产的root均为`[93,2]`，knot为`[94,1]`，lip为`[95,0]`；root上方第一对主体边为`[92,93]`与`[2,3]`。资产标准态中，round两侧从`[92,3]`到`[87,8]`的轴向入主体距离约为`3.6/4.5`至`43.8/44.1mm`；treble从`[92,3]`到`[87,8]`约为`14.7/17.0`至`44.1/47.7mm`。表中前一个数对应root索引递减侧，后一个对应索引递增侧；完整坐标见[静态索引](standard-neck-index.json)。这些数只展示可见渐缩跨过哪些保存顶点，不为任一形状指定「颈开始点」。六点root到lip的现成轴长只有round`4.245mm`、treble`7.207mm`，见[既有审查](../candidate-coupled-material-step/shared-cavity-inflation-cycle-2026-09-23/neck-semantics-audit/README.md)；不能用它代替root上方长段的长度。合成控制量也不等于重采样后六点的实测尺寸。

下表从标准态root两侧的连通外环逐边上溯，在相同轴向距离`s`处线性插值得到左右横向坐标与宽度，单位mm。横向坐标以root中点为0，外环索引递减侧为正、递增侧为负；宽度是两者之差。`s=0`不列横向截面，因为保存的root对相对nozzle轴略倾斜，其真实两点距离另列为round`11.531mm`、treble`7.994mm`。这张表是几何读数，不是材料肩距选择。

|s|round左|round右|round宽|treble左|treble右|treble宽|
|---:|---:|---:|---:|---:|---:|---:|
|1|5.074|-5.559|10.633|4.422|-3.889|8.311|
|5|4.015|-4.636|8.651|5.528|-4.995|10.523|
|10|4.994|-5.614|10.608|6.910|-6.377|13.287|
|15|5.973|-6.593|12.565|8.292|-7.759|16.051|
|20|6.951|-7.571|14.523|9.674|-9.665|19.339|
|25|7.930|-8.550|16.480|12.796|-11.907|24.703|
|30|8.908|-9.529|18.437|41.264|-35.040|76.304|
|35|9.887|-10.507|20.394|54.376|-49.224|103.600|
|40|12.338|-13.021|25.359|61.801|-59.576|121.377|
|44|17.863|-18.520|36.383|67.414|-65.666|133.080|

treble在`s=25`到`30mm`间已并入宽得多的下部团块，说明同一个固定肩距若不经过几何定义，可能把主体材料也圈进颈；这里不据表替用户定阈值或倍率。

|入口|对标准态长段的作用|当前值或边界|
|---|---|---|
|原SVG主体path、尺寸换算`metersPerPixel`|改变上游轮廓与整体米制尺寸；默认尺寸换算由主体面积给出。|当前资产的`sourceSVG`指向`round-ice-front.svg`、`treble-ice-front.svg`；见[balloonc:149-169](../../../../../Sources/balloonc/main.swift#L149-L169)。|
|合成`neckWidth`、`neckLength`、`nozzleDirection`、`nozzleKnotPosition`、`nozzleLipWidthRatio`、`nozzleKnotWidthRatio`|改变切口、六点剖面、锚点与root连接，因而可影响紧邻root的保存边；不能单独重新定义上游SVG渐缩的材料起点。|两形状现有[round覆盖](../../../../../balloon-assets/overrides/round.json)、[treble覆盖](../../../../../balloon-assets/overrides/treble.json)均设`neckWidth=0.0215m`；round设`neckLength=0.042m`，treble长度按装饰高度的默认生成规则。其余未覆盖项取[NeckSpec默认](../../../../../Sources/BalloonMeshKit/NozzleSynthesis.swift#L8-L32)，treble另设`nozzleKnotWidthRatio=0.3`。|
|外环重采样`vertexCount`、`curvatureBoost`、`anchorSpan`|可改变同一连续轮廓落在哪些离散顶点；不应作为材料边界的稳定来源。|当前外环均96点，见[Partitioner.swift:84-104](../../../../../Sources/BalloonMeshKit/Partitioner.swift#L84-L104)和[Resampler.swift:45-106](../../../../../Sources/BalloonMeshKit/Resampler.swift#L45-L106)。|
|三态生成选项|放气态颈根带、极限态平滑改变各自关键帧；`deflatedEllipseAxisRatio`只对满足条件的放气态生效。|不改变`standard`；见[KeyframeGenerator.swift:91-98](../../../../../Sources/BalloonMeshKit/KeyframeGenerator.swift#L91-L98)及[387-391](../../../../../Sources/BalloonMeshKit/KeyframeGenerator.swift#L387-L391)。|

现有资产只保存`nozzle`的root/knot/lip六点、腔和喉道顶点、三态及三角形连接，没有主体与可见颈交界或「颈开始点」标签。`chambers.c0.vertexIDs`同时包含root`[93,2]`与其上方`[92,3]`，所以腔边界也不能充当该交界。`nozzleTransitionLength`虽是现有[覆盖入口](../../../../../Sources/balloonc/main.swift#L27-L29)并写入生成期`plan.nozzle`，[源码:192-195](../../../../../Sources/balloonc/main.swift#L192-L195)，当前这两份`.balloonmesh`的`nozzle`字段没有保存它，2.x原型没有从它读取颈材料域；不能把它当成已经存在的长颈标签。

## 后续材料域的最小定义建议

当前两份资产可用一个有米单位、可编辑的`shoulderDistance`作为最小入口，但它必须定义在连接到root的两段外环上。以保存标准态root中点`R`和现有nozzle外向轴`a`建立入主体坐标`s(X)=(X-R)·(-a)`；从root左、右点分别沿外环向主体遍历，只在各自连通弧上取`s=L`的首个线段交点作为肩点。由两段root到肩点的边界弧、root对的连线和两肩点连线围成「上颈材料域」。任何轴向`s∈[0,L]`的全模型slab筛选都会误选远端附肢、孔附近或其它腔，不能替代这块连通区域。当前采样索引里，round两侧从root上溯至`[87,8]`的`s`分别到`43.764/44.086mm`，treble到`44.113/47.674mm`；这两段所列折线的`s`逐边递增，所以在各侧均有首次交点的共同区间至少延伸到约`43.764mm`及`44.113mm`。这只说明一个标量在这些已核对折线段上可操作，未替用户选定材料肩距，也未证明再往上的轮廓或未来SVG都满足单调性。

横向宽度必须在同一`s`截面求：从已连通的左、右颈弧各取与垂直于轴的截线相交的一点，宽度为两交点在轴法向上的距离；root宽单独取root两点的距离，当前标准态round为`11.531mm`、treble为`7.994mm`。由于两形状root对相对现有轴略倾斜，root宽不能硬当作`s=0`截面宽。肩距`L`是轴向长度，左右轮廓弧长另记，不能混用。材料域可在后续决定是否延伸至现有六点中root到knot的近端段；knot到lip的末端卷边及跨knot的EA100约束保持独立，本次没有给材料值。

最小未来入口是沿用当前SVG提取与同目录逐形状`overrides`工作流，为每个形状提供`shoulderDistance`，生成器在原轮廓与重采样后保持上述连通弧及肩点对应，用户可调整这一长度。若某侧在选定距离前回折、多次穿过截线、撞上另一段或没有交点，一个标量不足以给出可信材料域；这是单标量定义的能力边界，不预先规定未来SVG导入必须人工逐形状标注，也不能用形状索引或远端附肢补齐失败截面。当前`Extracted`只输出外环、孔、气嘴基点和装饰尺寸，[源码:161-172](../../../../../Sources/balloonc/SVGOutline.swift#L161-L172)，`balloonmesh`也无肩点或上颈域字段；因此这是后续数据入口设计，不是现有资产可直接读取的材料参数。本次没有修改覆盖文件、资产格式或2.x适配器，不能从现有数据无歧义地判定round和treble的视觉肩点，更不能据此给EA或三角区自动改材料。
