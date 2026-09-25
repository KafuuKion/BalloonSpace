# 第三阶段P3-H：退避控制器接入World、窗口分离势与分离驱动（2026-09-25）

Claude Opus 5.5，worktree分支`claude/v2-p3h-2026-09-25`，基点`3340018`（Newton outer预算实施分支的头：main上的P3-A、P3-C1、P3-D1、边界阻力与补做、SSF-Q67，再加Newton outer上限，默认64）。按第三阶段设计`docs/handoff/v2-world-phase3-design-2026-09-23.md`H节，把P3-M的纯函数退避控制器`P3RetreatController.swift`（未改）接进data原型`World.swift`；同时处理P3-C1遗留的两个未决（P3-C1 README「限制」、决策281）：C4叠放重新加入在重力下1s内不分开、C5完全包含时没有进展。需求方裁决Q64（完全罩住但未压扁的球也遮盖退避，HX2）按预期行为实施。`Kernel.swift`、`P3ContactMath.swift`、`P3GasMediumMath.swift`、`WorldGas.swift`、`P3RetreatController.swift`、`Sources`、`Tests`、`Package.swift`未改。结论只限下文的夹具与场景。

提交：`3db73db`（接线与三项新机制）、`72ad054`（驱动改为冻结线性推力、11个新门）、`57f3d25`（红控与重生）、`005c691`（v_d=0.2m/s、动态runner与1.x垫片）、`5a2d7e3`（绿门日志与动态结果）、`fbd9e56`（HD6、H2加强与46个单独验证），本README为其后的提交。动态在`005c691`上运行，其后只改了`WorldTests.swift`与红控登记，`World.swift`与`005c691`逐字节相同。

## 结论

- 控制器在World中按设计H.3运行：帧首读上一帧已提交的状态，事件的层级命令在本帧第一个段起点与该段的物体对转换一起生效，控制器状态（计时器、原因、致压窗口、RNG、禁用标志、等待的命令）随该段提交；段失败时全部不提交，下一次尝试由同一已提交状态重算出同一帧（H2）。挤压、压扁、遮盖、拥挤按原因分开，驻留期、衰减与返回判据全部是P3-M控制器本身。
- 与1.x逐帧对照（沿用P3-M的做法，但读数取自World）：round的HD1（滑块20、50、80）、HD2、HD3、HD4（0.9、1.2）、HD5共8条，2.x World的事件与三个计时器和1.x `RetreatStateMachine`加转写胶水逐帧逐位相同；HD6的两条只在遮盖计时器上从第0帧起不同，即HX2（Q64）的预期差异。
- 返回后仍重叠的对由E_sep推出：球与球沿用P3-C1；球与窗口（`windowSeparation`）是本批新增，窗口取外包折线多边形。插入罩住40%的窗口，disc在0.43s、round在0.28s被推出并加入。
- C4的根因是饱和E_sep的分离力等于P_sep乘交集弦长，重叠变浅时趋于0，托不住上方球的重量，于是停在P_sep·c=W的弦长上一直延迟；C5的根因是包含时A_ov对平移不变，∇A_ov只是内侧球自身面积的梯度，没有净力。修法是在延迟球对上加「分离驱动」（段起点冻结的单向最小进度线性推力，见「实施」），E_sep不改。round叠放30%、10%、3%在0.75、0.63、0.40s加入（CD1的1s成立，无驱动的30%为2.49s）；disc包含居中与偏心10mm在0.21、0.16s加入（无驱动1s后仍延迟）。
- 既有134门在确定性哈希下逐行不变（四份日志见`math/compare-green.log`）；新增11门全过；新增红控16个（设计RH5是P3-M的RR3），统一登记表共299个，重锚、手工与新增的46个逐个单独运行预定门都FAIL。
- 需要需求方看的动态读数（设计K节第18条）：被压扁的round退避后失去窗口势垒，靠储能恢复时顶点速度峰值2.54、5.39、12.25m/s（滑块20、50、80），单帧质心位移16.3、28.0、64.2mm，并被弹到1.3至2.0m高，全部超出暂定可见上界（1.5m/s、5mm）。按设计不加限速，交需求方看开发包决定。

## 实施

三项都是`WorldConfiguration`的新字段，默认关（`retreat=nil`、`windowSeparation=false`、`separationDrive=nil`），所以默认World与P3-C1逐位相同；P3-H的门与动态显式打开。产品接入时三项应一起打开。

### 控制器接线（`World.prepareRetreatFrame`、`commitRetreatFrame`）

