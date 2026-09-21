# 轨U1：能量项与求解核心（单球阶段，2026-09-19夜到2026-09-20）

## 范围与基线

按`docs/handoff/fable-single-ball-batch-2026-09-19.md`第五节实现四项能量与统一求解器，并按编排者转达的复核R1修订（A1、B1、B2、C1到C4、e1、e2、f2、f3、g4、g5、g6、h2）全部落地。

worktree从main提交`2849210`分出，分支`worktree-agent-aed456a7c59210e6d`。R1修订是在本轨开工后由编排者转达的，任务包正文在main上更新，本worktree未rebase；`UnifiedRows.swift`的改动因此相对`2849210`那一版。

机器：MacBook Air M5、16 GB、macOS 26.5.1（25F80）、arm64、Apple Swift 6.3.3。

不做：World接线、动态序列、双球、颈与结口、水。

## 命令

```bash
# debug（日常编译核对）
swift build --scratch-path .build-agent-u1
swift test --filter UnifiedEnergyTests --scratch-path .build-agent-u1

# release（静态场景必须用它：debug下单个静态用例要761 s，release 3.7 s，同一答案）
swift build -c release --build-tests -Xswiftc -enable-testing --scratch-path .build-agent-u1
swift test -c release -Xswiftc -enable-testing --filter UnifiedEnergyTests --scratch-path .build-agent-u1
swift test -c release -Xswiftc -enable-testing --filter UnifiedStaticTests --scratch-path .build-agent-u1
```

`-Xswiftc -enable-testing`是release下`@testable import`必需的；不加会报`module 'BalloonCore' was not compiled for testing`。

实测墙钟：`UnifiedEnergyTests`共6例0.34 s（release）；`UnifiedStaticTests`共4例，第4项56 s、第5项296 s、第6项15 s、第7项288 s。

## 静态场景的求解口径（实测得出，不是任务包规定）

### 不能用「一次大h」求静态

任务包第五节第4项写「大h或直接极小化」。实测大h不可用：内层每条能量行的柔度是`alpha = 1/(k·h²)`，与`J·M^-1·Jᵀ = |J|²/m`比较。round膜边`k ≈ 7e4 N/m`（量级估算：treble孔环边实测`k = 2.34e5 N/m`、`l0 = 5.9e-4 m`，按`k ∝ 1/l0`折算到round的`l0 ≈ 2.3e-3 m`）、顶点质量`≈3e-4 kg`，`h = 1 s`时`alpha/diag ≈ 2e-9`——**全部**行退化成硬约束，行与行之间按`k`加权的信息丢失，Gauss-Seidel在一组互不相容的硬行上不收敛。实测在round标准帧处，内层给出的方向在步长1e-9到1的全部取值上都使`Phi`上升（不是线搜索参数问题，是方向本身不是下降方向）。

改为**准静态松弛**：每步以上一步的位置为`x_n`、预测位置为`x_n + h²·M^-1·f_ext`，反复求子步；不动点处`x = x_n`，子步残差就是真实静态残差，§3.5的收敛门直接可用。取`h = 5e-4 s`（膜边`alpha/diag ≈ 8e-3`、形态行与气体行更软），每场景3000步。`h = 1e-4 s`跑8000步与`h = 5e-4 s`跑3000步给出同一收敛面积（0.4772%对0.4777%），互为佐证。

### 标准态场景钉住气嘴区顶点

§3的模型里喉道区不记气量（`moles == 0`），因此它既没有气体项，形态刚度按`bendingLineForce`口径也为0，材料项在`lambda_std ≈ 1.016`处只有0.09 N；而腔的膜张力在标准态是189.8 N。这股张力在颈根顶点（round的2与93）**终止时没有任何东西接住**，腔面积梯度又在这两点给出约7.7 N的向外推力。

实测不钉时：颈根边被拉到材料极限（`lambda → 5.7`、单边张力8.5e4 N），残差从第6轮外层起单调发散（691 → 8.5e4 N）。「颈与结口」是任务包§一明确不接的阶段，所以标准态场景用硬双向行把气嘴区6个顶点钉在起点，代替真实的结口刚体。放空场景`n = 0`、气体松弛、腔膜张力≈0，没有这个终止问题，因此不钉。

### `membraneDeadBand`取0而不是legacy的0.25

