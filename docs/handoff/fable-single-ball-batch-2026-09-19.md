# 单球阶段任务包：round与treble接入统一位置求解（Fable编排，2026-09-19夜）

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
若 V_free <= V_max(A)：松弛。U_g = 常数，对位置无力，无曲率
若 V_free >  V_max(A)：绷紧。U_g(A) = p_env*V_max - nRT*log(V_max/V_ref)
    u = dU_g/dV = p_env - nRT/V_max < 0，k = nRT/V_max^2，J = dV_max/dA * dA/dx = D*gradA，D = nu*V_max/A
n = 0：U_g = 0，无力
```

切换点两侧一阶导连续（都为0）。V_std取`Region.volume(standardArea)`的现值（决策与原理一致），A_std取`standardArea`。有向面积与梯度按原理文件复用`PolygonMath.signedArea`口径：`∂A/∂x_i=0.5(y_next-y_prev)`、`∂A/∂y_i=-0.5(x_next-x_prev)`；treble的腔多边形含孔环反向遍历与虚拟弦，梯度直接用区域`vertexIDs`的有序环，不改成绝对值。round与treble在资产层各为1腔，本批不实现多腔共同深度。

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
compressionFraction 默认0.05，是有单位的标定量（N/m），必须写进README并在放空场景报告其影响
```

材料极限作为硬单向行：`C = lambda_lim*l0 - l >= 0`，`lambda_lim`取`hardeningClamped`截断点`x=0.999`对应的lambda。

### 3.3 有限形态能量（本批主要校准点）

保留资产三态的局部曲率目标，写成可求值可求导的标量能量；不再做帧尾全局形状投影。

- 目标：复用`SoftBalloon.prepareBending`的目标形状与跨度几何（`bendingGoal`、`bendingScale`、跨度序列、`restArcPrefix`、`bendingThroatDistance`淡出），但先把`region.targetArea`设为本子步参考面积`A_ref(n)`再调用它。`A_ref(n)`由一维自相似参考平衡求得：`T(lambda)*P0*lambda/(A_defl*lambda^2) = max(0, nRT/V_max(A_defl*lambda^2) - p_env)`；松弛时`A_ref = A_defl`。目标在本次非线性求解中固定。
- 量：每个顶点`i`与每个跨度`s`一条「矢高」行`q = 顶点i相对弦(i-s, i+s)的有向垂距`（沿用`projectMembraneBending`的几何定义），目标`q*`取同一量在`bendingGoal`上的值乘`bendingScale`。旧跨度弦长行与轴向拉伸重复，退役，不进能量。
- 刚度（有单位）：`kappa_{i,s} = shapeStiffnessScale * 4 * F_i / L_{i,s}`，`F_i = 2*T(lambda_ref)*D_ref(lambda_ref)*tensionScale*thicknessScale*slack_i`（N），`L`为目标弦长（m）。`shapeStiffnessScale`无量纲默认1，是本批唯一允许标定的形态倍率。不用`region.depth()`（带人为下限），不用`bendingRegionForce`现值。
- 放空淡出：沿用`slack`的smoothstep，但下限`shapeFloor`默认0.1而不是0，理由是完全归零后放空球没有任何形态记忆，只剩弱压缩项，与用户接受的「小、软、皱缩剪影」不符。`shapeFloor`同样是标定量，放空静置与「放空仍可拖、柔软」两项要报告它的影响。
- 跨区域跨度用中心顶点单一sigma是已知不自洽点（`SoftBalloon.swift:2667-2669`），round与treble只在气嘴附近出现，本批沿用交界淡出并记录，颈阶段再处理。

若标准态辨识、局部按压软、松手回弹、放空柔软四者不能在同一`shapeStiffnessScale`下成立，不要扫倍率，把反例（场景、数字、序列）写进README并回报，这是需要重新分配模型职责的信号。

### 3.4 抓取

`U_grab = 0.5*k_g*|sum(w_i x_i) - target|^2`，`k_g = omega^2 * m_total`（沿用`PhysicsWorld.grabAngularFrequency`），阻尼写成隐式行`U_d = (c/(2h))*|sum(w_i (x_i - x_n,i))|^2`、`c = 2*zeta*omega*m_total`。目标点每外层迭代重读。首批不做力上限，记录实际抓取力峰值；决策151的渐进阻力与放软留到接触阶段。

### 3.5 求解步骤

