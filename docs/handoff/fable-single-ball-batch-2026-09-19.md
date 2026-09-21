# 单球阶段任务包：round与treble接入统一位置求解（Fable编排，2026-09-19夜）

2026-09-20最新接续：用户解除孔环深度跟随局部厚度的旧近似要求，按压局部性不再是本阶段硬门，优先拖拽及局部形变；颈部鼓起不可丢弃。Astra复核与下一批实施决定见`astra-single-ball-response-2026-09-20.md`。下文保留各轮历史，尤其「梯度全绿」不能用于证明U3c/U3d能量与施力一致，具体测试漏洞及修法见接续文件。

## 一、目标与边界

本批只做真实单球：round检查压力、按压与回弹，treble检查形态保持、放空与再充气。产物是隔离验证的新求解路径，legacy保持默认且逐位不变；不接窗口接触、双球接触、颈与结口刚体、附着、流动或水。基线为main提交`b7125f4`之后（含本文件与`Sources/BalloonCore/UnifiedRows.swift`）。1.2.1build15是定性行为比较基线。

必读：`docs/handoff/solver-principles-2026-09-19.md`（原理）、`data/investigations/rehaul-2026-09/current-kernel-map-1.2.1.md`（代码事实与可复用量）、`data/investigations/rehaul-2026-09/BEHAVIOR-ACCEPTANCE.md`与`INVARIANTS.md`（验收口径）、`docs/development-guide.md`§2、§3。不重读全部决策历史。

正向门（缺一不可）：按压是局部连续形变，远端不动；松手自然回弹并收敛；标准态形状可辨识（treble孔环与细部）；放空后小、软、可折叠、静置不颤动；再充气回到标准形态。稳定性与残差收敛只是必要条件。历史精确数字（5N内陷20.09mm、max_lambda5.957等）只作诊断，不是新模型目标。

## 二、共同约定

- 开发指引§2.4：只报告真实支持路径上的问题，罕见但可达也要报；修复限定本主题；不新增无用途哈希、开关、兼容层；每次检查前先说明检测哪种具体失败、失败后改什么；正确之处直接确认。
- 独立worktree，独立`--scratch-path .build-agent-<轨>`；只在自己分支本地`git commit -F msg -- <显式路径>`，绝不push、不切main、不`git checkout <rev> -- file`（取旧文件用`git show`）。删除移入`__deprecated/`。
- 只跑直接相关套件与场景；用`scripts/dev/test_fast.sh --filter <套件> --scratch-path <自己的>`或`swift test --filter`；不跑全量、不启动可见主应用、不用Chrome、不截屏。
- 中文写作，「」引号，ASCII负号，中英文与数字之间不加空格，不用破折号。
- 原始日志、命令、机器与提交号写进`data/investigations/rehaul-2026-09/single-ball/<轨>/README.md`；回报编排者只留：真因、关键数字表（A/B）、改了什么、跑了几个用例（哪几个）、从哪接续；实测与推测分开标注。
- 旧措施（面积投影、全局形状匹配、`clampEdgeStretch`、`unfoldInvertedRegions`、`clampFreshSelfCrossings`、`shiftPrevious`搬运、各类位移帽）不得进入新路径判绿；新路径里只允许作为计数诊断。
- 现有`WorldCommand`、`WorldSnapshot`、`.balloonmesh`字段不改。
- 新建的Core源文件放在`Sources/BalloonCore/`顶层（`scripts/dev/amalgamate.py`只收顶层`*.swift`，子目录不会进入探针合并文件）。`UnifiedRows.swift`未经编译核对，若编不过就地最小修正并在README记一行。

## 三、模型定案（Fable在Astra原理上的修订，附理由）

### 3.1 气体项改为「松紧切换」

原理文件的干气势能`U_g(V)=p_env*V-nRT*log(V/V_ref)`与新映射`V(A)=V_std*(A/A_std)^nu`在放空态有一个算术上的反例：n趋于0时`U_g=p_env*V(A)`，对轮廓的线力为`p_env*D`，round在A_defl处`D=nu*V/A`约0.07m，线力约7000N/m，而整只乳胶重约0.03N。这会在一子步内把放空球压成一条双层薄带，且再充气前无处可停。真实放空气球两面都暴露在外压中，包裹气体体积为0时外压对剪影没有净力。

修订：气体体积`V_g`是不超过几何上限`V_max(A)`的内部变量，势能对它取极小：

```text
V_max(A) = V_std * (A / A_std)^nu      blob取nu=1.5（恰为球：V∝A^1.5、dV/dA=2r），tube取nu=2
V_free   = nRT / p_env
V_g      = min(V_free, V_max(A))
U_g      = p_env*V_g - nRT*log(V_g/V_ref)          同一公式两支共用，能量值与一阶导在切换面同时连续（复核A1）
若 V_g == V_free（松弛）：对位置无力，无曲率；U_g = nRT*(1 - log(V_free/V_ref))为常数
若 V_g == V_max(A)（绷紧）：u = dU_g/dV = p_env - nRT/V_max < 0，k = nRT/V_max^2，J = D*gradA，D = nu*V_max/A
n = 0：nRT = 0且V_g = 0，U_g = 0，无力
```

切换点两侧能量与一阶导连续（一阶导都为0，曲率由0跳到nRT/V_max²，不声称C2）。`UnifiedEnergyTerm.energy`必须返回含松弛常数的值，否则3.5的线搜索在切换面会看到约1.5e3J的阶跃（复核A1）。V_std取`Region.volume(standardArea)`的现值（决策与原理一致），A_std取`standardArea`。有向面积与梯度按原理文件复用`PolygonMath.signedArea`口径：`∂A/∂x_i=0.5(y_next-y_prev)`、`∂A/∂y_i=-0.5(x_next-x_prev)`；treble的腔多边形`vertexIDs`按`nextVertex`正向经过整个孔环并用虚拟弦闭合（复核e2核对：`SoftBalloon.swift:271-274`的反向分支在treble与donut上都不触发），孔贡献负面积是因为孔环本身按构造约定存为顺时针；梯度直接用区域`vertexIDs`的有序环，不改成绝对值，不假设反向遍历。round与treble在资产层各为1腔，本批不实现多腔共同深度。

### 3.2 材料边能量

每条物理膜边`e`（`edgeOwner/nextVertex/restEdgeLengths`）拥有一次材料能量，`lambda_e = l_e / l0_e`：

```text
lambda > 1：dU_edge/dl = 2 * T(lambda) * D_ref(lambda) * tensionScale * thicknessScale
            D_ref(lambda) = nu * V_max(A_ref) / A_ref，A_ref = A_defl * lambda^2
            k = d²U/dl² = (2/l0) * d[T*D_ref]/dlambda * 缩放 >= 0（用LatexLaw.tensionSlope与D_ref解析导数）
lambda <= 1：拉伸能量为0
```

此推导保证自相似参考变形下材料功与参考压力功一致（原理文件§三）。T用`LatexLaw.tension`（内含hardeningClamped），不先截lambda再当真实拉伸。

补充一条弱压缩项，理由是零压缩刚度加松弛气体项时放空球在重力与接触下没有任何在面内的抵抗，边长可自由缩到0：

```text
lambda < 1：U_c = 0.5 * k_c * (l - l0)^2，k_c = compressionFraction * (2 * T'(1) * D_ref(1) / l0) * 缩放
compressionFraction 默认0.05，无量纲比例（括号内已是N/m，复核B1），T'(1)取解析的LatexLaw.initialTensionSlope = 12*t0*c1；两档（0.01与0.05）都要在放空场景报告其影响
```

材料极限作为硬单向行：`C = lambda_lim*l0 - l >= 0`，`lambda_lim`取`hardeningClamped`截断点`x=0.999`对应的lambda。

已知事实（复核B2）：静息长度`l0`是标准关键形态除以`lambda_std`，放空关键形态在round腔膜边上的逐边lambda为0.27到1.83（中位数1.008，极值集中在颈根带）。因此放空关键形态不是材料的平衡构型：在该构型上压缩侧合力约16.85N、拉伸侧单边最大约32.55N，而乳胶自重0.027N。放空态的形态只能由3.3的形态能量下限维持，材料项会把颈根带边推向`l0`。本批接受这一后果并要求报告与放空关键形态的逐顶点RMS及偏差集中的顶点段，不扫`compressionFraction`掩盖；颈根带静息长度口径留给颈阶段。

