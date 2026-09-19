# R1复核（物理与量纲视角，只读）

复核对象：`docs/handoff/fable-single-ball-batch-2026-09-19.md`第三节3.1、3.2、3.3与第四节接口契约。
基线：main提交2849210，worktree分支`worktree-agent-aed456a7c59210e6d`。
方法：读文档与真实代码，用python3做算术核对。没有编译、没有跑测试、没有改任何源码。
口径：本文件只针对被指派的主张给反例或确认，不评论文风与命名，不重复任务包已声明的边界（多腔、颈与结口、接触、水不在本批）。

## 零、复核用的真实量（全部由资产与源码复算）

取值来源：`Resources/meshes/round.balloonmesh`、`Resources/meshes/treble.balloonmesh`、
`Sources/BalloonCore/PhysicsConstants.swift`、`Sources/BalloonCore/LatexLaw.swift`、
`Sources/BalloonCore/Region.swift:121-131`（`standardVolume`与`volumeCoefficient`的构造）、
`Sources/BalloonCore/MeshAsset.swift:265`（腔用`A_defl = A_std/λ_std²`的便利构造）。

|量|round|treble|
|---|---:|---:|
|腔数（chamber）|1|1|
|喉道数（nozzle）|1|1|
|顶点数|96|144（外环96、孔环48）|
|λ_std|4.354285714|4.354285714|
|A_std（腔净有向面积，m²）|0.073474|0.073082|
|A_defl = A_std/λ_std²（m²）|0.0038752|0.0038546|
|V_std = Region.volume(A_std)（m³）|0.014982|0.014862|
|D_std = 1.5·V_std/A_std（m）|0.30586|0.30497|
|P0（腔膜边静息周长，m）|0.23985|0.34376|
|腔膜边条数|91|139|
|n_std（molesForEquilibrium口径，mol）|0.64992|0.65659|
|标准态腔平衡压差（Pa）|4410.3|6354.8|
|标准态平均边长l（m）|0.011480|0.014740|
|静息平均边长l0（m）|0.0027862|0.0036190|
|bendingStrides|16,8,4,2,1|8,4,2,1|

常数：p_env = 101325Pa、RT = 2437.3847J/mol、t0 = 2.7059e-4m、c1 = 1.8e5Pa、c2 = 1.8e4Pa、
λ_max = 5.805714、latexMass = 2.8e-3kg（整只乳胶重0.027459N）。

一条关键的资产事实：round与treble在标准关键形态上，全部腔膜边的λ精确等于4.354285714（treble孔环48条边也一样），
即`unstretchedEdgeLength`就是标准关键形态边长除以λ_std。所以「自相似参考变形」在标准态是精确成立的，
λ_ref作为区域级标量在标准态没有误差。放空关键形态不是这样，见反例B2。

## 一、3.1气体松紧切换

### 1.1 切换点两侧一阶导连续：无反例

绷紧支`u = dU_g/dV = p_env - nRT/V_max`。切换条件是`V_max(A) = V_free = nRT/p_env`，代入得
`u = p_env - nRT/(nRT/p_env) = 0`。位置力为`u·J = u·D·gradA`，在切换点为零；松弛支恒为零。
所以力在切换面`{A(x): V_max(A(x)) = V_free}`两侧都连续趋于0，一阶导连续成立。
二阶导（曲率k）从0跳到`nRT/V_max²`，文档没有声称C2，不算反例。

### 1.2 n=0无力：无反例

n=0时`V_free = 0 <= V_max(A)`对任何A>0恒成立，永远落在松弛支，力为0，且不会去算`log(0)`。
`toEmpty`命令确实把腔气量写成精确的0：`GasNetwork.swift:714-731`的`rampTotal`在`target == .empty`时
`goal = 0`、`delta = goal - current`，没有下限保护；`PhysicsWorld.swift:1860-1862`只在自动充气开启时跳过。
所以「n=0」不是极限状态而是S4放空静置场景的真实状态。

### 1.3 放空态外压不再施加约7000N/m线力：无反例，复算值7117.4N/m

按原理文件在n=0的写法`U_g = p_env·V(A)`，对轮廓的线力密度为
`p_env·dV/dA = p_env·ν·V(A)/A`。在round的A_defl处：

```
V_max(A_defl) = V_std·(A_defl/A_std)^1.5 = V_std/λ_std³ = 0.014982/82.563 = 1.81474e-4 m³
D = 1.5·V_max(A_defl)/A_defl = 1.5·1.81474e-4/0.0038752 = 0.070243 m
p_env·D = 101325·0.070243 = 7117.4 N/m
```