legacy的交界死区是「目标跨度长度的25%」。round颈根处跨度4、8的目标弦长12到32 mm，死区因此有12到32 mm，而膜边本身只有10 mm。新模型里除形态能量之外没有别的抗弯项，死区内的颈根顶点完全没有回复力；而资产标准帧在颈根本来就有折角（顶点3、6、88、92的材料净力81到124 N，决策72说明这个折角交渲染平滑）。实测保留0.25时颈根顶点直接跑出死区、边`lambda`冲到5.7、残差发散。死区的代码路径保留在`UnifiedShapeEnergy`里（它是legacy口径，U3可能还要用），场景里只把它关掉并记录。

## 第五节1到8项实测

### 1）四项能量的有限差分梯度（绿）

round与treble、标准态与放空态两组位置、`n_std`与`n = 0`两种气量、固定种子的2e-4 m随机扰动，中心差分步长1e-7 m，相对误差门1e-6。

|组合|gas|material|shape|grab|
|---|---:|---:|---:|---:|
|round/标准/n_std|1.14e-07|1.37e-09|5.02e-10|8.88e-10|
|round/标准/n=0|无力项|1.37e-09|5.62e-09|8.88e-10|
|round/放空/n_std|1.20e-08|3.26e-09|3.98e-09|2.48e-10|
|round/放空/n=0|无力项|3.26e-09|1.34e-09|2.28e-10|
|treble/标准/n_std|5.31e-08|8.22e-08|1.54e-09|3.37e-10|
|treble/标准/n=0|无力项|8.22e-08|8.22e-10|3.34e-10|
|treble/放空/n_std|1.45e-08|2.20e-07|1.38e-09|3.36e-10|
|treble/放空/n=0|无力项|2.20e-07|1.88e-08|3.27e-10|

全部小于1e-6，绿。步长1e-7是两头夹出来的：再大时treble孔环上最短的膜边（`l0 = 4.8e-4 m`、`k = 5.9e5 N/m`）的O(eps²·u'')截断误差压不下去（eps = 1e-6时单边差3.9e-4 N，实测随eps²缩放，确认是截断不是模型错）；再小时气体势能那个`p_env·V`量级的大常数偏置（约1.5e3 J）被双精度舍入吃掉。检查时`membraneDeadBand`取0：死区是分段线性的折点，中心差分跨过折点报的不是模型误差。

### 2）内力刚体不变量（绿）

净力与净转矩都按「除以同项全部分力绝对值之和（乘力臂）」归一。

|形状|项|净力相对|净转矩相对|力标度|
|---|---|---:|---:|---:|
|round|gas|1.05e-16|1.74e-17|1829.9 N|
|round|material|0|1.26e-18|44856 N|
|round|shape|1.02e-17|1.81e-17|24902 N|
|treble|gas|3.43e-17|1.59e-17|3829.7 N|
|treble|material|0|1.80e-18|67540 N|
|treble|shape|6.44e-18|1.77e-18|23043 N|

全部远小于1e-9，绿。矢高梯度取精确解析式（含弦转动那一项）才有这个结果；legacy投影里`(nrm, -0.5nrm, -0.5nrm)`那套只是平移不变，转动不变量不成立。

### 3）气体松紧切换（绿）

round腔，`n·R·T = 1.584105e+03 J`、`V_free = 1.563390e-02 m³`、切换面积`A_switch = 7.559082e-02 m²`。

|检查|实测|判据|
|---|---|---|
|0.9·A_switch处|绷紧，表压17348.253 Pa > 0，`u < 0`，`k = nRT/V_max²`一致到1e-9相对|绿|
|1.1·A_switch处|松弛，表压0，无行|绿|
|切换面(1 - 1e-9)|表压/p_env < 1e-6，一阶导连续|绿|
|`n = 0`|`U = 0`且有限，无行（不求log）|绿|

`energy()`按R1的A1改成单变量`V_g = min(V_free, V_max(A))`上的同一公式，松弛支自动是常数`nRT·(1 - log(V_free/V_ref))`（round约1.5e3 J）。

### 4）一维一致性（绿）

round，legacy `n_std`，跨度表[16, 8, 4, 2, 1]、Σs³ = 4681。

|量|实测|
|---|---|
|`A_std`|7.347397877e-02 m²|
|legacy `equilibriumArea`|7.347397877e-02 m²（与`A_std`比1.000000）|
|新模型一维`A_ref`|7.347397877e-02 m²，`lambda_ref = 4.354286`（`lambda_std = 4.354286`）|
|统一解收敛面积|7.382494257e-02 m²，与legacy比1.004777（偏差**0.4777%**）|
|残差|1.357e-02 N（静置门5.543e-07 N）|
|末步位移|1.39e-06 m，松弛3000步，拒因`lineSearchExhausted`|

