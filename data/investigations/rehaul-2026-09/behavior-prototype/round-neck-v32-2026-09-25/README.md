# round颈部v3.2：腰作为颈管到球身的过渡（Q74补充1至4）

任务标识`RN32-2026-09-25`，2026-09-25，Claude Opus 5.5，worktree分支`claude/v2-round-neck3-2026-09-25`，基点v3.1`d05376f`，复用了被停首轮的WIP`614bcd1`里的分区曲率门与网格边缘留白，宽度空间端头已删除。依据：Q72、Q74与「Q74补充」1至4（主仓库`docs/requirements-open-questions.md`）、编排者裁决25（(1)(4)(5)保留，(2)(3)作废）、v3.1独立核查I1至I6（`v31-independent-check.md`）。只写本目录，`Kernel.swift`、`World.swift`、`Sources`、`Tests`、`Resources`与`round-neck-v31-2026-09-25/`都没有改。视频与截图是关键帧插值的**运动学示意**，用产品`BalloonRenderer`离屏渲染，不是物理。

## 0 结论摘要

- **腰的新定义已按原意做到，没有退回方案C**。腰不是固定的一组行，也没有自己的极限形状。任何时刻，颈管顶（u_J，第22行）以上各行的半宽都等于`cmax_σ(球身当前半宽, 颈管当前半宽)`，一直算到球身半宽超过颈管半宽加σ的那一行为止。其中cmax是C1的平滑最大，σ随颈管超前球身的量缩放（第1.1节）。放气、标准、极限三态都与关键帧一致，终态和极限关键帧的偏差为0.007到0.02 mm。
- **很软档停住时**（t=0.45）：整体是一根宽7.2 cm的长条形气球，末端接着几乎未充气的球身（总高27.8 cm）。从颈管到球身赤道，半宽单调不减：收腰量7e-8倍颈管半宽，没有局部极大。球身最下部被抬到与颈管相接，鼓起量如下：
  - 过渡段顶以上第48到59行被抬高1%以上，影响高度4.8 cm（距结口15.7到20.5 cm）；
  - 过渡段顶半宽从1.54 cm变为3.61 cm，×2.34；
  - 过渡段顶到腰顶（第48到62行）的面积×1.25，过渡段顶以上整个球身面积从80 cm²变为95 cm²，×1.19；
  - 赤道半宽4.70 cm不变。
  
  见`figures/parked-zoom.png`与`results/parked-waist.json`。之后球身充气，腰随之张开成肩部。
- **默认档与调低档**：用同一套腰的构造，但颈管从不超前于球身（E≤0，σ=0，取普通最大值），所以构造是恒等的。逐帧改动为0，与v3.1的轮廓差2e-13 mm，因此不另出前后对比图。
- **很软档两个变体都做了**。c-i：停住后球身整体鼓，没有豁免区，交界处无收窄、无台阶。c-ii：球身自下而上鼓，每行沿自己的均匀路径推进，进度沿高度按指数平滑变化，球身里看不出前沿；最宽处以上全程逐顶点外凸（最小4.2°），顶端圆润。
- **四条时间线的全部门都过**（852帧）。v3.1的门都保留，转角门换成分区曲率半径门，新增外凸门、停住腰门、停住后无腰门、「看不出前沿」门，身体门改为「颈管到极限前球身只微鼓」。16条故障红控与v3.1、v3两个实现红控全部变红，其中包括v3.1 c-ii的9.60 s、第50行折角、停住鼓包、c-i停住后的收窄，以及v3的F7。
- **网格**：307个近零面积母三角是逐行网格在颈部的细三角（中位0.82 mm²，全部正向），不是退化。把各行最外侧内部点离轮廓留白6 mm（标准态）后，小三角降到54个，产品渲染日志从182降到6（与v3资产相同，都在结口耳三角）。放大渲染没有暗色薄片（第6节）。
- **要需求方选的**：c-i还是c-ii；收口用主方案74°（全过）、80°更圆备选（按主方案允许量有4项未过，只作静态对比）还是v3；以及停住时球身下部这样鼓起是否接受（第8节）。

## 1 v3.1到v3.2的改动

### 1.1 腰的构造（`model_v32.Model.waist`、`c_target`）

