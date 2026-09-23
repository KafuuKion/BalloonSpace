# 决策272世界接触：双球联合接触、外部折线、地面与移动直墙的可行起点

日期2026-09-23，Claude Opus 5.5，worktree分支`claude/v2-world-contact-2026-09-23`（基点main `57206f6`）。首批实现决策272合同的双球联合接触、静态外部几何与地面核心，并验证局部数学门和一个两只round相撞的行为短门。第二批实现合同「移动边界的可行起点」一节：固定尺寸直墙平移、严格正间隙seed z、从z向真实惯性目标的Newton、完整时空路径接受检查、整段原子提交与对半拆分，并验证W13至W17数学门、三个新红控和一只round被直墙推动的行为短门D1。角点撞球边中段、窗口resize、圆角外包折线、首次压入、合法孔内物体、摩擦和连接都未实现。结论只限下文列出的夹具与场景，不是地面、窗口或多球产品行为的通过报告。

提交：代码与W1至W11数学门`6039100d74a079f2847b0accf3693417e0dd3979`；W12岛合并门与重生日志`436b7b3`；D2动态结果与首批README为其后的提交`492a8f4`。第二批代码、W13至W17与重生数学日志`b0daa7b4234c22bc67f20c1056106550ab2a2e1b`；D1结果与本README更新为其后的提交，D1 runner固定从`b0daa7b`提取`Kernel.swift`与`World.swift`。D2 runner仍固定从`6039100`提取，不受第二批改动影响。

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
7. 段求解接口`solveSegment(initialIterate:inertialTarget:h:obstacleOffsets:)`从给定初始迭代点出发，惯性目标始终是真实`y`；首批`World.step`传`initialIterate=x0`，与现有Kernel相同；第二批起默认从seed z出发，并增加时空路径与三角形接受检查和拆分，见下节。成功时提交位置、速度`(x-x0)/h`、`previousPositions=x0`与World时间。
8. 源点预筛：每次调用接触核前，只保留位于目标图包围盒外扩h内的源点。被去掉的源点不可能有活跃目标边，求和顺序不变，所以结果逐位不变。
9. 局部组遍历顺序：泛化接触核按组根索引升序遍历局部组。原266实现遍历`Dictionary.values`，Swift按每个表的存储地址播种，同一源点有两个以上局部组时顺序不确定；首批最后一次W2里legacy在同一进程40次重复调用中对round和notes两组夹具各出现2种行顺序，第二批重跑时各为1种（顺序随每次运行的地址种子变化），泛化实现始终只有1种。单组源点的运算顺序与原实现相同，W2逐位相同；多组源点只改变组的求和顺序。
10. 线程与逐位比较：Accelerate稀疏Cholesky默认多线程，数值结果不可逐位复现。在一个notes固定支撑加grab的诊断夹具上，两个相同的Kernel在同一进程内从第2个子步起就有75个粒子位置不同（`57206f6`原Kernel同样如此，最早第0个子步即有差异）；设`VECLIB_MAXIMUM_THREADS=1`后24个子步全部逐位相同。因此WorldTests在`main`开头设该环境变量，W1另含「Kernel对自身副本逐位相同」的线程对照；D2 runner同样单线程运行，CPU时间是单线程时间。
11. 质量：`two-ball/calculate-normal-mass.py`是270脚本`calculate-notes-normal-mass.py`按形状参数化的版本，公式不变；对notes运行时与270的`notes-normal-asset-values.json`逐字段相同。round结果见`two-ball/round-normal-asset-values.json`。

## 第二批：移动外部几何的可行起点与整段原子提交

外部几何运动：`KinematicPolyline`增加分段线性关键帧`keyframes`，`offset(at:)`给出固定尺寸平移W(t)，首个关键帧之前与最后一个之后保持不变，空表即静止。World保存已提交的`obstacleTime`与`obstacleOffsets`，它们只和物体状态一起写入。共线拆分节点与权重在形状坐标下构造，平移时整体加W，权重不变。段内外部几何取W0到W1的直线，即关键帧折线在该段的弦；D1的停止时刻1.0s落在第240个子步末（累加舍入量级）。

段算法`World.advanceSegment`，对物理时间段[t0,t0+h]：