判据「0.5%以内」→ **绿**，但只剩0.02个百分点余量。一维`A_ref`与legacy逐位相同（`V_max`与`D_ref`口径对齐，无需动n）。0.4777%的偏差来自二维：标准关键帧在均匀张力与均匀压力下本来就不是逐点平衡，形态能量要让出一点形变。

残差1.357e-02 N比静置门高4个数量级。自由顶点不平衡（不扣反力）最大者：v2 = 8.65e+01 N、v93 = 8.36e+01 N、v94 = 2.00e+01 N、v1 = 1.84e+01 N——**全部是被钉的气嘴区顶点**，也就是上面那条颈根张力终止。腔身自由顶点已经落到1e-2 N量级。

### 5）静态按压（内陷单调绿、卸载绿、局部性红）

round标准态，三指宽（0.06 m）受力面、`SurfaceForce`权重与自平衡口径。参考静态本身仍以约1.4e-6 m每步缓慢蠕变（子步解停在`lineSearchExhausted`），所以再跑同样3000步的**零载基线**做A/B，加载读数与基线比；两个读数都列出。零载基线3000步的最大顶点漂移2.3749 mm。

|载荷|内陷（扣漂移）|内陷（含漂移）|对侧位移（扣漂移）|占内陷|面积比|最大lambda|残差|
|---:|---:|---:|---:|---:|---:|---:|---:|
|5 N|0.652 mm|2.068 mm|0.291 mm|**44.6%**|0.99991|4.5136|1.322e-02 N|
|20 N|2.660 mm|4.076 mm|1.142 mm|**42.9%**|0.99964|4.5018|1.228e-02 N|

卸载：与零载基线的最大顶点偏差**0.6136 mm**（与参考静态比3.6656 mm）。

|正向判据|结果|
|---|---|
|内陷随力单调|0.652 → 2.660 mm，**绿**|
|对侧位移小于内陷10%|44.6%与42.9%，**红**|
|卸载回到起点1 mm内|0.614 mm，**绿**|

红的真因（实测加推算分开）：
- 实测：腔面积在20 N下只变0.036%，即气体几乎不可压；形变是**体积守恒下的整环椭圆化**，不是局部凹陷加均匀外鼓。
- 推算：若按均匀重分配，2.66 mm内陷×0.06 m受力面除以0.96 m周长只该给对侧0.17 mm；实测1.14 mm是它的6.7倍，说明长波长（round跨度16）那一档形态刚度不足以压住整环椭圆化模态。
- `kappa_{i,s} = shapeStiffnessScale·(1/5)·4·F_i/L_{i,s}`在`F_i = 189.8 N`、跨度16的目标弦长约0.33 m时只有约460 N/m。

按任务包§3.3的纪律不扫`shapeStiffnessScale`，反例记在这里。

### 6）treble标准态静置（孔环为空绿、形状辨识红）

跨度表[8, 4, 2, 1]、Σs³ = 585（round是[16, 8, 4, 2, 1]、Σs³ = 4681；长波长形态记忆treble比round弱得多，复核C4的口径在这里直接可见）。

|量|实测|
|---|---|
|与标准关键形态刚体对齐RMS|**11.1444 mm**（最大24.1709 mm）|
|偏差集中段|[0..143]峰24.17 mm（全环，不是局部）|
|孔环段RMS|8.2483 mm|
|腔面积|7.517173e-02 m²（`A_std`比1.02859）|
|最大lambda|**5.7661**（`lambda_lim = 5.8028`，已顶到材料极限）|
|孔环有向面积|-3.200202e-04 m²，起点-7.059349e-04 m²，**比0.4533**|
|落入孔环的外环顶点|0|
|残差|4.353e+03 N（门3.546e-07 N），拒因`lineSearchExhausted`|
|自由顶点不平衡最大者|v123 = 6.07e+03 N、v124 = 6.06e+03 N（孔环顶点）、v103 = 1.49e+02 N、v102 = 1.46e+02 N|

|正向判据|结果|
|---|---|
|孔环保持为空（绕数）|落入0个顶点、孔环有向面积仍为负（未翻转），**绿**|
|标准态形状可辨识|RMS 11.1 mm、孔缩到45%，**红**|