- `cmax_σ(a,b) = max(a,b) + (σ−|a−b|)²/(4σ)`（|a−b|<σ时；否则取max）。它是C1的，对两个参数都单调。所以只要球身半宽沿高度不减，腰的剖面从颈管到最宽处就不会出现局部极小。
- 构造只作用于第23行起、到球身半宽≥W_tube+σ的第一行为止。这以上（包括穹顶上半宽小于颈管的行）不动，所以球身顶部不会被抬宽。
- 符号：E=W_tube−w_body,22，是颈管超前球身的量；σ=min(0.35·E, 0.85·(球身最大半宽−W_tube))。E≤0时σ=0，构造是恒等的。很软档停住时σ=0.93 cm。之后球身追上，E→0，q=1时正好得到极限关键帧。σ的下限由曲率门决定：σ=0的红控`sharp_waist`，曲率比只有0.21。
- 很软档的已鼓侧（`c_target`）：结块、收口、颈管在极限；颈管顶以上是颈管极限半宽W_T=3.61 cm与球身当前状态之间的腰；每行都不超过自己的极限半宽，逐行反解p。过渡段（第22到48行）在很软档里只鼓到颈管宽，不再先鼓到自己极限态的flare（v3.1的鼓包与台阶就是从这里来的，Q74补充2）。
- 前沿：从结口外出发，经收口、颈管、腰推进。停住位置满足腰的最高改动行上F≥0.999，所以停住时的形状就是腰构造本身，不是前沿S形与它的乘积。颈管里的前沿与v3.1相同，看得见。

### 1.2 很软档球身阶段

- c-i：前沿停住，球身q从0.04线性升到1。腰随球身张开：腰顶从第62行移回第22行。
- c-ii：颈管顶以上每行取q_k=0.04+0.96·Ψ，Ψ=1−(1−r)^(1+1.6(1−η_k))。r是球身阶段的进度；η_k是放气态高度比例，颈管顶为0，顶极为1。对r单调，对η是指数形状，所以没有局部前沿。r=1时各行都到1。v3.1那种沿球身推进的球身前沿（`body front`）、封顶和追赶全部删除。
- 删除的v3.1与WIP内容：`capped`、`CAP_*`、`END_*`、`end_target`（宽度空间端头）、`ELL_CII_*`、c-ii的前沿长度表。

### 1.3 门（`run_v32.passed`、`model_v32.check`）

- **curvature（代替turning）**：R_i=(|e_{i−1}|+|e_i|)/2/θ_i≥c_区·w_i。w_i是该顶点所在行的当前半宽，穹顶取穹顶最大半宽。c：颈管、过渡段、球身、穹顶取0.5（这些区关键帧最小比依次为7.16、1.15、1.27、0.93）；结块取0.31、收口取0.56（都是0.9×各区关键帧最小值）。(a)(b)颈管前沿（8.5°到8.8°）的比为1.11到1.20（门0.5），能过。
- **convex（新）**：球身最宽行以上两侧所有顶点加顶极，转向都为外凸，容差0.02°。
- **noFront（新，「看不出前沿」的判据）**：在腰顶以上到第78行的球身行上，令f_k=(w_k−w_D)/(w_M−w_D)（剪影进度），要求G=max|Δf/Δh|×当前球身直径≤1.0；很软档的micro与颈管前沿阶段不计。标定：v3.2 c-ii最大0.40；v3.1 c-ii在t=0.64时1.09、9.60 s时1.39；陡梯度红控（指数×4）1.64；v3.1 c-i停住后收窄2.18。截图验证见`videos/stills/still-t0.55.png`到`still-t0.85.png`的右栏。
- **parkedWaist（新）**：很软档第一个停住帧，从颈管顶到赤道，半宽无局部极小（容差2e-3倍颈管半宽），且没有超过1.05倍颈管半宽的内部局部极大。
- **noWaistAfterPark（新）**：停住后每一帧同样检查，但只量到最宽行（c-ii的柠檬形最宽处可能在赤道以下）。
- **reversal**：只有移动中的前沿豁免，停住后不设豁免区。
- **bodyBeforeTube（代替bodyBeforeBand）**：颈管（第19到22行）任一行p<0.99时，赤道行p≤0.05。腰已没有自己的极限态，所以不再以过渡段到极限为界；球身下部被腰抬起的量单独报告（第0节）。
- 保留：simple、orient、edgesD（1到λ_max）、edgesTime、triArea、triStretch（其余≥1，放气到标准路径上容差3e-3；颈管≥0.98；收口区≥0.6）、progress、frontLength（0.5到1）、frontThroughBand、endAtMax。parkedNarrowingFades并入reversal（无豁免），parkedFade只作读数。