1. `var trial = self`保存完整起点状态（各球位置、速度、previousPositions、fill与充气参考、World时间、外部几何时间与偏移），在trial上更新充气参考。
2. 真实无约束预测y取`globalInertialTarget`，即x0+v0·h·damping+g·h²，固定点y=x0。
3. seed z（`feasibleSeed`）：初值z=y。每轮在全部物体的共享索引空间对时空线性路径(x0,W0)→(z,W1)做相对CCD：球边对外部几何未拆分边（两侧都带本段位移，外部节点位移为W1-W0）、跨球边对、同球非邻边（自接触开启时），以及边界点对地面的线性根。Kernel只新增`BoundaryCCD.earliestContactEvent`，它与`earliestContactFraction`使用同一套边对过滤与容差，另外返回到达的点与边；W17核对两者分数相同。无事件时检查每球`feasiblePredictionScale(x0,z-x0)==1`，通过即得z。有事件时在接触分数t处取边参数s与单位法向n，n指向点在t之前所在的一侧（`c(τ)=cross(b-a,p-a)`在t处导数的反号，导数为0时取起点符号），加入约束`n·[(z_p-x0_p)-(1-s)(z_a-x0_a)-s(z_b-x0_b)]≥0`，已知位移（外部节点、固定点）移到右端；地面约束为`z_p.y≥x0_p.y`。随后对全部已加约束求`min Σ m_i|z_i-y_i|²/2`，固定自由度不参与：每行在质量度量下归一，化为最小距离问题，用Lawson-Hanson NNLS在其Gram矩阵上精确求解（Lawson与Hanson第23章），NNLS残差为0即约束矛盾的证书，报`seedInfeasible`。其余失败：Cholesky失败或在迭代上限内不终止报`seedSolverFailed`，轮数用尽报`seedBudgetExhausted`，起点已接触报`seedStartInContact`，三角形不可行报`seedTriangleInfeasible`。这些都只说明本原型在该段没有找到候选，不说明物理上无解。
4. 从z做Newton，island、Schur、线搜索与收敛判据与首批相同；惯性目标仍为y，外部几何固定在W1，线搜索CCD中外部节点位移为0。
5. 接受检查：终点有限，各球拓扑合法，跨球与外部折线边不相交且球边界点不在外部多边形内，地面以上；完整时空路径(x0,W0)→(x,W1)的相对CCD无事件；`feasiblePredictionScale(x0,x-x0)==1`。
6. 全部通过才把位置、速度`(x-x0)/h`（固定点速度0）、`previousPositions=x0`、充气参考、World时间t0+h、外部几何时间与偏移W1写入trial并一次赋回self；任一步失败直接返回冻结记录，self不变。
7. 失败的段替换为两个h/2子段，推进同一物理时间，局部h进入惯性、冻结F0黏性、阻力与W(t)；最多`maxSplitDepth=3`层。最深一层仍失败则返回该最短子段的冻结记录（起点状态、y、z或x0、W0与W1、全部seed约束、未解决的事件pair、深度），停止本次step；同一step中已接受的前序子段保留。不搬点、不夹速度、不进旧退避。

静止外部几何与地面也走同一算法。`WorldConfiguration.newtonStart=.committedStart`保留首批的「外部几何先到W1、从x0做Newton」路径，并在x0对W1不合法时报`infeasibleStart`；它只用于W1的Kernel逐位对照和W13朴素基线。

实现选择：

- 每轮只加最早一个事件的约束，与合同一致；约束集合只增不减，每轮都从y重新投影，不从上一轮z累积。
- 约束右端为0，即不允许消耗起点已有的法向间隙，而不是把外部几何本段平移设成0；平行直墙时约束退化为接触点沿法向至少跟上墙。z在该约束上的间隙一阶等于起点间隙，W14中z的外部间隙为4.999999999999e-6m，起点为5e-6m。
- 投影只移动被约束的自由度，所以z可以局部很扭曲；它只作Newton起点，不提交，也不替换y，但材料三角形仍须沿x0→z可行。
- 外部功`W_ext=Σ_k ∂E/∂W_k(x1,W1)·(W1-W0)`：`∂E/∂W_k`是E_AW的精确梯度在该外部几何全部平移节点上的和，按段末状态取值，与隐式Euler中接触力的取值一致；平移下它等于外部节点梯度之和点乘段位移。每段另记阻力耗散`Σ F_drag(x1)·(x1-x0)`与材料黏性耗散（含耗散项与不含耗散项的目标梯度之差点乘位移，再减去阻力部分）。储能`storedEnergy`是隐式目标去掉惯性、阻力与黏性项后的全部能量（材料、共享腔、knot、grab、自接触、跨球、外部与地面接触）。残差`ΔKE+ΔΠ+D_drag+D_mat-W_ext`包含隐式Euler的数值耗散，不要求闭合，只报告。
- `endStateViolation`增加「球边界点在外部多边形内」判定（首批只查边相交），与初态合法性判定一致。
- `seedRoundBudget=128`与`maxSplitDepth=3`是原型输入；本批全部运行中seed每段最多用11轮。
- step对子步不是整帧原子：每个子段各自原子，某子段失败时同一step里已接受的前序子段保留，冻结记录给出失败子段的起点。W16的失败发生在第一个子段，因此整帧状态逐位不变。