真因（实测加推算分开）：
- 实测：孔环面积收到起点的45.3%，孔环段RMS 8.25 mm，孔环上有边被拉到`lambda = 5.77`（材料极限行已激活），该边张力约6.1e3 N。
- 推算（量纲一致但未单独做数值实验）：2D里孔环的**气压与膜张力同向**。腔多边形正向经过孔环、孔贡献负面积，所以`gradA`在孔环顶点指向孔心；气体力`-u·D·gradA`也指向孔心，而孔环自身曲率中心就是孔心，膜张力同样指向孔心。二者都让孔收缩，没有任何项与它们反向。真实环形气球靠内表面的**子午向反号曲率**（鞍面）平衡，这在`V(A)`的净面积映射里完全没有表达。
- 形态能量顶不住的量级原因：矢高是曲率量，对环的**整体等比缩放几乎不敏感**。孔半径约0.010 m、48顶点、跨度1的矢高只有8.6e-5 m；孔缩10%时矢高只变8.6e-6 m，按`kappa ≈ 4.5e4 N/m`只给0.39 N回复力，而每个孔环顶点的向心载荷实测约27 N。

这是模型职责问题，不是刚度标定问题：孔环需要一个能抵抗**等比缩放**的项（legacy由硬面积约束加形状匹配的刚体拟合提供），矢高能量给不了。

### 7）treble放空静态（自交绿、面积绿、与关键形态的偏差按标定量列表）

`n = 0`（`GasNetwork.rampTotal(to: .empty)`在干气路径上把各腔目标摩尔数设为0，斜坡走完`mixtures[ci].totalMoles == 0`，同步到区域就是0），重力开（自重0.0275 N），地面半平面单向行逐顶点自建，起点为放空关键帧抬到离地1 mm。

|compressionFraction|shapeFloorFraction|面积/A_defl|包围框|最大lambda|自交|与放空关键形态RMS|最大|偏差集中段（>=3 mm）|残差|
|---:|---:|---:|---|---:|---|---:|---:|---|---:|
|0.05|0.010|1.0079|80.2×101.3 mm|1.001|否|4.684 mm|6.615 mm|[0..8]峰5.71 [30..51]峰5.27 [80..143]峰6.61|1.161e-02 N|
|0.05|0.003|1.0081|79.8×99.4 mm|1.001|否|3.275 mm|4.865 mm|[0..5]峰4.86 [32..48]峰3.92 [84..143]峰4.45|1.042e-02 N|
|0.01|0.010|0.9968|79.6×100.0 mm|1.001|否|3.676 mm|5.205 mm|[0..5]峰4.23 [32..48]峰4.26 [83..143]峰5.21|1.214e-03 N|
|0.01|0.003|0.9985|79.4×98.7 mm|1.001|否|2.771 mm|4.465 mm|[0..3]峰4.46 [35..45]峰3.41 [92..143]峰4.27|9.678e-04 N|

|正向判据|结果|
|---|---|
|不被压成薄带（面积/A_defl > 0.2）|0.997到1.008，**绿**|
|无真自交（`hasTrueSelfIntersection`口径）|四档全为否，**绿**|

读数说明：
- 两个标定量都是「越小越贴近放空关键形态」：`compressionFraction` 0.05 → 0.01把RMS从4.68降到3.68；`shapeFloorFraction` 0.010 → 0.003把RMS从4.68降到3.28；两个都取小的一档RMS 2.77 mm。
- 偏差始终集中在**孔环段（96到143，即打印里的[80..143]与[92..143]的后半）与颈根带（0到8、30到51）**，与复核B2指出的事实一致：放空关键形态逐边`lambda`不在1附近（极值在颈根带），它不是材料的平衡构型，材料项会把颈根带边推向`l0`。
- 最大`lambda`只有1.001，即放空态确实没有任何边被拉伸，形状由弱压缩项与`F_floor`维持。
- 残差1e-3到1.2e-2 N，静置门3.44e-09 N（treble放空顶点质量更小，门也更严）。四档都停在`lineSearchExhausted`或`maxOuterReached`。

### 8）求解器单元（绿）

|例|独立expected|实测|
|---|---|---|
|干气活塞|`x = 0.303601709121946 m`|`x = 0.303601709120813 m`，残差9.434e-11 N，外层3轮，收敛|
|干气活塞压墙|`x = 0.36 m`、反力`4.66666666666667 N`|`x = 0.360000000000000 m`、反力`4.66666666666666 N`、间隙0、残差0、互补0，外层2轮，收敛|
|压墙从不可行起点`x = 0.30`（复核e1的停滞反例）|同上|`x = 0.360000000000000 m`、违约0、残差0，外层2轮，目标折半0次，收敛|