### 3.3 有限形态能量（本批主要校准点）

保留资产三态的局部曲率目标，写成可求值可求导的标量能量；不再做帧尾全局形状投影。

- 目标：复用`SoftBalloon.prepareBending`的目标形状与跨度几何（`bendingGoal`、`bendingScale`、跨度序列、`restArcPrefix`、`bendingThroatDistance`淡出），但先把`region.targetArea`设为本子步参考面积`A_ref(n)`再调用它。`A_ref(n)`由一维自相似参考平衡求得：`T(lambda)*P0*lambda/(A_defl*lambda^2) = max(0, nRT/V_max(A_defl*lambda^2) - p_env)`；松弛时`A_ref = A_defl`。目标在本次非线性求解中固定。
- 量：每个顶点`i`与每个跨度`s`一条「矢高」行`q = 顶点i相对弦(i-s, i+s)的有向垂距`（沿用`projectMembraneBending`的几何定义），目标`q*`取同一量在`bendingGoal`上的值乘`bendingScale`。旧跨度弦长行与轴向拉伸重复，退役，不进能量。
- 刚度（有单位）：`kappa_{i,s} = shapeStiffnessScale * (1/N_strides) * 4 * F_i / L_{i,s}`，`L`为目标弦长（m），`N_strides`为该气球的跨度数（legacy的`perScale`，round为5、treble为4；不带它起点就比发布基线硬5倍或4倍，复核C1）。`F_i = max(F_tension_i, F_floor_i)`：`F_tension_i = 2*T(lambda_ref)*D_ref(lambda_ref)*tensionScale*thicknessScale*slack_i`（N）；`F_floor_i = shapeFloorFraction * 2*T(lambda_std)*D_ref(lambda_std)*tensionScale*thicknessScale`（N，与lambda_ref无关，代表放空态由皱褶与薄膜弯曲提供的形态记忆），`shapeFloorFraction`无量纲默认0.01。`shapeStiffnessScale`无量纲默认1。不用`region.depth()`（带人为下限），不用`bendingRegionForce`现值。已知重叠（复核C2）：绷紧时s=1那一行与材料几何刚度2F/l逐项相同，多跨度求和后短波横向刚度约为物理值的1.4倍（含perScale），先记录不改。
- 放空淡出：`slack`沿用smoothstep到0；放空态的形态记忆由`F_floor`提供而不是托底`slack`（原「shapeFloor托底slack」在n=0时因`T(lambda_ref=1)=0`完全无效，复核C3）。`shapeFloorFraction`是标定量，放空静置、与放空关键形态的RMS、「放空仍可拖、柔软」三项要报告0.003与0.01两档的影响。
- 目标固定的实现要求（复核h2）：`prepareBending`在预测之后、外层循环之前每子步只调一次，快照`bendingGoal`、`bendingScale`与本子步刚度；外层每轮只用当前位置重算矢高`q`及其Jacobian。不能把它放进每外层重算的`appendRows`。
- `A_ref`不得经`region.targetArea`外泄（复核g6）：`targetArea`被`Region.shapeParameter`、参考试验与balloonc读取，unified下没有别处再写它。`UnifiedShapeEnergy`自持`A_ref`，调用`prepareBending`前后备份并恢复`region.targetArea`，并在README写明这是「不改SoftBalloon.swift」带来的副作用。
- 跨度表按最短环取（`bendingStrides`用`minLoop`），treble因孔环48顶点只有[8,4,2,1]、round为[16,8,4,2,1]，长波长形态记忆treble比round软约2.8倍（复核C4）。本批不改`bendingStrides`，但treble与round的报告必须同时写出跨度表与Σs³，否则两者的RMS无法互相解释。
- 跨区域跨度用中心顶点单一sigma是已知不自洽点（`SoftBalloon.swift:2667-2669`），round与treble只在气嘴附近出现，本批沿用交界淡出并记录，颈阶段再处理。

若标准态辨识、局部按压软、松手回弹、放空柔软四者不能在同一`shapeStiffnessScale`下成立，不要扫倍率，把反例（场景、数字、序列）写进README并回报，这是需要重新分配模型职责的信号。

### 3.4 抓取

`U_grab = 0.5*k_g*|sum(w_i x_i) - target|^2`，`k_g = omega^2 * m_total`（沿用`PhysicsWorld.grabAngularFrequency`），阻尼写成隐式行`U_d = (c/(2h))*|sum(w_i (x_i - x_n,i))|^2`、`c = 2*zeta*omega*m_total`。目标点每外层迭代重读。首批不做力上限，记录实际抓取力峰值；决策151的渐进阻力与放软留到接触阶段。

### 3.5 求解步骤

按原理文件§五：外层在当前x重新线性化，内层对同一冻结二次问题累计乘子；`d0 = y - x - W*sum(k==0 ? u*J : 0)`；能量行`C(d) = u/k + J·d`、柔度`1/k`、`a = 柔度/h²`；硬单向行`C(d) = gap + J·d >= 0`、`a = 0`、`lambda >= 0`；`deltaLambda = -(C(d) + a*lambda)/(J M^-1 Jᵀ + a)`；`d += M^-1 Jᵀ (lambdaNext - lambda)`。每次外层开始乘子置零。可行步长由每个顶点环的有向面积保持原符号（外环>0、每个孔环<0，按`loopRanges`逐环检查；treble孔只占区域净面积0.97%，按区域净面积检查对孔环无保护，复核e2）与自交CCD决定。接受判据（复核e1）：原「目标不增且违约不增」在可行域外必然停滞（用活塞压墙例从x=0.30起步即卡死），改用l1精确罚merit加Armijo：`M(x) = Phi(x) + mu * sum_i max(0, -C_i(x))`，`mu`取严格大于本外层最大反力`max|lambda_i|/h²`（建议`mu = 2*max|lambda|/h² + 1N`），沿`d`折半直到`M(x+alpha*d) <= M(x) + c*alpha*dM(x)·d`（c=1e-4），可行性上限单独乘入alpha。违约统计遍历`terms`与`hardRows`两处产出的全部`.unilateral`行（材料极限也是硬行，复核g5）。收敛判据（复核f2、f3）：真实位置平衡残差`r`按速度形式判门`r*h/m*k/(1-k) <= 0.002m/s`（`k = velocityRetentionPerSecond^h`，静置场景S3/S4用此门，round标准态约6e-7N、放空treble约4e-8N），瞬态场景用`r <= m*2e-4/h`（round约1.6e-5N）；单向约束以两条独立条件判绿：`maxUnilateralViolation <= 1% rSpacing`，且任何`C > 1% rSpacing`的分离行其`lambda/h²`不超过残差门；`maxComplementarity`只记录不判绿。不看内层残差。未收敛时保存输入、残差与原因并拒绝该候选，不以帽或复位判绿；`UnifiedSolveReport`需补`objectiveBacktracks`与拒绝原因枚举（至少`lineSearchExhausted`、`maxOuterReached`、`nonFiniteState`，复核g4），由U1在自己分支修改`UnifiedRows.swift`，U2不动该文件。

## 四、接口契约（两轨共用，已在main）

`Sources/BalloonCore/UnifiedRows.swift`定义`UnifiedRow`（kind、tag、indices、jacobian、value、curvature）与`UnifiedSolveReport`。U1的能量项与求解器、U2的墙与自接触行都产出或消费`[UnifiedRow]`，因此两轨互不依赖。需要改这个文件时先在README写明原因，合并时由编排者裁决。

U1提供给U3的求解入口（签名可微调，语义不变）：

```swift
protocol UnifiedEnergyTerm { func energy(_ x: [Vector2]) -> Double; func appendRows(_ x: [Vector2], into rows: inout [UnifiedRow]) }
struct UnifiedSubstepProblem {
    var start: [Vector2]          // x_n
    var predicted: [Vector2]      // y（已含重力、浮力、阻力、表面力等外力）
    var masses: [Double]
    var dt: Double
    var terms: [any UnifiedEnergyTerm]
    var hardRows: ([Vector2]) -> [UnifiedRow]          // 墙、自接触，每外层重算
    var hardViolation: ([Vector2]) -> Double           // 只算最大违约不算J，供线搜索每个候选调用（复核g5）
    var maxFeasibleStep: (_ from: [Vector2], _ to: [Vector2]) -> Double  // 逐环有向面积符号与CCD给出的alpha上限；参数固定为线段两端
}
func solve(_ p: UnifiedSubstepProblem, tolerances: ...) -> (positions: [Vector2], report: UnifiedSolveReport)
```

