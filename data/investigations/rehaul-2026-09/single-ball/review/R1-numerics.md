# R1复核（数值方案与接口视角）：反驳式核对(d)到(h)

只读复核，未改任何源码、未编译、未运行测试。算术核对用python3在本机完成，不进仓库。仓库状态为main提交`2849210`，核对对象为`docs/handoff/fable-single-ball-batch-2026-09-19.md`第三节与第四节、`docs/handoff/solver-principles-2026-09-19.md`第五节、`data/investigations/rehaul-2026-09/current-kernel-map-1.2.1.md`，以及`Sources/BalloonCore/`下的真实代码。

按任务约定：只有拿得出场景、量级、公式或代码行号的才记为反例；不评论文风与命名；不重复任务包已承认的边界（多腔、颈、接触、水不在本批）。

结论一览：

|主张|结论|最重的一条|
|---|---|---|
|(d)内层更新与两例手算|无反例|`d0`的`k==0`分支在本批是死代码，8个用例不会触发它（备注）|
|(e)接受判据与可行步长|有反例|可行起点之外「目标不增且违约不增」必然停滞，用任务包自己的第5例给出数字|
|(f)收敛判据门|有反例|单一`N·m`互补门不是合法判绿条件，给出可通过该门的粘连反例|
|(g)接口|有反例|`.unified`下`frameContacts`恒为空，退避观测在第一句就短路；反力返回的前提与现码不符|
|(h)拆分与`endSubstep`|有反例|`updateRegionGeometry`不刷新`perimeter`，把它换成`refreshRegionGeometry`会让legacy不再逐位一致|

---

## (d) 第3.5节内层更新：无反例

### 公式本身是冻结二次问题的驻点条件

冻结外层在`x`处的二次模型为

```text
Q(d) = 0.5*d^T (M/h^2) d - (M/h^2)(y-x)·d + sum_i [ u_i (J_i·d) + 0.5 k_i (J_i·d)^2 ]
```

对`d`求导置零，令`lambda_i = -h^2 (u_i + k_i (J_i·d))`，得

```text
d = (y-x) + M^-1 sum_i J_i lambda_i        （k_i == 0的项取lambda_i = -h^2 u_i，即d0里的-W*u*J）
u_i/k_i + J_i·d + (1/(k_i h^2)) lambda_i = 0
```

第二式正是`C(d) + a*lambda = 0`，`C(d) = u/k + J·d`、柔度`1/k`、`a = 柔度/h^2`。对单行做精确消元即`deltaLambda = -(C(d) + a*lambda)/(J M^-1 J^T + a)`，随后`d += M^-1 J^T deltaLambda`。所以任务包的写法不是近似，是该冻结问题的Gauss-Seidel精确行更新。单向行取`a = 0`、`lambda >= 0`是同一二次问题在`C >= 0`下的投影Gauss-Seidel，惯性项`M/h^2`正定保证收敛。产品原型`data/investigations/rehaul-2026-09/nonlinear-energy/NonlinearEnergyPrototype.swift`的内层与上式逐项一致（能量行含`alpha * energyMultipliers[rowIndex]`，墙行`diagonal = 1/m`、`max(0, ...)`）。

### 量纲

`C`的单位是`q`的单位。以弹簧行为例`q`取m：`a = (1/k)/h^2`的单位是`(m/N)/s^2 = 1/kg`，与`J M^-1 J^T`的`1/kg`一致；`deltaLambda`的单位是`m/(1/kg) = kg*m`。广义力乘`h^2`为`N*s^2 = kg*m/s^2*s^2 = kg*m`，一致。换到面积或体积行同样闭合：气体行`q = V`，`J = D*gradA`单位m^2，`J M^-1 J^T`单位`m^4/kg`，`a = V^2/(nRT h^2)`单位也是`m^4/kg`，`deltaLambda`单位`m^3/(m^4/kg) = kg/m`，而共轭广义力是压强`Pa`，`Pa*s^2 = kg/m`，一致。

### 一维弹簧加墙两例手算（第2、4、5例）

第2例（弹簧压墙，`m = 1kg`、`h = 0.1s`、`y = -0.1m`、`k = 100N/m`、`rest = -0.2m`、墙`x >= 0`），在解`x = 0`处线性化：

```text
u_s = k(x - rest) = 20N，柔度 = 0.01m/N，a = 0.01/0.01 = 1 (1/kg)
lambda_s = -h^2 u_s = -0.2 kg*m       残差 u/k + a*lambda = 0.2 + (-0.2) = 0
d0 = y - x = -0.1m
d = d0 + (lambda_s + lambda_w)/m = 0  =>  lambda_w = 0.3 kg*m >= 0
反力 = lambda_w/h^2 = 30.000000000000 N
```

与README第2例的`x = 0m`、反力`30N`、互补成立一致。符号方向正确：`lambda_s`为负表示弹簧把质点往`-x`拉（rest在`-0.2`），`lambda_w`为正表示墙沿`+J`（间隙增大方向）推。

