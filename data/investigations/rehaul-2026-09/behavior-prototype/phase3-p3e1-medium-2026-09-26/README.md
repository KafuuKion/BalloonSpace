# P3-E1：环境介质、逐粒子质量、结口乳胶与变质量（2026-09-26）

Claude Opus 5.5，worktree分支`claude/v2-p3e1-2026-09-26`，基点`488bad3`（claude/v2-p3h-hold-2026-09-25，含P3-H与退避后刚体模态保持）。按设计`docs/handoff/v2-world-phase3-design-2026-09-23.md`E节实施E-1；E-2液体静水势按Q77（2.0.0不做液体水内容物）不做，ED2至ED4与E6不做；环境介质为水保留。

改动文件：`World.swift`、`WorldGas.swift`、`WorldTests.swift`，`Kernel.swift`只在文件末尾加一个extension（`materialAreaShares`、`setAirDragCoefficient`）；统一红控登记`phase3-integration-bfd-2026-09-24/math`（`regen.sh`、`tools/registry.py`、`tools/manual/RE*.py`、`R33.py`、`RD31.py`、重生的diff与登记表）。`Sources`、`Tests`、1.x未动。

## 进度（中断后从这里接）

已完成：实现、9个新门、四份绿门与对照、受影响红控20个单跑；接手审查发现并修复水环境先于气体登记时的阻力参考密度问题，E4与E5补门，新增RE15、RE16。全量红控未跑，按需求方规则与下一批合跑。接手审查后的定向验证和提交号见下节。

提交：`7c0a4cb`（检查点1，实现与新门）、`6356713`（检查点2，第一次绿门）、`2d5c472`（检查点3，为保住既有红控锚行改结构，登记与regen）、`c0bf4e3`（检查点4，新增红控单跑）、`18c5e65`（检查点5，既有红控单跑）、`6612c2d`（原实施最终源码、README与绿门日志）。接手审查的修复另有提交，号见`git log`。

### 接手审查与修复（2026-09-26）

- 缺陷：Kernel的270阻力系数C从标准空气密度计算。原登记把登记时的环境密度记作C的参考密度。若环境已变为水再登记气球，下一段水中C仍约为空气值，强阻力失效。修正为以标准空气密度作参考；环境开启后再通过setGasSettings改环境值也被拒，须用setEnvironment。E4增加水环境先于登记的路径，两种登记顺序最终C均为17.25006455774783；修复前该路径C为0.020811809047351148，详见`math/review-e4-e5.log`与`math/red-RE16.log`。变异RE16恢复错误参考密度时E4失败。
- E5原门只核对massAccretionLoss与massOutflowKinetic的符号。现对每帧段起点独立计算所有粒子的变质量前后动能及两个账本行，要求恒等式残差和各行差均小于变质量前动能的1e-12。修复源码在E5通过，变异RE15把逐粒子增质量耗散记为正确值的一半后失败：第1帧账本为0.001014390783944692J，独立期望为0.0020287815678893834J，残差0.001014390783944688J；见`math/red-RE15.log`。
- 红控登记已重生329份diff（原327加RE15、RE16），状态225个上下文匹配、23个重锚、13个手工。定向验证：E4、E5本地首次2/2；审查后的E1至E5、ED1、EM1至EM3两后端各9/9（`math/review-accelerate.log`、`math/review-portable.log`）；RE3、RE15、RE16各单跑1个预定门，均按登记失败（`math/red-RE*.log`）。完整四份157门仍是提交`6612c2d`的结果，需在批次合入时重跑并作基点逐行比较。下一步：提交审查修复；由编排者在hold合入后整合本分支。

## 做法

### 1 逐粒子质量（设计E.2）