按原理文件§五：外层在当前x重新线性化，内层对同一冻结二次问题累计乘子；`d0 = y - x - W*sum(k==0 ? u*J : 0)`；能量行`C(d) = u/k + J·d`、柔度`1/k`、`a = 柔度/h²`；硬单向行`C(d) = gap + J·d >= 0`、`a = 0`、`lambda >= 0`；`deltaLambda = -(C(d) + a*lambda)/(J M^-1 Jᵀ + a)`；`d += M^-1 Jᵀ (lambdaNext - lambda)`。每次外层开始乘子置零。可行步长由全部区域有向面积保持正号与自交CCD决定；接受判据用真实总目标`Phi(x)`（惯性加各能量精确值）不增且硬约束最大违约不增，否则折半。收敛同时检查真实位置平衡残差、材料极限与单向互补，不看内层残差。未收敛时保存输入、残差与原因并拒绝该候选，不以帽或复位判绿。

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
    var maxFeasibleStep: ([Vector2], [Vector2]) -> Double  // 面积正号与CCD给出的alpha上限
}
func solve(_ p: UnifiedSubstepProblem, tolerances: ...) -> (positions: [Vector2], report: UnifiedSolveReport)
```

U2提供给U3的接线：`SoftBalloon.predictSubstep`（只做质量、外力、阻力、积分，不碰膜）、`SolverOptions.positionSolver`（`.legacy`/`.unified`，默认legacy）、`PhysicsWorld.positionSolver`静态开关、`PhysicsWorld.substep`中unified分支调用`UnifiedSubstepDriver`协议（U2定义，U3实现）、`UnifiedContactRows`（墙半平面行、同球自接触行、可行步长函数）。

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

文件归属：`Sources/BalloonCore/SoftBalloon.swift`（只拆`beginSubstep`为`predictSubstep`加旧膜投影，legacy调用顺序与结果逐位不变；`endSubstep`加一个unified分支跳过`clampFreshSelfCrossings`并计数）、`Sources/BalloonCore/GasEnvironment.swift`（`SolverOptions.positionSolver`）、`Sources/BalloonCore/PhysicsWorld.swift`（静态开关、`substep`的unified分支：预测后调用driver，跳过接触投影、内部约束、`applyGrabSpring`、6.5兜底与翻转复位，保留气体网络、表面力、拖动平移、`projectKnot`（记录其位移作诊断）与速度回算）、`Sources/BalloonCore/ContactSolver.swift`（新增只读入口：给定候选与当前位置返回最近特征、间隙与梯度，不改`project`）、新建`Sources/BalloonCore/UnifiedDriver.swift`（`UnifiedSubstepDriver`协议与World需要传入的上下文：dt、env、options、墙、抓取、候选）、`Sources/BalloonCore/UnifiedContactRows.swift`（墙半平面单向行；同球顶点对边自接触行，间距用现有`rSpacing`口径；`maxFeasibleStep`：全部区域有向面积保持正号加自交CCD，可复用`hasTrueSelfIntersection`做首版）、`scripts/dev/unified_main.swift`、`Tests/BalloonCoreTests/UnifiedWorldHookTests.swift`、`data/investigations/rehaul-2026-09/single-ball/u2-world-hooks/`。

产物与验证：

1. legacy逐位不变证据：A到E参考对照68项0失败且规范化JSON的两种md5与基线相同（`5f3d81379cfd2a76207b7d702f27de96`与`bdcf5a12deee0385682f45ed7305dacd`，规范化口径见指引决策180与193，命令见指引§11）；`press --quasi --grab 5`仍为20.10mm与max_lambda5.957；`deflated_idle_main --shape treble --case baseline`整份输出与拆分前逐字节相同。检测的是拆分引入的顺序或状态差异。
2. 探针`unified_main.swift`（amalgamate方式编译，`--solver legacy|unified`，unified在U3接通前报「未接线」并退出非0）。场景：S1 round准静态按压5/14/20N（内陷、对侧位移、质心漂移、面积比、最大lambda、每子步耗时）；S2 round按压20N保持1.5s后松手（深度时间序列、回弹峰速、形变速度RMS降到0.002m/s的时刻、末态与按压前RMS）；S3 treble标准态静置240帧（与关键形态刚体对齐RMS、面积比、形变速度RMS）；S4 treble放空静置600帧（与C2口径一致：形变速度RMS、真自交数、面积/A_defl、包围框）；S5 由S4末态再充到标准480帧（面积恢复比、形状RMS、最大lambda、自交数）；S6 round抓取拖动0.3m用时1s（跟随误差、抓点局部凹陷、抓取力峰值）。每场景输出逐帧CSV与汇总JSON，legacy基线结果存入`u2-world-hooks/legacy-baseline/`。
3. `UnifiedWorldHookTests`：`predictSubstep`加旧膜投影等于原`beginSubstep`（同输入位置逐位相同）；`positionSolver == .unified`时World不再调用旧投影（用`diagnosticStageHook`计数或等价方式）；墙行与自接触行的间隙和梯度用有限差分核对。
4. 直接相关套件：`ReferenceExperimentTests`、`WorldTests`、`LegacyPhysicsWorldTests`、`ContactTests`、`SurfaceForceTests`、`CollapseResistanceTests`、`DeflatedIdleStabilityTests`、`GrabAnchorTests`；报告实际执行数。

不做：实现driver的求解（那是U3用U1的求解器做）、改能量模型、跑全量。

## 七、轨U3（U1与U2完成后，opus）：合并、接通与动态验证

合并两分支到一个新worktree，实现`UnifiedSubstepDriver`：组装U1四项能量与U2墙、自接触行，调用U1求解器，提交位置一次，由现有`endSubstep`回算速度。跑第六节S1到S6的unified与legacy对照，先看序列再解释数字。通过判据按第一节正向门；任何一项失败先区分实现错误与模型矛盾，模型矛盾按主提示词升级流程整理证据。

## 八、复核R1（opus，只读）

对第三节模型定案与第四节接口做反驳式复核：给出具体反例（场景、量级、公式）或写明无反例。重点是松紧切换的一阶连续性与与`GasNetwork`平衡压力读数的兼容、矢高刚度`4F/L`的量纲与多跨度叠加、材料能量导数与`equilibriumArea`一致性、内层更新符号。不改代码、不编译。