量纲核对：Pa·m = (N/m²)·m = N/m，是沿轮廓的线力密度。沿P0 = 0.23985m积分得1707N，
是整只乳胶重0.027459N的6.2e4倍。3.1对这条反例的描述在量级上成立（文档写「约7000N/m」、「约0.03N」）。
新写法在n=0落在松弛支，这个力确实被消掉。treble同一算法给7098.4N/m。

### 1.4 「1.2%V_std」作为开始绷紧门槛：无反例，量级相符，但系统偏高约1.6倍

算术先确认：`V_max(A_defl)/V_std = (A_defl/A_std)^1.5 = (1/λ_std²)^1.5 = 1/λ_std³ = 1.2113%`，
round与treble都是1.2113%（λ_std相同）。绝对值round为1.81474e-4m³，即181mL。

与真实12英寸乳胶气球从平铺到鼓起的对照：`BalloonCalibration.unstretchedAreaTwoLayers`
= 2·(π/4·0.075·0.070 + (0.135-0.075)·0.024) = 0.0111267m²，这是真实可用的未拉伸乳胶双层面积。
它围成的最大体积是同表面积的球：r = sqrt(0.0111267/(4π)) = 0.029756m，V = 1.1035e-4m³ = 110mL = 0.74%V_std。

模型的181mL比真实的110mL高1.64倍，原因可以精确解释：模型的「同剪影球」半径
r = sqrt(A_defl/π) = 0.035130m，表面积4πr² = 0.015508m²，比真实乳胶面积多39.4%，
而体积按面积的1.5次方走，1.394^1.5 = 1.645。

结论：0.74%与1.21%是同一量级，主张成立。但这1.64倍是系统性的（2D剪影球的表面积大于真实平铺乳胶），
再充气曲线在「刚开始鼓起」那一段会比真实气球晚约0.5%V_std才吃上力，建议在S5的README里记一行，不需要改模型。

### 1.5 从n=0再充气时A_ref(n)与形态淡入能否连续启动：无反例

绷紧门槛`n* = p_env·V_max(A_defl)/RT = 101325·1.81474e-4/2437.3847 = 7.544e-3mol = 1.161%·n_std`。

n <= n*时A_ref = A_defl，λ_ref = 1。n略大于n*时在λ = 1附近线性化：
LHS = T(λ)·P0/(A_defl·λ) ≈ K·(λ-1)，K = 12·t0·c1·P0/A_defl = 584.47·0.23985/0.0038752 = 3.618e4Pa；
RHS = nRT/(V_max(A_defl)·λ³) - p_env ≈ p_env·(ε - 3(λ-1))，其中n = n*(1+ε)。
解得`λ-1 = p_env·ε/(K + 3p_env) = 0.298·ε`，斜率有限且非零，从λ=1连续启动。
数值验证（二分求根，与上式同一方程）：

|n/n_std|λ_ref|A_ref/A_defl|slack原值|slack取shapeFloor后|F = 2T·D_ref·slack（N）|
|---:|---:|---:|---:|---:|---:|
|0|1.0000|1.000|0.000|0.100|0.000|
|0.0116|1.0000|1.000|0.000|0.100|0.000|
|0.0200|1.1846|1.403|0.0044|0.100|0.052（floor后1.180）|
|0.0500|1.6039|2.573|0.0620|0.100|1.609（floor后2.598）|
|0.1000|2.0228|4.092|0.2135|0.2135|8.206|
|0.4000|3.2141|10.330|0.9716|0.9716|87.383|
|1.0000|4.3543|18.960|1.0000|1.0000|189.800|

形态目标侧：`prepareBending`用`aT = max(targetArea ?? standardArea, deflatedArea)`反查
`KeyframeSet.shapeParameter(table:area:)`得s_key，再取`bendingGoal = kf.position(v, s: sk)`，
`bendingScale = sqrt(aT/|A(bendingGoal)|)`，`slack`是`(aT-A_defl)/span`的smoothstep。
这四个量都是A_ref的连续函数，A_ref又是n的连续函数，所以淡入连续。
注意连续启动的起点是F = 0（见反例C3），不是shapeFloor托住的某个正值。

### 1.6 与GasNetwork当前用equilibriumPressure做喷流与读数：本批范围内无反例，附一条量化备注

范围核对（单只已打结气球、moles不变）：

