# 决策272世界接触首批：双球联合接触、静态外部折线与地面

日期2026-09-23，Claude Opus 5.5，worktree分支`claude/v2-world-contact-2026-09-23`（基点main `57206f6`）。本批只实现决策272合同的双球联合接触、静态外部几何与地面核心，并验证局部数学门和一个两只round相撞的行为短门。移动边界、可行seed z、圆角外包折线、窗口resize、首次压入、摩擦和连接都不在本批。结论只限下文列出的夹具与场景，不是地面、窗口或多球产品行为的通过报告。

提交：代码与W1至W11数学门`6039100d74a079f2847b0accf3693417e0dd3979`；W12岛合并门与重生日志`436b7b3`；D2动态结果与本README为其后的提交。D2 runner固定从`6039100`提取`Kernel.swift`与`World.swift`，本批此后未再改这两个文件。

## 模型定义

每球是一个独立`Kernel`：自身拓扑、材料参考、质量、共享腔面积行、fill与grab都不合并。球A的`mu_A`取其均匀三角`shearModulusMu2D`，不均匀时`World`初始化报错`nonUniformShearModulus`，不预建异质材料框架。边界权重`w_i`取normal参考相邻边半长和，与266的`referenceWeights`相同。接触启动距离`h=SelfContactBarrier.activationDistance=1e-5m`，是距离，不是时间步。

跨球接触`E_AB=mu_AB*(I(A→B)+I(B→A))/(2*h)`，`I(A→B)=Σ_{i∈∂A} w_i Ψ_B(x_i)`，`mu_AB=2*mu_A*mu_B/(mu_A+mu_B)`。`Ψ_B`是266的PE与PP组合：对B目标图中每条边的PE势垒求和，减去B目标图内同一顶点incoming与outgoing两条活跃边之间的PP校正。实现上`I(A→B)`就是泛化接触核在「源点为∂A、每点`kappa_q=mu_AB*w_q/(2h)`、目标图为B的环」上的值；目标图只含B，因此PP校正不跨球配对，也不按每条PE各减一次。每个局部组的精确Hessian做谱分解，正特征方向进Schur低秩行，其余方向上的梯度分量进`baseGradient`，总梯度等于两者之和，不丢非正谱方向的力。

静态外部几何`KinematicPolyline`是固定坐标的闭合折线，是实心障碍物：无质量、无DOF，节点在共享索引空间里DOF为-1，固定自由度按266先裁剪。`E_AW=mu_A*(I(A→W)+I(W→A))/(2*h)`，`I(W→A)`的源点是折线的共线拆分节点，权重为该节点的弧长份额（相邻两段半长和），子步内冻结。

地面半平面`E_ground=mu_A/h*Σ_i w_i b(g_i)`，`g_i`为边界点到地面的精确有符号高度，只作用于`g_i<h`的点，没有PP项也没有镜像第二份。`b`与自接触相同：`b(d)=-(d-h)²log(d/h)`。

## 联合求解与实现选择

