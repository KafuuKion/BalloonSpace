# 2.x有限预算柔性约束内核

2026-09-21，标识`codex/v2-behavior-kernel`。本目录记录独立Swift2D短原型的模型、API、测试证据与已知边界。它没有接入`Sources`、`Tests`或`Package.swift`，也没有改动1.x产品。

## 模型决定

状态由`ParticleState.positions/previousPositions/velocities/inverseMasses`组成，单位分别为m、m、m/s、kg^-1。`ReferenceShape.restPositions`是固定的材料边参考，不是每帧动态目标。2026-09-21的`candidate-normal-slack`候选明确选择资产normal形态作为「可编辑形状的无应力参考」；这是行为模型选择，不声称等于真实乳胶的天然无应力态。后续「共同充盈参考几何」仅作为独立实验：它撤销此前「fill只决定面积」的原型假设，让fill同时选择局部面积与剪切参考度量，但仍不插值、投影或重写实际粒子位置。

材料边的拉伸支使用`EA/(2*l0)*(l-l0)^2`，因此XPBD距离约束柔度为`l0/EA`。膜与颈边只承受拉伸：累计乘子投影到`lambda<=0`，压缩时不产生顶开力；若同一轮其他约束把已激活的边压短，只施加投影后乘子的增量，使张力解除到0。结口边保持双向弹性。每个局部有符号转角使用`B/(2*lDual)*(theta-thetaRef)^2`，满强度柔度为`lDual/B`。这两个离散尺度因子用于避免单纯重采样改变整体软硬。有符号角由`atan2(cross,dot)`计算，角差跨`±pi`时取最短分支。

净面积按一个真实外环减去真实孔环计算。参考环方向固定面积符号，运行中若环翻转、自交、边塌成零长、孔穿出外环或环之间相交，本次积分直接返回失败。2026-09-21的启动诊断证实原单一边界面积行会在首轮只移动边界约50-60mm并立即翻转真实单元，因此当前候选用覆盖材料域的真实三角局部面积行替换该全局投影。三角`t`的有符号面积约束为`C_t=A_t-g_t(fill)`；`g_t`按该三角资产deflated、normal、max三态真实面积分段线性，三态各自求和严格等于全局`A_goal`。令`w_t=a0_t/sum(a0)>0`，局部柔度为`alpha_t=alphaA*w_t`，其中`alphaA`单位m³/N。局部能量为`sum((A_t-g_t)^2/(2*alphaA*w_t))`。它在面积误差按`w_t`均匀分配时退化为原总面积能量，其他变形下新增局部面积偏差能量，因此是明确的模型变化，不是原全局约束的代数改写。

诊断仍报告本构有效压力`(A_goal-A)/alphaA`。每个局部XPBD乘子给出`p_t=lambda_t/h²`，总求解压力报告`sum(w_t*p_t)`。局部面积梯度同时更新三角的边界点与内部点；全局边界面积行已移除。压力单位为N/m，属于2D有效压力，不表示真实均匀气压或气体输运已解决。有限迭代下本构压力与求解压力不要求逐位相同。

2026-09-21的「正向几何可行步长」候选为每次预测和约束行更新计算邻接材料三角的面积轨迹`A(t)=a+b*t+c*t²`。若`[0,1]`内首次触及既有正面积阈值，则位置增量与`deltaLambda`共同乘`0.9*t_first`；0.9是固定数值余量，不是材料或产品参数。速度/重力预测、distance、angle、triangle shape两行、triangle area、grab和ground全部使用同一机制。粒子到材料三角的邻接在初始化时预建，每个约束行只检查被移动点的邻接三角。诊断新增`feasibilityLimitedUpdateCount`与`minimumFeasibilityStepScale`，用于判断实际限制次数和最小施加比例。

`BoundaryCCD.earliestContact`是独立纯几何基础：给定起始positions与整个试探步的线性displacements，它枚举所有真实ring边，包括外环与孔之间，只排除共享实际顶点的拓扑相邻边。swept AABB先排除明显远离的边对；剩余边对由四次moving point vs moving segment求最早接触。每个orientation是时间fraction的二次式，使用稳定二次根并在根时刻验证point位于segment；orientation恒零时通过移动端点重合求共线区间首次重叠。坐标容差单位m，orientation容差单位m²，两者分别由该边对的相对长度与位移尺度乘机器精度得到，不复用`geometryTolerance`。输入在fraction=0已经接触、重叠或严格相交时返回0。当前材料三角正向可行步负责避免边退化；CCD仍自然把退化边当点处理，但未把极端退化运动扩成通用几何框架。候选边对热点中的swept bounds与长度尺度都直接按分量累积，不创建小数组、不使用key-path `map`；这一改写只做了36项结果回归，未另做benchmark循环。返回值只有fraction及两个`BoundaryEdgeID(ring,edge)`；它不施加接触响应、不改变Phi，也未被现有`step`或同步材料入口调用。