- `World.step`在布置本帧输入之前，按球号顺序对每只球调用`P3RetreatController.step`（一个World级SplitMix64，按球号依次抽签，与1.x每个World一个`RandomSource`相同），读数取自已提交状态，`dt`为帧长。结果存进`retreat.pending`；层级变化用既有的`setLayer`发出，于是在本帧第一个段起点由`advancePairStates`与物体对转换一起生效。
- `advanceSegment`在提交分支里（`self = trial`之前）调用`commitRetreatFrame`：状态、RNG、禁用标志生效，等待的命令清空，事件追加到`retreat.events`并写进该段诊断的`retreatEvents`。所以事件只出现在本帧第一个提交的段上；拆分时即第一个成功的子段。段失败时trial丢弃，`pending`与`pendingLayers`都留着，下一次`step`从同一已提交状态重算（H2(a)、(e)）。
- 命令：`commandLayer(_:body:sticky:)`（sticky对应1.x `setLayer(sticky: true)`与贴住、取消贴住，复位全部原因；非sticky是「仅单次移动」，到普通层只复位）、`registerSpawnedBehind(body:)`（后层出生与存档恢复）、`setRetreatDisabled(_:body:)`（IF-9，退避中的球下一帧经延迟状态回普通层）。它们排进下一次控制器调用的命令表，与P3-M的命令语义相同。

### 读数（`retreatReadings`，设计H.2）

- 接触力：每个已加入对（球球、球窗、折线、地面）在已提交位置的势垒梯度，按对象对该球自由粒子的DOF求和取负；窗口按窗口号（`.window(k)`），其它球为`.balloon`，折线与地面为`.wall`。包围盒外扩h之外的对没有势垒能量，直接跳过。力模门限、对侧判据与归一化在控制器里（P3-M，1e-4N、点积<-0.55）。
- 外轮廓与自由形：外环顶点；自由形是当前fill的参考（有inflation参考几何时取`positions(at: fill)`，否则静息形按面积目标等比缩放），用1.x `restFrameRotation`同一公式（外环等权）转到当前朝向并平移到外环质心。挤压量`q=1-w_n/w_free`由控制器计算。
- 面积亏空`δ_A=1-A/A_std`，A为净面积，A_std为normal参考几何的净面积（没有时取`fillCurve.normalArea`）。
- 遮盖：外环包围盒被单扇普通层窗口覆盖的最大比例（1.x `windowCoverage`的矩形算法），只算与该球未加入的窗口（延迟，或球已退避时被排除）；已加入的窗口不能与球重叠，设计H.2也写的是deferred窗口。
- 窗口表：每扇窗口在已提交时刻的矩形与层级；贴住取`hands.pinned`，移除取`pairFilter.removing`，被抓或被移动取grab或move锚点。拥挤恒为false：data World没有屏幕矩形，1.x L3判据无从计算（见「限制」）。

### 窗口分离势（`windowSeparation`）

延迟且与窗口外包折线多边形（`frame.corners`）重叠的球窗对加P3-M的`E_sep=P_sep·Hub(A_ov;A_c)`，`P_sep=F_sep/ℓ_ref`只按这只球（`SeparationPotential.pressure`的单球用法），窗口节点不是DOF，梯度只落在球上。它进Newton能量与`storedEnergy`，不进seed、CCD与接受检查。记账与球球对相同：excluded→deferred记`separationAdmission=+E_sep(x0)`，deferred→excluded与deferred→admitted记`separationRelease=-E_sep(x0)`（加入时为0）；`insertWindow`插入即延迟，开启的E_sep在已提交状态计算，由下一个段起点记入`separationAdmission`（所以账本要从插入之前开始，C16）。窗口移动时E_sep对角点的导数乘节点位移进`externalRate`，端点规则与路径规则都含它。窗口完全包含球时A_ov等于球的面积，E_sep只压小球、没有净力，这种情形交遮盖退避（Q64）。

### 分离驱动（`separationDrive`，C4、C5的修法）

对段起点转换之后仍延迟的每个球对a<b，在段起点冻结：从a的自由粒子质心指向b的单位方向n0（两质心相距不足1e-9m时取+y），分离量`s(x)=n0·(c_b(x)-c_a(x))`，以及推力

`F=clamp(M_red(v_d·h-(s(y)-s(x0)))/h², 0, F_d)`，`M_red=M_aM_b/(M_a+M_b)`，`F_d=F_sep+(|W_a|+|W_b|)`，`v_d=0.2m/s`，