- `WorldMassDistribution`（WorldGas.swift）：乳胶份额λ_i＝材料三角静息面积/3乘厚度因子（结口三角乘κ_knot，其余1），归一；体积份额a_i＝普通材料面积份额，归一（与Kernel的270面积份额同一算法）。
  `m_i = L·λ_i + (n·M_gas + ρ_w·V_L + Ca·ρ_env·V)·a_i`，`m_w,i = L·λ_i + (n·M_gas + ρ_w·V_L − ρ_env·V)·a_i`，V为全部区域声明体积`regionVolume(Φ(n))`（1.x `updateMasses`口径）。κ_knot=1时λ=a，比值处处等于W/M。
- 段起点重算：`applyGasMassUpdate`在段起点用已提交的n0与ρ_env(t0)重算；有分布的体走`applyParticleMassUpdate`（逐粒子），没有的走原来的整球r缩放（旁路，逐字未改）。
- 惯性目标：`World.inertialTarget(body:h:gravity:)`，逐粒子路径`y_i = x0_i + v0_i·h + g·(m_w,i/m_i)·h²`，其余仍调Kernel的`globalInertialTarget(gravity·W/M)`（逐位同原路径）。力上限（抓取、分离驱动）仍用球级W/M。
- 登记：`registerGas(..., knotThickness:, perParticle:)`，World默认κ=1且无分布（所有旧门不变）；κ≠1时登记即按逐粒子M(n)重设Kernel质量（初始化，速度保留，不记账）；`perParticle: true`是κ=1的逐粒子路径（E1对照用）。产品默认`WorldMassDistribution.productKnotThickness = 4.0`由门面传入。

### 2 结口乳胶κ_knot

- 结口三角：三个顶点都在资产`nozzle.vertices`（根角点、结点、唇点，round为93、94、95、0、1、2）内的材料三角；七形状都是4个，面积占0.081%至0.093%（round 0.085%）。
- 取值κ_knot=4：1.x决策55/59的「结口端逐级增厚」是逐边厚度因子（角点→结1、结→唇2、唇边4，`nozzleTipThickeningDefault=[2,4]`），2.x只有一个三角因子，取唇边的4。
- 对270惯性分布基准的改变范围：只有以κ≠1登记的体（产品路径）变；round结口三角的乳胶份额0.085%→0.34%（2.8g中+7.1mg），总质量、总重量不变，惯性质心向结口移动约0.06mm（空气球）至0.12mm（氦球）。现有全部门与旧动态runner都用κ=1。notes固定支撑与271对照若改用κ=4，需先声明基准版本（设计E.5）。
- 实测（E3与扫描）：κ=4的静止回正力矩很弱，结口水平时α0=−0.170rad/s²（小角周期约15s）。产品阻力（BFD，φ_f=1）下氦球上浮时结口拖尾的风向标力矩远大于它，5s后三档κ（1、4、20）末态都是0.8°、ω<1e-6，也就是说E3的「转到结口朝下」主要由BFD完成。只用270各向同性阻力时（无风向标）5s后：κ=4仍偏85.1°（ω=−0.016），κ=20偏60.7°，κ=110偏3.4°（κ≈110相当于1.x按l0分配时结与唇4顶点的乳胶份额8.5%）。见「与设计的出入」第2条。

### 3 阻力与附加惯性随ρ_env

- 附加质量`Ca·ρ_env·v_i`在质量里（上面）。
- 阻力：登记时记下整球C（`kernel.parameters.airDragCoefficient`），其参考密度为标准空气密度；环境通道开启时每段起点取`C = C_base·ρ_env(t0)/ρ_air`，经Kernel新方法`setAirDragCoefficient`按当前边界阻力字段重建270逐粒子系数与BFD的β（所以BFD立方项与低速线性项都随β缩放）；D_w按I(x0)随质量变化。标准空气环境下系数为1，不调用。
- 水中空气球：inertial 7.499kg、weight −14.93kg，C=17.25（空气0.0208的829倍）。

### 4 环境通道（InputSchedule目标类）