### 1.4 网格与其余

- `build_asset_v32.BOUNDARY_MARGIN=0.006`：各行最外侧内部点在标准态下离轮廓至少6 mm，每行保持奇数个点、正中一个在轴上（F8）。结果：1320个三角，578个内部点（v3.1为1620个与728个）。关键帧与v3.1逐点相同。
- README措辞：v3.1的「每个三角只跨一行」改为「结块外每个三角只跨一行」（结口处(164,165,163)、(165,0,163)、(0,1,163)跨0到2行，I5）。

## 2 门读数（852帧，`results/kinematic-checks.json`）

|门|(a)默认|(b)调低|(c-i)|(c-ii)|
|---|---|---|---|---|
|不自交、三角同向|过|过|过|过|
|曲率 min R/(c·w)（门≥1）|1.11（收口第7顶点，标准态）|1.11|1.10（过渡段第36顶点，t=0.09）|1.10|
|各区最小比 结块/收口/颈管/过渡段/球身/穹顶|0.35/0.62/1.20/0.87/1.27/0.93|0.35/0.62/1.11/0.87/1.27/0.93|0.35/0.62/2.20/0.55/0.78/0.93|0.35/0.62/2.20/0.55/0.84/0.93|
|最宽处以上外凸（门≥−0.02°）|4.53°|4.53°|4.53°|4.22°|
|noFront G（门≤1）|0.76（第48行，(a)前沿在过渡段顶）|0.29|0.00|0.40|
|反折 球身/收口（门2.01°/2.76°）|1.70°/0.76°|1.70°/0.76°|0.27°/0.76°（停住后无豁免）|0.27°/0.76°|
|外环边对放气（门1到5.806）|1.000到5.728|1.000到5.728|1.000到5.723|1.000到5.722|
|外环边逐帧最小比|1.000|1.000|1.000|1.000|
|三角√面积比最大（门≤5.806）|5.724|5.724|5.721|5.720|
|三角最小主拉伸 其余/颈管/收口区|0.9998/1.000/0.748|0.9998/1.000/0.748|1.000/1.000/0.748|1.000/1.000/0.748|
|进度单调|过|过|过|过|
|前沿长÷鼓起直径（门0.5到1）|0.76到0.90|0.71到0.95|0.74到0.97|0.74到0.97|
|前沿穿过过渡段|过|过|—|—|
|颈管到极限前赤道p（门≤0.05）|—|—|0.034|0.034|
|停住时 收腰/鼓包|—|—|7e-8/无|7e-8/无|
|停住后 最大收腰/鼓包|—|—|0/无|0/无|
|终态偏差（门0.1 mm）|0.02 mm|0.02 mm|0.007 mm|0.008 mm|
|腰构造的逐帧改动|0|0|—|—|

逐顶点转角仍作读数：最大21.34°，出现在结口折角，四档都一样。三角0.9978（v3.1放气到标准路径上那个）换网格后变为0.9998，不再用到容差。时空图`figures/curvature-map.png`。

## 3 红控（`results/red-controls.json`，每条300帧四档）

|红控|故障|目标门|结果|
|---|---|---|---|
|neg_lateral|三行半宽符号错|simple、orient|四档红|
|linear_front|锥形前沿|curvature|四档红|
|closing_v3|v3极限收口|reversal、curvature|四档红|
|overshoot|已鼓态比极限宽5%|edgesD、triArea|四档红|
|no_ratchet|去掉边长棘轮|edgesTime|四档红|
|undershoot|S形脚部下探|edgesD、progress|四档红|
|no_axial_front|去掉子午前沿|triStretch|四档红|
|mesh_v3|v3内部网格|triStretch|c-i、c-ii红|
|nonmonotone|控制量倒退|progress|四档红|
|short_front|前沿长×0.3|frontLength|四档红|
|start_in_tube|(a)(b)前沿起点在颈管|frontThroughBand|(a)(b)红|
|body_creeps|颈管充盈时球身爬到0.13|bodyBeforeTube|c-i、c-ii红|
|no_waist|很软档已鼓侧用v3.1做法（过渡段先到极限flare，无腰构造）|parkedWaist、noWaistAfterPark|c-i、c-ii红（鼓包1.82倍颈管半宽）|
|sharp_waist|腰σ=0（普通最大值，交界折角）|curvature|c-i、c-ii红（0.21）|
|no_fade|c-i停住后腰各行冻结|endAtMax|c-i红|
|steep_cii|c-ii指数×4（陡梯度）|noFront|c-ii红（G 1.64）|
|**v3.1实现**|`model_v31.py`四档时间线过v3.2门|见下|c-i、c-ii红，(a)(b)全过|
|**v3实现**|`kinematic_v3.py`|见下|三档红|