## Kernel.swift最小重构

`MaterialTriangle`、`GlobalEnergySystem`、`GlobalEnergyRow`、`GlobalLowRankRow`、`GlobalEnergyJacobianEntry`、`GlobalSparsePattern`、`SparseSolveResult`、`SparseSymmetricKey`及`makeGlobalEnergySystem`、`globalEnergy`、`solveSparsePositiveDefinite`、`updateActiveInflationReference`、`topologyIsValid`、`materialTriangles`、`cpuSeconds`、`globalMaterialCorrectionTolerance`由private改为internal。`makeGlobalSparsePattern`拆为「按`patternIndex`顺序生成rowDOFs」与「由rowDOFs建pattern和symbolic分解」两段；`feasiblePredictionScale`增加显式positions参数；惯性目标计算抽成`globalInertialTarget(h:gravity:)`，运算与原式相同。`BoundaryIntegratedContact.evaluate`泛化为源点集合（每点`kappa_q`）对`TargetGraph`的核心函数，原签名保留为包装：源点为原顶点顺序，`kappa_q=mu*w_q/(2h)`按原式计算，排除incident边。`BoundaryCCD`新增按显式边表与owner过滤的`earliestContactFraction`，原`earliestContact`未改。KernelTests 59/59，全部数值输出行与重构前逐行相同（`math/kernel-tests.log`）。第二批只新增`BoundaryCCD.earliestContactEvent`，原有函数未改，KernelTests日志逐行不变。

## 数学门