第4例（干气活塞，`m = 2kg`、`h = 0.2s`、`y = 0.25m`、`k_s = 30N/m`、`rest = 0.4m`、`nRT = 0.3`、`p_env = 1.2`、`V = x`），正二次根`x* = 0.303601709121946`：

```text
u_s = 30(x* - 0.4) = -2.89194872634162        lambda_s = -h^2 u_s = +0.115677949053665 kg*m
u_g = p_env - nRT/x* = +0.211863270244304     k_g = nRT/x*^2 = 3.25471398897427
                                              lambda_g = -h^2 u_g = -0.00847453080977215 kg*m
能量行残差 u/k + (1/(k h^2)) lambda：弹簧0.000e+00，气体0.000e+00
位移闭合 (y - x*) + (lambda_s + lambda_g)/m = 6.9e-17 m
真实合力 m(x*-y)/h^2 + u_s + u_g = -3.7e-15 N
```

第5例（同一活塞加墙`x >= 0.36`）：

```text
惯性项 m(0.36 - 0.25)/h^2 = 5.5N，u_s = -1.2N，u_g = +0.366666666666667N
lambda_w = h^2 * (5.5 - 1.2 + 0.366666666666667) = 0.186666666666667 kg*m >= 0
反力 = lambda_w/h^2 = 4.666666666666663 N
```

与README第5例的`x = 0.36m`、反力`4.66666666666667N`一致，且`lambda_w >= 0`、`gap = 0`、互补成立。

### 定义域检查

`u/k`在气体绷紧支上有界：绷紧条件是`V_free > V_max`，即`nRT/V_max > p_env`，于是`|u| = nRT/V_max - p_env < nRT/V_max`，而`u/k = u*V_max^2/(nRT)`，故`|u/k| < V_max`。不会因为`k`小而溢出。切换点上`u = 0`、`u/k = 0`，行退化为零贡献，与松弛支的「无力无曲率」一致。

### 一条备注（不构成反例）

本批四个能量项没有一项会出现`k == 0`且`u != 0`：`n = 0`时任务包第3.1节定义`U_g = 0`（不是原型里的`p_env*V`、`u = p_env`、`k = 0`），材料在`lambda <= 1`时拉伸能量为0而弱压缩项`k_c > 0`，形态刚度有`shapeFloor = 0.1`下限，抓取与抓取阻尼的`k`都为正。所以`d0 = y - x - W*sum(k==0 ? u*J : 0)`里的求和项恒为零向量，第五节列的8个验证用例（含第3项「`n = 0`返回0且有限」）都不会走到该分支。实现若在这里写错符号或漏乘`W`，全部8例仍会通过。建议在`UnifiedEnergyTests`里加一条人造的`k = 0, u != 0`行，或直接在求解器里对该分支写断言。

---

## (e) 接受判据与可行步长：有反例

### e1「目标不增且违约不增」在可行域外必然停滞（需修订）

用任务包自己的第5例参数，只把起点从原型的`initial = [0.8]`改成`x0 = 0.30`（墙在`0.36`，即起点已违约`gap = -0.06m`）。目标函数

```text
Phi(x) = 0.5*m(x-y)^2/h^2 + 0.5*k_s(x-rest)^2 + p_env*x - nRT*ln(x)
```

数值（本机python3）：

```text
Phi(0.3000) = 0.933691841   gap = -0.0600
Phi(0.3036) = 0.933151670   gap = -0.0564   （无约束极小，x* = 0.303601709121946）
Phi(0.3300) = 0.962098787   gap = -0.0300
Phi(0.3450) = 1.004263259   gap = -0.0150
Phi(0.3600) = 1.064995374   gap =  0.0000   （唯一正确解，反力4.666666666666664N）
```

按第3.5节的判据逐外层模拟（每次内层给出指向墙的整步`d = 0.36 - x`，折半直到「Phi不增**且**最大违约不增」同时成立）：

```text
外层0：从x = 0.300000，接受alpha = 0.0625，到x = 0.303750，gap = -0.056250
外层1：从x = 0.303750，所有alpha（1, 0.5, ..., 1/1048576）都使Phi上升，折半耗尽，整步被拒
        >>> 永久停滞在gap = -0.056250，而正确解是x = 0.36
```

原因是`Phi`在`[x*, 0.36]`上严格单调上升，任何减小违约的位移都必然增大`Phi`。两项取「且」时不存在可接受步长，折半无法救。这正是filter类判据的已知失效，与步长下限无关。

`nonlinear-energy/README.md`的「局限」一节已经承认「其他输入若找不到同时满足正体积和目标不增的步长，原型会直接终止，尚未实现恢复策略」，原型里的`precondition(problem.objective(at: candidate) <= currentObjective + 1e-12, "line search did not find an objective-nonincreasing feasible step")`就是这条终止。问题在于第3.5节把同一条规则升格成真实求解器的接受判据，且没有配恢复策略。