v3.1各时刻的读数：

|时刻|曲率|外凸|G|其它|
|---|---|---|---|---|
|c-ii 9.60 s（t=0.75）|0.36（顶极第83顶点）|−2.2°|1.39|—|
|c-ii t=0.64|0.43（顶极）|−1.1°|1.09|—|
|c t≈0.385，第50行折角|0.93（第50行）|−6.4°|1.90|—|
|停住鼓包（t=0.45）|—|—|—|到赤道的内部极大2.27倍颈管半宽（第52行）→parkedWaist红|
|c-i停住后收窄（t=0.615）|—|—|2.18|无豁免的球身反折23.6°（门2.01°）→reversal红|

v3的F7：t=0.138，第147顶点（收口与前沿交界）转角22.4°，比0.358，除以c=0.5得0.72<1，红。v3另有reversal、edgesTime、frontLength、frontThroughBand（(a)(b)），以及triArea、triStretch、bodyBeforeTube（(c)）。

每条门都有红控。外凸门由v3.1 c-i、c-ii和no_waist变红；noFront门由steep_cii与v3.1变红；parkedWaist、noWaistAfterPark门由no_waist与v3.1变红。

## 4 收口

- 主方案沿用v3.1的74°单调穹顶，门全过。
- 80°更圆备选按主方案的允许量重判（`results/kinematic-checks-round.json`，601帧，`--allow-main`），未过的项：
  - (a)：curvature 0.77、reversal 2.25°（门2.01°，来自备选自身关键帧第25行的小凸起，I4）、颈管三角0.866、frontLength 0.37；
  - (b)：curvature 0.90、reversal、frontLength 0.49；
  - c-i、c-ii：reversal。
  
  按裁决25(5)只作静态对比图，不作时间线候选。
- 对比图：`figures/closing-comparison.png`（主方案、更圆备选、v3、v2）。

## 5 SSF认证C1至C12（`scripts/ssf_cert_v32.py`，`results/ssf-cert.json`）

用v3认证器（`round-neck-v3-2026-09-25/scripts/ssf_certifier_rn3.py`，generator模式，v3 sidecar）。v3资产全过，v3.1与v3.2失败的项相同：

- 过：C1至C7、C9至C11（C2为正）；C12的lambdaMax、waist、flare、visibility、noBump、neckTaper、deflatedUniformNeck、c1、chainJump、body269。
- C8：netRatio_M比设计偏1.86%。原因是极限态整体×0.99（v3.1留的1%余量）并重做了收口。
- C12 closingShapeOK：v3门要求v3的收口律，即内凹小脚加一个凸肩、峰值≤65°。v3.1与v3.2的收口是从74°起单调下降的穹顶（F6的修正），按定义不合这条门。
- C12 kinkOK、knotOK、turnOK：v3门要求结块在极限态是标准态的相似形（转角变化≤1°）。穹顶从结口腰部起坡，变化38°，是设计改动。
- C12 neckUniformOK：极限颈部区长度鼓起eL 2.53，v3设计值3.31。原因是穹顶加0.99缩放。
- C12 classOK：颈部三角类加权拉伸比λ_ref低10.0%（容差10%），收口类更低。
- C12 onlyStretchOK：标准到极限有2个收口三角压缩到0.717（v3.1为6个）。对放气态它们≥0.748，在本轮收口区≥0.6的规则之内。
- C12 renderFlipOK：认证器的复刻计数为7个残余（2个非结口），v3.1为182。产品渲染器实际打印6。

这些未过项都来自v3生成器的收口设计。产品化需要按v3.2收口律（穹顶、0.99余量、收口区聚拢乳胶≥0.6）重写认证器的收口相关门。逐帧的λ、只拉伸、朝向，由第2节的运动学门覆盖。

## 6 近零面积母三角、渲染日志与放大渲染

