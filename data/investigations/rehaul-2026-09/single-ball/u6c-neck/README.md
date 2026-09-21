# 轨U6c：颈材料的参考尺寸固定、结口分离与虚功标定

任务来源：`docs/handoff/fable-single-ball-batch-2026-09-19.md`第十一节「十一之补二」的U6c，
直接依据是`docs/handoff/astra-single-ball-response-2026-09-20.md`**第四节**
（颈部鼓起的定案与虚功标定公式）与需求方2026-09-20上午的补充
（「颈部鼓起」必须同时可见地伸长与变宽）。
上一轨读数在`../u6a-convergence-tolerance/README.md`，几何与标定口径在`../u3a-hoop/README.md`的U3d节。
本目录只放本轨的命令与原始输出，不复述任务包。

## 机器、构建与提交

|项|值|
|---|---|
|机器|Apple M5、10核；macOS26.5.1|
|工具链|Apple Swift6.3.3（swiftlang-6.3.3.1.3）、target arm64-apple-macosx26.0|
|worktree|`/private/tmp/balloon-u3/neck`，分支`claude/unified-neck`|
|起点|`494ba77`（轨U6a末，集成分支`claude/unified-integration`的tip）|
|构建|`swift build --scratch-path .build-agent-u6c`；探针用`amalgamate.py`合并单文件后`swiftc -O`|
|负载|**非空载**。取数时`uptime`的`load average`在10.8到14.0之间（机器上另有一个agent在跑）。同一列内可比，绝对墙钟不能跨机比，也不能当成性能结论|

```bash
cd /private/tmp/balloon-u3/neck
D=data/investigations/rehaul-2026-09/single-ball/u6c-neck

# 探针（本轨新建，独立于`scripts/dev/unified_main.swift`，避免与轨U6b冲突）
python3 scripts/dev/amalgamate.py --harness scripts/dev/unified_neck_main.swift -o <tmp>/neck.swift
swiftc -O <tmp>/neck.swift -o <tmp>/neckbin

<tmp>/neckbin --mode facts                                  > $D/calibration/facts.json
<tmp>/neckbin --mode calibrate --shape round,treble --bands 0 --lamstd 1.15 \
                                                            > $D/calibration/calibrate-lamstd1.15.json
<tmp>/neckbin --mode calibrate --shape round,treble --bands 0 --lamstd 1.0 \
                                                            > $D/calibration/calibrate-lamstd1.0.json
<tmp>/neckbin --mode static --shape round,treble --s 1 --lamstd 1.15 \
                                                            > $D/calibration/static-s1-lamstd1.15.json
<tmp>/neckbin --mode static --shape round,treble --s 1 --lamstd 1.0 \
                                                            > $D/calibration/static-s1-lamstd1.0.json

# 充气轨迹（产品driver，`.convergedOnly`、`maxOuter = 64`）
<tmp>/neckbin --mode trajectory --shape round --s 1 --solver legacy  --out $D/trajectory
<tmp>/neckbin --mode trajectory --shape round --s 1 --solver unified --out $D/trajectory
python3 $D/plot_contours.py $D/trajectory round $D/trajectory

# 测试（只跑本轨相关的三套）
swift test --scratch-path .build-agent-u6c --filter UnifiedNeckCalibrationTests
swift test --scratch-path .build-agent-u6c --filter UnifiedEnergyTests
swift test --scratch-path .build-agent-u6c --filter UnifiedGeometricStiffnessTests

# legacy三件门禁（改了能量文件，按纪律跑一次；命令与U5、U6a的README同）
python3 scripts/dev/amalgamate.py -o <tmp>/amalgam.swift && swiftc -O <tmp>/amalgam.swift -o <tmp>/harness
<tmp>/harness A B C D E --time > <tmp>/swift-reference-run.json
python3 scripts/dev/compare_reference.py <tmp>/swift-reference-run.json -o <tmp>/p1-reference-comparison.md
python3 scripts/dev/amalgamate.py --harness scripts/dev/press_main.swift -o <tmp>/press.swift
swiftc -O <tmp>/press.swift -o <tmp>/press && <tmp>/press --quasi --grab 5
python3 scripts/dev/amalgamate.py --harness scripts/dev/deflated_idle_main.swift -o <tmp>/idle.swift
swiftc -O <tmp>/idle.swift -o <tmp>/idlebin && <tmp>/idlebin --shape treble --case baseline
```

## 0. 一句话结论

**没有正的稳定厚度系数`s`。** 在Astra第四节规定的目标姿态（max关键帧）上，虚功方程的分母
（`grad(U_scaled at s=1)·d`，也就是颈材料在整个`s`量程上能出的**全部**力）只有4.17 N（round）
与3.68 N（treble），而分子里要它平衡的量是−3219 N与−319 N，八成以上来自**主体的形态能量**
压在颈根上。按公式解出来的`s`是`−774`与`−86.9`（主体松弛后的口径），不是可用的材料参数，
按纪律不硬凑。

两只球的形态结论**不一样**，这是本轨最要紧的一条：

|形状|`s = 1`、准静态松弛、normal→max|颈长|颈根宽|唇宽|判定|
|---|---|---|---|---|---|
|**treble**|6.440 → 8.265 mm；8.875 → 11.895 mm；12.658 → 15.971 mm|**+28.3%**|**+34.0%**|+26.2%|方向两条都对、max都最大；幅度只有资产目标（+82%/+62%）的三分之一到一半，**唇宽却鼓了26%**（资产只涨5%），唇宽不受控|
|**round**|3.261 → 18.600 mm；7.993 → **1.598** mm；10.320 → 12.536 mm|+470%|**−80.0%**|+21.5%|**判红**：颈被拉成细长条，颈根不但没鼓反而塌掉八成|