U2提供给U3的接线：`SoftBalloon.predictSubstep`（只做质量、外力、阻力、积分，不碰膜）、`SolverOptions.positionSolver`（`.legacy`/`.unified`，默认legacy）、`PhysicsWorld.positionSolver`静态开关、`PhysicsWorld.substep`中unified分支调用`UnifiedSubstepDriver`协议（U2定义，U3实现）、`UnifiedContactRows`（墙半平面行、同球自接触行、`hardViolation`、`maxFeasibleStep(from:to:)`，以及与行同源的`WindowContactObservation`：unified跳过接触投影后`frameContacts`不再有人写、退避观测在`contacts.isEmpty`处短路，因此墙与自接触行必须同时产出观测，法向取行的Jacobian方向，复核g3）。跨球行与摩擦界的接口扩展留到接触阶段（复核g2）。

## 五、轨U1：能量项与求解核心（opus）

文件归属（全部新建，不改任何现有源文件）：`Sources/BalloonCore/UnifiedGasEnergy.swift`、`UnifiedMaterialEnergy.swift`、`UnifiedShapeEnergy.swift`、`UnifiedGrabEnergy.swift`、`UnifiedSolver.swift`；`Tests/BalloonCoreTests/UnifiedEnergyTests.swift`、`UnifiedStaticTests.swift`；`data/investigations/rehaul-2026-09/single-ball/u1-energy-solver/`。可读取`SoftBalloon`、`Region`、`KeyframeSet`、`LatexLaw`的内部成员；如需`prepareBending`或`targetArea`的可写入口，它们已是模块内可见，不要改`SoftBalloon.swift`。

产物与验证（每项先写明检测什么失败）：

1. 四个能量项各自的值、u、k、J，加有限差分梯度检查（round与treble真实资产，标准态与放空态两组位置，随机小扰动），相对误差门1e-6；检测符号或链式法则错。
2. 内力刚体不变量：材料、形态、绷紧气体三项在无外力时净力与净转矩为0（1e-9相对量级）；检测梯度不对称或漏项。
3. 气体松紧切换：同一区域在`V_free`两侧各取一点，力与曲率按3.1；`n=0`返回0且有限；检测切换符号错与log定义域问题。
4. 一维一致性：round从标准关键形态出发，用legacy`n_std`静态求解（大h或直接极小化），收敛面积与legacy`equilibriumArea`一致到0.5%以内；这是新旧模型在标准态的对接点，不一致就先查`V_max`与`D_ref`口径，不动n。
5. 静态按压：对round标准态沿一侧施加5N与20N的三指宽法向外力分布（复用`SurfaceForce`的受力面口径即可，不必接World），求静态极小。报告受力点内陷、对侧顶点位移、腔面积比、最大lambda、残差与外层轮数；正向判据是内陷随力单调、对侧位移小于内陷的10%、卸载后回到起点1mm内。数值本身作诊断，不锁定目标。
6. treble标准态静置极小：与标准关键形态刚体对齐后逐顶点RMS，报告数值；孔环保持为空（绕数判断）。
7. treble放空静态：`n`取legacy`toEmpty`后的值（查`GasNetwork`实际语义），重力开、地面半平面行由测试自建；报告面积/A_defl、包围框、是否自交（`hasTrueSelfIntersection`口径）、`compressionFraction`与`shapeFloor`各两档的影响表。
8. 求解器单元：对原理文件`nonlinear-energy/`的活塞与压墙两例复现同一答案（`x=0.303601709121946m`、反力`4.66666666666667N`），证明内层累计柔度与互补正确；这两例已有独立oracle，不要重写oracle。

不做：World接线、动态序列、双球、颈与结口、水。README写明实测与推测，附命令与提交号。

## 六、轨U2：World接线、旧路径拆分与接触行抽取（opus）

文件归属：`Sources/BalloonCore/SoftBalloon.swift`（只拆`beginSubstep`为`predictSubstep`加旧膜投影，切点唯一在`updateRegionGeometry`之后、膜投影`switch`之前，`previousPositions = positions`与`selfPenetrationFade`归零都留在预测段；预测段保持调用只刷面积的`updateRegionGeometry`，不得换成`refreshRegionGeometry`，否则legacy的`prepareBending`会读到新周长而不再逐位一致（复核h1）；`diagnosticStageHook("1预测+膜")`原位保留，膜段另发新标签供unified计数（复核h3）；`endSubstep`加unified分支：`clampFreshSelfCrossings`在unified下因`selfCCDWatch`为空恒不触发，计数改为独立判定「现在相交且子步起点不相交」的边对数（口径照`SoftBalloon.swift:1693-1701`，复核h4），并在速度回算后、`velocityRetention`前，`dampVibration`后，`clampSpeeds`后各记一次形变速度RMS与帽命中顶点数（复核h5）；unified路径需要当前周长时用`regionPerimeter(_:)`按当前位置算，不读`region.perimeter`）、`Sources/BalloonCore/GasEnvironment.swift`（`SolverOptions.positionSolver`）、`Sources/BalloonCore/PhysicsWorld.swift`（静态开关、`substep`的unified分支：预测后调用driver，跳过接触投影、内部约束、`applyGrabSpring`、6.5兜底与翻转复位，保留气体网络、表面力、拖动平移、`projectKnot`（记录其位移作诊断）与速度回算）、`Sources/BalloonCore/ContactSolver.swift`（新增只读入口：给定候选与当前位置返回最近特征、间隙与梯度，不改`project`）、新建`Sources/BalloonCore/UnifiedDriver.swift`（`UnifiedSubstepDriver`协议与World需要传入的上下文：dt、env、options、墙、抓取、候选）、`Sources/BalloonCore/UnifiedContactRows.swift`（墙半平面单向行；同球顶点对边自接触行，间距用现有`rSpacing`口径；`maxFeasibleStep`：全部区域有向面积保持正号加自交CCD，可复用`hasTrueSelfIntersection`做首版）、`scripts/dev/unified_main.swift`、`Tests/BalloonCoreTests/UnifiedWorldHookTests.swift`、`data/investigations/rehaul-2026-09/single-ball/u2-world-hooks/`。

产物与验证：

1. legacy逐位不变证据：A到E参考对照68项0失败且规范化JSON的两种md5与基线相同（`5f3d81379cfd2a76207b7d702f27de96`与`bdcf5a12deee0385682f45ed7305dacd`，规范化口径见指引决策180与193，命令见指引§11）；`press --quasi --grab 5`仍为20.10mm与max_lambda5.957；`deflated_idle_main --shape treble --case baseline`整份输出与拆分前逐字节相同。检测的是拆分引入的顺序或状态差异。
2. 探针`unified_main.swift`（amalgamate方式编译，`--solver legacy|unified`，unified在U3接通前报「未接线」并退出非0）。场景：S1 round准静态按压5/14/20N（内陷、对侧位移、质心漂移、面积比、最大lambda、每子步耗时）；S2 round按压20N保持1.5s后松手（深度时间序列、回弹峰速、形变速度RMS降到0.002m/s的时刻、末态与按压前RMS）；S3 treble标准态静置240帧（与关键形态刚体对齐RMS、面积比、形变速度RMS）；S4 treble放空静置600帧（与C2口径一致：形变速度RMS、真自交数、面积/A_defl、包围框、与放空关键形态刚体对齐RMS）。S3与S4在unified下的判绿以`UnifiedSolveReport.maxForceResidual`满足3.5的静置门为准，阻尼前后三档RMS与帽命中数只作旁证（复核h5）；S5 由S4末态再充到标准480帧（面积恢复比、形状RMS、最大lambda、自交数）；S6 round抓取拖动0.3m用时1s（跟随误差、抓点局部凹陷、抓取力峰值）。每场景输出逐帧CSV与汇总JSON，legacy基线结果存入`u2-world-hooks/legacy-baseline/`。
3. `UnifiedWorldHookTests`：`predictSubstep`加旧膜投影等于原`beginSubstep`（同输入位置逐位相同）；`positionSolver == .unified`时World不再调用旧投影（用`diagnosticStageHook`计数或等价方式）；墙行与自接触行的间隙和梯度用有限差分核对。
4. 直接相关套件：`ReferenceExperimentTests`、`WorldTests`、`LegacyPhysicsWorldTests`、`ContactTests`、`SurfaceForceTests`、`CollapseResistanceTests`、`DeflatedIdleStabilityTests`、`GrabAnchorTests`；报告实际执行数。