1. island：每段按各球`x0`、`y`与初始迭代点的包围盒并集外扩h做保守宽相，重叠即同一island；静态外部几何和地面不形成island，而是进入每个island的系统。每个island是一个联合系统：各球的惯性、材料、阻力、黏性耗散、自接触与共享腔面积行按全局DOF偏移拼到同一K0与Schur，跨球、外部和地面行进入同一Schur；共用一个线搜索与收敛判据（8次outer、0.9 CCD缩放、能量下降二分回溯、`globalMaterialCorrectionTolerance`）。
2. 岛合并判据：各island解完后，对任意两个不同island的球，比较它们整条Newton路径（段起点、初始迭代点与每个被接受迭代点）的包围盒外扩h；若重叠就合并两岛并从段起点重解该段，直到不再合并。理由：路径包围盒不相交时，沿各自Newton路径的任意点跨岛接触能量恒为0、CCD也不可能相遇，分别求解与联合求解对应同一个可分离问题；一旦重叠就不能再断言无接触，所以合并重解，而不是搬点凑分离。W12验证了这一路径。
3. `kinematicQuadratureSpacing`：原型输入，默认5e-3m，是固定世界间距，不按气球形状选。每条直边被等分为`ceil(L/spacing)`段（带1e-12相对余量，避免恰为整数倍时因舍入多出一段），拆分点严格共线，直边几何仍是直线。理由：合同要求反向积分`I(W→A)`，且直边保持直线；共线拆分对`I(A→W)`不变（由PE-PP抵消保证，W7与外部拆分检查逐位相同）；若不拆分，直边只有两个端点作为源点，端点带整段权重，反向积分只在端点出现尖峰，球边中段对着窗口平边时反向项缺失。圆角外包折线留给后续批次。
4. 地面行进Schur：地面Hessian虽只在y方向对角，但每个活跃自由点作为一行秩一低秩行放入Schur，不写进K0对角；其梯度由该行的`firstDerivative`承载，不进`baseGradient`。理由：与接触行一致，且历史上把接触曲率放进K0曾导致`factorizationFailed`。W9核对K0对角与`baseGradient`在有无地面时逐位相同。
5. 世界CCD：在共享索引空间对边对做CCD，枚举同球非邻边、跨球边对、球对外部几何边对，跳过外部几何自身边对；外部几何CCD用未拆分折线边（与拆分几何相同）。地面用点对半平面的线性路径根`g0/(-dy)`。材料三角可行步长由各球`feasiblePredictionScale`取全局最小。
6. 接受与失败：段解完后检查全部球的有限性与自身拓扑、所有球对边界相交、球对外部折线相交与地面以下，任何一项失败或任一island停在`stalled`、`factorizationFailed`，都不提交：所有球保持段起点状态，返回`stopReason`与冻结输入（段起点位置与速度、逆质量、`y`、初始迭代点、h、fill与grab）。这与单球`stepGlobalMaterialExperiment`不同：后者在`stalled`时仍提交当前迭代点，W1只比较成功路径。
7. 段求解接口`solveSegment(initialIterate:inertialTarget:h:)`从给定初始迭代点出发，惯性目标始终是真实`y`；本批`World.step`传`initialIterate=x0`，与现有Kernel相同，下一批接入seed z。成功时提交位置、速度`(x-x0)/h`、`previousPositions=x0`与World时间。
8. 源点预筛：每次调用接触核前，只保留位于目标图包围盒外扩h内的源点。被去掉的源点不可能有活跃目标边，求和顺序不变，所以结果逐位不变。
9. 局部组遍历顺序：泛化接触核按组根索引升序遍历局部组。原266实现遍历`Dictionary.values`，Swift按每个表的存储地址播种，同一源点有两个以上局部组时顺序不确定；最新一次W2里legacy在同一进程40次重复调用中对round和notes两组夹具各出现2种行顺序。单组源点的运算顺序与原实现相同，W2逐位相同；多组源点只改变组的求和顺序。
10. 线程与逐位比较：Accelerate稀疏Cholesky默认多线程，数值结果不可逐位复现。在一个notes固定支撑加grab的诊断夹具上，两个相同的Kernel在同一进程内从第2个子步起就有75个粒子位置不同（`57206f6`原Kernel同样如此，最早第0个子步即有差异）；设`VECLIB_MAXIMUM_THREADS=1`后24个子步全部逐位相同。因此WorldTests在`main`开头设该环境变量，W1另含「Kernel对自身副本逐位相同」的线程对照；D2 runner同样单线程运行，CPU时间是单线程时间。
11. 质量：`two-ball/calculate-normal-mass.py`是270脚本`calculate-notes-normal-mass.py`按形状参数化的版本，公式不变；对notes运行时与270的`notes-normal-asset-values.json`逐字段相同。round结果见`two-ball/round-normal-asset-values.json`。