round的成因是环向机制本身：`UnifiedRevolutionGeometry`给气嘴簇做的是**相似**拟合，
颈的「环向半径」量的是顶点到拟合中轴点的距离；颈一被拉长这个距离就变大
（实测max帧上气嘴簇拟合尺度0.509、颈长5.7倍、颈根站点半径13.10 mm、`lambda_h`4.555，
而同一时刻颈根宽只有1.598 mm）。于是环向能量把**伸长**当成变宽来罚，
**真正的变窄它读不到**。厚度系数`s`乘的正是这一项，所以它无法在「颈长」与「颈根宽」之间做交换。
这是模型级问题，第6节按Astra的升级口径给出分项、压力曲线与两个候选的失败方式。

## 1. 改了什么

|文件|改动|
|---|---|
|`Sources/BalloonCore/UnifiedHoopEnergy.swift`|`UnifiedRevolutionGeometry`新增`neckThicknessScale`与`nozzleLambdaStd`两个构造参数，新增第2.5步：固定气嘴参考尺寸（`restEdgeLength`、`calibrationLambdaStd`）、算逐边与逐顶点材料系数（`edgeMaterialScale`、`vertexMaterialScale`）、标结口归属（`isNeckEdge`、`isNeckVertex`）；站点构造改用这份参考与系数|
|`Sources/BalloonCore/UnifiedMaterialEnergy.swift`|边的`l0`与`scale`改读`geometry.restEdgeLength[e]`与`geometry.edgeMaterialScale[e]`（原来直接读`balloon.restEdgeLengths[e]`与`options.tensionScale · region.thicknessScale`）|
|`Sources/BalloonCore/UnifiedShapeEnergy.swift`|`init`新增可选`vertexScales:`。给了就把逐区域的材料系数挪到逐顶点，形态派生刚度因此与颈的轴向、环向共用同一个`s`；nil时整条走原路径|
|`Sources/BalloonCore/UnifiedWorldDriver.swift`|新增`neckThicknessScale`旋钮（默认1）；自相似标定改传`geometry.calibrationLambdaStd`；形态能量的`referenceLambdas`**显式**改回legacy的`Region.lambdaStd`并写明理由；形态能量传`vertexScales`|
|`Tests/BalloonCoreTests/UnifiedNeckCalibrationTests.swift`|**新建**，7个用例（第7节）|
|`Tests/BalloonCoreTests/UnifiedEnergyTests.swift`|`testHoopStationsPairOnStandardKeyframe`里的参考拉伸比改读`geometry.calibrationLambdaStd`。**判据本身没变**（「标准帧上`lambda_h`恰等于该区的静息参考」），变的是「该区的静息参考」这件事本身——那正是本轨被要求改的东西|
|`scripts/dev/unified_neck_main.swift`|**新建**探针，三个mode：`facts`、`calibrate`、`static`、`trajectory`|
|`data/.../u6c-neck/plot_contours.py`|**新建**画图脚本（matplotlib）|

没有改`UnifiedSolver.swift`、`UnifiedLinearSolve.swift`、`UnifiedGasEnergy.swift`、
`SoftBalloon.swift`、`PhysicsWorld.swift`、`GasNetwork.swift`、`Region.swift`与任何legacy路径，
也没有改`scripts/dev/unified_main.swift`（轨U6b在用）。

### 1.1 参考尺寸固定：固定了哪四个量

legacy这条链是（本轨实测逐环节核对过）：
`MeshInstantiation.makeRegions`给气嘴设`derivesLambdaStdFromThickness = true`、
`thicknessScale = 1.0`、`edgeThicknessFactors`（由`tipThickening`默认`[2.0, 4.0]`写入）→
`GasNetwork.init`按**邻腔标准压差**调`Region.lambdaAtStandardPressure`反推气嘴`lambdaStd` →
`SoftBalloon.resetLambdaStd`把气嘴膜边的`restEdgeLengths`改写成「标准几何 / 那个反推值」，
区域`deflatedArea`、`perimeter0`与乳胶质量分布跟着改。

这次反推**只在构造时发生一次**，unified每子步重建能量项时并不会再刷新它，
所以「关掉后续刷新」消除不了它——要消除只能**不读它的结果**。现在unified不读了，
气嘴区的四个参考量一律由资产标准几何（`balloon.restPositions`）与固定常量
`UnifiedRevolutionGeometry.nozzleLambdaStd`定：

1. 逐边静息长度 `restEdgeLength[e] = |rest_e − rest_next| / nozzleLambdaStd`；
2. 站点静息环向半径 `restRadius[i] = standardRadius[i] / nozzleLambdaStd`；
3. 站点静息弧长份额 `arcShare = (restEdgeLength[prev] + restEdgeLength[i]) / 2`；
4. 自相似标定（`UnifiedRevolutionCalibration.scalingWork`、`standardNRT`、`referenceScale`）
   用的逐区域参考拉伸比 `calibrationLambdaStd[nozzle] = nozzleLambdaStd`。

非气嘴区的这四个量**逐位**等于改动前（用例`testNonNozzleReferenceMatchesLegacyExactly`守）。
常量默认取`assetNozzleLambdaStd = 1.15`，也就是七份`.balloonmesh`里`throats[isNozzle].lambdaStd`
自己声明的值（本轨逐份核对：bunny、donut、heart、notes、rabbit-cookie、round、treble全是1.15），
即`GasNetwork`覆盖它**之前**`Region`拿到的那一个。第6.3节把它与另一个候选1.0并列。