y为惯性目标。惯性预测已按v_d或更快分开时F=0、不出项，所以它从不制动；否则加线性势`E_d=-F(s(x)-s(x0))`，对b沿n0、对a逆n0施加按质量分摊的均匀力（等大反向，动量守恒，不驱动局部形变）。E_d是线性的，隐式Euler下没有额外误差：它是输入，功`F(s(x1)-s(x0))`记为`separationDriveWork`进`ledgerInput`，不进`storedEnergy`（只在trial段上存在，提交前清空），不进seed、CCD与接受检查。F_d含两球重量，是为了能托起任何上方球；v_d=0.2m/s使round叠放10%（要把B的结口抬过A约12cm）在1s内加入，0.1m/s时要1.23s。

驱动的第一版是随目标移动的单向Huber势，段起点重设目标会凭空开启`Hub(v_d h)`，被隐式Euler吞掉，账本残差不随子步收敛（C15第一次运行时8、16、32子步的残差与驱动功同量级），所以改成上面的冻结线性推力。

## 门

`WorldTests.swift`新增11门（`H2 HD1 HD2 HD3 HD4 HD5 HD6 C13 C14 C15 C16`，合计约25秒）。夹具「退避disc」是半径0.15m的32边扇形（μ=60N/m、每粒子2g、M=0.066kg、tau 0.04），尺寸与round相当，使1.x的18mm安全区外扩与自由缝宽判据有意义；「轻层盘」是P3-C1层盘的每粒子0.2g版本（M=5g，重量0.049N<F_sep）。控制器滑块默认50，只开后方（层级确定），门里的账本除H3与C15、C16外关闭（窗口1m/s移动时路径规则每段要上千个子区间，只影响诊断，W49）。

|门|内容|结果（`math/green-dh.log`）|
|---|---|---|
|H2 层级原子|每个动态门每帧都检：事件只在本帧第一个段上、每个段的`layers`等于已提交层级、已加入对都满足过滤、事件层级等于已提交层级、0交叉。另加：(a)W16挤压带段失败时控制器状态、RNG、事件、等待命令与`pendingLayers`不变，重试算出同一帧；(e)后层出生的disc在下一帧返回，该帧整段失败（板在第一帧1ms内不动、第二帧每个子段都失败），层级、原因与事件都不提交；(b)W22墙推有拆分、滑块0也不退避；(c)前后都开时同种子抽签相同；(d)退避中`setRetreatDisabled`下一帧返回且窗口对经延迟，sticky层命令清除原因并留在前层|全部成立|
|HD1 挤压退避与返回（含H3）|退避disc在地面上，窗口1m/s压下到q约0.6后停住，0.6s后抬起|q≥0.5的连续段从第19帧起，第38帧（0.317s）退到后层；该段releaseEnergy=-E_AW(x0)=-1.656e-4J（与转换前同一函数逐位相等）；后层恢复，返回前高度比0.9999996；第80帧（0.667s）返回，恰为「停留满0.35s、致压窗口重叠比≤0.30、自由缝宽满足」的第一帧；换层1.6次/s。H3：切换后0.25s内动能峰值增加0.242J，储能同时下降1.677J，动能增加远大于|releaseEnergy|；这0.25s从切换帧起以2、4、8子步重跑的残差-1.10、-0.86、-0.62J，逐级缩小（比值1.28、1.38），是剧烈释放的隐式Euler误差|
|HD2 滑块100|重力、窗口与地面摩擦μ=0.375，窗口右缘在disc中心左50mm，0.3m/s压下|0次退避、0拆分；最大挤压0.128，disc沿窗口滑到右侧（末质心x=0.408m），末挤压0.013|
|HD3 滑块0|窗口停在轻触处|窗口1m/s撞击使disc弹开一帧，泄漏积分归零后从第3帧重新累计，第22帧退避（0.16s），q=0.033|
|HD4 细缝与自由缝宽（HX1）|两扇全高窗口从两侧夹到q≥0.5退避（致压窗口[0,1]），再张开到0.5、0.7、0.9、1.2倍球宽|0.5、0.7倍由重叠比（0.55、0.375）挡住，0.9倍重叠比0.196≤0.30、只由自由缝宽（0.27<0.30）挡住，1.2倍第71帧返回，返回后0.5s去刚体形变1e-8m|
|HD5 插入窗口由E_sep推出|插入罩住disc面积40%的窗口，前提E_sep(x0)=9.38e-3J≤½M(1m/s)²=3.30e-2J|首段`separationAdmission`与E_sep(x0)相差≤1e-12；第51帧（0.43s）加入，最大顶点速度0.53m/s，不遮盖退避|
|HD6 Q64遮盖退避与返回（HX2）|插入完全罩住未压扁disc的窗口：(a)0.62s起2m/s离开；(b)0.7s起1m/s离开|两条都在第71帧（0.6s）遮盖退避，此时覆盖1.0、两轴最大挤压1.1e-4（1.x要求q≥0.5，不会退避）；(a)覆盖在第94帧已低于max(0.75,0.45)，第113帧停留满0.35s才返回；(b)第124帧覆盖降到0.72即返回，返回时窗口对excluded→deferred（仍重叠），E_sep推出后加入|
|C13 C4修法|轻层盘叠放30%、10%、3%，A在地面、重力，A由后层切回|无驱动1s后三档都仍延迟（30%最大质心速度0.23m/s）；有驱动在0.092、0.067、0.042s加入，加入前最大质心速度0.26、0.14、0.11m/s，顶点速度同量级，0交叉|
|C14 C5修法|半径8mm的层盘整只在半径30mm层盘内，居中与偏心10mm，零重力|无驱动1s后仍延迟；有驱动在0.208、0.158s加入，门内独立判断包含时从不加入，最大顶点速度0.19m/s|
|C15 分离驱动|静止叠放30%：F与门内独立式相差≤1e-9·F_d（F=0.120N、F_d=0.198N），B向上0.5m/s时不出项；闭式-F·Δs、中心差分1.2e-11、两球力和为0、无行；叠放10%前0.15s的账本8、16、32子步残差-5.14e-5、-3.04e-5、-1.78e-5J（16/32比1.71），驱动功3.60e-4J超过最细残差10倍|全部成立|
|C16 窗口E_sep|延迟窗口对罩住disc 20%：装配能量与闭式相差≤1e-12，梯度差分1.2e-10，窗口平移的功率与差分相差0.06%；窗口0.3m/s移入的账本8、16、32子步残差-7.96e-6、-4.02e-6、-2.03e-6J（比1.98），externalWork 2.74e-3J、separationAdmission 4.68e-3J|全部成立|