第三例是新加的：R1指出「Phi不增且违约不增」在可行域外必然停滞。改成l1精确罚merit加Armijo后，从不可行起点也直接收到同一个解，且前两例的答案一位不变。

## 复核R1各条的落地与实测后果

|条目|落地|实测后果|
|---|---|---|
|A1 松弛常数|`energy()`按`V_g = min(V_free, V_max)`单公式返回，松弛支含`nRT·(1 - log(V_free/V_ref))`|round约1.5e3 J。未含它时线搜索在切换面看到阶跃（本轨最初的实现分支写法等价，改成单公式后数值一致）|
|B1 量纲|`compressionFraction`按无量纲比例，`T'(1)`取`LatexLaw.initialTensionSlope`|`k_c`在round膜边上约1963 N/m（0.05档）|
|B2 放空关键形态非平衡|第7项报告与放空关键形态的RMS与偏差集中段|RMS 2.77到4.68 mm，偏差集中在孔环段与颈根带，见上表|
|C1 perScale|`kappa`乘`1/N_strides`（round 5、treble 4）|不带它时起点刚度是发布基线的5倍/4倍；带上后第5项的对侧位移占比42.9%到44.6%（红）|
|C2 s=1与材料几何刚度重叠|只记录不改|未单独量化，属推测部分|
|C3 形态下限改`F_floor`|`F_i = max(F_tension_i, F_floor_i)`，`F_floor`与`lambda_ref`无关|`n = 0`时`T(lambda_ref = 1) = 0`，原托底slack确实完全无效；改后放空态才有形态记忆，第7项RMS随`shapeFloorFraction`单调变化（0.010→0.003使RMS降1.4 mm）|
|C4 跨度表|每个静态场景打印跨度表与Σs³|round [16,8,4,2,1] Σs³=4681；treble [8,4,2,1] Σs³=585|
|e1 merit加Armijo|`M = Phi + mu·Σ max(0, -C)`，`mu = 2·max|lambda|/h² + 1 N`，Armijo c = 1e-4|新增的第8项第三例从不可行起点收敛；**方向导数必须含惯性项**，只算能量项时活塞例在残差2.5e-4 N处就判`lineSearchExhausted`（本机实测，已修）|
|e2 逐环符号与孔环事实|`UnifiedLoopFeasibility.maxStep`逐`loopRanges`检查符号；注释改为「正向经过孔环、孔环按构造存为顺时针」|第6项孔环有向面积全程为负（未翻转）|
|f2/f3 收敛门|`UnifiedSolveTolerances.restingForceGate` / `transientForceGate`|round标准态门5.543e-07 N、treble放空门3.440e-09 N；**四个静态场景全部没过门**，实际停在1e-3到4.4e3 N|
|g4 报告字段|`UnifiedSolveReport`加`objectiveBacktracks`与`UnifiedSolveRejection`（lineSearchExhausted / maxOuterReached / nonFiniteState / invalidProblem）|静态场景的拒因全部是前两者|
|g5 闭包划分|`UnifiedSubstepProblem.hardViolation`；`UnifiedEnergyTerm.unilateralViolation`（材料极限由`UnifiedMaterialEnergy`实现）|merit里两处单向行都算进去|
|g6 `A_ref`不外泄|`UnifiedShapeEnergy`自持`A_ref`，调`prepareBending`前后备份并恢复`region.targetArea`|见下面「不改`SoftBalloon.swift`带来的副作用」|
|h2 `prepareBending`每子步一次|在`UnifiedShapeEnergy.init`里调用一次，快照`bendingGoal`、`bendingScale`与本子步刚度；`appendRows`只重算矢高与Jacobian|准静态松弛里每次`relax`只构造一次能量项，3000个子步共用同一份目标（静态场景本来就该冻结）|

## 不改`SoftBalloon.swift`带来的副作用（交编排者裁决）

`prepareBending`只认`region.targetArea`，没有别的入口传入本子步参考面积。因为本批不改`SoftBalloon.swift`，`UnifiedShapeEnergy.init`只能「写入`A_ref` → 调用`prepareBending` → 立即还原原值」。`targetArea`同时被`Region.shapeParameter`、参考试验与balloonc读取，unified路径下没有别处再写它，所以还原之后对外不可见；但这是一次**对共享可变状态的临时写入**，多线程同时构造同一只气球的能量项会互相污染。

接续时最小改动（U3或颈阶段任选其一）：
- 给`prepareBending`加一个`targetAreas: [Double]?`参数（默认nil走原路径），unified分支传本子步的`A_ref`；或
- 抽出`prepareBending`里「按目标面积取关键帧目标与sigma」那一段成独立函数，参数化目标面积。