**一处不跟着改的地方，理由要写明**：形态能量的`referenceLambdas`仍配legacy的`Region.lambdaStd`。
它在`UnifiedShapeEnergy`里只经`A_ref = region.deflatedArea · lambda_ref²`使用，
而`deflatedArea`是legacy按同一个`lambdaStd`定的；只换分子不换分母会把气嘴区的形态目标面积
悄悄乘上`(1.15 / 1.016)² = 1.28`倍。本轨中途踩过这个坑：先按「一份参考用到底」改过去，
颈根附近主体跨度的形态梯度从1481 N变成3188 N（round、max关键帧、`band0`），
才发现是自己引入的扰动，已改回并在代码里写明。

### 1.2 结口与可充气颈怎么分

不新增资产格式，全部落在已有的`Region.edgeThicknessFactors`上（资产实际默认
`thicknessScale = 1.0`、`tipThickening = [2.0, 4.0]`，不取过时注释里的2.5）：

|资产量|round与treble的实测值|
|---|---|
|气嘴顶点表|`[93, 94, 95, 0, 1, 2]`，`rootA = 93`、`rootB = 2`|
|唇|`lips = [95, 0]`|
|结|`knot = [94, 1]`|
|`edgeThicknessFactors`|`{94: 2.0, 95: 4.0, 0: 2.0}`，即「结→唇」两条取2、「唇→唇」取4|

- **可充气颈**：气嘴区里厚度因子不大于1的边（`93→94`与`1→2`，各一条颈壁）
  与逐边因子取min后不大于1的站点（`93`、`94`、`1`、`2`）。它们的轴向、环向与形态派生刚度
  一律乘同一个`s`。
- **结口**：`tipThickening`覆盖到的三条边（`94→95`、`95→0`、`0→1`）与唇口两个站点（`95`、`0`，
  因子取min后是2）。它们的**绝对**材料系数不动：边仍是`tensionScale · thicknessScale`
  （材料边从U1起就没乘过逐边因子，「保持当前绝对系数」指的就是保持这个现状，
  不借减薄之机把它补进去），站点仍是`tensionScale · thicknessScale · 因子`。

「仅降低区域厚度而保留相对倍率会把结口的绝对厚度一起降低」这条被Astra明令禁止的做法，
在这里由用例`testThicknessScaleOnlyTouchesInflatableNeck`挡住：`s`从1改到0.25时，
颈的系数乘0.25、其余顶点与边的系数**逐位不动**。

另记（实测，不是推测）：产品路径上结口还有第二道约束——`SoftBalloon.projectKnot`在driver之后
照常执行，把两个结顶点钉到颈根宽的固定比例上（round 1.4196、treble 1.5563）；
唇端那条`projectNozzleTip`的`tipWidthRatio`是**0**，也就是不执行，所以唇宽在产品里
没有被投影约束管，是自由的。本轨把唇宽单列一列就是为了看它。

### 1.3 形态派生刚度：接口接上了，但在当前资产上数值无作用

`vertexScales`把形态能量的材料系数挪到逐顶点之后，颈的形态派生刚度确实与轴向、环向共用同一个`s`。
但**实测**：气嘴在七份资产里都是`throat`，而`UnifiedShapeEnergy`对喉道的`tensionFactor`与
`floorFactor`本来就直接`continue`成0，颈根两个顶点又在「取两侧较弱一侧」的min里被0拉平，
所以颈上的形态刚度改前改后都是0，`s`乘在0上。
用例`testShapeVertexScalesKeepBodyStiffnessUnchanged`把这件事钉成接口防线：
传`vertexScales`与不传，主体跨度的刚度逐位相同；把颈系数缩到0.2，主体跨度的刚度仍逐位不动。

## 2. 关键帧上的目标：颈要同时伸长与变宽

`--mode facts`的读数（mm，口径照抄`scripts/dev/neck_main.swift`的`neckGeometry`：
沿颈自己的中线量，对整只球的平移、转动与颈自身倾倒免疫）：

|形状|帧|颈长|颈根宽|唇宽|结宽|
|---|---|---:|---:|---:|---:|
|round|deflated|4.177|11.347|11.147|17.898|
|round|**normal**|4.245|11.531|11.327|18.188|
|round|**max**|9.507|18.674|11.901|23.267|
|round|normal→max|**+124.0%**|**+61.9%**|+5.1%|+27.9%|
|treble|deflated|7.002|7.766|11.919|13.430|
|treble|**normal**|7.207|7.994|12.268|13.824|
|treble|**max**|13.088|12.914|12.884|20.747|
|treble|normal→max|**+81.6%**|**+61.6%**|+5.0%|+50.1%|

需求方定案的两条正向读数（颈长与颈根宽都要可见上升）在资产里本来就是这样的，
而唇宽只涨5%——「唇宽不应明显鼓起」这条与资产一致。

方向`d`（normal到max，扣掉颈轴整体平移与转动，只在气嘴6个顶点上非零，单位化）：

|形状|轴向份额|横向份额|
|---|---:|---:|
|round|0.8716|0.4903|
|treble|0.9004|0.4352|

伸长是主分量、变宽是次分量，两者都在，符合需求方补充的口径。

## 3. 虚功标定：分项表与结论

公式按Astra第四节原样：

```text
0 = s·grad(U_scaled at s=1)·d + grad(U_other)·d − Δp·grad(V_cap)·d
s = [Δp·grad(V_cap)·d − grad(U_other)·d] / [grad(U_scaled at s=1)·d]
```

实现要点（都在`unified_neck_main.swift`的`neckCalibrateCase`里）：