本批可达路径（不是只在人造起点可达）：`.unified`下不跑`ContactSolver.project`，也不跑`clampFreshSelfCrossings`，上一子步若以`converged == false`或带残余穿入结束，下一子步的`x_n`就是违约起点；新出现的自接触行在候选首次生成的那一子步，`gap`本来就可能已经落在`(-rSpacing, 0)`内（`maxFeasibleStep`按第六节首版用`hasTrueSelfIntersection`，它只拦真交叉，不拦进入`rSpacing`带）。

修法（两选一，都要写进第3.5节）：

- l1精确罚merit加Armijo：`M(x) = Phi(x) + mu * sum(max(0, -C_i(x)))`，`mu`取严格大于本次外层最大乘子模。上例中`lambda* = 4.666666666666664N`：`mu = 5`时`M(0.30) = 1.233692 > M(0.36) = 1.064995`，整步一次通过且`x = 0.36`确实是`M`的极小（`M'(0.36^-) = 4.6667 - 5 < 0`）；`mu = 4`虽然也接受整步，但`M'(0.36^-) = 4.6667 - 4 > 0`，`M`的极小落在墙下方，收敛到错解。所以`mu > max|lambda|`这条阈值必须显式写出，不能随手取一个常数。
- 真正的filter：接受条件改成「目标下降**或**违约下降」（两者取或，并维护已被支配点的filter表），而不是现在的「且」。

无论哪种，`UnifiedSolveReport`都要能区分「因可行性缩步」与「因目标测试耗尽而拒绝」，见(g)。

### e2 treble孔环的有向面积符号（需修订，且任务包措辞与代码不符）

先给事实。`Resources/meshes/treble.balloonmesh`：`vertexCount = 144`，`loops = [{outer, start 0, count 96}, {hole, start 96, count 48}]`，只有1个腔`c0`，其`vertexIDs`共142项，顺序是`2..36`、跳到`102`、`102..143, 96..102`走完整个孔环、回到`36`、再`36..93`。也就是说孔环是按`nextVertex`**正向**遍历的，不是第3.1节说的「孔环反向遍历」。`SoftBalloon.swift:271-274`那条`else if prev[i] == j && loopOf[i] != 0`的反向分支对treble与donut都没有被触发（两份资产的孔环都在腔多边形里正向出现）。孔之所以贡献负面积，是因为孔环本身按构造约定存的就是顺时针（`SoftBalloon.swift:216`的参数注释），不是因为反向遍历。这一句需要改，否则U1按「反向遍历」去写梯度会把孔的符号弄反。

再给量级（按关键形态直接算有向面积，`PolygonMath.signedArea`口径）：

|形态|外环有向面积|孔环有向面积|`c0`区域有向面积|
|---|---:|---:|---:|
|standard|0.0738696|-0.000705935|0.0730824|
|deflated|0.00398055|-0.0000371787|0.00386666|

反例：第3.5节把可行步长定义成「全部区域有向面积保持正号」。treble的孔只占区域面积的`0.000705935/0.0730824 = 0.97%`（放空态`0.96%`）。孔完全塌掉到0，区域有向面积只涨`0.97%`；孔整个翻转（符号由负变正），区域有向面积也只涨`1.93%`，离变号还差50倍。所以这条可行性判据对孔环提供的保护是**零**。第五节第6项虽然要求「孔环保持为空（绕数判断）」，但那是测试末态的读数，不进`maxFeasibleStep`，拦不住单步跨过去。

修法：`maxFeasibleStep`里的符号检查按**环**做，不按区域净面积做。对每个`loopRanges`分别算有向面积，要求`outer > 0`且每个`hole < 0`，任一环符号翻转即缩步。donut六个扇区同理（各扇区都含一段孔弧）。

### e3 `hasTrueSelfIntersection`跨环盲区：核对后无反例

第六节说首版`maxFeasibleStep`可复用`hasTrueSelfIntersection`。该函数`SoftBalloon.swift:1745-1766`用的是全局下标距离`min(|i-j|, n-j+i)`而不是`ringDistance`，`foldSelfIntersectionMinRing = 3`。按理外环末尾与孔环开头（treble的95与96、0与143附近）会因为下标相邻被误当成「环上相邻」而跳过。实际核对：treble与donut的气嘴区`vertexIDs`都是`[0,1,2,93,94,95]`，而`BalloonMeshBuffers.swift:70-71`让喉道后声明、覆盖共享顶点的`regionOfVertex`，所以`0,1,2,93,94,95`本来就被气嘴排除；枚举全部跨环且下标距离`<= 3`的顶点对，剔除气嘴后剩余**0对**。两份资产都是0。所以这条盲区在当前七资产上不可达，不算反例。若将来改资产分环或改气嘴顶点数，这个巧合会失效，值得在`maxFeasibleStep`里直接换成`ringDistance`并对跨环对一律检查。

---

## (f) 收敛判据：有反例（单一`N·m`门不合法），并给出门的推导

### f1 round标准态的量级基准

按`Resources/meshes/round.balloonmesh`与`PhysicsConstants`、`LatexLaw.calibrated`静态推算（本机python3，非运行产品代码）：

