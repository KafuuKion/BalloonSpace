# 2.x有限预算柔性约束内核

2026-09-21，标识`codex/v2-behavior-kernel`。本目录记录独立Swift2D短原型的模型、API、测试证据与已知边界。它没有接入`Sources`、`Tests`或`Package.swift`，也没有改动1.x产品。

## 模型决定

状态由`ParticleState.positions/previousPositions/velocities/inverseMasses`组成，单位分别为m、m、m/s、kg^-1。`ReferenceShape.restPositions`是固定的材料边参考，不是每帧动态目标。2026-09-21的`candidate-normal-slack`候选明确选择资产normal形态作为「可编辑形状的无应力参考」；这是行为模型选择，不声称等于真实乳胶的天然无应力态。后续「共同充盈参考几何」仅作为独立实验：它撤销此前「fill只决定面积」的原型假设，让fill同时选择局部面积与剪切参考度量，但仍不插值、投影或重写实际粒子位置。

材料边的拉伸支使用`EA/(2*l0)*(l-l0)^2`，因此XPBD距离约束柔度为`l0/EA`。膜与颈边只承受拉伸：累计乘子投影到`lambda<=0`，压缩时不产生顶开力；若同一轮其他约束把已激活的边压短，只施加投影后乘子的增量，使张力解除到0。结口边保持双向弹性。每个局部有符号转角使用`B/(2*lDual)*(theta-thetaRef)^2`，满强度柔度为`lDual/B`。这两个离散尺度因子用于避免单纯重采样改变整体软硬。有符号角由`atan2(cross,dot)`计算，角差跨`±pi`时取最短分支。

净面积按一个真实外环减去真实孔环计算。参考环方向固定面积符号，运行中若环翻转、自交、边塌成零长、孔穿出外环或环之间相交，本次积分直接返回失败。2026-09-21的启动诊断证实原单一边界面积行会在首轮只移动边界约50-60mm并立即翻转真实单元，因此当前候选用覆盖材料域的真实三角局部面积行替换该全局投影。三角`t`的有符号面积约束为`C_t=A_t-g_t(fill)`；`g_t`按该三角资产deflated、normal、max三态真实面积分段线性，三态各自求和严格等于全局`A_goal`。令`w_t=a0_t/sum(a0)>0`，局部柔度为`alpha_t=alphaA*w_t`，其中`alphaA`单位m³/N。局部能量为`sum((A_t-g_t)^2/(2*alphaA*w_t))`。它在面积误差按`w_t`均匀分配时退化为原总面积能量，其他变形下新增局部面积偏差能量，因此是明确的模型变化，不是原全局约束的代数改写。

诊断仍报告本构有效压力`(A_goal-A)/alphaA`。每个局部XPBD乘子给出`p_t=lambda_t/h²`，总求解压力报告`sum(w_t*p_t)`。局部面积梯度同时更新三角的边界点与内部点；全局边界面积行已移除。压力单位为N/m，属于2D有效压力，不表示真实均匀气压或气体输运已解决。有限迭代下本构压力与求解压力不要求逐位相同。

2026-09-21的「正向几何可行步长」候选为每次预测和约束行更新计算邻接材料三角的面积轨迹`A(t)=a+b*t+c*t²`。若`[0,1]`内首次触及既有正面积阈值，则位置增量与`deltaLambda`共同乘`0.9*t_first`；0.9是固定数值余量，不是材料或产品参数。速度/重力预测、distance、angle、triangle shape两行、triangle area、grab和ground全部使用同一机制。粒子到材料三角的邻接在初始化时预建，每个约束行只检查被移动点的邻接三角。诊断新增`feasibilityLimitedUpdateCount`与`minimumFeasibilityStepScale`，用于判断实际限制次数和最小施加比例。

颈部横向量由根截面和唇截面的左右顶点距离分别给出，轴向量由两个截面中心的距离给出，因此整体旋转不改变读数。`NeckSpec`只描述测量拓扑。颈部与结口的动力学仍由调用方提供的局部边和转角约束表达，结口可用`.knot`高`EA`边形成近刚体；它们与膜、面积、抓取和地面在每轮XPBD迭代中共同求解，不在求解后移动顶点。