- `x*`取max关键帧，气量取`GasNetwork`自己的`maxMolesPerChamber`。
- `Δp`是**新模型在`x*`处的实际表压**（`UnifiedGasEnergy.state(x).overpressure = nRT/V − p_env`），
  不是legacy的假想平衡膜压。
- `U_other`不含气体项。`U_scaled(1)`用「同一份参考下装配`s = 0`与`s = 1`两套再相减」取，
  合法性由用例`testEnergyIsLinearInNeckThickness`守（材料与环向能量对`s`严格线性）。
- `s`参与`n_std'`与参考刚度的构造，所以做**自洽迭代**：用当前`s`重建全部项 → 解出新`s` → 再重建。
  实测两轮就到不动点（第三轮与第二轮逐位相同）。
- 另跑一档`relaxed`：把气嘴6个顶点钉住、其余顶点做准静态松弛，再在那个`x*`上取分项。
  理由是虚功公式的前提是「`x*`除了颈以外都在模型自己的平衡上」，直接拿关键帧当`x*`时主体本身
  离平衡很远（下表的`globalResidual`）。

### 3.1 分项表（`nozzleLambdaStd = 1.15`，`d`只支撑在气嘴6顶点上，自洽迭代到不动点）

单位N（`d`单位化，所以这些是沿`d`的广义力）。

|形状|x\*|Δp (Pa)|`Δp·grad(V)·d`|`grad(U_other)·d`|其中材料|其中环向|其中形态|`grad(U_scaled@1)·d`|解出的`s`|x\*处全局残差最大分量|
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|
|round|max关键帧|114957|34.88|3705.3|515.02|2.506|3187.8|**4.1725**|**−879.7**|1.695e+04|
|round|主体松弛后|113217|27.91|3247.3|497.12|3.379|2746.8|**4.1595**|**−774.0**|2.415e+03|
|treble|max关键帧|56082|16.33|1671.5|0.818|2.188|1668.5|**3.6774**|**−450.1**|1.154e+04|
|treble|主体松弛后|51930|6.136|325.58|−8.667|1.917|332.33|**3.6759**|**−86.9**|3.913e+02|

同一张表在`nozzleLambdaStd = 1.0`下（候选B，第6.2节），分母略小、结论不变：
round主体松弛后`s = −882.6`（分母3.6474）、treble `s = −99.07`（分母3.2206），
分子的三个分项逐位在同一量级上（形态2747与332.33一字未变，材料496.98与−8.818）。

**怎么读这张表**：

1. 分母`grad(U_scaled@1)·d`只有4.17 N（round）与3.68 N（treble）。
   这是颈材料在整个`s`量程上能提供的**全部**力。
2. 分子里要它平衡的是`27.9 − 3247 = −3219 N`（round）与`6.1 − 325.6 = −319 N`（treble）。
   差两到三个数量级，任何正`s`都够不到。
3. `grad(U_other)·d`的85%（round）到102%（treble）是**形态能量**（2747 N与332 N），
   round另有15%是**主体在颈根的膜边材料**（497 N），环向两例都只有2到3 N。
   也就是说，把颈的max形状顶回去的不是颈自己的材料，是主体。
4. 形态能量为什么这么大：极限气量下一维参考拉伸比`lambda_ref = 5.797`（实测），
   已经贴着材料硬化截断点`5.8029`，`F_tension = 2·T(lambda_ref)·D`因此是天文数字，
   `kappa = perScale·4F/L`跟着爆炸。颈根两个顶点是主体跨度的**弦端点**，
   哪怕弦上只差一点点矢高，乘上这个`kappa`也是上千牛。
5. `x*`本身不是模型的平衡：max关键帧处全局残差最大分量1.7e+04 N，钉住颈把主体松弛完仍有2.4e+03 N
   （全部落在被钉的6个颈顶点上）。所以这不是「差一点就平衡」，是量级上的不匹配。

按Astra「若没有正的、稳定的厚度解，报告虚功各项与压力曲线，升级为模型问题」，本轨到此为止不硬凑。

## 4. 准静态松弛：颈在极限气量下伸长但颈根塌陷

`--mode static`对三个气量各做一次准静态松弛（`start == predicted`的近端步反复解，
用的是产品同一套能量项与`UnifiedSolver`，`maxOuter = 64`、PCG上限200）。这是比完整轨迹便宜
两个数量级的读法，用来先看形态方向对不对。

**`s = 1`、`nozzleLambdaStd = 1.15`**（mm；`fitScale`是气嘴簇相似拟合的尺度）：

|形状|状态|松弛步|末残差N|Δp (Pa)|腔面积m²|颈长|颈根宽|唇宽|结宽|`fitScale`|
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|
|round|deflated|20|2.7e−08|0|0.00355|2.840|4.408|8.614|12.796|0.6496|
|round|normal|8|5.6e−06|2263|0.07315|3.261|7.993|10.320|15.865|0.8370|
|round|max|3|**1.27**|113217|0.12977|**18.600**|**1.598**|12.536|19.396|0.5093|
|round|资产目标||||| 4.245→9.507|11.531→18.674|11.327→11.901|||
|treble|deflated|4|**3.82**|0|0.00357|5.528|1.584|7.774|11.145|0.6398|
|treble|normal|13|1.9e−07|2961|0.06646|6.440|8.875|12.658|11.113|0.9163|
|treble|max|5|3.5e−05|51865|0.12703|**8.265**|**11.895**|15.971|18.970|1.2883|
|treble|资产目标|||||7.207→13.088|7.994→12.914|12.268→12.884|||