```text
lambda_std = 4.354286，A_std = 0.073474 m^2，A_defl = A_std/lambda_std^2 = 0.00387525 m^2
V_std = c * A_std^1.5 = 0.0149818 m^3（14.98L），c' = 0.815947
t0 = 2.705e-4 m，T(lambda_std) = 310.273 N/m，膜压差 = 4410.26 Pa
n_std = (p_env + dp)V/RT = 0.64992 mol，气体质量 = 0.0188282 kg
附加质量 = 0.5 * 1.2043 * V_std = 0.00902143 kg，乳胶 = 0.0028 kg
总惯性质量 = 0.0306496 kg，逐顶点 m = 3.3188e-4 kg（气体与附加质量占87%，乳胶只占9%）
h = PhysicsWorld.substepDuration = 1/240 s = 4.1667e-3 s
D = dV/dA = 1.5 c' sqrt(A_std - A_defl) = 0.32289 m
逐顶点 |gradA| ≈ 周长/96 = 0.0108781 m，|J| = D|gradA| = 3.51244e-3 m^2
逐顶点气体力 |u*J| = 4410.26 * 3.51244e-3 = 15.4908 N
逐顶点重量 = 3.2546e-3 N
```

节点力的量级是`15.5N`，重量只有`3.3e-3N`，两者差4700倍。任何以「相对重量」定门的写法都会松4700倍，必须以`15.5N`为基准。

### f2 残差门（N）的推导

残差门不应当直接取一个绝对数，应当由验收本身用的速度门反推，因为`endSubstep`把残差变成速度而不是位置。

一次子步里残差`r`注入的速度增量是`r*h/m`。`endSubstep`的`velocityRetentionPerSecond`产品值是`0.4`（`PhysicsWorld.swift:2016`），每子步乘`k = 0.4^(1/240) = 0.996189401`。一个跨子步同号（相干）的残差达到的稳态速度是

```text
v_inf = (r*h/m) * k/(1-k)，1-k = 3.8106e-3
```

要求`v_inf`不超过S2/S3/S4用的静止判据`0.002 m/s`：

```text
round标准态（m = 3.3188e-4 kg）： r <= 6.09e-7 N     （相对15.5N为3.9e-8）
放空treble（只剩乳胶，m = 2.8e-3/144 = 1.944e-5 kg）： r <= 3.57e-8 N
```

瞬态场景（S1、S2）可以放宽到「单子步速度增量不超过速度读数分辨率`2e-4 m/s`」：

```text
round标准态： r <= m*2e-4/h = 1.59e-5 N
放空treble：  r <= 9.33e-7 N
```

结论：不存在一个跨状态通用的`N`门，差两个数量级；`UnifiedSolveReport.maxForceResidual`的判绿门必须按场景由`m`、`h`与`velocityRetentionPerSecond`算出来，静置场景（S3、S4）用`6.09e-7N`与`3.57e-8N`这一档，瞬态场景（S1、S2、S5、S6）用`1.59e-5N`与`9.33e-7N`这一档。建议直接把门写成速度形式`r*h/m*k/(1-k) <= 0.002 m/s`存进README，避免把某个具体的N值当成常数搬到别的形状上。

### f3 互补门：单一`N·m`门不是合法判绿条件（需修订）

若按「间隙容差乘最大反力」定门：间隙容差取`rSpacing`的1%（`rSpacing`按第四节是材料厚度量级，`2*t0 = 5.412e-4 m`，1%即`5.41e-6 m`），S1的20N按压分摊到三指宽受力面后单点反力约7N，门就是`5.41e-6 * 7 = 3.8e-5 N*m`。

反例：一条已经明确分离的行，`C = +1e-3 m`（是`rSpacing`的1.85倍，几何上根本没接触），却仍带`lambda/h^2 = 0.03 N`的粘连反力，乘积`|C*lambda| = 3e-5 N*m`，低于上面的门，判绿通过。而`0.03N`作用在`m = 3.3188e-4 kg`的顶点上是`90.4 m/s^2`的伪加速度，接近10g，正是原理文件第四节禁止的「分离时反力必须为0」。乘积门把「大间隙小粘连」和「小间隙大反力」混成同一个数，无法区分对错。

修法：把互补从判绿条件降为日志读数，判绿改成两条独立条件，二者都已在`UnifiedSolveReport`里有位置：

```text
maxUnilateralViolation <= 5.41e-6 m                       （穿入不超过rSpacing的1%）
对任何 C > +5.41e-6 m 的行，其 lambda/h^2 <= f2的力门          （分离行不许带反力）
maxComplementarity 仍然记录，但只作诊断，不参与判绿
```

若一定要保留一个`N*m`数，它只能取上面两条的乘积`5.41e-6 * 6.09e-7 = 3.3e-12 N*m`，这个数已经小到失去意义，反过来说明乘积形式不适合做门。

### f4「不能只看内层残差」的具体失效方式

三条，都有现成数字或现成代码。