不做：实现driver的求解（那是U3用U1的求解器做）、改能量模型、跑全量。

## 七、轨U3a与U3b（U1与U2完成后并行，均为opus）

U1与U2的结论见第十节。U3拆成两条互不冲突的轨：U3a在U1的分支上补模型（第十节定案的环向能量与喉道体积份额），U3b在新worktree合并两分支、实现driver、跑动态对照并量成本。U3b先用当前模型接通，U3a完成后由U3b（或后续合并agent）再合入一次并重跑。

### U3a：环向能量、喉道体积份额与去钉（在`worktree-agent-aed456a7c59210e6d`分支上继续，工作目录`.claude/worktrees/agent-aed456a7c59210e6d`）

文件归属：新建`Sources/BalloonCore/UnifiedHoopEnergy.swift`；修改U1自己的`UnifiedGasEnergy.swift`（喉道面积份额）、`UnifiedMaterialEnergy.swift`（子午份额系数）、`UnifiedStaticTests.swift`与`UnifiedEnergyTests.swift`；允许对`SoftBalloon.swift`做一处纯新增：`prepareBending(targetAreas: [Double]? = nil)`可选参数（默认nil走原路径，legacy逐位不变由U3b合并后的A到E证明），以取消对`region.targetArea`的临时写入。不改其他既有源文件。证据写`data/investigations/rehaul-2026-09/single-ball/u3a-hoop/README.md`。

产物与验证（每项先写明检测什么失败）：

1. 横档配对（第十节定义）在round与treble标准关键形态上的统计：横档数、宽度分布、命中孔环与外环的横档数、被跳过的顶点及原因；round体部横档应近似直径、颈部三档宽度与资产气嘴宽一致、treble孔环带两侧都有横档。检测配对算法漏配或错配。
2. 环向能量的值、u、k、J有限差分（含横档终点落在边内部的三顶点雅可比）与刚体不变量，门与U1第1、2项相同。
3. 一维一致性重跑：子午份额0.5加环向能量后，round标准态静态解面积与legacy`A_eq`仍在0.5%内；不一致先查份额与D_ref口径。
4. 去钉的标准态：round与treble不钉气嘴，静态松弛后颈根不发散；报告颈根边lambda、颈根宽度与颈长相对标准关键形态的变化（颈可以变宽变长，但lambda不得顶到材料极限行）、结口末端（唇）宽度不得明显鼓起。检测「颈根张力无处终止」是否被环向项与喉道压力接住。
5. 按压局部性重跑：5N与20N对侧位移占内陷的比例，与U1的44.6%与42.9%对照；正向判据仍是小于10%，未达也如实报数并给出该比例随`hoopShare`（第十节）0.5与0.7两档的变化。
6. treble标准态重跑：孔环面积比（U1为0.4533）、刚体对齐RMS（U1为11.14mm）、最大lambda；孔环带横档是否把孔撑住。
7. treble放空重跑：确认环向项没有把放空球撑成硬壳（面积/A_defl、与放空关键形态RMS对照U1四档表，只取默认标定量一档加`hoopShare`两档）。
8. 残差收敛曲线：round标准态静态松弛每100步的最大残差，说明停在哪个量级、拒因分布，供U3b判断内层求解质量。

若第4、5、6项在同一组默认标定量下不能同时改善（颈根稳住、对侧比例明显下降、孔环面积比回到0.9以上），不扫倍率，把三项数字、横档统计与序列图写进README并回报：这是升级Astra的触发条件（矢高单机制与矢高加环向双机制都失败于同一行为）。

### U3b：合并、driver接通、动态对照与成本（新worktree）

在`/private/tmp/balloon-u3/integration`用`git worktree add -b claude/unified-integration <路径> main`建立worktree，`git merge --no-ff`依次合入`worktree-agent-aed456a7c59210e6d`与`worktree-agent-a08ad8c0200014f1b`（`UnifiedRows.swift`取U1版本，它是纯新增）。文件归属：新建`Sources/BalloonCore/UnifiedWorldDriver.swift`实现`UnifiedSubstepDriver`；可改`scripts/dev/unified_main.swift`（接`--solver unified`的组装与输出）、`Tests/BalloonCoreTests/UnifiedWorldHookTests.swift`（加driver接通后的用例）；不改U1的能量文件与U2的接线文件（有必须改的地方先在README写明再最小改动）。证据写`data/investigations/rehaul-2026-09/single-ball/u3b-integration/`。

driver按U2 README第4节接：每球组装`UnifiedGasEnergy`（每腔一个）、`UnifiedMaterialEnergy`、`UnifiedShapeEnergy`（`prepareBending`每子步一次）、有抓取时`UnifiedGrabEnergy`；`hardRows`来自`UnifiedContactRows.wallRows`与`selfContactRows`，`hardViolation`合并两处`.unilateral`行，`maxFeasibleStep`取`UnifiedLoopFeasibility.maxStep`与`UnifiedContactRows.maxFeasibleStep`的最小值；观测经`context.recordContact`回灌；`setPositions(_:resetVelocity:false)`提交；`UnifiedSolveReport`写入`PhysicsWorld.lastUnifiedReport`。产品步长`h`用World的子步长，不改。

产物与验证：

1. 合并后legacy逐位不变：A到E两种md5、`press --quasi --grab 5`、`deflated_idle treble baseline`（剔除墙钟行）与U2的`after/`一致；`UnifiedWorldHookTests`、`UnifiedEnergyTests`、`ReferenceExperimentTests`、`WorldTests`、`ContactTests`、`SurfaceForceTests`通过并报实际执行数。
2. S1到S6 unified与legacy对照（同一探针、同一种子）：逐帧CSV与汇总JSON，读数含`maxForceResidual`、拒因分布、外层与内层次数、每子步求解耗时、三档形变速度RMS、帽命中数、新造自交边对数、`diagnosticUnifiedKnotDisplacement`。当前模型已知颈根会发散（U1第2条），S1/S2/S3/S6若发散就如实记录发散帧、位置与残差，不加钉、不加帽；S4与S5（放空与再充气）不受颈根张力影响，是本轨首先要拿到的正向读数。
3. 带地面的S4第一帧确认`frameContacts`非空（退避观测已回灌），把读法写进测试。
4. 成本：S3与S4每子步求解耗时的中位数与p99，对照legacy同场景每子步耗时；说明内层扫掠次数与外层次数如何分布，若残差停在U1所述量级，记录可疑方向（内层Gauss-Seidel质量、`BandedCholesky`预条件）但不实施。
5. 若U3a的分支在本轨结束前已有新提交，合入并重跑S1到S6，前后两份汇总都保留；否则在README写明接续命令。

## 八、复核R1（opus，只读）

对第三节模型定案与第四节接口做反驳式复核：给出具体反例（场景、量级、公式）或写明无反例。重点是松紧切换的一阶连续性与与`GasNetwork`平衡压力读数的兼容、矢高刚度`4F/L`的量纲与多跨度叠加、材料能量导数与`equilibriumArea`一致性、内层更新符号。不改代码、不编译。

## 九、复核R1结论与本文修订记录（2026-09-19夜）

两份只读复核报告在`data/investigations/rehaul-2026-09/single-ball/review/R1-physics.md`与`R1-numerics.md`，全部量级由资产与源码复算。确认无反例的部分：松紧切换一阶连续与n=0无力、7117N/m外压线力的复算、1.2%V_std门槛量级、再充气连续启动、本批范围内与GasNetwork无气量矛盾、材料能量与`equilibriumArea`在自相似变形下逐项一致（n_std时两模型都给A_std）、k恒非负、内层更新式与量纲、`UnifiedRow`能表达本批十类行、unified下`v=(x-x_n)/h`严格成立。

