# Q70尺寸核查：七形状deflated/normal/max三态测量

任务标识`shape-sizes-2026-09-25`，2026-09-25。worktree`.claude/worktrees/v2-round-neck-2026-09-25`，分支`claude/v2-round-neck-2026-09-25`，基点main`84be7d4`。依据需求方裁决Q57注、Q67、Q68、Q69、Q70（`docs/requirements-open-questions.md`）。本批只读`Resources/meshes/`与`data/investigations/rehaul-2026-09/behavior-prototype/ssf-q67-2026-09-25/assets/`两套资产，不改任何资产或生成器，只在本目录写入脚本、结果与图。

## 0 结论摘要

- 七个形状的normal（standard）态并非按「外接框最长边=12英寸（30.48cm）」缩放：外接框最长边从28.05cm（round的宽，round本身外接框高40.08cm）到43.10cm（bunny）不等，与12英寸相差13%到41%。
- 但七个形状normal态的**净面积等效直径**（`2·sqrt(净面积/π)`，扣除treble、donut的孔面积）全部落在30.50cm到30.60cm（12.01到12.05英寸）区间，跨形状差异小于0.4%，与资产`units`字段注释「standard keyframe scaled so the 12in round balloon has diameter 0.3048」完全吻合。即：七形状按同一净面积基准统一缩放，基准是round在12英寸时的净面积，不是任何形状的外接框最长边。外接框偏离12英寸的主要原因是（a）颈部伸出增加了纵向尺寸（round独有的高度多出约10cm即由此来），（b）各形状本身瘦长或分叉（bunny双耳、rabbit-cookie单耳、treble螺旋）导致外接框比等面积圆更狭长。
- round的normal态本体（不含气嘴6点）外接框为28.05cm（宽）×39.30cm（高），高宽比约1.40，接近水滴形而非正圆，与需求方2026-09-25「round现形状可能过于接近水滴形」的判断一致（详见2.1节与图`figures/round-normal-dims.png`）。
- 1.x资产（`Resources/meshes`）与SSF-Q67资产（`ssf-q67-2026-09-25/assets`）的normal（standard）态关键帧逐位相同（外接框、净面积、颈部读数全部一致），仅deflated与max两态不同，此前SSF-Q67批README已有此结论，本批用独立测量复核一致。
- 颈部与结口尺寸：见2.2节表2、表3；bunny、notes、treble、rabbit-cookie等复合形状的耳、音符头、横梁、尾卷等部位尺寸见2.3节表4，heart两瓣见表4。donut环外径、内孔径、环宽见表4。

## 1 方法

### 1.1 数据源与坐标

两套资产均为`schema: balloonmesh/1.1`的JSON，`keyframes.{deflated,standard,max}`给出每个顶点在局部坐标系下的`{x,y}`（单位米）。`loops`给出外环（`outer`）与孔环（`hole`，仅treble、donut有）的起止顶点区间；`nozzle.lips`、`nozzle.knot`、`nozzle.vertices`给出气嘴6顶点的角色；`throats`给出形状内部的收窄连接（bunny两处、rabbit-cookie一处，均连到耳朵；其余形状无`throats`，仅有`nozzle`一个收窄）。已核实两套资产同一形状的`vertexCount`、`loops`、`nozzle`、`throats`（除顶点坐标外的字段）逐项相同，仅关键帧坐标本身在deflated、max两态不同，standard态两套资产逐顶点坐标相同。

### 1.2 尺寸定义