- `WorldEnvironment`：ρ_env、p_env、g三条`PiecewiseLinearInput`；`enableEnvironment(gravity:)`以gas.settings的环境与给定g开启；`setEnvironment(density:pressure:gravity:)`与`setEnvironment(medium:pressure:gravity:)`（1.x `GasEnvironment.make`，液体介质取水密度）在一条命令里把所列通道从inputTime处的值斜坡到新值，时长`effectiveTransitionDuration`=max(0.5s, 设置)（Q20、Q21）。
- 取值时刻：质量与阻力用ρ_env(t0)（段起点冻结），充盈映射用p_env(t1)（目标类取段终点），惯性目标用g(t1)。开启后`step`的gravity参数不再读取。
- 原子提交：通道只是时间的函数，随已提交的inputTime前进；段提交时`commitEnvironment`把p_env(t1)、ρ_env(t1)写进gas.settings（所以登记、充放气命令p·V/RT、下一段的速率与质量、读数都读到已提交的环境），p_env(t1)的充盈映射在`commitGasPiece`里写进气室；段失败时这些都不写。
- Φ随p_env：压力变化的段为每个气室建p_env(t1)的`P3FillMap`（`gasPieceMaps`，只在trial上），段终fill=Φ(n1; p1)。
- mediumChangeWork＝(∂E/∂p)(x1; n1, p1)·(p1−p0)（决策277端点规则，单侧二阶差分，步长min(1e-6·max(p0,p1,1Pa), |Δp|/2)），计入该段`gasInputWork`（与气体体的那部分同一口径），另在`WorldMediumRecord.mediumChangeWork`单列。ρ_env不进储能（经质量更新的accretion与outflow两行和重力功起作用），g也不进储能（重力是功行，`WorldMediumRecord.gravityWork = Σ m_w,i g(t1)·(x1−x0)`供账本用）。
- 环境只作用于登记了气体的体（质量、阻力、Φ）；未登记的体只受g通道。

### 5 变质量速度更新（Q58第20条）

- 逐粒子：增质量`v' = m0·v/m1`，损失½m0v²(1−m0/m1)进massAccretionLoss；减质量保持速度，½(m0−m1)v²进massOutflowKinetic（负）；目标逆质量与已提交逆质量相同的粒子跳过（1/(1/m)不一定等于m，否则静止段会误判变质量）。均匀路径保持原来的r规则。
- 与充放气（P3-D1）的交互：同一个函数，n变、ρ变、换气体都经它；充放气时逐粒子路径同样按每个粒子的质量变化分别处理。
- 与退避后刚体模态保持的交互：有活动保持的球在变质量后，其目标(V*, ω*)按同一规则更新（`World.heldTarget`）：把旧质量下的刚体速度场u_i=V*+ω*×r_i逐粒子施加增质量动量守恒或减质量保持速度，再用新质量做刚体拟合。均匀增质量得(V*/r, ω*/r)，减质量不变。否则保持会把刚变重而减速的球拉回原速度，等于注入被守恒规则去掉的动量。保持项在质量更新之后按新质量构造（顺序未改）。

### 6 内容物种类

- `WorldGasSpecies`：id与摩尔质量，内置空气28.97、氦4.0026、氢2.016、二氧化碳44.01g/mol（1.x `GasDefinition`），自定义气体按值传入（覆盖1.x `molarMassOverride`）。
- `setGas(species, body:)`：等摩尔替换（1.x `replaceGas`；充盈映射与摩尔质量无关，形态不变），与1.x一样丢弃该体已排的斜坡，体进入摩尔路径，下一段起点按变质量规则换质量。`setNextGas`决定之后`registerGas`的种类。
- 液体水作为内容物：`setGas`与`setNextGas`抛`WorldGasCommandError.liquidContentUnsupported`，World逐位不变（EM3验证），供产品隐藏菜单项并报告；摩尔质量非正或非有限抛`invalidMolarMass`。液体水作为环境介质照常（`setEnvironment(medium: .liquidWater, ...)`）。

## 门（WorldTests，`math/green-dh.log`）