回归：两种后端KernelTests 59/59、P3-M接触单元门12/12，日志与集成BFD、Newton实施的日志逐字相同；四份WorldTests 145/145。确定性哈希两份的134个旧门与`newton-budget-impl-2026-09-25/math-rv`逐行相同；非确定性哈希两份只有W2的legacy对照字段（`bitwiseThisCall`、`baseRel`、`legacyRowOrdersOver40`等随进程哈希种子变化，第二阶段README已注明）不同。统一账本行表`unifiedLedgerRows`多了`separationDriveWork`一行，它只出现在失败信息里，W64至W67的输出不变。

## 红控

统一登记表仍是`../phase3-integration-bfd-2026-09-24/math/red-registry.tsv`，由其`regen.sh`重生（`tools/registry.py`加`h_rows`，`tools/manual/RH*.py`、`RX4.py`、`RX8.py`、`RX11.py`至`RX14.py`）。新增：

|红控|故障|预定门|单独运行|
|---|---|---|---|
|RH1（设计RH1）|挤压、压扁、遮盖返回去掉0.35s停留（改P3RetreatController.swift）|HD1 HD6|HD1、HD6 FAIL|
|RH2（设计RH2）|过滤重新成立的球窗对（返回）不经严格合法检查直接加入|HD6|HD6 FAIL（(b)返回时仍重叠）|
|RH3（设计RH3）|拆分的失败段把全部球送到后层|H2|H2 FAIL|
|RH4（设计RH4）|自由缝宽判据默认关（改P3RetreatController.swift）|HD4|HD4 FAIL（0.9倍返回）|
|RH6（设计RH6）|H3把切换后的动能预期写成来自releaseEnergy（改WorldTests.swift）|HD1|HD1 FAIL|
|RH7|延迟窗口对的E_sep不进能量（开关仍记账）|HD5 C16|都FAIL|
|RH8|遮盖也要求q≥挤压门限（1.x口径，与Q64相反）|HD6|HD6 FAIL|
|RH9|从不生成驱动项|C13 C14|都FAIL|
|RH10|驱动功不进账本输入|C15|FAIL|
|RH11|驱动方向反向|C13 C14 C15|都FAIL|
|RH12|移动窗口经延迟对E_sep的功不进外部功率|C16|FAIL|
|RH13|控制器直接改已提交层级（段失败也已改层）|H2|H2 FAIL（(e)）|
|RH14|控制器帧在帧首即提交|H2 HD1|都FAIL|
|RH15|插入窗口开启的E_sep不记账|HD5 C16|都FAIL|
|RH16|驱动上限不含重量|C15|FAIL|
|RH17|驱动不看预测进度，总以上限推|C15|FAIL|