默认每帧`dt=1/120s`、2个小子步、每小子步8轮，线性速度阻尼率1.5s^-1。单组材料起点为膜`EA=20N`、颈`EA=6N`、结口`EA=100N`、膜`B=2e-4N*m²`、颈`B=5e-5N*m²`、`alphaA=5e-5m³/N`、抓取柔度`2e-5m/N`。fill为0时局部转角形态力为0；0到normal的0.5之间以`smoothstep(t)=t²(3-2t)`把有效B从0增加到原B；0.5到1保持原B。referenceAngle不随fill改变，rest边也不逐帧变化。本候选只改材料定义，面积柔度、EA、B、质量与积分预算均未搜索或改值。

2026-09-21的`candidate-local-shape`增加`TriangleShapeConstraint`，供probe用局部二维剪切形态约束替代角形态约束。参考三角`Dm=[X1-X0,X2-X0]`取自normal形态，当前`F=[x1-x0,x2-x0]*inverse(Dm)`，两条无量纲约束为`C1=(|f1|²-|f2|²)/2`及`C2=f1·f2`，柔度恒为`1/(mu2D*A0)`。它只惩罚局部各向异性与剪切，对平移、旋转和一致缩放为零能；膨胀反力仍来自面积与膜张力。三角形态不再额外乘fill的smoothstep：对`F=s*Fhat`，`C1/C2`按`s²`、能量按`s⁴`、无剪切参考附近的切线刚度按`s²`缩放，deflated小尺度本身已经降低方向支撑。probe使用`mu2D=membraneEA/sqrt(normalNetArea)`作为恒定尺寸化初值，不做参数搜索，并传空`angleConstraints`，不会叠加两套形态保持。angle测试路径仍保留原smoothstep语义。

「共同充盈参考几何」实验由`InflationReferenceGeometry`提供全部独立粒子的deflated、normal、max三态位置。每个小子步先按fill分段线性插值得到同一个`X(fill)`，再由它构造每个三角的`Dm`和有符号面积目标`g_t`。总`A_goal`直接等于这些`g_t`之和。膜边的normal rest、`mu2D`、质量、面积柔度、正向可行步和迭代预算不变。实际`x`只由动力学更新，不被复制或拉回`X(fill)`。

形态能量系数使用当前参考面积`mu2D*a_ref(fill)`。若参考整体缩小为`Dm=s*Dm0`，则约束对位置的梯度按`1/s`变化，而`a_ref`按`s²`变化，所以`mu2D*a_ref*|grad C|²`保持尺度一致。若错误地沿用normal面积，deflated端会被动放大为约`1/s²`的切线刚度。normal处`Dm`和`a_ref`都与此前固定normal实现完全相同。局部面积柔度的权重`w_t`仍固定为normal面积占比，因此没有同时改变面积误差分配。