一，冻结线性化的既有证据。`nonlinear-energy/README.md`的对照表：第4例冻结一次外层时内层自己的残差已经收敛，真实合力残差却是`0.393865N`，位置`0.298873786407767m`对真解`0.303601709121946m`差`4.73e-3 m`；第5例冻结时反力读成`4.91875N`而真值`4.66666666666667N`（偏差5.4%），平衡残差`0.252083N`。把`0.393865N`换算到round标准态的量级是节点力`15.5N`的2.5%。

二，二阶几何项被省略，内层残差对它完全不敏感。外层只用`k*J J^T`近似Hessian，真实Hessian还有`u * d^2q/dx^2`。round标准态上`u = -4410 Pa`、`d^2V/dA^2 = nu(nu-1)V/A^2 = 0.75*0.0149818/0.073474^2 = 2.081 m^3/m^4`，这一项与`k J J^T`同量级却不在冻结模型里。冻结问题解到机器精度，真实平衡仍不成立。

三，气体行在产品步长下几乎是硬约束，内层残差的分辨率天然不足。round标准态：

```text
k = nRT/V^2 = 7.05758e6，柔度 = 1.417e-7，a = 柔度/h^2 = 8.16143e-3
J M^-1 J^T = 96 * |J|^2/m = 3.56868
a/(J M^-1 J^T) = 2.29e-3
```

柔度项只占分母的`0.23%`，内层对这一行的行为与`a = 0`的硬约束几乎无异，行残差被压到`1e-12`所需的扫掠次数与真实平衡是否成立无关。所以第3.5节「收敛同时检查真实位置平衡残差、材料极限与单向互补，不看内层残差」这条是对的，本复核确认，并补充上面三条作为它的具体理由。

---

## (g) 接口：有反例（多处缺口），但都不阻塞U3

### g1 `UnifiedRow`能表达本批所需的全部行：确认

本批四项能量与两类硬行逐一对表：

|行|kind|indices/jacobian|value|curvature|
|---|---|---|---|---|
|气体（绷紧）|energy|区域全部顶点，`J = D*gradA`|`u = p_env - nRT/V_max`|`k = nRT/V_max^2`|
|气体（松弛、`n = 0`）|不发行或发`u = 0, k = 0`|同上|0|0|
|材料拉伸|energy|边的2顶点，`J = ±t`|`u = dU/dl`|`k = d^2U/dl^2`|
|弱压缩|energy|同上|`k_c(l - l0)`|`k_c`|
|材料极限|unilateral|同上|`C = lambda_lim*l0 - l`|0|
|矢高|energy|`i, i-s, i+s`三点，`J = (nrm, -0.5nrm, -0.5nrm)`|`kappa*(q - q*)`|`kappa`|
|抓取|energy|加权顶点集|`k_g(sum w x - target)`投影|`k_g`|
|抓取阻尼|energy|同上|`(c/h)(sum w (x - x_n))`投影|`c/h`|
|墙半平面|unilateral|1顶点，`J = n`|`C = (x - p)·n`|0|
|同球自接触|unilateral|顶点加边2端点|`C = dist - rSpacing`|0|

`indices`加`jacobian`加`value`加`curvature`四元组够用，`diagonal(masses:)`与`dot(_:)`的语义与(d)推出的更新式一致。这一条无反例。

### g2 跨球行与摩擦：接口确实不够，但不阻塞U3（备注）

`UnifiedRows.swift`的注释把`indices`定义为「同一气球内的顶点下标」，`diagonal(masses:)`也只接一个`masses: [Double]`。双球接触行需要`(球, 顶点)`二元下标或全局下标空间，现结构表达不了。摩擦行需要「本行乘子受另一行乘子约束」（`|lambda_t| <= mu*lambda_n`），现结构既没有界字段也没有伴随行引用。

但这两项都不在本批：第一节明确「不接窗口接触、双球接触」，U3的S1到S6全是单球。所以**不会阻塞U3**。既然文件已经在main且两轨共用，改动成本此刻最低，建议现在就把`indices`改成携带球标识、并给`UnifiedRow`加一个可选的`bound: (rowIndex: Int, scale: Double)?`，比接触阶段再改省一次合并裁决。

### g3 逐行乘子返回：前提与现码不符，真正的缺口在别处（需修订）

任务描述里「逐行乘子返回（供`frameContacts`与退避观测读取反力）」这个前提，核对后不成立：`WindowContactObservation`（`Sources/BalloonCore/RetreatStateMachine.swift:4-17`）只有`normal`、`windowID`、`isBalloon`三个字段，没有任何力；`RetreatStateMachine.observe`（`:162-190`）只用`contacts.isEmpty`短路、再按`a.normal.dot(b.normal) < -0.55`找对侧法向。退避从来不读反力。`UnifiedRow.jacobian`已经携带法向，这条需求本身不存在。