- round与treble在资产层各只有1个chamber（已逐条读`chambers`数组），所以
  `GasNetwork.solveFlow`在`k < 2`处直接返回（`GasNetwork.swift:1157-1158`），
  `equilibriumPressure(moles:)`那条线性化路径根本不执行，不会改气量。
- 喷流分支的门是`nozzleOpen && dpDrive > 0 && ...`（`GasNetwork.swift:1004`），已打结时`nozzleOpen`为假，
  不扣气量、不加推力。
- 因此本批范围内moles确实不变，equilibriumPressure不产生气量上的矛盾。

量化备注（不是反例，因为它只落在已声明不在本批的颈上）：`chamberPressures`仍由
`Region.equilibriumPressure`写入（`GasNetwork.swift:981`、`:1053`），再变成气嘴喉道的`imposedPressure`。
这个读数是一维平衡压差，不是新模型的当前几何气压。两者在标准态完全相同（都是4410.3Pa），
但按压时分叉（round，n = n_std，等周长下按面积缩减量计）：

|腔面积变化|legacy equilibriumPressure|新模型nRT/V_max(A) - p_env|差|
|---:|---:|---:|---:|
|0|4410.3Pa|4410.3Pa|0Pa|
|-2%|4552.7Pa|7663.5Pa|3110.8Pa|
|-5%|4789.1Pa|12866.7Pa|8077.6Pa|
|-10%|5259.2Pa|22513.6Pa|17254.4Pa|

也就是说新模型要的「真实按压能压缩气体、提高内压」在这个读数上看不到。本批只影响气嘴喉道的目标几何，
不改腔的位置解；颈阶段接手时必须换口径，否则按压时脖子不会响应。

### 反例A1（需修订）：松弛支的`U_g = 常数`没有定义常数，会打断3.5的线搜索接受判据

3.1只写「松弛。U_g = 常数，对位置无力，无曲率」，又单独写「n = 0：U_g = 0」。
但3.5的接受判据是「用真实总目标Phi(x)（惯性加各能量精确值）不增」。若实现按字面把松弛支取0、
绷紧支按`p_env·V_max - nRT·log(V_max/V_ref)`求值，Phi在切换面上就是不连续的。

量级（round，n = n_std = 0.64992mol，V_ref取V_std）：

```
nRT      = 0.64992·2437.3847 = 1584.28 J
V_free   = nRT/p_env = 1584.28/101325 = 0.0156356 m³
切换点上 U_taut = p_env·V_free - nRT·ln(V_free/V_std)
                = 1584.28 - 1584.28·ln(1.043638)
                = 1584.28 - 1584.28·0.042712 = 1516.6 J
```

即跨越切换面时Phi会跳1516.6J。作为对照，同一子步里Phi中真正在变的部分：
惯性项`(x-y)ᵀM(x-y)/(2h²)`在位移1e-4m、单顶点质量2.917e-5kg、h = 1/600s时只有约5e-6J，
材料与气体能量的子步内变化在1e-3到1e-1J量级。1.5e3J的阶跃会完全支配折半线搜索，
表现是每次跨越切换面都被判为「Phi增大」而无限折半。

修法（写清楚即可，不改模型）：把气体项写成一个变量`V_g = min(V_free, V_max(A))`上的同一个势能
`U_g(V_g) = p_env·V_g - nRT·ln(V_g/V_ref)`，松弛支的常数就自动是`nRT·(1 - ln(V_free/V_ref))`，
一阶导与能量值同时连续；n = 0时nRT = 0，U_g退化为`p_env·V_g`且V_g恒为0，仍得U_g = 0，与原文不冲突。

## 二、3.2材料边能量

### 2.1 自相似变形下与`Region.equilibriumArea`的均匀张力平衡一致、D两侧相消：无反例

推导（写出中间步骤）。自相似参考变形`l_e = l0_e·λ`、`A_ref(λ) = A_defl·λ²`：

```
材料侧： dU_mat/dλ = Σ_e l0_e·(dU_edge/dl)
                   = Σ_e l0_e·2·T(λ)·D_ref(λ)·tensionScale·thicknessScale
                   = 2·P0·T(λ)·D_ref(λ)·tensionScale·thicknessScale
气体侧： dU_g/dλ  = (p_env - nRT/V)·dV/dλ = -p_gauge·(dV/dA)·(dA_ref/dλ)
                   = -p_gauge·D_ref(λ)·2·A_defl·λ
令 dU_mat/dλ + dU_g/dλ = 0：
   2·P0·T·D_ref·ts·th = p_gauge·D_ref·2·A_defl·λ
D_ref 两侧同阶出现，相消（与ν取1.5还是2无关）：
   p_gauge = T(λ)·ts·th·P0/(A_defl·λ)
```