- **外接框宽/高/最长边**：外环顶点（不含孔环）在局部坐标系下的轴对齐外接矩形；最长边取宽、高中的较大者。
- **净面积等效直径**：外环多边形面积减去孔环多边形面积（treble、donut）得净面积`A`，等效直径`=2·sqrt(A/π)`，即与该净面积相等的圆的直径。用于跨形状比较缩放基准（0.1节结论摘要）。
- **气嘴（颈部）与结口**：气嘴6顶点`{lipA,lipB,knotA,knotB,rootA,rootB}`（`nozzle.vertices`按`[root,knot,lip,lip,knot,root]`顺序排列，`nozzle.lips`、`nozzle.knot`各给一对）。「气嘴长」取唇中点到颈根中点的直线距离；「结口宽」取`nozzle.knot`两点距离（结口即打结收紧处，需求方文中的「结口保持小，不鼓」指此处）；「颈根宽」取气嘴与主体交界两点（`root`站）距离。这一组定义与官方6顶点范围一致，是当前资产「颈部」的最小范围。
- **扩展颈部读数（station1至station8）**：按任务指定口径，复用1.x`scripts/dev/neck_main.swift`的`neckGeometry`折线法：以`nozzle.lips`为唇中点，沿外环两侧对称顶点`(lipA-j, lipB+j)`取第`j`站中点，`j=1..8`（`j=1`即结口`knot`，`j=2`即颈根`root`，`j=3..8`延伸进入当前资产里本属主体的顶点），沿这些中点连成的折线累计弧长即「扩展颈部长度」，对应两站顶点距离即「扩展颈部宽度」。这一读数是为了呼应Q69「结口前全段都是颈部」的视觉判断，量出当前资产里颈部往上延伸多远仍读作变窄的颈，而非度量任何已定案的新颈部方案。**限制**：station8在notes、bunny、treble、rabbit-cookie等主体较宽或耳朵/音符头贴近气嘴的形状上，第8站的两个顶点已经落在主体或耳朵/音符头轮廓上（宽度100mm量级，远超气嘴本身，见表3），此时该读数量的是主体宽度而非颈宽，只适合同形状跨态比较，不适合跨形状比较，也不代表这些形状「真实颈长」应该多少。round、heart、donut等主体在气嘴附近收得较窄的形状，station8读数仍大致在颈部范围内。
- **部位（耳、音符头、瓣、尾卷等）外接框**：
  - bunny两耳、rabbit-cookie一耳：用`throats`元数据给出的两段`sideRanges`并集（含收窄本身）作为该部位顶点区间，精确、无需目测。
  - heart两瓣：心形结口（`nozzle`区）与顶部凹点（顶点48，两侧对称）把外环分成两半，精确、索引固定，不依赖阈值。
  - notes（两音符头、横梁）、treble（尾卷）：这些形状没有`throats`元数据，用本目录`scripts/width_profile.py`沿外环逐顶点做「宽度剖面」（从每个顶点沿局部法线方向找对侧边界的最近交点，取该距离为该点的局部宽度），取局部宽度的尖锐极小值作为部位边界，人工核对宽度剖面数值与`figures/*_idx.png`索引图后确定顶点区间（`scripts/measure.py`的`PARTS`表）。**这是近似方法**：notes的两处尖锐收窄（宽度剖面降到约2.2至2.7cm，为周边宽度的1/5到1/8）明确对应两根「杆」的收口，但音符头与横梁之间没有同样尖锐的第二类收窄，只有较浅的局部极小（约9cm，为周边的60%到70%），本报告仍按这些浅极小把音符头2与横梁分开，标注为「近似」；treble的螺旋主体本身不含清晰收窄，仅尾卷与主体之间有一处尖锐收窄（宽度剖面降到约1.6至3cm），本报告只分离出尾卷，主环与杆不再细分（见1.3节限制）。
  - donut：环外径取外环外接框，内孔径取孔环外接框，环宽按`(外径-内径)/2`取近似（donut轮廓非正圆，实际环宽沿角度有起伏，此近似只给数量级）。
  - treble孔（谱号镂空）：孔环外接框，精确。

### 1.3 限制（如实说明，不外推为设计判断）

1. notes「横梁」与「音符头2」的边界、treble的「主环」与「杆」未作细分，均因为这些区域之间没有像bunny耳朵、rabbit-cookie耳朵那样的正式`throats`收窄，纯几何宽度剖面上也没有同等尖锐的极小值，本报告不强行给出无依据的数字。
2. 「扩展颈部读数」（station1至station8）为固定8站的折线口径，在颈部与主体过渡很短的形状上会读到主体宽度，已在1.2节注明，读数本身如实照录，不作跨形状比较结论。
3. 本报告只测量当前资产的既有几何，不对「真实产品应该多大」「颈部该怎么改」作判断，均为Q69等待批准的后续设计问题范围。