真正会出事的是另一件，而且在本批就可达：`b.frameContacts`的全部写入点都在第六节要跳过的接触投影里，即`PhysicsWorld.swift:2381-2382`（球球）、`:2742-2743`与`:2772-2773`（墙）、`:2786-2787`与`:2847-2848`（窗口）。`.unified`分支跳过接触投影后，`frameContacts`在`:2163`被清空之后再没有人写，恒为空数组；`:2635`调用的`retreat.observe`在`:166`的`contacts.isEmpty`处直接`decay`返回。S4的地面半平面行由测试自建，也不会产生观测。结论：`UnifiedContactRows`除了产出`UnifiedRow`，还必须产出`WindowContactObservation`（法向即行的`jacobian`方向，`windowID`与`isBalloon`按来源填），否则unified路径下退避语义整个失效。第六节的文件归属里没有这一项，需要补进`UnifiedContactRows`的产物清单。

### g4 `UnifiedSolveReport`区分不了(e1)的停滞（需修订）

现有字段只有`feasibilityBacktracks`（「线搜索是否曾因可行性缩步」）与`converged`。(e1)的停滞既不是可行性缩步，也不是普通未收敛，它是「目标测试把唯一能减少违约的方向全部否掉」。第3.5节要求「未收敛时保存输入、残差与原因并拒绝该候选」，但报告里没有`原因`。建议加两个字段：`objectiveBacktracks: Int`（因目标不增测试而缩步的次数）与一个拒绝原因枚举（至少区分`lineSearchExhausted`、`maxOuterReached`、`nonFiniteState`）。这也是判断(e1)修法是否生效的唯一读数。

### g5 `hardRows`与`maxFeasibleStep`两个闭包的划分不够（需修订）

三点，都是具体的。

一，闭包划分与行类别划分不重合。材料极限是硬单向行，但它由材料项（`terms`里的`UnifiedEnergyTerm`）产出，不由`hardRows`产出。所以「硬约束最大违约」这个接受判据必须同时扫`terms`吐出的`.unilateral`行和`hardRows`的行。现在的两路划分给人的印象是`terms`只出软行、`hardRows`只出硬行，实现照着写就会漏掉材料极限的违约，`maxUnilateralViolation`读数偏乐观。要么把材料极限也移到`hardRows`，要么在契约里写明「违约统计遍历两处的`.unilateral`行」。

二，线搜索每试一个候选都要重算违约，而`hardRows`是「行」级接口，没有只算`C`不算`J`的入口。按第3.5节，折半可能试到`1/1048576`，即最多20次，每次都要重建一遍全部墙行与自接触行的Jacobian。建议在`UnifiedSubstepProblem`里另加一个`hardViolation: ([Vector2]) -> Double`，只返回最大违约。

三，`maxFeasibleStep: ([Vector2], [Vector2]) -> Double`的两个参数没有标签，契约没说是`(x, d)`还是`(from, to)`。这不是命名问题：CCD必须拿到线段两端`(from, to)`，而有向面积符号检查只需要候选点，两种实现对同一个签名会给出不同答案。签名需要标签或注释固定为`(from:to:)`。

### g6 `A_ref`借`Region.targetArea`传递会外泄（需修订）

第3.3节要求「先把`region.targetArea`设为本子步参考面积`A_ref(n)`再调用`prepareBending`」，第五节明确「如需`prepareBending`或`targetArea`的可写入口，它们已是模块内可见，不要改`SoftBalloon.swift`」。但`targetArea`不是求解器私有：`Region.shapeParameter`（`Region.swift:436`）读它，`ReferenceExperiments.swift:383`读它，`Sources/balloonc/main.swift:133`打印它。`.unified`下`projectGasArea`被跳过，全仓原来仅有的两处写入（`SoftBalloon.swift:2295`、`:2312`）都不再执行，于是**最后一次外层迭代写进去的`A_ref`成为该子步对外的`targetArea`读数**，语义从「本子步平衡目标面积」变成「形态能量的自相似参考面积」。这两个量在按压场景下不相等。

修法：`A_ref`应该是`UnifiedShapeEnergy`自己的字段，`prepareBending`需要的那一路目标面积改由U1在调用前后备份与恢复`region.targetArea`，或者接受在`UnifiedSubstepProblem`里加一个`referenceAreas: [Double]`。这一条要在README里写明，因为它是「不改`SoftBalloon.swift`」这个约束带来的副作用。

---

## (h) 第六节拆分与`endSubstep`：有反例

### h0 `beginSubstep`的真实顺序（`SoftBalloon.swift:1613-1652`）

```text
1614 updateMasses
1617 selfPenetrationFade = 1.0
1618 selfPenetrationFadeDirection = .zero
1619 selfCCDWatch.removeAll
1620 previousPositions = positions
1621 accumulateHydrostaticForces（静压，写进externalForces）
1622 逐顶点：externalForces + 重力(乳胶+气体份额) + 浮力 -> velocities += f*dt/m；externalForces清零
1641 applyDragImplicit（隐式阻力）
1642 positions += velocities*dt（积分）
1643 updateRegionGeometry
1647 switch membraneSolver：projectMembraneBending / projectMembraneImplicit
1651 diagnosticStageHook("1预测+膜")
```