采纳并已写回上文的修订：A1松弛常数（3.1）、B1量纲（3.2）、B2放空关键形态非平衡态的事实与报告要求（3.2）、C1 perScale、C2重叠记录、C3形态下限改为与lambda_ref无关的`F_floor`、C4跨度表报告、h2 prepareBending每子步一次、g6 A_ref不外泄（3.3）、e1 merit加Armijo、e2逐环符号、f2/f3收敛门、g4报告字段、g5闭包划分（3.5与第四节）、g3接触观测产出（第四节）、h1/h3/h4/h5拆分与读数要求（第六节）。

记录不在本批处理：`GasNetwork`的`chamberPressures`仍由一维`equilibriumPressure`写入，按压时与新模型当前几何气压分叉（面积-5%时4789Pa对12867Pa），颈阶段接手时必须换口径，否则按压时脖子不响应（复核1.6）；跨球行与摩擦界的接口扩展（复核g2）；`bendingStrides`按最短环取表（复核C4）；`hasTrueSelfIntersection`用全局下标距离在当前七资产上无跨环盲区，改资产分环时需换`ringDistance`（复核e3）。

## 十、U1与U2结论及Fable模型定案（2026-09-20凌晨）

U2（`worktree-agent-a08ad8c0200014f1b`，`fef0a9b`、`da29960`）：拆分与接线完成，legacy三件逐位不变证据前后一致（A到E两种md5、按压守门20.09mm、treble放空静置除3行墙钟外逐字节相同），S1到S6 legacy基线存档，58项测试0失败。复核h3按「legacy逐位不变第一优先」处理为新标签只在unified下发。

U1（`worktree-agent-aed456a7c59210e6d`，`7dbe1a2`）：四项能量与求解核心完成，梯度、刚体不变量、松紧切换、活塞与压墙（含不可行起点）全绿；round标准态`A_ref`与legacy`A_eq`逐位相同、统一静态解面积偏差0.478%；放空态不塌成薄带、无自交。三条红：

1. 颈根膜张力无处终止。喉道区无气体项、形态刚度为0、材料在lambda约1.016只有0.09N，而腔膜线力189.8N在颈根顶点终止；不钉气嘴时颈根边被拉到材料极限并发散。
2. treble孔环缩到起点的45.3%、RMS11.1mm、孔环边顶到材料极限。2D里孔环的气压与膜张力同向（都指向孔心），矢高对整环等比缩放几乎不敏感（孔缩10%只给0.39N回复力，向心载荷27N）。
3. 局部按压产生整环椭圆化，对侧位移占内陷42.9%到44.6%（均匀重分配只该0.17mm）。`4F/L`随跨度弦长衰减而整体模态载荷不衰减。

另有实测口径：静态不能用一次大h（所有行退化为硬约束，Gauss-Seidel方向不下降），改准静态松弛`h=5e-4s`；`membraneDeadBand`在新模型下须取0；收敛门未过，自由顶点残差停在1e-2N量级。

Fable判断：三条红同源，2D轮廓模型缺少第二个（环向）拉伸方向。真实球体抵抗椭圆化、真实环形球撑住孔、真实颈根的喇叭口，都是环向拉伸在做功；legacy用硬面积加形状匹配加跨度约束掩盖了这一点。定案为增加一个统一机制而不是三个补丁：

**环向横档能量**。在标准关键形态（`restPositions`）上为每个顶点`i`预计算一条横档：沿膜外法向的反方向（进入材料一侧）投射射线，取首次命中的膜边`(a,b)`及参数`t`（跳过同环环距不大于2的边），横档终点为`(1-t)x_a+t x_b`，`t`固定。宽度`w_i=|x_i-((1-t)x_a+t x_b)|`，静息宽度`w0_i=w_std,i/lambda_std(region(i))`，环向拉伸`lambda_h=w_i/w0_i`。能量`U_i=ell0_i*integral_1^{lambda_h} T(s)*D_ref(s) ds*tensionScale*thicknessScale`，`ell0_i=(l0_prev(i)+l0_i)/2`为顶点的静息弧长份额，`dU_i/dw=ell0_i*T(lambda_h)*D_ref(lambda_h)/w0_i`，`k=d²U/dw²`解析，`lambda_h<=1`时为0（放空态不撑硬壳；是否需要弱压缩项按放空重跑结果定）。`D_ref`：团块区域沿用`UnifiedMaterialEnergy.referenceDepth`口径；喉道与管状区域用管口径`D_ref=(pi/2)*w0*lambda_h`。雅可比落在`i`、`a`、`b`三个顶点。孔环顶点的射线进入材料带命中外环，外环靠孔处的射线命中孔环，因此孔环带两侧都有横档，孔的等比缩放会改变带宽并付出环向能量。

**子午份额**。原`dU_edge/dl=2*T*D_ref`把全部材料功都记在边上；加环向项后改为`dU_edge/dl=2*(1-hoopShare)*T*D_ref`、横档能量乘`2*hoopShare`，`hoopShare`默认0.5（双轴对称）。自相似变形下`sum_i ell0_i=P0`，总材料功与原推导相同，一维一致性（U1第4项）应保持；这是首个必检项。

**喉道体积份额**。按原理文件§三，一端喉道（气嘴）的多边形面积计入所连腔的可压缩面积：`V_max=V_std*((A_c+A_t)/(A_std,c+A_std,t))^nu`，`D=nu*V_max/(A_c+A_t)`同样作用在喉道轮廓上，喉道顶点进入该气体行的雅可比。两端喉道各半，本批不出现。由此气嘴内有压力、结口末端受压、颈可变宽变长，颈根的腔膜张力由颈部横档的环向张力（含气嘴厚度因子）与压力共同接住，不再钉住任何顶点。

预期与升级条件：若上述机制让颈根稳住、对侧比例明显下降、孔环面积比回到0.9以上，则进入U3b的动态对照；若三项在同一组默认标定量下不能同时改善，不扫倍率，整理成一页交Astra（预期行为、实际差异、命令与提交、已试两种机制及其失败方式、卡在模型）。

### 十之补：U3a结果与U3c定案（2026-09-20约02:30）

U3a（`fe2cd8b`）实测：去钉后round与treble都不发散，气嘴边lambda最大1.93/2.12；treble孔环面积比0.4533→0.8992，RMS11.14→7.01mm；一维一致性偏差0.048%；放空面积/A_defl0.95、无自交、只有12/144条横档出力；但按压对侧位移占内陷由44.6%/42.9%升到59.1%/64.9%（`hoopShare`0.7时72.9%）。U3a的诊断：两端横档在离散上是穿过球内部的桁架杆，雅可比同时落在两端，把按压点与对侧直接短路；真实环向张力沿曲面绕行，不直穿。

Fable判断：环向机制本身未被否定（三项改善），被否定的是「两端横档」这一表达。第三候选U3c改为中轴参考的局部环向能量：以静息横档中点为每顶点的静息中轴点，按簇（legacy`clusterIDs`口径）做质量加权刚体拟合得到当前中轴点，环向半径`r_i=|x_i-m_i|`只依赖顶点自身，雅可比只落在该顶点，拟合导数以逐簇刚体守恒修正（扣合力与合力矩的常力项）补回，真实能量含拟合供线搜索。明确预测：按压对侧占比显著低于44%、孔环面积比不低于0.899、颈根不发散、放空无力、颈整体转动不产生环向能量。若U3c仍败在按压局部性或使孔环、颈根回退，即为交Astra的最终反例（矢高、桁架横档、中轴环向三机制），升级包按主提示词一页格式整理。

### 十之补二：U3b结果与U4求解器定案（2026-09-20约03:00）