对照`Region.equilibriumArea`里的膜项（`Region.swift`的`f(a)`）：
`dpMem = law.tension(lam)·tensionScale·thicknessScale·per/a`，在自相似构型下
`per = P0·λ`、`a = A_defl·λ²`，得`dpMem = T(λ)·ts·th·P0/(A_defl·λ)`，与上式逐项相同。
blob腔走的是`useReference = false`分支（用当前多边形自相似），但在自相似构型下
`lam = perimeterNow·sqrt(a/areaNow)/P0`退化为`sqrt(a/A_defl)`、`per`退化为`P0·lam`，与参考分支同值，
所以对round与treble同样成立。

数值验证（比第五节第4条要求的0.5%强）：n = n_std时两条路径给出的平衡面积完全相同。
legacy：`volume(A_std) = volumeCoefficient·(A_std - A_defl)^1.5 = standardVolume = V_std`（构造上恒等），
于是`pGas = n_std·RT/V_std - p_env = 4410.3Pa`，`dpMem(A_std) = 4410.3Pa`，f(A_std) = 0。
新模型：`V_max(A_std) = V_std·(A_std/A_std)^1.5 = V_std`，同样得λ_ref = 4.3543、A_ref = A_std。
两个体积映射在A_std处恒等，这是它们能对接的原因；离开A_std它们的导数不同
（A_std处legacy的dV/dA = 1.5·V_std/(A_std-A_defl) = 0.32288m，新模型D = 1.5·V_std/A_std = 0.30586m，
差5.3%），第五节第4条的0.5%门是在A_std附近量的，不冲突。

### 2.2 k = d²U/dl²恒非负：无反例

先把D_ref写成λ的显式函数（ν = 1.5）：

```
V_max(A_ref) = V_std·(A_defl·λ²/A_std)^1.5 = V_std·λ³/λ_std³
A_ref        = A_defl·λ² = A_std·λ²/λ_std²
D_ref(λ)     = 1.5·V_max(A_ref)/A_ref = (1.5·V_std/A_std)·(λ/λ_std) = D_std·λ/λ_std
```

即D_ref是λ的正比例函数（round D_std = 0.30586m，D_ref(1) = 0.070243m、D_ref(λ_std) = 0.30586m）。于是

```
d[T·D_ref]/dλ = (D_std/λ_std)·[T(λ) + λ·T'(λ)]
k = (2/l0)·d[T·D_ref]/dλ·tensionScale·thicknessScale
```

符号论证：`LatexLaw.tension`在λ>1时是三个正因子的乘积
`2t0·(c1 + c2λ²)`、`(1 - λ^-6)`、`hardeningClamped(λ)`。前两个在λ>1上严格正且严格递增。
第三个：`x = (λ²-1)/(λ_max²-1)`随λ递增，`min(x, 0.999)`不减，`x^4`不减，
`1 - x^4 >= 1 - 0.999^4 = 3.994e-3 > 0`，所以`H_c = 1/(1-x^4)`正、不减、有界（最大250.4）。
三个正的不减因子（至少一个严格递增）之积严格递增，故λ>1时T>0且T'>0，
`T + λT' > 0`，k > 0。截断点x = 0.999（λ = 5.80289）处T'有跳变但仍为正，不改符号。

差分近似不改结论：`tensionSlope`是单调函数的中心差分`(T(λ+0.01)-T(max(λ-0.01,1)))/步长`，
单调函数的差商恒非负，所以用它代替解析导数不会把k变负。

量纲：T[N/m]·D_ref[m] = [N]，`dU/dl = 2·T·D_ref`[N]（能量对长度的导数就是力，正确）；
`k = (2/l0)·d[T·D_ref]/dλ`[1/m]·[N] = [N/m]，与`0.5·k·(Δl)²`相配，正确。

数值（round，l0取腔平均2.7862e-3m）：λ = 1.2时k = 1.597e4N/m，λ = 2时k = 1.129e4N/m，
λ = λ_std时k = 4.936e4N/m。k在λ≈2附近有极小值但始终为正，与上面的符号论证一致。

备注（不是反例）：`tensionSlope`在λ <= 1时走的是单边差分
`(T(1.01) - T(1.0))/0.01 = 622.1N/m`，比解析的`initialTensionSlope = 12·t0·c1 = 584.5N/m`高6.4%。
k_c用T'(1)时会跟着高6.4%，README里注明用的是哪一个即可。