静态ring拓扑检查现在复用同一套分量纲segment contact口径：坐标界限使用m容差，叉积方向使用m²容差，两者都由当前边对的几何长度尺度乘机器精度得到。它不再把全局`geometryTolerance`同时当m和m²使用。treble release f51的真实夹具中，非相邻边最小正gap为1.70843e-10m、相关近零叉积为-2.94645e-12m²；新判据返回不相交，而严格异号穿越负控仍返回相交。这个改动不扩大物理间距，也不把零容差设为全局规则。

2026-09-21的「同步自接触」实验只在显式传入`selfContact: .barrier`时启用，默认`.disabled`保留无接触A/B。它对真实rings枚举唯一的非incident有向vertex-edge项，只排除vertex正好是edge端点的项，不使用旧环距、抓取状态、速度门或经验位移帽。固定激活距离`dHat=1e-5m`，刚度`kappa`取现有第一个`TriangleShapeConstraint.shearModulusMu2D`；没有形态约束时明确抛出`selfContactRequiresShapeModulus`。当前真实资产所有三角使用同一`mu2D`，因此「取第一个」是该原型的输入前提，不是通用分区材料规则。

距离`d<dHat`时，精确势能为`kappa*[-(d-dHat)²*log(d/dHat)]`。gradient使用point-edge距离的一阶导数；Gauss-Newton矩阵使用`kappa*b''(d)*JᵀJ`这一PSD近似。每个outer仍按当下位置重新枚举接触项，线搜索也重新计算精确势能，因此试探位置新进入激活区的项不会遗漏。2026-09-22起，活动接触行不再写入稀疏CSC，而与共享面积行一同进入小型Schur系统。

同步方向先应用材料三角正向可行比例，再把已缩放方向交给四端点线性`BoundaryCCD`；若命中，最终比例为`materialScale*0.9*contactFraction`。这里的0.9是固定数值余量，不是产品参数。`<=1e-7m`的微小末次更新也只有在材料比例和CCD比例都为1时才能直接接受；否则仍走可行缩步和精确Phi下降线搜。这个实验只阻止一次线性试探内的边界穿越并提供近距离排斥，不能保证非线性轨迹全局最优、消除停滞或处理球间接触、摩擦和地面。静态拓扑检查仍独立执行。

稀疏`K0`只含质量、材料、边、局部面积和抓取。它的CSC结构及Accelerate符号分解在单次`stepGlobalMaterialExperiment`内固定复用，不再随接触活动集合重建。旧动态pattern计数字段已移除，因为该结构不再存在；历史实现和性能证据仍保留在`dynamic-pattern-cache/`及其前置commit中。

同步自接触另提供显式`.areaWeightedBarrier`实验，旧`.barrier`保留作同一binary的A/B。每个有向vertex-edge项使用固定normal材料面积份额`A_v=sum(abs(A_triangle_normal)/3)`；份额由去重后的材料三角和`ReferenceShape.restPositions`在Kernel构造时计算，不读取当前变形面积或`inverseMass`。新能量为`E=mu2D*A_v*beta(d/dHat)`。复用现有距离屏障实现时，每个vertex的`kappa_v=mu2D*A_v/dHat²`，因此精确Phi、gradient和PSD系数都使用同一权重。没有正normal材料面积份额的ring顶点会明确抛出`selfContactRequiresMaterialArea`。`dHat`、CCD、共享面积、局部材料、质量和计算预算不变；该选项仍是原型接触能量尺度候选，不表示真实notes大力拖拽已经通过。

颈部横向量由根截面和唇截面的左右顶点距离分别给出，轴向量由两个截面中心的距离给出，因此整体旋转不改变读数。`NeckSpec`只描述测量拓扑。颈部与结口的动力学仍由调用方提供的局部边和转角约束表达，结口可用`.knot`高`EA`边形成近刚体；它们与膜、面积、抓取和地面在每轮XPBD迭代中共同求解，不在求解后移动顶点。