**treble（绿中带黄）**：normal到max颈长`6.440 → 8.265`（+28.3%）、
颈根宽`8.875 → 11.895`（+34.0%），**两条都上升、max都最大**，方向符合需求方补充的口径；
但幅度只有资产目标（+81.6%与+61.6%）的三分之一到一半，
而且**唇宽从12.658涨到15.971（+26.2%）**，资产只涨5.0%，legacy轨迹上只涨0.56%
——「唇宽不应明显鼓起」这一条**不满足**。treble的max松弛收敛（末残差3.5e−05 N），
数字可以当平衡态读；deflated那一档末残差3.82 N没收敛，只能当趋势读。

**round（红）**：三件事同时成立——

- **颈长的方向是对的、幅度过头**：normal到max从3.26 mm到18.60 mm（5.7倍），目标只要2.24倍。
- **颈根宽的方向是反的**：从7.99 mm塌到1.60 mm（−80%），目标是涨到18.67 mm。
- **normal态的颈本身就比资产窄**：7.99 mm对11.53 mm（−31%），颈长3.26对4.25（−23%）。
  也就是说颈在标准态就没有被撑起来，不是到了极限才出问题。

round的`max`那一行末残差1.27 N、只走了3个松弛步，说明那个状态连准静态松弛都没收敛，
数字只能当「趋势与量级」读，不能当平衡态读（推测：材料极限单向行在颈上全面活动之后
活动集来回切换）。

两只球的差别本身是线索（实测）：round极限态的表压是113217 Pa、treble是51865 Pa
（`n_max/n_std`分别是4.877与3.412），round的气嘴簇拟合尺度掉到0.509、treble涨到1.288。
**round是在更高的压力上把颈抽成细条，treble还没走到那一步。**

### 4.1 成因：环向半径量的不是颈宽

`UnifiedRevolutionGeometry`给每个簇做的是**相似**拟合（旋转+均匀尺度+平移），
气嘴自己是一个只有6个顶点的簇。站点半径`r_i = |x_i − m_i|`，`m_i`是静息中轴点经这次拟合搬过来的。
max帧上的实测：

|顶点|是颈|静息半径r0 mm|当前半径r mm|`lambda_h`|
|---|---|---:|---:|---:|
|93（颈根A）|是|2.87|13.10|4.555|
|2（颈根B）|是|3.85|12.27|3.186|
|94（结A）|是|6.93|10.55|1.523|
|1（结B）|是|2.82|9.35|3.314|
|95（唇A）|否|2.49|6.56|2.636|
|0（唇B）|否|1.78|6.67|3.745|

同一时刻颈根宽（顶点93到2的距离）只有**1.598 mm**，气嘴簇的拟合尺度是**0.509**。
也就是：颈被拉成一根细长条之后，顶点离中轴点很远（13 mm），环向`lambda_h`读到4.56，
环向能量于是用极大的力反对——反对的其实是**伸长**；
而真正发生的**变窄**（11.5 mm设计宽塌到1.6 mm），这套读数完全看不到。

厚度系数`s`乘的正是这一项。所以`s`调不出「颈长与颈根宽同时上升」：
它在同一个自由度上同时压住伸长、又对变窄无能为力。这是本轨判为模型问题的直接理由。

## 5. 充气轨迹（产品driver）：静置提交得很好，一充气就全面拒绝

### 5.1 段序与命令

与`scripts/dev/unified_main.swift`的S4/S5同一套：`gravity = 0`、系口、
**预热一律legacy**（标准态240帧 → `toEmpty` → 480帧沉降），然后切到被测求解路径记录
`deflated`（静置）→ `toStandard` → `toMax`。充气命令与过渡时长照产品的
（`PhysicsSettings.effectiveTransitionDuration = 0.5 s`，也就是气量在30帧内走完斜坡）。

**每段的帧数被砍到了原计划的十六分之一**（`--hold 10 --leg 30`，共70帧280子步），
原因在5.3：unified在充气段每子步实测3.4到6.9 s中位、峰值16 s
（U6a在固定状态上量到的是0.19 s），按480帧一段跑完round要5小时以上、treble更久，
而读数在前26帧里已经把结论定死了。legacy基线按同一段序跑满了70帧。
这是本轨**没有按原口径跑满**的地方，接续点第5条写了怎么补。

### 5.2 legacy基线（70帧，实测，mm）

|形状|段|首帧颈长|首帧颈根宽|末帧颈长|末帧颈根宽|末帧唇宽|末帧表压Pa|末帧气量mol|
|---|---|---:|---:|---:|---:|---:|---:|---:|
|round|deflated|4.151|11.308|4.151|11.308|11.149|0|0|
|round|to_normal|5.377|18.926|1.907|9.563|11.226|2453|0.650|
|round|to_max|3.164|11.553|**12.268**|**19.342**|11.253|116413|3.149|
|treble|deflated|6.997|7.758|6.997|7.758|11.919|0|0|
|treble|to_normal|3.843|12.896|7.899|11.916|11.997|3191|0.657|
|treble|to_max|8.288|11.291|**12.834**|**12.599**|12.064|55469|2.227|

legacy的正向行为就是验收要的那个样子：normal到max颈长与颈根宽同时上升
（round +543%与+102%、treble +62.5%与+5.7%），唇宽几乎不动（+0.24%与+0.56%），
deflated到normal先鼓后缩（round首帧18.9 mm到末帧9.6 mm）。
末帧表压116413 Pa（round）与新模型口径的113217 Pa是同一个量级，两边的压力读数可比。

### 5.3 unified：静置段提交得很好，一开始充气就全面拒绝

逐段的提交率与拒因（`trajectory/unified-*-trajectory.csv`，逐帧落盘）：