### 反例B1（需修订，量纲）：`compressionFraction`在给定公式里是无量纲量，不是N/m

3.2写`k_c = compressionFraction·(2·T'(1)·D_ref(1)/l0)·缩放`，又写
「compressionFraction默认0.05，是有单位的标定量（N/m）」。这两句不能同时成立：

```
2·T'(1)[N/m]·D_ref(1)[m]/l0[m] = [N]/[m] = [N/m]
```

括号里的量已经是N/m，前面的系数必须无量纲。按无量纲读，round得

```
k_c = 0.05·2·622.1·0.070243/2.7862e-3 = 1658.0 N/m   （T'(1)取tensionSlope(1)）
k_c = 0.05·2·584.5·0.070243/2.7862e-3 = 1557.8 N/m   （T'(1)取解析值）
```

treble（l0 = 3.6190e-3m、D_ref(1) = 0.070031m）得1204.3N/m。
若实现者按字面把它当成「0.05N/m」直接用，k_c会小3.3e4倍，弱压缩项等于不存在。
建议把那句改成「无量纲比例，相对λ=1处的切线拉伸刚度」。

### 2.3 弱压缩项在放空球重力与地面接触下的量级：无反例

对照量：整只乳胶重`latexMass·g = 2.8e-3·9.80665 = 0.027459N`；
逐顶点重量round为2.86e-4N（96顶点）、treble为1.907e-4N（144顶点）。

- 不为零：k_c = 1658N/m（round）时，把整只球的重量全压在一条边上也只缩
  `0.027459/1658 = 1.66e-5m`，是l0 = 2.786e-3m的0.6%；按逐顶点量级只缩1.7e-7m。
  边长不会自由缩到0，3.2给出的理由成立。
- 不是硬壳：k_c只有λ=1处切线拉伸刚度（`(2/l0)·(D_std/λ_std)·T'(1) = 3.14e4N/m`）的5%，
  只有标准态拉伸刚度4.936e4N/m的3.4%。而且它只抵抗边长缩短，不抵抗弯折，
  折叠（弯曲模态）不受它约束，「可折叠」不受影响。

### 反例B2（需修订）：放空关键形态不是新模型的平衡态，弱压缩项在那里给出比自重大600倍的净力

资产事实（逐边核对round的91条腔膜边）：

- 标准关键形态：逐边λ全部精确等于4.354285714（最小值等于最大值）。
- 放空关键形态：逐边λ从0.2684到1.8302，中位数1.0082，43条λ<1、48条λ>1。

即`unstretchedEdgeLength`对应的是「标准形态除以λ_std」，不是放空关键形态。
于是在放空关键形态这个构型上，按3.2的两支：

```
压缩侧（43条边）：Σ|f| = Σ k_c·(l0 - l) = 16.85 N，单边最大 1.247 N
拉伸侧（48条边）：max dU/dl = 2·T(1.8302)·D_ref(1.8302) = 32.55 N
```

同一构型下n = 0，气体项在松弛支恒无力；λ_ref = 1使`T(λ_ref) = 0`，形态项刚度为0（见反例C3）。
所以放空球只剩一条「静息长度l0、抗压1658N/m、完全不抗弯」的闭链，
承受着比自重0.027459N大约600倍的净边力，而没有任何项把它保持在放空关键形态上。
它的平衡构型是逐边λ=1，也就是标准形状等比缩到1/λ_std的光滑轮廓，不是放空关键形态的皱缩剪影。

这一条直接落在第五节第7条「treble放空静态」与第六节S4上：报告里的「面积/A_defl、包围框、自交」
会量到一个和1.2.1build15完全不同的构型，且不是收敛失败造成的。
建议在U1的README里先用这两个数（16.85N与0.027459N）说明放空态的职责分配必须重新讨论，
不要用扫compressionFraction档位来掩盖。

## 三、3.3有限形态能量

### 3.1 kappa = 4F/L的量纲与来源：无反例

量纲：`F = 2·T(λ)·D_ref(λ)·ts·th`，[N/m]·[m] = [N]；L是目标弦长[m]；
`kappa = 4F/L`为[N/m]，与`0.5·kappa·(q-q*)²`中q[m]相配，能量为[J]。正确。