|门|内容|读数|
|---|---|---|
|E1 退化回归|(a)旁路：默认登记无分布、无逐粒子比值、无介质记录，旧148门与基点逐行相同即逐位证据；(b)κ=1逐粒子路径对旁路，W34输入（自由落体、阻力、旋涡速度，24帧）与D5输入（round以结口立在地面，60帧）|两组：质量相对差7.1e-16、比值2.4e-16、同一状态上的惯性目标1.7e-16（门限1e-12）；轨迹差4.0e-16m/位移0.147m（2.7e-15）与1.2e-15m/1.4mm（8.3e-13），门限1e-9|
|E2 浮沉加速度|空气、氦、二氧化碳、氢，κ=4，零阻力|质心加速度对1.x公式g·W/M：−1.14701（2.1e-13）、+8.59563（5.3e-14）、−3.24094（7.8e-14）、+10.40495（2.9e-14）；逐粒子和对W、M 1e-12内|
|E3 结口朝下|氦round结口水平，κ=4，产品阻力（BFD）与271，5s；另零阻力下前3帧的起转|起转α=−0.170364对Σr×m_w,i g/I=−0.170364（5%内）；末态结口偏0.80°、ω=4.5e-7rad/s；0.5s 54.7°、1.0s 12.3°、2.0s 0.2°|
|E4 水中终端速度|空气round，通道切到水（0.5s）再1s，270阻力；另测水环境先于气体登记|上升速度2.913726对sqrt(|M_w|g/C_w)=2.913729（-8e-7）；两种登记顺序的C均为17.25006455774783|
|E5 介质切换|1m/s的round（κ=4），零重力零阻力，0.5s切到水、0.6s后切回|切入每帧动量最差1.8e-13；accretion损失0.01526J；切回时每次更新速度逐位保留、KE+Π逐帧不增（最大增长0）、outflow -6.24e-5J；mediumChangeWork=0；逐粒子动能与账本行按1e-12核对；质心速度在切回时最多涨2.4e-7（只报告，见出入第9条）|
|ED1 投掷对比|空气球与水球（登记液体0.9V_std）2m/s水平抛出，重力，270阻力，0.5s|空气：vx=1.18（<0.7v0）、射程短23.9%；水：射程短0.11%、下落为g t²/2的1.0054倍|
|EM1 气压账本|静止round，p_env 1atm→90kPa（0.5s），第6至17帧，8/16/32子步|残差−3.14e-8、−1.57e-8、−7.84e-9（比2.0003），mediumChangeWork=2.05e-4J>10倍残差|
|EM2 保持目标|注入保持(V*=(0.3,−0.1), ω*=0.5)后做一次变质量更新，κ=1与κ=4、增与减|κ=1增：(V*/r, ω*/r)，r=5.06；减：不变；κ=4与独立的逐粒子重拟合1e-12内|
|EM3 调度与种类|majorChangeTransitionDuration=0.2s；液体水与非法摩尔质量；自定义气体10g/mol与氢|三通道一起在有效0.5s内斜坡（0.25s为一半，0.5s起为终值）；每段记录ρ(t0)、p(t1)、g(t1)；提交的映射是inputTime的p_env；液体水两条命令都被拒且World逐位不变；W/M与1.x公式1e-12内|

四份WorldTests 157/157（`math/green*.log`）。与基点488bad3（`phase3-p3h-hold-2026-09-25/math`的日志）逐门逐行对照（`math/compare-green.log`）：旧148门全部相同（非确定性哈希两份只差W2的哈希种子字段），没有变化的门。KernelTests两后端59/59、P3-M接触12/12，与集成BFD的日志逐字节相同。

## 红控

新增（`tools/manual/RE*.py`，单跑日志`math/named-only/`，汇总`math/named-only.log`）：