## 接续点（含U3接通时的接口事项）

1. **接口签名**（已按第四节实现，U3直接用）：
   - `protocol UnifiedEnergyTerm { energy(_:); appendRows(_:into:); unilateralViolation(_:) }`，最后一项有默认实现返回0，只有`UnifiedMaterialEnergy`覆写。
   - `UnifiedSubstepProblem(start:predicted:masses:dt:terms:hardRows:hardViolation:maxFeasibleStep:)`，`maxFeasibleStep`的参数是`(from:to:)`两端点，不是`(x, d)`。
   - `UnifiedSolver.solve(_:tolerances:) -> (positions, report)`。
   - `UnifiedLoopFeasibility.maxStep(_:from:to:minimumFraction:halvings:)`给出逐环符号的alpha上限，U2的`UnifiedContactRows.maxFeasibleStep`接上CCD后应与它取min。
   - 能量项也会发`.unilateral`行（材料极限，`tag == .materialLimit`）。U2统计违约与反力时不能只看自己的`hardRows`。
   - `UnifiedRows.swift`本轨改了两处：新增`UnifiedSolveRejection`枚举、`UnifiedSolveReport`新增`objectiveBacktracks`与`rejection`。U2不动该文件，合并时取本轨版本即可（纯新增，无删改）。
2. **颈与结口是本批的第一阻塞点**。标准态场景必须钉住气嘴区6个顶点才能测，否则颈根边被拉到材料极限并发散。U3接通World后，`projectKnot`仍在产品路径上，但unified分支若跳过它，同一发散会出现在动态序列里。最小接续：给喉道区一个撑开项（按相邻腔参考表压反推目标面积的能量行，口径与`Region.lambda(atPressure:)`一致），或把结口按决策口径做成刚体部件。本轨已经把喉道的**形态目标**按这个口径接上（否则关键形态在交界处跳一整个形态，实测使顶点3的残差涨到1e4 N量级），但没有给它任何撑开的力。
3. **孔环（treble、donut）没有抵抗等比缩放的项**。第6项实测孔缩到45%、RMS 11.1 mm、孔环边顶到材料极限。矢高能量对整环等比缩放几乎不敏感（数字见上）。这是模型职责，不是标定：需要一个孔环专属的项（例如把孔环面积单独作为一条有限刚度行，或让`V_max`对孔面积单独计价），或在多腔共同深度阶段一并设计。donut未测，量级上比treble更严重（孔更大）。
4. **长波长形态刚度不足**。第5项实测局部按压产生整环椭圆化，对侧位移占内陷42.9%到44.6%。按任务包纪律未扫`shapeStiffnessScale`。这与第3点很可能是同一个根：矢高能量在长波长上的刚度随跨度弦长线性衰减（`4F/L`），而需要抵抗的整体模态载荷不随跨度衰减。
5. **收敛门全部没过**。四个静态场景的残差停在1e-3到4.4e3 N，静置门是5.5e-7（round）与3.4e-9 N（treble放空）。拒因是`lineSearchExhausted`或`maxOuterReached`。已知可查的方向：内层Gauss-Seidel在300次扫掠后仍未解完冻结二次问题（膜边`alpha/diag ≈ 8e-3`，接近硬约束）。U3接通后若动态场景也停在这个量级，先查内层求解质量（例如把已有的`BandedCholesky`做预条件），不要先动模型。
6. **未做**：`shapeStiffnessScale`的任何扫描、动态序列、抓取的真实场景（`UnifiedGrabEnergy`只过了梯度检查，没有真实资产上的拖动读数）、多腔共同深度、水。

## 实测与推测的分界

**实测**（本机、本分支、上述命令跑出来的）：第1、2、3、4、5、6、7、8项的全部数字；大h不可用的三个步长探针；不钉气嘴时的发散数字（691 → 8.5e4 N、`lambda → 5.7`）；死区0.25时的发散；A/B基线漂移2.37 mm；两种`h`给出同一收敛面积。

**推测**（量纲一致、与代码事实相符，但没有单独做数值实验）：孔环收缩的机理解释（气压与膜张力同向、3D鞍面在2D里缺失）；第5项对侧位移的「整环椭圆化」归因中「若均匀重分配只该给0.17 mm」这一步是解析估算；第3点与第4点同源的判断；复核C2记录的「s=1与材料几何刚度重叠」未量化。