来源（张紧弦横向刚度，中间步骤）：张力为F、跨度为L的弦，中点横移q时两段各与弦成角
`sinθ ≈ 2q/L`，横向回复力为`2·F·sinθ = 4Fq/L`，故横向刚度为`4F/L`。
与现码一致：`SoftBalloon.swift:2685`的`addConstraint(f·(1/l1 + 1/l2), c, ...)`
在l1 = l2 = L/2时正是`4F/L`。round标准态的实际几何下（96边、跨度s的弦
`L_s = 2s·l·sin(θ_s)/θ_s`、`θ_s = 2πs/96`），4F/L比`F(1/l1+1/l2)`在s=16处高约15%，在s<=4处差1%以内。

### 反例C1（需修订）：kappa丢掉了legacy的perScale = 1/跨度数，起点就比发布基线硬5倍（round）/4倍（treble）

现码把每条矢高行乘`perScale = 1.0/Double(usedStrides.count)`
（`SoftBalloon.swift:2629`与`:2686`，迭代版在`:2431`与`:2469`同样处理），理由在`:2622-2624`写明是多重网格
粗网格修正，不是为了叠加刚度。3.3的`kappa_{i,s} = shapeStiffnessScale·4·F_i/L_{i,s}`没有这个因子。

`bendingStrides`（`SoftBalloon.swift:376-389`）按`minLoop = loopRanges.map(\.count).min()`定跨度表：
round只有一个96顶点环，得[16,8,4,2,1]，perScale = 1/5；
treble的孔环只有48顶点，minLoop = 48，得[8,4,2,1]，perScale = 1/4。
所以同一F与l下，新定义的矢高刚度是legacy的5倍（round）与4倍（treble）。

换算到可观测量。对光滑扰动w，跨度s的矢高`q_s ≈ -(1/2)·w''·(s·l)²`，
单条行的能量`0.5·kappa_s·q_s² = (F/4)·w''²·s³·l³`，按弧长归一得等效抗弯刚度

```
B = (F·l²/2)·Σ_s s³
round : Σ s³ = 4681，l = 0.011480 m，F = 2·T(λ_std)·D_std = 189.80 N
        B_new = 58.51 N·m²    B_legacy = B_new/5 = 11.70 N·m²
张力下的衰减长度 sqrt(B/F)： 0.5552 m（新） vs 0.2483 m（legacy）
round 标准态周长 1.1018 m，等效半径 R = 0.1754 m
```

也就是说新定义下形态能量的弯曲波长比整只气球的周长还长，凹陷会摊到半只球上。
按圆环模态估同一点载荷的凹陷深度（m>=2，`w(0) ∝ Σ_m 1/(m²(1+(ℓ/R)²m²))`）：

```
legacy（ℓ/R = 1.416）：Σ = 0.0372
新定义（ℓ/R = 3.166）：Σ = 0.00801
比值 4.64
```

即同样5N按压，legacy的20.09mm内陷在新定义下约变成4.3mm。
3.3又规定`shapeStiffnessScale`默认1、并明确「不要扫倍率」，所以这5倍偏置不应留给标定去吸收，
应当在定义里保留1/跨度数，或者在README里把「新kappa是legacy的5倍」写成已知偏置并在S1的A/B里先量它。

### 3.2 多跨度求和后单顶点等效横向刚度相对2F/l的倍数：无反例，数值如下

用真实跨度表与真实弦长（`L_s = 2s·l·sin(θ_s)/θ_s`）：

|形状|2F/l（N/m）|Σ_s kappa_s（N/m）|倍数|
|---|---:|---:|---:|
|round（跨度16,8,4,2,1）|33979|66650|1.9615|
|treble（跨度8,4,2,1）|25676|48422|1.8859|

若按理想直弦`L_s = 2s·l`，倍数就是`Σ_s 1/s`（round 1.9375、treble 1.8750），
实际弧形几何把粗跨度的弦缩短，倍数升到1.96与1.89。

### 反例C2（需修订）：4F/L与U_material已经提供的几何刚度是同一份张力，s=1那一行逐项重复

证明（中间步骤）。把顶点i相对两个邻点横移u，两条边各从l变成`sqrt(l²+u²) ≈ l + u²/(2l)`，
材料能量增量

```
ΔU = 2·(dU/dl)·u²/(2l) = (dU/dl)·u²/l
k_geom = 2·(dU/dl)/l ，而 dU/dl = 2·T·D_ref = F
k_geom = 2F/l
```

同一位移下s=1的矢高行给`kappa_1 = 4F/L_1`，`L_1 = |x_{i+1} - x_{i-1}| ≈ 2l`，即`kappa_1 = 2F/l`。
两者相等，不是近似相等。