## 2 结果

### 2.1 七形状外接框与净面积等效直径（normal/standard态，两套资产此态完全相同）

|形状|外接框宽 cm(in)|外接框高 cm(in)|最长边 cm(in)|净面积等效直径 cm(in)|
|---|---|---|---|---|
|round|28.05(11.04)|40.08(15.78)|40.08(15.78)|30.60(12.05)|
|notes|36.59(14.41)|31.75(12.50)|36.59(14.41)|30.52(12.02)|
|bunny|27.02(10.64)|43.10(16.97)|43.10(16.97)|30.58(12.04)|
|heart|34.98(13.77)|32.41(12.76)|34.98(13.77)|30.58(12.04)|
|treble|33.64(13.24)|42.52(16.74)|42.52(16.74)|30.52(12.02)|
|rabbit-cookie|41.84(16.47)|34.28(13.50)|41.84(16.47)|30.50(12.01)|
|donut|32.57(12.82)|33.93(13.36)|33.93(13.36)|30.58(12.04)|

round的本体（去掉气嘴6顶点后的外环子集）外接框为28.05cm(11.04in)宽×39.30cm(15.47in)高，高宽比1.40；notes、heart、donut的外接框宽高比接近1（1.10到1.15），bunny、treble、rabbit-cookie因单/双耳或螺旋伸展而宽高比在1.22到1.60之间。

### 2.2 颈部与结口

表2：官方气嘴（6顶点）与结口，三态、两套资产（mm）：

|形状|资产|态|气嘴长(唇中点到颈根中点) mm|结口宽(knot) mm|颈根宽(root) mm|
|---|---|---|---|---|---|
|round|1.x|放气|4.18|17.90|11.35|
|round|1.x|标准/normal|4.25|18.19|11.53|
|round|1.x|max|9.51|23.27|18.67|
|round|SSF-Q67|放气|4.16|17.82|11.27|
|round|SSF-Q67|标准/normal|4.25|18.19|11.53|
|round|SSF-Q67|max|5.63|24.13|15.39|
|notes|1.x|放气|5.41|15.35|8.43|
|notes|1.x|标准/normal|5.56|15.78|8.66|
|notes|1.x|max|11.12|19.94|13.35|
|notes|SSF-Q67|放气|5.45|15.46|8.38|
|notes|SSF-Q67|标准/normal|5.56|15.78|8.66|
|notes|SSF-Q67|max|7.39|20.93|11.81|
|bunny|1.x|放气|8.26|15.22|10.20|
|bunny|1.x|标准/normal|8.48|15.63|10.47|
|bunny|1.x|max|14.58|21.32|17.25|
|bunny|SSF-Q67|放气|8.30|15.32|10.05|
|bunny|SSF-Q67|标准/normal|8.48|15.63|10.47|
|bunny|SSF-Q67|max|11.27|20.74|14.52|
|heart|1.x|放气|4.27|17.37|9.77|
|heart|1.x|标准/normal|4.34|17.64|9.92|
|heart|1.x|max|10.12|20.55|16.15|
|heart|SSF-Q67|放气|4.25|17.29|9.70|
|heart|SSF-Q67|标准/normal|4.34|17.64|9.92|
|heart|SSF-Q67|max|5.75|23.41|13.24|
|treble|1.x|放气|7.00|13.43|7.77|
|treble|1.x|标准/normal|7.21|13.82|7.99|
|treble|1.x|max|13.09|20.75|12.91|
|treble|SSF-Q67|放气|7.05|13.55|7.63|
|treble|SSF-Q67|标准/normal|7.21|13.82|7.99|
|treble|SSF-Q67|max|9.60|18.34|11.19|
|rabbit-cookie|1.x|放气|3.16|16.97|8.07|
|rabbit-cookie|1.x|标准/normal|3.20|17.17|8.16|
|rabbit-cookie|1.x|max|4.17|18.01|9.09|
|rabbit-cookie|SSF-Q67|放气|3.14|16.82|7.97|
|rabbit-cookie|SSF-Q67|标准/normal|3.20|17.17|8.16|
|rabbit-cookie|SSF-Q67|max|4.24|22.78|10.90|
|donut|1.x|放气|4.29|18.09|12.22|
|donut|1.x|标准/normal|4.37|18.44|12.45|
|donut|1.x|max|9.51|21.45|17.57|
|donut|SSF-Q67|放气|4.29|18.07|12.19|
|donut|SSF-Q67|标准/normal|4.37|18.44|12.45|
|donut|SSF-Q67|max|5.87|24.46|16.32|