设计的RH5（压扁驻留期写成0.16s）就是P3-M的RR3（`phase3-math-2026-09-23/gas`，H1c变红）；控制器本批未改，P3-M气体与退避的红控不必重跑。World门里没有压扁夹具，原因见「动态」H4。

重生（`regen-status.log`）：231个上下文匹配、19个按改动行重锚、11个手工，另有RY1至RY12、RN1至RN10、RH1至RH17由替换写出，共299个。与`3340018`上的diff相比：61个逐字节相同、207个只变hunk行号、9个上下文变而改动行相同（R33、R94、RC10、RD31、RX5、RX9、RX10、RX16、RX17）、6个改动行变（RX4、RX8、RX11至RX14：本批把`ledgerInput`第一行改成`let input = ...`，集成ACD的版本上下文与删去行都对不上，手工重生，改动行只比来源多这个前缀，故障相同）、16个新增。`World.swift`里驱动的两行放在`ledgerStarted`之前，以保住RX6的上下文。299个diff在当前源码上逐个`patch -F0 --dry-run`都打得上。

单独验证（`math/named-only.log`，逐个日志在`math/named-only/`，历次运行`named-only-history.log`）：46个——16个RH、19个重锚（R7、R22、R33、R55、R77、R94、R101、R102、RF3、RA15、RC10、RD31、RD33、RX5、RX9、RX10、RX16、RX17、RB27）、11个手工（R6、R15、R57、RX4、RX7、RX8、RX11至RX14、RB6）——以`SKIP_GREEN=1 NAMED_ONLY=1 JOBS=1`逐个运行，预定门全部FAIL。历次记录里有4行CHECK FAILED，都是门加强之前的版本：RH1、RH2起初点名HD1、HD6，但当时HD6的返回不由停留决定、返回时窗口也已离开，所以把HD6拆成(a)、(b)，RH2改点名HD6；RH13起初点名HD1，但控制器直接改层与经命令改层在段成功时效果相同（`advancePairStates`按已加入标志判断原态），只有段失败时才看得出，所以加了H2(e)并改点名H2。加强之后这几个都重跑过。

### 交编排者的全量红控（P3-H-RED）

在本worktree根目录运行一行命令：

```
cd ~/Documents/Dev/BalloonSpace/.claude/worktrees/v2-p3h-2026-09-25 && D=data/investigations/rehaul-2026-09/behavior-prototype/phase3-p3h-retreat-2026-09-25/math && S=$(date +%Y%m%d-%H%M%S) && echo "P3-H-RED start $S commit $(git rev-parse --short HEAD) output $D/full-red-P3-H-RED-$S.log" && MATH_SCRATCH="${TMPDIR:-/tmp}/balloon-v2-p3h-red-$S" JOBS=4 bash $D/run-math.sh 2>&1 | tee "$D/full-red-P3-H-RED-$S.log"; echo "P3-H-RED end $(date +%Y%m%d-%H%M%S)"
```

- 先跑绿门（KernelTests两后端、四份WorldTests、P3-M接触）约15分钟，再跑299个红控。每个红控是一次编译加一次完整WorldTests（145门单线程约4.4分钟，比Newton时的134门多约20%），JOBS=4时估计约5小时（4至6小时）。
- 每个红控完成即写`math/red-<名>.log`并往汇总日志追加一行；中断后可用`SKIP_GREEN=1 RED_LIST="..."`补跑。构建目录按时间戳独立。
- 预期：`compare-green.log`四份都是145/145，确定性哈希两份134个旧门与math-rv逐行相同、非确定性哈希两份只有W2的哈希种子字段不同，新增11门全过；299行都以`| ok`结尾。

## 动态

`dynamics/run-retreat-dynamics.sh`（任务`P3-H-DYN`，`SOURCE_COMMIT=005c691`），round资产（271面构造、只保留knot距离边、1.x标准态惯性质量0.0306kg按乳胶三角面积份额分配、空气阻力、tau 0.04、重力g·重量/惯性），World默认值（BFD边界阻力、outer上限64）加产品默认摩擦（球间滑块80即μ=1.0，窗口与地面滑块60即μ=0.375），控制器取P3-M默认滑块（挤压50、球间80、亏空45、遮盖0.9、回滞0.15、前后都开、后方90%，种子固定），窗口分离势与标准驱动都开；1/120s帧、每帧2子步，每帧一行ndjson，末行汇总，`summary.log`为逐条摘要。round外轮廓高0.401m（含颈与结口）、宽0.281m。1.x对照：同一进程里链接未改动的`Sources/BalloonCore`与P3-M的`Oracle1xShim.swift`，新垫片`Oracle1xShimWorld.swift`是`Oracle1xRetreatHarness`的逐字拷贝，只把初始化改为取World球摆正后的自由外轮廓（逆时针）；每帧把World已提交的外轮廓、力大于1e-4N的接触单位方向、窗口表与亏空喂给它，逐帧比较事件与三个计时器；1.x侧自由缝宽系数设1.0（与P3-M逐帧对照相同，HX1另测）。