## Kernel.swift最小重构

`MaterialTriangle`、`GlobalEnergySystem`、`GlobalEnergyRow`、`GlobalLowRankRow`、`GlobalEnergyJacobianEntry`、`GlobalSparsePattern`、`SparseSolveResult`、`SparseSymmetricKey`及`makeGlobalEnergySystem`、`globalEnergy`、`solveSparsePositiveDefinite`、`updateActiveInflationReference`、`topologyIsValid`、`materialTriangles`、`cpuSeconds`、`globalMaterialCorrectionTolerance`由private改为internal。`makeGlobalSparsePattern`拆为「按`patternIndex`顺序生成rowDOFs」与「由rowDOFs建pattern和symbolic分解」两段；`feasiblePredictionScale`增加显式positions参数；惯性目标计算抽成`globalInertialTarget(h:gravity:)`，运算与原式相同。`BoundaryIntegratedContact.evaluate`泛化为源点集合（每点`kappa_q`）对`TargetGraph`的核心函数，原签名保留为包装：源点为原顶点顺序，`kappa_q=mu*w_q/(2h)`按原式计算，排除incident边。`BoundaryCCD`新增按显式边表与owner过滤的`earliestContactFraction`，原`earliestContact`未改。KernelTests 59/59，全部数值输出行与重构前逐行相同（`math/kernel-tests.log`）。

## 数学门

编译：`swiftc -swift-version 6 -O -warnings-as-errors -framework Accelerate Kernel.swift World.swift WorldTests.swift`，另加`probe/AssetAdapter.swift`、`probe/Metrics.swift`与两个共享参考适配器以读取真实资产；`math/run-math.sh`重建KernelTests、WorldTests与三个红控并写日志。结果`math/green.log`：12/12通过。