表3：扩展颈部读数（station1至station8累计弧长与对应宽度，见1.2节限制），normal与max两态、两套资产（mm）：

|形状|资产|态|station8累计弧长 mm|station8宽度 mm|
|---|---|---|---|---|
|round|1.x|normal|48.49|36.23|
|round|1.x|max|67.69|48.07|
|round|SSF-Q67|normal|48.49|36.23|
|round|SSF-Q67|max|121.03|93.16|
|notes|1.x|normal|56.58|128.74|
|notes|1.x|max|78.55|169.13|
|notes|SSF-Q67|normal|56.58|128.74|
|notes|SSF-Q67|max|123.19|173.52|
|bunny|1.x|normal|63.40|119.76|
|bunny|1.x|max|86.62|157.26|
|bunny|SSF-Q67|normal|63.40|119.76|
|bunny|SSF-Q67|max|151.15|177.96|
|heart|1.x|normal|54.75|61.40|
|heart|1.x|max|76.12|80.67|
|heart|SSF-Q67|normal|54.75|61.40|
|heart|SSF-Q67|max|135.30|114.22|
|treble|1.x|normal|53.94|138.88|
|treble|1.x|max|73.88|182.41|
|treble|SSF-Q67|normal|53.94|138.88|
|treble|SSF-Q67|max|121.46|189.02|
|rabbit-cookie|1.x|normal|31.29|133.13|
|rabbit-cookie|1.x|max|40.90|174.85|
|rabbit-cookie|SSF-Q67|normal|31.29|133.13|
|rabbit-cookie|SSF-Q67|max|73.65|211.78|
|donut|1.x|normal|37.39|59.24|
|donut|1.x|max|52.40|77.85|
|donut|SSF-Q67|normal|37.39|59.24|
|donut|SSF-Q67|max|90.88|128.17|

读法提示：round在SSF-Q67资产上max态station8累计弧长为121.03mm（1.x同口径为67.69mm），是round在需求方Q69「初步预期round max颈长17cm」讨论中的对照读数之一，但两者口径不同（本表是station1至station8固定8站的折线弧长，不是Q69讨论或SSF-Q67批README里「269口径root到肩」的口径），不能直接相加或替换，只作为当前资产状态的独立记录。

### 2.3 部位尺寸（normal/standard态，两套资产此态相同）

表4：

|形状|部位|宽 cm(in)|高 cm(in)|识别方法|
|---|---|---|---|---|
|bunny|耳1|8.56(3.37)|15.43(6.08)|throats元数据（精确，t0/t1）|
|bunny|耳2|8.55(3.37)|13.81(5.44)|throats元数据（精确，t0/t1）|
|rabbit-cookie|耳|14.39(5.66)|15.10(5.95)|throats元数据（精确，t0）|
|heart|右瓣|17.62(6.94)|31.95(12.58)|结口与顶部凹点对称切分（精确，索引固定）|
|heart|左瓣|17.36(6.83)|31.95(12.58)|结口与顶部凹点对称切分（精确，索引固定）|
|notes|音符头1|17.06(6.72)|20.30(7.99)|width_profile.py宽度剖面局部极小值（近似）|
|notes|豁口（过渡，近似）|10.32(4.06)|10.37(4.08)|width_profile.py宽度剖面局部极小值（近似）|
|notes|音符头2|17.15(6.75)|13.10(5.16)|width_profile.py宽度剖面局部极小值（近似）|
|notes|横梁|27.38(10.78)|13.74(5.41)|width_profile.py宽度剖面局部极小值（近似）|
|treble|尾卷|6.12(2.41)|12.26(4.82)|width_profile.py宽度剖面局部极小值（近似）|
|donut|环外径|32.57(12.82)|33.93(13.36)|outer loop外接框（精确）|
|donut|环内孔径|8.02(3.16)|8.14(3.20)|hole loop外接框（精确）|
|donut|环宽（半径差，近圆近似）|12.90(5.08)|不适用|(外径-内径)/2（近似，donut非正圆）|
|treble|孔（谱号镂空）|4.54(1.79)|2.34(0.92)|hole loop外接框（精确）|