所以3.3用「张紧弦横向刚度」给kappa定量级，等于把膜张力在同一个自由度上算了两遍：
s=1这一行完全重复U_material的几何刚度，粗跨度再在长波长上重复一次。
把5档跨度加完后，round在短波长上的横向刚度是物理值的`1 + 1.9615 = 2.96`倍。
这是「柔软」正向门的直接风险来源，也是不应再丢掉perScale的第二个理由（第一个是C1的5倍）。

说明边界：形态能量的目标q*是关键形态的矢高而不是0，所以它在物理上是形态记忆项而非张力项，
本条反对的是用「张紧弦横向刚度」给它定量级这一条来源论证，不是反对存在形态能量。

### 3.3 F用lambda_ref而非当前lambda对按压局部性的影响：无反例（方向正确），附量化

λ_ref是区域级标量、本子步冻结。好处可以量化：legacy的`press --quasi --grab 5`读数
max_lambda = 5.957，而`T(5.957) = 1.11e5N/m`、`T(λ_std) = 310.3N/m`，相差358倍。
若改用当前边λ，被拉得最狠那条边的F会跳358倍，凹坑边缘会变成近乎刚性的一圈，
正是决策80记录的「凹坑边缘常驻内应力并折叠成锯齿」那一类失效。所以用λ_ref是对的。

代价也要记：凹坑内侧的真实λ会掉到1以下（膜起皱、真实张力为0），但形态行仍按
F = 189.80N（round标准态）抵抗，即「皱掉的一段和绷紧的一段一样硬」。
这一条与反例C1叠加时最危险（刚度本身再乘5）。建议S1的输出里除了内陷深度，
额外报凹坑内逐边λ的分布（多少条λ<1、最小λ），用它区分「模型职责问题」与「刚度标定问题」。

### 反例C3（阻塞）：shapeFloor = 0.1在放空态完全无效，它想解决的问题原样存在

3.3写「下限shapeFloor默认0.1而不是0，理由是完全归零后放空球没有任何形态记忆」。
但shapeFloor只托底slack_i，而

```
F_i    = 2·T(λ_ref)·D_ref(λ_ref)·tensionScale·thicknessScale·slack_i
kappa  = shapeStiffnessScale·4·F_i/L
```

n = 0时3.3自己规定「松弛时A_ref = A_defl」，于是`λ_ref = sqrt(A_defl/A_defl) = 1`，
而`LatexLaw.tension`在`lambda <= 1.0`时直接`return 0.0`。
所以`T(λ_ref) = 0 ⇒ F_i = 0 ⇒ kappa = 0`，与slack_i是0还是0.1无关，shapeFloor被乘进了一个已经为0的量。

这不是边角状态：1.2节已经核对`toEmpty`把腔气量写成精确的0，第五节第7条与第六节S4正是这个状态。
结果是新路径在放空态同时失去两样东西：3.3的形态能量归零，而legacy常驻的
`projectShapeMatching`也被拿掉（`PhysicsSettings.softness`默认50，
`SoftnessMapping.shapeMatchingBeta(50) = 0.05 > 0`，`SoftBalloon.swift:1654-1665`每子步调用）。
放空treble的孔环与轮廓辨识度没有任何来源，这与反例B2是同一个洞的两面。

shapeFloor真正起作用的窗口很窄，只有`1.161%·n_std < n < 约8%·n_std`：
n = 0.02·n_std时slack原值0.0044、F = 0.052N，加floor后F = 1.180N；
n = 0.1·n_std时slack原值已到0.2135，floor不再生效。

可选修法方向（由Fable定，不是本复核的结论）：让shapeFloor托底整个F_i而不是只托slack_i，
即`F_i = max(shapeFloor·F_ref, 2·T(λ_ref)·D_ref·…)`，其中F_ref取一个与λ_ref无关的参考线张力；
或者把形态刚度的来源从T(λ_ref)换成在λ_ref = 1处不为零的量。任何一种都要连着反例B2一起定。

### 反例C4（需修订）：treble孔环把整只球的最粗跨度从16压到8，细部最多的形状反而在长波长上最软

`bendingStrides`用`loopRanges.map(\.count).min()`定上限，treble的孔环只有48顶点，
所以minLoop = 48，跨度表是[8,4,2,1]，连96顶点的外环也拿不到s = 16。按上面的B = (F·l²/2)·Σs³：

|形状|Σ s³|l（m）|F（N）|B（N·m²）|sqrt(B/F)（m）|外环周长（m）|比值|
|---|---:|---:|---:|---:|---:|---:|---:|
|round|4681|0.011480|189.80|58.51|0.5552|1.1018|0.504|
|treble|585|0.014740|189.29|12.03|0.2521|1.4150|0.178|