U3b（分支`claude/unified-integration`，`5a022be`、`83acb74`、`d2fbbaf`，worktree`/private/tmp/balloon-u3/integration`）：driver接通，三次合并零冲突，legacy两轮逐位不变（A到E两种md5、按压20.09mm、treble放空除墙钟行外逐字节相同），59项测试0失败，带地面的S4第一帧`frameContacts`非空。但产品子步长`h=1/240s`下两轮23040个子步收敛0个，拒因九成以上`lineSearchExhausted`；每子步求解耗时是legacy的26到42倍（S3约6000µs对160µs，S4约6500到8800µs对250µs）。按纪律未收敛即拒绝，unified路径等于没有膜，S1到S6全部退化；以诊断口径`--commit bestIterate`（不判绿）看，合入U3a后按压有14.9到17.6mm内陷但对侧占比0.47到0.54，放空态面积收到A_defl的0.878。

Fable诊断（读`UnifiedSolver.swift`后）：外层在`x=start`线性化，内层从`d0=y-x`出发做96遍XPBD式Gauss-Seidel；冻结二次问题在`d0`处对刚硬行取值远大于`Q(0)`，部分解不是`Phi`的下降方向，Armijo必然耗尽。凸二次问题只有解到足够精确，`d`才有下降保证。这是求解方式问题不是模型问题，也不是标定问题。定案：内层改为精确解（带状Cholesky预条件的PCG或Woodbury低秩更新，单向行用active-set外循环），保留接口、真实残差门、merit线搜索与逐环可行步长；派U4在集成分支实施并重跑S3/S4与S1到S6，量收敛比例与成本。此项对应原理文件§五「带状膜解作加速器，由真实每帧CPU数据决定」。

### 十之补三：U3c结果与U3d旋转体模型定案（2026-09-20约03:20）

U3c（`64ce5c6`）实测：按压对侧占内陷3.3%/5.5%（门10%，首次达标）、卸载回位0.035mm、颈根不发散（颈边lambda不超过1.70/2.52）、颈整体转5度的环向能量变化1.9e-12、放空面积/A_defl0.991且只有23/144站点出力、环向合力与合力矩1e-16量级；但treble孔环面积比0.774（U3a为0.899），RMS6.57mm（三版最好），残差因施加力场不是精确梯度而有1.5%到6.3%的地板。实现要点：簇拟合必须带均匀尺度（纯刚体拟合在放空帧把中轴点留在标准尺寸上，环向力冲到1.3e9N）；守恒修正必须逐簇收。

Fable复算孔环带一侧顶点每单位弧长的受力（标准帧）：材料边线力用全局深度0.3m得约93N，向孔心载荷`F/ρ`约9300N/m；环向站点力`T·D_ref/r`约9300N/m朝带中心；压力`p·D`约1300N/m向孔心。二者抵消后仍有1300N/m净向孔心，标准帧不是平衡态。若深度改为局部`2r_i`（孔环带厚度约0.02m），线力降到约6N、`F/ρ`约600N/m，压力约88N/m，环向`2T`约620N/m，三者几乎平衡；球体上局部深度退化为全局深度。定案第四候选U3d：站点半径`r_i`作局部深度，气体体积改为绕中轴的几何旋转体积`V=½Σπr_i²Δz_i`（球体恰为`(4/3)πR³`，treble预期小一个数量级以上），材料、环向、形态项的深度全部局部化，静态测试按新模型反推`n_std'`（GasNetwork后续接口变化）。判定：孔环回到0.9以上且按压局部性不回退、颈根不发散；否则为四机制最终反例交Astra。

### 十之补四：U3d结果与升级Astra（2026-09-20约04:00）

U3d（`1385968`）实测：treble孔环面积比0.9138（首次过门）、round标准态残差3.5e-7N于177步收敛（首次过静置门）、最大lambda4.855不顶极限、卸载回位0.015mm、放空正常；但按压对侧占比18.3%/40.8%（回退）、颈长-35%（不再伸长）、treble腔面积缩9.3%。旋转体体积的`Δz`按站点径向的垂线取，圆形退化为弧元本身，`V=π²R³`而非`(4/3)πR³`（round比旧映射2.09倍，常数被`n_std'`吸收）。U3d的诊断：局部深度随凹陷下降使被按处材料线力、环向力与压力载荷三重变软。

四机制（矢高、桁架横档、中轴环向、旋转体局部深度）在「按压局部」与「孔环抵抗缩放」上方向相反，触发条件成立。Fable停止继续换机制，升级包见`docs/handoff/astra-single-ball-model-2026-09-20.md`，其中附第五候选「参考局部深度」（`D_i=2·r0_i·lambda_ref`，子步内冻结不随凹陷变化）供Astra判断，并把颈部几乎不鼓起的观感取舍列为需用户定案项。U4求解器修复独立推进；模型未定前不合并到集成分支做动态验收。

### 十之补五：U4结果（2026-09-20约07:10）

U4（`8f301d0`、`4374617`、`e0858ea`、`ad6f3ba`、`7b824f7`）：诊断成立且更强（120个外层样本里精确极小点全为下降方向，Gauss-Seidel部分解多数`Q(d)>Q(0)`）。内层改精确解（带状Cholesky预条件PCG加Woodbury加active-set，新建`UnifiedLinearSolve.swift`529行，`UnifiedSolverTests`5项）后，U1加U3a模型下S1到S6收敛58.4%、S4放空100%收敛残差0、S6抓取跟随5.1mm与legacy同、按压对侧占比0.083到0.125、六场景新造自交0；S3标准态仍0收敛但拒因转为外层用尽，属模型侧。成本：S4 1.1ms、S1/S2/S6 18到26ms、S3 74ms、S5 397ms每子步，对legacy 0.15到0.25ms。合入U3c/U3d后形态更好但收敛退回0，真因是簇拟合方案的施加力场不是能量精确梯度。legacy三件门禁两轮逐字节不变，23项测试0失败。升级包已补第二部分（求解器与成本，问题(d)(e)）。本阶段暂停派工，等需求方转Astra与用户定案。

## 十一、Astra答复后的下一批（2026-09-20上午）

Astra结论见`docs/handoff/astra-single-ball-response-2026-09-20.md`（主仓库提交`c31c0c9`）。要点：按压局部性退出本阶段必过门，优先拖拽及其局部形变；不做第五候选，先修正中轴局部深度候选的精确拟合链式梯度（Astra已实现，`codex/unified-fit-gradient`分支`3e99b23`，起点`7b824f7`，12组逐坐标梯度最大相对差12.85%→4.8e-7，均匀膨胀方向导数20.06%→2.5e-8，A到E两种md5不变）；删除无对应势能的合力与转矩补偿行，守恒由势能不变性给出；不接受冻结世界坐标中轴作为最终模型；约100倍成本不可接受为起点，先纠正梯度再分别处理外层次数与线性求解成本；颈部鼓起必须解决，方案是减薄可充气颈材料并保持结口绝对材料系数、解除legacy按邻腔压力反推`lambdaStd`的隐含依赖、用目标姿态下的虚功平衡标定一个固定厚度系数；孔环局部深度是旧workaround可撤销，但孔、七形状辨识、柔软与弹性仍是要求。Astra单步诊断（`h=1/240s`、8外层、PCG上限200）：round残差15.587→0.167N、22.3ms；treble残差49.9→5842N（增长）、78.2ms，两例均未收敛。

### U5（opus，集成worktree）：接入精确梯度、定位treble梯度增长、验证横向几何刚度

1. 在`/private/tmp/balloon-u3/integration`用`git merge --ff-only codex/unified-fit-gradient`接入`3e99b23`；跑Astra的9项梯度测试与`UnifiedSolverTests`、`UnifiedEnergyTests`、`UnifiedWorldHookTests`，以及legacy三件门禁。
2. 复现两个固定状态（round与treble标准态，无外力无接触，同设置）的单步诊断：逐外层记录Phi、真实梯度最大分量、目标回溯次数、可行性回溯次数、活动约束数，以及装配、线性求解、活动集、线搜索四段耗时。
3. 定位treble梯度增长来源：每外层前5个梯度分量所属的能量项、顶点、该顶点的边lambda、站点半径、弧元与中轴位置；判断是某项曲率近似缺失、拟合链式项，还是体积弧元投影造成。
4. 实现张紧距离行的横向几何刚度候选：对`q=|Bx|`、`t=Bx/q`的行，精确二阶项含`Bᵀ[U''ttᵀ+(U'/q)(I-ttᵀ)]B`，现有行只放入前半；后半以「只有曲率、无力」的辅助行加入（`value=0`、`curvature=U'/q`、雅可比取垂直于t的方向并含完整J），仅在`U'>0`时加入，压缩支不塞负曲率。先用两点拉伸边沿法向的差动差分验证该项，再在同一能量、输入与迭代预算下重跑两个固定状态，比较外层次数、残差轨迹、回溯与耗时。
5. 若无效，报告真实Hessian（梯度差分）与近似H沿主增长方向的差异，不提高外层上限、不改深度、颈厚度与容差。