编译：`swiftc -swift-version 6 -O -warnings-as-errors -framework Accelerate Kernel.swift World.swift WorldTests.swift`，另加`probe/AssetAdapter.swift`、`probe/Metrics.swift`与两个共享参考适配器以读取真实资产；`math/run-math.sh`重建KernelTests、WorldTests与六个红控并写日志。结果`math/green.log`：17/17通过。任务单中移动边界的W12至W15在本文件编为W13至W16，因为W12已是首批的岛合并门；隧穿夹具编为W17。W1改用`.committedStart`与Kernel逐位对照（Kernel从x0出发），其余门都走默认seed路径；W12在seed路径下结果与首批逐位相同（该夹具y=x0且无事件，z=y=x0）。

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
|W13 朴素基线（任务W12）|16点正多边形扇形体，半径5mm，每点0.1g，mu=60，静止；左侧直墙面距最左点0.5h，以0.2m/s沿+x平移，本段前进0.833mm；`maxSplitDepth=0`|外部几何放到W1时x0不合法，从x0的Newton不能给出可提交结果，朴素step不推进；同场景seed可推进|x0对W1报`obstacleIntersection`；从x0的Newton `stalled`；朴素step报`infeasibleStart`且状态逐位不变；允许拆3层时仍在深度3报`infeasibleStart`；seed版本收敛，4轮3条约束，终点2条外部行，最小间隙7.49e-6m，接触点前移0.8358mm（墙0.8333mm）|
|W14 seed性质（任务W13）|同一扇形体以(-0.05,0.01)m/s迎向墙，tau=0.04；墙0.2m/s；单段|z终点与(x0,W0)→(z,W1)全程严格正间隙；z不提交；提交值是以y为目标的能量驻点；另一可行起点得到同一结果|4轮3条约束，z与y最大差1.04mm，z的外部间隙4.999999999999e-6m，路径无事件，三角形可行；提交值与z最大差0.935mm，速度与previousPositions逐位按`(x-x0)/h`与x0写入，从z调用`solveSegment`逐位复现提交值；以y为目标的梯度范数在x处4.4e-10、在z处1.56，把目标错换成z时在x处为0.0104；整体随墙平移的起点路径无事件，5次outer收敛，与seed结果最大差3.7e-12m|
|W15 持续推进（任务W14）|16点正多边形半径10mm，每点1g共17g，mu=60，tau=0.04，零重力无阻力，静止；墙从间隙0.5h起以0.2m/s推120个子步（60帧）|每段接受，间隙恒正，无交叉反向；接触中接触侧边界速度等于墙速，质心速度趋近墙速；报告外部功与各能量项|120个子步全部接受，0次拆分，最小外部间隙4.70e-6m，seed每段最多4轮3条约束；接触持续第1至4帧（8个子步），接触侧边界速度与墙速相对偏差不超过0.19%；质心速度依次0.141、0.199、0.222、0.226m/s后分离，末值为墙速的1.129倍，分离后间隙逐帧增大到11.7mm；W_ext=7.679e-4J，与`M·v_end·v`=7.679e-4J相对差1.0e-5；ΔKE=4.336e-4J，ΔΠ=-4.6e-7J，材料耗散1.900e-4J，阻力0，残差-1.447e-4J（数值耗散，约为外部功的19%）|
|W16 原子性与失败（任务W15）|10mm×1mm纯边界窄条（10个点全部在边界上），上下两块平板间隙各0.5h，各以1.5m/s相向；fill设为0.7|seed约束矛盾，报seed失败；世界状态逐位不变；产出冻结失败记录|报`seedInfeasible`；拆3次，最短失败段h=5.21e-4s（每板移0.78mm，大于窄条半厚0.5mm）；位置、速度、previousPositions、fill、World时间、外部几何时间与偏移逐位不变；冻结记录含起点、y、W0与W1、11条约束与未解决pair：下边点2对上边7-8的自接触约束，法向(0,-1)，与两板对上下边点的法向约束一起矛盾|
|W17 隧穿夹具|1mm×20mm竖直纯边界窄条静止；1mm厚平板从其左侧0.5mm处起，本段沿+x移动3mm，终点完全越过窄条|板静止于W1时检查看不到接触，只有带外部几何本段位移的相对CCD能检出；推进后窄条不留在板后|板静止于W1时CCD无事件、终点无相交；相对CCD在t=1/6检出，与`earliestContactFraction`同值；step接受（Newton预算用尽的`completed`），seed 11轮10条约束，0次拆分，窄条全部点在板面右侧，最小间隙7.1e-6m，13条外部行|

W10的端部效应：地面对底边每个顶点按整份`w_i`计数，两端角点的`w_i`包含相邻侧边第一段的一半；`I(W→A)`只在外部节点落在球边界h以内时计数。对齐时外部节点恰好位于两端角点正下方，两端各补足一份，两项积分都等于`(L+s)b(d)`，比值为1；节点错开半个间距时底下只有20个节点，`I(W→A)`少一份`s b(d)`，比值为41/42；外部加密一倍时`I(W→A)=20.5 s b(d)`，比值83/84。这是有限采样与角点权重的差，不是尺度错误；合同只要求在等弧密度平边的限定条件下同尺度。

## 红控

每个红控在`$TMPDIR`复制`World.swift`做单点改错，`.diff`与日志在`math/`，正式代码不含故障。第二批按当前`World.swift`重生了R1、R2、R5的diff（只有行号变化），计数随门数变为17。R4保留seed计算只把z换成x0，是为了在`-warnings-as-errors`下编译。

|红控|故障|变红的门|
|---|---|---|
|R1|`crossContact`只算`I(A→B)`，删去`I(B→A)`|W3（E(A,B)=7.857e-6对E(B,A)=7.950e-6）、W6（相对差1.04），15/17|
|R2|两个方向的目标图都把源球自身的环并入|W6（多计A自接触，相对差0.0745），16/17|
|R3|`relativePath`把外部几何放在W1且本段位移为0，即按W1静止检查路径|W17（相对CCD无事件）；W13至W16也变红，因为这些夹具的x0对W1已接触，seed报`seedStartInContact`无法推进；12/17|
|R4|seed照常计算，但Newton从x0出发（`z=x0`）|W13（seed版本`stalled`）、W14（`stalled`）、W15（第0帧`stalled`）、W17（`stalled`），13/17|
|R5|`pairShearModulus`改为算术平均|W6（mu_B→∞时比值2.5e11而非1），16/17|
|R6|段失败时先把外部几何时间与偏移写成W1再拆分（部分提交）|W13（朴素step失败后状态改变）、W16（失败后状态不再逐位不变），15/17|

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