|形状|段|帧|子步数|提交|**提交率**|拒因（按帧计）|每子步墙钟中位/峰值|
|---|---|---:|---:|---:|---:|---|---:|
|round|deflated（静置）|10|40|35|**0.88**|`none` 5、`lineSearchExhausted` 5|132 / 365 ms|
|round|to_normal（充气）|30|120|1|**0.01**|`lineSearchExhausted` 16、`nonFiniteState` 8、`maxOuterReached` 6|3549 / 15664 ms|
|round|to_max（充气）|2（中止）|8|0|**0.00**|`lineSearchExhausted` 2|14230 ms|
|treble|deflated（静置）|10|40|40|**1.00**|`none` 10|29 / 117 ms|
|treble|to_normal（充气）|23（中止）|92|2|**0.02**|`maxOuterReached` 15、`lineSearchExhausted` 5、`nonFiniteState` 3|7617 / 16167 ms|

两只球都是同一条线：**放空态静置提交得很好（0.88与1.00，每子步29到132 ms，
与U6a在固定状态上量到的0.19 s同一个量级），充气命令一下去就掉到0.01与0.02，
每子步墙钟涨27到260倍。** round的`to_max`只跑了2帧、treble的`to_normal`只跑到第23帧
就被手动中止（见接续点第5条）。

成因实测得很清楚：放空态的几何体积只有3.40e−04 m³，是标准态3.12e−02 m³的**九十二分之一**。
`toStandard`的斜坡第一帧只灌进标准气量的3.3%，`nRT`就已经让气体项进入绷紧支，
表压一步跳到**2.16e+05 Pa**（round）与4.87e+04 Pa（treble）。
产品子步长`h = 1/240 s`下，64个外层吃不下这个量级的一步，线搜索耗尽或外层用尽，
位置留在预测点；下一帧气量又涨，压力继续叠。round走到`to_normal`末帧（第30帧、气量正好是
标准气量0.6499 mol）时：表压**1.01e+07 Pa**、腔体积仍是3.18e−04 m³（一动没动）、
颈根宽0.188 mm、拒因`lineSearchExhausted`、那一子步墙钟14.6 s。

**所以这条轨迹量不到颈的形态行为**，它量到的是「产品提交规则在放空后再充气这一段过不去」。
这与轨U6a接续点第1条的预期不同：U6a的两个固定状态是**标准态、`predicted == start`、无外力**，
在那里round 53外层、treble 63外层过瞬态门；充气这段起点是放空态、`predicted != start`、
气量每子步都在变。本轨按纪律不调`maxOuter`、不改提交规则、不静默切`bestIterate`，如实记在这里。

### 5.4 替代证据：准静态松弛的轮廓（converged）

因为5.3量不到形态，形态结论一律取第4节的准静态松弛——它用的是**同一套能量项、同一个
`UnifiedSolver`、同一组容差**，只把「产品的时间步进加提交规则」换成近端迭代，
所以它回答的是「这套能量的平衡形态长什么样」，不回答「产品步进下它稳不稳」。
三个状态的轮廓与legacy充气轨迹的同名关键帧并列画在`png/`下。

|PNG|内容|
|---|---|
|`png/static-vs-legacy-round-deflated.png`|round放空态：unified准静态松弛（左）对legacy充气轨迹`deflated-f10`（右）|
|`png/static-vs-legacy-round-normal.png`|round标准态|
|`png/static-vs-legacy-round-max.png`|round极限态。**左图能直接看出颈被拉成一根细刺、颈根收拢**，右图legacy是张开的喇叭口|
|`png/static-vs-legacy-treble-deflated.png`|treble放空态|
|`png/static-vs-legacy-treble-normal.png`|treble标准态|
|`png/static-vs-legacy-treble-max.png`|treble极限态：形状、孔与颈都在，颈同时变长变宽，方向对、幅度比legacy小|

### 5.5 充气轨迹本身的PNG（unified对legacy，逐关键帧）

|PNG|内容|
|---|---|
|`png/contour-round-deflated-f5.png`、`-f10.png`|round放空静置段（unified在这一段提交率0.88，两边形态可比）|
|`png/contour-round-to_normal-f15.png`、`-f30.png`|round充气到标准。**f30那张一眼可见：unified的球整个没涨起来（跨度约0.09 m对legacy的0.40 m），表压1.01e+07 Pa，颈根宽0.19 mm**|
|`png/contour-round-to_max-f15.png`、`-f30.png`|只有legacy一侧（unified那一段没跑到，图上标`frame not reached`）|
|`png/contour-treble-*.png`|treble同上六张|
|`png/neck-readings-round.png`、`png/neck-readings-treble.png`|颈长、颈根宽、表压随帧的曲线，unified与legacy同图|

## 6. 升级材料：两个候选的失败方式

### 6.1 候选A：`nozzleLambdaStd = 1.15`（资产声明值）

见第3、4节。失败方式：
- round：颈在标准态就比资产窄31%、短23%（静息边长比标准几何短13%，
  颈材料在标准帧上带着`lambda = 1.15`的预拉伸，把颈往回收），极限态颈长过头5.7倍、颈根塌到1.6 mm。
- treble：方向对、幅度只到目标的三分之一到一半，**唇宽鼓了26%**（资产5%、legacy 0.56%）。

### 6.2 候选B：`nozzleLambdaStd = 1.0`（颈的静息形态就取资产标准几何、零预拉伸）

理由：资产的deflated与normal两帧上颈几乎一样大（round 4.177对4.245 mm、11.347对11.531 mm，
比值恰是1.016，正是legacy反推出来的那个数——`KeyframeGenerator.generateDeflated`就是用它生成的），
所以「颈在标准态基本不预拉伸」是资产自己的口径。