|红控|故障|单跑|
|---|---|---|
|RE1|附加质量计入重量|E2 FAIL（逐粒子重量和0.01261对1.x公式0.00358）|
|RE3|阻力不随ρ_env缩放|E4 FAIL（上升22.9m/s对2.91）|
|RE5|增质量保持速度（两条路径）|E5 FAIL（切入动量误差2.03）|
|RE7|忽略κ_knot|E3 FAIL（起转与解析都约0）|
|RE8|逐粒子惯性目标用球级W/M|E3 FAIL（起转3e-15对−0.170）|
|RE9|mediumChangeWork不计入gasInputWork|EM1 FAIL（残差停在2.05e-4不随子步下降）|
|RE10|变质量时保持目标不更新|EM2 FAIL|
|RE11|过渡用原始设置0.2s|EM3 FAIL（0.25s时已到终值）|
|RE12|setGas接受液体水|EM3 FAIL|
|RE13|p_env(t1)的映射不提交|EM3 FAIL|
|RE14|环境开启后仍用step的gravity|E4 FAIL（上升速度0）|
|RE15|逐粒子增质量耗散只记正确值的一半|E5 FAIL（账本0.001014390783944692J对独立期望0.0020287815678893834J）|
|RE16|水环境登记时把水密度误作空气阻力系数的参考密度|E4 FAIL（水中C=0.020811809047351148对17.25006455774783）|

RE2、RE4、RE6（液体）不适用。

既有红控：为保住锚行，气体各函数的原行逐字恢复（环境值改为在提交时写进gas.settings，逐粒子路径独立成函数，medium记录放在别处）。实施阶段regen 327个diff：225上下文匹配、23重锚、13手工（原11个加R33、RD31）。对比基点的316个：56逐字节相同、251只变hunk行号、7个上下文变而改动行相同（RD1、RD2、RD9、RD10、RD24、RD38、RH25）、2个改动行变（R33、RD31：惯性目标移进`World.inertialTarget`，改在其均匀路径的return上手工重生，故障相同）。这9个加新增11个共20个单跑，预定门全部FAIL（`math/named-only.log`）。审查后加入RE15、RE16，登记总数329。

## 与1.x的差异

- 质量分布：1.x乳胶按未拉伸边长l0分到边界顶点（round结与唇4顶点约8.5%），气体与附加质量按区域顶点数均分（气嘴腔份额给气嘴区）；2.x按材料面积份额，只在4个结口三角乘κ_knot=4（0.34%）。
- 重力与浮力：1.x重力只作用于乳胶与气体、浮力−ρgV按区域顶点均分、液体重量由静压承担；2.x逐粒子m_w,i=乳胶+内容物−ρv_i（液体见出入第3条）。
- 变质量：1.x充气与换环境时顶点速度不变（切到水时凭空注入动量）；2.x增质量动量守恒、减质量保持速度（Q58第20条）。
- 环境切换：1.x与2.x都按有效过渡时长平滑；2.x质量与阻力段起点冻结。
- 内容物：1.x有液体水；2.x拒绝（Q77）。换气体都丢弃已排斜坡。

## 与设计的出入