- **来源**：v3.1标准态的307个「近零面积」母三角，面积小于标准态包围盒的1e-5（1.33 mm²）。它们全部位于距结口3.9 cm以内的颈部与过渡段，是逐行网格的细三角：中位0.82 mm²，最小0.61 mm²，全部正向，不是退化。
  - 渲染器`BalloonRenderMesh.build`只在参考形态（标准态）下，对含边界边的三角判「翻转」：子三角叉积≤1.33 mm²（即面积≤0.66 mm²）就计数。v3.1网格最外侧内部点只离轮廓1/(n+1)行宽，边界三角很薄，所以记182个。
  - 按符号判（ε=0）时，v3、v3.1、v3.2都是0个真翻转。
- **消除**：把最外侧内部点离轮廓留白6 mm（标准态）后：
  - 小母三角从307降到54；
  - 认证器复刻计数（细分级1/2）从36/182降到1/7；
  - 产品日志从182降到6，与v3资产相同，都是结口耳三角（产品各形状本来就有的那类，见渲染器注释）。
  
  扫描过的留白：0、2、3、4、6、10 mm，对应残余182、177、165、110、7、7。门的变化只有三角最小主拉伸从0.9978升到0.9998。
- **放大渲染**（`figures/neck-zoom-render.png`，产品`BalloonRenderer`离屏，细分级2）：看了v3.1与v3.2的放气、标准、极限态，以及很软档停住、默认档前沿在颈管这几个时刻，颈部都没有暗色薄片。两套网格都有极淡的法向明暗条纹（极限颈管为纵向，标准态为横向），程度相同，与F8图里v3.1的残余一致。
- **产品里会不会每次都打日志**：会。`BalloonRenderer.register(asset:)`每注册一次资产就调用一次`BalloonRenderMesh.build`，时机是启动时、`registerMesh`时和改细分级时；`balloonc`的KnotReport也会调用。不是每帧打。
  - 用v3.1网格时每次打「182个」；用v3.2网格时每次打「6个」，与v3资产相同。
  - 渲染器注释说七个形状实测为0，但round的v3资产已经是6。要彻底不打，需要在产品侧把判定门限改为相对母三角面积，或跳过结口耳三角（属`Sources`，本轮未改）。

## 7 给P3-D2b的实现含义

1. **腰是构造，不是区域**。局部充盈里过渡段（第22到48行）不应有自己的开启阈值与极限目标。它的目标半宽是`cmax_σ(球身侧当前宽, 颈管当前宽)`，σ=min(0.35E, 0.85(球身最大半宽−颈管宽))，E是颈管超前球身的量。E≤0时就是普通最大值，默认、调低两档的行为因此不变。
2. **很软档**：颈管按长条形气球的前沿充到极限，经过腰；这时过渡段只到颈管宽，球身最下部被抬到颈管宽（约4.8 cm高、过渡段顶宽×2.34）。之后球身充气，腰随之张开。对应局部充盈：颈管区到极限后，气先进入由颈管宽下限约束的「腰带」，再进入球身。腰带没有单独的极限，上限就是各行的极限宽。
3. **c-ii（若选）**：球身按行的q_k自下而上，梯度要平缓，按本轮判据G≤1（剪影进度每个球身直径的变化≤1）。不能是沿球身推进的前沿。
4. **门**：P3-D2b应复用分区曲率半径门（c=0.5，结块、收口0.9×关键帧最小）、最宽处以上外凸门、停住与停住后的收腰/鼓包门、G门，以及停住后不设豁免区的反折门；棘轮、子午轴向前沿和λ门照旧。
5. **网格**：逐行梯形网格，最外侧内部点留白6 mm（标准态），每行奇数点、轴上一点（F8）；结块外每个三角只跨一行。
6. **时序**：(a)(b)与v3.1相同。(c)：颈管充盈期间球身q≤0.04（赤道p≤0.034），t=0.45停住。

## 8 需要需求方选择或确认

1. **很软档球身阶段**：c-i（整体鼓；腰随球身张开，交界全程无收窄、无台阶）还是c-ii（自下而上，中途呈略带柠檬形的圆顶，最宽处以上外凸，看不出前沿）。视频右两栏，截图t=0.55到0.85。
2. **收口**：74°主方案（门全过）、80°更圆备选（只作静态对比）还是v3。
3. **停住时的形状**：颈管极限宽的长条形气球，末端接未充气球身；球身最下部4.8 cm被抬到颈管宽（过渡段顶宽×2.34，球身面积×1.19）。这是「刚好与颈管平滑相接」所需的最小抬高：抬到颈管宽为止，平滑尺度σ=0.93 cm是曲率门所需的量级（σ=0时曲率比0.21）。是否接受这个鼓起量。
4. c-i中段（t≈0.55到0.65）颈管直段接入球身处是一个较紧的内凹圆角，曲率比≥1.1，过门。请目检是否需要更缓。更缓就要加大σ，代价是球身下部抬高区更长。