**`s = 1`，`nozzleLambdaStd = 1.0`**（mm）：

|形状|状态|松弛步|末残差N|`fitScale`|颈长|颈根宽|唇宽|
|---|---|---:|---:|---:|---:|---:|---:|
|round|deflated|21|1.3e−08|0.7029|3.297|4.353|9.357|
|round|normal|10|1.6e−06|0.8680|3.787|7.844|10.589|
|round|max|2|**1.36e+09**|0.5273|20.284|**2.725**|12.257|
|treble|deflated|5|**4.54**|0.7668|5.129|1.899|12.324|
|treble|normal|10|2.4e−06|0.9850|6.984|9.749|13.615|
|treble|max|5|1.2e−05|1.2922|8.283|11.915|16.005|

失败方式：
- round：normal态的颈长确实好一点（3.787对3.261，离目标4.245更近），颈根宽几乎没变
  （7.844对7.993，仍比目标11.53窄）；极限态更糟——颈长拉到20.3 mm、颈根仍塌到2.7 mm，
  而且松弛在第2步就发散到1.36e+09 N。
- treble：normal的颈长更接近目标（6.984对7.207，候选A是6.440），但颈根宽**过头**
  （9.749对目标7.994，候选A的8.875更近），唇宽也更鼓（13.615对12.268）；
  极限态与候选A几乎一样（8.283/11.915对8.265/11.895），**说明极限态的形态根本不由这个参考决定**。

**两个候选的共同失败方式是同一个**：round的颈根宽在两档参考下都塌，差别只在塌到1.6还是2.7 mm；
treble在两档下极限态逐位接近。按第4.1节，这与静息尺寸的取值无关，与「环向半径量的不是颈宽」有关。
因此Astra第四节最后那条分支（「先区分颈的轴向与环向静息尺寸是否被主体`lambdaStd`错误绑定」）
的答案是：**没有被主体绑定**（气嘴自己有一份`lambdaStd`，本轨又把它固定成常量，
用例`testNozzleReferenceIsFixedAndIndependentOfDerivedLambdaStd`证明改掉反推值不影响unified参考），
但**轴向与环向共用同一套「中轴半径」读数**这件事，才是两个方向不能分别标定的真正原因。

### 6.3 压力曲线

`Δp`（新模型口径，`nRT/V − p_env`）在三个气量上的实测：

|形状|deflated|normal|max（新模型）|max（legacy轨迹末帧，对照）|
|---|---:|---:|---:|---:|
|round|0 Pa（松弛支）|2263 Pa|113217 Pa|116413 Pa|
|treble|0 Pa（松弛支）|2961 Pa|51865 Pa|55469 Pa|

legacy在标准态的膜压是4410 Pa（round）与6355 Pa（treble），也就是新模型标准态的表压只有legacy的一半上下；
极限态两边落在同一个量级（差3%到7%），说明压力口径本身没有问题。
极限态的1.13e+05 Pa来自`fill = n_max/n_std = 4.877`乘标准态`nRT`、而几何体积只涨到2.34倍。
这条曲线要说明的是：**极限态下颈上的压力载荷`p·2r`并不小（round约680 N/m），
但它在虚功里只值27.9 N，因为颈的半径只有几毫米，`grad(V)·d`只有3.0e−04 m²。**
颈在整只球的体积里份额太小，压力根本不是把颈撑开的主力——
在这套能量里，决定颈形状的是形态能量的目标与主体膜边在颈根的拉力。

## 7. 跑了哪些用例

|套件|用例数|结果|
|---|---|---|
|`UnifiedNeckCalibrationTests`（新建）|7|**全绿**|
|`UnifiedGeometricStiffnessTests`|3|**全绿**|
|`UnifiedEnergyTests`|9|8绿1红（下面单列）|
|合计|19|18绿1红|

`UnifiedEnergyTests`新建7个用例的检测内容与失败后改哪里写在文件头注释里，这里不重复。

**那一条红的**：`testRevolutionDirectionalDerivativesForDilationTranslationAndRotation`
的`round/gas/translateY`。实测**解析方向导数5.687e−14**（平移不变性成立，这正是要证明的），
**有限差分−2.274e−06**，判据`relative < 1e-6`用的分母是`max(|解析|, |差分|, 1)`，
于是在解析值为0时它实际上在判「有限差分的舍入噪声小于1e−6」。
round的气体势能量级约1e+04 J，`epsilon = 1e-7`，双精度的中心差分噪声下界是
`1e4 × 2.2e-16 / (2 × 1e-7) ≈ 1.1e-05`，本来就高于判据；
改动前它落在判据以内是运气，本轨改了`n_std'`（气嘴进`scalingWork`的`lambda_std`从1.016变成1.15）
之后噪声换了个数就越线。同一个用例里`round/gas/dilation`的相对差是1.5e−10、
`round/material/translateX`是5.3e−14，都远在判据以内，**梯度本身没有问题**。
按纪律不改门、不删断言，如实留红并在此记下数字。

## 8. legacy门禁

改了能量文件，按纪律跑一次三件：

|门禁|结果|
|---|---|
|参考试验A到E|`compare_reference.py`报`failures = 0`；把`494ba77`**原样源树**用`git archive`解出来单独编一份跑同一命令，剔除`elapsedSeconds`后两边md5都是`bdcf5a12deee0385682f45ed7305dacd`，**逐位相同**|
|按压（`press --quasi --grab 5`）|`indent 20.09 mm`、`max_lambda 5.957`，与U6a记录的数逐位相同|
|treble放空静置（`deflated_idle --shape treble --case baseline`）|与`494ba77`原样源树的输出`diff`**逐字节相同**（剔除`TIMING`行后1330行，md5 `4fbade58d574baef1ecd2b07f96359ca`）|