默认每帧`dt=1/120s`、2个小子步、每小子步8轮，线性速度阻尼率1.5s^-1。单组材料起点为膜`EA=20N`、颈`EA=6N`、结口`EA=100N`、膜`B=2e-4N*m²`、颈`B=5e-5N*m²`、`alphaA=5e-5m³/N`、抓取柔度`2e-5m/N`。fill为0时局部转角形态力为0；0到normal的0.5之间以`smoothstep(t)=t²(3-2t)`把有效B从0增加到原B；0.5到1保持原B。referenceAngle不随fill改变，rest边也不逐帧变化。本候选只改材料定义，面积柔度、EA、B、质量与积分预算均未搜索或改值。

2026-09-21的`candidate-local-shape`增加`TriangleShapeConstraint`，供probe用局部二维剪切形态约束替代角形态约束。参考三角`Dm=[X1-X0,X2-X0]`取自normal形态，当前`F=[x1-x0,x2-x0]*inverse(Dm)`，两条无量纲约束为`C1=(|f1|²-|f2|²)/2`及`C2=f1·f2`，柔度恒为`1/(mu2D*A0)`。它只惩罚局部各向异性与剪切，对平移、旋转和一致缩放为零能；膨胀反力仍来自面积与膜张力。三角形态不再额外乘fill的smoothstep：对`F=s*Fhat`，`C1/C2`按`s²`、能量按`s⁴`、无剪切参考附近的切线刚度按`s²`缩放，deflated小尺度本身已经降低方向支撑。probe使用`mu2D=membraneEA/sqrt(normalNetArea)`作为恒定尺寸化初值，不做参数搜索，并传空`angleConstraints`，不会叠加两套形态保持。angle测试路径仍保留原smoothstep语义。

同步global实验另提供显式`shapeEnergy: .compressionResistant`，用于与默认`.scaleInvariantShear`在同一binary做A/B。新选项以`E=mu*a_ref*(0.5*(||F||²-2)-log(detF))`完整替换旧形态能量，不叠加两套形态项。实现使用等价分解`Cs1=a-d`、`Cs2=b+c`、`q(J)=J-1-log(J)`：精确能量和gradient进入Phi与线搜；PSD矩阵加入两个`mu*a_ref*grad(Cs)*grad(Cs)^T`及`mu*a_ref/J²*grad(J)*grad(J)^T`，省略`q'(J)*Hessian(J)`，因此不是精确Hessian。`J<=0`仍在定义域外，并由既有材料正向可行步限制。新材料保持平移与旋转零能，但一致缩放相对当前共同参考产生反力；共同X、`mu2D`、normal边静息长度、共享压力、接触、质量和8个outer均不变。旧XPBD路径继续使用历史形态项。

「共同充盈参考几何」实验由`InflationReferenceGeometry`提供全部独立粒子的deflated、normal、max三态位置。每个小子步先按fill分段线性插值得到同一个`X(fill)`，再由它构造每个三角的`Dm`和有符号面积目标`g_t`。总`A_goal`直接等于这些`g_t`之和。膜边的normal rest、`mu2D`、质量、面积柔度、正向可行步和迭代预算不变。实际`x`只由动力学更新，不被复制或拉回`X(fill)`。

形态能量系数使用当前参考面积`mu2D*a_ref(fill)`。若参考整体缩小为`Dm=s*Dm0`，则约束对位置的梯度按`1/s`变化，而`a_ref`按`s²`变化，所以`mu2D*a_ref*|grad C|²`保持尺度一致。若错误地沿用normal面积，deflated端会被动放大为约`1/s²`的切线刚度。normal处`Dm`和`a_ref`都与此前固定normal实现完全相同。局部面积柔度的权重`w_t`仍固定为normal面积占比，因此没有同时改变面积误差分配。

构造Kernel时会解析检查deflated到normal、normal到max两段中每个材料三角的有向双倍面积二次式。端点及区间内可能存在的二次最小值都必须严格为正；任一段退化或反向会抛出`invalidReference`。这只验证参考路径，不保证实际动力轨迹不会停滞、非邻自交或发生压力归因问题。「共同充盈参考几何」是body展开与拖拽的限范围实验，不是产品模型；颈部仍须由求得的有效压力产生横向鼓起，不能把参考几何随fill变化当作该项验收通过。