## 9 限制

- 运动学规格，不是物理。棘轮依赖时间线顺序，任意时刻的状态都从头推进。
- 关键帧与v3.1逐点相同。三态叠放与尺寸见`round-neck-v31-2026-09-25/figures/v31-vs-v3-vs-v2.png`与`results/measurements.md`，本轮没有重出。F8专图（`figure_f8_v32.py`）没有重跑，改由第6节的放大渲染核对。
- 视频标签中c-ii的「球身」进度按下部（第48行）与顶部（第82行）分别标注；c-i与(a)(b)标整体q。
- 只做了round；结口折角（Q72末条）仍排除在曲率门之外（结块区c=0.31）。

## 10 复现（worktree根目录，Python 3、numpy、matplotlib、Swift 6、ffmpeg）

```
D=data/investigations/rehaul-2026-09/behavior-prototype/round-neck-v32-2026-09-25
python3 $D/scripts/build_asset_v32.py --out $D/assets/round-v32/round.balloonmesh     # 极限收口、留白6mm的逐行网格
bash $D/dynamics/render_kin.sh                          # 逐帧门、结果json、视频与截图，约2.5分钟
python3 $D/scripts/figures_v32.py                       # 图与parked-waist.json，约1分钟
python3 $D/scripts/red_controls_v32.py --part impl      # v3.1与v3实现红控，约1分钟
python3 $D/scripts/red_controls_v32.py --part faults --names neg_lateral,linear_front,closing_v3,overshoot,no_ratchet,undershoot,no_axial_front,mesh_v3
python3 $D/scripts/red_controls_v32.py --part faults --names nonmonotone,short_front,start_in_tube,body_creeps,no_waist,sharp_waist,no_fade,steep_cii   # 各约3分钟
python3 $D/scripts/run_v32.py --closing round --allow-main --frames 601 --no-frames --out $TMPDIR/rn32-round   # 80°备选
python3 $D/scripts/ssf_cert_v32.py                      # C1至C12
# 放大渲染：render_frames_v32.py --asset A --out DIR --states a:0.5 --camera=-0.035,0.096,0.07,0.0387
```

## 11 文件

- `scripts/model_v32.py`：模型（腰构造`waist`、`c_target`，c-ii的`phi_rows`，门读数`curvature`、`convexity`、`waist_readings`、`nofront`）。
- `scripts/run_v32.py`：逐帧门、渲染序列。
- `scripts/red_controls_v32.py`、`scripts/figures_v32.py`、`scripts/ssf_cert_v32.py`、`scripts/build_asset_v32.py`、`scripts/closing_v32.py`、`scripts/render_frames_v32.py`、`scripts/figure_f8_v32.py`。
- `assets/round-v32/round.balloonmesh`。
- `results/`：`kinematic-checks.json`、`kinematic-checks-round.json`、`kinematic-fronts.json`、`kinematic-profiles.json`、`red-controls.json`、`parked-waist.json`、`ssf-cert.json`。
- `figures/`：
  - `zone-sequences.png`：分区着色轮廓，每档12个时刻，颈管蓝、腰橙、球身绿，标颈管顶与腰顶；
  - `front-sequences.png`：前沿序列；
  - `width-profiles.png`：w(ζ,t)，含腰顶轨迹；
  - `curvature-map.png`：曲率半径比时空图；
  - `parked-zoom.png`：很软档停住时刻放大；
  - `v31-vs-v32-c.png`：v3.1核查时刻对比；
  - `front-timing.png`；
  - `closing-comparison.png`：收口对比；
  - `neck-zoom-render.png`：颈部放大渲染。
- `videos/round-v32-kinematic-front.mp4`：14.2 s，四档并排，产品`BalloonRenderer`离屏，标「运动学示意」；`videos/round-v32-kinematic-stills.png`与`videos/stills/`（12个时刻）。
- `dynamics/`：`KinRenderMain.swift`、`render_kin.sh`、`kin-manifest.json`、`logs/render-kin-round-v32.log`（6个结口耳三角的日志）。
- `v31-independent-check.md`：v3.1核查全文。