## 动态D1：直墙推一只round

冻结输入：`Resources/meshes/round.balloonmesh`，normal材料态，零重力，271组合（同D2），每球30.649830g，空气阻力系数0.020811809（D2的`two-ball/round-normal-asset-values.json`），tau=0.04s，dt=1/120s，每帧2子步，outer预算8，CCD系数0.9，`maxSplitDepth=3`，`seedRoundBudget=128`，外部拆分间距5e-3m。直墙是矩形，右侧面竖直，距round最左点20mm，y方向覆盖round包围盒中心上下各0.5m，厚0.05m；关键帧t=0偏移0，t=1.0s偏移(v·1.0s,0)，之后静止；再观察1.0s，共240帧。v取0.3与1.0m/s。runner `wall-push/run-wall-push.sh`从`b0daa7b`提取Kernel与World编译，单线程运行。接触侧边界点指与墙面x距离小于h的边界点；局部压扁用去刚体形变，即质量加权最佳刚体拟合后的RMS与单点最大值（后者同时记录该点是否在质心的墙侧）。

|量|0.3m/s|1.0m/s|
|---|---|---|
|接触帧（连续段）|8至14|3至8、43至56、68至120|
|两段接触之间的最小间隙|只有一段|3.7e-4m、1.77e-5m|
|stopReason|480个子步全部converged|478个converged，2个completed（Newton预算用尽后通过接受检查）|
|拆分次数|0|0|
|每子步seed最多轮数/约束数|4/3|8/7|
|有seed约束的子步数|4|18|
|最大外部行数|13|30|
|接触中最小外部间隙|6.01e-6m|5.21e-6m|
|质心速度峰值（墙速倍数）|0.340m/s（1.134）|1.118m/s（1.118）|
|墙停时（第120帧）质心速度|0.281m/s|1.002m/s|
|最长接触段去掉前5帧后的质心速度|接触段只有7帧，不适用|0.9988至1.0038m/s（第73至120帧）|
|接触侧边界速度与墙速最大偏差（去掉每段首帧）|5.8%（第9帧，3个接触点平均0.2826m/s；第10至13帧不超过0.03%）|0.26%|
|每段首帧接触侧边界速度|0.0023m/s（第8帧末刚接触）|0.925、0.835、0.997m/s|
|去刚体形变RMS峰值（帧）|0.561mm（f11）|2.91mm（f48）|
|去刚体单点最大位移峰值（帧）|2.35mm（f11，墙侧）|7.52mm（f48，墙侧）|
|最小三角面积比|0.941|0.860|
|自交叉/墙交叉/三角反向|0/0/0|0/0/0|
|墙停时外部间隙|11.9mm（未接触）|8.8e-6m（接触中）|
|墙停后外部间隙|逐帧增大，末帧197.7mm|逐帧增大，末帧761.0mm|
|末帧质心速度|0.235m/s|0.597m/s|
|末帧自转角速度|-0.395rad/s|0.120rad/s|
|累计外部功/墙停后外部功|3.154e-3/0J|5.161e-2/0J|
|累计阻力耗散/材料耗散|1.018e-3/8.45e-4J|3.095e-2/8.80e-3J|
|末帧动能/储能|8.75e-4/5.8e-11J|5.46e-3/3.4e-12J|
|能量残差（数值耗散）|-4.16e-4J（外部功的13.2%）|-6.39e-3J（外部功的12.4%）|
|CPU总计/单帧最大（单线程）|3.18/0.027s|3.38/0.032s|

判读，只限此场景：