|门|冻结输入|预期|实际|
|---|---|---|---|
|W1 单球World等于Kernel|(i)266凹口夹具，顶点5以-1.5e-3m/s压向V口，`localCells`与`scaleInvariantShear`，6个子步；(ii)12点方形扇形体，共享腔、阻力2e-3、tau=0.04、重力、固定1点、移动grab，3帧6个子步；(iii)真实notes normal按271：knot距离行、固定支撑[84,83]、grab顶点41沿24帧直线移动、30.843232g与按资产空气阻力，6帧12个子步|每个子步positions与velocities逐位相同|三个夹具全部逐位相同；凹口子步有最多14条自接触行，前2个子步outer预算用尽后后4个收敛；notes共56次outer；线程对照同样逐位相同|
|W2 泛化核等于旧evaluate|round、treble、notes的normal材料位置，逐一放置PE、凹侧PE+PE-PP、共线目标、0.05h近零间隙、treble孔边与孔顶点查询；另有固定1/7粒子的DOF映射与单源两组夹具；旧实现为`WorldTests.swift`末尾的逐字副本|单组源点energy、gradient、baseGradient、rows逐位相同；多组源点行集合相同且和只差求和顺序|6个单组夹具逐位相同（行数14至20）；3个两组夹具行作为多重集合逐位相同，能量与梯度相对差0，baseGradient最大相对差4.4e-23；泛化实现40次调用只有1种结果|
|W3 交换不变|两只round，面向侧20mm内的边界点压平到两条平行竖线，缝隙在0.2h至0.9h之间，B上移3.1mm错开节点；World顺序[A,B]与[B,A]|能量相同，梯度按置换对应，PSD重建按置换对应|48条跨球行；能量逐位相同，精确梯度按置换逐位相同，baseGradient相对差7.9e-17，PSD重建相对差2.6e-16|
|W4 作用反作用|同W3构型换一组随机缝隙，全自由|ΣF=0与Σx×F=0在舍入量级|48行、52个活跃DOF，ΣF模和为22.88N；ΣF的模与之比1.1e-16，Σx×F的模与Σ(x模×F模)之比2.5e-18|
|W5 有限差分与PSD|W3型round构型；另用266凹口作目标图，单源点构成PE、凹侧PE+PE-PP与PP抵消三种单组查询|E_AB梯度等于能量中心差分；组的正特征行是FD Hessian特征向量；行重建等于FD Hessian的PSD投影；总梯度等于baseGradient加行力|E_AB梯度FD相对误差8.3e-8，重建误差7.9e-16，g_perp与g的模之比2.8e-5；三种单组的PSD投影相对误差1.9e-8、3.3e-8、2.0e-9，特征向量残差不超过4.1e-8，负特征值数分别为1、2、1|
|W6 尺度与mu_AB|W3型构型，A另有一个自接触顶点|等材料E_AB等于旧evaluate在A、B两环合并构型上的值减去各自单独自接触；mu_AB调和式、对称、mu_B→∞趋于2mu_A|能量相对差3.7e-16，梯度相对差1.2e-16；mu_AB(mu,mu)=mu，mu_AB(mu,1e12mu)/(2mu)=0.999999999999；E(mu,3mu)/E(mu,mu)=1.5000000000000004，调和式预期1.5|
|W7 共线拆边PE-PP抵消|40h方形目标，底边中点共线插入新顶点；查询点在其下0.5h，切向偏移0、0.3h、3h；非共线对照把新顶点抬高0.3h；外部平边I(A→W)在拆分间距1、5e-3、1e-3、1e-4、3.7e-4m下比较（1e-4时拆分点距查询点垂足0.3h）|共线拆分下Ψ_B与查询点受力不变，非共线对照改变|三种查询能量与受力相对差均为0；非共线对照能量变化90%至95%；外部I(A→W)五种拆分相对差0|
|W8 联合Schur等于稠密直接解|266凹口体（自接触活跃）与其下方7顶点扇形体（顶边距V口0.5h），两体都有共享腔行，阻力与tau均开启|联合稀疏加Schur方向等于独立高斯消元稠密解；island梯度等于各球系统与E_AB之和|38个DOF，16条低秩行（跨球3、自接触11、面积2），48条K0行；装配相对差0，方向相对差7.0e-11，Schur残差2.7e-11|
|W9 地面|8顶点扇形体，底边6个顶点高度0.3h至3h，其中一个固定|能量等于逐点和，无PP；梯度只在活跃自由点的y分量；Hessian对角；FD一致；地面不进K0；CCD线性根|能量与逐点和相同，3条活跃行；梯度FD相对误差3.5e-11，Hessian FD相对误差8.0e-11；K0对角与baseGradient有无地面逐位相同；-0.6h位移对0.3h间隙的CCD比例0.5|
|W10 地面与平边同尺度|0.1m×0.05m矩形体，四边均按5mm取点，底边在间隙0.5h处；分别贴地面与贴按同一间距拆分、节点与底边顶点对齐的平直外部边；另测外部节点错开半个间距与外部加密一倍|对齐时两者之比接近1|对齐时E_AW/E_ground=1.0（逐位）；错开半间距0.97619（=41/42），外部加密一倍0.98810（=83/84）|
|W11 初态合法性|环形体孔内小球；小球放在环形体材料内；无孔大球内小球；两球边界相交；小球在外部方框内；小球低于地面|孔内合法，其余按对应原因拒绝|孔内合法；其余依次报`materialContainment(inner:1,outer:0)`两次、`boundariesIntersect`、`bodyInsideObstacle`、`bodyBelowGround`|
|W12 岛合并|两个1cm方形扇形体相距2mm，速度为0，A右中点grab指向B内4mm（compliance 1e-3）|A单独求解会越过B左边界；两球初始宽相分岛，Newton路径包围盒重叠后合并为一个island重解，结果无交叉、A点不在B材料内|A单独时越到x=0.01577m（B左边界0.012m）；联合时`islands=[[0,1]]`、合并1次、收敛，5条跨球行，最小间隙6.5e-6m，A顶点0.015628m未进入B（B左中点被推到0.015634m）|