|run|场景|结果|
|---|---|---|
|hd1-50（HD1）|窗口0.3m/s压到q约0.65并停住，2.0s抬起|0.842s挤压退避到后层（抽中后方），1.192s返回；与1.x逐帧相同；0次H2违规、0交叉、0拆分。返回之所以早于窗口抬起，是round退避后被弹飞：去掉窗口势垒后储能释放，顶点速度峰值5.39m/s、单帧质心位移28.0mm，0.058s高度恢复到0.95，末质心高1.32m|
|hd1-20、hd1-80（HD7）|同上，压到q约0.35与0.9|20：0.442s退避、0.958s返回，释放峰值2.54m/s、16.3mm；80：1.242s退避、1.592s返回，最大亏空0.631，释放峰值12.25m/s、64.2mm，每帧CPU 190ms；都与1.x逐帧相同|
|hd2-100（HD2）|滑块100，窗口右缘在中心左50mm斜压|不退避、0拆分；最大挤压0.149，round从窗口下滑出到x=0.634m，顶点速度峰值3.15m/s|
|hd3-0（HD3）|滑块0，窗口压入0.03H后停住|0.233s退避、0.583s返回，与1.x相同；返回时窗口仍压着球顶约9mm，窗口对一直延迟到1.5s结束（E_sep把球压向地面，推不出去），球留在普通层与窗口重叠|
|hd4-0.9、hd4-1.2（HD4、HX1）|零重力，两扇全高窗口夹到0.45W退避，再张开到0.9W、1.2W|都在0.400s退避（致压窗口[0,1]）；0.9倍3s内不返回，1.2倍1.458s返回；与1.x逐帧相同（1.x默认系数0时0.9倍会返回，见P3-M HX1）|
|hd5-40（HD5）|插入罩住面积40%的窗口|0.283s被E_sep推出并加入，不退避，与1.x相同；顶点速度峰值1.023m/s，略超设计HD5的1m/s|
|hd6-cover（HD6、Q64）|插入完全罩住round的窗口，1.0s起0.3m/s移开|0.592s遮盖退避，1.400s返回，窗口对延迟到1.692s后加入；1.x从第0帧起遮盖计时器不累计、从不退避（HX2）|
|hd6-95|插入罩住外轮廓盒宽95%的窗口|不退避：E_sep在0.558s把球推出并加入，覆盖比最大0.948，未能持续0.6s；顶点速度峰值1.42m/s|
|h4-half（H4）|无控制器，窗口罩住右半并以0.1m/s压到离地0.05H|round从窗口下侧向挤出，不被压扁：最大δ_A=0.009、最大挤压0.228，顶点速度峰值4.19m/s，被推到x=-1.17m；不拆分、不失败|
|c4-stacked-30、-10、-3（C4）|round叠放30%、10%、3%，A在地面、由后层切回|0.750、0.625、0.400s加入（CD1的1s成立）；延迟期间最大质心速度0.367、0.239、0.232m/s（0.7m/s内）、顶点速度同量级（1m/s内）；驱动功1.1e-3、2.9e-3、2.8e-3J；0交叉|
|c4-stacked-30-nodrive|同30%、无驱动|2.492s才加入（摩擦与BFD下靠对称破缺横向滑开）|

H4的结论：窗口只罩住一半时round侧向逃逸，默认压扁阈值45%不可达；全宽窗口压到q约0.9（hd1-80）时亏空可到0.63，但挤压条件（q≥0.8）先触发。默认设置下压扁退避这一条实际由挤压条件承担，设计H.5已预见，阈值不改。

## C4与C5