bunny、rabbit-cookie没有独立的「身体」与「头」两段：这两个资产的主体（去掉耳朵后的剩余轮廓）是单一连续凸包（无`throats`分隔身体与头），本报告因此把这部分合并报告为「主体（含头，无独立分界）」，其外接框即2.1节表1的外接框宽高减去耳朵伸出的部分，未单列新数字（可从`results/measurements.json`按顶点区间自行核算，见3节）。

### 2.4 资产内嵌的尺寸来源注释与元数据

七个`.balloonmesh`文件的`units`字段逐字相同：`meters, standard keyframe scaled so the 12in round balloon has diameter 0.3048`，即所有形状共用同一句注释，指向以「12英寸round」为缩放基准，与0.1节的净面积等效直径结论互相印证。`sourceSVG`字段各指向`balloon-assets/<shape>-ice-front.svg`（如`round-ice-front.svg`），核对后这些SVG是渲染用前视装饰图（含高光渐变路径，`viewBox`1000×1400），路径顶点数与`.balloonmesh`的96（或144）顶点不一致，文件内没有其它尺寸相关的路径或注释，`sourceSHA256`字段的值形如`bytes=1427...`，是源SVG文件的字节数标注而非真正的SHA256摘要，不含尺寸信息。`lambdaMax`七形状相同（5.8057，对应Q68统一极限拉伸分数0.995下的`λ_std`导出值），`chambers[].lambdaStd`、`throats[].lambdaStd`（气嘴1.15、其余收窄或主体腔4.354285714285713）七形状也相同，均为拉伸比参数，不是尺寸。未发现资产内有逐形状不同的尺寸注释。

## 3 图

- 七张单形状标注图`figures/<shape>-normal-dims.png`（round、notes、bunny、heart、treble、rabbit-cookie、donut）：normal态轮廓、外接框宽高标注、结口位置与宽度、已识别部位的虚线框与宽高标注、有孔形状另标孔的宽高。数据源1.x（`Resources/meshes`），因normal态与SSF-Q67资产相同，两套资产共用同一张图。
- 总览图`figures/overview-7-shapes.png`：七形状normal态同比例并排（坐标轴范围一致，未各自缩放），并在round子图旁附30cm比例尺。
- 索引核对图（生成于本次分析过程，供复核部位识别用，未在正文引用）：`figures/<shape>_idx.png`（另存于本目录`figures/`，含每个顶点每隔3个的索引标号，用于核对`scripts/measure.py`里`PARTS`表的顶点区间）。

## 4 复现

```
cd data/investigations/rehaul-2026-09/behavior-prototype/shape-sizes-2026-09-25
python3 scripts/measure.py > results/measurements.json   # 数值测量，约2秒，只读两套.balloonmesh
python3 scripts/gen_figures.py                           # 生成7张标注图与总览图，约10秒，需matplotlib
python3 scripts/gen_index_figures.py                     # 生成7张顶点索引核对图，约5秒
```

`scripts/width_profile.py`是`scripts/measure.py`里`PARTS`表顶点区间的推导工具（独立可运行，`python3 scripts/width_profile.py <shape>`打印该形状outer loop逐顶点的宽度剖面），用于1.3节所述的近似部位识别，不参与最终数值计算（`measure.py`里的`PARTS`区间是人工核对`width_profile.py`输出后写死的常量）。两脚本都只读仓库内既有`.balloonmesh`文件，不修改任何资产。运行环境额外安装了`scipy`、`shapely`（`pip3 install scipy shapely`，用于`width_profile.py`的射线求交，均为只读分析依赖，未写入仓库任何依赖声明文件）。

## 5 文件

