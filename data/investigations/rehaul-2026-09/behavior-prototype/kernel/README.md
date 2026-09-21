# 2.x有限预算柔性约束内核

2026-09-21，标识`codex/v2-behavior-kernel`。本目录记录独立Swift2D短原型的模型、API、测试证据与已知边界。它没有接入`Sources`、`Tests`或`Package.swift`，也没有改动1.x产品。

## 模型决定

状态由`ParticleState.positions/previousPositions/velocities/inverseMasses`组成，单位分别为m、m、m/s、kg^-1。`ReferenceShape.restPositions`是固定的材料与局部形态参考，不是每帧动态目标。2026-09-21的`candidate-normal-slack`候选明确选择资产normal形态作为「可编辑形状的无应力参考」；这是行为模型选择，不声称等于真实乳胶的天然无应力态。三态顶点可用于不同场景的初始位置；fill只经`FillCurve`决定`A_goal`，不会插值或重写参考顶点。

材料边的拉伸支使用`EA/(2*l0)*(l-l0)^2`，因此XPBD距离约束柔度为`l0/EA`。膜与颈边只承受拉伸：累计乘子投影到`lambda<=0`，压缩时不产生顶开力；若同一轮其他约束把已激活的边压短，只施加投影后乘子的增量，使张力解除到0。结口边保持双向弹性。每个局部有符号转角使用`B/(2*lDual)*(theta-thetaRef)^2`，满强度柔度为`lDual/B`。这两个离散尺度因子用于避免单纯重采样改变整体软硬。有符号角由`atan2(cross,dot)`计算，角差跨`±pi`时取最短分支。

净面积按一个真实外环减去真实孔环计算。参考环方向固定面积符号与解析梯度，运行中若环翻转、自交、边塌成零长、孔穿出外环或环之间相交，本次积分直接返回失败。面积约束为`C=A-A_goal`，柔度`alphaA`单位m³/N；诊断同时报告本构有效压力`(A_goal-A)/alphaA`和最后一个小子步的XPBD面积乘子`lambdaA/h²`。充气时二者均为正，但有限迭代下不要求逐位相同。

颈部横向量由根截面和唇截面的左右顶点距离分别给出，轴向量由两个截面中心的距离给出，因此整体旋转不改变读数。`NeckSpec`只描述测量拓扑。颈部与结口的动力学仍由调用方提供的局部边和转角约束表达，结口可用`.knot`高`EA`边形成近刚体；它们与膜、面积、抓取和地面在每轮XPBD迭代中共同求解，不在求解后移动顶点。

默认每帧`dt=1/120s`、2个小子步、每小子步8轮，线性速度阻尼率1.5s^-1。单组材料起点为膜`EA=20N`、颈`EA=6N`、结口`EA=100N`、膜`B=2e-4N*m²`、颈`B=5e-5N*m²`、`alphaA=5e-5m³/N`、抓取柔度`2e-5m/N`。fill为0时局部转角形态力为0；0到normal的0.5之间以`smoothstep(t)=t²(3-2t)`把有效B从0增加到原B；0.5到1保持原B。referenceAngle不随fill改变，rest边也不逐帧变化。本候选只改材料定义，面积柔度、EA、B、质量与积分预算均未搜索或改值。