按第四节「`predictSubstep`只做质量、外力、阻力、积分，不碰膜」，逐位一致的切点只有一个：`1646`与`1647`之间。`1614`到`1646`全部必须留在预测段，包括`previousPositions = positions`（`:1620`，否则unified的`v = (x - x_n)/h`口径垮掉）与`selfPenetrationFade`那三行（`:1617-1619`）（`applyGrabSpring`在`PhysicsWorld.swift:2333`、`beginSubstep`在`:2346`，归零点必须夹在两者之间，注释`SoftBalloon.swift:1615-1616`已说明）。

### h1 `updateRegionGeometry`不刷新周长，「顺手改成`refreshRegionGeometry`」会让legacy不再逐位一致（需修订）

`updateRegionGeometry`（`SoftBalloon.swift:401-405`）**只写`region.area`**。全仓写`region.perimeter`的只有三处：`refreshRegionGeometry`（`:471-478`，仅`GasNetwork`构造时调用）、`projectGasArea`（`:2254`）、`updateVirialPressure`（`:3149`，在`endSubstep`末尾）。

于是legacy里`prepareBending`（在`projectMembraneBending`内部第一行调用，`:2428`，`projectMembraneImplicit`同样在`:2599`；实现在`:2841-2921`）读到的`region.perimeter`，是**上一子步`endSubstep`末尾**的值，而`region.area`是本子步刚积分完的值。`:2872`那行

```swift
lam = region.perimeter * (aT / region.area).squareRoot() / region.perimeter0
```

刻意混用了一个旧周长与一个新面积。这是现行行为，不是笔误。

反例：unified的能量项需要当前周长（材料`lambda_e`、气体`V_max(A)`的参考、形态的`lambda_ref`都要），最自然的做法是让`predictSubstep`调`refreshRegionGeometry()`而不是`updateRegionGeometry()`，一次把面积和周长都刷新。只要这么做，legacy的`prepareBending`在**第一个**子步就会读到新周长，`lam`变、`law.tension(lam)`变、`law.tensionSlope(at: lam)`变、`bendingRegionForce`与`bendingRegionStretch`变、膜投影结果变。A到E的68项对照与两种md5必然对不上。这就是任务要的「会让legacy不再逐位一致的拆法」。

正确做法：`predictSubstep`保持调用`updateRegionGeometry()`不动；unified路径需要周长时自己用`regionPerimeter(_:)`（`:514-517`）按当前位置算，不要依赖`region.perimeter`。同时要注意，`.unified`下`projectGasArea`被跳过，`region.perimeter`在整个子步里唯一的更新点变成`endSubstep`末尾的`updateVirialPressure`，即所有外层迭代看到的都是同一个上一子步的旧值，任何读它的代码都会得到与迭代无关的常数。

### h2 `prepareBending`必须每子步只调一次，不能每外层调一次（需修订）

`prepareBending`读`region.area`（本子步刚更新）与`region.perimeter`（旧值），算出`lam`、`tension`、`slope`、`bendingRegionForce`、`bendingGoal`、`bendingScale`（`:2919`的σ）。第3.3节要求「目标在本次非线性求解中固定」，原理文件第三节要求「不得跟随受压后的当前周长重新改成『已经压坏的形状就是目标』」。

反例：把`prepareBending`放进`UnifiedShapeEnergy.appendRows`里（最自然的位置，因为每次外层都要重算行），`region.area`会跟着`updateRegionGeometry`或求解器自己的几何刷新走。S1的20N按压下腔面积收缩，`lam = perimeter*sqrt(aT/area)/perimeter0`随`area`下降而上升，`T(lam)`在`lambda`约4.35附近已经进入硬化段，`bendingRegionForce = 2*T*D*scale*slack`随之上升，形态刚度随凹陷加深而变硬。结果是S1的正向判据「内陷随力单调」仍能通过（单调性不受影响），但按压手感变硬，恰好是第三节警告的失效，而现有输出项（内陷、对侧位移、质心漂移、面积比、最大lambda、耗时）里没有一项能看出来。

修法：`prepareBending`在`predictSubstep`之后、外层循环之前调用一次，把`bendingGoal`、`bendingScale`、`bendingLineForce`快照下来；外层每轮只用当前位置重算矢高`q`与其Jacobian，目标`q*`与刚度`kappa`固定。这条要写进第3.3节，现在的措辞只说了「目标固定」，没说实现上必须把`prepareBending`挪出迭代。

### h3 `diagnosticStageHook`标签（需修订，成本很低）

`:1651`的`diagnosticStageHook?("1预测+膜", self)`如果留在膜段末尾，legacy的hook序列逐字不变（`deflated_idle_main`整份输出逐字节相同这条才成立）。但第六节第3项要用`diagnosticStageHook`计数来证明「`positionSolver == .unified`时World不再调用旧投影」，而这个标签同时覆盖预测段和膜段，unified下只是不触发它，计数结果与「整个`beginSubstep`都没跑」无法区分。需要给膜段一个新标签（例如`"1.5膜后"`），并且新标签只在拆分后的膜段里发，legacy的`"1预测+膜"`原样保留在同一位置。