不做：动态场景、拖拽、三态、颈材料标定、成本优化（对偶CG、分解复用）、任何倍率扫描。证据写`data/investigations/rehaul-2026-09/single-ball/u5-fit-gradient-convergence/README.md`。

### U6（U5有可提交的收敛子步后）：拖拽与三态、颈厚度标定

同一构建下round与treble：标准态松弛、放空再充气、主体与细部拖拽、松手回弹，记录形态与拖拽局部形变量与逐帧轮廓；颈按第四节虚功公式求一个固定厚度系数（保持结口绝对材料系数、在unified材料初始化处固定参考尺寸并解除`syncRegions`反推），跑完整充气轨迹并逐帧输出气量、表压、颈根宽、颈长、唇宽。旧按压套件只作观察数据。

需求方2026-09-20上午补充定案：「颈部鼓起」不是只加宽，颈同时要可见地伸长；这是先前已定案的预期行为，过往版本伸长效果不明显。据此U6的验收把颈长与颈根宽并列为必须同时出现的正向读数（normal到max两者都随实际表压上升，max时都达到最大），标定厚度系数时的扩张方向`d`取关键帧normal到max的颈部整体变化模式（含轴向伸长与横向变宽，扣除颈轴整体平移与转动），而不只取横向；若同一厚度系数只能满足其一，按Astra第四节先区分颈的轴向与环向静息尺寸是否被主体`lambdaStd`错误绑定，再决定是否升级。

### 共享文件说明

主仓库工作树当前有其他会话未提交的`PROJECT_STATUS.md`、水渲染进展文档、`packaging/Info.plist`与测试日志（Opus的1.2.2发布轨与Astra的记录）。Fable本批的状态记录写在本文件与`single-ball/README.md`，不提交这些共享文件；待其归属会话提交后再补PROJECT_STATUS。

### 十一之补：U5结果与U6a定义（2026-09-20约11:00）

U5（集成分支快进到`3e99b23`后提交`a853f34`）：treble梯度增长100%来自材料`q=l`行，落点孔环带边v125-v126，拉伸比5.784到5.798只长0.25%而`hardeningClamped`硬化因子从32.3涨到91.7（材料极限截断点5.802897，单向行间隙仍正、从不活动），冻结二次问题沿搜索方向的曲率比真实Hessian小3.5到13.7倍使极小点过冲、线搜索折半。补上张紧距离行的横向几何刚度（`value=0`、`curvature=U'/q`、雅可比沿垂直方向，材料边与环向站点各一条辅助行，仅`U'>0`）后：treble末残差5842.3→0.0231N、round 0.1667→0.1544N，两例逐外层单调下降、8/8外层整步、零目标回溯；近似H与真实Hessian沿测试方向相对差由0.998降到1.7e-6。势能与力未改，legacy三件门禁前后一致，27项测试0失败。仍未到瞬态门（round 1.45e-5N、treble 9.3e-6N），拒因`maxOuterReached`；treble最后4外层每层约减半，round趋平于0.15N量级（残差是shape/materialLength/gas近抵消的余量）。成本：线性求解占子步75%到87%，稠密行由144涨到287（环向辅助行与主行同样含拟合链式项），机器非空载不作性能结论。

U6a（opus，集成分支，只针对两个固定状态）：1）外层上限16与32的诊断，判断是预算不足还是平台；平台处对真实势能梯度做差分确认梯度精确；2）若round平台成因是材料深度行缺`A·∇²D`曲率，先以局部（不含拟合链式）近似作辅助曲率行试一次并量代价，574条稠密行的完整版只报代价不实施；3）容差证据：按Astra第五节，在round与treble标准态静置600帧（产品步长）以「外层单调下降且残差不高于地板」提交，记录位置漂移、阻尼前形变速度RMS、面积比、与关键形态RMS，与legacy S3基线并列；用`7b824f7`的非精确梯度版本在同一判据下必须判红，作为坏实现的红测；据此提出有证据的残差门建议，不在本轨改门；4）按Astra第五节第3条分段测装配、预条件、线性求解、活动集在收敛区的占比，只报不改。不做动态拖拽、三态、颈标定与成本优化实现。

### 十一之补二：U6a结果与U6b/U6c定义（2026-09-20约13:30）

U6a（`494ba77`）：平台处梯度经含重算拟合的中心差分确认精确（相对差1.6e-6到1.8e-5）；外层收缩率恰等于`|1-曲率比|`，round近似H偏软约2倍（曲率比1.968、收缩0.9716）故96外层不到门，treble偏硬（0.2307）27外层过门。给材料深度行补只含局部项的`A·∇²D`辅助曲率行（`value=0`、宽度1）后round 53外层、treble 63外层首次都在产品`maxOuter=64`内过瞬态门，非零J只涨0.5%到0.7%，每外层墙钟反降8%到13%。600帧静置（地板1e-3/1e-4/1e-5N）形态、面积比、形变速度RMS三档逐位相同且第60帧后逐位不动、零自交；与关键形态刚体对齐RMS是固定差（round3.03mm、treble10.37mm，legacy0.27/0.12mm），只有round质心漂移随门变（16.9/12.6/2.7mm对legacy4.3mm）。坏实现红测：`7b824f7`同规则480/480零提交。容差建议：形态口径可放到1e-3N，漂移口径维持1e-5N量级；未改门。成本：收敛区线性求解占82%到90%，92%到95%的非零J在拟合链式稠密行（round272条、treble416条），结构化装配是唯一大项；每外层3.6ms/14.3ms，按53/63外层折算每子步约0.19s/0.9s（非空载）。另记：严格「逐层单调」在世界场景冷启动的前几个外层不成立（两顶点间跳动），探针改用尾部口径（全程不超首层、末层全程最小、不高于地板），坏实现仍判红。20项测试0失败，legacy门禁不变。

U6b（opus，集成worktree）：拖拽与三态的动态验收。产品driver`.convergedOnly`、`maxOuter=64`，记录拒因分布，不静默切bestIterate。round与treble各跑：放空静置600帧与再充到标准480帧、充到极限480帧（三态），主体抓取拖动0.3m用时1s后松手静置3s，细部拖动（treble取尾钩细部、round取颈根附近）后松手；记录跟随误差、抓点局部凹陷与远端形变、形变速度衰减、松手后与拖前形态的RMS、面积比、自交、拒因、每子步耗时，与U2 legacy基线并列；每关键帧输出轮廓位置并用matplotlib画成PNG（放空、标准、极限、拖拽中、松手后），先看序列再解释数字。旧按压只作观察。不改能量与求解器，不做颈标定。

U6c（opus，新worktree`claude/unified-neck`自`494ba77`）：颈厚度标定（Astra第四节加需求方补充）。在unified材料初始化处固定参考尺寸（颈静息长度按资产气嘴几何与固定`nozzleLambdaStd`，不再由厚度经`syncRegions`反推）、结口（唇与`tipThickening`边）保持绝对材料系数、可充气颈的轴向、环向与形态派生刚度共用同一厚度系数`s`；在目标姿态（关键帧max）沿normal到max的颈部整体变化模式`d`（含伸长与变宽，扣除颈轴平移与转动）用虚功公式求`s`，用新模型实际表压；再跑完整充气轨迹deflated到normal到max，逐帧输出气量、表压、颈根宽、颈长、唇宽与轮廓PNG；验收是normal到max颈长与颈根宽都随表压可见上升、max最大，deflated到normal允许先鼓后缩。若无正的稳定`s`或同一`s`不能兼顾normal形态与max鼓起，先查颈的轴向与环向静息尺寸是否被主体`lambdaStd`错误绑定，再报虚功分项与压力曲线升级。不改driver与求解器算法；新探针独立成文件避免与U6b冲突。

### 十一之补三：U6c结果（2026-09-20约14:50）