2026-09-21的「同步材料能量」实验保留上述材料势能、共同X、目标、质量和原`step`，另提供`stepGlobalMaterialExperiment`。每个小子步构造独立惯性目标`y=xStart+h*vDamped+h²*g`，实际迭代从`xStart`开始。自由位置通过8个Gauss-Newton外层同步更新；每层显式组装`H=M/h²+JᵀWJ`与`-gradPhi`，用本机Accelerate稀疏Cholesky直接求解。固定点从自由DOF消元。全体方向先使用现有材料三角正向上限，再按1/2回退直至总`Phi`严格下降。若没有可下降步，保留最后接受位置并返回`stalled`，不会把未接受的惯性预测写回状态。

该入口只支持当前实验中的tension-only膜/颈边、双向knot边、triangle shape的C1/C2、局部triangle area及正柔度grab。非空angle、非空ground和零柔度grab会分别抛出明确的`GlobalMaterialExperimentError`，不会静默忽略。每个外层由`GlobalMaterialOuterDiagnostic`报告`energyBefore/energyAfter`、`acceptedStepScale`、`linearResidualNorm`、`relativeLinearResidual`和`cpuSeconds`。`GlobalMaterialStepResult.solverAreaPressureAvailable`固定为false，因为旧`solverAreaPressure`来自XPBD乘子，不能冒充直接能量求解的乘子压力。本构面积压力仍可读取，但局部面积应力不等于已建立共享气压。

同步实验在每次调用内预建自由DOF、`K0`固定CSC连接、各base row的数值贡献槽位并完成一次符号分解；8个外层只更新数值矩阵并做数值分解。所有可能的tension-only边都保留固定连接，即使当前inactive也会推进pattern索引，避免后续row写错槽位。活动接触不改变稀疏结构。符号句柄在本次调用结束时清理，不进入Kernel跨帧状态。

同步实验的`areaCoupling`显式取`.localCells`或`.sharedCavity`，默认保持`.localCells`。共享模式移除全部局部cell面积row，只使用全腔净面积能量`U_A=(A-A_goal)²/(2*alphaA)`；`A`为外环减孔，`A_goal`仍是当前共同X各三角目标面积之和。`K0`只含mass、edge、shape和grab，组装时直接保留不含接触与共享面积的`baseGradient`。每个活动接触和共享面积各形成一条低秩行，使用原精确一阶系数和PSD二阶正系数。求解器分解`K0`一次，求`z=K0^-1*baseGradient`与各列`U=K0^-1*Jᵀ`，再解`S=W^-1+JU`。小系统只做`Dii=1/sqrt(Sii)`的严格等价对角尺度变换，不加正则、截断或二阶帽，最后以`delta=-z-U*lambda`回代。共享面积只作为小系统的一行，不再另做原秩一修正。

共享模式的2D有效压力为`p=(A_goal-A)/alphaA`，单位N/m。它通过实际净面积gradient作用于整个外环与孔环，不移动实际顶点到参考位置，也不直接搬动颈参考。`solverAreaPressureAvailable`仍为false；该实验检验全腔共享面积压力，不等同于真实气体输运已经解决。

同步Gauss-Newton的数值停止口径固定为：先计算本次未限步修正的材料三角正向可行比例；当全体自由粒子的最大修正长度`<=1e-7m`且完整步可行时，施加该完整微小修正，记录实际trial Phi与`acceptedStepScale=1`，然后记为`converged`，不再要求Phi在浮点表示下严格下降。这样低速自由运动仍会把每个微小惯性步写回位置和速度。若微小方向受几何限制，仍进入原有可行缩步与严格下降线搜；超过该精度且线搜找不到严格下降时仍记为`stalled`。exact-zero gradient继续在求解前直接结束。最终微小更新的Phi可能有舍入级涨幅；`1e-7m`是0.1微米的本次增量停止精度，不是最终位置或能量误差的严格上界，也不改变材料、质量、步长或8外层预算。