W10的端部效应：地面对底边每个顶点按整份`w_i`计数，两端角点的`w_i`包含相邻侧边第一段的一半；`I(W→A)`只在外部节点落在球边界h以内时计数。对齐时外部节点恰好位于两端角点正下方，两端各补足一份，两项积分都等于`(L+s)b(d)`，比值为1；节点错开半个间距时底下只有20个节点，`I(W→A)`少一份`s b(d)`，比值为41/42；外部加密一倍时`I(W→A)=20.5 s b(d)`，比值83/84。这是有限采样与角点权重的差，不是尺度错误；合同只要求在等弧密度平边的限定条件下同尺度。

## 红控

每个红控在`$TMPDIR`复制`World.swift`做单点改错，`.diff`与日志在`math/`，正式代码不含故障。

|红控|故障|变红的门|
|---|---|---|
|R1|`crossContact`只算`I(A→B)`，删去`I(B→A)`|W3（E(A,B)=7.857e-6对E(B,A)=7.950e-6）、W6（相对差1.04），10/12|
|R2|两个方向的目标图都把源球自身的环并入|W6（多计A自接触，相对差0.0745），11/12|
|R5|`pairShearModulus`改为算术平均|W6（mu_B→∞时比值2.5e11而非1），11/12|

R2没有使W3、W4、W5、W8变红，这是预期：并入自身环后能量仍交换对称、平移旋转不变且与自身导数一致，只能由W6的尺度oracle检出。

## 动态D2：两只round相撞

冻结输入：`Resources/meshes/round.balloonmesh`，normal材料态，零重力，271组合（`sharedCavity`、`boundaryIntegratedBarrier`、`compressionResistant`、只保留knot距离行、`dampingRate=0`、tau=0.04s、dt=1/120s、每帧2子步、outer预算8、CCD系数0.9）。A在原位，B平移「宽度+20mm」，两球同朝向并排；A全部粒子+0.5m/s、B全部粒子-0.5m/s（相对1m/s）。质量按270方法对round重算：乳胶2.8g、腔内空气18.828183g（标准膜压差4410.26Pa、标准体积14.9818L）、环境附加质量9.021648g，每球30.649830g，按normal材料三角面积份额分配。空气阻力系数按270口径`0.5*ρ*0.47*A_normal`，`A_normal=0.0735361598m²`，得0.020811809。变体(a)阻力0，(b)阻力按资产。跑到分离后再60帧；分离定义为该帧所有子步末与所有Newton迭代点都没有跨球行且最小跨球间隙大于h。

|量|(a) 阻力0|(b) 阻力按资产|
|---|---|---|
|接触帧/分离帧/总帧|3至8/9/69|3至9/10/70|
|分离后再次接触|无|无|
|最大跨球行数|16|16|
|接触中最小跨球间隙|5.67e-6m（0.57h）|5.72e-6m|
|碰前质心速度（A，B）|0.500，-0.500m/s|0.497，-0.497m/s|
|末帧质心速度（A，B）|-0.0674，+0.0674m/s|-0.0628，+0.0628m/s|
|质心速度恢复系数|0.135|0.126|
|去刚体形变RMS峰值（帧）|0.963mm（f5）|0.955mm（f5）|
|末帧去刚体形变RMS|1.39e-6m|1.19e-6m|
|最小三角面积比|0.899|0.899|
|严格自交叉/跨球交叉/三角反向|0/0/0|0/0/0|
|stopReason|全部converged，预算用尽0次|全部converged，预算用尽0次|
|最大outer/最大相对线性残差|8/8.8e-9|8/5.3e-9|
|总线动量最大模|1.13e-16kg·m/s（一球动量的7.4e-15）|8.05e-6kg·m/s（一球动量的5.3e-4，阻力是外力）|
|总角动量最大漂移|5.36e-8kg·m²/s|3.34e-6kg·m²/s|
|动能：初始/分离时/末帧|7.662e-3/6.235e-4/6.114e-4J|7.662e-3/6.053e-4/5.326e-4J|
|末帧平动/自转动能|1.394e-4/4.720e-4J|1.207e-4/4.118e-4J|
|末帧自转角速度（A，B）|+1.113，-1.112rad/s|+1.040，-1.039rad/s|
|CPU总计/接触帧平均/单帧最大（单线程）|1.74/0.039/0.049s|1.72/0.034/0.047s|