即treble的形态记忆在长波长上比round软2.83倍，而treble正是「孔环与细部必须可辨识」的那一个。
legacy因为perScale分母不同（1/5与1/4）把这个差收到2.5倍，3.3去掉perScale后会扩大到2.83倍。
这条不是要求本批改`bendingStrides`（那会动`SoftBalloon.swift`，不在U1的文件归属里），
而是要求在第五节第6条「treble标准态静置极小」的报告里把跨度表与Σs³一并写出来，
否则round与treble的RMS没法互相解释。

### 3.4 矢高目标取bendingGoal并乘bendingScale在treble孔环处的自洽性：无反例

σ = `bendingRegionScale`是区域级单一标量，对目标形状做整体等比缩放。整体缩放下矢高与弦长同比乘σ，
所以`(bendingGoal[i] - gm)·gn·sigma`与同一行里用到的`gl·sigma`是自洽的，这与是否有孔无关。

孔环没有例外，逐条核对过：

- `bendingRegionScale[ci] = sqrt(aT/|PolygonMath.signedArea(bendingGoal, region.vertexIDs)|)`
  用的是「外环减孔环」的净有向面积（treble的c0有142个vertexIDs，孔环按反向遍历进入）。
- `KeyframeSet.areaTables`存的也是同一口径的净面积：treble表的t[0] = 0.0038667、t[32] = 0.0730824、
  t[64] = 0.1261199，与三份关键形态在c0.vertexIDs上的净有向面积逐位相同（round同样）。
- 因此s_key由A_ref反查同一张表后，`|A(bendingGoal)|`恰好等于A_ref，σ恒等于1；
  只有A_ref落到表外时才偏离：A_defl = A_std/λ_std²比表首略小，
  treble得σ = 0.99844、round得σ = 0.99314。偏差0.2%到0.7%，不构成反例。
- 孔环的48条边与外环同属c0，`edgeOwner`给出的F_i相同（treble标准态孔环48条边的λ也精确等于4.354285714），
  κ只因孔环的L更短而更大，是应有的。

## 四、第四节接口契约（顺带核对，未发现量纲反例）

`Sources/BalloonCore/UnifiedRows.swift`的`UnifiedRow`语义与3.5一致：
energy行`value = u = dU/dq`、`curvature = k >= 0`、`jacobian = dq/dx`；
unilateral行`value = C(x)`、curvature为0。`diagonal(masses:)`返回`Σ (J_x²+J_y²)/m`，
正是`J·M^-1·Jᵀ`，与3.5的`deltaLambda = -(C(d) + a·lambda)/(J M^-1 Jᵀ + a)`分母口径一致。
`a = 柔度/h² = (1/k)/h²`，`lambda`的单位是广义力乘h²，接触反力读`lambda/h²`，与原理文件§五一致。
气体项取q = V时`k = nRT/V²`[J/m⁶]、`J = D·gradA`[m²/m] = [m]，`k·J·J`得[J/m²] = [N/m]，量纲自洽。

唯一与本复核相关的缺口已在反例A1里写明：energy行只给u与k，不给U本身，
而3.5的接受判据要`Phi(x)`的精确值，所以`UnifiedEnergyTerm.energy(_:)`必须返回与u/k同一支的能量值，
包括松弛支的那个常数。

## 五、结论

- 无反例（已核对并确认）：3.1的切换点一阶导连续、n=0无力、7117.4N/m线力的复算与消除、
  1.2%V_std门槛的量级、A_ref(n)与形态淡入的连续启动、GasNetwork在本批范围内不改气量；
  3.2的D两侧相消与`equilibriumArea`一致（且在A_std处精确相等）、k恒非负的符号论证、
  弱压缩项在重力与地面接触下的量级；3.3的4F/L量纲与张紧弦来源、多跨度倍数1.96与1.89、
  用λ_ref的方向、σ在treble孔环处的自洽性。
- 需修订：A1（松弛支常数未定义，Phi跳1516.6J）、B1（compressionFraction的单位标注）、
  B2（放空关键形态不是平衡态，净边力16.85N对自重0.027459N）、C1（丢掉perScale，硬5倍/4倍）、
  C2（4F/L与材料几何刚度2F/l逐项重复）、C4（treble跨度表被孔环压到8）。
- 阻塞：C3（shapeFloor在n=0完全无效，放空态形态记忆为零，与它写明的理由相反）。

本文件未提交。