原始读数在[`legacy-gate/gates.md`](legacy-gate/gates.md)，A到E的对照表在
[`legacy-gate/p1-reference-comparison.md`](legacy-gate/p1-reference-comparison.md)。

## 9. 实测与推测的分界

**实测**（本机、本分支、上面的命令跑出来的）：第1.1、1.2节的全部资产与区域读数；
第2节关键帧表与方向`d`的份额；第3节虚功分项与全局残差；第4节三个气量的松弛读数与站点表；
第5节legacy基线70帧与unified的逐段提交率、拒因、墙钟；第6节两个候选的读数；
第7节19个用例；第8节三件门禁的逐字节对照。

**推测**（与代码事实一致、量纲一致，但没有单独做数值实验）：
- round的max态松弛只走2到3步就停或发散，归因于材料极限单向行在颈上全面活动后活动集来回切换；
- 形态能量在颈根出上千牛，归因于`lambda_ref`贴着硬化截断点使`F_tension`爆炸——
  `lambda_ref = 5.797`与截断点`5.8029`是实测，`T(lambda_ref)`的绝对值没有单独打印；
- 「环向半径量的不是颈宽」是**实测**（拟合尺度0.509、颈根站点半径13.10 mm、颈根宽1.598 mm
  三者在同一帧同时成立），但「把它换成真正的宽度口径就能标定出正`s`」是**推测**，
  本轨没有实现也没有验证；
- 第5.3节把充气段的拒绝归因于「放空态体积只有标准态的1/92使斜坡第一帧就到2e+05 Pa」，
  体积比与第一帧表压都是实测，「把过渡时长拉长就能过」是推测，没有试。

## 10. 接续点

1. **合并回集成分支时的冲突点**：本轨动的四个文件里，`UnifiedHoopEnergy.swift`的
   `UnifiedRevolutionGeometry.init`与`UnifiedWorldDriver.solve`的装配段是热点。
   轨U6b只跑探针不改能量文件，按任务包约定不会撞；若U6b改了`UnifiedWorldDriver`的提交规则，
   与本轨新增的`neckThicknessScale`旋钮和`referenceLambdas`那一行是同一个函数内的不同位置，
   手工合并即可。`UnifiedEnergyTests.swift`只动了一行（第477行的参考拉伸比取法）。
2. **与`GasNetwork`后续接口的关系**（任务包第九节记到颈阶段的那件事）：
   - 本轨**没有**改`GasNetwork`，legacy的「按邻腔压力反推气嘴`lambdaStd`」照常执行，
     产品legacy行为一字未动。unified只是不再**读**它的结果。
   - unified目前仍通过`region.moles / region.molesForEquilibrium(atLambda: region.lambdaStd)`
     这个**填充比**把legacy气量折算成新模型的`nRT`（`UnifiedWorldDriver`第163行起）。
     注意这里用的是`region.lambdaStd`（legacy反推值），**不是**`calibrationLambdaStd`：
     气嘴是喉道、`molesForEquilibrium`只对腔调用，所以两者当前不冲突；
     但一旦`GasNetwork.chamberPressures`换成新模型口径（第九节的待办），
     这条折算就要连同`calibrationLambdaStd`一起重新对齐，不能只换一半。
   - `GasNetwork.syncRegions`本身只同步摩尔数、摩尔质量与液体体积，不碰`lambdaStd`；
     反推发生在`GasNetwork.init`里（`Sources/BalloonCore/GasNetwork.swift`第320行起）。
     旧求解器退役时那一段与`Region.derivesLambdaStdFromThickness`、
     `derivesThicknessFromChamberPressure`一起删，`KeyframeGenerator`第105行的注释同时要改。
3. **模型升级的最小方向**（交编排者裁决，本轨按纪律不实施）：
   颈的环向自由度需要一个**真的量宽度**的读数（例如颈根、结、唇三对顶点的对边距离），
   与轴向读数分开，才谈得上用一个厚度系数在两者之间做交换；
   在那之前，`s`这个参数在颈上没有可标定的对象。
4. **本轨没做**：任何倍率扫描（`s`只跑了1这一档，因为虚功没有给出可用的解，
   按纪律不去扫）；拖拽与三态（归轨U6b）；成本优化；donut与其余五种形状；
   `hoopShare`、`shapeStiffnessScale`、容差与`maxOuter`一律没动。
5. **没跑满的那一项与最小接续点**：第5节的unified充气轨迹，round跑完了`to_normal`30帧
   加`to_max`前2帧、treble跑到`to_normal`第23帧，之后手动中止（legacy基线两只球都跑满70帧）。
   原因是每子步3.5到7.6 s中位、提交率0.01到0.02，再跑下去只是把一个已经退化的状态
   （round表压1.27e+07 Pa、颈根宽0.37 mm）继续推下去，量不到形态。
   **最小接续点**：先解决5.3那个「放空态体积只有标准态的1/92、斜坡第一帧就是2e+05 Pa」的问题
   （例如把`toStandard`的过渡时长临时拉长，或给气体项在放空区加一段体积下限），
   让充气段的提交率先上得去，再谈颈的动态验收。在那之前形态结论只能取第4节的准静态松弛。
6. **本轨新增的旋钮**：`UnifiedWorldDriver.neckThicknessScale`（默认1）与
   `UnifiedRevolutionGeometry.assetNozzleLambdaStd`（常量1.15）。
   两者默认值下，除气嘴静息参考按第1.1节固定之外，其余行为与`494ba77`一致。