### h4 `.unified`下跳过`clampFreshSelfCrossings`的计数恒为0（需修订）

`clampFreshSelfCrossings`（`SoftBalloon.swift:1688-1738`）第一行就是`guard !selfCCDWatch.isEmpty else { return }`。`selfCCDWatch`在`beginSubstep:1619`清空，全仓唯一的追加点是`ContactSolver.swift:1231`，而`.unified`跳过`ContactSolver.project`。所以unified下该函数本来就立即返回，第六节说的「加一个unified分支跳过并计数」计出来的永远是0。

这与kernel map的要求冲突：那份文件对`clampFreshSelfCrossings`的处置是「新路径首批真实场景中关闭其判绿作用，**只记录是否本会触发**」。要记录「本会触发」，unified路径必须独立做一次「现在相交、子步起点不相交」的判定（用`positions`与`previousPositions`按`PolygonMath.segmentsIntersect`，口径照抄`:1693-1701`），而不是数一个恒为0的skip计数。S4放空静置600帧的「真自交数」如果只靠`hasTrueSelfIntersection`的末态读数，也漏掉了「本子步新造出又被下一子步的别的项推开」这一类。

### h5 `endSubstep`保留的速度级处理会掩盖求解残差（需修订）

保留`v = (positions - previousPositions)/dt`（`:1818`）是对的，而且在unified下`previousPositions`从`beginSubstep:1621`之后无人改动（膜段的`membraneTransport`搬运在`:2794`，unified不跑；接触搬运也不跑），所以`v = (x - x_n)/h`严格成立，符合原理文件第一节。这一条确认无问题。

问题在它后面的四件事：

- `velocityRetentionPerSecond`（产品值`0.4`，`PhysicsWorld.swift:2016`）。由f2的推导，任何低于`6.09e-7N`（round标准态）或`3.57e-8N`（放空treble）的相干残差，在稳态速度上都低于`0.002 m/s`判据，完全看不出来。它不是把残差消掉，而是给残差一个有界的终端速度，于是S3与S4的「形变速度RMS」这条读数对残差的分辨率被钉死在上述量级。
- `vibrationDamping = 0.40`、`vibrationDampingTau = 0.08`（`PhysicsWorld.swift:1990`、`:1995`）。`dampVibration`（`:1828`调用）按设计就是「只压比tau快的那一部分」，而约束之间解不完的残差正是高频交换模态（注释`:1826-1832`原话）。unified下它在`endSubstep`里、在任何读数之前执行，S3与S4读到的RMS是被压过的。
- `clampSpeeds`（`:1836`，`maxVertexSpeed = 6.0`）。kernel map的处置写得很清楚：「允许作为产品最终安全边界；验收同时记录帽前速度或命中次数，命中即查求解残差」。
- `contourCirculationDamping`产品值为0（`PhysicsWorld.swift:1994`，调用点`SoftBalloon.swift:1834`），本批不构成掩盖。

反例的具体形态：第六节S1到S6的输出清单里，没有任何一项是帽前速度或帽命中次数，也没有任何一项是阻尼前的形变速度RMS。所以一个带`1e-5N`量级相干残差的unified解，在S3与S4上会读出与legacy相当的RMS并判绿，而`maxForceResidual`超出f2的静置门两个数量级。

修法（不动产品行为，只加读数）：在`endSubstep`的unified分支里，在`v`回算之后、`velocityRetention`之前记一次形变速度RMS，在`dampVibration`之后记一次，在`clampSpeeds`之后记一次，同时记`clampSpeeds`的命中顶点数；S3与S4的判绿以`UnifiedSolveReport.maxForceResidual`是否满足f2的静置门为准，RMS只作旁证。

---

## 确认无问题的部分

- (d)的内层更新式、柔度、单向行`a = 0`与`lambda >= 0`、`k == 0`行进入`d0`的写法，以及`lambda`为广义力乘`h^2`的量纲，全部正确，第2、4、5例手算逐位对上（30.000000000000N、0.303601709121946m、4.666666666666663N）。
- 气体绷紧支上`|u/k| < V_max`有界，切换点`u = 0`使两支一阶连续，不会在`k`趋零时溢出。
- `UnifiedRow`的五个字段足以表达本批全部十类行。
- `hasTrueSelfIntersection`用全局下标距离代替`ringDistance`在treble与donut上不产生跨环盲区（剔除气嘴后为0对），不构成反例。
- unified下`v = (x - x_n)/h`严格成立，`previousPositions`不被任何保留的步骤搬运。
- 第3.5节「不看内层残差」这条判断正确，f4给出三条支撑理由。
- `.empty`命令确实把`moles`写成精确的0（`GasNetwork.swift:469-474`的`targetMoles`、`:724`的`goal = 0`），所以放空态的气体项按第3.1节返回恒零，与U1第7项的取值口径一致。