构造Kernel时会解析检查deflated到normal、normal到max两段中每个材料三角的有向双倍面积二次式。端点及区间内可能存在的二次最小值都必须严格为正；任一段退化或反向会抛出`invalidReference`。这只验证参考路径，不保证实际动力轨迹不会停滞、非邻自交或发生压力归因问题。「共同充盈参考几何」是body展开与拖拽的限范围实验，不是产品模型；颈部仍须由求得的有效压力产生横向鼓起，不能把参考几何随fill变化当作该项验收通过。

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
```

fill口径固定为0=`deflated`、0.5=`normal`、1=`max`。提供`InflationReferenceGeometry`时，区间内先插值全部参考位置，再由这些位置计算三角`Dm`和面积目标；不提供时保留固定normal形态度量及`TriangleAreaConstraint`的三态标量插值。`StepResult`返回最终positions、velocities、failure、diagnostics和整步耗时。`KernelDiagnostics`字段没有变化，包含`actualNetArea`、`areaGoal`、`areaResidual`、`constitutivePressure2D`、`solverAreaPressure`、可选neck、几何有效性、最后小子步的三类约束乘子、`feasibilityLimitedUpdateCount`、`minimumFeasibilityStepScale`、完成的小子步数与每步迭代数。固定点由`inverseMass=0`表达。`KernelParameters`现只含`areaCompliance`、`dampingRate`和`geometryTolerance`。probe的固定normal-Dm诊断只在临时副本中把Dm固定为normal，同时继续使用动态`a_ref(fill)`和同一动态面积目标，避免同时改变两个因素；它不是公开模式。

## 已实测

测试先写在`KernelTests.swift`，首次编译因`Kernel.swift`尚不存在而失败，证据见`red.log`。这只记录初始编译状态，不是回归红灯，也不证明断言有效。此前各阶段负向控制见同目录已有日志。局部面积候选为18通过、0失败；临时副本只反转第3点面积梯度，真实变为14通过、4失败，证据见`local-area-red-green.log`。正向可行步候选为20通过、0失败；临时副本禁用可行步后，线性/二次根测试与lambda同步回归真实变为18通过、2失败，证据见`feasible-step-red-green.log`。

23项测试覆盖此前20项，并新增共同参考的零残差、动态`a_ref`抵消梯度尺度、normal处求解结果不变、参考插值路径区间内反向的解析拒绝，以及无`InflationReferenceGeometry`时非normal fill仍驱动原局部面积目标。临时副本故意把shape Dm固定为normal，同时保留动态面积目标和动态`a_ref`，共同参考测试实际变为21通过、1失败；恢复正确实现后为22通过、0失败，证据见`common-reference-red-green.log`。新增共同参考后曾让nil几何路径把局部面积目标停在normal，新测试在修复前实际为22通过、1失败，修复后为23通过、0失败，证据见`static-reference-fill-red-green.log`。可行步只维持材料三角正向，不能防非邻边或非邻三角自交；约束持续要求越界时也可能在阈值附近停滞并留下较大面积残差。

一行复现命令：

```bash
cd /private/tmp/balloon-v2-kernel/data/investigations/rehaul-2026-09/behavior-prototype && swiftc -O -module-cache-path /private/tmp/balloon-v2-module-cache-release Kernel.swift KernelTests.swift -o /private/tmp/balloon-v2-kernel-tests-release && /private/tmp/balloon-v2-kernel-tests-release
```

## 实测与推断边界

已实测的是独立数学关系、单个凸外环加简单孔、小规模地面/抓取/固定点、结口距离约束、单边张力、三角剪切与非法几何停止。原有15项未改容差或判据。真实round与treble的`candidate-local-shape`短跑由并行probe在独立run目录完成；在其产出前，不能从本单元测试推断三态轨迹、完整充放气、对侧约束拖拽、松手回弹、颈部同源鼓起或成本图已通过。新候选让round从324个独立粒子和550个三角、treble从382个独立粒子和620个三角进入求解，质量按参考三角面积分配到全部粒子；它与仅边界粒子的旧候选不是同运算量，成本结果不能直接归因于单一循环常数。

当前短原型假设一个外环，可有多个互不相交且位于外环内的孔。它没有膜自接触响应、球间接触、连续碰撞、摩擦、喷流、GasNetwork或产品级失败恢复。它会检测环自交、穿越与三角反射并停止，但不会在发生前做CCD。地面是点级无摩擦半空间约束。固定预算后的软约束残差是候选误差，不等同于失败；非有限状态、环翻转、自交、孔外逃、材料约束几何退化、三角退化/反射和超门地面穿透会返回失败。`geometryTolerance`当前同时参与长度阈值及有向面积比较，量纲尚未拆分；本批只记录该限制，若真实短跑因此失败再按有量纲定义修正。

真实资产的fill曲线、材料rest边、各区`EA/B`和面积柔度仍需由round与treble短实验核对。若同一面积驱动力加柔软颈材料不能同时保形与产生有界的轴向/横向变化，应保留该最小反例并升级模型决定，不能加按fill插值的颈宽动画、全局目标位置拉回或分形状补丁。