1. κ_knot是单个三角因子，作用在「三个顶点都在气嘴区」的4个三角上；1.x的2、4逐边分级没有照搬，取唇边的4。
2. E3按设计在产品阻力下通过，但回正主要来自BFD风向标（κ=1同样通过），所以另加了零阻力起转判据（α与Σr×m_w g/I相差5%内）才让E3依赖κ。κ=4的静止回正很弱（只有270阻力时5s后仍偏85°）。若需求方要求静止时也能明显回正（被贴住或顶在天花板下的氦球），κ需取到约110（1.x结口乳胶份额），要改K节第13条的取值口径，请编排者转需求方。
3. 设计E.2的m_w不含液体（液体重量由E-2静水势承担），E-2取消后液体重量留在m_w里（与P3-D1一致），否则登记了液体的体会上浮。2.x产品不提供液体内容物，只有数据侧的`registerGas(liquidVolume:)`会用到（ED1）。
4. mediumChangeWork计入该段gasInputWork（改ledgerInput的那一行是多个既有红控的锚），单列在介质记录里；账本总和不变。
5. g的变化不进mediumChangeWork（重力是功行，不在Π里）；介质记录给出gravityWork，逐粒子重量下账本要用它，不能再用球级比值乘惯性质量。
6. 环境通道只作用于登记了气体的体；未登记的体没有成分，只受g。
7. setGas与1.x一样丢弃已排斜坡（设计没写）。
8. World登记默认κ=1（旧门逐位不变），产品默认值4由门面传入。
9. E5切回的判据改为「每次更新速度逐位保留、KE+Π不增」，不用质心速度：逐粒子增质量比例不均匀，切入后速度场略不均匀，切回时按粒子减质量会给它重新加权，质心速度可涨2.4e-7，但没有能量输入。
10. E4与ED1用270各向同性阻力（公式对应整球C；BFD在水中146N的阻力全压在边界上，会大幅压扁并转向），E3用产品BFD。
11. ED1的水球是数据侧登记液体0.9V_std（仅质量），不是2.x菜单项。
12. E1的轨迹门限取1e-9（实测8.3e-13）；质量、比值与惯性目标按设计取1e-12。
13. 开启环境通道后，setGasSettings必须保持已提交的环境值（只能经setEnvironment改），step的gravity参数不再读取。

## 交编排者的全量红控（P3-E1-RED）

在本worktree根目录运行一行命令：

```
cd ~/Documents/Dev/BalloonSpace/.claude/worktrees/v2-p3e1-2026-09-26 && D=data/investigations/rehaul-2026-09/behavior-prototype/phase3-p3e1-medium-2026-09-26/math && S=$(date +%Y%m%d-%H%M%S) && echo "P3-E1-RED start $S commit $(git rev-parse --short HEAD) output $D/full-red-P3-E1-RED-$S.log" && MATH_SCRATCH="${TMPDIR:-/tmp}/balloon-v2-p3e1-red-$S" JOBS=4 bash $D/run-math.sh 2>&1 | tee "$D/full-red-P3-E1-RED-$S.log"; echo "P3-E1-RED end $(date +%Y%m%d-%H%M%S)"
```

- 先跑绿门（KernelTests两后端、四份WorldTests、P3-M接触）约15至20分钟，再跑329个红控；每个一次编译加一次完整WorldTests（157门）。JOBS=4按实施阶段估计约6小时（5至7小时），实际时间取决于当时编译耗时。
- 每个红控写`math/red-<名>.log`并往汇总追加一行；中断后可用`SKIP_GREEN=1 RED_LIST="..."`补跑。单跑日志在`math/named-only/`，不会被覆盖。
- 预期：`compare-green.log`四份157/157，旧148门全部相同（非确定性两份只差W2哈希种子字段），新增E1至E5、ED1、EM1至EM3；329行都以`| ok`结尾。

## 复现

```
P=data/investigations/rehaul-2026-09/behavior-prototype; E=$P/phase3-p3e1-medium-2026-09-26
for part in build world world-portable world-dh world-portable-dh kernel p3m; do bash $E/math/run-green.sh $part; done   # 机器忙时每份约4.5分钟
python3 $E/math/compare-green.py
REGEN_OUT=$TMPDIR/balloon-v2-p3e1/regen bash $P/phase3-integration-bfd-2026-09-24/math/regen.sh   # 约15秒
SKIP_GREEN=1 NAMED_ONLY=1 JOBS=1 RED_LIST="RE1 RE3 RE5" bash $E/math/run-math.sh   # 每个约2.5分钟
(cd $P && VECLIB_MAXIMUM_THREADS=1 WORLD_TESTS_ONLY="E1 E2 E3 E4 E5 ED1 EM1 EM2 EM3" $TMPDIR/balloon-v2-p3e1/math/world-tests)   # 约15秒
# E3扫描（只报告）：P3E1_KAPPA=<κ> P3E1_E3_SCAN=1（跳过起转判据） P3E1_E3_DRAG270=1（270阻力）
```