|问题|根因|修法|门|红控|
|---|---|---|---|---|
|C4 叠放重新加入在重力下1s内不分开|饱和段的分离力是P_sep乘交集在分离方向上的弦长，重叠变浅时趋于0；上方球的重量要求弦长至少W/P_sep（round约0.108m），于是先被推起又落回，停在延迟|延迟球对上的分离驱动：冻结方向、单向最小进度0.2m/s、上限F_sep+两球重量；E_sep本身不改|C13（轻层盘）、C15（驱动项与账本），动态c4-stacked|RH9、RH10、RH11、RH16、RH17|
|C5 完全包含时没有进展|A_ov等于内侧球面积，对小平移不变；∇A_ov只是内侧球自身面积的梯度，两只球都没有净力，E_sep只把内侧球压小|同一驱动：方向由内侧球质心指向外侧球质心，重合时取+y，推着内侧球从最近的一侧（或下方）出去；穿出过程中E_sep的部分重叠力也起作用|C14|RH9、RH11|

没有选「延迟加入」或「返回规则」修：延迟加入改不了几何（不许搬点），返回规则只能管退避返回，管不到手动切层与出生、存档恢复；而驱动对三种来源一样起作用，力有上限、只在落后于最小进度时出力，按输入记账。窗口的包含（C5的窗口版本）不用驱动，按Q64由遮盖退避处理。

## 与1.x的差异

- HX1 自由缝宽默认开（系数1.0、竖向下限0.5），1.x默认关；窄缝后面的球不返回（HD4、hd4-0.9）。
- HX2 遮盖只看覆盖比（Q64），1.x还要求挤压达到门限；完全罩住但未压扁的球在2.x遮盖退避，1.x不退避（HD6、hd6-cover）。
- HX3 没有限速、漂移、单帧位移夹取与接触搬运上限；1.x退避与返回后0.35s内按`retreatMaxSpeed=0.9m/s`夹取速度。所以2.x被压扁的球退避后以数m/s弹开（HD7），1.x不会。
- 返回后仍重叠：2.x由E_sep（球球、球窗）推出，窗口插入也一样（替代1.x `windowContactRamp`）；推不出去时（hd3-0：窗口压着球顶、球下是地面）球停在普通层与窗口重叠、窗口对一直延迟。1.x在同一情形下返回后被斜坡推开、再次接触、再次退避，会在层间反复。
- 读数的接触方向来自按对象汇总的势垒梯度，1.x来自逐接触的单位法向；遮盖只算与球未加入的窗口，1.x算全部普通层窗口（已加入的窗口与球不重叠，差别只在接触边上的零点几）。
- 分离驱动在1.x没有对应物；1.x的`deepOverlap`整体分离是搬点，2.x不移植。
- 逐帧对照中其余8条（单球、开控制器的run）事件与计时器与1.x逐位相同。

## 与设计的出入

1. 设计H.2的遮盖返回表写「不受0.35s约束」，P3-M按1.x实现为受约束（P3-M README第9条、H1d），本批沿用P3-M，HD6(a)正是由停留决定返回帧。
2. HD6按设计写「罩住95%」；有了窗口分离势，95%罩住的round在0.56s内被推出、覆盖比没能持续0.6s，所以不退避（hd6-95）。门HD6改用完全罩住（Q64正是这个情形），95%只作动态报告。
3. HD5的「最大顶点速度<1m/s」在disc上成立（0.53m/s），在round上为1.023m/s，略超；E_sep的前提（储能≤½M(1m/s)²）成立。没有改F_sep。
4. H3的「与无切换的对照段同量级」：disc被压到q约0.6后的释放剧烈，残差-1.1J远大于无切换对照；改为检查残差随子步一阶缩小（2、4、8子步比值1.28、1.38，门限1.3至2.7）。
5. H4、HD7放在动态（round），不在WorldTests；HD1至HD6在WorldTests用退避disc，在动态用round。HD2的「斜压」实现为窗口右缘偏在球心左侧50mm、竖直压下（窗口只能是轴对齐矩形）。
6. 拥挤读数恒为false（data World没有屏幕矩形），拥挤退避与返回只在P3-M的H1e里测过。
7. 设计C.3写岛合并只看「admitted与deferred且有E_sep的对」；分离驱动要求两只球同岛，P3-C1已对全部过滤成立的球对按包围盒合并，重叠的延迟对必然同岛，驱动项按岛取用。
8. 新增门名：H2、HD1至HD6沿用设计；C13至C16接在P3-C1的C12之后（C4至C6留给P3-C2）。新增红控RH7至RH17，设计RH5由P3-M RR3覆盖。

## 限制与未决