- 两种速度下每个子步都通过seed、Newton与完整时空路径接受检查，没有stall、没有拆分、没有seed失败，0交叉0反向，接触中外部间隙始终为正（最小约0.5h）。seed只在部分接触子步给出1至7条约束（0.3m/s共4个子步，1.0m/s共18个，集中在每段接触开始的几帧），其余子步z=y已可行。
- 0.3m/s：墙在第8帧末碰到静止的球，一次冲击约6帧（50ms）。接触中接触侧边界点随墙以0.300m/s前进，接触侧局部压扁（单点去刚体位移峰值2.35mm，RMS峰值0.56mm），随后球以墙速的1.134倍先行离开；阻力使球减速，墙停前两者间隙最小仍有11.9mm，没有再接触。墙停后球继续前进，间隙逐帧增大。因此0.3m/s下「持续推进」只表现为一次冲击后球先行，不是持续贴墙推进；这个恢复量级与D2的恢复系数约0.13同类，未分解。
- 1.0m/s：墙在第3帧接触，冲击后球以墙速的1.118倍先行，阻力（与速度平方成正比）使球在第43帧与第68帧两次被墙追上；第68至120帧连续52帧接触，外部行1至8条，质心速度保持在0.9988至1.0038m/s，接触侧边界速度与墙速偏差不超过0.26%，局部压扁的去刚体单点位移峰值7.52mm（f48）。墙在第120帧停止后球凭动量离开，间隙逐帧增大，此后只受阻力减速到0.597m/s。
- 墙停后外部功为0，外部功只在接触帧出现。能量残差为负，约为外部功的12%至13%，是隐式Euler在接触冲击中的数值耗散，未与材料黏性分解。
- 接触无摩擦；球的自转来自法向力不过质心，没有切向耗散，不代表贴墙滚动的产品观感。

## 限制与未验项

- 外部几何只实现了固定尺寸平移；角点撞球边中段、窗口resize（积分权重变化与几何功）、圆角外包折线、首次压入、合法孔内物体都未实现。静止折线与地面在W1至W12之外没有动态运行，D1只有直墙平移一种外部几何。
- 拆分只在失败夹具中触发（W13允许拆3层的朴素基线、W16），所有成功运行都没有拆分，所以「拆分后局部h进入惯性、耗散、阻力与W(t)」只有代码路径，没有正面结果检验。
- seed每轮只加一个事件，D1每子步最多8轮；多物体密排、角点或窗口resize下的轮数与成本未测。投影只移动被约束的点，三角形不可行时只能拆分；本批所有运行都没有出现`seedTriangleInfeasible`。
- W16的矛盾由两板对上下边点的法向约束与窄条自接触约束共同构成，不是单点被两板直接夹住的最小构型。
- 能量残差含隐式Euler数值耗散，W15约为外部功的19%，D1约12%至13%，未分解。
- step对子步不是整帧原子，失败时同一step里已接受的前序子段保留。
- D2只有两只同朝向round、零重力、对称速度一种构型；没有斜碰、不同形状、孔内物体、密排或持续挤压释放。
- 岛合并只在W12一个夹具上触发；D2的联合island都来自初始宽相，合并0次。
- 单线程运行下的CPU时间只是原型成本记录，不是App性能。
- 质量为1.x标准态构造值，只说明与270同口径；附加质量与阻力系数`Cd=0.47`对round充气全过程未标定。

## 复现

- 数学门与红控：`bash data/investigations/rehaul-2026-09/behavior-prototype/world-contact-2026-09-23/math/run-math.sh`，本机约2.4min（含8次编译）。
- D1：`bash data/investigations/rehaul-2026-09/behavior-prototype/world-contact-2026-09-23/wall-push/run-wall-push.sh [0.3|1.0]`，从`b0daa7b`提取Kernel与World编译，两种速度合计约24s；输出`wall-push/results-{0.3,1.0}.ndjson`（首行为header，其后每帧一行，边跑边追加）与`wall-push/run-{0.3,1.0}.log`，失败时另写`wall-push/failure-{0.3,1.0}.json`（本次未失败）。摘要：`python3 data/investigations/rehaul-2026-09/behavior-prototype/world-contact-2026-09-23/wall-push/analyze-wall-push.py`，生成`wall-push/wall-push-summary.json`。
- D2：`bash data/investigations/rehaul-2026-09/behavior-prototype/world-contact-2026-09-23/two-ball/run-two-ball.sh [a|b]`，从`6039100`提取Kernel与World编译，两变体合计约15s；输出`two-ball/results-{a,b}.ndjson`（首行为header，其后每帧一行，边跑边追加）与`two-ball/run-{a,b}.log`，失败时另写`two-ball/failure-{a,b}.json`（本次未失败）。
- 摘要：`python3 data/investigations/rehaul-2026-09/behavior-prototype/world-contact-2026-09-23/two-ball/analyze-two-ball.py`，生成`two-ball/two-ball-summary.json`。
- round质量：`python3 data/investigations/rehaul-2026-09/behavior-prototype/world-contact-2026-09-23/two-ball/calculate-normal-mass.py round`。