判读，只限此场景：碰撞时两球局部压扁（接触片最多16条跨球行，去刚体形变峰值约0.96mm、最小三角面积比0.90），随后分离，约6帧（50ms）后不再有接触行，分离后间隙持续为正，没有粘住，没有失控，0交叉0反向，全部子步收敛。(a)的总线动量在舍入量级。但本场景两球动量等大反向，总动量初值为0，只能说明求解没有引入净动量；与总动量成正比的漂移通道（例如CCD截短的首步在未收敛时留下的残差）在此对称夹具下不可见，未单独测。

回弹偏弱：质心速度恢复系数0.135，分离时动能只剩初始的8.1%，其中约77%是自转动能。自转来自无摩擦法向冲量不过质心：round的最宽点比质心高23.6mm，按冲量`m(0.5+0.0674)`与质量惯量3.81e-4kg·m²估算的自转角速度为1.08rad/s，与实测1.11rad/s一致，所以不是数值自旋。分离后60帧内(a)动能又降1.9%（6.235e-4到6.114e-4J），总角动量漂移随时间近线性增长到5.4e-8kg·m²/s（约为单球自转角动量4.24e-4的1.3e-4）；可能来源是后向Euler本身不严格守角动量，以及271冻结F0的应变率耗散对有限旋转不严格不变，本批未做分解。恢复系数偏低的归因（tau=0.04与约50ms接触时长同量级、后向Euler的数值阻尼）同样未分解，按决策271不扫tau。

## 限制与未验项

- 外部几何只做了静止折线的数学门（W7、W10、W11）和CCD组装，没有任何球撞静止折线或地面的动态运行；移动直墙、seed z、角点撞球边中段、窗口resize、圆角外包折线都未实现。
- D2只有两只同朝向round、零重力、对称速度一种构型；没有斜碰、不同形状、孔内物体、密排或持续挤压释放。
- 岛合并只在W12一个夹具上触发；D2的联合island都来自初始宽相，合并0次。
- 单线程运行下的CPU时间只是原型成本记录，不是App性能。
- 质量为1.x标准态构造值，只说明与270同口径；附加质量与阻力系数`Cd=0.47`对round充气全过程未标定。

## 复现

- 数学门与红控：`bash data/investigations/rehaul-2026-09/behavior-prototype/world-contact-2026-09-23/math/run-math.sh`，本机约78s（含4次编译）。
- D2：`bash data/investigations/rehaul-2026-09/behavior-prototype/world-contact-2026-09-23/two-ball/run-two-ball.sh [a|b]`，从`6039100`提取Kernel与World编译，两变体合计约15s；输出`two-ball/results-{a,b}.ndjson`（首行为header，其后每帧一行，边跑边追加）与`two-ball/run-{a,b}.log`，失败时另写`two-ball/failure-{a,b}.json`（本次未失败）。
- 摘要：`python3 data/investigations/rehaul-2026-09/behavior-prototype/world-contact-2026-09-23/two-ball/analyze-two-ball.py`，生成`two-ball/two-ball-summary.json`。
- round质量：`python3 data/investigations/rehaul-2026-09/behavior-prototype/world-contact-2026-09-23/two-ball/calculate-normal-mass.py round`。