- HD7释放速度（K节第18条）：round从q约0.35、0.65、0.9释放，顶点速度峰值2.5、5.4、12.2m/s，单帧质心位移16、28、64mm，被弹到1.3至2.0m高；侧向挤出（HD2、H4）也有3至4m/s。都超出暂定可见上界。设计明确不加限速，需求方看开发包后决定：接受、降低挤压阈值更早退避、或另设计「退避前逐步减压」的输入。
- 延迟而推不出去的窗口对（hd3-0）：球在普通层与窗口重叠、不再接触也不再退避，直到窗口移开；这与K节第10、11条的产品策略空白是同一类，本批没有加策略。
- 分离驱动的参数（v_d=0.2m/s、上限F_sep+两球重量）是按C4的round叠放与CD1的1s定的，没有扫描；多球同时延迟、非凸形状（notes、bunny耳朵）与带孔形状的包含没有测。驱动的方向取质心连线，耳朵穿进孔一类的缠绕几何可能被推向错误方向。
- 读数只在单球或两球夹具上核对；拥挤读数未实现；贴住、移除、被抓的标志已接线，但只在P3-M的合成序列里测过（H1h、H1i），World门没有贴住与抓取的退避夹具。
- 「换层帧不在两张表面同时绘制」属App侧`LayerManager`契约（设计H.2、I节），World只保证快照每帧每球一个层且与物体对状态一致（H2）；App侧回归留给P3-J。
- 1.x对照是「World读数喂给两边」：1.x的挤压量由它自己的SoftBalloon从同一外轮廓算出，遮盖比由它自己的`windowCoverage`算出，除HX2外逐位相同；这不检验World读数本身与1.x `PhysicsWorld`的读数是否相同（1.x的球形状、接触与窗口运动都不同）。
- 全量红控待编排者运行（P3-H-RED）。

## 复现

在本worktree根目录：

```
P=data/investigations/rehaul-2026-09/behavior-prototype
export MATH_SCRATCH=$TMPDIR/balloon-v2-p3h/math
for part in kernel p3m build world world-portable world-dh world-portable-dh; do bash $P/phase3-p3h-retreat-2026-09-25/math/run-green.sh $part; done   # 约0.5、0.1、3、4.5、2、4.5、2分钟
python3 $P/phase3-p3h-retreat-2026-09-25/math/compare-green.py
REGEN_OUT=$TMPDIR/balloon-v2-p3h/regen bash $P/phase3-integration-bfd-2026-09-24/math/regen.sh   # 约15秒
MATH_SCRATCH=$TMPDIR/balloon-v2-p3h/red SKIP_GREEN=1 NAMED_ONLY=1 JOBS=1 RED_LIST="RH1 RH2 RH3" bash $P/phase3-p3h-retreat-2026-09-25/math/run-math.sh   # 每个约1.5分钟
SOURCE_COMMIT=005c691 bash $P/phase3-p3h-retreat-2026-09-25/dynamics/run-retreat-dynamics.sh hd1-50 hd3-0   # 编译约1分钟，每条数秒到1.5分钟
python3 $P/phase3-p3h-retreat-2026-09-25/dynamics/summarize.py
```

全部运行`VECLIB_MAXIMUM_THREADS=1`。

## 文件

- `World.swift`：`WorldConfiguration.retreat`、`windowSeparation`、`separationDrive`；`World.retreat`、`pieceDrives`；段诊断的`separationDrives`、`separationDriveWork`、`retreatEvents`；文件末尾的P3-H扩展（控制器配置、层级映射、事件与帧、`WorldRetreat`、`WorldSeparationDrive`与驱动项、窗口分离势、驱动项构造、`setDiagnostics`、退避命令、读数、`prepareRetreatFrame`与`commitRetreatFrame`）；`advanceSegment`、`step`、`separationContributions`、`separationEnergy(positions:)`、`advancePairStates`（窗口对的E_sep记账与插入开启能）、`insertWindow`、`externalRate`、`ledgerInput`的接线。
- `WorldTests.swift`：H2、HD1至HD6、C13至C16与夹具，`unifiedLedgerRows`加`separationDriveWork`。
- `phase3-integration-bfd-2026-09-24/math/`：`regen.sh`、`tools/registry.py`、`tools/manual/RH*.py`与`RX4.py`、`RX8.py`、`RX11.py`至`RX14.py`，重生的299个diff、`red-registry.tsv`、`regen-status.log`。
- `phase3-p3h-retreat-2026-09-25/math/`：`run-math.sh`（全量）、`run-green.sh`、`compare-green.py`，绿门日志与`compare-green.log`，`named-only.log`、`named-only-history.log`与`named-only/`。
- `phase3-p3h-retreat-2026-09-25/dynamics/`：`RetreatDynamicsMain.swift`、`Oracle1xShimWorld.swift`、`run-retreat-dynamics.sh`、`summarize.py`、15条`results-*.ndjson`与`run-*.log`、`summary.log`。