2026-09-21的`candidate-local-shape`增加`TriangleShapeConstraint`，供probe用局部二维剪切形态约束替代角形态约束。参考三角`Dm=[X1-X0,X2-X0]`取自normal形态，当前`F=[x1-x0,x2-x0]*inverse(Dm)`，两条无量纲约束为`C1=(|f1|²-|f2|²)/2`及`C2=f1·f2`，柔度为`1/(mu2D*A0)`。它只惩罚局部各向异性与剪切，对平移、旋转和一致缩放为零能；膨胀反力仍来自面积与膜张力。刚度与fill使用同一smoothstep，fill0为0，normal到max保持满强度。probe使用`mu2D=membraneEA/sqrt(normalNetArea)`作为明确尺寸化初值，不做参数搜索，并传空`angleConstraints`，不会叠加两套形态保持。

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
        neck: neck
    ),
    parameters: KernelParameters()
)
kernel.setFill(0.5)
kernel.setGrab(GrabConstraint(vertex: pickedVertex, target: target))
let result = kernel.step(dt: 1.0 / 120.0, substeps: 2, iterations: 8, gravity: Vec2(x: 0, y: -9.81), ground: Ground(y: 0))
```

fill口径固定为0=`deflated`、0.5=`normal`、1=`max`，区间内按面积分段线性。`StepResult`返回最终positions、velocities、failure、diagnostics和整步耗时。`KernelDiagnostics`包含`actualNetArea`、`areaGoal`、`areaResidual`、`constitutivePressure2D`、`solverAreaPressure`、可选`neck.axialLength/rootWidth/tipWidth`、`maxEdgeStrain`、`maxGroundPenetration`、`isFinite`、`ringOrientationValid`、`topologyValid`、最后一个小子步的`distanceConstraintMultipliers`与`triangleConstraintMultipliers`、完成的小子步数与每步迭代数。固定点由`inverseMass=0`表达。`KernelParameters`现只含`areaCompliance`、`dampingRate`和`geometryTolerance`；旧的放空角柔度倍数已由上述明确smoothstep语义替代。`ReferenceShape`末尾可传`triangleConstraints`，默认空数组，因此原候选不传三角时行为不变。

## 已实测

测试先写在`KernelTests.swift`，首次编译因`Kernel.swift`尚不存在而失败，证据见`red.log`。这只记录初始编译状态，不是回归红灯，也不证明断言有效。为验证新增算法测试确实能发现实现错误，`negative-control.log`记录了一个临时副本实验：只把面积解析梯度的方向反转，同一套12项测试真实出现3项断言失败；恢复正确梯度后同一构建12项全部通过。该检查点另经Debug、`-O`及Swift6严格警告构建，均为12通过、0失败，证据见`debug-green.log`、`release-green.log`与`swift6-green.log`。随后针对非环结口边和颈部转角短臂退化补回归，改前12通过、1失败，改后13通过、0失败，证据见`constraint-degeneracy-red-green.log`。新材料候选在旧实现上真实出现13通过、2失败，改后15通过、0失败，证据见`material-candidate-red-green.log`。三角剪切候选正确实现17通过、0失败；临时副本故意把`C1`对第3点梯度的一项减号改为加号后，有限差分断言真实判红为16通过、1失败，证据见`triangle-shape-red-green.log`。

17项测试覆盖：外环减孔且不依赖输入绕向、边与转角离散柔度、fill不改参考顶点、面积压力与乘子同号、孔边界受正压力向内、转角误差下降、规则12边形静态压力与独立边能导数在2%内一致、颈长宽旋转不变、抓取/固定点/地面共同求解、结口边在XPBD循环内恢复、自交环使整个积分失败、孔接触外环使整个积分失败、非环结口边或转角短臂塌缩使整个积分失败、膜与颈只承受拉伸而结口保持双向及张力乘子激活/解除、转角形态力随fill的smoothstep语义、三角两行解析梯度与有限差分一致及刚体/一致缩放零能与剪切回复、外环不动时内部三角反射使整个积分失败。

一行复现命令：

```bash
cd /private/tmp/balloon-v2-kernel/data/investigations/rehaul-2026-09/behavior-prototype && swiftc -O -module-cache-path /private/tmp/balloon-v2-module-cache-release Kernel.swift KernelTests.swift -o /private/tmp/balloon-v2-kernel-tests-release && /private/tmp/balloon-v2-kernel-tests-release
```

## 实测与推断边界

已实测的是独立数学关系、单个凸外环加简单孔、小规模地面/抓取/固定点、结口距离约束、单边张力、三角剪切与非法几何停止。原有15项未改容差或判据。真实round与treble的`candidate-local-shape`短跑由并行probe在独立run目录完成；在其产出前，不能从本单元测试推断三态轨迹、完整充放气、对侧约束拖拽、松手回弹、颈部同源鼓起或成本图已通过。新候选让round从324个独立粒子和550个三角、treble从382个独立粒子和620个三角进入求解，质量按参考三角面积分配到全部粒子；它与仅边界粒子的旧候选不是同运算量，成本结果不能直接归因于单一循环常数。

当前短原型假设一个外环，可有多个互不相交且位于外环内的孔。它没有膜自接触响应、球间接触、连续碰撞、摩擦、喷流、GasNetwork或产品级失败恢复。它会检测环自交、穿越与三角反射并停止，但不会在发生前做CCD。地面是点级无摩擦半空间约束。固定预算后的软约束残差是候选误差，不等同于失败；非有限状态、环翻转、自交、孔外逃、材料约束几何退化、三角退化/反射和超门地面穿透会返回失败。`geometryTolerance`当前同时参与长度阈值及有向面积比较，量纲尚未拆分；本批只记录该限制，若真实短跑因此失败再按有量纲定义修正。

真实资产的fill曲线、材料rest边、各区`EA/B`和面积柔度仍需由round与treble短实验核对。若同一面积驱动力加柔软颈材料不能同时保形与产生有界的轴向/横向变化，应保留该最小反例并升级模型决定，不能加按fill插值的颈宽动画、全局目标位置拉回或分形状补丁。