参考三角允许顺时针或逆时针，`A0`取绝对面积；三个索引必须不同，`abs(det(Dm))`必须大于`1e-12m²`。运行时要求相对参考的`detF>1e-10`，退化或反射使整个积分返回`invalidTopology`。这是一项离散有效性检查，不是连续防翻转。约束直接更新三个独立物理粒子；真实资产的内部点必须有自己的positions、velocities、inverseMasses并进入三角循环，不能每步由边界MVC插值后忽略链式力。边界碰撞与neck读数仍由真实膜环节点承担。

## 最小API

调用方创建`Vec2`数组、inverse mass、一个外环与零到多个孔环、固定rest边、固定referenceAngle、三态真实净面积构成的`FillCurve`及可选`NeckSpec`。以下是签名摘要，确切定义在`../Kernel.swift`。

```swift
var kernel = try Kernel(
    state: ParticleState(positions: initial, velocities: velocities, inverseMasses: inverseMasses),
    reference: ReferenceShape(
        restPositions: materialReference,
        rings: rings,
        distanceConstraints: edges,
        angleConstraints: bends,
        fillCurve: FillCurve(deflatedArea: area0, normalArea: areaNormal, maxArea: areaMax),
        neck: neck,
        triangleConstraints: shearTriangles,
        triangleAreaConstraints: areaTriangles,
        inflationReferenceGeometry: InflationReferenceGeometry(
            deflatedPositions: deflatedAllParticles,
            normalPositions: normalAllParticles,
            maxPositions: maxAllParticles
        )
    ),
    parameters: KernelParameters()
)
kernel.setFill(0.5)
kernel.setGrab(GrabConstraint(vertex: pickedVertex, target: target))
let result = kernel.step(dt: 1.0 / 120.0, substeps: 2, iterations: 8, gravity: Vec2(x: 0, y: -9.81), ground: Ground(y: 0))
let globalResult = try kernel.stepGlobalMaterialExperiment(dt: 1.0 / 120.0, substeps: 2, gravity: Vec2(x: 0, y: -9.81), areaCoupling: .sharedCavity, selfContact: .areaWeightedBarrier, shapeEnergy: .compressionResistant)
let boundaryContact = BoundaryCCD.earliestContact(positions: x, displacements: delta, rings: rings)
```

fill口径固定为0=`deflated`、0.5=`normal`、1=`max`。提供`InflationReferenceGeometry`时，区间内先插值全部参考位置，再由这些位置计算三角`Dm`和面积目标；不提供时保留固定normal形态度量及`TriangleAreaConstraint`的三态标量插值。`StepResult`返回最终positions、velocities、failure、diagnostics和整步耗时。`KernelDiagnostics`字段没有变化，包含`actualNetArea`、`areaGoal`、`areaResidual`、`constitutivePressure2D`、`solverAreaPressure`、可选neck、几何有效性、最后小子步的三类约束乘子、`feasibilityLimitedUpdateCount`、`minimumFeasibilityStepScale`、完成的小子步数与每步迭代数。固定点由`inverseMass=0`表达。`KernelParameters`现只含`areaCompliance`、`dampingRate`和`geometryTolerance`。probe的固定normal-Dm诊断只在临时副本中把Dm固定为normal，同时继续使用动态`a_ref(fill)`和同一动态面积目标，避免同时改变两个因素；它不是公开模式。

## 已实测

测试先写在`KernelTests.swift`，首次编译因`Kernel.swift`尚不存在而失败，证据见`red.log`。这只记录初始编译状态，不是回归红灯，也不证明断言有效。此前各阶段负向控制见同目录已有日志。局部面积候选为18通过、0失败；临时副本只反转第3点面积梯度，真实变为14通过、4失败，证据见`local-area-red-green.log`。正向可行步候选为20通过、0失败；临时副本禁用可行步后，线性/二次根测试与lambda同步回归真实变为18通过、2失败，证据见`feasible-step-red-green.log`。