- `scripts/measure.py`：主测量脚本，输出`results/measurements.json`。
- `scripts/width_profile.py`：宽度剖面工具，用于推导复合形状的部位顶点区间（人工核对后写入`measure.py`的`PARTS`常量）。
- `scripts/gen_figures.py`：生成`figures/`下全部图。
- `results/measurements.json`：两套资产、七形状、三态的完整测量结果（外接框、孔外接框、净面积、等效直径、颈部/结口/扩展颈部读数、已识别部位外接框）。
- `figures/`：七张单形状标注图、一张总览图、七张索引核对图。

## 6 供需求方定缩放比例的七形状同比例总图（normal态与max态，2026-09-25追加）

任务标识`shape-sizes-2026-09-25`附加批，worktree`.claude/worktrees/v2-round-neck2-2026-09-25`，分支`claude/v2-round-neck2-2026-09-25`，基点main`fd158f2`。只新增`figures-v2/`与`scripts/gen_overview_v2.py`，未改本目录已有文件，未改共享脚本、Kernel、World、Sources、Tests与Resources。

需求方要求出一张七形状（round、notes、bunny、heart、treble、rabbit-cookie、donut）normal态同比例总图，统一比例尺与5cm网格，用尺寸线（非互相重叠方框）标注整体宽高与主要部位，单位cm（括注英寸），另出同样的max态总图，以及30cm与12英寸比例尺各一条；据此由需求方给出各形状的整体缩放比例结论。已产出两张图：

- `figures-v2/overview-7-shapes-normal-v2.png`：七形状normal（standard）态，数据源legacy `Resources/meshes`（与SSF-Q67资产此态逐顶点相同，见2.1节）。
- `figures-v2/overview-7-shapes-max-v2.png`：七形状max态，数据源SSF-Q67 2026-09-25资产（`ssf-q67-2026-09-25/assets`，Q68统一0.995极限拉伸分数）。**这不是round颈部的最终形态**：round的max候选另在本轮round颈部批次核查（`round-neck-2026-09-25/`，需求方Q72已选定以B0-L17整体形态为基准），SSF-Q67资产的round max仍是Q69之前「结口前分颈身/导管」的旧候选，图中round部分的颈部读数、球身高宽仅供比例参考，不代表round颈部定案后的实际形态；其余六形状目前也还没有对应round的颈部改版，max图对六形状同样只反映当前SSF-Q67资产状态。

两图均为单一坐标系（非分离子图），七形状左右并排、颈部/结口顶端对齐，5cm网格与30cm、12英寸比例尺横跨整张图，故图内任意两处的cm标注可直接用网格或比例尺目视核对，不依赖各形状单独的坐标轴。每形状标注：

- 整体外接框宽（下方水平尺寸线）、高（右侧垂直尺寸线）。
- round另标：球身宽高（虚线框，按外环顶点去掉`nozzle.vertices`六点后的外接框，口径同2.1节「round本体」）、颈部延伸长度（station1至station8累计弧长，标「约」，口径同2.2节表3的扩展颈部读数，供需求方参考量级，不是Q69/Q72颈部方案的正式长度）。
- notes：音符头1、音符头2、横梁、豁口（豁口与横梁边界为宽度剖面近似识别，标「约」，同1.3节限制）。
- bunny、rabbit-cookie：耳（`throats`元数据精确区间）；两形状主体与头无独立分界（单一连续凸包），图中未单列身体/头的尺寸线，仅整体外接框宽高覆盖此范围（同README正文「bunny、rabbit-cookie没有独立的身体与头两段」的说明）。
- heart：左瓣、右瓣（结口与顶部凹点对称切分，精确）、总宽。
- treble：尾卷（精确）；主环与杆未细分（同1.3节限制），图中不单列，仅整体宽高覆盖。
- donut：外径（整体外接框）、内孔径、环宽（半径差近似，标「约」）。

标「约」的数字与README正文1.3节的近似方法一一对应，未新增未经说明的近似口径。复现：

```
cd data/investigations/rehaul-2026-09/behavior-prototype/shape-sizes-2026-09-25
python3 scripts/gen_overview_v2.py   # 只读legacy与ssf-q67-2026-09-25两套.balloonmesh，写入figures-v2/，约5秒
```