U6c（分支`claude/unified-neck`，`832648b`）：参考尺寸已固定（气嘴区静息长度、静息环向半径、静息弧长份额与自相似`lambda_std`一律按资产标准几何除以常量`assetNozzleLambdaStd=1.15`，断的是读取而不是关刷新，非气嘴区逐位不变），结口三条`tipThickening`边与唇口两站点保持绝对系数，可充气颈的轴向、环向与形态派生刚度共用`s`。虚功标定无正的稳定解：round `s=-774`、treble `s=-86.9`；颈材料在整个量程能出的虚功只有4.16N/3.68N，而要平衡的是3247N/326N，其中85%到102%是主体形态能量压在颈根（round形态项2747N，`lambda_ref=5.797`贴着截断点5.8029，硬化使形态刚度暴涨）。准静态松弛（`s=1`）：treble normal到max颈长+28.3%、颈根宽+34.0%方向正确但只到资产目标的1/3到1/2且唇宽+26.2%不受控；round颈长+470%、颈根宽-80%被抽成细刺（`static-vs-legacy-round-max.png`一眼可见）。成因实测：气嘴簇相似拟合的环向半径`r=|x-m|`把伸长当变宽罚，真正的变窄读不到（max帧拟合尺度0.509、颈根站点半径13.1mm对实际颈根宽1.6mm）；两个参考候选（1.15与1.0）失败方式相同。充气轨迹提交率在充气命令下降到0.01到0.02（每子步3.5到7.6s），成因是放空态`V_cap`只有标准态的1/92、斜坡第一帧表压即2.16e5Pa。legacy门禁不变，19项测试18绿1红（红为差分噪声下界，梯度无误）。按Astra第四节口径升级为模型问题：颈的环向需要真正量宽度的读数（颈根、结、唇对边距离）并与轴向分开；形态刚度随`T(lambda_ref)`进入硬化区是主体在颈根压住颈的来源；充气起步的压力尖峰与提交率崩塌是动态验收前必须解决的前置问题。待U6b动态结果到齐后合并成第二份升级包。

Fable读图（`u6c-neck/png/static-vs-legacy-*.png`，等比例）：round在normal的unified准静态平衡不是圆而是水滴，靠颈一侧约三分之一周长被拉成近直线的锥面，max更甚且颈成细刺；legacy两态都是圆体加短颈。treble在normal与max仍可辨识，孔比legacy小且max时被拉扁，颈短。round锥面的机理与U3d按压回退同源：局部深度`D_i=2r_i`随当前几何变化，靠颈一侧顶点被拉近中轴后深度变小、压力载荷`p·D`变小、曲率变小，直边自我维持。这是U3d「深度随当前几何」候选在最基本形状上的形态辨识反例，与颈标定失败一并进入第二份升级包；Astra此前拒绝的「参考局部深度」在拟合链式梯度修正后已无势能不一致问题（子步内深度为常量，势能对位置精确可导），可作为候选重新提出。

### 十一之补四：离席恢复点（2026-09-20约19:10）

需求方离席约14小时，Fable主对话在此之后压缩上下文，恢复时从本节接续，不重读全部历史。

当前在跑：只有U6b（opus，集成worktree`/private/tmp/balloon-u3/integration`，分支`claude/unified-integration`，起点`494ba77`，未提交；证据目录`data/investigations/rehaul-2026-09/single-ball/u6b-dynamics/`已有README、`plot_outlines.py`、`plots/`与round/treble分目录；round三态严格口径探针进程在跑，treble三态与最终报告未出）。已告知它不再有时间限制，估计剩余超过10小时才会向主对话发一条消息。U6c已完成并提交（分支`claude/unified-neck`，`832648b`，未合并）。所有其他轨均已结束。

U6b回报后要做的事，按顺序：1）核对其提交、用例数与PNG，读关键轮廓图（三态、拖拽中、松手后）形成自己的判断；2）写第二份Astra升级包`docs/handoff/astra-single-ball-response-2-2026-09-20.md`（文件名可调），主问题一个：深度与颈环向在2D里的表示，证据为U6c（颈标定无正解、气嘴簇相似拟合把伸长当变宽、round颈成细刺）与Fable读图（round在normal已成水滴，机理是局部深度随当前几何）以及U6b动态结果；两个直接相关子问题：形态刚度随`T(lambda_ref)`进入硬化区使主体在颈根压住颈（round形态项2747N占85%以上），充气起步放空态`V_cap`只有标准态1/92导致首帧表压2e5Pa与提交率崩塌；附Fable重新提出的候选「参考局部深度」（每站点`D_i=2·r0_i·lambda_ref`，子步内常量，势能对位置精确可导，已无Astra此前指出的势能不一致问题）及其预测；一页格式，命令与提交号见各README；3）更新PROJECT_STATUS顶部与本文件；4）不合并U6c与U6b到main，不派新工，等需求方转Astra。

分支与证据索引：U1系列`worktree-agent-aed456a7c59210e6d`（`1385968`）；U2`worktree-agent-a08ad8c0200014f1b`（`da29960`）；集成`claude/unified-integration`（`494ba77`，含U3b、U4、Astra`3e99b23`、U5`a853f34`、U6a）；颈`claude/unified-neck`（`832648b`）；Astra原始`codex/unified-fit-gradient`（`3e99b23`）。main只有文档与`UnifiedRows.swift`，产品默认legacy，未出包。

### 十一之补五：U6b中途读数（2026-09-20约20:00，需求方离席中）

U6b主动回报一次，全部为实测（产品口径`.convergedOnly`、`maxOuter=64`，非空载机器）：

- 成本分段：放空静置段每子步15到90ms；再充气与极限两段外层顶死64、内层PCG每子步累计4.6万到7.8万次，round每子步3.2到4.6s，treble约为round的4到6倍。全长S5加S7共3840子步，round已跑6小时45分未结束，treble同比例外推单只需10到25小时。
- 已完成：round与treble主体拖拽S6、细部拖拽S8全长严格跑完，提交率99.69%到100%；round与treble缩短版bestIterate三态跑完并出图；20帧/段严格口径提交率与成本诊断跑完，已定性为再充气段提交率1.3%、极限段0%，位置整段不提交、球不胀；11项测试0失败。
- 在跑：round全长严格（第7小时）、treble全长严格（刚起）、round全长bestIterate诊断（约1到2小时）、treble缩短版严格120/60/60帧（第3小时，作treble严格口径先期读数）；treble全长bestIterate诊断在腾出核后接起。估计全长三态还需12到20小时。

Fable处置：符合需求方「超过10小时可不再上弦」的条件，主对话保活已停，不再重新上弦。已要求U6b立即用显式路径提交已完成部分（S6/S8、缩短版bestIterate、20帧诊断、测试），各全长段结束后各自单独提交，不带`u6a-convergence-tolerance/logs/idle-commit-tests.log`。最终回报须标出全长严格口径下再充气与极限两段是否仍「整段不提交、球不胀」，以及bestIterate下球是否按预期胀起并保持形态辨识。

对第二份Astra升级包的意义（推断）：20帧诊断把U6c发现的「充气起步表压尖峰导致提交率崩塌」从起步一帧扩展到整个再充气与极限段，即目前模型加纪律口径下动态充气整段不可用，比静态两状态过门的结论更硬；这条应并入子问题二，并明确问Astra：是纪律口径（未收敛即拒绝）该在动态段放宽为bestIterate加残差上界，还是模型侧必须先消掉压力尖峰。拖拽S6/S8严格口径99.69%到100%提交则说明拖拽在现模型下可用，是本批可保留的正向结果。

### 十一之补六：收尾（2026-09-21）

需求方因额度告急要求收尾。U6b已按指示停跑并提交（`47bd54a`到`5698a1f`），treble全长严格口径两条被kill、无产出。第二份Astra升级包写在`docs/handoff/astra-single-ball-response-2-2026-09-21.md`（主问题：深度与颈环向表示；子问题：动态充气段提交策略、成本），收尾报告在`docs/handoff/fable-single-ball-wrapup-2026-09-21.md`。版本线定案1.x legacy、2.x重构，长跑纪律写入开发指引2.6/2.7。后续任务交还编排者，Astra答复前不派新工，不合并。