此前30项测试验证了最大自由修正`<=1e-7m`时结束outer，但该版本丢弃候选更新，证据见`global-stop-tolerance-red-green.log`。后续设计纠正把解析49.5nm弹簧测试改为断言完整修正后的解析位置，并新增零阻尼、零外力自由粒子以4个小子步保持速度并累计位移的回归；丢弃更新的版本真实为29通过、2失败，修正后31通过、0失败，证据见`global-stop-apply-red-green.log`。边界CCD新增5项测试，覆盖移动外环与孔边的解析首次时间及pair ID、起终点均分离但中途穿过、共线滑入与初始重叠、平行不相撞、共享顶点相邻边排除；空实现真实为33通过、3失败，完成后36通过、0失败，证据见`boundary-ccd-red-green.log`。同步自接触新增3项测试，覆盖势能与距离gradient、内力合力/力矩、近距离gradient响应及跨越方向的CCD限制。未完成接入的版本真实为37通过、2失败；临时移除接触gradient为38通过、1失败；临时禁用同步入口CCD也为38通过、1失败；完成实现为39通过、0失败，证据见`self-contact-red-green.log`。动态pattern缓存新增接触活动集合退出测试，并在原跨越测试中检查活动集合进入和稳定列表复用；只计数不复用的版本真实为38通过、1失败，完成后40通过、0失败，证据见`dynamic-pattern-cache/`。此前显著载荷的解析弹簧、固定粒子和exact-zero测试保持通过。全腔压力秩一符号证据见`shared-cavity-red-green.log`，固定稀疏槽位与全局右端符号证据分别见`global-sparse-cache-red-green.log`和`global-material-red-green.log`。约束持续要求越界时也可能在阈值附近停滞并留下较大面积残差。

静态segment分量纲修正的真实夹具为40通过、1失败，修正后41通过、0失败，证据见`static-intersection-tolerance/`。压缩材料先在旧形态能量下以趋近秩1能量发散判据实测41通过、1失败；新能量加独立有限差分、刚体、材料系数和显式global选择后为43通过、0失败，反转压缩gradient的临时副本为41通过、2失败，证据见`compression-resistant-shape/red-green.log`。面积加权接触新增权重尺度、精确能量有限差分、内力合力/力矩和端到端响应测试；只让PSD矩阵使用新权重而保留旧Phi/gradient的临时错误实现为44通过、1失败，完整实现为45通过、0失败，证据见`contact-energy-scale/red-green.log`。接触与共享面积分离求解新增1项直接组装对照，完整实现为46通过、0失败；故意反转`Jz`符号和漏掉接触行的临时副本均为43通过、3失败，新增对照都真实变红，证据见`contact-separated-solve/`。真实notes手势由独立probe另跑；本数学测试不构成实际失败已解决的结论。

一行复现命令：

```bash
cd /private/tmp/balloon-v2-kernel/data/investigations/rehaul-2026-09/behavior-prototype && swiftc -swift-version 6 -O -warnings-as-errors -module-cache-path /private/tmp/balloon-v2-global-module-cache-swift6 Kernel.swift KernelTests.swift -framework Accelerate -o /private/tmp/balloon-v2-global-tests-swift6 && /private/tmp/balloon-v2-global-tests-swift6
```

## 实测与推断边界

已实测的是独立数学关系、单个凸外环加简单孔、小规模地面/抓取/固定点、结口距离约束、单边张力、三角剪切与非法几何停止。原有15项未改容差或判据。真实round与treble的`candidate-local-shape`短跑由并行probe在独立run目录完成；在其产出前，不能从本单元测试推断三态轨迹、完整充放气、对侧约束拖拽、松手回弹、颈部同源鼓起或成本图已通过。新候选让round从324个独立粒子和550个三角、treble从382个独立粒子和620个三角进入求解，质量按参考三角面积分配到全部粒子；它与仅边界粒子的旧候选不是同运算量，成本结果不能直接归因于单一循环常数。

当前短原型假设一个外环，可有多个互不相交且位于外环内的孔。显式同步实验已有边界vertex-edge屏障与线性试探CCD，但原`step`仍没有这套响应；两者都没有球间接触、摩擦、喷流、GasNetwork或产品级失败恢复。地面是点级无摩擦半空间约束，且同步实验拒绝ground。固定预算后的软约束残差是候选误差，不等同于失败；非有限状态、环翻转、自交、孔外逃、材料约束几何退化、三角退化/反射和超门地面穿透会返回失败。`geometryTolerance`当前同时参与长度阈值及有向面积比较，量纲尚未拆分；本批只记录该限制，若真实短跑因此失败再按有量纲定义修正。

真实资产的fill曲线、材料rest边、各区`EA/B`和面积柔度仍需由round与treble短实验核对。若同一面积驱动力加柔软颈材料不能同时保形与产生有界的轴向/横向变化，应保留该最小反例并升级模型决定，不能加按fill插值的颈宽动画、全局目标位置拉回或分形状补丁。
